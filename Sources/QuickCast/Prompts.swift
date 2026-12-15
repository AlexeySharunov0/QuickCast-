import AppKit
import QuickCastCore

/// Reusable modal input prompts (text, number, quality slider, password, confirmation).
/// All run on the main actor.
@MainActor
enum Prompts {
    static func askText(_ title: String, question: String, defaultValue: String = "") -> String? {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = question
        let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 260, height: 24))
        field.stringValue = defaultValue
        alert.accessoryView = field
        alert.addButton(withTitle: L10n.string("OK", ru: "ОК"))
        alert.addButton(withTitle: L10n.string("Cancel", ru: "Отмена"))
        alert.window.initialFirstResponder = field
        NSApp.activate(ignoringOtherApps: true)
        guard alert.runModal() == .alertFirstButtonReturn else { return nil }
        return field.stringValue
    }

    static func askNumber(_ title: String, question: String, defaultValue: Double) -> Double? {
        guard let text = askText(title, question: question, defaultValue: String(format: "%g", defaultValue)) else {
            return nil
        }
        return Double(text)
    }

    static func askQuality(_ title: String = "Compression Quality") -> Double? {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = L10n.string(
            "Choose quality (1.0 = best, 0.1 = smallest file).",
            ru: "Качество (1.0 — лучшее, 0.1 — самый маленький файл)."
        )
        let slider = NSSlider(value: 0.7, minValue: 0.1, maxValue: 1.0, target: nil, action: nil)
        slider.frame = NSRect(x: 0, y: 0, width: 260, height: 24)
        alert.accessoryView = slider
        alert.addButton(withTitle: L10n.string("Continue", ru: "Продолжить"))
        alert.addButton(withTitle: L10n.string("Cancel", ru: "Отмена"))
        NSApp.activate(ignoringOtherApps: true)
        guard alert.runModal() == .alertFirstButtonReturn else { return nil }
        return slider.doubleValue
    }

    static func askPassword(_ title: String) -> String? {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = "Enter the password."
        let field = NSSecureTextField(frame: NSRect(x: 0, y: 0, width: 260, height: 24))
        alert.accessoryView = field
        alert.addButton(withTitle: L10n.string("OK", ru: "ОК"))
        alert.addButton(withTitle: L10n.string("Cancel", ru: "Отмена"))
        alert.window.initialFirstResponder = field
        NSApp.activate(ignoringOtherApps: true)
        guard alert.runModal() == .alertFirstButtonReturn else { return nil }
        return field.stringValue
    }

    static func confirm(_ title: String, question: String) -> Bool {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = question
        alert.addButton(withTitle: L10n.string("OK", ru: "ОК"))
        alert.addButton(withTitle: L10n.string("Cancel", ru: "Отмена"))
        NSApp.activate(ignoringOtherApps: true)
        return alert.runModal() == .alertFirstButtonReturn
    }

    static func showMessage(_ title: String, text: String) {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = text
        alert.addButton(withTitle: L10n.string("OK", ru: "ОК"))
        NSApp.activate(ignoringOtherApps: true)
        alert.runModal()
    }

    static func askSize(defaultWidth: Int = 0, defaultHeight: Int = 0) -> (width: Int?, height: Int?, keepAspect: Bool)? {
        let alert = NSAlert()
        alert.messageText = L10n.string("Resize", ru: "Размер")
        alert.informativeText = L10n.string(
            "Enter width and/or height in pixels. Leave one empty to keep aspect ratio.",
            ru: "Ширина и/или высота в пикселях. Пустое поле сохраняет пропорции."
        )
        let container = NSView(frame: NSRect(x: 0, y: 0, width: 280, height: 78))
        let widthField = NSTextField(frame: NSRect(x: 70, y: 50, width: 200, height: 24))
        let heightField = NSTextField(frame: NSRect(x: 70, y: 22, width: 200, height: 24))
        widthField.placeholderString = L10n.string("Width", ru: "Ширина")
        heightField.placeholderString = L10n.string("Height", ru: "Высота")
        if defaultWidth > 0 { widthField.stringValue = "\(defaultWidth)" }
        if defaultHeight > 0 { heightField.stringValue = "\(defaultHeight)" }
        let widthLabel = NSTextField(labelWithString: L10n.string("Width", ru: "Ширина"))
        widthLabel.frame = NSRect(x: 0, y: 52, width: 66, height: 20)
        let heightLabel = NSTextField(labelWithString: L10n.string("Height", ru: "Высота"))
        heightLabel.frame = NSRect(x: 0, y: 24, width: 66, height: 20)
        let aspect = NSButton(checkboxWithTitle: L10n.string("Keep aspect ratio", ru: "Сохранять пропорции"), target: nil, action: nil)
        aspect.frame = NSRect(x: 70, y: 0, width: 200, height: 20)
        aspect.state = .on
        container.addSubview(widthLabel)
        container.addSubview(heightLabel)
        container.addSubview(widthField)
        container.addSubview(heightField)
        container.addSubview(aspect)
        alert.accessoryView = container
        alert.addButton(withTitle: L10n.string("OK", ru: "ОК"))
        alert.addButton(withTitle: L10n.string("Cancel", ru: "Отмена"))
        alert.window.initialFirstResponder = widthField
        NSApp.activate(ignoringOtherApps: true)
        guard alert.runModal() == .alertFirstButtonReturn else { return nil }
        let width = Int(widthField.stringValue)
        let height = Int(heightField.stringValue)
        if (width ?? 0) <= 0, (height ?? 0) <= 0 { return nil }
        return (width.flatMap { $0 > 0 ? $0 : nil }, height.flatMap { $0 > 0 ? $0 : nil }, aspect.state == .on)
    }
}
