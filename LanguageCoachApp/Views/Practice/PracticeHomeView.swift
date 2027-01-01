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
                        if let course = deps.courses[bundle.pack.id] {
                            CourseHomeSections(course: course, pack: bundle.pack)
                        }
                        drillsSection(bundle)
                        deckPreviewSection(bundle)
                        technicalDetailsSection(bundle)
                    }
                }
            }
            .navigationTitle("Language Coach")
        }
    }

    private var languagePickerSection: some View {
        @Bindable var bindableDeps = deps
        return Section("Language") {
            Picker("I'm learning", selection: $bindableDeps.selectedPackId) {
                ForEach(deps.packs) { bundle in
                    Text(bundle.pack.displayName).tag(bundle.pack.id)
                }
            }
            .pickerStyle(.menu)
        }
    }

    private func technicalDetailsSection(_ bundle: LanguagePackBundle) -> some View {
        Section {
            DisclosureGroup("Technical details") {
                LabeledContent("Language code", value: bundle.pack.id)
                LabeledContent("Script", value: bundle.pack.scriptType)
                LabeledContent("Azure scoring", value: bundle.pack.supportsAzureAssessment ? "Supported" : "Off")
                LabeledContent("Azure melody scoring", value: bundle.pack.supportsProsody ? "Enabled" : "Off")
                LabeledContent("Handwriting", value: bundle.pack.usesPencilCanvas ? "Enabled" : "Off")
            }
        }
    }

    private func drillsSection(_ bundle: LanguagePackBundle) -> some View {
        Section("Practice") {
            NavigationLink {
                SpeakingDrillView(bundle: bundle)
            } label: {
                Label {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Speaking")
                            .font(.headline)
                        Text("Record yourself and see what to improve")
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
                        Text(bundle.pack.usesPencilCanvas ? "Writing" : "Spelling")
                            .font(.headline)
                        Text(
                            bundle.pack.usesPencilCanvas
                                ? "Type or write the characters"
                                : "Type the word and check it"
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
        Section("Cards (\(deps.adaptiveStore.dueCards(in: bundle).count) of \(bundle.cards.count) to review)") {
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
