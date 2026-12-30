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

    public init(
        id: String,
        prompt: String,
        romanization: String? = nil,
        translation: String,
        focusPhonemes: [String] = [],
        writingTags: [WritingErrorTag] = [],
        hint: String? = nil
    ) {
        self.id = id
        self.prompt = prompt
        self.romanization = romanization
        self.translation = translation
        self.focusPhonemes = focusPhonemes
        self.writingTags = writingTags
        self.hint = hint
    }

    /// Best text for typing/dictation comparison (uses romanization if present and requested).
    public func dictationTarget(preferRomanization: Bool) -> String {
        if preferRomanization, let romanization, !romanization.isEmpty {
            return romanization
        }
        return prompt
    }
}
