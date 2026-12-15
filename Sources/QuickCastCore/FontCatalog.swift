import Foundation
import CoreText
import CoreGraphics

public enum FontCategory: String, Codable, Sendable {
    case serif, sansSerif, monospace, display, script, symbol, unknown
}

public enum FontScript: String, Codable, CaseIterable, Sendable {
    case latin, cyrillic, greek, han, kana, hangul, arabic, hebrew, devanagari, thai, emoji
}

public enum FontSourceKind: String, Codable, Sendable {
    case system, user, application, embedded, cached, unknown
}

/// One discovered font face with metrics, style traits and script coverage.
public struct CatalogFace: Codable, Sendable {
    public let family: String
    public let styleName: String
    public let postScriptName: String
    public let fullName: String?
    public let category: FontCategory
    public let source: FontSourceKind
    public let path: String?
    public let weight: Int
    public let widthTrait: Double
    public let isItalic: Bool
    public let isMonospace: Bool
    public let coverage: [FontScript]
    public let unitsPerEm: Int
    public let ascent: Double
    public let descent: Double
    public let capHeight: Double
    public let xHeight: Double
    public let averageAdvance: Double
    public let glyphCount: Int

    public init(family: String, styleName: String, postScriptName: String, fullName: String? = nil,
                category: FontCategory, source: FontSourceKind, path: String?, weight: Int,
                widthTrait: Double, isItalic: Bool, isMonospace: Bool, coverage: [FontScript],
                unitsPerEm: Int, ascent: Double, descent: Double, capHeight: Double,
                xHeight: Double, averageAdvance: Double, glyphCount: Int) {
        self.family = family
        self.styleName = styleName
        self.postScriptName = postScriptName
        self.fullName = fullName
        self.category = category
        self.source = source
        self.path = path
        self.weight = weight
        self.widthTrait = widthTrait
        self.isItalic = isItalic
        self.isMonospace = isMonospace
        self.coverage = coverage
        self.unitsPerEm = unitsPerEm
        self.ascent = ascent
        self.descent = descent
        self.capHeight = capHeight
        self.xHeight = xHeight
        self.averageAdvance = averageAdvance
        self.glyphCount = glyphCount
    }
}

public struct FontCatalogSnapshot: Codable, Sendable {
    public let generatedAt: Date
    public let faces: [CatalogFace]

    public init(generatedAt: Date, faces: [CatalogFace]) {
        self.generatedAt = generatedAt
        self.faces = faces
    }

    public var familyNames: [String] {
        Array(Set(faces.map { $0.family.lowercased() })).sorted()
    }
}

/// Shared family-name heuristics for serif/sans/mono/script/display classification.
public enum FontCategoryClassifier {
    private static let symbolKeywords = ["wingdings", "webdings", "symbol", "dingbat", "emoji", "lastresort", "ornament"]
    private static let scriptKeywords = ["script", "handwriting", "hand", "brush", "cursive", "chancery", "chalk", "comic", "marker", "noteworthy", "snell", "zapfino", "bradley"]
    private static let displayKeywords = ["display", "decorative", "banner", "headline", "poster", "stencil", "inline", "shadow", "outline"]
    private static let serifKeywords = [
        "serif", "times", "georgia", "garamond", "baskerville", "palatino", "cambria", "book antiqua",
        "bookman", "century schoolbook", "didot", "bodoni", "caslon", "minion", "constantia",
        "bell mt", "calisto", "perpetua", "hoefler", "cochin", "concorde", "bordeaux", "new york",
        "charter", "athelas", "iowan", "copperplate", "trajan", "goudy", "cormorant", "playfair",
        "lora", "bitter", "merriweather", "crimson", "tinos", "caladea", "gelasio", "libre baskerville",
        "liberation serif", "noto serif", "linux libertine", "dejavu serif", "source serif",
    ]
    private static let sansKeywords = [
        "sans", "helvetica", "arial", "verdana", "tahoma", "trebuchet", "calibri", "segoe", "aptos",
        "futura", "gill", "optima", "geneva", "lucida grande", "myriad", "sf pro", "sf compact",
        "inter", "roboto", "noto sans", "open sans", "lato", "montserrat", "poppins", "franklin",
        "avenir", "gotham", "proxima", "ubuntu", "carlito", "arimo", "liberation sans", "dejavu sans",
        "source sans", "univers", "frutiger", "century gothic", "geneva",
    ]

    public static func category(family: String, isMonospace: Bool, symbolic: Bool = false) -> FontCategory {
        if isMonospace { return .monospace }
        let lower = family.lowercased()
        if symbolic || symbolKeywords.contains(where: { lower.contains($0) }) { return .symbol }
        if scriptKeywords.contains(where: { lower.contains($0) }) { return .script }
        if displayKeywords.contains(where: { lower.contains($0) }) { return .display }
        let tokens = lower.split(whereSeparator: { !$0.isLetter && !$0.isNumber }).map(String.init)
        if lower.contains("sans") || sansKeywords.contains(where: { lower.contains($0) }) || tokens.contains("grotesque") {
            return .sansSerif
        }
        if lower.contains("serif") || serifKeywords.contains(where: { lower.contains($0) }) || tokens.contains("roman") {
            return .serif
        }
        return .unknown
    }
}

/// Local font discovery and persistent catalog.
///
/// Sources: CoreText-registered system/user fonts, user font folders, LibreOffice and
/// Microsoft Office font directories, fonts inside other application bundles' standard
/// Fonts/DFonts resource folders, QuickCast cached/embedded fonts, and installed
/// application-support font folders. The result is cached on disk as JSON; the Settings
/// UI can force a refresh.
public enum FontCatalog {
    private static let lock = NSLock()
    private static var memory: FontCatalogSnapshot?

    // MARK: - Public API

    /// Loads the cached catalog when available (building it on first use or when
    /// `forceRefresh` is true).
    public static func snapshot(forceRefresh: Bool = false) -> FontCatalogSnapshot {
        if !forceRefresh {
            lock.lock()
            if let memory {
                lock.unlock()
                return memory
            }
            lock.unlock()
            if let saved = FontCache.catalogSnapshot() {
                lock.lock()
                memory = saved
                lock.unlock()
                return saved
            }
        }
        return refresh()
    }

    /// Rebuilds the catalog from all local sources and persists it.
    @discardableResult
    public static func refresh(clearAvailabilityCache: Bool = true) -> FontCatalogSnapshot {
        let snapshot = build()
        lock.lock()
        memory = snapshot
        lock.unlock()
        FontCache.saveCatalog(snapshot)
        if clearAvailabilityCache {
            FontCache.clearGoogleAvailability()
            FontCache.clearFontSourceMisses()
            GoogleFontsClient.clearCaches()
        }
        return snapshot
    }

    public static func invalidate() {
        lock.lock()
        memory = nil
        lock.unlock()
    }

    public static func familyNames() -> Set<String> {
        Set(snapshot().faces.map { $0.family.lowercased() })
    }

    /// Families that may be used outside the document that embedded them. Embedded-only
    /// faces are deliberately excluded: they are document-scoped and must never leak
    /// into another conversion or into substitution matching.
    public static func globallyAvailableFamilyNames() -> Set<String> {
        Set(snapshot().faces.filter { $0.source != .embedded }.map { $0.family.lowercased() })
    }

    /// Existing font directories discovered for application/employee fonts. Used both by
    /// the catalog scanner and by FontConfigBuilder so LibreOffice can see these fonts.
    public static func extraFontDirectories() -> [URL] {
        discoveryDirectories()
    }

    // MARK: - Discovery directories

    static func discoveryDirectories() -> [URL] {
        let fm = FileManager.default
        let home = fm.homeDirectoryForCurrentUser
        var candidates: [URL] = [
            home.appendingPathComponent("Library/Fonts", isDirectory: true),
            URL(fileURLWithPath: "/Library/Fonts", isDirectory: true),
            URL(fileURLWithPath: "/System/Library/Fonts", isDirectory: true),
            URL(fileURLWithPath: "/System/Library/Fonts/Supplemental", isDirectory: true),
            home.appendingPathComponent("Library/Application Support/QuickCast/Fonts", isDirectory: true),
            FontManager.installDirectory,
            FontManager.embeddedDirectory,
            home.appendingPathComponent(".fonts", isDirectory: true),
            URL(fileURLWithPath: "/Library/Fonts/Microsoft", isDirectory: true),
            URL(fileURLWithPath: "/Library/Application Support/Microsoft/Office/Fonts", isDirectory: true),
            home.appendingPathComponent("Library/Application Support/Microsoft/Office/Fonts", isDirectory: true),
            home.appendingPathComponent("Library/Group Containers/UBF8T346G9.Office/FontCache", isDirectory: true),
            home.appendingPathComponent("Library/Application Support/Adobe/Fonts", isDirectory: true),
        ]

        if let soffice = DocumentConversionService.locateLibreOffice() {
            let contents = soffice.deletingLastPathComponent().deletingLastPathComponent()
            candidates.append(contents.appendingPathComponent("Resources/fonts/truetype", isDirectory: true))
            candidates.append(contents.appendingPathComponent("Resources/fonts", isDirectory: true))
        }
        candidates.append(URL(fileURLWithPath: "/Applications/LibreOffice.app/Contents/Resources/fonts/truetype", isDirectory: true))

        for app in ["Microsoft Word", "Microsoft Excel", "Microsoft PowerPoint", "Microsoft OneNote"] {
            let resources = URL(fileURLWithPath: "/Applications/\(app).app/Contents/Resources", isDirectory: true)
            candidates.append(resources.appendingPathComponent("DFonts", isDirectory: true))
            candidates.append(resources.appendingPathComponent("Fonts", isDirectory: true))
            candidates.append(resources.appendingPathComponent("fonts", isDirectory: true))
        }

        // Fonts shipped inside other application bundles (/Applications/*.app and
        // ~/Applications/*.app standard resource folders).
        for root in ["/Applications", home.appendingPathComponent("Applications").path] {
            let apps = (try? fm.contentsOfDirectory(atPath: root)) ?? []
            for name in apps where name.hasSuffix(".app") {
                let resources = URL(fileURLWithPath: root)
                    .appendingPathComponent(name)
                    .appendingPathComponent("Contents/Resources", isDirectory: true)
                for sub in ["Fonts", "DFonts", "fonts"] {
                    candidates.append(resources.appendingPathComponent(sub, isDirectory: true))
                }
            }
        }

        // Application-support folders that expose a Fonts directory.
        for root in [home.appendingPathComponent("Library/Application Support"), URL(fileURLWithPath: "/Library/Application Support")] {
            let entries = (try? fm.contentsOfDirectory(at: root, includingPropertiesForKeys: [.isDirectoryKey])) ?? []
            for entry in entries {
                let isDirectory = (try? entry.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) ?? false
                if isDirectory {
                    candidates.append(entry.appendingPathComponent("Fonts", isDirectory: true))
                    candidates.append(entry.appendingPathComponent("fonts", isDirectory: true))
                }
            }
        }

        var seen = Set<String>()
        var result: [URL] = []
        for url in candidates {
            let path = url.standardizedFileURL.path
            guard seen.insert(path).inserted else { continue }
            var isDirectory: ObjCBool = false
            if fm.fileExists(atPath: path, isDirectory: &isDirectory), isDirectory.boolValue {
                result.append(url)
            }
        }
        return result
    }

    // MARK: - Building

    private static let scriptSamples: [(FontScript, String)] = [
        (.latin, "AaZz09"), (.cyrillic, "АаЯя"), (.greek, "ΑαΩω"), (.han, "中文漢字"),
        (.kana, "あいうカタカナ"), (.hangul, "한국어"), (.arabic, "العربية"), (.hebrew, "שלום"),
        (.devanagari, "नमस्ते"), (.thai, "กขค"), (.emoji, "😀"),
    ]

    private static func build() -> FontCatalogSnapshot {
        let downloaded = FontCache.downloadedFamilies()
        var faces: [String: CatalogFace] = [:]

        func add(_ face: CatalogFace) {
            let key = [face.postScriptName.lowercased(), face.family.lowercased(), face.styleName.lowercased()].joined(separator: "|")
            if let existing = faces[key] {
                // Globally available system/application faces must not be shadowed by a
                // document-scoped embedded copy of the same face.
                if existing.source == .embedded && face.source != .embedded {
                    faces[key] = face
                } else if existing.path == nil && face.path != nil {
                    faces[key] = face
                }
            } else {
                faces[key] = face
            }
        }

        let postScriptNames = (CTFontManagerCopyAvailablePostScriptNames() as? [String]) ?? []
        for name in postScriptNames {
            let font = CTFontCreateWithName(name as CFString, 12, nil)
            if let face = makeFace(font: font, fontURL: fileURL(of: font), downloaded: downloaded) {
                add(face)
            }
        }

        for directory in discoveryDirectories() {
            for url in fontFiles(in: directory) {
                guard let descriptors = CTFontManagerCreateFontDescriptorsFromURL(url as CFURL) as? [CTFontDescriptor] else { continue }
                for descriptor in descriptors {
                    let font = CTFontCreateWithFontDescriptor(descriptor, 12, nil)
                    if let face = makeFace(font: font, fontURL: url, downloaded: downloaded) {
                        add(face)
                    }
                }
            }
        }

        let sorted = faces.values.sorted {
            if $0.family.lowercased() != $1.family.lowercased() { return $0.family.lowercased() < $1.family.lowercased() }
            if $0.styleName.lowercased() != $1.styleName.lowercased() { return $0.styleName.lowercased() < $1.styleName.lowercased() }
            return $0.postScriptName < $1.postScriptName
        }
        return FontCatalogSnapshot(generatedAt: Date(), faces: sorted)
    }

    private static func fontFiles(in directory: URL) -> [URL] {
        let fm = FileManager.default
        var files: [URL] = []
        guard let enumerator = fm.enumerator(
            at: directory,
            includingPropertiesForKeys: [.isRegularFileKey],
            options: [.skipsHiddenFiles, .skipsPackageDescendants]
        ) else { return [] }
        for case let url as URL in enumerator {
            let ext = url.pathExtension.lowercased()
            guard ["ttf", "otf", "ttc"].contains(ext) else { continue }
            if (try? url.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true {
                files.append(url)
            }
        }
        return files
    }

    private static func fileURL(of font: CTFont) -> URL? {
        let descriptor = CTFontCopyFontDescriptor(font)
        guard let value = CTFontDescriptorCopyAttribute(descriptor, kCTFontURLAttribute) else { return nil }
        if let url = value as? URL { return url }
        if let nsurl = value as? NSURL { return nsurl as URL }
        return nil
    }

    private static func makeFace(font: CTFont, fontURL: URL?, downloaded: Set<String>) -> CatalogFace? {
        let family = CTFontCopyFamilyName(font) as String
        let fullName = CTFontCopyFullName(font) as String
        let postScript = CTFontCopyPostScriptName(font) as String
        let style = (CTFontCopyName(font, kCTFontStyleNameKey) as String?) ?? ""
        let symbolic = CTFontGetSymbolicTraits(font)
        let isMonospace = symbolic.contains(.traitMonoSpace)
        let isItalic = symbolic.contains(.traitItalic) || style.lowercased().contains("italic") || style.lowercased().contains("oblique")

        let traits = CTFontCopyTraits(font) as NSDictionary
        let weightTrait = (traits[kCTFontWeightTrait] as? NSNumber)?.doubleValue ?? 0
        let widthTrait = (traits[kCTFontWidthTrait] as? NSNumber)?.doubleValue ?? 0
        let weight = nominalWeight(styleName: style, weightTrait: weightTrait)
        var category = FontCategoryClassifier.category(family: family, isMonospace: isMonospace)
        if category == .unknown, let path = fontURL?.path {
            category = categoryFromFileTable(path) ?? .unknown
        }

        let size: CGFloat = 12
        var coverage: [FontScript] = []
        for (script, sample) in scriptSamples where tokenCoverage(font, sample: sample) {
            coverage.append(script)
        }

        return CatalogFace(
            family: family,
            styleName: style.isEmpty ? fullName : style,
            postScriptName: postScript,
            fullName: fullName,
            category: category,
            source: sourceKind(for: fontURL, family: family, downloaded: downloaded),
            path: fontURL?.path,
            weight: weight,
            widthTrait: widthTrait,
            isItalic: isItalic,
            isMonospace: isMonospace,
            coverage: coverage,
            unitsPerEm: Int(CTFontGetUnitsPerEm(font)),
            ascent: Double(CTFontGetAscent(font) / size),
            descent: Double(CTFontGetDescent(font) / size),
            capHeight: Double(CTFontGetCapHeight(font) / size),
            xHeight: Double(CTFontGetXHeight(font) / size),
            averageAdvance: averageAdvance(font, size: size),
            glyphCount: Int(CTFontGetGlyphCount(font))
        )
    }

    private static func averageAdvance(_ font: CTFont, size: CGFloat) -> Double {
        let sample = Array("The quick brown fox jumps over the lazy dog 0123456789".utf16)
        var glyphs = [CGGlyph](repeating: 0, count: sample.count)
        guard CTFontGetGlyphsForCharacters(font, sample, &glyphs, sample.count) else { return 0.5 }
        var advances = [CGSize](repeating: .zero, count: sample.count)
        CTFontGetAdvancesForGlyphs(font, .horizontal, glyphs, &advances, sample.count)
        let total = advances.reduce(0.0) { $0 + Double($1.width) }
        return total / Double(max(1, sample.count)) / Double(size)
    }

    private static func tokenCoverage(_ font: CTFont, sample: String) -> Bool {
        let chars = Array(sample.utf16)
        guard !chars.isEmpty else { return false }
        var glyphs = [CGGlyph](repeating: 0, count: chars.count)
        guard CTFontGetGlyphsForCharacters(font, chars, &glyphs, chars.count) else { return false }
        return glyphs.allSatisfy { $0 != 0 }
    }

    private static func nominalWeight(styleName: String, weightTrait: Double) -> Int {
        let style = styleName.lowercased()
        if style.contains("thin") || style.contains("hairline") { return 100 }
        if style.contains("extralight") || style.contains("ultralight") { return 200 }
        if style.contains("light") { return 300 }
        if style.contains("semibold") || style.contains("demibold") { return 600 }
        if style.contains("extrabold") || style.contains("ultrabold") { return 800 }
        if style.contains("black") || style.contains("heavy") { return 900 }
        if style.contains("bold") { return 700 }
        if style.contains("medium") { return 500 }
        let mapped = 400 + Int((weightTrait * 500).rounded())
        return min(900, max(100, ((mapped + 50) / 100) * 100))
    }

    private static func categoryFromFileTable(_ path: String) -> FontCategory? {
        guard let handle = try? FileHandle(forReadingFrom: URL(fileURLWithPath: path)) else { return nil }
        defer { try? handle.close() }
        guard let head = try? handle.read(upToCount: 12), head.count >= 12 else { return nil }
        let bytes = [UInt8](head)
        let tag = String(bytes: bytes[0..<4], encoding: .ascii) ?? ""
        guard tag != "ttcf" else { return nil }
        let numTables = (Int(bytes[4]) << 8) | Int(bytes[5])
        guard numTables > 0, numTables < 512 else { return nil }
        guard let tableData = try? handle.read(upToCount: numTables * 16), tableData.count >= numTables * 16 else { return nil }
        let tables = [UInt8](tableData)
        var os2Offset = 0
        for index in 0..<numTables {
            let record = index * 16
            let tableTag = String(bytes: tables[record..<(record + 4)], encoding: .ascii) ?? ""
            if tableTag == "OS/2" {
                os2Offset = (Int(tables[record + 8]) << 24) | (Int(tables[record + 9]) << 16) | (Int(tables[record + 10]) << 8) | Int(tables[record + 11])
                break
            }
        }
        guard os2Offset > 30 else { return nil }
        try? handle.seek(toOffset: UInt64(os2Offset + 30))
        guard let familyClassData = try? handle.read(upToCount: 6), familyClassData.count >= 6 else { return nil }
        let classBytes = [UInt8](familyClassData)
        let sFamilyClass = (Int(classBytes[4]) << 8) | Int(classBytes[5])
        let classID = (sFamilyClass >> 8) & 0xFF
        switch classID {
        case 1...7: return .serif
        case 8: return .sansSerif
        case 9: return .display
        case 10: return .script
        case 12: return .symbol
        default: return nil
        }
    }

    private static func sourceKind(for url: URL?, family: String, downloaded: Set<String>) -> FontSourceKind {
        guard let path = url?.resolvingSymlinksInPath().path else { return .system }
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        if path.hasPrefix(FontManager.embeddedDirectory.resolvingSymlinksInPath().path) { return .embedded }
        if path.hasPrefix(FontManager.installDirectory.resolvingSymlinksInPath().path) {
            return downloaded.contains(family.lowercased()) ? .cached : .user
        }
        if path.hasPrefix("/System/") || path.hasPrefix("/Library/Fonts") { return .system }
        if path.hasPrefix(home + "/Library/Fonts") { return downloaded.contains(family.lowercased()) ? .cached : .user }
        if path.hasPrefix("/Applications/") || path.contains("/Library/Application Support/") || path.contains("Library/Group Containers") {
            return .application
        }
        if path.hasPrefix(FontCache.storageDirectory.path) { return .embedded }
        return .unknown
    }
}
