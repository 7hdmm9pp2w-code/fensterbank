import Foundation

/// The tab strip of the Accessibility window that shows a given Finder entry.
struct FinderFrontTabStrip: Equatable, Sendable {
    var titles: [String]
    var selectedIndex: Int
}

protocol FinderFrontWindowScripting: Sendable {
    /// Finder's front window entry: the visible tab of the frontmost Finder window.
    func frontWindowEntry() async throws -> FinderCapturedWindowPayload?
}

protocol FinderFrontTabUIDriving: Sendable {
    /// The tab strip of the window whose visible tab is `entry`; `nil` if Accessibility
    /// does not show exactly that window. A window without tabs reports one title.
    func tabStrip(showing entry: FinderCapturedWindowPayload) async -> FinderFrontTabStrip?
    /// Selects tab `index` in the window whose visible tab is `entry` and whose tab
    /// titles are `titles`. Only that window's own tab button is pressed.
    func selectTab(
        at index: Int,
        inWindowShowing entry: FinderCapturedWindowPayload,
        titles: [String]
    ) async -> Bool
}

/// Reads the frontmost Finder window tab by tab.
///
/// Finder's scripting dictionary lists each tab as its own window but not the window it
/// belongs to, and matching entries to the tab strip by title and bounds fails when tabs
/// share titles, keep stale bounds, or two identical windows lie on top of each other.
/// Selecting each tab once makes Finder report it as its front window, so every entry
/// is read directly, with its exact folder and in tab-strip order. The originally
/// selected tab is selected again afterwards. Nothing is opened, moved or closed.
struct FinderFrontWindowCapturer: Sendable {
    var scripting: any FinderFrontWindowScripting
    var ui: any FinderFrontTabUIDriving
    var pollIntervalNanoseconds: UInt64 = 15_000_000
    var attemptsPerTab = 70
    var pause: @Sendable (UInt64) async -> Void = { nanoseconds in
        try? await Task.sleep(nanoseconds: nanoseconds)
    }

    struct Capture: Equatable, Sendable {
        /// One entry per tab, in tab-strip order.
        var entries: [FinderCapturedWindowPayload]
        var selectedIndex: Int
    }

    func capture() async throws -> Capture {
        guard let front = try? await scripting.frontWindowEntry() else {
            throw FinderIntegrationError.frontWindowUnavailable
        }
        guard let strip = await ui.tabStrip(showing: front),
              strip.titles.indices.contains(strip.selectedIndex),
              strip.titles[strip.selectedIndex] == front.name else {
            throw FinderIntegrationError.tabOrderUnavailable
        }
        if strip.titles.count == 1 {
            return Capture(entries: [front], selectedIndex: 0)
        }

        var entries: [FinderCapturedWindowPayload?] = Array(repeating: nil, count: strip.titles.count)
        entries[strip.selectedIndex] = front
        var seenIDs: Set<Int> = [front.id]
        var current = front
        var failed = false

        for index in strip.titles.indices where index != strip.selectedIndex {
            guard let entry = await select(
                index,
                from: current,
                strip: strip,
                excluding: seenIDs
            ) else {
                failed = true
                break
            }
            entries[index] = entry
            seenIDs.insert(entry.id)
            current = entry
        }

        // Leave the window as the user had it, also after a failure.
        if current.id != front.id {
            _ = await select(strip.selectedIndex, from: current, strip: strip, expecting: front.id)
        }

        let resolved = entries.compactMap { $0 }
        guard !failed, resolved.count == strip.titles.count else {
            throw FinderIntegrationError.tabOrderUnavailable
        }
        return Capture(entries: resolved, selectedIndex: strip.selectedIndex)
    }

    /// Selects tab `index` and waits until Finder reports a new front entry with that
    /// tab's title.
    private func select(
        _ index: Int,
        from current: FinderCapturedWindowPayload,
        strip: FinderFrontTabStrip,
        excluding seenIDs: Set<Int>
    ) async -> FinderCapturedWindowPayload? {
        guard await ui.selectTab(at: index, inWindowShowing: current, titles: strip.titles) else {
            return nil
        }
        for _ in 0..<max(attemptsPerTab, 1) {
            if let entry = try? await scripting.frontWindowEntry(),
               !seenIDs.contains(entry.id),
               entry.name == strip.titles[index] {
                return entry
            }
            await pause(pollIntervalNanoseconds)
        }
        return nil
    }

    /// Selects tab `index` again and waits until Finder shows the expected entry.
    private func select(
        _ index: Int,
        from current: FinderCapturedWindowPayload,
        strip: FinderFrontTabStrip,
        expecting expectedID: Int
    ) async -> Bool {
        guard await ui.selectTab(at: index, inWindowShowing: current, titles: strip.titles) else {
            return false
        }
        for _ in 0..<max(attemptsPerTab, 1) {
            if (try? await scripting.frontWindowEntry())?.id == expectedID {
                return true
            }
            await pause(pollIntervalNanoseconds)
        }
        return false
    }
}
