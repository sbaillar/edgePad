import AppKit
import Carbon.HIToolbox
import SwiftUI

final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate, NSWindowDelegate {
    private let engine = GestureEngine()
    private let tap = EventTap()
    private var touch: Multitouch?
    private var status: NSStatusItem!
    private lazy var model: SettingsModel = {
        var cfg = Config.load()
        Plugins.installedModules = Set(cfg.installedModules)
        Catalog.migrate(&cfg)
        return SettingsModel(config: cfg)
    }()
    private var settingsWindow: NSWindow?

    func applicationDidFinishLaunching(_ note: Notification) {
        applyConfig()
        model.onChange = { [weak self] cfg in
            self?.applyConfig()
            self?.scheduleSave(cfg)
        }
        model.onLiveActive = { [weak self] on in self?.liveWanted = on; self?.setLive() }
        Overlay.shared.onShownChange = { [weak self] _ in self?.setLive() }
        Walkthrough.shared.onChange = { [weak self] in self?.setLive() }
        Overlay.shared.openSettings = { [weak self] in self?.openSettings() }
        Overlay.shared.attach(model)
        WebContext.shared.onChange = { [weak self] in self?.applyConfig() }
        setLive()
        // Per-app gestures and pausing follow the app in front (and full screen, a Space change).
        let wsnc = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.didActivateApplicationNotification, NSWorkspace.activeSpaceDidChangeNotification] {
            wsnc.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                self?.applyConfig()
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { self?.applyConfig() }   // full screen settles late
            }
        }
        EventTap.engine = engine
        Updater.shared.automatic = { [model] in model.config.autoUpdate }
        Updater.shared.willRestart = { [weak self] in
            // An open Settings window comes back where it was once the new version starts.
            guard let w = self?.settingsWindow, w.isVisible, !w.isMiniaturized else { return }
            UserDefaults.standard.set(NSStringFromRect(w.frame), forKey: "reopenSettings")
        }
        Updater.shared.start()

        status = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        status.button?.image = NSImage(systemSymbolName: "rectangle.and.hand.point.up.left", accessibilityDescription: "EdgePad")
        let menu = NSMenu()
        menu.delegate = self
        status.menu = menu

        guard let mt = Multitouch() else {
            let a = NSAlert()
            a.messageText = "EdgePad can't read the trackpad"
            a.informativeText = "MultitouchSupport.framework did not load on this macOS version."
            a.runModal()
            return
        }
        touch = mt
        Multitouch.onFrame = { [engine] frame in engine.handle(frame) }
        mt.restart()
        mt.watchDevices { [weak self] in              // a Magic Trackpad connected or went away
            NSLog("EdgePad: trackpads changed; rescanning")
            self?.rescan()
        }
        registerPauseHotKey()

        // Accessibility is needed to post keys and to filter clicks. Ask once, then keep
        // checking so the app starts working the moment it is granted.
        // The system prompt only the first time: after that the menu and Settings say it's
        // missing, instead of a dialog on every launch and every update restart.
        let ask = !UserDefaults.standard.bool(forKey: "askedAccessibility")
        UserDefaults.standard.set(true, forKey: "askedAccessibility")
        let opts = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: ask] as CFDictionary
        if AXIsProcessTrustedWithOptions(opts) { startTap() } else { pollForAccess() }

        // Trackpads stop sending frames across sleep.
        NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [weak self] _ in
            DispatchQueue.main.asyncAfter(deadline: .now() + 2) { self?.engine.resetTouches(); self?.touch?.restart() }
        }
        if !FileManager.default.fileExists(atPath: Config.url.path) { openSettings() }   // first launch
        if let f = UserDefaults.standard.string(forKey: "reopenSettings") {   // restarted by an update
            UserDefaults.standard.removeObject(forKey: "reopenSettings")
            openSettings()
            let r = NSRectFromString(f)
            settingsWindow?.setFrameTopLeftPoint(NSPoint(x: r.minX, y: r.maxY))
        }
    }

    private func startTap() {
        if !tap.start() { NSLog("EdgePad: event tap failed; clicks near edges won't be filtered") }
        model.accessibility = true
        if !UserDefaults.standard.bool(forKey: "walkthroughShown") {          // first time it can work: show how
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in self?.showWalkthrough() }
        }
    }

    @objc private func showWalkthrough() { Walkthrough.shared.show(model) }

    /// `edgepad://` links (see `LinkCommand`).
    func application(_ application: NSApplication, open urls: [URL]) {
        for url in urls {
            guard let cmd = LinkCommand(url) else { NSLog("EdgePad: unknown link %@", url.absoluteString); continue }
            switch cmd {
            case .pause: if model.config.enabled { toggleEnabled() }
            case .resume: if !model.config.enabled { toggleEnabled() }
            case .toggle: toggleEnabled()
            case .overlay(let show): Overlay.shared.shown = show ?? !Overlay.shared.shown
            case .settings(let page):
                if let page {
                    if LinkCommand.gesturePages.contains(page) {
                        UserDefaults.standard.set("gestures", forKey: "settingsTab")
                        UserDefaults.standard.set(page, forKey: "gesturesArea")
                    } else if SettingsView.tabs.contains(page) {
                        UserDefaults.standard.set(page, forKey: "settingsTab")
                    }
                }
                openSettings()
            case .walkthrough: showWalkthrough()
            case .play(let tune): Haptics.playTune(tune, aloud: tune.hasMelody) {}
            }
        }
    }

    /// Wait for Accessibility to be granted: macOS posts a notice when the list changes (the
    /// check runs a moment later, once the change has landed); a slow timer is the fallback.
    private func pollForAccess() {
        guard axObserver == nil else { return }
        let check: () -> Void = { [weak self] in
            guard let self, self.axObserver != nil, AXIsProcessTrusted() else { return }
            DistributedNotificationCenter.default().removeObserver(self.axObserver!)
            self.axObserver = nil
            self.axTimer?.invalidate(); self.axTimer = nil
            self.startTap()
        }
        axObserver = DistributedNotificationCenter.default().addObserver(
            forName: NSNotification.Name("com.apple.accessibility.api"), object: nil, queue: .main) { _ in
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5, execute: check)
        }
        axTimer = Timer.scheduledTimer(withTimeInterval: 15, repeats: true) { _ in check() }
        axTimer?.tolerance = 5
    }
    private var axObserver: NSObjectProtocol?
    private var axTimer: Timer?

    // MARK: menu

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        if !AXIsProcessTrusted() {
            menu.addItem(item("⚠︎ Grant Accessibility Access…", #selector(openAccessibility)))
            menu.addItem(.separator())
        }
        let on = item("Gestures On", #selector(toggleEnabled), key: "p")
        on.keyEquivalentModifierMask = [.control, .option, .command]
        on.state = model.config.enabled ? .on : .off
        menu.addItem(on)
        menu.addItem(item("Settings…", #selector(openSettings), key: ","))
        let overlay = item("Show Overlay", #selector(toggleOverlay))
        overlay.state = Overlay.shared.shown ? .on : .off
        menu.addItem(overlay)
        menu.addItem(item("Try the Gestures…", #selector(showWalkthrough)))
        menu.addItem(.separator())
        menu.addItem(item("Rescan Trackpads", #selector(rescan)))
        menu.addItem(item("Check for Updates…", #selector(checkUpdates)))
        menu.addItem(item("Quit EdgePad", #selector(NSApplication.terminate(_:)), key: "q"))
    }

    private func item(_ title: String, _ action: Selector, key: String = "") -> NSMenuItem {
        let i = NSMenuItem(title: title, action: action, keyEquivalent: key)
        i.target = action == #selector(NSApplication.terminate(_:)) ? NSApp : self
        return i
    }

    @objc private func toggleOverlay() { Overlay.shared.shown.toggle() }

    /// What the engine runs: your settings, with the app in front's gestures in place (or
    /// paused for it), and paused in full screen if that's switched on.
    private func applyConfig() {
        let front = NSWorkspace.shared.frontmostApplication
        var cfg = model.config
        if let p = cfg.profile(for: front?.bundleIdentifier) { cfg = cfg.applying(p) }
        WebContext.shared.watch(front, sites: model.config.sites)          // a browser: which website
        if WebContext.isBrowser(front?.bundleIdentifier), let p = model.config.siteProfile(host: WebContext.shared.host) {
            cfg = cfg.applying(p)
        }
        if cfg.pauseFullScreen, cfg.enabled, let pid = front?.processIdentifier, Self.isFullScreen(pid) { cfg.enabled = false }
        engine.config = cfg
        if model.effective != cfg { model.effective = cfg }
    }

    /// Whether the app has a window covering a whole display (full screen, or a game).
    static func isFullScreen(_ pid: pid_t) -> Bool {
        guard pid != getpid(),
              let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]]
        else { return false }
        let displays = NSScreen.screens.compactMap { s -> CGRect? in
            (s.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID).map { CGDisplayBounds($0) }
        }
        return list.contains { w in
            guard (w[kCGWindowOwnerPID as String] as? pid_t) == pid, (w[kCGWindowLayer as String] as? Int) == 0,
                  let b = w[kCGWindowBounds as String] as? NSDictionary,
                  let r = CGRect(dictionaryRepresentation: b) else { return false }
            return displays.contains { $0 == r }
        }
    }

    @objc private func checkUpdates() { Updater.shared.check(manual: true) }

    @objc private func toggleEnabled() {
        model.config.enabled.toggle()
        let on = model.config.enabled
        HUD.shared.show(title: "EdgePad", symbol: on ? "hand.point.up.left.fill" : "pause.circle.fill",
                        level: nil, detail: on ? "Gestures on" : "Gestures paused")
    }

    /// ⌃⌥⌘P anywhere pauses or resumes gestures (a system hot key: needs no permission and
    /// sees no other keys).
    private func registerPauseHotKey() {
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        let me = Unmanaged.passUnretained(self).toOpaque()
        InstallEventHandler(GetApplicationEventTarget(), { _, _, refcon in
            guard let refcon else { return noErr }
            let app = Unmanaged<AppDelegate>.fromOpaque(refcon).takeUnretainedValue()
            DispatchQueue.main.async { app.toggleEnabled() }
            return noErr
        }, 1, &spec, me, nil)
        var ref: EventHotKeyRef?
        let id = EventHotKeyID(signature: OSType(0x45445044), id: 1)      // 'EDPD'
        if RegisterEventHotKey(UInt32(kVK_ANSI_P), UInt32(controlKey | optionKey | cmdKey), id,
                               GetApplicationEventTarget(), 0, &ref) != noErr {
            NSLog("EdgePad: ⌃⌥⌘P is taken by another app; use the menu to pause")
        }
    }
    @objc private func rescan() { engine.resetTouches(); touch?.restart() }
    @objc private func openAccessibility() {
        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")!)
    }

    /// Opening EdgePad again while it runs (Finder, Spotlight, `open`) shows Settings.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        openSettings()
        return false
    }

    /// Settings take effect at once; the file is written once they stop changing (a slider
    /// drag would otherwise write it dozens of times).
    private var pendingSave: DispatchWorkItem?
    private func scheduleSave(_ cfg: Config) {
        pendingSave?.cancel()
        let work = DispatchWorkItem { cfg.save() }
        pendingSave = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5, execute: work)
    }

    func applicationWillTerminate(_ notification: Notification) {
        if let work = pendingSave, !work.isCancelled { work.perform() }
    }

    @objc private func openSettings() {
        if settingsWindow == nil {
            let w = NSWindow(contentViewController: NSHostingController(rootView: SettingsView(model: model)))
            w.title = "EdgePad Settings"
            w.styleMask = [.titled, .closable, .miniaturizable]
            w.isReleasedWhenClosed = false
            w.delegate = self
            w.center()
            settingsWindow = w
        }
        NSApp.activate(ignoringOtherApps: true)
        settingsWindow?.makeKeyAndOrderFront(nil)
    }

    /// The live finger position for the Zones diagram, only while it's on screen.
    private var liveWanted = false
    private func setLive() {
        // A tab or the walkthrough wants it, and its window is up (a missed onDisappear can't keep it running).
        let windowUp = (settingsWindow.map { $0.isVisible && !$0.isMiniaturized } ?? false) || Walkthrough.shared.isOpen
        let feed = (liveWanted && windowUp) || Overlay.shared.shown
        engine.onLiveTouch = feed ? { [weak model] point, aspect, size, finger in
            model?.live.touch = point
            model?.live.aspect = aspect
            if let size { model?.live.size = size }
            model?.live.finger = finger
        } : nil
        if !feed { model.live.touch = nil }
    }

    func windowDidMiniaturize(_ notification: Notification) { setLive() }
    func windowDidDeminiaturize(_ notification: Notification) { setLive() }

    func windowWillClose(_ notification: Notification) {
        DispatchQueue.main.async { self.settingsWindow = nil; self.setLive() }   // free the window and its views
    }
}
