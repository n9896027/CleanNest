import Darwin
import Foundation

/// A curated, read-only inventory, not a reconstruction of Apple's private
/// Storage category and never a deletion allow-list. No upstream code is used.
public enum SystemDataDisposition: String, Codable, CaseIterable, Sendable {
    case rebuildable, review, ownerManaged

    public var label: String {
        switch self {
        case .rebuildable: return "可重建 · 先复核"
        case .review: return "个人数据 · 勿直接删"
        case .ownerManaged: return "由所属工具管理"
        }
    }
}

public struct SystemDataLocation: Codable, Equatable, Identifiable, Sendable {
    public let id: String
    public let relativePath: String
    public let alternateRelativePaths: [String]
    public let name: String
    public let owner: String
    public let purpose: String
    public let impact: String
    public let disposition: SystemDataDisposition
    public let requiresProtectedAccess: Bool
    public let isSystemRootRelative: Bool

    private enum CodingKeys: String, CodingKey {
        case id, relativePath, alternateRelativePaths, name, owner, purpose, impact, disposition, requiresProtectedAccess, isSystemRootRelative
    }

    public init(
        id: String, relativePath: String, alternateRelativePaths: [String] = [],
        name: String, owner: String,
        purpose: String, impact: String, disposition: SystemDataDisposition,
        requiresProtectedAccess: Bool = false,
        isSystemRootRelative: Bool = false
    ) {
        self.id = id
        self.relativePath = relativePath
        self.alternateRelativePaths = alternateRelativePaths
        self.name = name
        self.owner = owner
        self.purpose = purpose
        self.impact = impact
        self.disposition = disposition
        self.requiresProtectedAccess = requiresProtectedAccess
        self.isSystemRootRelative = isSystemRootRelative
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            id: try container.decode(String.self, forKey: .id),
            relativePath: try container.decode(String.self, forKey: .relativePath),
            alternateRelativePaths: try container.decodeIfPresent([String].self, forKey: .alternateRelativePaths) ?? [],
            name: try container.decode(String.self, forKey: .name),
            owner: try container.decode(String.self, forKey: .owner),
            purpose: try container.decode(String.self, forKey: .purpose),
            impact: try container.decode(String.self, forKey: .impact),
            disposition: try container.decode(SystemDataDisposition.self, forKey: .disposition),
            requiresProtectedAccess: try container.decode(Bool.self, forKey: .requiresProtectedAccess),
            isSystemRootRelative: try container.decodeIfPresent(Bool.self, forKey: .isSystemRootRelative) ?? false
        )
    }

    public func url(in home: URL, systemRoot: URL = URL(fileURLWithPath: "/")) -> URL {
        let base = isSystemRootRelative ? systemRoot : home
        return base.appendingPathComponent(relativePath).standardizedFileURL
    }

    public var displayPath: String {
        isSystemRootRelative ? ("/" + relativePath) : ("~/" + relativePath)
    }

    public var allRelativePaths: [String] {
        [relativePath] + alternateRelativePaths
    }
}

public enum SystemDataCatalog {
    // Intentionally disjoint. Never measure a parent and its children twice.
    // Overrides/custom tool locations are not inferred from arbitrary config.
    public static let locations: [SystemDataLocation] = [
        .init(id: "app-caches", relativePath: "Library/Caches", name: "应用下载与运行缓存", owner: "多个 App",
              purpose: "应用下载过或为加快运行而保存的副本；其中也可能有离线内容。",
              impact: "先退出相关 App，再到清理空间逐项复核；下次打开可能变慢、重新下载或失去离线内容。不能整目录一键删。",
              disposition: .rebuildable, requiresProtectedAccess: true),
        .init(id: "user-logs", relativePath: "Library/Logs", name: "应用日志", owner: "多个 App",
              purpose: "记录应用运行和故障的信息，不是你的文档。",
              impact: "旧记录通常不影响日常使用，但删除后无法用它排查过去的问题。正在写入的日志应保留。",
              disposition: .rebuildable),
        .init(id: "xcode-build", relativePath: "Library/Developer/Xcode/DerivedData", name: "Xcode 编译中间产物", owner: "Xcode",
              purpose: "编译缓存、索引和临时构建输出，不是项目源代码。",
              impact: "关闭构建后再复核；下一次编译和代码索引会重建，耗时可能明显增加。",
              disposition: .rebuildable),
        .init(id: "xcode-archives", relativePath: "Library/Developer/Xcode/Archives", name: "Xcode 发布归档", owner: "Xcode",
              purpose: "曾经打包的 App 和调试符号，可能用于发版或分析线上崩溃。",
              impact: "不是普通缓存。删掉旧归档可能失去对应版本的符号和安装包；应在 Xcode Organizer 中确认。",
              disposition: .review),
        .init(id: "xcode-device", relativePath: "Library/Developer/Xcode/iOS DeviceSupport", name: "真机调试支持文件", owner: "Xcode",
              purpose: "连接不同 iOS 设备版本时使用的调试支持数据。",
              impact: "移除后再次连接设备可能重新准备或下载；需要离线调试的版本应保留。",
              disposition: .ownerManaged),
        .init(id: "simulators", relativePath: "Library/Developer/CoreSimulator", name: "模拟器设备与数据", owner: "Xcode Simulator",
              purpose: "模拟器 App、设备状态和测试数据；不只是临时缓存。",
              impact: "删除设备会失去其中的数据。请先在 Xcode 中查看设备和运行时，不要直接删除整个目录。系统级运行时不在此项内。",
              disposition: .ownerManaged),
        .init(id: "ios-backups", relativePath: "Library/Application Support/MobileSync/Backup", name: "iPhone / iPad 本机备份", owner: "Finder",
              purpose: "用于恢复手机或平板的数据副本。",
              impact: "删掉会失去该次本机恢复能力。先核对设备、备份日期和其他备份，再通过 Finder 管理备份。",
              disposition: .review, requiresProtectedAccess: true),
        .init(id: "android-sdk", relativePath: "Library/Android/sdk", name: "Android SDK", owner: "Android Studio",
              purpose: "编译工具、平台和模拟器系统镜像。",
              impact: "应使用 SDK Manager 移除不再需要的版本；直接删可能让项目无法构建。",
              disposition: .ownerManaged),
        .init(id: "android-avd", relativePath: ".android/avd", name: "Android 虚拟设备", owner: "Android Studio",
              purpose: "虚拟手机的磁盘和设备内数据。",
              impact: "移除设备会丢失其中的 App 和测试数据；请在 Device Manager 中确认。",
              disposition: .ownerManaged),
        .init(id: "npm", relativePath: ".npm/_cacache", name: "npm 下载包缓存", owner: "npm",
              purpose: "安装依赖时下载并用过的软件包副本，不是项目代码或已安装的 node_modules。",
              impact: "清理后现有项目通常仍可运行；以后安装依赖可能重新联网下载，离线安装可能失败。",
              disposition: .rebuildable),
        .init(id: "pnpm-mac", relativePath: "Library/pnpm/store", name: "pnpm 共享依赖仓库", owner: "pnpm",
              purpose: "多个项目可能共享的软件包内容；路径相同不代表每份都独占磁盘块。",
              impact: "优先使用 pnpm 自己的 store prune。不要直接删除活跃项目正在引用的文件；显示占用不等于能释放的空间。",
              disposition: .ownerManaged),
        .init(id: "pnpm-local", relativePath: ".local/share/pnpm/store", name: "pnpm 备用共享仓库", owner: "pnpm",
              purpose: "部分安装方式留下的共享软件包目录。",
              impact: "优先使用 pnpm 自己的清理命令；可能与项目硬链接共享，不能按显示大小承诺释放量。",
              disposition: .ownerManaged),
        .init(id: "pip", relativePath: ".cache/pip", name: "pip 下载缓存", owner: "pip",
              purpose: "Python 包下载和构建时保存的缓存副本。",
              impact: "不会直接卸载 Python 环境；以后安装包可能重新下载或构建。",
              disposition: .rebuildable),
        .init(id: "uv", relativePath: ".cache/uv", name: "uv 下载与构建缓存", owner: "uv",
              purpose: "Python 依赖的下载和构建缓存。",
              impact: "请优先使用 uv cache clean / prune；不要在安装依赖时直接删目录。下次安装可能需要联网。",
              disposition: .ownerManaged),
        .init(id: "cargo", relativePath: ".cargo/registry", name: "Rust 包仓库", owner: "Cargo",
              purpose: "Rust 依赖的索引、下载包及解压源文件。",
              impact: "不是你的项目代码；清理可能导致重新下载、离线构建失败，正在构建时不要处理。",
              disposition: .ownerManaged),
        .init(id: "gradle", relativePath: ".gradle/caches", name: "Gradle 依赖与构建缓存", owner: "Gradle",
              purpose: "Android / JVM 项目的共享构建缓存。",
              impact: "下次构建可能重新下载和编译；先停止构建任务，再由开发工具管理。",
              disposition: .ownerManaged),
        .init(id: "maven", relativePath: ".m2/repository", name: "Maven 本地依赖仓库", owner: "Maven",
              purpose: "下载的依赖，也可能包含你仅在本机发布的包。",
              impact: "本地发布但未上传的包可能无法重新下载；不要把整仓库当作可随意丢弃的缓存。",
              disposition: .review),
        .init(id: "ollama", relativePath: ".ollama/models", name: "Ollama 模型文件", owner: "Ollama",
              purpose: "运行本地模型需要的权重和清单，不是推理后的垃圾。",
              impact: "移除后对应模型无法运行，需重新下载。先到本地模型页核对运行状态，再用 Ollama 管理。",
              disposition: .ownerManaged),
        .init(id: "huggingface", relativePath: ".cache/huggingface/hub", name: "Hugging Face 模型仓库", owner: "Hugging Face / MLX",
              purpose: "模型或数据集的下载内容，多个快照可能共享同一份权重。",
              impact: "不能因为目录名是 cache 就直接删；删除会让 MLX 等工具重新下载，离线模型可能不可用。",
              disposition: .ownerManaged),
        .init(id: "lmstudio", relativePath: ".lmstudio/models", name: "LM Studio 模型文件", owner: "LM Studio",
              purpose: "LM Studio 默认位置中保存的本地模型。",
              impact: "先确认模型未在运行，再在 LM Studio 中管理。自定义模型目录不在本次默认路径清单内。",
              disposition: .ownerManaged),
        .init(id: "docker", relativePath: "Library/Containers/com.docker.docker/Data/vms", name: "Docker 虚拟磁盘", owner: "Docker Desktop",
              purpose: "Linux 虚拟机内的镜像、容器和数据卷；磁盘文件可能是稀疏文件。",
              impact: "直接删除可能丢失容器数据库和卷。应先在 Docker 内检查用量；本页只显示分配块，不执行 prune。",
              disposition: .ownerManaged, requiresProtectedAccess: true),
        .init(id: "orbstack", relativePath: "Library/Group Containers/HUAQ24HBR6.dev.orbstack", name: "OrbStack 运行数据", owner: "OrbStack",
              purpose: "容器与 Linux 虚拟机的共享运行数据。",
              impact: "可能含数据库和个人工作文件。请由 OrbStack 管理，不把整个目录当作缓存。",
              disposition: .ownerManaged, requiresProtectedAccess: true),
        .init(id: "colima", relativePath: ".colima", name: "Colima 虚拟机数据", owner: "Colima",
              purpose: "本机容器运行环境、虚拟磁盘及配置。",
              impact: "删除可能同时丢失容器卷和配置，应由 Colima 管理。",
              disposition: .ownerManaged),
        .init(id: "lima", relativePath: ".lima", name: "Lima 虚拟机数据", owner: "Lima",
              purpose: "Linux 虚拟机的磁盘和配置。",
              impact: "可能保存工作文件；先确认实例和备份，再由 Lima 管理。",
              disposition: .ownerManaged),
        .init(id: "claude-vm", relativePath: "Library/Application Support/Claude/claude-code-vm",
              alternateRelativePaths: ["Library/Application Support/Claude/vm_bundles"],
              name: "Claude 隔离运行环境", owner: "Claude",
              purpose: "用于隔离执行任务的虚拟机资源，不是聊天文字。",
              impact: "任务运行时必须保留。优先在 Agent 工作区查看活跃保护和恢复方式，移除后可能需要重新准备环境。",
              disposition: .ownerManaged, requiresProtectedAccess: true),
        .init(id: "mail-downloads", relativePath: "Library/Containers/com.apple.mail/Data/Library/Mail Downloads",
              name: "邮件附件本地副本", owner: "Apple 邮件",
              purpose: "在“邮件”里预览或打开过的历史邮件附件临时本地副本，原件通常仍保存在邮件服务器。",
              impact: "先退出“邮件”再复核；若使用的是纯本地 POP 邮箱且服务器已删原信，请先确认附件已另存。",
              disposition: .rebuildable, requiresProtectedAccess: true),
        .init(id: "messages-attachments", relativePath: "Library/Messages/Attachments",
              name: "信息聊天图片与视频附件", owner: "Apple 信息",
              purpose: "iMessage 与短信对话中收发并保存在本机的照片、视频和文档附件。",
              impact: "属于个人聊天资料，请勿直接整目录删除；建议在“系统设置 → 通用 → 储存空间 → 信息”中按大附件预览清理。",
              disposition: .review, requiresProtectedAccess: true),
        .init(id: "icloud-clouddocs", relativePath: "Library/Application Support/CloudDocs",
              name: "iCloud 云盘本机同步缓存", owner: "iCloud Drive",
              purpose: "iCloud 云盘已下载到本机的文件副本与同步状态索引，常被归入 macOS“系统数据”。",
              impact: "严禁直接删除此底层目录（否则可能触发云端同步误删）！请在 Finder 的 iCloud 云盘对大文件夹右键点“移除下载项”安全释放本机空间。",
              disposition: .ownerManaged, requiresProtectedAccess: true),
        .init(id: "safari-container-caches", relativePath: "Library/Containers/com.apple.Safari/Data/Library/Caches",
              name: "Safari 网页与流媒体缓存", owner: "Safari",
              purpose: "Safari 沙盒内缓存的网页资源、图片与音视频片段，不含书签和已存密码。",
              impact: "可在 Safari“开发 → 清空缓存”或退出 Safari 后清理；已保存密码与书签不受影响。",
              disposition: .rebuildable, requiresProtectedAccess: true),
        .init(id: "aerial-wallpapers", relativePath: "Library/Application Support/com.apple.idleassetsd/Customer",
              name: "macOS 动态壁纸与屏保视频缓存", owner: "macOS 壁纸服务",
              purpose: "macOS Sonoma / Sequoia 下载的 4K 航拍动态桌面壁纸与屏保视频包（常达数 GB 至数十 GB）。",
              impact: "系统级缓存目录；可在“系统设置 → 壁纸”切换静态壁纸，系统会在空间紧张时回收未使用的视频资产。",
              disposition: .ownerManaged, requiresProtectedAccess: false, isSystemRootRelative: true)
    ]

    public static func isValid(_ locations: [SystemDataLocation]) -> Bool {
        guard locations.count <= 64, Set(locations.map(\.id)).count == locations.count else { return false }
        let scopedPaths: [(systemScoped: Bool, path: String)] = locations.flatMap { loc in
            loc.allRelativePaths.map { (loc.isSystemRootRelative, $0.lowercased()) }
        }
        guard scopedPaths.count <= 128, scopedPaths.allSatisfy({ entry in
            let path = entry.path
            return !path.isEmpty && !path.hasPrefix("/")
                && !path.unicodeScalars.contains(where: CharacterSet.controlCharacters.contains)
                && path.split(separator: "/", omittingEmptySubsequences: false).allSatisfy {
                    !$0.isEmpty && $0 != "." && $0 != ".."
                }
        }) else { return false }
        for (index, lhs) in scopedPaths.enumerated() {
            for rhs in scopedPaths.dropFirst(index + 1) where lhs.systemScoped == rhs.systemScoped {
                if lhs.path == rhs.path || lhs.path.hasPrefix(rhs.path + "/") || rhs.path.hasPrefix(lhs.path + "/") {
                    return false
                }
            }
        }
        return true
    }
}

public enum SystemDataMeasurementStatus: String, Codable, Sendable {
    case measured, partial, notFound, protectedLocation, unreadable, symbolicLink, otherVolume

    public var label: String {
        switch self {
        case .measured: return "已测量"
        case .partial: return "仅测得部分"
        case .notFound: return "默认路径未找到"
        case .protectedLocation: return "待访问授权"
        case .unreadable: return "无法读取"
        case .symbolicLink: return "已跳过符号链接"
        case .otherVolume: return "已跳过其他卷"
        }
    }
}

public struct SystemDataItem: Codable, Equatable, Identifiable, Sendable {
    public let location: SystemDataLocation
    public let url: URL
    public let status: SystemDataMeasurementStatus
    public let allocatedBytes: Int64?
    public let traversal: FileTreeTraversalEvidence?
    public let latestModificationDate: Date?
    public var id: String { location.id }

    public init(location: SystemDataLocation, url: URL, status: SystemDataMeasurementStatus,
                allocatedBytes: Int64? = nil, traversal: FileTreeTraversalEvidence? = nil,
                latestModificationDate: Date? = nil) {
        self.location = location
        self.url = url
        self.status = status
        self.allocatedBytes = allocatedBytes.map { max(0, $0) }
        self.traversal = traversal
        self.latestModificationDate = latestModificationDate
    }

    /// Missing/partial measurements never masquerade as zero or a shrinkage.
    public func change(from previous: SystemDataItem?) -> Int64? {
        guard status == .measured, previous?.status == .measured,
              let previous, previous.location == location, previous.url == url,
              let current = allocatedBytes, let old = previous.allocatedBytes else { return nil }
        return current - old
    }
}

public struct SystemDataReconciliationSummary: Codable, Equatable, Sendable {
    public let measuredCatalogBytes: Int64
    public let additionalNonOverlappingBytes: Int64
    public let apfsPurgeableBytes: Int64
    public let volumeUsedBytes: Int64?
    public let volumeAvailableBytes: Int64?
    public let measuredLocationCount: Int
    public let protectedGapCount: Int
    public let incompleteLocationCount: Int
    public let localSnapshotCount: Int?

    public var totalExplainedHiddenBytes: Int64 {
        max(0, measuredCatalogBytes) + max(0, additionalNonOverlappingBytes) + max(0, apfsPurgeableBytes)
    }

    /// Fraction `[0, 1]` of total APFS used bytes accounted for by disjoint hidden-data probes + APFS purgeable delta.
    public var explainedShareOfVolumeUsed: Double? {
        guard let volumeUsedBytes, volumeUsedBytes > 0 else { return nil }
        return min(1.0, max(0.0, Double(totalExplainedHiddenBytes) / Double(volumeUsedBytes)))
    }

    public init(
        measuredCatalogBytes: Int64,
        additionalNonOverlappingBytes: Int64 = 0,
        apfsPurgeableBytes: Int64 = 0,
        volumeUsedBytes: Int64?,
        volumeAvailableBytes: Int64?,
        measuredLocationCount: Int,
        protectedGapCount: Int,
        incompleteLocationCount: Int,
        localSnapshotCount: Int? = nil
    ) {
        self.measuredCatalogBytes = max(0, measuredCatalogBytes)
        self.additionalNonOverlappingBytes = max(0, additionalNonOverlappingBytes)
        self.apfsPurgeableBytes = max(0, apfsPurgeableBytes)
        self.volumeUsedBytes = volumeUsedBytes.map { max(0, $0) }
        self.volumeAvailableBytes = volumeAvailableBytes.map { max(0, $0) }
        self.measuredLocationCount = max(0, measuredLocationCount)
        self.protectedGapCount = max(0, protectedGapCount)
        self.incompleteLocationCount = max(0, incompleteLocationCount)
        self.localSnapshotCount = localSnapshotCount.map { max(0, $0) }
    }
}

public struct SystemDataReport: Codable, Equatable, Sendable {
    public let capturedAt: Date
    public let items: [SystemDataItem]
    public let volume: DiskVolumeSnapshot?
    public var measuredBytes: Int64 { items.reduce(0) { $0 + ($1.allocatedBytes ?? 0) } }
    public var incompleteCount: Int {
        items.filter { $0.status != .measured && $0.status != .notFound }.count
    }
    public var protectedGapCount: Int {
        items.filter { $0.status == .protectedLocation }.count
    }
    public init(capturedAt: Date = Date(), items: [SystemDataItem], volume: DiskVolumeSnapshot?) {
        self.capturedAt = capturedAt
        self.items = items
        self.volume = volume
    }

    public func reconciliationSummary(
        additionalNonOverlappingBytes: Int64 = 0,
        localSnapshotCount: Int? = nil
    ) -> SystemDataReconciliationSummary {
        SystemDataReconciliationSummary(
            measuredCatalogBytes: measuredBytes,
            additionalNonOverlappingBytes: additionalNonOverlappingBytes,
            apfsPurgeableBytes: volume?.reclaimableCapacityBytes ?? 0,
            volumeUsedBytes: volume?.usedBytes,
            volumeAvailableBytes: volume?.availableBytes,
            measuredLocationCount: items.filter { $0.allocatedBytes != nil }.count,
            protectedGapCount: protectedGapCount,
            incompleteLocationCount: incompleteCount,
            localSnapshotCount: localSnapshotCount
        )
    }

    public func visibleItems(query: String, filter: SystemDataFilter, previous: SystemDataReport?) -> [SystemDataItem] {
        let search = query.trimmingCharacters(in: .whitespacesAndNewlines)
        let previousByID: [String: SystemDataItem] = previous.map { report in
            var map: [String: SystemDataItem] = [:]
            map.reserveCapacity(report.items.count)
            for item in report.items where map[item.id] == nil {
                map[item.id] = item
            }
            return map
        } ?? [:]
        return items.filter { item in
            let old = previousByID[item.id]
            let visible = item.status != .notFound && (item.allocatedBytes != 0 || item.status != .measured
                || item.change(from: old) != nil)
            guard visible, filter.includes(item) else { return false }
            guard !search.isEmpty else { return true }
            let text = [item.location.name, item.location.owner, item.location.relativePath, item.location.purpose].joined(separator: " ")
            return text.localizedStandardContains(search)
        }.sorted {
            if $0.allocatedBytes == $1.allocatedBytes { return $0.location.name < $1.location.name }
            return ($0.allocatedBytes ?? -1) > ($1.allocatedBytes ?? -1)
        }
    }
}

public enum SystemDataFilter: String, CaseIterable, Sendable {
    case all, rebuildable, managed, gaps
    public func includes(_ item: SystemDataItem) -> Bool {
        switch self {
        case .all: return true
        case .rebuildable: return item.location.disposition == .rebuildable
        case .managed: return item.location.disposition != .rebuildable
        case .gaps: return item.status != .measured && item.status != .notFound
        }
    }
}

public struct SystemDataScannerRequest: Codable, Equatable, Sendable {
    public let requestID: String
    public let homeDirectory: URL
    public let protectedAccessConfirmed: Bool
    public init(requestID: String = UUID().uuidString, homeDirectory: URL, protectedAccessConfirmed: Bool) {
        self.requestID = requestID
        self.homeDirectory = homeDirectory.standardizedFileURL
        self.protectedAccessConfirmed = protectedAccessConfirmed
    }
}

public struct SystemDataScannerResponse: Codable, Equatable, Sendable {
    public let requestID: String
    public let report: SystemDataReport
    public init(requestID: String, report: SystemDataReport) { self.requestID = requestID; self.report = report }
}

public enum SystemDataReportPersistence {
    public static func save(_ report: SystemDataReport, to url: URL) throws {
        let directory = url.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let redactedItems = report.items.map { item in
            let prefix = item.location.isSystemRootRelative ? "/SystemVolume/" : "/RedactedHome/"
            return SystemDataItem(
                location: item.location,
                url: URL(fileURLWithPath: prefix + item.location.relativePath),
                status: item.status,
                allocatedBytes: item.allocatedBytes,
                traversal: item.traversal,
                latestModificationDate: item.latestModificationDate
            )
        }
        let redactedVolume = report.volume.map { vol in
            DiskVolumeSnapshot(
                selectedRoot: URL(fileURLWithPath: "/"),
                volumeRoot: URL(fileURLWithPath: "/"),
                volumeName: vol.volumeName,
                totalBytes: vol.totalBytes,
                availableBytes: vol.availableBytes,
                availableForImportantUsageBytes: vol.availableForImportantUsageBytes,
                selectedRootIsVolumeRoot: vol.selectedRootIsVolumeRoot
            )
        }
        let payload = SystemDataReport(
            capturedAt: report.capturedAt,
            items: redactedItems,
            volume: redactedVolume
        )
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.sortedKeys]
        let data = try encoder.encode(payload)
        try data.write(to: url, options: [.atomic])
    }

    public static func load(
        from url: URL,
        homeDirectory: URL = FileManager.default.homeDirectoryForCurrentUser,
        systemRoot: URL = URL(fileURLWithPath: "/")
    ) throws -> SystemDataReport? {
        guard homeDirectory.isFileURL, systemRoot.isFileURL else {
            throw CocoaError(.fileReadInvalidFileName)
        }
        guard FileManager.default.fileExists(atPath: url.path) else { return nil }
        let data = try Data(contentsOf: url, options: [.mappedIfSafe])
        guard data.count <= 2 * 1_048_576 else {
            throw CocoaError(.fileReadTooLarge)
        }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let decoded = try decoder.decode(SystemDataReport.self, from: data)
        guard SystemDataCatalog.isValid(decoded.items.map(\.location)) else {
            throw CocoaError(.fileReadCorruptFile)
        }
        let safeHome = homeDirectory.standardizedFileURL
        let safeSystem = systemRoot.standardizedFileURL
        let hydratedItems = decoded.items.map { item in
            SystemDataItem(
                location: item.location,
                url: item.location.url(in: safeHome, systemRoot: safeSystem),
                status: item.status,
                allocatedBytes: item.allocatedBytes,
                traversal: item.traversal,
                latestModificationDate: item.latestModificationDate
            )
        }
        return SystemDataReport(
            capturedAt: decoded.capturedAt,
            items: hydratedItems,
            volume: decoded.volume
        )
    }
}

public struct SystemDataScanner: Sendable {
    public let maximumEntriesPerLocation: Int
    public init(maximumEntriesPerLocation: Int = 100_000) {
        self.maximumEntriesPerLocation = min(100_000, max(1, maximumEntriesPerLocation))
    }

    public func scan(
        homeDirectory: URL, protectedAccessConfirmed: Bool,
        systemRoot: URL = URL(fileURLWithPath: "/"),
        locations: [SystemDataLocation] = SystemDataCatalog.locations,
        progress: (@Sendable (Int, Int, String) -> Void)? = nil
    ) async throws -> SystemDataReport {
        try Task.checkCancellation()
        guard homeDirectory.isFileURL, systemRoot.isFileURL, SystemDataCatalog.isValid(locations) else {
            throw CocoaError(.fileReadInvalidFileName)
        }
        let limit = maximumEntriesPerLocation
        let worker = Task.detached(priority: .utility) {
            let home = homeDirectory.standardizedFileURL
            let sysRoot = systemRoot.standardizedFileURL
            var items: [SystemDataItem] = []
            for (index, location) in locations.enumerated() {
                try Task.checkCancellation()
                progress?(index, locations.count, location.name)
                let baseRoot = location.isSystemRootRelative ? sysRoot : home
                let url = location.url(in: home, systemRoot: sysRoot)
                // Gate before even stat'ing protected paths. Unknown access is
                // not permission to trigger a chain of per-container prompts.
                if location.requiresProtectedAccess && !protectedAccessConfirmed {
                    items.append(SystemDataItem(location: location, url: url, status: .protectedLocation))
                } else {
                    items.append(try Self.measureLocation(location, baseRoot: baseRoot, limit: limit))
                }
                progress?(index + 1, locations.count, location.name)
            }
            try Task.checkCancellation()
            return SystemDataReport(items: items, volume: DiskVolumeSnapshot.capture(for: home))
        }
        return try await withTaskCancellationHandler { try await worker.value } onCancel: { worker.cancel() }
    }

    private static func measureLocation(
        _ location: SystemDataLocation,
        baseRoot: URL,
        limit: Int
    ) throws -> SystemDataItem {
        let primaryURL = baseRoot.appendingPathComponent(location.relativePath).standardizedFileURL
        var measuredURL: URL?
        var totalAllocated: Int64 = 0
        var latestModified: Date?
        var visited = 0
        var regularFiles = 0
        var unreadable = 0
        var crossVolume = 0
        var symlinks = 0
        var externalSymlinks = 0
        var reachedLimit = false
        var rootReadable = true
        var nonMissingFailure: SystemDataMeasurementStatus?

        for relativePath in location.allRelativePaths {
            try Task.checkCancellation()
            let candidateURL = baseRoot.appendingPathComponent(relativePath).standardizedFileURL
            if let status = preflight(relativePath: relativePath, home: baseRoot) {
                if status != .notFound && nonMissingFailure == nil {
                    nonMissingFailure = status
                }
                continue
            }
            if measuredURL == nil { measuredURL = candidateURL }
            let metrics = FileTree.metrics(
                of: candidateURL,
                includeLatestModificationDate: true,
                maximumEntries: limit,
                stayOnFileSystem: true
            )
            try Task.checkCancellation()
            let evidence = metrics.traversal
            if !evidence.rootWasReadable {
                rootReadable = false
            } else {
                totalAllocated += metrics.allocatedBytes
            }
            if let mod = metrics.latestModificationDate {
                latestModified = latestModified.map { max($0, mod) } ?? mod
            }
            visited += evidence.visitedEntryCount
            regularFiles += evidence.regularFileCount
            unreadable += evidence.unreadableEntryCount
            crossVolume += evidence.crossVolumeEntryCount
            symlinks += evidence.symbolicLinkCount
            externalSymlinks += evidence.externalSymbolicLinkCount
            reachedLimit = reachedLimit || evidence.reachedEntryLimit
        }

        guard let activeURL = measuredURL else {
            return SystemDataItem(
                location: location,
                url: primaryURL,
                status: nonMissingFailure ?? .notFound
            )
        }
        if let nonMissingFailure, !rootReadable {
            return SystemDataItem(location: location, url: activeURL, status: nonMissingFailure)
        }
        let combined = FileTreeTraversalEvidence(
            rootWasReadable: rootReadable,
            visitedEntryCount: visited,
            regularFileCount: regularFiles,
            unreadableEntryCount: unreadable + (nonMissingFailure == nil ? 0 : 1),
            crossVolumeEntryCount: crossVolume,
            symbolicLinkCount: symlinks,
            externalSymbolicLinkCount: externalSymlinks,
            reachedEntryLimit: reachedLimit,
            entryLimit: limit
        )
        let complete = combined.isCompleteWithinFileSystem
            && combined.crossVolumeEntryCount == 0
            && combined.externalSymbolicLinkCount == 0
            && nonMissingFailure == nil
        return SystemDataItem(
            location: location,
            url: primaryURL,
            status: !combined.rootWasReadable ? .unreadable : (complete ? .measured : .partial),
            allocatedBytes: combined.rootWasReadable ? totalAllocated : nil,
            traversal: combined,
            latestModificationDate: latestModified
        )
    }

    /// Check intermediate components as well as the final path. FileTree's
    /// physical walk skips links below that path; this closes the static alias
    /// escape above it. These are read-only observations, never delete permits.
    private static func preflight(relativePath: String, home: URL) -> SystemDataMeasurementStatus? {
        var info = stat()
        guard home.path.withCString({ lstat($0, &info) }) == 0 else { return .unreadable }
        guard info.st_mode & S_IFMT == S_IFDIR else { return .symbolicLink }
        let device = info.st_dev
        var current = home
        for component in relativePath.split(separator: "/") {
            current.appendPathComponent(String(component))
            guard current.path.withCString({ lstat($0, &info) }) == 0 else {
                return errno == ENOENT || errno == ENOTDIR ? .notFound : .unreadable
            }
            if info.st_mode & S_IFMT == S_IFLNK { return .symbolicLink }
            if info.st_dev != device { return .otherVolume }
        }
        guard info.st_mode & S_IFMT == S_IFDIR else { return .unreadable }
        // lstat alone succeeds even when the directory cannot be enumerated.
        // Confirm readability without following a last-moment leaf symlink.
        let descriptor = current.path.withCString { open($0, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC) }
        guard descriptor >= 0 else { return .unreadable }
        close(descriptor)
        return nil
    }
}
