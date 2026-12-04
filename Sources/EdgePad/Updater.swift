import AppKit
import Security

/// Updates from GitHub releases (github.com/sbaillar/edgePad). Checks at launch and every
/// 6 hours. With automatic updates on, a newer release is downloaded, checked and installed,
/// and EdgePad restarts on it. A download is installed only if it is signed by the same
/// certificate as the running copy (its designated requirement), so nobody else's build is
/// ever installed.
final class Updater {
    static let shared = Updater()
    static let releasesURL = URL(string: "https://api.github.com/repos/sbaillar/edgePad/releases/latest")!

    var automatic: () -> Bool = { true }
    private var timer: Timer?
    private var busy = false

    var currentVersion: String { Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0" }

    func start() {
        DispatchQueue.main.asyncAfter(deadline: .now() + 15) { [weak self] in self?.check(manual: false) }
        timer = Timer.scheduledTimer(withTimeInterval: 6 * 3600, repeats: true) { [weak self] _ in
            self?.check(manual: false)
        }
    }

    /// manual: the menu item; says what it found and asks before installing. Main thread.
    func check(manual: Bool) {
        guard !busy else { return }
        busy = true
        Task { @MainActor in
            defer { busy = false }
            do {
                guard let release = try await latest() else {
                    if manual { alert("EdgePad is up to date", "You have version \(currentVersion).") }
                    return
                }
                if manual {
                    let a = NSAlert()
                    a.messageText = "EdgePad \(release.version) is available"
                    a.informativeText = "You have \(currentVersion). EdgePad restarts after installing."
                    a.addButton(withTitle: "Install and Restart")
                    a.addButton(withTitle: "Later")
                    NSApp.activate(ignoringOtherApps: true)
                    guard a.runModal() == .alertFirstButtonReturn else { return }
                } else if !automatic() {
                    return
                }
                try await install(release)
            } catch {
                NSLog("EdgePad: update: %@", "\(error)")
                if manual { alert("Couldn't update EdgePad", "\(error)") }
            }
        }
    }

    // MARK: steps

    struct Release { let version: String; let zip: URL }
    struct Failure: Error, CustomStringConvertible { let description: String }

    /// The latest release if it is newer than this copy.
    private func latest() async throws -> Release? {
        var req = URLRequest(url: Self.releasesURL, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 30)
        req.setValue("EdgePad/\(currentVersion)", forHTTPHeaderField: "User-Agent")
        req.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        let (data, resp) = try await URLSession(configuration: .ephemeral).data(for: req)
        if let http = resp as? HTTPURLResponse, http.statusCode == 404 { return nil }     // no releases yet
        guard (resp as? HTTPURLResponse)?.statusCode == 200 else { throw Failure(description: "GitHub answered \(resp)") }
        struct Asset: Decodable { let name: String; let browser_download_url: URL }
        struct Body: Decodable { let tag_name: String; let draft: Bool; let prerelease: Bool; let assets: [Asset] }
        let body = try JSONDecoder().decode(Body.self, from: data)
        let version = body.tag_name.hasPrefix("v") ? String(body.tag_name.dropFirst()) : body.tag_name
        guard !body.draft, !body.prerelease, Self.isNewer(version, than: currentVersion) else { return nil }
        guard let asset = body.assets.first(where: { $0.name.hasPrefix("EdgePad") && $0.name.hasSuffix(".zip") }),
              asset.browser_download_url.scheme == "https" else {
            throw Failure(description: "release \(body.tag_name) has no EdgePad zip")
        }
        return Release(version: version, zip: asset.browser_download_url)
    }

    static func isNewer(_ a: String, than b: String) -> Bool {
        let pa = a.split(separator: ".").map { Int($0) ?? 0 }, pb = b.split(separator: ".").map { Int($0) ?? 0 }
        for i in 0..<max(pa.count, pb.count) {
            let x = i < pa.count ? pa[i] : 0, y = i < pb.count ? pb[i] : 0
            if x != y { return x > y }
        }
        return false
    }

    @MainActor private func install(_ release: Release) async throws {
        guard let requirement = Self.ownRequirement() else {
            throw Failure(description: "this copy isn't signed with a certificate (a local ad-hoc build), so it can't verify updates")
        }
        let work = FileManager.default.temporaryDirectory.appendingPathComponent("EdgePad-update-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: work, withIntermediateDirectories: true)
        let (file, _) = try await URLSession(configuration: .ephemeral).download(from: release.zip)
        let zip = work.appendingPathComponent("EdgePad.zip")
        try FileManager.default.moveItem(at: file, to: zip)
        guard try await Self.run("/usr/bin/ditto", ["-x", "-k", zip.path, work.path]) == 0 else {
            throw Failure(description: "the download couldn't be unpacked")
        }
        let new = work.appendingPathComponent("EdgePad.app")
        guard try await Self.run("/usr/bin/codesign", ["--verify", "--deep", "--strict", "-R=" + requirement, new.path]) == 0 else {
            throw Failure(description: "the download isn't signed by EdgePad's certificate; not installing it")
        }
        NSLog("EdgePad: update: installing %@", release.version)
        HUD.shared.show(title: "EdgePad", symbol: "arrow.down.circle.fill", level: nil, detail: "Updating to \(release.version)…")

        // Swap the bundles once this process has quit, then reopen. Paths are arguments, never
        // spliced into the script; the old copy is put back if the swap fails.
        let script = """
            PATH=/usr/bin:/bin; pid="$1"; old="$2"; new="$3"; req="$4"
            case "$old" in *.app) ;; *) exit 2 ;; esac
            i=0; while kill -0 "$pid" 2>/dev/null; do i=$((i+1)); [ $i -gt 300 ] && exit 3; sleep 0.1; done
            codesign --verify --deep --strict -R="$req" "$new" || { open "$old"; exit 4; }
            aside="$old.previous-$$"
            mv -- "$old" "$aside" || { open "$old"; exit 5; }
            if ditto -- "$new" "$old"; then rm -rf -- "$aside"; else rm -rf -- "$old"; mv -- "$aside" "$old"; fi
            rm -rf -- "$(dirname "$new")"
            open "$old"
            """
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/bin/sh")
        p.arguments = ["-c", script, "edgepad-update", "\(getpid())", Bundle.main.bundleURL.path, new.path, requirement]
        p.standardInput = FileHandle.nullDevice; p.standardOutput = FileHandle.nullDevice; p.standardError = FileHandle.nullDevice
        try p.run()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { NSApp.terminate(nil) }
    }

    /// The running app's designated requirement, if it is anchored to a certificate.
    private static func ownRequirement() -> String? {
        var code: SecCode?, req: SecRequirement?, text: CFString?
        guard SecCodeCopySelf([], &code) == errSecSuccess, let code,
              SecCodeCopyDesignatedRequirement(unsafeBitCast(code, to: SecStaticCode.self), [], &req) == errSecSuccess, let req,
              SecRequirementCopyString(req, [], &text) == errSecSuccess, let s = text as String? else { return nil }
        return s.contains("certificate") ? s : nil
    }

    private static func run(_ exe: String, _ args: [String]) async throws -> Int32 {
        try await Task.detached {
            let p = Process()
            p.executableURL = URL(fileURLWithPath: exe)
            p.arguments = args
            p.standardOutput = FileHandle.nullDevice; p.standardError = FileHandle.nullDevice
            try p.run(); p.waitUntilExit()
            return p.terminationStatus
        }.value
    }

    private func alert(_ title: String, _ text: String) {
        let a = NSAlert()
        a.messageText = title
        a.informativeText = text
        NSApp.activate(ignoringOtherApps: true)
        a.runModal()
    }
}
