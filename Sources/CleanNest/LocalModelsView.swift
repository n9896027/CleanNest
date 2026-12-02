import SwiftUI
import CleanNestCore

struct LocalModelsView: View {
    @EnvironmentObject private var store: AppStore
    @FocusState private var storageSearchFocused: Bool
    @State private var externalStopRequest: ExternalLocalModelStopRequest?
    @State private var ollamaRemovalCandidate: LocalModelStorageEntry?
    @State private var partialBlobTrashCandidate: LocalModelOrphanBlob?
    @State private var storageSearchText = ""
    @State private var storageSourceFilter: LocalModelStorageSourceFilter = .all
    @State private var storageSortOrder: LocalModelStorageSortOrder = .exclusiveBytes
    @State private var storageVisibleLimit = 24

    private var phase: LocalModelRuntimePhase { store.localModelDiscoveryPhase }
    private var tint: Color { phase.tint }

    var body: some View {
        ScrollViewReader { scrollProxy in
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                PageHeader(
                    title: "本地模型",
                    subtitle: "查看正在运行的模型，管理服务启停。"
                ) {
                    HStack(spacing: 9) {
                        Toggle("菜单栏状态", isOn: Binding(
                            get: { store.localModelMenuBarEnabled },
                            set: { store.setLocalModelMenuBarEnabled($0) }
                        ))
                        .toggleStyle(.switch)
                        .controlSize(.small)
                        .accessibilityLabel(CNL10n.string("菜单栏状态"))

                        Button {
                            Task { await store.refreshLocalModelRuntimes() }
                        } label: {
                            if store.localModelDiscoveryIsRunning {
                                ProgressView().controlSize(.small)
                            } else {
                                Label("重新发现", systemImage: "arrow.clockwise")
                            }
                        }
                        .disabled(store.localModelDiscoveryIsRunning)
                    }
                }

                runtimeSignalDeck

                if phase == .runningUnverified {
                    InlineBanner(
                        title: "只确认到运行迹象",
                        detail: "进程或端口存在，但模型 API 尚未返回可用短 ID。CleanNest 不会把它误报为健康。",
                        kind: .warning,
                        actionTitle: "重新检查",
                        action: { Task { await store.refreshLocalModelRuntimes() } }
                    )
                } else if phase == .failed {
                    InlineBanner(
                        title: "运行时检查失败",
                        detail: store.localModelRuntimeDiagnostic,
                        kind: .error,
                        actionTitle: "重试",
                        action: { Task { await store.refreshLocalModelRuntimes() } }
                    )
                }

                externalStopResultBanner

                if store.localModelRuntimeSnapshot.instances.isEmpty {
                    stoppedConfiguration
                } else {
                    runtimeList
                }

                if !store.localModelRuntimeSnapshot.instances.isEmpty {
                    CNDetailSection(
                        title: "连接与运行关系",
                        summary: "进程、地址、客户端和守护来源",
                        symbol: "point.3.connected.trianglepath.dotted"
                    ) {
                        runtimeTopologyCard
                    }
                }

                localModelStorageSection
                    .id("local-model-storage-section")

                CNDetailSection(
                    title: "测试与记录",
                    summary: localModelDetailSummary,
                    symbol: "waveform.path.ecg.rectangle"
                ) {
                    runtimeTransitionCard
                    modelDiagnosticsCard
                }

                CNDetailSection(
                    title: "支持的平台与隐私范围",
                    summary: "只读发现；不扫描局域网或读取环境变量",
                    symbol: "checkmark.shield"
                ) {
                    platformCoverage
                    InlineBanner(
                        title: "发现过程保持只读",
                        detail: "只检查本机进程、监听端口、平台健康 API 与 launchd 配置元数据；不扫描局域网、不发送提示词、不保存内网地址，也不读取环境变量。",
                        kind: .info
                    )
                }
            }
            .frame(maxWidth: CNTheme.contentMaxWidth, alignment: .leading)
            .padding(CNTheme.pagePadding)
        }
        .background {
            Button("聚焦搜索") {
                withAnimation(.easeInOut(duration: 0.18)) {
                    scrollProxy.scrollTo("local-model-storage-section", anchor: .top)
                }
                DispatchQueue.main.async {
                    storageSearchFocused = true
                }
            }
            .keyboardShortcut("f", modifiers: .command)
            .frame(width: 0, height: 0)
            .opacity(0.001)
            .accessibilityHidden(true)
        }
        .onAppear {
            consumeRequestedSearchQueryIfNeeded(scrollProxy: scrollProxy)
        }
        .onChange(of: store.requestedLocalModelSearchQuery) { _, requested in
            if requested != nil {
                consumeRequestedSearchQueryIfNeeded(scrollProxy: scrollProxy)
            }
        }
        }
        .task {
            if store.localModelRuntimeSnapshot.capturedAt == .distantPast {
                await store.refreshLocalModelRuntimes()
            }
            if store.localModelStorageLedger.capturedAt == .distantPast {
                await store.refreshLocalModelStorageLedger()
            }
        }
        .sheet(item: $externalStopRequest) { request in
            ExternalLocalModelStopConfirmation(request: request)
                .environmentObject(store)
        }
        .sheet(item: $ollamaRemovalCandidate) { candidate in
            OllamaModelRemovalConfirmation(entry: candidate) {
                Task { await store.removeOllamaModelFromLedger(candidate) }
            }
        }
        .sheet(item: $store.pendingHuggingFaceRemovalPreview) { preview in
            if let entry = store.pendingHuggingFaceRemovalEntry {
                HuggingFaceModelRemovalConfirmation(
                    entry: entry,
                    preview: preview,
                    onCancel: {
                        store.dismissHuggingFaceModelRemovalPreview()
                    },
                    onConfirm: {
                        store.dismissHuggingFaceModelRemovalPreview()
                        Task { await store.executeHuggingFaceModelRemoval(entry, preview: preview) }
                    }
                )
            }
        }
        .alert(
            CNL10n.string("将 Ollama 中断块移到废纸篓？"),
            isPresented: Binding(
                get: { partialBlobTrashCandidate != nil },
                set: { if !$0 { partialBlobTrashCandidate = nil } }
            )
        ) {
            Button("取消", role: .cancel) {
                partialBlobTrashCandidate = nil
            }
            Button("移到废纸篓", role: .destructive) {
                if let blob = partialBlobTrashCandidate {
                    partialBlobTrashCandidate = nil
                    Task { await store.trashOllamaPartialBlob(blob) }
                }
            }
        } message: {
            if let blob = partialBlobTrashCandidate {
                Text(CNL10n.format(
                    "%@（%@）已静置超过 24 小时。移动前会通过 lsof 与文件身份复核确认无进程占用；清空废纸篓前可随时放回原位置。",
                    blob.fileName,
                    CleanNestFormatting.bytes(blob.allocatedBytes)
                ))
            }
        }
    }

    private var runtimeSignalDeck: some View {
        VStack(alignment: .leading, spacing: 0) {
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .center, spacing: 22) {
                    signalGlyph
                    signalSummary
                    Spacer(minLength: 20)
                    primaryAction
                }
                VStack(alignment: .leading, spacing: 18) {
                    HStack(alignment: .center, spacing: 18) {
                        signalGlyph
                        signalSummary
                    }
                    primaryAction
                }
            }
            .padding(24)

            Divider().opacity(0.65)

            CNDetailSection(
                title: "为什么这样判断",
                summary: evidenceSummary,
                symbol: "checkmark.seal",
                initiallyExpanded: false
            ) {
                evidenceRail
                    .padding(.top, 8)
            }
            .padding(.horizontal, 24)
            .padding(.vertical, 13)
        }
        .background {
            ZStack {
                RoundedRectangle(cornerRadius: 27, style: .continuous)
                    .fill(.thinMaterial)
                RoundedRectangle(cornerRadius: 27, style: .continuous)
                    .fill(
                        LinearGradient(
                            colors: [tint.opacity(0.22), tint.opacity(0.055), Color.clear],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
            }
        }
        .overlay(
            RoundedRectangle(cornerRadius: 27, style: .continuous)
                .stroke(tint.opacity(0.25), lineWidth: 0.8)
        )
        .shadow(color: tint.opacity(0.12), radius: 18, y: 8)
        .accessibilityElement(children: .contain)
    }

    private var signalGlyph: some View {
        ZStack {
            Circle()
                .stroke(tint.opacity(0.12), lineWidth: 1)
                .frame(width: 82, height: 82)
            Circle()
                .fill(.ultraThinMaterial)
                .frame(width: 64, height: 64)
            Circle()
                .fill(tint.opacity(0.16))
                .frame(width: 48, height: 48)
            Image(systemName: phase.symbol)
                .font(.system(size: 22, weight: .semibold))
                .foregroundStyle(tint)
            Circle()
                .fill(tint)
                .frame(width: 11, height: 11)
                .overlay(Circle().stroke(Color(nsColor: .windowBackgroundColor), lineWidth: 2))
                .offset(x: 27, y: -25)
        }
        .accessibilityLabel(phase.accessibilityLabel)
    }

    private var signalSummary: some View {
        VStack(alignment: .leading, spacing: 7) {
            if let runtime = store.primaryLocalModelRuntime {
                HStack(spacing: 8) {
                    Text(CNL10n.string(store.localModelRuntimeStatusTitle))
                        .font(.system(size: 17, weight: .semibold))
                        .tracking(-0.25)
                    StatusPill(
                        text: runtime.platform.shortName,
                        symbol: "server.rack",
                        style: runtime.phase == .runningHealthy ? .success : .warning
                    )
                }
                Text(runtime.primaryModelID ?? CNL10n.string("本机模型服务运行中"))
                    .font(.system(size: 24, weight: .semibold))
                    .tracking(-0.45)
                    .lineLimit(2)
                    .textSelection(.enabled)
                Text(CNL10n.string(store.localModelRuntimeDiagnostic))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                Text(CNL10n.string(store.localModelRuntimeStatusTitle))
                    .font(.system(size: 23, weight: .semibold))
                    .tracking(-0.4)
                Text(CNL10n.string("支持自动发现 oMLX、Ollama、LM Studio 与 MLX-LM；未运行服务时不会占用后台资源。"))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: 660, alignment: .leading)
    }

    private var evidenceSummary: String {
        let evidence = Set(store.primaryLocalModelRuntime?.evidence ?? [])
        let confirmed = [
            evidence.contains(.process),
            evidence.contains(.supervisor),
            evidence.contains(.listener),
            evidence.contains(.platformAPI)
        ].filter { $0 }.count
        return CNL10n.format("已确认 %@/4 项", String(describing: confirmed))
    }

    private var localModelDetailSummary: String {
        if store.localModelRuntimeTransitions.isEmpty {
            return CNL10n.string("可测速；本次没有启停记录")
        }
        return CNL10n.format("%@ 条本次运行记录", String(describing: store.localModelRuntimeTransitions.count))
    }

    @ViewBuilder
    private var primaryAction: some View {
        if let runtime = store.primaryLocalModelRuntime, runtime.canStopDirectly {
            VStack(alignment: .trailing, spacing: 7) {
                Button(role: .destructive) {
                    Task { await store.stopOwnedLocalModelRuntime() }
                } label: {
                    Label("停止模型服务", systemImage: "stop.fill")
                }
                .buttonStyle(.borderedProminent)
                .disabled(store.localAIServiceState.isBusy)
                Text("先发送正常终止；不会批量结束同名进程。")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
        } else if let runtime = store.primaryLocalModelRuntime,
                  runtime.supervisor?.canDisableAndStop == true {
            VStack(alignment: .trailing, spacing: 7) {
                Button(role: .destructive) {
                    externalStopRequest = ExternalLocalModelStopRequest(
                        runtime: runtime,
                        force: false,
                        disableSupervisor: true
                    )
                } label: {
                    Label("停用并关闭…", systemImage: "arrow.triangle.2.circlepath")
                }
                .buttonStyle(.borderedProminent)
                .disabled(store.stoppingExternalLocalModelRuntimeID != nil)
                Text("已发现自动拉起来源；停用后可在本页重新启用。")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.trailing)
                    .frame(maxWidth: 230, alignment: .trailing)
            }
        } else if let runtime = store.primaryLocalModelRuntime,
                  runtime.canRequestExternalStop {
            VStack(alignment: .trailing, spacing: 7) {
                Button(role: .destructive) {
                    externalStopRequest = ExternalLocalModelStopRequest(
                        runtime: runtime,
                        force: false
                    )
                } label: {
                    Label("关闭外部服务…", systemImage: "stop.circle")
                }
                .buttonStyle(.borderedProminent)
                .disabled(store.stoppingExternalLocalModelRuntimeID != nil)
                Text("先显示风险并复核精确 PID，再发送正常退出。")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.trailing)
                    .frame(maxWidth: 220, alignment: .trailing)
            }
        } else if let runtime = store.primaryLocalModelRuntime,
                  runtime.supervisor?.canEnable == true {
            VStack(alignment: .trailing, spacing: 7) {
                Button {
                    Task { await store.enableLocalModelSupervisor(runtime) }
                } label: {
                    Label("重新启用守护", systemImage: "play.circle")
                }
                .buttonStyle(.borderedProminent)
                .disabled(store.stoppingExternalLocalModelRuntimeID != nil)
                Text("重新允许 launchd 启动这个模型服务。")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
        } else if store.localModelRuntimeSnapshot.healthyInstances.isEmpty,
                  store.configuredLocalModelCanStart {
            VStack(alignment: .trailing, spacing: 7) {
                Button {
                    Task { await store.startConfiguredLocalModelRuntime() }
                } label: {
                    Label("启动已配置模型", systemImage: "play.fill")
                }
                .buttonStyle(.borderedProminent)
                .disabled(store.localAIServiceState.isBusy)
                Text("启动后由 CleanNest 持有并可安全停止。")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
        } else if store.localModelRuntimeSnapshot.healthyInstances.isEmpty {
            Button {
                store.openSettings(.localAI)
            } label: {
                Label("完善启动配置", systemImage: "slider.horizontal.3")
            }
            .buttonStyle(.borderedProminent)
        } else {
            VStack(alignment: .trailing, spacing: 7) {
                StatusPill(text: "身份不足 · 只读", symbol: "lock", style: .neutral)
                Text("缺少可防止 PID 复用的身份依据，暂不提供关闭。")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.trailing)
                    .frame(maxWidth: 220, alignment: .trailing)
            }
        }
    }

    @ViewBuilder
    private var externalStopResultBanner: some View {
        if let message = store.externalLocalModelStopMessage {
            let forceRuntime = store.externalLocalModelForceCandidateID.flatMap { id in
                store.localModelRuntimeSnapshot.instances.first { $0.id == id }
            }
            InlineBanner(
                title: store.externalLocalModelStopMessageIsWarning
                    ? "外部服务关闭需要处理"
                    : "外部服务状态已更新",
                detail: message,
                kind: store.externalLocalModelStopMessageIsWarning ? .warning : .success,
                actionTitle: forceRuntime == nil ? "关闭提示" : "进一步强制结束…",
                action: {
                    if let forceRuntime {
                        externalStopRequest = ExternalLocalModelStopRequest(
                            runtime: forceRuntime,
                            force: true
                        )
                    } else {
                        store.clearExternalLocalModelStopMessage()
                    }
                }
            )
        }
    }

    private var evidenceRail: some View {
        let evidence = Set(store.primaryLocalModelRuntime?.evidence ?? [])
        return ViewThatFits(in: .horizontal) {
            HStack(spacing: 0) {
                evidenceNode(
                    title: "进程",
                    value: store.primaryLocalModelRuntime?.process.map { "PID \($0.pid)" } ?? "未发现",
                    symbol: "gearshape.2",
                    confirmed: evidence.contains(.process)
                )
                railConnector(confirmed: evidence.contains(.process) && evidence.contains(.supervisor))
                evidenceNode(
                    title: "守护",
                    value: store.primaryLocalModelRuntime?.supervisor?.label ?? "未发现",
                    symbol: "arrow.triangle.2.circlepath",
                    confirmed: evidence.contains(.supervisor)
                )
                railConnector(confirmed: evidence.contains(.supervisor) && evidence.contains(.listener))
                evidenceNode(
                    title: "监听",
                    value: store.primaryLocalModelRuntime?.primaryAddress ?? "未确认",
                    symbol: "network",
                    confirmed: evidence.contains(.listener)
                )
                railConnector(confirmed: evidence.contains(.listener) && evidence.contains(.platformAPI))
                evidenceNode(
                    title: "模型 API",
                    value: store.primaryLocalModelRuntime?.primaryModelID == nil ? "未确认" : "短 ID 已确认",
                    symbol: "checkmark.seal",
                    confirmed: evidence.contains(.platformAPI)
                        && store.primaryLocalModelRuntime?.primaryModelID != nil
                )
            }
            .frame(minWidth: 780)

            LazyVGrid(
                columns: [GridItem(.adaptive(minimum: 220), spacing: 14)],
                alignment: .leading,
                spacing: 12
            ) {
                evidenceNode(
                    title: "进程",
                    value: store.primaryLocalModelRuntime?.process.map { "PID \($0.pid)" } ?? "未发现",
                    symbol: "gearshape.2",
                    confirmed: evidence.contains(.process),
                    allowsWrapping: true
                )
                evidenceNode(
                    title: "守护",
                    value: store.primaryLocalModelRuntime?.supervisor?.label ?? "未发现",
                    symbol: "arrow.triangle.2.circlepath",
                    confirmed: evidence.contains(.supervisor),
                    allowsWrapping: true
                )
                evidenceNode(
                    title: "监听",
                    value: store.primaryLocalModelRuntime?.primaryAddress ?? "未确认",
                    symbol: "network",
                    confirmed: evidence.contains(.listener),
                    allowsWrapping: true
                )
                evidenceNode(
                    title: "模型 API",
                    value: store.primaryLocalModelRuntime?.primaryModelID == nil ? "未确认" : "短 ID 已确认",
                    symbol: "checkmark.seal",
                    confirmed: evidence.contains(.platformAPI)
                        && store.primaryLocalModelRuntime?.primaryModelID != nil,
                    allowsWrapping: true
                )
            }
        }
        .accessibilityElement(children: .contain)
    }

    private func evidenceNode(
        title: String,
        value: String,
        symbol: String,
        confirmed: Bool,
        allowsWrapping: Bool = false
    ) -> some View {
        HStack(spacing: 10) {
            Image(systemName: confirmed ? "checkmark.circle.fill" : symbol)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(confirmed ? CNTheme.success : Color.secondary)
                .frame(width: 20)
            VStack(alignment: .leading, spacing: 2) {
                Text(CNL10n.string(title))
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.secondary)
                Text(CNL10n.string(value))
                    .font(.caption.weight(.medium))
                    .lineLimit(allowsWrapping ? 2 : 1)
                    .truncationMode(.middle)
                    .fixedSize(horizontal: false, vertical: allowsWrapping)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    private func railConnector(confirmed: Bool) -> some View {
        Capsule()
            .fill(confirmed ? CNTheme.success.opacity(0.48) : Color.secondary.opacity(0.16))
            .frame(width: 38, height: 2)
            .padding(.horizontal, 7)
            .accessibilityHidden(true)
    }

    private var runtimeList: some View {
        VStack(alignment: .leading, spacing: 14) {
            ContentSectionHeader(
                "运行实例",
                detail: "先处理一个服务；地址和控制边界在详情中。",
                symbol: "server.rack",
                tint: CNTheme.cyan
            )
            ForEach(store.localModelRuntimeSnapshot.instances) { runtime in
                runtimeRow(runtime)
            }
        }
    }

    private func runtimeRow(_ runtime: LocalModelRuntimeInstance) -> some View {
        VStack(alignment: .leading, spacing: 13) {
            HStack(alignment: .top, spacing: 13) {
                CNIconTile(symbol: "rectangle.stack.badge.play", tint: runtime.phase.tint, size: 40)
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 8) {
                        Text(runtime.platform.displayName)
                            .font(.system(size: 16, weight: .semibold))
                        StatusPill(
                            text: runtime.phase.shortLabel,
                            symbol: runtime.phase.symbol,
                            style: runtime.phase.pillStyle
                        )
                        if let supervisor = runtime.supervisor {
                            StatusPill(
                                text: supervisor.isDisabled ? "守护已停用" : "launchd 守护",
                                symbol: supervisor.isDisabled
                                    ? "pause.circle"
                                    : "arrow.triangle.2.circlepath",
                                style: supervisor.isDisabled ? .neutral : .warning
                            )
                        }
                        StatusPill(
                            text: runtime.controlLevel.title,
                            symbol: controlLevelSymbol(runtime.controlLevel),
                            style: controlLevelStyle(runtime.controlLevel)
                        )
                    }
                    Text(runtime.primaryModelID ?? CNL10n.string("模型短 ID 尚未确认"))
                        .font(.system(size: 17, weight: .semibold))
                        .tracking(-0.25)
                        .textSelection(.enabled)
                    Text(CNL10n.string(runtime.diagnostic))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer(minLength: 12)
                if runtime.canStopDirectly {
                    Button(role: .destructive) {
                        Task { await store.stopOwnedLocalModelRuntime() }
                    } label: {
                        Label("停止", systemImage: "stop.fill")
                    }
                    .disabled(store.localAIServiceState.isBusy)
                } else if runtime.supervisor?.canDisableAndStop == true {
                    Button(role: .destructive) {
                        externalStopRequest = ExternalLocalModelStopRequest(
                            runtime: runtime,
                            force: false,
                            disableSupervisor: true
                        )
                    } label: {
                        Label("停用守护…", systemImage: "arrow.triangle.2.circlepath")
                    }
                    .disabled(store.stoppingExternalLocalModelRuntimeID != nil)
                } else if runtime.supervisor?.canEnable == true {
                    Button {
                        Task { await store.enableLocalModelSupervisor(runtime) }
                    } label: {
                        Label("重新启用", systemImage: "play.circle")
                    }
                    .disabled(store.stoppingExternalLocalModelRuntimeID != nil)
                } else if runtime.canRequestExternalStop {
                    Button(role: .destructive) {
                        externalStopRequest = ExternalLocalModelStopRequest(
                            runtime: runtime,
                            force: false
                        )
                    } label: {
                        Label("关闭…", systemImage: "stop.circle")
                    }
                    .disabled(store.stoppingExternalLocalModelRuntimeID != nil)
                }
            }

            runtimeImmediateRisks(runtime)

            CNDetailSection(
                title: "服务详情",
                summary: runtimeDetailSummary(runtime),
                symbol: "info.circle",
                initiallyExpanded: false
            ) {
                runtimeTechnicalDetail(runtime)
            }
        }
        .cnCard(tint: runtime.phase.tint)
        .accessibilityElement(children: .contain)
    }

    @ViewBuilder
    private func runtimeTechnicalDetail(_ runtime: LocalModelRuntimeInstance) -> some View {
        LazyVGrid(
                columns: [GridItem(.adaptive(minimum: 210), spacing: 12)],
                alignment: .leading,
                spacing: 12
            ) {
                fact(
                    "进程",
                    value: runtime.process.map { "PID \($0.pid) · \($0.commandName)" }
                        ?? (runtime.phase == .stopped ? "未运行" : "API 可达，进程未关联"),
                    symbol: "gearshape.2"
                )
                fact(
                    "实际内存",
                    value: memoryDescription(runtime),
                    symbol: "memorychip"
                )
                fact(
                    "监听地址",
                    value: runtime.listeners.map(\.displayAddress).joined(separator: " · ").nilIfEmpty ?? "尚未确认",
                    symbol: "network"
                )
                fact(
                    "暴露级别",
                    value: runtime.exposure.displayName,
                    symbol: runtime.exposure == .localNetwork ? "exclamationmark.shield" : "lock.shield"
                )
                fact(
                    "启动时间",
                    value: runtime.process?.startedAt?.formatted(date: .abbreviated, time: .standard) ?? "未读取",
                    symbol: "clock"
                )
                fact(
                    "证据",
                    value: runtime.evidence.map(\.displayName).joined(separator: " + "),
                    symbol: "checkmark.seal"
                )
                fact(
                    "控制边界",
                    value: runtime.controlLevel.capability,
                    symbol: controlLevelSymbol(runtime.controlLevel)
                )
                fact(
                    "客户端实连",
                    value: runtime.clients.isEmpty
                        ? "当前未观察到"
                        : runtime.clients.map { "\($0.commandName) · PID \($0.processID)" }.joined(separator: " · "),
                    symbol: "point.3.connected.trianglepath.dotted"
                )
                if let supervisor = runtime.supervisor {
                    fact(
                        "自动拉起来源",
                        value: "\(supervisor.label) · \(CNL10n.string(supervisor.restartDescription))",
                        symbol: "arrow.triangle.2.circlepath"
                    )
                    fact(
                        "守护配置",
                        value: supervisor.displaySourcePath ?? "路径未确认",
                        symbol: "doc.badge.gearshape"
                    )
                }
            }

        if let supervisor = runtime.supervisor, supervisor.isDisabled {
            InlineBanner(
                title: "守护服务已停用",
                detail: CNL10n.format(
                    "%@ 当前被 launchd 禁用；配置文件仍保留，可从这里重新启用。",
                    supervisor.label
                ),
                kind: .info
            )
        }

        if runtime.modelIDs.count > 1 {
            VStack(alignment: .leading, spacing: 6) {
                    Text("服务列出的模型短 ID")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                    Text(runtime.modelIDs.joined(separator: "  ·  "))
                        .font(.caption.monospaced())
                        .foregroundStyle(.secondary)
                        .textSelection(.enabled)
                        .fixedSize(horizontal: false, vertical: true)
            }
        }

        ForEach(runtime.issues.filter { !$0.isWarning }) { issue in
            InlineBanner(
                    title: issue.title,
                    detail: issue.detail,
                    kind: issue.isWarning ? .warning : .info
            )
        }

        if runtime.platform == .omlx {
            Text("DFlash2：当前 oMLX 健康接口没有返回可验证的启用状态，因此这里只展示模型短 ID，不猜测加速配置。")
                .font(.caption2)
                .foregroundStyle(.tertiary)
        }
    }

    @ViewBuilder
    private func runtimeImmediateRisks(_ runtime: LocalModelRuntimeInstance) -> some View {
        if runtime.exposure == .localNetwork {
            InlineBanner(
                title: "这个模型服务可能被局域网访问",
                detail: "它没有只监听本机回环地址。CleanNest 不会自动改防火墙；详情可查看确认到的地址。",
                kind: .warning
            )
        }

        if let supervisor = runtime.supervisor, !supervisor.isDisabled {
            InlineBanner(
                title: "停止后可能会自动重启",
                detail: CNL10n.format(
                    "%@ 正由 launchd 管理。仅结束进程可能立刻重新出现；要停用会先要求确认守护来源。",
                    supervisor.label
                ),
                kind: .warning
            )
        }

        ForEach(runtime.issues.filter(\.isWarning)) { issue in
            InlineBanner(title: issue.title, detail: issue.detail, kind: .warning)
        }
    }

    private func runtimeDetailSummary(_ runtime: LocalModelRuntimeInstance) -> String {
        var parts = [CNL10n.string(runtime.exposure.displayName), CNL10n.string(runtime.controlLevel.title)]
        if runtime.supervisor != nil { parts.append(CNL10n.string("含守护信息")) }
        if !runtime.issues.isEmpty { parts.append(CNL10n.format("%@ 项提示", String(describing: runtime.issues.count))) }
        return parts.joined(separator: " · ")
    }

    private var runtimeTopologyCard: some View {
        SurfaceCard(
            title: "运行拓扑",
            symbol: "point.3.connected.trianglepath.dotted",
            prominence: .prominent,
            tint: CNTheme.cyan
        ) {
            VStack(alignment: .leading, spacing: 14) {
                Text("每条链都来自当前进程、TCP、平台 API 与 launchd 证据；没有连接就显示“未观察到”，不会猜测谁在使用模型。")
                    .font(.caption)
                    .foregroundStyle(.secondary)

                ForEach(store.localModelRuntimeSnapshot.topology) { platform in
                    VStack(alignment: .leading, spacing: 9) {
                        Label(platform.platform.displayName, systemImage: "square.stack.3d.up.fill")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(CNTheme.cyan)

                        ForEach(platform.services) { service in
                            ViewThatFits(in: .horizontal) {
                                HStack(spacing: 7) {
                                    topologyNode(
                                        "服务",
                                        service.address ?? (service.phase == .stopped ? "未运行" : "地址未确认"),
                                        symbol: "server.rack"
                                    )
                                    topologyArrow
                                    topologyNode(
                                        "模型",
                                        service.modelIDs.first ?? "短 ID 未确认",
                                        symbol: "brain.head.profile"
                                    )
                                    topologyArrow
                                    topologyNode(
                                        "客户端",
                                        service.clients.isEmpty ? "未观察到" : CNL10n.format("%@ 个实连", String(describing: service.clients.count)),
                                        symbol: "link"
                                    )
                                    topologyArrow
                                    topologyNode(
                                        "守护",
                                        service.supervisorLabel ?? "未发现",
                                        symbol: "arrow.triangle.2.circlepath"
                                    )
                                }
                                .frame(minWidth: 720)

                                VStack(alignment: .leading, spacing: 7) {
                                    topologyCompactRow("服务", service.address ?? "地址未确认", "server.rack")
                                    topologyCompactRow("模型", service.modelIDs.first ?? "短 ID 未确认", "brain.head.profile")
                                    topologyCompactRow(
                                        "客户端",
                                        service.clients.isEmpty ? "未观察到" : CNL10n.format("%@ 个实连", String(describing: service.clients.count)),
                                        "link"
                                    )
                                    topologyCompactRow("守护", service.supervisorLabel ?? "未发现", "arrow.triangle.2.circlepath")
                                }
                            }
                            .padding(11)
                            .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                            .overlay {
                                RoundedRectangle(cornerRadius: 14, style: .continuous)
                                    .stroke(Color.white.opacity(0.07), lineWidth: 0.7)
                            }
                        }
                    }
                }
            }
        }
    }

    private func topologyNode(_ title: String, _ value: String, symbol: String) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Label(CNL10n.string(title), systemImage: symbol)
                .font(.caption2.weight(.semibold))
                .foregroundStyle(.secondary)
            Text(CNL10n.string(value))
                .font(.caption.weight(.medium))
                .lineLimit(1)
                .truncationMode(.middle)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    private var topologyArrow: some View {
        Image(systemName: "chevron.right")
            .font(.caption2.weight(.semibold))
            .foregroundStyle(.tertiary)
            .accessibilityHidden(true)
    }

    private func topologyCompactRow(_ title: String, _ value: String, _ symbol: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Label(CNL10n.string(title), systemImage: symbol)
                .font(.caption2.weight(.semibold))
                .foregroundStyle(.secondary)
                .frame(width: 76, alignment: .leading)
            Text(CNL10n.string(value))
                .font(.caption.weight(.medium))
                .textSelection(.enabled)
        }
    }

    private var runtimeTransitionCard: some View {
        SurfaceCard(title: "运行诊断", symbol: "waveform.path.ecg.rectangle", tint: CNTheme.violet) {
            VStack(alignment: .leading, spacing: 10) {
                if store.localModelRuntimeTransitions.isEmpty {
                    Label("本次运行还没有服务启停、PID 替换、模型切换或唤醒复核事件。", systemImage: "checkmark.circle")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(Array(store.localModelRuntimeTransitions.prefix(8))) { transition in
                        HStack(alignment: .top, spacing: 10) {
                            Image(systemName: transitionSymbol(transition.kind))
                                .foregroundStyle(transition.kind == .startFailed ? CNTheme.warning : CNTheme.violet)
                                .frame(width: 18)
                            VStack(alignment: .leading, spacing: 2) {
                                HStack(spacing: 7) {
                                    Text(transition.title)
                                        .font(.caption.weight(.semibold))
                                    Text(CleanNestFormatting.relativePastTime(from: transition.date))
                                        .font(.caption2)
                                        .foregroundStyle(.tertiary)
                                }
                                Text(transition.detail)
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                    }
                }
                if let checkedAt = store.localModelLastWakeCheckAt {
                    Label(CNL10n.format("最近一次唤醒复核：%@", checkedAt.formatted(date: .abbreviated, time: .standard)), systemImage: "sun.max.fill")
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                }
            }
        }
    }

    private func controlLevelSymbol(_ level: LocalModelControlLevel) -> String {
        switch level {
        case .cleanNestOwned: return "checkmark.shield.fill"
        case .currentUserProcess: return "person.crop.circle"
        case .currentUserLaunchAgent: return "arrow.triangle.2.circlepath"
        case .protectedReadOnly: return "lock.shield"
        }
    }

    private func controlLevelStyle(_ level: LocalModelControlLevel) -> StatusPill.Style {
        switch level {
        case .cleanNestOwned: return .success
        case .currentUserProcess: return .warning
        case .currentUserLaunchAgent: return .warning
        case .protectedReadOnly: return .neutral
        }
    }

    private func transitionSymbol(_ kind: LocalModelRuntimeTransitionKind) -> String {
        switch kind {
        case .appeared: return "play.circle.fill"
        case .disappeared: return "stop.circle"
        case .processReplaced: return "arrow.triangle.2.circlepath"
        case .modelChanged: return "arrow.left.arrow.right.circle"
        case .wakeRecheck: return "sun.max.fill"
        case .startFailed: return "exclamationmark.triangle.fill"
        }
    }

    private var stoppedConfiguration: some View {
        let readiness = store.localModelStartReadiness
        return SurfaceCard(
            title: "启动配置",
            symbol: "play.square.stack",
            prominence: .prominent,
            tint: CNTheme.violet
        ) {
            VStack(alignment: .leading, spacing: 15) {
                Text("当前没有确认到健康模型服务。你可以启动已经在设置中选定的模型；CleanNest 只会保存结构化路径和端口，不执行拼接的终端命令。")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)

                LazyVGrid(
                    columns: [GridItem(.adaptive(minimum: 230), spacing: 12)],
                    alignment: .leading,
                    spacing: 12
                ) {
                    fact("模型", value: store.localAIModelDisplayName, symbol: "brain.head.profile")
                    fact("服务地址", value: store.localAIEndpoint, symbol: "network")
                    fact(
                        "服务程序",
                        value: URL(fileURLWithPath: store.localAIExecutablePath).lastPathComponent.nilIfEmpty ?? "未选择",
                        symbol: "terminal"
                    )
                }

                InlineBanner(
                    title: readiness.canStart ? "启动前检查通过" : "启动前仍有条件未满足",
                    detail: readiness.detail,
                    kind: readiness.canStart ? .info : .warning
                )

                HStack(spacing: 9) {
                    Button {
                        Task { await store.startConfiguredLocalModelRuntime() }
                    } label: {
                        Label("启动已配置模型", systemImage: "play.fill")
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(!store.configuredLocalModelCanStart)

                    Button("更换模型或平台") { store.openSettings(.localAI) }
                    Spacer()
                }
            }
        }
    }

    private var modelDiagnosticsCard: some View {
        SurfaceCard(
            title: "最小推理测速",
            symbol: "gauge.with.dots.needle.67percent",
            tint: CNTheme.violet
        ) {
            VStack(alignment: .leading, spacing: 14) {
                HStack(alignment: .center, spacing: 12) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("只对当前配置的模型短 ID 发出一个“OK”最小请求。")
                            .font(.subheadline.weight(.medium))
                        Text("不发送扫描结果、文件名或文件内容；结果只代表当前机器负载。")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 10)
                    if store.localAIBenchmarkPhase.isRunning {
                        ProgressView().controlSize(.small)
                    }
                    Button(store.localAIBenchmarkResult == nil ? "运行最小测速" : "重新测速") {
                        Task { await store.runLocalAIBenchmark() }
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(!store.localAIIsReady || store.localAIBenchmarkPhase.isRunning)
                    .accessibilityHint("发送一个仅包含 OK 的本机推理请求")
                }

                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 10) {
                        benchmarkFact(
                            "健康检查",
                            value: store.localAIProbeLatencyMilliseconds.map { "\(Int($0.rounded())) ms" } ?? "—",
                            detail: store.localAIIsReady ? "回环服务可达" : "等待连接"
                        )
                        benchmarkFact(
                            "首字延迟",
                            value: store.localAIBenchmarkResult.map { "\(Int($0.firstTokenMilliseconds.rounded())) ms" } ?? "—",
                            detail: "真实流式首个输出"
                        )
                        benchmarkFact(
                            "完整响应",
                            value: benchmarkTotalValue,
                            detail: benchmarkThroughputDetail
                        )
                    }
                    VStack(spacing: 10) {
                        benchmarkFact(
                            "健康检查",
                            value: store.localAIProbeLatencyMilliseconds.map { "\(Int($0.rounded())) ms" } ?? "—",
                            detail: store.localAIIsReady ? "回环服务可达" : "等待连接"
                        )
                        benchmarkFact(
                            "首字延迟",
                            value: store.localAIBenchmarkResult.map { "\(Int($0.firstTokenMilliseconds.rounded())) ms" } ?? "—",
                            detail: "真实流式首个输出"
                        )
                        benchmarkFact(
                            "完整响应",
                            value: benchmarkTotalValue,
                            detail: benchmarkThroughputDetail
                        )
                    }
                }

                if let model = configuredLocalAIModel {
                    Label(modelMemoryGuidance(model), systemImage: "memorychip")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }

                switch store.localAIBenchmarkPhase {
                case .failed(let detail):
                    InlineBanner(
                        title: "最小推理测速未完成",
                        detail: detail,
                        kind: .warning
                    )
                case .completed:
                    if let result = store.localAIBenchmarkResult {
                        Text(CNL10n.format("本次实测对象：%@。这不是长文本吞吐或峰值内存承诺。", result.modelID))
                            .font(.caption2)
                            .foregroundStyle(.tertiary)
                            .textSelection(.enabled)
                    }
                case .idle, .running:
                    if !store.localAIIsReady {
                        HStack(spacing: 10) {
                            Label("先确认设置中的回环服务与模型短 ID，才能运行测速。", systemImage: "info.circle")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            Spacer(minLength: 8)
                            Button("检测连接") {
                                Task { await store.probeLocalAI() }
                            }
                            .disabled(!store.localAIEnabled || store.localAIServiceState.isBusy)
                        }
                    }
                }
            }
        }
    }

    private var platformCoverage: some View {
        SurfaceCard(title: "平台覆盖", symbol: "square.stack.3d.up", tint: CNTheme.violet) {
            VStack(alignment: .leading, spacing: 12) {
                Text("多类本地运行时共享同一套证据门；除进程与 API 外，还会识别 launchd 守护、自动重启和登录启动状态。")
                    .font(.caption)
                    .foregroundStyle(.secondary)

                LazyVGrid(
                    columns: [GridItem(.adaptive(minimum: 185), spacing: 10)],
                    alignment: .leading,
                    spacing: 10
                ) {
                    ForEach(LocalModelPlatform.allCases.filter { $0 != .openAICompatible }) { platform in
                        let detected = store.localModelRuntimeSnapshot.instances.contains {
                            $0.platform == platform
                        }
                        HStack(spacing: 9) {
                            Circle()
                                .fill(detected ? CNTheme.success : Color.secondary.opacity(0.25))
                                .frame(width: 8, height: 8)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(platform.displayName)
                                    .font(.caption.weight(.semibold))
                                Text(detected
                                    ? "已发现"
                                    : (platform == .omlx || platform == .mlxLM ? "可发现 · 可控启动" : "可发现 · 确认后可关闭"))
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                        }
                        .padding(11)
                        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 12))
                    }
                }
            }
        }
    }

    private func benchmarkFact(_ title: String, value: String, detail: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(CNL10n.string(title))
                .font(.caption)
                .foregroundStyle(.secondary)
            Text(CNL10n.string(value))
                .font(.system(size: 17, weight: .semibold))
                .tracking(-0.25)
                .monospacedMetric()
            Text(CNL10n.string(detail))
                .font(.caption2)
                .foregroundStyle(.tertiary)
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(11)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 13, style: .continuous))
        .accessibilityElement(children: .combine)
    }

    private var benchmarkTotalValue: String {
        store.localAIBenchmarkResult.map { "\(Int($0.totalMilliseconds.rounded())) ms" } ?? "—"
    }

    private var benchmarkThroughputDetail: String {
        guard let result = store.localAIBenchmarkResult else { return "等待用户主动测速" }
        if let rate = result.tokensPerSecond {
            return String(format: "%.1f token/s · %d token", rate, result.outputTokens ?? 0)
        }
        return CNL10n.format("%@ 个输出字符", String(describing: result.outputCharacters))
    }

    private var configuredLocalAIModel: LocalModelDescriptor? {
        store.localAIModelDescriptor(path: store.localAIModelPath)
    }

    private func modelMemoryGuidance(_ model: LocalModelDescriptor) -> String {
        let physical = store.systemSnapshot?.memoryTotalBytes
            ?? Int64(clamping: ProcessInfo.processInfo.physicalMemory)
        guard model.weightBytes > 0, physical > 0 else {
            return "未取得完整权重或物理内存数据；是否可运行仍以实际载入结果为准。"
        }
        let ratio = Double(model.weightBytes) / Double(physical)
        let verdict: String
        if ratio <= 0.55 {
            verdict = "权重仍为系统、KV 缓存和其他 App 留有较明显空间"
        } else if ratio <= 0.75 {
            verdict = "可用余量有限，长上下文或同时运行多个重型 App 时应观察内存压力"
        } else {
            verdict = "权重已接近本机物理内存，实际载入和长上下文可能出现明显压力"
        }
        return CNL10n.format("模型权重约 %@，本机物理内存 %@：%@。这不是峰值内存承诺。", String(describing: CleanNestFormatting.bytes(model.weightBytes)), String(describing: CleanNestFormatting.bytes(physical)), String(describing: verdict))
    }

    private func fact(_ title: String, value: String, symbol: String) -> some View {
        HStack(alignment: .top, spacing: 9) {
            Image(systemName: symbol)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(CNTheme.cyan)
                .frame(width: 19, height: 19)
            VStack(alignment: .leading, spacing: 2) {
                Text(CNL10n.string(title))
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.secondary)
                Text(CNL10n.string(value))
                    .font(.caption)
                    .lineLimit(2)
                    .truncationMode(.middle)
                    .textSelection(.enabled)
            }
        }
        .accessibilityElement(children: .combine)
    }

    private func memoryDescription(_ runtime: LocalModelRuntimeInstance) -> String {
        var parts: [String] = []
        if let resident = runtime.process?.residentMemoryBytes {
            parts.append(CNL10n.format("进程 RSS %@", String(describing: CleanNestFormatting.bytes(resident))))
        }
        if let engine = runtime.engineMemoryBytes {
            parts.append(CNL10n.format("引擎报告 %@", String(describing: CleanNestFormatting.bytes(engine))))
        }
        return parts.nilIfEmpty ?? "平台未提供"
    }

    private var localModelStorageSection: some View {
        let ledger = store.localModelStorageLedger
        return SurfaceCard(
            title: "本地模型磁盘账本",
            symbol: "internaldrive",
            prominence: .prominent,
            tint: CNTheme.mint
        ) {
            VStack(alignment: .leading, spacing: 14) {
                HStack(alignment: .top, spacing: 12) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("跨 Ollama、Hugging Face、LM Studio 与 MLX 目录核对物理权重与共享分层。")
                            .font(.subheadline.weight(.medium))
                        Text("按磁盘 inode 去重统计，区分单模型独占空间与跨模型共享层；绝不直接裸删 blobs 底层块文件。")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button {
                        Task { await store.refreshLocalModelStorageLedger() }
                    } label: {
                        if store.localModelStorageLedgerIsRefreshing {
                            ProgressView().controlSize(.small)
                        } else {
                            Label("刷新账本", systemImage: "arrow.clockwise")
                        }
                    }
                    .controlSize(.small)
                    .disabled(store.localModelStorageLedgerIsRefreshing)
                }

                if let message = store.localModelStorageMessage {
                    InlineBanner(
                        title: store.localModelStorageMessageIsWarning ? "模型磁盘操作未完成" : "模型磁盘账本已更新",
                        detail: message,
                        kind: store.localModelStorageMessageIsWarning ? .warning : .success,
                        actionTitle: "关闭提示",
                        action: { store.clearLocalModelStorageMessage() }
                    )
                }

                if !ledger.ollamaGraphIsComplete || !ledger.issues.isEmpty {
                    InlineBanner(
                        title: "部分目录或清单未完整解析",
                        detail: ledger.issues.first?.message ?? CNL10n.string("已启用失败关闭保护：未完整解析时不会标记孤儿块或开放移除。"),
                        kind: .warning
                    )
                }

                if store.localModelStorageLedgerIsRefreshing && ledger.entries.isEmpty {
                    HStack(spacing: 10) {
                        ProgressView().controlSize(.small)
                        Text("正在核对本机 Ollama、Hugging Face、LM Studio 与 MLX 权重…")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    .padding(.vertical, 8)
                } else if ledger.entries.isEmpty && ledger.orphanBlobs.isEmpty {
                    Label("默认模型目录尚未发现本地权重文件。", systemImage: "tray")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .padding(.vertical, 4)
                } else {
                    HStack(spacing: 14) {
                        benchmarkFact(
                            "去重物理占用",
                            value: CleanNestFormatting.bytes(ledger.totalPhysicalBytes),
                            detail: CNL10n.format("%d 个模型条目", ledger.entries.count)
                        )
                        benchmarkFact(
                            "闲置独占体积",
                            value: CleanNestFormatting.bytes(ledger.unlockedExclusiveBytes),
                            detail: CNL10n.format("%d 项运行或引用锁定", ledger.lockedEntryCount)
                        )
                        benchmarkFact(
                            "未引用 Ollama 块",
                            value: CleanNestFormatting.bytes(ledger.orphanBlobBytes),
                            detail: ledger.ollamaGraphIsComplete
                                ? CNL10n.format("%d 个孤儿或中断块", ledger.orphanBlobs.count)
                                : CNL10n.string("引用图未完整·不统计")
                        )
                    }

                    if !ledger.entries.isEmpty {
                        let query = LocalModelStorageQuery(
                            searchText: storageSearchText,
                            sourceFilter: storageSourceFilter,
                            sortOrder: storageSortOrder
                        )
                        let filteredEntries = query.apply(to: ledger.entries)
                        let visibleEntries = Array(filteredEntries.prefix(storageVisibleLimit))

                        localModelStorageToolbar(allEntries: ledger.entries, filteredCount: filteredEntries.count)

                        if filteredEntries.isEmpty {
                            VStack(spacing: 8) {
                                Image(systemName: "line.3.horizontal.decrease.circle")
                                    .font(.title3)
                                    .foregroundStyle(.secondary)
                                Text("当前筛选条件下没有匹配的本地模型")
                                    .font(.subheadline.weight(.medium))
                                Text("调整搜索关键词或切换来源筛选即可查看全部模型。")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                Button("重置筛选") {
                                    storageSearchText = ""
                                    storageSourceFilter = .all
                                    storageVisibleLimit = 24
                                }
                                .controlSize(.small)
                            }
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 18)
                        } else {
                            VStack(spacing: 0) {
                                ForEach(Array(visibleEntries.enumerated()), id: \.element.id) { index, entry in
                                    modelLedgerRow(entry)
                                    if index < visibleEntries.count - 1 {
                                        Divider().padding(.leading, 42)
                                    }
                                }
                            }

                            if filteredEntries.count > 24 {
                                HStack(spacing: 10) {
                                    Text(CNL10n.format("已显示 %d / %d 个模型", visibleEntries.count, filteredEntries.count))
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                    Spacer()
                                    if visibleEntries.count < filteredEntries.count {
                                        Button(CNL10n.format("再显示 %d 项", min(24, filteredEntries.count - visibleEntries.count))) {
                                            storageVisibleLimit += 24
                                        }
                                        .controlSize(.small)
                                        Button(CNL10n.format("显示全部（%d）", filteredEntries.count)) {
                                            storageVisibleLimit = filteredEntries.count
                                        }
                                        .controlSize(.small)
                                    }
                                    if storageVisibleLimit > 24 {
                                        Button("收起至前 24 项") {
                                            storageVisibleLimit = 24
                                        }
                                        .buttonStyle(.borderless)
                                        .controlSize(.small)
                                    }
                                }
                                .padding(.top, 4)
                            }
                        }
                    } else if !ledger.orphanBlobs.isEmpty {
                        Label("默认模型目录暂无完整注册的模型条目，仅检测到下方未引用或中断下载块。", systemImage: "tray")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .padding(.vertical, 2)
                    }

                    if ledger.ollamaGraphIsComplete && !ledger.orphanBlobs.isEmpty {
                        ollamaOrphanBlobsSection(blobs: ledger.orphanBlobs, graphComplete: ledger.ollamaGraphIsComplete)
                    }
                }
            }
        }
        .onChange(of: storageSearchText) { _, _ in storageVisibleLimit = 24 }
        .onChange(of: storageSourceFilter) { _, _ in storageVisibleLimit = 24 }
        .onChange(of: storageSortOrder) { _, _ in storageVisibleLimit = 24 }
    }

    private func consumeRequestedSearchQueryIfNeeded(scrollProxy: ScrollViewProxy) {
        guard let requested = store.requestedLocalModelSearchQuery, !requested.isEmpty else { return }
        storageSearchText = requested
        storageSourceFilter = .all
        storageVisibleLimit = 24
        withAnimation(.easeInOut(duration: 0.18)) {
            scrollProxy.scrollTo("local-model-storage-section", anchor: .top)
        }
        DispatchQueue.main.async {
            if store.requestedLocalModelSearchQuery == requested {
                store.requestedLocalModelSearchQuery = nil
            }
        }
    }

    private func localModelStorageToolbar(
        allEntries: [LocalModelStorageEntry],
        filteredCount: Int
    ) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 10) {
                    storageSearchField
                    storageSortPicker
                }
                VStack(alignment: .leading, spacing: 8) {
                    storageSearchField
                    storageSortPicker
                }
            }

            HStack(spacing: 8) {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        ForEach(LocalModelStorageSourceFilter.allCases) { filter in
                            let count: Int = {
                                guard let src = filter.source else { return allEntries.count }
                                return allEntries.reduce(0) { $0 + ($1.source == src ? 1 : 0) }
                            }()
                            let isSelected = storageSourceFilter == filter
                            Button {
                                storageSourceFilter = filter
                            } label: {
                                Text(count > 0
                                    ? CNL10n.format("%@（%d）", CNL10n.string(filter.displayName), count)
                                    : CNL10n.string(filter.displayName))
                                    .font(.caption.weight(isSelected ? .semibold : .regular))
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 5)
                                    .background(
                                        isSelected ? CNTheme.accent.opacity(0.16) : CNTheme.surfaceSubtle.opacity(0.65),
                                        in: Capsule()
                                    )
                                    .foregroundStyle(isSelected ? CNTheme.accent : .secondary)
                            }
                            .buttonStyle(.plain)
                            .accessibilityAddTraits(isSelected ? .isSelected : [])
                        }
                    }
                }
                Spacer(minLength: 6)
                Text(CNL10n.format("匹配 %d 项", filteredCount))
                    .font(.caption2.monospacedDigit())
                    .foregroundStyle(.tertiary)
            }
        }
        .padding(10)
        .background(CNTheme.surfaceSubtle.opacity(0.45), in: RoundedRectangle(cornerRadius: 11, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 11, style: .continuous)
                .stroke(CNTheme.divider.opacity(0.6), lineWidth: 0.7)
        )
    }

    private var storageSearchField: some View {
        HStack(spacing: 7) {
            Image(systemName: "magnifyingglass")
                .font(.caption)
                .foregroundStyle(.secondary)
            TextField("搜索模型名、量化或路径", text: $storageSearchText)
                .textFieldStyle(.plain)
                .font(.subheadline)
                .focused($storageSearchFocused)
            if !storageSearchText.isEmpty {
                Button {
                    storageSearchText = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(CNL10n.string("清除搜索"))
            }
        }
        .padding(.horizontal, 10)
        .frame(height: 30)
        .background(CNTheme.surface, in: RoundedRectangle(cornerRadius: 8))
        .overlay(RoundedRectangle(cornerRadius: 8).stroke(CNTheme.divider, lineWidth: 0.7))
    }

    private var storageSortPicker: some View {
        HStack(spacing: 6) {
            Text("排序")
                .font(.caption)
                .foregroundStyle(.secondary)
            Picker("模型排序", selection: $storageSortOrder) {
                ForEach(LocalModelStorageSortOrder.allCases) { order in
                    Text(CNL10n.string(order.rawValue)).tag(order)
                }
            }
            .labelsHidden()
            .pickerStyle(.segmented)
            .controlSize(.small)
            .frame(width: 248)
        }
    }

    private func ollamaOrphanBlobsSection(
        blobs: [LocalModelOrphanBlob],
        graphComplete: Bool
    ) -> some View {
        let sortedBlobs = blobs.sorted { lhs, rhs in
            if lhs.isPartialDownload != rhs.isPartialDownload {
                return lhs.isPartialDownload && !rhs.isPartialDownload
            }
            return lhs.allocatedBytes > rhs.allocatedBytes
        }
        let partialCount = sortedBlobs.filter(\.isPartialDownload).count
        return VStack(alignment: .leading, spacing: 10) {
            InlineBanner(
                title: "发现未被引用的 Ollama 权重块或中断下载残留",
                detail: CNL10n.format(
                    "共 %d 个文件（%@，其中 %d 个为 -partial* 中断下载块）。仅对静置 ≥ 24 小时且经 lsof 核验无进程占用的中断块开放废纸篓清理，其余整块保持只读。",
                    blobs.count,
                    CleanNestFormatting.bytes(blobs.reduce(0) { $0 + $1.allocatedBytes }),
                    partialCount
                ),
                kind: .info
            )

            VStack(spacing: 0) {
                ForEach(Array(sortedBlobs.enumerated()), id: \.element.id) { index, blob in
                    ollamaOrphanBlobRow(blob, graphComplete: graphComplete)
                    if index < sortedBlobs.count - 1 {
                        Divider()
                    }
                }
            }
            .padding(.horizontal, 12)
            .background(CNTheme.surfaceSubtle.opacity(0.45), in: RoundedRectangle(cornerRadius: 11, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 11, style: .continuous)
                    .stroke(CNTheme.divider.opacity(0.6), lineWidth: 0.7)
            )
        }
    }

    private func ollamaOrphanBlobRow(
        _ blob: LocalModelOrphanBlob,
        graphComplete: Bool
    ) -> some View {
        let status = LocalModelStorageInspector.evaluatePartialBlobEligibility(
            blob,
            ollamaGraphIsComplete: graphComplete
        )
        let isBusy = store.localModelStorageActionID == "partial:\(blob.id)"
        return HStack(alignment: .center, spacing: 10) {
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(blob.fileName)
                        .font(.caption.monospaced().weight(.semibold))
                        .lineLimit(1)
                        .truncationMode(.middle)
                    switch status {
                    case .eligibleForTrash:
                        StatusPill(text: "中断块·可移至废纸篓", symbol: "checkmark.shield", style: .success)
                    case .tooRecent(let remainingHours):
                        StatusPill(text: CNL10n.format("不足 24 小时（余约 %d 小时）", remainingHours), symbol: "clock", style: .warning)
                    case .notPartialDownload:
                        StatusPill(text: "未引用整块·只读", symbol: "lock.fill", style: .neutral)
                    case .graphIncomplete, .missingTimestamp, .missingIdentityOrPath:
                        StatusPill(text: "保护中·只读", symbol: "lock.fill", style: .neutral)
                    }
                }
                HStack(spacing: 8) {
                    Text(blob.displayLocation)
                        .font(.caption2.monospaced())
                        .foregroundStyle(.tertiary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                    if let modifiedAt = blob.modifiedAt {
                        Text(CNL10n.format("修改于 %@", CNL10n.age(CleanNestFormatting.age(from: modifiedAt))))
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                }
            }
            Spacer(minLength: 8)
            Text(CleanNestFormatting.bytes(blob.allocatedBytes))
                .font(.caption.weight(.semibold))
                .monospacedMetric()
            if let path = blob.filePath, !store.demoMode {
                Button {
                    NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: path)])
                } label: {
                    Image(systemName: "folder")
                }
                .buttonStyle(.borderless)
                .help("在 Finder 中查看")
                .accessibilityLabel(CNL10n.format("在 Finder 中查看 %@", blob.fileName))
            }
            if status == .eligibleForTrash {
                Button(role: .destructive) {
                    partialBlobTrashCandidate = blob
                } label: {
                    if isBusy {
                        ProgressView().controlSize(.small)
                    } else {
                        Text("移到废纸篓…")
                    }
                }
                .controlSize(.small)
                .disabled(store.localModelStorageActionID != nil || store.demoMode)
                .accessibilityLabel(CNL10n.format("将 %@ 移到废纸篓", blob.fileName))
            }
        }
        .padding(.vertical, 9)
    }

    private func modelLedgerRow(_ entry: LocalModelStorageEntry) -> some View {
        HStack(alignment: .top, spacing: 12) {
            CNIconTile(
                symbol: entry.isLocked ? "lock.shield" : "cube.transparent",
                tint: entry.isLocked ? CNTheme.warning : CNTheme.mint,
                size: 32
            )
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 7) {
                    Text(entry.displayName)
                        .font(.subheadline.weight(.semibold))
                        .textSelection(.enabled)
                    StatusPill(
                        text: entry.source.displayName,
                        symbol: "internaldrive",
                        style: .neutral
                    )
                    if let quant = entry.quantization {
                        StatusPill(text: quant, symbol: nil, style: .neutral)
                    }
                    StatusPill(
                        text: entry.isLocked
                            ? "已锁定保护"
                            : ((entry.canRemoveWithOllamaCLI || entry.canRemoveWithHuggingFaceCLI) ? "闲置·可移除" : "由所属工具管理"),
                        symbol: entry.isLocked ? "lock.fill" : nil,
                        style: entry.isLocked ? .warning : ((entry.canRemoveWithOllamaCLI || entry.canRemoveWithHuggingFaceCLI) ? .success : .neutral)
                    )
                }

                Text(modelLedgerSizeLine(entry))
                    .font(.caption)
                    .foregroundStyle(.secondary)

                if let reason = entry.lockReasons.first {
                    Text(reason.detail)
                        .font(.caption2)
                        .foregroundStyle(CNTheme.warning)
                } else {
                    Text(entry.displayLocation)
                        .font(.caption2.monospaced())
                        .foregroundStyle(.tertiary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
            }
            Spacer(minLength: 10)
            HStack(spacing: 8) {
                if let path = entry.locationPath, !store.demoMode {
                    Button("Finder") {
                        NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: path)])
                    }
                    .controlSize(.small)
                }
                if entry.canRemoveWithHuggingFaceCLI {
                    Button {
                        Task { await store.previewHuggingFaceModelRemoval(entry) }
                    } label: {
                        if store.localModelStorageActionID == entry.id && store.isPreviewingHuggingFaceRemoval {
                            ProgressView().controlSize(.small)
                        } else {
                            Text("预演移除…")
                        }
                    }
                    .controlSize(.small)
                    .disabled(store.localModelStorageActionID != nil || store.isPreviewingHuggingFaceRemoval)
                    .accessibilityLabel(CNL10n.format("离线预演移除 %@", entry.displayName))
                } else if entry.source == .huggingFace {
                    Button("原生预演") {
                        store.openAgentNativeTools()
                    }
                    .controlSize(.small)
                } else if entry.canRemoveWithOllamaCLI {
                    Button("移除…", role: .destructive) {
                        ollamaRemovalCandidate = entry
                    }
                    .controlSize(.small)
                    .disabled(store.localModelStorageActionID != nil)
                    .accessibilityLabel(CNL10n.format("移除 %@", entry.displayName))
                }
            }
        }
        .padding(.vertical, 10)
    }

    private func modelLedgerSizeLine(_ entry: LocalModelStorageEntry) -> String {
        if entry.sharedBytes > 0 {
            return CNL10n.format(
                "逻辑体积 %@ · 独占可释放 %@ · 与其他模型共享 %@（%d 层）",
                CleanNestFormatting.bytes(entry.logicalBytes),
                CleanNestFormatting.bytes(entry.exclusiveBytes),
                CleanNestFormatting.bytes(entry.sharedBytes),
                entry.sharedLayerCount
            )
        }
        return CNL10n.format(
            "独占体积 %@ · %@",
            CleanNestFormatting.bytes(entry.exclusiveBytes),
            CNL10n.string(entry.format.displayName)
        )
    }
}

private struct OllamaModelRemovalConfirmation: View {
    @Environment(\.dismiss) private var dismiss
    let entry: LocalModelStorageEntry
    let onConfirm: () -> Void
    @State private var acknowledged = false

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack(alignment: .top, spacing: 14) {
                CNIconTile(symbol: "trash.slash.circle", tint: CNTheme.warning, size: 44)
                VStack(alignment: .leading, spacing: 5) {
                    Text(CNL10n.format("通过 Ollama 移除 %@", entry.displayName))
                        .font(.title2.weight(.semibold))
                    Text(entry.displayLocation)
                        .font(.caption.monospaced())
                        .foregroundStyle(.secondary)
                }
            }

            InlineBanner(
                title: "执行前会重新复核运行态与清单摘要",
                detail: "只调用官方 ollama rm 命令解除当前标签引用，绝不直接删除共享 blobs 文件；若模型已被其他服务加载，操作会自动中止。",
                kind: .info
            )

            VStack(alignment: .leading, spacing: 6) {
                Text("预计空间变化说明")
                    .font(.subheadline.weight(.semibold))
                Text(CNL10n.format(
                    "该模型独占层约 %@，与其他本地模型共享层约 %@。移除后共享层仍为其他模型保留，不会进废纸篓，后续需要时需重新 ollama pull。",
                    CleanNestFormatting.bytes(entry.exclusiveBytes),
                    CleanNestFormatting.bytes(entry.sharedBytes)
                ))
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            }
            .padding(14)
            .background(CNTheme.warning.opacity(0.06), in: RoundedRectangle(cornerRadius: 14))

            Toggle("我已知晓模型权重不会进入废纸篓且需要时须重新下载", isOn: $acknowledged)
                .toggleStyle(.checkbox)

            HStack {
                Button("取消", role: .cancel) { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Spacer()
                Button(role: .destructive) {
                    onConfirm()
                    dismiss()
                } label: {
                    Label("复核并执行 ollama rm", systemImage: "checkmark.shield")
                }
                .buttonStyle(.borderedProminent)
                .disabled(!acknowledged)
            }
        }
        .padding(24)
        .frame(width: 560)
    }
}

private struct HuggingFaceModelRemovalConfirmation: View {
    @Environment(\.dismiss) private var dismiss
    let entry: LocalModelStorageEntry
    let preview: HuggingFaceCacheRemovalPreview
    let onCancel: () -> Void
    let onConfirm: () -> Void
    @State private var acknowledged = false

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack(alignment: .top, spacing: 14) {
                CNIconTile(symbol: "trash.slash.circle", tint: CNTheme.warning, size: 44)
                VStack(alignment: .leading, spacing: 5) {
                    Text(CNL10n.format("通过 hf cache rm 移除 %@", entry.displayName))
                        .font(.title2.weight(.semibold))
                    Text(entry.displayLocation)
                        .font(.caption.monospaced())
                        .foregroundStyle(.secondary)
                }
            }

            InlineBanner(
                title: "已按 HF_HUB_OFFLINE=1 完成离线预演",
                detail: "执行前会再次复核运行态与配置引用锁定，只对当前单个仓库调用官方 hf cache rm，不联网且不直接删除其他缓存目录。",
                kind: .info
            )

            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text("hf cache rm --dry-run 实测输出")
                        .font(.subheadline.weight(.semibold))
                    Spacer()
                    if let reclaimable = preview.reportedReclaimableText {
                        StatusPill(text: CNL10n.format("预演报告 %@", reclaimable), symbol: "internaldrive", style: .warning)
                    }
                }
                Text(preview.commandDisplay)
                    .font(.caption2.monospaced())
                    .foregroundStyle(.secondary)
                    .textSelection(.enabled)

                ScrollView {
                    Text(preview.rawOutput)
                        .font(.caption.monospaced())
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .textSelection(.enabled)
                        .padding(10)
                }
                .frame(maxHeight: 160)
                .background(CNTheme.surface, in: RoundedRectangle(cornerRadius: 10))
                .overlay(RoundedRectangle(cornerRadius: 10).stroke(CNTheme.divider, lineWidth: 0.7))
            }

            if !preview.hasDeletableItems {
                InlineBanner(
                    title: "离线预演未报告可删除项",
                    detail: "当前缓存中没有匹配的可删除修订；不建议继续执行。",
                    kind: .warning
                )
            }

            Toggle("我已知晓该仓库缓存不会进入废纸篓且需要时须重新下载", isOn: $acknowledged)
                .toggleStyle(.checkbox)

            HStack {
                Button("取消", role: .cancel) {
                    onCancel()
                    dismiss()
                }
                .keyboardShortcut(.cancelAction)
                Spacer()
                Button(role: .destructive) {
                    onConfirm()
                    dismiss()
                } label: {
                    Label("复核并执行 hf cache rm", systemImage: "checkmark.shield")
                }
                .buttonStyle(.borderedProminent)
                .disabled(!acknowledged || !preview.hasDeletableItems)
            }
        }
        .padding(24)
        .frame(width: 600)
    }
}

private extension LocalModelRuntimePhase {
    var tint: Color {
        switch self {
        case .runningHealthy: return CNTheme.success
        case .runningUnverified: return CNTheme.warning
        case .failed: return CNTheme.danger
        case .discovering: return CNTheme.cyan
        case .unknown, .stopped: return .secondary
        }
    }

    var symbol: String {
        switch self {
        case .runningHealthy: return "wave.3.right.circle.fill"
        case .runningUnverified: return "exclamationmark.arrow.trianglehead.2.clockwise.rotate.90"
        case .failed: return "xmark.octagon.fill"
        case .discovering: return "dot.radiowaves.left.and.right"
        case .unknown: return "questionmark.circle"
        case .stopped: return "stop.circle"
        }
    }

    var shortLabel: String {
        switch self {
        case .runningHealthy: return "健康"
        case .runningUnverified: return "待确认"
        case .failed: return "失败"
        case .discovering: return "发现中"
        case .unknown: return "未知"
        case .stopped: return "未运行"
        }
    }

    var accessibilityLabel: String { CNL10n.format("本地模型状态：%@", String(describing: shortLabel)) }

    var pillStyle: StatusPill.Style {
        switch self {
        case .runningHealthy: return .success
        case .runningUnverified, .discovering: return .warning
        case .failed: return .danger
        case .unknown, .stopped: return .neutral
        }
    }
}

private extension Array where Element == String {
    var nilIfEmpty: String? {
        isEmpty ? nil : joined(separator: " · ")
    }
}

private extension String {
    var nilIfEmpty: String? { isEmpty ? nil : self }
}
