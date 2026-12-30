import XCTest
@testable import LanguageCoachApp

final class WAVEncoderTests: XCTestCase {
    func testValid16kMonoPCMPassesValidation() {
        let oneSecondBytes = Data(repeating: 0, count: 16_000 * 2)
        let wav = WAVEncoder.makeWAVData(pcmSamples: oneSecondBytes)

        switch WAVEncoder.validateAzureShortAudioWAV(wav) {
        case .success(let duration):
            XCTAssertEqual(duration, 1.0, accuracy: 0.01)
        case .failure(let error):
            XCTFail("Expected valid WAV, got error: \(error)")
        }
    }

    func testRejectsAudioOver30Seconds() {
        let thirtyOneSeconds = Data(repeating: 0, count: 16_000 * 2 * 31)
        let wav = WAVEncoder.makeWAVData(pcmSamples: thirtyOneSeconds)

        if case .failure(.audioTooLong(let maxSeconds, _)) = WAVEncoder.validateAzureShortAudioWAV(wav) {
            XCTAssertEqual(maxSeconds, 30.0)
        } else {
            XCTFail("Expected audioTooLong error")
        }
    }
}
