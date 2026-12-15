import Foundation

public struct QuickCastFontInstallation: Codable, Sendable, Identifiable, Equatable {
    public let family: String
    /// File names inside `~/Library/Fonts` that QuickCast installed. Only these files
    /// are ever removed by rollback; system/user fonts are never touched.
    public let files: [String]
    public let sourceName: String?
    public let licenseName: String?
    public let installedAt: Date

    public var id: String { family.lowercased() }

    public init(family: String, files: [String], sourceName: String?, licenseName: String?,
                installedAt: Date = Date()) {
        self.family = family
        self.files = files
        self.sourceName = sourceName
        self.licenseName = licenseName
        self.installedAt = installedAt
    }
}

public struct FontCacheSummary: Sendable {
    public let faceCount: Int
    public let familyCount: Int
    public let catalogUpdatedAt: Date?
    public let acceptedSubstitutionCount: Int
    public let downloadedFamilyCount: Int
}

/// Persistent font state shared by the discovery, matching and conversion code:
/// - the local font catalog snapshot,
/// - cached Google Fonts availability results,
/// - accepted substitution decisions,
/// - fonts downloaded by QuickCast.
///
/// Everything is stored as JSON under Application Support so offline conversions and
/// repeated launches do not depend on network access.
public enum FontCache {
    private struct StateFile: Codable {
        var version: Int = 1
        var updatedAt: Date = Date()
        var catalog: FontCatalogSnapshot? = nil
        var googleAvailability: [String: Bool] = [:]
        var acceptedSubstitutions: [String: String] = [:]
        var downloadedFamilies: [String] = []
        var verifiedFontSources: [String: VerifiedFontSource] = [:]
        var fontSourceMisses: [String: FontSourceMiss] = [:]
        var quickCastInstallations: [String: QuickCastFontInstallation] = [:]

        init() {}

        init(from decoder: Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            version = try container.decodeIfPresent(Int.self, forKey: .version) ?? 1
            updatedAt = try container.decodeIfPresent(Date.self, forKey: .updatedAt) ?? Date()
            catalog = try container.decodeIfPresent(FontCatalogSnapshot.self, forKey: .catalog)
            googleAvailability = try container.decodeIfPresent([String: Bool].self, forKey: .googleAvailability) ?? [:]
            acceptedSubstitutions = try container.decodeIfPresent([String: String].self, forKey: .acceptedSubstitutions) ?? [:]
            downloadedFamilies = try container.decodeIfPresent([String].self, forKey: .downloadedFamilies) ?? []
            verifiedFontSources = try container.decodeIfPresent([String: VerifiedFontSource].self, forKey: .verifiedFontSources) ?? [:]
            fontSourceMisses = try container.decodeIfPresent([String: FontSourceMiss].self, forKey: .fontSourceMisses) ?? [:]
            quickCastInstallations = try container.decodeIfPresent([String: QuickCastFontInstallation].self, forKey: .quickCastInstallations) ?? [:]
        }
    }

    private static let lock = NSLock()
    private static var state: StateFile?
    private static var loaded = false
    private static var directoryOverride: URL?

    public static var storageDirectory: URL {
        if let directoryOverride { return directoryOverride }
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support")
        return base.appendingPathComponent("QuickCast/Fonts", isDirectory: true)
    }

    public static var cacheFileURL: URL {
        storageDirectory.appendingPathComponent("cache.json")
    }

    // MARK: - Keys

    private static func key(_ value: String) -> String {
        value.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }

    // MARK: - Persistence

    private static func loadLocked() {
        guard !loaded else { return }
        loaded = true
        guard let data = try? Data(contentsOf: cacheFileURL) else {
            state = StateFile()
            return
        }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        state = (try? decoder.decode(StateFile.self, from: data)) ?? StateFile()
    }

    private static func saveLocked() {
        guard var current = state else { return }
        current.updatedAt = Date()
        state = current
        do {
            try FileManager.default.createDirectory(at: storageDirectory, withIntermediateDirectories: true)
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            encoder.dateEncodingStrategy = .iso8601
            try encoder.encode(current).write(to: cacheFileURL, options: .atomic)
        } catch {
            // A cache failure must never block conversion.
        }
    }

    private static func mutate(_ body: (inout StateFile) -> Void) {
        lock.lock()
        loadLocked()
        body(&state!)
        saveLocked()
        lock.unlock()
    }

    // MARK: - Catalog

    public static func catalogSnapshot() -> FontCatalogSnapshot? {
        lock.lock()
        defer { lock.unlock() }
        loadLocked()
        return state?.catalog
    }

    public static func saveCatalog(_ snapshot: FontCatalogSnapshot) {
        mutate { $0.catalog = snapshot }
    }

    public static func clearCatalog() {
        mutate { $0.catalog = nil }
    }

    // MARK: - Google Fonts availability

    public static func googleAvailability(for family: String) -> Bool? {
        lock.lock()
        defer { lock.unlock() }
        loadLocked()
        return state?.googleAvailability[key(family)]
    }

    public static func setGoogleAvailability(_ available: Bool, for family: String) {
        mutate { $0.googleAvailability[key(family)] = available }
    }

    public static func clearGoogleAvailability() {
        mutate { $0.googleAvailability = [:] }
    }

    // MARK: - Accepted substitutions

    public static func acceptedSubstitute(for requested: String) -> String? {
        lock.lock()
        defer { lock.unlock() }
        loadLocked()
        return state?.acceptedSubstitutions[key(requested)]
    }

    public static func rememberAcceptedSubstitute(requested: String, substitute: String) {
        mutate { $0.acceptedSubstitutions[key(requested)] = substitute }
    }

    public static func clearAcceptedSubstitutions() {
        mutate { $0.acceptedSubstitutions = [:] }
    }

    public static var acceptedSubstitutionCount: Int {
        lock.lock()
        defer { lock.unlock() }
        loadLocked()
        return state?.acceptedSubstitutions.count ?? 0
    }

    // MARK: - Downloaded fonts

    public static func rememberDownloadedFamily(_ family: String) {
        mutate { state in
            let normalized = key(family)
            guard !state.downloadedFamilies.contains(where: { key($0) == normalized }) else { return }
            state.downloadedFamilies.append(family)
        }
    }

    public static func downloadedFamilies() -> Set<String> {
        lock.lock()
        defer { lock.unlock() }
        loadLocked()
        return Set((state?.downloadedFamilies ?? []).map(key))
    }

    // MARK: - Verified font sources

    public static func verifiedFontSource(for family: String) -> VerifiedFontSource? {
        lock.lock()
        defer { lock.unlock() }
        loadLocked()
        return state?.verifiedFontSources[key(family)]
    }

    public static func setVerifiedFontSource(_ source: VerifiedFontSource) {
        mutate { $0.verifiedFontSources[key(source.family)] = source }
    }

    public static func clearVerifiedFontSources() {
        mutate { $0.verifiedFontSources = [:] }
    }

    public static func fontSourceMiss(for family: String) -> FontSourceMiss? {
        lock.lock()
        defer { lock.unlock() }
        loadLocked()
        return state?.fontSourceMisses[key(family)]
    }

    public static func recordFontSourceMiss(family: String, reason: String) {
        mutate { $0.fontSourceMisses[key(family)] = FontSourceMiss(reason: reason) }
    }

    public static func clearFontSourceMisses() {
        mutate { $0.fontSourceMisses = [:] }
    }

    // MARK: - QuickCast-installed fonts (rollback)

    public static func quickCastInstallations() -> [QuickCastFontInstallation] {
        lock.lock()
        defer { lock.unlock() }
        loadLocked()
        let values = state?.quickCastInstallations.values.map { $0 } ?? []
        return values.sorted { $0.family.localizedCaseInsensitiveCompare($1.family) == .orderedAscending }
    }

    public static func quickCastInstallation(for family: String) -> QuickCastFontInstallation? {
        lock.lock()
        defer { lock.unlock() }
        loadLocked()
        return state?.quickCastInstallations[key(family)]
    }

    public static func recordQuickCastInstallation(_ installation: QuickCastFontInstallation) {
        mutate { $0.quickCastInstallations[key(installation.family)] = installation }
    }

    public static func removeQuickCastInstallation(family: String) {
        mutate { $0.quickCastInstallations.removeValue(forKey: key(family)) }
    }

    // MARK: - Summary / testing

    public static var summary: FontCacheSummary {
        lock.lock()
        defer { lock.unlock() }
        loadLocked()
        let catalog = state?.catalog
        let families = Set((catalog?.faces ?? []).map { $0.family.lowercased() })
        return FontCacheSummary(
            faceCount: catalog?.faces.count ?? 0,
            familyCount: families.count,
            catalogUpdatedAt: catalog?.generatedAt,
            acceptedSubstitutionCount: state?.acceptedSubstitutions.count ?? 0,
            downloadedFamilyCount: state?.downloadedFamilies.count ?? 0
        )
    }

    public static func resetAll() {
        mutate { $0 = StateFile() }
    }

    /// Used by tests to isolate all persistent state.
    static func configureForTesting(directory: URL?) {
        lock.lock()
        directoryOverride = directory
        loaded = false
        state = nil
        lock.unlock()
    }

    static func reload() {
        lock.lock()
        loaded = false
        state = nil
        lock.unlock()
    }
}
