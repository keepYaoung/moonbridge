import AppKit

/// Menu bar template icons drawn in code from the app-icon mark
/// (crescent moon over a suspension bridge). Template rendering uses
/// alpha only, so the system recolors them for light/dark menu bars.
/// State: running = solid moon over the bridge, stopped = dimmed moon.
enum StatusIcon {
    static let running = make(moonAlpha: 1.0)
    static let stopped = make(moonAlpha: 0.35)

    private static func make(moonAlpha: CGFloat) -> NSImage {
        let image = NSImage(size: NSSize(width: 18, height: 18), flipped: false) { _ in
            NSColor.black.set()

            // Deck across the bottom.
            NSBezierPath(roundedRect: NSRect(x: 1, y: 3.2, width: 16, height: 1.3),
                         xRadius: 0.6, yRadius: 0.6).fill()

            // Towers.
            for x in [4.4, 12.4] {
                NSBezierPath(roundedRect: NSRect(x: x, y: 4.2, width: 1.2, height: 4.6),
                             xRadius: 0.5, yRadius: 0.5).fill()
            }

            // Main cables: side spans rising to the tower tops, catenary dip between.
            let cable = NSBezierPath()
            cable.lineWidth = 1.1
            cable.lineCapStyle = .round
            cable.move(to: NSPoint(x: 1.2, y: 4.6))
            cable.quadCurve(to: NSPoint(x: 5, y: 8.6), control: NSPoint(x: 3.4, y: 5.2))
            cable.quadCurve(to: NSPoint(x: 13, y: 8.6), control: NSPoint(x: 9, y: 4.4))
            cable.quadCurve(to: NSPoint(x: 16.8, y: 4.6), control: NSPoint(x: 14.6, y: 5.2))
            cable.stroke()

            // Crescent: full disc with an offset disc punched out.
            // The punch must be fully opaque or destinationOut only
            // partially clears the dimmed disc.
            NSColor.black.withAlphaComponent(moonAlpha).set()
            NSBezierPath(ovalIn: NSRect(x: 5.6, y: 9.6, width: 6.8, height: 6.8)).fill()
            NSColor.black.set()
            NSGraphicsContext.current?.compositingOperation = .destinationOut
            NSBezierPath(ovalIn: NSRect(x: 7.6, y: 11.2, width: 6.0, height: 6.0)).fill()
            return true
        }
        image.isTemplate = true
        image.accessibilityDescription = "moonbridge"
        return image
    }
}

private extension NSBezierPath {
    /// Quadratic Bézier via the equivalent cubic (control points at 2/3).
    func quadCurve(to end: NSPoint, control: NSPoint) {
        let c1 = NSPoint(x: currentPoint.x + 2 * (control.x - currentPoint.x) / 3,
                         y: currentPoint.y + 2 * (control.y - currentPoint.y) / 3)
        let c2 = NSPoint(x: end.x + 2 * (control.x - end.x) / 3,
                         y: end.y + 2 * (control.y - end.y) / 3)
        curve(to: end, controlPoint1: c1, controlPoint2: c2)
    }
}
