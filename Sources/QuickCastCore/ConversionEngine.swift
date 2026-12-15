import Foundation

/// Which local engine performs a conversion.
public enum ConversionBackend: String, Sendable {
    case imageIO
    case pdfKit
    case avFoundation
    case libreOffice
    case textutil
    case coreText
    case none
}

/// The conversion matrix: for every (source, target) pair it selects the most
/// appropriate local engine and reports whether that engine is available now.
///
/// - Images → ImageIO / PDFKit.
/// - Audio & video → AVFoundation.
/// - Rich Office documents → LibreOffice (preserves tables, images, columns, shapes).
/// - Plain text → built-in CoreText renderer.
/// - TXT extraction → textutil.
public enum ConversionEngine {

    static let imageTargets: [FileFormat] = [.jpeg, .png, .heic, .webp, .gif, .tiff, .bmp, .pdf]
    static let audioTargets: [FileFormat] = [.m4a, .wav, .aiff, .caf]
    static let videoTargets: [FileFormat] = [.mp4, .mov, .gif, .m4a]
    static let pdfTargets: [FileFormat] = [.txt, .png, .jpeg]

    /// Returns the formats `format` can be converted to with currently installed engines.
    public static func targets(from format: FileFormat) -> [FileFormat] {
        rawTargets(from: format).filter { isConversionAvailable(from: format, to: $0) }
    }

    static func rawTargets(from format: FileFormat) -> [FileFormat] {
        switch FileFormatRegistry.category(format) {
        case .image:
            return imageTargets.filter { !isSameFormat($0, format) }
        case .audio:
            return audioTargets.filter { !isSameFormat($0, format) }
        case .video:
            return videoTargets.filter { !isSameFormat($0, format) }
        case .pdf:
            return pdfTargets
        case .document:
            return documentTargets(from: format)
        case .archive, .other:
            return []
        }
    }

    static func documentTargets(from format: FileFormat) -> [FileFormat] {
        switch format {
        case .doc, .docx, .rtf, .odt, .txt, .html:
            return [.pdf, .txt, .rtf, .html, .docx, .doc, .odt].filter { !isSameFormat($0, format) }
        case .md:
            return [.pdf, .txt]
        case .xls, .xlsx, .ods, .csv:
            return [.pdf, .csv, .xlsx, .xls, .ods].filter { !isSameFormat($0, format) }
        case .ppt, .pptx, .odp:
            return [.pdf, .pptx, .ppt, .odp].filter { !isSameFormat($0, format) }
        default:
            return []
        }
    }

    /// Forces HEIC/HEIF to be treated as the same format.
    static func isSameFormat(_ a: FileFormat, _ b: FileFormat) -> Bool {
        if a == b { return true }
        let aliases: Set<String> = ["heic", "heif"]
        return aliases.contains(a.rawValue) && aliases.contains(b.rawValue)
    }

    /// Selects the engine for a source/target pair.
    public static func backend(from source: FileFormat, to target: FileFormat) -> ConversionBackend {
        let sourceCategory = FileFormatRegistry.category(source)
        let targetCategory = FileFormatRegistry.category(target)

        switch sourceCategory {
        case .image:
            guard FileFormatRegistry.isImageIODecodable(source) else { return .none }
            if targetCategory == .image, !isSameFormat(source, target) { return .imageIO }
            if target == .pdf { return .pdfKit }
            return .none
        case .audio:
            return targetCategory == .audio && !isSameFormat(source, target) ? .avFoundation : .none
        case .video:
            if targetCategory == .video && !isSameFormat(source, target) { return .avFoundation }
            if target == .gif { return .avFoundation }
            if targetCategory == .audio { return .avFoundation }
            return .none
        case .pdf:
            if targetCategory == .image { return .pdfKit }
            if target == .txt { return .pdfKit }
            return .none
        case .document:
            // Plain text has no rich layout to preserve.
            if source == .txt || source == .md {
                if target == .pdf { return .coreText }
                if [.txt, .rtf, .html, .doc, .docx, .odt].contains(target) { return .textutil }
                return .none
            }
            // Text extraction is inherently lossy and can use textutil.
            if target == .txt { return .textutil }
            // Everything else needs a layout-preserving engine.
            if [.pdf, .rtf, .html, .doc, .docx, .odt, .csv, .xls, .xlsx, .ods, .ppt, .pptx, .odp].contains(target) {
                return DocumentConversionService.locateLibreOffice() != nil ? .libreOffice : .none
            }
            return .none
        case .archive, .other:
            return .none
        }
    }

    public static func isConversionAvailable(from source: FileFormat, to target: FileFormat) -> Bool {
        backend(from: source, to: target) != .none
    }

    /// Human-readable notes about what the target format fundamentally cannot represent,
    /// so a conversion never silently discards information.
    public static func limitations(from source: FileFormat, to target: FileFormat) -> [String] {
        var notes: [String] = []
        let sourceCategory = FileFormatRegistry.category(source)
        let targetCategory = FileFormatRegistry.category(target)

        let alphaFormats: Set<FileFormat> = [.png, .heic, .heif, .webp, .gif, .tiff, .ico, .icns, .avif]
        if sourceCategory == .image, alphaFormats.contains(source), target == .jpeg || target == .bmp {
            notes.append("\(target.displayName) does not support transparency; transparent areas are flattened.")
        }
        if source == .pdf, target == .png || target == .jpeg {
            notes.append("Pages are rasterized; text is no longer selectable.")
        }
        if target == .txt {
            notes.append("TXT is plain text: formatting, images and tables are not preserved.")
        }
        if target == .csv {
            notes.append("CSV is plain text: cell formatting, colors and formulas are not preserved.")
        }
        if sourceCategory == .video, target == .gif {
            notes.append("GIF is limited to 256 colors and has no audio.")
        }
        if sourceCategory == .video, targetCategory == .audio {
            notes.append("Only the audio track is extracted; the video is dropped.")
        }
        if sourceCategory == .audio,
           [.mp3, .aac, .ogg, .opus, .wma].contains(source),
           [.wav, .aiff, .caf].contains(target) {
            notes.append("Decoding to \(target.displayName) does not restore quality lost in the original compressed audio.")
        }
        if sourceCategory == .document, target == .html || target == .rtf {
            notes.append("Some complex Office elements (shapes, fields, certain styles) may not map exactly to \(target.displayName).")
        }
        return notes
    }

    // MARK: - Conversion

    /// Performs a real conversion from `source` format to `target` format and returns the
    /// new file's URL.
    public static func convert(_ url: URL, from source: FileFormat, to target: FileFormat) throws -> URL {
        let sourceCategory = FileFormatRegistry.category(source)
        let targetCategory = FileFormatRegistry.category(target)

        // Image → image
        if sourceCategory == .image, targetCategory == .image {
            guard let outputFormat = OutputImageFormat(fileFormat: target) else {
                throw ProcessingError.unsupported("Converting to \(target.displayName) is not supported.")
            }
            return try ImageProcessingService.convert([url], to: outputFormat)[0]
        }
        // Image → PDF
        if sourceCategory == .image, target == .pdf {
            return try PDFProcessingService.fromImages([url])
        }
        // PDF → image
        if source == .pdf, targetCategory == .image {
            let format: OutputImageFormat = target == .jpeg ? .jpeg : .png
            return try PDFProcessingService.toImages(url, format: format)[0]
        }
        // PDF → text
        if source == .pdf, target == .txt {
            let text = try PDFProcessingService.extractText(url)
            let output = DocumentConversionService.uniqueOutputURL(for: url, ext: "txt")
            try text.write(to: output, atomically: true, encoding: .utf8)
            return output
        }
        // Audio → audio
        if sourceCategory == .audio, targetCategory == .audio {
            guard let outputFormat = AudioOutputFormat(fileFormat: target) else {
                throw ProcessingError.unsupported("Converting to \(target.displayName) is not supported.")
            }
            return try AudioProcessingService.convert(url, to: outputFormat)
        }
        // Video → video
        if sourceCategory == .video, targetCategory == .video {
            return try VideoProcessingService.convert(url, to: target == .mov ? .mov : .mp4)
        }
        // Video → GIF
        if sourceCategory == .video, target == .gif {
            return try VideoProcessingService.toGIF(url)
        }
        // Video → audio (extract)
        if sourceCategory == .video, targetCategory == .audio {
            return try VideoProcessingService.extractAudio(url)
        }
        // Document → anything (routed to LibreOffice / textutil / CoreText internally)
        if sourceCategory == .document {
            return try DocumentConversionService.convert(url, to: target)
        }

        throw ProcessingError.unsupported("Conversion from \(source.displayName) to \(target.displayName) is not supported.")
    }
}
