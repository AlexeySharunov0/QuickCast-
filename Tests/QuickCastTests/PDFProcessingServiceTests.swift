import XCTest
import CoreGraphics
import ImageIO
import UniformTypeIdentifiers
import PDFKit
@testable import QuickCastCore

final class PDFProcessingServiceTests: XCTestCase {
    private var tempDir: URL!

    override func setUpWithError() throws {
        tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("QuickCastPDFTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: tempDir)
    }

    private func makeImage(_ name: String) throws -> URL {
        let colorSpace = CGColorSpace(name: CGColorSpace.sRGB)!
        let context = CGContext(
            data: nil, width: 200, height: 150, bitsPerComponent: 8, bytesPerRow: 0,
            space: colorSpace, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        )!
        context.setFillColor(CGColor(red: 0.1, green: 0.2, blue: 0.8, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: 200, height: 150))
        let image = context.makeImage()!
        let url = tempDir.appendingPathComponent(name)
        let dest = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil)!
        CGImageDestinationAddImage(dest, image, nil)
        CGImageDestinationFinalize(dest)
        return url
    }

    private func makePDF(_ name: String, pages: Int) throws -> URL {
        let images = try (0..<pages).map { try makeImage("\(name)-\($0).png") }
        return try PDFProcessingService.fromImages(images)
    }

    func testFromImagesAndPageCount() throws {
        let pdf = try makePDF("doc", pages: 3)
        XCTAssertEqual(PDFProcessingService.pageCount(pdf), 3)
        XCTAssertTrue(FileManager.default.fileExists(atPath: pdf.path))
    }

    func testMerge() throws {
        let a = try makePDF("a", pages: 2)
        let b = try makePDF("b", pages: 2)
        let merged = try PDFProcessingService.merge([a, b])
        XCTAssertEqual(PDFProcessingService.pageCount(merged), 4)
    }

    func testSplitEveryPage() throws {
        let pdf = try makePDF("s", pages: 3)
        let parts = try PDFProcessingService.splitEveryPage(pdf)
        XCTAssertEqual(parts.count, 3)
        for part in parts { XCTAssertEqual(PDFProcessingService.pageCount(part), 1) }
    }

    func testDeletePages() throws {
        let pdf = try makePDF("d", pages: 3)
        let trimmed = try PDFProcessingService.deletePages(pdf, indices: [1])
        XCTAssertEqual(PDFProcessingService.pageCount(trimmed), 2)
    }

    func testReorder() throws {
        let pdf = try makePDF("r", pages: 3)
        let reordered = try PDFProcessingService.reorder(pdf, order: [2, 0, 1])
        XCTAssertEqual(PDFProcessingService.pageCount(reordered), 3)
    }

    func testRotate() throws {
        let pdf = try makePDF("rot", pages: 2)
        let rotated = try PDFProcessingService.rotate(pdf, angleDegrees: 90)
        XCTAssertEqual(PDFProcessingService.pageCount(rotated), 2)
    }

    func testToImages() throws {
        let pdf = try makePDF("ti", pages: 2)
        let images = try PDFProcessingService.toImages(pdf, dpi: 72)
        XCTAssertEqual(images.count, 2)
        for image in images { XCTAssertTrue(FileManager.default.fileExists(atPath: image.path)) }
    }

    func testExtractTextIsEmptyForImagePDF() throws {
        let pdf = try makePDF("txt", pages: 1)
        let text = try PDFProcessingService.extractText(pdf)
        XCTAssertEqual(text, "")
    }

    func testEncrypt() throws {
        let pdf = try makePDF("enc", pages: 1)
        let protected = try PDFProcessingService.encrypt(pdf, password: "secret")
        XCTAssertTrue(FileManager.default.fileExists(atPath: protected.path))
        // The protected file should be locked until a password is supplied.
        let locked = PDFDocument(url: protected)
        XCTAssertEqual(locked?.isLocked, true)
    }
}
