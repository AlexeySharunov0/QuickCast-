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
}

public struct EmbeddedFont: Sendable {
    public let family: String?
    public let fileName: String
    public let data: Data
}

/// Report of font work done for one document.
public struct FontResolutionReport: Sendable {
    public var installed: [String: String] = [:]
    public var embeddedInstalled: [String] = []
    public var embeddedForRendering: [String] = []
    public var limitations: [String] = []
    public var warnings: [String] = []

    public var isEmpty: Bool {
        installed.isEmpty && embeddedInstalled.isEmpty && embeddedForRendering.isEmpty
            && limitations.isEmpty && warnings.isEmpty
    }
}

/// Automatic font management. Missing document fonts are resolved from:
/// 1. fonts embedded in the document itself (respecting OS/2 fsType embedding permissions);
/// 2. legally redistributable open-source families downloaded from Google Fonts
///    (OFL/Apache/UFL) with all their available weights and styles.
///
/// Proprietary originals that cannot be legally downloaded (Aptos, Calibri, Segoe UI, …)
/// are replaced by the closest open-source family where one exists, and the limitation is
/// reported to the user instead of silently substituting.
public enum FontManager {

    public static let installDirectory = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent("Library/Fonts", isDirectory: true)
    public static let embeddedDirectory: URL = {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support")
        return base.appendingPathComponent("QuickCast/Fonts/Embedded", isDirectory: true)
    }()

    /// Requested family (lowercase) → open-source family to install.
    static let candidates: [String: (family: String, proprietary: Bool)] = [
        "calibri": ("Carlito", true),
        "calibri light": ("Carlito", true),
        "cambria": ("Caladea", true),
        "cambria math": ("Caladea", true),
        "aptos": ("Inter", true),
        "aptos display": ("Inter", true),
        "aptos narrow": ("Inter", true),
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
        "arial narrow": ("Arimo", true),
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
    private static var attemptedInstalls: Set<String> = []

    private static let bundledFamilies: Set<String> = [
        "carlito", "caladea", "liberation sans", "liberation serif", "liberation mono",
        "liberation sans narrow", "dejavu sans", "dejavu serif", "dejavu sans mono",
        "noto sans", "noto serif", "linux libertine g", "linux biolinum g",
    ]

    // MARK: - Queries

    static func normalize(_ name: String) -> String {
        name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }

    public static func substitutionFamily(for requested: String) -> String {
        candidates[normalize(requested)]?.family ?? requested
    }

    public static func isSubstitute(for requested: String) -> Bool {
        let key = normalize(requested)
        guard let entry = candidates[key] else { return false }
        return entry.family.lowercased() != key || entry.proprietary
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
        for directory in [installDirectory, embeddedDirectory] {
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

    // MARK: - Resolution

    @discardableResult
    public static func resolveFonts(for url: URL, install: Bool) -> FontResolutionReport {
        var report = FontResolutionReport()
        let format = FileTypeDetector.specificFormat(of: url)
        guard FileFormatRegistry.category(format) == .document else { return report }

        // 1. Embedded fonts from the document itself.
        for embedded in extractEmbeddedFonts(from: url) {
            guard let info = parseFontInfo(embedded.data) else { continue }
            let family = info.family ?? embedded.family ?? "Embedded Font"
            let mayInstall = install && info.installable
            let directory = mayInstall ? installDirectory : embeddedDirectory
            do {
                try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
                let destination = uniqueFile(in: directory, base: sanitize(family) + "-" + sanitize(embedded.fileName))
                try embedded.data.write(to: destination)
                if mayInstall {
                    CTFontManagerRegisterFontsForURL(destination as CFURL, .persistent, nil)
                    report.embeddedInstalled.append(family)
                } else {
                    report.embeddedForRendering.append(family)
                    if !info.installable {
                        report.limitations.append("Embedded font '\(family)' does not permit installation; it is used for rendering this document only.")
                    }
                }
            } catch {
                report.warnings.append("Could not extract embedded font '\(family)': \(error.localizedDescription)")
            }
        }
        if !report.embeddedInstalled.isEmpty || !report.embeddedForRendering.isEmpty {
            refreshFontCaches()
        }

        // 2. Referenced-but-missing fonts.
        let referenced = FontAudit.referencedFonts(in: url)
        var families = availableFamilies()
        for name in referenced.sorted() {
            let key = normalize(name)
            if families.contains(key) { continue }
            if report.embeddedInstalled.contains(where: { normalize($0) == key })
                || report.embeddedForRendering.contains(where: { normalize($0) == key }) {
                continue
            }

            let candidate = substitutionFamily(for: name)
            let candidateKey = normalize(candidate)
            let substituting = candidateKey != key || isSubstitute(for: name)

            if !install {
                report.limitations.append(
                    substituting
                        ? "Font '\(name)' is not installed; '\(candidate)' (open-source) is the closest legal substitute and can be installed automatically from Settings."
                        : "Font '\(name)' is not installed; enable automatic font installation in Settings to download it."
                )
                continue
            }

            if !families.contains(candidateKey) {
                if attemptedInstalls.contains(candidateKey) {
                    report.limitations.append(limitationText(name: name, candidate: candidate, substituting: substituting, installed: false))
                    continue
                }
                attemptedInstalls.insert(candidateKey)
                do {
                    _ = try installFamily(candidate)
                } catch {
                    report.warnings.append("Could not install '\(candidate)': \(error.localizedDescription)")
                }
                families = availableFamilies()
            }

            guard families.contains(candidateKey) else {
                report.limitations.append(limitationText(name: name, candidate: candidate, substituting: substituting, installed: false))
                continue
            }
            report.installed[name] = candidate
            if substituting {
                report.limitations.append(limitationText(name: name, candidate: candidate, substituting: true, installed: true))
            }
        }
        if !report.installed.isEmpty { refreshFontCaches() }
        return report
    }

    private static func limitationText(name: String, candidate: String, substituting: Bool, installed: Bool) -> String {
        if installed {
            return "Font '\(name)' is proprietary/not installed; installed open-source '\(candidate)' as the closest legal substitute. Spacing may differ slightly."
        }
        if substituting {
            return "Font '\(name)' is not available and no legally redistributable copy could be obtained; the system fallback is used."
        }
        return "Font '\(name)' is not available locally or from Google Fonts; the system fallback is used."
    }

    // MARK: - Installation

    /// Installs a Google Fonts family (all available weights/styles) into ~/Library/Fonts.
    @discardableResult
    public static func installFamily(_ family: String) throws -> [URL] {
        let key = normalize(family)
        if availableFamilies().contains(key) { return [] }
        let faces = GoogleFontsClient.faces(for: family)
        guard !faces.isEmpty else {
            throw ProcessingError.failed("No legal download source found for '\(family)'.")
        }
        try FileManager.default.createDirectory(at: installDirectory, withIntermediateDirectories: true)
        var installed: [URL] = []
        var seen = Set<String>()
        for face in faces where seen.insert(face.url.absoluteString).inserted {
            let destination = uniqueFile(
                in: installDirectory,
                base: "\(sanitize(family))-\(face.style)-\(face.weight)",
                ext: "ttf"
            )
            let result = try FFmpegSupport.run(URL(fileURLWithPath: "/usr/bin/curl"), arguments: [
                "-sS", "-L", "--fail", "--max-time", "120", "-o", destination.path, face.url.absoluteString,
            ])
            guard result.status == 0, FileManager.default.fileExists(atPath: destination.path) else {
                try? FileManager.default.removeItem(at: destination)
                continue
            }
            guard let data = try? Data(contentsOf: destination), let info = parseFontInfo(data), info.family != nil || info.fullName != nil else {
                try? FileManager.default.removeItem(at: destination)
                continue
            }
            CTFontManagerRegisterFontsForURL(destination as CFURL, .persistent, nil)
            installed.append(destination)
            if let infoFamily = info.family {
                lock.lock(); installedNames.insert(normalize(infoFamily)); lock.unlock()
            }
        }
        guard !installed.isEmpty else {
            throw ProcessingError.failed("Could not download '\(family)' from Google Fonts.")
        }
        lock.lock()
        installedNames.insert(key)
        cachedFamilies = nil
        lock.unlock()
        refreshFontCaches()
        return installed
    }

    /// Re-scans font directories so LibreOffice/fontconfig see newly installed fonts.
    public static func refreshFontCaches() {
        lock.lock()
        cachedFamilies = nil
        lock.unlock()
        if let fcCache = FFmpegSupport.locate("fc-cache", extra: ["/opt/homebrew/bin/fc-cache", "/usr/local/bin/fc-cache"]) {
            var environment: [String: String] = [:]
            if let config = try? FontConfigBuilder.writeConfig() {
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

    // MARK: - Embedded fonts

    public static func extractEmbeddedFonts(from url: URL) -> [EmbeddedFont] {
        let ext = url.pathExtension.lowercased()
        guard ["docx", "docm", "xlsx", "xlsm", "pptx", "pptm", "odt", "ods", "odp"].contains(ext) else { return [] }
        var results: [EmbeddedFont] = []
        guard let entries = TextExtractionService.zipEntries(url) else { return [] }

        if ext == "docx" || ext == "docm" {
            // Map fontTable.xml relationships (rId → fonts/fontN.odttf).
            var relationships: [String: String] = [:]
            if let rels = TextExtractionService.zipData(url, "word/_rels/fontTable.xml.rels"),
               let xml = String(data: rels, encoding: .utf8) {
                let regex = try? NSRegularExpression(pattern: "<Relationship\\b[^>]*>")
                let ns = xml as NSString
                for match in regex?.matches(in: xml, range: NSRange(location: 0, length: ns.length)) ?? [] {
                    let tag = ns.substring(with: match.range)
                    guard let id = firstMatch(#"Id="([^"]+)""#, in: tag),
                          let target = firstMatch(#"Target="([^"]+)""#, in: tag) else { continue }
                    relationships[id] = target.hasPrefix("/") ? String(target.dropFirst()) : "word/" + target
                }
            }
            var keysByFile: [String: String] = [:] // entry path → fontKey GUID
            if let fontTable = TextExtractionService.zipData(url, "word/fontTable.xml"),
               let xml = String(data: fontTable, encoding: .utf8) {
                let regex = try? NSRegularExpression(pattern: "<w:font\\b[^>]*w:name=\"([^\"]+)\"[^>]*>(.*?)</w:font>", options: [.dotMatchesLineSeparators])
                let ns = xml as NSString
                for match in regex?.matches(in: xml, range: NSRange(location: 0, length: ns.length)) ?? [] where match.numberOfRanges >= 3 {
                    let body = ns.substring(with: match.range(at: 2))
                    let key = firstMatch(#"w:fontKey[^>]*w:val="([^"]+)""#, in: body)
                    for embed in matches(#"w:embed(?:Regular|Bold|Italic|BoldItalic)[^>]*r:id="([^"]+)""#, in: body) {
                        if let entry = relationships[embed] {
                            if let key { keysByFile[entry] = key }
                        }
                    }
                }
            }
            let fontEntries = entries.filter { $0.hasPrefix("word/fonts/") }.sorted()
            for entry in fontEntries {
                guard let data = TextExtractionService.zipData(url, entry) else { continue }
                var fontData = data
                if entry.hasSuffix(".odttf"), let key = keysByFile[entry] {
                    fontData = deobfuscate(data, fontKey: key)
                }
                guard let info = parseFontInfo(fontData) else { continue }
                results.append(EmbeddedFont(family: info.family, fileName: (entry as NSString).lastPathComponent, data: fontData))
            }
        }

        if ext == "odt" || ext == "ods" || ext == "odp" {
            for entry in entries where entry.hasPrefix("Fonts/") {
                guard ["ttf", "otf"].contains((entry as NSString).pathExtension.lowercased()),
                      let data = TextExtractionService.zipData(url, entry),
                      let info = parseFontInfo(data) else { continue }
                results.append(EmbeddedFont(family: info.family, fileName: (entry as NSString).lastPathComponent, data: data))
            }
        }
        return results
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

    private static func matches(_ pattern: String, in text: String) -> [String] {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.dotMatchesLineSeparators]) else { return [] }
        let ns = text as NSString
        return regex.matches(in: text, range: NSRange(location: 0, length: ns.length)).compactMap {
            $0.numberOfRanges > 1 ? ns.substring(with: $0.range(at: 1)) : nil
        }
    }

    // MARK: - SFNT parsing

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

    static func faces(for family: String) -> [GoogleFontFace] {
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
            "-sS", "-L", "--fail", "--max-time", "20", "-A", "QuickCast/1.0", urlString,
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

    private static func matches(_ pattern: String, in text: String) -> [String] {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.dotMatchesLineSeparators]) else { return [] }
        let ns = text as NSString
        return regex.matches(in: text, range: NSRange(location: 0, length: ns.length)).compactMap {
            $0.numberOfRanges > 1 ? ns.substring(with: $0.range(at: 1)) : nil
        }
    }
}
