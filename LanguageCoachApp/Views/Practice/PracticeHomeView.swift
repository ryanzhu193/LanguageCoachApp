import SwiftUI

/// Every screen reachable from Practice. Links carry only this value, so a screen and its audio
/// services are created when it opens and not each time the list is drawn.
enum PracticeRoute: Hashable {
    case speaking, writing
    case courseMap, lesson(goalId: String), story(unit: Int), mission(unit: Int)
    case freeChat, mistakeTest, goalChat(goalId: String), missionChat(unit: Int)
}

struct PracticeHomeView: View {
    @Environment(AppDependencies.self) private var deps
    @AppStorage("live_correction_style") private var correctionStyle = CorrectionStyle.balanced

    var body: some View {
        NavigationStack {
            GroupedPage {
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
                            CourseHomeSections(course: course)
                        }
                        drillsSection(bundle)
                        deckPreviewSection(bundle)
                        technicalDetailsSection(bundle)
                    }
                }
            }
            .navigationTitle("Language Coach")
            .navigationDestination(for: PracticeRoute.self) { route in
                if let bundle = deps.activeBundle { destination(route, bundle) }
            }
        }
    }

    @ViewBuilder private func destination(_ route: PracticeRoute, _ bundle: LanguagePackBundle) -> some View {
        switch route {
        case .speaking: SpeakingDrillView(bundle: bundle)
        case .writing: DictationWritingView(bundle: bundle)
        default:
            if let course = deps.courses[bundle.pack.id] { courseDestination(route, course, bundle.pack) }
        }
    }

    @ViewBuilder private func courseDestination(_ route: PracticeRoute, _ course: Course, _ pack: LanguagePack) -> some View {
        switch route {
        case .speaking, .writing: EmptyView()
        case .courseMap: CourseMapView(course: course)
        case .lesson(let goalId): LessonView(course: course, pack: pack, goalId: goalId)
        case .story(let number):
            if let unit = course.unit(number) { StoryView(unit: unit, pack: pack) }
        case .mission(let number):
            if let unit = course.unit(number) { MissionView(unit: unit, course: course, pack: pack) }
        case .freeChat:
            let progress = deps.adaptiveStore.courseProgress(for: course.packId)
            LiveConversationView(scenario: .freeChat(course: course, progress: progress, style: correctionStyle), course: course)
        case .mistakeTest: LiveConversationView(scenario: .mistakeTest(course: course), course: course)
        case .goalChat(let goalId):
            if let goal = course.goal(goalId) {
                LiveConversationView(scenario: .goal(goal, course: course, style: correctionStyle), course: course)
            }
        case .missionChat(let number):
            if let unit = course.unit(number) {
                LiveConversationView(scenario: .mission(unit, course: course, style: correctionStyle), course: course)
            }
        }
    }

    private var languagePickerSection: some View {
        @Bindable var bindableDeps = deps
        return GroupedSection(title: "Language") {
            GroupedRow {
                HStack {
                    Text("I'm learning")
                    Spacer()
                    Picker("I'm learning", selection: $bindableDeps.selectedPackId) {
                        ForEach(deps.packs) { bundle in
                            Text(bundle.pack.displayName).tag(bundle.pack.id)
                        }
                    }
                    .pickerStyle(.menu)
                    .labelsHidden()
                    .fixedSize()
                }
            }
        }
    }

    private func technicalDetailsSection(_ bundle: LanguagePackBundle) -> some View {
        GroupedSection(title: "") {
            GroupedRow { DisclosureGroup("Technical details") {
                LabeledContent("Language code", value: bundle.pack.id)
                LabeledContent("Script", value: bundle.pack.scriptType)
                LabeledContent("Azure scoring", value: bundle.pack.supportsAzureAssessment ? "Supported" : "Off")
                LabeledContent("Azure melody scoring", value: bundle.pack.supportsProsody ? "Enabled" : "Off")
                LabeledContent("Handwriting", value: bundle.pack.usesPencilCanvas ? "Enabled" : "Off")
            } }
        }
    }

    private func drillsSection(_ bundle: LanguagePackBundle) -> some View {
        GroupedSection(title: "Practice") {
            GroupedLink(route: .speaking) {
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

            GroupedLink(route: .writing) {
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
        GroupedSection(title: "Cards (\(deps.adaptiveStore.dueCards(in: bundle).count) of \(bundle.cards.count) to review)") {
            ForEach(bundle.cards.prefix(5)) { card in
                GroupedRow { VStack(alignment: .leading, spacing: 2) {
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
                } }
            }
        }
    }
}
