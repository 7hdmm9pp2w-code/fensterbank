import AppKit
import SwiftUI

/// Shows the outcome of an operation without needing the main window.
///
/// Successes appear as a small banner below the menu bar that fades out on its own and
/// never takes focus. Problems open an alert that waits for the user, because they
/// usually mean something was not saved or not restored.
@MainActor
enum NoticePresenter {
    private static var panel: NSPanel?
    private static var bannerToken = UUID()

    static func present(_ notice: UserFacingNotice) {
        if notice.isProblem {
            showAlert(notice)
        } else {
            showBanner(notice)
        }
    }

    private static func showAlert(_ notice: UserFacingNotice) {
        hideBanner(token: bannerToken)
        NSApp.activate(ignoringOtherApps: true)
        let alert = NSAlert()
        alert.messageText = notice.title
        alert.informativeText = notice.message
        alert.alertStyle = .warning
        alert.addButton(withTitle: L10n.text("common.ok"))
        alert.runModal()
    }

    private static func showBanner(_ notice: UserFacingNotice) {
        let content = NSHostingView(rootView: NoticeBanner(title: notice.title, message: notice.message))
        let size = content.fittingSize
        let panel = self.panel ?? makePanel()
        self.panel = panel
        panel.contentView = content
        panel.setContentSize(size)
        if let screen = NSScreen.main {
            let visible = screen.visibleFrame
            panel.setFrameOrigin(NSPoint(
                x: visible.maxX - size.width - 16,
                y: visible.maxY - size.height - 12
            ))
        }
        panel.alphaValue = 0
        panel.orderFrontRegardless()
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.15
            panel.animator().alphaValue = 1
        }

        let token = UUID()
        bannerToken = token
        // A banner with a note, such as a window moved to another display, stays
        // long enough to be read.
        let duration: Duration = notice.message.count > 60 ? .seconds(5) : .seconds(2.5)
        Task { @MainActor in
            try? await Task.sleep(for: duration)
            hideBanner(token: token)
        }
    }

    private static func hideBanner(token: UUID) {
        guard token == bannerToken, let panel, panel.isVisible else { return }
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.25
            panel.animator().alphaValue = 0
        }
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(300))
            // A newer banner may have reused the panel in the meantime.
            if token == bannerToken { panel.orderOut(nil) }
        }
    }

    private static func makePanel() -> NSPanel {
        let panel = NSPanel(
            contentRect: .zero,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.isFloatingPanel = true
        panel.level = .statusBar
        panel.backgroundColor = .clear
        panel.isOpaque = false
        panel.hasShadow = true
        panel.ignoresMouseEvents = true
        panel.hidesOnDeactivate = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient, .ignoresCycle]
        return panel
    }
}

private struct NoticeBanner: View {
    let title: String
    let message: String

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(.headline)
                .lineLimit(2)
            if !message.isEmpty {
                Text(message)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .frame(width: 320, alignment: .leading)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }
}
