import Foundation

/// A mistake the conversation partner noticed while talking.
public struct LiveCorrection: Codable, Equatable, Identifiable, Sendable {
    public var id: String { "\(said)|\(correct)" }
    public let said: String
    public let correct: String
    public let reason: String
}

/// What the server told us, reduced to what the app uses.
public enum LiveEvent: Equatable, Sendable {
    case ready
    case audio(Data)
    case learnerText(String)
    case partnerText(String)
    case turnComplete
    case interrupted
    case correction(callId: String, LiveCorrection)
    case otherToolCall(callId: String, name: String)
    case closingSoon
}

/// Builds and reads the JSON messages of Google's Live API (BidiGenerateContent, v1beta).
public enum LiveMessages {
    static let correctionTool = "note_mistake"

    public static func setup(model: String, instructions: String, voice: String) throws -> Data {
        func field(_ description: String) -> [String: Any] { ["type": "STRING", "description": description] }
        let parameters: [String: Any] = [
            "type": "OBJECT",
            "required": ["said", "correct", "reason"],
            "properties": [
                "said": field("The learner's exact words, with the mistake."),
                "correct": field("The same sentence said correctly."),
                "reason": field("Why, in one short plain English sentence.")
            ]
        ]
        let noteMistake: [String: Any] = [
            "name": correctionTool,
            "description": "Silently record a language mistake the learner just made. Call it once for each mistake, then keep talking.",
            "parameters": parameters
        ]
        let generation: [String: Any] = [
            "responseModalities": ["AUDIO"],
            "speechConfig": ["voiceConfig": ["prebuiltVoiceConfig": ["voiceName": voice]]]
        ]
        let setup: [String: Any] = [
            "model": "models/\(model)",
            "generationConfig": generation,
            "systemInstruction": ["parts": [["text": instructions]]],
            "inputAudioTranscription": [String: Any](),
            "outputAudioTranscription": [String: Any](),
            // Learners pause mid-sentence, so wait longer than usual before answering.
            "realtimeInputConfig": ["automaticActivityDetection": ["silenceDurationMs": 1200]],
            "tools": [["functionDeclarations": [noteMistake]]]
        ]
        return try encode(["setup": setup])
    }

    public static func audio(_ pcm16k: Data) throws -> Data {
        try encode(["realtimeInput": ["audio": ["mimeType": "audio/pcm;rate=16000", "data": pcm16k.base64EncodedString()]]])
    }

    public static func text(_ text: String) throws -> Data {
        try encode(["realtimeInput": ["text": text]])
    }

    public static func audioEnded() throws -> Data {
        try encode(["realtimeInput": ["audioStreamEnd": true]])
    }

    public static func toolResult(callId: String, name: String) throws -> Data {
        let response: [String: Any] = ["id": callId, "name": name, "response": ["result": "noted"]]
        return try encode(["toolResponse": ["functionResponses": [response]]])
    }

    /// One server message can carry several things at once.
    public static func events(from data: Data) -> [LiveEvent] {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return [] }
        var events: [LiveEvent] = []
        if root["setupComplete"] != nil { events.append(.ready) }
        if let content = root["serverContent"] as? [String: Any] {
            if content["interrupted"] as? Bool == true { events.append(.interrupted) }
            if let text = transcript(content["inputTranscription"]) { events.append(.learnerText(text)) }
            if let text = transcript(content["outputTranscription"]) { events.append(.partnerText(text)) }
            let parts = (content["modelTurn"] as? [String: Any])?["parts"] as? [[String: Any]] ?? []
            for part in parts {
                if let inline = part["inlineData"] as? [String: Any], let base64 = inline["data"] as? String,
                   let audio = Data(base64Encoded: base64) {
                    events.append(.audio(audio))
                }
            }
            if content["turnComplete"] as? Bool == true { events.append(.turnComplete) }
        }
        let calls = (root["toolCall"] as? [String: Any])?["functionCalls"] as? [[String: Any]] ?? []
        for call in calls {
            guard let id = call["id"] as? String, let name = call["name"] as? String else { continue }
            if name == correctionTool, let arguments = call["args"] as? [String: Any],
               let said = arguments["said"] as? String, let correct = arguments["correct"] as? String {
                let reason = arguments["reason"] as? String ?? ""
                events.append(.correction(callId: id, LiveCorrection(said: said, correct: correct, reason: reason)))
            } else {
                events.append(.otherToolCall(callId: id, name: name))
            }
        }
        if root["goAway"] != nil { events.append(.closingSoon) }
        return events
    }

    private static func transcript(_ value: Any?) -> String? {
        guard let text = (value as? [String: Any])?["text"] as? String, !text.isEmpty else { return nil }
        return text
    }

    private static func encode(_ object: [String: Any]) throws -> Data {
        try JSONSerialization.data(withJSONObject: object)
    }
}
