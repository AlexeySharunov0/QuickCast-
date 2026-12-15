import AppKit
import SwiftUI
import ServiceManagement
import QuickCastCore

struct SettingsView: View {
    @ObservedObject private var settings = SettingsStore.shared
    @State private var launchError: String?

    var body: some View {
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
                if let launchError {
                    Text(launchError)
                        .font(.caption)
                        .foregroundStyle(.orange)
                }
            }

            Section("Permissions") {
                HStack {
                    Text("Accessibility (Option-drag detection)")
                    Spacer()
                    Text(PermissionManager.isTrusted ? "Granted" : "Required")
                        .foregroundStyle(PermissionManager.isTrusted ? Color.green : Color.orange)
                }
                Button("Open Accessibility Settings") {
                    PermissionManager.openAccessibilitySettings()
                }
            }

            Section("About") {
                LabeledContent("Version", value: "0.1.0")
                Text("All processing happens locally on your Mac. Nothing is ever uploaded.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .frame(width: 460, height: 540)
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
