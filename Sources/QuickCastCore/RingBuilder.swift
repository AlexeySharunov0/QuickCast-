import Foundation

/// Builds the contextual ring dynamically from the actual formats of the dragged files.
/// Conversion targets are generated from ``ConversionEngine``; non-conversion actions
/// come from ``ActionCatalog``.
public enum RingBuilder {

    /// Static conversion ActionKinds that are now generated dynamically and must never
    /// appear as static items.
    static let dynamicConversionKinds: Set<ActionKind> = [
        .convert, .convertToJPEG, .convertToPNG, .convertToHEIC, .convertToWebP,
        .videoConvertMP4, .videoConvertMOV, .videoGIF, .videoExtractAudio,
        .audioConvertM4A, .audioConvertWAV, .audioConvertAIFF, .audioExtract,
        .pdfToImages, .pdfFromImages, .documentToPDF, .documentToTXT,
    ]

    /// Builds the ring for the detected file formats.
    public static func ring(for formats: [FileFormat]) -> RingDefinition {
        let category = category(for: formats)
        var items: [RingItem] = []

        // Dynamic conversion targets.
        for target in conversionTargets(for: formats) {
            items.append(RingItem(
                title: L10n.convertTitle(to: target),
                symbol: "arrow.triangle.2.circlepath",
                action: .convert,
                convertTarget: target
            ))
        }

        // Static, non-conversion actions for the category.
        for spec in ActionCatalog.specs(for: category) where !dynamicConversionKinds.contains(spec.kind) {
            if SettingsStore.shared.isEnabled(spec.kind), isAvailable(spec.kind, for: formats) {
                items.append(RingItem(title: L10n.actionTitle(spec.kind, fallback: spec.title), symbol: spec.symbol, action: spec.kind))
            }
        }

        return RingDefinition(kind: .context(category), items: items)
    }

    /// Hides static actions whose engine is not available or that do not support the
    /// selected file formats, so the ring never advertises a non-working operation.
    static func isAvailable(_ kind: ActionKind, for formats: [FileFormat]) -> Bool {
        switch kind {
        case .extractText:
            return formats.allSatisfy { TextExtractionService.isAvailable(for: $0) }
        case .compressImage, .resizeImage, .cropImage, .removeBackground, .replaceBackground,
             .addShadow, .blurFaces, .readQR, .makeCollage, .imageMetadata, .redactImage, .annotateImage:
            return formats.allSatisfy { FileFormatRegistry.canRasterize($0) }
        case .videoCompress, .videoTrim, .videoSpeed, .videoRemoveAudio, .videoFrames:
            if MediaConversionService.isAvailable { return true }
            let avFoundation: Set<FileFormat> = [.mp4, .mov, .m4v, .mpeg, .mpg, .threegp, .ts]
            return formats.allSatisfy { avFoundation.contains($0) }
        case .audioCompress, .audioTrim, .audioSpeed:
            return MediaConversionService.isAvailable || formats.allSatisfy {
                [.m4a, .wav, .aiff, .caf, .mp3, .aac].contains($0)
            }
        case .pdfDecrypt:
            return true
        default:
            return true
        }
    }

    static func category(for formats: [FileFormat]) -> FileType {
        let categories = Set(formats.map { FileFormatRegistry.category($0) })
        return categories.count == 1 ? (categories.first ?? .other) : .other
    }

    static func conversionTargets(for formats: [FileFormat]) -> [FileFormat] {
        guard !formats.isEmpty else { return [] }
        let categories = Set(formats.map { FileFormatRegistry.category($0) })
        guard categories.count == 1, let category = categories.first else { return [] }

        switch category {
        case .image:
            guard formats.allSatisfy({ FileFormatRegistry.canRasterize($0) }) else { return [] }
            if formats.count == 1 { return ConversionEngine.targets(from: formats[0]) }
            return ConversionEngine.imageTargets
        case .audio:
            if formats.count == 1 { return ConversionEngine.targets(from: formats[0]) }
            return ConversionEngine.audioTargets
        case .video:
            if formats.count == 1 { return ConversionEngine.targets(from: formats[0]) }
            return ConversionEngine.videoTargets
        case .pdf:
            return ConversionEngine.pdfTargets
        case .document:
            guard formats.count == 1 else { return [] }
            return ConversionEngine.targets(from: formats[0])
        case .archive, .other:
            return []
        }
    }
}
