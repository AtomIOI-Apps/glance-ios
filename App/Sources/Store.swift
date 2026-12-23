import Foundation
import GlanceKit
import Observation
import SwiftUI

/// Loads one page and keeps the last copy on the phone, so the app opens with something to show.
@MainActor
@Observable
final class PageLoader<S: Decodable & Sendable> {
    let name: String
    private(set) var sections: S?
    /// When the data on screen was fetched.
    private(set) var asOf: Date?
    /// Why the last refresh failed; nil when the screen is current.
    private(set) var failure: String?
    @ObservationIgnored private var generation = 0

    init(_ name: String) {
        self.name = name
        guard !Session.shared.demo, let (data, date) = PageCache.read(name),
              let page = try? Wire.decode(Page<S>.self, from: data) else { return }
        sections = page.sections
        asOf = date
    }

    func load(range: String? = nil) async {
        generation += 1
        let mine = generation
        do {
            let data = try await Session.shared.get("api/page/\(name)", query: range.map { ["range": $0] } ?? [:])
            let page = try Wire.decode(Page<S>.self, from: data)
            guard mine == generation else { return }  // a newer request (another range) is on its way
            sections = page.sections
            asOf = Date()
            failure = nil
            if !Session.shared.demo, Session.shared.isPaired { PageCache.write(name, data) }
        } catch is CancellationError {
        } catch {
            guard mine == generation else { return }
            failure = (error as? APIError)?.errorDescription ?? "Home sent something this app can't read"
        }
    }

    func reset() {
        generation += 1
        (sections, asOf, failure) = (nil, nil, nil)
    }
}

/// All five pages. Lives as long as the app, so switching tabs is instant.
@MainActor
@Observable
final class Store {
    let home = PageLoader<HomePage>("home")
    let media = PageLoader<MediaPage>("media")
    let lab = PageLoader<LabPage>("lab")
    let agents = PageLoader<AgentsPage>("agents")
    let health = PageLoader<HealthPage>("health")

    func reset() {
        home.reset(); media.reset(); lab.reset(); agents.reset(); health.reset()
    }
}

/// Last good copy of each page. Encrypted while the phone is locked and left out of backups.
enum PageCache {
    private static var dir: URL {
        FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0].appendingPathComponent("pages")
    }

    static func read(_ name: String) -> (Data, Date)? {
        let url = dir.appendingPathComponent(name + ".json")
        guard let data = try? Data(contentsOf: url),
              let date = try? url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate
        else { return nil }
        return (data, date)
    }

    static func write(_ name: String, _ data: Data) {
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        try? data.write(to: dir.appendingPathComponent(name + ".json"), options: [.atomic, .completeFileProtection])
    }

    static func clear() { try? FileManager.default.removeItem(at: dir) }
}

/// Artwork comes through the home server and needs the sign-in, which AsyncImage can't send.
@MainActor
final class ImageStore {
    static let shared = ImageStore()
    private let cache = NSCache<NSString, UIImage>()
    private var running: [String: Task<UIImage?, Never>] = [:]

    private init() { cache.totalCostLimit = 60 << 20 }

    func cached(_ key: String) -> UIImage? { cache.object(forKey: key as NSString) }

    func clear() {
        running.values.forEach { $0.cancel() }
        running = [:]
        cache.removeAllObjects()
    }

    func image(kind: String, ref: String, width: Int) async -> UIImage? {
        let key = "\(kind)|\(ref)|\(width)"
        if let hit = cached(key) { return hit }
        if let task = running[key] { return await task.value }
        let task = Task<UIImage?, Never> {
            guard let data = try? await Session.shared.get("api/img/\(kind)", query: ["ref": ref, "w": "\(width)"]),
                  let raw = UIImage(data: data) else { return nil }
            return await raw.byPreparingForDisplay() ?? raw
        }
        running[key] = task
        let image = await task.value
        running[key] = nil
        if let image, !task.isCancelled {
            let pixels = image.size.width * image.scale * image.size.height * image.scale
            cache.setObject(image, forKey: key as NSString, cost: Int(pixels) * 4)
        }
        return image
    }
}

struct RemoteImage: View {
    let kind: String
    let ref: String?
    var width = 400
    var mode: ContentMode = .fill
    @State private var image: UIImage?

    var body: some View {
        // The clear base takes the offered size; the picture only fills it and never changes the layout.
        Color.clear
            .overlay {
                if let image {
                    Image(uiImage: image).resizable().aspectRatio(contentMode: mode).transition(.opacity)
                }
            }
            .clipped()
            .accessibilityHidden(true)
            .task(id: ref) {
                guard let ref else { image = nil; return }
                if let hit = ImageStore.shared.cached("\(kind)|\(ref)|\(width)") { image = hit; return }
                image = nil
                let got = await ImageStore.shared.image(kind: kind, ref: ref, width: width)
                guard !Task.isCancelled else { return }
                withAnimation(.easeOut(duration: 0.25)) { image = got }
            }
    }
}
