import SwiftUI

/// Ends a unit, or skips it: one sentence from memory for each goal, then the real conversation.
struct MissionView: View {
    @Environment(AppDependencies.self) private var deps
    @AppStorage("live_correction_style") private var correctionStyle = CorrectionStyle.balanced

    let unit: CourseUnit
    let course: Course
    let pack: LanguagePack

    @State private var questions: [Exercise] = []
    @State private var position = 0
    @State private var missed: [String] = []
    @State private var hasStarted = false
    @State private var voice = ReferenceVoiceService()

    private var isFinished: Bool { hasStarted && position >= questions.count }
    private var hasPassed: Bool { missed.count <= 1 }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                if !hasStarted {
                    start
                } else if isFinished {
                    outcome
                } else {
                    ProgressView(value: Double(position), total: Double(questions.count))
                    question(questions[position]).id(position)
                }
            }
            .padding()
            .frame(maxWidth: 700)
            .frame(maxWidth: .infinity)
        }
        .navigationTitle("Mission")
        .navigationBarTitleDisplayMode(.inline)
        .onDisappear { voice.stop() }
    }

    private var start: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(unit.mission.title).font(.title.bold())
            Text(unit.mission.problem)
            LessonCard {
                Text("You will").font(.headline)
                ForEach(unit.mission.goals, id: \.self) { Label($0, systemImage: "circle") }
            }
            Text("First a quick check: one sentence from memory for each of the unit's goals. \(unit.goals.count - 1) of \(unit.goals.count) right passes.")
                .foregroundStyle(.secondary)
            WideButton(title: "Start the check", action: begin)
        }
    }

    private func question(_ exercise: Exercise) -> some View {
        ExerciseView(
            exercise: exercise, course: course, pack: pack, voice: voice,
            onResult: { if !$0 { missed.append(exercise.goalId) } },
            onContinue: {
                position += 1
                if isFinished && hasPassed { savePass() }
            },
            onCantSpeak: {
                questions = questions.map { Self.copy($0, kind: .writeFromMemory) }
            }
        )
        .id(exercise.kind)
    }

    @ViewBuilder private var outcome: some View {
        if hasPassed {
            Text("Check passed").font(.title.bold())
            Text("Unit \(unit.unit) is done. Now try the real thing: \(unit.mission.problem)")
            if deps.isGeminiConfigured {
                NavigationLink {
                    LiveConversationView(scenario: .mission(unit, course: course, style: correctionStyle), course: course)
                } label: {
                    Label("Talk it through live", systemImage: "bubble.left.and.bubble.right.fill").font(.headline)
                }
                .buttonStyle(.borderedProminent)
            } else {
                Text("The live conversation needs your free Gemini key. Add it in Settings and come back any time.")
                    .foregroundStyle(.secondary)
            }
        } else {
            Text("Not yet").font(.title.bold())
            Text("These goals need another lesson first:")
            ForEach(unit.goals.filter { missed.contains($0.id) }) { goal in
                let canStart = course.prerequisites(of: goal.id).allSatisfy {
                    CoursePlanner.isOpen($0, course, deps.adaptiveStore.courseProgress(for: course.packId))
                }
                if canStart {
                    NavigationLink(goal.can.sentenceCased) { LessonView(course: course, pack: pack, goalId: goal.id) }
                } else {
                    Text(goal.can.sentenceCased)
                }
            }
            WideButton(title: "Try the check again", action: begin)
        }
    }

    private func begin() {
        questions = unit.goals.enumerated().compactMap { index, goal in
            goal.sentences.filter { GermanText.words($0.text).count >= 3 }.randomElement().map { phrase in
                Exercise(
                    id: index, goalId: goal.id, kind: index % 2 == 0 ? .sayFromMemory : .writeFromMemory, phrase: phrase,
                    mistake: nil, isNew: false, isReview: false
                )
            }
        }
        position = 0
        missed = []
        hasStarted = true
    }

    private func savePass() {
        var progress = deps.adaptiveStore.courseProgress(for: course.packId)
        progress.passedMissions.insert(unit.unit)
        progress.readStories.insert(unit.unit)
        deps.adaptiveStore.saveCourseProgress(progress, for: course.packId)
    }

    private static func copy(_ exercise: Exercise, kind: ExerciseKind) -> Exercise {
        Exercise(
            id: exercise.id, goalId: exercise.goalId, kind: kind, phrase: exercise.phrase,
            mistake: nil, isNew: false, isReview: false
        )
    }
}
