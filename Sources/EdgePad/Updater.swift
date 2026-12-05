import AppKit
import Security
import os

private let log = Logger(subsystem: "casa.baillargeon.edgepad", category: "update")

/// Updates from GitHub releases (github.com/sbaillar/edgePad). Checks at launch and every
/// 6 hours. With automatic updates on, a newer release is downloaded, checked and installed,
/// and EdgePad restarts on it. A download is installed only if it is signed by the same
/// certificate as the running copy (its designated requirement), so nobody else's build is
/// ever installed.
final class Updater: ObservableObject {
    static let shared = Updater()
    static let releasesURL = URL(string: "https://api.github.com/repos/sbaillar/edgePad/releases/latest")!

    var automatic: () -> Bool = { true }
    /// Called just before EdgePad quits to be replaced by a new version.
    var willRestart: (() -> Void)?
    private var timer: Timer?
    private var busy = false

    enum Status: Equatable { case idle, checking, upToDate, available(String), installing, failed(String) }
    /// What the last check found, for the Settings window. Main thread.
    @Published private(set) var status = Status.idle

    var currentVersion: String { Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0" }

    func start() {
        DispatchQueue.main.asyncAfter(deadline: .now() + 15) { [weak self] in self?.check(manual: false) }
        timer = Timer.scheduledTimer(withTimeInterval: 6 * 3600, repeats: true) { [weak self] _ in
            self?.check(manual: false)
        }
        timer?.tolerance = 600              // let macOS fold it into other wake-ups
    }

    /// manual: the menu item; says what it found and asks before installing. inline: the
    /// Settings button, which shows "checking" and "up to date" itself instead of alerts. Main thread.
    func check(manual: Bool, inline: Bool = false) {
        guard !busy else { return }
        busy = true
        if manual { status = .checking }
        Task { @MainActor in
            defer { busy = false }
            let started = Date()
            do {
                let release = try await latest()
                if inline {                                         // let the spinner be seen
                    let wait = 0.8 - Date().timeIntervalSince(started)
                    if wait > 0 { try? await Task.sleep(for: .seconds(wait)) }
                }
                guard let release else {
                    status = .upToDate
                    if manual && !inline { alert("EdgePad is up to date", "You have version \(currentVersion).") }
                    return
                }
                status = .available(release.version)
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
                status = .installing
                try await install(release)
            } catch {
                log.error("update failed: \(String(describing: error), privacy: .public)")
                let text = Self.readable(error)
                if manual { status = .failed(text) }
                if manual && !inline { alert("Couldn't update EdgePad", text) }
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
        guard let http = resp as? HTTPURLResponse, http.statusCode == 200 else {
            let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
            if code == 403 || code == 429 {
                throw Failure(description: "GitHub is limiting how often it can be asked. Try again in an hour.")
            }
            throw Failure(description: "GitHub answered with HTTP status \(code).")
        }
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
        // Look before unpacking: only plain files and folders under EdgePad.app/, no links,
        // no absolute paths, no "..".
        let (lsStatus, listing) = try await Self.run("/usr/bin/zipinfo", [zip.path])
        let (namesStatus, names) = try await Self.run("/usr/bin/zipinfo", ["-1", zip.path])
        let entries = names.split(separator: "\n").map(String.init)
        guard lsStatus == 0, namesStatus == 0, !entries.isEmpty,
              !listing.split(separator: "\n").contains(where: { $0.hasPrefix("l") }),
              entries.allSatisfy({ $0.hasPrefix("EdgePad.app/") && !$0.contains("..") && !$0.hasPrefix("/") }) else {
            throw Failure(description: "the download isn't a plain EdgePad.app; not installing it")
        }
        guard try await Self.run("/usr/bin/ditto", ["-x", "-k", zip.path, work.path]).0 == 0 else {
            throw Failure(description: "the download couldn't be unpacked")
        }
        let new = work.appendingPathComponent("EdgePad.app")
        var st = stat()
        guard lstat(new.path, &st) == 0, (st.st_mode & S_IFMT) == S_IFDIR else {
            throw Failure(description: "the download isn't a plain EdgePad.app; not installing it")
        }
        guard try await Self.run("/usr/bin/codesign", ["--verify", "--deep", "--strict", "-R=" + requirement, new.path]).0 == 0 else {
            throw Failure(description: "the download isn't signed by EdgePad's certificate; not installing it")
        }
        // The bundle must be the version the release says, and newer than this one (no downgrade
        // to an old signed build).
        let plist = NSDictionary(contentsOf: new.appendingPathComponent("Contents/Info.plist"))
        guard let v = plist?["CFBundleShortVersionString"] as? String, v == release.version,
              Self.isNewer(v, than: currentVersion) else {
            throw Failure(description: "the download's version doesn't match the release; not installing it")
        }
        log.notice("installing \(release.version, privacy: .public)")
        HUD.shared.show(title: "EdgePad", symbol: "arrow.down.circle.fill", level: nil, detail: "Updating to \(release.version)…")

        // Once this process has quit: copy the new bundle next to the old one, check *that copy*
        // (signature, signer, version) where it will run, so nothing can change it between the
        // check and the swap, then swap with two renames in one folder. The old copy is put back
        // if anything fails. Paths are arguments, never spliced into the script; tools are
        // called by absolute path with a clean environment.
        let script = """
            pid="$1"; old="$2"; new="$3"; req="$4"; version="$5"
            case "$old" in *.app) ;; *) exit 2 ;; esac
            i=0; while /bin/kill -0 "$pid" 2>/dev/null; do i=$((i+1)); [ $i -gt 300 ] && exit 3; /bin/sleep 0.1; done
            staged="$old.new-$$"; aside="$old.previous-$$"
            trap '/bin/rm -rf -- "$(/usr/bin/dirname "$new")"; /usr/bin/open "$old"' EXIT   # whatever happens, EdgePad comes back
            trap 'exit 7' HUP INT TERM
            fail() { /bin/rm -rf -- "$staged"; exit "$1"; }
            /usr/bin/ditto -- "$new" "$staged" || fail 4
            [ -d "$staged" ] && [ ! -L "$staged" ] || fail 4
            /usr/bin/codesign --verify --deep --strict -R="$req" "$staged" || fail 5
            [ "$(/usr/bin/plutil -extract CFBundleShortVersionString raw -o - "$staged/Contents/Info.plist")" = "$version" ] || fail 5
            /bin/mv -- "$old" "$aside" || fail 6
            if /bin/mv -- "$staged" "$old"; then /bin/rm -rf -- "$aside"; else /bin/mv -- "$aside" "$old"; fail 6; fi
            """
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/bin/sh")
        p.environment = Self.cleanEnvironment
        p.arguments = ["-c", script, "edgepad-update", "\(getpid())", Bundle.main.bundleURL.path, new.path, requirement, release.version]
        p.standardInput = FileHandle.nullDevice; p.standardOutput = FileHandle.nullDevice; p.standardError = FileHandle.nullDevice
        try p.run()
        willRestart?()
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

    /// For the system tools the updater runs: nothing inherited from EdgePad's environment
    /// (a planted SHELLOPTS/PS4/BASH_FUNC_* or DYLD_* can't ride along).
    static let cleanEnvironment = ["PATH": "/usr/bin:/bin:/usr/sbin:/sbin", "LANG": "en_US.UTF-8"]

    /// Exit status and standard output.
    private static func run(_ exe: String, _ args: [String]) async throws -> (Int32, String) {
        try await Task.detached {
            let p = Process(), out = Pipe()
            p.executableURL = URL(fileURLWithPath: exe)
            p.arguments = args
            p.environment = cleanEnvironment
            p.standardOutput = out; p.standardError = FileHandle.nullDevice
            try p.run()
            let data = out.fileHandleForReading.readDataToEndOfFile()
            p.waitUntilExit()
            return (p.terminationStatus, String(decoding: data, as: UTF8.self))
        }.value
    }

    /// One short sentence for an error; the full detail goes to the log
    /// (`log show --predicate 'subsystem == "casa.baillargeon.edgepad"'`).
    static func readable(_ error: Error) -> String {
        if let f = error as? Failure { return f.description }
        if let u = error as? URLError {
            switch u.code {
            case .notConnectedToInternet, .networkConnectionLost: return "You're offline."
            case .timedOut: return "GitHub didn't answer in time."
            default: return "Couldn't reach GitHub (\(u.localizedDescription))"
            }
        }
        return (error as NSError).localizedDescription
    }

    private func alert(_ title: String, _ text: String) {
        let a = NSAlert()
        a.messageText = title
        a.informativeText = text
        NSApp.activate(ignoringOtherApps: true)
        a.runModal()
    }
}
