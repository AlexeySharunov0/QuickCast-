import Foundation
import AppKit
import CoreGraphics
import CoreText
import ImageIO
import PDFKit
import UniformTypeIdentifiers

// MARK: - Signature strokes

/// A point in normalized (0...1, top-left origin) drawing coordinates. Pressure is
/// 0...1 (0.65 is used when a pointing device does not report pressure).
public struct SignatureStrokePoint: Codable, Hashable, Sendable {
    public var x: CGFloat
    public var y: CGFloat
    public var pressure: CGFloat

    public init(x: CGFloat, y: CGFloat, pressure: CGFloat = 0.65) {
        self.x = x
        self.y = y
        self.pressure = max(0, min(1, pressure))
    }
}

public struct SignatureStroke: Codable, Hashable, Sendable {
    public var points: [SignatureStrokePoint]

    public init(points: [SignatureStrokePoint]) {
        self.points = points
    }
}

// MARK: - Handwriting fonts

public enum SignatureFontCatalog {
    /// Curated handwritten-style families present on macOS, in preference order.
    public static let knownHandwritingFamilies: [String] = [
        "Snell Roundhand", "Bradley Hand", "Savoye LET", "Noteworthy",
        "Apple Chancery", "Marker Felt", "Chalkboard SE", "Brush Script MT",
        "SignPainter", "Party LET", "Zapfino", "Trattatello",
    ]

    public static func handwritingFamilies() -> [String] {
        let available = Set(NSFontManager.shared.availableFontFamilies.map { $0.lowercased() })
        let found = knownHandwritingFamilies.filter { available.contains($0.lowercased()) }
        return found.isEmpty ? ["System"] : found
    }

    public static func nsFont(family: String, size: CGFloat) -> NSFont? {
        if family == "System" { return NSFont.systemFont(ofSize: size) }
        let manager = NSFontManager.shared
        if let font = manager.font(withFamily: family, traits: [], weight: 5, size: size) {
            return font
        }
        if let members = manager.availableMembers(ofFontFamily: family),
           let first = members.first?.first as? String,
           let font = NSFont(name: first, size: size) {
            return font
        }
        return NSFont(name: family, size: size)
    }
}

// MARK: - Signature image rendering

public enum SignatureImageRenderer {
    /// Renders recorded strokes into a transparent PNG-ready image. The image is
    /// trimmed to the visible ink (with a small padding) so placement bounds match
    /// what the user actually drew.
    public static func renderStrokes(_ strokes: [SignatureStroke],
                                     canvasSize: CGSize = CGSize(width: 600, height: 240),
                                     scale: CGFloat = 2.5) -> NSImage? {
        guard !strokes.isEmpty,
              canvasSize.width > 0, canvasSize.height > 0, scale > 0 else { return nil }
        let pixelWidth = Int((canvasSize.width * scale).rounded())
        let pixelHeight = Int((canvasSize.height * scale).rounded())
        guard pixelWidth > 0, pixelHeight > 0,
              let context = CGContext(
                data: nil, width: pixelWidth, height: pixelHeight,
                bitsPerComponent: 8, bytesPerRow: 0,
                space: CGColorSpace(name: CGColorSpace.sRGB)!,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
              ) else { return nil }
        context.clear(CGRect(x: 0, y: 0, width: pixelWidth, height: pixelHeight))
        context.setStrokeColor(CGColor(gray: 0, alpha: 1))
        context.setFillColor(CGColor(gray: 0, alpha: 1))
        context.setLineCap(.round)
        context.setLineJoin(.round)
        let baseWidth = max(2, canvasSize.height * 0.021 * scale)
        let width = CGFloat(pixelWidth), height = CGFloat(pixelHeight)

        for stroke in strokes {
            let points = stroke.points.map { point in
                CGPoint(x: point.x * width, y: (1 - point.y) * height)
            }
            guard let first = points.first else { continue }
            if points.count == 1 {
                let pressure = stroke.points[0].pressure
                let dot = baseWidth * (0.45 + 1.2 * pressure)
                context.fillEllipse(in: CGRect(x: first.x - dot / 2, y: first.y - dot / 2, width: dot, height: dot))
                continue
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
        guard let rendered = context.makeImage() else { return nil }
        let trimmed = trimTransparent(rendered) ?? rendered
        return NSImage(cgImage: trimmed, size: CGSize(width: trimmed.width, height: trimmed.height))
    }

    /// Renders typed text in a handwritten font with a transparent background.
    /// Empty text returns nil so the caller can keep the Preview button disabled.
    public static func renderTyped(_ text: String, fontFamily: String, fontSize: CGFloat = 160) -> NSImage? {
        let value = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !value.isEmpty,
              let font = SignatureFontCatalog.nsFont(family: fontFamily, size: fontSize) else { return nil }
        let ctFont = CTFontCreateWithName(font.fontName as CFString, fontSize, nil)
        let attributes: [NSAttributedString.Key: Any] = [
            NSAttributedString.Key(kCTFontAttributeName as String): ctFont,
            NSAttributedString.Key(kCTForegroundColorAttributeName as String): CGColor(gray: 0, alpha: 1),
        ]
        let line = CTLineCreateWithAttributedString(NSAttributedString(string: value, attributes: attributes))
        var ascent: CGFloat = 0, descent: CGFloat = 0, leading: CGFloat = 0
        let lineWidth = CGFloat(CTLineGetTypographicBounds(line, &ascent, &descent, &leading))
        let padding = ceil(fontSize * 0.25)
        let pixelWidth = max(1, Int(ceil(lineWidth + padding * 2)))
        let pixelHeight = max(1, Int(ceil(ascent + descent + padding * 2)))
        guard let context = CGContext(
            data: nil, width: pixelWidth, height: pixelHeight,
            bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpace(name: CGColorSpace.sRGB)!,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return nil }
        context.clear(CGRect(x: 0, y: 0, width: pixelWidth, height: pixelHeight))
        context.textPosition = CGPoint(x: padding, y: padding + descent)
        CTLineDraw(line, context)
        guard let rendered = context.makeImage() else { return nil }
        let trimmed = trimTransparent(rendered) ?? rendered
        return NSImage(cgImage: trimmed, size: CGSize(width: trimmed.width, height: trimmed.height))
    }

    /// Decodes an imported PNG/JPEG, optionally removes a light paper background,
    /// trims transparent margins, and returns a transparent image ready to embed.
    public static func prepareImportedImage(data: Data, removeBackground: Bool) -> NSImage? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let image = CGImageSourceCreateImageAtIndex(source, 0, nil) else { return nil }
        let processed = removeBackground ? removeLightBackground(image) : image
        if removeBackground {
            // A fully transparent result means the image was only paper/background;
            // importing it would produce an invisible signature.
            guard let trimmed = trimTransparent(processed) else { return nil }
            return NSImage(cgImage: trimmed, size: CGSize(width: trimmed.width, height: trimmed.height))
        }
        let trimmed = trimTransparent(processed) ?? processed
        return NSImage(cgImage: trimmed, size: CGSize(width: trimmed.width, height: trimmed.height))
    }

    public static func pngData(from image: NSImage) -> Data? {
        guard let cgImage = cgImage(from: image) else { return nil }
        let data = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(data as CFMutableData, UTType.png.identifier as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(destination, cgImage, nil)
        guard CGImageDestinationFinalize(destination) else { return nil }
        return data as Data
    }

    public static func cgImage(from image: NSImage) -> CGImage? {
        var rect = NSRect(origin: .zero, size: image.size)
        if let cg = image.cgImage(forProposedRect: &rect, context: nil, hints: nil) { return cg }
        guard let tiff = image.tiffRepresentation, let rep = NSBitmapImageRep(data: tiff) else { return nil }
        return rep.cgImage
    }

    /// Makes light, nearly neutral paper backgrounds transparent while preserving
    /// colored ink. Existing transparency is respected.
    private static func removeLightBackground(_ image: CGImage) -> CGImage {
        let width = image.width, height = image.height
        guard width > 0, height > 0 else { return image }
        var bytes = [UInt8](repeating: 0, count: width * height * 4)
        guard let context = CGContext(
            data: &bytes, width: width, height: height,
            bitsPerComponent: 8, bytesPerRow: width * 4,
            space: CGColorSpace(name: CGColorSpace.sRGB)!,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return image }
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        let fullyTransparent = 0.82
        let fullyVisible = 0.65
        for pixel in stride(from: 0, to: bytes.count, by: 4) {
            let alpha = Double(bytes[pixel + 3]) / 255.0
            guard alpha > 0 else { continue }
            let red = Double(bytes[pixel]) / 255.0
            let green = Double(bytes[pixel + 1]) / 255.0
            let blue = Double(bytes[pixel + 2]) / 255.0
            let maximum = max(red, green, blue)
            let minimum = min(red, green, blue)
            let saturation = maximum > 0 ? (maximum - minimum) / maximum : 0
            let luminance = 0.299 * red + 0.587 * green + 0.114 * blue
            guard saturation < 0.18, luminance > fullyVisible else { continue }
            if luminance >= fullyTransparent {
                bytes[pixel] = 0
                bytes[pixel + 1] = 0
                bytes[pixel + 2] = 0
                bytes[pixel + 3] = 0
            } else {
                let factor = (fullyTransparent - luminance) / (fullyTransparent - fullyVisible)
                bytes[pixel] = UInt8(max(0, min(255, Double(bytes[pixel]) * factor)))
                bytes[pixel + 1] = UInt8(max(0, min(255, Double(bytes[pixel + 1]) * factor)))
                bytes[pixel + 2] = UInt8(max(0, min(255, Double(bytes[pixel + 2]) * factor)))
                bytes[pixel + 3] = UInt8(max(0, min(255, Double(bytes[pixel + 3]) * factor)))
            }
        }
        guard let cropContext = CGContext(
            data: &bytes, width: width, height: height,
            bitsPerComponent: 8, bytesPerRow: width * 4,
            space: CGColorSpace(name: CGColorSpace.sRGB)!,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return image }
        return cropContext.makeImage() ?? image
    }

    /// Crops fully transparent margins. Row 0 in a CGImage bitmap is the top row and
    /// `CGImage.cropping(to:)` uses the same top-left pixel coordinate system.
    static func trimTransparent(_ image: CGImage, padding: Int = 8) -> CGImage? {
        let width = image.width, height = image.height
        guard width > 0, height > 0 else { return nil }
        var bytes = [UInt8](repeating: 0, count: width * height * 4)
        guard let context = CGContext(
            data: &bytes, width: width, height: height,
            bitsPerComponent: 8, bytesPerRow: width * 4,
            space: CGColorSpace(name: CGColorSpace.sRGB)!,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return nil }
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        var minX = width, minY = height, maxX = -1, maxY = -1
        for y in 0..<height {
            for x in 0..<width {
                if bytes[(y * width + x) * 4 + 3] > 8 {
                    if x < minX { minX = x }
                    if x > maxX { maxX = x }
                    if y < minY { minY = y }
                    if y > maxY { maxY = y }
                }
            }
        }
        guard maxX >= minX, maxY >= minY else { return nil }
        let x0 = max(0, minX - padding)
        let y0 = max(0, minY - padding)
        let x1 = min(width - 1, maxX + padding)
        let y1 = min(height - 1, maxY + padding)
        return image.cropping(to: CGRect(x: x0, y: y0, width: x1 - x0 + 1, height: y1 - y0 + 1))
    }
}

// MARK: - Local signature library

public struct SignatureRecord: Codable, Equatable, Identifiable, Sendable {
    public let id: UUID
    public var name: String
    public var fileName: String
    public let createdAt: Date

    public init(id: UUID = UUID(), name: String, fileName: String, createdAt: Date = Date()) {
        self.id = id
        self.name = name
        self.fileName = fileName
        self.createdAt = createdAt
    }
}

public enum SignatureStoreError: LocalizedError {
    case invalidImage
    case emptyName
    case missingRecord

    public var errorDescription: String? {
        switch self {
        case .invalidImage: return "The signature image could not be read. Use a PNG or JPEG image."
        case .emptyName: return "Enter a name for the signature."
        case .missingRecord: return "That saved signature no longer exists."
        }
    }
}

/// Local-only signature library. Files and names live under Application Support and
/// are never uploaded. Directory/file permissions are restricted to the current user.
public final class SignatureStore {
    public static let shared = SignatureStore()

    public let directory: URL
    private let indexURL: URL
    private let lock = NSLock()

    public static var defaultDirectory: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("QuickCast", isDirectory: true)
            .appendingPathComponent("Signatures", isDirectory: true)
    }

    public init(directory: URL = SignatureStore.defaultDirectory) {
        self.directory = directory
        self.indexURL = directory.appendingPathComponent("signatures.json")
    }

    public func list() -> [SignatureRecord] {
        lock.lock(); defer { lock.unlock() }
        return loadIndex().sorted { $0.createdAt > $1.createdAt }
    }

    public func imageData(for record: SignatureRecord) -> Data? {
        try? Data(contentsOf: directory.appendingPathComponent(record.fileName))
    }

    @discardableResult
    public func save(data: Data, name: String) throws -> SignatureRecord {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil), CGImageSourceGetCount(source) > 0 else {
            throw SignatureStoreError.invalidImage
        }
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let finalName = trimmed.isEmpty ? "Signature" : trimmed
        lock.lock(); defer { lock.unlock() }
        try ensureDirectory()
        let id = UUID()
        let fileName = "\(id.uuidString).png"
        let fileURL = directory.appendingPathComponent(fileName)
        try data.write(to: fileURL, options: .atomic)
        try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: fileURL.path)
        let record = SignatureRecord(id: id, name: finalName, fileName: fileName)
        var records = loadIndex()
        records.append(record)
        try writeIndex(records)
        return record
    }

    @discardableResult
    public func rename(id: UUID, to name: String) throws -> SignatureRecord {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { throw SignatureStoreError.emptyName }
        lock.lock(); defer { lock.unlock() }
        var records = loadIndex()
        guard let index = records.firstIndex(where: { $0.id == id }) else { throw SignatureStoreError.missingRecord }
        records[index].name = trimmed
        try writeIndex(records)
        return records[index]
    }

    public func delete(id: UUID) throws {
        lock.lock(); defer { lock.unlock() }
        var records = loadIndex()
        guard let index = records.firstIndex(where: { $0.id == id }) else { throw SignatureStoreError.missingRecord }
        let record = records.remove(at: index)
        try? FileManager.default.removeItem(at: directory.appendingPathComponent(record.fileName))
        try writeIndex(records)
    }

    private func ensureDirectory() throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true,
                                                attributes: [.posixPermissions: 0o700])
        try? FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: directory.path)
    }

    private func loadIndex() -> [SignatureRecord] {
        guard let data = try? Data(contentsOf: indexURL) else { return [] }
        return (try? JSONDecoder().decode([SignatureRecord].self, from: data)) ?? []
    }

    private func writeIndex(_ records: [SignatureRecord]) throws {
        try ensureDirectory()
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let data = try encoder.encode(records)
        try data.write(to: indexURL, options: .atomic)
        try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: indexURL.path)
    }
}

// MARK: - Placement geometry

public struct SignaturePlacement: Codable, Equatable, Sendable {
    public var pageIndex: Int
    /// Normalized coordinates with a top-left origin in the page's *displayed* orientation.
    public var rect: CGRect

    public init(pageIndex: Int, rect: CGRect) {
        self.pageIndex = pageIndex
        self.rect = rect
    }
}

public enum SignatureResizeHandle: String, CaseIterable, Hashable, Sendable {
    case topLeft, topRight, bottomLeft, bottomRight
}

public enum SignaturePlacementMath {
    /// Normalized height for a full-width signature given the displayed page aspect
    /// (width/height) and the signature's pixel aspect (height/width).
    public static func heightPerWidth(pageAspect: CGFloat, signatureAspect: CGFloat) -> CGFloat {
        max(0.0001, signatureAspect * pageAspect)
    }

    public static func clamp(_ rect: CGRect) -> CGRect {
        let width = max(0, min(1, abs(rect.width)))
        let height = max(0, min(1, abs(rect.height)))
        let x = max(0, min(1 - width, rect.minX))
        let y = max(0, min(1 - height, rect.minY))
        return CGRect(x: x, y: y, width: width, height: height)
    }

    public static func initialRect(centeredAt point: CGPoint, pageAspect: CGFloat,
                                   signatureAspect: CGFloat, defaultWidth: CGFloat = 0.28) -> CGRect {
        let ratio = heightPerWidth(pageAspect: pageAspect, signatureAspect: signatureAspect)
        var width = max(0.02, min(1, defaultWidth))
        var height = width * ratio
        if height > 0.55 { height = 0.55; width = height / ratio }
        if height > 1 { height = 1; width = height / ratio }
        return clamp(CGRect(x: point.x - width / 2, y: point.y - height / 2, width: width, height: height))
    }

    public static func move(_ rect: CGRect, delta: CGSize) -> CGRect {
        clamp(rect.offsetBy(dx: delta.width, dy: delta.height))
    }

    public static func resize(_ rect: CGRect, handle: SignatureResizeHandle, translation: CGSize,
                              pageAspect: CGFloat, signatureAspect: CGFloat,
                              minimumWidth: CGFloat = 0.08) -> CGRect {
        let ratio = heightPerWidth(pageAspect: pageAspect, signatureAspect: signatureAspect)
        let right = handle == .topRight || handle == .bottomRight
        let bottom = handle == .bottomLeft || handle == .bottomRight
        let widthFromX = right ? rect.width + translation.width : rect.width - translation.width
        let widthFromY = bottom
            ? (rect.height + translation.height) / ratio
            : (rect.height - translation.height) / ratio
        let candidate = abs(widthFromX - rect.width) >= abs(widthFromY - rect.width) ? widthFromX : widthFromY
        let anchorX = right ? rect.minX : rect.maxX
        let anchorY = bottom ? rect.minY : rect.maxY
        let maxByX = right ? 1 - anchorX : anchorX
        let maxByY = (bottom ? 1 - anchorY : anchorY) / ratio
        let maximumWidth = max(minimumWidth, min(maxByX, maxByY))
        let width = max(minimumWidth, min(maximumWidth, candidate))
        let height = width * ratio
        let x = right ? anchorX : anchorX - width
        let y = bottom ? anchorY : anchorY - height
        return clamp(CGRect(x: x, y: y, width: width, height: height))
    }
}

public enum PDFSignatureGeometry {
    public static func normalizedRotation(_ rotation: Int) -> Int {
        let value = ((rotation % 360) + 360) % 360
        return [0, 90, 180, 270].contains(value) ? value : 0
    }

    /// Page size in the orientation shown to the user, accounting for page rotation.
    public static func displaySize(pageBounds: CGRect, rotation: Int) -> CGSize {
        let angle = normalizedRotation(rotation)
        return (angle == 90 || angle == 270)
            ? CGSize(width: pageBounds.height, height: pageBounds.width)
            : CGSize(width: pageBounds.width, height: pageBounds.height)
    }

    /// Converts a normalized rect in displayed (top-left) coordinates into PDF page
    /// annotation coordinates in the unrotated media box.
    public static func annotationBounds(normalizedRect: CGRect, pageBounds: CGRect, rotation: Int) -> CGRect {
        let angle = normalizedRotation(rotation)
        let pageWidth = pageBounds.width, pageHeight = pageBounds.height
        let displayed = displaySize(pageBounds: pageBounds, rotation: angle)
        let width = normalizedRect.width * displayed.width
        let height = normalizedRect.height * displayed.height
        let x = normalizedRect.minX * displayed.width
        let y = (1 - normalizedRect.maxY) * displayed.height

        func map(_ point: CGPoint) -> CGPoint {
            switch angle {
            case 90: return CGPoint(x: pageWidth - point.y, y: point.x)
            case 180: return CGPoint(x: pageWidth - point.x, y: pageHeight - point.y)
            case 270: return CGPoint(x: point.y, y: pageHeight - point.x)
            default: return point
            }
        }

        let corners = [
            CGPoint(x: x, y: y), CGPoint(x: x + width, y: y),
            CGPoint(x: x, y: y + height), CGPoint(x: x + width, y: y + height),
        ].map(map)
        let minX = corners.map(\.x).min() ?? 0
        let maxX = corners.map(\.x).max() ?? 0
        let minY = corners.map(\.y).min() ?? 0
        let maxY = corners.map(\.y).max() ?? 0
        return CGRect(x: pageBounds.minX + minX, y: pageBounds.minY + minY,
                      width: maxX - minX, height: maxY - minY)
    }

    /// Default output next to the source: `document_signed.pdf` (unique if it exists).
    public static func suggestedOutputURL(for pdfURL: URL) -> URL {
        let directory = pdfURL.deletingLastPathComponent()
        let base = pdfURL.deletingPathExtension().lastPathComponent + "_signed"
        var candidate = directory.appendingPathComponent(base + ".pdf")
        var counter = 2
        while FileManager.default.fileExists(atPath: candidate.path) {
            candidate = directory.appendingPathComponent("\(base) \(counter).pdf")
            counter += 1
        }
        return candidate
    }
}

// MARK: - Applying a signature to a PDF

public enum PDFSignatureService {
    /// Adds the signature image as visual stamp annotations to a new PDF copy. The
    /// original file and its pages (size, rotation, content) are preserved. The
    /// signature is visual only—no cryptographic signature is claimed or added.
    @discardableResult
    public static func applySignature(to pdfURL: URL, signaturePNG: Data,
                                      placements: [SignaturePlacement],
                                      outputURL: URL) throws -> URL {
        guard !placements.isEmpty else {
            throw ProcessingError.failed("Place the signature on at least one page before applying it.")
        }
        guard let source = CGImageSourceCreateWithData(signaturePNG as CFData, nil),
              let signatureImage = CGImageSourceCreateImageAtIndex(source, 0, nil) else {
            throw ProcessingError.failed("Could not read the signature image.")
        }
        guard let document = PDFDocument(url: pdfURL) else {
            throw ProcessingError.failed("Could not read PDF: \(pdfURL.lastPathComponent)")
        }
        guard !document.isLocked else {
            throw ProcessingError.failed("This PDF is password-protected. Unlock it before signing.")
        }
        guard pdfURL.standardizedFileURL != outputURL.standardizedFileURL else {
            throw ProcessingError.failed("Choose a new file name. QuickCast never overwrites the original PDF.")
        }
        for placement in placements {
            guard placement.pageIndex >= 0, placement.pageIndex < document.pageCount,
                  let page = document.page(at: placement.pageIndex) else {
                throw ProcessingError.failed("The selected page no longer exists.")
            }
            let rect = placement.rect.standardized
            guard rect.width > 0, rect.height > 0,
                  rect.minX >= -0.001, rect.minY >= -0.001,
                  rect.maxX <= 1.001, rect.maxY <= 1.001 else {
                throw ProcessingError.failed("The signature placement is outside the page.")
            }
            let bounds = page.bounds(for: .mediaBox)
            let annotationBounds = PDFSignatureGeometry.annotationBounds(
                normalizedRect: rect, pageBounds: bounds, rotation: page.rotation
            )
            let annotation = ImageSignatureAnnotation(bounds: annotationBounds, image: signatureImage)
            page.addAnnotation(annotation)
        }

        let directory = outputURL.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let temp = directory.appendingPathComponent(".QuickCast-Signature-\(UUID().uuidString).pdf")
        guard document.write(to: temp) else {
            try? FileManager.default.removeItem(at: temp)
            throw ProcessingError.failed("Could not write signed PDF.")
        }
        do {
            if FileManager.default.fileExists(atPath: outputURL.path) {
                _ = try FileManager.default.replaceItemAt(outputURL, withItemAt: temp)
            } else {
                try FileManager.default.moveItem(at: temp, to: outputURL)
            }
        } catch {
            try? FileManager.default.removeItem(at: temp)
            throw ProcessingError.failed("Could not save signed PDF: \(error.localizedDescription)")
        }
        return outputURL
    }
}

private final class ImageSignatureAnnotation: PDFAnnotation {
    private let image: CGImage

    init(bounds: CGRect, image: CGImage) {
        self.image = image
        super.init(bounds: bounds, forType: .stamp, withProperties: nil)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func draw(with box: PDFDisplayBox, in context: CGContext) {
        context.saveGState()
        context.interpolationQuality = .high
        context.draw(image, in: bounds)
        context.restoreGState()
    }
}
