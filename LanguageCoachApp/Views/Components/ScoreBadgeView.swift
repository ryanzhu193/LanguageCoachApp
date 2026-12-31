import SwiftUI

struct ScoreBadgeView: View {
    let label: String
    let score: Double

    private var tintColor: Color {
        switch score {
        case 85...: return .green
        case 70..<85: return .orange
        default: return .red
        }
    }

    var body: some View {
        VStack(spacing: 4) {
            Text("\(Int(score.rounded()))")
                .font(.title3.bold().monospacedDigit())
                .foregroundStyle(tintColor)
            Text(label)
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
        .frame(minWidth: 64)
        .padding(.vertical, 8)
        .padding(.horizontal, 10)
        .background(tintColor.opacity(0.12), in: RoundedRectangle(cornerRadius: 12))
    }
}
