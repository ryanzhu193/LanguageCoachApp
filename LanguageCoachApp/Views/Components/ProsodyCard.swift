import Charts
import SwiftUI

/// Pitch graph plus one line of feedback per syllable, word or phrase.
struct ProsodyCard: View {
    let report: ProsodyReport
    let mode: ProsodyMode
    /// True when speech recognition did not hear the card's words, so the melody may belong to other words.
    let wordsMissed: Bool

    private var targetName: String { mode == .tones ? "Target" : "Model voice" }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Label(mode == .tones ? "Tones" : "Stress & Melody", systemImage: "waveform.path")
                .font(.headline)
                .foregroundStyle(.teal)

            if let problem = report.problem {
                Text(problem).font(.subheadline)
            } else {
                if wordsMissed {
                    Text("The words weren't recognised, so take this with a pinch of salt.")
                        .font(.caption)
                        .foregroundStyle(.orange)
                }
                if !report.curve.isEmpty { chart }
                ForEach(report.checks) { check in row(check) }
                Text("An on-device estimate from your pitch and timing. Free, and no quota used.")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding()
        .background(Color.teal.opacity(0.08), in: RoundedRectangle(cornerRadius: 14))
    }

    private var chart: some View {
        Chart {
            ForEach(report.target) { point in
                LineMark(
                    x: .value("Syllable", point.x),
                    y: .value("Pitch", point.semitones),
                    series: .value("Part", "target-\(point.segment)")
                )
                .foregroundStyle(by: .value("Voice", targetName))
                .lineStyle(StrokeStyle(lineWidth: 3, lineCap: .round, dash: [2, 6]))
            }
            ForEach(report.curve) { point in
                LineMark(
                    x: .value("Syllable", point.x),
                    y: .value("Pitch", point.semitones),
                    series: .value("Part", "you-\(point.segment)")
                )
                .foregroundStyle(by: .value("Voice", "You"))
                .lineStyle(StrokeStyle(lineWidth: 3, lineCap: .round))
            }
        }
        .chartForegroundStyleScale(["You": Color.teal, targetName: Color.gray])
        .chartXScale(domain: 0...Double(max(1, report.syllables.count)))
        .chartXAxis {
            AxisMarks(values: report.syllables.indices.map { Double($0) + 0.5 }) { value in
                AxisValueLabel {
                    if let x = value.as(Double.self), report.syllables.indices.contains(Int(x)) {
                        Text(report.syllables[Int(x)])
                    }
                }
            }
            AxisMarks(values: report.syllables.indices.map(Double.init)) { _ in AxisGridLine() }
        }
        .chartYAxis(.hidden)
        .frame(height: 150)
        .accessibilityLabel("Pitch graph of your recording compared with the \(targetName.lowercased())")
    }

    private func row(_ check: ProsodyCheck) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: icon(check.verdict))
                .foregroundStyle(color(check.verdict))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                HStack {
                    Text(check.title).font(.subheadline.weight(.semibold))
                    Spacer()
                    Text(check.verdict.label).font(.caption.bold()).foregroundStyle(color(check.verdict))
                }
                Text(check.detail).font(.footnote).foregroundStyle(.secondary)
            }
        }
        .accessibilityElement(children: .combine)
    }

    private func icon(_ verdict: ProsodyVerdict) -> String {
        switch verdict {
        case .good: return "checkmark.circle.fill"
        case .close: return "circle.lefthalf.filled"
        case .retry: return "arrow.counterclockwise.circle.fill"
        case .unclear: return "questionmark.circle"
        }
    }

    private func color(_ verdict: ProsodyVerdict) -> Color {
        switch verdict {
        case .good: return .green
        case .close: return .orange
        case .retry: return .red
        case .unclear: return .secondary
        }
    }
}
