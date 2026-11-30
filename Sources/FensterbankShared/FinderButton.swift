import Foundation

/// What the Finder button asks the app to do.
///
/// The Finder extension is sandboxed and cannot drive Finder itself, so every menu
/// item becomes one of these commands and travels to the app as a URL:
/// `fensterbank://save-front`, `fensterbank://restore?id=…`,
/// `fensterbank://delete?id=…` and `fensterbank://open`.
public enum FinderButtonCommand: Equatable, Sendable {
    /// Save the frontmost Finder window and its tabs.
    case saveFrontWindow
    /// Restore the workspace with this ID.
    case restore(UUID)
    /// Delete the workspace with this ID after the app has asked for confirmation.
    case delete(UUID)
    /// Show the app's window.
    case openApp

    public static let scheme = "fensterbank"

    private enum Verb: String {
        case saveFront = "save-front"
        case restore
        case delete
        case open
    }

    public var url: URL {
        var components = URLComponents()
        components.scheme = Self.scheme
        switch self {
        case .saveFrontWindow:
            components.host = Verb.saveFront.rawValue
        case .restore(let id):
            components.host = Verb.restore.rawValue
            components.queryItems = [URLQueryItem(name: "id", value: id.uuidString)]
        case .delete(let id):
            components.host = Verb.delete.rawValue
            components.queryItems = [URLQueryItem(name: "id", value: id.uuidString)]
        case .openApp:
            components.host = Verb.open.rawValue
        }
        // Every part above is fixed ASCII or a UUID, so the URL always exists.
        return components.url!
    }

    public init?(url: URL) {
        guard url.scheme?.lowercased() == Self.scheme,
              let components = URLComponents(url: url, resolvingAgainstBaseURL: false),
              let verb = components.host.flatMap({ Verb(rawValue: $0.lowercased()) })
        else { return nil }

        let id = components.queryItems?
            .first { $0.name == "id" }?
            .value
            .flatMap(UUID.init(uuidString:))

        switch verb {
        case .saveFront:
            self = .saveFrontWindow
        case .restore:
            guard let id else { return nil }
            self = .restore(id)
        case .delete:
            guard let id else { return nil }
            self = .delete(id)
        case .open:
            self = .openApp
        }
    }
}

/// One saved workspace as the Finder button lists it. It carries no folder paths:
/// the extension only needs something to show and an ID to send back.
public struct FinderButtonEntry: Codable, Equatable, Identifiable, Sendable {
    public var id: UUID
    public var name: String
    public var windowCount: Int
    public var tabCount: Int

    public init(id: UUID, name: String, windowCount: Int, tabCount: Int) {
        self.id = id
        self.name = name
        self.windowCount = windowCount
        self.tabCount = tabCount
    }
}

/// The list the app writes into the shared App Group container and the Finder
/// extension reads to build its menu. Only the app writes it.
public struct FinderButtonIndex: Codable, Equatable, Sendable {
    public static let currentVersion = 1
    public static let fileName = "finder-button.json"
    /// Info.plist key of both the app and the extension that names the App Group.
    /// The build script fills it in, because the group starts with the signing team.
    public static let appGroupInfoKey = "FensterbankAppGroup"

    public var version: Int
    public var entries: [FinderButtonEntry]
    /// The app's chosen language (`de`, `en`, …), or `nil` to follow the system.
    public var languageCode: String?

    public init(
        version: Int = FinderButtonIndex.currentVersion,
        entries: [FinderButtonEntry],
        languageCode: String? = nil
    ) {
        self.version = version
        self.entries = entries
        self.languageCode = languageCode
    }

    /// The shared container of the App Group named in this bundle's Info.plist.
    public static func containerURL(
        bundle: Bundle = .main,
        fileManager: FileManager = .default
    ) -> URL? {
        guard let group = bundle.object(forInfoDictionaryKey: appGroupInfoKey) as? String,
              !group.isEmpty
        else { return nil }
        return fileManager.containerURL(forSecurityApplicationGroupIdentifier: group)
    }

    public static func read(from directory: URL) -> FinderButtonIndex? {
        let url = directory.appendingPathComponent(fileName, isDirectory: false)
        guard let data = try? Data(contentsOf: url),
              let index = try? JSONDecoder().decode(FinderButtonIndex.self, from: data),
              index.version <= currentVersion
        else { return nil }
        return index
    }

    public func write(to directory: URL, fileManager: FileManager = .default) throws {
        try fileManager.createDirectory(at: directory, withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        let data = try encoder.encode(self)
        try data.write(
            to: directory.appendingPathComponent(Self.fileName, isDirectory: false),
            options: [.atomic]
        )
    }
}
