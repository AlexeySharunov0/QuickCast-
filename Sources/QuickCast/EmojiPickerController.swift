import AppKit
import SwiftUI

/// A simple, native emoji picker that copies the chosen emoji to the clipboard.
@MainActor
enum EmojiPickerController {
    static func show() {
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 420, height: 360),
            styleMask: [.titled, .closable],
            backing: .buffered,
            defer: false
        )
        window.title = "Emoji"
        window.contentViewController = NSHostingController(rootView: EmojiPickerView())
        window.isReleasedWhenClosed = false
        window.center()
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
        EmojiPickerHolder.keep(window)
    }
}

@MainActor
private enum EmojiPickerHolder {
    private static var windows: [NSWindow] = []
    static func keep(_ window: NSWindow) {
        windows.removeAll { !$0.isVisible }
        windows.append(window)
        window.isReleasedWhenClosed = false
    }
}

private struct EmojiPickerView: View {
    private let emojis: [String] = [
        "😀", "😄", "😂", "🥹", "😊", "😍", "😎", "🤔", "😴", "🥳",
        "👍", "👎", "👏", "🙌", "🙏", "💪", "👌", "🤝", "✌️", "🤟",
        "❤️", "🧡", "💛", "💚", "💙", "💜", "🖤", "🤍", "💔", "✨",
        "🔥", "🎉", "🎊", "⭐", "✅", "❌", "⚠️", "💡", "🚀", "🍕",
    ]

    private let columns = [GridItem(.adaptive(minimum: 52), spacing: 8)]

    var body: some View {
        ScrollView {
            LazyVGrid(columns: columns, spacing: 8) {
                ForEach(emojis, id: \.self) { emoji in
                    Button {
                        let pasteboard = NSPasteboard.general
                        pasteboard.clearContents()
                        pasteboard.setString(emoji, forType: .string)
                    } label: {
                        Text(emoji).font(.system(size: 30))
                            .frame(width: 52, height: 52)
                            .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color.primary.opacity(0.05)))
                    }
                    .buttonStyle(.plain)
                    .help("Click to copy")
                }
            }
            .padding(12)
        }
        .frame(width: 420, height: 360)
    }
}
