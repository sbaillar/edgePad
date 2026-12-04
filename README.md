# EdgePad

<img src="docs/icon.png" width="96" align="right" alt="EdgePad icon">

A menu-bar app that turns the trackpad edges into controls (a personal take on TrackEdge):

| Where | Gesture | Does |
|---|---|---|
| Right edge | slide up/down | volume (1/2/5/10% steps + on-screen indicator) |
| Left edge | slide up/down | display brightness (built-in screens only) |
| Bottom strip | swipe left/right · tap · press and hold | previous/next track · play/pause · your action |
| Top strip (off by default) | swipe left/right · tap · press and hold | your actions |
| Corners (all four) | tap · double-tap · press and hold | your actions (top left: mute) |
| Anywhere | 3- or 4-finger tap · double-tap | your actions |

Actions: mute a microphone, media keys, open/hide an app, a link, a key combo, a Shortcut, a
shell command, **keys on press and release** (press-and-hold slots: e.g. start dictation in
an app on press, send Return on lift, like a Stream Deck push-to-talk button), or a **plugin**
installed from this repo's catalog (Teams, Zoom, Slack, Google Meet, Spotify, Home Assistant,
System, Windows & Desktop, Screenshots, Browser) or made in the built-in editor.

- A gesture only starts when **one** finger lands **inside** an edge strip. Two fingers, a
  sideways move on a side edge, or a physical click give the touch back to macOS.
- Hold **Shift+Option** while sliding for fine (1%) steps.
- The pointer freezes during a slide and returns to where it was.
- Haptic feedback on Force Touch trackpads, chosen separately for volume/brightness steps,
  media controls, and plugins and other actions, with a strength from 1 to 10 (EdgePad
  drives the trackpad's haptic motor directly, so it can click harder than macOS's own).
- **⌃⌥⌘P** pauses or resumes all gestures (also in the menu).

## Screenshots

Settings (menu bar icon → **Settings…**, or open EdgePad again while it runs):

| Zones | Edges |
|---|---|
| ![Zones: to-scale trackpad diagram with live finger position and zone size sliders](docs/settings-zones.png) | ![Edges: what each side edge controls, with volume step size and device](docs/settings-edges.png) |
| **Strips & Corners** | **General** |
| ![Strip & Corners: bottom strip swipes and tap, top-corner double-tap actions](docs/settings-strip.png) | ![General: gestures, haptics, login, automatic updates, permissions](docs/settings-general.png) |

## Install

```bash
brew tap sbaillar/edgepad https://github.com/sbaillar/edgePad
brew trust sbaillar/edgepad          # Homebrew asks you to trust third-party taps
brew install --cask edgepad
```

Or download `EdgePad-<version>.dmg` from [Releases](https://github.com/sbaillar/edgePad/releases/latest),
open it and drag **EdgePad** onto **Applications**.

EdgePad isn't notarized, so the first launch is blocked: open it once, then System Settings →
Privacy & Security → **Open Anyway**. After that it **updates itself** from GitHub releases
(checked at launch and every 6 hours; turn off under Settings → General, or use the menu's
**Check for Updates…**). An update is installed only if it is signed by the same certificate
as the copy you have.

## Build & run from source

```bash
scripts/make-signing-identity.sh                 # once: a stable "EdgePad Dev" signing identity
scripts/secure-signing-key.sh                    # once: move it to its own auto-locking keychain
./build-app.sh                                   # → build/EdgePad.app (SIGN_ID=- for ad-hoc)
cp -R build/EdgePad.app /Applications/ && open /Applications/EdgePad.app
```

Releasing: `scripts/release.sh [patch|minor|major] "notes"` bumps `VERSION`, builds, makes the zip and DMG,
updates `Casks/edgepad.rb`, tags, pushes and creates the GitHub release.

Grant **Accessibility** when asked (System Settings → Privacy & Security → Accessibility);
the app starts working as soon as it's granted. `EdgePad --probe` prints detected
trackpads and live touch positions for 5 s — handy for checking the touch reader.

## Settings

Menu bar icon → **Settings…** (⌘,):

- **Zones** — a to-scale trackpad diagram with the zones and your live finger position;
  sliders for left/right edge width, bottom strip height and corner size; sensitivity;
  optional modifier key.
- **Edges** — what each side edge controls: current-output volume, the volume of a
  specific device (e.g. always the headphones) with a 1/2/5/10% step (1% while holding
  Shift+Option), display brightness, keyboard backlight, or
  a custom control whose up/down steps run keyboard shortcuts, Shortcuts, or shell
  commands (`$EDGEPAD_DIRECTION` = up/down, `$EDGEPAD_FINE` = 1 with Shift+Option).
- **Zones** also sets the bottom and top strips' widths (centred; the side edges reach the
  edge where a strip doesn't) and heights. The diagram names each zone's actual actions.
- **Strips & Corners** — actions for the bottom and top strips (swipe left/right, tap, press
  and hold), three- and four-finger taps and double-taps anywhere, and each corner's
  tap, double-tap and press-and-hold. A bottom corner with an action takes over from the
  bottom strip and side edge where they overlap; one left at Nothing stays part of them. With both a tap and a double-tap set, the tap waits
  0.4 s to rule out a double-tap. Press and hold starts after 0.35 s of keeping still and
  ends when you lift. (Two-finger taps are macOS's right-click, so EdgePad leaves them alone.)
  Every action menu lists the basic actions, then each switched-on plugin by name.
- **Plugins** — installed plugins (edit, remove), New Plugin…, the catalog by category,
  Home Assistant connection once installed.
- **General** — on/off (⌃⌥⌘P), haptics by kind and strength (1–10), open at login, automatic updates, Accessibility status.

## Plugins

Nothing is built in: install what you want from Settings → **Plugins**. The list comes from
the [`plugins/`](plugins/) folder of this repo (a copy ships in the app for offline use), so
new plugins show up without an app update. Installed plugins appear by name in every action
menu, e.g. **Microsoft Teams → Mute / Unmute**; **Remove** takes one out of the menus again.

| Category | Plugin | Actions |
|---|---|---|
| AI | Claude | Quick Entry (double-tap ⌥, anywhere) · New Chat ⌘N · Dictation ⌘D · Search & Commands ⌘K · Toggle Sidebar ⌘B |
| Meetings | Microsoft Teams | Mute ⌘⇧M · Camera ⌘⇧O · Hang Up ⌘⇧H · Accept with Video ⌘⇧V · Accept Audio ⌘⇧A · Decline ⌘⇧D · Raise Hand ⌘⇧K |
| Meetings | Zoom | Mute ⌘⇧A · Camera ⌘⇧V · Leave ⌘W · Raise Hand ⌥Y · Share Screen ⌘⇧S |
| Meetings | Slack | Huddle Mute ⌘⇧Space · Leave Huddle ⌘⇧H |
| Meetings | Google Meet | Mute ⌘D · Camera ⌘E · Raise Hand ⌃⌘H (browser in front) |
| Media | Spotify | Play/Pause · Next · Previous · Volume · Like |
| Home | Home Assistant | Toggle / On / Off a device · Scene · Script · any service |
| System | System | Lock Screen · Display Off · Lock and Display Off · Sleep · Screen Saver · Dark Mode |
| System | Windows & Desktop | Mission Control · App Windows · Desktop Left/Right · Full Screen · Minimize · Hide · Spotlight |
| System | Screenshots | Area · Screen · Area to Clipboard · Toolbar |
| Apps | Browser | New/Close/Reopen Tab · Next/Previous Tab · Back · Forward · Reload |

Plugins with an app (Teams, Zoom, Slack, Spotify) bring it forward for a moment to receive
the keys, then put your previous app back. These are the vendors' default shortcuts.

**Your own plugins**: Settings → Plugins → **New Plugin…**. Give it a name, optionally the app
its keys go to, then add actions: each one presses **keys** (record them, or pick from the
list of common keystrokes: copy, paste, tabs, Mission Control, screenshots, dictation…),
opens a **link**, runs a **Shortcut**, or runs a **command**. **Edit** changes it later. It's
saved as a JSON file in `~/Library/Application Support/EdgePad/Plugins/`:

```json
{ "id": "photoshop", "name": "Photoshop", "category": "Apps", "symbol": "paintbrush.fill",
  "apps": ["com.adobe.Photoshop"],
  "actions": [
    { "id": "brush", "name": "Brush Tool", "keys": "b" },
    { "id": "say", "name": "Say", "run": "say \"$EDGEPAD_TEXT\"",
      "options": [ { "id": "text", "label": "Text", "placeholder": "Hello" } ] }
  ] }
```

`run` goes to zsh, each option arriving as `$EDGEPAD_<ID>`. Plugins from the catalog can
only press keys, open http(s) links and run Shortcuts, never commands. To add one to the
catalog, put its file in `plugins/` and list it in `plugins/index.json`.

**Home Assistant**: once installed, enter the address and a long-lived access token
(Home Assistant → your profile → Security) under Settings → Plugins. The token is stored in
your keychain; a toggle shows the device's new state, e.g. "Office Light: off". Use https
where you can: over http the token crosses your network unencrypted.

**Apple Home**: Apple doesn't let Mac menu-bar apps use HomeKit directly. Make a Shortcut
with a Home action (e.g. "Office Light Off") and use the **Run Shortcut** action.

### Claude corner

Strips & Corners → **Claude corner → Set Up…** picks a corner and reads the shortcuts set in
the Claude app (Quick Entry, Voice Quick Entry, Dictation) to make the Claude plugin match
them. Then **tap** opens Quick Entry, **double-tap** starts a new chat, and **press and
hold** brings Claude forward and dictates (⌘D), sending with Return half a second after you
lift. Each part can be changed afterwards like any other action.

Keys can be a sequence: `option, option` is a double-tap of ⌥, and `cmd+d, wait 1.5, return`
pauses between steps.

### Keys on press and release (dictation)

For a press-and-hold slot: optionally bring an app forward, send the **press** keys (or keep
them held down, for push-to-talk dictation like holding `fn`), and when you lift, let go,
wait the delay you set for the text to land, then send the **release** keys, e.g. `Return`
to send the message. Several release keys run one after another (`⌃⌥D, then ↩`).

## Security

- **Commands can't borrow EdgePad's permissions.** Shell actions, Shortcuts and script
  plugins are started so that macOS does not count them as EdgePad: they don't get its
  Accessibility access and must ask for their own. They also get none of its open files.
- **System tools run with a clean environment** (the updater, `pmset`, `shortcuts list`), so a
  planted `SHELLOPTS`, `BASH_FUNC_*` or similar can't ride along.
- **Settings are yours alone**: the folder is 0700 and the config 0600, enforced at every
  launch. Script plugins are ignored unless the file is owned by you, isn't a link, and isn't
  writable by anyone else.
- **Updates**: the zip is inspected before unpacking (only plain files under `EdgePad.app/`),
  then the app must be signed by the same certificate as the running copy and be exactly the
  released version, newer than yours (no downgrades). After EdgePad quits, the copy is checked
  again *where it will run*, then swapped in with two renames; anything failing leaves the old
  copy in place. The update check sends nothing about you.
- **Home Assistant**: address and token are one keychain item, so the address can't be
  pointed elsewhere to collect the token; requests never follow redirects; http addresses get
  a warning.
- **Clicks**: the event tap that drops stray clicks is switched on only while a gesture is
  under way, so normally your clicks never pass through EdgePad. It never sees the keyboard.
- Hardened runtime; the only entitlement is Apple Events, for Toggle Dark Mode (macOS asks
  first).

## How it works

- Touches come from Apple's private `MultitouchSupport.framework` (loaded at runtime with
  `dlopen`), the same source BetterTouchTool-style tools use. Positions are converted to
  millimetres from the pad's reported surface size, so a Magic Trackpad feels the same as a
  built-in one.
- Volume is set directly through CoreAudio (so the step size is yours) with EdgePad's own
  indicator; brightness, backlight and media are posted as the real keyboard special keys.
- Edges only react when the trackpad is otherwise idle. Nothing starts while a button is
  held (dragging, tap-to-drag, drag lock), within 0.4 s of other use (pointing, two-finger
  scrolling, a drag you're re-gripping), or when a second finger joins. A slide also waits
  80 ms before acting, so the first finger of a scroll can't nudge the volume.
- Palms and resting thumbs: a touch within 0.5 s of typing, one that rests 0.8 s without
  sliding, or one far larger than the fingers you've used for gestures is ignored.
- A Magic Trackpad that connects or disconnects is picked up on its own (IOKit
  notification, no polling); wake from sleep restarts the trackpads too.
- A session event tap drops clicks/drags during a slide and the tap-to-click right after a
  corner or play/pause tap.

## Known limits / tuning

- Private API: a future macOS could change the contact struct (the app checks its 96-byte
  size and refuses to start if it changes).
- The signing key: after `scripts/secure-signing-key.sh` it sits in its own keychain that
  locks after 10 minutes and on sleep, so a build or release asks for its password then.
  Keep the backup it writes; installed copies accept updates only from that certificate.
- Brightness does nothing on external displays (Mac mini / Studio / clamshell).
- With tap-to-click on, the click from a corner tap can occasionally race the lift and get
  through. Tunables (mm/seconds) are at the top of `GestureEngine.swift`.
