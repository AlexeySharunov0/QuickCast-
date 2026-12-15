import Foundation
import AppKit
import CoreGraphics
import CoreText

/// Built-in document → PDF conversion that needs no external tools.
///
/// Loads DOC/DOCX/RTF/ODT/HTML/TXT (and other text formats) via `NSAttributedString`
/// and renders them to a paginated PDF with CoreText, preserving fonts, styles and
/// paragraph layout.
enum BuiltInDocumentPDF {

    static func convert(_ url: URL) throws -> URL {
        let attributed = try loadAttributedString(url)
        let output = DocumentConversionService.uniqueOutputURL(for: url, ext: "pdf")
        try render(attributed, to: output)
        return output
    }

    static func loadAttributedString(_ url: URL) throws -> NSAttributedString {
        let ext = url.pathExtension.lowercased()

        // Plain-text / developer formats: read the raw text.
        let plainExtensions: Set<String> = [
            "txt", "text", "md", "markdown", "csv", "tsv", "log", "json", "yaml", "yml", "toml",
            "ini", "cfg", "conf", "sql", "xml", "py", "js", "ts", "tsx", "jsx", "css", "scss",
            "java", "c", "h", "cpp", "hpp", "go", "rs", "sh", "bash", "zsh", "swift", "kt", "php",
        ]
        if plainExtensions.contains(ext) {
            guard let text = try? String(contentsOf: url, encoding: .utf8) else {
                throw ProcessingError.failed("Could not read \(url.lastPathComponent) as text.")
            }
            let font = NSFont.monospacedSystemFont(ofSize: 11, weight: .regular)
            return NSAttributedString(string: text, attributes: [.font: font])
        }

        let type: NSAttributedString.DocumentType
        switch ext {
        case "doc": type = .docFormat
        case "docx", "docm": type = .officeOpenXML
        case "rtf": type = .rtf
        case "rtfd": type = .rtfd
        case "odt": type = .openDocument
        case "html", "htm": type = .html
        case "webarchive": type = .webArchive
        case "xls", "xlsx", "xlsm", "ods", "ppt", "pptx", "pptm", "odp":
            throw ProcessingError.unsupported(
                "Converting \(ext.uppercased()) to PDF requires LibreOffice (brew install --cask libreoffice)."
            )
        default:
            throw ProcessingError.unsupported("Built-in PDF conversion does not support .\(ext).")
        }

        var attributes: NSDictionary?
        do {
            return try NSAttributedString(
                url: url,
                options: [.documentType: type],
                documentAttributes: &attributes
            )
        } catch {
            throw ProcessingError.failed("Could not read \(url.lastPathComponent): \(error.localizedDescription)")
        }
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
