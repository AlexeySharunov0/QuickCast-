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

    // MARK: - Page arrangement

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

    // MARK: - Forms & passwords

    public static func formFieldNames(_ url: URL) -> [String] {
        guard let document = PDFDocument(url: url) else { return [] }
        var names: [String] = []
        var seen = Set<String>()
        for index in 0..<document.pageCount {
            for annotation in document.page(at: index)?.annotations ?? [] {
                guard let name = annotation.fieldName, !name.isEmpty, seen.insert(name).inserted else { continue }
                names.append(name)
            }
        }
        return names
    }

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
        let output = unique(url, suffix: "unlocked", ext: "pdf")
        do {
            try rewriteUnlockedPDF(url, password: password, to: output)
            if let check = PDFDocument(url: output), !check.isLocked, (check.pageCount) > 0 {
                return output
            }
        } catch {
            try? FileManager.default.removeItem(at: output)
            if case ProcessingError.failed(let message) = error, message.hasPrefix("Wrong password") {
                throw error
            }
        }
        try? FileManager.default.removeItem(at: output)
        return try decryptWithQPDF(url, password: password, output: output)
    }

    /// Copies pages into a new PDF context so the output has no encryption dictionary.
    /// PDFKit's `write` keeps the original security even after `unlock(withPassword:)`.
    private static func rewriteUnlockedPDF(_ url: URL, password: String, to output: URL) throws {
        guard let provider = CGDataProvider(url: url as CFURL), let source = CGPDFDocument(provider) else {
            throw ProcessingError.failed("Could not read PDF: \(url.lastPathComponent)")
        }
        if source.isEncrypted {
            guard source.unlockWithPassword(password) else {
                throw ProcessingError.failed("Wrong password for \(url.lastPathComponent).")
            }
        }
        guard source.numberOfPages > 0, let first = source.page(at: 1) else {
            throw ProcessingError.failed("This PDF has no pages.")
        }
        var mediaBox = first.getBoxRect(.mediaBox)
        guard let context = CGContext(output as CFURL, mediaBox: &mediaBox, nil) else {
            throw ProcessingError.failed("Could not write unlocked PDF")
        }
        for index in 1...source.numberOfPages {
            guard let page = source.page(at: index) else { continue }
            let box = page.getBoxRect(.mediaBox)
            context.beginPDFPage([kCGPDFContextMediaBox: box] as CFDictionary)
            context.drawPDFPage(page)
            context.endPDFPage()
        }
        context.closePDF()
    }

    private static func decryptWithQPDF(_ url: URL, password: String, output: URL) throws -> URL {
        let qpdf = ["/opt/homebrew/bin/qpdf", "/usr/local/bin/qpdf", "/usr/bin/qpdf"]
            .first { FileManager.default.isExecutableFile(atPath: $0) }
        guard let qpdf else {
            throw ProcessingError.unsupported("This PDF stayed encrypted after unlock. Install qpdf to strip the password: brew install qpdf")
        }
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
        let directory = OutputLocation.directory(for: url)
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
        guard !document.isLocked else {
            throw ProcessingError.failed("This PDF is password-protected. Unlock it first, then extract text.")
        }
        return (0..<document.pageCount).compactMap { document.page(at: $0)?.string }.joined(separator: "\n\n")
    }

    /// OCRs one PDF page with Vision (automatic language detection). Returns text in
    /// reading order. Shared by the OCR action and the universal Extract Text service.
    public static func ocrPage(_ page: PDFPage, dpi: CGFloat = 200) throws -> String {
        let bounds = page.bounds(for: .mediaBox)
        let scale = dpi / 72.0
        let size = NSSize(width: bounds.width * scale, height: bounds.height * scale)
        let thumbnail = page.thumbnail(of: size, for: .mediaBox)
        guard let cgImage = thumbnail.cgImage(forProposedRect: nil, context: nil, hints: nil) else {
            throw ProcessingError.failed("Could not render PDF page for OCR.")
        }
        return try OCRService.recognize(cgImage: cgImage)
    }

    public static func ocr(_ url: URL) throws -> String {
        guard let document = PDFDocument(url: url) else {
            throw ProcessingError.failed("Could not read PDF: \(url.lastPathComponent)")
        }
        guard !document.isLocked else {
            throw ProcessingError.failed("This PDF is password-protected. Unlock it first, then OCR it.")
        }
        var result: [String] = []
        for index in 0..<document.pageCount {
            guard let page = document.page(at: index) else { continue }
            let text = try ocrPage(page)
            if !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { result.append(text) }
        }
        return result.joined(separator: "\n\n")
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
        OutputLocation.uniqueFile(for: source, ext: ext, suffix: suffix)
    }

    private static func uniqueIn(_ directory: URL, base: String, ext: String) -> URL {
        OutputLocation.uniqueFile(base: base, ext: ext, directory: directory)
    }
}
