import Foundation

/// Pure calculation and validation of battery telemetry.
///
/// Raw capacity keys are validated for consistency before use:
/// - `maxCapacity` must be within 5%..150% of `designCapacity` (a new battery can
///   exceed design capacity, but a value such as a normalized percentage cannot pass).
/// - `currentCapacity` must not exceed `maxCapacity` by more than 5%.
/// - When a system charge reading is available, raw current capacity must agree with
///   `maxCapacity * systemCharge / 100` within a tolerance; this rejects values that
///   are actually normalized percentages on systems whose registry changes semantics.
enum BatteryCalculator {
    static let minMaxToDesignRatio = 0.05
    static let maxMaxToDesignRatio = 1.5
    static let maxCurrentToMaxRatio = 1.05
    /// Maximum relative difference allowed between raw current capacity and the
    /// capacity implied by the system state-of-charge reading.
    static let maxCrossCheckRelativeDeviation = 0.25
    static let minCrossCheckAbsoluteDeviation = 0.10

    // MARK: - Validation

    static func validatedDesignCapacity(_ value: Double?) -> Double? {
        guard let v = value, v.isFinite, v > 0 else { return nil }
        return v
    }

    static func validatedMaxCapacity(_ value: Double?, design: Double) -> Double? {
        guard let v = value, v.isFinite, v > 0, design.isFinite, design > 0 else { return nil }
        let ratio = v / design
        guard ratio >= minMaxToDesignRatio, ratio <= maxMaxToDesignRatio else { return nil }
        return v
    }

    static func validatedCurrentCapacity(_ value: Double?, maxCapacity: Double) -> Double? {
        guard let v = value, v.isFinite, v >= 0, maxCapacity.isFinite, maxCapacity > 0 else { return nil }
        guard v <= maxCapacity * maxCurrentToMaxRatio else { return nil }
        return v
    }

    static func validatedSystemCharge(_ value: Double?) -> Double? {
        guard let v = value, v.isFinite, v >= 0, v <= 100 else { return nil }
        return v
    }

    private static func rawCurrentIsConsistentWithSystem(
        current: Double,
        maxCapacity: Double,
        systemCharge: Double?
    ) -> Bool {
        guard let system = systemCharge else { return true }
        let expected = maxCapacity * system / 100.0
        let deviation = abs(current - expected)
        let tolerance = max(expected * maxCrossCheckRelativeDeviation, maxCapacity * minCrossCheckAbsoluteDeviation)
        return deviation <= tolerance
    }

    // MARK: - Reading

    static func reading(from snapshot: BatterySnapshot, isStale: Bool = false) -> BatteryReading {
        guard snapshot.hasBattery else {
            return BatteryReading(
                snapshot: snapshot,
                healthPercent: nil,
                trueChargePercent: nil,
                trueChargeIsEstimated: false,
                systemChargePercent: nil,
                provenance: .unavailable,
                isStale: false
            )
        }

        let design = validatedDesignCapacity(snapshot.designCapacity)
        let maxCapacity = design.flatMap { validatedMaxCapacity(snapshot.rawMaxCapacity, design: $0) }
        let systemCharge = validatedSystemCharge(snapshot.systemChargePercent)

        var current: Double?
        if let maxCapacity {
            if let candidate = validatedCurrentCapacity(snapshot.rawCurrentCapacity, maxCapacity: maxCapacity),
               rawCurrentIsConsistentWithSystem(current: candidate, maxCapacity: maxCapacity, systemCharge: systemCharge) {
                current = candidate
            }
        }

        let health: Double? = {
            guard let design, let maxCapacity else { return nil }
            return 100.0 * maxCapacity / design
        }()

        var trueRaw: Double?
        if let design, let current {
            trueRaw = 100.0 * current / design
        }

        var trueCharge: Double? = trueRaw
        var isEstimated = false
        let provenance: ReadingProvenance

        if trueRaw != nil {
            provenance = .raw
        } else if let health, let systemCharge {
            trueCharge = systemCharge * health / 100.0
            isEstimated = true
            provenance = .estimated
        } else if systemCharge != nil {
            trueCharge = nil
            provenance = .systemFallback
        } else {
            trueCharge = nil
            provenance = .unavailable
        }

        return BatteryReading(
            snapshot: snapshot,
            healthPercent: health,
            trueChargePercent: trueCharge,
            trueChargeIsEstimated: isEstimated,
            systemChargePercent: systemCharge,
            provenance: provenance,
            isStale: isStale
        )
    }

    // MARK: - Display resolution

    static func clampedPercent(_ value: Double?) -> Double? {
        guard let value, value.isFinite else { return nil }
        return min(100.0, max(0.0, value))
    }

    static func resolve(_ reading: BatteryReading, mode: ChargeDisplayMode) -> ResolvedCharge {
        switch mode {
        case .trueCharge:
            if let trueCharge = reading.trueChargePercent {
                return ResolvedCharge(
                    percent: trueCharge,
                    clampedPercent: clampedPercent(trueCharge),
                    provenance: reading.provenance
                )
            }
            if let system = reading.systemChargePercent {
                return ResolvedCharge(
                    percent: system,
                    clampedPercent: clampedPercent(system),
                    provenance: .systemFallback
                )
            }
            return ResolvedCharge(percent: nil, clampedPercent: nil, provenance: .unavailable)

        case .systemCharge:
            if let system = reading.systemChargePercent {
                return ResolvedCharge(
                    percent: system,
                    clampedPercent: clampedPercent(system),
                    provenance: .system
                )
            }
            if let trueCharge = reading.trueChargePercent {
                return ResolvedCharge(
                    percent: trueCharge,
                    clampedPercent: clampedPercent(trueCharge),
                    provenance: reading.provenance
                )
            }
            return ResolvedCharge(percent: nil, clampedPercent: nil, provenance: .unavailable)
        }
    }

    // MARK: - Capacity segments

    static func capacitySegments(for reading: BatteryReading) -> CapacitySegments? {
        guard reading.hasBattery else { return nil }
        let snapshot = reading.snapshot
        guard let design = validatedDesignCapacity(snapshot.designCapacity),
              let maxCapacity = validatedMaxCapacity(snapshot.rawMaxCapacity, design: design) else {
            return nil
        }
        let systemCharge = validatedSystemCharge(snapshot.systemChargePercent)
        guard let current = validatedCurrentCapacity(snapshot.rawCurrentCapacity, maxCapacity: maxCapacity),
              rawCurrentIsConsistentWithSystem(current: current, maxCapacity: maxCapacity, systemCharge: systemCharge) else {
            return nil
        }

        let clampedCurrent = min(current, maxCapacity)
        let total = max(design, maxCapacity, clampedCurrent)
        guard total > 0 else { return nil }

        let charged = clampedCurrent / total
        let available = max(0, maxCapacity - clampedCurrent) / total
        let degraded = max(0, design - maxCapacity) / total

        let aboveDesignCapacity: Double? = maxCapacity > design ? maxCapacity - design : nil
        let rawTrueCharge = 100.0 * current / design
        let aboveDesignCharge: Double? = rawTrueCharge > 100.0 ? rawTrueCharge : nil

        return CapacitySegments(
            chargedFraction: charged,
            availableFraction: available,
            degradedFraction: degraded,
            aboveDesignCapacity: aboveDesignCapacity,
            aboveDesignChargePercent: aboveDesignCharge
        )
    }
}
