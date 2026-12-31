import Foundation

/// Represents one character-level operation in a typing/dictation diff.
public struct DiffSegment: Identifiable, Equatable, Sendable {
    public enum Kind: String, Sendable {
        case equal
        case missing   // Present in expected text, omitted by learner
        case extra     // Typed by learner, absent from expected text
    }

    public let id: UUID
    public let character: String
    public let kind: Kind

    public init(id: UUID = UUID(), character: String, kind: Kind) {
        self.id = id
        self.character = character
        self.kind = kind
    }
}

/// Computes character-level diffs and automatically classifies beginner-friendly writing error tags.
public enum CharacterDiffService {
    /// Returns an LCS-based character diff between `expected` and `actual`.
    public static func diff(expected: String, actual: String) -> [DiffSegment] {
        let a = Array(expected)
        let b = Array(actual)
        let m = a.count
        let n = b.count

        if m == 0 {
            return b.map { DiffSegment(character: String($0), kind: .extra) }
        }
        if n == 0 {
            return a.map { DiffSegment(character: String($0), kind: .missing) }
        }

        // Dynamic programming table for Longest Common Subsequence.
        var dp = Array(repeating: Array(repeating: 0, count: n + 1), count: m + 1)
        for i in stride(from: m - 1, through: 0, by: -1) {
            for j in stride(from: n - 1, through: 0, by: -1) {
                if a[i] == b[j] {
                    dp[i][j] = 1 + dp[i + 1][j + 1]
                } else {
                    dp[i][j] = max(dp[i + 1][j], dp[i][j + 1])
                }
            }
        }

        var segments: [DiffSegment] = []
        var i = 0
        var j = 0
        while i < m && j < n {
            if a[i] == b[j] {
                segments.append(DiffSegment(character: String(a[i]), kind: .equal))
                i += 1
                j += 1
            } else if dp[i + 1][j] >= dp[i][j + 1] {
                segments.append(DiffSegment(character: String(a[i]), kind: .missing))
                i += 1
            } else {
                segments.append(DiffSegment(character: String(b[j]), kind: .extra))
                j += 1
            }
        }
        while i < m {
            segments.append(DiffSegment(character: String(a[i]), kind: .missing))
            i += 1
        }
        while j < n {
            segments.append(DiffSegment(character: String(b[j]), kind: .extra))
            j += 1
        }
        return segments
    }

    /// Computes a 0–100 accuracy percentage from the character diff.
    public static func accuracyScore(expected: String, actual: String) -> Double {
        let trimmedExpected = expected.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedActual = actual.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmedExpected == trimmedActual { return 100.0 }
        if trimmedExpected.isEmpty { return 0.0 }

        let segments = diff(expected: trimmedExpected, actual: trimmedActual)
        let matches = segments.filter { $0.kind == .equal }.count
        let denominator = max(trimmedExpected.count, trimmedActual.count)
        return ((Double(matches) / Double(max(1, denominator))) * 100.0).rounded()
    }

    /// Infers actionable `WritingErrorTag`s based on the script and mismatch type.
    public static func detectTags(
        expected: String,
        actual: String,
        pack: LanguagePack
    ) -> [WritingErrorTag] {
        let exp = expected.trimmingCharacters(in: .whitespacesAndNewlines)
        let act = actual.trimmingCharacters(in: .whitespacesAndNewlines)
        guard exp != act else { return [] }

        var tags: [WritingErrorTag] = []

        if exp.lowercased() == act.lowercased() {
            tags.append(.capitalization)
            return tags
        }

        let strippedExp = stripDiacritics(exp)
        let strippedAct = stripDiacritics(act)

        if strippedExp.lowercased() == strippedAct.lowercased() {
            if pack.id.hasPrefix("de") {
                tags.append(.umlauts)
            } else if pack.id.hasPrefix("zh") {
                tags.append(.toneMark)
            } else {
                tags.append(.accents)
            }
            // "madchen" for "Mädchen" is two mistakes: the umlaut and the capital.
            if !pack.id.hasPrefix("zh"), strippedExp != strippedAct {
                tags.append(.capitalization)
            }
        } else {
            if pack.id.hasPrefix("zh") {
                if containsHanzi(exp) {
                    tags.append(.characterRecall)
                } else {
                    tags.append(.pinyinSpelling)
                }
            } else if pack.usesPencilCanvas {
                tags.append(.characterRecall)
            } else {
                tags.append(.spelling)
            }

            if exp.first?.isUppercase == true && act.first?.isLowercase == true {
                tags.append(.capitalization)
            }
        }

        var unique: [WritingErrorTag] = []
        for tag in tags where !unique.contains(tag) {
            unique.append(tag)
        }
        return unique
    }

    private static func stripDiacritics(_ text: String) -> String {
        text.folding(options: .diacriticInsensitive, locale: Locale(identifier: "en_US_POSIX"))
            .replacingOccurrences(of: "ß", with: "ss")
    }

    private static func containsHanzi(_ text: String) -> Bool {
        text.unicodeScalars.contains { scalar in
            (0x4E00...0x9FFF).contains(scalar.value)
        }
    }
}
