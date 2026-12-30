import Foundation

/// Cross-platform contract for Tier 3 Fix-It AI pronunciation coaches.
/// Called ONLY when a word or phoneme scores below the user's configured threshold.
public protocol CoachProvider: Sendable {
    var providerName: String { get }
    var isConfigured: Bool { get }

    func coach(request: CoachRequest) async throws -> CoachFeedback
}
