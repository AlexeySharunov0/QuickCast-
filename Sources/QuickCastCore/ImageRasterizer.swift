import Foundation
import AppKit
import CoreGraphics
import ImageIO
import UniformTypeIdentifiers

/// Loads any supported still image as a `CGImage`, including SVG (NSImage / Quick Look)
/// and camera RAW (ImageIO, then FFmpeg).
public enum ImageRasterizer {

    public static func cgImage(from url: URL, maxPixelSize: Int = 8192) throws -> CGImage {
        if let image = imageIOImage(url, maxPixelSize: maxPixelSize) {
            return image
        }
        if url.pathExtension.lowercased() == "svgz" || FileFormatRegistry.format(fromContent: url) == .svg {
            if let decompressed = decompressGzipIfNeeded(url),
               let image = nsImage(decompressed) ?? imageIOImage(decompressed, maxPixelSize: maxPixelSize) {
                return image
            }
        }
        if let image = nsImage(url) { return image }
        if let image = ffmpegFrame(url) { return image }
        if let image = quickLookThumbnail(url) { return image }
        throw ProcessingError.failed(unsupportedMessage(for: url))
    }

    public static func canLoad(_ url: URL) -> Bool {
        (try? cgImage(from: url, maxPixelSize: 64)) != nil
    }

    private static func imageIOImage(_ url: URL, maxPixelSize: Int) -> CGImage? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              CGImageSourceGetCount(source) > 0 else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixelSize,
            kCGImageSourceShouldCacheImmediately: true,
        ]
        if let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) {
            return image
        }
        return CGImageSourceCreateImageAtIndex(source, 0, nil)
    }

    private static func nsImage(_ url: URL) -> CGImage? {
        guard let image = NSImage(contentsOf: url), image.size.width > 0, image.size.height > 0 else { return nil }
        var rect = NSRect(origin: .zero, size: image.size)
        return image.cgImage(forProposedRect: &rect, context: nil, hints: nil)
    }

    private static func ffmpegFrame(_ url: URL) -> CGImage? {
        guard let ffmpeg = FFmpegSupport.ffmpeg() else { return nil }
        let temp = FileManager.default.temporaryDirectory
            .appendingPathComponent("QuickCast-Raster-\(UUID().uuidString).png")
        defer { try? FileManager.default.removeItem(at: temp) }
        let result = try? FFmpegSupport.run(ffmpeg, arguments: [
            "-nostdin", "-y", "-hide_banner", "-loglevel", "error",
            "-i", url.path, "-frames:v", "1", temp.path,
        ])
        guard result?.status == 0 else { return nil }
        return imageIOImage(temp, maxPixelSize: 8192)
    }

    private static func quickLookThumbnail(_ url: URL) -> CGImage? {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("QuickCast-QL-\(UUID().uuidString)", isDirectory: true)
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        guard FileManager.default.fileExists(atPath: "/usr/bin/qlmanage") else { return nil }
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/qlmanage")
        process.arguments = ["-t", "-s", "2048", "-o", directory.path, url.path]
        process.standardOutput = Pipe()
        process.standardError = Pipe()
        do { try process.run() } catch { return nil }
        let deadline = Date().addingTimeInterval(6)
        while process.isRunning, Date() < deadline {
            Thread.sleep(forTimeInterval: 0.05)
        }
        if process.isRunning {
            process.terminate()
            return nil
        }
        let files = (try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)) ?? []
        guard let png = files.first(where: { $0.pathExtension.lowercased() == "png" }) else { return nil }
        return imageIOImage(png, maxPixelSize: 8192)
    }

    private static func decompressGzipIfNeeded(_ url: URL) -> URL? {
        let ext = url.pathExtension.lowercased()
        guard ext == "svgz" || ext == "gz" else { return url }
        let gunzip = URL(fileURLWithPath: "/usr/bin/gzip")
        guard FileManager.default.isExecutableFile(atPath: gunzip.path) else { return nil }
        let temp = FileManager.default.temporaryDirectory
            .appendingPathComponent("QuickCast-SVG-\(UUID().uuidString).svg")
        guard let result = try? FFmpegSupport.run(gunzip, arguments: ["-dc", url.path]), result.status == 0 else {
            return nil
        }
        try? result.stdout.write(to: temp)
        return temp
    }

    private static func unsupportedMessage(for url: URL) -> String {
        let format = FileTypeDetector.specificFormat(of: url)
        switch format {
        case .svg:
            return "\(url.lastPathComponent): could not rasterize this SVG."
        case .raw:
            return "\(url.lastPathComponent): this RAW camera format isn't supported by ImageIO on this Mac."
        default:
            return "Could not decode \(url.lastPathComponent): not a supported image format, or the file is corrupted."
        }
    }
}
