import Foundation

/// Light / dark appearance for the app.
public enum AppTheme: String, Codable, CaseIterable, Sendable {
    case system
    case light
    case dark

    public var displayName: String {
        switch self {
        case .system: return "System"
        case .light: return "Light"
        case .dark: return "Dark"
        }
    }
}

/// Visual treatments available for the radial menu.
public enum RingVisualStyle: String, Codable, CaseIterable, Sendable {
    case classic
    case glass
    case liquid
    case minimal
    case tiles

    public var displayName: String {
        switch self {
        case .classic: return "Classic Wheel"
        case .glass: return "Glass"
        case .liquid: return "Liquid"
        case .minimal: return "Minimal Monochrome"
        case .tiles: return "Rounded Tiles"
        }
    }
}

/// Key used for the configurable global Quick Tools shortcut (always ⌥ + ⌘).
public enum HotKeyPreset: String, Codable, CaseIterable, Sendable {
    case slash, k, space, off

    public var displayName: String {
        switch self {
        case .slash: return "⌥⌘ /"
        case .k: return "⌥⌘ K"
        case .space: return "⌥⌘ Space"
        case .off: return "Off"
        }
    }
}
