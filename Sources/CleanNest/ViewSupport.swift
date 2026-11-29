import AppKit
import Darwin
import Foundation
import CleanNestCore

@MainActor
enum ApplicationIconCache {
    private struct IconEntry {
        let deviceID: UInt64
        let fileID: UInt64
        let modifiedSeconds: Int
        let modifiedNanoseconds: Int
        let image: NSImage
    }

    private static var iconsByPath: [String: IconEntry] = [:]
    private static var bundleURLByIdentifier: [String: URL?] = [:]

    static func invalidate() {
        iconsByPath.removeAll(keepingCapacity: true)
        bundleURLByIdentifier.removeAll(keepingCapacity: true)
    }

    static func applicationURL(forBundleIdentifier identifier: String) -> URL? {
        if let cached = bundleURLByIdentifier[identifier] {
            if let url = cached, FileManager.default.fileExists(atPath: url.path) {
                return url
            }
            if cached == nil {
                return nil
            }
        }
        let resolved = NSWorkspace.shared.urlForApplication(withBundleIdentifier: identifier)
        if bundleURLByIdentifier.count >= 512 {
            bundleURLByIdentifier.removeAll(keepingCapacity: true)
        }
        bundleURLByIdentifier[identifier] = resolved
        return resolved
    }

    static func icon(forPath path: String) -> NSImage {
        var info = stat()
        let hasStat = path.withCString { stat($0, &info) } == 0
        if hasStat, let cached = iconsByPath[path],
           cached.deviceID == UInt64(bitPattern: Int64(info.st_dev)),
           cached.fileID == UInt64(info.st_ino),
           cached.modifiedSeconds == info.st_mtimespec.tv_sec,
           cached.modifiedNanoseconds == info.st_mtimespec.tv_nsec {
            return cached.image
        }

        let image = NSWorkspace.shared.icon(forFile: path)
        if hasStat {
            if iconsByPath.count >= 512 {
                iconsByPath.removeAll(keepingCapacity: true)
            }
            iconsByPath[path] = IconEntry(
                deviceID: UInt64(bitPattern: Int64(info.st_dev)),
                fileID: UInt64(info.st_ino),
                modifiedSeconds: info.st_mtimespec.tv_sec,
                modifiedNanoseconds: info.st_mtimespec.tv_nsec,
                image: image
            )
        }
        return image
    }
}

enum CleanNestDisplayPath {
    static let currentHomePath: String = FileManager.default.homeDirectoryForCurrentUser.path

    static func abbreviatingCurrentHome(_ path: String) -> String {
        if path == currentHomePath { return "~" }
        if path.hasPrefix(currentHomePath + "/") {
            return "~" + path.dropFirst(currentHomePath.count)
        }
        return path
    }

    static func signedByteDelta(_ bytes: Int64) -> String {
        if bytes > 0 { return "+" + CleanNestFormatting.bytes(bytes) }
        if bytes < 0 {
            let magnitude = bytes == Int64.min ? Int64.max : -bytes
            return "−" + CleanNestFormatting.bytes(magnitude)
        }
        return "0 B"
    }
}
