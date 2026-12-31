import XCTest
@testable import LanguageCoachApp

final class LanguagePackTests: XCTestCase {
    func testBundledPacksIncludeGermanAndMandarin() {
        let bundles = LanguagePackLoader.loadBundledPacks(from: Bundle(for: LanguagePackTests.self))
        let appBundles = bundles.isEmpty ? LanguagePackLoader.loadBundledPacks(from: .main) : bundles
        let ids = Set(appBundles.map { $0.pack.id })

        XCTAssertTrue(ids.contains("de-DE"), "Expected bundled German (de-DE) pack")
        XCTAssertTrue(ids.contains("zh-CN"), "Expected bundled Mandarin (zh-CN) pack")

        if let zh = appBundles.first(where: { $0.pack.id == "zh-CN" }) {
            XCTAssertTrue(zh.pack.usesPencilCanvas)
            XCTAssertGreaterThanOrEqual(zh.cards.count, 5)
        }
        if let de = appBundles.first(where: { $0.pack.id == "de-DE" }) {
            XCTAssertFalse(de.pack.usesPencilCanvas)
            XCTAssertGreaterThanOrEqual(de.cards.count, 5)
        }
    }

    func testDecodeMinimalPackWithoutOptionalAzureLocale() throws {
        let json = """
        {
          "id": "eo-001",
          "displayName": "Esperanto",
          "supportsProsody": false,
          "scriptType": "latin",
          "usesPencilCanvas": false,
          "coachSystemPrompt": "Be concise.",
          "targetPhonemes": ["ĉ", "ĝ"]
        }
        """.data(using: .utf8)!

        let pack = try JSONDecoder().decode(LanguagePack.self, from: json)
        XCTAssertNil(pack.azureLocale)
        XCTAssertFalse(pack.supportsAzureAssessment)
    }
}
