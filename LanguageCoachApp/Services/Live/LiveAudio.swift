import AVFoundation
import Foundation

/// Microphone in (16 kHz) and partner's voice out (24 kHz) at the same time, with echo removal so the
/// partner doesn't hear itself. Nothing is saved to disk.
final class LiveAudio: @unchecked Sendable {
    private let engine = AVAudioEngine()
    private let player = AVAudioPlayerNode()
    private let playFormat = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: 24_000, channels: 1, interleaved: false)!
    private let sendFormat = AVAudioFormat(commonFormat: .pcmFormatInt16, sampleRate: 16_000, channels: 1, interleaved: true)!
    private let lock = NSLock()
    private var queued = 0
    private var muted = false
    private var onQuiet: (@Sendable () -> Void)?

    var isMuted: Bool {
        get { lock.withLock { muted } }
        set { lock.withLock { muted = newValue } }
    }

    /// `onChunk` runs on an audio thread with about a tenth of a second of sound.
    func start(onChunk: @escaping @Sendable (Data) -> Void, onQuiet: @escaping @Sendable () -> Void) throws {
        let session = AVAudioSession.sharedInstance()
        try session.setCategory(.playAndRecord, mode: .voiceChat, options: [.defaultToSpeaker, .allowBluetoothHFP])
        try session.setActive(true)

        lock.withLock { self.onQuiet = onQuiet }
        let input = engine.inputNode
        try input.setVoiceProcessingEnabled(true)
        engine.attach(player)
        engine.connect(player, to: engine.mainMixerNode, format: playFormat)

        let micFormat = input.outputFormat(forBus: 0)
        guard micFormat.sampleRate > 0, let converter = AVAudioConverter(from: micFormat, to: sendFormat) else {
            throw LiveError.noMicrophone
        }
        // Echo removal can report several channels; the cleaned-up voice is the first.
        if micFormat.channelCount > 1 { converter.channelMap = [0] }
        let sendFormat = self.sendFormat
        input.installTap(onBus: 0, bufferSize: AVAudioFrameCount(micFormat.sampleRate / 10), format: micFormat) { [weak self] buffer, _ in
            guard let self, !self.isMuted,
                  let data = Self.convert(buffer, with: converter, to: sendFormat) else { return }
            onChunk(data)
        }
        engine.prepare()
        try engine.start()
        player.play()
    }

    func play(_ pcm24k: Data) {
        let frames = pcm24k.count / 2
        guard frames > 0, engine.isRunning,
              let buffer = AVAudioPCMBuffer(pcmFormat: playFormat, frameCapacity: AVAudioFrameCount(frames)),
              let channel = buffer.floatChannelData?[0] else { return }
        buffer.frameLength = AVAudioFrameCount(frames)
        pcm24k.withUnsafeBytes { raw in
            for index in 0..<frames {
                let sample = raw.loadUnaligned(fromByteOffset: index * 2, as: Int16.self)
                channel[index] = Float(Int16(littleEndian: sample)) / 32_768
            }
        }
        lock.withLock { queued += 1 }
        player.scheduleBuffer(buffer, completionCallbackType: .dataPlayedBack) { [weak self] _ in
            guard let self else { return }
            let callback: (@Sendable () -> Void)? = self.lock.withLock {
                self.queued = max(0, self.queued - 1)
                return self.queued == 0 ? self.onQuiet : nil
            }
            callback?()
        }
    }

    /// The learner started talking over the partner.
    func dropQueuedSpeech() {
        player.stop()
        if engine.isRunning { player.play() }
    }

    func stop() {
        lock.withLock { onQuiet = nil }
        engine.inputNode.removeTap(onBus: 0)
        player.stop()
        engine.stop()
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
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
        case .noMicrophone: return "The microphone isn't available right now."
        case .microphoneDenied: return "Live conversation needs the microphone. You can allow it in the Settings app, under Language Coach."
        case .noConnection: return "No connection to Google. Check your internet and try again."
        case .badKey: return "Google didn't accept the Gemini key. Check it in Settings."
        case .busy: return "The free limit for live talks seems to be used up for now. Try again later."
        case .noModel: return "None of Google's live voices is available for this key. You can enter another model name in Settings."
        case .closed(let why): return why.isEmpty ? "The conversation was cut off." : "The conversation was cut off: \(why)"
        }
    }
}
