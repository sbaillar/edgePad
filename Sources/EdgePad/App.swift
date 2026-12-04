import AppKit
import SwiftUI

final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate, NSWindowDelegate {
    private let engine = GestureEngine()
    private let tap = EventTap()
    private var touch: Multitouch?
    private var status: NSStatusItem!
    private lazy var model = SettingsModel(config: Config.load())
    private var settingsWindow: NSWindow?

    func applicationDidFinishLaunching(_ note: Notification) {
        engine.config = model.config
        model.onChange = { [engine] cfg in
            engine.config = cfg
            cfg.save()
        }
        EventTap.engine = engine
        Updater.shared.automatic = { [model] in model.config.autoUpdate }
        Updater.shared.start()

        status = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        status.button?.image = NSImage(systemSymbolName: "hand.point.up.left", accessibilityDescription: "EdgePad")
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
            DispatchQueue.main.asyncAfter(deadline: .now() + 2) { self?.touch?.restart() }
        }
        if !FileManager.default.fileExists(atPath: Config.url.path) { openSettings() }   // first launch
    }

    private func startTap() {
        if !tap.start() { NSLog("EdgePad: event tap failed; clicks near edges won't be filtered") }
        model.accessibility = true
    }

    private func pollForAccess() {
        DispatchQueue.main.asyncAfter(deadline: .now() + 2) { [weak self] in
            if AXIsProcessTrusted() { self?.startTap() } else { self?.pollForAccess() }
        }
    }

    // MARK: menu

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        if !AXIsProcessTrusted() {
            menu.addItem(item("⚠︎ Grant Accessibility Access…", #selector(openAccessibility)))
            menu.addItem(.separator())
        }
        let on = item("Gestures On", #selector(toggleEnabled))
        on.state = model.config.enabled ? .on : .off
        menu.addItem(on)
        menu.addItem(item("Settings…", #selector(openSettings), key: ","))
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

    @objc private func checkUpdates() { Updater.shared.check(manual: true) }

    @objc private func toggleEnabled() { model.config.enabled.toggle() }
    @objc private func rescan() { touch?.restart() }
    @objc private func openAccessibility() {
        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")!)
    }

    /// Opening EdgePad again while it runs (Finder, Spotlight, `open`) shows Settings.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        openSettings()
        return false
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
        // Feed the live finger position to the diagram while the window is open.
        engine.onLiveTouch = { [weak model] point, aspect in
            model?.touch = point
            model?.aspect = aspect
        }
        NSApp.activate(ignoringOtherApps: true)
        settingsWindow?.makeKeyAndOrderFront(nil)
    }

    func windowWillClose(_ notification: Notification) {
        engine.onLiveTouch = nil
        model.touch = nil
    }
}
