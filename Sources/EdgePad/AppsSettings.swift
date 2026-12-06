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
                    Text(model.config.profiles.isEmpty ? "No apps yet" : "\(model.config.profiles.count) app\(model.config.profiles.count == 1 ? "" : "s")")
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button("Add App…") { addApp() }
                }
            } header: { Text("Gestures for one app") } footer: {
                Text("While the app is in front, the gestures you set for it replace your usual ones; everything else stays the same. E.g. the bottom strip skips 10 seconds in a video player, or a corner mutes in a meeting app.")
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
                    if let icon = icon { Image(nsImage: icon).resizable().frame(width: 18, height: 18) }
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
