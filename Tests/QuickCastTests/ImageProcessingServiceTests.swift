import XCTest
import CoreGraphics
import CoreImage
import ImageIO
import UniformTypeIdentifiers
@testable import QuickCastCore

final class ImageProcessingServiceTests: XCTestCase {
    private var tempDir: URL!

    override func setUpWithError() throws {
        tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("QuickCastImageTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: tempDir)
    }

    private func makeImage(_ name: String, width: Int = 80, height: Int = 60) throws -> URL {
        let colorSpace = CGColorSpace(name: CGColorSpace.sRGB)!
        let context = CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
            space: colorSpace, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        )!
        context.setFillColor(CGColor(red: 0.2, green: 0.6, blue: 0.3, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        let image = context.makeImage()!
        let url = tempDir.appendingPathComponent(name)
        let dest = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil)!
        CGImageDestinationAddImage(dest, image, nil)
        XCTAssertTrue(CGImageDestinationFinalize(dest))
        return url
    }

    private func dimensions(of url: URL) -> (Int, Int)? {
        guard let src = CGImageSourceCreateWithURL(url as CFURL, nil),
              let props = CGImageSourceCopyPropertiesAtIndex(src, 0, nil) as? [CFString: Any],
              let w = props[kCGImagePropertyPixelWidth] as? Int,
              let h = props[kCGImagePropertyPixelHeight] as? Int else { return nil }
        return (w, h)
    }

    func testConvertToJPEG() throws {
        let source = try makeImage("a.png")
        let outputs = try ImageProcessingService.convert([source], to: .jpeg)
        XCTAssertEqual(outputs.count, 1)
        XCTAssertEqual(outputs[0].pathExtension.lowercased(), "jpg")
        XCTAssertTrue(FileManager.default.fileExists(atPath: outputs[0].path))
    }

    func testConvertToHEIC() throws {
        let source = try makeImage("b.png")
        let outputs = try ImageProcessingService.convert([source], to: .heic)
        XCTAssertEqual(outputs[0].pathExtension.lowercased(), "heic")
        XCTAssertTrue(FileManager.default.fileExists(atPath: outputs[0].path))
    }

    func testBatchConvert() throws {
        let sources = [try makeImage("1.png"), try makeImage("2.png")]
        let outputs = try ImageProcessingService.convert(sources, to: .jpeg)
        XCTAssertEqual(outputs.count, 2)
    }

    func testCompressProducesJPEG() throws {
        let source = try makeImage("c.png")
        let output = try ImageProcessingService.compress([source], quality: 0.5)
        XCTAssertEqual(output[0].pathExtension.lowercased(), "jpg")
        XCTAssertTrue(FileManager.default.fileExists(atPath: output[0].path))
    }

    func testResizePreservesAspect() throws {
        let source = try makeImage("r.png", width: 80, height: 60)
        let output = try ImageProcessingService.resize([source], width: 40, height: nil)
        let dims = dimensions(of: output[0])
        XCTAssertEqual(dims?.0, 40)
        XCTAssertEqual(dims?.1, 30)
    }

    func testResizeBoundingBox() throws {
        let source = try makeImage("r2.png", width: 100, height: 50)
        let output = try ImageProcessingService.resize([source], width: 40, height: 40)
        let dims = dimensions(of: output[0])
        // Fits into 40x40 preserving aspect → 40x20.
        XCTAssertEqual(dims?.0, 40)
        XCTAssertEqual(dims?.1, 20)
    }

    func testCrop() throws {
        let source = try makeImage("cr.png", width: 80, height: 60)
        let output = try ImageProcessingService.crop(source, rect: CGRect(x: 0, y: 0, width: 0.5, height: 0.5))
        let dims = dimensions(of: output)
        XCTAssertEqual(dims?.0, 40)
        XCTAssertEqual(dims?.1, 30)
    }

    func testExtractQR() throws {
        let filter = CIFilter(name: "CIQRCodeGenerator")!
        filter.setValue(Data("https://example.com".utf8), forKey: "inputMessage")
        filter.setValue("M", forKey: "inputCorrectionLevel")
        guard let ciImage = filter.outputImage else { return XCTFail("no QR image") }
        let scaled = ciImage.transformed(by: CGAffineTransform(scaleX: 10, y: 10))
        let context = CIContext()
        guard let cgImage = context.createCGImage(scaled, from: scaled.extent) else { return XCTFail("no cg") }
        let url = tempDir.appendingPathComponent("qr.png")
        let dest = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil)!
        CGImageDestinationAddImage(dest, cgImage, nil)
        CGImageDestinationFinalize(dest)

        let strings = try ImageProcessingService.extractQR(url)
        XCTAssertEqual(strings, ["https://example.com"])
    }

    func testMetadataHasDimensions() throws {
        let source = try makeImage("m.png", width: 80, height: 60)
        let metadata = ImageProcessingService.metadata(source)
        XCTAssertEqual(metadata["Pixel width"], "80")
        XCTAssertEqual(metadata["Pixel height"], "60")
    }

    func testBlurFacesWithNoFaceThrows() throws {
        let source = try makeImage("noface.png")
        XCTAssertThrowsError(try ImageProcessingService.blurFaces(source)) { error in
            XCTAssertTrue(error.localizedDescription.lowercased().contains("face"), error.localizedDescription)
        }
    }

    func testCollage() throws {
        let sources = [try makeImage("c1.png"), try makeImage("c2.png")]
        let output = try ImageProcessingService.collage(sources, columns: 2)
        let dims = dimensions(of: output)
        XCTAssertEqual(dims?.0, 2 * 600 + 3 * 8)
        XCTAssertEqual(dims?.1, 600 + 2 * 8)
    }

    func testAddShadow() throws {
        let source = try makeImage("s.png")
        let output = try ImageProcessingService.addShadow(source)
        XCTAssertTrue(FileManager.default.fileExists(atPath: output.path))
        let dims = dimensions(of: output)
        XCTAssertEqual(dims?.0, 80 + 96)
        XCTAssertEqual(dims?.1, 60 + 96)
    }
}
