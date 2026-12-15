import Foundation
import AVFoundation

public enum AudioOutputFormat: String, CaseIterable, Sendable {
    case m4a, wav, aiff, caf

    public init?(fileFormat: FileFormat) {
        switch fileFormat {
        case .m4a: self = .m4a
        case .wav: self = .wav
        case .aiff: self = .aiff
        case .caf: self = .caf
        default: return nil
        }
    }

    var avFileType: AVFileType {
        switch self {
        case .m4a: return .m4a
        case .wav: return .wav
        case .aiff: return .aiff
        case .caf: return .caf
        }
    }

    public var fileExtension: String { rawValue }
}

/// Local audio processing built on AVFoundation. Every operation writes a new file.
public enum AudioProcessingService {

    public static func convert(_ url: URL, to format: AudioOutputFormat) throws -> URL {
        if format == .m4a {
            let asset = AVURLAsset(url: url)
            let output = AVSupport.unique(url, ext: "m4a", suffix: "")
            return try AVSupport.export(asset, outputURL: output, preset: AVAssetExportPresetAppleM4A, fileType: .m4a)
        }
        // WAV / AIFF / CAF: decode to PCM and write via AVAudioFile.
        return try convertToPCM(url, format: format)
    }

    public static func compress(_ url: URL) throws -> URL {
        // Compression is approximated by transcoding to a compact M4A (AAC).
        return try convert(url, to: .m4a)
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
        let output = AVSupport.unique(url, ext: "m4a", suffix: "trimmed")
        return try AVSupport.export(asset, outputURL: output, preset: AVAssetExportPresetAppleM4A, fileType: .m4a, timeRange: range)
    }

    public static func split(_ url: URL, parts: Int) throws -> [URL] {
        let asset = AVURLAsset(url: url)
        let duration = CMTimeGetSeconds(asset.duration)
        guard duration > 0, parts > 1 else { throw ProcessingError.failed("Cannot split this audio") }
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
            guard let track = asset.tracks(withMediaType: .audio).first else {
                throw ProcessingError.failed("No audio track in \(url.lastPathComponent)")
            }
            let range = CMTimeRange(start: .zero, duration: asset.duration)
            let compTrack = composition.addMutableTrack(withMediaType: .audio, preferredTrackID: kCMPersistentTrackID_Invalid)!
            try compTrack.insertTimeRange(range, of: track, at: cursor)
            cursor = CMTimeAdd(cursor, asset.duration)
        }
        let output = AVSupport.unique(urls[0], ext: "m4a", suffix: "merged")
        return try AVSupport.export(composition, outputURL: output, preset: AVAssetExportPresetAppleM4A, fileType: .m4a)
    }

    public static func changeSpeed(_ url: URL, multiplier: Double) throws -> URL {
        guard multiplier > 0 else { throw ProcessingError.failed("Invalid speed") }
        let asset = AVURLAsset(url: url)
        guard let track = asset.tracks(withMediaType: .audio).first else {
            throw ProcessingError.failed("No audio track")
        }
        let composition = AVMutableComposition()
        let range = CMTimeRange(start: .zero, duration: asset.duration)
        let compTrack = composition.addMutableTrack(withMediaType: .audio, preferredTrackID: kCMPersistentTrackID_Invalid)!
        try compTrack.insertTimeRange(range, of: track, at: .zero)
        compTrack.scaleTimeRange(range, toDuration: CMTime(seconds: asset.duration.seconds / multiplier, preferredTimescale: 600))
        let output = AVSupport.unique(url, ext: "m4a", suffix: "\(multiplier)x")
        return try AVSupport.export(composition, outputURL: output, preset: AVAssetExportPresetAppleM4A, fileType: .m4a)
    }

    public static func extractFromVideo(_ url: URL) throws -> URL {
        let asset = AVURLAsset(url: url)
        let output = AVSupport.unique(url, ext: "m4a", suffix: "audio")
        return try AVSupport.export(asset, outputURL: output, preset: AVAssetExportPresetAppleM4A, fileType: .m4a)
    }

    // MARK: - PCM conversion (WAV / AIFF / CAF)

    private static func convertToPCM(_ url: URL, format: AudioOutputFormat) throws -> URL {
        let input = try AVAudioFile(forReading: url)
        let formatSettings: [String: Any] = [
            AVFormatIDKey: format == .wav || format == .aiff ? kAudioFormatLinearPCM : kAudioFormatLinearPCM,
            AVSampleRateKey: input.processingFormat.sampleRate,
            AVNumberOfChannelsKey: input.processingFormat.channelCount,
            AVLinearPCMBitDepthKey: 16,
            AVLinearPCMIsFloatKey: false,
            AVLinearPCMIsBigEndianKey: format == .aiff,
        ]
        let output = AVSupport.unique(url, ext: format.fileExtension, suffix: "")
        let outputFile = try AVAudioFile(forWriting: output, settings: formatSettings)
        guard let buffer = AVAudioPCMBuffer(pcmFormat: input.processingFormat, frameCapacity: 16384) else {
            throw ProcessingError.failed("Could not allocate audio buffer")
        }
        while input.framePosition < input.length {
            try input.read(into: buffer)
            try outputFile.write(from: buffer)
        }
        return output
    }
}
