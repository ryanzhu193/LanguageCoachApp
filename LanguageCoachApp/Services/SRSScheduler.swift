import Foundation

/// Pure-Swift SM-2 inspired spaced repetition scheduler.
public enum SRSScheduler {
    /// Updates an `SRSCardState` given a recall quality score from 0 (blackout) to 5 (instant recall).
    public static func review(
        state: SRSCardState,
        quality: Int,
        now: Date = Date(),
        calendar: Calendar = .current
    ) -> SRSCardState {
        let clampedQ = max(0, min(5, quality))
        var next = state
        next.lastReviewed = now

        if clampedQ < 3 {
            next.repetitions = 0
            next.intervalDays = 1
        } else {
            switch next.repetitions {
            case 0:
                next.intervalDays = 1
            case 1:
                next.intervalDays = 6
            default:
                next.intervalDays = max(1, Int((Double(next.intervalDays) * next.easeFactor).rounded()))
            }
            next.repetitions += 1
        }

        let delta = 0.1 - Double(5 - clampedQ) * (0.08 + Double(5 - clampedQ) * 0.02)
        next.easeFactor = max(1.3, next.easeFactor + delta)
        next.dueDate = calendar.date(byAdding: .day, value: next.intervalDays, to: now) ?? now
        return next
    }

    /// Maps a 0–100 assessment or dictation score to an SM-2 quality rating (0–5).
    public static func quality(fromScore score: Double) -> Int {
        switch score {
        case 92...: return 5
        case 80..<92: return 4
        case 68..<80: return 3
        case 50..<68: return 2
        case 25..<50: return 1
        default: return 0
        }
    }
}
