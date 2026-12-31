import Foundation

/// Which tier of the 3-tier pronunciation ladder produced an assessment.
public enum AssessmentTier: String, Codable, Sendable {
    case tier1OnDevice = "Tier 1 (On-Device Apple Speech)"
    case tier2AzureDiagnostic = "Tier 2 (Azure Speech Diagnostic)"

    /// Shown to the learner. The raw values are saved in progress files, so they must not change.
    public var displayName: String {
        switch self {
        case .tier1OnDevice: return "Quick check"
        case .tier2AzureDiagnostic: return "Detailed score"
        }
    }
}

/// Detailed phoneme-level score (populated primarily by Tier 2 Azure Speech).
public struct PhonemeAssessment: Codable, Identifiable, Hashable, Sendable {
    public let id: String
    public let symbol: String
    public let accuracyScore: Double

    public init(symbol: String, accuracyScore: Double) {
        self.id = "\(symbol)-\(UUID().uuidString)"
        self.symbol = symbol
        self.accuracyScore = accuracyScore
    }
}

/// Word-level assessment returned by either Tier 1 or Tier 2 engines.
public struct WordAssessment: Codable, Identifiable, Hashable, Sendable {
    public let id: String
    public let word: String
    public let accuracyScore: Double
    public let errorType: String?
    public let phonemes: [PhonemeAssessment]

    public init(
        word: String,
        accuracyScore: Double,
        errorType: String? = nil,
        phonemes: [PhonemeAssessment] = []
    ) {
        self.id = "\(word)-\(UUID().uuidString)"
        self.word = word
        self.accuracyScore = accuracyScore
        self.errorType = errorType
        self.phonemes = phonemes
    }
}

/// Unified pronunciation result returned across platforms and engines.
public struct PronunciationAssessmentResult: Codable, Sendable {
    public let tier: AssessmentTier
    public let locale: String
    public let referenceText: String
    public let recognizedText: String
    public let overallScore: Double
    public let accuracyScore: Double
    public let fluencyScore: Double?
    public let completenessScore: Double?
    public let prosodyScore: Double?
    public let durationSeconds: Double
    public let words: [WordAssessment]
    public let notice: String?

    public init(
        tier: AssessmentTier,
        locale: String,
        referenceText: String,
        recognizedText: String,
        overallScore: Double,
        accuracyScore: Double,
        fluencyScore: Double? = nil,
        completenessScore: Double? = nil,
        prosodyScore: Double? = nil,
        durationSeconds: Double,
        words: [WordAssessment] = [],
        notice: String? = nil
    ) {
        self.tier = tier
        self.locale = locale
        self.referenceText = referenceText
        self.recognizedText = recognizedText
        self.overallScore = overallScore
        self.accuracyScore = accuracyScore
        self.fluencyScore = fluencyScore
        self.completenessScore = completenessScore
        self.prosodyScore = prosodyScore
        self.durationSeconds = durationSeconds
        self.words = words
        self.notice = notice
    }

    /// Returns the lowest-scoring phonemes/words strictly below `threshold`.
    public func itemsBelowThreshold(_ threshold: Double) -> [CoachTarget] {
        var targets: [CoachTarget] = []

        for word in words {
            let weakPhonemes = word.phonemes.filter { $0.accuracyScore < threshold }
            for phoneme in weakPhonemes {
                targets.append(
                    CoachTarget(
                        word: word.word,
                        phoneme: phoneme.symbol,
                        score: phoneme.accuracyScore
                    )
                )
            }
            if weakPhonemes.isEmpty && word.accuracyScore < threshold {
                targets.append(
                    CoachTarget(
                        word: word.word,
                        phoneme: nil,
                        score: word.accuracyScore
                    )
                )
            }
        }

        if targets.isEmpty && overallScore < threshold {
            targets.append(
                CoachTarget(
                    word: referenceText,
                    phoneme: nil,
                    score: overallScore
                )
            )
        }

        return targets.sorted { $0.score < $1.score }
    }
}

/// Typed errors used by PronunciationEngine implementations for clean fallback logic.
public enum PronunciationEngineError: LocalizedError, Sendable {
    case notConfigured(String)
    case permissionDenied(String)
    case localeUnsupported(String)
    case audioTooLong(maxSeconds: Double, actualSeconds: Double)
    case invalidAudio(String)
    case quotaExceeded(String)
    case networkFailure(String)
    case decodingFailure(String)

    public var errorDescription: String? {
        switch self {
        case .notConfigured(let msg): return msg
        case .permissionDenied(let msg): return msg
        case .localeUnsupported(let msg): return msg
        case .audioTooLong(let maxSeconds, let actualSeconds):
            return String(format: "Audio is %.1fs long; max allowed is %.0fs.", actualSeconds, maxSeconds)
        case .invalidAudio(let msg): return msg
        case .quotaExceeded(let msg): return msg
        case .networkFailure(let msg): return msg
        case .decodingFailure(let msg): return msg
        }
    }

    /// True when the ladder should gracefully fall back to Tier 1 on-device scoring.
    public var shouldFallbackToTier1: Bool {
        switch self {
        case .notConfigured, .localeUnsupported, .quotaExceeded, .networkFailure:
            return true
        case .permissionDenied, .audioTooLong, .invalidAudio, .decodingFailure:
            return false
        }
    }
}
