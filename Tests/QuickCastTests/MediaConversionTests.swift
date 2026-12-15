import XCTest
@testable import QuickCastCore

final class MediaConversionTests: XCTestCase {
    private var tempDir: URL!

    override func setUpWithError() throws {
        tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("QuickCastMediaTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: tempDir)
    }

    private func makeWAV() throws -> URL {
        guard let ffmpeg = FFmpegSupport.ffmpeg() else { throw XCTSkip("ffmpeg not installed") }
        let url = tempDir.appendingPathComponent("tone.wav")
        let result = try FFmpegSupport.run(ffmpeg, arguments: [
            "-nostdin", "-y", "-hide_banner", "-loglevel", "error",
            "-f", "lavfi", "-i", "sine=frequency=440:duration=1", "-c:a", "pcm_s16le", url.path,
        ])
        XCTAssertEqual(result.status, 0, result.stderrText)
        return url
    }

    private func makeVideo() throws -> URL {
        guard let ffmpeg = FFmpegSupport.ffmpeg() else { throw XCTSkip("ffmpeg not installed") }
        let url = tempDir.appendingPathComponent("clip.mp4")
        let result = try FFmpegSupport.run(ffmpeg, arguments: [
            "-nostdin", "-y", "-hide_banner", "-loglevel", "error",
            "-f", "lavfi", "-i", "testsrc=size=320x240:rate=15:duration=1",
            "-f", "lavfi", "-i", "sine=frequency=440:duration=1",
            "-c:v", "libx264", "-pix_fmt", "yuv420p", "-c:a", "aac", "-shortest", url.path,
        ])
        XCTAssertEqual(result.status, 0, result.stderrText)
        return url
    }

    func testFFmpegTargetsAreAdvertised() throws {
        try XCTSkipUnless(FFmpegSupport.isAvailable, "ffmpeg not installed")
        XCTAssertTrue(ConversionEngine.targets(from: .wav).contains(.mp3))
        XCTAssertTrue(ConversionEngine.targets(from: .wav).contains(.flac))
        XCTAssertTrue(ConversionEngine.targets(from: .wav).contains(.ogg))
        XCTAssertTrue(ConversionEngine.targets(from: .mp4).contains(.mkv))
        XCTAssertTrue(ConversionEngine.targets(from: .mp4).contains(.webm))
        XCTAssertTrue(ConversionEngine.targets(from: .mp4).contains(.avi))
        XCTAssertTrue(ConversionEngine.targets(from: .mp4).contains(.mp3))
        XCTAssertEqual(ConversionEngine.backend(from: .wav, to: .mp3), .ffmpeg)
        XCTAssertEqual(ConversionEngine.backend(from: .mp4, to: .webm), .ffmpeg)
    }

    func testAudioConversionsProduceRealCodecs() throws {
        try XCTSkipUnless(FFmpegSupport.isAvailable, "ffmpeg not installed")
        let wav = try makeWAV()
        let expectations: [(FileFormat, String)] = [
            (.mp3, "mp3"), (.m4a, "aac"), (.aac, "aac"), (.aiff, "pcm_s16be"),
            (.flac, "flac"), (.ogg, "vorbis"), (.opus, "opus"), (.caf, "pcm_s16le"), (.wma, "wmav2"),
        ]
        for (target, expectedCodec) in expectations {
            let output = try ConversionEngine.convert(wav, from: .wav, to: target)
            XCTAssertEqual(output.pathExtension.lowercased(), MediaConversionService.fileExtension(for: target))
            let probe = try FFmpegSupport.probe(output)
            XCTAssertEqual(probe.audioCodec, expectedCodec, "Wrong codec for .\(target.rawValue)")
            XCTAssertGreaterThan(probe.duration, 0.5, "Empty output for .\(target.rawValue)")
        }
    }

    func testAudioSettingsApply() throws {
        try XCTSkipUnless(FFmpegSupport.isAvailable, "ffmpeg not installed")
        let wav = try makeWAV()
        var settings = MediaConversionSettings.standard
        settings.audioBitrateKbps = 96
        settings.audioSampleRate = 44100
        let output = try MediaConversionService.convertAudio(wav, to: .m4a, settings: settings)
        let probe = try FFmpegSupport.probe(output)
        XCTAssertEqual(probe.audioSampleRate, 44100)
        if let bitRate = probe.bitRate {
            XCTAssertLessThan(bitRate, 190_000, "Bitrate setting not applied: \(bitRate)")
            XCTAssertGreaterThan(bitRate, 30_000)
        }
    }

    func testVideoConversionsTranscodeWithExpectedCodecs() throws {
        try XCTSkipUnless(FFmpegSupport.isAvailable, "ffmpeg not installed")
        let video = try makeVideo()
        let expectations: [(FileFormat, String)] = [
            (.mov, "h264"), (.mkv, "h264"), (.webm, "vp9"), (.avi, "mpeg4"), (.wmv, "wmv2"),
            (.m4v, "h264"), (.mpeg, "mpeg2video"), (.mpg, "mpeg2video"),
            (.threegp, "h264"), (.ts, "h264"), (.flv, "h264"),
        ]
        for (target, expectedCodec) in expectations {
            let output = try ConversionEngine.convert(video, from: .mp4, to: target)
            let probe = try FFmpegSupport.probe(output)
            XCTAssertEqual(probe.videoCodec, expectedCodec, "Wrong video codec for .\(target.rawValue)")
            XCTAssertNotNil(probe.audioCodec, "Audio missing for .\(target.rawValue)")
            XCTAssertGreaterThan(probe.duration, 0.5, "Empty output for .\(target.rawValue)")
        }
    }

    func testVideoSettingsResolutionAndBitrate() throws {
        try XCTSkipUnless(FFmpegSupport.isAvailable, "ffmpeg not installed")
        let video = try makeVideo()
        var settings = MediaConversionSettings.standard
        settings.videoMaxHeight = 120
        settings.videoBitrateKbps = 300
        settings.videoCodec = "h264"
        let output = try MediaConversionService.convertVideo(video, to: .mov, settings: settings)
        let probe = try FFmpegSupport.probe(output)
        XCTAssertEqual(probe.height, 120, "Resolution setting not applied")
        XCTAssertEqual(probe.videoCodec, "h264")
        if let bitRate = probe.bitRate {
            XCTAssertGreaterThan(bitRate, 0)
        }
    }

    func testVideoToGIFAndAudioExtraction() throws {
        try XCTSkipUnless(FFmpegSupport.isAvailable, "ffmpeg not installed")
        let video = try makeVideo()
        let gif = try ConversionEngine.convert(video, from: .mp4, to: .gif)
        let gifData = try Data(contentsOf: gif)
        let prefix = String(data: gifData.prefix(6), encoding: .ascii) ?? ""
        XCTAssertTrue(prefix.hasPrefix("GIF"), "Not a real GIF: \(prefix)")

        let mp3 = try ConversionEngine.convert(video, from: .mp4, to: .mp3)
        XCTAssertEqual(try FFmpegSupport.probe(mp3).audioCodec, "mp3")

        let m4a = try ConversionEngine.convert(video, from: .mp4, to: .m4a)
        XCTAssertEqual(try FFmpegSupport.probe(m4a).audioCodec, "aac")
    }

    func testFFmpegCompressTrimAndMuteWorkOnContainersAVFoundationRejects() throws {
        try XCTSkipUnless(FFmpegSupport.isAvailable, "ffmpeg not installed")
        guard let ffmpeg = FFmpegSupport.ffmpeg() else { throw XCTSkip("ffmpeg not installed") }
        let mkv = tempDir.appendingPathComponent("clip.mkv")
        let made = try FFmpegSupport.run(ffmpeg, arguments: [
            "-nostdin", "-y", "-hide_banner", "-loglevel", "error",
            "-f", "lavfi", "-i", "testsrc=size=160x120:rate=10:duration=1",
            "-f", "lavfi", "-i", "sine=frequency=440:duration=1",
            "-c:v", "libx264", "-pix_fmt", "yuv420p", "-c:a", "aac", "-shortest", mkv.path,
        ])
        XCTAssertEqual(made.status, 0, made.stderrText)

        let compressed = try VideoProcessingService.compress(mkv)
        XCTAssertTrue(FileManager.default.fileExists(atPath: compressed.path))
        XCTAssertGreaterThan((try FFmpegSupport.probe(compressed)).duration, 0.3)

        let trimmed = try VideoProcessingService.trim(mkv, start: 0, end: 0.4)
        XCTAssertGreaterThan((try FFmpegSupport.probe(trimmed)).duration, 0.2)

        let muted = try VideoProcessingService.removeAudio(mkv)
        XCTAssertNil((try FFmpegSupport.probe(muted)).audioCodec)

        let wav = try makeWAV()
        let smaller = try AudioProcessingService.compress(wav)
        XCTAssertTrue(FileManager.default.fileExists(atPath: smaller.path))
    }
}
