// EdgePad's gesture tests: scripts/test.sh compiles them with the app's sources (all but its
// main.swift) and runs them. Touches are simulated frames; every action is a shell command
// that appends to a file, so nothing is pressed, played or shown.
import AppKit

@main struct Tests {
    static var failures = 0, passed = 0
    static let out = FileManager.default.temporaryDirectory.appendingPathComponent("edgepad-tests-\(getpid())")

    static func check(_ ok: Bool, _ what: String, file: StaticString = #file, line: UInt = #line) {
        if ok { passed += 1 } else { failures += 1; print("FAIL \(what) (line \(line))") }
    }

    /// A shell action that notes `word` when it runs.
    static func note(_ word: String) -> Action { Action(type: .shell, value: "echo \(word) >> '\(out.path)'") }
    static func fired() -> [String] {
        ((try? String(contentsOf: out, encoding: .utf8)) ?? "").split(separator: "\n").map(String.init)
    }
    static func wait(_ s: Double) { RunLoop.main.run(until: Date() + s) }

    /// Simulated pad, 160 × 100 mm.
    final class Pad {
        let engine: GestureEngine
        var t = 1000.0, id: Int32 = 1
        init(_ e: GestureEngine) { engine = e }
        func frame(_ pts: [(Double, Double, Double)]) {
            engine.handle(TouchFrame(device: 1, contacts: pts.map {
                .init(id: id, x: $0.0 * 160, y: $0.1 * 100, nx: $0.0, ny: $0.1, size: $0.2) }, time: t, widthMM: 160, heightMM: 100))
            t += 0.01
        }
        func lift() { frame([]); id += 1; t += 0.6 }
        func tap(_ x: Double, _ y: Double, size: Double = 10) { for _ in 0..<5 { frame([(x, y, size)]) }; lift() }
        func swipe(y: Double, from x: Double, by dx: Double, size: Double = 10, steps: Int = 20) {
            for i in 0...steps { frame([(x + dx * Double(i) / Double(steps), y, size)]) }; lift()
        }
    }

    static func fresh(_ c: Config) -> (GestureEngine, Pad) {
        UserDefaults.standard.removeObject(forKey: "fingerSize"); UserDefaults.standard.removeObject(forKey: "fingerSamples")
        try? FileManager.default.removeItem(at: out)
        let e = GestureEngine(); e.config = c
        return (e, Pad(e))
    }

    static func main() {
        HUD.enabled = false
        // Never wait for a "recent key press" from whoever runs the tests.
        var base = Config()
        base.typingPause = 0.25
        base.tap = note("tap"); base.swipeRight = note("right"); base.swipeLeft = note("left")
        base.bottomHeight = 0.15; base.mediaStrip = true
        if CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: .keyDown) < 0.5 { wait(0.5) }

        zones()
        palm(base)
        learnFromTaps(base)
        stripSlide(base)
        profiles(base)
        configFile()
        websites(base)
        activity(base)

        try? FileManager.default.removeItem(at: out)
        print(failures == 0 ? "All \(passed) checks passed" : "\(failures) of \(passed + failures) checks failed")
        exit(failures == 0 ? 0 : 1)
    }

    static func zones() {
        var c = Config()
        check(GestureEngine.zone(c, nx: 0.5, ny: 0.05, aspect: 1.6) == nil, "bottom strip is off by default")
        c.mediaStrip = true
        check(GestureEngine.zone(c, nx: 0.5, ny: 0.05, aspect: 1.6) == .bottom, "bottom strip")
        check(GestureEngine.zone(c, nx: 0.95, ny: 0.5, aspect: 1.6) == .right, "right edge")
        check(GestureEngine.zone(c, nx: 0.5, ny: 0.5, aspect: 1.6) == nil, "middle is ordinary trackpad")
        check(GestureEngine.zone(c, nx: 0.02, ny: 0.02, aspect: 1.6) == .bottom, "unused corner falls through to the strip")
        c.bottomLeftTap = note("x")
        check(GestureEngine.zone(c, nx: 0.02, ny: 0.02, aspect: 1.6) == .corner("bottomLeft"), "used corner")
        check(GestureEngine.zone(c, nx: 0.5, ny: 0.97, aspect: 1.6) == nil, "top strip off by default")
    }

    static func palm(_ base: Config) {
        let (_, pad) = fresh(base)
        for _ in 0..<8 { pad.swipe(y: 0.05, from: 0.4, by: 0.12) }                  // learn finger ~10
        wait(0.3)
        check(abs(UserDefaults.standard.double(forKey: "fingerSize") - 10) < 0.01, "learns finger size from swipes")
        try? FileManager.default.removeItem(at: out)
        for s in [10.0, 13, 16.5, 17] { pad.frame([(0.3, 0.05, s)]) }; pad.lift()   // lands small, spreads: a palm
        wait(0.5)
        check(!fired().contains("tap"), "palm that spreads is ignored")
        pad.tap(0.5, 0.05, size: 10.5)
        wait(0.5)
        check(fired() == ["tap"], "finger tap still runs (got \(fired()))")
    }

    static func learnFromTaps(_ base: Config) {
        var c = base; c.bottomLeftTap = note("corner")
        let (_, pad) = fresh(c)
        for _ in 0..<4 { pad.tap(0.02, 0.02, size: 9) }
        wait(0.3)
        check(UserDefaults.standard.integer(forKey: "fingerSamples") == 4, "learns finger size from corner taps")
        check(fired().filter { $0 == "corner" }.count == 4, "corner taps ran")
        pad.tap(0.5, 0.05, size: 13)                                                // big but under the limit
        wait(0.3)
        check(abs(UserDefaults.standard.double(forKey: "fingerSize") - 9) < 0.01, "an outsized touch doesn't drag the average up")
    }

    static func stripSlide(_ base: Config) {
        var c = base
        c.bottomSlide = SlideControl(kind: .shell, up: "echo up >> '\(out.path)'", label: "Test")
        c.bottomSlide.down = "echo down >> '\(out.path)'"
        let (_, pad) = fresh(c)
        pad.swipe(y: 0.05, from: 0.3, by: 0.25)                                    // 40 mm right
        wait(0.8)
        let ups = fired().filter { $0 == "up" }.count
        check(ups >= 5 && ups <= 7, "strip slide steps right (\(ups) steps)")
        check(!fired().contains("right"), "strip slide replaces the swipe")
        try? FileManager.default.removeItem(at: out)
        pad.swipe(y: 0.05, from: 0.7, by: -0.1)                                    // 16 mm left
        wait(0.8)
        check(fired().filter { $0 == "down" }.count == 2, "strip slide steps left (\(fired()))")
    }

    static func profiles(_ base: Config) {
        var c = base
        var p = AppProfile(bundleID: "com.example.video", name: "Video")
        p.actions["tap"] = note("video")
        c.profiles = [p]
        let applied = c.applying(c.profile(for: "com.example.video")!)
        check(applied.tap == note("video"), "profile replaces its gestures")
        check(applied.swipeRight == base.swipeRight, "profile leaves the rest")
        check(c.profile(for: "com.other") == nil, "no profile for other apps")
        p.pause = true
        check(!c.applying(p).enabled, "pause profile turns gestures off")
        let (_, pad) = fresh(applied)
        pad.tap(0.5, 0.05)
        wait(0.5)
        check(fired() == ["video"], "engine runs the app's gesture")
    }

    static func websites(_ base: Config) {
        check(AppProfile.siteName("https://www.youtube.com/watch?v=x") == "youtube.com", "address to site name")
        check(AppProfile.siteName("  YouTube.com ") == "youtube.com", "typed site name")
        check(AppProfile.siteName("not a site") == nil, "rejects a non-address")
        var c = base
        var yt = AppProfile(bundleID: AppProfile.sitePrefix + "youtube.com", name: "youtube.com")
        yt.actions["swipeRight"] = note("skip")
        c.profiles = [yt]
        check(c.siteProfile(host: "www.youtube.com")?.site == "youtube.com", "subdomain matches its site")
        check(c.siteProfile(host: "notyoutube.com") == nil, "a different site doesn't match")
        check(c.profile(for: "com.google.Chrome") == nil, "a site isn't an app")
        check(WebContext.isBrowser("com.google.Chrome") && !WebContext.isBrowser("com.apple.Music"), "knows browsers")
        let (_, pad) = fresh(c.applying(c.siteProfile(host: "m.youtube.com")!))
        pad.swipe(y: 0.05, from: 0.4, by: 0.12)
        wait(0.5)
        check(fired() == ["skip"], "swipe runs the website's gesture (\(fired()))")

        var chrome = AppProfile(bundleID: "com.google.Chrome", name: "Google Chrome")
        chrome.actions["swipeRight"] = note("tab")
        c.profiles = [chrome, yt]
        let (_, pad2) = fresh(c.applying(c.profile(for: "com.google.Chrome")!).applying(c.siteProfile(host: "www.youtube.com")!))
        pad2.swipe(y: 0.05, from: 0.4, by: 0.12)
        wait(0.5)
        check(fired() == ["skip"], "on YouTube the website's gesture beats the browser's (\(fired()))")

        var off = c; off.mediaStrip = false
        let (_, pad3) = fresh(off)
        pad3.swipe(y: 0.05, from: 0.4, by: 0.12)
        wait(0.5)
        check(fired().isEmpty, "a switched-off bottom strip does nothing (\(fired()))")
        let (_, pad4) = fresh(off.applying(off.profile(for: "com.google.Chrome")!))
        pad4.swipe(y: 0.05, from: 0.4, by: 0.12)
        wait(0.5)
        check(fired() == ["tab"], "the browser's tab swipes switch the bottom strip on (\(fired()))")
        off.tap = note("play")
        let (_, pad5) = fresh(off.applying(off.profile(for: "com.google.Chrome")!))
        pad5.tap(0.5, 0.05)
        wait(0.6)
        check(fired().isEmpty, "with the strip off elsewhere, the usual tap doesn't run in the browser (\(fired()))")
        check(off.profilesUsing(Config.bottomStripKeys) == ["Google Chrome", "youtube.com"], "lists apps using the strip")
        var sliding = c; sliding.bottomSlide.kind = .volume
        check(sliding.applying(c.profile(for: "com.google.Chrome")!).bottomSlide.kind == .none, "the browser's swipes take over from sliding")
    }

    static func configFile() {
        let old = #"{"tap": {"type": "next"}, "palmLimit": 9}"#
        let c = try! JSONDecoder().decode(Config.self, from: Data(old.utf8))
        check(c.tap.type == .next && c.swipeLeft.type == .previous, "old file: keys kept, missing ones default")
        check(c.palmLimit == 3, "out-of-range values are clamped")
        check(c.profiles.isEmpty && c.bottomSlide.kind == .none, "new settings default when missing")
        check(!c.mediaStrip, "settings from before 0.14 move to an apps-only bottom strip")
        var everywhere = Config(); everywhere.mediaStrip = true
        let again = try! JSONDecoder().decode(Config.self, from: JSONEncoder().encode(everywhere))
        check(again.mediaStrip, "a bottom strip switched on everywhere stays on")
        var full = Config()
        var p = AppProfile(bundleID: "a.b", name: "AB"); p.pause = true; p.actions["topTap"] = Action(type: .mute)
        full.profiles = [p]; full.topSlide = .volume; full.pauseFullScreen = true
        let back = try! JSONDecoder().decode(Config.self, from: JSONEncoder().encode(full))
        check(back == full, "settings survive a save and load")
    }

    static func activity(_ base: Config) {
        let (_, pad) = fresh(base)
        DispatchQueue.main.async { Activity.shared.clear() }
        wait(0.1)
        pad.tap(0.5, 0.05)
        wait(0.3)
        let e = Activity.shared.entries.first
        check(e?.zone == "Bottom strip" && e?.gesture == "Tap" && e?.ignored == false, "a tap is listed in Recent gestures")
    }
}
