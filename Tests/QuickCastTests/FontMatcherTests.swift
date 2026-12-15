import XCTest
@testable import QuickCastCore

final class FontMatcherTests: XCTestCase {
    private func face(_ family: String, style: String = "Regular", weight: Int = 400,
                      italic: Bool = false, category: FontCategory,
                      coverage: [FontScript] = [.latin], widthTrait: Double = 0,
                      averageAdvance: Double = 0.5) -> CatalogFace {
        CatalogFace(
            family: family,
            styleName: style,
            postScriptName: "\(family)-\(style)",
            category: category,
            source: .application,
            path: nil,
            weight: weight,
            widthTrait: widthTrait,
            isItalic: italic,
            isMonospace: category == .monospace,
            coverage: coverage,
            unitsPerEm: 1000,
            ascent: 0.8,
            descent: 0.2,
            capHeight: 0.7,
            xHeight: 0.5,
            averageAdvance: averageAdvance,
            glyphCount: 500
        )
    }

    private func familyFaces(_ family: String, category: FontCategory,
                             coverage: [FontScript] = [.latin], widthTrait: Double = 0,
                             weights: [Int] = [400, 700], includeItalic: Bool = true,
                             averageAdvance: Double = 0.5) -> [CatalogFace] {
        var faces: [CatalogFace] = []
        for weight in weights {
            let style = weight == 700 ? "Bold" : (weight == 600 ? "Semibold" : (weight == 400 ? "Regular" : "Weight \(weight)"))
            faces.append(face(family, style: style, weight: weight, category: category,
                              coverage: coverage, widthTrait: widthTrait, averageAdvance: averageAdvance))
            if includeItalic {
                faces.append(face(family, style: "\(style) Italic", weight: weight, italic: true,
                                  category: category, coverage: coverage, widthTrait: widthTrait,
                                  averageAdvance: averageAdvance))
            }
        }
        return faces
    }

    private func catalog(_ faces: [CatalogFace]) -> FontCatalogSnapshot {
        FontCatalogSnapshot(generatedAt: Date(timeIntervalSince1970: 0), faces: faces)
    }

    private func match(_ requested: String, faces: [CatalogFace],
                       requiredScripts: Set<FontScript> = [.latin],
                       styleRequirements: FontStyleRequirements = FontStyleRequirements()) -> FontSubstitutionMatch? {
        let catalog = catalog(faces)
        let available = Set(catalog.faces.map { FontManager.normalize($0.family) })
        return FontMatcher.bestSubstitute(
            for: requested,
            availableFamilies: available,
            catalog: catalog,
            requiredScripts: requiredScripts,
            styleRequirements: styleRequirements
        )
    }

    // MARK: - Category, coverage, style, width, weight

    func testSerifRequestPrefersSerifCandidateAndNotInter() throws {
        let faces = familyFaces("Inter", category: .sansSerif)
            + familyFaces("Test Serif", category: .serif)
            + familyFaces("Test Sans", category: .sansSerif)
        let result = try XCTUnwrap(match("Imaginary Serif", faces: faces))
        XCTAssertEqual(result.family, "Test Serif")
        XCTAssertNotEqual(result.family, "Inter")
        XCTAssertTrue(result.rationale.contains("serif"), "Rationale: \(result.rationale)")
    }

    func testMonospaceRequestPrefersMonospaceCandidate() throws {
        let faces = familyFaces("Inter", category: .sansSerif)
            + familyFaces("Test Serif", category: .serif)
            + familyFaces("Test Mono", category: .monospace)
        let result = try XCTUnwrap(match("Imaginary Code Mono", faces: faces))
        XCTAssertEqual(result.family, "Test Mono")
        XCTAssertEqual(FontMatcher.categoryHint(for: "Imaginary Code Mono"), .monospace)
    }

    func testRequiredScriptsFilterOutFontsWithoutGlyphCoverage() throws {
        let faces = familyFaces("Latin Only Sans", category: .sansSerif, coverage: [.latin])
            + familyFaces("Cyrillic Sans", category: .sansSerif, coverage: [.latin, .cyrillic])
        let result = try XCTUnwrap(match("Imaginary Sans", faces: faces, requiredScripts: [.latin, .cyrillic]))
        XCTAssertEqual(result.family, "Cyrillic Sans")
        XCTAssertTrue(result.rationale.contains("cyrillic"), "Rationale: \(result.rationale)")
    }

    func testItalicRequirementPrefersFamilyWithItalicFace() throws {
        let faces = familyFaces("No Italic Sans", category: .sansSerif, includeItalic: false)
            + familyFaces("Italic Sans", category: .sansSerif, includeItalic: true)
        let result = try XCTUnwrap(match(
            "Imaginary Sans",
            faces: faces,
            styleRequirements: FontStyleRequirements(usesBold: false, usesItalic: true)
        ))
        XCTAssertEqual(result.family, "Italic Sans")
        XCTAssertTrue(result.rationale.contains("italic"), "Rationale: \(result.rationale)")
    }

    func testNarrowNamePrefersCondensedCandidate() throws {
        let faces = familyFaces("Normal Sans", category: .sansSerif)
            + familyFaces("Narrow Sans", category: .sansSerif, widthTrait: -0.6)
        let result = try XCTUnwrap(match("Imaginary Narrow Sans", faces: faces))
        XCTAssertEqual(result.family, "Narrow Sans")
        XCTAssertTrue(result.rationale.contains("width"), "Rationale: \(result.rationale)")
    }

    func testSemiboldNamePrefersFamilyWithSemiboldWeight() throws {
        let faces = familyFaces("Bold Sans", category: .sansSerif, weights: [400, 700])
            + familyFaces("Semi Sans", category: .sansSerif, weights: [400, 600])
        let result = try XCTUnwrap(match("Imaginary Semibold Sans", faces: faces))
        XCTAssertEqual(result.family, "Semi Sans")
        XCTAssertTrue(result.rationale.contains("weight 600"), "Rationale: \(result.rationale)")
    }

    func testFallbackUsesAvailableFamilyWhenCatalogHasNoCandidates() throws {
        let catalog = FontCatalogSnapshot(generatedAt: Date(timeIntervalSince1970: 0), faces: [])
        let result = try XCTUnwrap(FontMatcher.bestSubstitute(
            for: "Totally Unknown Font",
            availableFamilies: ["helvetica neue"],
            catalog: catalog,
            requiredScripts: [.latin]
        ))
        XCTAssertEqual(result.family, "Helvetica Neue")
    }

    func testCategoryHintsForLegacyProprietaryFamilies() {
        XCTAssertEqual(FontMatcher.categoryHint(for: "Cambria"), .serif)
        XCTAssertEqual(FontMatcher.categoryHint(for: "Consolas"), .monospace)
        XCTAssertEqual(FontMatcher.categoryHint(for: "Aptos Display"), .sansSerif)
        XCTAssertEqual(FontMatcher.categoryHint(for: "Comic Sans MS"), .script)
        XCTAssertEqual(FontMatcher.categoryHint(for: "Arial Narrow"), .sansSerif)
    }

    // MARK: - Document language/style detection

    func testScriptDetectorFindsMixedScripts() {
        let scripts = FontScriptDetector.scripts(in: "Hello Привет 你好 こんにちは 한국어 مرحبا שלום नमस्ते ไทย")
        XCTAssertTrue(scripts.contains(.latin))
        XCTAssertTrue(scripts.contains(.cyrillic))
        XCTAssertTrue(scripts.contains(.han))
        XCTAssertTrue(scripts.contains(.kana))
        XCTAssertTrue(scripts.contains(.hangul))
        XCTAssertTrue(scripts.contains(.arabic))
        XCTAssertTrue(scripts.contains(.hebrew))
        XCTAssertTrue(scripts.contains(.devanagari))
        XCTAssertTrue(scripts.contains(.thai))
    }

    func testDocumentProfileDetectsBoldItalicAndScriptsFromHTML() throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("QuickCastMatcherProfile-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appendingPathComponent("styled.html")
        try "<html><body><b>Bold</b> <i>Italic</i> Привет 你好</body></html>"
            .write(to: url, atomically: true, encoding: .utf8)
        let profile = FontDocumentProfile.analyze(url: url)
        XCTAssertTrue(profile.usesBold)
        XCTAssertTrue(profile.usesItalic)
        XCTAssertTrue(profile.scripts.contains(.latin))
        XCTAssertTrue(profile.scripts.contains(.cyrillic))
        XCTAssertTrue(profile.scripts.contains(.han))
    }
}
