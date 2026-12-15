import Foundation

/// Broad categories used to choose which contextual ring to show for a file.
public enum FileType: String, CaseIterable, Sendable {
    case image
    case pdf
    case video
    case audio
    case document
    case archive
    case other

    public var displayName: String {
        switch self {
        case .image: return "Image"
        case .pdf: return "PDF"
        case .video: return "Video"
        case .audio: return "Audio"
        case .document: return "Document"
        case .archive: return "Archive"
        case .other: return "File"
        }
    }
}
