import SwiftUI

/// Bars that move with a sound, and lie flat when it is silent.
struct SoundWave: View {
    let color: Color
    /// From 0 to 1, read about 20 times a second.
    let level: () -> Double

    private let bars = 21

    var body: some View {
        TimelineView(.animation(minimumInterval: 0.05)) { timeline in
            // Quiet speech sits around the middle of the scale, so the lowest part is left out.
            let loudness = max(0, (level() - 0.25) / 0.6)
            let time = timeline.date.timeIntervalSinceReferenceDate
            HStack(spacing: 4) {
                ForEach(0..<bars, id: \.self) { index in
                    Capsule().fill(color).frame(width: 5, height: height(index, loudness, time))
                }
            }
            .animation(.linear(duration: 0.08), value: time)
        }
        .frame(height: 48)
        .accessibilityHidden(true)
    }

    /// Tallest in the middle, with each bar moving at its own pace.
    private func height(_ index: Int, _ loudness: Double, _ time: Double) -> CGFloat {
        let fromMiddle = abs(Double(index) - Double(bars - 1) / 2) / Double(bars)
        let wobble = 0.65 + 0.35 * sin(time * (7 + Double(index % 5)) + Double(index) * 1.7)
        return 5 + 43 * min(1, loudness) * (1 - 1.3 * fromMiddle) * wobble
    }
}
