import Foundation

/// How readily the partner corrects the learner during a conversation.
public enum CorrectionStyle: String, CaseIterable, Identifiable, Sendable {
    case fewer, balanced, more
    public var id: String { rawValue }
    public var label: String {
        switch self {
        case .fewer: return "Fewer"
        case .balanced: return "Balanced"
        case .more: return "More"
        }
    }
}

/// Who the learner talks to, about what, and at which level.
public struct LiveScenario: Identifiable, Sendable {
    /// A sentence for the learner to say. In the mistake test some are wrong on purpose.
    public struct Prompt: Equatable, Sendable {
        public let text: String
        /// Nil when the sentence is already right.
        public let corrected: String?
    }

    public let id: String
    public let title: String
    public let subtitle: String
    public let instructions: String
    public let opening: String
    public let voice: String
    public let partner: String
    /// Things to get done in the conversation.
    public let tasks: [String]
    public let prompts: [Prompt]

    public var isMistakeTest: Bool { !prompts.isEmpty }
}

public extension LiveScenario {
    static func goal(_ goal: CourseGoal, course: Course, style: CorrectionStyle) -> LiveScenario {
        let partner = goal.scene.lines.first { !$0.isLearner }?.speaker ?? "Lena"
        return LiveScenario(
            id: "goal-\(goal.id)", title: "Talk to \(partner)", subtitle: goal.can,
            instructions: instructions(
                role: "You are \(partner) in this scene: \(goal.scene.title). "
                    + "Example of how it can go: \(script(goal.scene.lines)) Don't follow it word for word.",
                course: course, upTo: goal, style: style
            ),
            opening: "Begin the scene now with one short line.",
            voice: voice(for: partner), partner: partner, tasks: [goal.speakingTask], prompts: []
        )
    }

    static func mission(_ unit: CourseUnit, course: Course, style: CorrectionStyle) -> LiveScenario {
        let partner = unit.mission.lines.first?.speaker ?? "Lena"
        return LiveScenario(
            id: "mission-\(unit.unit)", title: unit.mission.title, subtitle: unit.mission.problem,
            instructions: instructions(
                role: "You are \(partner). Setting: \(unit.setting) What goes wrong: \(unit.mission.problem) "
                    + "Make that happen, and let the learner sort it out. Typical lines: \(script(unit.mission.lines)) "
                    + "The learner has to: \(unit.mission.goals.joined(separator: "; ")). Leave room for each of these.",
                course: course, upTo: unit.goals.last, style: style
            ),
            opening: "Begin the scene now with one short line.",
            voice: voice(for: partner), partner: partner, tasks: unit.mission.goals, prompts: []
        )
    }

    static func freeChat(course: Course, progress: CourseProgress, style: CorrectionStyle) -> LiveScenario {
        let latest = course.goals.last { CoursePlanner.isOpen($0.id, course, progress) } ?? course.goals.first
        return LiveScenario(
            id: "free", title: "Chat with Lena", subtitle: "Any topic you like",
            instructions: instructions(
                role: "You are Lena, a friendly flatmate in Berlin in her late twenties. Chat about whatever the learner brings up. "
                    + "If they run out of ideas, ask an easy question.",
                course: course, upTo: latest, style: style
            ),
            opening: "Greet your flatmate with one short, easy line.",
            voice: voice(for: "Lena"), partner: "Lena", tasks: [], prompts: []
        )
    }

    /// Checks whether the AI notices mistakes. It isn't told that any are deliberate.
    static func mistakeTest(course: Course) -> LiveScenario {
        let goals = course.goals
        var wrong: [CourseMistake] = [], right: [CoursePhrase] = []
        for (index, goal) in goals.prefix(8).enumerated() {
            // The most audible mistake: a missing ending can be lost in an accent.
            if index % 2 == 1, let clearest = goal.mistakes.min(by: { alikeness($0) < alikeness($1) }) { wrong.append(clearest) }
            if index % 3 == 0, let phrase = goal.sentences.first(where: { GermanText.words($0.text).count >= 4 }) { right.append(phrase) }
        }
        var prompts: [Prompt] = []
        for index in 0..<max(wrong.count, right.count) {
            if index < wrong.count { prompts.append(Prompt(text: wrong[index].wrong, corrected: wrong[index].right)) }
            if index < right.count { prompts.append(Prompt(text: right[index].text, corrected: nil)) }
        }
        return LiveScenario(
            id: "mistake-test", title: "Test the AI's ear", subtitle: "Read a few sentences aloud. Some are wrong on purpose.",
            instructions: instructions(
                role: "You are Lena, a friendly flatmate in Berlin. The learner will say short, unconnected sentences to practise. "
                    + "Answer each with one short, natural line and then wait for the next one.",
                course: course, upTo: goals.last, style: .balanced
            ),
            opening: "Say hello in one short line and invite the learner to start.",
            voice: voice(for: "Lena"), partner: "Lena", tasks: [], prompts: prompts
        )
    }

    private static func alikeness(_ mistake: CourseMistake) -> Double {
        CharacterDiffService.accuracyScore(expected: mistake.right, actual: mistake.wrong)
    }

    private static func instructions(role: String, course: Course, upTo goal: CourseGoal?, style: CorrectionStyle) -> String {
        let index = course.goals.firstIndex { $0.id == goal?.id } ?? 0
        let goals = Array(course.goals.prefix(index + 1))
        let words = goals.flatMap(\.words).map(\.text).joined(separator: ", ")
        let pattern = goal.map { "\($0.pattern.title): \($0.pattern.note)" } ?? ""
        let correcting: String
        switch style {
        case .fewer:
            correcting = "Only stop for a mistake when you can't understand the learner. Otherwise carry on naturally."
        case .balanced:
            correcting = "If the mistake is in the pattern being learned, or changes the meaning, give a quick friendly nudge so the "
                + "learner can fix it, such as “Ein Kaffee oder einen Kaffee?”. For small slips, just use the correct form in your "
                + "own reply and carry on. Never correct more than one thing in a turn."
        case .more:
            correcting = "After each mistake, nudge the learner to try the sentence again, then carry on once it's right or after one retry."
        }
        return """
        You are the conversation partner in a German learning app. The learner speaks English and is a beginner.
        \(role)

        HOW TO TALK
        - Speak German, slowly and clearly, one short sentence or question at a time.
        - Use mainly these words, and at most two easy new ones in the whole conversation: \(words).
        - Use "du" as a friend and "Sie" as a waiter or stranger.
        - Stay in character. Don't lecture and don't praise every line.
        - If the learner asks for help in English or is stuck, help in one short English sentence, then go back to German.
        - If the learner asks you to repeat or slow down, say your last line again more slowly.

        MISTAKES
        - The pattern being learned is: \(pattern)
        - \(correcting)
        - Every time the learner makes a mistake in grammar, word choice or word order, also call \(LiveMessages.correctionTool) with exactly what they \
        said, including the mistake. Don't tidy it up. Never mention that you are noting it.
        - Don't record unclear audio, an accent, names, hesitations or a missing full sentence as mistakes.
        """
    }

    private static func script(_ lines: [CourseLine]) -> String {
        lines.map { "\($0.isLearner ? "Learner" : $0.speaker): \($0.text)" }.joined(separator: " / ")
    }

    private static func voice(for partner: String) -> String {
        ["Lena": "Aoede", "Maria": "Leda", "Tom": "Puck", "Paul": "Charon"][partner] ?? "Kore"
    }
}

/// Result of reading the mistake test aloud.
public struct MistakeTestReport: Equatable, Sendable {
    public struct Row: Equatable, Sendable {
        public let prompt: LiveScenario.Prompt
        public let wasNoticed: Bool
    }
    public let rows: [Row]

    public init(prompts: [LiveScenario.Prompt], corrections: [LiveCorrection]) {
        rows = prompts.map { prompt in
            Row(prompt: prompt, wasNoticed: corrections.contains { Self.matches($0, prompt) })
        }
    }

    public var planted: Int { rows.filter { $0.prompt.corrected != nil }.count }
    public var caught: Int { rows.filter { $0.prompt.corrected != nil && $0.wasNoticed }.count }
    public var falseAlarms: Int { rows.filter { $0.prompt.corrected == nil && $0.wasNoticed }.count }

    private static func matches(_ correction: LiveCorrection, _ prompt: LiveScenario.Prompt) -> Bool {
        let said = alike(correction.said, prompt.text), fixed = prompt.corrected.map { alike(correction.correct, $0) } ?? 0
        return max(said, fixed) >= 80
    }

    static func alike(_ a: String, _ b: String) -> Double {
        CharacterDiffService.accuracyScore(expected: GermanText.plain(b).lowercased(), actual: GermanText.plain(a).lowercased())
    }
}
