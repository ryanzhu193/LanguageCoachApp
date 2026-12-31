import XCTest
@testable import LanguageCoachApp

/// Uses generated voice-like sounds with a known pitch, so the right answer is never in doubt.
final class ProsodyTests: XCTestCase {
    private let rate = 16_000.0

    /// Buzzes through the given pitches (Hz) with vowel-like overtones, fading in and out.
    private func voice(_ pitches: [Double], seconds: Double, loudness: Double = 0.3) -> [Float] {
        let count = Int(seconds * rate)
        var phase = 0.0
        return (0..<count).map { i in
            let t = Double(i) / Double(count) * Double(pitches.count - 1)
            let k = min(Int(t), pitches.count - 2)
            phase += (pitches[k] + (pitches[k + 1] - pitches[k]) * (t - Double(k))) / rate
            let wave = (1...8).reduce(0.0) { $0 + sin(2 * .pi * phase * Double($1)) / Double($1) }
            let fade = min(1, Double(min(i, count - i)) / (0.03 * rate))
            return Float(wave * fade * loudness)
        }
    }

    private func silence(_ seconds: Double) -> [Float] { [Float](repeating: 0, count: Int(seconds * rate)) }

    private func card(_ prompt: String, pinyin: String? = nil, syllables: String? = nil, melody: SentenceMelody? = nil) -> DeckCard {
        DeckCard(id: "t", prompt: prompt, romanization: pinyin, translation: "", syllables: syllables, melody: melody)
    }

    private func report(_ sound: [Float], _ card: DeckCard, _ mode: ProsodyMode, reference: ProsodyReport? = nil) -> ProsodyReport? {
        ProsodyAnalyzer.analyze(
            samples: silence(0.3) + sound + silence(0.3), sampleRate: rate, card: card, mode: mode, reference: reference
        )
    }

    func testPitchTrackerFollowsKnownPitch() {
        for hz in [90.0, 140, 220, 350] {
            let f0 = PitchTracker.track(samples: voice([hz, hz], seconds: 0.5), sampleRate: rate).compactMap(\.f0)
            XCTAssertGreaterThan(f0.count, 35)
            for value in f0 { XCTAssertEqual(value, hz, accuracy: hz * 0.02) }
        }
    }

    func testEachToneMatchesItselfAndNothingElse() {
        let sounds: [[Double]] = [[250, 250], [180, 185, 230], [160, 120, 118, 175], [270, 230, 130]]
        for (spoken, pitches) in sounds.enumerated() {
            for (wanted, pinyin) in ["mā", "má", "mǎ", "mà"].enumerated() {
                let verdict = report(voice(pitches, seconds: 0.4), card("妈", pinyin: pinyin), .tones)?.checks.first?.verdict
                if spoken == wanted {
                    XCTAssertEqual(verdict, .good, "tone \(spoken + 1) should match itself")
                } else {
                    XCTAssertNotEqual(verdict, .good, "tone \(spoken + 1) accepted as tone \(wanted + 1)")
                }
            }
        }
    }

    func testToneChangesFollowPronunciationRules() {
        XCTAssertEqual(PinyinTones.parse("nǐ hǎo", hanzi: "你好").map(\.tone), [.rising, .dipping])
        XCTAssertEqual(PinyinTones.parse("bù shì", hanzi: "不是").map(\.tone), [.rising, .falling])
        XCTAssertEqual(PinyinTones.parse("yī qǐ", hanzi: "一起").map(\.tone), [.falling, .dipping])
        XCTAssertEqual(PinyinTones.parse("lǜ māma", hanzi: "").map(\.tone), [.falling, .high])
        XCTAssertEqual(PinyinTones.parse("xiè xie", hanzi: "谢谢").map(\.tone), [.falling, .neutral])
    }

    func testStressMarks() {
        let words = StressMarks.parse("ein 'Kaf-'fee")
        XCTAssertEqual(words.map(\.text), ["ein", "Kaffee"])
        XCTAssertEqual(words[1].stressed, [0, 1])
    }

    func testStressIsHeardOnTheLongLoudSyllable() {
        let weak = { self.voice([120, 118], seconds: 0.1, loudness: 0.1) }
        let strong = voice([135, 150, 130], seconds: 0.28)
        let first = strong + silence(0.05) + weak() + silence(0.05) + weak()
        let second = weak() + silence(0.05) + strong + silence(0.05) + weak()
        let potato = card("Kartoffel", syllables: "Kar-'tof-fel")
        XCTAssertEqual(report(second, potato, .stress)?.checks.first?.verdict, .good)
        XCTAssertEqual(report(first, potato, .stress)?.checks.first?.verdict, .retry)

        // If the model voice "fails" too, the app must not blame the learner.
        let model = report(first, potato, .stress)
        XCTAssertEqual(report(first, potato, .stress, reference: model)?.checks.first?.verdict, .unclear)
    }

    func testQuestionAndStatementMelody() {
        let start = voice([130, 125], seconds: 0.2) + silence(0.05) + voice([125, 125], seconds: 0.2) + silence(0.05)
        let up = start + voice([115, 120, 190], seconds: 0.35)
        let down = start + voice([140, 110, 85], seconds: 0.35)
        let question = card("?", syllables: "kommst du nun", melody: .rising)
        let statement = card(".", syllables: "du kommst nun", melody: .falling)
        let verdict = { (sound: [Float], card: DeckCard) in
            self.report(sound, card, .stress)?.checks.first { $0.id == "melody" }?.verdict
        }
        XCTAssertEqual(verdict(up, question), .good)
        XCTAssertEqual(verdict(down, question), .retry)
        XCTAssertEqual(verdict(down, statement), .good)
        XCTAssertEqual(verdict(up, statement), .retry)
    }

    func testSilenceAndNoiseGiveAnExplanationInsteadOfAScore() {
        let hello = card("你好", pinyin: "nǐ hǎo")
        var seed: UInt64 = 7
        let noise = (0..<16_000).map { _ -> Float in
            seed = seed &* 6_364_136_223_846_793_005 &+ 1
            return Float(seed >> 40) / Float(1 << 24) * 0.2 - 0.1
        }
        for sound in [silence(1), noise] {
            let result = report(sound, hello, .tones)
            XCTAssertNotNil(result?.problem)
            XCTAssertEqual(result?.checks, [])
        }
    }

    func testCardsWithoutMelodyDataAreSkipped() {
        XCTAssertNil(report(silence(1), card("Zeit"), .stress))
        XCTAssertNil(report(silence(1), card("五", pinyin: "yī èr sān sì wǔ"), .tones))
    }
}
