import Foundation

/// Reads the expected tones from pinyin such as "nǐ hǎo".
public enum PinyinTones {
    public struct Syllable: Equatable, Sendable {
        public let text: String
        /// The tone as spoken, after the standard tone-change rules.
        public let tone: MandarinTone
        /// The tone as written.
        public let written: MandarinTone
    }

    public static func parse(_ pinyin: String, hanzi: String = "") -> [Syllable] {
        let parts = pinyin.components(separatedBy: CharacterSet(charactersIn: " -'’·"))
            .map { $0.trimmingCharacters(in: .punctuationCharacters) }
            .filter { !$0.isEmpty }
        let written = parts.map(tone(of:))
        var spoken = written
        let characters = hanzi.filter { $0.isLetter }.map(String.init)
        let aligned = characters.count == parts.count

        for i in parts.indices.dropLast() {
            let next = written[i + 1]
            if written[i] == .dipping, next == .dipping { spoken[i] = .rising }
            guard aligned else { continue }
            if characters[i] == "不", next == .falling { spoken[i] = .rising }
            // 一 also stays tone 1 in numbers and dates, so only change it where the pinyin says yī before a word.
            if characters[i] == "一", written[i] == .high, i == 0 {
                if next == .falling { spoken[i] = .rising } else if next != .neutral { spoken[i] = .falling }
            }
        }
        return parts.indices.map { Syllable(text: parts[$0], tone: spoken[$0], written: written[$0]) }
    }

    static func tone(of syllable: String) -> MandarinTone {
        for scalar in syllable.decomposedStringWithCanonicalMapping.unicodeScalars {
            switch scalar.value {
            case 0x0304: return .high
            case 0x0301: return .rising
            case 0x030C: return .dipping
            case 0x0300: return .falling
            default: continue
            }
        }
        return .neutral
    }
}

/// Reads dictionary-style syllables such as "ich 'möch-te ei-nen 'Kaf-fee".
public enum StressMarks {
    public struct Word: Equatable, Sendable {
        public let syllables: [String]
        /// Positions that may carry the stress.
        public let stressed: Set<Int>
        public var text: String { syllables.joined() }
    }

    public static func parse(_ marked: String) -> [Word] {
        marked.split(separator: " ").map { word in
            var syllables: [String] = []
            var stressed: Set<Int> = []
            for part in word.split(separator: "-") {
                if part.hasPrefix("'") { stressed.insert(syllables.count) }
                syllables.append(part.replacingOccurrences(of: "'", with: ""))
            }
            return Word(syllables: syllables, stressed: stressed)
        }
    }
}
