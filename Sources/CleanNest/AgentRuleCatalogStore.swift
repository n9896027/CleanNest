import CryptoKit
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
    case installFailed(String)

    var errorDescription: String? {
        switch self {
        case .invalidBundle: return "所选项目不是有效的 CleanNest 规则包。"
        case .symbolicLink: return "规则包或规则文件是符号链接，已拒绝导入。"
        case .unsignedBundle(let detail): return CNL10n.format("规则包签名无效：%@", String(describing: detail))
        case .signerMismatch: return "规则包与当前 CleanNest 不是同一签名者，已拒绝导入。"
        case .missingCatalog: return "规则包缺少 Contents/Resources/AgentRules.json。"
        case .catalogTooLarge: return "规则文件超过 1 MB 安全上限。"
        case .staleCatalog: return AgentRuleCatalogUpdateClient.UpdateError.olderThanCurrent.localizedDescription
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

    var installedBundleURL: URL { directory.appendingPathComponent("AgentRules.bundle", isDirectory: true) }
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

    private func readFloor() throws -> Floor {
        guard try exists(floorURL) else { return try Floor(.builtIn) }
        let values = try floorURL.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey])
        guard values.isRegularFile == true, values.isSymbolicLink == false,
              (values.fileSize ?? Int.max) <= 4096 else { throw AgentRuleCatalogStoreError.invalidBundle }
        let floor = try JSONDecoder().decode(Floor.self, from: Data(contentsOf: floorURL))
        guard floor.digest.count == 32 else { throw AgentRuleCatalogStoreError.invalidBundle }
        return floor
    }

    private func persist(_ floor: Floor) throws {
        try JSONEncoder().encode(floor).write(to: floorURL, options: .atomic)
    }

    func load() -> (AgentRuleCatalog, AgentRuleCatalogSource, String) {
        Self.installLock.lock()
        defer { Self.installLock.unlock() }
        do {
            let floor = try readFloor()
            guard try exists(installedBundleURL) else {
                // Preserve the reset action if the bundle vanished after acceptance.
                if try exists(floorURL) { throw AgentRuleCatalogStoreError.missingCatalog }
                return (.builtIn, .builtIn, "正在使用随 App 发布并经过测试的内置规则。")
            }
            let catalog = try verifiedCatalog(at: installedBundleURL)
            let identity = try Floor(catalog)
            guard AgentRuleCatalogRollbackPolicy.allowsLoad(candidate: catalog),
                  floor.accepts(identity) else { throw AgentRuleCatalogStoreError.staleCatalog }
            // Migrate previously accepted bundles on first verified load.
            if identity != floor { try persist(identity) }
            return (catalog, .signedBundle(installedBundleURL), "外部规则签名与内容校验均已通过。")
        } catch {
            return (.builtIn, .rejectedBundle(installedBundleURL), CNL10n.format("外部规则未通过校验，已失败关闭并回退内置规则：%@", String(describing: error.localizedDescription)))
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
        Self.installLock.lock()
        defer { Self.installLock.unlock() }
        guard Self.generations[directory] == operation.start,
              ["bundle", "cleannestrules"].contains(source.pathExtension.lowercased()) else {
            throw AgentRuleCatalogStoreError.invalidBundle
        }
        let source = source.standardizedFileURL
        guard try inspect(source: source) == expected else { throw AgentRuleCatalogStoreError.staleCatalog }
        try fileManager.createDirectory(at: directory, withIntermediateDirectories: true,
                                        attributes: [.posixPermissions: 0o700])
        let staging = temporaryBundle()
        let backup = temporaryBundle()
        defer { try? fileManager.removeItem(at: staging) }
        try fileManager.copyItem(at: source, to: staging)
        let staged = try verifiedCatalog(at: staging)
        let floor = try readFloor()
        // Only ENOENT means absent. A rejected signature/schema requires explicit
        // reset; propagate I/O errors unchanged so a retry cannot lower the floor.
        let installed = try exists(installedBundleURL) ? try verifiedCatalog(at: installedBundleURL) : nil
        let policy = AgentRuleCatalogRollbackPolicy.self
        guard policy.allowsInstall(candidate: expected, staged: staged, installed: installed),
              floor.accepts(try Floor(staged)) else { throw AgentRuleCatalogStoreError.staleCatalog }

        if installed != nil { try fileManager.moveItem(at: installedBundleURL, to: backup) }
        do {
            try fileManager.moveItem(at: staging, to: installedBundleURL)
            let final = try verifiedCatalog(at: installedBundleURL)
            let identity = try Floor(final)
            guard final == staged, final == expected, floor.accepts(identity),
                  policy.allowsInstall(candidate: expected, staged: final, installed: installed) else {
                throw AgentRuleCatalogStoreError.staleCatalog
            }
            try persist(identity)
            Self.generations[directory] = operation.id
            if installed != nil { try? fileManager.removeItem(at: backup) }
            return final
        } catch {
            // Keep the backup if the filesystem itself refuses restoration.
            let failed = temporaryBundle()
            if try exists(installedBundleURL) { try fileManager.moveItem(at: installedBundleURL, to: failed) }
            if installed != nil { try fileManager.moveItem(at: backup, to: installedBundleURL) }
            try? fileManager.removeItem(at: failed)
            throw error
        }
    }

    private func temporaryBundle() -> URL {
        directory.appendingPathComponent(".AgentRules-\(UUID()).bundle", isDirectory: true)
    }

    func reset() throws {
        Self.installLock.lock()
        defer { Self.installLock.unlock() }
        let backup = temporaryBundle()
        let present = try exists(installedBundleURL)
        if present { try fileManager.moveItem(at: installedBundleURL, to: backup) }
        do {
            // Absence of the floor explicitly restores the current built-in baseline.
            if try exists(floorURL) { try fileManager.removeItem(at: floorURL) }
        } catch {
            if present { try fileManager.moveItem(at: backup, to: installedBundleURL) }
            throw error
        }
        Self.generations[directory] = UUID()
        if present { try? fileManager.removeItem(at: backup) }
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
