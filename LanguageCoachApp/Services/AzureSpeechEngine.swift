import Foundation

/// Tier 2 (On-Demand Diagnostic): Microsoft Azure AI Speech Short Audio REST pronunciation assessment.
/// Expects 16kHz, 16-bit mono PCM WAV audio <= 30 seconds and enforces the monthly free-tier cap.
public final class AzureSpeechEngine: PronunciationEngine, @unchecked Sendable {
    public let tier: AssessmentTier = .tier2AzureDiagnostic

    private let keychain: KeychainStore
    private let quotaTracker: QuotaTracker
    private let session: URLSession

    public init(
        keychain: KeychainStore = .shared,
        quotaTracker: QuotaTracker = QuotaTracker(),
        session: URLSession = .shared
    ) {
        self.keychain = keychain
        self.quotaTracker = quotaTracker
        self.session = session
    }

    public var isAvailable: Bool {
        let key = keychain.read(.azureSpeechKey)
        let region = keychain.read(.azureSpeechRegion)
        return !key.isEmpty && !region.isEmpty
    }

    public func assess(
        audioURL: URL,
        referenceText: String,
        pack: LanguagePack,
        durationSeconds: Double
    ) async throws -> PronunciationAssessmentResult {
        let apiKey = keychain.read(.azureSpeechKey)
        let region = keychain.read(.azureSpeechRegion).lowercased()

        guard !apiKey.isEmpty, !region.isEmpty else {
            throw PronunciationEngineError.notConfigured(
                "Azure Speech key or region is not set. Add them in Settings or continue using free Tier 1."
            )
        }

        guard let azureLocale = pack.azureLocale, !azureLocale.isEmpty else {
            throw PronunciationEngineError.localeUnsupported(
                "\(pack.displayName) does not specify an azureLocale; using Tier 1 instead."
            )
        }

        if durationSeconds > WAVEncoder.maxDurationSeconds {
            throw PronunciationEngineError.audioTooLong(
                maxSeconds: WAVEncoder.maxDurationSeconds,
                actualSeconds: durationSeconds
            )
        }

        guard quotaTracker.canConsume(durationSeconds: durationSeconds) else {
            throw PronunciationEngineError.quotaExceeded(
                "Monthly free-tier cap (\(Int(quotaTracker.monthlyCapMinutes)) min) reached. Falling back to Tier 1."
            )
        }

        let audioData: Data
        do {
            audioData = try Data(contentsOf: audioURL)
        } catch {
            throw PronunciationEngineError.invalidAudio("Could not read recorded WAV file: \(error.localizedDescription)")
        }

        let validatedDuration: Double
        switch WAVEncoder.validateAzureShortAudioWAV(audioData) {
        case .success(let wavDuration):
            validatedDuration = max(durationSeconds, wavDuration)
        case .failure(let error):
            throw error
        }

        var components = URLComponents()
        components.scheme = "https"
        components.host = "\(region).stt.speech.microsoft.com"
        components.path = "/speech/recognition/conversation/cognitiveservices/v1"
        components.queryItems = [
            URLQueryItem(name: "language", value: azureLocale),
            URLQueryItem(name: "format", value: "detailed")
        ]

        guard let url = components.url else {
            throw PronunciationEngineError.notConfigured("Invalid Azure Speech region '\(region)'.")
        }

        let assessmentHeader = try buildAssessmentHeader(
            referenceText: referenceText,
            enableProsody: pack.supportsProsody
        )

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.httpBody = audioData
        request.timeoutInterval = 25
        request.setValue(apiKey, forHTTPHeaderField: "Ocp-Apim-Subscription-Key")
        request.setValue("audio/wav; codecs=audio/pcm; samplerate=16000", forHTTPHeaderField: "Content-Type")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue(assessmentHeader, forHTTPHeaderField: "Pronunciation-Assessment")

        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await session.data(for: request)
        } catch {
            throw PronunciationEngineError.networkFailure("Azure Speech request failed: \(error.localizedDescription)")
        }

        guard let http = response as? HTTPURLResponse else {
            throw PronunciationEngineError.networkFailure("Unexpected non-HTTP response from Azure Speech.")
        }

        switch http.statusCode {
        case 200...299:
            break
        case 429:
            throw PronunciationEngineError.quotaExceeded("Azure Speech free-tier rate/quota limit reached (HTTP 429).")
        case 401, 403:
            throw PronunciationEngineError.quotaExceeded("Azure Speech rejected the key or quota (HTTP \(http.statusCode)).")
        default:
            let message = String(data: data, encoding: .utf8) ?? "HTTP \(http.statusCode)"
            throw PronunciationEngineError.networkFailure("Azure Speech error (\(http.statusCode)): \(message.prefix(160))")
        }

        let result = try parseAzureResponse(
            data: data,
            locale: azureLocale,
            referenceText: referenceText,
            durationSeconds: validatedDuration
        )

        // Only deduct minutes after a successful diagnostic response.
        quotaTracker.recordUsage(seconds: validatedDuration)
        return result
    }

    private func buildAssessmentHeader(referenceText: String, enableProsody: Bool) throws -> String {
        var config: [String: Any] = [
            "ReferenceText": referenceText,
            "GradingSystem": "HundredMark",
            "Granularity": "Phoneme",
            "Dimension": "Comprehensive",
            "EnableMiscue": true
        ]
        if enableProsody {
            config["EnableProsodyAssessment"] = true
        }
        let jsonData = try JSONSerialization.data(withJSONObject: config)
        return jsonData.base64EncodedString()
    }

    /// Parses the Azure Short Audio REST payload.
    /// The REST API puts scores directly on `NBest[0]`, each word, and each phoneme. The Speech SDK nests
    /// the same fields under `PronunciationAssessment`, so `scoreFields` accepts both shapes.
    public func parseAzureResponse(
        data: Data,
        locale: String,
        referenceText: String,
        durationSeconds: Double
    ) throws -> PronunciationAssessmentResult {
        guard let root = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw PronunciationEngineError.decodingFailure("Could not decode Azure Speech JSON response.")
        }

        let displayText = (root["DisplayText"] as? String) ?? ""
        let nBest = root["NBest"] as? [[String: Any]] ?? []
        guard let best = nBest.first else {
            return PronunciationAssessmentResult(
                tier: .tier2AzureDiagnostic,
                locale: locale,
                referenceText: referenceText,
                recognizedText: displayText,
                overallScore: 0,
                accuracyScore: 0,
                durationSeconds: durationSeconds,
                words: [],
                notice: "Azure Speech did not detect any speech in the clip."
            )
        }

        // `Confidence` is speech-recognition confidence, not pronunciation quality, so never use it as a score.
        let pa = Self.scoreFields(of: best)
        guard let pronScore = (pa["PronScore"] as? Double) ?? (pa["AccuracyScore"] as? Double) else {
            throw PronunciationEngineError.decodingFailure("Azure Speech returned no pronunciation scores.")
        }
        let accuracy = (pa["AccuracyScore"] as? Double) ?? pronScore
        let fluency = pa["FluencyScore"] as? Double
        let completeness = pa["CompletenessScore"] as? Double
        let prosody = pa["ProsodyScore"] as? Double

        let rawWords = best["Words"] as? [[String: Any]] ?? []
        let words: [WordAssessment] = rawWords.compactMap { wordDict in
            guard let wordText = wordDict["Word"] as? String else { return nil }
            let wordPA = Self.scoreFields(of: wordDict)
            let wordScore = (wordPA["AccuracyScore"] as? Double) ?? 0
            let errorType = wordPA["ErrorType"] as? String

            let rawPhonemes = wordDict["Phonemes"] as? [[String: Any]] ?? []
            let phonemes: [PhonemeAssessment] = rawPhonemes.compactMap { phDict in
                // Azure only names phonemes for some locales (not de-DE); unnamed ones can't be shown or coached.
                guard let symbol = phDict["Phoneme"] as? String, !symbol.isEmpty else { return nil }
                let phPA = Self.scoreFields(of: phDict)
                let phScore = (phPA["AccuracyScore"] as? Double) ?? wordScore
                return PhonemeAssessment(symbol: symbol, accuracyScore: phScore)
            }

            return WordAssessment(
                word: wordText,
                accuracyScore: wordScore,
                errorType: errorType,
                phonemes: phonemes
            )
        }

        let recognized = (best["Display"] as? String) ?? displayText
        return PronunciationAssessmentResult(
            tier: .tier2AzureDiagnostic,
            locale: locale,
            referenceText: referenceText,
            recognizedText: recognized,
            overallScore: pronScore,
            accuracyScore: accuracy,
            fluencyScore: fluency,
            completenessScore: completeness,
            prosodyScore: prosody,
            durationSeconds: durationSeconds,
            words: words,
            notice: "Detailed phoneme diagnostic via Azure Speech."
        )
    }

    private static func scoreFields(of item: [String: Any]) -> [String: Any] {
        item["PronunciationAssessment"] as? [String: Any] ?? item
    }
}
