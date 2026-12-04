import Foundation
import Security

/// Home Assistant over its REST API: a server address and a long-lived access token
/// (Home Assistant → your profile → Security → Long-lived access tokens). Both are kept in
/// the login keychain.
final class HomeAssistantPlugin: EdgePlugin {
    static let shared = HomeAssistantPlugin()
    let id = "homeassistant", name = "Home Assistant", symbol = "house.circle.fill", category = "Home"

    private static let entity = PluginOption(id: "entity", label: "Device", kind: .choice)
    let actions = [
        PluginAction(id: "toggle", name: "Toggle", symbol: "power", options: [entity]),
        PluginAction(id: "turnOn", name: "Turn On", symbol: "power.circle.fill", options: [entity]),
        PluginAction(id: "turnOff", name: "Turn Off", symbol: "power.circle", options: [entity]),
        PluginAction(id: "scene", name: "Activate Scene", symbol: "sparkles",
                     options: [PluginOption(id: "scene", label: "Scene", kind: .choice)]),
        PluginAction(id: "script", name: "Run Script", symbol: "scroll.fill",
                     options: [PluginOption(id: "script", label: "Script", kind: .choice)]),
        PluginAction(id: "service", name: "Call Service", symbol: "gearshape.2.fill", options: [
            PluginOption(id: "service", label: "Service", kind: .text(placeholder: "lock.lock")),
            PluginOption(id: "entity", label: "Entity", kind: .text(placeholder: "lock.front_door")),
            PluginOption(id: "data", label: "Extra data (JSON)", kind: .text(placeholder: "{\"brightness_pct\": 30}")),
        ]),
    ]

    /// Domains offered for Toggle / Turn On / Turn Off.
    private static let switchable: Set = ["light", "switch", "fan", "cover", "input_boolean", "media_player",
                                          "climate", "humidifier", "siren", "vacuum", "automation"]

    // MARK: settings

    /// The address and the token are one keychain item, so the address can't be pointed
    /// elsewhere (to collect the token) without the keychain's per-app access check.
    private struct Credentials: Codable { var url = ""; var token = "" }

    private var credentials: Credentials {
        get {
            guard let raw = Keychain.read("Home Assistant") else { return Credentials() }
            if let c = try? JSONDecoder().decode(Credentials.self, from: Data(raw.utf8)) { return c }
            // Older builds kept only the token here and the address in preferences.
            let c = Credentials(url: UserDefaults.standard.string(forKey: "homeAssistantURL") ?? "", token: raw)
            self.credentials = c
            UserDefaults.standard.removeObject(forKey: "homeAssistantURL")
            return c
        }
        set {
            let json = (try? JSONEncoder().encode(newValue)).map { String(decoding: $0, as: UTF8.self) } ?? ""
            Keychain.write("Home Assistant", newValue.url.isEmpty && newValue.token.isEmpty ? "" : json)
        }
    }

    var url: String {
        get { credentials.url }
        set { credentials.url = newValue.trimmingCharacters(in: .whitespaces) }
    }
    var token: String {
        get { credentials.token }
        set { credentials.token = newValue.trimmingCharacters(in: .whitespacesAndNewlines) }
    }
    var isConfigured: Bool { let c = credentials; return !c.url.isEmpty && !c.token.isEmpty }

    /// "Connected to Home Assistant 2026.11" or an error.
    func test() async throws -> String {
        let data = try await request("GET", "/api/config")
        let v = (try? JSONSerialization.jsonObject(with: data) as? [String: Any])?["version"] as? String
        return "Connected" + (v.map { " to Home Assistant \($0)" } ?? "")
    }

    // MARK: plugin

    func choices(for option: String) async throws -> [PluginChoice] {
        guard isConfigured else { throw PluginError("Set up Home Assistant in the Plugins tab") }
        let states = try await self.states()
        let wanted: (String) -> Bool = switch option {
        case "scene": { $0 == "scene" }
        case "script": { $0 == "script" }
        default: { Self.switchable.contains($0) }
        }
        return states.compactMap { s -> PluginChoice? in
            guard let id = s["entity_id"] as? String, let domain = id.split(separator: ".").first, wanted(String(domain)) else { return nil }
            let friendly = (s["attributes"] as? [String: Any])?["friendly_name"] as? String ?? id
            return PluginChoice(id: id, label: "\(friendly) (\(id))")
        }.sorted { $0.label.localizedCaseInsensitiveCompare($1.label) == .orderedAscending }
    }

    @MainActor func run(_ action: String, _ params: [String: String]) async throws -> String? {
        guard isConfigured else { throw PluginError("Set up Home Assistant in the Plugins tab") }
        switch action {
        case "toggle", "turnOn", "turnOff":
            guard let entity = params["entity"], !entity.isEmpty else { throw PluginError("Choose a device") }
            let service = ["toggle": "toggle", "turnOn": "turn_on", "turnOff": "turn_off"][action]!
            try await call("homeassistant", service, ["entity_id": entity])
            return try? await describe(entity)
        case "scene", "script":
            guard let entity = params[action], !entity.isEmpty else { throw PluginError("Choose a \(action)") }
            try await call(action, "turn_on", ["entity_id": entity])
            return try? await friendlyName(entity)
        case "service":
            let parts = (params["service"] ?? "").split(separator: ".", maxSplits: 1).map(String.init)
            guard parts.count == 2 else { throw PluginError("Service must look like domain.service") }
            var body: [String: Any] = [:]
            if let d = params["data"], !d.isEmpty {
                guard let obj = try? JSONSerialization.jsonObject(with: Data(d.utf8)) as? [String: Any] else {
                    throw PluginError("Extra data isn't a JSON object")
                }
                body = obj
            }
            if let e = params["entity"], !e.isEmpty { body["entity_id"] = e }
            try await call(parts[0], parts[1], body)
            return parts.joined(separator: ".")
        default:
            throw PluginError("Unknown action")
        }
    }

    // MARK: REST

    private func call(_ domain: String, _ service: String, _ body: [String: Any]) async throws {
        _ = try await request("POST", "/api/services/\(domain)/\(service)", body: body)
    }

    private func states() async throws -> [[String: Any]] {
        try JSONSerialization.jsonObject(with: try await request("GET", "/api/states")) as? [[String: Any]] ?? []
    }

    /// "Office Light: on"
    private func describe(_ entity: String) async throws -> String {
        try await Task.sleep(for: .milliseconds(300))           // let the state settle
        let s = try JSONSerialization.jsonObject(with: try await request("GET", "/api/states/\(entity)")) as? [String: Any]
        let name = (s?["attributes"] as? [String: Any])?["friendly_name"] as? String ?? entity
        return "\(name): \(s?["state"] as? String ?? "?")"
    }

    private func friendlyName(_ entity: String) async throws -> String {
        let s = try JSONSerialization.jsonObject(with: try await request("GET", "/api/states/\(entity)")) as? [String: Any]
        return (s?["attributes"] as? [String: Any])?["friendly_name"] as? String ?? entity
    }

    /// No redirects: a redirect could carry the token to another server.
    private final class NoRedirects: NSObject, URLSessionTaskDelegate {
        func urlSession(_ s: URLSession, task: URLSessionTask, willPerformHTTPRedirection r: HTTPURLResponse,
                        newRequest: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) { completionHandler(nil) }
    }
    private static let session = URLSession(configuration: .ephemeral, delegate: NoRedirects(), delegateQueue: nil)

    private func request(_ method: String, _ path: String, body: [String: Any]? = nil) async throws -> Data {
        let c = credentials                                    // one keychain read per request
        var base = c.url
        while base.hasSuffix("/") { base.removeLast() }
        guard let u = URL(string: base + path), let scheme = u.scheme, ["http", "https"].contains(scheme) else {
            throw PluginError("The Home Assistant address isn't a valid URL")
        }
        var req = URLRequest(url: u, timeoutInterval: 10)
        req.httpMethod = method
        req.setValue("Bearer \(c.token)", forHTTPHeaderField: "Authorization")
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        if let body { req.httpBody = try JSONSerialization.data(withJSONObject: body) }
        let (data, resp) = try await Self.session.data(for: req)
        switch (resp as? HTTPURLResponse)?.statusCode ?? 0 {
        case 200..<300: return data
        case 300..<400: throw PluginError("Home Assistant redirected; use the final address (https?)")
        case 401: throw PluginError("Home Assistant rejected the token")
        case 404: throw PluginError("Not found in Home Assistant: \(path)")
        case let code: throw PluginError("Home Assistant answered HTTP \(code)")
        }
    }
}

/// Generic passwords in the login keychain, under the service "EdgePad".
enum Keychain {
    static func read(_ account: String) -> String? {
        var out: CFTypeRef?
        let q: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: "EdgePad",
                                kSecAttrAccount as String: account, kSecReturnData as String: true]
        guard SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess, let data = out as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    static func write(_ account: String, _ value: String) {
        let q: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: "EdgePad",
                                kSecAttrAccount as String: account]
        SecItemDelete(q as CFDictionary)
        guard !value.isEmpty else { return }
        var add = q
        add[kSecValueData as String] = Data(value.utf8)
        SecItemAdd(add as CFDictionary, nil)
    }
}
