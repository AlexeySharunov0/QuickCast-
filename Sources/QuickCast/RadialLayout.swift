import CoreGraphics

/// Shared geometry constants for the radial menu, kept in one place so the hit-testing
/// (OverlayController) and rendering (RadialMenuView) never drift apart.
enum RadialLayout {
    static let canvas: CGFloat = 460
    static let outerRadius: CGFloat = 210
    static let innerRadius: CGFloat = 96
    static let itemRadius: CGFloat = 153
}
