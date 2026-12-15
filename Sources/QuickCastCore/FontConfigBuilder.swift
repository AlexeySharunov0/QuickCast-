import Foundation

/// Builds the fontconfig configuration used for LibreOffice conversions.
///
/// Headless LibreOffice otherwise uses a minimal font setup: common Word fonts that are
/// not installed fall back to unrelated faces (Linux Libertine / Frank Ruhl Hofshi),
/// which changes weights, widths and spacing.
///
/// This config:
/// 1. includes the system fontconfig (with real system fonts and ~/Library/Fonts);
/// 2. includes LibreOffice's own aliases (Calibri→Carlito, Cambria→Caladea);
/// 3. maps common missing Word fonts to open-source substitutes that ``FontManager``
///    can legally install from Google Fonts/embedded-font extraction;
/// 4. appends Liberation Sans as a generic fallback so unknown fonts never turn into an
///    unrelated serif face.
enum FontConfigBuilder {

    static let aliases: [(source: String, targets: [String])] = [
        ("Calibri", ["Carlito"]),
        ("Calibri Light", ["Carlito"]),
        ("Cambria", ["Caladea"]),
        ("Cambria Math", ["Caladea"]),
        ("Aptos", ["Inter", "Liberation Sans"]),
        ("Aptos Display", ["Inter", "Liberation Sans"]),
        ("Aptos Narrow", ["Liberation Sans Narrow", "Inter"]),
        ("Segoe UI", ["Inter", "Liberation Sans"]),
        ("Segoe UI Semibold", ["Inter", "Liberation Sans"]),
        ("Segoe UI Light", ["Inter", "Liberation Sans"]),
        ("Inter", ["Inter"]),
        ("Franklin Gothic Book", ["Libre Franklin", "Liberation Sans"]),
        ("Garamond", ["EB Garamond", "Palatino"]),
        ("Book Antiqua", ["EB Garamond", "Palatino"]),
        ("Palatino Linotype", ["EB Garamond", "Palatino"]),
        ("Century Gothic", ["Questrial", "Futura"]),
        ("Consolas", ["Source Code Pro", "Menlo"]),
        ("Arial", ["Arimo", "Liberation Sans"]),
        ("Arial Narrow", ["Liberation Sans Narrow", "Arimo"]),
        ("Times New Roman", ["Tinos", "Liberation Serif"]),
        ("Courier New", ["Cousine", "Liberation Mono"]),
        ("Georgia", ["Gelasio"]),
        ("Comic Sans MS", ["Comic Neue"]),
        ("Lucida Grande", ["Lunasima"]),
    ]

    /// Writes a fontconfig file. `extraAliases` are per-conversion mappings computed by
    /// `FontManager.conversionAliases(for:)`; they override the static table for their
    /// source families so LibreOffice uses exactly the substitute shown in the dialog.
    static func writeConfig(extraAliases: [String: [String]] = [:], extraFontDirectories: [URL] = [],
                            includeBuiltInAliases: Bool = true, includeGenericFallback: Bool = true) throws -> URL {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("QuickCastFontConfig", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let file = directory.appendingPathComponent("fonts-\(configHash(for: extraAliases, directories: extraFontDirectories, includeBuiltInAliases: includeBuiltInAliases, includeGenericFallback: includeGenericFallback)).conf")

        let systemConfigs = [
            "/opt/homebrew/etc/fonts/fonts.conf",
            "/usr/local/etc/fonts/fonts.conf",
            "/etc/fonts/fonts.conf",
            "/Applications/LibreOffice.app/Contents/Resources/fonts/truetype/fc_local.conf",
        ]
        let includes = systemConfigs
            .filter { FileManager.default.fileExists(atPath: $0) }
            .map { "<include ignore_missing=\"yes\">\($0)</include>" }
            .joined(separator: "\n")

        var directoryPaths: [String] = []
        var seenDirectories = Set<String>()
        let cacheRoot = FontCache.storageDirectory.standardizedFileURL.path
        let embeddedRoot = FontManager.embeddedDirectory.standardizedFileURL.path
        let globalDirectories = FontCatalog.extraFontDirectories().filter { url in
            let path = url.standardizedFileURL.path
            if path == embeddedRoot { return false }
            if path == cacheRoot { return false }
            if path.hasPrefix(embeddedRoot + "/") { return false }
            if path.hasPrefix(cacheRoot + "/") { return false }
            return true
        }
        // Only the current document's embedded-font directory is passed explicitly;
        // embedded fonts from other documents must never be visible to this conversion.
        let candidates = [FontManager.installDirectory] + extraFontDirectories + globalDirectories
        for url in candidates {
            let path = url.standardizedFileURL.path
            guard seenDirectories.insert(path).inserted, FileManager.default.fileExists(atPath: path) else { continue }
            directoryPaths.append(path)
        }
        let directories = directoryPaths.map { "<dir>\(escape($0))</dir>" }.joined(separator: "\n")

        let overridden = Set(extraAliases.keys.map { $0.lowercased() })
        let staticAliases = (includeBuiltInAliases ? aliases.filter { !overridden.contains($0.source.lowercased()) } : []).map { alias in
            let accepted = alias.targets.map { "<family>\(escape($0))</family>" }.joined()
            return "<alias binding=\"same\"><family>\(escape(alias.source))</family><accept>\(accepted)</accept></alias>"
        }
        let dynamicAliases = extraAliases
            .sorted { $0.key.localizedCaseInsensitiveCompare($1.key) == .orderedAscending }
            .map { source, targets in
                let accepted = targets.map { "<family>\(escape($0))</family>" }.joined()
                return "<alias binding=\"same\"><family>\(escape(source))</family><accept>\(accepted)</accept></alias>"
            }
        let aliasXML = (dynamicAliases + staticAliases).joined(separator: "\n")

        let genericFallback: String = includeGenericFallback ? """
        <match target="pattern">
          <edit name="family" mode="append" binding="weak"><string>Liberation Sans</string></edit>
        </match>
        """ : ""

        let xml = """
        <?xml version="1.0"?>
        <!DOCTYPE fontconfig SYSTEM "fonts.dtd">
        <fontconfig>
        \(includes)
        \(directories)
        \(aliasXML)
        \(genericFallback)
        </fontconfig>
        """
        try xml.write(to: file, atomically: true, encoding: .utf8)
        return file
    }

    private static func configHash(for extraAliases: [String: [String]], directories: [URL],
                                   includeBuiltInAliases: Bool, includeGenericFallback: Bool) -> String {
        var description = extraAliases
            .sorted { $0.key < $1.key }
            .map { "\($0.key)=\($0.value.joined(separator: ","))" }
            .joined(separator: ";")
        description += "|" + directories.map { $0.standardizedFileURL.path }.sorted().joined(separator: ";")
        description += "|aliases=\(includeBuiltInAliases)|fallback=\(includeGenericFallback)"
        var hash: UInt64 = 0xcbf29ce484222325
        for byte in description.utf8 {
            hash ^= UInt64(byte)
            hash = hash &* 0x100000001b3
        }
        return String(hash, radix: 16)
    }

    private static func escape(_ value: String) -> String {
        value.replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
    }
}
