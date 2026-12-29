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

## Project layout

See [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md).

```sh
swift test   # engine tests, no simulator needed
```
