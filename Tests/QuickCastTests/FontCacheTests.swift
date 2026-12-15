import XCTest
import PDFKit
@testable import QuickCastCore

final class FontCacheTests: XCTestCase {
    private var tempDir: URL!

    override func setUpWithError() throws {
        tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("QuickCastFontCacheTests-\(UUID().uuidString)", isDirectory: true)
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
        let result = try? FFmpegSupport.run(URL(fileURLWithPath: "/usr/bin/curl"), arguments: [
            "-sI", "--max-time", "8", "https://fonts.googleapis.com/css2?family=Inter",
        ])
        return result?.status == 0
    }

    private func ensureFont(_ family: String) throws {
        if FontManager.isAvailable(family) { return }
        try XCTSkipUnless(networkAvailable(), "\(family) is not installed and no network is available")
        XCTAssertNoThrow(try FontManager.installFamily(family))
        XCTAssertTrue(FontManager.isAvailable(family))
    }

    private func makeDOCX(font: String, text: String) throws -> URL {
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
        let document = """
        <?xml version="1.0" encoding="UTF-8" standalone="yes"?>
        <w:document xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main">
        <w:body><w:p><w:r><w:rPr><w:rFonts w:ascii="\(font)" w:hAnsi="\(font)"/></w:rPr><w:t>\(text)</w:t></w:r></w:p></w:body>
        </w:document>
        """
        try contentTypes.write(to: directory.appendingPathComponent("[Content_Types].xml"), atomically: true, encoding: .utf8)
        try rels.write(to: directory.appendingPathComponent("_rels/.rels"), atomically: true, encoding: .utf8)
        try document.write(to: directory.appendingPathComponent("word/document.xml"), atomically: true, encoding: .utf8)
        let output = tempDir.appendingPathComponent("cache-test-\(UUID().uuidString).docx")
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/zip")
        process.arguments = ["-X", "-r", output.path, "[Content_Types].xml", "_rels", "word"]
        process.currentDirectoryURL = directory
        try process.run()
        process.waitUntilExit()
        XCTAssertEqual(process.terminationStatus, 0)
        return output
    }

    private func pdfFontNames(_ url: URL) -> Set<String> {
        guard let data = try? Data(contentsOf: url), let text = String(data: data, encoding: .isoLatin1) else { return [] }
        let pattern = "/BaseFont\\s*/([A-Z]{6}\\+)?([A-Za-z0-9_\\-]+)"
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return [] }
        let ns = text as NSString
        var names = Set<String>()
        for match in regex.matches(in: text, range: NSRange(location: 0, length: ns.length)) where match.numberOfRanges >= 3 {
            names.insert(ns.substring(with: match.range(at: 2)))
        }
        return names
    }

    // MARK: - Local discovery and persistence

    func testCatalogRefreshDiscoversSystemUserApplicationAndCachedFonts() throws {
        try ensureFont("Inter")
        FontCache.rememberDownloadedFamily("Inter")

        FontCache.setGoogleAvailability(true, for: "ZzyzxCacheOnly")
        let snapshot = FontCatalog.refresh(clearAvailabilityCache: true)
        XCTAssertNil(FontCache.googleAvailability(for: "ZzyzxCacheOnly"), "Catalog refresh should invalidate stale availability results")

        XCTAssertFalse(snapshot.faces.isEmpty)
        XCTAssertTrue(snapshot.faces.contains { $0.source == .system }, "No system fonts discovered")
        XCTAssertTrue(snapshot.faces.contains { $0.source == .user || $0.source == .cached }, "No user-installed or cached fonts discovered")

        let interFaces = snapshot.faces.filter { $0.family.caseInsensitiveCompare("Inter") == .orderedSame }
        XCTAssertFalse(interFaces.isEmpty, "Installed Inter should be discovered")
        XCTAssertTrue(interFaces.contains { $0.source == .cached || $0.source == .user },
                      "Inter should be user-installed or QuickCast-cached: \(interFaces.map(\.source))")

        if DocumentConversionService.locateLibreOffice() != nil {
            XCTAssertTrue(snapshot.faces.contains { $0.source == .application },
                          "LibreOffice/application-bundled fonts should be discovered")
            XCTAssertTrue(snapshot.faces.contains { face in
                face.source == .application && face.path?.contains("LibreOffice.app") == true
            }, "Expected fonts from the LibreOffice application bundle")
        }
        XCTAssertTrue(FileManager.default.fileExists(atPath: FontCache.cacheFileURL.path), "Catalog was not persisted")
        XCTAssertEqual(FontCache.catalogSnapshot()?.faces.count, snapshot.faces.count)
        XCTAssertTrue(FontCache.downloadedFamilies().contains("inter"))

        // A catalog loaded from the persistent cache must not be rebuilt: inject a marker.
        let sentinel = CatalogFace(
            family: "QuickCast Sentinel", styleName: "Regular", postScriptName: "QuickCastSentinel-Regular",
            category: .sansSerif, source: .application, path: nil, weight: 400, widthTrait: 0,
            isItalic: false, isMonospace: false, coverage: [.latin], unitsPerEm: 1000,
            ascent: 0.8, descent: 0.2, capHeight: 0.7, xHeight: 0.5, averageAdvance: 0.5, glyphCount: 100
        )
        FontCache.saveCatalog(FontCatalogSnapshot(generatedAt: snapshot.generatedAt, faces: snapshot.faces + [sentinel]))
        FontCatalog.invalidate()
        let reloaded = FontCatalog.snapshot()
        XCTAssertTrue(reloaded.faces.contains { $0.family == "QuickCast Sentinel" },
                      "Catalog snapshot should come from the persistent cache instead of rescanning")
    }

    // MARK: - Cached Google Fonts availability

    func testCachedGoogleAvailabilityIsUsedOfflineAndPersists() {
        GoogleFontsClient.clearCaches()
        GoogleFontsClient.networkReachableOverride = false

        FontCache.setGoogleAvailability(true, for: "ZzyzxCacheOnlyFont")
        FontCache.reload()
        XCTAssertTrue(FontManager.isLegallyObtainable("ZzyzxCacheOnlyFont"),
                      "A cached true answer must be used without network")

        FontCache.setGoogleAvailability(false, for: "ZzyzxCacheOnlyFont")
        FontCache.reload()
        XCTAssertFalse(FontManager.isLegallyObtainable("ZzyzxCacheOnlyFont"),
                       "A cached false answer must be used without network")

        FontCache.clearGoogleAvailability()
        FontCache.reload()
        XCTAssertFalse(FontManager.isLegallyObtainable("ZzyzxCacheOnlyFont"),
                       "With no cached answer and simulated offline network, availability must be false")
    }

    // MARK: - Remembered substitution decisions

    func testAcceptedDecisionsSkipRepeatedPromptAndPersist() throws {
        GoogleFontsClient.networkReachableOverride = false
        let docx = try makeDOCX(font: "Aptos", text: "Remembered font decision")

        let first = FontManager.preflightFonts(for: docx)
        let issue = try XCTUnwrap(first.issues.first { $0.name == "Aptos" }, "Issues: \(first.issues)")
        let proposed = try XCTUnwrap(issue.proposedSubstitute)
        XCTAssertTrue(first.hasMissing)
        XCTAssertTrue(FontManager.isAvailable(proposed), "A proposed substitute must be locally usable")

        FontManager.recordAcceptedSubstitutions(in: first)
        let remembered = FontManager.preflightFonts(for: docx)
        XCTAssertFalse(remembered.hasMissing, "Previously accepted substitutions must not prompt again")
        let accepted = try XCTUnwrap(remembered.acceptedIssues.first { $0.name == "Aptos" })
        XCTAssertEqual(accepted.proposedSubstitute, proposed)

        // Simulate a new process reading the persistent cache.
        FontCache.reload()
        FontManager.invalidateAvailableFamiliesCache()
        FontCatalog.invalidate()
        let reloaded = FontManager.preflightFonts(for: docx)
        XCTAssertFalse(reloaded.hasMissing, "Accepted decisions must persist across reloads")
        XCTAssertTrue(reloaded.acceptedIssues.contains { $0.name == "Aptos" })

        FontManager.resetRememberedSubstitutions()
        let reset = FontManager.preflightFonts(for: docx)
        XCTAssertTrue(reset.hasMissing, "Resetting remembered substitutions must restore the prompt")
    }

    // MARK: - Offline conversion

    func testOfflineConversionAppliesRememberedSubstituteWithoutNetwork() throws {
        try ensureFont("Inter")
        GoogleFontsClient.networkReachableOverride = false
        let docx = try makeDOCX(font: "Aptos", text: "Offline conversion with remembered substitute")

        let report = FontManager.preflightFonts(for: docx)
        let issue = try XCTUnwrap(report.issues.first { $0.name == "Aptos" }, "Issues: \(report.issues)")
        XCTAssertEqual(issue.proposedSubstitute, "Inter")
        FontManager.recordAcceptedSubstitutions(in: report)

        let aliases = FontManager.conversionAliases(for: docx)
        XCTAssertEqual(aliases["Aptos"], ["Inter"], "Conversion aliases must match the accepted substitute")

        let output = try ConversionEngine.convert(docx, from: .docx, to: .pdf)
        XCTAssertTrue(FileManager.default.fileExists(atPath: output.path))
        let names = pdfFontNames(output)
        XCTAssertTrue(names.contains { $0.localizedCaseInsensitiveContains("Inter") },
                      "Offline PDF should embed the remembered substitute, got: \(names)")
        XCTAssertTrue(FontManager.isAvailable("Inter"))
    }
}
