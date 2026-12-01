import ApplicationServices
import AswasCore
import FensterbankShared
import Foundation

/// Removes the outdated Accessibility entry an earlier, differently signed version
/// left behind (see `AccessibilityRepair`). Runs once per build at launch and only
/// touches Fensterbank's own entry.
enum AccessibilityRepairRunner {
    static func runIfNeeded(bundle: Bundle = .main, defaults: UserDefaults = .standard) {
        guard let bundleID = bundle.bundleIdentifier,
              let build = bundle.object(forInfoDictionaryKey: "CFBundleVersion") as? String
        else { return }

        let needsReset = AccessibilityRepair.shouldReset(
            lastCheckedBuild: defaults.string(forKey: AccessibilityRepair.defaultsKey),
            currentBuild: build,
            isTrusted: AXIsProcessTrusted()
        )
        if needsReset, !resetAccessibility(of: bundleID) {
            // Not marked as checked, so the next launch tries again.
            return
        }
        defaults.set(build, forKey: AccessibilityRepair.defaultsKey)
    }

    private static func resetAccessibility(of bundleID: String) -> Bool {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/tccutil")
        process.arguments = ["reset", "Accessibility", bundleID]
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        do {
            try process.run()
            process.waitUntilExit()
        } catch {
            AswasLog.permissions.error("Outdated Accessibility entry could not be removed")
            return false
        }
        guard process.terminationStatus == 0 else {
            AswasLog.permissions.error(
                "Outdated Accessibility entry could not be removed (status \(process.terminationStatus, privacy: .public))"
            )
            return false
        }
        AswasLog.permissions.info("Removed the Accessibility entry of an earlier version")
        return true
    }
}
