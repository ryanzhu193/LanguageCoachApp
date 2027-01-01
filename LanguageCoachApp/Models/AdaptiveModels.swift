import Foundation

/// Standardized error tags used for adaptive spelling/writing analytics.
public enum WritingErrorTag: String, Codable, CaseIterable, Identifiable, Sendable {
    case capitalization
    case umlauts
    case pinyinSpelling = "pinyin_spelling"
    case toneMark = "tone_mark"
    case characterRecall = "character_recall"
    case accents
    case spelling

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .capitalization: return "Capitalization"
        case .umlauts: return "Umlauts (ä/ö/ü/ß)"
        case .pinyinSpelling: return "Pinyin spelling"
        case .toneMark: return "Tone mark"
        case .characterRecall: return "Character recall"
        case .accents: return "Accents"
        case .spelling: return "Spelling"
        }
    }
}

/// Persisted stats per phoneme/tone (`phoneme_stats`).
public struct PhonemeStat: Codable, Identifiable, Sendable {
    public var id: String { "\(packId)::\(phoneme)" }
    public let packId: String
    public let phoneme: String
    public var attempts: Int
    public var averageScore: Double
    public var lastScore: Double
    public var lastUpdated: Date

    public init(
        packId: String,
        phoneme: String,
        attempts: Int = 0,
        averageScore: Double = 0,
        lastScore: Double = 0,
        lastUpdated: Date = Date()
    ) {
        self.packId = packId
        self.phoneme = phoneme
        self.attempts = attempts
        self.averageScore = averageScore
        self.lastScore = lastScore
        self.lastUpdated = lastUpdated
    }
}

/// Persisted writing/dictation mistake (`writing_errors`).
public struct WritingErrorRecord: Codable, Identifiable, Sendable {
    public let id: UUID
    public let packId: String
    public let cardId: String
    public let expectedText: String
    public let actualText: String
    public let tags: [WritingErrorTag]
    public let timestamp: Date

    public init(
        id: UUID = UUID(),
        packId: String,
        cardId: String,
        expectedText: String,
        actualText: String,
        tags: [WritingErrorTag],
        timestamp: Date = Date()
    ) {
        self.id = id
        self.packId = packId
        self.cardId = cardId
        self.expectedText = expectedText
        self.actualText = actualText
        self.tags = tags
        self.timestamp = timestamp
    }
}

/// Spaced repetition (SM-2 style) scheduling state per card.
public struct SRSCardState: Codable, Identifiable, Sendable {
    public var id: String { "\(packId)::\(cardId)" }
    public let packId: String
    public let cardId: String
    public var easeFactor: Double
    public var intervalDays: Int
    public var repetitions: Int
    public var dueDate: Date
    public var lastReviewed: Date?

    public init(
        packId: String,
        cardId: String,
        easeFactor: Double = 2.5,
        intervalDays: Int = 0,
        repetitions: Int = 0,
        dueDate: Date = Date(),
        lastReviewed: Date? = nil
    ) {
        self.packId = packId
        self.cardId = cardId
        self.easeFactor = easeFactor
        self.intervalDays = intervalDays
        self.repetitions = repetitions
        self.dueDate = dueDate
        self.lastReviewed = lastReviewed
    }
}

/// Type of practice session logged in `session_logs`.
public enum PracticeMode: String, Codable, Sendable {
    case speaking
    case dictation
    case handwriting
}

/// Persisted session entry (`session_logs`).
public struct SessionLogEntry: Codable, Identifiable, Sendable {
    public let id: UUID
    public let packId: String
    public let cardId: String
    public let mode: PracticeMode
    public let tierUsed: AssessmentTier?
    public let score: Double
    public let durationSeconds: Double
    public let timestamp: Date

    public init(
        id: UUID = UUID(),
        packId: String,
        cardId: String,
        mode: PracticeMode,
        tierUsed: AssessmentTier? = nil,
        score: Double,
        durationSeconds: Double = 0,
        timestamp: Date = Date()
    ) {
        self.id = id
        self.packId = packId
        self.cardId = cardId
        self.mode = mode
        self.tierUsed = tierUsed
        self.score = score
        self.durationSeconds = durationSeconds
        self.timestamp = timestamp
    }
}

/// Root Codable snapshot stored on disk by `AdaptiveStore`.
/// Uses snake_case CodingKeys so exported JSON mirrors cross-platform table names.
public struct AdaptiveSnapshot: Codable, Sendable {
    public var phonemeStats: [PhonemeStat]
    public var writingErrors: [WritingErrorRecord]
    public var srsStates: [SRSCardState]
    public var sessionLogs: [SessionLogEntry]
    /// Course progress per language. Optional, so files from before the course still open.
    public var courses: [String: CourseProgress]?

    public init(
        phonemeStats: [PhonemeStat] = [],
        writingErrors: [WritingErrorRecord] = [],
        srsStates: [SRSCardState] = [],
        sessionLogs: [SessionLogEntry] = [],
        courses: [String: CourseProgress]? = nil
    ) {
        self.phonemeStats = phonemeStats
        self.writingErrors = writingErrors
        self.srsStates = srsStates
        self.sessionLogs = sessionLogs
        self.courses = courses
    }

    enum CodingKeys: String, CodingKey {
        case phonemeStats = "phoneme_stats"
        case writingErrors = "writing_errors"
        case srsStates = "srs_states"
        case sessionLogs = "session_logs"
        case courses
    }
}
