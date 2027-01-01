# Workspace and shortcuts

[Orchestrator](ORCHESTRATOR.md) · [Testing and file conventions](ORCHESTRATOR.md#delivery-checks)

## U01

### Panel

**Standalone docking verified.** The user confirmed that the panel docks beside both the iOS Simulator in Device Hub and the standalone Android emulator. The per-device position menu supports automatic placement, left, right, below and free floating. PanelTests covers matching, placement, drag tracking and Spaces transitions.

**Deferred** — [Android Studio embedded emulator docking](ANDROID-STUDIO.md) is a separate follow-up. It does not block standalone docking.

**Remaining U01 work** — Verify multiple displays and interrupted Spaces gestures live. Keep the current tabs and minimum size until the new strip, spring transition and minimized tab are ready.

Requires baseline checks. Shared interface requirement.

| iOS | Android |
| --- | --- |
| Simulator and Device Hub | Emulator windows |

- [ ] Reproduce the acceptance case in `Tests/SimDeckAppTests/PanelTests.swift`. Confirm the missing behavior or record existing coverage.
- [ ] Separate the icon strip from its content card. Add Captures, Compare, Actions, Accessibility, Network and conditional Trace tabs with blue selection and a More menu. Follow window movement, spring to the roomier edge, pin left/right/bottom, persist visibility and support Command-hover minimize to a SimDeck tab. Start in `Sources/SimDeck/PanelView.swift`.
- [ ] Run `swift test --filter PanelTests` and verify the following on supported targets. Move two windows between displays and restore one minimized panel. Each retains its target and tab. Explain unavailable overlays.

**Proposed defaults and state** — Dynamic placement, expanded panel, Captures first. Save pin and tab by device.

**Implementation contract** — Observe target frame and visible display. Give drag priority over spring motion.

- [ ] Add a second regression case. Move left to right, pin below, disconnect second display and restore. Tab remains reachable and panel stays on screen.
- [ ] Record [verification evidence](VERIFY.md) for this item. Applicable [technical gates](CONTRACTS.md#feasibility-gates) include F1.

## U02

### Menu

Requires [U01](workspace.md#u01). Shared interface requirement.

| iOS | Android |
| --- | --- |
| simctl actions | adb actions |

- [ ] Reproduce the acceptance case in `Tests/SimDeckAppTests/MenuTests.swift`. Confirm the missing behavior or record existing coverage.
- [ ] Share the command registry with the menu bar. Include clipboard preview, recent builds, capture, simulator and connected device menus, utilities, cache cleanup, window visibility, Settings, tips, onboarding, roadmap, diagnostics and quit. Start in `Sources/SimDeck/SimDeckApp.swift`.
- [ ] Run `swift test --filter MenuTests` and verify the following on supported targets. Hide both panels and run a screenshot from the menu. Cancel cache deletion and verify files remain.

**Proposed defaults and state** — Menu enabled, clipboard never runs automatically.

**Implementation contract** — Resolve commands at menu opening. Preview pasted URL and identify device before opening.

- [ ] Add a second regression case. Change focus during confirmation. Abort stale request. Verify hidden-panel Stop and Quit with active recording.
- [ ] Record [verification evidence](VERIFY.md) for this item. Applicable [technical gates](CONTRACTS.md#feasibility-gates) include F1.

## U03

### Dashboard

Requires [U01](workspace.md#u01). Shared interface requirement.

| iOS | Android |
| --- | --- |
| Build and network routes | Network and supported build routes |

- [ ] Reproduce the acceptance case in `Tests/SimDeckAppTests/DashboardTests.swift`. Confirm the missing behavior or record existing coverage.
- [ ] Keep the device sidebar. Add Welcome with activity grid, build and network insights, new feature count, changelog, roadmap and settings. Route panel summaries into full windows. Start in `Sources/SimDeck/MainWindowView.swift`.
- [ ] Run `swift test --filter DashboardTests` and verify the following on supported targets. Opening an insight preserves the selected device and app. Empty history offers setup.

**Proposed defaults and state** — Welcome on first launch, then last valid destination.

**Implementation contract** — Keep selection in a per-window navigation model and clear dependent filters on account or target switch.

- [ ] Add a second regression case. Delete selected insight while searching. Detail clears, search survives and badge updates once.
- [ ] Record [verification evidence](VERIFY.md) for this item. Applicable [technical gates](CONTRACTS.md#feasibility-gates) include F1.

## U04

### Preferences

Requires [U01](workspace.md#u01). Shared interface requirement.

| iOS | Android |
| --- | --- |
| Xcode picker | SDK and adb picker |

- [ ] Reproduce the acceptance case in `Tests/SimDeckAppTests/PreferencesTests.swift`. Confirm the missing behavior or record existing coverage.
- [ ] Group General, Captures, Comparing, App Actions, Shortcuts, CLI and Agent, Devices, Connections and About. Persist startup, login, menu, floating and compact options with help text. Start in `Sources/SimDeck/SettingsView.swift`.
- [ ] Run `swift test --filter PreferencesTests` and verify the following on supported targets. Relaunch with compact mode and menu enabled. Invalid tool paths show repair without losing other settings.

**Proposed defaults and state** — Use discovered tool paths, launch at login off, compact off.

**Implementation contract** — Validate tool executables before saving. Reflect actual login-item authorization after returning from System Settings.

- [ ] Add a second regression case. Choose nonexistent Xcode, cancel and reopen. Last valid executable remains selected.
- [ ] Record [verification evidence](VERIFY.md) for this item. Applicable [technical gates](CONTRACTS.md#feasibility-gates) include F1.

## U05

### Appearance

Requires [U01](workspace.md#u01). Shared interface requirement.

| iOS | Android |
| --- | --- |
| macOS host | macOS host |

- [ ] Reproduce the acceptance case in `Tests/SimDeckAppTests/AppearanceTests.swift`. Confirm the missing behavior or record existing coverage.
- [ ] Reuse GlassStyle and SectionCard, native controls, SF Symbols, short group labels, expandable advanced controls and status text alongside color. Start in `Sources/SimDeck/Support/GlassStyle.swift`.
- [ ] Run `swift test --filter AppearanceTests` and verify the following on supported targets. Render light and dark on macOS 14/15 materials and 26 glass. Keyboard traversal and VoiceOver identify every icon at narrow width.

**Proposed defaults and state** — Follow system appearance, motion and transparency.

**Implementation contract** — Centralize tokens and availability guards in GlassStyle. Expose status as text and icon.

- [ ] Add a second regression case. Increase contrast while a warning is visible. Text stays legible without relying on orange.
- [ ] Record [verification evidence](VERIFY.md) for this item. Applicable [technical gates](CONTRACTS.md#feasibility-gates) include F1.

## U06

### Onboarding

Requires [U04](workspace.md#u04). Shared interface requirement.

| iOS | Android |
| --- | --- |
| Xcode and Developer folder | SDK and device authorization |

- [ ] Reproduce the acceptance case in `Tests/SimDeckAppTests/OnboardingTests.swift`. Confirm the missing behavior or record existing coverage.
- [ ] Start with Get Started. Explain Screen Recording and Accessibility at first use. Offer app setup, CLI demo, agent installation and separate network setup. Start in `Sources/SimDeck/Support/OnboardingView.swift`.
- [ ] Run `swift test --filter OnboardingTests` and verify the following on supported targets. Skip setup and use available tools. Denial offers recovery. Upgrade prompts only for newly required access.

**Proposed defaults and state** — One entry button, optional setup sessions and no email requirement.

**Implementation contract** — Persist completed steps separately from live permissions. Request access only for the selected action.

- [ ] Add a second regression case. Revoke recording access and restart. Only capture requests repair. CLI discovery still runs.
- [ ] Record [verification evidence](VERIFY.md) for this item. Applicable [technical gates](CONTRACTS.md#feasibility-gates) include F1.

## S01

### Shortcuts

Requires [U02](workspace.md#u02), [U04](workspace.md#u04). Shared interface requirement.

| iOS | Android |
| --- | --- |
| Simulator commands | Emulator commands |

- [ ] Reproduce the acceptance case in `Tests/SimDeckCoreTests/ShortcutsTests.swift`. Confirm the missing behavior or record existing coverage.
- [ ] Record global bindings in General, Simulator, App Actions, Capturing and Comparing. Leave new actions unassigned and preserve existing bindings. Detect conflicts and allow clearing. Start in `Sources/SimDeck/Sections/ShortcutsSection.swift`.
- [ ] Run `swift test --filter ShortcutsTests` and verify the following on supported targets. With another app active, trigger capture on the selected device only. A duplicate binding is rejected and clearing stops dispatch.

**Proposed defaults and state** — Keep existing shortcut defaults and user overrides. Escape cancels recording a binding, Delete clears it.

**Implementation contract** — Register new binding before releasing the old one. Do not intercept ordinary typing.

- [ ] Add a second regression case. Reject a reserved chord without losing previous registration. Relaunch and invoke it exactly once.
- [ ] Record [verification evidence](VERIFY.md) for this item. Applicable [technical gates](CONTRACTS.md#feasibility-gates) include baseline.
