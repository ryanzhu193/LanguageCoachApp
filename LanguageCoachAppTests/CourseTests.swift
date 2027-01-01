import XCTest
@testable import LanguageCoachApp

final class CourseTests: XCTestCase {
    private var course: Course!

    override func setUpWithError() throws {
        course = try XCTUnwrap(Course.load(packId: "de-DE", from: Bundle(for: AppDependencies.self)))
    }

    func testUnitsLoadWithEverythingALessonNeeds() {
        XCTAssertEqual(course.units.map(\.unit), [1, 2])
        XCTAssertEqual(course.goals.count, 8)
        for goal in course.goals {
            XCTAssertGreaterThanOrEqual(goal.sentences.count, 20, goal.id)
            XCTAssertEqual(Set(goal.sentences.map(\.text)).count, goal.sentences.count, goal.id)
            XCTAssertFalse(goal.mistakes.isEmpty, goal.id)
            XCTAssertTrue(goal.scene.lines.contains(where: \.isLearner), goal.id)
            for need in goal.needs { XCTAssertNotNil(course.goal(need)) }
        }
        XCTAssertNil(Course.load(packId: "zh-CN", from: Bundle(for: AppDependencies.self)))
    }

    func testPictureOnlyWhenExactlyOneFits() {
        XCTAssertNotNil(course.picture(for: CoursePhrase(text: "Ich komme aus Kanada.", translation: "")))
        XCTAssertNil(course.picture(for: CoursePhrase(text: "Wie heißt du?", translation: "")))
    }

    // MARK: - Lesson rules, tried on simulated learners

    /// How likely each learner is to get an exercise right, by skill, and how many days pass between lessons.
    private struct Learner {
        let name: String
        let ability: [CourseSkill: Double]
        let gap: Int
    }

    private let learners = [
        Learner(name: "speaks easily, spells badly", ability: [.understand: 0.9, .say: 0.9, .write: 0.62], gap: 1),
        Learner(name: "writes well, hesitates to speak", ability: [.understand: 0.9, .say: 0.62, .write: 0.9], gap: 1),
        Learner(name: "practises twice a week", ability: [.understand: 0.75, .say: 0.68, .write: 0.68], gap: 4)
    ]

    func testEveryLearnerGetsThroughAndLessonsFollowTheRules() throws {
        for learner in learners {
            for seed in 1...10 as ClosedRange<UInt64> {
                let lessons = try run(learner, seed: seed)
                XCTAssertLessThan(lessons, 120, "\(learner.name) got stuck, seed \(seed)")
            }
        }
    }

    private func run(_ learner: Learner, seed: UInt64) throws -> Int {
        var progress = CourseProgress(), day = 100, lessons = 0
        var chance = SplitMix(state: seed &* 7919)
        while lessons < 120 {
            switch CoursePlanner.next(course: course, progress: progress) {
            case .finished: return lessons
            case .story(let unit): progress.readStories.insert(unit)
            case .mission(let unit): progress.passedMissions.insert(unit)
            case .lesson(let plan):
                for need in course.prerequisites(of: plan.goalId) {
                    XCTAssertTrue(CoursePlanner.isOpen(need, course, progress), "\(plan.goalId) came before \(need)")
                }
                var session = try XCTUnwrap(LessonSession(
                    course: course, goalId: plan.goalId, progress: progress, day: day, seed: seed &+ UInt64(lessons)
                ))
                let hadHistory = !progress.sentences.isEmpty
                let steps = play(&session) { chance.unit() < (learner.ability[$0.kind.skill] ?? 0) - Double($0.kind.level) * 0.08 }
                check(steps, hadHistory: hadHistory, lesson: "\(learner.name), seed \(seed), lesson \(lessons)")
                progress = session.finish()
                lessons += 1
                day += learner.gap
            }
        }
        return lessons
    }

    private func play(_ session: inout LessonSession, answer: (Exercise) -> Bool) -> [LessonStep] {
        var steps: [LessonStep] = []
        while let step = session.next(), steps.count < 60 {
            steps.append(step)
            if case .exercise(let exercise) = step { session.record(exercise, correct: answer(exercise)) }
        }
        return steps
    }

    private func check(_ steps: [LessonStep], hadHistory: Bool, lesson: String) {
        let exercises = steps.compactMap { step -> Exercise? in
            if case .exercise(let exercise) = step { return exercise }
            return nil
        }
        XCTAssertTrue((8...20).contains(exercises.count), "\(exercises.count) exercises: \(lesson)")
        XCTAssertTrue(exercises.contains { $0.kind.skill == .say }, "no speaking: \(lesson)")
        XCTAssertTrue(exercises.contains { $0.kind.skill == .write }, "no writing: \(lesson)")
        XCTAssertFalse(zip(exercises, exercises.dropFirst()).contains { $0.kind == $1.kind }, "same kind twice: \(lesson)")
        guard case .conversation = steps.last else { return XCTFail("no conversation: \(lesson)") }

        var quiet = 0.0
        for step in steps {
            switch step {
            case .scene: quiet += 2
            case .exercise(let exercise): quiet = exercise.kind.isProductive ? 0 : quiet + exercise.kind.minutes
            default: break
            }
            XCTAssertLessThanOrEqual(quiet, 4, "too long without speaking or writing: \(lesson)")
        }
    }

    func testLessonWithoutSpeaking() throws {
        var session = try XCTUnwrap(LessonSession(course: course, goalId: "1.1", progress: CourseProgress(), day: 1, seed: 3))
        session.speakingIsOff = true
        for case .exercise(let exercise) in play(&session, answer: { _ in true }) { XCTAssertNotEqual(exercise.kind.skill, .say) }
    }

    func testHelpFollowsResults() throws {
        func level(after answers: [Bool]) throws -> Int {
            var session = try XCTUnwrap(LessonSession(course: course, goalId: "1.1", progress: CourseProgress(), day: 1, seed: 3))
            let exercise = Exercise(
                id: 1, goalId: "1.1", kind: .readAloud, phrase: course.goals[0].sentences[0], mistake: nil, isNew: false, isReview: false
            )
            for answer in answers { session.record(exercise, correct: answer) }
            return session.progress.skill("1.1", .say).level
        }
        XCTAssertEqual(try level(after: [true, true]), 1)
        XCTAssertEqual(try level(after: [true, true, true, true]), 2)
        XCTAssertEqual(try level(after: [true, true, true, true, false, false]), 1)
    }

    // MARK: - Answers

    func testWrittenAnswers() {
        let phrase = CoursePhrase(text: "Ich heiße Tom. Und du?", translation: "My name is Tom. And you?")
        func check(_ text: String) -> AnswerResult { AnswerChecker.checkWritten(text, for: phrase, in: course) }
        XCTAssertTrue(check("Ich heiße Tom und du").isCorrect == true, "small letters are accepted")
        XCTAssertNil(check("Ich heiße Tom. Und du?").note)
        XCTAssertNotNil(check("ich heisse tom und du").note)
        XCTAssertFalse(check("Ich heißt Tom. Und du?").isCorrect)
        XCTAssertEqual(check("Ich heißt Tom. Und du?").note, "Only one word is off: “heiße”, not “heißt”.")
    }

    func testEveryPlannedMistakeIsCaughtWithItsReason() {
        for goal in course.goals {
            for mistake in goal.mistakes {
                let result = AnswerChecker.checkWritten(mistake.wrong, for: CoursePhrase(text: mistake.right, translation: ""), in: course)
                XCTAssertFalse(result.isCorrect, mistake.wrong)
                XCTAssertEqual(result.note, mistake.reason)
            }
        }
    }

    func testSpokenAnswers() {
        XCTAssertTrue(AnswerChecker.wasSaid("Nein, ich heiße [name]. Und du?", heard: "nein ich heiße Ryo und du"))
        XCTAssertTrue(AnswerChecker.wasSaid("Das macht neun Euro.", heard: "das macht 9 Euro"))
        XCTAssertFalse(AnswerChecker.wasSaid("Wie heißt du?", heard: "Guten Tag"))
    }

    // MARK: - Saving

    func testProgressMergeKeepsBothDevicesAndIsRepeatable() {
        var phone = CourseProgress(), tablet = CourseProgress()
        phone.skills["1.1/say"] = SkillRecord(level: 2, memoryDays: [1], lastDay: 5)
        tablet.skills["1.1/say"] = SkillRecord(level: 1, memoryDays: [3], lastDay: 3)
        tablet.passedMissions = [1]
        let merged = phone.merging(tablet)
        XCTAssertEqual(merged.skill("1.1", .say).level, 2)
        XCTAssertEqual(merged.skill("1.1", .say).memoryDays, [1, 3])
        XCTAssertEqual(merged.passedMissions, [1])
        XCTAssertEqual(merged.merging(tablet), merged)
    }

    @MainActor
    func testProgressSurvivesRestartAndBackup() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: url) }
        var progress = CourseProgress()
        progress.lessonsDone = 3
        progress.sentences["1.1/Hallo!"] = SentenceRecord(interval: 2.3, dueDay: 4, lastDay: 2)
        AdaptiveStore(fileURL: url).saveCourseProgress(progress, for: "de-DE")

        let store = AdaptiveStore(fileURL: url)
        XCTAssertEqual(store.courseProgress(for: "de-DE"), progress)
        let backup = try ProgressBackup.decode(ProgressBackup(progress: store.snapshot).encoded())
        XCTAssertEqual(backup.progress.courses?["de-DE"], progress)
    }
}
