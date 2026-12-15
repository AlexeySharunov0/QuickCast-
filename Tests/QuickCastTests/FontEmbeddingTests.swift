import XCTest
import CoreText
@testable import QuickCastCore

final class FontEmbeddingTests: XCTestCase {
    private var tempDir: URL!

    override func setUpWithError() throws {
        tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("QuickCastFontEmbeddingTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        FontCache.configureForTesting(directory: tempDir.appendingPathComponent("Fonts", isDirectory: true))
        FontCatalog.invalidate()
        FontManager.invalidateAvailableFamiliesCache()
        GoogleFontsClient.clearCaches()
        GoogleFontsClient.networkReachableOverride = nil
    }

    override func tearDownWithError() throws {
        GoogleFontsClient.networkReachableOverride = nil
        GoogleFontsClient.clearCaches()
        FontCache.configureForTesting(directory: nil)
        FontCatalog.invalidate()
        FontManager.invalidateAvailableFamiliesCache()
        try? FileManager.default.removeItem(at: tempDir)
    }

    private var fixturesDir: URL {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("Fixtures", isDirectory: true)
    }

    private func fixtureCopy(_ name: String) throws -> URL {
        let source = fixturesDir.appendingPathComponent(name)
        guard FileManager.default.fileExists(atPath: source.path) else { throw XCTSkip("Missing fixture \(name)") }
        let destination = tempDir.appendingPathComponent(name)
        try FileManager.default.copyItem(at: source, to: destination)
        return destination
    }

    private var carlitoURL: URL {
        URL(fileURLWithPath: "/Applications/LibreOffice.app/Contents/Resources/fonts/truetype/Carlito-Regular.ttf")
    }

    private func networkAvailable() -> Bool {
        let result = try? FFmpegSupport.run(URL(fileURLWithPath: "/usr/bin/curl"), arguments: [
            "-sI", "--max-time", "8", "https://fonts.googleapis.com/css2?family=Inter",
        ])
        return result?.status == 0
    }

    // MARK: - Binary helpers

    private func patchFsType(_ data: Data, to fsType: UInt16) -> Data {
        var bytes = [UInt8](data)
        guard bytes.count >= 12 else { return data }
        let magic = String(bytes: bytes[0..<4], encoding: .ascii) ?? ""
        guard magic == "OTTO" || magic == "true" || (bytes[0] == 0 && bytes[1] == 1 && bytes[2] == 0 && bytes[3] == 0) else { return data }
        let numTables = (Int(bytes[4]) << 8) | Int(bytes[5])
        guard numTables > 0, bytes.count >= 12 + numTables * 16 else { return data }
        for index in 0..<numTables {
            let record = 12 + index * 16
            let tag = String(bytes: bytes[record..<(record + 4)], encoding: .ascii) ?? ""
            guard tag == "OS/2" else { continue }
            let offset = (Int(bytes[record + 8]) << 24) | (Int(bytes[record + 9]) << 16)
                | (Int(bytes[record + 10]) << 8) | Int(bytes[record + 11])
            guard offset > 0, offset + 10 <= bytes.count else { return data }
            bytes[offset + 8] = UInt8((fsType >> 8) & 0xFF)
            bytes[offset + 9] = UInt8(fsType & 0xFF)
            return Data(bytes)
        }
        return data
    }

    private func obfuscate(_ data: Data, fontKey: String) -> Data {
        let hex = fontKey.replacingOccurrences(of: "{", with: "")
            .replacingOccurrences(of: "}", with: "")
            .replacingOccurrences(of: "-", with: "")
        guard hex.count == 32 else { return data }
        var key: [UInt8] = []
        var index = hex.startIndex
        while index < hex.endIndex {
            let next = hex.index(index, offsetBy: 2)
            guard let byte = UInt8(hex[index..<next], radix: 16) else { return data }
            key.append(byte)
            index = next
        }
        var output = data
        for i in 0..<min(32, output.count) {
            output[i] ^= key[15 - (i % 16)]
        }
        return output
    }

    private func eot(_ fontData: Data, flags: UInt32 = 0) throws -> Data {
        var header = Data(count: 16)
        var payload = Data(fontData)
        if (flags & 0x10000000) != 0 {
            payload = Data(payload.map { $0 ^ 0x50 })
        }
        let total = UInt32(16 + payload.count)
        header.replaceSubrange(0..<4, with: littleEndian(total))
        header.replaceSubrange(4..<8, with: littleEndian(UInt32(payload.count)))
        header.replaceSubrange(12..<16, with: littleEndian(flags))
        return header + payload
    }

    private func littleEndian(_ value: UInt32) -> Data {
        Data([UInt8(value & 0xFF), UInt8((value >> 8) & 0xFF), UInt8((value >> 16) & 0xFF), UInt8((value >> 24) & 0xFF)])
    }

    private func zipDirectory(_ directory: URL, to output: URL) throws {
        try? FileManager.default.removeItem(at: output)
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/zip")
        process.arguments = ["-X", "-r", output.path, "."]
        process.currentDirectoryURL = directory
        try process.run()
        process.waitUntilExit()
        XCTAssertEqual(process.terminationStatus, 0)
    }

    // MARK: - Fixture builders

    private func makePlainDOCX(family: String) throws -> URL {
        let directory = tempDir.appendingPathComponent("plain-docx-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory.appendingPathComponent("_rels"), withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: directory.appendingPathComponent("word"), withIntermediateDirectories: true)
        let contentTypes = """
        <?xml version="1.0" encoding="UTF-8" standalone="yes"?>
        <Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">
        <Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/>
        <Default Extension="xml" ContentType="application/xml"/>
        <Override PartName="/word/document.xml" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.document.main+xml"/>
        </Types>
        """
        let rels = """
        <?xml version="1.0" encoding="UTF-8" standalone="yes"?>
        <Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">
        <Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="word/document.xml"/>
        </Relationships>
        """
        let document = """
        <?xml version="1.0" encoding="UTF-8" standalone="yes"?>
        <w:document xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main">
        <w:body><w:p><w:r><w:rPr><w:rFonts w:ascii="\(family)" w:hAnsi="\(family)"/></w:rPr><w:t>Unembedded font reference</w:t></w:r></w:p></w:body>
        </w:document>
        """
        try contentTypes.write(to: directory.appendingPathComponent("[Content_Types].xml"), atomically: true, encoding: .utf8)
        try rels.write(to: directory.appendingPathComponent("_rels/.rels"), atomically: true, encoding: .utf8)
        try document.write(to: directory.appendingPathComponent("word/document.xml"), atomically: true, encoding: .utf8)
        let output = tempDir.appendingPathComponent("plain-\(UUID().uuidString).docx")
        try zipDirectory(directory, to: output)
        return output
    }

    private func makeEmbeddedDOCX(fontData: Data, family: String, fontKey: String) throws -> URL {
        let directory = tempDir.appendingPathComponent("embedded-docx-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory.appendingPathComponent("_rels"), withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: directory.appendingPathComponent("word/fonts"), withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: directory.appendingPathComponent("word/_rels"), withIntermediateDirectories: true)

        let contentTypes = """
        <?xml version="1.0" encoding="UTF-8" standalone="yes"?>
        <Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">
        <Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/>
        <Default Extension="xml" ContentType="application/xml"/>
        <Default Extension="odttf" ContentType="application/vnd.openxmlformats-officedocument.obfuscatedFont"/>
        <Override PartName="/word/document.xml" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.document.main+xml"/>
        <Override PartName="/word/fontTable.xml" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.fontTable+xml"/>
        </Types>
        """
        let packageRels = """
        <?xml version="1.0" encoding="UTF-8" standalone="yes"?>
        <Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">
        <Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="word/document.xml"/>
        </Relationships>
        """
        let document = """
        <?xml version="1.0" encoding="UTF-8" standalone="yes"?>
        <w:document xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main">
        <w:body><w:p><w:r><w:rPr><w:rFonts w:ascii="\(family)" w:hAnsi="\(family)"/></w:rPr><w:t>Embedded restricted font rendering</w:t></w:r></w:p></w:body>
        </w:document>
        """
        let documentRels = """
        <?xml version="1.0" encoding="UTF-8" standalone="yes"?>
        <Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">
        <Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/fontTable" Target="fontTable.xml"/>
        </Relationships>
        """
        let fontTable = """
        <?xml version="1.0" encoding="UTF-8" standalone="yes"?>
        <w:fonts xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main" xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships">
        <w:font w:name="\(family)"><w:fontKey w:val="{\(fontKey)}"/><w:embedRegular r:id="rId1"/></w:font>
        </w:fonts>
        """
        let fontTableRels = """
        <?xml version="1.0" encoding="UTF-8" standalone="yes"?>
        <Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">
        <Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/font" Target="fonts/font1.odttf"/>
        </Relationships>
        """
        try contentTypes.write(to: directory.appendingPathComponent("[Content_Types].xml"), atomically: true, encoding: .utf8)
        try packageRels.write(to: directory.appendingPathComponent("_rels/.rels"), atomically: true, encoding: .utf8)
        try document.write(to: directory.appendingPathComponent("word/document.xml"), atomically: true, encoding: .utf8)
        try documentRels.write(to: directory.appendingPathComponent("word/_rels/document.xml.rels"), atomically: true, encoding: .utf8)
        try fontTable.write(to: directory.appendingPathComponent("word/fontTable.xml"), atomically: true, encoding: .utf8)
        try fontTableRels.write(to: directory.appendingPathComponent("word/_rels/fontTable.xml.rels"), atomically: true, encoding: .utf8)
        try obfuscate(fontData, fontKey: fontKey).write(to: directory.appendingPathComponent("word/fonts/font1.odttf"))

        let output = tempDir.appendingPathComponent("embedded-\(UUID().uuidString).docx")
        try zipDirectory(directory, to: output)
        return output
    }

    private func xmlEscape(_ value: String) -> String {
        value.replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
            .replacingOccurrences(of: "\"", with: "&quot;")
    }

    private func makeEmbeddedPPTX(typeface: String, eotData: Data, updateThemeFont: Bool = true) throws -> URL {
        let fixture = try fixtureCopy("rich_slides.pptx")
        let directory = tempDir.appendingPathComponent("pptx-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let unzip = Process()
        unzip.executableURL = URL(fileURLWithPath: "/usr/bin/unzip")
        unzip.arguments = ["-q", "-o", fixture.path, "-d", directory.path]
        try unzip.run()
        unzip.waitUntilExit()
        XCTAssertEqual(unzip.terminationStatus, 0)

        let escaped = xmlEscape(typeface)
        let presentationURL = directory.appendingPathComponent("ppt/presentation.xml")
        var presentation = try String(contentsOf: presentationURL, encoding: .utf8)
        let embedded = "<p:embeddedFontLst><p:embeddedFont><p:font typeface=\"\(escaped)\"/><p:regular r:id=\"rIdFont1\"/></p:embeddedFont></p:embeddedFontLst>"
        presentation = presentation.replacingOccurrences(of: "</p:presentation>", with: embedded + "</p:presentation>")
        try presentation.write(to: presentationURL, atomically: true, encoding: .utf8)

        let relsURL = directory.appendingPathComponent("ppt/_rels/presentation.xml.rels")
        var rels = try String(contentsOf: relsURL, encoding: .utf8)
        rels = rels.replacingOccurrences(of: "</Relationships>", with: """
        <Relationship Id="rIdFont1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/font" Target="fonts/font1.fntdata"/></Relationships>
        """)
        try rels.write(to: relsURL, atomically: true, encoding: .utf8)

        let typesURL = directory.appendingPathComponent("[Content_Types].xml")
        var types = try String(contentsOf: typesURL, encoding: .utf8)
        if !types.contains("Extension=\"fntdata\"") {
            types = types.replacingOccurrences(of: "</Types>", with: "<Default Extension=\"fntdata\" ContentType=\"application/x-fontdata\"/></Types>")
        }
        try types.write(to: typesURL, atomically: true, encoding: .utf8)

        let fontsDirectory = directory.appendingPathComponent("ppt/fonts", isDirectory: true)
        try FileManager.default.createDirectory(at: fontsDirectory, withIntermediateDirectories: true)
        try eotData.write(to: fontsDirectory.appendingPathComponent("font1.fntdata"))

        if updateThemeFont {
            for theme in ["ppt/theme/theme1.xml"] {
                let themeURL = directory.appendingPathComponent(theme)
                guard FileManager.default.fileExists(atPath: themeURL.path) else { continue }
                var xml = try String(contentsOf: themeURL, encoding: .utf8)
                xml = xml.replacingOccurrences(of: "<a:latin typeface=\"Calibri\"/>", with: "<a:latin typeface=\"\(escaped)\"/>")
                try xml.write(to: themeURL, atomically: true, encoding: .utf8)
            }
        }

        let output = tempDir.appendingPathComponent("embedded-\(UUID().uuidString).pptx")
        try zipDirectory(directory, to: output)
        return output
    }

    // MARK: - Tests

    func testEmbeddingPermissionFlagsDistinguishRenderingInstallationAndRedistribution() throws {
        try XCTSkipUnless(FileManager.default.fileExists(atPath: carlitoURL.path), "Carlito unavailable")
        let original = try Data(contentsOf: carlitoURL)
        let cases: [(UInt16, String, Bool)] = [
            (0x0000, "installable", true), (0x0002, "restricted", false), (0x0004, "preview", true),
            (0x0008, "editable", true), (0x0100, "no subsetting", true), (0x0200, "bitmap only", false),
        ]
        for (fsType, label, canRender) in cases {
            let patched = patchFsType(original, to: fsType)
            let info = try XCTUnwrap(FontManager.parseFontInfo(patched), "\(label) font should still parse")
            let permissions = info.embeddingPermissions
            XCTAssertEqual(permissions.allowsRenderingFromDocument, canRender,
                           "Rendering permission mismatch for \(label) (fsType \(fsType))")
            XCTAssertEqual(permissions.rawValue, fsType, "fsType mismatch for \(label)")
            if fsType == 0 {
                XCTAssertTrue(permissions.allowsSystemInstallation)
                XCTAssertTrue(permissions.allowsRedistribution)
            } else {
                XCTAssertFalse(permissions.allowsSystemInstallation, "\(label) must not be treated as installable embedding")
                XCTAssertFalse(permissions.allowsRedistribution, "\(label) must not be treated as redistributable")
            }
            if fsType == 0x0002 { XCTAssertTrue(permissions.isRestrictedLicense) }
            if fsType == 0x0004 { XCTAssertTrue(permissions.isPreviewAndPrintOnly) }
            if fsType == 0x0008 { XCTAssertTrue(permissions.isEditableEmbedding) }
            if fsType == 0x0100 { XCTAssertFalse(permissions.allowsSubsetting) }
            if fsType == 0x0200 { XCTAssertTrue(permissions.isBitmapOnly) }
        }
    }

    func testPPTXEmbeddedEOTFontIsExtractedWithDeclaredAliasAndDoesNotPrompt() throws {
        try XCTSkipUnless(FileManager.default.fileExists(atPath: carlitoURL.path), "Carlito unavailable")
        let fontData = try Data(contentsOf: carlitoURL)
        let declared = "Carlito Embedded Test"
        let pptx = try makeEmbeddedPPTX(typeface: declared, eotData: try eot(fontData, flags: 0x10000000))

        let extracted = FontManager.extractEmbeddedFonts(from: pptx)
        let font = try XCTUnwrap(extracted.first(where: { $0.family?.caseInsensitiveCompare("Carlito") == .orderedSame }),
                                 "EOT/XOR payload was not decoded: \(extracted.map(\.family))")
        XCTAssertEqual(font.declaredName, declared)
        XCTAssertEqual(font.styleName, "regular")
        XCTAssertNotNil(FontManager.parseFontInfo(font.data), "Extracted EOT payload is not a valid SFNT font")

        let declarations = FontManager.embeddedFontDeclarations(from: pptx)
        XCTAssertTrue(declarations.contains(declared))
        XCTAssertTrue(declarations.contains("Carlito"))

        let report = FontManager.preflightFonts(for: pptx)
        XCTAssertTrue(report.referenced.contains(declared), "Theme/declared embedded font should be referenced: \(report.referenced)")
        XCTAssertTrue(report.embedded.contains(declared))
        XCTAssertFalse(report.issues.contains { $0.name.caseInsensitiveCompare(declared) == .orderedSame },
                       "An embedded font must not be reported missing: \(report.issues.map(\.name))")

        let aliases = FontManager.conversionAliases(for: pptx)
        XCTAssertEqual(aliases[declared], ["Carlito"], "Declared embedded name must map to the internal family")
    }

    func testCompressedEOTIsRecognizedAsEmbeddedEvenWhenNotDecodable() throws {
        try XCTSkipUnless(FileManager.default.fileExists(atPath: carlitoURL.path), "Carlito unavailable")
        let fontData = try Data(contentsOf: carlitoURL)
        let declared = "Carlito Compressed Test"
        let pptx = try makeEmbeddedPPTX(typeface: declared, eotData: try eot(fontData, flags: 0x0004))

        XCTAssertFalse(FontManager.extractEmbeddedFonts(from: pptx).contains { $0.declaredName == declared },
                       "MTX-compressed EOT is intentionally not decoded by QuickCast")
        XCTAssertTrue(FontManager.embeddedFontDeclarations(from: pptx).contains(declared))
        let report = FontManager.preflightFonts(for: pptx)
        XCTAssertTrue(report.embedded.contains(declared))
        XCTAssertFalse(report.issues.contains { $0.name.caseInsensitiveCompare(declared) == .orderedSame },
                       "A compressed embedded font should not be treated as a missing installable font")
    }

    func testRestrictedEmbeddedFontIsReportedAndNotUsed() throws {
        try XCTSkipUnless(FileManager.default.fileExists(atPath: carlitoURL.path), "Carlito unavailable")
        let declared = "Restricted Carlito Test"
        let restricted = patchFsType(try Data(contentsOf: carlitoURL), to: 0x0002)
        let fontKey = "1B2E3C4D-5E6F-7A8B-9C0D-1E2F3A4B5C6D"
        let docx = try makeEmbeddedDOCX(fontData: restricted, family: declared, fontKey: fontKey)
        GoogleFontsClient.networkReachableOverride = false

        let embedded = FontManager.embeddedFontInfo(for: docx)
        XCTAssertTrue(embedded.declaredNames.contains(declared))
        XCTAssertTrue(embedded.restrictedNames.contains(declared))
        XCTAssertTrue(embedded.restrictedNames.contains("Carlito"))
        XCTAssertFalse(embedded.usableNames.contains(declared), "Restricted embedded font must not be usable")
        XCTAssertNil(embedded.aliases[declared], "Restricted embedded font must not be mapped for alias use")
        XCTAssertEqual(embedded.restrictedReasons[declared], "restricted license embedding")
        XCTAssertTrue(embedded.fonts.contains { $0.family == "Carlito" }, "The font should still be inspectable")
        let extracted = (try? FileManager.default.contentsOfDirectory(atPath: FontManager.embeddedDirectory.path)) ?? []
        XCTAssertTrue(extracted.isEmpty, "Restricted fonts must not be extracted into the rendering directory")

        let report = FontManager.preflightFonts(for: docx)
        XCTAssertTrue(report.embeddedRestricted.contains(declared), "Restricted: \(report.embeddedRestricted)")
        XCTAssertFalse(report.embedded.contains(declared))
        let issue = try XCTUnwrap(report.issues.first { $0.name == declared }, "Issues: \(report.issues)")
        XCTAssertTrue(issue.reason.localizedCaseInsensitiveContains("permission"), "Reason: \(issue.reason)")
        XCTAssertTrue(issue.reason.localizedCaseInsensitiveContains("restricted"), "Reason: \(issue.reason)")
        // The restricted embedded copy is not mapped to the internal family. A legal
        // local substitute (possibly another already-installed family) may still be chosen
        // by the matcher.
        XCTAssertNil(embedded.aliases[declared])
        XCTAssertFalse(embedded.usableNames.contains("Carlito"))
    }

    func testEmbeddedFontsAreScopedToTheirSourceDocument() throws {
        try XCTSkipUnless(FileManager.default.fileExists(atPath: carlitoURL.path), "Carlito unavailable")
        GoogleFontsClient.networkReachableOverride = false
        let declared = "QuickCast Scoped Embedded Alias"
        let embeddedDoc = try makeEmbeddedDOCX(fontData: try Data(contentsOf: carlitoURL), family: declared,
                                               fontKey: "1B2E3C4D-5E6F-7A8B-9C0D-1E2F3A4B5C6D")
        let embeddedReport = FontManager.preflightFonts(for: embeddedDoc)
        XCTAssertTrue(embeddedReport.embedded.contains(declared))
        XCTAssertFalse(embeddedReport.issues.contains { $0.name == declared })

        let otherDoc = try makePlainDOCX(family: declared)
        let otherReport = FontManager.preflightFonts(for: otherDoc)
        XCTAssertFalse(otherReport.embedded.contains(declared), "Embedded font leaked into another document's report")
        XCTAssertTrue(otherReport.issues.contains { $0.name == declared },
                      "A font embedded in a different document must not satisfy this document: \(otherReport.issues.map(\.name))")
        XCTAssertFalse(FontManager.isAvailable(declared), "Embedded fonts must not become globally available")

        let embeddedDirectories = FontManager.embeddedFontDirectories(for: embeddedDoc)
        let docADirectory = try XCTUnwrap(embeddedDirectories.first)
        XCTAssertTrue(FileManager.default.fileExists(atPath: docADirectory.path))
        let configForA = try FontConfigBuilder.writeConfig(extraFontDirectories: embeddedDirectories)
        XCTAssertTrue(try String(contentsOf: configForA, encoding: .utf8).contains(docADirectory.path))
        let configForOther = try FontConfigBuilder.writeConfig(
            extraFontDirectories: FontManager.embeddedFontDirectories(for: otherDoc)
        )
        let otherXML = try String(contentsOf: configForOther, encoding: .utf8)
        XCTAssertFalse(otherXML.contains(docADirectory.path), "Fontconfig for another document exposed doc A's embedded fonts")
        XCTAssertFalse(otherXML.contains(FontCache.storageDirectory.path),
                       "Fontconfig for a conversion included the whole QuickCast font cache")
    }

    func testRealFixturesWithoutEmbeddedFontsReportNone() throws {
        let pptx = try fixtureCopy("rich_slides.pptx")
        XCTAssertTrue(FontManager.extractEmbeddedFonts(from: pptx).isEmpty)
        XCTAssertTrue(FontManager.embeddedFontDeclarations(from: pptx).isEmpty)
        let docx = try fixtureCopy("font_showcase.docx")
        XCTAssertTrue(FontManager.extractEmbeddedFonts(from: docx).isEmpty)
        XCTAssertTrue(FontManager.embeddedFontDeclarations(from: docx).isEmpty)
    }

    // MARK: - Offline rendering with an embedded restricted font (downloaded test font)

    private func fetchUninstalledOpenFont() throws -> (family: String, data: Data) {
        try XCTSkipUnless(networkAvailable(), "No network to fetch an OFL test font")
        let candidates = ["Kreon", "Karla", "Barlow", "Archivo", "Raleway", "Cormorant Garamond", "Libre Baskerville"]
        for family in candidates {
            if FontManager.isAvailable(family) { continue }
            let faces = GoogleFontsClient.faces(for: family)
            guard let face = faces.first(where: { !$0.style.lowercased().contains("italic") && $0.weight == 400 })
                    ?? faces.first(where: { !$0.style.lowercased().contains("italic") }) else { continue }
            let destination = tempDir.appendingPathComponent("download-\(UUID().uuidString).ttf")
            let result = try? FFmpegSupport.run(URL(fileURLWithPath: "/usr/bin/curl"), arguments: [
                "-sS", "-L", "--fail", "--max-time", "60", "-o", destination.path, face.url.absoluteString,
            ])
            guard result?.status == 0,
                  let data = try? Data(contentsOf: destination),
                  let info = FontManager.parseFontInfo(data),
                  let actualFamily = info.family,
                  !FontManager.isAvailable(actualFamily) else { continue }
            return (actualFamily, data)
        }
        throw XCTSkip("No downloadable non-installed open font available")
    }

    private func isSystemInstalled(_ family: String) -> Bool {
        let names = (CTFontManagerCopyAvailableFontFamilyNames() as NSArray).compactMap { $0 as? String }
        if names.contains(where: { $0.caseInsensitiveCompare(family) == .orderedSame }) { return true }
        let files = (try? FileManager.default.contentsOfDirectory(at: FontManager.installDirectory,
                                                                  includingPropertiesForKeys: nil)) ?? []
        for file in files where ["ttf", "otf", "ttc"].contains(file.pathExtension.lowercased()) {
            if let data = try? Data(contentsOf: file), let info = FontManager.parseFontInfo(data),
               info.family?.caseInsensitiveCompare(family) == .orderedSame {
                return true
            }
        }
        return false
    }

    private func pdfFontNames(_ url: URL) -> Set<String> {
        guard let data = try? Data(contentsOf: url), let text = String(data: data, encoding: .isoLatin1) else { return [] }
        let pattern = "/BaseFont\\s*/([A-Z]{6}\\+)?([A-Za-z0-9_\\-]+)"
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return [] }
        let ns = text as NSString
        var names = Set<String>()
        for match in regex.matches(in: text, range: NSRange(location: 0, length: ns.length)) where match.numberOfRanges >= 3 {
            names.insert(ns.substring(with: match.range(at: 2)))
        }
        return names
    }

    func testPPTXEmbeddedEOTFontRendersWithoutSystemInstallation() throws {
        try XCTSkipUnless(DocumentConversionService.locateLibreOffice() != nil, "LibreOffice not installed")
        let downloaded = try fetchUninstalledOpenFont()
        XCTAssertFalse(FontManager.isAvailable(downloaded.family))
        XCTAssertFalse(isSystemInstalled(downloaded.family))

        let permitted = patchFsType(downloaded.data, to: 0x0008)
        let pptx = try makeEmbeddedPPTX(typeface: downloaded.family,
                                       eotData: try eot(permitted, flags: 0x10000000),
                                       updateThemeFont: true)
        let report = FontManager.preflightFonts(for: pptx)
        XCTAssertTrue(report.referenced.contains(downloaded.family), "Referenced: \(report.referenced)")
        XCTAssertTrue(report.embedded.contains(downloaded.family), "Embedded: \(report.embedded)")
        XCTAssertFalse(report.issues.contains { $0.name.caseInsensitiveCompare(downloaded.family) == .orderedSame })
        XCTAssertEqual(FontManager.embeddedFontDirectories(for: pptx).count, 1)

        let output = try ConversionEngine.convert(pptx, from: .pptx, to: .pdf)
        let names = pdfFontNames(output)
        XCTAssertTrue(names.contains { $0.localizedCaseInsensitiveContains(downloaded.family) },
                      "Embedded PPTX font was not used in the PDF: \(names)")
        XCTAssertFalse(isSystemInstalled(downloaded.family), "Embedded PPTX rendering must not install fonts")
    }

    func testEmbeddedEditableObfuscatedDOCXFontRendersWithoutSystemInstallation() throws {
        try XCTSkipUnless(DocumentConversionService.locateLibreOffice() != nil, "LibreOffice not installed")
        let downloaded = try fetchUninstalledOpenFont()
        XCTAssertFalse(FontManager.isAvailable(downloaded.family), "Test font should not already be available")
        XCTAssertFalse(isSystemInstalled(downloaded.family))

        // Embed it with "editable embedding" (fsType 0x0008): rendering the document
        // that already contains it is permitted, while system installation and
        // redistribution are not implied.
        let permitted = patchFsType(downloaded.data, to: 0x0008)
        let permittedInfo = try XCTUnwrap(FontManager.parseFontInfo(permitted))
        XCTAssertEqual(permittedInfo.embeddingPermissions.rawValue, 0x0008)
        XCTAssertTrue(permittedInfo.embeddingPermissions.isEditableEmbedding)
        XCTAssertFalse(permittedInfo.embeddingPermissions.allowsSystemInstallation)
        XCTAssertFalse(permittedInfo.embeddingPermissions.allowsRedistribution)
        XCTAssertTrue(permittedInfo.embeddingPermissions.allowsRenderingFromDocument)

        let fontKey = "1B2E3C4D-5E6F-7A8B-9C0D-1E2F3A4B5C6D"
        let docx = try makeEmbeddedDOCX(fontData: permitted, family: downloaded.family, fontKey: fontKey)
        let before = (try? FileManager.default.contentsOfDirectory(atPath: FontManager.installDirectory.path)) ?? []

        let report = FontManager.preflightFonts(for: docx)
        XCTAssertTrue(report.referenced.contains { $0.caseInsensitiveCompare(downloaded.family) == .orderedSame },
                      "Obfuscated embedded font should be referenced: \(report.referenced)")
        XCTAssertTrue(report.embedded.contains { $0.caseInsensitiveCompare(downloaded.family) == .orderedSame })
        XCTAssertFalse(report.issues.contains { $0.name.caseInsensitiveCompare(downloaded.family) == .orderedSame },
                       "Embedded font must not be listed as missing")
        XCTAssertTrue(report.installableIssues.isEmpty, "No install should be offered for the embedded font: \(report.installableIssues)")
        XCTAssertFalse(FontManager.installDirectoryHasNewFont(before: before, family: downloaded.family),
                       "Preflight must not install the embedded font system-wide")

        let output = try ConversionEngine.convert(docx, from: .docx, to: .pdf)
        let names = pdfFontNames(output)
        XCTAssertTrue(names.contains { $0.localizedCaseInsensitiveContains(downloaded.family) },
                      "Embedded font was not used in the PDF: \(names)")
        XCTAssertTrue(report.embedded.contains { $0.caseInsensitiveCompare(downloaded.family) == .orderedSame })
        XCTAssertFalse(isSystemInstalled(downloaded.family), "Embedded rendering must not install system fonts")
        XCTAssertFalse(FontManager.installDirectoryHasNewFont(before: before, family: downloaded.family))
    }
}

private extension FontManager {
    static func installDirectoryHasNewFont(before: [String], family: String) -> Bool {
        let after = (try? FileManager.default.contentsOfDirectory(atPath: installDirectory.path)) ?? []
        return after.contains { file in
            guard !before.contains(file), ["ttf", "otf", "ttc"].contains((file as NSString).pathExtension.lowercased()) else { return false }
            let url = installDirectory.appendingPathComponent(file)
            guard let data = try? Data(contentsOf: url), let info = parseFontInfo(data) else { return false }
            return info.family?.caseInsensitiveCompare(family) == .orderedSame
        }
    }
}
