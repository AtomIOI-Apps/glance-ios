import GlanceKit
import SwiftUI

struct HomeView: View {
    @Environment(Store.self) private var store
    @Environment(Router.self) private var router
    @State private var day: String?
    @State private var hour: Int?
    @State private var feed = "videos"
    @State private var confirmSignOut = false

    var body: some View {
        Screen(title: Date().formatted(.dateTime.weekday(.wide)), loader: store.home, every: 60, jump: router.jump(for: .home)) { page in
            if let page {
                attention(page)
                pulse(page)
            } else {
                FeedView(feed: Feed<Waiting>?.none) { _ in EmptyView() }
            }
            SectionTitle("Weather", note: page?.weather.data?.place)
            FeedView(feed: page?.weather) { weather($0) }
            SectionTitle("Tasks", note: page?.tasks.data.map { "\($0.active) active" })
            FeedView(feed: page?.tasks) { tasks($0) }
            SectionTitle("Feeds")
            if let page { feeds(page) }
            year.padding(.top, 22)
            account.padding(.top, 10)
        }
    }

    // MARK: Needs you

    @ViewBuilder private func attention(_ page: HomePage) -> some View {
        let items = Attention.list(page)
        if !items.isEmpty {
            Card(padding: 0) {
                ForEach(items) { a in
                    Button { router.open(a.target) } label: { attentionRow(a) }
                        .buttonStyle(Press())
                        .accessibilityIdentifier("attention-\(a.id)")
                }
            }
            .padding(.bottom, 10)
        }
    }

    private func attentionRow(_ a: Attention) -> some View {
        let color = a.level == .bad ? Theme.bad : Theme.warn
        return HStack(spacing: 12) {
            Group {
                if let badge = a.badge { Text(badge).monospacedDigit() } else {
                    Image(systemName: a.level == .bad ? "exclamationmark" : "heart.fill")
                }
            }
            .font(.callout.bold()).foregroundStyle(color)
            .frame(minWidth: 36, minHeight: 36)
            .background(color.opacity(0.2), in: RoundedRectangle(cornerRadius: 11, style: .continuous))
            VStack(alignment: .leading, spacing: 2) {
                Text(a.title).fontWeight(.semibold)
                if !a.detail.isEmpty { Text(a.detail).font(.footnote).foregroundStyle(Theme.sub).lineLimit(1) }
            }
            Spacer(minLength: 0)
            Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(Theme.sub).accessibilityHidden(true)
        }
        .padding(.horizontal, 16).padding(.vertical, 12)
        .accessibilityElement(children: .combine)
    }

    // MARK: Services

    private func pulse(_ page: HomePage) -> some View {
        FeedView(feed: page.services) { services in
            let up = services.filter(\.up).count
            Button { router.open(.services) } label: {
                Card {
                    HStack(alignment: .firstTextBaseline) {
                        Text(up == services.count ? "All \(up) services up" : "\(up) of \(services.count) services up").font(.headline)
                        Spacer()
                        if let h = page.host.data {
                            Text("CPU \(Int(h.cpu.rounded()))%, RAM \(Int(h.ram.rounded()))%")
                                .font(.footnote).monospacedDigit().foregroundStyle(Theme.sub)
                        }
                    }
                    HStack(spacing: 4) {
                        ForEach(services) { s in
                            RoundedRectangle(cornerRadius: 5).fill(s.up ? Theme.good.opacity(0.85) : Theme.bad).frame(height: 26)
                        }
                    }
                    .padding(.top, 14).accessibilityHidden(true)
                }
            }
            .buttonStyle(Press())
        }
    }

    // MARK: Weather

    private func weather(_ w: Weather) -> some View {
        let shown = hour.flatMap { w.hours.indices.contains($0) ? w.hours[$0] : nil }
        return Card {
            HStack(alignment: .bottom) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("\(shown?.temp ?? w.temp)°").font(.system(.largeTitle, weight: .semibold)).monospacedDigit()
                    Text(shown.map { "\(clock($0.t))\($0.rain.map { ", \($0)% rain" } ?? "")" } ?? "Now, feels like \(w.feels)°")
                        .font(.footnote).foregroundStyle(Theme.sub)
                }
                Spacer()
                VStack(alignment: .trailing, spacing: 2) {
                    Text(w.text)
                    Text("High \(w.high)°, low \(w.low)°").monospacedDigit()
                }
                .font(.footnote).foregroundStyle(Theme.sub)
            }
            Graph(values: w.hours.map { Double($0.temp) }, color: Theme.warn, height: 74,
                  label: "Temperature for the next 24 hours, high \(w.high), low \(w.low)", selected: $hour)
                .padding(.top, 12)
            HStack {
                let marks = Array(stride(from: 0, to: w.hours.count, by: max(1, w.hours.count / 4)).prefix(4))
                ForEach(marks, id: \.self) { i in
                    Text(i == 0 ? "Now" : clock(w.hours[i].t))
                    if i != marks.last { Spacer() }
                }
                Spacer()
            }
            .font(.caption).foregroundStyle(Theme.sub).padding(.top, 6).accessibilityHidden(true)
        }
    }

    private func clock(_ d: Date) -> String { d.formatted(.dateTime.hour()) }

    // MARK: Tasks

    private func tasks(_ list: TaskList) -> some View {
        let grid = DayGrid(weeks: 3)
        let selected = day ?? grid.today
        let counts = Dictionary(grouping: list.items.filter { !$0.overdue }.compactMap(\.date), by: { $0 }).mapValues(\.count)
        let late = selected == grid.today ? list.items.filter(\.overdue) : []
        let due = list.items.filter { !$0.overdue && $0.date == selected }
        return Card {
            MonthGrid(grid: grid, counts: counts, selected: selected) { day = $0 }
            Rectangle().fill(Theme.line).frame(height: 1).padding(.vertical, 8)
            if !late.isEmpty {
                Text("Overdue").font(.footnote).foregroundStyle(Theme.warn)
                Divided(data: late) { taskRow($0) }
            }
            Text(DayGrid.title(selected)).font(.footnote).foregroundStyle(Theme.sub).padding(.top, late.isEmpty ? 0 : 10)
            if due.isEmpty {
                Text("Nothing due").foregroundStyle(Theme.sub).frame(minHeight: 46)
            } else {
                Divided(data: due) { taskRow($0) }
            }
        }
        .animation(.snappy, value: selected)
    }

    private func taskRow(_ t: TaskList.Item) -> some View {
        HStack(spacing: 12) {
            Circle().fill(t.overdue ? Theme.warn : t.priority >= 5 ? Theme.bad : t.priority >= 3 ? Theme.blue : Theme.sub.opacity(0.5))
                .frame(width: 8, height: 8).accessibilityHidden(true)
            Text(t.title).lineLimit(2)
            Spacer(minLength: 8)
            if t.recurring { Image(systemName: "repeat").foregroundStyle(Theme.sub).font(.footnote).accessibilityLabel("Repeats") }
            if let time = t.overdue ? t.date.map({ DayGrid.title($0) }) : t.time {
                Text(time).font(.footnote).monospacedDigit().foregroundStyle(Theme.sub)
            }
        }
        .accessibilityElement(children: .combine)
    }

    // MARK: Feeds

    @ViewBuilder private func feeds(_ page: HomePage) -> some View {
        Shelf(spacing: 8) {
            Pill(title: "Videos", on: feed == "videos") { feed = "videos" }
            ForEach(page.subreddits) { s in
                Pill(title: "r/\(s.name)", on: feed == s.name) { feed = s.name }
            }
        }
        .padding(.bottom, 12)
        if let sub = page.subreddits.first(where: { $0.name == feed }) {
            FeedView(feed: sub.posts) { posts in
                Card(padding: 12) {
                    Divided(data: posts) { p in
                        Link(destination: p.url) {
                            VStack(alignment: .leading, spacing: 3) {
                                Text(p.title).multilineTextAlignment(.leading).lineLimit(3)
                                Text(Format.ago(p.t)).font(.footnote).foregroundStyle(Theme.sub)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        .buttonStyle(Press())
                    }
                }
            }
        } else {
            FeedView(feed: page.videos) { videos in
                Shelf {
                    ForEach(videos) { v in
                        Link(destination: v.url) {
                            WideTile(kind: "youtube", ref: v.id, title: v.title, lines: ["\(v.channel), \(Format.ago(v.t))"], titleLines: 2)
                        }
                        .buttonStyle(Press())
                    }
                }
            }
        }
    }

    // MARK: Footer

    private var year: some View {
        let cal = Calendar.current, now = Date()
        let span = cal.dateInterval(of: .year, for: now) ?? DateInterval(start: now, duration: 1)
        let done = 100 * now.timeIntervalSince(span.start) / span.duration
        let left = cal.dateComponents([.day], from: cal.startOfDay(for: now), to: span.end).day ?? 0
        return Card {
            HStack {
                Text(String(cal.component(.year, from: now))).font(.headline)
                Spacer()
                Text("\(Format.decimal(done, 1))% done, \(left) \(left == 1 ? "day" : "days") left")
                    .font(.footnote).monospacedDigit().foregroundStyle(Theme.sub)
            }
            Meter(percent: done, color: Theme.accent).padding(.top, 10)
        }
    }

    private var account: some View {
        Button("Sign out of this phone") { confirmSignOut = true }
            .font(.subheadline).foregroundStyle(Theme.sub)
            .frame(maxWidth: .infinity, minHeight: 44)
            .confirmationDialog("Sign out of this phone?", isPresented: $confirmSignOut, titleVisibility: .visible) {
                Button("Sign out", role: .destructive) { Session.shared.signOut() }
            } message: {
                Text("You'll need a new one-time code from your home server to connect again.")
            }
    }
}

/// Calendar weeks with up to three dots for what's on each day.
struct MonthGrid: View {
    let grid: DayGrid
    let counts: [String: Int]
    let selected: String
    let pick: (String) -> Void

    var body: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 0), count: 7), spacing: 0) {
            ForEach(Array(["M", "T", "W", "T", "F", "S", "S"].enumerated()), id: \.offset) { _, d in
                Text(d).font(.caption).foregroundStyle(Theme.sub).padding(.bottom, 6).accessibilityHidden(true)
            }
            ForEach(grid.days) { cell($0) }
        }
        .sensoryFeedback(.selection, trigger: selected)
    }

    private func cell(_ d: DayGrid.Day) -> some View {
        let on = d.key == selected, n = counts[d.key] ?? 0
        return Button { pick(d.key) } label: {
            VStack(spacing: 3) {
                if d.number == 1 {
                    Text(d.date.formatted(.dateTime.month(.abbreviated))).font(.system(size: 10)).padding(.bottom, -4)
                }
                Text("\(d.number)").fontWeight(on || d.isToday ? .semibold : .regular)
                HStack(spacing: 2) {
                    ForEach(0..<min(n, 3), id: \.self) { _ in Circle().fill(on ? Theme.onAccent : Theme.teal).frame(width: 4, height: 4) }
                }
                .frame(height: 4)
            }
            .foregroundStyle(on ? Theme.onAccent : d.isToday ? Theme.teal : d.isPast ? Theme.sub : Theme.text)
            .frame(maxWidth: .infinity, minHeight: 46)
            .background(on ? Theme.accent : .clear, in: RoundedRectangle(cornerRadius: 13, style: .continuous))
        }
        .buttonStyle(Press())
        .accessibilityLabel("\(DayGrid.title(d.key)), \(n) \(n == 1 ? "item" : "items")")
        .accessibilityAddTraits(on ? .isSelected : [])
    }
}

/// Wide picture with text under it: videos and watch history.
struct WideTile: View {
    let kind: String
    let ref: String?
    let title: String
    let lines: [String]
    var titleLines = 1

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            RemoteImage(kind: kind, ref: ref, width: 480)
                .frame(width: 232, height: 130)
                .background(Theme.raised)
                .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                .padding(.bottom, 6)
            Text(title).fontWeight(.medium).lineLimit(titleLines).multilineTextAlignment(.leading)
            ForEach(lines.filter { !$0.isEmpty }, id: \.self) { Text($0).font(.footnote).foregroundStyle(Theme.sub).lineLimit(1) }
        }
        .frame(width: 232, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}
