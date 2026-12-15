import XCTest
@testable import QuickCastCore

final class FileTypeDetectorTests: XCTestCase {
    func testImageExtensions() {
        for ext in ["heic", "HEIC", "heif", "png", "jpg", "jpeg", "webp", "gif", "tiff", "raw"] {
            XCTAssertEqual(FileTypeDetector.type(ofPath: "/tmp/photo.\(ext)"), .image, "extension \(ext)")
        }
    }

    func testPDF() {
        XCTAssertEqual(FileTypeDetector.type(ofPath: "/tmp/doc.pdf"), .pdf)
    }

    func testVideo() {
        XCTAssertEqual(FileTypeDetector.type(ofPath: "/tmp/clip.mov"), .video)
        XCTAssertEqual(FileTypeDetector.type(ofPath: "/tmp/clip.mp4"), .video)
        XCTAssertEqual(FileTypeDetector.type(ofPath: "/tmp/clip.webm"), .video)
    }

    func testAudio() {
        XCTAssertEqual(FileTypeDetector.type(ofPath: "/tmp/song.wav"), .audio)
        XCTAssertEqual(FileTypeDetector.type(ofPath: "/tmp/song.flac"), .audio)
        XCTAssertEqual(FileTypeDetector.type(ofPath: "/tmp/song.m4a"), .audio)
    }

    func testDocument() {
        XCTAssertEqual(FileTypeDetector.type(ofPath: "/tmp/notes.txt"), .document)
        XCTAssertEqual(FileTypeDetector.type(ofPath: "/tmp/sheet.xlsx"), .document)
        XCTAssertEqual(FileTypeDetector.type(ofPath: "/tmp/slides.pptx"), .document)
    }

    func testArchive() {
        XCTAssertEqual(FileTypeDetector.type(ofPath: "/tmp/files.zip"), .archive)
        XCTAssertEqual(FileTypeDetector.type(ofPath: "/tmp/files.dmg"), .archive)
    }

    func testUnknownFallsBackToOther() {
        XCTAssertEqual(FileTypeDetector.type(ofPath: "/tmp/unknown.zzz"), .other)
    }

    func testURLConvenience() {
        XCTAssertEqual(FileTypeDetector.type(of: URL(fileURLWithPath: "/tmp/pic.PNG")), .image)
        XCTAssertEqual(FileTypeDetector.type(of: URL(fileURLWithPath: "/tmp/notes.txt")), .document)
    }
}
