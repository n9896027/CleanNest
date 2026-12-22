import Foundation
import XCTest

final class InstallerScriptsSandboxTests: XCTestCase {
    private var repoRoot: URL {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
    }

    private var preinstallURL: URL {
        repoRoot.appendingPathComponent("scripts/installer/scripts/preinstall")
    }

    private var postinstallURL: URL {
        repoRoot.appendingPathComponent("scripts/installer/scripts/postinstall")
    }

    private var componentPlistURL: URL {
        repoRoot.appendingPathComponent("scripts/installer/component.plist")
    }

    private struct SandboxHarness {
        let root: URL
        let stateDir: URL
        let appBundle: URL
        let appExecPath: String
        let userHome: URL
        let updatesDir: URL
        let binDir: URL
        let logFile: URL
        let psStub: URL
        let killStub: URL
        let launchctlStub: URL
        let sudoStub: URL
        let openStub: URL
        let sleepStub: URL
    }

    private func makeSandbox() throws -> SandboxHarness {
        let root = URL(fileURLWithPath: NSTemporaryDirectory(), isDirectory: true)
            .appendingPathComponent("cleannest-pkg-script-test-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        addTeardownBlock {
            try? FileManager.default.removeItem(at: root)
        }

        let stateDir = root.appendingPathComponent("state", isDirectory: true)
        let appBundle = root.appendingPathComponent("CleanNest.app", isDirectory: true)
        try FileManager.default.createDirectory(
            at: appBundle.appendingPathComponent("Contents/MacOS", isDirectory: true),
            withIntermediateDirectories: true
        )
        let appExecPath = appBundle.appendingPathComponent("Contents/MacOS/CleanNest").path
        let userHome = root.appendingPathComponent("UserHome", isDirectory: true)
        let updatesDir = userHome.appendingPathComponent("Library/Caches/CleanNest/Updates", isDirectory: true)
        try FileManager.default.createDirectory(at: updatesDir, withIntermediateDirectories: true)
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: updatesDir.path)

        let binDir = root.appendingPathComponent("bin", isDirectory: true)
        try FileManager.default.createDirectory(at: binDir, withIntermediateDirectories: true)
        let logFile = root.appendingPathComponent("events.log")
        try Data().write(to: logFile)

        func writeStub(_ name: String, _ content: String) throws -> URL {
            let url = binDir.appendingPathComponent(name)
            try content.write(to: url, atomically: true, encoding: .utf8)
            try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: url.path)
            return url
        }

        let psStub = try writeStub("ps", """
        #!/bin/sh
        if [ -f "\(root.path)/ps.txt" ]; then
            /bin/cat "\(root.path)/ps.txt"
        fi
        """)

        let killStub = try writeStub("kill", """
        #!/bin/sh
        printf 'KILL %s\n' "$*" >> "\(logFile.path)"
        if [ "$1" = "-TERM" ]; then
            printf '%s\n' "$2" >> "\(root.path)/terminated_pids.txt"
            exit 0
        fi
        if [ "$1" = "-0" ]; then
            if [ -f "\(root.path)/terminated_pids.txt" ] && /usr/bin/grep -Fxq "$2" "\(root.path)/terminated_pids.txt"; then
                exit 1
            fi
            if [ -f "\(root.path)/sticky_pids.txt" ] && /usr/bin/grep -Fxq "$2" "\(root.path)/sticky_pids.txt"; then
                exit 0
            fi
            exit 1
        fi
        exit 0
        """)

        let launchctlStub = try writeStub("launchctl", """
        #!/bin/sh
        printf 'LAUNCHCTL %s\n' "$*" >> "\(logFile.path)"
        if [ "$1" = "print" ] && [ "$2" = "system/com.zone.cleannest.thermal-helper" ]; then
            if [ -f "\(root.path)/thermal_running.txt" ] && [ ! -f "\(root.path)/thermal_killed.txt" ]; then
                printf '    pid = 7777\n'
                exit 0
            fi
            exit 1
        fi
        if [ "$1" = "kill" ] && [ "$2" = "SIGTERM" ] && [ "$3" = "system/com.zone.cleannest.thermal-helper" ]; then
            : > "\(root.path)/thermal_killed.txt"
            exit 0
        fi
        if [ "$1" = "print" ]; then
            case "$2" in
                gui/*) exit 0 ;;
            esac
        fi
        if [ "$1" = "asuser" ]; then
            shift 2
            exec "$@"
        fi
        exit 0
        """)

        let sudoStub = try writeStub("sudo", """
        #!/bin/sh
        printf 'SUDO %s\n' "$*" >> "\(logFile.path)"
        while [ $# -gt 0 ]; do
            case "$1" in
                -n) shift ;;
                -u) shift 2 ;;
                *) break ;;
            esac
        done
        exec "$@"
        """)

        let openStub = try writeStub("open", """
        #!/bin/sh
        printf 'OPEN %s\n' "$*" >> "\(logFile.path)"
        exit 0
        """)

        let sleepStub = try writeStub("sleep", """
        #!/bin/sh
        exit 0
        """)

        return SandboxHarness(
            root: root,
            stateDir: stateDir,
            appBundle: appBundle,
            appExecPath: appExecPath,
            userHome: userHome,
            updatesDir: updatesDir,
            binDir: binDir,
            logFile: logFile,
            psStub: psStub,
            killStub: killStub,
            launchctlStub: launchctlStub,
            sudoStub: sudoStub,
            openStub: openStub,
            sleepStub: sleepStub
        )
    }

    @discardableResult
    private func runScript(
        _ scriptURL: URL,
        harness: SandboxHarness,
        extraEnv: [String: String] = [:]
    ) throws -> (status: Int32, stderr: String) {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/sh")
        process.arguments = [scriptURL.path]

        let currentUID = getuid()
        let currentUser = NSUserName()
        var env: [String: String] = [
            "PATH": "/usr/bin:/bin:/usr/sbin:/sbin",
            "CLEANNEST_PKG_TEST_SANDBOX": "1",
            "CLEANNEST_TEST_APP_BUNDLE": harness.appBundle.path,
            "CLEANNEST_TEST_APP_EXEC": harness.appExecPath,
            "CLEANNEST_TEST_STATE_DIR": harness.stateDir.path,
            "CLEANNEST_TEST_USER_HOME": harness.userHome.path,
            "CLEANNEST_TEST_CONSOLE_INFO": "\(currentUID) \(currentUser)",
            "CLEANNEST_TEST_PS": harness.psStub.path,
            "CLEANNEST_TEST_KILL": harness.killStub.path,
            "CLEANNEST_TEST_LAUNCHCTL": harness.launchctlStub.path,
            "CLEANNEST_TEST_SUDO": harness.sudoStub.path,
            "CLEANNEST_TEST_OPEN": harness.openStub.path,
            "CLEANNEST_TEST_SLEEP": harness.sleepStub.path,
            "CLEANNEST_TEST_NOW_EPOCH": "1800000100"
        ]
        for (k, v) in extraEnv {
            env[k] = v
        }
        process.environment = env

        let stderrPipe = Pipe()
        process.standardError = stderrPipe
        try process.run()
        process.waitUntilExit()
        let errData = stderrPipe.fileHandleForReading.readDataToEndOfFile()
        return (process.terminationStatus, String(decoding: errData, as: UTF8.self))
    }

    private func writeBeacon(_ json: String, in harness: SandboxHarness) throws {
        let beaconURL = harness.updatesDir.appendingPathComponent("relaunch-intent.json")
        try json.write(to: beaconURL, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: beaconURL.path)
    }

    private func readEvents(_ harness: SandboxHarness) throws -> String {
        try String(contentsOf: harness.logFile, encoding: .utf8)
    }

    // MARK: - Syntax, Permissions & Component Plist Verification

    func testScriptsSyntaxPermissionsAndComponentPlistInvariants() throws {
        for script in [preinstallURL, postinstallURL] {
            let attrs = try FileManager.default.attributesOfItem(atPath: script.path)
            let perms = (attrs[.posixPermissions] as? NSNumber)?.intValue ?? 0
            XCTAssertEqual(perms & 0o777, 0o755, "Script must be 0755: \(script.lastPathComponent)")

            let check = Process()
            check.executableURL = URL(fileURLWithPath: "/bin/sh")
            check.arguments = ["-n", script.path]
            try check.run()
            check.waitUntilExit()
            XCTAssertEqual(check.terminationStatus, 0, "Syntax check failed for \(script.lastPathComponent)")
        }

        let plistData = try Data(contentsOf: componentPlistURL)
        let array = try XCTUnwrap(
            try PropertyListSerialization.propertyList(from: plistData, format: nil) as? [[String: Any]]
        )
        XCTAssertEqual(array.count, 1)
        XCTAssertEqual(array[0]["BundleIsRelocatable"] as? Bool, false)
        XCTAssertEqual(array[0]["BundleHasStrictIdentifier"] as? Bool, true)
        XCTAssertEqual(array[0]["BundleOverwriteAction"] as? String, "upgrade")
        XCTAssertEqual(array[0]["RootRelativeBundlePath"] as? String, "CleanNest.app")
    }

    // MARK: - Scenario 1: GUI Window Mode Upgrade + Thermal Helper Refresh + Ignore Non-Applications Process

    func testWindowModeUpgradeStopsExactProcessRefreshesThermalHelperAndRelaunchesWindow() throws {
        let harness = try makeSandbox()
        let uid = getuid()
        try """
        4100 \(uid) \(harness.appExecPath)
        4200 \(uid) /tmp/dev-build/CleanNest.app/Contents/MacOS/CleanNest
        """.write(to: harness.root.appendingPathComponent("ps.txt"), atomically: true, encoding: .utf8)
        try "running".write(to: harness.root.appendingPathComponent("thermal_running.txt"), atomically: true, encoding: .utf8)

        let pre = try runScript(preinstallURL, harness: harness)
        XCTAssertEqual(pre.status, 0, pre.stderr)

        let post = try runScript(postinstallURL, harness: harness)
        XCTAssertEqual(post.status, 0, post.stderr)

        let events = try readEvents(harness)
        XCTAssertTrue(events.contains("KILL -TERM 4100"), events)
        XCTAssertFalse(events.contains("4200"), "Must not touch non-/Applications process: \(events)")
        XCTAssertTrue(events.contains("LAUNCHCTL kill SIGTERM system/com.zone.cleannest.thermal-helper"), events)
        XCTAssertTrue(events.contains("OPEN -a \(harness.appBundle.path)\n"), events)
        XCTAssertFalse(events.contains("--menubar-only"), events)
        XCTAssertFalse(FileManager.default.fileExists(atPath: harness.stateDir.path))
    }

    // MARK: - Scenario 2: Menu Bar Only Mode Upgrade

    func testMenuBarOnlyUpgradePreservesMenuBarOnlyArgument() throws {
        let harness = try makeSandbox()
        let uid = getuid()
        try """
        5100 \(uid) \(harness.appExecPath) --menubar-only
        """.write(to: harness.root.appendingPathComponent("ps.txt"), atomically: true, encoding: .utf8)

        XCTAssertEqual(try runScript(preinstallURL, harness: harness).status, 0)
        XCTAssertEqual(try runScript(postinstallURL, harness: harness).status, 0)

        let events = try readEvents(harness)
        XCTAssertTrue(events.contains("KILL -TERM 5100"), events)
        XCTAssertTrue(events.contains("OPEN -a \(harness.appBundle.path) --args --menubar-only"), events)
    }

    // MARK: - Scenario 3: First-Time / CLI Silent Install Must Not Pop GUI

    func testSilentCommandLineInstallWithoutRunningAppOrBeaconDoesNotLaunchGUI() throws {
        let harness = try makeSandbox()
        XCTAssertEqual(
            try runScript(preinstallURL, harness: harness, extraEnv: ["COMMAND_LINE_INSTALL": "1"]).status,
            0
        )
        XCTAssertEqual(
            try runScript(postinstallURL, harness: harness, extraEnv: ["COMMAND_LINE_INSTALL": "1"]).status,
            0
        )

        let events = try readEvents(harness)
        XCTAssertFalse(events.contains("OPEN "), "CLI silent install must never open GUI: \(events)")
    }

    // MARK: - Scenario 4: Valid Relaunch Intent Beacon (Even If App Closed Early)

    func testValidRelaunchIntentBeaconRestoresRequestedModeAndConsumesBeacon() throws {
        let harness = try makeSandbox()
        try writeBeacon("""
        {"schemaVersion":1,"targetVersion":"0.18.1","targetBuild":"82","createdAtEpoch":1800000000,"ttlSeconds":1800,"launchMode":"menubarOnly","sourcePID":999}
        """, in: harness)

        XCTAssertEqual(try runScript(preinstallURL, harness: harness).status, 0)
        XCTAssertEqual(try runScript(postinstallURL, harness: harness).status, 0)

        let events = try readEvents(harness)
        XCTAssertTrue(events.contains("OPEN -a \(harness.appBundle.path) --args --menubar-only"), events)
        XCTAssertFalse(
            FileManager.default.fileExists(atPath: harness.updatesDir.appendingPathComponent("relaunch-intent.json").path),
            "Valid beacon should be consumed after relaunch decision"
        )
    }

    // MARK: - Scenario 5: Expired Beacon Must Not Relaunch

    func testExpiredRelaunchIntentBeaconDoesNotRelaunch() throws {
        let harness = try makeSandbox()
        try writeBeacon("""
        {"schemaVersion":1,"targetVersion":"0.18.1","targetBuild":"82","createdAtEpoch":1799990000,"ttlSeconds":1800,"launchMode":"window","sourcePID":999}
        """, in: harness)

        XCTAssertEqual(try runScript(preinstallURL, harness: harness).status, 0)
        XCTAssertEqual(try runScript(postinstallURL, harness: harness).status, 0)

        let events = try readEvents(harness)
        XCTAssertFalse(events.contains("OPEN "), "Expired beacon must not launch app: \(events)")
    }

    // MARK: - Scenario 6: Symlink Beacon Must Be Rejected Without Relaunch

    func testSymlinkRelaunchIntentBeaconIsRejected() throws {
        let harness = try makeSandbox()
        let decoy = harness.root.appendingPathComponent("decoy-intent.json")
        try """
        {"schemaVersion":1,"targetVersion":"0.18.1","targetBuild":"82","createdAtEpoch":1800000000,"ttlSeconds":1800,"launchMode":"window","sourcePID":999}
        """.write(to: decoy, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: decoy.path)
        try FileManager.default.createSymbolicLink(
            at: harness.updatesDir.appendingPathComponent("relaunch-intent.json"),
            withDestinationURL: decoy
        )

        XCTAssertEqual(try runScript(preinstallURL, harness: harness).status, 0)
        XCTAssertEqual(try runScript(postinstallURL, harness: harness).status, 0)

        let events = try readEvents(harness)
        XCTAssertFalse(events.contains("OPEN "), "Symlink beacon must be rejected: \(events)")
        XCTAssertTrue(FileManager.default.fileExists(atPath: decoy.path))
    }
}
