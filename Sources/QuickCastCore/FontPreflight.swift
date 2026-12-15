import Foundation

/// One missing font in a document and everything the user needs to decide what to do.
public struct FontIssue: Sendable, Identifiable {
    /// Exact font family name used by the document.
    public let name: String
    /// Family that can be installed (the original when it is open-source, otherwise a
    /// legally redistributable substitute). `nil` when nothing can be installed.
    public let installCandidate: String?
    public let candidateIsSubstitute: Bool
    /// Concrete, locally available family used if the user continues with the available
    /// fonts. The conversion engine uses this exact family via fontconfig.
    public let proposedSubstitute: String?
    public let substituteAvailable: Bool
    public let originalIsOpenSource: Bool
    public let reason: String
    public let suggestedAlternative: String?
    /// Why the matcher chose `proposedSubstitute` (category, script coverage, style, metrics).
    public let substitutionRationale: String?

    public var id: String { name }
    public var isInstallable: Bool { installCandidate != nil }

    public init(name: String, installCandidate: String?, candidateIsSubstitute: Bool,
                proposedSubstitute: String?, substituteAvailable: Bool, originalIsOpenSource: Bool,
                reason: String, suggestedAlternative: String?, substitutionRationale: String? = nil) {
        self.name = name
        self.installCandidate = installCandidate
        self.candidateIsSubstitute = candidateIsSubstitute
        self.proposedSubstitute = proposedSubstitute
        self.substituteAvailable = substituteAvailable
        self.originalIsOpenSource = originalIsOpenSource
        self.reason = reason
        self.suggestedAlternative = suggestedAlternative
        self.substitutionRationale = substitutionRationale
    }
}

/// Result of inspecting documents before a conversion. Nothing is installed by the
/// preflight itself: it only detects, explains and proposes.
public struct FontPreflightReport: Sendable {
    public let documentNames: [String]
    public let referenced: [String]
    public let installed: [String]
    /// Embedded fonts that may be used to render the document.
    public let embedded: [String]
    /// Embedded fonts whose OS/2 permissions do not permit rendering them for conversion.
    public let embeddedRestricted: [String]
    /// Unresolved missing fonts that require a user decision.
    public let issues: [FontIssue]
    /// Missing fonts whose substitution was explicitly approved earlier and is remembered
    /// in the persistent cache. These do not block conversion.
    public let acceptedIssues: [FontIssue]

    public init(documentNames: [String] = [], referenced: [String] = [], installed: [String] = [],
                embedded: [String] = [], embeddedRestricted: [String] = [], issues: [FontIssue] = [],
                acceptedIssues: [FontIssue] = []) {
        self.documentNames = documentNames
        self.referenced = referenced
        self.installed = installed
        self.embedded = embedded
        self.embeddedRestricted = embeddedRestricted
        self.issues = issues
        self.acceptedIssues = acceptedIssues
    }

    public var missing: [FontIssue] { issues }
    public var installableIssues: [FontIssue] { issues.filter { $0.isInstallable } }
    public var unavailableIssues: [FontIssue] { issues.filter { !$0.isInstallable } }
    public var installableFamilies: [String] {
        Array(Set(installableIssues.compactMap { $0.installCandidate })).sorted()
    }
    public var missingNames: [String] { issues.map(\.name) }
    /// True when the dialog must be shown. Previously accepted substitutions do not block.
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
    /// replacements, install availability and earlier accepted decisions. Does not
    /// install anything or change the source documents.
    static func preflightFonts(for url: URL) -> FontPreflightReport {
        preflightFonts(for: [url])
    }

    static func preflightFonts(for urls: [URL]) -> FontPreflightReport {
        let documents = urls.filter { FileFormatRegistry.category(FileTypeDetector.specificFormat(of: $0)) == .document }
        guard !documents.isEmpty else { return FontPreflightReport() }

        var documentNames: [String] = []
        var referenced = Set<String>()
        var embeddedNames = Set<String>()
        var restrictedNames = Set<String>()
        var restrictedReasonsByKey: [String: String] = [:]

        for url in documents {
            documentNames.append(url.lastPathComponent)
            referenced.formUnion(FontAudit.referencedFonts(in: url))
            // Embedded fonts that are legally usable are extracted into the
            // document-scoped cache directory and used for rendering. They are never
            // installed system-wide here.
            let embedded = embeddedFontInfo(for: url)
            embeddedNames.formUnion(embedded.usableNames)
            restrictedNames.formUnion(embedded.restrictedNames)
            for (name, reason) in embedded.restrictedReasons {
                restrictedReasonsByKey[normalize(name)] = reason
            }
        }

        let available = conversionAvailableFamilies()
        var installed: [String] = []
        var missingNames: [String] = []
        for name in referenced.sorted() where !name.isEmpty {
            let key = normalize(name)
            if available.contains(key) {
                installed.append(name)
                continue
            }
            if embeddedNames.contains(where: { normalize($0) == key }) { continue }
            missingNames.append(name)
        }

        guard !missingNames.isEmpty else {
            return FontPreflightReport(
                documentNames: documentNames,
                referenced: referenced.sorted(),
                installed: installed.sorted(),
                embedded: embeddedNames.sorted(),
                embeddedRestricted: restrictedNames.sorted(),
                issues: [],
                acceptedIssues: []
            )
        }

        let profile = FontDocumentProfile.analyze(urls: documents)
        let catalog = FontCatalog.snapshot()
        let store = FontIssueStore()
        let semaphore = DispatchSemaphore(value: 4)
        DispatchQueue.concurrentPerform(iterations: missingNames.count) { index in
            let name = missingNames[index]
            semaphore.wait()
            let result = makeIssue(for: name, available: available, catalog: catalog, profile: profile,
                                   restrictedReason: restrictedReasonsByKey[normalize(name)])
            semaphore.signal()
            store.set(result.issue, accepted: result.accepted, for: name)
        }

        var issues: [FontIssue] = []
        var accepted: [FontIssue] = []
        for name in missingNames {
            guard let entry = store.result(for: name) else { continue }
            if entry.accepted {
                accepted.append(entry.issue)
            } else {
                issues.append(entry.issue)
            }
        }

        return FontPreflightReport(
            documentNames: documentNames,
            referenced: referenced.sorted(),
            installed: installed.sorted(),
            embedded: embeddedNames.sorted(),
            embeddedRestricted: restrictedNames.sorted(),
            issues: issues,
            acceptedIssues: accepted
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

    /// Whether a family has a legal Google Fonts source (OFL/Apache/UFL). Uses the
    /// persistent availability cache and an online reachability probe;
    /// no network request is made when an answer is already cached.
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

    private static func makeIssue(for name: String, available: Set<String>,
                                  catalog: FontCatalogSnapshot,
                                  profile: FontDocumentProfile,
                                  restrictedReason: String? = nil) -> (issue: FontIssue, accepted: Bool) {
        let local = localSubstitute(for: name, available: available, catalog: catalog, profile: profile)
        let substitute = local?.family
        let substituteAvailable = substitute.map { available.contains(normalize($0)) } ?? false
        let stored = FontCache.acceptedSubstitute(for: name)
        if let stored, let substitute,
           normalize(stored) == normalize(substitute),
           substituteAvailable {
            return (FontIssue(
                name: name,
                installCandidate: nil,
                candidateIsSubstitute: false,
                proposedSubstitute: substitute,
                substituteAvailable: true,
                originalIsOpenSource: false,
                reason: "Previously approved substitution; remembered in the local font cache.",
                suggestedAlternative: substitute,
                substitutionRationale: local?.rationale
            ), true)
        }

        let key = normalize(name)
        var installCandidate: String?
        var candidateIsSubstitute = false
        var originalIsOpenSource = false
        var reason: String

        if let mapped = candidates[key] {
            let candidateFamily = mapped.family
            let candidateAvailable = available.contains(normalize(candidateFamily))
            if mapped.proprietary {
                candidateIsSubstitute = true
                originalIsOpenSource = false
                reason = "\(name) is a proprietary font and cannot be legally downloaded or redistributed."
            } else {
                originalIsOpenSource = true
                candidateIsSubstitute = normalize(candidateFamily) != key
                reason = candidateIsSubstitute
                    ? "\(name) is not installed; \(candidateFamily) is its open-source equivalent."
                    : "\(name) is not installed but is available as an open-source font."
            }
            if !candidateAvailable, isLegallyObtainable(candidateFamily) {
                installCandidate = candidateFamily
            }
        } else {
            let openOriginal = isLegallyObtainable(name)
            originalIsOpenSource = openOriginal
            if openOriginal {
                installCandidate = name
                reason = "\(name) is not installed but is available from Google Fonts (open-source)."
            } else {
                reason = "\(name) is not installed and no legal download source for the original font was found."
                if let substitute { reason += " \(substitute) is suggested instead." }
            }
        }

        if let restrictedReason {
            reason = "The document embeds \(name), but its font embedding permissions (\(restrictedReason)) do not permit using it for this conversion. " + reason
        }

        let issue = FontIssue(
            name: name,
            installCandidate: installCandidate,
            candidateIsSubstitute: candidateIsSubstitute,
            proposedSubstitute: substitute,
            substituteAvailable: substituteAvailable,
            originalIsOpenSource: originalIsOpenSource,
            reason: reason,
            suggestedAlternative: substitute,
            substitutionRationale: local?.rationale
        )
        return (issue, false)
    }
}

/// Thread-safe storage used while availability checks run concurrently.
private final class FontIssueStore: @unchecked Sendable {
    struct Entry {
        let issue: FontIssue
        let accepted: Bool
    }

    private let lock = NSLock()
    private var entries: [String: Entry] = [:]

    func set(_ issue: FontIssue, accepted: Bool, for name: String) {
        lock.lock()
        entries[name] = Entry(issue: issue, accepted: accepted)
        lock.unlock()
    }

    func result(for name: String) -> Entry? {
        lock.lock()
        defer { lock.unlock() }
        return entries[name]
    }
}
