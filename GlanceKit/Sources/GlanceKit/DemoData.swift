import Foundation

/// Demo pages store times relative to now so they never look old:
/// `"@t-120"` becomes a timestamp two minutes ago, `"@d+1"` becomes tomorrow's date.
public enum DemoData {
    public static func expand(_ data: Data, now: Date = Date(), timeZone: TimeZone = .current) -> Data {
        var parts = String(decoding: data, as: UTF8.self).components(separatedBy: "\"@")
        for i in parts.indices.dropFirst() {
            guard let end = parts[i].firstIndex(of: "\""), let kind = parts[i].first,
                  let n = Int(parts[i][parts[i].index(after: parts[i].startIndex)..<end]) else { continue }
            let rest = parts[i][parts[i].index(after: end)...]
            parts[i] = kind == "t" ? "\(Int(now.timeIntervalSince1970) + n)\(rest)"
                : "\"\(DayGrid.key(daysFromToday: n, now: now, timeZone: timeZone))\"\(rest)"
        }
        return Data(parts.joined().utf8)
    }
}
