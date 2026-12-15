import AppKit
import SwiftUI
import UniformTypeIdentifiers

/// A persistent, floating shelf of files for temporary staging.
@MainActor
final class FileShelf: ObservableObject {
    static let shared = FileShelf()
    @Published var items: [URL] = []
    private var controller: ShelfWindowController?

    func add(_ urls: [URL]) {
        for url in urls where !items.contains(url) {
            items.append(url)
        }
    }

    func remove(_ url: URL) {
        items.removeAll { $0 == url }
    }

    func toggleWindow() {
        if controller == nil { controller = ShelfWindowController() }
        controller?.show()
    }
}

final class ShelfWindowController: NSWindowController, NSWindowDelegate {
    init() {
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 360, height: 440),
            styleMask: [.titled, .closable, .resizable],
            backing: .buffered,
            defer: false
        )
        window.title = "File Shelf"
        window.level = .floating
        window.contentViewController = NSHostingController(rootView: ShelfView())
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

struct ShelfView: View {
    @ObservedObject private var shelf = FileShelf.shared

    var body: some View {
        VStack(spacing: 0) {
            if shelf.items.isEmpty {
                Text("Add files from the radial menu,\nor drop them here.")
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                List {
                    ForEach(shelf.items, id: \.self) { url in
                        HStack(spacing: 10) {
                            Image(systemName: "doc").foregroundStyle(.secondary)
                            Text(url.lastPathComponent).lineLimit(1).truncationMode(.middle)
                            Spacer()
                            Button { NSWorkspace.shared.open(url) } label: { Image(systemName: "arrow.up.forward.app") }
                                .buttonStyle(.borderless)
                            Button { NSWorkspace.shared.activateFileViewerSelecting([url]) } label: { Image(systemName: "folder") }
                                .buttonStyle(.borderless)
                            Button { shelf.remove(url) } label: { Image(systemName: "trash") }
                                .buttonStyle(.borderless)
                        }
                    }
                }
            }
        }
        .frame(width: 360, height: 440)
        .onDrop(of: [UTType.fileURL], isTargeted: nil) { providers in
            for provider in providers {
                provider.loadItem(forTypeIdentifier: UTType.fileURL.identifier, options: nil) { item, _ in
                    DispatchQueue.main.async {
                        MainActor.assumeIsolated {
                            if let url = item as? URL { FileShelf.shared.add([url]) }
                        }
                    }
                }
            }
            return true
        }
    }
}
