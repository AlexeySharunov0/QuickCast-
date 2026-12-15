import Foundation

/// Converts documents (DOC/DOCX/RTF/ODT/TXT/HTML/PPT/XLS and more) to other document
/// formats, entirely locally.
///
/// - PDF and Office/OpenDocument targets use LibreOffice headless when installed (free,
///   preserves formatting).
/// - TXT/RTF/HTML/DOC/DOCX/ODT use the built-in `textutil`.
public enum DocumentConversionService {

    /// Converts one or more documents to `target` and returns the new files.
    public static func convert(_ urls: [URL], to target: FileFormat) throws -> [URL] {
        guard !urls.isEmpty else { throw ProcessingError.noInput }

        // PDF: use LibreOffice when installed (best fidelity), otherwise the built-in
        // NSAttributedString → CoreText renderer, which needs no external tools.
        if target == .pdf {
            if locateLibreOffice() != nil {
                return try convertViaLibreOffice(urls, to: target)
            }
            return try urls.map { try BuiltInDocumentPDF.convert($0) }
        }

        switch target {
        case .csv, .xls, .xlsx, .ods, .ppt, .pptx, .odp:
            return try convertViaLibreOffice(urls, to: target)
        case .txt, .rtf, .html, .doc, .docx, .odt:
            return try convertViaTextutil(urls, to: target)
        default:
            throw ProcessingError.unsupported("Document conversion to \(target.displayName) is not supported.")
        }
    }

    /// Convenience single-file conversion.
    public static func convert(_ url: URL, to target: FileFormat) throws -> URL {
        try convert([url], to: target)[0]
    }

    /// Backward-compatible entry points used by the older action handlers.
    public static func convertToPDF(_ urls: [URL]) throws -> [URL] { try convert(urls, to: .pdf) }
    public static func convertToTXT(_ urls: [URL]) throws -> [URL] { try convert(urls, to: .txt) }

    // MARK: - Helpers

    static func locateLibreOffice() -> URL? {
        let candidates = [
            "/Applications/LibreOffice.app/Contents/MacOS/soffice",
            "/opt/homebrew/bin/soffice",
            "/usr/local/bin/soffice",
        ]
        for path in candidates where FileManager.default.isExecutableFile(atPath: path) {
            return URL(fileURLWithPath: path)
        }
        return nil
    }

    public static func uniqueOutputURL(for source: URL, ext: String) -> URL {
        let directory = source.deletingLastPathComponent()
        let base = source.deletingPathExtension().lastPathComponent
        var url = directory.appendingPathComponent("\(base).\(ext)")
        var counter = 2
        while FileManager.default.fileExists(atPath: url.path) {
            url = directory.appendingPathComponent("\(base) \(counter).\(ext)")
            counter += 1
        }
        return url
    }

    static func outputExtension(for target: FileFormat) -> String {
        switch target {
        case .doc: return "doc"
        case .docx: return "docx"
        case .odt: return "odt"
        case .rtf: return "rtf"
        case .html: return "html"
        case .csv: return "csv"
        case .xls: return "xls"
        case .xlsx: return "xlsx"
        case .ods: return "ods"
        case .ppt: return "ppt"
        case .pptx: return "pptx"
        case .odp: return "odp"
        case .pdf: return "pdf"
        case .txt: return "txt"
        default: return target.rawValue
        }
    }

    private static func textutilFilter(for target: FileFormat) -> String {
        switch target {
        case .txt: return "txt"
        case .rtf: return "rtf"
        case .html: return "html"
        case .doc: return "doc"
        case .docx: return "docx"
        case .odt: return "odt"
        default: return "txt"
        }
    }

    private static func libreOfficeFilter(for target: FileFormat) -> String {
        switch target {
        case .pdf: return "pdf"
        case .txt: return "txt"
        case .rtf: return "rtf"
        case .html: return "html"
        case .doc: return "doc"
        case .docx: return "docx"
        case .odt: return "odt"
        case .csv: return "csv"
        case .xls: return "xls"
        case .xlsx: return "xlsx"
        case .ods: return "ods"
        case .ppt: return "ppt"
        case .pptx: return "pptx"
        case .odp: return "odp"
        default: return "pdf"
        }
    }

    private static func convertViaTextutil(_ urls: [URL], to target: FileFormat) throws -> [URL] {
        var outputs: [URL] = []
        for url in urls {
            let destination = uniqueOutputURL(for: url, ext: outputExtension(for: target))

            // Markdown is plain text: textutil cannot read it, so convert md→txt directly.
            if ["md", "markdown"].contains(url.pathExtension.lowercased()), target == .txt {
                let text = try String(contentsOf: url, encoding: .utf8)
                try text.write(to: destination, atomically: true, encoding: .utf8)
                outputs.append(destination)
                continue
            }

            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/usr/bin/textutil")
            process.arguments = ["-convert", textutilFilter(for: target), "-output", destination.path, url.path]
            try process.run()
            process.waitUntilExit()
            guard process.terminationStatus == 0 else {
                throw ProcessingError.failed("Could not convert \(url.lastPathComponent) to \(target.displayName) — the format may be unsupported.")
            }
            outputs.append(destination)
        }
        return outputs
    }

    private static func convertViaLibreOffice(_ urls: [URL], to target: FileFormat) throws -> [URL] {
        guard let soffice = locateLibreOffice() else {
            throw ProcessingError.unsupported(
                "Converting documents to \(target.displayName) requires the free LibreOffice app. Install it with: brew install --cask libreoffice"
            )
        }
        let extension_ = outputExtension(for: target)
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("QuickCastDoc-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let process = Process()
        process.executableURL = soffice
        process.arguments = ["--headless", "--convert-to", libreOfficeFilter(for: target), "--outdir", tempDir.path] + urls.map(\.path)
        try process.run()
        process.waitUntilExit()
        guard process.terminationStatus == 0 else {
            throw ProcessingError.failed("Document conversion to \(target.displayName) failed for the selected format.")
        }

        let produced = (try? FileManager.default.contentsOfDirectory(at: tempDir, includingPropertiesForKeys: nil)) ?? []
        var outputs: [URL] = []
        for file in produced where file.pathExtension.lowercased() == extension_ {
            let base = file.deletingPathExtension().lastPathComponent
            guard let source = urls.first(where: { $0.deletingPathExtension().lastPathComponent == base }) else { continue }
            let destination = uniqueOutputURL(for: source, ext: extension_)
            try FileManager.default.copyItem(at: file, to: destination)
            outputs.append(destination)
        }
        guard !outputs.isEmpty else {
            throw ProcessingError.failed("No \(target.displayName) output was produced. The format may be unsupported.")
        }
        return outputs
    }
}
