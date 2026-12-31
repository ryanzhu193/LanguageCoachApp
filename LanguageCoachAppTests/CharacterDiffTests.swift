import XCTest
@testable import LanguageCoachApp

final class CharacterDiffTests: XCTestCase {
    private let germanPack = LanguagePack(
        id: "de-DE",
        displayName: "German",
        azureLocale: "de-DE",
        supportsProsody: true,
        scriptType: "latin",
        usesPencilCanvas: false,
        coachSystemPrompt: "",
        targetPhonemes: []
    )

    private let mandarinPack = LanguagePack(
        id: "zh-CN",
        displayName: "Mandarin",
        azureLocale: "zh-CN",
        supportsProsody: true,
        scriptType: "hanzi",
        usesPencilCanvas: true,
        coachSystemPrompt: "",
        targetPhonemes: []
    )

    func testDetectsCapitalizationTag() {
        let tags = CharacterDiffService.detectTags(expected: "Mädchen", actual: "mädchen", pack: germanPack)
        XCTAssertEqual(tags, [.capitalization])
    }

    func testDetectsUmlautTag() {
        let tags = CharacterDiffService.detectTags(expected: "schön", actual: "schon", pack: germanPack)
        XCTAssertEqual(tags, [.umlauts])
    }

    func testDetectsMissingCapitalAlongsideMissingUmlaut() {
        let tags = CharacterDiffService.detectTags(expected: "Mädchen", actual: "madchen", pack: germanPack)
        XCTAssertEqual(tags, [.umlauts, .capitalization])
    }

    func testDetectsToneMarkTagInPinyin() {
        let tags = CharacterDiffService.detectTags(expected: "nǐ hǎo", actual: "ni hao", pack: mandarinPack)
        XCTAssertEqual(tags, [.toneMark])
    }

    func testDetectsCharacterRecallTagForHanzi() {
        let tags = CharacterDiffService.detectTags(expected: "你好", actual: "你", pack: mandarinPack)
        XCTAssertEqual(tags, [.characterRecall])
    }

    func testDiffExactMatchHasOnlyEqualSegments() {
        let segments = CharacterDiffService.diff(expected: "über", actual: "über")
        XCTAssertTrue(segments.allSatisfy { $0.kind == .equal })
        XCTAssertEqual(CharacterDiffService.accuracyScore(expected: "über", actual: "über"), 100.0)
    }
}
