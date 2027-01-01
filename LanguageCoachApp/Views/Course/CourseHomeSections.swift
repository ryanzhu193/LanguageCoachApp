import SwiftUI

/// The course part of the home screen: what to do next, live conversation, and the whole map.
struct CourseHomeSections: View {
    @Environment(AppDependencies.self) private var deps
    @AppStorage("live_correction_style") private var correctionStyle = CorrectionStyle.balanced

    let course: Course
    let pack: LanguagePack

    private var progress: CourseProgress { deps.adaptiveStore.courseProgress(for: course.packId) }

    var body: some View {
        Section("Your course") {
            nextStep
            NavigationLink {
                CourseMapView(course: course, pack: pack)
            } label: {
                Label("All units and goals", systemImage: "map")
            }
        }
        Section {
            NavigationLink {
                LiveConversationView(scenario: .freeChat(course: course, progress: progress, style: correctionStyle), course: course)
            } label: {
                row("Chat with Lena", "A spoken conversation at your level", "bubble.left.and.bubble.right.fill", .purple)
            }
            NavigationLink {
                LiveConversationView(scenario: .mistakeTest(course: course), course: course)
            } label: {
                row("Test the AI's ear", "See how many mistakes it notices", "ear.fill", .orange)
            }
        } header: {
            Text("Live conversation")
        } footer: {
            if !deps.isGeminiConfigured { Text("Needs your free Gemini key. Add it in Settings.") }
        }
    }

    @ViewBuilder private var nextStep: some View {
        switch CoursePlanner.next(course: course, progress: progress) {
        case .lesson(let plan):
            NavigationLink {
                LessonView(course: course, pack: pack, goalId: plan.goalId)
            } label: {
                row("Next lesson", "\(course.goal(plan.goalId)?.can.sentenceCased ?? "")\n\(plan.reason)", "play.circle.fill", .blue)
            }
        case .story(let number):
            if let unit = course.units.first(where: { $0.unit == number }) {
                NavigationLink { StoryView(unit: unit, pack: pack) } label: {
                    row("Read: \(unit.story.titleTranslation)", "A short story with what you've learned in this unit", "book.fill", .blue)
                }
            }
        case .mission(let number):
            if let unit = course.units.first(where: { $0.unit == number }) {
                NavigationLink { MissionView(unit: unit, course: course, pack: pack) } label: {
                    row("Mission: \(unit.mission.title)", unit.mission.problem, "flag.checkered", .blue)
                }
            }
        case .finished:
            row("All units done", "More are on the way. Until then, keep talking with Lena.", "checkmark.seal.fill", .green)
        }
    }

    private func row(_ title: String, _ detail: String, _ icon: String, _ color: Color) -> some View {
        Label {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.headline)
                Text(detail).font(.caption).foregroundStyle(.secondary)
            }
        } icon: {
            Image(systemName: icon).foregroundStyle(color)
        }
    }
}

extension String {
    var sentenceCased: String { prefix(1).uppercased() + dropFirst() }
}

struct CourseMapView: View {
    @Environment(AppDependencies.self) private var deps

    let course: Course
    let pack: LanguagePack

    private var progress: CourseProgress { deps.adaptiveStore.courseProgress(for: course.packId) }

    var body: some View {
        List(course.units) { unit in
            Section {
                ForEach(unit.goals) { goal in
                    let canStart = course.prerequisites(of: goal.id).allSatisfy { CoursePlanner.isOpen($0, course, progress) }
                    NavigationLink {
                        LessonView(course: course, pack: pack, goalId: goal.id)
                    } label: {
                        Label {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(goal.can.sentenceCased)
                                Text(status(goal.id, canStart)).font(.caption).foregroundStyle(.secondary)
                            }
                        } icon: {
                            Image(systemName: icon(goal.id, canStart))
                        }
                    }
                    .disabled(!canStart)
                }
                NavigationLink { StoryView(unit: unit, pack: pack) } label: {
                    Label("Story: \(unit.story.titleTranslation)", systemImage: progress.readStories.contains(unit.unit) ? "book.closed.fill" : "book")
                }
                NavigationLink { MissionView(unit: unit, course: course, pack: pack) } label: {
                    let passed = progress.passedMissions.contains(unit.unit)
                    Label("Mission: \(unit.mission.title)", systemImage: passed ? "checkmark.seal.fill" : "flag.checkered")
                }
            } header: {
                Text("Unit \(unit.unit): \(unit.title)")
            } footer: {
                if !progress.passedMissions.contains(unit.unit) {
                    Text("Already know this? Pass the mission to skip the unit.")
                }
            }
        }
        .navigationTitle("Course")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func status(_ goalId: String, _ canStart: Bool) -> String {
        if progress.isSolid(goalId) { return "Solid: from memory on two different days" }
        if progress.isUsable(goalId) { return "Said and written from memory once" }
        if CoursePlanner.isOpen(goalId, course, progress) { return "Skipped with the mission" }
        if !canStart { return "Opens after the goals before it" }
        let hasStarted = CourseSkill.allCases.contains { !progress.skill(goalId, $0).recent.isEmpty }
        return hasStarted ? "In progress" : "Ready to start"
    }

    private func icon(_ goalId: String, _ canStart: Bool) -> String {
        if progress.isSolid(goalId) { return "checkmark.circle.fill" }
        if CoursePlanner.isOpen(goalId, course, progress) { return "checkmark.circle" }
        return canStart ? "circle" : "lock"
    }
}
