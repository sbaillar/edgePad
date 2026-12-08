import AppKit
import SwiftUI

/// Gestures that do something else in one app, apps where gestures pause, and pausing in
/// full screen.
struct AppsTab: View {
    @ObservedObject var model: SettingsModel

    var body: some View {
        Form {
            Section {
                Toggle("Pause gestures while an app is full screen", isOn: $model.config.pauseFullScreen)
            } header: { Text("Pausing") } footer: {
                Text("For games, presentations and videos. To pause in particular apps, add them below and switch on Pause.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section {
                HStack {
                    Text(model.config.profiles.isEmpty ? "None yet" : "\(model.config.profiles.count) set up")
                        .foregroundStyle(.secondary)
                    Spacer()
                    Menu("Add App…") {
                        Button("Browsers: switch tabs with the bottom strip") { model.addBrowserTabs() }
                        Button("Other App…") { addApp() }
                    }
                    .fixedSize()
                    Menu("Add Website…") {
                        Button("YouTube: skip and play with the bottom strip") { model.addYouTube() }
                        Button("Other Website…") { model.addSite() }
                    }
                    .fixedSize()
                }
            } header: { Text("Gestures for one app or website") } footer: {
                Text("While the app is in front, or a browser shows the website, the gestures you set for it replace your usual ones; everything else stays the same. E.g. the bottom strip skips 10 seconds on YouTube, or a corner mutes in a meeting app. Websites work in Safari, Chrome, Arc, Brave, Edge and Firefox; macOS asks once to let EdgePad see the browser's address.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            ForEach(model.config.profiles) { p in
                ProfileSection(model: model, bundleID: p.bundleID)
            }
        }
        .formStyle(.grouped)
    }

    private func addApp() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.application]
        panel.directoryURL = URL(fileURLWithPath: "/Applications")
        guard panel.runModal() == .OK, let url = panel.url, let id = Bundle(url: url)?.bundleIdentifier else { return }
        guard model.config.profile(for: id) == nil else { return }
        let name = FileManager.default.displayName(atPath: url.path).replacingOccurrences(of: ".app", with: "")
        model.config.profiles.append(AppProfile(bundleID: id, name: name))
    }
}

private struct ProfileSection: View {
    @ObservedObject var model: SettingsModel
    let bundleID: String

    private var index: Int? { model.config.profiles.firstIndex { $0.bundleID == bundleID } }

    var body: some View {
        if let i = index {
            let p = model.config.profiles[i]
            Section {
                Toggle("Pause all gestures in \(p.name)", isOn: $model.config.profiles[i].pause)
                if !p.pause {
                    ForEach(Config.slots.filter { p.actions[$0.key] != nil }, id: \.key) { slot in
                        HStack(alignment: .firstTextBaseline) {
                            VStack { ActionEditor(title: slot.title, action: binding(slot.key), model: model, hold: slot.key.hasSuffix("Hold")) }
                            Button { model.config.profiles[i].actions[slot.key] = nil } label: {
                                Image(systemName: "minus.circle.fill").foregroundStyle(.secondary)
                            }
                            .buttonStyle(.borderless).help("Use your usual gesture here again")
                        }
                    }
                    Menu("Change a Gesture in \(p.name)…") {
                        ForEach(Config.slots.filter { p.actions[$0.key] == nil }, id: \.key) { slot in
                            Button(slot.title) { model.config.profiles[i].actions[slot.key] = model.config[keyPath: slot.path] }
                        }
                    }
                    .fixedSize()
                }
            } header: {
                HStack {
                    if p.site != nil { Image(systemName: "globe").frame(width: 18, height: 18) }
                    else if let icon = icon { Image(nsImage: icon).resizable().frame(width: 18, height: 18) }
                    Text(p.name)
                    Spacer()
                    Button("Remove") { model.config.profiles.removeAll { $0.bundleID == bundleID } }
                        .buttonStyle(.borderless).font(.caption)
                }
            }
        }
    }

    private var icon: NSImage? {
        NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID).map { NSWorkspace.shared.icon(forFile: $0.path) }
    }

    private func binding(_ key: String) -> Binding<Action> {
        Binding(get: { model.config.profile(for: bundleID)?.actions[key] ?? .none },
                set: { a in
                    guard let i = model.config.profiles.firstIndex(where: { $0.bundleID == bundleID }) else { return }
                    model.config.profiles[i].actions[key] = a
                })
    }
}

/// One-click set-ups, from the Apps & Websites tab and the Bottom Strip page.
extension SettingsModel {
    func addSite(_ name: String? = nil) {
        var site = name
        if site == nil {
            let a = NSAlert()
            a.messageText = "Gestures for a website"
            a.informativeText = "Type the website's address, e.g. youtube.com. Its subdomains count too."
            let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 260, height: 24))
            field.placeholderString = "youtube.com"
            a.accessoryView = field
            a.addButton(withTitle: "Add"); a.addButton(withTitle: "Cancel")
            a.window.initialFirstResponder = field
            guard a.runModal() == .alertFirstButtonReturn else { return }
            site = AppProfile.siteName(field.stringValue)
        }
        guard let site, config.profile(for: AppProfile.sitePrefix + site) == nil else { return }
        config.profiles.append(AppProfile(bundleID: AppProfile.sitePrefix + site, name: site))
    }

    /// YouTube with the bottom strip: swipe right / left skips 10 s, tap plays or pauses.
    func addYouTube() {
        if !Plugins.isInstalled("youtube") { Catalog.installBundled("youtube") }
        let id = AppProfile.sitePrefix + "youtube.com"
        if config.profile(for: id) == nil { addSite("youtube.com") }
        guard let i = config.profiles.firstIndex(where: { $0.bundleID == id }) else { return }
        config.profiles[i].actions["swipeRight"] = Action(type: .plugin, value: "youtube/forward")
        config.profiles[i].actions["swipeLeft"] = Action(type: .plugin, value: "youtube/back")
        config.profiles[i].actions["tap"] = Action(type: .plugin, value: "youtube/playPause")
    }

    /// Chrome, Edge, Safari and Arc (whichever are installed): swipe right / left on the bottom strip
    /// goes to the next / previous tab. A website's own gestures (e.g. YouTube) still win.
    func addBrowserTabs() {
        let browsers = [("com.google.Chrome", "Google Chrome"), ("com.microsoft.edgemac", "Microsoft Edge"),
                        ("com.apple.Safari", "Safari"), ("company.thebrowser.Browser", "Arc")]
        let installed = browsers.filter { NSWorkspace.shared.urlForApplication(withBundleIdentifier: $0.0) != nil }
        for (id, name) in installed.isEmpty ? browsers : installed {
            if config.profile(for: id) == nil { config.profiles.append(AppProfile(bundleID: id, name: name)) }
            guard let i = config.profiles.firstIndex(where: { $0.bundleID == id }) else { continue }
            config.profiles[i].actions["swipeRight"] = Action(type: .keys, value: "ctrl+tab")
            config.profiles[i].actions["swipeLeft"] = Action(type: .keys, value: "ctrl+shift+tab")
        }
    }
}
