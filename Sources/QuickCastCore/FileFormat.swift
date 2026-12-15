import Foundation

/// A specific, normalized file format.
public enum FileFormat: String, CaseIterable, Sendable {
    // Images
    case jpeg, png, heic, heif, webp, gif, tiff, bmp, ico, icns, svg, avif, raw
    // PDF & ebooks
    case pdf, epub, mobi, azw3
    // Documents
    case doc, docx, docm, rtf, odt, txt, md, pages, numbers, keynote, html, xml, csv
    case xls, xlsx, xlsm, ods, ppt, pptx, pptm, odp
    // Audio
    case mp3, wav, m4a, aac, flac, aiff, ogg, opus, wma, caf
    // Video
    case mp4, mov, mkv, avi, webm, wmv, m4v, mpeg, mpg, threegp, ts, flv
    // Archives
    case zip, rar, sevenZip, tar, gz, bz2, xz, zst, diskImage
    // Developer & data
    case json, yaml, toml, sql, log, ini, source, shell
    case unknown

    /// A human-readable name for conversion targets.
    public var displayName: String {
        switch self {
        case .jpeg: return "JPG"
        case .png: return "PNG"
        case .heic: return "HEIC"
        case .heif: return "HEIF"
        case .webp: return "WebP"
        case .gif: return "GIF"
        case .tiff: return "TIFF"
        case .bmp: return "BMP"
        case .pdf: return "PDF"
        case .txt: return "TXT"
        case .rtf: return "RTF"
        case .html: return "HTML"
        case .doc: return "DOC"
        case .docx: return "DOCX"
        case .odt: return "ODT"
        case .csv: return "CSV"
        case .xls: return "XLS"
        case .xlsx: return "XLSX"
        case .ods: return "ODS"
        case .ppt: return "PPT"
        case .pptx: return "PPTX"
        case .odp: return "ODP"
        case .m4a: return "M4A"
        case .wav: return "WAV"
        case .aiff: return "AIFF"
        case .caf: return "CAF"
        case .mp4: return "MP4"
        case .mov: return "MOV"
        default: return rawValue.uppercased()
        }
    }
}

/// Centralized registry mapping formats to extensions, categories, and content
/// signatures. Used by ``FileTypeDetector`` and the decoding pipeline.
public enum FileFormatRegistry {

    // MARK: - Extensions

    static let extensionsByFormat: [FileFormat: Set<String>] = [
        .jpeg: ["jpg", "jpeg", "jpe"],
        .png: ["png"],
        .heic: ["heic"],
        .heif: ["heif", "hif"],
        .webp: ["webp"],
        .gif: ["gif"],
        .tiff: ["tiff", "tif"],
        .bmp: ["bmp", "dib"],
        .ico: ["ico"],
        .icns: ["icns"],
        .svg: ["svg", "svgz"],
        .avif: ["avif"],
        .raw: ["raw", "cr2", "cr3", "nef", "arw", "dng", "orf", "rw2", "raf"],
        .pdf: ["pdf"],
        .epub: ["epub"],
        .mobi: ["mobi", "azw", "prc"],
        .azw3: ["azw3"],
        .doc: ["doc"],
        .docx: ["docx"],
        .docm: ["docm"],
        .rtf: ["rtf"],
        .odt: ["odt"],
        .txt: ["txt", "text"],
        .md: ["md", "markdown"],
        .pages: ["pages"],
        .numbers: ["numbers"],
        .keynote: ["keynote", "key"],
        .html: ["html", "htm", "xhtml"],
        .xml: ["xml", "plist"],
        .csv: ["csv"],
        .xls: ["xls"],
        .xlsx: ["xlsx"],
        .xlsm: ["xlsm"],
        .ods: ["ods"],
        .ppt: ["ppt"],
        .pptx: ["pptx"],
        .pptm: ["pptm"],
        .odp: ["odp"],
        .mp3: ["mp3"],
        .wav: ["wav", "wave"],
        .m4a: ["m4a"],
        .aac: ["aac"],
        .flac: ["flac"],
        .aiff: ["aiff", "aif"],
        .ogg: ["ogg", "oga"],
        .opus: ["opus"],
        .wma: ["wma"],
        .caf: ["caf"],
        .mp4: ["mp4"],
        .mov: ["mov", "qt"],
        .mkv: ["mkv"],
        .avi: ["avi"],
        .webm: ["webm"],
        .wmv: ["wmv"],
        .m4v: ["m4v"],
        .mpeg: ["mpeg"],
        .mpg: ["mpg"],
        .threegp: ["3gp", "3g2"],
        .ts: ["ts", "mts", "m2ts"],
        .flv: ["flv"],
        .zip: ["zip"],
        .rar: ["rar"],
        .sevenZip: ["7z"],
        .tar: ["tar"],
        .gz: ["gz", "tgz"],
        .bz2: ["bz2", "tbz2"],
        .xz: ["xz", "txz"],
        .zst: ["zst", "zstd", "tzst"],
        .diskImage: ["dmg", "iso", "pkg"],
        .json: ["json"],
        .yaml: ["yaml", "yml"],
        .toml: ["toml"],
        .sql: ["sql"],
        .log: ["log"],
        .ini: ["ini", "cfg", "conf"],
        .source: ["php", "py", "js", "jsx", "tsx", "css", "scss", "java", "c", "h", "cpp", "hpp", "go", "rs", "swift", "kt"],
        .shell: ["sh", "bash", "zsh"],
    ]

    static let extensionToFormat: [String: FileFormat] = {
        var map: [String: FileFormat] = [:]
        for (format, extensions) in extensionsByFormat {
            for ext in extensions { map[ext] = format }
        }
        return map
    }()

    public static func format(forExtension ext: String) -> FileFormat {
        extensionToFormat[ext.lowercased()] ?? .unknown
    }

    // MARK: - Category

    public static func category(_ format: FileFormat) -> FileType {
        switch format {
        case .jpeg, .png, .heic, .heif, .webp, .gif, .tiff, .bmp, .ico, .icns, .svg, .avif, .raw:
            return .image
        case .pdf:
            return .pdf
        case .epub, .mobi, .azw3, .doc, .docx, .docm, .rtf, .odt, .txt, .md, .pages, .numbers, .keynote, .html, .xml, .csv,
             .xls, .xlsx, .xlsm, .ods, .ppt, .pptx, .pptm, .odp,
             .json, .yaml, .toml, .sql, .log, .ini, .source, .shell:
            return .document
        case .mp3, .wav, .m4a, .aac, .flac, .aiff, .ogg, .opus, .wma, .caf:
            return .audio
        case .mp4, .mov, .mkv, .avi, .webm, .wmv, .m4v, .mpeg, .mpg, .threegp, .ts, .flv:
            return .video
        case .zip, .rar, .sevenZip, .tar, .gz, .bz2, .xz, .zst, .diskImage:
            return .archive
        case .unknown:
            return .other
        }
    }

    /// Whether the format is an image that ImageIO can rasterize directly (no SVG/RAW).
    public static func isImageIODecodable(_ format: FileFormat) -> Bool {
        switch format {
        case .svg, .raw:
            return false
        case .jpeg, .png, .heic, .heif, .webp, .gif, .tiff, .bmp, .ico, .icns, .avif:
            return true
        default:
            return false
        }
    }

    /// Whether the ring should offer raster image operations (convert/crop/compress…).
    /// SVG is rasterized via NSImage/Quick Look; RAW is attempted through ImageIO.
    public static func canRasterize(_ format: FileFormat) -> Bool {
        switch format {
        case .jpeg, .png, .heic, .heif, .webp, .gif, .tiff, .bmp, .ico, .icns, .svg, .avif, .raw:
            return true
        default:
            return false
        }
    }

    static let rawExtensions: Set<String> = ["raw", "cr2", "cr3", "nef", "arw", "dng", "orf", "rw2", "raf"]
    static let officeZipExtensions: Set<String> = [
        "docx", "docm", "xlsx", "xlsm", "pptx", "pptm",
        "odt", "ods", "odp", "epub", "pages", "numbers", "keynote", "key",
    ]

    // MARK: - Content signatures (magic bytes)

    /// Unambiguous magic prefixes. Ambiguous containers (EBML, Ogg, ASF, TIFF, gzip, ZIP)
    /// are classified in ``format(fromContent:)`` so siblings are not collapsed.
    static let signatures: [(format: FileFormat, bytes: [UInt8])] = [
        (.png, [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A]),
        (.jpeg, [0xFF, 0xD8, 0xFF]),
        (.gif, [0x47, 0x49, 0x46, 0x38]),
        (.pdf, [0x25, 0x50, 0x44, 0x46]),
        (.bmp, [0x42, 0x4D]),
        (.ico, [0x00, 0x00, 0x01, 0x00]),
        (.icns, [0x69, 0x63, 0x6E, 0x73]),
        (.rar, [0x52, 0x61, 0x72, 0x21, 0x1A, 0x07]),
        (.sevenZip, [0x37, 0x7A, 0xBC, 0xAF, 0x27, 0x1C]),
        (.bz2, [0x42, 0x5A, 0x68]),
        (.xz, [0xFD, 0x37, 0x7A, 0x58, 0x5A, 0x00]),
        (.zst, [0x28, 0xB5, 0x2F, 0xFD]),
        (.flac, [0x66, 0x4C, 0x61, 0x43]),
        (.mp3, [0x49, 0x44, 0x33]),           // "ID3"
        (.mp3, [0xFF, 0xFB]),
        (.raw, [0x46, 0x55, 0x4A, 0x49, 0x46, 0x49, 0x4C, 0x4D]), // FUJIFILM CCD-RAW
        (.raw, [0x49, 0x49, 0x52, 0x4F]),     // ORF IIRO
        (.raw, [0x4D, 0x4D, 0x4F, 0x52]),     // ORF MMOR
        (.raw, [0x49, 0x49, 0x55, 0x00]),     // Panasonic RW2
    ]

    static func readBytes(_ url: URL, count: Int = 16) -> [UInt8]? {
        guard let handle = try? FileHandle(forReadingFrom: url) else { return nil }
        defer { try? handle.close() }
        guard let data = try? handle.read(upToCount: count), !data.isEmpty else { return nil }
        return [UInt8](data)
    }

    /// Heuristic: does the byte buffer look like text (ASCII or UTF-8) rather than binary?
    /// NUL bytes are binary. C0 control characters other than tab/CR/LF are allowed only
    /// in small amounts so a TypeScript file with UTF-8 comments is still text.
    public static func looksLikeText(_ bytes: [UInt8]) -> Bool {
        guard !bytes.isEmpty else { return false }
        var controls = 0
        for byte in bytes {
            if byte == 0x00 { return false }
            if byte < 0x09 || (byte > 0x0D && byte < 0x20) { controls += 1 }
        }
        return controls * 10 < bytes.count
    }

    /// Detects a format from the file's contents (magic bytes). Returns `nil` for
    /// text-based or ambiguous files, where the extension is more reliable.
    public static func format(fromContent url: URL) -> FileFormat? {
        guard let bytes = readBytes(url, count: 4096), bytes.count >= 4 else { return nil }
        let ext = url.pathExtension.lowercased()
        let haystack = String(bytes: bytes, encoding: .isoLatin1) ?? ""

        // MPEG transport stream: 0x47 sync byte repeats every 188 bytes.
        if bytes.count > 188, bytes[0] == 0x47, bytes[188] == 0x47 {
            return .ts
        }

        // SVGZ is gzip-compressed SVG — classify as an image, not an archive.
        if hasPrefix([0x1F, 0x8B], in: bytes) {
            if ext == "svgz" || ext == "svg" { return .svg }
            return .gz
        }

        // EBML: Matroska (.mkv) vs WebM.
        if hasPrefix([0x1A, 0x45, 0xDF, 0xA3], in: bytes) {
            if haystack.contains("webm") || ext == "webm" { return .webm }
            return .mkv
        }

        // Ogg: Vorbis/Opus/Theora. OpusHead identifies Opus.
        if hasPrefix([0x4F, 0x67, 0x67, 0x53], in: bytes) {
            if haystack.contains("OpusHead") || ext == "opus" { return .opus }
            return .ogg
        }

        // ASF: WMA (audio) vs WMV (video). Stream type GUIDs live past the header.
        if hasPrefix([0x30, 0x26, 0xB2, 0x75, 0x8E, 0x66, 0xCF, 0x11], in: bytes) {
            return classifyASF(bytes, extension: ext)
        }

        // TIFF-container RAW (CR2/NEF/ARW/DNG/.raw) vs plain TIFF.
        if hasPrefix([0x49, 0x49, 0x2A, 0x00], in: bytes) || hasPrefix([0x4D, 0x4D, 0x00, 0x2A], in: bytes) {
            if rawExtensions.contains(ext) { return .raw }
            if haystack.contains("CR\u{02}") || haystack.contains("DNG") { return .raw }
            return .tiff
        }

        // ZIP / OOXML / EPUB / ODF. PK magic is shared; inspect the first entry.
        if hasPrefix([0x50, 0x4B, 0x03, 0x04], in: bytes) || hasPrefix([0x50, 0x4B, 0x05, 0x06], in: bytes) {
            return classifyZip(bytes, extension: ext)
        }

        for signature in signatures where hasPrefix(signature.bytes, in: bytes) {
            return signature.format
        }

        // ISO base-media file format: "ftyp" brand at offset 4.
        if bytes.count > 12, bytes[4] == 0x66, bytes[5] == 0x74, bytes[6] == 0x79, bytes[7] == 0x70 {
            let brand = String(bytes: Array(bytes[8..<12]), encoding: .ascii)?.lowercased() ?? ""
            if brand.hasPrefix("crx") || brand.hasPrefix("cr3") || brand == "crm1" { return .raw }
            if brand.hasPrefix("heic") || brand.hasPrefix("heix") || brand.hasPrefix("hevc")
                || brand.hasPrefix("hevx") || brand.hasPrefix("heim") || brand.hasPrefix("heis")
                || brand == "mif1" { return .heic }
            if brand.hasPrefix("heif") { return .heif }
            if brand.hasPrefix("avif") || brand.hasPrefix("avis") { return .avif }
            if brand.hasPrefix("m4a") { return .m4a }
            if brand == "m4v" || brand.hasPrefix("m4v") { return .m4v }
            if brand == "qt" || brand.hasPrefix("qt") { return .mov }
            if brand == "isom" || brand == "iso2" || brand.hasPrefix("mp4")
                || brand.hasPrefix("avc1") || brand.hasPrefix("mp41") || brand.hasPrefix("mp42") { return .mp4 }
        }

        // RIFF containers: WebP, WAV, AVI.
        if bytes.count > 12, bytes[0] == 0x52, bytes[1] == 0x49, bytes[2] == 0x46, bytes[3] == 0x46 {
            let form = String(bytes: Array(bytes[8..<12]), encoding: .ascii) ?? ""
            if form == "WEBP" { return .webp }
            if form == "WAVE" { return .wav }
            if form.hasPrefix("AVI") { return .avi }
        }

        // AIFF: "FORM....AIFF".
        if bytes.count > 12, bytes[0] == 0x46, bytes[1] == 0x4F, bytes[2] == 0x52, bytes[3] == 0x4D,
           bytes[8] == 0x41, bytes[9] == 0x49, bytes[10] == 0x46, bytes[11] == 0x46 {
            return .aiff
        }

        return nil
    }

    /// ASF audio stream type `{F86969E8-5B4D-11CF-A8FD-00805F5C442B}` vs video
    /// `{BC19EFC0-5B4D-11CF-A8FD-00805F5C442B}`.
    private static func classifyASF(_ bytes: [UInt8], extension ext: String) -> FileFormat {
        let audio: [UInt8] = [0xE8, 0x69, 0x69, 0xF8, 0x4D, 0x5B, 0xCF, 0x11, 0xA8, 0xFD, 0x00, 0x80, 0x5F, 0x5C, 0x44, 0x2B]
        let video: [UInt8] = [0xC0, 0xEF, 0x19, 0xBC, 0x4D, 0x5B, 0xCF, 0x11, 0xA8, 0xFD, 0x00, 0x80, 0x5F, 0x5C, 0x44, 0x2B]
        let hasAudio = contains(audio, in: bytes)
        let hasVideo = contains(video, in: bytes)
        if hasVideo { return .wmv }
        if hasAudio { return .wma }
        if ext == "wma" { return .wma }
        if ext == "wmv" { return .wmv }
        return .wmv
    }

    /// ZIP is shared with Office/EPUB/iWork packages. Prefer the specific format when the
    /// first local-file name or the extension identifies one; otherwise `.zip`.
    private static func classifyZip(_ bytes: [UInt8], extension ext: String) -> FileFormat? {
        if officeZipExtensions.contains(ext) { return nil }
        let name = zipFirstFilename(bytes)?.lowercased() ?? ""
        if name == "mimetype" {
            // EPUB/ODF store the MIME type uncompressed as the first file.
            if let mime = zipUncompressedPayload(bytes, filename: "mimetype") {
                if mime.contains("epub") { return .epub }
                if mime.contains("opendocument.text") { return .odt }
                if mime.contains("opendocument.spreadsheet") { return .ods }
                if mime.contains("opendocument.presentation") { return .odp }
            }
        }
        if name == "[content_types].xml" || name.hasPrefix("word/") || name.hasPrefix("xl/")
            || name.hasPrefix("ppt/") || name.hasPrefix("meta-inf/") {
            return ext.isEmpty ? .zip : nil
        }
        return .zip
    }

    private static func zipFirstFilename(_ bytes: [UInt8]) -> String? {
        guard bytes.count >= 30, hasPrefix([0x50, 0x4B, 0x03, 0x04], in: bytes) else { return nil }
        let nameLen = Int(bytes[26]) | (Int(bytes[27]) << 8)
        guard nameLen > 0, bytes.count >= 30 + nameLen else { return nil }
        return String(bytes: bytes[30..<(30 + nameLen)], encoding: .utf8)
            ?? String(bytes: bytes[30..<(30 + nameLen)], encoding: .isoLatin1)
    }

    private static func zipUncompressedPayload(_ bytes: [UInt8], filename: String) -> String? {
        guard bytes.count >= 30, hasPrefix([0x50, 0x4B, 0x03, 0x04], in: bytes) else { return nil }
        let method = Int(bytes[8]) | (Int(bytes[9]) << 8)
        guard method == 0 else { return nil }
        let nameLen = Int(bytes[26]) | (Int(bytes[27]) << 8)
        let extraLen = Int(bytes[28]) | (Int(bytes[29]) << 8)
        let size = Int(bytes[22]) | (Int(bytes[23]) << 8) | (Int(bytes[24]) << 16) | (Int(bytes[25]) << 24)
        let start = 30 + nameLen + extraLen
        guard size > 0, bytes.count >= start + min(size, 80) else { return nil }
        let end = min(bytes.count, start + size)
        return String(bytes: bytes[start..<end], encoding: .utf8)
            ?? String(bytes: bytes[start..<end], encoding: .isoLatin1)
    }

    private static func hasPrefix(_ prefix: [UInt8], in bytes: [UInt8]) -> Bool {
        guard bytes.count >= prefix.count else { return false }
        for (index, byte) in prefix.enumerated() where bytes[index] != byte { return false }
        return true
    }

    private static func contains(_ needle: [UInt8], in haystack: [UInt8]) -> Bool {
        guard needle.count > 0, haystack.count >= needle.count else { return false }
        let last = haystack.count - needle.count
        if last < 0 { return false }
        var index = 0
        while index <= last {
            var match = true
            for (offset, byte) in needle.enumerated() where haystack[index + offset] != byte {
                match = false
                break
            }
            if match { return true }
            index += 1
        }
        return false
    }
}
