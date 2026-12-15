import Foundation

/// Resolves where converted files are written. By default that is next to the source;
/// Settings can point every output at a chosen folder.
public enum OutputLocation {

    public static func directory(for source: URL) -> URL {
        let path = SettingsStore.shared.outputFolderPath.trimmingCharacters(in: .whitespacesAndNewlines)
        if !path.isEmpty {
            var isDir: ObjCBool = false
            if FileManager.default.fileExists(atPath: path, isDirectory: &isDir), isDir.boolValue {
                return URL(fileURLWithPath: path, isDirectory: true)
            }
        }
        return source.deletingLastPathComponent()
    }

    public static func uniqueFile(for source: URL, ext: String, suffix: String = "", directory: URL? = nil) -> URL {
        let dir = directory ?? Self.directory(for: source)
        let base = source.deletingPathExtension().lastPathComponent
        let stem = suffix.isEmpty ? base : "\(base) \(suffix)"
        return uniqueFile(base: stem, ext: ext, directory: dir)
    }

    public static func uniqueFile(base: String, ext: String, directory: URL) -> URL {
        var url = directory.appendingPathComponent("\(base).\(ext)")
        var counter = 2
        while FileManager.default.fileExists(atPath: url.path) {
            url = directory.appendingPathComponent("\(base) \(counter).\(ext)")
            counter += 1
        }
        return url
    }
}
