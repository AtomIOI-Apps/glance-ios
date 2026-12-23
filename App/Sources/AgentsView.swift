import GlanceKit
import SwiftUI

struct AgentsView: View {
    @Environment(Store.self) private var store
    @Environment(Router.self) private var router
    @State private var card: Board.Card?
    @State private var provider = "Google"
    @State private var pull = Pull(provider: "", step: .idle)

    /// One press of the usage refresh button.
    private struct Pull: Equatable {
        enum Step { case idle, busy, done, failed }
        var provider: String
        var step: Step
    }

    var body: some View {
        Screen(title: "Agents", loader: store.agents, every: 5, jump: router.jump(for: .agents)) { page in
            FeedView(feed: page?.board) { board($0) }
            SectionTitle("Usage")
            FeedView(feed: page?.usage) { usage($0) }
        }
        .sheet(item: $card) { details($0) }
        .sensoryFeedback(trigger: pull) { _, new in
            switch new.step {
            case .idle: nil
            case .busy: .impact(weight: .medium)
            case .done: .success
            case .failed: .error
            }
        }
    }

    // MARK: Board

    @ViewBuilder private func board(_ b: Board) -> some View {
        let column = b.columns.first { $0.key == router.column } ?? b.columns.first
        ScrollViewReader { proxy in
            Shelf(spacing: 8) {
                ForEach(b.columns) { c in
                    Pill(title: c.label, count: c.count, on: c.key == column?.key) { withAnimation(.snappy) { router.column = c.key } }
                        .id(c.key)
                        .accessibilityIdentifier("column-\(c.key)")
                }
            }
            .onChange(of: router.column, initial: true) { _, key in withAnimation(.snappy) { proxy.scrollTo(key, anchor: .center) } }
        }
        .padding(.bottom, 12)
        if let column {
            if column.cards.isEmpty { Card { Text(empty(column.key)).foregroundStyle(Theme.sub) } }
            LazyVStack(spacing: 10) {
                ForEach(column.cards) { c in Button { card = c } label: { row(c) }.buttonStyle(Press()) }
            }
        }
    }

    private func empty(_ key: String) -> String {
        ["running": "No agent is working right now.", "ready": "Nothing is queued.", "review": "Nothing to review.",
         "blocked": "Nothing is waiting on you."][key] ?? "Nothing here."
    }

    private func row(_ c: Board.Card) -> some View {
        Card {
            Text(c.title).fontWeight(.semibold).lineLimit(2).multilineTextAlignment(.leading)
            if let sub = c.sub, !sub.isEmpty {
                Text(sub).font(.footnote).foregroundStyle(Theme.sub).lineLimit(2).multilineTextAlignment(.leading).padding(.top, 5)
            }
            HStack {
                Text(c.who ?? "Nobody yet").foregroundStyle(Theme.teal)
                Spacer()
                if let since = c.since { Text(Format.ago(since)).foregroundStyle(c.stale ? Theme.warn : Theme.sub) }
            }
            .font(.footnote).padding(.top, 9)
        }
        .accessibilityElement(children: .combine)
    }

    private func details(_ c: Board.Card) -> some View {
        SheetFrame {
            Text(c.title).font(.title2.weight(.semibold))
            Text([c.who, c.since.map { Format.ago($0) }, c.id].compactMap { $0 }.joined(separator: ", "))
                .font(.subheadline).foregroundStyle(Theme.sub).padding(.top, 5)
            if !c.note.isEmpty {
                VStack(alignment: .leading, spacing: 5) {
                    Text(c.noteLabel.isEmpty ? "Note" : c.noteLabel).font(.footnote.weight(.semibold)).foregroundStyle(Theme.warn)
                    Text(c.note)
                }
                .padding(14).frame(maxWidth: .infinity, alignment: .leading)
                .background(Theme.raised, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                .padding(.top, 16)
            }
            if !c.body.isEmpty { Text(c.body).lineSpacing(4).textSelection(.enabled).padding(.top, 16) }
        }
    }

    // MARK: Usage

    @ViewBuilder private func usage(_ u: Usage) -> some View {
        HStack(spacing: 10) {
            Picker("Provider", selection: $provider) { ForEach(u.providers) { Text($0.name).tag($0.name) } }
                .pickerStyle(.segmented)
            refreshButton
        }
        if let p = u.providers.first(where: { $0.name == provider }) {
            freshness(p).padding(.top, 4).padding(.bottom, 12)
            if p.windows.isEmpty {
                Card { Text("\(p.name) isn't reporting its limits right now.").foregroundStyle(Theme.sub) }
            } else {
                HStack(spacing: 10) { ForEach(p.windows) { ring($0) } }
            }
            let busy = p.agents.filter { ($0.h24 ?? 0) > 0 }.sorted { ($0.h24 ?? 0) > ($1.h24 ?? 0) }
            if !busy.isEmpty {
                SectionTitle("Who used it", note: "Last 24 hours")
                Card {
                    ForEach(busy) { a in
                        HStack(spacing: 12) {
                            Text(a.name).lineLimit(1).frame(width: 84, alignment: .leading)
                            Meter(percent: a.h24 ?? 0)
                            Text("\(Format.decimal(a.h24 ?? 0, 1))%").font(.footnote).monospacedDigit().foregroundStyle(Theme.sub)
                                .frame(width: 48, alignment: .trailing)
                        }
                        .padding(.vertical, 7)
                        .accessibilityElement(children: .combine)
                    }
                }
            }
        }
    }

    private var step: Pull.Step { pull.provider == provider ? pull.step : .idle }

    private var refreshButton: some View {
        Button(action: refresh) {
            TimelineView(.animation(paused: pull.step != .busy)) { context in
                Image(systemName: step == .done ? "checkmark" : step == .failed ? "exclamationmark" : "arrow.clockwise")
                    .font(.body.weight(.semibold))
                    .foregroundStyle(step == .done ? Theme.good : step == .failed ? Theme.warn : Theme.accent)
                    .contentTransition(.symbolEffect(.replace))
                    .rotationEffect(.degrees(pull.step == .busy
                        ? context.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 0.8) * 450 : 0))
            }
            .frame(width: 44, height: 44)
            .background(Theme.card, in: Circle())
        }
        .buttonStyle(Press())
        .disabled(pull.step == .busy)
        .accessibilityLabel("Refresh \(provider) usage")
        .accessibilityIdentifier("usage-refresh")
    }

    private func refresh() {
        guard pull.step != .busy else { return }
        let name = provider
        pull = Pull(provider: name, step: .busy)
        Task {
            var ok = true
            do { try await Session.shared.refreshUsage(tab: name.lowercased()) } catch { ok = false }
            await store.agents.load()
            withAnimation(.snappy) { pull.step = ok ? .done : .failed }
            guard ok else { return }  // a failure stays up until the next try
            try? await Task.sleep(for: .seconds(3))
            if pull == Pull(provider: name, step: .done) { withAnimation(.snappy) { pull.step = .idle } }
        }
    }

    /// The age of the limits themselves. The line at the top of the page only says when the page loaded.
    private func freshness(_ p: Usage.Provider) -> some View {
        TimelineView(.periodic(from: .now, by: 10)) { context in
            Text(freshnessText(p, now: context.date))
                .foregroundStyle(step == .done ? Theme.good : step == .failed ? Theme.warn : Theme.sub)
        }
        .font(.footnote).padding(.horizontal, 4)
        .accessibilityIdentifier("usage-freshness")
    }

    private func freshnessText(_ p: Usage.Provider, now: Date) -> String {
        let age = p.at.map { Format.ago($0, now: now) }
        switch step {
        case .busy: return "Getting fresh \(p.name) numbers"
        case .done: return "Fresh \(p.name) numbers, checked just now"
        case .failed:
            guard let age, !p.windows.isEmpty else { return "Couldn't get fresh \(p.name) numbers" }
            return "Couldn't get fresh \(p.name) numbers. These are from \(age)"
        case .idle: return age.map { "\(p.name) checked \($0)" } ?? " "
        }
    }

    private func ring(_ w: Usage.Window) -> some View {
        VStack(spacing: 4) {
            ZStack {
                Circle().stroke(.white.opacity(0.08), lineWidth: 9)
                Circle().trim(from: 0, to: min(1, max(0, w.used / 100)))
                    .stroke(w.used > 75 ? Theme.warn : Theme.teal, style: StrokeStyle(lineWidth: 9, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                Text("\(Int(w.used.rounded()))%").font(.title3.weight(.semibold)).monospacedDigit()
                    .contentTransition(.numericText(value: w.used))
            }
            .animation(.snappy, value: w.used)
            .frame(width: 78, height: 78).padding(.vertical, 8)
            Text(w.label)
            Text(w.resetsIn.isEmpty ? " " : "Resets in \(w.resetsIn)").font(.footnote).foregroundStyle(Theme.sub).lineLimit(1).minimumScaleFactor(0.8)
        }
        .padding(12).frame(maxWidth: .infinity)
        .background(Theme.card, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .accessibilityElement(children: .combine)
    }
}
