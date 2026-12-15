import Foundation
import CoreGraphics
import CoreImage
import ImageIO
import UniformTypeIdentifiers
import Vision
import CoreText

/// Comprehensive local image processing built on ImageIO, CoreImage and Vision.
/// Every operation writes a new file (never overwrites the original) and runs entirely
/// on-device.
public enum ImageProcessingService {

    // MARK: - Low-level codec helpers

    fileprivate enum Codec {
        static func makeSource(_ url: URL) throws -> CGImageSource {
            guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else {
                throw ProcessingError.failed("Could not read file: \(url.lastPathComponent)")
            }
            if CGImageSourceGetCount(source) == 0 {
                throw unsupportedImageError(for: url)
            }
            return source
        }

        static func loadImage(from url: URL) throws -> CGImage {
            try ImageRasterizer.cgImage(from: url)
        }

        /// Loads an image with its EXIF orientation applied, so downstream geometry is upright.
        static func loadOrientedImage(from url: URL) throws -> CGImage {
            try ImageRasterizer.cgImage(from: url)
        }

        /// Builds a specific, actionable error for a file ImageIO cannot decode.
        private static func unsupportedImageError(for url: URL) -> ProcessingError {
            let format = FileFormatRegistry.format(forExtension: url.pathExtension)
            switch format {
            case .svg:
                return ProcessingError.failed(
                    "\(url.lastPathComponent): SVG can't be rasterized by ImageIO. Open it in a browser, or convert it to PNG/JPG first."
                )
            case .raw:
                return ProcessingError.failed(
                    "\(url.lastPathComponent): this RAW camera format isn't supported by macOS ImageIO."
                )
            case .unknown:
                // The extension didn't match a known image type — try content detection.
                if let actual = FileFormatRegistry.format(fromContent: url) {
                    return ProcessingError.failed(
                        "\(url.lastPathComponent) is actually a \(actual.rawValue) file, not an image. Rename it or convert it with the right tool."
                    )
                }
                return ProcessingError.failed(
                    "Could not decode \(url.lastPathComponent): not a supported image format, or the file is corrupted."
                )
            default:
                return ProcessingError.failed(
                    "Could not decode \(url.lastPathComponent): the \(format.rawValue.uppercased()) image is corrupted or uses an unsupported codec."
                )
            }
        }

        static func save(_ image: CGImage, to url: URL, format: OutputImageFormat, quality: CGFloat? = nil) throws -> URL {
            guard let destination = CGImageDestinationCreateWithURL(
                url as CFURL, format.uniformType.identifier as CFString, 1, nil
            ) else {
                throw ProcessingError.failed("Output format not supported on this Mac: \(format.rawValue)")
            }
            var properties: [CFString: Any] = [:]
            if let quality {
                properties[kCGImageDestinationLossyCompressionQuality] = quality
            }
            CGImageDestinationAddImage(destination, image, properties as CFDictionary)
            guard CGImageDestinationFinalize(destination) else {
                throw ProcessingError.failed("Failed to write image: \(url.lastPathComponent)")
            }
            return url
        }

        static func uniqueURL(for source: URL, format: OutputImageFormat, suffix: String = "", directory: URL? = nil) -> URL {
            OutputLocation.uniqueFile(for: source, ext: format.fileExtension, suffix: suffix, directory: directory)
        }

        static func draw(_ image: CGImage, width: Int, height: Int, background: CGColor? = nil) throws -> CGImage {
            let colorSpace = CGColorSpace(name: CGColorSpace.sRGB)!
            var bitmapInfo = CGImageAlphaInfo.premultipliedLast.rawValue
            if background != nil { bitmapInfo = CGImageAlphaInfo.noneSkipLast.rawValue }
            guard let context = CGContext(
                data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                space: colorSpace, bitmapInfo: bitmapInfo
            ) else {
                throw ProcessingError.failed("Could not create drawing context")
            }
            context.interpolationQuality = .high
            if let background {
                context.setFillColor(background)
                context.fill(CGRect(x: 0, y: 0, width: width, height: height))
            }
            context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
            guard let output = context.makeImage() else {
                throw ProcessingError.failed("Could not render image")
            }
            return output
        }
    }

    private static let ciContext = CIContext(options: [.useSoftwareRenderer: false])

    // MARK: - Conversion

    /// Whether ImageIO on this Mac can *encode* the given format (WebP is decode-only
    /// on some macOS versions; ConversionEngine then routes through FFmpeg).
    public static func canEncode(_ format: OutputImageFormat) -> Bool {
        let identifiers = (CGImageDestinationCopyTypeIdentifiers() as NSArray).compactMap { $0 as? String }
        return identifiers.contains(format.uniformType.identifier)
    }

    /// Converts one or more images to the target format, writing new files.
    ///
    /// Uses `CGImageDestinationAddImageFromSource` so the source's metadata (EXIF, GPS,
    /// TIFF/IPTC, orientation, DPI, colour profile) is carried over and the pixels are
    /// not re-oriented or resampled.
    public static func convert(_ urls: [URL], to format: OutputImageFormat, quality: CGFloat? = nil) throws -> [URL] {
        guard !urls.isEmpty else { throw ProcessingError.noInput }
        return try urls.map { url in
            if !canEncode(format), MediaConversionService.canEncodeImage(format) {
                return try MediaConversionService.convertImage(url, to: format)
            }
            guard let source = try? Codec.makeSource(url) else {
                let image = try ImageRasterizer.cgImage(from: url)
                let output = Codec.uniqueURL(for: url, format: format)
                return try Codec.save(image, to: output, format: format, quality: quality)
            }
            let output = Codec.uniqueURL(for: url, format: format)
            guard let destination = CGImageDestinationCreateWithURL(
                output as CFURL, format.uniformType.identifier as CFString, 1, nil
            ) else {
                throw ProcessingError.failed("Output format not supported on this Mac: \(format.rawValue)")
            }

            var properties: [CFString: Any] = [:]
            if let sourceProperties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any] {
                let metadataKeys: [CFString] = [
                    kCGImagePropertyExifDictionary,
                    kCGImagePropertyGPSDictionary,
                    kCGImagePropertyTIFFDictionary,
                    kCGImagePropertyIPTCDictionary,
                    kCGImagePropertyOrientation,
                    kCGImagePropertyDPIWidth,
                    kCGImagePropertyDPIHeight,
                    kCGImagePropertyProfileName,
                ]
                for key in metadataKeys {
                    if let value = sourceProperties[key] { properties[key] = value }
                }
            }
            if let quality {
                properties[kCGImageDestinationLossyCompressionQuality] = quality
            } else if format == .jpeg || format == .heic || format == .webp {
                properties[kCGImageDestinationLossyCompressionQuality] = 0.95
            }

            CGImageDestinationAddImageFromSource(destination, source, 0, properties as CFDictionary)
            guard CGImageDestinationFinalize(destination) else {
                try? FileManager.default.removeItem(at: output)
                throw ProcessingError.failed("Could not decode \(url.lastPathComponent): the image is corrupted or uses an unsupported codec.")
            }
            return output
        }
    }

    // MARK: - Compress

    /// Re-encodes images at the given JPEG quality, optionally downscaling so the longest
    /// edge does not exceed `maxDimension`.
    public static func compress(_ urls: [URL], quality: CGFloat, maxDimension: CGFloat? = nil) throws -> [URL] {
        guard !urls.isEmpty else { throw ProcessingError.noInput }
        return try urls.map { url in
            var image = try Codec.loadOrientedImage(from: url)
            if let maxDimension {
                let longest = max(image.width, image.height)
                if CGFloat(longest) > maxDimension {
                    let scale = maxDimension / CGFloat(longest)
                    image = try Codec.draw(image, width: Int(CGFloat(image.width) * scale), height: Int(CGFloat(image.height) * scale))
                }
            }
            let output = Codec.uniqueURL(for: url, format: .jpeg, suffix: "compressed")
            return try Codec.save(image, to: output, format: .jpeg, quality: min(max(quality, 0.01), 1.0))
        }
    }

    // MARK: - Resize

    /// Resizes images. When `keepAspect` is true, a single provided dimension preserves
    /// the ratio, and two dimensions are treated as a bounding box.
    public static func resize(_ urls: [URL], width: Int?, height: Int?, keepAspect: Bool = true) throws -> [URL] {
        guard !urls.isEmpty else { throw ProcessingError.noInput }
        return try urls.map { url in
            let image = try Codec.loadOrientedImage(from: url)
            let originalW = image.width, originalH = image.height
            var targetW: Int, targetH: Int
            if keepAspect {
                switch (width, height) {
                case (let w?, nil):
                    targetW = w
                    targetH = max(1, Int(round(Double(w) * Double(originalH) / Double(originalW))))
                case (nil, let h?):
                    targetH = h
                    targetW = max(1, Int(round(Double(h) * Double(originalW) / Double(originalH))))
                case (let w?, let h?):
                    let scale = min(Double(w) / Double(originalW), Double(h) / Double(originalH))
                    targetW = max(1, Int(round(Double(originalW) * scale)))
                    targetH = max(1, Int(round(Double(originalH) * scale)))
                case (nil, nil):
                    targetW = originalW; targetH = originalH
                }
            } else {
                targetW = width ?? originalW
                targetH = height ?? originalH
            }
            guard targetW > 0, targetH > 0 else { throw ProcessingError.failed("Invalid target dimensions") }
            let resized = try Codec.draw(image, width: targetW, height: targetH)
            let output = Codec.uniqueURL(for: url, format: .png, suffix: "\(targetW)x\(targetH)")
            return try Codec.save(resized, to: output, format: .png)
        }
    }

    // MARK: - Crop

    /// Crops an image. `rect` uses normalized (0...1) coordinates with a top-left origin.
    public static func crop(_ url: URL, rect: CGRect) throws -> URL {
        let image = try Codec.loadOrientedImage(from: url)
        let width = CGFloat(image.width), height = CGFloat(image.height)
        let pixelRect = CGRect(
            x: rect.minX * width, y: rect.minY * height,
            width: rect.width * width, height: rect.height * height
        ).integral.intersection(CGRect(x: 0, y: 0, width: width, height: height))
        guard pixelRect.width >= 1, pixelRect.height >= 1, let cropped = image.cropping(to: pixelRect) else {
            throw ProcessingError.failed("Invalid crop rectangle")
        }
        let output = Codec.uniqueURL(for: url, format: .png, suffix: "cropped")
        return try Codec.save(cropped, to: output, format: .png)
    }

    // MARK: - QR codes

    public static func extractQR(_ url: URL) throws -> [String] {
        let image = try Codec.loadOrientedImage(from: url)
        let ciImage = CIImage(cgImage: image)
        guard let detector = CIDetector(ofType: CIDetectorTypeQRCode, context: nil, options: [CIDetectorAccuracy: CIDetectorAccuracyHigh]) else {
            throw ProcessingError.failed("QR detection unavailable")
        }
        let features = detector.features(in: ciImage)
        var strings: [String] = []
        for feature in features {
            if let qr = feature as? CIQRCodeFeature, let message = qr.messageString {
                strings.append(message)
            }
        }
        return strings
    }

    // MARK: - Metadata

    public static func metadata(_ url: URL) -> [String: String] {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any] else {
            return [:]
        }
        var result: [String: String] = [:]
        let keys: [(CFString, String)] = [
            (kCGImagePropertyPixelWidth, "Pixel width"),
            (kCGImagePropertyPixelHeight, "Pixel height"),
            (kCGImagePropertyColorModel, "Color model"),
            (kCGImagePropertyDepth, "Bit depth"),
            (kCGImagePropertyDPIWidth, "DPI width"),
            (kCGImagePropertyDPIHeight, "DPI height"),
            (kCGImagePropertyFileSize, "File size (bytes)"),
            (kCGImagePropertyOrientation, "Orientation"),
            (kCGImagePropertyProfileName, "Color profile"),
        ]
        for (key, label) in keys {
            if let value = properties[key] { result[label] = "\(value)" }
        }
        if let tiff = properties[kCGImagePropertyTIFFDictionary] as? [CFString: Any] {
            if let make = tiff[kCGImagePropertyTIFFMake] { result["Camera make"] = "\(make)" }
            if let model = tiff[kCGImagePropertyTIFFModel] { result["Camera model"] = "\(model)" }
        }
        if let exif = properties[kCGImagePropertyExifDictionary] as? [CFString: Any] {
            if result["Camera make"] == nil, let make = exif[kCGImagePropertyExifLensMake] {
                result["Lens make"] = "\(make)"
            }
            if result["Camera model"] == nil, let model = exif[kCGImagePropertyExifLensModel] {
                result["Lens model"] = "\(model)"
            }
            if let fNumber = exif[kCGImagePropertyExifFNumber] { result["F-number"] = "\(fNumber)" }
            if let exposure = exif[kCGImagePropertyExifExposureTime] { result["Exposure"] = "\(exposure)" }
            if let iso = exif[kCGImagePropertyExifISOSpeedRatings] { result["ISO"] = "\(iso)" }
        }
        if let gps = properties[kCGImagePropertyGPSDictionary] as? [CFString: Any] {
            if let lat = gps[kCGImagePropertyGPSLatitude], let lon = gps[kCGImagePropertyGPSLongitude] {
                result["GPS"] = "\(lat), \(lon)"
            }
        }
        return result
    }

    // MARK: - Face blur & redaction

    /// Detects faces with Vision and blurs them, writing a new file.
    public static func blurFaces(_ url: URL) throws -> URL {
        let image = try Codec.loadOrientedImage(from: url)
        let ciImage = CIImage(cgImage: image)
        let request = VNDetectFaceRectanglesRequest()
        let handler = VNImageRequestHandler(ciImage: ciImage, options: [:])
        try handler.perform([request])
        guard let faces = request.results, !faces.isEmpty else {
            throw ProcessingError.failed("No faces detected in \(url.lastPathComponent).")
        }

        let extent = ciImage.extent
        var output = ciImage
        for face in faces {
            let box = face.boundingBox
            let region = CGRect(
                x: box.origin.x * extent.width,
                y: box.origin.y * extent.height,
                width: box.width * extent.width,
                height: box.height * extent.height
            ).insetBy(dx: -box.width * extent.width * 0.15, dy: -box.height * extent.height * 0.2)
            let blurred = ciImage
                .applyingFilter("CIGaussianBlur", parameters: [kCIInputRadiusKey: 28])
                .cropped(to: region.intersection(extent))
            output = blurred.composited(over: output)
        }
        guard let rendered = ciContext.createCGImage(output, from: extent) else {
            throw ProcessingError.failed("Could not render blurred image")
        }
        let outURL = Codec.uniqueURL(for: url, format: .png, suffix: "blurred")
        return try Codec.save(rendered, to: outURL, format: .png)
    }

    /// Fills normalized rectangles with opaque black (redaction).
    public static func redact(_ url: URL, rects: [CGRect]) throws -> URL {
        let image = try Codec.loadOrientedImage(from: url)
        let ciImage = CIImage(cgImage: image)
        let extent = ciImage.extent
        var output = ciImage
        for rect in rects {
            let flipped = topLeftToBottomLeft(rect)
            let region = CGRect(
                x: flipped.origin.x * extent.width,
                y: flipped.origin.y * extent.height,
                width: flipped.width * extent.width,
                height: flipped.height * extent.height
            ).intersection(extent)
            let black = CIImage(color: .black).cropped(to: region)
            output = black.composited(over: output)
        }
        guard let rendered = ciContext.createCGImage(output, from: extent) else {
            throw ProcessingError.failed("Could not render redaction")
        }
        let outURL = Codec.uniqueURL(for: url, format: .png, suffix: "redacted")
        return try Codec.save(rendered, to: outURL, format: .png)
    }

    // MARK: - Background removal / replacement

    /// Returns the image with the foreground subject masked onto a transparent background.
    private static func subjectMaskedImage(_ url: URL) throws -> CGImage {
        let image = try Codec.loadOrientedImage(from: url)
        let request = VNGenerateForegroundInstanceMaskRequest()
        let handler = VNImageRequestHandler(cgImage: image, options: [:])
        try handler.perform([request])
        guard let observation = request.results?.first else {
            throw ProcessingError.failed("No subject detected")
        }
        let instances = observation.allInstances.isEmpty ? IndexSet(integer: 0) : observation.allInstances
        let maskBuffer = try observation.generateScaledMaskForImage(forInstances: instances, from: handler)

        let ciImage = CIImage(cgImage: image)
        let maskImage = CIImage(cvPixelBuffer: maskBuffer)
        guard let filter = CIFilter(name: "CIBlendWithMask") else {
            throw ProcessingError.failed("Background removal unavailable")
        }
        filter.setValue(ciImage, forKey: kCIInputImageKey)
        filter.setValue(CIImage.empty(), forKey: kCIInputBackgroundImageKey)
        filter.setValue(maskImage, forKey: kCIInputMaskImageKey)
        guard let output = filter.outputImage, let rendered = ciContext.createCGImage(output, from: ciImage.extent) else {
            throw ProcessingError.failed("Could not render background removal")
        }
        return rendered
    }

    public static func removeBackground(_ url: URL) throws -> URL {
        let rendered = try subjectMaskedImage(url)
        let outURL = Codec.uniqueURL(for: url, format: .png, suffix: "nobg")
        return try Codec.save(rendered, to: outURL, format: .png)
    }

    public static func replaceBackground(_ url: URL, hexColor: String) throws -> URL {
        let subject = try subjectMaskedImage(url)
        let ciImage = CIImage(cgImage: subject)
        let extent = ciImage.extent
        let parsed = Self.rgba(hex: hexColor)
        let background = CIImage(color: CIColor(red: parsed.r, green: parsed.g, blue: parsed.b, alpha: 1)).cropped(to: extent)
        let output = ciImage.composited(over: background)
        guard let rendered = ciContext.createCGImage(output, from: extent) else {
            throw ProcessingError.failed("Could not render background replacement")
        }
        let outURL = Codec.uniqueURL(for: url, format: .png, suffix: "bg")
        return try Codec.save(rendered, to: outURL, format: .png)
    }

    // MARK: - Shadow

    /// Composites the image onto a padded canvas with a drop shadow.
    public static func addShadow(_ url: URL) throws -> URL {
        let image = try Codec.loadOrientedImage(from: url)
        let padding = 48
        let width = image.width + padding * 2
        let height = image.height + padding * 2
        let colorSpace = CGColorSpace(name: CGColorSpace.sRGB)!
        guard let context = CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
            space: colorSpace, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else {
            throw ProcessingError.failed("Could not create canvas")
        }
        context.setShadow(offset: CGSize(width: 0, height: -10), blur: 32, color: CGColor(gray: 0, alpha: 0.45))
        context.draw(image, in: CGRect(x: padding, y: padding, width: image.width, height: image.height))
        guard let rendered = context.makeImage() else {
            throw ProcessingError.failed("Could not render shadow")
        }
        let outURL = Codec.uniqueURL(for: url, format: .png, suffix: "shadow")
        return try Codec.save(rendered, to: outURL, format: .png)
    }

    // MARK: - Collage

    public static func collage(_ urls: [URL], columns: Int = 2) throws -> URL {
        guard !urls.isEmpty else { throw ProcessingError.noInput }
        let images = try urls.map { try Codec.loadOrientedImage(from: $0) }
        let cols = max(1, columns)
        let rows = Int(ceil(Double(images.count) / Double(cols)))
        let cell = 600, gap = 8
        let width = cols * cell + (cols + 1) * gap
        let height = rows * cell + (rows + 1) * gap
        let colorSpace = CGColorSpace(name: CGColorSpace.sRGB)!
        guard let context = CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
            space: colorSpace, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else {
            throw ProcessingError.failed("Could not create collage canvas")
        }
        context.setFillColor(CGColor(gray: 1, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        context.interpolationQuality = .high
        for (index, image) in images.enumerated() {
            let column = index % cols, row = index / cols
            let x = gap + column * (cell + gap)
            let y = height - gap - (row + 1) * cell - row * gap
            let scale = min(CGFloat(cell) / CGFloat(image.width), CGFloat(cell) / CGFloat(image.height))
            let drawW = CGFloat(image.width) * scale, drawH = CGFloat(image.height) * scale
            context.draw(image, in: CGRect(x: CGFloat(x) + (CGFloat(cell) - drawW) / 2, y: CGFloat(y) + (CGFloat(cell) - drawH) / 2, width: drawW, height: drawH))
        }
        guard let rendered = context.makeImage() else {
            throw ProcessingError.failed("Could not render collage")
        }
        let directory = urls[0].deletingLastPathComponent()
        let outURL = Codec.uniqueURL(for: urls[0], format: .png, suffix: "collage", directory: directory)
        return try Codec.save(rendered, to: outURL, format: .png)
    }

    // MARK: - Annotation

    public enum AnnotationKind: String, Sendable {
        case rectangle, ellipse, arrow, text
    }

    public struct Annotation: Sendable {
        public let kind: AnnotationKind
        /// Normalized (0...1) rect in the annotation, top-left origin.
        public let rect: CGRect
        public let text: String?
        public let hexColor: String

        public init(kind: AnnotationKind, rect: CGRect, text: String? = nil, hexColor: String = "#FF3B30") {
            self.kind = kind
            self.rect = rect
            self.text = text
            self.hexColor = hexColor
        }
    }

    /// Draws annotations (rectangles, ellipses, arrows, text) onto an image.
    public static func annotate(_ url: URL, items: [Annotation]) throws -> URL {
        let image = try Codec.loadOrientedImage(from: url)
        let colorSpace = CGColorSpace(name: CGColorSpace.sRGB)!
        guard let context = CGContext(
            data: nil, width: image.width, height: image.height, bitsPerComponent: 8, bytesPerRow: 0,
            space: colorSpace, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else {
            throw ProcessingError.failed("Could not create annotation context")
        }
        context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        let w = CGFloat(image.width), h = CGFloat(image.height)
        context.setLineWidth(max(2, w / 300))
        context.setLineJoin(.round)
        context.setLineCap(.round)

        for item in items {
            let rgba = Self.rgba(hex: item.hexColor)
            let color = CGColor(red: rgba.r, green: rgba.g, blue: rgba.b, alpha: 1)
            context.setStrokeColor(color)
            context.setFillColor(color)
            let flipped = topLeftToBottomLeft(item.rect)
            let rect = CGRect(
                x: flipped.minX * w, y: flipped.minY * h,
                width: flipped.width * w, height: flipped.height * h
            )
            switch item.kind {
            case .rectangle:
                context.stroke(rect)
            case .ellipse:
                context.strokeEllipse(in: rect)
            case .arrow:
                let start = CGPoint(x: rect.minX, y: rect.minY)
                let end = CGPoint(x: rect.maxX, y: rect.maxY)
                context.move(to: start)
                context.addLine(to: end)
                context.strokePath()
                // arrowhead
                let angle = atan2(end.y - start.y, end.x - start.x)
                let headLength = max(10, w / 40)
                let p1 = CGPoint(x: end.x - headLength * cos(angle - .pi / 6), y: end.y - headLength * sin(angle - .pi / 6))
                let p2 = CGPoint(x: end.x - headLength * cos(angle + .pi / 6), y: end.y - headLength * sin(angle + .pi / 6))
                context.move(to: end)
                context.addLine(to: p1)
                context.addLine(to: p2)
                context.closePath()
                context.fillPath()
            case .text:
                if let text = item.text {
                    let fontSize = max(12, h / 24)
                    let font = CTFontCreateWithName("Helvetica-Bold" as CFString, fontSize, nil)
                    let attributes: CFDictionary = [
                        kCTFontAttributeName: font,
                        kCTForegroundColorAttributeName: color,
                    ] as CFDictionary
                    if let attributed = CFAttributedStringCreate(kCFAllocatorDefault, text as CFString, attributes) {
                        let line = CTLineCreateWithAttributedString(attributed)
                        context.textPosition = CGPoint(x: rect.minX, y: rect.maxY)
                        CTLineDraw(line, context)
                    }
                }
            }
        }
        guard let rendered = context.makeImage() else {
            throw ProcessingError.failed("Could not render annotation")
        }
        let outURL = Codec.uniqueURL(for: url, format: .png, suffix: "annotated")
        return try Codec.save(rendered, to: outURL, format: .png)
    }

    // MARK: - Utilities

    /// Converts a normalized top-left rect (UI / crop editor) to CG/CI bottom-left space.
    static func topLeftToBottomLeft(_ rect: CGRect) -> CGRect {
        CGRect(x: rect.origin.x, y: 1 - rect.origin.y - rect.height, width: rect.width, height: rect.height)
    }

    private static func rgba(hex: String) -> (r: CGFloat, g: CGFloat, b: CGFloat) {
        var value = hex.trimmingCharacters(in: .whitespacesAndNewlines)
        if value.hasPrefix("#") { value.removeFirst() }
        var rgb: UInt64 = 0
        Scanner(string: value).scanHexInt64(&rgb)
        return (
            CGFloat((rgb >> 16) & 0xFF) / 255,
            CGFloat((rgb >> 8) & 0xFF) / 255,
            CGFloat(rgb & 0xFF) / 255
        )
    }
}
