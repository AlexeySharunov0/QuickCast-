import Foundation
import UniformTypeIdentifiers

/// Maps file URLs/paths onto the broad ``FileType`` categories used by the rings.
public enum FileTypeDetector {
    static let imageExtensions: Set<String> = [
        "heic", "heif", "png", "jpg", "jpeg", "webp", "gif", "tiff", "tif",
        "bmp", "ico", "raw", "cr2", "nef", "arw", "dng",
    ]
    static let pdfExtensions: Set<String> = ["pdf"]
    static let videoExtensions: Set<String> = [
        "mov", "mp4", "m4v", "avi", "mkv", "webm", "wmv", "flv", "mpg", "mpeg", "3gp",
    ]
    static let audioExtensions: Set<String> = [
        "mp3", "wav", "m4a", "aac", "aiff", "aif", "alac", "flac", "ogg", "opus", "wma", "caf",
    ]
    static let documentExtensions: Set<String> = [
        "doc", "docx", "pages", "txt", "rtf", "md", "markdown",
        "xls", "xlsx", "numbers", "csv", "ppt", "pptx", "key",
        "odt", "ods", "odp",
    ]
    static let archiveExtensions: Set<String> = [
        "zip", "tar", "gz", "tgz", "bz2", "xz", "7z", "rar", "dmg", "iso", "pkg",
    ]

    /// Returns the broad file type for a URL, preferring the path extension and
    /// falling back to Uniform Type Identifiers when the extension is unknown.
    public static func type(of url: URL) -> FileType {
        let ext = url.pathExtension.lowercased()
        if !ext.isEmpty {
            if imageExtensions.contains(ext) { return .image }
            if pdfExtensions.contains(ext) { return .pdf }
            if videoExtensions.contains(ext) { return .video }
            if audioExtensions.contains(ext) { return .audio }
            if documentExtensions.contains(ext) { return .document }
            if archiveExtensions.contains(ext) { return .archive }
        }
        // Extension missing or unknown — fall back to the declared content type.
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
