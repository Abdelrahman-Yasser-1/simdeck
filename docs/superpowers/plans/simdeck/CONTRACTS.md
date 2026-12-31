# SimDeck engineering contracts

[Orchestrator](ORCHESTRATOR.md) · Proposed interfaces pending checkout inventory

## Ownership

Use existing DeviceHub for selection and presentation. Keep Foundation models and capability checks in SimDeckCore. SwiftUI, AppKit, AVFoundation and screen capture stay in macOS targets. SimDeckCommandLine parses arguments and formats results. SimDeckCtl stays a thin executable. Have the GUI and CLI consume the same domain operations. For GUI-only capabilities use a versioned local helper with authenticated same-user access. Direct simctl and adb verbs must still work without the GUI.

| Proposed file under Sources | Contract | Failure behavior |
| --- | --- | --- |
| SimDeckCore/TargetContext.swift | Immutable TargetContext holds platform, virtual or USB kind, deviceID, optional appID and connection generation. Validate identifiers before command construction. | On generation change discard late results. App-only operations require appID. |
| SimDeckCore/Capability.swift | capability(feature, target) returns ready, needsSetup(reason), denied(reason) or unavailable(reason). Cache per OS, toolchain, device and permission generation. | Invalidate on reconnect, permission and toolchain changes. Show UnavailableNote and corresponding CLI recovery. |
| SimDeckCore/ActionRequest.swift | execute(request, target) async throws returns result with requestID, target and sanitized payload. Serialize writes per target. Read-only discovery can overlap. | Use CommandRunner argument arrays and AndroidShell.quote. On timeout cancel owned work, reconcile state and never retry destructive writes automatically. |
| SimDeck/Support/CommandRegistry.swift | descriptors supply ID, title, symbol, availability, target scope and handler to panel, menu and shortcuts. | Never resolve a new target between preview and dispatch. |
| SimDeckCore/Storage/DocumentStore.swift | Versioned Codable envelopes for profiles, sessions, flows and edit recipes. Validate before atomic replacement. | Unknown major opens read-only or rejects with version message. Keep previous valid file on parse, migration or disk failure. |
| SimDeck/Support/SessionCoordinator.swift | start, stop and cancel own connection, capture and observation tasks per target. Idle → preparing → active → stopping → complete or failed. | Stop is idempotent. On detach release callbacks and file handles, restore temporary overrides and expose recoverable draft. |

## Data boundaries

- Store UI preferences in UserDefaults, local documents under Application Support/SimDeck and disposable render intermediates under Caches. Store pairing credentials in Keychain. Never include credentials in Git profiles, flow parameters, logs or test snapshots.
- Use UUID event identifiers, UTC timestamps and monotonic durations. Record geometry as source pixels, display scale, rotation, visible content rectangle and frame sequence. Normalize input to the content rectangle after removing bezel and letterbox. Reject out-of-bounds and stale frame actions. Apply one inverse transform for pointer input and the forward transform for all overlays.
- Network import v1 follows the initial outline. Live events add sessionID, sequence, optional operation label, byte counts and timings. Use explicit safe-field allowlists. Imported summaries cannot recreate request details. Keep live detail off by default and memory-only when enabled. Never turn captured text into executed shell commands.
- Save raw capture URL, dimensions, timescale and source hash separately from the recipe containing crop, frame, backgrounds, touches and trim range. Render stills and video with the same transform. Export to a temporary sibling and publish only after media validation. Preserve source on cancellation.
- Accessibility nodes carry role, label, nonsecure value, states, bounds, parent, children and source order. Mark unavailable values explicitly. Flow checkpoints use stable selectors and expected roles, never a coordinate alone. Screen IDs expire with the snapshot.
- Local review is the default. Require explicit sharing, time-limited grants and per-session revocation. Separate view, comment and control. Display the active target before accepting input. Disable remote control when trust state changes. Hosted pages and team sync require separate data-flow and retention review.

## Feasibility gates

Before building each adapter, save the exact host, runtime, tool version, sample app, permissions, result and fallback in the evidence ledger. Probe only supported configurations. Do not claim an untested API.

| Gate | Probe | Passing result and fallback |
| --- | --- | --- |
| F1 | Observe two Simulator windows, Device Hub and an emulator while moving and rotating | Correct device-to-window mapping at both scales. Otherwise manual pin with overlays unavailable. |
| F2 | Read a sample accessibility tree and dispatch one labeled action per platform | Correct target and bounds, secure data absent. Otherwise expose read-only or screenshot-only availability. |
| F3 | Compare debug and release builds for network and camera integrations | Only opted-in debug instance connects. If unavailable retain import and camera-off paths. Validate app-only shaping separately. |
| F4 | Measure 30 and 120 fps moving fixtures, audio drift and interrupted capture | Publish measured rate and supported channels. Never duplicate frames to claim higher performance. |
| F5 | Pair physical device, mirror, disconnect and reconnect while an emulator remains active | Session invalidates without rerouting. Probe each lifecycle and location command independently. |
| F6 | Parse two build log versions and record one supported trace | Match known durations and symbols. Unknown records stay unclassified and raw trace remains openable. |
| F7 | Pair two Macs and expire access while a review is open | Revocation stops input and frame delivery. Otherwise keep loopback only. |
