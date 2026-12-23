import Foundation
import GlanceKit
import Observation
import Security
import UIKit

enum APIError: LocalizedError {
    case badAddress, unauthorized, offline, server(String)

    var errorDescription: String? {
        switch self {
        case .badAddress: return "That address doesn't look right. Try something like dash.example.com"
        case .unauthorized: return "This phone is no longer signed in"
        case .offline: return "Can't reach home"
        case .server(let message): return message
        }
    }
}

/// Which server this phone is paired with, and every request made to it.
@MainActor
@Observable
final class Session {
    static let shared = Session()

    private(set) var isPaired: Bool
    /// Set when the server rejects a token that used to work; shown on the sign-in screen.
    private(set) var signedOutByServer = false
    var server: String { didSet { UserDefaults.standard.set(server, forKey: "server") } }

    /// Made-up data from the app bundle, for UI tests and screenshots. No network.
    let demo = ProcessInfo.processInfo.arguments.contains("-demo")

    @ObservationIgnored private var token: String?
    @ObservationIgnored private let http: URLSession = {
        let c = URLSessionConfiguration.ephemeral  // nothing private in the shared URL cache
        c.timeoutIntervalForRequest = 25
        c.waitsForConnectivity = false
        return URLSession(configuration: c, delegate: NoRedirects(), delegateQueue: nil)
    }()

    private init() {
        server = UserDefaults.standard.string(forKey: "server") ?? ""
        token = Keychain.token
        isPaired = token != nil || ProcessInfo.processInfo.arguments.contains("-demo")
        if ProcessInfo.processInfo.arguments.contains("-signedOut") { isPaired = false }
    }

    func pair(server text: String, code: String) async throws {
        guard let base = ServerAddress.normalize(text) else { throw APIError.badAddress }
        var req = URLRequest(url: base.appendingPathComponent("api/pair"), timeoutInterval: 15)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.httpBody = try JSONSerialization.data(withJSONObject: ["code": code, "device": UIDevice.current.model])
        let (data, status) = try await send(req)
        let body = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
        guard status == 200, let new = body?["token"] as? String else {
            switch status {
            case 403: throw APIError.server("That code is wrong or has expired")
            case 429: throw APIError.server("Too many tries. Wait 15 minutes and get a new code")
            default: throw APIError.server("No dashboard answered at that address")
            }
        }
        guard Keychain.save(new) else { throw APIError.server("Couldn't save the sign-in on this phone") }
        token = new
        server = base.absoluteString
        signedOutByServer = false
        isPaired = true
    }

    func signOut(byServer: Bool = false) {
        Keychain.clear()
        token = nil
        PageCache.clear()
        ImageStore.shared.clear()
        signedOutByServer = byServer
        isPaired = false
    }

    /// Asks home to pull a slow source now. Returns once the new numbers are in.
    func refreshUsage(tab: String) async throws {
        if demo {
            try await Task.sleep(for: .seconds(1))
            Demo.usageRefreshed = true
            return
        }
        _ = try await get("api/refresh/usage", query: ["tab": tab], method: "POST", timeout: 60)
    }

    func get(_ path: String, query: [String: String] = [:], method: String = "GET", timeout: TimeInterval = 25) async throws -> Data {
        if demo { return try Demo.data(path, ref: query["ref"] ?? "") }
        guard let token, let base = ServerAddress.normalize(server) else { throw APIError.unauthorized }
        var parts = URLComponents(url: base.appendingPathComponent(path), resolvingAgainstBaseURL: false)
        if !query.isEmpty {
            parts?.queryItems = query.sorted { $0.key < $1.key }.map { URLQueryItem(name: $0.key, value: $0.value) }
        }
        guard let url = parts?.url else { throw APIError.badAddress }
        var req = URLRequest(url: url, timeoutInterval: timeout)
        req.httpMethod = method
        req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        let (data, status) = try await send(req)
        if status == 401 {
            // Ignore a late answer to a token that has since been replaced.
            if self.token == token { signOut(byServer: true) }
            throw APIError.unauthorized
        }
        guard status == 200 else { throw APIError.server("Home answered with an error (\(status))") }
        return data
    }

    private func send(_ req: URLRequest) async throws -> (Data, Int) {
        do {
            let (data, resp) = try await http.data(for: req)
            return (data, (resp as? HTTPURLResponse)?.statusCode ?? 0)
        } catch let e as URLError where e.code == .cancelled {
            throw CancellationError()
        } catch is URLError {
            throw APIError.offline
        }
    }
}

/// The server never redirects, so a redirect means something else answered. Don't send it the token.
private final class NoRedirects: NSObject, URLSessionTaskDelegate {
    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) {
        completionHandler(nil)
    }
}

@MainActor
enum Demo {
    static var usageRefreshed = false

    static func data(_ path: String, ref: String) throws -> Data {
        if path.hasPrefix("api/img/") { return picture(ref, icon: path.hasSuffix("/icon")) }
        guard path.hasPrefix("api/page/"),
              let url = Bundle.main.url(forResource: "demo-" + path.dropFirst(9), withExtension: "json")
        else { throw APIError.offline }
        let data = try Data(contentsOf: url)
        guard usageRefreshed else { return DemoData.expand(data) }
        return DemoData.expand(Data(String(decoding: data, as: UTF8.self).replacingOccurrences(of: "@t-1260", with: "@t-0").utf8))
    }

    /// Bright stand-in artwork, so screenshots show whether text stays readable on top of a picture.
    private static func picture(_ ref: String, icon: Bool) -> Data {
        let hue = CGFloat(ref.unicodeScalars.reduce(0) { ($0 * 31 + Int($1.value)) % 360 }) / 360
        let size = icon ? CGSize(width: 128, height: 128) : CGSize(width: 600, height: 600)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        return UIGraphicsImageRenderer(size: size, format: format).pngData { context in
            if !icon {
                UIColor(hue: hue, saturation: 0.25, brightness: 0.95, alpha: 1).setFill()
                context.fill(CGRect(origin: .zero, size: size))
            }
            UIColor(hue: hue, saturation: 0.65, brightness: 0.85, alpha: 1).setFill()
            context.cgContext.fillEllipse(in: CGRect(origin: .zero, size: size).insetBy(dx: size.width * 0.12, dy: size.height * 0.12))
        }
    }
}

private enum Keychain {
    private static let query: [String: Any] = [
        kSecClass as String: kSecClassGenericPassword,
        kSecAttrService as String: "dashboard",
        kSecAttrAccount as String: "device-token",
    ]

    static var token: String? {
        var q = query
        q[kSecReturnData as String] = true
        q[kSecMatchLimit as String] = kSecMatchLimitOne
        var out: AnyObject?
        guard SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess, let d = out as? Data else { return nil }
        return String(data: d, encoding: .utf8)
    }

    static func save(_ token: String) -> Bool {
        clear()
        var q = query
        q[kSecValueData as String] = Data(token.utf8)
        q[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
        return SecItemAdd(q as CFDictionary, nil) == errSecSuccess
    }

    static func clear() { SecItemDelete(query as CFDictionary) }
}
