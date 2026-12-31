import Foundation

/// One 10 ms slice of analysed speech.
public struct ProsodyFrame: Sendable, Equatable {
    /// Fundamental frequency in Hz, or nil when the voice is not vibrating (silence, "s", "t", ...).
    public var f0: Double?
    /// Overall loudness in dB relative to digital full scale.
    public var energy: Double
    /// Loudness of the vowel band only. Vowels stand out here; hiss, hum and nasals do not.
    public var vowelEnergy: Double
}

/// Measures how the pitch of the voice moves over time.
/// Pure Swift with no Apple frameworks, so it can be tested anywhere and ported to web/Android.
///
/// Method: normalised cross-correlation finds several candidate pitches per frame, then a
/// Viterbi search picks the smoothest path. The search is what avoids "octave errors",
/// where a tracker jumps to half or double the real pitch and ruins a tone contour.
public enum PitchTracker {
    public static let hop = 0.01
    static let minHz = 60.0
    static let maxHz = 500.0

    /// Semitones make a man's and a woman's identical melody look identical.
    public static func semitones(_ hz: Double) -> Double { 12 * log2(hz / 100) }

    public static func track(samples input: [Float], sampleRate: Double) -> [ProsodyFrame] {
        guard sampleRate >= 8_000, input.count > Int(sampleRate * 0.08) else { return [] }

        let mean = input.reduce(Float(0), +) / Float(input.count)
        let centered = input.map { $0 - mean }
        let vowelBand = bandPass(centered, low: 400, high: 3_000, rate: sampleRate)

        // Pitch only needs low frequencies, so work at about 8 kHz to keep this fast.
        let step = max(1, Int((sampleRate / 8_000).rounded()))
        let rate = sampleRate / Double(step)
        let smooth = lowPass(lowPass(centered, cutoff: 900, rate: sampleRate), cutoff: 900, rate: sampleRate)
        let x = stride(from: 0, to: smooth.count, by: step).map { smooth[$0] }

        let frameCount = Int(Double(input.count) / sampleRate / hop)
        let window = Int(0.03 * rate)
        let minLag = Int(rate / maxHz)
        let maxLag = Int((rate / minHz).rounded(.up))

        var frames: [ProsodyFrame] = []
        frames.reserveCapacity(frameCount)
        for i in 0..<frameCount {
            let center = Int((Double(i) + 0.5) * hop * sampleRate)
            let half = Int(0.0125 * sampleRate)
            frames.append(ProsodyFrame(
                f0: nil,
                energy: decibels(centered, center - half, center + half),
                vowelEnergy: decibels(vowelBand, center - half, center + half)
            ))
        }

        let loud = percentile(frames.map(\.energy), 0.95)
        let quiet = percentile(frames.map(\.energy), 0.05)
        let gate = max(loud - 35, min(quiet + 6, loud - 12))

        var candidates: [[(hz: Double, strength: Double)]] = []
        candidates.reserveCapacity(frameCount)
        for i in 0..<frameCount {
            guard frames[i].energy > gate else { candidates.append([]); continue }
            let center = Int((Double(i) + 0.5) * hop * rate)
            candidates.append(pitchCandidates(x, center: center, window: window,
                                              minLag: minLag, maxLag: maxLag, rate: rate))
        }

        for (i, hz) in bestPath(candidates).enumerated() { frames[i].f0 = hz }
        removeIsolatedVoicing(&frames)
        return frames
    }

    // MARK: - Pitch candidates

    private static func pitchCandidates(
        _ x: [Float], center: Int, window: Int, minLag: Int, maxLag: Int, rate: Double
    ) -> [(hz: Double, strength: Double)] {
        var ncc = [Double](repeating: 0, count: maxLag + 2)
        x.withUnsafeBufferPointer { p in
            for lag in (minLag - 1)...(maxLag + 1) {
                // Centre both windows on the frame so fast tone 4 falls are not smeared sideways.
                let a = center - (window + lag) / 2
                let b = a + lag
                guard a >= 0, b + window <= p.count else { continue }
                var cross: Float = 0, ea: Float = 0, eb: Float = 0
                for k in 0..<window {
                    let u = p[a + k], v = p[b + k]
                    cross += u * v; ea += u * u; eb += v * v
                }
                ncc[lag] = Double(cross) / (Double(ea) * Double(eb) + 1e-12).squareRoot()
            }
        }

        var peaks: [(hz: Double, strength: Double)] = []
        for lag in minLag...maxLag where ncc[lag] > 0.35 && ncc[lag] >= ncc[lag - 1] && ncc[lag] > ncc[lag + 1] {
            let l = ncc[lag - 1], c = ncc[lag], r = ncc[lag + 1]
            let curve = l - 2 * c + r
            let shift = abs(curve) > 1e-9 ? 0.5 * (l - r) / curve : 0
            let exact = Double(lag) + max(-0.5, min(0.5, shift))
            // Small penalty on long lags: a true pitch also correlates at twice its period.
            peaks.append((rate / exact, c - 0.06 * Double(lag) / Double(maxLag)))
        }
        return Array(peaks.sorted { $0.strength > $1.strength }.prefix(6))
    }

    private static func bestPath(_ candidates: [[(hz: Double, strength: Double)]]) -> [Double?] {
        let unvoicedScore = 0.52
        let voicingChange = 0.18
        let jumpCost = 0.09 // per semitone per frame beyond normal movement

        // State 0 is "unvoiced"; state k is candidate k - 1.
        var scores: [Double] = [0]
        var back: [[Int]] = []
        for (i, now) in candidates.enumerated() {
            let before = i > 0 ? candidates[i - 1] : []
            var next = [Double](repeating: -.infinity, count: now.count + 1)
            var from = [Int](repeating: 0, count: now.count + 1)
            for state in 0...now.count {
                let local = state == 0 ? unvoicedScore : now[state - 1].strength
                for previous in 0..<scores.count {
                    var cost = 0.0
                    if (state == 0) != (previous == 0) {
                        cost = voicingChange
                    } else if state > 0 {
                        let jump = abs(12 * log2(now[state - 1].hz / before[previous - 1].hz))
                        cost = jumpCost * max(0, jump - 0.7)
                    }
                    let total = scores[previous] + local - cost
                    if total > next[state] { next[state] = total; from[state] = previous }
                }
            }
            scores = next
            back.append(from)
        }

        var path = [Double?](repeating: nil, count: candidates.count)
        var state = scores.indices.max { scores[$0] < scores[$1] } ?? 0
        for i in stride(from: candidates.count - 1, through: 0, by: -1) {
            path[i] = state == 0 ? nil : candidates[i][state - 1].hz
            state = back[i][state]
        }
        return path
    }

    /// Voicing shorter than 30 ms is noise, not a vowel.
    private static func removeIsolatedVoicing(_ frames: inout [ProsodyFrame]) {
        var i = 0
        while i < frames.count {
            guard frames[i].f0 != nil else { i += 1; continue }
            var j = i
            while j < frames.count, frames[j].f0 != nil { j += 1 }
            if j - i < 3 { for k in i..<j { frames[k].f0 = nil } }
            i = j
        }
    }

    // MARK: - Small DSP helpers

    public static func percentile(_ values: [Double], _ fraction: Double) -> Double {
        guard !values.isEmpty else { return 0 }
        let sorted = values.sorted()
        return sorted[min(sorted.count - 1, max(0, Int(Double(sorted.count - 1) * fraction + 0.5)))]
    }

    private static func decibels(_ x: [Float], _ from: Int, _ to: Int) -> Double {
        let a = max(0, from), b = min(x.count, to)
        guard b > a else { return -100 }
        var sum: Float = 0
        for k in a..<b { sum += x[k] * x[k] }
        return max(-100, 10 * log10(Double(sum) / Double(b - a) + 1e-10))
    }

    private static func lowPass(_ x: [Float], cutoff: Double, rate: Double) -> [Float] {
        biquad(x, cutoff: cutoff, rate: rate, highPass: false)
    }

    private static func bandPass(_ x: [Float], low: Double, high: Double, rate: Double) -> [Float] {
        biquad(biquad(x, cutoff: low, rate: rate, highPass: true), cutoff: high, rate: rate, highPass: false)
    }

    /// Second-order Butterworth filter.
    private static func biquad(_ x: [Float], cutoff: Double, rate: Double, highPass: Bool) -> [Float] {
        let w = 2 * Double.pi * cutoff / rate
        let alpha = sin(w) / 2.0.squareRoot()
        let a0 = 1 + alpha
        let edge = highPass ? (1 + cos(w)) / 2 : (1 - cos(w)) / 2
        let b0 = Float(edge / a0), b1 = Float((highPass ? -2 : 2) * edge / a0)
        let a1 = Float(-2 * cos(w) / a0), a2 = Float((1 - alpha) / a0)
        var x1: Float = 0, x2: Float = 0, y1: Float = 0, y2: Float = 0
        return x.map { v in
            let y = b0 * v + b1 * x1 + b0 * x2 - a1 * y1 - a2 * y2
            x2 = x1; x1 = v; y2 = y1; y1 = y
            return y
        }
    }
}
