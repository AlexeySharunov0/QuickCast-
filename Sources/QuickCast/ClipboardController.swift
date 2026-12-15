import AppKit
import SwiftUI

struct ClipboardEntry: Identifiable, Hashable {
    let id = UUID()
    let text: String
    let imageData: Data?
    let date: Date

    var isImage: Bool { imageData != nil }

    func hash(into hasher: inout Hasher) { hasher.combine(id) }
    static func == (lhs: ClipboardEntry, rhs: ClipboardEntry) -> Bool { lhs.id == rhs.id }
}

/// Searchable clipboard history with favorites, polling the system pasteboard locally.
@MainActor
final class ClipboardController: ObservableObject {
    static let shared = ClipboardController()

    @Published var entries: [ClipboardEntry] = []
    @Published var favorites: Set<UUID> = []
    @Published var searchText = ""

    private var timer: Timer?
    private var lastChangeCount = -1
    private var controller: ClipboardWindowController?

    func start() {
        guard timer == nil else { return }
        timer = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.poll() }
        }
    }

    private func poll() {
        let pasteboard = NSPasteboard.general
        guard pasteboard.changeCount != lastChangeCount else { return }
        lastChangeCount = pasteboard.changeCount

        if let text = pasteboard.string(forType: .string), !text.isEmpty {
            insert(ClipboardEntry(text: text, imageData: nil, date: Date()))
        } else if let data = pasteboard.data(forType: .png) ?? pasteboard.data(forType: .tiff) {
            insert(ClipboardEntry(text: "[Image]", imageData: data, date: Date()))
        }
    }

    private func insert(_ entry: ClipboardEntry) {
        entries.removeAll { $0.text == entry.text && $0.isImage == entry.isImage }
        entries.insert(entry, at: 0)
        if entries.count > 300 { entries.removeLast(entries.count - 300) }
    }

    func copy(_ entry: ClipboardEntry) {
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        if let imageData = entry.imageData {
            pasteboard.setData(imageData, forType: .png)
        } else {
            pasteboard.setString(entry.text, forType: .string)
        }
    }

    func toggleFavorite(_ entry: ClipboardEntry) {
        if favorites.contains(entry.id) { favorites.remove(entry.id) } else { favorites.insert(entry.id) }
    }

    func clear() {
        entries.removeAll()
        favorites.removeAll()
    }

    var filteredEntries: [ClipboardEntry] {
        guard !searchText.isEmpty else { return entries }
        return entries.filter { $0.text.localizedCaseInsensitiveContains(searchText) }
    }

    func toggleWindow() {
        if controller == nil { controller = ClipboardWindowController() }
        controller?.show()
    }
}

final class ClipboardWindowController: NSWindowController, NSWindowDelegate {
    init() {
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 420, height: 520),
            styleMask: [.titled, .closable, .resizable],
            backing: .buffered,
            defer: false
        )
        window.title = "Clipboard History"
        window.contentViewController = NSHostingController(rootView: ClipboardView())
        window.isReleasedWhenClosed = false
        super.init(window: window)
        window.delegate = self
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func show() {
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
        showWindow(nil)
        window?.makeKeyAndOrderFront(nil)
    }

    func windowWillClose(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
    }
}

struct ClipboardView: View {
    @ObservedObject private var clipboard = ClipboardController.shared

    var body: some View {
        VStack(spacing: 8) {
            HStack {
                TextField("Search history…", text: $clipboard.searchText)
                    .textFieldStyle(.roundedBorder)
                Button("Clear") { clipboard.clear() }
            }
            .padding([.horizontal, .top])

            List {
                ForEach(clipboard.filteredEntries) { entry in
                    HStack(spacing: 8) {
                        Image(systemName: entry.isImage ? "photo" : "doc.text")
                            .foregroundStyle(.secondary)
                        Text(entry.text)
                            .lineLimit(2)
                            .truncationMode(.middle)
                        Spacer()
                        Button {
                            clipboard.toggleFavorite(entry)
                        } label: {
                            Image(systemName: clipboard.favorites.contains(entry.id) ? "star.fill" : "star")
                                .foregroundStyle(.yellow)
                        }
                        .buttonStyle(.borderless)
                    }
                    .contentShape(Rectangle())
                    .onTapGesture { clipboard.copy(entry) }
                    .help(entry.text)
                }
            }
        }
        .frame(width: 420, height: 520)
    }
}
