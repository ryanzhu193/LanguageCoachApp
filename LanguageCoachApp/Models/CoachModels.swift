import Foundation

/// A specific word or phoneme flagged below threshold for Tier 3 coaching.
public struct CoachTarget: Codable, Hashable, Sendable {
    public let word: String
    public let phoneme: String?
    public let score: Double

    public init(word: String, phoneme: String? = nil, score: Double) {
        self.word = word
        self.phoneme = phoneme
        self.score = score
    }
}

/// Request passed to a `CoachProvider` (Tier 3).
public struct CoachRequest: Codable, Sendable {
    public let languagePackId: String
    public let systemPrompt: String
    public let referenceText: String
    public let recognizedText: String
    public let weakTargets: [CoachTarget]
    public let threshold: Double

    public init(
        languagePackId: String,
        systemPrompt: String,
        referenceText: String,
        recognizedText: String,
        weakTargets: [CoachTarget],
        threshold: Double
    ) {
        self.languagePackId = languagePackId
        self.systemPrompt = systemPrompt
        self.referenceText = referenceText
        self.recognizedText = recognizedText
        self.weakTargets = weakTargets
        self.threshold = threshold
    }
}

/// Concise structured response returned by Tier 3 Fix-It Coach.
public struct CoachFeedback: Codable, Equatable, Sendable {
    public let observedIssue: String
    public let physicalAdjustment: String
    public let minimalPair: String

    public init(
        observedIssue: String,
        physicalAdjustment: String,
        minimalPair: String
    ) {
        self.observedIssue = observedIssue
        self.physicalAdjustment = physicalAdjustment
        self.minimalPair = minimalPair
    }
}

/// Typed errors for Tier 3 CoachProvider implementations.
public enum CoachProviderError: LocalizedError, Sendable {
    case notConfigured(String)
    case quotaExceeded(String)
    case networkFailure(String)
    case decodingFailure(String)

    public var errorDescription: String? {
        switch self {
        case .notConfigured(let msg): return msg
        case .quotaExceeded(let msg): return msg
        case .networkFailure(let msg): return msg
        case .decodingFailure(let msg): return msg
        }
    }
}
