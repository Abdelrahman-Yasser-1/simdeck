# Architecture

```
SimDeck (SwiftUI menu bar app, macOS only)
  PanelView -> FeatureSections -> Sections/<Feature>Section.swift
  DeviceHub: device list polling, picked device, perform(...) and status
        |
SimDeckCore (Foundation only, builds and tests on Linux)
  DeviceController protocol
    IOSSimulatorController   -> xcrun simctl ...
    AndroidEmulatorController -> adb -s <serial> ...
  Features/<Feature>.swift: a capability protocol plus one extension per controller
  CommandRunner: ProcessCommandRunner (real) / FakeCommandRunner (tests)
```

## Adding a feature

1. `Sources/SimDeckCore/Features/<Feature>.swift`: a protocol such as
   `ScreenshotCapable`, conformed to by both controllers in extensions.
   Prefix any helper types with the feature name.
2. `Sources/SimDeck/Sections/<Feature>Section.swift`: replace the placeholder
   with a `SectionCard`. Run actions with `hub.perform("Label") { device, controller in ... }`
   and cast `controller` to your capability protocol.
3. `Tests/SimDeckCoreTests/<Feature>Tests.swift`: stub the exact commands with
   `FakeCommandRunner` and check the arguments sent.

Rules:

- Commands never go through a Mac shell. Arguments are passed as an array.
- Anything sent through `adb shell` is parsed by the device's shell, so quote
  values with `AndroidShell.quote` and validate app identifiers with `AppIdentifier`.
- When a device can't do something (old Android, a platform gap), show an
  `UnavailableNote` that says why instead of hiding or faking it.
- Errors reach the user through `CommandError` in plain words.

## Look (Liquid Glass)

The panel uses Apple's Liquid Glass on macOS 26 and falls back to materials on
macOS 14 and 15. Sections don't check versions themselves; they use the helpers in
`Support/GlassStyle.swift`:

- `SectionCard` (glass card with a coloured icon tile; tile colours are in `SectionPalette`)
- `.simDeckCard()`, `.simDeckGlass(in:tint:interactive:)` for other glass surfaces
- `.simDeckProminentButton()` for a card's main action, `.simDeckButtonStyle()` for secondary ones
- `SimDeckGlassGroup` (a `GlassEffectContainer` on macOS 26)

Glass code sits behind `#if compiler(>=6.2)` and `if #available(macOS 26.0, *)`, so the
package still builds with older Xcodes and runs on macOS 14. The panel paints no window
background of its own, so the menu bar window's system material shows through.

## CI

- Linux: builds everything and runs the engine tests in `swift:6.1-noble`.
- macOS (pull requests only): on a macOS 26 runner with Xcode 26, builds the app in
  release mode and runs the tests.
- Screenshots: pushing a `shots/<name>` branch renders the panel on macOS 26 with sample
  devices, in light and dark, and force-pushes the PNGs to `screenshots-output-shots-<name>`
  (also uploaded as an artifact). The renderer puts the panel in a stand-in window over a
  gradient "desktop" and captures it with `screencapture`, so glass renders as on a Mac.

## Shipping

`scripts/build-app.sh` and `scripts/make-dmg.sh` turn the package into `SimDeck.app` and a DMG;
`.github/workflows/release.yml` runs them on tags. See [RELEASING.md](RELEASING.md).
