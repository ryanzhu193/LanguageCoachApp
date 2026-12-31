import Foundation

/// Mandarin tones. Raw values follow the usual numbering, with 5 for the neutral tone.
public enum MandarinTone: Int, Codable, CaseIterable, Sendable {
    case high = 1, rising, dipping, falling, neutral

    /// Matches the `tone1` ... `tone4` labels used in language packs and `phoneme_stats`.
    public var statKey: String { self == .neutral ? "neutral tone" : "tone\(rawValue)" }
    public var displayName: String { self == .neutral ? "neutral tone" : "tone \(rawValue)" }
}

/// Decides which tone a pitch curve sounds like.
///
/// Every tone is described by where the pitch sits, how much it slopes and how much it bends.
/// Pitch height only means something relative to the speaker, so all syllables of the word are judged
/// together while trying many possible voice registers and ranges, weighted by how plausible each is.
public enum ToneClassifier {
    /// What we know about where this person's voice normally sits.
    public struct Register: Sendable, Equatable {
        public let center: Double   // semitones, see PitchTracker.semitones
        public let spread: Double
        /// Covers low male to high female voices when we have never heard the speaker before.
        public static let unknown = Register(center: 11, spread: 6)

        public init(center: Double, spread: Double) {
            self.center = center
            self.spread = spread
        }
    }

    private struct Shape {
        let tone: MandarinTone
        let mean: (Double, Double, Double)
        let sd: (Double, Double, Double)
    }

    // Semitones around the speaker's mid pitch: (height, slope, bend).
    private static let shapes: [Shape] = [
        Shape(tone: .high, mean: (4.0, 0.0, 0.0), sd: (2.2, 0.8, 0.5)),
        Shape(tone: .rising, mean: (-0.8, 2.0, 0.8), sd: (2.2, 0.8, 0.6)),
        Shape(tone: .dipping, mean: (-5.0, -0.5, 2.6), sd: (2.2, 1.4, 1.0)),
        // Before another syllable, tone 3 stays low and does not rise again ("half third tone").
        Shape(tone: .dipping, mean: (-4.5, -1.5, 0.4), sd: (2.0, 1.0, 0.6)),
        Shape(tone: .falling, mean: (1.0, -5.5, -0.4), sd: (2.4, 1.8, 1.1))
    ]
    private static let ranges: [(scale: Double, weight: Double)] = [(0.55, 0.2), (0.75, 0.3), (1.0, 0.5)]

    public struct Result: Sendable {
        /// Probability of tones 1-4 for each syllable.
        public let probabilities: [[MandarinTone: Double]]
        /// Best estimate of the speaker's mid pitch, in semitones.
        public let center: Double
    }

    /// Judges all syllables of a word jointly.
    public static func classify(_ contours: [ToneContour], register: Register = .unknown) -> Result {
        let tones: [MandarinTone] = [.high, .rising, .dipping, .falling]
        var totals = contours.map { _ in [Double](repeating: 0, count: 4) }
        let features = contours.map(\.shape)

        var hypotheses: [(logWeight: Double, center: Double, perSyllable: [[Double]])] = []
        for step in -12...12 {
            let z = Double(step) / 5
            let center = register.center + z * register.spread
            for range in ranges {
                var logWeight = -z * z / 2 + log(range.weight)
                var perSyllable: [[Double]] = []
                for f in features {
                    var like = [Double](repeating: 1e-9, count: 4)
                    for shape in shapes {
                        let tail = shape.tone == .dipping ? 0.5 : 1.0
                        let density = tail
                            * bell(f.height - center, shape.mean.0 * range.scale, shape.sd.0)
                            * bell(f.slope, shape.mean.1 * range.scale, shape.sd.1)
                            * bell(f.bend, shape.mean.2 * range.scale, shape.sd.2)
                        like[shape.tone.rawValue - 1] += density
                    }
                    let sum = like.reduce(0, +)
                    logWeight += log(sum)
                    perSyllable.append(like.map { $0 / sum })
                }
                hypotheses.append((logWeight, center, perSyllable))
            }
        }

        let best = hypotheses.map(\.logWeight).max() ?? 0
        var centerSum = 0.0, weightSum = 0.0
        for h in hypotheses {
            let w = exp(h.logWeight - best)
            centerSum += w * h.center
            weightSum += w
            for (i, p) in h.perSyllable.enumerated() {
                for t in 0..<4 { totals[i][t] += w * p[t] }
            }
        }
        let probabilities = totals.map { row in
            let sum = row.reduce(0, +)
            return Dictionary(uniqueKeysWithValues: zip(tones, row.map { $0 / sum }))
        }
        return Result(probabilities: probabilities, center: centerSum / weightSum)
    }

    private static func bell(_ x: Double, _ mean: Double, _ sd: Double) -> Double {
        let z = (x - mean) / sd
        // The small constant keeps one odd measurement from outvoting everything else.
        return (exp(-z * z / 2) + 0.003) / sd
    }
}
