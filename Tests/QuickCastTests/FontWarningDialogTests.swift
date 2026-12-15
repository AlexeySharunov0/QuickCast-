import XCTest
import AppKit
@testable import QuickCastCore

@MainActor
final class FontWarningDialogTests: XCTestCase {

    // MARK: - Synthetic reports

    private func makeIssue(index: Int, installable: Bool) -> FontIssue {
        let longName = "VeryLongFontFamilyName-With-Many-Many-Segments-0001-Extended-Extended"
        let name = index % 5 == 0 ? "\(longName)-\(index)" : "MissingFont\(index)"
        let styles: [FontStyleUsage] = index % 2 == 0 ? [.regular] : [.bold, .italic]
        if installable {
            return FontIssue(
                name: name,
                installCandidate: "OriginalFont\(index)",
                candidateIsSubstitute: false,
                proposedSubstitute: "AlternativeFont\(index)",
                substituteAvailable: true,
                originalIsOpenSource: true,
                reason: "Test reason: verified OFL original font is available.",
                suggestedAlternative: "AlternativeFont\(index)",
                substitutionRationale: "Test matcher rationale.",
                missingStyles: styles,
                installedStyles: [],
                installationStatus: .notInstalled,
                availabilityStatus: .requiresInternet,
                sourceName: "Google Fonts",
                sourceURL: URL(string: "https://fonts.google.com/specimen/OriginalFont\(index)"),
                licenseName: "SIL Open Font License 1.1",
                licenseURL: URL(string: "https://openfontlicense.org/open-font-license-official-text/")
            )
        }
        return FontIssue(
            name: name,
            installCandidate: nil,
            candidateIsSubstitute: false,
            proposedSubstitute: "AlternativeFont\(index)",
            substituteAvailable: true,
            originalIsOpenSource: false,
            reason: "Test reason: proprietary font with no verified download source.",
            suggestedAlternative: "AlternativeFont\(index)",
            substitutionRationale: "Test matcher rationale.",
            missingStyles: styles,
            installedStyles: [],
            installationStatus: .notInstalled,
            availabilityStatus: .unavailable
        )
    }

    private func makeReport(issueCount: Int, installableCount: Int = 0) -> FontPreflightReport {
        let issues = (0..<issueCount).map { makeIssue(index: $0, installable: $0 < installableCount) }
        return FontPreflightReport(
            documentNames: ["Test.docx"],
            referenced: issues.map(\.name),
            installed: [],
            embedded: [],
            issues: issues
        )
    }

    private func firstTextView(in view: NSView?) -> NSTextView? {
        guard let view else { return nil }
        if let textView = view as? NSTextView { return textView }
        for subview in view.subviews {
            if let found = firstTextView(in: subview) { return found }
        }
        return nil
    }

    // MARK: - Layout

    func testWindowFrameStaysInsideVisibleScreenForAllSizes() {
        let screens = [
            CGRect(x: 0, y: 0, width: 1440, height: 900),
            CGRect(x: 0, y: 0, width: 1280, height: 800),
            CGRect(x: 0, y: 0, width: 1920, height: 1080),
            CGRect(x: 0, y: 0, width: 2560, height: 1440),
            CGRect(x: 0, y: 0, width: 1366, height: 768),
            CGRect(x: 0, y: 0, width: 1024, height: 768),
            CGRect(x: 0, y: 0, width: 800, height: 600),
            CGRect(x: 100, y: 80, width: 700, height: 500),
        ]
        for visible in screens {
            for count in [1, 10, 50, 60, 200] {
                let frame = FontWarningLayout.windowFrame(issueCount: count, visibleFrame: visible)
                XCTAssertTrue(visible.contains(frame), "Frame \(frame) leaves visible screen \(visible) for \(count) fonts")
                XCTAssertLessThanOrEqual(frame.width, 600)
                XCTAssertLessThanOrEqual(frame.height, 550)
                if visible.width >= 640 {
                    XCTAssertGreaterThanOrEqual(frame.width, 520)
                    XCTAssertGreaterThanOrEqual(frame.height, 300)
                    XCTAssertLessThanOrEqual(frame.height, 540)
                }
            }
        }
    }

    func testPreferredWidthRange() {
        let visible = CGRect(x: 0, y: 0, width: 1920, height: 1080)
        for count in [1, 10, 60, 500] {
            let frame = FontWarningLayout.windowFrame(issueCount: count, visibleFrame: visible)
            XCTAssertGreaterThanOrEqual(frame.width, 520)
            XCTAssertLessThanOrEqual(frame.width, 600)
            XCTAssertLessThanOrEqual(frame.height, 540)
        }
    }

    @MainActor
    func testAcceptedAlternativesAreShownButNotCountedAsBlocking() async throws {
        let accepted = makeIssue(index: 1, installable: false)
        let report = FontPreflightReport(
            documentNames: ["Test.docx"],
            referenced: [accepted.name],
            installed: [],
            embedded: [],
            issues: [],
            acceptedIssues: [accepted]
        )
        let controller = FontWarningDialogController(report: report, install: { _ in FontInstallResult() }, recheck: { report })
        controller.show { _ in }
        try? await Task.sleep(nanoseconds: 100_000_000)
        let textView = try XCTUnwrap(firstTextView(in: controller.window?.contentView))
        XCTAssertTrue(textView.string.contains("Previously accepted alternatives (1)"), textView.string)
        XCTAssertTrue(textView.string.contains(accepted.name), textView.string)
        XCTAssertTrue(controller.summaryLabel.stringValue.contains("All fonts and styles used by Test.docx are available"))
        controller.window?.performClose(nil)
    }

    // MARK: - Window behavior

    private func screenOrSkip() throws -> NSScreen {
        _ = NSApplication.shared
        guard let screen = NSScreen.main ?? NSScreen.screens.first else {
            throw XCTSkip("No screen available for UI test")
        }
        return screen
    }

    private func waitUntil(_ condition: @escaping () -> Bool, timeout: TimeInterval = 3) async {
        let deadline = Date().addingTimeInterval(timeout)
        while !condition() && Date() < deadline {
            try? await Task.sleep(nanoseconds: 20_000_000)
        }
    }

    @MainActor
    func testLongFontListScrollsShowsDetailsAndCloses() async throws {
        let screen = try screenOrSkip()
        let report = makeReport(issueCount: 60, installableCount: 3)
        var decision: FontWarningDecision?
        let controller = FontWarningDialogController(report: report, install: { _ in FontInstallResult() }, recheck: { report })
        controller.show { decision = $0 }
        try? await Task.sleep(nanoseconds: 150_000_000)
        let window = try XCTUnwrap(controller.window)
        XCTAssertNil(NSApp.modalWindow, "Dialog must not use a modal run loop")
        XCTAssertLessThanOrEqual(window.frame.width, 600)
        XCTAssertLessThanOrEqual(window.frame.height, 550)
        XCTAssertTrue(screen.visibleFrame.contains(window.frame), "Window \(window.frame) outside \(screen.visibleFrame)")

        let scroll = try XCTUnwrap(controller.scrollView)
        XCTAssertTrue(scroll.hasVerticalScroller)
        let textView = try XCTUnwrap(scroll.documentView as? NSTextView)
        XCTAssertTrue(textView.string.contains("VeryLongFontFamilyName"), "Long font names must be visible")
        XCTAssertGreaterThan(textView.frame.height, scroll.contentSize.height, "Content must be taller than the viewport")
        XCTAssertEqual(controller.closeButton.title, "Cancel")
        XCTAssertEqual(controller.alternativesButton.title, "Use Alternative Fonts")
        XCTAssertEqual(controller.continueButton.title, "Continue Without Replacement")
        XCTAssertEqual(controller.installButton.title, "Install Original Fonts (3)")
        XCTAssertFalse(controller.installButton.isHidden)
        XCTAssertTrue(controller.installButton.isEnabled)
        XCTAssertTrue(controller.backButton.isHidden)
        XCTAssertTrue(controller.confirmAlternativesButton.isHidden)
        XCTAssertTrue(textView.string.contains("Missing fonts (60)"))
        XCTAssertTrue(textView.string.contains("missing styles"))
        XCTAssertTrue(textView.string.contains("Installation status"))
        XCTAssertTrue(textView.string.contains("Availability"))
        XCTAssertTrue(textView.string.contains("Official download source"))
        XCTAssertTrue(textView.string.contains("License"))
        XCTAssertTrue(textView.string.contains("Google Fonts"))
        XCTAssertTrue(textView.string.contains("SIL Open Font License 1.1"))

        controller.alternativesButton.performClick(nil)
        XCTAssertTrue(controller.showingAlternatives)
        XCTAssertFalse(controller.textView.string.isEmpty)
        XCTAssertTrue(controller.textView.string.contains("Original font → alternative font"))
        XCTAssertTrue(controller.textView.string.contains(report.issues[0].name))
        XCTAssertFalse(controller.backButton.isHidden)
        XCTAssertFalse(controller.confirmAlternativesButton.isHidden)
        XCTAssertTrue(controller.installButton.isHidden)
        XCTAssertTrue(controller.alternativesButton.isHidden)
        XCTAssertNil(decision)

        window.cancelOperation(nil)
        try? await Task.sleep(nanoseconds: 100_000_000)
        XCTAssertFalse(controller.showingAlternatives, "Escape should return from alternatives confirmation")
        XCTAssertNil(decision)
        XCTAssertTrue(window.isVisible)

        window.cancelOperation(nil)
        try? await Task.sleep(nanoseconds: 100_000_000)
        XCTAssertEqual(decision, .cancelled)
        XCTAssertFalse(window.isVisible, "Escape/cancelOperation must close the dialog")
    }

    @MainActor
    func testDialogSizesForOneTenAndSixtyFonts() async throws {
        let screen = try screenOrSkip()
        for count in [1, 10, 60] {
            let report = makeReport(issueCount: count)
            let controller = FontWarningDialogController(report: report, install: { _ in FontInstallResult() }, recheck: { report })
            controller.show { _ in }
            try? await Task.sleep(nanoseconds: 80_000_000)
            let window = try XCTUnwrap(controller.window)
            XCTAssertTrue(screen.visibleFrame.contains(window.frame), "Window outside screen for \(count) fonts")
            XCTAssertLessThanOrEqual(window.frame.height, 550)
            XCTAssertLessThanOrEqual(window.frame.width, 600)
            XCTAssertGreaterThanOrEqual(window.frame.height, 300)
            XCTAssertTrue(controller.installButton.isHidden == false)
            XCTAssertFalse(controller.installButton.isEnabled, "No original is installable, so the option explains itself via the content")
            controller.closeButton.performClick(nil)
            XCTAssertFalse(window.isVisible)
        }
    }

    @MainActor
    func testCloseButtonAndRedCloseBothResolveCancelled() async throws {
        _ = try screenOrSkip()
        let report = makeReport(issueCount: 2)

        var decision1: FontWarningDecision?
        let controller1 = FontWarningDialogController(report: report, install: { _ in FontInstallResult() }, recheck: { report })
        controller1.show { decision1 = $0 }
        try? await Task.sleep(nanoseconds: 80_000_000)
        controller1.closeButton.performClick(nil)
        XCTAssertEqual(decision1, .cancelled)
        XCTAssertFalse(try XCTUnwrap(controller1.window).isVisible)

        var decision2: FontWarningDecision?
        let controller2 = FontWarningDialogController(report: report, install: { _ in FontInstallResult() }, recheck: { report })
        controller2.show { decision2 = $0 }
        try? await Task.sleep(nanoseconds: 80_000_000)
        let window2 = try XCTUnwrap(controller2.window)
        window2.performClose(nil)
        try? await Task.sleep(nanoseconds: 100_000_000)
        XCTAssertEqual(decision2, .cancelled)
    }

    // MARK: - Actions

    @MainActor
    func testInstallOriginalFontsAutomaticallyResumesWhenResolved() async throws {
        _ = try screenOrSkip()
        let initial = makeReport(issueCount: 2, installableCount: 1)
        let resolved = FontPreflightReport(
            documentNames: ["Test.docx"], referenced: ["MissingFont1"], installed: ["MissingFont1"], embedded: [], issues: []
        )
        var decision: FontWarningDecision?
        var installCalls = 0
        let controller = FontWarningDialogController(
            report: initial,
            install: { _ in
                installCalls += 1
                return FontInstallResult(installedFiles: ["OriginalFont0": []])
            },
            recheck: { resolved }
        )
        controller.show { decision = $0 }
        try? await Task.sleep(nanoseconds: 100_000_000)
        XCTAssertFalse(controller.installButton.isHidden, "Install option must be shown when originals are installable")
        XCTAssertTrue(controller.installButton.title.hasPrefix("Install Original Fonts"))

        controller.installButton.performClick(nil)
        await waitUntil { decision != nil }
        XCTAssertEqual(installCalls, 1)
        XCTAssertEqual(decision, .installedAndProceed, "Conversion must resume automatically after successful installation")
        XCTAssertEqual(controller.report.issues.count, 0)
    }

    @MainActor
    func testInstallLeavesDialogOpenForRemainingUnavailableFonts() async throws {
        _ = try screenOrSkip()
        let initial = makeReport(issueCount: 1, installableCount: 1)
        let remainingIssue = makeIssue(index: 1, installable: false)
        let remaining = FontPreflightReport(
            documentNames: ["Test.docx"], referenced: [remainingIssue.name], installed: [], embedded: [], issues: [remainingIssue]
        )
        var decision: FontWarningDecision?
        let controller = FontWarningDialogController(
            report: initial,
            install: { _ in FontInstallResult(installedFiles: ["OriginalFont0": []]) },
            recheck: { remaining }
        )
        controller.show { decision = $0 }
        try? await Task.sleep(nanoseconds: 100_000_000)
        controller.installButton.performClick(nil)
        await waitUntil { !controller.isInstalling && controller.report.issues.count == 1 }
        XCTAssertNil(decision, "The dialog must remain open while missing fonts remain")
        XCTAssertTrue(controller.window.isVisible)
        XCTAssertTrue(controller.textView.string.contains("No further original fonts can be legally obtained"))
        XCTAssertFalse(controller.installButton.isEnabled)
        controller.continueButton.performClick(nil)
        XCTAssertEqual(decision, .continueWithoutReplacement)
    }

    @MainActor
    func testInstallFailureIsReportedAndDialogStaysOpen() async throws {
        _ = try screenOrSkip()
        let report = makeReport(issueCount: 1, installableCount: 1)
        var decision: FontWarningDecision?
        let controller = FontWarningDialogController(
            report: report,
            install: { _ in throw ProcessingError.failed("simulated network failure") },
            recheck: { report }
        )
        controller.show { decision = $0 }
        try? await Task.sleep(nanoseconds: 100_000_000)
        controller.installButton.performClick(nil)
        await waitUntil { !controller.isInstalling && controller.textView.string.contains("Font installation failed") }
        XCTAssertNil(decision)
        XCTAssertTrue(controller.window.isVisible)
        XCTAssertTrue(controller.textView.string.contains("simulated network failure"))
        controller.closeButton.performClick(nil)
        XCTAssertEqual(decision, .cancelled)
    }

    @MainActor
    func testUseAlternativeFontsRequiresExplicitConfirmation() async throws {
        _ = try screenOrSkip()
        let report = makeReport(issueCount: 2)
        let issue = report.issues[1]
        var decision: FontWarningDecision?
        let controller = FontWarningDialogController(report: report, install: { _ in FontInstallResult() }, recheck: { report })
        controller.show { decision = $0 }
        try? await Task.sleep(nanoseconds: 100_000_000)

        controller.alternativesButton.performClick(nil)
        try? await Task.sleep(nanoseconds: 100_000_000)
        XCTAssertTrue(controller.showingAlternatives)
        XCTAssertNil(decision, "Opening the alternatives review must not apply them")
        XCTAssertTrue(controller.textView.string.contains("\(issue.name) (Bold, Italic) → AlternativeFont1"))
        XCTAssertTrue(controller.textView.string.contains("Test matcher rationale"))
        XCTAssertTrue(controller.confirmAlternativesButton.isEnabled)

        controller.backButton.performClick(nil)
        try? await Task.sleep(nanoseconds: 80_000_000)
        XCTAssertFalse(controller.showingAlternatives)
        XCTAssertNil(decision)

        controller.alternativesButton.performClick(nil)
        try? await Task.sleep(nanoseconds: 80_000_000)
        controller.confirmAlternativesButton.performClick(nil)
        XCTAssertEqual(decision, .useAlternatives)
    }

    @MainActor
    func testContinueWithoutReplacementDoesNotApplyAlternatives() async throws {
        _ = try screenOrSkip()
        let report = makeReport(issueCount: 1)
        var decision: FontWarningDecision?
        let controller = FontWarningDialogController(report: report, install: { _ in FontInstallResult() }, recheck: { report })
        controller.show { decision = $0 }
        try? await Task.sleep(nanoseconds: 100_000_000)
        XCTAssertTrue(controller.textView.string.contains("no replacing") || controller.textView.string.contains("without replacement") || controller.textView.string.contains("Continue without replacement"))
        controller.continueButton.performClick(nil)
        XCTAssertEqual(decision, .continueWithoutReplacement)
    }

    // MARK: - Single-window presentation

    @MainActor
    func testPresenterSerialisesDialogs() async throws {
        _ = try screenOrSkip()
        let report = makeReport(issueCount: 3)
        let present: () async -> FontWarningDecision = {
            await FontWarningPresenter.present(report: report, install: { _ in FontInstallResult() }, recheck: { report })
        }
        let first = Task { await present() }
        try? await Task.sleep(nanoseconds: 200_000_000)
        let visibleBefore = NSApp.windows.filter { $0.title == "Missing fonts detected" && $0.isVisible }.count
        XCTAssertEqual(visibleBefore, 1, "Expected exactly one font warning window")

        let second = Task { await present() }
        try? await Task.sleep(nanoseconds: 150_000_000)
        let visibleDuring = NSApp.windows.filter { $0.title == "Missing fonts detected" && $0.isVisible }.count
        XCTAssertEqual(visibleDuring, 1, "A second warning must wait for the first to close")

        if let window = NSApp.windows.first(where: { $0.title == "Missing fonts detected" && $0.isVisible }) {
            window.cancelOperation(nil)
        }
        try? await Task.sleep(nanoseconds: 250_000_000)
        let visibleAfter = NSApp.windows.filter { $0.title == "Missing fonts detected" && $0.isVisible }.count
        XCTAssertEqual(visibleAfter, 1, "The queued warning should appear after the first closes")
        if let window = NSApp.windows.first(where: { $0.title == "Missing fonts detected" && $0.isVisible }) {
            window.cancelOperation(nil)
        }
        _ = await first.value
        _ = await second.value
        XCTAssertEqual(NSApp.windows.filter { $0.title == "Missing fonts detected" && $0.isVisible }.count, 0)
    }
}
