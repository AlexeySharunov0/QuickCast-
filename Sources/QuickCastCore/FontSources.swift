import Foundation
import CryptoKit

public struct FontSourceFace: Codable, Sendable, Hashable {
    public let url: URL
    public let weight: Int
    public let style: String
    public let subset: String?

    public init(url: URL, weight: Int, style: String, subset: String? = nil) {
        self.url = url
        self.weight = weight
        self.style = style
        self.subset = subset
    }

    public var styleUsage: FontStyleUsage {
        let italic = style.lowercased().contains("italic")
        return FontStyleUsage(weight: weight, isItalic: italic, styleName: "")
    }
}

public struct VerifiedFontSource: Codable, Sendable, Equatable {
    public let family: String
    public let sourceName: String
    public let sourcePageURL: URL
    public let licenseName: String
    public let licenseURL: URL?
    public let faces: [FontSourceFace]
    public let verifiedAt: Date

    public init(family: String, sourceName: String, sourcePageURL: URL, licenseName: String,
                licenseURL: URL?, faces: [FontSourceFace], verifiedAt: Date = Date()) {
        self.family = family
        self.sourceName = sourceName
        self.sourcePageURL = sourcePageURL
        self.licenseName = licenseName
        self.licenseURL = licenseURL
        self.faces = faces
        self.verifiedAt = verifiedAt
    }

    public var styleSet: Set<FontStyleUsage> {
        Set(faces.map(\.styleUsage))
    }

    public func provides(_ styles: Set<FontStyleUsage>) -> Bool {
        styles.isSubset(of: styleSet)
    }
}

public enum FontAvailabilityStatus: String, Codable, Sendable {
    case availableLocally
    case availableInCache
    case requiresInternet
    case requiresInternetToVerify
    case unavailable

    public var displayName: String {
        switch self {
        case .availableLocally: return "Available locally"
        case .availableInCache: return "Available in local cache"
        case .requiresInternet: return "Available from verified source — internet required"
        case .requiresInternetToVerify: return "Needs internet to verify availability"
        case .unavailable: return "Not available from verified sources"
        }
    }
}

public struct FontFamilyAvailability: Sendable {
    public let status: FontAvailabilityStatus
    public let source: VerifiedFontSource?
    public let cachedFaceCount: Int
    public let reason: String?

    public init(status: FontAvailabilityStatus, source: VerifiedFontSource?, cachedFaceCount: Int, reason: String?) {
        self.status = status
        self.source = source
        self.cachedFaceCount = cachedFaceCount
        self.reason = reason
    }

    public var isVerified: Bool { source != nil }
    public var isInstallableSource: Bool {
        guard let source else { return false }
        return status == .requiresInternet || status == .availableInCache
            ? !source.faces.isEmpty
            : false
    }
}

public struct FontSourceMiss: Codable, Sendable {
    public let date: Date
    public let reason: String

    public init(date: Date = Date(), reason: String) {
        self.date = date
        self.reason = reason
    }
}

/// Resolves missing families through verified, legally redistributable sources:
/// Google Fonts (the official google/fonts repository + Google Fonts CSS/TTF CDN) and
/// Fontsource (the official Fontsource API + its jsDelivr TTF CDN). Metadata (source,
/// license, weights/styles and face URLs) is persisted so repeat lookups and offline
/// installation/classification work without network access.
public enum FontSourceResolver {

    public struct LicenseInfo: Sendable {
        public let name: String
        public let url: URL?
        public let permitted: Bool
    }

    public static var downloadCacheDirectory: URL {
        FontCache.storageDirectory.appendingPathComponent("Downloads", isDirectory: true)
    }

    // MARK: - License

    public static func licenseInfo(for raw: String) -> LicenseInfo {
        let lower = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if lower.hasPrefix("ofl") || lower.contains("open font license") {
            return LicenseInfo(name: "SIL Open Font License 1.1",
                               url: URL(string: "https://openfontlicense.org/open-font-license-official-text/"),
                               permitted: true)
        }
        if lower.hasPrefix("apache") {
            return LicenseInfo(name: "Apache License 2.0",
                               url: URL(string: "https://www.apache.org/licenses/LICENSE-2.0"),
                               permitted: true)
        }
        if lower.hasPrefix("ufl") || lower.contains("ubuntu font licen") {
            return LicenseInfo(name: "Ubuntu Font License 1.0",
                               url: URL(string: "https://ubuntu.com/legal/font-licence"),
                               permitted: true)
        }
        if lower.contains("gpl") || lower.contains("general public license") {
            return LicenseInfo(name: raw.isEmpty ? "GNU General Public License" : raw,
                               url: URL(string: "https://www.gnu.org/licenses/"),
                               permitted: false)
        }
        return LicenseInfo(name: raw.isEmpty ? "Unknown license" : raw, url: nil, permitted: false)
    }

    // MARK: - Resolution

    public static func resolve(family: String, requiredStyles: Set<FontStyleUsage> = []) -> FontFamilyAvailability {
        let key = FontManager.normalize(family)
        if let cached = FontCache.verifiedFontSource(for: family) {
            return availability(for: cached, requiredStyles: requiredStyles)
        }
        if let miss = FontCache.fontSourceMiss(for: family) {
            return FontFamilyAvailability(status: .unavailable, source: nil, cachedFaceCount: 0, reason: miss.reason)
        }
        guard GoogleFontsClient.isNetworkReachable() else {
            return FontFamilyAvailability(
                status: .requiresInternetToVerify,
                source: nil,
                cachedFaceCount: 0,
                reason: "No cached font metadata for '\(family)'. An internet connection is needed to verify availability and distribution rights; the font is not automatically considered unavailable."
            )
        }

        var networkError = false
        var licenseReasons: [String] = []

        let google = lookupGoogle(family: family)
        switch google {
        case .found(let source):
            FontCache.setVerifiedFontSource(source)
            return availability(for: source, requiredStyles: requiredStyles)
        case .networkError:
            networkError = true
        case .licenseNotPermitted(let reason):
            licenseReasons.append(reason)
        case .notFound:
            break
        }

        let fontsource = lookupFontsource(family: family)
        switch fontsource {
        case .found(let source):
            FontCache.setVerifiedFontSource(source)
            return availability(for: source, requiredStyles: requiredStyles)
        case .networkError:
            networkError = true
        case .licenseNotPermitted(let reason):
            licenseReasons.append(reason)
        case .notFound:
            break
        }

        if networkError {
            return FontFamilyAvailability(
                status: .requiresInternetToVerify,
                source: nil,
                cachedFaceCount: 0,
                reason: "Could not reach the verified font sources to verify '\(family)'. Check the internet connection and try again."
            )
        }
        let reason: String
        if !licenseReasons.isEmpty {
            reason = licenseReasons.joined(separator: " ") + " Automatic installation requires a verified open-source license (OFL, Apache or UFL)."
        } else {
            reason = "No verified redistributable source for '\(family)' was found on Google Fonts or Fontsource. The original is likely proprietary and is never downloaded from unofficial sources."
        }
        FontCache.recordFontSourceMiss(family: key, reason: reason)
        return FontFamilyAvailability(status: .unavailable, source: nil, cachedFaceCount: 0, reason: reason)
    }

    private static func availability(for source: VerifiedFontSource, requiredStyles: Set<FontStyleUsage>) -> FontFamilyAvailability {
        let faces = source.faces
        let requiredFaces = requiredStyles.isEmpty ? faces : faces.filter { requiredStyles.contains($0.styleUsage) }
        let cachedCount = faces.filter { isFaceCached(source.family, $0) }.count
        if !requiredStyles.isEmpty && !source.provides(requiredStyles) {
            return FontFamilyAvailability(
                status: .requiresInternet,
                source: source,
                cachedFaceCount: cachedCount,
                reason: "The verified source for '\(source.family)' does not contain the missing styles (\(FontStyleUsage.ordered(requiredStyles).map(\.displayName).joined(separator: ", ")))."
            )
        }
        let allCached = requiredStyles.isEmpty
            ? faces.allSatisfy { isFaceCached(source.family, $0) }
            : requiredFaces.allSatisfy { isFaceCached(source.family, $0) }
        if allCached {
            return FontFamilyAvailability(status: .availableInCache, source: source, cachedFaceCount: cachedCount,
                                          reason: "Verified metadata and font files are cached locally; installation works offline.")
        }
        let missingCount = requiredStyles.isEmpty ? faces.count - cachedCount : requiredFaces.count - requiredFaces.filter { isFaceCached(source.family, $0) }.count
        return FontFamilyAvailability(status: .requiresInternet, source: source, cachedFaceCount: cachedCount,
                                      reason: "Verified source and license are cached; an internet connection is required to download \(missingCount) style face(s).")
    }

    // MARK: - Cache files

    static func cacheFileURL(for family: String, face: FontSourceFace) -> URL {
        let slug = family.lowercased().unicodeScalars.filter { CharacterSet.alphanumerics.contains($0) }.map(String.init).joined()
        let digest = SHA256.hash(data: Data(face.url.absoluteString.utf8)).map { String(format: "%02x", $0) }.joined()
        return downloadCacheDirectory.appendingPathComponent(slug.isEmpty ? "font" : slug, isDirectory: true)
            .appendingPathComponent(digest + ".ttf")
    }

    public static func isFaceCached(_ family: String, _ face: FontSourceFace) -> Bool {
        FileManager.default.fileExists(atPath: cacheFileURL(for: family, face: face).path)
    }

    public static func cachedFaceData(family: String, face: FontSourceFace) -> Data? {
        let url = cacheFileURL(for: family, face: face)
        guard let data = try? Data(contentsOf: url), FontManager.isValidFontData(data) else { return nil }
        return data
    }

    /// Returns validated font data, using the persistent cache first and downloading
    /// (then caching) only when necessary. Network failures surface as clear errors.
    public static func downloadFace(family: String, face: FontSourceFace) throws -> Data {
        if let cached = cachedFaceData(family: family, face: face) { return cached }
        guard GoogleFontsClient.isNetworkReachable() else {
            throw ProcessingError.failed("\(family) needs an internet connection to download its verified font files.")
        }
        let temp = FileManager.default.temporaryDirectory
            .appendingPathComponent("QuickCast-FontDownload-\(UUID().uuidString).tmp")
        defer { try? FileManager.default.removeItem(at: temp) }
        let result = try FFmpegSupport.run(URL(fileURLWithPath: "/usr/bin/curl"), arguments: [
            "-sS", "-L", "--fail", "--max-time", "120", "-o", temp.path, face.url.absoluteString,
        ])
        guard result.status == 0, let data = try? Data(contentsOf: temp) else {
            throw ProcessingError.failed("Could not download '\(family)' from its verified source. Check the internet connection and try again.")
        }
        guard FontManager.isValidFontData(data) else {
            throw ProcessingError.failed("The downloaded file for '\(family)' is not a valid font. It was discarded.")
        }
        let destination = cacheFileURL(for: family, face: face)
        do {
            try FileManager.default.createDirectory(at: destination.deletingLastPathComponent(), withIntermediateDirectories: true)
            try data.write(to: destination, options: .atomic)
            try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: destination.path)
        } catch {
            // A cache write failure should still allow installation from the validated data.
        }
        return data
    }

    // MARK: - Source lookups

    private enum SourceLookup {
        case found(VerifiedFontSource)
        case notFound
        case networkError
        case licenseNotPermitted(String)
    }

    private enum HTTPResult {
        case response(Int, Data)
        case networkError
    }

    private static func httpGet(_ url: URL, maxTime: Int = 12) -> HTTPResult {
        let temp = FileManager.default.temporaryDirectory
            .appendingPathComponent("QuickCast-FontSource-\(UUID().uuidString).tmp")
        defer { try? FileManager.default.removeItem(at: temp) }
        guard let result = try? FFmpegSupport.run(URL(fileURLWithPath: "/usr/bin/curl"), arguments: [
            "-sS", "-L", "--max-time", "\(maxTime)", "-o", temp.path, "-w", "%{http_code}", url.absoluteString,
        ]) else { return .networkError }
        let code = Int(result.stdoutText.trimmingCharacters(in: .whitespacesAndNewlines)) ?? 0
        guard result.status == 0 else { return .networkError }
        let data = (try? Data(contentsOf: temp)) ?? Data()
        return .response(code, data)
    }

    private static func lookupGoogle(family: String) -> SourceLookup {
        let slug = family.lowercased().filter { $0.isLetter || $0.isNumber }
        guard !slug.isEmpty else { return .notFound }
        var networkError = false
        var licenseReason: String?
        for directory in ["ofl", "apache", "ufl"] {
            guard let url = URL(string: "https://raw.githubusercontent.com/google/fonts/main/\(directory)/\(slug)/METADATA.pb") else { continue }
            switch httpGet(url) {
            case .networkError:
                networkError = true
            case .response(let code, let data):
                if code == 404 { continue }
                guard (200..<300).contains(code), let text = String(data: data, encoding: .utf8) else {
                    networkError = true
                    continue
                }
                let licenseRaw = firstMatch(#"license:\s*"([^"]*)""#, in: text) ?? ""
                let license = licenseInfo(for: licenseRaw)
                guard license.permitted else {
                    licenseReason = "Google Fonts lists '\(license.name)' for '\(family)', which is not an accepted automatic-install license."
                    continue
                }
                let faces = GoogleFontsClient.faces(for: family).map {
                    FontSourceFace(url: $0.url, weight: $0.weight, style: $0.style)
                }
                guard !faces.isEmpty else {
                    networkError = true
                    continue
                }
                let safe = family.replacingOccurrences(of: " ", with: "+")
                    .addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? family
                let sourceURL = URL(string: "https://fonts.google.com/specimen/\(safe)")
                    ?? URL(string: "https://fonts.google.com/")!
                return .found(VerifiedFontSource(
                    family: family,
                    sourceName: "Google Fonts",
                    sourcePageURL: sourceURL,
                    licenseName: license.name,
                    licenseURL: license.url,
                    faces: faces
                ))
            }
        }
        if networkError { return .networkError }
        if let licenseReason { return .licenseNotPermitted(licenseReason) }
        return .notFound
    }

    private static func lookupFontsource(family: String) -> SourceLookup {
        var components = URLComponents(string: "https://api.fontsource.org/v1/fonts")
        components?.queryItems = [URLQueryItem(name: "family", value: family)]
        guard let url = components?.url else { return .notFound }
        switch httpGet(url) {
        case .networkError:
            return .networkError
        case .response(let code, let data):
            guard code == 200 else {
                if code == 404 { return .notFound }
                return .networkError
            }
            guard let rows = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]] else { return .networkError }
            guard let object = rows.first(where: { ($0["family"] as? String)?.caseInsensitiveCompare(family) == .orderedSame }) else {
                return .notFound
            }
            let licenseRaw = object["license"] as? String ?? ""
            let license = licenseInfo(for: licenseRaw)
            guard license.permitted else {
                return .licenseNotPermitted("Fontsource lists '\(license.name)' for '\(family)', which is not an accepted automatic-install license.")
            }
            let id = object["id"] as? String ?? family.lowercased().replacingOccurrences(of: " ", with: "-")
            // The list endpoint omits variant URLs for some non-Google families. The
            // official font-id endpoint always carries them; fetch it only when needed.
            var detail = object
            if (object["variants"] as? [String: Any])?.isEmpty ?? true {
                switch httpGet(URL(string: "https://api.fontsource.org/v1/fonts/\(id)")!) {
                case .response(let detailCode, let detailData):
                    if detailCode == 200, let detailObject = try? JSONSerialization.jsonObject(with: detailData) as? [String: Any] {
                        detail = detailObject
                    }
                case .networkError:
                    return .networkError
                }
            }
            let defSubset = detail["defSubset"] as? String ?? object["defSubset"] as? String
            let weights = (detail["weights"] as? [Int]) ?? (detail["variants"] as? [String: Any] ?? [:]).keys.compactMap(Int.init).sorted()
            let styles = (detail["styles"] as? [String]) ?? ["normal"]
            guard let variants = detail["variants"] as? [String: Any] else { return .notFound }
            var faces: [FontSourceFace] = []
            for weight in weights.sorted() {
                guard let weightData = variants[String(weight)] as? [String: Any] else { continue }
                for style in styles {
                    guard let styleData = weightData[style] as? [String: Any], !styleData.isEmpty else { continue }
                    let preferred = defSubset.flatMap { styleData[$0] != nil ? $0 : nil }
                        ?? (styleData["latin"] != nil ? "latin" : nil)
                        ?? styleData.keys.sorted().first
                    guard let subset = preferred,
                          let leaf = styleData[subset] as? [String: Any],
                          let urlObject = leaf["url"] as? [String: Any],
                          let ttf = urlObject["ttf"] as? String,
                          let faceURL = URL(string: ttf) else { continue }
                    faces.append(FontSourceFace(url: faceURL, weight: weight, style: style, subset: subset))
                }
            }
            guard !faces.isEmpty else { return .notFound }
            let sourceURL = URL(string: "https://fontsource.org/fonts/\(id)") ?? URL(string: "https://fontsource.org/")!
            return .found(VerifiedFontSource(
                family: family,
                sourceName: "Fontsource",
                sourcePageURL: sourceURL,
                licenseName: license.name,
                licenseURL: license.url,
                faces: faces
            ))
        }
    }

    private static func firstMatch(_ pattern: String, in text: String) -> String? {
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return nil }
        let ns = text as NSString
        guard let match = regex.firstMatch(in: text, range: NSRange(location: 0, length: ns.length)), match.numberOfRanges > 1 else { return nil }
        return ns.substring(with: match.range(at: 1))
    }
}
