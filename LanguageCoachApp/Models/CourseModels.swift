import Foundation

/// One course unit from `<pack id>.unit-NN.json`: a situation with a few goals, a story and a mission.
public struct CourseUnit: Codable, Identifiable, Sendable {
    public var id: String { "\(packId)-\(unit)" }
    public let packId: String
    public let unit: Int
    public let title: String
    public let setting: String
    public let goals: [CourseGoal]
    public let story: CourseStory
    public let mission: CourseMission
}

/// Something the learner will be able to do, with everything a lesson about it can draw on.
public struct CourseGoal: Codable, Identifiable, Sendable {
    public let id: String
    public let can: String
    /// Goals that must be opened up first.
    public let needs: [String]
    public let words: [CourseWord]
    public let pattern: CoursePattern
    public let sentences: [CoursePhrase]
    public let sound: String
    public let culture: String
    public let mistakes: [CourseMistake]
    public let scene: CourseScene
    public let speakingTask: String
    public let writingTask: String
}

public struct CoursePhrase: Codable, Hashable, Sendable {
    public let text: String
    public let translation: String
}

public struct CourseWord: Codable, Hashable, Sendable {
    public let text: String
    public let translation: String
    /// Every form the learner may meet, lowercased.
    public let forms: [String]
    public let recognizeOnly: Bool?
    public let picture: String?
}

public struct CoursePattern: Codable, Sendable {
    public let title: String
    public let note: String
    public let examples: [String]
}

public struct CourseMistake: Codable, Hashable, Sendable {
    public let wrong: String
    public let right: String
    public let reason: String
}

public struct CourseLine: Codable, Hashable, Sendable {
    public static let learner = "You"
    public let speaker: String
    /// Square brackets mark a part the learner fills in, such as `[name]`.
    public let text: String
    public let translation: String
    public var isLearner: Bool { speaker == Self.learner }
}

public struct CourseScene: Codable, Sendable {
    public let title: String
    public let question: String
    public let answer: String
    public let lines: [CourseLine]
}

public struct CourseStory: Codable, Sendable {
    public struct Claim: Codable, Hashable, Sendable {
        public let text: String
        public let isTrue: Bool
    }
    public let title: String
    public let titleTranslation: String
    public let text: String
    public let glossary: [CoursePhrase]
    public let claims: [Claim]
    public let replyTask: String
}

public struct CourseMission: Codable, Sendable {
    public let title: String
    public let problem: String
    public let goals: [String]
    public let lines: [CourseLine]
}

/// All units of one language, in order.
public struct Course: Sendable {
    public let packId: String
    public let units: [CourseUnit]
    public let goals: [CourseGoal]
    private let goalsById: [String: CourseGoal]

    public init(packId: String, units: [CourseUnit]) {
        self.packId = packId
        self.units = units.sorted { $0.unit < $1.unit }
        self.goals = self.units.flatMap(\.goals)
        self.goalsById = Dictionary(goals.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
    }

    public func goal(_ id: String) -> CourseGoal? { goalsById[id] }
    public func unit(_ number: Int) -> CourseUnit? { units.first { $0.unit == number } }

    /// Every goal that has to come before this one, directly or not.
    public func prerequisites(of id: String) -> Set<String> {
        var found: Set<String> = []
        var waiting = goal(id)?.needs ?? []
        while let next = waiting.popLast() {
            guard found.insert(next).inserted else { continue }
            waiting += goal(next)?.needs ?? []
        }
        return found
    }

    public static func load(packId: String, from bundle: Bundle = .main) -> Course? {
        let urls = (bundle.urls(forResourcesWithExtension: "json", subdirectory: nil) ?? [])
            + (bundle.urls(forResourcesWithExtension: "json", subdirectory: "LanguagePacks") ?? [])
        let units = urls
            .filter { $0.lastPathComponent.hasPrefix("\(packId).unit-") }
            .compactMap { url in
                (try? Data(contentsOf: url)).flatMap { try? JSONDecoder().decode(CourseUnit.self, from: $0) }
            }
        return units.isEmpty ? nil : Course(packId: packId, units: units)
    }
}

// MARK: - Progress

public enum CourseSkill: String, Codable, CaseIterable, Sendable {
    case understand, say, write
}

/// How one skill is going for one goal.
public struct SkillRecord: Codable, Equatable, Sendable {
    /// 0 = lots of help, 1 = some help, 2 = from memory.
    public var level = 0
    public var streak = 0
    public var recent: [Bool] = []
    /// Days on which something was produced from memory.
    public var memoryDays: Set<Int> = []
    public var lastDay = 0

    public var successRate: Double? {
        recent.isEmpty ? nil : Double(recent.filter { $0 }.count) / Double(recent.count)
    }
}

/// When a sentence should come back.
public struct SentenceRecord: Codable, Equatable, Sendable {
    public var interval: Double
    public var dueDay: Int
    public var lastDay: Int
}

/// What the app remembers about one language's course. Days are whole days since 2001-01-01, local time.
public struct CourseProgress: Codable, Equatable, Sendable {
    /// Keyed by "goal/skill".
    public var skills: [String: SkillRecord] = [:]
    /// Keyed by "goal/sentence text", so adding sentences later does not shift anyone's progress.
    public var sentences: [String: SentenceRecord] = [:]
    public var sceneViews: [String: Int] = [:]
    public var passedMissions: Set<Int> = []
    public var readStories: Set<Int> = []
    public var lessonsDone = 0

    public init() {}

    public func skill(_ goal: String, _ skill: CourseSkill) -> SkillRecord {
        skills["\(goal)/\(skill.rawValue)"] ?? SkillRecord()
    }

    /// Said and written from memory on this many different days.
    private func memoryDays(_ goal: String) -> Int {
        min(skill(goal, .say).memoryDays.count, skill(goal, .write).memoryDays.count)
    }

    /// Opens the goals that build on this one.
    public func isUsable(_ goal: String) -> Bool { memoryDays(goal) >= 1 }
    public func isSolid(_ goal: String) -> Bool { memoryDays(goal) >= 2 }

    /// Combines two devices. Merging the same progress twice changes nothing.
    func merging(_ other: CourseProgress) -> CourseProgress {
        var result = self
        result.skills.merge(other.skills) { mine, theirs in
            var newest = theirs.lastDay > mine.lastDay ? theirs : mine
            newest.memoryDays = mine.memoryDays.union(theirs.memoryDays)
            return newest
        }
        result.sentences.merge(other.sentences) { $1.lastDay > $0.lastDay ? $1 : $0 }
        result.sceneViews.merge(other.sceneViews, uniquingKeysWith: max)
        result.passedMissions.formUnion(other.passedMissions)
        result.readStories.formUnion(other.readStories)
        result.lessonsDone = max(lessonsDone, other.lessonsDone)
        return result
    }

    public static func day(for date: Date = Date(), calendar: Calendar = .current) -> Int {
        let start = calendar.startOfDay(for: Date(timeIntervalSinceReferenceDate: 0))
        return calendar.dateComponents([.day], from: start, to: calendar.startOfDay(for: date)).day ?? 0
    }
}
