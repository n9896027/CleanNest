import CryptoKit
import Darwin
import Foundation
import Security
import CleanNestCore

enum AgentRuleCatalogSource: Equatable {
    case builtIn
    case signedBundle(URL)
    case rejectedBundle(URL)

    var displayName: String {
        switch self {
        case .builtIn: return "内置签名基线"
        case .signedBundle: return "已验证外部规则"
        case .rejectedBundle: return "外部规则已拒绝·内置回退"
        }
    }

    var isExternal: Bool {
        switch self {
        case .builtIn: return false
        case .signedBundle, .rejectedBundle: return true
        }
    }
}

enum AgentRuleCatalogStoreError: LocalizedError {
    case invalidBundle
    case symbolicLink
    case unsignedBundle(String)
    case signerMismatch
    case missingCatalog
    case catalogTooLarge
    case staleCatalog
    case unconfirmedLegacy
    case commitSyncFailed(Error)
    case installFailed(String)
    case recoveryFailed(original: Error, recovery: Error)

    var errorDescription: String? {
        switch self {
        case .invalidBundle: return "所选项目不是有效的 CleanNest 规则包。"
        case .symbolicLink: return "规则包或规则文件是符号链接，已拒绝导入。"
        case .unsignedBundle(let detail): return CNL10n.format("规则包签名无效：%@", String(describing: detail))
        case .signerMismatch: return "规则包与当前 CleanNest 不是同一签名者，已拒绝导入。"
        case .missingCatalog: return "规则包缺少 Contents/Resources/AgentRules.json。"
        case .catalogTooLarge: return "规则文件超过 1 MB 安全上限。"
        case .unconfirmedLegacy: return CNL10n.string("无法确认旧版规则包的安装记录。请重新确认并安装规则包。")
        case .staleCatalog: return AgentRuleCatalogUpdateClient.UpdateError.olderThanCurrent.localizedDescription
        case .recoveryFailed(let original, let recovery):
            return [original, recovery].map(\.localizedDescription).joined(separator: "\n")
        case .commitSyncFailed(let error):
            return CNL10n.format("规则包已提交并可见，但父目录同步失败。请重新启动应用以加载规则。错误：%@", error.localizedDescription)
        case .installFailed(let detail): return CNL10n.format("规则包安装失败：%@", String(describing: detail))
        }
    }
}

/// Installs only a code-signed bundle whose leaf certificate matches the
/// currently running CleanNest bundle. Catalog data can extend read-only
/// detection; mutation authority is not represented in this format.
struct AgentRuleCatalogStore: Sendable {
    private static let installLock = NSLock()
    private var fileManager: FileManager { .default }

    private let directory: URL
    private let signatureCheck: (@Sendable (URL) throws -> Void)?
    // Accessed exclusively under installLock. A reset invalidates queued installs
    // as well as results waiting to be delivered on the main actor.
    private static var generations: [URL: UUID] = [:]
    struct Operation: Sendable {
        let start: UUID?
        let id = UUID()
    }

    init(directory: URL = CleanNestDataPaths.applicationSupportDirectory(),
         signatureCheck: (@Sendable (URL) throws -> Void)? = nil) {
        self.directory = directory.standardizedFileURL
        self.signatureCheck = signatureCheck
    }

    func beginOperation() -> Operation {
        Self.installLock.withLock { Operation(start: Self.generations[directory]) }
    }

    func isCurrent(_ operation: Operation, committed: Bool = false) -> Bool {
        Self.installLock.withLock {
            Self.generations[directory] == (committed ? operation.id : operation.start)
        }
    }

    var installedBundleURL: URL { directory.appendingPathComponent("AgentRules.current.bundle", isDirectory: true) }
    private var legacyURL: URL { directory.appendingPathComponent("AgentRules.bundle", isDirectory: true) }
    private var floorURL: URL { directory.appendingPathComponent("AgentRules.floor.json") }

    private struct Floor: Codable, Equatable {
        let issuedAt: Date
        let revision: String
        let digest: Data

        init(_ catalog: AgentRuleCatalog) throws {
            issuedAt = catalog.issuedAt
            revision = catalog.revision
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
            digest = Data(SHA256.hash(data: try encoder.encode(catalog)))
        }

        func accepts(_ candidate: Floor) -> Bool {
            candidate.issuedAt > issuedAt || self == candidate
        }
    }

    private func exists(_ url: URL) throws -> Bool {
        var info = stat()
        if lstat(url.path, &info) == 0 { return true }
        if errno == ENOENT { return false }
        throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
    }

    private func ownedRegularFile(_ info: stat) -> Bool {
        info.st_mode & S_IFMT == S_IFREG && info.st_uid == geteuid() && info.st_nlink == 1
    }

    private func privateFile(_ info: stat) -> Bool {
        ownedRegularFile(info) && info.st_mode & 0o7777 == 0o600
    }

    // Keep this inode permanently, including across reset. Closing the descriptor
    // releases flock on every exit, including an unexpected process termination.
    private func withStoreLock<T>(_ body: () throws -> T) throws -> T {
        Self.installLock.lock()
        defer { Self.installLock.unlock() }
        try fileManager.createDirectory(at: directory, withIntermediateDirectories: true,
                                        attributes: [.posixPermissions: 0o700])
        let path = directory.appendingPathComponent("AgentRules.lock").path
        let flags = O_RDWR | O_CREAT | O_NOFOLLOW | O_CLOEXEC
        let created = open(path, flags | O_EXCL, 0o600)
        let fd = created < 0 && errno == EEXIST ? open(path, flags, 0o600) : created
        guard fd >= 0 else { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
        defer { close(fd) }
        var info = stat()
        guard fstat(fd, &info) == 0, ownedRegularFile(info) else { throw POSIXError(.EPERM) }
        if created >= 0, info.st_mode & 0o7777 != 0o600 {
            guard info.st_mode & 0o7777 & ~0o600 == 0, fchmod(fd, 0o600) == 0,
                  fstat(fd, &info) == 0 else { throw POSIXError(.EPERM) }
        }
        guard privateFile(info) else { throw POSIXError(.EPERM) }
        try beforeMutation?(.acquireLock)
        let deadline = DispatchTime.now() + .milliseconds(250)
        while flock(fd, LOCK_EX | LOCK_NB) != 0 {
            let code = errno
            guard (code == EWOULDBLOCK || code == EINTR), DispatchTime.now() < deadline else {
                throw POSIXError(POSIXErrorCode(rawValue: code) ?? .EIO)
            }
            usleep(5_000)
        }
        var named = stat()
        guard lstat(path, &named) == 0, fstat(fd, &info) == 0,
              privateFile(named), privateFile(info),
              named.st_dev == info.st_dev, named.st_ino == info.st_ino else {
            throw POSIXError(.ESTALE)
        }
        return try body()
    }

    private typealias Policy = AgentRuleCatalogRollbackPolicy
    private var stateURL: URL { directory.appendingPathComponent("AgentRules.state.json") }
    private var previousURL: URL { directory.appendingPathComponent(".AgentRules.previous.json") }
    private var quarantineURL: URL { directory.appendingPathComponent(".AgentRules.quarantine", isDirectory: true) }
    private var backupURL: URL { directory.appendingPathComponent(".AgentRules.previous.bundle", isDirectory: true) }

    private enum Target: String, Codable { case current = "AgentRules.current.bundle" }

    // Pin the entire canonical floor (including the revision), so even a full
    // 4096-byte floor fits without duplicating it inside the transaction.
    private enum State: Codable, Equatable {
        case committed(identity: Data)
        // Missing targets are pre-upgrade transactions, never evidence of ownership.
        case installing(next: Data, previous: Data?, target: Target?)
        case replacing(identity: Data, backup: String, next: Data, target: Target?)
        case preparing(identity: Data, target: Target)
        case finishing(identity: Data, target: Target)
    }

    enum Mutation {
        case acquireLock, moveBundle, writeFloor, commit, quarantine, resetState
        case writePrevious, didWritePrevious, removePrevious, removeState, openCommitDirectory, syncCommitDirectory
    }
    var beforeMutation: (@Sendable (Mutation) throws -> Void)?

    private enum RecordMode {
        case current, legacyFloor

        func accepts(_ mode: mode_t) -> Bool {
            switch self {
            case .current: return mode & 0o7777 == 0o600
            case .legacyFloor:
                // Owner must be able to read. Only optional owner write and
                // group/other read are allowed, never execute or special bits.
                return mode & 0o400 != 0 && mode & 0o022 == 0 && mode & 0o7111 == 0
            }
        }
    }

    private func readRecord<T: Decodable>(_ type: T.Type, at url: URL,
                                          mode: RecordMode = .current,
                                          validate: ((T, Int32) throws -> Void)? = nil) throws -> T {
        let fd = open(url.path, O_RDONLY | O_NOFOLLOW | O_CLOEXEC | O_NONBLOCK)
        guard fd >= 0 else { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
        let file = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
        defer { try? file.close() }
        var info = stat()
        guard fstat(fd, &info) == 0, ownedRegularFile(info), mode.accepts(info.st_mode),
              info.st_size > 0, info.st_size <= Policy.maximumRecordBytes,
              let data = try file.read(upToCount: Policy.maximumRecordBytes + 1),
              data.count == info.st_size else { throw AgentRuleCatalogStoreError.invalidBundle }
        let record = try JSONDecoder().decode(type, from: data)
        try validate?(record, fd)
        return record
    }

    // Change permissions on the validated inode only, without changing its bytes.
    private func privatizeFloor(_ identity: Data) throws {
        _ = try readRecord(Floor.self, at: floorURL, mode: .legacyFloor) { floor, fd in
            guard floor.digest.count == 32, Data(SHA256.hash(data: try Policy.encodeRecord(floor))) == identity else {
                throw AgentRuleCatalogStoreError.staleCatalog
            }
            guard fchmod(fd, 0o600) == 0, fsync(fd) == 0 else {
                throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
            }
        }
        try checkPendingFloor(identity)
    }

    private struct RenamedCommitError: Error { let underlying: Error }

    private func writeRecord(_ data: Data, to url: URL, finalCommit: Bool = false) throws {
        guard data.count <= Policy.maximumRecordBytes else { throw AgentRuleCatalogError.oversizedCatalog }
        let temp = directory.appendingPathComponent(".AgentRules-\(UUID()).tmp")
        let fd = open(temp.path, O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW | O_CLOEXEC, 0o600)
        guard fd >= 0 else { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
        let file = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
        var renamed = false
        defer {
            try? file.close()
            if !renamed { unlink(temp.path) }
        }
        guard fchmod(fd, 0o600) == 0 else { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
        try file.write(contentsOf: data)
        var info = stat()
        guard fstat(fd, &info) == 0, privateFile(info), info.st_size == data.count,
              info.st_size > 0, info.st_size <= Policy.maximumRecordBytes else {
            throw AgentRuleCatalogStoreError.invalidBundle
        }
        guard fsync(fd) == 0 else { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
        try file.close()
        guard rename(temp.path, url.path) == 0 else {
            throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
        }
        renamed = true
        do {
            if finalCommit { try beforeMutation?(.openCommitDirectory) }
            let parent = open(directory.path, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
            guard parent >= 0 else { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
            defer { close(parent) }
            if finalCommit { try beforeMutation?(.syncCommitDirectory) }
            guard fsync(parent) == 0 else { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
        } catch {
            if finalCommit { throw RenamedCommitError(underlying: error) }
            throw error
        }
    }

    private func removeIfPresent(_ url: URL) throws {
        if try exists(url) { try fileManager.removeItem(at: url) }
    }

    private func matchingCatalog(at url: URL, floor: Floor) throws -> AgentRuleCatalog {
        let catalog = try verifiedCatalog(at: url)
        guard Policy.allowsLoad(candidate: catalog), try Floor(catalog) == floor else {
            throw AgentRuleCatalogStoreError.staleCatalog
        }
        return catalog
    }

    // A pinned pre-upgrade commit may still use the old name. Verify before
    // moving and again at the final path. Never consult legacy for an orphan
    // at the new path.
    private func committedCatalog(_ floor: Floor) throws -> AgentRuleCatalog {
        if try !exists(installedBundleURL), try exists(legacyURL) {
            _ = try matchingCatalog(at: legacyURL, floor: floor)
            try fileManager.moveItem(at: legacyURL, to: installedBundleURL)
        }
        return try matchingCatalog(at: installedBundleURL, floor: floor)
    }

    private func quarantineTarget(_ target: Target?) throws -> URL? {
        if target == .current {
            guard try exists(installedBundleURL) else { return nil }
            try beforeMutation?(.quarantine)
            let rejected = temporaryBundle()
            try fileManager.moveItem(at: installedBundleURL, to: rejected)
            return rejected
        }
        // Neither name proves provenance in an untagged record. Keep both
        // outside the load paths until explicit reset, even after a retry.
        for url in [installedBundleURL, legacyURL] where try exists(url) {
            try beforeMutation?(.quarantine)
            if try !exists(quarantineURL) {
                try fileManager.createDirectory(at: quarantineURL, withIntermediateDirectories: false,
                                                attributes: [.posixPermissions: 0o700])
            }
            var info = stat()
            guard lstat(quarantineURL.path, &info) == 0, info.st_mode & S_IFMT == S_IFDIR,
                  info.st_uid == geteuid(), info.st_mode & 0o7777 == 0o700 else { throw POSIXError(.EPERM) }
            let saved = quarantineURL.appendingPathComponent("\(UUID())-\(url.lastPathComponent)")
            try fileManager.moveItem(at: url, to: saved)
        }
        return nil
    }

    private func checkPendingFloor(_ next: Data) throws {
        let current = try readRecord(Floor.self, at: floorURL)
        guard Data(SHA256.hash(data: try Policy.encodeRecord(current))) == next else {
            throw AgentRuleCatalogStoreError.staleCatalog
        }
    }

    private func requirePending(_ state: State) throws {
        guard try readRecord(State.self, at: stateURL) == state else {
            throw AgentRuleCatalogStoreError.staleCatalog
        }
    }

    private func restoreFloor(identity: Data, next: Data) throws -> Floor {
        let previous = try readRecord(Floor.self, at: previousURL)
        let bytes = try Policy.encodeRecord(previous)
        guard Data(SHA256.hash(data: bytes)) == identity else { throw AgentRuleCatalogStoreError.staleCatalog }
        if try readRecord(Floor.self, at: floorURL) != previous {
            try checkPendingFloor(next)
            try writeRecord(bytes, to: floorURL)
        }
        return previous
    }

    // Before the copy exists and after its removal the floor must stand alone.
    private func finishLegacyRecovery(_ state: State, identity: Data) throws {
        try requirePending(state)
        try checkPendingFloor(identity)
        if try exists(previousURL) {
            let copy = try readRecord(Floor.self, at: previousURL)
            guard Data(SHA256.hash(data: try Policy.encodeRecord(copy))) == identity else {
                throw AgentRuleCatalogStoreError.staleCatalog
            }
            try beforeMutation?(.removePrevious)
            try fileManager.removeItem(at: previousURL)
        }
        try beforeMutation?(.removeState)
        try requirePending(state)
        try checkPendingFloor(identity)
        try fileManager.removeItem(at: stateURL)
    }

    // Retain both backups until the final verification and atomic state switch.
    private func recover(_ state: State) throws -> AgentRuleCatalog? {
        try requirePending(state)
        switch state {
        case .committed:
            throw AgentRuleCatalogStoreError.invalidBundle
        case .preparing(let identity, _), .finishing(let identity, _):
            try finishLegacyRecovery(state, identity: identity)
            return nil
        case .installing(let next, let previous, let target):
            if let previous {
                if target == nil {
                    // A parent-version install may still have its permissive
                    // original floor. Never relax checks on a proposed floor.
                    let old = try readRecord(Floor.self, at: floorURL, mode: .legacyFloor)
                    if Data(SHA256.hash(data: try Policy.encodeRecord(old))) == previous {
                        try privatizeFloor(previous)
                    }
                }
                _ = try restoreFloor(identity: previous, next: next)
            } else if try exists(floorURL) {
                try checkPendingFloor(next)
                try fileManager.removeItem(at: floorURL)
            }
            if let rejected = try quarantineTarget(target) {
                try fileManager.removeItem(at: rejected)
            }
            try requirePending(state)
            if let previous {
                try checkPendingFloor(previous)
                let finishing = State.finishing(identity: previous, target: .current)
                try writeRecord(Policy.encodeRecord(finishing), to: stateURL)
                try finishLegacyRecovery(finishing, identity: previous)
            } else {
                try fileManager.removeItem(at: stateURL)
            }
            return nil
        case .replacing(let identity, let backup, let next, let target):
            guard backup == backupURL.lastPathComponent else { throw AgentRuleCatalogStoreError.invalidBundle }
            let previous = try restoreFloor(identity: identity, next: next)
            var rejected: URL?
            if try exists(backupURL) {
                _ = try matchingCatalog(at: backupURL, floor: previous)
                rejected = try quarantineTarget(target)
                try fileManager.copyItem(at: backupURL, to: installedBundleURL)
            }
            // No backup yet means interruption before the old bundle moved.
            let restored = try target == .current
                ? matchingCatalog(at: installedBundleURL, floor: previous)
                : committedCatalog(previous)
            guard try readRecord(Floor.self, at: floorURL) == previous else {
                throw AgentRuleCatalogStoreError.staleCatalog
            }
            try requirePending(state)
            try writeRecord(Policy.encodeRecord(State.committed(identity: identity)), to: stateURL)
            discardBackups()
            if let rejected { try? fileManager.removeItem(at: rejected) }
            return restored
        }
    }

    private func discardBackups() {
        // Once committed, obsolete backups cannot affect loading. A later
        // replacement must successfully clear them before it can start.
        try? removeIfPresent(backupURL)
        try? removeIfPresent(previousURL)
    }

    private func currentCatalog(beforeMigration: ((AgentRuleCatalog, Floor) throws -> Void)? = nil) throws -> AgentRuleCatalog? {
        if try exists(stateURL) {
            let state = try readRecord(State.self, at: stateURL)
            guard case .committed(let identity) = state else {
                if let restored = try recover(state) { return restored }
                // An interrupted confirmation must not auto-migrate the old
                // package, or bypass the original floor on a direct retry.
                return try uncommittedCatalog(allowMigration: false)
            }
            let floor = try readRecord(Floor.self, at: floorURL)
            guard Data(SHA256.hash(data: try Policy.encodeRecord(floor))) == identity else {
                throw AgentRuleCatalogStoreError.staleCatalog
            }
            return try committedCatalog(floor)
        }

        return try uncommittedCatalog(allowMigration: true, beforeMigration: beforeMigration)
    }

    private func uncommittedCatalog(allowMigration: Bool,
                                    beforeMigration: ((AgentRuleCatalog, Floor) throws -> Void)? = nil) throws -> AgentRuleCatalog? {
        guard try !exists(installedBundleURL), try !exists(previousURL), try !exists(backupURL) else {
            throw AgentRuleCatalogStoreError.invalidBundle
        }
        if try exists(quarantineURL) { throw AgentRuleCatalogStoreError.unconfirmedLegacy }
        let hasFloor = try exists(floorURL)
        guard try exists(legacyURL) else {
            if hasFloor { throw AgentRuleCatalogStoreError.missingCatalog }
            return nil
        }
        // A signed bundle alone is indistinguishable from a failed old install.
        guard allowMigration, hasFloor else { throw AgentRuleCatalogStoreError.unconfirmedLegacy }
        let floor = try readRecord(Floor.self, at: floorURL, mode: .legacyFloor)
        let catalog = try verifiedCatalog(at: legacyURL)
        guard Policy.allowsLoad(candidate: catalog), try Floor(catalog) == floor else {
            throw AgentRuleCatalogStoreError.unconfirmedLegacy
        }
        try beforeMigration?(catalog, floor)
        let bytes = try Policy.encodeRecord(floor)
        let committed = try Policy.encodeRecord(State.committed(identity: Data(SHA256.hash(data: bytes))))
        try writeRecord(bytes, to: floorURL)
        // Publish the pin before the move, so interruption can resume from
        // either the verified legacy pair or an already pinned commit.
        try writeRecord(committed, to: stateURL)
        return try committedCatalog(floor)
    }

    func load() -> (AgentRuleCatalog, AgentRuleCatalogSource, String) {
        do {
            guard let catalog = try withStoreLock({ try currentCatalog() }) else {
                return (.builtIn, .builtIn, "正在使用随 App 发布并经过测试的内置规则。")
            }
            return (catalog, .signedBundle(installedBundleURL), "外部规则签名与内容校验均已通过。")
        } catch {
            let rejected = error as? AgentRuleCatalogStoreError
            let url: URL
            if case .unconfirmedLegacy = rejected { url = legacyURL } else { url = installedBundleURL }
            return (.builtIn, .rejectedBundle(url), CNL10n.format("外部规则未通过校验，已失败关闭并回退内置规则：%@", String(describing: error.localizedDescription)))
        }
    }

    func inspect(source: URL) throws -> AgentRuleCatalog {
        let source = source.standardizedFileURL
        let values = try source.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey])
        guard values.isDirectory == true else { throw AgentRuleCatalogStoreError.invalidBundle }
        guard values.isSymbolicLink != true else { throw AgentRuleCatalogStoreError.symbolicLink }
        return try verifiedCatalog(at: source)
    }

    func install(from source: URL, expected: AgentRuleCatalog, operation: Operation) throws -> AgentRuleCatalog {
        try withStoreLock { try installLocked(from: source, expected: expected, operation: operation) }
    }

    private func installLocked(from source: URL, expected: AgentRuleCatalog, operation: Operation) throws -> AgentRuleCatalog {
        guard Self.generations[directory] == operation.start,
              ["bundle", "cleannestrules"].contains(source.pathExtension.lowercased()) else {
            throw AgentRuleCatalogStoreError.invalidBundle
        }
        let source = source.standardizedFileURL
        guard try inspect(source: source) == expected else { throw AgentRuleCatalogStoreError.staleCatalog }
        let staging = temporaryBundle()
        defer { try? fileManager.removeItem(at: staging) }
        try fileManager.copyItem(at: source, to: staging)
        let staged = try verifiedCatalog(at: staging)
        let next = try Floor(staged)
        let bytes = try Policy.encodeRecord(next)
        let nextPin = Data(SHA256.hash(data: bytes))
        let committed = try Policy.encodeRecord(State.committed(identity: nextPin))
        let installed: AgentRuleCatalog?
        var legacyFloor: Floor?
        do {
            installed = try currentCatalog { catalog, recorded in
                // A direct install must not migrate even a matching legacy
                // pair until the candidate has passed both policy checks.
                guard Policy.allowsInstall(candidate: expected, staged: staged, installed: catalog),
                      recorded.accepts(next) else { throw AgentRuleCatalogStoreError.staleCatalog }
            }
        } catch AgentRuleCatalogStoreError.unconfirmedLegacy {
            // Explicit approval may supersede an orphan but never lower a
            // recorded floor. Preserve that floor across interrupted retries.
            installed = nil
            if try exists(floorURL) {
                legacyFloor = try readRecord(Floor.self, at: floorURL, mode: .legacyFloor)
                guard legacyFloor?.digest.count == 32 else { throw AgentRuleCatalogStoreError.invalidBundle }
            }
        }
        let floor = try legacyFloor ?? Floor(installed ?? .builtIn)
        guard Policy.allowsInstall(candidate: expected, staged: staged, installed: installed),
              floor.accepts(next) else { throw AgentRuleCatalogStoreError.staleCatalog }

        let pending: State
        if installed != nil {
            try removeIfPresent(backupURL)
            let previous = try Policy.encodeRecord(floor)
            pending = .replacing(identity: Data(SHA256.hash(data: previous)),
                                 backup: backupURL.lastPathComponent, next: nextPin, target: .current)
            try writeRecord(previous, to: previousURL)
        } else if let legacyFloor {
            let previous = try Policy.encodeRecord(legacyFloor)
            let pin = Data(SHA256.hash(data: previous))
            let preparing = State.preparing(identity: pin, target: .current)
            let marker = try Policy.encodeRecord(preparing)
            try privatizeFloor(pin)
            try writeRecord(marker, to: stateURL)
            try beforeMutation?(.writePrevious)
            try requirePending(preparing)
            try writeRecord(previous, to: previousURL)
            try beforeMutation?(.didWritePrevious)
            try requirePending(preparing)
            pending = .installing(next: nextPin, previous: pin, target: .current)
        } else {
            pending = .installing(next: nextPin, previous: nil, target: .current)
        }
        try writeRecord(Policy.encodeRecord(pending), to: stateURL)
        do {
            try beforeMutation?(.moveBundle)
            try requirePending(pending)
            if installed != nil { try fileManager.moveItem(at: installedBundleURL, to: backupURL) }
            try fileManager.moveItem(at: staging, to: installedBundleURL)
            let final = try verifiedCatalog(at: installedBundleURL)
            let identity = try Floor(final)
            guard final == staged, final == expected, identity == next, floor.accepts(identity),
                  Policy.allowsInstall(candidate: expected, staged: final, installed: installed) else {
                throw AgentRuleCatalogStoreError.staleCatalog
            }
            try beforeMutation?(.writeFloor)
            try requirePending(pending)
            try writeRecord(bytes, to: floorURL)
            try beforeMutation?(.commit)
            try requirePending(pending)
            try checkPendingFloor(nextPin)
            try writeRecord(committed, to: stateURL, finalCommit: true)
            Self.generations[directory] = operation.id
            discardBackups()
            try? removeIfPresent(legacyURL)
            return final
        } catch let failure as RenamedCommitError {
            // Visibility is distinct from durability. Reconcile under both
            // locks before invalidating callbacks or deciding to roll back.
            let visible: State
            do {
                visible = try readRecord(State.self, at: stateURL)
                if visible == pending {
                    _ = try recover(pending)
                } else {
                    guard visible == .committed(identity: nextPin) else {
                        throw AgentRuleCatalogStoreError.staleCatalog
                    }
                    try checkPendingFloor(nextPin)
                    _ = try matchingCatalog(at: installedBundleURL, floor: next)
                    Self.generations[directory] = operation.id
                }
            } catch {
                throw AgentRuleCatalogStoreError.recoveryFailed(original: failure.underlying, recovery: error)
            }
            if visible == pending { throw failure.underlying }
            throw AgentRuleCatalogStoreError.commitSyncFailed(failure.underlying)
        } catch let original {
            do { _ = try recover(pending) }
            catch { throw AgentRuleCatalogStoreError.recoveryFailed(original: original, recovery: error) }
            throw original
        }
    }

    private func temporaryBundle() -> URL {
        directory.appendingPathComponent(".AgentRules-\(UUID()).bundle", isDirectory: true)
    }

    func reset() throws {
        try withStoreLock { try resetLocked() }
    }

    private func resetLocked() throws {
        // Remove the state last. Until then a partial reset cannot be
        // mistaken for an unrecorded legacy installation.
        var moved: [(URL, URL)] = []
        do {
            for url in [installedBundleURL, legacyURL, floorURL, backupURL, previousURL, quarantineURL, stateURL] where try exists(url) {
                if url == stateURL { try beforeMutation?(.resetState) }
                let saved = directory.appendingPathComponent(".AgentRules-reset-\(UUID())")
                try fileManager.moveItem(at: url, to: saved)
                moved.append((url, saved))
            }
        } catch let original {
            var failure: Error = original
            for (url, saved) in moved.reversed() {
                do { try fileManager.moveItem(at: saved, to: url) }
                catch { failure = AgentRuleCatalogStoreError.recoveryFailed(original: failure, recovery: error) }
            }
            throw failure
        }
        Self.generations[directory] = UUID()
        for (_, saved) in moved { try? fileManager.removeItem(at: saved) }
    }

    private func verifiedCatalog(at bundleURL: URL) throws -> AgentRuleCatalog {
        let bundle = try bundleURL.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey])
        guard bundle.isDirectory == true, bundle.isSymbolicLink == false else {
            throw AgentRuleCatalogStoreError.invalidBundle
        }
        if let signatureCheck { try signatureCheck(bundleURL) } else { try verifySignature(bundleURL) }
        let catalogURL = bundleURL
            .appendingPathComponent("Contents/Resources", isDirectory: true)
            .appendingPathComponent("AgentRules.json", isDirectory: false)
        guard try exists(catalogURL) else {
            throw AgentRuleCatalogStoreError.missingCatalog
        }
        let values = try catalogURL.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey])
        guard values.isRegularFile == true, values.isSymbolicLink != true else {
            throw AgentRuleCatalogStoreError.symbolicLink
        }
        guard (values.fileSize ?? 0) <= 1_048_576 else {
            throw AgentRuleCatalogStoreError.catalogTooLarge
        }
        let data = try Data(contentsOf: catalogURL, options: [.mappedIfSafe])
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let catalog = try decoder.decode(AgentRuleCatalog.self, from: data)
        try catalog.validate()
        return try catalog.mergingBuiltInBaseline()
    }

    private func verifySignature(_ candidateURL: URL) throws {
        let hostURL = Bundle.main.bundleURL.standardizedFileURL
        let hostCertificates = try certificates(at: hostURL)
        var requirement: SecRequirement?
        guard SecRequirementCreateWithString(
            #"identifier "com.zone.cleannest.agentrules""# as CFString, [], &requirement
        ) == errSecSuccess, let requirement else {
            throw AgentRuleCatalogStoreError.invalidBundle
        }
        let candidateCertificates = try certificates(at: candidateURL, requirement: requirement)
        guard let hostLeaf = hostCertificates.first,
              let candidateLeaf = candidateCertificates.first,
              SecCertificateCopyData(hostLeaf) as Data == SecCertificateCopyData(candidateLeaf) as Data else {
            throw AgentRuleCatalogStoreError.signerMismatch
        }
    }

    private func certificates(at url: URL, requirement: SecRequirement? = nil) throws -> [SecCertificate] {
        var code: SecStaticCode?
        let creation = SecStaticCodeCreateWithPath(url as CFURL, [], &code)
        guard creation == errSecSuccess, let code else {
            throw AgentRuleCatalogStoreError.unsignedBundle(CNL10n.format("无法读取代码签名（%@）。", String(describing: creation)))
        }
        let validation = SecStaticCodeCheckValidity(
            code,
            SecCSFlags(rawValue: kSecCSStrictValidate | kSecCSCheckAllArchitectures),
            requirement
        )
        guard validation == errSecSuccess else {
            throw AgentRuleCatalogStoreError.unsignedBundle(CNL10n.format("系统校验状态 %@。", String(describing: validation)))
        }
        var rawInformation: CFDictionary?
        let copied = SecCodeCopySigningInformation(
            code,
            SecCSFlags(rawValue: kSecCSSigningInformation),
            &rawInformation
        )
        guard copied == errSecSuccess,
              let information = rawInformation as? [CFString: Any],
              let certificates = information[kSecCodeInfoCertificates] as? [SecCertificate],
              !certificates.isEmpty else {
            throw AgentRuleCatalogStoreError.unsignedBundle("签名证书链不可用。")
        }
        return certificates
    }
}
