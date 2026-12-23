import Darwin
import Foundation

public struct ToolchainRevision: Codable, Equatable, Sendable {
    public enum Disposition: String, Codable, Sendable {
        case keepLatest, active, recent, unknown, recommended
    }

    public let directory: URL
    public let family: String
    public let revision: Int
    public let allocatedBytes: Int64
    public let disposition: Disposition
    public init(directory: URL, family: String, revision: Int, allocatedBytes: Int64, disposition: Disposition) {
        self.directory = directory
        self.family = family
        self.revision = revision
        self.allocatedBytes = max(0, allocatedBytes)
        self.disposition = disposition
    }

    public var tier: SpaceSavingTier { disposition == .recommended ? .safeRebuildable : .accountingDisclosure }
}

public struct ToolchainCacheSlimmer: Sendable {
    private let root: URL
    private let keepLatest: Int
    private let idleInterval: TimeInterval
    private let openFileProbe: StorageOpenFileProbe

    public init(
        homeDirectory: URL = FileManager.default.homeDirectoryForCurrentUser,
        cacheRoot: URL? = nil, keepLatest: Int = 1, idleInterval: TimeInterval = 6 * 3600,
        openFileProbe: @escaping StorageOpenFileProbe = { await IdleStorageProbe.openPaths() }
    ) {
        root = cacheRoot ?? homeDirectory.appendingPathComponent("Library/Caches/ms-playwright", isDirectory: true)
        self.keepLatest = max(1, keepLatest)
        self.idleInterval = max(0, idleInterval)
        self.openFileProbe = openFileProbe
    }

    public func scan(now: Date = Date()) async -> [ToolchainRevision] {
        guard IdleStorageProbe.validRoot(root),
              let names = try? FileManager.default.contentsOfDirectory(atPath: root.path),
              names.count <= 4096 else { return [] }
        var families: [String: [Int: [URL]]] = [:]
        for name in names.sorted() {
            guard let dash = name.lastIndex(of: "-"), dash != name.startIndex else { continue }
            let family = String(name[..<dash])
            let suffix = name[name.index(after: dash)...]
            let url = root.appendingPathComponent(name, isDirectory: true)
            guard family.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-" || $0 == "_") }),
                  suffix.allSatisfy(\.isNumber), let revision = Int(suffix),
                  IdleStorageProbe.isDirectory(url) else { continue }
            families[family, default: [:]][revision, default: []].append(url)
        }
        guard !families.isEmpty else { return [] }
        let paths = await openFileProbe()
        let cutoff = now.addingTimeInterval(-idleInterval)
        var remaining = 500_000
        var results: [ToolchainRevision] = []
        for family in families.keys.sorted() {
            guard let versions = families[family] else { continue }
            for (rank, revision) in versions.keys.sorted(by: >).enumerated() {
                for url in versions[revision] ?? [] {
                    guard let info = IdleStorageProbe.info(url) else { continue }
                    var recent = IdleStorageProbe.modified(info) > cutoff
                    var active = paths.map { IdleStorageProbe.containsOpenFile($0, under: url) } ?? false
                    var bytes: Int64 = 0
                    let complete = IdleStorageProbe.walk(url, remaining: &remaining) { child, value in
                        if child.lastPathComponent == ".git" { return .stop }
                        if IdleStorageProbe.isBuildLock(child.lastPathComponent) { active = true }
                        if IdleStorageProbe.modified(value) > cutoff { recent = true }
                        if value.st_mode & S_IFMT == S_IFREG && value.st_nlink == 1 {
                            bytes += Int64(value.st_blocks) * 512
                        }
                        return .descend
                    }
                    let disposition: ToolchainRevision.Disposition
                    if active { disposition = .active }
                    else if !complete || paths == nil { disposition = .unknown }
                    else if rank < keepLatest { disposition = .keepLatest }
                    else if recent { disposition = .recent }
                    else { disposition = .recommended }
                    results.append(.init(directory: url, family: family, revision: revision,
                                         allocatedBytes: bytes, disposition: disposition))
                }
            }
        }
        return results
    }
}
