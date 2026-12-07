import Foundation
import XCTest
@testable import CleanNestCore

final class LaunchdServiceListParserTests: XCTestCase {
    func testParsesLaunchctlListTableWithHeaderPIDsAndExitStatuses() {
        let output = """
        PID\tStatus\tLabel
        12345\t0\tcom.example.running
        -\t0\tcom.example.idle
        0\t78\tcom.example.config-error
        -\t127\tcom.example.missing-binary
        -\t-9\tcom.example.sigkill
        54321\t-15\tcom.example.sigterm
        -\t255\tcom.example.exit255
        42\t-\tcom.example.unknown-status
        -\tabc\tcom.example.nonnumeric-status
        """

        let rows = LaunchdServiceListParser.parse(output)
        XCTAssertEqual(
            rows,
            [
                LaunchdServiceRow(label: "com.example.running", processID: 12_345, lastExit: .exited(code: 0)),
                LaunchdServiceRow(label: "com.example.idle", processID: nil, lastExit: .exited(code: 0)),
                LaunchdServiceRow(label: "com.example.config-error", processID: nil, lastExit: .exited(code: 78)),
                LaunchdServiceRow(label: "com.example.missing-binary", processID: nil, lastExit: .exited(code: 127)),
                LaunchdServiceRow(label: "com.example.sigkill", processID: nil, lastExit: .signaled(signal: 9)),
                LaunchdServiceRow(label: "com.example.sigterm", processID: 54_321, lastExit: .signaled(signal: 15)),
                LaunchdServiceRow(label: "com.example.exit255", processID: nil, lastExit: .exited(code: 255)),
                LaunchdServiceRow(label: "com.example.unknown-status", processID: 42, lastExit: .unknown),
                LaunchdServiceRow(label: "com.example.nonnumeric-status", processID: nil, lastExit: .unknown)
            ]
        )
    }

    func testParsesLaunchctlPrintServicesSectionOnlyAndIgnoresOtherBlocks() {
        let output = """
        gui/501 = {
        \ttype = user
        \tactive count = 3
        \tservices = {
        \t\t       0      0 \tcom.example.stopped
        \t\t   41234      - \tcom.example.running
        \t\t       0    127 \tcom.example.ghost
        \t\t   41235    -15 \tcom.example.restarted
        \t}
        \tunmanaged processes = {
        \t\t   55555      - \tcom.orphan.unmanaged
        \t}
        \tendpoints = {
        \t\t 0x12345    M   A   com.example.endpoint
        \t}
        \tdisabled services = {
        \t\t"com.example.disabled" => disabled
        \t}
        }
        """

        let rows = LaunchdServiceListParser.parse(output)
        XCTAssertEqual(
            rows,
            [
                LaunchdServiceRow(label: "com.example.stopped", processID: nil, lastExit: .exited(code: 0)),
                LaunchdServiceRow(label: "com.example.running", processID: 41_234, lastExit: .unknown),
                LaunchdServiceRow(label: "com.example.ghost", processID: nil, lastExit: .exited(code: 127)),
                LaunchdServiceRow(label: "com.example.restarted", processID: 41_235, lastExit: .signaled(signal: 15))
            ]
        )
        XCTAssertFalse(rows.contains(where: { $0.label == "com.orphan.unmanaged" }))
        XCTAssertFalse(rows.contains(where: { $0.label == "com.example.disabled" }))
    }

    func testFiltersUnsafeLabelsAndDeduplicatesKeepingFirstOccurrence() {
        let output = """
        PID\tStatus\tLabel
        100\t0\tcom.example.dup
        200\t127\tcom.example.dup
        300\t0\tbad/label
        400\t0\tcom.example;rm
        500\t0\t中文label
        600\t0\tLabel
        700\t0\tcom.example.ok_1@2
        """

        let rows = LaunchdServiceListParser.parse(output)
        XCTAssertEqual(
            rows,
            [
                LaunchdServiceRow(label: "com.example.dup", processID: 100, lastExit: .exited(code: 0)),
                LaunchdServiceRow(label: "com.example.ok_1@2", processID: 700, lastExit: .exited(code: 0))
            ]
        )
    }

    func testNegativePIDMapsToNilAndInt32MinStatusMapsToUnknown() {
        let output = """
        -5\t-2147483648\tcom.example.edge
        """
        let rows = LaunchdServiceListParser.parse(output)
        XCTAssertEqual(
            rows,
            [LaunchdServiceRow(label: "com.example.edge", processID: nil, lastExit: .unknown)]
        )
    }
}
