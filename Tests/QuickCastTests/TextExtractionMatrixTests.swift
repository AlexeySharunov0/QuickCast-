import XCTest
import PDFKit
import AppKit
import CoreGraphics
import CoreText
import ImageIO
import UniformTypeIdentifiers
@testable import QuickCastCore

final class TextExtractionMatrixTests: XCTestCase {
    private var tempDir: URL!

    override func setUpWithError() throws {
        tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("QuickCastTextMatrix-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        TextExtractionService.iWorkAutomationEnabled = true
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

    private func write(_ text: String, name: String) throws -> URL {
        let url = tempDir.appendingPathComponent(name)
        try text.write(to: url, atomically: true, encoding: .utf8)
        return url
    }

    private func makeTextImage(_ text: String, name: String) throws -> (url: URL, image: CGImage) {
        let width = 1400, height = 260
        let context = CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        )!
        context.setFillColor(CGColor(gray: 1, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        let font = CTFontCreateWithName("Helvetica-Bold" as CFString, 72, nil)
        let attributes: [NSAttributedString.Key: Any] = [
            NSAttributedString.Key(kCTFontAttributeName as String): font,
            NSAttributedString.Key(kCTForegroundColorAttributeName as String): CGColor(gray: 0, alpha: 1),
        ]
        let line = CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: attributes))
        context.textPosition = CGPoint(x: 30, y: 90)
        CTLineDraw(line, context)
        let image = context.makeImage()!
        let url = tempDir.appendingPathComponent(name)
        let destination = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil)!
        CGImageDestinationAddImage(destination, image, nil)
        XCTAssertTrue(CGImageDestinationFinalize(destination))
        return (url, image)
    }

    private func zip(directory: URL, files: [String], output: URL) throws {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/zip")
        process.arguments = ["-X", "-r", output.path] + files
        process.currentDirectoryURL = directory
        try process.run()
        process.waitUntilExit()
        XCTAssertEqual(process.terminationStatus, 0)
    }

    private func requireLibreOffice() throws {
        try XCTSkipUnless(DocumentConversionService.locateLibreOffice() != nil, "LibreOffice not installed")
    }

    // MARK: - Legacy Office conversions

    func testLegacyAndODTWordFormats() throws {
        try requireLibreOffice()
        let docx = try fixtureCopy("rich_cv.docx")
        for target in [FileFormat.odt, .rtf, .doc] {
            let converted = try ConversionEngine.convert(docx, from: .docx, to: target)
            let result = try TextExtractionService.extract(from: converted)
            XCTAssertTrue(result.text.contains("JOHN DOE"), "\(target.rawValue) extraction failed: \(result.text.prefix(160))")
            XCTAssertTrue(result.text.contains("Skills"), "\(target.rawValue) lost table text")
            XCTAssertFalse(result.engine.isEmpty)
        }
    }

    func testLegacyAndODFSpreadsheetFormats() throws {
        try requireLibreOffice()
        let xlsx = try fixtureCopy("rich_sheet.xlsx")
        for target in [FileFormat.ods, .xls, .csv] {
            let converted = try ConversionEngine.convert(xlsx, from: .xlsx, to: target)
            let result = try TextExtractionService.extract(from: converted)
            XCTAssertTrue(result.text.contains("Widgets"), "\(target.rawValue): \(result.text.prefix(200))")
            XCTAssertTrue(result.text.contains("445"), "\(target.rawValue) lost numeric cell")
            if target == .ods {
                XCTAssertTrue(result.text.contains("Sheet: Report"), "ODS sheet name missing: \(result.text.prefix(200))")
            }
        }
    }

    func testLegacyAndODPPresentationFormats() throws {
        try requireLibreOffice()
        let pptx = try fixtureCopy("rich_slides.pptx")
        for target in [FileFormat.odp, .ppt] {
            let converted = try ConversionEngine.convert(pptx, from: .pptx, to: target)
            let result = try TextExtractionService.extract(from: converted)
            XCTAssertTrue(result.text.contains("QuickCast"), "\(target.rawValue): \(result.text.prefix(200))")
            XCTAssertTrue(result.text.contains("Second slide content"), "\(target.rawValue) lost later slides")
        }
    }

    // MARK: - Structured formats and structure preservation

    func testHTMLHeadingsAndListsAreMarked() throws {
        let html = try write("""
        <html><body><h1>Section Heading</h1><p>Paragraph one.</p><ul><li>First item</li><li>Second item</li></ul></body></html>
        """, name: "structure.html")
        let result = try TextExtractionService.extract(from: html)
        XCTAssertTrue(result.text.contains("# Section Heading"), result.text)
        XCTAssertTrue(result.text.contains("- First item"), result.text)
        XCTAssertTrue(result.text.contains("- Second item"), result.text)
        XCTAssertTrue(result.text.contains("Paragraph one."))
    }

    func testEPUBHeadingsPreserved() throws {
        // The EPUB generated by the existing suite is exercised elsewhere; build a tiny
        // one here with a heading and nested chapters to verify structure markers.
        let directory = tempDir.appendingPathComponent("epub-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory.appendingPathComponent("META-INF"), withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: directory.appendingPathComponent("OEBPS"), withIntermediateDirectories: true)
        try "application/epub+zip".write(to: directory.appendingPathComponent("mimetype"), atomically: true, encoding: .utf8)
        try """
        <?xml version="1.0"?><container version="1.0" xmlns="urn:oasis:names:tc:opendocument:xmlns:container">
        <rootfiles><rootfile full-path="OEBPS/content.opf" media-type="application/oebps-package+xml"/></rootfiles></container>
        """.write(to: directory.appendingPathComponent("META-INF/container.xml"), atomically: true, encoding: .utf8)
        try """
        <?xml version="1.0"?><package xmlns="http://www.idpf.org/2007/opf" version="3.0">
        <manifest><item id="c1" href="chapter1.xhtml" media-type="application/xhtml+xml"/></manifest>
        <spine><itemref idref="c1"/></spine></package>
        """.write(to: directory.appendingPathComponent("OEBPS/content.opf"), atomically: true, encoding: .utf8)
        try """
        <?xml version="1.0"?><html xmlns="http://www.w3.org/1999/xhtml"><body>
        <h2>Book Heading</h2><p>EPUB Привет sentence.</p></body></html>
        """.write(to: directory.appendingPathComponent("OEBPS/chapter1.xhtml"), atomically: true, encoding: .utf8)
        let epub = tempDir.appendingPathComponent("matrix.epub")
        try zip(directory: directory, files: ["mimetype", "META-INF", "OEBPS"], output: epub)
        let result = try TextExtractionService.extract(from: epub)
        XCTAssertTrue(result.text.contains("## Book Heading"), result.text)
        XCTAssertTrue(result.text.contains("EPUB Привет sentence."))
    }

    // MARK: - iWork

    private func makeLegacyIWork(format: String, content: String) throws -> URL {
        let directory = tempDir.appendingPathComponent("iwork-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try content.write(to: directory.appendingPathComponent("index.xml"), atomically: true, encoding: .utf8)
        let output = tempDir.appendingPathComponent("legacy.\(format)")
        try zip(directory: directory, files: ["index.xml"], output: output)
        return output
    }

    func testLegacyXMLIWorkPackagesExtractText() throws {
        for (format, name) in [("pages", "Pages"), ("numbers", "Numbers"), ("keynote", "Keynote")] {
            let xml = "<document><text>Legacy \(name) content — Привет</text></document>"
            let url = try makeLegacyIWork(format: format, content: xml)
            let result = try TextExtractionService.extract(from: url)
            XCTAssertTrue(result.text.contains("Legacy \(name) content"), "\(format): \(result.text)")
            XCTAssertTrue(result.text.contains("Привет"))
            XCTAssertEqual(result.engine, "iWork XML")
        }
    }

    func testModernIWorkWithoutAutomationReportsClearLimitation() throws {
        let directory = tempDir.appendingPathComponent("modern-iwork-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory.appendingPathComponent("Index"), withIntermediateDirectories: true)
        try Data([0x00, 0x01, 0x02]).write(to: directory.appendingPathComponent("Index/Document.iwa"))
        let url = tempDir.appendingPathComponent("modern.numbers")
        try zip(directory: directory, files: ["Index"], output: url)
        TextExtractionService.iWorkAutomationEnabled = false
        XCTAssertThrowsError(try TextExtractionService.extract(from: url)) { error in
            let message = error.localizedDescription
            XCTAssertTrue(message.localizedCaseInsensitiveContains("automation") || message.localizedCaseInsensitiveContains("permission"),
                          "Expected clear Automation limitation, got: \(message)")
        }
        let appInstalled = FileManager.default.fileExists(atPath: "/Applications/Numbers.app")
        XCTAssertEqual(TextExtractionService.supports(.numbers), appInstalled)
        XCTAssertEqual(TextExtractionService.supports(.pages), FileManager.default.fileExists(atPath: "/Applications/Pages.app"))
        XCTAssertEqual(TextExtractionService.supports(.keynote), FileManager.default.fileExists(atPath: "/Applications/Keynote.app"))
    }

    // MARK: - Images and multilingual OCR

    func testOCRWorksAcrossSupportedImageFormats() throws {
        let text = "QuickCast OCR 2025"
        let base = try makeTextImage(text, name: "ocr-source.png")
        let targets: [(UTType, String)] = [
            (.png, "png"), (.jpeg, "jpg"), (.tiff, "tiff"), (.bmp, "bmp"),
            (.gif, "gif"), (.heic, "heic"), (.webP, "webp"),
        ]
        var tested: [String] = []
        for (type, ext) in targets {
            let url = tempDir.appendingPathComponent("ocr-matrix.\(ext)")
            var encoded = false
            if let destination = CGImageDestinationCreateWithURL(url as CFURL, type.identifier as CFString, 1, nil) {
                CGImageDestinationAddImage(destination, base.image, nil)
                encoded = CGImageDestinationFinalize(destination) && FileManager.default.fileExists(atPath: url.path)
            }
            if !encoded, ext == "webp", let ffmpeg = FFmpegSupport.ffmpeg() {
                let converted = try FFmpegSupport.run(ffmpeg, arguments: [
                    "-nostdin", "-y", "-hide_banner", "-loglevel", "error", "-i", base.url.path, url.path,
                ])
                encoded = converted.status == 0 && FileManager.default.fileExists(atPath: url.path)
            }
            guard encoded else { continue }
            let result = try TextExtractionService.extract(from: url)
            XCTAssertEqual(result.engine, "Vision OCR")
            XCTAssertTrue(result.text.lowercased().contains("quickcast"), "\(ext) OCR failed: \(result.text)")
            XCTAssertTrue(result.text.contains("2025"), "\(ext) lost digits: \(result.text)")
            tested.append(ext)
        }
        XCTAssertTrue(tested.contains("png"))
        XCTAssertTrue(tested.contains("jpg"))
        XCTAssertTrue(tested.contains("tiff"))
        XCTAssertTrue(tested.contains("bmp"))
        XCTAssertTrue(tested.contains("gif"))
        XCTAssertTrue(tested.contains("heic"))
        if FFmpegSupport.isAvailable {
            XCTAssertTrue(tested.contains("webp"), "WebP OCR requires the FFmpeg fallback on this Mac")
        }
    }

    func testOCRCyrillicAndLatinMixedText() throws {
        let image = try makeTextImage("Привет мир QuickCast", name: "ocr-cyrillic.png")
        let result = try TextExtractionService.extract(from: image.url)
        XCTAssertTrue(result.text.localizedCaseInsensitiveContains("quickcast"), "OCR: \(result.text)")
        XCTAssertTrue(result.text.contains("Привет") || result.text.contains("Пpивeт"), "Cyrillic OCR failed: \(result.text)")
    }

    // MARK: - PDF

    func testMixedDigitalAndScannedPDFUsesOCROnlyForScannedPage() throws {
        let textSource = try write("DigitalPageText extractor sentinel.", name: "digital.txt")
        let digitalURL = try BuiltInTextPDF.convert(textSource)
        let image = try makeTextImage("ScannedPageText QuickCast", name: "page-scan.png")
        let scannedURL = try PDFProcessingService.fromImages([image.url])
        let combined = PDFDocument()
        if let digital = PDFDocument(url: digitalURL), let page = digital.page(at: 0) {
            combined.insert(page, at: combined.pageCount)
        }
        if let scanned = PDFDocument(url: scannedURL), let page = scanned.page(at: 0) {
            combined.insert(page, at: combined.pageCount)
        }
        let output = tempDir.appendingPathComponent("mixed.pdf")
        XCTAssertTrue(combined.write(to: output))
        let result = try TextExtractionService.extract(from: output)
        XCTAssertTrue(result.text.contains("DigitalPageText"), "Digital page missing: \(result.text)")
        XCTAssertTrue(result.text.lowercased().contains("scannedpagetext"), "Scanned page OCR missing: \(result.text)")
        XCTAssertTrue(result.engine.contains("partial"), "Expected partial OCR engine, got \(result.engine)")
        XCTAssertFalse(result.warnings.isEmpty)
    }

    func testEncryptedPDFReportsClearError() throws {
        let source = try write("Locked text sentinel.", name: "locked.txt")
        let pdf = try BuiltInTextPDF.convert(source)
        let protected = try PDFProcessingService.encrypt(pdf, password: "secret")
        XCTAssertThrowsError(try TextExtractionService.extract(from: protected)) { error in
            let message = error.localizedDescription
            XCTAssertTrue(message.localizedCaseInsensitiveContains("password-protected")
                          || message.localizedCaseInsensitiveContains("password"), message)
        }
        XCTAssertThrowsError(try PDFProcessingService.extractText(protected)) { error in
            XCTAssertTrue(error.localizedDescription.localizedCaseInsensitiveContains("password"), error.localizedDescription)
        }
    }

    func testCorruptedPDFFailsGracefully() throws {
        let bad = tempDir.appendingPathComponent("corrupt.pdf")
        try Data("not a valid PDF %PDF-1.4".utf8).write(to: bad)
        XCTAssertThrowsError(try TextExtractionService.extract(from: bad))
    }

    // MARK: - Unicode and empty/corrupt Office

    func testUnicodeAcrossOfficeFormats() throws {
        try requireLibreOffice()
        let text = "Привет 你好 مرحبا Ω QuickCast"
        let txt = try write(text, name: "unicode.txt")
        let docx = try ConversionEngine.convert(txt, from: .txt, to: .docx)
        let odt = try ConversionEngine.convert(docx, from: .docx, to: .odt)
        let csv = try write("Привет,你好,مرحبا,QuickCast", name: "unicode.csv")
        let xlsx = try ConversionEngine.convert(csv, from: .csv, to: .xlsx)
        for (url, format) in [(docx, FileFormat.docx), (odt, .odt), (xlsx, .xlsx)] {
            let result = try TextExtractionService.extract(from: url, format: format)
            XCTAssertTrue(result.text.contains("Привет"), "\(format.rawValue) lost Cyrillic")
            XCTAssertTrue(result.text.contains("你好"), "\(format.rawValue) lost Chinese")
            XCTAssertTrue(result.text.contains("مرحبا"), "\(format.rawValue) lost Arabic")
        }
    }

    func testEmptyOfficeDocumentFailsExplicitly() throws {
        let directory = tempDir.appendingPathComponent("empty-docx-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory.appendingPathComponent("_rels"), withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: directory.appendingPathComponent("word"), withIntermediateDirectories: true)
        try """
        <?xml version="1.0" encoding="UTF-8"?><Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">
        <Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/>
        <Default Extension="xml" ContentType="application/xml"/>
        <Override PartName="/word/document.xml" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.document.main+xml"/>
        </Types>
        """.write(to: directory.appendingPathComponent("[Content_Types].xml"), atomically: true, encoding: .utf8)
        try """
        <?xml version="1.0" encoding="UTF-8"?><Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">
        <Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="word/document.xml"/>
        </Relationships>
        """.write(to: directory.appendingPathComponent("_rels/.rels"), atomically: true, encoding: .utf8)
        try """
        <?xml version="1.0" encoding="UTF-8"?><w:document xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main"><w:body><w:p/></w:body></w:document>
        """.write(to: directory.appendingPathComponent("word/document.xml"), atomically: true, encoding: .utf8)
        let url = tempDir.appendingPathComponent("empty.docx")
        try zip(directory: directory, files: ["[Content_Types].xml", "_rels", "word"], output: url)
        XCTAssertThrowsError(try TextExtractionService.extract(from: url))
    }
}
