import CleanNestCore
import CleanNestMutation
import CleanNestThermalContract
import CryptoKit
import Foundation
import SwiftUI
import XCTest
@testable import CleanNest

final class DualSkinArchitectureTests: XCTestCase {
    private func makeUnlicensedGate() throws -> ProLicenseGate {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("cleannest-dualskin-test-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        addTeardownBlock {
            try? FileManager.default.removeItem(at: dir)
        }
        return ProLicenseGate(licenseStore: CN1LicenseStore(directory: dir, verifier: try CN1LicenseVerifier()))
    }

    @MainActor
    func testFreeDefaultIsV20AuroraAndTamperedCosmicFailsClosedWhenUnlicensed() throws {
        // Fresh unlicensed user defaults directly to free v20 Aurora
        let freshDefaults = EphemeralSnapshotDefaults()
        let freshStore = AppStore(
            settings: freshDefaults,
            demoModeOverride: false,
            startBackgroundTasks: false,
            proLicenseGate: try makeUnlicensedGate()
        )
        defer { freshStore.shutdownForTermination() }
        XCTAssertEqual(CNVisualSkin.allCases, [.classic, .aurora, .cosmic])
        XCTAssertFalse(freshStore.proLicenseOverview.isProUnlocked)
        XCTAssertEqual(freshStore.effectiveVisualSkin, .aurora, "Unlicensed users default to free v20 Aurora.")
        XCTAssertFalse(freshStore.isCosmicPreviewActive)
        XCTAssertFalse(freshStore.isShowingCosmicTryOnBanner)

        // Tampered `.cosmic` in UserDefaults fails closed back to free `.aurora`
        let tamperedDefaults = EphemeralSnapshotDefaults(initialValues: [
            AppStore.preferredVisualSkinKey: CNVisualSkin.cosmic.rawValue
        ])
        let tamperedStore = AppStore(
            settings: tamperedDefaults,
            demoModeOverride: false,
            startBackgroundTasks: false,
            proLicenseGate: try makeUnlicensedGate()
        )
        defer { tamperedStore.shutdownForTermination() }
        XCTAssertEqual(tamperedStore.effectiveVisualSkin, .aurora, "Unlicensed users must fail-closed from tampered .cosmic back to free .aurora.")
        XCTAssertFalse(tamperedStore.isCosmicPreviewActive)
        XCTAssertFalse(CNMetalShaderCatalog.hasInitializedMetalDevice, "Headless store init must never initialize Metal.")
    }

    @MainActor
    func testFreeUserCanPersistClassicAndAuroraWhileCosmicTryOnIsStrictlyInMemory() throws {
        let defaults = EphemeralSnapshotDefaults()
        let gate = try makeUnlicensedGate()
        let store = AppStore(
            settings: defaults,
            demoModeOverride: false,
            startBackgroundTasks: false,
            proLicenseGate: gate
        )
        defer { store.shutdownForTermination() }

        XCTAssertEqual(store.effectiveVisualSkin, .aurora)

        // Free user explicitly chooses Classic -> persists and survives restart
        store.selectVisualSkin(.classic)
        XCTAssertEqual(store.effectiveVisualSkin, .classic)
        XCTAssertEqual(defaults.string(forKey: AppStore.preferredVisualSkinKey), CNVisualSkin.classic.rawValue)

        // Free user clicks Pro `.cosmic` -> in-memory try-on only, NEVER persists `.cosmic`
        store.selectVisualSkin(.cosmic)
        XCTAssertTrue(store.isCosmicPreviewActive)
        XCTAssertEqual(store.effectiveVisualSkin, .cosmic)
        XCTAssertTrue(store.isShowingCosmicTryOnBanner)
        XCTAssertEqual(
            defaults.string(forKey: AppStore.preferredVisualSkinKey),
            CNVisualSkin.classic.rawValue,
            "Cosmic try-on preview must never overwrite persisted free skin in UserDefaults."
        )

        // Exiting try-on returns to user's persisted free skin (.classic)
        store.exitCosmicPreview()
        XCTAssertFalse(store.isCosmicPreviewActive)
        XCTAssertEqual(store.effectiveVisualSkin, .classic)
        XCTAssertFalse(store.isShowingCosmicTryOnBanner)

        // Restarting app while try-on was active resets back to persisted free skin (.classic)
        store.startCosmicPreview()
        XCTAssertEqual(store.effectiveVisualSkin, .cosmic)

        let restartedStore = AppStore(
            settings: defaults,
            demoModeOverride: false,
            startBackgroundTasks: false,
            proLicenseGate: gate
        )
        defer { restartedStore.shutdownForTermination() }
        XCTAssertFalse(restartedStore.isCosmicPreviewActive)
        XCTAssertEqual(restartedStore.effectiveVisualSkin, .classic)

        // Switching back to free v20 Aurora persists `.aurora`
        restartedStore.selectVisualSkin(.aurora)
        XCTAssertEqual(restartedStore.effectiveVisualSkin, .aurora)
        XCTAssertEqual(defaults.string(forKey: AppStore.preferredVisualSkinKey), CNVisualSkin.aurora.rawValue)
    }

    @MainActor
    func testProUnlockedPersistsAllThreeSkinsAndFailsClosedOnLicenseRemoval() throws {
        let defaults = EphemeralSnapshotDefaults()
        let store = AppStore(
            settings: defaults,
            demoModeOverride: false,
            startBackgroundTasks: false,
            proLicenseGate: try makeUnlicensedGate()
        )
        defer { store.shutdownForTermination() }

        // Simulate Founding Pro unlock
        store.proLicenseOverview = ProLicenseOverview(
            tier: .foundingPro,
            seats: 3,
            maskedLicenseID: "CN1.•••••TEST",
            issuedAt: Date()
        )
        store.selectVisualSkin(.cosmic)
        XCTAssertEqual(store.effectiveVisualSkin, .cosmic)
        XCTAssertFalse(store.isShowingCosmicTryOnBanner)
        XCTAssertEqual(defaults.string(forKey: AppStore.preferredVisualSkinKey), CNVisualSkin.cosmic.rawValue)

        // Orthogonal appearance preference switch never alters visual skin
        for appearance in AppAppearancePreference.allCases {
            store.setAppearancePreference(appearance)
            XCTAssertEqual(store.effectiveVisualSkin, .cosmic)
        }

        // Switching to Aurora & Classic persists cleanly
        store.selectVisualSkin(.aurora)
        XCTAssertEqual(store.effectiveVisualSkin, .aurora)
        XCTAssertEqual(defaults.string(forKey: AppStore.preferredVisualSkinKey), CNVisualSkin.aurora.rawValue)

        store.selectVisualSkin(.classic)
        XCTAssertEqual(store.effectiveVisualSkin, .classic)
        XCTAssertEqual(defaults.string(forKey: AppStore.preferredVisualSkinKey), CNVisualSkin.classic.rawValue)

        // Team Pack tier also unlocks Cosmic
        store.proLicenseOverview = ProLicenseOverview(
            tier: .teamPack,
            seats: 10,
            maskedLicenseID: "CN1.•••••TEAM",
            issuedAt: Date()
        )
        store.selectVisualSkin(.cosmic)
        XCTAssertEqual(store.effectiveVisualSkin, .cosmic)

        // Losing license fails closed from `.cosmic` back to free default `.aurora`
        store.proLicenseOverview = .unlicensed
        XCTAssertEqual(store.effectiveVisualSkin, .aurora)
    }

    @MainActor
    func testLegacyUnlicensedUpgradeKeepsFreeV20AuroraSilently() throws {
        let gate = try makeUnlicensedGate()

        // 1. Fresh install: records lastSeenAppVersion, no downgrade banner.
        let freshDefaults = EphemeralSnapshotDefaults()
        let freshStore = AppStore(
            settings: freshDefaults,
            demoModeOverride: false,
            startBackgroundTasks: false,
            proLicenseGate: gate
        )
        defer { freshStore.shutdownForTermination() }
        XCTAssertFalse(freshStore.showingUpgradeClassicDefaultNotice)
        XCTAssertEqual(freshStore.effectiveVisualSkin, .aurora)
        XCTAssertEqual(freshDefaults.string(forKey: AppStore.lastSeenAppVersionKey), CleanNestVersion.current)

        // 2. Legacy v0.20.0 unlicensed upgrade keeps free v20 Aurora without nagging downgrade notice.
        let legacyDefaults = EphemeralSnapshotDefaults(initialValues: [
            "appearancePreference": AppAppearancePreference.dark.rawValue
        ])
        let upgradedStore = AppStore(
            settings: legacyDefaults,
            demoModeOverride: false,
            startBackgroundTasks: false,
            proLicenseGate: gate
        )
        defer { upgradedStore.shutdownForTermination() }
        XCTAssertFalse(upgradedStore.showingUpgradeClassicDefaultNotice)
        XCTAssertEqual(upgradedStore.effectiveVisualSkin, .aurora)

        upgradedStore.startCosmicPreview()
        XCTAssertTrue(upgradedStore.isCosmicPreviewActive)
        XCTAssertEqual(upgradedStore.effectiveVisualSkin, .cosmic)
    }

    @MainActor
    func testClassicSkinLocksLiveSurfaceGateFrozenAndDoesNotInitializeMetal() {
        let gate = LiveSurfaceGate(resignGraceDuration: 2.0, observeSystem: false)
        var inputs = LiveSurfaceGate.Inputs(
            windowVisible: true,
            unoccluded: true,
            minimized: false,
            windowClosed: false,
            appActive: true,
            menuBarOnly: false,
            lowPowerMode: false,
            thermalState: .nominal,
            reduceMotion: false,
            systemAsleep: false,
            screenAsleep: false,
            classicSkinStatic: true,
            onACPower: true,
            screenMaxFPS: 120
        )
        gate.apply(inputs: inputs)
        XCTAssertEqual(gate.mode, .frozen, "Classic skin must lock LiveSurfaceGate to .frozen (0.00 FPS).")
        XCTAssertFalse(gate.isLive)

        // Switching to Aurora allows live foreground mode.
        inputs.classicSkinStatic = false
        gate.apply(inputs: inputs)
        XCTAssertEqual(gate.mode, .live120)
        XCTAssertTrue(gate.isLive)

        // Switching back to Classic immediately freezes with zero grace delay.
        gate.setClassicSkinStatic(true)
        XCTAssertEqual(gate.mode, .frozen)
        XCTAssertFalse(gate.isInResignGracePeriod)
    }

    @MainActor
    func testEphemeralSnapshotDefaultsDoesNotTouchStandardUserDefaults() {
        let probeKey = "cleannest.test.ephemeral.\(UUID().uuidString)"
        XCTAssertNil(UserDefaults.standard.object(forKey: probeKey))

        let ephemeral = EphemeralSnapshotDefaults()
        ephemeral.set("aurora", forKey: probeKey)
        ephemeral.set(true, forKey: probeKey + ".bool")
        ephemeral.set(42, forKey: probeKey + ".int")
        ephemeral.set(3.14, forKey: probeKey + ".double")

        XCTAssertEqual(ephemeral.string(forKey: probeKey), "aurora")
        XCTAssertTrue(ephemeral.bool(forKey: probeKey + ".bool"))
        XCTAssertEqual(ephemeral.integer(forKey: probeKey + ".int"), 42)
        XCTAssertEqual(ephemeral.double(forKey: probeKey + ".double"), 3.14, accuracy: 0.0001)

        // Host UserDefaults.standard must remain completely untouched.
        XCTAssertNil(UserDefaults.standard.object(forKey: probeKey))
        XCTAssertNil(UserDefaults.standard.object(forKey: probeKey + ".bool"))
        XCTAssertNil(UserDefaults.standard.object(forKey: probeKey + ".int"))
        XCTAssertNil(UserDefaults.standard.object(forKey: probeKey + ".double"))
    }

    @MainActor
    func testFloatingPillNavRendersAllSixTabsWithoutTruncationAcrossAllThreeLocales() throws {
        // 1. Verify catalog translations exist and are crisp across zh-Hans, en, zh-Hant
        let projectRoot = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        let catalogData = try Data(contentsOf: projectRoot.appendingPathComponent("Resources/Localizable.xcstrings"))
        let catalogJSON = try XCTUnwrap(try JSONSerialization.jsonObject(with: catalogData) as? [String: Any])
        let strings = try XCTUnwrap(catalogJSON["strings"] as? [String: Any])

        let tabKeys = ["首页", "空间", "运行", "系统", "设置"]
        let locales = ["zh-Hans", "en", "zh-Hant"]
        var expectedLabelsByLocale: [String: [String]] = [:]
        for locale in locales {
            var labels: [String] = []
            for key in tabKeys {
                let entry = try XCTUnwrap(strings[key] as? [String: Any], "Missing key \(key)")
                let locs = try XCTUnwrap(entry["localizations"] as? [String: Any])
                let unit = try XCTUnwrap((locs[locale] as? [String: Any])?["stringUnit"] as? [String: Any])
                let value = try XCTUnwrap(unit["value"] as? String)
                XCTAssertFalse(value.isEmpty, "Empty FloatingPillNav label for \(key) in \(locale)")
                XCTAssertFalse(value.contains("…") || value.contains("..."), "Ellipsis in catalog label \(value)")
                labels.append(value)
            }
            labels.append("Pro")
            expectedLabelsByLocale[locale] = labels
        }

        // Verify DETAILS · LEDGER & DIAGNOSTICS trilingual catalog entry
        let detailsEntry = try XCTUnwrap(strings["DETAILS · LEDGER & DIAGNOSTICS"] as? [String: Any])
        let detailsLocs = try XCTUnwrap(detailsEntry["localizations"] as? [String: Any])
        for locale in locales {
            let value = try XCTUnwrap(((detailsLocs[locale] as? [String: Any])?["stringUnit"] as? [String: Any])?["value"] as? String)
            XCTAssertFalse(value.isEmpty)
        }

        // 2. Render FloatingPillNav in a real NSHostingView and verify every tab records a non-cramped anchor width
        let store = AppStore(
            settings: EphemeralSnapshotDefaults(),
            demoModeOverride: true,
            startBackgroundTasks: false,
            proLicenseGate: try makeUnlicensedGate()
        )
        defer { store.shutdownForTermination() }

        let font = NSFont.systemFont(ofSize: 12.5, weight: .semibold)
        for skin in CNVisualSkin.allCases {
            for active in FloatingPillNav.orderedWorkspaces {
                let gate = LiveSurfaceGate(observeSystem: false)
                let surfaceState = SurfaceInteractionState()
                let nav = FloatingPillNav(activeWorkspace: active, onSelect: { _ in })
                    .environmentObject(store)
                    .environment(\.cnVisualSkin, skin)
                    .environment(gate)
                    .environment(surfaceState)
                    .coordinateSpace(name: "cn.window")
                let host = NSHostingView(rootView: nav)
                let fit = host.fittingSize
                // Must comfortably accommodate all 6 tabs (icon + 28pt padding + text) without compressing any tab
                let expectedMinWidth: CGFloat = FloatingPillNav.orderedWorkspaces.reduce(CGFloat(24)) { acc, ws in
                    let label = FloatingPillNav.shortLabel(for: ws)
                    let textW = (label as NSString).size(withAttributes: [.font: font]).width
                    return acc + ceil(textW) + 42
                }
                XCTAssertGreaterThanOrEqual(
                    fit.width,
                    expectedMinWidth,
                    "FloatingPillNav fitting width (\(fit.width)) is too narrow for all 6 tabs under skin=\(skin.rawValue) active=\(active.rawValue)"
                )
            }
        }
    }

    @MainActor
    func testLegacyUnlockedProUpgradeDefaultsSmoothlyToAuroraAndRespectsManualClassic() async throws {
        let privateKey = Curve25519.Signing.PrivateKey()
        let verifier = try CN1LicenseVerifier(publicKeyRawBytes: privateKey.publicKey.rawRepresentation)
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("cleannest-pro-upgrade-test-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        addTeardownBlock {
            try? FileManager.default.removeItem(at: dir)
        }
        let payloadJSON = """
        {"v":1,"product":"cleannest","tier":"founding_pro","seats":3,"lic_id":"lic_legacy_pro_0210","issued_at":"2026-01-15T00:00:00Z"}
        """
        let segment = CN1LicenseVerifier.encodeBase64URL(Data(payloadJSON.utf8))
        let signature = try privateKey.signature(for: Data(segment.utf8))
        let token = "CN1.\(segment).\(CN1LicenseVerifier.encodeBase64URL(signature))"
        let licenseStore = CN1LicenseStore(directory: dir, verifier: verifier)
        _ = try licenseStore.activate(token)
        let unlockedGate = ProLicenseGate(licenseStore: licenseStore)

        // 1. Legacy <= v0.21.0 Pro user upgrading with old default .aurora smoothly adopts .cosmic once.
        let legacyProDefaults = EphemeralSnapshotDefaults(initialValues: [
            "appearancePreference": AppAppearancePreference.dark.rawValue,
            AppStore.preferredVisualSkinKey: CNVisualSkin.aurora.rawValue
        ])
        let store = AppStore(
            settings: legacyProDefaults,
            demoModeOverride: false,
            startBackgroundTasks: false,
            proLicenseGate: unlockedGate
        )
        defer { store.shutdownForTermination() }

        XCTAssertTrue(store.proLicenseOverview.isProUnlocked)
        XCTAssertEqual(store.preferredVisualSkin, .cosmic)
        XCTAssertEqual(store.effectiveVisualSkin, .cosmic)
        XCTAssertFalse(store.showingUpgradeClassicDefaultNotice)
        XCTAssertFalse(store.isCosmicPreviewActive)
        XCTAssertEqual(
            legacyProDefaults.string(forKey: AppStore.preferredVisualSkinKey),
            CNVisualSkin.cosmic.rawValue
        )

        // 2. Manual switch back to Aurora or Classic persists and survives app restart.
        store.selectVisualSkin(.aurora)
        XCTAssertEqual(store.effectiveVisualSkin, .aurora)
        XCTAssertEqual(
            legacyProDefaults.string(forKey: AppStore.preferredVisualSkinKey),
            CNVisualSkin.aurora.rawValue
        )

        let restartedAuroraStore = AppStore(
            settings: legacyProDefaults,
            demoModeOverride: false,
            startBackgroundTasks: false,
            proLicenseGate: unlockedGate
        )
        defer { restartedAuroraStore.shutdownForTermination() }
        await restartedAuroraStore.bootstrapProStateLightweight()
        XCTAssertEqual(restartedAuroraStore.preferredVisualSkin, .aurora)
        XCTAssertEqual(restartedAuroraStore.effectiveVisualSkin, .aurora)

        restartedAuroraStore.selectVisualSkin(.classic)
        let restartedClassicStore = AppStore(
            settings: legacyProDefaults,
            demoModeOverride: false,
            startBackgroundTasks: false,
            proLicenseGate: unlockedGate
        )
        defer { restartedClassicStore.shutdownForTermination() }
        await restartedClassicStore.bootstrapProStateLightweight()
        XCTAssertTrue(restartedClassicStore.proLicenseOverview.isProUnlocked)
        XCTAssertEqual(restartedClassicStore.preferredVisualSkin, .classic)
        XCTAssertEqual(restartedClassicStore.effectiveVisualSkin, .classic)

        // 3. Unlicensed user with tampered "cosmic" fails closed to free default `.aurora`.
        let tamperedUnlicensedDefaults = EphemeralSnapshotDefaults(initialValues: [
            AppStore.preferredVisualSkinKey: CNVisualSkin.cosmic.rawValue
        ])
        let unlicensedStore = AppStore(
            settings: tamperedUnlicensedDefaults,
            demoModeOverride: false,
            startBackgroundTasks: false,
            proLicenseGate: try makeUnlicensedGate()
        )
        defer { unlicensedStore.shutdownForTermination() }
        XCTAssertFalse(unlicensedStore.proLicenseOverview.isProUnlocked)
        XCTAssertEqual(unlicensedStore.effectiveVisualSkin, .aurora)
    }

    func testSnapshotExplicitPageResolverSupportsHyphenAliasesAndFailsClosedOnUnknown() {
        XCTAssertEqual(NavigationRouteResolver.resolveExplicitSnapshotPage("agent-workspace"), .agentWorkspace)
        XCTAssertEqual(NavigationRouteResolver.resolveExplicitSnapshotPage("agent_workspace"), .agentWorkspace)
        XCTAssertEqual(NavigationRouteResolver.resolveExplicitSnapshotPage("space-advisor"), .spaceAdvisor)
        XCTAssertEqual(NavigationRouteResolver.resolveExplicitSnapshotPage("space_advisor"), .spaceAdvisor)
        XCTAssertEqual(NavigationRouteResolver.resolveExplicitSnapshotPage("system-alerts"), .devDoctor)
        XCTAssertEqual(NavigationRouteResolver.resolveExplicitSnapshotPage("system_alerts"), .devDoctor)
        XCTAssertEqual(NavigationRouteResolver.resolveExplicitSnapshotPage("health"), .devDoctor)
        XCTAssertEqual(NavigationRouteResolver.resolveExplicitSnapshotPage("runtime-ports"), .portRadar)
        XCTAssertEqual(NavigationRouteResolver.resolveExplicitSnapshotPage("containers-simulators"), .containersAndSimulators)
        XCTAssertEqual(NavigationRouteResolver.resolveExplicitSnapshotPage("local-model-runtime"), .localModels)
        XCTAssertEqual(NavigationRouteResolver.resolveExplicitSnapshotPage("overview"), .overview)
        XCTAssertEqual(NavigationRouteResolver.resolveExplicitSnapshotPage("menubar"), .overview)

        // Unknown non-empty pages must return nil so SnapshotCapture fails closed with exit(64).
        XCTAssertNil(NavigationRouteResolver.resolveExplicitSnapshotPage("unknown-page-xyz"))
        XCTAssertNil(NavigationRouteResolver.resolveExplicitSnapshotPage("nonexistent"))
        XCTAssertNil(NavigationRouteResolver.resolveExplicitSnapshotPage("   "))
        XCTAssertNil(NavigationRouteResolver.resolveExplicitSnapshotPage(nil))

        // Verify resolveSnapshotParameters routes hyphen aliases to distinct legacy surfaces.
        XCTAssertEqual(NavigationRouteResolver.resolveSnapshotParameters(page: "agent-workspace").legacySurface, .agentWorkspace)
        XCTAssertEqual(NavigationRouteResolver.resolveSnapshotParameters(page: "space-advisor").legacySurface, .spaceAdvisor)
        XCTAssertEqual(NavigationRouteResolver.resolveSnapshotParameters(page: "system-alerts").legacySurface, .devDoctor)
    }

    @MainActor
    func testKunpengRoamModeDefaultsToAlwaysAndPersistsOnlyForUnlockedPro() throws {
        let defaults = EphemeralSnapshotDefaults()
        let store = AppStore(
            settings: defaults,
            demoModeOverride: false,
            startBackgroundTasks: false,
            proLicenseGate: try makeUnlicensedGate()
        )
        defer { store.shutdownForTermination() }

        XCTAssertEqual(KunpengRoamMode.allCases, [.always, .idleOnly, .off])
        XCTAssertEqual(store.kunpengRoamMode, .always)

        // Unlicensed try-on Kunpeng roam toggle stays in memory and never persists.
        store.startCosmicPreview()
        store.setKunpengRoamMode(.idleOnly)
        XCTAssertEqual(store.kunpengRoamMode, .idleOnly)
        XCTAssertNil(defaults.string(forKey: AppStore.kunpengRoamModeKey))

        // Exiting try-on immediately returns to free default .aurora.
        store.exitCosmicPreview()
        XCTAssertEqual(store.effectiveVisualSkin, .aurora)

        // Unlocked Pro persists Kunpeng roam mode cleanly across all three options.
        store.proLicenseOverview = ProLicenseOverview(
            tier: .foundingPro,
            seats: 3,
            maskedLicenseID: "CN1.•••••KUNPG",
            issuedAt: Date()
        )
        store.setKunpengRoamMode(.off)
        XCTAssertEqual(defaults.string(forKey: AppStore.kunpengRoamModeKey), KunpengRoamMode.off.rawValue)

        store.setKunpengRoamMode(.idleOnly)
        XCTAssertEqual(defaults.string(forKey: AppStore.kunpengRoamModeKey), KunpengRoamMode.idleOnly.rawValue)

        store.setKunpengRoamMode(.always)
        XCTAssertEqual(defaults.string(forKey: AppStore.kunpengRoamModeKey), KunpengRoamMode.always.rawValue)
    }
}
