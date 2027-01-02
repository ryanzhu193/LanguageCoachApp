import AVFoundation
import Foundation

/// Microphone in (16 kHz) and partner's voice out (24 kHz) at the same time. Nothing is saved to disk.
///
/// iOS stops the engine whenever the sound hardware changes, which includes echo removal switching itself on
/// just after the start. The engine then has to be started again, or the talk goes on in silence.
/// If sound still doesn't flow, `checkHealth` switches to a simpler setup without echo removal, where the
/// microphone is ignored while the partner speaks.
///
/// Call everything from the main thread.
final class LiveAudio: @unchecked Sendable {
    /// What is happening with the sound, for finding problems on a device we can't see.
    struct Status: Equatable, Sendable {
        var hasEchoRemoval = true
        var isRunning = false
        var restarts = 0
        var microphone = "not started"
        var heardChunks = 0
        /// 0 to 1.
        var level = 0.0
        var received = 0.0
        var played = 0.0
        var output = "none"
        var volume = 1.0
        var lastProblem: String?
    }

    private var engine = AVAudioEngine()
    private var player = AVAudioPlayerNode()
    private let playFormat = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: 24_000, channels: 1, interleaved: false)!
    private let sendFormat = AVAudioFormat(commonFormat: .pcmFormatInt16, sampleRate: 16_000, channels: 1, interleaved: true)!
    private let usesMicrophone: Bool
    private var observers: [NSObjectProtocol] = []
    private var isStarted = false
    private var onChunk: (@Sendable (Data) -> Void)?
    private var onQuiet: (@Sendable () -> Void)?
    private var quietChecks = 0
    private var lastCheck = (heard: 0, played: 0.0)

    /// Guards everything below, which the audio threads also touch.
    private let lock = NSLock()
    /// Speech that hasn't been played to the end yet, so a restart can pick it up again.
    private var waiting: [(id: Int, buffer: AVAudioPCMBuffer)] = []
    private var nextId = 0
    private var generation = 0
    private var muted = false
    private var state: Status
    private var voiceLevel = 0.0

    init(usesMicrophone: Bool = true, echoRemoval: Bool = true) {
        self.usesMicrophone = usesMicrophone
        state = Status(hasEchoRemoval: echoRemoval && usesMicrophone)
    }

    var isMuted: Bool {
        get { lock.withLock { muted } }
        set { lock.withLock { muted = newValue } }
    }

    /// Loudness right now, from 0 to 1. The voice is measured where it is played, so a moving wave means it's audible.
    var levels: (voice: Double, microphone: Double) {
        lock.withLock { (waiting.isEmpty ? 0 : voiceLevel, muted ? 0 : state.level) }
    }

    var status: Status {
        let session = AVAudioSession.sharedInstance()
        let output = session.currentRoute.outputs.map(\.portName).joined(separator: ", ")
        // Outside the lock, which the audio threads may be holding while the engine waits for them.
        let isRunning = engine.isRunning
        return lock.withLock {
            var copy = state
            copy.isRunning = isRunning
            copy.output = output.isEmpty ? "none" : output
            copy.volume = Double(session.outputVolume)
            return copy
        }
    }

    /// `onChunk` runs on an audio thread with about a tenth of a second of sound.
    func start(onChunk: @escaping @Sendable (Data) -> Void, onQuiet: @escaping @Sendable () -> Void) throws {
        self.onChunk = onChunk
        self.onQuiet = onQuiet
        isStarted = true
        do {
            try build()
        } catch {
            note("Start failed: \(error.localizedDescription)")
            guard status.hasEchoRemoval else { throw error }
            try rebuildWithoutEchoRemoval()
        }
    }

    func play(_ pcm24k: Data) {
        let frames = pcm24k.count / 2
        guard frames > 0, let buffer = AVAudioPCMBuffer(pcmFormat: playFormat, frameCapacity: AVAudioFrameCount(frames)),
              let channel = buffer.floatChannelData?[0] else { return }
        buffer.frameLength = AVAudioFrameCount(frames)
        pcm24k.withUnsafeBytes { raw in
            for index in 0..<frames {
                let sample = raw.loadUnaligned(fromByteOffset: index * 2, as: Int16.self)
                channel[index] = Float(Int16(littleEndian: sample)) / 32_768
            }
        }
        let id: Int = lock.withLock {
            nextId += 1
            waiting.append((nextId, buffer))
            state.received += Double(frames) / playFormat.sampleRate
            return nextId
        }
        // While the engine is down the speech just waits for the restart.
        if engine.isRunning { schedule(id, buffer) }
    }

    /// The learner started talking over the partner.
    func dropQueuedSpeech() {
        lock.withLock {
            waiting = []
            generation += 1
        }
        player.stop()
        if engine.isRunning { player.play() }
    }

    func stop() {
        isStarted = false
        onQuiet = nil
        observers.forEach(NotificationCenter.default.removeObserver)
        observers = []
        lock.withLock {
            waiting = []
            generation += 1
        }
        tearDown()
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }

    /// Call about once a second. Restarts sound that has stopped, and gives up on echo removal if that doesn't help.
    func checkHealth() {
        guard isStarted else { return }
        if !engine.isRunning {
            note("The engine had stopped")
            restart()
            return
        }
        let (heard, played, isWaiting) = lock.withLock { (state.heardChunks, state.played, !waiting.isEmpty) }
        let isStuck = (usesMicrophone && heard == lastCheck.heard) || (isWaiting && played == lastCheck.played)
        lastCheck = (heard, played)
        quietChecks = isStuck ? quietChecks + 1 : 0
        if quietChecks >= 3, status.hasEchoRemoval {
            quietChecks = 0
            note("No sound was moving")
            do { try rebuildWithoutEchoRemoval() } catch { note("Simple setup failed: \(error.localizedDescription)") }
        }
    }

    // MARK: - Setting up

    private func build() throws {
        let echoRemoval = lock.withLock { state.hasEchoRemoval }
        let session = AVAudioSession.sharedInstance()
        if usesMicrophone {
            try session.setCategory(
                .playAndRecord, mode: echoRemoval ? .voiceChat : .default, options: [.defaultToSpeaker, .allowBluetoothHFP]
            )
        } else {
            try session.setCategory(.playback)
        }
        try session.setActive(true)
        if echoRemoval { try engine.inputNode.setVoiceProcessingEnabled(true) }
        engine.attach(player)
        // Registered before the start, because echo removal can report its change straight away.
        observe()
        try connectAndStart()
    }

    /// Also used after a hardware change, when the formats may be different from before.
    private func connectAndStart() throws {
        engine.connect(player, to: engine.mainMixerNode, format: playFormat)
        player.removeTap(onBus: 0)
        player.installTap(onBus: 0, bufferSize: 1_200, format: nil) { [weak self] buffer, _ in
            let level = Self.level(of: buffer)
            self?.lock.withLock { self?.voiceLevel = level }
        }
        if usesMicrophone { try listen() }
        engine.prepare()
        try engine.start()
        player.play()
        let unplayed = lock.withLock { () -> [(id: Int, buffer: AVAudioPCMBuffer)] in
            generation += 1
            return waiting
        }
        unplayed.forEach { schedule($0.id, $0.buffer) }
    }

    private func listen() throws {
        let input = engine.inputNode
        input.removeTap(onBus: 0)
        let format = input.outputFormat(forBus: 0)
        lock.withLock { state.microphone = "\(Int(format.sampleRate)) Hz, \(format.channelCount) ch" }
        // Echo removal can report several channels; the cleaned-up voice is the first, so only that one is converted.
        guard format.sampleRate > 0, format.channelCount > 0,
              let mono = AVAudioFormat(standardFormatWithSampleRate: format.sampleRate, channels: 1),
              let converter = AVAudioConverter(from: mono, to: sendFormat) else { throw LiveError.noMicrophone }
        let sendFormat = self.sendFormat, onChunk = self.onChunk
        input.installTap(onBus: 0, bufferSize: AVAudioFrameCount(format.sampleRate / 10), format: nil) { [weak self] buffer, _ in
            guard let self, let voice = Self.firstChannel(of: buffer, format: mono),
                  let data = Self.convert(voice, with: converter, to: sendFormat) else { return }
            let isSilenced: Bool = self.lock.withLock {
                self.state.heardChunks += 1
                self.state.level = Self.level(of: voice)
                // Without echo removal the partner would hear, and interrupt, itself.
                return self.muted || (!self.state.hasEchoRemoval && !self.waiting.isEmpty)
            }
            // Silence rather than nothing, so Google still notices that the learner has finished.
            onChunk?(isSilenced ? Data(count: data.count) : data)
        }
    }

    private func schedule(_ id: Int, _ buffer: AVAudioPCMBuffer) {
        let current = lock.withLock { generation }
        let seconds = Double(buffer.frameLength) / buffer.format.sampleRate
        player.scheduleBuffer(buffer, completionCallbackType: .dataPlayedBack) { [weak self] _ in
            // Never touch the engine or player here: stopping them waits for this to return, which would freeze the app.
            DispatchQueue.main.async { self?.didPlay(id, seconds: seconds, generation: current) }
        }
    }

    private func didPlay(_ id: Int, seconds: Double, generation current: Int) {
        // When the engine stops, everything still waiting is reported as played. Keep it for the restart.
        guard engine.isRunning else { return }
        let isQuiet: Bool = lock.withLock {
            // Stopping the player also ends up here, without the speech having been heard.
            guard current == generation else { return false }
            waiting.removeAll { $0.id == id }
            state.played += seconds
            return waiting.isEmpty
        }
        if isQuiet { onQuiet?() }
    }

    private func observe() {
        observers.forEach(NotificationCenter.default.removeObserver)
        let center = NotificationCenter.default
        observers = [
            center.addObserver(forName: .AVAudioEngineConfigurationChange, object: engine, queue: .main) { [weak self] _ in
                self?.restart()
            },
            center.addObserver(forName: AVAudioSession.interruptionNotification, object: nil, queue: .main) { [weak self] message in
                // After a call or Siri. The start of the interruption needs nothing: iOS stops the sound itself.
                let type = message.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt
                if type == AVAudioSession.InterruptionType.ended.rawValue { self?.restart() }
            }
        ]
    }

    private func restart() {
        guard isStarted else { return }
        lock.withLock {
            generation += 1
            state.restarts += 1
        }
        player.stop()
        engine.stop()
        do {
            try AVAudioSession.sharedInstance().setActive(true)
            try connectAndStart()
        } catch {
            // checkHealth tries again.
            note("Restart failed: \(error.localizedDescription)")
        }
    }

    /// A new engine, because switching echo removal off leaves the old one wired to the wrong output.
    private func rebuildWithoutEchoRemoval() throws {
        lock.withLock {
            generation += 1
            state.hasEchoRemoval = false
            state.restarts += 1
        }
        tearDown()
        engine = AVAudioEngine()
        player = AVAudioPlayerNode()
        try build()
    }

    private func tearDown() {
        if usesMicrophone { engine.inputNode.removeTap(onBus: 0) }
        player.removeTap(onBus: 0)
        player.stop()
        engine.stop()
    }

    private func note(_ problem: String) { lock.withLock { state.lastProblem = problem } }

    #if DEBUG
    /// What iOS does when the sound hardware changes.
    func simulateHardwareChange() {
        engine.stop()
        NotificationCenter.default.post(name: .AVAudioEngineConfigurationChange, object: engine)
    }
    #endif

    // MARK: - Samples

    private static func firstChannel(of buffer: AVAudioPCMBuffer, format: AVAudioFormat) -> AVAudioPCMBuffer? {
        guard let source = buffer.floatChannelData?[0], buffer.frameLength > 0,
              let copy = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: buffer.frameLength),
              let target = copy.floatChannelData?[0] else { return nil }
        copy.frameLength = buffer.frameLength
        let step = buffer.stride
        for index in 0..<Int(buffer.frameLength) { target[index] = source[index * step] }
        return copy
    }

    /// Loudness from 0 (silence, -60 dB) to 1.
    private static func level(of buffer: AVAudioPCMBuffer) -> Double {
        guard let samples = buffer.floatChannelData?[0], buffer.frameLength > 0 else { return 0 }
        var sum: Float = 0
        for index in 0..<Int(buffer.frameLength) { sum += samples[index] * samples[index] }
        let decibels = 10 * log10(Double(sum) / Double(buffer.frameLength) + 1e-9)
        return min(1, max(0, (decibels + 60) / 60))
    }

    private static func convert(_ buffer: AVAudioPCMBuffer, with converter: AVAudioConverter, to format: AVAudioFormat) -> Data? {
        let capacity = AVAudioFrameCount(Double(buffer.frameLength) * format.sampleRate / buffer.format.sampleRate) + 32
        guard let output = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: capacity) else { return nil }
        var used = false
        var error: NSError?
        converter.convert(to: output, error: &error) { _, status in
            if used {
                status.pointee = .noDataNow
                return nil
            }
            used = true
            status.pointee = .haveData
            return buffer
        }
        guard error == nil, output.frameLength > 0, let samples = output.int16ChannelData?[0] else { return nil }
        return Data(bytes: samples, count: Int(output.frameLength) * 2)
    }
}

enum LiveError: LocalizedError, Equatable {
    case noKey, noMicrophone, microphoneDenied, noConnection, badKey, busy, noModel, closed(String)

    var errorDescription: String? {
        switch self {
        case .noKey: return "Add your free Gemini key in Settings to talk live."
        case .noMicrophone: return "The sound couldn't be started. Close other apps that use the microphone and try again."
        case .microphoneDenied: return "Live conversation needs the microphone. You can allow it in the Settings app, under Language Coach."
        case .noConnection: return "No connection to Google. Check your internet and try again."
        case .badKey: return "Google didn't accept the Gemini key. Check it in Settings."
        case .busy: return "The free limit for live talks seems to be used up for now. Try again later."
        case .noModel: return "None of Google's live voices is available for this key. You can enter another model name in Settings."
        case .closed(let why): return why.isEmpty ? "The conversation was cut off." : "The conversation was cut off: \(why)"
        }
    }
}
