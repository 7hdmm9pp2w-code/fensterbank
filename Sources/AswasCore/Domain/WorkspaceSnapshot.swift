import Foundation

public enum WorkspaceSchema {
    public static let currentVersion = 1
}

/// Which Finder windows a workspace captures when it is saved or updated.
public enum WorkspaceCaptureScope: String, Codable, CaseIterable, Sendable {
    case allWindows
    case frontWindow
}

public struct WorkspaceSnapshot: Codable, Equatable, Identifiable, Sendable {
    public let schemaVersion: Int
    public let id: UUID
    public var name: String
    public var createdAt: Date
    public var updatedAt: Date
    public var finder: FinderWorkspaceState
    /// `nil` in workspaces written before this field existed; treated as `.allWindows`.
    public var captureScope: WorkspaceCaptureScope?

    public init(
        schemaVersion: Int = WorkspaceSchema.currentVersion,
        id: UUID = UUID(),
        name: String,
        createdAt: Date = Date(),
        updatedAt: Date = Date(),
        finder: FinderWorkspaceState,
        captureScope: WorkspaceCaptureScope? = nil
    ) {
        self.schemaVersion = schemaVersion
        self.id = id
        self.name = name
        self.createdAt = createdAt
        self.updatedAt = updatedAt
        self.finder = finder
        self.captureScope = captureScope
    }
}
