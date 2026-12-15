import Foundation
import CoreGraphics
import ImageIO
import UniformTypeIdentifiers
import PDFKit
import AppKit
import Vision

/// Comprehensive local PDF processing built on PDFKit and Vision. Every operation writes
/// a new file (never overwrites the original).
public enum PDFProcessingService {

    // MARK: - Merge / split / rearrange

    public static func merge(_ urls: [URL]) throws -> URL {
        guard urls.count >= 2 else { throw ProcessingError.failed("Merge needs at least two PDFs") }
        let merged = PDFDocument()
        for url in urls {
            guard let source = PDFDocument(url: url) else {
                throw ProcessingError.failed("Could not read PDF: \(url.lastPathComponent)")
            }
            for index in 0..<source.pageCount {
                guard let page = source.page(at: index) else { continue }
                merged.insert(page, at: merged.pageCount)
            }
        }
        let output = unique(urls[0], suffix: "merged", ext: "pdf")
        guard merged.write(to: output) else { throw ProcessingError.failed("Could not write merged PDF") }
        return output
    }

    /// Splits a PDF into one file per page range (0-based inclusive page indices).
    public static func split(_ url: URL, ranges: [ClosedRange<Int>]) throws -> [URL] {
        guard let document = PDFDocument(url: url) else {
            throw ProcessingError.failed("Could not read PDF: \(url.lastPathComponent)")
        }
        var outputs: [URL] = []
        for (part, range) in ranges.enumerated() {
            let partDocument = PDFDocument()
            for index in range where index >= 0 && index < document.pageCount {
                guard let page = document.page(at: index) else { continue }
                partDocument.insert(page, at: partDocument.pageCount)
            }
            let output = unique(url, suffix: "part\(part + 1)", ext: "pdf")
            guard partDocument.write(to: output) else { throw ProcessingError.failed("Could not write split PDF") }
            outputs.append(output)
        }
        return outputs
    }

    public static func splitEveryPage(_ url: URL) throws -> [URL] {
        guard let document = PDFDocument(url: url) else {
            throw ProcessingError.failed("Could not read PDF: \(url.lastPathComponent)")
        }
        return try split(url, ranges: (0..<document.pageCount).map { $0...$0 })
    }

    public static func reorder(_ url: URL, order: [Int]) throws -> URL {
        guard let document = PDFDocument(url: url) else {
            throw ProcessingError.failed("Could not read PDF: \(url.lastPathComponent)")
        }
        let reordered = PDFDocument()
        for index in order {
            guard index >= 0, index < document.pageCount, let page = document.page(at: index) else {
                throw ProcessingError.failed("Invalid page order")
            }
            reordered.insert(page, at: reordered.pageCount)
        }
        let output = unique(url, suffix: "reordered", ext: "pdf")
        guard reordered.write(to: output) else { throw ProcessingError.failed("Could not write reordered PDF") }
        return output
    }

    public static func deletePages(_ url: URL, indices: Set<Int>) throws -> URL {
        guard let document = PDFDocument(url: url) else {
            throw ProcessingError.failed("Could not read PDF: \(url.lastPathComponent)")
        }
        let result = PDFDocument()
        for index in 0..<document.pageCount where !indices.contains(index) {
            guard let page = document.page(at: index) else { continue }
            result.insert(page, at: result.pageCount)
        }
        let output = unique(url, suffix: "trimmed", ext: "pdf")
        guard result.write(to: output) else { throw ProcessingError.failed("Could not write PDF") }
        return output
    }

    public static func rotate(_ url: URL, angleDegrees: Int, pages: Set<Int>? = nil) throws -> URL {
        guard let document = PDFDocument(url: url) else {
            throw ProcessingError.failed("Could not read PDF: \(url.lastPathComponent)")
        }
        for index in 0..<document.pageCount {
            if let pages, !pages.contains(index) { continue }
            document.page(at: index)?.rotation += angleDegrees
        }
        let output = unique(url, suffix: "rotated", ext: "pdf")
        guard document.write(to: output) else { throw ProcessingError.failed("Could not write rotated PDF") }
        return output
    }

    // MARK: - Compress

    /// Compresses a PDF by re-rasterizing pages at the given DPI and JPEG quality. This
    /// is most effective for image-heavy PDFs; fully vector PDFs may not shrink.
    public static func compress(_ url: URL, quality: CGFloat = 0.7, dpi: CGFloat = 150) throws -> URL {
        guard let document = PDFDocument(url: url) else {
            throw ProcessingError.failed("Could not read PDF: \(url.lastPathComponent)")
        }
        let result = PDFDocument()
        for index in 0..<document.pageCount {
            guard let page = document.page(at: index) else { continue }
            let bounds = page.bounds(for: .mediaBox)
            let scale = dpi / 72.0
            let size = NSSize(width: bounds.width * scale, height: bounds.height * scale)
            let thumbnail = page.thumbnail(of: size, for: .mediaBox)
            guard let cgImage = thumbnail.cgImage(forProposedRect: nil, context: nil, hints: nil) else { continue }
            let jpeg = jpegData(cgImage, quality: quality)
            guard let image = NSImage(data: jpeg), let pdfPage = PDFPage(image: image) else { continue }
            result.insert(pdfPage, at: result.pageCount)
        }
        let output = unique(url, suffix: "compressed", ext: "pdf")
        guard result.write(to: output) else { throw ProcessingError.failed("Could not write compressed PDF") }
        return output
    }

    // MARK: - Page numbers & signing

    public static func addPageNumbers(_ url: URL) throws -> URL {
        guard let document = PDFDocument(url: url) else {
            throw ProcessingError.failed("Could not read PDF: \(url.lastPathComponent)")
        }
        for index in 0..<document.pageCount {
            guard let page = document.page(at: index) else { continue }
            let bounds = page.bounds(for: .mediaBox)
            let box = CGRect(x: bounds.midX - 20, y: 18, width: 40, height: 18)
            let annotation = PDFAnnotation(bounds: box, forType: .freeText, withProperties: nil)
            annotation.contents = "\(index + 1)"
            page.addAnnotation(annotation)
        }
        let output = unique(url, suffix: "numbered", ext: "pdf")
        guard document.write(to: output) else { throw ProcessingError.failed("Could not write numbered PDF") }
        return output
    }

    /// Places a signature image onto a page. `rect` uses normalized (0...1) coordinates
    /// with a top-left origin; it is mapped into PDF space.
    public static func sign(_ url: URL, signatureImage: URL, pageIndex: Int, rect: CGRect) throws -> URL {
        guard let document = PDFDocument(url: url) else {
            throw ProcessingError.failed("Could not read PDF: \(url.lastPathComponent)")
        }
        guard let image = NSImage(contentsOf: signatureImage) else {
            throw ProcessingError.failed("Could not read signature image")
        }
        guard let page = document.page(at: pageIndex) else {
            throw ProcessingError.failed("Invalid page index")
        }
        let bounds = page.bounds(for: .mediaBox)
        let box = CGRect(
            x: rect.minX * bounds.width,
            y: (1 - rect.maxY) * bounds.height,
            width: rect.width * bounds.width,
            height: rect.height * bounds.height
        )
        page.addAnnotation(SignatureAnnotation(bounds: box, image: image))
        let output = unique(url, suffix: "signed", ext: "pdf")
        guard document.write(to: output) else { throw ProcessingError.failed("Could not write signed PDF") }
        return output
    }

    // MARK: - Forms & passwords

    public static func fillForm(_ url: URL, values: [String: String]) throws -> URL {
        guard let document = PDFDocument(url: url) else {
            throw ProcessingError.failed("Could not read PDF: \(url.lastPathComponent)")
        }
        var filled = 0
        for index in 0..<document.pageCount {
            for annotation in document.page(at: index)?.annotations ?? [] {
                guard let fieldName = annotation.fieldName, let value = values[fieldName] else { continue }
                annotation.setValue(value, forAnnotationKey: .widgetValue)
                filled += 1
            }
        }
        let output = unique(url, suffix: "filled", ext: "pdf")
        guard document.write(to: output) else { throw ProcessingError.failed("Could not write PDF") }
        return output
    }

    public static func encrypt(_ url: URL, password: String) throws -> URL {
        guard let document = PDFDocument(url: url) else {
            throw ProcessingError.failed("Could not read PDF: \(url.lastPathComponent)")
        }
        let output = unique(url, suffix: "protected", ext: "pdf")
        let options: [PDFDocumentWriteOption: Any] = [
            .userPasswordOption: password,
            .ownerPasswordOption: password,
        ]
        guard document.write(to: output, withOptions: options) else {
            throw ProcessingError.failed("Could not write protected PDF")
        }
        return output
    }

    public static func decrypt(_ url: URL, password: String) throws -> URL {
        let qpdf = ["/opt/homebrew/bin/qpdf", "/usr/local/bin/qpdf", "/usr/bin/qpdf"]
            .first { FileManager.default.isExecutableFile(atPath: $0) }
        guard let qpdf else {
            throw ProcessingError.unsupported("Removing a PDF password requires the free `qpdf` tool (brew install qpdf). PDFKit cannot remove passwords.")
        }
        let output = unique(url, suffix: "unlocked", ext: "pdf")
        let process = Process()
        process.executableURL = URL(fileURLWithPath: qpdf)
        process.arguments = ["--password=\(password)", "--decrypt", url.path, output.path]
        try process.run()
        process.waitUntilExit()
        guard process.terminationStatus == 0 else {
            throw ProcessingError.failed("qpdf failed to remove the password")
        }
        return output
    }

    // MARK: - Conversion

    public static func toImages(_ url: URL, dpi: CGFloat = 200, format: OutputImageFormat = .png) throws -> [URL] {
        guard let document = PDFDocument(url: url) else {
            throw ProcessingError.failed("Could not read PDF: \(url.lastPathComponent)")
        }
        var outputs: [URL] = []
        let directory = url.deletingLastPathComponent()
        let base = url.deletingPathExtension().lastPathComponent
        for index in 0..<document.pageCount {
            guard let page = document.page(at: index) else { continue }
            let bounds = page.bounds(for: .mediaBox)
            let scale = dpi / 72.0
            let size = NSSize(width: bounds.width * scale, height: bounds.height * scale)
            let thumbnail = page.thumbnail(of: size, for: .mediaBox)
            guard let cgImage = thumbnail.cgImage(forProposedRect: nil, context: nil, hints: nil) else { continue }
            let output = uniqueIn(directory, base: "\(base) page \(index + 1)", ext: format.fileExtension)
            guard let destination = CGImageDestinationCreateWithURL(output as CFURL, format.uniformType.identifier as CFString, 1, nil) else {
                throw ProcessingError.failed("Could not create output image")
            }
            CGImageDestinationAddImage(destination, cgImage, nil)
            guard CGImageDestinationFinalize(destination) else {
                throw ProcessingError.failed("Could not write page image")
            }
            outputs.append(output)
        }
        return outputs
    }

    public static func fromImages(_ urls: [URL]) throws -> URL {
        guard !urls.isEmpty else { throw ProcessingError.noInput }
        let document = PDFDocument()
        for url in urls {
            guard let image = NSImage(contentsOf: url), let page = PDFPage(image: image) else {
                throw ProcessingError.failed("Could not read image: \(url.lastPathComponent)")
            }
            document.insert(page, at: document.pageCount)
        }
        let output = unique(urls[0], suffix: "converted", ext: "pdf")
        guard document.write(to: output) else { throw ProcessingError.failed("Could not write PDF") }
        return output
    }

    // MARK: - Text & OCR

    public static func extractText(_ url: URL) throws -> String {
        guard let document = PDFDocument(url: url) else {
            throw ProcessingError.failed("Could not read PDF: \(url.lastPathComponent)")
        }
        return document.string ?? ""
    }

    public static func ocr(_ url: URL) throws -> String {
        guard let document = PDFDocument(url: url) else {
            throw ProcessingError.failed("Could not read PDF: \(url.lastPathComponent)")
        }
        var result = ""
        for index in 0..<document.pageCount {
            guard let page = document.page(at: index) else { continue }
            let bounds = page.bounds(for: .mediaBox)
            let scale = 200.0 / 72.0
            let size = NSSize(width: bounds.width * scale, height: bounds.height * scale)
            let thumbnail = page.thumbnail(of: size, for: .mediaBox)
            guard let cgImage = thumbnail.cgImage(forProposedRect: nil, context: nil, hints: nil) else { continue }
            let request = VNRecognizeTextRequest()
            request.recognitionLevel = .accurate
            let handler = VNImageRequestHandler(cgImage: cgImage, options: [:])
            try handler.perform([request])
            for observation in request.results ?? [] {
                if let candidate = observation.topCandidates(1).first {
                    result += candidate.string + "\n"
                }
            }
            result += "\n"
        }
        return result
    }

    public static func pageCount(_ url: URL) -> Int {
        PDFDocument(url: url)?.pageCount ?? 0
    }

    // MARK: - Helpers

    private static func jpegData(_ image: CGImage, quality: CGFloat) -> Data {
        let rep = NSBitmapImageRep(cgImage: image)
        return rep.representation(using: .jpeg, properties: [.compressionFactor: quality]) ?? Data()
    }

    private static func unique(_ source: URL, suffix: String, ext: String) -> URL {
        uniqueIn(source.deletingLastPathComponent(), base: "\(source.deletingPathExtension().lastPathComponent) \(suffix)", ext: ext)
    }

    private static func uniqueIn(_ directory: URL, base: String, ext: String) -> URL {
        var url = directory.appendingPathComponent("\(base).\(ext)")
        var counter = 2
        while FileManager.default.fileExists(atPath: url.path) {
            url = directory.appendingPathComponent("\(base) \(counter).\(ext)")
            counter += 1
        }
        return url
    }
}

/// A PDF annotation that draws an image (used to place signatures).
private final class SignatureAnnotation: PDFAnnotation {
    private let signature: NSImage

    init(bounds: CGRect, image: NSImage) {
        self.signature = image
        super.init(bounds: bounds, forType: .stamp, withProperties: nil)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func draw(with box: PDFDisplayBox, in context: CGContext) {
        if let cgImage = signature.cgImage(forProposedRect: nil, context: nil, hints: nil) {
            context.saveGState()
            context.draw(cgImage, in: bounds)
            context.restoreGState()
        }
    }
}
