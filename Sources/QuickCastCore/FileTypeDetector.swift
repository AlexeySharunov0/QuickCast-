import Foundation
import UniformTypeIdentifiers

/// Maps file URLs/paths onto the broad ``FileType`` categories used by the rings.
///
/// Detection order:
/// 1. **Content** (magic bytes) — authoritative for binary formats and lets a file with
///    a wrong extension still be recognized correctly.
/// 2. **Extension** — authoritative for text-based formats where magic bytes are absent.
/// 3. **Uniform Type Identifiers** — a last-resort fallback.
public enum FileTypeDetector {

    /// Returns the specific ``FileFormat`` for a URL, preferring content over extension.
    public static func specificFormat(of url: URL) -> FileFormat {
        if let fromContent = FileFormatRegistry.format(fromContent: url) {
            return fromContent
        }
        let ext = url.pathExtension.lowercased()
        // ".ts" is ambiguous: TypeScript (text) vs MPEG transport stream (binary).
        if ext == "ts", let bytes = FileFormatRegistry.readBytes(url, count: 256),
           FileFormatRegistry.looksLikeText(bytes) {
            return .source
        }
        if !ext.isEmpty {
            let format = FileFormatRegistry.format(forExtension: ext)
            if format != .unknown { return format }
        }
        return .unknown
    }

    /// Returns the broad category for a URL.
    public static func type(of url: URL) -> FileType {
        let format = specificFormat(of: url)
        if format != .unknown {
            return FileFormatRegistry.category(format)
        }
        // Extension missing or unknown — fall back to the declared content type.
        let ext = url.pathExtension.lowercased()
        if !ext.isEmpty, let ut = UTType(filenameExtension: ext) {
            if ut.conforms(to: .image) { return .image }
            if ut.conforms(to: .pdf) { return .pdf }
            if ut.conforms(to: .movie) || ut.conforms(to: .audiovisualContent) { return .video }
            if ut.conforms(to: .audio) { return .audio }
            if ut.conforms(to: .archive) { return .archive }
            if ut.conforms(to: .text) { return .document }
        }
        return .other
    }

    public static func type(ofPath path: String) -> FileType {
        type(of: URL(fileURLWithPath: path))
    }
}
