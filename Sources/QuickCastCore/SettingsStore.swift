import Foundation
import Combine

/// Persisted user preferences, backed by `UserDefaults`.
public final class SettingsStore: ObservableObject {
    public static let shared = SettingsStore()

    @Published public var theme: AppTheme {
        didSet { defaults.set(theme.rawValue, forKey: Keys.theme) }
    }
    @Published public var ringStyle: RingVisualStyle {
        didSet { defaults.set(ringStyle.rawValue, forKey: Keys.ringStyle) }
    }
    @Published public var accentColorHex: String {
        didSet { defaults.set(accentColorHex, forKey: Keys.accentColorHex) }
    }
    @Published public var launchAtLogin: Bool {
        didSet { defaults.set(launchAtLogin, forKey: Keys.launchAtLogin) }
    }
    @Published public var revealOnConvert: Bool {
        didSet { defaults.set(revealOnConvert, forKey: Keys.revealOnConvert) }
    }
    /// Raw `ActionKind` values the user has enabled for the rings.
    @Published public var enabledActions: Set<String> {
        didSet { defaults.set(Array(enabledActions).sorted(), forKey: Keys.enabledActions) }
    }
    @Published public var hotKey: HotKeyPreset {
        didSet { defaults.set(hotKey.rawValue, forKey: Keys.hotKey) }
    }

    private let defaults: UserDefaults

    private enum Keys {
        static let theme = "quickcast.theme"
        static let ringStyle = "quickcast.ringStyle"
        static let accentColorHex = "quickcast.accentColorHex"
        static let launchAtLogin = "quickcast.launchAtLogin"
        static let revealOnConvert = "quickcast.revealOnConvert"
        static let enabledActions = "quickcast.enabledActions"
        static let hotKey = "quickcast.hotKey"
    }

    private init() {
        defaults = UserDefaults.standard
        defaults.register(defaults: [
            Keys.theme: AppTheme.system.rawValue,
            Keys.ringStyle: RingVisualStyle.glass.rawValue,
            Keys.accentColorHex: "#0A84FF",
            Keys.launchAtLogin: false,
            Keys.revealOnConvert: true,
        ])
        theme = AppTheme(rawValue: defaults.string(forKey: Keys.theme) ?? "") ?? .system
        ringStyle = RingVisualStyle(rawValue: defaults.string(forKey: Keys.ringStyle) ?? "") ?? .glass
        accentColorHex = defaults.string(forKey: Keys.accentColorHex) ?? "#0A84FF"
        launchAtLogin = defaults.bool(forKey: Keys.launchAtLogin)
        revealOnConvert = defaults.bool(forKey: Keys.revealOnConvert)
        if let stored = defaults.stringArray(forKey: Keys.enabledActions) {
            enabledActions = Set(stored)
        } else {
            enabledActions = ActionCatalog.defaultEnabled
        }
        hotKey = HotKeyPreset(rawValue: defaults.string(forKey: Keys.hotKey) ?? "") ?? .slash
    }

    public func isEnabled(_ kind: ActionKind) -> Bool {
        enabledActions.contains(kind.rawValue)
    }

    public func setEnabled(_ kind: ActionKind, _ enabled: Bool) {
        if enabled {
            enabledActions.insert(kind.rawValue)
        } else {
            enabledActions.remove(kind.rawValue)
        }
    }
}
