import Foundation

/// One missing font in a document and everything the user needs to decide what to do.
public struct FontIssue: Sendable, Identifiable {
    /// Exact font family name used by the document.
    public let name: String
    /// Family that can be installed (the original when a verified redistributable
    /// source exists). `nil` when no legal original installation is possible.
    public let installCandidate: String?
    public let candidateIsSubstitute: Bool
    /// Concrete, locally available family used if the user confirms alternatives.
    public let proposedSubstitute: String?
    public let substituteAvailable: Bool
    public let originalIsOpenSource: Bool
    public let reason: String
    public let suggestedAlternative: String?
    /// Why the matcher chose `proposedSubstitute` (category, script coverage, style, metrics).
    public let substitutionRationale: String?
    /// Style slots used by the document but not available locally.
    public let missingStyles: [FontStyleUsage]
    /// Style slots already provided by the installed/local font (partial installation).
    public let installedStyles: [FontStyleUsage]
    public let installationStatus: FontInstallationStatus
    public let availabilityStatus: FontAvailabilityStatus
    public let sourceName: String?
    public let sourceURL: URL?
    public let licenseName: String?
    public let licenseURL: URL?

    public var id: String { name }
    public var isInstallable: Bool { installCandidate != nil }

    public var missingStylesText: String {
        missingStyles.isEmpty ? "—" : missingStyles.map(\.displayName).joined(separator: ", ")
    }

    public init(name: String, installCandidate: String?, candidateIsSubstitute: Bool,
                proposedSubstitute: String?, substituteAvailable: Bool, originalIsOpenSource: Bool,
                reason: String, suggestedAlternative: String?, substitutionRationale: String? = nil,
                missingStyles: [FontStyleUsage] = [], installedStyles: [FontStyleUsage] = [],
                installationStatus: FontInstallationStatus = .notInstalled,
                availabilityStatus: FontAvailabilityStatus = .unavailable,
                sourceName: String? = nil, sourceURL: URL? = nil,
                licenseName: String? = nil, licenseURL: URL? = nil) {
        self.name = name
        self.installCandidate = installCandidate
        self.candidateIsSubstitute = candidateIsSubstitute
        self.proposedSubstitute = proposedSubstitute
        self.substituteAvailable = substituteAvailable
        self.originalIsOpenSource = originalIsOpenSource
        self.reason = reason
        self.suggestedAlternative = suggestedAlternative
        self.substitutionRationale = substitutionRationale
        self.missingStyles = missingStyles
        self.installedStyles = installedStyles
        self.installationStatus = installationStatus
        self.availabilityStatus = availabilityStatus
        self.sourceName = sourceName
        self.sourceURL = sourceURL
        self.licenseName = licenseName
        self.licenseURL = licenseURL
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
    /// Unresolved missing fonts/styles that require a user decision.
    public let issues: [FontIssue]
    /// Missing fonts whose alternative was explicitly approved earlier and remembered.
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
    /// True when the dialog must be shown. Previously accepted alternatives do not block.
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

    /// Inspects documents and reports missing fonts/styles, embedded fonts, verified
    /// original-font sources, suggested alternatives and earlier accepted decisions.
    /// Does not install anything or change the source documents.
    static func preflightFonts(for url: URL) -> FontPreflightReport {
        preflightFonts(for: [url])
    }

    static func preflightFonts(for urls: [URL]) -> FontPreflightReport {
        let documents = urls.filter { FileFormatRegistry.category(FileTypeDetector.specificFormat(of: $0)) == .document }
        guard !documents.isEmpty else { return FontPreflightReport() }

        var documentNames: [String] = []
        var referenced = Set<String>()
        var displayByKey: [String: String] = [:]
        var requiredStylesByKey: [String: Set<FontStyleUsage>] = [:]
        var embeddedUsableKeys = Set<String>()
        var embeddedUsableNames = Set<String>()
        var restrictedNames = Set<String>()
        var restrictedReasonsByKey: [String: String] = [:]

        for url in documents {
            documentNames.append(url.lastPathComponent)
            let audit = FontAudit.audit(in: url)
            referenced.formUnion(audit.referenced)
            for (family, styles) in audit.usages {
                let key = normalize(family)
                if displayByKey[key] == nil { displayByKey[key] = family }
                requiredStylesByKey[key, default: []].formUnion(styles)
            }
            // Embedded fonts that are legally usable are extracted into the
            // document-scoped cache directory and used for rendering. They are never
            // installed system-wide here.
            let embedded = embeddedFontInfo(for: url)
            embeddedUsableNames.formUnion(embedded.usableNames)
            for name in embedded.usableNames { embeddedUsableKeys.insert(normalize(name)) }
            restrictedNames.formUnion(embedded.restrictedNames)
            for (name, reason) in embedded.restrictedReasons {
                restrictedReasonsByKey[normalize(name)] = reason
            }
        }

        let available = conversionAvailableFamilies()
        let catalog = FontCatalog.snapshot()
        let localIndex = FontLocalIndex(catalog: catalog, availableFamilies: available)
        let profile = FontDocumentProfile.analyze(urls: documents)

        var installed: [String] = []
        var work: [FontMissingWork] = []

        for key in requiredStylesByKey.keys.sorted() {
            let family = displayByKey[key] ?? key
            let required = requiredStylesByKey[key] ?? [.regular]

            // A usable embedded family satisfies every requested style in this document.
            if embeddedUsableKeys.contains(key) { continue }

            if let resolution = localIndex.resolve(family) {
                if resolution.isAlias {
                    // A PostScript/full name maps to an installed family; do not report it
                    // missing. Conversion maps the name back through fontconfig aliases.
                    installed.append(family)
                    continue
                }
                let localStyles = localIndex.availableStyles(for: resolution.family)
                let availableStyles = localStyles.map { $0.intersection(required) } ?? required
                let missing = required.subtracting(availableStyles)
                if missing.isEmpty {
                    installed.append(family)
                    continue
                }
                work.append(FontMissingWork(
                    key: key,
                    family: family,
                    requiredStyles: required,
                    missingStyles: missing,
                    installedStyles: availableStyles,
                    installationStatus: .partiallyInstalled,
                    canonicalFamily: resolution.family,
                    restrictedReason: restrictedReasonsByKey[key]
                ))
                continue
            }

            work.append(FontMissingWork(
                key: key,
                family: family,
                requiredStyles: required,
                missingStyles: required,
                installedStyles: [],
                installationStatus: .notInstalled,
                canonicalFamily: family,
                restrictedReason: restrictedReasonsByKey[key]
            ))
        }

        guard !work.isEmpty else {
            return FontPreflightReport(
                documentNames: documentNames,
                referenced: referenced.sorted(),
                installed: installed.sorted(),
                embedded: embeddedUsableNames.sorted(),
                embeddedRestricted: restrictedNames.sorted(),
                issues: [],
                acceptedIssues: []
            )
        }

        let store = FontIssueStore()
        let semaphore = DispatchSemaphore(value: 4)
        DispatchQueue.concurrentPerform(iterations: work.count) { index in
            let item = work[index]
            semaphore.wait()
            let result = makeIssue(for: item, available: available, catalog: catalog,
                                   profile: profile, localIndex: localIndex)
            semaphore.signal()
            store.set(result.issue, accepted: result.accepted, for: item.family)
        }

        var issues: [FontIssue] = []
        var accepted: [FontIssue] = []
        for item in work {
            guard let entry = store.result(for: item.family) else { continue }
            if entry.accepted { accepted.append(entry.issue) } else { issues.append(entry.issue) }
        }

        return FontPreflightReport(
            documentNames: documentNames,
            referenced: referenced.sorted(),
            installed: installed.sorted(),
            embedded: embeddedUsableNames.sorted(),
            embeddedRestricted: restrictedNames.sorted(),
            issues: issues,
            acceptedIssues: accepted
        )
    }

    /// Installs the verified original fonts (never substitutes) for the current report.
    /// Must only be called after explicit user consent; run it off the main thread.
    static func installOriginalFonts(for report: FontPreflightReport, progress: ((String) -> Void)? = nil) -> FontInstallResult {
        var result = FontInstallResult()
        for issue in report.installableIssues {
            guard let candidate = issue.installCandidate, !candidate.isEmpty else { continue }
            if result.installedFiles[candidate] != nil || result.failed[candidate] != nil || result.skipped.contains(candidate) {
                continue
            }
            progress?(candidate)
            do {
                let files = try installOriginalFamily(candidate, requiredStyles: Set(issue.missingStyles))
                if files.isEmpty {
                    result.skipped.append(candidate)
                } else {
                    result.installedFiles[candidate] = files
                }
            } catch {
                result.failed[candidate] = error.localizedDescription
            }
        }
        if !report.installableFamilies.isEmpty { refreshFontCaches() }
        return result
    }

    /// Backward-compatible name used by older callers/tests; now only installs original
    /// fonts from verified sources.
    static func installAvailableFonts(for report: FontPreflightReport, progress: ((String) -> Void)? = nil) -> FontInstallResult {
        installOriginalFonts(for: report, progress: progress)
    }

    /// Whether a family has a verified legal source. Explicit legacy availability cache
    /// values are honored; otherwise the verified source resolver is consulted.
    static func isLegallyObtainable(_ family: String) -> Bool {
        if let cached = FontCache.googleAvailability(for: family) { return cached }
        return FontSourceResolver.resolve(family: family).source != nil
    }

    private static func makeIssue(for item: FontMissingWork, available: Set<String>,
                                  catalog: FontCatalogSnapshot, profile: FontDocumentProfile,
                                  localIndex: FontLocalIndex) -> (issue: FontIssue, accepted: Bool) {
        let family = item.family
        let missingStyles = FontStyleUsage.ordered(item.missingStyles)
        let installedStyles = FontStyleUsage.ordered(item.installedStyles)

        // Strategy: evaluate the locally available alternative first. If the user already
        // accepted this exact alternative and it still meets the required styles, do not
        // perform network source discovery just to re-prompt.
        let styleRequirements = FontStyleRequirements(
            usesBold: item.missingStyles.contains(where: \.isBold),
            usesItalic: item.missingStyles.contains(where: \.isItalic)
        )
        let issueProfile = FontDocumentProfile(scripts: profile.scripts,
                                               usesBold: styleRequirements.usesBold,
                                               usesItalic: styleRequirements.usesItalic)
        let local = localSubstitute(for: family, available: available, catalog: catalog, profile: issueProfile)
        let substitute = local?.family
        let substituteAvailable = substitute.map { available.contains(normalize($0)) } ?? false
        let stored = FontCache.acceptedSubstitute(for: family)

        if let stored, let substitute, normalize(stored) == normalize(substitute), substituteAvailable {
            let cachedSource = FontCache.verifiedFontSource(for: family)
            let cachedMiss = FontCache.fontSourceMiss(for: family)
            let status: FontAvailabilityStatus
            if cachedSource != nil {
                status = .requiresInternet
            } else if cachedMiss != nil {
                status = .unavailable
            } else {
                status = .requiresInternetToVerify
            }
            var reason = "Previously approved alternative; remembered in the local font cache."
            if let cachedMiss { reason += " Source check: \(cachedMiss.reason)" }
            return (FontIssue(
                name: family,
                installCandidate: cachedSource.map { $0.family },
                candidateIsSubstitute: false,
                proposedSubstitute: substitute,
                substituteAvailable: true,
                originalIsOpenSource: cachedSource != nil,
                reason: reason,
                suggestedAlternative: substitute,
                substitutionRationale: local?.rationale,
                missingStyles: missingStyles,
                installedStyles: installedStyles,
                installationStatus: item.installationStatus,
                availabilityStatus: status,
                sourceName: cachedSource?.sourceName,
                sourceURL: cachedSource?.sourcePageURL,
                licenseName: cachedSource?.licenseName,
                licenseURL: cachedSource?.licenseURL
            ), true)
        }

        let sourceAvailability = FontSourceResolver.resolve(family: family, requiredStyles: item.missingStyles)
        let source = sourceAvailability.source
        let sourceProvidesStyles = source?.provides(item.missingStyles) ?? false
        var installCandidate: String?
        var availability = sourceAvailability.status
        let canDownloadNow = sourceAvailability.status == .availableInCache
            || (sourceAvailability.status == .requiresInternet && GoogleFontsClient.isNetworkReachable())
        if let source, sourceProvidesStyles, canDownloadNow {
            installCandidate = source.family
        } else if source != nil && !sourceProvidesStyles {
            availability = .unavailable
        }

        var reason: String
        if item.installationStatus == .partiallyInstalled {
            reason = "\(family) is installed, but the required style(s) \(FontStyleUsage.ordered(item.missingStyles).map(\.displayName).joined(separator: ", ")) are missing locally."
        } else {
            reason = "\(family) is not installed."
        }
        if let availabilityReason = sourceAvailability.reason, !availabilityReason.isEmpty {
            reason += " " + availabilityReason
        } else if installCandidate != nil {
            reason += " A verified original-font source is available; installation requires your consent."
        }
        if let restricted = item.restrictedReason {
            reason = "The document embeds \(family), but its font embedding permissions (\(restricted)) do not permit using it for this conversion. " + reason
        }

        if let source {
            let cacheNote = sourceAvailability.status == .availableInCache
                ? "All required font files are cached locally; installation works offline."
                : "An internet connection is required to download the required font files."
            if installCandidate != nil {
                reason += " " + cacheNote
            }
        }

        let issue = FontIssue(
            name: family,
            installCandidate: installCandidate,
            candidateIsSubstitute: false,
            proposedSubstitute: substitute,
            substituteAvailable: substituteAvailable,
            originalIsOpenSource: source != nil,
            reason: reason,
            suggestedAlternative: substitute,
            substitutionRationale: local?.rationale,
            missingStyles: missingStyles,
            installedStyles: installedStyles,
            installationStatus: item.installationStatus,
            availabilityStatus: availability,
            sourceName: source?.sourceName,
            sourceURL: source?.sourcePageURL,
            licenseName: source?.licenseName,
            licenseURL: source?.licenseURL
        )
        return (issue, false)
    }
}

private struct FontMissingWork: Sendable {
    let key: String
    let family: String
    let requiredStyles: Set<FontStyleUsage>
    let missingStyles: Set<FontStyleUsage>
    let installedStyles: Set<FontStyleUsage>
    let installationStatus: FontInstallationStatus
    let canonicalFamily: String
    let restrictedReason: String?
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
