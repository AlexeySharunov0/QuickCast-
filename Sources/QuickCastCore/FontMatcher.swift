import Foundation

public struct FontStyleRequirements: Sendable {
    public var usesBold: Bool
    public var usesItalic: Bool

    public init(usesBold: Bool = false, usesItalic: Bool = false) {
        self.usesBold = usesBold
        self.usesItalic = usesItalic
    }
}

public struct FontSubstitutionMatch: Sendable {
    public let family: String
    public let score: Double
    public let rationale: String

    public init(family: String, score: Double = 0, rationale: String = "") {
        self.family = family
        self.score = score
        self.rationale = rationale
    }
}

/// What the document itself needs from a replacement font: which scripts actually occur
/// in its text, and whether bold/italic runs are present.
public struct FontDocumentProfile: Sendable {
    public let scripts: Set<FontScript>
    public let usesBold: Bool
    public let usesItalic: Bool

    public init(scripts: Set<FontScript>, usesBold: Bool, usesItalic: Bool) {
        self.scripts = scripts
        self.usesBold = usesBold
        self.usesItalic = usesItalic
    }

    public static let latinDefault = FontDocumentProfile(scripts: [.latin], usesBold: false, usesItalic: false)

    public var styleRequirements: FontStyleRequirements {
        FontStyleRequirements(usesBold: usesBold, usesItalic: usesItalic)
    }

    public static func analyze(url: URL) -> FontDocumentProfile {
        analyze(urls: [url])
    }

    public static func analyze(urls: [URL]) -> FontDocumentProfile {
        var scripts = Set<FontScript>()
        var usesBold = false
        var usesItalic = false
        for url in urls {
            let format = FileTypeDetector.specificFormat(of: url)
            if let extracted = try? TextExtractionService.extract(from: url, format: format) {
                scripts.formUnion(FontScriptDetector.scripts(in: String(extracted.text.prefix(300_000))))
            }
            let usage = FontStyleDetector.usage(in: url, format: format)
            usesBold = usesBold || usage.bold
            usesItalic = usesItalic || usage.italic
        }
        if scripts.isEmpty { scripts.insert(.latin) }
        return FontDocumentProfile(scripts: scripts, usesBold: usesBold, usesItalic: usesItalic)
    }
}

public enum FontScriptDetector {
    public static func scripts(in text: String) -> Set<FontScript> {
        var scripts = Set<FontScript>()
        for scalar in text.unicodeScalars {
            if let script = script(for: scalar) {
                scripts.insert(script)
            }
        }
        return scripts
    }

    private static func script(for scalar: Unicode.Scalar) -> FontScript? {
        switch scalar.value {
        case 0x0041...0x005A, 0x0061...0x007A, 0x00C0...0x024F, 0x1E00...0x1EFF:
            return .latin
        case 0x0370...0x03FF, 0x1F00...0x1FFF:
            return .greek
        case 0x0400...0x052F, 0x2DE0...0x2DFF, 0xA640...0xA69F:
            return .cyrillic
        case 0x3040...0x309F, 0x30A0...0x30FF, 0x31F0...0x31FF:
            return .kana
        case 0x3400...0x4DBF, 0x4E00...0x9FFF, 0xF900...0xFAFF:
            return .han
        case 0x1100...0x11FF, 0x3130...0x318F, 0xA960...0xA97F, 0xAC00...0xD7AF:
            return .hangul
        case 0x0600...0x06FF, 0x0750...0x077F, 0x08A0...0x08FF, 0xFB50...0xFDFF, 0xFE70...0xFEFF:
            return .arabic
        case 0x0590...0x05FF:
            return .hebrew
        case 0x0900...0x097F, 0xA8E0...0xA8FF:
            return .devanagari
        case 0x0E00...0x0E7F:
            return .thai
        case 0x1F000...0x1FAFF, 0x2600...0x27BF:
            return .emoji
        default:
            return nil
        }
    }
}

enum FontStyleDetector {
    static func usage(in url: URL, format: FileFormat) -> (bold: Bool, italic: Bool) {
        let archiveFormats: Set<FileFormat> = [.docx, .docm, .xlsx, .xlsm, .pptx, .pptm, .odt, .ods, .odp]
        if archiveFormats.contains(format) {
            guard let entries = TextExtractionService.zipEntries(url) else { return (false, false) }
            var xml = ""
            for entry in entries {
                let isRelevant: Bool
                switch format {
                case .docx, .docm:
                    isRelevant = entry == "word/document.xml" || entry == "word/styles.xml"
                        || entry.hasPrefix("word/header") || entry.hasPrefix("word/footer") || entry.hasPrefix("word/numbering")
                case .xlsx, .xlsm:
                    isRelevant = entry == "xl/styles.xml"
                case .pptx, .pptm:
                    isRelevant = entry.hasPrefix("ppt/slides/slide") && entry.hasSuffix(".xml")
                case .odt, .ods, .odp:
                    isRelevant = entry == "content.xml" || entry == "styles.xml"
                default:
                    isRelevant = false
                }
                guard isRelevant, let data = TextExtractionService.zipData(url, entry) else { continue }
                xml += String(data: data, encoding: .utf8) ?? ""
            }
            switch format {
            case .docx, .docm:
                return (hasElement(xml, name: "w:b"), hasElement(xml, name: "w:i"))
            case .xlsx, .xlsm:
                return (hasElement(xml, name: "b"), hasElement(xml, name: "i"))
            case .pptx, .pptm:
                return (hasAttribute(xml, name: "b"), hasAttribute(xml, name: "i"))
            default:
                return (xml.range(of: #"fo:font-weight="(?:bold|semibold|[6-9]00)""#, options: .regularExpression) != nil,
                        xml.range(of: #"fo:font-style="italic""#, options: .regularExpression) != nil)
            }
        }

        switch format {
        case .html:
            let text = (try? TextExtractionService.readText(url)) ?? ""
            let bold = text.range(of: #"(?i)(font-weight\s*:\s*(?:bold|[6-9]00))|<b[\s>]"#, options: .regularExpression) != nil
            let italic = text.range(of: #"(?i)(font-style\s*:\s*italic)|<i[\s>]"#, options: .regularExpression) != nil
            return (bold, italic)
        case .rtf:
            let text = String(decoding: (try? Data(contentsOf: url)) ?? Data(), as: UTF8.self)
            return (text.range(of: #"\\b(?![a-zA-Z])"#, options: .regularExpression) != nil,
                    text.range(of: #"\\i(?![a-zA-Z])"#, options: .regularExpression) != nil)
        default:
            return (false, false)
        }
    }

    private static func hasElement(_ xml: String, name: String) -> Bool {
        let withoutOff = xml.replacingOccurrences(
            of: "<\(name)\\b[^>]*\\b(?:w:)?val=\"(?:0|false|off)\"[^>]*/?>",
            with: "", options: .regularExpression
        )
        return withoutOff.range(of: "<\(name)(?:\\s[^>]*)?/?>", options: .regularExpression) != nil
    }

    private static func hasAttribute(_ xml: String, name: String) -> Bool {
        xml.range(of: "\\b\(name)=\"(?:1|true)\"", options: .regularExpression) != nil
    }
}

/// Metric/category/style/coverage-aware substitution matcher for genuinely unavailable
/// fonts. Known metric-compatible families (Calibri→Carlito, Arial→Arimo, Times New
/// Roman→Tinos, …) are handled before this matcher by FontManager; this engine picks the
/// best locally available family otherwise instead of always using Inter.
public enum FontMatcher {
    private static let knownCategories: [String: FontCategory] = [
        "calibri": .sansSerif, "calibri light": .sansSerif, "cambria": .serif, "cambria math": .serif,
        "aptos": .sansSerif, "aptos display": .sansSerif, "aptos narrow": .sansSerif,
        "segoe ui": .sansSerif, "segoe ui semibold": .sansSerif, "segoe ui light": .sansSerif,
        "segoe ui display": .sansSerif, "georgia": .serif, "garamond": .serif, "book antiqua": .serif,
        "palatino": .serif, "palatino linotype": .serif, "consolas": .monospace, "arial": .sansSerif,
        "arial narrow": .sansSerif, "times new roman": .serif, "courier new": .monospace,
        "verdana": .sansSerif, "tahoma": .sansSerif, "trebuchet ms": .sansSerif,
        "comic sans ms": .script, "franklin gothic book": .sansSerif, "century gothic": .sansSerif,
        "lucida grande": .sansSerif, "lucida console": .monospace, "helvetica": .sansSerif,
        "helvetica neue": .sansSerif, "inter": .sansSerif, "carlito": .sansSerif, "caladea": .serif,
        "roboto": .sansSerif, "open sans": .sansSerif, "lato": .sansSerif, "montserrat": .sansSerif,
        "poppins": .sansSerif, "noto sans": .sansSerif, "noto serif": .serif, "source sans 3": .sansSerif,
        "source sans pro": .sansSerif, "source code pro": .monospace, "eb garamond": .serif,
        "libre franklin": .sansSerif, "arimo": .sansSerif, "tinos": .serif, "cousine": .monospace,
        "gelasio": .serif, "liberation sans": .sansSerif, "liberation serif": .serif,
        "liberation mono": .monospace, "liberation sans narrow": .sansSerif, "dejavu sans": .sansSerif,
        "dejavu serif": .serif, "dejavu sans mono": .monospace, "courier": .monospace,
        "menlo": .monospace, "monaco": .monospace, "andale mono": .monospace, "sf mono": .monospace,
    ]

    private static let preferredFamilies: Set<String> = [
        "helvetica neue", "helvetica", "arial", "georgia", "times new roman", "menlo", "monaco",
        "palatino", "verdana", "tahoma", "trebuchet ms", "inter", "liberation sans", "liberation serif",
        "carlito", "caladea", "courier new", "andale mono", "new york", "sf pro text", "sf pro display",
        "pingfang sc", "hiragino sans gb", "songti sc", "noto sans", "noto serif",
    ]

    public static func categoryHint(for family: String) -> FontCategory? {
        let key = FontManager.normalize(family)
        if let known = knownCategories[key] { return known }
        if let mapping = FontManager.candidates[key] {
            let inferred = FontCategoryClassifier.category(family: mapping.family, isMonospace: isMonospaceHint(mapping.family))
            if inferred != .unknown { return inferred }
        }
        let inferred = FontCategoryClassifier.category(family: family, isMonospace: isMonospaceHint(family))
        return inferred == .unknown ? nil : inferred
    }

    private static func isMonospaceHint(_ family: String) -> Bool {
        let lower = family.lowercased()
        return ["mono", "code", "consol", "courier", "menlo", "monaco", "andale", "fixed"].contains { lower.contains($0) }
    }

    private struct FamilyProfile {
        let family: String
        let category: FontCategory
        let faces: [CatalogFace]
        let scripts: Set<FontScript>
        let hasBold: Bool
        let hasItalic: Bool
        let weights: [Int]
        let widthTrait: Double
        let averageAdvance: Double
        let ascent: Double
        let descent: Double
        let capHeight: Double
    }

    private struct MetricsPrototype {
        let averageAdvance: Double
        let ascent: Double
        let descent: Double
        let capHeight: Double
    }

    public static func bestSubstitute(
        for requested: String,
        availableFamilies: Set<String>,
        catalog: FontCatalogSnapshot,
        requiredScripts: Set<FontScript>,
        styleRequirements: FontStyleRequirements = FontStyleRequirements(),
        preferredCategory: FontCategory? = nil
    ) -> FontSubstitutionMatch? {
        let normalizedAvailable = Set(availableFamilies.map(FontManager.normalize))
        let requestedKey = FontManager.normalize(requested)
        let required = requiredScripts.isEmpty ? [FontScript.latin] : Array(requiredScripts)

        var grouped: [String: [CatalogFace]] = [:]
        for face in catalog.faces {
            // Embedded faces are document-scoped; they are not candidates outside their
            // own document.
            guard face.source != .embedded else { continue }
            let key = FontManager.normalize(face.family)
            guard normalizedAvailable.contains(key), key != requestedKey else { continue }
            grouped[key, default: []].append(face)
        }

        var profiles: [FamilyProfile] = []
        for (key, faces) in grouped {
            guard let first = faces.first else { continue }
            let lower = first.family.lowercased()
            if lower.hasPrefix(".") || lower.contains("lastresort") || lower.contains("emoji") { continue }
            let category = dominantCategory(faces: faces, family: first.family)
            if category == .symbol { continue }
            let weights = Array(Set(faces.map(\.weight))).sorted()
            let regular = faces.first(where: { !$0.isItalic && $0.weight <= 500 }) ?? faces.first!
            profiles.append(FamilyProfile(
                family: first.family,
                category: category,
                faces: faces,
                scripts: Set(faces.flatMap(\.coverage)),
                hasBold: faces.contains { $0.weight >= 600 || $0.styleName.lowercased().contains("bold") },
                hasItalic: faces.contains(where: \.isItalic),
                weights: weights,
                widthTrait: regular.widthTrait,
                averageAdvance: regular.averageAdvance,
                ascent: regular.ascent,
                descent: regular.descent,
                capHeight: regular.capHeight
            ))
        }
        guard !profiles.isEmpty else { return fallbackMatch(available: normalizedAvailable) }

        let preferred = preferredCategory ?? categoryHint(for: requested)
        let nameTokens = tokens(requested)
        let weightHint = weightHint(from: requestedKey)
        let widthHint = widthHint(from: requestedKey)
        let wantsItalic = styleRequirements.usesItalic || requestedKey.contains("italic") || requestedKey.contains("oblique")

        // Prefer candidates covering every required script; only fall back to partial
        // coverage when no local family covers the document's scripts.
        let fullCoverage = profiles.filter { profile in
            required.allSatisfy { script in
                script == .emoji || profile.scripts.contains(script)
            }
        }
        let pool = fullCoverage.isEmpty ? profiles : fullCoverage

        let prototypes = metricsPrototypes(profiles: profiles)

        func score(_ profile: FamilyProfile) -> (Double, [String]) {
            var value = 0.0
            var reasons: [String] = []
            let covered = required.filter { $0 == .emoji || profile.scripts.contains($0) }.count
            if covered == required.count {
                value += 8
                reasons.append("covers \(required.map(\.rawValue).joined(separator: "/"))")
            } else {
                value += Double(covered) * 2.0
            }
            if let preferred, preferred != .unknown, preferred != .symbol {
                if profile.category == preferred {
                    value += 6
                    reasons.append(preferred.rawValue)
                } else if profile.category == .unknown {
                    value += 0.5
                } else {
                    value -= 3.0
                }
            }
            if styleRequirements.usesBold {
                value += profile.hasBold ? 2.0 : -2.0
                if profile.hasBold { reasons.append("bold face") }
            } else if profile.hasBold {
                value += 0.3
            }
            if wantsItalic {
                value += profile.hasItalic ? 2.0 : -2.0
                if profile.hasItalic { reasons.append("italic face") }
            } else if profile.hasItalic {
                value += 0.3
            }
            if let hint = weightHint {
                let nearest = profile.weights.min(by: { abs($0 - hint) < abs($1 - hint) }) ?? 400
                value += max(0, 2.2 - Double(abs(nearest - hint)) / 200.0)
                if abs(nearest - hint) <= 150 { reasons.append("weight \(nearest)") }
            }
            if let widthHint {
                value += max(0, 2.2 - abs(profile.widthTrait - widthHint) * 3.0)
                if abs(profile.widthTrait - widthHint) < 0.35 { reasons.append("matching width") }
            }
            if let prototype = prototypes[profile.category] {
                let widthDelta = abs(profile.averageAdvance - prototype.averageAdvance) / max(0.05, prototype.averageAdvance)
                let heightDelta = abs(profile.ascent - prototype.ascent) + abs(profile.descent - prototype.descent)
                value += max(0, 1.6 - widthDelta * 2.5)
                value += max(0, 0.8 - heightDelta * 2.0)
                if widthDelta < 0.12 { reasons.append("common \(profile.category.rawValue) metrics") }
            }
            let candidateTokens = tokens(profile.family)
            let overlap = Set(nameTokens).intersection(candidateTokens).filter { token in
                !["regular", "bold", "italic", "semibold", "medium", "light", "display", "text", "font", "sans", "serif", "mono", "narrow", "condensed", "wide", "new"].contains(token)
            }
            if !overlap.isEmpty { value += min(1.8, Double(overlap.count) * 0.7) }
            if FontManager.normalize(profile.family).contains(requestedKey) || requestedKey.contains(FontManager.normalize(profile.family)) {
                value += 0.4
            }
            if preferredFamilies.contains(FontManager.normalize(profile.family)) { value += 0.6 }
            value += min(Double(profile.faces.count), 4) * 0.12
            return (value, reasons)
        }

        let ranked = pool.map { profile -> (FamilyProfile, Double, [String]) in
            let (value, reasons) = score(profile)
            return (profile, value, reasons)
        }.sorted { lhs, rhs in
            if lhs.1 != rhs.1 { return lhs.1 > rhs.1 }
            return lhs.0.family.lowercased() < rhs.0.family.lowercased()
        }
        guard let best = ranked.first else { return fallbackMatch(available: normalizedAvailable) }
        var seenReasons = Set<String>()
        let rationaleParts = best.2.filter { seenReasons.insert($0).inserted }
        let rationale = rationaleParts.isEmpty ? "closest available font" : rationaleParts.joined(separator: ", ")
        return FontSubstitutionMatch(family: best.0.family, score: best.1, rationale: rationale)
    }

    private static func dominantCategory(faces: [CatalogFace], family: String) -> FontCategory {
        var counts: [FontCategory: Int] = [:]
        for face in faces where face.category != .unknown {
            counts[face.category, default: 0] += 1
        }
        if let best = counts.max(by: { $0.value < $1.value })?.key, best != .unknown { return best }
        return FontCategoryClassifier.category(family: family, isMonospace: faces.contains(where: \.isMonospace))
    }

    private static func metricsPrototypes(profiles: [FamilyProfile]) -> [FontCategory: MetricsPrototype] {
        var result: [FontCategory: MetricsPrototype] = [:]
        for category in [FontCategory.sansSerif, .serif, .monospace, .display, .script] {
            let members = profiles.filter { $0.category == category }
            guard members.count >= 2 else { continue }
            result[category] = MetricsPrototype(
                averageAdvance: median(members.map(\.averageAdvance)),
                ascent: median(members.map(\.ascent)),
                descent: median(members.map(\.descent)),
                capHeight: median(members.map(\.capHeight))
            )
        }
        return result
    }

    private static func median(_ values: [Double]) -> Double {
        let sorted = values.sorted()
        guard !sorted.isEmpty else { return 0 }
        return sorted[sorted.count / 2]
    }

    private static func weightHint(from lowerName: String) -> Int? {
        if lowerName.contains("extralight") || lowerName.contains("ultralight") { return 200 }
        if lowerName.contains("thin") || lowerName.contains("hairline") { return 100 }
        if lowerName.contains("light") { return 300 }
        if lowerName.contains("semibold") || lowerName.contains("demibold") { return 600 }
        if lowerName.contains("extrabold") || lowerName.contains("ultrabold") { return 800 }
        if lowerName.contains("black") || lowerName.contains("heavy") { return 900 }
        if lowerName.contains("bold") { return 700 }
        if lowerName.contains("medium") { return 500 }
        return nil
    }

    private static func widthHint(from lowerName: String) -> Double? {
        if lowerName.contains("narrow") || lowerName.contains("condensed") || lowerName.contains("compressed") { return -0.6 }
        if lowerName.contains("expanded") || lowerName.contains("extended") || lowerName.contains("wide") { return 0.6 }
        return nil
    }

    private static func tokens(_ value: String) -> [String] {
        value.lowercased().split(whereSeparator: { !$0.isLetter && !$0.isNumber }).map(String.init)
    }

    private static func fallbackMatch(available: Set<String>) -> FontSubstitutionMatch? {
        for family in ["Helvetica Neue", "Helvetica", "Arial", "Times New Roman", "Georgia", "Menlo",
                       "Courier New", "Liberation Sans", "Liberation Serif", "Inter"] {
            if available.contains(FontManager.normalize(family)) {
                return FontSubstitutionMatch(family: family, score: 0, rationale: "fallback available font")
            }
        }
        return nil
    }
}
