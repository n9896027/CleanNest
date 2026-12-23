import Darwin
import Foundation

/// Resolve references only against entries observed inside this repository.
/// Never stat, enumerate or open the destination supplied by a symlink.
struct HuggingFaceSnapshotGraph {
    private(set) var files: [String: StorageFileID] = [:]
    private(set) var snapshots: [String] = []
    private(set) var referenced = Set<StorageFileID>()
    private(set) var complete = true
    private(set) var hasGGUF = false
    private(set) var configuration: URL?
    private var links: [String: String] = [:]
    private var directories = Set<String>()
    private let root: URL

    init(root: URL, remaining: inout Int) {
        self.root = root
        let prefix = root.path + "/"
        let walked = IdleStorageProbe.walk(root, remaining: &remaining) { url, info in
            let name = String(url.path.dropFirst(prefix.count))
            switch info.st_mode & S_IFMT {
            case S_IFDIR:
                directories.insert(name)
                if name.hasPrefix("snapshots/"), name.split(separator: "/").count == 2 {
                    snapshots.append(url.path)
                }
            case S_IFREG:
                files[name] = StorageFileID(info)
            case S_IFLNK:
                guard let target = try? FileManager.default.destinationOfSymbolicLink(atPath: url.path)
                else { complete = false; return .skip }
                links[name] = target
            default: complete = false
            }
            return .descend
        }
        complete = complete && walked
        for name in links.keys where !name.hasPrefix("snapshots/") && !name.hasPrefix("blobs/") {
            complete = false
        }
        for name in (Array(files.keys) + links.keys).sorted() where name.hasPrefix("snapshots/") {
            guard let destination = resolve(name), let identity = files[destination] else {
                complete = false
                continue
            }
            referenced.insert(identity)
            if name.lowercased().hasSuffix(".gguf") { hasGGUF = true }
            if name.hasSuffix("/config.json"), name.split(separator: "/").count == 3, configuration == nil {
                configuration = root.appendingPathComponent(destination, isDirectory: false)
            }
        }
    }

    private func resolve(_ name: String) -> String? {
        if files[name] != nil { return name }
        var pending = Array(name.split(separator: "/").map(String.init).reversed())
        var components: [String] = []
        var visited = Set<String>()
        var steps = 0
        while let part = pending.popLast() {
            steps += 1
            guard steps <= 1024 else { return nil }
            if part == "." { continue }
            if part == ".." {
                guard components.popLast() != nil else { return nil }
                continue
            }
            components.append(part)
            let key = components.joined(separator: "/")
            if var target = links[key] {
                guard visited.insert(key).inserted, visited.count <= 32 else { return nil }
                components.removeLast()
                if target.hasPrefix("/") {
                    let prefix = IdleStorageProbe.systemPath(root.path) + "/"
                    let absolute = IdleStorageProbe.systemPath(target)
                    guard absolute.hasPrefix(prefix) else { return nil }
                    components.removeAll()
                    target = String(absolute.dropFirst(prefix.count))
                }
                pending.append(contentsOf: target.split(separator: "/").reversed().map(String.init))
            } else if !pending.isEmpty && !directories.contains(key) {
                return nil
            }
        }
        let result = components.joined(separator: "/")
        return result.hasPrefix("blobs/") || result.hasPrefix("snapshots/") ? result : nil
    }
}
