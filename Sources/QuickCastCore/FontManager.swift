import Foundation
import CoreText

/// Basic info parsed from an SFNT font file (name/OS-2 tables).
public struct FontFileInfo: Sendable {
    public let family: String?
    public let fullName: String?
    public let style: String?
    public let fsType: UInt16
    /// OS/2 fsType bit 3 (0x0008) means "installable embedding".
    public var installable: Bool { fsType == 0 || (fsType & 0x0008) != 0 }
    public var embeddingPermissions: FontEmbeddingPermissions { FontEmbeddingPermissions(rawValue: fsType) }
    /// Legacy convenience flag: whether the embedded font may be used to render its own
    /// document. See `embeddingPermissions` for the full rendering/installation/
    /// redistribution distinction.
    public var allowsEmbedding: Bool { embeddingPermissions.allowsRenderingFromDocument }
}

/// OS/2 fsType permissions, kept separate so rendering, installation and redistribution
/// are not conflated. An embedded font may be used to render its own document when its
/// flags permit embedding; restricted-license and bitmap-only fonts are not used that way.
/// Permission to render is never treated as permission to install or redistribute.
public struct FontEmbeddingPermissions: Sendable {
    public let rawValue: UInt16

    public init(rawValue: UInt16) { self.rawValue = rawValue }

    /// Document-scoped rendering of a font that is already part of the source document.
    /// Restricted-license and bitmap-only embedding do not permit extracting/using the
    /// outline font this way. Preview/print, editable and installable embedding do.
    public var allowsRenderingFromDocument: Bool {
        if isRestrictedLicense { return false }
        if isBitmapOnly { return false }
        return true
    }
    /// Only "installable embedding" (fsType == 0) clearly permits system installation.
    public var allowsSystemInstallation: Bool { rawValue == 0 }
    public var allowsRedistribution: Bool { rawValue == 0 }
    public var isRestrictedLicense: Bool { (rawValue & 0x0002) != 0 }
    public var isPreviewAndPrintOnly: Bool { (rawValue & 0x0004) != 0 && (rawValue & 0x0008) == 0 }
    public var isEditableEmbedding: Bool { (rawValue & 0x0008) != 0 }
    public var allowsSubsetting: Bool { (rawValue & 0x0100) == 0 }
    public var isBitmapOnly: Bool { (rawValue & 0x0200) != 0 }

    public var summary: String {
        if rawValue == 0 { return "installable embedding" }
        var parts: [String] = []
        if isRestrictedLicense { parts.append("restricted license embedding") }
        if isPreviewAndPrintOnly { parts.append("preview & print embedding only") }
        if isEditableEmbedding { parts.append("editable embedding") }
        if (rawValue & 0x0100) != 0 { parts.append("no subsetting") }
        if isBitmapOnly { parts.append("bitmap embedding only") }
        return parts.isEmpty ? "embedding restricted" : parts.joined(separator: ", ")
    }
}

public struct EmbeddedFont: Sendable {
    public let family: String?
    public let declaredName: String?
    public let styleName: String?
    public let fileName: String
    public let data: Data

    public init(family: String?, declaredName: String? = nil, styleName: String? = nil,
                fileName: String, data: Data) {
        self.family = family
        self.declaredName = declaredName
        self.styleName = styleName
        self.fileName = fileName
        self.data = data
    }
}

struct EmbeddedFontInfo {
    var fonts: [EmbeddedFont] = []
    var fontDirectory: URL?
    var declaredNames: Set<String> = []
    var internalFamilies: Set<String> = []
    /// Names that may legally be used to render the source document.
    var usableNames: Set<String> = []
    /// Embedded fonts whose embedding permissions do not permit rendering.
    var restrictedNames: Set<String> = []
    var restrictedReasons: [String: String] = [:]
    var aliases: [String: String] = [:]
    var permissions: [String: FontEmbeddingPermissions] = [:]

    var allNames: Set<String> { declaredNames.union(internalFamilies) }
}


/// Font management built around a persistent local catalog and cache:
/// 1. discovered system, user, application/Office/LibreOffice and cached fonts;
/// 2. embedded fonts in the document itself (validated and used only when OS/2 fsType
///    permissions allow rendering; scoped to the source document);
/// 3. metric/category/coverage-aware matching against locally available families,
///    preferring metric-compatible open substitutes;
/// 4. legally redistributable open-source families from Google Fonts (OFL/Apache/UFL)
///    installed only with explicit user permission.
///
/// Proprietary originals that cannot be legally downloaded (Aptos, Calibri, Segoe UI, …)
/// are replaced by the best local family, and the limitation and rationale are reported to
/// the user instead of silently substituting. Explicitly accepted substitutions are
/// remembered in the persistent cache so repeat conversions need not prompt again.
public enum FontManager {

    public static let installDirectory = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent("Library/Fonts", isDirectory: true)
    public static var embeddedDirectory: URL {
        FontCache.storageDirectory.appendingPathComponent("Embedded", isDirectory: true)
    }

    /// Requested family (lowercase) → open-source family to install.
    static let candidates: [String: (family: String, proprietary: Bool)] = [
        "calibri": ("Carlito", true),
        "calibri light": ("Carlito", true),
        "cambria": ("Caladea", true),
        "cambria math": ("Caladea", true),
        "aptos": ("Inter", true),
        "aptos display": ("Inter", true),
        "aptos narrow": ("Liberation Sans Narrow", true),
        "segoe ui": ("Inter", true),
        "segoe ui semibold": ("Inter", true),
        "segoe ui light": ("Inter", true),
        "segoe ui display": ("Inter", true),
        "georgia": ("Gelasio", true),
        "garamond": ("EB Garamond", true),
        "book antiqua": ("EB Garamond", true),
        "palatino": ("EB Garamond", true),
        "palatino linotype": ("EB Garamond", true),
        "consolas": ("Source Code Pro", true),
        "arial": ("Arimo", true),
        "arial narrow": ("Liberation Sans Narrow", true),
        "times new roman": ("Tinos", true),
        "courier new": ("Cousine", true),
        "verdana": ("Noto Sans", true),
        "tahoma": ("Noto Sans", true),
        "trebuchet ms": ("Noto Sans", true),
        "comic sans ms": ("Comic Neue", true),
        "franklin gothic book": ("Libre Franklin", true),
        "century gothic": ("Questrial", true),
        "lucida grande": ("Lunasima", true),
        "lucida console": ("Source Code Pro", true),
        "helvetica": ("Arimo", true),
        "helvetica neue": ("Arimo", true),
        "inter": ("Inter", false),
        "carlito": ("Carlito", false),
        "caladea": ("Caladea", false),
        "roboto": ("Roboto", false),
        "open sans": ("Open Sans", false),
        "lato": ("Lato", false),
        "montserrat": ("Montserrat", false),
        "poppins": ("Poppins", false),
        "noto sans": ("Noto Sans", false),
        "noto serif": ("Noto Serif", false),
        "source sans 3": ("Source Sans 3", false),
        "source sans pro": ("Source Sans 3", false),
        "source code pro": ("Source Code Pro", false),
        "eb garamond": ("EB Garamond", false),
        "libre franklin": ("Libre Franklin", false),
        "arimo": ("Arimo", false),
        "tinos": ("Tinos", false),
        "cousine": ("Cousine", false),
        "gelasio": ("Gelasio", false),
    ]

    private static let lock = NSLock()
    private static var cachedFamilies: Set<String>?
    private static var installedNames: Set<String> = []

    private static let bundledFamilies: Set<String> = [
        "carlito", "caladea", "liberation sans", "liberation serif", "liberation mono",
        "liberation sans narrow", "dejavu sans", "dejavu serif", "dejavu sans mono",
        "noto sans", "noto serif", "linux libertine g", "linux biolinum g",
    ]

    // MARK: - Queries

    static func normalize(_ name: String) -> String {
        name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }

    public static func availableFamilies() -> Set<String> {
        lock.lock()
        if let cachedFamilies {
            defer { lock.unlock() }
            return cachedFamilies
        }
        lock.unlock()
        var families = Set<String>()
        let coreTextNames = (CTFontManagerCopyAvailableFontFamilyNames() as NSArray).compactMap { $0 as? String }
        for name in coreTextNames { families.insert(normalize(name)) }
        for directory in [installDirectory] {
            for file in fontFiles(in: directory) {
                if let data = try? Data(contentsOf: file), let info = parseFontInfo(data), let family = info.family {
                    families.insert(normalize(family))
                }
            }
        }
        families.formUnion(bundledFamilies)
        lock.lock()
        families.formUnion(installedNames)
        cachedFamilies = families
        lock.unlock()
        return families
    }

    public static func isAvailable(_ family: String) -> Bool {
        availableFamilies().contains(normalize(family))
    }

    private static func fontFiles(in directory: URL) -> [URL] {
        let files = (try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)) ?? []
        return files.filter { ["ttf", "otf", "ttc"].contains($0.pathExtension.lowercased()) }
    }

    // MARK: - Installation

    /// Installs the original font family from its verified redistributable source. This
    /// is the only installation entry point; substitutes are never installed here.
    @discardableResult
    public static func installFamily(_ family: String) throws -> [URL] {
        if availableFamilies().contains(normalize(family)) { return [] }
        return try installOriginalFamily(family, requiredStyles: [])
    }

    /// Installs verified original face data, never overwriting existing font files.
    /// When the family is partially installed, only faces for `requiredStyles` are added.
    @discardableResult
    static func installOriginalFamily(_ family: String, requiredStyles: Set<FontStyleUsage>) throws -> [URL] {
        let availability = FontSourceResolver.resolve(family: family, requiredStyles: requiredStyles)
        guard let source = availability.source, source.provides(requiredStyles.isEmpty ? source.styleSet : requiredStyles) else {
            throw ProcessingError.failed(availability.reason ?? "No verified redistributable source was found for '\(family)'.")
        }
        let catalog = FontCatalog.snapshot()
        let available = conversionAvailableFamilies()
        let index = FontLocalIndex(catalog: catalog, availableFamilies: available)
        let localStyles = index.availableStyles(for: family)
        let online = GoogleFontsClient.isNetworkReachable()

        var faces = source.faces
        if !requiredStyles.isEmpty {
            // Install the original face for each required style slot, preferring the
            // canonical weight (Regular/Italic 400, Bold/BoldItalic 700). Installing a
            // whole family directly (installFamily) remains available with no filter.
            faces = FontStyleUsage.ordered(requiredStyles).compactMap { style in
                let target = (style.isBold ? 700 : 400)
                return source.faces
                    .filter { $0.styleUsage == style }
                    .min { abs($0.weight - target) < abs($1.weight - target) }
            }
        } else if let localStyles, !localStyles.isEmpty {
            faces = faces.filter { !localStyles.contains($0.styleUsage) }
        }
        if !online {
            faces = faces.filter { FontSourceResolver.isFaceCached(source.family, $0) }
        }
        if faces.isEmpty {
            // The requested style slots are already present, or all were already installed.
            return []
        }

        try FileManager.default.createDirectory(at: installDirectory, withIntermediateDirectories: true)
        var installed: [URL] = []
        var failures: [String] = []
        var seen = Set<String>()
        for face in faces where seen.insert(face.url.absoluteString).inserted {
            let data: Data
            do {
                data = try FontSourceResolver.downloadFace(family: source.family, face: face)
            } catch {
                failures.append(error.localizedDescription)
                continue
            }
            guard let info = parseFontInfo(data), let internalFamily = info.family else {
                failures.append("Downloaded font data for '\(family)' is invalid.")
                continue
            }
            let parsed = normalize(internalFamily)
            guard parsed == normalize(source.family) || parsed == normalize(family) else {
                failures.append("Downloaded '\(family)' identified itself as '\(internalFamily)'; it was not installed.")
                continue
            }
            let ext = String(data: data.prefix(4), encoding: .ascii) == "OTTO" ? "otf" : "ttf"
            let destination = uniqueFile(
                in: installDirectory,
                base: "\(sanitize(source.family))-\(face.style)-\(face.weight)",
                ext: ext
            )
            guard (try? data.write(to: destination, options: .atomic)) != nil else {
                failures.append("Could not write \(destination.lastPathComponent).")
                continue
            }
            CTFontManagerRegisterFontsForURL(destination as CFURL, .persistent, nil)
            installed.append(destination)
            lock.lock()
            installedNames.insert(normalize(internalFamily))
            lock.unlock()
        }
        guard !installed.isEmpty else {
            throw ProcessingError.failed(failures.first ?? "Could not download '\(family)' from its verified source.")
        }
        lock.lock()
        installedNames.insert(normalize(family))
        installedNames.insert(normalize(source.family))
        cachedFamilies = nil
        lock.unlock()

        FontCache.rememberDownloadedFamily(source.family)
        FontCache.rememberDownloadedFamily(family)
        for url in installed {
            if let data = try? Data(contentsOf: url), let info = parseFontInfo(data), let infoFamily = info.family {
                FontCache.rememberDownloadedFamily(infoFamily)
            }
        }
        let previous = FontCache.quickCastInstallation(for: source.family)
        let existingFiles = previous?.files ?? []
        let newNames = installed.map(\.lastPathComponent)
        FontCache.recordQuickCastInstallation(QuickCastFontInstallation(
            family: source.family,
            files: Array(Set(existingFiles + newNames)).sorted(),
            sourceName: source.sourceName,
            licenseName: source.licenseName
        ))
        FontCatalog.invalidate()
        FontCache.clearCatalog()
        refreshFontCaches()
        return installed
    }

    // MARK: - Rollback

    public static func quickCastInstalledFonts() -> [QuickCastFontInstallation] {
        FontCache.quickCastInstallations()
    }

    /// Removes only font files that QuickCast itself installed. System, bundled and
    /// user-installed fonts are never touched.
    @discardableResult
    public static func removeInstalledFont(family: String) throws -> [URL] {
        guard let record = FontCache.quickCastInstallation(for: family) else {
            throw ProcessingError.failed("'\(family)' is not a font installed by QuickCast.")
        }
        let directoryPath = installDirectory.standardizedFileURL.path
        var removed: [URL] = []
        for name in record.files {
            let url = installDirectory.appendingPathComponent((name as NSString).lastPathComponent).standardizedFileURL
            guard url.path.hasPrefix(directoryPath + "/") else { continue }
            if FileManager.default.fileExists(atPath: url.path) {
                CTFontManagerUnregisterFontsForURL(url as CFURL, .persistent, nil)
                try? FileManager.default.removeItem(at: url)
                removed.append(url)
            }
        }
        FontCache.removeQuickCastInstallation(family: family)
        lock.lock()
        installedNames.remove(normalize(family))
        cachedFamilies = nil
        lock.unlock()
        FontCatalog.invalidate()
        FontCache.clearCatalog()
        refreshFontCaches()
        return removed
    }

    /// Re-scans font directories so LibreOffice/fontconfig see newly installed fonts.
    public static func refreshFontCaches(extraFontDirectories: [URL] = []) {
        lock.lock()
        cachedFamilies = nil
        lock.unlock()
        if let fcCache = FFmpegSupport.locate("fc-cache", extra: ["/opt/homebrew/bin/fc-cache", "/usr/local/bin/fc-cache"]) {
            var environment: [String: String] = [:]
            if let config = try? FontConfigBuilder.writeConfig(extraFontDirectories: extraFontDirectories) {
                environment["FONTCONFIG_FILE"] = config.path
            }
            _ = try? FFmpegSupport.run(fcCache, arguments: ["-f"], environment: environment)
        }
    }

    private static func uniqueFile(in directory: URL, base: String, ext: String = "ttf") -> URL {
        var url = directory.appendingPathComponent("\(base).\(ext)")
        var counter = 2
        while FileManager.default.fileExists(atPath: url.path) {
            url = directory.appendingPathComponent("\(base) \(counter).\(ext)")
            counter += 1
        }
        return url
    }

    private static func sanitize(_ value: String) -> String {
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-_"))
        let cleaned = value.unicodeScalars.map { allowed.contains($0) ? Character($0) : "-" }
        let string = String(cleaned).replacingOccurrences(of: "--", with: "-")
        return string.isEmpty ? "font" : string
    }

    // MARK: - Catalog, decisions and conversion planning

    public static func invalidateAvailableFamiliesCache() {
        lock.lock()
        cachedFamilies = nil
        lock.unlock()
    }

    /// Families usable by conversion: CoreText/system/user/installed fonts plus every
    /// application/Office/LibreOffice/cached family discovered by the local catalog.
    public static func conversionAvailableFamilies() -> Set<String> {
        var families = availableFamilies()
        families.formUnion(FontCatalog.globallyAvailableFamilyNames())
        return families
    }

    public static func recordAcceptedSubstitutions(in report: FontPreflightReport) {
        for issue in report.issues where issue.substituteAvailable {
            guard let substitute = issue.proposedSubstitute, !substitute.isEmpty else { continue }
            FontCache.rememberAcceptedSubstitute(requested: issue.name, substitute: substitute)
        }
    }

    public static func resetRememberedSubstitutions() {
        FontCache.clearAcceptedSubstitutions()
    }

    /// Picks the concrete locally available substitute for a missing family. This is the
    /// single source of truth used by both the preflight dialog and the actual conversion
    /// aliases so the user sees exactly what will be used.
    static func localSubstitute(for requested: String, available: Set<String>,
                                catalog: FontCatalogSnapshot,
                                profile: FontDocumentProfile) -> FontSubstitutionMatch? {
        let key = normalize(requested)
        if let stored = FontCache.acceptedSubstitute(for: requested),
           available.contains(normalize(stored)),
           substituteMeetsRequirements(family: stored, catalog: catalog, profile: profile) {
            return FontSubstitutionMatch(family: stored, score: .greatestFiniteMagnitude,
                                         rationale: "previously approved substitute")
        }
        if let mapping = candidates[key] {
            let candidate = mapping.family
            if available.contains(normalize(candidate)),
               substituteMeetsRequirements(family: candidate, catalog: catalog, profile: profile,
                                            requireScriptCoverage: false) {
                return FontSubstitutionMatch(family: candidate, score: .greatestFiniteMagnitude,
                                             rationale: mapping.proprietary ? "metric-compatible open substitute" : "open-source family")
            }
        }
        return FontMatcher.bestSubstitute(
            for: requested,
            availableFamilies: available,
            catalog: catalog,
            requiredScripts: profile.scripts,
            styleRequirements: profile.styleRequirements,
            preferredCategory: FontMatcher.categoryHint(for: requested)
        )
    }

    private static func substituteMeetsRequirements(family: String, catalog: FontCatalogSnapshot,
                                                    profile: FontDocumentProfile,
                                                    requireScriptCoverage: Bool = true) -> Bool {
        let key = normalize(family)
        let faces = catalog.faces.filter { normalize($0.family) == key }
        guard !faces.isEmpty else { return true }
        if requireScriptCoverage {
            let scripts = Set(faces.flatMap(\.coverage))
            for script in profile.scripts where script != .emoji && !scripts.contains(script) { return false }
        }
        if profile.usesItalic, !faces.contains(where: \.isItalic) { return false }
        if profile.usesBold, !faces.contains(where: { $0.weight >= 600 || $0.styleName.lowercased().contains("bold") }) { return false }
        return true
    }

    /// Font aliases for LibreOffice/fontconfig: embedded declared names mapped to their
    /// internal family, PostScript/full-name aliases mapped to the installed family, and
    /// every genuinely missing font/style mapped to the same local alternative that the
    /// preflight dialog presents. When `applyAlternatives` is false (the user explicitly
    /// chose "Continue Without Replacement") only embedded/equivalent-name mappings are
    /// emitted; missing-font aliases are left to the engine's own fallback.
    public static func conversionAliases(for url: URL, applyAlternatives: Bool = true) -> [String: [String]] {
        let format = FileTypeDetector.specificFormat(of: url)
        guard FileFormatRegistry.category(format) == .document else { return [:] }
        let audit = FontAudit.audit(in: url)
        let embedded = embeddedFontInfo(for: url)
        var aliases: [String: [String]] = [:]
        let available = conversionAvailableFamilies()
        let catalog = FontCatalog.snapshot()
        let index = FontLocalIndex(catalog: catalog, availableFamilies: available)

        for (declared, internalFamily) in embedded.aliases {
            let internallyEmbedded = embedded.usableNames.contains { normalize($0) == normalize(internalFamily) }
            if internallyEmbedded || available.contains(normalize(internalFamily)) {
                aliases[declared] = [internalFamily]
            }
        }

        // A PostScript or full font name that maps to an installed family is the same
        // font under another internal name, not a substitution.
        for name in audit.referenced {
            if let resolution = index.resolve(name), resolution.isAlias {
                aliases[name] = [resolution.family]
            }
        }

        var missing: [(name: String, styles: Set<FontStyleUsage>)] = []
        for (family, styles) in audit.usages {
            let key = normalize(family)
            if embedded.usableNames.contains(where: { normalize($0) == key }) { continue }
            if let resolution = index.resolve(family) {
                if resolution.isAlias { continue }
                let localStyles = index.availableStyles(for: resolution.family)
                let leftover = styles.subtracting(localStyles ?? styles)
                if leftover.isEmpty { continue }
                missing.append((family, leftover))
            } else {
                missing.append((family, styles.isEmpty ? [.regular] : styles))
            }
        }
        guard !missing.isEmpty else { return aliases }
        guard applyAlternatives else { return aliases }
        let profile = FontDocumentProfile.analyze(url: url)
        for item in missing {
            let styleRequirements = FontStyleRequirements(
                usesBold: item.styles.contains(where: \.isBold),
                usesItalic: item.styles.contains(where: \.isItalic)
            )
            let issueProfile = FontDocumentProfile(scripts: profile.scripts,
                                                   usesBold: styleRequirements.usesBold,
                                                   usesItalic: styleRequirements.usesItalic)
            if let match = localSubstitute(for: item.name, available: available,
                                           catalog: catalog, profile: issueProfile) {
                aliases[item.name] = [match.family]
            }
        }
        return aliases
    }

    // MARK: - Embedded fonts

    public static func extractEmbeddedFonts(from url: URL) -> [EmbeddedFont] {
        embeddedFontInfo(for: url).fonts
    }

    public static func embeddedFontDeclarations(from url: URL) -> [String] {
        embeddedFontInfo(for: url).allNames.sorted()
    }

    static func embeddedFontInfo(for url: URL) -> EmbeddedFontInfo {
        var info = EmbeddedFontInfo()
        let ext = url.pathExtension.lowercased()
        guard ["docx", "docm", "xlsx", "xlsm", "pptx", "pptm", "odt", "ods", "odp"].contains(ext),
              let entries = TextExtractionService.zipEntries(url) else { return info }
        var processed = Set<String>()
        var wroteFont = false
        let documentDirectory = embeddedFontDirectory(for: url)
        var extractedUsableFont = false

        func process(entry: String, data: Data, declaredName: String?, styleName: String?, fontKey: String?) {
            guard processed.insert(entry).inserted else { return }
            var payload = data
            if entry.lowercased().hasSuffix(".odttf"), let fontKey {
                payload = deobfuscate(data, fontKey: fontKey)
            }
            switch unwrapEmbeddedFont(payload) {
            case .compressedEOT:
                // MicroType Express compression is decoded by LibreOffice's own embedded
                // font importer; QuickCast records the declaration without extracting.
                if let declaredName {
                    info.declaredNames.insert(declaredName)
                    info.usableNames.insert(declaredName)
                }
            case .invalid:
                break
            case .sfnt(let sfnt):
                guard let fileInfo = parseFontInfo(sfnt) else { break }
                let internalFamily = fileInfo.family ?? declaredName
                let permissions = FontEmbeddingPermissions(rawValue: fileInfo.fsType)
                if let declaredName {
                    info.declaredNames.insert(declaredName)
                    info.permissions[declaredName] = permissions
                }
                if let internalFamily {
                    info.internalFamilies.insert(internalFamily)
                    info.permissions[internalFamily] = permissions
                }
                guard let internalFamily else { break }
                info.fonts.append(EmbeddedFont(family: internalFamily, declaredName: declaredName,
                                               styleName: styleName,
                                               fileName: (entry as NSString).lastPathComponent, data: sfnt))
                if !permissions.allowsRenderingFromDocument {
                    for name in [declaredName, internalFamily].compactMap({ $0 }) {
                        info.restrictedNames.insert(name)
                        info.restrictedReasons[name] = permissions.summary
                    }
                    break
                }
                for name in [declaredName, internalFamily].compactMap({ $0 }) {
                    info.usableNames.insert(name)
                }
                if let declaredName, normalize(declaredName) != normalize(internalFamily) {
                    info.aliases[declaredName] = internalFamily
                }
                extractedUsableFont = true
                if writeEmbeddedFont(sfnt, family: internalFamily,
                                     fileName: (entry as NSString).lastPathComponent,
                                     directory: documentDirectory) {
                    wroteFont = true
                }
            }
        }

        if ext == "docx" || ext == "docm" {
            let relationships = zipRelationships(url, path: "word/_rels/fontTable.xml.rels")
            var keysByEntry: [String: String] = [:]
            var declaredByEntry: [String: (name: String, style: String)] = [:]
            if let fontTable = TextExtractionService.zipData(url, "word/fontTable.xml"),
               let xml = String(data: fontTable, encoding: .utf8) {
                for groups in regexGroups(#"<w:font\b[^>]*w:name="([^"]+)"[^>]*>(.*?)</w:font>"#, in: xml) where groups.count >= 2 {
                    let declared = groups[0]
                    let body = groups[1]
                    let key = firstMatch(#"w:fontKey[^>]*w:val="([^"]+)""#, in: body)
                    for styleGroup in regexGroups(#"(w:embed(Regular|Bold|Italic|BoldItalic))\b[^>]*r:id="([^"]+)""#, in: body) where styleGroup.count >= 3 {
                        let relId = styleGroup[2]
                        guard let target = relationships[relId] else { continue }
                        let entry = resolveZipTarget(baseDirectory: "word", target: target)
                        if let key { keysByEntry[entry] = key }
                        declaredByEntry[entry] = (declared, styleGroup[1])
                    }
                }
            }
            for entry in entries where entry.hasPrefix("word/fonts/") {
                guard let data = TextExtractionService.zipData(url, entry) else { continue }
                process(entry: entry, data: data,
                        declaredName: declaredByEntry[entry]?.name,
                        styleName: declaredByEntry[entry]?.style,
                        fontKey: keysByEntry[entry])
            }
        }

        if ext == "pptx" || ext == "pptm" {
            let relationships = zipRelationships(url, path: "ppt/_rels/presentation.xml.rels")
            var declaredStyleByEntry: [String: (name: String, style: String)] = [:]
            if let presentation = TextExtractionService.zipData(url, "ppt/presentation.xml"),
               let xml = String(data: presentation, encoding: .utf8) {
                for block in regexGroups(#"<p:embeddedFont>([\s\S]*?)</p:embeddedFont>"#, in: xml) where !block.isEmpty {
                    let body = block[0]
                    guard let typeface = firstMatch(#"<p:font\b[^>]*\btypeface="([^"]*)""#, in: body), !typeface.isEmpty else { continue }
                    for styleGroup in regexGroups(#"<p:(regular|bold|italic|boldItalic)\b[^>]*\br:id="([^"]*)""#, in: body) where styleGroup.count >= 2 {
                        guard let target = relationships[styleGroup[1]] else { continue }
                        let entry = resolveZipTarget(baseDirectory: "ppt", target: target)
                        declaredStyleByEntry[entry] = (typeface, styleGroup[0])
                    }
                }
            }
            for entry in entries where entry.hasPrefix("ppt/fonts/") {
                guard let data = TextExtractionService.zipData(url, entry) else { continue }
                process(entry: entry, data: data,
                        declaredName: declaredStyleByEntry[entry]?.name,
                        styleName: declaredStyleByEntry[entry]?.style,
                        fontKey: nil)
            }
        }

        if ext == "xlsx" || ext == "xlsm" {
            for entry in entries where entry.hasPrefix("xl/fonts/") {
                guard let data = TextExtractionService.zipData(url, entry) else { continue }
                process(entry: entry, data: data, declaredName: nil, styleName: nil, fontKey: nil)
            }
        }

        if ext == "odt" || ext == "ods" || ext == "odp" {
            var declaredByEntry: [String: String] = [:]
            for part in ["styles.xml", "content.xml"] {
                guard let data = TextExtractionService.zipData(url, part),
                      let xml = String(data: data, encoding: .utf8) else { continue }
                for groups in regexGroups(#"<style:font-face\b[^>]*style:name="([^"]+)"[^>]*>(.*?)</style:font-face>"#, in: xml) where groups.count >= 2 {
                    let name = groups[0]
                    for href in regexGroups(#"svg:font-face-uri\b[^>]*xlink:href="([^"]+)""#, in: groups[1]).compactMap(\.first) {
                        declaredByEntry[resolveZipTarget(baseDirectory: "", target: href)] = name
                    }
                }
            }
            for entry in entries where entry.hasPrefix("Fonts/") {
                guard let data = TextExtractionService.zipData(url, entry) else { continue }
                let declared = declaredByEntry[entry] ?? declaredByEntry[entry.replacingOccurrences(of: "./", with: "")]
                process(entry: entry, data: data, declaredName: declared, styleName: nil, fontKey: nil)
            }
        }

        if extractedUsableFont {
            info.fontDirectory = documentDirectory
            lock.lock()
            cachedFamilies = nil
            lock.unlock()
        }
        if wroteFont { refreshFontCaches(extraFontDirectories: [documentDirectory]) }
        return info
    }

    /// The document-specific font directory containing extracted, legally usable
    /// embedded fonts. Never includes fonts extracted for other documents.
    public static func embeddedFontDirectories(for url: URL) -> [URL] {
        let info = embeddedFontInfo(for: url)
        return info.fontDirectory.map { [$0] } ?? []
    }

    private static func embeddedFontDirectory(for source: URL) -> URL {
        let key = fnv1a(Data(source.standardizedFileURL.path.utf8))
        return embeddedDirectory.appendingPathComponent(String(key, radix: 16), isDirectory: true)
    }

    private static func zipRelationships(_ url: URL, path: String) -> [String: String] {
        guard let data = TextExtractionService.zipData(url, path),
              let xml = String(data: data, encoding: .utf8) else { return [:] }
        var result: [String: String] = [:]
        for groups in regexGroups(#"(<Relationship\b[^>]*>)"#, in: xml) {
            let tag = groups[0]
            guard !tag.contains("TargetMode=\"External\""),
                  let id = firstMatch(#"Id="([^"]+)""#, in: tag),
                  let target = firstMatch(#"Target="([^"]+)""#, in: tag) else { continue }
            result[id] = target
        }
        return result
    }

    private static func resolveZipTarget(baseDirectory: String, target: String) -> String {
        var path = target
        if path.hasPrefix("/") {
            path.removeFirst()
        } else if !baseDirectory.isEmpty {
            path = baseDirectory + "/" + path
        }
        var components: [String] = []
        for component in path.split(separator: "/") {
            if component == "." { continue }
            if component == ".." {
                if !components.isEmpty { components.removeLast() }
                continue
            }
            components.append(String(component))
        }
        return components.joined(separator: "/")
    }

    private static func writeEmbeddedFont(_ data: Data, family: String, fileName: String,
                                          directory: URL) -> Bool {
        let fm = FileManager.default
        do {
            try fm.createDirectory(at: directory, withIntermediateDirectories: true)
        } catch {
            return false
        }
        let hash = fnv1a(data)
        let extensionName = String(data: data.prefix(4), encoding: .ascii) == "OTTO" ? "otf" : "ttf"
        let base = "\(sanitize(family))-\(String(hash, radix: 16))-\(sanitize((fileName as NSString).deletingPathExtension))"
        let destination = directory.appendingPathComponent("\(base).\(extensionName)")
        if fm.fileExists(atPath: destination.path) { return false }
        do {
            try data.write(to: destination)
            return true
        } catch {
            return false
        }
    }

    private static func fnv1a(_ data: Data) -> UInt64 {
        var hash: UInt64 = 0xcbf29ce484222325
        for byte in data {
            hash ^= UInt64(byte)
            hash = hash &* 0x100000001b3
        }
        return hash
    }

    private enum EmbeddedFontUnwrap {
        case sfnt(Data)
        case compressedEOT
        case invalid
    }

    private static func unwrapEmbeddedFont(_ data: Data) -> EmbeddedFontUnwrap {
        if isValidSFNT(data) { return .sfnt(data) }
        guard data.count >= 16 else { return .invalid }
        let eotSize = Int(readLE32(data, 0))
        let fontDataSize = Int(readLE32(data, 4))
        let flags = readLE32(data, 12)
        guard eotSize == data.count, fontDataSize > 0, fontDataSize <= data.count - 16 else { return .invalid }
        if (flags & 0x00000004) != 0 { return .compressedEOT }
        var payload = Data(data.suffix(fontDataSize))
        if (flags & 0x10000000) != 0 {
            payload = Data(payload.map { $0 ^ 0x50 })
        }
        return isValidSFNT(payload) ? .sfnt(payload) : .invalid
    }

    private static func isValidSFNT(_ data: Data) -> Bool {
        guard data.count >= 12 else { return false }
        let magic = data.prefix(4)
        let magicString = String(data: magic, encoding: .ascii) ?? ""
        guard magicString == "OTTO" || magicString == "true" || magic == Data([0x00, 0x01, 0x00, 0x00]) else { return false }
        let numTables = Int(readBE16(data, 4))
        guard numTables > 0, data.count >= 12 + numTables * 16 else { return false }
        var tags = Set<String>()
        for index in 0..<numTables {
            let record = 12 + index * 16
            let tag = String(data: data.subdata(in: record..<(record + 4)), encoding: .ascii) ?? ""
            let offset = Int(readBE32(data, record + 8))
            let length = Int(readBE32(data, record + 12))
            guard offset >= 0, length >= 0, offset + length <= data.count else { return false }
            tags.insert(tag)
        }
        let required: Set<String> = ["cmap", "head", "hhea", "hmtx", "maxp", "name"]
        guard required.isSubset(of: tags) else { return false }
        return tags.contains("glyf") || tags.contains("CFF ") || tags.contains("CFF2")
    }

    private static func deobfuscate(_ data: Data, fontKey: String) -> Data {
        let hex = fontKey.replacingOccurrences(of: "{", with: "")
            .replacingOccurrences(of: "}", with: "")
            .replacingOccurrences(of: "-", with: "")
        guard hex.count == 32 else { return data }
        var key: [UInt8] = []
        var index = hex.startIndex
        while index < hex.endIndex {
            let next = hex.index(index, offsetBy: 2)
            guard let byte = UInt8(hex[index..<next], radix: 16) else { return data }
            key.append(byte)
            index = next
        }
        var output = data
        for i in 0..<min(32, output.count) {
            output[i] ^= key[15 - (i % 16)]
        }
        return output
    }

    private static func firstMatch(_ pattern: String, in text: String) -> String? {
        matches(pattern, in: text).first
    }

    private static func regexGroups(_ pattern: String, in text: String) -> [[String]] {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.dotMatchesLineSeparators]) else { return [] }
        let ns = text as NSString
        return regex.matches(in: text, range: NSRange(location: 0, length: ns.length)).map { match in
            guard match.numberOfRanges > 1 else { return [] }
            return (1..<match.numberOfRanges).map { ns.substring(with: match.range(at: $0)) }
        }
    }

    private static func readLE32(_ data: Data, _ offset: Int) -> UInt32 {
        guard offset + 4 <= data.count else { return 0 }
        return UInt32(data[offset]) | (UInt32(data[offset + 1]) << 8)
            | (UInt32(data[offset + 2]) << 16) | (UInt32(data[offset + 3]) << 24)
    }

    private static func matches(_ pattern: String, in text: String) -> [String] {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.dotMatchesLineSeparators]) else { return [] }
        let ns = text as NSString
        return regex.matches(in: text, range: NSRange(location: 0, length: ns.length)).compactMap {
            $0.numberOfRanges > 1 ? ns.substring(with: $0.range(at: 1)) : nil
        }
    }

    // MARK: - SFNT parsing

    /// Validates SFNT container bounds and required tables so downloaded or embedded
    /// font data is never installed/used just because its header looked plausible.
    public static func isValidFontData(_ data: Data) -> Bool {
        isValidSFNT(data)
    }

    public static func parseFontInfo(_ data: Data) -> FontFileInfo? {
        guard data.count >= 12 else { return nil }
        let tag = String(data: data.subdata(in: 0..<4), encoding: .ascii) ?? ""
        guard tag != "ttcf" else { return nil }
        let numTables = Int(readBE16(data, 4))
        guard numTables > 0, data.count >= 12 + numTables * 16 else { return nil }
        var nameOffset = 0, nameLength = 0, os2Offset = 0, os2Length = 0
        for i in 0..<numTables {
            let record = 12 + i * 16
            let tableTag = String(data: data.subdata(in: record..<(record + 4)), encoding: .ascii) ?? ""
            let offset = Int(readBE32(data, record + 8))
            let length = Int(readBE32(data, record + 12))
            if tableTag == "name" { nameOffset = offset; nameLength = length }
            if tableTag == "OS/2" { os2Offset = offset; os2Length = length }
        }

        var family: String?
        var fullName: String?
        var style: String?
        if nameOffset > 0, nameLength >= 6, nameOffset + nameLength <= data.count {
            let table = data.subdata(in: nameOffset..<(nameOffset + nameLength))
            let count = Int(readBE16(table, 2))
            let stringOffset = Int(readBE16(table, 4))
            for i in 0..<count {
                let record = 6 + i * 12
                guard record + 12 <= table.count else { break }
                let platform = readBE16(table, record)
                let nameID = readBE16(table, record + 6)
                let length = Int(readBE16(table, record + 8))
                let offset = Int(readBE16(table, record + 10))
                guard nameID == 1 || nameID == 2 || nameID == 4 else { continue }
                let start = stringOffset + offset
                guard start >= 0, start + length <= table.count else { continue }
                let bytes = table.subdata(in: start..<(start + length))
                let decoded: String?
                if platform == 3 {
                    decoded = String(data: bytes, encoding: .utf16BigEndian)
                } else if platform == 1 {
                    decoded = String(data: bytes, encoding: .macOSRoman)
                } else {
                    decoded = nil
                }
                guard let string = decoded, !string.isEmpty else { continue }
                if nameID == 1, family == nil || platform == 3 { family = string }
                if nameID == 4, fullName == nil || platform == 3 { fullName = string }
                if nameID == 2, style == nil || platform == 3 { style = string }
            }
        }

        var fsType: UInt16 = 0
        if os2Offset > 0, os2Length >= 10, os2Offset + 10 <= data.count {
            fsType = UInt16(readBE16(data, os2Offset + 8))
        }
        guard family != nil || fullName != nil else { return nil }
        return FontFileInfo(family: family, fullName: fullName, style: style, fsType: fsType)
    }

    private static func readBE16(_ data: Data, _ offset: Int) -> Int {
        guard offset + 2 <= data.count else { return 0 }
        return (Int(data[offset]) << 8) | Int(data[offset + 1])
    }

    private static func readBE32(_ data: Data, _ offset: Int) -> Int {
        guard offset + 4 <= data.count else { return 0 }
        return (Int(data[offset]) << 24) | (Int(data[offset + 1]) << 16) | (Int(data[offset + 2]) << 8) | Int(data[offset + 3])
    }
}

// MARK: - Google Fonts client

struct GoogleFontFace: Sendable {
    let url: URL
    let style: String
    let weight: Int
}

enum GoogleFontsClient {
    private struct Metadata {
        let license: String
        let weights: [Int]
        let hasItalic: Bool
        let variable: Bool
        let weightRange: ClosedRange<Int>?
    }

    private static let cacheLock = NSLock()
    private static var facesCache: [String: [GoogleFontFace]] = [:]
    private static let networkLock = NSLock()
    private static var networkProbe: (date: Date, reachable: Bool)?
    /// Test hook: when set, network reachability is simulated instead of probing.
    static var networkReachableOverride: Bool?

    static func faces(for family: String) -> [GoogleFontFace] {
        let key = family.lowercased()
        cacheLock.lock()
        if let cached = facesCache[key] {
            cacheLock.unlock()
            return cached
        }
        cacheLock.unlock()
        let result = fetchFaces(for: family)
        if !result.isEmpty {
            cacheLock.lock()
            facesCache[key] = result
            cacheLock.unlock()
        }
        return result
    }

    static func clearCaches() {
        cacheLock.lock()
        facesCache = [:]
        cacheLock.unlock()
        networkLock.lock()
        networkProbe = nil
        networkLock.unlock()
    }

    /// Whether a family can be legally downloaded from Google Fonts (OFL/Apache/UFL).
    /// Results are persisted in the local font cache; an offline machine with a cached
    /// answer performs no network request at all.
    static func isObtainable(_ family: String) -> Bool {
        let key = family.lowercased()
        if let cached = FontCache.googleAvailability(for: key) { return cached }
        guard isNetworkReachable() else { return false }
        let metadata = fetchMetadata(family)
        let licenseOK: Bool
        if let metadata {
            licenseOK = metadata.license.isEmpty || ["OFL", "Apache", "UFL", "GPL"].contains {
                metadata.license.localizedCaseInsensitiveContains($0)
            }
        } else {
            licenseOK = true
        }
        let result = licenseOK && !faces(for: family).isEmpty
        FontCache.setGoogleAvailability(result, for: key)
        return result
    }

    static func isNetworkReachable() -> Bool {
        networkLock.lock()
        if let override = networkReachableOverride {
            networkLock.unlock()
            return override
        }
        if let probe = networkProbe, Date().timeIntervalSince(probe.date) < 30 {
            let reachable = probe.reachable
            networkLock.unlock()
            return reachable
        }
        networkLock.unlock()
        let result = try? FFmpegSupport.run(URL(fileURLWithPath: "/usr/bin/curl"), arguments: [
            "-sI", "--max-time", "3", "https://fonts.googleapis.com/css2?family=Inter",
        ])
        let reachable = result?.status == 0
        networkLock.lock()
        networkProbe = (Date(), reachable)
        networkLock.unlock()
        return reachable
    }

    private static func fetchFaces(for family: String) -> [GoogleFontFace] {
        let metadata = fetchMetadata(family)
        var attempts: [String] = []
        let encoded = family.replacingOccurrences(of: " ", with: "+")
            .addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? family
        if let metadata {
            if let license = metadata.license.isEmpty ? nil : metadata.license,
               !["OFL", "Apache", "UFL", "GPL"].contains(where: { license.localizedCaseInsensitiveContains($0) }) {
                return []
            }
            let standard = [100, 200, 300, 400, 500, 600, 700, 800, 900]
            let weights: [Int]
            if metadata.variable, let range = metadata.weightRange {
                weights = standard.filter { range.contains($0) }
            } else {
                weights = metadata.weights.filter { standard.contains($0) }.sorted()
            }
            let usable = weights.isEmpty ? [400] : weights
            var parts: [String] = []
            for weight in usable { parts.append("0,\(weight)") }
            if metadata.hasItalic { for weight in usable { parts.append("1,\(weight)") } }
            if metadata.hasItalic {
                attempts.append("family=\(encoded):ital,wght@\(parts.joined(separator: ";"))")
            } else {
                attempts.append("family=\(encoded):wght@\(usable.map(String.init).joined(separator: ";"))")
            }
        }
        attempts.append("family=\(encoded)")
        for query in attempts {
            guard let css = fetchCSS(query), let parsed = parseCSS(css), !parsed.isEmpty else { continue }
            return parsed
        }
        return []
    }

    private static func fetchMetadata(_ family: String) -> Metadata? {
        let slug = family.lowercased().filter { $0.isLetter || $0.isNumber }
        for directory in ["ofl", "apache", "ufl"] {
            guard let text = fetchText("https://raw.githubusercontent.com/google/fonts/main/\(directory)/\(slug)/METADATA.pb") else { continue }
            let license = firstMatch(#"license:\s*"([^"]+)""#, in: text) ?? ""
            let weights = matches(#"weight:\s*(\d+)"#, in: text).compactMap { Int($0) }
            let hasItalic = text.contains("style: \"italic\"")
            let variable = text.contains("axes {") || text.contains("filename: \"") && text.contains("[")
            var range: ClosedRange<Int>?
            if let minText = firstMatch(#"tag:\s*"wght"[\s\S]*?min_value:\s*([0-9.]+)"#, in: text),
               let maxText = firstMatch(#"tag:\s*"wght"[\s\S]*?max_value:\s*([0-9.]+)"#, in: text) {
                let minValue = Int(Double(minText) ?? 100)
                let maxValue = Int(Double(maxText) ?? 900)
                range = minValue...maxValue
            }
            return Metadata(license: license, weights: Array(Set(weights)).sorted(), hasItalic: hasItalic, variable: variable, weightRange: range)
        }
        return nil
    }

    private static func fetchText(_ urlString: String) -> String? {
        let result = try? FFmpegSupport.run(URL(fileURLWithPath: "/usr/bin/curl"), arguments: [
            "-sS", "-L", "--fail", "--max-time", "10", "-A", "QuickCast/1.0", urlString,
        ])
        guard let result, result.status == 0, !result.stdout.isEmpty else { return nil }
        return result.stdoutText
    }

    private static func fetchCSS(_ query: String) -> String? {
        let url = "https://fonts.googleapis.com/css2?\(query)&display=swap"
        guard let css = fetchText(url), css.contains("@font-face") else { return nil }
        return css
    }

    private static func parseCSS(_ css: String) -> [GoogleFontFace]? {
        guard let regex = try? NSRegularExpression(pattern: "@font-face\\s*\\{([^}]*)\\}", options: [.dotMatchesLineSeparators]) else { return nil }
        let ns = css as NSString
        var faces: [GoogleFontFace] = []
        for match in regex.matches(in: css, range: NSRange(location: 0, length: ns.length)) where match.numberOfRanges > 1 {
            let block = ns.substring(with: match.range(at: 1))
            let style = firstMatch(#"font-style:\s*(\w+)"#, in: block) ?? "normal"
            let weight = Int(firstMatch(#"font-weight:\s*(\d+)"#, in: block) ?? "400") ?? 400
            guard let source = firstMatch(#"src:\s*url\(([^)]+)\)"#, in: block) else { continue }
            let cleaned = source.replacingOccurrences(of: "'", with: "")
                .replacingOccurrences(of: "\"", with: "")
                .trimmingCharacters(in: .whitespacesAndNewlines)
            guard let url = URL(string: cleaned) else { continue }
            faces.append(GoogleFontFace(url: url, style: style, weight: weight))
        }
        return faces
    }

    private static func firstMatch(_ pattern: String, in text: String) -> String? {
        matches(pattern, in: text).first
    }

    private static func regexGroups(_ pattern: String, in text: String) -> [[String]] {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.dotMatchesLineSeparators]) else { return [] }
        let ns = text as NSString
        return regex.matches(in: text, range: NSRange(location: 0, length: ns.length)).map { match in
            guard match.numberOfRanges > 1 else { return [] }
            return (1..<match.numberOfRanges).map { ns.substring(with: match.range(at: $0)) }
        }
    }

    private static func readLE32(_ data: Data, _ offset: Int) -> UInt32 {
        guard offset + 4 <= data.count else { return 0 }
        return UInt32(data[offset]) | (UInt32(data[offset + 1]) << 8)
            | (UInt32(data[offset + 2]) << 16) | (UInt32(data[offset + 3]) << 24)
    }

    private static func matches(_ pattern: String, in text: String) -> [String] {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.dotMatchesLineSeparators]) else { return [] }
        let ns = text as NSString
        return regex.matches(in: text, range: NSRange(location: 0, length: ns.length)).compactMap {
            $0.numberOfRanges > 1 ? ns.substring(with: $0.range(at: 1)) : nil
        }
    }
}
