import Foundation
import CleanNestCore

public struct ContainerSimulatorExecutionOutcome: Equatable, Sendable {
    public let action: ContainerSimulatorActionKind
    public let freeBytesBefore: Int64
    public let freeBytesAfter: Int64
    public let trashedItemCount: Int
    public let summary: String

    public var measuredFreedBytes: Int64 {
        max(0, freeBytesAfter - freeBytesBefore)
    }

    public init(
        action: ContainerSimulatorActionKind,
        freeBytesBefore: Int64,
        freeBytesAfter: Int64,
        trashedItemCount: Int = 0,
        summary: String
    ) {
        self.action = action
        self.freeBytesBefore = freeBytesBefore
        self.freeBytesAfter = freeBytesAfter
        self.trashedItemCount = trashedItemCount
        self.summary = summary
    }
}

public enum ContainerSimulatorMutationError: LocalizedError, Equatable, Sendable {
    case toolUnavailable(String)
    case activeWorkloadLocked(String)
    case commandFailed(String)

    public var errorDescription: String? {
        switch self {
        case .toolUnavailable(let detail),
             .activeWorkloadLocked(let detail),
             .commandFailed(let detail):
            return detail
        }
    }
}

public struct ContainerSimulatorMutator: Sendable {
    public typealias BootedSimulatorProbe = @Sendable () async throws -> Int
    public typealias ItemRecycler = @Sendable (URL) throws -> URL?

    public let homeDirectory: URL
    private let bootedSimulatorProbe: BootedSimulatorProbe?
    private let itemRecycler: ItemRecycler?

    public init(
        homeDirectory: URL = FileManager.default.homeDirectoryForCurrentUser,
        bootedSimulatorProbe: BootedSimulatorProbe? = nil,
        itemRecycler: ItemRecycler? = nil
    ) {
        self.homeDirectory = homeDirectory.standardizedFileURL
        self.bootedSimulatorProbe = bootedSimulatorProbe
        self.itemRecycler = itemRecycler
    }

    public func execute(_ action: ContainerSimulatorActionKind) async throws -> ContainerSimulatorExecutionOutcome {
        let freeBefore = Self.currentFreeBytes(at: homeDirectory.path)
        let runner = CommandRunner()

        switch action {
        case .pruneDockerBuildCache:
            guard let dockerURL = ContainerSimulatorAuditor.locateDockerCLI() else {
                throw ContainerSimulatorMutationError.toolUnavailable("未找到本机 docker CLI，已中止执行。")
            }
            let result = try await runner.run(
                executable: dockerURL,
                arguments: ["builder", "prune", "-f"],
                timeout: 60
            )
            guard result.exitCode == 0 else {
                let err = result.standardError.trimmingCharacters(in: .whitespacesAndNewlines)
                throw ContainerSimulatorMutationError.commandFailed(
                    err.isEmpty ? "docker builder prune 退出码 \(result.exitCode)" : err
                )
            }
            let freeAfter = Self.currentFreeBytes(at: homeDirectory.path)
            return ContainerSimulatorExecutionOutcome(
                action: action,
                freeBytesBefore: freeBefore,
                freeBytesAfter: freeAfter,
                summary: "已完成 BuildKit 悬空构建缓存回收（容器、带标签镜像与数据卷未变更）。"
            )

        case .pruneDockerDanglingImages:
            guard let dockerURL = ContainerSimulatorAuditor.locateDockerCLI() else {
                throw ContainerSimulatorMutationError.toolUnavailable("未找到本机 docker CLI，已中止执行。")
            }
            let result = try await runner.run(
                executable: dockerURL,
                arguments: ["image", "prune", "-f"],
                timeout: 60
            )
            guard result.exitCode == 0 else {
                let err = result.standardError.trimmingCharacters(in: .whitespacesAndNewlines)
                throw ContainerSimulatorMutationError.commandFailed(
                    err.isEmpty ? "docker image prune 退出码 \(result.exitCode)" : err
                )
            }
            let freeAfter = Self.currentFreeBytes(at: homeDirectory.path)
            return ContainerSimulatorExecutionOutcome(
                action: action,
                freeBytesBefore: freeBefore,
                freeBytesAfter: freeAfter,
                summary: "已完成无标签悬空镜像层（<none>）回收。"
            )

        case .deleteUnavailableSimulators:
            guard let simctl = ContainerSimulatorAuditor.locateSimctl() else {
                throw ContainerSimulatorMutationError.toolUnavailable("未找到 Xcode simctl，已中止执行。")
            }
            let preflight = try await runner.run(
                executable: simctl.executable,
                arguments: simctl.prefixArgs + ["list", "devices", "-j"],
                environment: simctl.env,
                timeout: 12
            )
            guard preflight.exitCode == 0,
                  let data = preflight.standardOutput.data(using: .utf8),
                  let parsed = ContainerSimulatorAuditor.parseSimulatorDevices(jsonData: data) else {
                throw ContainerSimulatorMutationError.commandFailed("执行前重新读取模拟器状态失败，已中止。")
            }
            if parsed.booted > 0 || parsed.unavailable != parsed.unavailableShutdown {
                throw ContainerSimulatorMutationError.activeWorkloadLocked(
                    "检测到运行中的模拟器，已失败关闭中止移除。"
                )
            }
            guard parsed.unavailable > 0 else {
                return ContainerSimulatorExecutionOutcome(
                    action: action,
                    freeBytesBefore: freeBefore,
                    freeBytesAfter: freeBefore,
                    summary: "当前没有不可用的旧版模拟器需要移除。"
                )
            }

            let delResult = try await runner.run(
                executable: simctl.executable,
                arguments: simctl.prefixArgs + ["delete", "unavailable"],
                environment: simctl.env,
                timeout: 45
            )
            guard delResult.exitCode == 0 else {
                let err = delResult.standardError.trimmingCharacters(in: .whitespacesAndNewlines)
                throw ContainerSimulatorMutationError.commandFailed(
                    err.isEmpty ? "simctl delete unavailable 退出码 \(delResult.exitCode)" : err
                )
            }
            let freeAfter = Self.currentFreeBytes(at: homeDirectory.path)
            return ContainerSimulatorExecutionOutcome(
                action: action,
                freeBytesBefore: freeBefore,
                freeBytesAfter: freeAfter,
                summary: "已移除 \(parsed.unavailable) 台旧版不可用模拟器。"
            )

        case .trashCoreSimulatorCaches:
            let bootedCount: Int
            if let bootedSimulatorProbe {
                bootedCount = try await bootedSimulatorProbe()
            } else if let simctl = ContainerSimulatorAuditor.locateSimctl() {
                let preflight = try await runner.run(
                    executable: simctl.executable,
                    arguments: simctl.prefixArgs + ["list", "devices", "-j"],
                    environment: simctl.env,
                    timeout: 12
                )
                guard preflight.exitCode == 0,
                      let data = preflight.standardOutput.data(using: .utf8),
                      let parsed = ContainerSimulatorAuditor.parseSimulatorDevices(jsonData: data) else {
                    throw ContainerSimulatorMutationError.commandFailed("执行前核验模拟器运行态失败，已失败关闭中止清理。")
                }
                bootedCount = parsed.booted
            } else {
                bootedCount = 0
            }

            if bootedCount > 0 {
                throw ContainerSimulatorMutationError.activeWorkloadLocked(
                    "检测到 \(bootedCount) 台模拟器正在运行，已锁定 CoreSimulator 共享缓存。"
                )
            }

            let cacheRoot = homeDirectory.appendingPathComponent("Library/Developer/CoreSimulator/Caches", isDirectory: true)
            let allowedParent = homeDirectory.appendingPathComponent("Library/Developer/CoreSimulator", isDirectory: true).standardizedFileURL.path
            guard cacheRoot.standardizedFileURL.path.hasPrefix(allowedParent + "/") else {
                throw ContainerSimulatorMutationError.commandFailed("缓存路径超出安全白名单，已拒绝处理。")
            }

            let fm = FileManager.default
            let children = (try? fm.contentsOfDirectory(
                at: cacheRoot,
                includingPropertiesForKeys: [.isSymbolicLinkKey],
                options: []
            )) ?? []

            var movedCount = 0
            for child in children {
                let vals = try? child.resourceValues(forKeys: [.isSymbolicLinkKey])
                if vals?.isSymbolicLink == true {
                    throw ContainerSimulatorMutationError.activeWorkloadLocked(
                        "检测到符号链接 \(child.lastPathComponent)，失败关闭拒绝清理。"
                    )
                }
                if let itemRecycler {
                    _ = try itemRecycler(child)
                } else {
                    var resultingURL: NSURL?
                    try fm.trashItem(at: child, resultingItemURL: &resultingURL)
                }
                movedCount += 1
            }

            let freeAfter = Self.currentFreeBytes(at: homeDirectory.path)
            return ContainerSimulatorExecutionOutcome(
                action: action,
                freeBytesBefore: freeBefore,
                freeBytesAfter: freeAfter,
                trashedItemCount: movedCount,
                summary: "已将 CoreSimulator 共享缓存下 \(movedCount) 个子项移入 macOS 废纸篓。"
            )
        }
    }

    private static func currentFreeBytes(at path: String) -> Int64 {
        let attrs = try? FileManager.default.attributesOfFileSystem(forPath: path)
        return max(0, (attrs?[.systemFreeSize] as? NSNumber)?.int64Value ?? 0)
    }
}
