import AppKit

/// Draws a native-style menu bar battery icon with vector paths.
enum BatteryIconRenderer {
    static let iconSize = NSSize(width: 25, height: 13)

    /// - Parameters:
    ///   - chargeFraction: 0...1 fill fraction; nil draws an empty battery.
    ///   - isCharging: Draws a lightning bolt overlay.
    ///   - lowPowerMode: Uses the system yellow fill.
    ///   - criticallyLow: Uses the system red fill (takes precedence over Low Power Mode).
    ///   - isFullyCharged: Outlines the battery in system green while keeping the fill and percentage unaffected.
    ///   - appearance: Appearance used to resolve concrete colors for colored states.
    static func icon(
        chargeFraction: Double?,
        isCharging: Bool,
        lowPowerMode: Bool,
        criticallyLow: Bool,
        isFullyCharged: Bool = false,
        appearance: NSAppearance
    ) -> NSImage {
        let fraction: Double = {
            guard let chargeFraction, chargeFraction.isFinite else { return 0 }
            return min(1.0, max(0.0, chargeFraction))
        }()

        let needsColor = lowPowerMode || criticallyLow || isFullyCharged
        let accent: NSColor = criticallyLow ? .systemRed : .systemYellow

        let image = NSImage(size: iconSize, flipped: false) { rect in
            var ink = NSColor.black
            var fill = NSColor.black
            var outline = NSColor.black
            if needsColor {
                appearance.performAsCurrentDrawingAppearance {
                    ink = NSColor.labelColor.usingColorSpace(.sRGB) ?? .black
                    fill = (lowPowerMode || criticallyLow)
                        ? (accent.usingColorSpace(.sRGB) ?? accent)
                        : ink
                    outline = isFullyCharged
                        ? (NSColor.systemGreen.usingColorSpace(.sRGB) ?? .systemGreen)
                        : ink
                }
            }
            drawBattery(
                in: rect,
                fraction: fraction,
                isCharging: isCharging,
                ink: ink,
                fill: fill,
                outline: outline,
                holePunchBolt: !needsColor
            )
            return true
        }
        image.isTemplate = !needsColor
        return image
    }

    // MARK: - Drawing

    private static func drawBattery(
        in rect: NSRect,
        fraction: Double,
        isCharging: Bool,
        ink: NSColor,
        fill: NSColor,
        outline: NSColor,
        holePunchBolt: Bool
    ) {
        // Normalize to the 25 x 13 design canvas.
        let scaleX = rect.width / iconSize.width
        let scaleY = rect.height / iconSize.height
        let transform = AffineTransform(scaleByX: scaleX, byY: scaleY)

        let bodyRect = NSRect(x: 0.8, y: 0.65, width: 21.4, height: 11.7)
        let bodyRadius: CGFloat = 3.3
        let nubRect = NSRect(x: 22.55, y: 4.35, width: 1.75, height: 4.3)
        let nubRadius: CGFloat = 0.85
        let innerInset: CGFloat = 1.75
        let innerRect = bodyRect.insetBy(dx: innerInset, dy: innerInset)
        let innerRadius: CGFloat = 1.95

        let bodyPath = NSBezierPath(roundedRect: bodyRect, xRadius: bodyRadius, yRadius: bodyRadius)
        bodyPath.transform(using: transform)
        let nubPath = NSBezierPath(roundedRect: nubRect, xRadius: nubRadius, yRadius: nubRadius)
        nubPath.transform(using: transform)

        let innerPath = NSBezierPath(roundedRect: innerRect, xRadius: innerRadius, yRadius: innerRadius)
        innerPath.transform(using: transform)

        // Fill width proportional to charge, with a minimum sliver when above zero.
        let maxFillWidth = innerRect.width
        var fillWidth = maxFillWidth * CGFloat(fraction)
        if fraction > 0 && fillWidth < 1.9 {
            fillWidth = 1.9
        }
        let fillRect = NSRect(x: innerRect.minX, y: innerRect.minY, width: fillWidth, height: innerRect.height)
        let fillPath = NSBezierPath(
            roundedRect: fillRect,
            xRadius: min(innerRadius, max(0, fillWidth / 2)),
            yRadius: min(innerRadius, max(0, fillWidth / 2))
        )
        fillPath.transform(using: transform)

        let boltPath = makeBoltPath(center: NSPoint(x: bodyRect.midX, y: bodyRect.midY), transform: transform)

        // Outline and terminal.
        outline.setStroke()
        bodyPath.lineWidth = 1.15 * scaleX
        bodyPath.stroke()
        outline.setFill()
        nubPath.fill()

        if !isCharging {
            fill.setFill()
            fillPath.fill()
            return
        }

        // Clip content to the interior of the battery so the bolt never touches the outline.
        NSGraphicsContext.saveGraphicsState()
        innerPath.addClip()

        if holePunchBolt {
            // 1. Draw the fill with the bolt shape excluded.
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current?.cgContext.clip(to: fillRect)
            let bigRect = innerRect.insetBy(dx: -2, dy: -2)
            let excludeBolt = NSBezierPath(rect: bigRect)
            excludeBolt.append(boltPath)
            excludeBolt.windingRule = .evenOdd
            excludeBolt.addClip()
            fill.setFill()
            fillPath.fill()
            NSGraphicsContext.restoreGraphicsState()

            // 2. Draw the part of the bolt that lies outside the fill in ink.
            NSGraphicsContext.saveGraphicsState()
            boltPath.addClip()
            let outsideFill = NSBezierPath(rect: innerRect.insetBy(dx: -2, dy: -2))
            let fillCutout = NSBezierPath(rect: fillRect)
            fillCutout.append(fillPath)
            outsideFill.append(fillCutout)
            outsideFill.windingRule = .evenOdd
            outsideFill.addClip()
            ink.setFill()
            boltPath.fill()
            NSGraphicsContext.restoreGraphicsState()
        } else {
            fill.setFill()
            fillPath.fill()
            ink.setFill()
            boltPath.fill()
        }

        NSGraphicsContext.restoreGraphicsState()
    }

    private static func makeBoltPath(center: NSPoint, transform: AffineTransform) -> NSBezierPath {
        // Classic lightning bolt, ~8.5 pt tall, centered in the battery body.
        let points: [NSPoint] = [
            NSPoint(x: 0.85, y: 4.15),
            NSPoint(x: -2.05, y: -0.15),
            NSPoint(x: -0.35, y: -0.15),
            NSPoint(x: -0.85, y: -4.15),
            NSPoint(x: 2.05, y: 0.15),
            NSPoint(x: 0.35, y: 0.15)
        ]
        let path = NSBezierPath()
        for (index, point) in points.enumerated() {
            let p = NSPoint(x: center.x + point.x, y: center.y + point.y)
            if index == 0 {
                path.move(to: p)
            } else {
                path.line(to: p)
            }
        }
        path.close()
        path.transform(using: transform)
        return path
    }
}
