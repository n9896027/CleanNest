import Foundation
import CleanNestCore

public struct CN1ActivationStatus: Equatable, Sendable {
    public let tier: CN1LicenseTier
    public let seats: Int
    public let maskedLicenseID: String
    public let issuedAt: Date

    public init(claims: CN1LicenseClaims) {
        tier = claims.tier
        seats = claims.seats
        maskedLicenseID = claims.maskedLicenseID
        issuedAt = claims.issuedAt
    }
}

public enum CN1LicenseStoreError: Error, Equatable {
    case invalidCredential
    case unusableDirectory
    case storageFailed
}

/// Local activation file. The stored bytes are the credential itself; logs and
/// thrown errors never include that credential or the full license id.
public struct CN1LicenseStore {
    private let fileURL: URL
    private let verifier: CN1LicenseVerifier
    private let fileManager: FileManager

    public init(
        directory: URL,
        verifier: CN1LicenseVerifier,
        fileManager: FileManager = .default
    ) {
        fileURL = directory.appendingPathComponent("offline-license.cn1", isDirectory: false)
        self.verifier = verifier
        self.fileManager = fileManager
    }

    public static func live(fileManager: FileManager = .default) throws -> CN1LicenseStore {
        CN1LicenseStore(
            directory: CleanNestDataPaths.applicationSupportDirectory(fileManager: fileManager),
            verifier: try CN1LicenseVerifier()
        )
    }

    public func status() -> CN1ActivationStatus? {
        guard let data = try? Data(contentsOf: fileURL),
              let credential = String(data: data, encoding: .utf8),
              let claims = try? verifier.verify(credential) else {
            return nil
        }
        return CN1ActivationStatus(claims: claims)
    }

    public func activate(_ credential: String) throws -> CN1ActivationStatus {
        let claims: CN1LicenseClaims
        do {
            claims = try verifier.verify(credential)
        } catch {
            throw CN1LicenseStoreError.invalidCredential
        }
        let cleaned = credential.unicodeScalars.filter { scalar in
            !CharacterSet.whitespacesAndNewlines.contains(scalar)
        }
        let stored = String(String.UnicodeScalarView(cleaned))
        guard let data = stored.data(using: .utf8) else {
            throw CN1LicenseStoreError.storageFailed
        }
        let directory = fileURL.deletingLastPathComponent()
        do {
            try fileManager.createDirectory(at: directory, withIntermediateDirectories: true)
            try fileManager.setAttributes([.posixPermissions: 0o700], ofItemAtPath: directory.path)
            try data.write(to: fileURL, options: .atomic)
            try fileManager.setAttributes([.posixPermissions: 0o600], ofItemAtPath: fileURL.path)
        } catch {
            throw CN1LicenseStoreError.storageFailed
        }
        return CN1ActivationStatus(claims: claims)
    }

    public func remove() throws {
        guard fileManager.fileExists(atPath: fileURL.path) else { return }
        do {
            try fileManager.removeItem(at: fileURL)
        } catch {
            throw CN1LicenseStoreError.storageFailed
        }
    }
}
