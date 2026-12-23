import XCTest
@testable import TrueCharge

final class BatteryCalculatorTests: XCTestCase {
    private func snapshot(
        design: Double? = 6000,
        max: Double? = 5040,
        current: Double? = 3528,
        system: Double? = 70,
        charging: Bool = false,
        fullyCharged: Bool = false,
        external: Bool = true,
        hasBattery: Bool = true
    ) -> BatterySnapshot {
        BatterySnapshot(
            hasBattery: hasBattery,
            designCapacity: design,
            rawMaxCapacity: max,
            rawCurrentCapacity: current,
            isCharging: charging,
            isFullyCharged: fullyCharged,
            isExternalConnected: external,
            systemChargePercent: system
        )
    }

    // MARK: - Spec example

    func testSpecExampleProducesHealthAndTrueCharge() {
        let reading = BatteryCalculator.reading(from: snapshot())
        XCTAssertEqual(reading.healthPercent!, 84.0, accuracy: 0.0001)
        XCTAssertEqual(reading.trueChargePercent!, 58.8, accuracy: 0.0001)
        XCTAssertFalse(reading.trueChargeIsEstimated)
        XCTAssertEqual(reading.provenance, .raw)

        let trueMode = BatteryCalculator.resolve(reading, mode: .trueCharge)
        XCTAssertEqual(trueMode.percent!, 58.8, accuracy: 0.0001)
        XCTAssertEqual(BatteryPresentation.menuBarPercentText(trueMode.percent), "59%")
        XCTAssertEqual(BatteryPresentation.dropdownPercentText(trueMode.percent), "58.8%")

        let systemMode = BatteryCalculator.resolve(reading, mode: .systemCharge)
        XCTAssertEqual(systemMode.percent!, 70.0, accuracy: 0.0001)
        XCTAssertEqual(BatteryPresentation.dropdownPercentText(systemMode.percent), "70%")
    }

    // MARK: - Boundary charge levels

    func testZeroPercent() {
        let reading = BatteryCalculator.reading(from: snapshot(current: 0, system: 0))
        XCTAssertEqual(reading.trueChargePercent!, 0.0, accuracy: 0.0001)
        XCTAssertEqual(reading.provenance, .raw)
        XCTAssertEqual(BatteryPresentation.menuBarPercentText(reading.trueChargePercent), "0%")
    }

    func testHundredPercent() {
        let reading = BatteryCalculator.reading(from: snapshot(current: 5040, system: 100))
        XCTAssertEqual(reading.trueChargePercent!, 84.0, accuracy: 0.0001)
        XCTAssertEqual(BatteryPresentation.menuBarPercentText(reading.trueChargePercent), "84%")
    }

    func testDegradedBattery() {
        let s = snapshot(design: 6000, max: 3000, current: 1500, system: 50)
        let reading = BatteryCalculator.reading(from: s)
        XCTAssertEqual(reading.healthPercent!, 50.0, accuracy: 0.0001)
        XCTAssertEqual(reading.trueChargePercent!, 25.0, accuracy: 0.0001)
        XCTAssertEqual(reading.provenance, .raw)

        let segments = try! XCTUnwrap(BatteryCalculator.capacitySegments(for: reading))
        XCTAssertEqual(segments.chargedFraction, 0.25, accuracy: 0.0001)
        XCTAssertEqual(segments.availableFraction, 0.25, accuracy: 0.0001)
        XCTAssertEqual(segments.degradedFraction, 0.50, accuracy: 0.0001)
        XCTAssertNil(segments.aboveDesignCapacity)
        XCTAssertNil(segments.aboveDesignChargePercent)
        XCTAssertEqual(
            segments.chargedFraction + segments.availableFraction + segments.degradedFraction,
            1.0,
            accuracy: 0.0001
        )
    }

    // MARK: - Unavailable / fallback data

    func testMissingKeysUseEstimatedFallbackWhenHealthAndSystemExist() {
        let s = snapshot(max: 5040, current: nil, system: 70)
        let reading = BatteryCalculator.reading(from: s)
        XCTAssertEqual(reading.healthPercent!, 84.0, accuracy: 0.0001)
        XCTAssertEqual(reading.trueChargePercent!, 58.8, accuracy: 0.0001)
        XCTAssertTrue(reading.trueChargeIsEstimated)
        XCTAssertEqual(reading.provenance, .estimated)

        let text = BatteryPresentation.trueChargeValueText(reading, locale: Locale(identifier: "en_US_POSIX"))
        XCTAssertEqual(text, "58.8% (estimated)")
    }

    func testMissingDesignFallsBackToSystemChargeExplicitly() {
        let s = snapshot(design: nil, max: 5040, current: 3528, system: 70)
        let reading = BatteryCalculator.reading(from: s)
        XCTAssertNil(reading.healthPercent)
        XCTAssertNil(reading.trueChargePercent)
        XCTAssertEqual(reading.provenance, .systemFallback)

        let resolved = BatteryCalculator.resolve(reading, mode: .trueCharge)
        XCTAssertEqual(resolved.percent!, 70.0, accuracy: 0.0001)
        XCTAssertEqual(resolved.provenance, .systemFallback)

        let locale = Locale(identifier: "en_US_POSIX")
        XCTAssertEqual(
            BatteryPresentation.headerValueText(resolved: resolved, reading: reading, mode: .trueCharge, locale: locale),
            "70% (system fallback)"
        )
        let label = BatteryPresentation.accessibilityLabel(reading: reading, mode: .trueCharge, locale: locale)
        XCTAssertTrue(label.contains("showing System Charge as fallback"))
        XCTAssertTrue(label.contains("System Charge 70%"))
    }

    func testAllMissingValuesUnavailable() {
        let s = snapshot(design: nil, max: nil, current: nil, system: nil)
        let reading = BatteryCalculator.reading(from: s)
        XCTAssertEqual(reading.provenance, .unavailable)
        let resolved = BatteryCalculator.resolve(reading, mode: .trueCharge)
        XCTAssertNil(resolved.percent)
        XCTAssertEqual(BatteryPresentation.menuBarPercentText(resolved.percent), "--%")
        XCTAssertEqual(BatteryPresentation.dropdownPercentText(resolved.percent), "Unavailable")
    }

    func testZeroDesignCapacityIsRejected() {
        let s = snapshot(design: 0, max: 5040, current: 3528, system: 70)
        let reading = BatteryCalculator.reading(from: s)
        XCTAssertNil(reading.healthPercent)
        XCTAssertNil(reading.trueChargePercent)
        XCTAssertEqual(reading.provenance, .systemFallback)
        XCTAssertEqual(BatteryCalculator.resolve(reading, mode: .trueCharge).percent!, 70.0, accuracy: 0.0001)
        XCTAssertNil(BatteryCalculator.capacitySegments(for: reading))
    }

    func testNegativeAndNonFiniteValuesAreRejected() {
        XCTAssertNil(BatteryCalculator.validatedDesignCapacity(-1))
        XCTAssertNil(BatteryCalculator.validatedDesignCapacity(.nan))
        XCTAssertNil(BatteryCalculator.validatedDesignCapacity(.infinity))
        XCTAssertNil(BatteryCalculator.validatedMaxCapacity(10000, design: 6000))
        XCTAssertNil(BatteryCalculator.validatedCurrentCapacity(-1, maxCapacity: 5040))
        XCTAssertNil(BatteryCalculator.validatedCurrentCapacity(.nan, maxCapacity: 5040))
        XCTAssertNil(BatteryCalculator.validatedSystemCharge(-0.1))
        XCTAssertNil(BatteryCalculator.validatedSystemCharge(100.1))
        XCTAssertNil(BatteryCalculator.validatedSystemCharge(.infinity))

        let s = snapshot(design: 6000, max: -5040, current: -3528, system: 70)
        let reading = BatteryCalculator.reading(from: s)
        XCTAssertNil(reading.healthPercent)
        XCTAssertNil(reading.trueChargePercent)
        XCTAssertEqual(reading.provenance, .systemFallback)
    }

    // MARK: - Rejecting percentage values masquerading as mAh

    func testPercentValueInRawCurrentIsRejected() {
        // On some macOS versions CurrentCapacity is 0...100 rather than mAh. If the
        // provider accidentally handed us 63 (percent) as if it were mAh, the
        // cross-check against systemCharge must reject it.
        let s = snapshot(design: 6075, max: 4399, current: 63, system: 63)
        let reading = BatteryCalculator.reading(from: s)
        XCTAssertTrue(reading.trueChargeIsEstimated)
        XCTAssertEqual(reading.trueChargePercent!, 63.0 * (4399.0 / 6075.0), accuracy: 0.0001)
        XCTAssertEqual(reading.provenance, .estimated)
        XCTAssertNil(BatteryCalculator.capacitySegments(for: reading))
    }

    func testPercentValueInRawMaxIsRejectedByRatios() {
        // MaxCapacity = 100 (percent) with designCapacity 6075.
        let s = snapshot(design: 6075, max: 100, current: 63, system: 63)
        let reading = BatteryCalculator.reading(from: s)
        XCTAssertNil(reading.healthPercent)
        XCTAssertNil(reading.trueChargePercent)
        XCTAssertEqual(reading.provenance, .systemFallback)
    }

    func testCurrentExceedingMaxIsRejected() {
        let s = snapshot(design: 6000, max: 5000, current: 6000, system: 100)
        let reading = BatteryCalculator.reading(from: s)
        XCTAssertTrue(reading.trueChargeIsEstimated)
        XCTAssertEqual(reading.trueChargePercent!, 5000.0 / 6000.0 * 100.0, accuracy: 0.0001)
        XCTAssertEqual(reading.provenance, .estimated)
    }

    // MARK: - Above design capacity

    func testAboveDesignCapacity() {
        let s = snapshot(design: 5000, max: 5500, current: 5400, system: 98)
        let reading = BatteryCalculator.reading(from: s)
        XCTAssertEqual(reading.healthPercent!, 110.0, accuracy: 0.0001)
        XCTAssertEqual(reading.trueChargePercent!, 108.0, accuracy: 0.0001)
        XCTAssertEqual(reading.provenance, .raw)

        let resolved = BatteryCalculator.resolve(reading, mode: .trueCharge)
        XCTAssertEqual(resolved.percent!, 108.0, accuracy: 0.0001)
        XCTAssertEqual(resolved.clampedPercent!, 100.0, accuracy: 0.0001)
        XCTAssertEqual(BatteryPresentation.menuBarPercentText(resolved.percent), "100%")

        let locale = Locale(identifier: "en_US_POSIX")
        XCTAssertEqual(
            BatteryPresentation.trueChargeValueText(reading, locale: locale),
            "100% (above design)"
        )
        XCTAssertEqual(
            BatteryPresentation.headerValueText(resolved: resolved, reading: reading, mode: .trueCharge, locale: locale),
            "100% (above design)"
        )

        let segments = try! XCTUnwrap(BatteryCalculator.capacitySegments(for: reading))
        XCTAssertEqual(segments.chargedFraction, 5400.0 / 5500.0, accuracy: 0.0001)
        XCTAssertEqual(segments.availableFraction, 100.0 / 5500.0, accuracy: 0.0001)
        XCTAssertEqual(segments.degradedFraction, 0.0, accuracy: 0.0001)
        XCTAssertEqual(segments.aboveDesignCapacity!, 500.0, accuracy: 0.0001)
        XCTAssertEqual(segments.aboveDesignChargePercent!, 108.0, accuracy: 0.0001)
    }

    func testNoBatterySnapshotIsUnavailable() {
        let s = snapshot(design: nil, max: nil, current: nil, system: nil, hasBattery: false)
        let reading = BatteryCalculator.reading(from: s)
        XCTAssertFalse(reading.hasBattery)
        XCTAssertEqual(reading.provenance, .unavailable)
        XCTAssertNil(reading.trueChargePercent)
        XCTAssertNil(BatteryCalculator.capacitySegments(for: reading))
        XCTAssertFalse(BatteryPresentation.isActivelyCharging(s))
        XCTAssertEqual(BatteryPresentation.powerSourceText(s), "No Battery")
    }

    // MARK: - Clamping and stale state

    func testClampedDisplayPreservesRawDiagnostics() {
        XCTAssertEqual(BatteryCalculator.clampedPercent(120), 100)
        XCTAssertEqual(BatteryCalculator.clampedPercent(-5), 0)
        XCTAssertNil(BatteryCalculator.clampedPercent(.nan))
        XCTAssertNil(BatteryCalculator.clampedPercent(nil))
    }

    func testMarkedStalePreservesSnapshotAndTimestamp() {
        let date = Date(timeIntervalSince1970: 1_000)
        let s = BatterySnapshot(timestamp: date, designCapacity: 6000, rawMaxCapacity: 5040, rawCurrentCapacity: 3528, systemChargePercent: 70)
        let reading = BatteryCalculator.reading(from: s)
        let stale = reading.markedStale()
        XCTAssertTrue(stale.isStale)
        XCTAssertEqual(stale.snapshot.timestamp, date)
        XCTAssertEqual(stale.trueChargePercent!, 58.8, accuracy: 0.0001)
    }
}
