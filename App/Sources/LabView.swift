import GlanceKit
import SwiftUI

private let ranges = [("1h", "1 hour", 3600.0), ("24h", "24 hours", 86_400.0), ("1w", "1 week", 604_800.0)]

struct LabView: View {
    @Environment(Store.self) private var store
    @Environment(Router.self) private var router
    @AppStorage("range") private var range = "24h"
    @State private var point: Int?
    @State private var bar: Int?
    @State private var allGuests = false
    @State private var service: Service?
    @State private var guest: Guest?

    var body: some View {
        Screen(title: "Lab", loader: store.lab, every: 30, range: range, jump: router.jump(for: .lab)) { page in
            SectionTitle("Services", note: page?.services.data.map(serviceNote)).id("services")
            FeedView(feed: page?.services) { grid($0) }
            SectionTitle("Proxmox", note: page?.host.data.map { "\(Int($0.running)) running, \(Int($0.stopped)) stopped" })
            Picker("Time range", selection: $range) { ForEach(ranges, id: \.0) { Text($0.1).tag($0.0) } }
                .pickerStyle(.segmented).padding(.bottom, 12)
            FeedView(feed: page?.host) { host($0) }
            FeedView(feed: page?.guests) { guests($0) }.padding(.top, 10)
            SectionTitle("Storage")
            FeedView(feed: page?.storage) { storage($0) }
            SectionTitle("Updates", note: page?.updates.data.map { "\($0.total) tracked" }).id("updates")
            FeedView(feed: page?.updates) { updates($0) }
            SectionTitle("DNS", note: "Last 24 hours")
            FeedView(feed: page?.dns) { dns($0) }
            SectionTitle("Downloaders")
            HStack(alignment: .top, spacing: 10) {
                FeedView(feed: page?.sabnzbd) { s in
                    tile("SABnzbd", s.bps > 0 ? Format.rate(Double(s.bps)) : s.status, s.items == 0 ? "Queue is empty" : "\(s.items) items, \(s.left) left")
                }
                FeedView(feed: page?.qbittorrent) { q in
                    tile("qBittorrent", Format.rate(Double(q.downBps)), "\(q.downloading) downloading, \(q.seeding) seeding")
                }
            }
            SectionTitle("Immich")
            FeedView(feed: page?.immich) { i in
                Card { Numbers(items: [("Photos", i.photos.formatted()), ("Videos", i.videos.formatted()), ("Used", Format.bytes(i.usage))]) }
            }
            SectionTitle("Bookmarks")
            FeedView(feed: page?.bookmarks) { bookmarks($0) }
        }
        .onChange(of: range) { point = nil }
        .sheet(item: $service) { details($0) }
        .sheet(item: $guest) { GuestSheet(guest: $0) }
    }

    // MARK: Services

    private func serviceNote(_ s: [Service]) -> String {
        let down = s.filter { !$0.up }.count
        return down == 0 ? "All up" : "\(down) down"
    }

    private func grid(_ services: [Service]) -> some View {
        Card(padding: 10) {
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 4), count: 4), spacing: 6) {
                ForEach(services) { s in
                    Button { service = s } label: {
                        VStack(spacing: 6) {
                            icon(s, size: 46)
                            Text(s.name).font(.caption).lineLimit(1).minimumScaleFactor(0.8)
                        }
                        .padding(.vertical, 8).frame(maxWidth: .infinity)
                    }
                    .buttonStyle(Press())
                    .accessibilityLabel("\(s.name), \(s.up ? "up" : "down")")
                }
            }
        }
    }

    private func icon(_ s: Service, size: CGFloat) -> some View {
        RemoteImage(kind: "icon", ref: s.icon, width: 128, mode: .fit)
            .padding(size * 0.2).frame(width: size, height: size)
            .background(Theme.raised, in: RoundedRectangle(cornerRadius: size * 0.28, style: .continuous))
            .overlay(alignment: .topTrailing) {
                Circle().fill(s.up ? Theme.good : Theme.bad).frame(width: 10, height: 10)
                    .overlay(Circle().stroke(Theme.card, lineWidth: 2)).offset(x: 2, y: -2)
            }
    }

    private func details(_ s: Service) -> some View {
        SheetFrame {
            HStack(spacing: 14) {
                icon(s, size: 54)
                VStack(alignment: .leading, spacing: 3) {
                    Text(s.name).font(.title2.weight(.semibold))
                    Text(s.up ? "Up, answered in \(s.ms) ms" : "Not answering\(s.downSince.map { ", first seen \(Format.ago($0))" } ?? "")")
                        .font(.subheadline).foregroundStyle(s.up ? Theme.sub : Theme.bad)
                }
            }
            OpenButton(title: "Open \(s.name)", url: s.url).padding(.top, 22)
            if s.homeOnly {
                Text("This one only opens when you're at home.").font(.footnote).foregroundStyle(Theme.sub).padding(.top, 12)
            }
        }
    }

    // MARK: Proxmox

    private func host(_ h: Host) -> some View {
        let i = point.flatMap { h.history.cpu.indices.contains($0) ? $0 : nil }
        let span = ranges.first { $0.0 == h.range }?.2 ?? 86_400
        let cpu: Double? = if let i { h.history.cpu[i] } else { h.cpu }
        let ram: Double? = if let i { h.history.ram.indices.contains(i) ? h.history.ram[i] : nil } else { h.ram }
        return Card {
            HStack(alignment: .top, spacing: 26) {
                legend("CPU", cpu, Theme.teal)
                legend("RAM", ram, Theme.accent)
                Spacer(minLength: 0)
                VStack(alignment: .trailing, spacing: 2) {
                    if let i {
                        let back = Double(h.history.cpu.count - 1 - i) / Double(max(1, h.history.cpu.count - 1)) * span
                        Text(Date(timeIntervalSinceNow: -back).formatted(date: h.range == "1w" ? .abbreviated : .omitted, time: .shortened))
                    } else {
                        Text("Up \(Format.uptime(h.uptime))")
                        Text("\(Int(h.cores)) cores, \(Format.bytes(h.memory))")
                    }
                }
                .font(.footnote).monospacedDigit().foregroundStyle(Theme.sub).multilineTextAlignment(.trailing)
            }
            Graph(values: h.history.cpu, second: h.history.ram, bounds: 0...100, height: 118,
                  label: "Processor \(Int(h.cpu)) percent, memory \(Int(h.ram)) percent", selected: $point)
                .padding(.top, 14)
        }
    }

    private func legend(_ name: String, _ value: Double?, _ color: Color) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 6) { Circle().fill(color).frame(width: 8, height: 8); Text(name).font(.footnote).foregroundStyle(Theme.sub) }
            Text(value.map { "\(Int($0.rounded()))%" } ?? "–").font(.title.weight(.semibold)).monospacedDigit()
        }
        .accessibilityElement(children: .combine)
    }

    private func guests(_ all: [Guest]) -> some View {
        Card(padding: 12) {
            Divided(data: allGuests ? all : Array(all.prefix(6))) { g in
                Button { guest = g } label: {
                    HStack(spacing: 12) {
                        TwoLines(title: g.name, detail: g.up ? "\(Int(g.cpu.rounded()))% CPU, \(Format.bytes(g.used))" : "Stopped")
                        Spacer(minLength: 0)
                        if g.up {
                            Spark(values: g.history.cpu).frame(width: 64, height: 24)
                            VStack(alignment: .trailing, spacing: 4) {
                                Text("\(Int(g.memoryPercent.rounded()))%").font(.footnote).monospacedDigit().foregroundStyle(Theme.sub)
                                Meter(percent: g.memoryPercent, color: g.memoryPercent > 75 ? Theme.warn : Theme.teal, height: 5)
                            }
                            .frame(width: 58)
                            .accessibilityLabel("Memory \(Int(g.memoryPercent.rounded())) percent")
                        }
                    }
                    .opacity(g.up ? 1 : 0.55)
                }
                .buttonStyle(Press())
                .accessibilityIdentifier("guest-\(g.id)")
            }
            if all.count > 6 {
                Button(allGuests ? "Show fewer" : "Show all \(all.count)") { withAnimation(.snappy) { allGuests.toggle() } }
                    .font(.body.weight(.medium)).foregroundStyle(Theme.teal).frame(maxWidth: .infinity, minHeight: 46)
            }
        }
    }

    // MARK: Storage, updates, DNS

    private func storage(_ s: Storage) -> some View {
        Card {
            ForEach(s.pools) { p in
                VStack(alignment: .leading, spacing: 7) {
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Text(p.name).fontWeight(.medium)
                        Text(poolText(p)).font(.footnote).foregroundStyle(p.healthy ? Theme.sub : Theme.bad).lineLimit(1).minimumScaleFactor(0.8)
                        Spacer(minLength: 4)
                        Text("\(Int(p.percent.rounded()))%").monospacedDigit()
                    }
                    Meter(percent: p.percent, color: !p.healthy ? Theme.bad : p.percent > 75 ? Theme.warn : Theme.teal)
                }
                .padding(.vertical, 9)
                .accessibilityElement(children: .combine)
            }
            Text(driveText(s.drives)).font(.footnote)
                .foregroundStyle(s.drives.allSatisfy(\.ok) ? Theme.sub : Theme.bad).padding(.top, 10)
        }
    }

    private func poolText(_ p: Storage.Pool) -> String {
        if !p.healthy { return "Needs attention" }
        guard let used = p.used, let total = p.total else { return "" }
        let growth = p.delta.flatMap { abs($0) >= 100 * 1_048_576 ? ", \($0 > 0 ? "+" : "")\(Format.bytes($0)) today" : nil } ?? ""
        return "\(Format.bytes(used)) of \(Format.bytes(total))\(growth)"
    }

    private func driveText(_ d: [Storage.Drive]) -> String {
        let bad = d.filter { !$0.ok }.map(\.name)
        let warmest = d.compactMap(\.temp).max().map { ", warmest is \(Int($0))°C" } ?? ""
        return bad.isEmpty ? "\(d.count) drives healthy\(warmest)" : "Failing drive: \(bad.joined(separator: ", "))"
    }

    private func updates(_ u: Updates) -> some View {
        let kinds: [String: (String, Color)] = ["security": ("Security", Theme.bad), "needed": ("Needed", Theme.warn), "major": ("Major", Theme.blue)]
        let shown = u.items.filter { kinds[$0.level] != nil }
        return Card {
            Divided(data: shown) { i in
                HStack(spacing: 12) {
                    Circle().fill(kinds[i.level]?.1 ?? Theme.sub).frame(width: 8, height: 8).accessibilityHidden(true)
                    TwoLines(title: i.name, detail: [i.installed, i.newest].compactMap { $0 }.joined(separator: " → "))
                    Spacer(minLength: 0)
                    Text(kinds[i.level]?.0 ?? "").font(.footnote).foregroundStyle(Theme.sub)
                }
            }
            Text("\(shown.isEmpty ? "Nothing urgent. " : "")\(u.counts["optional"] ?? 0) optional updates")
                .font(.footnote).foregroundStyle(Theme.sub).padding(.top, 8)
        }
    }

    private func dns(_ d: DNSStats) -> some View {
        let b = bar.flatMap { d.bars.indices.contains($0) ? d.bars[$0] : nil }
        return Card {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 2) {
                    Text((b?.queries ?? d.queries).formatted()).font(.title.weight(.semibold)).monospacedDigit()
                    Text(b.map { "\($0.t.formatted(.dateTime.hour())), \(100 * $0.blocked / max(1, $0.queries))% blocked" }
                         ?? "queries, \(Int(d.blockedPercent.rounded()))% blocked").font(.footnote).foregroundStyle(Theme.sub)
                }
                Spacer()
                Text("\(d.blockedDomains.formatted())\nblocked domains").font(.footnote).foregroundStyle(Theme.sub).multilineTextAlignment(.trailing)
            }
            Graph(values: d.bars.map { Double($0.queries) }, bars: true, height: 92,
                  label: "Queries over the last 24 hours, \(d.queries) in total", selected: $bar)
                .padding(.top, 14)
        }
    }

    private func tile(_ name: String, _ value: String, _ detail: String) -> some View {
        Card(padding: 14) {
            Text(name).font(.footnote).foregroundStyle(Theme.sub)
            Text(value).font(.title3.weight(.semibold)).monospacedDigit().padding(.vertical, 4)
            Text(detail).font(.footnote).foregroundStyle(Theme.sub).lineLimit(2, reservesSpace: true)
        }
        .accessibilityElement(children: .combine)
    }

    private func bookmarks(_ groups: [BookmarkGroup]) -> some View {
        Card(padding: 12) {
            ForEach(groups) { g in
                DisclosureGroup {
                    ForEach(g.links) { l in
                        Link(destination: l.url) { Text(l.title).frame(maxWidth: .infinity, minHeight: 44, alignment: .leading) }
                            .foregroundStyle(Theme.teal)
                    }
                } label: {
                    HStack {
                        Text(g.title)
                        Spacer()
                        Text("\(g.links.count)").font(.footnote).foregroundStyle(Theme.sub)
                    }
                    .frame(minHeight: 44)
                }
                .tint(Theme.sub)
            }
        }
    }
}

struct OpenButton: View {
    let title: String
    let url: URL
    @Environment(\.openURL) private var openURL

    var body: some View { MainButton(title: title) { openURL(url) } }
}

struct GuestSheet: View {
    let guest: Guest
    @State private var cpu: Int?
    @State private var ram: Int?
    @State private var net: Int?

    var body: some View {
        SheetFrame {
            Text(guest.name).font(.title2.weight(.semibold))
            Text("\(guest.type) \(guest.id), \(Int(guest.cores)) cores, \(guest.up ? "up \(Format.uptime(guest.uptime))" : "stopped")")
                .font(.subheadline).foregroundStyle(Theme.sub).padding(.top, 4)
            row("CPU", guest.history.cpu, $cpu, Theme.teal) { "\(Format.decimal($0, 1))%" }
            row("RAM of \(Format.bytes(guest.size))", guest.history.ram, $ram, Theme.accent) { "\(Format.decimal($0, 0))%" }
            row("Network", guest.history.net, $net, Theme.blue) { Format.rate($0) }
            Text("Last \(["1h": "hour", "24h": "24 hours", "1w": "week"][guest.range] ?? guest.range)")
                .font(.footnote).foregroundStyle(Theme.sub).padding(.top, 14)
        }
    }

    @ViewBuilder private func row(_ name: String, _ v: [Double?], _ sel: Binding<Int?>, _ color: Color,
                                  _ text: (Double) -> String) -> some View {
        if v.contains(where: { $0 != nil }) {
            let newest: Double? = v.compactMap { $0 }.last
            let shown: Double? = sel.wrappedValue.flatMap { v.indices.contains($0) ? v[$0] : nil } ?? newest
            HStack {
                Text(name).font(.footnote).foregroundStyle(Theme.sub)
                Spacer()
                Text(shown.map(text) ?? "–").fontWeight(.semibold).monospacedDigit()
            }
            .padding(.top, 20).padding(.bottom, 8)
            Graph(values: v, color: color, bounds: 0...max(1, (v.compactMap { $0 }.max() ?? 1) * 1.1), height: 70,
                  label: "\(name), now \(shown.map(text) ?? "unknown")", selected: sel)
        }
    }
}
