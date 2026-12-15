import XCTest
import PDFKit
import CoreGraphics
import ImageIO
import UniformTypeIdentifiers
@testable import QuickCastCore

final class FormatFidelityTests: XCTestCase {
    private var tempDir: URL!

    override func setUpWithError() throws {
        tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("QuickCastFidelityTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: tempDir)
    }

    private var hasLibreOffice: Bool { DocumentConversionService.locateLibreOffice() != nil }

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

    // MARK: - Fixture builder

    private func makeFormattedDOCX() throws -> URL {
        let packageDir = tempDir.appendingPathComponent("fmt-src-\(UUID().uuidString)", isDirectory: true)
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
        func run(_ text: String, font: String, b: Bool = false, i: Bool = false,
                 u: Bool = false, s: Bool = false, color: String? = nil, size: Int? = nil) -> String {
            var rPr = "<w:rFonts w:ascii=\"\(font)\" w:hAnsi=\"\(font)\"/>"
            if b { rPr += "<w:b/>" }
            if i { rPr += "<w:i/>" }
            if u { rPr += "<w:u w:val=\"single\"/>" }
            if s { rPr += "<w:strike/>" }
            if let color { rPr += "<w:color w:val=\"\(color)\"/>" }
            if let size { rPr += "<w:sz w:val=\"\(size)\"/>" }
            return "<w:r><w:rPr>\(rPr)</w:rPr><w:t>\(text)</w:t></w:r>"
        }
        let paragraphs = [
            run("Aptos Regular", font: "Aptos"),
            run("Aptos Bold", font: "Aptos", b: true),
            run("Aptos Italic", font: "Aptos", i: true),
            run("Aptos Bold Italic", font: "Aptos", b: true, i: true),
            run("Georgia Bold", font: "Georgia", b: true),
            run("Calibri Bold Italic", font: "Calibri", b: true, i: true),
            run("Decorated", font: "Calibri", u: true, s: true, color: "FF0000", size: 28),
        ].map { "<w:p>\($0)</w:p>" }.joined()

        let document = """
        <?xml version="1.0" encoding="UTF-8" standalone="yes"?>
        <w:document xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main">
        <w:body>\(paragraphs)</w:body>
        </w:document>
        """
        try contentTypes.write(to: packageDir.appendingPathComponent("[Content_Types].xml"), atomically: true, encoding: .utf8)
        try rels.write(to: packageDir.appendingPathComponent("_rels/.rels"), atomically: true, encoding: .utf8)
        try document.write(to: packageDir.appendingPathComponent("word/document.xml"), atomically: true, encoding: .utf8)

        let out = tempDir.appendingPathComponent("formatted.docx")
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/zip")
        process.arguments = ["-X", "-r", out.path, "[Content_Types].xml", "_rels", "word"]
        process.currentDirectoryURL = packageDir
        try process.run()
        process.waitUntilExit()
        XCTAssertEqual(process.terminationStatus, 0)
        return out
    }

    private func embeddedFontNames(_ pdf: URL) -> Set<String> {
        guard let data = try? Data(contentsOf: pdf),
              let text = String(data: data, encoding: .isoLatin1) else { return [] }
        let pattern = "/BaseFont\\s*/([A-Z]{6}\\+)?([A-Za-z0-9_\\-]+)"
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return [] }
        let ns = text as NSString
        var names = Set<String>()
        for match in regex.matches(in: text, range: NSRange(location: 0, length: ns.length)) where match.numberOfRanges >= 3 {
            names.insert(ns.substring(with: match.range(at: 2)))
        }
        return names
    }

    // MARK: - Font fidelity

    func testFontSubstitutionPreservesBoldAndItalicFaces() throws {
        try XCTSkipUnless(hasLibreOffice, "LibreOffice not installed")
        try ensureFont("Inter")
        let docx = try makeFormattedDOCX()
        let pdf = try ConversionEngine.convert(docx, from: .docx, to: .pdf)
        let fonts = embeddedFontNames(pdf)

        // Aptos (proprietary) is replaced by the installed open-source Inter family with real bold/italic faces.
        XCTAssertTrue(fonts.contains { $0.localizedCaseInsensitiveContains("Inter-Bold") }, "Aptos bold face missing: \(fonts)")
        XCTAssertTrue(fonts.contains { $0.localizedCaseInsensitiveContains("Inter-Italic") }, "Aptos italic face missing: \(fonts)")
        XCTAssertTrue(fonts.contains { $0.localizedCaseInsensitiveContains("Inter-BoldItalic") }, "Aptos bold-italic face missing: \(fonts)")
        // Georgia exists on macOS and should be used directly.
        XCTAssertTrue(fonts.contains { $0.localizedCaseInsensitiveContains("Georgia-Bold") }, "Georgia bold missing: \(fonts)")
        // Calibri → metric-compatible Carlito with a real bold-italic face.
        XCTAssertTrue(fonts.contains { $0.localizedCaseInsensitiveContains("Carlito-BoldItalic") }, "Calibri bold-italic missing: \(fonts)")
        // Must not fall back to the unrelated default faces.
        XCTAssertFalse(fonts.contains { $0.localizedCaseInsensitiveContains("LinuxLibertine") }, "Fallback to Linux Libertine: \(fonts)")
        XCTAssertFalse(fonts.contains { $0.localizedCaseInsensitiveContains("FrankRuhl") }, "Fallback to Frank Ruhl: \(fonts)")
    }

    func testDOCXToODTPreservesCharacterFormatting() throws {
        try XCTSkipUnless(hasLibreOffice, "LibreOffice not installed")
        let docx = try makeFormattedDOCX()
        let odt = try ConversionEngine.convert(docx, from: .docx, to: .odt)

        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/unzip")
        process.arguments = ["-p", odt.path, "content.xml"]
        let pipe = Pipe()
        process.standardOutput = pipe
        try process.run()
        process.waitUntilExit()
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        let content = String(data: data, encoding: .utf8) ?? ""

        XCTAssertTrue(content.contains("fo:font-weight=\"bold\""), "Bold lost in ODT")
        XCTAssertTrue(content.contains("fo:font-style=\"italic\""), "Italic lost in ODT")
        XCTAssertTrue(content.contains("text-underline-style"), "Underline lost in ODT")
        XCTAssertTrue(content.contains("text-line-through-style"), "Strikethrough lost in ODT")
        XCTAssertTrue(content.lowercased().contains("#ff0000"), "Text color lost in ODT")
    }

    func testDOCXToPDFStillContainsAllText() throws {
        try XCTSkipUnless(hasLibreOffice, "LibreOffice not installed")
        let docx = try makeFormattedDOCX()
        let pdf = try ConversionEngine.convert(docx, from: .docx, to: .pdf)
        let text = PDFDocument(url: pdf)?.string ?? ""
        for phrase in ["Aptos Regular", "Aptos Bold", "Aptos Italic", "Georgia Bold", "Calibri Bold Italic", "Decorated"] {
            XCTAssertTrue(text.contains(phrase), "Missing text: \(phrase)")
        }
    }

    func testFontAuditReportsMissingFonts() throws {
        let docx = try makeFormattedDOCX()
        let substitutions = FontAudit.substitutions(in: docx)
        XCTAssertTrue(substitutions.contains { $0.source == "Aptos" && $0.substitute == "Inter" },
                      "Aptos should be reported with its open-source substitute: \(substitutions)")
        XCTAssertTrue(substitutions.contains { $0.source == "Calibri" && $0.substitute == "Carlito" },
                      "Calibri should be reported with Carlito: \(substitutions)")
    }

    // MARK: - Image metadata / alpha / aspect

    private func makeImageWithMetadata(_ name: String, alpha: Bool = true) throws -> URL {
        let space = CGColorSpace(name: CGColorSpace.displayP3)!
        let bitmapInfo = alpha ? CGImageAlphaInfo.premultipliedLast.rawValue : CGImageAlphaInfo.noneSkipLast.rawValue
        let context = CGContext(
            data: nil, width: 40, height: 30, bitsPerComponent: 8, bytesPerRow: 0,
            space: space, bitmapInfo: bitmapInfo
        )!
        context.setFillColor(CGColor(red: 0.2, green: 0.4, blue: 0.8, alpha: 0.5))
        context.fill(CGRect(x: 0, y: 0, width: 40, height: 30))
        let image = context.makeImage()!
        let url = tempDir.appendingPathComponent(name)
        let destination = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil)!
        let properties: [CFString: Any] = [
            kCGImagePropertyExifDictionary: [kCGImagePropertyExifUserComment: "quickcast-test"],
            kCGImagePropertyGPSDictionary: [
                kCGImagePropertyGPSLatitude: 52.52,
                kCGImagePropertyGPSLatitudeRef: "N",
            ],
        ]
        CGImageDestinationAddImage(destination, image, properties as CFDictionary)
        CGImageDestinationFinalize(destination)
        return url
    }

    func testImageConversionPreservesMetadataAndColorProfile() throws {
        let png = try makeImageWithMetadata("meta.png")
        let output = try ImageProcessingService.convert([png], to: .tiff)[0]
        let source = CGImageSourceCreateWithURL(output as CFURL, nil)!
        let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any]

        let exif = properties?[kCGImagePropertyExifDictionary] as? [CFString: Any]
        XCTAssertEqual(exif?[kCGImagePropertyExifUserComment] as? String, "quickcast-test", "EXIF lost")
        let gps = properties?[kCGImagePropertyGPSDictionary] as? [CFString: Any]
        XCTAssertNotNil(gps?[kCGImagePropertyGPSLatitude], "GPS lost")
        let profile = properties?[kCGImagePropertyProfileName] as? String
        XCTAssertTrue(profile?.contains("P3") == true, "Color profile not preserved: \(profile ?? "nil")")
    }

    func testImageConversionPreservesAlphaAndAspect() throws {
        let png = try makeImageWithMetadata("alpha.png")
        let output = try ImageProcessingService.convert([png], to: .tiff)[0]
        let source = CGImageSourceCreateWithURL(output as CFURL, nil)!
        let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any]
        XCTAssertEqual(properties?[kCGImagePropertyPixelWidth] as? Int, 40)
        XCTAssertEqual(properties?[kCGImagePropertyPixelHeight] as? Int, 30)
        let image = CGImageSourceCreateImageAtIndex(source, 0, nil)!
        switch image.alphaInfo {
        case .none, .noneSkipFirst, .noneSkipLast:
            XCTFail("Transparency was lost")
        default:
            break
        }
    }

    // MARK: - Matrix consistency

    func testConversionMatrixAvailability() {
        let formats: [FileFormat] = [
            .jpeg, .png, .heic, .webp, .gif, .tiff, .bmp, .svg, .avif, .raw,
            .pdf, .doc, .docx, .rtf, .odt, .txt, .md, .html, .xls, .xlsx, .csv, .ods,
            .ppt, .pptx, .odp, .mp3, .wav, .m4a, .aac, .flac, .aiff, .ogg, .opus, .wma, .caf,
            .mp4, .mov, .mkv, .avi, .webm, .wmv, .m4v, .mpg, .ts, .flv, .zip, .rar, .sevenZip, .json,
        ]
        for source in formats {
            for target in ConversionEngine.targets(from: source) {
                XCTAssertNotEqual(ConversionEngine.backend(from: source, to: target), .none,
                                  "Advertised \(source.rawValue)→\(target.rawValue) has no engine")
                XCTAssertFalse(ConversionEngine.isSameFormat(source, target),
                               "Advertised conversion to the same format: \(source.rawValue)")
            }
        }
    }
}
