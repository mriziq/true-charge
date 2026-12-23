import XCTest
import IOKit.ps
@testable import TrueCharge

final class BatteryProviderTests: XCTestCase {
    private func powerSource(
        current: Any? = 63,
        charging: Any? = true,
        charged: Any? = false,
        present: Any? = true,
        state: Any? = "AC Power",
        condition: Any? = nil,
        health: Any? = nil
    ) -> [String: Any] {
        var dict: [String: Any] = [
            "Current Capacity": current as Any,
            "Is Charging": charging as Any,
            "Is Charged": charged as Any,
            "Is Present": present as Any,
            "Power Source State": state as Any,
            "Type": "InternalBattery"
        ]
        if let condition { dict["BatteryHealthCondition"] = condition }
        if let health { dict["BatteryHealth"] = health }
        return dict
    }

    private func registry(
        design: Any? = 6000,
        rawMax: Any? = 5040,
        rawCurrent: Any? = 3528,
        cycle: Any? = 123,
        temperature: Any? = 309.15 * 10,
        condition: Any? = nil,
        maxPercent: Any? = 100,
        currentPercent: Any? = 70
    ) -> [String: Any] {
        var dict: [String: Any] = [:]
        if let design { dict["DesignCapacity"] = design }
        if let rawMax { dict["AppleRawMaxCapacity"] = rawMax }
        if let rawCurrent { dict["AppleRawCurrentCapacity"] = rawCurrent }
        if let cycle { dict["CycleCount"] = cycle }
        if let temperature { dict["Temperature"] = temperature }
        if let condition { dict["Condition"] = condition }
        // Normalized percent values that must be ignored by the parser.
        if let maxPercent { dict["MaxCapacity"] = maxPercent }
        if let currentPercent { dict["CurrentCapacity"] = currentPercent }
        return dict
    }

    func testParsesRawmAhTelemetryAndIgnoresNormalizedPercentages() {
        let timestamp = Date(timeIntervalSince1970: 42)
        let snapshot = IOKitBatteryParser.snapshot(
            fromRegistryProperties: registry(),
            powerSourceDescription: powerSource(),
            isLowPowerMode: true,
            timestamp: timestamp
        )

        XCTAssertTrue(snapshot.hasBattery)
        XCTAssertEqual(snapshot.designCapacity!, 6000, accuracy: 0.0001)
        XCTAssertEqual(snapshot.rawMaxCapacity!, 5040, accuracy: 0.0001)
        XCTAssertEqual(snapshot.rawCurrentCapacity!, 3528, accuracy: 0.0001)
        XCTAssertEqual(snapshot.cycleCount, 123)
        XCTAssertEqual(snapshot.temperatureCelsius!, 36.0, accuracy: 0.001)
        XCTAssertEqual(snapshot.systemChargePercent!, 63, accuracy: 0.0001)
        XCTAssertTrue(snapshot.isCharging)
        XCTAssertFalse(snapshot.isFullyCharged)
        XCTAssertTrue(snapshot.isExternalConnected)
        XCTAssertTrue(snapshot.isLowPowerMode)
        XCTAssertEqual(snapshot.timestamp, timestamp)

        let reading = BatteryCalculator.reading(from: snapshot)
        XCTAssertEqual(reading.healthPercent!, 84.0, accuracy: 0.0001)
        // Current capacity 3528 disagrees with system 63% * 5040 = 3175.2 by more than
        // tolerance? deviation 352.8; tolerance max(793.8, 504) = 793.8 -> accepted.
        XCTAssertEqual(reading.trueChargePercent!, 58.8, accuracy: 0.0001)
        XCTAssertEqual(reading.provenance, .raw)
    }

    func testConditionPrefersHealthConditionOverHealthAndRegistryCondition() {
        let snapshot = IOKitBatteryParser.snapshot(
            fromRegistryProperties: registry(condition: "RegistryCondition"),
            powerSourceDescription: powerSource(condition: "Check Battery", health: "Poor"),
            isLowPowerMode: false
        )
        XCTAssertEqual(snapshot.condition, "Check Battery")
    }

    func testConditionFallsBackToHealthThenRegistry() {
        let healthOnly = IOKitBatteryParser.snapshot(
            fromRegistryProperties: registry(condition: "RegistryCondition"),
            powerSourceDescription: powerSource(health: "Poor"),
            isLowPowerMode: false
        )
        XCTAssertEqual(healthOnly.condition, "Poor")

        let registryOnly = IOKitBatteryParser.snapshot(
            fromRegistryProperties: registry(condition: "Service Recommended"),
            powerSourceDescription: powerSource(),
            isLowPowerMode: false
        )
        XCTAssertEqual(registryOnly.condition, "Service Recommended")
    }

    func testNoBatteryWhenNotPresent() {
        let snapshot = IOKitBatteryParser.snapshot(
            fromRegistryProperties: registry(),
            powerSourceDescription: powerSource(present: false),
            isLowPowerMode: false
        )
        XCTAssertFalse(snapshot.hasBattery)
        XCTAssertNil(snapshot.designCapacity)
        XCTAssertNil(snapshot.systemChargePercent)
    }

    func testNoBatteryWhenDescriptionMissing() {
        let snapshot = IOKitBatteryParser.snapshot(
            fromRegistryProperties: registry(),
            powerSourceDescription: nil,
            isLowPowerMode: false
        )
        XCTAssertFalse(snapshot.hasBattery)
    }

    func testBatteryOnBatteryPower() {
        let snapshot = IOKitBatteryParser.snapshot(
            fromRegistryProperties: registry(rawCurrent: 3024),
            powerSourceDescription: powerSource(current: 60, charging: false, state: "Battery Power"),
            isLowPowerMode: false
        )
        XCTAssertTrue(snapshot.hasBattery)
        XCTAssertFalse(snapshot.isExternalConnected)
        XCTAssertFalse(snapshot.isCharging)
        XCTAssertEqual(BatteryPresentation.powerSourceText(snapshot), "Battery")
        XCTAssertEqual(BatteryPresentation.chargingStateText(snapshot), "On Battery")
    }

    func testMacOS26ObservedKeysFixture() {
        // Real-world values observed on macOS 26.3.1 (target Mac), anonymized:
        // MaxCapacity/CurrentCapacity are percentages; AppleRaw* are mAh.
        let props: [String: Any] = [
            "DesignCapacity": 6075,
            "MaxCapacity": 100,
            "CurrentCapacity": 63,
            "AppleRawMaxCapacity": 4399,
            "AppleRawCurrentCapacity": 2728,
            "CycleCount": 1058,
            "Temperature": 3129,
            "IsCharging": true,
            "ExternalConnected": true,
            "FullyCharged": false
        ]
        let desc: [String: Any] = [
            "Current Capacity": 63,
            "Max Capacity": 100,
            "Is Charging": 1,
            "Is Present": 1,
            "Is Charged": 0,
            "Power Source State": "AC Power",
            "BatteryHealth": "Poor",
            "BatteryHealthCondition": "Check Battery",
            "Type": "InternalBattery"
        ]
        let snapshot = IOKitBatteryParser.snapshot(
            fromRegistryProperties: props,
            powerSourceDescription: desc,
            isLowPowerMode: true
        )
        XCTAssertTrue(snapshot.hasBattery)
        XCTAssertEqual(snapshot.designCapacity!, 6075, accuracy: 0.0001)
        XCTAssertEqual(snapshot.rawMaxCapacity!, 4399, accuracy: 0.0001)
        XCTAssertEqual(snapshot.rawCurrentCapacity!, 2728, accuracy: 0.0001)
        XCTAssertEqual(snapshot.systemChargePercent!, 63, accuracy: 0.0001)
        XCTAssertEqual(snapshot.temperatureCelsius!, 39.75, accuracy: 0.001)
        XCTAssertEqual(snapshot.condition, "Check Battery")
        XCTAssertTrue(snapshot.isCharging)
        XCTAssertFalse(snapshot.isFullyCharged)
        XCTAssertTrue(snapshot.isExternalConnected)
        XCTAssertTrue(snapshot.isLowPowerMode)

        let reading = BatteryCalculator.reading(from: snapshot)
        XCTAssertEqual(reading.healthPercent!, 100.0 * 4399.0 / 6075.0, accuracy: 0.0001)
        XCTAssertEqual(reading.trueChargePercent!, 100.0 * 2728.0 / 6075.0, accuracy: 0.0001)
        XCTAssertEqual(reading.provenance, .raw)
        XCTAssertEqual(BatteryPresentation.menuBarPercentText(reading.trueChargePercent), "45%")
    }

    func testTemperatureConversion() {
        XCTAssertEqual(IOKitBatteryParser.temperatureCelsius(fromRaw: 3129)!, 39.75, accuracy: 0.001)
        XCTAssertEqual(IOKitBatteryParser.temperatureCelsius(fromRaw: 2731.5)!, 0.0, accuracy: 0.001)
        XCTAssertNil(IOKitBatteryParser.temperatureCelsius(fromRaw: 0))
        XCTAssertNil(IOKitBatteryParser.temperatureCelsius(fromRaw: -100))
        XCTAssertNil(IOKitBatteryParser.temperatureCelsius(fromRaw: 99999))
        XCTAssertNil(IOKitBatteryParser.temperatureCelsius(fromRaw: .nan))
        XCTAssertNil(IOKitBatteryParser.temperatureCelsius(fromRaw: nil))
    }

    func testFakeProviderProducesReadingThroughMonitorPipeline() async throws {
        struct FakeProvider: BatteryProvider {
            let snapshot: BatterySnapshot
            func readSnapshot() throws -> BatterySnapshot { snapshot }
        }
        // Pure provider protocol smoke check: the parser and calculator pipeline
        // accepts any BatteryProvider implementation without IOKit.
        let provider = FakeProvider(snapshot: BatterySnapshot(
            designCapacity: 6000,
            rawMaxCapacity: 5040,
            rawCurrentCapacity: 3528,
            systemChargePercent: 70
        ))
        let snapshot = try provider.readSnapshot()
        let reading = BatteryCalculator.reading(from: snapshot)
        XCTAssertEqual(reading.trueChargePercent!, 58.8, accuracy: 0.0001)
    }

    func testLiveProviderOnCurrentMachineIfBatteryExists() throws {
        // Non-hermetic smoke check for the real IOKit provider. Skips gracefully on
        // machines without a battery; on a Mac with a battery it must return a
        // present snapshot with a finite system charge.
        guard let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue() else {
            throw XCTSkip("IOPSCopyPowerSourcesInfo unavailable in test environment")
        }
        let sources = IOPSCopyPowerSourcesList(info)?.takeRetainedValue() as? [CFTypeRef] ?? []
        let hasInternalBattery = sources.contains { source in
            guard let unmanaged = IOPSGetPowerSourceDescription(info, source) else { return false }
            let dict = unmanaged.takeUnretainedValue() as? [String: Any]
            return (dict?["Type"] as? String) == "InternalBattery"
        }
        guard hasInternalBattery else {
            throw XCTSkip("No internal battery on this machine")
        }

        let snapshot = try IOKitBatteryProvider().readSnapshot()
        XCTAssertTrue(snapshot.hasBattery)
        if let system = snapshot.systemChargePercent {
            XCTAssertGreaterThanOrEqual(system, 0)
            XCTAssertLessThanOrEqual(system, 100)
        }
        let reading = BatteryCalculator.reading(from: snapshot)
        XCTAssertNotEqual(reading.provenance, .unavailable)
    }
}
