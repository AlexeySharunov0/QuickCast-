import Foundation

/// Builds the rings shown for each file type and for the global Quick Tools shortcut.
/// Every listed action has a real handler; additional implemented actions are available
/// and can be surfaced via the configurable-actions setting.
public enum RingCatalog {
    static let fileActions: [RingItem] = [
        RingItem(title: "Copy Path", symbol: "doc.on.clipboard", action: .copyPath),
        RingItem(title: "Show in Finder", symbol: "folder", action: .revealInFinder),
    ]

    public static func ring(for type: FileType) -> RingDefinition {
        switch type {
        case .image: return imageRing
        case .pdf: return pdfRing
        case .video: return videoRing
        case .audio: return audioRing
        default: return fileRing
        }
    }

    static var imageRing: RingDefinition {
        RingDefinition(kind: .context(.image), items: [
            RingItem(title: "Convert to JPEG", symbol: "photo", action: .convertToJPEG),
            RingItem(title: "Convert to PNG", symbol: "photo.on.rectangle", action: .convertToPNG),
            RingItem(title: "Convert to HEIC", symbol: "photo.badge.plus", action: .convertToHEIC),
            RingItem(title: "Compress", symbol: "arrow.down.right.and.arrow.up.left", action: .compressImage),
            RingItem(title: "Resize", symbol: "arrow.up.left.and.arrow.down.right", action: .resizeImage),
            RingItem(title: "Crop", symbol: "crop", action: .cropImage),
            RingItem(title: "Remove Background", symbol: "person.crop.rectangle", action: .removeBackground),
            RingItem(title: "Read QR Code", symbol: "qrcode", action: .readQR),
            RingItem(title: "Copy Path", symbol: "doc.on.clipboard", action: .copyPath),
            RingItem(title: "Show in Finder", symbol: "folder", action: .revealInFinder),
        ])
    }

    static var pdfRing: RingDefinition {
        RingDefinition(kind: .context(.pdf), items: [
            RingItem(title: "Merge PDFs", symbol: "doc.on.doc", action: .pdfMerge),
            RingItem(title: "Split PDF", symbol: "scissors", action: .pdfSplit),
            RingItem(title: "Compress", symbol: "arrow.down.right.and.arrow.up.left", action: .pdfCompress),
            RingItem(title: "PDF to Images", symbol: "photo.on.rectangle", action: .pdfToImages),
            RingItem(title: "Extract Text", symbol: "text.quote", action: .pdfExtractText),
            RingItem(title: "OCR Scanned PDF", symbol: "text.viewfinder", action: .pdfOCR),
            RingItem(title: "Sign PDF", symbol: "signature", action: .pdfSign),
            RingItem(title: "Rotate", symbol: "rotate.right", action: .pdfRotate),
            RingItem(title: "Copy Path", symbol: "doc.on.clipboard", action: .copyPath),
            RingItem(title: "Show in Finder", symbol: "folder", action: .revealInFinder),
        ])
    }

    static var videoRing: RingDefinition {
        RingDefinition(kind: .context(.video), items: [
            RingItem(title: "Compress", symbol: "arrow.down.right.and.arrow.up.left", action: .videoCompress),
            RingItem(title: "Convert to MP4", symbol: "film", action: .videoConvertMP4),
            RingItem(title: "Trim", symbol: "timeline.selection", action: .videoTrim),
            RingItem(title: "Split", symbol: "scissors", action: .videoSplit),
            RingItem(title: "Merge Clips", symbol: "doc.on.doc", action: .videoMerge),
            RingItem(title: "Video to GIF", symbol: "gift", action: .videoGIF),
            RingItem(title: "Extract Audio", symbol: "music.note", action: .videoExtractAudio),
            RingItem(title: "Extract Frames", symbol: "square.grid.3x3", action: .videoFrames),
            RingItem(title: "Copy Path", symbol: "doc.on.clipboard", action: .copyPath),
            RingItem(title: "Show in Finder", symbol: "folder", action: .revealInFinder),
        ])
    }

    static var audioRing: RingDefinition {
        RingDefinition(kind: .context(.audio), items: [
            RingItem(title: "Convert to M4A", symbol: "music.note", action: .audioConvertM4A),
            RingItem(title: "Convert to WAV", symbol: "waveform", action: .audioConvertWAV),
            RingItem(title: "Convert to AIFF", symbol: "waveform.path", action: .audioConvertAIFF),
            RingItem(title: "Trim", symbol: "timeline.selection", action: .audioTrim),
            RingItem(title: "Split", symbol: "scissors", action: .audioSplit),
            RingItem(title: "Merge Audio", symbol: "doc.on.doc", action: .audioMerge),
            RingItem(title: "Speed", symbol: "speedometer", action: .audioSpeed),
            RingItem(title: "Copy Path", symbol: "doc.on.clipboard", action: .copyPath),
            RingItem(title: "Show in Finder", symbol: "folder", action: .revealInFinder),
        ])
    }

    static var fileRing: RingDefinition {
        RingDefinition(kind: .context(.other), items: [
            RingItem(title: "Copy Path", symbol: "doc.on.clipboard", action: .copyPath),
            RingItem(title: "Show in Finder", symbol: "folder", action: .revealInFinder),
            RingItem(title: "Open", symbol: "arrow.up.forward.app", action: .openFile),
            RingItem(title: "Get Info", symbol: "info.circle", action: .showInfo),
            RingItem(title: "ZIP", symbol: "archivebox", action: .fileZip),
            RingItem(title: "Duplicate", symbol: "plus.square.on.square", action: .fileDuplicate),
            RingItem(title: "Rename", symbol: "pencil", action: .fileRename),
            RingItem(title: "Move…", symbol: "folder.badge.plus", action: .fileMove),
            RingItem(title: "AirDrop", symbol: "airplane.circle", action: .airdrop),
        ])
    }

    public static var quickTools: RingDefinition {
        RingDefinition(kind: .quickTools, items: [
            RingItem(title: "Keep Awake", symbol: "moon.zzz", action: .keepAwake),
            RingItem(title: "Color Picker", symbol: "eyedropper", action: .pickColor),
            RingItem(title: "Screenshot", symbol: "camera.viewfinder", action: .screenshot),
            RingItem(title: "Clipboard", symbol: "doc.on.clipboard", action: .clipboardHistory),
            RingItem(title: "Emoji", symbol: "face.smiling", action: .emojiPicker),
            RingItem(title: "Mute", symbol: "speaker.slash", action: .mute),
            RingItem(title: "Dark / Light", symbol: "circle.lefthalf.filled", action: .toggleDarkMode),
            RingItem(title: "Lock Screen", symbol: "lock", action: .lockScreen),
            RingItem(title: "Mission Control", symbol: "rectangle.3.group", action: .missionControl),
            RingItem(title: "Focus", symbol: "moon", action: .focusMode),
            RingItem(title: "Clean Keyboard", symbol: "keyboard", action: .cleanKeyboard),
        ])
    }
}
