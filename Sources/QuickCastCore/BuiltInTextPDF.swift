import Foundation
import AppKit
import CoreGraphics
import CoreText

/// Renders **plain-text** documents (TXT, Markdown, etc.) to PDF.
///
/// This is intentionally limited to formats that have no rich layout. Office documents
/// (DOC/DOCX/RTF/ODT/HTML/XLS/PPT…) must go through LibreOffice so tables, images,
/// columns, shapes and colours survive the conversion.
enum BuiltInTextPDF {

    static let plainTextExtensions: Set<String> = ["txt", "text", "md", "markdown"]

    static func isPlainText(_ url: URL) -> Bool {
        plainTextExtensions.contains(url.pathExtension.lowercased())
    }

    static func convert(_ url: URL) throws -> URL {
        try convert(text: try plainText(url), nextTo: url)
    }

    static func convert(text: String, nextTo source: URL, title: String? = nil) throws -> URL {
        let body = title.map { $0 + "\n\n" + text } ?? text
        let attributed = NSAttributedString(
            string: body,
            attributes: [.font: NSFont.monospacedSystemFont(ofSize: 11, weight: .regular)]
        )
        let output = DocumentConversionService.uniqueOutputURL(for: source, ext: "pdf")
        try render(attributed, to: output)
        return output
    }

    static func plainText(_ url: URL) throws -> String {
        guard let text = try? String(contentsOf: url, encoding: .utf8) else {
            throw ProcessingError.failed("Could not read \(url.lastPathComponent) as text.")
        }
        return text
    }

    static func render(_ attributed: NSAttributedString, to url: URL) throws {
        let pageSize = CGSize(width: 612, height: 792) // US Letter at 72 dpi
        let margin: CGFloat = 54
        let contentRect = CGRect(
            x: margin, y: margin,
            width: pageSize.width - 2 * margin,
            height: pageSize.height - 2 * margin
        )

        var mediaBox = CGRect(origin: .zero, size: pageSize)
        guard let pdf = CGContext(url as CFURL, mediaBox: &mediaBox, nil) else {
            throw ProcessingError.failed("Could not create PDF output.")
        }

        let totalLength = attributed.length
        if totalLength == 0 {
            pdf.beginPDFPage(nil)
            pdf.endPDFPage()
            pdf.closePDF()
            return
        }

        let framesetter = CTFramesetterCreateWithAttributedString(attributed as CFAttributedString)
        var offset = 0
        repeat {
            pdf.beginPDFPage(nil)
            let frame = CTFramesetterCreateFrame(
                framesetter,
                CFRange(location: offset, length: 0),
                CGPath(rect: contentRect, transform: nil),
                nil
            )
            CTFrameDraw(frame, pdf)
            let visible = CTFrameGetVisibleStringRange(frame)
            pdf.endPDFPage()
            if visible.length == 0 { break }
            offset += visible.length
        } while offset < totalLength
        pdf.closePDF()
    }
}
