import CleanNestCore
import Darwin
import Foundation
import Security

// MARK: - Kernel Peer Identity & TN3127 Code Signing Verification

public struct ProIPCPeerIdentity: Equatable, Sendable {
    public let uid: uid_t
    public let pid: pid_t
    public let auditTokenData: Data?

    public init(uid: uid_t, pid: pid_t, auditTokenData: Data?) {
        self.uid = uid
        self.pid = pid
        self.auditTokenData = auditTokenData
    }
}

public enum ProIPCPeerTrustResult: Equatable, Sendable {
    case trusted
    case rejected(String)
}

public protocol ProIPCPeerTrustValidating: Sendable {
    func validate(peer: ProIPCPeerIdentity) -> ProIPCPeerTrustResult
}

/// Production kernel peer-trust validator mirroring `ScannerClientTrust` (Apple TN3127).
/// Verifies:
/// 1. Same UID (`peer.uid == getuid()`)
/// 2. Live `audit_token_t` guest code via `SecCodeCopyGuestWithAttributes`
/// 3. `SecCodeCheckValidity` against `com.zone.cleannest.mcp` + Developer ID (`OU = NC33STD88A`)
///    or same local self-signed certificate root fingerprint for developer builds.
public struct LiveProIPCPeerTrustValidator: ProIPCPeerTrustValidating, Sendable {
    public let expectedUID: uid_t
    public let expectedIdentifier: String
    public let expectedTeamID: String

    public init(
        expectedUID: uid_t = getuid(),
        expectedIdentifier: String = ProAutopilotIPCConstants.mcpBundleIdentifier,
        expectedTeamID: String = ProAutopilotIPCConstants.expectedTeamID
    ) {
        self.expectedUID = expectedUID
        self.expectedIdentifier = expectedIdentifier
        self.expectedTeamID = expectedTeamID
    }

    public static func developerIDRequirement(
        identifier: String = ProAutopilotIPCConstants.mcpBundleIdentifier,
        teamID: String = ProAutopilotIPCConstants.expectedTeamID
    ) -> String {
        "identifier \"\(identifier)\" and anchor apple generic " +
            "and certificate 1[field.1.2.840.113635.100.6.2.6] /* exists */ " +
            "and certificate leaf[field.1.2.840.113635.100.6.1.13] /* exists */ " +
            "and certificate leaf[subject.OU] = \"\(teamID)\""
    }

    public func validate(peer: ProIPCPeerIdentity) -> ProIPCPeerTrustResult {
        guard peer.uid == expectedUID else {
            return .rejected("peer_uid_mismatch")
        }
        guard peer.pid > 1 else {
            return .rejected("invalid_peer_pid")
        }
        guard let tokenData = peer.auditTokenData,
              tokenData.count == MemoryLayout<audit_token_t>.size else {
            return .rejected("missing_audit_token")
        }

        let attributes: [String: Any] = [
            kSecGuestAttributeAudit as String: tokenData
        ]
        var guestCode: SecCode?
        let copyStatus = SecCodeCopyGuestWithAttributes(
            nil,
            attributes as CFDictionary,
            SecCSFlags(rawValue: 0),
            &guestCode
        )
        guard copyStatus == errSecSuccess, let guestCode else {
            return .rejected("sec_code_copy_guest_failed:\(copyStatus)")
        }

        guard let requirementString = Self.resolvedRequirement(
            expectedIdentifier: expectedIdentifier,
            expectedTeamID: expectedTeamID
        ) else {
            return .rejected("requirement_unavailable")
        }

        var requirement: SecRequirement?
        guard SecRequirementCreateWithString(
            requirementString as CFString,
            SecCSFlags(rawValue: 0),
            &requirement
        ) == errSecSuccess, let requirement else {
            return .rejected("requirement_parse_failed")
        }

        let checkStatus = SecCodeCheckValidity(
            guestCode,
            SecCSFlags(rawValue: kSecCSCheckAllArchitectures),
            requirement
        )
        guard checkStatus == errSecSuccess else {
            return .rejected("sec_code_validity_failed:\(checkStatus)")
        }
        return .trusted
    }

    private static func resolvedRequirement(
        expectedIdentifier: String,
        expectedTeamID: String
    ) -> String? {
        let flags = SecCSFlags(rawValue: 0)
        var selfCode: SecCode?
        if SecCodeCopySelf(flags, &selfCode) == errSecSuccess, let selfCode {
            var staticCode: SecStaticCode?
            if SecCodeCopyStaticCode(selfCode, flags, &staticCode) == errSecSuccess, let staticCode {
                var info: CFDictionary?
                if SecCodeCopySigningInformation(
                    staticCode,
                    SecCSFlags(rawValue: kSecCSSigningInformation),
                    &info
                ) == errSecSuccess, let dict = info as? [String: Any] {
                    if let team = dict[kSecCodeInfoTeamIdentifier as String] as? String, !team.isEmpty {
                        return developerIDRequirement(identifier: expectedIdentifier, teamID: team)
                    }
                    var designated: SecRequirement?
                    if SecCodeCopyDesignatedRequirement(staticCode, flags, &designated) == errSecSuccess,
                       let designated {
                        var text: CFString?
                        if SecRequirementCopyString(designated, flags, &text) == errSecSuccess,
                           let str = text as String?,
                           let marker = str.range(of: "certificate root = H\"") {
                            let fingerprint = str[marker.upperBound...].prefix { $0 != "\"" }
                            if !fingerprint.isEmpty {
                                return "identifier \"\(expectedIdentifier)\" and certificate root = H\"\(fingerprint)\""
                            }
                        }
                    }
                }
            }
        }
        return developerIDRequirement(identifier: expectedIdentifier, teamID: expectedTeamID)
    }
}

// MARK: - Secure UDS IPC Broker Server

public enum ProIPCBrokerServerError: LocalizedError, Equatable, Sendable {
    case symlinkDirectoryRejected(String)
    case socketPathTooLong
    case bindFailed(Int32)
    case listenFailed(Int32)

    public var errorDescription: String? {
        switch self {
        case .symlinkDirectoryRejected(let path):
            return "IPC 目录包含符号链接或不安全权限，已拒绝启动：\(path)"
        case .socketPathTooLong:
            return "IPC 套接字路径超过系统限制。"
        case .bindFailed(let code):
            return "IPC 套接字 bind 失败（errno=\(code)）。"
        case .listenFailed(let code):
            return "IPC 套接字 listen 失败（errno=\(code)）。"
        }
    }
}

/// Hosts the local `0600` Unix Domain Socket (`~/Library/Application Support/CleanNest/ipc/autopilot.sock`)
/// inside `CleanNest.app`. Rejects untrusted peers BEFORE reading the first frame byte.
public final class ProAutopilotIPCBrokerServer: @unchecked Sendable {
    private static let localPeerTokenOption: Int32 = 0x006 // LOCAL_PEERTOKEN on Darwin
    public static let defaultMaxConcurrentConnections = 16

    public let socketURL: URL
    public let homeDirectory: URL
    public let engine: ProAutopilotExecutionEngine
    public let maxConcurrentConnections: Int
    private let peerValidator: any ProIPCPeerTrustValidating
    private let acceptQueue = DispatchQueue(label: "com.zone.cleannest.ipc-broker.accept", qos: .userInitiated)
    private let stateLock = NSLock()
    private var listenFD: Int32 = -1
    private var acceptSource: DispatchSourceRead?
    private var rejectedPeerCount: Int = 0
    private var activeConnectionCount: Int = 0
    private var rejectedForCapacityCount: Int = 0

    public init(
        socketURL: URL = CleanNestDataPaths.autopilotIPCSocket(),
        homeDirectory: URL = FileManager.default.homeDirectoryForCurrentUser,
        engine: ProAutopilotExecutionEngine,
        peerValidator: any ProIPCPeerTrustValidating = LiveProIPCPeerTrustValidator(),
        maxConcurrentConnections: Int = defaultMaxConcurrentConnections
    ) {
        self.socketURL = socketURL.standardizedFileURL
        self.homeDirectory = homeDirectory.standardizedFileURL
        self.engine = engine
        self.peerValidator = peerValidator
        self.maxConcurrentConnections = max(1, maxConcurrentConnections)
    }

    deinit {
        stop()
    }

    public var isRunning: Bool {
        stateLock.lock()
        defer { stateLock.unlock() }
        return listenFD >= 0
    }

    public var totalRejectedPeerCount: Int {
        stateLock.lock()
        defer { stateLock.unlock() }
        return rejectedPeerCount
    }

    public var totalRejectedForCapacityCount: Int {
        stateLock.lock()
        defer { stateLock.unlock() }
        return rejectedForCapacityCount
    }

    public func start() throws {
        stateLock.lock()
        if listenFD >= 0 {
            stateLock.unlock()
            return
        }
        stateLock.unlock()

        try prepareSecureParentDirectory()

        let path = socketURL.path
        var addr = sockaddr_un()
        let pathBytes = Array(path.utf8)
        guard pathBytes.count < MemoryLayout.size(ofValue: addr.sun_path) else {
            throw ProIPCBrokerServerError.socketPathTooLong
        }

        // Remove stale socket without following symlinks.
        var existing = stat()
        if path.withCString({ lstat($0, &existing) }) == 0 {
            let fileType = existing.st_mode & S_IFMT
            guard fileType == S_IFSOCK else {
                throw ProIPCBrokerServerError.symlinkDirectoryRejected(path)
            }
            _ = unlink(path)
        }

        let fd = Darwin.socket(AF_UNIX, SOCK_STREAM, 0)
        guard fd >= 0 else {
            throw ProIPCBrokerServerError.bindFailed(errno)
        }

        var flags = fcntl(fd, F_GETFL, 0)
        if flags >= 0 {
            _ = fcntl(fd, F_SETFL, flags | O_NONBLOCK)
        }
        flags = fcntl(fd, F_GETFD, 0)
        if flags >= 0 {
            _ = fcntl(fd, F_SETFD, flags | FD_CLOEXEC)
        }

        addr.sun_family = sa_family_t(AF_UNIX)
        withUnsafeMutableBytes(of: &addr.sun_path) { raw in
            raw.initializeMemory(as: UInt8.self, repeating: 0)
            for (index, byte) in pathBytes.enumerated() {
                raw[index] = byte
            }
        }

        // Parent directory is already strictly verified and chmod 0700 (current UID only),
        // so we never mutate process-global umask() inside a multithreaded GUI process.
        let bindRes = withUnsafePointer(to: &addr) { ptr in
            ptr.withMemoryRebound(to: sockaddr.self, capacity: 1) { sockPtr in
                Darwin.bind(fd, sockPtr, socklen_t(MemoryLayout<sockaddr_un>.size))
            }
        }
        guard bindRes == 0 else {
            let err = errno
            Darwin.close(fd)
            throw ProIPCBrokerServerError.bindFailed(err)
        }

        _ = chmod(path, 0o600)

        guard Darwin.listen(fd, 16) == 0 else {
            let err = errno
            Darwin.close(fd)
            _ = unlink(path)
            throw ProIPCBrokerServerError.listenFailed(err)
        }

        let source = DispatchSource.makeReadSource(fileDescriptor: fd, queue: acceptQueue)
        source.setEventHandler { [weak self] in
            self?.acceptPendingConnections()
        }

        stateLock.lock()
        listenFD = fd
        acceptSource = source
        stateLock.unlock()

        source.resume()
    }

    public func stop() {
        stateLock.lock()
        let fd = listenFD
        let source = acceptSource
        listenFD = -1
        acceptSource = nil
        stateLock.unlock()

        source?.cancel()
        if fd >= 0 {
            Darwin.close(fd)
        }
        var existing = stat()
        if socketURL.path.withCString({ lstat($0, &existing) }) == 0,
           (existing.st_mode & S_IFMT) == S_IFSOCK {
            _ = unlink(socketURL.path)
        }
    }

    private func prepareSecureParentDirectory() throws {
        let dir = socketURL.deletingLastPathComponent().standardizedFileURL
        let normalizedDir = SafePathPolicy.normalizedRealPOSIXPath(dir)
        let normalizedHome = SafePathPolicy.normalizedRealPOSIXPath(homeDirectory)
        let currentUID = Darwin.getuid()

        // Walk the full ancestor chain using lstat (no symlink traversal).
        // When located under homeDirectory, enforce same-UID real directories from homeDirectory
        // all the way down to the ipc leaf; otherwise enforce no symlinks from `/` and same-UID
        // on the user-owned parent/leaf directory.
        let underHome = normalizedDir == normalizedHome || normalizedDir.hasPrefix(normalizedHome + "/")
        let segments = normalizedDir.split(separator: "/", omittingEmptySubsequences: true).map(String.init)
        guard !segments.isEmpty else {
            throw ProIPCBrokerServerError.symlinkDirectoryRejected(dir.path)
        }

        var cursor = ""
        for (index, segment) in segments.enumerated() {
            guard !segment.isEmpty, segment != ".", segment != ".." else {
                throw ProIPCBrokerServerError.symlinkDirectoryRejected(dir.path)
            }
            cursor += "/" + segment
            let isAtOrBelowHome = underHome && (cursor == normalizedHome || cursor.hasPrefix(normalizedHome + "/"))
            let isLeaf = index == segments.count - 1

            var st = stat()
            if cursor.withCString({ Darwin.lstat($0, &st) }) == 0 {
                guard (st.st_mode & S_IFMT) == S_IFDIR else {
                    throw ProIPCBrokerServerError.symlinkDirectoryRejected(cursor)
                }
                if isAtOrBelowHome || isLeaf {
                    guard st.st_uid == currentUID else {
                        throw ProIPCBrokerServerError.symlinkDirectoryRejected(cursor)
                    }
                }
            } else {
                let mode: mode_t = isLeaf ? 0o700 : 0o755
                guard cursor.withCString({ Darwin.mkdir($0, mode) }) == 0 else {
                    throw ProIPCBrokerServerError.symlinkDirectoryRejected(cursor)
                }
                guard cursor.withCString({ Darwin.lstat($0, &st) }) == 0,
                      (st.st_mode & S_IFMT) == S_IFDIR,
                      st.st_uid == currentUID else {
                    throw ProIPCBrokerServerError.symlinkDirectoryRejected(cursor)
                }
            }
        }

        _ = chmod(normalizedDir, 0o700)
    }

    private func acceptPendingConnections() {
        stateLock.lock()
        let fd = listenFD
        stateLock.unlock()
        guard fd >= 0 else { return }

        while true {
            let clientFD = Darwin.accept(fd, nil, nil)
            if clientFD < 0 {
                if errno == EAGAIN || errno == EWOULDBLOCK { break }
                break
            }
            handleAcceptedClient(clientFD)
        }
    }

    private func handleAcceptedClient(_ clientFD: Int32) {
        // Set blocking mode + short read/write timeouts and disable SIGPIPE.
        let fl = fcntl(clientFD, F_GETFL, 0)
        if fl >= 0 {
            _ = fcntl(clientFD, F_SETFL, fl & ~O_NONBLOCK)
        }
        var nosigpipe: Int32 = 1
        _ = setsockopt(clientFD, SOL_SOCKET, SO_NOSIGPIPE, &nosigpipe, socklen_t(MemoryLayout<Int32>.size))
        var tv = timeval(tv_sec: 15, tv_usec: 0)
        _ = setsockopt(clientFD, SOL_SOCKET, SO_RCVTIMEO, &tv, socklen_t(MemoryLayout<timeval>.size))
        _ = setsockopt(clientFD, SOL_SOCKET, SO_SNDTIMEO, &tv, socklen_t(MemoryLayout<timeval>.size))

        // Mandatory kernel peer trust check BEFORE reading the first frame byte.
        guard let peer = Self.extractPeerIdentity(from: clientFD),
              case .trusted = peerValidator.validate(peer: peer) else {
            stateLock.lock()
            rejectedPeerCount += 1
            stateLock.unlock()
            Darwin.close(clientFD)
            return
        }

        // Enforce hard ceiling on concurrent trusted connections to prevent fd exhaustion.
        stateLock.lock()
        guard activeConnectionCount < maxConcurrentConnections else {
            rejectedForCapacityCount += 1
            stateLock.unlock()
            Darwin.close(clientFD)
            return
        }
        activeConnectionCount += 1
        stateLock.unlock()

        let engine = self.engine
        Task.detached(priority: .userInitiated) { [weak self] in
            defer {
                Darwin.close(clientFD)
                self?.releaseConnectionSlot()
            }
            do {
                let request = try ProAutopilotIPCFraming.readFrame(ProAutopilotIPCRequest.self, from: clientFD)
                let response = await engine.handle(request)
                let frame = try ProAutopilotIPCFraming.encodeFrame(response)
                try ProAutopilotIPCFraming.writeAll(fd: clientFD, data: frame)
            } catch {
                let failure = ProAutopilotIPCResponse.failure(
                    code: "ipc_protocol_error",
                    message: "Invalid or oversized IPC request frame"
                )
                if let frame = try? ProAutopilotIPCFraming.encodeFrame(failure) {
                    try? ProAutopilotIPCFraming.writeAll(fd: clientFD, data: frame)
                }
            }
        }
    }

    private func releaseConnectionSlot() {
        stateLock.lock()
        activeConnectionCount = max(0, activeConnectionCount - 1)
        stateLock.unlock()
    }

    private static func extractPeerIdentity(from fd: Int32) -> ProIPCPeerIdentity? {
        var cred = xucred()
        var credLen = socklen_t(MemoryLayout<xucred>.size)
        guard getsockopt(fd, SOL_LOCAL, LOCAL_PEERCRED, &cred, &credLen) == 0 else {
            return nil
        }

        var pid: pid_t = 0
        var pidLen = socklen_t(MemoryLayout<pid_t>.size)
        guard getsockopt(fd, SOL_LOCAL, LOCAL_PEERPID, &pid, &pidLen) == 0 else {
            return nil
        }

        var auditToken = audit_token_t()
        var tokenLen = socklen_t(MemoryLayout<audit_token_t>.size)
        let tokenData: Data?
        if getsockopt(fd, SOL_LOCAL, localPeerTokenOption, &auditToken, &tokenLen) == 0,
           Int(tokenLen) == MemoryLayout<audit_token_t>.size {
            tokenData = withUnsafeBytes(of: &auditToken) { Data($0) }
        } else {
            tokenData = nil
        }

        return ProIPCPeerIdentity(uid: cred.cr_uid, pid: pid, auditTokenData: tokenData)
    }
}
