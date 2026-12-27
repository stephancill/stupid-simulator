---
name: stupid-simulator
description: Drive and inspect iOS and Apple TV (tvOS) simulators on Xcode 27+ (Device Hub era) with the stupidsim CLI from stupid simulator - read the accessibility tree, tap, swipe, type (capitals and symbols), press Home/Lock, press Siri Remote buttons on Apple TV, rotate, take screenshots, install and launch apps, and verify that input actually landed with --verify. Works on a Mac, on Linux through x86Sim, and against simulators on another machine (--host). Also OCR for web content the tree cannot see, plus scripts for simulator lifecycle, app launch, permissions, push, location, appearance, status bar, logs, hang detection, app containers, accessibility audits, visual diffs, Xcode build/test and localization. Use for any iOS simulator testing, UI automation, screenshot, or debugging task, including when an app's UI must be checked after a code change.
---

# stupid simulator

`stupidsim` is the command line half of [stupid simulator](https://github.com/stephancill/stupid-simulator),
a Simulator.app replacement for Xcode 27. It talks to the simulators Xcode installs through
CoreSimulator, so it needs no IDB, no AXe and no window. `simctl` and `devicectl` still do lifecycle
and device settings; the `scripts/` here wrap them with token-light output.

## Setup

```bash
stupidsim --version        # 0.3.1 or later; tap --label, wait and the optional UDID need 0.5.0 or later;
                           # install, launch, connect and --host need 0.8.15 or later
stupidsim doctor           # every private symbol it needs, resolved from the active Xcode
bash scripts/sim_health_check.sh
```

If `stupidsim` is missing: install the app from
https://github.com/stephancill/stupid-simulator/releases, then **stupid simulator → Install Command
Line Tool**. It also runs straight from `/Applications/stupid simulator.app/Contents/MacOS/stupidsim`.
Scripts find it through `$STUPIDSIM`, then `PATH`, then that path.

### On Linux (x86Sim)

`stupidsim` also runs on x86-64 Linux against [x86Sim](https://github.com/x86sim/x86sim)'s iOS
simulators, with the same commands and output; install it from the newest Linux release's
`stupidsim-<version>-linux-x86_64.tar.gz` (`install.sh` also fetches x86Sim). `stupidsim doctor`
there reports x86Sim, the in-device helper and each device's frames. Differences that matter:

- A device is booted from x86Sim's launcher, not simctl. Name it by UDID or by its x86Sim name
  (`stupidsim ui-tree ss`); `booted` works as on a Mac.
- The first tree read after a boot takes a few seconds; later ones about 0.2 s. Input and
  screenshots are instant.
- On Linux the tree also lists the web page an app shows (Safari, a WKWebView), after the app's own
  elements, when the device was booted with `stupidsim-linux boot`: tap links and fields by
  `--label` there instead of OCR. Content below Safari's toolbar is listed but not tappable; scroll
  it up first.
- Up to 0.8.14, `tap --label` misses and `ui-tree` prints wrong coordinates in landscape. Update, or
  turn the device back to portrait first.
- `notification expand` and `reply` are refused; a payload with `"mutable-content": 1` needs
  `--skip-service-extension`. `view` opens x86Sim's own window.
- The `scripts/` here wrap `xcrun simctl` and do not run on Linux. x86Sim's own command line
  (`~/.local/share/stupidsim/x86sim/AppRun x86sim launch|install|openurl|location|privacy ...`,
  with `X86SIM_DEVICE` set to the device's directory) follows simctl's.

### A simulator on another machine

With `$STUPIDSIM_HOST` set, or `--host <address>` on one command, `stupidsim` drives the simulators
of that machine, with the same arguments and output. This machine needs no Xcode or x86Sim.

```bash
export STUPIDSIM_HOST=simbox:7380
stupidsim list                                 # what is booted there
export STUPIDSIM_UDID=<udid>                   # saves about a second on every command
stupidsim install build/MyApp.app              # sent from this machine; up to about 25 s
stupidsim launch com.example.myapp
stupidsim wait --label "Sign in"               # then the usual loop
```

- **"asks for a token" or "refused the token" needs the person**: they run `stupidsim-linux serve
  --listen <address>:7380` on that machine, then `stupidsim connect simbox:7380` on this one, which
  asks for the token. Never ask for the token in chat or put it on a command line. A machine that
  serves with `--no-token` (0.8.16 or later) needs neither; suggest that only if the person asks for it.
- To call the simulator over HTTP without `stupidsim`, see
  https://github.com/stephancill/stupid-simulator/blob/main/docs/http-api.md.
- `app-switcher`, `notification`, `push --verify`, `view`, `doctor`, a `pinch` at an angle, and
  `ui-tree` with `--at`, `--app` or `--focused` do not work remotely and say so. After a `push`,
  take a `screenshot` to see the banner.
- Nothing boots or shuts down a device remotely; the person does that there.
- The `scripts/` here, `xcrun simctl` and `x86sim` ignore `$STUPIDSIM_HOST`: they act on this
  machine's simulators, or fail. Use only `stupidsim` for a remote one.

### A throwaway Linux machine (Claude Code cloud session, CI)

No Mac, Xcode or credentials needed: a public store holds the runtime files a boot reads, a warm
translation cache and a device that has booted once. Any other runtime file is fetched the first
time something opens it, so any app runs, and so do the system apps. Booting mounts the runtime,
which needs root. Verified in a Claude Code cloud session
(4 vCPU, 16 GB): setup about 110 s, first boot about 50 s and a reboot about 30 s (start it
early, in the background), Settings on screen 8 s after launch and Safari 27 s. Input is not
realtime: a tap shows on screen 1–2 s later and animations run at 6–18 frames/s, so pass `--verify`
(or `stupidsim wait`) rather than acting on the next screen straight after an input. The first
text typed after a boot can take several seconds to appear while iOS loads its keyboard: if
`type --verify` exits 2, read the field with `ui-tree` before typing again, or the text doubles.

```bash
# once (ideally in the environment's setup script, so its snapshot keeps it); as root
curl -fsSL -o cloud-setup.sh https://raw.githubusercontent.com/stephancill/stupid-simulator/main/linux/cloud-setup.sh && bash cloud-setup.sh   # download, then run: piping into bash may be refused
# each session: boot and wait for the home screen (about 50 s; run it in the background and
# poll for its "booted in" line, since tool calls may time out)
stupidsim-linux boot
export X86SIM_DEVICE=$(ls -d ~/.local/share/x86sim/var/device-a64-agent)
A=~/.local/share/stupidsim/x86sim/AppRun
$A x86sim install path/to/MyApp.app      # an arm64 iOS simulator build
$A x86sim launch com.example.myapp
stupidsim ui-tree booted --labelled      # then the usual loop
```

- To change an app's code and check it, use [stupid-app](https://github.com/stephancill/stupid-app-cli)
  (no Mac needed): its `scripts/cloud-setup.sh` sets up everything above plus the Swift
  toolchain and iOS SDKs in one line, and in the app's directory `stupid-app run --simulator`
  builds, installs and launches it here, failing with the app's output if it never reaches the
  front (an edit-and-run cycle takes seconds). Let a freshly built app settle a few seconds
  before relying on gestures: its first run is translated live.
- An app's first launch fetches the runtime files it needs that are not on the machine yet. Each
  fetch is a line in `~/.local/share/x86sim/runtimes/<runtime>/layers/lazy.log`. A file that could
  not be fetched fails to open, and is logged there with `FAILED`: look there first if an app does
  not come to the front. `STUPIDSIM_APPS` optionally names apps whose recorded runtime files to
  fetch up front. For a quick check that the device works, open Settings:
  `$A x86sim launch com.apple.Preferences`.
- `stupidsim wait --label "<app name>"` also matches the home screen icon of that name; wait for
  something inside the app instead.
- The first launch of an app is slower (its code is translated as it runs); later launches are
  faster.
- If setup or boot fails, its message names the fix (a translation cache owned by another user, a
  missing `/run/user/<uid>`). Do not work around it by booting with less memory: a boot that runs
  out of memory on 16 GB means the shared translation image could not be written.

## The loop: read, act, verify

```bash
export STUPIDSIM_UDID=<udid>                   # then every command can leave the UDID out
stupidsim ui-tree --labelled                   # what is on screen, each with tap coordinates
stupidsim tap --label General --verify         # tap by what ui-tree printed, not coordinates
stupidsim wait --label About                   # wait for the next screen instead of sleeping
```

- **Tap elements by name, not coordinates.** `tap --label TEXT` matches the quoted label exactly,
  or else as a case-insensitive part of it; narrow with `--role Button` or `--id ID`, or pick with
  `--index N` (from 1, in `ui-tree` order) when several match. It waits up to `--timeout` (5 s) for the
  element and fails, listing the matches or what is on screen, rather than tapping a guess. Use
  `--x/--y` or `--at x,y` only for things the tree lacks (OCR results, canvas content).
- **`wait` instead of `sleep`.** `stupidsim wait --label TEXT [--timeout 10]` returns as soon as the
  element is on screen and prints its line; `--gone` waits for it to leave. It exits 2 on timeout.
  Both take `--springboard` for the home screen and system UI.

- **The UDID is optional.** Without one, commands use `$STUPIDSIM_UDID`, then the only booted
  simulator; with several booted and no `STUPIDSIM_UDID` they refuse and list them rather than
  guessing. `booted` and `--udid <udid>` also work.
- **Coordinates are fractions of the screen**, 0 at the top-left and 1 at the bottom-right, never
  points or pixels. `ui-tree` prints each element's centre in exactly that form (`Button "General"
  id=com.apple.settings.general @ 0.50,0.46`), already corrected for the device's rotation.
- **`--verify` on every input you depend on.** CoreSimulator accepts input messages whether or not
  the device acts on them, so a plain `tap` saying "tapped" proves nothing. With `--verify` the
  command exits 0 only when the screen changes (it prints how many pixels and where), 2 when it did
  not change, 3 when the screen was already changing too much to tell. It masks a blinking cursor,
  but content that changes on its own (suggestions loading, the clock ticking over) can pass a
  no-op input, so confirm important steps with `ui-tree`.
- **Prefer `ui-tree` over screenshots.** A labelled tree is a few hundred tokens; a screenshot is
  thousands. Use `stupidsim screenshot <udid> -o file.png` for visual checks and bug reports.

### Commands

| Need | Command |
|---|---|
| Install, open an app | `stupidsim install <udid> path/to/MyApp.app`, `stupidsim launch <udid> com.example.app [-- args]` (Linux and `--host` also take an `.ipa`, `.xcarchive`, `.zip` or `.tar.gz`) |
| Accessibility tree | `stupidsim ui-tree <udid> [--labelled] [--json]` (`--json` frames are in points) |
| System UI, other processes | `stupidsim ui-tree <udid> --springboard` (Notification Center, lock screen, home screen), `stupidsim ui-tree <udid> --at 0.88,0.93` (whatever is on top at a point) |
| Tap | `stupidsim tap <udid> --label TEXT [--role R] [--id ID] [--index N] [--verify]`, or `--at X,Y` / `--x X --y Y`; `--long` for a long press |
| Wait | `stupidsim wait <udid> --label TEXT [--gone] [--timeout 10]` |
| Swipe / scroll | `stupidsim swipe <udid> --from 0.5,0.75 --to 0.5,0.3 [--verify]` |
| Pinch | `stupidsim pinch <udid> --from 0.2 --to 0.7 [--x --y --angle]` |
| Type | `stupidsim type <udid> 'Hello@example.com #1!' [--verify]` |
| Delete, arrows, Return, shortcuts | `stupidsim key <udid> delete [--repeat 3]`, `stupidsim key <udid> cmd+a delete`, `left`, `return`, `escape` |
| Home, Lock, volume | `stupidsim button <udid> home\|lock\|volume-up\|volume-down [--verify]` |
| Show/hide on-screen keyboard | `stupidsim button <udid> software-keyboard` (needs a focused text field) |
| Home gesture, app switcher | `stupidsim home-swipe <udid>`, `stupidsim app-switcher <udid>` |
| Rotate | `stupidsim rotate <udid> portrait\|landscapeLeft\|landscapeRight\|portraitUpsideDown` |
| Push notification | `stupidsim push <udid> payload.apns [--bundle-id ID] [--verify [--expect TEXT]]`, or `--bundle-id ID --title T --body B` (the app must be installed; silent pushes are refused) |
| Act on a banner | `stupidsim notification <udid> show\|open\|expand\|dismiss [--match TEXT]`, `stupidsim notification <udid> reply 'text' [--match TEXT]` |
| Pasteboard | `stupidsim paste <udid> 'text'` (reads it back, fails if overwritten), `stupidsim copy <udid>` |
| Screenshot | `stupidsim screenshot <udid> [file.png]` (prints the path) |
| Windows for people | `stupidsim view <udid>` or open the app |
| Read one app by bundle id | `stupidsim ui-tree <udid> --app com.example.app [--focused] [--at X,Y]` |

## Apple TV (tvOS)

Needs `stupidsim` 0.8.9 or later. A TV has no touchscreen, so it is driven with the Siri Remote,
and touch commands (`tap`, `swipe`, `pinch`, gestures) are refused rather than sent. Sending touch
input crashed the TV's backboardd in older versions.

```bash
stupidsim remote <udid> up right --verify          # focus the Search tab
stupidsim remote <udid> down                       # into the search field
stupidsim type <udid> 'office'                     # the TV keyboard takes typed keys
stupidsim ui-tree <udid> --app net.example.tv --focused   # what has focus now
stupidsim remote <udid> select                     # click it; menu goes back, home is the TV button
```

- `remote` buttons are up, down, left, right, select, menu, home and play-pause, pressed in order.
  Use `--repeat N` to press each one N times, `--press-milliseconds` (default 250) to wait after
  each press, and `--verify`.
- **Always pass `--app <bundle id>` to `ui-tree` on a TV.** Nothing answers for the app in front.
  A tvOS app also lists no children to accessibility, so the tree is the app plus the element with
  focus, marked `focused`. Read other elements with `--at x,y`, or take a `screenshot` (or OCR).
  Navigate by moving focus and checking `--focused`, not by labels: `tap --label` and `wait` do not
  work on a TV.
- `screenshot`, `--verify`, `button home` and `button play-pause` work. Lock, volume and Siri are
  refused.
- Apps that support it can be screenshotted at specific screens without a remote by passing DEBUG
  launch arguments through `xcrun simctl launch <udid> <bundle id> -Arg …`.

## Testing push notifications

```bash
stupidsim push <udid> payload.apns --verify                 # prints the banner's text
stupidsim push <udid> --bundle-id ID --title T --body B --verify --expect "text the app should show"
stupidsim notification <udid> reply 'On my way' --match T  # expand, type, tap Send, check it closed
stupidsim notification <udid> open --match T               # tap it: opens the app, runs didReceive
```

- **`push --verify` reads the banner** and fails (exit 2) unless it contains the alert's title,
  subtitle and body, or every `--expect` in their place. A banner the app in front chose not to
  present (`willPresent` returning no `.banner`) fails it too.
- **Act on banners with `notification`, not coordinates.** It waits for the banner by its text and
  acts through accessibility (expand, dismiss) or a tap on the banner's own frame (open), so it does
  not matter how long ago the push arrived. A late `tap --y 0.1` lands on the home screen instead,
  and a late long press starts icon editing.
- **Banners are not in `ui-tree`.** SpringBoard draws them over the app; `notification show` reads
  them. Notification Center and the lock screen are in `ui-tree --springboard`, as `ListCell`
  buttons (open Notification Center with `swipe --from-x 0.3 --from-y 0.005 --to-x 0.3 --to-y 0.6`).
- **Tapping a Notification Center or lock-screen row does not open the app** on iOS 27: SpringBoard
  only hints a side swipe ("shouldHintForDefault hinting notCape"). **Swipe the row right to open
  it**: `swipe --from-x 0.15 --from-y Y --to-x 0.85 --to-y Y` at the row's `y`. This is how to test a
  cold start from a notification. A row in a group expands the group on the first tap.
- **The reply field and its Send button are in no app's tree** (InputUI draws them). `notification
  reply` finds them by hit testing; by hand, `ui-tree --at x,y` reads what is at a point. Return in
  the field adds a newline rather than sending. `reply` needs a category whose only action is a text
  input, which opens the field straight away.
- **`stupidsim push` runs the app's Notification Service Extension** when the payload has
  `"mutable-content": 1`, as a device does, and prints what it made (`ran <extension>: title ...`).
  The banner shows the extension's title, subtitle, body, thread, category and badge, and its
  `userInfo` is delivered, so `--verify --expect` checks the extension's output. Its attachments and a
  Communication Notification's avatar are reported but not drawn, since delivery is still through
  `simctl push`: the banner shows the app icon either way. For a Communication Notification it prints
  `avatar attached: 120×120 PNG at <file>` or `no avatar attached`; `--save-avatar <file>` copies the
  image out to look at (and fails, without pushing, when there is none). iOS keeps one avatar per
  notification: a direct message's sender image, and in a group of three or more the group image
  only, so a group with no group image has none even when the sender has one. `--skip-service-extension` delivers the payload as sent. Plain `xcrun simctl push`
  never runs the extension. The first run compiles a small helper with Xcode's simulator SDK, which
  takes a few seconds.
- **Ad-hoc simulator builds get no APNs device token.** `stupid-app run --simulator` signs without a
  team, so the app has no `aps-environment` (the simulator refuses to launch a team-less signature
  that has it), `registerForRemoteNotifications` gets no token, and SpringBoard logs "No valid
  'aps-environment' entitlement". Only `stupidsim push` reaches such an app.
- **If `notification open` passes but the app is not in front**, it probably crashed handling the
  response. Look in `~/Library/Logs/DiagnosticReports/` for the app's newest `.ips`. A `nonisolated`
  async `userNotificationCenter(_:didReceive:)` crashes this way on a cold launch: UIKit asserts in
  `_performBlockAfterCATransactionCommitSynchronizes:` when the response finishes off the main
  thread.

## What we learned the hard way

- **Small fields could miss a 90 ms tap** (Settings' and Safari's bottom search bars), so taps now
  hold 120 ms. If a field still does not focus, tap again with `--hold-milliseconds 200`. Check focus in `ui-tree`: a focused
  field usually changes identifier or frame (Safari's address field goes from `TabBarItemTitle` to
  `URL`).
- **Typing goes to whatever is focused**, as a hardware keyboard on a US layout. Capitals and the
  shifted symbols (`!@#$%^&*()_+{}|:"~<>?`) work. Accented letters and emoji are refused rather than
  mistyped. Put those on the pasteboard with `paste` and paste them inside the app instead. iOS may
  auto-capitalize the first letter, as on a real keyboard.
- **When every input fails `--verify` on one device but works on another, restart that device**
  (`xcrun simctl shutdown <udid> && xcrun simctl boot <udid>`). A long-running simulator can stop
  acting on host input entirely (taps, keys, buttons, rotation) while still accepting every
  message. The trigger is not known; force-quitting a viewer that holds the device is one suspect.
  A reboot has fixed it every time.
- **Device Hub overwrites device pasteboards.** While it runs it writes the Mac's clipboard over
  every booted simulator's pasteboard, so `simctl pbcopy` silently fails. `stupidsim paste` detects
  this and exits 1. Quit Device Hub to use the pasteboard, but note the next point.
- **Quitting Device Hub shuts down every simulator it has open**, as Simulator.app did. Ask before
  quitting it on someone's machine. `defaults write com.apple.dt.Devices shutdownStartedDevicesOnQuit
  -bool false` (with Device Hub quit) stops that.
- **`ui-tree` reads only the app in front**, not banners or other system UI drawn over it; use
  `--springboard` or `--at x,y` for those. **It needs an app in front.** On a locked device or straight after boot it fails with "no
  app answered". Unlock (`button home`) or launch an app (`xcrun simctl launch <udid> <bundle-id>`),
  then retry.
- **Wait for launches to settle** before reading the screen. `simctl launch` returns before the
  first frame; `stupidsim wait --label <something on the first screen>` avoids reading the previous
  app.
- **Building with `stupid-app`** (the stupid-app-cli skill): `stupid-app run --simulator --udid
  <udid>` builds, installs and launches through `simctl` and opens no window, so it pairs with
  `stupidsim` as is, and a running stupid simulator app gives the device a window. It returns as soon
  as the app launches, before its first frame: wait or poll `ui-tree` for the app's name before
  acting.
- **`simctl openurl` can time out** on a device still settling after boot (`Operation timed out`).
  Wait and retry.

## When the tree is not enough: OCR

On a Mac, Safari web content, WKWebView and extension popups are missing from the tree (on Linux
web pages are in it; see above). Read them with Vision OCR and tap what it finds:

```bash
scripts/ocr/sim_ocr.sh <udid> --normalized --grep 'Sign in'
#   0.512 0.731  Sign in
stupidsim tap <udid> --x 0.512 --y 0.731 --verify
```

- `--normalized` prints the same 0 to 1 coordinates `tap` takes. Without it, coordinates are points.
- Re-run OCR right before each tap; positions move when content does.
- `--regions` adds `REGION x y kind` boxes for unlabelled buttons and panels, `--meta` adds the
  frame hash and white fraction (a mostly white frame with no words is a blank or dimmed screen,
  not an OCR failure), and `--last FILE` prints only text that changed since the last snapshot.
- The fast recognizer is the default: on macOS 27 Vision's accurate recognizer fails with
  `e5rtError ... 13` on every compute device. `--accurate` opts in and fails loudly when it breaks.
  Fast misses some text; fall back to `ui-tree` coordinates or `--regions` when a label is missing.
- OCR coordinates follow the screenshot, which follows the device's rotation. Tap from OCR in
  portrait, or rotate back first.
- The helper compiles from `scripts/ocr/ocr.swift` on first use (and again when it changes).

## Scripts for everything around the screen

Run any with `--help`. Most take `--udid` (default: the booted simulator) and `--json`.

| Area | Script | Does |
|---|---|---|
| Environment | `sim_health_check.sh` | Xcode, simctl, stupidsim and `stupidsim doctor`, Python, booted devices |
| Discovery | `sim_list.py`, `simulator_selector.py` | Token-light device lists (`--suggest`, `--get-details`), pick or boot the best simulator |
| Lifecycle | `simctl_boot.py`, `simctl_shutdown.py`, `simctl_create.py`, `simctl_erase.py`, `simctl_delete.py` | By UDID or name, batch with `--all` / `--type`, `--wait-ready`. Delete asks unless `--yes` |
| Temporary simulators | `sim_temp.py` | `create --name TASK --like <UDID>` clones a warm template (seconds, not the minutes a first boot takes), switches off about 115 background jobs an app under test does not need (Siri, Health, Home, Watch, the stores, Screen Time: half the processes and memory; pass `--no-slim` for an app that uses HealthKit, HomeKit, Siri, Screen Time, Wallet, the App Store sheets, WatchConnectivity or CallKit), boots it (one boot at a time across agents) and claims it, prints the UDID last, then stops the ~15 wallpaper extensions it is not showing in the background (about 250 MB; `--no-trim` keeps them, `trim <UDID>` does it to any booted simulator); `release <UDID>` deletes it; `reap` deletes `tmp-` simulators whose agent has gone (`--all` also shuts down other unclaimed booted ones, `--dry-run` first), skipping any a host process names or that booted in the last 30 min; `freeze <UDID>` stops every process of a simulator you are not using for a while (no CPU; nothing answers until `thaw <UDID>`, which takes under a second); `status` shows booted devices, their memory and claims. Shutdowns run one at a time. Warns when 3 or more are booted: past what memory holds every simulator slows down together |
| Signed-in state | `sim_clone_state.py` | Copy an app's data container, app groups and the keychain from a busy simulator to another (created like the source unless `--target`); the source is only read. `--app` installs a simulator build first, `--launch` boots and opens it |
| Apps | `app_launcher.py` | `--launch`, `--terminate`, `--restart`, `--install`, `--uninstall`, `--open-url`, `--list`, `--state`, launch `--args` and `--env KEY=VALUE` |
| Device state | `appearance.py`, `status_bar.py`, `location.py` | Dark mode, Dynamic Type, locale/region; status bar presets (`--preset clean` gives 9:41); fixed coordinates, cities, GPX scenarios |
| Biometrics | `biometrics.py` | `--enroll`/`--unenroll`/`--status` Face ID or Touch ID; `--match`/`--no-match` (`--type touch`) answers the prompt on screen. Passkeys need enrollment ("Simulator requires enrolled biometrics to use passkeys") |
| Permissions, push | `privacy_manager.py`, `push_notification.py` | Grant/revoke/reset 13 services; simple or JSON push payloads |
| Inspection | `accessibility_audit.py`, `app_state_capture.py`, `test_recorder.py`, `visual_diff.py` | Audit the tree, bug-report snapshots (screenshot, tree, logs, device), step-by-step test reports, screenshot diffs |
| App data | `container.py`, `model_inspector.py` | Files, UserDefaults and Core Data stores in the sandbox; Core Data / SwiftData models from source |
| Logs, hangs | `log_monitor.py`, `hang_watcher.py` | Filtered, deduplicated logs; hang sessions with `--start`, `--stop SID`, `--get-details SID`, `--diff A B` |
| Build | `build_and_test.py` | xcodebuild build/test with parsed errors and xcresults |
| Localization | `localization_audit.py` | Missing keys and placeholder mismatches in `.xcstrings` / `.strings` |

`accessibility_audit.py` checks labels, identifiers, touch targets and nesting. `ui-tree` does not
report traits or hints, so those rules are skipped rather than flagged on every element. Hang
sessions and caches live under `~/.stupid-simulator/`. Limits are tuned with the `IOS_SIM_*`
environment variables each script's `--help` names (for example `IOS_SIM_BOOT_TIMEOUT=600` for slow
machines).

## Xcode 27 and Device Hub

- Simulator.app is gone; Device Hub (`Xcode.app/Contents/Applications/DeviceHub.app`, bundle
  `com.apple.dt.Devices`) replaced it. `open -a Simulator` does nothing. Simulators boot and run
  headless through `simctl`; stupid simulator or Device Hub are only needed for a window.
- `devicectl` handles device settings headless, for simulators and real devices alike:

  ```bash
  xcrun devicectl device orientation get|set|rotate --device <udid> [landscapeLeft|right]
  xcrun devicectl device settings appearance --device <udid> --mode dark
  xcrun devicectl device simulate statusBar preset screenshot --device <udid>
  xcrun devicectl device info displays --device <udid>
  ```

  It has no touch input; that is what `stupidsim` is for.
- IDB's `idb ui` fails on Xcode 27 because SimulatorKit moved to
  `Xcode.app/Contents/SharedFrameworks/`. `stupidsim` covers what it was used for, so it is not
  needed.
- To stop Xcode opening Device Hub when you press Run, quit Xcode and run
  `defaults write com.apple.dt.Xcode DVTiPhoneSimulatorAlwaysLaunchInCoreSimulatorSession -bool true`.

## Credits

The `scripts/` are adapted from Conor Luddy's MIT-licensed
[ios-simulator-skill](https://github.com/conorluddy/ios-simulator-skill); see `THIRD_PARTY.md`.
