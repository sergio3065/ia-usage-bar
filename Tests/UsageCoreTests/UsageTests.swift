import Foundation
import Testing
import UsageCore

struct UsageTests {
    private let formatter = ISO8601DateFormatter()

    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/Sao_Paulo")!
        return calendar
    }

    private func date(_ value: String) -> Date {
        formatter.date(from: value)!
    }

    @Test func testBudgetUsesCalendarDaysAndRemainsFixedUntilTomorrow() throws {
        let time = date("2026-11-30T10:00:00-03:00")
        let reset = date("2026-12-02T14:00:00-03:00")
        let quota = try #require(Quota(used: 40, reset: reset))
        let budget = try #require(DailyBudget.update(nil, for: quota, observedAt: time, calendar: calendar))
        #expect(budget.allowance == 20)

        let later = try #require(Quota(used: 55, reset: reset))
        #expect(DailyBudget.update(budget, for: later, observedAt: time + 3_600, calendar: calendar) == budget)
        #expect(budget.spent(using: later) == 15)
        #expect(budget.remaining(using: later) == 5)
        #expect(budget.fraction(using: later) == 0.25)

        let tomorrow = date("2026-12-01T00:00:00-03:00")
        #expect(!budget.applies(to: later, now: tomorrow, calendar: calendar))
        let nextBudget = try #require(DailyBudget.update(budget, for: later, observedAt: tomorrow, calendar: calendar))
        #expect(nextBudget.allowance == 22.5)
        #expect(nextBudget.spent(using: later) == 0)
    }

    @Test func testMidnightResetDoesNotCountResetDayAndBudgetCanRunOut() throws {
        let time = date("2026-11-30T10:00:00-03:00")
        let reset = date("2026-12-02T00:00:00-03:00")
        let quota = try #require(Quota(used: 40, reset: reset))
        let budget = try #require(DailyBudget.update(nil, for: quota, observedAt: time, calendar: calendar))
        #expect(budget.allowance == 30)
        let jittered = try #require(Quota(used: 40, reset: reset + 0.122))
        #expect(DailyBudget.update(nil, for: jittered, observedAt: time, calendar: calendar)?.allowance == 30)

        let overBudget = try #require(Quota(used: 75, reset: reset))
        #expect(budget.remaining(using: overBudget) == 0)
        #expect(budget.spent(using: overBudget) == 35)
        #expect(DailyBudget.update(budget, for: quota, observedAt: reset, calendar: calendar) == nil)
    }

    @Test func testNewCycleAndPersistence() throws {
        let time = date("2026-11-30T10:00:00-03:00")
        let firstReset = date("2026-11-30T12:00:00-03:00")
        let nextReset = date("2026-12-07T12:00:00-03:00")
        let quota = try #require(Quota(used: 98, reset: firstReset))
        let nextQuota = try #require(Quota(used: 2, reset: nextReset))

        var state = ProviderState()
        state.accept(Reading(time: time, weekly: quota, short: nil, shortMinutes: nil), calendar: calendar)
        let encoded = try JSONEncoder().encode(state)
        var reopened = try JSONDecoder().decode(ProviderState.self, from: encoded)
        #expect(reopened == state)
        #expect(reopened.reading?.droppingExpired(at: firstReset).weekly == nil)

        reopened.accept(Reading(time: firstReset + 1, weekly: nextQuota, short: nil, shortMinutes: nil), calendar: calendar)
        #expect(reopened.budget?.reset == nextReset)
        #expect(reopened.budget?.initialUsed == 2)
        #expect(reopened.budget?.allowance == 12.25)

        reopened.accept(Reading(time: time, weekly: quota, short: nil, shortMinutes: nil), calendar: calendar)
        #expect(reopened.budget?.reset == nextReset)
    }

    @Test func testZeroWeeklyBalanceMakesDailyBudgetEmpty() throws {
        let time = date("2026-11-30T10:00:00-03:00")
        let quota = try #require(Quota(used: 100, reset: time + 3_600))
        let budget = try #require(DailyBudget.update(nil, for: quota, observedAt: time, calendar: calendar))
        #expect(budget.allowance == 0)
        #expect(budget.remaining(using: quota) == 0)
        #expect(budget.fraction(using: quota) == 0)
    }

    @Test func testCodexSelectsSharedWindowByDuration() throws {
        let payload = Data("""
            {"rateLimits":{"limitId":"other"},
             "rateLimitsByLimitId":{"codex":{"limitId":"codex",
                 "primary":{"usedPercent":40,"windowDurationMins":10080,"resetsAt":2000000000},
                 "secondary":{"usedPercent":12,"windowDurationMins":300,"resetsAt":1900000000}}}}
            """.utf8)
        let reading = try ProviderData.codex(payload, at: Date(timeIntervalSince1970: 1_800_000_000))
        #expect(reading.weekly?.used == 40)
        #expect(reading.short?.used == 12)
        #expect(reading.shortMinutes == 300)
    }

    @Test func testClaudeSupportsPartialAndMissingWindows() throws {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let payload = Data("""
            {"rate_limits":{"five_hour":{"used_percentage":12,"resets_at":1700000000},
            "seven_day":{"used_percentage":41.2,"resets_at":1900000000}}}
            """.utf8)
        let reading = try ProviderData.claude(payload, at: now)
        #expect(reading.weekly?.used == 41.2)
        #expect(reading.short == nil)
        #expect(try ProviderData.claude(Data("{}".utf8), at: now).weekly == nil)
    }
}

extension UsageTests {
    @Test func testDailyPaceStartsAtFirstReadingAndEndsAtRenewalOrMidnight() throws {
        let first = date("2026-11-30T10:00:00-03:00")
        let noon = date("2026-11-30T12:00:00-03:00")
        let quota = try #require(Quota(used: 40, reset: date("2026-11-30T14:00:00-03:00")))
        let budget = try #require(DailyBudget.update(nil, for: quota, observedAt: first, calendar: calendar))
        let updated = try #require(DailyBudget.update(budget, for: quota, observedAt: noon, calendar: calendar))
        #expect(updated.idealRemainingFraction(at: noon, calendar: calendar) == 0.5)
        #expect(updated.idealRemainingFraction(at: quota.reset, calendar: calendar) == 0)

        let laterQuota = try #require(Quota(used: 40, reset: date("2026-12-02T14:00:00-03:00")))
        let untilMidnight = try #require(DailyBudget.update(nil, for: laterQuota, observedAt: first, calendar: calendar))
        #expect(untilMidnight.idealRemainingFraction(at: first + 7 * 3_600, calendar: calendar) == 0.5)

        let data = try JSONEncoder().encode(untilMidnight)
        var legacy = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
        legacy.removeValue(forKey: "initialObservedAt")
        let legacyData = try JSONSerialization.data(withJSONObject: legacy)
        let oldBudget = try JSONDecoder().decode(DailyBudget.self, from: legacyData)
        let refreshed = try #require(DailyBudget.update(oldBudget, for: laterQuota, observedAt: noon, calendar: calendar))
        #expect(refreshed.initialObservedAt == nil)
        #expect(refreshed.idealRemainingFraction(at: noon, calendar: calendar) == 0.5)
    }

    @Test func testIdealBalanceUsesTimeRemainingInTheQuotaWindow() throws {
        let now = date("2026-11-30T11:00:00-03:00")
        let short = try #require(Quota(used: 36, reset: now + 169 * 60))
        let week = try #require(Quota(used: 14, reset: now + 123 * 3_600))

        #expect(short.idealRemainingFraction(at: now, windowMinutes: 300) == 169.0 / 300)
        #expect(week.idealRemainingFraction(at: now, windowMinutes: Quota.weeklyWindowMinutes) == 123.0 / 168)
        #expect(short.idealRemainingFraction(at: now + 5 * 3_600, windowMinutes: 300) == 0)
        #expect(short.idealRemainingFraction(at: now - 5 * 3_600, windowMinutes: 300) == 1)
        #expect(short.idealRemainingFraction(at: now, windowMinutes: 0) == nil)
    }

    @Test func testClaudeUsageReportSelectsSharedWeekAndHandlesFractionalReset() throws {
        let data = Data("""
            {"rate_limits":{"limits":[
              {"kind":"weekly_scoped","percent":92,"resets_at":"2026-12-05T00:00:00Z"},
              {"kind":"session","percent":0,"resets_at":null},
              {"kind":"weekly_all","percent":18,"resets_at":"2026-12-05T02:59:59.621509+00:00"}
            ]}}
            """.utf8)
        let now = date("2026-11-30T11:00:00-03:00")
        let report = try JSONDecoder().decode(ClaudeUsageReport.self, from: data)
        let reading = report.reading(at: now)
        let quota = try #require(reading.weekly)
        #expect(quota.used == 18)
        #expect(reading.short == nil)

        let priorQuota = try #require(Quota(used: 17, reset: date("2026-12-05T02:59:59Z")))
        let prior = try #require(DailyBudget.update(nil, for: priorQuota, observedAt: now, calendar: calendar))
        #expect(DailyBudget.update(prior, for: quota, observedAt: now + 60, calendar: calendar) == prior)
    }
}
