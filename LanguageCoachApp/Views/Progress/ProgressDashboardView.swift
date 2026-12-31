import SwiftUI

struct ProgressDashboardView: View {
    @Environment(AppDependencies.self) private var deps

    var body: some View {
        NavigationStack {
            List {
                if let bundle = deps.activeBundle {
                    let packId = bundle.pack.id

                    Section("Overview") {
                        LabeledContent("Language", value: bundle.pack.displayName)
                        LabeledContent("Cards to review", value: "\(deps.adaptiveStore.dueCards(in: bundle).count)")
                        LabeledContent("Practice attempts", value: "\(deps.adaptiveStore.snapshot.sessionLogs.filter { $0.packId == packId }.count)")
                    }

                    Section("Sounds to work on") {
                        let stats = deps.adaptiveStore.weakPhonemes(for: packId)
                        if stats.isEmpty {
                            Text("Your trickiest sounds will show up here after some speaking practice.")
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

                    Section("Writing mistakes") {
                        let counts = deps.adaptiveStore.errorTagCounts(for: packId)
                        if counts.isEmpty {
                            Text("No writing mistakes yet.")
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                        } else {
                            ForEach(counts, id: \.tag.id) { item in
                                LabeledContent(item.tag.displayName, value: "\(item.count)")
                            }
                        }
                    }

                    Section("Recent practice") {
                        let sessions = deps.adaptiveStore.recentSessions(for: packId)
                        if sessions.isEmpty {
                            Text("No practice yet.")
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                        } else {
                            ForEach(sessions) { session in
                                HStack {
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text("\(bundle.cards.first { $0.id == session.cardId }?.prompt ?? session.cardId) • \(session.mode.rawValue.capitalized)")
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
