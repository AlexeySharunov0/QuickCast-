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
        // Every file ring
        ActionSpec(.copyPath, "Copy Path", symbol: "doc.on.clipboard", scope: .everyFile),
        ActionSpec(.revealInFinder, "Show in Finder", symbol: "folder", scope: .everyFile),

        // Generic file ring
        ActionSpec(.openFile, "Open", symbol: "arrow.up.forward.app", scope: .genericFile),
        ActionSpec(.showInfo, "Get Info", symbol: "info.circle", scope: .genericFile),
        ActionSpec(.fileZip, "Create ZIP", symbol: "archivebox", scope: .genericFile),
        ActionSpec(.fileUnzip, "Extract Archive", symbol: "archivebox.fill", scope: .file(.archive)),
        ActionSpec(.fileDuplicate, "Duplicate", symbol: "plus.square.on.square", scope: .genericFile),
        ActionSpec(.fileRename, "Rename", symbol: "pencil", scope: .genericFile),
        ActionSpec(.fileMove, "Move…", symbol: "folder.badge.plus", scope: .genericFile),
        ActionSpec(.fileCopy, "Copy…", symbol: "doc.on.doc", scope: .genericFile),
        ActionSpec(.fileOrganize, "Organize by Type", symbol: "folder.badge.gearshape", scope: .genericFile),
        ActionSpec(.fileShelf, "Add to Shelf", symbol: "tray", scope: .genericFile),
        ActionSpec(.airdrop, "AirDrop", symbol: "airplane.circle", scope: .genericFile),
        ActionSpec(.undoFile, "Undo Move", symbol: "arrow.uturn.backward", scope: .genericFile),

        // Document ring
        ActionSpec(.documentToPDF, "Convert to PDF", symbol: "doc.richtext", scope: .file(.document)),
        ActionSpec(.documentToTXT, "Convert to TXT", symbol: "doc.plaintext", scope: .file(.document)),

        // Image ring
        ActionSpec(.convertToJPEG, "Convert to JPEG", symbol: "photo", scope: .file(.image)),
        ActionSpec(.convertToPNG, "Convert to PNG", symbol: "photo.on.rectangle", scope: .file(.image)),
        ActionSpec(.convertToHEIC, "Convert to HEIC", symbol: "photo.badge.plus", scope: .file(.image)),
        ActionSpec(.convertToWebP, "Convert to WebP", symbol: "photo.badge.checkmark", scope: .file(.image)),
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
        ActionSpec(.pdfFromImages, "Images to PDF", symbol: "doc.richtext", scope: .file(.image)),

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
        ActionSpec(.pdfToImages, "PDF to Images", symbol: "photo.on.rectangle", scope: .file(.pdf)),
        ActionSpec(.pdfExtractText, "Extract Text", symbol: "text.quote", scope: .file(.pdf)),
        ActionSpec(.pdfOCR, "OCR Scanned PDF", symbol: "text.viewfinder", scope: .file(.pdf)),

        // Video ring
        ActionSpec(.videoCompress, "Compress", symbol: "arrow.down.right.and.arrow.up.left", scope: .file(.video)),
        ActionSpec(.videoConvertMP4, "Convert to MP4", symbol: "film", scope: .file(.video)),
        ActionSpec(.videoConvertMOV, "Convert to MOV", symbol: "film.fill", scope: .file(.video)),
        ActionSpec(.videoTrim, "Trim", symbol: "timeline.selection", scope: .file(.video)),
        ActionSpec(.videoSplit, "Split", symbol: "scissors", scope: .file(.video)),
        ActionSpec(.videoMerge, "Merge Clips", symbol: "doc.on.doc", scope: .file(.video)),
        ActionSpec(.videoSpeed, "Speed", symbol: "speedometer", scope: .file(.video)),
        ActionSpec(.videoExtractAudio, "Extract Audio", symbol: "music.note", scope: .file(.video)),
        ActionSpec(.videoRemoveAudio, "Remove Audio", symbol: "speaker.slash", scope: .file(.video)),
        ActionSpec(.videoFrames, "Extract Frames", symbol: "square.grid.3x3", scope: .file(.video)),
        ActionSpec(.videoGIF, "Video to GIF", symbol: "gift", scope: .file(.video)),

        // Audio ring
        ActionSpec(.audioConvertM4A, "Convert to M4A", symbol: "music.note", scope: .file(.audio)),
        ActionSpec(.audioConvertWAV, "Convert to WAV", symbol: "waveform", scope: .file(.audio)),
        ActionSpec(.audioConvertAIFF, "Convert to AIFF", symbol: "waveform.path", scope: .file(.audio)),
        ActionSpec(.audioTrim, "Trim", symbol: "timeline.selection", scope: .file(.audio)),
        ActionSpec(.audioSplit, "Split", symbol: "scissors", scope: .file(.audio)),
        ActionSpec(.audioMerge, "Merge Audio", symbol: "doc.on.doc", scope: .file(.audio)),
        ActionSpec(.audioSpeed, "Speed", symbol: "speedometer", scope: .file(.audio)),
        ActionSpec(.audioExtract, "Extract from Video", symbol: "film.stack", scope: .file(.audio)),

        // Quick Tools
        ActionSpec(.keepAwake, "Keep Awake", symbol: "moon.zzz", scope: .quickTools),
        ActionSpec(.pickColor, "Color Picker", symbol: "eyedropper", scope: .quickTools),
        ActionSpec(.screenshot, "Screenshot", symbol: "camera.viewfinder", scope: .quickTools),
        ActionSpec(.clipboardHistory, "Clipboard", symbol: "doc.on.clipboard", scope: .quickTools),
        ActionSpec(.emojiPicker, "Emoji", symbol: "face.smiling", scope: .quickTools),
        ActionSpec(.mute, "Mute", symbol: "speaker.slash", scope: .quickTools),
        ActionSpec(.toggleDarkMode, "Dark / Light", symbol: "circle.lefthalf.filled", scope: .quickTools),
        ActionSpec(.lockScreen, "Lock Screen", symbol: "lock", scope: .quickTools),
        ActionSpec(.missionControl, "Mission Control", symbol: "rectangle.3.group", scope: .quickTools),
        ActionSpec(.focusMode, "Focus", symbol: "moon", scope: .quickTools),
        ActionSpec(.cleanKeyboard, "Clean Keyboard", symbol: "keyboard", scope: .quickTools),
    ]

    /// The curated default set of enabled actions (raw values).
    public static let defaultEnabled: Set<String> = Set([
        ActionKind.copyPath.rawValue, ActionKind.revealInFinder.rawValue,
        ActionKind.openFile.rawValue, ActionKind.showInfo.rawValue,
        ActionKind.fileZip.rawValue, ActionKind.fileUnzip.rawValue,
        ActionKind.fileDuplicate.rawValue,
        ActionKind.fileRename.rawValue, ActionKind.fileMove.rawValue, ActionKind.airdrop.rawValue,
        ActionKind.undoFile.rawValue,
        ActionKind.documentToPDF.rawValue, ActionKind.documentToTXT.rawValue,
        ActionKind.convertToJPEG.rawValue, ActionKind.convertToPNG.rawValue, ActionKind.convertToHEIC.rawValue,
        ActionKind.compressImage.rawValue, ActionKind.resizeImage.rawValue, ActionKind.cropImage.rawValue,
        ActionKind.removeBackground.rawValue, ActionKind.readQR.rawValue,
        ActionKind.pdfMerge.rawValue, ActionKind.pdfSplit.rawValue, ActionKind.pdfCompress.rawValue,
        ActionKind.pdfToImages.rawValue, ActionKind.pdfExtractText.rawValue, ActionKind.pdfOCR.rawValue,
        ActionKind.pdfSign.rawValue, ActionKind.pdfRotate.rawValue,
        ActionKind.videoCompress.rawValue, ActionKind.videoConvertMP4.rawValue, ActionKind.videoTrim.rawValue,
        ActionKind.videoSplit.rawValue, ActionKind.videoMerge.rawValue, ActionKind.videoGIF.rawValue,
        ActionKind.videoExtractAudio.rawValue, ActionKind.videoFrames.rawValue,
        ActionKind.audioConvertM4A.rawValue, ActionKind.audioConvertWAV.rawValue, ActionKind.audioConvertAIFF.rawValue,
        ActionKind.audioTrim.rawValue, ActionKind.audioSplit.rawValue, ActionKind.audioMerge.rawValue, ActionKind.audioSpeed.rawValue,
        ActionKind.keepAwake.rawValue, ActionKind.pickColor.rawValue, ActionKind.screenshot.rawValue,
        ActionKind.clipboardHistory.rawValue, ActionKind.emojiPicker.rawValue, ActionKind.mute.rawValue,
        ActionKind.toggleDarkMode.rawValue, ActionKind.lockScreen.rawValue, ActionKind.missionControl.rawValue,
        ActionKind.focusMode.rawValue, ActionKind.cleanKeyboard.rawValue,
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
