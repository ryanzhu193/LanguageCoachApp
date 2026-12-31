import Foundation

/// Finds which syllable of a word the speaker stressed.
///
/// German stress is mostly length, helped by loudness and a pitch movement. No single cue is reliable,
/// so the three are combined and each syllable is compared with the others in the same word.
public enum StressDetector {
    /// Probability that each syllable carries the main stress.
    public static func probabilities(frames: [ProsodyFrame], spans: [SyllableSpan], phraseFinal: Bool = true) -> [Double] {
        guard spans.count > 1 else { return spans.map { _ in 1 } }

        let durations = spans.map { log(max(0.03, $0.nucleusSeconds)) }
        let voiced = spans.map { span in span.nucleus.compactMap { frames[$0].f0 }.map(PitchTracker.semitones) }
        let all = voiced.flatMap { $0 }
        let middle = PitchTracker.percentile(all, 0.5)
        let pitch = voiced.map { $0.isEmpty ? middle : PitchTracker.percentile($0, 0.9) }

        let d = centered(durations), e = centered(spans.map(\.peak)), p = centered(pitch)
        // Weights were fitted on native speech (FLEURS German) and rounded.
        let score = spans.indices.map { i in
            // Everyone stretches the last syllable before a pause, stressed or not.
            let lengthening = phraseFinal && i == spans.count - 1 ? 0.4 : 0
            return 1.2 * max(-1, min(1, d[i])) + 0.1 * max(-10, min(10, e[i])) + 0.15 * max(-6, min(6, p[i])) - lengthening
        }
        let top = score.max() ?? 0
        let weights = score.map { exp($0 - top) }
        let sum = weights.reduce(0, +)
        return weights.map { $0 / sum }
    }

    private static func centered(_ x: [Double]) -> [Double] {
        let mean = x.reduce(0, +) / Double(max(1, x.count))
        return x.map { $0 - mean }
    }
}
