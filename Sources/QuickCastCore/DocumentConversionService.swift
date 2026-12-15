import Foundation

/// Converts documents (DOC/DOCX/RTF/ODT/TXT/HTML/PPT/XLS and more) to PDF or plain text,
/// entirely locally.
///
/// - PDF uses LibreOffice headless when installed (free, preserves formatting).
/// - TXT uses the built-in `textutil` (per-file, to avoid its directory-output quirk).
public enum DocumentConversionService {

    /// Converts documents to PDF via LibreOffice headless. Throws a clear error when
    /// LibreOffice is not installed.
    public static func convertToPDF(_ urls: [URL]) throws -> [URL] {
        guard !urls.isEmpty else { throw ProcessingError.noInput }
        guard let soffice = locateLibreOffice() else {
            throw ProcessingError.unsupported(
                "Converting documents to PDF requires the free LibreOffice app. Install it with: brew install --cask libreoffice"
            )
        }

        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("QuickCastDoc-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let process = Process()
        process.executableURL = soffice
        process.arguments = ["--headless", "--convert-to", "pdf", "--outdir", tempDir.path] + urls.map(\.path)
        try process.run()
        process.waitUntilExit()
        guard process.terminationStatus == 0 else {
            throw ProcessingError.failed("Document conversion to PDF failed for the selected format.")
        }

        let produced = (try? FileManager.default.contentsOfDirectory(at: tempDir, includingPropertiesForKeys: nil)) ?? []
        var outputs: [URL] = []
        for file in produced where file.pathExtension.lowercased() == "pdf" {
            let base = file.deletingPathExtension().lastPathComponent
            guard let source = urls.first(where: { $0.deletingPathExtension().lastPathComponent == base }) else { continue }
            let destination = uniqueURL(for: source, ext: "pdf")
            try FileManager.default.copyItem(at: file, to: destination)
            outputs.append(destination)
        }
        guard !outputs.isEmpty else {
            throw ProcessingError.failed("No PDF output was produced. The format may be unsupported.")
        }
        return outputs
    }

    /// Converts documents to plain text using the built-in `textutil`.
    public static func convertToTXT(_ urls: [URL]) throws -> [URL] {
        guard !urls.isEmpty else { throw ProcessingError.noInput }
        var outputs: [URL] = []
        for url in urls {
            let destination = uniqueURL(for: url, ext: "txt")
            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/usr/bin/textutil")
            process.arguments = ["-convert", "txt", "-output", destination.path, url.path]
            try process.run()
            process.waitUntilExit()
            guard process.terminationStatus == 0 else {
                throw ProcessingError.failed("Could not convert \(url.lastPathComponent) to text — the format may be unsupported.")
            }
            outputs.append(destination)
        }
        return outputs
    }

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

    private static func uniqueURL(for source: URL, ext: String) -> URL {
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
}
