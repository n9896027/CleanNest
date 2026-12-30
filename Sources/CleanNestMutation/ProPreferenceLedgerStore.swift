import CleanNestCore
import Foundation

public enum ProPreferenceLedgerError: LocalizedError, Equatable, Sendable {
    case nonMonotonicMutationForbidden(String)
    case persistenceFailed(String)

    public var errorDescription: String? {
        switch self {
        case .nonMonotonicMutationForbidden(let detail):
            return detail
        case .persistenceFailed(let detail):
            return "保护白名单账本落盘失败：\(detail)"
        }
    }
}

/// Thread-safe, `0600` `O_NOFOLLOW` persistent store for the local cross-AI
/// protection shield and retention floor ledger.
public final class ProPreferenceLedgerStore: @unchecked Sendable {
    public let storageURL: URL
    public let evolutionMemoryURL: URL?
    private let lock = NSLock()
    private var cached: ProPreferenceLedger?

    public init(
        storageURL: URL = CleanNestDataPaths.proPreferenceLedger(),
        evolutionMemoryURL: URL? = CleanNestDataPaths.evolutionMemory()
    ) {
        self.storageURL = storageURL.standardizedFileURL
        self.evolutionMemoryURL = evolutionMemoryURL?.standardizedFileURL
    }

    /// Loads the effective preference ledger with `EvolutionMemory` `preferKeep` signals merged in.
    public func loadEffectiveLedger() -> ProPreferenceLedger {
        load(mergingEvolutionMemory: true)
    }

    public func load(mergingEvolutionMemory: Bool = true) -> ProPreferenceLedger {
        lock.lock()
        let base: ProPreferenceLedger
        if let cached {
            base = cached
        } else {
            let loaded = readFromDisk() ?? ProPreferenceLedger()
            cached = loaded
            base = loaded
        }
        lock.unlock()

        guard mergingEvolutionMemory,
              let evolutionMemoryURL,
              let memory = try? EvolutionMemoryPersistence.load(from: evolutionMemoryURL) else {
            return base
        }
        return base.mergingExplicitKeepSignals(from: memory)
    }

    /// Full GUI-side replacement (supports adding and removing shields or toggling Tier 0 pre-authorizations).
    @discardableResult
    public func save(_ ledger: ProPreferenceLedger) throws -> ProPreferenceLedger {
        lock.lock()
        defer { lock.unlock() }
        var normalized = ledger
        normalized.updatedAt = Date()
        try writeToDisk(normalized)
        cached = normalized
        NotificationCenter.default.post(name: .cleanNestProPreferenceLedgerDidChange, object: nil)
        return normalized
    }

    @discardableResult
    public func mutateGUI(_ body: (inout ProPreferenceLedger) -> Void) throws -> ProPreferenceLedger {
        lock.lock()
        defer { lock.unlock() }
        var current = cached ?? readFromDisk() ?? ProPreferenceLedger()
        body(&current)
        current.updatedAt = Date()
        try writeToDisk(current)
        cached = current
        NotificationCenter.default.post(name: .cleanNestProPreferenceLedgerDidChange, object: nil)
        return current
    }

    /// Strictly monotonic MCP mutation: may only add shields or raise retention days.
    /// Never removes a shield, lowers retention days, or enables Tier 0 domains.
    @discardableResult
    public func addShieldFromMCP(
        pathPrefix: String? = nil,
        modelFamilyKey: String? = nil,
        gitRepoRoot: String? = nil,
        now: Date = Date()
    ) throws -> ProPreferenceLedger {
        lock.lock()
        defer { lock.unlock() }
        var current = cached ?? readFromDisk() ?? ProPreferenceLedger()
        var mutated = false
        if let pathPrefix, !pathPrefix.isEmpty {
            let before = current.protectedPathPrefixes
            current.addPathShield(pathPrefix, now: now)
            if current.protectedPathPrefixes != before { mutated = true }
        }
        if let modelFamilyKey, !modelFamilyKey.isEmpty {
            let before = current.protectedModelFamilies
            current.addModelFamilyShield(modelFamilyKey, now: now)
            if current.protectedModelFamilies != before { mutated = true }
        }
        if let gitRepoRoot, !gitRepoRoot.isEmpty {
            let before = current.protectedGitRepoRoots
            current.addGitRepoShield(gitRepoRoot, now: now)
            if current.protectedGitRepoRoots != before { mutated = true }
        }
        if mutated {
            try writeToDisk(current)
            cached = current
            NotificationCenter.default.post(name: .cleanNestProPreferenceLedgerDidChange, object: nil)
        }
        return current
    }

    /// Strictly monotonic retention floor increase from MCP. Refuses any request that
    /// attempts to lower or match an existing higher retention floor.
    @discardableResult
    public func raiseRetentionDaysFromMCP(
        for domain: ProAutopilotDomain,
        to days: Int,
        now: Date = Date()
    ) throws -> ProPreferenceLedger {
        lock.lock()
        defer { lock.unlock() }
        var current = cached ?? readFromDisk() ?? ProPreferenceLedger()
        let existing = current.retentionDaysByDomain[domain.rawValue] ?? 0
        guard days > existing else {
            throw ProPreferenceLedgerError.nonMonotonicMutationForbidden(
                "MCP 保护策略仅允许收紧：\(domain.rawValue) 当前保留天数已为 \(existing) 天，禁止降低或放宽至 \(days) 天。"
            )
        }
        _ = current.raiseRetentionDays(for: domain, to: days, now: now)
        try writeToDisk(current)
        cached = current
        NotificationCenter.default.post(name: .cleanNestProPreferenceLedgerDidChange, object: nil)
        return current
    }

    private func readFromDisk() -> ProPreferenceLedger? {
        guard let data = ProSecureFileIO.readBoundedRegularFile(at: storageURL, maxBytes: 256 * 1_024) else {
            return nil
        }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        guard let decoded = try? decoder.decode(ProPreferenceLedger.self, from: data),
              decoded.schemaVersion == ProPreferenceLedger.currentSchemaVersion else {
            return nil
        }
        return decoded
    }

    private func writeToDisk(_ ledger: ProPreferenceLedger) throws {
        do {
            let encoder = JSONEncoder()
            encoder.dateEncodingStrategy = .iso8601
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            let data = try encoder.encode(ledger)
            try ProSecureFileIO.atomicWrite0600(data: data, to: storageURL)
        } catch {
            throw ProPreferenceLedgerError.persistenceFailed(error.localizedDescription)
        }
    }
}
