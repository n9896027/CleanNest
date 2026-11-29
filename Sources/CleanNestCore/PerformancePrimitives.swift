import CryptoKit
import Darwin
import Foundation

enum CleanNestMachHost {
    static let port: mach_port_t = mach_host_self()
    static let pageSize: UInt64 = {
        var size: vm_size_t = 0
        if host_page_size(port, &size) == KERN_SUCCESS, size > 0 {
            return UInt64(size)
        }
        return UInt64(vm_kernel_page_size)
    }()
}

public enum CleanNestHex {
    private static let lowercaseASCII: StaticString = "0123456789abcdef"

    public static func sha256<D: DataProtocol>(_ data: D) -> String {
        sha256(SHA256.hash(data: data))
    }

    public static func sha256(_ digest: SHA256Digest) -> String {
        lowercaseASCII.withUTF8Buffer { table in
            String(unsafeUninitializedCapacity: 64) { buffer in
                var offset = 0
                for byte in digest {
                    buffer[offset] = table[Int(byte >> 4)]
                    buffer[offset + 1] = table[Int(byte & 0x0f)]
                    offset += 2
                }
                return 64
            }
        }
    }
}

public enum CleanNestPath {
    /// Returns the exact equivalent of `URL(fileURLWithPath: path).standardizedFileURL.path`
    /// while skipping `NSURL` allocation when `path` is already canonical.
    public static func fastNormalized(_ path: String) -> String {
        if isAlreadyStandardized(path) {
            return path
        }
        return URL(fileURLWithPath: path).standardizedFileURL.path
    }

    private static func isAlreadyStandardized(_ path: String) -> Bool {
        let utf8 = path.utf8
        guard let first = utf8.first, first == UInt8(ascii: "/") else { return false }
        if utf8.count == 1 { return true }
        if path.hasPrefix("/var/") || path == "/var"
            || path.hasPrefix("/tmp/") || path == "/tmp"
            || path.hasPrefix("/etc/") || path == "/etc"
            || path.hasPrefix("/automount/") || path == "/automount" {
            return false
        }
        let slash = UInt8(ascii: "/")
        let dot = UInt8(ascii: ".")
        var previous: UInt8 = 0
        for byte in utf8 {
            if previous == slash && (byte == slash || byte == dot) {
                return false
            }
            previous = byte
        }
        return previous != slash
    }
}

public enum CleanNestPOSIX {
    public static func deviceID(atPath path: String) -> UInt64? {
        var info = stat()
        guard path.withCString({ stat($0, &info) }) == 0 else { return nil }
        return UInt64(bitPattern: Int64(info.st_dev))
    }
}

enum CleanNestText {
    static func stripControlCharacters(
        _ value: Substring,
        keepingNewlines: Bool = false
    ) -> String {
        let scalars = value.unicodeScalars
        let hasControl = scalars.contains { scalar in
            if keepingNewlines && scalar == "\n" { return false }
            return CharacterSet.controlCharacters.contains(scalar)
        }
        guard hasControl else { return String(value) }
        var output = String.UnicodeScalarView()
        output.reserveCapacity(scalars.count)
        for scalar in scalars {
            if keepingNewlines && scalar == "\n" {
                output.append("\n")
            } else if CharacterSet.controlCharacters.contains(scalar) {
                if keepingNewlines {
                    output.append(" ")
                }
            } else {
                output.append(scalar)
            }
        }
        return String(output)
    }
}
