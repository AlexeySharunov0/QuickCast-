import Foundation

/// Builds the fontconfig configuration used for LibreOffice conversions.
///
/// Headless LibreOffice otherwise uses a minimal font setup: common Word fonts that are
/// not installed (Aptos, Georgia, Garamond, Segoe UI, …) fall back to unrelated faces
/// (Linux Libertine / Frank Ruhl Hofshi), which changes weights, widths and spacing.
///
/// This config:
/// 1. includes the system fontconfig so real system fonts (Georgia, Verdana, Tahoma,
///    Trebuchet, Times New Roman, …) are found;
/// 2. includes LibreOffice's own aliases (Calibri→Carlito, Cambria→Caladea);
/// 3. maps common missing Word fonts to metric/visually compatible available fonts.
enum FontConfigBuilder {

    static let aliases: [(source: String, target: String)] = [
        ("Aptos", "Liberation Sans"),
        ("Aptos Display", "Liberation Sans"),
        ("Aptos Narrow", "Liberation Sans Narrow"),
        ("Segoe UI", "Liberation Sans"),
        ("Segoe UI Semibold", "Liberation Sans"),
        ("Segoe UI Light", "Liberation Sans"),
        ("Inter", "Liberation Sans"),
        ("Franklin Gothic Book", "Liberation Sans"),
        ("Garamond", "Palatino"),
        ("Book Antiqua", "Palatino"),
        ("Palatino Linotype", "Palatino"),
        ("Century Gothic", "Futura"),
        ("Consolas", "Menlo"),
        ("Calibri Light", "Carlito"),
        ("Cambria Math", "Caladea"),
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

        let aliasXML = aliases.map { alias in
            "<alias binding=\"same\"><family>\(escape(alias.source))</family><accept><family>\(escape(alias.target))</family></accept></alias>"
        }.joined(separator: "\n")

        let xml = """
        <?xml version="1.0"?>
        <!DOCTYPE fontconfig SYSTEM "fonts.dtd">
        <fontconfig>
        \(includes)
        \(aliasXML)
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
