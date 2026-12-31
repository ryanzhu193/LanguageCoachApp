import Foundation

/// Output of running the 3-tier pronunciation ladder on a single recorded clip.
public struct LadderOutcome: Sendable {
    public let assessment: PronunciationAssessmentResult
    public let coachFeedback: CoachFeedback?
    public let coachNotice: String?

    public init(
        assessment: PronunciationAssessmentResult,
        coachFeedback: CoachFeedback? = nil,
        coachNotice: String? = nil
    ) {
        self.assessment = assessment
        self.coachFeedback = coachFeedback
        self.coachNotice = coachNotice
    }
}

/// Orchestrates Tier 1 (on-device), Tier 2 (Azure on-demand with fallback), and Tier 3 (Gemini threshold-gated coach).
public final class PronunciationLadderService: @unchecked Sendable {
    private let tier1Engine: any PronunciationEngine
    private let tier2Engine: any PronunciationEngine
    private let coachProvider: any CoachProvider

    public init(
        tier1Engine: any PronunciationEngine,
        tier2Engine: any PronunciationEngine,
        coachProvider: any CoachProvider
    ) {
        self.tier1Engine = tier1Engine
        self.tier2Engine = tier2Engine
        self.coachProvider = coachProvider
    }

    /// Runs Tier 1 (unlimited on-device check) — never touches Azure or Gemini quotas.
    public func runTier1Check(
        audioURL: URL,
        referenceText: String,
        pack: LanguagePack,
        durationSeconds: Double
    ) async throws -> LadderOutcome {
        let result = try await tier1Engine.assess(
            audioURL: audioURL,
            referenceText: referenceText,
            pack: pack,
            durationSeconds: durationSeconds
        )
        return LadderOutcome(assessment: result)
    }

    /// Runs Tier 2 (Azure) when requested by tapping "Score Pronunciation".
    /// Automatically falls back to Tier 1 on missing config, unsupported locale, quota errors, or network failures.
    /// Calls Tier 3 (Gemini) ONLY when at least one word/phoneme scores strictly below `coachThreshold`.
    public func runTier2Diagnostic(
        audioURL: URL,
        referenceText: String,
        pack: LanguagePack,
        durationSeconds: Double,
        coachThreshold: Double = 75.0
    ) async throws -> LadderOutcome {
        let assessment: PronunciationAssessmentResult

        do {
            assessment = try await tier2Engine.assess(
                audioURL: audioURL,
                referenceText: referenceText,
                pack: pack,
                durationSeconds: durationSeconds
            )
        } catch let error as PronunciationEngineError where error.shouldFallbackToTier1 {
            let fallback = try await tier1Engine.assess(
                audioURL: audioURL,
                referenceText: referenceText,
                pack: pack,
                durationSeconds: durationSeconds
            )
            let mergedNotice = "Used the free quick check instead. \(error.localizedDescription)"
            assessment = PronunciationAssessmentResult(
                tier: fallback.tier,
                locale: fallback.locale,
                referenceText: fallback.referenceText,
                recognizedText: fallback.recognizedText,
                overallScore: fallback.overallScore,
                accuracyScore: fallback.accuracyScore,
                fluencyScore: fallback.fluencyScore,
                completenessScore: fallback.completenessScore,
                prosodyScore: fallback.prosodyScore,
                durationSeconds: fallback.durationSeconds,
                words: fallback.words,
                notice: mergedNotice
            )
        }

        // Strict $0-tier gate: only call Tier 3 Gemini when a word/phoneme scores below threshold.
        let weakTargets = assessment.itemsBelowThreshold(coachThreshold)
        guard !weakTargets.isEmpty else {
            return LadderOutcome(
                assessment: assessment,
                coachFeedback: nil,
                coachNotice: "Everything scored \(Int(coachThreshold)) or higher, so there was nothing to coach."
            )
        }

        guard coachProvider.isConfigured else {
            return LadderOutcome(
                assessment: assessment,
                coachFeedback: nil,
                coachNotice: "Some sounds scored below \(Int(coachThreshold)). Add a Gemini key in Settings to get tips on fixing them."
            )
        }

        do {
            let request = CoachRequest(
                languagePackId: pack.id,
                systemPrompt: pack.coachSystemPrompt,
                referenceText: referenceText,
                recognizedText: assessment.recognizedText,
                weakTargets: weakTargets,
                threshold: coachThreshold
            )
            let feedback = try await coachProvider.coach(request: request)
            return LadderOutcome(assessment: assessment, coachFeedback: feedback)
        } catch {
            return LadderOutcome(
                assessment: assessment,
                coachFeedback: nil,
                coachNotice: "Coaching isn't available right now: \(error.localizedDescription)"
            )
        }
    }
}
