import Foundation

/// The kinds of exercise a lesson can use.
public enum ExerciseKind: String, CaseIterable, Sendable {
    case pictureMatch, meaningMatch, listenOnly
    case repeatLine, readAloud, sayWithHint, sayFromMemory
    case fillGap, buildSentence, dictation, fixMistake, writeFromMemory

    public var skill: CourseSkill {
        switch self {
        case .pictureMatch, .meaningMatch, .listenOnly: return .understand
        case .repeatLine, .readAloud, .sayWithHint, .sayFromMemory: return .say
        case .fillGap, .buildSentence, .dictation, .fixMistake, .writeFromMemory: return .write
        }
    }

    /// 0 = lots of help, 2 = from memory.
    public var level: Int {
        switch self {
        case .pictureMatch, .meaningMatch, .repeatLine, .readAloud, .fillGap, .buildSentence: return 0
        case .listenOnly, .sayWithHint, .dictation, .fixMistake: return 1
        case .sayFromMemory, .writeFromMemory: return 2
        }
    }

    public var minutes: Double {
        switch self {
        case .pictureMatch, .meaningMatch, .listenOnly, .repeatLine, .readAloud, .fillGap, .buildSentence, .fixMistake: return 1
        case .dictation, .sayWithHint, .sayFromMemory: return 1.2
        case .writeFromMemory: return 1.3
        }
    }

    /// The learner says or writes something, as opposed to only choosing.
    public var isProductive: Bool { skill != .understand }
}

public struct Exercise: Identifiable, Equatable, Sendable {
    public let id: Int
    public let goalId: String
    public let kind: ExerciseKind
    public let phrase: CoursePhrase
    /// Set for `fixMistake`.
    public let mistake: CourseMistake?
    /// First time the learner meets this sentence, so it is shown before it is tested.
    public let isNew: Bool
    public let isReview: Bool
}

public enum LessonStep: Equatable, Sendable {
    case scene(goalId: String)
    case note(goalId: String, NoteKind)
    case exercise(Exercise)
    /// The short exchange that ends every lesson.
    case conversation(goalId: String)

    public enum NoteKind: Equatable, Sendable { case pattern, soundAndCulture }
}

public struct LessonPlan: Equatable, Sendable {
    public let goalId: String
    /// One line shown to the learner on why this lesson was chosen.
    public let reason: String
}

/// What the learner should do next in the course.
public enum CourseNext: Equatable, Sendable {
    case lesson(LessonPlan)
    case story(unit: Int)
    case mission(unit: Int)
    case finished
}

public enum CoursePlanner {
    public static func next(course: Course, progress: CourseProgress) -> CourseNext {
        // An earlier goal that has become shaky comes first.
        if let shaky = course.goals.first(where: { isShaky($0.id, progress) }) {
            return .lesson(LessonPlan(goalId: shaky.id, reason: "This one has slipped a little, so it comes back first."))
        }
        for unit in course.units where !progress.passedMissions.contains(unit.unit) {
            if let goal = unit.goals.first(where: { goal in
                !progress.isUsable(goal.id)
                    && course.prerequisites(of: goal.id).allSatisfy { isOpen($0, course, progress) }
            }) {
                return .lesson(LessonPlan(goalId: goal.id, reason: reason(for: goal, progress)))
            }
            if !progress.readStories.contains(unit.unit) { return .story(unit: unit.unit) }
            return .mission(unit: unit.unit)
        }
        return .finished
    }

    /// Done well enough to build on, either in lessons or by passing the unit's mission.
    public static func isOpen(_ goalId: String, _ course: Course, _ progress: CourseProgress) -> Bool {
        progress.isUsable(goalId) || course.units.contains { unit in
            progress.passedMissions.contains(unit.unit) && unit.goals.contains { $0.id == goalId }
        }
    }

    static func isShaky(_ goalId: String, _ progress: CourseProgress) -> Bool {
        guard progress.isUsable(goalId) else { return false }
        let recent = progress.skill(goalId, .say).recent.suffix(4) + progress.skill(goalId, .write).recent.suffix(4)
        return recent.count >= 6 && Double(recent.filter { $0 }.count) / Double(recent.count) < 0.45
    }

    private static func reason(for goal: CourseGoal, _ progress: CourseProgress) -> String {
        let understand = progress.skill(goal.id, .understand), say = progress.skill(goal.id, .say), write = progress.skill(goal.id, .write)
        guard !(understand.recent + say.recent + write.recent).isEmpty else { return "A new goal. You have what it builds on." }
        if say.memoryDays.isEmpty && !write.memoryDays.isEmpty { return "You can write this from memory. Next comes saying it." }
        if write.memoryDays.isEmpty && !say.memoryDays.isEmpty { return "You can say this from memory. Next comes writing it." }
        return "A little more practice before the next goal."
    }
}

/// Builds one lesson step by step, choosing each exercise from how the last ones went.
///
/// The same rules were first tried on simulated learners; see `LessonEngineTests`.
public struct LessonSession {
    public let goalId: String
    public private(set) var progress: CourseProgress
    public private(set) var results: [(exercise: Exercise, correct: Bool)] = []
    /// The learner can't talk right now, so speaking is left for another lesson.
    public var speakingIsOff = false

    private let course: Course
    private let goal: CourseGoal
    private let day: Int
    private let targetMinutes: Double
    private var random: SplitMix
    private var minutes = 0.0
    private var quietMinutes = 0.0
    private var previousKind: ExerciseKind?
    private var counter = 0
    private var mainCounter = 0
    private var queue: [LessonStep] = []
    private var openings = 0
    private var conversationGiven = false

    public init?(
        course: Course, goalId: String, progress: CourseProgress,
        day: Int = CourseProgress.day(), targetMinutes: Double = 11.5, seed: UInt64 = .random(in: 0...UInt64.max)
    ) {
        guard let goal = course.goal(goalId) else { return nil }
        self.course = course
        self.goal = goal
        self.goalId = goalId
        self.progress = progress
        self.day = day
        self.targetMinutes = targetMinutes
        self.random = SplitMix(state: seed)
        // A goal that came back because it slipped gets a fresh start, so it can't come back forever.
        if CoursePlanner.isShaky(goalId, progress) {
            for skill in [CourseSkill.say, .write] { self.progress.skills["\(goalId)/\(skill.rawValue)"]?.recent = [] }
        }
    }

    public var fractionDone: Double { min(1, conversationGiven ? 1 : minutes / (targetMinutes + 1)) }

    /// The next step, or nil when the lesson is over. Call `record` after each exercise.
    public mutating func next() -> LessonStep? {
        if !queue.isEmpty { return queue.removeFirst() }
        if conversationGiven { return nil }

        // 1. Warm up with things from earlier goals.
        let old = reviewGoals()
        if openings < 3, !old.isEmpty {
            openings += 1
            return .exercise(exercise(for: old[0], mustProduce: openings == 3))
        }
        // 2. The scene, the first two times this goal comes up.
        if openings < 10 {
            openings = 10
            let views = progress.sceneViews[goalId, default: 0]
            if views < 2 {
                progress.sceneViews[goalId] = views + 1
                spend(2, productive: false)
                queue = [.note(goalId: goalId, views == 0 ? .pattern : .soundAndCulture)]
                return .scene(goalId: goalId)
            }
        }
        // 3. Practice, with every fourth exercise from an earlier goal.
        if minutes < targetMinutes {
            mainCounter += 1
            let useOld = mainCounter % 4 == 0 && !old.isEmpty
            return .exercise(exercise(for: useOld ? old[0] : goal, mustProduce: false))
        }
        // 4. Make sure something was both written and said.
        let needed: [(CourseSkill, [ExerciseKind])] = [(.write, [.fillGap, .dictation]), (.say, [.repeatLine, .sayWithHint])]
        for (skill, kinds) in needed
        where !(skill == .say && speakingIsOff) && !results.contains(where: { $0.exercise.kind.skill == skill }) {
            let kind = kinds.first { $0 != previousKind } ?? kinds[0]
            return .exercise(make(kind, goal))
        }
        // 5. Use it in a conversation.
        conversationGiven = true
        return .conversation(goalId: goalId)
    }

    public mutating func record(_ exercise: Exercise, correct: Bool) {
        results.append((exercise, correct))
        let key = "\(exercise.goalId)/\(exercise.kind.skill.rawValue)"
        var skill = progress.skills[key] ?? SkillRecord()
        skill.lastDay = day
        skill.streak = correct ? max(0, skill.streak) + 1 : min(0, skill.streak) - 1
        skill.recent = Array((skill.recent + [correct]).suffix(6))
        let last = skill.recent.suffix(4)
        let struggling = last.count >= 3 && Double(last.filter { $0 }.count) / Double(last.count) < 0.6
        if skill.streak <= -2 || struggling {
            skill.level = max(0, skill.level - 1)
            skill.streak = 0
        } else if skill.streak >= 2 {
            skill.level = min(2, skill.level + 1)
            skill.streak = 0
        }
        if exercise.kind.level == 2, correct { skill.memoryDays.insert(day) }
        progress.skills[key] = skill

        guard exercise.mistake == nil else { return }
        let sentenceKey = Self.key(exercise.goalId, exercise.phrase)
        let previous = progress.sentences[sentenceKey]?.interval ?? 0
        let interval = correct ? (previous == 0 ? 1 : previous * 2.3) : 1
        progress.sentences[sentenceKey] = SentenceRecord(interval: interval, dueDay: day + Int(interval), lastDay: day)
    }

    /// Takes over progress saved elsewhere while the lesson was open.
    public mutating func adopt(_ saved: CourseProgress) { progress = saved }

    /// The learner reached the end. Returns progress ready to save.
    public mutating func finish() -> CourseProgress {
        progress.lessonsDone += 1
        return progress
    }

    static func key(_ goalId: String, _ phrase: CoursePhrase) -> String { "\(goalId)/\(phrase.text)" }

    // MARK: - Choosing

    private func reviewGoals() -> [CourseGoal] {
        course.goals
            .filter { goal in goal.id != goalId && goal.sentences.contains { progress.sentences[Self.key(goal.id, $0)] != nil } }
            .map { goal in (goal, goal.sentences.compactMap { progress.sentences[Self.key(goal.id, $0)]?.dueDay }.min() ?? 0) }
            .sorted { ($0.1, $0.0.id) < ($1.1, $1.0.id) }
            .map(\.0)
    }

    private mutating func exercise(for goal: CourseGoal, mustProduce: Bool) -> Exercise {
        var kind = chooseKind(for: goal)
        if mustProduce, !kind.isProductive {
            let easy: [ExerciseKind] = [.fillGap, .repeatLine]
            kind = easy.first { $0 != previousKind && !(speakingIsOff && $0.skill == .say) } ?? .buildSentence
        }
        return make(kind, goal)
    }

    private mutating func chooseKind(for goal: CourseGoal) -> ExerciseKind {
        // Weakest skill first, without letting one skill take over the lesson.
        var strength: [(skill: CourseSkill, score: Double)] = []
        for skill in CourseSkill.allCases where !(speakingIsOff && skill == .say) {
            let record = progress.skill(goal.id, skill)
            let proof = skill == .understand ? 0.5 : Double(record.memoryDays.count) * 0.35
            let score = proof + Double(record.level) * 0.15 + (record.successRate ?? 0.3) + random.unit() * 0.15
            strength.append((skill, score))
        }
        strength.sort { $0.score < $1.score }
        var ranked: [(skill: CourseSkill, score: Double)] = []
        for (rank, item) in strength.enumerated() {
            let used = results.filter { $0.exercise.goalId == goal.id && $0.exercise.kind.skill == item.skill }.count
            ranked.append((item.skill, Double(used) * 0.5 + Double(rank) * 0.8))
        }
        ranked.sort { $0.score < $1.score }
        let hasPictures = goal.sentences.contains { picture(for: $0) != nil }

        for (skill, _) in ranked {
            let level = progress.skill(goal.id, skill).level
            let lowest = level < 2 ? level - 1 : level
            let options = ExerciseKind.allCases.filter { kind in
                guard kind.skill == skill, kind != previousKind, (lowest...level).contains(kind.level) else { return false }
                if !kind.isProductive && quietMinutes + kind.minutes > 3 { return false }
                return kind != .pictureMatch || hasPictures
            }
            if !options.isEmpty { return options[random.below(options.count)] }
        }
        let fallback: [ExerciseKind] = [.fillGap, .buildSentence].filter { $0 != previousKind }
        return fallback[random.below(fallback.count)]
    }

    private mutating func make(_ kind: ExerciseKind, _ goal: CourseGoal) -> Exercise {
        counter += 1
        spend(kind.minutes, productive: kind.isProductive)
        previousKind = kind
        let isReview = goal.id != goalId
        if kind == .fixMistake, !goal.mistakes.isEmpty {
            let mistake = goal.mistakes[random.below(goal.mistakes.count)]
            return Exercise(
                id: counter, goalId: goal.id, kind: kind, phrase: CoursePhrase(text: mistake.right, translation: ""),
                mistake: mistake, isNew: false, isReview: isReview
            )
        }
        let phrase = pickPhrase(goal, for: kind, isReview: isReview)
        return Exercise(
            id: counter, goalId: goal.id, kind: kind, phrase: phrase, mistake: nil,
            isNew: progress.sentences[Self.key(goal.id, phrase)] == nil, isReview: isReview
        )
    }

    private mutating func pickPhrase(_ goal: CourseGoal, for kind: ExerciseKind, isReview: Bool) -> CoursePhrase {
        let suitable = goal.sentences.filter { phrase in
            switch kind {
            case .pictureMatch: return picture(for: phrase) != nil
            case .fillGap, .buildSentence: return GermanText.words(phrase.text).count >= 3
            default: return true
            }
        }
        let pool = suitable.isEmpty ? goal.sentences : suitable
        let seen = pool.filter { progress.sentences[Self.key(goal.id, $0)] != nil }
        let unseen = pool.filter { progress.sentences[Self.key(goal.id, $0)] == nil }
        let used = Set(results.suffix(2).map(\.exercise.phrase))

        if !isReview, let fresh = unseen.first {
            let recent = CourseSkill.allCases.flatMap { progress.skill(goal.id, $0).recent }
            let goingWell = !recent.isEmpty && Double(recent.filter { $0 }.count) / Double(recent.count) >= 0.75
            if seen.count < 4 || (goingWell && random.unit() < 0.4) { return fresh }
        }
        let candidates = seen.filter { !used.contains($0) }
        let choices = candidates.isEmpty ? (seen.isEmpty ? pool : seen) : candidates
        return choices.min { first, second in
            let a = progress.sentences[Self.key(goal.id, first)], b = progress.sentences[Self.key(goal.id, second)]
            return isReview ? (a?.dueDay ?? 0) < (b?.dueDay ?? 0) : (a?.interval ?? 0) < (b?.interval ?? 0)
        } ?? pool[0]
    }

    private mutating func spend(_ time: Double, productive: Bool) {
        minutes += time
        quietMinutes = productive ? 0 : quietMinutes + time
    }

    /// The one picture that fits a sentence, or nil when none or several do.
    private func picture(for phrase: CoursePhrase) -> String? { course.picture(for: phrase) }
}

public extension Course {
    var pictures: [(forms: [String], picture: String)] {
        goals.flatMap(\.words).compactMap { word in word.picture.map { (word.forms, $0) } }
    }

    func picture(for phrase: CoursePhrase) -> String? {
        let words = GermanText.words(phrase.text).map { $0.lowercased() }
        // Flags for "aus den USA" list two forms, and all of them must be there.
        let found = pictures.filter { item in item.forms.allSatisfy(words.contains) }
        return found.count == 1 ? found[0].picture : nil
    }
}

/// Small repeatable random generator, so a test can replay a lesson exactly.
struct SplitMix {
    var state: UInt64

    mutating func bits() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
    mutating func unit() -> Double { Double(bits() >> 11) / Double(1 << 53) }
    mutating func below(_ count: Int) -> Int { Int(unit() * Double(count)) }
}
