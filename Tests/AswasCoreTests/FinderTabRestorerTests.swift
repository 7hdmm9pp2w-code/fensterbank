import Foundation
import Testing
@testable import AswasCore

struct FinderTabRestorerTests {
    @Test
    func restoresEachFolderIntoATabItCreated() async {
        let finder = FakeFinder()
        let outcome = await restorer(finder).restoreAdditionalTabs(
            paths: ["/b", "/c", "/d"],
            selectedTabIndex: 1,
            createdWindowID: 100
        )

        #expect(outcome.restoredAdditionalTabs == 3)
        #expect(outcome.failedPaths.isEmpty)
        #expect(outcome.stop == nil)
        #expect(outcome.selectedTabRestored)
        #expect(await finder.targets == [200: "/b", 201: "/c", 202: "/d"])
        #expect(await finder.selectedIndex == 1)
    }

    @Test
    func neverChangesAnExistingTabWhenFinderOpensNoTab() async {
        let finder = FakeFinder()
        await finder.set(createsTabs: false)
        let outcome = await restorer(finder).restoreAdditionalTabs(
            paths: ["/b", "/c", "/d"],
            selectedTabIndex: 0,
            createdWindowID: 100
        )

        #expect(outcome.stop == .newTabNotConfirmed)
        #expect(outcome.failedPaths == ["/b", "/c", "/d"])
        #expect(await finder.targets.isEmpty)
        #expect(await finder.tabRequests == 1)
    }

    @Test
    func ignoresAnotherFinderWindowThatComesToTheFront() async {
        // An older Finder window with identical bounds must never be mistaken for the
        // new tab; the original code would have pointed it at the next folder.
        let finder = FakeFinder(otherWindows: [50: FakeFinder.groupBounds])
        await finder.set(createsTabs: false, requestRaises: 50)
        let outcome = await restorer(finder).restoreAdditionalTabs(
            paths: ["/b"],
            selectedTabIndex: 0,
            createdWindowID: 100
        )

        #expect(outcome.stop == .newTabNotConfirmed)
        #expect(await finder.targets.isEmpty)
    }

    @Test
    func sendsNothingWhileFinderStaysInBackground() async {
        let finder = FakeFinder()
        await finder.set(activates: false)
        let outcome = await restorer(finder).restoreAdditionalTabs(
            paths: ["/b", "/c"],
            selectedTabIndex: 0,
            createdWindowID: 100
        )

        #expect(outcome.stop == .finderNotFrontmost)
        #expect(outcome.failedPaths == ["/b", "/c"])
        #expect(await finder.tabRequests == 0)
        #expect(await finder.targets.isEmpty)
    }

    @Test
    func closesOnlyItsOwnTabWhenAFolderIsMissing() async {
        let finder = FakeFinder(otherWindows: [50: [0, 0, 400, 300]])
        await finder.set(missingPaths: ["/c"])
        let outcome = await restorer(finder).restoreAdditionalTabs(
            paths: ["/b", "/c", "/d"],
            selectedTabIndex: 1,
            createdWindowID: 100
        )

        #expect(outcome.restoredAdditionalTabs == 2)
        #expect(outcome.failedPaths == ["/c"])
        #expect(outcome.stop == nil)
        #expect(await finder.closed == [201])
        #expect(await finder.targets == [200: "/b", 202: "/d"])
        // Saved tab 1 ("/b") is the second visible tab after "/c" was dropped.
        #expect(await finder.selectedIndex == 1)
        #expect(outcome.selectedTabRestored)
    }

    @Test
    func reportsSelectionAsLostWhenTheSelectedFolderIsMissing() async {
        let finder = FakeFinder()
        await finder.set(missingPaths: ["/b"])
        let outcome = await restorer(finder).restoreAdditionalTabs(
            paths: ["/b", "/c"],
            selectedTabIndex: 1,
            createdWindowID: 100
        )

        #expect(outcome.restoredAdditionalTabs == 1)
        #expect(!outcome.selectedTabRestored)
        #expect(await finder.selectedIndex == nil)
    }

    @Test
    func leavesAnUnexpectedNewWindowAlone() async {
        let finder = FakeFinder()
        await finder.set(newTabBounds: [300, 300, 900, 900])
        let outcome = await restorer(finder).restoreAdditionalTabs(
            paths: ["/b", "/c"],
            selectedTabIndex: 0,
            createdWindowID: 100
        )

        #expect(outcome.stop == .unexpectedWindow)
        #expect(outcome.failedPaths == ["/b", "/c"])
        #expect(await finder.targets.isEmpty)
        #expect(await finder.closed.isEmpty)
    }

    private func restorer(_ finder: FakeFinder) -> FinderTabRestorer {
        FinderTabRestorer(scripting: finder, ui: finder, pause: { _ in })
    }
}

/// A Finder stand-in: every tab is a window entry with its own ID, as in Finder's
/// scripting dictionary, and new tabs share the bounds of their group.
private actor FakeFinder: FinderTabScripting, FinderTabUIDriving {
    static let groupBounds: [Double] = [10, 20, 810, 620]

    private var windows: [Int: [Double]]
    private var frontID: Int?
    private var groupOrder: [Int]
    private var finderFrontmost = false
    private var nextID = 200

    private var activates = true
    private var createsTabs = true
    private var newTabBounds: [Double]?
    private var requestRaises: Int?
    private var missingPaths: Set<String> = []

    private(set) var tabRequests = 0
    private(set) var targets: [Int: String] = [:]
    private(set) var closed: [Int] = []
    private(set) var selectedIndex: Int?

    init(createdWindowID: Int = 100, otherWindows: [Int: [Double]] = [:]) {
        var windows = otherWindows
        windows[createdWindowID] = Self.groupBounds
        self.windows = windows
        self.frontID = createdWindowID
        self.groupOrder = [createdWindowID]
    }

    func set(
        activates: Bool = true,
        createsTabs: Bool = true,
        newTabBounds: [Double]? = nil,
        requestRaises: Int? = nil,
        missingPaths: Set<String> = []
    ) {
        self.activates = activates
        self.createsTabs = createsTabs
        self.newTabBounds = newTabBounds
        self.requestRaises = requestRaises
        self.missingPaths = missingPaths
    }

    // MARK: FinderTabScripting

    func frontWindow() -> FinderFrontWindowIdentity? {
        guard let frontID, let bounds = windows[frontID] else { return nil }
        return FinderFrontWindowIdentity(windowID: frontID, bounds: bounds)
    }

    func windowIDs() -> Set<Int> {
        Set(windows.keys)
    }

    func bounds(windowID: Int) -> [Double]? {
        windows[windowID]
    }

    func bringToFront(windowID: Int) -> Bool {
        guard windows[windowID] != nil else { return false }
        frontID = windowID
        return true
    }

    func setTarget(windowID: Int, path: String) -> Bool {
        guard windows[windowID] != nil, !missingPaths.contains(path) else { return false }
        targets[windowID] = path
        return true
    }

    func closeWindow(windowID: Int) -> Bool {
        guard windows.removeValue(forKey: windowID) != nil else { return false }
        closed.append(windowID)
        groupOrder.removeAll { $0 == windowID }
        frontID = groupOrder.last
        return true
    }

    // MARK: FinderTabUIDriving

    func isFinderFrontmost() -> Bool {
        finderFrontmost
    }

    func focusedTabStrip() -> FinderTabStripState? {
        guard finderFrontmost, let frontID else { return nil }
        guard let position = groupOrder.firstIndex(of: frontID) else {
            // Another Finder window has focus.
            return FinderTabStripState(count: 1, selectedIndex: 0, frame: nil)
        }
        return FinderTabStripState(count: groupOrder.count, selectedIndex: position, frame: nil)
    }

    func activateFinder() {
        if activates { finderFrontmost = true }
    }

    func requestNewFinderTab() -> Bool {
        tabRequests += 1
        if let requestRaises {
            frontID = requestRaises
        }
        guard finderFrontmost, createsTabs else { return true }
        let id = nextID
        nextID += 1
        windows[id] = newTabBounds ?? Self.groupBounds
        if newTabBounds == nil { groupOrder.append(id) }
        frontID = id
        return true
    }

    func selectTab(at index: Int) -> Bool {
        guard groupOrder.indices.contains(index) else { return false }
        selectedIndex = index
        frontID = groupOrder[index]
        return true
    }
}
