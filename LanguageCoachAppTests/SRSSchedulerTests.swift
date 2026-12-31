import XCTest
@testable import LanguageCoachApp

final class SRSSchedulerTests: XCTestCase {
    func testSuccessfulReviewsGrowInterval() {
        let start = Date(timeIntervalSince1970: 1_700_000_000)
        var state = SRSCardState(packId: "de-DE", cardId: "de-001", dueDate: start)

        state = SRSScheduler.review(state: state, quality: 5, now: start)
        XCTAssertEqual(state.intervalDays, 1)
        XCTAssertEqual(state.repetitions, 1)

        state = SRSScheduler.review(state: state, quality: 5, now: start)
        XCTAssertEqual(state.intervalDays, 6)
        XCTAssertEqual(state.repetitions, 2)

        state = SRSScheduler.review(state: state, quality: 5, now: start)
        XCTAssertGreaterThan(state.intervalDays, 6)
        XCTAssertEqual(state.repetitions, 3)
    }

    func testFailedReviewResetsRepetitions() {
        let start = Date(timeIntervalSince1970: 1_700_000_000)
        let state = SRSCardState(packId: "zh-CN", cardId: "zh-001", intervalDays: 10, repetitions: 3, dueDate: start)
        let updated = SRSScheduler.review(state: state, quality: 1, now: start)

        XCTAssertEqual(updated.repetitions, 0)
        XCTAssertEqual(updated.intervalDays, 1)
        XCTAssertGreaterThanOrEqual(updated.easeFactor, 1.3)
    }
}
