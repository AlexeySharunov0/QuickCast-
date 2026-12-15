import XCTest
@testable import QuickCastCore

final class FormatDetectionTests: XCTestCase {
    private var tempDir: URL!

    override func setUpWithError() throws {
        tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("QuickCastDetect-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: tempDir)
    }

    private func write(_ name: String, _ bytes: [UInt8]) throws -> URL {
        let url = tempDir.appendingPathComponent(name)
        try Data(bytes).write(to: url)
        return url
    }

    func testWebMNotClassifiedAsMKV() throws {
        var bytes = [UInt8]([0x1A, 0x45, 0xDF, 0xA3])
        bytes += Array(repeating: 0, count: 20)
        bytes += Array("webm".utf8)
        let url = try write("clip.webm", bytes)
        XCTAssertEqual(FileTypeDetector.specificFormat(of: url), .webm)
        XCTAssertEqual(FileTypeDetector.type(of: url), .video)
    }

    func testOpusNotClassifiedAsOGG() throws {
        var bytes = [UInt8]("OggS".utf8)
        bytes += Array(repeating: 0, count: 20)
        bytes += Array("OpusHead".utf8)
        let url = try write("track.opus", bytes)
        XCTAssertEqual(FileTypeDetector.specificFormat(of: url), .opus)
        XCTAssertEqual(FileTypeDetector.type(of: url), .audio)
    }

    func testWMANotClassifiedAsWMV() throws {
        var bytes = [UInt8]([0x30, 0x26, 0xB2, 0x75, 0x8E, 0x66, 0xCF, 0x11])
        bytes += Array(repeating: 0, count: 40)
        bytes += [0xE8, 0x69, 0x69, 0xF8, 0x4D, 0x5B, 0xCF, 0x11, 0xA8, 0xFD, 0x00, 0x80, 0x5F, 0x5C, 0x44, 0x2B]
        let url = try write("song.wma", bytes)
        XCTAssertEqual(FileTypeDetector.specificFormat(of: url), .wma)
        XCTAssertEqual(FileTypeDetector.type(of: url), .audio)
    }

    func testSVGZIsImageNotGzipArchive() throws {
        // Minimal gzip header + .svgz extension.
        let bytes: [UInt8] = [0x1F, 0x8B, 0x08, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x03]
        let url = try write("icon.svgz", bytes)
        XCTAssertEqual(FileTypeDetector.specificFormat(of: url), .svg)
        XCTAssertEqual(FileTypeDetector.type(of: url), .image)
    }

    func testTIFFContainerRAWUsesExtension() throws {
        let tiff: [UInt8] = [0x49, 0x49, 0x2A, 0x00, 0x08, 0x00, 0x00, 0x00]
        XCTAssertEqual(FileTypeDetector.specificFormat(of: try write("shot.cr2", tiff)), .raw)
        XCTAssertEqual(FileTypeDetector.specificFormat(of: try write("shot.dng", tiff)), .raw)
        XCTAssertEqual(FileTypeDetector.specificFormat(of: try write("shot.tiff", tiff)), .tiff)
    }

    func testZipWithoutExtensionIsZip() throws {
        var bytes = [UInt8]([0x50, 0x4B, 0x03, 0x04])
        bytes += Array(repeating: 0, count: 22)
        bytes += [0x04, 0x00, 0x00, 0x00] // name length 4 at offset 26
        bytes += Array("data".utf8)
        let url = try write("archive", bytes)
        XCTAssertEqual(FileTypeDetector.specificFormat(of: url), .zip)
    }

    func testUTF8TypeScriptIsSourceNotTransportStream() throws {
        let url = try write("app.ts", Array("const greeting = \"Привет\";\n".utf8))
        XCTAssertEqual(FileTypeDetector.specificFormat(of: url), .source)
        XCTAssertEqual(FileTypeDetector.type(of: url), .document)
    }

    func testMPEGAndMPGAreAliases() {
        let fromMP4 = ConversionEngine.rawTargets(from: .mp4)
        XCTAssertFalse(fromMP4.contains(.mpeg) && fromMP4.contains(.mpg), "Ring must not list both MPEG and MPG")
        XCTAssertTrue(ConversionEngine.isSameFormat(.mpeg, .mpg))
    }

    func testCoordinateConversionIsTopLeft() {
        let rect = CGRect(x: 0.1, y: 0.1, width: 0.2, height: 0.3)
        let flipped = ImageProcessingService.topLeftToBottomLeft(rect)
        XCTAssertEqual(flipped.origin.x, 0.1, accuracy: 0.0001)
        XCTAssertEqual(flipped.origin.y, 0.6, accuracy: 0.0001)
        XCTAssertEqual(flipped.height, 0.3, accuracy: 0.0001)
    }

    func testEbookAndMacroDocumentsHavePDFTargets() {
        XCTAssertTrue(ConversionEngine.rawTargets(from: .epub).contains(.pdf))
        XCTAssertTrue(ConversionEngine.rawTargets(from: .mobi).contains(.pdf))
        XCTAssertTrue(ConversionEngine.rawTargets(from: .docm).contains(.pdf))
        XCTAssertTrue(ConversionEngine.rawTargets(from: .xlsm).contains(.pdf))
        XCTAssertTrue(ConversionEngine.rawTargets(from: .pptm).contains(.pdf))
    }
}
