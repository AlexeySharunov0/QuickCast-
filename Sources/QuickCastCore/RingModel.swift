import Foundation

/// Which ring is being shown.
public enum RingKind: Sendable {
    /// A contextual ring for one or more dragged files.
    case context(FileType)
    /// The global Quick Tools ring (Option + Command).
    case quickTools

    public var title: String {
        switch self {
        case .context(let type): return "\(type.displayName) Tools"
        case .quickTools: return "Quick Tools"
        }
    }
}

/// Every action the application can perform. Only actions with a real,
/// implemented handler appear in the rings; the rest are added as they land.
public enum ActionKind: String, Codable, CaseIterable, Sendable {
    // File operations
    case copyPath
    case revealInFinder
    case openFile
    case showInfo

    // Image operations (seed set)
    case convertToPNG
    case convertToJPEG

    // Quick Tools (seed set)
    case keepAwake
    case pickColor
    case toggleDarkMode
    case lockScreen
    case screenshot
}

/// A single selectable entry in a ring.
public struct RingItem: Identifiable, Sendable {
    public let id: String
    public let title: String
    public let symbol: String
    public let action: ActionKind

    public init(id: String? = nil, title: String, symbol: String, action: ActionKind) {
        self.id = id ?? action.rawValue
        self.title = title
        self.symbol = symbol
        self.action = action
    }
}

/// A fully-resolved ring: its kind, title and the items to render around the cursor.
public struct RingDefinition: Sendable {
    public let kind: RingKind
    public let items: [RingItem]

    public init(kind: RingKind, items: [RingItem]) {
        self.kind = kind
        self.items = items
    }

    public var title: String { kind.title }
}
