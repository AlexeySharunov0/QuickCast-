import Foundation
import CoreGraphics
import ImageIO

public struct FileInfo {
    public let name: String
    public let path: String
    public let kind: FileType
    public let sizeBytes: Int64
    public let createdAt: Date?
    public let modifiedAt: Date?
    public let pixelWidth: Int?
    public let pixelHeight: Int?

    public var formattedSize: String {
        ByteCountFormatter.string(fromByteCount: sizeBytes, countStyle: .file)
    }

    public var summary: String {
        var lines: [String] = [
            "Name: \(name)",
            "Kind: \(kind.displayName)",
            "Size: \(formattedSize)",
        ]
        if let createdAt {
            lines.append("Created: \(Self.dateFormatter.string(from: createdAt))")
        }
        if let modifiedAt {
            lines.append("Modified: \(Self.dateFormatter.string(from: modifiedAt))")
        }
        if let pixelWidth, let pixelHeight {
            lines.append("Dimensions: \(pixelWidth) × \(pixelHeight)")
        }
        lines.append("Path: \(path)")
        return lines.joined(separator: "\n")
    }

    private static let dateFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateStyle = .medium
        f.timeStyle = .short
        return f
    }()
}

public enum FileMetadataService {
    public static func info(for url: URL) -> FileInfo {
        let values = try? url.resourceValues(
            forKeys: [.fileSizeKey, .creationDateKey, .contentModificationDateKey]
        )
        let kind = FileTypeDetector.type(of: url)
        var width: Int?
        var height: Int?
        if kind == .image, let source = CGImageSourceCreateWithURL(url as CFURL, nil),
           let props = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any] {
            width = props[kCGImagePropertyPixelWidth] as? Int
            height = props[kCGImagePropertyPixelHeight] as? Int
        }
        return FileInfo(
            name: url.lastPathComponent,
            path: url.path,
            kind: kind,
            sizeBytes: Int64(values?.fileSize ?? 0),
            createdAt: values?.creationDate,
            modifiedAt: values?.contentModificationDate,
            pixelWidth: width,
            pixelHeight: height
        )
    }
}
