import AppKit

/// Builds and updates the native dropdown menu with telemetry rows, capacity bar and actions.
@MainActor
final class BatteryMenuController: NSObject, NSMenuDelegate {
    let menu = NSMenu()

    private let preferences: Preferences
    private let onRefreshRequested: () -> Void
    private let onOpenPreferences: () -> Void

    private var latestReading: BatteryReading?

    private let headerRow = MenuRowView(style: .header)
    private let powerSourceRow = MenuRowView(style: .single)
    private let chargingRow = MenuRowView(style: .single)
    private let systemChargeRow = MenuRowView(style: .pair)
    private let healthRow = MenuRowView(style: .pair)
    private let trueChargeRow = MenuRowView(style: .pair)
    private let capacityBarRow = CapacityBarRowView()
    private let designRow = MenuRowView(style: .pair)
    private let maxRow = MenuRowView(style: .pair)
    private let remainingRow = MenuRowView(style: .pair)
    private let cyclesRow = MenuRowView(style: .pair)
    private let temperatureRow = MenuRowView(style: .pair)
    private let conditionRow = MenuRowView(style: .pair)
    private let staleRow = MenuRowView(style: .single)
    private let powerHeaderRow = MenuRowView(style: .single)
    private let powerRows = (0..<3).map { _ in MenuRowView(style: .pair, showsIcon: true) }
    private var latestPowerUsage: [AppPowerUsage] = []
    private var iconCache: [String: NSImage] = [:]

    private var capacityBarItem: NSMenuItem?
    private var staleItem: NSMenuItem?
    private var staleSeparator: NSMenuItem?
    private var lowPowerModeItem: NSMenuItem?
    private var telemetryItems: [NSMenuItem] = []
    private var isTogglingLowPowerMode = false

    init(
        preferences: Preferences,
        onRefreshRequested: @escaping () -> Void,
        onOpenPreferences: @escaping () -> Void
    ) {
        self.preferences = preferences
        self.onRefreshRequested = onRefreshRequested
        self.onOpenPreferences = onOpenPreferences
        super.init()
        for row in powerRows {
            row.onClick = { [weak self] in self?.openActivityMonitor() }
        }
        buildMenu()
        updateContent()
    }

    // MARK: - Menu construction

    private func buildMenu() {
        menu.autoenablesItems = false
        menu.delegate = self

        telemetryItems.append(addViewItem(row: headerRow, height: 24))
        telemetryItems.append(addViewItem(row: powerSourceRow, height: 20))
        telemetryItems.append(addViewItem(row: chargingRow, height: 20))
        menu.addItem(.separator())

        telemetryItems.append(addViewItem(row: systemChargeRow, height: 22))
        telemetryItems.append(addViewItem(row: healthRow, height: 22))
        telemetryItems.append(addViewItem(row: trueChargeRow, height: 22))
        capacityBarItem = addViewItem(row: capacityBarRow, height: CapacityBarRowView.height)
        if let capacityBarItem { telemetryItems.append(capacityBarItem) }
        menu.addItem(.separator())

        telemetryItems.append(addViewItem(row: designRow, height: 22))
        telemetryItems.append(addViewItem(row: maxRow, height: 22))
        telemetryItems.append(addViewItem(row: remainingRow, height: 22))
        telemetryItems.append(addViewItem(row: cyclesRow, height: 22))
        telemetryItems.append(addViewItem(row: temperatureRow, height: 22))
        telemetryItems.append(addViewItem(row: conditionRow, height: 22))

        let staleSeparator = NSMenuItem.separator()
        staleSeparator.isHidden = true
        menu.addItem(staleSeparator)
        self.staleSeparator = staleSeparator

        let staleItem = addViewItem(row: staleRow, height: 20)
        staleItem.isHidden = true
        self.staleItem = staleItem

        menu.addItem(.separator())

        _ = addViewItem(row: powerHeaderRow, height: 20)
        for row in powerRows {
            _ = addViewItem(row: row, height: 20)
        }

        menu.addItem(.separator())

        let lowPowerModeItem = NSMenuItem(
            title: "Low Power Mode",
            action: #selector(toggleLowPowerMode),
            keyEquivalent: ""
        )
        lowPowerModeItem.target = self
        menu.addItem(lowPowerModeItem)
        self.lowPowerModeItem = lowPowerModeItem

        let settingsItem = NSMenuItem(title: "Battery Settings…", action: #selector(openBatterySettings), keyEquivalent: "")
        settingsItem.target = self
        menu.addItem(settingsItem)

        let preferencesItem = NSMenuItem(title: "Preferences…", action: #selector(openPreferences), keyEquivalent: ",")
        preferencesItem.target = self
        menu.addItem(preferencesItem)

        menu.addItem(.separator())

        let quitItem = NSMenuItem(title: "Quit True Charge", action: #selector(quit), keyEquivalent: "q")
        quitItem.target = self
        menu.addItem(quitItem)
    }

    @discardableResult
    private func addViewItem(row: NSView, height: CGFloat) -> NSMenuItem {
        row.frame = NSRect(x: 0, y: 0, width: MenuRowView.width, height: height)
        let item = NSMenuItem()
        item.view = row
        menu.addItem(item)
        return item
    }

    // MARK: - NSMenuDelegate

    func menuWillOpen(_ menu: NSMenu) {
        onRefreshRequested()
        updateContent()
    }

    // MARK: - Updates

    func apply(reading: BatteryReading?) {
        latestReading = reading
        updateContent()
    }

    func apply(powerUsage: [AppPowerUsage]) {
        latestPowerUsage = powerUsage
        updateContent()
    }

    private func updateContent() {
        let reading = latestReading
        let snapshot = reading?.snapshot
        let mode = preferences.displayMode
        let locale = Locale.current

        let resolved: ResolvedCharge = reading.map { BatteryCalculator.resolve($0, mode: mode) }
            ?? ResolvedCharge(percent: nil, clampedPercent: nil, provenance: .unavailable)

        headerRow.configure(
            title: "Battery",
            value: BatteryPresentation.headerValueText(resolved: resolved, reading: reading, mode: mode, locale: locale)
        )
        powerSourceRow.configure(title: "Power Source: \(BatteryPresentation.powerSourceText(snapshot))", value: nil)
        chargingRow.configure(title: BatteryPresentation.chargingStateText(snapshot), value: nil)

        systemChargeRow.configure(
            title: "System Charge",
            value: BatteryPresentation.percentText(reading?.systemChargePercent, maxFractionDigits: 1, locale: locale)
                ?? BatteryPresentation.unavailable
        )
        healthRow.configure(
            title: "Battery Health",
            value: BatteryPresentation.percentText(reading?.healthPercent, maxFractionDigits: 1, locale: locale)
                ?? BatteryPresentation.unavailable
        )
        trueChargeRow.configure(
            title: "True Charge",
            value: reading.map { BatteryPresentation.trueChargeValueText($0, locale: locale) } ?? BatteryPresentation.unavailable
        )

        let segments = reading.flatMap { BatteryCalculator.capacitySegments(for: $0) }
        capacityBarRow.segments = segments
        capacityBarRow.needsDisplay = true
        capacityBarItem?.isHidden = (segments == nil)

        designRow.configure(title: "Design Capacity", value: BatteryPresentation.mAhText(snapshot?.designCapacity, locale: locale))
        maxRow.configure(title: "Maximum Capacity", value: BatteryPresentation.mAhText(snapshot?.rawMaxCapacity, locale: locale))
        remainingRow.configure(title: "Remaining Charge", value: BatteryPresentation.mAhText(snapshot?.rawCurrentCapacity, locale: locale))
        cyclesRow.configure(title: "Cycle Count", value: BatteryPresentation.integerText(snapshot?.cycleCount, locale: locale))
        temperatureRow.configure(title: "Temperature", value: BatteryPresentation.temperatureText(snapshot?.temperatureCelsius, locale: locale))
        conditionRow.configure(title: "Condition", value: snapshot?.condition ?? BatteryPresentation.unavailable)

        let hasBattery = reading?.hasBattery ?? false
        for item in telemetryItems {
            item.isEnabled = hasBattery
            item.view?.alphaValue = hasBattery ? 1.0 : 0.45
        }

        let isLowPowerMode = snapshot?.isLowPowerMode ?? false
        lowPowerModeItem?.state = isLowPowerMode ? .on : .off
        lowPowerModeItem?.isEnabled = hasBattery && !isTogglingLowPowerMode

        let isStale = reading?.isStale == true
        if isStale, let timestamp = reading?.snapshot.timestamp {
            let formatter = DateFormatter()
            formatter.dateStyle = .none
            formatter.timeStyle = .medium
            staleRow.configure(title: "Stale data — last updated \(formatter.string(from: timestamp))", value: nil)
        }
        staleItem?.isHidden = !isStale
        staleSeparator?.isHidden = !isStale

        powerHeaderRow.configure(title: "Top Power Consumers", value: nil)
        for (index, row) in powerRows.enumerated() {
            if index < latestPowerUsage.count {
                let app = latestPowerUsage[index]
                row.configure(
                    title: app.name,
                    value: BatteryPresentation.wattsText(app.watts, locale: locale),
                    icon: appIcon(for: app.iconPath)
                )
            } else {
                row.configure(title: "—", value: nil, icon: nil)
            }
        }
    }

    private func appIcon(for path: String) -> NSImage {
        if let cached = iconCache[path] { return cached }
        let icon = NSWorkspace.shared.icon(forFile: path)
        icon.size = NSSize(width: 16, height: 16)
        iconCache[path] = icon
        return icon
    }

    private func openActivityMonitor() {
        menu.cancelTracking()
        if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.ActivityMonitor") {
            NSWorkspace.shared.open(url)
        }
    }

    // MARK: - Actions

    @objc private func toggleLowPowerMode() {
        guard !isTogglingLowPowerMode else { return }
        let current = latestReading?.snapshot.isLowPowerMode ?? false
        let target = !current
        isTogglingLowPowerMode = true
        lowPowerModeItem?.isEnabled = false

        LowPowerModeController.setLowPowerMode(enabled: target) { [weak self] result in
            guard let self else { return }
            self.isTogglingLowPowerMode = false
            self.onRefreshRequested()
            self.updateContent()
            if case .failure(let error) = result {
                let alert = NSAlert()
                alert.alertStyle = .warning
                alert.messageText = "Unable to change Low Power Mode"
                alert.informativeText = error.localizedDescription
                alert.addButton(withTitle: "OK")
                alert.runModal()
            }
        }
    }

    @objc private func openBatterySettings() {
        let candidates = [
            "x-apple.systempreferences:com.apple.Battery-Settings.extension",
            "x-apple.systempreferences:com.apple.preference.battery"
        ]
        for candidate in candidates {
            if let url = URL(string: candidate), NSWorkspace.shared.open(url) {
                return
            }
        }
    }

    @objc private func openPreferences() {
        onOpenPreferences()
    }

    @objc private func quit() {
        NSApp.terminate(nil)
    }
}

// MARK: - Telemetry row view

@MainActor
final class MenuRowView: NSView {
    enum Style {
        case header
        case single
        case pair
    }

    static let width: CGFloat = 300
    private let horizontalInset: CGFloat = 14
    private let textHeight: CGFloat = 17

    private let style: Style
    private let showsIcon: Bool
    private let iconSize: CGFloat = 16
    private let iconGap: CGFloat = 6
    private let titleField = NSTextField(labelWithString: "")
    private let valueField = NSTextField(labelWithString: "")
    private let iconView = NSImageView()
    private var hoverTrackingArea: NSTrackingArea?
    private var isHovered = false {
        didSet { updateHoverAppearance() }
    }
    var onClick: (() -> Void)?

    init(style: Style, showsIcon: Bool = false) {
        self.style = style
        self.showsIcon = showsIcon
        super.init(frame: NSRect(x: 0, y: 0, width: Self.width, height: 22))

        iconView.imageScaling = .scaleProportionallyDown
        iconView.isHidden = !showsIcon
        if showsIcon {
            addSubview(iconView)
        }

        let menuFont = NSFont.menuFont(ofSize: 0)
        let titleFont = style == .header ? NSFont.boldSystemFont(ofSize: menuFont.pointSize) : menuFont
        let valueFont = style == .header
            ? titleFont
            : NSFont.monospacedDigitSystemFont(ofSize: menuFont.pointSize, weight: .regular)

        titleField.font = titleFont
        titleField.textColor = .labelColor
        titleField.lineBreakMode = .byTruncatingTail
        titleField.maximumNumberOfLines = 1
        titleField.isSelectable = false
        titleField.isEditable = false
        titleField.isBezeled = false
        titleField.drawsBackground = false
        addSubview(titleField)

        valueField.font = valueFont
        valueField.textColor = .labelColor
        valueField.alignment = .right
        valueField.lineBreakMode = .byTruncatingTail
        valueField.maximumNumberOfLines = 1
        valueField.isSelectable = false
        valueField.isEditable = false
        valueField.isBezeled = false
        valueField.drawsBackground = false
        valueField.isHidden = (style == .single)
        addSubview(valueField)

        setAccessibilityElement(false)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func setFrameSize(_ newSize: NSSize) {
        super.setFrameSize(newSize)
        layoutFields()
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if onClick != nil {
            window?.acceptsMouseMovedEvents = true
        }
        layoutFields()
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let hoverTrackingArea {
            removeTrackingArea(hoverTrackingArea)
            self.hoverTrackingArea = nil
        }
        guard onClick != nil else { return }
        let area = NSTrackingArea(
            rect: bounds,
            options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
            owner: self,
            userInfo: nil
        )
        addTrackingArea(area)
        hoverTrackingArea = area
    }

    override func mouseEntered(with event: NSEvent) {
        if onClick != nil { isHovered = true }
    }

    override func mouseExited(with event: NSEvent) {
        isHovered = false
    }

    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)
        guard isHovered, onClick != nil else { return }
        NSColor.selectedContentBackgroundColor.setFill()
        let highlightRect = bounds.insetBy(dx: 5, dy: 1)
        NSBezierPath(roundedRect: highlightRect, xRadius: 6, yRadius: 6).fill()
    }

    private func updateHoverAppearance() {
        let color: NSColor = (isHovered && onClick != nil) ? .selectedMenuItemTextColor : .labelColor
        titleField.textColor = color
        valueField.textColor = color
        needsDisplay = true
    }

    func configure(title: String, value: String?, icon: NSImage? = nil) {
        titleField.stringValue = title
        valueField.stringValue = value ?? ""
        if showsIcon {
            iconView.image = icon
            iconView.isHidden = (icon == nil)
        }
        layoutFields()
        needsDisplay = true
    }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func mouseDown(with event: NSEvent) {
        if let onClick {
            onClick()
        } else {
            super.mouseDown(with: event)
        }
    }

    override func resetCursorRects() {
        super.resetCursorRects()
        if onClick != nil {
            addCursorRect(bounds, cursor: .pointingHand)
        }
    }

    private func layoutFields() {
        let width = bounds.width > 0 ? bounds.width : Self.width
        let y = (bounds.height - textHeight) / 2
        let textInset = showsIcon ? horizontalInset + iconSize + iconGap : horizontalInset
        let available = width - textInset - horizontalInset

        if showsIcon {
            iconView.frame = NSRect(x: horizontalInset, y: (bounds.height - iconSize) / 2, width: iconSize, height: iconSize)
        }

        // NSTextField's cell adds a little horizontal padding beyond the intrinsic
        // text width; add slack so labels never ellipsize when their value fits.
        let fieldSlack: CGFloat = 4
        if style != .single {
            let valueWidth = min(ceil(valueField.intrinsicContentSize.width) + fieldSlack, available * 0.65)
            let titleWidth = min(ceil(titleField.intrinsicContentSize.width) + fieldSlack, max(0, available - valueWidth - 8))
            titleField.frame = NSRect(x: textInset, y: y, width: max(0, titleWidth), height: textHeight)
            valueField.frame = NSRect(x: width - horizontalInset - valueWidth, y: y, width: valueWidth, height: textHeight)
        } else {
            titleField.frame = NSRect(x: textInset, y: y, width: available, height: textHeight)
            valueField.frame = .zero
        }
    }
}

// MARK: - Capacity bar view

@MainActor
final class CapacityBarRowView: NSView {
    static let width: CGFloat = MenuRowView.width
    static let height: CGFloat = 62

    var segments: CapacitySegments?
    private let horizontalInset: CGFloat = 14

    override var isFlipped: Bool { true }

    init() {
        super.init(frame: NSRect(x: 0, y: 0, width: Self.width, height: Self.height))
        setAccessibilityElement(false)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let segments else { return }

        let width = bounds.width > 0 ? bounds.width : Self.width
        let barRect = NSRect(x: horizontalInset, y: 8, width: width - horizontalInset * 2, height: 8)
        let trackPath = NSBezierPath(roundedRect: barRect, xRadius: 4, yRadius: 4)
        NSColor.quaternaryLabelColor.setFill()
        trackPath.fill()

        NSGraphicsContext.saveGraphicsState()
        trackPath.addClip()

        let total = segments.chargedFraction + segments.availableFraction + segments.degradedFraction
        let scale = total > 0 ? barRect.width / CGFloat(total) : 0
        let parts: [(Double, NSColor)] = [
            (segments.chargedFraction, .systemBlue),
            (segments.availableFraction, .tertiaryLabelColor),
            (segments.degradedFraction, .systemOrange)
        ]
        var x = barRect.minX
        for (fraction, color) in parts {
            let partWidth = CGFloat(fraction) * scale
            if partWidth > 0.5 {
                color.setFill()
                NSBezierPath(rect: NSRect(x: x, y: barRect.minY, width: partWidth, height: barRect.height)).fill()
            }
            x += partWidth
        }
        NSGraphicsContext.restoreGraphicsState()

        // Legend
        let locale = Locale.current
        let legendY: CGFloat = 22
        let legendItems: [(String, NSColor, Double)] = [
            ("Charged", .systemBlue, segments.chargedFraction),
            ("Available", .tertiaryLabelColor, segments.availableFraction),
            ("Degraded", .systemOrange, segments.degradedFraction)
        ]
        let legendTexts: [String] = legendItems.map { item in
            let percent = BatteryPresentation.percentText(item.2 * 100.0, maxFractionDigits: 1, locale: locale)
                ?? "0%"
            return "\(item.0) \(percent)"
        }
        let textGap: CGFloat = 2.5
        let itemGap: CGFloat = 7
        let dotSize: CGFloat = 5.5
        let availableWidth = barRect.width

        func textWidth(_ size: CGFloat) -> CGFloat {
            let attrs: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: size)]
            return legendTexts.reduce(CGFloat.zero) { $0 + ($1 as NSString).size(withAttributes: attrs).width }
        }
        var legendFontSize: CGFloat = 10
        let fixedWidth = CGFloat(legendItems.count) * (dotSize + textGap) + CGFloat(max(0, legendItems.count - 1)) * itemGap
        if textWidth(legendFontSize) + fixedWidth > availableWidth {
            legendFontSize = 9
        }
        let legendAttributes: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: legendFontSize),
            .foregroundColor: NSColor.secondaryLabelColor
        ]

        var legendX = barRect.minX
        for (index, item) in legendItems.enumerated() {
            let text = legendTexts[index]
            let textSize = (text as NSString).size(withAttributes: legendAttributes)
            let color = item.1

            color.setFill()
            NSBezierPath(
                roundedRect: NSRect(x: legendX, y: legendY + 3.75, width: dotSize, height: dotSize),
                xRadius: 1.5,
                yRadius: 1.5
            ).fill()
            let textX = legendX + dotSize + textGap
            (text as NSString).draw(at: NSPoint(x: textX, y: legendY), withAttributes: legendAttributes)
            legendX = textX + textSize.width + itemGap
        }

        // Above-design annotation
        if let above = segments.aboveDesignCapacity, above > 0 {
            let note: String
            if let capacity = BatteryPresentation.mAhValueText(above, locale: locale) {
                note = "Capacity above design by \(capacity)"
            } else {
                note = "Capacity above design"
            }
            let noteAttributes: [NSAttributedString.Key: Any] = [
                .font: NSFont.systemFont(ofSize: 10.5),
                .foregroundColor: NSColor.secondaryLabelColor
            ]
            (note as NSString).draw(at: NSPoint(x: horizontalInset, y: 40), withAttributes: noteAttributes)
        }
    }
}
