import Foundation

/// One block of a page. The server keeps sending the last good data when a source breaks,
/// so `data` can be present while `ok` is false: show it, marked as old.
public struct Feed<T: Decodable & Sendable>: Decodable, Sendable {
    public let ok: Bool
    public let at: Date?
    public let data: T?
    public let error: String?

    public init(ok: Bool, at: Date?, data: T?, error: String?) {
        (self.ok, self.at, self.data, self.error) = (ok, at, data, error)
    }

    enum CodingKeys: String, CodingKey { case ok, at, data, error }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let ok = try c.decode(Bool.self, forKey: .ok)
        at = try c.decodeIfPresent(Date.self, forKey: .at)
        let sent = try c.decodeIfPresent(String.self, forKey: .error)
        do {
            data = try c.decodeIfPresent(T.self, forKey: .data)
            self.ok = ok
            error = sent
        } catch {
            // One block in an unexpected shape must not take the page down with it.
            data = nil
            self.ok = false
            self.error = "Update the app to see this"
        }
    }

    /// True when there is something to show but it is not current.
    public var isStale: Bool { !ok && data != nil }
}

extension KeyedDecodingContainer {
    /// Lets an app that is newer than the server load pages missing a block.
    func decode<T>(_ type: Feed<T>.Type, forKey key: Key) throws -> Feed<T> {
        try decodeIfPresent(type, forKey: key) ?? Feed(ok: false, at: nil, data: nil, error: "Not available yet")
    }
}

public struct Page<S: Decodable & Sendable>: Decodable, Sendable {
    public let page: String
    public let now: Date
    public let sections: S
}

public enum Wire {
    public static func decode<S: Decodable>(_ type: S.Type, from data: Data) throws -> S {
        let d = JSONDecoder()
        d.dateDecodingStrategy = .secondsSince1970
        return try d.decode(type, from: data)
    }
}

// MARK: Shared between pages

public struct Service: Decodable, Sendable, Identifiable {
    public let name, group, icon: String
    public let url: URL
    public let up: Bool
    public let ms: Int
    public let downSince: Date?
    public let homeOnly: Bool
    public var id: String { name }

    enum CodingKeys: String, CodingKey {
        case name, group, icon, url, up, ms
        case downSince = "down_since", homeOnly = "home_only"
    }
}

public struct Host: Decodable, Sendable {
    public struct History: Decodable, Sendable { public let cpu, ram: [Double?] }
    public let cpu, ram, uptime, cores, memory, running, stopped: Double
    public let range: String
    public let history: History
}

public struct Updates: Decodable, Sendable {
    public struct Item: Decodable, Sendable, Identifiable {
        public let name, level: String
        public let `where`, installed, newest: String?
        public var id: String { "\(name)|\(self.where ?? "")" }
    }
    public let total: Int
    public let counts: [String: Int]
    public let generated: String
    public let items: [Item]
}

public struct Sabnzbd: Decodable, Sendable {
    public let status, left, timeleft: String
    public let bps, items: Int
}

// MARK: Home

public struct Waiting: Decodable, Sendable {
    public let count: Int
    public let first: String?
}

public struct HealthFlag: Decodable, Sendable, Identifiable {
    public let metric: String
    public let value, low, high, average: Double
    public var id: String { metric }
}

public struct Weather: Decodable, Sendable {
    public struct Hour: Decodable, Sendable, Identifiable {
        public let t: Date
        public let temp: Int
        public let rain: Int?
        public var id: Date { t }
    }
    public let place, text: String
    public let temp, feels, code, high, low: Int
    public let hours: [Hour]
}

public struct TaskList: Decodable, Sendable {
    public struct Item: Decodable, Sendable, Identifiable {
        public let id, title: String
        public let project, date, time: String?
        public let priority: Int
        public let recurring, overdue: Bool
        public let url: URL?
    }
    public let active, overdueCount, undated: Int
    public let items: [Item]

    enum CodingKeys: String, CodingKey { case active, undated, items, overdueCount = "overdue_count" }
}

public struct Video: Decodable, Sendable, Identifiable {
    public let id, title, channel: String
    public let t: Date
    public let url: URL
}

public struct Post: Decodable, Sendable, Identifiable {
    public let title: String
    public let url: URL
    public let t: Date
    public var id: URL { url }
}

public struct HomePage: Decodable, Sendable {
    public struct Subreddit: Sendable, Identifiable {
        public let name: String
        public let posts: Feed<[Post]>
        public var id: String { name }
    }
    public let waiting: Feed<Waiting>
    public let updates: Feed<Updates>
    public let health: Feed<[HealthFlag]>
    public let services: Feed<[Service]>
    public let host: Feed<Host>
    public let weather: Feed<Weather>
    public let tasks: Feed<TaskList>
    public let videos: Feed<[Video]>
    /// The server decides which subreddits exist; they arrive as `r_<name>` blocks.
    public let subreddits: [Subreddit]

    struct Key: CodingKey {
        let stringValue: String
        var intValue: Int? { nil }
        init(_ s: String) { stringValue = s }
        init?(stringValue: String) { self.stringValue = stringValue }
        init?(intValue: Int) { nil }
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: Key.self)
        waiting = try c.decode(Feed<Waiting>.self, forKey: Key("waiting"))
        updates = try c.decode(Feed<Updates>.self, forKey: Key("updates"))
        health = try c.decode(Feed<[HealthFlag]>.self, forKey: Key("health"))
        services = try c.decode(Feed<[Service]>.self, forKey: Key("services"))
        host = try c.decode(Feed<Host>.self, forKey: Key("host"))
        weather = try c.decode(Feed<Weather>.self, forKey: Key("weather"))
        tasks = try c.decode(Feed<TaskList>.self, forKey: Key("tasks"))
        videos = try c.decode(Feed<[Video]>.self, forKey: Key("videos"))
        subreddits = try c.allKeys.filter { $0.stringValue.hasPrefix("r_") }
            .sorted { $0.stringValue < $1.stringValue }
            .map { Subreddit(name: String($0.stringValue.dropFirst(2)), posts: try c.decode(Feed<[Post]>.self, forKey: $0)) }
    }
}

// MARK: Media

public struct Playing: Decodable, Sendable, Identifiable {
    public let title, sub, user, player, state: String
    public let img: String?
    public let offset, duration: Int
    public var id: String { "\(user)|\(player)|\(title)|\(sub)" }
    public var progress: Double { duration > 0 ? min(1, max(0, Double(offset) / Double(duration))) : 0 }
}

public struct Recent: Decodable, Sendable, Identifiable {
    public let id, title, sub, summary: String
    public let img: String?
    public let episodes: Int
    public let t: Date
}

public struct Upcoming: Decodable, Sendable {
    public struct Item: Decodable, Sendable, Identifiable {
        public let date, time, title, code: String
        public let ready: Bool
        public var id: String { "\(date)|\(title)|\(code)" }
    }
    public let episodes, shows: Int
    public let items: [Item]
}

public struct Watched: Decodable, Sendable, Identifiable {
    public let title, sub, user: String
    public let img: String?
    public let t: Date
    public var id: String { "\(t.timeIntervalSince1970)|\(user)|\(title)" }
}

public struct Download: Decodable, Sendable, Identifiable {
    public let title, code: String
    public let files: Int
    public let t: Date
    public var id: String { title }
}

public struct Missing: Decodable, Sendable {
    public struct Item: Decodable, Sendable, Identifiable {
        public let title, code: String
        public let episode: String?
        public let t: Date?
        public var id: String { "\(title)|\(code)" }
    }
    public let total: Int
    public let items: [Item]
}

public struct LibraryCount: Decodable, Sendable, Identifiable {
    public let title: String
    public let count: Int
    public var id: String { title }
}

public struct MediaPage: Decodable, Sendable {
    public let playing: Feed<[Playing]>
    public let recent: Feed<[Recent]>
    public let upcoming: Feed<Upcoming>
    public let watched: Feed<[Watched]>
    public let downloads: Feed<[Download]>
    public let sabnzbd: Feed<Sabnzbd>
    public let missing: Feed<Missing>
    public let library: Feed<[LibraryCount]>
}

// MARK: Lab

public struct Guest: Decodable, Sendable, Identifiable {
    public struct History: Decodable, Sendable { public let cpu, ram, net: [Double?] }
    public let id, name, type, range: String
    public let cpu, used, size, cores, uptime: Double
    public let up: Bool
    public let history: History
    public var memoryPercent: Double { size > 0 ? 100 * used / size : 0 }
}

public struct Storage: Decodable, Sendable {
    public struct Pool: Decodable, Sendable, Identifiable {
        public let name: String
        public let used, total, delta: Double?
        public let percent: Double
        public let healthy: Bool
        public var id: String { name }
    }
    public struct Drive: Decodable, Sendable, Identifiable {
        public let name: String
        public let ok: Bool
        public let temp: Double?
        public var id: String { name }
    }
    public let pools: [Pool]
    public let drives: [Drive]
}

public struct DNSStats: Decodable, Sendable {
    public struct Bar: Decodable, Sendable, Identifiable {
        public let t: Date
        public let queries, blocked: Int
        public var id: Date { t }
    }
    public let queries, blockedDomains: Int
    public let blockedPercent: Double
    public let bars: [Bar]

    enum CodingKeys: String, CodingKey {
        case queries, bars
        case blockedDomains = "blocked_domains", blockedPercent = "blocked_percent"
    }
}

public struct Qbittorrent: Decodable, Sendable {
    public let downBps, upBps, seeding, downloading: Int
    enum CodingKeys: String, CodingKey { case seeding, downloading, downBps = "down_bps", upBps = "up_bps" }
}

public struct Immich: Decodable, Sendable {
    public let photos, videos: Int
    public let usage: Double
}

public struct BookmarkGroup: Decodable, Sendable, Identifiable {
    public struct Link: Decodable, Sendable, Identifiable {
        public let title: String
        public let url: URL
        public var id: URL { url }
    }
    public let title: String
    public let links: [Link]
    public var id: String { title }
}

public struct LabPage: Decodable, Sendable {
    public let services: Feed<[Service]>
    public let host: Feed<Host>
    public let guests: Feed<[Guest]>
    public let storage: Feed<Storage>
    public let updates: Feed<Updates>
    public let dns: Feed<DNSStats>
    public let sabnzbd: Feed<Sabnzbd>
    public let qbittorrent: Feed<Qbittorrent>
    public let immich: Feed<Immich>
    public let bookmarks: Feed<[BookmarkGroup]>
}

// MARK: Agents

public struct Board: Decodable, Sendable {
    public struct Card: Decodable, Sendable, Identifiable {
        public let id, title, body, note: String
        public let who, sub: String?
        public let since: Date?
        public let stale: Bool
        public let noteLabel: String
        enum CodingKeys: String, CodingKey { case id, title, body, note, who, sub, since, stale, noteLabel = "note_label" }
    }
    public struct Column: Decodable, Sendable, Identifiable {
        public let key, label: String
        public let count: Int
        public let cards: [Card]
        public var id: String { key }
    }
    public let generated: Date?
    public let columns: [Column]
}

public struct Usage: Decodable, Sendable {
    public struct Window: Decodable, Sendable, Identifiable {
        public let label, resetsLabel, resetsIn: String
        public let used: Double
        public var id: String { label }
        enum CodingKeys: String, CodingKey { case label, used, resetsLabel = "resets_label", resetsIn = "resets_in" }
    }
    public struct Agent: Decodable, Sendable, Identifiable {
        public let name: String
        public let h1, h24, w1: Double?
        public var id: String { name }
    }
    public struct Provider: Decodable, Sendable, Identifiable {
        public let name: String
        /// When the limits were pulled from the provider. Can be half an hour before the page was loaded.
        public let at: Date?
        public let error: String?
        public let windows: [Window]
        public let agents: [Agent]
        public var id: String { name }
    }
    public let generated: Date?
    public let providers: [Provider]
}

public struct AgentsPage: Decodable, Sendable {
    public let board: Feed<Board>
    public let usage: Feed<Usage>
}

// MARK: Health

public struct Training: Decodable, Sendable {
    public struct Day: Decodable, Sendable, Identifiable {
        public let day, name: String
        public var id: String { day }
    }
    public let weekday, name, note, tomorrow: String
    public let week: [Day]
}

public struct Metric: Decodable, Sendable {
    public let values, average, low, high: [Double?]
    public let latest: Double?
    public let latestIndex: Int?
    public let outside, hasBand: Bool
    enum CodingKeys: String, CodingKey {
        case values, average, low, high, latest, outside
        case latestIndex = "latest_index", hasBand = "has_band"
    }
}

public struct Metrics: Decodable, Sendable {
    public let dates: [String]
    public let hrv, rhr, sleep, steps, weight, bodyfat, spo2, resp: Metric
}

public struct Workout: Decodable, Sendable, Identifiable {
    public let date, name: String
    public let minutes, avgHR, zoneMinutes: Double?
    public var id: String { "\(date)|\(name)|\(minutes ?? 0)|\(avgHR ?? 0)" }
    enum CodingKeys: String, CodingKey { case date, name, minutes, avgHR = "avg_hr", zoneMinutes = "zone_minutes" }
}

public struct HealthSync: Decodable, Sendable {
    public struct Gap: Decodable, Sendable, Identifiable {
        public let date: String
        public let missing: [String]
        public var id: String { date }
    }
    public let synced: Date?
    public let status: String
    public let gaps: [Gap]
}

public struct HealthPage: Decodable, Sendable {
    public let training: Feed<Training>
    public let metrics: Feed<Metrics>
    public let workouts: Feed<[Workout]>
    public let sync: Feed<HealthSync>
}
