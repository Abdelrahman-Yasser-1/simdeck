# CLI and agent workflows

[Orchestrator](ORCHESTRATOR.md) · [Testing and file conventions](ORCHESTRATOR.md#delivery-checks)

## A01

### Commands

Requires [U04](workspace.md#u04). Report row 1.

| iOS | Android |
| --- | --- |
| Simulator discovery and accessibility adapter | adb and UI hierarchy adapter |

- [ ] Reproduce the acceptance case in `Tests/SimDeckCommandLineTests/CommandsTests.swift`. Confirm the missing behavior or record existing coverage.
- [ ] Preserve simdeckctl. Add install and repair, doctor, focused target, elements in nav/act/debug modes, screen, numbered snapshot, wait, batch and interaction verbs. Register screenshot, video, location, hinge where available, audit and network as providers land. Start in `Sources/SimDeckCommandLine/CLICommands.swift`.
- [ ] Run `swift test --filter CommandsTests` and verify the following on supported targets. Existing help and verbs pass. Batch tap, hold, swipe, scroll, type, rotate, button and biometric fixtures target one device. Timeout stops remaining actions and unsupported verbs explain why.

**Proposed defaults and state** — Keep current CLI defaults. Require an explicit target when focus is ambiguous.

**Implementation contract** — Resolve doctor, focused, elements, screen, snapshot, wait, interact and batch through the same dispatcher. Feature verbs depend on the relevant provider at runtime.

- [ ] Add a second regression case. Two booted devices and no focus return a recovery hint before any action. Wait timeout identifies the failed step.
- [ ] Record [verification evidence](VERIFY.md) for this item. Applicable [technical gates](CONTRACTS.md#feasibility-gates) include F2.

## A02

### Screen Protocol

Requires [A01](automation.md#a01). Report row 2.

| iOS | Android |
| --- | --- |
| Accessibility tree | UI hierarchy |

- [ ] Reproduce the acceptance case in `Tests/SimDeckCommandLineTests/ScreenProtocolTests.swift`. Confirm the missing behavior or record existing coverage.
- [ ] Define versioned SimDeck screen output with hash and escaped ID, role, label, value and state rows. Mask secure fields. Return additions, removals and typed recovery errors. Start in `Sources/SimDeckCommandLine/ScreenProtocol.swift`.
- [ ] Run `swift test --filter ScreenProtocolTests` and verify the following on supported targets. Repeat an unchanged read for identical output. Change one label and verify the delta. Reject a stale hash before dispatch.

**Proposed defaults and state** — Compact output opt-in with version header. Keep full debug mode separate.

**Implementation contract** — Serialize stable ID, role, label, value and states in deterministic traversal order. Escape pipes, backslashes and newlines before comparing snapshots.

- [ ] Add a second regression case. Round-trip a multiline label containing a pipe. A secure value change never appears in output. A stale action does not tap.
- [ ] Record [verification evidence](VERIFY.md) for this item. Applicable [technical gates](CONTRACTS.md#feasibility-gates) include F2.

## A03

### Agent Installer

Requires [A02](automation.md#a02). Report row 3.

| iOS | Android |
| --- | --- |
| Host installation | Host installation |

- [ ] Reproduce the acceptance case in `Tests/SimDeckAppTests/AgentInstallerTests.swift`. Confirm the missing behavior or record existing coverage.
- [ ] Bundle a label-first guide with batching, flows and preview examples. Install into shared, Xcode, Codex, Claude, Cursor or custom folders. Track owned files for repair. Start in `Sources/SimDeck/Sections/AgentInstaller.swift`.
- [ ] Run `swift test --filter AgentInstallerTests` and verify the following on supported targets. Install twice in a temporary directory. Repair a missing owned file and preserve unrelated edits.

**Proposed defaults and state** — Show destination and file changes first. Default to the shared skills directory.

**Implementation contract** — Track a manifest of installed paths and content digests. On externally modified files offer explicit merge or skip.

- [ ] Add a second regression case. Repair a deleted guide beside a customized one. Restore only the missing file and report the conflict.
- [ ] Record [verification evidence](VERIFY.md) for this item. Applicable [technical gates](CONTRACTS.md#feasibility-gates) include F2.

## A04

### Browser Preview

Requires [A02](automation.md#a02). Report row 4.

| iOS | Android |
| --- | --- |
| Simulator frames | Emulator frames |

- [ ] Reproduce the acceptance case in `Tests/SimDeckCoreTests/BrowserPreviewTests.swift`. Confirm the missing behavior or record existing coverage.
- [ ] Serve a token-protected loopback preview targeting 30 fps with bezel, device picker, Home, Lock, tree, pointer and keyboard actions. Attach element or marquee comments to screen hashes and copy approved feedback. Start in `Sources/SimDeckCore/Features/BrowserPreview.swift`.
- [ ] Run `swift test --filter BrowserPreviewTests` and verify the following on supported targets. Missing token fails. Drag and type on device B leave A unchanged. Stale feedback stays attached to its original frame.

**Proposed defaults and state** — Loopback, read-only until control is granted, 30 fps ceiling.

**Implementation contract** — Bind preview to device and frame generation. Coalesce intermediate frames under load. Map marquee to source pixels.

- [ ] Add a second regression case. Change orientation during drag. Reject stale end event. With preview disabled, no listener or share URL appears.
- [ ] Record [verification evidence](VERIFY.md) for this item. Applicable [technical gates](CONTRACTS.md#feasibility-gates) include F2 F4.

## A05

### Navigation Flows

Requires [A04](automation.md#a04). Report row 5.

| iOS | Android |
| --- | --- |
| Appearance, orientation and Dynamic Type | Appearance, rotation and font scale |

- [ ] Reproduce the acceptance case in `Tests/SimDeckCommandLineTests/NavigationFlowsTests.swift`. Confirm the missing behavior or record existing coverage.
- [ ] Save versioned selectors and checkpoints from recent steps. Replay variants, flag drift and confirm rename suggestions. Add linked clean and annotated review cards, comment mode, opt-in publishing and moderation. Start in `Sources/SimDeckCommandLine/NavigationFlows.swift`.
- [ ] Run `swift test --filter NavigationFlowsTests` and verify the following on supported targets. Replay both orientations. Ambiguous renames stop. Private comments stay out of agent exports until approved.

**Proposed defaults and state** — Local named flow, annotated view first. Never persist password values.

**Implementation contract** — Support typed parameters, nested flows with cycle detection, expected screen checkpoints, rename review, clean view, pins, overlays, zoom and demo export. Hosted links expire after 30 inactive days with renewal reminder.

- [ ] Add a second regression case. Reject a recursive flow before dispatch. Replay a renamed control only after confirmation. Expire an inactive review using a fake clock and reject its old URL.
- [ ] Record [verification evidence](VERIFY.md) for this item. Applicable [technical gates](CONTRACTS.md#feasibility-gates) include F2 F7.

## A06

### Remote Control

Requires [A04](automation.md#a04). Report row 6.

| iOS | Android |
| --- | --- |
| Mac hosting Simulator | Mac hosting emulator |

- [ ] Reproduce the acceptance case in `Tests/SimDeckCoreTests/RemoteControlTests.swift`. Confirm the missing behavior or record existing coverage.
- [ ] Add explicit network sharing with paired, encrypted sessions, separate viewing and control grants, expiry and immediate revocation. Start in `Sources/SimDeckCore/Features/RemoteControl.swift`.
- [ ] Run `swift test --filter RemoteControlTests` and verify the following on supported targets. A second Mac can view after pairing. Input fails until granted. Revocation disconnects it and restart returns to loopback.

**Proposed defaults and state** — Network sharing disabled. Offer viewer and controller separately.

**Implementation contract** — Use distinct short-lived grants. Show host indicator, revoke action and a single active input owner. Do not expose a remote shell.

- [ ] Add a second regression case. Viewer attempts input and gets denied. Revoke controller during a pointer gesture and release pressed state.
- [ ] Record [verification evidence](VERIFY.md) for this item. Applicable [technical gates](CONTRACTS.md#feasibility-gates) include F7.
