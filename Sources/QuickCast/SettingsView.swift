import AppKit
import SwiftUI
import ServiceManagement
import QuickCastCore

struct SettingsView: View {
    @ObservedObject private var settings = SettingsStore.shared
    @State private var launchError: String?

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
                    Toggle("Reveal converted files in Finder", isOn: $settings.revealOnConvert)
                    Toggle("Launch at login", isOn: launchAtLoginBinding)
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
                    Text("Disabled actions are hidden from their ring.")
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

                Section("Permissions") {
                    HStack {
                        Text("Accessibility (Option-drag detection)")
                        Spacer()
                        Text(PermissionManager.isTrusted ? "Granted" : "Required")
                            .foregroundStyle(PermissionManager.isTrusted ? Color.green : Color.orange)
                    }
                    HStack {
                        Text("Screen Recording (Screenshot)")
                        Spacer()
                        Text(PermissionManager.screenRecordingGranted ? "Granted" : "Optional")
                            .foregroundStyle(PermissionManager.screenRecordingGranted ? Color.green : Color.orange)
                    }
                    Button("Grant All Access") {
                        PermissionManager.requestAllNow()
                    }
                    Text("First-run prompts also request Automation (Dark/Light, Lock, Mute, Mission Control) and Desktop/Documents/Downloads access.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Button("Open Accessibility Settings") {
                        PermissionManager.openAccessibilitySettings()
                    }
                    Button("Open Screen Recording Settings") {
                        PermissionManager.openScreenRecordingSettings()
                    }
                    Button("Open Full Disk Access Settings") {
                        PermissionManager.openFullDiskAccessSettings()
                    }
                }

                Section("About") {
                    LabeledContent("Version", value: "0.2.0")
                    Text("All processing happens locally on your Mac. Nothing is ever uploaded.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .formStyle(.grouped)
        }
        .frame(width: 470, height: 620)
    }

    // MARK: - Ring action groups

    private var libreOfficeInstalled: Bool {
        DocumentConversionService.locateLibreOffice() != nil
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
