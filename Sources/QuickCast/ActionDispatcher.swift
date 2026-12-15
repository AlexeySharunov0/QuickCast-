import AppKit
import PDFKit
import QuickCastCore

/// Executes ``ActionKind`` values against a set of files (or with no files, for the
/// Quick Tools ring). Every action has a real, local implementation; long-running work
/// is offloaded off the main thread.
@MainActor
final class ActionDispatcher {
    private let keepAwake = KeepAwakeController()
    private let toast = ToastController()
    private var textResultController: TextResultWindowController?

    private enum FontConfirmation {
        case cancelled
        case proceedWithAlternatives
        case proceedWithoutReplacement

        var policy: FontConversionPolicy {
            self == .proceedWithoutReplacement ? .noAlternatives : .applyAlternatives
        }
    }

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
        // explicitly choose original installation, confirmed alternatives, or continue
        // without replacement in the missing-font dialog before conversion starts.
        let fontDocuments = zip(files, sourceFormats).compactMap { url, source -> URL? in
            guard FileFormatRegistry.category(source) == .document,
                  FontPreflightPolicy.requiresFontCheck(from: source, to: target) else { return nil }
            return url
        }
        var fontConfirmation: FontConfirmation = .proceedWithAlternatives
        if !fontDocuments.isEmpty {
            fontConfirmation = await confirmFonts(for: fontDocuments)
            if fontConfirmation == .cancelled { return }
        }

        toast.showProgress("Converting…")
        defer { toast.hideProgress() }
        let fontPolicy = fontConfirmation.policy
        let outputs = try await runOffloaded {
            try files.map { url in
                let source = FileTypeDetector.specificFormat(of: url)
                return try ConversionEngine.convert(url, from: source, to: target, fontPolicy: fontPolicy)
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

    private func confirmFonts(for documents: [URL]) async -> FontConfirmation {
        let report = (try? await runOffloaded { FontManager.preflightFonts(for: documents) }) ?? FontPreflightReport()
        if !report.hasMissing {
            if !report.acceptedIssues.isEmpty {
                let names = report.acceptedIssues.prefix(3).map { issue in
                    "\(issue.name) → \(issue.proposedSubstitute ?? "system fallback")"
                }.joined(separator: ", ")
                let more = report.acceptedIssues.count > 3 ? " (+" + "\(report.acceptedIssues.count - 3)" + " more)" : ""
                toast.show("Using previously approved font alternatives: \(names)\(more)")
            }
            return .proceedWithAlternatives
        }
        var finalReport: FontPreflightReport?
        let decision = await FontWarningPresenter.present(
            report: report,
            install: { current in
                try await self.runOffloaded { FontManager.installOriginalFonts(for: current) }
            },
            recheck: {
                try await self.runOffloaded { FontManager.preflightFonts(for: documents) }
            },
            onDecisionReport: { finalReport = $0 }
        )
        switch decision {
        case .installedAndProceed:
            return .proceedWithAlternatives
        case .useAlternatives:
            FontManager.recordAcceptedSubstitutions(in: finalReport ?? report)
            return .proceedWithAlternatives
        case .continueWithoutReplacement:
            return .proceedWithoutReplacement
        case .cancelled:
            return .cancelled
        }
    }

    func perform(_ action: ActionKind, files: [URL]) async {
        do {
            switch action {
            // MARK: Custom file utilities (Finder built-ins are intentionally omitted)
            case .convert: break // handled by perform(item:)
            case .extractText: try await extractAllText(files)
            case .fileShelf:
                FileShelf.shared.add(files)
                FileShelf.shared.toggleWindow()
                toast.show("Added \(files.count) item\(files.count == 1 ? "" : "s") to Shelf")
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
            case .pdfReorder: try await reorderPDF(files)
            case .pdfDeletePages: try await deletePDFPages(files)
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
        struct ExtractionEntry {
            let file: URL
            let result: TextExtractionResult
            let output: URL?
            let saveError: String?
        }
        var entries: [ExtractionEntry] = []
        var failures: [String] = []
        toast.showProgress("Extracting text…")
        defer { toast.hideProgress() }
        for (index, file) in files.enumerated() {
            toast.showProgress(files.count > 1 ? "Extracting text (\(index + 1)/\(files.count))…" : "Extracting text…")
            do {
                let result = try await runOffloaded { try TextExtractionService.extract(from: file) }
                do {
                    let output = try await runOffloaded { try TextExtractionService.saveExtractedText(result.text, for: file) }
                    entries.append(ExtractionEntry(file: file, result: result, output: output, saveError: nil))
                } catch {
                    // Keep the text available in the result window even when the source
                    // folder is read-only; the user can still use Save TXT… elsewhere.
                    entries.append(ExtractionEntry(file: file, result: result, output: nil,
                                                   saveError: error.localizedDescription))
                    failures.append("\(file.lastPathComponent): Text was extracted, but the .txt copy could not be written: \(error.localizedDescription)")
                }
            } catch {
                failures.append("\(file.lastPathComponent): \(error.localizedDescription)")
            }
        }
        guard !entries.isEmpty else {
            if failures.isEmpty {
                toast.show("No text was extracted")
            } else {
                Prompts.showMessage("Text extraction failed", text: failures.joined(separator: "\n"))
            }
            return
        }
        let displayText: String
        if entries.count == 1, let entry = entries.first {
            displayText = entry.result.text
        } else {
            displayText = entries.map { entry in
                let header = "===== \(entry.file.lastPathComponent) · \(entry.result.engine) =====\n"
                return header + entry.result.text
            }.joined(separator: "\n\n")
        }
        var detailLines: [String] = []
        if entries.count == 1, let entry = entries.first {
            let format = FileTypeDetector.specificFormat(of: entry.file)
            detailLines.append("Source: \(entry.file.lastPathComponent) · \(format.displayName) · Engine: \(entry.result.engine)")
            detailLines.append(contentsOf: entry.result.warnings.map { "Warning: \($0)" })
            if let output = entry.output {
                detailLines.append("Saved TXT: \(output.path)")
            } else {
                detailLines.append("TXT was not auto-saved: \(entry.saveError ?? "unknown write error"). Use Save TXT… to choose a location.")
            }
        } else {
            let savedCount = entries.compactMap(\.output).count
            detailLines.append("\(entries.count) files extracted · \(savedCount) .txt files written · \(failures.count) issues")
            let engines = Set(entries.map(\.result.engine)).sorted()
            detailLines.append("Engines: \(engines.joined(separator: ", "))")
            detailLines.append(contentsOf: entries.flatMap { entry in entry.result.warnings.map { "Warning: \($0)" } })
            if savedCount > 0 { detailLines.append("Saved TXT files: \(savedCount) (use Reveal in Finder)") }
        }
        detailLines.append(contentsOf: failures.map { "Failed: \($0)" })
        let title = entries.count == 1
            ? "Extracted Text — \(entries[0].file.lastPathComponent)"
            : "Extracted Text — \(entries.count) files"
        let defaultName = entries.count == 1
            ? entries[0].file.deletingPathExtension().lastPathComponent + ".txt"
            : "extracted-text.txt"
        showTextResult(title: title, details: detailLines.joined(separator: "\n"),
                       text: displayText, outputs: entries.compactMap(\.output),
                       defaultFileName: defaultName,
                       sourceDirectory: files[0].deletingLastPathComponent())
        if !failures.isEmpty {
            Prompts.showMessage("Some files need attention", text: failures.joined(separator: "\n"))
        }
    }

    private func showTextResult(title: String, details: String, text: String, outputs: [URL],
                                defaultFileName: String, sourceDirectory: URL) {
        textResultController?.window?.close()
        let controller = TextResultWindowController(title: title, details: details, text: text,
                                                    outputs: outputs, defaultFileName: defaultFileName,
                                                    sourceDirectory: sourceDirectory)
        controller.onClose = { [weak self, weak controller] in
            if self?.textResultController === controller { self?.textResultController = nil }
        }
        textResultController = controller
        controller.show()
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

    private func signPDF(_ files: [URL]) async throws {
        guard let file = files.first else { return }
        guard let document = PDFDocument(url: file) else {
            Prompts.showMessage("Cannot sign PDF", text: "Could not read \(file.lastPathComponent).")
            return
        }
        guard !document.isLocked else {
            Prompts.showMessage("Cannot sign PDF", text: "This PDF is password-protected. Unlock it before signing.")
            return
        }
        guard document.pageCount > 0 else {
            Prompts.showMessage("Cannot sign PDF", text: "This PDF has no pages to sign.")
            return
        }
        guard let output = await SignatureFlowPresenter.present(pdfURL: file) else { return }
        NSWorkspace.shared.activateFileViewerSelecting([output])
        toast.show("Signed — saved \(output.lastPathComponent)")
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
        toast.showProgress(ocr ? "Running OCR…" : "Extracting text…")
        defer { toast.hideProgress() }
        do {
            let text = try await runOffloaded {
                try ocr ? PDFProcessingService.ocr(file) : PDFProcessingService.extractText(file)
            }
            guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                Prompts.showMessage(ocr ? "No text found" : "No embedded text found",
                                    text: ocr ? "Vision OCR did not find readable text in \(file.lastPathComponent)."
                                              : "This PDF has no embedded text layer. Try OCR to extract text from scanned pages.")
                return
            }
            let title = (ocr ? "OCR Result — " : "Extracted Text — ") + file.lastPathComponent
            let details = "Source: \(file.lastPathComponent) · Engine: \(ocr ? "PDFKit + Vision OCR" : "PDFKit")"
            showTextResult(title: title, details: details, text: text, outputs: [],
                           defaultFileName: file.deletingPathExtension().lastPathComponent + ".txt",
                           sourceDirectory: file.deletingLastPathComponent())
        } catch {
            Prompts.showMessage("PDF text extraction failed", text: error.localizedDescription)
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

    private func speedAudio(_ files: [URL]) async throws {
        guard let file = files.first else { return }
        guard let speed = Prompts.askNumber("Speed", question: "Speed multiplier:", defaultValue: 2) else { return }
        let outputs = try await runOffloaded { try [AudioProcessingService.changeSpeed(file, multiplier: speed)] }
        revealAndToast(outputs, message: "Speed changed")
    }
}
