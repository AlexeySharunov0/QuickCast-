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
        do {
            return try ImageRasterizer.cgImage(from: url, maxPixelSize: 4096)
        } catch {
            throw ProcessingError.failed("Could not decode image for OCR: \(url.lastPathComponent)")
        }
    }
}
