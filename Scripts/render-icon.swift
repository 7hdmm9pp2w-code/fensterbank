// Draws the Fensterbank app icon: a window resting on a windowsill.
//
//   swift Scripts/render-icon.swift <output-directory>
//
// Writes app-icon-1024.png and the AppIcon.appiconset sizes. Plain Core Graphics,
// no SF Symbols (their licence excludes app icons).
import AppKit

let output = URL(fileURLWithPath: CommandLine.arguments.dropFirst().first ?? ".", isDirectory: true)

func color(_ hex: UInt32, _ alpha: CGFloat = 1) -> NSColor {
    NSColor(
        srgbRed: CGFloat((hex >> 16) & 0xFF) / 255,
        green: CGFloat((hex >> 8) & 0xFF) / 255,
        blue: CGFloat(hex & 0xFF) / 255,
        alpha: alpha
    )
}

func draw(in context: CGContext, size: CGFloat) {
    let s = size / 1024
    context.scaleBy(x: s, y: s)

    // Squircle-ish tile on Apple's 1024 grid (824 pt body, 100 pt margin).
    let tile = CGRect(x: 100, y: 100, width: 824, height: 824)
    let tilePath = NSBezierPath(roundedRect: tile, xRadius: 185, yRadius: 185)
    NSGraphicsContext.saveGraphicsState()
    let shadow = NSShadow()
    shadow.shadowColor = color(0x000000, 0.28)
    shadow.shadowBlurRadius = 24
    shadow.shadowOffset = NSSize(width: 0, height: -10)
    shadow.set()
    color(0x1F3A5F).setFill()
    tilePath.fill()
    NSGraphicsContext.restoreGraphicsState()

    NSGraphicsContext.saveGraphicsState()
    tilePath.addClip()
    NSGradient(colors: [color(0x2C5E8F), color(0x173252)])!.draw(in: tile, angle: -90)

    // Wall glow behind the window.
    NSGradient(colors: [color(0xFFFFFF, 0.10), color(0xFFFFFF, 0)])!
        .draw(in: NSBezierPath(ovalIn: CGRect(x: 170, y: 330, width: 684, height: 560)),
              relativeCenterPosition: .zero)

    // Window frame.
    let frame = CGRect(x: 262, y: 360, width: 500, height: 440)
    color(0xF4EFE6).setFill()
    NSBezierPath(roundedRect: frame, xRadius: 30, yRadius: 30).fill()

    // Four panes of sky, the upper ones a little brighter.
    let inset: CGFloat = 34
    let bar: CGFloat = 26
    let glass = frame.insetBy(dx: inset, dy: inset)
    let paneW = (glass.width - bar) / 2
    let paneH = (glass.height - bar) / 2
    for row in 0..<2 {
        for column in 0..<2 {
            let pane = CGRect(
                x: glass.minX + CGFloat(column) * (paneW + bar),
                y: glass.minY + CGFloat(row) * (paneH + bar),
                width: paneW,
                height: paneH
            )
            let top = row == 1 ? color(0xA8D8F5) : color(0x8CC7EE)
            let bottom = row == 1 ? color(0x6FB3E3) : color(0x4F97CF)
            let path = NSBezierPath(roundedRect: pane, xRadius: 10, yRadius: 10)
            NSGradient(colors: [top, bottom])!.draw(in: path, angle: -90)
            // A soft reflection.
            NSGraphicsContext.saveGraphicsState()
            path.addClip()
            let streak = NSBezierPath()
            streak.move(to: CGPoint(x: pane.minX + pane.width * 0.15, y: pane.maxY))
            streak.line(to: CGPoint(x: pane.minX + pane.width * 0.45, y: pane.maxY))
            streak.line(to: CGPoint(x: pane.minX + pane.width * 0.05, y: pane.minY))
            streak.line(to: CGPoint(x: pane.minX - pane.width * 0.25, y: pane.minY))
            streak.close()
            color(0xFFFFFF, 0.18).setFill()
            streak.fill()
            NSGraphicsContext.restoreGraphicsState()
        }
    }

    // The sill: a stone slab wider than the window, with its front edge.
    let sillTop = CGRect(x: 196, y: 300, width: 632, height: 62)
    color(0x000000, 0.22).setFill()
    NSBezierPath(roundedRect: sillTop.offsetBy(dx: 0, dy: -18), xRadius: 18, yRadius: 18).fill()
    NSGradient(colors: [color(0xFFFFFF), color(0xE3DACB)])!
        .draw(in: NSBezierPath(roundedRect: sillTop, xRadius: 18, yRadius: 18), angle: -90)
    let sillFront = CGRect(x: 196, y: 262, width: 632, height: 52)
    NSGradient(colors: [color(0xD2C6B2), color(0xB9AB94)])!
        .draw(in: NSBezierPath(roundedRect: sillFront, xRadius: 16, yRadius: 16), angle: -90)

    // Three folder tabs lying on the sill: the saved Finder tabs.
    let folderColors: [UInt32] = [0x6CB4F0, 0x4E9BE0, 0x3A84CC]
    for (position, hex) in folderColors.enumerated() {
        let x = 300 + CGFloat(position) * 150
        let body = CGRect(x: x, y: 330, width: 124, height: 64)
        let tab = CGRect(x: x + 8, y: 384, width: 52, height: 22)
        color(hex).setFill()
        NSBezierPath(roundedRect: tab, xRadius: 8, yRadius: 8).fill()
        NSBezierPath(roundedRect: body, xRadius: 12, yRadius: 12).fill()
        color(0xFFFFFF, 0.22).setFill()
        NSBezierPath(roundedRect: CGRect(x: x, y: 372, width: 124, height: 22), xRadius: 10, yRadius: 10).fill()
    }

    NSGraphicsContext.restoreGraphicsState()
}

func png(size: Int) -> Data {
    let rep = NSBitmapImageRep(
        bitmapDataPlanes: nil, pixelsWide: size, pixelsHigh: size,
        bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
        colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0
    )!
    let graphics = NSGraphicsContext(bitmapImageRep: rep)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = graphics
    draw(in: graphics.cgContext, size: CGFloat(size))
    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])!
}

try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
try png(size: 1024).write(to: output.appendingPathComponent("app-icon-1024.png"))
for base in [16, 32, 128, 256, 512] {
    try png(size: base).write(to: output.appendingPathComponent("icon_\(base)x\(base).png"))
    try png(size: base * 2).write(to: output.appendingPathComponent("icon_\(base)x\(base)@2x.png"))
}
print("Icons written to \(output.path)")
