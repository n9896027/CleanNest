import XCTest
@testable import CleanNestCore

final class LocalModelSupervisorTests: XCTestCase {
    func testSafeLaunchdLabelsUseAnExactASCIIAllowlist() {
        for label in ["com.zone.mlx-serve-flash", "homebrew.mxcl.omlx", "Example_1@2"] {
            XCTAssertTrue(LocalModelSupervisorControlPolicy.isSafeLabel(label), label)
        }
        for label in ["", "bad/label", "-label\n", "has space", "中文", "com.example;exit", String(repeating: "a", count: 256)] {
            XCTAssertFalse(LocalModelSupervisorControlPolicy.isSafeLabel(label), label)
        }
    }

    func testLaunchctlParsersKeepExactLabelsAndDisabledState() {
        let jobs = LocalModelSupervisorDiscovery.parseLaunchctlList("""
        PID\tStatus\tLabel
        11394\t-15\thomebrew.mxcl.omlx
        -\t0\thomebrew.mxcl.ollama
        99\t0\tbad/label
        """)
        XCTAssertEqual(
            jobs,
            [
                LocalModelLaunchdJob(label: "homebrew.mxcl.omlx", processID: 11_394),
                LocalModelLaunchdJob(label: "homebrew.mxcl.ollama", processID: nil)
            ]
        )

        let disabled = LocalModelSupervisorDiscovery.parseDisabledServices("""
        disabled services = {
            "homebrew.mxcl.omlx" => enabled
            "com.example.mlx" => disabled
        }
        """)
        XCTAssertEqual(disabled, ["com.example.mlx"])
        XCTAssertEqual(
            LocalModelSupervisorDiscovery.parseServiceLabels("""
            "homebrew.mxcl.omlx" => enabled
            "com.example.mlx" => disabled
            "bad/label" => enabled
            """),
            ["homebrew.mxcl.omlx", "com.example.mlx"]
        )
    }

    func testLaunchctlDomainPrintParserReadsRunningJobs() {
        let jobs = LocalModelSupervisorDiscovery.parseLaunchctlList("""
        gui/501 = {
            services = {
                54748   -15 \tcom.zone.mlx-serve-flash
                0        0    com.example.other
            }
        }
        """)

        XCTAssertTrue(jobs.contains(LocalModelLaunchdJob(
            label: "com.zone.mlx-serve-flash",
            processID: 54_748
        )))
        XCTAssertTrue(jobs.contains(LocalModelLaunchdJob(
            label: "com.example.other",
            processID: nil
        )))
    }

    func testSupervisorPolicyRequiresExactCurrentUserLaunchAgent() {
        let process = LocalModelProcessSnapshot(
            pid: 222,
            commandName: "omlx-server",
            executablePath: "/opt/homebrew/bin/omlx-server",
            residentMemoryBytes: nil,
            startedAt: Date(timeIntervalSince1970: 100)
        )
        let supervisor = makeSupervisor(processID: 222)
        let runtime = LocalModelRuntimeInstance(
            id: "omlx:222:8080",
            platform: .omlx,
            phase: .runningHealthy,
            modelIDs: ["short-id"],
            defaultModelID: "short-id",
            process: process,
            supervisor: supervisor,
            listeners: [LocalModelListener(host: "127.0.0.1", port: 8080)],
            exposure: .localOnly,
            localNetworkAddresses: [],
            evidence: [.process, .supervisor, .listener, .platformAPI],
            diagnostic: "healthy"
        )
        XCTAssertNil(LocalModelSupervisorControlPolicy.disableRefusalReason(runtime: runtime))

        let otherPID = makeSupervisor(processID: 333)
        let mismatched = LocalModelRuntimeInstance(
            id: runtime.id,
            platform: runtime.platform,
            phase: runtime.phase,
            modelIDs: runtime.modelIDs,
            defaultModelID: runtime.defaultModelID,
            process: process,
            supervisor: otherPID,
            listeners: runtime.listeners,
            exposure: runtime.exposure,
            localNetworkAddresses: [],
            evidence: runtime.evidence,
            diagnostic: runtime.diagnostic
        )
        XCTAssertNotNil(LocalModelSupervisorControlPolicy.disableRefusalReason(runtime: mismatched))
    }

    func testSupervisorIdentityRejectsReplacedPlist() {
        let original = makeSupervisor(processID: 222, fileID: 10)
        let replaced = makeSupervisor(processID: 222, fileID: 11)
        XCTAssertNotNil(
            LocalModelSupervisorControlPolicy.identityMismatchReason(
                expected: original,
                observed: replaced
            )
        )
    }

    func testSupervisorEnableRequiresDisabledAndFullyStoppedJob() {
        let stopped = makeSupervisor(processID: nil)
        XCTAssertTrue(stopped.canEnable)
        XCTAssertNil(LocalModelSupervisorControlPolicy.enableRefusalReason(supervisor: stopped))

        let staleActive = makeSupervisor(processID: 222, isDisabled: true)
        XCTAssertFalse(staleActive.canEnable)
        XCTAssertNotNil(LocalModelSupervisorControlPolicy.enableRefusalReason(supervisor: staleActive))

        let staleLoaded = makeSupervisor(processID: nil, isLoaded: true, isDisabled: true)
        XCTAssertFalse(staleLoaded.canEnable)
        XCTAssertNotNil(LocalModelSupervisorControlPolicy.enableRefusalReason(supervisor: staleLoaded))
    }

    func testSupervisorClassifierIgnoresLabelPrefixAndSupportsWrapperAndPIDAncestorMatching() {
        XCTAssertEqual(
            LocalModelSupervisorDiscovery.classifySupervisor(
                label: "com.zone.mlx-serve-flash",
                program: "/Users/example/.mlx-serve/bin/mlx-serve",
                arguments: [
                    "/Users/example/.mlx-serve/bin/mlx-serve",
                    "--model", "/Users/example/.mlx-serve/models/Qwen",
                    "--serve", "--port", "11234"
                ]
            ),
            .mlxServe
        )
        XCTAssertEqual(
            LocalModelSupervisorDiscovery.classifySupervisor(
                label: "homebrew.mxcl.ollama",
                program: "/opt/homebrew/opt/ollama/bin/ollama",
                arguments: ["/opt/homebrew/opt/ollama/bin/ollama", "serve"]
            ),
            .ollama
        )
        XCTAssertEqual(
            LocalModelSupervisorDiscovery.classifySupervisor(
                label: "com.example.wrapper-agent",
                program: "/bin/zsh",
                arguments: ["/bin/zsh", "-lc", "exec ~/.mlx-serve/bin/mlx-serve --serve --port 11234"]
            ),
            .mlxServe
        )
        XCTAssertNil(
            LocalModelSupervisorDiscovery.classifySupervisor(
                label: "com.example.custom-service",
                program: "/usr/local/bin/start-custom-llm.sh",
                arguments: []
            )
        )

        let matched = LocalModelSupervisorDiscovery.matchedRuntime(
            forJobPID: 9_001,
            activeRuntimePlatformsByPID: [9_003: .mlxServe],
            parentPIDByPID: [9_003: 9_002, 9_002: 9_001, 9_001: 1]
        )
        XCTAssertEqual(matched?.platform, .mlxServe)
        XCTAssertEqual(matched?.runtimePID, 9_003)

        let wrapperSupervisor = LocalModelSupervisorSnapshot(
            label: "com.example.custom-wrapper",
            domain: "gui/501",
            kind: .userLaunchAgent,
            sourcePath: "/Users/test/Library/LaunchAgents/com.example.custom-wrapper.plist",
            sourceDeviceID: 1,
            sourceFileID: 42,
            programName: "zsh",
            keepAlive: true,
            runAtLoad: true,
            isLoaded: true,
            isDisabled: false,
            processID: 9_001,
            isOwnedByCurrentUser: true,
            platform: .mlxServe,
            managedProcessID: 9_003
        )
        let inventory = LocalModelSupervisorInventory(supervisors: [wrapperSupervisor], commandFailed: false)
        XCTAssertEqual(inventory.byProcessID[9_001]?.label, "com.example.custom-wrapper")
        XCTAssertEqual(inventory.byProcessID[9_003]?.label, "com.example.custom-wrapper")

        let childRuntime = LocalModelRuntimeInstance(
            id: "mlxServe:9003:11234",
            platform: .mlxServe,
            phase: .runningHealthy,
            modelIDs: ["Qwen"],
            defaultModelID: "Qwen",
            process: LocalModelProcessSnapshot(
                pid: 9_003,
                commandName: "mlx-serve",
                executablePath: "/Users/example/.mlx-serve/bin/mlx-serve",
                residentMemoryBytes: nil,
                startedAt: Date(timeIntervalSince1970: 100),
                ownerUserID: UInt32(getuid()),
                parentPID: 9_001
            ),
            supervisor: wrapperSupervisor,
            listeners: [LocalModelListener(host: "127.0.0.1", port: 11_234)],
            exposure: .localOnly,
            localNetworkAddresses: [],
            evidence: [.process, .supervisor, .listener, .platformAPI],
            diagnostic: "healthy"
        )
        XCTAssertNil(LocalModelSupervisorControlPolicy.disableRefusalReason(runtime: childRuntime))
    }

    func testFallbackServiceSourceInspectionRestrictsControlToRegularUserLaunchAgentPlists() throws {
        let tempRoot = FileManager.default.temporaryDirectory
            .appendingPathComponent("CleanNestSupervisorFallback-\(UUID().uuidString)", isDirectory: true)
        let userAgents = tempRoot.appendingPathComponent("Library/LaunchAgents", isDirectory: true)
        let embeddedAgents = tempRoot.appendingPathComponent("Example.app/Contents/Library/LaunchAgents", isDirectory: true)
        try FileManager.default.createDirectory(at: userAgents, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: embeddedAgents, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempRoot) }

        let regularPlist = userAgents.appendingPathComponent("com.example.mlx.plist")
        try Data("{}".utf8).write(to: regularPlist)

        let embeddedPlist = embeddedAgents.appendingPathComponent("com.example.embedded.plist")
        try Data("{}".utf8).write(to: embeddedPlist)

        let symlinkPlist = userAgents.appendingPathComponent("com.example.symlink.plist")
        try FileManager.default.createSymbolicLink(at: symlinkPlist, withDestinationURL: embeddedPlist)

        let uid = UInt32(getuid())

        let regularMeta = LocalModelSupervisorDiscovery.inspectFallbackServiceSource(
            sourcePath: regularPlist.path,
            launchctlType: "LaunchAgent",
            userLaunchAgentsRoot: userAgents,
            currentUserID: uid
        )
        XCTAssertEqual(regularMeta.kind, .userLaunchAgent)
        XCTAssertTrue(regularMeta.isOwnedByCurrentUser)
        XCTAssertNotNil(regularMeta.deviceID)
        XCTAssertNotNil(regularMeta.fileID)

        let symlinkMeta = LocalModelSupervisorDiscovery.inspectFallbackServiceSource(
            sourcePath: symlinkPlist.path,
            launchctlType: "LaunchAgent",
            userLaunchAgentsRoot: userAgents,
            currentUserID: uid
        )
        XCTAssertEqual(symlinkMeta.kind, .launchdUnknown)
        XCTAssertFalse(symlinkMeta.isOwnedByCurrentUser)
        XCTAssertNil(symlinkMeta.deviceID)
        XCTAssertNil(symlinkMeta.fileID)

        let embeddedMeta = LocalModelSupervisorDiscovery.inspectFallbackServiceSource(
            sourcePath: embeddedPlist.path,
            launchctlType: "LaunchAgent",
            userLaunchAgentsRoot: userAgents,
            currentUserID: uid
        )
        XCTAssertEqual(embeddedMeta.kind, .launchdUnknown)
        XCTAssertFalse(embeddedMeta.isOwnedByCurrentUser)
        XCTAssertNil(embeddedMeta.deviceID)
        XCTAssertNil(embeddedMeta.fileID)

        // Symlinked parent directory in ~/Library/LaunchAgents chain must fail closed.
        let symlinkedLibraryParent = tempRoot.appendingPathComponent("SymlinkHome/Library", isDirectory: false)
        try FileManager.default.createDirectory(
            at: symlinkedLibraryParent.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        try FileManager.default.createSymbolicLink(
            at: symlinkedLibraryParent,
            withDestinationURL: tempRoot.appendingPathComponent("Library", isDirectory: true)
        )
        let symlinkedAgentsRoot = symlinkedLibraryParent.appendingPathComponent("LaunchAgents", isDirectory: true)
        let plistThroughSymlinkParent = symlinkedAgentsRoot.appendingPathComponent("com.example.mlx.plist")
        let symlinkParentMeta = LocalModelSupervisorDiscovery.inspectFallbackServiceSource(
            sourcePath: plistThroughSymlinkParent.path,
            launchctlType: "LaunchAgent",
            userLaunchAgentsRoot: symlinkedAgentsRoot,
            currentUserID: uid
        )
        XCTAssertEqual(symlinkParentMeta.kind, .launchdUnknown)
        XCTAssertFalse(symlinkParentMeta.isOwnedByCurrentUser)
        XCTAssertNil(symlinkParentMeta.deviceID)
        XCTAssertNil(symlinkParentMeta.fileID)
    }

    private func makeSupervisor(
        processID: Int32?,
        fileID: UInt64 = 10,
        isLoaded: Bool? = nil,
        isDisabled: Bool? = nil
    ) -> LocalModelSupervisorSnapshot {
        LocalModelSupervisorSnapshot(
            label: "homebrew.mxcl.omlx",
            domain: "gui/501",
            kind: .userLaunchAgent,
            sourcePath: "/Users/test/Library/LaunchAgents/homebrew.mxcl.omlx.plist",
            sourceDeviceID: 1,
            sourceFileID: fileID,
            programName: "omlx",
            keepAlive: true,
            runAtLoad: true,
            isLoaded: isLoaded ?? (processID != nil),
            isDisabled: isDisabled ?? (processID == nil),
            processID: processID,
            isOwnedByCurrentUser: true,
            platform: .omlx
        )
    }
}
