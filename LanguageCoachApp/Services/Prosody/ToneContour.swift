import Foundation

/// The pitch curve of one syllable, reduced to ten evenly spaced points in semitones.
public struct ToneContour: Sendable, Equatable {
    public static let pointCount = 10
    public let points: [Double]

    public init(points: [Double]) { self.points = points }

    /// Returns nil when too little of the syllable was voiced to say anything honest about its pitch.
    public init?(frames: [ProsodyFrame], span: SyllableSpan) {
        let peak = span.range.map { frames[$0].energy }.max() ?? 0
        var voiced = span.range.filter { frames[$0].f0 != nil && frames[$0].energy > peak - 22 }
        guard voiced.count >= 6 else { return nil }
        // The first and last instants are bent by consonants and by the voice switching on and off.
        let trim = max(1, voiced.count / 12)
        voiced = Array(voiced.dropFirst(trim).dropLast(trim))
        guard let first = voiced.first, let last = voiced.last, last > first else { return nil }

        let pitch = voiced.map { PitchTracker.semitones(frames[$0].f0 ?? 100) }
        var result: [Double] = []
        var k = 0
        for i in 0..<Self.pointCount {
            let t = Double(first) + Double(last - first) * Double(i) / Double(Self.pointCount - 1)
            while k < voiced.count - 2, Double(voiced[k + 1]) < t { k += 1 }
            let a = Double(voiced[k]), b = Double(voiced[k + 1])
            result.append(pitch[k] + (pitch[k + 1] - pitch[k]) * max(0, min(1, (t - a) / (b - a))))
        }
        points = result
    }

    /// Average height, overall slope and bend: three numbers that describe any tone shape.
    public var shape: (height: Double, slope: Double, bend: Double) {
        let n = Double(points.count)
        var h = 0.0, s = 0.0, b = 0.0
        for (i, p) in points.enumerated() {
            let x = (Double(i) + 0.5) / n
            h += p / n
            s -= p * cos(Double.pi * x) * 2 / n
            b += p * cos(2 * Double.pi * x) * 2 / n
        }
        return (h, s, b)
    }
}
