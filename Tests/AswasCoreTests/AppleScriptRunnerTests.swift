import Testing
@testable import AswasCore

struct AppleScriptRunnerTests {
    /// Compiling sends no Apple events, so this runs without Finder Automation
    /// permission and catches syntax errors in every bundled script.
    @Test(arguments: ["finder-capture", "finder-close", "finder-front-window", "finder-restore"])
    func compilesBundledScript(named name: String) async throws {
        try await AppleScriptRunner().compileBundledScript(named: name)
    }
}
