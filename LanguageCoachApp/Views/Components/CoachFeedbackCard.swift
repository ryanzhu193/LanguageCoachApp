import SwiftUI

struct CoachFeedbackCard: View {
    let feedback: CoachFeedback

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label("Tier 3 Fix-It Coach", systemImage: "sparkles")
                .font(.headline)
                .foregroundStyle(.indigo)

            VStack(alignment: .leading, spacing: 4) {
                Text("Observed Issue")
                    .font(.caption.bold())
                    .foregroundStyle(.secondary)
                Text(feedback.observedIssue)
                    .font(.subheadline)
            }

            VStack(alignment: .leading, spacing: 4) {
                Text("Physical Adjustment")
                    .font(.caption.bold())
                    .foregroundStyle(.secondary)
                Text(feedback.physicalAdjustment)
                    .font(.subheadline)
            }

            VStack(alignment: .leading, spacing: 4) {
                Text("Minimal Pair Drill")
                    .font(.caption.bold())
                    .foregroundStyle(.secondary)
                Text(feedback.minimalPair)
                    .font(.subheadline.weight(.medium))
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding()
        .background(Color.indigo.opacity(0.08), in: RoundedRectangle(cornerRadius: 14))
        .overlay(
            RoundedRectangle(cornerRadius: 14)
                .stroke(Color.indigo.opacity(0.25), lineWidth: 1)
        )
    }
}
