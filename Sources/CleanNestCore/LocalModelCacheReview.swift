import Darwin
import Foundation

public enum LocalModelShield: String, Codable, Sendable {
    case inUse = "in_use"
}

public extension LocalModelStorageEntry {
    var shield: LocalModelShield? {
        lockReasons.contains { $0.kind != .incompleteReferenceGraph } ? .inUse : nil
    }

    var familyKey: String {
        let name = displayName.split(separator: "/").last.map(String.init) ?? displayName
        let key = name.lowercased().replacingOccurrences(of: "_", with: "-")
        if key.split(separator: "-").contains("whisper") || key.hasPrefix("whisper.") { return "whisper" }
        for suffix in [".gguf", ".safetensors", ".bin"] where key.hasSuffix(suffix) {
            return String(key.dropLast(suffix.count))
        }
        return key
    }
}

/// Separate from Ollama partial downloads. Neither category is eligible for
/// automatic removal, including when its last known reference has disappeared.
public struct LocalModelCacheReview: Codable, Equatable, Sendable {
    public struct Item: Codable, Equatable, Sendable {
        public let displayLocation: String
        public let allocatedBytes: Int64

        public init(displayLocation: String, allocatedBytes: Int64) {
            self.displayLocation = displayLocation
            self.allocatedBytes = max(0, allocatedBytes)
        }
    }

    public struct DuplicateFamily: Codable, Equatable, Sendable {
        public let key: String
        public let locations: [String]

        public init(key: String, locations: [String]) {
            self.key = key
            self.locations = locations
        }
    }

    public let orphanedHubBlobs: [Item]
    public let staleRevisionHubBlobs: [Item]
    public let retiredKVDirectories: [Item]
    public let duplicateFamilies: [DuplicateFamily]
    public let protectedBytes: Int64

    public init(orphanedHubBlobs: [Item], staleRevisionHubBlobs: [Item] = [], retiredKVDirectories: [Item],
                duplicateFamilies: [DuplicateFamily], protectedBytes: Int64) {
        self.orphanedHubBlobs = orphanedHubBlobs
        self.staleRevisionHubBlobs = staleRevisionHubBlobs
        self.retiredKVDirectories = retiredKVDirectories
        self.duplicateFamilies = duplicateFamilies
        self.protectedBytes = max(0, protectedBytes)
    }

    private enum CodingKeys: String, CodingKey {
        case orphanedHubBlobs, staleRevisionHubBlobs, retiredKVDirectories, duplicateFamilies, protectedBytes
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            orphanedHubBlobs: try c.decode([Item].self, forKey: .orphanedHubBlobs),
            staleRevisionHubBlobs: try c.decodeIfPresent([Item].self, forKey: .staleRevisionHubBlobs) ?? [],
            retiredKVDirectories: try c.decode([Item].self, forKey: .retiredKVDirectories),
            duplicateFamilies: try c.decode([DuplicateFamily].self, forKey: .duplicateFamilies),
            protectedBytes: try c.decode(Int64.self, forKey: .protectedBytes)
        )
    }

    static func families(_ entries: [LocalModelStorageEntry]) -> [DuplicateFamily] {
        Dictionary(grouping: entries, by: \.familyKey).compactMap { key, members in
            let locations = Set(members.map(\.displayLocation))
            guard !key.isEmpty, locations.count > 1 else { return nil }
            return DuplicateFamily(key: key, locations: locations.sorted())
        }.sorted { $0.key < $1.key }
    }
}

struct LocalModelReferences {
    var models: [ActiveLocalModelDescriptor] = []
    var arguments: [String] = []

    init(home: URL, commands: [String]) {
        for line in commands {
            add(ActiveLocalModelMatcher.tokenizeShellArguments(line))
        }
        let directory = home.appendingPathComponent("Library/LaunchAgents", isDirectory: true)
        guard IdleStorageProbe.validRoot(directory),
              let names = try? FileManager.default.contentsOfDirectory(atPath: directory.path) else { return }
        for name in names.sorted().filter({ $0.hasSuffix(".plist") }).prefix(512) {
            let url = directory.appendingPathComponent(name, isDirectory: false)
            guard let info = IdleStorageProbe.info(url), info.st_mode & S_IFMT == S_IFREG,
                  info.st_size > 0, info.st_size <= 1_048_576 else { continue }
            let fd = Darwin.open(url.path, O_RDONLY | O_CLOEXEC | O_NOFOLLOW | O_NONBLOCK)
            guard fd >= 0 else { continue }
            let handle = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
            defer { try? handle.close() }
            guard let data = try? handle.read(upToCount: 1_048_576),
                  let plist = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any]
            else { continue }
            let args = plist["ProgramArguments"] as? [String] ?? []
            add(args)
            if let env = plist["EnvironmentVariables"] as? [String: String] {
                for key in ["MODEL", "MODEL_PATH", "MODEL_ID", "MLX_MODEL", "HF_MODEL_ID"] {
                    if let value = env[key] { add(["--model", value]) }
                }
            }
        }
    }

    static func mayReferenceModel(_ line: String) -> Bool {
        let lower = line.lowercased()
        return ["model", " -m ", "-m=", "--hf-", ".gguf", ".safetensors", "mlx", "ollama run", "vllm serve"]
            .contains { lower.contains($0) }
    }

    private mutating func add(_ tokens: [String]) {
        if let shell = tokens.first?.split(separator: "/").last, ["sh", "bash", "zsh"].contains(shell),
           let option = tokens.firstIndex(where: { $0 == "-c" || $0 == "-lc" }),
           tokens.indices.contains(option + 1) {
            // Inspect one quoted command only. No shell expansion or execution.
            collect(ActiveLocalModelMatcher.tokenizeShellArguments(tokens[option + 1]))
        }
        collect(tokens)
    }

    private mutating func collect(_ tokens: [String]) {
        let flags = ["-m", "--model", "--model-id", "--model-path", "--model-name", "--hf-path", "--hf-repo", "--default-model"]
        let executable = tokens.first?.split(separator: "/").last
        for (i, token) in tokens.enumerated() {
            let pair = token.split(separator: "=", maxSplits: 1).map(String.init)
            guard let flag = pair.first else { continue }
            let value = pair.count == 2 ? pair[1] : token
            let path = value.hasPrefix("/") || value.hasPrefix("~/") || value.hasPrefix("file://")
            if path { arguments.append(value) }
            let positional = i == 2 && ((executable == "ollama" && tokens[1] == "run")
                || (executable == "vllm" && tokens[1] == "serve"))
            let explicit = positional || (pair.count == 2 ? flags.contains(flag) : i > 0 && flags.contains(tokens[i - 1]))
            if path && (explicit || value.contains("/models--") || value.hasSuffix(".gguf")
                || value.hasSuffix(".safetensors") || value.contains("/models/") || value.contains("/MLX/")) {
                models.append(.init(modelPath: value))
            } else if !path && explicit && !value.hasPrefix("-") {
                models.append(.init(modelID: value))
            }
        }
    }

    func matches(_ entry: LocalModelStorageEntry, home: URL) -> Bool {
        if ActiveLocalModelMatcher.matches(entry: entry, against: models, homeDirectory: home) { return true }
        guard let leaf = entry.displayName.split(separator: "/").last else { return false }
        return models.contains { $0.modelID?.lowercased() == leaf.lowercased() }
    }
}
