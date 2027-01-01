import SwiftUI

/// Runs one lesson from the first exercise to the summary.
struct LessonView: View {
    @Environment(AppDependencies.self) private var deps
    @Environment(\.dismiss) private var dismiss

    let course: Course
    let pack: LanguagePack
    let goalId: String

    @State private var session: LessonSession?
    @State private var step: LessonStep?
    @State private var stepNumber = 0
    @State private var isDone = false
    @State private var voice = ReferenceVoiceService()

    private var goal: CourseGoal? { course.goal(goalId) }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                ProgressView(value: isDone ? 1 : session?.fractionDone ?? 0)
                content.id(stepNumber)
            }
            .padding()
            .frame(maxWidth: 700)
            .frame(maxWidth: .infinity)
        }
        .navigationTitle("Lesson")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear(perform: begin)
        .onDisappear { voice.stop() }
    }

    @ViewBuilder private var content: some View {
        if isDone {
            summary
        } else if let step, let goal {
            switch step {
            case .scene: SceneView(goal: goal, locale: pack.id, voice: voice, onContinue: advance)
            case .note(_, let kind): note(goal, kind)
            case .exercise(let exercise):
                ExerciseView(
                    exercise: exercise, course: course, pack: pack, voice: voice,
                    onResult: { record(exercise, $0) }, onContinue: advance,
                    onCantSpeak: {
                        session?.speakingIsOff = true
                        advance()
                    }
                )
            case .conversation:
                LessonConversationView(
                    goal: goal, course: course, pack: pack, voice: voice,
                    speakingIsOff: session?.speakingIsOff ?? false, onContinue: advance
                )
            }
        }
    }

    private func note(_ goal: CourseGoal, _ kind: LessonStep.NoteKind) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            switch kind {
            case .pattern:
                Text(goal.pattern.title).font(.title2.bold())
                LessonCard {
                    Text(goal.pattern.note)
                    ForEach(goal.pattern.examples, id: \.self) { example in
                        HStack {
                            Button { voice.speak(example, locale: pack.id) } label: { Image(systemName: "speaker.wave.2.fill") }
                                .accessibilityLabel("Listen")
                            Text(example).font(.title3.bold())
                        }
                    }
                }
            case .soundAndCulture:
                Text("Good to know").font(.title2.bold())
                LessonCard {
                    Label(goal.sound, systemImage: "waveform")
                    Label(goal.culture, systemImage: "person.2.fill")
                }
            }
            WideButton(title: "Continue", action: advance)
        }
    }

    private var summary: some View {
        let results = session?.results ?? []
        let missed = results.filter { !$0.correct }.map(\.exercise.phrase)
        let usable = session?.progress.isUsable(goalId) ?? false
        return VStack(alignment: .leading, spacing: 16) {
            Text("Lesson done").font(.title.bold())
            Text("\(results.filter(\.correct).count) of \(results.count) right")
            if usable {
                Label("You can now \(goal?.can ?? "").", systemImage: "checkmark.seal.fill").foregroundStyle(.green)
            } else if session?.speakingIsOff == true {
                Text("You left out speaking, so the next lesson will ask for more of it.")
            } else {
                Text("The next goal opens once you've said and written something from this one from memory.")
                    .foregroundStyle(.secondary)
            }
            if !missed.isEmpty {
                LessonCard {
                    Text("Coming back soon").font(.headline)
                    ForEach(Array(Set(missed)).sorted { $0.text < $1.text }, id: \.self) { phrase in
                        VStack(alignment: .leading) {
                            Text(phrase.text).bold()
                            if !phrase.translation.isEmpty { Text(phrase.translation).font(.footnote).foregroundStyle(.secondary) }
                        }
                    }
                }
            }
            WideButton(title: "Done") { dismiss() }
        }
    }

    // MARK: - Running

    private func begin() {
        guard session == nil else { return }
        session = LessonSession(course: course, goalId: goalId, progress: deps.adaptiveStore.courseProgress(for: course.packId))
        advance()
    }

    private func record(_ exercise: Exercise, _ correct: Bool) {
        session?.record(exercise, correct: correct)
        save()
    }

    private func advance() {
        voice.stop()
        // A live conversation at the end may have changed what is due.
        if case .conversation = step { session?.adopt(deps.adaptiveStore.courseProgress(for: course.packId)) }
        if let next = session?.next() {
            step = next
            save()
        } else if !isDone {
            _ = session?.finish()
            save()
            isDone = true
        }
        stepNumber += 1
    }

    /// Saved after every exercise, so leaving early loses nothing.
    private func save() {
        guard let progress = session?.progress else { return }
        deps.adaptiveStore.saveCourseProgress(progress, for: course.packId)
    }
}

/// A short scene: watch it first, then read along, then one question.
struct SceneView: View {
    let goal: CourseGoal
    let locale: String
    let voice: ReferenceVoiceService
    let onContinue: () -> Void

    @State private var showsEnglish = false
    @State private var showsAnswer = false

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(goal.scene.title).font(.title2.bold())
            Text("Tap each line to listen. Try to follow it before you look at the English.").foregroundStyle(.secondary)
            LessonCard {
                ForEach(Array(goal.scene.lines.enumerated()), id: \.offset) { _, line in
                    SceneLineRow(line: line, locale: locale, voice: voice, showsEnglish: showsEnglish)
                }
                Toggle("Show English", isOn: $showsEnglish)
            }
            LessonCard {
                Text(goal.scene.question).font(.headline)
                if showsAnswer {
                    Text(goal.scene.answer)
                } else {
                    Button("Show the answer") { showsAnswer = true }
                }
            }
            WideButton(title: "Continue", action: onContinue)
        }
    }
}

/// The exchange that ends each lesson: with the app's voice, or live with the AI when there's a key.
struct LessonConversationView: View {
    @Environment(AppDependencies.self) private var deps
    @AppStorage("live_correction_style") private var correctionStyle = CorrectionStyle.balanced

    let goal: CourseGoal
    let course: Course
    let pack: LanguagePack
    let voice: ReferenceVoiceService
    let speakingIsOff: Bool
    let onContinue: () -> Void

    @State private var position = 0
    @State private var heard: String?
    @State private var misses = 0
    @State private var showsLine = false
    @State private var isLive = false

    private var lines: [CourseLine] { goal.scene.lines }
    private var current: CourseLine? { lines.indices.contains(position) ? lines[position] : nil }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Your turn to talk").font(.title2.bold())
            Text(goal.speakingTask).foregroundStyle(.secondary)
            if deps.isGeminiConfigured && !speakingIsOff {
                Button { isLive = true } label: {
                    Label("Have this conversation live with the AI", systemImage: "bubble.left.and.bubble.right.fill")
                }
                .buttonStyle(.bordered)
            }
            LessonCard {
                ForEach(Array(lines.prefix(position).enumerated()), id: \.offset) { _, line in
                    SceneLineRow(line: line, locale: pack.id, voice: voice, showsEnglish: false)
                }
                if let current { turn(current) }
            }
            WideButton(title: current == nil ? "Finish" : "Skip to the end", action: onContinue)
        }
        .onAppear(perform: playPartner)
        .navigationDestination(isPresented: $isLive) {
            LiveConversationView(scenario: .goal(goal, course: course, style: correctionStyle), course: course)
        }
    }

    @ViewBuilder private func turn(_ line: CourseLine) -> some View {
        if line.isLearner {
            Text("You: \(line.shownTranslation)").font(.title3.bold())
            if showsLine || speakingIsOff { Text(line.shownText).font(.title3) }
            if let heard { Text(heard.isEmpty ? "I didn't catch that." : "I heard “\(heard)”.").foregroundStyle(.orange) }
            if speakingIsOff {
                Button("Next line", action: next)
            } else {
                SayItButton(line: line.text, pack: pack, onHeard: check)
                HStack {
                    if !showsLine { Button("Show me the line") { showsLine = true } }
                    if misses > 0 { Button("Move on", action: next) }
                }
            }
        } else {
            SceneLineRow(line: line, locale: pack.id, voice: voice, showsEnglish: false)
            Button("Next line", action: next).buttonStyle(.bordered)
        }
    }

    private func check(_ text: String) {
        guard let current else { return }
        if AnswerChecker.wasSaid(current.text, heard: text, minimum: 0.6) {
            next()
        } else {
            heard = text
            misses += 1
            if misses > 1 { showsLine = true }
        }
    }

    private func next() {
        position += 1
        heard = nil
        misses = 0
        showsLine = false
        playPartner()
    }

    private func playPartner() {
        if let current, !current.isLearner { voice.speak(current.spokenText, locale: pack.id) }
    }
}
