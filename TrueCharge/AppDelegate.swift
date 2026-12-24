import AppKit

@main
enum TrueChargeMain {
    static func main() {
        let app = NSApplication.shared
        let delegate = AppDelegate()
        app.delegate = delegate
        app.setActivationPolicy(.accessory)
        withExtendedLifetime(delegate) {
            app.run()
        }
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private let preferences = Preferences()
    private var monitor: BatteryMonitor?
    private var statusItemController: StatusItemController?
    private var menuController: BatteryMenuController?
    private var preferencesWindowController: PreferencesWindowController?

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)

        let monitor = BatteryMonitor()
        let statusItemController = StatusItemController(preferences: preferences)
        let menuController = BatteryMenuController(
            preferences: preferences,
            onRefreshRequested: { [weak self] in self?.monitor?.refreshNow() },
            onOpenPreferences: { [weak self] in self?.showPreferences() }
        )

        statusItemController.menu = menuController.menu
        monitor.onReading = { [weak statusItemController, weak menuController] reading in
            statusItemController?.apply(reading: reading)
            menuController?.apply(reading: reading)
        }
        monitor.onPowerUsage = { [weak menuController] apps in
            menuController?.apply(powerUsage: apps)
        }

        preferences.onChange = { [weak self, weak statusItemController, weak menuController] in
            statusItemController?.reapplyPreferences()
            menuController?.apply(reading: self?.monitor?.currentReading)
        }

        self.monitor = monitor
        self.statusItemController = statusItemController
        self.menuController = menuController

        monitor.start()
    }

    func applicationWillTerminate(_ notification: Notification) {
        monitor?.stop()
    }

    private func showPreferences() {
        if preferencesWindowController == nil {
            preferencesWindowController = PreferencesWindowController(preferences: preferences)
        }
        preferencesWindowController?.show()
    }
}
