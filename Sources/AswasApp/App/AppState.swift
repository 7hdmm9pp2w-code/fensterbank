import AppKit
import AswasCore
import FensterbankShared
import Foundation
import Observation
import ServiceManagement

struct UserFacingNotice: Identifiable, Equatable {
    let id = UUID()
    var title: String
    var message: String
    /// Shown without the main window, problems wait for the user; everything else
    /// is a short banner.
    var isProblem = false
}

struct PendingReplace: Equatable {
    var workspace: WorkspaceSnapshot
    var preview: FinderCaptureResult
}

struct PendingMenuSave: Equatable {
    let id = UUID()
    var closeAfterSave: Bool
    var scope: WorkspaceCaptureScope = .allWindows
    var suggestedName: String
}

@MainActor
@Observable
final class AppState {
    var workspaces: [WorkspaceSnapshot] = []
    var isOperating = false
    var isAwaitingAccessibilityPermission = false
    var notice: UserFacingNotice?
    var pendingMenuSave: PendingMenuSave?
    var pendingReplace: PendingReplace?
    var pendingDelete: WorkspaceSnapshot?
    /// Whether the Finder extension is switched on in System Settings.
    var isFinderButtonEnabled = true
    var capabilities = FinderCapabilities(
        automationPermission: .notDetermined,
        accessibilityPermission: .required,
        canCaptureWindows: false,
        canRestoreWindows: false,
        canCaptureTabs: false,
        canRestoreTabs: false
    )

    @ObservationIgnored private let integration: FinderAppleScriptIntegration
    @ObservationIgnored private let libraryService: WorkspaceLibraryService
    @ObservationIgnored private let captureService: WorkspaceCaptureService
    @ObservationIgnored private let restoreService: WorkspaceRestoreService
    @ObservationIgnored private let saveAndCloseService: SaveAndCloseService
    @ObservationIgnored let workspaceDataDirectory: URL

    init() {
        let rootDirectory = (try? JSONWorkspaceRepository.defaultRootDirectory(
            folderName: FinderButtonIndex.folderName
        ))
            ?? FileManager.default.homeDirectoryForCurrentUser
                .appendingPathComponent("Library/Application Support/Fensterbank", isDirectory: true)
        FinderButtonBridge.adoptAswasWorkspacesIfNeeded(into: rootDirectory)
        let repository = JSONWorkspaceRepository(rootDirectory: rootDirectory)
        let integration = FinderAppleScriptIntegration()
        let captureService = WorkspaceCaptureService(
            integration: integration,
            repository: repository
        )

        self.workspaceDataDirectory = rootDirectory
        self.integration = integration
        self.libraryService = WorkspaceLibraryService(repository: repository)
        self.captureService = captureService
        self.restoreService = WorkspaceRestoreService(
            integration: integration,
            repository: repository
        )
        self.saveAndCloseService = SaveAndCloseService(
            captureService: captureService,
            integration: integration
        )
    }

    func refresh() async {
        do {
            workspaces = try await libraryService.list()
            FinderButtonBridge.publish(workspaces)
            capabilities = await integration.checkCapabilities()
        } catch {
            showError(error)
        }
        isFinderButtonEnabled = FinderButtonBridge.isEnabled
    }

    /// Carries out what the Finder button asked for. The extension only knows names
    /// and IDs; everything that touches Finder happens here, as from the menu bar.
    func handle(_ command: FinderButtonCommand) async {
        switch command {
        case .saveFrontWindow:
            await saveFrontWindow()
        case .restore(let id):
            guard let workspace = await workspace(withID: id) else { return }
            let mode = UserDefaults.standard.string(forKey: "defaultRestoreMode")
                .flatMap(RestoreMode.init(rawValue:)) ?? .open
            await requestRestore(workspace, mode: mode)
        case .rename(let id):
            guard let workspace = await workspace(withID: id) else { return }
            await promptRename(workspace)
        case .delete(let id):
            guard let workspace = await workspace(withID: id) else { return }
            await confirmDelete(workspace)
        case .openApp:
            AppDelegate.requestMainWindow()
        }
    }

    func showFinderButtonSettings() {
        FinderButtonBridge.showExtensionSettings()
    }

    func refreshFinderButtonState() {
        isFinderButtonEnabled = FinderButtonBridge.isEnabled
    }

    /// The workspace the Finder button meant. A freshly launched app has not read its
    /// library yet, and a menu opened before a change may name one that is gone.
    private func workspace(withID id: UUID) async -> WorkspaceSnapshot? {
        if let workspace = workspaces.first(where: { $0.id == id }) {
            return workspace
        }
        await refreshAfterOperation()
        if let workspace = workspaces.first(where: { $0.id == id }) {
            return workspace
        }
        present(UserFacingNotice(
            title: L10n.text("notice.workspace_missing_title"),
            message: L10n.text("notice.workspace_missing_message"),
            isProblem: true
        ))
        return nil
    }

    func requestAutomationPermission() async {
        isOperating = true
        let status = await integration.requestAutomationPermission()
        isOperating = false
        capabilities = await integration.checkCapabilities()
        if status != .granted {
            present(UserFacingNotice(
                title: L10n.text("notice.permission_title"),
                message: L10n.text("notice.permission_message"),
                isProblem: true
            ))
        }
    }

    func requestAccessibilityPermission() async {
        isOperating = true
        let status = await integration.requestAccessibilityPermission()
        isOperating = false
        capabilities = await integration.checkCapabilities()
        isAwaitingAccessibilityPermission = status != .granted
    }

    func recheckPermissions() async {
        isFinderButtonEnabled = FinderButtonBridge.isEnabled
        capabilities = await integration.checkCapabilities()
        isAwaitingAccessibilityPermission = false
    }

    func openAccessibilitySettings() {
        guard let url = URL(
            string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility"
        ) else { return }
        NSWorkspace.shared.open(url)
    }

    func saveWorkspace(
        named name: String,
        closeAfterSave: Bool,
        scope: WorkspaceCaptureScope = .allWindows
    ) async {
        guard beginOperation() else { return }
        defer { endOperation() }
        do {
            if closeAfterSave {
                let result = try await saveAndCloseService.createWorkspaceAndClose(
                    named: name,
                    scope: scope
                )
                await refreshAfterOperation()
                present(UserFacingNotice(
                    title: L10n.text("notice.saved_close_title", result.workspace.name),
                    message: L10n.text(
                        "notice.saved_close_message",
                        result.workspace.finder.windows.count,
                        result.closedWindowCount,
                        warningSuffix(result.warnings, errors: result.errors)
                    ),
                    isProblem: Self.needsAttention(result.warnings, errors: result.errors)
                ))
            } else {
                let result = try await captureService.createWorkspace(named: name, scope: scope)
                await refreshAfterOperation()
                present(UserFacingNotice(
                    title: L10n.text("notice.saved_title", result.workspace.name),
                    message: L10n.text(
                        "notice.saved_message",
                        result.workspace.finder.windows.count,
                        result.workspace.finder.tabCount,
                        warningSuffix(result.warnings, errors: [])
                    ),
                    isProblem: Self.needsAttention(result.warnings, errors: [])
                ))
            }
        } catch {
            showError(error)
        }
    }

    func updateWorkspace(_ workspace: WorkspaceSnapshot) async {
        guard beginOperation() else { return }
        defer { endOperation() }
        do {
            let result = try await captureService.updateWorkspace(id: workspace.id)
            await refreshAfterOperation()
            present(UserFacingNotice(
                title: L10n.text("notice.updated_title", result.workspace.name),
                message: L10n.text(
                    "notice.updated_message",
                    result.workspace.finder.windows.count,
                    warningSuffix(result.warnings, errors: [])
                ),
                isProblem: Self.needsAttention(result.warnings, errors: [])
            ))
        } catch {
            showError(error)
        }
    }

    func updateWorkspaceAndClose(_ workspace: WorkspaceSnapshot) async {
        guard beginOperation() else { return }
        defer { endOperation() }
        do {
            let result = try await saveAndCloseService.updateWorkspaceAndClose(id: workspace.id)
            await refreshAfterOperation()
            present(UserFacingNotice(
                title: L10n.text("notice.updated_close_title", result.workspace.name),
                message: L10n.text(
                    "notice.updated_close_message",
                    result.closedWindowCount,
                    warningSuffix(result.warnings, errors: result.errors)
                ),
                isProblem: Self.needsAttention(result.warnings, errors: result.errors)
            ))
        } catch {
            showError(error)
        }
    }

    func renameWorkspace(_ workspace: WorkspaceSnapshot, to name: String) async {
        guard beginOperation() else { return }
        defer { endOperation() }
        do {
            _ = try await libraryService.rename(id: workspace.id, to: name)
            await refreshAfterOperation()
        } catch {
            showError(error)
        }
    }

    @discardableResult
    func deleteWorkspace(_ workspace: WorkspaceSnapshot) async -> Bool {
        guard beginOperation() else { return false }
        pendingDelete = nil
        defer { endOperation() }
        do {
            try await libraryService.delete(id: workspace.id)
            await refreshAfterOperation()
            return true
        } catch {
            showError(error)
            return false
        }
    }

    /// Saves the frontmost Finder window in one step. The workspace is named after the
    /// folder that contains all of its tabs, and an earlier front-window save with that
    /// name is replaced (the repository keeps a backup), so each folder has one entry.
    func saveFrontWindow() async {
        guard beginOperation() else { return }
        defer { endOperation() }
        do {
            let draftName = L10n.text(
                "save.default_name",
                Date().formatted(date: .abbreviated, time: .shortened)
            )
            let result = try await captureService.createWorkspace(named: draftName, scope: .frontWindow)
            var saved = result.workspace
            var replacedEarlier = false
            if let name = Self.folderName(containing: saved.finder) {
                for earlier in workspaces
                where earlier.name == name && earlier.captureScope == .frontWindow && earlier.id != saved.id {
                    try await libraryService.delete(id: earlier.id)
                    replacedEarlier = true
                }
                saved = try await libraryService.rename(id: saved.id, to: name)
            }
            await refreshAfterOperation()
            present(UserFacingNotice(
                title: L10n.text(replacedEarlier ? "notice.updated_title" : "notice.saved_title", saved.name),
                message: L10n.text(
                    "notice.saved_message",
                    saved.finder.windows.count,
                    saved.finder.tabCount,
                    warningSuffix(result.warnings, errors: [])
                ),
                isProblem: Self.needsAttention(result.warnings, errors: [])
            ))
        } catch {
            showError(error)
        }
    }

    /// The name of the deepest folder that contains every tab, unless that is the home
    /// folder or one directly below it, which would make a meaningless name.
    static func folderName(containing state: FinderWorkspaceState) -> String? {
        let paths = state.windows.flatMap(\.tabs).map(\.path)
        guard let first = paths.first else { return nil }
        var common = URL(fileURLWithPath: first).standardizedFileURL.pathComponents
        for path in paths.dropFirst() {
            let components = URL(fileURLWithPath: path).standardizedFileURL.pathComponents
            common = Array(zip(common, components).prefix { $0 == $1 }.map(\.0))
        }
        let home = FileManager.default.homeDirectoryForCurrentUser.standardizedFileURL.pathComponents
        guard common.count > 1 else { return nil }
        if common.starts(with: home) {
            guard common.count > home.count + 1 else { return nil }
        } else if common.count <= 2 {
            return nil
        }
        return common.last
    }

    /// Deletes from the menu bar after a confirmation that needs no main window.
    /// Asks for a new name in a small dialog. The Finder button and the menu bar use
    /// it; the library window renames in place.
    func promptRename(_ workspace: WorkspaceSnapshot) async {
        NSApp.activate(ignoringOtherApps: true)
        let alert = NSAlert()
        alert.messageText = L10n.text("workspace.rename_title")
        let field = NSTextField(string: workspace.name)
        field.frame = NSRect(x: 0, y: 0, width: 300, height: 24)
        field.lineBreakMode = .byTruncatingTail
        alert.accessoryView = field
        alert.addButton(withTitle: L10n.text("common.rename"))
        alert.addButton(withTitle: L10n.text("common.cancel"))
        alert.window.initialFirstResponder = field
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        let name = field.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, name != workspace.name else { return }
        await renameWorkspace(workspace, to: name)
    }

    func confirmDelete(_ workspace: WorkspaceSnapshot) async {
        NSApp.activate(ignoringOtherApps: true)
        let alert = NSAlert()
        alert.messageText = L10n.text("workspace.delete_title")
        alert.informativeText = workspace.name + "\n\n" + L10n.text("workspace.delete_message")
        alert.alertStyle = .warning
        alert.addButton(withTitle: L10n.text("common.delete"))
        alert.addButton(withTitle: L10n.text("common.cancel"))
        alert.buttons.first?.hasDestructiveAction = true
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        if await deleteWorkspace(workspace) {
            NoticePresenter.present(UserFacingNotice(
                title: L10n.text("notice.deleted_title", workspace.name),
                message: ""
            ))
        }
    }

    func requestRestore(_ workspace: WorkspaceSnapshot, mode: RestoreMode) async {
        guard await prepareTabRestoreIfNeeded(for: workspace) else { return }

        if mode == .replace {
            guard beginOperation() else { return }
            defer { endOperation() }
            do {
                let preview = try await restoreService.previewReplace()
                pendingReplace = PendingReplace(workspace: workspace, preview: preview)
                if !AppDelegate.isMainWindowVisible {
                    NotificationCenter.default.post(name: .aswasShowMainWindow, object: nil)
                }
            } catch FinderIntegrationError.noReadableWindows {
                endOperation()
                await performRestore(workspace, mode: .open)
            } catch {
                showError(error)
            }
        } else {
            await performRestore(workspace, mode: .open)
        }
    }

    func openWindow(_ window: FinderWindowState, from workspace: WorkspaceSnapshot) async {
        guard await prepareTabRestoreIfNeeded(for: window) else { return }
        guard beginOperation() else { return }
        defer { endOperation() }
        do {
            let result = try await restoreService.restore(window: window)
            present(UserFacingNotice(
                title: L10n.text("notice.window_opened_title"),
                message: L10n.text(
                    "notice.window_opened_message",
                    result.restoredTabCount,
                    workspace.name,
                    warningSuffix(result.warnings, errors: result.errors)
                ),
                isProblem: Self.needsAttention(result.warnings, errors: result.errors)
            ))
        } catch {
            showError(error)
        }
    }

    func confirmReplace(_ pending: PendingReplace) async {
        pendingReplace = nil
        await performRestore(pending.workspace, mode: .replace)
    }

    func cancelReplace() {
        pendingReplace = nil
    }

    func openWorkspaceDataFolder() {
        NSWorkspace.shared.open(workspaceDataDirectory)
    }

    func setLaunchAtLogin(_ enabled: Bool) {
        do {
            if enabled {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
        } catch {
            showError(error)
        }
    }

    private func performRestore(_ workspace: WorkspaceSnapshot, mode: RestoreMode) async {
        guard beginOperation() else { return }
        defer { endOperation() }
        do {
            let result = try await restoreService.restore(id: workspace.id, mode: mode)
            present(UserFacingNotice(
                title: L10n.text("notice.restored_title", workspace.name),
                message: L10n.text(
                    "notice.restored_message",
                    result.restoredWindowCount,
                    result.restoredTabCount,
                    warningSuffix(result.warnings, errors: result.errors)
                ),
                isProblem: Self.needsAttention(result.warnings, errors: result.errors)
            ))
        } catch {
            showError(error)
        }
    }

    private func prepareTabRestoreIfNeeded(for workspace: WorkspaceSnapshot) async -> Bool {
        guard workspace.finder.windows.contains(where: { $0.tabs.count > 1 }) else {
            return true
        }

        return await prepareTabRestore()
    }

    private func prepareTabRestoreIfNeeded(for window: FinderWindowState) async -> Bool {
        guard window.tabs.count > 1 else { return true }
        return await prepareTabRestore()
    }

    /// Restoring tabs needs Finder control and Accessibility. The capability check
    /// never asks, so this asks for whichever is still missing; macOS shows its own
    /// prompt. When one stays missing, a notice says so: a restore started from the
    /// Finder button has no window that could show it otherwise.
    private func prepareTabRestore() async -> Bool {
        capabilities = await integration.checkCapabilities()
        guard !capabilities.canRestoreTabs else { return true }

        if capabilities.automationPermission != .granted {
            let status = await integration.requestAutomationPermission()
            capabilities = await integration.checkCapabilities()
            guard status == .granted else {
                present(UserFacingNotice(
                    title: L10n.text("notice.permission_title"),
                    message: L10n.text("notice.permission_restore_message"),
                    isProblem: true
                ))
                return false
            }
            if capabilities.canRestoreTabs { return true }
        }

        _ = await integration.requestAccessibilityPermission()
        capabilities = await integration.checkCapabilities()
        guard capabilities.canRestoreTabs else {
            isAwaitingAccessibilityPermission = true
            // A banner, not an alert: macOS may be showing its own Accessibility
            // prompt right now, and nothing should cover it.
            present(UserFacingNotice(
                title: L10n.text("notice.accessibility_restore_title"),
                message: L10n.text("notice.accessibility_restore_message"),
                isProblem: false
            ))
            return false
        }
        isAwaitingAccessibilityPermission = false
        return true
    }

    private func beginOperation() -> Bool {
        guard !isOperating else {
            present(UserFacingNotice(
                title: L10n.text("notice.operation_title"),
                message: L10n.text("notice.operation_message")
            ))
            return false
        }
        isOperating = true
        return true
    }

    private func endOperation() {
        isOperating = false
    }

    private func refreshAfterOperation() async {
        do {
            workspaces = try await libraryService.list()
            FinderButtonBridge.publish(workspaces)
        } catch {
            showError(error)
        }
    }

    private func warningSuffix(
        _ warnings: [WorkspaceWarning],
        errors: [WorkspaceOperationError]
    ) -> String {
        let issueCount = warnings.count + errors.count
        guard issueCount > 0 else { return "" }
        let messages = warnings.map(\.message) + errors.map(\.message)
        var uniqueMessages: [String] = []
        for message in messages where !uniqueMessages.contains(message) {
            uniqueMessages.append(message)
        }
        let details = uniqueMessages.prefix(3).map { "• \($0)" }.joined(separator: "\n")
        // A window on another display is information, not something to act on.
        guard Self.needsAttention(warnings, errors: errors) else { return "\n\(details)" }
        return L10n.text("common.attention_count", issueCount)
            + (details.isEmpty ? "" : "\n\(details)")
    }

    /// Whether a result asks for the user's attention. Everything was saved or opened
    /// when the only warnings are about placement: a window moved to another
    /// display, a frame or view mode not taken over exactly.
    static func needsAttention(_ warnings: [WorkspaceWarning], errors: [WorkspaceOperationError]) -> Bool {
        let informational: Set<WorkspaceWarningCode> = [.displayUnavailable, .viewModeUnavailable]
        return !errors.isEmpty || warnings.contains { !informational.contains($0.code) }
    }

    /// Shows an outcome where the user will see it. While the main window or the save
    /// prompt is open (and menu-bar-only mode is off), that window shows it as before;
    /// otherwise a banner or, for problems, an alert appears without any window.
    /// Shows a notice in the library window only while the user works in Fensterbank.
    /// After a click on the Finder button or in the menu bar the app is in the
    /// background, and a notice there must not pull the window to the front.
    private func present(_ notice: UserFacingNotice) {
        if !AppDelegate.isMenuBarOnly, NSApp.isActive,
           pendingMenuSave != nil || AppDelegate.isMainWindowVisible {
            self.notice = notice
        } else {
            NoticePresenter.present(notice)
        }
    }

    private func showError(_ error: Error) {
        present(UserFacingNotice(
            title: L10n.text("notice.error_title"),
            message: (error as? LocalizedError)?.errorDescription
                ?? L10n.text("notice.unknown_error"),
            isProblem: true
        ))
    }
}
