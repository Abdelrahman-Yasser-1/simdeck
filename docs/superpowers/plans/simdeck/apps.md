# App and simulator actions

[Orchestrator](ORCHESTRATOR.md) · [Testing and file conventions](ORCHESTRATOR.md#delivery-checks)

## P01

### App Profiles

Requires [U04](workspace.md#u04). Report row 21.

| iOS | Android |
| --- | --- |
| Bundle identifier | Package name |

- [ ] Reproduce the acceptance case in `Tests/SimDeckCoreTests/AppProfilesTests.swift`. Confirm the missing behavior or record existing coverage.
- [ ] Scope saved links, pushes and places by platform and app. Import and export versioned, Git-friendly JSON without machine paths or secrets. Start in `Sources/SimDeckCore/Features/AppProfiles.swift`.
- [ ] Run `swift test --filter AppProfilesTests` and verify the following on supported targets. Round-trip two profiles with identical names across platforms. Invalid data leaves both intact.

**Proposed defaults and state** — Local profile per platform and app. Sharing disabled.

**Implementation contract** — Use stable action UUIDs and schemaVersion. Preview added, changed and conflicting records before applying JSON import.

- [ ] Add a second regression case. Import a conflicting UUID from another device twice. No duplicate is created and local changes survive cancellation.
- [ ] Record [verification evidence](VERIFY.md) for this item. Applicable [technical gates](CONTRACTS.md#feasibility-gates) include baseline.

## P02

### Recent Builds

Requires [P01](apps.md#p01), [U02](workspace.md#u02). Report row 22.

| iOS | Android |
| --- | --- |
| Simulator installs | Emulator installs |

- [ ] Reproduce the acceptance case in `Tests/SimDeckCoreTests/RecentBuildsTests.swift`. Confirm the missing behavior or record existing coverage.
- [ ] Show icon, version, device and app picker in panel and menu. Bind action, link, push and location tabs to selection. Start in `Sources/SimDeckCore/Features/RecentBuilds.swift`.
- [ ] Run `swift test --filter RecentBuildsTests` and verify the following on supported targets. Switch between two installs of the same app. Actions reach only the selected device.

**Proposed defaults and state** — Current target first, most recent build first within target.

**Implementation contract** — Deduplicate by platform, device and bundle or package. Refresh icon and version after install. Unavailable apps stay labeled until removed.

- [ ] Add a second regression case. Install a newer build then remove it. No action launches a stale version or an identically named app elsewhere.
- [ ] Record [verification evidence](VERIFY.md) for this item. Applicable [technical gates](CONTRACTS.md#feasibility-gates) include baseline.

## P03

### Quick Actions

Requires [P02](apps.md#p02). Report row 23.

| iOS | Android |
| --- | --- |
| Lifecycle, pasteboard, keychain and project cleanup | Lifecycle and supported clipboard operations |

- [ ] Reproduce the acceptance case in `Tests/SimDeckCoreTests/QuickActionsTests.swift`. Confirm the missing behavior or record existing coverage.
- [ ] Add launch, relaunch, terminate, uninstall, locale and time zone overrides, bidirectional clipboard and scoped cleanup. Name affected app and device for destructive actions. Start in `Sources/SimDeckCore/Features/QuickActions.swift`.
- [ ] Run `swift test --filter QuickActionsTests` and verify the following on supported targets. Cancel uninstall and verify no command. A locale relaunch changes only the selected app. Label device-wide resets.

**Proposed defaults and state** — Current locale and zone. Clipboard transfer is manual and directional.

**Implementation contract** — Preview source and destination for pasteboard, cleanups and lifecycle changes. Resolve project association before offering Derived Data removal.

- [ ] Add a second regression case. Two projects share a display name. Ambiguous cleanup stops. Clipboard cancel leaves both buffers unchanged.
- [ ] Record [verification evidence](VERIFY.md) for this item. Applicable [technical gates](CONTRACTS.md#feasibility-gates) include baseline.

## P04

### Deep Links

Requires [P01](apps.md#p01). Report row 24.

| iOS | Android |
| --- | --- |
| Schemes and universal links | App links and intents |

- [ ] Reproduce the acceptance case in `Tests/SimDeckCoreTests/DeepLinksTests.swift`. Confirm the missing behavior or record existing coverage.
- [ ] Extend saved links with one encoded placeholder and six recent values per profile. Exclude sensitive inputs from history. Start in `Sources/SimDeckCore/Features/DeepLinks.swift`.
- [ ] Run `swift test --filter DeepLinksTests` and verify the following on supported targets. Insert a value containing spaces and ampersands once. A seventh unique value evicts the oldest.

**Proposed defaults and state** — Prompt for a single placeholder when present. Keep six unique nonsensitive entries.

**Implementation contract** — Apply component-aware escaping exactly once. Validate scheme and universal link destination before dispatch.

- [ ] Add a second regression case. A plus, percent, slash and Unicode value survive round-trip. Unresolved or repeated placeholders block Open.
- [ ] Record [verification evidence](VERIFY.md) for this item. Applicable [technical gates](CONTRACTS.md#feasibility-gates) include baseline.

## P05

### Push Payloads

Requires [P01](apps.md#p01). Report row 25.

| iOS | Android |
| --- | --- |
| simctl push and APNs imports | Debug receiver only if available |

- [ ] Reproduce the acceptance case in `Tests/SimDeckCoreTests/PushTests.swift`. Confirm the missing behavior or record existing coverage.
- [ ] Validate saved JSON and dropped payloads against target app before delivery. Distinguish simulated delivery from remote push. Start in `Sources/SimDeckCore/Features/Push.swift`.
- [ ] Run `swift test --filter PushTests` and verify the following on supported targets. Malformed JSON or mismatched bundle sends nothing. A valid fixture reaches the selected app once.

**Proposed defaults and state** — Draft JSON until explicitly sent. Scope target from selected profile.

**Implementation contract** — Parse payload as a JSON object, validate required structure and reconcile target metadata. Allow save, duplicate and import.

- [ ] Add a second regression case. Drop a valid APNs payload for another bundle. Require target correction. Never send to the first booted simulator.
- [ ] Record [verification evidence](VERIFY.md) for this item. Applicable [technical gates](CONTRACTS.md#feasibility-gates) include baseline.

## P06

### Routes

Requires [P01](apps.md#p01). Report row 26.

| iOS | Android |
| --- | --- |
| Coordinates, routes and clear | Coordinates and routes with explicit stop |

- [ ] Reproduce the acceptance case in `Tests/SimDeckCoreTests/LocationRoutesTests.swift`. Confirm the missing behavior or record existing coverage.
- [ ] Support map picks, saved places, scenarios, road-following walks and drives, speed, interval and optional time zone relaunch. Start in `Sources/SimDeckCore/Features/LocationRoutes.swift`.
- [ ] Run `swift test --filter LocationRoutesTests` and verify the following on supported targets. Replay a three-point fixture with a fake clock. Stop cancels pending updates and invalid coordinates are rejected.

**Proposed defaults and state** — Single pin by default. Route mode offers walking, driving and direct paths.

**Implementation contract** — Support coordinates, map waypoints and saved scenarios. Choose time or distance update cadence. Separate stop from clearing location. Offer matching time zone relaunch.

- [ ] Add a second regression case. Run direct route across longitude 180 with distance updates. Step along the short path. Invalid speed or zero interval never starts.
- [ ] Record [verification evidence](VERIFY.md) for this item. Applicable [technical gates](CONTRACTS.md#feasibility-gates) include baseline.

## P07

### Permissions

Requires [P02](apps.md#p02). Report row 27.

| iOS | Android |
| --- | --- |
| Probe service list including notification reset | Runtime permission inventory |

- [ ] Reproduce the acceptance case in `Tests/SimDeckCoreTests/PermissionsTests.swift`. Confirm the missing behavior or record existing coverage.
- [ ] Expose grant, revoke, reset and all with a preview of supported services. Track the report’s 15 categories against actual runtime support. Start in `Sources/SimDeckCore/Features/Permissions.swift`.
- [ ] Run `swift test --filter PermissionsTests` and verify the following on supported targets. A mixed bulk result lists successes and failures separately. Unsupported notification reset sends nothing.

**Proposed defaults and state** — Single service selected. All requires a scope preview.

**Implementation contract** — Inventory calendar, camera, limited and full contacts, foreground and always location, photo read and write, notifications, media, microphone, motion, reminders and Siri. Discover actual services at runtime.

- [ ] Add a second regression case. For one unsupported service, one denied and one successful operation report three distinct outcomes. Never claim a notification reset without checking it.
- [ ] Record [verification evidence](VERIFY.md) for this item. Applicable [technical gates](CONTRACTS.md#feasibility-gates) include baseline.

## P08

### Directories

Requires [P02](apps.md#p02). Report row 28.

| iOS | Android |
| --- | --- |
| Bundle, sandbox, Documents, Library, Caches, groups, defaults and Derived Data | Debuggable app files and cache |

- [ ] Reproduce the acceptance case in `Tests/SimDeckCoreTests/DirectoriesTests.swift`. Confirm the missing behavior or record existing coverage.
- [ ] Resolve allowed roots per app and reveal accessible locations. Explain inaccessible paths. Start in `Sources/SimDeckCore/Features/Directories.swift`.
- [ ] Run `swift test --filter DirectoriesTests` and verify the following on supported targets. A missing group or path escaping its root never opens another container.

**Proposed defaults and state** — Read-only reveal first. Group containers require explicit selection.

**Implementation contract** — Resolve bundle and data directories on every invocation. Canonicalize symlinks and verify target containment. Never cache stale install paths.

- [ ] Add a second regression case. Reinstall between menu opening and Reveal. Reload location and reject a symlink outside allowed roots.
- [ ] Record [verification evidence](VERIFY.md) for this item. Applicable [technical gates](CONTRACTS.md#feasibility-gates) include baseline.

## P09

### Preferences Editor

Requires [P08](apps.md#p08). Report row 29.

| iOS | Android |
| --- | --- |
| Standard and group defaults | Debug shared preferences where supported |

- [ ] Reproduce the acceptance case in `Tests/SimDeckCoreTests/PreferencesEditorTests.swift`. Confirm the missing behavior or record existing coverage.
- [ ] Search and filter by type. Validate typed edits, check for concurrent changes and read back saved values. Start in `Sources/SimDeckCore/Features/PreferencesEditor.swift`.
- [ ] Run `swift test --filter PreferencesEditorTests` and verify the following on supported targets. Round-trip a Boolean and string without conversion. Reject stale edits and preserve unrelated keys.

**Proposed defaults and state** — Standard domain, all types. Edits staged until Apply.

**Implementation contract** — Create, update and delete strings, numbers, booleans, arrays and dictionaries with typed validation. Read back after apply and label changes needing relaunch.

- [ ] Add a second regression case. Edit nested array, then mutate it externally. Detect conflict before save. Reject duplicate keys and retain prior value.
- [ ] Record [verification evidence](VERIFY.md) for this item. Applicable [technical gates](CONTRACTS.md#feasibility-gates) include baseline.

## P10

### Device Actions

Requires [U02](workspace.md#u02). Report row 30.

| iOS | Android |
| --- | --- |
| Shake, appearance, memory warning and shutdown | Motion, appearance and emulator shutdown |

- [ ] Reproduce the acceptance case in `Tests/SimDeckCoreTests/DeviceActionsTests.swift`. Confirm the missing behavior or record existing coverage.
- [ ] Unify panel, menu, Compare and shortcut commands. Preview targets for shutdown of other devices. Retain SMS, battery, signal, snapshots and hardware controls. Start in `Sources/SimDeckCore/Features/DeviceActions.swift`.
- [ ] Run `swift test --filter DeviceActionsTests` and verify the following on supported targets. Shutdown others excludes the selected device. Memory warning on an unsupported target returns an explanation.

**Proposed defaults and state** — Current device only. Shutdown others is separate.

**Implementation contract** — Snapshot exact targets at confirmation. Connect menu, Compare and shortcuts to identical command IDs. Keep non-overlay controls available in expanded windows.

- [ ] Add a second regression case. Boot another simulator during confirmation. The new device is excluded and existing exclusions remain intact.
- [ ] Record [verification evidence](VERIFY.md) for this item. Applicable [technical gates](CONTRACTS.md#feasibility-gates) include baseline.

## P11

### File Drop

Requires [P05](apps.md#p05). Report row 31.

| iOS | Android |
| --- | --- |
| APNs, certificates, media, app bundles and links | Media, APKs and links where supported |

- [ ] Reproduce the acceptance case in `Tests/SimDeckCoreTests/FileDropTests.swift`. Confirm the missing behavior or record existing coverage.
- [ ] Classify dropped items, preview destination, confirm installation and route to the focused device. Report per-item failures. Start in `Sources/SimDeckCore/Features/FileDrop.swift`.
- [ ] Run `swift test --filter FileDropTests` and verify the following on supported targets. Drop mixed valid and invalid items. A focus change requires reconfirmation. No certificate installs silently.

**Proposed defaults and state** — Drop disabled without a supported virtual target.

**Implementation contract** — Give Compare image drop priority over media import. Route files by validated content and extension. Disable simulator imports with USB focus.

- [ ] Add a second regression case. Drop an image on Compare and verify zero device writes. Drop over USB and verify no simulator receives it.
- [ ] Record [verification evidence](VERIFY.md) for this item. Applicable [technical gates](CONTRACTS.md#feasibility-gates) include baseline.
