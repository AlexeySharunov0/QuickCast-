import AppKit
import QuickCastCore

/// Executes ``ActionKind`` values against a set of files (or with no files, for the
/// Quick Tools ring). Every action has a real, local implementation; long-running work
/// is offloaded off the main thread.
@MainActor
final class ActionDispatcher {
    private let keepAwake = KeepAwakeController()
    private let toast = ToastController()

    /// Dispatches a ring item. If the item is a dynamic "convert to X" action, it runs
    /// the conversion engine; otherwise it falls back to the static action handler.
    func perform(item: RingItem, files: [URL]) async {
        if let target = item.convertTarget {
            do {
                try await convert(files: files, to: target)
            } catch {
                toast.show("Error: \(error.localizedDescription)")
            }
            return
        }
        await perform(item.action, files: files)
    }

    private func convert(files: [URL], to target: FileFormat) async throws {
        guard !files.isEmpty else { return }
        let sourceFormats = files.map { FileTypeDetector.specificFormat(of: $0) }
        var notes = Set(sourceFormats.flatMap { ConversionEngine.limitations(from: $0, to: target) })

        // Font preflight for every layout-preserving document conversion. The user must
        // explicitly accept missing fonts, review substitutions, or install legally
        // available fonts from the new warning dialog before conversion starts.
        let fontDocuments = zip(files, sourceFormats).compactMap { url, source -> URL? in
            guard FileFormatRegistry.category(source) == .document,
                  FontPreflightPolicy.requiresFontCheck(from: source, to: target) else { return nil }
            return url
        }
        if !fontDocuments.isEmpty, !(await confirmFonts(for: fontDocuments)) {
            return
        }

        toast.showProgress("Converting…")
        defer { toast.hideProgress() }
        let outputs = try await runOffloaded {
            try files.map { url in
                let source = FileTypeDetector.specificFormat(of: url)
                return try ConversionEngine.convert(url, from: source, to: target)
            }
        }
        revealAndToast(outputs, message: "Converted to \(target.displayName)")

        if !notes.isEmpty {
            Prompts.showMessage(
                "Converted to \(target.displayName)",
                text: notes.sorted().map { "• \($0)" }.joined(separator: "\n")
            )
        }
    }

    private func confirmFonts(for documents: [URL]) async -> Bool {
        let report = (try? await runOffloaded { FontManager.preflightFonts(for: documents) }) ?? FontPreflightReport()
        if !report.hasMissing {
            if !report.acceptedIssues.isEmpty {
                let names = report.acceptedIssues.prefix(3).map { issue in
                    "\(issue.name) → \(issue.proposedSubstitute ?? "system fallback")"
                }.joined(separator: ", ")
                let more = report.acceptedIssues.count > 3 ? " (+" + "\(report.acceptedIssues.count - 3)" + " more)" : ""
                toast.show("Using previously approved font substitutions: \(names)\(more)")
            }
            return true
        }
        var finalReport: FontPreflightReport?
        let decision = await FontWarningPresenter.present(
            report: report,
            install: { current in
                try await self.runOffloaded { FontManager.installAvailableFonts(for: current) }
            },
            recheck: {
                try await self.runOffloaded { FontManager.preflightFonts(for: documents) }
            },
            onDecisionReport: { finalReport = $0 }
        )
        if decision == .proceed {
            FontManager.recordAcceptedSubstitutions(in: finalReport ?? report)
            return true
        }
        return false
    }

    func perform(_ action: ActionKind, files: [URL]) async {
        do {
            switch action {
            // MARK: Custom file utilities (Finder built-ins are intentionally omitted)
            case .convert: break // handled by perform(item:)
            case .extractText: try await extractAllText(files)
            case .fileOrganize: try await organizeFiles(files)
            case .fileShelf:
                FileShelf.shared.add(files)
                FileShelf.shared.toggleWindow()
                toast.show("Added \(files.count) item\(files.count == 1 ? "" : "s") to Shelf")
            case .undoFile: try await undoFileOperation()
            case .documentToPDF: try await convert(files: files, to: .pdf)
            case .documentToTXT: try await convert(files: files, to: .txt)

            // MARK: Image
            case .convertToJPEG: try await convertImages(files, to: .jpeg)
            case .convertToPNG: try await convertImages(files, to: .png)
            case .convertToHEIC: try await convertImages(files, to: .heic)
            case .convertToWebP: try await convertImages(files, to: .webp)
            case .compressImage: try await compressImages(files)
            case .resizeImage: try await resizeImages(files)
            case .cropImage: try await cropImage(files)
            case .removeBackground: try await processImages(files, message: "Background removed") { try ImageProcessingService.removeBackground($0) }
            case .replaceBackground: try await replaceBackground(files)
            case .addShadow: try await processImages(files, message: "Shadow added") { try ImageProcessingService.addShadow($0) }
            case .blurFaces: try await processImages(files, message: "Faces blurred") { try ImageProcessingService.blurFaces($0) }
            case .readQR: await readQR(files)
            case .makeCollage: try await makeCollage(files)
            case .imageMetadata: showImageMetadata(files)
            case .redactImage: try await redactImage(files)
            case .annotateImage: try await annotateImage(files)

            // MARK: PDF
            case .pdfMerge: try await processFiles(files, message: "Merged") { try [PDFProcessingService.merge($0)] }
            case .pdfSplit: try await processFiles(files, message: "Split") { try PDFProcessingService.splitEveryPage($0.first ?? $0[0]) }
            case .pdfReorder: try await reorderPDF(files)
            case .pdfDeletePages: try await deletePDFPages(files)
            case .pdfRotate: try await rotatePDF(files)
            case .pdfCompress: try await processFiles(files, message: "Compressed") { try [PDFProcessingService.compress($0.first ?? $0[0])] }
            case .pdfPageNumbers: try await processFiles(files, message: "Numbered") { try [PDFProcessingService.addPageNumbers($0.first ?? $0[0])] }
            case .pdfSign: try await signPDF(files)
            case .pdfFillForm: try await fillPDFForm(files)
            case .pdfEncrypt: try await encryptPDF(files)
            case .pdfToImages: try await processFiles(files, message: "Converted to images") { try PDFProcessingService.toImages($0.first ?? $0[0]) }
            case .pdfFromImages: try await processFiles(files, message: "Converted to PDF") { try [PDFProcessingService.fromImages($0)] }
            case .pdfExtractText: await pdfText(files, ocr: false)
            case .pdfOCR: await pdfText(files, ocr: true)

            // MARK: Video
            case .videoConvertMP4: try await processVideos(files, message: "Converted") { try VideoProcessingService.convert($0, to: .mp4) }
            case .videoConvertMOV: try await processVideos(files, message: "Converted") { try VideoProcessingService.convert($0, to: .mov) }
            case .videoCompress: try await processVideos(files, message: "Compressed") { try VideoProcessingService.compress($0) }
            case .videoTrim: try await trimVideo(files)
            case .videoSplit: try await splitVideo(files)
            case .videoMerge: try await processFiles(files, message: "Merged") { try [VideoProcessingService.merge($0)] }
            case .videoSpeed: try await speedVideo(files)
            case .videoExtractAudio: try await processVideos(files, message: "Audio extracted") { try VideoProcessingService.extractAudio($0) }
            case .videoRemoveAudio: try await processVideos(files, message: "Audio removed") { try VideoProcessingService.removeAudio($0) }
            case .videoFrames: try await extractFrames(files)
            case .videoGIF: try await videoGIF(files)

            // MARK: Audio
            case .audioConvertM4A: try await processAudio(files, message: "Converted") { try AudioProcessingService.convert($0, to: .m4a) }
            case .audioConvertWAV: try await processAudio(files, message: "Converted") { try AudioProcessingService.convert($0, to: .wav) }
            case .audioConvertAIFF: try await processAudio(files, message: "Converted") { try AudioProcessingService.convert($0, to: .aiff) }
            case .audioTrim: try await trimAudio(files)
            case .audioSplit: try await splitAudio(files)
            case .audioMerge: try await processFiles(files, message: "Merged") { try [AudioProcessingService.merge($0)] }
            case .audioSpeed: try await speedAudio(files)
            case .audioExtract: try await processAudio(files, message: "Audio extracted") { try AudioProcessingService.extractFromVideo($0) }

            // MARK: Quick tools (only features macOS does not provide natively)
            case .keepAwake:
                keepAwake.toggle()
                toast.show(keepAwake.isActive ? "Keep Awake: On" : "Keep Awake: Off")
            case .cleanKeyboard: CleanKeyboardController.shared.toggle()
            case .clipboardHistory: ClipboardController.shared.toggleWindow()
            }
        } catch {
            toast.show("Error: \(error.localizedDescription)")
        }
    }

    // MARK: - Generic offload helpers

    private func runOffloaded<T>(_ work: @escaping () throws -> T) async throws -> T {
        try await Task.detached(priority: .userInitiated) { try work() }.value
    }

    private func revealAndToast(_ outputs: [URL], message: String) {
        if SettingsStore.shared.revealOnConvert {
            NSWorkspace.shared.activateFileViewerSelecting(outputs)
        }
        toast.show(outputs.count == 1 ? message : "\(message) (\(outputs.count) files)")
    }

    /// Runs a per-file operation that produces one output per input.
    private func processFiles(_ files: [URL], message: String, op: @escaping ([URL]) throws -> [URL]) async throws {
        guard !files.isEmpty else { return }
        let outputs = try await runOffloaded { try op(files) }
        revealAndToast(outputs, message: message)
    }

    private func processImages(_ files: [URL], message: String, op: @escaping (URL) throws -> URL) async throws {
        guard !files.isEmpty else { return }
        let outputs = try await runOffloaded { try files.map { try op($0) } }
        revealAndToast(outputs, message: message)
    }

    private func processVideos(_ files: [URL], message: String, op: @escaping (URL) throws -> URL) async throws {
        guard !files.isEmpty else { return }
        toast.showProgress("Processing video…")
        defer { toast.hideProgress() }
        let outputs = try await runOffloaded { try files.map { try op($0) } }
        revealAndToast(outputs, message: message)
    }

    private func processAudio(_ files: [URL], message: String, op: @escaping (URL) throws -> URL) async throws {
        guard !files.isEmpty else { return }
        toast.showProgress("Processing audio…")
        defer { toast.hideProgress() }
        let outputs = try await runOffloaded { try files.map { try op($0) } }
        revealAndToast(outputs, message: message)
    }

    // MARK: - File actions

    private func extractAllText(_ files: [URL]) async throws {
        guard !files.isEmpty else { return }
        toast.showProgress("Extracting text…")
        defer { toast.hideProgress() }
        let result = try await runOffloaded { TextExtractionService.extractBatch(files) }
        if !result.outputs.isEmpty {
            revealAndToast(result.outputs, message: "Text extracted")
        }
        if !result.failures.isEmpty {
            Prompts.showMessage("Some files could not be extracted", text: result.failures.joined(separator: "\n"))
        } else if result.outputs.isEmpty {
            toast.show("No text was extracted")
        }
    }

    private func organizeFiles(_ files: [URL]) async throws {
        guard let dir = Prompts.chooseDirectory() else { return }
        let plan = FileOperationsService.planOrganize(files, into: dir, by: .type)
        let preview = plan.map { "\($0.key.lastPathComponent) → \($0.value.deletingLastPathComponent().lastPathComponent)/" }.joined(separator: "\n")
        guard Prompts.confirm("Organize Files", question: "This will move \(files.count) files into type folders:\n\n\(preview)") else { return }
        let outputs = try await runOffloaded { try FileOperationsService.organize(files, into: dir, by: .type) }
        for (source, destination) in zip(files, outputs) {
            FileUndoManager.shared.push(source: source, destination: destination)
        }
        revealAndToast(outputs, message: "Organized")
    }

    private func undoFileOperation() async throws {
        guard let record = FileUndoManager.shared.pop() else {
            toast.show("Nothing to undo")
            return
        }
        let outputs = try await runOffloaded {
            try FileManager.default.moveItem(at: record.destination, to: record.source)
            return [record.source]
        }
        revealAndToast(outputs, message: "Undone")
    }

    // MARK: - Image actions

    private func convertImages(_ files: [URL], to format: OutputImageFormat) async throws {
        let outputs = try await runOffloaded { try ImageProcessingService.convert(files, to: format) }
        revealAndToast(outputs, message: "Converted")
    }

    private func compressImages(_ files: [URL]) async throws {
        guard let quality = Prompts.askQuality() else { return }
        let outputs = try await runOffloaded { try ImageProcessingService.compress(files, quality: quality) }
        revealAndToast(outputs, message: "Compressed")
    }

    private func resizeImages(_ files: [URL]) async throws {
        var width: Int?, height: Int?
        if let wText = Prompts.askText("Resize", question: "New width in pixels (leave empty to specify height):"),
           let w = Int(wText), w > 0 {
            width = w
        } else if let hText = Prompts.askText("Resize", question: "New height in pixels:"),
                  let h = Int(hText), h > 0 {
            height = h
        } else {
            return
        }
        let outputs = try await runOffloaded { try ImageProcessingService.resize(files, width: width, height: height) }
        revealAndToast(outputs, message: "Resized")
    }

    private func cropImage(_ files: [URL]) async throws {
        guard let file = files.first else { return }
        guard let image = NSImage(contentsOf: file) else {
            toast.show("Could not read image")
            return
        }
        guard let rect = await CropEditorController.requestRect(for: image) else { return }
        let outputs = try await runOffloaded { try [ImageProcessingService.crop(file, rect: rect)] }
        revealAndToast(outputs, message: "Cropped")
    }

    private func replaceBackground(_ files: [URL]) async throws {
        guard let hex = Prompts.askText("Replace Background", question: "Background hex color:", defaultValue: "#FFFFFF") else { return }
        let outputs = try await runOffloaded { try files.map { try ImageProcessingService.replaceBackground($0, hexColor: hex) } }
        revealAndToast(outputs, message: "Background replaced")
    }

    private func readQR(_ files: [URL]) async {
        do {
            let results = try await runOffloaded { try files.flatMap { try ImageProcessingService.extractQR($0) } }
            if results.isEmpty {
                toast.show("No QR codes found")
            } else {
                Prompts.showMessage("QR Codes", text: results.joined(separator: "\n\n"))
            }
        } catch {
            toast.show("Error: \(error.localizedDescription)")
        }
    }

    private func makeCollage(_ files: [URL]) async throws {
        let columns = Int(Prompts.askNumber("Collage", question: "Columns:", defaultValue: 2) ?? 2)
        let outputs = try await runOffloaded { try [ImageProcessingService.collage(files, columns: max(1, columns))] }
        revealAndToast(outputs, message: "Collage created")
    }

    private func showImageMetadata(_ files: [URL]) {
        guard let file = files.first else { return }
        let metadata = ImageProcessingService.metadata(file)
        let text = metadata.sorted { $0.key < $1.key }.map { "\($0.key): \($0.value)" }.joined(separator: "\n")
        Prompts.showMessage("Image Info", text: text.isEmpty ? "No metadata available." : text)
    }

    private func redactImage(_ files: [URL]) async throws {
        guard let file = files.first else { return }
        guard let text = Prompts.askText("Redact", question: "Rectangle as x,y,width,height in percent (e.g. 10,10,30,20):") else { return }
        guard let rect = Self.parseRect(text) else { toast.show("Invalid rectangle"); return }
        let outputs = try await runOffloaded { try [ImageProcessingService.redact(file, rects: [rect])] }
        revealAndToast(outputs, message: "Redacted")
    }

    private func annotateImage(_ files: [URL]) async throws {
        guard let file = files.first else { return }
        guard let text = Prompts.askText("Annotate", question: "Text to draw:") else { return }
        guard let rectText = Prompts.askText("Annotate", question: "Text position x,y,width,height in percent:", defaultValue: "10,10,40,15") else { return }
        guard let rect = Self.parseRect(rectText) else { toast.show("Invalid position"); return }
        let annotation = ImageProcessingService.Annotation(
            kind: .text, rect: rect, text: text, hexColor: SettingsStore.shared.accentColorHex
        )
        let outputs = try await runOffloaded { try [ImageProcessingService.annotate(file, items: [annotation])] }
        revealAndToast(outputs, message: "Annotated")
    }

    private static func parseRect(_ text: String) -> CGRect? {
        let parts = text.split(separator: ",").compactMap { Double($0.trimmingCharacters(in: .whitespaces)) }
        guard parts.count == 4 else { return nil }
        let values = parts.map { CGFloat($0) / 100.0 }
        return CGRect(x: values[0], y: values[1], width: values[2], height: values[3])
    }

    // MARK: - PDF actions

    private func reorderPDF(_ files: [URL]) async throws {
        guard let file = files.first else { return }
        let count = PDFProcessingService.pageCount(file)
        guard let text = Prompts.askText("Reorder", question: "Page order, 1-based (e.g. 3,1,2):") else { return }
        let order = text.split(separator: ",").compactMap { Int($0.trimmingCharacters(in: .whitespaces)) }.map { $0 - 1 }
        guard order.count == count else { toast.show("Expected \(count) page numbers"); return }
        let outputs = try await runOffloaded { try [PDFProcessingService.reorder(file, order: order)] }
        revealAndToast(outputs, message: "Reordered")
    }

    private func deletePDFPages(_ files: [URL]) async throws {
        guard let file = files.first else { return }
        guard let text = Prompts.askText("Delete Pages", question: "Pages to delete, 1-based (e.g. 1,3):") else { return }
        let indices = Set(text.split(separator: ",").compactMap { Int($0.trimmingCharacters(in: .whitespaces)) }.map { $0 - 1 })
        let outputs = try await runOffloaded { try [PDFProcessingService.deletePages(file, indices: indices)] }
        revealAndToast(outputs, message: "Pages deleted")
    }

    private func rotatePDF(_ files: [URL]) async throws {
        guard let file = files.first else { return }
        let angle = Int(Prompts.askNumber("Rotate", question: "Angle (90, 180, -90):", defaultValue: 90) ?? 90)
        let outputs = try await runOffloaded { try [PDFProcessingService.rotate(file, angleDegrees: angle)] }
        revealAndToast(outputs, message: "Rotated")
    }

    private func signPDF(_ files: [URL]) async throws {
        guard let file = files.first else { return }
        guard let signature = Prompts.chooseFile() else { return }
        // Place the signature in the bottom-right of the first page.
        let rect = CGRect(x: 0.6, y: 0.82, width: 0.3, height: 0.1)
        let outputs = try await runOffloaded { try [PDFProcessingService.sign(file, signatureImage: signature, pageIndex: 0, rect: rect)] }
        revealAndToast(outputs, message: "Signed")
    }

    private func fillPDFForm(_ files: [URL]) async throws {
        guard let file = files.first else { return }
        guard let text = Prompts.askText("Fill Form", question: "field=value pairs separated by ; (e.g. Name=Jane;City=Paris):") else { return }
        var values: [String: String] = [:]
        for pair in text.split(separator: ";") {
            let parts = pair.split(separator: "=", maxSplits: 1).map { String($0).trimmingCharacters(in: .whitespaces) }
            if parts.count == 2 { values[parts[0]] = parts[1] }
        }
        let outputs = try await runOffloaded { try [PDFProcessingService.fillForm(file, values: values)] }
        revealAndToast(outputs, message: "Form filled")
    }

    private func encryptPDF(_ files: [URL]) async throws {
        guard let file = files.first else { return }
        guard let password = Prompts.askPassword("Protect PDF"), !password.isEmpty else { return }
        let outputs = try await runOffloaded { try [PDFProcessingService.encrypt(file, password: password)] }
        revealAndToast(outputs, message: "Protected")
    }

    private func pdfText(_ files: [URL], ocr: Bool) async {
        guard let file = files.first else { return }
        do {
            let text = try await runOffloaded {
                try ocr ? PDFProcessingService.ocr(file) : PDFProcessingService.extractText(file)
            }
            Prompts.showMessage(ocr ? "OCR Result" : "Extracted Text", text: text.isEmpty ? "No text found." : text)
        } catch {
            toast.show("Error: \(error.localizedDescription)")
        }
    }

    // MARK: - Video actions

    private func trimVideo(_ files: [URL]) async throws {
        guard let file = files.first else { return }
        guard let start = Prompts.askNumber("Trim", question: "Start (seconds):", defaultValue: 0) else { return }
        guard let end = Prompts.askNumber("Trim", question: "End (seconds):", defaultValue: 10) else { return }
        let outputs = try await runOffloaded { try [VideoProcessingService.trim(file, start: start, end: end)] }
        revealAndToast(outputs, message: "Trimmed")
    }

    private func splitVideo(_ files: [URL]) async throws {
        guard let file = files.first else { return }
        let parts = Int(Prompts.askNumber("Split", question: "Number of parts:", defaultValue: 2) ?? 2)
        let outputs = try await runOffloaded { try VideoProcessingService.split(file, parts: max(2, parts)) }
        revealAndToast(outputs, message: "Split")
    }

    private func speedVideo(_ files: [URL]) async throws {
        guard let file = files.first else { return }
        guard let speed = Prompts.askNumber("Speed", question: "Speed multiplier (e.g. 2 = double, 0.5 = half):", defaultValue: 2) else { return }
        let outputs = try await runOffloaded { try [VideoProcessingService.changeSpeed(file, multiplier: speed)] }
        revealAndToast(outputs, message: "Speed changed")
    }

    private func extractFrames(_ files: [URL]) async throws {
        guard let file = files.first else { return }
        let count = Int(Prompts.askNumber("Frames", question: "Number of frames:", defaultValue: 5) ?? 5)
        let outputs = try await runOffloaded { try VideoProcessingService.extractFrames(file, count: max(1, count)) }
        revealAndToast(outputs, message: "Frames extracted")
    }

    private func videoGIF(_ files: [URL]) async throws {
        guard let file = files.first else { return }
        let outputs = try await runOffloaded { try [VideoProcessingService.toGIF(file)] }
        revealAndToast(outputs, message: "GIF created")
    }

    // MARK: - Audio actions

    private func trimAudio(_ files: [URL]) async throws {
        guard let file = files.first else { return }
        guard let start = Prompts.askNumber("Trim", question: "Start (seconds):", defaultValue: 0) else { return }
        guard let end = Prompts.askNumber("Trim", question: "End (seconds):", defaultValue: 10) else { return }
        let outputs = try await runOffloaded { try [AudioProcessingService.trim(file, start: start, end: end)] }
        revealAndToast(outputs, message: "Trimmed")
    }

    private func splitAudio(_ files: [URL]) async throws {
        guard let file = files.first else { return }
        let parts = Int(Prompts.askNumber("Split", question: "Number of parts:", defaultValue: 2) ?? 2)
        let outputs = try await runOffloaded { try AudioProcessingService.split(file, parts: max(2, parts)) }
        revealAndToast(outputs, message: "Split")
    }

    private func speedAudio(_ files: [URL]) async throws {
        guard let file = files.first else { return }
        guard let speed = Prompts.askNumber("Speed", question: "Speed multiplier:", defaultValue: 2) else { return }
        let outputs = try await runOffloaded { try [AudioProcessingService.changeSpeed(file, multiplier: speed)] }
        revealAndToast(outputs, message: "Speed changed")
    }
}
