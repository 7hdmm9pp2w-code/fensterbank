import AppKit
import AswasCore
import FensterbankShared
import FinderSync

/// The app's side of the Finder button: it tells whether the Finder extension is
/// switched on and keeps the list the button's menu shows up to date.
@MainActor
enum FinderButtonBridge {
    /// Whether the user has switched on the Finder extension in System Settings.
    static var isEnabled: Bool {
        FIFinderSyncController.isExtensionEnabled
    }

    /// Opens the place in System Settings where Finder extensions are switched on.
    static func showExtensionSettings() {
        FIFinderSyncController.showExtensionManagementInterface()
    }

    /// Writes the workspace names and IDs, never folder paths, into the App Group
    /// container the sandboxed extension may read.
    static func publish(_ workspaces: [WorkspaceSnapshot]) {
        guard let container = FinderButtonIndex.containerURL() else {
            AswasLog.app.error("App Group container unavailable; the Finder button keeps its last list")
            return
        }
        let index = FinderButtonIndex(
            entries: workspaces.map {
                FinderButtonEntry(
                    id: $0.id,
                    name: $0.name,
                    windowCount: $0.finder.windows.count,
                    tabCount: $0.finder.tabCount
                )
            },
            languageCode: AswasLocalization.language.localizationCode
        )
        do {
            try index.write(to: container)
        } catch {
            AswasLog.app.error("Finder button list could not be written")
        }
    }

    /// Fensterbank keeps its own workspace folder. On the first launch it copies the
    /// workspaces of an installed aswas, which it is built on, so nothing is lost; the
    /// aswas folder stays as it is.
    static func adoptAswasWorkspacesIfNeeded(into root: URL, fileManager: FileManager = .default) {
        guard !fileManager.fileExists(atPath: root.path) else { return }
        let aswasRoot = root.deletingLastPathComponent()
            .appendingPathComponent("aswas", isDirectory: true)
        guard fileManager.fileExists(atPath: aswasRoot.path) else { return }
        do {
            try fileManager.copyItem(at: aswasRoot, to: root)
            AswasLog.persistence.info("Copied the aswas workspace folder on first launch")
        } catch {
            AswasLog.persistence.error("Could not copy the aswas workspace folder")
        }
    }
}

extension FinderButtonCommand {
    /// The command's kind for the log; never a workspace name or ID.
    var logName: String {
        switch self {
        case .saveFrontWindow: "save-front"
        case .restore: "restore"
        case .delete: "delete"
        case .openApp: "open"
        }
    }
}
