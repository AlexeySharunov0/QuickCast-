import Foundation
import CoreText

public struct FontSubstitution: Sendable {
    public let source: String
    public let substitute: String?
}

/// Inspects Office/HTML documents for fonts they reference and reports which ones are
/// not installed, so the app can tell the user what was substituted instead of silently
/// changing typography.
public enum FontAudit {

    /// LibreOffice-bundled families that are available even if not installed system-wide.
    private static let bundledFamilies: Set<String> = [
        "Carlito", "Caladea", "Liberation Sans", "Liberation Serif", "Liberation Mono",
        "Liberation Sans Narrow", "DejaVu Sans", "DejaVu Serif", "DejaVu Sans Mono",
        "Noto Sans", "Noto Serif", "Linux Libertine G", "Linux Biolinum G",
    ]

    private static let knownAliases: [String: String] = [
        "Calibri": "Carlito",
        "Cambria": "Caladea",
        "Arial": "Liberation Sans",
        "Times New Roman": "Liberation Serif",
        "Arial Narrow": "Liberation Sans Narrow",
    ]

    public static func substitutions(in url: URL) -> [FontSubstitution] {
        let referenced = referencedFonts(in: url)
        guard !referenced.isEmpty else { return [] }
        let installed = installedFamilies()
        var aliases = knownAliases
        for alias in FontConfigBuilder.aliases where aliases[alias.source] == nil {
            aliases[alias.source] = alias.targets.first ?? alias.source
        }
        var result: [FontSubstitution] = []
        for name in referenced {
            if installed.contains(name) || bundledFamilies.contains(name) { continue }
            result.append(FontSubstitution(source: name, substitute: aliases[name]))
        }
        return result.sorted { $0.source < $1.source }
    }

    static func installedFamilies() -> Set<String> {
        let families = (CTFontManagerCopyAvailableFontFamilyNames() as NSArray).compactMap { $0 as? String }
        return Set(families)
    }

    static func referencedFonts(in url: URL) -> Set<String> {
        let ext = url.pathExtension.lowercased()
        switch ext {
        case "rtf":
            let text = (try? String(contentsOf: url, encoding: .isoLatin1)) ?? ""
            return Set(matches(#"\\f\d+(?:\\[a-z]+\d*)*\s+([A-Za-z][A-Za-z0-9\- ]*);"#, in: text))
        case "html", "htm":
            let text = (try? String(contentsOf: url, encoding: .utf8)) ?? ""
            return Set(matches(#"font-family:\s*['"]?([A-Za-z][A-Za-z0-9\- ]+)"#, in: text))
        case "docx", "docm", "xlsx", "xlsm", "pptx", "pptm", "odt", "ods", "odp":
            guard let xml = unzipXML(url) else { return [] }
            var names = Set<String>()
            names.formUnion(matches(#"typeface="([^"]+)""#, in: xml))
            names.formUnion(matches(#"w:(?:ascii|hAnsi|eastAsia|cs)="([^"]+)""#, in: xml))
            names.formUnion(matches(#"<name val="([^"]+)""#, in: xml))
            names.formUnion(matches(#"style:font-name(?:-asian|-complex)="([^"]+)""#, in: xml))
            return names.filter { !$0.isEmpty }
        default:
            return []
        }
    }

    private static func unzipXML(_ url: URL) -> String? {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/unzip")
        process.arguments = ["-p", url.path, "*.xml"]
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = Pipe()
        do { try process.run() } catch { return nil }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        return String(data: data, encoding: .utf8) ?? String(data: data, encoding: .isoLatin1)
    }

    private static func matches(_ pattern: String, in text: String) -> [String] {
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return [] }
        let ns = text as NSString
        var result: [String] = []
        for match in regex.matches(in: text, range: NSRange(location: 0, length: ns.length)) where match.numberOfRanges >= 2 {
            result.append(ns.substring(with: match.range(at: 1)))
        }
        return result
    }
}
