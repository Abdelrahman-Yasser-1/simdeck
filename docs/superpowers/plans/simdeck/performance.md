# Build insights and tracing

[Orchestrator](ORCHESTRATOR.md) · [Testing and file conventions](ORCHESTRATOR.md#delivery-checks)

## B01

### Build History

Requires [U03](workspace.md#u03). Report row 41.

| iOS | Android |
| --- | --- |
| Local Xcode Derived Data | Optional Gradle import as separate extension |

- [ ] Reproduce the acceptance case in `Tests/SimDeckCoreTests/BuildHistoryTests.swift`. Confirm the missing behavior or record existing coverage.
- [ ] Index builds without project scripts. Split clean and incremental by scheme. Compute totals, nearest-rank p75/p95, seven-day averages, prior-period trends and twelve-month activity. Start in `Sources/SimDeckCore/Features/BuildHistory.swift`.
- [ ] Run `swift test --filter BuildHistoryTests` and verify the following on supported targets. Durations 1 through 20 give 15 and 19. Reimport adds no duplicates. Denied access offers setup.

**Proposed defaults and state** — Local index, current scheme and seven days initially.

**Implementation contract** — Read immutable log snapshots incrementally. Group by build UUID and scheme. Separate clean, incremental and unknown. Keep unavailable custom roots for later reconnect.

- [ ] Add a second regression case. Unmount and remount a log directory containing duplicate records. Totals remain stable and missing duration never becomes zero.
- [ ] Record [verification evidence](VERIFY.md) for this item. Applicable [technical gates](CONTRACTS.md#feasibility-gates) include F6.

## B02

### Team Insights

Requires [B01](performance.md#b01). Report row 42.

| iOS | Android |
| --- | --- |
| Opt-in Xcode aggregates | Only after Android import |

- [ ] Reproduce the acceptance case in `Tests/SimDeckCoreTests/TeamInsightsTests.swift`. Confirm the missing behavior or record existing coverage.
- [ ] Design an optional team dashboard by project, scheme, toolchain, OS and machine class. Sync hourly only after consent. Support local-only mode and team isolation. Start in `Sources/SimDeckCore/Features/TeamInsights.swift`.
- [ ] Run `swift test --filter TeamInsightsTests` and verify the following on supported targets. Local-only mode emits zero requests. Separate team fixtures cannot see each other’s projects.

**Proposed defaults and state** — Sync off. Team administrators can enforce local-only.

**Implementation contract** — Use tenant-scoped project IDs and minimal aggregates. Compute percentiles from merged distributions or authorized samples, never average percentiles. Include last sync and errors.

- [ ] Add a second regression case. Unequal sample sizes yield the pooled percentile. Disable sync during retry and verify pending transfers stop.
- [ ] Record [verification evidence](VERIFY.md) for this item. Applicable [technical gates](CONTRACTS.md#feasibility-gates) include F6 F7.

## B03

### Build Advisor

Requires [B01](performance.md#b01), [A03](automation.md#a03). Report row 43.

| iOS | Android |
| --- | --- |
| Xcode timings | Only with supported timing data |

- [ ] Reproduce the acceptance case in `Tests/SimDeckCoreTests/BuildAdvisorTests.swift`. Confirm the missing behavior or record existing coverage.
- [ ] Bundle a guide to benchmark repeat builds, rank compile hotspots and recommend changes with before and after measurements. Start in `Sources/SimDeckCore/Features/BuildAdvisor.swift`.
- [ ] Run `swift test --filter BuildAdvisorTests` and verify the following on supported targets. A fixed benchmark ranks the longest phase first. Missing samples produce no speedup claim.

**Proposed defaults and state** — Read-only recommendation session. Ask before changing project settings.

**Implementation contract** — Record scheme, configuration, toolchain, hardware and cache state. Compare at least three matching runs per variant and separate warm from cold.

- [ ] Add a second regression case. Mix warm and cold samples. Reject the mixed comparison. Surface variance instead of claiming a noisy improvement.
- [ ] Record [verification evidence](VERIFY.md) for this item. Applicable [technical gates](CONTRACTS.md#feasibility-gates) include F6.

## B04

### Trace

Requires [U01](workspace.md#u01). Report row 44.

| iOS | Android |
| --- | --- |
| Instruments Release trace | Probe Perfetto equivalent |

- [ ] Reproduce the acceptance case in `Tests/SimDeckCoreTests/TraceTests.swift`. Confirm the missing behavior or record existing coverage.
- [ ] Expose Trace only with a compatible recorder. Record one interaction, open the native trace and rank hangs, dropped frames and slow UI updates where supported. Start in `Sources/SimDeckCore/Features/Trace.swift`.
- [ ] Run `swift test --filter TraceTests` and verify the following on supported targets. A known stall appears in the captured interval. Cancellation releases the recorder and absent tooling offers setup.

**Proposed defaults and state** — Release build selected, explicit Start and Stop.

**Implementation contract** — Check recorder and symbol availability. Save trace URI, target, duration and diagnostics. Group hangs, frame misses, UI updates, CPU, concurrency waits and signposts.

- [ ] Add a second regression case. Interrupt before symbolication. Preserve the native trace and label missing analysis. Do not assign unresolved samples to a specific function.
- [ ] Record [verification evidence](VERIFY.md) for this item. Applicable [technical gates](CONTRACTS.md#feasibility-gates) include F6.
