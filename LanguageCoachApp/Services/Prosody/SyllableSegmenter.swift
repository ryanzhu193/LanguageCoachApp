import Foundation

/// The part of a recording that belongs to one syllable (frame indices, 10 ms each).
public struct SyllableSpan: Sendable, Equatable {
    /// Whole syllable, up to the start of the next one.
    public let range: Range<Int>
    /// The vowel core: the loud, voiced part.
    public let nucleus: Range<Int>
    /// Loudest vowel-band level in the syllable, in dB.
    public let peak: Double

    public var nucleusSeconds: Double { Double(nucleus.count) * PitchTracker.hop }
}

/// Splits a recording into the number of syllables we already know the card has.
///
/// Knowing the count makes this much more reliable than guessing: dynamic programming tries every
/// way to cut the speech into N pieces and keeps the one whose cuts fall in the quiet dips between vowels.
public enum SyllableSegmenter {
    public static func segment(_ frames: [ProsodyFrame], count: Int) -> [SyllableSpan]? {
        guard count > 0, let speech = speechRange(frames) else { return nil }
        let level = smoothed(frames.map(\.vowelEnergy))
        let n = speech.count
        let minLength = 6
        guard n >= count * minLength else { return nil }

        let average = Double(n) / Double(count)
        let maxLength = min(n, max(Int(average * 4), 40))
        let base = speech.lowerBound

        // best[k][e]: best score for k syllables ending at offset e.
        var best = [[Double]](repeating: [Double](repeating: -.infinity, count: n + 1), count: count + 1)
        var from = [[Int]](repeating: [Int](repeating: 0, count: n + 1), count: count + 1)
        best[0][0] = 0

        var voicedBefore = [0]
        for i in 0..<n { voicedBefore.append(voicedBefore[i] + (frames[base + i].f0 == nil ? 0 : 1)) }
        let floor = level[speech].min() ?? -100

        for start in 0..<n {
            guard (0..<count).contains(where: { best[$0][start] > -.infinity }) else { continue }
            let left = start == 0 ? floor : level[base + start]
            var peak = -Double.infinity
            for length in 1...maxLength {
                let end = start + length
                if end > n { break }
                peak = max(peak, level[base + end - 1])
                guard length >= minLength, voicedBefore[end] - voicedBefore[start] >= 3 else { continue }
                let right = end == n ? floor : level[base + end]
                let rise = min(12, peak - left) + min(12, peak - right)
                let odd = log(Double(length) / average) / 0.5
                let score = rise - 2.5 * odd * odd
                for k in 0..<count where best[k][start] + score > best[k + 1][end] {
                    best[k + 1][end] = best[k][start] + score
                    from[k + 1][end] = start
                }
            }
        }
        guard best[count][n] > -.infinity else { return nil }

        var cuts = [n]
        for k in stride(from: count, to: 0, by: -1) { cuts.append(from[k][cuts[cuts.count - 1]]) }
        cuts.reverse()

        return (0..<count).map { k in
            let range = (base + cuts[k])..<(base + cuts[k + 1])
            let top = range.max { level[$0] < level[$1] } ?? range.lowerBound
            let limit = level[top] - 10
            var a = top, b = top
            while a > range.lowerBound, level[a - 1] >= limit { a -= 1 }
            while b < range.upperBound - 1, level[b + 1] >= limit { b += 1 }
            return SyllableSpan(range: range, nucleus: a..<(b + 1), peak: level[top])
        }
    }

    /// Start of the first to end of the last stretch of voice that is long and loud enough to be speech.
    /// Clicks, breaths and hum around the words would otherwise be counted as syllables.
    public static func speechRange(_ frames: [ProsodyFrame]) -> Range<Int>? {
        var runs: [Range<Int>] = []
        var start: Int?
        for i in 0...frames.count {
            let voiced = i < frames.count && frames[i].f0 != nil
            if voiced, start == nil { start = i }
            if !voiced, let s = start { runs.append(s..<i); start = nil }
        }
        let peaks = runs.map { run in run.map { frames[$0].vowelEnergy }.max() ?? -100 }
        guard let loudest = peaks.max() else { return nil }
        let speech = zip(runs, peaks).filter { $0.count >= 5 && $1 > loudest - 20 }.map(\.0)
        guard let first = speech.first, let last = speech.last else { return nil }
        return first.lowerBound..<last.upperBound
    }

    private static func smoothed(_ x: [Double]) -> [Double] {
        x.indices.map { i in
            var sum = 0.0, weight = 0.0
            for (offset, w) in [(-2, 1.0), (-1, 2.0), (0, 3.0), (1, 2.0), (2, 1.0)] where x.indices.contains(i + offset) {
                sum += x[i + offset] * w; weight += w
            }
            return sum / weight
        }
    }
}
