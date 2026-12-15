import AppKit
import QuickCastCore

/// The menu-bar (status bar) item and its dropdown menu.
@MainActor
final class MenuBarController: NSObject, NSMenuDelegate {
    private let statusItem: NSStatusItem
    private let overlay: OverlayController
    private let dispatcher: ActionDispatcher
    private let onOpenSettings: () -> Void
    private let onOpenWelcome: () -> Void
    private let onOpenAccessibility: () -> Void

    init(
        overlay: OverlayController,
        dispatcher: ActionDispatcher,
        onOpenSettings: @escaping () -> Void,
        onOpenWelcome: @escaping () -> Void,
        onOpenAccessibility: @escaping () -> Void
    ) {
        self.overlay = overlay
        self.dispatcher = dispatcher
        self.onOpenSettings = onOpenSettings
        self.onOpenWelcome = onOpenWelcome
        self.onOpenAccessibility = onOpenAccessibility

        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        super.init()
        if let button = statusItem.button {
            button.image = NSImage(
                systemSymbolName: "command.circle",
                accessibilityDescription: "QuickCast"
            )
            button.image?.isTemplate = true
            button.toolTip = "QuickCast — drag a file and hold ⌥"
        }

        let menu = NSMenu()
        menu.delegate = self
        statusItem.menu = menu
        rebuild(menu)
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        rebuild(menu)
    }

    private func rebuild(_ menu: NSMenu) {
        menu.removeAllItems()

        add(menu, L10n.string("Open Quick Tools", ru: "Быстрые инструменты"), #selector(openQuickTools))
        add(menu, L10n.string("How to Use…", ru: "Как пользоваться…"), #selector(openWelcome))
        add(menu, L10n.string("Accessibility Access…", ru: "Доступ Универсального доступа…"), #selector(checkAccessibility))
        menu.addItem(.separator())

        if let last = RecentFilesStore.shared.lastAction {
            let item = NSMenuItem(
                title: L10n.string("Repeat last action", ru: "Повторить последнее") + " — \(last.title)",
                action: #selector(repeatLast),
                keyEquivalent: "r"
            )
            item.target = self
            menu.addItem(item)
        }

        let recents = RecentFilesStore.shared.items
        if !recents.isEmpty {
            let submenu = NSMenu()
            for (index, recent) in recents.enumerated() {
                let item = NSMenuItem(title: recent.title, action: #selector(openRecent(_:)), keyEquivalent: "")
                item.target = self
                item.tag = index
                submenu.addItem(item)
            }
            let parent = NSMenuItem(title: L10n.string("Recent files", ru: "Недавние файлы"), action: nil, keyEquivalent: "")
            parent.submenu = submenu
            menu.addItem(parent)
        }

        menu.addItem(.separator())
        add(menu, L10n.string("Settings…", ru: "Настройки…"), #selector(openSettings), key: ",")
        menu.addItem(.separator())
        add(menu, L10n.string("Quit QuickCast", ru: "Выйти из QuickCast"), #selector(quit), key: "q")
    }

    private func add(_ menu: NSMenu, _ title: String, _ selector: Selector, key: String = "") {
        let item = NSMenuItem(title: title, action: selector, keyEquivalent: key)
        item.target = self
        menu.addItem(item)
    }

    @objc private func openQuickTools() {
        overlay.showQuickTools(at: NSEvent.mouseLocation)
    }

    @objc private func openWelcome() {
        onOpenWelcome()
    }

    @objc private func checkAccessibility() {
        onOpenAccessibility()
    }

    @objc private func openSettings() {
        onOpenSettings()
    }

    @objc private func quit() {
        NSApp.terminate(nil)
    }

    @objc private func repeatLast() {
        guard let last = RecentFilesStore.shared.lastAction else { return }
        Task { await dispatcher.replay(last) }
    }

    @objc private func openRecent(_ sender: NSMenuItem) {
        let recents = RecentFilesStore.shared.items
        guard recents.indices.contains(sender.tag) else { return }
        Task { await dispatcher.replay(recents[sender.tag]) }
    }
}
