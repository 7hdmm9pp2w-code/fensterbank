import AswasCore
import SwiftUI

struct MenuBarContent: View {
    @Bindable var appState: AppState
    @Environment(\.openWindow) private var openWindow
    @Environment(\.openSettings) private var openSettings
    @AppStorage("defaultRestoreMode") private var defaultRestoreMode = RestoreMode.open.rawValue

    private var restoreMode: RestoreMode {
        RestoreMode(rawValue: defaultRestoreMode) ?? .open
    }

    var body: some View {
        if let last = appState.workspaces.first {
            Button(L10n.text("menu.restore_last")) {
                Task { await appState.requestRestore(last, mode: restoreMode) }
            }
            Divider()
        }

        if appState.workspaces.isEmpty {
            Text(L10n.text("menu.no_workspaces"))
        } else {
            Menu(L10n.text("menu.workspaces")) {
                ForEach(appState.workspaces) { workspace in
                    Button(workspace.name) {
                        Task { await appState.requestRestore(workspace, mode: restoreMode) }
                    }
                }
            }
        }

        Divider()
        Button(L10n.text("menu.save_current")) {
            presentSave(closeAfterSave: false)
        }
        .disabled(appState.isOperating)
        Button(L10n.text("menu.save_front")) {
            Task { await appState.saveFrontWindow() }
        }
        .disabled(appState.isOperating)
        Button(L10n.text("menu.save_close")) {
            presentSave(closeAfterSave: true)
        }
        .disabled(appState.isOperating)

        if !appState.workspaces.isEmpty {
            Divider()
            Menu(L10n.text("menu.rename_workspace")) {
                ForEach(appState.workspaces) { workspace in
                    Button(workspace.name) {
                        Task { await appState.promptRename(workspace) }
                    }
                }
            }
            .disabled(appState.isOperating)
            Menu(L10n.text("menu.delete_workspace")) {
                ForEach(appState.workspaces) { workspace in
                    Button(workspace.name) {
                        Task { await appState.confirmDelete(workspace) }
                    }
                }
            }
            .disabled(appState.isOperating)
        }

        Divider()
        if !appState.isFinderButtonEnabled {
            Button(L10n.text("menu.enable_finder_button")) {
                appState.showFinderButtonSettings()
            }
        }
        Button(L10n.text("menu.open_app")) {
            AppDelegate.prepareToShowMainWindow()
            openWindow(id: "main")
        }
        Button(L10n.text("menu.settings")) {
            NSApp.activate(ignoringOtherApps: true)
            openSettings()
        }
        Button(L10n.text("menu.about")) { AboutPanel.show() }
        Button(L10n.text("menu.quit")) { NSApp.terminate(nil) }
    }

    private func presentSave(
        closeAfterSave: Bool,
        scope: WorkspaceCaptureScope = .allWindows
    ) {
        appState.notice = nil
        appState.pendingMenuSave = PendingMenuSave(
            closeAfterSave: closeAfterSave,
            scope: scope,
            suggestedName: suggestedName()
        )
        NSApp.activate(ignoringOtherApps: true)
        openWindow(id: "menu-save")
    }

    private func suggestedName() -> String {
        L10n.text(
            "save.default_name",
            Date().formatted(date: .abbreviated, time: .shortened)
        )
    }
}
