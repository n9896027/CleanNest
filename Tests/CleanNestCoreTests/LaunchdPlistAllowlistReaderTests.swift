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

        // `.all` policy enforces count & byte bounds while still skipping EnvironmentVariables.
        let bounded: [String: Any] = [
            "Label": "com.example.bounded",
            "ProgramArguments": ["a", "中文测试", "third-ignored"],
            "EnvironmentVariables": [canaryEnvKey: canarySecret]
        ]
        let boundedURL = try writeTempFile(
            named: "bounded.plist",
            data: try PropertyListSerialization.data(fromPropertyList: bounded, format: .xml, options: 0)
        )
        let boundedFields = try LaunchdPlistAllowlistReader.read(
            at: boundedURL,
            argumentPolicy: .all(maximumCount: 2, maximumBytesEach: 4)
        ).get()
        XCTAssertEqual(boundedFields.programArgumentCount, 3)
        // "中" is 3 UTF-8 bytes; truncating 4 bytes at UTF-8 scalar boundary keeps "中".
        XCTAssertEqual(boundedFields.programArguments, ["a", "中"])
        XCTAssertTrue(boundedFields.sawEnvironmentVariablesKey)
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
