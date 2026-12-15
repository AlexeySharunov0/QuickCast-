import Foundation

/// The conversion matrix: which target formats each source format can be converted to,
/// and how to actually perform the conversion with the appropriate local engine.
///
/// Only conversions the installed engines (ImageIO, PDFKit, AVFoundation, textutil,
/// LibreOffice) can genuinely perform are advertised.
public enum ConversionEngine {

    /// Image formats ImageIO can encode.
    static let imageTargets: [FileFormat] = [.jpeg, .png, .heic, .webp, .gif, .tiff, .bmp, .pdf]
    /// Audio formats AVFoundation can encode.
    static let audioTargets: [FileFormat] = [.m4a, .wav, .aiff, .caf]
    /// Video containers/streams AVFoundation can produce (m4a = extract audio).
    static let videoTargets: [FileFormat] = [.mp4, .mov, .gif, .m4a]
    /// PDF can be rendered to images or have text extracted.
    static let pdfTargets: [FileFormat] = [.txt, .png, .jpeg]

    /// Returns the formats `format` can be converted to, excluding the source and its
    /// aliases (e.g. HEIC/HEIF) and excluding targets that no installed engine can
    /// actually produce.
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

    /// Whether a conversion can actually be performed with the engines available now.
    public static func isConversionAvailable(from source: FileFormat, to target: FileFormat) -> Bool {
        switch FileFormatRegistry.category(source) {
        case .image:
            return FileFormatRegistry.isImageIODecodable(source) && !isSameFormat(source, target)
        case .document:
            let wordProcessing: Set<FileFormat> = [.doc, .docx, .rtf, .odt, .txt, .html, .md]
            if wordProcessing.contains(source) {
                return target == .pdf || [.txt, .rtf, .html, .doc, .docx, .odt].contains(target)
            }
            // Spreadsheets and presentations need LibreOffice.
            return DocumentConversionService.locateLibreOffice() != nil
        case .audio, .video, .pdf:
            return !isSameFormat(source, target)
        case .archive, .other:
            return false
        }
    }

    /// Treats HEIC/HEIF (and any future aliases) as the same format.
    static func isSameFormat(_ a: FileFormat, _ b: FileFormat) -> Bool {
        if a == b { return true }
        let aliases: Set<String> = ["heic", "heif"]
        return aliases.contains(a.rawValue) && aliases.contains(b.rawValue)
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
        // Document → anything
        if sourceCategory == .document {
            return try DocumentConversionService.convert(url, to: target)
        }

        throw ProcessingError.unsupported("Conversion from \(source.displayName) to \(target.displayName) is not supported.")
    }
}
