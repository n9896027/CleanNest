import Darwin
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

public struct ContainerTargetedMutationOutcome: Equatable, Sendable {
    public let title: String
    public let freeBytesBefore: Int64
    public let freeBytesAfter: Int64
    public let estimatedBytes: Int64
    public let trashedURL: URL?
    public let summary: String

    public var measuredFreedBytes: Int64 {
        max(0, freeBytesAfter - freeBytesBefore)
    }

    public init(
        title: String,
        freeBytesBefore: Int64,
        freeBytesAfter: Int64,
        estimatedBytes: Int64 = 0,
        trashedURL: URL? = nil,
        summary: String
    ) {
        self.title = title
        self.freeBytesBefore = freeBytesBefore
        self.freeBytesAfter = freeBytesAfter
        self.estimatedBytes = max(0, estimatedBytes)
        self.trashedURL = trashedURL
        self.summary = summary
    }
}

public enum ContainerSimulatorMutationError: LocalizedError, Equatable, Sendable {
    case toolUnavailable(String)
    case activeWorkloadLocked(String)
    case invalidTargetIdentity(String)
    case commandFailed(String)

    public var errorDescription: String? {
        switch self {
        case .toolUnavailable(let detail),
             .activeWorkloadLocked(let detail),
             .invalidTargetIdentity(let detail),
             .commandFailed(let detail):
            return detail
        }
    }
}

public struct ContainerSimulatorMutator: Sendable {
    public typealias BootedSimulatorProbe = @Sendable () async throws -> Int
    public typealias ActiveEnginesProbe = @Sendable () -> Set<ContainerEngineKind>
    public typealias OpenFilesProbe = @Sendable () async -> AgentWorkspaceOpenFileProbe.Result
    public typealias ItemRecycler = @Sendable (URL) throws -> URL?

    public let homeDirectory: URL
    private let bootedSimulatorProbe: BootedSimulatorProbe?
    private let activeEnginesProbe: ActiveEnginesProbe?
    private let openFilesProbe: OpenFilesProbe?
    private let itemRecycler: ItemRecycler?

    public init(
        homeDirectory: URL = FileManager.default.homeDirectoryForCurrentUser,
        bootedSimulatorProbe: BootedSimulatorProbe? = nil,
        activeEnginesProbe: ActiveEnginesProbe? = nil,
        openFilesProbe: OpenFilesProbe? = nil,
        itemRecycler: ItemRecycler? = nil
    ) {
        self.homeDirectory = homeDirectory.standardizedFileURL
        self.bootedSimulatorProbe = bootedSimulatorProbe
        self.activeEnginesProbe = activeEnginesProbe
        self.openFilesProbe = openFilesProbe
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
                summary: "已完成容器悬空构建缓存清理（容器、镜像与数据库卷保持不变）。"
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
                summary: "已完成无用中间镜像层清理。"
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
                    "检测到正在运行的虚拟手机模拟器，已中止移除旧模拟器。"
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
                    "检测到 \(bootedCount) 台虚拟手机正在后台运行，已保护共享缓存。"
                )
            }

            let cacheRoot = homeDirectory.appendingPathComponent("Library/Developer/CoreSimulator/Caches", isDirectory: true).standardizedFileURL
            let allowedParent = homeDirectory.appendingPathComponent("Library/Developer/CoreSimulator", isDirectory: true).standardizedFileURL.path
            guard cacheRoot.path.hasPrefix(allowedParent + "/") else {
                throw ContainerSimulatorMutationError.invalidTargetIdentity("缓存路径超出安全白名单，已拒绝处理。")
            }
            if FileManager.default.fileExists(atPath: cacheRoot.path) {
                guard Self.hasNoSymlinksBetween(ancestor: homeDirectory, descendant: cacheRoot) else {
                    throw ContainerSimulatorMutationError.invalidTargetIdentity("模拟器缓存父路径包含符号链接或非当前用户目录，已失败关闭中止。")
                }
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
                summary: "已将模拟器共享缓存（\(movedCount) 个子项）移入废纸篓。"
            )
        }
    }

    public func shutdownBootedSimulators() async throws -> ContainerTargetedMutationOutcome {
        guard let simctl = ContainerSimulatorAuditor.locateSimctl() else {
            throw ContainerSimulatorMutationError.toolUnavailable("未找到 Xcode simctl，无法关闭后台虚拟手机。")
        }
        let freeBefore = Self.currentFreeBytes(at: homeDirectory.path)
        let runner = CommandRunner()
        let result = try await runner.run(
            executable: simctl.executable,
            arguments: simctl.prefixArgs + ["shutdown", "all"],
            environment: simctl.env,
            timeout: 25
        )
        guard result.exitCode == 0 else {
            let err = result.standardError.trimmingCharacters(in: .whitespacesAndNewlines)
            throw ContainerSimulatorMutationError.commandFailed(
                err.isEmpty ? "simctl shutdown all 退出码 \(result.exitCode)" : err
            )
        }
        let freeAfter = Self.currentFreeBytes(at: homeDirectory.path)
        return ContainerTargetedMutationOutcome(
            title: "关闭后台虚拟手机",
            freeBytesBefore: freeBefore,
            freeBytesAfter: freeAfter,
            summary: "已正常关闭后台运行的虚拟手机模拟器，系统镜像与项目代码保留不动。"
        )
    }

    public static func isValidSimulatorRuntimeToken(_ token: String) -> Bool {
        let trimmed = token.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty,
              trimmed.count <= 128,
              trimmed.lowercased() != "all",
              !trimmed.hasPrefix("-") else {
            return false
        }
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "._-"))
        return trimmed.unicodeScalars.allSatisfy { allowed.contains($0) }
    }

    public func deleteSimulatorRuntime(
        id: String,
        displayName: String,
        allowShutdownBooted: Bool
    ) async throws -> ContainerTargetedMutationOutcome {
        let trimmedID = id.trimmingCharacters(in: .whitespacesAndNewlines)
        guard Self.isValidSimulatorRuntimeToken(trimmedID) else {
            throw ContainerSimulatorMutationError.invalidTargetIdentity("模拟器系统标识未通过安全校验，已拒绝执行。")
        }
        guard let simctl = ContainerSimulatorAuditor.locateSimctl() else {
            throw ContainerSimulatorMutationError.toolUnavailable("未找到 Xcode simctl，无法执行官方受控移除。")
        }

        let runner = CommandRunner()
        let runtimeListRes = try await runner.run(
            executable: simctl.executable,
            arguments: simctl.prefixArgs + ["runtime", "list", "-j"],
            environment: simctl.env,
            timeout: 15
        )
        guard runtimeListRes.exitCode == 0,
              let rtData = runtimeListRes.standardOutput.data(using: .utf8),
              let rtAudit = NativeDeveloperStorageInspector.parseSimulatorRuntimes(jsonData: rtData),
              let matchedRuntime = rtAudit.runtimes.first(where: { $0.id == trimmedID || $0.runtimeIdentifier == trimmedID }) else {
            throw ContainerSimulatorMutationError.invalidTargetIdentity("未找到对应的模拟器系统镜像（可能已被移除），操作已中止。")
        }
        guard matchedRuntime.deletable else {
            throw ContainerSimulatorMutationError.activeWorkloadLocked("\(displayName) 为随 Xcode 绑定的不可删镜像，已拒绝移除。")
        }

        let devicesRes = try await runner.run(
            executable: simctl.executable,
            arguments: simctl.prefixArgs + ["list", "devices", "-j"],
            environment: simctl.env,
            timeout: 12
        )
        guard devicesRes.exitCode == 0,
              let devData = devicesRes.standardOutput.data(using: .utf8),
              let devParsed = ContainerSimulatorAuditor.parseSimulatorDevices(jsonData: devData) else {
            throw ContainerSimulatorMutationError.commandFailed("执行前核验虚拟手机运行状态失败，已中止。")
        }

        if devParsed.booted > 0 {
            guard allowShutdownBooted else {
                throw ContainerSimulatorMutationError.activeWorkloadLocked("检测到虚拟手机正在后台运行，请确认关停后再移除。")
            }
            let shutdownRes = try await runner.run(
                executable: simctl.executable,
                arguments: simctl.prefixArgs + ["shutdown", "all"],
                environment: simctl.env,
                timeout: 25
            )
            guard shutdownRes.exitCode == 0 else {
                throw ContainerSimulatorMutationError.commandFailed("关闭后台虚拟手机未完成，已中止移除系统镜像。")
            }
        }

        let freeBefore = Self.currentFreeBytes(at: homeDirectory.path)
        let delRes = try await runner.run(
            executable: simctl.executable,
            arguments: simctl.prefixArgs + ["runtime", "delete", matchedRuntime.id],
            environment: simctl.env,
            timeout: 90
        )
        guard delRes.exitCode == 0 else {
            let err = delRes.standardError.trimmingCharacters(in: .whitespacesAndNewlines)
            throw ContainerSimulatorMutationError.commandFailed(
                err.isEmpty ? "simctl runtime delete 退出码 \(delRes.exitCode)" : err
            )
        }

        let freeAfter = Self.currentFreeBytes(at: homeDirectory.path)
        let delta = max(0, freeAfter - freeBefore)
        let freedLabel = delta > 0 ? CleanNestFormatting.bytes(delta) : CleanNestFormatting.bytes(matchedRuntime.sizeBytes)
        return ContainerTargetedMutationOutcome(
            title: "移除 Xcode 虚拟手机系统 \(displayName)",
            freeBytesBefore: freeBefore,
            freeBytesAfter: freeAfter,
            estimatedBytes: matchedRuntime.sizeBytes,
            summary: "已通过 Xcode 官方命令移除 \(displayName) 虚拟手机系统镜像（预计/实测腾出 \(freedLabel)）；项目代码未受影响。"
        )
    }

    public func trashStoppedVirtualDisk(engine: ContainerEngineKind) async throws -> ContainerTargetedMutationOutcome {
        let canonicalRoot = engine.defaultStorageURL(homeDirectory: homeDirectory).standardizedFileURL
        let rootPath = canonicalRoot.path
        guard rootPath.hasPrefix(homeDirectory.path + "/") else {
            throw ContainerSimulatorMutationError.invalidTargetIdentity("虚拟磁盘路径不在当前用户主目录下，已拒绝操作。")
        }

        var st = stat()
        guard rootPath.withCString({ lstat($0, &st) }) == 0 else {
            throw ContainerSimulatorMutationError.invalidTargetIdentity("虚拟磁盘目录已不存在，无需重复移动。")
        }
        guard (st.st_mode & S_IFMT) == S_IFDIR,
              Self.hasNoSymlinksBetween(ancestor: homeDirectory, descendant: canonicalRoot) else {
            throw ContainerSimulatorMutationError.invalidTargetIdentity("目标包含符号链接或不是真实目录，已失败关闭中止操作。")
        }
        guard st.st_uid == getuid() else {
            throw ContainerSimulatorMutationError.invalidTargetIdentity("虚拟磁盘目录不属于当前登录用户，已拒绝操作。")
        }

        let runningEngines = activeEnginesProbe?() ?? ContainerSimulatorAuditor.activeRunningEngines()
        if runningEngines.contains(engine) {
            throw ContainerSimulatorMutationError.activeWorkloadLocked(
                "\(engine.displayName) 当前正在运行，请先退出该应用后再移入废纸篓。"
            )
        }

        if engine == .dockerDesktop, openFilesProbe == nil, activeEnginesProbe == nil,
           let dockerURL = ContainerSimulatorAuditor.locateDockerCLI() {
            let runner = CommandRunner()
            if let ping = try? await runner.run(executable: dockerURL, arguments: ["info"], timeout: 4),
               ping.exitCode == 0 {
                throw ContainerSimulatorMutationError.activeWorkloadLocked(
                    "检测到 Docker 守护进程仍在线，请先退出 Docker Desktop 后再移入废纸篓。"
                )
            }
        }

        let probeResult: AgentWorkspaceOpenFileProbe.Result
        if let openFilesProbe {
            probeResult = await openFilesProbe()
        } else {
            probeResult = await AgentWorkspaceOpenFileProbe().capture()
        }
        guard probeResult.succeeded else {
            throw ContainerSimulatorMutationError.activeWorkloadLocked("无法确认文件打开占用状态，已失败关闭中止操作。")
        }
        let prefix = rootPath + "/"
        if probeResult.records.contains(where: { $0.path == rootPath || $0.path.hasPrefix(prefix) }) {
            throw ContainerSimulatorMutationError.activeWorkloadLocked(
                "检测到后台进程仍打开 \(engine.displayName) 虚拟磁盘内文件，已锁定保护。"
            )
        }

        let footprint = ContainerSimulatorAuditor.measureVirtualDisks(
            homeDirectory: homeDirectory,
            runningEngines: runningEngines
        ).first(where: { $0.engine == engine })
        let estimatedBytes = footprint?.allocatedBytes ?? 0

        let freeBefore = Self.currentFreeBytes(at: homeDirectory.path)
        let trashedURL: URL?
        if let itemRecycler {
            trashedURL = try itemRecycler(canonicalRoot)
        } else {
            var resulting: NSURL?
            try FileManager.default.trashItem(at: canonicalRoot, resultingItemURL: &resulting)
            trashedURL = resulting as URL?
        }
        let freeAfter = Self.currentFreeBytes(at: homeDirectory.path)

        return ContainerTargetedMutationOutcome(
            title: "将 \(engine.displayName) 虚拟磁盘移入废纸篓",
            freeBytesBefore: freeBefore,
            freeBytesAfter: freeAfter,
            estimatedBytes: estimatedBytes,
            trashedURL: trashedURL,
            summary: "已将 \(engine.displayName) 虚拟磁盘（\(CleanNestFormatting.bytes(estimatedBytes))）移入 macOS 废纸篓；清空废纸篓前可随时原样放回。"
        )
    }

    private static func hasNoSymlinksBetween(ancestor: URL, descendant: URL) -> Bool {
        let baseComponents = ancestor.standardizedFileURL.pathComponents
        let targetComponents = descendant.standardizedFileURL.pathComponents
        guard targetComponents.count > baseComponents.count,
              Array(targetComponents.prefix(baseComponents.count)) == baseComponents else {
            return false
        }
        let uid = getuid()
        var current = ancestor.standardizedFileURL
        var rootStat = stat()
        guard current.path.withCString({ lstat($0, &rootStat) }) == 0,
              (rootStat.st_mode & S_IFMT) == S_IFDIR,
              rootStat.st_uid == uid else {
            return false
        }
        for comp in targetComponents.dropFirst(baseComponents.count) {
            current.appendPathComponent(comp, isDirectory: true)
            var st = stat()
            guard current.path.withCString({ lstat($0, &st) }) == 0,
                  (st.st_mode & S_IFMT) == S_IFDIR,
                  st.st_uid == uid,
                  st.st_dev == rootStat.st_dev else {
                return false
            }
        }
        return true
    }

    private static func currentFreeBytes(at path: String) -> Int64 {
        let attrs = try? FileManager.default.attributesOfFileSystem(forPath: path)
        return max(0, (attrs?[.systemFreeSize] as? NSNumber)?.int64Value ?? 0)
    }
}
