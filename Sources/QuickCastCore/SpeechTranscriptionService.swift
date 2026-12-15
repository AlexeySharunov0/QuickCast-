import Foundation
import AVFoundation
import CoreGraphics

/// Local speech transcription using whisper.cpp (the `whisper-cli` binary from the
/// `whisper-cpp` Homebrew formula) and a GGML model stored in Application Support.
public enum SpeechTranscriptionService {

    public static let modelFileName = "ggml-base.bin"
    public static let modelDownloadURL = "https://huggingface.co/ggerganov/whisper.cpp/resolve/main/ggml-base.bin"

    // MARK: - Discovery

    public static func whisperCLI() -> URL? {
        FFmpegSupport.locate("whisper-cli", extra: ["/opt/homebrew/bin/whisper-cli", "/usr/local/bin/whisper-cli"])
    }

    public static var isAvailable: Bool { whisperCLI() != nil }

    public static func modelsDirectory() -> URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support")
        return base.appendingPathComponent("QuickCast/Models", isDirectory: true)
    }

    public static func modelURL() -> URL {
        if let override = ProcessInfo.processInfo.environment["QUICKCAST_WHISPER_MODEL"], !override.isEmpty {
            return URL(fileURLWithPath: override)
        }
        return modelsDirectory().appendingPathComponent(modelFileName)
    }

    public static var isReady: Bool {
        isAvailable && FileManager.default.fileExists(atPath: modelURL().path)
    }

    /// Downloads the model on first use (the model is a free, openly distributed GGML file).
    @discardableResult
    public static func ensureModel() throws -> URL {
        let url = modelURL()
        if FileManager.default.fileExists(atPath: url.path) { return url }
        guard let curl = FFmpegSupport.locate("curl", extra: ["/usr/bin/curl"]) else {
            throw ProcessingError.failed("curl is required to download the speech model.")
        }
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let result = try FFmpegSupport.run(curl, arguments: [
            "-L", "--fail", "--retry", "2", "--max-time", "1800", "-o", url.path, modelDownloadURL,
        ])
        guard result.status == 0, FileManager.default.fileExists(atPath: url.path) else {
            throw ProcessingError.failed(
                "Could not download the local speech model. Check your connection or place \(modelFileName) in \(modelsDirectory().path)."
            )
        }
        return url
    }

    // MARK: - Transcription

    /// Transcribes audio or video locally. `language` is "auto" or a whisper language code
    /// such as "en", "ru", "de".
    public static func transcribe(_ media: URL, language: String = "auto") throws -> String {
        guard let cli = whisperCLI() else {
            throw ProcessingError.failed("Local speech transcription requires whisper.cpp. Install it with: brew install whisper-cpp")
        }
        guard FFmpegSupport.ffmpeg() != nil else {
            throw ProcessingError.failed("Speech transcription needs FFmpeg to decode media. Install it with: brew install ffmpeg")
        }
        let model = try ensureModel()
        let temp = FileManager.default.temporaryDirectory
            .appendingPathComponent("QuickCast-Whisper-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: temp, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: temp) }

        let wav = temp.appendingPathComponent("audio.wav")
        try FFmpegSupport.convertToSpeechWAV(media, output: wav)

        let prefix = temp.appendingPathComponent("transcript")
        var arguments = ["-m", model.path, "-f", wav.path, "-otxt", "-of", prefix.path, "-np"]
        let normalized = language.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if !normalized.isEmpty && normalized != "auto" {
            arguments += ["-l", normalized]
        } else {
            arguments += ["-l", "auto"]
        }
        let result = try FFmpegSupport.run(cli, arguments: arguments)
        if result.status != 0 {
            let message = result.stderrText.trimmingCharacters(in: .whitespacesAndNewlines)
            throw ProcessingError.failed("Speech transcription failed: \(message.isEmpty ? "exit \(result.status)" : message)")
        }
        let txt = prefix.appendingPathExtension("txt")
        guard let content = try? String(contentsOf: txt, encoding: .utf8) else {
            throw ProcessingError.failed("Speech transcription produced no output for \(media.lastPathComponent).")
        }
        let text = content.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else {
            throw ProcessingError.failed("No speech was recognized in \(media.lastPathComponent).")
        }
        return text
    }

    // MARK: - Video frame OCR

    /// Samples a few frames of a video and OCRs any visible text.
    public static func onScreenText(in video: URL) -> String {
        let asset = AVURLAsset(url: video)
        let duration = CMTimeGetSeconds(asset.duration)
        guard duration.isFinite, duration > 0 else { return "" }
        let generator = AVAssetImageGenerator(asset: asset)
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = CGSize(width: 1920, height: 1920)
        var lines: [String] = []
        for fraction in [0.1, 0.35, 0.6, 0.85] {
            let time = CMTime(seconds: duration * fraction, preferredTimescale: 600)
            guard let image = try? generator.copyCGImage(at: time, actualTime: nil) else { continue }
            guard let text = try? OCRService.recognize(cgImage: image) else { continue }
            let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty && !lines.contains(trimmed) { lines.append(trimmed) }
        }
        return lines.joined(separator: "\n")
    }
}
