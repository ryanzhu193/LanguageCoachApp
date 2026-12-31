import XCTest
@testable import LanguageCoachApp

@MainActor
final class ProgressBackupTests: XCTestCase {
    private let day0 = Date(timeIntervalSince1970: 1_767_225_600)
    private var day1: Date { day0.addingTimeInterval(86_400) }

    func testBackupRoundTripKeepsProgress() throws {
        let original = snapshot(cards: ["a", "b"], attempts: 4, reviewed: day0)
        let restored = try ProgressBackup.decode(ProgressBackup(progress: original, createdAt: day1).encoded())

        XCTAssertEqual(restored.createdAt, day1)
        XCTAssertEqual(restored.progress.sessionLogs.map(\.id), original.sessionLogs.map(\.id))
        XCTAssertEqual(restored.progress.writingErrors.map(\.id), original.writingErrors.map(\.id))
        XCTAssertEqual(restored.progress.srsStates.map(\.dueDate), original.srsStates.map(\.dueDate))
        XCTAssertEqual(restored.progress.phonemeStats.first?.attempts, 4)
    }

    /// Guards against someone later adding keys or settings to the file by accident.
    func testBackupContainsOnlyProgress() throws {
        let data = try ProgressBackup(progress: snapshot(cards: ["a"], attempts: 1, reviewed: day0)).encoded()
        let json = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        XCTAssertEqual(Set(json.keys), ["format", "version", "created_at", "progress"])
        let progress = try XCTUnwrap(json["progress"] as? [String: Any])
        XCTAssertEqual(Set(progress.keys), ["phoneme_stats", "writing_errors", "srs_states", "session_logs"])
    }

    func testMergeKeepsHistoryFromBothDevices() {
        let phone = snapshot(cards: ["a", "b"], attempts: 9, reviewed: day0)
        let tablet = snapshot(cards: ["b", "c"], attempts: 2, reviewed: day1)
        let merged = tablet.merging(phone)

        XCTAssertEqual(merged.sessionLogs.count, 4)
        XCTAssertEqual(merged.writingErrors.count, 4)
        XCTAssertEqual(Set(merged.srsStates.map(\.cardId)), ["a", "b", "c"])
        XCTAssertEqual(merged.srsStates.first { $0.cardId == "b" }?.lastReviewed, day1, "latest review wins")
        XCTAssertEqual(merged.phonemeStats.map(\.attempts), [9], "better-practised stat wins, not the sum")

        let again = merged.merging(phone)
        XCTAssertEqual(again.sessionLogs.count, 4)
        XCTAssertEqual(again.phonemeStats.map(\.attempts), [9])
    }

    func testRejectsFilesItCannotRestore() {
        assertDecoding("not json", throws: .notABackup)
        assertDecoding(#"{"packId": "de-DE", "cards": []}"#, throws: .notABackup)
        assertDecoding(#"{"format": "language-coach-backup", "version": 99}"#, throws: .newerVersion)
        assertDecoding(#"{"format": "language-coach-backup", "version": 1}"#, throws: .damaged)
    }

    func testRestoreFromFileIsSavedToDisk() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }

        let backupURL = folder.appendingPathComponent("backup.json")
        try ProgressBackup(progress: snapshot(cards: ["a", "b"], attempts: 3, reviewed: day0)).encoded().write(to: backupURL)

        let storeURL = folder.appendingPathComponent("store.json")
        let store = AdaptiveStore(fileURL: storeURL)
        XCTAssertEqual(try store.restore(ProgressBackup.read(from: backupURL)), 2)
        XCTAssertEqual(try store.restore(ProgressBackup.read(from: backupURL)), 0)
        XCTAssertEqual(AdaptiveStore(fileURL: storeURL).snapshot.sessionLogs.count, 2)
    }

    func testFailedSaveLeavesProgressUntouched() throws {
        let blocker = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try Data().write(to: blocker)
        defer { try? FileManager.default.removeItem(at: blocker) }

        // A file sits where the folder should be, so saving must fail.
        let store = AdaptiveStore(fileURL: blocker.appendingPathComponent("store.json"))
        let backup = ProgressBackup(progress: snapshot(cards: ["a"], attempts: 1, reviewed: day0))
        XCTAssertThrowsError(try store.restore(backup))
        XCTAssertTrue(store.snapshot.sessionLogs.isEmpty)
    }

    // MARK: - Helpers

    private func assertDecoding(_ text: String, throws expected: ProgressBackupError, line: UInt = #line) {
        XCTAssertThrowsError(try ProgressBackup.decode(Data(text.utf8)), line: line) { error in
            XCTAssertEqual(error as? ProgressBackupError, expected, line: line)
        }
    }

    private func snapshot(cards: [String], attempts: Int, reviewed: Date) -> AdaptiveSnapshot {
        AdaptiveSnapshot(
            phonemeStats: [
                PhonemeStat(packId: "zh-CN", phoneme: "tone3", attempts: attempts, averageScore: 60, lastScore: 70, lastUpdated: reviewed)
            ],
            writingErrors: cards.map {
                WritingErrorRecord(packId: "zh-CN", cardId: $0, expectedText: "你", actualText: "尔", tags: [.characterRecall], timestamp: reviewed)
            },
            srsStates: cards.map {
                SRSCardState(packId: "zh-CN", cardId: $0, dueDate: reviewed.addingTimeInterval(86_400), lastReviewed: reviewed)
            },
            sessionLogs: cards.map {
                SessionLogEntry(packId: "zh-CN", cardId: $0, mode: .speaking, score: 80, timestamp: reviewed)
            }
        )
    }
}
