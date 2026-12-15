import Foundation

/// UI language for prompts, ring titles and the menu bar. Processing engines stay English
/// in logs; this only affects what the user sees.
public enum UILanguage: String, CaseIterable, Sendable {
    case english = "en"
    case russian = "ru"

    public var displayName: String {
        switch self {
        case .english: return "English"
        case .russian: return "Русский"
        }
    }
}

public enum L10n {
    public static var language: UILanguage {
        UILanguage(rawValue: SettingsStore.shared.uiLanguage) ?? .english
    }

    public static var isRussian: Bool { language == .russian }

    public static func string(_ english: String, ru: String) -> String {
        isRussian ? ru : english
    }

    public static func convertTitle(to target: FileFormat) -> String {
        string("Convert to \(target.displayName)", ru: "Конвертировать в \(target.displayName)")
    }

    public static func actionTitle(_ kind: ActionKind, fallback: String) -> String {
        switch kind {
        case .extractText: return string("Extract Text", ru: "Извлечь текст")
        case .fileShelf: return string("Add to Shelf", ru: "На полку")
        case .compressImage, .pdfCompress, .videoCompress, .audioCompress:
            return string("Compress", ru: "Сжать")
        case .resizeImage: return string("Resize", ru: "Размер")
        case .cropImage: return string("Crop", ru: "Кадрировать")
        case .removeBackground: return string("Remove Background", ru: "Убрать фон")
        case .replaceBackground: return string("Replace Background", ru: "Заменить фон")
        case .addShadow: return string("Add Shadow", ru: "Тень")
        case .blurFaces: return string("Blur Faces", ru: "Размыть лица")
        case .readQR: return string("Read QR Code", ru: "Прочитать QR")
        case .makeCollage: return string("Collage", ru: "Коллаж")
        case .imageMetadata: return string("Image Info", ru: "Сведения")
        case .redactImage: return string("Redact Area", ru: "Закрасить")
        case .annotateImage: return string("Annotate", ru: "Подписать")
        case .pdfReorder: return string("Reorder Pages", ru: "Порядок страниц")
        case .pdfDeletePages: return string("Delete Pages", ru: "Удалить страницы")
        case .pdfPageNumbers: return string("Page Numbers", ru: "Номера страниц")
        case .pdfSign: return string("Sign Document", ru: "Подписать")
        case .pdfFillForm: return string("Fill Form", ru: "Заполнить форму")
        case .pdfEncrypt: return string("Protect with Password", ru: "Защитить паролем")
        case .pdfDecrypt: return string("Remove Password", ru: "Снять пароль")
        case .pdfOCR: return string("OCR Scanned PDF", ru: "OCR скана PDF")
        case .videoTrim, .audioTrim: return string("Trim", ru: "Обрезать")
        case .videoSpeed, .audioSpeed: return string("Speed", ru: "Скорость")
        case .videoRemoveAudio: return string("Remove Audio", ru: "Убрать звук")
        case .videoFrames: return string("Extract Frames", ru: "Кадры")
        case .keepAwake: return string("Keep Awake", ru: "Не засыпать")
        case .clipboardHistory: return string("Clipboard", ru: "Буфер")
        case .cleanKeyboard: return string("Clean Keyboard", ru: "Чистка клавиатуры")
        default: return fallback
        }
    }
}
