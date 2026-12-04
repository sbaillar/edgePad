# EdgePad

A menu-bar app that turns the trackpad edges into controls (a personal take on TrackEdge):

| Where | Gesture | Does |
|---|---|---|
| Right edge | slide up/down | volume (1/2/5/10% steps + on-screen indicator) |
| Left edge | slide up/down | display brightness (built-in screens only) |
| Bottom strip | swipe left/right · tap | previous/next track · play/pause |
| Top corners | tap · double-tap | your actions (each corner has both): mic mute, Teams/Zoom/Slack call controls, open/hide app, URL, key combo, Shortcut |

- A gesture only starts when **one** finger lands **inside** an edge strip. Two fingers, a
  sideways move on a side edge, or a physical click give the touch back to macOS.
- Hold **Shift+Option** while sliding for fine (1%) steps.
- The pointer freezes during a slide and returns to where it was.
- Haptic tick per step on Force Touch trackpads.

## Screenshots

Settings (menu bar icon → **Settings…**, or open EdgePad again while it runs):

| Zones | Edges |
|---|---|
| ![Zones: to-scale trackpad diagram with live finger position and zone size sliders](docs/settings-zones.png) | ![Edges: what each side edge controls, with volume step size and device](docs/settings-edges.png) |
| **Strip & Corners** | **General** |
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
- **Strip & Corners** — any action for bottom swipe left/right and tap, and a top-corner
  tap and double-tap (with both set, a tap waits 0.4 s to rule out a double-tap): media keys, mute a microphone (the current input or a chosen one), meeting-app
  controls, open/hide app, link, recorded shortcut, Shortcut, shell.

### Meeting apps

The **Meeting App** action sends the app's own shortcut (the app is brought forward for a
moment, then your previous app comes back). "Whichever is in front or running" picks the
frontmost meeting app, else the first one running that has the command.

| Command | Microsoft Teams | Zoom | Slack huddle |
|---|---|---|---|
| Mute / unmute | ⌘⇧M | ⌘⇧A | ⌘⇧Space |
| Camera on / off | ⌘⇧O | ⌘⇧V | — |
| Hang up / leave | ⌘⇧H | ⌘W (asks to confirm) | ⌘⇧H |
| Accept call with video | ⌘⇧V | — | — |
| Accept call (audio) | ⌘⇧A | — | — |
| Decline call | ⌘⇧D | — | — |
| Raise / lower hand | ⌘⇧K | ⌥Y | — |
| Share screen | — | ⌘⇧S | — |

These are the vendors' default shortcuts; if you changed Zoom's in its settings, use a
Keyboard Shortcut action instead.
- **General** — on/off, haptics, open at login, Accessibility status.

Settings are stored in `~/Library/Application Support/EdgePad/config.json`.
`EdgePad --devices` lists audio outputs; `EdgePad --probe` shows live touches.

## How it works

- Touches come from Apple's private `MultitouchSupport.framework` (loaded at runtime with
  `dlopen`), the same source BetterTouchTool-style tools use. Positions are converted to
  millimetres from the pad's reported surface size, so a Magic Trackpad feels the same as a
  built-in one.
- Volume is set directly through CoreAudio (so the step size is yours) with EdgePad's own
  indicator; brightness, backlight and media are posted as the real keyboard special keys.
- A session event tap drops clicks/drags during a slide and the tap-to-click right after a
  corner or play/pause tap.

## Known limits / tuning

- Private API: a future macOS could change the contact struct (the app checks its 96-byte
  size and refuses to start if it changes).
- Brightness does nothing on external displays (Mac mini / Studio / clamshell).
- With tap-to-click on, the click from a corner tap can occasionally race the lift and get
  through. Tunables (mm/seconds) are at the top of `GestureEngine.swift`.
