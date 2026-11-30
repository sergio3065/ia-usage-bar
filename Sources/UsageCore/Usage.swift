import Foundation

public struct Quota: Codable, Equatable {
    public static let weeklyWindowMinutes = 7 * 24 * 60

    public let used: Double
    public let reset: Date

    public init?(used: Double, reset: Date) {
        guard (0...100).contains(used), reset.timeIntervalSince1970.isFinite else { return nil }
        self.used = used
        self.reset = reset
    }

    public var remaining: Double { 100 - used }

    public func idealRemainingFraction(at now: Date, windowMinutes: Int) -> Double? {
        guard windowMinutes > 0 else { return nil }
        let windowSeconds = TimeInterval(windowMinutes) * 60
        return min(1, max(0, reset.timeIntervalSince(now) / windowSeconds))
    }
}

public struct Reading: Codable, Equatable {
    public let time: Date
    public let weekly: Quota?
    public let short: Quota?
    public let shortMinutes: Int?

    public init(time: Date, weekly: Quota?, short: Quota?, shortMinutes: Int?) {
        self.time = time
        self.weekly = weekly
        self.short = short
        self.shortMinutes = shortMinutes
    }

    public func droppingExpired(at now: Date) -> Reading {
        let currentWeek = weekly.flatMap { $0.reset > now ? $0 : nil }
        let currentShort = short.flatMap { $0.reset > now ? $0 : nil }
        return Reading(time: time, weekly: currentWeek, short: currentShort, shortMinutes: shortMinutes)
    }
}

public struct DailyBudget: Codable, Equatable {
    public let startOfDay: Date
    public let reset: Date
    public let initialUsed: Double
    public let allowance: Double
    public let initialObservedAt: Date?

    public static func update(
        _ previous: DailyBudget?, for quota: Quota, observedAt time: Date, calendar: Calendar
    ) -> DailyBudget? {
        guard quota.reset > time else { return nil }
        let day = calendar.startOfDay(for: time)
        let existing = previous.flatMap {
            $0.startOfDay == day && $0.isSameCycle(as: quota) ? $0 : nil
        }
        let reset = existing?.reset ?? quota.reset
        let initialUsed = existing?.initialUsed ?? quota.used
        let initialObservedAt = existing.map(\.initialObservedAt) ?? time

        // Subsecond jitter around midnight should not add another calendar day.
        let budgetEnd = Date(timeIntervalSince1970: reset.timeIntervalSince1970.rounded())
        let resetDay = calendar.startOfDay(for: budgetEnd)
        let dayDifference = calendar.dateComponents([.day], from: day, to: resetDay).day ?? 0
        let days = max(1, dayDifference + (resetDay < budgetEnd ? 1 : 0))
        return DailyBudget(startOfDay: day, reset: reset,
                           initialUsed: initialUsed, allowance: (100 - initialUsed) / Double(days),
                           initialObservedAt: initialObservedAt)
    }

    public func spent(using quota: Quota) -> Double { max(0, quota.used - initialUsed) }

    public func remaining(using quota: Quota) -> Double {
        max(0, min(quota.remaining, allowance - spent(using: quota)))
    }

    public func fraction(using quota: Quota) -> Double {
        guard allowance > 0 else { return 0 }
        return remaining(using: quota) / allowance
    }

    public func idealRemainingFraction(at now: Date, calendar: Calendar) -> Double? {
        guard let nextDay = calendar.date(byAdding: .day, value: 1, to: startOfDay) else { return nil }
        let end = min(nextDay, reset)
        let duration = end.timeIntervalSince(initialObservedAt ?? startOfDay)
        guard duration > 0 else { return nil }
        return min(1, max(0, end.timeIntervalSince(now) / duration))
    }

    private func isSameCycle(as quota: Quota) -> Bool {
        // Claude's status line reports whole seconds, while /usage can report fractions.
        abs(reset.timeIntervalSince(quota.reset)) < 1
    }

    public func applies(to quota: Quota, now: Date, calendar: Calendar) -> Bool {
        isSameCycle(as: quota) && quota.reset > now && startOfDay == calendar.startOfDay(for: now)
    }
}

public struct ProviderState: Codable, Equatable {
    public private(set) var reading: Reading?
    public private(set) var budget: DailyBudget?

    public init() {}

    public mutating func accept(_ next: Reading, calendar: Calendar) {
        if let reading, reading.time > next.time { return }
        reading = next
        if let quota = next.weekly {
            budget = DailyBudget.update(budget, for: quota, observedAt: next.time, calendar: calendar)
        }
    }
}
