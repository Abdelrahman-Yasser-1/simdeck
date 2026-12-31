# Physical devices

[Orchestrator](ORCHESTRATOR.md) · [Testing and file conventions](ORCHESTRATOR.md#delivery-checks)

## D01

### Mirroring

Requires [C02](capture.md#c02), [Q01](quality.md#q01). Report row 32.

| iOS | Android |
| --- | --- |
| Paired USB iPhone and iPad | Authorized USB Android device |

- [ ] Reproduce the acceptance case in `Tests/SimDeckAppTests/MirroringTests.swift`. Confirm the missing behavior or record existing coverage.
- [ ] Add discovery and preview with docked controls, physical, point, pixel and fit modes on Command 1–4. Route screenshots, GIF, video, audio and overlays through measured capabilities. Start in `Sources/SimDeck/Sections/Mirroring.swift`.
- [ ] Run `swift test --filter MirroringTests` and verify the following on supported targets. Switch scale with an overlay visible. Disconnect during recording releases the stream and recovers playable output when possible.

**Proposed defaults and state** — USB required for streaming, Fit selected. Nearby devices marked discovered only.

**Implementation contract** — Map Command 1–4 to physical, logical, pixel and fit sizes. Derive transforms from stream metadata. Disable unsupported audio and overlay channels individually.

- [ ] Add a second regression case. Unplug USB while wireless discovery persists. Stream stops, stale frame clears and no background microphone remains.
- [ ] Record [verification evidence](VERIFY.md) for this item. Applicable [technical gates](CONTRACTS.md#feasibility-gates) include F1 F4 F5.

## D02

### Physical Actions

Requires [D01](devices.md#d01), [P03](apps.md#p03), [P04](apps.md#p04), [P06](apps.md#p06). Report row 33.

| iOS | Android |
| --- | --- |
| Probe installed Xcode device support | Probe authorized adb operations |

- [ ] Reproduce the acceptance case in `Tests/SimDeckCoreTests/PhysicalActionsTests.swift`. Confirm the missing behavior or record existing coverage.
- [ ] Expose supported lifecycle, locale, link, location and time zone actions. Keep reset, network, permissions, defaults and push disabled unless verified independently. Start in `Sources/SimDeckCore/Features/PhysicalActions.swift`.
- [ ] Run `swift test --filter PhysicalActionsTests` and verify the following on supported targets. With a simulator also running, open a link on USB only. Disconnect never redirects the command.

**Proposed defaults and state** — No automatic fallback to another target.

**Implementation contract** — Check developer trust and installed tooling separately for lifecycle, links, locale, time zone and route operations. Require each service to advertise support.

- [ ] Add a second regression case. Remove trust during launch. Show pairing recovery. Simulator-only permissions and push stay unavailable.
- [ ] Record [verification evidence](VERIFY.md) for this item. Applicable [technical gates](CONTRACTS.md#feasibility-gates) include F5.
