import Foundation

public enum GermanText {
    /// Words with punctuation removed. An apostrophe inside a word stays, as in "geht's".
    public static func words(_ text: String) -> [String] {
        text.replacingOccurrences(of: "’", with: "'")
            .components(separatedBy: CharacterSet.letters.union(.decimalDigits).union(CharacterSet(charactersIn: "'")).inverted)
            .filter { !$0.isEmpty }
    }

    public static func plain(_ text: String) -> String { words(text).joined(separator: " ") }

    /// "für" typed on a keyboard without umlauts is "fuer".
    static func withoutUmlauts(_ text: String) -> String {
        [("ä", "ae"), ("ö", "oe"), ("ü", "ue"), ("ß", "ss")].reduce(text.lowercased()) {
            $0.replacingOccurrences(of: $1.0, with: $1.1)
        }
    }
}

public struct AnswerResult: Equatable, Sendable {
    public let isCorrect: Bool
    /// Why it was wrong, or a small thing to notice about a right answer.
    public let note: String?
    /// The correct version closest to what the learner gave.
    public let expected: String
}

public enum AnswerChecker {
    /// Checks typed German. Punctuation is ignored, capitals and "ue" for "ü" are pointed out but accepted.
    public static func checkWritten(_ answer: String, for phrase: CoursePhrase, in course: Course) -> AnswerResult {
        let accepted = acceptedAnswers(for: phrase, in: course)
        let given = GermanText.plain(answer)
        for expected in accepted where GermanText.plain(expected) == given {
            return AnswerResult(isCorrect: true, note: nil, expected: expected)
        }
        for expected in accepted where GermanText.plain(expected).lowercased() == given.lowercased() {
            return AnswerResult(isCorrect: true, note: "Right. Watch the capitals: German nouns always get one.", expected: expected)
        }
        for expected in accepted
        where GermanText.withoutUmlauts(GermanText.plain(expected)) == GermanText.withoutUmlauts(given) {
            return AnswerResult(isCorrect: true, note: "Right. Look at how it's spelled with ä, ö, ü or ß.", expected: expected)
        }
        let closest = accepted.max {
            CharacterDiffService.accuracyScore(expected: $0, actual: answer) < CharacterDiffService.accuracyScore(expected: $1, actual: answer)
        } ?? phrase.text
        return AnswerResult(isCorrect: false, note: reason(for: given, expected: closest, in: course), expected: closest)
    }

    /// Two sentences with the same English meaning are both right answers to that English prompt.
    public static func acceptedAnswers(for phrase: CoursePhrase, in course: Course) -> [String] {
        guard !phrase.translation.isEmpty else { return [phrase.text] }
        let meaning = phrase.translation.lowercased()
        let same = course.goals.flatMap(\.sentences).filter { $0.translation.lowercased() == meaning }.map(\.text)
        return [phrase.text] + same.filter { $0 != phrase.text }
    }

    /// Whether the speech recogniser heard enough of the line. Parts in square brackets can be anything.
    public static func wasSaid(_ line: String, heard: String, minimum: Double = 0.75) -> Bool {
        let fixed = line.replacingOccurrences(of: #"\[[^\]]*\]"#, with: " ", options: .regularExpression)
        let expected = GermanText.words(fixed).map(GermanText.withoutUmlauts)
        guard !expected.isEmpty else { return !heard.isEmpty }
        var pool = GermanText.words(heard).map { GermanText.withoutUmlauts(digitsAsWords($0)) }
        var found = 0
        for word in expected {
            if let index = pool.firstIndex(of: word) {
                pool.remove(at: index)
                found += 1
            }
        }
        return Double(found) / Double(expected.count) >= minimum
    }

    /// The recogniser writes "zwei Euro" as "2 Euro".
    private static func digitsAsWords(_ word: String) -> String {
        let numbers = ["0": "null", "1": "ein", "2": "zwei", "3": "drei", "4": "vier", "5": "fünf", "6": "sechs", "7": "sieben",
                       "8": "acht", "9": "neun", "10": "zehn", "11": "elf", "12": "zwölf"]
        return numbers[word] ?? word
    }

    private static func reason(for given: String, expected: String, in course: Course) -> String? {
        let mistakes = course.goals.flatMap(\.mistakes)
        if let known = mistakes.first(where: { GermanText.plain($0.wrong).lowercased() == given.lowercased() }) {
            return known.reason
        }
        let wanted = GermanText.words(expected).map { $0.lowercased() }, got = GermanText.words(given).map { $0.lowercased() }
        if wanted.sorted() == got.sorted() { return "The right words, in a different order." }
        if got.count == wanted.count {
            let different = zip(got, wanted).filter { $0 != $1 }
            if different.count == 1, let only = different.first { return "Only one word is off: “\(only.1)”, not “\(only.0)”." }
        }
        if got.count < wanted.count, got.allSatisfy(wanted.contains) { return "Something is missing." }
        return nil
    }
}
