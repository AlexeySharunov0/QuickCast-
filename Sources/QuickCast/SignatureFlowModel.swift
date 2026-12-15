import QuickCastCore
import SwiftUI
import AppKit
import PDFKit

@MainActor
final class SignatureFlowModel: ObservableObject {
    enum Stage {
        case create
        case preview
        case place
    }

    enum CreationMode: String, CaseIterable, Identifiable, Hashable {
        case draw, type, importImage
        var id: String { rawValue }
        var title: String {
            switch self {
            case .draw: return "Draw"
            case .type: return "Type"
            case .importImage: return "Import"
            }
        }
    }

    let pdfURL: URL
    let pdfDocument: PDFDocument?
    let pageCount: Int
    let store: SignatureStore
    let fontFamilies: [String]

    @Published var stage: Stage = .create
    @Published var mode: CreationMode = .draw
    @Published var errorMessage: String?

    // Draw
    @Published var strokes: [SignatureStroke] = []
    @Published private var redoStrokes: [SignatureStroke] = []

    // Type
    @Published var typedName = ""
    @Published var selectedFontFamily: String

    // Import
    @Published var importedOriginalData: Data?
    @Published var importedImage: NSImage?
    @Published var removeImportedBackground = true

    // Draft and local library
    @Published var draftImage: NSImage?
    @Published var draftFromSavedSignature = false
    @Published var saveSignatureForFuture = false
    @Published var saveName = ""
    @Published var savedSignatures: [SignatureRecord] = []
    @Published var savedImages: [UUID: NSImage] = [:]

    // Placement
    @Published var signatureAspect: CGFloat = 0.4
    @Published var placements: [Int: CGRect] = [:]
    @Published var currentPageIndex = 0
    @Published var zoom: CGFloat = 1.0
    @Published var pageImages: [Int: NSImage] = [:]

    private var draftPNGData: Data?
    private var signaturePNGData: Data?

    init(pdfURL: URL, store: SignatureStore = .shared) {
        self.pdfURL = pdfURL
        self.store = store
        self.pdfDocument = PDFDocument(url: pdfURL)
        self.pageCount = pdfDocument?.pageCount ?? 0
        let families = SignatureFontCatalog.handwritingFamilies()
        self.fontFamilies = families
        self.selectedFontFamily = families.first ?? "System"
        refreshSavedSignatures()
    }

    // MARK: - Creation state

    var hasDraftContent: Bool {
        switch mode {
        case .draw: return !strokes.isEmpty
        case .type: return !typedName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        case .importImage: return importedImage != nil
        }
    }

    var canUndo: Bool { !strokes.isEmpty }
    var canRedo: Bool { !redoStrokes.isEmpty }

    func addStroke(_ stroke: SignatureStroke) {
        guard !stroke.points.isEmpty else { return }
        strokes.append(stroke)
        redoStrokes.removeAll()
    }

    func undoStroke() {
        guard let last = strokes.popLast() else { return }
        redoStrokes.append(last)
    }

    func redoStroke() {
        guard let last = redoStrokes.popLast() else { return }
        strokes.append(last)
    }

    func clearStrokes() {
        guard !strokes.isEmpty else { return }
        redoStrokes = Array(strokes.reversed()) + redoStrokes
        strokes.removeAll()
    }

    func setImportedData(_ data: Data) {
        importedOriginalData = data
        errorMessage = nil
        importedImage = SignatureImageRenderer.prepareImportedImage(data: data, removeBackground: removeImportedBackground)
        if importedImage == nil {
            errorMessage = "Could not read that image. Choose a PNG or JPEG with a visible signature."
        }
    }

    func reprocessImportedImage() {
        guard let data = importedOriginalData else { return }
        errorMessage = nil
        importedImage = SignatureImageRenderer.prepareImportedImage(data: data, removeBackground: removeImportedBackground)
        if importedImage == nil && removeImportedBackground {
            errorMessage = "No ink remained after background removal. Turn it off or choose another image."
        }
    }

    func showError(_ message: String) {
        errorMessage = message
    }

    // MARK: - Local library

    func refreshSavedSignatures() {
        savedSignatures = store.list()
        var images: [UUID: NSImage] = [:]
        for record in savedSignatures {
            if let data = store.imageData(for: record), let image = NSImage(data: data) {
                images[record.id] = image
            }
        }
        savedImages = images
    }

    func useSavedSignature(_ record: SignatureRecord) {
        guard let data = store.imageData(for: record), let image = NSImage(data: data) else {
            errorMessage = "That saved signature could not be loaded."
            return
        }
        errorMessage = nil
        draftImage = image
        draftPNGData = data
        draftFromSavedSignature = true
        saveSignatureForFuture = false
        stage = .preview
    }

    func renameSavedSignature(_ record: SignatureRecord, to name: String) {
        do {
            _ = try store.rename(id: record.id, to: name)
            errorMessage = nil
            refreshSavedSignatures()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func deleteSavedSignature(_ record: SignatureRecord) {
        do {
            try store.delete(id: record.id)
            errorMessage = nil
            refreshSavedSignatures()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    // MARK: - Preview and confirmation

    func preparePreview() {
        errorMessage = nil
        let image: NSImage?
        switch mode {
        case .draw:
            image = SignatureImageRenderer.renderStrokes(strokes)
        case .type:
            image = SignatureImageRenderer.renderTyped(typedName, fontFamily: selectedFontFamily, fontSize: 160)
        case .importImage:
            image = importedImage
        }
        guard let image, let data = SignatureImageRenderer.pngData(from: image) else {
            errorMessage = "Create a signature first — draw, type a name, or import an image."
            return
        }
        draftImage = image
        draftPNGData = data
        draftFromSavedSignature = false
        if saveName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            let typed = typedName.trimmingCharacters(in: .whitespacesAndNewlines)
            saveName = typed.isEmpty ? "My Signature" : typed
        }
        saveSignatureForFuture = false
        stage = .preview
    }

    func backFromPreview() {
        errorMessage = nil
        stage = .create
    }

    func confirmSignature() {
        errorMessage = nil
        guard let image = draftImage, let data = draftPNGData else {
            errorMessage = "Create and preview a signature before placing it."
            return
        }
        guard let document = pdfDocument else {
            errorMessage = "Could not read the PDF."
            return
        }
        guard !document.isLocked else {
            errorMessage = "This PDF is password-protected. Unlock it before signing."
            return
        }
        guard pageCount > 0 else {
            errorMessage = "This PDF has no pages to sign."
            return
        }
        if saveSignatureForFuture && !draftFromSavedSignature {
            do {
                _ = try store.save(data: data, name: saveName)
                refreshSavedSignatures()
            } catch {
                errorMessage = "Could not save this signature locally: \(error.localizedDescription)"
                return
            }
        }
        signaturePNGData = data
        let aspect = image.size.height / max(1, image.size.width)
        signatureAspect = max(0.02, aspect)
        placements.removeAll()
        currentPageIndex = 0
        zoom = 1.0
        pageImages.removeAll()
        stage = .place
        loadPageImageIfNeeded(for: 0)
    }

    // MARK: - Placement

    func displaySize(forPage pageIndex: Int) -> CGSize {
        guard let page = pdfDocument?.page(at: pageIndex) else { return CGSize(width: 612, height: 792) }
        return PDFSignatureGeometry.displaySize(pageBounds: page.bounds(for: .mediaBox), rotation: page.rotation)
    }

    func pageAspect(forPage pageIndex: Int) -> CGFloat {
        let size = displaySize(forPage: pageIndex)
        return size.width / max(1, size.height)
    }

    func pageImage(for pageIndex: Int) -> NSImage? {
        pageImages[pageIndex]
    }

    func loadPageImageIfNeeded(for requested: Int? = nil) {
        let pageIndex = requested ?? currentPageIndex
        guard pageImages[pageIndex] == nil,
              let page = pdfDocument?.page(at: pageIndex) else { return }
        let display = displaySize(forPage: pageIndex)
        let maxDimension = max(display.width, display.height)
        let scale = min(2.5, 2400 / max(1, maxDimension))
        let target = NSSize(width: max(1, display.width * scale), height: max(1, display.height * scale))
        let thumbnail = page.thumbnail(of: target, for: .mediaBox)
        pageImages[pageIndex] = thumbnail
    }

    func setPlacement(centeredAt point: CGPoint, page pageIndex: Int) {
        guard signaturePNGData != nil, pdfDocument?.page(at: pageIndex) != nil else { return }
        let normalized = CGPoint(x: max(0, min(1, point.x)), y: max(0, min(1, point.y)))
        placements[pageIndex] = SignaturePlacementMath.initialRect(
            centeredAt: normalized,
            pageAspect: pageAspect(forPage: pageIndex),
            signatureAspect: signatureAspect
        )
    }

    func ghostRect(centeredAt point: CGPoint, page pageIndex: Int) -> CGRect {
        SignaturePlacementMath.initialRect(
            centeredAt: CGPoint(x: max(0, min(1, point.x)), y: max(0, min(1, point.y))),
            pageAspect: pageAspect(forPage: pageIndex),
            signatureAspect: signatureAspect
        )
    }

    func updatePlacement(_ rect: CGRect, on page: Int) {
        placements[page] = SignaturePlacementMath.clamp(rect)
    }

    func removePlacement(on page: Int) {
        placements.removeValue(forKey: page)
    }

    func applySignature(to outputURL: URL) async throws -> URL {
        guard let png = signaturePNGData else {
            throw ProcessingError.failed("Create and confirm a signature first.")
        }
        guard !placements.isEmpty else {
            throw ProcessingError.failed("Place the signature on at least one page before applying it.")
        }
        let list = placements.map { SignaturePlacement(pageIndex: $0.key, rect: $0.value) }
        let source = pdfURL
        return try await Task.detached(priority: .userInitiated) {
            try PDFSignatureService.applySignature(to: source, signaturePNG: png,
                                                   placements: list, outputURL: outputURL)
        }.value
    }
}
