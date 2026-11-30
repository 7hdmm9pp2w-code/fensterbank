import ApplicationServices
import Foundation

public actor FinderAppleScriptIntegration: FinderWorkspaceIntegration {
    private let scriptRunner: AppleScriptRunner
    private let capabilityDetector: FinderCapabilityDetector
    private let displayProvider: any DisplaySnapshotProviding
    private let tabController: FinderAccessibilityTabController
    private let decoder: JSONDecoder

    public init(
        scriptRunner: AppleScriptRunner = AppleScriptRunner(),
        capabilityDetector: FinderCapabilityDetector = FinderCapabilityDetector(),
        displayProvider: any DisplaySnapshotProviding = SystemDisplayProvider()
    ) {
        self.scriptRunner = scriptRunner
        self.capabilityDetector = capabilityDetector
        self.displayProvider = displayProvider
        self.tabController = FinderAccessibilityTabController()
        self.decoder = JSONDecoder()
    }

    public func checkCapabilities() async -> FinderCapabilities {
        let capabilities = capabilityDetector.check(askUserIfNeeded: false)
        AswasLog.permissions.debug("Finder Automation status checked")
        return capabilities
    }

    public func requestAutomationPermission() async -> AutomationPermissionStatus {
        capabilityDetector.automationPermission(askUserIfNeeded: true)
    }

    public func requestAccessibilityPermission() async -> AccessibilityPermissionStatus {
        capabilityDetector.requestAccessibilityPermission()
    }

    public func captureCurrentState() async throws -> FinderCaptureResult {
        do {
            let clock = ContinuousClock()
            let scriptStart = clock.now
            let output = try await scriptRunner.runBundledScript(named: "finder-capture")
            AswasLog.capture.info(
                "Finder capture script took \(Int(((clock.now - scriptStart) / .milliseconds(1)).rounded())) ms"
            )
            guard let data = output.data(using: .utf8) else {
                throw FinderIntegrationError.malformedResponse
            }
            let payload = try decoder.decode(FinderCapturePayload.self, from: data)
            let tabCapture = tabController.captureTabs(for: payload.windows)
            let tabSnapshots = tabCapture.snapshots
            AswasLog.capture.info(
                "Captured \(tabSnapshots.count) tab groups covering \(tabSnapshots.reduce(0) { $0 + $1.windowIDs.count }) of \(payload.windows.count) Finder entries; \(tabCapture.unmatchedTabGroups) multi-tab windows unmatched"
            )
            let displays = await displayProvider.snapshot()
            let result = try FinderCapturePayloadMapper.map(
                payload,
                displays: displays,
                tabSnapshots: tabSnapshots,
                unmatchedTabGroups: tabCapture.unmatchedTabGroups
            )
            AswasLog.capture.info("Captured \(result.state.windows.count) Finder windows")
            return result
        } catch let error as FinderIntegrationError {
            throw error
        } catch let error as AppleScriptFailure {
            AswasLog.automation.error("Capture AppleScript failed with code \(error.number ?? 0)")
            switch error.number {
            case -1743:
                throw FinderIntegrationError.permissionDenied
            case -600:
                throw FinderIntegrationError.finderUnavailable
            default:
                throw FinderIntegrationError.scriptExecutionFailed(
                    code: error.number,
                    message: error.message
                )
            }
        } catch {
            throw FinderIntegrationError.malformedResponse
        }
    }

    public func captureFrontWindow() async throws -> FinderCaptureResult {
        guard AXIsProcessTrusted() else {
            // Without Accessibility the tabs cannot be read; this refuses any window
            // whose tab strip is not confirmed.
            return try await captureCurrentState().limitedToFrontWindow()
        }
        let clock = ContinuousClock()
        let start = clock.now

        // Fast path: when Accessibility already matches the front window's tab strip
        // entry by entry, nothing needs to be clicked. Selecting tabs costs Finder a
        // few hundred milliseconds per tab, so it is only the fallback.
        if let matched = try? await captureCurrentState().limitedToFrontWindow(),
           !matched.warnings.contains(where: { $0.code == .tabsUnavailable }) {
            let elapsed = Int(((clock.now - start) / .milliseconds(1)).rounded())
            AswasLog.capture.info("Matched the front window's tabs without selecting them in \(elapsed) ms")
            return matched
        }

        let capturer = FinderFrontWindowCapturer(
            scripting: FinderAppleScriptFrontWindowScripting(scriptRunner: scriptRunner),
            ui: tabController
        )
        let capture = try await capturer.capture()
        let elapsed = Int(((clock.now - start) / .milliseconds(1)).rounded())
        AswasLog.capture.info("Read the front window's \(capture.entries.count) tabs in \(elapsed) ms")

        // Number the entries like Finder does (visible tab first) for the mapper.
        let entries = capture.entries.enumerated().map { offset, entry in
            var numbered = entry
            numbered.index = offset == capture.selectedIndex ? 1 : offset + 2
            return numbered
        }
        let snapshot = FinderCapturedTabSnapshot(
            windowIDs: entries.map(\.id),
            tabs: entries.map {
                FinderTabState(
                    path: PathNormalizer.normalize($0.path),
                    displayName: $0.name.isEmpty ? nil : $0.name
                )
            },
            selectedTabIndex: capture.selectedIndex
        )
        let displays = await displayProvider.snapshot()
        return try FinderCapturePayloadMapper.map(
            FinderCapturePayload(schemaVersion: 1, windows: entries, warnings: []),
            displays: displays,
            tabSnapshots: [snapshot]
        ).limitedToFrontWindow()
    }

    public func restore(
        _ state: FinderWorkspaceState,
        mode: RestoreMode
    ) async throws -> FinderRestoreResult {
        // Opening additional tabs requires Accessibility-driven keyboard events.
        // Never silently flatten a multi-tab workspace into one folder per window.
        guard !state.windows.contains(where: { $0.tabs.count > 1 }) || AXIsProcessTrusted() else {
            throw FinderIntegrationError.accessibilityPermissionRequired
        }

        var result = FinderRestoreResult()

        if mode == .replace {
            do {
                let current = try await captureCurrentState()
                let closeResult = try await closeManagedWindows(current.managedWindows)
                result.errors.append(contentsOf: closeResult.errors)
            } catch FinderIntegrationError.noReadableWindows {
                // No ordinary Finder windows are open, so Replace can proceed as Open.
            }
        }

        for window in state.windows {
            guard let firstTab = window.tabs.first else {
                result.errors.append(
                    WorkspaceOperationError(
                        code: .invalidWorkspaceData,
                        message: AswasLocalization.string("warning.window_no_folder")
                    )
                )
                continue
            }

            let frameArguments: [String]
            if let frame = window.frame {
                frameArguments = [
                    String(Int(frame.x.rounded())),
                    String(Int(frame.y.rounded())),
                    String(Int((frame.x + frame.width).rounded())),
                    String(Int((frame.y + frame.height).rounded()))
                ]
            } else {
                frameArguments = ["", "", "", ""]
            }

            do {
                let output = try await scriptRunner.runBundledScript(
                    named: "finder-restore",
                    handler: "restoreWindow",
                    arguments: [firstTab.path] + frameArguments + [window.viewMode?.rawValue ?? "unknown"]
                )
                guard let data = output.data(using: .utf8) else {
                    throw FinderIntegrationError.malformedResponse
                }
                let payload = try decoder.decode(FinderRestoreWindowPayload.self, from: data)
                guard payload.success, let windowID = payload.windowID else {
                    result.errors.append(
                        WorkspaceOperationError(
                            code: .windowCreationFailed,
                            message: AswasLocalization.string("warning.window_create")
                        )
                    )
                    continue
                }

                result.restoredWindowCount += 1
                result.restoredTabCount += 1
                result.createdWindows.append(FinderWindowReference(windowID: windowID))
                if payload.frameRestored == false {
                    result.warnings.append(
                        WorkspaceWarning(
                            code: .displayUnavailable,
                            message: AswasLocalization.string("warning.frame_restore")
                        )
                    )
                }
                if payload.viewModeRestored == false {
                    result.warnings.append(
                        WorkspaceWarning(
                            code: .viewModeUnavailable,
                            message: AswasLocalization.string("warning.view_restore")
                        )
                    )
                }
                if window.tabs.count > 1, AXIsProcessTrusted() {
                    let restorer = FinderTabRestorer(
                        scripting: FinderAppleScriptTabScripting(scriptRunner: scriptRunner),
                        ui: tabController
                    )
                    let tabOutcome = await restorer.restoreAdditionalTabs(
                        paths: window.tabs.dropFirst().map(\.path),
                        selectedTabIndex: window.selectedTabIndex,
                        createdWindowID: windowID
                    )
                    result.restoredTabCount += tabOutcome.restoredAdditionalTabs
                    if tabOutcome.stop != nil {
                        result.errors.append(
                            WorkspaceOperationError(
                                code: .tabCreationFailed,
                                message: AswasLocalization.string("warning.tab_restore_stopped")
                            )
                        )
                    }
                    for path in tabOutcome.failedPaths {
                        result.errors.append(
                            WorkspaceOperationError(
                                code: .tabCreationFailed,
                                message: AswasLocalization.string("warning.tab_create", path)
                            )
                        )
                    }
                    if !tabOutcome.selectedTabRestored {
                        result.warnings.append(
                            WorkspaceWarning(
                                code: .partialRestore,
                                message: AswasLocalization.string("warning.tab_selection")
                            )
                        )
                    }
                } else if window.tabs.count > 1 {
                    result.warnings.append(
                        WorkspaceWarning(
                            code: .tabsUnavailable,
                            message: AswasLocalization.string("warning.extra_tabs", window.tabs.count - 1)
                        )
                    )
                }
            } catch let error as AppleScriptFailure {
                result.errors.append(
                    WorkspaceOperationError(
                        code: error.number == -1743 ? .permissionDenied : .windowCreationFailed,
                        message: error.number == -1743
                            ? AswasLocalization.string("warning.restore_permission")
                            : AswasLocalization.string("warning.window_create")
                    )
                )
            } catch {
                result.errors.append(
                    WorkspaceOperationError(
                        code: .windowCreationFailed,
                        message: AswasLocalization.string("warning.window_create")
                    )
                )
            }
        }

        AswasLog.restore.info("Restored \(result.restoredWindowCount) Finder windows with \(result.errors.count) errors")
        return result
    }

    public func closeManagedWindows(
        _ windows: [FinderWindowReference]
    ) async throws -> FinderCloseResult {
        var result = FinderCloseResult()
        for window in windows {
            do {
                let output = try await scriptRunner.runBundledScript(
                    named: "finder-close",
                    handler: "closeWindowByID",
                    arguments: [String(window.windowID)]
                )
                guard let data = output.data(using: .utf8) else {
                    throw FinderIntegrationError.malformedResponse
                }
                let payload = try decoder.decode(FinderCloseWindowPayload.self, from: data)
                if payload.success {
                    result.closedWindowCount += 1
                } else if !payload.found {
                    result.missingWindows.append(window)
                } else {
                    result.failedWindows.append(window)
                    result.errors.append(
                        WorkspaceOperationError(
                            code: .scriptExecutionFailed,
                            message: AswasLocalization.string("warning.close_failed")
                        )
                    )
                }
            } catch {
                result.failedWindows.append(window)
                result.errors.append(
                    WorkspaceOperationError(
                        code: .scriptExecutionFailed,
                        message: AswasLocalization.string("warning.close_failed")
                    )
                )
            }
        }
        AswasLog.finder.info("Closed \(result.closedWindowCount) precisely tracked Finder windows")
        return result
    }
}

/// ID-based Finder scripting for `FinderTabRestorer`. Every handler addresses one
/// Finder window entry by its ID; none of them acts on "whatever is in front".
struct FinderAppleScriptTabScripting: FinderTabScripting {
    let scriptRunner: AppleScriptRunner

    func frontWindow() async throws -> FinderFrontWindowIdentity? {
        let payload: FinderFrontWindowPayload = try await run("frontWindowIdentity")
        guard payload.found, let id = payload.id, let bounds = payload.bounds, bounds.count == 4 else {
            return nil
        }
        return FinderFrontWindowIdentity(windowID: id, bounds: bounds)
    }

    func windowIDs() async throws -> Set<Int> {
        let ids: [Int] = try await run("windowIDList")
        return Set(ids)
    }

    func bringToFront(windowID: Int) async throws -> Bool {
        let payload: FinderSetTargetPayload = try await run(
            "bringWindowToFront",
            arguments: [String(windowID)]
        )
        return payload.success
    }

    func bounds(windowID: Int) async throws -> [Double]? {
        let payload: FinderFrontWindowPayload = try await run(
            "windowBoundsByID",
            arguments: [String(windowID)]
        )
        guard payload.found, let bounds = payload.bounds, bounds.count == 4 else { return nil }
        return bounds
    }

    func setTarget(windowID: Int, path: String) async throws -> Bool {
        let payload: FinderSetTargetPayload = try await run(
            "setWindowTarget",
            arguments: [String(windowID), path]
        )
        return payload.success
    }

    func closeWindow(windowID: Int) async throws -> Bool {
        let payload: FinderCloseWindowPayload = try await run(
            "closeWindowByID",
            arguments: [String(windowID)],
            script: "finder-close"
        )
        return payload.success
    }

    private func run<Payload: Decodable>(
        _ handler: String,
        arguments: [String] = [],
        script: String = "finder-front-window"
    ) async throws -> Payload {
        let output = try await scriptRunner.runBundledScript(
            named: script,
            handler: handler,
            arguments: arguments
        )
        guard let data = output.data(using: .utf8) else {
            throw FinderIntegrationError.malformedResponse
        }
        return try JSONDecoder().decode(Payload.self, from: data)
    }
}

/// Reads Finder's front window entry, the visible tab of the frontmost Finder window.
struct FinderAppleScriptFrontWindowScripting: FinderFrontWindowScripting {
    let scriptRunner: AppleScriptRunner

    func frontWindowEntry() async throws -> FinderCapturedWindowPayload? {
        do {
            let output = try await scriptRunner.runBundledScript(named: "finder-front-window")
            guard let data = output.data(using: .utf8) else { return nil }
            return try JSONDecoder().decode(FinderCapturedWindowPayload.self, from: data)
        } catch let failure as AppleScriptFailure where failure.number == -1743 {
            throw FinderIntegrationError.permissionDenied
        } catch {
            // No Finder window, or the front window shows no folder (Recents, AirDrop).
            return nil
        }
    }
}
