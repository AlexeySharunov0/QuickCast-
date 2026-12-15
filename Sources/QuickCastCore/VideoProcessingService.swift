import Foundation
import CoreGraphics
import ImageIO
import UniformTypeIdentifiers
import AVFoundation

public enum VideoOutputFormat: String, CaseIterable, Sendable {
    case mp4, mov

    public var fileExtension: String { rawValue }

    var avFileType: AVFileType {
        switch self {
        case .mp4: return .mp4
        case .mov: return .mov
        }
    }
}

public enum VideoQuality: String, CaseIterable, Sendable {
    case passthrough, low, medium, highest, hd1080, hd720, sd480

    var presetName: String {
        switch self {
        case .passthrough: return AVAssetExportPresetPassthrough
        case .low: return AVAssetExportPresetLowQuality
        case .medium: return AVAssetExportPresetMediumQuality
        case .highest: return AVAssetExportPresetHighestQuality
        case .hd1080: return AVAssetExportPreset1920x1080
        case .hd720: return AVAssetExportPreset1280x720
        case .sd480: return AVAssetExportPreset640x480
        }
    }
}

/// Local video processing built on AVFoundation. Every operation writes a new file.
public enum VideoProcessingService {

    public static func convert(_ url: URL, to format: VideoOutputFormat, quality: VideoQuality = .passthrough) throws -> URL {
        let asset = AVURLAsset(url: url)
        let output = AVSupport.unique(url, ext: format.fileExtension, suffix: "")
        return try AVSupport.export(asset, outputURL: output, preset: quality.presetName, fileType: format.avFileType)
    }

    public static func compress(_ url: URL, quality: VideoQuality = .medium) throws -> URL {
        let asset = AVURLAsset(url: url)
        let output = AVSupport.unique(url, ext: "mp4", suffix: "compressed")
        return try AVSupport.export(asset, outputURL: output, preset: quality.presetName, fileType: .mp4)
    }

    public static func changeResolution(_ url: URL, quality: VideoQuality) throws -> URL {
        let asset = AVURLAsset(url: url)
        let output = AVSupport.unique(url, ext: "mp4", suffix: quality.rawValue)
        return try AVSupport.export(asset, outputURL: output, preset: quality.presetName, fileType: .mp4)
    }

    public static func trim(_ url: URL, start: Double, end: Double) throws -> URL {
        let asset = AVURLAsset(url: url)
        let duration = CMTimeGetSeconds(asset.duration)
        let startSeconds = max(0, min(start, duration))
        let endSeconds = min(max(end, startSeconds), duration)
        guard endSeconds > startSeconds else { throw ProcessingError.failed("Invalid trim range") }
        let range = CMTimeRange(
            start: CMTime(seconds: startSeconds, preferredTimescale: 600),
            end: CMTime(seconds: endSeconds, preferredTimescale: 600)
        )
        let output = AVSupport.unique(url, ext: "mp4", suffix: "trimmed")
        return try AVSupport.export(asset, outputURL: output, preset: AVAssetExportPresetPassthrough, fileType: .mp4, timeRange: range)
    }

    public static func split(_ url: URL, parts: Int) throws -> [URL] {
        let asset = AVURLAsset(url: url)
        let duration = CMTimeGetSeconds(asset.duration)
        guard duration > 0, parts > 1 else { throw ProcessingError.failed("Cannot split this video") }
        let step = duration / Double(parts)
        var outputs: [URL] = []
        for index in 0..<parts {
            let start = Double(index) * step
            let end = index == parts - 1 ? duration : Double(index + 1) * step
            outputs.append(try trim(url, start: start, end: end))
        }
        return outputs
    }

    public static func merge(_ urls: [URL]) throws -> URL {
        guard urls.count >= 2 else { throw ProcessingError.failed("Merge needs at least two clips") }
        let composition = AVMutableComposition()
        var cursor = CMTime.zero
        for url in urls {
            let asset = AVURLAsset(url: url)
            guard let videoTrack = asset.tracks(withMediaType: .video).first else {
                throw ProcessingError.failed("No video track in \(url.lastPathComponent)")
            }
            let range = CMTimeRange(start: .zero, duration: asset.duration)
            let compVideo = composition.addMutableTrack(withMediaType: .video, preferredTrackID: kCMPersistentTrackID_Invalid)!
            try compVideo.insertTimeRange(range, of: videoTrack, at: cursor)
            if let audioTrack = asset.tracks(withMediaType: .audio).first {
                let compAudio = composition.addMutableTrack(withMediaType: .audio, preferredTrackID: kCMPersistentTrackID_Invalid)!
                try compAudio.insertTimeRange(range, of: audioTrack, at: cursor)
            }
            cursor = CMTimeAdd(cursor, asset.duration)
        }
        let output = AVSupport.unique(urls[0], ext: "mp4", suffix: "merged")
        return try AVSupport.export(composition, outputURL: output, preset: AVAssetExportPresetPassthrough, fileType: .mp4)
    }

    public static func changeSpeed(_ url: URL, multiplier: Double) throws -> URL {
        guard multiplier > 0 else { throw ProcessingError.failed("Invalid speed") }
        let asset = AVURLAsset(url: url)
        let composition = AVMutableComposition()
        guard let videoTrack = asset.tracks(withMediaType: .video).first else {
            throw ProcessingError.failed("No video track")
        }
        let range = CMTimeRange(start: .zero, duration: asset.duration)
        let scaledDuration = CMTime(seconds: asset.duration.seconds / multiplier, preferredTimescale: 600)
        let compVideo = composition.addMutableTrack(withMediaType: .video, preferredTrackID: kCMPersistentTrackID_Invalid)!
        try compVideo.insertTimeRange(range, of: videoTrack, at: .zero)
        compVideo.scaleTimeRange(range, toDuration: scaledDuration)
        if let audioTrack = asset.tracks(withMediaType: .audio).first {
            let compAudio = composition.addMutableTrack(withMediaType: .audio, preferredTrackID: kCMPersistentTrackID_Invalid)!
            try compAudio.insertTimeRange(range, of: audioTrack, at: .zero)
            compAudio.scaleTimeRange(range, toDuration: scaledDuration)
        }
        let output = AVSupport.unique(url, ext: "mp4", suffix: "\(multiplier)x")
        return try AVSupport.export(composition, outputURL: output, preset: AVAssetExportPresetPassthrough, fileType: .mp4)
    }

    public static func extractAudio(_ url: URL) throws -> URL {
        let asset = AVURLAsset(url: url)
        let output = AVSupport.unique(url, ext: "m4a", suffix: "audio")
        return try AVSupport.export(asset, outputURL: output, preset: AVAssetExportPresetAppleM4A, fileType: .m4a)
    }

    public static func removeAudio(_ url: URL) throws -> URL {
        let asset = AVURLAsset(url: url)
        guard let videoTrack = asset.tracks(withMediaType: .video).first else {
            throw ProcessingError.failed("No video track")
        }
        let composition = AVMutableComposition()
        let compVideo = composition.addMutableTrack(withMediaType: .video, preferredTrackID: kCMPersistentTrackID_Invalid)!
        try compVideo.insertTimeRange(CMTimeRange(start: .zero, duration: asset.duration), of: videoTrack, at: .zero)
        let output = AVSupport.unique(url, ext: "mp4", suffix: "muted")
        return try AVSupport.export(composition, outputURL: output, preset: AVAssetExportPresetPassthrough, fileType: .mp4)
    }

    public static func extractFrames(_ url: URL, count: Int = 1) throws -> [URL] {
        let asset = AVURLAsset(url: url)
        let generator = AVAssetImageGenerator(asset: asset)
        generator.appliesPreferredTrackTransform = true
        let duration = CMTimeGetSeconds(asset.duration)
        guard duration > 0 else { throw ProcessingError.failed("Empty video") }

        var times: [CMTime] = []
        if count <= 1 {
            times = [CMTime(seconds: duration / 2, preferredTimescale: 600)]
        } else {
            for index in 0..<count {
                times.append(CMTime(seconds: duration * Double(index) / Double(count), preferredTimescale: 600))
            }
        }

        var outputs: [URL] = []
        for (index, time) in times.enumerated() {
            let cgImage = try generator.copyCGImage(at: time, actualTime: nil)
            let output = AVSupport.unique(url, ext: "png", suffix: "frame\(index + 1)")
            guard let destination = CGImageDestinationCreateWithURL(output as CFURL, UTType.png.identifier as CFString, 1, nil) else {
                throw ProcessingError.failed("Could not create frame output")
            }
            CGImageDestinationAddImage(destination, cgImage, nil)
            guard CGImageDestinationFinalize(destination) else {
                throw ProcessingError.failed("Could not write frame")
            }
            outputs.append(output)
        }
        return outputs
    }

    public static func toGIF(_ url: URL, frameCount: Int = 12, width: Int = 480) throws -> URL {
        let asset = AVURLAsset(url: url)
        let generator = AVAssetImageGenerator(asset: asset)
        generator.appliesPreferredTrackTransform = true
        let duration = CMTimeGetSeconds(asset.duration)
        guard duration > 0 else { throw ProcessingError.failed("Empty video") }

        let output = AVSupport.unique(url, ext: "gif", suffix: "")
        guard let destination = CGImageDestinationCreateWithURL(output as CFURL, UTType.gif.identifier as CFString, frameCount, nil) else {
            throw ProcessingError.failed("Could not create GIF output")
        }
        let gifProperties = [kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFLoopCount: 0]] as CFDictionary
        CGImageDestinationSetProperties(destination, gifProperties)

        for index in 0..<frameCount {
            let time = CMTime(seconds: duration * Double(index) / Double(frameCount), preferredTimescale: 600)
            let cgImage = try generator.copyCGImage(at: time, actualTime: nil)
            let scaled = AVSupport.resize(cgImage, width: width)
            let frameProperties = [kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFDelayTime: max(0.05, duration / Double(frameCount))]] as CFDictionary
            CGImageDestinationAddImage(destination, scaled, frameProperties)
        }
        guard CGImageDestinationFinalize(destination) else {
            throw ProcessingError.failed("Could not write GIF")
        }
        return output
    }
}
