import Foundation
import CoreGraphics
import ImageIO
import UniformTypeIdentifiers

public enum OutputImageFormat: String, CaseIterable, Sendable {
    case png
    case jpeg
    case heic
    case webp
    case tiff
    case bmp
    case gif

    public init?(fileFormat: FileFormat) {
        switch fileFormat {
        case .png: self = .png
        case .jpeg: self = .jpeg
        case .heic: self = .heic
        case .webp: self = .webp
        case .tiff: self = .tiff
        case .bmp: self = .bmp
        case .gif: self = .gif
        default: return nil
        }
    }

    public var uniformType: UTType {
        switch self {
        case .png: return .png
        case .jpeg: return .jpeg
        case .heic: return .heic
        case .webp: return .webP
        case .tiff: return .tiff
        case .bmp: return .bmp
        case .gif: return .gif
        }
    }

    public var fileExtension: String {
        switch self {
        case .png: return "png"
        case .jpeg: return "jpg"
        case .heic: return "heic"
        case .webp: return "webp"
        case .tiff: return "tiff"
        case .bmp: return "bmp"
        case .gif: return "gif"
        }
    }
}

public enum ImageConversionError: LocalizedError {
    case unreadableSource
    case decodeFailed
    case destinationCreationFailed
    case encodeFailed

    public var errorDescription: String? {
        switch self {
        case .unreadableSource: return "Could not read the source image."
        case .decodeFailed: return "Could not decode the source image."
        case .destinationCreationFailed: return "Could not create the output image."
        case .encodeFailed: return "Could not encode the output image."
        }
    }
}

/// Local, on-device image conversion built on ImageIO. Never uploads anything.
public enum ImageConversionService {
    /// Converts `source` to `format`, always writing a new file next to the original
    /// (never overwriting it). Returns the URL of the created file.
    public static func convert(_ source: URL, to format: OutputImageFormat) throws -> URL {
        guard let src = CGImageSourceCreateWithURL(source as CFURL, nil) else {
            throw ImageConversionError.unreadableSource
        }
        guard let image = CGImageSourceCreateImageAtIndex(src, 0, nil) else {
            throw ImageConversionError.decodeFailed
        }

        let outputURL = destinationURL(for: source, format: format)
        guard let dest = CGImageDestinationCreateWithURL(
            outputURL as CFURL, format.uniformType.identifier as CFString, 1, nil
        ) else {
            throw ImageConversionError.destinationCreationFailed
        }
        CGImageDestinationAddImage(dest, image, nil)
        guard CGImageDestinationFinalize(dest) else {
            throw ImageConversionError.encodeFailed
        }
        return outputURL
    }

    static func destinationURL(for source: URL, format: OutputImageFormat) -> URL {
        let directory = source.deletingLastPathComponent()
        let base = source.deletingPathExtension().lastPathComponent
        var url = directory.appendingPathComponent("\(base).\(format.fileExtension)")
        var counter = 2
        while FileManager.default.fileExists(atPath: url.path) {
            url = directory.appendingPathComponent("\(base) \(counter).\(format.fileExtension)")
            counter += 1
        }
        return url
    }
}
