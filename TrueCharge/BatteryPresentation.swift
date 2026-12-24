import Foundation

/// Pure presentation helpers: number formatting, clamping, labels and state text.
enum BatteryPresentation {
    /// System charge at or below this value is presented as critically low.
    static let criticallyLowThreshold = 10.0
    static let unavailable = "Unavailable"

    // MARK: - Formatting

    private static func decimalFormatter(fractionDigits: Int, minFractionDigits: Int = 0, locale: Locale) -> NumberFormatter {
        let formatter = NumberFormatter()
        formatter.locale = locale
        formatter.numberStyle = .decimal
        formatter.usesGroupingSeparator = true
        formatter.minimumFractionDigits = minFractionDigits
        formatter.maximumFractionDigits = fractionDigits
        return formatter
    }

    /// Formats a percentage that is already expressed on a 0...100 scale.
    /// Values are clamped to 0...100 for display; non-finite or nil values return nil.
    static func percentText(
        _ rawValue: Double?,
        maxFractionDigits: Int,
        minFractionDigits: Int = 0,
        locale: Locale = .current
    ) -> String? {
        guard let clamped = BatteryCalculator.clampedPercent(rawValue) else { return nil }
        let formatter = decimalFormatter(fractionDigits: maxFractionDigits, minFractionDigits: minFractionDigits, locale: locale)
        let number = formatter.string(from: NSNumber(value: clamped)) ?? "\(clamped)"
        return "\(number)%"
    }

    /// Menu bar percentage: nearest integer, clamped to 0...100.
    static func menuBarPercentText(_ rawValue: Double?, locale: Locale = .current) -> String {
        guard let clamped = BatteryCalculator.clampedPercent(rawValue) else { return "--%" }
        return percentText(clamped.rounded(), maxFractionDigits: 0, locale: locale) ?? "--%"
    }

    /// Dropdown percentage: up to one decimal place (e.g. 58.8%, 70%), clamped to 0...100.
    static func dropdownPercentText(_ rawValue: Double?, locale: Locale = .current) -> String {
        percentText(rawValue, maxFractionDigits: 1, locale: locale) ?? unavailable
    }

    static func menuBarRoundedValue(_ rawValue: Double?) -> Int? {
        guard let clamped = BatteryCalculator.clampedPercent(rawValue) else { return nil }
        return Int(clamped.rounded())
    }

    /// Formats a capacity in mAh with grouping. Invalid values return nil.
    static func mAhValueText(_ rawValue: Double?, locale: Locale = .current) -> String? {
        guard let value = rawValue, value.isFinite, value >= 0 else { return nil }
        let formatter = decimalFormatter(fractionDigits: 2, minFractionDigits: 0, locale: locale)
        formatter.usesGroupingSeparator = true
        let number = formatter.string(from: NSNumber(value: value)) ?? "\(value)"
        return "\(number) mAh"
    }

    static func mAhText(_ rawValue: Double?, locale: Locale = .current) -> String {
        mAhValueText(rawValue, locale: locale) ?? unavailable
    }

    static func integerText(_ value: Int?, locale: Locale = .current) -> String {
        guard let value else { return unavailable }
        let formatter = decimalFormatter(fractionDigits: 0, locale: locale)
        return formatter.string(from: NSNumber(value: value)) ?? "\(value)"
    }

    static func wattsText(_ rawValue: Double?, locale: Locale = .current) -> String {
        guard let watts = rawValue, watts.isFinite, watts >= 0 else { return unavailable }
        let fractionDigits = watts >= 1 ? 1 : 2
        let formatter = decimalFormatter(
            fractionDigits: fractionDigits,
            minFractionDigits: fractionDigits,
            locale: locale
        )
        let number = formatter.string(from: NSNumber(value: watts)) ?? "\(watts)"
        return "\(number) W"
    }

    static func temperatureText(_ celsius: Double?, locale: Locale = .current) -> String {
        guard let celsius, celsius.isFinite else { return unavailable }
        let formatter = decimalFormatter(fractionDigits: 1, locale: locale)
        let number = formatter.string(from: NSNumber(value: celsius)) ?? "\(celsius)"
        return "\(number)°C"
    }

    // MARK: - State text

    static func isCriticallyLow(systemCharge: Double?) -> Bool {
        guard let charge = BatteryCalculator.validatedSystemCharge(systemCharge) else { return false }
        return charge <= criticallyLowThreshold
    }

    static func isPluggedIn(_ snapshot: BatterySnapshot?) -> Bool {
        guard let snapshot, snapshot.hasBattery else { return false }
        return snapshot.isExternalConnected
    }

    /// True when the battery itself is fully charged (system reports 100%),
    /// independent of the displayed True Charge percentage.
    static func isAtFullCharge(_ snapshot: BatterySnapshot?) -> Bool {
        guard let snapshot, snapshot.hasBattery else { return false }
        if snapshot.isFullyCharged { return true }
        guard let system = BatteryCalculator.validatedSystemCharge(snapshot.systemChargePercent) else {
            return false
        }
        return system >= 100.0
    }

    static func powerSourceText(_ snapshot: BatterySnapshot?) -> String {
        guard let snapshot, snapshot.hasBattery else { return "No Battery" }
        return snapshot.isExternalConnected ? "Power Adapter" : "Battery"
    }

    static func chargingStateText(_ snapshot: BatterySnapshot?) -> String {
        guard let snapshot, snapshot.hasBattery else { return unavailable }
        if snapshot.isFullyCharged { return "Fully Charged" }
        if snapshot.isCharging { return "Charging" }
        if snapshot.isExternalConnected { return "Not Charging" }
        return "On Battery"
    }

    // MARK: - Labels

    /// Dropdown value for True Charge, including estimation and above-design annotations.
    static func trueChargeValueText(_ reading: BatteryReading, locale: Locale = .current) -> String {
        guard let trueCharge = reading.trueChargePercent else { return unavailable }
        var text = dropdownPercentText(trueCharge, locale: locale)
        if reading.trueChargeIsEstimated {
            text += " (estimated)"
        }
        if trueCharge > 100.0 {
            text += " (above design)"
        }
        return text
    }

    /// Value shown in the dropdown header for the currently selected display mode.
    static func headerValueText(
        resolved: ResolvedCharge,
        reading: BatteryReading?,
        mode: ChargeDisplayMode,
        locale: Locale = .current
    ) -> String {
        guard let percent = resolved.percent else { return unavailable }
        var text = dropdownPercentText(percent, locale: locale)
        if percent > 100.0 {
            text += " (above design)"
        }
        if resolved.provenance == .systemFallback && mode == .trueCharge {
            text += " (system fallback)"
        }
        return text
    }

    /// Accessibility label containing true charge, system charge and charging state.
    static func accessibilityLabel(
        reading: BatteryReading?,
        mode: ChargeDisplayMode,
        locale: Locale = .current
    ) -> String {
        guard let reading, reading.hasBattery else {
            return "Battery unavailable"
        }

        var parts: [String] = []

        if let trueCharge = reading.trueChargePercent {
            var text = "True Charge \(dropdownPercentText(trueCharge, locale: locale))"
            if reading.trueChargeIsEstimated { text += " (estimated)" }
            if trueCharge > 100.0 { text += " (above design)" }
            parts.append(text)
        } else if reading.systemChargePercent != nil {
            parts.append("True Charge unavailable, showing System Charge as fallback")
        } else {
            parts.append("True Charge unavailable")
        }

        if let system = reading.systemChargePercent {
            parts.append("System Charge \(dropdownPercentText(system, locale: locale))")
        } else {
            parts.append("System Charge unavailable")
        }

        let resolved = BatteryCalculator.resolve(reading, mode: mode)
        parts.append("\(mode.title) displayed \(menuBarPercentText(resolved.percent, locale: locale))")
        parts.append(chargingStateText(reading.snapshot))
        if reading.isStale { parts.append("stale data") }

        return parts.joined(separator: ", ")
    }
}
