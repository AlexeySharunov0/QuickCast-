import XCTest
import PDFKit
@testable import QuickCastCore

final class FontManagerTests: XCTestCase {
    private var tempDir: URL!

    override func setUpWithError() throws {
        tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("QuickCastFontTests-\(UUID().uuidString)", isDirectory: true)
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

    private var fixturesDir: URL {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("Fixtures", isDirectory: true)
    }

    private func fixtureCopy(_ name: String) throws -> URL {
        let source = fixturesDir.appendingPathComponent(name)
        guard FileManager.default.fileExists(atPath: source.path) else { throw XCTSkip("Missing fixture \(name)") }
        let copy = tempDir.appendingPathComponent(name)
        try FileManager.default.copyItem(at: source, to: copy)
        return copy
    }

    private func ensureFont(_ family: String) throws {
        if FontManager.isAvailable(family) { return }
        try XCTSkipUnless(networkAvailable(), "\(family) is not installed and no network is available")
        _ = try FontManager.installFamily(family)
        XCTAssertTrue(FontManager.isAvailable(family))
    }

    private func networkAvailable() -> Bool {
        let result = try? FFmpegSupport.run(URL(fileURLWithPath: "/usr/bin/curl"), arguments: [
            "-sI", "--max-time", "8", "https://fonts.googleapis.com/css2?family=Lora",
        ])
        return result?.status == 0
    }

    private func makeDOCX(font: String, text: String, extraFiles: [String: Data] = [:], extraDirectories: [String] = [], styles: [FontStyleUsage] = [.regular]) throws -> URL {
        let directory = tempDir.appendingPathComponent("docx-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory.appendingPathComponent("_rels"), withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: directory.appendingPathComponent("word"), withIntermediateDirectories: true)
        let contentTypes = """
        <?xml version="1.0" encoding="UTF-8" standalone="yes"?>
        <Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">
        <Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/>
        <Default Extension="xml" ContentType="application/xml"/>
        <Default Extension="ttf" ContentType="application/x-font-ttf"/>
        <Override PartName="/word/document.xml" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.document.main+xml"/>
        </Types>
        """
        let rels = """
        <?xml version="1.0" encoding="UTF-8" standalone="yes"?>
        <Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">
        <Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="word/document.xml"/>
        </Relationships>
        """
        let runs = styles.map { style -> String in
            let bold = style.isBold ? "<w:b/>" : ""
            let italic = style.isItalic ? "<w:i/>" : ""
            return "<w:r><w:rPr><w:rFonts w:ascii=\"\(font)\" w:hAnsi=\"\(font)\"/>\(bold)\(italic)</w:rPr><w:t>\(text) \(style.displayName)</w:t></w:r>"
        }.joined()
        let document = """
        <?xml version="1.0" encoding="UTF-8" standalone="yes"?>
        <w:document xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main">
        <w:body><w:p>\(runs)</w:p></w:body>
        </w:document>
        """
        try contentTypes.write(to: directory.appendingPathComponent("[Content_Types].xml"), atomically: true, encoding: .utf8)
        try rels.write(to: directory.appendingPathComponent("_rels/.rels"), atomically: true, encoding: .utf8)
        try document.write(to: directory.appendingPathComponent("word/document.xml"), atomically: true, encoding: .utf8)
        var files = ["[Content_Types].xml", "_rels", "word"]
        for (relative, data) in extraFiles {
            let url = directory.appendingPathComponent(relative)
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try data.write(to: url)
            let top = relative.split(separator: "/").first.map(String.init) ?? relative
            if !files.contains(top) { files.append(top) }
        }
        files.append(contentsOf: extraDirectories)
        let output = tempDir.appendingPathComponent("font-test.docx")
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/zip")
        process.arguments = ["-X", "-r", output.path] + files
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

    // MARK: - Detection and installation

    func testMissingGoogleFontIsDownloadedWithWeightsAndStyles() throws {
        try XCTSkipUnless(networkAvailable(), "No network for Google Fonts")
        let family = "Lora"
        let wasInstalled = FontManager.isAvailable(family)
        if !wasInstalled {
            let docx = try makeDOCX(font: family, text: "Lora font sample", styles: [.regular, .bold, .italic])
            let report = FontManager.preflightFonts(for: docx)
            XCTAssertTrue(report.issues.contains { $0.name == family && $0.isInstallable }, "Report: \(report.issues)")
            let result = FontManager.installAvailableFonts(for: report)
            XCTAssertNotNil(result.installedFiles[family], "Install result: \(result)")
            XCTAssertTrue(FontManager.isAvailable(family), "\(family) should be available after installation")
            let files = try FileManager.default.contentsOfDirectory(atPath: FontManager.installDirectory.path)
                .filter { $0.lowercased().hasPrefix("lora-") }
            XCTAssertTrue(files.contains { $0.contains("normal-400") }, "Regular weight missing: \(files)")
            XCTAssertTrue(files.contains { $0.contains("normal-700") }, "Bold weight missing: \(files)")
            XCTAssertTrue(files.contains { $0.contains("italic-400") }, "Italic style missing: \(files)")
        } else {
            XCTAssertTrue(FontManager.isAvailable(family))
        }
    }

    func testLibreOfficeRecognizesInstalledFontAndPDFEmbedsIt() throws {
        try XCTSkipUnless(DocumentConversionService.locateLibreOffice() != nil, "LibreOffice not installed")
        let family = FontManager.isAvailable("Lora") ? "Lora" : "Inter"
        try ensureFont(family)
        XCTAssertTrue(FontManager.isAvailable(family), "\(family) must be installed first")
        let docx = try makeDOCX(font: family, text: "Embedding check")
        let pdf = try ConversionEngine.convert(docx, from: .docx, to: .pdf)
        let data = try Data(contentsOf: pdf)
        let text = String(data: data, encoding: .isoLatin1) ?? ""
        XCTAssertTrue(pdfFontNames(pdf).contains { $0.localizedCaseInsensitiveContains(family) }, "\(family) not used in PDF: \(pdfFontNames(pdf))")
        XCTAssertTrue(text.contains("FontFile"), "PDF does not embed font programs")
    }

    func testFontShowcaseUsesExpectedFontFaces() throws {
        try XCTSkipUnless(DocumentConversionService.locateLibreOffice() != nil, "LibreOffice not installed")
        try ensureFont("Inter")
        try ensureFont("Carlito")
        let fixture = try fixtureCopy("font_showcase.docx")
        let pdf = try ConversionEngine.convert(fixture, from: .docx, to: .pdf)
        let fonts = pdfFontNames(pdf)
        XCTAssertTrue(fonts.contains { $0.localizedCaseInsensitiveContains("Inter") }, "Aptos did not map to Inter: \(fonts)")
        XCTAssertTrue(fonts.contains { $0.localizedCaseInsensitiveContains("Carlito") }, "Calibri did not map to Carlito: \(fonts)")
        XCTAssertTrue(fonts.contains { $0.localizedCaseInsensitiveContains("Arial") || $0.localizedCaseInsensitiveContains("LiberationSans") }, "Arial missing: \(fonts)")
        XCTAssertTrue(fonts.contains { $0.localizedCaseInsensitiveContains("Times") || $0.localizedCaseInsensitiveContains("LiberationSerif") }, "Times New Roman missing: \(fonts)")
        XCTAssertTrue(fonts.contains { $0.localizedCaseInsensitiveContains("Bold") }, "Bold faces missing: \(fonts)")
        XCTAssertTrue(fonts.contains { $0.localizedCaseInsensitiveContains("Italic") }, "Italic faces missing: \(fonts)")
        let document = PDFDocument(url: pdf)
        XCTAssertNotNil(document)
        XCTAssertGreaterThanOrEqual(document?.pageCount ?? 0, 2)
        let text = document?.string ?? ""
        XCTAssertTrue(text.contains("FONT FIDELITY SHOWCASE"))
        XCTAssertTrue(text.contains("Two-Column Section"))
        XCTAssertTrue(text.contains("Special characters"))
    }

    func testProprietaryFontIsReportedAndReplacedWithOpenSubstitute() throws {
        try XCTSkipUnless(DocumentConversionService.locateLibreOffice() != nil, "LibreOffice not installed")
        try XCTSkipUnless(FontManager.isAvailable("Inter") || networkAvailable(), "Inter not obtainable")
        let docx = try makeDOCX(font: "Aptos", text: "Aptos proprietary sample")
        let report = FontManager.preflightFonts(for: docx)
        let issue = try XCTUnwrap(report.issues.first { $0.name == "Aptos" }, "Report: \(report.issues)")
        XCTAssertEqual(issue.proposedSubstitute, "Inter")
        XCTAssertFalse(issue.originalIsOpenSource)
        XCTAssertTrue(issue.reason.lowercased().contains("proprietary"), "Reason: \(issue.reason)")
    }

    func testParseFontInfo() throws {
        let fontURL = URL(fileURLWithPath: "/Applications/LibreOffice.app/Contents/Resources/fonts/truetype/Carlito-Regular.ttf")
        try XCTSkipUnless(FileManager.default.fileExists(atPath: fontURL.path), "Carlito unavailable")
        let data = try Data(contentsOf: fontURL)
        let info = try XCTUnwrap(FontManager.parseFontInfo(data))
        XCTAssertEqual(info.family, "Carlito")
        XCTAssertTrue(info.installable, "Carlito is OFL and installable")
    }

    func testEmbeddedFontExtractionFromDOCX() throws {
        let fontURL = URL(fileURLWithPath: "/Applications/LibreOffice.app/Contents/Resources/fonts/truetype/Carlito-Regular.ttf")
        try XCTSkipUnless(FileManager.default.fileExists(atPath: fontURL.path), "Carlito unavailable")
        let fontData = try Data(contentsOf: fontURL)
        let fontTable = """
        <?xml version="1.0" encoding="UTF-8" standalone="yes"?>
        <w:fonts xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main" xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships">
        <w:font w:name="Carlito"><w:embedRegular r:id="rId1"/></w:font>
        </w:fonts>
        """
        let fontRels = """
        <?xml version="1.0" encoding="UTF-8" standalone="yes"?>
        <Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">
        <Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/font" Target="fonts/font1.ttf"/>
        </Relationships>
        """
        let docx = try makeDOCX(
            font: "Carlito",
            text: "Embedded font text",
            extraFiles: [
                "word/fonts/font1.ttf": fontData,
                "word/fontTable.xml": Data(fontTable.utf8),
                "word/_rels/fontTable.xml.rels": Data(fontRels.utf8),
            ]
        )
        let extracted = FontManager.extractEmbeddedFonts(from: docx)
        XCTAssertTrue(extracted.contains { ($0.family ?? "").localizedCaseInsensitiveContains("Carlito") },
                      "Embedded fonts: \(extracted.map { $0.family ?? "?" })")
        let report = FontManager.preflightFonts(for: docx)
        XCTAssertTrue(report.embedded.contains { $0.localizedCaseInsensitiveContains("Carlito") },
                      "Embedded font should be reported: \(report.embedded)")
    }
}
