import Foundation

/// Lightweight file logger used for development diagnostics. Writes to
/// `/tmp/quickcast.log` (best-effort; failures are ignored).
enum QCLog {
    private static let url = URL(fileURLWithPath: "/tmp/quickcast.log")

    static func log(_ message: String) {
        let formatter = ISO8601DateFormatter()
        let line = "[\(formatter.string(from: Date()))] \(message)\n"
        guard let data = line.data(using: .utf8) else { return }
        if let handle = try? FileHandle(forWritingTo: url) {
            _ = try? handle.seekToEnd()
            try? handle.write(contentsOf: data)
            try? handle.close()
        } else {
            try? data.write(to: url)
        }
    }
}
