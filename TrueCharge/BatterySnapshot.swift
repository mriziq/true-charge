import Foundation

/// How a displayed percentage was obtained.
enum ReadingProvenance: String, Equatable, Sendable {
    /// Computed from raw mAh capacities read from the battery registry.
    case raw
    /// Estimated as systemCharge * health / 100.
    case estimated
    /// A system-reported percentage (System Charge display mode).
    case system
    /// True charge could not be computed; system charge is shown as an explicit fallback.
    case systemFallback
    /// No reading is available.
    case unavailable
}

enum ChargeDisplayMode: String, CaseIterable, Identifiable, Sendable {
    case trueCharge
    case systemCharge

    var id: String { rawValue }

    var title: String {
        switch self {
        case .trueCharge: return "True Charge"
        case .systemCharge: return "System Charge"
        }
    }
}

/// An immutable snapshot of battery telemetry at a point in time.
/// Optional fields model readings that were missing or failed validation at the source.
struct BatterySnapshot: Equatable, Sendable {
    var timestamp: Date
    var hasBattery: Bool
    /// Original rated battery capacity, in mAh.
    var designCapacity: Double?
    /// Estimated present full-charge capacity, in mAh (raw registry value).
    var rawMaxCapacity: Double?
    /// Estimated remaining charge, in mAh (raw registry value).
    var rawCurrentCapacity: Double?
    var cycleCount: Int?
    var temperatureCelsius: Double?
    /// Condition label reported by the system, if any. Never inferred from health.
    var condition: String?
    var isCharging: Bool
    var isFullyCharged: Bool
    var isExternalConnected: Bool
    var isLowPowerMode: Bool
    /// Percentage reported by macOS (0...100), from IOKit power sources.
    var systemChargePercent: Double?

    init(
        timestamp: Date = Date(),
        hasBattery: Bool = true,
        designCapacity: Double? = nil,
        rawMaxCapacity: Double? = nil,
        rawCurrentCapacity: Double? = nil,
        cycleCount: Int? = nil,
        temperatureCelsius: Double? = nil,
        condition: String? = nil,
        isCharging: Bool = false,
        isFullyCharged: Bool = false,
        isExternalConnected: Bool = false,
        isLowPowerMode: Bool = false,
        systemChargePercent: Double? = nil
    ) {
        self.timestamp = timestamp
        self.hasBattery = hasBattery
        self.designCapacity = designCapacity
        self.rawMaxCapacity = rawMaxCapacity
        self.rawCurrentCapacity = rawCurrentCapacity
        self.cycleCount = cycleCount
        self.temperatureCelsius = temperatureCelsius
        self.condition = condition
        self.isCharging = isCharging
        self.isFullyCharged = isFullyCharged
        self.isExternalConnected = isExternalConnected
        self.isLowPowerMode = isLowPowerMode
        self.systemChargePercent = systemChargePercent
    }
}

/// Validated, calculated battery reading derived from a snapshot.
struct BatteryReading: Equatable, Sendable {
    var snapshot: BatterySnapshot
    /// 100 * maxCapacity / designCapacity.
    var healthPercent: Double?
    /// Raw or estimated true charge (unclamped, in percent of design capacity).
    var trueChargePercent: Double?
    var trueChargeIsEstimated: Bool
    var systemChargePercent: Double?
    /// Provenance of `trueChargePercent`.
    var provenance: ReadingProvenance
    /// True when the snapshot is retained from before a transient read failure.
    var isStale: Bool

    var hasBattery: Bool { snapshot.hasBattery }

    /// Returns a copy flagged stale, retaining the original snapshot and timestamp.
    func markedStale() -> BatteryReading {
        var copy = self
        copy.isStale = true
        return copy
    }
}

/// The percentage selected for presentation, plus how it was derived.
struct ResolvedCharge: Equatable, Sendable {
    /// Unclamped, unrounded selected percentage.
    var percent: Double?
    /// Percentage clamped to 0...100 for display and icon fill.
    var clampedPercent: Double?
    var provenance: ReadingProvenance
}

/// Fractions for the segmented capacity bar, normalized to sum to 1.
struct CapacitySegments: Equatable, Sendable {
    var chargedFraction: Double
    var availableFraction: Double
    var degradedFraction: Double
    /// mAh by which `maxCapacity` exceeds `designCapacity`, if any.
    var aboveDesignCapacity: Double?
    /// Raw true charge percentage when it exceeds 100, if any.
    var aboveDesignChargePercent: Double?
}
