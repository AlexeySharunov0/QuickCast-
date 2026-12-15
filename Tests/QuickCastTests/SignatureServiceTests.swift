import XCTest
import AppKit
import CoreGraphics
import ImageIO
import PDFKit
import UniformTypeIdentifiers
@testable import QuickCastCore

final class SignatureServiceTests: XCTestCase {
    private var tempDir: URL!

    override func setUpWithError() throws {
        tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("QuickCastSignatureTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: tempDir)
    }

    // MARK: - Helpers

    private func alphaStats(_ image: NSImage) throws -> (top: Double, bottom: Double, cornerAlpha: UInt8) {
        let cg = try XCTUnwrap(SignatureImageRenderer.cgImage(from: image))
        let width = cg.width, height = cg.height
        var bytes = [UInt8](repeating: 0, count: width * height * 4)
        let context = try XCTUnwrap(CGContext(
            data: &bytes, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
            space: CGColorSpace(name: CGColorSpace.sRGB)!,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ))
        context.draw(cg, in: CGRect(x: 0, y: 0, width: width, height: height))
        let third = max(1, height / 3)
        var topSum = 0.0, bottomSum = 0.0
        for y in 0..<third {
            for x in 0..<width {
                topSum += Double(bytes[(y * width + x) * 4 + 3])
                bottomSum += Double(bytes[((height - 1 - y) * width + x) * 4 + 3])
            }
        }
        return (topSum, bottomSum, bytes[3])
    }

    private func makeBlankImage(format: UTType, color: CGColor, size: CGSize = CGSize(width: 300, height: 160)) throws -> URL {
        let context = try XCTUnwrap(CGContext(
            data: nil, width: Int(size.width), height: Int(size.height), bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpace(name: CGColorSpace.sRGB)!,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ))
        context.setFillColor(color)
        context.fill(CGRect(x: 0, y: 0, width: size.width, height: size.height))
        let image = try XCTUnwrap(context.makeImage())
        let url = tempDir.appendingPathComponent("input.\(format.preferredFilenameExtension ?? "png")")
        let destination = try XCTUnwrap(CGImageDestinationCreateWithURL(url as CFURL, format.identifier as CFString, 1, nil))
        CGImageDestinationAddImage(destination, image, nil)
        XCTAssertTrue(CGImageDestinationFinalize(destination))
        return url
    }

    private func makePDF(pages: [String], rotations: [Int] = []) throws -> URL {
        let output = tempDir.appendingPathComponent("document-\(UUID().uuidString).pdf")
        let document = PDFDocument()
        for (index, text) in pages.enumerated() {
            let txt = tempDir.appendingPathComponent("page-\(index).txt")
            try text.write(to: txt, atomically: true, encoding: .utf8)
            let url = try BuiltInTextPDF.convert(txt)
            guard let pageDocument = PDFDocument(url: url), let page = pageDocument.page(at: 0) else {
                throw XCTSkip("Could not create PDF fixture")
            }
            if index < rotations.count { page.rotation = rotations[index] }
            document.insert(page, at: document.pageCount)
        }
        XCTAssertTrue(document.write(to: output))
        return output
    }

    private func pngData(_ image: NSImage) throws -> Data {
        try XCTUnwrap(SignatureImageRenderer.pngData(from: image))
    }

    // MARK: - Rendering

    func testStrokeRenderingIsTransparentTrimmedAndPressureAware() throws {
        XCTAssertNil(SignatureImageRenderer.renderStrokes([]))
        let heavyTop = SignatureStroke(points: [
            SignatureStrokePoint(x: 0.1, y: 0.12, pressure: 1.0),
            SignatureStrokePoint(x: 0.9, y: 0.12, pressure: 1.0),
        ])
        let lightBottom = SignatureStroke(points: [
            SignatureStrokePoint(x: 0.1, y: 0.88, pressure: 0.05),
            SignatureStrokePoint(x: 0.9, y: 0.88, pressure: 0.05),
        ])
        let image = try XCTUnwrap(SignatureImageRenderer.renderStrokes([heavyTop, lightBottom]))
        let stats = try alphaStats(image)
        XCTAssertGreaterThan(stats.top, stats.bottom * 1.5, "Pressure and top-down orientation should make the top stroke heavier")
        XCTAssertEqual(stats.cornerAlpha, 0, "Transparent background required")
        let data = try pngData(image)
        XCTAssertNotNil(CGImageSourceCreateWithData(data as CFData, nil))
        XCTAssertGreaterThan(image.size.width, 0)
        XCTAssertGreaterThan(image.size.height, 0)
        XCTAssertLessThan(try XCTUnwrap(SignatureImageRenderer.cgImage(from: image)).height, 600, "Canvas should be trimmed")
    }

    func testTypedRenderingUsesHandwritingFontsAndRejectsEmptyText() throws {
        let families = SignatureFontCatalog.handwritingFamilies()
        XCTAssertFalse(families.isEmpty)
        XCTAssertNil(SignatureImageRenderer.renderTyped("   ", fontFamily: families[0], fontSize: 120))
        let image = try XCTUnwrap(SignatureImageRenderer.renderTyped("Alexey", fontFamily: families[0], fontSize: 120))
        let stats = try alphaStats(image)
        XCTAssertGreaterThan(stats.top + stats.bottom, 0)
        XCTAssertEqual(stats.cornerAlpha, 0)
        XCTAssertNotNil(SignatureImageRenderer.pngData(from: image))
    }

    func testImportedImageBackgroundRemovalIsOptionalAndPreservesInk() throws {
        let white = try makeBlankImage(format: .png, color: CGColor(gray: 1, alpha: 1))
        let data = try Data(contentsOf: white)
        // An all-paper image has no visible ink left after background removal.
        XCTAssertNil(SignatureImageRenderer.prepareImportedImage(data: data, removeBackground: true))
        XCTAssertNil(SignatureImageRenderer.prepareImportedImage(data: Data("not an image".utf8), removeBackground: true))

        // Create white paper with a black ink rectangle.
        let context = try XCTUnwrap(CGContext(
            data: nil, width: 300, height: 160, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpace(name: CGColorSpace.sRGB)!,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ))
        context.setFillColor(CGColor(gray: 1, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: 300, height: 160))
        context.setFillColor(CGColor(gray: 0, alpha: 1))
        context.fill(CGRect(x: 80, y: 50, width: 140, height: 60))
        let inkImage = try XCTUnwrap(context.makeImage())
        let inkURL = tempDir.appendingPathComponent("ink.png")
        let destination = try XCTUnwrap(CGImageDestinationCreateWithURL(inkURL as CFURL, UTType.png.identifier as CFString, 1, nil))
        CGImageDestinationAddImage(destination, inkImage, nil)
        XCTAssertTrue(CGImageDestinationFinalize(destination))
        let inkData = try Data(contentsOf: inkURL)

        let processed = try XCTUnwrap(SignatureImageRenderer.prepareImportedImage(data: inkData, removeBackground: true))
        let stats = try alphaStats(processed)
        XCTAssertEqual(stats.cornerAlpha, 0, "White background should become transparent")
        XCTAssertGreaterThan(stats.top + stats.bottom, 0, "Black ink must remain")
        XCTAssertLessThan(try XCTUnwrap(SignatureImageRenderer.cgImage(from: processed)).width, 290, "Paper margins should be trimmed")

        let original = try XCTUnwrap(SignatureImageRenderer.prepareImportedImage(data: inkData, removeBackground: false))
        XCTAssertGreaterThan(try alphaStats(original).cornerAlpha, 0, "Background removal must be opt-in")
    }

    // MARK: - Placement math

    func testInitialPlacementIsCenteredAspectCorrectAndClamped() {
        let pageAspect: CGFloat = 0.75
        let signatureAspect: CGFloat = 0.4
        let rect = SignaturePlacementMath.initialRect(centeredAt: CGPoint(x: 0.5, y: 0.5),
                                                      pageAspect: pageAspect, signatureAspect: signatureAspect)
        XCTAssertEqual(rect.width, 0.28, accuracy: 0.0001)
        XCTAssertEqual(rect.height, 0.28 * signatureAspect * pageAspect, accuracy: 0.0001)
        XCTAssertEqual(rect.midX, 0.5, accuracy: 0.0001)
        XCTAssertEqual(rect.midY, 0.5, accuracy: 0.0001)

        let edge = SignaturePlacementMath.initialRect(centeredAt: CGPoint(x: 0.01, y: 0.99),
                                                      pageAspect: pageAspect, signatureAspect: signatureAspect)
        XCTAssertGreaterThanOrEqual(edge.minX, 0)
        XCTAssertGreaterThanOrEqual(edge.minY, 0)
        XCTAssertLessThanOrEqual(edge.maxX, 1.0001)
        XCTAssertLessThanOrEqual(edge.maxY, 1.0001)
    }

    func testMoveClampsToPage() {
        let rect = CGRect(x: 0.2, y: 0.2, width: 0.3, height: 0.2)
        let moved = SignaturePlacementMath.move(rect, delta: CGSize(width: 0.8, height: -0.5))
        XCTAssertEqual(moved.maxX, 1, accuracy: 0.0001)
        XCTAssertEqual(moved.minY, 0, accuracy: 0.0001)
        XCTAssertEqual(moved.width, rect.width, accuracy: 0.0001)
        let left = SignaturePlacementMath.move(rect, delta: CGSize(width: -1, height: 0))
        XCTAssertEqual(left.minX, 0, accuracy: 0.0001)
    }

    func testCornerResizeMaintainsAspectRatioAndAnchorsOppositeCorner() {
        let pageAspect: CGFloat = 0.75
        let signatureAspect: CGFloat = 0.4
        let ratio = SignaturePlacementMath.heightPerWidth(pageAspect: pageAspect, signatureAspect: signatureAspect)
        let original = CGRect(x: 0.2, y: 0.2, width: 0.3, height: 0.3 * ratio)
        let resized = SignaturePlacementMath.resize(original, handle: .bottomRight,
                                                    translation: CGSize(width: 0.1, height: 0.05),
                                                    pageAspect: pageAspect, signatureAspect: signatureAspect)
        XCTAssertGreaterThan(resized.width, original.width)
        XCTAssertEqual(resized.height / resized.width, ratio, accuracy: 0.0001)
        XCTAssertEqual(resized.minX, original.minX, accuracy: 0.0001)
        XCTAssertEqual(resized.minY, original.minY, accuracy: 0.0001)

        let shrunk = SignaturePlacementMath.resize(original, handle: .topLeft,
                                                   translation: CGSize(width: 0.05, height: 0.05),
                                                   pageAspect: pageAspect, signatureAspect: signatureAspect)
        XCTAssertLessThan(shrunk.width, original.width)
        XCTAssertEqual(shrunk.maxX, original.maxX, accuracy: 0.0001)
        XCTAssertEqual(shrunk.maxY, original.maxY, accuracy: 0.0001)
        XCTAssertEqual(shrunk.height / shrunk.width, ratio, accuracy: 0.0001)

        let clamped = SignaturePlacementMath.resize(original, handle: .bottomRight,
                                                    translation: CGSize(width: 5, height: 5),
                                                    pageAspect: pageAspect, signatureAspect: signatureAspect)
        XCTAssertLessThanOrEqual(clamped.maxX, 1.0001)
        XCTAssertLessThanOrEqual(clamped.maxY, 1.0001)
        XCTAssertEqual(clamped.height / clamped.width, ratio, accuracy: 0.0001)
    }

    // MARK: - PDF geometry

    func testRotationGeometryMapsDisplayedTopLeftCoordinates() {
        let page = CGRect(x: 0, y: 0, width: 600, height: 800)
        let normalized = CGRect(x: 0.1, y: 0.2, width: 0.3, height: 0.25)
        XCTAssertEqual(PDFSignatureGeometry.displaySize(pageBounds: page, rotation: 0), CGSize(width: 600, height: 800))
        XCTAssertEqual(PDFSignatureGeometry.displaySize(pageBounds: page, rotation: 90), CGSize(width: 800, height: 600))
        XCTAssertEqual(PDFSignatureGeometry.displaySize(pageBounds: page, rotation: 270), CGSize(width: 800, height: 600))

        func assertRect(_ actual: CGRect, _ expected: CGRect, file: StaticString = #filePath, line: UInt = #line) {
            XCTAssertEqual(actual.minX, expected.minX, accuracy: 0.0001, file: file, line: line)
            XCTAssertEqual(actual.minY, expected.minY, accuracy: 0.0001, file: file, line: line)
            XCTAssertEqual(actual.width, expected.width, accuracy: 0.0001, file: file, line: line)
            XCTAssertEqual(actual.height, expected.height, accuracy: 0.0001, file: file, line: line)
        }
        assertRect(PDFSignatureGeometry.annotationBounds(normalizedRect: normalized, pageBounds: page, rotation: 0),
                   CGRect(x: 60, y: 440, width: 180, height: 200))
        assertRect(PDFSignatureGeometry.annotationBounds(normalizedRect: normalized, pageBounds: page, rotation: 90),
                   CGRect(x: 120, y: 80, width: 150, height: 240))
        assertRect(PDFSignatureGeometry.annotationBounds(normalizedRect: normalized, pageBounds: page, rotation: 180),
                   CGRect(x: 360, y: 160, width: 180, height: 200))
        assertRect(PDFSignatureGeometry.annotationBounds(normalizedRect: normalized, pageBounds: page, rotation: 270),
                   CGRect(x: 330, y: 480, width: 150, height: 240))
        // Negative and 360+ rotations normalize.
        XCTAssertEqual(PDFSignatureGeometry.normalizedRotation(-90), 270)
        XCTAssertEqual(PDFSignatureGeometry.normalizedRotation(450), 90)
    }

    func testSuggestedOutputUsesSignedSuffixAndAvoidsCollisions() throws {
        let source = try makePDF(pages: ["Sample"])
        let suggested = PDFSignatureGeometry.suggestedOutputURL(for: source)
        let base = source.deletingPathExtension().lastPathComponent
        XCTAssertEqual(suggested.lastPathComponent, "\(base)_signed.pdf")
        try Data("occupied".utf8).write(to: suggested)
        let second = PDFSignatureGeometry.suggestedOutputURL(for: source)
        XCTAssertEqual(second.lastPathComponent, "\(base)_signed 2.pdf")
    }

    // MARK: - Applying the signature

    func testApplySignatureWritesNewCopyPreservesOriginalAndPages() throws {
        let source = try makePDF(pages: ["Page one", "Page two"], rotations: [90, 0])
        let originalData = try Data(contentsOf: source)
        let originalDocument = try XCTUnwrap(PDFDocument(url: source))
        let signature = try XCTUnwrap(SignatureImageRenderer.renderTyped("Alexey", fontFamily: SignatureFontCatalog.handwritingFamilies()[0], fontSize: 120))
        let data = try pngData(signature)
        let placements = [
            SignaturePlacement(pageIndex: 0, rect: CGRect(x: 0.1, y: 0.2, width: 0.3, height: 0.25)),
            SignaturePlacement(pageIndex: 1, rect: CGRect(x: 0.5, y: 0.6, width: 0.2, height: 0.15)),
        ]
        let output = PDFSignatureGeometry.suggestedOutputURL(for: source)
        let result = try PDFSignatureService.applySignature(to: source, signaturePNG: data, placements: placements, outputURL: output)
        XCTAssertEqual(result, output)
        XCTAssertTrue(FileManager.default.fileExists(atPath: output.path))
        XCTAssertEqual(try Data(contentsOf: source), originalData, "Original PDF bytes must remain untouched")

        let signed = try XCTUnwrap(PDFDocument(url: output))
        XCTAssertEqual(signed.pageCount, originalDocument.pageCount)
        for index in 0..<signed.pageCount {
            let before = try XCTUnwrap(originalDocument.page(at: index))
            let after = try XCTUnwrap(signed.page(at: index))
            XCTAssertEqual(after.bounds(for: .mediaBox), before.bounds(for: .mediaBox))
            XCTAssertEqual(after.rotation, before.rotation)
            XCTAssertEqual(after.annotations.count, 1, "Page \(index) should carry exactly the new signature")
            XCTAssertEqual(after.annotations.first?.type, "Stamp")
        }
        let pageZero = try XCTUnwrap(signed.page(at: 0))
        let expected = PDFSignatureGeometry.annotationBounds(
            normalizedRect: placements[0].rect, pageBounds: pageZero.bounds(for: .mediaBox), rotation: pageZero.rotation
        )
        let actual = try XCTUnwrap(pageZero.annotations.first?.bounds)
        XCTAssertEqual(actual.minX, expected.minX, accuracy: 0.5)
        XCTAssertEqual(actual.minY, expected.minY, accuracy: 0.5)
        XCTAssertEqual(actual.width, expected.width, accuracy: 0.5)
        XCTAssertEqual(actual.height, expected.height, accuracy: 0.5)
    }


    func testStampedSignatureActuallyRendersOnTheSignedPageAndCanReplaceAChosenFile() throws {
        let source = try makePDF(pages: ["A page without ink"])
        let originalDocument = try XCTUnwrap(PDFDocument(url: source))
        let originalPage = try XCTUnwrap(originalDocument.page(at: 0))
        let originalImage = originalPage.thumbnail(of: NSSize(width: 612, height: 792), for: .mediaBox)
        let signature = try XCTUnwrap(SignatureImageRenderer.renderStrokes([
            SignatureStroke(points: [
                SignatureStrokePoint(x: 0.1, y: 0.5, pressure: 0.8),
                SignatureStrokePoint(x: 0.9, y: 0.5, pressure: 0.8),
                SignatureStrokePoint(x: 0.9, y: 0.2, pressure: 0.8),
            ])
        ]))
        let data = try pngData(signature)
        let placement = SignaturePlacement(pageIndex: 0, rect: CGRect(x: 0.2, y: 0.2, width: 0.5, height: 0.25))

        let output = tempDir.appendingPathComponent("chosen-output.pdf")
        try Data("previous contents".utf8).write(to: output)
        try PDFSignatureService.applySignature(to: source, signaturePNG: data, placements: [placement], outputURL: output)

        let signedDocument = try XCTUnwrap(PDFDocument(url: output))
        let signedPage = try XCTUnwrap(signedDocument.page(at: 0))
        let signedImage = signedPage.thumbnail(of: NSSize(width: 612, height: 792), for: .mediaBox)
        func darkPixelCount(_ image: NSImage) throws -> Int {
            let cg = try XCTUnwrap(SignatureImageRenderer.cgImage(from: image))
            var bytes = [UInt8](repeating: 0, count: cg.width * cg.height * 4)
            let context = try XCTUnwrap(CGContext(
                data: &bytes, width: cg.width, height: cg.height, bitsPerComponent: 8, bytesPerRow: cg.width * 4,
                space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            ))
            context.draw(cg, in: CGRect(x: 0, y: 0, width: cg.width, height: cg.height))
            var count = 0
            for index in stride(from: 0, to: bytes.count, by: 4) {
                let luminance = (Int(bytes[index]) + Int(bytes[index + 1]) + Int(bytes[index + 2])) / 3
                if luminance < 100 { count += 1 }
            }
            return count
        }
        XCTAssertGreaterThan(try darkPixelCount(signedImage), try darkPixelCount(originalImage) + 20,
                             "The signature annotation must be visible when the signed page is rendered")
        XCTAssertNotNil(signedPage.annotations.first)
    }

    func testApplySignatureRejectsOriginalPathEmptyPlacementsInvalidPageAndLockedPDF() throws {
        let source = try makePDF(pages: ["Page one"])
        let signature = try XCTUnwrap(SignatureImageRenderer.renderTyped("A", fontFamily: SignatureFontCatalog.handwritingFamilies()[0], fontSize: 80))
        let data = try pngData(signature)
        let placement = SignaturePlacement(pageIndex: 0, rect: CGRect(x: 0.2, y: 0.2, width: 0.3, height: 0.2))
        let output = tempDir.appendingPathComponent("out.pdf")

        XCTAssertThrowsError(try PDFSignatureService.applySignature(to: source, signaturePNG: data, placements: [], outputURL: output))
        XCTAssertThrowsError(try PDFSignatureService.applySignature(to: source, signaturePNG: data,
                                                                    placements: [SignaturePlacement(pageIndex: 7, rect: placement.rect)],
                                                                    outputURL: output))
        XCTAssertThrowsError(try PDFSignatureService.applySignature(to: source, signaturePNG: data,
                                                                    placements: [SignaturePlacement(pageIndex: 0, rect: CGRect(x: 0.9, y: 0.9, width: 0.3, height: 0.3))],
                                                                    outputURL: output))
        XCTAssertThrowsError(try PDFSignatureService.applySignature(to: source, signaturePNG: data,
                                                                    placements: [placement], outputURL: source)) { error in
            XCTAssertTrue(error.localizedDescription.contains("never overwrites"), error.localizedDescription)
        }
        XCTAssertFalse(FileManager.default.fileExists(atPath: output.path), "Failed validation must not create an output file")

        let protected = try PDFProcessingService.encrypt(source, password: "secret")
        XCTAssertThrowsError(try PDFSignatureService.applySignature(to: protected, signaturePNG: data,
                                                                    placements: [placement], outputURL: output)) { error in
            XCTAssertTrue(error.localizedDescription.localizedCaseInsensitiveContains("password"), error.localizedDescription)
        }
    }

    // MARK: - Signature store

    func testLocalSignatureStorePersistsRenamesDeletesAndSetsPermissions() throws {
        let directory = tempDir.appendingPathComponent("Signatures", isDirectory: true)
        let store = SignatureStore(directory: directory)
        let signature = try XCTUnwrap(SignatureImageRenderer.renderTyped("Alexey", fontFamily: SignatureFontCatalog.handwritingFamilies()[0], fontSize: 100))
        let data = try pngData(signature)
        XCTAssertThrowsError(try store.save(data: Data("bad".utf8), name: "Bad"))
        let record = try store.save(data: data, name: "  My Signature  ")
        XCTAssertEqual(record.name, "My Signature")
        XCTAssertEqual(store.list().count, 1)
        let fileURL = directory.appendingPathComponent(record.fileName)
        XCTAssertNotNil(store.imageData(for: record))
        let attributes = try FileManager.default.attributesOfItem(atPath: fileURL.path)
        let permissions = (attributes[.posixPermissions] as? NSNumber)?.intValue ?? 0
        XCTAssertEqual(permissions & 0o777, 0o600)
        let directoryAttributes = try FileManager.default.attributesOfItem(atPath: directory.path)
        let directoryPermissions = (directoryAttributes[.posixPermissions] as? NSNumber)?.intValue ?? 0
        XCTAssertEqual(directoryPermissions & 0o777, 0o700)
        XCTAssertEqual(try store.save(data: data, name: "  ").name, "Signature")

        let renamed = try store.rename(id: record.id, to: "Work")
        XCTAssertEqual(renamed.name, "Work")
        XCTAssertEqual(store.list().first(where: { $0.id == record.id })?.name, "Work")
        XCTAssertThrowsError(try store.rename(id: record.id, to: "   "))

        // A fresh store instance reads the persisted local index.
        let reopened = SignatureStore(directory: directory)
        XCTAssertTrue(reopened.list().contains(where: { $0.id == record.id && $0.name == "Work" }))
        try reopened.delete(id: record.id)
        XCTAssertFalse(FileManager.default.fileExists(atPath: fileURL.path))
        XCTAssertNil(reopened.list().first(where: { $0.id == record.id }))
        XCTAssertThrowsError(try reopened.delete(id: record.id))
    }
}
