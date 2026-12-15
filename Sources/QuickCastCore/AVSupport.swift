import Foundation
import CoreGraphics
import AVFoundation

/// Shared AVFoundation helpers for the video and audio processing services.
enum AVSupport {
    /// Runs an export synchronously (called from a background thread) and returns the
    /// output URL. Throws on failure.
    static func export(
        _ asset: AVAsset,
        outputURL: URL,
        preset: String,
        fileType: AVFileType,
        timeRange: CMTimeRange? = nil
    ) throws -> URL {
        guard let session = AVAssetExportSession(asset: asset, presetName: preset) else {
            throw ProcessingError.unsupported("Export preset \(preset) is unavailable")
        }
        session.outputURL = outputURL
        session.outputFileType = fileType
        if let timeRange { session.timeRange = timeRange }

        let semaphore = DispatchSemaphore(value: 0)
        var exportError: Error?
        session.exportAsynchronously {
            if session.status == .failed { exportError = session.error }
            semaphore.signal()
        }
        semaphore.wait()

        if let exportError {
            throw ProcessingError.failed("Export failed: \(exportError.localizedDescription)")
        }
        guard session.status == .completed else {
            throw ProcessingError.failed("Export was cancelled")
        }
        return outputURL
    }

    static func unique(_ source: URL, ext: String, suffix: String = "") -> URL {
        let directory = source.deletingLastPathComponent()
        let base = source.deletingPathExtension().lastPathComponent
        let stem = suffix.isEmpty ? base : "\(base) \(suffix)"
        var url = directory.appendingPathComponent("\(stem).\(ext)")
        var counter = 2
        while FileManager.default.fileExists(atPath: url.path) {
            url = directory.appendingPathComponent("\(stem) \(counter).\(ext)")
            counter += 1
        }
        return url
    }

    static func resize(_ image: CGImage, width: Int) -> CGImage {
        let scale = CGFloat(width) / CGFloat(image.width)
        let height = max(1, Int(CGFloat(image.height) * scale))
        let colorSpace = CGColorSpace(name: CGColorSpace.sRGB)!
        let context = CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
            space: colorSpace, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        )!
        context.interpolationQuality = .high
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        return context.makeImage()!
    }
}
