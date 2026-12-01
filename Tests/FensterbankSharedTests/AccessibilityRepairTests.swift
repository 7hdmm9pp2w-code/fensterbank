import Testing
@testable import FensterbankShared

struct AccessibilityRepairTests {
    @Test
    func resetsOnTheFirstLaunchOfANewBuildWithoutAccessibility() {
        #expect(AccessibilityRepair.shouldReset(lastCheckedBuild: "2", currentBuild: "3", isTrusted: false))
    }

    @Test
    func resetsWhenNoBuildWasCheckedYet() {
        // Versions before the repair existed stored nothing.
        #expect(AccessibilityRepair.shouldReset(lastCheckedBuild: nil, currentBuild: "3", isTrusted: false))
    }

    @Test
    func neverRemovesAWorkingGrant() {
        #expect(!AccessibilityRepair.shouldReset(lastCheckedBuild: "2", currentBuild: "3", isTrusted: true))
        #expect(!AccessibilityRepair.shouldReset(lastCheckedBuild: nil, currentBuild: "3", isTrusted: true))
    }

    @Test
    func leavesAnAlreadyCheckedBuildAlone() {
        // The user may have switched Accessibility off on purpose.
        #expect(!AccessibilityRepair.shouldReset(lastCheckedBuild: "3", currentBuild: "3", isTrusted: false))
    }
}
