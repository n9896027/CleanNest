import Foundation
import XCTest
@testable import CleanNestCore

final class HardwareLongevityProbeTests: XCTestCase {
    func testParseAppleSiliconNestedBatteryDataIgnoresPercentageMaxCapacity() {
        let properties: [String: Any] = [
            "BatteryInstalled": true,
            "CycleCount": NSNumber(value: 65),
            "MaxCapacity": NSNumber(value: 100), // Percentage on Apple Silicon, not mAh
            "Voltage": NSNumber(value: 12_954),
            "InstantAmperage": NSNumber(value: 0),
            "ExternalConnected": true,
            "IsCharging": false,
            "BatteryData": [
                "DesignCapacity": NSNumber(value: 6_249),
                "AppleRawMaxCapacity": NSNumber(value: 6_056),
                "NominalChargeCapacity": NSNumber(value: 6_208)
            ]
        ]

        let snapshot = HardwareLongevityProbe.parseBatteryProperties(properties)
        XCTAssertEqual(snapshot.availability, .present)
        XCTAssertEqual(snapshot.cycleCount, 65)
        XCTAssertEqual(snapshot.designCapacityMAh, 6_249)
        XCTAssertEqual(snapshot.maxCapacityMAh, 6_056)
        XCTAssertEqual(snapshot.healthPercent ?? -1, (6_056.0 / 6_249.0) * 100.0, accuracy: 0.01)
        XCTAssertEqual(snapshot.voltageMillivolts, 12_954)
        XCTAssertEqual(snapshot.amperageMilliamps, 0)
        XCTAssertEqual(snapshot.powerWatts ?? -1, 0.0, accuracy: 0.0001)
        XCTAssertEqual(snapshot.isExternalConnected, true)
        XCTAssertEqual(snapshot.isCharging, false)
        XCTAssertNil(snapshot.temperatureCelsius)
    }

    func testParseDischargingBatteryHandlesTwosComplementAmperageAndTemperature() {
        let negativeAmperageUnsigned = UInt64(bitPattern: Int64(-1_850))
        let properties: [String: Any] = [
            "BatteryInstalled": NSNumber(value: true),
            "CycleCount": NSNumber(value: 214),
            "DesignCapacity": NSNumber(value: 5_000),
            "NominalChargeCapacity": NSNumber(value: 4_250),
            "Voltage": NSNumber(value: 11_800),
            "InstantAmperage": NSNumber(value: negativeAmperageUnsigned),
            "ExternalConnected": false,
            "IsCharging": false,
            "Temperature": NSNumber(value: 3_045)
        ]

        let snapshot = HardwareLongevityProbe.parseBatteryProperties(properties)
        XCTAssertEqual(snapshot.availability, .present)
        XCTAssertEqual(snapshot.cycleCount, 214)
        XCTAssertEqual(snapshot.designCapacityMAh, 5_000)
        XCTAssertEqual(snapshot.maxCapacityMAh, 4_250)
        XCTAssertEqual(snapshot.healthPercent ?? -1, 85.0, accuracy: 0.01)
        XCTAssertEqual(snapshot.voltageMillivolts, 11_800)
        XCTAssertEqual(snapshot.amperageMilliamps, -1_850)
        XCTAssertEqual(snapshot.powerWatts ?? -1, 21.83, accuracy: 0.01)
        XCTAssertEqual(snapshot.isExternalConnected, false)
        XCTAssertEqual(snapshot.isCharging, false)
        XCTAssertEqual(snapshot.temperatureCelsius ?? -1, 30.45, accuracy: 0.01)
    }

    func testParseOverProvisionedNewBatteryClampsHealthAt100AndAllowsZeroCycleCount() {
        let properties: [String: Any] = [
            "BatteryInstalled": true,
            "CycleCount": NSNumber(value: 0),
            "DesignCapacity": NSNumber(value: 5_000),
            "AppleRawMaxCapacity": NSNumber(value: 5_150),
            "Voltage": NSNumber(value: 12_500),
            "Amperage": NSNumber(value: 1_200),
            "ExternalConnected": true,
            "IsCharging": true
        ]

        let snapshot = HardwareLongevityProbe.parseBatteryProperties(properties)
        XCTAssertEqual(snapshot.availability, .present)
        XCTAssertEqual(snapshot.cycleCount, 0)
        XCTAssertEqual(snapshot.healthPercent ?? -1, 100.0, accuracy: 0.001)
        XCTAssertEqual(snapshot.powerWatts ?? -1, 15.0, accuracy: 0.001)
        XCTAssertEqual(snapshot.isCharging, true)
    }

    func testParseBatteryInstalledFalseReturnsNoInternalBatteryWithoutFabrication() {
        let snapshot = HardwareLongevityProbe.parseBatteryProperties([
            "BatteryInstalled": false,
            "CycleCount": 99
        ])
        XCTAssertEqual(snapshot.availability, .noInternalBattery)
        XCTAssertNil(snapshot.cycleCount)
        XCTAssertNil(snapshot.designCapacityMAh)
        XCTAssertNil(snapshot.maxCapacityMAh)
        XCTAssertNil(snapshot.healthPercent)
        XCTAssertNil(snapshot.voltageMillivolts)
        XCTAssertNil(snapshot.amperageMilliamps)
        XCTAssertNil(snapshot.powerWatts)
        XCTAssertNil(snapshot.isExternalConnected)
        XCTAssertNil(snapshot.isCharging)
        XCTAssertNil(snapshot.temperatureCelsius)
    }

    func testParseEmptyBatteryPropertiesReturnsUnreadableWithoutFabrication() {
        let snapshot = HardwareLongevityProbe.parseBatteryProperties([:])
        XCTAssertEqual(snapshot.availability, .unreadable)
        XCTAssertNil(snapshot.cycleCount)
        XCTAssertNil(snapshot.designCapacityMAh)
        XCTAssertNil(snapshot.maxCapacityMAh)
        XCTAssertNil(snapshot.healthPercent)
        XCTAssertNil(snapshot.powerWatts)
    }

    func testParseBatteryDoesNotMisreadPercentageMaxCapacityAsMilliAmpHours() {
        let snapshot = HardwareLongevityProbe.parseBatteryProperties([
            "BatteryInstalled": true,
            "DesignCapacity": NSNumber(value: 6_000),
            "MaxCapacity": NSNumber(value: 100)
        ])
        XCTAssertEqual(snapshot.availability, .present)
        XCTAssertEqual(snapshot.designCapacityMAh, 6_000)
        XCTAssertNil(snapshot.maxCapacityMAh)
        XCTAssertNil(snapshot.healthPercent)
    }

    func testParseDiskutilPlistExtractsVerifiedStatusAndNVMeSmartMetrics() throws {
        let plistDict: [String: Any] = [
            "SMARTStatus": "Verified",
            "MediaName": "APPLE SSD AP1024Z",
            "SMARTDeviceSpecificKeysMayVaryNotGuaranteed": [
                "PERCENTAGE_USED": 3,
                "DATA_UNITS_READ_0": 1_000,
                "DATA_UNITS_READ_1": 0,
                "DATA_UNITS_WRITTEN_0": 500,
                "DATA_UNITS_WRITTEN_1": 0
            ]
        ]
        let data = try PropertyListSerialization.data(
            fromPropertyList: plistDict,
            format: .xml,
            options: 0
        )

        let parsed = try XCTUnwrap(HardwareLongevityProbe.parseDiskutilPlist(data))
        XCTAssertEqual(parsed.status, .verified)
        XCTAssertEqual(parsed.mediaName, "APPLE SSD AP1024Z")
        XCTAssertEqual(parsed.percentageUsed, 3)
        XCTAssertEqual(parsed.dataReadBytes, 512_000_000)
        XCTAssertEqual(parsed.dataWrittenBytes, 256_000_000)
    }

    func testParseDiskutilPlistNeverFabricatesPercentageUsedWhenControllerWithholdsIt() throws {
        let plistDict: [String: Any] = [
            "SMARTStatus": "Verified",
            "MediaName": "Generic NVMe SSD"
        ]
        let data = try PropertyListSerialization.data(
            fromPropertyList: plistDict,
            format: .xml,
            options: 0
        )

        let parsed = try XCTUnwrap(HardwareLongevityProbe.parseDiskutilPlist(data))
        XCTAssertEqual(parsed.status, .verified)
        XCTAssertEqual(parsed.mediaName, "Generic NVMe SSD")
        XCTAssertNil(parsed.percentageUsed)
        XCTAssertNil(parsed.dataReadBytes)
        XCTAssertNil(parsed.dataWrittenBytes)
    }

    func testParseDiskutilPlistHandlesFailingUnsupportedZeroOnePercentAndCorruptData() throws {
        let failingData = try PropertyListSerialization.data(
            fromPropertyList: [
                "SMARTStatus": "Failing",
                "MediaName": "",
                "SMARTDeviceSpecificKeysMayVaryNotGuaranteed": [
                    "PERCENTAGE_USED": 1
                ]
            ] as [String: Any],
            format: .xml,
            options: 0
        )
        let failing = try XCTUnwrap(HardwareLongevityProbe.parseDiskutilPlist(failingData))
        XCTAssertEqual(failing.status, .failing)
        XCTAssertNil(failing.mediaName)
        XCTAssertEqual(failing.percentageUsed, 1)

        let zeroPercentData = try PropertyListSerialization.data(
            fromPropertyList: [
                "SMARTStatus": "Not Supported",
                "SMARTDeviceSpecificKeysMayVaryNotGuaranteed": [
                    "PERCENTAGE_USED": 0
                ]
            ] as [String: Any],
            format: .xml,
            options: 0
        )
        let unsupported = try XCTUnwrap(HardwareLongevityProbe.parseDiskutilPlist(zeroPercentData))
        XCTAssertEqual(unsupported.status, .unsupported)
        XCTAssertEqual(unsupported.percentageUsed, 0)

        XCTAssertNil(HardwareLongevityProbe.parseDiskutilPlist(Data()))
        XCTAssertNil(HardwareLongevityProbe.parseDiskutilPlist(Data("not a plist".utf8)))
    }

    func testMergeStorageSnapshotsCombinesIOKitAndDiskutilAndPrioritizesFailing() {
        let iokit = StorageLongevitySnapshot(
            status: .unknown,
            mediaName: "APPLE SSD AP1024Z",
            percentageUsed: nil,
            dataReadBytes: 1_000_000,
            dataWrittenBytes: 2_000_000,
            sourceDetail: "IOKit"
        )
        let diskutilVerified = StorageLongevitySnapshot(
            status: .verified,
            mediaName: nil,
            percentageUsed: nil,
            dataReadBytes: nil,
            dataWrittenBytes: nil,
            sourceDetail: "diskutil"
        )

        let merged = HardwareLongevityProbe.mergeStorageSnapshots(
            iokit: iokit,
            diskutil: diskutilVerified
        )
        XCTAssertEqual(merged.status, .verified)
        XCTAssertEqual(merged.mediaName, "APPLE SSD AP1024Z")
        XCTAssertNil(merged.percentageUsed)
        XCTAssertEqual(merged.dataReadBytes, 1_000_000)
        XCTAssertEqual(merged.dataWrittenBytes, 2_000_000)

        let diskutilFailing = StorageLongevitySnapshot(
            status: .failing,
            mediaName: nil,
            percentageUsed: 99,
            dataReadBytes: nil,
            dataWrittenBytes: nil,
            sourceDetail: "diskutil failing"
        )
        let mergedFailing = HardwareLongevityProbe.mergeStorageSnapshots(
            iokit: StorageLongevitySnapshot(
                status: .verified,
                mediaName: "APPLE SSD",
                percentageUsed: nil,
                dataReadBytes: 100,
                dataWrittenBytes: 200,
                sourceDetail: "IOKit"
            ),
            diskutil: diskutilFailing
        )
        XCTAssertEqual(mergedFailing.status, .failing)
        XCTAssertEqual(mergedFailing.percentageUsed, 99)
    }

    func testSampleStorageFallsBackCleanlyOnDiskutilTimeoutAndSupportsCodableRoundTrip() async throws {
        let snapshot = await HardwareLongevityProbe.sampleStorage(
            timeout: 3.0,
            diskutilExecutor: { _, _, _ in
                throw CommandRunnerError.timedOut(3.0)
            }
        )
        XCTAssertFalse(snapshot.sourceDetail.isEmpty)

        let full = HardwareLongevitySnapshot(
            capturedAt: Date(timeIntervalSince1970: 1_750_000_000),
            battery: HardwareLongevityProbe.parseBatteryProperties([
                "BatteryInstalled": false
            ]),
            storage: snapshot
        )
        let encoded = try JSONEncoder().encode(full)
        let decoded = try JSONDecoder().decode(HardwareLongevitySnapshot.self, from: encoded)
        XCTAssertEqual(decoded, full)
    }

    func testLiveBatteryProbeNeverFabricatesMetricsOnNoBatteryHosts() {
        let battery = HardwareLongevityProbe.sampleBattery()
        switch battery.availability {
        case .noInternalBattery, .unreadable:
            XCTAssertNil(battery.cycleCount)
            XCTAssertNil(battery.designCapacityMAh)
            XCTAssertNil(battery.maxCapacityMAh)
            XCTAssertNil(battery.healthPercent)
        case .present:
            if let cycles = battery.cycleCount {
                XCTAssertGreaterThanOrEqual(cycles, 0)
            }
            if let health = battery.healthPercent {
                XCTAssertGreaterThanOrEqual(health, 0)
                XCTAssertLessThanOrEqual(health, 100)
            }
        }
    }
}
