import Foundation
import Observation

/// Local JSON persistence store for adaptive learning state:
/// - `phoneme_stats`
/// - `writing_errors`
/// - `srs_states` (SRS review scheduling)
/// - `session_logs`
///
/// Uses atomic JSON writes in Application Support so state is inspectable,
/// portable across future web/Android ports, and simple to unit test.
@MainActor
@Observable
public final class AdaptiveStore {
    public private(set) var snapshot: AdaptiveSnapshot

    private let fileURL: URL
    private let encoder: JSONEncoder
    private let decoder: JSONDecoder

    public init(fileURL: URL? = nil) {
        self.fileURL = fileURL ?? Self.defaultFileURL()

        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        self.encoder = encoder

        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        self.decoder = decoder

        self.snapshot = Self.load(from: self.fileURL, decoder: decoder)
    }

    // MARK: - Pronunciation & Phoneme Stats

    public func recordPronunciation(
        pack: LanguagePack,
        card: DeckCard,
        result: PronunciationAssessmentResult,
        prosody: ProsodyReport? = nil
    ) {
        // Update phoneme_stats from Azure phonemes when present, otherwise card focusPhonemes.
        var updatedPhonemes: Set<String> = []
        for word in result.words {
            for phoneme in word.phonemes {
                upsertPhonemeStat(packId: pack.id, phoneme: phoneme.symbol, score: phoneme.accuracyScore)
                updatedPhonemes.insert(phoneme.symbol)
            }
        }
        if updatedPhonemes.isEmpty {
            // Speech recognition only knows whether the word was understood, so tones are scored by pitch below.
            for symbol in card.focusPhonemes where prosody == nil || !symbol.hasPrefix("tone") {
                upsertPhonemeStat(packId: pack.id, phoneme: symbol, score: result.overallScore)
            }
        }

        for check in prosody?.checks ?? [] {
            if let key = check.statKey, let score = check.verdict.statScore {
                upsertPhonemeStat(packId: pack.id, phoneme: key, score: score)
            }
        }

        updateSRS(packId: pack.id, cardId: card.id, score: result.overallScore)

        snapshot.sessionLogs.append(
            SessionLogEntry(
                packId: pack.id,
                cardId: card.id,
                mode: .speaking,
                tierUsed: result.tier,
                score: result.overallScore,
                durationSeconds: result.durationSeconds
            )
        )
        persist()
    }

    // MARK: - Writing / Dictation / Handwriting

    public func recordWritingAttempt(
        pack: LanguagePack,
        card: DeckCard,
        expectedText: String,
        actualText: String,
        score: Double,
        tags: [WritingErrorTag],
        mode: PracticeMode = .dictation
    ) {
        if !tags.isEmpty {
            snapshot.writingErrors.append(
                WritingErrorRecord(
                    packId: pack.id,
                    cardId: card.id,
                    expectedText: expectedText,
                    actualText: actualText,
                    tags: tags
                )
            )
        }

        updateSRS(packId: pack.id, cardId: card.id, score: score)

        snapshot.sessionLogs.append(
            SessionLogEntry(
                packId: pack.id,
                cardId: card.id,
                mode: mode,
                tierUsed: nil,
                score: score,
                durationSeconds: 0
            )
        )
        persist()
    }

    // MARK: - Course

    public func courseProgress(for packId: String) -> CourseProgress {
        snapshot.courses?[packId] ?? CourseProgress()
    }

    public func saveCourseProgress(_ progress: CourseProgress, for packId: String) {
        snapshot.courses = (snapshot.courses ?? [:]).merging([packId: progress]) { $1 }
        persist()
    }

    // MARK: - Queries

    public func dueCards(in bundle: LanguagePackBundle, asOf now: Date = Date()) -> [DeckCard] {
        bundle.cards.filter { card in
            guard let state = srsState(packId: bundle.pack.id, cardId: card.id) else {
                return true
            }
            return state.dueDate <= now
        }
    }

    public func srsState(packId: String, cardId: String) -> SRSCardState? {
        snapshot.srsStates.first { $0.packId == packId && $0.cardId == cardId }
    }

    public func weakPhonemes(for packId: String, limit: Int = 8) -> [PhonemeStat] {
        snapshot.phonemeStats
            .filter { $0.packId == packId }
            .sorted { $0.averageScore < $1.averageScore }
            .prefix(limit)
            .map { $0 }
    }

    public func errorTagCounts(for packId: String) -> [(tag: WritingErrorTag, count: Int)] {
        var counts: [WritingErrorTag: Int] = [:]
        for record in snapshot.writingErrors where record.packId == packId {
            for tag in record.tags {
                counts[tag, default: 0] += 1
            }
        }
        return counts
            .map { (tag: $0.key, count: $0.value) }
            .sorted { $0.count > $1.count }
    }

    public func recentSessions(for packId: String, limit: Int = 10) -> [SessionLogEntry] {
        snapshot.sessionLogs
            .filter { $0.packId == packId }
            .sorted { $0.timestamp > $1.timestamp }
            .prefix(limit)
            .map { $0 }
    }

    public func resetAllData() {
        snapshot = AdaptiveSnapshot()
        persist()
    }

    /// Merges a backup into this device's progress. Returns how many practice sessions were new here.
    @discardableResult
    public func restore(_ backup: ProgressBackup) throws -> Int {
        let merged = snapshot.merging(backup.progress)
        let added = merged.sessionLogs.count - snapshot.sessionLogs.count
        // Save first, so a failed save is reported instead of vanishing at the next launch.
        try write(merged)
        snapshot = merged
        return added
    }

    // MARK: - Internal helpers

    private func upsertPhonemeStat(packId: String, phoneme: String, score: Double) {
        if let index = snapshot.phonemeStats.firstIndex(where: { $0.packId == packId && $0.phoneme == phoneme }) {
            var existing = snapshot.phonemeStats[index]
            let newAttempts = existing.attempts + 1
            let newAverage = ((existing.averageScore * Double(existing.attempts)) + score) / Double(newAttempts)
            existing.attempts = newAttempts
            existing.averageScore = newAverage
            existing.lastScore = score
            existing.lastUpdated = Date()
            snapshot.phonemeStats[index] = existing
        } else {
            snapshot.phonemeStats.append(
                PhonemeStat(
                    packId: packId,
                    phoneme: phoneme,
                    attempts: 1,
                    averageScore: score,
                    lastScore: score
                )
            )
        }
    }

    private func updateSRS(packId: String, cardId: String, score: Double) {
        let quality = SRSScheduler.quality(fromScore: score)
        if let index = snapshot.srsStates.firstIndex(where: { $0.packId == packId && $0.cardId == cardId }) {
            snapshot.srsStates[index] = SRSScheduler.review(state: snapshot.srsStates[index], quality: quality)
        } else {
            let initial = SRSCardState(packId: packId, cardId: cardId)
            snapshot.srsStates.append(SRSScheduler.review(state: initial, quality: quality))
        }
    }

    private func persist() {
        do {
            try write(snapshot)
        } catch {
            // Non-fatal in UI scaffold; keep in-memory state valid.
        }
    }

    private func write(_ snapshot: AdaptiveSnapshot) throws {
        let directory = fileURL.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try encoder.encode(snapshot).write(to: fileURL, options: .atomic)
    }

    private static func load(from url: URL, decoder: JSONDecoder) -> AdaptiveSnapshot {
        guard let data = try? Data(contentsOf: url),
              let decoded = try? decoder.decode(AdaptiveSnapshot.self, from: data) else {
            return AdaptiveSnapshot()
        }
        return decoded
    }

    private static func defaultFileURL() -> URL {
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        return appSupport
            .appendingPathComponent("LanguageCoachApp", isDirectory: true)
            .appendingPathComponent("adaptive_store.json")
    }
}
