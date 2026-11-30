import Foundation
import Testing
@testable import AswasCore

struct FrontWindowCaptureTests {
    /// Window B (entries 50, 51) is in front with two tabs; window A (entries 60, 61)
    /// sits behind it with two tabs whose order Accessibility could not confirm.
    private func twoWindowCapture(frontEntryIndex: Int = 1) throws -> FinderCaptureResult {
        let payload = FinderCapturePayload(
            schemaVersion: 1,
            windows: [
                window(id: 50, index: frontEntryIndex, name: "Docs", bounds: [10, 20, 810, 620]),
                window(id: 51, index: 4, name: "Notes", bounds: [10, 20, 810, 620]),
                window(id: 60, index: 2, name: "Other", bounds: [300, 300, 900, 800]),
                window(id: 61, index: 3, name: "Another", bounds: [300, 300, 900, 800])
            ],
            warnings: []
        )
        let snapshots = [
            FinderCapturedTabSnapshot(
                windowIDs: [50, 51],
                tabs: [
                    FinderTabState(path: "/Users/test/Docs", displayName: "Docs"),
                    FinderTabState(path: "/Users/test/Notes", displayName: "Notes")
                ],
                selectedTabIndex: 0
            )
        ]
        return try FinderCapturePayloadMapper.map(payload, tabSnapshots: snapshots)
    }

    @Test
    func keepsOnlyTheFrontWindowAndItsTabs() throws {
        let full = try twoWindowCapture()
        #expect(full.state.windows.count == 2)
        #expect(full.warnings.contains { $0.code == .tabsUnavailable })

        let front = try full.limitedToFrontWindow()

        #expect(front.state.windows.count == 1)
        #expect(front.state.windows[0].tabs.map(\.path) == ["/Users/test/Docs", "/Users/test/Notes"])
        #expect(front.managedWindows.map(\.windowID) == [50, 51])
        // The unreadable tab order of the window behind does not block this save.
        #expect(!front.warnings.contains { $0.code == .tabsUnavailable })
    }

    @Test
    func refusesAFrontWindowAccessibilityDidNotConfirm() throws {
        // Without an Accessibility match a lone entry may be one tab of a larger window
        // whose other tabs kept stale bounds; saving it would silently drop them.
        let payload = FinderCapturePayload(
            schemaVersion: 1,
            windows: [
                window(id: 50, index: 1, name: "Docs", bounds: [10, 20, 810, 620]),
                window(id: 51, index: 2, name: "Notes", bounds: [100, 100, 900, 700])
            ],
            warnings: []
        )
        let capture = try FinderCapturePayloadMapper.map(payload)

        #expect(try capture.limitedToFrontWindow().warnings.contains { $0.code == .tabsUnavailable })
    }

    @Test
    func refusesAFrontWindowWhoseOtherTabsAccessibilityMissed() async throws {
        // Accessibility saw only the visible tab (entry 50); entries 51 and 52 share its
        // bounds but belong to no tab group.
        let payload = FinderCapturePayload(
            schemaVersion: 1,
            windows: [
                window(id: 50, index: 1, name: "Docs", bounds: [10, 20, 810, 620]),
                window(id: 51, index: 2, name: "Exports", bounds: [10, 20, 810, 620]),
                window(id: 52, index: 3, name: "Notes", bounds: [10, 20, 810, 620])
            ],
            warnings: []
        )
        let snapshots = [
            FinderCapturedTabSnapshot(
                windowIDs: [50],
                tabs: [FinderTabState(path: "/Users/test/Docs", displayName: "Docs")],
                selectedTabIndex: 0
            )
        ]
        let capture = try FinderCapturePayloadMapper.map(payload, tabSnapshots: snapshots)

        let directory = try makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let repository = JSONWorkspaceRepository(rootDirectory: directory)
        let service = WorkspaceCaptureService(
            integration: FrontCaptureStub(result: capture),
            repository: repository
        )
        await #expect(throws: FinderIntegrationError.tabOrderUnavailable) {
            _ = try await service.createWorkspace(named: "Front", scope: .frontWindow)
        }
        #expect(try await repository.list().isEmpty)
    }

    @Test
    func refusesWhenTheFrontWindowCouldNotBeRead() throws {
        // No readable entry is Finder's window 1, e.g. an Info window is in front.
        let capture = try twoWindowCapture(frontEntryIndex: 5)

        #expect(throws: FinderIntegrationError.frontWindowUnavailable) {
            try capture.limitedToFrontWindow()
        }
    }

    @Test
    func savesAndUpdatesWithTheFrontWindowScope() async throws {
        let directory = try makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let repository = JSONWorkspaceRepository(rootDirectory: directory)
        let service = WorkspaceCaptureService(
            integration: FrontCaptureStub(result: try twoWindowCapture()),
            repository: repository
        )

        let created = try await service.createWorkspace(named: "Front", scope: .frontWindow)
        #expect(created.workspace.captureScope == .frontWindow)
        #expect(created.workspace.finder.windows.count == 1)
        #expect(created.managedWindows.map(\.windowID) == [50, 51])

        let updated = try await service.updateWorkspace(id: created.workspace.id)
        #expect(updated.workspace.finder.windows.count == 1)
        #expect(try await repository.load(id: created.workspace.id).captureScope == .frontWindow)
    }

    @Test
    func readsWorkspacesSavedBeforeTheScopeExisted() async throws {
        let directory = try makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let repository = JSONWorkspaceRepository(rootDirectory: directory)
        let workspace = makeWorkspace()
        try await repository.save(workspace)

        let workspaceFile = directory
            .appendingPathComponent("workspaces", isDirectory: true)
            .appendingPathComponent(workspace.id.uuidString.lowercased() + ".json")
        let json = try String(contentsOf: workspaceFile, encoding: .utf8)
        #expect(!json.contains("captureScope"))
        #expect(try await repository.load(id: workspace.id).captureScope == nil)
    }

    private func window(id: Int, index: Int, name: String, bounds: [Double]) -> FinderCapturedWindowPayload {
        FinderCapturedWindowPayload(
            id: id,
            index: index,
            name: name,
            path: "/Users/test/\(name)",
            bounds: bounds,
            viewMode: "list"
        )
    }
}

private actor FrontCaptureStub: FinderWorkspaceIntegration {
    let result: FinderCaptureResult

    init(result: FinderCaptureResult) {
        self.result = result
    }

    func checkCapabilities() async -> FinderCapabilities {
        FinderCapabilities(
            automationPermission: .granted,
            accessibilityPermission: .granted,
            canCaptureWindows: true,
            canRestoreWindows: true,
            canCaptureTabs: true,
            canRestoreTabs: true
        )
    }

    func requestAutomationPermission() async -> AutomationPermissionStatus { .granted }

    func captureCurrentState() async throws -> FinderCaptureResult { result }

    func restore(_ state: FinderWorkspaceState, mode: RestoreMode) async throws -> FinderRestoreResult {
        FinderRestoreResult()
    }

    func closeManagedWindows(_ windows: [FinderWindowReference]) async throws -> FinderCloseResult {
        FinderCloseResult(closedWindowCount: windows.count)
    }
}
