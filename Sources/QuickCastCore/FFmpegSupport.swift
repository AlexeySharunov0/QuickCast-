import Foundation

/// Basic information about a media file reported by ffprobe.
public struct MediaProbe: Sendable {
    public let duration: Double
    public let videoCodec: String?
    public let audioCodec: String?
    public let width: Int?
    public let height: Int?
    public let bitRate: Int?
    public let audioSampleRate: Int?
    public let formatName: String?
}

/// Lets a progress HUD cancel the in-flight FFmpeg (or similar) process.
public enum ProcessingCancellation {
    private static let lock = NSLock()
    private static var cancelledFlag = false
    private static weak var runningProcess: Process?

    public static func begin() {
        lock.lock()
        cancelledFlag = false
        lock.unlock()
    }

    public static func cancel() {
        lock.lock()
        cancelledFlag = true
        let process = runningProcess
        lock.unlock()
        process?.terminate()
    }

    public static var isCancelled: Bool {
        lock.lock()
        defer { lock.unlock() }
        return cancelledFlag
    }

    public static func throwIfCancelled() throws {
        if isCancelled { throw ProcessingError.cancelled }
    }

    static func attach(_ process: Process) {
        lock.lock()
        runningProcess = process
        lock.unlock()
    }

    static func detach(_ process: Process) {
        lock.lock()
        if runningProcess === process { runningProcess = nil }
        lock.unlock()
    }
}

/// Shared discovery/run helpers for FFmpeg and friends. FFmpeg is optional: conversions
/// that need it are hidden when it is not installed.
public enum FFmpegSupport {

    public static func locate(_ name: String, extra: [String] = []) -> URL? {
        let fm = FileManager.default
        var candidates = extra
        if let path = ProcessInfo.processInfo.environment["PATH"] {
            for directory in path.split(separator: ":") {
                candidates.append("\(directory)/\(name)")
            }
        }
        for candidate in candidates where fm.isExecutableFile(atPath: candidate) {
            return URL(fileURLWithPath: candidate)
        }
        return nil
    }

    public static func ffmpeg() -> URL? {
        locate("ffmpeg", extra: ["/opt/homebrew/bin/ffmpeg", "/usr/local/bin/ffmpeg"])
    }

    public static func ffprobe() -> URL? {
        locate("ffprobe", extra: ["/opt/homebrew/bin/ffprobe", "/usr/local/bin/ffprobe"])
    }

    public static var isAvailable: Bool { ffmpeg() != nil }

    public struct RunResult: Sendable {
        public let status: Int32
        public let stdout: Data
        public let stderr: Data
        public var stderrText: String { String(data: stderr, encoding: .utf8) ?? "" }
        public var stdoutText: String { String(data: stdout, encoding: .utf8) ?? "" }
    }

    @discardableResult
    public static func run(_ executable: URL, arguments: [String], environment: [String: String]? = nil) throws -> RunResult {
        let process = Process()
        process.executableURL = executable
        process.arguments = arguments
        process.standardInput = FileHandle.nullDevice
        if let environment {
            var merged = ProcessInfo.processInfo.environment
            for (key, value) in environment { merged[key] = value }
            process.environment = merged
        }
        let outPipe = Pipe()
        let errPipe = Pipe()
        process.standardOutput = outPipe
        process.standardError = errPipe
        try ProcessingCancellation.throwIfCancelled()
        try process.run()
        ProcessingCancellation.attach(process)

        var outData = Data()
        var errData = Data()
        let group = DispatchGroup()
        group.enter()
        DispatchQueue.global(qos: .utility).async {
            outData = outPipe.fileHandleForReading.readDataToEndOfFile()
            group.leave()
        }
        group.enter()
        DispatchQueue.global(qos: .utility).async {
            errData = errPipe.fileHandleForReading.readDataToEndOfFile()
            group.leave()
        }
        process.waitUntilExit()
        ProcessingCancellation.detach(process)
        group.wait()
        if ProcessingCancellation.isCancelled {
            throw ProcessingError.cancelled
        }
        return RunResult(status: process.terminationStatus, stdout: outData, stderr: errData)
    }

    @discardableResult
    public static func runChecked(_ executable: URL, arguments: [String], environment: [String: String]? = nil) throws -> Data {
        let result = try run(executable, arguments: arguments, environment: environment)
        guard result.status == 0 else {
            let message = result.stderrText.trimmingCharacters(in: .whitespacesAndNewlines)
            let tail = message.count > 600 ? String(message.suffix(600)) : message
            throw ProcessingError.failed("\(executable.lastPathComponent) failed: \(tail.isEmpty ? "exit \(result.status)" : tail)")
        }
        return result.stdout
    }

    public static func probe(_ url: URL) throws -> MediaProbe {
        guard let probe = ffprobe() else {
            throw ProcessingError.failed("ffprobe is not installed. Install FFmpeg with: brew install ffmpeg")
        }
        let data = try runChecked(probe, arguments: [
            "-v", "error", "-print_format", "json", "-show_format", "-show_streams", url.path,
        ])
        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw ProcessingError.failed("Could not read media information for \(url.lastPathComponent)")
        }
        let format = json["format"] as? [String: Any] ?? [:]
        let streams = json["streams"] as? [[String: Any]] ?? []
        let video = streams.first { ($0["codec_type"] as? String) == "video" }
        let audio = streams.first { ($0["codec_type"] as? String) == "audio" }
        return MediaProbe(
            duration: Double(format["duration"] as? String ?? "") ?? 0,
            videoCodec: video?["codec_name"] as? String,
            audioCodec: audio?["codec_name"] as? String,
            width: video?["width"] as? Int,
            height: video?["height"] as? Int,
            bitRate: Int(format["bit_rate"] as? String ?? ""),
            audioSampleRate: Int(audio?["sample_rate"] as? String ?? ""),
            formatName: format["format_name"] as? String
        )
    }

    /// Converts any media file to a 16 kHz mono PCM WAV (what whisper.cpp expects).
    public static func convertToSpeechWAV(_ source: URL, output: URL) throws {
        guard let ffmpeg = ffmpeg() else {
            throw ProcessingError.failed("FFmpeg is not installed. Install it with: brew install ffmpeg")
        }
        try runChecked(ffmpeg, arguments: [
            "-nostdin", "-y", "-hide_banner", "-loglevel", "error",
            "-i", source.path,
            "-vn", "-ar", "16000", "-ac", "1", "-c:a", "pcm_s16le", output.path,
        ])
    }
}
