# SimDeck implementation orchestrator

Use this index to choose work, then open the linked checklist. All 51 items are planned. The 44 numbered feature rows follow the report’s original order. S01 covers shortcuts and U01–U06 cover shared UI. The report’s capture editor, monitor and audit designs live with C06, N01 and Q07.

## Blueprint

Start with [evidence and version boundaries](RESEARCH.md), then [interaction design](DESIGN.md) and [engineering contracts](CONTRACTS.md). Each workstream specifies a primary acceptance scenario and an additional regression scenario per task. The [verification procedure](VERIFY.md) defines release gates. Track measured results in the [evidence ledger](evidence.csv). All reference observations and platform runs begin unverified.

## Execution protocol

1. Select an unchecked item whose dependencies have passed or whose shared contract can be tested with fixtures. Fixture-only progress does not release dependent live behavior.
2. Run the technical probes listed in that item before integrating a platform. Record unavailable capabilities and continue independent tasks. A blocked provider must never appear active in a menu, CLI or status badge.
3. Follow the task checklist and verify both cases. Record revision, environment, evidence location and deviations in the ledger. A task is complete only when its applicable checks have evidence. Keep unresolved parity differences visible even when a SimDeck implementation passes.
4. After each batch run the release checks. When changing a shared interface rerun every downstream consumer, including integrations below. Use the checker after editing any dependencies.

| Integration | Required before end-to-end sign-off |
| --- | --- |
| U02 menu and S01 shortcuts | Revisit after every registered action. Test hidden-panel use. |
| A01 CLI extensions | C01–C04 for media, P06 for routes, Q07 for audits, N03 for network controls. Check unavailable replies before each provider ships. |
| A03 guide and onboarding | A04 and A05 before publishing preview and replay examples. |
| N01 inspector | N02 for live sessions, N04 for insights and N05 for exports. Keep import independently releasable. |
| C05 thumbnail | C06 for editing and C07 for store output. |
| D01 USB media | C06 and C07 for postprocessing, D02 for device actions. |
| U03 history | N04 and B01 for populated dashboards. B02 is optional. |

## Checkout baseline

Verified the source layout at `b1f35a0` on main (0.1.2). Run commands from the repository containing Package.swift. Use [the project architecture](../../../ARCHITECTURE.md) for implementation conventions. Keep the original research outside this repository.

| Tasks | Existing behavior to preserve | Integration point |
| --- | --- | --- |
| U01–U06 | Independent device tab selections, shared main and menu selection, Capture, App, Device, Design and Hardware groups | Extend FeatureSections.swift and DeviceWindowView.swift. Migrate saved tab identifiers and keep all existing actions reachable. |
| S01 | Screenshot, recording and last link hotkeys | Extend ShortcutsAction, ShortcutsManager and ShortcutsRunner. Check existing binding migration before adding actions. |
| N01–N03 | Android emulator network speed and offline settings | Preserve NetworkSection and NetworkProfile. Add inspection as a separate section. Register it in FeatureSections.swift. Start with NetworkSessionTests from the import walkthrough. |
| C01–C02 | Framed screenshots, MP4 recording and GIF export | Reuse FramedScreenshotRenderer, RecordingCapable and RecordingGIFExporter. Test Android’s existing 180-second recording limit. |
| A01 | CLI parsing, dispatch and output | Extend CLICommand, CLICommands, CLIActions and CLIOutput. Re-run CLICommandParsingTests and CLIRunTests. |
| Q01–Q05 | Overlay, grid, ruler, text size, bold text and contrast | Reuse DesignOverlayWindow, DesignGridWindow and AccessibilitySetting. Keep platform-specific availability reasons. |
| P04–P07 | Saved links, push, route import and playback, permissions | Extend existing core features and corresponding sections. Preserve cancel behavior and existing saved data. |

Baseline on 2027-01-01 at `b1f35a0` passed both product builds, CLI help, 440 core tests and 80 CLI tests. The separate RenderScreenshotsTests run produced 50 PNGs under `.build/baseline-images`. The renderer logged a macOS service connection warning. The test checks file size, not visual parity. Reproduce with `SIMDECK_RENDER_DIR="$PWD/.build/baseline-images" swift test --filter RenderScreenshotsTests` after creating that directory.

## Start here

1. Verify the checkout against upstream main. The initial review used the remote README, manifest and architecture guide. Preserve local planning files and keep the supplied research folder untracked. Run the [baseline checks](../2027-01-01-simdeck.md#baseline-and-design). Record the revision and any pre-existing failures.
2. Start with U01, then N01 using the [import walkthrough](../2027-01-01-simdeck.md#first-milestone--inspect-an-imported-network-session). Deliver a usable local inspector before live collection. U04 can follow U01 to unblock CLI work.
3. Follow the dependency links in each file. The table groups related work, not release order. Prioritize live inspection, automation, audits, editing and USB mirroring once prerequisites pass. Treat later integrations as incremental additions to working controls.
4. Mark each checkbox in its feature file only after its check passes. Record revision, command, result and platform evidence under the item. If blocked, record the missing capability and continue with another ready item. Reopen affected checks when shared contracts change.

## Docking scope

The user verified docking beside iOS Simulator and standalone Android emulator windows. [Embedded Android Studio support](ANDROID-STUDIO.md) is deferred to a later milestone. Keep it outside the U01 acceptance criteria.

## Workstreams

| Plan | Items | First task |
| --- | ---: | --- |
| [Workspace and shortcuts](workspace.md) | 7 | [U01](workspace.md#u01) |
| [Network inspection](network.md) | 5 | [N01](network.md#n01) |
| [CLI and agent workflows](automation.md) | 6 | [A01](automation.md#a01) |
| [Design and accessibility](quality.md) | 7 | [Q01](quality.md#q01) |
| [Capture and editing](capture.md) | 9 | [C01](capture.md#c01) |
| [App and simulator actions](apps.md) | 11 | [P01](apps.md#p01) |
| [Physical devices](devices.md) | 2 | [D01](devices.md#d01) |
| [Build insights and tracing](performance.md) | 4 | [B01](performance.md#b01) |

## Delivery checks

Paths suggest ownership. Extend matching existing files first. Keep device capabilities and parsing in Foundation-only SimDeckCore, argument handling in SimDeckCommandLine and UI in SimDeck. Use DeviceHub for dispatch and FakeCommandRunner for exact argument tests. Validate app identifiers and quote Android shell values. Keep target selection immutable during operations.

For each item, verify the filtered suite runs at least one test and passes. Use fixtures for state changes and real devices for timing, permissions, frame delivery and visual behavior. Record unsupported cases with an UnavailableNote and reason. Platform columns describe proposed scope, not confirmed API support. Require a feasibility test before promising runtime-dependent behavior.

Before release run `swift test`, `swift build --product SimDeck` and `swift build --product simdeckctl`. Check keyboard navigation, light and dark appearance, two simultaneous targets, permission denial, disconnect and redacted exports. Retain existing Android controls and CLI compatibility.

Keep core use local and free. Hosted reviews and team analytics require separate deployment and privacy decisions. Pricing, advertising, account quotas, licensing and payment screens are outside this engineering plan.

## Dependency batches

Each batch depends only on earlier batches. These are possible starting points, not a requirement to finish unrelated work first.

- [U01](workspace.md#u01)
- [U02](workspace.md#u02), [U03](workspace.md#u03), [U04](workspace.md#u04), [U05](workspace.md#u05), [N01](network.md#n01), [Q01](quality.md#q01), [Q04](quality.md#q04), [Q05](quality.md#q05), [C01](capture.md#c01), [B04](performance.md#b04)
- [U06](workspace.md#u06), [S01](workspace.md#s01), [N02](network.md#n02), [N04](network.md#n04), [N05](network.md#n05), [A01](automation.md#a01), [Q02](quality.md#q02), [Q03](quality.md#q03), [C02](capture.md#c02), [C05](capture.md#c05), [C08](capture.md#c08), [P01](apps.md#p01), [P10](apps.md#p10), [B01](performance.md#b01)
- [N03](network.md#n03), [A02](automation.md#a02), [C03](capture.md#c03), [C04](capture.md#c04), [C09](capture.md#c09), [P02](apps.md#p02), [P04](apps.md#p04), [P05](apps.md#p05), [P06](apps.md#p06), [D01](devices.md#d01), [B02](performance.md#b02)
- [A03](automation.md#a03), [A04](automation.md#a04), [Q06](quality.md#q06), [C06](capture.md#c06), [P03](apps.md#p03), [P07](apps.md#p07), [P08](apps.md#p08), [P11](apps.md#p11)
- [A05](automation.md#a05), [A06](automation.md#a06), [Q07](quality.md#q07), [C07](capture.md#c07), [P09](apps.md#p09), [D02](devices.md#d02), [B03](performance.md#b03)
