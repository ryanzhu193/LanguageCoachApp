import Foundation

/// Tier 3 (Targeted Fix-It Coach): Gemini API free-tier text coach.
/// Returns concise structured output: observedIssue, physicalAdjustment, minimalPair.
public final class GeminiCoachProvider: CoachProvider, @unchecked Sendable {
    public let providerName = "Gemini Free-Tier Coach"

    private let keychain: KeychainStore
    private let session: URLSession
    private let modelProvider: @Sendable () -> String

    public init(
        keychain: KeychainStore = .shared,
        session: URLSession = .shared,
        modelProvider: @escaping @Sendable () -> String = {
            UserDefaults.standard.string(forKey: "gemini_model_name") ?? "gemini-2.5-flash"
        }
    ) {
        self.keychain = keychain
        self.session = session
        self.modelProvider = modelProvider
    }

    public var isConfigured: Bool {
        !keychain.read(.geminiAPIKey).isEmpty
    }

    public func coach(request: CoachRequest) async throws -> CoachFeedback {
        let apiKey = keychain.read(.geminiAPIKey)
        guard !apiKey.isEmpty else {
            throw CoachProviderError.notConfigured(
                "Gemini API key is not set. Add it in Settings to enable Tier 3 Fix-It coaching."
            )
        }

        let model = modelProvider().trimmingCharacters(in: .whitespacesAndNewlines)
        let safeModel = model.isEmpty ? "gemini-2.5-flash" : model

        guard let url = URL(string: "https://generativelanguage.googleapis.com/v1beta/models/\(safeModel):generateContent") else {
            throw CoachProviderError.notConfigured("Invalid Gemini model name '\(safeModel)'.")
        }

        let targetsList = request.weakTargets.prefix(4).map { target in
            if let phoneme = target.phoneme {
                return "- word '\(target.word)', phoneme /\(phoneme)/ scored \(Int(target.score))/100"
            }
            return "- word '\(target.word)' scored \(Int(target.score))/100"
        }.joined(separator: "\n")

        let userPrompt = """
        Reference phrase: "\(request.referenceText)"
        Recognized speech: "\(request.recognizedText)"
        Threshold: \(Int(request.threshold))/100
        Flagged items below threshold:
        \(targetsList)

        Return ONLY a JSON object with exactly these three concise string fields:
        - "observedIssue": 1 short sentence describing what likely went wrong.
        - "physicalAdjustment": 1-2 short sentences on exact tongue, lip, airflow, or tone contour adjustment.
        - "minimalPair": one helpful minimal pair formatted like "word A vs. word B (contrast)".
        """

        let payload: [String: Any] = [
            "systemInstruction": [
                "parts": [["text": request.systemPrompt]]
            ],
            "contents": [
                [
                    "role": "user",
                    "parts": [["text": userPrompt]]
                ]
            ],
            "generationConfig": [
                "temperature": 0.2,
                "maxOutputTokens": 260,
                "responseMimeType": "application/json",
                "responseSchema": [
                    "type": "OBJECT",
                    "required": ["observedIssue", "physicalAdjustment", "minimalPair"],
                    "properties": [
                        "observedIssue": ["type": "STRING"],
                        "physicalAdjustment": ["type": "STRING"],
                        "minimalPair": ["type": "STRING"]
                    ]
                ]
            ]
        ]

        var urlRequest = URLRequest(url: url)
        urlRequest.httpMethod = "POST"
        urlRequest.timeoutInterval = 20
        urlRequest.setValue("application/json", forHTTPHeaderField: "Content-Type")
        urlRequest.setValue(apiKey, forHTTPHeaderField: "x-goog-api-key")
        urlRequest.httpBody = try JSONSerialization.data(withJSONObject: payload)

        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await session.data(for: urlRequest)
        } catch {
            throw CoachProviderError.networkFailure("Gemini request failed: \(error.localizedDescription)")
        }

        guard let http = response as? HTTPURLResponse else {
            throw CoachProviderError.networkFailure("Unexpected non-HTTP response from Gemini.")
        }

        switch http.statusCode {
        case 200...299:
            break
        case 429:
            throw CoachProviderError.quotaExceeded("Gemini free-tier rate limit reached (HTTP 429). Try again shortly.")
        default:
            let message = String(data: data, encoding: .utf8) ?? "HTTP \(http.statusCode)"
            throw CoachProviderError.networkFailure("Gemini API error (\(http.statusCode)): \(message.prefix(160))")
        }

        return try parseGeminiFeedback(data: data)
    }

    public func parseGeminiFeedback(data: Data) throws -> CoachFeedback {
        guard let root = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let candidates = root["candidates"] as? [[String: Any]],
              let content = candidates.first?["content"] as? [String: Any],
              let parts = content["parts"] as? [[String: Any]],
              let rawText = parts.first?["text"] as? String else {
            throw CoachProviderError.decodingFailure("Gemini returned an unexpected response structure.")
        }

        let cleaned = stripCodeFences(rawText)
        guard let jsonData = cleaned.data(using: .utf8) else {
            throw CoachProviderError.decodingFailure("Could not decode Gemini text as UTF-8.")
        }

        do {
            return try JSONDecoder().decode(CoachFeedback.self, from: jsonData)
        } catch {
            throw CoachProviderError.decodingFailure("Gemini JSON did not match expected schema.")
        }
    }

    private func stripCodeFences(_ text: String) -> String {
        var result = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if result.hasPrefix("```") {
            if let firstNewline = result.firstIndex(of: "\n") {
                result = String(result[result.index(after: firstNewline)...])
            }
            if result.hasSuffix("```") {
                result = String(result.dropLast(3))
            }
        }
        return result.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
