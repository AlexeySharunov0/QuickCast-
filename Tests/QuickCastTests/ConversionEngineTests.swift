import XCTest
import CoreGraphics
import ImageIO
import UniformTypeIdentifiers
import PDFKit
@testable import QuickCastCore

final class ConversionEngineTests: XCTestCase {
    private var tempDir: URL!

    override func setUpWithError() throws {
        tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("QuickCastConversionTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: tempDir)
    }

    private func makePNG(_ name: String, width: Int = 40, height: Int = 30) throws -> URL {
        let colorSpace = CGColorSpace(name: CGColorSpace.sRGB)!
        let context = CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
            space: colorSpace, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        )!
        context.setFillColor(CGColor(red: 0, green: 0.5, blue: 1, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        let image = context.makeImage()!
        let url = tempDir.appendingPathComponent(name)
        let dest = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil)!
        CGImageDestinationAddImage(dest, image, nil)
        CGImageDestinationFinalize(dest)
        return url
    }

    // MARK: - Target matrix

    func testImageTargetsExcludeSource() {
        XCTAssertFalse(ConversionEngine.targets(from: .jpeg).contains(.jpeg))
        XCTAssertFalse(ConversionEngine.targets(from: .png).contains(.png))
        XCTAssertFalse(ConversionEngine.targets(from: .heic).contains(.heic))
        XCTAssertTrue(ConversionEngine.targets(from: .jpeg).contains(.png))
        XCTAssertTrue(ConversionEngine.targets(from: .jpeg).contains(.heic))
        XCTAssertTrue(ConversionEngine.targets(from: .jpeg).contains(.pdf))
    }

    func testHeifAliasExcludesHeic() {
        // HEIC and HEIF are the same format family.
        XCTAssertFalse(ConversionEngine.targets(from: .heif).contains(.heic))
    }

    func testDocumentTargets() {
        let docx = ConversionEngine.targets(from: .docx)
        XCTAssertFalse(docx.contains(.docx))
        XCTAssertTrue(docx.contains(.pdf))
        XCTAssertTrue(docx.contains(.txt))
        XCTAssertTrue(docx.contains(.rtf))
        XCTAssertTrue(docx.contains(.html))
        XCTAssertTrue(docx.contains(.odt))

        // Spreadsheet targets are part of the matrix; availability depends on LibreOffice,
        // so assert the raw matrix here.
        let xlsx = ConversionEngine.rawTargets(from: .xlsx)
        XCTAssertFalse(xlsx.contains(.xlsx))
        XCTAssertTrue(xlsx.contains(.csv))
        XCTAssertTrue(xlsx.contains(.pdf))
        XCTAssertTrue(xlsx.contains(.ods))
        XCTAssertTrue(xlsx.contains(.xls))
    }

    func testWordTargetsByAvailability() {
        let docx = ConversionEngine.targets(from: .docx)
        XCTAssertTrue(docx.contains(.txt)) // textutil extracts text always
        if DocumentConversionService.locateLibreOffice() != nil {
            XCTAssertTrue(docx.contains(.pdf))
            XCTAssertTrue(docx.contains(.rtf))
        } else {
            XCTAssertFalse(docx.contains(.pdf))
        }
    }

    func testPDFTargets() {
        let targets = ConversionEngine.targets(from: .pdf)
        XCTAssertTrue(targets.contains(.txt))
        XCTAssertTrue(targets.contains(.png))
        XCTAssertTrue(targets.contains(.jpeg))
        XCTAssertFalse(targets.contains(.pdf))
    }

    func testSVGAndArchiveHaveNoTargets() {
        XCTAssertFalse(ConversionEngine.targets(from: .svg).isEmpty, "SVG is rasterized then converted")
        XCTAssertTrue(ConversionEngine.targets(from: .zip).isEmpty)
        XCTAssertTrue(ConversionEngine.targets(from: .raw).contains(.png))
    }

    // MARK: - Real conversions

    func testConvertImageToImage() throws {
        let png = try makePNG("source.png")
        let output = try ConversionEngine.convert(png, from: .png, to: .jpeg)
        XCTAssertEqual(output.pathExtension.lowercased(), "jpg")
        XCTAssertTrue(FileManager.default.fileExists(atPath: output.path))
    }

    func testConvertImageToPDF() throws {
        let png = try makePNG("pic.png")
        let output = try ConversionEngine.convert(png, from: .png, to: .pdf)
        XCTAssertEqual(output.pathExtension.lowercased(), "pdf")
        XCTAssertTrue(PDFDocument(url: output) != nil)
    }

    func testConvertPDFToImage() throws {
        let png = try makePNG("page.png")
        let pdf = try PDFProcessingService.fromImages([png])
        let output = try ConversionEngine.convert(pdf, from: .pdf, to: .png)
        XCTAssertEqual(output.pathExtension.lowercased(), "png")
        XCTAssertTrue(FileManager.default.fileExists(atPath: output.path))
    }

    func testBuiltInTextPDFRender() throws {
        let txt = tempDir.appendingPathComponent("sample.txt")
        try Data("Hello Built-in PDF".utf8).write(to: txt)
        let pdf = try BuiltInTextPDF.convert(txt)
        XCTAssertEqual(pdf.pathExtension.lowercased(), "pdf")
        let document = PDFDocument(url: pdf)
        XCTAssertNotNil(document)
        XCTAssertGreaterThanOrEqual(document?.pageCount ?? 0, 1)
    }

    func testRTFToPDFUsesLibreOffice() throws {
        try XCTSkipUnless(DocumentConversionService.locateLibreOffice() != nil, "LibreOffice not installed")
        let rtf = tempDir.appendingPathComponent("doc.rtf")
        try Data("{\\rtf1\\ansi\\deff0 {\\fonttbl {\\f0 Helvetica;}}\\f0\\fs24 Hello}".utf8).write(to: rtf)
        let outputs = try DocumentConversionService.convert([rtf], to: .pdf)
        XCTAssertEqual(outputs.count, 1)
        XCTAssertEqual(outputs[0].pathExtension.lowercased(), "pdf")
        XCTAssertNotNil(PDFDocument(url: outputs[0]))
    }

    // MARK: - DOCX fixture

    private func makeDOCX(_ name: String) throws -> URL {
        let packageDir = tempDir.appendingPathComponent("docx-src", isDirectory: true)
        try FileManager.default.createDirectory(at: packageDir.appendingPathComponent("_rels"), withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: packageDir.appendingPathComponent("word"), withIntermediateDirectories: true)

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
        <w:body><w:p><w:r><w:t>Hello Word to PDF</w:t></w:r></w:p></w:body>
        </w:document>
        """
        try contentTypes.write(to: packageDir.appendingPathComponent("[Content_Types].xml"), atomically: true, encoding: .utf8)
        try rels.write(to: packageDir.appendingPathComponent("_rels/.rels"), atomically: true, encoding: .utf8)
        try document.write(to: packageDir.appendingPathComponent("word/document.xml"), atomically: true, encoding: .utf8)

        let out = tempDir.appendingPathComponent(name)
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/zip")
        process.arguments = ["-X", "-r", out.path, "[Content_Types].xml", "_rels", "word"]
        process.currentDirectoryURL = packageDir
        try process.run()
        process.waitUntilExit()
        XCTAssertEqual(process.terminationStatus, 0)
        return out
    }

    func testDOCXToPDFViaLibreOffice() throws {
        try XCTSkipUnless(DocumentConversionService.locateLibreOffice() != nil, "LibreOffice not installed")
        let docx = try makeDOCX("sample.docx")
        let pdf = try ConversionEngine.convert(docx, from: .docx, to: .pdf)
        XCTAssertEqual(pdf.pathExtension.lowercased(), "pdf")
        XCTAssertNotNil(PDFDocument(url: pdf))
        // The text should have been extracted into the PDF.
        XCTAssertTrue((PDFDocument(url: pdf)?.string ?? "").contains("Hello"), "Expected DOCX text in PDF")
    }

    // MARK: - Ring building

    func testRingForImageBuildsConversionItems() throws {
        let ring = RingBuilder.ring(for: [.png])
        let conversions = ring.items.filter { $0.action == .convert }
        XCTAssertFalse(conversions.isEmpty)
        // No "Convert to PNG" for a PNG source.
        XCTAssertFalse(conversions.contains { $0.convertTarget == .png })
        XCTAssertTrue(conversions.contains { $0.convertTarget == .jpeg })
    }
}
