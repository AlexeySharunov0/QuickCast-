import XCTest
import PDFKit
import ImageIO
import UniformTypeIdentifiers
@testable import QuickCastCore

/// Exercises every advertised conversion from realistic fixtures and validates the
/// resulting file with a real reader (PDFKit, ImageIO, text extraction, ffprobe).
final class ConversionMatrixTests: XCTestCase {
    private var tempDir: URL!

    override func setUpWithError() throws {
        tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("QuickCastMatrixTests-\(UUID().uuidString)", isDirectory: true)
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

    private func fixtureCopy(_ name: String, as newName: String? = nil) throws -> URL {
        let source = fixturesDir.appendingPathComponent(name)
        guard FileManager.default.fileExists(atPath: source.path) else { throw XCTSkip("Missing fixture \(name)") }
        let destination = tempDir.appendingPathComponent(newName ?? name)
        try FileManager.default.copyItem(at: source, to: destination)
        return destination
    }

    private var hasLibreOffice: Bool { DocumentConversionService.locateLibreOffice() != nil }

    private func validateTextOutput(_ output: URL, target: FileFormat, contains needle: String, file: StaticString = #filePath, line: UInt = #line) throws {
        func normalize(_ value: String) -> String {
            value.replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
                .trimmingCharacters(in: .whitespacesAndNewlines)
        }
        let extracted: String
        if target == .pdf {
            let document = PDFDocument(url: output)
            XCTAssertNotNil(document, "Unreadable PDF", file: file, line: line)
            extracted = document?.string ?? ""
        } else if target.username == "txt" || target.username == "csv" {
            extracted = try TextExtractionService.extract(from: output, format: target).text
        } else {
            extracted = try TextExtractionService.extract(from: output).text
        }
        XCTAssertTrue(normalize(extracted).contains(normalize(needle)),
                      "Text missing in .\(target.rawValue): \(extracted.prefix(200))", file: file, line: line)
        let size = (try FileManager.default.attributesOfItem(atPath: output.path)[.size] as? Int) ?? 0
        let minimumSize = target == .csv ? 20 : 200
        XCTAssertGreaterThan(size, minimumSize, "Output too small for .\(target.rawValue)", file: file, line: line)
    }

    // MARK: - Images

    func testEveryAdvertisedImageTargetIsValid() throws {
        let png = try fixtureCopy("embed.png")
        let targets = ConversionEngine.targets(from: .png)
        XCTAssertTrue(targets.contains(.jpeg))
        XCTAssertTrue(targets.contains(.heic))
        XCTAssertTrue(targets.contains(.webp))
        XCTAssertTrue(targets.contains(.tiff))
        XCTAssertTrue(targets.contains(.pdf))
        for target in targets {
            let output = try ConversionEngine.convert(png, from: .png, to: target)
            XCTAssertTrue(FileManager.default.fileExists(atPath: output.path))
            if target == .pdf {
                XCTAssertNotNil(PDFDocument(url: output))
                continue
            }
            guard let source = CGImageSourceCreateWithURL(output as CFURL, nil) else {
                XCTFail("ImageIO cannot read .\(target.rawValue) output")
                continue
            }
            let expectedType = UTType(filenameExtension: target == .jpeg ? "jpg" : target.rawValue)?.identifier
            XCTAssertEqual(CGImageSourceGetType(source) as String?, expectedType, "Wrong format for .\(target.rawValue)")
            let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any]
            XCTAssertEqual(properties?[kCGImagePropertyPixelWidth] as? Int, 320)
            XCTAssertEqual(properties?[kCGImagePropertyPixelHeight] as? Int, 140)
        }
    }

    // MARK: - Documents

    func testDOCXAdvertisedTargets() throws {
        try XCTSkipUnless(hasLibreOffice, "LibreOffice not installed")
        let docx = try fixtureCopy("rich_cv.docx")
        let targets = ConversionEngine.targets(from: .docx)
        XCTAssertEqual(Set(targets), Set([.pdf, .txt, .rtf, .html, .odt, .doc]), "Unexpected DOCX matrix: \(targets)")
        for target in targets {
            let output = try ConversionEngine.convert(docx, from: .docx, to: target)
            try validateTextOutput(output, target: target, contains: "JOHN DOE")
        }
    }

    func testDOCLegacyRoundTripMatrix() throws {
        try XCTSkipUnless(hasLibreOffice, "LibreOffice not installed")
        let docx = try fixtureCopy("rich_cv.docx")
        let doc = try ConversionEngine.convert(docx, from: .docx, to: .doc)
        let targets = ConversionEngine.targets(from: .doc)
        XCTAssertEqual(Set(targets), Set([.pdf, .txt, .rtf, .html, .docx, .odt]))
        for target in targets {
            let output = try ConversionEngine.convert(doc, from: .doc, to: target)
            try validateTextOutput(output, target: target, contains: "JOHN DOE")
        }
    }

    func testSpreadsheetAdvertisedTargets() throws {
        try XCTSkipUnless(hasLibreOffice, "LibreOffice not installed")
        let xlsx = try fixtureCopy("rich_sheet.xlsx")
        let targets = ConversionEngine.targets(from: .xlsx)
        XCTAssertEqual(Set(targets), Set([.pdf, .csv, .xls, .ods]), "Unexpected XLSX matrix: \(targets)")
        for target in targets {
            let output = try ConversionEngine.convert(xlsx, from: .xlsx, to: target)
            try validateTextOutput(output, target: target, contains: "Widgets")
        }
        let xls = try ConversionEngine.convert(xlsx, from: .xlsx, to: .xls)
        for target in ConversionEngine.targets(from: .xls) {
            let output = try ConversionEngine.convert(xls, from: .xls, to: target)
            try validateTextOutput(output, target: target, contains: "Widgets")
        }
    }

    func testPresentationAdvertisedTargets() throws {
        try XCTSkipUnless(hasLibreOffice, "LibreOffice not installed")
        let pptx = try fixtureCopy("rich_slides.pptx")
        let targets = ConversionEngine.targets(from: .pptx)
        XCTAssertEqual(Set(targets), Set([.pdf, .ppt, .odp]), "Unexpected PPTX matrix: \(targets)")
        for target in targets {
            let output = try ConversionEngine.convert(pptx, from: .pptx, to: target)
            try validateTextOutput(output, target: target, contains: "QuickCast")
        }
        let ppt = try ConversionEngine.convert(pptx, from: .pptx, to: .ppt)
        for target in ConversionEngine.targets(from: .ppt) {
            let output = try ConversionEngine.convert(ppt, from: .ppt, to: target)
            try validateTextOutput(output, target: target, contains: "QuickCast")
        }
    }

    // MARK: - PDF

    func testPDFAdvertisedTargetsIsValid() throws {
        let text = "QuickCast PDF matrix test sentence."
        let txt = tempDir.appendingPathComponent("pdf-source.txt")
        try text.write(to: txt, atomically: true, encoding: .utf8)
        let pdf = try BuiltInTextPDF.convert(txt)
        let targets = ConversionEngine.targets(from: .pdf)
        XCTAssertEqual(Set(targets), Set([.txt, .png, .jpeg]))
        for target in targets {
            let output = try ConversionEngine.convert(pdf, from: .pdf, to: target)
            if target == .txt {
                XCTAssertTrue(try TextExtractionService.extract(from: output).text.contains("QuickCast PDF matrix"))
            } else {
                guard let source = CGImageSourceCreateWithURL(output as CFURL, nil) else {
                    XCTFail("Unreadable image from PDF")
                    continue
                }
                XCTAssertNotNil(CGImageSourceCreateImageAtIndex(source, 0, nil))
            }
        }
    }

    /// No reliable local layout-preserving PDF → editable document engine exists; those
    /// targets must never be advertised.
    func testPDFDoesNotAdvertiseUnsupportedEditableTargets() {
        let targets = ConversionEngine.targets(from: .pdf)
        XCTAssertFalse(targets.contains(.docx))
        XCTAssertFalse(targets.contains(.odt))
        XCTAssertTrue(ConversionEngine.limitations(from: .pdf, to: .txt).contains { $0.contains("plain text") })
    }

    func testFormatsWithoutEnginesAdvertiseNothing() {
        for format in [FileFormat.zip, .rar, .epub, .mobi, .pages, .unknown, .svg, .raw, .diskImage] {
            let targets = ConversionEngine.targets(from: format)
            for target in targets {
                XCTAssertNotEqual(ConversionEngine.backend(from: format, to: target), .none,
                                  "Advertised dead conversion \(format.rawValue)→\(target.rawValue)")
            }
        }
        XCTAssertTrue(ConversionEngine.targets(from: .zip).isEmpty)
        XCTAssertTrue(ConversionEngine.targets(from: .epub).isEmpty)
        XCTAssertTrue(ConversionEngine.targets(from: .pages).isEmpty)
    }

    // MARK: - Ring audit

    func testEveryRingItemIsExecutable() {
        for format in FileFormat.allCases {
            let ring = RingBuilder.ring(for: [format])
            for item in ring.items {
                if item.action == .convert {
                    guard let target = item.convertTarget else {
                        XCTFail("Conversion item without target in \(format.rawValue) ring")
                        continue
                    }
                    XCTAssertNotEqual(ConversionEngine.backend(from: format, to: target), .none,
                                      "Ring advertises \(format.rawValue)→\(target.rawValue) without an engine")
                }
                if item.action == .extractText {
                    XCTAssertTrue(TextExtractionService.isAvailable(for: format),
                                  "Ring advertises Extract Text for unsupported \(format.rawValue)")
                }
            }
        }
    }

    func testActionCatalogIsConsistent() {
        let kinds = ActionCatalog.all.map(\.kind)
        XCTAssertEqual(Set(kinds).count, kinds.count, "Duplicate action specs")
        for raw in ActionCatalog.defaultEnabled {
            XCTAssertNotNil(ActionKind(rawValue: raw), "Default enabled unknown action: \(raw)")
            XCTAssertTrue(ActionCatalog.all.contains { $0.kind.rawValue == raw },
                          "Default enabled action not in catalog: \(raw)")
        }
        XCTAssertTrue(ActionCatalog.all.contains { $0.kind == .extractText }, "Extract Text missing from catalog")
        XCTAssertFalse(ActionCatalog.all.contains { $0.kind == .pdfExtractText },
                       "Duplicate PDF-specific Extract Text should not be advertised")
    }
}

private extension FileFormat {
    /// Internal helper to avoid shadowing Swift's `rawValue` in string comparisons.
    var username: String { rawValue }
}
