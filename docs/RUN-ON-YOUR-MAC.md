# Run and test SimDeck on your Mac

This guide takes you from a fresh clone to a SimDeck you can click through with a real
iOS simulator and Android emulator. It also covers the DMG for sharing with others.

## 1. What you need

| Thing | Version | Why |
| --- | --- | --- |
| macOS | 14 Sonoma or later. **26 Tahoe** to see the Liquid Glass look | On 14 and 15 the app uses Apple's standard materials instead of glass |
| Xcode | 16 or later. **26** to build the Liquid Glass look | Builds the app and gives you `xcrun simctl` and iOS simulators |
| Xcode command line tools | Comes with Xcode | `xcrun` must point at the full Xcode, not only the command line tools |
| Android Studio | Any recent version | Gives you the Android SDK, `adb`, the emulator and an AVD |
| Git | Any | To clone the repo |

Check them in Terminal:

```sh
sw_vers -productVersion          # macOS version
xcodebuild -version              # Xcode version
xcode-select -p                  # should end in Xcode.app/Contents/Developer
xcrun simctl list devices booted # works, even if it lists nothing
```

If `xcode-select -p` prints `/Library/Developer/CommandLineTools`, point it at Xcode:

```sh
sudo xcode-select -s /Applications/Xcode.app/Contents/Developer
```

Open Xcode once and let it install its extra components. Then in **Xcode › Settings › Components**
make sure at least one iOS simulator runtime is installed.

### Android

1. In Android Studio, open **Settings › Languages & Frameworks › Android SDK › SDK Tools** and tick
   **Android SDK Platform-Tools** and **Android Emulator**.
2. Open **Device Manager** and create a virtual device (a Pixel with a recent system image is fine).
3. SimDeck finds `adb` in `ANDROID_HOME`, `ANDROID_SDK_ROOT`, `~/Library/Android/sdk` or Homebrew.
   Android Studio's default is `~/Library/Android/sdk`, so usually there is nothing to set.
   Check with:

   ```sh
   ~/Library/Android/sdk/platform-tools/adb version
   ```

## 2. Clone

```sh
git clone https://github.com/Abdelrahman-Yasser-1/simdeck.git
cd simdeck
```

## 3. Run it

Pick one of these three ways.

### A. From Terminal (quickest)

```sh
swift run SimDeck
```

The first build takes a minute or two. The SimDeck window opens, with an icon in the Dock and
one in the menu bar. Stop it with **⌘Q**, **Quit** in the menu bar panel, or Ctrl+C in Terminal. Run from Terminal, macOS asks
Terminal (not SimDeck) for any permission SimDeck needs.

### B. From Xcode (to read or change code)

```sh
open Package.swift
```

Xcode opens the package. Pick the **SimDeck** scheme and **My Mac** at the top, then press
**⌘R**. Press **⌘U** to run the tests.

### C. As a real app bundle (closest to what others get)

```sh
ARCHS="$(uname -m)" scripts/build-app.sh   # this Mac's chip only, quicker
open dist/SimDeck.app
```

Leave out `ARCHS=...` to build a universal app for Apple silicon and Intel. To make a DMG
from it: `scripts/make-dmg.sh` writes `dist/SimDeck-<version>.dmg`.

## 4. The command line tool

```sh
swift build -c release --product simdeckctl
.build/release/simdeckctl help
.build/release/simdeckctl devices
```

To have it everywhere, copy it to a folder on your `PATH`:

```sh
sudo cp .build/release/simdeckctl /usr/local/bin/
```

The app bundle also carries it at `SimDeck.app/Contents/Helpers/simdeckctl`.

## 5. First run

1. Boot an iOS simulator: open **Simulator** (`open -a Simulator`) or run
   `xcrun simctl boot "iPhone 16 Pro"` (any name from `xcrun simctl list devices`).
2. Start an Android emulator from Android Studio's Device Manager, or:

   ```sh
   ~/Library/Android/sdk/emulator/emulator -list-avds
   ~/Library/Android/sdk/emulator/emulator -avd <name from the list> &
   ```

3. The SimDeck window opens at launch (or click the Dock icon, or the menu bar icon). Booted
   devices show up in its sidebar within a few seconds, grouped iOS and Android. With none
   running, it shows checks that Xcode and `adb` are found, and how to fix each.
4. Open **Settings** (⌘, or the gear in the toolbar) if `xcrun` or `adb` live somewhere else,
   or to change where files are saved. The default is `~/Desktop/SimDeck`.
5. Enter your app's bundle ID (iOS) and package name (Android) under **Target app**. Many cards
   act on that app.

### Windows

- **Main window:** pick a device in the sidebar; its tools show on the right. Make the window
  wider and the cards go into two or three columns.
- **A device's own window:** hover a device in the sidebar and click the window button on its
  row (or right-click the row, or use the toolbar button, or the button next to the device chip
  in the menu bar panel). The window is small and tall, named after the device, and stays on top
  of the Simulator and the emulator while the pin in its title bar is on. Open one per device.
- **Menu bar panel:** still there, sharing the current device with the main window. The window
  button at its top opens the main window.
- **Settings › Where SimDeck shows:** "Show in menu bar" and "Show in Dock". One always stays on.

### Dock a panel to your device

Quit any older copy and open `dist/SimDeck.app` from step 3C. In the main window,
select **Open in Its Own Window** on the device row. Use **Panel Position** in
that window’s toolbar to choose Automatic, Left, Right, Below or Free Floating.
Move the Simulator across the desktop and check that the panel follows it.
The main window stays independent.

When macOS hides window titles, automatic matching can still work with one
running device and a single visible Device Hub, Simulator or emulator window. If the panel
stays put, check the message in **Panel Position**. For multiple devices, use
**Request Screen Recording Access** if offered. To add the app manually in
**Privacy & Security → Screen & System Audio Recording**, click **+** in the
upper list and select the built app under `dist`. Quit and reopen that copy.
Running `swift run SimDeck` alone does not produce a selectable app bundle.

### Permissions macOS may ask for

| When | What macOS asks | Needed for |
| --- | --- | --- |
| First iOS Home, Lock, App switcher, volume or rotate press | Allow SimDeck to control **System Events**, and add SimDeck under **Privacy & Security › Accessibility** | iOS hardware buttons press the Simulator app's menu items; simctl has no command for them |
| First global shortcut (⌃⌥⌘S, ⌃⌥⌘R, ⌃⌥⌘L) | Nothing usually | Shortcuts use Carbon hot keys, which need no permission |

If you said no by mistake, change it in **System Settings › Privacy & Security ›
Accessibility** and **› Automation**, then press the button again. With `swift run`,
look for **Terminal** in those lists instead of SimDeck.

## 6. Test checklist

Use a booted iOS simulator and a running Android emulator. Pick each one in the main window's
sidebar (or the device chip in the menu bar panel), then go through the tabs. A green toast at the bottom means the action ran; a red
one says what went wrong in plain words.

You need any app installed to try the app cards. A blank React Native or Xcode project is fine;
for React Native, `npx react-native run-ios` / `run-android` installs it.

### Windows

- [ ] **Main window:** opens at launch; both devices are in the sidebar under iOS and Android; picking one shows its tools; the window keeps its size after quitting and opening SimDeck again.
- [ ] **Two columns:** widen the main window; the cards go side by side, then back to one column when narrow.
- [ ] **Pop-out windows:** open the iPhone and the Android emulator each in its own window; put them side by side next to the Simulator and the emulator; both stay on top; a screenshot in each goes to its own device, and each shows its own green message.
- [ ] **Already open:** opening the same device again brings its window forward instead of opening a second one.
- [ ] **Keep on Top:** turn the pin off in one window; clicking the Simulator now covers it.
- [ ] **Device stops:** shut down the emulator with its window open; the window says it isn't running; boot it again and the tools come back.
- [ ] **Dock icon:** close all windows, click the Dock icon; the main window comes back.
- [ ] **Settings › Where SimDeck shows:** turn off "Show in Dock" (the Dock icon goes, the menu bar icon stays); then try turning off "Show in menu bar" too (the Dock icon comes back on by itself). Quit and open again in each mode.
- [ ] **Menu bar panel:** its window button opens the main window; the button next to the device chip opens that device's own window.

### Capture

- [ ] **Screenshot:** a PNG lands in `~/Desktop/SimDeck`; with "Copy to clipboard" on, paste it somewhere.
- [ ] **Framed screenshot:** "Frame a new screenshot" saves a framed image in the chosen App Store size; try a caption.
- [ ] **Screen recording:** start, tap around, stop; the video is saved, and "Show in Finder" opens it.

### App

- [ ] **Install app:** drop a simulator `.app` (iOS) or `.apk` (Android) on the drop zone; "Uninstall target app" removes it.
- [ ] **Deep links:** open `https://example.com` and one of your app's own links; save a link and reopen it in one click.
- [ ] **Push notification (iOS):** send the sample payload to your app; a banner shows on the simulator.
- [ ] **Permissions:** grant, revoke and reset location for your app, then check in the app.
- [ ] **App data:** "Reset app cache" keeps logins; "Delete all app data…" asks first and wipes everything.
- [ ] **App info:** "Load" shows version, build, paths and permissions.
- [ ] **Language and region:** "Relaunch in this language" with Arabic shows the app right to left.

### Device

- [ ] **Location:** set Cairo; a maps app moves there.
- [ ] **Route:** start a walk or drive; the blue dot moves along it; stop it.
- [ ] **Appearance:** switch light and dark.
- [ ] **Accessibility:** change the text size and check your app's layout.
- [ ] **Status bar:** "Clean (9:41)" shows 9:41 and full bars; "Reset" brings it back.
- [ ] **Network and battery (Android):** pick a slow speed and Apply, try "Go offline", set the battery low and Unplug.
- [ ] **SMS (Android):** send a message with a code; it shows in Messages.
- [ ] **Phone call (Android):** "Call the emulator", then Answer, Busy or Hang up.
- [ ] **Snapshots (Android):** save a snapshot, change something, load it back.

### Design

- [ ] **Design overlay:** "Choose image…"; it floats over the simulator with an opacity slider, click-through and lock.
- [ ] **Grid and ruler:** turn on a grid and rulers over the simulator.
- [ ] **Shortcuts:** with SimDeck in the background, press ⌃⌥⌘S for a screenshot.

### Hardware

- [ ] **Shake:** in a React Native debug app, the dev menu opens. On Android, also try "Open dev menu".
- [ ] **Hardware buttons (iOS):** Home, Lock, rotate, volume. macOS asks for permissions the first time (see above).
- [ ] **Hardware buttons (Android):** Home, Back, App switcher, Power, volume, rotate, notifications.
- [ ] **Fingerprint and Face ID (iOS):** turn enrollment on, trigger Face ID in your app, send "matching" then "wrong".
- [ ] **Fingerprint (Android):** enroll a finger in the emulator's **Settings › Security › Fingerprint**
      (press "Touch sensor" when it asks you to touch), then unlock with finger 1 and fail with another number.

### Command line

```sh
simdeckctl devices
simdeckctl screenshot ~/Desktop/home.png
simdeckctl appearance dark
simdeckctl shake
simdeckctl button home
simdeckctl biometrics match
```

## 7. Common problems

| What you see | Fix |
| --- | --- |
| "xcrun not found" or iOS devices never show up | `sudo xcode-select -s /Applications/Xcode.app/Contents/Developer`, then open Xcode once |
| "adb not found" or Android devices never show up | Install Platform-Tools in Android Studio, or set the `adb` path in Settings |
| Android emulator shows as "unauthorized" or "offline" | Run `adb kill-server && adb start-server`, or cold boot the emulator from Device Manager |
| The build fails with errors about `glassEffect` | Your Xcode is older than 26 and too old for the glass code path; update Xcode, or check that `xcodebuild -version` shows the Xcode you think it does |
| No glass look | Glass needs macOS 26; on 14 and 15 SimDeck uses standard materials on purpose |
| iOS buttons say SimDeck isn't allowed | Add SimDeck (or Terminal, with `swift run`) under Privacy & Security › Accessibility and › Automation |
| "SimDeck can't be opened" or "Apple could not verify…" | See [Opening a shared DMG](#8-sharing-simdeck-with-others) below |
| Panel shows no devices | Boot one first; SimDeck checks every few seconds, or press the refresh button |
| No menu bar icon and no Dock icon | Can't happen on purpose: one always stays on. If it does, quit SimDeck, run `defaults delete io.github.abdelrahman-yasser-1.simdeck showInDock` (with `swift run`: `defaults delete SimDeck showInDock`) and open it again |

## 8. Sharing SimDeck with others

A ready-made DMG is on the [Releases](https://github.com/Abdelrahman-Yasser-1/simdeck/releases) page.
The repository is public, so anyone with the link can download it.

It is signed ad hoc, not with an Apple Developer ID, and not notarized. So the first time
someone opens it, macOS shows **"Apple could not verify SimDeck is free of malware"** (macOS 15
and later) or **"SimDeck can't be opened because it is from an unidentified developer"** (macOS 14).
They open it once like this:

1. Open the DMG and drag **SimDeck** onto **Applications**.
2. Open SimDeck from Applications. macOS blocks it; click **Done** (or **OK**).
3. **macOS 15 or later:** open **System Settings › Privacy & Security**, scroll to the line about
   SimDeck and click **Open Anyway**, then confirm with your password or Touch ID.
   **macOS 14:** right-click SimDeck in Applications, choose **Open**, then **Open** again.

After that it opens normally. If the System Settings button doesn't show up, this Terminal
command does the same (it removes the "downloaded from the internet" mark from SimDeck only):

```sh
xattr -dr com.apple.quarantine /Applications/SimDeck.app
```

To get rid of these steps, sign and notarize with an Apple Developer account: see
[RELEASING.md](RELEASING.md#signing-and-notarization-optional).
