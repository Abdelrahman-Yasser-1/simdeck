# SimDeck

A macOS menu bar app for everyday iOS Simulator and Android emulator chores,
with the same panel for both platforms.

It drives `xcrun simctl` and `adb` directly, so there is nothing to install
in your app.

## Features

| Feature | iOS Simulator | Android emulator |
| --- | --- | --- |
| Device list and picker | yes | yes |
| Screenshot | planned | planned |
| Screen recording | planned | planned |
| Saved deep links | planned | planned |
| Location | planned | planned |
| Dark mode | planned | planned (Android 10+) |
| Clean status bar | planned | planned |
| Permissions | planned | planned |
| Reset app cache / clear app data | planned | planned |
| Incoming SMS | not possible (see below) | planned |

## Run it

Needs macOS 14 or later, Xcode 15 or later, and Android Studio's platform tools for Android.

```sh
swift run SimDeck
```

A phone icon appears in the menu bar. Boot a simulator or emulator and it shows up within a few seconds.

SimDeck finds `adb` in `ANDROID_HOME`, `ANDROID_SDK_ROOT`, `~/Library/Android/sdk` or Homebrew. Set another path in Settings if yours lives elsewhere.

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
