import Foundation

/// `/coding/v1/usages` reports windows in two shapes, sometimes both at once: `usages` holds a used ratio
/// per window, while the older `usage` (weekly) and `limits` (shorter windows) hold request counts.
enum KimiUsageMapper {
    private struct Reading {
        var percent: Double
        var resetsAt: Date?
    }

    private static let windows: [(label: String, pool: String, periodMs: Int)] = [
        ("Session", "limit_5h", MetricPeriod.sessionMs),
        ("Weekly", "limit_7d", MetricPeriod.weekMs),
        ("Monthly", "limit_month_total", MetricPeriod.monthMs)
    ]

    static func map(_ body: Data) throws -> ProviderUsage {
        guard let root = ProviderParse.jsonObject(body) else { throw ProviderError.invalidResponse }
        let pools = root["usages"] as? [String: Any]
        let counts = try countReadings(root)
        let lines = try windows.compactMap { window -> MetricLine? in
            let ratio = try ratioReading(pools?[window.pool])
            guard let reading = merged(ratio, counts[window.periodMs]) else { return nil }
            return .percent(window.label, reading.percent, resetsAt: reading.resetsAt, periodMs: window.periodMs)
        }
        guard !lines.isEmpty else {
            throw ProviderError.unavailable("Kimi reports no Kimi Code plan limits for this account.")
        }
        return ProviderUsage(plan: planName(root), lines: lines)
    }

    /// Both shapes of one window reset together; the more used reading wins, since either can lag.
    private static func merged(_ ratio: Reading?, _ count: Reading?) -> Reading? {
        guard let ratio else { return count }
        guard let count, let first = ratio.resetsAt, let second = count.resetsAt,
              abs(first.timeIntervalSince(second)) <= 2, count.percent > ratio.percent else { return ratio }
        return count
    }

    private static func ratioReading(_ raw: Any?) throws -> Reading? {
        guard let raw, !(raw is NSNull) else { return nil }
        guard let pool = raw as? [String: Any], let ratio = ProviderParse.number(pool["used_ratio"]) else {
            throw ProviderError.invalidResponse
        }
        return Reading(percent: ProviderParse.clampPercent(ratio * 100), resetsAt: resetDate(pool))
    }

    /// Count readings keyed by their window's length. A window of another length has no row.
    private static func countReadings(_ root: [String: Any]) throws -> [Int: Reading] {
        var readings: [Int: Reading] = [:]
        if let weekly = root["usage"] as? [String: Any] {
            readings[MetricPeriod.weekMs] = try countReading(weekly)
        }
        for entry in root["limits"] as? [[String: Any]] ?? [] {
            guard let window = entry["window"] as? [String: Any], let detail = entry["detail"] as? [String: Any] else {
                throw ProviderError.invalidResponse
            }
            guard let periodMs = periodMs(window) else { continue }
            readings[periodMs] = try countReading(detail)
        }
        return readings
    }

    private static func countReading(_ detail: [String: Any]) throws -> Reading? {
        guard let limit = ProviderParse.number(detail["limit"]) else { throw ProviderError.invalidResponse }
        guard limit > 0 else { return nil }
        guard let used = ProviderParse.number(detail["used"])
            ?? ProviderParse.number(detail["remaining"]).map({ limit - $0 })
        else { throw ProviderError.invalidResponse }
        return Reading(percent: ProviderParse.clampPercent(used / limit * 100), resetsAt: resetDate(detail))
    }

    private static func periodMs(_ window: [String: Any]) -> Int? {
        let unitMs: Double
        switch window["timeUnit"] as? String {
        case "TIME_UNIT_MINUTE": unitMs = 60 * 1000
        case "TIME_UNIT_HOUR": unitMs = 60 * 60 * 1000
        case "TIME_UNIT_DAY": unitMs = Double(MetricPeriod.dayMs)
        default: return nil
        }
        return ProviderParse.number(window["duration"]).flatMap { ProviderParse.int($0 * unitMs) }
    }

    private static func resetDate(_ object: [String: Any]) -> Date? {
        ["reset_time", "resetTime", "reset_at", "resetAt"].lazy
            .compactMap { object[$0] as? String }
            .compactMap(OpenUsageISO8601.date(from:))
            .first
    }

    /// The plan names Kimi's membership catalog gives its levels. `LEVEL_STANDARD` is the top tier, not a
    /// middle one. A level outside the catalog, such as one of China's own tiers, shows in words: "LEVEL_PLUS"
    /// reads "Plus".
    private static func planName(_ root: [String: Any]) -> String? {
        let membership = (root["user"] as? [String: Any])?["membership"] as? [String: Any]
        guard let level = (membership?["level"] as? String)?.nilIfEmpty else { return nil }
        return switch level {
        case "LEVEL_FREE": "Adagio"
        case "LEVEL_TRIAL": "Andante"
        case "LEVEL_BASIC": "Moderato"
        case "LEVEL_INTERMEDIATE": "Allegretto"
        case "LEVEL_ADVANCED": "Allegro"
        case "LEVEL_STANDARD": "Vivace"
        default:
            level.replacingOccurrences(of: "LEVEL_", with: "")
                .split(separator: "_").map { $0.capitalized }.joined(separator: " ").nilIfEmpty
        }
    }
}
