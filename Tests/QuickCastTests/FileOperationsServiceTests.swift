import XCTest
@testable import QuickCastCore

final class FileOperationsServiceTests: XCTestCase {
    private var tempDir: URL!

    override func setUpWithError() throws {
        tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("QuickCastFileTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: tempDir)
    }

    private func makeFile(_ name: String, content: String = "data") throws -> URL {
        let url = tempDir.appendingPathComponent(name)
        try content.write(to: url, atomically: true, encoding: .utf8)
        return url
    }

    func testCopy() throws {
        let source = try makeFile("a.txt")
        let target = tempDir.appendingPathComponent("sub", isDirectory: true)
        let copied = try FileOperationsService.copy([source], toDirectory: target)
        XCTAssertEqual(copied.count, 1)
        XCTAssertTrue(FileManager.default.fileExists(atPath: copied[0].path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: source.path), "original must remain")
    }

    func testMove() throws {
        let source = try makeFile("b.txt")
        let target = tempDir.appendingPathComponent("sub2", isDirectory: true)
        let moved = try FileOperationsService.move([source], toDirectory: target)
        XCTAssertFalse(FileManager.default.fileExists(atPath: source.path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: moved[0].path))
    }

    func testRename() throws {
        let source = try makeFile("old.txt")
        let renamed = try FileOperationsService.rename(source, to: "new.txt")
        XCTAssertEqual(renamed.lastPathComponent, "new.txt")
        XCTAssertTrue(FileManager.default.fileExists(atPath: renamed.path))
    }

    func testDuplicate() throws {
        let source = try makeFile("c.txt")
        let dups = try FileOperationsService.duplicate([source])
        XCTAssertEqual(dups.count, 1)
        XCTAssertEqual(dups[0].lastPathComponent, "c copy.txt")
    }

    func testZipAndUnzip() throws {
        let source = try makeFile("d.txt", content: "hello zip")
        let archive = try FileOperationsService.zip([source])
        XCTAssertEqual(archive.pathExtension, "zip")
        let extracted = try FileOperationsService.unzip(archive)
        var isDir: ObjCBool = false
        XCTAssertTrue(FileManager.default.fileExists(atPath: extracted.path, isDirectory: &isDir))
        XCTAssertTrue(isDir.boolValue)
    }

    func testPlanOrganizePreview() throws {
        let png = try makeFile("photo.png")
        let txt = try makeFile("notes.txt")
        let destination = tempDir.appendingPathComponent("organized", isDirectory: true)
        let plan = FileOperationsService.planOrganize([png, txt], into: destination, by: .type)
        XCTAssertEqual(plan[png]?.deletingLastPathComponent().lastPathComponent, "Image")
        XCTAssertEqual(plan[txt]?.deletingLastPathComponent().lastPathComponent, "Document")
    }
}
