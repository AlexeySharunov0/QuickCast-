import XCTest
import PDFKit
import AppKit
import CoreGraphics
import CoreText
import ImageIO
import UniformTypeIdentifiers
@testable import QuickCastCore

final class TextExtractionTests: XCTestCase {
    private var tempDir: URL!

    override func setUpWithError() throws {
        tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("QuickCastTextTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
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

    // MARK: - Helpers

    private func write(_ text: String, name: String) throws -> URL {
        let url = tempDir.appendingPathComponent(name)
        try text.write(to: url, atomically: true, encoding: .utf8)
        return url
    }

    private func makeTextImage(_ text: String, name: String) throws -> URL {
        let width = 1200, height = 240
        let context = CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        )!
        context.setFillColor(CGColor(gray: 1, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        let font = CTFontCreateWithName("Helvetica-Bold" as CFString, 64, nil)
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
        return url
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

    private func makeDOCX(_ text: String, name: String) throws -> URL {
        let directory = tempDir.appendingPathComponent("docx-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory.appendingPathComponent("_rels"), withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: directory.appendingPathComponent("word"), withIntermediateDirectories: true)
        let escaped = text.replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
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
        <w:body><w:p><w:r><w:t>\(escaped)</w:t></w:r></w:p></w:body>
        </w:document>
        """
        try contentTypes.write(to: directory.appendingPathComponent("[Content_Types].xml"), atomically: true, encoding: .utf8)
        try rels.write(to: directory.appendingPathComponent("_rels/.rels"), atomically: true, encoding: .utf8)
        try document.write(to: directory.appendingPathComponent("word/document.xml"), atomically: true, encoding: .utf8)
        let output = tempDir.appendingPathComponent(name)
        try zip(directory: directory, files: ["[Content_Types].xml", "_rels", "word"], output: output)
        return output
    }

    private func makeEPUB() throws -> URL {
        let directory = tempDir.appendingPathComponent("epub-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory.appendingPathComponent("META-INF"), withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: directory.appendingPathComponent("OEBPS"), withIntermediateDirectories: true)
        try "application/epub+zip".write(to: directory.appendingPathComponent("mimetype"), atomically: true, encoding: .utf8)
        let container = """
        <?xml version="1.0"?>
        <container version="1.0" xmlns="urn:oasis:names:tc:opendocument:xmlns:container">
        <rootfiles><rootfile full-path="OEBPS/content.opf" media-type="application/oebps-package+xml"/></rootfiles>
        </container>
        """
        let opf = """
        <?xml version="1.0"?>
        <package xmlns="http://www.idpf.org/2007/opf" version="3.0">
        <manifest><item id="c1" href="chapter1.xhtml" media-type="application/xhtml+xml"/></manifest>
        <spine><itemref idref="c1"/></spine>
        </package>
        """
        let chapter = """
        <?xml version="1.0"?>
        <html xmlns="http://www.w3.org/1999/xhtml"><body>
        <h1>Chapter One</h1><p>QuickCast eBook sample paragraph.</p>
        </body></html>
        """
        try container.write(to: directory.appendingPathComponent("META-INF/container.xml"), atomically: true, encoding: .utf8)
        try opf.write(to: directory.appendingPathComponent("OEBPS/content.opf"), atomically: true, encoding: .utf8)
        try chapter.write(to: directory.appendingPathComponent("OEBPS/chapter1.xhtml"), atomically: true, encoding: .utf8)
        let output = tempDir.appendingPathComponent("sample.epub")
        try zip(directory: directory, files: ["mimetype", "META-INF", "OEBPS"], output: output)
        return output
    }

    private func makeMOBI() throws -> URL {
        let text = "<html><body><h1>MOBI Sample</h1><p>MOBI text sample.</p></body></html>"
        let textData = Data(text.utf8)
        var data = Data(count: 78 + 2 * 8 + 16 + 40 + textData.count)
        data.replaceSubrange(0..<8, with: Data("TestBook".utf8))
        data.replaceSubrange(60..<64, with: Data("BOOK".utf8))
        data.replaceSubrange(64..<68, with: Data("MOBI".utf8))
        data[76] = 0; data[77] = 2
        let record0Offset = 78 + 2 * 8
        let record0Length = 16 + 40
        let record1Offset = record0Offset + record0Length
        func put32(_ value: Int, at offset: Int) {
            data[offset] = UInt8((value >> 24) & 0xFF)
            data[offset + 1] = UInt8((value >> 16) & 0xFF)
            data[offset + 2] = UInt8((value >> 8) & 0xFF)
            data[offset + 3] = UInt8(value & 0xFF)
        }
        func put16(_ value: Int, at offset: Int) {
            data[offset] = UInt8((value >> 8) & 0xFF)
            data[offset + 1] = UInt8(value & 0xFF)
        }
        put32(record0Offset, at: 78)
        put32(record1Offset, at: 86)
        put16(1, at: record0Offset + 0)                 // no compression
        put32(textData.count, at: record0Offset + 4)    // text length
        put16(1, at: record0Offset + 8)                 // records
        put16(4096, at: record0Offset + 10)             // record size
        data.replaceSubrange((record0Offset + 16)..<(record0Offset + 20), with: Data("MOBI".utf8))
        put32(40, at: record0Offset + 20)
        put32(65001, at: record0Offset + 28)            // UTF-8
        data.replaceSubrange((record0Offset + record0Length)..<(record0Offset + record0Length + textData.count), with: textData)
        let output = tempDir.appendingPathComponent("sample.mobi")
        try data.write(to: output)
        return output
    }

    // MARK: - Text formats

    func testPlainTextAndMarkupFormats() throws {
        let txt = try write("Hello QuickCast\nSecond line", name: "sample.txt")
        XCTAssertTrue(try TextExtractionService.extract(from: txt).text.contains("Second line"))

        let html = try write("<html><body><h1>Title</h1><p>Hello &amp; welcome</p></body></html>", name: "sample.html")
        let htmlText = try TextExtractionService.extract(from: html).text
        XCTAssertTrue(htmlText.contains("Title"))
        XCTAssertTrue(htmlText.contains("Hello & welcome"))

        let json = try write("{\"key\": \"value\", \"число\": 42}", name: "sample.json")
        XCTAssertTrue(try TextExtractionService.extract(from: json).text.contains("value"))

        let yaml = try write("name: QuickCast\nversion: 1", name: "sample.yaml")
        XCTAssertTrue(try TextExtractionService.extract(from: yaml).text.contains("QuickCast"))

        let xml = try write("<root><item>Alpha</item><item>Beta</item></root>", name: "sample.xml")
        let xmlText = try TextExtractionService.extract(from: xml).text
        XCTAssertTrue(xmlText.contains("Alpha") && xmlText.contains("Beta"))

        let sql = try write("SELECT name FROM users WHERE city = 'Berlin';", name: "query.sql")
        XCTAssertTrue(try TextExtractionService.extract(from: sql).text.contains("SELECT"))
    }

    func testMultilingualText() throws {
        let text = "Привет, мир! Это тест извлечения текста. 你好世界 — 语音测试。"
        let url = try write(text, name: "multilingual.md")
        let extracted = try TextExtractionService.extract(from: url).text
        XCTAssertTrue(extracted.contains("Привет, мир!"))
        XCTAssertTrue(extracted.contains("你好世界"))

        let docx = try makeDOCX("Привет из документа", name: "cyrillic.docx")
        let docText = try TextExtractionService.extract(from: docx).text
        XCTAssertTrue(docText.contains("Привет из документа"), "Cyrillic DOCX text lost: \(docText)")
    }

    func testLargeTextFile() throws {
        let lines = (0..<6000).map { "Line \($0): QuickCast extraction stress test." }.joined(separator: "\n")
        let url = try write(lines, name: "large.txt")
        let text = try TextExtractionService.extract(from: url).text
        XCTAssertTrue(text.contains("Line 5999"))
        XCTAssertGreaterThan(text.count, 200_000)
    }

    func testEmptyAndCorruptedFilesFail() throws {
        let empty = try write("", name: "empty.txt")
        XCTAssertThrowsError(try TextExtractionService.extract(from: empty)) { error in
            XCTAssertTrue(error.localizedDescription.contains("No text"), "Unexpected error: \(error.localizedDescription)")
        }
        let corrupt = tempDir.appendingPathComponent("broken.docx")
        try Data((0..<512).map { _ in UInt8.random(in: 0...255) }).write(to: corrupt)
        XCTAssertThrowsError(try TextExtractionService.extract(from: corrupt))
        let binary = tempDir.appendingPathComponent("unknown.bin")
        try Data([0x00, 0x01, 0x02, 0x03, 0x04, 0x05]).write(to: binary)
        XCTAssertThrowsError(try TextExtractionService.extract(from: binary))
    }

    // MARK: - Office documents

    func testRichDOCXExtraction() throws {
        let docx = try fixtureCopy("rich_cv.docx")
        let result = try TextExtractionService.extract(from: docx)
        XCTAssertEqual(result.engine, "OOXML")
        XCTAssertTrue(result.text.contains("JOHN DOE"))
        XCTAssertTrue(result.text.contains("Skills"), "Table text missing")
        XCTAssertTrue(result.text.contains("Experience"), "Table column missing")
        XCTAssertTrue(result.text.contains("Confidential CV"), "Footer text missing")
        XCTAssertTrue(result.text.contains("References"), "Second page text missing")
    }

    func testSpreadsheetExtraction() throws {
        let xlsx = try fixtureCopy("rich_sheet.xlsx")
        let result = try TextExtractionService.extract(from: xlsx)
        XCTAssertTrue(result.text.contains("Quarterly Report"))
        XCTAssertTrue(result.text.contains("Widgets"))
        XCTAssertTrue(result.text.contains("Gadgets"))
        XCTAssertTrue(result.text.contains("445"), "Total value missing")
        XCTAssertTrue(result.text.contains("Sheet: Report"), "Sheet name missing: \(result.text.prefix(120))")
    }

    func testPresentationExtraction() throws {
        let pptx = try fixtureCopy("rich_slides.pptx")
        let result = try TextExtractionService.extract(from: pptx)
        XCTAssertTrue(result.text.contains("QuickCast"))
        XCTAssertTrue(result.text.contains("Layout preserved"))
        XCTAssertTrue(result.text.contains("Second slide content"))
    }

    // MARK: - PDF, OCR

    func testPDFTextExtraction() throws {
        let txt = try write("QuickCast PDF text extraction verification sentence.", name: "pdf-source.txt")
        let pdf = try BuiltInTextPDF.convert(txt)
        let result = try TextExtractionService.extract(from: pdf)
        XCTAssertTrue(result.text.contains("QuickCast PDF text extraction"))
        XCTAssertEqual(result.engine, "PDFKit")
    }

    func testScannedPDFUsesVisionOCR() throws {
        let image = try makeTextImage("QuickCast OCR 2025", name: "scan.png")
        let pdf = try PDFProcessingService.fromImages([image])
        let result = try TextExtractionService.extract(from: pdf)
        XCTAssertTrue(result.engine.contains("OCR"), "Expected OCR engine, got \(result.engine)")
        XCTAssertTrue(result.text.lowercased().contains("quickcast"), "OCR text: \(result.text)")
    }

    func testImageOCR() throws {
        let image = try makeTextImage("QuickCast Vision OCR 2025", name: "ocr.png")
        let result = try TextExtractionService.extract(from: image)
        XCTAssertEqual(result.engine, "Vision OCR")
        XCTAssertTrue(result.text.lowercased().contains("quickcast"), "OCR text: \(result.text)")
        XCTAssertTrue(result.text.contains("2025"))
    }

    // MARK: - Ebooks

    func testEPUBExtraction() throws {
        let epub = try makeEPUB()
        let result = try TextExtractionService.extract(from: epub)
        XCTAssertTrue(result.text.contains("Chapter One"))
        XCTAssertTrue(result.text.contains("QuickCast eBook sample"))
    }

    func testMOBIExtraction() throws {
        let mobi = try makeMOBI()
        let result = try TextExtractionService.extract(from: mobi)
        XCTAssertTrue(result.text.contains("MOBI Sample"))
        XCTAssertTrue(result.text.contains("MOBI text sample"))
    }

    // MARK: - Archives

    func testArchiveRecursiveExtraction() throws {
        let directory = tempDir.appendingPathComponent("archive-src-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try "Archive note content".write(to: directory.appendingPathComponent("note.txt"), atomically: true, encoding: .utf8)
        try FileManager.default.copyItem(at: try fixtureCopy("rich_cv.docx"), to: directory.appendingPathComponent("cv.docx"))
        try Data([0x00, 0x01, 0x02]).write(to: directory.appendingPathComponent("binary.dat"))
        let archive = tempDir.appendingPathComponent("bundle.zip")
        try zip(directory: directory, files: ["note.txt", "cv.docx", "binary.dat"], output: archive)
        let result = try TextExtractionService.extract(from: archive)
        XCTAssertTrue(result.text.contains("Archive note content"))
        XCTAssertTrue(result.text.contains("JOHN DOE"))
        XCTAssertTrue(result.warnings.contains { $0.contains("binary.dat") && $0.contains("skipped") })
    }

    func test7ZipArchiveExtraction() throws {
        guard let tool = FFmpegSupport.locate("7zz", extra: ["/opt/homebrew/bin/7zz", "/opt/homebrew/bin/7z"]) else {
            throw XCTSkip("7-Zip not installed")
        }
        let directory = tempDir.appendingPathComponent("7z-src-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let inside = directory.appendingPathComponent("inside.txt")
        try "SevenZip archive content".write(to: inside, atomically: true, encoding: .utf8)
        let archive = tempDir.appendingPathComponent("bundle.7z")
        let result = try FFmpegSupport.run(tool, arguments: ["a", "-y", archive.path, inside.path])
        XCTAssertEqual(result.status, 0, result.stderrText)
        let extracted = try TextExtractionService.extract(from: archive)
        XCTAssertTrue(extracted.text.contains("SevenZip archive content"))
    }

    // MARK: - Audio / video

    func testAudioTranscription() throws {
        try XCTSkipUnless(SpeechTranscriptionService.isAvailable, "whisper.cpp not installed")
        try XCTSkipUnless(FileManager.default.isExecutableFile(atPath: "/usr/bin/say"), "say unavailable")
        let audio = tempDir.appendingPathComponent("speech.aiff")
        let say = try FFmpegSupport.run(URL(fileURLWithPath: "/usr/bin/say"), arguments: [
            "-v", "Samantha", "-o", audio.path, "QuickCast local transcription test.",
        ])
        try XCTSkipUnless(say.status == 0 && FileManager.default.fileExists(atPath: audio.path), "say failed")
        let result = try TextExtractionService.extract(from: audio)
        XCTAssertEqual(result.engine, "Whisper (whisper.cpp)")
        XCTAssertTrue(result.text.lowercased().contains("quickcast"), "Transcript: \(result.text)")
    }

    func testVideoTranscriptionAndOnScreenOCR() throws {
        try XCTSkipUnless(SpeechTranscriptionService.isAvailable, "whisper.cpp not installed")
        guard let ffmpeg = FFmpegSupport.ffmpeg() else { throw XCTSkip("ffmpeg unavailable") }
        try XCTSkipUnless(FileManager.default.isExecutableFile(atPath: "/usr/bin/say"), "say unavailable")
        let image = try makeTextImage("QuickCast Frame Text", name: "frame.png")
        let audio = tempDir.appendingPathComponent("speech.aiff")
        let say = try FFmpegSupport.run(URL(fileURLWithPath: "/usr/bin/say"), arguments: [
            "-v", "Samantha", "-o", audio.path, "QuickCast video transcription test.",
        ])
        try XCTSkipUnless(say.status == 0, "say failed")
        let video = tempDir.appendingPathComponent("sample.mp4")
        let result = try FFmpegSupport.run(ffmpeg, arguments: [
            "-nostdin", "-y", "-hide_banner", "-loglevel", "error",
            "-loop", "1", "-i", image.path, "-i", audio.path,
            "-shortest", "-t", "4", "-c:v", "libx264", "-pix_fmt", "yuv420p", "-c:a", "aac", video.path,
        ])
        try XCTSkipUnless(result.status == 0, "ffmpeg failed: \(result.stderrText)")
        let extracted = try TextExtractionService.extract(from: video)
        XCTAssertTrue(extracted.text.lowercased().contains("quickcast"), "Extracted: \(extracted.text)")
    }

    // MARK: - Batch

    func testBatchExtractionReportsFailures() throws {
        let good = try write("Batch extraction text", name: "good.txt")
        let bad = tempDir.appendingPathComponent("bad.docx")
        try Data((0..<256).map { _ in UInt8.random(in: 0...255) }).write(to: bad)
        let batch = TextExtractionService.extractBatch([good, bad])
        XCTAssertEqual(batch.outputs.count, 1)
        XCTAssertEqual(batch.failures.count, 1)
        XCTAssertTrue(batch.failures[0].contains("bad.docx"))
        let output = batch.outputs[0]
        XCTAssertEqual(output.pathExtension, "txt")
        XCTAssertTrue(try String(contentsOf: output, encoding: .utf8).contains("Batch extraction text"))
        XCTAssertTrue(FileManager.default.fileExists(atPath: good.path), "Original must not be overwritten")
    }
}
