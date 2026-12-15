import QuickCastCore
import SwiftUI
import AppKit
import PDFKit
import UniformTypeIdentifiers

struct SignatureFlowView: View {
    @StateObject private var model: SignatureFlowModel
    let onFinish: (URL?) -> Void
    @State private var isApplying = false

    init(pdfURL: URL, onFinish: @escaping (URL?) -> Void) {
        self.onFinish = onFinish
        _model = StateObject(wrappedValue: SignatureFlowModel(pdfURL: pdfURL))
    }

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider()
            currentStage
        }
        .frame(minWidth: 820, minHeight: 600)
        .background(Color(nsColor: .windowBackgroundColor))
        .onAppear { model.refreshSavedSignatures() }
    }

    private var stepNumber: Int {
        switch model.stage {
        case .create: return 1
        case .preview: return 2
        case .place: return 3
        }
    }

    private var title: String {
        switch model.stage {
        case .create: return "Create Your Signature"
        case .preview: return "Preview Signature"
        case .place: return "Place Signature on Document"
        }
    }

    private var subtitle: String {
        switch model.stage {
        case .create: return "Draw, type, or import a signature. It stays on this Mac."
        case .preview: return "Check the signature before placing it on the document."
        case .place: return "Click the page to place, drag to move, and drag a corner to resize. The original PDF is never changed."
        }
    }

    private var header: some View {
        HStack(alignment: .firstTextBaseline) {
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(.title2.weight(.semibold))
                Text(subtitle).font(.callout).foregroundStyle(.secondary)
            }
            Spacer()
            Text("Step \(stepNumber) of 3")
                .font(.caption)
                .foregroundStyle(.secondary)
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(Capsule().stroke(Color.secondary.opacity(0.3)))
        }
        .padding(.horizontal, 20)
        .padding(.top, 16)
        .padding(.bottom, 12)
    }

    @ViewBuilder
    private var currentStage: some View {
        switch model.stage {
        case .create: createStage
        case .preview: previewStage
        case .place: placementStage
        }
    }

    private var errorText: some View {
        Group {
            if let error = model.errorMessage {
                Label(error, systemImage: "exclamationmark.triangle.fill")
                    .font(.callout)
                    .foregroundStyle(.red)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    // MARK: - Step 1: Create

    private var createStage: some View {
        VStack(alignment: .leading, spacing: 14) {
            if !model.savedSignatures.isEmpty { savedSignatureSection }
            HStack {
                Picker("Method", selection: $model.mode) {
                    ForEach(SignatureFlowModel.CreationMode.allCases) { mode in
                        Text(mode.title).tag(mode)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .frame(width: 320)
                Spacer()
            }
            editor
            errorText
            Spacer(minLength: 0)
            HStack {
                Button("Cancel") { onFinish(nil) }
                    .keyboardShortcut(.cancelAction)
                Spacer()
                Button("Preview Signature") { model.preparePreview() }
                    .buttonStyle(.borderedProminent)
                    .disabled(!model.hasDraftContent)
                    .keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
    }

    private var savedSignatureSection: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Saved Signatures").font(.headline)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(alignment: .top, spacing: 12) {
                    ForEach(model.savedSignatures) { record in
                        savedSignatureCard(record)
                    }
                }
                .padding(.vertical, 2)
            }
            .frame(height: 100)
        }
    }

    private func savedSignatureCard(_ record: SignatureRecord) -> some View {
        VStack(spacing: 4) {
            Button {
                model.useSavedSignature(record)
            } label: {
                ZStack {
                    RoundedRectangle(cornerRadius: 6).fill(Color.white)
                    if let image = model.savedImages[record.id] {
                        Image(nsImage: image)
                            .resizable()
                            .scaledToFit()
                            .padding(4)
                    } else {
                        Image(systemName: "scribble.variable").foregroundStyle(.secondary)
                    }
                }
                .frame(width: 126, height: 46)
                .clipShape(RoundedRectangle(cornerRadius: 6))
                .overlay(RoundedRectangle(cornerRadius: 6).stroke(Color.secondary.opacity(0.25)))
            }
            .buttonStyle(.plain)
            .help("Use this saved signature")
            HStack(spacing: 4) {
                Text(record.name)
                    .font(.caption)
                    .lineLimit(1)
                    .frame(maxWidth: 88, alignment: .leading)
                Menu {
                    Button("Rename…") { promptRename(record) }
                    Button("Delete", role: .destructive) { confirmDelete(record) }
                } label: {
                    Image(systemName: "ellipsis.circle")
                }
                .menuStyle(.borderlessButton)
                .fixedSize()
            }
        }
        .frame(width: 132)
    }

    @ViewBuilder
    private var editor: some View {
        switch model.mode {
        case .draw:
            VStack(alignment: .leading, spacing: 8) {
                SignatureCanvasView(strokes: model.strokes) { stroke in
                    model.addStroke(stroke)
                }
                .frame(height: 230)
                .clipShape(RoundedRectangle(cornerRadius: 10))
                .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color.secondary.opacity(0.35)))
                HStack(spacing: 8) {
                    Button("Clear") { model.clearStrokes() }.disabled(!model.canUndo)
                    Button("Undo") { model.undoStroke() }.disabled(!model.canUndo)
                    Button("Redo") { model.redoStroke() }.disabled(!model.canRedo)
                    Spacer()
                    Text("Draw with your mouse or trackpad. Pressure is used when available.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
        case .type:
            VStack(alignment: .leading, spacing: 10) {
                TextField("Type your name", text: $model.typedName)
                    .textFieldStyle(.roundedBorder)
                    .font(.title3)
                    .frame(maxWidth: 460)
                Text("Choose a handwriting style").font(.caption).foregroundStyle(.secondary)
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 10) {
                        ForEach(model.fontFamilies, id: \.self) { family in
                            fontPreviewButton(family)
                        }
                    }
                    .padding(.vertical, 2)
                }
                Spacer(minLength: 0)
            }
        case .importImage:
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 14) {
                    Button("Choose PNG or JPEG…") { chooseImportedImage() }
                    Toggle("Remove background", isOn: $model.removeImportedBackground)
                        .onChange(of: model.removeImportedBackground) { _, _ in
                            model.reprocessImportedImage()
                        }
                }
                ZStack {
                    SignatureCheckerboard()
                    if let image = model.importedImage {
                        Image(nsImage: image).resizable().scaledToFit().padding(14)
                    } else {
                        VStack(spacing: 6) {
                            Image(systemName: "photo").font(.title2).foregroundStyle(.secondary)
                            Text("No image selected").font(.callout).foregroundStyle(.secondary)
                        }
                    }
                }
                .frame(height: 230)
                .clipShape(RoundedRectangle(cornerRadius: 10))
                .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color.secondary.opacity(0.35)))
                Text("PNG or JPEG. Background removal works best on dark ink over light paper.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private func fontPreviewButton(_ family: String) -> some View {
        let selected = model.selectedFontFamily == family
        let sample = model.typedName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? "Signature" : model.typedName
        let font = SignatureFontCatalog.nsFont(family: family, size: 30) ?? NSFont.systemFont(ofSize: 30)
        return Button {
            model.selectedFontFamily = family
        } label: {
            VStack(spacing: 4) {
                Text(sample)
                    .font(Font(font))
                    .lineLimit(1)
                    .minimumScaleFactor(0.55)
                    .frame(width: 140, height: 50)
                Text(family)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            .padding(8)
            .background(RoundedRectangle(cornerRadius: 8)
                .fill(selected ? Color.accentColor.opacity(0.14) : Color(nsColor: .controlBackgroundColor)))
            .overlay(RoundedRectangle(cornerRadius: 8)
                .stroke(selected ? Color.accentColor : Color.secondary.opacity(0.25), lineWidth: selected ? 1.5 : 1))
        }
        .buttonStyle(.plain)
        .help(family)
    }

    // MARK: - Step 2: Preview

    private var previewStage: some View {
        VStack(spacing: 14) {
            ZStack {
                SignatureCheckerboard()
                if let image = model.draftImage {
                    Image(nsImage: image).resizable().scaledToFit().padding(26)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .frame(height: 230)
            .clipShape(RoundedRectangle(cornerRadius: 10))
            .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color.secondary.opacity(0.35)))
            Text("Transparent background · visual signature only")
                .font(.caption)
                .foregroundStyle(.secondary)
            if !model.draftFromSavedSignature {
                VStack(alignment: .leading, spacing: 6) {
                    Toggle("Save this signature for future use", isOn: $model.saveSignatureForFuture)
                    if model.saveSignatureForFuture {
                        TextField("Signature name", text: $model.saveName)
                            .textFieldStyle(.roundedBorder)
                            .frame(width: 320)
                    }
                    Text("Saved only in this Mac's Application Support folder. It is never uploaded.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: 480, alignment: .leading)
            } else {
                Text("Using a saved signature")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            errorText
            Spacer(minLength: 0)
            HStack {
                Button("Back") { model.backFromPreview() }
                Button("Cancel") { onFinish(nil) }
                    .keyboardShortcut(.cancelAction)
                Spacer()
                Button("Confirm Signature") { model.confirmSignature() }
                    .buttonStyle(.borderedProminent)
                    .keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
    }

    // MARK: - Step 3: Place and apply

    private var placementStage: some View {
        VStack(spacing: 12) {
            HStack(spacing: 10) {
                Button("Previous") { movePage(-1) }
                    .disabled(model.currentPageIndex <= 0)
                Text("Page \(model.currentPageIndex + 1) of \(max(1, model.pageCount))")
                    .font(.callout)
                    .monospacedDigit()
                Button("Next") { movePage(1) }
                    .disabled(model.currentPageIndex >= max(0, model.pageCount - 1))
                Spacer()
                Text("Zoom").font(.caption)
                Slider(value: $model.zoom, in: 0.5...2.0)
                    .frame(width: 150)
                Text("\(Int((model.zoom * 100).rounded()))%")
                    .font(.caption)
                    .monospacedDigit()
                    .frame(width: 42, alignment: .trailing)
            }
            Text("Click the page to place your signature. Drag the signature to move it, or drag a corner handle to resize; aspect ratio is kept.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .leading)
            PDFPlacementView(model: model)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            errorText
            HStack(spacing: 10) {
                Button("Cancel") { onFinish(nil) }
                    .keyboardShortcut(.cancelAction)
                if model.placements[model.currentPageIndex] != nil {
                    Button("Remove from This Page") {
                        model.removePlacement(on: model.currentPageIndex)
                    }
                }
                Spacer()
                if isApplying { ProgressView().controlSize(.small) }
                Button(isApplying ? "Applying…" : "Apply Signature") { applySignature() }
                    .buttonStyle(.borderedProminent)
                    .disabled(model.placements.isEmpty || isApplying)
                    .keyboardShortcut(.defaultAction)
            }
        }
        .padding(16)
    }

    private func movePage(_ delta: Int) {
        let target = model.currentPageIndex + delta
        guard target >= 0, target < model.pageCount else { return }
        model.currentPageIndex = target
        model.loadPageImageIfNeeded(for: target)
    }

    // MARK: - Actions

    private func chooseImportedImage() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.png, .jpeg]
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        NSApp.activate(ignoringOtherApps: true)
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            model.setImportedData(try Data(contentsOf: url))
        } catch {
            model.showError("Could not read image: \(error.localizedDescription)")
        }
    }

    private func promptRename(_ record: SignatureRecord) {
        let alert = NSAlert()
        alert.messageText = "Rename Signature"
        alert.informativeText = "Choose a name for this saved signature."
        alert.addButton(withTitle: "Rename")
        alert.addButton(withTitle: "Cancel")
        let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 240, height: 24))
        field.stringValue = record.name
        alert.accessoryView = field
        alert.window.initialFirstResponder = field
        if alert.runModal() == .alertFirstButtonReturn {
            model.renameSavedSignature(record, to: field.stringValue)
        }
    }

    private func confirmDelete(_ record: SignatureRecord) {
        let alert = NSAlert()
        alert.messageText = "Delete “\(record.name)”?"
        alert.informativeText = "The signature will be removed from this Mac. This cannot be undone."
        alert.addButton(withTitle: "Delete")
        alert.addButton(withTitle: "Cancel")
        if alert.runModal() == .alertFirstButtonReturn {
            model.deleteSavedSignature(record)
        }
    }

    private func applySignature() {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.pdf]
        panel.nameFieldStringValue = model.pdfURL.deletingPathExtension().lastPathComponent + "_signed.pdf"
        panel.directoryURL = model.pdfURL.deletingLastPathComponent()
        panel.canCreateDirectories = true
        panel.isExtensionHidden = false
        NSApp.activate(ignoringOtherApps: true)
        guard panel.runModal() == .OK, let output = panel.url else { return }
        isApplying = true
        model.errorMessage = nil
        Task {
            do {
                let result = try await model.applySignature(to: output)
                isApplying = false
                onFinish(result)
            } catch {
                isApplying = false
                model.showError(error.localizedDescription)
            }
        }
    }
}

// MARK: - Placement canvas

private struct PDFPlacementView: View {
    @ObservedObject var model: SignatureFlowModel
    @State private var hoverPoint: CGPoint?
    @State private var moveStart: CGRect?
    @State private var resizeStart: CGRect?

    var body: some View {
        GeometryReader { geo in
            let display = model.displaySize(forPage: model.currentPageIndex)
            let aspect = display.width / max(1, display.height)
            let availableHeight = max(220, geo.size.height - 8)
            let baseHeight = min(availableHeight, 540)
            let pageHeight = baseHeight * model.zoom
            let pageWidth = pageHeight * aspect
            ScrollView([.horizontal, .vertical]) {
                ZStack(alignment: .topLeading) {
                    if let image = model.pageImage(for: model.currentPageIndex) {
                        Image(nsImage: image)
                            .resizable()
                            .interpolation(.high)
                            .frame(width: pageWidth, height: pageHeight)
                    } else {
                        ZStack {
                            Color.white
                            ProgressView()
                        }
                        .frame(width: pageWidth, height: pageHeight)
                    }
                    Color.clear
                        .frame(width: pageWidth, height: pageHeight)
                        .contentShape(Rectangle())
                        .gesture(
                            DragGesture(minimumDistance: 0, coordinateSpace: .named("page"))
                                .onEnded { value in
                                    guard abs(value.translation.width) < 5, abs(value.translation.height) < 5 else { return }
                                    model.setPlacement(
                                        centeredAt: CGPoint(x: value.location.x / pageWidth, y: value.location.y / pageHeight),
                                        page: model.currentPageIndex
                                    )
                                }
                        )
                    if let rect = model.placements[model.currentPageIndex] {
                        signatureOverlay(rect: rect, pageWidth: pageWidth, pageHeight: pageHeight)
                    } else if let hover = hoverPoint {
                        ghostOverlay(
                            rect: model.ghostRect(
                                centeredAt: CGPoint(x: hover.x / pageWidth, y: hover.y / pageHeight),
                                page: model.currentPageIndex
                            ),
                            pageWidth: pageWidth, pageHeight: pageHeight
                        )
                    }
                }
                .frame(width: pageWidth, height: pageHeight)
                .coordinateSpace(name: "page")
                .onContinuousHover { phase in
                    switch phase {
                    case .active(let location): hoverPoint = location
                    case .ended: hoverPoint = nil
                    }
                }
                .frame(minWidth: geo.size.width, minHeight: geo.size.height, alignment: .center)
            }
            .task(id: model.currentPageIndex) {
                model.loadPageImageIfNeeded(for: model.currentPageIndex)
            }
            .onChange(of: model.currentPageIndex) { _, _ in
                hoverPoint = nil
                moveStart = nil
                resizeStart = nil
            }
        }
        .background(Color(nsColor: .underPageBackgroundColor))
        .clipShape(RoundedRectangle(cornerRadius: 8))
        .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color.secondary.opacity(0.25)))
    }

    @ViewBuilder
    private func signatureOverlay(rect: CGRect, pageWidth: CGFloat, pageHeight: CGFloat) -> some View {
        let pageIndex = model.currentPageIndex
        let width = rect.width * pageWidth
        let height = rect.height * pageHeight
        let center = CGPoint(x: rect.midX * pageWidth, y: rect.midY * pageHeight)
        ZStack {
            if let image = model.draftImage {
                Image(nsImage: image)
                    .resizable()
                    .scaledToFit()
                    .frame(width: width, height: height)
                    .contentShape(Rectangle())
                    .gesture(
                        DragGesture(minimumDistance: 0, coordinateSpace: .named("page"))
                            .onChanged { value in
                                if moveStart == nil { moveStart = model.placements[pageIndex] }
                                guard let start = moveStart else { return }
                                let moved = SignaturePlacementMath.move(
                                    start,
                                    delta: CGSize(width: value.translation.width / pageWidth,
                                                  height: value.translation.height / pageHeight)
                                )
                                model.updatePlacement(moved, on: pageIndex)
                            }
                            .onEnded { _ in moveStart = nil }
                    )
            }
            RoundedRectangle(cornerRadius: 2)
                .stroke(Color.accentColor, style: StrokeStyle(lineWidth: 1.5, dash: [5, 3]))
                .frame(width: width, height: height)
                .allowsHitTesting(false)
            ForEach(SignatureResizeHandle.allCases, id: \.self) { handle in
                resizeHandleView(handle, rect: rect, pageWidth: pageWidth, pageHeight: pageHeight, pageIndex: pageIndex)
            }
        }
        .frame(width: width, height: height)
        .position(center)
    }

    private func resizeHandleView(_ handle: SignatureResizeHandle, rect: CGRect,
                                  pageWidth: CGFloat, pageHeight: CGFloat, pageIndex: Int) -> some View {
        let width = rect.width * pageWidth
        let height = rect.height * pageHeight
        let x: CGFloat = (handle == .topLeft || handle == .bottomLeft) ? 0 : width
        let y: CGFloat = (handle == .topLeft || handle == .topRight) ? 0 : height
        return Circle()
            .fill(Color.white)
            .overlay(Circle().stroke(Color.accentColor, lineWidth: 1.5))
            .frame(width: 12, height: 12)
            .contentShape(Rectangle().inset(by: -8))
            .position(x: x, y: y)
            .gesture(
                DragGesture(minimumDistance: 0, coordinateSpace: .named("page"))
                    .onChanged { value in
                        if resizeStart == nil { resizeStart = model.placements[pageIndex] }
                        guard let start = resizeStart else { return }
                        let updated = SignaturePlacementMath.resize(
                            start, handle: handle,
                            translation: CGSize(width: value.translation.width / pageWidth,
                                                height: value.translation.height / pageHeight),
                            pageAspect: pageWidth / max(1, pageHeight),
                            signatureAspect: model.signatureAspect
                        )
                        model.updatePlacement(updated, on: pageIndex)
                    }
                    .onEnded { _ in resizeStart = nil }
            )
    }

    @ViewBuilder
    private func ghostOverlay(rect: CGRect, pageWidth: CGFloat, pageHeight: CGFloat) -> some View {
        let width = rect.width * pageWidth
        let height = rect.height * pageHeight
        if let image = model.draftImage {
            Image(nsImage: image)
                .resizable()
                .scaledToFit()
                .frame(width: width, height: height)
                .opacity(0.38)
                .overlay(
                    RoundedRectangle(cornerRadius: 2)
                        .stroke(Color.accentColor.opacity(0.8), style: StrokeStyle(lineWidth: 1.5, dash: [4, 3]))
                )
                .allowsHitTesting(false)
                .position(x: rect.midX * pageWidth, y: rect.midY * pageHeight)
        }
    }
}

// MARK: - Drawing surface

private struct SignatureCanvasView: NSViewRepresentable {
    let strokes: [SignatureStroke]
    let onCommit: (SignatureStroke) -> Void

    func makeNSView(context: Context) -> SignatureCanvasNSView {
        let view = SignatureCanvasNSView()
        view.strokes = strokes
        view.onCommit = onCommit
        return view
    }

    func updateNSView(_ nsView: SignatureCanvasNSView, context: Context) {
        nsView.onCommit = onCommit
        if nsView.strokes != strokes { nsView.strokes = strokes }
    }
}

private final class SignatureCanvasNSView: NSView {
    var strokes: [SignatureStroke] = [] {
        didSet { needsDisplay = true }
    }
    var onCommit: ((SignatureStroke) -> Void)?
    private var currentPoints: [SignatureStrokePoint] = []

    override var acceptsFirstResponder: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func mouseDown(with event: NSEvent) {
        window?.makeFirstResponder(self)
        currentPoints = [point(for: event)]
        needsDisplay = true
    }

    override func mouseDragged(with event: NSEvent) {
        let next = point(for: event)
        if let last = currentPoints.last,
           abs(last.x - next.x) < 0.0005, abs(last.y - next.y) < 0.0005 {
            return
        }
        currentPoints.append(next)
        needsDisplay = true
    }

    override func mouseUp(with event: NSEvent) {
        let final = point(for: event)
        if let last = currentPoints.last,
           abs(last.x - final.x) >= 0.0005 || abs(last.y - final.y) >= 0.0005 {
            currentPoints.append(final)
        }
        if !currentPoints.isEmpty {
            let stroke = SignatureStroke(points: currentPoints)
            currentPoints.removeAll()
            onCommit?(stroke)
        }
        needsDisplay = true
    }

    private func point(for event: NSEvent) -> SignatureStrokePoint {
        let location = convert(event.locationInWindow, from: nil)
        let x = max(0, min(1, location.x / max(1, bounds.width)))
        let y = max(0, min(1, 1 - location.y / max(1, bounds.height)))
        let pressure = event.pressure > 0 ? CGFloat(event.pressure) : 0.65
        return SignatureStrokePoint(x: x, y: y, pressure: pressure)
    }

    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)
        NSColor.white.setFill()
        NSBezierPath(rect: bounds).fill()
        guard let context = NSGraphicsContext.current?.cgContext else { return }
        context.saveGState()
        context.setStrokeColor(NSColor.black.cgColor)
        context.setFillColor(NSColor.black.cgColor)
        context.setLineCap(.round)
        context.setLineJoin(.round)
        let baseWidth = max(2, bounds.height * 0.021)
        for stroke in strokes { draw(stroke, in: context, baseWidth: baseWidth) }
        if !currentPoints.isEmpty {
            draw(SignatureStroke(points: currentPoints), in: context, baseWidth: baseWidth)
        }
        context.restoreGState()
    }

    private func draw(_ stroke: SignatureStroke, in context: CGContext, baseWidth: CGFloat) {
        let points = stroke.points.map { point in
            CGPoint(x: point.x * bounds.width, y: (1 - point.y) * bounds.height)
        }
        guard let first = points.first else { return }
        if points.count == 1 {
            let dot = baseWidth * (0.45 + 1.2 * stroke.points[0].pressure)
            context.fillEllipse(in: CGRect(x: first.x - dot / 2, y: first.y - dot / 2, width: dot, height: dot))
            return
        }
        for index in 1..<points.count {
            let p0 = points[index - 1], p1 = points[index]
            let pressure = (stroke.points[index - 1].pressure + stroke.points[index].pressure) / 2
            context.setLineWidth(baseWidth * (0.45 + 1.2 * pressure))
            context.beginPath()
            context.move(to: p0)
            context.addLine(to: p1)
            context.strokePath()
        }
    }
}

// MARK: - Checkerboard preview background

private struct SignatureCheckerboard: View {
    var body: some View {
        Canvas { context, size in
            let square: CGFloat = 12
            let columns = Int(ceil(size.width / square))
            let rows = Int(ceil(size.height / square))
            for row in 0..<rows {
                for column in 0..<columns {
                    let color = (row + column).isMultiple(of: 2) ? Color(white: 0.93) : Color(white: 0.82)
                    let rect = CGRect(x: CGFloat(column) * square, y: CGFloat(row) * square,
                                      width: square, height: square)
                    context.fill(Path(rect), with: .color(color))
                }
            }
        }
        .background(Color.white)
    }
}
