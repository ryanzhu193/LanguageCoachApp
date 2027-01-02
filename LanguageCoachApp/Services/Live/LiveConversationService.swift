import AVFoundation
import Foundation
import Observation

/// Runs one spoken conversation with a Gemini live voice model.
@MainActor
@Observable
public final class LiveConversationService {
    public enum Phase: Equatable { case idle, connecting, listening, speaking, ended, failed(String) }

    public struct Turn: Identifiable, Equatable {
        public let id: Int
        public let isLearner: Bool
        public var text: String
    }

    public private(set) var phase: Phase = .idle
    public private(set) var turns: [Turn] = []
    public private(set) var corrections: [LiveCorrection] = []
    public private(set) var endingSoon = false
    public private(set) var modelInUse: String?
    /// Something the learner can act on, while the talk goes on.
    public private(set) var hint: String?
    /// What happened and when, without the key or anything that was said.
    public private(set) var details: [String] = []
    public var isMuted = false { didSet { audio?.isMuted = isMuted } }

    /// Newest first. If a key can't use one, the next is tried. Names checked against Google's pages on 2027-01-01.
    public static let models = ["gemini-4-live", "gemini-live-1", "gemini-3.8-live"]
    public static let modelSettingKey = "gemini_live_model"

    /// The parts a test replaces.
    struct Setup {
        var key: () -> String
        var open: (String) -> any LiveSocket = { GoogleLiveSocket(key: $0) }
        var usesMicrophone = true
        /// One step of the sound check, in seconds.
        var tick = 1.0
    }

    private let parts: Setup
    private var socket: (any LiveSocket)?
    private(set) var audio: LiveAudio?
    private var runner: Task<Void, Never>?
    private var startNewTurn = true
    private var monitor: Task<Void, Never>?
    private var startedAt = Date()
    /// Something that can be heard, not just empty sound.
    private var didReceiveAudio = false
    private var isSwitching = false
    private var messagesLogged = 0
    @ObservationIgnored private var isSample = false

    public init(keychain: KeychainStore = .shared) { parts = Setup(key: { keychain.read(.geminiAPIKey) }) }

    init(parts: Setup) { self.parts = parts }

    /// Loudness right now, for the wave. Read it often: it isn't observed.
    var soundLevel: Double {
        #if DEBUG
        if isSample { return 0.6 }
        #endif
        guard let levels = audio?.levels else { return 0 }
        return phase == .speaking ? levels.voice : levels.microphone
    }

    public var isActive: Bool { [.connecting, .listening, .speaking].contains(phase) }

    public func start(_ scenario: LiveScenario) {
        guard !isActive else { return }
        turns = []
        corrections = []
        endingSoon = false
        isMuted = false
        hint = nil
        details = []
        startedAt = Date()
        didReceiveAudio = false
        isSwitching = false
        messagesLogged = 0
        phase = .connecting
        runner = Task { await run(scenario) }
    }

    public func stop() {
        guard isActive else { return }
        log("Ended by the learner")
        close()
        phase = .ended
    }

    // MARK: - Connection

    private func run(_ scenario: LiveScenario) async {
        let key = parts.key()
        guard !key.isEmpty else { return fail(.noKey) }
        if parts.usesMicrophone {
            guard await AVAudioApplication.requestRecordPermission() else { return fail(.microphoneDenied) }
        }

        let preferred = UserDefaults.standard.string(forKey: Self.modelSettingKey)?
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let candidates = preferred.isEmpty ? Self.models : [preferred]
        var lastError = LiveError.noModel
        for model in candidates {
            if Task.isCancelled { return }
            do {
                let socket = try await connect(model: model, key: key, scenario: scenario)
                guard !Task.isCancelled else { return socket.close() }
                self.socket = socket
                modelInUse = model
                log("Connected to \(model)")
                // Before the microphone starts, so background noise can't get in the way of the first line.
                try await socket.send(LiveMessages.turn(scenario.opening))
                try startAudio(on: socket)
                phase = .listening
                watchSound(opening: scenario.opening, canSwitch: model != candidates.last)
                await listen(to: socket)
                guard isSwitching, !Task.isCancelled else { return }
                log("No voice from \(model), trying the next one")
                isSwitching = false
                disconnect()
                turns = []
                startNewTurn = true
                phase = .connecting
            } catch let error as LiveError {
                lastError = error
                log("\(model): \(error.localizedDescription)")
                // Another model won't help with these. Limits and refused settings can differ between models.
                if [.badKey, .noConnection, .noMicrophone].contains(error) || self.socket != nil { break }
            } catch {
                lastError = .noConnection
                break
            }
        }
        if !Task.isCancelled { fail(lastError) }
    }

    /// Opens a socket and waits until the model says it's ready.
    private func connect(model: String, key: String, scenario: LiveScenario) async throws -> any LiveSocket {
        let socket = parts.open(key)
        let timeout = Task {
            try await Task.sleep(nanoseconds: 15_000_000_000)
            socket.close()
        }
        defer { timeout.cancel() }
        do {
            let setup = try LiveMessages.setup(model: model, instructions: scenario.instructions, voice: scenario.voice)
            try await socket.send(setup)
            while true {
                if LiveMessages.events(from: try await socket.receive()).contains(.ready) { return socket }
            }
        } catch {
            throw socket.explain(error)
        }
    }

    private func startAudio(on socket: any LiveSocket) throws {
        let audio = LiveAudio(usesMicrophone: parts.usesMicrophone)
        self.audio = audio
        do {
            try audio.start(
                onChunk: { chunk in
                    guard let message = try? LiveMessages.audio(chunk) else { return }
                    socket.post(message)
                },
                onQuiet: { [weak self] in
                    Task { @MainActor [weak self] in
                        guard let self, self.phase == .speaking else { return }
                        self.phase = .listening
                    }
                }
            )
        } catch {
            log("Sound failed: \(error.localizedDescription)")
            throw LiveError.noMicrophone
        }
    }

    /// Keeps the sound going, and says so when it isn't.
    private func watchSound(opening: String, canSwitch: Bool) {
        let tick = UInt64(parts.tick * 1_000_000_000)
        monitor = Task { [weak self] in
            var seconds = 0
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: tick)
                guard let self, !Task.isCancelled, let audio = self.audio else { return }
                seconds += 1
                audio.checkHealth()
                let status = audio.status
                self.hint = Self.hint(for: status, seconds: seconds, didReceiveAudio: self.didReceiveAudio)
                if seconds % 5 == 0 { self.log(Self.describe(status)) }
                if !self.didReceiveAudio && seconds == 6, let socket = self.socket, let message = try? LiveMessages.turn(opening) {
                    self.log("Asking for the first line again")
                    socket.post(message)
                }
                // Some models have been reported to answer with text and silent audio.
                if !self.didReceiveAudio && seconds >= 14 && canSwitch {
                    self.isSwitching = true
                    self.socket?.close()
                    return
                }
            }
        }
    }

    nonisolated static func hint(for status: LiveAudio.Status, seconds: Int, didReceiveAudio: Bool) -> String? {
        if status.volume < 0.05 { return "The volume is almost off. Turn it up with the side buttons." }
        if seconds >= 10 && !didReceiveAudio { return "Google is connected but hasn't spoken yet. Say “Hallo!” to start." }
        if seconds >= 8 && status.received > status.played + 20 { return "The voice has arrived but isn't playing. End the talk and send me the details." }
        if seconds >= 6 && status.heardChunks == 0 { return "The microphone isn't picking anything up." }
        return nil
    }

    nonisolated static func describe(_ status: LiveAudio.Status) -> String {
        var parts = [
            status.isRunning ? "sound on" : "sound off",
            status.hasEchoRemoval ? "echo removal on" : "echo removal off",
            "restarts \(status.restarts)",
            "mic \(status.microphone), chunks \(status.heardChunks), level \(String(format: "%.2f", status.level))",
            String(format: "voice received %.1f s, played %.1f s", status.received, status.played),
            "output \(status.output), volume \(Int(status.volume * 100))%"
        ]
        if let problem = status.lastProblem { parts.append(problem) }
        return parts.joined(separator: "; ")
    }

    private func log(_ text: String) {
        details.append(String(format: "%.0f s: ", Date().timeIntervalSince(startedAt)) + text)
    }

    private func listen(to socket: any LiveSocket) async {
        do {
            while !Task.isCancelled {
                let data = try await socket.receive()
                if messagesLogged < 8 {
                    messagesLogged += 1
                    log("Google sent \(LiveMessages.kinds(in: data))")
                }
                for event in LiveMessages.events(from: data) { handle(event, socket) }
            }
        } catch {
            guard isActive, !isSwitching else { return }
            // A talk that has already run keeps its transcript and corrections.
            if endingSoon {
                close()
                phase = .ended
            } else {
                fail(socket.explain(error))
            }
        }
    }

    private func handle(_ event: LiveEvent, _ socket: any LiveSocket) {
        guard isActive else { return }
        switch event {
        case .ready: break
        case .audio(let data):
            if !didReceiveAudio, data.contains(where: { $0 != 0 }) {
                log("First voice from Google")
                didReceiveAudio = true
            }
            audio?.play(data)
            phase = .speaking
        case .learnerText(let text): add(text, isLearner: true)
        case .partnerText(let text): add(text, isLearner: false)
        case .turnComplete: startNewTurn = true
        case .interrupted:
            audio?.dropQueuedSpeech()
            startNewTurn = true
            phase = .listening
        case .correction(let id, let correction):
            if !corrections.contains(where: { $0.id == correction.id }) { corrections.append(correction) }
            answer(id, LiveMessages.correctionTool, socket)
        case .otherToolCall(let id, let name): answer(id, name, socket)
        case .closingSoon:
            log("Google is about to close")
            endingSoon = true
        }
    }

    private func answer(_ id: String, _ name: String, _ socket: any LiveSocket) {
        guard let message = try? LiveMessages.toolResult(callId: id, name: name) else { return }
        socket.post(message)
    }

    private func add(_ text: String, isLearner: Bool) {
        if !startNewTurn, let last = turns.last, last.isLearner == isLearner {
            turns[turns.count - 1].text += text
        } else {
            turns.append(Turn(id: turns.count, isLearner: isLearner, text: text))
            startNewTurn = false
        }
    }

    private func fail(_ error: LiveError) {
        log("Stopped: \(error.localizedDescription)")
        close()
        phase = .failed(error.localizedDescription)
    }

    private func close() {
        disconnect()
        runner?.cancel()
        runner = nil
    }

    private func disconnect() {
        monitor?.cancel()
        monitor = nil
        if let audio { log(Self.describe(audio.status)) }
        hint = nil
        audio?.stop()
        audio = nil
        socket?.close()
        socket = nil
    }

    #if DEBUG
    /// Fills the screen for screenshots. No connection is made.
    func showSample(ended: Bool) {
        isSample = true
        turns = [
            Turn(id: 0, isLearner: false, text: "Hallo! Was möchtest du?"),
            Turn(id: 1, isLearner: true, text: "Ich möchte ein Kaffee."),
            Turn(id: 2, isLearner: false, text: "Ein Kaffee oder einen Kaffee?"),
            Turn(id: 3, isLearner: true, text: "Einen Kaffee, bitte!")
        ]
        corrections = [LiveCorrection(
            said: "Ich möchte ein Kaffee.", correct: "Ich möchte einen Kaffee.",
            reason: "Kaffee is a der word, so here it needs einen."
        )]
        phase = ended ? .ended : .speaking
    }
    #endif
}

extension CourseProgress {
    /// Sentences that went wrong in a conversation come back in the next lesson.
    mutating func bringBack(_ corrections: [LiveCorrection], in course: Course, day: Int = CourseProgress.day()) {
        for correction in corrections {
            var best: (key: String, score: Double)?
            for goal in course.goals {
                for phrase in goal.sentences {
                    let score = MistakeTestReport.alike(correction.correct, phrase.text)
                    if score >= 70, score > (best?.score ?? 0) { best = (LessonSession.key(goal.id, phrase), score) }
                }
            }
            // Only sentences already met: new ones are introduced by their own lesson.
            if let key = best?.key, sentences[key] != nil {
                sentences[key] = SentenceRecord(interval: 1, dueDay: day, lastDay: day)
            }
        }
    }
}
