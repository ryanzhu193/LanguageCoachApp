import AVFoundation
import XCTest
@testable import LanguageCoachApp

/// Stands in for Google: follows the same message format, and speaks only when it has clearly been given a turn.
private final class PretendGoogle: LiveSocket, @unchecked Sendable {
    enum Behaviour { case speaks, sendsSilence, refuses }

    private let behaviour: Behaviour
    private let lock = NSLock()
    private var inbox: [Data] = []
    private var isClosed = false
    private var received: [String] = []

    init(_ behaviour: Behaviour) { self.behaviour = behaviour }

    /// How many messages of one kind the app has sent.
    func count(_ kind: String) -> Int { lock.withLock { received.filter { $0 == kind }.count } }

    private static func speech(seconds: Double, loudness: Double) -> Data {
        var data = Data()
        for index in 0..<Int(seconds * 24_000) {
            withUnsafeBytes(of: Int16(loudness * sin(Double(index) * 0.1)).littleEndian) { data.append(contentsOf: $0) }
        }
        return data
    }

    /// Half a second of sound.
    func say(_ text: String, loudness: Double = 1_500) {
        push(["outputTranscription": ["text": text]])
        for _ in 0..<5 {
            let sound = Self.speech(seconds: 0.1, loudness: loudness).base64EncodedString()
            push(["modelTurn": ["parts": [["inlineData": ["mimeType": "audio/pcm;rate=24000", "data": sound]]]]])
        }
        push(["turnComplete": true])
    }

    func push(_ content: [String: Any]) { deliver(["serverContent": content]) }

    func deliver(_ message: [String: Any]) {
        guard let data = try? JSONSerialization.data(withJSONObject: message) else { return XCTFail("Bad test message") }
        lock.withLock { inbox.append(data) }
    }

    func send(_ message: Data) async throws { post(message) }

    func post(_ message: Data) {
        let root = (try? JSONSerialization.jsonObject(with: message) as? [String: Any]) ?? [:]
        lock.withLock { received.append(contentsOf: root.keys) }
        if root["setup"] != nil {
            if behaviour == .refuses { close() } else { deliver(["setupComplete": [String: Any]()]) }
        }
        if let content = root["clientContent"] as? [String: Any], content["turnComplete"] as? Bool == true {
            say("Hallo! Wie geht's?", loudness: behaviour == .speaks ? 1_500 : 0)
        }
    }

    private func takeNext() -> (message: Data?, isClosed: Bool) {
        lock.withLock { (inbox.isEmpty ? nil : inbox.removeFirst(), isClosed) }
    }

    func receive() async throws -> Data {
        while true {
            let next = takeNext()
            if let message = next.message { return message }
            if next.isClosed { throw URLError(.networkConnectionLost) }
            try await Task.sleep(nanoseconds: 10_000_000)
        }
    }

    func close() { lock.withLock { isClosed = true } }

    func explain(_ error: Error) -> LiveError { behaviour == .refuses ? .noModel : .closed("") }
}

/// Whole talks through the app's own code and the simulator's real sound output.
@MainActor
final class LiveTalkTests: XCTestCase {
    private func talk(_ lines: [PretendGoogle], usesMicrophone: Bool = false) -> LiveConversationService {
        var waiting = lines
        return LiveConversationService(parts: .init(
            key: { "made-up" }, open: { _ in waiting.removeFirst() }, usesMicrophone: usesMicrophone, tick: 0.25
        ))
    }

    private func scenario() throws -> LiveScenario {
        .mistakeTest(course: try XCTUnwrap(Course.load(packId: "de-DE", from: Bundle(for: AppDependencies.self))))
    }

    private struct NeverHappened: Error, CustomStringConvertible { let description: String }

    private func wait(for what: String, in live: LiveConversationService, until isDone: () -> Bool) async throws {
        let deadline = Date().addingTimeInterval(40)
        while !isDone() {
            guard Date() < deadline else {
                let sound = live.audio.map { LiveConversationService.describe($0.status) } ?? "no sound"
                throw NeverHappened(description: "\(what). \(live.phase). \(sound). \(live.details.joined(separator: " | "))")
            }
            try await Task.sleep(nanoseconds: 50_000_000)
        }
    }

    private func played(_ live: LiveConversationService) -> Double { live.audio?.status.played ?? 0 }

    func testWholeTalkIsHeard() async throws {
        let google = PretendGoogle(.speaks), live = talk([google])
        defer { live.stop() }
        live.start(try scenario())
        try await wait(for: "the partner speaks first", in: live) { played(live) > 0.45 }
        try await wait(for: "back to listening", in: live) { live.phase == .listening }
        XCTAssertEqual(live.turns.map(\.text), ["Hallo! Wie geht's?"])

        google.push(["inputTranscription": ["text": "Ich bin Hunger."]])
        let mistake: [String: Any] = [
            "id": "7", "name": LiveMessages.correctionTool,
            "args": ["said": "Ich bin Hunger.", "correct": "Ich habe Hunger.", "reason": "haben"]
        ]
        google.deliver(["toolCall": ["functionCalls": [mistake]]])
        google.say("Du hast Hunger?")
        try await wait(for: "the answer is heard", in: live) { played(live) > 0.95 }
        XCTAssertEqual(live.turns.map(\.isLearner), [false, true, false])
        XCTAssertEqual(live.corrections.map(\.correct), ["Ich habe Hunger."])
        XCTAssertEqual(google.count("toolResponse"), 1, "the noted mistake is confirmed")

        live.stop()
        XCTAssertEqual(live.phase, .ended)
        let report = live.details.joined()
        XCTAssertFalse(report.contains("Hunger") || report.contains("made-up"), "the problem report stays private")
    }

    func testTalkSurvivesTheSoundStopping() async throws {
        let google = PretendGoogle(.speaks), live = talk([google])
        defer { live.stop() }
        live.start(try scenario())
        try await wait(for: "sound starts", in: live) { live.audio?.status.isRunning == true }
        for _ in 0..<3 {
            live.audio?.simulateHardwareChange()
            try await Task.sleep(nanoseconds: 200_000_000)
        }
        try await wait(for: "the greeting is still heard", in: live) { played(live) > 0.45 }
        google.say("Bis morgen!")
        try await wait(for: "and the next line", in: live) { played(live) > 0.95 }
    }

    func testSilentModelIsReplaced() async throws {
        let live = talk([PretendGoogle(.sendsSilence), PretendGoogle(.speaks)])
        defer { live.stop() }
        live.start(try scenario())
        try await wait(for: "the second model is heard", in: live) {
            live.modelInUse == LiveConversationService.models[1] && played(live) > 0.45
        }
        XCTAssertEqual(live.turns.count, 1, "the silent attempt leaves nothing behind")
    }

    func testRefusedModelIsSkipped() async throws {
        let live = talk([PretendGoogle(.refuses), PretendGoogle(.speaks)])
        defer { live.stop() }
        live.start(try scenario())
        try await wait(for: "the second model is heard", in: live) { played(live) > 0.45 }
        XCTAssertEqual(live.modelInUse, LiveConversationService.models[1])
    }

    func testInterruptingStopsTheVoice() async throws {
        let google = PretendGoogle(.speaks), live = talk([google])
        defer { live.stop() }
        live.start(try scenario())
        try await wait(for: "the greeting ends", in: live) { played(live) > 0.45 && live.phase == .listening }
        for _ in 0..<10 { google.say("Und dann") }
        try await wait(for: "a long answer starts", in: live) { live.phase == .speaking }
        google.push(["interrupted": true])
        try await wait(for: "quiet again", in: live) { live.phase == .listening }
        let before = played(live)
        XCTAssertLessThan(before, 5, "what was queued is dropped")
        google.say("Ja?")
        try await wait(for: "the next line is heard", in: live) { played(live) > before + 0.45 }
    }

    /// Microphone, echo removal and playback together, as far as a simulator has them.
    func testMicrophoneIsSentWhileThePartnerIsHeard() async throws {
        try XCTSkipUnless(AVAudioApplication.shared.recordPermission == .granted, "no microphone permission here")
        let google = PretendGoogle(.speaks), live = talk([google], usesMicrophone: true)
        defer { live.stop() }
        live.start(try scenario())
        try await wait(for: "the partner is heard", in: live) { played(live) > 0.45 }
        try await wait(for: "microphone sound is sent", in: live) { google.count("realtimeInput") > 10 }
        live.stop()
        print("MIC CHECK:", live.details.joined(separator: " | "))
    }
}

/// Reaches Google itself with a made-up key, which shows that the address, connection and message format are right.
final class GoogleConnectionTests: XCTestCase {
    func testGoogleReadsOurMessagesAndRefusesTheMadeUpKey() async throws {
        let messages = [
            try LiveMessages.setup(model: "gemini-live-1", instructions: "Hi", voice: "Aoede"),
            try LiveMessages.turn("Hi"), try LiveMessages.audio(Data([0, 0])), try LiveMessages.toolResult(callId: "1", name: "x")
        ]
        for message in messages {
            let socket = GoogleLiveSocket(key: "not-a-real-key")
            do {
                try await socket.send(message)
                _ = try await socket.receive()
                XCTFail("Google accepted a made-up key")
            } catch {
                let cause = socket.explain(error)
                try XCTSkipIf(cause == .noConnection, "no internet here")
                // A message Google can't read is refused as such, before the key is looked at.
                XCTAssertEqual(cause, .badKey)
            }
        }
    }
}
