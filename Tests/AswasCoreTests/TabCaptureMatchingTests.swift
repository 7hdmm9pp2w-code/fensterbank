import Foundation
import Testing
@testable import AswasCore

struct TabCaptureMatchingTests {
    // Two windows with the same tab titles, as when two project folders with identical
    // subfolders are open. Window B's inactive tab kept stale bounds after a move.
    private let sameTitleEntries = [
        entry(id: 1, index: 2, name: "Docs", path: "/A/Docs", bounds: [0, 0, 800, 600]),
        entry(id: 2, index: 5, name: "Notes", path: "/A/Notes", bounds: [0, 0, 800, 600]),
        entry(id: 3, index: 1, name: "Docs", path: "/B/Docs", bounds: [900, 100, 1700, 700]),
        entry(id: 4, index: 6, name: "Notes", path: "/B/Notes", bounds: [100, 100, 900, 700])
    ]
    private let windowB = FinderAccessibilityWindowDescriptor(
        frame: CodableRect(x: 900, y: 100, width: 800, height: 600),
        tabTitles: ["Docs", "Notes"],
        selectedTabIndex: 0
    )
    private let windowA = FinderAccessibilityWindowDescriptor(
        frame: CodableRect(x: 0, y: 0, width: 800, height: 600),
        tabTitles: ["Docs", "Notes"],
        selectedTabIndex: 0
    )

    @Test
    func resolvesWindowsWithSameTabTitlesInASecondPass() {
        // Window B comes first and is ambiguous until window A has claimed its entries.
        let capture = FinderCapturedTabMatcher.matchAll(
            windows: sameTitleEntries,
            descriptors: [windowB, windowA]
        )

        #expect(capture.unmatchedTabGroups == 0)
        #expect(capture.snapshots.map(\.windowIDs) == [[3, 4], [1, 2]])
        #expect(capture.snapshots[0].tabs.map(\.path) == ["/B/Docs", "/B/Notes"])
    }

    @Test
    func leavesWindowsUnmatchedWhenSameTitlesStayAmbiguous() {
        var entries = sameTitleEntries
        entries[1].bounds = [50, 50, 850, 650] // window A's inactive tab is stale too

        let capture = FinderCapturedTabMatcher.matchAll(
            windows: entries,
            descriptors: [windowB, windowA]
        )

        #expect(capture.snapshots.isEmpty)
        #expect(capture.unmatchedTabGroups == 2)
    }

    @Test
    func doesNotTreatLoneEntriesAsOneTabWindowsWhileATabStripIsUnexplained() throws {
        // Seen on macOS 27: a window's inactive tabs kept different stale bounds, so the
        // bounds fallback split one four-tab window into lone "reliable" entries and the
        // workspace was saved as separate windows or with tabs missing.
        let payload = FinderCapturePayload(
            schemaVersion: 1,
            windows: [
                entry(id: 3, index: 1, name: "Docs", path: "/B/Docs", bounds: [900, 100, 1700, 700]),
                entry(id: 4, index: 2, name: "Notes", path: "/B/Notes", bounds: [100, 100, 900, 700]),
                entry(id: 5, index: 3, name: "Exports", path: "/B/Exports", bounds: [200, 150, 1000, 750])
            ],
            warnings: []
        )

        let reliable = try FinderCapturePayloadMapper.map(payload)
        let unexplained = try FinderCapturePayloadMapper.map(payload, unmatchedTabGroups: 1)

        #expect(!reliable.warnings.contains { $0.code == .tabsUnavailable })
        #expect(unexplained.warnings.contains { $0.code == .tabsUnavailable })
    }
}

private func entry(
    id: Int,
    index: Int,
    name: String,
    path: String,
    bounds: [Double]
) -> FinderCapturedWindowPayload {
    FinderCapturedWindowPayload(
        id: id,
        index: index,
        name: name,
        path: path,
        bounds: bounds,
        viewMode: "list"
    )
}
