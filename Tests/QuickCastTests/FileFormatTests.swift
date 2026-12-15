import XCTest
import CoreGraphics
import ImageIO
import UniformTypeIdentifiers
@testable import QuickCastCore

final class FileFormatTests: XCTestCase {
    private var tempDir: URL!

    override func setUpWithError() throws {
        tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("QuickCastFormatTests-\(UUID().uuidString)", isDirectory: true)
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
        context.setFillColor(CGColor(red: 1, green: 0, blue: 0, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        let image = context.makeImage()!
        let url = tempDir.appendingPathComponent(name)
        let dest = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil)!
        CGImageDestinationAddImage(dest, image, nil)
        CGImageDestinationFinalize(dest)
        return url
    }

    // MARK: - Extension detection (spot-check every format family)

    func testExtensionDetection() {
        let cases: [(String, FileType)] = [
            ("a.jpg", .image), ("b.jpeg", .image), ("c.png", .image), ("d.heic", .image), ("e.heif", .image),
            ("f.webp", .image), ("g.gif", .image), ("h.tiff", .image), ("i.bmp", .image), ("j.ico", .image),
            ("k.svg", .image), ("l.avif", .image), ("m.cr3", .image), ("n.arw", .image),
            ("o.pdf", .pdf), ("p.epub", .document), ("q.mobi", .document), ("r.azw3", .document),
            ("s.doc", .document), ("t.docx", .document), ("u.rtf", .document), ("v.odt", .document),
            ("w.txt", .document), ("x.md", .document), ("y.html", .document), ("z.csv", .document),
            ("aa.xlsx", .document), ("ab.xlsm", .document), ("ac.ods", .document), ("ad.pptx", .document),
            ("ae.pptm", .document), ("af.odp", .document), ("ag.pages", .document), ("ah.xml", .document),
            ("ai.mp3", .audio), ("aj.wav", .audio), ("ak.m4a", .audio), ("al.aac", .audio), ("am.flac", .audio),
            ("an.aiff", .audio), ("ao.ogg", .audio), ("ap.opus", .audio), ("aq.wma", .audio),
            ("ar.mp4", .video), ("as.mov", .video), ("at.mkv", .video), ("au.avi", .video), ("av.webm", .video),
            ("aw.wmv", .video), ("ax.m4v", .video), ("ay.mpeg", .video), ("az.mpg", .video), ("ba.3gp", .video),
            ("bb.ts", .video), ("bc.flv", .video),
            ("bd.zip", .archive), ("be.rar", .archive), ("bf.7z", .archive), ("bg.tar", .archive),
            ("bh.gz", .archive), ("bi.bz2", .archive), ("bj.xz", .archive), ("bk.zst", .archive),
            ("bl.json", .document), ("bm.yaml", .document), ("bn.toml", .document), ("bo.sql", .document),
            ("bp.ini", .document), ("bq.py", .document), ("br.js", .document), ("bs.sh", .document),
        ]
        for (name, expected) in cases {
            XCTAssertEqual(FileTypeDetector.type(ofPath: "/tmp/\(name)"), expected, name)
        }
    }

    // MARK: - Content-based detection (wrong extension)

    func testContentDetectionOverridesExtension() throws {
        let png = try makePNG("photo.jpg") // real PNG with a .jpg extension
        XCTAssertEqual(FileTypeDetector.specificFormat(of: png), .png)
        XCTAssertEqual(FileTypeDetector.type(of: png), .image)
    }

    func testPDFContentDetection() throws {
        let url = tempDir.appendingPathComponent("document.txt")
        try Data("%PDF-1.4\n1 0 obj\n<<>>\nendobj\n%%EOF\n".utf8).write(to: url)
        XCTAssertEqual(FileTypeDetector.specificFormat(of: url), .pdf)
        XCTAssertEqual(FileTypeDetector.type(of: url), .pdf)
    }

    // MARK: - Decode robustness

    func testCorruptedImageFailsGracefully() throws {
        let url = tempDir.appendingPathComponent("broken.png")
        try Data([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 0x00, 0x01, 0x02, 0x03]).write(to: url)
        XCTAssertThrowsError(try ImageProcessingService.convert([url], to: .jpeg)) { error in
            let message = error.localizedDescription
            XCTAssertTrue(
                message.contains("Could not decode") || message.contains("corrupted") || message.contains("not a supported"),
                message
            )
        }
    }

    func testSVGFailsWithSpecificMessage() throws {
        let url = tempDir.appendingPathComponent("vector.svg")
        try Data("<svg xmlns=\"http://www.w3.org/2000/svg\" width=\"10\" height=\"10\"></svg>".utf8).write(to: url)
        XCTAssertEqual(FileTypeDetector.type(of: url), .image)
        // SVG is rasterized when NSImage/Quick Look can load it; otherwise the error names SVG.
        do {
            let outputs = try ImageProcessingService.convert([url], to: .png)
            XCTAssertEqual(outputs[0].pathExtension.lowercased(), "png")
        } catch {
            XCTAssertTrue(error.localizedDescription.contains("SVG") || error.localizedDescription.contains("rasterize"),
                          error.localizedDescription)
        }
    }

    func testTextFileWithImageExtensionFailsGracefully() throws {
        let url = tempDir.appendingPathComponent("notes.png")
        try Data("just plain text, not an image".utf8).write(to: url)
        XCTAssertEqual(FileTypeDetector.type(of: url), .image) // classified by extension
        XCTAssertThrowsError(try ImageProcessingService.convert([url], to: .jpeg))
    }

    func testUnknownExtensionIsOther() {
        XCTAssertEqual(FileTypeDetector.type(ofPath: "/tmp/whatever.zzz"), .other)
    }

    // MARK: - Large images

    func testLargeImageConversion() throws {
        let url = try makePNG("large.png", width: 1600, height: 1200)
        let output = try ImageProcessingService.convert([url], to: .jpeg)
        XCTAssertTrue(FileManager.default.fileExists(atPath: output[0].path))
    }

    // MARK: - Document conversion

    func testDocumentToTXT() throws {
        let rtf = tempDir.appendingPathComponent("sample.rtf")
        try Data("{\\rtf1\\ansi Hello \\b World}".utf8).write(to: rtf)
        let outputs = try DocumentConversionService.convertToTXT([rtf])
        XCTAssertEqual(outputs.count, 1)
        XCTAssertEqual(outputs[0].pathExtension, "txt")
        let text = try String(contentsOf: outputs[0], encoding: .utf8)
        XCTAssertTrue(text.contains("Hello"), text)
    }

    func testDocumentToPDFWorksWithoutLibreOffice() throws {
        let txt = tempDir.appendingPathComponent("sample.txt")
        try Data("hello".utf8).write(to: txt)
        let outputs = try DocumentConversionService.convert([txt], to: .pdf)
        XCTAssertEqual(outputs.count, 1)
        XCTAssertEqual(outputs[0].pathExtension.lowercased(), "pdf")
        XCTAssertTrue(FileManager.default.fileExists(atPath: outputs[0].path))
    }
}
