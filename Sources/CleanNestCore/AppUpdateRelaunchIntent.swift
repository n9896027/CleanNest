import Foundation

/// Persisted user-facing launch mode captured right before opening the macOS Installer.
public enum AppUpdateRelaunchMode: String, Codable, Equatable, Sendable {
    case menubarOnly
    case window
}

/// Short-lived, fail-closed intent beacon written to `~/Library/Caches/CleanNest/Updates/relaunch-intent.json`
/// immediately before handing a verified `.pkg` to macOS Installer.
///
/// The postinstall script only inspects this file as the console user (never dereferenced as root)
/// to decide whether an automated relaunch should restore the app in menu-bar-only or window mode.
public struct AppUpdateRelaunchIntent: Codable, Equatable, Sendable {
    public static let currentSchemaVersion = 1
    public static let defaultTTLSeconds = 1800
    public static let maximumTTLSeconds = defaultTTLSeconds
    public static let fileName = "relaunch-intent.json"

    public let schemaVersion: Int
    public let targetVersion: String
    public let targetBuild: String?
    public let createdAtEpoch: Int64
    public let ttlSeconds: Int
    public let launchMode: AppUpdateRelaunchMode
    public let sourcePID: Int32

    public init(
        schemaVersion: Int = AppUpdateRelaunchIntent.currentSchemaVersion,
        targetVersion: String,
        targetBuild: String? = nil,
        createdAtEpoch: Int64 = Int64(Date().timeIntervalSince1970),
        ttlSeconds: Int = AppUpdateRelaunchIntent.defaultTTLSeconds,
        launchMode: AppUpdateRelaunchMode,
        sourcePID: Int32 = ProcessInfo.processInfo.processIdentifier
    ) {
        self.schemaVersion = schemaVersion
        self.targetVersion = targetVersion
        self.targetBuild = targetBuild
        self.createdAtEpoch = createdAtEpoch
        self.ttlSeconds = ttlSeconds
        self.launchMode = launchMode
        self.sourcePID = sourcePID
    }

    public func isValid(at nowEpoch: Int64 = Int64(Date().timeIntervalSince1970)) -> Bool {
        guard schemaVersion == Self.currentSchemaVersion else { return false }
        guard let version = SemanticVersion(parsing: targetVersion),
              version.description == targetVersion, version.prereleaseIdentifiers.isEmpty else { return false }
        if let targetBuild, AppUpdatePolicy.parseBuildNumber(targetBuild) == nil { return false }
        guard ttlSeconds > 0, ttlSeconds <= Self.maximumTTLSeconds,
              sourcePID > 0, createdAtEpoch > 0, nowEpoch >= createdAtEpoch else { return false }
        return nowEpoch - createdAtEpoch < Int64(ttlSeconds)
    }
}

/// Short-lived lock file written to `~/Library/Caches/CleanNest/Updates/active-write-lock.json`
/// while CleanNest has an active destructive or write operation.
///
/// The installer `preinstall` script inspects this file strictly as the console user
/// (never dereferenced as root) and refuses to terminate a live process that owns a valid lock.
public struct AppUpdateActiveWriteLock: Codable, Equatable, Sendable {
    public static let currentSchemaVersion = 1
    public static let defaultTTLSeconds = 900
    public static let maximumTTLSeconds = 3600
    public static let fileName = "active-write-lock.json"

    public let schemaVersion: Int
    public let pid: Int32
    public let createdAtEpoch: Int64
    public let ttlSeconds: Int
    public let operationSummary: String

    public init(
        schemaVersion: Int = AppUpdateActiveWriteLock.currentSchemaVersion,
        pid: Int32 = ProcessInfo.processInfo.processIdentifier,
        createdAtEpoch: Int64 = Int64(Date().timeIntervalSince1970),
        ttlSeconds: Int = AppUpdateActiveWriteLock.defaultTTLSeconds,
        operationSummary: String
    ) {
        self.schemaVersion = schemaVersion
        self.pid = pid
        self.createdAtEpoch = createdAtEpoch
        self.ttlSeconds = ttlSeconds
        self.operationSummary = Self.sanitizedSummary(operationSummary)
    }

    public static func sanitizedSummary(_ raw: String) -> String {
        let collapsed = raw
            .replacingOccurrences(of: "\r", with: " ")
            .replacingOccurrences(of: "\n", with: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        if collapsed.isEmpty {
            return "Active CleanNest write task"
        }
        return String(collapsed.prefix(240))
    }

    public func isValid(at nowEpoch: Int64 = Int64(Date().timeIntervalSince1970)) -> Bool {
        guard schemaVersion == Self.currentSchemaVersion else { return false }
        guard pid > 0, ttlSeconds > 0, ttlSeconds <= Self.maximumTTLSeconds,
              createdAtEpoch > 0, nowEpoch >= createdAtEpoch else { return false }
        guard !operationSummary.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return false
        }
        return nowEpoch - createdAtEpoch < Int64(ttlSeconds)
    }
}

/// Summary of stale update cache cleanup performed when CleanNest is already up to date.
public struct AppUpdateCacheCleanupResult: Equatable, Sendable {
    public let removedPackageFiles: [String]
    public let removedStaleIntent: Bool
    public let removedStaleWriteLock: Bool

    public init(
        removedPackageFiles: [String] = [],
        removedStaleIntent: Bool = false,
        removedStaleWriteLock: Bool = false
    ) {
        self.removedPackageFiles = removedPackageFiles
        self.removedStaleIntent = removedStaleIntent
        self.removedStaleWriteLock = removedStaleWriteLock
    }

    public var removedAnything: Bool {
        !removedPackageFiles.isEmpty || removedStaleIntent || removedStaleWriteLock
    }
}
