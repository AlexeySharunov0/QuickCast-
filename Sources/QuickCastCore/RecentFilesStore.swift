import Foundation
import Combine

public struct RecentWorkItem: Codable, Equatable, Sendable, Identifiable {
    public var id: String { urls.joined(separator: "|") + "|" + (convertTarget ?? action) }
    public let urls: [String]
    public let action: String
    public let convertTarget: String?
    public let date: Date

    public var fileURLs: [URL] { urls.map { URL(fileURLWithPath: $0) } }

    public var title: String {
        let names = fileURLs.prefix(2).map(\.lastPathComponent)
        let extra = fileURLs.count > 2 ? " +\(fileURLs.count - 2)" : ""
        let verb: String
        if let convertTarget, let format = FileFormat(rawValue: convertTarget) {
            verb = L10n.convertTitle(to: format)
        } else if let kind = ActionKind(rawValue: action) {
            verb = L10n.actionTitle(kind, fallback: action)
        } else {
            verb = action
        }
        return "\(verb) — \(names.joined(separator: ", "))\(extra)"
    }
}

/// Last processed files, used by the menu-bar recents list and “Repeat last action”.
public final class RecentFilesStore: ObservableObject {
    public static let shared = RecentFilesStore()

    @Published public private(set) var items: [RecentWorkItem]
    @Published public private(set) var lastAction: RecentWorkItem?

    private let defaults: UserDefaults
    private let key = "quickcast.recentWork"
    private let lastKey = "quickcast.lastWork"
    private let limit = 8

    private init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        items = Self.decode(defaults.data(forKey: key))
        lastAction = Self.decodeItem(defaults.data(forKey: lastKey))
    }

    public func record(files: [URL], action: ActionKind, convertTarget: FileFormat? = nil) {
        let existing = files.filter { FileManager.default.fileExists(atPath: $0.path) }
        guard !existing.isEmpty else { return }
        let item = RecentWorkItem(
            urls: existing.map(\.path),
            action: action.rawValue,
            convertTarget: convertTarget?.rawValue,
            date: Date()
        )
        lastAction = item
        var next = items.filter { $0.id != item.id }
        next.insert(item, at: 0)
        if next.count > limit { next = Array(next.prefix(limit)) }
        items = next
        persist()
    }

    public func recordOutputs(_ outputs: [URL]) {
        // Keep recents pointing at the sources the user dropped, not every derivative.
        _ = outputs
    }

    private func persist() {
        if let data = try? JSONEncoder().encode(items) {
            defaults.set(data, forKey: key)
        }
        if let lastAction, let data = try? JSONEncoder().encode(lastAction) {
            defaults.set(data, forKey: lastKey)
        }
    }

    private static func decode(_ data: Data?) -> [RecentWorkItem] {
        guard let data else { return [] }
        return (try? JSONDecoder().decode([RecentWorkItem].self, from: data)) ?? []
    }

    private static func decodeItem(_ data: Data?) -> RecentWorkItem? {
        guard let data else { return nil }
        return try? JSONDecoder().decode(RecentWorkItem.self, from: data)
    }
}
