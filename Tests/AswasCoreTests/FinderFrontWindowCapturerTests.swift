import Foundation
import Testing
@testable import AswasCore

struct FinderFrontWindowCapturerTests {
    @Test
    func readsEveryTabInStripOrderAndReselectsTheOriginalTab() async throws {
        let finder = FakeTabbedFinder(tabs: [
            (10, "Docs", "/A/Docs"),
            (11, "Exports", "/A/Exports"),
            (12, "Notes", "/A/Notes")
        ], selected: 1)

        let capture = try await capturer(finder).capture()

        #expect(capture.entries.map(\.id) == [10, 11, 12])
        #expect(capture.entries.map(\.path) == ["/A/Docs", "/A/Exports", "/A/Notes"])
        #expect(capture.selectedIndex == 1)
        #expect(await finder.selected == 1)
    }

    @Test
    func tellsApartTabsWithTheSameTitle() async throws {
        let finder = FakeTabbedFinder(tabs: [
            (10, "Exhibits", "/A/Ours/Exhibits"),
            (11, "Exhibits", "/A/Theirs/Exhibits"),
            (12, "Notes", "/A/Notes")
        ], selected: 0)

        let capture = try await capturer(finder).capture()

        #expect(capture.entries.map(\.path) == ["/A/Ours/Exhibits", "/A/Theirs/Exhibits", "/A/Notes"])
    }

    @Test
    func refusesAndReselectsWhenATabDoesNotComeToTheFront() async throws {
        let finder = FakeTabbedFinder(tabs: [
            (10, "Docs", "/A/Docs"),
            (11, "Exports", "/A/Exports"),
            (12, "Notes", "/A/Notes")
        ], selected: 0)
        await finder.ignoreSelection(of: 2)

        await #expect(throws: FinderIntegrationError.tabOrderUnavailable) {
            _ = try await capturer(finder).capture()
        }
        #expect(await finder.selected == 0)
    }

    @Test
    func readsAWindowWithoutTabsWithoutClicking() async throws {
        let finder = FakeTabbedFinder(tabs: [(10, "Docs", "/A/Docs")], selected: 0)

        let capture = try await capturer(finder).capture()

        #expect(capture.entries.map(\.id) == [10])
        #expect(await finder.presses == 0)
    }

    @Test
    func reportsAFrontWindowWithoutFolder() async {
        let finder = FakeTabbedFinder(tabs: [], selected: 0)

        await #expect(throws: FinderIntegrationError.frontWindowUnavailable) {
            _ = try await capturer(finder).capture()
        }
    }

    private func capturer(_ finder: FakeTabbedFinder) -> FinderFrontWindowCapturer {
        FinderFrontWindowCapturer(scripting: finder, ui: finder, pause: { _ in })
    }
}

/// One Finder window with tabs. Finder reports the selected tab as its front window.
private actor FakeTabbedFinder: FinderFrontWindowScripting, FinderFrontTabUIDriving {
    private let tabs: [FinderCapturedWindowPayload]
    private(set) var selected: Int
    private(set) var presses = 0
    private var ignoredIndex: Int?

    init(tabs: [(Int, String, String)], selected: Int) {
        self.tabs = tabs.map { id, name, path in
            FinderCapturedWindowPayload(
                id: id,
                index: 1,
                name: name,
                path: path,
                bounds: [10, 20, 810, 620],
                viewMode: "list"
            )
        }
        self.selected = selected
    }

    func ignoreSelection(of index: Int) {
        ignoredIndex = index
    }

    func frontWindowEntry() -> FinderCapturedWindowPayload? {
        tabs.indices.contains(selected) ? tabs[selected] : nil
    }

    func tabStrip(showing entry: FinderCapturedWindowPayload) -> FinderFrontTabStrip? {
        guard tabs.indices.contains(selected), tabs[selected].id == entry.id else { return nil }
        return FinderFrontTabStrip(titles: tabs.map(\.name), selectedIndex: selected)
    }

    func selectTab(
        at index: Int,
        inWindowShowing entry: FinderCapturedWindowPayload,
        titles: [String]
    ) -> Bool {
        guard tabs[selected].id == entry.id, titles == tabs.map(\.name),
              tabs.indices.contains(index) else {
            return false
        }
        presses += 1
        if index != ignoredIndex {
            selected = index
        }
        return true
    }
}
