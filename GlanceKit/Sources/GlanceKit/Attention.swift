import Foundation

/// The "needs you" list at the top of Home: only things worth acting on, worst first.
public struct Attention: Sendable, Identifiable, Equatable {
    public enum Level: Sendable { case bad, warn }
    public enum Target: Sendable, Equatable { case services, blocked, updates, metric(String) }

    public let id: String
    public let level: Level
    public let badge: String?  // nil: the app draws a symbol
    public let title, detail: String
    public let target: Target

    public static func list(_ home: HomePage, now: Date = Date()) -> [Attention] {
        var out: [Attention] = []
        for s in home.services.data ?? [] where !s.up {
            let since = s.downSince.map { "Not answering, first seen \(Format.ago($0, now: now))" }
            out.append(.init(id: "down-\(s.name)", level: .bad, badge: nil, title: "\(s.name) is down",
                             detail: since ?? "Not answering", target: .services))
        }
        if let w = home.waiting.data, w.count > 0 {
            out.append(.init(id: "blocked", level: .bad, badge: "\(w.count)",
                             title: w.count == 1 ? "agent task is waiting on you" : "agent tasks are waiting on you",
                             detail: w.first ?? "", target: .blocked))
        }
        if let c = home.updates.data?.counts {
            let security = c["security"] ?? 0, needed = c["needed"] ?? 0
            if security + needed > 0 {
                let parts = [security > 0 ? "\(security) security" : nil, needed > 0 ? "\(needed) needed" : nil]
                out.append(.init(id: "updates", level: security > 0 ? .bad : .warn, badge: "\(security + needed)",
                                 title: security + needed == 1 ? "update needs attention" : "updates need attention",
                                 detail: parts.compactMap { $0 }.joined(separator: ", "), target: .updates))
            }
        }
        for f in home.health.data ?? [] {
            guard let m = MetricInfo.all[f.metric] else { continue }
            let up = f.value > f.high
            let gap = abs(f.value - f.average)
            out.append(.init(id: "health-\(f.metric)", level: .warn, badge: nil, title: "\(m.name) is \(up ? "up" : "down")",
                             detail: "\(m.text(f.value)), \(m.number(gap)) \(up ? "above" : "below") your average",
                             target: .metric(f.metric)))
        }
        return out
    }
}

/// Names, units and precision for the health numbers.
public struct MetricInfo: Sendable, Identifiable {
    public let id, name, unit: String
    public let places: Int

    public static let ordered: [MetricInfo] = [
        .init(id: "hrv", name: "HRV", unit: "ms", places: 0),
        .init(id: "rhr", name: "Resting heart rate", unit: "bpm", places: 0),
        .init(id: "sleep", name: "Sleep", unit: "h", places: 1),
        .init(id: "steps", name: "Steps", unit: "", places: 0),
        .init(id: "weight", name: "Weight", unit: "lb", places: 1),
        .init(id: "bodyfat", name: "Body fat", unit: "%", places: 1),
        .init(id: "spo2", name: "Blood oxygen", unit: "%", places: 1),
        .init(id: "resp", name: "Breathing rate", unit: "/min", places: 1),
    ]
    public static let all = Dictionary(uniqueKeysWithValues: ordered.map { ($0.id, $0) })

    public func number(_ v: Double) -> String {
        guard places == 0 else { return Format.decimal(v, places) }
        let f = NumberFormatter()
        f.locale = Locale(identifier: "en_US")
        f.numberStyle = .decimal
        f.maximumFractionDigits = 0
        return f.string(from: NSNumber(value: v)) ?? Format.decimal(v, 0)
    }

    public func text(_ v: Double) -> String {
        unit.isEmpty ? number(v) : number(v) + (unit == "%" || unit.hasPrefix("/") ? unit : " " + unit)
    }
}

extension Metrics {
    public subscript(id: String) -> Metric? {
        switch id {
        case "hrv": return hrv
        case "rhr": return rhr
        case "sleep": return sleep
        case "steps": return steps
        case "weight": return weight
        case "bodyfat": return bodyfat
        case "spo2": return spo2
        case "resp": return resp
        default: return nil
        }
    }
}
