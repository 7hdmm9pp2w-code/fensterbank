import Foundation

/// When Fensterbank removes its own Accessibility entry.
///
/// Releases are signed ad hoc, so every version has a different signature. After an
/// update, System Settings still lists the previous version's Accessibility entry as
/// switched on, but macOS does not apply it to the new version and asks again on
/// every use. Removing that one outdated entry on the first launch of a new version
/// lets macOS ask once, cleanly.
public enum AccessibilityRepair {
    /// The build that was last checked, kept in the app's defaults.
    public static let defaultsKey = "accessibilityRepairCheckedBuild"

    /// True on the first launch of a build that has not been checked yet, and only
    /// if Accessibility does not apply to it. A working grant is never removed.
    public static func shouldReset(lastCheckedBuild: String?, currentBuild: String, isTrusted: Bool) -> Bool {
        !isTrusted && lastCheckedBuild != currentBuild
    }
}
