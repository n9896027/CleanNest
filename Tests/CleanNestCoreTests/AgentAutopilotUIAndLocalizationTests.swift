import CleanNestCore
import Foundation
import XCTest
@testable import CleanNest

final class AgentAutopilotUIAndLocalizationTests: XCTestCase {
    private final class EphemeralDefaults: UserDefaults, @unchecked Sendable {
        private let lock = NSLock()
        private var values: [String: Any] = [:]

        override init?(suiteName suitename: String?) {
            super.init(suiteName: nil)
        }

        convenience init() {
            self.init(suiteName: nil)!
        }

        override func object(forKey defaultName: String) -> Any? {
            lock.lock(); defer { lock.unlock() }
            return values[defaultName]
        }

        override func set(_ value: Any?, forKey defaultName: String) {
            lock.lock(); defer { lock.unlock() }
            if let value {
                values[defaultName] = value
            } else {
                values.removeValue(forKey: defaultName)
            }
        }

        override func removeObject(forKey defaultName: String) {
            lock.lock(); defer { lock.unlock() }
            values.removeValue(forKey: defaultName)
        }

        override func bool(forKey defaultName: String) -> Bool {
            (object(forKey: defaultName) as? Bool) ?? (object(forKey: defaultName) as? NSNumber)?.boolValue ?? false
        }

        override func integer(forKey defaultName: String) -> Int {
            (object(forKey: defaultName) as? Int) ?? (object(forKey: defaultName) as? NSNumber)?.intValue ?? 0
        }

        override func double(forKey defaultName: String) -> Double {
            (object(forKey: defaultName) as? Double) ?? (object(forKey: defaultName) as? NSNumber)?.doubleValue ?? 0
        }

        override func string(forKey defaultName: String) -> String? {
            object(forKey: defaultName) as? String
        }

        override func data(forKey defaultName: String) -> Data? {
            object(forKey: defaultName) as? Data
        }

        override func stringArray(forKey defaultName: String) -> [String]? {
            object(forKey: defaultName) as? [String]
        }

        override func removePersistentDomain(forName domainName: String) {
            lock.lock(); defer { lock.unlock() }
            values.removeAll()
        }

        override func synchronize() -> Bool { true }
    }

    @MainActor
    private func makeDemoStore() -> AppStore {
        let store = AppStore(
            settings: EphemeralDefaults(),
            demoModeOverride: true,
            startBackgroundTasks: false
        )
        store.suppressNextAutomaticScanForHistory = true
        return store
    }

    @MainActor
    func testDemoStoreAgentAutopilotBindingsSupportApprovalProtectShieldAndQueueCancel() async {
        let store = makeDemoStore()
        defer { store.shutdownForTermination() }

        XCTAssertTrue(store.agentAutopilotBrokerRunning)
        XCTAssertEqual(store.mcpClientStatuses.count, 10)
        XCTAssertEqual(store.agentAutopilotSkillStatuses.count, AgentAutopilotSkillTargetKind.allCases.count)
        XCTAssertGreaterThanOrEqual(store.deferredCleanupQueueItems.count, 2)

        // 1. Seed a pending Tier 1 plan and open approval sheet
        let plan = AppStore.makeDemoPendingAgentOptimizationPlan()
        store.pendingAgentOptimizationPlans = [plan]
        XCTAssertEqual(store.actionablePendingAgentPlans.count, 1)
        store.openAgentApprovalSheet(planID: plan.id)
        XCTAssertEqual(store.activeAgentApprovalPlan?.id, plan.id)

        // 2. Reject and permanently protect the dormant model item
        let modelItem = try! XCTUnwrap(plan.items.first { $0.modelFamilyKey != nil })
        let familyKey = try! XCTUnwrap(modelItem.modelFamilyKey)
        store.rejectAndProtectOptimizationItem(planID: plan.id, itemID: modelItem.id)
        XCTAssertTrue(store.proPreferenceLedger.isModelFamilyProtected(familyKey))
        XCTAssertEqual(store.actionablePendingAgentPlans.first?.items.count, plan.items.count - 1)

        // 3. Remove model family shield & path shield via GUI actions
        store.removeProtectedModelFamilyShield(familyKey)
        XCTAssertFalse(store.proPreferenceLedger.isModelFamilyProtected(familyKey))
        if let firstPath = store.proPreferenceLedger.protectedPathPrefixes.first {
            store.removeProtectedPathShield(firstPath)
            XCTAssertFalse(store.proPreferenceLedger.protectedPathPrefixes.contains(firstPath))
        }

        // 4. Toggle Tier 0 domain authorization
        let initialState = store.proPreferenceLedger.isTier0DomainAuthorized(.regenerableCache)
        store.setTier0DomainAuthorized(.regenerableCache, enabled: !initialState)
        XCTAssertEqual(store.proPreferenceLedger.isTier0DomainAuthorized(.regenerableCache), !initialState)

        // 5. Cancel queued deferred cleanup item
        let queuedItem = try! XCTUnwrap(store.deferredCleanupQueueItems.first { $0.status == .queued })
        store.cancelDeferredCleanupItem(id: queuedItem.id)
        let updatedItem = store.deferredCleanupQueueItems.first { $0.id == queuedItem.id }
        XCTAssertEqual(updatedItem?.status, .cancelled)

        // 6. Approve remaining items in the plan
        await store.approvePendingOptimizationPlan(planID: plan.id)
        XCTAssertTrue(store.actionablePendingAgentPlans.isEmpty)
        XCTAssertNil(store.activeAgentApprovalPlanID)
        XCTAssertEqual(store.agentAutopilotMessageIsWarning, false)

        // 7. Demo micro-skill symlink install/uninstall updates memory state safely
        store.installAutopilotSkillSymlinks()
        XCTAssertTrue(store.agentAutopilotSkillStatuses.allSatisfy { $0.state.isLinkedToCurrentApp })
        store.uninstallAutopilotSkillSymlinks(targets: [.antigravity])
        let antigravityState = store.agentAutopilotSkillStatuses.first { $0.target == .antigravity }?.state
        if case .notInstalled = antigravityState {
            // expected
        } else {
            XCTFail("Expected antigravity skill target to transition to notInstalled in demo mode")
        }
    }

    func testSnapshotRoutingSupportsAgentApprovalAndFailsClosedOnUnknownHyphenatedPages() {
        let approvalRoute = NavigationRouteResolver.resolveSnapshotParameters(page: "agent-approval")
        XCTAssertEqual(approvalRoute.legacySurface, .proCockpit)
        XCTAssertEqual(approvalRoute.proSegment, .automation)
        XCTAssertEqual(approvalRoute.scrollTarget, "agent-autopilot-panel")

        let autopilotRoute = NavigationRouteResolver.resolveSnapshotParameters(page: "agent_autopilot")
        XCTAssertEqual(autopilotRoute.legacySurface, .proCockpit)
        XCTAssertEqual(autopilotRoute.proSegment, .automation)

        // Unknown hyphenated routes must stay fail-closed (exit 64 in SnapshotCapture)
        XCTAssertNil(NavigationRouteResolver.resolveExplicitSnapshotPage("unknown-hyphenated-route"))
        XCTAssertNil(NavigationRouteResolver.resolveExplicitSnapshotPage("agent-nonexistent"))
    }

    func testMCPSnippetTargetsIncludeOpenCodeAndOrca() {
        let all = MCPClientSnippetTarget.allCases
        XCTAssertTrue(all.contains(.openCodeJSON))
        XCTAssertTrue(all.contains(.orcaJSON))
        let binPath = "/Applications/CleanNest.app/Contents/MacOS/CleanNestMCP"
        XCTAssertTrue(MCPClientSnippetTarget.openCodeJSON.snippet(executablePath: binPath).contains("\"type\": \"local\""))
        XCTAssertTrue(MCPClientSnippetTarget.orcaJSON.snippet(executablePath: binPath).contains(binPath))
    }

    func testAllProAutopilotDomainsAndAgentKeysHaveTrilingualCatalogCoverageWithoutEnglishHanLeaks() throws {
        struct Catalog: Decodable {
            struct Entry: Decodable {
                struct Translation: Decodable {
                    struct Unit: Decodable {
                        let state: String
                        let value: String
                    }
                    let stringUnit: Unit
                }
                let localizations: [String: Translation]
            }
            let strings: [String: Entry]
        }

        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("Resources/Localizable.xcstrings")
        let catalog = try JSONDecoder().decode(Catalog.self, from: Data(contentsOf: url))
        let hanRegex = try NSRegularExpression(pattern: "[\\p{Han}]")

        var requiredKeys = ProAutopilotDomain.allCases.map(\.displayName)
        requiredKeys.append(contentsOf: AgentAutopilotSkillTargetKind.allCases.map(\.displayName))
        requiredKeys.append(contentsOf: [
            "Orca",
            "Antigravity",
            "OpenCode",
            "AI 优化方案审批",
            "保留并永久记住",
            "Tier 0 静默安全域预授权矩阵",
            "退出触发式延迟清理队列",
            "跨 AI 共享保护白名单账本",
            "MCP 服务与 10 款 AI 客户端接入",
            "官方 cleannest-autopilot 微技能（< 1 KB 零上下文税软链）"
        ])

        for key in requiredKeys {
            let entry = try XCTUnwrap(catalog.strings[key], "Missing catalog key: \(key)")
            for lang in ["zh-Hans", "zh-Hant", "en"] {
                let unit = try XCTUnwrap(entry.localizations[lang]?.stringUnit, "Missing \(lang) for \(key)")
                XCTAssertEqual(unit.state, "translated", "\(lang) \(key)")
                XCTAssertFalse(unit.value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, "\(lang) \(key)")
                if lang == "en" {
                    let range = NSRange(location: 0, length: (unit.value as NSString).length)
                    XCTAssertNil(hanRegex.firstMatch(in: unit.value, range: range), "English Han leak in \(key): \(unit.value)")
                }
            }
        }
    }
}
