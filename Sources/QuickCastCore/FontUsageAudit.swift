import Foundation

public struct FontAuditResult: Sendable {
    public let referenced: [String]
    public let usages: [String: Set<FontStyleUsage>]

    public init(referenced: [String], usages: [String: Set<FontStyleUsage>]) {
        self.referenced = referenced
        self.usages = usages
    }

    public var missingFamilyNames: [String] { usages.keys.sorted() }
}

public extension FontAudit {
    /// Font families plus the style slots each family is used with. Existing
    /// `referencedFonts(in:)` remains the fast family-name audit; this richer audit is
    /// used by preflight and conversion alias planning.
    static func audit(in url: URL) -> FontAuditResult {
        let ext = url.pathExtension.lowercased()
        switch ext {
        case "doc", "xls", "ppt":
            return legacyAudit(url, ext: ext)
        default:
            return modernAudit(url)
        }
    }

    private static func modernAudit(_ url: URL) -> FontAuditResult {
        let format = FileTypeDetector.specificFormat(of: url)
        let referenced = referencedFonts(in: url)
        let detected = FontUsageStyleDetector.usages(in: url, format: format, referenced: referenced)
        return mergedAudit(referenced: referenced, detected: detected)
    }

    private static func mergedAudit(referenced: Set<String>,
                                    detected: [String: Set<FontStyleUsage>]) -> FontAuditResult {
        let referencedByKey = Dictionary(uniqueKeysWithValues: referenced.map { (FontManager.normalize($0), $0) })
        var usages: [String: Set<FontStyleUsage>] = [:]
        var allNames = referenced

        for (family, styles) in detected where !styles.isEmpty {
            let canonical = referencedByKey[FontManager.normalize(family)] ?? family
            allNames.insert(canonical)
            usages[canonical, default: []].formUnion(styles)
        }
        for family in referenced where usages[family] == nil {
            usages[family] = [.regular]
        }
        // Any detected family that was not in the broad audit also gets a default if the
        // detector recorded it with an empty set (which it normally never does).
        for (family, styles) in detected where styles.isEmpty {
            let canonical = referencedByKey[FontManager.normalize(family)] ?? family
            allNames.insert(canonical)
            if usages[canonical] == nil { usages[canonical] = [.regular] }
        }
        return FontAuditResult(referenced: allNames.sorted(), usages: usages)
    }

    private static func legacyAudit(_ url: URL, ext: String) -> FontAuditResult {
        guard let soffice = DocumentConversionService.locateLibreOffice() else { return FontAuditResult(referenced: [], usages: [:]) }
        let convertedExtension: String
        switch ext {
        case "doc": convertedExtension = "docx"
        case "xls": convertedExtension = "xlsx"
        default: convertedExtension = "pptx"
        }
        let temp = FileManager.default.temporaryDirectory
            .appendingPathComponent("QuickCast-FontAuditStyles-\(UUID().uuidString)", isDirectory: true)
        let outputDirectory = temp.appendingPathComponent("out", isDirectory: true)
        try? FileManager.default.createDirectory(at: outputDirectory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: temp) }
        let profile = temp.appendingPathComponent("profile")
        guard let result = try? FFmpegSupport.run(soffice, arguments: [
            "-env:UserInstallation=file://\(profile.path)",
            "--headless", "--norestore", "--nolockcheck", "--nologo",
            "--convert-to", convertedExtension, "--outdir", outputDirectory.path, url.path,
        ]), result.status == 0 else { return FontAuditResult(referenced: [], usages: [:]) }
        let files = (try? FileManager.default.contentsOfDirectory(at: outputDirectory, includingPropertiesForKeys: nil)) ?? []
        guard let converted = files.first(where: { $0.pathExtension.lowercased() == convertedExtension }) else {
            return FontAuditResult(referenced: [], usages: [:])
        }
        return audit(in: converted)
    }
}

// MARK: - Style-aware usage detection

private enum FontUsageStyleDetector {

    static func usages(in url: URL, format: FileFormat, referenced: Set<String>) -> [String: Set<FontStyleUsage>] {
        switch format {
        case .docx, .docm:
            return wordUsages(url)
        case .pptx, .pptm:
            return presentationUsages(url)
        case .xlsx, .xlsm:
            return spreadsheetUsages(url)
        case .odt, .ods, .odp:
            return odfUsages(url)
        default:
            return [:]
        }
    }

    // MARK: Temp extraction helpers

    private static func extractXML(_ url: URL) -> [String: String]? {
        let temp = FileManager.default.temporaryDirectory
            .appendingPathComponent("QuickCast-FontUsage-\(UUID().uuidString)", isDirectory: true)
        do {
            try FileManager.default.createDirectory(at: temp, withIntermediateDirectories: true)
        } catch { return nil }
        defer { try? FileManager.default.removeItem(at: temp) }
        guard let result = try? FFmpegSupport.run(URL(fileURLWithPath: "/usr/bin/unzip"), arguments: ["-q", "-o", url.path, "-d", temp.path]),
              result.status == 0 else { return nil }
        var xml: [String: String] = [:]
        let base = temp.resolvingSymlinksInPath().path
        guard let enumerator = FileManager.default.enumerator(at: temp, includingPropertiesForKeys: [.isRegularFileKey]) else { return nil }
        while let file = enumerator.nextObject() as? URL {
            guard file.pathExtension.lowercased() == "xml" else { continue }
            guard let data = try? Data(contentsOf: file),
                  let text = String(data: data, encoding: .utf8) ?? String(data: data, encoding: .isoLatin1) else { continue }
            let full = file.resolvingSymlinksInPath().path
            guard full.hasPrefix(base + "/") else { continue }
            let relative = String(full.dropFirst(base.count + 1))
            xml[relative] = text
        }
        return xml
    }

    private static func firstMatch(_ pattern: String, in text: String) -> String? {
        groups(pattern, in: text).first?.first
    }

    private static func groups(_ pattern: String, in text: String) -> [[String]] {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.dotMatchesLineSeparators]) else { return [] }
        let ns = text as NSString
        return regex.matches(in: text, range: NSRange(location: 0, length: ns.length)).map { match in
            guard match.numberOfRanges > 1 else { return [] }
            return (1..<match.numberOfRanges).map { ns.substring(with: match.range(at: $0)) }
        }
    }

    private static func attribute(_ name: String, in tag: String) -> String? {
        firstMatch("\\b\(NSRegularExpression.escapedPattern(for: name))=\"([^\"]*)\"", in: tag)
    }

    private static func boolAttribute(_ name: String, in tag: String) -> Bool? {
        guard let value = attribute(name, in: tag) else { return nil }
        return value == "true" || value == "1"
    }

    private static func add(_ family: String, bold: Bool, italic: Bool,
                            to usages: inout [String: Set<FontStyleUsage>]) {
        let trimmed = family.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !trimmed.hasPrefix("+") else { return }
        usages[trimmed, default: []].insert(FontStyleUsage(bold: bold, italic: italic))
    }

    // MARK: WordprocessingML

    private struct WordStyle {
        var fonts: [String]
        var bold: Bool?
        var italic: Bool?
        var basedOn: String?
    }

    private static func wordUsages(_ url: URL) -> [String: Set<FontStyleUsage>] {
        guard let xml = extractXML(url) else { return [:] }
        let theme = xml["word/theme/theme1.xml"] ?? xml["word/theme/theme2.xml"] ?? ""
        let themeMinor = themeFont(theme, major: false)
        let themeMajor = themeFont(theme, major: true)
        let stylesXML = xml["word/styles.xml"] ?? ""
        var styles: [String: WordStyle] = [:]
        var defaultFonts: [String] = []

        for block in groups("<w:docDefaults\\b[^>]*>([\\s\\S]*?)</w:docDefaults>", in: stylesXML).compactMap({ $0.first }) {
            defaultFonts = wordFonts(in: block, themeMinor: themeMinor, themeMajor: themeMajor)
            if !defaultFonts.isEmpty { break }
        }

        for match in groups("<w:style\\b([^>]*)>([\\s\\S]*?)</w:style>", in: stylesXML) where match.count >= 2 {
            let attrs = match[0]
            let body = match[1]
            guard let styleId = attribute("w:styleId", in: attrs) ?? attribute("w:type", in: attrs) else { continue }
            let fonts = wordFonts(in: body, themeMinor: themeMinor, themeMajor: themeMajor)
            styles[styleId] = WordStyle(
                fonts: fonts,
                bold: wordBoolElement("w:b", in: body),
                italic: wordBoolElement("w:i", in: body),
                basedOn: firstMatch("<w:basedOn\\b[^>]*w:val=\"([^\"]+)\"", in: body)
            )
        }

        func resolved(_ id: String?, depth: Int = 0) -> WordStyle {
            guard let id, depth < 8, let style = styles[id] else {
                return WordStyle(fonts: [], bold: nil, italic: nil, basedOn: nil)
            }
            let parent = resolved(style.basedOn, depth: depth + 1)
            return WordStyle(
                fonts: style.fonts.isEmpty ? parent.fonts : style.fonts,
                bold: style.bold ?? parent.bold,
                italic: style.italic ?? parent.italic,
                basedOn: nil
            )
        }

        var usages: [String: Set<FontStyleUsage>] = [:]
        let relevantEntries = xml.keys.filter { entry in
            guard entry.hasPrefix("word/"), entry.hasSuffix(".xml") else { return false }
            let lower = entry.lowercased()
            if lower.contains("/theme") || lower.hasSuffix("styles.xml") || lower.hasSuffix("fonttable.xml")
                || lower.hasSuffix("settings.xml") || lower.hasSuffix("websettings.xml") { return false }
            return true
        }
        for entry in relevantEntries {
            guard let content = xml[entry] else { continue }
            for paragraph in groups("<w:p\\b[^>]*>([\\s\\S]*?)</w:p>", in: content).compactMap({ $0.first }) {
                let pStyleId = firstMatch("<w:pStyle\\b[^>]*w:val=\"([^\"]+)\"", in: paragraph)
                let pStyle = resolved(pStyleId)
                for run in groups("<w:r\\b[^>]*>([\\s\\S]*?)</w:r>", in: paragraph).compactMap({ $0.first }) {
                    let rPr = groups("<w:rPr\\b[^>]*>([\\s\\S]*?)</w:rPr>", in: run).first?.first ?? ""
                    let rStyleId = firstMatch("<w:rStyle\\b[^>]*w:val=\"([^\"]+)\"", in: rPr)
                    let rStyle = resolved(rStyleId ?? pStyleId)
                    let directFonts = wordFonts(in: rPr, themeMinor: themeMinor, themeMajor: themeMajor)
                    let fonts = directFonts.isEmpty ? (rStyle.fonts.isEmpty ? (pStyle.fonts.isEmpty ? defaultFonts : pStyle.fonts) : rStyle.fonts) : directFonts
                    let bold = wordBoolElement("w:b", in: rPr) ?? rStyle.bold ?? pStyle.bold ?? false
                    let italic = wordBoolElement("w:i", in: rPr) ?? rStyle.italic ?? pStyle.italic ?? false
                    for font in fonts { add(font, bold: bold, italic: italic, to: &usages) }
                }
            }
        }
        return usages
    }

    private static func themeFont(_ xml: String, major: Bool) -> String? {
        let tag = major ? "majorFont" : "minorFont"
        let block = groups("<a:\(tag)>([\\s\\S]*?)</a:\(tag)>", in: xml).first?.first ?? ""
        return firstMatch("<a:latin\\b[^>]*typeface=\"([^\"]+)\"", in: block)
    }

    private static func wordFonts(in body: String, themeMinor: String?, themeMajor: String?) -> [String] {
        let tags = groups("(<w:rFonts\\b[^>]*/?>)", in: body).compactMap { $0.first }
        var fonts: [String] = []
        for tag in tags {
            for attr in ["w:ascii", "w:hAnsi", "w:eastAsia", "w:cs"] {
                if let value = attribute(attr, in: tag), !value.isEmpty { fonts.append(value) }
            }
            for attr in ["w:asciiTheme", "w:hAnsiTheme", "w:eastAsiaTheme", "w:csTheme"] {
                guard let value = attribute(attr, in: tag), value.lowercased().contains("major") else { continue }
                if let themeMajor { fonts.append(themeMajor) }
            }
            // Treat a theme hint as major only when it says macro/major; otherwise it is
            // the minor theme. This catches runs that only carry theme font attributes.
            if attribute("w:asciiTheme", in: tag) != nil || attribute("w:hAnsiTheme", in: tag) != nil {
                for attr in ["w:asciiTheme", "w:hAnsiTheme", "w:eastAsiaTheme", "w:csTheme"] {
                    guard let value = attribute(attr, in: tag), !value.lowercased().contains("major") else { continue }
                    if let themeMinor { fonts.append(themeMinor) }
                }
            }
        }
        return Array(Set(fonts))
    }

    private static func wordBoolElement(_ name: String, in body: String) -> Bool? {
        let tags = groups("(<\(name)\\b[^>]*/?>)", in: body).compactMap { $0.first }
        guard let tag = tags.first else { return nil }
        if let value = attribute("w:val", in: tag) {
            return !["0", "false", "off"].contains(value.lowercased())
        }
        return true
    }

    // MARK: PresentationML

    private static func presentationUsages(_ url: URL) -> [String: Set<FontStyleUsage>] {
        guard let xml = extractXML(url) else { return [:] }
        var usages: [String: Set<FontStyleUsage>] = [:]
        let entries = xml.keys.filter {
            $0.hasPrefix("ppt/slides/") || $0.hasPrefix("ppt/notesSlides/")
                || $0.hasPrefix("ppt/slideLayouts/") || $0.hasPrefix("ppt/slideMasters/")
        }.sorted()
        for entry in entries {
            guard let content = xml[entry] else { continue }
            let blocks = groups("<a:r\\b[^>]*>([\\s\\S]*?)</a:r>", in: content).compactMap { $0.first }
                + groups("<a:fld\\b[^>]*>([\\s\\S]*?)</a:fld>", in: content).compactMap { $0.first }
            for block in blocks {
                guard let rPr = groups("<a:rPr\\b([^>]*)>([\\s\\S]*?)</a:rPr>", in: block).first, rPr.count >= 2 else { continue }
                let attrs = rPr[0]
                let body = rPr[1]
                let bold = boolAttribute("b", in: attrs) ?? false
                let italic = boolAttribute("i", in: attrs) ?? false
                var fonts: [String] = []
                for tag in groups("(<a:(?:latin|ea|cs)\\b[^>]*>)", in: body).compactMap({ $0.first }) {
                    if let value = attribute("typeface", in: tag), !value.isEmpty { fonts.append(value) }
                }
                for font in fonts { add(font, bold: bold, italic: italic, to: &usages) }
            }
        }
        return usages
    }

    // MARK: SpreadsheetML

    private static func spreadsheetUsages(_ url: URL) -> [String: Set<FontStyleUsage>] {
        guard let xml = extractXML(url) else { return [:] }
        guard let styles = xml["xl/styles.xml"] else { return [:] }
        let fontsBlock = groups("<fonts\\b[^>]*>([\\s\\S]*?)</fonts>", in: styles).first?.first ?? ""
        let fonts = groups("<font\\b[^>]*>([\\s\\S]*?)</font>", in: fontsBlock).compactMap { $0.first }
        var firstNamed: String?
        for body in fonts {
            if let name = firstMatch("<(?:name|rFont)\\b[^>]*val=\"([^\"]+)\"", in: body), !name.isEmpty {
                firstNamed = firstNamed ?? name
                break
            }
        }
        var usages: [String: Set<FontStyleUsage>] = [:]
        var current = firstNamed
        for body in fonts {
            if let name = firstMatch("<(?:name|rFont)\\b[^>]*val=\"([^\"]+)\"", in: body), !name.isEmpty { current = name }
            guard let current else { continue }
            let bold = spreadsheetFlag("b", in: body) ?? false
            let italic = spreadsheetFlag("i", in: body) ?? false
            add(current, bold: bold, italic: italic, to: &usages)
        }
        return usages
    }

    private static func spreadsheetFlag(_ name: String, in body: String) -> Bool? {
        guard let tag = groups("(<\(name)\\b[^>]*/?>)", in: body).compactMap({ $0.first }).first else { return nil }
        if let value = attribute("val", in: tag) {
            return !["0", "false", "off"].contains(value.lowercased())
        }
        return true
    }

    // MARK: OpenDocument

    private static func odfUsages(_ url: URL) -> [String: Set<FontStyleUsage>] {
        guard let xml = extractXML(url) else { return [:] }
        var usages: [String: Set<FontStyleUsage>] = [:]
        for entry in ["content.xml", "styles.xml"] {
            guard let content = xml[entry] else { continue }
            let propertyTags = groups("(<style:text-properties\\b[^>]*>)", in: content).compactMap { $0.first }
                + groups("(<style:paragraph-properties\\b[^>]*>)", in: content).compactMap { $0.first }
            for tag in propertyTags {
                var fonts: [String] = []
                for attr in ["style:font-name", "style:font-name-asian", "style:font-name-complex"] {
                    if let value = attribute(attr, in: tag), !value.isEmpty { fonts.append(value) }
                }
                guard !fonts.isEmpty else { continue }
                let weight = attribute("fo:font-weight", in: tag)?.lowercased() ?? ""
                let style = attribute("fo:font-style", in: tag)?.lowercased() ?? ""
                let bold = weight == "bold" || (Int(weight) ?? 400) >= 600
                let italic = style == "italic" || style == "oblique"
                for font in fonts { add(font, bold: bold, italic: italic, to: &usages) }
            }
            // Style definitions may carry font-name and weight/style. The parser above
            // sees those tags directly; declaration-only font faces fall back to Regular.
        }
        return usages
    }
}
