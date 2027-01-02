import SwiftUI

struct StoryView: View {
    @Environment(AppDependencies.self) private var deps
    @Environment(\.dismiss) private var dismiss

    let unit: CourseUnit
    let pack: LanguagePack

    @State private var answers: [Int: Bool] = [:]
    @State private var reply = ""
    @State private var voice = ReferenceVoiceService()

    private var story: CourseStory { unit.story }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                Text(story.title).font(.title.bold())
                ListenButtons(text: story.text, locale: pack.id, voice: voice)
                Text(story.text).font(.title3).lineSpacing(6).textSelection(.enabled)
                LessonCard {
                    ForEach(story.glossary, id: \.self) { entry in
                        Text("**\(entry.text)**: \(entry.translation)")
                    }
                }
                Text("True or false?").font(.title2.bold())
                ForEach(Array(story.claims.enumerated()), id: \.offset) { index, claim in
                    claimRow(index, claim)
                }
                Text("Write back").font(.title2.bold())
                Text(story.replyTask)
                GermanField(placeholder: "Your answer", text: $reply, isMultiline: true)
                Text("The app can't check free writing yet, so this part is just for practice and isn't saved.")
                    .font(.footnote).foregroundStyle(.secondary)
                WideButton(title: "Done", isDisabled: answers.count < story.claims.count, action: finish)
            }
            .padding()
            .frame(maxWidth: 700)
            .frame(maxWidth: .infinity)
        }
        .navigationTitle("Story")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.hidden, for: .tabBar)
        .onDisappear { voice.stop() }
    }

    private func claimRow(_ index: Int, _ claim: CourseStory.Claim) -> some View {
        LessonCard {
            Text(claim.text).font(.title3)
            if let answer = answers[index] {
                let isRight = answer == claim.isTrue
                Label(
                    isRight ? "Right" : "No, it's \(claim.isTrue ? "true" : "false")",
                    systemImage: isRight ? "checkmark.circle.fill" : "xmark.circle.fill"
                )
                .foregroundStyle(isRight ? .green : .orange)
            } else {
                HStack {
                    Button("True") { answers[index] = true }
                    Button("False") { answers[index] = false }
                }
                .buttonStyle(.bordered)
            }
        }
    }

    private func finish() {
        var progress = deps.adaptiveStore.courseProgress(for: unit.packId)
        progress.readStories.insert(unit.unit)
        deps.adaptiveStore.saveCourseProgress(progress, for: unit.packId)
        dismiss()
    }
}
