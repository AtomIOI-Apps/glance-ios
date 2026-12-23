import GlanceKit
import SwiftUI

enum Theme {
    static let bg = Color(hex: 0x0D1617)
    static let card = Color(hex: 0x162426)
    static let raised = Color(hex: 0x1E3033)
    static let line = Color(hex: 0xCDE8E2).opacity(0.09)
    static let text = Color(hex: 0xEEF5F2)
    static let sub = Color(hex: 0x93A9A7)
    static let accent = Color(hex: 0xC9DBBF)
    static let onAccent = Color(hex: 0x15201B)
    static let teal = Color(hex: 0x62C6C0)
    static let good = Color(hex: 0x7FD69A)
    static let warn = Color(hex: 0xF1B765)
    static let bad = Color(hex: 0xF08674)
    static let blue = Color(hex: 0x7FB2EA)
}

extension Color {
    init(hex: UInt32) {
        self.init(red: Double(hex >> 16 & 255) / 255, green: Double(hex >> 8 & 255) / 255, blue: Double(hex & 255) / 255)
    }
}

/// Buttons give a little when pressed. With Reduce Motion they only dim.
struct Press: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var still

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .contentShape(Rectangle())
            .scaleEffect(configuration.isPressed && !still ? 0.97 : 1)
            .opacity(configuration.isPressed ? 0.8 : 1)
            .animation(.spring(response: 0.28, dampingFraction: 0.7), value: configuration.isPressed)
    }
}

struct Card<Content: View>: View {
    var padding: CGFloat = 16
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 0) { content }
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Theme.card, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
    }
}

struct SectionTitle: View {
    let title: String
    var note: String?

    init(_ title: String, note: String? = nil) { (self.title, self.note) = (title, note) }

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(title).font(.title3.weight(.semibold)).accessibilityAddTraits(.isHeader)
            Spacer(minLength: 12)
            if let note { Text(note).font(.subheadline).foregroundStyle(Theme.sub).lineLimit(1) }
        }
        .padding(.horizontal, 4)
        .padding(.top, 26)
        .padding(.bottom, 10)
    }
}

struct Divided<Data: RandomAccessCollection, Row: View>: View where Data.Element: Identifiable {
    let data: Data
    @ViewBuilder var row: (Data.Element) -> Row

    var body: some View {
        ForEach(data) { item in
            row(item)
                .frame(maxWidth: .infinity, minHeight: 46, alignment: .leading)
                .padding(.vertical, 5)
                .overlay(alignment: .bottom) {
                    if item.id != data.last?.id { Rectangle().fill(Theme.line).frame(height: 1) }
                }
        }
    }
}

/// Shows a block's data, says so when it's old, and explains itself when there is nothing.
struct FeedView<T: Decodable & Sendable, Content: View>: View {
    let feed: Feed<T>?
    @ViewBuilder var content: (T) -> Content

    var body: some View {
        if let feed {
            if let data = feed.data {
                content(data)
                if feed.isStale {
                    Label("\(feed.error ?? "Not answering"). Showing \(feed.at.map { Format.ago($0) } ?? "older data")",
                          systemImage: "clock.arrow.circlepath")
                        .font(.footnote).foregroundStyle(Theme.warn)
                        .padding(.horizontal, 4).padding(.top, 8)
                }
            } else {
                Card { Text(feed.error ?? "Not answering").foregroundStyle(Theme.sub) }
            }
        } else {
            RoundedRectangle(cornerRadius: 22, style: .continuous).fill(Theme.card).frame(height: 96)
                .accessibilityLabel("Loading")
        }
    }
}

struct Meter: View {
    let percent: Double
    var color = Theme.teal
    var height: CGFloat = 7

    var body: some View {
        Capsule().fill(.white.opacity(0.08)).frame(height: height)
            .overlay(alignment: .leading) {
                GeometryReader { g in
                    Capsule().fill(color).frame(width: g.size.width * min(1, max(0, percent / 100)))
                }
            }
            .accessibilityHidden(true)
    }
}

struct Pill: View {
    let title: String
    var count: Int?
    let on: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Text(title)
                if let count { Text("\(count)").monospacedDigit().opacity(0.7) }
            }
            .font(.subheadline.weight(.medium))
            .foregroundStyle(on ? Theme.onAccent : Theme.sub)
            .padding(.horizontal, 14)
            .frame(minHeight: 44)
            .background(on ? Theme.accent : Theme.card, in: Capsule())
        }
        .buttonStyle(Press())
        .accessibilityAddTraits(on ? .isSelected : [])
    }
}

/// Sideways list that runs to the screen edges and settles on an item.
struct Shelf<Content: View>: View {
    var spacing: CGFloat = 12
    @ViewBuilder var content: Content

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            LazyHStack(alignment: .top, spacing: spacing) { content }.scrollTargetLayout()
        }
        .scrollTargetBehavior(.viewAligned)
        .contentMargins(.horizontal, 16, for: .scrollContent)
        .padding(.horizontal, -16)
    }
}

/// Common frame for every tab: title, freshness line, pull to refresh, and refreshing while visible.
struct Screen<S: Decodable & Sendable, Content: View>: View {
    let title: String
    let loader: PageLoader<S>
    let every: TimeInterval
    var range: String?
    /// Scrolls to the view with this id, then clears it.
    @Binding var jump: String?
    @ViewBuilder var content: (S?) -> Content
    @Environment(\.scenePhase) private var phase
    @State private var pulls = 0

    private struct Key: Equatable { let range: String?; let active: Bool }

    var body: some View {
        NavigationStack {
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(alignment: .leading, spacing: 0) {
                        Freshness(asOf: loader.asOf, failure: loader.failure).padding(.bottom, 14)
                        content(loader.sections)
                    }
                    .padding(.horizontal, 16)
                    .padding(.bottom, 24)
                }
                .refreshable {
                    await loader.load(range: range)
                    pulls += 1
                }
                .sensoryFeedback(trigger: pulls) { _, _ in loader.failure == nil ? .success : .error }
                .onChange(of: jump, initial: true) { _, target in
                    guard let target else { return }
                    Task {
                        try? await Task.sleep(for: .milliseconds(120))  // let the tab lay out first
                        withAnimation(.snappy) { proxy.scrollTo(target, anchor: .top) }
                        jump = nil
                    }
                }
            }
            .background(Theme.bg)
            .navigationTitle(title)
            .toolbarBackground(Theme.bg.opacity(0.9), for: .navigationBar)
        }
        .task(id: Key(range: range, active: phase == .active)) {
            guard phase == .active else { return }
            while !Task.isCancelled {
                await loader.load(range: range)
                try? await Task.sleep(for: .seconds(every))
            }
        }
    }
}

struct Freshness: View {
    let asOf: Date?
    let failure: String?

    var body: some View {
        TimelineView(.periodic(from: .now, by: 10)) { context in
            HStack(spacing: 6) {
                Circle().fill(failure == nil ? (asOf == nil ? Theme.sub : Theme.good) : Theme.warn).frame(width: 8, height: 8)
                Text(text(context.date))
            }
        }
        .font(.footnote).foregroundStyle(Theme.sub)
        .padding(.horizontal, 4)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("freshness")
    }

    private func text(_ now: Date) -> String {
        guard let failure else { return asOf.map { "Updated \(Format.ago($0, now: now))" } ?? "Loading" }
        guard let asOf else { return failure }
        return "\(failure). Showing \(asOf.formatted(date: Calendar.current.isDateInToday(asOf) ? .omitted : .abbreviated, time: .shortened))"
    }
}
