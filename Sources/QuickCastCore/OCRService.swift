import Foundation
import Vision
import CoreGraphics
import ImageIO
import AppKit

/// Local OCR using Apple's Vision framework. Used for images, scanned PDF pages and
/// on-screen text sampled from video frames.
public enum OCRService {

    /// Recognizes text in a CGImage. Results are returned in reading order (top to
    /// bottom, left to right within a line).
    public static func recognize(cgImage: CGImage, languages: [String]? = nil) throws -> String {
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.usesLanguageCorrection = true
        if #available(macOS 13.0, *) {
            request.automaticallyDetectsLanguage = (languages == nil || languages?.isEmpty == true)
        }
        if let languages, !languages.isEmpty {
            request.recognitionLanguages = languages
        }
        let handler = VNImageRequestHandler(cgImage: cgImage, options: [:])
        try handler.perform([request])

        let observations = request.results ?? []
        let sorted = observations.sorted { a, b in
            let ay = a.boundingBox.midY
            let by = b.boundingBox.midY
            if abs(ay - by) > 0.02 { return ay > by }
            return a.boundingBox.minX < b.boundingBox.minX
        }
        var lines: [String] = []
        for observation in sorted {
            if let candidate = observation.topCandidates(1).first {
                lines.append(candidate.string)
            }
        }
        return lines.joined(separator: "\n")
    }

    /// Recognizes text in an image file (ImageIO decodes PNG/JPEG/HEIC/WebP/TIFF/AVIF/…;
    /// SVG is rasterized through NSImage or Quick Look).
    public static func recognize(imageAt url: URL, languages: [String]? = nil) throws -> String {
        let image = try loadImage(url)
        return try recognize(cgImage: image, languages: languages)
    }

    static func loadImage(_ url: URL) throws -> CGImage {
        if let source = CGImageSourceCreateWithURL(url as CFURL, nil) {
            let options: [CFString: Any] = [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceThumbnailMaxPixelSize: 4096,
                kCGImageSourceShouldCacheImmediately: true,
            ]
            if let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) {
                return image
            }
            if let image = CGImageSourceCreateImageAtIndex(source, 0, nil) {
                return image
            }
        }
        // SVG and other formats ImageIO cannot decode: try NSImage, then Quick Look.
        if let image = NSImage(contentsOf: url) {
            var rect = NSRect(origin: .zero, size: image.size)
            if let cg = image.cgImage(forProposedRect: &rect, context: nil, hints: nil) {
                return cg
            }
        }
        if let cg = ffmpegDecodedImage(url) {
            return cg
        }
        if let cg = quickLookThumbnail(url) {
            return cg
        }
        throw ProcessingError.failed("Could not decode image for OCR: \(url.lastPathComponent)")
    }

    /// Some macOS versions have no ImageIO codec for WebP (or other formats FFmpeg
    /// understands). Decode one frame to a temporary PNG and continue with Vision.
    private static func ffmpegDecodedImage(_ url: URL) -> CGImage? {
        guard let ffmpeg = FFmpegSupport.ffmpeg() else { return nil }
        let temp = FileManager.default.temporaryDirectory
            .appendingPathComponent("QuickCast-OCRFallback-\(UUID().uuidString).png")
        defer { try? FileManager.default.removeItem(at: temp) }
        let result = try? FFmpegSupport.run(ffmpeg, arguments: [
            "-nostdin", "-y", "-hide_banner", "-loglevel", "error",
            "-i", url.path, "-frames:v", "1", temp.path,
        ])
        guard result?.status == 0, FileManager.default.fileExists(atPath: temp.path),
              let source = CGImageSourceCreateWithURL(temp as CFURL, nil) else { return nil }
        return CGImageSourceCreateImageAtIndex(source, 0, nil)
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
        process.waitUntilExit()
        let files = (try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)) ?? []
        guard let png = files.first(where: { $0.pathExtension.lowercased() == "png" }) else { return nil }
        guard let source = CGImageSourceCreateWithURL(png as CFURL, nil) else { return nil }
        return CGImageSourceCreateImageAtIndex(source, 0, nil)
    }
}
