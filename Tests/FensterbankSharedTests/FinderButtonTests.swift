import Foundation
import Testing
@testable import FensterbankShared

struct FinderButtonCommandTests {
    private let id = UUID(uuidString: "6F1C2B9E-2D4A-4B7C-9E10-3A5D7F8B1C22")!

    @Test
    func everyCommandSurvivesTheTripThroughItsURL() {
        let commands: [FinderButtonCommand] = [
            .saveFrontWindow, .restore(id), .rename(id), .delete(id), .openApp
        ]
        for command in commands {
            #expect(FinderButtonCommand(url: command.url) == command)
        }
    }

    @Test
    func urlsHaveTheDocumentedShape() {
        #expect(FinderButtonCommand.saveFrontWindow.url.absoluteString == "fensterbank://save-front")
        #expect(FinderButtonCommand.openApp.url.absoluteString == "fensterbank://open")
        #expect(
            FinderButtonCommand.rename(id).url.absoluteString
                == "fensterbank://rename?id=6F1C2B9E-2D4A-4B7C-9E10-3A5D7F8B1C22"
        )
        #expect(
            FinderButtonCommand.restore(id).url.absoluteString
                == "fensterbank://restore?id=6F1C2B9E-2D4A-4B7C-9E10-3A5D7F8B1C22"
        )
    }

    @Test
    func rejectsForeignSchemesUnknownVerbsAndMissingIDs() {
        let rejected = [
            "https://save-front",
            "fensterbank://format-disk",
            "fensterbank://restore",
            "fensterbank://rename",
            "fensterbank://delete?id=not-a-uuid",
            "aswas://save-front"
        ]
        for string in rejected {
            #expect(FinderButtonCommand(url: URL(string: string)!) == nil)
        }
    }

    @Test
    func acceptsUppercaseSchemeAndVerb() {
        let url = URL(string: "FENSTERBANK://SAVE-FRONT")!
        #expect(FinderButtonCommand(url: url) == .saveFrontWindow)
    }
}

struct FinderButtonIndexTests {
    @Test
    func writesAndReadsTheSharedList() throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("fensterbank-tests-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: directory) }

        let index = FinderButtonIndex(
            entries: [
                FinderButtonEntry(id: UUID(), name: "Muster Pharma", windowCount: 1, tabCount: 3),
                FinderButtonEntry(id: UUID(), name: "Beispiel Tech", windowCount: 2, tabCount: 2)
            ],
            languageCode: "de"
        )
        try index.write(to: directory)

        #expect(FinderButtonIndex.read(from: directory) == index)
    }

    @Test
    func ignoresAListFromANewerVersion() throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("fensterbank-tests-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: directory) }

        try FinderButtonIndex(version: FinderButtonIndex.currentVersion + 1, entries: [])
            .write(to: directory)

        #expect(FinderButtonIndex.read(from: directory) == nil)
    }

    @Test
    func readsNothingWhereNoListExists() {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("fensterbank-tests-\(UUID().uuidString)", isDirectory: true)
        #expect(FinderButtonIndex.read(from: directory) == nil)
    }
}
