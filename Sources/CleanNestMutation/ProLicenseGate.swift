import CleanNestCore
import CleanNestThermalContract
import Darwin
import Foundation

// MARK: - Pro License Gate Errors

public enum ProLicenseGateError: LocalizedError, Equatable, Sendable {
    case proLicenseRequired
    case teamPackRequired(currentTier: ProLicenseTier)

    public var errorDescription: String? {
        switch self {
        case .proLicenseRequired:
            return "该功能需要有效的 CleanNest Pro 离线许可（CN1 凭证）才可执行。"
        case .teamPackRequired(let currentTier):
            return "批量应用团队策略包需要「团队席位版（team_pack）」离线许可；当前激活档位为「\(currentTier.displayNameZh)」，请升级至团队席位版后重试。"
        }
    }
}

// MARK: - Local Offline CN1 License Gate

/// Fast, zero-network, zero-XPC local CN1 license gate shared by all Pro mutation executors.
public struct ProLicenseGate: Sendable {
    private let store: ThermalLicenseStoreControlling

    public init(store: ThermalLicenseStoreControlling = LiveThermalLicenseStore()) {
        self.store = store
    }

    public init(licenseStore: CN1LicenseStore) {
        self.store = DirectCN1LicenseStoreAdapter(store: licenseStore)
    }

    /// Lightweight read-only overview safe for cold-start `bootstrap()` (< 1 ms, zero network/XPC).
    public func currentOverview() -> ProLicenseOverview {
        guard let status = store.status() else {
            return .unlicensed
        }
        let tier: ProLicenseTier
        switch status.tier {
        case .foundingPro:
            tier = .foundingPro
        case .teamPack:
            tier = .teamPack
        }
        return ProLicenseOverview(
            tier: tier,
            seats: status.seats,
            maskedLicenseID: status.maskedLicenseID,
            issuedAt: status.issuedAt
        )
    }

    /// Allows `.foundingPro` or `.teamPack`; fails closed otherwise.
    @discardableResult
    public func requireProLicense() throws -> CN1ActivationStatus {
        guard let verified = store.verifiedCredential() else {
            throw ProLicenseGateError.proLicenseRequired
        }
        return verified.status
    }

    /// Allows `.teamPack` exclusively; `.foundingPro` receives a clear tier-upgrade error.
    @discardableResult
    public func requireTeamPackLicense() throws -> CN1ActivationStatus {
        guard let verified = store.verifiedCredential() else {
            throw ProLicenseGateError.proLicenseRequired
        }
        guard verified.status.tier == .teamPack else {
            throw ProLicenseGateError.teamPackRequired(currentTier: .foundingPro)
        }
        return verified.status
    }
}

private struct DirectCN1LicenseStoreAdapter: ThermalLicenseStoreControlling {
    let store: CN1LicenseStore

    func status() -> CN1ActivationStatus? {
        store.status()
    }

    func verifiedCredential() -> (credential: String, status: CN1ActivationStatus)? {
        store.verifiedCredential()
    }

    func activate(_ credential: String) throws -> CN1ActivationStatus {
        try store.activate(credential)
    }

    func remove() throws {
        try store.remove()
    }
}

// MARK: - Internal Fail-Closed 0600 O_NOFOLLOW Persistence Helper

internal enum ProSecureFileIOError: LocalizedError, Equatable, Sendable {
    case symlinkTargetRejected
    case unusableDirectory
    case writeFailed(Int32)
    case readFailed

    var errorDescription: String? {
        switch self {
        case .symlinkTargetRejected:
            return "目标路径为符号链接，已拒绝写入或读取以防止安全越界。"
        case .unusableDirectory:
            return "目标父目录不可用或包含非目录项。"
        case .writeFailed(let code):
            return "安全原子写入失败（errno=\(code)）。"
        case .readFailed:
            return "无法安全读取常规文件内容。"
        }
    }
}

internal enum ProSecureFileIO {
    /// Ensures `directory` exists as a real non-symlink directory with `0700` permissions.
    static func ensureSafeDirectory0700(_ directory: URL) throws {
        let standardized = directory.standardizedFileURL
        var st = stat()
        if standardized.path.withCString({ Darwin.lstat($0, &st) }) == 0 {
            guard (st.st_mode & S_IFMT) == S_IFDIR else {
                throw ProSecureFileIOError.unusableDirectory
            }
        } else {
            try FileManager.default.createDirectory(
                at: standardized,
                withIntermediateDirectories: true,
                attributes: [.posixPermissions: 0o700]
            )
        }
        var postStat = stat()
        guard standardized.path.withCString({ Darwin.lstat($0, &postStat) }) == 0,
              (postStat.st_mode & S_IFMT) == S_IFDIR else {
            throw ProSecureFileIOError.unusableDirectory
        }
        _ = standardized.path.withCString { Darwin.chmod($0, 0o700) }
    }

    /// Atomically writes `data` to `destination` via an `O_NOFOLLOW | O_EXCL` `0600` temp file,
    /// `fchmod(0600)`, `fsync`, and POSIX `rename`. Refuses symlink destinations.
    static func atomicWrite0600(data: Data, to destination: URL) throws {
        let standardized = destination.standardizedFileURL
        let directory = standardized.deletingLastPathComponent()
        try ensureSafeDirectory0700(directory)

        var destStat = stat()
        if standardized.path.withCString({ Darwin.lstat($0, &destStat) }) == 0,
           (destStat.st_mode & S_IFMT) == S_IFLNK {
            throw ProSecureFileIOError.symlinkTargetRejected
        }

        let tempURL = directory.appendingPathComponent(
            ".cleannest-pro-\(UUID().uuidString).tmp",
            isDirectory: false
        )
        let fd = tempURL.path.withCString { path in
            Darwin.open(path, O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW | O_CLOEXEC, 0o600)
        }
        guard fd >= 0 else {
            throw ProSecureFileIOError.writeFailed(errno)
        }

        var closed = false
        let cleanup = {
            if !closed {
                Darwin.close(fd)
                closed = true
            }
            _ = tempURL.path.withCString { Darwin.unlink($0) }
        }

        let bytes = Array(data)
        var written = 0
        while written < bytes.count {
            let chunk = bytes.withUnsafeBytes { raw -> Int in
                guard let base = raw.baseAddress else { return -1 }
                return Darwin.write(fd, base.advanced(by: written), bytes.count - written)
            }
            if chunk < 0 {
                if errno == EINTR { continue }
                let err = errno
                cleanup()
                throw ProSecureFileIOError.writeFailed(err)
            }
            written += chunk
        }

        guard Darwin.fchmod(fd, 0o600) == 0,
              Darwin.fsync(fd) == 0 else {
            let err = errno
            cleanup()
            throw ProSecureFileIOError.writeFailed(err)
        }
        guard Darwin.close(fd) == 0 else {
            let err = errno
            closed = true
            _ = tempURL.path.withCString { Darwin.unlink($0) }
            throw ProSecureFileIOError.writeFailed(err)
        }
        closed = true

        // Re-check destination is not a symlink right before rename.
        var preRenameStat = stat()
        if standardized.path.withCString({ Darwin.lstat($0, &preRenameStat) }) == 0,
           (preRenameStat.st_mode & S_IFMT) == S_IFLNK {
            _ = tempURL.path.withCString { Darwin.unlink($0) }
            throw ProSecureFileIOError.symlinkTargetRejected
        }

        let renamed = tempURL.path.withCString { src in
            standardized.path.withCString { dst in
                Darwin.rename(src, dst)
            }
        }
        guard renamed == 0 else {
            let err = errno
            _ = tempURL.path.withCString { Darwin.unlink($0) }
            throw ProSecureFileIOError.writeFailed(err)
        }
    }

    /// Reads a regular file via `O_RDONLY | O_NOFOLLOW | O_CLOEXEC` with a hard byte bound.
    static func readBoundedRegularFile(at url: URL, maxBytes: Int = 4_194_304) -> Data? {
        let standardized = url.standardizedFileURL
        let fd = standardized.path.withCString { path in
            Darwin.open(path, O_RDONLY | O_NOFOLLOW | O_CLOEXEC)
        }
        guard fd >= 0 else { return nil }
        defer { Darwin.close(fd) }

        var st = stat()
        guard Darwin.fstat(fd, &st) == 0,
              (st.st_mode & S_IFMT) == S_IFREG,
              st.st_size >= 0,
              st.st_size <= Int64(maxBytes) else {
            return nil
        }

        let expectedSize = Int(st.st_size)
        if expectedSize == 0 { return Data() }

        var buffer = [UInt8](repeating: 0, count: expectedSize)
        var total = 0
        while total < expectedSize {
            let count = buffer.withUnsafeMutableBytes { raw -> Int in
                guard let base = raw.baseAddress else { return -1 }
                return Darwin.read(fd, base.advanced(by: total), expectedSize - total)
            }
            if count < 0 {
                if errno == EINTR { continue }
                return nil
            }
            if count == 0 { break }
            total += count
        }
        return Data(buffer.prefix(total))
    }

    /// Safely removes a regular non-symlink file if present.
    static func unlinkRegularFileIfPresent(at url: URL) {
        let standardized = url.standardizedFileURL
        var st = stat()
        guard standardized.path.withCString({ Darwin.lstat($0, &st) }) == 0,
              (st.st_mode & S_IFMT) == S_IFREG else {
            return
        }
        _ = standardized.path.withCString { Darwin.unlink($0) }
    }
}
