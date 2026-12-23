import Foundation
import XCTest
@testable import GlanceKit

final class LogicTests: XCTestCase {
    private let ny = TimeZone(identifier: "America/New_York")!
    /// Tuesday Dec 22 2026, 9:13 PM in New York (already Wednesday in UTC).
    private let now = Date(timeIntervalSince1970: 1_797_991_980)

    func testAgo() {
        func t(_ s: Double) -> String { Format.ago(now.addingTimeInterval(-s), now: now) }
        XCTAssertEqual([t(5), t(60), t(3599), t(3600), t(86_400 * 2)], ["just now", "1m ago", "59m ago", "1h ago", "2d ago"])
        XCTAssertEqual(t(-30), "just now")  // phone clock slightly behind the server
    }

    func testSizes() {
        XCTAssertEqual(Format.bytes(0), "0 B")
        XCTAssertEqual(Format.bytes(1536 * 1024 * 1024), "1.5 GB")
        XCTAssertEqual(Format.bytes(122 * pow(1024, 3)), "122 GB")
        XCTAssertEqual(Format.bytes(14.5 * pow(1024, 4)), "14.50 TB")
        XCTAssertEqual(Format.bytes(-2048), "-2 KB")
        XCTAssertEqual(Format.rate(2.5 * 1_048_576), "2.5 MB/s")
        XCTAssertEqual(Format.rate(0), "0 KB/s")
    }

    func testDurations() {
        XCTAssertEqual(Format.uptime(86_400 * 11 + 5), "11 days")
        XCTAssertEqual(Format.uptime(3600), "1 hour")
        XCTAssertEqual(Format.position(502), "8:22")
        XCTAssertEqual(Format.position(3849), "1:04:09")
    }

    func testServerAddress() {
        func n(_ s: String) -> String? { ServerAddress.normalize(s)?.absoluteString }
        XCTAssertEqual(n(" dash.example.com/ "), "https://dash.example.com")
        XCTAssertEqual(n("10.0.0.5:9200"), "http://10.0.0.5:9200")
        XCTAssertEqual(n("http://172.16.0.5"), "http://172.16.0.5")
        for bad in ["", "http://dash.example.com", "http://10.evil.com", "http://10.0.0.5.evil.com",
                    "http://172.32.0.1", "ftp://10.0.0.5", "https://u:p@example.com", "a b"] {
            XCTAssertNil(n(bad), bad)
        }
    }

    func testDayGridUsesLocalDay() {
        let g = DayGrid(weeks: 3, now: now, timeZone: ny)
        XCTAssertEqual(g.days.count, 21)
        XCTAssertEqual(g.today, "2026-12-22")
        XCTAssertEqual(g.days.first?.key, "2026-12-21")
        XCTAssertEqual(g.days.last?.key, "2027-01-10")
        XCTAssertEqual(g.days.filter(\.isToday).map(\.number), [22])
        XCTAssertEqual(g.days.filter(\.isPast).map(\.number), [21])
    }

    func testDayGridOnSundayAndAcrossClockChange() {
        let sunday = DayGrid.date("2026-11-01", timeZone: ny)!.addingTimeInterval(3600 * 12)  // clocks go back
        let g = DayGrid(weeks: 2, now: sunday, timeZone: ny)
        XCTAssertEqual(g.days.first?.key, "2026-10-26")
        XCTAssertTrue(g.days[6].isToday)
        XCTAssertEqual(Set(g.days.map(\.key)).count, 14)
    }

    func testDayTitles() {
        func t(_ k: String) -> String { DayGrid.title(k, now: now, timeZone: ny) }
        XCTAssertEqual(["2026-12-21", "2026-12-22", "2026-12-23", "2026-12-25"].map(t),
                       ["Yesterday", "Today", "Tomorrow", "Friday, Dec 25"])
    }

    private func home(_ sections: String) throws -> HomePage {
        try Wire.decode(HomePage.self, from: Data("{\(sections)}".utf8))
    }

    func testAttentionOrderAndWording() throws {
        let h = try home(#"""
        "services":{"ok":true,"at":1,"error":null,"data":[
          {"name":"Photos","group":"View","icon":"x","url":"https://example.com","up":false,"ms":5,"down_since":1797991860,"home_only":false},
          {"name":"Files","group":"View","icon":"x","url":"https://example.com","up":true,"ms":5,"down_since":null,"home_only":false}]},
        "waiting":{"ok":true,"at":1,"error":null,"data":{"count":1,"first":"Pick a color"}},
        "updates":{"ok":true,"at":1,"error":null,"data":{"total":9,"counts":{"security":1,"needed":2},"generated":"","items":[]}},
        "health":{"ok":true,"at":1,"error":null,"data":[{"metric":"rhr","value":63,"low":57,"high":62,"average":60},{"metric":"new_one","value":1,"low":2,"high":3,"average":2}]}
        """#)
        let a = Attention.list(h, now: now)
        XCTAssertEqual(a.map(\.title), ["Photos is down", "agent task is waiting on you", "updates need attention",
                                        "Resting heart rate is up"])
        XCTAssertEqual(a.map(\.detail), ["Not answering, first seen 2m ago", "Pick a color", "1 security, 2 needed",
                                         "63 bpm, 3 above your average"])
        XCTAssertEqual(a.map(\.level), [.bad, .bad, .warn, .warn])
        XCTAssertEqual(a.last?.target, .metric("rhr"))
    }

    func testAttentionIsEmptyWhenNothingIsKnown() throws {
        XCTAssertEqual(Attention.list(try home(""), now: now), [])
    }

    func testMetricText() {
        XCTAssertEqual(MetricInfo.all["steps"]?.text(12_345), "12,345")
        XCTAssertEqual(MetricInfo.all["bodyfat"]?.text(18.04), "18.0%")
        XCTAssertEqual(MetricInfo.all["sleep"]?.text(7.25), "7.2 h")
    }
}
