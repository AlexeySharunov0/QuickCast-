import Foundation

public enum OrganizeCriterion: String, CaseIterable, Sendable {
    case type, date, fileExtension

    public var displayName: String {
        switch self {
        case .type: return "File Type"
        case .date: return "Date"
        case .fileExtension: return "Extension"
        }
    }
}

/// Local file operations. All destructive operations move or copy to a new location and
/// never silently delete originals.
public enum FileOperationsService {

    public static func move(_ urls: [URL], toDirectory directory: URL) throws -> [URL] {
        try ensureDirectory(directory)
        return try urls.map { url in
            let destination = uniqueDestination(directory, name: url.lastPathComponent)
            try FileManager.default.moveItem(at: url, to: destination)
            return destination
        }
    }

    public static func copy(_ urls: [URL], toDirectory directory: URL) throws -> [URL] {
        try ensureDirectory(directory)
        return try urls.map { url in
            let destination = uniqueDestination(directory, name: url.lastPathComponent)
            try FileManager.default.copyItem(at: url, to: destination)
            return destination
        }
    }

    public static func rename(_ url: URL, to newName: String) throws -> URL {
        let directory = url.deletingLastPathComponent()
        let destination = directory.appendingPathComponent(newName)
        guard destination != url else { return url }
        if FileManager.default.fileExists(atPath: destination.path) {
            throw ProcessingError.failed("A file named \"\(newName)\" already exists")
        }
        try FileManager.default.moveItem(at: url, to: destination)
        return destination
    }

    public static func duplicate(_ urls: [URL]) throws -> [URL] {
        return try urls.map { url in
            let directory = url.deletingLastPathComponent()
            let ext = url.pathExtension
            let base = url.deletingPathExtension().lastPathComponent
            var name = ext.isEmpty ? "\(base) copy" : "\(base) copy.\(ext)"
            var destination = directory.appendingPathComponent(name)
            var counter = 2
            while FileManager.default.fileExists(atPath: destination.path) {
                name = ext.isEmpty ? "\(base) copy \(counter)" : "\(base) copy \(counter).\(ext)"
                destination = directory.appendingPathComponent(name)
                counter += 1
            }
            try FileManager.default.copyItem(at: url, to: destination)
            return destination
        }
    }

    // MARK: - Archives

    /// Creates a ZIP archive of the given items using the system `ditto` tool.
    public static func zip(_ urls: [URL], archiveName: String? = nil) throws -> URL {
        guard !urls.isEmpty else { throw ProcessingError.noInput }
        let directory = urls[0].deletingLastPathComponent()
        let base = archiveName ?? (urls.count == 1
            ? urls[0].deletingPathExtension().lastPathComponent
            : "Archive")
        let output = uniqueDestination(directory, name: "\(base).zip")

        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
        process.arguments = ["-c", "-k", "--sequesterRsrc"] + urls.map(\.path) + [output.path]
        try process.run()
        process.waitUntilExit()
        guard process.terminationStatus == 0 else {
            throw ProcessingError.failed("Could not create archive")
        }
        return output
    }

    /// Extracts a ZIP archive into a new folder next to it.
    public static func unzip(_ url: URL) throws -> URL {
        let directory = url.deletingLastPathComponent()
        let base = url.deletingPathExtension().lastPathComponent
        var destination = directory.appendingPathComponent(base, isDirectory: true)
        var counter = 2
        while FileManager.default.fileExists(atPath: destination.path) {
            destination = directory.appendingPathComponent("\(base) \(counter)", isDirectory: true)
            counter += 1
        }
        try FileManager.default.createDirectory(at: destination, withIntermediateDirectories: true)

        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
        process.arguments = ["-x", "-k", url.path, destination.path]
        try process.run()
        process.waitUntilExit()
        guard process.terminationStatus == 0 else {
            throw ProcessingError.failed("Could not extract archive")
        }
        return destination
    }

    // MARK: - Organization

    /// Moves files into subfolders based on a criterion, returning the new locations.
    /// The caller can preview this by calling `planOrganize` first.
    public static func organize(_ urls: [URL], into directory: URL, by criterion: OrganizeCriterion) throws -> [URL] {
        try ensureDirectory(directory)
        return try urls.map { url in
            let category = categoryName(for: url, criterion: criterion)
            let subdirectory = directory.appendingPathComponent(category, isDirectory: true)
            try ensureDirectory(subdirectory)
            let destination = uniqueDestination(subdirectory, name: url.lastPathComponent)
            try FileManager.default.moveItem(at: url, to: destination)
            return destination
        }
    }

    /// Returns a preview mapping of source → planned destination without moving anything.
    public static func planOrganize(_ urls: [URL], into directory: URL, by criterion: OrganizeCriterion) -> [URL: URL] {
        var result: [URL: URL] = [:]
        for url in urls {
            let category = categoryName(for: url, criterion: criterion)
            let subdirectory = directory.appendingPathComponent(category, isDirectory: true)
            let destination = uniqueDestination(subdirectory, name: url.lastPathComponent)
            result[url] = destination
        }
        return result
    }

    static func categoryName(for url: URL, criterion: OrganizeCriterion) -> String {
        switch criterion {
        case .type:
            return FileTypeDetector.type(of: url).displayName
        case .fileExtension:
            let ext = url.pathExtension
            return ext.isEmpty ? "No Extension" : ext.uppercased()
        case .date:
            let values = try? url.resourceValues(forKeys: [.contentModificationDateKey])
            let date = values?.contentModificationDate ?? Date()
            let formatter = DateFormatter()
            formatter.dateFormat = "yyyy-MM"
            return formatter.string(from: date)
        }
    }

    // MARK: - Helpers

    private static func ensureDirectory(_ url: URL) throws {
        if !FileManager.default.fileExists(atPath: url.path) {
            try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        }
    }

    private static func uniqueDestination(_ directory: URL, name: String) -> URL {
        let ext = (name as NSString).pathExtension
        let base = (name as NSString).deletingPathExtension
        var candidate = directory.appendingPathComponent(name)
        var counter = 2
        while FileManager.default.fileExists(atPath: candidate.path) {
            candidate = ext.isEmpty
                ? directory.appendingPathComponent("\(base) \(counter)")
                : directory.appendingPathComponent("\(base) \(counter).\(ext)")
            counter += 1
        }
        return candidate
    }
}
