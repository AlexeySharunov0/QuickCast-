import Foundation

/// One missing font in a document and everything the user needs to decide what to do.
public struct FontIssue: Sendable, Identifiable {
    /// Exact font family name used by the document.
    public let name: String
    /// Family that can be installed (the original when it is open-source, otherwise a
    /// legally redistributable substitute). `nil` when nothing can be installed.
    public let installCandidate: String?
    public let candidateIsSubstitute: Bool
    /// Suggested family to use when the original is unavailable.
    public let proposedSubstitute: String?
    public let substituteAvailable: Bool
    public let originalIsOpenSource: Bool
    public let reason: String
    public let suggestedAlternative: String?

    public var id: String { name }
    public var isInstallable: Bool { installCandidate != nil }

    public init(name: String, installCandidate: String?, candidateIsSubstitute: Bool,
                proposedSubstitute: String?, substituteAvailable: Bool, originalIsOpenSource: Bool,
                reason: String, suggestedAlternative: String?) {
        self.name = name
        self.installCandidate = installCandidate
        self.candidateIsSubstitute = candidateIsSubstitute
        self.proposedSubstitute = proposedSubstitute
        self.substituteAvailable = substituteAvailable
        self.originalIsOpenSource = originalIsOpenSource
        self.reason = reason
        self.suggestedAlternative = suggestedAlternative
    }
}

/// Result of inspecting documents before a conversion. Nothing is installed by the
/// preflight itself: it only detects, explains and proposes.
public struct FontPreflightReport: Sendable {
    public let documentNames: [String]
    public let referenced: [String]
    public let installed: [String]
    public let embedded: [String]
    public let issues: [FontIssue]

    public init(documentNames: [String] = [], referenced: [String] = [], installed: [String] = [],
                embedded: [String] = [], issues: [FontIssue] = []) {
        self.documentNames = documentNames
        self.referenced = referenced
        self.installed = installed
        self.embedded = embedded
        self.issues = issues
    }

    public var missing: [FontIssue] { issues }
    public var installableIssues: [FontIssue] { issues.filter { $0.isInstallable } }
    public var unavailableIssues: [FontIssue] { issues.filter { !$0.isInstallable } }
    public var installableFamilies: [String] {
        Array(Set(installableIssues.compactMap { $0.installCandidate })).sorted()
    }
    public var missingNames: [String] { issues.map(\.name) }
    public var hasMissing: Bool { !issues.isEmpty }
}

public struct FontInstallResult: Sendable {
    public var installedFiles: [String: [URL]] = [:]
    public var failed: [String: String] = [:]
    public var skipped: [String] = []

    public init(installedFiles: [String: [URL]] = [:], failed: [String: String] = [:], skipped: [String] = []) {
        self.installedFiles = installedFiles
        self.failed = failed
        self.skipped = skipped
    }

    public var installedFamilies: [String] { installedFiles.keys.sorted() }
    public var hasInstalled: Bool { !installedFiles.isEmpty }
    public var hasFailures: Bool { !failed.isEmpty }
}

/// Decides which conversions need the font preflight dialog. Text-only targets do not
/// render fonts, so they never trigger it; every layout-preserving document target does.
public enum FontPreflightPolicy {
    /// Document formats that can carry font references. Plain text, Markdown, CSV,
    /// JSON/YAML/TOML/SQL/log/INI and source-code files carry no font information.
    static let fontBearingSources: Set<FileFormat> = [
        .doc, .docx, .docm, .rtf, .odt, .html,
        .xls, .xlsx, .xlsm, .ods,
        .ppt, .pptx, .pptm, .odp,
    ]

    public static func requiresFontCheck(from source: FileFormat, to target: FileFormat) -> Bool {
        guard FileFormatRegistry.category(source) == .document else { return false }
        guard fontBearingSources.contains(source) else { return false }
        if target == .txt || target == .csv { return false }
        return true
    }
}

public extension FontManager {

    /// Inspects documents and reports missing fonts, embedded fonts, suggested
    /// replacements and whether a legal install is possible. Does not install anything.
    static func preflightFonts(for url: URL) -> FontPreflightReport {
        preflightFonts(for: [url])
    }

    static func preflightFonts(for urls: [URL]) -> FontPreflightReport {
        let documents = urls.filter { FileFormatRegistry.category(FileTypeDetector.specificFormat(of: $0)) == .document }
        guard !documents.isEmpty else { return FontPreflightReport() }

        var documentNames: [String] = []
        var referenced = Set<String>()
        var embeddedFamilies = Set<String>()

        for url in documents {
            documentNames.append(url.lastPathComponent)
            referenced.formUnion(FontAudit.referencedFonts(in: url))
            // Extract embedded fonts for rendering only (never install them system-wide
            // here); respect the OS/2 restricted-license flag.
            for font in extractEmbeddedFonts(from: url) {
                guard let info = parseFontInfo(font.data), info.allowsEmbedding else { continue }
                guard let family = info.family ?? font.family, !family.isEmpty else { continue }
                embeddedFamilies.insert(family)
                do {
                    try FileManager.default.createDirectory(at: embeddedDirectory, withIntermediateDirectories: true)
                    let destination = uniqueDestination(
                        in: embeddedDirectory,
                        fileName: "\(safeName(family))-\(safeName(font.fileName))"
                    )
                    try font.data.write(to: destination)
                } catch {
                    // Rendering can still fall back to LibreOffice's own embedded font loader.
                }
            }
        }
        if !embeddedFamilies.isEmpty { refreshFontCaches() }

        let available = availableFamilies()
        var installed: [String] = []
        var missingNames: [String] = []
        for name in referenced.sorted() where !name.isEmpty {
            let key = normalize(name)
            if available.contains(key) {
                installed.append(name)
                continue
            }
            if embeddedFamilies.contains(where: { normalize($0) == key }) { continue }
            missingNames.append(name)
        }

        // Availability checks for unknown fonts hit the network; run them concurrently
        // (with a small concurrency cap) so documents with dozens of missing fonts do
        // not stall the preflight for minutes.
        let store = FontIssueStore()
        let semaphore = DispatchSemaphore(value: 4)
        DispatchQueue.concurrentPerform(iterations: missingNames.count) { index in
            let name = missingNames[index]
            semaphore.wait()
            let issue = makeIssue(for: name, available: available)
            semaphore.signal()
            store.set(issue, for: name)
        }
        let issues = missingNames.compactMap { store.issue(for: $0) }

        return FontPreflightReport(
            documentNames: documentNames,
            referenced: referenced.sorted(),
            installed: installed.sorted(),
            embedded: embeddedFamilies.sorted(),
            issues: issues
        )
    }

    /// Installs only the families the report marked as legally installable (original
    /// open-source families or documented open substitutes). Must be called after the
    /// user explicitly asks to install; run it off the main thread.
    static func installAvailableFonts(for report: FontPreflightReport, progress: ((String) -> Void)? = nil) -> FontInstallResult {
        var result = FontInstallResult()
        for family in report.installableFamilies {
            if isAvailable(family) {
                result.skipped.append(family)
                continue
            }
            progress?(family)
            do {
                let files = try installFamily(family)
                if files.isEmpty && !isAvailable(family) {
                    result.failed[family] = "Could not install \(family)."
                } else {
                    result.installedFiles[family] = files
                }
            } catch {
                result.failed[family] = error.localizedDescription
            }
        }
        if !report.installableFamilies.isEmpty { refreshFontCaches() }
        return result
    }

    /// Whether a family has a legal Google Fonts source (OFL/Apache/UFL).
    static func isLegallyObtainable(_ family: String) -> Bool {
        let key = normalize(family)
        if knownObtainableFamilies.contains(key) { return true }
        return GoogleFontsClient.isObtainable(family)
    }

    private static var knownObtainableFamilies: Set<String> {
        var names = Set<String>()
        for (key, value) in candidates {
            if !value.proprietary { names.insert(normalize(key)) }
            names.insert(normalize(value.family))
        }
        return names
    }

    private static func makeIssue(for name: String, available: Set<String>) -> FontIssue {
        let key = normalize(name)
        if let mapped = candidates[key] {
            let family = mapped.family
            let familyKey = normalize(family)
            let candidateAvailable = available.contains(familyKey)
            let obtainable = isLegallyObtainable(family)
            if mapped.proprietary {
                let installable = !candidateAvailable && obtainable
                return FontIssue(
                    name: name,
                    installCandidate: installable ? family : nil,
                    candidateIsSubstitute: true,
                    proposedSubstitute: family,
                    substituteAvailable: candidateAvailable,
                    originalIsOpenSource: false,
                    reason: "\(name) is a proprietary font and cannot be legally downloaded or redistributed.",
                    suggestedAlternative: family
                )
            }
            let installable = !candidateAvailable && obtainable
            return FontIssue(
                name: name,
                installCandidate: installable ? family : nil,
                candidateIsSubstitute: familyKey != key,
                proposedSubstitute: family,
                substituteAvailable: candidateAvailable || installable,
                originalIsOpenSource: true,
                reason: familyKey == key
                    ? "\(name) is not installed but is available as an open-source font."
                    : "\(name) is not installed; \(family) is its open-source equivalent.",
                suggestedAlternative: family
            )
        }

        if isLegallyObtainable(name) {
            return FontIssue(
                name: name,
                installCandidate: name,
                candidateIsSubstitute: false,
                proposedSubstitute: name,
                substituteAvailable: false,
                originalIsOpenSource: true,
                reason: "\(name) is not installed but is available from Google Fonts (open-source).",
                suggestedAlternative: name
            )
        }

        let fallback = fallbackFamily(from: available)
        let fallbackKey = normalize(fallback)
        let fallbackAvailable = available.contains(fallbackKey)
        let canInstallFallback = !fallbackAvailable && isLegallyObtainable(fallback)
        return FontIssue(
            name: name,
            installCandidate: canInstallFallback ? fallback : nil,
            candidateIsSubstitute: true,
            proposedSubstitute: fallback,
            substituteAvailable: fallbackAvailable || canInstallFallback,
            originalIsOpenSource: false,
            reason: "\(name) is not installed and no legal download source for the original font was found. \(fallback) is suggested instead.",
            suggestedAlternative: fallback
        )
    }

    private static func fallbackFamily(from available: Set<String>) -> String {
        for candidate in ["Inter", "Helvetica Neue", "Helvetica", "Arial", "Liberation Sans"] {
            if available.contains(normalize(candidate)) { return candidate }
        }
        return "Inter"
    }

    private static func uniqueDestination(in directory: URL, fileName: String) -> URL {
        let ns = fileName as NSString
        let base = ns.deletingPathExtension
        let ext = ns.pathExtension.isEmpty ? "ttf" : ns.pathExtension
        var url = directory.appendingPathComponent("\(base).\(ext)")
        var counter = 2
        while FileManager.default.fileExists(atPath: url.path) {
            url = directory.appendingPathComponent("\(base) \(counter).\(ext)")
            counter += 1
        }
        return url
    }

    private static func safeName(_ value: String) -> String {
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-_."))
        let cleaned = value.unicodeScalars.map { allowed.contains($0) ? Character($0) : "-" }
        let string = String(cleaned)
        return string.isEmpty ? "font" : string
    }
}


/// Thread-safe storage used while availability checks run concurrently.
private final class FontIssueStore: @unchecked Sendable {
    private let lock = NSLock()
    private var issues: [String: FontIssue] = [:]

    func set(_ issue: FontIssue, for name: String) {
        lock.lock()
        issues[name] = issue
        lock.unlock()
    }

    func issue(for name: String) -> FontIssue? {
        lock.lock()
        defer { lock.unlock() }
        return issues[name]
    }
}
