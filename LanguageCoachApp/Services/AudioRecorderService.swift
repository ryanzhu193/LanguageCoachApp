import AVFoundation
import Foundation
import Observation

/// Records 16kHz, 16-bit mono PCM WAV audio capped at 30 seconds for Azure Short Audio compatibility.
@MainActor
@Observable
public final class AudioRecorderService: NSObject, AVAudioRecorderDelegate {
    public private(set) var isRecording = false
    public private(set) var elapsedSeconds: Double = 0
    public private(set) var lastRecordingURL: URL?
    public private(set) var lastDurationSeconds: Double = 0
    public private(set) var lastError: String?

    public let maxDurationSeconds: Double = WAVEncoder.maxDurationSeconds

    private var recorder: AVAudioRecorder?
    private var timer: Timer?
    private var startedAt: Date?

    public func requestPermission() async -> Bool {
        if #available(iOS 17.0, *) {
            return await AVAudioApplication.requestRecordPermission()
        } else {
            return await withCheckedContinuation { continuation in
                AVAudioSession.sharedInstance().requestRecordPermission { granted in
                    continuation.resume(returning: granted)
                }
            }
        }
    }

    public func startRecording() async {
        lastError = nil
        #if DEBUG
        if PreviewSupport.isOn {
            if let sample = await PreviewSupport.sampleRecording() {
                lastRecordingURL = sample.url
                lastDurationSeconds = sample.seconds
            } else {
                lastError = "The simulator has no voice for the sample recording."
            }
            return
        }
        #endif
        let granted = await requestPermission()
        guard granted else {
            lastError = "Microphone permission is required for speaking drills."
            return
        }

        do {
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.playAndRecord, mode: .measurement, options: [.defaultToSpeaker, .allowBluetoothHFP])
            try session.setActive(true)

            let fileURL = FileManager.default.temporaryDirectory
                .appendingPathComponent("coach_recording_\(UUID().uuidString).wav")

            let settings: [String: Any] = [
                AVFormatIDKey: Int(kAudioFormatLinearPCM),
                AVSampleRateKey: 16_000.0,
                AVNumberOfChannelsKey: 1,
                AVLinearPCMBitDepthKey: 16,
                AVLinearPCMIsBigEndianKey: false,
                AVLinearPCMIsFloatKey: false,
                AVEncoderAudioQualityKey: AVAudioQuality.high.rawValue
            ]

            let newRecorder = try AVAudioRecorder(url: fileURL, settings: settings)
            newRecorder.delegate = self
            newRecorder.isMeteringEnabled = false

            guard newRecorder.record(forDuration: maxDurationSeconds) else {
                lastError = "Could not start audio recording."
                return
            }

            recorder = newRecorder
            lastRecordingURL = fileURL
            isRecording = true
            startedAt = Date()
            elapsedSeconds = 0

            timer?.invalidate()
            timer = Timer.scheduledTimer(withTimeInterval: 0.1, repeats: true) { [weak self] _ in
                Task { @MainActor [weak self] in
                    guard let self, let startedAt = self.startedAt, self.isRecording else { return }
                    self.elapsedSeconds = min(self.maxDurationSeconds, Date().timeIntervalSince(startedAt))
                }
            }
        } catch {
            lastError = "Audio setup failed: \(error.localizedDescription)"
            isRecording = false
        }
    }

    public func stopRecording() {
        guard isRecording else { return }
        if let startedAt {
            lastDurationSeconds = min(maxDurationSeconds, max(0.1, Date().timeIntervalSince(startedAt)))
        }
        recorder?.stop()
        finishSession()
    }

    public func clearRecording() {
        if let url = lastRecordingURL {
            try? FileManager.default.removeItem(at: url)
        }
        lastRecordingURL = nil
        lastDurationSeconds = 0
        elapsedSeconds = 0
    }

    nonisolated public func audioRecorderDidFinishRecording(_ recorder: AVAudioRecorder, successfully flag: Bool) {
        Task { @MainActor [weak self] in
            guard let self else { return }
            if self.isRecording {
                if let startedAt = self.startedAt {
                    self.lastDurationSeconds = min(self.maxDurationSeconds, max(0.1, Date().timeIntervalSince(startedAt)))
                }
                self.finishSession()
            }
            if !flag {
                self.lastError = "Recording ended unexpectedly."
            }
        }
    }

    private func finishSession() {
        timer?.invalidate()
        timer = nil
        isRecording = false
        startedAt = nil
        recorder = nil
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }
}
