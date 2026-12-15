import AppKit

public enum FontWarningDecision: Sendable {
    case proceed
    case cancelled
}

/// Geometry for the font warning dialog. Kept pure so it can be verified against many
/// screen sizes: the window must stay inside the visible screen frame.
public enum FontWarningLayout {
    public static let preferredWidth: CGFloat = 560
    public static let minimumWidth: CGFloat = 520
    public static let maximumWidth: CGFloat = 600
    public static let minimumHeight: CGFloat = 320
    public static let maximumHeight: CGFloat = 540
    public static let screenMargin: CGFloat = 24

    public static func windowFrame(issueCount: Int, visibleFrame: CGRect) -> CGRect {
        guard visibleFrame.width > 0, visibleFrame.height > 0 else {
            return CGRect(x: 0, y: 0, width: preferredWidth, height: minimumHeight)
        }
        let margin = min(screenMargin, min(visibleFrame.width, visibleFrame.height) / 8)
        let availableWidth = max(200, visibleFrame.width - margin * 2)
        let availableHeight = max(160, visibleFrame.height - margin * 2)

        var width = min(preferredWidth, availableWidth)
        if availableWidth >= minimumWidth {
            width = min(max(width, minimumWidth), min(maximumWidth, availableWidth))
        }

        let estimatedHeight = 270 + CGFloat(max(0, issueCount)) * 26
        var height = min(max(estimatedHeight, minimumHeight), maximumHeight)
        height = min(height, availableHeight)
        height = max(height, min(200, availableHeight))

        let x = min(max(visibleFrame.minX + margin, visibleFrame.midX - width / 2),
                    visibleFrame.maxX - margin - width)
        let y = min(max(visibleFrame.minY + margin, visibleFrame.midY - height / 2),
                    visibleFrame.maxY - margin - height)
        return CGRect(x: x.rounded(.down), y: y.rounded(.down),
                      width: width.rounded(.down), height: height.rounded(.down))
    }
}

/// Non-modal window used for the font warning. Escape (cancelOperation) dismisses it.
final class FontWarningWindow: NSWindow {
    var onEscape: (() -> Void)?

    override func cancelOperation(_ sender: Any?) {
        onEscape?()
    }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        if event.type == .keyDown, event.keyCode == 53 {
            onEscape?()
            return true
        }
        return super.performKeyEquivalent(with: event)
    }
}

/// Compact, scrollable missing-font dialog. It never uses a modal run loop: closing the
/// window always resolves the continuation and returns control to the caller.
@MainActor
final class FontWarningDialogController: NSObject, NSWindowDelegate {
    private(set) var report: FontPreflightReport
    private let installHandler: (FontPreflightReport) async throws -> FontInstallResult
    private let recheckHandler: () async throws -> FontPreflightReport

    private(set) var window: FontWarningWindow!
    private(set) var scrollView: NSScrollView!
    private(set) var textView: NSTextView!
    private(set) var summaryLabel: NSTextField!
    private(set) var spinner: NSProgressIndicator!
    private(set) var closeButton: NSButton!
    private(set) var reviewButton: NSButton!
    private(set) var installButton: NSButton!
    private(set) var retryButton: NSButton!
    private(set) var continueButton: NSButton!

    private var onDecision: ((FontWarningDecision) -> Void)?
    private var finished = false
    private var busy = false
    private var showingSubstitutions = false
    private var installAttempted = false
    private var statusMessage: String?
    private var substitutionsRange: NSRange?

    init(report: FontPreflightReport,
         install: @escaping (FontPreflightReport) async throws -> FontInstallResult,
         recheck: @escaping () async throws -> FontPreflightReport) {
        self.report = report
        self.installHandler = install
        self.recheckHandler = recheck
        super.init()
        buildWindow()
    }

    // MARK: - Construction

    private static func currentScreen() -> NSScreen? {
        let mouse = NSEvent.mouseLocation
        return NSScreen.screens.first(where: { NSMouseInRect(mouse, $0.frame, false) })
            ?? NSScreen.main
            ?? NSScreen.screens.first
    }

    private func updateWindowFrame() {
        let visible = Self.currentScreen()?.visibleFrame ?? CGRect(x: 0, y: 0, width: 1440, height: 900)
        let frame = FontWarningLayout.windowFrame(issueCount: report.issues.count, visibleFrame: visible)
        window.setFrame(frame, display: false)
    }

    private func buildWindow() {
        let visible = Self.currentScreen()?.visibleFrame ?? CGRect(x: 0, y: 0, width: 1440, height: 900)
        let frame = FontWarningLayout.windowFrame(issueCount: report.issues.count, visibleFrame: visible)
        let contentRect = CGRect(x: 0, y: 0, width: frame.width, height: max(120, frame.height - 28))
        let window = FontWarningWindow(contentRect: contentRect, styleMask: [.titled, .closable],
                                       backing: .buffered, defer: false)
        window.title = "Missing Fonts"
        window.isReleasedWhenClosed = false
        window.delegate = self
        window.level = .floating
        window.tabbingMode = .disallowed
        window.isMovableByWindowBackground = true
        window.onEscape = { [weak self] in self?.dismiss(.cancelled) }
        window.setFrame(frame, display: false)
        self.window = window

        let root = NSView(frame: NSRect(origin: .zero, size: contentRect.size))
        window.contentView = root

        let titleLabel = NSTextField(labelWithString: "Missing Fonts")
        titleLabel.font = .systemFont(ofSize: 15, weight: .semibold)
        titleLabel.translatesAutoresizingMaskIntoConstraints = false
        root.addSubview(titleLabel)

        let summary = NSTextField(labelWithString: "")
        summary.font = .systemFont(ofSize: 11)
        summary.textColor = .secondaryLabelColor
        summary.maximumNumberOfLines = 2
        summary.lineBreakMode = .byWordWrapping
        summary.translatesAutoresizingMaskIntoConstraints = false
        root.addSubview(summary)
        self.summaryLabel = summary

        let spinner = NSProgressIndicator()
        spinner.style = .spinning
        spinner.controlSize = .small
        spinner.isDisplayedWhenStopped = false
        spinner.translatesAutoresizingMaskIntoConstraints = false
        root.addSubview(spinner)
        self.spinner = spinner

        let scroll = NSTextView.scrollableTextView()
        scroll.translatesAutoresizingMaskIntoConstraints = false
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.borderType = .bezelBorder
        scroll.drawsBackground = true
        scroll.backgroundColor = .textBackgroundColor
        if let text = scroll.documentView as? NSTextView {
            textView = text
            text.isEditable = false
            text.isSelectable = true
            text.drawsBackground = false
            text.textContainerInset = NSSize(width: 10, height: 8)
            text.isVerticallyResizable = true
            text.isHorizontallyResizable = false
            text.autoresizingMask = [.width]
            text.textContainer?.widthTracksTextView = true
            text.textContainer?.containerSize = NSSize(width: 0, height: CGFloat.greatestFiniteMagnitude)
            text.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
            text.minSize = .zero
        }
        root.addSubview(scroll)
        self.scrollView = scroll

        closeButton = makeButton("Close", action: #selector(closeClicked))
        closeButton.keyEquivalent = "\u{1b}"
        reviewButton = makeButton("Review Substitutions", action: #selector(reviewClicked))
        installButton = makeButton("Install Available Fonts", action: #selector(installClicked))
        retryButton = makeButton("Retry Conversion", action: #selector(retryClicked))
        continueButton = makeButton("Continue with Available Fonts", action: #selector(continueClicked))
        continueButton.keyEquivalent = "\r"

        let topRow = NSStackView(views: [closeButton, reviewButton, spacer(), installButton])
        topRow.orientation = .horizontal
        topRow.alignment = .centerY
        topRow.spacing = 8
        topRow.distribution = .fill
        topRow.detachesHiddenViews = true
        topRow.translatesAutoresizingMaskIntoConstraints = false

        let bottomRow = NSStackView(views: [retryButton, spacer(), continueButton])
        bottomRow.orientation = .horizontal
        bottomRow.alignment = .centerY
        bottomRow.spacing = 8
        bottomRow.distribution = .fill
        bottomRow.translatesAutoresizingMaskIntoConstraints = false

        root.addSubview(topRow)
        root.addSubview(bottomRow)

        NSLayoutConstraint.activate([
            titleLabel.topAnchor.constraint(equalTo: root.topAnchor, constant: 14),
            titleLabel.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 16),
            spinner.centerYAnchor.constraint(equalTo: titleLabel.centerYAnchor),
            spinner.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -16),

            summary.topAnchor.constraint(equalTo: titleLabel.bottomAnchor, constant: 4),
            summary.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 16),
            summary.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -16),

            scroll.topAnchor.constraint(equalTo: summary.bottomAnchor, constant: 10),
            scroll.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 16),
            scroll.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -16),
            scroll.bottomAnchor.constraint(equalTo: topRow.topAnchor, constant: -10),

            topRow.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 16),
            topRow.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -16),
            topRow.bottomAnchor.constraint(equalTo: bottomRow.topAnchor, constant: -8),

            bottomRow.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 16),
            bottomRow.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -16),
            bottomRow.bottomAnchor.constraint(equalTo: root.bottomAnchor, constant: -14),
        ])

        refreshContent()
    }

    private func makeButton(_ title: String, action: Selector) -> NSButton {
        let button = NSButton(title: title, target: self, action: action)
        button.bezelStyle = .rounded
        button.translatesAutoresizingMaskIntoConstraints = false
        return button
    }

    private func spacer() -> NSView {
        let view = NSView()
        view.translatesAutoresizingMaskIntoConstraints = false
        view.setContentHuggingPriority(.defaultLow, for: .horizontal)
        view.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        return view
    }

    // MARK: - Presentation

    func show(_ completion: @escaping (FontWarningDecision) -> Void) {
        onDecision = completion
        updateWindowFrame()
        refreshContent()
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        window.contentView?.layoutSubtreeIfNeeded()
        refreshContentLayout()
    }

    private func dismiss(_ decision: FontWarningDecision) {
        guard !finished else { return }
        finished = true
        window?.orderOut(nil)
        if let window, window.isVisible == false {
            window.close()
        }
        let completion = onDecision
        onDecision = nil
        completion?(decision)
    }

    // MARK: - NSWindowDelegate

    func windowShouldClose(_ sender: NSWindow) -> Bool {
        if !finished {
            finished = true
            let completion = onDecision
            onDecision = nil
            completion?(.cancelled)
        }
        return true
    }

    func windowWillClose(_ notification: Notification) {
        if !finished {
            finished = true
            let completion = onDecision
            onDecision = nil
            completion?(.cancelled)
        }
    }

    func windowDidResize(_ notification: Notification) {
        refreshContentLayout()
    }

    // MARK: - Actions

    @objc private func closeClicked() {
        dismiss(.cancelled)
    }

    @objc private func continueClicked() {
        guard !busy else { return }
        dismiss(.proceed)
    }

    @objc private func reviewClicked() {
        guard !busy else { return }
        showingSubstitutions.toggle()
        refreshContent()
        if showingSubstitutions, let range = substitutionsRange {
            textView.scrollRangeToVisible(range)
        }
    }

    @objc private func installClicked() {
        guard !busy, !report.installableIssues.isEmpty else { return }
        busy = true
        statusMessage = nil
        refreshContent()

        let current = report
        Task { [weak self] in
            guard let self else { return }
            var result: FontInstallResult?
            var failure: String?
            do {
                result = try await self.installHandler(current)
            } catch {
                failure = error.localizedDescription
            }
            var updated: FontPreflightReport?
            do {
                updated = try await self.recheckHandler()
            } catch {
                if failure == nil { failure = error.localizedDescription }
            }
            guard !self.finished else { return }
            self.busy = false
            self.installAttempted = true
            if let updated { self.report = updated }
            self.statusMessage = self.installStatus(result: result, failure: failure, report: self.report)
            self.refreshContent()
        }
    }

    @objc private func retryClicked() {
        guard !busy else { return }
        busy = true
        refreshContent()

        Task { [weak self] in
            guard let self else { return }
            var updated: FontPreflightReport?
            var failure: String?
            do {
                updated = try await self.recheckHandler()
            } catch {
                failure = error.localizedDescription
            }
            guard !self.finished else { return }
            self.busy = false
            if let updated { self.report = updated }
            if let failure {
                self.statusMessage = "Could not re-check fonts: \(failure)"
                self.refreshContent()
                return
            }
            if self.report.installableIssues.isEmpty {
                self.dismiss(.proceed)
            } else {
                let names = self.report.installableIssues.map(\.name).joined(separator: ", ")
                self.statusMessage = "Some fonts are still installable: \(names). Install them first, or choose Continue with Available Fonts."
                self.refreshContent()
            }
        }
    }

    private func installStatus(result: FontInstallResult?, failure: String?, report: FontPreflightReport) -> String {
        var lines: [String] = []
        if let result {
            if !result.installedFamilies.isEmpty {
                lines.append("Installed: \(result.installedFamilies.joined(separator: ", ")).")
            }
            for (family, error) in result.failed.sorted(by: { $0.key < $1.key }) {
                lines.append("Could not install \(family): \(error)")
            }
        }
        if let failure {
            lines.append("Font installation failed: \(failure)")
        }
        if report.issues.isEmpty {
            lines.append("All missing fonts are now available. Press Retry Conversion to continue, or Continue with Available Fonts.")
        } else if report.installableIssues.isEmpty {
            lines.append("No more installable fonts remain. Press Retry Conversion to continue, or Continue with Available Fonts.")
        }
        return lines.joined(separator: "\n")
    }

    // MARK: - Content

    private func summaryText() -> String {
        let documents = report.documentNames.count == 1
            ? (report.documentNames.first ?? "Document")
            : "\(report.documentNames.count) documents"
        if report.issues.isEmpty {
            return "All fonts used by \(documents) are available."
        }
        let installable = report.installableFamilies.count
        let unavailable = report.unavailableIssues.count
        var text = "\(documents): \(report.issues.count) missing font\(report.issues.count == 1 ? "" : "s")"
        text += " · \(installable) can be installed · \(unavailable) cannot be obtained legally"
        if !report.acceptedIssues.isEmpty {
            text += " · \(report.acceptedIssues.count) previously accepted"
        }
        if !report.embedded.isEmpty {
            text += " · \(report.embedded.count) embedded"
        }
        if !report.embeddedRestricted.isEmpty {
            text += " · \(report.embeddedRestricted.count) restricted embedded"
        }
        return text
    }

    private func refreshContent() {
        summaryLabel?.stringValue = summaryText()
        installButton?.isHidden = report.installableIssues.isEmpty
        let installCount = report.installableFamilies.count
        installButton?.title = installCount > 1 ? "Install Available Fonts (\(installCount))" : "Install Available Fonts"
        reviewButton?.title = showingSubstitutions ? "Hide Substitutions" : "Review Substitutions"
        installButton?.isEnabled = !busy && !report.installableIssues.isEmpty
        retryButton?.isEnabled = !busy
        continueButton?.isEnabled = !busy
        reviewButton?.isEnabled = !busy
        closeButton?.isEnabled = true
        spinner?.isHidden = !busy
        if busy { spinner?.startAnimation(nil) } else { spinner?.stopAnimation(nil) }

        let content = buildContent()
        textView?.textStorage?.setAttributedString(content)
        refreshContentLayout()
    }

    private func refreshContentLayout() {
        guard let window, let scrollView, let textView,
              let container = textView.textContainer, let layoutManager = textView.layoutManager else { return }
        window.contentView?.layoutSubtreeIfNeeded()
        let width = max(120, scrollView.contentSize.width)
        textView.frame = NSRect(x: 0, y: 0, width: width, height: 100)
        layoutManager.ensureLayout(for: container)
        let used = layoutManager.usedRect(for: container).height
        let height = max(used + textView.textContainerInset.height * 2, scrollView.contentSize.height)
        textView.frame = NSRect(x: 0, y: 0, width: width, height: height)
    }

    private func buildContent() -> NSAttributedString {
        let output = NSMutableAttributedString()
        let bodyFont = NSFont.systemFont(ofSize: 12)
        let smallFont = NSFont.systemFont(ofSize: 11)
        let headingFont = NSFont.systemFont(ofSize: 12, weight: .semibold)
        let nameFont = NSFont.systemFont(ofSize: 12, weight: .semibold)
        let bodyStyle = NSMutableParagraphStyle()
        bodyStyle.paragraphSpacing = 4
        bodyStyle.lineSpacing = 1
        let bulletStyle = NSMutableParagraphStyle()
        bulletStyle.paragraphSpacing = 2
        bulletStyle.headIndent = 12
        bulletStyle.firstLineHeadIndent = 0
        bulletStyle.lineSpacing = 1

        func add(_ text: String, _ font: NSFont, _ style: NSParagraphStyle, _ color: NSColor = .labelColor) {
            output.append(NSAttributedString(string: text, attributes: [
                .font: font, .foregroundColor: color, .paragraphStyle: style,
            ]))
        }
        func heading(_ text: String) {
            add("\n\(text)\n", headingFont, bodyStyle)
        }

        heading("Summary")
        let docs = report.documentNames.isEmpty ? "the document" : report.documentNames.joined(separator: ", ")
        add("\(report.referenced.count) fonts referenced by \(docs). \(report.installed.count) installed, \(report.embedded.count) embedded, \(report.issues.count) missing.\n", bodyFont, bodyStyle)

        if !report.embedded.isEmpty {
            heading("Embedded fonts (used from the document)")
            add(report.embedded.joined(separator: ", ") + "\n", smallFont, bodyStyle, .secondaryLabelColor)
        }

        if !report.embeddedRestricted.isEmpty {
            heading("Embedded fonts with restricted permissions (not used)")
            add(report.embeddedRestricted.joined(separator: ", ") + "\n", smallFont, bodyStyle, .secondaryLabelColor)
            add("The embedded copies have OS/2 flags that do not permit rendering them for this conversion. They are left untouched and reported below with a legal substitute.\n", smallFont, bodyStyle, .secondaryLabelColor)
        }

        if !report.acceptedIssues.isEmpty {
            heading("Previously accepted substitutions (\(report.acceptedIssues.count))")
            for issue in report.acceptedIssues {
                add("• \(issue.name) → \(issue.proposedSubstitute ?? "system fallback")\n", smallFont, bulletStyle, .secondaryLabelColor)
            }
            add("These are remembered locally and will be applied without asking again. Reset them in Settings → Fonts.\n", smallFont, bodyStyle, .secondaryLabelColor)
        }

        heading("Missing fonts (\(report.issues.count))")
        for issue in report.issues {
            add("• \(issue.name)", nameFont, bulletStyle)
            let status: String
            if issue.isInstallable {
                if issue.candidateIsSubstitute {
                    status = " — installable substitute: \(issue.installCandidate ?? "")"
                } else {
                    status = " — available to install from Google Fonts"
                }
            } else if let replacement = issue.proposedSubstitute, issue.substituteAvailable {
                status = " — not obtainable; \(replacement) is available as a substitute"
            } else if let replacement = issue.proposedSubstitute {
                status = " — not obtainable; suggested substitute: \(replacement)"
            } else {
                status = " — not obtainable"
            }
            add(status + "\n", smallFont, bulletStyle, .secondaryLabelColor)
            if !issue.isInstallable || issue.reason.localizedCaseInsensitiveContains("embedding permissions") {
                add("   \(issue.reason)\n", smallFont, bulletStyle, .secondaryLabelColor)
            }
        }

        heading("Proposed replacements")
        let replacementRange = (output.string as NSString).range(of: "Proposed replacements")
        substitutionsRange = replacementRange.location == NSNotFound ? nil : replacementRange
        for issue in report.issues {
            let from = issue.name
            let to = issue.proposedSubstitute ?? issue.suggestedAlternative ?? "system fallback"
            let kind = issue.originalIsOpenSource ? "open-source" : (issue.candidateIsSubstitute ? "open-source substitute" : "suggested alternative")
            add("• \(from) → \(to) (\(kind))\n", bodyFont, bulletStyle)
            if showingSubstitutions {
                add("   \(issue.reason)\n", smallFont, bulletStyle, .secondaryLabelColor)
                if let rationale = issue.substitutionRationale, !rationale.isEmpty {
                    add("   Why: \(rationale)\n", smallFont, bulletStyle, .secondaryLabelColor)
                }
                if let candidate = issue.installCandidate {
                    add("   Install: \(candidate) from Google Fonts (OFL/Apache/UFL).\n", smallFont, bulletStyle, .secondaryLabelColor)
                }
            }
        }

        heading("Font installation availability")
        let installable = report.installableFamilies
        if installable.isEmpty {
            add("No installable open-source fonts are available for the missing fonts. Proprietary originals are never downloaded.\n", bodyFont, bodyStyle)
        } else {
            add("\(installable.count) open-source font\(installable.count == 1 ? "" : "s") can be installed with your permission from Google Fonts: \(installable.joined(separator: ", ")).\n", bodyFont, bodyStyle)
        }
        let unavailable = report.unavailableIssues.count
        if unavailable > 0 {
            add("\(unavailable) font\(unavailable == 1 ? "" : "s") cannot be legally obtained; the suggested alternatives will only be used if you continue.\n", bodyFont, bodyStyle)
        }
        add("No proprietary font is ever downloaded or bundled.\n", smallFont, bodyStyle, .secondaryLabelColor)

        if let statusMessage, !statusMessage.isEmpty {
            heading("Status")
            add(statusMessage + "\n", bodyFont, bodyStyle)
        }

        heading("Warning")
        add("Missing fonts change text width, weight, line breaks, character spacing and paragraph positioning. Continuing may change the layout compared with the original document.\n", bodyFont, bodyStyle)
        add("Use Close to cancel the conversion, or Continue with Available Fonts to accept these differences.", smallFont, bodyStyle, .secondaryLabelColor)

        return output
    }

}

/// Serialises presentation so only one font warning window can exist at a time.
@MainActor
public enum FontWarningPresenter {
    private static var active = false
    private static var waiters: [CheckedContinuation<Void, Never>] = []
    private static var activeController: FontWarningDialogController?

    public static func present(
        report: FontPreflightReport,
        install: @escaping (FontPreflightReport) async throws -> FontInstallResult,
        recheck: @escaping () async throws -> FontPreflightReport,
        onDecisionReport: ((FontPreflightReport) -> Void)? = nil
    ) async -> FontWarningDecision {
        await acquire()
        return await withCheckedContinuation { (continuation: CheckedContinuation<FontWarningDecision, Never>) in
            let controller = FontWarningDialogController(report: report, install: install, recheck: recheck)
            activeController = controller
            controller.show { decision in
                onDecisionReport?(controller.report)
                activeController = nil
                release()
                continuation.resume(returning: decision)
            }
        }
    }

    private static func acquire() async {
        if !active {
            active = true
            return
        }
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            waiters.append(continuation)
        }
    }

    private static func release() {
        if waiters.isEmpty {
            active = false
        } else {
            let next = waiters.removeFirst()
            next.resume()
        }
    }
}

// MARK: - Testing hooks (internal)

extension FontWarningDialogController {
    var isInstalling: Bool { busy }
    var showingSubstitutionDetails: Bool { showingSubstitutions }
    var isFinished: Bool { finished }
}
