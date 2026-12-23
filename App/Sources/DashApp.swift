import GlanceKit
import LocalAuthentication
import Observation
import SwiftUI

@main
struct DashApp: App {
    @State private var store = Store()
    @State private var router = Router()
    @State private var lock = AppLock()

    var body: some Scene {
        WindowGroup {
            Root()
                .environment(store).environment(router).environment(lock)
                .preferredColorScheme(.dark)
                .tint(Theme.teal)
                .foregroundStyle(Theme.text)
        }
    }
}

enum AppTab: String { case home, media, lab, agents, health }

/// Where the app is, so a row on Home can open the right spot on another tab.
@MainActor
@Observable
final class Router {
    var tab: AppTab = {
        let args = ProcessInfo.processInfo.arguments
        return args.firstIndex(of: "-tab").flatMap { args.indices.contains($0 + 1) ? AppTab(rawValue: args[$0 + 1]) : nil } ?? .home
    }()
    var jump: String?
    var column = "blocked"

    func open(_ target: Attention.Target) {
        switch target {
        case .services: (jump, tab) = ("services", .lab)
        case .updates: (jump, tab) = ("updates", .lab)
        case .blocked: (column, jump, tab) = ("blocked", nil, .agents)
        case .metric(let id): (jump, tab) = ("metric-" + id, .health)
        }
    }

    func jump(for t: AppTab) -> Binding<String?> {
        Binding(get: { self.tab == t ? self.jump : nil }, set: { self.jump = $0 })
    }
}

/// Face ID (or the passcode) on launch, and again after a minute in the background.
@MainActor
@Observable
final class AppLock {
    private(set) var locked = !Session.shared.demo
    @ObservationIgnored private var leftAt: Date?
    /// Only ask by itself once per lock: a cancelled prompt must not come straight back.
    @ObservationIgnored private var asked = false

    func phaseChanged(_ phase: ScenePhase) {
        switch phase {
        case .background:
            leftAt = Date()
        case .inactive, .active:
            // Coming back passes through .inactive first; lock there, before anything private is drawn.
            if let leftAt, Date().timeIntervalSince(leftAt) > 60, !Session.shared.demo { (locked, asked) = (true, false) }
            leftAt = nil
            if phase == .active, locked, !asked, Session.shared.isPaired { Task { await unlock() } }
        default: break
        }
    }

    func unlock() async {
        asked = true
        let context = LAContext()
        // A phone with no passcode has nothing to check against.
        guard context.canEvaluatePolicy(.deviceOwnerAuthentication, error: nil) else { locked = false; return }
        if (try? await context.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: "Unlock your dashboard")) == true {
            locked = false
        }
    }

    /// Someone who just typed a pairing code doesn't need to prove it again.
    func justPaired() { (locked, asked) = (false, true) }
}

struct Root: View {
    @Environment(Store.self) private var store
    @Environment(AppLock.self) private var lock
    @Environment(\.scenePhase) private var phase
    private let session = Session.shared

    var body: some View {
        ZStack {
            Theme.bg.ignoresSafeArea()
            if !session.isPaired {
                SignInView().transition(.opacity)
            } else if lock.locked {
                LockView().transition(.opacity)
            } else {
                Tabs().transition(.opacity)
            }
        }
        .animation(.easeOut(duration: 0.3), value: session.isPaired)
        // Fade when unlocking only: a fade while locking would show the data on its way out.
        .animation(lock.locked ? nil : .easeOut(duration: 0.3), value: lock.locked)
        .privacyCover()
        .onChange(of: phase, initial: true) { _, p in lock.phaseChanged(p) }
        .onChange(of: session.isPaired) { _, paired in if !paired { store.reset() } }
    }
}

/// Hides personal data in the app switcher. Sheets sit above the root view (and the lock screen), so they apply it too.
private struct PrivacyCover: ViewModifier {
    let sheet: Bool
    @Environment(\.scenePhase) private var phase
    @Environment(AppLock.self) private var lock
    func body(content: Content) -> some View {
        content.overlay { if phase == .background || (sheet && lock.locked) { Theme.bg.ignoresSafeArea() } }
    }
}

extension View {
    func privacyCover(sheet: Bool = false) -> some View { modifier(PrivacyCover(sheet: sheet)) }
}

struct Tabs: View {
    @Environment(Store.self) private var store
    @Environment(Router.self) private var router

    var body: some View {
        @Bindable var router = router
        TabView(selection: $router.tab) {
            HomeView().tabItem { Label("Home", systemImage: "house.fill") }.tag(AppTab.home)
            MediaView().tabItem { Label("Media", systemImage: "play.rectangle.fill") }.tag(AppTab.media)
            LabView().tabItem { Label("Lab", systemImage: "server.rack") }.tag(AppTab.lab)
            AgentsView().tabItem { Label("Agents", systemImage: "rectangle.split.3x1.fill") }.tag(AppTab.agents).badge(waiting)
            HealthView().tabItem { Label("Health", systemImage: "heart.fill") }.tag(AppTab.health)
        }
        .tint(Theme.accent)
        .sensoryFeedback(.selection, trigger: router.tab)
    }

    private var waiting: Int {
        store.agents.sections?.board.data?.columns.first { $0.key == "blocked" }?.count
            ?? store.home.sections?.waiting.data?.count ?? 0
    }
}

struct LockView: View {
    @Environment(AppLock.self) private var lock

    var body: some View {
        VStack(spacing: 18) {
            Spacer()
            Image(systemName: "lock.fill").font(.system(size: 40)).foregroundStyle(Theme.accent)
            Text("Dashboard is locked").font(.title2.weight(.semibold))
            Spacer()
            MainButton(title: "Unlock") { Task { await lock.unlock() } }
        }
        .padding(28)
    }
}

struct MainButton: View {
    let title: String
    var busy = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            ZStack {
                Text(title).opacity(busy ? 0 : 1)
                if busy { ProgressView().tint(Theme.onAccent) }
            }
            .font(.headline).foregroundStyle(Theme.onAccent)
            .frame(maxWidth: .infinity, minHeight: 54)
            .background(Theme.accent, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        }
        .buttonStyle(Press())
        .disabled(busy)
    }
}

struct SignInView: View {
    @Environment(AppLock.self) private var lock
    @State private var address = Session.shared.server
    @State private var code = ""
    @State private var busy = false
    @State private var problem: String?
    @FocusState private var focus: Field?

    private enum Field { case address, code }
    private var ready: Bool { code.count == 6 && !address.trimmingCharacters(in: .whitespaces).isEmpty }

    var body: some View {
        ScrollView {
            VStack(spacing: 14) {
                Text("Connect to home").font(.largeTitle.bold()).padding(.top, 72)
                Text("Enter your dashboard's address and the one-time code from your home server. You only do this once.")
                    .foregroundStyle(Theme.sub).multilineTextAlignment(.center).padding(.bottom, 18)
                field(TextField("dash.example.com", text: $address)
                    .textContentType(.URL).keyboardType(.URL).textInputAutocapitalization(.never).autocorrectionDisabled()
                    .submitLabel(.next).onSubmit { focus = .code }
                    .focused($focus, equals: .address).accessibilityIdentifier("address"))
                field(TextField("6-digit code", text: $code)
                    .textContentType(.oneTimeCode).keyboardType(.numberPad)
                    .font(.title2.weight(.semibold).monospacedDigit())
                    .focused($focus, equals: .code).accessibilityIdentifier("code"))
                if let message = problem ?? (Session.shared.signedOutByServer ? "This phone was signed out. Get a new code to connect again." : nil) {
                    Text(message).font(.subheadline).foregroundStyle(Theme.warn).multilineTextAlignment(.center)
                        .accessibilityIdentifier("problem")
                }
                MainButton(title: "Connect", busy: busy, action: connect).opacity(ready ? 1 : 0.45).disabled(!ready).padding(.top, 10)
            }
            .multilineTextAlignment(.center)
            .padding(.horizontal, 28)
        }
        .scrollDismissesKeyboard(.interactively)
        .onChange(of: code) { _, new in
            let digits = String(new.filter { ("0"..."9").contains($0) }.prefix(6))
            if digits != new { code = digits }
        }
        .sensoryFeedback(.error, trigger: problem) { _, new in new != nil }
    }

    private func field(_ content: some View) -> some View {
        content.frame(minHeight: 56).padding(.horizontal, 16)
            .background(Theme.raised, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    private func connect() {
        guard ready, !busy else { return }
        (busy, problem, focus) = (true, nil, nil)
        Task {
            do {
                try await Session.shared.pair(server: address, code: code)
                lock.justPaired()
            } catch {
                problem = (error as? APIError)?.errorDescription ?? "That didn't work. Try again"
                code = ""
            }
            busy = false
        }
    }
}

/// Common look for everything that slides up from the bottom.
struct SheetFrame<Content: View>: View {
    @ViewBuilder var content: Content

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) { content }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 20).padding(.top, 28).padding(.bottom, 32)
        }
        .foregroundStyle(Theme.text)
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
        .presentationCornerRadius(34)
        .presentationBackground(Theme.card)
        .preferredColorScheme(.dark)
        .privacyCover(sheet: true)
    }
}
