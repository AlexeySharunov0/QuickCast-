import Foundation

/// Builds the rings shown for each file type and for the global Quick Tools shortcut.
///
/// Only actions with a real implementation are listed here. As later phases land
/// more handlers they are inserted into the appropriate ring, keeping the UI honest.
public enum RingCatalog {
    static let fileActions: [RingItem] = [
        RingItem(title: "Copy Path", symbol: "doc.on.clipboard", action: .copyPath),
        RingItem(title: "Show in Finder", symbol: "folder", action: .revealInFinder),
        RingItem(title: "Open", symbol: "arrow.up.forward.app", action: .openFile),
        RingItem(title: "Get Info", symbol: "info.circle", action: .showInfo),
    ]

    static let imageActions: [RingItem] = [
        RingItem(title: "Convert to PNG", symbol: "photo", action: .convertToPNG),
        RingItem(title: "Convert to JPEG", symbol: "photo.on.rectangle", action: .convertToJPEG),
    ]

    public static func ring(for type: FileType) -> RingDefinition {
        switch type {
        case .image:
            return RingDefinition(kind: .context(type), items: imageActions + fileActions)
        default:
            return RingDefinition(kind: .context(type), items: fileActions)
        }
    }

    public static var quickTools: RingDefinition {
        RingDefinition(kind: .quickTools, items: [
            RingItem(title: "Keep Awake", symbol: "moon.zzz", action: .keepAwake),
            RingItem(title: "Color Picker", symbol: "eyedropper", action: .pickColor),
            RingItem(title: "Dark / Light", symbol: "circle.lefthalf.filled", action: .toggleDarkMode),
            RingItem(title: "Lock Screen", symbol: "lock", action: .lockScreen),
            RingItem(title: "Screenshot", symbol: "camera.viewfinder", action: .screenshot),
        ])
    }
}
