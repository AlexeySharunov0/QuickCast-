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

    // MARK: - Fonts, transcription & media conversion settings

    /// Download and install legally available substitutes for missing document fonts.
    @Published public var automaticallyInstallFonts: Bool {
        didSet { defaults.set(automaticallyInstallFonts, forKey: Keys.automaticallyInstallFonts) }
    }
    /// "auto" or a whisper language code (en, ru, de, …).
    @Published public var transcriptionLanguage: String {
        didSet { defaults.set(transcriptionLanguage, forKey: Keys.transcriptionLanguage) }
    }
    /// "auto", "h264", "hevc" or "vp9".
    @Published public var videoCodec: String {
        didSet { defaults.set(videoCodec, forKey: Keys.videoCodec) }
    }
    /// Target video bitrate in kbps; 0 means automatic (quality based).
    @Published public var videoBitrateKbps: Int {
        didSet { defaults.set(videoBitrateKbps, forKey: Keys.videoBitrateKbps) }
    }
    /// Maximum video height; 0 keeps the original resolution.
    @Published public var videoMaxHeight: Int {
        didSet { defaults.set(videoMaxHeight, forKey: Keys.videoMaxHeight) }
    }
    /// "auto", "aac", "mp3", "opus", "vorbis", "flac" or "pcm".
    @Published public var audioCodec: String {
        didSet { defaults.set(audioCodec, forKey: Keys.audioCodec) }
    }
    /// Target audio bitrate in kbps for lossy codecs.
    @Published public var audioBitrateKbps: Int {
        didSet { defaults.set(audioBitrateKbps, forKey: Keys.audioBitrateKbps) }
    }
    /// Target audio sample rate in Hz; 0 keeps the original.
    @Published public var audioSampleRate: Int {
        didSet { defaults.set(audioSampleRate, forKey: Keys.audioSampleRate) }
    }

    public var mediaSettings: MediaConversionSettings {
        MediaConversionSettings(
            videoCodec: videoCodec,
            videoBitrateKbps: videoBitrateKbps,
            videoMaxHeight: videoMaxHeight,
            audioCodec: audioCodec,
            audioBitrateKbps: audioBitrateKbps,
            audioSampleRate: audioSampleRate
        )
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
        static let automaticallyInstallFonts = "quickcast.automaticallyInstallFonts"
        static let transcriptionLanguage = "quickcast.transcriptionLanguage"
        static let videoCodec = "quickcast.videoCodec"
        static let videoBitrateKbps = "quickcast.videoBitrateKbps"
        static let videoMaxHeight = "quickcast.videoMaxHeight"
        static let audioCodec = "quickcast.audioCodec"
        static let audioBitrateKbps = "quickcast.audioBitrateKbps"
        static let audioSampleRate = "quickcast.audioSampleRate"
        static let extractTextMigrated = "quickcast.extractTextMigrated"
    }

    private init() {
        defaults = UserDefaults.standard
        defaults.register(defaults: [
            Keys.theme: AppTheme.system.rawValue,
            Keys.ringStyle: RingVisualStyle.glass.rawValue,
            Keys.accentColorHex: "#0A84FF",
            Keys.launchAtLogin: false,
            Keys.revealOnConvert: true,
            Keys.automaticallyInstallFonts: true,
            Keys.transcriptionLanguage: "auto",
            Keys.videoCodec: "auto",
            Keys.videoBitrateKbps: 0,
            Keys.videoMaxHeight: 0,
            Keys.audioCodec: "auto",
            Keys.audioBitrateKbps: 192,
            Keys.audioSampleRate: 0,
        ])
        theme = AppTheme(rawValue: defaults.string(forKey: Keys.theme) ?? "") ?? .system
        ringStyle = RingVisualStyle(rawValue: defaults.string(forKey: Keys.ringStyle) ?? "") ?? .glass
        accentColorHex = defaults.string(forKey: Keys.accentColorHex) ?? "#0A84FF"
        launchAtLogin = defaults.bool(forKey: Keys.launchAtLogin)
        revealOnConvert = defaults.bool(forKey: Keys.revealOnConvert)
        if let stored = defaults.stringArray(forKey: Keys.enabledActions) {
            var enabled = Set(stored)
            // Actions added in later versions are enabled once for existing users.
            if !defaults.bool(forKey: Keys.extractTextMigrated) {
                enabled.insert(ActionKind.extractText.rawValue)
                defaults.set(true, forKey: Keys.extractTextMigrated)
            }
            enabledActions = enabled
        } else {
            enabledActions = ActionCatalog.defaultEnabled
        }
        hotKey = HotKeyPreset(rawValue: defaults.string(forKey: Keys.hotKey) ?? "") ?? .slash
        automaticallyInstallFonts = defaults.bool(forKey: Keys.automaticallyInstallFonts)
        transcriptionLanguage = defaults.string(forKey: Keys.transcriptionLanguage) ?? "auto"
        videoCodec = defaults.string(forKey: Keys.videoCodec) ?? "auto"
        videoBitrateKbps = defaults.integer(forKey: Keys.videoBitrateKbps)
        videoMaxHeight = defaults.integer(forKey: Keys.videoMaxHeight)
        audioCodec = defaults.string(forKey: Keys.audioCodec) ?? "auto"
        audioBitrateKbps = defaults.integer(forKey: Keys.audioBitrateKbps)
        audioSampleRate = defaults.integer(forKey: Keys.audioSampleRate)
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
