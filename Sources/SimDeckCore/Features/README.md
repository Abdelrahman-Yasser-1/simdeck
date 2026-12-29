# Features

Each feature adds one file here:

1. A capability protocol, such as `ScreenshotCapable`.
2. `extension IOSSimulatorController: ScreenshotCapable { ... }`
3. `extension AndroidEmulatorController: ScreenshotCapable { ... }`

Keep helpers in the same file and prefix their names with the feature, so
features built in parallel never collide. The matching UI is
`Sources/SimDeck/Sections/<Feature>Section.swift`.
