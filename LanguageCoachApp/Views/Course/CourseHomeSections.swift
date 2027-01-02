import SwiftUI

/// The course part of the home screen: what to do next, live conversation, and the whole map.
struct CourseHomeSections: View {
    @Environment(AppDependencies.self) private var deps

    let course: Course

    private var progress: CourseProgress { deps.adaptiveStore.courseProgress(for: course.packId) }

    var body: some View {
        GroupedSection(title: "Your course") {
            nextStep
            GroupedLink(route: .courseMap) {
                Label("All units and goals", systemImage: "map")
            }
        }
        GroupedSection(
            title: "Live conversation",
            footer: deps.isGeminiConfigured ? nil : "Needs your free Gemini key. Add it in Settings."
        ) {
            GroupedLink(route: .freeChat) {
                row("Chat with Lena", "A spoken conversation at your level", "bubble.left.and.bubble.right.fill", .purple)
            }
            GroupedLink(route: .mistakeTest) {
                row("Test the AI's ear", "See how many mistakes it notices", "ear.fill", .orange)
            }
        }
    }

    @ViewBuilder private var nextStep: some View {
        switch CoursePlanner.next(course: course, progress: progress) {
        case .lesson(let plan):
            GroupedLink(route: .lesson(goalId: plan.goalId)) {
                row("Next lesson", "\(course.goal(plan.goalId)?.can.sentenceCased ?? "")\n\(plan.reason)", "play.circle.fill", .blue)
            }
        case .story(let number):
            if let unit = course.unit(number) {
                GroupedLink(route: .story(unit: unit.unit)) {
                    row("Read: \(unit.story.titleTranslation)", "A short story with what you've learned in this unit", "book.fill", .blue)
                }
            }
        case .mission(let number):
            if let unit = course.unit(number) {
                GroupedLink(route: .mission(unit: unit.unit)) {
                    row("Mission: \(unit.mission.title)", unit.mission.problem, "flag.checkered", .blue)
                }
            }
        case .finished:
            GroupedRow { row("All units done", "More are on the way. Until then, keep talking with Lena.", "checkmark.seal.fill", .green) }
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

    private var progress: CourseProgress { deps.adaptiveStore.courseProgress(for: course.packId) }

    var body: some View {
        GroupedPage {
            ForEach(course.units) { unit in
                section(unit)
            }
        }
        .navigationTitle("Course")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func section(_ unit: CourseUnit) -> some View {
        GroupedSection(
            title: "Unit \(unit.unit): \(unit.title)",
            footer: progress.passedMissions.contains(unit.unit) ? nil : "Already know this? Pass the mission to skip the unit."
        ) {
            ForEach(unit.goals) { goal in
                let canStart = course.prerequisites(of: goal.id).allSatisfy { CoursePlanner.isOpen($0, course, progress) }
                GroupedLink(route: .lesson(goalId: goal.id)) {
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
            GroupedLink(route: .story(unit: unit.unit)) {
                Label("Story: \(unit.story.titleTranslation)", systemImage: progress.readStories.contains(unit.unit) ? "book.closed.fill" : "book")
            }
            GroupedLink(route: .mission(unit: unit.unit)) {
                let passed = progress.passedMissions.contains(unit.unit)
                Label("Mission: \(unit.mission.title)", systemImage: passed ? "checkmark.seal.fill" : "flag.checkered")
            }
        }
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
