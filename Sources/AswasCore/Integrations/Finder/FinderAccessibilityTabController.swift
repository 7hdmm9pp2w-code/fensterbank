import AppKit
import ApplicationServices
import Foundation

struct FinderCapturedTabSnapshot: Equatable, Sendable {
    var windowIDs: [Int]
    var tabs: [FinderTabState]
    var selectedTabIndex: Int
}

struct FinderAccessibilityTabCapture: Equatable, Sendable {
    var snapshots: [FinderCapturedTabSnapshot]
    /// Accessibility windows with several tabs that could not be matched unambiguously.
    var unmatchedTabGroups: Int
}

struct FinderAccessibilityWindowDescriptor: Equatable, Sendable {
    var frame: CodableRect?
    var tabTitles: [String]
    var selectedTabIndex: Int
}

/// Matches Finder's physical Accessibility windows to the window-like entries
/// returned for individual tabs by AppleScript.
enum FinderCapturedTabMatcher {
    private static let maximumAnchorDistance = 240.0

    static func match(
        windows: [FinderCapturedWindowPayload],
        descriptors: [FinderAccessibilityWindowDescriptor]
    ) -> [FinderCapturedTabSnapshot] {
        matchAll(windows: windows, descriptors: descriptors).snapshots
    }

    /// Matches in repeated passes. Windows often share tab titles (for example several
    /// project folders with identical subfolders), and a window whose inactive tabs kept
    /// stale bounds can only be resolved once the other windows have claimed their
    /// entries. A pass that resolves nothing ends the search; ambiguous windows stay
    /// unmatched and are reported, never guessed.
    static func matchAll(
        windows: [FinderCapturedWindowPayload],
        descriptors: [FinderAccessibilityWindowDescriptor]
    ) -> FinderAccessibilityTabCapture {
        var remaining = Dictionary(uniqueKeysWithValues: windows.map { ($0.id, $0) })
        var snapshotsByDescriptor: [Int: FinderCapturedTabSnapshot] = [:]
        var pending = Array(descriptors.indices)

        var madeProgress = true
        while madeProgress, !pending.isEmpty {
            madeProgress = false
            var stillPending: [Int] = []
            for index in pending {
                if let (snapshot, claimedIDs) = matchOne(descriptors[index], remaining: remaining) {
                    snapshotsByDescriptor[index] = snapshot
                    claimedIDs.forEach { remaining.removeValue(forKey: $0) }
                    madeProgress = true
                } else {
                    stillPending.append(index)
                }
            }
            pending = stillPending
        }

        return FinderAccessibilityTabCapture(
            // Keep Accessibility's front-to-back window order.
            snapshots: snapshotsByDescriptor.keys.sorted().compactMap { snapshotsByDescriptor[$0] },
            unmatchedTabGroups: pending.filter { descriptors[$0].tabTitles.count > 1 }.count
        )
    }

    private static func matchOne(
        _ descriptor: FinderAccessibilityWindowDescriptor,
        remaining: [Int: FinderCapturedWindowPayload]
    ) -> (FinderCapturedTabSnapshot, [Int])? {
        guard !descriptor.tabTitles.isEmpty,
              descriptor.tabTitles.indices.contains(descriptor.selectedTabIndex) else {
            return nil
        }

        let selectedTitle = descriptor.tabTitles[descriptor.selectedTabIndex]
        guard let anchor = bestAnchor(
            titled: selectedTitle,
            expectedFrame: descriptor.frame,
            candidates: Array(remaining.values)
        ) else {
            return nil
        }

        // Work on a copy so an ambiguous tab does not consume entries needed by
        // another physical Finder window.
        var candidateRemaining = remaining
        candidateRemaining.removeValue(forKey: anchor.id)
        var orderedWindows: [FinderCapturedWindowPayload?] = Array(
            repeating: nil,
            count: descriptor.tabTitles.count
        )
        orderedWindows[descriptor.selectedTabIndex] = anchor

        for index in descriptor.tabTitles.indices where index != descriptor.selectedTabIndex {
            guard let match = matchInactiveTab(
                titled: descriptor.tabTitles[index],
                anchor: anchor,
                candidates: Array(candidateRemaining.values)
            ) else {
                return nil
            }
            orderedWindows[index] = match
            candidateRemaining.removeValue(forKey: match.id)
        }

        let resolved = orderedWindows.compactMap { $0 }
        guard resolved.count == descriptor.tabTitles.count else { return nil }
        return (
            FinderCapturedTabSnapshot(
                windowIDs: resolved.map(\.id),
                tabs: resolved.map(tabState),
                selectedTabIndex: descriptor.selectedTabIndex
            ),
            resolved.map(\.id)
        )
    }

    private static func bestAnchor(
        titled title: String,
        expectedFrame: CodableRect?,
        candidates: [FinderCapturedWindowPayload]
    ) -> FinderCapturedWindowPayload? {
        let titledCandidates = candidates.filter { $0.name == title }
        guard !titledCandidates.isEmpty else { return nil }
        guard let expectedFrame else {
            return titledCandidates.count == 1 ? titledCandidates[0] : nil
        }

        let ranked = titledCandidates
            .map { ($0, frameDistance($0, expectedFrame)) }
            .sorted { $0.1 < $1.1 }
        guard let best = ranked.first, best.1 <= maximumAnchorDistance else { return nil }
        if ranked.count > 1, ranked[1].1 == best.1 { return nil }
        return best.0
    }

    private static func matchInactiveTab(
        titled title: String,
        anchor: FinderCapturedWindowPayload,
        candidates: [FinderCapturedWindowPayload]
    ) -> FinderCapturedWindowPayload? {
        let titledCandidates = candidates.filter { $0.name == title }
        if titledCandidates.count == 1 { return titledCandidates[0] }

        // Bounds are only a duplicate-title tie breaker. Finder may leave inactive
        // tabs at a stale frame after their physical window moves.
        let matchingAnchorBounds = titledCandidates.filter {
            FinderCapturedWindowGrouper.haveMatchingBounds($0, anchor)
        }
        return matchingAnchorBounds.count == 1 ? matchingAnchorBounds[0] : nil
    }

    private static func frameDistance(
        _ window: FinderCapturedWindowPayload,
        _ frame: CodableRect
    ) -> Double {
        guard window.bounds.count == 4 else { return .greatestFiniteMagnitude }
        return abs(window.bounds[0] - frame.x)
            + abs(window.bounds[1] - frame.y)
            + abs((window.bounds[2] - window.bounds[0]) - frame.width)
            + abs((window.bounds[3] - window.bounds[1]) - frame.height)
    }

    private static func tabState(from window: FinderCapturedWindowPayload) -> FinderTabState {
        FinderTabState(
            path: PathNormalizer.normalize(window.path),
            displayName: window.name.isEmpty ? nil : window.name
        )
    }
}

/// Adds Finder tab fidelity through the public macOS Accessibility API.
///
/// Finder exposes each tab as an AppleScript window. The controller reads the tab strip
/// without changing it, then uses its titles, order, and selected value to regroup those
/// AppleScript entries into physical Finder windows.
/// During restore it only ever addresses Finder itself: new tabs come from Finder's own
/// "New Tab" menu item, and no keystroke is posted to the system-wide event stream.
/// All callers are serialized by `FinderAppleScriptIntegration`.
final class FinderAccessibilityTabController: FinderTabUIDriving, @unchecked Sendable {
    private let finderBundleIdentifier = "com.apple.finder"
    // Searching Finder's menus costs hundreds of Accessibility round trips, so the
    // "New Tab" item is found once and re-validated before each use.
    private let menuItemLock = NSLock()
    private var cachedNewTabItem: (pid: pid_t, element: AXUIElement)?

    func captureTabs(
        for windows: [FinderCapturedWindowPayload]
    ) -> FinderAccessibilityTabCapture {
        guard AXIsProcessTrusted(), let context = finderContext() else {
            return FinderAccessibilityTabCapture(snapshots: [], unmatchedTabGroups: 0)
        }
        let descriptors = context.windows.compactMap(windowDescriptor)
        let capture = FinderCapturedTabMatcher.matchAll(windows: windows, descriptors: descriptors)
        let covered = capture.snapshots.reduce(0) { $0 + $1.windowIDs.count }
        if covered < windows.count {
            logStructure(of: context, scriptEntries: windows, coveredEntries: covered)
        }
        return capture
    }

    /// Logs the shape of Finder's Accessibility tree when it does not explain every
    /// scripted Finder entry, so capture problems on new macOS releases can be diagnosed.
    /// Only roles, attribute names, counts and yes/no matches are logged, never folder
    /// names or paths.
    private func logStructure(
        of context: FinderContext,
        scriptEntries: [FinderCapturedWindowPayload],
        coveredEntries: Int
    ) {
        let names = Set(scriptEntries.map(\.name))
        let boundsGroups = FinderCapturedWindowGrouper.group(scriptEntries).map(\.count)
        AswasLog.capture.notice(
            "AX diag: \(context.windows.count) AX windows, \(scriptEntries.count) script entries, \(coveredEntries) covered, entry groups by bounds \(boundsGroups.description, privacy: .public)"
        )
        for (index, window) in context.windows.enumerated() {
            let title: String? = attribute(window, kAXTitleAttribute as String)
            let titleMatches = title.map { names.contains($0) } ?? false
            let all = descendants(of: window)
            var tabInfo = "no AXTabGroup"
            if let tabGroup = firstDescendant(of: window, matchingRole: kAXTabGroupRole as String) {
                let explicitTabs: [AXUIElement]? = attribute(tabGroup, kAXTabsAttribute as String)
                let groupChildren: [AXUIElement] = attribute(tabGroup, kAXChildrenAttribute as String) ?? []
                let elements = tabs(in: tabGroup)
                let titles: [String] = elements.compactMap { attribute($0, kAXTitleAttribute as String) }
                tabInfo = "AXTabs \(explicitTabs.map { String($0.count) } ?? "nil"), elements \(elements.count), "
                    + "titled \(titles.filter { !$0.isEmpty }.count), matchScript \(titles.filter(names.contains).count), "
                    + "groupChildren \(histogram(groupChildren))"
                if let first = elements.first ?? groupChildren.first {
                    tabInfo += ", firstTab role \(elementRole(first) ?? "-") subrole \(subrole(first) ?? "-") attrs \(attributeNames(first))"
                }
            }
            let tabLike = all.filter { subrole($0) == "AXTabButton" || elementRole($0) == "AXTabButton" }
            AswasLog.capture.notice(
                "AX diag window \(index): titleMatchesScript \(titleMatches), tabButtonsAnywhere \(tabLike.count), \(tabInfo, privacy: .public)"
            )
            AswasLog.capture.notice(
                "AX diag window \(index) roles: \(self.histogram(all), privacy: .public) | subroles: \(self.subroleHistogram(all), privacy: .public)"
            )
        }
    }

    private func histogram(_ elements: [AXUIElement]) -> String {
        counted(elements.map { elementRole($0) ?? "?" })
    }

    private func subroleHistogram(_ elements: [AXUIElement]) -> String {
        counted(elements.compactMap(subrole))
    }

    private func counted(_ values: [String]) -> String {
        Dictionary(values.map { ($0, 1) }, uniquingKeysWith: +)
            .sorted { $0.key < $1.key }
            .map { "\($0.key)x\($0.value)" }
            .joined(separator: " ")
    }

    private func subrole(_ element: AXUIElement) -> String? {
        attribute(element, kAXSubroleAttribute as String)
    }

    private func attributeNames(_ element: AXUIElement) -> String {
        var names: CFArray?
        guard AXUIElementCopyAttributeNames(element, &names) == .success,
              let list = names as? [String] else {
            return "-"
        }
        return list.joined(separator: ",")
    }

    // MARK: FinderTabUIDriving

    func isFinderFrontmost() async -> Bool {
        let identifier = finderBundleIdentifier
        return await MainActor.run {
            NSWorkspace.shared.frontmostApplication?.bundleIdentifier == identifier
        }
    }

    func focusedTabStrip() async -> FinderTabStripState? {
        guard AXIsProcessTrusted(), let context = finderContext(),
              let window: AXUIElement = attribute(context.element, kAXFocusedWindowAttribute as String) else {
            return nil
        }
        let frame = windowFrame(window)
        guard let tabGroup = firstDescendant(of: window, matchingRole: kAXTabGroupRole as String) else {
            return FinderTabStripState(count: 1, selectedIndex: 0, frame: frame)
        }
        let buttons = tabs(in: tabGroup)
        guard !buttons.isEmpty else { return nil }
        return FinderTabStripState(
            count: buttons.count,
            selectedIndex: buttons.firstIndex(where: isSelected),
            frame: frame
        )
    }

    func activateFinder() async {
        guard let application = NSRunningApplication.runningApplications(
            withBundleIdentifier: finderBundleIdentifier
        ).first else {
            return
        }
        application.activate(options: [])
    }

    func requestNewFinderTab() async -> Bool {
        guard AXIsProcessTrusted(), let context = finderContext() else { return false }
        // While Finder is the active application, Command-T delivered to Finder's own
        // process is the quickest request; it never reaches another application.
        if await isFinderFrontmost(),
           postCommandKey(virtualKey: 17, toProcess: context.application.processIdentifier) {
            AswasLog.restore.info("New tab requested with Command-T to Finder")
            return true
        }
        // Otherwise press Finder's own New Tab menu item.
        if let menuItem = newTabMenuItem(for: context),
           AXUIElementPerformAction(menuItem, kAXPressAction as CFString) == .success {
            AswasLog.restore.info("New tab requested through Finder's menu")
            return true
        }
        return false
    }

    func selectTab(at index: Int) async -> Bool {
        guard AXIsProcessTrusted(), let context = finderContext() else { return index == 0 }
        return selectTab(at: index, in: context.element)
    }

    private func finderContext() -> FinderContext? {
        guard let application = NSRunningApplication.runningApplications(
            withBundleIdentifier: finderBundleIdentifier
        ).first else {
            return nil
        }
        let element = AXUIElementCreateApplication(application.processIdentifier)
        guard let windows: [AXUIElement] = attribute(element, kAXWindowsAttribute as String) else {
            return nil
        }
        return FinderContext(application: application, element: element, windows: windows)
    }

    private func windowDescriptor(_ window: AXUIElement) -> FinderAccessibilityWindowDescriptor? {
        let frame = windowFrame(window)
        if let tabGroup = firstDescendant(
            of: window,
            matchingRole: kAXTabGroupRole as String
        ) {
            let tabElements = tabs(in: tabGroup)
            let titles: [String] = tabElements.compactMap {
                attribute($0, kAXTitleAttribute as String)
            }
            guard !tabElements.isEmpty, titles.count == tabElements.count else { return nil }
            return FinderAccessibilityWindowDescriptor(
                frame: frame,
                tabTitles: titles,
                selectedTabIndex: tabElements.firstIndex(where: isSelected) ?? 0
            )
        }

        guard let title: String = attribute(window, kAXTitleAttribute as String),
              !title.isEmpty else {
            return nil
        }
        return FinderAccessibilityWindowDescriptor(
            frame: frame,
            tabTitles: [title],
            selectedTabIndex: 0
        )
    }

    private func windowFrame(_ window: AXUIElement) -> CodableRect? {
        guard let position = pointAttribute(window, kAXPositionAttribute as String),
              let size = sizeAttribute(window, kAXSizeAttribute as String) else {
            return nil
        }
        return CodableRect(
            x: position.x,
            y: position.y,
            width: size.width,
            height: size.height
        )
    }

    private func selectTab(at index: Int, in applicationElement: AXUIElement) -> Bool {
        guard let focusedWindow: AXUIElement = attribute(
            applicationElement,
            kAXFocusedWindowAttribute as String
        ), let tabGroup = firstDescendant(
            of: focusedWindow,
            matchingRole: kAXTabGroupRole as String
        ) else {
            return index == 0
        }
        let buttons = tabs(in: tabGroup)
        guard buttons.indices.contains(index) else { return false }
        return select(tab: buttons[index])
    }

    private func select(tab: AXUIElement) -> Bool {
        if AXUIElementPerformAction(tab, kAXPressAction as CFString) == .success {
            return true
        }
        return AXUIElementSetAttributeValue(
            tab,
            kAXValueAttribute as CFString,
            kCFBooleanTrue
        ) == .success
    }

    /// Breadth-first search that stops at the first match. A Finder window holds an
    /// element per visible file, so collecting every descendant first cost thousands of
    /// Accessibility round trips, while the tab bar sits near the top of the tree.
    private func firstDescendant(
        of root: AXUIElement,
        matchingRole role: String,
        maximumDepth: Int = 4
    ) -> AXUIElement? {
        var level: [AXUIElement] = [root]
        var visited = 0
        for _ in 0..<maximumDepth {
            var next: [AXUIElement] = []
            for element in level {
                guard let children: [AXUIElement] = attribute(element, kAXChildrenAttribute as String) else {
                    continue
                }
                for child in children {
                    if elementRole(child) == role { return child }
                    visited += 1
                    if visited >= 2_000 { return nil }
                }
                next.append(contentsOf: children)
            }
            if next.isEmpty { break }
            level = next
        }
        return nil
    }

    private func descendants(of root: AXUIElement) -> [AXUIElement] {
        var result: [AXUIElement] = []
        var queue: [AXUIElement] = [root]
        var cursor = 0
        while cursor < queue.count, result.count < 2_000 {
            let element = queue[cursor]
            cursor += 1
            guard let children: [AXUIElement] = attribute(element, kAXChildrenAttribute as String) else {
                continue
            }
            result.append(contentsOf: children)
            queue.append(contentsOf: children)
        }
        return result
    }

    private func isTabButton(_ element: AXUIElement) -> Bool {
        let role = elementRole(element)
        let subrole: String? = attribute(element, kAXSubroleAttribute as String)
        return role == (kAXRadioButtonRole as String)
            || role == "AXTabButton"
            || subrole == "AXTabButton"
    }

    private func tabs(in tabGroup: AXUIElement) -> [AXUIElement] {
        let explicitTabs: [AXUIElement]? = attribute(
            tabGroup,
            kAXTabsAttribute as String
        )
        return explicitTabs ?? descendants(of: tabGroup).filter(isTabButton)
    }

    private func isSelected(_ element: AXUIElement) -> Bool {
        if let selected: NSNumber = attribute(element, kAXSelectedAttribute as String) {
            return selected.boolValue
        }
        guard let value: AnyObject = rawAttribute(element, kAXValueAttribute as String) else {
            return false
        }
        if let number = value as? NSNumber { return number.boolValue }
        if let string = value as? String {
            return ["1", "true", "on", "selected"].contains(string.lowercased())
        }
        return false
    }

    private func elementRole(_ element: AXUIElement) -> String? {
        attribute(element, kAXRoleAttribute as String)
    }

    private func attribute<T>(_ element: AXUIElement, _ name: String) -> T? {
        rawAttribute(element, name) as? T
    }

    private func rawAttribute(_ element: AXUIElement, _ name: String) -> AnyObject? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, name as CFString, &value) == .success else {
            return nil
        }
        return value
    }

    private func pointAttribute(_ element: AXUIElement, _ name: String) -> CGPoint? {
        guard let raw = rawAttribute(element, name), CFGetTypeID(raw) == AXValueGetTypeID() else {
            return nil
        }
        var point = CGPoint.zero
        guard AXValueGetValue(raw as! AXValue, .cgPoint, &point) else { return nil }
        return point
    }

    private func sizeAttribute(_ element: AXUIElement, _ name: String) -> CGSize? {
        guard let raw = rawAttribute(element, name), CFGetTypeID(raw) == AXValueGetTypeID() else {
            return nil
        }
        var size = CGSize.zero
        guard AXValueGetValue(raw as! AXValue, .cgSize, &size) else { return nil }
        return size
    }

    private func newTabMenuItem(for context: FinderContext) -> AXUIElement? {
        let pid = context.application.processIdentifier
        menuItemLock.lock()
        let cached = cachedNewTabItem
        menuItemLock.unlock()
        if let cached, cached.pid == pid, isNewTabItem(cached.element) {
            return cached.element
        }
        guard let item = searchNewTabMenuItem(in: context.element) else { return nil }
        menuItemLock.lock()
        cachedNewTabItem = (pid, item)
        menuItemLock.unlock()
        return item
    }

    /// Finds Finder's own "New Tab" item by its key equivalent (Command-T without other
    /// modifiers), which is the same in every system language.
    private func searchNewTabMenuItem(in application: AXUIElement) -> AXUIElement? {
        guard let menuBar: AXUIElement = attribute(application, kAXMenuBarAttribute as String) else {
            return nil
        }
        var matches: [AXUIElement] = []
        for menuBarItem in children(of: menuBar) {
            for menu in children(of: menuBarItem) {
                for item in children(of: menu) where isNewTabItem(item) {
                    matches.append(item)
                }
            }
        }
        return matches.count == 1 ? matches[0] : nil
    }

    private func isNewTabItem(_ item: AXUIElement) -> Bool {
        guard let character: String = attribute(item, kAXMenuItemCmdCharAttribute as String),
              character.uppercased() == "T",
              let modifiers: NSNumber = attribute(item, kAXMenuItemCmdModifiersAttribute as String),
              modifiers.intValue == 0 // kAXMenuItemModifierNone: Command only
        else {
            return false
        }
        let enabled: NSNumber? = attribute(item, kAXEnabledAttribute as String)
        return enabled?.boolValue ?? true
    }

    private func children(of element: AXUIElement) -> [AXUIElement] {
        attribute(element, kAXChildrenAttribute as String) ?? []
    }

    private func postCommandKey(virtualKey: CGKeyCode, toProcess pid: pid_t) -> Bool {
        guard let source = CGEventSource(stateID: .hidSystemState),
              let keyDown = CGEvent(keyboardEventSource: source, virtualKey: virtualKey, keyDown: true),
              let keyUp = CGEvent(keyboardEventSource: source, virtualKey: virtualKey, keyDown: false) else {
            return false
        }
        keyDown.flags = .maskCommand
        keyUp.flags = .maskCommand
        keyDown.postToPid(pid)
        keyUp.postToPid(pid)
        return true
    }
}

private struct FinderContext {
    var application: NSRunningApplication
    var element: AXUIElement
    var windows: [AXUIElement]
}

extension FinderAccessibilityTabController: FinderFrontTabUIDriving {
    func tabStrip(showing entry: FinderCapturedWindowPayload) async -> FinderFrontTabStrip? {
        guard AXIsProcessTrusted(), let context = finderContext(),
              let match = window(showing: entry, titles: nil, in: context.windows) else {
            return nil
        }
        return match.strip
    }

    func selectTab(
        at index: Int,
        inWindowShowing entry: FinderCapturedWindowPayload,
        titles: [String]
    ) async -> Bool {
        guard AXIsProcessTrusted(), let context = finderContext(),
              let match = window(showing: entry, titles: titles, in: context.windows),
              let tabGroup = firstDescendant(of: match.window, matchingRole: kAXTabGroupRole as String) else {
            return false
        }
        let buttons = tabs(in: tabGroup)
        guard buttons.indices.contains(index) else { return false }
        return select(tab: buttons[index])
    }

    /// The Accessibility window whose visible tab is `entry`: same selected title, same
    /// tab titles if given, and the closest frame. Accessibility lists windows front to
    /// back, so of two identical windows on top of each other the front one wins.
    private func window(
        showing entry: FinderCapturedWindowPayload,
        titles: [String]?,
        in windows: [AXUIElement]
    ) -> (window: AXUIElement, strip: FinderFrontTabStrip)? {
        var best: (window: AXUIElement, strip: FinderFrontTabStrip, distance: Double)?
        for window in windows {
            guard let strip = tabStrip(of: window, showing: entry.name),
                  titles == nil || strip.titles == titles,
                  let frame = windowFrame(window),
                  entry.bounds.count == 4 else {
                continue
            }
            let distance = abs(entry.bounds[0] - frame.x)
                + abs(entry.bounds[1] - frame.y)
                + abs((entry.bounds[2] - entry.bounds[0]) - frame.width)
                + abs((entry.bounds[3] - entry.bounds[1]) - frame.height)
            guard distance <= 240 else { continue }
            if best == nil || distance < best!.distance {
                best = (window, strip, distance)
            }
        }
        return best.map { ($0.window, $0.strip) }
    }

    /// The window's tab titles and selected tab, which must show `visibleTitle`.
    private func tabStrip(of window: AXUIElement, showing visibleTitle: String) -> FinderFrontTabStrip? {
        guard let tabGroup = firstDescendant(of: window, matchingRole: kAXTabGroupRole as String) else {
            guard let title: String = attribute(window, kAXTitleAttribute as String),
                  title == visibleTitle else {
                return nil
            }
            return FinderFrontTabStrip(titles: [title], selectedIndex: 0)
        }
        let elements = tabs(in: tabGroup)
        let titles: [String] = elements.compactMap { attribute($0, kAXTitleAttribute as String) }
        guard !elements.isEmpty, titles.count == elements.count else { return nil }
        if let selected = elements.firstIndex(where: isSelected), titles[selected] == visibleTitle {
            return FinderFrontTabStrip(titles: titles, selectedIndex: selected)
        }
        // If the selected state is not exposed, a unique title still identifies the tab.
        let candidates = titles.indices.filter { titles[$0] == visibleTitle }
        guard candidates.count == 1 else { return nil }
        return FinderFrontTabStrip(titles: titles, selectedIndex: candidates[0])
    }
}
