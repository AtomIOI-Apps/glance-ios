import SwiftUI

/// Line or bar graph you can drag across. `selected` is the index under the finger, nil when released.
/// Gaps in the data stay gaps: nothing is interpolated.
struct Graph: View {
    var values: [Double?]
    var second: [Double?] = []
    var low: [Double?] = []
    var high: [Double?] = []
    var bars = false
    var color = Theme.teal
    var secondColor = Theme.accent
    var bounds: ClosedRange<Double>?
    var height: CGFloat = 110
    /// What VoiceOver reads for the whole graph.
    var label: String
    @Binding var selected: Int?
    /// Resets itself when the drag ends or the system cancels it.
    @GestureState private var scrub: Scrub? = nil

    private struct Scrub: Equatable { let sideways: Bool, x: CGFloat }

    var body: some View {
        GeometryReader { geo in
            let m = Mapper(size: geo.size, count: values.count, bars: bars, range: range)
            ZStack(alignment: .topLeading) {
                band(m)
                if bars { barMarks(m) } else { lines(m) }
                if let i = selected, values.indices.contains(i), let v = values[i] { cursor(m, i, v) }
            }
            .contentShape(Rectangle())
            // Simultaneous, so up and down drags still scroll the page.
            .simultaneousGesture(DragGesture(minimumDistance: 8).updating($scrub) { value, state, _ in
                let sideways = state?.sideways ?? (abs(value.translation.width) >= abs(value.translation.height))
                state = Scrub(sideways: sideways, x: value.location.x)
            })
            .onChange(of: scrub) { _, s in
                selected = s.flatMap { $0.sideways ? nearest(m.index($0.x)) : nil }
            }
        }
        .frame(height: height)
        .sensoryFeedback(.selection, trigger: selected) { _, new in new != nil }
        .accessibilityElement()
        .accessibilityLabel(label)
    }

    private var range: ClosedRange<Double> {
        if let bounds { return bounds }
        let all = (values + second + low + high).compactMap { $0 }
        guard let lo = all.min(), let hi = all.max() else { return 0...1 }
        let pad = hi > lo ? (hi - lo) * 0.1 : 1
        return bars ? 0...max(hi * 1.05, 1) : (lo - pad)...(hi + pad)
    }

    private func nearest(_ i: Int) -> Int? {
        values.indices.filter { values[$0] != nil }.min { abs($0 - i) < abs($1 - i) }
    }

    private struct Mapper {
        let size: CGSize, count: Int, bars: Bool, range: ClosedRange<Double>
        var slot: CGFloat { size.width / CGFloat(max(1, count)) }
        func x(_ i: Int) -> CGFloat {
            bars ? (CGFloat(i) + 0.5) * slot : CGFloat(i) / CGFloat(max(1, count - 1)) * size.width
        }
        func y(_ v: Double) -> CGFloat {
            let f = (v - range.lowerBound) / (range.upperBound - range.lowerBound)
            return 3 + (size.height - 6) * (1 - CGFloat(min(1, max(0, f))))
        }
        func index(_ x: CGFloat) -> Int {
            let i = bars ? (x / slot).rounded(.down) : (x / max(1, size.width) * CGFloat(count - 1)).rounded()
            return min(max(0, Int(i)), max(0, count - 1))
        }
    }

    /// Unbroken stretches of data.
    private func runs(_ v: [Double?]) -> [[(Int, Double)]] {
        var out: [[(Int, Double)]] = [], run: [(Int, Double)] = []
        for (i, x) in v.enumerated() {
            if let x { run.append((i, x)) } else if !run.isEmpty { out.append(run); run = [] }
        }
        return run.isEmpty ? out : out + [run]
    }

    private func path(_ v: [Double?], _ m: Mapper) -> Path {
        Path { p in
            for run in runs(v) {
                let pts = run.map { CGPoint(x: m.x($0.0), y: m.y($0.1)) }
                if pts.count == 1 {
                    p.addEllipse(in: CGRect(x: pts[0].x - 1, y: pts[0].y - 1, width: 2, height: 2))
                } else {
                    p.addLines(pts)
                }
            }
        }
    }

    @ViewBuilder private func lines(_ m: Mapper) -> some View {
        Path { p in
            for run in runs(values) where run.count > 1 {
                p.move(to: CGPoint(x: m.x(run[0].0), y: m.size.height))
                run.forEach { p.addLine(to: CGPoint(x: m.x($0.0), y: m.y($0.1))) }
                p.addLine(to: CGPoint(x: m.x(run[run.count - 1].0), y: m.size.height))
                p.closeSubpath()
            }
        }
        .fill(LinearGradient(colors: [color.opacity(0.3), color.opacity(0)], startPoint: .top, endPoint: .bottom))
        let stroke = StrokeStyle(lineWidth: 2.4, lineCap: .round, lineJoin: .round)
        path(second, m).stroke(secondColor.opacity(0.8), style: stroke)
        path(values, m).stroke(color, style: stroke)
    }

    private func barMarks(_ m: Mapper) -> some View {
        Path { p in
            for (i, v) in values.enumerated() {
                guard let v else { continue }
                let y = m.y(v), w = m.slot * 0.72
                p.addRoundedRect(in: CGRect(x: m.x(i) - w / 2, y: y, width: w, height: max(1, m.size.height - y)),
                                 cornerSize: CGSize(width: min(4, w * 0.3), height: min(4, w * 0.3)))
            }
        }
        .fill(color)
    }

    private func band(_ m: Mapper) -> some View {
        Path { p in
            let both = zip(low, high).map { l, h in l != nil && h != nil ? l : nil }
            for run in runs(both) where run.count > 1 {
                p.addLines(run.map { CGPoint(x: m.x($0.0), y: m.y(high[$0.0]!)) }
                           + run.reversed().map { CGPoint(x: m.x($0.0), y: m.y($0.1)) })
                p.closeSubpath()
            }
        }
        .fill(Theme.good.opacity(0.13))
    }

    private func cursor(_ m: Mapper, _ i: Int, _ v: Double) -> some View {
        ZStack(alignment: .topLeading) {
            Rectangle().fill(.white.opacity(0.35)).frame(width: 1, height: m.size.height).offset(x: m.x(i) - 0.5)
            Circle().fill(.white).overlay(Circle().stroke(Theme.card, lineWidth: 3))
                .frame(width: 14, height: 14).offset(x: m.x(i) - 7, y: m.y(v) - 7)
        }
        .allowsHitTesting(false)
    }
}

/// Small line with no interaction, for rows and tiles.
struct Spark: View {
    let values: [Double?]
    var color = Theme.teal

    var body: some View {
        let v = values.compactMap { $0 }
        GeometryReader { g in
            if v.count > 1, let lo = v.min(), let hi = v.max() {
                Path { p in
                    p.addLines(v.enumerated().map { i, x in
                        CGPoint(x: CGFloat(i) / CGFloat(v.count - 1) * g.size.width,
                                y: hi > lo ? 2 + (g.size.height - 4) * CGFloat(1 - (x - lo) / (hi - lo)) : g.size.height / 2)
                    })
                }
                .stroke(color, style: StrokeStyle(lineWidth: 1.8, lineCap: .round, lineJoin: .round))
            }
        }
        .accessibilityHidden(true)
    }
}
