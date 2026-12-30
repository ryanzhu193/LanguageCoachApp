import SwiftUI

struct PracticeHomeView: View {
    @Environment(AppDependencies.self) private var deps

    var body: some View {
        NavigationStack {
            List {
                if deps.packs.isEmpty {
                    ContentUnavailableView(
                        "No Language Packs Found",
                        systemImage: "doc.badge.plus",
                        description: Text("Add *.pack.json and *.deck.json files under Resources/LanguagePacks.")
                    )
                } else {
                    languagePickerSection

                    if let bundle = deps.activeBundle {
                        packOverviewSection(bundle)
                        drillsSection(bundle)
                        deckPreviewSection(bundle)
                    }
                }
            }
            .navigationTitle("Language Coach")
        }
    }

    private var languagePickerSection: some View {
        @Bindable var bindableDeps = deps
        return Section("Language Pack") {
            Picker("Active Language", selection: $bindableDeps.selectedPackId) {
                ForEach(deps.packs) { bundle in
                    Text(bundle.pack.displayName).tag(bundle.pack.id)
                }
            }
            .pickerStyle(.menu)
        }
    }

    private func packOverviewSection(_ bundle: LanguagePackBundle) -> some View {
        let dueCount = deps.adaptiveStore.dueCards(in: bundle).count
        return Section("Pack Capabilities") {
            LabeledContent("Locale / ID", value: bundle.pack.id)
            LabeledContent("Script", value: bundle.pack.scriptType)
            LabeledContent("Azure Tier 2", value: bundle.pack.supportsAzureAssessment ? "Supported" : "Tier 1 only")
            LabeledContent("Prosody Scoring", value: bundle.pack.supportsProsody ? "Enabled" : "Off")
            LabeledContent("PencilKit Canvas", value: bundle.pack.usesPencilCanvas ? "Enabled" : "Off")
            LabeledContent("Cards Due (SRS)", value: "\(dueCount) / \(bundle.cards.count)")

            QuotaMeterView(
                usedMinutes: deps.quotaTracker.usedMinutes(),
                capMinutes: deps.quotaTracker.monthlyCapMinutes
            )
            .listRowInsets(EdgeInsets(top: 8, leading: 12, bottom: 8, trailing: 12))
        }
    }

    private func drillsSection(_ bundle: LanguagePackBundle) -> some View {
        Section("Practice Modes") {
            NavigationLink {
                SpeakingDrillView(bundle: bundle)
            } label: {
                Label {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Speaking & Pronunciation Ladder")
                            .font(.headline)
                        Text("Tier 1 on-device • Tier 2 Azure • Tier 3 Gemini Fix-It")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                } icon: {
                    Image(systemName: "mic.fill")
                        .foregroundStyle(.blue)
                }
            }

            NavigationLink {
                DictationWritingView(bundle: bundle)
            } label: {
                Label {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(bundle.pack.usesPencilCanvas ? "Dictation & Handwriting" : "Dictation & Spelling")
                            .font(.headline)
                        Text(
                            bundle.pack.usesPencilCanvas
                                ? "Character diff + PencilKit canvas"
                                : "Character-level diff + error tagging"
                        )
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    }
                } icon: {
                    Image(systemName: bundle.pack.usesPencilCanvas ? "pencil.and.outline" : "keyboard")
                        .foregroundStyle(.green)
                }
            }
        }
    }

    private func deckPreviewSection(_ bundle: LanguagePackBundle) -> some View {
        Section("Seed Deck (\(bundle.cards.count) cards)") {
            ForEach(bundle.cards.prefix(5)) { card in
                VStack(alignment: .leading, spacing: 2) {
                    HStack {
                        Text(card.prompt)
                            .font(.body.weight(.semibold))
                        if let romanization = card.romanization {
                            Text(romanization)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                    Text(card.translation)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
        }
    }
}
