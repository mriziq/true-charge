import Foundation
import Combine
import ServiceManagement

@MainActor
final class Preferences: ObservableObject {
    static let displayModeKey = "displayMode"
    static let showPercentageKey = "showPercentage"

    @Published var displayMode: ChargeDisplayMode {
        didSet {
            defaults.set(displayMode.rawValue, forKey: Self.displayModeKey)
            onChange?()
        }
    }

    @Published var showPercentage: Bool {
        didSet {
            defaults.set(showPercentage, forKey: Self.showPercentageKey)
            onChange?()
        }
    }

    @Published var launchAtLogin: Bool {
        didSet {
            guard !isInitializing else { return }
            updateLaunchAtLogin(launchAtLogin)
        }
    }

    @Published var launchAtLoginError: String?

    /// Called after a setting changes.
    var onChange: (() -> Void)?

    private let defaults: UserDefaults
    private var isInitializing = true

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        defaults.register(defaults: [
            Self.showPercentageKey: true,
            Self.displayModeKey: ChargeDisplayMode.trueCharge.rawValue
        ])

        if let rawMode = defaults.string(forKey: Self.displayModeKey),
           let mode = ChargeDisplayMode(rawValue: rawMode) {
            self.displayMode = mode
        } else {
            self.displayMode = .trueCharge
        }
        self.showPercentage = defaults.bool(forKey: Self.showPercentageKey)
        self.launchAtLogin = Preferences.currentLaunchAtLoginState()
        self.isInitializing = false
    }

    private static func currentLaunchAtLoginState() -> Bool {
        let status = SMAppService.mainApp.status
        return status == .enabled || status == .requiresApproval
    }

    private func updateLaunchAtLogin(_ enabled: Bool) {
        let service = SMAppService.mainApp
        do {
            if enabled {
                if service.status != .enabled && service.status != .requiresApproval {
                    try service.register()
                }
            } else {
                if service.status == .enabled || service.status == .requiresApproval {
                    try service.unregister()
                }
            }

            if service.status == .requiresApproval {
                launchAtLoginError = "Approve True Charge in System Settings > General > Login Items."
            } else {
                launchAtLoginError = nil
            }
        } catch {
            launchAtLoginError = "Could not update launch at login: \(error.localizedDescription)"
            let actual = Preferences.currentLaunchAtLoginState()
            isInitializing = true
            launchAtLogin = actual
            isInitializing = false
        }
    }
}
