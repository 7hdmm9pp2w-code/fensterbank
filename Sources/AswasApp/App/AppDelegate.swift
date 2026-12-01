import AppKit
import AswasCore
import FensterbankShared

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private static var initialMainWindowRequested = false
    private static var pendingMainWindowRequest = false
    static let menuBarOnlyKey = "menuBarOnly"
    static let mainWindowTitle = "Fensterbank"

    /// Owned here rather than by the SwiftUI scene, so commands from the Finder button
    /// reach the same state the menus and windows show.
    lazy var appState = AppState()

    /// True once launching has finished; until then it is unknown how the app started.
    private(set) static var hasFinishedLaunching = false
    /// False when macOS started the app to hand it a URL, i.e. for the Finder button.
    /// Only a launch by the user opens the main window.
    private(set) static var launchedByUser = true

    /// Menu-bar-only mode: no main window at launch, outcomes without the window.
    static var isMenuBarOnly: Bool {
        UserDefaults.standard.bool(forKey: menuBarOnlyKey)
    }

    static var isMainWindowVisible: Bool {
        NSApp.windows.contains { isMainWindow($0) && $0.isVisible }
    }

    func applicationWillFinishLaunching(_ notification: Notification) {
        // Takes the URL events before SwiftUI does, which would otherwise try to
        // open a window for each one.
        NSAppleEventManager.shared().setEventHandler(
            self,
            andSelector: #selector(handleGetURLEvent(_:withReplyEvent:)),
            forEventClass: AEEventClass(kInternetEventClass),
            andEventID: AEEventID(kAEGetURL)
        )
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        Self.launchedByUser = notification.userInfo?[NSApplication.launchIsDefaultUserInfoKey] as? Bool ?? true
        Self.hasFinishedLaunching = true
        if Self.isMenuBarOnly || !Self.launchedByUser {
            NSApp.setActivationPolicy(.accessory)
        } else {
            Self.prepareToShowMainWindow()
        }
        observeMainWindowLifecycle()
        AswasLog.app.info("Fensterbank launched (by user: \(Self.launchedByUser, privacy: .public))")
        AccessibilityRepairRunner.runIfNeeded()
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        false
    }

    func applicationShouldHandleReopen(
        _ sender: NSApplication,
        hasVisibleWindows flag: Bool
    ) -> Bool {
        Self.requestMainWindow()
        return true
    }

    func applicationWillTerminate(_ notification: Notification) {
        NotificationCenter.default.removeObserver(self)
    }

    @objc private func handleGetURLEvent(
        _ event: NSAppleEventDescriptor,
        withReplyEvent replyEvent: NSAppleEventDescriptor
    ) {
        guard let string = event.paramDescriptor(forKeyword: AEKeyword(keyDirectObject))?.stringValue,
              let url = URL(string: string),
              let command = FinderButtonCommand(url: url)
        else {
            AswasLog.app.error("Ignored a URL that is not a Fensterbank command")
            return
        }
        AswasLog.app.info("Finder button command: \(command.logName, privacy: .public)")
        let appState = self.appState
        Task { await appState.handle(command) }
    }

    static func prepareToShowMainWindow() {
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
    }

    /// Shows the main window, also when the request comes before the menu bar label
    /// that opens windows exists.
    static func requestMainWindow() {
        pendingMainWindowRequest = true
        prepareToShowMainWindow()
        NotificationCenter.default.post(name: .aswasShowMainWindow, object: nil)
    }

    static func consumeMainWindowRequest() -> Bool {
        defer { pendingMainWindowRequest = false }
        return pendingMainWindowRequest
    }

    static func consumeInitialMainWindowRequest() -> Bool {
        guard !initialMainWindowRequested else { return false }
        initialMainWindowRequested = true
        return true
    }

    private func observeMainWindowLifecycle() {
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(mainWindowDidBecomeKey(_:)),
            name: NSWindow.didBecomeKeyNotification,
            object: nil,
        )

        NotificationCenter.default.addObserver(
            self,
            selector: #selector(mainWindowWillClose(_:)),
            name: NSWindow.willCloseNotification,
            object: nil,
        )
    }

    @objc private func mainWindowDidBecomeKey(_ notification: Notification) {
        guard let window = notification.object as? NSWindow,
              Self.isMainWindow(window) else { return }
        Self.prepareToShowMainWindow()
    }

    @objc private func mainWindowWillClose(_ notification: Notification) {
        guard let window = notification.object as? NSWindow,
              Self.isMainWindow(window) else { return }
        Task { @MainActor in
            await Task.yield()
            let hasVisibleMainWindow = NSApp.windows.contains {
                Self.isMainWindow($0) && $0.isVisible
            }
            if !hasVisibleMainWindow {
                NSApp.setActivationPolicy(.accessory)
            }
        }
    }

    private static func isMainWindow(_ window: NSWindow) -> Bool {
        window.title == mainWindowTitle
    }
}

extension Notification.Name {
    static let aswasShowMainWindow = Notification.Name("fensterbank.show-main-window")
}
