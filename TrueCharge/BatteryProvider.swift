import Foundation

enum BatteryProviderError: Error, LocalizedError, Equatable {
    case powerSourcesUnavailable
    case registryUnavailable

    var errorDescription: String? {
        switch self {
        case .powerSourcesUnavailable:
            return "Power source information is unavailable."
        case .registryUnavailable:
            return "Battery registry data is unavailable."
        }
    }
}

/// Abstraction over battery telemetry acquisition so UI and calculation logic can be tested.
protocol BatteryProvider: Sendable {
    func readSnapshot() throws -> BatterySnapshot
}
