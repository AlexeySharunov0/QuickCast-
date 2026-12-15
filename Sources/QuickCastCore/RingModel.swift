import Foundation

/// Which ring is being shown.
public enum RingKind: Sendable {
    /// A contextual ring for one or more dragged files.
    case context(FileType)
    /// The global Quick Tools ring (Option + Command).
    case quickTools

    public var title: String {
        switch self {
        case .context(let type): return "\(type.displayName) Tools"
        case .quickTools: return "Quick Tools"
        }
    }
}

/// Every action the application can perform. Each case maps to a real, implemented
/// handler in `ActionDispatcher`.
public enum ActionKind: String, Codable, CaseIterable, Sendable {
    // File operations
    case copyPath, revealInFinder, openFile, showInfo
    case fileMove, fileCopy, fileRename, fileDuplicate
    case fileZip, fileUnzip, fileOrganize
    case fileShelf, airdrop, undoFile
    case documentToPDF, documentToTXT

    // Image
    case convertToJPEG, convertToPNG, convertToHEIC, convertToWebP
    case compressImage, resizeImage, cropImage
    case removeBackground, replaceBackground, addShadow
    case blurFaces, readQR, makeCollage, imageMetadata, redactImage, annotateImage

    // PDF
    case pdfMerge, pdfSplit, pdfReorder, pdfDeletePages, pdfRotate
    case pdfCompress, pdfPageNumbers, pdfSign, pdfFillForm, pdfEncrypt
    case pdfToImages, pdfFromImages, pdfExtractText, pdfOCR

    // Video
    case videoConvertMP4, videoConvertMOV, videoCompress, videoTrim
    case videoSplit, videoMerge, videoSpeed, videoExtractAudio
    case videoRemoveAudio, videoFrames, videoGIF

    // Audio
    case audioConvertM4A, audioConvertWAV, audioConvertAIFF
    case audioTrim, audioSplit, audioMerge, audioSpeed, audioExtract

    // Quick tools
    case keepAwake, pickColor, toggleDarkMode, lockScreen, screenshot, mute
    case emojiPicker, missionControl, focusMode, cleanKeyboard, clipboardHistory
}

/// A single selectable entry in a ring.
public struct RingItem: Identifiable, Sendable {
    public let id: String
    public let title: String
    public let symbol: String
    public let action: ActionKind

    public init(id: String? = nil, title: String, symbol: String, action: ActionKind) {
        self.id = id ?? action.rawValue
        self.title = title
        self.symbol = symbol
        self.action = action
    }
}

/// A fully-resolved ring: its kind, title and the items to render around the cursor.
public struct RingDefinition: Sendable {
    public let kind: RingKind
    public let items: [RingItem]

    public init(kind: RingKind, items: [RingItem]) {
        self.kind = kind
        self.items = items
    }

    public var title: String { kind.title }
}
