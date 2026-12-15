import Foundation

/// User-configurable media conversion options, persisted in ``SettingsStore`` and shown
/// in Settings → Media Conversion.
public struct MediaConversionSettings: Sendable, Equatable {
    public var videoCodec: String      // auto | h264 | hevc | vp9
    public var videoBitrateKbps: Int   // 0 = quality based
    public var videoMaxHeight: Int     // 0 = original resolution
    public var audioCodec: String      // auto | aac | mp3 | opus | vorbis | flac | pcm
    public var audioBitrateKbps: Int   // for lossy codecs
    public var audioSampleRate: Int    // 0 = original

    public init(videoCodec: String = "auto", videoBitrateKbps: Int = 0, videoMaxHeight: Int = 0,
                audioCodec: String = "auto", audioBitrateKbps: Int = 192, audioSampleRate: Int = 0) {
        self.videoCodec = videoCodec
        self.videoBitrateKbps = videoBitrateKbps
        self.videoMaxHeight = videoMaxHeight
        self.audioCodec = audioCodec
        self.audioBitrateKbps = audioBitrateKbps
        self.audioSampleRate = audioSampleRate
    }

    public static let standard = MediaConversionSettings()
}

/// Real transcoding with FFmpeg. Audio conversions support MP3, M4A/AAC, WAV, AIFF, CAF,
/// FLAC, OGG/Vorbis, Opus and WMA; video conversions support MP4, MOV, MKV, WebM, AVI,
/// WMV, M4V, MPEG, 3GP, TS and FLV, plus GIF and audio extraction. Codec/bitrate/sample
/// rate/resolution come from ``MediaConversionSettings``.
public enum MediaConversionService {

    public static let audioTargets: [FileFormat] = [.mp3, .m4a, .aac, .wav, .aiff, .flac, .ogg, .opus, .caf, .wma]
    public static let videoTargets: [FileFormat] = [.mp4, .mov, .mkv, .webm, .avi, .wmv, .m4v, .mpeg, .threegp, .ts, .flv]

    public static var isAvailable: Bool { FFmpegSupport.isAvailable }

    public static func fileExtension(for format: FileFormat) -> String {
        switch format {
        case .threegp: return "3gp"
        case .jpeg: return "jpg"
        case .sevenZip: return "7z"
        default: return format.rawValue
        }
    }

    // MARK: - Audio

    public static func convertAudio(_ url: URL, to target: FileFormat, settings: MediaConversionSettings) throws -> URL {
        guard let ffmpeg = FFmpegSupport.ffmpeg() else {
            throw ProcessingError.failed("FFmpeg is required for \(target.displayName) conversion. Install it with: brew install ffmpeg")
        }
        let output = OutputLocation.uniqueFile(for: url, ext: fileExtension(for: target))
        var arguments = baseArguments(input: url)
        arguments += ["-vn", "-map", "0:a:0?", "-map_metadata", "0"]
        let codec = audioEncoder(for: target, requested: settings.audioCodec)
        arguments += ["-c:a", codec]
        let lossless = codec.hasPrefix("pcm") || codec == "flac"
        if !lossless {
            arguments += ["-b:a", "\(max(32, settings.audioBitrateKbps))k"]
        }
        if settings.audioSampleRate > 0 {
            arguments += ["-ar", "\(settings.audioSampleRate)"]
        }
        arguments += [output.path]
        try FFmpegSupport.runChecked(ffmpeg, arguments: arguments)
        return output
    }

    /// Audio for video containers: honors requested codecs where the container allows them.
    static func audioEncoder(for target: FileFormat, requested: String) -> String {
        let requested = requested.lowercased()
        switch target {
        case .mp3: return "libmp3lame"
        case .m4a, .aac: return "aac"
        case .wav, .caf: return "pcm_s16le"
        case .aiff: return "pcm_s16be"
        case .flac: return "flac"
        case .wma: return "wmav2"
        case .ogg:
            return requested == "opus" ? "libopus" : "libvorbis"
        case .opus: return "libopus"
        default: return "aac"
        }
    }

    static func audioEncoderForVideo(_ target: FileFormat, requested: String) -> String {
        let requested = requested.lowercased()
        switch target {
        case .webm:
            return requested == "vorbis" ? "libvorbis" : "libopus"
        case .wmv:
            return "wmav2"
        case .mpeg, .mpg:
            return "mp2"
        case .mp4, .mov, .m4v, .ts, .flv, .threegp, .avi, .mkv:
            switch requested {
            case "mp3":
                return target == .mkv || target == .mp4 || target == .mov || target == .avi || target == .ts || target == .flv ? "libmp3lame" : "aac"
            case "opus":
                return target == .mkv ? "libopus" : "aac"
            case "flac":
                return target == .mkv ? "flac" : "aac"
            case "pcm":
                return target == .mkv || target == .mov ? "pcm_s16le" : "aac"
            default:
                return "aac"
            }
        default:
            return "aac"
        }
    }

    // MARK: - Video

    public static func convertVideo(_ url: URL, to target: FileFormat, settings: MediaConversionSettings) throws -> URL {
        guard let ffmpeg = FFmpegSupport.ffmpeg() else {
            throw ProcessingError.failed("FFmpeg is required for \(target.displayName) conversion. Install it with: brew install ffmpeg")
        }
        let output = OutputLocation.uniqueFile(for: url, ext: fileExtension(for: target))
        var arguments = baseArguments(input: url)
        arguments += ["-map", "0:v:0?", "-map", "0:a:0?", "-map_metadata", "0"]

        let codec = videoEncoder(for: target, requested: settings.videoCodec)
        arguments += ["-c:v", codec]
        if let filter = scaleFilter(for: url, maxHeight: settings.videoMaxHeight) {
            arguments += ["-vf", filter]
        }
        if settings.videoBitrateKbps > 0 {
            arguments += ["-b:v", "\(settings.videoBitrateKbps)k"]
        } else {
            switch codec {
            case "libx264", "libx265": arguments += ["-crf", "20"]
            case "libvpx-vp9": arguments += ["-crf", "32", "-b:v", "0"]
            default: break
            }
        }
        if codec == "libx264" || codec == "libx265" || codec == "libvpx-vp9" {
            arguments += ["-pix_fmt", "yuv420p"]
        }

        let audioCodec = audioEncoderForVideo(target, requested: settings.audioCodec)
        arguments += ["-c:a", audioCodec]
        let losslessAudio = audioCodec.hasPrefix("pcm") || audioCodec == "flac"
        if !losslessAudio {
            arguments += ["-b:a", "\(max(32, settings.audioBitrateKbps))k"]
        }
        if settings.audioSampleRate > 0 {
            arguments += ["-ar", "\(settings.audioSampleRate)"]
        }
        if target == .mp4 || target == .mov || target == .m4v {
            arguments += ["-movflags", "+faststart"]
        }
        arguments += [output.path]
        try FFmpegSupport.runChecked(ffmpeg, arguments: arguments)
        return output
    }

    static func videoEncoder(for target: FileFormat, requested: String) -> String {
        let requested = requested.lowercased()
        switch target {
        case .webm: return "libvpx-vp9"
        case .wmv: return "wmv2"
        case .mpeg, .mpg: return "mpeg2video"
        case .avi: return requested == "h264" || requested == "hevc" ? "libx264" : "mpeg4"
        default:
            switch requested {
            case "hevc": return "libx265"
            case "vp9": return target == .mkv ? "libvpx-vp9" : "libx264"
            case "h264": return "libx264"
            default: return "libx264"
            }
        }
    }

    public static func videoToGIF(_ url: URL, settings: MediaConversionSettings) throws -> URL {
        guard let ffmpeg = FFmpegSupport.ffmpeg() else {
            throw ProcessingError.failed("FFmpeg is required for GIF creation. Install it with: brew install ffmpeg")
        }
        let output = OutputLocation.uniqueFile(for: url, ext: "gif")
        let probe = try? FFmpegSupport.probe(url)
        let width = min(probe?.width ?? 480, 480)
        let filter = "fps=12,scale=\(max(2, width)):-1:flags=lanczos,split[s0][s1];[s0]palettegen[p];[s1][p]paletteuse"
        let arguments = baseArguments(input: url) + [
            "-an", "-vf", filter, "-loop", "0", output.path,
        ]
        try FFmpegSupport.runChecked(ffmpeg, arguments: arguments)
        return output
    }

    // MARK: - Images (FFmpeg fallback for encoders ImageIO lacks, e.g. WebP)

    public static func canEncodeImage(_ format: OutputImageFormat) -> Bool {
        guard FFmpegSupport.isAvailable else { return false }
        return [.webp, .jpeg, .png, .gif, .tiff, .bmp].contains(format)
    }

    public static func convertImage(_ url: URL, to format: OutputImageFormat) throws -> URL {
        guard let ffmpeg = FFmpegSupport.ffmpeg() else {
            throw ProcessingError.failed("FFmpeg is required to write \(format.rawValue). Install it with: brew install ffmpeg")
        }
        let output = OutputLocation.uniqueFile(for: url, ext: format.fileExtension)
        var arguments = baseArguments(input: url)
        switch format {
        case .webp:
            arguments += ["-c:v", "libwebp", "-quality", "90", "-frames:v", "1"]
        case .jpeg:
            arguments += ["-q:v", "2", "-frames:v", "1"]
        case .png, .gif, .tiff, .bmp:
            arguments += ["-frames:v", "1"]
        case .heic:
            throw ProcessingError.unsupported("HEIC encoding is handled by ImageIO.")
        }
        arguments += [output.path]
        try FFmpegSupport.runChecked(ffmpeg, arguments: arguments)
        return output
    }

    // MARK: - Compress / trim / speed / mute / frames (FFmpeg)

    public static func compressVideo(_ url: URL, settings: MediaConversionSettings, quality: Double = 0.55) throws -> URL {
        guard let ffmpeg = FFmpegSupport.ffmpeg() else {
            throw ProcessingError.failed("FFmpeg is required to compress this video. Install it with: brew install ffmpeg")
        }
        let output = OutputLocation.uniqueFile(for: url, ext: "mp4", suffix: "compressed")
        let crf = Int((18.0 + (1.0 - min(max(quality, 0.1), 1.0)) * 14.0).rounded())
        var arguments = baseArguments(input: url)
        arguments += ["-map", "0:v:0?", "-map", "0:a:0?", "-c:v", "libx264", "-crf", "\(crf)", "-pix_fmt", "yuv420p", "-c:a", "aac", "-b:a", "128k", "-movflags", "+faststart"]
        if let filter = scaleFilter(for: url, maxHeight: settings.videoMaxHeight) {
            arguments += ["-vf", filter]
        }
        arguments += [output.path]
        try FFmpegSupport.runChecked(ffmpeg, arguments: arguments)
        return output
    }

    public static func trimVideo(_ url: URL, start: Double, end: Double) throws -> URL {
        guard let ffmpeg = FFmpegSupport.ffmpeg() else {
            throw ProcessingError.failed("FFmpeg is required to trim this video. Install it with: brew install ffmpeg")
        }
        guard end > start else { throw ProcessingError.failed("Invalid trim range") }
        let ext = url.pathExtension.isEmpty ? "mp4" : url.pathExtension.lowercased()
        let output = OutputLocation.uniqueFile(for: url, ext: ext, suffix: "trimmed")
        let arguments = baseArguments(input: url) + [
            "-ss", String(format: "%.3f", start),
            "-to", String(format: "%.3f", end),
            "-map", "0", "-c", "copy",
            output.path,
        ]
        do {
            try FFmpegSupport.runChecked(ffmpeg, arguments: arguments)
            return output
        } catch {
            try? FileManager.default.removeItem(at: output)
            var fallback = baseArguments(input: url)
            fallback += [
                "-ss", String(format: "%.3f", start),
                "-to", String(format: "%.3f", end),
                "-c:v", "libx264", "-pix_fmt", "yuv420p", "-c:a", "aac",
                output.path,
            ]
            try FFmpegSupport.runChecked(ffmpeg, arguments: fallback)
            return output
        }
    }

    public static func changeVideoSpeed(_ url: URL, multiplier: Double) throws -> URL {
        guard multiplier > 0 else { throw ProcessingError.failed("Invalid speed") }
        guard let ffmpeg = FFmpegSupport.ffmpeg() else {
            throw ProcessingError.failed("FFmpeg is required to change video speed. Install it with: brew install ffmpeg")
        }
        let output = OutputLocation.uniqueFile(for: url, ext: "mp4", suffix: "\(formatSpeed(multiplier))x")
        let videoFilter = "setpts=\(1.0 / multiplier)*PTS"
        let audioFilter = atempoFilter(multiplier)
        var arguments = baseArguments(input: url)
        arguments += ["-filter_complex", "[0:v]\(videoFilter)[v];[0:a]\(audioFilter)[a]", "-map", "[v]", "-map", "[a]",
                      "-c:v", "libx264", "-pix_fmt", "yuv420p", "-c:a", "aac", output.path]
        do {
            try FFmpegSupport.runChecked(ffmpeg, arguments: arguments)
            return output
        } catch {
            try? FileManager.default.removeItem(at: output)
            var videoOnly = baseArguments(input: url)
            videoOnly += ["-an", "-filter:v", videoFilter, "-c:v", "libx264", "-pix_fmt", "yuv420p", output.path]
            try FFmpegSupport.runChecked(ffmpeg, arguments: videoOnly)
            return output
        }
    }

    public static func removeAudio(_ url: URL) throws -> URL {
        guard let ffmpeg = FFmpegSupport.ffmpeg() else {
            throw ProcessingError.failed("FFmpeg is required to remove audio. Install it with: brew install ffmpeg")
        }
        let ext = url.pathExtension.isEmpty ? "mp4" : url.pathExtension.lowercased()
        let output = OutputLocation.uniqueFile(for: url, ext: ext, suffix: "muted")
        var arguments = baseArguments(input: url)
        arguments += ["-map", "0:v:0", "-an", "-c:v", "copy", output.path]
        do {
            try FFmpegSupport.runChecked(ffmpeg, arguments: arguments)
            return output
        } catch {
            try? FileManager.default.removeItem(at: output)
            var fallback = baseArguments(input: url)
            fallback += ["-map", "0:v:0", "-an", "-c:v", "libx264", "-pix_fmt", "yuv420p", output.path]
            try FFmpegSupport.runChecked(ffmpeg, arguments: fallback)
            return output
        }
    }

    public static func extractFrames(_ url: URL, count: Int) throws -> [URL] {
        guard let ffmpeg = FFmpegSupport.ffmpeg() else {
            throw ProcessingError.failed("FFmpeg is required to extract frames. Install it with: brew install ffmpeg")
        }
        let probe = try FFmpegSupport.probe(url)
        let duration = max(probe.duration, 0.1)
        let n = max(1, count)
        var outputs: [URL] = []
        for index in 0..<n {
            try ProcessingCancellation.throwIfCancelled()
            let time = n == 1 ? duration / 2 : duration * Double(index) / Double(n)
            let output = OutputLocation.uniqueFile(for: url, ext: "png", suffix: "frame\(index + 1)")
            let arguments = [
                "-nostdin", "-y", "-hide_banner", "-loglevel", "error",
                "-ss", String(format: "%.3f", time), "-i", url.path,
                "-frames:v", "1", output.path,
            ]
            try FFmpegSupport.runChecked(ffmpeg, arguments: arguments)
            outputs.append(output)
        }
        return outputs
    }

    public static func compressAudio(_ url: URL, settings: MediaConversionSettings) throws -> URL {
        var compact = settings
        if compact.audioBitrateKbps == 0 || compact.audioBitrateKbps > 96 {
            compact.audioBitrateKbps = 96
        }
        let source = FileTypeDetector.specificFormat(of: url)
        let target: FileFormat
        switch source {
        case .wav, .aiff, .caf, .flac:
            target = .m4a
        case .wma, .ogg, .opus:
            target = .mp3
        default:
            target = source == .unknown ? .m4a : source
        }
        let converted = try convertAudio(url, to: target, settings: compact)
        if converted.lastPathComponent.contains("compressed") { return converted }
        let renamed = OutputLocation.uniqueFile(for: url, ext: fileExtension(for: target), suffix: "compressed")
        if converted.path != renamed.path {
            try? FileManager.default.moveItem(at: converted, to: renamed)
            return FileManager.default.fileExists(atPath: renamed.path) ? renamed : converted
        }
        return converted
    }

    public static func trimAudio(_ url: URL, start: Double, end: Double, settings: MediaConversionSettings) throws -> URL {
        guard let ffmpeg = FFmpegSupport.ffmpeg() else {
            throw ProcessingError.failed("FFmpeg is required to trim audio. Install it with: brew install ffmpeg")
        }
        guard end > start else { throw ProcessingError.failed("Invalid trim range") }
        let source = FileTypeDetector.specificFormat(of: url)
        let target = FileFormatRegistry.category(source) == .audio ? source : .m4a
        let output = OutputLocation.uniqueFile(for: url, ext: fileExtension(for: target), suffix: "trimmed")
        var arguments = baseArguments(input: url)
        arguments += ["-ss", String(format: "%.3f", start), "-to", String(format: "%.3f", end), "-vn"]
        let codec = audioEncoder(for: target, requested: settings.audioCodec)
        arguments += ["-c:a", codec]
        if !(codec.hasPrefix("pcm") || codec == "flac") {
            arguments += ["-b:a", "\(max(32, settings.audioBitrateKbps))k"]
        }
        arguments += [output.path]
        try FFmpegSupport.runChecked(ffmpeg, arguments: arguments)
        return output
    }

    public static func changeAudioSpeed(_ url: URL, multiplier: Double, settings: MediaConversionSettings) throws -> URL {
        guard multiplier > 0 else { throw ProcessingError.failed("Invalid speed") }
        guard let ffmpeg = FFmpegSupport.ffmpeg() else {
            throw ProcessingError.failed("FFmpeg is required to change audio speed. Install it with: brew install ffmpeg")
        }
        let source = FileTypeDetector.specificFormat(of: url)
        let target = FileFormatRegistry.category(source) == .audio ? source : .m4a
        let output = OutputLocation.uniqueFile(for: url, ext: fileExtension(for: target), suffix: "\(formatSpeed(multiplier))x")
        var arguments = baseArguments(input: url)
        arguments += ["-vn", "-filter:a", atempoFilter(multiplier)]
        let codec = audioEncoder(for: target, requested: settings.audioCodec)
        arguments += ["-c:a", codec]
        if !(codec.hasPrefix("pcm") || codec == "flac") {
            arguments += ["-b:a", "\(max(32, settings.audioBitrateKbps))k"]
        }
        arguments += [output.path]
        try FFmpegSupport.runChecked(ffmpeg, arguments: arguments)
        return output
    }

    private static func atempoFilter(_ multiplier: Double) -> String {
        var remaining = multiplier
        var parts: [String] = []
        while remaining > 2.0 + 1e-6 {
            parts.append("atempo=2.0")
            remaining /= 2.0
        }
        while remaining < 0.5 - 1e-6 {
            parts.append("atempo=0.5")
            remaining /= 0.5
        }
        parts.append(String(format: "atempo=%.4f", remaining))
        return parts.joined(separator: ",")
    }

    private static func formatSpeed(_ multiplier: Double) -> String {
        String(format: "%g", multiplier)
    }

    // MARK: - Helpers

    private static func baseArguments(input: URL) -> [String] {
        ["-nostdin", "-y", "-hide_banner", "-loglevel", "error", "-i", input.path]
    }

    private static func scaleFilter(for url: URL, maxHeight: Int) -> String? {
        guard maxHeight > 0 else { return nil }
        guard let probe = try? FFmpegSupport.probe(url), let width = probe.width, let height = probe.height, height > maxHeight else {
            return nil
        }
        let scale = Double(maxHeight) / Double(height)
        let targetHeight = max(2, (maxHeight / 2) * 2)
        let targetWidth = max(2, (Int((Double(width) * scale).rounded()) / 2) * 2)
        return "scale=\(targetWidth):\(targetHeight)"
    }
}
