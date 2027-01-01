# SimDeck

A macOS app for everyday iOS Simulator and Android emulator chores, with the same
tools for both platforms: in a main window with every running device in a sidebar, in a
small window per device that floats over the simulator, and in the menu bar.

It drives `xcrun simctl` and `adb` directly, so there is nothing to install
in your app.

## Features

| Feature | iOS Simulator | Android emulator |
| --- | --- | --- |
| Device list and picker | yes | yes |
| Main window with a device sidebar; a pop-out window per device (several side by side, kept on top) | yes | yes |
| Screenshot (to file or clipboard) | yes | yes |
| Saved deep links, with fill-in values | yes | yes |
| Location and saved places | yes | yes (set only; Android has no "clear") |
| Dark mode | yes | yes (Android 10+) |
| Reset app cache / delete app data | yes | yes (cache alone: debug builds or root) |
| App info: version, data folder, preferences | yes | yes |
| Incoming SMS | no: the simulator has no Messages service, so SimDeck copies a code to its clipboard instead | yes |
| Network speed and offline | no: the simulator uses your Mac's network | yes |
| Battery and signal | no: the simulator has no battery or radio | yes |
| Emulator snapshots (save, load, delete) | no: simctl has no snapshots | yes |
| Shake, which also opens React Native's dev menu (`simdeckctl shake`) | yes | yes (swings the motion sensor; "Open dev menu" presses Menu) |
| Fingerprint and Face ID: match, wrong finger or face (`simdeckctl biometrics`) | yes (Face ID or Touch ID, plus enroll on/off) | yes (touch the sensor with finger 1–10; enroll once in the emulator's Settings) |
| Hardware buttons (`simdeckctl button`) | Home, Lock, App switcher, volume, rotate: through the Simulator app's menus, needs Accessibility permission | Home, Back, App switcher, Power, volume, rotate, notifications and quick settings |
| Design overlay and grid with rulers | yes | yes |
| `simdeckctl` command line tool | yes | yes |

## Install

1. Download the latest `SimDeck-<version>.dmg` from [Releases](https://github.com/Abdelrahman-Yasser-1/simdeck/releases).
2. Open it and drag **SimDeck** onto **Applications**.
3. Open SimDeck from Applications. The SimDeck window opens, and its icon is in the Dock and the menu bar.

Until SimDeck is signed with an Apple Developer ID, macOS asks you to confirm the first launch:

- **macOS 14:** right-click SimDeck in Applications, choose **Open**, then **Open** again.
- **macOS 15 or later:** open it once (macOS blocks it), then go to **System Settings › Privacy & Security**,
  scroll down to the message about SimDeck and click **Open Anyway**.

You only do this once. The first time SimDeck opens, a short welcome checks that Xcode
and Android Studio's tools are found and a device is running, and says how to fix each.

Needs macOS 14 or later, plus Xcode for iOS simulators and/or Android Studio (with SDK Platform-Tools)
for emulators. SimDeck finds `adb` in `ANDROID_HOME`, `ANDROID_SDK_ROOT`, `~/Library/Android/sdk` or
Homebrew; set another path in Settings if yours lives elsewhere.

The app also carries `simdeckctl`, at `SimDeck.app/Contents/Helpers/simdeckctl`.

## Windows, Dock and menu bar

Select a running iOS simulator or Android emulator in the sidebar. Press **⌘K** to
find a tool. In a wide window, **Load preview** takes a temporary screenshot. Refresh
it after the device screen changes. Use **Library** to browse the configured capture
folder and **Build insights** to open an Xcode `Logs/Build/LogStoreManifest.plist`.

Choose **Dock panel** to open a separate panel for the selected device. Use
**Settings › Device panel** to adjust its behavior.

- **Follow device** moves the panel with its device. Turn it off to drag the header
  independently. Automatic, left, right and below placements use the shared gap.
- **Pin above other windows** keeps the panel in front. With pinning off, the panel
  follows the device in the window stack.
- **Follow active device** switches the workspace, menu bar and global shortcut target
  when SimDeck can identify the focused device. Separate panels keep their own targets.

The menu bar opens quick actions. Choose **All tools** for the full set. Under
**Settings › General**, keep at least one of the menu bar or Dock icons visible.

## Target app

Open **App actions › Target app** to search the selected device by app name, iOS bundle
ID or Android package name. Both system and user-installed apps appear. Use the refresh
button after installing an app. **Add manually** saves an identifier and optional name
for later, even before installation. Selecting a target updates all panels for that
platform. Removing a saved target leaves the device untouched.

On Android, SimDeck temporarily copies a small label reader to the emulator, runs it
through adb and removes it. No app is installed. If the emulator blocks label lookup,
search by package name. The reader’s source and rebuild script are in `scripts/android`.

## Network inspector

Choose **Network › Import HAR** to review a local HTTP archive up to 32 MB.
Import replaces the selected device’s in-memory session. The inspector reads up to
the last 500 entries. It shows HTTP and HTTPS requests and previews up to 16,384
characters of each text response. It omits URL credentials, queries, fragments and
all headers outside a short display list. Paths and bodies can still contain private
data. Review reports before sharing and use **Settings › Network › Hide response
bodies** to omit bodies from the inspector and copied reports.

**Show sample traffic** creates simulated requests. Pause, replay and sample speed
operate on those examples. SimDeck does not intercept live traffic or resend imported
requests. **Device speed** controls Android emulator connectivity and explains the
Mac-wide options for iOS.

## Run from source

**Step-by-step guide:** [docs/RUN-ON-YOUR-MAC.md](docs/RUN-ON-YOUR-MAC.md) covers what to install,
cloning, running from Terminal or Xcode, permissions, a test checklist for every card and common problems.

Needs Xcode 16 or later; Xcode 26 builds the Liquid Glass look (shown on macOS 26).

```sh
swift run SimDeck
```

Boot a simulator or emulator and it shows up within a few seconds.

To build the app bundle and DMG yourself: `scripts/build-app.sh` then `scripts/make-dmg.sh`
(see [docs/RELEASING.md](docs/RELEASING.md)).

## Command line

`simdeckctl` does the same actions from Terminal, so scripts and coding agents can use them.

```sh
swift build -c release --product simdeckctl
cp .build/release/simdeckctl /usr/local/bin/   # optional

simdeckctl devices                              # id, platform, OS, name (tab-separated)
simdeckctl screenshot ~/Desktop/home.png
simdeckctl --device "Pixel 7" open myapp://orders/42 --package com.example.app
simdeckctl location set 30.0444 31.2357
simdeckctl appearance dark
simdeckctl cache clear --app com.example.app
simdeckctl data delete --app com.example.app --yes
simdeckctl sms 5551234 "Your code is 123456"    # Android
simdeckctl clipboard 123456                     # iOS
simdeckctl network edge                         # Android
simdeckctl battery 5 --unplugged                # Android
simdeckctl appinfo --app com.example.app --json
simdeckctl snapshot save logged-in              # Android
simdeckctl help
```

- `--device <udid|serial|name>` picks the device (names match whatever the case). It isn't needed when only one device is booted.
- `--json` prints results as JSON. `--xcrun` and `--adb` point at other copies of those tools.
- Results go to standard output, errors to standard error. Exit codes: 0 done, 1 the action failed, 2 the command line was wrong.

## Project layout

See [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md).

```sh
swift test   # engine tests, no simulator needed
```
