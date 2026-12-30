import Foundation

/// Pure-Swift RIFF/WAVE helper for validating and building 16kHz, 16-bit mono PCM WAV data.
/// Kept free of AVFoundation so it can be unit-tested on any platform.
public enum WAVEncoder {
    public static let requiredSampleRate: UInt32 = 16_000
    public static let requiredChannels: UInt16 = 1
    public static let requiredBitsPerSample: UInt16 = 16
    public static let maxDurationSeconds: Double = 30.0

    /// Wraps raw signed 16-bit little-endian mono PCM samples in a valid 44-byte RIFF/WAVE header.
    public static func makeWAVData(
        pcmSamples: Data,
        sampleRate: UInt32 = requiredSampleRate,
        channels: UInt16 = requiredChannels,
        bitsPerSample: UInt16 = requiredBitsPerSample
    ) -> Data {
        let byteRate = sampleRate * UInt32(channels) * UInt32(bitsPerSample / 8)
        let blockAlign = channels * (bitsPerSample / 8)
        let dataSize = UInt32(pcmSamples.count)
        let riffChunkSize = 36 + dataSize

        var header = Data(capacity: 44 + pcmSamples.count)
        header.append(contentsOf: Array("RIFF".utf8))
        header.appendLE(riffChunkSize)
        header.append(contentsOf: Array("WAVE".utf8))
        header.append(contentsOf: Array("fmt ".utf8))
        header.appendLE(UInt32(16)) // PCM subchunk size
        header.appendLE(UInt16(1))  // AudioFormat = 1 (PCM)
        header.appendLE(channels)
        header.appendLE(sampleRate)
        header.appendLE(byteRate)
        header.appendLE(blockAlign)
        header.appendLE(bitsPerSample)
        header.append(contentsOf: Array("data".utf8))
        header.appendLE(dataSize)
        header.append(pcmSamples)
        return header
    }

    /// Lightly validates that WAV bytes look like 16kHz, 16-bit mono PCM RIFF/WAVE.
    public static func validateAzureShortAudioWAV(_ data: Data) -> Result<Double, PronunciationEngineError> {
        guard data.count >= 44 else {
            return .failure(.invalidAudio("WAV file is too short to contain a valid header."))
        }

        let riff = String(decoding: data[0..<4], as: UTF8.self)
        let wave = String(decoding: data[8..<12], as: UTF8.self)
        guard riff == "RIFF", wave == "WAVE" else {
            return .failure(.invalidAudio("Audio must be a RIFF/WAVE PCM file."))
        }

        let audioFormat = data.readUInt16LE(at: 20)
        let channels = data.readUInt16LE(at: 22)
        let sampleRate = data.readUInt32LE(at: 24)
        let bitsPerSample = data.readUInt16LE(at: 34)

        guard audioFormat == 1,
              channels == requiredChannels,
              sampleRate == requiredSampleRate,
              bitsPerSample == requiredBitsPerSample else {
            return .failure(.invalidAudio("Azure Speech requires 16kHz, 16-bit mono PCM WAV audio."))
        }

        // Locate the "data" subchunk (handles optional extra chunks before "data").
        var offset = 12
        var dataSize: UInt32?
        while offset + 8 <= data.count {
            let chunkId = String(decoding: data[offset..<(offset + 4)], as: UTF8.self)
            let chunkSize = data.readUInt32LE(at: offset + 4)
            if chunkId == "data" {
                dataSize = chunkSize
                break
            }
            offset += 8 + Int(chunkSize)
        }

        let bytes = Double(dataSize ?? UInt32(max(0, data.count - 44)))
        let bytesPerSecond = Double(sampleRate) * Double(channels) * Double(bitsPerSample / 8)
        let duration = bytesPerSecond > 0 ? bytes / bytesPerSecond : 0

        if duration > maxDurationSeconds {
            return .failure(.audioTooLong(maxSeconds: maxDurationSeconds, actualSeconds: duration))
        }
        return .success(duration)
    }
}

private extension Data {
    mutating func appendLE(_ value: UInt16) {
        var le = value.littleEndian
        Swift.withUnsafeBytes(of: &le) { append(contentsOf: $0) }
    }

    mutating func appendLE(_ value: UInt32) {
        var le = value.littleEndian
        Swift.withUnsafeBytes(of: &le) { append(contentsOf: $0) }
    }

    func readUInt16LE(at offset: Int) -> UInt16 {
        guard offset + 2 <= count else { return 0 }
        return subdata(in: offset..<(offset + 2)).withUnsafeBytes {
            $0.load(as: UInt16.self).littleEndian
        }
    }

    func readUInt32LE(at offset: Int) -> UInt32 {
        guard offset + 4 <= count else { return 0 }
        return subdata(in: offset..<(offset + 4)).withUnsafeBytes {
            $0.load(as: UInt32.self).littleEndian
        }
    }
}
