import XCTest
@testable import LanguageCoachApp

final class LiveConversationTests: XCTestCase {
    private func object(_ data: Data) throws -> [String: Any] {
        try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
    }

    private func course() throws -> Course {
        try XCTUnwrap(Course.load(packId: "de-DE", from: Bundle(for: AppDependencies.self)))
    }

    func testSetupMessage() throws {
        let setup = try XCTUnwrap(object(LiveMessages.setup(model: "m", instructions: "Hi", voice: "Kore"))["setup"] as? [String: Any])
        XCTAssertEqual(setup["model"] as? String, "models/m")
        XCTAssertEqual((setup["generationConfig"] as? [String: Any])?["responseModalities"] as? [String], ["AUDIO"])
        XCTAssertNotNil(setup["inputAudioTranscription"])
        XCTAssertNotNil(setup["outputAudioTranscription"])
    }

    func testAudioMessage() throws {
        let input = try XCTUnwrap(object(LiveMessages.audio(Data([1, 2])))["realtimeInput"] as? [String: Any])
        XCTAssertEqual(input["audio"] as? [String: String], ["mimeType": "audio/pcm;rate=16000", "data": "AQI="])
    }

    func testReadsServerMessages() {
        func events(_ json: String) -> [LiveEvent] { LiveMessages.events(from: Data(json.utf8)) }
        XCTAssertEqual(events(#"{"setupComplete": {}}"#), [.ready])
        XCTAssertEqual(
            events(#"{"serverContent": {"outputTranscription": {"text": "Hallo"}, "modelTurn": {"parts": [{"inlineData": {"mimeType": "audio/pcm;rate=24000", "data": "AQI="}}]}, "turnComplete": true}}"#),
            [.partnerText("Hallo"), .audio(Data([1, 2])), .turnComplete]
        )
        XCTAssertEqual(events(#"{"serverContent": {"interrupted": true}}"#), [.interrupted])
        XCTAssertEqual(
            events(#"{"toolCall": {"functionCalls": [{"id": "1", "name": "note_mistake", "args": {"said": "a", "correct": "b", "reason": "c"}}]}}"#),
            [.correction(callId: "1", LiveCorrection(said: "a", correct: "b", reason: "c"))]
        )
        XCTAssertEqual(events(#"{"goAway": {"timeLeft": "10s"}}"#), [.closingSoon])
        XCTAssertEqual(events("nonsense"), [])
    }

    func testFailuresAreExplained() {
        func cause(_ reason: String, _ status: Int = 101) -> LiveError {
            LiveConversationService.classify(reason: reason, status: status, didClose: !reason.isEmpty)
        }
        XCTAssertEqual(cause("API key not valid. Please pass a valid API key."), .badKey)
        XCTAssertEqual(cause("models/x is not found for API version v1beta"), .noModel)
        XCTAssertEqual(cause("You exceeded your current quota"), .busy)
        XCTAssertEqual(cause("", 0), .noConnection)
    }

    func testMistakeTestCountsHitsAndFalseAlarms() throws {
        let scenario = LiveScenario.mistakeTest(course: try course())
        let wrong = scenario.prompts.filter { $0.corrected != nil }, right = scenario.prompts.filter { $0.corrected == nil }
        XCTAssertGreaterThanOrEqual(wrong.count, 3)
        XCTAssertGreaterThanOrEqual(right.count, 2)
        // The AI must not be told what is coming.
        for prompt in scenario.prompts { XCTAssertFalse(scenario.instructions.contains(prompt.text), prompt.text) }

        let report = MistakeTestReport(prompts: scenario.prompts, corrections: [
            LiveCorrection(said: wrong[0].text, correct: wrong[0].corrected ?? "", reason: ""),
            LiveCorrection(said: right[0].text, correct: "Etwas anderes", reason: "")
        ])
        XCTAssertEqual(report.caught, 1)
        XCTAssertEqual(report.falseAlarms, 1)
        XCTAssertEqual(report.planted, wrong.count)
    }

    func testCorrectedSentencesComeBack() throws {
        let course = try course(), phrase = course.goals[0].sentences[0], key = LessonSession.key("1.1", phrase)
        var progress = CourseProgress()
        progress.sentences[key] = SentenceRecord(interval: 12, dueDay: 50, lastDay: 10)
        progress.bringBack([LiveCorrection(said: "x", correct: phrase.text, reason: "")], in: course, day: 20)
        XCTAssertEqual(progress.sentences[key]?.dueDay, 20)
        XCTAssertEqual(progress.sentences.count, 1)
    }
}
