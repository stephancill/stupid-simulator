<p align="center">
  <img src="icons/icon-256.png" width="116" alt="">
</p>

<h1 align="center">stupid simulator</h1>

<p align="center">
  <strong>Your iOS simulators in windows again, and a command line agents can trust.</strong>
</p>

<p align="center">
  Xcode 27 replaced Simulator.app with Device Hub. stupid simulator connects to the same simulators
  Xcode installs and brings back the familiar window, scaling and shortcuts, with a command line
  tool for driving a device from a script or an agent.
</p>

<p align="center">
  <img src="assets/screenshot.png" width="800" alt="An iPhone Duo and an iPhone 17 Pro Max side by side, full screen">
</p>

## A fork of OpenDeviceHub

stupid simulator is a fork of [OpenDeviceHub](https://github.com/Mastersam07/OpenDeviceHub) v0.2.0.
It keeps upstream's app and adds what driving simulators from scripts and agents needed:

- **Typing works**: `type` sends keys the device acts on, with Shift for capitals and symbols, and
  the window forwards Shift, Control and Option. `key` presses keys by name, such as Delete, the
  arrows or ⌘A.
- **Home and Lock work**, from the command line and the device's body.
- **`ui-tree`** (upstream pull request #88) reads the accessibility tree, and works on ordinary
  iPhones and iOS 26 runtimes.
- **No silent success**: `--verify` on every input command, and `paste` checks what it placed.
- **`screenshot`**, **`list --json`** and **`booted`** in place of a UDID.
- **`stupidsim` on Linux**, driving [x86Sim](https://github.com/x86sim/x86sim)'s iOS simulators
  with the same commands.

What changed, why, and what was verified on which Xcode and runtime is in
[docs/implementation-notes.md](docs/implementation-notes.md).

<p align="center">
  <a href="https://github.com/stephancill/stupid-simulator/releases/latest/download/StupidSimulator.dmg">
    <img src="icons/download-button.png" width="332" alt="Download for macOS">
  </a>
</p>

## Install

Download [StupidSimulator.dmg](https://github.com/stephancill/stupid-simulator/releases/latest/download/StupidSimulator.dmg),
drag stupid simulator to Applications and launch it. Every version, with its checksums, is on
[Releases](https://github.com/stephancill/stupid-simulator/releases). The app is signed with a
Developer ID certificate and notarized, so there is no Gatekeeper warning. It does not update itself
yet: in-app updates are off until this fork publishes its own signed feed, so check Releases for new
versions.

The `stupidsim` command line tool ships inside the bundle. Choose **stupid simulator → Install
Command Line Tool** and it links `stupidsim` into a folder already on your `PATH`, asking for your
password only if every such folder belongs to the system. **Remove Command Line Tool** takes it away
again.

Then, in a new terminal, `stupidsim doctor` reports what it found and `stupidsim list` shows your
simulators.

### On Linux

`stupidsim` also runs on x86-64 Linux, where it drives the iOS simulators of
[x86Sim](https://github.com/x86sim/x86sim), which runs Apple's own simulator runtimes on Linux. The
commands, arguments and output are the same as on a Mac; the window is x86Sim's. Unpack
`stupidsim-<version>-linux-x86_64.tar.gz` from the newest `stupidsim for Linux` [release](https://github.com/stephancill/stupid-simulator/releases)
and run its installer:

```sh
tar xzf stupidsim-*-linux-x86_64.tar.gz && ./stupidsim-*-linux-x86_64/install.sh
```

It puts `stupidsim` in `~/.local/bin`, downloads x86Sim's AppImage, checked against its published
checksum, and extracts it to `~/.local/share/stupidsim/x86sim`. Run
`~/.local/share/stupidsim/x86sim/AppRun` once:
its setup downloads an iOS runtime from Apple (about 8 GB) and creates a device. Start the device, then `stupidsim doctor` and `stupidsim list`. A
device is named by its UDID or by its x86Sim name. `$STUPIDSIM_X86SIM` points `stupidsim` at
another extracted copy of x86Sim (its `AppRun`).

On Linux `ui-tree` also lists the web page an app shows, in Safari or a WKWebView, after the app's
own elements, so `tap --label` and `wait` reach links, headings and fields in it. A small library
from the package, loaded into WebKit's page processes, reads them (on a Mac neither Xcode nor
AXRuntime lists them). `stupidsim-linux boot` sets that up; a device started another way lists no
web content. `STUPIDSIM_WEBAX=0` leaves it out.

#### Drive a simulator on another machine

One Linux machine can run the simulators while lighter ones, a Mac included, use them over any network that joins
them: a LAN, a VPN, a tailnet. Where the simulator is booted:

```sh
stupidsim-linux serve --listen 0.0.0.0:7380   # prints a token; or add --no-token to let anyone in
```

On the other machine, which needs `stupidsim` and no Xcode or x86Sim:

```sh
stupidsim connect simbox:7380                 # asks for the token, and saves it for you alone
export STUPIDSIM_HOST=simbox:7380             # or --host simbox:7380 on one command
stupidsim install build/MyApp.app && stupidsim launch com.example.MyApp
stupidsim tap --label "Sign in" --verify
stupidsim screenshot
```

`install` sends the app from the machine you run it on. The token controls that machine's simulators and nothing else
there, and works for 30 days or `--ttl`. The connection is plain HTTP, so on a network you do not trust, listen only on
a VPN's address (`--listen 100.64.0.5:7380`) or put [an HTTPS proxy](docs/http-api.md#https) in front and connect to its
`https://` address. To cancel a token early, open
the control link from `x86sim serve status` and look under Share; `x86sim serve rotate` does not cancel it. Set `$STUPIDSIM_UDID` too: it
saves about a second a command. To watch in a browser, run `x86sim serve link` on the machine with the simulators.

With `--no-token`, skip `stupidsim connect`: anyone who can reach the address can use the simulators, though still
nothing else on that machine, until you press Control-C. Use it only on a network you trust. It and a VPN's address
alone need a version after 0.8.15.

To drive a simulator without `stupidsim`, from a script or another language, see the [HTTP API](docs/http-api.md).

Not available remotely: `app-switcher`, `notification`, `push --verify`, `ui-tree --at`, `--app` and `--focused`, a
pinch at an angle, and web page content that x86Sim's own tree leaves out.

#### Throwaway machines: cloud agent sessions and CI

Fetching and unpacking an iOS runtime from Apple, then booting a new device, takes about 20
minutes and 36 GB. `stupidsim-linux setup` does it in about two minutes instead (110 s in a
Claude Code cloud session, then a first boot of about 50 s), from a runtime store served read-only at
`https://stupidsim-store.stupidtech.net`:

- **Up front, only the runtime files a boot reads.** The base is 6,158 of the runtime's 588,000
  files (1.8 GB compressed), plus every bundle's metadata (6 MB).
- **Every other runtime file the first time something opens it.** The runtime is mounted as an
  overlay over a FUSE file system that fetches a bundle at a time from the store, so any app runs,
  and so do Safari, Maps and the other system apps. Mounting needs root.
- **x86Sim's translation cache and a device that has already booted once**, so the first boot is a
  normal one.

An app's files can still be fetched up front, by recording a manifest on a machine with the whole
runtime ([docs/runbooks/app-manifest.md](docs/runbooks/app-manifest.md)). Each new iOS version is
added with [docs/runbooks/new-ios-version.md](docs/runbooks/new-ios-version.md).

For a Claude Code cloud environment (or any x86-64 Ubuntu machine, as root), no credentials are
needed:

```sh
# downloaded, then run: an agent's permission check may refuse piping a download into bash
curl -fsSL -o cloud-setup.sh https://raw.githubusercontent.com/stephancill/stupid-simulator/main/linux/cloud-setup.sh && bash cloud-setup.sh
stupidsim-linux boot     # at the start of each session; waits for the home screen
```

Put the first line in the environment's setup script, so its snapshot keeps the result, and the
second at the start of each session. `STUPIDSIM_APPS` optionally names apps whose recorded runtime
files to fetch up front; any other file is fetched when first opened, and logged in
`~/.local/share/x86sim/runtimes/<runtime>/layers/lazy.log`.
A store of your own works too: point `STUPIDSIM_PUBLIC_STORE` at it, or use the signed variables
described in [`linux/stupidsim-linux`](linux/stupidsim-linux).

x86Sim is a separate GPL-3.0 project by other people; `stupidsim` only runs it. Apple's licence for
its simulator runtimes is written for Apple-branded computers, and the store serves files from
Apple's runtime: whether to use them elsewhere is yours to decide.

## For agents

[`skills/stupid-simulator`](skills/stupid-simulator/SKILL.md) is a skill for coding agents (Claude
Code, Codex, OpenCode and others that read `SKILL.md`): the read, act and verify loop with
`stupidsim`, what goes wrong on Xcode 27 and how to recover, OCR for web content the accessibility
tree misses, and scripts for simulator lifecycle, permissions, push, location, logs, hangs and
audits. Link or copy the folder into your agent's skills directory.

## Features

- **A window per device**: several simulators side by side, resizable from any edge or corner, full
  screen, keep on top, and each window remembers where you put it.
- **Precise scaling**: Point Accurate, Pixel Accurate, Physical Size or Fit, with the device body
  drawn around the screen or hidden.
- **Opens like an app**: click the icon for whatever is running, or pick a simulator from the Dock
  icon or File → Open Simulator. A device booted anywhere else gets a window here too.
- **Familiar shortcuts**: the Simulator keys you already know.
- **Input**: click to tap and drag, pinch and rotate with the trackpad, type with your Mac
  keyboard, and swipe up from the bottom edge for home or the app switcher. Send keys to the device or
  keep them, connect the Mac keyboard as the device's hardware keyboard, and match its language to
  yours.
- **Device controls**: Home, Lock, volume, rotation, Siri, the Action button and light or dark
  appearance, from the menu or by clicking the buttons on the device body. Restart or erase a device,
  step its text size, turn on increased contrast, trigger an iCloud sync, and set a location from a
  scenario or your own coordinates.
- **Foldables**: the iPhone Duo appears as the device itself, bent by the hinge. Pick cover, half
  open or fully open from the window's bar, and the window follows whichever screen the device is
  using. Hover a button on the body and it comes up; click it and it presses.
- **Create a simulator**: name it, pick a device type and an OS version, and it boots and opens. The
  two lists follow each other, so a device an installed runtime cannot run is never offered.
- **Screenshots and recordings**: a capture appears beside the window first, where you can open,
  copy, save it elsewhere, reveal it in the Finder or throw it away. Left alone it files itself. The
  folder is yours to choose. Settings independently choose screenshot and recording folders, or can
  make Save Screen write the image to the Mac clipboard without creating a screenshot file.
- **The clipboard stays in step**: copy on the Mac and it is on the device; copy on the device and it
  is on the Mac when you switch to another app. Or do it by hand from Edit.
- **Settings**: whether closing a window shuts the device down, whether launching opens the
  simulator you had last, where captures go, whether screenshots are saved to the clipboard instead,
  whether pasteboards stay in sync, and which app opens device links.
- **Drag and drop**: drop a file or a link onto a device to open it there, or an `.apns` payload
  with a `Simulator Target Bundle` key to send it as a push notification.
- **Follows the device**: shut a simulator down from anywhere and its window says so and offers to
  start it again; boot it and the window reattaches on its own.
- **Debug helpers**: slow animations, shake, simulated memory warning, the system log and app data
  in the Finder, and a click to frame latency overlay.
- **A command line tool**: `stupidsim` drives a simulator from a script: tap, swipe, pinch, type,
  buttons, rotation, push notifications and acting on their banners. `stupidsim ui-tree` prints the accessibility tree of the app in front, each element
  with the coordinates `tap` takes. One menu item puts it on your `PATH`.

<details>
<summary>Keyboard shortcuts</summary>

| Keys | Does |
|---|---|
| ⌘1 ⌘2 ⌘3 ⌘4 | Point Accurate, Pixel Accurate, Physical Size, Fit |
| ⌘B | Show device bezel |
| ⌘T | Keep on top |
| ⌃⌘F | Enter full screen |
| ⌘W | Close window |
| ⇧⌘H | Home |
| ⌘L | Lock |
| ⌘↑ ⌘↓ | Volume up, volume down |
| ⌘← ⌘→ | Rotate left, rotate right |
| ⌘S | Save screenshot |
| ⌘R | Record screen |
| ⌘C | Copy screenshot |
| ⌘V | Paste to device |
| ⇧⌘A | Toggle appearance |
| ⌃⌘Z | Shake |
| ⇧⌘L | Show click to frame latency |

</details>

<details>
<summary>Command line</summary>

Every command takes a simulator UDID, which `stupidsim list` prints, or `booted` for the only booted
simulator. Leave it out to use `$STUPIDSIM_UDID`, or else the only booted simulator; `--udid <udid>`
works too. `stupidsim help <command>` has the full options.

`tap` and `wait` find elements the way `ui-tree` prints them, so a script names what it wants rather
than copying coordinates: `--label` (exact, or else a case-insensitive part of the label), `--id`,
`--role`, and `--index` when several match. `tap --label` waits for the element to appear first, and
fails with what is on screen when it does not.

CoreSimulator accepts input whether or not the device acts on it, so the input commands take
`--verify`: the command then fails (exit 2) unless the screen changes, and exits 3 when the screen was
already changing too much to tell. `paste` always reads the pasteboard back, and fails when Device Hub
or pasteboard sync has overwritten it.

| Command | Example |
|---|---|
| `doctor` | `stupidsim doctor` |
| `list` | `stupidsim list --json` |
| `view` | `stupidsim view A1B2C3D4 --boot` |
| `tap` | `stupidsim tap booted --label Save --role Button --verify`, `--at 0.5,0.5`, or `--x 0.5 --y 0.5`; `--long` for a long press |
| `wait` | `stupidsim wait A1B2C3D4 --label "Saved" --timeout 10`, or `--gone` |
| `swipe` | `stupidsim swipe A1B2C3D4 --from 0.5,0.8 --to 0.5,0.2` |
| `pinch` | `stupidsim pinch A1B2C3D4 --from 0.2 --to 0.7` |
| `type` | `stupidsim type A1B2C3D4 "Hello@example.com!"` |
| `key` | `stupidsim key A1B2C3D4 delete --repeat 3` or `stupidsim key A1B2C3D4 cmd+a delete` |
| `push` | `stupidsim push booted --bundle-id com.example.App --title Hi --body There --verify`; a `mutable-content` payload runs the app's Notification Service Extension first |
| `notification` | `stupidsim notification booted reply "On my way" --match There` |
| `paste` | `echo hello \| stupidsim paste A1B2C3D4` |
| `copy` | `stupidsim copy A1B2C3D4` |
| `button` | `stupidsim button A1B2C3D4 home` |
| `remote` | `stupidsim remote A1B2C3D4 down down select` (Apple TV: up, down, left, right, select, menu, home, play-pause) |
| `rotate` | `stupidsim rotate A1B2C3D4 landscapeLeft` |
| `home-swipe` | `stupidsim home-swipe A1B2C3D4` |
| `app-switcher` | `stupidsim app-switcher A1B2C3D4` |
| `ui-tree` | `stupidsim ui-tree A1B2C3D4 --labelled`, `--springboard`, `--at 0.88,0.93`, `--app com.example.app` or `--focused` |
| `screenshot` | `stupidsim screenshot booted screen.png` |

</details>

## Current limitations
- **A device taller than your display** keeps its bottom edge off screen, where the pointer cannot
  reach it. Use Fit.
- **The compact layout below 340 points wide** is written and unit tested but has never been used by
  hand.
- **Other Apple platforms**: Apple TV simulators work from the command line only. `remote`,
  `type`, `key`, `screenshot` and `--verify` work, but `ui-tree` needs `--app` and shows only the
  focused element (or the one at `--at`), and touch commands are refused. The viewer does not show
  them. watchOS and visionOS simulators are not supported.
- **On Linux**, `notification expand` and `reply` are refused, a push that would run a Notification
  Service Extension needs `--skip-service-extension`, the viewer is x86Sim's, and `list --source` and
  the window options of `view` are Mac only.

Want to help close one of these? Pull requests are welcome. [ROADMAP.md](ROADMAP.md) is where that
list is going: location, push, biometrics, proxy certificates, device management, and the project
aware tooling this exists for.

## Working with Device Hub

Xcode 27 opens Device Hub itself when you run an app on a simulator, and other tools may launch it
too. stupid simulator shows the same devices, so both can be on screen at once. Two of Apple's own
settings make them share better.

Quitting Device Hub can shut down the simulators it started, which closes their windows here. To stop
that, quit Device Hub and run:

```sh
defaults write com.apple.dt.Devices shutdownStartedDevicesOnQuit -bool false
```

To stop Xcode opening Device Hub at all, quit Xcode and run:

```sh
defaults write com.apple.dt.Xcode DVTiPhoneSimulatorAlwaysLaunchInCoreSimulatorSession -bool true
```

Xcode then boots the simulator without a window of its own and yours is the one you use. With this
on, boot the device here before pressing Run, or Xcode may shut it down when you press Stop.

**stupid simulator → Settings → Links** offers to open `devices://` links here instead. That covers
links only. Nothing can take over from a tool that launches Device Hub directly, because it is
launched by name rather than through the link.

## Requirements

macOS 14 or later, Apple silicon, and Xcode 26 or 27 with at least one iOS simulator runtime.

On Linux: x86-64 with glibc 2.39 or newer and what [x86Sim needs](https://github.com/x86sim/x86sim#requirements)
(a Vulkan driver, or its software rendering, 16 GB of memory and about 45 GB free for a runtime).

Apple silicon only, and not by preference: the simulator frameworks this app loads from Xcode ship
as `arm64e` with no Intel slice, so an Intel build would launch and then fail at the first framework
load.

## Building from source

```sh
scripts/build.sh              # the executables
scripts/build-app.sh release  # build/stupid simulator.app
swift test --package-path engine
```

Use `scripts/build.sh` rather than `swift build` directly: SwiftPM records the deployment target as
the linked SDK version, and AppKit then gives the window its pre macOS 26 appearance. Tests that
need a booted simulator are gated behind `ODH_INTEGRATION=1` and skip otherwise.

On Linux, with Swift 6.2 or newer and zlib's headers (`zlib1g-dev`), `scripts/build-linux.sh`
builds the command line and packages it as `dist/stupidsim-<version>-linux-x86_64.tar.gz`. The helper it
runs inside x86Sim's devices, `guest/bin/stupidsim-guest`, is an iOS simulator program and is built
on a Mac with `scripts/build-guest.sh`.

Source builds are signed ad hoc and need no Apple account or certificates. They report version
`0.0.0-dev` and carry no update channel, so in-app updates stay off unless an update signing key is
configured and a source build can never replace itself with a release.

## Contributing

Bug reports, feature ideas and pull requests are welcome. A bug report is far more useful with the
output of `stupidsim doctor`, which names your macOS version, Xcode version, device and runtime.

For a vulnerability, please read [SECURITY.md](SECURITY.md) instead of opening an issue. It also
describes what the app does to your machine, which is worth knowing given it loads private
frameworks out of your Xcode. Maintainers cutting a release want [RELEASING.md](RELEASING.md).

## License

[MIT](LICENSE). stupid simulator is a fork of
[OpenDeviceHub](https://github.com/Mastersam07/OpenDeviceHub) by Samuel Abada (MIT). The Indigo touch
message layout and hardware button constants are adapted from
[idb](https://github.com/facebook/idb) (Meta Platforms, MIT) and the rotation path from Siniulator
(MIT); see [third-party notices](THIRD_PARTY_NOTICES.md).

## Disclaimer

stupid simulator is an independent open source project, and not endorsed by the OpenDeviceHub
maintainers. It is not affiliated with, endorsed by or
sponsored by Apple Inc.

It bundles no Apple frameworks, simulator runtimes or device bezel assets. It uses your local Xcode
installation and the components installed through it, loaded at runtime.
