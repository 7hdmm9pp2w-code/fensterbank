import AswasCore
import FensterbankShared
import SwiftUI

@main
struct AswasApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @AppStorage(AswasLocalization.languageDefaultsKey)
    private var appLanguage = AswasLanguage.system.rawValue

    private var appState: AppState {
        appDelegate.appState
    }

    var body: some Scene {
        MenuBarExtra {
            MenuBarContent(appState: appState)
                .id(appLanguage)
        } label: {
            MenuBarStatusLabel(appState: appState)
        }
        .menuBarExtraStyle(.menu)

        Window(AppDelegate.mainWindowTitle, id: "main") {
            WorkspaceListView(appState: appState)
                .id(appLanguage)
                .frame(minWidth: 860, minHeight: 560)
                .task { await appState.refresh() }
        }
        .defaultSize(width: 1120, height: 720)

        Window(L10n.text("save.title"), id: "menu-save") {
            MenuBarSaveView(appState: appState)
                .id(appLanguage)
        }
        .windowResizability(.contentSize)

        Settings {
            SettingsView(appState: appState)
                .id(appLanguage)
                .frame(width: 600, height: 440)
        }
    }
}

private struct MenuBarStatusLabel: View {
    let appState: AppState
    @Environment(\.openWindow) private var openWindow
    @AppStorage(AswasLocalization.languageDefaultsKey)
    private var appLanguage = AswasLanguage.system.rawValue

    var body: some View {
        Label {
            Text("Fensterbank")
        } icon: {
            Image(nsImage: FensterbankGlyph.image(pointSize: 16))
        }
            .task {
                // The menu lists workspaces even when the main window never opens.
                await appState.refresh()
                // Only now is it known whether the user or the Finder button started
                // the app; only the user's own launch opens the main window.
                while !AppDelegate.hasFinishedLaunching {
                    try? await Task.sleep(for: .milliseconds(20))
                }
                let showAtLaunch = AppDelegate.consumeInitialMainWindowRequest()
                    && AppDelegate.launchedByUser
                    && !AppDelegate.isMenuBarOnly
                if AppDelegate.consumeMainWindowRequest() || showAtLaunch {
                    AppDelegate.prepareToShowMainWindow()
                    openWindow(id: "main")
                }
            }
            .onReceive(NotificationCenter.default.publisher(for: .aswasShowMainWindow)) { _ in
                _ = AppDelegate.consumeMainWindowRequest()
                AppDelegate.prepareToShowMainWindow()
                openWindow(id: "main")
            }
            .onChange(of: appLanguage) { _, _ in
                // The Finder button follows the language chosen here.
                FinderButtonBridge.publish(appState.workspaces)
            }
    }
}
