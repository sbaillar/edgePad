# EdgePad

<img src="docs/icon.png" width="96" align="right" alt="EdgePad icon">

A macOS menu-bar app that turns your trackpad into a control surface: slide or flick along its
edges, swipe and tap its strips, tap, hold or drag in from its corners, or tap with several
fingers, and have any of it do something different in each app or website:

| Where | Gesture | Does |
|---|---|---|
| Right edge | slide up/down · flick up/down | volume (1/2/5/10% steps + on-screen indicator) · your actions |
| Left edge | slide up/down · flick up/down | display brightness (built-in screens only) · your actions |
| Bottom strip (only in apps you set up, by default) | swipe left/right (or slide to step) · tap · press and hold | e.g. switch tabs in your browser, skip on YouTube |
| Top strip (off by default) | swipe left/right (or slide to step) · tap · press and hold | your actions |
| Corners (all four) | tap · double-tap · press and hold · drag in | your actions (top left: mute) |
| Anywhere | 3- or 4-finger tap · double-tap | your actions |

Actions (see [Choosing an action](#choosing-an-action)): mute a microphone, media keys, open/hide an app, a link, a key combo, a Shortcut, a
shell command, **keys on press and release** (press-and-hold slots: e.g. start dictation in
an app on press, send Return on lift, like a Stream Deck push-to-talk button), or a **plugin**
installed from this repo's catalog (ChatGPT, Teams, Zoom, Slack, Google Meet, Spotify, Apple Music,
Home Assistant, System, Windows & Desktop, Screenshots, Browser, VS Code & Cursor, Ghostty, Finder)
or made in the built-in editor.

- A gesture only starts when **one** finger lands **inside** a zone. Two fingers, a
  sideways move on a side edge, or a physical click give the touch back to macOS.
- Hold **Shift+Option** while sliding for fine (1%) steps.
- The pointer freezes during a slide and returns to where it was.
- Haptic feedback on Force Touch trackpads, chosen separately for volume/brightness steps,
  media controls, and plugins and other actions, with a strength from 1 to 10 (EdgePad
  drives the trackpad's haptic motor directly, so it can click harder than macOS's own).
- **⌃⌥⌘P** pauses or resumes all gestures (also in the menu); optionally pauses in full-screen apps.
- **Per-app and per-website gestures**: any gesture or slide can do something else while a
  given app is in front, or while the browser shows a given website (e.g. skip 10 s on
  YouTube, zoom in Preview with the right edge). **Suggested set-ups** add them in one click
  for apps on your Mac: browsers, YouTube, Finder, VS Code and Cursor, Slack, Spotify, Music,
  Zoom, Teams, Preview and Figma.
- **Touch map and usage**: where your touches land, which gestures you use and which you
  never touch, and a suggested palm size limit from your own touches.
- **Sound feedback** for trackpads without haptics (or as well).
- **`edgepad://` links** for Shortcuts, Raycast and scripts (`open edgepad://pause`).
- **Try the Gestures**: a short walkthrough of each zone, ticked off as you go.
- **Overlay**: a resizable glass window, on the desktop like a widget or floating above
  windows, showing your zones, your finger and what last ran.

## Screenshots

Settings (menu bar icon → **Settings…**, or open EdgePad again while it runs):

| Gestures: Side Edges | Gestures: Bottom Strip |
|---|---|
| ![Gestures: the trackpad picture with every zone labelled; the side edges selected, with what each controls and its width](docs/settings-gestures.png) | ![Gestures: the bottom strip, on only in the apps and websites set up for it, with quick set-ups](docs/settings-bottom.png) |
| **Gestures: Corners** | **Apps & Websites** |
| ![Gestures: corner size, Claude and ChatGPT corner set-ups, and each corner's tap, double-tap and hold](docs/settings-corners.png) | ![Apps & Websites: pausing in full screen, and gestures for Google Chrome, Safari and YouTube](docs/settings-apps.png) |
| **Plugins** | **Feel** |
| ![Plugins: installed plugins and the catalog by category](docs/settings-plugins.png) | ![Feel: sensitivity, press-and-hold delay, palm rejection, haptic feedback](docs/settings-feel.png) |
| **General** | |
| ![General: on/off, login, overlay, automatic updates, permissions, backup](docs/settings-general.png) | |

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
(see [Updates](#updates)). An update is installed only if it is signed by the same certificate
as the copy you have.

## User guide

### First run

1. Open EdgePad. A trackpad icon appears in the menu bar.
2. Grant **Accessibility** when asked (System Settings → Privacy & Security →
   Accessibility). Gestures start working as soon as it's granted.
3. Slide one finger up and down the **right edge** of the trackpad: the volume changes and
   an indicator shows the level. The bottom strip does nothing until you give it gestures for
   an app (Settings → Gestures → **Bottom Strip** → **Quick set-up**), e.g. swipe to switch
   browser tabs.
4. **Try the Gestures** opens by itself once Accessibility is granted (and any time from the
   menu): it lists each zone that does something and ticks it off as you try it, with your
   finger shown on a picture of the trackpad.
5. Open **Settings…** from the menu bar icon (or open EdgePad again while it runs) to change
   what every zone does.

Gestures start only when **one** finger lands **inside** a zone while you aren't otherwise
using the trackpad, so pointing, scrolling and dragging near the edges behave as usual.

### Settings at a glance

| Tab | What you set |
|---|---|
| **Gestures** | A to-scale picture of your trackpad: every zone, labelled with what it does (e.g. "Claude / Tap: Ask / 2×: New Chat / Hold: Dictate"), zones that are off drawn dashed, a dot where your finger is, and an optional **Touch map** of where your touches land. Click a zone (or pick it below the picture) to set it up: **Side Edges** (flicks up and down, and what each slide controls: volume of the current output or of one device, brightness, keyboard backlight, or a custom control; volume steps; width), **Bottom Strip** (only in apps and websites set up for it, or everywhere; quick set-ups for browser tabs and YouTube; height and width), **Top Strip**, **Corners** (size, tap, double-tap, press and hold, drag in, the **Claude** and **ChatGPT corner** set-ups) and **Several Fingers** (three- and four-finger taps anywhere). |
| **Apps & Websites** | **Suggested for your apps** (one-click set-ups), gestures and slides for one app or website (they replace your usual ones while it's in front), apps where gestures pause, and pausing in full screen. |
| **Plugins** | Installed plugins (edit, remove), **New Plugin…**, the catalog by category, and the Home Assistant connection once installed. |
| **Feel** | Sensitivity, the press-and-hold delay, an optional modifier key that must be held, **Palm rejection** (how long to ignore the pad after typing, a palm size limit with a live Finger / Palm readout), haptic feedback by kind and its strength (1–10), sound feedback, and **Recent gestures**: the last 30 things EdgePad ran, and touches it ignored as palms or typing.; **Usage**: how often each gesture ran, and the ones never used. |
| **General** | On/off (⌃⌥⌘P), the **overlay**, open at login, automatic updates and **Check Now**, Accessibility status, **Export…** / **Import…** settings, **Play Music**. |

### Choosing an action

Every action menu lists the basic actions first, then each installed plugin's actions under
the plugin's name:

| Action | Does |
|---|---|
| Mute Microphone | Mutes or unmutes a microphone (you pick which one) |
| Play / Pause · Next Track · Previous Track | Media keys, for whatever is playing |
| Open App | Opens an app, or hides it if it's already in front |
| Open Link | Opens a web address |
| Keyboard Shortcut | Presses a key combination or a sequence (see below) |
| Run Shortcut | Runs a Shortcut from the Shortcuts app (also the way to control Apple Home) |
| Shell Command | Runs a command in zsh |
| Keys on Press and Release | Press-and-hold slots only: keys when you press, more keys when you lift |
| *Plugin actions* | e.g. **Teams → Mute / Unmute**, **Claude → Ask** |

**Keyboard Shortcut** keys can be one combination (`cmd+shift+4`) or a sequence: `option, option` is a
double-tap of ⌥, and `cmd+d, wait 1.5, return` pauses between steps. Record them with the
recorder, or pick from the list of common keystrokes (copy, paste, tabs, Mission Control,
screenshots, dictation…).

### Corners

Each of the four corners has four slots: **tap**, **double-tap**, **press and hold** and
**drag in** (start in the corner and drag about a centimetre towards the middle, e.g. to put
the front window on that half of the screen with the System plugin's window actions).

- With only a tap set, it runs at once. With both a tap and a double-tap set, a single tap
  waits 0.4 s to be sure no second tap is coming.
- Press and hold starts once you keep still for the **Press and hold after** delay (Feel, 0.5 s
  by default) and ends when you lift.
- A corner with every slot set to Nothing is ordinary trackpad.
- **Bottom corners** take over from the bottom strip and side edge only where
  they overlap, and only once they have an action. Touches just after typing are ignored,
  so a resting palm won't set them off.
- **Corner size** is on Gestures → Corners; corners are square on the pad.

### Claude and ChatGPT corners

Gestures → Corners → **Claude corner** or **ChatGPT corner** → **Set Up…**, then pick a corner:

| Gesture | Claude | ChatGPT |
|---|---|---|
| Tap | **Ask**: Claude's Quick Entry, from any app | **Ask**: ChatGPT's Mini window (⌥Space), from any app |
| Double-tap | **New Chat** in Claude | **New Chat** in ChatGPT |
| Press and hold | **Dictate**: brings Claude forward and starts dictation (⌘D) | **Dictate**: brings ChatGPT forward and starts dictation (⌘⇧D) |
| Lift | stops dictation, then sends with Return a second later | the same |

For Claude, EdgePad reads the shortcuts set in the Claude app (Quick Entry, Voice Quick
Entry, Dictation) and makes the Claude plugin match them. The Claude plugin is refreshed
from those shortcuts each time EdgePad starts, so a shortcut changed in Claude carries over.
(Hand edits to the Claude plugin are replaced.) ChatGPT doesn't store its shortcuts where
EdgePad can read them, so its corner uses ChatGPT's defaults; if you've changed them, edit
the ChatGPT plugin to match. If a long message gets cut off before it's sent, raise the
`wait` in the hold slot's **On release** keys. Each slot can still be changed like any other
action.

### Push-to-talk dictation (keys on press and release)

Like a Stream Deck button, for any press-and-hold slot:

1. Choose **Keys on Press and Release** as the action.
2. Optionally pick an app to bring forward first.
3. Set the **On press** keys, e.g. the app's dictation shortcut. Turn on **Keep these keys
   held down until you lift** for push-to-talk keys that must stay pressed (like holding `fn`).
4. Set the **On release** keys, e.g. `Return` to send, and a delay so the text has time to
   land. Several release keys run one after another (`⌃⌥D, then ↩`).

### Flicks

Each side edge also has **Flick up** and **Flick down** (Gestures → Side Edges): a quick stroke
of a centimetre or so, lifted at once. Slower slides still step the edge's control. While an
edge has a flick set, its slide waits a fifth of a second before it starts stepping, so a
flick never nudges the volume too. An edge with only flicks set works as normal trackpad for
everything else.

### Haptic feedback and sound

Force Touch trackpads only. Under **Feel**, choose feedback separately for volume/brightness
steps, media controls, and plugins and other actions, plus a strength from 1 to 10. EdgePad
drives the trackpad's haptic motor directly, so it can click harder than macOS's own
feedback. You only feel it while a finger is on the pad: drag the Strength slider with the
trackpad to feel each level. **Play a sound with each step and action** works with any
trackpad.

**Play Music** (General) plays a tune on the trackpad's motor, at full strength while it plays
(your Strength setting isn't changed). From December 1 to January 6 it also offers **Jingle
Bells** and **Silent Night**: the motor can only click, so the pad taps the rhythm while the
speakers play the melody as a music box (switch that off to feel the rhythm alone). While a
tune plays the button reads **Stop**; picking another tune starts that one from the beginning.

### Sliding along a strip

A strip normally has one action for a swipe each way. Set **Sliding along it** (Gestures →
Bottom Strip or Top Strip) to any side-edge control instead, and sliding steps through it like the side edges
do: right is up, left is down. **Browser Tabs** fills in ⌃⇥ / ⌃⇧⇥, so sliding along the top
strip moves through tabs; volume, brightness, Shortcuts and commands work too.

### Gestures for one app or website

Settings → **Apps & Websites** → **Add App…**, then **Change a Gesture in…** and pick a slot (e.g.
"Bottom strip: tap"). While that app is in front its gestures replace your usual ones and
everything else stays the same; the minus button puts the usual one back. Switch on **Pause
all gestures** for apps where you never want them (games, drawing apps). The overlay shows the
gestures in effect for the app in front.

**Change a Gesture in…** also lists the **slides**: the side edges and sliding along a strip.
An app can have the right edge zoom (⌘= / ⌘−) instead of changing the volume, or scrub a video
with the bottom strip; its slides go back to yours when it's not in front.

**Suggested for your apps** (same tab) lists one-click set-ups for apps on this Mac:

| Set-up | Gestures |
|---|---|
| Browsers (Chrome, Edge, Safari, Arc) | bottom strip: swipe for the next / previous tab |
| YouTube | bottom strip: swipe to skip 10 s, tap to play or pause |
| YouTube scrubbing | bottom strip: slide to seek 5 s a step, tap to play or pause |
| Finder | bottom strip: swipe to go back / forward |
| VS Code, Cursor, Windsurf | bottom strip: swipe to the next / previous editor tab |
| Slack | bottom strip: swipe to the next / previous unread channel |
| Spotify | bottom strip: swipe to skip, tap to play or pause, hold to like the song |
| Music | bottom strip: swipe to skip, tap to play or pause |
| Zoom, Teams | top right corner: tap to mute |
| Preview, Figma | right edge: slide to zoom |

Each adds the gestures to that app's entry below, where you can change them. A website's own
gestures win over the browser's, so on YouTube the browser swipes still skip. The bottom strip is off except in apps and websites that give it gestures (Gestures →
Bottom Strip → **Use it**: Everywhere brings back a strip for every app). While such an app is
in front the strip does only what's set for it, and its swipes take over from sliding along it.

**Add Website…** does the same for a site in the browser (Safari, Chrome, Arc, Brave, Edge,
Vivaldi, Opera, Firefox), including its subdomains. **YouTube** sets it up in one go: on
YouTube the bottom strip's swipes skip 10 seconds forward and back and a tap plays or pauses
(the YouTube plugin, installed with it, also has 5-second skips, next video, speed and
captions). EdgePad checks the front tab's address when the window's title changes; macOS asks
once per browser to let it. Firefox has no way to ask, so there the site's name is matched in
the window title. YouTube's keys go to the page, so they type instead if a text box has focus.

### Overlay

Menu bar → **Show Overlay** (or General → **Overlay**) opens a small glass window with your
zones as they are right now, a dot where your finger is, a Finger / Palm tag for the touch,
and the last three gestures. Click a zone to open its settings. Drag it anywhere, drag an edge to resize it; right-click it to
put it **Above other windows** (the default) or **On the desktop, behind windows** (on every
Space, like a desktop widget: visible where no window covers it), or to hide the recent gestures. General sets its opacity.

### Pausing

**⌃⌥⌘P** pauses or resumes every gesture (also **Gestures On** in the menu and **Gestures on** under General), with an
on-screen notice. Apps & Websites → **Pause gestures while an app is full screen** does it by itself
for games, presentations and videos.

### Links (`edgepad://`)

For Shortcuts (**Open URLs**), Raycast, or a script (`open "edgepad://pause"`):

| Link | Does |
|---|---|
| `edgepad://pause` · `resume` · `toggle` | Pauses, resumes or toggles every gesture |
| `edgepad://overlay` · `overlay/show` · `overlay/hide` | Toggles, shows or hides the overlay |
| `edgepad://settings` · `settings/<tab or page>` | Opens Settings, e.g. `settings/apps` or `settings/bottom` (tabs: gestures, apps, plugins, feel, general; Gestures pages: edges, bottom, top, corners, fingers) |
| `edgepad://walkthrough` | Opens Try the Gestures |
| `edgepad://play` · `play/jingleBells` · `play/silentNight` · `play/spy` | Plays a tune |

### Backing up settings

General → **Export…** saves your settings (zones, actions, per-app gestures) to a file;
**Import…** on another Mac loads them and installs any catalog plugins they use.

### Updates

EdgePad checks GitHub at launch and every 6 hours. With **Install updates automatically** on,
a newer version is downloaded, checked and installed, and EdgePad reopens on it within a few
seconds. Settings → General → **Check Now** (or the menu's **Check for Updates…**) shows a
spinner while it looks, then either "You're up to date" or the new version, and asks before
installing. A problem is shown in one sentence; the full detail goes to the log (see
Troubleshooting). If an update fails for any reason, your current copy stays in place and
EdgePad reopens.

### Troubleshooting

- **Nothing reacts**: check that **Gestures On** is ticked in the menu (⌃⌥⌘P) and that
  Accessibility is granted (Settings → General). If you set a modifier key on the Feel tab,
  it must be held.
- **An edge stops responding**: lift your finger and touch again. Gestures don't start while
  another finger or your palm is on the pad, within a second of typing (Feel → **Palm
  rejection**), or if your finger rests 0.8 s before sliding. To see exactly why a touch was ignored:

  ```bash
  log stream --level debug --predicate 'subsystem == "casa.baillargeon.edgepad"'
  ```

  Each ignored or interrupted edge touch prints a reason, e.g. `ignored right: trackpad in
  use 0.12s ago` or `end right: second contact (2 on the pad)`. Update errors appear there
  too.
- **Something goes off by itself**: Feel → **Recent gestures** (or the overlay) lists what
  ran, where, and how big the touch was compared with your finger. Gestures → **Touch map**
  shows where your recent touches started (green: ran, orange: ignored), which helps size the
  zones. Feel → **Usage** counts each gesture and lists the ones you've set up but never used.
- **Palms set things off while typing**: Feel → **Palm rejection**. Rest your palm the way
  you do when typing and watch **Last touch**: lower the **Palm size limit** until it says
  Palm, raise **Ignore the trackpad after typing** for longer pauses, and lengthen **Press
  and hold after** if a resting palm holds a corner. Your finger size is learnt from slides,
  swipes and taps, so make a few first. After ten or so, Palm rejection suggests a lower
  limit if your fingers leave room for one.
- **Brightness does nothing**: it only works on built-in displays.
- **A Magic Trackpad isn't picked up**: menu → **Rescan Trackpads**. Connecting and
  disconnecting is normally noticed on its own.
- **Checking the touch reader**: `EdgePad --probe` prints detected trackpads and live touch
  positions for 5 s.

## Plugins

Nothing is built in: install what you want from Settings → **Plugins**. The list comes from
the [`plugins/`](plugins/) folder of this repo (a copy ships in the app for offline use), so
new plugins show up without an app update. Installed plugins appear by name in every action
menu, e.g. **Teams → Mute / Unmute**; **Remove** takes one out of the menus again.

| Category | Plugin | Actions |
|---|---|---|
| AI | Claude | Ask (Quick Entry, anywhere) · Ask by Voice · New Chat ⌘N · Dictation ⌘D · Search & Commands ⌘K · Toggle Sidebar ⌘B |
| AI | ChatGPT | Ask (Mini, anywhere) ⌥Space · New Chat ⌘N · Temporary Chat ⌘⇧N · Dictation ⌘⇧D · Voice Mode ⌃⇧V · Search Chats ⌘K · Toggle Sidebar ⌘⇧S |
| Meetings | Teams | Mute ⌘⇧M · Camera ⌘⇧O · Hang Up ⌘⇧H · Accept with Video ⌘⇧V · Accept Audio ⌘⇧A · Decline ⌘⇧D · Raise Hand ⌘⇧K |
| Meetings | Zoom | Mute ⌘⇧A · Camera ⌘⇧V · Leave ⌘W · Raise Hand ⌥Y · Share Screen ⌘⇧S |
| Meetings | Slack | Huddle Mute ⌘⇧Space · Leave Huddle ⌘⇧H |
| Meetings | Google Meet | Mute ⌘D · Camera ⌘E · Raise Hand ⌃⌘H (browser in front) |
| Media | Spotify | Play/Pause · Next · Previous · Volume · Like |
| Media | YouTube | Forward/Back 10 s (L/J) · Forward/Back 5 s (→/←) · Play/Pause (K) · Next/Previous Video · Full Screen · Mute · Captions · Faster/Slower (browser in front) |
| Media | Apple Music | Play/Pause · Next · Previous · Volume · Go to Current Song ⌘L · Mini Player ⌥⌘M |
| Home | Home Assistant | Toggle / On / Off a device · Scene · Script · any service |
| System | System | Lock Screen · Display Off · Lock and Display Off · Sleep · Screen Saver · Dark Mode · Window: Left/Right/Top/Bottom Half · Fill · Center · Next Display |
| System | Windows & Desktop | Mission Control · App Windows · Desktop Left/Right · Full Screen · Minimize · Hide · Spotlight |
| System | Screenshots | Area · Screen · Area to Clipboard · Toolbar |
| Apps | Browser | New/Close/Reopen Tab · Next/Previous Tab · Back · Forward · Reload |
| Apps | VS Code & Cursor | Command Palette ⌘⇧P · Go to File ⌘P · Terminal ⌃\` · Sidebar ⌘B · AI Chat ⌘L · AI Edit ⌘K · Save · Format · Next/Previous Tab (also Windsurf) |
| Apps | Ghostty | New Tab · New Window · Split Right/Down · Next/Previous Tab · Clear · Close |
| Apps | Finder | New Window/Tab · Downloads · Home · Desktop · Go to Folder · Quick Look · Show Hidden Files |

The System plugin's window actions use Accessibility to move the front window, so they work
on every supported macOS, not only where the system's own tiling shortcuts exist.

Plugins with an app (Teams, Zoom, Slack, Spotify, Apple Music) bring it forward for a moment to receive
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

## Build & run from source

```bash
scripts/make-signing-identity.sh                 # once: a stable "EdgePad Dev" signing identity
scripts/secure-signing-key.sh                    # once: move it to its own auto-locking keychain
./build-app.sh                                   # → build/EdgePad.app (SIGN_ID=- for ad-hoc)
cp -R build/EdgePad.app /Applications/ && open /Applications/EdgePad.app
scripts/test.sh                                  # gesture tests (also run by CI and before each release)
```

Releasing: `scripts/release.sh [patch|minor|major] "notes"` bumps `VERSION`, builds, makes the zip and DMG,
updates `Casks/edgepad.rb`, tags, pushes and creates the GitHub release.

Grant **Accessibility** when asked (System Settings → Privacy & Security → Accessibility);
the app starts working as soon as it's granted. `EdgePad --probe` prints detected
trackpads and live touch positions for 5 s — handy for checking the touch reader.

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
  copy in place, and EdgePad reopens either way. The update check sends nothing about you.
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
- Palms and resting thumbs: a touch that lands within the typing pause (1 s), sees a key
  pressed while it's down, rests 0.8 s without sliding, or grows past the palm size limit
  (1.6× the fingers you've slid and swiped with, checked for the whole touch, as a palm
  spreads after it lands; the learnt size is kept across restarts) is ignored.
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
