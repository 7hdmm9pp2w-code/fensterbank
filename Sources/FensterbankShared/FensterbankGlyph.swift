import AppKit

/// The small Fensterbank symbol for Finder's toolbar and the menu bar: a window
/// with four panes resting on a sill, like the app icon. Drawn by hand, because no
/// system symbol says "windowsill" and a generic stack is lost among Finder's own
/// toolbar buttons.
public enum FensterbankGlyph {
    /// A template image, so macOS tints it for light, dark and pressed states.
    public static func image(pointSize: CGFloat = 18) -> NSImage {
        let size = NSSize(width: pointSize, height: pointSize)
        let image = NSImage(size: size, flipped: false) { rect in
            draw(in: rect)
            return true
        }
        image.isTemplate = true
        image.accessibilityDescription = "Fensterbank"
        return image
    }

    /// Draws on an 18 × 18 grid scaled to `rect`, origin at the bottom left.
    static func draw(in rect: NSRect) {
        let unit = rect.width / 18
        func r(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat) -> NSRect {
            NSRect(x: rect.minX + x * unit, y: rect.minY + y * unit, width: w * unit, height: h * unit)
        }
        NSColor.black.set()

        // The sill: wider than the window, solid.
        NSBezierPath(roundedRect: r(1, 1.5, 16, 2.75), xRadius: 1.1 * unit, yRadius: 1.1 * unit).fill()

        // The window frame, standing on the sill.
        let frameLine = 1.6 * unit
        let frame = NSBezierPath(
            roundedRect: r(3.8, 5.05, 10.4, 11.15),
            xRadius: 1.6 * unit,
            yRadius: 1.6 * unit
        )
        frame.lineWidth = frameLine
        frame.stroke()

        // The cross bars that make four panes.
        let bars = NSBezierPath()
        bars.lineWidth = 1.4 * unit
        bars.move(to: NSPoint(x: rect.minX + 9 * unit, y: rect.minY + 5.05 * unit))
        bars.line(to: NSPoint(x: rect.minX + 9 * unit, y: rect.minY + 16.2 * unit))
        bars.move(to: NSPoint(x: rect.minX + 3.8 * unit, y: rect.minY + 10.6 * unit))
        bars.line(to: NSPoint(x: rect.minX + 14.2 * unit, y: rect.minY + 10.6 * unit))
        bars.stroke()
    }
}
