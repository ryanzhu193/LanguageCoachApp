import Foundation

/// Which kind of melody matters in a language.
public enum ProsodyMode: String, Codable, Sendable {
    /// Pitch changes word meaning (Mandarin). Expected tones are read from the card's romanization.
    case tones
    /// Word stress, pace and sentence melody (German). Expected stress is read from the card's `syllables`.
    case stress
}

public enum SentenceMelody: String, Codable, Sendable {
    case falling, rising
}

/// Deliberately coarse. These are our own estimates, so a score out of 100 would claim too much.
public enum ProsodyVerdict: String, Codable, Sendable {
    case good, close, retry, unclear

    public var label: String {
        switch self {
        case .good: return "Good"
        case .close: return "Close"
        case .retry: return "Try again"
        case .unclear: return "Not sure"
        }
    }

    /// Value stored in `phoneme_stats`; nil when nothing was learned.
    public var statScore: Double? {
        switch self {
        case .good: return 100
        case .close: return 70
        case .retry: return 40
        case .unclear: return nil
        }
    }
}

/// One line of feedback: a syllable's tone, or a word's stress, or the pace or melody of the phrase.
public struct ProsodyCheck: Identifiable, Equatable, Sendable {
    public let id: String
    public let title: String
    public var verdict: ProsodyVerdict
    public var detail: String
    /// Key in `phoneme_stats`, when this check trains something the app tracks.
    public let statKey: String?

    public init(id: String, title: String, verdict: ProsodyVerdict, detail: String, statKey: String? = nil) {
        self.id = id
        self.title = title
        self.verdict = verdict
        self.detail = detail
        self.statKey = statKey
    }
}

/// A point on the pitch graph. `x` counts syllables (1.5 is the middle of the second one), so two
/// recordings line up even when one speaker is slower.
public struct PitchPoint: Identifiable, Equatable, Sendable {
    public let id: Int
    public let x: Double
    public let semitones: Double
    /// Points with the same segment are joined; a new segment starts after each voiceless gap.
    public let segment: Int
}

public struct ProsodyReport: Equatable, Sendable {
    public var syllables: [String] = []
    public var checks: [ProsodyCheck] = []
    public var curve: [PitchPoint] = []
    public var target: [PitchPoint] = []
    /// Shown instead of results when the recording could not be judged.
    public var problem: String?
    /// Mid pitch of the voice in semitones, remembered between recordings to judge high and low.
    public var voiceCenter: Double?
    /// Seconds from first to last voiced sound, used to compare pace.
    public var spokenSeconds: Double = 0

    public init() {}
}
