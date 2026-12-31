import Foundation

/// Wrapper for `<id>.deck.json` files bundled inside Resources/LanguagePacks.
public struct SeedDeck: Codable, Sendable {
    public let packId: String
    public let cards: [DeckCard]

    public init(packId: String, cards: [DeckCard]) {
        self.packId = packId
        self.cards = cards
    }
}

/// A single practice card belonging to a LanguagePack.
public struct DeckCard: Codable, Identifiable, Hashable, Sendable {
    public let id: String
    public let prompt: String
    public let romanization: String?
    public let translation: String
    public let focusPhonemes: [String]
    public let writingTags: [WritingErrorTag]
    public let hint: String?
    /// Spoken syllables in dictionary style: `-` splits syllables, `'` comes before the stressed one,
    /// e.g. "Ent-'schul-di-gung". Two marks in one word mean either stress is correct.
    public let syllables: String?
    /// Expected sentence melody, only for cards where one melody is clearly right.
    public let melody: SentenceMelody?

    public init(
        id: String,
        prompt: String,
        romanization: String? = nil,
        translation: String,
        focusPhonemes: [String] = [],
        writingTags: [WritingErrorTag] = [],
        hint: String? = nil,
        syllables: String? = nil,
        melody: SentenceMelody? = nil
    ) {
        self.id = id
        self.prompt = prompt
        self.romanization = romanization
        self.translation = translation
        self.focusPhonemes = focusPhonemes
        self.writingTags = writingTags
        self.hint = hint
        self.syllables = syllables
        self.melody = melody
    }

    /// Best text for typing/dictation comparison (uses romanization if present and requested).
    public func dictationTarget(preferRomanization: Bool) -> String {
        if preferRomanization, let romanization, !romanization.isEmpty {
            return romanization
        }
        return prompt
    }
}
