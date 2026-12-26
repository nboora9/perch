import Foundation

/// What the Screen Time page says, worked out from UsageStore's per-app, per-hour buckets
/// ([day key: [bundle id: [hour: seconds]]]). Pure, so it can be tested.
struct ScreenTimeStats: Equatable {
    struct App: Equatable, Identifiable {
        let id: String
        let seconds: Double
        /// The hour of today this app was used most.
        let peakHour: Int
        /// The app's type (Work, Entertainment, Social, Other).
        var type: AppType = .other
    }

    struct TypeTime: Equatable, Identifiable {
        let type: AppType
        let seconds: Double
        var id: AppType { type }
    }

    struct Day: Equatable {
        let date: Date
        let seconds: Double
    }

    /// Screen time so far today.
    let today: Double
    /// Today, hour by hour (24 values, seconds each, at most 3600).
    let hourly: [Double]
    /// Today's apps, most used first.
    let apps: [App]
    /// What earlier days (of the last week, those with any use) had reached by this time
    /// of day, on average. Nil without history.
    let usualByNow: Double?
    /// The last seven days, oldest first; the last one is today.
    let week: [Day]
    /// The seven days before those, summed. Nil when there's no record of them.
    let previousWeek: Double?
    /// Today's busiest hour.
    let peakHour: Int?
    /// Today's time per type, largest first (a tie keeps AppType.allCases order); only types with time.
    /// Adds up to `today`: apps under 30 s count here, ignored apps don't.
    let todayTypes: [TypeTime]
    /// The same over `week`; adds up to `weekTotal`.
    let weekTypes: [TypeTime]

    var weekTotal: Double { week.reduce(0) { $0 + $1.seconds } }

    /// The daily average over the days of the last week that have any use.
    var weekAverage: Double? {
        let used = week.filter { $0.seconds > 0 }
        return used.isEmpty ? nil : used.reduce(0) { $0 + $1.seconds } / Double(used.count)
    }

    /// This week against the one before, as a fraction (+0.12 is 12% more). Nil when there's
    /// nothing to compare with.
    var weekChange: Double? {
        guard let previousWeek, previousWeek > 600 else { return nil }
        return weekTotal / previousWeek - 1
    }

    static func make(_ usage: [String: [String: [Int: Double]]], ignored: Set<String> = UsageStore.ignoredApps,
                     now: Date = Date(), calendar: Calendar = .current,
                     typeOf: (String) -> AppType = { _ in .other }) -> ScreenTimeStats {
        var typeCache: [String: AppType] = [:]
        func kind(_ id: String) -> AppType {
            if let t = typeCache[id] { return t }
            let t = typeOf(id); typeCache[id] = t; return t
        }
        func key(_ d: Date) -> String {
            let c = calendar.dateComponents([.year, .month, .day], from: d)
            return String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
        }
        func apps(_ d: Date) -> [String: [Int: Double]] {
            (usage[key(d)] ?? [:]).filter { !ignored.contains($0.key) }
        }
        func total(_ d: Date) -> Double {
            apps(d).values.reduce(0) { $0 + $1.values.reduce(0, +) }
        }
        let start = calendar.startOfDay(for: now)
        let hour = calendar.component(.hour, from: now)
        let minute = Double(calendar.component(.minute, from: now))

        let todayApps = apps(now)
        var hourly = Array(repeating: 0.0, count: 24)
        for hours in todayApps.values { for (h, s) in hours where (0..<24).contains(h) { hourly[h] += s } }
        let rawHourly = hourly
        hourly = hourly.map { min($0, 3600) }
        var todayByType: [AppType: Double] = [:]
        for (id, hours) in todayApps {
            for (h, s) in hours where (0..<24).contains(h) {
                let f = rawHourly[h] > 3600 ? 3600 / rawHourly[h] : 1
                todayByType[kind(id), default: 0] += s * f
            }
        }
        var list: [App] = []
        for (id, hours) in todayApps {
            let seconds = hours.values.reduce(0, +)
            guard seconds >= 30 else { continue }
            // The busiest hour; on a tie, the earlier one.
            var peak = hour, best = -1.0
            for h in hours.keys.sorted() where hours[h]! > best { best = hours[h]!; peak = h }
            list.append(App(id: id, seconds: seconds, peakHour: peak, type: kind(id)))
        }
        list.sort { $0.seconds == $1.seconds ? $0.id < $1.id : $0.seconds > $1.seconds }

        // By this time of day on earlier days: the full hours before now, and the share of
        // this hour that has gone.
        var earlier: [Double] = []
        for back in 1...7 {
            guard let d = calendar.date(byAdding: .day, value: -back, to: start) else { continue }
            let a = apps(d)
            guard !a.isEmpty else { continue }
            var s = 0.0
            for hours in a.values {
                for (h, v) in hours where h < hour { s += v }
                s += (hours[hour] ?? 0) * minute / 60
            }
            earlier.append(s)
        }

        let week: [Day] = (0..<7).reversed().compactMap { back in
            guard let d = calendar.date(byAdding: .day, value: -back, to: start) else { return nil }
            return Day(date: d, seconds: back == 0 ? hourly.reduce(0, +) : total(d))
        }
        var weekByType = todayByType
        for back in 1...6 {
            guard let d = calendar.date(byAdding: .day, value: -back, to: start) else { continue }
            for (id, hours) in apps(d) { weekByType[kind(id), default: 0] += hours.values.reduce(0, +) }
        }
        func ranked(_ m: [AppType: Double]) -> [TypeTime] {
            AppType.allCases.compactMap { t in (m[t] ?? 0) > 0 ? TypeTime(type: t, seconds: m[t]!) : nil }
                .enumerated().sorted { $0.element.seconds == $1.element.seconds ? $0.offset < $1.offset : $0.element.seconds > $1.element.seconds }
                .map(\.element)
        }
        let before: [Double] = (7..<14).compactMap { back in
            calendar.date(byAdding: .day, value: -back, to: start).map(total)
        }
        let peak = hourly.indices.max { hourly[$0] == hourly[$1] ? $0 > $1 : hourly[$0] < hourly[$1] }

        return ScreenTimeStats(
            today: hourly.reduce(0, +),
            hourly: hourly,
            apps: list,
            usualByNow: earlier.isEmpty ? nil : earlier.reduce(0, +) / Double(earlier.count),
            week: week,
            previousWeek: before.contains { $0 > 0 } ? before.reduce(0, +) : nil,
            peakHour: (peak.map { hourly[$0] } ?? 0) > 0 ? peak : nil,
            todayTypes: ranked(todayByType),
            weekTypes: ranked(weekByType)
        )
    }

    /// Whole units shared out by largest remainder, so the parts add up to `whole` exactly
    /// (when the parts are not all zero). The result is in the order of `parts`.
    static func split(_ parts: [Double], into whole: Int) -> [Int] {
        let sum = parts.reduce(0, +)
        guard sum > 0, whole > 0 else { return parts.map { _ in 0 } }
        let exact = parts.map { $0 / sum * Double(whole) }
        var out = exact.map { Int($0.rounded(.down)) }
        var left = whole - out.reduce(0, +)
        let order = exact.indices.sorted {
            let a = exact[$0] - Double(out[$0]), b = exact[$1] - Double(out[$1])
            return a == b ? $0 < $1 : a > b
        }
        for i in order where left > 0 { out[i] += 1; left -= 1 }
        return out
    }

    /// "1 h 25 min", "40 min", "under a minute".
    static func words(_ seconds: Double) -> String {
        let m = Int(seconds / 60)
        if m < 1 { return "under a minute" }
        return m >= 60 ? (m % 60 == 0 ? "\(m / 60) h" : "\(m / 60) h \(m % 60) min") : "\(m) min"
    }

    /// "1 h 25", "40 min": for tight columns.
    static func short(_ seconds: Double) -> String {
        let m = Int(seconds / 60)
        return m >= 60 ? (m % 60 == 0 ? "\(m / 60) h" : "\(m / 60) h \(m % 60)") : "\(m) min"
    }

    /// "9 AM", "3 PM", "12 AM".
    static func hourName(_ h: Int) -> String {
        let h12 = h % 12 == 0 ? 12 : h % 12
        return "\(h12) \(h < 12 ? "AM" : "PM")"
    }
}
