import AppKit

public enum FontWarningDecision: Sendable, Equatable {
    /// Original fonts were installed and all blocking issues are resolved; resume the
    /// conversion automatically.
    case installedAndProceed
    /// The user reviewed and explicitly confirmed the proposed local alternatives.
    case useAlternatives
    /// The user chose to proceed without installing or applying the suggested
    /// alternatives; the conversion engine may use its own fallback.
    case continueWithoutReplacement
    case cancelled
}

/// Geometry for the missing-font dialog. Kept pure so it can be verified against many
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

        let estimatedHeight = 300 + CGFloat(max(0, issueCount)) * 34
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
    private(set) var installButton: NSButton!
    private(set) var alternativesButton: NSButton!
    private(set) var continueButton: NSButton!
    private(set) var backButton: NSButton!
    private(set) var confirmAlternativesButton: NSButton!

    private var onDecision: ((FontWarningDecision) -> Void)?
    private var finished = false
    private var busy = false
    private(set) var showingAlternatives = false
    private var statusMessage: String?
    var isInstalling: Bool { busy }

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
        window.title = "Missing fonts detected"
        window.isReleasedWhenClosed = false
        window.delegate = self
        window.level = .floating
        window.tabbingMode = .disallowed
        window.isMovableByWindowBackground = true
        window.onEscape = { [weak self] in
            guard let self else { return }
            if self.showingAlternatives {
                self.showMainView()
            } else {
                self.dismiss(.cancelled)
            }
        }
        window.setFrame(frame, display: false)
        self.window = window

        let root = NSView(frame: NSRect(origin: .zero, size: contentRect.size))
        window.contentView = root

        let titleLabel = NSTextField(labelWithString: "Missing fonts detected")
        titleLabel.font = .systemFont(ofSize: 15, weight: .semibold)
        titleLabel.translatesAutoresizingMaskIntoConstraints = false
        root.addSubview(titleLabel)

        let summary = NSTextField(labelWithString: "")
        summary.font = .systemFont(ofSize: 11)
        summary.textColor = .secondaryLabelColor
        summary.maximumNumberOfLines = 3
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

        closeButton = makeButton("Cancel", action: #selector(closeClicked))
        closeButton.keyEquivalent = "\u{1b}"
        installButton = makeButton("Install Original Fonts", action: #selector(installClicked))
        alternativesButton = makeButton("Use Alternative Fonts", action: #selector(alternativesClicked))
        continueButton = makeButton("Continue Without Replacement", action: #selector(continueClicked))
        backButton = makeButton("Back", action: #selector(backClicked))
        confirmAlternativesButton = makeButton("Use These Alternatives", action: #selector(confirmAlternativesClicked))
        confirmAlternativesButton.keyEquivalent = "\r"

        let primaryRow = NSStackView(views: [closeButton, backButton, spacer(), installButton, confirmAlternativesButton])
        primaryRow.orientation = .horizontal
        primaryRow.alignment = .centerY
        primaryRow.spacing = 8
        primaryRow.distribution = .fill
        primaryRow.detachesHiddenViews = true
        primaryRow.translatesAutoresizingMaskIntoConstraints = false

        let secondaryRow = NSStackView(views: [alternativesButton, spacer(), continueButton])
        secondaryRow.orientation = .horizontal
        secondaryRow.alignment = .centerY
        secondaryRow.spacing = 8
        secondaryRow.distribution = .fill
        secondaryRow.detachesHiddenViews = true
        secondaryRow.translatesAutoresizingMaskIntoConstraints = false

        let actionsStack = NSStackView(views: [primaryRow, secondaryRow])
        actionsStack.orientation = .vertical
        actionsStack.alignment = .leading
        actionsStack.spacing = 8
        actionsStack.detachesHiddenViews = true
        actionsStack.translatesAutoresizingMaskIntoConstraints = false
        root.addSubview(actionsStack)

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
            scroll.bottomAnchor.constraint(equalTo: actionsStack.topAnchor, constant: -10),

            actionsStack.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 16),
            actionsStack.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -16),
            actionsStack.bottomAnchor.constraint(equalTo: root.bottomAnchor, constant: -14),
            primaryRow.widthAnchor.constraint(equalTo: actionsStack.widthAnchor),
            secondaryRow.widthAnchor.constraint(equalTo: actionsStack.widthAnchor),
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

    @objc private func backClicked() {
        guard !busy else { return }
        showMainView()
    }

    @objc private func alternativesClicked() {
        guard !busy, report.issues.contains(where: { $0.proposedSubstitute != nil }) else { return }
        showingAlternatives = true
        statusMessage = nil
        refreshContent()
        textView.setSelectedRange(NSRange(location: 0, length: 0))
        textView.scrollRangeToVisible(NSRange(location: 0, length: 0))
    }

    @objc private func confirmAlternativesClicked() {
        guard !busy else { return }
        dismiss(.useAlternatives)
    }

    @objc private func continueClicked() {
        guard !busy else { return }
        dismiss(.continueWithoutReplacement)
    }

    @objc private func installClicked() {
        guard !busy, !report.installableIssues.isEmpty else { return }
        busy = true
        statusMessage = "Installing original fonts from verified sources…"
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
            if let updated { self.report = updated }
            self.statusMessage = self.installStatus(result: result, failure: failure, report: self.report)
            self.refreshContent()
            if failure == nil, updated != nil, !self.report.hasMissing {
                // The required original fonts are installed and visible to the font
                // discovery pipeline; automatically resume the original conversion.
                self.dismiss(.installedAndProceed)
            }
        }
    }

    private func showMainView() {
        showingAlternatives = false
        refreshContent()
    }

    private func installStatus(result: FontInstallResult?, failure: String?, report: FontPreflightReport) -> String {
        var lines: [String] = []
        if let result {
            if !result.installedFamilies.isEmpty {
                let detail = result.installedFiles
                    .sorted(by: { $0.key < $1.key })
                    .map { "\($0.key) (\($0.value.count) file\($0.value.count == 1 ? "" : "s"))" }
                    .joined(separator: ", ")
                lines.append("Installed original fonts: \(detail).")
            }
            for (family, error) in result.failed.sorted(by: { $0.key < $1.key }) {
                lines.append("Could not install \(family): \(error)")
            }
        }
        if let failure {
            lines.append("Font installation failed: \(failure)")
        }
        if report.hasMissing {
            if report.installableIssues.isEmpty {
                lines.append("No further original fonts can be legally obtained from verified sources. Choose Use Alternative Fonts or Continue Without Replacement for the remaining items.")
            } else {
                lines.append("Some fonts still cannot be installed. Review the remaining items before continuing.")
            }
        }
        return lines.joined(separator: "\n")
    }

    // MARK: - Content

    private func summaryText() -> String {
        let documents = report.documentNames.count == 1
            ? (report.documentNames.first ?? "Document")
            : "\(report.documentNames.count) documents"
        if report.issues.isEmpty {
            return "All fonts and styles used by \(documents) are available."
        }
        let installable = report.installableFamilies.count
        let unavailable = report.unavailableIssues.count
        var text = "\(documents): \(report.issues.count) missing font/style item\(report.issues.count == 1 ? "" : "s")"
        text += " · \(installable) original family\(installable == 1 ? "" : "s") can be installed · \(unavailable) cannot be legally obtained"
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

    private func refreshActions() {
        let hasInstallable = !report.installableIssues.isEmpty
        let hasAlternatives = report.issues.contains { $0.proposedSubstitute != nil }
        closeButton.isHidden = showingAlternatives
        installButton.isHidden = showingAlternatives
        backButton.isHidden = !showingAlternatives
        confirmAlternativesButton.isHidden = !showingAlternatives
        alternativesButton.isHidden = showingAlternatives
        continueButton.isHidden = showingAlternatives
        installButton.isEnabled = !busy && hasInstallable
        installButton.title = {
            let count = report.installableIssues.count
            return count > 1 ? "Install Original Fonts (\(count))" : "Install Original Fonts"
        }()
        alternativesButton.isEnabled = !busy && hasAlternatives
        backButton.isEnabled = !busy
        confirmAlternativesButton.isEnabled = !busy && hasAlternatives
        confirmAlternativesButton.title = "Use These Alternatives"
        continueButton.isEnabled = !busy
        closeButton.isEnabled = true
    }

    private func refreshContent() {
        summaryLabel?.stringValue = summaryText()
        refreshActions()
        spinner?.isHidden = !busy
        if busy { spinner?.startAnimation(nil) } else { spinner?.stopAnimation(nil) }

        let content = showingAlternatives ? buildAlternativesConfirmation() : buildContent()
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

    private func makeStyles() -> (body: NSFont, small: NSFont, heading: NSFont, name: NSFont,
                                  bodyStyle: NSMutableParagraphStyle, bulletStyle: NSMutableParagraphStyle) {
        let bodyStyle = NSMutableParagraphStyle()
        bodyStyle.paragraphSpacing = 4
        bodyStyle.lineSpacing = 1
        let bulletStyle = NSMutableParagraphStyle()
        bulletStyle.paragraphSpacing = 2
        bulletStyle.headIndent = 12
        bulletStyle.firstLineHeadIndent = 0
        bulletStyle.lineSpacing = 1
        return (NSFont.systemFont(ofSize: 12), NSFont.systemFont(ofSize: 11),
                NSFont.systemFont(ofSize: 12, weight: .semibold), NSFont.systemFont(ofSize: 12, weight: .semibold),
                bodyStyle, bulletStyle)
    }

    private func buildContent() -> NSAttributedString {
        let output = NSMutableAttributedString()
        let styles = makeStyles()
        let bodyFont = styles.body
        let smallFont = styles.small
        let headingFont = styles.heading
        let nameFont = styles.name
        let bodyStyle = styles.bodyStyle
        let bulletStyle = styles.bulletStyle

        func add(_ text: String, _ font: NSFont, _ style: NSParagraphStyle, _ color: NSColor = .labelColor) {
            output.append(NSAttributedString(string: text, attributes: [
                .font: font, .foregroundColor: color, .paragraphStyle: style,
            ]))
        }
        func heading(_ text: String) {
            add("\n\(text)\n", headingFont, bodyStyle)
        }

        add("Some fonts or font styles used by the original document are not installed. Missing fonts can affect formatting, spacing, pagination and visual appearance.\n", bodyFont, bodyStyle)

        let docs = report.documentNames.isEmpty ? "the document" : report.documentNames.joined(separator: ", ")
        add("\(report.referenced.count) font families referenced by \(docs). \(report.installed.count) available locally, \(report.embedded.count) embedded, \(report.issues.count) missing.\n", smallFont, bodyStyle, .secondaryLabelColor)

        if !report.embedded.isEmpty {
            heading("Embedded fonts (used from the document)")
            add(report.embedded.joined(separator: ", ") + "\n", smallFont, bodyStyle, .secondaryLabelColor)
        }

        if !report.embeddedRestricted.isEmpty {
            heading("Embedded fonts with restricted permissions (not used)")
            add(report.embeddedRestricted.joined(separator: ", ") + "\n", smallFont, bodyStyle, .secondaryLabelColor)
            add("Their OS/2 embedding flags do not permit using them for this conversion. They are left untouched and reported below.\n", smallFont, bodyStyle, .secondaryLabelColor)
        }

        if !report.acceptedIssues.isEmpty {
            heading("Previously accepted alternatives (\(report.acceptedIssues.count))")
            for issue in report.acceptedIssues {
                add("• \(issue.name) → \(issue.proposedSubstitute ?? "system fallback")\n", smallFont, bulletStyle, .secondaryLabelColor)
            }
            add("These are remembered locally and will be applied without asking again. Reset them in Settings → Fonts.\n", smallFont, bodyStyle, .secondaryLabelColor)
        }

        heading("Missing fonts (\(report.issues.count))")
        for issue in report.issues {
            add("• \(issue.name) — missing styles: \(issue.missingStylesText)\n", nameFont, bulletStyle)

            let status: String
            switch issue.installationStatus {
            case .notInstalled:
                status = "Not installed"
            case .partiallyInstalled:
                let available = issue.installedStyles.isEmpty ? "no required styles" : issue.installedStyles.map(\.displayName).joined(separator: ", ")
                status = "Partially installed — available: \(available); missing: \(issue.missingStylesText)"
            case .installedLocally:
                status = "Installed"
            }
            add("   Installation status: \(status)\n", smallFont, bulletStyle, .secondaryLabelColor)

            var availability = issue.availabilityStatus.displayName
            if issue.installCandidate == nil, issue.availabilityStatus == .requiresInternet || issue.availabilityStatus == .availableInCache {
                availability += " — required styles are not supplied by the verified source"
            }
            add("   Availability: \(availability)\n", smallFont, bulletStyle, .secondaryLabelColor)
            if let sourceName = issue.sourceName, let sourceURL = issue.sourceURL {
                add("   Official download source: \(sourceName) — \(sourceURL.absoluteString)\n", smallFont, bulletStyle, .secondaryLabelColor)
            } else {
                add("   Official download source: none verified\n", smallFont, bulletStyle, .secondaryLabelColor)
            }
            if let licenseName = issue.licenseName {
                let licenseURL = issue.licenseURL.map { " — \($0.absoluteString)" } ?? ""
                add("   License: \(licenseName)\(licenseURL)\n", smallFont, bulletStyle, .secondaryLabelColor)
            } else {
                add("   License: not verified — no redistributable source found\n", smallFont, bulletStyle, .secondaryLabelColor)
            }
            add("   \(issue.reason)\n", smallFont, bulletStyle, .secondaryLabelColor)
        }

        heading("Suggested alternatives (not applied until confirmed)")
        for issue in report.issues {
            let from = issue.name
            let to = issue.proposedSubstitute ?? issue.suggestedAlternative ?? "no local alternative available"
            add("• \(from) (\(issue.missingStylesText)) → \(to)\n", bodyFont, bulletStyle)
        }
        add("Use “Use Alternative Fonts” to review and explicitly confirm these replacements, or continue without replacement to leave the choice to the conversion engine's fallback.\n", smallFont, bodyStyle, .secondaryLabelColor)

        heading("Verified original-font installation")
        let installable = report.installableFamilies
        if installable.isEmpty {
            add("No original fonts can be legally installed from verified sources. Only OFL, Apache and UFL licensed fonts from Google Fonts and Fontsource are eligible; proprietary fonts are never downloaded from unofficial sources.\n", bodyFont, bodyStyle)
        } else {
            add("\(installable.count) original font family\(installable.count == 1 ? "" : "s") can be installed with your consent from verified sources (Google Fonts / Fontsource, OFL/Apache/UFL): \(installable.joined(separator: ", ")).\n", bodyFont, bodyStyle)
        }

        heading("Continue without replacement")
        add("Proceeding without installing or applying alternatives leaves the missing fonts unresolved. The conversion engine may use its own fallback font, and layout, spacing and pagination may change.\n", bodyFont, bodyStyle)

        if let statusMessage, !statusMessage.isEmpty {
            heading("Status")
            add(statusMessage + "\n", bodyFont, bodyStyle)
        }
        return output
    }

    private func buildAlternativesConfirmation() -> NSAttributedString {
        let output = NSMutableAttributedString()
        let styles = makeStyles()
        let bodyStyle = styles.bodyStyle
        let bulletStyle = styles.bulletStyle
        func add(_ text: String, _ font: NSFont, _ style: NSParagraphStyle, _ color: NSColor = .labelColor) {
            output.append(NSAttributedString(string: text, attributes: [
                .font: font, .foregroundColor: color, .paragraphStyle: style,
            ]))
        }
        add("The following local alternatives will be used for this conversion. The original document is never modified. Alternative fonts can change character widths, line breaks, spacing and pagination.\n", styles.body, bodyStyle)
        add("\nOriginal font → alternative font\n", styles.heading, bodyStyle)
        for issue in report.issues {
            let to = issue.proposedSubstitute ?? issue.suggestedAlternative ?? "No local alternative available"
            add("• \(issue.name) (\(issue.missingStylesText)) → \(to)\n", styles.body, bulletStyle)
            if let rationale = issue.substitutionRationale, !rationale.isEmpty {
                add("   Matcher: \(rationale)\n", styles.small, bulletStyle, .secondaryLabelColor)
            }
        }
        add("\nConfirming applies these replacements for this conversion only. You can reset remembered choices in Settings → Fonts.\n", styles.small, bodyStyle, .secondaryLabelColor)
        if let statusMessage, !statusMessage.isEmpty {
            add("\nStatus\n\(statusMessage)\n", styles.body, bodyStyle)
        }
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
