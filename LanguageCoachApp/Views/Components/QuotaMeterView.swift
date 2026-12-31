import SwiftUI

struct QuotaMeterView: View {
    let usedMinutes: Double
    let capMinutes: Double

    private var fraction: Double {
        guard capMinutes > 0 else { return 1.0 }
        return min(1.0, usedMinutes / capMinutes)
    }

    private var meterColor: Color {
        switch fraction {
        case ..<0.7: return .blue
        case 0.7..<0.9: return .orange
        default: return .red
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("Detailed scoring this month")
                    .font(.subheadline.weight(.medium))
                Spacer()
                Text(String(format: "%.1f / %.0f min", usedMinutes, capMinutes))
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
            }
            ProgressView(value: fraction)
                .tint(meterColor)
            Text("Azure gives you 5 free hours a month. Quick checks never use them.")
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
        .padding(12)
        .background(.quaternary.opacity(0.4), in: RoundedRectangle(cornerRadius: 12))
    }
}
