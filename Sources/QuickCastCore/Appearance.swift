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
