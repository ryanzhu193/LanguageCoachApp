import SwiftUI

struct ProgressDashboardView: View {
    @Environment(AppDependencies.self) private var deps

    var body: some View {
        NavigationStack {
            List {
                if let bundle = deps.activeBundle {
                    let packId = bundle.pack.id

                    Section("Active Pack") {
                        LabeledContent("Language", value: bundle.pack.displayName)
                        LabeledContent("Cards Due (SRS)", value: "\(deps.adaptiveStore.dueCards(in: bundle).count)")
                        LabeledContent("Total Sessions", value: "\(deps.adaptiveStore.snapshot.sessionLogs.filter { $0.packId == packId }.count)")
                    }

                    Section("Weakest Phonemes (phoneme_stats)") {
                        let stats = deps.adaptiveStore.weakPhonemes(for: packId)
                        if stats.isEmpty {
                            Text("Complete a speaking drill to populate phoneme statistics.")
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                        } else {
                            ForEach(stats) { stat in
                                HStack {
                                    Text("/\(stat.phoneme)/")
                                        .font(.headline.monospaced())
                                    Spacer()
                                    Text("\(stat.attempts) tries")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                    Text("\(Int(stat.averageScore.rounded()))/100")
                                        .font(.subheadline.bold().monospacedDigit())
                                        .foregroundStyle(stat.averageScore < deps.coachThreshold ? .red : .green)
                                }
                            }
                        }
                    }

                    Section("Writing Error Tags (writing_errors)") {
                        let counts = deps.adaptiveStore.errorTagCounts(for: packId)
                        if counts.isEmpty {
                            Text("No writing or dictation mistakes logged yet.")
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                        } else {
                            ForEach(counts, id: \.tag.id) { item in
                                LabeledContent(item.tag.displayName, value: "\(item.count)")
                            }
                        }
                    }

                    Section("Recent Sessions (session_logs)") {
                        let sessions = deps.adaptiveStore.recentSessions(for: packId)
                        if sessions.isEmpty {
                            Text("No sessions logged yet.")
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                        } else {
                            ForEach(sessions) { session in
                                HStack {
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text("\(session.cardId) • \(session.mode.rawValue.capitalized)")
                                            .font(.subheadline.weight(.medium))
                                        Text(session.timestamp, style: .relative)
                                            .font(.caption2)
                                            .foregroundStyle(.secondary)
                                    }
                                    Spacer()
                                    Text("\(Int(session.score.rounded()))%")
                                        .font(.subheadline.bold().monospacedDigit())
                                }
                            }
                        }
                    }
                }
            }
            .navigationTitle("Progress")
        }
    }
}
