import AVFoundation
import Foundation

/// Apple's built-in voice as a free model speaker: plays a card aloud and supplies audio to compare with.
@MainActor
public final class ReferenceVoiceService {
    private let speaker = AVSpeechSynthesizer()
    private var cache: [String: (samples: [Float], rate: Double)] = [:]

    public init() {}

    public func speak(_ text: String, locale: String, slowly: Bool = false) {
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .spokenAudio)
        speaker.stopSpeaking(at: .immediate)
        let utterance = Self.utterance(text, locale: locale)
        if slowly { utterance.rate = AVSpeechUtteranceDefaultSpeechRate * 0.6 }
        speaker.speak(utterance)
    }

    public func stop() { speaker.stopSpeaking(at: .immediate) }

    /// Renders the phrase silently. Returns nil if the voice is missing or takes too long, in which case
    /// feedback still works, just without the model comparison.
    public func render(_ text: String, locale: String) async -> (samples: [Float], rate: Double)? {
        let key = "\(locale)|\(text)"
        if let cached = cache[key] { return cached }
        guard AVSpeechSynthesisVoice(language: locale) != nil else { return nil }

        let collector = SpeechCollector()
        let renderer = AVSpeechSynthesizer()
        let audio = await withCheckedContinuation { continuation in
            collector.start(continuation)
            Self.write(Self.utterance(text, locale: locale), with: renderer, to: collector)
            Task {
                try? await Task.sleep(nanoseconds: 6_000_000_000)
                collector.finish(success: false)
            }
        }
        withExtendedLifetime(renderer) {}
        if let audio { cache[key] = audio }
        return audio
    }

    /// Kept outside the main actor because the system calls back on its own queue.
    nonisolated private static func write(
        _ utterance: AVSpeechUtterance, with synthesizer: AVSpeechSynthesizer, to collector: SpeechCollector
    ) {
        synthesizer.write(utterance) { buffer in
            guard let pcm = buffer as? AVAudioPCMBuffer, pcm.frameLength > 0 else {
                collector.finish(success: true)
                return
            }
            collector.append(pcm)
        }
    }

    nonisolated private static func utterance(_ text: String, locale: String) -> AVSpeechUtterance {
        let utterance = AVSpeechUtterance(string: text)
        // Prefer the best voice the user has downloaded; the compact default is the fallback.
        utterance.voice = AVSpeechSynthesisVoice.speechVoices()
            .filter { $0.language == locale }
            .max { $0.quality.rawValue < $1.quality.rawValue }
            ?? AVSpeechSynthesisVoice(language: locale)
        utterance.rate = AVSpeechUtteranceDefaultSpeechRate * 0.85
        return utterance
    }
}

private final class SpeechCollector: @unchecked Sendable {
    typealias Audio = (samples: [Float], rate: Double)
    private let lock = NSLock()
    private var samples: [Float] = []
    private var rate = 0.0
    private var continuation: CheckedContinuation<Audio?, Never>?

    func start(_ continuation: CheckedContinuation<Audio?, Never>) {
        lock.withLock { self.continuation = continuation }
    }

    func append(_ buffer: AVAudioPCMBuffer) {
        let count = Int(buffer.frameLength)
        let step = buffer.stride
        lock.withLock {
            rate = buffer.format.sampleRate
            if let data = buffer.floatChannelData {
                for i in 0..<count { samples.append(data[0][i * step]) }
            } else if let data = buffer.int16ChannelData {
                for i in 0..<count { samples.append(Float(data[0][i * step]) / 32_768) }
            } else if let data = buffer.int32ChannelData {
                for i in 0..<count { samples.append(Float(data[0][i * step]) / 2_147_483_648) }
            }
        }
    }

    /// Safe to call more than once; only the first call answers.
    func finish(success: Bool) {
        let (waiting, audio): (CheckedContinuation<Audio?, Never>?, Audio?) = lock.withLock {
            let waiting = continuation
            continuation = nil
            return (waiting, success && !samples.isEmpty ? (samples, rate) : nil)
        }
        waiting?.resume(returning: audio)
    }
}
