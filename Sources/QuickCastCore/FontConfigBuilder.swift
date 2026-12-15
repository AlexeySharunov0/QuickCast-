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
        ("Aptos Narrow", ["Inter", "Liberation Sans Narrow"]),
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
        ("Arial Narrow", ["Arimo", "Liberation Sans Narrow"]),
        ("Times New Roman", ["Tinos", "Liberation Serif"]),
        ("Courier New", ["Cousine", "Liberation Mono"]),
        ("Georgia", ["Gelasio"]),
        ("Comic Sans MS", ["Comic Neue"]),
        ("Lucida Grande", ["Lunasima"]),
    ]

    static func writeConfig() throws -> URL {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("QuickCastFontConfig", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let file = directory.appendingPathComponent("fonts.conf")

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

        let home = FileManager.default.homeDirectoryForCurrentUser.path
        let directories = [
            "~/Library/Fonts",
            "\(home)/Library/Application Support/QuickCast/Fonts/Embedded",
        ].map { "<dir>\(escape($0))</dir>" }.joined(separator: "\n")

        let aliasXML = aliases.map { alias in
            let accepted = alias.targets.map { "<family>\(escape($0))</family>" }.joined()
            return "<alias binding=\"same\"><family>\(escape(alias.source))</family><accept>\(accepted)</accept></alias>"
        }.joined(separator: "\n")

        let genericFallback = """
        <match target="pattern">
          <edit name="family" mode="append" binding="weak"><string>Liberation Sans</string></edit>
        </match>
        """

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

    private static func escape(_ value: String) -> String {
        value.replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
    }
}
