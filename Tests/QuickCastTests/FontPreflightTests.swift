import XCTest
import PDFKit
@testable import QuickCastCore

final class FontPreflightTests: XCTestCase {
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
        let destination = tempDir.appendingPathComponent(name)
        try FileManager.default.copyItem(at: source, to: destination)
        return destination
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
        let output = tempDir.appendingPathComponent("font-test.docx")
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/zip")
        process.arguments = ["-X", "-r", output.path, "[Content_Types].xml", "_rels", "word"]
        process.currentDirectoryURL = directory
        try process.run()
        process.waitUntilExit()
        XCTAssertEqual(process.terminationStatus, 0)
        return output
    }

    // MARK: - Detection

    func testPreflightDetectsMissingFontsAndProposesReplacements() throws {
        try ensureFont("Inter")
        try ensureFont("Carlito")
        let fixture = try fixtureCopy("font_showcase.docx")
        let report = FontManager.preflightFonts(for: fixture)

        XCTAssertTrue(report.referenced.contains("Aptos"), "Referenced: \(report.referenced)")
        XCTAssertTrue(report.referenced.contains("Aptos Display"))
        XCTAssertTrue(report.referenced.contains("Calibri"))
        XCTAssertTrue(report.referenced.contains("Arial"))
        XCTAssertTrue(report.referenced.contains("Times New Roman"))

        let names = Set(report.issues.map(\.name))
        XCTAssertTrue(names.contains("Aptos"), "Issues: \(names)")
        XCTAssertTrue(names.contains("Aptos Display"))
        XCTAssertTrue(names.contains("Calibri"))
        if FontManager.isAvailable("Arial") {
            XCTAssertFalse(names.contains("Arial"))
        }
        if FontManager.isAvailable("Times New Roman") {
            XCTAssertFalse(names.contains("Times New Roman"))
        }

        let aptos = try XCTUnwrap(report.issues.first { $0.name == "Aptos" })
        XCTAssertEqual(aptos.proposedSubstitute, "Inter")
        XCTAssertFalse(aptos.candidateIsSubstitute, "Installation never installs a substitute as if it were the original")
        XCTAssertFalse(aptos.originalIsOpenSource)
        XCTAssertTrue(aptos.reason.lowercased().contains("proprietary"), "Reason: \(aptos.reason)")
        XCTAssertFalse(aptos.isInstallable, "Aptos is proprietary and must not be offered as an original install")
        XCTAssertTrue(aptos.substituteAvailable)
        XCTAssertFalse(aptos.missingStyles.isEmpty, "Missing style slots should be reported")

        let calibri = try XCTUnwrap(report.issues.first { $0.name == "Calibri" })
        XCTAssertEqual(calibri.proposedSubstitute, "Carlito")
        XCTAssertFalse(calibri.originalIsOpenSource)
        XCTAssertFalse(calibri.isInstallable, "Calibri is proprietary; Carlito is only an alternative")
    }

    func testPreflightDoesNotInstallAndInstallAvailableResolvesOpenFont() throws {
        let family = "Bitter"
        if FontManager.isAvailable(family) { throw XCTSkip("\(family) is already installed") }
        try XCTSkipUnless(networkAvailable(), "No network for Google Fonts")
        let docx = try makeDOCX(font: family, text: "Bitter font preflight test")
        let report = FontManager.preflightFonts(for: docx)
        let issue = try XCTUnwrap(report.issues.first { $0.name == family }, "Issues: \(report.issues)")
        XCTAssertTrue(issue.isInstallable, "Open font should be installable: \(issue)")
        XCTAssertEqual(issue.installCandidate, family)
        XCTAssertFalse(FontManager.isAvailable(family), "Preflight must not install fonts by itself")

        let result = FontManager.installAvailableFonts(for: report)
        XCTAssertNotNil(result.installedFiles[family], "Install result: \(result)")
        XCTAssertTrue(FontManager.isAvailable(family))

        let after = FontManager.preflightFonts(for: docx)
        XCTAssertFalse(after.issues.contains { $0.name == family }, "Resolved font should no longer be missing: \(after.issues)")
    }

    func testConversionDoesNotInstallFontsSilently() throws {
        try XCTSkipUnless(DocumentConversionService.locateLibreOffice() != nil, "LibreOffice not installed")
        let family = "Bitter"
        if FontManager.isAvailable(family) { throw XCTSkip("\(family) is already installed") }
        let docx = try makeDOCX(font: family, text: "No silent install")
        _ = try ConversionEngine.convert(docx, from: .docx, to: .pdf)
        XCTAssertFalse(FontManager.isAvailable(family), "Conversion must not install fonts without consent")
    }

    func testPreflightReportsEmbeddedFonts() throws {
        let fontURL = URL(fileURLWithPath: "/Applications/LibreOffice.app/Contents/Resources/fonts/truetype/Carlito-Regular.ttf")
        try XCTSkipUnless(FileManager.default.fileExists(atPath: fontURL.path), "Carlito unavailable")
        // Reuse the embedded-font builder from FontManagerTests' style: a minimal DOCX
        // with word/fontTable.xml + word/fonts/font1.ttf.
        let directory = tempDir.appendingPathComponent("embedded-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory.appendingPathComponent("_rels"), withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: directory.appendingPathComponent("word/fonts"), withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: directory.appendingPathComponent("word/_rels"), withIntermediateDirectories: true)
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
        let document = """
        <?xml version="1.0" encoding="UTF-8" standalone="yes"?>
        <w:document xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main">
        <w:body><w:p><w:r><w:rPr><w:rFonts w:ascii="Carlito" w:hAnsi="Carlito"/></w:rPr><w:t>Embedded font</w:t></w:r></w:p></w:body>
        </w:document>
        """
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
        try contentTypes.write(to: directory.appendingPathComponent("[Content_Types].xml"), atomically: true, encoding: .utf8)
        try rels.write(to: directory.appendingPathComponent("_rels/.rels"), atomically: true, encoding: .utf8)
        try document.write(to: directory.appendingPathComponent("word/document.xml"), atomically: true, encoding: .utf8)
        try fontTable.write(to: directory.appendingPathComponent("word/fontTable.xml"), atomically: true, encoding: .utf8)
        try fontRels.write(to: directory.appendingPathComponent("word/_rels/fontTable.xml.rels"), atomically: true, encoding: .utf8)
        try Data(contentsOf: fontURL).write(to: directory.appendingPathComponent("word/fonts/font1.ttf"))
        let output = tempDir.appendingPathComponent("embedded-font.docx")
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/zip")
        process.arguments = ["-X", "-r", output.path, "[Content_Types].xml", "_rels", "word"]
        process.currentDirectoryURL = directory
        try process.run()
        process.waitUntilExit()
        XCTAssertEqual(process.terminationStatus, 0)

        let report = FontManager.preflightFonts(for: output)
        XCTAssertTrue(report.embedded.contains(where: { $0.localizedCaseInsensitiveContains("Carlito") }), "Embedded: \(report.embedded)")
    }

    func testLegacyOfficeFontsAreDetected() throws {
        try XCTSkipUnless(DocumentConversionService.locateLibreOffice() != nil, "LibreOffice not installed")
        let docx = try fixtureCopy("rich_cv.docx")
        let doc = try ConversionEngine.convert(docx, from: .docx, to: .doc)
        let docReport = FontManager.preflightFonts(for: doc)
        XCTAssertFalse(docReport.referenced.isEmpty, "Legacy DOC fonts not detected")
        XCTAssertTrue(docReport.referenced.contains { $0.localizedCaseInsensitiveContains("Calibri") || $0.localizedCaseInsensitiveContains("Aptos") },
                      "Legacy DOC fonts: \(docReport.referenced)")

        let xlsx = try fixtureCopy("rich_sheet.xlsx")
        let xls = try ConversionEngine.convert(xlsx, from: .xlsx, to: .xls)
        XCTAssertFalse(FontManager.preflightFonts(for: xls).referenced.isEmpty, "Legacy XLS fonts not detected")

        let pptx = try fixtureCopy("rich_slides.pptx")
        let ppt = try ConversionEngine.convert(pptx, from: .pptx, to: .ppt)
        XCTAssertFalse(FontManager.preflightFonts(for: ppt).referenced.isEmpty, "Legacy PPT fonts not detected")
    }

    // MARK: - Policy

    func testFontPreflightPolicyCoversAllLayoutDocumentConversions() {
        let pairs: [(FileFormat, FileFormat)] = [
            (.doc, .docx), (.doc, .pdf), (.doc, .rtf),
            (.docx, .pdf), (.docx, .odt), (.docx, .rtf), (.docx, .html),
            (.odt, .docx), (.odt, .pdf),
            (.rtf, .docx), (.rtf, .pdf),
            (.pptx, .pdf), (.pptx, .odp),
            (.xlsx, .pdf), (.xlsx, .ods),
        ]
        for (source, target) in pairs {
            XCTAssertTrue(FontPreflightPolicy.requiresFontCheck(from: source, to: target),
                          "\(source.rawValue) → \(target.rawValue) must run the font preflight")
        }
        XCTAssertTrue(FontPreflightPolicy.requiresFontCheck(from: .docx, to: .txt) == false)
        XCTAssertFalse(FontPreflightPolicy.requiresFontCheck(from: .docx, to: .csv))
        XCTAssertFalse(FontPreflightPolicy.requiresFontCheck(from: .png, to: .pdf))
        XCTAssertFalse(FontPreflightPolicy.requiresFontCheck(from: .txt, to: .pdf))
    }
}
