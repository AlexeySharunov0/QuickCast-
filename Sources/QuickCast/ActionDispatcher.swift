import AppKit
import QuickCastCore

/// Executes ``ActionKind`` values against a set of files (or with no files, for the
/// Quick Tools ring). Every action here has a real, local implementation.
@MainActor
final class ActionDispatcher {
    private let keepAwake = KeepAwakeController()
    private let toast = ToastController()

    func perform(_ action: ActionKind, files: [URL]) async {
        do {
            switch action {
            case .copyPath:
                copyPaths(files)
            case .revealInFinder:
                NSWorkspace.shared.activateFileViewerSelecting(files)
            case .openFile:
                for file in files { NSWorkspace.shared.open(file) }
            case .showInfo:
                showInfo(files: files)
            case .convertToPNG:
                try await convertAll(files, to: .png)
            case .convertToJPEG:
                try await convertAll(files, to: .jpeg)
            case .keepAwake:
                keepAwake.toggle()
                toast.show(keepAwake.isActive ? "Keep Awake: On" : "Keep Awake: Off")
            case .pickColor:
                pickColor()
            case .toggleDarkMode:
                try SystemActions.toggleDarkMode()
                toast.show("Appearance toggled")
            case .lockScreen:
                try SystemActions.lockScreen()
            case .screenshot:
                try SystemActions.captureScreenshotToClipboard()
                toast.show("Screenshot copied to clipboard")
            }
        } catch {
            toast.show("Error: \(error.localizedDescription)")
        }
    }

    // MARK: - File actions

    private func copyPaths(_ files: [URL]) {
        let text = files.map(\.path).joined(separator: "\n")
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
        toast.show(files.count == 1 ? "Copied path" : "Copied \(files.count) paths")
    }

    private func showInfo(files: [URL]) {
        let summaries = files.map { FileMetadataService.info(for: $0).summary }.joined(separator: "\n\n")
        let alert = NSAlert()
        alert.messageText = files.count == 1 ? files[0].lastPathComponent : "\(files.count) files"
        alert.informativeText = summaries
        alert.alertStyle = .informational
        alert.addButton(withTitle: "OK")
        if files.count == 1 {
            alert.addButton(withTitle: "Show in Finder")
        }
        NSApp.activate(ignoringOtherApps: true)
        if alert.runModal() == .alertSecondButtonReturn, let file = files.first {
            NSWorkspace.shared.activateFileViewerSelecting([file])
        }
    }

    // MARK: - Image actions

    private func convertAll(_ files: [URL], to format: OutputImageFormat) async throws {
        let outputs = try await withThrowingTaskGroup(of: URL.self, returning: [URL].self) { group in
            for file in files {
                group.addTask {
                    try await Task.detached(priority: .userInitiated) {
                        try ImageConversionService.convert(file, to: format)
                    }.value
                }
            }
            var results: [URL] = []
            for try await url in group { results.append(url) }
            return results
        }
        if SettingsStore.shared.revealOnConvert {
            NSWorkspace.shared.activateFileViewerSelecting(outputs)
        }
        toast.show(outputs.count == 1
            ? "Saved \(outputs[0].lastPathComponent)"
            : "Converted \(outputs.count) images")
    }

    // MARK: - Quick Tools

    private func pickColor() {
        let sampler = NSColorSampler()
        sampler.show { [weak self] color in
            MainActor.assumeIsolated {
                guard let color else { return }
                let hex = SystemActions.hexString(for: color)
                let rgb = SystemActions.rgbString(for: color)
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString("\(hex)\nRGB: \(rgb)", forType: .string)
                self?.toast.show(hex)
            }
        }
    }
}
