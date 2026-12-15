import Foundation

/// A style slot that a document uses for a font family. This intentionally models the
/// four slots that word processors and presentation software commonly request; actual
/// weights (Light 300, Semibold 600, Black 900, …) are matched when resolving a style.
public enum FontStyleUsage: String, Codable, CaseIterable, Hashable, Sendable {
    case regular
    case bold
    case italic
    case boldItalic

    public init(bold: Bool, italic: Bool) {
        switch (bold, italic) {
        case (false, false): self = .regular
        case (true, false): self = .bold
        case (false, true): self = .italic
        case (true, true): self = .boldItalic
        }
    }

    public var isBold: Bool { self == .bold || self == .boldItalic }
    public var isItalic: Bool { self == .italic || self == .boldItalic }

    public var displayName: String {
        switch self {
        case .regular: return "Regular"
        case .bold: return "Bold"
        case .italic: return "Italic"
        case .boldItalic: return "Bold Italic"
        }
    }

    public static func ordered(_ styles: Set<FontStyleUsage>) -> [FontStyleUsage] {
        FontStyleUsage.allCases.filter(styles.contains)
    }

    public var styleRequirements: FontStyleRequirements {
        FontStyleRequirements(usesBold: isBold, usesItalic: isItalic)
    }

    public init(weight: Int, isItalic: Bool, styleName: String) {
        let lower = styleName.lowercased()
        let bold = weight >= 600 || lower.contains("bold") || lower.contains("black")
            || lower.contains("heavy") || lower.contains("semibold") || lower.contains("demi")
        self.init(bold: bold, italic: isItalic)
    }

    public init(face: CatalogFace) {
        self.init(weight: face.weight, isItalic: face.isItalic, styleName: face.styleName)
    }
}

public enum FontInstallationStatus: String, Codable, Sendable {
    case notInstalled
    case partiallyInstalled
    case installedLocally

    public var displayName: String {
        switch self {
        case .notInstalled: return "Not installed"
        case .partiallyInstalled: return "Partially installed"
        case .installedLocally: return "Installed"
        }
    }
}

public struct FontLocalResolution: Sendable {
    public let family: String
    /// For a PostScript/full-name alias this is the style of the resolved face.
    public let style: FontStyleUsage?
    public let isAlias: Bool
}

/// A snapshot of locally available families, their styles, and aliases that map a
/// PostScript/full font name back to its installed family. Built from the local catalog
/// so "ArialMT", "Arial-BoldMT" or a document's internal font name is not reported as a
/// missing family when the real face is already installed.
public struct FontLocalIndex: Sendable {
    public let families: Set<String>
    public let stylesByFamily: [String: Set<FontStyleUsage>]
    public let canonicalByNormalized: [String: String]
    private let aliases: [String: FontLocalAlias]
    private let availableNormalized: Set<String>

    private struct FontLocalAlias: Sendable {
        let family: String
        let style: FontStyleUsage?
    }

    private static func normalize(_ value: String) -> String {
        value.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }

    private static func compact(_ value: String) -> String {
        String(value.lowercased().unicodeScalars.filter { CharacterSet.alphanumerics.contains($0) })
    }

    public init(catalog: FontCatalogSnapshot, availableFamilies: Set<String>) {
        let available = availableFamilies.map(Self.normalize)
        self.availableNormalized = Set(available)
        self.families = Set(available)
        var styles: [String: Set<FontStyleUsage>] = [:]
        var canonical: [String: String] = [:]
        var aliasMap: [String: FontLocalAlias] = [:]

        for face in catalog.faces where face.source != .embedded {
            let key = Self.normalize(face.family)
            guard self.availableNormalized.contains(key) else { continue }
            let style = FontStyleUsage(face: face)
            styles[key, default: []].insert(style)
            if canonical[key] == nil { canonical[key] = face.family }
            aliasMap[Self.compact(face.family)] = FontLocalAlias(family: face.family, style: nil)
            if !face.postScriptName.isEmpty {
                aliasMap[Self.compact(face.postScriptName)] = FontLocalAlias(family: face.family, style: style)
            }
            if let fullName = face.fullName, !fullName.isEmpty {
                aliasMap[Self.compact(fullName)] = FontLocalAlias(family: face.family, style: style)
            }
        }
        for family in available where styles[family] == nil {
            aliasMap[Self.compact(family)] = FontLocalAlias(family: family, style: nil)
            if canonical[family] == nil { canonical[family] = family }
        }
        // Add normalized family names as high-priority aliases (catalog casing wins).
        for family in available {
            aliasMap[Self.compact(family)] = FontLocalAlias(family: canonical[family] ?? family, style: nil)
        }
        self.stylesByFamily = styles
        self.canonicalByNormalized = canonical
        self.aliases = aliasMap
    }

    /// Resolves a family name, PostScript name or full face name against local fonts.
    public func resolve(_ name: String) -> FontLocalResolution? {
        let key = Self.normalize(name)
        if availableNormalized.contains(key) {
            return FontLocalResolution(family: canonicalByNormalized[key] ?? key, style: nil, isAlias: false)
        }
        guard let alias = aliases[Self.compact(name)],
              availableNormalized.contains(Self.normalize(alias.family)) else { return nil }
        return FontLocalResolution(family: alias.family, style: alias.style, isAlias: true)
    }

    public func availableStyles(for family: String) -> Set<FontStyleUsage>? {
        stylesByFamily[Self.normalize(family)]
    }

    public func canonicalFamily(for family: String) -> String {
        let key = Self.normalize(family)
        return canonicalByNormalized[key] ?? family
    }
}
