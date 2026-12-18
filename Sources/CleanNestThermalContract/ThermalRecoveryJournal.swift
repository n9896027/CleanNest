import Darwin
import Foundation

public enum ThermalRecoveryJournalState: Equatable, Sendable {
    case clean
    case pending(Set<Int>)
    case corrupted
}

public protocol ThermalRecoveryJournalProtocol: AnyObject, Sendable {
    func loadState() -> ThermalRecoveryJournalState
    @discardableResult
    func recordPendingFans(_ fans: Set<Int>) -> Bool
    @discardableResult
    func clear() -> Bool
}

/// Write-ahead persistent lease journal for the privileged thermal helper.
///
/// Before the daemon changes any fan to manual mode, it atomically records the
/// fan index here (`0700` directory, `0600` file, symlinks rejected). The
/// marker is removed only after every controlled fan has been read back in
/// automatic mode. If the daemon crashes or is killed mid-lease, `launchd`
/// restarts it and startup reconciliation restores every recorded fan without
/// waiting for the GUI app.
public final class ThermalRecoveryJournal: ThermalRecoveryJournalProtocol, @unchecked Sendable {
    public static let defaultDirectoryURL = URL(
        fileURLWithPath: "/var/db/com.zone.cleannest.thermal-helper",
        isDirectory: true
    )

    private struct Record: Codable {
        let version: Int
        let pendingFans: [Int]
    }

    private static let fileName = "pending-fans.json"
    private static let maximumJournalBytes = 4096

    private let directoryURL: URL
    private let fileURL: URL

    public init(directoryURL: URL = ThermalRecoveryJournal.defaultDirectoryURL) {
        self.directoryURL = directoryURL
        self.fileURL = directoryURL.appendingPathComponent(Self.fileName, isDirectory: false)
    }

    public static func live() -> ThermalRecoveryJournal {
        ThermalRecoveryJournal(directoryURL: defaultDirectoryURL)
    }

    public func loadState() -> ThermalRecoveryJournalState {
        var dirStat = stat()
        let dirExists = directoryURL.path.withCString { Darwin.lstat($0, &dirStat) == 0 }
        if !dirExists {
            return errno == ENOENT ? .clean : .corrupted
        }
        guard (dirStat.st_mode & S_IFMT) == S_IFDIR else {
            return .corrupted
        }

        var fileStat = stat()
        let fileExists = fileURL.path.withCString { Darwin.lstat($0, &fileStat) == 0 }
        if !fileExists {
            return errno == ENOENT ? .clean : .corrupted
        }
        guard (fileStat.st_mode & S_IFMT) == S_IFREG,
              fileStat.st_size > 0,
              fileStat.st_size <= Int64(Self.maximumJournalBytes) else {
            return .corrupted
        }

        let fd = fileURL.path.withCString { Darwin.open($0, O_RDONLY | O_NOFOLLOW | O_CLOEXEC) }
        guard fd >= 0 else { return .corrupted }
        defer { Darwin.close(fd) }

        var fstatInfo = stat()
        guard Darwin.fstat(fd, &fstatInfo) == 0,
              (fstatInfo.st_mode & S_IFMT) == S_IFREG,
              fstatInfo.st_size > 0,
              fstatInfo.st_size <= Int64(Self.maximumJournalBytes) else {
            return .corrupted
        }

        let maxRead = Self.maximumJournalBytes + 1
        var buffer = [UInt8](repeating: 0, count: maxRead)
        var total = 0
        while total < maxRead {
            let count = buffer.withUnsafeMutableBytes { raw -> Int in
                guard let base = raw.baseAddress else { return -1 }
                return Darwin.read(fd, base.advanced(by: total), maxRead - total)
            }
            if count < 0 {
                if errno == EINTR { continue }
                return .corrupted
            }
            if count == 0 { break }
            total += count
        }
        guard total > 0, total <= Self.maximumJournalBytes else { return .corrupted }
        let data = Data(buffer.prefix(total))
        guard let record = try? JSONDecoder().decode(Record.self, from: data),
              record.version == 1,
              record.pendingFans.allSatisfy({ (0..<10).contains($0) }) else {
            return .corrupted
        }
        let fans = Set(record.pendingFans)
        return fans.isEmpty ? .clean : .pending(fans)
    }

    @discardableResult
    public func recordPendingFans(_ fans: Set<Int>) -> Bool {
        guard !fans.isEmpty else { return clear() }
        guard fans.allSatisfy({ (0..<10).contains($0) }) else { return false }
        guard ensureSafeDirectory() else { return false }

        var targetStat = stat()
        if fileURL.path.withCString({ Darwin.lstat($0, &targetStat) == 0 }),
           (targetStat.st_mode & S_IFMT) == S_IFLNK {
            return false
        }

        let record = Record(version: 1, pendingFans: fans.sorted())
        guard let data = try? JSONEncoder().encode(record),
              data.count <= Self.maximumJournalBytes else {
            return false
        }

        let tempURL = directoryURL.appendingPathComponent(
            ".pending-fans-\(UUID().uuidString).tmp",
            isDirectory: false
        )
        let fd = tempURL.path.withCString {
            Darwin.open($0, O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW | O_CLOEXEC, 0o600)
        }
        guard fd >= 0 else { return false }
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
                cleanup()
                return false
            }
            written += chunk
        }

        guard Darwin.fchmod(fd, 0o600) == 0,
              Darwin.fsync(fd) == 0 else {
            cleanup()
            return false
        }
        guard Darwin.close(fd) == 0 else {
            closed = true
            _ = tempURL.path.withCString { Darwin.unlink($0) }
            return false
        }
        closed = true

        let renamed = tempURL.path.withCString { src in
            fileURL.path.withCString { dst in
                Darwin.rename(src, dst)
            }
        }
        guard renamed == 0 else {
            _ = tempURL.path.withCString { Darwin.unlink($0) }
            return false
        }
        return true
    }

    @discardableResult
    public func clear() -> Bool {
        var targetStat = stat()
        let exists = fileURL.path.withCString { Darwin.lstat($0, &targetStat) == 0 }
        if !exists {
            return errno == ENOENT
        }
        guard (targetStat.st_mode & S_IFMT) == S_IFREG else { return false }
        return fileURL.path.withCString { Darwin.unlink($0) == 0 || errno == ENOENT }
    }

    private func ensureSafeDirectory() -> Bool {
        var st = stat()
        let exists = directoryURL.path.withCString { Darwin.lstat($0, &st) == 0 }
        if exists {
            guard (st.st_mode & S_IFMT) == S_IFDIR else { return false }
        } else {
            do {
                try FileManager.default.createDirectory(
                    at: directoryURL,
                    withIntermediateDirectories: true,
                    attributes: [.posixPermissions: 0o700]
                )
            } catch {
                return false
            }
            var createdStat = stat()
            guard directoryURL.path.withCString({ Darwin.lstat($0, &createdStat) == 0 }),
                  (createdStat.st_mode & S_IFMT) == S_IFDIR else {
                return false
            }
        }
        return directoryURL.path.withCString { Darwin.chmod($0, 0o700) == 0 }
    }
}
