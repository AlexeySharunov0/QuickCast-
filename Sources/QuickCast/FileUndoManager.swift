import Foundation

/// Tracks file moves/renames so they can be undone. Lives on the main actor.
@MainActor
final class FileUndoManager: ObservableObject {
    static let shared = FileUndoManager()

    @Published private(set) var records: [(source: URL, destination: URL)] = []

    func push(source: URL, destination: URL) {
        records.append((source, destination))
    }

    func pop() -> (source: URL, destination: URL)? {
        records.isEmpty ? nil : records.removeLast()
    }

    var canUndo: Bool { !records.isEmpty }
}
