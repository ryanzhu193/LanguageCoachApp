import CoreTransferable
import Foundation
import UniformTypeIdentifiers

/// A copy of the learner's progress as one JSON file, for safekeeping or moving to another device.
/// Holds learning progress only: API keys stay in the Keychain and are never written here.
///
/// When `AdaptiveSnapshot` gains fields, decode them as optional so older backups still open,
/// and add them to `merging(_:)`. Raise `currentVersion` if older app versions can't read the result.
public struct ProgressBackup: Codable, Sendable {
    public static let formatName = "language-coach-backup"
    public static let currentVersion = 1

    public let format: String
    public let version: Int
    public let createdAt: Date
    public let progress: AdaptiveSnapshot

    enum CodingKeys: String, CodingKey {
        case format, version, progress
        case createdAt = "created_at"
    }

    public init(progress: AdaptiveSnapshot, createdAt: Date = Date()) {
        self.format = Self.formatName
        self.version = Self.currentVersion
        self.createdAt = createdAt
        self.progress = progress
    }

    public func encoded() throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        return try encoder.encode(self)
    }

    public static func decode(_ data: Data) throws -> ProgressBackup {
        // Read the header alone first, so a newer backup is reported as newer and not as damaged.
        guard let header = try? JSONDecoder().decode(Header.self, from: data),
              header.format == formatName else {
            throw ProgressBackupError.notABackup
        }
        guard header.version <= currentVersion else {
            throw ProgressBackupError.newerVersion
        }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        do {
            return try decoder.decode(ProgressBackup.self, from: data)
        } catch {
            throw ProgressBackupError.damaged
        }
    }

    /// Reads a file the user picked, which may live outside the app (Files, iCloud Drive).
    public static func read(from url: URL) throws -> ProgressBackup {
        let hasAccess = url.startAccessingSecurityScopedResource()
        defer { if hasAccess { url.stopAccessingSecurityScopedResource() } }

        // Coordinated reading waits for iCloud Drive to finish downloading the file.
        var coordinationError: NSError?
        var contents: Result<Data, Error>?
        NSFileCoordinator().coordinate(readingItemAt: url, options: [], error: &coordinationError) { readableURL in
            contents = Result { try Data(contentsOf: readableURL) }
        }
        guard let contents, let data = try? contents.get() else {
            throw ProgressBackupError.unreadable
        }
        return try decode(data)
    }

    private struct Header: Decodable {
        let format: String
        let version: Int
    }
}

public enum ProgressBackupError: LocalizedError, Equatable {
    case notABackup
    case newerVersion
    case damaged
    case unreadable

    public var errorDescription: String? {
        switch self {
        case .notABackup:
            return "That file isn't a Language Coach backup. Look for one named LanguageCoach-backup."
        case .newerVersion:
            return "This backup comes from a newer version of the app. Update the app on this device, then try again."
        case .damaged:
            return "This backup is damaged and can't be read. Make a new one on the other device."
        case .unreadable:
            return "The file couldn't be opened. If it's in iCloud Drive, check your internet connection and try again."
        }
    }
}

/// What the share sheet sends. The file is built only when the user picks a destination.
struct ProgressBackupExport: Transferable {
    let progress: AdaptiveSnapshot

    static var transferRepresentation: some TransferRepresentation {
        DataRepresentation(exportedContentType: .json) { export in
            try ProgressBackup(progress: export.progress).encoded()
        }
        .suggestedFileName { _ in
            "LanguageCoach-backup-\(Date().formatted(.iso8601.year().month().day())).json"
        }
    }
}

extension AdaptiveSnapshot {
    /// Combines progress from two devices. Merging the same backup twice changes nothing.
    func merging(_ other: AdaptiveSnapshot) -> AdaptiveSnapshot {
        AdaptiveSnapshot(
            // Stats are running averages, so adding both sides would count shared practice twice.
            // Keep whichever side has more practice behind it.
            phonemeStats: Self.combine(phonemeStats, other.phonemeStats) { mine, theirs in
                (theirs.attempts, theirs.lastUpdated) > (mine.attempts, mine.lastUpdated) ? theirs : mine
            },
            writingErrors: Self.combine(writingErrors, other.writingErrors) { mine, _ in mine }
                .sorted { $0.timestamp < $1.timestamp },
            // The latest review decides when a card is due next.
            srsStates: Self.combine(srsStates, other.srsStates) { mine, theirs in
                (theirs.lastReviewed ?? .distantPast) > (mine.lastReviewed ?? .distantPast) ? theirs : mine
            },
            sessionLogs: Self.combine(sessionLogs, other.sessionLogs) { mine, _ in mine }
                .sorted { $0.timestamp < $1.timestamp },
            courses: courses == nil && other.courses == nil
                ? nil
                : (courses ?? [:]).merging(other.courses ?? [:]) { $0.merging($1) }
        )
    }

    private static func combine<Item: Identifiable>(
        _ mine: [Item],
        _ theirs: [Item],
        choose: (Item, Item) -> Item
    ) -> [Item] {
        var result = mine
        var positions = Dictionary(mine.enumerated().map { ($1.id, $0) }, uniquingKeysWith: { first, _ in first })
        for item in theirs {
            if let position = positions[item.id] {
                result[position] = choose(result[position], item)
            } else {
                positions[item.id] = result.count
                result.append(item)
            }
        }
        return result
    }
}
