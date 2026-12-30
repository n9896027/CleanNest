import Darwin
import Foundation

public enum ContainerEngineKind: String, CaseIterable, Codable, Identifiable, Sendable {
    case dockerDesktop = "docker_desktop"
    case orbStack = "orbstack"
    case colima = "colima"
    case lima = "lima"
    case podmanMachine = "podman_machine"
    case appleContainer = "apple_container"

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .dockerDesktop: return "Docker Desktop"
        case .orbStack: return "OrbStack"
        case .colima: return "Colima"
        case .lima: return "Lima"
        case .podmanMachine: return "Podman Machine"
        case .appleContainer: return "Apple Container"
        }
    }

    public var storageRootComponents: [String] {
        switch self {
        case .dockerDesktop:
            return ["Library", "Containers", "com.docker.docker", "Data", "vms"]
        case .orbStack:
            return [".orbstack", "data"]
        case .colima:
            return [".colima"]
        case .lima:
            return [".lima"]
        case .podmanMachine:
            return [".local", "share", "containers", "podman", "machine"]
        case .appleContainer:
            return ["Library", "Application Support", "com.apple.container"]
        }
    }

    public func defaultStorageURL(homeDirectory: URL) -> URL {
        storageRootComponents.reduce(homeDirectory) { partial, component in
            partial.appendingPathComponent(component, isDirectory: true)
        }
    }

    /// Single source of truth shared by discovery, execution (`SafePathPolicy.resolvedProAutopilotTarget`),
    /// and restore validation (`SafePathPolicy.isValidProAutopilotRestoreDestination`).
    /// Never accepts `.DS_Store`, hidden files, directories, or arbitrary non-disk metadata.
    public func isValidVirtualDiskRelativeComponents(_ components: [String]) -> Bool {
        guard !components.isEmpty, components.count <= 4 else { return false }
        for segment in components {
            if segment.isEmpty || segment == "." || segment == ".." { return false }
        }
        guard let leaf = components.last else { return false }
        let lowerLeaf = leaf.lowercased()
        if lowerLeaf == ".ds_store" || lowerLeaf.hasPrefix(".") {
            return false
        }
        let parentSegments = components.dropLast()
        let ext = (leaf as NSString).pathExtension.lowercased()

        switch self {
        case .dockerDesktop:
            // e.g. `0/data/Docker.raw`, `0/data/Docker.qcow2`, `0/Docker.raw`, `Docker.raw`
            guard components.count <= 3,
                  parentSegments.allSatisfy({ !$0.hasPrefix(".") }),
                  lowerLeaf == "docker.raw" || lowerLeaf == "docker.qcow2" else {
                return false
            }
            return true

        case .orbStack:
            // e.g. `data.img`, `disk.img`, `machines/<name>/disk.img`, `*.raw`, `*.qcow2`
            guard components.count <= 3,
                  parentSegments.allSatisfy({ !$0.hasPrefix(".") }),
                  lowerLeaf == "data.img" || lowerLeaf == "disk.img"
                    || ext == "img" || ext == "raw" || ext == "qcow2" else {
                return false
            }
            return true

        case .colima:
            // e.g. `_lima/<instance>/diffdisk` or `<instance>/diffdisk`
            let isDiskLeaf = lowerLeaf == "diffdisk" || ext == "raw" || ext == "qcow2" || ext == "img"
            guard isDiskLeaf else { return false }
            if components.count == 3 {
                let first = components[0]
                let instance = components[1]
                return first == "_lima" && !instance.hasPrefix(".") && !instance.hasPrefix("_")
            }
            if components.count == 2 {
                let instance = components[0]
                return !instance.hasPrefix(".") && !instance.hasPrefix("_")
            }
            return false

        case .lima:
            // e.g. `<instance>/diffdisk`
            guard components.count == 2 else { return false }
            let instance = components[0]
            return !instance.hasPrefix(".") && !instance.hasPrefix("_") && lowerLeaf == "diffdisk"

        case .podmanMachine:
            // e.g. `applehv/<name>.raw`, `qemu/<name>.qcow2`, `libkrun/<name>.raw`, or `<name>.raw`
            guard components.count <= 3,
                  parentSegments.allSatisfy({ !$0.hasPrefix(".") }),
                  ext == "raw" || ext == "qcow2" else {
                return false
            }
            return true

        case .appleContainer:
            // e.g. `*.img`, `containers/<id>/rootfs.img`, `volumes/<name>/disk.img`
            guard components.count <= 4,
                  parentSegments.allSatisfy({ !$0.hasPrefix(".") }),
                  ext == "img" || ext == "raw" else {
                return false
            }
            return true
        }
    }

    public struct DiscoveredVirtualDiskFile: Equatable, Sendable {
        public let engine: ContainerEngineKind
        public let url: URL
        public let allocatedBytes: Int64
        public let modifiedAt: Date?

        public init(engine: ContainerEngineKind, url: URL, allocatedBytes: Int64, modifiedAt: Date?) {
            self.engine = engine
            self.url = url
            self.allocatedBytes = max(0, allocatedBytes)
            self.modifiedAt = modifiedAt
        }
    }

    /// Identifies which container engine owns `targetURL` under `homeDirectory` (using canonical paths).
    public static func matchingEngine(for targetURL: URL, homeDirectory: URL) -> ContainerEngineKind? {
        let normalizedTarget = SafePathPolicy.normalizedRealPOSIXPath(targetURL.resolvingSymlinksInPath())
        let stdHome = homeDirectory.resolvingSymlinksInPath().standardizedFileURL
        for engine in Self.allCases {
            let root = engine.defaultStorageURL(homeDirectory: stdHome)
            let normalizedRoot = SafePathPolicy.normalizedRealPOSIXPath(root)
            if normalizedTarget.hasPrefix(normalizedRoot + "/") {
                return engine
            }
        }
        return nil
    }

    /// Safely enumerates real, non-symlink regular virtual disk files for this engine
    /// under `homeDirectory`, enforcing same-device `lstat` checks at every segment and
    /// never falling back to `.DS_Store` or arbitrary subdirectories.
    public func locateVirtualDiskFiles(homeDirectory: URL) -> [DiscoveredVirtualDiskFile] {
        let stdHome = homeDirectory.standardizedFileURL
        var homeInfo = stat()
        guard stdHome.path.withCString({ Darwin.lstat($0, &homeInfo) }) == 0,
              (homeInfo.st_mode & S_IFMT) == S_IFDIR else {
            return []
        }
        let expectedDevice = homeInfo.st_dev

        var rootCursor = stdHome
        for component in storageRootComponents {
            rootCursor.appendPathComponent(component, isDirectory: true)
            var dirInfo = stat()
            guard rootCursor.path.withCString({ Darwin.lstat($0, &dirInfo) }) == 0,
                  (dirInfo.st_mode & S_IFMT) == S_IFDIR,
                  dirInfo.st_dev == expectedDevice else {
                return []
            }
        }

        let canonicalRoot = rootCursor.resolvingSymlinksInPath().standardizedFileURL
        let fm = FileManager.default
        var found: [DiscoveredVirtualDiskFile] = []
        var stack: [(dir: URL, relative: [String])] = [(canonicalRoot, [])]
        var budget = 4_096

        while let (currentDir, relPath) = stack.popLast(), budget > 0 {
            guard relPath.count < 4,
                  let names = try? fm.contentsOfDirectory(atPath: currentDir.path) else {
                continue
            }
            for name in names.sorted() {
                if budget <= 0 { break }
                budget -= 1
                if name.isEmpty || name == "." || name == ".." { continue }
                let childURL = currentDir.appendingPathComponent(name, isDirectory: false)
                var st = stat()
                guard childURL.path.withCString({ Darwin.lstat($0, &st) }) == 0,
                      st.st_dev == expectedDevice else {
                    continue
                }
                let fileType = st.st_mode & S_IFMT
                if fileType == S_IFLNK { continue }
                let nextRel = relPath + [name]
                if fileType == S_IFREG {
                    guard isValidVirtualDiskRelativeComponents(nextRel) else { continue }
                    let allocated = max(0, Int64(st.st_blocks) * 512)
                    guard allocated > 0 else { continue }
                    let modDate = Date(timeIntervalSince1970: TimeInterval(st.st_mtimespec.tv_sec))
                    found.append(DiscoveredVirtualDiskFile(
                        engine: self,
                        url: childURL.standardizedFileURL,
                        allocatedBytes: allocated,
                        modifiedAt: modDate
                    ))
                } else if fileType == S_IFDIR {
                    if !name.hasPrefix(".") && nextRel.count < 4 {
                        stack.append((childURL, nextRel))
                    }
                }
            }
        }

        return found.sorted { lhs, rhs in
            if lhs.allocatedBytes != rhs.allocatedBytes {
                return lhs.allocatedBytes > rhs.allocatedBytes
            }
            return lhs.url.path < rhs.url.path
        }
    }

    public var plainPurposeDescription: String {
        switch self {
        case .dockerDesktop:
            return "以前让 AI 搭网站后端、跑本地测试数据库或沙盒服务时，Docker 自动创建的一块“虚拟硬盘文件”（相当于电脑里的小沙盒硬盘）。"
        case .orbStack:
            return "以前用 OrbStack 在本机跑容器服务、测试数据库或轻量虚拟机时留下的虚拟存储盘。"
        case .colima:
            return "以前 AI 或终端脚本用 Colima 启动本地容器环境时创建的虚拟硬盘。"
        case .lima:
            return "以前在本地启动轻量 Linux 虚拟环境（Lima）时留下的磁盘文件。"
        case .podmanMachine:
            return "以前用 Podman 跑本地容器服务时创建的虚拟硬盘文件。"
        case .appleContainer:
            return "以前让 AI 或命令行用苹果自带容器工具跑本地接口服务时留下的运行环境目录。"
        }
    }
}

public struct ContainerVirtualDiskFootprint: Identifiable, Codable, Equatable, Sendable {
    public let engine: ContainerEngineKind
    public let path: String
    public let exists: Bool
    public let allocatedBytes: Int64
    public let logicalBytes: Int64
    public let fileCount: Int
    public let lastModifiedAt: Date?
    public let isEngineRunning: Bool
    public let forensicClues: [String]

    public var id: String { engine.rawValue }

    /// How much apparent sparse logical size exceeds physical APFS block allocation.
    public var sparseOverheadBytes: Int64 {
        max(0, logicalBytes - allocatedBytes)
    }

    public var canMoveToTrashWhenStopped: Bool {
        exists && allocatedBytes > 0 && !isEngineRunning
    }

    public func idleDays(from now: Date = Date()) -> Int? {
        guard let lastModifiedAt else { return nil }
        let seconds = max(0, now.timeIntervalSince(lastModifiedAt))
        return Int(seconds / 86_400)
    }

    private enum CodingKeys: String, CodingKey {
        case engine, path, exists, allocatedBytes, logicalBytes, fileCount
        case lastModifiedAt, isEngineRunning, forensicClues
    }

    public init(
        engine: ContainerEngineKind,
        path: String,
        exists: Bool,
        allocatedBytes: Int64,
        logicalBytes: Int64,
        fileCount: Int,
        lastModifiedAt: Date? = nil,
        isEngineRunning: Bool = false,
        forensicClues: [String] = []
    ) {
        self.engine = engine
        self.path = path
        self.exists = exists
        self.allocatedBytes = max(0, allocatedBytes)
        self.logicalBytes = max(0, logicalBytes)
        self.fileCount = max(0, fileCount)
        self.lastModifiedAt = lastModifiedAt
        self.isEngineRunning = isEngineRunning
        self.forensicClues = forensicClues
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.engine = try c.decode(ContainerEngineKind.self, forKey: .engine)
        self.path = try c.decode(String.self, forKey: .path)
        self.exists = try c.decode(Bool.self, forKey: .exists)
        self.allocatedBytes = max(0, try c.decode(Int64.self, forKey: .allocatedBytes))
        self.logicalBytes = max(0, try c.decode(Int64.self, forKey: .logicalBytes))
        self.fileCount = max(0, try c.decode(Int.self, forKey: .fileCount))
        self.lastModifiedAt = try c.decodeIfPresent(Date.self, forKey: .lastModifiedAt)
        self.isEngineRunning = try c.decodeIfPresent(Bool.self, forKey: .isEngineRunning) ?? false
        self.forensicClues = try c.decodeIfPresent([String].self, forKey: .forensicClues) ?? []
    }
}

public struct DockerStorageCategory: Identifiable, Codable, Equatable, Sendable {
    public let kind: String
    public let totalCount: Int
    public let activeCount: Int
    public let sizeText: String
    public let reclaimableText: String
    public let estimatedReclaimableBytes: Int64
    public let isReadOnlyProtected: Bool

    public var id: String { kind }

    public init(
        kind: String,
        totalCount: Int,
        activeCount: Int,
        sizeText: String,
        reclaimableText: String,
        estimatedReclaimableBytes: Int64,
        isReadOnlyProtected: Bool
    ) {
        self.kind = kind
        self.totalCount = max(0, totalCount)
        self.activeCount = max(0, activeCount)
        self.sizeText = sizeText
        self.reclaimableText = reclaimableText
        self.estimatedReclaimableBytes = max(0, estimatedReclaimableBytes)
        self.isReadOnlyProtected = isReadOnlyProtected
    }
}

public enum DockerDaemonStatus: String, Codable, Equatable, Sendable {
    case running
    case offline
    case cliNotInstalled
    case unreadable
}

public struct DockerDaemonAudit: Codable, Equatable, Sendable {
    public let status: DockerDaemonStatus
    public let executablePath: String?
    public let categories: [DockerStorageCategory]
    public let danglingImageCount: Int
    public let danglingImageBytes: Int64
    public let buildCacheReclaimableBytes: Int64
    public let runningContainerCount: Int
    public let diagnostic: String

    public init(
        status: DockerDaemonStatus,
        executablePath: String?,
        categories: [DockerStorageCategory],
        danglingImageCount: Int,
        danglingImageBytes: Int64,
        buildCacheReclaimableBytes: Int64,
        runningContainerCount: Int,
        diagnostic: String
    ) {
        self.status = status
        self.executablePath = executablePath
        self.categories = categories
        self.danglingImageCount = max(0, danglingImageCount)
        self.danglingImageBytes = max(0, danglingImageBytes)
        self.buildCacheReclaimableBytes = max(0, buildCacheReclaimableBytes)
        self.runningContainerCount = max(0, runningContainerCount)
        self.diagnostic = diagnostic
    }
}

public struct SimulatorDeviceRecord: Identifiable, Codable, Equatable, Sendable {
    public let id: String
    public let name: String
    public let runtimeDisplayName: String
    public let state: String
    public let isAvailable: Bool
    public let dataBytes: Int64
    public let dataPath: String?

    public var isBooted: Bool {
        state.caseInsensitiveCompare("Booted") == .orderedSame
    }

    public init(
        id: String,
        name: String,
        runtimeDisplayName: String,
        state: String,
        isAvailable: Bool,
        dataBytes: Int64,
        dataPath: String?
    ) {
        self.id = id
        self.name = name
        self.runtimeDisplayName = runtimeDisplayName
        self.state = state
        self.isAvailable = isAvailable
        self.dataBytes = max(0, dataBytes)
        self.dataPath = dataPath
    }
}

public struct SimulatorDeepAudit: Codable, Equatable, Sendable {
    public let simctlExecutablePath: String?
    public let totalDeviceCount: Int
    public let bootedDeviceCount: Int
    public let unavailableDeviceCount: Int
    public let unavailableShutdownCount: Int
    public let unavailableBytes: Int64
    public let availableDevicesBytes: Int64
    public let coreSimulatorCachePath: String
    public let coreSimulatorCacheBytes: Int64
    public let topDevices: [SimulatorDeviceRecord]
    public let unavailableDevices: [SimulatorDeviceRecord]
    public let runtimes: [SimulatorRuntimeRecord]
    public let runtimeTotalBytes: Int64
    public let runtimeDeletableBytes: Int64
    public let diagnostic: String

    public var canDeleteUnavailableDevices: Bool {
        unavailableDeviceCount > 0 && unavailableDeviceCount == unavailableShutdownCount && bootedDeviceCount == 0
    }

    public var canTrashCoreSimulatorCaches: Bool {
        coreSimulatorCacheBytes > 0 && bootedDeviceCount == 0
    }

    public func devices(for runtime: SimulatorRuntimeRecord) -> [SimulatorDeviceRecord] {
        let targetKey = Self.normalizedRuntimeMatchKey(runtime.name)
        let altKey = Self.normalizedRuntimeMatchKey(runtime.runtimeIdentifier)
        var seen = Set<String>()
        var matched: [SimulatorDeviceRecord] = []
        for dev in (topDevices + unavailableDevices) {
            guard seen.insert(dev.id).inserted else { continue }
            let devKey = Self.normalizedRuntimeMatchKey(dev.runtimeDisplayName)
            if (!targetKey.isEmpty && devKey == targetKey)
                || (!altKey.isEmpty && devKey == altKey) {
                matched.append(dev)
            }
        }
        return matched
    }

    public func bootedDevices(for runtime: SimulatorRuntimeRecord) -> [SimulatorDeviceRecord] {
        devices(for: runtime).filter(\.isBooted)
    }

    public func notableDeviceNames(for runtime: SimulatorRuntimeRecord, limit: Int = 3) -> [String] {
        let list = devices(for: runtime)
        let sorted = list.sorted { lhs, rhs in
            if lhs.isBooted != rhs.isBooted { return lhs.isBooted && !rhs.isBooted }
            let lhsCustom = Self.isCustomDeviceName(lhs.name)
            let rhsCustom = Self.isCustomDeviceName(rhs.name)
            if lhsCustom != rhsCustom { return lhsCustom && !rhsCustom }
            if lhs.dataBytes != rhs.dataBytes { return lhs.dataBytes > rhs.dataBytes }
            return lhs.name < rhs.name
        }
        var names: [String] = []
        for dev in sorted where !names.contains(dev.name) {
            names.append(dev.name)
            if names.count >= max(1, limit) { break }
        }
        return names
    }

    private static func normalizedRuntimeMatchKey(_ raw: String) -> String {
        let stripped = raw
            .replacingOccurrences(of: "com.apple.CoreSimulator.SimRuntime.", with: "")
            .lowercased()
        let scalars = stripped.unicodeScalars.filter { CharacterSet.alphanumerics.contains($0) }
        return String(String.UnicodeScalarView(scalars))
    }

    private static func isCustomDeviceName(_ name: String) -> Bool {
        let prefixes = ["iPhone", "iPad", "Apple Watch", "Apple TV", "Apple Vision"]
        return !prefixes.contains(where: { name.hasPrefix($0) })
    }

    public init(
        simctlExecutablePath: String?,
        totalDeviceCount: Int,
        bootedDeviceCount: Int,
        unavailableDeviceCount: Int,
        unavailableShutdownCount: Int,
        unavailableBytes: Int64,
        availableDevicesBytes: Int64,
        coreSimulatorCachePath: String,
        coreSimulatorCacheBytes: Int64,
        topDevices: [SimulatorDeviceRecord],
        unavailableDevices: [SimulatorDeviceRecord] = [],
        runtimes: [SimulatorRuntimeRecord],
        runtimeTotalBytes: Int64,
        runtimeDeletableBytes: Int64,
        diagnostic: String
    ) {
        self.simctlExecutablePath = simctlExecutablePath
        self.totalDeviceCount = max(0, totalDeviceCount)
        self.bootedDeviceCount = max(0, bootedDeviceCount)
        self.unavailableDeviceCount = max(0, unavailableDeviceCount)
        self.unavailableShutdownCount = max(0, unavailableShutdownCount)
        self.unavailableBytes = max(0, unavailableBytes)
        self.availableDevicesBytes = max(0, availableDevicesBytes)
        self.coreSimulatorCachePath = coreSimulatorCachePath
        self.coreSimulatorCacheBytes = max(0, coreSimulatorCacheBytes)
        self.topDevices = topDevices
        self.unavailableDevices = unavailableDevices
        self.runtimes = runtimes
        self.runtimeTotalBytes = max(0, runtimeTotalBytes)
        self.runtimeDeletableBytes = max(0, runtimeDeletableBytes)
        self.diagnostic = diagnostic
    }
}

public enum ContainerSimulatorActionKind: String, CaseIterable, Codable, Identifiable, Sendable {
    case pruneDockerBuildCache = "prune_docker_build_cache"
    case pruneDockerDanglingImages = "prune_docker_dangling_images"
    case deleteUnavailableSimulators = "delete_unavailable_simulators"
    case trashCoreSimulatorCaches = "trash_coresimulator_caches"

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .pruneDockerBuildCache:
            return "清理容器打包留下的临时废料"
        case .pruneDockerDanglingImages:
            return "清理更新后作废的旧容器碎片"
        case .deleteUnavailableSimulators:
            return "删掉升级后已打不开的旧虚拟手机"
        case .trashCoreSimulatorCaches:
            return "清理虚拟手机的临时加速缓存（移入废纸篓）"
        }
    }

    public var commandPreview: String {
        switch self {
        case .pruneDockerBuildCache:
            return "docker builder prune -f"
        case .pruneDockerDanglingImages:
            return "docker image prune -f"
        case .deleteUnavailableSimulators:
            return "xcrun simctl delete unavailable"
        case .trashCoreSimulatorCaches:
            return "Trash ~/Library/Developer/CoreSimulator/Caches/*"
        }
    }

    public var safetyBoundaryNote: String {
        switch self {
        case .pruneDockerBuildCache:
            return "以前让 AI 构建容器镜像时攒下的中间过程文件；清掉不影响正在跑的服务、已有镜像和你的本地数据库。"
        case .pruneDockerDanglingImages:
            return "只清理镜像重新打包后被替换下来的无用旧碎片；所有正在用和有名字的正常镜像都完整保留。"
        case .deleteUnavailableSimulators:
            return "系统或 Xcode 升级后已经无法使用的旧款虚拟手机记录；你现在还能正常打开的虚拟手机不受影响。"
        case .trashCoreSimulatorCaches:
            return "确认没有虚拟手机在后台运行时才会放进废纸篓；以后再打开虚拟手机时系统会自动重新生成。"
        }
    }
}

public struct ContainerSimulatorSnapshot: Codable, Equatable, Sendable {
    public let capturedAt: Date
    public let virtualDisks: [ContainerVirtualDiskFootprint]
    public let dockerDaemon: DockerDaemonAudit
    public let simulator: SimulatorDeepAudit

    public var totalVirtualDiskAllocatedBytes: Int64 {
        virtualDisks.reduce(0) { $0 + $1.allocatedBytes }
    }

    public var totalVirtualDiskLogicalBytes: Int64 {
        virtualDisks.reduce(0) { $0 + $1.logicalBytes }
    }

    public var totalSafeReclaimableBytes: Int64 {
        var sum: Int64 = 0
        if dockerDaemon.status == .running {
            sum += dockerDaemon.buildCacheReclaimableBytes
            sum += dockerDaemon.danglingImageBytes
        }
        if simulator.canDeleteUnavailableDevices {
            sum += simulator.unavailableBytes
        }
        if simulator.canTrashCoreSimulatorCaches {
            sum += simulator.coreSimulatorCacheBytes
        }
        return sum
    }

    public func estimatedBytes(for action: ContainerSimulatorActionKind) -> Int64 {
        switch action {
        case .pruneDockerBuildCache:
            return dockerDaemon.status == .running ? dockerDaemon.buildCacheReclaimableBytes : 0
        case .pruneDockerDanglingImages:
            return dockerDaemon.status == .running ? dockerDaemon.danglingImageBytes : 0
        case .deleteUnavailableSimulators:
            return simulator.canDeleteUnavailableDevices ? simulator.unavailableBytes : 0
        case .trashCoreSimulatorCaches:
            return simulator.canTrashCoreSimulatorCaches ? simulator.coreSimulatorCacheBytes : 0
        }
    }

    public func isActionEligible(_ action: ContainerSimulatorActionKind) -> Bool {
        switch action {
        case .pruneDockerBuildCache:
            return dockerDaemon.status == .running && dockerDaemon.buildCacheReclaimableBytes > 0
        case .pruneDockerDanglingImages:
            return dockerDaemon.status == .running && (dockerDaemon.danglingImageCount > 0 || dockerDaemon.danglingImageBytes > 0)
        case .deleteUnavailableSimulators:
            return simulator.canDeleteUnavailableDevices
        case .trashCoreSimulatorCaches:
            return simulator.canTrashCoreSimulatorCaches
        }
    }

    public func redactedForExternalExport(homeDirectory: URL) -> ContainerSimulatorSnapshot {
        let homePath = homeDirectory.standardizedFileURL.path
        func redact(_ value: String) -> String {
            if value == homePath { return "~" }
            if value.hasPrefix(homePath + "/") {
                return "~" + value.dropFirst(homePath.count)
            }
            return value
        }

        let redactedDisks = virtualDisks.map { disk in
            ContainerVirtualDiskFootprint(
                engine: disk.engine,
                path: redact(disk.path),
                exists: disk.exists,
                allocatedBytes: disk.allocatedBytes,
                logicalBytes: disk.logicalBytes,
                fileCount: disk.fileCount,
                lastModifiedAt: disk.lastModifiedAt,
                isEngineRunning: disk.isEngineRunning,
                forensicClues: []
            )
        }
        let redactedDevices = simulator.topDevices.map { dev in
            SimulatorDeviceRecord(
                id: String(dev.id.prefix(8)),
                name: dev.name,
                runtimeDisplayName: dev.runtimeDisplayName,
                state: dev.state,
                isAvailable: dev.isAvailable,
                dataBytes: dev.dataBytes,
                dataPath: dev.dataPath.map(redact)
            )
        }
        let redactedUnavailableDevices = simulator.unavailableDevices.map { dev in
            SimulatorDeviceRecord(
                id: String(dev.id.prefix(8)),
                name: dev.name,
                runtimeDisplayName: dev.runtimeDisplayName,
                state: dev.state,
                isAvailable: dev.isAvailable,
                dataBytes: dev.dataBytes,
                dataPath: dev.dataPath.map(redact)
            )
        }
        let redactedSim = SimulatorDeepAudit(
            simctlExecutablePath: simulator.simctlExecutablePath.map(redact),
            totalDeviceCount: simulator.totalDeviceCount,
            bootedDeviceCount: simulator.bootedDeviceCount,
            unavailableDeviceCount: simulator.unavailableDeviceCount,
            unavailableShutdownCount: simulator.unavailableShutdownCount,
            unavailableBytes: simulator.unavailableBytes,
            availableDevicesBytes: simulator.availableDevicesBytes,
            coreSimulatorCachePath: redact(simulator.coreSimulatorCachePath),
            coreSimulatorCacheBytes: simulator.coreSimulatorCacheBytes,
            topDevices: redactedDevices,
            unavailableDevices: redactedUnavailableDevices,
            runtimes: simulator.runtimes,
            runtimeTotalBytes: simulator.runtimeTotalBytes,
            runtimeDeletableBytes: simulator.runtimeDeletableBytes,
            diagnostic: redact(simulator.diagnostic)
        )
        return ContainerSimulatorSnapshot(
            capturedAt: capturedAt,
            virtualDisks: redactedDisks,
            dockerDaemon: DockerDaemonAudit(
                status: dockerDaemon.status,
                executablePath: dockerDaemon.executablePath.map(redact),
                categories: dockerDaemon.categories,
                danglingImageCount: dockerDaemon.danglingImageCount,
                danglingImageBytes: dockerDaemon.danglingImageBytes,
                buildCacheReclaimableBytes: dockerDaemon.buildCacheReclaimableBytes,
                runningContainerCount: dockerDaemon.runningContainerCount,
                diagnostic: redact(dockerDaemon.diagnostic)
            ),
            simulator: redactedSim
        )
    }

    public init(
        capturedAt: Date,
        virtualDisks: [ContainerVirtualDiskFootprint],
        dockerDaemon: DockerDaemonAudit,
        simulator: SimulatorDeepAudit
    ) {
        self.capturedAt = capturedAt
        self.virtualDisks = virtualDisks
        self.dockerDaemon = dockerDaemon
        self.simulator = simulator
    }
}

public struct ContainerSimulatorAuditor: Sendable {
    public let homeDirectory: URL

    public init(homeDirectory: URL = FileManager.default.homeDirectoryForCurrentUser) {
        self.homeDirectory = homeDirectory.standardizedFileURL
    }

    /// Diagnostic copy for the Docker daemon row. It never uses interface-relative
    /// directions, and it does not describe a Docker Desktop disk that is not present.
    public static func dockerDaemonDiagnostic(
        status: DockerDaemonStatus,
        dockerDesktopDiskExists: Bool
    ) -> String {
        switch status {
        case .cliNotInstalled:
            return "本机未安装 Docker 命令行工具。各容器引擎的虚拟磁盘占用在虚拟磁盘清单里单独列出。"
        case .offline:
            if dockerDesktopDiskExists {
                return "Docker 命令行工具在，但守护进程当前没有运行。Docker Desktop 虚拟磁盘仍在清单中；确认不再使用后，可在 CleanNest 容器页把它移入废纸篓。"
            }
            return "Docker 命令行工具在，但守护进程当前没有运行。本机没有 Docker Desktop 虚拟磁盘，这条说明不代表其他容器引擎的磁盘。"
        case .running:
            return "容器服务当前正在运行；正在使用的容器和本地数据库已自动保护，不会误删。"
        case .unreadable:
            return "容器软件响应较慢，当前仅展示安全只读信息。"
        }
    }

    public func audit() async -> ContainerSimulatorSnapshot {
        let home = homeDirectory
        let runningEngines = Self.activeRunningEngines()
        async let disksTask = Task.detached(priority: .utility) {
            Self.measureVirtualDisks(homeDirectory: home, runningEngines: runningEngines)
        }.value
        async let dockerTask = inspectDockerDaemon()
        async let simTask = inspectSimulators()

        let (rawDisks, rawDocker, sim) = await (disksTask, dockerTask, simTask)
        let dockerDesktopExists = rawDisks.contains { $0.engine == .dockerDesktop && $0.exists }
        let docker = DockerDaemonAudit(
            status: rawDocker.status,
            executablePath: rawDocker.executablePath,
            categories: rawDocker.categories,
            danglingImageCount: rawDocker.danglingImageCount,
            danglingImageBytes: rawDocker.danglingImageBytes,
            buildCacheReclaimableBytes: rawDocker.buildCacheReclaimableBytes,
            runningContainerCount: rawDocker.runningContainerCount,
            diagnostic: Self.dockerDaemonDiagnostic(
                status: rawDocker.status,
                dockerDesktopDiskExists: dockerDesktopExists
            )
        )
        let disks: [ContainerVirtualDiskFootprint] = rawDisks.map { disk in
            if disk.engine == .dockerDesktop && docker.status == .running && !disk.isEngineRunning {
                return ContainerVirtualDiskFootprint(
                    engine: disk.engine,
                    path: disk.path,
                    exists: disk.exists,
                    allocatedBytes: disk.allocatedBytes,
                    logicalBytes: disk.logicalBytes,
                    fileCount: disk.fileCount,
                    lastModifiedAt: disk.lastModifiedAt,
                    isEngineRunning: true,
                    forensicClues: disk.forensicClues
                )
            }
            return disk
        }
        return ContainerSimulatorSnapshot(
            capturedAt: Date(),
            virtualDisks: disks,
            dockerDaemon: docker,
            simulator: sim
        )
    }

    public static func activeRunningEngines() -> Set<ContainerEngineKind> {
        let maxCount = proc_listallpids(nil, 0)
        guard maxCount > 0 else { return [] }
        let capacity = Int(maxCount) + 64
        var pids = [pid_t](repeating: 0, count: capacity)
        let bytesFilled = pids.withUnsafeMutableBufferPointer { buf -> Int32 in
            guard let base = buf.baseAddress else { return 0 }
            return proc_listallpids(base, Int32(capacity * MemoryLayout<pid_t>.stride))
        }
        guard bytesFilled > 0 else { return [] }
        let count = min(capacity, Int(bytesFilled) / MemoryLayout<pid_t>.stride)

        var running = Set<ContainerEngineKind>()
        var pathBuffer = [CChar](repeating: 0, count: Int(MAXPATHLEN) * 4)

        for idx in 0..<count {
            let pid = pids[idx]
            guard pid > 0 else { continue }
            let length = pathBuffer.withUnsafeMutableBufferPointer { buf -> Int32 in
                guard let base = buf.baseAddress else { return 0 }
                return proc_pidpath(pid, base, UInt32(buf.count))
            }
            guard length > 0 else { continue }
            let path = String(cString: pathBuffer)
            // Explicitly ignore macOS socket-activated privileged root helper com.docker.vmnetd,
            // which stays resident even when Docker Desktop has been closed for months.
            if path == "/Library/PrivilegedHelperTools/com.docker.vmnetd" {
                continue
            }
            let lower = path.lowercased()
            let last = (path as NSString).lastPathComponent.lowercased()

            if lower.hasPrefix("/applications/docker.app/")
                || last == "com.docker.backend"
                || last == "com.docker.virtualization"
                || last == "docker desktop" {
                running.insert(.dockerDesktop)
            }
            if lower.hasPrefix("/applications/orbstack.app/")
                || last == "orbstack"
                || last == "orbstack-vm"
                || lower.contains("/orbstack.app/contents/") {
                running.insert(.orbStack)
            }
            if last == "colima" || lower.contains("/.colima/") {
                running.insert(.colima)
            }
            if last == "limactl" || lower.contains("/.lima/") {
                running.insert(.lima)
            }
            if last == "podman" || last == "gvproxy" || lower.contains("/containers/podman/") {
                running.insert(.podmanMachine)
            }
            if lower.contains("com.apple.container")
                || last == "container-apiserver"
                || lower.contains("/libexec/container/") {
                running.insert(.appleContainer)
            }
        }
        return running
    }

    public static func measureVirtualDisks(
        homeDirectory: URL,
        runningEngines: Set<ContainerEngineKind>? = nil
    ) -> [ContainerVirtualDiskFootprint] {
        let fm = FileManager.default
        let activeSet = runningEngines ?? activeRunningEngines()
        let keys: Set<URLResourceKey> = [
            .isRegularFileKey,
            .isSymbolicLinkKey,
            .fileSizeKey,
            .totalFileAllocatedSizeKey,
            .fileAllocatedSizeKey,
            .contentModificationDateKey
        ]

        return ContainerEngineKind.allCases.map { engine in
            let root = engine.defaultStorageURL(homeDirectory: homeDirectory)
            var isDir: ObjCBool = false
            guard fm.fileExists(atPath: root.path, isDirectory: &isDir), isDir.boolValue else {
                return ContainerVirtualDiskFootprint(
                    engine: engine,
                    path: root.path,
                    exists: false,
                    allocatedBytes: 0,
                    logicalBytes: 0,
                    fileCount: 0,
                    lastModifiedAt: nil,
                    isEngineRunning: activeSet.contains(engine),
                    forensicClues: []
                )
            }

            var allocated: Int64 = 0
            var logical: Int64 = 0
            var count = 0
            var latestModified: Date?
            var largestFileName: String?
            var largestFileAlloc: Int64 = 0

            if let enumerator = fm.enumerator(
                at: root,
                includingPropertiesForKeys: Array(keys),
                options: [.skipsPackageDescendants]
            ) {
                for case let fileURL as URL in enumerator {
                    if count >= 25_000 { break }
                    guard let vals = try? fileURL.resourceValues(forKeys: keys),
                          vals.isSymbolicLink != true,
                          vals.isRegularFile == true else {
                        continue
                    }
                    count += 1
                    let fileLogical = Int64(vals.fileSize ?? 0)
                    let fileAlloc = Int64(vals.totalFileAllocatedSize ?? vals.fileAllocatedSize ?? vals.fileSize ?? 0)
                    logical += max(0, fileLogical)
                    allocated += max(0, fileAlloc)
                    if let mod = vals.contentModificationDate {
                        if let current = latestModified {
                            if mod > current { latestModified = mod }
                        } else {
                            latestModified = mod
                        }
                    }
                    if fileAlloc > largestFileAlloc {
                        largestFileAlloc = fileAlloc
                        largestFileName = fileURL.lastPathComponent
                    }
                }
            }

            if latestModified == nil {
                latestModified = (try? root.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate
            }

            let clues = collectForensicClues(
                engine: engine,
                root: root,
                largestFileName: largestFileName
            )

            return ContainerVirtualDiskFootprint(
                engine: engine,
                path: root.path,
                exists: true,
                allocatedBytes: allocated,
                logicalBytes: max(allocated, logical),
                fileCount: count,
                lastModifiedAt: latestModified,
                isEngineRunning: activeSet.contains(engine),
                forensicClues: clues
            )
        }
    }

    private static func collectForensicClues(
        engine: ContainerEngineKind,
        root: URL,
        largestFileName: String?
    ) -> [String] {
        let fm = FileManager.default
        var clues: [String] = []

        func visibleSubdirectoryNames(at dir: URL, excluding ignored: Set<String> = [], limit: Int = 4) -> [String] {
            guard let items = try? fm.contentsOfDirectory(
                at: dir,
                includingPropertiesForKeys: [.isDirectoryKey, .isSymbolicLinkKey],
                options: [.skipsHiddenFiles]
            ) else {
                return []
            }
            var names: [String] = []
            for item in items.sorted(by: { $0.lastPathComponent < $1.lastPathComponent }) {
                let name = item.lastPathComponent
                if ignored.contains(name) { continue }
                guard let vals = try? item.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey]),
                      vals.isSymbolicLink != true,
                      vals.isDirectory == true else {
                    continue
                }
                names.append(name)
                if names.count >= limit { break }
            }
            return names
        }

        switch engine {
        case .appleContainer:
            let containerNames = visibleSubdirectoryNames(at: root.appendingPathComponent("containers", isDirectory: true))
            if !containerNames.isEmpty {
                clues.append(CoreText.format("容器目录：%@", "\(containerNames.joined(separator: "、"))"))
            }
            let volumeNames = visibleSubdirectoryNames(at: root.appendingPathComponent("volumes", isDirectory: true))
            if volumeNames.isEmpty {
                clues.append("无独立持久化数据卷")
            } else {
                clues.append(CoreText.format("含数据卷：%@", "\(volumeNames.joined(separator: "、"))"))
            }
        case .dockerDesktop:
            if let largestFileName, !largestFileName.isEmpty {
                clues.append(CoreText.format("虚拟磁盘文件：%@", "\(largestFileName)"))
            }
        case .colima, .lima:
            let profiles = visibleSubdirectoryNames(
                at: root,
                excluding: ["_caches", "_networks", "_config", " caches", "networks"]
            )
            if !profiles.isEmpty {
                clues.append(CoreText.format("实例名称：%@", "\(profiles.joined(separator: "、"))"))
            }
        case .orbStack, .podmanMachine:
            let machines = visibleSubdirectoryNames(at: root)
            if !machines.isEmpty {
                clues.append(CoreText.format("环境目录：%@", "\(machines.joined(separator: "、"))"))
            } else if let largestFileName, !largestFileName.isEmpty {
                clues.append(CoreText.format("磁盘镜像：%@", "\(largestFileName)"))
            }
        }
        return clues
    }

    public static func locateDockerCLI() -> URL? {
        let candidates = [
            "/Applications/Docker.app/Contents/Resources/bin/docker",
            "/Applications/OrbStack.app/Contents/MacOS/xbin/docker",
            "/opt/homebrew/bin/docker",
            "/usr/local/bin/docker"
        ]
        for path in candidates where FileManager.default.isExecutableFile(atPath: path) {
            return URL(fileURLWithPath: path)
        }
        return nil
    }

    public static func locateSimctl() -> (executable: URL, prefixArgs: [String], env: [String: String])? {
        let xcodeDev = "/Applications/Xcode.app/Contents/Developer"
        let directSimctl = "\(xcodeDev)/usr/bin/simctl"
        if FileManager.default.isExecutableFile(atPath: directSimctl) {
            return (URL(fileURLWithPath: directSimctl), [], ["DEVELOPER_DIR": xcodeDev])
        }
        if FileManager.default.isExecutableFile(atPath: "/usr/bin/xcrun") {
            var env: [String: String] = [:]
            if FileManager.default.fileExists(atPath: xcodeDev) {
                env["DEVELOPER_DIR"] = xcodeDev
            }
            return (URL(fileURLWithPath: "/usr/bin/xcrun"), ["simctl"], env)
        }
        return nil
    }

    /// Parses newline-delimited JSON output from `docker system df --format json`.
    public static func parseDockerSystemDF(jsonLinesOutput: String) -> [DockerStorageCategory] {
        var categories: [DockerStorageCategory] = []
        for rawLine in jsonLinesOutput.components(separatedBy: .newlines) {
            let trimmed = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
            guard trimmed.hasPrefix("{"),
                  let data = trimmed.data(using: .utf8),
                  let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let typeName = obj["Type"] as? String else {
                continue
            }
            let total = Int(String(describing: obj["TotalCount"] ?? "0")) ?? 0
            let active = Int(String(describing: obj["Active"] ?? "0")) ?? 0
            let sizeText = (obj["Size"] as? String) ?? "0B"
            let reclaimableRaw = (obj["Reclaimable"] as? String) ?? "0B"
            let cleanReclaimable = reclaimableRaw.components(separatedBy: " (").first ?? reclaimableRaw
            let reclaimableBytes = parseHumanDockerByteString(cleanReclaimable)
            let isVolumes = typeName.lowercased().contains("volume")

            categories.append(
                DockerStorageCategory(
                    kind: typeName,
                    totalCount: total,
                    activeCount: active,
                    sizeText: sizeText,
                    reclaimableText: reclaimableRaw,
                    estimatedReclaimableBytes: reclaimableBytes,
                    isReadOnlyProtected: isVolumes
                )
            )
        }
        return categories
    }

    /// Parses human byte strings reported by Docker CLI (`1.24GB`, `420.5MB`, `812kB`, `1.5GiB`, `0B`).
    public static func parseHumanDockerByteString(_ raw: String) -> Int64 {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return 0 }
        let pattern = #"^([0-9]+(?:\.[0-9]+)?)\s*([KMGTPE]i?B|B)?$"#
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]),
              let match = regex.firstMatch(in: trimmed, range: NSRange(trimmed.startIndex..<trimmed.endIndex, in: trimmed)),
              let numberRange = Range(match.range(at: 1), in: trimmed),
              let value = Double(trimmed[numberRange]),
              value > 0 else {
            return 0
        }
        let unit: String
        if let unitRange = Range(match.range(at: 2), in: trimmed) {
            unit = trimmed[unitRange].uppercased()
        } else {
            unit = "B"
        }
        let multiplier: Double
        switch unit {
        case "KB": multiplier = 1_000
        case "KIB": multiplier = 1_024
        case "MB": multiplier = 1_000_000
        case "MIB": multiplier = 1_048_576
        case "GB": multiplier = 1_000_000_000
        case "GIB": multiplier = 1_073_741_824
        case "TB": multiplier = 1_000_000_000_000
        case "TIB": multiplier = 1_099_511_627_776
        default: multiplier = 1
        }
        let product = value * multiplier
        if product >= Double(Int64.max) { return Int64.max }
        return Int64(product.rounded())
    }

    /// Parses `xcrun simctl list devices -j` output into full device metrics.
    public static func parseSimulatorDevices(jsonData: Data) -> (
        total: Int,
        booted: Int,
        unavailable: Int,
        unavailableShutdown: Int,
        unavailableBytes: Int64,
        availableBytes: Int64,
        topDevices: [SimulatorDeviceRecord]
    )? {
        guard let root = try? JSONSerialization.jsonObject(with: jsonData) as? [String: Any],
              let devicesByRuntime = root["devices"] as? [String: Any] else {
            return nil
        }

        var total = 0
        var booted = 0
        var unavailable = 0
        var unavailableShutdown = 0
        var unavailableBytes: Int64 = 0
        var availableBytes: Int64 = 0
        var allRecords: [SimulatorDeviceRecord] = []

        for runtimeKey in devicesByRuntime.keys.sorted() {
            guard let list = devicesByRuntime[runtimeKey] as? [[String: Any]] else { continue }
            let runtimeLabel = runtimeKey
                .replacingOccurrences(of: "com.apple.CoreSimulator.SimRuntime.", with: "")
                .replacingOccurrences(of: "-", with: " ")

            for item in list {
                total += 1
                let udid = (item["udid"] as? String) ?? UUID().uuidString
                let name = (item["name"] as? String) ?? "Simulator"
                let state = (item["state"] as? String) ?? "Shutdown"
                let isAvailable = (item["isAvailable"] as? Bool) ?? true
                let size = max(0, (item["dataPathSize"] as? NSNumber)?.int64Value ?? 0)
                let dataPath = item["dataPath"] as? String

                if state.caseInsensitiveCompare("Booted") == .orderedSame {
                    booted += 1
                }
                if isAvailable {
                    availableBytes += size
                } else {
                    unavailable += 1
                    unavailableBytes += size
                    if state.caseInsensitiveCompare("Shutdown") == .orderedSame {
                        unavailableShutdown += 1
                    }
                }

                allRecords.append(
                    SimulatorDeviceRecord(
                        id: udid,
                        name: name,
                        runtimeDisplayName: runtimeLabel,
                        state: state,
                        isAvailable: isAvailable,
                        dataBytes: size,
                        dataPath: dataPath
                    )
                )
            }
        }

        allRecords.sort { lhs, rhs in
            if lhs.isBooted != rhs.isBooted { return lhs.isBooted && !rhs.isBooted }
            let defaultPrefixes = ["iPhone", "iPad", "Apple Watch", "Apple TV", "Apple Vision"]
            let lhsCustom = !defaultPrefixes.contains(where: { lhs.name.hasPrefix($0) })
            let rhsCustom = !defaultPrefixes.contains(where: { rhs.name.hasPrefix($0) })
            if lhsCustom != rhsCustom { return lhsCustom && !rhsCustom }
            if lhs.dataBytes != rhs.dataBytes { return lhs.dataBytes > rhs.dataBytes }
            return lhs.name < rhs.name
        }

        return (
            total: total,
            booted: booted,
            unavailable: unavailable,
            unavailableShutdown: unavailableShutdown,
            unavailableBytes: unavailableBytes,
            availableBytes: availableBytes,
            topDevices: Array(allRecords.prefix(36))
        )
    }

    private func inspectDockerDaemon() async -> DockerDaemonAudit {
        guard let dockerURL = Self.locateDockerCLI() else {
            return DockerDaemonAudit(
                status: .cliNotInstalled,
                executablePath: nil,
                categories: [],
                danglingImageCount: 0,
                danglingImageBytes: 0,
                buildCacheReclaimableBytes: 0,
                runningContainerCount: 0,
                diagnostic: Self.dockerDaemonDiagnostic(status: .cliNotInstalled, dockerDesktopDiskExists: false)
            )
        }

        let runner = CommandRunner()
        do {
            let dfResult = try await runner.run(
                executable: dockerURL,
                arguments: ["system", "df", "--format", "json"],
                timeout: 8
            )
            guard dfResult.exitCode == 0 else {
                return DockerDaemonAudit(
                    status: .offline,
                    executablePath: dockerURL.path,
                    categories: [],
                    danglingImageCount: 0,
                    danglingImageBytes: 0,
                    buildCacheReclaimableBytes: 0,
                    runningContainerCount: 0,
                    diagnostic: Self.dockerDaemonDiagnostic(status: .offline, dockerDesktopDiskExists: false)
                )
            }

            let categories = Self.parseDockerSystemDF(jsonLinesOutput: dfResult.standardOutput)
            let buildCacheBytes = categories
                .first(where: { $0.kind.lowercased().contains("build") })?
                .estimatedReclaimableBytes ?? 0
            let runningContainers = categories
                .first(where: { $0.kind.lowercased().contains("container") })?
                .activeCount ?? 0

            var danglingCount = 0
            var danglingBytes: Int64 = 0
            if let danglingRes = try? await runner.run(
                executable: dockerURL,
                arguments: ["images", "-f", "dangling=true", "--format", "{{.Size}}"],
                timeout: 6
            ), danglingRes.exitCode == 0 {
                let lines = danglingRes.standardOutput
                    .components(separatedBy: .newlines)
                    .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                    .filter { !$0.isEmpty }
                danglingCount = lines.count
                danglingBytes = lines.reduce(0) { $0 + Self.parseHumanDockerByteString($1) }
            }

            return DockerDaemonAudit(
                status: .running,
                executablePath: dockerURL.path,
                categories: categories,
                danglingImageCount: danglingCount,
                danglingImageBytes: danglingBytes,
                buildCacheReclaimableBytes: buildCacheBytes,
                runningContainerCount: runningContainers,
                diagnostic: Self.dockerDaemonDiagnostic(status: .running, dockerDesktopDiskExists: false)
            )
        } catch {
            return DockerDaemonAudit(
                status: .unreadable,
                executablePath: dockerURL.path,
                categories: [],
                danglingImageCount: 0,
                danglingImageBytes: 0,
                buildCacheReclaimableBytes: 0,
                runningContainerCount: 0,
                diagnostic: Self.dockerDaemonDiagnostic(status: .unreadable, dockerDesktopDiskExists: false)
            )
        }
    }

    private func inspectSimulators() async -> SimulatorDeepAudit {
        let cacheRoot = homeDirectory.appendingPathComponent("Library/Developer/CoreSimulator/Caches", isDirectory: true)
        let cacheBytes: Int64 = {
            var isDir: ObjCBool = false
            guard FileManager.default.fileExists(atPath: cacheRoot.path, isDirectory: &isDir), isDir.boolValue else {
                return 0
            }
            return FileTree.metrics(of: cacheRoot, maximumEntries: 25_000, stayOnFileSystem: true).allocatedBytes
        }()

        guard let simctl = Self.locateSimctl() else {
            return SimulatorDeepAudit(
                simctlExecutablePath: nil,
                totalDeviceCount: 0,
                bootedDeviceCount: 0,
                unavailableDeviceCount: 0,
                unavailableShutdownCount: 0,
                unavailableBytes: 0,
                availableDevicesBytes: 0,
                coreSimulatorCachePath: cacheRoot.path,
                coreSimulatorCacheBytes: cacheBytes,
                topDevices: [],
                runtimes: [],
                runtimeTotalBytes: 0,
                runtimeDeletableBytes: 0,
                diagnostic: "未检测到 Xcode simctl；仅展示本机 CoreSimulator 缓存目录体积。"
            )
        }

        let runner = CommandRunner()
        async let devicesRes = try? runner.run(
            executable: simctl.executable,
            arguments: simctl.prefixArgs + ["list", "devices", "-j"],
            environment: simctl.env,
            timeout: 12
        )
        async let runtimesRes = try? runner.run(
            executable: simctl.executable,
            arguments: simctl.prefixArgs + ["runtime", "list", "-j"],
            environment: simctl.env,
            timeout: 12
        )

        let (devOut, rtOut) = await (devicesRes, runtimesRes)
        let parsedDevices = devOut.flatMap { res -> (
            total: Int,
            booted: Int,
            unavailable: Int,
            unavailableShutdown: Int,
            unavailableBytes: Int64,
            availableBytes: Int64,
            topDevices: [SimulatorDeviceRecord]
        )? in
            guard res.exitCode == 0, let data = res.standardOutput.data(using: .utf8) else { return nil }
            return Self.parseSimulatorDevices(jsonData: data)
        }
        let unavailableList: [SimulatorDeviceRecord] = devOut.flatMap { res in
            guard res.exitCode == 0,
                  let data = res.standardOutput.data(using: .utf8) else { return nil }
            return Self.parseUnavailableSimulatorDevices(jsonData: data)
        } ?? []
        let parsedRuntimes = rtOut.flatMap { res -> SimulatorRuntimeAudit? in
            guard res.exitCode == 0, let data = res.standardOutput.data(using: .utf8) else { return nil }
            return NativeDeveloperStorageInspector.parseSimulatorRuntimes(jsonData: data)
        }

        return SimulatorDeepAudit(
            simctlExecutablePath: simctl.executable.path,
            totalDeviceCount: parsedDevices?.total ?? 0,
            bootedDeviceCount: parsedDevices?.booted ?? 0,
            unavailableDeviceCount: parsedDevices?.unavailable ?? 0,
            unavailableShutdownCount: parsedDevices?.unavailableShutdown ?? 0,
            unavailableBytes: parsedDevices?.unavailableBytes ?? 0,
            availableDevicesBytes: parsedDevices?.availableBytes ?? 0,
            coreSimulatorCachePath: cacheRoot.path,
            coreSimulatorCacheBytes: cacheBytes,
            topDevices: parsedDevices?.topDevices ?? [],
            unavailableDevices: unavailableList,
            runtimes: parsedRuntimes?.runtimes ?? [],
            runtimeTotalBytes: parsedRuntimes?.totalBytes ?? 0,
            runtimeDeletableBytes: parsedRuntimes?.deletableBytes ?? 0,
            diagnostic: (parsedDevices?.booted ?? 0) > 0
                ? "有虚拟手机正在后台运行中；为防误伤，临时缓存和旧设备清理已自动暂停保护。"
                : "当前没有虚拟手机在后台运行，可放心清理已打不开的旧设备与临时加速缓存。"
        )
    }

    public static func parseUnavailableSimulatorDevices(jsonData: Data) -> [SimulatorDeviceRecord] {
        guard let root = try? JSONSerialization.jsonObject(with: jsonData) as? [String: Any],
              let devicesByRuntime = root["devices"] as? [String: Any] else {
            return []
        }
        var unavailableRecords: [SimulatorDeviceRecord] = []
        for runtimeKey in devicesByRuntime.keys.sorted() {
            guard let list = devicesByRuntime[runtimeKey] as? [[String: Any]] else { continue }
            let runtimeLabel = runtimeKey
                .replacingOccurrences(of: "com.apple.CoreSimulator.SimRuntime.", with: "")
                .replacingOccurrences(of: "-", with: " ")
            for item in list {
                let isAvailable = (item["isAvailable"] as? Bool) ?? true
                guard !isAvailable else { continue }
                let udid = (item["udid"] as? String) ?? UUID().uuidString
                let name = (item["name"] as? String) ?? "Simulator"
                let state = (item["state"] as? String) ?? "Shutdown"
                let size = max(0, (item["dataPathSize"] as? NSNumber)?.int64Value ?? 0)
                let dataPath = item["dataPath"] as? String
                unavailableRecords.append(
                    SimulatorDeviceRecord(
                        id: udid,
                        name: name,
                        runtimeDisplayName: runtimeLabel,
                        state: state,
                        isAvailable: false,
                        dataBytes: size,
                        dataPath: dataPath
                    )
                )
            }
        }
        unavailableRecords.sort { lhs, rhs in
            if lhs.dataBytes != rhs.dataBytes { return lhs.dataBytes > rhs.dataBytes }
            return lhs.name < rhs.name
        }
        return Array(unavailableRecords.prefix(24))
    }
}
