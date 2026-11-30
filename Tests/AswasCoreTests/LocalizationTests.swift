import Foundation
import Testing
@testable import AswasCore

struct LocalizationTests {
    @Test
    func resolvesEnglishAndSimplifiedChinese() {
        let english = AswasLocalization.string(
            "menu.restore_last",
            language: .english
        )
        let chinese = AswasLocalization.string(
            "menu.restore_last",
            language: .simplifiedChinese
        )

        #expect(english == "Restore Last Workspace")
        #expect(chinese == "恢复上一个工作区")
    }

    @Test
    func formatsLocalizedCounts() {
        let chinese = AswasLocalization.string(
            "workspace.summary",
            language: .simplifiedChinese,
            arguments: [3, 8]
        )

        #expect(chinese == "3 个窗口 · 8 个标签页")
    }
}

struct GermanLocalizationTests {
    @Test
    func resolvesGerman() {
        #expect(AswasLocalization.string("menu.restore_last", language: .german)
            == "Letzten Arbeitsbereich wiederherstellen")
        #expect(AswasLocalization.string("workspace.summary", language: .german, arguments: [3, 8])
            == "3 Fenster · 8 Tabs")
    }

    /// Every English key needs a German translation with the same format specifiers,
    /// otherwise German users see raw keys or crash on a mismatched argument.
    @Test
    func germanCoversEveryEnglishKeyWithMatchingPlaceholders() throws {
        let english = try strings(for: "en")
        let german = try strings(for: "de")

        #expect(Set(english.keys).subtracting(german.keys).sorted() == [])
        for (key, value) in english {
            #expect(placeholders(in: german[key] ?? "") == placeholders(in: value), "\(key)")
        }
    }

    private func strings(for localization: String) throws -> [String: String] {
        let url = try #require(AswasLocalization.resourcesBundle.url(
            forResource: "Localizable",
            withExtension: "strings",
            subdirectory: nil,
            localization: localization
        ))
        return try #require(NSDictionary(contentsOf: url) as? [String: String])
    }

    private func placeholders(in value: String) -> [String] {
        let regex = /%(?:\d+\$)?[@dDiuUxXoOfeEgGcCsSpaA]/
        return value.matches(of: regex).map { String($0.output) }
    }
}
