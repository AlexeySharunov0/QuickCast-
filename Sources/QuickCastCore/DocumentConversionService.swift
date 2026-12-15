import Foundation

/// Routes document conversions to the engine that preserves the most layout:
///
/// - **Rich Office documents** (DOC/DOCX/RTF/ODT/HTML/XLS/XLSX/ODS/CSV/PPT/PPTX/ODP)
///   → **LibreOffice headless**, which understands tables, shapes, images, columns,
///   fonts, headers/footers and page layout.
/// - **Plain text** (TXT/MD) → built-in CoreText renderer (no rich layout to preserve).
/// - **TXT extraction** → `textutil` (text-only by definition).
///
/// Nothing is ever renamed; every conversion produces a real new file and the original
/// is left untouched.
/// How a conversion should treat missing-font alternatives after preflight.
public enum FontConversionPolicy: Sendable {
    /// Apply the user-confirmed/local alternatives (the normal pipeline).
    case applyAlternatives
    /// The user chose "Continue Without Replacement": leave missing fonts to the
    /// conversion engine's own fallback instead of applying QuickCast's aliases.
    case noAlternatives
}

public enum DocumentConversionService {

    // MARK: - Public conversion

    public static func convert(_ urls: [URL], to target: FileFormat, fontPolicy: FontConversionPolicy = .applyAlternatives) throws -> [URL] {
        guard !urls.isEmpty else { throw ProcessingError.noInput }
        return try urls.map { try convert($0, to: target, fontPolicy: fontPolicy) }
    }

    public static func convert(_ url: URL, to target: FileFormat, fontPolicy: FontConversionPolicy = .applyAlternatives) throws -> URL {
        try convertOne(url, to: target, fontPolicy: fontPolicy)
    }

    /// Backward-compatible entry points used by the older action handlers.
    public static func convertToPDF(_ urls: [URL]) throws -> [URL] { try convert(urls, to: .pdf) }
    public static func convertToTXT(_ urls: [URL]) throws -> [URL] { try convert(urls, to: .txt) }

    // MARK: - Routing

    private static func convertOne(_ url: URL, to target: FileFormat, fontPolicy: FontConversionPolicy) throws -> URL {
        // Plain-text sources have no rich layout.
        if BuiltInTextPDF.isPlainText(url) {
            if target == .pdf { return try BuiltInTextPDF.convert(url) }
            if target == .txt {
                let destination = uniqueOutputURL(for: url, ext: "txt")
                try BuiltInTextPDF.plainText(url).write(to: destination, atomically: true, encoding: .utf8)
                return destination
            }
            return try convertViaTextutil(url, to: target)
        }

        // TXT is text-only by definition: textutil can extract it without LibreOffice.
        if target == .txt {
            return try convertViaTextutil(url, to: .txt)
        }

        // Everything else must preserve layout: use LibreOffice.
        return try convertViaLibreOffice(url, to: target, fontPolicy: fontPolicy)
    }

    // MARK: - Helpers

    public static func locateLibreOffice() -> URL? {
        let candidates = [
            "/Applications/LibreOffice.app/Contents/MacOS/soffice",
            "/opt/homebrew/bin/soffice",
            "/usr/local/bin/soffice",
        ]
        for path in candidates where FileManager.default.isExecutableFile(atPath: path) {
            return URL(fileURLWithPath: path)
        }
        // Fall back to a PATH lookup.
        let pathDirectories = (ProcessInfo.processInfo.environment["PATH"] ?? "").split(separator: ":")
        for directory in pathDirectories {
            let candidate = URL(fileURLWithPath: String(directory)).appendingPathComponent("soffice")
            if FileManager.default.isExecutableFile(atPath: candidate.path) { return candidate }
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

    private static func convertViaTextutil(_ url: URL, to target: FileFormat) throws -> URL {
        let destination = uniqueOutputURL(for: url, ext: outputExtension(for: target))

        // Markdown is plain text: textutil cannot read it, so handle md→txt directly.
        if ["md", "markdown"].contains(url.pathExtension.lowercased()), target == .txt {
            try BuiltInTextPDF.plainText(url).write(to: destination, atomically: true, encoding: .utf8)
            return destination
        }

        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/textutil")
        process.arguments = ["-convert", textutilFilter(for: target), "-output", destination.path, url.path]
        try process.run()
        process.waitUntilExit()
        guard process.terminationStatus == 0 else {
            throw ProcessingError.failed("Could not convert \(url.lastPathComponent) to \(target.displayName) — the format may be unsupported.")
        }
        return destination
    }

    /// Layout-preserving conversion through LibreOffice headless.
    private static func convertViaLibreOffice(_ url: URL, to target: FileFormat, fontPolicy: FontConversionPolicy) throws -> URL {
        guard let soffice = locateLibreOffice() else {
            throw ProcessingError.unsupported(
                "Layout-preserving conversion of \(url.lastPathComponent) requires LibreOffice. Install it with: brew install --cask libreoffice"
            )
        }

        let extension_ = outputExtension(for: target)
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("QuickCastDoc-\(UUID().uuidString)", isDirectory: true)
        let profileDir = tempDir.appendingPathComponent("profile", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let process = Process()
        process.executableURL = soffice
        process.arguments = [
            "-env:UserInstallation=file://\(profileDir.path)",
            "--headless", "--norestore", "--nolockcheck", "--nologo",
            "--convert-to", libreOfficeFilter(for: target),
            "--outdir", tempDir.path,
            url.path,
        ]
        // Use system/local/application fonts plus the same per-font aliases accepted in
        // the preflight dialog (and embedded document fonts) for LibreOffice.
        let applyAlternatives = fontPolicy == .applyAlternatives
        let aliases = FontManager.conversionAliases(for: url, applyAlternatives: applyAlternatives)
        let embeddedDirectories = FontManager.embeddedFontDirectories(for: url)
        if let fontConfig = try? FontConfigBuilder.writeConfig(extraAliases: aliases,
                                                               extraFontDirectories: embeddedDirectories,
                                                               includeBuiltInAliases: applyAlternatives,
                                                               includeGenericFallback: applyAlternatives) {
            var environment = ProcessInfo.processInfo.environment
            environment["FONTCONFIG_FILE"] = fontConfig.path
            process.environment = environment
        }
        try process.run()
        process.waitUntilExit()
        guard process.terminationStatus == 0 else {
            throw ProcessingError.failed("LibreOffice could not convert \(url.lastPathComponent) to \(target.displayName).")
        }

        let base = url.deletingPathExtension().lastPathComponent
        let expected = tempDir.appendingPathComponent("\(base).\(extension_)")
        guard FileManager.default.fileExists(atPath: expected.path) else {
            throw ProcessingError.failed("LibreOffice produced no \(target.displayName) output for \(url.lastPathComponent).")
        }

        let destination = uniqueOutputURL(for: url, ext: extension_)
        try FileManager.default.copyItem(at: expected, to: destination)
        return destination
    }
}
