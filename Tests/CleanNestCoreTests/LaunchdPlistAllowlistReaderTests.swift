import Darwin
import Foundation
import os
import XCTest
@testable import CleanNestCore

final class LaunchdPlistAllowlistReaderTests: XCTestCase {
    private let canarySecret = "CANARY_SECRET_DO_NOT_MATERIALIZE_9f3a"
    private let canaryEnvKey = "CANARY_KEY_NAME_9f3a"
    private let canaryArg1 = "--secret=CANARY_ARG1_9f3a"

    private var tempRoot: URL!

    override func setUpWithError() throws {
        try super.setUpWithError()
        tempRoot = FileManager.default.temporaryDirectory
            .appendingPathComponent("CleanNest-PlistAllowlist-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempRoot, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        #if DEBUG
        LaunchdPlistAllowlistReader.materializationObserver = nil
        #endif
        if let tempRoot {
            try? FileManager.default.removeItem(at: tempRoot)
        }
        try super.tearDownWithError()
    }

    private func writeTempFile(named name: String, data: Data) throws -> URL {
        let url = tempRoot.appendingPathComponent(name)
        try data.write(to: url, options: .atomic)
        return url
    }

    // MARK: - 1. Mandatory Zero-Materialization Canary Tests

    func testXMLAndBinaryPlistsNeverMaterializeEnvironmentVariablesOrSkippedArguments() throws {
        let plistObject: [String: Any] = [
            "Label": "com.example.canary",
            "ProgramArguments": [
                "/usr/bin/python3",
                canaryArg1,
                canarySecret,
                "--flag"
            ],
            "RunAtLoad": true,
            "KeepAlive": ["SuccessfulExit": false],
            "StartInterval": 300,
            "StartCalendarInterval": ["Hour": 3, "Minute": 15],
            "WorkingDirectory": "/tmp",
            "StandardOutPath": "/tmp/out.log",
            "StandardErrorPath": "/tmp/err.log",
            "Disabled": false,
            "EnvironmentVariables": [
                canaryEnvKey: canarySecret,
                "NESTED_TOKEN": "ALSO_\(canarySecret)"
            ]
        ]

        let xmlData = try PropertyListSerialization.data(
            fromPropertyList: plistObject,
            format: .xml,
            options: 0
        )
        let binData = try PropertyListSerialization.data(
            fromPropertyList: plistObject,
            format: .binary,
            options: 0
        )

        let xmlURL = try writeTempFile(named: "canary-xml.plist", data: xmlData)
        let binURL = try writeTempFile(named: "canary-bin.plist", data: binData)

        for (label, url) in [("XML", xmlURL), ("bplist00", binURL)] {
            let captured = OSAllocatedUnfairLock<[String]>(initialState: [])
            #if DEBUG
            LaunchdPlistAllowlistReader.materializationObserver = { text in
                captured.withLock { $0.append(text) }
            }
            defer { LaunchdPlistAllowlistReader.materializationObserver = nil }
            #endif

            let result = LaunchdPlistAllowlistReader.read(
                at: url,
                argumentPolicy: .executableAndScriptPath
            )
            let fields = try result.get()

            XCTAssertEqual(fields.label, "com.example.canary", label)
            XCTAssertEqual(fields.programArguments, ["/usr/bin/python3"], label)
            XCTAssertEqual(fields.programArgumentCount, 4, label)
            XCTAssertTrue(fields.runAtLoad, label)
            XCTAssertTrue(fields.keepAlive, label)
            XCTAssertEqual(fields.startInterval, 300, label)
            XCTAssertTrue(fields.hasStartCalendarInterval, label)
            XCTAssertEqual(fields.legacyDisabledKey, false, label)
            XCTAssertTrue(fields.sawEnvironmentVariablesKey, label)
            XCTAssertTrue(fields.hasEnvironmentVariables, label)
            XCTAssertEqual(fields.workingDirectory, "/tmp", label)
            XCTAssertEqual(fields.standardOutPath, "/tmp/out.log", label)
            XCTAssertEqual(fields.standardErrorPath, "/tmp/err.log", label)

            let materialized = captured.withLock { $0 }
            XCTAssertFalse(materialized.isEmpty, "\(label): observer must observe allowlisted strings")
            for str in materialized {
                XCTAssertFalse(
                    str.contains(canarySecret),
                    "\(label): materialized string leaked canary secret: \(str)"
                )
                XCTAssertFalse(
                    str.contains(canaryEnvKey),
                    "\(label): materialized string leaked env key name: \(str)"
                )
                XCTAssertFalse(
                    str.contains(canaryArg1),
                    "\(label): materialized string leaked non-path argv[1]: \(str)"
                )
            }

            let fieldsJSON = String(decoding: try JSONEncoder().encode(fields), as: UTF8.self)
            XCTAssertFalse(fieldsJSON.contains(canarySecret), label)
            XCTAssertFalse(fieldsJSON.contains(canaryEnvKey), label)
            XCTAssertFalse(fieldsJSON.contains(canaryArg1), label)
        }
    }

    func testMacDevDoctorEntryAndReportJSONNeverContainEnvironmentVariablesCanary() async throws {
        let userAgents = tempRoot.appendingPathComponent("Library/LaunchAgents", isDirectory: true)
        let binDir = tempRoot.appendingPathComponent("bin", isDirectory: true)
        try FileManager.default.createDirectory(at: userAgents, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: binDir, withIntermediateDirectories: true)

        let exeURL = binDir.appendingPathComponent("demo-agent")
        try Data("#!/bin/sh\n".utf8).write(to: exeURL)

        let plistDict: [String: Any] = [
            "Label": "com.example.doctor.canary",
            "ProgramArguments": [exeURL.path, "~/scripts/run.sh", canarySecret],
            "RunAtLoad": true,
            "KeepAlive": true,
            "EnvironmentVariables": [
                canaryEnvKey: canarySecret
            ]
        ]

        let xmlURL = userAgents.appendingPathComponent("com.example.doctor.xml.plist")
        let binURL = userAgents.appendingPathComponent("com.example.doctor.bin.plist")
        try PropertyListSerialization.data(fromPropertyList: plistDict, format: .xml, options: 0)
            .write(to: xmlURL)
        try PropertyListSerialization.data(fromPropertyList: plistDict, format: .binary, options: 0)
            .write(to: binURL)

        let captured = OSAllocatedUnfairLock<[String]>(initialState: [])
        #if DEBUG
        LaunchdPlistAllowlistReader.materializationObserver = { text in
            captured.withLock { $0.append(text) }
        }
        defer { LaunchdPlistAllowlistReader.materializationObserver = nil }
        #endif

        let entry = try XCTUnwrap(
            MacDevDoctorScanner.inspectLaunchAgentPlist(
                at: xmlURL,
                scope: .userAgent,
                homeDirectory: tempRoot,
                inspectCodeSigning: false
            )
        )
        XCTAssertEqual(entry.status, .healthy)

        let scanner = MacDevDoctorScanner(
            configuration: .init(
                homeDirectory: tempRoot,
                applicationDirectories: [],
                cliBinaryDirectories: [],
                userLaunchAgentsDirectory: userAgents,
                systemLaunchAgentsDirectory: tempRoot.appendingPathComponent("SystemEmpty", isDirectory: true),
                brokenSymlinkDirectories: [],
                pathEnvironment: "",
                hostIsAppleSilicon: true,
                inspectCodeSigning: false
            )
        )
        let report = await scanner.scan()
        XCTAssertEqual(report.launchAgents.count, 2)

        let entryJSON = String(decoding: try JSONEncoder().encode(entry), as: UTF8.self)
        let reportJSON = String(decoding: try JSONEncoder().encode(report), as: UTF8.self)

        for payload in [entryJSON, reportJSON] {
            XCTAssertFalse(payload.contains(canarySecret))
            XCTAssertFalse(payload.contains(canaryEnvKey))
        }

        for str in captured.withLock({ $0 }) {
            XCTAssertFalse(str.contains(canarySecret))
            XCTAssertFalse(str.contains(canaryEnvKey))
        }
    }

    func testExecutableAndScriptPathRetainsSlashAndHomeSlashArg1AndAllPolicyBoundsArguments() throws {
        let slashScript: [String: Any] = [
            "Label": "com.example.script",
            "ProgramArguments": ["/usr/bin/env", "/opt/scripts/worker.py", canarySecret]
        ]
        let homeScript: [String: Any] = [
            "Label": "com.example.homescript",
            "ProgramArguments": ["/bin/zsh", "~/bin/agent.sh", canarySecret]
        ]

        let slashURL = try writeTempFile(
            named: "slash.plist",
            data: try PropertyListSerialization.data(fromPropertyList: slashScript, format: .xml, options: 0)
        )
        let homeURL = try writeTempFile(
            named: "home.plist",
            data: try PropertyListSerialization.data(fromPropertyList: homeScript, format: .binary, options: 0)
        )

        let slashFields = try LaunchdPlistAllowlistReader.read(
            at: slashURL,
            argumentPolicy: .executableAndScriptPath
        ).get()
        XCTAssertEqual(slashFields.programArguments, ["/usr/bin/env", "/opt/scripts/worker.py"])
        XCTAssertEqual(slashFields.programArgumentCount, 3)

        let homeFields = try LaunchdPlistAllowlistReader.read(
            at: homeURL,
            argumentPolicy: .executableAndScriptPath
        ).get()
        XCTAssertEqual(homeFields.programArguments, ["/bin/zsh", "~/bin/agent.sh"])
        XCTAssertEqual(homeFields.programArgumentCount, 3)

        // `.all` policy enforces count cap without materializing skipped elements,
        // and clears `programArguments` (fail-closed) when any element exceeds `maximumBytesEach`.
        let countCapped: [String: Any] = [
            "Label": "com.example.bounded",
            "ProgramArguments": ["a", "bb", canarySecret],
            "EnvironmentVariables": [canaryEnvKey: canarySecret]
        ]
        let countCappedURL = try writeTempFile(
            named: "count-capped.plist",
            data: try PropertyListSerialization.data(fromPropertyList: countCapped, format: .xml, options: 0)
        )
        let captured = OSAllocatedUnfairLock<[String]>(initialState: [])
        #if DEBUG
        LaunchdPlistAllowlistReader.materializationObserver = { text in
            captured.withLock { $0.append(text) }
        }
        defer { LaunchdPlistAllowlistReader.materializationObserver = nil }
        #endif

        let countCappedFields = try LaunchdPlistAllowlistReader.read(
            at: countCappedURL,
            argumentPolicy: .all(maximumCount: 2, maximumBytesEach: 4)
        ).get()
        XCTAssertEqual(countCappedFields.programArgumentCount, 3)
        XCTAssertEqual(countCappedFields.programArguments, ["a", "bb"])
        XCTAssertTrue(countCappedFields.sawEnvironmentVariablesKey)
        for str in captured.withLock({ $0 }) {
            XCTAssertFalse(str.contains(canarySecret))
            XCTAssertFalse(str.contains(canaryEnvKey))
        }

        let oversizedArg: [String: Any] = [
            "Label": "com.example.oversized-arg",
            "ProgramArguments": ["a", "中文测试", "after-oversized"]
        ]
        for (formatName, format) in [("xml", PropertyListSerialization.PropertyListFormat.xml), ("bin", .binary)] {
            let url = try writeTempFile(
                named: "oversized-arg-\(formatName).plist",
                data: try PropertyListSerialization.data(fromPropertyList: oversizedArg, format: format, options: 0)
            )
            let fields = try LaunchdPlistAllowlistReader.read(
                at: url,
                argumentPolicy: .all(maximumCount: 64, maximumBytesEach: 4)
            ).get()
            XCTAssertEqual(fields.programArguments, [], formatName)
            XCTAssertEqual(fields.programArgumentCount, 3, formatName)
        }
    }

    func testNonStringProgramArgumentsNeverShiftArg1AndFailClosedInMacDevDoctor() throws {
        // P1-2 regression: ProgramArguments = [123, "/nonexistent/script.sh"] with no Program key
        // must keep programArguments == [] (never promote argv[1] into argv[0]) and fail closed
        // as invalidPlist with canSafelyMoveToTrash == false in MacDevDoctor.
        let shiftedDict: [String: Any] = [
            "Label": "com.example.nonstring-arg0",
            "ProgramArguments": [123, "/nonexistent/script.sh"]
        ]
        let mixedAllDict: [String: Any] = [
            "Label": "com.example.nonstring-mid",
            "ProgramArguments": ["/bin/sh", 123, "/tmp/must-not-materialize"]
        ]

        for (formatName, format) in [("xml", PropertyListSerialization.PropertyListFormat.xml), ("bin", .binary)] {
            let shiftedURL = try writeTempFile(
                named: "nonstring-arg0-\(formatName).plist",
                data: try PropertyListSerialization.data(fromPropertyList: shiftedDict, format: format, options: 0)
            )
            let captured = OSAllocatedUnfairLock<[String]>(initialState: [])
            #if DEBUG
            LaunchdPlistAllowlistReader.materializationObserver = { text in
                captured.withLock { $0.append(text) }
            }
            #endif

            let fields = try LaunchdPlistAllowlistReader.read(
                at: shiftedURL,
                argumentPolicy: .executableAndScriptPath
            ).get()
            #if DEBUG
            LaunchdPlistAllowlistReader.materializationObserver = nil
            #endif

            XCTAssertEqual(fields.programArguments, [], formatName)
            XCTAssertEqual(fields.programArgumentCount, 2, formatName)
            XCTAssertFalse(
                captured.withLock({ $0 }).contains("/nonexistent/script.sh"),
                "\(formatName): argv[1] must not be materialized when argv[0] is non-string"
            )

            let audited = try XCTUnwrap(
                MacDevDoctorScanner.inspectLaunchAgentPlist(
                    at: shiftedURL,
                    scope: .userAgent,
                    homeDirectory: tempRoot,
                    inspectCodeSigning: false
                ),
                formatName
            )
            XCTAssertEqual(audited.status, .invalidPlist, formatName)
            XCTAssertFalse(audited.canSafelyMoveToTrash, formatName)

            let mixedURL = try writeTempFile(
                named: "nonstring-mid-\(formatName).plist",
                data: try PropertyListSerialization.data(fromPropertyList: mixedAllDict, format: format, options: 0)
            )
            let capturedAll = OSAllocatedUnfairLock<[String]>(initialState: [])
            #if DEBUG
            LaunchdPlistAllowlistReader.materializationObserver = { text in
                capturedAll.withLock { $0.append(text) }
            }
            #endif
            let mixedFields = try LaunchdPlistAllowlistReader.read(
                at: mixedURL,
                argumentPolicy: .all(maximumCount: 64, maximumBytesEach: 4_096)
            ).get()
            #if DEBUG
            LaunchdPlistAllowlistReader.materializationObserver = nil
            #endif

            XCTAssertEqual(mixedFields.programArguments, [], formatName)
            XCTAssertEqual(mixedFields.programArgumentCount, 3, formatName)
            XCTAssertFalse(
                capturedAll.withLock({ $0 }).contains("/tmp/must-not-materialize"),
                "\(formatName): elements after non-string entry must not be materialized"
            )
        }
    }

    func testDuplicateKeysApplyLastWriteWinsEvenOnTypeMismatch() throws {
        // P2-1 regression (XML): later mismatched value for same key resets field to default.
        let dupXML = """
        <?xml version="1.0" encoding="UTF-8"?>
        <plist version="1.0">
        <dict>
            <key>Label</key><string>com.example.first</string>
            <key>Label</key><integer>42</integer>
            <key>RunAtLoad</key><true/>
            <key>RunAtLoad</key><string>not-a-bool</string>
            <key>KeepAlive</key><true/>
            <key>KeepAlive</key><string>not-a-keepalive</string>
            <key>StartInterval</key><integer>60</integer>
            <key>StartInterval</key><string>bad</string>
            <key>Disabled</key><true/>
            <key>Disabled</key><integer>1</integer>
            <key>ProgramArguments</key><array><string>/bin/echo</string></array>
            <key>ProgramArguments</key><integer>99</integer>
        </dict>
        </plist>
        """
        let dupXMLURL = try writeTempFile(named: "dup-keys.plist", data: Data(dupXML.utf8))
        let xmlFields = try LaunchdPlistAllowlistReader.read(
            at: dupXMLURL,
            argumentPolicy: .all(maximumCount: 64, maximumBytesEach: 4_096)
        ).get()
        XCTAssertNil(xmlFields.label)
        XCTAssertFalse(xmlFields.runAtLoad)
        XCTAssertFalse(xmlFields.keepAlive)
        XCTAssertNil(xmlFields.startInterval)
        XCTAssertNil(xmlFields.legacyDisabledKey)
        XCTAssertEqual(xmlFields.programArguments, [])
        XCTAssertEqual(xmlFields.programArgumentCount, 0)

        // P2-1 regression (bplist00): duplicate "Label" key where second value is integer resets label to nil.
        // Object 0: dict with 2 pairs: (key 1 "Label", val 2 "first"), (key 1 "Label", val 3 int 42)
        let dupBin = makeHandcraftedBinaryPlist(
            objects: [
                [0xD2, 0x01, 0x01, 0x02, 0x03],
                [0x55] + Array("Label".utf8),
                [0x55] + Array("first".utf8),
                [0x10, 42]
            ],
            topObjectIndex: 0
        )
        let dupBinURL = try writeTempFile(named: "dup-keys-bin.plist", data: dupBin)
        let binFields = try LaunchdPlistAllowlistReader.read(
            at: dupBinURL,
            argumentPolicy: .executableAndScriptPath
        ).get()
        XCTAssertNil(binFields.label)
    }

    func testXMLNumericEntityRejectsNULCharacterReference() throws {
        // P2-3 regression: `&#0;` and `&#x0;` are illegal in XML 1.0 and must return `.malformed`.
        for (name, entity) in [("dec-nul.plist", "&#0;"), ("hex-nul.plist", "&#x0;")] {
            let xml = """
            <?xml version="1.0" encoding="UTF-8"?>
            <plist version="1.0">
            <dict>
                <key>Label</key>
                <string>com.example.\(entity)bad</string>
            </dict>
            </plist>
            """
            let url = try writeTempFile(named: name, data: Data(xml.utf8))
            XCTAssertEqual(
                LaunchdPlistAllowlistReader.read(at: url, argumentPolicy: .executableAndScriptPath),
                .failure(.malformed),
                name
            )
        }
    }

    func testBinaryPlistRejectsLoneUTF16SurrogatesAndInvalidASCIIOrUTF8Consistently() throws {
        // P2-2 regression: 0x60 UTF-16BE lone high surrogate (0xD800) must fail as .malformed
        // for BOTH unbounded fields (`Label`) and bounded `.all` (`ProgramArguments`).
        let loneSurrogateLabel = makeHandcraftedBinaryPlist(
            objects: [
                [0xD1, 0x01, 0x02],
                [0x55] + Array("Label".utf8),
                [0x61, 0xD8, 0x00] // 1 UTF-16BE code unit: lone high surrogate U+D800
            ],
            topObjectIndex: 0
        )
        let loneLabelURL = try writeTempFile(named: "lone-surrogate-label.plist", data: loneSurrogateLabel)
        XCTAssertEqual(
            LaunchdPlistAllowlistReader.read(at: loneLabelURL, argumentPolicy: .executableAndScriptPath),
            .failure(.malformed)
        )

        let loneSurrogateArg = makeHandcraftedBinaryPlist(
            objects: [
                [0xD1, 0x01, 0x02],
                [0x5F, 0x10, 0x10] + Array("ProgramArguments".utf8),
                [0xA1, 0x03],
                [0x61, 0xD8, 0x00]
            ],
            topObjectIndex: 0
        )
        let loneArgURL = try writeTempFile(named: "lone-surrogate-arg.plist", data: loneSurrogateArg)
        XCTAssertEqual(
            LaunchdPlistAllowlistReader.read(
                at: loneArgURL,
                argumentPolicy: .all(maximumCount: 8, maximumBytesEach: 128)
            ),
            .failure(.malformed)
        )

        // 0x50 ASCII with high-bit byte (0x80) and 0x70 UTF-8 with invalid sequence (0xFF, 0xFE)
        let invalidASCII = makeHandcraftedBinaryPlist(
            objects: [
                [0xD1, 0x01, 0x02],
                [0x55] + Array("Label".utf8),
                [0x52, 0x41, 0x80]
            ],
            topObjectIndex: 0
        )
        let invalidASCIIURL = try writeTempFile(named: "invalid-ascii.plist", data: invalidASCII)
        XCTAssertEqual(
            LaunchdPlistAllowlistReader.read(at: invalidASCIIURL, argumentPolicy: .executableAndScriptPath),
            .failure(.malformed)
        )

        let invalidUTF8 = makeHandcraftedBinaryPlist(
            objects: [
                [0xD1, 0x01, 0x02],
                [0x55] + Array("Label".utf8),
                [0x72, 0xFF, 0xFE]
            ],
            topObjectIndex: 0
        )
        let invalidUTF8URL = try writeTempFile(named: "invalid-utf8.plist", data: invalidUTF8)
        XCTAssertEqual(
            LaunchdPlistAllowlistReader.read(at: invalidUTF8URL, argumentPolicy: .executableAndScriptPath),
            .failure(.malformed)
        )
    }

    // MARK: - 2. Differential Parity Against PropertyListSerialization (Non-Secret Fixtures)

    func testDifferentialParityWithPropertyListSerializationAcrossXMLAndBinary() throws {
        let fixtures: [[String: Any]] = [
            [
                "Label": "com.example.alpha",
                "Program": "/usr/local/bin/alpha",
                "ProgramArguments": ["/usr/local/bin/alpha", "--mode", "fast & safe <1> \"ok\" 'yes'"],
                "WorkingDirectory": "/var/tmp/work & logs",
                "StandardOutPath": "/tmp/alpha.out",
                "StandardErrorPath": "/tmp/alpha.err",
                "RunAtLoad": true,
                "KeepAlive": true,
                "StartInterval": 60,
                "Disabled": false
            ],
            [
                "Label": "com.example.keepalive-dict",
                "ProgramArguments": ["/bin/sh", "/tmp/job.sh"],
                "RunAtLoad": false,
                "KeepAlive": ["SuccessfulExit": false, "NetworkState": true],
                "StartCalendarInterval": ["Weekday": 1, "Hour": 9],
                "Disabled": true
            ],
            [
                "Label": "com.example.keepalive-empty-dict",
                "Program": "/bin/echo",
                "KeepAlive": [String: Any](),
                "RunAtLoad": 1,
                "StartInterval": 3600
            ],
            [
                "Label": "com.example.bundle-program",
                "BundleProgram": "Contents/MacOS/HelperAgent",
                "KeepAlive": false,
                "RunAtLoad": 0
            ],
            [
                "Label": "com.example.unicode-路径",
                "Program": "/Users/demo/应用/helper",
                "ProgramArguments": ["/Users/demo/应用/helper", "/Users/demo/脚本.sh"],
                "KeepAlive": 1
            ]
        ]

        for (idx, fixture) in fixtures.enumerated() {
            for (formatName, format) in [("xml", PropertyListSerialization.PropertyListFormat.xml), ("bin", .binary)] {
                let data = try PropertyListSerialization.data(fromPropertyList: fixture, format: format, options: 0)
                let url = try writeTempFile(named: "diff-\(idx)-\(formatName).plist", data: data)

                let referenceRaw = try PropertyListSerialization.propertyList(from: data, options: [], format: nil)
                let refDict = try XCTUnwrap(referenceRaw as? [String: Any])

                let fields = try LaunchdPlistAllowlistReader.read(
                    at: url,
                    argumentPolicy: .all(maximumCount: 64, maximumBytesEach: 4_096)
                ).get()

                XCTAssertEqual(fields.label, refDict["Label"] as? String, "\(idx)-\(formatName)")
                XCTAssertEqual(fields.program, refDict["Program"] as? String, "\(idx)-\(formatName)")
                XCTAssertEqual(fields.bundleProgram, refDict["BundleProgram"] as? String, "\(idx)-\(formatName)")
                XCTAssertEqual(fields.programArguments, refDict["ProgramArguments"] as? [String] ?? [], "\(idx)-\(formatName)")
                XCTAssertEqual(fields.workingDirectory, refDict["WorkingDirectory"] as? String, "\(idx)-\(formatName)")
                XCTAssertEqual(fields.standardOutPath, refDict["StandardOutPath"] as? String, "\(idx)-\(formatName)")
                XCTAssertEqual(fields.standardErrorPath, refDict["StandardErrorPath"] as? String, "\(idx)-\(formatName)")
                XCTAssertEqual(fields.startInterval, refDict["StartInterval"] as? Int, "\(idx)-\(formatName)")
                XCTAssertEqual(fields.hasStartCalendarInterval, refDict["StartCalendarInterval"] != nil, "\(idx)-\(formatName)")
                XCTAssertEqual(fields.legacyDisabledKey, refDict["Disabled"] as? Bool, "\(idx)-\(formatName)")

                let expectedRunAtLoad: Bool = {
                    if let b = refDict["RunAtLoad"] as? Bool { return b }
                    if let n = refDict["RunAtLoad"] as? NSNumber { return n.boolValue }
                    return false
                }()
                let expectedKeepAlive: Bool = {
                    if let b = refDict["KeepAlive"] as? Bool { return b }
                    if let n = refDict["KeepAlive"] as? NSNumber { return n.boolValue }
                    if let d = refDict["KeepAlive"] as? [String: Any] { return !d.isEmpty }
                    return false
                }()
                XCTAssertEqual(fields.runAtLoad, expectedRunAtLoad, "\(idx)-\(formatName)")
                XCTAssertEqual(fields.keepAlive, expectedKeepAlive, "\(idx)-\(formatName)")
            }
        }
    }

    func testXMLNumericEntitiesBOMAndCommentsDecodeCorrectly() throws {
        let xml = """
        <?xml version="1.0" encoding="UTF-8"?>
        <!-- leading comment -->
        <!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
        <plist version="1.0">
        <dict>
            <!-- inside dict comment -->
            <key>Label</key>
            <string>com.example.&#65;&#x42;&amp;&lt;&gt;&quot;&apos;</string>
            <key>Program</key>
            <string>/usr/bin/true</string>
            <key>StartInterval</key>
            <integer> 42 </integer>
        </dict>
        </plist>
        """
        var bomData = Data([0xEF, 0xBB, 0xBF])
        bomData.append(Data(xml.utf8))

        let url = try writeTempFile(named: "entities-bom.plist", data: bomData)
        let fields = try LaunchdPlistAllowlistReader.read(
            at: url,
            argumentPolicy: .executableAndScriptPath
        ).get()

        XCTAssertEqual(fields.label, "com.example.AB&<>\"'")
        XCTAssertEqual(fields.program, "/usr/bin/true")
        XCTAssertEqual(fields.startInterval, 42)
    }

    // MARK: - 3. Fail-Closed Tests & MacDevDoctor Integration

    func testUTF16EncodingsFailClosedWithUnsupportedEncodingAndInvalidPlist() throws {
        let xmlString = """
        <?xml version="1.0" encoding="UTF-16"?>
        <plist version="1.0">
        <dict>
            <key>Label</key>
            <string>com.example.utf16</string>
            <key>Program</key>
            <string>/usr/bin/true</string>
        </dict>
        </plist>
        """

        let utf16BE = try XCTUnwrap(xmlString.data(using: .utf16BigEndian))
        var utf16BEWithBOM = Data([0xFE, 0xFF])
        utf16BEWithBOM.append(utf16BE)

        let utf16LE = try XCTUnwrap(xmlString.data(using: .utf16LittleEndian))
        var utf16LEWithBOM = Data([0xFF, 0xFE])
        utf16LEWithBOM.append(utf16LE)

        let utf8DeclaredUTF16 = Data(xmlString.utf8)

        let samples: [(String, Data)] = [
            ("utf16be-bom.plist", utf16BEWithBOM),
            ("utf16le-bom.plist", utf16LEWithBOM),
            ("utf16be-nobom.plist", utf16BE),
            ("utf16le-nobom.plist", utf16LE),
            ("utf8-decl-utf16.plist", utf8DeclaredUTF16)
        ]

        for (name, data) in samples {
            let url = try writeTempFile(named: name, data: data)
            let result = LaunchdPlistAllowlistReader.read(at: url, argumentPolicy: .executableAndScriptPath)
            XCTAssertEqual(result, .failure(.unsupportedEncoding), name)

            let entry = try XCTUnwrap(
                MacDevDoctorScanner.inspectLaunchAgentPlist(
                    at: url,
                    scope: .userAgent,
                    homeDirectory: tempRoot,
                    inspectCodeSigning: false
                ),
                name
            )
            XCTAssertEqual(entry.status, .invalidPlist, name)
            XCTAssertFalse(entry.canSafelyMoveToTrash, name)
        }
    }

    func testEmptyOversizedAndSymlinkFilesFailClosed() throws {
        let emptyURL = try writeTempFile(named: "empty.plist", data: Data())
        XCTAssertEqual(
            LaunchdPlistAllowlistReader.read(at: emptyURL, argumentPolicy: .executableAndScriptPath),
            .failure(.emptyOrOversized)
        )

        let oversizedURL = try writeTempFile(
            named: "oversized.plist",
            data: Data(repeating: 0x20, count: 524_289)
        )
        XCTAssertEqual(
            LaunchdPlistAllowlistReader.read(at: oversizedURL, argumentPolicy: .executableAndScriptPath),
            .failure(.emptyOrOversized)
        )

        let targetURL = try writeTempFile(
            named: "real.plist",
            data: try PropertyListSerialization.data(
                fromPropertyList: ["Label": "com.example.ok", "Program": "/usr/bin/true"],
                format: .xml,
                options: 0
            )
        )
        let symlinkURL = tempRoot.appendingPathComponent("link.plist")
        try FileManager.default.createSymbolicLink(at: symlinkURL, withDestinationURL: targetURL)
        XCTAssertEqual(
            LaunchdPlistAllowlistReader.read(at: symlinkURL, argumentPolicy: .executableAndScriptPath),
            .failure(.notRegularFile)
        )
    }

    func testMalformedXMLCDATAInternalDTDAndNestingDepthLimitFailClosed() throws {
        let truncated = """
        <?xml version="1.0" encoding="UTF-8"?>
        <plist version="1.0"><dict><key>Label</key><string>unclosed
        """
        let truncatedURL = try writeTempFile(named: "truncated.plist", data: Data(truncated.utf8))
        XCTAssertEqual(
            LaunchdPlistAllowlistReader.read(at: truncatedURL, argumentPolicy: .executableAndScriptPath),
            .failure(.malformed)
        )

        let cdata = """
        <?xml version="1.0" encoding="UTF-8"?>
        <plist version="1.0"><dict><key>Label</key><string><![CDATA[bad]]></string></dict></plist>
        """
        let cdataURL = try writeTempFile(named: "cdata.plist", data: Data(cdata.utf8))
        XCTAssertEqual(
            LaunchdPlistAllowlistReader.read(at: cdataURL, argumentPolicy: .executableAndScriptPath),
            .failure(.malformed)
        )

        let xxe = """
        <?xml version="1.0" encoding="UTF-8"?>
        <!DOCTYPE plist [ <!ENTITY x "boom"> ]>
        <plist version="1.0"><dict><key>Label</key><string>&x;</string></dict></plist>
        """
        let xxeURL = try writeTempFile(named: "xxe.plist", data: Data(xxe.utf8))
        XCTAssertEqual(
            LaunchdPlistAllowlistReader.read(at: xxeURL, argumentPolicy: .executableAndScriptPath),
            .failure(.malformed)
        )

        // Depth 8 succeeds; depth 9 returns .depthExceeded.
        func nestedDictXML(totalDictDepth: Int) -> Data {
            var body = "<string>leaf</string>"
            for _ in 0..<(totalDictDepth - 1) {
                body = "<dict><key>k</key>\(body)</dict>"
            }
            let xml = "<?xml version=\"1.0\" encoding=\"UTF-8\"?><plist version=\"1.0\"><dict><key>Label</key><string>com.example.depth</string><key>Nested</key>\(body)</dict></plist>"
            return Data(xml.utf8)
        }

        let depth8URL = try writeTempFile(named: "depth8.plist", data: nestedDictXML(totalDictDepth: 8))
        XCTAssertEqual(
            try LaunchdPlistAllowlistReader.read(at: depth8URL, argumentPolicy: .executableAndScriptPath).get().label,
            "com.example.depth"
        )

        let depth9URL = try writeTempFile(named: "depth9.plist", data: nestedDictXML(totalDictDepth: 9))
        XCTAssertEqual(
            LaunchdPlistAllowlistReader.read(at: depth9URL, argumentPolicy: .executableAndScriptPath),
            .failure(.depthExceeded)
        )

        let doctorDepth9 = try XCTUnwrap(
            MacDevDoctorScanner.inspectLaunchAgentPlist(
                at: depth9URL,
                scope: .userAgent,
                homeDirectory: tempRoot,
                inspectCodeSigning: false
            )
        )
        XCTAssertEqual(doctorDepth9.status, .invalidPlist)
        XCTAssertFalse(doctorDepth9.canSafelyMoveToTrash)
    }

    func testMalformedCyclicAndDeepBinaryPlistsFailClosed() throws {
        // 1. Cyclic bplist00 dictionary:
        // Object 0 (top): dict { keyRef: 1 ("KeepAlive"), valRef: 0 (SELF CYCLE!) }
        // Object 1: ASCII string "KeepAlive"
        let cyclicDictData = makeHandcraftedBinaryPlist(
            objects: [
                [0xD1, 0x01, 0x00],
                [0x59] + Array("KeepAlive".utf8)
            ],
            topObjectIndex: 0
        )
        let cyclicDictURL = try writeTempFile(named: "cyclic-dict.plist", data: cyclicDictData)
        XCTAssertEqual(
            LaunchdPlistAllowlistReader.read(at: cyclicDictURL, argumentPolicy: .executableAndScriptPath),
            .failure(.malformed)
        )

        let doctorCyclic = try XCTUnwrap(
            MacDevDoctorScanner.inspectLaunchAgentPlist(
                at: cyclicDictURL,
                scope: .userAgent,
                homeDirectory: tempRoot,
                inspectCodeSigning: false
            )
        )
        XCTAssertEqual(doctorCyclic.status, .invalidPlist)
        XCTAssertFalse(doctorCyclic.canSafelyMoveToTrash)

        // 2. Cyclic bplist00 array:
        // Object 0 (top): dict { keyRef: 1 ("ProgramArguments"), valRef: 2 }
        // Object 1: "ProgramArguments" (16 bytes -> 0x5F 0x10 0x10 + bytes)
        // Object 2: array [ valRef: 2 (SELF CYCLE!) ]
        let cyclicArrayData = makeHandcraftedBinaryPlist(
            objects: [
                [0xD1, 0x01, 0x02],
                [0x5F, 0x10, 0x10] + Array("ProgramArguments".utf8),
                [0xA1, 0x02]
            ],
            topObjectIndex: 0
        )
        let cyclicArrayURL = try writeTempFile(named: "cyclic-array.plist", data: cyclicArrayData)
        XCTAssertEqual(
            LaunchdPlistAllowlistReader.read(at: cyclicArrayURL, argumentPolicy: .executableAndScriptPath),
            .failure(.malformed)
        )

        // 3. Out-of-bounds offset table entry in bplist00:
        var oobData = cyclicDictData
        // Corrupt the first offset table byte to point past offsetTableOffset.
        let trailerStart = oobData.count - 32
        oobData[trailerStart - 2] = 0xFF
        let oobURL = try writeTempFile(named: "oob-bplist.plist", data: oobData)
        XCTAssertEqual(
            LaunchdPlistAllowlistReader.read(at: oobURL, argumentPolicy: .executableAndScriptPath),
            .failure(.malformed)
        )

        // 4. Depth 9 binary plist returns .depthExceeded; depth 8 succeeds.
        func nestedBinaryPlist(totalDictDepth: Int) throws -> Data {
            var current: Any = "leaf"
            for _ in 0..<(totalDictDepth - 1) {
                current = ["k": current]
            }
            let root: [String: Any] = ["Label": "com.example.bindepth", "Nested": current]
            return try PropertyListSerialization.data(fromPropertyList: root, format: .binary, options: 0)
        }

        let binDepth8URL = try writeTempFile(named: "bin-depth8.plist", data: try nestedBinaryPlist(totalDictDepth: 8))
        XCTAssertEqual(
            try LaunchdPlistAllowlistReader.read(at: binDepth8URL, argumentPolicy: .executableAndScriptPath).get().label,
            "com.example.bindepth"
        )

        let binDepth9URL = try writeTempFile(named: "bin-depth9.plist", data: try nestedBinaryPlist(totalDictDepth: 9))
        XCTAssertEqual(
            LaunchdPlistAllowlistReader.read(at: binDepth9URL, argumentPolicy: .executableAndScriptPath),
            .failure(.depthExceeded)
        )
    }

    func testInvalidXMLOpenTagDelimitersRealLocaleExactLimitAndFIFONonBlocking() throws {
        // 1. Invalid delimiter right after tag name (e.g. `<string.foo>`) must fail closed as `.malformed`.
        let invalidTags = [
            "<?xml version=\"1.0\" encoding=\"UTF-8\"?><plist version=\"1.0\"><dict><key>Label</key><string.foo>abc</string></dict></plist>",
            "<?xml version=\"1.0\" encoding=\"UTF-8\"?><plist version=\"1.0\"><dict><key!>Label</key><string>abc</string></dict></plist>",
            "<?xml version=\"1.0\" encoding=\"UTF-8\"?><plist.bad version=\"1.0\"><dict/></plist>"
        ]
        for (idx, xml) in invalidTags.enumerated() {
            let url = try writeTempFile(named: "bad-tag-\(idx).plist", data: Data(xml.utf8))
            XCTAssertEqual(
                LaunchdPlistAllowlistReader.read(at: url, argumentPolicy: .executableAndScriptPath),
                .failure(.malformed),
                "Expected .malformed for invalid tag delimiter fixture \(idx)"
            )
        }

        // 2. `<real>` parsing uses POSIX C locale (`strtod_l(..., nil)`): dot decimal works, comma decimal fails closed.
        let validRealXML = """
        <?xml version="1.0" encoding="UTF-8"?>
        <plist version="1.0">
        <dict>
            <key>Label</key><string>com.example.real</string>
            <key>RunAtLoad</key><real>1.5</real>
            <key>KeepAlive</key><real>0.0</real>
        </dict>
        </plist>
        """
        let validRealURL = try writeTempFile(named: "real-valid.plist", data: Data(validRealXML.utf8))
        let realFields = try LaunchdPlistAllowlistReader.read(
            at: validRealURL,
            argumentPolicy: .executableAndScriptPath
        ).get()
        XCTAssertTrue(realFields.runAtLoad)
        XCTAssertFalse(realFields.keepAlive)

        let commaRealXML = """
        <?xml version="1.0" encoding="UTF-8"?>
        <plist version="1.0">
        <dict>
            <key>Label</key><string>com.example.real.bad</string>
            <key>RunAtLoad</key><real>1,5</real>
        </dict>
        </plist>
        """
        let commaRealURL = try writeTempFile(named: "real-comma.plist", data: Data(commaRealXML.utf8))
        XCTAssertEqual(
            LaunchdPlistAllowlistReader.read(at: commaRealURL, argumentPolicy: .executableAndScriptPath),
            .failure(.malformed)
        )

        // 3. Exact `maximumFileBytes` boundary exercises the `+1` byte probe path cleanly without blocking or failing.
        let exactXML = Data("<?xml version=\"1.0\" encoding=\"UTF-8\"?><plist version=\"1.0\"><dict><key>Label</key><string>com.example.exact</string></dict></plist>".utf8)
        let exactURL = try writeTempFile(named: "exact-cap.plist", data: exactXML)
        let exactFields = try LaunchdPlistAllowlistReader.read(
            at: exactURL,
            maximumFileBytes: Int64(exactXML.count),
            argumentPolicy: .executableAndScriptPath
        ).get()
        XCTAssertEqual(exactFields.label, "com.example.exact")
        XCTAssertEqual(
            LaunchdPlistAllowlistReader.read(
                at: exactURL,
                maximumFileBytes: Int64(exactXML.count - 1),
                argumentPolicy: .executableAndScriptPath
            ),
            .failure(.emptyOrOversized)
        )

        // 4. Named pipe (FIFO) must return `.notRegularFile` immediately without blocking (O_NONBLOCK + fstat).
        let fifoURL = tempRoot.appendingPathComponent("named-pipe.plist")
        let mkfifoResult = fifoURL.path.withCString { Darwin.mkfifo($0, 0o600) }
        XCTAssertEqual(mkfifoResult, 0, "mkfifo failed with errno \(errno)")
        XCTAssertEqual(
            LaunchdPlistAllowlistReader.read(at: fifoURL, argumentPolicy: .executableAndScriptPath),
            .failure(.notRegularFile)
        )
    }

    private func makeHandcraftedBinaryPlist(objects: [[UInt8]], topObjectIndex: UInt64) -> Data {
        var bytes: [UInt8] = Array("bplist00".utf8)
        var offsets: [UInt8] = []
        for obj in objects {
            offsets.append(UInt8(bytes.count))
            bytes.append(contentsOf: obj)
        }
        let offsetTableOffset = UInt64(bytes.count)
        bytes.append(contentsOf: offsets)

        // 32-byte trailer: 6 unused + offsetIntSize(1) + objectRefSize(1) + numObjects(8) + topObject(8) + offsetTableOffset(8)
        bytes.append(contentsOf: [0, 0, 0, 0, 0, 0, 1, 1])
        func appendBE64(_ value: UInt64) {
            for shift in stride(from: 56, through: 0, by: -8) {
                bytes.append(UInt8((value >> shift) & 0xFF))
            }
        }
        appendBE64(UInt64(objects.count))
        appendBE64(topObjectIndex)
        appendBE64(offsetTableOffset)
        return Data(bytes)
    }
}
