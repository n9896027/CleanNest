import Foundation

/// Single-source descriptor for a read-only MCP tool exposed by `CleanNestMCP`.
public struct ReadOnlyMCPToolDescriptor: Identifiable, Equatable, Sendable {
    public enum Category: String, CaseIterable, Codable, Sendable {
        case serviceAndMonitoring
        case storageAndLedger
        case modelsAndDeveloper
    }

    public let name: String
    public let title: String
    public let description: String
    public let category: Category
    public let properties: [String: JSONValue]
    public let isReadOnly: Bool

    public var id: String { name }

    public init(
        name: String,
        title: String,
        description: String,
        category: Category,
        properties: [String: JSONValue] = [:]
    ) {
        self.name = name
        self.title = title
        self.description = description
        self.category = category
        self.properties = properties
        self.isReadOnly = true
    }
}

/// Single-source descriptor for a read-only CLI command exposed by `cleannest`.
public struct ReadOnlyCLICommandDescriptor: Identifiable, Equatable, Sendable {
    public let verb: String
    public let summary: String
    public let supportsJSON: Bool
    public let isReadOnly: Bool

    public var id: String { verb }

    public init(verb: String, summary: String, supportsJSON: Bool) {
        self.verb = verb
        self.summary = summary
        self.supportsJSON = supportsJSON
        self.isReadOnly = true
    }
}

/// Distinguishes local setup changes performed inside the desktop app from the strictly read-only
/// CLI and MCP tools exposed to external agents or terminals.
public enum LocalIntegrationMutationScope: String, CaseIterable, Codable, Sendable {
    case cliSymlinkManagement
    case mcpClientConfigRegistration
}

public struct ReadOnlyIntegrationSummary: Equatable, Sendable {
    public let mcpToolCount: Int
    public let cliCommandCount: Int
    public let supportedClientCount: Int
    public let registeredClientCount: Int
    public let allExposedToolsAreReadOnly: Bool
    public let localSetupMutationScopes: [LocalIntegrationMutationScope]

    public init(
        mcpToolCount: Int,
        cliCommandCount: Int,
        supportedClientCount: Int,
        registeredClientCount: Int,
        allExposedToolsAreReadOnly: Bool,
        localSetupMutationScopes: [LocalIntegrationMutationScope]
    ) {
        self.mcpToolCount = mcpToolCount
        self.cliCommandCount = cliCommandCount
        self.supportedClientCount = supportedClientCount
        self.registeredClientCount = registeredClientCount
        self.allExposedToolsAreReadOnly = allExposedToolsAreReadOnly
        self.localSetupMutationScopes = localSetupMutationScopes
    }
}

/// Single source of truth for CLI and MCP read-only capability counts and descriptors.
public enum ReadOnlyIntegrationCatalog {
    public static var mcpTools: [ReadOnlyMCPToolDescriptor] {
        ReadOnlyMCPServer.toolDescriptors
    }

    public static var uniqueMCPToolNames: Set<String> {
        Set(mcpTools.map(\.name))
    }

    public static var mcpToolCount: Int {
        uniqueMCPToolNames.count
    }

    public static let cliCommands: [ReadOnlyCLICommandDescriptor] = [
        .init(verb: "status", summary: "Read latest Mac health and unified memory summary", supportsJSON: true),
        .init(verb: "ports", summary: "Read local listening TCP ports and Git worktree attribution", supportsJSON: true),
        .init(verb: "orphans", summary: "Read Agent/MCP process topology and orphan candidates", supportsJSON: true),
        .init(verb: "doctor", summary: "Read Mac hardware longevity and dev environment diagnostics", supportsJSON: true),
        .init(verb: "containers", summary: "Read container virtual disks and Xcode Simulator footprint", supportsJSON: true),
        .init(verb: "advisor", summary: "Read 7-dimension space-saving advisor summary", supportsJSON: true),
        .init(verb: "ade", summary: "Read ADE prompt-context tax and skill drift audit", supportsJSON: true),
        .init(verb: "scan", summary: "Read cached or bounded dry-run cleanup candidate preview", supportsJSON: true),
        .init(verb: "version", summary: "Print CleanNest CLI version", supportsJSON: true),
        .init(verb: "help", summary: "Print read-only CLI usage help", supportsJSON: false)
    ]

    public static var cliCommandVerbs: Set<String> {
        Set(cliCommands.map(\.verb))
    }

    public static var cliCommandCount: Int {
        cliCommandVerbs.count
    }

    public static var supportedClients: [ManagedMCPClientKind] {
        ManagedMCPClientKind.allCases
    }

    public static var supportedClientCount: Int {
        supportedClients.count
    }

    public static var allExposedToolsAreReadOnly: Bool {
        mcpTools.allSatisfy(\.isReadOnly) && cliCommands.allSatisfy(\.isReadOnly)
    }

    public static func summary(clientStatuses: [MCPClientStatusSummary] = []) -> ReadOnlyIntegrationSummary {
        let registeredCount = clientStatuses.filter(\.state.hasAnyRegistration).count
        return ReadOnlyIntegrationSummary(
            mcpToolCount: mcpToolCount,
            cliCommandCount: cliCommandCount,
            supportedClientCount: supportedClientCount,
            registeredClientCount: registeredCount,
            allExposedToolsAreReadOnly: allExposedToolsAreReadOnly,
            localSetupMutationScopes: LocalIntegrationMutationScope.allCases
        )
    }
}
