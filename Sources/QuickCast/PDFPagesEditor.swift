import AppKit
import PDFKit
import SwiftUI
import QuickCastCore

struct PDFPagesEditResult {
    let order: [Int]
    let deleted: Set<Int>
}

@MainActor
final class PDFPagesEditorController: NSWindowController, NSWindowDelegate {
    private var completion: ((PDFPagesEditResult?) -> Void)?
    private var finished = false
    private static var active: PDFPagesEditorController?

    init(pdfURL: URL, completion: @escaping (PDFPagesEditResult?) -> Void) {
        self.completion = completion
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 420, height: 520),
            styleMask: [.titled, .closable],
            backing: .buffered,
            defer: false
        )
        window.title = L10n.string("PDF Pages", ru: "Страницы PDF")
        super.init(window: window)
        window.delegate = self
        window.contentViewController = NSHostingController(rootView: PDFPagesEditorView(pdfURL: pdfURL) { [weak self] result in
            self?.finish(result)
        } onCancel: { [weak self] in
            self?.finish(nil)
        })
        window.center()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    static func request(pdfURL: URL) async -> PDFPagesEditResult? {
        await withCheckedContinuation { continuation in
            let controller = PDFPagesEditorController(pdfURL: pdfURL) { result in
                continuation.resume(returning: result)
            }
            controller.present()
        }
    }

    func present() {
        Self.active = self
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
        showWindow(nil)
        window?.makeKeyAndOrderFront(nil)
    }

    private func finish(_ result: PDFPagesEditResult?) {
        guard !finished else { return }
        finished = true
        let callback = completion
        completion = nil
        window?.close()
        NSApp.setActivationPolicy(.accessory)
        Self.active = nil
        callback?(result)
    }

    func windowWillClose(_ notification: Notification) {
        finish(nil)
    }
}

private struct PDFPageRow: Identifiable, Equatable {
    let id: Int
    let image: NSImage
}

private struct PDFPagesEditorView: View {
    let pdfURL: URL
    let onSave: (PDFPagesEditResult) -> Void
    let onCancel: () -> Void

    @State private var rows: [PDFPageRow] = []
    @State private var deleted: Set<Int> = []

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(L10n.string("Drag to reorder. Uncheck to delete.", ru: "Перетащите, чтобы поменять порядок. Снимите галочку, чтобы удалить."))
                .font(.caption)
                .foregroundStyle(.secondary)
                .padding(.horizontal)
            List {
                ForEach(rows) { row in
                    HStack {
                        Toggle("", isOn: Binding(
                            get: { !deleted.contains(row.id) },
                            set: { keep in
                                if keep { deleted.remove(row.id) } else { deleted.insert(row.id) }
                            }
                        ))
                        .labelsHidden()
                        Image(nsImage: row.image)
                            .resizable()
                            .aspectRatio(contentMode: .fit)
                            .frame(width: 72, height: 96)
                            .border(.separator)
                        Text(L10n.string("Page \(row.id + 1)", ru: "Страница \(row.id + 1)"))
                    }
                }
                .onMove { indices, destination in
                    rows.move(fromOffsets: indices, toOffset: destination)
                }
            }
            HStack {
                Spacer()
                Button(L10n.string("Cancel", ru: "Отмена"), action: onCancel)
                Button(L10n.string("Apply", ru: "Применить")) {
                    let remaining = rows.map(\.id).filter { !deleted.contains($0) }
                    onSave(PDFPagesEditResult(order: remaining, deleted: deleted))
                }
                .keyboardShortcut(.defaultAction)
                .disabled(rows.allSatisfy { deleted.contains($0.id) })
            }
            .padding()
        }
        .onAppear { load() }
    }

    private func load() {
        guard let document = PDFDocument(url: pdfURL) else { return }
        var loaded: [PDFPageRow] = []
        for index in 0..<document.pageCount {
            guard let page = document.page(at: index) else { continue }
            loaded.append(PDFPageRow(id: index, image: page.thumbnail(of: NSSize(width: 72, height: 96), for: .mediaBox)))
        }
        rows = loaded
    }
}
