import Foundation
import XCTest
import CleanNestCore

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
        let updatesDir: URL
        let logFile: URL
    }

    private func makeSandbox() throws -> SandboxHarness {
        let fm = FileManager.default
        let root = URL(fileURLWithPath: ProcessInfo.processInfo.environment["TMPDIR"] ?? NSTemporaryDirectory())
            .appendingPathComponent("cleannest-pkg-\(UUID().uuidString)")
        try fm.createDirectory(at: root, withIntermediateDirectories: true)
        addTeardownBlock { try? fm.removeItem(at: root) }
        let app = root.appendingPathComponent("Applications/CleanNest.app")
        let home = root.appendingPathComponent("UserHome")
        let updates = home.appendingPathComponent("Library/Caches/CleanNest/Updates")
        for path in ["bin", "usr/bin", "var/run", "dev", "Applications/CleanNest.app/Contents/MacOS"] {
            try fm.createDirectory(at: root.appendingPathComponent(path), withIntermediateDirectories: true)
        }
        try fm.createDirectory(at: updates, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        let info = ["CFBundleShortVersionString": "0.18.1", "CFBundleVersion": "82"]
        try PropertyListEncoder().encode(info).write(to: app.appendingPathComponent("Contents/Info.plist"))
        let log = root.appendingPathComponent("events.log")
        try Data().write(to: log)
        for tool in ["bin/sh", "bin/rm", "bin/rmdir", "bin/mkdir", "bin/mv", "bin/dd",
                     "usr/bin/awk", "usr/bin/plutil", "usr/bin/mktemp", "usr/bin/env"] {
            try fm.createSymbolicLink(atPath: root.appendingPathComponent(tool).path,
                                      withDestinationPath: "/" + tool)
        }
        // No fallbacks to live process, login, session, network or GUI tools.
        let stub = #"""
        #!/bin/sh
        set -eu
        cd "$CLEANNEST_TEST_ROOT"
        case "${0##*/}" in
            stat)
                if [ "$3" = "$PWD/dev/console" ]; then
                    echo "${CONSOLE:-501 desktop}"
                elif [ "$3" != "${3#"$PWD/UserHome/"}" ]; then
                    /usr/bin/stat "$@" | /usr/bin/sed "s/^$(/usr/bin/id -u):/501:/"
                else
                    exec /usr/bin/stat "$@"
                fi ;;
            id) echo 501 ;;
            dscl) echo "NFSHomeDirectory: $PWD/UserHome" ;;
            date) echo 1800000100 ;;
            pgrep)
                [ "$*" = "-x -u 501 CleanNest" ] || exit 2
                [ -s ps.txt ] || exit 1
                /usr/bin/awk '$2 == 501 { print $1 }' ps.txt ;;
            ps)
                /usr/bin/awk -v pid="$3" '$1 == pid { sub(/^[0-9]+ [0-9]+ /, ""); print }' ps.txt ;;
            kill)
                echo "KILL $*" >> events.log
                case "$1" in
                    -0) [ ! -e "exited.$2" ] ;;
                    -TERM)
                        [ -e sticky_term ] || echo "$2" > exiting ;;
                    -KILL)
                        : > "exited.$2" ;;
                    *) exit 99 ;;
                esac ;;
            sleep)
                echo WAIT >> events.log
                if [ -e exiting ]; then /bin/mv exiting "exited.$(/bin/cat exiting)"; fi ;;
            launchctl)
                echo "LAUNCHCTL $1 $2" >> events.log
                case "$1 $2" in
                    "print system/com.zone.cleannest.thermal-helper")
                        [ -e thermal_running.txt ] || exit 1
                        echo "    pid = 7777" ;;
                    "kill SIGTERM")
                        echo "LAUNCHCTL $*" >> events.log
                        [ -e sticky_helper ] || /bin/rm -f thermal_running.txt ;;
                    "print gui/501") [ ! -e no_gui ] ;;
                    "asuser 501") shift 2; exec "$@" ;;
                    *) exit 1 ;;
                esac ;;
            su)
                [ "$1" = -m ] && [ "$2" = desktop ] && [ "$3" = -c ] && [ "$5" = _ ] || exit 1
                shift 5
                export HOME="$PWD/UserHome"
                echo "SU desktop $1" >> events.log
                exec "$@" ;;
            osascript)
                if [ "$1" = -l ] && [ "$2" = JavaScript ] && [ "$3" = -e ]; then
                    case "$4" in *NSRunningApplication*app.terminate*) ;; *) exit 1 ;; esac
                    echo "QUIT $5" >> events.log
                    if [ ! -e sticky ] && [ ! -e sticky_jxa ]; then
                        echo "$5" > exiting
                    fi
                elif [ "$1" = -e ]; then
                    echo "NOTIFY $3" >> events.log
                else
                    exit 1
                fi ;;
            open) echo "OPEN $*" >> events.log ;;
            *) exit 127 ;;
        esac
        """#
        for name in ["usr/bin/stat", "usr/bin/id", "usr/bin/dscl", "usr/bin/pgrep", "bin/ps", "bin/kill",
                     "bin/sleep", "bin/launchctl", "usr/bin/su", "usr/bin/open", "usr/bin/osascript", "bin/date"] {
            let url = root.appendingPathComponent(name)
            try stub.write(to: url, atomically: true, encoding: .utf8)
            try fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: url.path)
        }
        return SandboxHarness(root: root, stateDir: root.appendingPathComponent("var/run/com.zone.cleannest.pkg-upgrade"),
                              appBundle: app, appExecPath: app.appendingPathComponent("Contents/MacOS/CleanNest").path,
                              updatesDir: updates, logFile: log)
    }

    @discardableResult
    private func runScript(
        _ scriptURL: URL,
        harness: SandboxHarness,
        extraEnv: [String: String] = [:]
    ) throws -> (status: Int32, stderr: String) {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/sh")
        process.arguments = [scriptURL.path, "fixture.pkg", "/Applications", "/"]
        process.environment = [
            "CLEANNEST_PKG_TEST_SANDBOX": "1", "CLEANNEST_TEST_ROOT": harness.root.path
        ].merging(extraEnv) { _, new in new }
        let pipe = Pipe()
        process.standardError = pipe
        try process.run()
        let errData = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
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
        let uid = 501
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
        XCTAssertTrue(events.contains("QUIT 4100"), events)
        XCTAssertTrue(events.contains("KILL -0 4100\nWAIT\nKILL -0 4100"), events)
        XCTAssertTrue(events.contains("LAUNCHCTL asuser 501\nSU desktop "), events)
        XCTAssertFalse(events.contains("SUDO "), events)
        XCTAssertFalse(events.contains("KILL -TERM"), events)
        XCTAssertFalse(events.contains("4200"), "Must not touch non-/Applications process: \(events)")
        XCTAssertTrue(events.contains("LAUNCHCTL kill SIGTERM system/com.zone.cleannest.thermal-helper"), events)
        XCTAssertTrue(events.contains("OPEN -a \(harness.appBundle.path)\n"), events)
        XCTAssertFalse(events.contains("--menubar-only"), events)
        XCTAssertFalse(FileManager.default.fileExists(atPath: harness.stateDir.path))
    }

    // MARK: - Scenario 2: Menu Bar Only Mode Upgrade

    func testMenuBarOnlyUpgradePreservesMenuBarOnlyArgument() throws {
        let harness = try makeSandbox()
        let uid = 501
        try """
        5100 \(uid) \(harness.appExecPath) --menubar-only
        """.write(to: harness.root.appendingPathComponent("ps.txt"), atomically: true, encoding: .utf8)

        XCTAssertEqual(try runScript(preinstallURL, harness: harness).status, 0)
        XCTAssertEqual(try runScript(postinstallURL, harness: harness).status, 0)

        let events = try readEvents(harness)
        XCTAssertTrue(events.contains("QUIT 5100"), events)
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

    private func running(_ sandbox: SandboxHarness, menu: Bool = false) throws {
        let suffix = menu ? " --menubar-only" : ""
        try "6200 501 \(sandbox.appExecPath)\(suffix)\n".write(
            to: sandbox.root.appendingPathComponent("ps.txt"), atomically: true, encoding: .utf8
        )
    }

    func testBrewUpgradeWaitsForCallerQuitAndRestoresWithoutAnotherQuit() throws {
        let sandbox = try makeSandbox()
        try running(sandbox, menu: true)
        try Data("6200".utf8).write(to: sandbox.root.appendingPathComponent("exiting"))
        for script in [preinstallURL, postinstallURL] {
            let result = try runScript(script, harness: sandbox, extraEnv: ["COMMAND_LINE_INSTALL": "1"])
            XCTAssertEqual(result.status, 0, result.stderr)
        }
        let events = try readEvents(sandbox)
        XCTAssertFalse(events.contains("QUIT "), events)
        XCTAssertTrue(events.contains("WAIT"), events)
        XCTAssertTrue(events.contains("OPEN -a \(sandbox.appBundle.path) --args --menubar-only"), events)
    }

    func testQuitVetoAndTimeoutAbortBeforeReplacement() throws {
        let sandbox = try makeSandbox()
        try running(sandbox)
        try Data().write(to: sandbox.root.appendingPathComponent("sticky"))
        try Data().write(to: sandbox.root.appendingPathComponent("sticky_term"))
        let result = try runScript(preinstallURL, harness: sandbox)
        XCTAssertNotEqual(result.status, 0)
        XCTAssertTrue(result.stderr.contains("timeout"))
        let events = try readEvents(sandbox)
        XCTAssertTrue(events.contains("KILL -TERM 6200"), events)
        XCTAssertFalse(events.contains("KILL -KILL"), "Direct install without relaunch-intent must never SIGKILL: \(events)")
        XCTAssertFalse(FileManager.default.fileExists(atPath: sandbox.stateDir.appendingPathComponent("state").path))
    }

    func testModalSheetBlockedAppKitQuitEscalatesToSIGTERMAndExitsGracefully() throws {
        let sandbox = try makeSandbox()
        try running(sandbox)
        // Simulate v0.18.1 blocked by UpdateCheckView modal sheet on AppKit quit,
        // while responding cleanly to kernel-level SIGTERM.
        try Data().write(to: sandbox.root.appendingPathComponent("sticky_jxa"))
        let pre = try runScript(preinstallURL, harness: sandbox)
        XCTAssertEqual(pre.status, 0, pre.stderr)
        XCTAssertTrue(pre.stderr.contains("escalating to SIGTERM"), pre.stderr)
        let post = try runScript(postinstallURL, harness: sandbox)
        XCTAssertEqual(post.status, 0, post.stderr)

        let events = try readEvents(sandbox)
        XCTAssertTrue(events.contains("QUIT 6200"), events)
        XCTAssertTrue(events.contains("KILL -TERM 6200"), events)
        XCTAssertFalse(events.contains("KILL -KILL"), events)
        XCTAssertTrue(events.contains("OPEN -a \(sandbox.appBundle.path)\n"), events)
    }

    func testLegacyV0190RelaunchIntentBlockedOnSIGTERMEscalatesToTargetedSIGKILL() throws {
        let sandbox = try makeSandbox()
        try running(sandbox)
        try writeBeacon("""
        {"schemaVersion":1,"targetVersion":"0.18.1","targetBuild":"82","createdAtEpoch":1800000000,"ttlSeconds":1800,"launchMode":"window","sourcePID":6200}
        """, in: sandbox)
        try Data().write(to: sandbox.root.appendingPathComponent("sticky_jxa"))
        try Data().write(to: sandbox.root.appendingPathComponent("sticky_term"))

        let pre = try runScript(preinstallURL, harness: sandbox)
        XCTAssertEqual(pre.status, 0, pre.stderr)
        XCTAssertTrue(pre.stderr.contains("sending SIGKILL"), pre.stderr)
        let post = try runScript(postinstallURL, harness: sandbox)
        XCTAssertEqual(post.status, 0, post.stderr)

        let events = try readEvents(sandbox)
        XCTAssertTrue(events.contains("KILL -TERM 6200"), events)
        XCTAssertTrue(events.contains("KILL -KILL 6200"), events)
        XCTAssertTrue(events.contains("OPEN -a \(sandbox.appBundle.path)\n"), events)
    }

    func testActiveWriteOperationLockBlocksPreinstallWithoutSendingSIGTERM() throws {
        let sandbox = try makeSandbox()
        try running(sandbox)
        let lockURL = sandbox.updatesDir.appendingPathComponent("active-write-lock.json")
        try """
        {"schemaVersion":1,"pid":6200,"createdAtEpoch":1800000000,"ttlSeconds":900,"operationSummary":"清理与执行"}
        """.write(to: lockURL, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: lockURL.path)

        let pre = try runScript(preinstallURL, harness: sandbox)
        XCTAssertNotEqual(pre.status, 0)
        XCTAssertTrue(pre.stderr.contains("Active write operation lock detected"), pre.stderr)
        XCTAssertTrue(pre.stderr.contains("清理与执行"), pre.stderr)
        let events = try readEvents(sandbox)
        XCTAssertFalse(events.contains("QUIT 6200"), events)
        XCTAssertFalse(events.contains("KILL -TERM"), events)
        XCTAssertFalse(events.contains("KILL -KILL"), events)
    }

    func testNoGUIOrUnsuitableConsoleNeverQuitsOrOpens() throws {
        for console in ["0 root", "501 loginwindow", "500 setup", "501 root", "501 desktop"] {
            let sandbox = try makeSandbox()
            try running(sandbox)
            if console == "501 desktop" { try Data().write(to: sandbox.root.appendingPathComponent("no_gui")) }
            for script in [preinstallURL, postinstallURL] {
                let result = try runScript(script, harness: sandbox, extraEnv: ["CONSOLE": console])
                XCTAssertEqual(result.status, 0, result.stderr)
            }
            let events = try readEvents(sandbox)
            XCTAssertFalse(events.contains("QUIT ") || events.contains("OPEN "), events)
        }
    }

    func testThermalHelperRefreshEvenWithoutDesktop() throws {
        let sandbox = try makeSandbox()
        try Data().write(to: sandbox.root.appendingPathComponent("thermal_running.txt"))
        XCTAssertEqual(try runScript(postinstallURL, harness: sandbox, extraEnv: ["CONSOLE": "0 root"]).status, 0)
        let events = try readEvents(sandbox)
        XCTAssertTrue(events.contains("LAUNCHCTL kill SIGTERM system/com.zone.cleannest.thermal-helper"))
        XCTAssertFalse(events.contains("OPEN "))
    }

    func testMalformedMismatchedAndFutureBeaconsAreNotAuthority() throws {
        let sandbox = try makeSandbox()
        let valid = #"{"schemaVersion":1,"targetVersion":"0.18.1","targetBuild":"82","createdAtEpoch":1800000000,"ttlSeconds":1800,"launchMode":"window","sourcePID":999}"#
        for json in ["{bad}", "{}", valid.replacingOccurrences(of: "82", with: "83"),
                     valid.replacingOccurrences(of: "0.18.1", with: "0.18.2"),
                     valid.replacingOccurrences(of: "1800000000", with: "1800000101"),
                     valid.replacingOccurrences(of: "window", with: "invalid"),
                     valid.replacingOccurrences(of: "999", with: "0")] {
            try writeBeacon(json, in: sandbox)
            XCTAssertEqual(try runScript(postinstallURL, harness: sandbox).status, 0)
            XCTAssertFalse(try readEvents(sandbox).contains("OPEN "), json)
        }
    }

    func testLegacyVersionOnlyBeaconWithNoOldPID() throws {
        let sandbox = try makeSandbox()
        try writeBeacon(#"{"schemaVersion":1,"targetVersion":"0.18.1","createdAtEpoch":1800000000,"ttlSeconds":1800,"launchMode":"window","sourcePID":1}"#, in: sandbox)
        XCTAssertEqual(try runScript(postinstallURL, harness: sandbox).status, 0)
        XCTAssertTrue(try readEvents(sandbox).contains("OPEN -a \(sandbox.appBundle.path)\n"))
    }

    func testPrivateStateModeAndReappearingPIDPreventsLaunch() throws {
        let sandbox = try makeSandbox()
        try running(sandbox)
        XCTAssertEqual(try runScript(preinstallURL, harness: sandbox).status, 0)
        let fm = FileManager.default
        let state = sandbox.stateDir.appendingPathComponent("state")
        XCTAssertEqual(try fm.attributesOfItem(atPath: state.path)[.posixPermissions] as? Int, 0o600)
        XCTAssertEqual(try fm.attributesOfItem(atPath: sandbox.stateDir.path)[.posixPermissions] as? Int, 0o700)
        try fm.removeItem(at: sandbox.root.appendingPathComponent("exited.6200"))
        XCTAssertEqual(try runScript(postinstallURL, harness: sandbox).status, 0)
        XCTAssertFalse(try readEvents(sandbox).contains("OPEN "))
    }

    func testSwiftBeaconFromMenuSessionOverridesTemporaryUpdateWindow() throws {
        let sandbox = try makeSandbox()
        try running(sandbox)
        let cache = try AppUpdateCacheDirectory(sandbox.updatesDir)
        try cache.writeRelaunchIntent(.init(targetVersion: "0.18.1", targetBuild: "82",
                                            createdAtEpoch: 1800000000, launchMode: .menubarOnly))
        for script in [preinstallURL, postinstallURL] {
            let result = try runScript(script, harness: sandbox)
            XCTAssertEqual(result.status, 0, result.stderr)
        }
        let events = try readEvents(sandbox)
        XCTAssertTrue(events.contains("OPEN -a \(sandbox.appBundle.path) --args --menubar-only"), events)
        XCTAssertNil(cache.readRelaunchIntent())
    }

    func testDoNotReconnectToThermalHelperThatFailedToExit() throws {
        let sandbox = try makeSandbox()
        try running(sandbox)
        for file in ["thermal_running.txt", "sticky_helper"] {
            try Data().write(to: sandbox.root.appendingPathComponent(file))
        }
        XCTAssertEqual(try runScript(preinstallURL, harness: sandbox).status, 0)
        XCTAssertEqual(try runScript(postinstallURL, harness: sandbox).status, 0)
        let events = try readEvents(sandbox)
        XCTAssertTrue(events.contains("LAUNCHCTL kill SIGTERM system/com.zone.cleannest.thermal-helper"))
        XCTAssertFalse(events.contains("OPEN "))
    }

    // Exercise the real Swift writer together with the unmodified shell reader.
    private func seedMenuIntent(_ sandbox: SandboxHarness, age: Int64 = 100) throws -> URL {
        let cache = try AppUpdateCacheDirectory(sandbox.updatesDir)
        try cache.writeRelaunchIntent(.init(
            targetVersion: "0.18.1", targetBuild: "82", createdAtEpoch: 1_800_000_100 - age,
            launchMode: .menubarOnly
        ))
        return cache.relaunchIntentURL
    }

    private func assertIgnoredIntent(_ sandbox: SandboxHarness, _ intent: URL) throws {
        let before = try Data(contentsOf: intent)
        XCTAssertEqual(try runScript(postinstallURL, harness: sandbox).status, 0)
        XCTAssertFalse(try readEvents(sandbox).contains("OPEN "))
        XCTAssertEqual(try Data(contentsOf: intent), before)
    }

    func testBeaconExpiresExactlyAtSwiftTTLBoundary() throws {
        let sandbox = try makeSandbox()
        let ttl = Int64(AppUpdateRelaunchIntent.maximumTTLSeconds)
        try assertIgnoredIntent(sandbox, seedMenuIntent(sandbox, age: ttl))
        let valid = try seedMenuIntent(sandbox, age: ttl - 1)
        XCTAssertEqual(try runScript(postinstallURL, harness: sandbox).status, 0)
        XCTAssertTrue(try readEvents(sandbox).contains("OPEN -a \(sandbox.appBundle.path) --args --menubar-only"))
        XCTAssertFalse(FileManager.default.fileExists(atPath: valid.path))
    }

    func testPostinstallDoesNotReplayConsumedMenuIntent() throws {
        let sandbox = try makeSandbox()
        _ = try seedMenuIntent(sandbox)
        for _ in 0..<2 {
            XCTAssertEqual(try runScript(postinstallURL, harness: sandbox).status, 0)
        }
        let launches = try readEvents(sandbox).split(separator: "\n").filter { $0.hasPrefix("OPEN ") }
        XCTAssertEqual(launches.map(String.init), ["OPEN -a \(sandbox.appBundle.path) --args --menubar-only"])
    }

    func testMismatchedBeaconRetainsOldWindowMode() throws {
        let sandbox = try makeSandbox()
        try running(sandbox)
        let cache = try AppUpdateCacheDirectory(sandbox.updatesDir)
        let later = AppUpdateRelaunchIntent(targetVersion: "0.18.1", targetBuild: "83",
                                            createdAtEpoch: 1_800_000_000, launchMode: .menubarOnly)
        try cache.writeRelaunchIntent(later)
        XCTAssertEqual(try runScript(preinstallURL, harness: sandbox).status, 0)
        XCTAssertEqual(try runScript(postinstallURL, harness: sandbox).status, 0)
        XCTAssertTrue(try readEvents(sandbox).contains("OPEN -a \(sandbox.appBundle.path)\n"))
        XCTAssertEqual(cache.readRelaunchIntent(), later)
    }

    func testPostinstallLeavesSharedBeaconUntouched() throws {
        let sandbox = try makeSandbox()
        let intent = try seedMenuIntent(sandbox)
        try FileManager.default.linkItem(at: intent, to: sandbox.root.appendingPathComponent("other.json"))
        try assertIgnoredIntent(sandbox, intent)
    }

    func testPostinstallRequiresPrivateBeaconAndUpdatesDirectory() throws {
        for directory in [false, true] {
            let sandbox = try makeSandbox()
            let intent = try seedMenuIntent(sandbox)
            try FileManager.default.setAttributes([.posixPermissions: directory ? 0o755 : 0o644],
                ofItemAtPath: directory ? sandbox.updatesDir.path : intent.path)
            try assertIgnoredIntent(sandbox, intent)
        }
    }

    func testConsoleSwitchAfterQuitDoesNotRestorePreviousUsersSession() throws {
        let sandbox = try makeSandbox()
        try running(sandbox)
        XCTAssertEqual(try runScript(preinstallURL, harness: sandbox).status, 0)
        XCTAssertEqual(try runScript(postinstallURL, harness: sandbox, extraEnv: ["CONSOLE": "501 another"]).status, 0)
        let events = try readEvents(sandbox)
        XCTAssertTrue(events.contains("QUIT 6200"))
        XCTAssertFalse(events.contains("OPEN "))
        XCTAssertFalse(FileManager.default.fileExists(atPath: sandbox.stateDir.path))
    }

    func testSimilarExecutableAndOtherAccountAreNotUpgradeTargets() throws {
        let sandbox = try makeSandbox()
        let rows = """
        6111 501 \(sandbox.appExecPath)Preview
        6222 502 \(sandbox.appExecPath) --menubar-only
        """
        try Data(rows.utf8).write(to: sandbox.root.appendingPathComponent("ps.txt"))
        XCTAssertEqual(try runScript(preinstallURL, harness: sandbox).status, 0)
        XCTAssertEqual(try runScript(postinstallURL, harness: sandbox).status, 0)
        let events = try readEvents(sandbox)
        for event in ["QUIT ", "KILL ", "OPEN "] { XCTAssertFalse(events.contains(event), events) }
    }
}
