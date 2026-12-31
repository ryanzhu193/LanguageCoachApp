import XCTest
@testable import LanguageCoachApp

final class PronunciationLadderTests: XCTestCase {
    private let samplePack = LanguagePack(
        id: "de-DE",
        displayName: "German",
        azureLocale: "de-DE",
        supportsProsody: true,
        scriptType: "latin",
        usesPencilCanvas: false,
        coachSystemPrompt: "Be concise.",
        targetPhonemes: ["yː"]
    )

    func testFallsBackToTier1WhenAzureQuotaExceeded() async throws {
        let tier1 = MockEngine(tier: .tier1OnDevice, result: makeResult(tier: .tier1OnDevice, score: 85))
        let tier2 = MockEngine(tier: .tier2AzureDiagnostic, error: .quotaExceeded("Cap reached"))
        let coach = MockCoach(configured: true)

        let ladder = PronunciationLadderService(tier1Engine: tier1, tier2Engine: tier2, coachProvider: coach)
        let outcome = try await ladder.runTier2Diagnostic(
            audioURL: URL(fileURLWithPath: "/tmp/fake.wav"),
            referenceText: "über",
            pack: samplePack,
            durationSeconds: 2.0,
            coachThreshold: 75
        )

        XCTAssertEqual(outcome.assessment.tier, .tier1OnDevice)
        XCTAssertTrue(outcome.assessment.notice?.contains("quick check instead") == true)
        XCTAssertNil(outcome.coachFeedback)
        XCTAssertEqual(coach.callCount, 0)
    }

    func testSkipsTier3CoachWhenAllScoresAboveThreshold() async throws {
        let tier1 = MockEngine(tier: .tier1OnDevice, result: makeResult(tier: .tier1OnDevice, score: 90))
        let tier2 = MockEngine(tier: .tier2AzureDiagnostic, result: makeResult(tier: .tier2AzureDiagnostic, score: 88))
        let coach = MockCoach(configured: true)

        let ladder = PronunciationLadderService(tier1Engine: tier1, tier2Engine: tier2, coachProvider: coach)
        let outcome = try await ladder.runTier2Diagnostic(
            audioURL: URL(fileURLWithPath: "/tmp/fake.wav"),
            referenceText: "über",
            pack: samplePack,
            durationSeconds: 2.0,
            coachThreshold: 75
        )

        XCTAssertNil(outcome.coachFeedback)
        XCTAssertEqual(coach.callCount, 0)
    }

    func testCallsTier3CoachOnlyWhenBelowThreshold() async throws {
        let lowResult = PronunciationAssessmentResult(
            tier: .tier2AzureDiagnostic,
            locale: "de-DE",
            referenceText: "über",
            recognizedText: "uber",
            overallScore: 62,
            accuracyScore: 62,
            durationSeconds: 2.0,
            words: [
                WordAssessment(
                    word: "über",
                    accuracyScore: 62,
                    phonemes: [PhonemeAssessment(symbol: "yː", accuracyScore: 52)]
                )
            ]
        )

        let tier1 = MockEngine(tier: .tier1OnDevice, result: makeResult(tier: .tier1OnDevice, score: 50))
        let tier2 = MockEngine(tier: .tier2AzureDiagnostic, result: lowResult)
        let coach = MockCoach(configured: true)

        let ladder = PronunciationLadderService(tier1Engine: tier1, tier2Engine: tier2, coachProvider: coach)
        let outcome = try await ladder.runTier2Diagnostic(
            audioURL: URL(fileURLWithPath: "/tmp/fake.wav"),
            referenceText: "über",
            pack: samplePack,
            durationSeconds: 2.0,
            coachThreshold: 75
        )

        XCTAssertEqual(coach.callCount, 1)
        XCTAssertNotNil(outcome.coachFeedback)
    }

    private func makeResult(tier: AssessmentTier, score: Double) -> PronunciationAssessmentResult {
        PronunciationAssessmentResult(
            tier: tier,
            locale: "de-DE",
            referenceText: "über",
            recognizedText: "über",
            overallScore: score,
            accuracyScore: score,
            durationSeconds: 2.0,
            words: [WordAssessment(word: "über", accuracyScore: score)]
        )
    }
}

final class AzureResponseParsingTests: XCTestCase {
    /// Shape from Microsoft's short-audio REST docs: scores sit directly on each item.
    func testReadsScoresFromRESTResponse() throws {
        let result = try parse("""
        {"RecognitionStatus": "Success", "DisplayText": "Good morning.", "NBest": [{
          "Confidence": 0.98, "Display": "Good morning.",
          "AccuracyScore": 91.0, "FluencyScore": 88.0, "CompletenessScore": 100.0, "PronScore": 90.5,
          "Words": [
            {"Word": "good", "AccuracyScore": 95.0, "ErrorType": "None",
             "Phonemes": [{"Phoneme": "g", "AccuracyScore": 97.0}]},
            {"Word": "morning", "AccuracyScore": 60, "ErrorType": "Mispronunciation",
             "Phonemes": [{"Phoneme": "", "AccuracyScore": 40.0}]}
          ]}]}
        """)

        XCTAssertEqual(result.overallScore, 90.5)
        XCTAssertEqual(result.accuracyScore, 91.0)
        XCTAssertEqual(result.fluencyScore, 88.0)
        XCTAssertEqual(result.completenessScore, 100.0)
        XCTAssertEqual(result.words.map(\.accuracyScore), [95.0, 60.0])
        XCTAssertEqual(result.words.first?.phonemes.first?.accuracyScore, 97.0)
        XCTAssertEqual(result.words.last?.errorType, "Mispronunciation")
        XCTAssertEqual(result.words.last?.phonemes.count, 0, "Unnamed phonemes should be skipped")
        XCTAssertEqual(result.itemsBelowThreshold(75).map(\.word), ["morning"])
    }

    func testReadsScoresNestedLikeSpeechSDK() throws {
        let result = try parse("""
        {"NBest": [{"PronunciationAssessment": {"PronScore": 82.0, "AccuracyScore": 80.0},
          "Words": [{"Word": "hallo", "PronunciationAssessment": {"AccuracyScore": 81.0}}]}]}
        """)

        XCTAssertEqual(result.overallScore, 82.0)
        XCTAssertEqual(result.words.first?.accuracyScore, 81.0)
    }

    func testThrowsInsteadOfUsingConfidenceWhenScoresAreMissing() {
        XCTAssertThrowsError(try parse("""
        {"NBest": [{"Confidence": 0.98, "Display": "Hallo", "Words": []}]}
        """))
    }

    private func parse(_ json: String) throws -> PronunciationAssessmentResult {
        try AzureSpeechEngine().parseAzureResponse(
            data: Data(json.utf8),
            locale: "de-DE",
            referenceText: "test",
            durationSeconds: 1.0
        )
    }
}

private final class MockEngine: PronunciationEngine, @unchecked Sendable {
    let tier: AssessmentTier
    var isAvailable: Bool { true }
    let result: PronunciationAssessmentResult?
    let error: PronunciationEngineError?

    init(tier: AssessmentTier, result: PronunciationAssessmentResult? = nil, error: PronunciationEngineError? = nil) {
        self.tier = tier
        self.result = result
        self.error = error
    }

    func assess(
        audioURL: URL,
        referenceText: String,
        pack: LanguagePack,
        durationSeconds: Double
    ) async throws -> PronunciationAssessmentResult {
        if let error { throw error }
        return result!
    }
}

private final class MockCoach: CoachProvider, @unchecked Sendable {
    let providerName = "MockCoach"
    let isConfigured: Bool
    var callCount = 0

    init(configured: Bool) {
        self.isConfigured = configured
    }

    func coach(request: CoachRequest) async throws -> CoachFeedback {
        callCount += 1
        return CoachFeedback(
            observedIssue: "Vowel unrounded.",
            physicalAdjustment: "Keep tongue high like 'ee' and round lips tightly.",
            minimalPair: "über vs. Ufer (ü vs. u)"
        )
    }
}
