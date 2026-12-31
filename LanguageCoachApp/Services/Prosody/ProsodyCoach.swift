import AVFoundation
import Foundation

/// Connects recording, model voice and analysis, and remembers how high the user's voice sits.
@MainActor
public final class ProsodyCoach {
    public let referenceVoice = ReferenceVoiceService()
    private let defaults: UserDefaults

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    public func assess(audioURL: URL, card: DeckCard, pack: LanguagePack) async -> ProsodyReport? {
        guard let mode = pack.prosodyMode else { return nil }
        let register = savedRegister(for: pack.id)
        let model = await referenceVoice.render(card.prompt, locale: pack.id)

        let report = await Task.detached(priority: .userInitiated) { () -> ProsodyReport? in
            guard let recording = Self.readSamples(audioURL) else { return nil }
            let reference = model.flatMap {
                ProsodyAnalyzer.analyze(samples: $0.samples, sampleRate: $0.rate, card: card, mode: mode)
            }
            return ProsodyAnalyzer.analyze(
                samples: recording.samples, sampleRate: recording.rate, card: card, mode: mode,
                register: register, reference: reference?.problem == nil ? reference : nil
            )
        }.value

        if let center = report?.voiceCenter { remember(center, for: pack.id) }
        return report
    }

    nonisolated static func readSamples(_ url: URL) -> (samples: [Float], rate: Double)? {
        guard let file = try? AVAudioFile(forReading: url),
              let buffer = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: AVAudioFrameCount(file.length)),
              (try? file.read(into: buffer)) != nil,
              let data = buffer.floatChannelData else { return nil }
        let samples = Array(UnsafeBufferPointer(start: data[0], count: Int(buffer.frameLength)))
        return (samples, file.processingFormat.sampleRate)
    }

    // MARK: - Voice memory

    func savedRegister(for packId: String) -> ToneClassifier.Register {
        let count = defaults.integer(forKey: "voice_count_\(packId)")
        guard count > 0 else { return .unknown }
        return .init(center: defaults.double(forKey: "voice_center_\(packId)"), spread: count < 4 ? 3.5 : 2.0)
    }

    func remember(_ center: Double, for packId: String) {
        let count = defaults.integer(forKey: "voice_count_\(packId)")
        let old = defaults.double(forKey: "voice_center_\(packId)")
        // A running average that keeps adapting, e.g. if someone else borrows the phone.
        let weight = 1 / Double(min(count, 9) + 1)
        defaults.set(old + (center - old) * weight, forKey: "voice_center_\(packId)")
        defaults.set(count + 1, forKey: "voice_count_\(packId)")
    }
}
