import Foundation

/// Immutable descriptor representing one active local AI model loaded by a running
/// inference runtime (e.g., MLX Serve, oMLX, MLX-LM, Ollama, LM Studio, llama.cpp,
/// or any OpenAI-compatible server such as vLLM).
public struct ActiveLocalModelDescriptor: Equatable, Hashable, Sendable {
    public let platform: LocalModelPlatform?
    public let runtimeID: String?
    public let modelID: String?
    public let modelPath: String?

    public init(
        platform: LocalModelPlatform? = nil,
        runtimeID: String? = nil,
        modelID: String? = nil,
        modelPath: String? = nil
    ) {
        self.platform = platform
        self.runtimeID = runtimeID.flatMap {
            let trimmed = $0.trimmingCharacters(in: .whitespacesAndNewlines)
            return trimmed.isEmpty ? nil : trimmed
        }
        self.modelID = modelID.flatMap {
            let trimmed = $0.trimmingCharacters(in: .whitespacesAndNewlines)
            return trimmed.isEmpty ? nil : trimmed
        }
        self.modelPath = modelPath.flatMap {
            let trimmed = $0.trimmingCharacters(in: .whitespacesAndNewlines)
            return trimmed.isEmpty ? nil : trimmed
        }
    }

    /// Human-readable label describing the matched model identifier or path basename.
    public var displayIdentifier: String {
        if let modelID, !modelID.isEmpty {
            return modelID
        }
        if let modelPath, !modelPath.isEmpty {
            let name = URL(fileURLWithPath: modelPath).lastPathComponent
            return name.isEmpty ? modelPath : name
        }
        return platform?.displayName ?? "local-model"
    }
}

/// Deterministic, side-effect-free matcher that correlates active local AI runtimes
/// with on-disk model storage entries using strict canonical path component boundaries
/// and exact normalized identifier equality (never bare `hasPrefix` or substring `contains`).
public enum ActiveLocalModelMatcher {
    public struct NormalizedIdentifierSet: Equatable, Sendable {
        public let exactKeys: Set<String>
        public let untaggedRepoKeys: Set<String>
        public let hasExplicitNonLatestTag: Bool

        public static let empty = NormalizedIdentifierSet(
            exactKeys: [],
            untaggedRepoKeys: [],
            hasExplicitNonLatestTag: false
        )

        public init(
            exactKeys: Set<String>,
            untaggedRepoKeys: Set<String>,
            hasExplicitNonLatestTag: Bool
        ) {
            self.exactKeys = exactKeys
            self.untaggedRepoKeys = untaggedRepoKeys
            self.hasExplicitNonLatestTag = hasExplicitNonLatestTag
        }
    }

    private static let knownCollectionRelativeRoots: [String] = [
        "Models/MLX",
        "mlx-models",
        ".mlx-serve/models",
        ".mlx/models",
        ".omlx/models",
        ".cache/mlx",
        ".cache/modelscope/hub",
        ".cache/huggingface/hub",
        ".lmstudio/models",
        ".ollama/models",
        ".ollama/models/manifests",
        ".ollama/models/blobs"
    ]

    private static let strippableIdentifierPrefixes: [String] = [
        "registry.ollama.ai/library/",
        "registry.ollama.ai/",
        "huggingface.co/",
        "hf.co/",
        "library/",
        "model/"
    ]

    /// Extracts active model descriptors from a runtime discovery snapshot.
    /// Stopped and failed runtimes are excluded so inactive services never suppress
    /// dormant storage accounting.
    public static func descriptors(
        from runtimeSnapshot: LocalModelRuntimeSnapshot?,
        homeDirectory: URL? = nil
    ) -> [ActiveLocalModelDescriptor] {
        guard let runtimeSnapshot else { return [] }
        var result: [ActiveLocalModelDescriptor] = []
        var seen = Set<ActiveLocalModelDescriptor>()

        for runtime in runtimeSnapshot.instances {
            guard runtime.phase == .runningHealthy || runtime.phase == .runningUnverified else {
                continue
            }
            for item in descriptors(from: runtime, homeDirectory: homeDirectory) {
                if seen.insert(item).inserted {
                    result.append(item)
                }
            }
        }
        return result
    }

    /// Extracts active model descriptors from a single active runtime instance.
    public static func descriptors(
        from runtime: LocalModelRuntimeInstance,
        homeDirectory: URL? = nil
    ) -> [ActiveLocalModelDescriptor] {
        guard runtime.phase == .runningHealthy || runtime.phase == .runningUnverified else {
            return []
        }

        var result: [ActiveLocalModelDescriptor] = []
        var seen = Set<ActiveLocalModelDescriptor>()

        func appendDescriptor(modelID: String? = nil, modelPath: String? = nil) {
            let descriptor = ActiveLocalModelDescriptor(
                platform: runtime.platform,
                runtimeID: runtime.id,
                modelID: modelID,
                modelPath: modelPath
            )
            guard descriptor.modelID != nil || descriptor.modelPath != nil else { return }
            if seen.insert(descriptor).inserted {
                result.append(descriptor)
            }
        }

        for rawPath in runtime.modelPaths {
            if let canonical = canonicalPath(rawPath, homeDirectory: homeDirectory) {
                appendDescriptor(modelPath: canonical)
            } else {
                let trimmed = rawPath.trimmingCharacters(in: .whitespacesAndNewlines)
                if !trimmed.isEmpty {
                    appendDescriptor(modelPath: trimmed)
                }
            }
        }

        let rawIDs = ([runtime.defaultModelID].compactMap { $0 } + runtime.modelIDs)
        for raw in rawIDs {
            let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { continue }
            if isLikelyLocalPath(trimmed) {
                if let canonical = canonicalPath(trimmed, homeDirectory: homeDirectory) {
                    appendDescriptor(modelPath: canonical)
                } else {
                    appendDescriptor(modelPath: trimmed)
                }
            } else {
                appendDescriptor(modelID: trimmed)
            }
        }

        return result
    }

    /// Standardizes a local filesystem path and resolves symlinks for deterministic
    /// component-boundary comparison. Returns `nil` for non-path strings.
    public static func canonicalPath(
        _ rawPath: String,
        homeDirectory: URL? = nil
    ) -> String? {
        let trimmed = rawPath.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }

        let expanded: String
        if trimmed.lowercased().hasPrefix("file://") {
            guard let url = URL(string: trimmed), url.isFileURL else { return nil }
            expanded = url.path
        } else if trimmed == "~" {
            guard let homeDirectory else { return nil }
            expanded = homeDirectory.path
        } else if trimmed.hasPrefix("~/") {
            guard let homeDirectory else { return nil }
            let relative = String(trimmed.dropFirst(2))
            expanded = homeDirectory.appendingPathComponent(relative).path
        } else if trimmed.hasPrefix("/") {
            expanded = trimmed
        } else {
            return nil
        }

        guard expanded.hasPrefix("/") else { return nil }
        var resolved = URL(fileURLWithPath: expanded)
            .standardizedFileURL
            .resolvingSymlinksInPath()
            .path
        while resolved.count > 1 && resolved.hasSuffix("/") {
            resolved.removeLast()
        }
        return resolved.isEmpty ? nil : resolved
    }

    /// Checks whether an on-disk model entry path and an active runtime model path refer
    /// to the same model using exact canonical path equality or strict directory-component
    /// boundaries (`parent + "/"`). Never uses bare `hasPrefix`.
    public static func pathsMatch(
        entryPath rawEntryPath: String,
        activePath rawActivePath: String,
        homeDirectory: URL? = nil
    ) -> Bool {
        guard let entry = canonicalPath(rawEntryPath, homeDirectory: homeDirectory),
              let active = canonicalPath(rawActivePath, homeDirectory: homeDirectory),
              entry != "/",
              active != "/" else {
            return false
        }

        if entry == active {
            return true
        }
        // Active runtime exposes a file or revision snapshot strictly inside the entry directory
        // (e.g. ~/.cache/huggingface/hub/models--org--repo/snapshots/<rev> or .../model.gguf).
        if active.hasPrefix(entry + "/") {
            return true
        }
        // Entry path is nested inside an active model directory (e.g. snapshot or manifest inside
        // a specific model folder), but never allow a multi-model container root (like ~/.mlx-serve/models)
        // to match every sibling model inside it.
        if entry.hasPrefix(active + "/"),
           !isKnownModelCollectionRoot(active, homeDirectory: homeDirectory) {
            return true
        }
        return false
    }

    /// Computes exact normalized identifier keys for deterministic case-insensitive equality
    /// across `org/repo`, `org-repo`, `models--org--repo`, `org/repo:tag`, and directory basenames.
    public static func normalizedIdentifiers(for rawIdentifier: String) -> NormalizedIdentifierSet {
        let trimmed = rawIdentifier.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return .empty }
        let lowered = trimmed.lowercased()

        var exactKeys = Set<String>()
        var untaggedRepoKeys = Set<String>()
        var hasExplicitNonLatestTag = false

        var candidates = Set<String>([lowered])
        for prefix in strippableIdentifierPrefixes where lowered.hasPrefix(prefix) {
            let stripped = String(lowered.dropFirst(prefix.count))
            if !stripped.isEmpty {
                candidates.insert(stripped)
            }
        }
        for candidate in Array(candidates) where candidate.hasSuffix(".gguf") {
            let withoutExt = String(candidate.dropLast(".gguf".count))
            if !withoutExt.isEmpty {
                candidates.insert(withoutExt)
            }
        }

        for candidate in candidates {
            if candidate.hasPrefix("models--") {
                exactKeys.insert(candidate)
                let body = String(candidate.dropFirst("models--".count))
                let segments = body.components(separatedBy: "--").filter { !$0.isEmpty }
                if segments.count >= 2 {
                    exactKeys.insert(segments.joined(separator: "/"))
                    exactKeys.insert(segments.joined(separator: "-"))
                } else if !body.isEmpty {
                    exactKeys.insert(body)
                }
                continue
            }

            if let colonIndex = candidate.lastIndex(of: ":") {
                let base = String(candidate[..<colonIndex])
                let tag = String(candidate[candidate.index(after: colonIndex)...])
                if !base.isEmpty, !tag.isEmpty, !tag.contains("/") {
                    if tag == "latest" {
                        exactKeys.insert(candidate)
                        exactKeys.insert(base)
                        addRepoSlugEquivalents(for: base, into: &exactKeys)
                        if base.contains("/") {
                            let dashed = base.replacingOccurrences(of: "/", with: "-")
                            exactKeys.insert("\(dashed):latest")
                        }
                    } else {
                        hasExplicitNonLatestTag = true
                        exactKeys.insert(candidate)
                        if base.contains("/") {
                            let dashed = base.replacingOccurrences(of: "/", with: "-")
                            exactKeys.insert("\(dashed):\(tag)")
                            exactKeys.insert("\(dashed)-\(tag)")
                            addRepoSlugEquivalents(for: base, into: &untaggedRepoKeys)
                        }
                    }
                    continue
                }
            }

            exactKeys.insert(candidate)
            addRepoSlugEquivalents(for: candidate, into: &exactKeys)
        }

        return NormalizedIdentifierSet(
            exactKeys: exactKeys,
            untaggedRepoKeys: untaggedRepoKeys,
            hasExplicitNonLatestTag: hasExplicitNonLatestTag
        )
    }

    /// Returns whether two normalized identifier sets match under strict equality rules.
    public static func identifiersMatch(
        entry: NormalizedIdentifierSet,
        active: NormalizedIdentifierSet,
        allowUntaggedRepoFallback: Bool
    ) -> Bool {
        if !entry.exactKeys.isDisjoint(with: active.exactKeys) {
            return true
        }
        guard allowUntaggedRepoFallback else { return false }
        if !entry.hasExplicitNonLatestTag,
           !entry.exactKeys.isDisjoint(with: active.untaggedRepoKeys) {
            return true
        }
        if !active.hasExplicitNonLatestTag,
           !active.exactKeys.isDisjoint(with: entry.untaggedRepoKeys) {
            return true
        }
        return false
    }

    /// Returns whether a stored model ledger entry correlates with any active local model.
    public static func matches(
        entry: LocalModelStorageEntry,
        against descriptors: [ActiveLocalModelDescriptor],
        homeDirectory: URL? = nil
    ) -> Bool {
        firstMatchingDescriptor(
            for: entry,
            against: descriptors,
            homeDirectory: homeDirectory
        ) != nil
    }

    /// Finds the first active model descriptor matching a stored model ledger entry.
    public static func firstMatchingDescriptor(
        for entry: LocalModelStorageEntry,
        against descriptors: [ActiveLocalModelDescriptor],
        homeDirectory: URL? = nil
    ) -> ActiveLocalModelDescriptor? {
        var candidatePaths: [String] = []
        if let locationPath = entry.locationPath, !locationPath.isEmpty {
            candidatePaths.append(locationPath)
        }
        if !entry.displayLocation.isEmpty {
            candidatePaths.append(entry.displayLocation)
        }
        if let prefixRange = entry.id.range(of: "mlx:"),
           prefixRange.lowerBound == entry.id.startIndex {
            let embedded = String(entry.id[prefixRange.upperBound...])
            if isLikelyLocalPath(embedded) {
                candidatePaths.append(embedded)
            }
        }

        var aliases: [String] = [entry.displayName]
        if let ollamaTag = entry.ollamaTag {
            aliases.append(ollamaTag)
        }
        if let huggingFaceRepoID = entry.huggingFaceRepoID {
            aliases.append(huggingFaceRepoID)
        }
        if let hfPrefixRange = entry.id.range(of: "hf:"),
           hfPrefixRange.lowerBound == entry.id.startIndex {
            aliases.append(String(entry.id[hfPrefixRange.upperBound...]))
        }
        if let lmPrefixRange = entry.id.range(of: "lmstudio:"),
           lmPrefixRange.lowerBound == entry.id.startIndex {
            aliases.append(String(entry.id[lmPrefixRange.upperBound...]))
        }

        return firstMatchingDescriptor(
            source: entry.source,
            displayName: entry.displayName,
            ollamaTag: entry.ollamaTag,
            huggingFaceRepoID: entry.huggingFaceRepoID,
            candidatePaths: candidatePaths,
            aliases: aliases,
            against: descriptors,
            homeDirectory: homeDirectory
        )
    }

    /// Determines whether a runtime platform's identifier-based match (without an exact path
    /// match) is compatible with a given on-disk storage source.
    public static func isIdentifierMatchAllowed(
        platform: LocalModelPlatform?,
        for source: LocalModelStorageSource
    ) -> Bool {
        switch platform {
        case nil, .openAICompatible:
            return true
        case .ollama:
            return source == .ollama
        case .mlxServe, .omlx, .mlxLM, .lmStudio, .llamaCPP:
            return source != .ollama
        }
    }

    /// Finds the first active model descriptor matching a candidate storage model described
    /// by its source, paths, and identifiers.
    public static func firstMatchingDescriptor(
        source: LocalModelStorageSource,
        displayName: String,
        ollamaTag: String?,
        huggingFaceRepoID: String?,
        candidatePaths: [String],
        aliases: [String],
        against descriptors: [ActiveLocalModelDescriptor],
        homeDirectory: URL? = nil
    ) -> ActiveLocalModelDescriptor? {
        guard !descriptors.isEmpty else { return nil }

        let entryPaths = candidatePaths
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        let hasCanonicalEntryPath = entryPaths.contains {
            canonicalPath($0, homeDirectory: homeDirectory) != nil
        }

        var identifierInputs: [String] = [displayName]
        if let ollamaTag, !ollamaTag.isEmpty {
            identifierInputs.append(ollamaTag)
        }
        if let huggingFaceRepoID, !huggingFaceRepoID.isEmpty {
            identifierInputs.append(huggingFaceRepoID)
        }
        identifierInputs.append(contentsOf: aliases)

        for path in entryPaths {
            if let extracted = modelIdentifierFromPath(path, source: source) {
                identifierInputs.append(extracted)
            }
        }

        let entryIdentifierSet = mergeNormalizedIdentifiers(identifierInputs)
        let allowUntaggedRepoFallback = (source != .ollama && ollamaTag == nil)

        for descriptor in descriptors {
            let identifierMatchAllowed = isIdentifierMatchAllowed(
                platform: descriptor.platform,
                for: source
            )

            // 1. Strict canonical path / component-boundary matching
            if let activePath = descriptor.modelPath {
                let activeHasCanonicalPath = canonicalPath(activePath, homeDirectory: homeDirectory) != nil
                for entryPath in entryPaths {
                    if pathsMatch(entryPath: entryPath, activePath: activePath, homeDirectory: homeDirectory) {
                        return descriptor
                    }
                }
                // Only fall back to basename/HF-component identifier equality when at least one side
                // lacks a resolvable absolute path (e.g. a redacted persisted ledger snapshot with no
                // homeDirectory). When both sides have canonical paths that differ, never conflate
                // two distinct on-disk directories that happen to share a folder name.
                if identifierMatchAllowed,
                   !(hasCanonicalEntryPath && activeHasCanonicalPath),
                   let activePathIdentifier = modelIdentifierFromPath(activePath, source: nil) {
                    let activeSet = normalizedIdentifiers(for: activePathIdentifier)
                    if identifiersMatch(
                        entry: entryIdentifierSet,
                        active: activeSet,
                        allowUntaggedRepoFallback: allowUntaggedRepoFallback
                    ) {
                        return descriptor
                    }
                }
            }

            // 2. Exact normalized model identifier matching (no substring contains)
            if identifierMatchAllowed, let activeModelID = descriptor.modelID {
                let activeSet = normalizedIdentifiers(for: activeModelID)
                if identifiersMatch(
                    entry: entryIdentifierSet,
                    active: activeSet,
                    allowUntaggedRepoFallback: allowUntaggedRepoFallback
                ) {
                    return descriptor
                }
            }
        }

        return nil
    }

    /// Extracts single-model path arguments (e.g., `-m <path>`, `--model <path>`,
    /// `--model-path <path>`, `--hf-path <path>`) from a process command line without
    /// treating multi-model root flags like `--model-dir` as active single models.
    public static func extractModelPaths(fromProcessArguments rawArguments: String) -> [String] {
        let tokens = tokenizeShellArguments(rawArguments)
        guard !tokens.isEmpty else { return [] }

        let singleModelFlags: Set<String> = [
            "-m",
            "--model",
            "--model-path",
            "--hf-path"
        ]
        var paths: [String] = []
        var seen = Set<String>()
        var index = 0
        while index < tokens.count {
            let token = tokens[index]
            let lower = token.lowercased()

            var candidateValue: String?
            if singleModelFlags.contains(lower), index + 1 < tokens.count {
                candidateValue = tokens[index + 1]
                index += 2
            } else if let eqIndex = token.firstIndex(of: "=") {
                let flag = String(token[..<eqIndex]).lowercased()
                if singleModelFlags.contains(flag) {
                    candidateValue = String(token[token.index(after: eqIndex)...])
                }
                index += 1
            } else {
                index += 1
            }

            if let rawValue = candidateValue?.trimmingCharacters(in: .whitespacesAndNewlines),
               isLikelyLocalPath(rawValue),
               seen.insert(rawValue).inserted {
                paths.append(rawValue)
            }
        }
        return paths
    }

    // MARK: - Helpers

    private static func isLikelyLocalPath(_ value: String) -> Bool {
        value.hasPrefix("/")
            || value == "~"
            || value.hasPrefix("~/")
            || value.lowercased().hasPrefix("file://")
    }

    private static let knownCollectionAncestorSuffixes: [String] = {
        var suffixes = Set<String>()
        for relative in knownCollectionRelativeRoots {
            let parts = relative.split(separator: "/").map(String.init)
            var current: [String] = []
            for part in parts {
                current.append(part)
                suffixes.insert(current.joined(separator: "/"))
            }
        }
        return Array(suffixes).sorted()
    }()

    private static let protectedSystemRoots: Set<String> = [
        "/",
        "/Users",
        "/var",
        "/private",
        "/private/var",
        "/tmp",
        "/private/tmp"
    ]

    internal static func isKnownModelCollectionRoot(
        _ canonicalPath: String,
        homeDirectory: URL?
    ) -> Bool {
        if protectedSystemRoots.contains(canonicalPath) {
            return true
        }
        if let homeDirectory,
           let canonicalHome = Self.canonicalPath(homeDirectory.path, homeDirectory: homeDirectory) {
            if canonicalPath == canonicalHome || canonicalHome.hasPrefix(canonicalPath + "/") {
                return true
            }
            for relative in knownCollectionRelativeRoots {
                if let knownRoot = Self.canonicalPath(
                    homeDirectory.appendingPathComponent(relative).path,
                    homeDirectory: homeDirectory
                ),
                   canonicalPath == knownRoot || knownRoot.hasPrefix(canonicalPath + "/") {
                    return true
                }
            }
        }
        let pathComponents = canonicalPath.split(separator: "/").map(String.init)
        if pathComponents.count == 2, pathComponents[0] == "Users" {
            return true
        }
        for suffix in knownCollectionAncestorSuffixes {
            if canonicalPath.hasSuffix("/" + suffix) {
                return true
            }
        }
        return false
    }

    private static func addRepoSlugEquivalents(for slug: String, into set: inout Set<String>) {
        guard slug.contains("/") else { return }
        let parts = slug.split(separator: "/", omittingEmptySubsequences: false).map(String.init)
        guard parts.count >= 2, parts.allSatisfy({ !$0.isEmpty }) else { return }
        set.insert(parts.joined(separator: "/"))
        set.insert(parts.joined(separator: "-"))
        set.insert("models--" + parts.joined(separator: "--"))
    }

    private static func mergeNormalizedIdentifiers(_ inputs: [String]) -> NormalizedIdentifierSet {
        var exactKeys = Set<String>()
        var untaggedRepoKeys = Set<String>()
        var hasExplicitNonLatestTag = false

        for input in inputs {
            let trimmed = input.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty, !isLikelyLocalPath(trimmed) else { continue }
            let parsed = normalizedIdentifiers(for: trimmed)
            exactKeys.formUnion(parsed.exactKeys)
            untaggedRepoKeys.formUnion(parsed.untaggedRepoKeys)
            if parsed.hasExplicitNonLatestTag {
                hasExplicitNonLatestTag = true
            }
        }

        return NormalizedIdentifierSet(
            exactKeys: exactKeys,
            untaggedRepoKeys: untaggedRepoKeys,
            hasExplicitNonLatestTag: hasExplicitNonLatestTag
        )
    }

    private static func modelIdentifierFromPath(
        _ rawPath: String,
        source: LocalModelStorageSource?
    ) -> String? {
        let trimmed = rawPath.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let pathText: String
        if trimmed.lowercased().hasPrefix("file://"),
           let url = URL(string: trimmed),
           url.isFileURL {
            pathText = url.path
        } else {
            pathText = trimmed
        }

        let components = pathText
            .split(separator: "/")
            .map(String.init)
            .filter { !$0.isEmpty && $0 != "~" }
        guard !components.isEmpty else { return nil }

        // Prefer HuggingFace hub `models--org--repo` component over nested `snapshots/<hash>`.
        if let hfComponent = components.reversed().first(where: { $0.hasPrefix("models--") }) {
            return hfComponent
        }

        // For Ollama manifest paths, rely on `ollamaTag` rather than the leaf tag filename (`latest`).
        if source == .ollama {
            return nil
        }

        let last = components.last!
        if last == "snapshots" || last == "blobs" || looksLikeHexRevision(last) {
            return nil
        }
        return last
    }

    private static func looksLikeHexRevision(_ value: String) -> Bool {
        value.count >= 32 && value.allSatisfy(\.isHexDigit)
    }

    private static func tokenizeShellArguments(_ rawArguments: String) -> [String] {
        var tokens: [String] = []
        var current = ""
        var activeQuote: Character?
        var escaping = false

        for ch in rawArguments {
            if escaping {
                current.append(ch)
                escaping = false
                continue
            }
            if ch == "\\", activeQuote != "'" {
                escaping = true
                continue
            }
            if let quote = activeQuote {
                if ch == quote {
                    activeQuote = nil
                } else {
                    current.append(ch)
                }
                continue
            }
            if ch == "\"" || ch == "'" {
                activeQuote = ch
                continue
            }
            if ch.isWhitespace {
                if !current.isEmpty {
                    tokens.append(current)
                    current = ""
                }
            } else {
                current.append(ch)
            }
        }
        if !current.isEmpty {
            tokens.append(current)
        }
        return tokens
    }
}
