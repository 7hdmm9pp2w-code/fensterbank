import AppKit

/// The standard About panel, with the thanks to aswas that the MIT licence asks to
/// keep and that Fensterbank owes anyway.
@MainActor
enum AboutPanel {
    static let aswasURL = URL(string: "https://github.com/x1phyr/aswas")!

    static func show() {
        let credits = NSMutableAttributedString(
            string: L10n.text("about.credits") + "\n",
            attributes: [
                .font: NSFont.systemFont(ofSize: NSFont.smallSystemFontSize),
                .foregroundColor: NSColor.secondaryLabelColor
            ]
        )
        credits.append(NSAttributedString(
            string: "github.com/x1phyr/aswas",
            attributes: [
                .font: NSFont.systemFont(ofSize: NSFont.smallSystemFontSize),
                .link: aswasURL
            ]
        ))
        let centered = NSMutableParagraphStyle()
        centered.alignment = .center
        credits.addAttribute(
            .paragraphStyle,
            value: centered,
            range: NSRange(location: 0, length: credits.length)
        )

        NSApp.activate(ignoringOtherApps: true)
        NSApp.orderFrontStandardAboutPanel(options: [.credits: credits])
    }
}
