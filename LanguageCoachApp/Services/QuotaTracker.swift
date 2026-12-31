import Foundation

/// Tracks monthly Tier 2 Azure Speech usage in minutes against the 5-hour/month (300 min) free-tier cap.
public final class QuotaTracker: @unchecked Sendable {
    public static let defaultMonthlyCapMinutes: Double = 300.0 // 5 hours/month free tier display cap

    private let defaults: UserDefaults
    private let calendar: Calendar
    private let lock = NSLock()

    private let monthKey = "azure_quota_month_key"
    private let usedSecondsKey = "azure_quota_used_seconds"
    private let capMinutesKey = "azure_quota_cap_minutes"

    public init(defaults: UserDefaults = .standard, calendar: Calendar = .current) {
        self.defaults = defaults
        self.calendar = calendar
    }

    public var monthlyCapMinutes: Double {
        lock.lock()
        defer { lock.unlock() }
        let stored = defaults.double(forKey: capMinutesKey)
        return stored > 0 ? stored : Self.defaultMonthlyCapMinutes
    }

    public func setMonthlyCapMinutes(_ minutes: Double) {
        lock.lock()
        defer { lock.unlock() }
        defaults.set(max(1.0, minutes), forKey: capMinutesKey)
    }

    public func usedMinutes(on date: Date = Date()) -> Double {
        lock.lock()
        defer { lock.unlock() }
        rollOverIfNeeded(for: date)
        return defaults.double(forKey: usedSecondsKey) / 60.0
    }

    public func remainingMinutes(on date: Date = Date()) -> Double {
        max(0.0, monthlyCapMinutes - usedMinutes(on: date))
    }

    public func usageFraction(on date: Date = Date()) -> Double {
        let cap = monthlyCapMinutes
        guard cap > 0 else { return 1.0 }
        return min(1.0, usedMinutes(on: date) / cap)
    }

    public func canConsume(durationSeconds: Double, on date: Date = Date()) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        rollOverIfNeeded(for: date)
        let currentSeconds = defaults.double(forKey: usedSecondsKey)
        let capSeconds = (defaults.double(forKey: capMinutesKey) > 0 ? defaults.double(forKey: capMinutesKey) : Self.defaultMonthlyCapMinutes) * 60.0
        return (currentSeconds + max(0.0, durationSeconds)) <= capSeconds
    }

    public func recordUsage(seconds: Double, on date: Date = Date()) {
        guard seconds > 0 else { return }
        lock.lock()
        defer { lock.unlock() }
        rollOverIfNeeded(for: date)
        let current = defaults.double(forKey: usedSecondsKey)
        defaults.set(current + seconds, forKey: usedSecondsKey)
    }

    public func resetCurrentMonth(on date: Date = Date()) {
        lock.lock()
        defer { lock.unlock() }
        defaults.set(monthIdentifier(for: date), forKey: monthKey)
        defaults.set(0.0, forKey: usedSecondsKey)
    }

    private func rollOverIfNeeded(for date: Date) {
        let currentMonth = monthIdentifier(for: date)
        let savedMonth = defaults.string(forKey: monthKey)
        if savedMonth != currentMonth {
            defaults.set(currentMonth, forKey: monthKey)
            defaults.set(0.0, forKey: usedSecondsKey)
        }
    }

    private func monthIdentifier(for date: Date) -> String {
        let components = calendar.dateComponents([.year, .month], from: date)
        let year = components.year ?? 1970
        let month = components.month ?? 1
        return String(format: "%04d-%02d", year, month)
    }
}
