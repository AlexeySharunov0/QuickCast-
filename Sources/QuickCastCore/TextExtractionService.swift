import Foundation
import PDFKit
import AppKit
import AVFoundation

/// Result of extracting text from one file.
public struct TextExtractionResult: Sendable {
    public let text: String
    public let engine: String
    public let warnings: [String]

    public init(text: String, engine: String, warnings: [String] = []) {
        self.text = text
        self.engine = engine
        self.warnings = warnings
    }
}

public struct TextExtractionBatchResult: Sendable {
    public let outputs: [URL]
    public let failures: [String]
}

/// Universal local text extraction. Every supported category uses a real engine:
/// Office documents are parsed from their XML (tables, shapes, notes, headers/footers),
/// PDFs use PDFKit with a Vision OCR fallback, images use Vision OCR, audio/video use
/// whisper.cpp (+ OCR of video frames), archives are unpacked and their supported files
/// are extracted recursively, and ebooks are parsed (EPUB/MOBI).
public enum TextExtractionService {

    /// Test hook: when false, modern iWork files report the Automation limitation
    /// instead of launching Pages/Numbers/Keynote during automated tests.
    static var iWorkAutomationEnabled = true

    // MARK: - Availability

    public static func supports(_ format: FileFormat) -> Bool {
        switch format {
        case .txt, .md, .html, .xml, .csv, .json, .yaml, .toml, .sql, .log, .ini, .source, .shell:
            return true
        case .doc, .docx, .docm, .rtf, .odt:
            return true
        case .pages, .numbers, .keynote:
            return iWorkSpec(for: format) != nil && iWorkAppInstalled(format)
        case .xls, .xlsx, .xlsm, .ods:
            return true
        case .ppt, .pptx, .pptm, .odp:
            return true
        case .pdf:
            return true
        case .jpeg, .png, .heic, .heif, .webp, .gif, .tiff, .bmp, .ico, .icns, .svg, .avif:
            return true
        case .epub, .mobi, .azw3:
            return true
        case .mp3, .wav, .m4a, .aac, .flac, .aiff, .ogg, .opus, .wma, .caf,
             .mp4, .mov, .mkv, .avi, .webm, .wmv, .m4v, .mpeg, .mpg, .threegp, .ts, .flv:
            return SpeechTranscriptionService.isAvailable
        case .zip, .tar, .gz, .bz2, .xz, .zst:
            return true
        case .rar, .sevenZip:
            return archiveToolfor(format) != nil
        default:
            return false
        }
    }

    /// Whether a ring action "Extract Text" can work for this format right now.
    public static func isAvailable(for format: FileFormat) -> Bool {
        supports(format)
    }

    // MARK: - Public API

    public static func extract(from url: URL, format: FileFormat? = nil) throws -> TextExtractionResult {
        let format = format ?? FileTypeDetector.specificFormat(of: url)
        let result: TextExtractionResult
        switch format {
        case .txt, .md, .csv, .json, .yaml, .toml, .sql, .log, .ini, .source, .shell:
            result = TextExtractionResult(text: try readText(url), engine: "Plain text")
        case .html:
            result = TextExtractionResult(text: stripMarkup(try readText(url)), engine: "HTML")
        case .xml:
            result = TextExtractionResult(text: stripMarkup(try readText(url)), engine: "XML")
        case .doc, .docx, .docm, .rtf, .odt:
            result = try extractWord(url: url, format: format)
        case .pages, .numbers, .keynote:
            result = try extractIWork(url: url, format: format)
        case .xls, .xlsx, .xlsm, .ods:
            result = try extractSpreadsheet(url: url, format: format)
        case .ppt, .pptx, .pptm, .odp:
            result = try extractPresentation(url: url, format: format)
        case .pdf:
            result = try extractPDF(url)
        case .jpeg, .png, .heic, .heif, .webp, .gif, .tiff, .bmp, .ico, .icns, .svg, .avif:
            result = try extractImage(url)
        case .epub:
            result = try extractEPUB(url)
        case .mobi, .azw3:
            result = try extractMOBI(url)
        case .mp3, .wav, .m4a, .aac, .flac, .aiff, .ogg, .opus, .wma, .caf:
            let text = try SpeechTranscriptionService.transcribe(url, language: SettingsStore.shared.transcriptionLanguage)
            result = TextExtractionResult(text: text, engine: "Whisper (whisper.cpp)")
        case .mp4, .mov, .mkv, .avi, .webm, .wmv, .m4v, .mpeg, .mpg, .threegp, .ts, .flv:
            result = try extractVideo(url)
        case .zip, .rar, .sevenZip, .tar, .gz, .bz2, .xz, .zst:
            result = try extractArchive(url, format: format)
        case .unknown:
            guard let bytes = FileFormatRegistry.readBytes(url), FileFormatRegistry.looksLikeText(bytes) else {
                throw ProcessingError.unsupported("Text extraction is not supported for this file.")
            }
            result = TextExtractionResult(text: try readText(url), engine: "Plain text")
        default:
            throw ProcessingError.unsupported("Text extraction is not supported for \(format.displayName) files.")
        }
        guard !result.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw ProcessingError.failed("No text could be extracted from \(url.lastPathComponent).")
        }
        return result
    }

    /// Writes extracted text to a new `.txt` file next to the source.
    public static func saveExtractedText(_ text: String, for source: URL) throws -> URL {
        let output = DocumentConversionService.uniqueOutputURL(for: source, ext: "txt")
        try text.write(to: output, atomically: true, encoding: .utf8)
        return output
    }

    public static func extractToFile(_ url: URL) throws -> URL {
        let result = try extract(from: url)
        return try saveExtractedText(result.text, for: url)
    }

    /// Extracts text from many files independently; reports per-file failures.
    public static func extractBatch(_ urls: [URL]) -> TextExtractionBatchResult {
        var outputs: [URL] = []
        var failures: [String] = []
        for url in urls {
            do {
                outputs.append(try extractToFile(url))
            } catch {
                failures.append("\(url.lastPathComponent): \(error.localizedDescription)")
            }
        }
        return TextExtractionBatchResult(outputs: outputs, failures: failures)
    }

    // MARK: - Plain text / markup

    static func readText(_ url: URL) throws -> String {
        let data = try Data(contentsOf: url)
        if data.isEmpty { return "" }
        if let string = String(data: data, encoding: .utf8) { return string }
        if data.count >= 2 {
            if data[0] == 0xFF && data[1] == 0xFE, let s = String(data: data, encoding: .utf16LittleEndian) { return s }
            if data[0] == 0xFE && data[1] == 0xFF, let s = String(data: data, encoding: .utf16BigEndian) { return s }
        }
        if let string = String(data: data, encoding: .windowsCP1252) { return string }
        return String(decoding: data, as: UTF8.self)
    }

    static func stripMarkup(_ input: String) -> String {
        var text = input
        text = text.replacingOccurrences(of: "(?is)<(script|style)[^>]*>.*?</\\1>", with: " ", options: .regularExpression)
        text = text.replacingOccurrences(of: "(?s)<!--.*?-->", with: " ", options: .regularExpression)
        text = text.replacingOccurrences(of: "(?i)<br\\s*/?>", with: "\n", options: .regularExpression)
        for level in 1...6 {
            let hashes = String(repeating: "#", count: level)
            text = text.replacingOccurrences(
                of: "(?is)<h\(level)[^>]*>(.*?)</h\(level)>",
                with: "\\n\(hashes) $1\\n", options: .regularExpression
            )
        }
        text = text.replacingOccurrences(of: "(?i)<li\\b[^>]*>", with: "\\n- ", options: .regularExpression)
        text = text.replacingOccurrences(of: "(?i)</(p|div|li|tr|h[1-6]|section|article|blockquote)>", with: "\n", options: .regularExpression)
        text = text.replacingOccurrences(of: "(?i)</t[dh]>", with: "\t", options: .regularExpression)
        text = text.replacingOccurrences(of: "(?s)<[^>]+>", with: "", options: .regularExpression)
        text = decodeEntities(text)
        text = text.replacingOccurrences(of: "[\\t ]+\\n", with: "\n", options: .regularExpression)
        text = text.replacingOccurrences(of: "\\n[ \\t]+", with: "\n", options: .regularExpression)
        text = text.replacingOccurrences(of: "\\n{3,}", with: "\n\n", options: .regularExpression)
        text = text.replacingOccurrences(of: "[ \\t]{2,}", with: " ", options: .regularExpression)
        return text.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static let namedEntities: [String: String] = [
        "&nbsp;": " ", "&amp;": "&", "&lt;": "<", "&gt;": ">", "&quot;": "\"", "&apos;": "'",
        "&ndash;": "–", "&mdash;": "—", "&hellip;": "…", "&rsquo;": "’", "&lsquo;": "‘",
        "&ldquo;": "“", "&rdquo;": "”", "&copy;": "©", "&reg;": "®", "&trade;": "™",
        "&laquo;": "«", "&raquo;": "»", "&bull;": "•", "&middot;": "·",
    ]

    private static func decodeEntities(_ input: String) -> String {
        var text = input
        for (entity, replacement) in namedEntities {
            text = text.replacingOccurrences(of: entity, with: replacement)
        }
        guard let regex = try? NSRegularExpression(pattern: "&#(x?[0-9A-Fa-f]+);") else { return text }
        let ns = text as NSString
        let matches = regex.matches(in: text, range: NSRange(location: 0, length: ns.length))
        for match in matches.reversed() {
            let token = ns.substring(with: match.range(at: 1))
            let scalarValue: UInt32?
            if token.hasPrefix("x") || token.hasPrefix("X") {
                scalarValue = UInt32(token.dropFirst(), radix: 16)
            } else {
                scalarValue = UInt32(token, radix: 10)
            }
            guard let value = scalarValue, let scalar = Unicode.Scalar(value) else { continue }
            let replacement = String(Character(scalar))
            text = (text as NSString).replacingCharacters(in: match.range, with: replacement)
        }
        return text
    }

    // MARK: - PDF, images, video

    static func extractPDF(_ url: URL) throws -> TextExtractionResult {
        guard let document = PDFDocument(url: url) else {
            throw ProcessingError.failed("Could not read PDF: \(url.lastPathComponent)")
        }
        guard !document.isLocked else {
            throw ProcessingError.failed("This PDF is password-protected. Unlock it first, then extract text.")
        }
        var pageTexts: [String] = []
        var ocrPages = 0
        for index in 0..<document.pageCount {
            guard let page = document.page(at: index) else { continue }
            let embedded = page.string ?? ""
            if embedded.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                // This page is a scan or otherwise has no text layer; OCR only this page
                // so mixed digital/scanned PDFs keep their digital text and reading order.
                let ocr = try PDFProcessingService.ocrPage(page)
                ocrPages += 1
                if !ocr.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    pageTexts.append(ocr)
                }
            } else {
                pageTexts.append(embedded)
            }
        }
        let text = pageTexts.joined(separator: "\n\n")
        let engine: String
        var warnings: [String] = []
        if ocrPages == 0 {
            engine = "PDFKit"
        } else if ocrPages == document.pageCount {
            engine = "PDFKit + Vision OCR"
            warnings.append("\(ocrPages) page(s) had no embedded text layer and were OCR'd with Vision.")
        } else {
            engine = "PDFKit + Vision OCR (partial)"
            warnings.append("\(ocrPages) scanned page(s) were OCR'd with Vision; pages with a text layer were read directly.")
        }
        return TextExtractionResult(text: text, engine: engine, warnings: warnings)
    }

    static func extractImage(_ url: URL) throws -> TextExtractionResult {
        let text = try OCRService.recognize(imageAt: url)
        return TextExtractionResult(text: text, engine: "Vision OCR")
    }

    static func extractVideo(_ url: URL) throws -> TextExtractionResult {
        guard SpeechTranscriptionService.isAvailable else {
            throw ProcessingError.failed("Audio/video transcription requires whisper.cpp. Install it with: brew install whisper-cpp")
        }
        var parts: [String] = []
        var engines: [String] = []
        var warnings: [String] = []
        do {
            let speech = try SpeechTranscriptionService.transcribe(url, language: SettingsStore.shared.transcriptionLanguage)
            if !speech.isEmpty {
                parts.append(speech)
                engines.append("Whisper")
            }
        } catch {
            warnings.append("Speech transcription: \(error.localizedDescription)")
        }
        let onScreen = SpeechTranscriptionService.onScreenText(in: url)
        if !onScreen.isEmpty {
            parts.append("On-screen text:\n" + onScreen)
            engines.append("Vision OCR")
        }
        let text = parts.joined(separator: "\n\n")
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw ProcessingError.failed("No speech or on-screen text could be extracted from \(url.lastPathComponent).")
        }
        return TextExtractionResult(text: text, engine: engines.joined(separator: " + "), warnings: warnings)
    }

    // MARK: - Word processing documents

    static func extractWord(url: URL, format: FileFormat) throws -> TextExtractionResult {
        switch format {
        case .docx, .docm:
            _ = try requireZip(url)
            if let text = try? ooxmlDocumentText(url), !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                return TextExtractionResult(text: text, engine: "OOXML")
            }
            if let text = textutilText(url), !text.isEmpty {
                return TextExtractionResult(text: text, engine: "textutil")
            }
            if let text = try? libreOfficeHTMLText(url), !text.isEmpty {
                return TextExtractionResult(text: text, engine: "LibreOffice")
            }
            throw ProcessingError.failed("Could not extract text from \(url.lastPathComponent).")
        case .odt:
            _ = try requireZip(url)
            if let text = try? odfText(url), !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                return TextExtractionResult(text: text, engine: "ODF")
            }
            if let text = textutilText(url), !text.isEmpty {
                return TextExtractionResult(text: text, engine: "textutil")
            }
            throw ProcessingError.failed("Could not extract text from \(url.lastPathComponent).")
        case .doc:
            if let text = textutilText(url), !text.isEmpty {
                return TextExtractionResult(text: text, engine: "textutil")
            }
            if let text = try? libreOfficeConvertedText(url, to: "docx", extract: { try ooxmlDocumentText($0) }),
               !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                return TextExtractionResult(text: text, engine: "LibreOffice → OOXML")
            }
            if let text = try? libreOfficeHTMLText(url), !text.isEmpty {
                return TextExtractionResult(text: text, engine: "LibreOffice")
            }
            throw ProcessingError.failed("Could not extract text from \(url.lastPathComponent).")
        case .rtf:
            if let text = textutilText(url), !text.isEmpty {
                return TextExtractionResult(text: text, engine: "textutil")
            }
            if let text = try? libreOfficeHTMLText(url), !text.isEmpty {
                return TextExtractionResult(text: text, engine: "LibreOffice")
            }
            throw ProcessingError.failed("Could not extract text from \(url.lastPathComponent).")
        default:
            throw ProcessingError.unsupported("Word extraction does not support \(format.displayName).")
        }
    }

    private static func ooxmlDocumentText(_ url: URL) throws -> String {
        guard let entries = zipEntries(url) else { return "" }
        let ordered = ["word/document.xml"] + entries.filter {
            ($0.hasPrefix("word/header") || $0.hasPrefix("word/footer")) && $0.hasSuffix(".xml")
        }.sorted() + ["word/footnotes.xml", "word/endnotes.xml", "word/comments.xml"].filter { entries.contains($0) }
        var parts: [String] = []
        for entry in ordered {
            guard let data = zipData(url, entry) else { continue }
            let text = XMLTextCollector.ooxml().parse(data)
            if !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { parts.append(text) }
        }
        return parts.joined(separator: "\n\n")
    }

    private static func odfText(_ url: URL) throws -> String {
        guard let data = zipData(url, "content.xml") else { return "" }
        return XMLTextCollector.odf().parse(data)
    }

    private static func odfSpreadsheetText(_ url: URL) throws -> String {
        guard let data = zipData(url, "content.xml") else { return "" }
        return XMLTextCollector.odfSpreadsheet().parse(data)
    }

    private static func textutilText(_ url: URL) -> String? {
        guard let result = try? FFmpegSupport.run(URL(fileURLWithPath: "/usr/bin/textutil"), arguments: ["-convert", "txt", "-stdout", url.path]),
              result.status == 0 else { return nil }
        let text = result.stdoutText
        return text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : text
    }

    /// Converts a legacy format through LibreOffice into an OOXML container, then
    /// extracts text from that container (more reliable than Impress'/Calc's HTML export).
    private static func libreOfficeConvertedText(_ url: URL, to format: String, extract: (URL) throws -> String) throws -> String {
        guard let soffice = DocumentConversionService.locateLibreOffice() else {
            throw ProcessingError.failed("This format requires LibreOffice. Install it with: brew install --cask libreoffice")
        }
        let temp = FileManager.default.temporaryDirectory
            .appendingPathComponent("QuickCast-Convert-\(UUID().uuidString)", isDirectory: true)
        let outputDirectory = temp.appendingPathComponent("out", isDirectory: true)
        try FileManager.default.createDirectory(at: outputDirectory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: temp) }
        let profile = temp.appendingPathComponent("profile")
        let result = try FFmpegSupport.run(soffice, arguments: [
            "-env:UserInstallation=file://\(profile.path)",
            "--headless", "--norestore", "--nolockcheck", "--nologo",
            "--convert-to", format, "--outdir", outputDirectory.path, url.path,
        ])
        guard result.status == 0 else {
            throw ProcessingError.failed("LibreOffice could not read \(url.lastPathComponent).")
        }
        let files = (try? FileManager.default.contentsOfDirectory(at: outputDirectory, includingPropertiesForKeys: nil)) ?? []
        guard let converted = files.first(where: { $0.pathExtension.lowercased() == format.lowercased() }) else {
            throw ProcessingError.failed("LibreOffice produced no \(format.uppercased()) for \(url.lastPathComponent).")
        }
        return try extract(converted)
    }

    /// Fallback for legacy binary Office formats: LibreOffice exports HTML, which we strip.
    static func libreOfficeHTMLText(_ url: URL) throws -> String {
        guard let soffice = DocumentConversionService.locateLibreOffice() else {
            throw ProcessingError.failed("This format requires LibreOffice. Install it with: brew install --cask libreoffice")
        }
        let temp = FileManager.default.temporaryDirectory
            .appendingPathComponent("QuickCast-Text-\(UUID().uuidString)", isDirectory: true)
        let outputDirectory = temp.appendingPathComponent("out", isDirectory: true)
        try FileManager.default.createDirectory(at: outputDirectory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: temp) }
        let profile = temp.appendingPathComponent("profile")
        let result = try FFmpegSupport.run(soffice, arguments: [
            "-env:UserInstallation=file://\(profile.path)",
            "--headless", "--norestore", "--nolockcheck", "--nologo",
            "--convert-to", "html", "--outdir", outputDirectory.path, url.path,
        ])
        guard result.status == 0 else {
            throw ProcessingError.failed("LibreOffice could not extract text from \(url.lastPathComponent).")
        }
        let files = (try? FileManager.default.contentsOfDirectory(at: outputDirectory, includingPropertiesForKeys: nil)) ?? []
        guard let html = files.first(where: { $0.pathExtension.lowercased() == "html" }) else {
            throw ProcessingError.failed("LibreOffice produced no text for \(url.lastPathComponent).")
        }
        let data = try Data(contentsOf: html)
        let content = String(data: data, encoding: .utf8) ?? String(decoding: data, as: UTF8.self)
        return stripMarkup(content)
    }

    // MARK: - Spreadsheets

    static func extractSpreadsheet(url: URL, format: FileFormat) throws -> TextExtractionResult {
        switch format {
        case .xlsx, .xlsm:
            _ = try requireZip(url)
            if let text = try? xlsxText(url), !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                return TextExtractionResult(text: text, engine: "OOXML")
            }
            if let text = try? libreOfficeHTMLText(url), !text.isEmpty {
                return TextExtractionResult(text: text, engine: "LibreOffice")
            }
            throw ProcessingError.failed("Could not extract text from \(url.lastPathComponent).")
        case .ods:
            _ = try requireZip(url)
            if let text = try? odfSpreadsheetText(url), !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                return TextExtractionResult(text: text, engine: "ODF")
            }
            throw ProcessingError.failed("Could not extract text from \(url.lastPathComponent).")
        case .xls:
            if let text = try? libreOfficeConvertedText(url, to: "xlsx", extract: { try xlsxText($0) }),
               !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                return TextExtractionResult(text: text, engine: "LibreOffice → OOXML")
            }
            if let text = try? libreOfficeHTMLText(url), !text.isEmpty {
                return TextExtractionResult(text: text, engine: "LibreOffice")
            }
            throw ProcessingError.failed("Extracting text from legacy XLS requires LibreOffice. Install it with: brew install --cask libreoffice")
        default:
            throw ProcessingError.unsupported("Spreadsheet extraction does not support \(format.displayName).")
        }
    }

    private static func xlsxText(_ url: URL) throws -> String {
        guard let entries = zipEntries(url) else { return "" }
        var shared: [String] = []
        if let data = zipData(url, "xl/sharedStrings.xml") {
            shared = SharedStringsParser().parse(data)
        }
        let sheetNames = workbookSheetNames(url)
        let sheets = entries.filter { $0.hasPrefix("xl/worksheets/sheet") && $0.hasSuffix(".xml") }
            .sorted { naturalOrder($0, $1) }
        var sections: [String] = []
        for (index, entry) in sheets.enumerated() {
            guard let data = zipData(url, entry) else { continue }
            let text = XLSXSheetParser(sharedStrings: shared).parse(data)
            if text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { continue }
            let name = index < sheetNames.count ? sheetNames[index] : "Sheet \(index + 1)"
            sections.append("Sheet: \(name)\n\(text)")
        }
        return sections.joined(separator: "\n\n")
    }

    private static func workbookSheetNames(_ url: URL) -> [String] {
        guard let data = zipData(url, "xl/workbook.xml"), let xml = String(data: data, encoding: .utf8) else { return [] }
        guard let regex = try? NSRegularExpression(pattern: "<sheet\\b[^>]*\\bname=\"([^\"]+)\"") else { return [] }
        let ns = xml as NSString
        return regex.matches(in: xml, range: NSRange(location: 0, length: ns.length)).map { ns.substring(with: $0.range(at: 1)) }
    }

    // MARK: - Presentations

    static func extractPresentation(url: URL, format: FileFormat) throws -> TextExtractionResult {
        switch format {
        case .pptx, .pptm:
            _ = try requireZip(url)
            if let text = try? pptxText(url), !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                return TextExtractionResult(text: text, engine: "OOXML")
            }
            if let text = try? libreOfficeHTMLText(url), !text.isEmpty {
                return TextExtractionResult(text: text, engine: "LibreOffice")
            }
            throw ProcessingError.failed("Could not extract text from \(url.lastPathComponent).")
        case .odp:
            _ = try requireZip(url)
            if let text = try? odfText(url), !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                return TextExtractionResult(text: text, engine: "ODF")
            }
            throw ProcessingError.failed("Could not extract text from \(url.lastPathComponent).")
        case .ppt:
            if let text = try? libreOfficeConvertedText(url, to: "pptx", extract: { try pptxText($0) }),
               !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                return TextExtractionResult(text: text, engine: "LibreOffice → OOXML")
            }
            if let text = try? libreOfficeHTMLText(url), !text.isEmpty {
                return TextExtractionResult(text: text, engine: "LibreOffice")
            }
            throw ProcessingError.failed("Extracting text from legacy PPT requires LibreOffice. Install it with: brew install --cask libreoffice")
        default:
            throw ProcessingError.unsupported("Presentation extraction does not support \(format.displayName).")
        }
    }

    private static func pptxText(_ url: URL) throws -> String {
        guard let entries = zipEntries(url) else { return "" }
        let slides = entries.filter { $0.hasPrefix("ppt/slides/slide") && $0.hasSuffix(".xml") }
            .sorted { naturalOrder($0, $1) }
        let notes = entries.filter { $0.hasPrefix("ppt/notesSlides/notesSlide") && $0.hasSuffix(".xml") }
            .sorted { naturalOrder($0, $1) }
        var sections: [String] = []
        for (index, entry) in slides.enumerated() {
            guard let data = zipData(url, entry) else { continue }
            var text = XMLTextCollector.ooxml().parse(data)
            if index < notes.count, let notesData = zipData(url, notes[index]) {
                let noteText = XMLTextCollector.ooxml().parse(notesData)
                if !noteText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    text += "\nNotes: \(noteText)"
                }
            }
            if !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                sections.append("Slide \(index + 1)\n\(text)")
            }
        }
        return sections.joined(separator: "\n\n")
    }

    // MARK: - Apple iWork (Pages, Numbers, Keynote)

    private struct IWorkSpec {
        let appName: String
        let exportFormat: String
        let outputExtension: String
    }

    private static func iWorkSpec(for format: FileFormat) -> IWorkSpec? {
        switch format {
        case .pages: return IWorkSpec(appName: "Pages", exportFormat: "Microsoft Word", outputExtension: "docx")
        case .numbers: return IWorkSpec(appName: "Numbers", exportFormat: "Microsoft Excel", outputExtension: "xlsx")
        case .keynote: return IWorkSpec(appName: "Keynote", exportFormat: "Microsoft PowerPoint", outputExtension: "pptx")
        default: return nil
        }
    }

    private static func iWorkAppInstalled(_ format: FileFormat) -> Bool {
        guard let spec = iWorkSpec(for: format) else { return false }
        return FileManager.default.fileExists(atPath: "/Applications/\(spec.appName).app")
    }

    static func extractIWork(url: URL, format: FileFormat) throws -> TextExtractionResult {
        // Legacy XML-based iWork packages (no .iwa streams) can be read directly without
        // launching any application.
        if let entries = zipEntries(url) {
            let hasIWA = entries.contains { $0.lowercased().hasSuffix(".iwa") }
            if !hasIWA {
                var parts: [String] = []
                for entry in entries where ["xml", "apxl"].contains((entry as NSString).pathExtension.lowercased()) {
                    let lower = entry.lowercased()
                    if lower.contains("metadata") || lower.contains("preview") || lower.contains("thumbnail") { continue }
                    guard let data = zipData(url, entry) else { continue }
                    let raw = String(data: data, encoding: .utf8) ?? String(decoding: data, as: UTF8.self)
                    let text = stripMarkup(raw)
                    if !text.isEmpty { parts.append(text) }
                }
                let combined = parts.joined(separator: "\n\n")
                if !combined.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    return TextExtractionResult(text: combined, engine: "iWork XML")
                }
            }
        }

        guard let spec = iWorkSpec(for: format) else {
            throw ProcessingError.unsupported("Unsupported iWork format.")
        }
        guard iWorkAppInstalled(format) else {
            throw ProcessingError.failed("\(spec.appName) is required to extract text from modern \(format.displayName) files. Install \(spec.appName) and try again.")
        }
        guard iWorkAutomationEnabled else {
            throw ProcessingError.failed("Extracting text from \(format.displayName) requires the \(spec.appName) app and Automation permission (System Settings → Privacy & Security → Automation).")
        }

        let temp = FileManager.default.temporaryDirectory
            .appendingPathComponent("QuickCast-iWork-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: temp, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: temp) }
        // Open a private copy so the user's original document (and any already-open
        // document) is never closed, exported over, or modified.
        let copy = temp.appendingPathComponent("input.\(url.pathExtension.lowercased())")
        try FileManager.default.copyItem(at: url, to: copy)
        let output = temp.appendingPathComponent("output.\(spec.outputExtension)")

        let script = """
        on run argv
            set inPath to item 1 of argv
            set outPath to item 2 of argv
            tell application "\(spec.appName)"
                set theDoc to open POSIX file inPath
                try
                    export theDoc to POSIX file outPath as \(spec.exportFormat)
                on error errMsg number errNum
                    close theDoc saving no
                    error errMsg number errNum
                end try
                close theDoc saving no
            end tell
        end run
        """
        let result = runWithTimeout(URL(fileURLWithPath: "/usr/bin/osascript"), arguments: ["-e", script, copy.path, output.path], timeout: 90)
        guard result.status == 0 else {
            let stderr = String(data: result.stderr, encoding: .utf8) ?? ""
            let stdout = String(data: result.stdout, encoding: .utf8) ?? ""
            let message = (stderr + "\n" + stdout).trimmingCharacters(in: .whitespacesAndNewlines)
            if message.contains("-1743") || message.localizedCaseInsensitiveContains("not authorized")
                || message.localizedCaseInsensitiveContains("not allowed to send apple events")
                || message.localizedCaseInsensitiveContains("automation") {
                throw ProcessingError.failed("\(spec.appName) export needs permission. Allow QuickCast to control \(spec.appName) in System Settings → Privacy & Security → Automation, then try Extract Text again.")
            }
            throw ProcessingError.failed("\(spec.appName) could not export \(url.lastPathComponent): \(message.isEmpty ? "unknown export error" : message)")
        }
        guard FileManager.default.fileExists(atPath: output.path) else {
            throw ProcessingError.failed("\(spec.appName) produced no export for \(url.lastPathComponent).")
        }
        let extracted: TextExtractionResult
        switch format {
        case .pages:
            extracted = try extractWord(url: output, format: .docx)
        case .numbers:
            extracted = try extractSpreadsheet(url: output, format: .xlsx)
        case .keynote:
            extracted = try extractPresentation(url: output, format: .pptx)
        default:
            throw ProcessingError.unsupported("Unsupported iWork format.")
        }
        return TextExtractionResult(text: extracted.text, engine: "\(spec.appName) → OOXML", warnings: extracted.warnings)
    }

    private struct ProcessResult {
        let status: Int32
        let stdout: Data
        let stderr: Data
    }

    private static func runWithTimeout(_ executable: URL, arguments: [String], timeout: TimeInterval) -> ProcessResult {
        let process = Process()
        process.executableURL = executable
        process.arguments = arguments
        let outPipe = Pipe()
        let errPipe = Pipe()
        process.standardOutput = outPipe
        process.standardError = errPipe
        do {
            try process.run()
        } catch {
            return ProcessResult(status: -1, stdout: Data(error.localizedDescription.utf8), stderr: Data())
        }
        let deadline = Date().addingTimeInterval(timeout)
        while process.isRunning && Date() < deadline {
            Thread.sleep(forTimeInterval: 0.1)
        }
        var timedOut = false
        if process.isRunning {
            timedOut = true
            process.terminate()
            process.waitUntilExit()
        }
        let stdout = outPipe.fileHandleForReading.readDataToEndOfFile()
        let stderr = errPipe.fileHandleForReading.readDataToEndOfFile()
        if timedOut {
            var message = stderr
            message.append(Data("\nTimed out waiting for the iWork export.".utf8))
            return ProcessResult(status: -2, stdout: stdout, stderr: message)
        }
        return ProcessResult(status: process.terminationStatus, stdout: stdout, stderr: stderr)
    }

    // MARK: - Ebooks

    static func extractEPUB(_ url: URL) throws -> TextExtractionResult {
        guard let entries = zipEntries(url) else {
            throw ProcessingError.failed("Could not read EPUB: \(url.lastPathComponent)")
        }
        var ordered: [String] = []
        if let container = zipData(url, "META-INF/container.xml"),
           let opfPath = firstMatch(#"full-path="([^"]+)""#, in: String(decoding: container, as: UTF8.self)),
           let opfData = zipData(url, opfPath) {
            ordered = epubSpineEntries(opf: String(decoding: opfData, as: UTF8.self), opfPath: opfPath)
        }
        if ordered.isEmpty {
            ordered = entries.filter {
                let ext = ($0 as NSString).pathExtension.lowercased()
                return ["xhtml", "html", "htm"].contains(ext) && !$0.hasPrefix("META-INF/")
            }.sorted()
        }
        var parts: [String] = []
        for entry in ordered {
            guard let data = zipData(url, entry) else { continue }
            let content = String(data: data, encoding: .utf8) ?? String(decoding: data, as: UTF8.self)
            let text = stripMarkup(content)
            if !text.isEmpty { parts.append(text) }
        }
        let text = parts.joined(separator: "\n\n")
        guard !text.isEmpty else { throw ProcessingError.failed("No text found in EPUB \(url.lastPathComponent).") }
        return TextExtractionResult(text: text, engine: "EPUB")
    }

    private static func epubSpineEntries(opf: String, opfPath: String) -> [String] {
        var manifest: [String: String] = [:]
        guard let itemRegex = try? NSRegularExpression(pattern: "<item\\b[^>]*>") else { return [] }
        let ns = opf as NSString
        for match in itemRegex.matches(in: opf, range: NSRange(location: 0, length: ns.length)) {
            let tag = ns.substring(with: match.range)
            guard let id = firstMatch(#"id="([^"]+)""#, in: tag), let href = firstMatch(#"href="([^"]+)""#, in: tag) else { continue }
            manifest[id] = href
        }
        guard let refRegex = try? NSRegularExpression(pattern: "<itemref\\b[^>]*>") else { return [] }
        let directory = (opfPath as NSString).deletingLastPathComponent
        var ordered: [String] = []
        for match in refRegex.matches(in: opf, range: NSRange(location: 0, length: ns.length)) {
            let tag = ns.substring(with: match.range)
            guard let idref = firstMatch(#"idref="([^"]+)""#, in: tag), let href = manifest[idref] else { continue }
            ordered.append(normalizeZipPath(directory + "/" + href))
        }
        return ordered
    }

    static func extractMOBI(_ url: URL) throws -> TextExtractionResult {
        let data = try Data(contentsOf: url)
        guard data.count > 86 else { throw ProcessingError.failed("Invalid MOBI file: \(url.lastPathComponent)") }
        let recordCount = Int(readBE16(data, 76))
        guard recordCount > 0, data.count >= 78 + recordCount * 8 else {
            throw ProcessingError.failed("Invalid MOBI record table: \(url.lastPathComponent)")
        }
        let offsets: [Int] = (0..<recordCount).map { Int(readBE32(data, 78 + $0 * 8)) }
        guard offsets[0] < data.count else { throw ProcessingError.failed("Invalid MOBI file: \(url.lastPathComponent)") }
        let record0End = recordCount > 1 ? min(offsets[1], data.count) : data.count
        guard record0End - offsets[0] >= 16 else { throw ProcessingError.failed("Invalid MOBI header") }
        let record0 = data.subdata(in: offsets[0]..<record0End)
        let compression = Int(readBE16(record0, 0))
        let textLength = Int(readBE32(record0, 4))
        let textRecords = Int(readBE16(record0, 8))
        guard compression == 1 || compression == 2 else {
            throw ProcessingError.unsupported("MOBI compression type \(compression) is not supported (HUFF/CDIC). Convert the book to EPUB first.")
        }
        var encoding: String.Encoding = .windowsCP1252
        if record0.count > 20, String(data: record0.subdata(in: 16..<20), encoding: .ascii) == "MOBI" {
            let value = readBE32(record0, 16 + 12)
            if value == 65001 { encoding = .utf8 }
        }
        var raw = Data()
        for index in 1...max(1, textRecords) {
            guard index < offsets.count else { break }
            let start = offsets[index]
            let end = index + 1 < offsets.count ? min(offsets[index + 1], data.count) : data.count
            guard start < end else { continue }
            let record = data.subdata(in: start..<end)
            raw.append(compression == 2 ? palmdocDecompress(record) : record)
        }
        if textLength > 0, raw.count > textLength { raw = raw.prefix(textLength) }
        let decoded = String(data: raw, encoding: encoding) ?? String(decoding: raw, as: UTF8.self)
        let text = stripMarkup(decoded)
        guard !text.isEmpty else { throw ProcessingError.failed("No text found in MOBI \(url.lastPathComponent).") }
        return TextExtractionResult(text: text, engine: "MOBI")
    }

    private static func palmdocDecompress(_ record: Data) -> Data {
        let bytes = [UInt8](record)
        var output = [UInt8]()
        output.reserveCapacity(bytes.count * 2)
        var index = 0
        while index < bytes.count {
            let byte = bytes[index]
            index += 1
            if byte == 0 || (byte >= 0x09 && byte <= 0x7F) {
                output.append(byte)
            } else if byte <= 0x08 {
                let length = Int(byte)
                if index + length <= bytes.count {
                    output.append(contentsOf: bytes[index..<(index + length)])
                    index += length
                }
            } else if byte <= 0xBF {
                guard index < bytes.count else { break }
                let next = bytes[index]
                index += 1
                let pair = (Int(byte) << 8) | Int(next)
                let distance = (pair >> 3) & 0x7FF
                let length = (pair & 0x7) + 3
                if distance > 0 && distance <= output.count {
                    for _ in 0..<length { output.append(output[output.count - distance]) }
                }
            } else {
                output.append(0x20)
                output.append(byte ^ 0x80)
            }
        }
        return Data(output)
    }

    // MARK: - Archives

    private static func archiveToolfor(_ format: FileFormat) -> URL? {
        archiveTools(for: format).first
    }

    private static func archiveTools(for format: FileFormat) -> [URL] {
        switch format {
        case .rar:
            return [
                FFmpegSupport.locate("unrar", extra: ["/opt/homebrew/bin/unrar", "/usr/local/bin/unrar"]),
                FFmpegSupport.locate("unar", extra: ["/opt/homebrew/bin/unar", "/usr/local/bin/unar"]),
                FFmpegSupport.locate("7zz", extra: ["/opt/homebrew/bin/7zz", "/opt/homebrew/bin/7z", "/usr/local/bin/7zz"]),
            ].compactMap { $0 }
        case .sevenZip:
            return [
                FFmpegSupport.locate("7zz", extra: ["/opt/homebrew/bin/7zz", "/opt/homebrew/bin/7z", "/usr/local/bin/7zz"]),
                FFmpegSupport.locate("unar", extra: ["/opt/homebrew/bin/unar", "/usr/local/bin/unar"]),
            ].compactMap { $0 }
        default:
            return []
        }
    }

    static func extractArchive(_ url: URL, format: FileFormat) throws -> TextExtractionResult {
        let fileManager = FileManager.default
        let temp = fileManager.temporaryDirectory.appendingPathComponent("QuickCast-Extract-\(UUID().uuidString)", isDirectory: true)
        try fileManager.createDirectory(at: temp, withIntermediateDirectories: true)
        defer { try? fileManager.removeItem(at: temp) }
        try extractArchiveContents(url, format: format, to: temp)

        var sections: [String] = []
        var warnings: [String] = []
        try collectArchiveText(directory: temp, depth: 0, sections: &sections, warnings: &warnings)
        let text = sections.joined(separator: "\n\n")
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw ProcessingError.failed("No extractable text was found inside \(url.lastPathComponent).")
        }
        return TextExtractionResult(text: text, engine: "Archive", warnings: warnings)
    }

    private static func extractArchiveContents(_ url: URL, format: FileFormat, to destination: URL) throws {
        let fm = FileManager.default
        func run(_ executable: String, _ arguments: [String]) -> Int32 {
            guard let result = try? FFmpegSupport.run(URL(fileURLWithPath: executable), arguments: arguments) else { return -1 }
            return result.status
        }
        switch format {
        case .zip:
            var status = run("/usr/bin/unzip", ["-q", "-o", url.path, "-d", destination.path])
            if status != 0 {
                status = run("/usr/bin/ditto", ["-x", "-k", url.path, destination.path])
            }
            guard status == 0 else { throw ProcessingError.failed("Could not extract ZIP \(url.lastPathComponent).") }
        case .tar, .gz, .bz2, .xz, .zst:
            let status = run("/usr/bin/tar", ["-xf", url.path, "-C", destination.path])
            if status != 0, format == .gz || format == .bz2 {
                let tool = format == .gz ? "/usr/bin/gzip" : "/usr/bin/bzip2"
                var name = url.deletingPathExtension().lastPathComponent
                let result = try? FFmpegSupport.run(URL(fileURLWithPath: tool), arguments: ["-dc", url.path])
                if let result, result.status == 0 {
                    if (name as NSString).pathExtension.isEmpty,
                       FileFormatRegistry.looksLikeText([UInt8](result.stdout.prefix(256))) {
                        name += ".txt"
                    }
                    let output = destination.appendingPathComponent(name)
                    try result.stdout.write(to: output)
                } else {
                    throw ProcessingError.failed("Could not extract \(url.lastPathComponent).")
                }
            } else if status != 0 {
                throw ProcessingError.failed("Could not extract \(url.lastPathComponent).")
            }
            try fm.createDirectory(at: destination, withIntermediateDirectories: true)
        case .rar:
            let tools = archiveTools(for: .rar)
            guard !tools.isEmpty else {
                throw ProcessingError.failed("Extracting RAR requires unrar, 7-Zip or unar. Install it with: brew install sevenzip unar")
            }
            var extracted = false
            for tool in tools {
                let name = tool.lastPathComponent
                let status: Int32
                if name.contains("unar") {
                    status = run(tool.path, ["-q", "-f", "-o", destination.path, url.path])
                } else if name.contains("7") {
                    status = run(tool.path, ["x", "-y", "-o\(destination.path)", url.path])
                } else {
                    status = run(tool.path, ["x", "-o+", url.path, destination.path + "/"])
                }
                if status == 0 { extracted = true; break }
            }
            guard extracted else { throw ProcessingError.failed("Could not extract RAR \(url.lastPathComponent).") }
        case .sevenZip:
            let tools = archiveTools(for: .sevenZip)
            guard !tools.isEmpty else {
                throw ProcessingError.failed("Extracting 7Z requires 7-Zip or unar. Install it with: brew install sevenzip unar")
            }
            var extracted = false
            for tool in tools {
                let name = tool.lastPathComponent
                let status: Int32
                if name.contains("unar") {
                    status = run(tool.path, ["-q", "-f", "-o", destination.path, url.path])
                } else {
                    status = run(tool.path, ["x", "-y", "-o\(destination.path)", url.path])
                }
                if status == 0 { extracted = true; break }
            }
            guard extracted else { throw ProcessingError.failed("Could not extract 7Z \(url.lastPathComponent).") }
        default:
            throw ProcessingError.unsupported("Extraction is not supported for \(format.displayName).")
        }
    }

    private static func collectArchiveText(directory: URL, depth: Int, sections: inout [String], warnings: inout [String]) throws {
        let fm = FileManager.default
        let enumerator = fm.enumerator(at: directory, includingPropertiesForKeys: [.isRegularFileKey, .fileSizeKey], options: [.skipsHiddenFiles])
        var files: [URL] = []
        while let item = enumerator?.nextObject() as? URL {
            let values = try? item.resourceValues(forKeys: [.isRegularFileKey])
            if values?.isRegularFile == true { files.append(item) }
        }
        for file in files.sorted(by: { $0.path < $1.path }) {
            let relative = file.path.replacingOccurrences(of: directory.path + "/", with: "")
            let size = (try? file.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
            if size > 250 * 1024 * 1024 {
                warnings.append("\(relative): skipped (larger than 250 MB)")
                continue
            }
            let format = FileTypeDetector.specificFormat(of: file)
            let category = FileFormatRegistry.category(format)
            if category == .archive {
                if depth >= 2 {
                    warnings.append("\(relative): nested archive skipped (depth limit)")
                    continue
                }
                let nested = fm.temporaryDirectory.appendingPathComponent("QuickCast-Nested-\(UUID().uuidString)", isDirectory: true)
                try? fm.createDirectory(at: nested, withIntermediateDirectories: true)
                defer { try? fm.removeItem(at: nested) }
                do {
                    try extractArchiveContents(file, format: format, to: nested)
                    var nestedSections: [String] = []
                    try collectArchiveText(directory: nested, depth: depth + 1, sections: &nestedSections, warnings: &warnings)
                    if !nestedSections.isEmpty {
                        sections.append("=== \(relative) ===\n" + nestedSections.joined(separator: "\n\n"))
                    }
                } catch {
                    warnings.append("\(relative): \(error.localizedDescription)")
                }
                continue
            }
            guard supports(format) else {
                warnings.append("\(relative): unsupported type — skipped")
                continue
            }
            do {
                let result = try extract(from: file, format: format)
                sections.append("=== \(relative) ===\n\(result.text)")
            } catch {
                warnings.append("\(relative): \(error.localizedDescription)")
            }
        }
    }

    // MARK: - ZIP helpers

    private static func requireZip(_ url: URL) throws -> [String] {
        guard let entries = zipEntries(url) else {
            throw ProcessingError.failed("Not a valid Office document: \(url.lastPathComponent) is not a readable ZIP package.")
        }
        return entries
    }

    static func zipEntries(_ url: URL) -> [String]? {
        guard let result = try? FFmpegSupport.run(URL(fileURLWithPath: "/usr/bin/unzip"), arguments: ["-Z1", url.path]),
              result.status == 0 else { return nil }
        return result.stdoutText.split(whereSeparator: \.isNewline).map(String.init).filter { !$0.isEmpty }
    }

    static func zipData(_ url: URL, _ entry: String) -> Data? {
        guard let result = try? FFmpegSupport.run(URL(fileURLWithPath: "/usr/bin/unzip"), arguments: ["-p", url.path, entry]),
              result.status == 0 else { return nil }
        return result.stdout
    }

    private static func naturalOrder(_ a: String, _ b: String) -> Bool {
        a.compare(b, options: [.numeric]) == .orderedAscending
    }

    private static func normalizeZipPath(_ path: String) -> String {
        var components: [String] = []
        for component in path.split(separator: "/") {
            if component == "." { continue }
            if component == ".." { if !components.isEmpty { components.removeLast() }; continue }
            components.append(String(component))
        }
        return components.joined(separator: "/")
    }

    private static func firstMatch(_ pattern: String, in text: String) -> String? {
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return nil }
        let ns = text as NSString
        guard let match = regex.firstMatch(in: text, range: NSRange(location: 0, length: ns.length)), match.numberOfRanges > 1 else { return nil }
        return ns.substring(with: match.range(at: 1))
    }

    private static func readBE16(_ data: Data, _ offset: Int) -> Int {
        guard offset + 2 <= data.count else { return 0 }
        return (Int(data[offset]) << 8) | Int(data[offset + 1])
    }

    private static func readBE32(_ data: Data, _ offset: Int) -> Int {
        guard offset + 4 <= data.count else { return 0 }
        return (Int(data[offset]) << 24) | (Int(data[offset + 1]) << 16) | (Int(data[offset + 2]) << 8) | Int(data[offset + 3])
    }
}

// MARK: - XML text collectors

/// Collects readable text from OOXML/ODF XML while inserting paragraph, table-cell and
/// row breaks so tables, shapes, notes and multi-paragraph content survive extraction.
private final class XMLTextCollector: NSObject, XMLParserDelegate {
    private let captureAll: Bool
    private let textLocals: Set<String>
    private let paragraphLocals: Set<String>
    private let cellLocals: Set<String>
    private let rowLocals: Set<String>
    private let newlineLocals: Set<String>
    private let tabLocals: Set<String>
    private let includeTableNames: Bool
    private var buffer = ""
    private var current = ""
    private var depth = 0

    private init(captureAll: Bool, textLocals: Set<String>, paragraphLocals: Set<String>,
                 cellLocals: Set<String>, rowLocals: Set<String>, newlineLocals: Set<String>, tabLocals: Set<String>,
                 includeTableNames: Bool = false) {
        self.captureAll = captureAll
        self.includeTableNames = includeTableNames
        self.textLocals = textLocals
        self.paragraphLocals = paragraphLocals
        self.cellLocals = cellLocals
        self.rowLocals = rowLocals
        self.newlineLocals = newlineLocals
        self.tabLocals = tabLocals
    }

    static func ooxml() -> XMLTextCollector {
        XMLTextCollector(captureAll: false, textLocals: ["t"], paragraphLocals: ["p"],
                         cellLocals: ["tc"], rowLocals: ["tr"], newlineLocals: ["br", "cr"], tabLocals: ["tab"])
    }

    static func odf() -> XMLTextCollector {
        XMLTextCollector(captureAll: true, textLocals: [], paragraphLocals: ["p", "h"],
                         cellLocals: ["table-cell"], rowLocals: ["table-row"],
                         newlineLocals: ["line-break"], tabLocals: ["tab"])
    }

    static func odfSpreadsheet() -> XMLTextCollector {
        XMLTextCollector(captureAll: true, textLocals: [], paragraphLocals: ["p", "h"],
                         cellLocals: ["table-cell"], rowLocals: ["table-row"],
                         newlineLocals: ["line-break"], tabLocals: ["tab"], includeTableNames: true)
    }

    func parse(_ data: Data) -> String {
        let parser = XMLParser(data: data)
        parser.delegate = self
        parser.shouldResolveExternalEntities = false
        parser.parse()
        var text = buffer
        text = text.replacingOccurrences(of: "[ \\t]+\\n", with: "\n", options: .regularExpression)
        text = text.replacingOccurrences(of: "\\n{3,}", with: "\n\n", options: .regularExpression)
        return text.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func localName(_ element: String) -> String {
        String(element.split(separator: ":").last ?? Substring(element))
    }

    func parser(_ parser: XMLParser, didStartElement elementName: String, namespaceURI: String?, qualifiedName qName: String?, attributes attributeDict: [String: String] = [:]) {
        let local = localName(elementName)
        if includeTableNames, local == "table" {
            let name = attributeDict["table:name"] ?? attributeDict["name"] ?? ""
            if !name.isEmpty { buffer += "\nSheet: \(name)\n" }
        }
        if newlineLocals.contains(local) { buffer += "\n" }
        if tabLocals.contains(local) { buffer += "\t" }
        if !captureAll && textLocals.contains(local) {
            depth += 1
            if depth == 1 { current = "" }
        }
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) {
        if captureAll {
            buffer += string
        } else if depth > 0 {
            current += string
        }
    }

    func parser(_ parser: XMLParser, didEndElement elementName: String, namespaceURI: String?, qualifiedName qName: String?) {
        let local = localName(elementName)
        if !captureAll && textLocals.contains(local) && depth > 0 {
            depth -= 1
            if depth == 0 {
                buffer += current
                current = ""
            }
        }
        if cellLocals.contains(local) { buffer += "\t" }
        if rowLocals.contains(local) || paragraphLocals.contains(local) { buffer += "\n" }
    }
}

/// Parses `xl/sharedStrings.xml` into an indexed array.
private final class SharedStringsParser: NSObject, XMLParserDelegate {
    private var strings: [String] = []
    private var current = ""
    private var inSI = false
    private var inText = false

    func parse(_ data: Data) -> [String] {
        let parser = XMLParser(data: data)
        parser.delegate = self
        parser.parse()
        return strings
    }

    func parser(_ parser: XMLParser, didStartElement elementName: String, namespaceURI: String?, qualifiedName qName: String?, attributes attributeDict: [String: String] = [:]) {
        let local = elementName.split(separator: ":").last.map(String.init) ?? elementName
        if local == "si" { inSI = true; current = "" }
        if local == "t" { inText = true }
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) {
        if inSI && inText { current += string }
    }

    func parser(_ parser: XMLParser, didEndElement elementName: String, namespaceURI: String?, qualifiedName qName: String?) {
        let local = elementName.split(separator: ":").last.map(String.init) ?? elementName
        if local == "t" { inText = false }
        if local == "si" { inSI = false; strings.append(current) }
    }
}

/// Parses one worksheet, resolving shared strings, inline strings and cached values.
private final class XLSXSheetParser: NSObject, XMLParserDelegate {
    private let sharedStrings: [String]
    private var output = ""
    private var inCell = false
    private var cellType = ""
    private var valueText = ""
    private var inlineText = ""
    private var inValue = false
    private var inText = false

    init(sharedStrings: [String]) { self.sharedStrings = sharedStrings }

    func parse(_ data: Data) -> String {
        let parser = XMLParser(data: data)
        parser.delegate = self
        parser.parse()
        return output
    }

    func parser(_ parser: XMLParser, didStartElement elementName: String, namespaceURI: String?, qualifiedName qName: String?, attributes attributeDict: [String: String] = [:]) {
        let local = elementName.split(separator: ":").last.map(String.init) ?? elementName
        if local == "c" {
            inCell = true
            cellType = attributeDict["t"] ?? ""
            valueText = ""
            inlineText = ""
        } else if local == "v" {
            inValue = true
        } else if local == "t" {
            inText = true
        }
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) {
        if inValue { valueText += string }
        if inText { inlineText += string }
    }

    func parser(_ parser: XMLParser, didEndElement elementName: String, namespaceURI: String?, qualifiedName qName: String?) {
        let local = elementName.split(separator: ":").last.map(String.init) ?? elementName
        if local == "v" { inValue = false; return }
        if local == "t" { inText = false; return }
        if local == "c" {
            let resolved: String
            switch cellType {
            case "s":
                if let index = Int(valueText), index >= 0, index < sharedStrings.count { resolved = sharedStrings[index] } else { resolved = valueText }
            case "inlineStr":
                resolved = inlineText
            case "b":
                resolved = valueText == "1" ? "TRUE" : "FALSE"
            case "str":
                resolved = valueText
            default:
                resolved = valueText.isEmpty ? inlineText : valueText
            }
            output += resolved + "\t"
            inCell = false
        } else if local == "row" {
            output += "\n"
        }
    }
}
