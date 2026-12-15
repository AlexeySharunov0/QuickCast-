import Foundation

/// Where an action can appear in the radial menus.
public enum ActionScope: Sendable, Hashable {
    case everyFile       // every contextual ring
    case genericFile     // the generic "File" ring (documents, archives, unknown)
    case file(FileType)  // a specific file-type ring
    case quickTools      // the global Quick Tools ring
}

public struct ActionSpec: Identifiable, Sendable {
    public let kind: ActionKind
    public let title: String
    public let symbol: String
    public let scope: ActionScope

    public var id: String { kind.rawValue }

    public init(_ kind: ActionKind, _ title: String, symbol: String, scope: ActionScope) {
        self.kind = kind
        self.title = title
        self.symbol = symbol
        self.scope = scope
    }
}

/// The master list of every action and where it belongs. Ring building and the
/// configurable-actions settings both read from this single source of truth.
public enum ActionCatalog {
    public static let all: [ActionSpec] = [
        // Custom file utilities (Finder built-ins such as Duplicate, Rename, Move, Copy,
        // ZIP, AirDrop, Get Info, Open, Copy Path and Show in Finder are intentionally
        // omitted — macOS already provides them.)
        ActionSpec(.fileOrganize, "Organize by Type", symbol: "folder.badge.gearshape", scope: .genericFile),
        ActionSpec(.fileShelf, "Add to Shelf", symbol: "tray", scope: .genericFile),
        ActionSpec(.undoFile, "Undo Organize", symbol: "arrow.uturn.backward", scope: .genericFile),

        // Every file ring
        ActionSpec(.extractText, "Extract Text", symbol: "text.quote", scope: .everyFile),

        // Image ring
        ActionSpec(.compressImage, "Compress", symbol: "arrow.down.right.and.arrow.up.left", scope: .file(.image)),
        ActionSpec(.resizeImage, "Resize", symbol: "arrow.up.left.and.arrow.down.right", scope: .file(.image)),
        ActionSpec(.cropImage, "Crop", symbol: "crop", scope: .file(.image)),
        ActionSpec(.removeBackground, "Remove Background", symbol: "person.crop.rectangle", scope: .file(.image)),
        ActionSpec(.replaceBackground, "Replace Background", symbol: "photo.artframe", scope: .file(.image)),
        ActionSpec(.addShadow, "Add Shadow", symbol: "square.on.square", scope: .file(.image)),
        ActionSpec(.blurFaces, "Blur Faces", symbol: "face.smiling", scope: .file(.image)),
        ActionSpec(.readQR, "Read QR Code", symbol: "qrcode", scope: .file(.image)),
        ActionSpec(.makeCollage, "Collage", symbol: "square.grid.2x2", scope: .file(.image)),
        ActionSpec(.imageMetadata, "Image Info", symbol: "info.circle.fill", scope: .file(.image)),
        ActionSpec(.redactImage, "Redact Area", symbol: "rectangle.dashed", scope: .file(.image)),
        ActionSpec(.annotateImage, "Annotate", symbol: "pencil.tip.crop.circle", scope: .file(.image)),

        // PDF ring
        ActionSpec(.pdfMerge, "Merge PDFs", symbol: "doc.on.doc", scope: .file(.pdf)),
        ActionSpec(.pdfSplit, "Split PDF", symbol: "scissors", scope: .file(.pdf)),
        ActionSpec(.pdfReorder, "Reorder Pages", symbol: "arrow.up.arrow.down", scope: .file(.pdf)),
        ActionSpec(.pdfDeletePages, "Delete Pages", symbol: "trash", scope: .file(.pdf)),
        ActionSpec(.pdfRotate, "Rotate", symbol: "rotate.right", scope: .file(.pdf)),
        ActionSpec(.pdfCompress, "Compress", symbol: "arrow.down.right.and.arrow.up.left", scope: .file(.pdf)),
        ActionSpec(.pdfPageNumbers, "Page Numbers", symbol: "number", scope: .file(.pdf)),
        ActionSpec(.pdfSign, "Sign PDF", symbol: "signature", scope: .file(.pdf)),
        ActionSpec(.pdfFillForm, "Fill Form", symbol: "checklist", scope: .file(.pdf)),
        ActionSpec(.pdfEncrypt, "Protect with Password", symbol: "lock", scope: .file(.pdf)),
        ActionSpec(.pdfOCR, "OCR Scanned PDF", symbol: "text.viewfinder", scope: .file(.pdf)),

        // Video ring
        ActionSpec(.videoCompress, "Compress", symbol: "arrow.down.right.and.arrow.up.left", scope: .file(.video)),
        ActionSpec(.videoTrim, "Trim", symbol: "timeline.selection", scope: .file(.video)),
        ActionSpec(.videoSplit, "Split", symbol: "scissors", scope: .file(.video)),
        ActionSpec(.videoMerge, "Merge Clips", symbol: "doc.on.doc", scope: .file(.video)),
        ActionSpec(.videoSpeed, "Speed", symbol: "speedometer", scope: .file(.video)),
        ActionSpec(.videoRemoveAudio, "Remove Audio", symbol: "speaker.slash", scope: .file(.video)),
        ActionSpec(.videoFrames, "Extract Frames", symbol: "square.grid.3x3", scope: .file(.video)),

        // Audio ring
        ActionSpec(.audioTrim, "Trim", symbol: "timeline.selection", scope: .file(.audio)),
        ActionSpec(.audioSplit, "Split", symbol: "scissors", scope: .file(.audio)),
        ActionSpec(.audioMerge, "Merge Audio", symbol: "doc.on.doc", scope: .file(.audio)),
        ActionSpec(.audioSpeed, "Speed", symbol: "speedometer", scope: .file(.audio)),

        // Quick Tools (only features macOS does not provide natively)
        ActionSpec(.keepAwake, "Keep Awake", symbol: "moon.zzz", scope: .quickTools),
        ActionSpec(.clipboardHistory, "Clipboard", symbol: "doc.on.clipboard", scope: .quickTools),
        ActionSpec(.cleanKeyboard, "Clean Keyboard", symbol: "keyboard", scope: .quickTools),
    ]

    /// The curated default set of enabled actions (raw values).
    public static let defaultEnabled: Set<String> = Set([
        ActionKind.fileOrganize.rawValue, ActionKind.fileShelf.rawValue, ActionKind.undoFile.rawValue,
        ActionKind.extractText.rawValue,
        ActionKind.compressImage.rawValue, ActionKind.resizeImage.rawValue, ActionKind.cropImage.rawValue,
        ActionKind.removeBackground.rawValue, ActionKind.readQR.rawValue,
        ActionKind.pdfMerge.rawValue, ActionKind.pdfSplit.rawValue, ActionKind.pdfCompress.rawValue,
        ActionKind.pdfOCR.rawValue,
        ActionKind.pdfSign.rawValue, ActionKind.pdfRotate.rawValue,
        ActionKind.videoCompress.rawValue, ActionKind.videoTrim.rawValue,
        ActionKind.videoSplit.rawValue, ActionKind.videoMerge.rawValue, ActionKind.videoFrames.rawValue,
        ActionKind.audioTrim.rawValue, ActionKind.audioSplit.rawValue, ActionKind.audioMerge.rawValue, ActionKind.audioSpeed.rawValue,
        ActionKind.keepAwake.rawValue, ActionKind.clipboardHistory.rawValue, ActionKind.cleanKeyboard.rawValue,
    ])

    /// Returns the specs that belong in a given file-type ring (or the generic file ring).
    public static func specs(for type: FileType) -> [ActionSpec] {
        switch type {
        case .image, .pdf, .video, .audio:
            return all.filter { $0.scope == .everyFile || $0.scope == .file(type) }
        case .document:
            return all.filter { $0.scope == .everyFile || $0.scope == .file(.document) || $0.scope == .genericFile }
        case .archive:
            return all.filter { $0.scope == .everyFile || $0.scope == .file(.archive) || $0.scope == .genericFile }
        case .other:
            return all.filter { $0.scope == .everyFile || $0.scope == .genericFile }
        }
    }

    public static var quickToolsSpecs: [ActionSpec] {
        all.filter { $0.scope == .quickTools }
    }
}
