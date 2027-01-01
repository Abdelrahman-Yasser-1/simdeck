# Android Studio embedded emulator docking

[U01 panel](workspace.md#u01) · [Engineering gates](CONTRACTS.md#feasibility-gates)

**Deferred by user request.** Revisit after standalone docking. This document records research only. No plugin or embedded window tracking ships with this change.

## Feasibility

SimDeck already selects ready adb emulator serials in AndroidEmulatorController. Verify discovery independently of panel placement. Android Studio uses a [Running Devices tool window][ref0] and can [start an emulator without its own Qt window][ref1]. The current Quartz matcher looks for an emulator-owned window. Matching the entire IDE by title cannot identify the rendered device or active tab.

The local Android Studio 2026.1 installation contains com.android.tools.idea.streaming.emulator.EmulatorView in plugins/android/lib/android.jar. Public JVM methods include getDisplayRectangle() and getDeviceId(). StreamingDeviceId exposes getSerialNumber(). This is a static inspection only. These IDE implementation classes can change between builds. Live access, coordinate units and compatibility remain unverified.

## Recommended prototype

1. Start with a read-only macOS Accessibility inspection of the selected Running Devices tab. Check whether the emulator serial and actual display rectangle are both available when two emulators have identical model names. Do not request broad permissions automatically. If either datum is missing, skip automatic attachment using that route.
2. For precise bounds, prototype an optional IntelliJ plugin using the [tool window lifecycle][ref2]. On the UI thread locate the visible emulator view for the selected content. Read the serial and display rectangle. Validate local versus screen coordinates and display scale at 1× and 2×. Support only verified Studio builds. Hide the integration when APIs are missing.
3. Send only a version, session ID, sequence, serial, display identifier, screen rectangle, visible flag and expiry over a user-scoped local Unix socket with explicit pairing. Do not send project names, screenshots or command access. Coalesce events on move, zoom, rotation, tab change, resize and undock. Expire stale frames after missed heartbeats.
4. Resolve embedded bounds by exact serial before standalone discovery. Convert to AppKit points once. Keep the panel pinned to its original adb serial. Freeze positioning on hidden tabs, ambiguous views, workspace changes or lost connection. Preserve Free Floating. Offer a separate IDE tool window if the panel would cover the editor in full screen.
5. Test two project windows, same-model AVDs, floating and docked tools, split editors, display migration, Spaces and plugin disable. Check that no action switches devices when a tab changes. Keep standalone Device Hub and Android behavior covered by PanelTests.

An independent SimDeck tool window inside Studio would require plugin UI and command integration. The first prototype only positions the existing macOS panel near the embedded display.

[ref0]: https://developer.android.com/studio/run/emulator-launch-separate-window

[ref1]: https://developer.android.com/studio/run/emulator-commandline

[ref2]: https://plugins.jetbrains.com/docs/intellij/tool-windows.html
