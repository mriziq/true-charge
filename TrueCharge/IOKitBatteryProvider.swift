import Foundation
import IOKit
import IOKit.ps

/// Parses raw IOKit power-source and `AppleSmartBattery` registry dictionaries.
/// Kept free of IOKit object management so it can be unit-tested with fixtures.
enum IOKitBatteryParser {
    // IOPS power-source description keys (documented in IOKit/ps/IOPSKeys.h).
    private static let currentCapacityKey = "Current Capacity"
    private static let isChargingKey = "Is Charging"
    private static let isChargedKey = "Is Charged"
    private static let isPresentKey = "Is Present"
    private static let powerSourceStateKey = "Power Source State"
    private static let acPowerValue = "AC Power"
    private static let healthConditionKey = "BatteryHealthCondition"
    private static let healthKey = "BatteryHealth"

    private static func number(_ value: Any?) -> Double? {
        if let n = value as? NSNumber {
            let d = n.doubleValue
            return d.isFinite ? d : nil
        }
        if let d = value as? Double { return d.isFinite ? d : nil }
        if let i = value as? Int { return Double(i) }
        return nil
    }

    private static func bool(_ value: Any?) -> Bool {
        if let n = value as? NSNumber { return n.boolValue }
        if let b = value as? Bool { return b }
        return false
    }

    /// Converts the registry `Temperature` value (0.1 Kelvin) to Celsius.
    static func temperatureCelsius(fromRaw raw: Double?) -> Double? {
        guard let raw, raw.isFinite, raw > 0 else { return nil }
        let celsius = raw / 10.0 - 273.15
        guard celsius.isFinite, celsius >= -40.0, celsius <= 120.0 else { return nil }
        return celsius
    }

    static func snapshot(
        fromRegistryProperties properties: [String: Any]?,
        powerSourceDescription description: [String: Any]?,
        isLowPowerMode: Bool,
        timestamp: Date = Date()
    ) -> BatterySnapshot {
        let present: Bool
        if let description {
            present = (description[isPresentKey] as? NSNumber)?.boolValue ?? true
        } else {
            present = false
        }

        guard present else {
            return BatterySnapshot(timestamp: timestamp, hasBattery: false, isLowPowerMode: isLowPowerMode)
        }

        let systemCharge = self.number(description?[currentCapacityKey])
        let isCharging = bool(description?[isChargingKey])
        let isFullyCharged = bool(description?[isChargedKey])
        let isExternalConnected = (description?[powerSourceStateKey] as? String) == acPowerValue

        let condition = (description?[healthConditionKey] as? String)
            ?? (description?[healthKey] as? String)
            ?? (properties?["Condition"] as? String)

        let designCapacity = number(properties?["DesignCapacity"])
        // NOTE: `MaxCapacity` and `CurrentCapacity` in AppleSmartBattery are normalized
        // percentages on current macOS versions, not mAh. Only AppleRaw* keys are used
        // as raw mAh capacities.
        let rawMaxCapacity = number(properties?["AppleRawMaxCapacity"])
        let rawCurrentCapacity = number(properties?["AppleRawCurrentCapacity"])
        let cycleCount = (properties?["CycleCount"] as? NSNumber)?.intValue
        let temperature = temperatureCelsius(fromRaw: number(properties?["Temperature"]))

        return BatterySnapshot(
            timestamp: timestamp,
            hasBattery: true,
            designCapacity: designCapacity,
            rawMaxCapacity: rawMaxCapacity,
            rawCurrentCapacity: rawCurrentCapacity,
            cycleCount: cycleCount,
            temperatureCelsius: temperature,
            condition: condition,
            isCharging: isCharging,
            isFullyCharged: isFullyCharged,
            isExternalConnected: isExternalConnected,
            isLowPowerMode: isLowPowerMode,
            systemChargePercent: systemCharge
        )
    }
}

/// Reads battery telemetry from IOKit power sources and the `AppleSmartBattery` registry entry.
struct IOKitBatteryProvider: BatteryProvider {
    func readSnapshot() throws -> BatterySnapshot {
        guard let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue() else {
            throw BatteryProviderError.powerSourcesUnavailable
        }
        let sources = IOPSCopyPowerSourcesList(info)?.takeRetainedValue() as? [CFTypeRef] ?? []
        let description = Self.internalBatteryDescription(in: info, sources: sources)
        let properties = Self.smartBatteryProperties()

        if description == nil && properties == nil {
            return BatterySnapshot(hasBattery: false, isLowPowerMode: ProcessInfo.processInfo.isLowPowerModeEnabled)
        }

        return IOKitBatteryParser.snapshot(
            fromRegistryProperties: properties,
            powerSourceDescription: description,
            isLowPowerMode: ProcessInfo.processInfo.isLowPowerModeEnabled
        )
    }

    private static func internalBatteryDescription(
        in info: CFTypeRef,
        sources: [CFTypeRef]
    ) -> [String: Any]? {
        for source in sources {
            guard let unmanaged = IOPSGetPowerSourceDescription(info, source) else { continue }
            guard let dict = unmanaged.takeUnretainedValue() as? [String: Any] else { continue }
            let type = dict[kIOPSTypeKey] as? String
            if type == kIOPSInternalBatteryType {
                return dict
            }
        }
        return nil
    }

    private static func smartBatteryProperties() -> [String: Any]? {
        let service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("AppleSmartBattery"))
        guard service != 0 else { return nil }
        defer { IOObjectRelease(service) }

        var propertiesRef: Unmanaged<CFMutableDictionary>?
        let status = IORegistryEntryCreateCFProperties(service, &propertiesRef, kCFAllocatorDefault, 0)
        guard status == kIOReturnSuccess, let propertiesRef else { return nil }
        let properties = propertiesRef.takeRetainedValue() as? [String: Any]
        return properties
    }
}
