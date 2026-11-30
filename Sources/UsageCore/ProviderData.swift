import Foundation

private struct CodexWindow: Decodable {
    let usedPercent: Double
    let windowDurationMins: Int?
    let resetsAt: TimeInterval?

    var quota: Quota? {
        guard let resetsAt else { return nil }
        return Quota(used: usedPercent, reset: Date(timeIntervalSince1970: resetsAt))
    }
}

private struct CodexLimits: Decodable {
    let limitId: String?
    let primary: CodexWindow?
    let secondary: CodexWindow?
}

private struct CodexResult: Decodable {
    let rateLimits: CodexLimits?
    let rateLimitsByLimitId: [String: CodexLimits]?
}

private struct ClaudePayload: Decodable {
    struct Window: Decodable {
        let used_percentage: Double
        let resets_at: TimeInterval

        var quota: Quota? {
            Quota(used: used_percentage, reset: Date(timeIntervalSince1970: resets_at))
        }
    }

    struct Limits: Decodable {
        let five_hour: Window?
        let seven_day: Window?
    }

    let rate_limits: Limits?
}

public enum ProviderData {
    public static func codex(_ data: Data, at now: Date) throws -> Reading {
        let result = try JSONDecoder().decode(CodexResult.self, from: data)
        // Some accounts also report independent model windows. Use the shared Codex quota.
        let limits = result.rateLimitsByLimitId?["codex"]
            ?? result.rateLimits.flatMap { ($0.limitId == nil || $0.limitId == "codex") ? $0 : nil }
        let windows = [limits?.primary, limits?.secondary].compactMap { $0 }
        let weekly = windows.first { $0.windowDurationMins == Quota.weeklyWindowMinutes }
        let short = windows.filter { (1..<Quota.weeklyWindowMinutes).contains($0.windowDurationMins ?? 0) }
            .min { ($0.windowDurationMins ?? 0) < ($1.windowDurationMins ?? 0) }
        return Reading(time: now, weekly: weekly?.quota, short: short?.quota,
                       shortMinutes: short?.windowDurationMins).droppingExpired(at: now)
    }

    public static func claude(_ data: Data, at now: Date) throws -> Reading {
        let limits = try JSONDecoder().decode(ClaudePayload.self, from: data).rate_limits
        return Reading(time: now, weekly: limits?.seven_day?.quota, short: limits?.five_hour?.quota,
                       shortMinutes: 300).droppingExpired(at: now)
    }
}

public struct ClaudeUsageReport: Decodable {
    private struct Limits: Decodable {
        let limits: [Window]?
    }

    private struct Window: Decodable {
        let kind: String
        let percent: Double
        let resets_at: String?

        func quota(using format: ISO8601DateFormatter) -> Quota? {
            guard let resets_at else { return nil }
            format.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
            let fractional = format.date(from: resets_at)
            format.formatOptions = [.withInternetDateTime]
            guard let reset = fractional ?? format.date(from: resets_at) else { return nil }
            return Quota(used: percent, reset: reset)
        }
    }

    private let rate_limits: Limits?

    public func reading(at now: Date) -> Reading {
        let windows = rate_limits?.limits ?? []
        let format = ISO8601DateFormatter()
        let weekly = windows.first { $0.kind == "weekly_all" }?.quota(using: format)
        let short = windows.first { $0.kind == "session" }?.quota(using: format)
        return Reading(time: now, weekly: weekly, short: short, shortMinutes: 300).droppingExpired(at: now)
    }
}
