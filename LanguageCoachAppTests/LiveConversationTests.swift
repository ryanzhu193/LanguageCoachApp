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

    /// The partner only speaks first if this is marked as a finished turn.
    func testOpeningIsAFinishedTurn() throws {
        let content = try XCTUnwrap(object(LiveMessages.turn("Start"))["clientContent"] as? [String: Any])
        XCTAssertEqual(content["turnComplete"] as? Bool, true)
        XCTAssertEqual((content["turns"] as? [[String: Any]])?.first?["role"] as? String, "user")
    }

    func testProblemReportLeavesOutWhatWasSaid() {
        let message = Data(#"{"serverContent": {"outputTranscription": {"text": "Geheim"}, "turnComplete": true}}"#.utf8)
        XCTAssertEqual(LiveMessages.kinds(in: message), "serverContent(outputTranscription+turnComplete)")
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

    // MARK: - Sound

    /// Half a second of a quiet tone, as Google would send it.
    private var speech: Data {
        var data = Data()
        for index in 0..<12_000 {
            withUnsafeBytes(of: Int16(1_000 * sin(Double(index) * 0.1)).littleEndian) { data.append(contentsOf: $0) }
        }
        return data
    }

    /// iOS stops the engine when echo removal switches on. The voice used to be thrown away from then on.
    @MainActor
    func testVoiceContinuesAfterTheHardwareChanges() throws {
        let audio = LiveAudio(usesMicrophone: false)
        try audio.start(onChunk: { _ in }, onQuiet: {})
        defer { audio.stop() }
        audio.play(speech)
        audio.simulateHardwareChange()
        audio.play(speech)
        XCTAssertEqual(audio.status.played, 0, accuracy: 0.3, "speech cut off by the change is not counted as heard")

        let deadline = Date().addingTimeInterval(30)
        while audio.status.played < 0.99, Date() < deadline { RunLoop.main.run(until: Date().addingTimeInterval(0.1)) }
        XCTAssertTrue(audio.status.isRunning)
        XCTAssertGreaterThanOrEqual(audio.status.restarts, 1)
        XCTAssertEqual(audio.status.received, 1, accuracy: 0.01)
        XCTAssertEqual(audio.status.played, 1, accuracy: 0.01)
    }

    func testHintsNameTheProblem() {
        func hint(_ change: (inout LiveAudio.Status) -> Void, heard: Bool = true) -> String? {
            var status = LiveAudio.Status()
            status.heardChunks = 100
            change(&status)
            return LiveConversationService.hint(for: status, seconds: 12, didReceiveAudio: heard)
        }
        XCTAssertNil(hint { _ in })
        XCTAssertEqual(hint { $0.volume = 0 }?.contains("volume"), true)
        XCTAssertEqual(hint { $0.heardChunks = 0 }?.contains("microphone"), true)
        XCTAssertEqual(hint({ _ in }, heard: false)?.contains("Google"), true)
    }
}
