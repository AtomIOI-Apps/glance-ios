import GlanceKit
import SwiftUI

struct HealthView: View {
    @Environment(Store.self) private var store
    @Environment(Router.self) private var router
    @State private var open: MetricInfo?

    var body: some View {
        Screen(title: "Health", loader: store.health, every: 300, jump: router.jump(for: .health)) { page in
            FeedView(feed: page?.training) { training($0) }
            group("Recovery", ["hrv", "rhr", "sleep", "steps"], page?.metrics)
            group("Body", ["weight", "bodyfat"], page?.metrics)
            group("Watch", ["spo2", "resp"], page?.metrics, note: "Not a diagnosis")
            SectionTitle("Recent workouts")
            FeedView(feed: page?.workouts) { workouts($0) }
            if let sync = page?.sync.data { footer(sync).padding(.top, 14) }
        }
        .sheet(item: $open) { info in
            if let m = store.health.sections?.metrics.data, let metric = m[info.id] {
                MetricSheet(info: info, metric: metric, dates: m.dates)
            }
        }
    }

    private func training(_ t: Training) -> some View {
        Card {
            Text("Today's training").font(.footnote).foregroundStyle(Theme.sub)
            Text(t.name).font(.title2.bold()).padding(.vertical, 2)
            Text([t.note, "Tomorrow: \(t.tomorrow)"].filter { !$0.isEmpty }.joined(separator: "\n"))
                .font(.footnote).foregroundStyle(Theme.sub)
            HStack(spacing: 2) {
                ForEach(t.week) { d in
                    let today = t.weekday.hasPrefix(d.day)
                    VStack(spacing: 2) {
                        Text(d.day).font(.subheadline.weight(.semibold))
                        Text(d.name).font(.caption2).lineLimit(1).minimumScaleFactor(0.7)
                    }
                    .foregroundStyle(today ? Theme.onAccent : Theme.sub)
                    .padding(.vertical, 6).frame(maxWidth: .infinity)
                    .background(today ? Theme.accent : .clear, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .accessibilityElement(children: .combine)
                }
            }
            .padding(.top, 14)
        }
    }

    @ViewBuilder private func group(_ title: String, _ ids: [String], _ feed: Feed<Metrics>?, note: String? = nil) -> some View {
        SectionTitle(title, note: note)
        FeedView(feed: feed) { m in
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible())], spacing: 10) {
                ForEach(ids.compactMap { MetricInfo.all[$0] }) { info in
                    if let metric = m[info.id] {
                        Button { open = info } label: { tile(info, metric) }
                            .buttonStyle(Press()).id("metric-" + info.id).accessibilityIdentifier("metric-" + info.id)
                    }
                }
            }
        }
    }

    private func tile(_ info: MetricInfo, _ m: Metric) -> some View {
        Card(padding: 15) {
            HStack {
                Text(info.name).font(.footnote).foregroundStyle(Theme.sub).lineLimit(1).minimumScaleFactor(0.8)
                Spacer(minLength: 4)
                if m.outside { Circle().fill(Theme.warn).frame(width: 8, height: 8) }
            }
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text(m.latest.map(info.number) ?? "–").font(.title.weight(.semibold)).monospacedDigit()
                Text(info.unit).font(.footnote).foregroundStyle(Theme.sub)
            }
            .lineLimit(1).minimumScaleFactor(0.7).padding(.top, 4)
            Spark(values: Array(m.values.suffix(14)), color: m.outside ? Theme.warn : Theme.teal).frame(height: 30).padding(.vertical, 8)
            Text(caption(info, m)).font(.caption).foregroundStyle(Theme.sub).lineLimit(1).minimumScaleFactor(0.8)
        }
        .accessibilityElement(children: .combine)
    }

    private func caption(_ info: MetricInfo, _ m: Metric) -> String {
        guard let i = m.latestIndex else { return "No data yet" }
        let old = m.values.count - 1 - i
        if old > 0 { return old == 1 ? "From yesterday" : "From \(old) days ago" }
        if info.id == "steps" { return "So far today" }
        if m.hasBand { return m.outside ? "Outside your normal" : "In your normal range" }
        return (m.average.last ?? nil).map { "7-day average \(info.number($0))" } ?? " "
    }

    private func workouts(_ items: [Workout]) -> some View {
        Card {
            if items.isEmpty { Text("No workouts recorded yet.").foregroundStyle(Theme.sub) }
            // Two identical entries on one day are possible, so rows are numbered instead of keyed.
            ForEach(Array(items.enumerated()), id: \.offset) { i, w in
                HStack {
                    TwoLines(title: w.name, detail: [DayGrid.title(w.date), w.avgHR.map { "\(Int($0)) bpm" },
                                                    w.zoneMinutes.flatMap { $0 > 0 ? "\(Int($0)) zone min" : nil }]
                        .compactMap { $0 }.joined(separator: ", "))
                    Spacer()
                    if let min = w.minutes { Text("\(Int(min.rounded())) min").monospacedDigit() }
                }
                .frame(minHeight: 46).padding(.vertical, 5)
                .overlay(alignment: .bottom) { if i < items.count - 1 { Rectangle().fill(Theme.line).frame(height: 1) } }
            }
        }
    }

    private func footer(_ s: HealthSync) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            if let t = s.synced { Text("Watch data synced \(Format.ago(t))") }
            ForEach(s.gaps) { Text("\(DayGrid.title($0.date)) is missing \($0.missing.joined(separator: ", "))") }
            if !s.gaps.isEmpty { Text("Gaps are never filled in.") }
        }
        .font(.footnote).foregroundStyle(Theme.sub).padding(.horizontal, 4)
    }
}

struct MetricSheet: View {
    let info: MetricInfo
    let metric: Metric
    let dates: [String]
    @State private var selected: Int?

    var body: some View {
        let n = min(60, metric.values.count, dates.count)
        let values = Array(metric.values.suffix(n)), days = Array(dates.suffix(n))
        let low = Array(metric.low.suffix(n)), high = Array(metric.high.suffix(n))
        let i = selected ?? values.lastIndex { $0 != nil }
        SheetFrame {
            Text(info.name).font(.title2.weight(.semibold))
            HStack(alignment: .firstTextBaseline, spacing: 5) {
                Text(i.flatMap { values[$0] }.map(info.number) ?? "–").font(.system(size: 42, weight: .semibold)).monospacedDigit()
                    .accessibilityIdentifier("metric-value")
                Text(info.unit).foregroundStyle(Theme.sub)
            }
            .padding(.top, 8)
            Text(i.map { DayGrid.title(days[$0]) } ?? "No data yet").font(.subheadline).foregroundStyle(Theme.sub)
            Graph(values: values, low: low, high: high, bars: info.id == "steps", height: 190,
                  label: "\(info.name) over the last \(n) days", selected: $selected)
                .padding(.top, 18).accessibilityIdentifier("metric-graph")
            HStack { Text("\(n) days ago"); Spacer(); Text("Today") }.font(.footnote).foregroundStyle(Theme.sub).padding(.top, 8)
            if metric.hasBand {
                HStack(spacing: 8) {
                    RoundedRectangle(cornerRadius: 3).fill(Theme.good.opacity(0.3)).frame(width: 14, height: 14)
                    Text("Your normal range")
                }
                .font(.footnote).foregroundStyle(Theme.sub).padding(.top, 14)
            }
        }
    }
}
