import AppKit
import FinderSync
import OSLog

/// The Fensterbank button in Finder's toolbar.
///
/// The extension watches no folders and never touches files. It only builds the
/// button's menu from the one list file the app writes for it and
/// passes each choice to the app as a `fensterbank://` URL. The app does the work,
/// because only it may drive Finder (Automation and Accessibility).
@objc(FinderSync)
final class FinderSync: FIFinderSync {
    private let log = Logger(subsystem: "io.github.7hdmm9pp2w-code.fensterbank", category: "finder-button")
    /// The workspaces behind the items of the menu shown last, by item tag.
    private var shownEntries: [FinderButtonEntry] = []
    /// The app's chosen language, carried by the shared list.
    private var languageCode: String?

    override init() {
        super.init()
        languageCode = loadIndex()?.languageCode
        // No badges, no context menus on files: the button needs no folders.
        FIFinderSyncController.default().directoryURLs = []
        log.info("Finder button loaded")
    }

    // MARK: Toolbar button

    override var toolbarItemName: String {
        "Fensterbank"
    }

    override var toolbarItemToolTip: String {
        text("toolbar.tooltip")
    }

    override var toolbarItemImage: NSImage {
        FensterbankGlyph.image()
    }

    override func menu(for menuKind: FIMenuKind) -> NSMenu? {
        guard menuKind == .toolbarItemMenu else { return nil }

        let index = loadIndex()
        shownEntries = index?.entries ?? []
        languageCode = index?.languageCode
        log.info("Menu built with \(self.shownEntries.count, privacy: .public) workspaces")

        let menu = NSMenu(title: "Fensterbank")
        menu.addItem(item(text("menu.save_window"), action: #selector(saveFrontWindow(_:))))
        menu.addItem(.separator())

        if shownEntries.isEmpty {
            let empty = NSMenuItem(title: text("menu.no_workspaces"), action: nil, keyEquivalent: "")
            empty.isEnabled = false
            menu.addItem(empty)
        } else {
            let header = NSMenuItem(title: text("menu.restore_header"), action: nil, keyEquivalent: "")
            header.isEnabled = false
            menu.addItem(header)
            for (position, entry) in shownEntries.enumerated() {
                let restore = item(entry.name, action: #selector(restoreWorkspace(_:)))
                restore.tag = position
                restore.indentationLevel = 1
                menu.addItem(restore)
            }

            menu.addItem(.separator())
            menu.addItem(workspaceSubmenu(text("menu.rename"), action: #selector(renameWorkspace(_:))))
            menu.addItem(workspaceSubmenu(text("menu.delete"), action: #selector(deleteWorkspace(_:))))
        }

        menu.addItem(.separator())
        menu.addItem(item(text("menu.open_app"), action: #selector(openApp(_:))))
        return menu
    }

    // MARK: Actions

    @objc private func saveFrontWindow(_ sender: NSMenuItem) {
        send(.saveFrontWindow)
    }

    @objc private func restoreWorkspace(_ sender: NSMenuItem) {
        guard let entry = entry(for: sender) else { return }
        send(.restore(entry.id))
    }

    @objc private func renameWorkspace(_ sender: NSMenuItem) {
        guard let entry = entry(for: sender) else { return }
        send(.rename(entry.id))
    }

    @objc private func deleteWorkspace(_ sender: NSMenuItem) {
        guard let entry = entry(for: sender) else { return }
        send(.delete(entry.id))
    }

    @objc private func openApp(_ sender: NSMenuItem) {
        send(.openApp)
    }

    // MARK: Helpers

    /// An item whose submenu lists every workspace; the tag is the entry's position.
    private func workspaceSubmenu(_ title: String, action: Selector) -> NSMenuItem {
        let parent = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        let submenu = NSMenu(title: title)
        for (position, entry) in shownEntries.enumerated() {
            let child = item(entry.name, action: action)
            child.tag = position
            submenu.addItem(child)
        }
        parent.submenu = submenu
        return parent
    }

    private func item(_ title: String, action: Selector) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: "")
        item.target = self
        return item
    }

    /// Finder hands the action a copy of the menu item, so the tag and the title are
    /// all that is left of it. The tag finds the entry; the title must still match,
    /// so a stale menu never acts on a different workspace.
    private func entry(for sender: NSMenuItem) -> FinderButtonEntry? {
        if shownEntries.indices.contains(sender.tag),
           shownEntries[sender.tag].name == sender.title {
            return shownEntries[sender.tag]
        }
        let matches = (loadIndex()?.entries ?? []).filter { $0.name == sender.title }
        guard matches.count == 1 else {
            log.error("Menu item matched \(matches.count, privacy: .public) workspaces; nothing sent")
            return nil
        }
        return matches[0]
    }

    private func loadIndex() -> FinderButtonIndex? {
        FinderButtonIndex.read(from: FinderButtonIndex.sharedDirectory())
    }

    /// Opens the command URL in the app this extension ships inside, so a second copy
    /// of Fensterbank elsewhere on disk never receives it. Finder stays in front;
    /// the app brings Finder forward itself where a restore needs that.
    private func send(_ command: FinderButtonCommand) {
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.activates = false
        let appURL = Bundle.main.bundleURL
            .deletingLastPathComponent()   // PlugIns
            .deletingLastPathComponent()   // Contents
            .deletingLastPathComponent()   // Fensterbank.app
        let log = self.log
        if appURL.pathExtension == "app" {
            NSWorkspace.shared.open(
                [command.url],
                withApplicationAt: appURL,
                configuration: configuration
            ) { _, error in
                if error != nil {
                    log.error("Command could not reach the app")
                }
            }
        } else {
            NSWorkspace.shared.open(command.url, configuration: configuration) { _, error in
                if error != nil {
                    log.error("Command could not reach the app")
                }
            }
        }
    }

    /// Follows the language chosen in the app, which the shared list carries.
    private func text(_ key: String) -> String {
        let bundle = languageCode
            .flatMap { Bundle.main.path(forResource: $0, ofType: "lproj") }
            .flatMap(Bundle.init(path:))
            ?? Bundle.main
        return bundle.localizedString(forKey: key, value: nil, table: nil)
    }
}
