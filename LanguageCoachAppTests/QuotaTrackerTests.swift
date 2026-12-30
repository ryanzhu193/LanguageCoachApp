import XCTest
@testable import LanguageCoachApp

final class QuotaTrackerTests: XCTestCase {
    func testRecordsUsageAndEnforcesMonthlyCap() {
        let suiteName = "QuotaTrackerTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let tracker = QuotaTracker(defaults: defaults)
        tracker.setMonthlyCapMinutes(1.0) // 60 seconds cap for test

        let jan = Date(timeIntervalSince1970: 1_767_225_600) // 2026-01-01
        XCTAssertTrue(tracker.canConsume(durationSeconds: 30, on: jan))
        tracker.recordUsage(seconds: 45, on: jan)

        XCTAssertEqual(tracker.usedMinutes(on: jan), 0.75, accuracy: 0.01)
        XCTAssertFalse(tracker.canConsume(durationSeconds: 20, on: jan))

        // Next month resets automatically.
        let feb = Date(timeIntervalSince1970: 1_769_904_000) // 2026-02-01
        XCTAssertEqual(tracker.usedMinutes(on: feb), 0.0, accuracy: 0.01)
        XCTAssertTrue(tracker.canConsume(durationSeconds: 30, on: feb))
    }
}
