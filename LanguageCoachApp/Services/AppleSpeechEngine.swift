import Foundation
import Speech

/// Tier 1 (Default / Unlimited): On-device Apple Speech transcription and basic word check.
/// Keeps casual drills completely free and never consumes cloud API quotas.
public final class AppleSpeechEngine: PronunciationEngine, @unchecked Sendable {
    public let tier: AssessmentTier = .tier1OnDevice

    public var isAvailable: Bool {
        SFSpeechRecognizer.authorizationStatus() != .denied &&
        SFSpeechRecognizer.authorizationStatus() != .restricted
    }

    public init() {}

    public func assess(
        audioURL: URL,
        referenceText: String,
        pack: LanguagePack,
        durationSeconds: Double
    ) async throws -> PronunciationAssessmentResult {
        let authorized = await requestAuthorization()
        guard authorized else {
            throw PronunciationEngineError.permissionDenied(
                "Speech recognition permission is required for on-device Tier 1 checks."
            )
        }

        let locale = Locale(identifier: pack.id)
        guard let recognizer = SFSpeechRecognizer(locale: locale) else {
            throw PronunciationEngineError.localeUnsupported(
                "Apple Speech does not support locale '\(pack.id)' on this device."
            )
        }

        guard recognizer.isAvailable else {
            throw PronunciationEngineError.networkFailure(
                "Apple Speech recognizer is temporarily unavailable for \(pack.displayName)."
            )
        }

        let request = SFSpeechURLRecognitionRequest(url: audioURL)
        request.shouldReportPartialResults = false
        let usingOnDevice = recognizer.supportsOnDeviceRecognition
        if usingOnDevice {
            request.requiresOnDeviceRecognition = true
        }

        let recognizedText = try await transcribe(with: recognizer, request: request)
        let evaluation = Self.scoreTranscription(reference: referenceText, recognized: recognizedText)
        let notice = usingOnDevice
            ? "Scored on-device (unlimited, $0 quota used)."
            : "On-device model not downloaded for \(pack.id); used standard Apple Speech."

        return PronunciationAssessmentResult(
            tier: .tier1OnDevice,
            locale: pack.id,
            referenceText: referenceText,
            recognizedText: recognizedText,
            overallScore: evaluation.overallScore,
            accuracyScore: evaluation.overallScore,
            fluencyScore: nil,
            completenessScore: evaluation.completenessScore,
            prosodyScore: nil,
            durationSeconds: durationSeconds,
            words: evaluation.words,
            notice: notice
        )
    }

    private func requestAuthorization() async -> Bool {
        let status = SFSpeechRecognizer.authorizationStatus()
        if status == .authorized { return true }
        if status == .denied || status == .restricted { return false }

        return await withCheckedContinuation { continuation in
            SFSpeechRecognizer.requestAuthorization { newStatus in
                continuation.resume(returning: newStatus == .authorized)
            }
        }
    }

    private func transcribe(
        with recognizer: SFSpeechRecognizer,
        request: SFSpeechURLRecognitionRequest
    ) async throws -> String {
        try await withCheckedThrowingContinuation { continuation in
            let gate = ResumeOnceGate()
            var task: SFSpeechRecognitionTask?
            task = recognizer.recognitionTask(with: request) { result, error in
                if let error {
                    if gate.claim() {
                        task?.cancel()
                        continuation.resume(throwing: PronunciationEngineError.networkFailure(error.localizedDescription))
                    }
                    return
                }
                if let result, result.isFinal {
                    if gate.claim() {
                        continuation.resume(returning: result.bestTranscription.formattedString)
                    }
                }
            }
        }
    }

    /// Lightweight word-level comparison (case/punctuation insensitive).
    public static func scoreTranscription(
        reference: String,
        recognized: String
    ) -> (overallScore: Double, completenessScore: Double, words: [WordAssessment]) {
        let refTokens = tokenize(reference)
        let recTokens = tokenize(recognized)

        guard !refTokens.isEmpty else {
            return (100.0, 100.0, [])
        }

        // For non-spaced scripts like Mandarin/Japanese, fall back to character comparison.
        let compareAsCharacters = refTokens.count == 1 && (refTokens[0].unicodeScalars.contains { $0.value > 0x2E80 })
        let expectedUnits: [String] = compareAsCharacters ? reference.filter { !$0.isWhitespace && !$0.isPunctuation }.map(String.init) : refTokens
        let actualUnits: [String] = compareAsCharacters ? recognized.filter { !$0.isWhitespace && !$0.isPunctuation }.map(String.init) : recTokens

        var actualPool = actualUnits
        var assessments: [WordAssessment] = []
        var matched = 0

        for unit in expectedUnits {
            if let idx = actualPool.firstIndex(of: unit) {
                matched += 1
                actualPool.remove(at: idx)
                assessments.append(WordAssessment(word: unit, accuracyScore: 100.0, errorType: "None"))
            } else {
                assessments.append(WordAssessment(word: unit, accuracyScore: 35.0, errorType: "Mispronunciation"))
            }
        }

        let ratio = Double(matched) / Double(max(1, expectedUnits.count))
        let overall = (ratio * 100.0).rounded()
        return (overall, overall, assessments)
    }

    private static func tokenize(_ text: String) -> [String] {
        text.lowercased()
            .components(separatedBy: CharacterSet.whitespacesAndNewlines.union(.punctuationCharacters))
            .filter { !$0.isEmpty }
    }
}

private final class ResumeOnceGate: @unchecked Sendable {
    private let lock = NSLock()
    private var hasResumed = false

    func claim() -> Bool {
        lock.lock()
        defer { lock.unlock() }
        if hasResumed { return false }
        hasResumed = true
        return true
    }
}
