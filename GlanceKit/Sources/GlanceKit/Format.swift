import Foundation

/// Text formatting shared by every screen.
public enum Format {
    public static func ago(_ date: Date, now: Date = Date()) -> String {
        let s = max(0, now.timeIntervalSince(date))
        if s < 60 { return "just now" }
        if s < 3600 { return "\(Int(s / 60))m ago" }
        if s < 86_400 { return "\(Int(s / 3600))h ago" }
        return "\(Int(s / 86_400))d ago"
    }

    public static func decimal(_ x: Double, _ places: Int) -> String {
        String(format: "%.\(places)f", locale: Locale(identifier: "en_US_POSIX"), x)
    }

    /// 1024-based, matching what the servers themselves report.
    public static func bytes(_ b: Double) -> String {
        let units = ["B", "KB", "MB", "GB", "TB"]
        var v = abs(b), i = 0
        while v >= 1024, i < units.count - 1 { v /= 1024; i += 1 }
        let places = i < 3 || v >= 100 ? 0 : (i == 4 ? 2 : 1)
        return "\(b < 0 ? "-" : "")\(decimal(v, places)) \(units[i])"
    }

    public static func rate(_ bytesPerSecond: Double) -> String {
        let mb = bytesPerSecond / 1_048_576
        return mb >= 1 ? "\(decimal(mb, 1)) MB/s" : "\(decimal(bytesPerSecond / 1024, 0)) KB/s"
    }

    public static func uptime(_ seconds: Double) -> String {
        func plural(_ n: Int, _ unit: String) -> String { "\(n) \(unit)\(n == 1 ? "" : "s")" }
        if seconds >= 86_400 { return plural(Int(seconds / 86_400), "day") }
        if seconds >= 3600 { return plural(Int(seconds / 3600), "hour") }
        return plural(Int(seconds / 60), "minute")
    }

    /// Playback position, "8:22" or "1:04:09".
    public static func position(_ seconds: Int) -> String {
        let s = max(0, seconds)
        let tail = String(format: "%02d", s % 60)
        return s >= 3600 ? "\(s / 3600):\(String(format: "%02d", s / 60 % 60)):\(tail)" : "\(s / 60):\(tail)"
    }
}

/// Turns what the user typed into a base URL. Plain http is only allowed for addresses inside the home.
public enum ServerAddress {
    public static func normalize(_ text: String) -> URL? {
        var t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        while t.hasSuffix("/") { t.removeLast() }
        guard !t.isEmpty, !t.contains(where: \.isWhitespace) else { return nil }
        if !t.contains("://") {
            let host = t.prefix { $0 != ":" && $0 != "/" }
            t = (isPrivate(String(host)) ? "http://" : "https://") + t
        }
        guard let u = URL(string: t), let host = u.host, !host.isEmpty, u.user == nil, u.query == nil else { return nil }
        switch u.scheme?.lowercased() {
        case "https": return u
        case "http": return isPrivate(host) ? u : nil
        default: return nil
        }
    }

    static func isPrivate(_ host: String) -> Bool {
        if host == "localhost" || host.hasSuffix(".local") { return true }
        let p = host.split(separator: ".", omittingEmptySubsequences: false).compactMap { UInt8($0) }
        guard p.count == 4, host.split(separator: ".").count == 4 else { return false }
        return p[0] == 10 || p[0] == 127 || (p[0] == 192 && p[1] == 168) || (p[0] == 172 && (16...31).contains(p[1]))
    }
}

/// Dates in the feed are plain "yyyy-MM-dd" days, so the calendar works on those strings.
public struct DayGrid: Sendable {
    public struct Day: Sendable, Identifiable, Equatable {
        public let key: String
        public let number: Int
        public let date: Date
        public let isToday, isPast: Bool
        public var id: String { key }
    }
    public let days: [Day]
    public let today: String

    /// Whole Monday-first weeks, starting with the week that contains `now`.
    public init(weeks: Int, now: Date = Date(), timeZone: TimeZone = .current) {
        let cal = Self.calendar(timeZone)
        let start = cal.startOfDay(for: now)
        let back = (cal.component(.weekday, from: start) + 5) % 7
        let todayKey = Self.key(start, cal)
        today = todayKey
        days = (0..<weeks * 7).compactMap { i in
            guard let d = cal.date(byAdding: .day, value: i - back, to: start) else { return nil }
            return Day(key: Self.key(d, cal), number: cal.component(.day, from: d), date: d,
                       isToday: i == back, isPast: i < back)
        }
    }

    /// "Today", "Tomorrow", "Yesterday" or "Friday, Dec 25".
    public static func title(_ key: String, now: Date = Date(), timeZone: TimeZone = .current) -> String {
        let cal = calendar(timeZone)
        guard let d = date(key, timeZone: timeZone) else { return key }
        switch cal.dateComponents([.day], from: cal.startOfDay(for: now), to: d).day {
        case 0: return "Today"
        case 1: return "Tomorrow"
        case -1: return "Yesterday"
        default:
            let f = DateFormatter()
            f.locale = Locale(identifier: "en_US")
            f.calendar = cal
            f.timeZone = timeZone
            f.dateFormat = "EEEE, MMM d"
            return f.string(from: d)
        }
    }

    public static func date(_ key: String, timeZone: TimeZone = .current) -> Date? {
        let p = key.split(separator: "-").compactMap { Int($0) }
        guard p.count == 3 else { return nil }
        return calendar(timeZone).date(from: DateComponents(year: p[0], month: p[1], day: p[2]))
    }

    static func key(daysFromToday n: Int, now: Date, timeZone: TimeZone) -> String {
        let cal = calendar(timeZone)
        return key(cal.date(byAdding: .day, value: n, to: cal.startOfDay(for: now)) ?? now, cal)
    }

    private static func calendar(_ tz: TimeZone) -> Calendar {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = tz
        return c
    }

    private static func key(_ d: Date, _ cal: Calendar) -> String {
        let c = cal.dateComponents([.year, .month, .day], from: d)
        return String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
    }
}
