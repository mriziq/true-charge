import AppKit

/// Owns the NSStatusItem and renders the menu bar percentage and battery icon.
@MainActor
final class StatusItemController: NSObject {
    private let statusItem: NSStatusItem
    private let preferences: Preferences
    private var latestReading: BatteryReading?
    private var appearanceObservation: NSKeyValueObservation?
    private var themeObserver: NSObjectProtocol?

    init(preferences: Preferences) {
        self.preferences = preferences
        self.statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        super.init()

        if let button = statusItem.button {
            button.imagePosition = .imageRight
            button.imageScaling = .scaleNone
            button.setAccessibilityRole(.button)

            appearanceObservation = button.observe(\.effectiveAppearance, options: [.new]) { [weak self] _, _ in
                Task { @MainActor in self?.render() }
            }
        }

        themeObserver = DistributedNotificationCenter.default().addObserver(
            forName: NSNotification.Name("AppleInterfaceThemeChangedNotification"),
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in self?.render() }
        }
    }

    deinit {
        if let themeObserver {
            DistributedNotificationCenter.default().removeObserver(themeObserver)
        }
    }

    var menu: NSMenu? {
        get { statusItem.menu }
        set { statusItem.menu = newValue }
    }

    func apply(reading: BatteryReading?) {
        latestReading = reading
        render()
    }

    func reapplyPreferences() {
        render()
    }

    private func render() {
        guard let button = statusItem.button else { return }
        let reading = latestReading
        let mode = preferences.displayMode
        let resolved: ResolvedCharge = reading.map { BatteryCalculator.resolve($0, mode: mode) }
            ?? ResolvedCharge(percent: nil, clampedPercent: nil, provenance: .unavailable)

        if preferences.showPercentage {
            let text = BatteryPresentation.menuBarPercentText(resolved.percent)
            let menuBarPointSize = NSFont.menuBarFont(ofSize: 0).pointSize
            let font = NSFont.monospacedDigitSystemFont(ofSize: menuBarPointSize, weight: .regular)
            button.attributedTitle = NSAttributedString(string: text, attributes: [.font: font])
        } else {
            button.attributedTitle = NSAttributedString(string: "")
        }

        let snapshot = reading?.snapshot
        let isLowPowerMode = snapshot?.isLowPowerMode ?? false
        let isCharging = BatteryPresentation.isActivelyCharging(snapshot)
        let isCritical = BatteryPresentation.isCriticallyLow(systemCharge: reading?.systemChargePercent)
        let isFullyCharged = BatteryPresentation.isAtFullCharge(snapshot)

        let image = BatteryIconRenderer.icon(
            chargeFraction: resolved.clampedPercent.map { $0 / 100.0 },
            isCharging: isCharging,
            lowPowerMode: isLowPowerMode,
            criticallyLow: isCritical,
            isFullyCharged: isFullyCharged,
            appearance: button.effectiveAppearance
        )
        image.size = BatteryIconRenderer.iconSize
        button.image = image

        let label = BatteryPresentation.accessibilityLabel(reading: reading, mode: mode)
        button.setAccessibilityLabel(label)
        button.toolTip = nil
    }
}
