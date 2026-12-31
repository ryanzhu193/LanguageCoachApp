#if DEBUG
import AVFoundation
import Foundation

/// Stand-ins that let the screenshot tests reach the results screens on a simulator, which has no
/// learner speaking and no API keys. Debug builds only: the installable app is a Release build.
///
/// Turned on by launching with `SAMPLE_SPOKEN_TEXT` (what the pretend learner says) and
/// `SAMPLE_LOCALE`. Scores and coaching are invented; the tone and stress card is the real analysis
/// of Apple's built-in voice saying that text.
@MainActor
enum PreviewSupport {
    nonisolated static var isOn: Bool { ProcessInfo.processInfo.environment["SAMPLE_SPOKEN_TEXT"] != nil }

    static func sampleRecording() async -> (url: URL, seconds: Double)? {
        let environment = ProcessInfo.processInfo.environment
        guard let text = environment["SAMPLE_SPOKEN_TEXT"], let locale = environment["SAMPLE_LOCALE"],
              let audio = await sampleVoice(text, locale: locale),
              let format = AVAudioFormat(standardFormatWithSampleRate: audio.rate, channels: 1),
              let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(audio.samples.count)),
              let channel = buffer.floatChannelData?[0] else { return nil }
        buffer.frameLength = buffer.frameCapacity
        for (index, sample) in audio.samples.enumerated() { channel[index] = sample }

        let url = FileManager.default.temporaryDirectory.appendingPathComponent("sample_\(UUID().uuidString).wav")
        guard let file = try? AVAudioFile(forWriting: url, settings: format.settings),
              (try? file.write(from: buffer)) != nil else { return nil }
        return (url, Double(audio.samples.count) / audio.rate)
    }

    /// The first use of a voice on a freshly started simulator can take longer than `render` waits.
    private static func sampleVoice(_ text: String, locale: String) async -> (samples: [Float], rate: Double)? {
        for _ in 0..<4 {
            if let audio = await ReferenceVoiceService().render(text, locale: locale) { return audio }
        }
        return nil
    }

    /// A temporary store with a little practice history, so the Progress tab has something to show.
    static func sampleStore(packs: [LanguagePackBundle]) -> AdaptiveStore {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("sample_\(UUID().uuidString).json")
        let store = AdaptiveStore(fileURL: url)
        for bundle in packs {
            for (card, score) in zip(bundle.cards, [58.0, 91, 74, 66, 88]) {
                store.recordPronunciation(
                    pack: bundle.pack, card: card,
                    result: SampleEngine.result(
                        tier: .tier1OnDevice, locale: bundle.pack.id, text: card.prompt, score: score, seconds: 1.4
                    )
                )
            }
            for card in bundle.cards.prefix(3) {
                store.recordWritingAttempt(
                    pack: bundle.pack, card: card, expectedText: card.prompt, actualText: "", score: 70,
                    tags: Array(card.writingTags.prefix(2))
                )
            }
        }
        return store
    }
}

struct SampleEngine: PronunciationEngine {
    let tier: AssessmentTier
    let isAvailable = true

    func assess(
        audioURL: URL, referenceText: String, pack: LanguagePack, durationSeconds: Double
    ) async throws -> PronunciationAssessmentResult {
        Self.result(tier: tier, locale: pack.id, text: referenceText, score: 72, seconds: durationSeconds)
    }

    static func result(
        tier: AssessmentTier, locale: String, text: String, score: Double, seconds: Double
    ) -> PronunciationAssessmentResult {
        let detailed = tier == .tier2AzureDiagnostic
        // Azure returns sounds for Mandarin but only whole-word scores for German.
        let phonemes = detailed && locale == "zh-CN" && text == "你好"
            ? [("n", 92.0), ("i", 88), ("h", 61), ("ao", 70)].map { PhonemeAssessment(symbol: $0.0, accuracyScore: $0.1) }
            : []
        let words = text.split(separator: " ").enumerated().map { index, word in
            WordAssessment(
                word: String(word), accuracyScore: min(100, score + Double(index % 3) * 11), phonemes: phonemes
            )
        }
        return PronunciationAssessmentResult(
            tier: tier, locale: locale, referenceText: text, recognizedText: text,
            overallScore: score, accuracyScore: score, fluencyScore: detailed ? 84 : nil,
            durationSeconds: seconds, words: words
        )
    }
}

struct SampleCoach: CoachProvider {
    let providerName = "Sample"
    let isConfigured = true

    func coach(request: CoachRequest) async throws -> CoachFeedback {
        CoachFeedback(
            observedIssue: "Example text: this is where the coach names the sound that was off.",
            physicalAdjustment: "Example text: this is where it says what to do with your tongue, lips or breath.",
            minimalPair: "Example text: two similar words to practise."
        )
    }
}
#endif
