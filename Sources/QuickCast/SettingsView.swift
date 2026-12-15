import AppKit
import SwiftUI
import ServiceManagement
import QuickCastCore

struct SettingsView: View {
    @ObservedObject private var settings = SettingsStore.shared
    @State private var launchError: String?
    @State private var fontCacheSummary = FontCache.summary
    @State private var refreshingFontCatalog = false
    @State private var fontCacheMessage: String?
    @State private var quickCastFonts: [QuickCastFontInstallation] = []

    var body: some View {
        ScrollView {
            Form {
                Section("Appearance") {
                    Picker("Theme", selection: $settings.theme) {
                        ForEach(AppTheme.allCases, id: \.self) { theme in
                            Text(theme.displayName).tag(theme)
                        }
                    }
                    .onChange(of: settings.theme) { _, theme in
                        apply(theme)
                    }

                    Picker("Ring style", selection: $settings.ringStyle) {
                        ForEach(RingVisualStyle.allCases, id: \.self) { style in
                            Text(style.displayName).tag(style)
                        }
                    }

                    ColorPicker("Accent color", selection: accentBinding, supportsOpacity: false)
                }

                Section("Behavior") {
                    Picker("Language", selection: $settings.uiLanguage) {
                        ForEach(UILanguage.allCases, id: \.rawValue) { language in
                            Text(language.displayName).tag(language.rawValue)
                        }
                    }
                    Toggle("Reveal converted files in Finder", isOn: $settings.revealOnConvert)
                    Toggle("Launch at login", isOn: launchAtLoginBinding)
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Save converted files to")
                            Text(settings.outputFolderPath.isEmpty ? "Same folder as the original" : settings.outputFolderPath)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        Button("Choose…") { chooseOutputFolder() }
                        if !settings.outputFolderPath.isEmpty {
                            Button("Reset") { settings.outputFolderPath = "" }
                        }
                    }
                    Picker("Global Quick Tools shortcut", selection: $settings.hotKey) {
                        ForEach(HotKeyPreset.allCases, id: \.self) { preset in
                            Text(preset.displayName).tag(preset)
                        }
                    }
                    if let launchError {
                        Text(launchError)
                            .font(.caption)
                            .foregroundStyle(.orange)
                    }
                }

                Section("Ring Actions") {
                    ForEach(actionGroups, id: \.name) { group in
                        DisclosureGroup(group.name) {
                            ForEach(group.specs) { spec in
                                Toggle(spec.title, isOn: binding(for: spec.kind))
                            }
                        }
                    }
                    HStack {
                        Button("Enable all advertised actions") {
                            settings.enableAllAdvertisedActions()
                        }
                    }
                    Text("Disabled actions are hidden from their ring. Unavailable engines (FFmpeg, LibreOffice, Whisper) also hide the matching items.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                Section("Conversion Engine") {
                    HStack {
                        Text("LibreOffice (Office documents)")
                        Spacer()
                        Text(libreOfficeInstalled ? "Installed" : "Not installed")
                            .foregroundStyle(libreOfficeInstalled ? Color.green : Color.orange)
                    }
                    HStack {
                        Text("FFmpeg (audio / video codecs)")
                        Spacer()
                        Text(ffmpegInstalled ? "Installed" : "Not installed")
                            .foregroundStyle(ffmpegInstalled ? Color.green : Color.orange)
                    }
                    HStack {
                        Text("qpdf (optional PDF unlock)")
                        Spacer()
                        Text(qpdfInstalled ? "Installed" : "Not installed")
                            .foregroundStyle(qpdfInstalled ? Color.green : Color.orange)
                    }
                    if !qpdfInstalled {
                        Text("PDFKit unlocks most passwords. qpdf is only needed when a file stays encrypted after unlock: brew install qpdf")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    if !libreOfficeInstalled {
                        Text("DOCX/XLSX/PPTX → PDF and other Office conversions need LibreOffice to preserve layout.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Button("Get LibreOffice…") {
                            if let url = URL(string: "https://www.libreoffice.org/download/") {
                                NSWorkspace.shared.open(url)
                            }
                        }
                    } else {
                        Text("Office conversions use LibreOffice headless to preserve tables, images, columns and shapes.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }

                Section("Fonts") {
                    Text("Before a document conversion, QuickCast detects every font and style used by the document, checks local system/user/application fonts, extracts embedded fonts when their embedding flags permit it, and shows a dialog if fonts or styles are missing. You can install original open-source fonts from verified sources (Google Fonts and Fontsource), use locally available alternatives after explicit confirmation, or continue without replacement.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Text("Only fonts with verified OFL, Apache or UFL distribution terms are offered for installation. Proprietary fonts are never downloaded from unofficial sources and are never installed or bundled without permission.")
                        .font(.caption)
                        .foregroundStyle(.secondary)

                    Divider()

                    HStack(alignment: .firstTextBaseline) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Local font catalog")
                            Text(fontCatalogStatusText)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        Button(refreshingFontCatalog ? "Refreshing…" : "Refresh Catalog") {
                            refreshFontCatalog()
                        }
                        .disabled(refreshingFontCatalog)
                    }
                    Text("Discovery covers macOS system fonts, user-installed fonts, fonts inside installed applications (including Microsoft Office and LibreOffice), document-embedded fonts and QuickCast's font cache. Catalog metadata is stored locally so matching and offline conversions do not need the network.")
                        .font(.caption)
                        .foregroundStyle(.secondary)

                    HStack {
                        Text("Remembered alternatives")
                        Spacer()
                        Text("\(fontCacheSummary.acceptedSubstitutionCount)")
                            .foregroundStyle(.secondary)
                        Button("Reset") {
                            FontManager.resetRememberedSubstitutions()
                            fontCacheSummary = FontCache.summary
                            fontCacheMessage = "Remembered alternatives cleared."
                        }
                        .disabled(fontCacheSummary.acceptedSubstitutionCount == 0)
                    }
                    Text("Alternatives you explicitly confirmed are remembered locally so the same missing fonts do not prompt again. Continue Without Replacement and font installation are never remembered as an automatic substitution. Reset the list to review every missing font again.")
                        .font(.caption)
                        .foregroundStyle(.secondary)

                    Divider()

                    HStack(alignment: .firstTextBaseline) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Fonts installed by QuickCast")
                            Text(quickCastFonts.isEmpty ? "None" : "\(quickCastFonts.count) family\(quickCastFonts.count == 1 ? "" : "ies")")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                    }
                    if !quickCastFonts.isEmpty {
                        ForEach(quickCastFonts) { record in
                            HStack(alignment: .firstTextBaseline) {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(record.family)
                                    Text(quickCastFontDetail(record))
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                                Spacer()
                                Button("Remove") {
                                    removeQuickCastFont(record.family)
                                }
                            }
                        }
                    }
                    Text("Remove deletes only the font files QuickCast installed into ~/Library/Fonts; system, bundled and user-installed fonts are never touched. Verified downloads remain in QuickCast's local cache so they can be reinstalled offline.")
                        .font(.caption)
                        .foregroundStyle(.secondary)

                    if let fontCacheMessage {
                        Text(fontCacheMessage)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }

                Section("Transcription") {
                    Picker("Language", selection: $settings.transcriptionLanguage) {
                        Text("Auto-detect").tag("auto")
                        Text("English").tag("en")
                        Text("Русский").tag("ru")
                        Text("Deutsch").tag("de")
                        Text("Français").tag("fr")
                        Text("Español").tag("es")
                        Text("Italiano").tag("it")
                        Text("Português").tag("pt")
                        Text("Українська").tag("uk")
                        Text("日本語").tag("ja")
                        Text("中文").tag("zh")
                    }
                    HStack {
                        Text("Whisper.cpp (local speech)")
                        Spacer()
                        Text(whisperInstalled ? "Installed" : "Not installed")
                            .foregroundStyle(whisperInstalled ? Color.green : Color.orange)
                    }
                    if !whisperInstalled {
                        Text("Install it with: brew install whisper-cpp")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    } else if !SpeechTranscriptionService.isReady {
                        Text("The base model is downloaded automatically on first use.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }

                Section("Media Conversion") {
                    Picker("Video codec", selection: $settings.videoCodec) {
                        Text("Auto").tag("auto")
                        Text("H.264").tag("h264")
                        Text("HEVC").tag("hevc")
                        Text("VP9 (MKV)").tag("vp9")
                    }
                    Stepper(value: $settings.videoBitrateKbps, in: 0...100000, step: 500) {
                        Text("Video bitrate: \(settings.videoBitrateKbps == 0 ? "Auto" : "\(settings.videoBitrateKbps) kbps")")
                    }
                    Picker("Max resolution", selection: $settings.videoMaxHeight) {
                        Text("Original").tag(0)
                        Text("2160p (4K)").tag(2160)
                        Text("1440p").tag(1440)
                        Text("1080p").tag(1080)
                        Text("720p").tag(720)
                        Text("480p").tag(480)
                    }
                    Picker("Audio codec", selection: $settings.audioCodec) {
                        Text("Auto").tag("auto")
                        Text("AAC").tag("aac")
                        Text("MP3").tag("mp3")
                        Text("Opus").tag("opus")
                        Text("Vorbis").tag("vorbis")
                        Text("FLAC").tag("flac")
                        Text("PCM").tag("pcm")
                    }
                    Stepper(value: $settings.audioBitrateKbps, in: 32...512, step: 32) {
                        Text("Audio bitrate: \(settings.audioBitrateKbps) kbps")
                    }
                    Picker("Sample rate", selection: $settings.audioSampleRate) {
                        Text("Original").tag(0)
                        Text("48 kHz").tag(48000)
                        Text("44.1 kHz").tag(44100)
                    }
                    Text("Applied to FFmpeg conversions and audio extraction. Bitrate is ignored for lossless PCM/FLAC targets.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                Section("Permissions") {
                    HStack {
                        Text("Accessibility (Option-drag detection)")
                        Spacer()
                        Text(PermissionManager.isTrusted ? "Granted" : "Required")
                            .foregroundStyle(PermissionManager.isTrusted ? Color.green : Color.orange)
                    }
                    Button("Grant Access") {
                        PermissionManager.requestAllNow()
                    }
                    Text("Desktop / Documents / Downloads access is requested when files are processed there.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Button("Open Accessibility Settings") {
                        PermissionManager.openAccessibilitySettings()
                    }
                    Button("Open Full Disk Access Settings") {
                        PermissionManager.openFullDiskAccessSettings()
                    }
                }

                Section("About") {
                    LabeledContent("Version", value: "0.3.0")
                    Text("All processing happens locally on your Mac. Nothing is ever uploaded.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .formStyle(.grouped)
        }
        .frame(width: 470, height: 620)
        .onAppear {
            fontCacheSummary = FontCache.summary
            quickCastFonts = FontManager.quickCastInstalledFonts()
        }
    }

    // MARK: - Font cache

    private var fontCatalogStatusText: String {
        let summary = fontCacheSummary
        guard summary.faceCount > 0 else { return "Not built yet — it is created on the first document conversion." }
        let formatter = DateFormatter()
        formatter.dateStyle = .medium
        formatter.timeStyle = .short
        var text = "\(summary.familyCount) families · \(summary.faceCount) faces"
        if let updated = summary.catalogUpdatedAt {
            text += " · updated \(formatter.string(from: updated))"
        }
        if summary.downloadedFamilyCount > 0 {
            text += " · \(summary.downloadedFamilyCount) downloaded by QuickCast"
        }
        return text
    }

    private func refreshFontCatalog() {
        guard !refreshingFontCatalog else { return }
        refreshingFontCatalog = true
        fontCacheMessage = nil
        Task.detached(priority: .userInitiated) {
            let snapshot = FontCatalog.refresh(clearAvailabilityCache: true)
            let familyCount = Set(snapshot.faces.map { $0.family.lowercased() }).count
            await MainActor.run {
                FontManager.invalidateAvailableFamiliesCache()
                fontCacheSummary = FontCache.summary
                quickCastFonts = FontManager.quickCastInstalledFonts()
                refreshingFontCatalog = false
                fontCacheMessage = "Font catalog refreshed: \(familyCount) families discovered locally; cached source availability was cleared so it will be re-verified."
            }
        }
    }

    private func quickCastFontDetail(_ record: QuickCastFontInstallation) -> String {
        var parts: [String] = []
        if let source = record.sourceName, !source.isEmpty { parts.append(source) }
        if let license = record.licenseName, !license.isEmpty { parts.append(license) }
        let formatter = DateFormatter()
        formatter.dateStyle = .medium
        parts.append("installed \(formatter.string(from: record.installedAt))")
        return parts.joined(separator: " · ")
    }

    private func removeQuickCastFont(_ family: String) {
        do {
            let removed = try FontManager.removeInstalledFont(family: family)
            quickCastFonts = FontManager.quickCastInstalledFonts()
            fontCacheSummary = FontCache.summary
            fontCacheMessage = "Removed \(removed.count) QuickCast-installed file\(removed.count == 1 ? "" : "s") for \(family)."
        } catch {
            fontCacheMessage = "Could not remove \(family): \(error.localizedDescription)"
        }
    }

    // MARK: - Ring action groups

    private var libreOfficeInstalled: Bool {
        DocumentConversionService.locateLibreOffice() != nil
    }

    private var ffmpegInstalled: Bool {
        FFmpegSupport.isAvailable
    }

    private var qpdfInstalled: Bool {
        ["/opt/homebrew/bin/qpdf", "/usr/local/bin/qpdf", "/usr/bin/qpdf"]
            .contains { FileManager.default.isExecutableFile(atPath: $0) }
    }

    private func chooseOutputFolder() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        panel.canCreateDirectories = true
        panel.prompt = "Choose"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        settings.outputFolderPath = url.path
    }

    private var whisperInstalled: Bool {
        SpeechTranscriptionService.isAvailable
    }

    private var actionGroups: [(name: String, specs: [ActionSpec])] {
        [
            ("All files", ActionCatalog.all.filter { $0.scope == .everyFile }),
            ("File ring", ActionCatalog.all.filter { $0.scope == .genericFile }),
            ("Image ring", ActionCatalog.all.filter { $0.scope == .file(.image) }),
            ("PDF ring", ActionCatalog.all.filter { $0.scope == .file(.pdf) }),
            ("Video ring", ActionCatalog.all.filter { $0.scope == .file(.video) }),
            ("Audio ring", ActionCatalog.all.filter { $0.scope == .file(.audio) }),
            ("Quick Tools", ActionCatalog.quickToolsSpecs),
        ]
    }

    private func binding(for kind: ActionKind) -> Binding<Bool> {
        Binding(
            get: { settings.isEnabled(kind) },
            set: { enabled in settings.setEnabled(kind, enabled) }
        )
    }

    // MARK: - Bindings

    private var accentBinding: Binding<Color> {
        Binding<Color>(
            get: { Color(hex: settings.accentColorHex) },
            set: { newValue in
                if let rgb = NSColor(newValue).usingColorSpace(.sRGB) {
                    settings.accentColorHex = Self.hexString(rgb)
                }
            }
        )
    }

    private var launchAtLoginBinding: Binding<Bool> {
        Binding<Bool>(
            get: { settings.launchAtLogin },
            set: { newValue in
                do {
                    if newValue {
                        try SMAppService.mainApp.register()
                    } else {
                        try SMAppService.mainApp.unregister()
                    }
                    settings.launchAtLogin = newValue
                    launchError = nil
                } catch {
                    launchError = "Launch at login requires the signed app bundle."
                    settings.launchAtLogin = false
                }
            }
        )
    }

    // MARK: - Helpers

    private func apply(_ theme: AppTheme) {
        switch theme {
        case .system: NSApp.appearance = nil
        case .light: NSApp.appearance = NSAppearance(named: .aqua)
        case .dark: NSApp.appearance = NSAppearance(named: .darkAqua)
        }
    }

    private static func hexString(_ color: NSColor) -> String {
        let r = Int(round(color.redComponent * 255))
        let g = Int(round(color.greenComponent * 255))
        let b = Int(round(color.blueComponent * 255))
        return String(format: "#%02X%02X%02X", r, g, b)
    }
}
