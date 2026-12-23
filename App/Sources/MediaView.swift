import GlanceKit
import SwiftUI

struct MediaView: View {
    @Environment(Store.self) private var store
    @Environment(Router.self) private var router
    @State private var day: String?
    @State private var open: Recent?

    var body: some View {
        Screen(title: "Media", loader: store.media, every: 15, jump: router.jump(for: .media)) { page in
            FeedView(feed: page?.playing) { playing($0) }
            SectionTitle("Recently added")
            FeedView(feed: page?.recent) { items in
                Shelf { ForEach(items) { r in Button { open = r } label: { poster(r) }.buttonStyle(Press()) } }
            }
            SectionTitle("Upcoming", note: page?.upcoming.data.map { "\($0.episodes) episodes, \($0.shows) shows" })
            FeedView(feed: page?.upcoming) { upcoming($0) }
            SectionTitle("Recently watched")
            FeedView(feed: page?.watched) { items in
                Shelf {
                    ForEach(items) { x in
                        WideTile(kind: "plex", ref: x.img, title: x.title,
                                 lines: [x.sub, x.user.isEmpty ? Format.ago(x.t) : "\(x.user), \(Format.ago(x.t))"])
                    }
                }
            }
            SectionTitle("Downloads", note: page?.sabnzbd.data.map(queue))
            FeedView(feed: page?.downloads) { downloads($0) }
            SectionTitle("Missing", note: page?.missing.data.map { "\($0.total) aired episodes" })
            FeedView(feed: page?.missing) { m in
                Card {
                    Divided(data: m.items) { x in
                        TwoLines(title: x.title, detail: [x.code, x.episode].compactMap { $0 }.joined(separator: ", "))
                    }
                }
            }
            SectionTitle("Library")
            FeedView(feed: page?.library) { items in Card { Numbers(items: items.map { ($0.title, $0.count.formatted()) }) } }
        }
        .sheet(item: $open) { details($0) }
    }

    private func queue(_ s: Sabnzbd) -> String {
        s.items == 0 ? "Queue is empty" : "\(s.items) in queue, \(Format.rate(Double(s.bps)))"
    }

    @ViewBuilder private func playing(_ items: [Playing]) -> some View {
        if items.isEmpty {
            Card { Text("Nothing is playing right now.").foregroundStyle(Theme.sub) }
        }
        ForEach(items) { p in
            ZStack(alignment: .bottomLeading) {
                RemoteImage(kind: "plex", ref: p.img, width: 800)
                // Dark enough by the first line of text to read it on a white picture.
                LinearGradient(stops: [.init(color: .clear, location: 0), .init(color: .black.opacity(0.78), location: 0.42),
                                       .init(color: .black.opacity(0.92), location: 1)], startPoint: .top, endPoint: .bottom)
                VStack(alignment: .leading, spacing: 3) {
                    Text("\(p.state == "paused" ? "Paused" : "Playing") on \(p.player)")
                        .font(.footnote.weight(.semibold)).foregroundStyle(p.state == "paused" ? Theme.warn : Theme.good)
                    Text(p.title).font(.title2.bold()).lineLimit(1)
                    Text([p.sub, p.user].filter { !$0.isEmpty }.joined(separator: ", ")).font(.footnote).lineLimit(1)
                    Meter(percent: p.progress * 100, color: .white, height: 5).padding(.top, 8)
                    HStack {
                        Text(Format.position(p.offset))
                        Spacer()
                        Text("\(Format.position(p.duration - p.offset)) left")
                    }
                    .font(.footnote).monospacedDigit()
                }
                .padding(18)
            }
            .frame(height: 206)
            .background(Theme.raised)
            .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
            .padding(.bottom, 10)
            .accessibilityElement(children: .combine)
        }
    }

    private func poster(_ r: Recent) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            RemoteImage(kind: "plex", ref: r.img, width: 300)
                .frame(width: 122, height: 183)
                .background(Theme.raised)
                .overlay(alignment: .bottomTrailing) {
                    if r.episodes > 0 {
                        Text("\(r.episodes) ep").font(.caption.weight(.semibold))
                            .padding(.horizontal, 7).padding(.vertical, 2)
                            .background(.black.opacity(0.75), in: RoundedRectangle(cornerRadius: 8)).padding(7)
                    }
                }
                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                .padding(.bottom, 6)
            Text(r.title).font(.subheadline.weight(.medium)).lineLimit(1)
            Text(Format.ago(r.t)).font(.footnote).foregroundStyle(Theme.sub)
        }
        .frame(width: 122, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    private func details(_ r: Recent) -> some View {
        SheetFrame {
            HStack(alignment: .top, spacing: 18) {
                RemoteImage(kind: "plex", ref: r.img, width: 300)
                    .frame(width: 130, height: 195).background(Theme.raised)
                    .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                VStack(alignment: .leading, spacing: 5) {
                    Text(r.title).font(.title2.weight(.semibold))
                    if !r.sub.isEmpty { Text(r.sub) }
                    if r.episodes > 0 { Text("\(r.episodes) \(r.episodes == 1 ? "episode" : "episodes")") }
                    Text("Added \(Format.ago(r.t))")
                }
                .font(.subheadline).foregroundStyle(Theme.sub)
                .padding(.top, 8)
            }
            if !r.summary.isEmpty { Text(r.summary).lineSpacing(3).padding(.top, 20) }
        }
    }

    private func upcoming(_ u: Upcoming) -> some View {
        let grid = DayGrid(weeks: 5)
        let selected = day ?? grid.today
        let shows = u.items.filter { $0.date == selected }
        return Card {
            MonthGrid(grid: grid, counts: Dictionary(grouping: u.items, by: \.date).mapValues(\.count), selected: selected) { day = $0 }
            Rectangle().fill(Theme.line).frame(height: 1).padding(.vertical, 8)
            Text(DayGrid.title(selected)).font(.footnote).foregroundStyle(Theme.sub)
            if shows.isEmpty {
                Text("No episodes").foregroundStyle(Theme.sub).frame(minHeight: 46)
            } else {
                Divided(data: shows) { s in
                    HStack {
                        TwoLines(title: s.title, detail: s.code)
                        Spacer()
                        Text(s.ready ? "Ready" : s.time).font(.footnote).monospacedDigit().foregroundStyle(s.ready ? Theme.good : Theme.sub)
                    }
                }
            }
        }
        .animation(.snappy, value: selected)
    }

    @ViewBuilder private func downloads(_ items: [Download]) -> some View {
        Card {
            if items.isEmpty { Text("Nothing downloaded this week.").foregroundStyle(Theme.sub) }
            Divided(data: items) { d in
                HStack {
                    TwoLines(title: d.title, detail: d.code)
                    Spacer()
                    Text(Format.ago(d.t)).font(.footnote).foregroundStyle(Theme.sub)
                }
            }
        }
    }
}

struct TwoLines: View {
    let title: String
    let detail: String

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).lineLimit(1)
            if !detail.isEmpty { Text(detail).font(.footnote).foregroundStyle(Theme.sub).lineLimit(1) }
        }
        .accessibilityElement(children: .combine)
    }
}

/// A row of big numbers with a word under each.
struct Numbers: View {
    let items: [(String, String)]

    var body: some View {
        HStack(alignment: .top) {
            ForEach(items, id: \.0) { name, value in
                VStack(spacing: 2) {
                    Text(value).font(.title2.weight(.semibold)).monospacedDigit().minimumScaleFactor(0.6)
                    Text(name).font(.footnote).foregroundStyle(Theme.sub)
                }
                .lineLimit(1)
                .frame(maxWidth: .infinity)
                .accessibilityElement(children: .combine)
            }
        }
    }
}
