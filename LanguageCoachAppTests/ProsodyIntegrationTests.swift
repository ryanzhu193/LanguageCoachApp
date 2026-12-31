import XCTest
@testable import LanguageCoachApp

@MainActor
final class ProsodyIntegrationTests: XCTestCase {
    func testBundledCardsHaveUsableMelodyData() throws {
        let bundles = LanguagePackLoader.loadBundledPacks(from: .main)
        let german = try XCTUnwrap(bundles.first { $0.pack.id == "de-DE" })
        let mandarin = try XCTUnwrap(bundles.first { $0.pack.id == "zh-CN" })
        XCTAssertEqual(german.pack.prosodyMode, .stress)
        XCTAssertEqual(mandarin.pack.prosodyMode, .tones)

        for card in german.cards {
            guard let marked = card.syllables else { continue }
            let letters = { (text: String) in text.lowercased().filter(\.isLetter) }
            XCTAssertEqual(letters(marked), letters(card.prompt), "syllables don't spell \(card.id)")
            XCTAssertTrue(StressMarks.parse(marked).contains { !$0.stressed.isEmpty })
        }
        for card in mandarin.cards {
            XCTAssertEqual(PinyinTones.parse(card.romanization ?? "").count, card.prompt.count, card.id)
        }
    }

    func testToneStatsComeFromPitchNotFromWordRecognition() {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID().uuidString).json")
        let store = AdaptiveStore(fileURL: url)
        let pack = LanguagePack(
            id: "zh-CN", displayName: "", supportsProsody: false, scriptType: "hanzi", usesPencilCanvas: true,
            coachSystemPrompt: "", targetPhonemes: [], prosodyMode: .tones
        )
        let card = DeckCard(id: "c", prompt: "去", romanization: "qù", translation: "", focusPhonemes: ["y", "tone4"])
        let result = PronunciationAssessmentResult(
            tier: .tier1OnDevice, locale: "zh-CN", referenceText: "去", recognizedText: "去",
            overallScore: 100, accuracyScore: 100, durationSeconds: 1
        )
        var prosody = ProsodyReport()
        prosody.checks = [ProsodyCheck(id: "tone-0", title: "", verdict: .retry, detail: "", statKey: "tone4")]
        store.recordPronunciation(pack: pack, card: card, result: result, prosody: prosody)

        let scores = Dictionary(uniqueKeysWithValues: store.snapshot.phonemeStats.map { ($0.phoneme, $0.lastScore) })
        XCTAssertEqual(scores, ["y": 100, "tone4": 40])
    }

    func testVoiceMemoryAdapts() throws {
        let suite = "prosody-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let coach = ProsodyCoach(defaults: defaults)
        XCTAssertEqual(coach.savedRegister(for: "zh-CN"), .unknown)
        for _ in 0..<5 { coach.remember(14, for: "zh-CN") }
        XCTAssertEqual(coach.savedRegister(for: "zh-CN").center, 14, accuracy: 0.001)
        XCTAssertEqual(coach.savedRegister(for: "zh-CN").spread, 2)
    }

    func testRecordingRoundTrip() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID().uuidString).wav")
        var pcm = Data()
        for i in 0..<1_600 { withUnsafeBytes(of: Int16(i).littleEndian) { pcm.append(contentsOf: $0) } }
        try WAVEncoder.makeWAVData(pcmSamples: pcm).write(to: url)
        let audio = try XCTUnwrap(ProsodyCoach.readSamples(url))
        XCTAssertEqual(audio.rate, 16_000)
        XCTAssertEqual(audio.samples.count, 1_600)
        XCTAssertEqual(audio.samples[1_000], 1_000 / 32_768, accuracy: 0.0001)
    }
}
