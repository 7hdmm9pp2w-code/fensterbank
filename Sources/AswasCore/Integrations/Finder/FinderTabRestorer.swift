import Foundation

/// The Finder-side identity of the frontmost Finder window entry (one tab).
struct FinderFrontWindowIdentity: Equatable, Sendable {
    var windowID: Int
    var bounds: [Double]
}

/// Exact, ID-based Finder scripting used while adding tabs.
protocol FinderTabScripting: Sendable {
    func frontWindow() async throws -> FinderFrontWindowIdentity?
    func windowIDs() async throws -> Set<Int>
    func bringToFront(windowID: Int) async throws -> Bool
    func setTarget(windowID: Int, path: String) async throws -> Bool
    func closeWindow(windowID: Int) async throws -> Bool
}

/// The user-interface side of tab restore. Implementations must only ever act on
/// Finder itself, never on whichever application happens to be frontmost.
protocol FinderTabUIDriving: Sendable {
    func isFinderFrontmost() async -> Bool
    func activateFinder() async
    func requestNewFinderTab() async -> Bool
    func selectTab(at index: Int) async -> Bool
}

enum FinderTabRestoreStop: Equatable, Sendable {
    /// Finder could not be brought to the front with the restored window on top.
    case finderNotFrontmost
    /// Finder did not report a new tab in time. No existing tab was changed.
    case newTabNotConfirmed
    /// A new Finder window appeared that is not part of the restored tab group.
    case unexpectedWindow
}

struct FinderTabRestoreOutcome: Equatable, Sendable {
    var restoredAdditionalTabs: Int
    var failedPaths: [String]
    var selectedTabRestored: Bool
    var stop: FinderTabRestoreStop? = nil
}

/// Adds the remaining tabs to a Finder window that was just created by ID.
///
/// Every step is verified before the next one starts:
/// - a new tab is requested only while Finder is frontmost and the tab aswas created
///   last is Finder's front window;
/// - a folder is assigned only to a Finder window ID that did not exist before the
///   request and that shares the restored window's bounds;
/// - a tab that cannot show its folder is closed by its own ID, never by a keystroke.
/// If any check fails, the remaining tabs are reported as failed instead of guessed.
struct FinderTabRestorer: Sendable {
    var scripting: any FinderTabScripting
    var ui: any FinderTabUIDriving
    var pollIntervalNanoseconds: UInt64 = 50_000_000
    var frontmostAttempts = 30
    var newTabAttempts = 40
    var boundsTolerance = 4.0
    var pause: @Sendable (UInt64) async -> Void = { nanoseconds in
        try? await Task.sleep(nanoseconds: nanoseconds)
    }

    func restoreAdditionalTabs(
        paths: [String],
        selectedTabIndex: Int,
        createdWindowID: Int
    ) async -> FinderTabRestoreOutcome {
        var outcome = FinderTabRestoreOutcome(
            restoredAdditionalTabs: 0,
            failedPaths: [],
            selectedTabRestored: selectedTabIndex == 0
        )
        guard !paths.isEmpty else { return outcome }
        let clock = ContinuousClock()
        let restoreStart = clock.now

        // Finder window IDs of the tabs in this group, in visual order.
        var groupTabIDs = [createdWindowID]
        // Saved tab indices that exist in the restored group, in visual order.
        var restoredTabIndices = [0]

        guard let groupFront = await waitUntilFront(windowID: createdWindowID) else {
            outcome.failedPaths = paths
            outcome.stop = .finderNotFrontmost
            return outcome
        }
        let groupBounds = groupFront.bounds
        AswasLog.restore.info("Tab restore: window in front after \(Self.milliseconds(clock.now - restoreStart)) ms")

        for (offset, path) in paths.enumerated() {
            let tabStart = clock.now
            let activeTabID = groupTabIDs[groupTabIDs.count - 1]
            if offset > 0, await waitUntilFront(windowID: activeTabID) == nil {
                outcome.failedPaths.append(contentsOf: paths[offset...])
                outcome.stop = .finderNotFrontmost
                break
            }
            guard let existingIDs = try? await scripting.windowIDs(),
                  await ui.requestNewFinderTab() else {
                outcome.failedPaths.append(contentsOf: paths[offset...])
                outcome.stop = .newTabNotConfirmed
                break
            }

            let requested = clock.now
            let newTabID: Int
            switch await waitForNewTab(excluding: existingIDs, groupBounds: groupBounds) {
            case let .created(windowID):
                newTabID = windowID
            case .timedOut:
                outcome.failedPaths.append(contentsOf: paths[offset...])
                outcome.stop = .newTabNotConfirmed
                return await finish(outcome, restoredTabIndices, selectedTabIndex, groupTabIDs)
            case .unexpectedWindow:
                outcome.failedPaths.append(contentsOf: paths[offset...])
                outcome.stop = .unexpectedWindow
                return await finish(outcome, restoredTabIndices, selectedTabIndex, groupTabIDs)
            }

            groupTabIDs.append(newTabID)
            let confirmed = clock.now
            defer {
                AswasLog.restore.info(
                    "Tab \(offset + 2): request \(Self.milliseconds(requested - tabStart)) ms, confirm \(Self.milliseconds(confirmed - requested)) ms, folder \(Self.milliseconds(clock.now - confirmed)) ms"
                )
            }
            if (try? await scripting.setTarget(windowID: newTabID, path: path)) == true {
                outcome.restoredAdditionalTabs += 1
                restoredTabIndices.append(offset + 1)
            } else {
                outcome.failedPaths.append(path)
                if (try? await scripting.closeWindow(windowID: newTabID)) == true {
                    groupTabIDs.removeLast()
                } else {
                    // The empty tab stays open; keep it in the visual order so a later
                    // tab selection still points at the right position.
                    restoredTabIndices.append(-1)
                }
            }
        }

        return await finish(outcome, restoredTabIndices, selectedTabIndex, groupTabIDs)
    }

    private func finish(
        _ outcome: FinderTabRestoreOutcome,
        _ restoredTabIndices: [Int],
        _ selectedTabIndex: Int,
        _ groupTabIDs: [Int]
    ) async -> FinderTabRestoreOutcome {
        var outcome = outcome
        guard let position = restoredTabIndices.firstIndex(of: selectedTabIndex) else {
            outcome.selectedTabRestored = false
            return outcome
        }
        // The tab added last is already the active one.
        if position == restoredTabIndices.count - 1 {
            outcome.selectedTabRestored = true
            return outcome
        }
        // Select only inside the restored group, never in another Finder window.
        guard await waitUntilFront(windowID: groupTabIDs[groupTabIDs.count - 1]) != nil else {
            outcome.selectedTabRestored = false
            return outcome
        }
        outcome.selectedTabRestored = await ui.selectTab(at: position)
        return outcome
    }

    private func waitUntilFront(windowID: Int) async -> FinderFrontWindowIdentity? {
        for attempt in 0..<max(frontmostAttempts, 1) {
            if await ui.isFinderFrontmost(),
               let front = try? await scripting.frontWindow(),
               front.windowID == windowID {
                return front
            }
            if attempt % 10 == 0 {
                await ui.activateFinder()
                _ = try? await scripting.bringToFront(windowID: windowID)
            }
            await pause(pollIntervalNanoseconds)
        }
        return nil
    }

    private enum NewTabResult {
        case created(Int)
        case timedOut
        case unexpectedWindow
    }

    private func waitForNewTab(
        excluding existingIDs: Set<Int>,
        groupBounds: [Double]
    ) async -> NewTabResult {
        for _ in 0..<max(newTabAttempts, 1) {
            await pause(pollIntervalNanoseconds)
            guard let front = try? await scripting.frontWindow(),
                  !existingIDs.contains(front.windowID) else {
                continue
            }
            return boundsMatch(front.bounds, groupBounds)
                ? .created(front.windowID)
                : .unexpectedWindow
        }
        return .timedOut
    }

    private static func milliseconds(_ duration: Duration) -> Int {
        Int((duration / .milliseconds(1)).rounded())
    }

    private func boundsMatch(_ lhs: [Double], _ rhs: [Double]) -> Bool {
        guard lhs.count == 4, rhs.count == 4 else { return false }
        return zip(lhs, rhs).allSatisfy { abs($0 - $1) <= boundsTolerance }
    }
}
