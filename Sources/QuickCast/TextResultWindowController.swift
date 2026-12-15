import AppKit
import UniformTypeIdentifiers

/// Non-modal result window for Extract Text / PDF text actions. It displays the
/// extracted text, its engine/warnings, and lets the user copy or save it as TXT.
@MainActor
final class TextResultWindowController: NSWindowController, NSWindowDelegate {
    private let text: String
    private var outputs: [URL]
    private let defaultFileName: String
    private let sourceDirectory: URL
    private let detailsLabel = NSTextField(wrappingLabelWithString: "")
    private var copyButton: NSButton!
    private var saveButton: NSButton!
    private var revealButton: NSButton!
    var onClose: (() -> Void)?

    init(title: String, details: String, text: String, outputs: [URL],
         defaultFileName: String, sourceDirectory: URL) {
        self.text = text
        self.outputs = outputs
        self.defaultFileName = defaultFileName
        self.sourceDirectory = sourceDirectory
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 720, height: 560),
            styleMask: [.titled, .closable, .resizable, .miniaturizable],
            backing: .buffered,
            defer: false
        )
        window.title = title
        window.minSize = NSSize(width: 480, height: 360)
        window.isReleasedWhenClosed = false
        super.init(window: window)
        window.delegate = self

        let root = NSView()
        window.contentView = root

        let titleLabel = NSTextField(labelWithString: title)
        titleLabel.font = .systemFont(ofSize: 15, weight: .semibold)
        titleLabel.translatesAutoresizingMaskIntoConstraints = false
        root.addSubview(titleLabel)

        detailsLabel.stringValue = details
        detailsLabel.font = .systemFont(ofSize: 11)
        detailsLabel.textColor = .secondaryLabelColor
        detailsLabel.maximumNumberOfLines = 6
        detailsLabel.lineBreakMode = .byTruncatingTail
        detailsLabel.translatesAutoresizingMaskIntoConstraints = false
        root.addSubview(detailsLabel)

        let scroll = NSTextView.scrollableTextView()
        scroll.translatesAutoresizingMaskIntoConstraints = false
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.borderType = .bezelBorder
        scroll.drawsBackground = true
        scroll.backgroundColor = .textBackgroundColor
        if let textView = scroll.documentView as? NSTextView {
            textView.isEditable = false
            textView.isSelectable = true
            textView.drawsBackground = false
            textView.textContainerInset = NSSize(width: 10, height: 8)
            textView.isVerticallyResizable = true
            textView.isHorizontallyResizable = false
            textView.autoresizingMask = [.width]
            textView.textContainer?.widthTracksTextView = true
            textView.textContainer?.containerSize = NSSize(width: 0, height: CGFloat.greatestFiniteMagnitude)
            textView.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
            textView.font = NSFont.monospacedSystemFont(ofSize: 12, weight: .regular)
            textView.string = text
        }
        root.addSubview(scroll)

        copyButton = makeButton("Copy Text", action: #selector(copyClicked))
        saveButton = makeButton("Save TXT…", action: #selector(saveClicked))
        revealButton = makeButton("Reveal in Finder", action: #selector(revealClicked))
        revealButton.isEnabled = !outputs.isEmpty
        let closeButton = makeButton("Close", action: #selector(closeClicked))
        closeButton.keyEquivalent = "\r"

        let spacer = NSView()
        spacer.translatesAutoresizingMaskIntoConstraints = false
        spacer.setContentHuggingPriority(.defaultLow, for: .horizontal)
        let row = NSStackView(views: [copyButton, saveButton, revealButton, spacer, closeButton])
        row.orientation = .horizontal
        row.alignment = .centerY
        row.spacing = 8
        row.translatesAutoresizingMaskIntoConstraints = false
        root.addSubview(row)

        NSLayoutConstraint.activate([
            titleLabel.topAnchor.constraint(equalTo: root.topAnchor, constant: 14),
            titleLabel.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 16),
            titleLabel.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -16),

            detailsLabel.topAnchor.constraint(equalTo: titleLabel.bottomAnchor, constant: 4),
            detailsLabel.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 16),
            detailsLabel.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -16),

            scroll.topAnchor.constraint(equalTo: detailsLabel.bottomAnchor, constant: 10),
            scroll.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 16),
            scroll.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -16),
            scroll.bottomAnchor.constraint(equalTo: row.topAnchor, constant: -10),

            row.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 16),
            row.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -16),
            row.bottomAnchor.constraint(equalTo: root.bottomAnchor, constant: -14),
        ])
        window.initialFirstResponder = scroll
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    private func makeButton(_ title: String, action: Selector) -> NSButton {
        let button = NSButton(title: title, target: self, action: action)
        button.bezelStyle = .rounded
        button.translatesAutoresizingMaskIntoConstraints = false
        return button
    }

    func show() {
        NSApp.setActivationPolicy(.regular)
        showWindow(nil)
        window?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    @objc private func copyClicked() {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
        copyButton.title = "Copied"
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) { [weak self] in
            self?.copyButton.title = "Copy Text"
        }
    }

    @objc private func saveClicked() {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.plainText]
        panel.nameFieldStringValue = defaultFileName
        panel.directoryURL = sourceDirectory
        panel.canCreateDirectories = true
        NSApp.activate(ignoringOtherApps: true)
        guard panel.runModal() == .OK, let destination = panel.url else { return }
        do {
            try text.write(to: destination, atomically: true, encoding: .utf8)
            if !outputs.contains(destination) { outputs.append(destination) }
            revealButton.isEnabled = true
            detailsLabel.stringValue = updatedDetails(savedTo: destination)
        } catch {
            let alert = NSAlert()
            alert.messageText = "Could not save text"
            alert.informativeText = error.localizedDescription
            alert.runModal()
        }
    }

    private func updatedDetails(savedTo destination: URL) -> String {
        var lines = detailsLabel.stringValue.components(separatedBy: "\n").filter { !$0.hasPrefix("Saved:") }
        lines.insert("Saved: \(destination.path)", at: 0)
        return lines.joined(separator: "\n")
    }

    @objc private func revealClicked() {
        guard !outputs.isEmpty else { return }
        NSWorkspace.shared.activateFileViewerSelecting(outputs)
    }

    @objc private func closeClicked() {
        window?.performClose(nil)
    }

    func windowWillClose(_ notification: Notification) {
        onClose?()
        let otherVisible = NSApp.windows.contains { window in
            window !== self.window && window.isVisible && window.styleMask.contains(.titled)
        }
        if !otherVisible { NSApp.setActivationPolicy(.accessory) }
    }
}
