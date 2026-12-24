import XCTest
import AppKit
import ServiceManagement
@testable import TrueCharge

final class BatteryPresentationTests: XCTestCase {
    private let posix = Locale(identifier: "en_US_POSIX")

    private func reading(
        design: Double? = 6000,
        max: Double? = 5040,
        current: Double? = 3528,
        system: Double? = 70,
        charging: Bool = false,
        fullyCharged: Bool = false,
        external: Bool = true
    ) -> BatteryReading {
        let snapshot = BatterySnapshot(
            designCapacity: design,
            rawMaxCapacity: max,
            rawCurrentCapacity: current,
            isCharging: charging,
            isFullyCharged: fullyCharged,
            isExternalConnected: external,
            systemChargePercent: system
        )
        return BatteryCalculator.reading(from: snapshot)
    }

    // MARK: - Formatting

    func testPercentFormatting() {
        XCTAssertEqual(BatteryPresentation.percentText(58.8, maxFractionDigits: 1, locale: posix), "58.8%")
        XCTAssertEqual(BatteryPresentation.percentText(70.0, maxFractionDigits: 1, locale: posix), "70%")
        XCTAssertEqual(BatteryPresentation.percentText(58.76, maxFractionDigits: 1, locale: posix), "58.8%")
        XCTAssertEqual(BatteryPresentation.percentText(120.0, maxFractionDigits: 1, locale: posix), "100%")
        XCTAssertEqual(BatteryPresentation.percentText(-5.0, maxFractionDigits: 1, locale: posix), "0%")
        XCTAssertNil(BatteryPresentation.percentText(nil, maxFractionDigits: 1, locale: posix))
        XCTAssertNil(BatteryPresentation.percentText(.nan, maxFractionDigits: 1, locale: posix))
    }

    func testMenuBarPercentIsIntegerAndClamped() {
        XCTAssertEqual(BatteryPresentation.menuBarPercentText(58.8, locale: posix), "59%")
        XCTAssertEqual(BatteryPresentation.menuBarPercentText(70.0, locale: posix), "70%")
        XCTAssertEqual(BatteryPresentation.menuBarPercentText(100.4, locale: posix), "100%")
        XCTAssertEqual(BatteryPresentation.menuBarPercentText(-3, locale: posix), "0%")
        XCTAssertEqual(BatteryPresentation.menuBarPercentText(nil, locale: posix), "--%")
        XCTAssertEqual(BatteryPresentation.menuBarRoundedValue(58.8), 59)
        XCTAssertNil(BatteryPresentation.menuBarRoundedValue(nil))
    }

    func testDropdownPercentAllowsOneDecimal() {
        XCTAssertEqual(BatteryPresentation.dropdownPercentText(58.8, locale: posix), "58.8%")
        XCTAssertEqual(BatteryPresentation.dropdownPercentText(70.0, locale: posix), "70%")
        XCTAssertEqual(BatteryPresentation.dropdownPercentText(84.0, locale: posix), "84%")
        XCTAssertEqual(BatteryPresentation.dropdownPercentText(nil, locale: posix), "Unavailable")
    }

    func testCapacityFormatting() {
        XCTAssertEqual(BatteryPresentation.mAhText(6000, locale: posix), "6,000 mAh")
        XCTAssertEqual(BatteryPresentation.mAhText(3528, locale: posix), "3,528 mAh")
        XCTAssertEqual(BatteryPresentation.mAhText(5040.5, locale: posix), "5,040.5 mAh")
        XCTAssertEqual(BatteryPresentation.mAhText(nil, locale: posix), "Unavailable")
        XCTAssertEqual(BatteryPresentation.mAhText(-1, locale: posix), "Unavailable")
        XCTAssertEqual(BatteryPresentation.mAhText(.nan, locale: posix), "Unavailable")
        XCTAssertEqual(BatteryPresentation.integerText(1058, locale: posix), "1,058")
        XCTAssertEqual(BatteryPresentation.integerText(nil, locale: posix), "Unavailable")
    }

    func testTemperatureFormatting() {
        XCTAssertEqual(BatteryPresentation.temperatureText(39.75, locale: posix), "39.8°C")
        XCTAssertEqual(BatteryPresentation.temperatureText(nil, locale: posix), "Unavailable")
        XCTAssertEqual(BatteryPresentation.temperatureText(.infinity, locale: posix), "Unavailable")
    }

    // MARK: - State text

    func testPowerSourceAndChargingStateText() {
        let charging = BatterySnapshot(hasBattery: true, isCharging: true, isFullyCharged: false, isExternalConnected: true)
        XCTAssertEqual(BatteryPresentation.powerSourceText(charging), "Power Adapter")
        XCTAssertEqual(BatteryPresentation.chargingStateText(charging), "Charging")
        XCTAssertTrue(BatteryPresentation.isPluggedIn(charging))

        let fully = BatterySnapshot(hasBattery: true, isCharging: true, isFullyCharged: true, isExternalConnected: true)
        XCTAssertEqual(BatteryPresentation.chargingStateText(fully), "Fully Charged")
        XCTAssertTrue(BatteryPresentation.isPluggedIn(fully), "Fully charged while plugged in must show the bolt")

        let notCharging = BatterySnapshot(hasBattery: true, isCharging: false, isFullyCharged: false, isExternalConnected: true)
        XCTAssertEqual(BatteryPresentation.chargingStateText(notCharging), "Not Charging")
        XCTAssertTrue(BatteryPresentation.isPluggedIn(notCharging), "Plugged in but not charging must show the bolt")

        let onBattery = BatterySnapshot(hasBattery: true, isCharging: false, isExternalConnected: false)
        XCTAssertEqual(BatteryPresentation.powerSourceText(onBattery), "Battery")
        XCTAssertEqual(BatteryPresentation.chargingStateText(onBattery), "On Battery")
        XCTAssertFalse(BatteryPresentation.isPluggedIn(onBattery))

        let none = BatterySnapshot(hasBattery: false)
        XCTAssertEqual(BatteryPresentation.powerSourceText(none), "No Battery")
        XCTAssertEqual(BatteryPresentation.chargingStateText(none), "Unavailable")
        XCTAssertFalse(BatteryPresentation.isPluggedIn(none))
        XCTAssertFalse(BatteryPresentation.isPluggedIn(nil))
        XCTAssertEqual(BatteryPresentation.powerSourceText(nil), "No Battery")
    }

    func testCriticallyLowThresholdUsesSystemCharge() {
        XCTAssertTrue(BatteryPresentation.isCriticallyLow(systemCharge: 10))
        XCTAssertTrue(BatteryPresentation.isCriticallyLow(systemCharge: 9.9))
        XCTAssertTrue(BatteryPresentation.isCriticallyLow(systemCharge: 0))
        XCTAssertFalse(BatteryPresentation.isCriticallyLow(systemCharge: 10.1))
        XCTAssertFalse(BatteryPresentation.isCriticallyLow(systemCharge: nil))
        XCTAssertFalse(BatteryPresentation.isCriticallyLow(systemCharge: -1))
        XCTAssertFalse(BatteryPresentation.isCriticallyLow(systemCharge: 101))
    }

    func testIsAtFullChargeUsesSystemStateNotTrueCharge() {
        let degradedFull = reading(design: 6000, max: 5040, current: 4620, system: 100, fullyCharged: true, external: true)
        XCTAssertEqual(degradedFull.trueChargePercent ?? 0, 77.0, accuracy: 0.1)
        XCTAssertTrue(BatteryPresentation.isAtFullCharge(degradedFull.snapshot))

        let systemFull = BatterySnapshot(hasBattery: true, isFullyCharged: false, systemChargePercent: 100)
        XCTAssertTrue(BatteryPresentation.isAtFullCharge(systemFull))

        XCTAssertFalse(BatteryPresentation.isAtFullCharge(reading(system: 99).snapshot))
        XCTAssertFalse(BatteryPresentation.isAtFullCharge(BatterySnapshot(hasBattery: false, systemChargePercent: 100)))
        XCTAssertFalse(BatteryPresentation.isAtFullCharge(nil))
    }

    // MARK: - Header and accessibility labels

    func testHeaderValueShowsAboveDesignAndFallbackAnnotations() {
        let above = reading(design: 5000, max: 5500, current: 5400, system: 98)
        let resolvedAbove = BatteryCalculator.resolve(above, mode: .trueCharge)
        XCTAssertEqual(
            BatteryPresentation.headerValueText(resolved: resolvedAbove, reading: above, mode: .trueCharge, locale: posix),
            "100% (above design)"
        )

        let fallback = reading(design: nil, max: 5040, current: 3528, system: 70)
        let resolvedFallback = BatteryCalculator.resolve(fallback, mode: .trueCharge)
        XCTAssertEqual(
            BatteryPresentation.headerValueText(resolved: resolvedFallback, reading: fallback, mode: .trueCharge, locale: posix),
            "70% (system fallback)"
        )

        let unavailable = BatteryCalculator.resolve(reading(design: nil, max: nil, current: nil, system: nil), mode: .trueCharge)
        XCTAssertEqual(
            BatteryPresentation.headerValueText(resolved: unavailable, reading: nil, mode: .trueCharge, locale: posix),
            "Unavailable"
        )
    }

    func testAccessibilityLabelContents() {
        let reading = reading(charging: false)
        let trueLabel = BatteryPresentation.accessibilityLabel(reading: reading, mode: .trueCharge, locale: posix)
        XCTAssertTrue(trueLabel.contains("True Charge 58.8%"))
        XCTAssertTrue(trueLabel.contains("System Charge 70%"))
        XCTAssertTrue(trueLabel.contains("True Charge displayed 59%"))
        XCTAssertTrue(trueLabel.contains("Not Charging"))

        let staleLabel = BatteryPresentation.accessibilityLabel(reading: reading.markedStale(), mode: .trueCharge, locale: posix)
        XCTAssertTrue(staleLabel.contains("stale data"))

        let systemLabel = BatteryPresentation.accessibilityLabel(reading: reading, mode: .systemCharge, locale: posix)
        XCTAssertTrue(systemLabel.contains("System Charge displayed 70%"))

        let noBattery = BatteryPresentation.accessibilityLabel(reading: nil, mode: .trueCharge, locale: posix)
        XCTAssertEqual(noBattery, "Battery unavailable")
    }

    func testUnavailableAndEstimatedAnnotationsInTrueChargeValue() {
        let estimated = reading(current: nil, system: 70)
        XCTAssertEqual(
            BatteryPresentation.trueChargeValueText(estimated, locale: posix),
            "58.8% (estimated)"
        )
        let unavailable = reading(design: nil, max: nil, current: nil, system: nil)
        XCTAssertEqual(
            BatteryPresentation.trueChargeValueText(unavailable, locale: posix),
            "Unavailable"
        )
    }

    // MARK: - Icon renderer

    func testNormalIconIsTemplate() {
        let image = BatteryIconRenderer.icon(
            chargeFraction: 0.588,
            isCharging: false,
            lowPowerMode: false,
            criticallyLow: false,
            appearance: NSAppearance(named: .aqua)!
        )
        XCTAssertTrue(image.isTemplate, "Normal state should follow menu bar appearance via template rendering")
        XCTAssertEqual(image.size, BatteryIconRenderer.iconSize)
    }

    func testLowPowerModeAndCriticalStatesAreColoredNonTemplate() {
        let lpm = BatteryIconRenderer.icon(
            chargeFraction: 0.5,
            isCharging: false,
            lowPowerMode: true,
            criticallyLow: false,
            appearance: NSAppearance(named: .aqua)!
        )
        XCTAssertFalse(lpm.isTemplate)

        let critical = BatteryIconRenderer.icon(
            chargeFraction: 0.1,
            isCharging: false,
            lowPowerMode: true,
            criticallyLow: true,
            appearance: NSAppearance(named: .darkAqua)!
        )
        XCTAssertFalse(critical.isTemplate)

        let charging = BatteryIconRenderer.icon(
            chargeFraction: nil,
            isCharging: true,
            lowPowerMode: false,
            criticallyLow: false,
            appearance: NSAppearance(named: .aqua)!
        )
        XCTAssertTrue(charging.isTemplate)
        XCTAssertEqual(charging.size, BatteryIconRenderer.iconSize)
    }

    func testFullyChargedIconIsGreenOutlinedNonTemplate() {
        let fullyCharged = BatteryIconRenderer.icon(
            chargeFraction: 0.77,
            isCharging: false,
            lowPowerMode: false,
            criticallyLow: false,
            isFullyCharged: true,
            appearance: NSAppearance(named: .aqua)!
        )
        XCTAssertFalse(fullyCharged.isTemplate, "Green outline requires a non-template colored image")
        XCTAssertEqual(fullyCharged.size, BatteryIconRenderer.iconSize)
    }

    // MARK: - Low Power Mode controller

    func testLowPowerModeCommands() {
        XCTAssertEqual(LowPowerModeController.pmsetArguments(enabled: true), ["-a", "lowpowermode", "1"])
        XCTAssertEqual(LowPowerModeController.pmsetArguments(enabled: false), ["-a", "lowpowermode", "0"])
        XCTAssertEqual(
            LowPowerModeController.shellCommand(enabled: true),
            "/usr/bin/pmset -a lowpowermode 1"
        )
        XCTAssertEqual(
            LowPowerModeController.appleScript(enabled: false),
            "do shell script \"/usr/bin/pmset -a lowpowermode 0\" with administrator privileges"
        )
    }

    // MARK: - Preferences

    @MainActor
    func testPreferencesDefaultsAndPersistence() throws {
        let suiteName = "com.mriziq.tests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let first = Preferences(defaults: defaults)
        XCTAssertEqual(first.displayMode, .trueCharge)
        XCTAssertTrue(first.showPercentage)

        first.displayMode = .systemCharge
        first.showPercentage = false

        let second = Preferences(defaults: defaults)
        XCTAssertEqual(second.displayMode, .systemCharge)
        XCTAssertFalse(second.showPercentage)
    }

    @MainActor
    func testPreferencesDefaultsWhenUnset() throws {
        let suiteName = "com.mriziq.tests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let prefs = Preferences(defaults: defaults)
        XCTAssertEqual(prefs.displayMode, .trueCharge)
        XCTAssertTrue(prefs.showPercentage)
        XCTAssertNil(prefs.launchAtLoginError)
    }

    func testLaunchAtLoginRegistrationLifecycle() throws {
        let service = SMAppService.mainApp
        let originalStatus = service.status
        let wasRegistered = originalStatus == .enabled || originalStatus == .requiresApproval
        defer {
            if !wasRegistered && (service.status == .enabled || service.status == .requiresApproval) {
                try? service.unregister()
            }
        }

        if !wasRegistered {
            do {
                try service.register()
            } catch {
                throw XCTSkip("SMAppService registration unavailable in this test environment: \(error)")
            }
        }
        let status = service.status
        XCTAssertTrue(
            status == .enabled || status == .requiresApproval || status == .notFound,
            "Unexpected SMAppService status: \(status.rawValue)"
        )
        if !wasRegistered {
            try service.unregister()
            XCTAssertNotEqual(service.status, .enabled)
        }
    }

    // MARK: - Menu row layout

    @MainActor
    func testMenuRowLayoutsExposeValueOnlyForHeaderAndPairRows() {
        func fields(_ style: MenuRowView.Style) -> [NSTextField] {
            let row = MenuRowView(style: style)
            row.frame = NSRect(x: 0, y: 0, width: MenuRowView.width, height: 22)
            row.configure(title: "Battery Health", value: "84%")
            row.frame = NSRect(x: 0, y: 0, width: MenuRowView.width, height: 22)
            return row.subviews.compactMap { $0 as? NSTextField }
        }

        let header = fields(.header)
        XCTAssertEqual(header.count, 2)
        XCTAssertGreaterThan(header[0].frame.width, 0)
        XCTAssertGreaterThan(header[1].frame.width, 0, "Header must show the selected percentage")
        XCTAssertEqual(header[1].stringValue, "84%")

        let pair = fields(.pair)
        XCTAssertEqual(pair.count, 2)
        XCTAssertGreaterThan(pair[1].frame.width, 0)
        XCTAssertLessThanOrEqual(pair[1].frame.maxX, MenuRowView.width)
        XCTAssertGreaterThanOrEqual(pair[0].frame.minX, 0)

        let single = fields(.single)
        XCTAssertEqual(single.count, 2)
        XCTAssertTrue(single[1].isHidden, "Single-line rows do not expose a value field")
    }
}
