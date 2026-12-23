import Foundation
import XCTest
@testable import GlanceKit

final class ModelsTests: XCTestCase {
    private func decode<T: Decodable>(_ type: T.Type, _ json: String) throws -> T {
        try Wire.decode(type, from: Data(json.utf8))
    }

    func testStaleFeedKeepsItsDataAndTime() throws {
        let f = try decode(Feed<Waiting>.self, #"{"ok":false,"at":100,"data":{"count":2,"first":"A"},"error":"Not answering"}"#)
        XCTAssertTrue(f.isStale)
        XCTAssertEqual(f.data?.count, 2)
        XCTAssertEqual(f.at, Date(timeIntervalSince1970: 100))
        XCTAssertEqual(f.error, "Not answering")
    }

    func testFailedFeedWithoutDataIsNotStale() throws {
        let f = try decode(Feed<Waiting>.self, #"{"ok":false,"at":null,"data":null,"error":"Not answering"}"#)
        XCTAssertFalse(f.isStale)
        XCTAssertNil(f.data)
    }

    func testOneChangedBlockLeavesTheRest() throws {
        let p = try decode(Page<AgentsPage>.self, #"""
        {"page":"agents","now":5,"sections":{
          "board":{"ok":true,"at":1,"data":{"columns":"surprise"},"error":null},
          "usage":{"ok":true,"at":1,"data":{"generated":1,"providers":[]},"error":null}}}
        """#)
        XCTAssertFalse(p.sections.board.ok)
        XCTAssertEqual(p.sections.board.error, "Update the app to see this")
        XCTAssertTrue(p.sections.usage.ok)
    }

    func testMissingBlockLoads() throws {
        let p = try decode(Page<AgentsPage>.self, #"{"page":"agents","now":5,"sections":{}}"#)
        XCTAssertEqual(p.sections.board.error, "Not available yet")
    }

    func testSubredditsComeFromTheServer() throws {
        let p = try decode(Page<HomePage>.self, #"""
        {"page":"home","now":5,"sections":{
          "r_zebra_talk":{"ok":false,"at":null,"data":null,"error":"No"},
          "r_apples":{"ok":true,"at":1,"data":[{"title":"T","url":"https://example.com/1","t":3}],"error":null}}}
        """#)
        XCTAssertEqual(p.sections.subreddits.map(\.name), ["apples", "zebra_talk"])
        XCTAssertEqual(p.sections.subreddits[0].posts.data?.first?.title, "T")
    }

    func testMetricGaps() throws {
        let m = try decode(Metric.self, #"{"values":[null,61.5,60],"average":[],"low":[58],"high":[62],"latest":60,"latest_index":2,"outside":false,"has_band":true}"#)
        XCTAssertEqual(m.values, [nil, 61.5, 60])
        XCTAssertEqual(m.latestIndex, 2)
    }

    /// Decodes real server output. Only runs when LIVE_PAGES points at a folder of `<page>.json`,
    /// so no private data is needed (or stored) here.
    func testLivePages() throws {
        guard let dir = ProcessInfo.processInfo.environment["LIVE_PAGES"] else { throw XCTSkip("LIVE_PAGES not set") }
        try checkPages { try Data(contentsOf: URL(fileURLWithPath: "\(dir)/\($0).json")) }
    }

    /// The made-up pages used by UI tests must match the models, with every block present.
    func testDemoPages() throws {
        let dir = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("../../../App/Resources")
        try checkPages { DemoData.expand(try Data(contentsOf: dir.appendingPathComponent("demo-\($0).json"))) }
    }

    func testDemoTimes() {
        let now = Date(timeIntervalSince1970: 1_797_991_980)  // Dec 22 2026, 9:13 PM in New York
        let out = DemoData.expand(Data(#"["@t-120","@d+1","@d0","a@b"]"#.utf8), now: now, timeZone: TimeZone(identifier: "America/New_York")!)
        XCTAssertEqual(String(decoding: out, as: UTF8.self), #"[1797991860,"2026-12-23","2026-12-22","a@b"]"#)
    }

    private func checkPages(_ load: (String) throws -> Data) throws {
        func check<S: Decodable & Sendable>(_ name: String, _ type: S.Type) throws {
            let page = try Wire.decode(Page<S>.self, from: load(name))
            for child in Mirror(reflecting: page.sections).children {
                guard let feed = child.value as? any AnyFeed else { continue }
                XCTAssertTrue(feed.ok, "\(name).\(child.label ?? "?"): \(feed.error ?? "")")
            }
        }
        try check("home", HomePage.self)
        try check("media", MediaPage.self)
        try check("lab", LabPage.self)
        try check("agents", AgentsPage.self)
        try check("health", HealthPage.self)
    }
}

private protocol AnyFeed { var ok: Bool { get }; var error: String? { get } }
extension Feed: AnyFeed {}
