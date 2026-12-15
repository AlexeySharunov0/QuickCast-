import XCTest
import PDFKit
import CoreGraphics
import AppKit
@testable import QuickCastCore

/// Visual regression tests: convert realistic Office fixtures and compare the rendered
/// output against a reference render produced directly by LibreOffice. The tests skip
/// cleanly when LibreOffice is not installed.
final class VisualRegressionTests: XCTestCase {
    private var tempDir: URL!

    override func setUpWithError() throws {
        tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("QuickCastVisualTests-\(UUID().uuidString)", isDirectory: true)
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

    private func fixture(_ name: String) throws -> URL {
        let source = fixturesDir.appendingPathComponent(name)
        guard FileManager.default.fileExists(atPath: source.path) else {
            throw XCTSkip("Missing fixture \(name)")
        }
        // Work on a copy in the temp directory so conversion outputs never land in the
        // repository's fixture folder.
        let copy = tempDir.appendingPathComponent(name)
        try FileManager.default.copyItem(at: source, to: copy)
        return copy
    }

    private var hasLibreOffice: Bool { DocumentConversionService.locateLibreOffice() != nil }

    private func referencePDF(for url: URL) throws -> URL {
        guard let soffice = DocumentConversionService.locateLibreOffice() else {
            throw XCTSkip("LibreOffice not installed")
        }
        let out = tempDir.appendingPathComponent("ref-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
        let profile = out.appendingPathComponent("profile")
        let process = Process()
        process.executableURL = soffice
        process.arguments = [
            "-env:UserInstallation=file://\(profile.path)",
            "--headless", "--norestore", "--nolockcheck", "--nologo",
            "--convert-to", "pdf", "--outdir", out.path, url.path,
        ]
        let aliases = FontManager.conversionAliases(for: url)
        if let fontConfig = try? FontConfigBuilder.writeConfig(extraAliases: aliases) {
            var environment = ProcessInfo.processInfo.environment
            environment["FONTCONFIG_FILE"] = fontConfig.path
            process.environment = environment
        }
        try process.run()
        process.waitUntilExit()
        let pdf = out.appendingPathComponent(url.deletingPathExtension().lastPathComponent + ".pdf")
        guard FileManager.default.fileExists(atPath: pdf.path) else {
            throw XCTSkip("LibreOffice reference conversion failed")
        }
        return pdf
    }

    private func pages(_ pdf: URL) -> [CGImage] {
        guard let document = PDFDocument(url: pdf) else { return [] }
        var images: [CGImage] = []
        for index in 0..<document.pageCount {
            guard let page = document.page(at: index) else { continue }
            let bounds = page.bounds(for: .mediaBox)
            let size = NSSize(width: bounds.width * 2, height: bounds.height * 2)
            let thumb = page.thumbnail(of: size, for: .mediaBox)
            if let cg = thumb.cgImage(forProposedRect: nil, context: nil, hints: nil) {
                images.append(cg)
            }
        }
        return images
    }

    private func pixels(_ image: CGImage) -> [UInt8] {
        let width = image.width, height = image.height
        guard let context = CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return [] }
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        guard let data = context.data else { return [] }
        let pointer = data.assumingMemoryBound(to: UInt8.self)
        return Array(UnsafeBufferPointer(start: pointer, count: width * height * 4))
    }

    private func meanDiff(_ a: CGImage, _ b: CGImage) -> Double {
        let pa = pixels(a), pb = pixels(b)
        guard pa.count == pb.count, !pa.isEmpty else { return 255 }
        var sum = 0
        for index in stride(from: 0, to: pa.count, by: 4) {
            sum += abs(Int(pa[index]) - Int(pb[index]))
            sum += abs(Int(pa[index + 1]) - Int(pb[index + 1]))
            sum += abs(Int(pa[index + 2]) - Int(pb[index + 2]))
        }
        return Double(sum) / Double((pa.count / 4) * 3)
    }

    func testRichCVVisualFidelity() throws {
        try XCTSkipUnless(hasLibreOffice, "LibreOffice not installed")
        let docx = try fixture("rich_cv.docx")
        let converted = try ConversionEngine.convert(docx, from: .docx, to: .pdf)
        let reference = try referencePDF(for: docx)

        let refPages = pages(reference)
        let convPages = pages(converted)
        XCTAssertEqual(refPages.count, convPages.count, "Page count differs")
        XCTAssertGreaterThanOrEqual(convPages.count, 2, "CV should have 2 pages")

        for (index, pair) in zip(refPages, convPages).enumerated() {
            XCTAssertEqual(pair.0.width, pair.1.width, "Page \(index) width differs")
            XCTAssertEqual(pair.0.height, pair.1.height, "Page \(index) height differs")
            let diff = meanDiff(pair.0, pair.1)
            XCTAssertLessThan(diff, 2.0, "Page \(index) visual difference \(diff)")
        }

        let text = PDFDocument(url: converted)?.string ?? ""
        XCTAssertTrue(text.contains("JOHN DOE"), "Title missing")
        XCTAssertTrue(text.contains("Skills"), "Table header missing")
        XCTAssertTrue(text.contains("Experience"), "Table header missing")
        XCTAssertTrue(text.contains("References"), "Second page content missing")
    }

    func testFontShowcaseVisualFidelity() throws {
        try XCTSkipUnless(hasLibreOffice, "LibreOffice not installed")
        let docx = try fixture("font_showcase.docx")
        let converted = try ConversionEngine.convert(docx, from: .docx, to: .pdf)
        let reference = try referencePDF(for: docx)
        let refPages = pages(reference)
        let convPages = pages(converted)
        XCTAssertEqual(refPages.count, convPages.count, "Page count differs")
        XCTAssertGreaterThanOrEqual(convPages.count, 2, "Showcase should span at least two pages")
        for (index, pair) in zip(refPages, convPages).enumerated() {
            XCTAssertEqual(pair.0.width, pair.1.width, "Page \(index) width differs")
            XCTAssertEqual(pair.0.height, pair.1.height, "Page \(index) height differs")
            let diff = meanDiff(pair.0, pair.1)
            XCTAssertLessThan(diff, 2.0, "Page \(index) visual difference \(diff)")
        }
        let text = PDFDocument(url: converted)?.string ?? ""
        XCTAssertTrue(text.contains("FONT FIDELITY SHOWCASE"))
        XCTAssertTrue(text.contains("Two-Column Section"))
        XCTAssertTrue(text.contains("Special characters"))
    }

    func testRichSpreadsheetToPDF() throws {
        try XCTSkipUnless(hasLibreOffice, "LibreOffice not installed")
        let xlsx = try fixture("rich_sheet.xlsx")
        let pdf = try ConversionEngine.convert(xlsx, from: .xlsx, to: .pdf)
        let document = PDFDocument(url: pdf)
        XCTAssertNotNil(document)
        XCTAssertGreaterThanOrEqual(document?.pageCount ?? 0, 1)
        let text = document?.string ?? ""
        XCTAssertTrue(text.contains("Quarterly Report"), "Spreadsheet title missing")
        XCTAssertTrue(text.contains("Widgets"), "Spreadsheet data missing")
    }

    func testRichPresentationToPDF() throws {
        try XCTSkipUnless(hasLibreOffice, "LibreOffice not installed")
        let pptx = try fixture("rich_slides.pptx")
        let pdf = try ConversionEngine.convert(pptx, from: .pptx, to: .pdf)
        let document = PDFDocument(url: pdf)
        XCTAssertNotNil(document)
        XCTAssertGreaterThanOrEqual(document?.pageCount ?? 0, 2)
        let text = document?.string ?? ""
        XCTAssertTrue(text.contains("QuickCast"), "Slide title missing")
        XCTAssertTrue(text.contains("Layout preserved"), "Shape text missing")
    }

    func testDOCXToODTPreservesContent() throws {
        try XCTSkipUnless(hasLibreOffice, "LibreOffice not installed")
        let docx = try fixture("rich_cv.docx")
        let odt = try ConversionEngine.convert(docx, from: .docx, to: .odt)
        XCTAssertEqual(odt.pathExtension.lowercased(), "odt")
        let size = (try FileManager.default.attributesOfItem(atPath: odt.path)[.size] as? Int) ?? 0
        XCTAssertGreaterThan(size, 1000, "ODT output looks empty")
    }

    func testXLSXToCSV() throws {
        try XCTSkipUnless(hasLibreOffice, "LibreOffice not installed")
        let xlsx = try fixture("rich_sheet.xlsx")
        let csv = try ConversionEngine.convert(xlsx, from: .xlsx, to: .csv)
        let content = try String(contentsOf: csv, encoding: .utf8)
        XCTAssertTrue(content.contains("Widgets"), "CSV data missing")
    }
}
