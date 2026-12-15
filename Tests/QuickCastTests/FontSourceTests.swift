import XCTest
@testable import QuickCastCore

final class FontSourceTests: XCTestCase {
    private var tempDir: URL!

    override func setUpWithError() throws {
        tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("QuickCastFontSourceTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        FontCache.configureForTesting(directory: tempDir.appendingPathComponent("Fonts", isDirectory: true))
        FontCatalog.invalidate()
        FontManager.invalidateAvailableFamiliesCache()
        GoogleFontsClient.clearCaches()
        GoogleFontsClient.networkReachableOverride = nil
    }

    override func tearDownWithError() throws {
        GoogleFontsClient.networkReachableOverride = nil
        GoogleFontsClient.clearCaches()
        FontCache.configureForTesting(directory: nil)
        FontCatalog.invalidate()
        FontManager.invalidateAvailableFamiliesCache()
        try? FileManager.default.removeItem(at: tempDir)
    }

    private func networkAvailable() -> Bool {
        let google = try? FFmpegSupport.run(URL(fileURLWithPath: "/usr/bin/curl"), arguments: [
            "-sI", "--max-time", "8", "https://raw.githubusercontent.com/google/fonts/main/ofl/inter/METADATA.pb",
        ])
        let fontsource = try? FFmpegSupport.run(URL(fileURLWithPath: "/usr/bin/curl"), arguments: [
            "-sI", "--max-time", "8", "https://api.fontsource.org/v1/fonts?family=Inter",
        ])
        return google?.status == 0 && fontsource?.status == 0
    }

    private func xmlEscape(_ value: String) -> String {
        value.replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
            .replacingOccurrences(of: "\"", with: "&quot;")
    }

    private func makeDOCX(runs: [(family: String, style: FontStyleUsage, text: String)], name: String) throws -> URL {
        let directory = tempDir.appendingPathComponent("docx-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory.appendingPathComponent("_rels"), withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: directory.appendingPathComponent("word"), withIntermediateDirectories: true)
        let contentTypes = """
        <?xml version="1.0" encoding="UTF-8" standalone="yes"?>
        <Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">
        <Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/>
        <Default Extension="xml" ContentType="application/xml"/>
        <Override PartName="/word/document.xml" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.document.main+xml"/>
        </Types>
        """
        let rels = """
        <?xml version="1.0" encoding="UTF-8" standalone="yes"?>
        <Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">
        <Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="word/document.xml"/>
        </Relationships>
        """
        let runXML = runs.map { run -> String in
            let family = xmlEscape(run.family)
            let bold = run.style.isBold ? "<w:b/>" : ""
            let italic = run.style.isItalic ? "<w:i/>" : ""
            return "<w:r><w:rPr><w:rFonts w:ascii=\"\(family)\" w:hAnsi=\"\(family)\"/>\(bold)\(italic)</w:rPr><w:t>\(xmlEscape(run.text))</w:t></w:r>"
        }.joined()
        let document = """
        <?xml version="1.0" encoding="UTF-8" standalone="yes"?>
        <w:document xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main">
        <w:body><w:p>\(runXML)</w:p></w:body>
        </w:document>
        """
        try contentTypes.write(to: directory.appendingPathComponent("[Content_Types].xml"), atomically: true, encoding: .utf8)
        try rels.write(to: directory.appendingPathComponent("_rels/.rels"), atomically: true, encoding: .utf8)
        try document.write(to: directory.appendingPathComponent("word/document.xml"), atomically: true, encoding: .utf8)
        let output = tempDir.appendingPathComponent(name)
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/zip")
        process.arguments = ["-X", "-r", output.path, "[Content_Types].xml", "_rels", "word"]
        process.currentDirectoryURL = directory
        try process.run()
        process.waitUntilExit()
        XCTAssertEqual(process.terminationStatus, 0)
        return output
    }

    // MARK: - Style detection

    func testStyleAuditDetectsRegularBoldItalicAndBoldItalic() throws {
        let family = "Style Slot Test Font"
        let docx = try makeDOCX(runs: FontStyleUsage.allCases.map {
            (family, $0, "Text in \($0.displayName)")
        }, name: "styles.docx")
        let audit = FontAudit.audit(in: docx)
        XCTAssertTrue(audit.referenced.contains(family))
        XCTAssertEqual(audit.usages[family], Set(FontStyleUsage.allCases), "Usages: \(audit.usages)")
    }

    func testPreflightReportsMissingStylesWhileOffline() throws {
        GoogleFontsClient.networkReachableOverride = false
        let family = "Brand New Style Font"
        let docx = try makeDOCX(runs: [
            (family, .regular, "Regular"),
            (family, .bold, "Bold"),
            (family, .italic, "Italic"),
            (family, .boldItalic, "Bold Italic"),
        ], name: "offline-styles.docx")
        let report = FontManager.preflightFonts(for: docx)
        let issue = try XCTUnwrap(report.issues.first { $0.name == family }, "Issues: \(report.issues)")
        XCTAssertEqual(issue.missingStyles, FontStyleUsage.allCases)
        XCTAssertEqual(issue.installationStatus, .notInstalled)
        XCTAssertEqual(issue.availabilityStatus, .requiresInternetToVerify,
                       "An uncached offline font must need verification, not be declared unavailable")
        XCTAssertNil(issue.installCandidate)
        XCTAssertNil(issue.sourceName)
        XCTAssertNil(issue.licenseName)
        XCTAssertTrue(issue.reason.localizedCaseInsensitiveContains("internet"), issue.reason)
    }

    // MARK: - Metadata cache and offline classification

    func testVerifiedMetadataCacheDistinguishesNeedsInternetFromCachedDownload() throws {
        GoogleFontsClient.networkReachableOverride = false
        let family = "Cached Offline Test Font"
        let faceURL = URL(string: "https://example.invalid/cached-test-font.ttf")!
        let face = FontSourceFace(url: faceURL, weight: 400, style: "normal")
        let source = VerifiedFontSource(
            family: family,
            sourceName: "Fontsource",
            sourcePageURL: URL(string: "https://fontsource.org/fonts/cached-offline-test")!,
            licenseName: "SIL Open Font License 1.1",
            licenseURL: URL(string: "https://openfontlicense.org/open-font-license-official-text/"),
            faces: [face]
        )
        FontCache.setVerifiedFontSource(source)
        FontCache.reload() // simulate a later process reading the persistent cache
        XCTAssertEqual(FontCache.verifiedFontSource(for: family)?.faces.count, 1)
        XCTAssertEqual(FontCache.verifiedFontSource(for: family)?.licenseName, "SIL Open Font License 1.1")

        let docx = try makeDOCX(runs: [(family, .regular, "Cached test")], name: "cached-style.docx")
        let before = FontManager.preflightFonts(for: docx)
        let issueBefore = try XCTUnwrap(before.issues.first { $0.name == family }, "Issues: \(before.issues)")
        XCTAssertEqual(issueBefore.availabilityStatus, .requiresInternet,
                       "Cached metadata without cached files still requires a connection")
        XCTAssertNil(issueBefore.installCandidate, "Offline metadata alone cannot install a missing file")
        XCTAssertEqual(issueBefore.sourceName, "Fontsource")
        XCTAssertEqual(issueBefore.licenseName, "SIL Open Font License 1.1")

        // Simulate a previously downloaded, verified face in the local cache.
        let fontURL = URL(fileURLWithPath: "/Applications/LibreOffice.app/Contents/Resources/fonts/truetype/Carlito-Regular.ttf")
        try XCTSkipUnless(FileManager.default.fileExists(atPath: fontURL.path), "Carlito fixture unavailable")
        let data = try Data(contentsOf: fontURL)
        let cacheURL = FontSourceResolver.cacheFileURL(for: family, face: face)
        try FileManager.default.createDirectory(at: cacheURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try data.write(to: cacheURL)

        let after = FontManager.preflightFonts(for: docx)
        let issueAfter = try XCTUnwrap(after.issues.first { $0.name == family }, "Issues: \(after.issues)")
        XCTAssertEqual(issueAfter.availabilityStatus, .availableInCache,
                       "A verified cached file should be installable offline")
        XCTAssertEqual(issueAfter.installCandidate, family)
        XCTAssertTrue(issueAfter.isInstallable)
    }

    func testLicenseVerificationAllowsOnlyVerifiedPermissiveLicenses() {
        XCTAssertTrue(FontSourceResolver.licenseInfo(for: "OFL-1.1").permitted)
        XCTAssertTrue(FontSourceResolver.licenseInfo(for: "OFL").permitted)
        XCTAssertTrue(FontSourceResolver.licenseInfo(for: "Apache-2.0").permitted)
        XCTAssertTrue(FontSourceResolver.licenseInfo(for: "UFL-1.0").permitted)
        XCTAssertFalse(FontSourceResolver.licenseInfo(for: "GPL-3.0").permitted)
        XCTAssertFalse(FontSourceResolver.licenseInfo(for: "Proprietary").permitted)
        XCTAssertFalse(FontSourceResolver.licenseInfo(for: "").permitted)
        XCTAssertFalse(FontSourceResolver.licenseInfo(for: "Some Custom License").permitted)
    }

    func testVerifiedSourceResolutionGoogleAndFontsourceFallback() throws {
        try XCTSkipUnless(networkAvailable(), "No network for verified font source lookup")
        let google = FontSourceResolver.resolve(family: "Lora", requiredStyles: [.regular])
        let googleSource = try XCTUnwrap(google.source, "Lora should resolve from a verified source: \(google.reason ?? "nil")")
        XCTAssertTrue(["Google Fonts", "Fontsource"].contains(googleSource.sourceName))
        XCTAssertTrue(googleSource.licenseName.contains("Open Font License") || googleSource.licenseName.contains("Apache") || googleSource.licenseName.contains("Ubuntu"))
        XCTAssertFalse(googleSource.faces.isEmpty)
        XCTAssertTrue(googleSource.sourcePageURL.absoluteString.hasPrefix("https://"))
        XCTAssertEqual(FontCache.verifiedFontSource(for: "Lora")?.sourceName, googleSource.sourceName)

        // Metadata remains available offline after the first verification.
        GoogleFontsClient.networkReachableOverride = false
        FontCache.reload()
        let offline = FontSourceResolver.resolve(family: "Lora", requiredStyles: [.regular])
        XCTAssertNotNil(offline.source)
        XCTAssertTrue(offline.status == .requiresInternet || offline.status == .availableInCache)
        XCTAssertNotEqual(offline.status, .unavailable)

        // Selawik is an OFL Fontsource-only family; the fallback verifies it without
        // ever touching an unofficial distributor.
        GoogleFontsClient.networkReachableOverride = nil
        let fontsource = FontSourceResolver.resolve(family: "Selawik", requiredStyles: [.regular])
        let source = try XCTUnwrap(fontsource.source, "Selawik should resolve via Fontsource: \(fontsource.reason ?? "nil")")
        XCTAssertEqual(source.sourceName, "Fontsource")
        XCTAssertTrue(source.licenseName.contains("Open Font License"))
        XCTAssertTrue(source.sourcePageURL.absoluteString.contains("fontsource.org"))
        XCTAssertFalse(source.faces.isEmpty)
    }

    // MARK: - Equivalent internal names

    func testInstalledPostScriptAliasIsNotReportedMissing() throws {
        try XCTSkipUnless(FontManager.isAvailable("Arial") || FontManager.isAvailable("ArialMT"),
                          "Arial is required for the PostScript-name alias test")
        GoogleFontsClient.networkReachableOverride = false
        let docx = try makeDOCX(runs: [("ArialMT", .regular, "Alias text")], name: "alias.docx")
        let report = FontManager.preflightFonts(for: docx)
        XCTAssertTrue(report.referenced.contains("ArialMT"))
        XCTAssertFalse(report.issues.contains { $0.name == "ArialMT" }, "ArialMT is the installed Arial face: \(report.issues)")
        let aliases = FontManager.conversionAliases(for: docx)
        XCTAssertEqual(aliases["ArialMT"], ["Arial"])
    }

    // MARK: - Rollback

    func testRollbackRemovesOnlyQuickCastTrackedFiles() throws {
        let fontURL = URL(fileURLWithPath: "/Applications/LibreOffice.app/Contents/Resources/fonts/truetype/Carlito-Regular.ttf")
        try XCTSkipUnless(FileManager.default.fileExists(atPath: fontURL.path), "Carlito fixture unavailable")
        let uid = UUID().uuidString
        let trackedName = "QuickCastRollbackTracked-\(uid).ttf"
        let untrackedName = "QuickCastRollbackUntracked-\(uid).ttf"
        let trackedURL = FontManager.installDirectory.appendingPathComponent(trackedName)
        let untrackedURL = FontManager.installDirectory.appendingPathComponent(untrackedName)
        try FileManager.default.createDirectory(at: FontManager.installDirectory, withIntermediateDirectories: true)
        let data = try Data(contentsOf: fontURL)
        try data.write(to: trackedURL)
        try data.write(to: untrackedURL)
        defer {
            try? FileManager.default.removeItem(at: trackedURL)
            try? FileManager.default.removeItem(at: untrackedURL)
            try? FontManager.removeInstalledFont(family: "QuickCast Rollback Test")
        }

        FontCache.recordQuickCastInstallation(QuickCastFontInstallation(
            family: "QuickCast Rollback Test", files: [trackedName], sourceName: "Google Fonts",
            licenseName: "SIL Open Font License 1.1"
        ))
        XCTAssertEqual(FontManager.quickCastInstalledFonts().count, 1)
        let removed = try FontManager.removeInstalledFont(family: "QuickCast Rollback Test")
        XCTAssertEqual(removed.map(\.lastPathComponent), [trackedName])
        XCTAssertFalse(FileManager.default.fileExists(atPath: trackedURL.path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: untrackedURL.path), "Only QuickCast-tracked files may be removed")
        XCTAssertTrue(FontManager.quickCastInstalledFonts().isEmpty)
        XCTAssertThrowsError(try FontManager.removeInstalledFont(family: "QuickCast Rollback Test"))
    }

    // MARK: - Multi-font installation session

    func testMultipleMissingOriginalFontsInstallAndRollback() throws {
        try XCTSkipUnless(networkAvailable(), "No network for verified font installation test")
        var families: [String] = []
        for family in ["Kreon", "Karla", "Barlow", "Archivo", "Raleway", "Cormorant Garamond"] {
            guard !FontManager.isAvailable(family) else { continue }
            let availability = FontSourceResolver.resolve(family: family, requiredStyles: [.regular])
            guard let source = availability.source else { continue }
            guard source.provides([.regular]) else { continue }
            families.append(family)
            if families.count == 2 { break }
        }
        try XCTSkipUnless(families.count >= 2, "Not enough non-installed verified fonts available")
        defer {
            for family in families {
                _ = try? FontManager.removeInstalledFont(family: family)
            }
        }

        let docx = try makeDOCX(runs: families.map { ($0, .regular, "\($0) sample") }, name: "two-missing.docx")
        let report = FontManager.preflightFonts(for: docx)
        for family in families {
            let issue = try XCTUnwrap(report.issues.first { $0.name == family }, "Issues: \(report.issues)")
            XCTAssertTrue(issue.isInstallable, "\(family) should be installable from its verified source: \(issue)")
            XCTAssertEqual(issue.installCandidate, family)
        }
        let result = FontManager.installOriginalFonts(for: report)
        XCTAssertTrue(result.failed.isEmpty, "Failures: \(result.failed)")
        for family in families {
            XCTAssertNotNil(result.installedFiles[family], "\(family) was not installed: \(result)")
            XCTAssertTrue(FontManager.isAvailable(family), "\(family) should be available after installation")
        }
        let installedRecords = FontManager.quickCastInstalledFonts().filter { record in
            families.contains { $0.caseInsensitiveCompare(record.family) == .orderedSame }
        }
        XCTAssertEqual(installedRecords.count, families.count)
        for family in families {
            let removed = try FontManager.removeInstalledFont(family: family)
            XCTAssertFalse(removed.isEmpty)
            XCTAssertFalse(FontManager.isAvailable(family), "\(family) should no longer be provided by QuickCast after rollback")
        }
    }
}
