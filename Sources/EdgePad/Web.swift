import AppKit

/// Which website the browser in front is showing, for gestures set per website. While a
/// browser is in front (and some website has gestures), the front window's title is checked
/// every ¾ s through Accessibility; when it changes, the tab's address is asked for over
/// AppleScript (macOS asks you once per browser). Firefox has no AppleScript: there the
/// title is matched against the site's name ("youtube.com" ↔ "… - YouTube").
final class WebContext {
    static let shared = WebContext()

    /// The front tab's host, e.g. "www.youtube.com". Main thread.
    private(set) var host: String?
    var onChange: (() -> Void)?

    /// Browsers, and how to ask each for the front tab's address (nil: no AppleScript).
    static let browsers: [String: String?] = {
        let chromium = ["com.google.Chrome", "com.google.Chrome.beta", "com.brave.Browser", "com.microsoft.edgemac",
                        "company.thebrowser.Browser", "org.chromium.Chromium", "com.vivaldi.Vivaldi", "com.operasoftware.Opera"]
        var d: [String: String?] = [:]
        for id in chromium { d[id] = "tell application id \"\(id)\" to get URL of active tab of front window" }
        d["com.apple.Safari"] = "tell application id \"com.apple.Safari\" to get URL of front document"
        d["com.apple.SafariTechnologyPreview"] = "tell application id \"com.apple.SafariTechnologyPreview\" to get URL of front document"
        d["org.mozilla.firefox"] = .some(nil)
        d["app.zen-browser.zen"] = .some(nil)
        return d
    }()

    static func isBrowser(_ id: String?) -> Bool { id.map { browsers[$0] != nil } ?? false }

    private var timer: Timer?
    private var app: NSRunningApplication?
    private var lastTitle: String?
    private var sites: [String] = []
    private let queue = DispatchQueue(label: "casa.baillargeon.edgepad.web")

    /// Watch `front` if it's a browser and there are website gestures; otherwise stop.
    func watch(_ front: NSRunningApplication?, sites: [String]) {
        self.sites = sites
        let browser = front.flatMap { Self.isBrowser($0.bundleIdentifier) ? $0 : nil }
        guard let browser, !sites.isEmpty else {
            timer?.invalidate(); timer = nil; app = nil; lastTitle = nil
            set(nil)
            return
        }
        if browser != app { app = browser; lastTitle = nil }
        if timer == nil {
            timer = Timer.scheduledTimer(withTimeInterval: 0.75, repeats: true) { [weak self] _ in self?.poll() }
            timer?.tolerance = 0.25
        }
        poll()
    }

    private func poll() {
        guard let app else { return }
        let title = Self.windowTitle(app.processIdentifier)
        guard title != lastTitle else { return }
        lastTitle = title
        guard let id = app.bundleIdentifier, let script = Self.browsers[id] ?? nil else {
            set(matchTitle(title))
            return
        }
        queue.async { [weak self] in
            var err: NSDictionary?
            let url = NSAppleScript(source: script)?.executeAndReturnError(&err).stringValue
            DispatchQueue.main.async {
                guard let self else { return }
                self.set(url.flatMap { URL(string: $0)?.host } ?? self.matchTitle(title))
            }
        }
    }

    private func set(_ h: String?) {
        let h = h?.lowercased()
        guard h != host else { return }
        host = h
        onChange?()
    }

    /// A site whose name is in the title: "youtube.com" for "Some video - YouTube".
    private func matchTitle(_ title: String?) -> String? {
        guard let t = title?.lowercased() else { return nil }
        return sites.first { site in
            let name = site.split(separator: ".").dropLast().last.map(String.init) ?? site
            return name.count >= 3 && t.contains(name)
        }
    }

    private static func windowTitle(_ pid: pid_t) -> String? {
        let ax = AXUIElementCreateApplication(pid)
        var w: CFTypeRef?, t: CFTypeRef?
        guard AXUIElementCopyAttributeValue(ax, kAXFocusedWindowAttribute as CFString, &w) == .success,
              let win = w, CFGetTypeID(win) == AXUIElementGetTypeID(),
              AXUIElementCopyAttributeValue(win as! AXUIElement, kAXTitleAttribute as CFString, &t) == .success else { return nil }
        return t as? String
    }
}

extension AppProfile {
    static let sitePrefix = "site:"
    /// A website's gestures ("site:youtube.com") rather than an app's.
    var site: String? { bundleID.hasPrefix(Self.sitePrefix) ? String(bundleID.dropFirst(Self.sitePrefix.count)) : nil }

    /// "YouTube.com", "https://www.youtube.com/watch…", "m.youtube.com" → "youtube.com"
    static func siteName(_ input: String) -> String? {
        var s = input.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if let h = URL(string: s)?.host, s.contains("://") { s = h }
        s = String(s.split(separator: "/").first ?? "")
        for p in ["www.", "m."] where s.hasPrefix(p) { s.removeFirst(p.count) }
        return s.contains(".") && !s.contains(" ") ? s : nil
    }
}

extension Config {
    /// Website gestures for `host` (the site itself or any subdomain of it).
    func siteProfile(host: String?) -> AppProfile? {
        guard let host else { return nil }
        return profiles.first { p in p.site.map { host == $0 || host.hasSuffix("." + $0) } ?? false }
    }

    var sites: [String] { profiles.compactMap(\.site) }
}
