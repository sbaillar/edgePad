import AppKit

/// One-click gesture set-ups for apps and websites: the Apps & Websites tab suggests the ones
/// for apps on this Mac, and the Bottom Strip page offers those that use the strip.
struct Preset: Identifiable {
    let id: String
    let title: String           // "Finder: swipe back and forward"
    let apps: [(id: String, name: String)]
    var site: String? = nil
    var plugin: String? = nil   // a catalog plugin it needs
    var actions: [String: Action] = [:]
    var slides: [String: SlideControl] = [:]

    var usesBottomStrip: Bool {
        Config.bottomStripKeys.contains { actions[$0] != nil } || slides["bottomSlide"] != nil
    }

    /// The apps it's for that are on this Mac (a website's is always available).
    var installed: [(id: String, name: String)] {
        apps.filter { NSWorkspace.shared.urlForApplication(withBundleIdentifier: $0.id) != nil }
    }
    var available: Bool { site != nil || !installed.isEmpty }

    private static func keys(_ k: String) -> Action { Action(type: .keys, value: k) }
    private static func plug(_ v: String) -> Action { Action(type: .plugin, value: v) }
    private static func stepKeys(_ label: String, up: String, down: String) -> SlideControl {
        SlideControl(kind: .keys, up: up, down: down, label: label)
    }

    static let all: [Preset] = [
        Preset(id: "browsers", title: "Browsers: swipe the bottom strip to switch tabs",
               apps: [("com.google.Chrome", "Google Chrome"), ("com.microsoft.edgemac", "Microsoft Edge"),
                      ("com.apple.Safari", "Safari"), ("company.thebrowser.Browser", "Arc")],
               actions: ["swipeRight": keys("ctrl+tab"), "swipeLeft": keys("ctrl+shift+tab")]),
        Preset(id: "youtube", title: "YouTube: swipe to skip 10 s, tap to play or pause", apps: [], site: "youtube.com",
               plugin: "youtube",
               actions: ["swipeRight": plug("youtube/forward"), "swipeLeft": plug("youtube/back"), "tap": plug("youtube/playPause")]),
        Preset(id: "youtubeScrub", title: "YouTube: slide along the bottom strip to scrub 5 s a step", apps: [], site: "youtube.com",
               actions: ["tap": plug("youtube/playPause")], slides: ["bottomSlide": stepKeys("Seek", up: "right", down: "left")]),
        Preset(id: "finder", title: "Finder: swipe the bottom strip to go back and forward",
               apps: [("com.apple.finder", "Finder")],
               actions: ["swipeRight": keys("cmd+]"), "swipeLeft": keys("cmd+[")]),
        Preset(id: "editors", title: "VS Code and Cursor: swipe the bottom strip to switch editor tabs",
               apps: [("com.microsoft.VSCode", "Visual Studio Code"), ("com.todesktop.230313mzl4w4u92", "Cursor"),
                      ("com.exafunction.windsurf", "Windsurf")],
               actions: ["swipeRight": keys("cmd+alt+right"), "swipeLeft": keys("cmd+alt+left")]),
        Preset(id: "slack", title: "Slack: swipe the bottom strip to the next or previous unread",
               apps: [("com.tinyspeck.slackmacgap", "Slack")],
               actions: ["swipeRight": keys("alt+shift+down"), "swipeLeft": keys("alt+shift+up")]),
        Preset(id: "spotify", title: "Spotify: bottom strip skips and plays, hold to like the song",
               apps: [("com.spotify.client", "Spotify")], plugin: "spotify",
               actions: ["swipeRight": Action(type: .next), "swipeLeft": Action(type: .previous),
                         "tap": Action(type: .playPause), "bottomHold": plug("spotify/like")]),
        Preset(id: "music", title: "Music: bottom strip skips and plays",
               apps: [("com.apple.Music", "Music")],
               actions: ["swipeRight": Action(type: .next), "swipeLeft": Action(type: .previous), "tap": Action(type: .playPause)]),
        Preset(id: "zoom", title: "Zoom: tap the top right corner to mute",
               apps: [("us.zoom.xos", "zoom.us")], plugin: "zoom", actions: ["topRightTap": plug("zoom/mute")]),
        Preset(id: "teams", title: "Teams: tap the top right corner to mute",
               apps: [("com.microsoft.teams2", "Microsoft Teams")], plugin: "teams", actions: ["topRightTap": plug("teams/mute")]),
        Preset(id: "zoomIn", title: "Preview and Figma: slide the right edge to zoom",
               apps: [("com.apple.Preview", "Preview"), ("com.figma.Desktop", "Figma")],
               slides: ["rightEdge": stepKeys("Zoom", up: "cmd+=", down: "cmd+-")]),
    ]

    /// Whether every app it's for (that's installed) already has these gestures.
    func added(to c: Config) -> Bool {
        let ids = site.map { [AppProfile.sitePrefix + $0] } ?? installed.map(\.id)
        guard !ids.isEmpty else { return false }
        return ids.allSatisfy { id in
            guard let p = c.profile(for: id) else { return false }
            return actions.allSatisfy { p.actions[$0.key] == $0.value } && slides.allSatisfy { p.slides[$0.key] == $0.value }
        }
    }

    /// Adds (or updates) a profile for each installed app, or the website, with these gestures.
    func apply(to c: inout Config) {
        if let plugin, !Plugins.isInstalled(plugin) { Catalog.installBundled(plugin) }
        let targets = site.map { [(AppProfile.sitePrefix + $0, $0)] } ?? installed.map { ($0.id, $0.name) }
        for (id, name) in targets {
            if c.profile(for: id) == nil { c.profiles.append(AppProfile(bundleID: id, name: name)) }
            guard let i = c.profiles.firstIndex(where: { $0.bundleID == id }) else { continue }
            for (k, a) in actions { c.profiles[i].actions[k] = a }
            for (k, v) in slides { c.profiles[i].slides[k] = v }
            // A strip slide and swipes on the same strip: the slide would win, so swipes go.
            if slides["bottomSlide"] != nil { c.profiles[i].actions["swipeLeft"] = nil; c.profiles[i].actions["swipeRight"] = nil }
            if actions["swipeLeft"] != nil || actions["swipeRight"] != nil { c.profiles[i].slides["bottomSlide"] = nil }
        }
    }
}
