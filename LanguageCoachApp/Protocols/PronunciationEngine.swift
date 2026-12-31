import Foundation

/// Cross-platform contract for speech assessment engines (Tier 1 & Tier 2).
/// Web and Android ports can mirror this interface with equivalent platform APIs.
public protocol PronunciationEngine: Sendable {
    var tier: AssessmentTier { get }
    var isAvailable: Bool { get }

    func assess(
        audioURL: URL,
        referenceText: String,
        pack: LanguagePack,
        durationSeconds: Double
    ) async throws -> PronunciationAssessmentResult
}
