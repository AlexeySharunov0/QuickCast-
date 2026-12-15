import XCTest
import CoreGraphics
import ImageIO
import UniformTypeIdentifiers
@testable import QuickCastCore

final class ImageConversionServiceTests: XCTestCase {
    private var tempDir: URL!

    override func setUpWithError() throws {
        tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("QuickCastTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: tempDir)
    }

    private func makePNG(name: String, width: Int = 64, height: Int = 48) throws -> URL {
        let colorSpace = CGColorSpace(name: CGColorSpace.sRGB)!
        let context = CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
            space: colorSpace, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        )!
        context.setFillColor(CGColor(red: 0.2, green: 0.5, blue: 0.9, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        let image = context.makeImage()!
        let url = tempDir.appendingPathComponent(name)
        let dest = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil)!
        CGImageDestinationAddImage(dest, image, nil)
        XCTAssertTrue(CGImageDestinationFinalize(dest))
        return url
    }

    func testConvertToJPEGProducesNewFile() throws {
        let source = try makePNG(name: "sample.png")
        let output = try ImageConversionService.convert(source, to: .jpeg)

        XCTAssertTrue(FileManager.default.fileExists(atPath: output.path))
        XCTAssertNotEqual(output.path, source.path)
        XCTAssertEqual(output.pathExtension.lowercased(), "jpg")
        XCTAssertTrue(FileManager.default.fileExists(atPath: source.path), "original must not be overwritten")
    }

    func testConvertResolvesNameCollisions() throws {
        let source = try makePNG(name: "dup.png")
        // Pre-create the collision target so the service must choose a new name.
        try Data().write(to: tempDir.appendingPathComponent("dup.jpg"))

        let output = try ImageConversionService.convert(source, to: .jpeg)
        XCTAssertEqual(output.lastPathComponent, "dup 2.jpg")
    }

    func testConvertUnreadableSourceThrows() {
        let missing = tempDir.appendingPathComponent("missing.png")
        XCTAssertThrowsError(try ImageConversionService.convert(missing, to: .png)) { error in
            XCTAssertEqual(error as? ImageConversionError, .unreadableSource)
        }
    }
}
