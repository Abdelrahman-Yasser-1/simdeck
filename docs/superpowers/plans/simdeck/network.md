# Network inspection

[Orchestrator](ORCHESTRATOR.md) · [Testing and file conventions](ORCHESTRATOR.md#delivery-checks)

## N01

### Network Monitor

Requires [U01](workspace.md#u01). Report row 16.

| iOS | Android |
| --- | --- |
| Imported sessions then URLSession | Imported sessions then OkHttp |

- [x] Reproduce the acceptance case in `Tests/SimDeckAppTests/NetworkInspectorTests.swift`. Confirm the missing behavior or record existing coverage.
- [x] Start with the linked import plan. Add latest requests, speed, clear and connection status. Build searchable Network, Logs and All views with sizes and timestamps. Show summary, request, response, headers, metrics and sanitized cURL from explicitly safe fields only. Start in `Sources/SimDeck/Sections/NetworkMonitorSection.swift`.
- [ ] Run `swift test --filter NetworkInspectorTests` and verify the following on supported targets. Five events show three panel rows. Filter one 503 and switch apps. No previous rows remain. Unavailable details are labeled.

**Proposed defaults and state** — Newest first, Network selected, sensitive details disabled.

**Implementation contract** — Join log and network events by session and timestamp. Pending has no status. Bound memory to 1000 rows per session.

- [x] Add a second regression case. Deliver completion twice, then late after Clear. One update before Clear and zero rows afterward.
- [x] Record [verification evidence](VERIFY.md) for this item. Applicable [technical gates](CONTRACTS.md#feasibility-gates) include baseline.

Fixture verification on `87130eb` plus working changes, macOS 27.2.1 / Swift 6.4:
`swift test --filter 'NetworkSessionTests|NetworkInspectorTests'` covers the import contract,
target isolation, pasteboard output and duplicate/late completions. `RenderScreenshotsTests`
with `SIMDECK_RENDER_DIR` set renders five requests, three compact rows and missing
details in the workspace. Interactive target switching during file selection and
reference comparisons remain unverified. See [the ledger](evidence.csv).

## N02

### Debug Connection

Requires [N01](network.md#n01). Report row 17.

| iOS | Android |
| --- | --- |
| Opt-in URLSession debug adapter | Opt-in OkHttp debug adapter |

**iOS Connect v1:** The optional [Debug package](../../../../SimDeckConnect/Package.swift)
uses a five-minute, one-use scheme value, a loopback listener and explicit
app/device/PID checks. Test on `87130eb` plus working changes, Xcode 27, iOS
26.3 Simulator: a disposable app using shared URLSession received GET 503 and
POST 201. SimDeck verified both statuses, sanitized JSON, headers, route search
and clipboard exclusion. After Clear, the old code produced no rows; a fresh
pair received two responses. Quitting the app disconnected the receiver.
Release Simulator and physical-device Debug objects contained no adapter code.
No Android paired adapter or automatic discovery yet.

**Fallback diagnostics:** Summaries on iOS and Start Live on Android bind to
the selected running debug process. The iOS Simulator supplies CFNetwork timing,
status and size, not method or host. Android requires OkHttp response logs or a
non-suspending Android Studio logpoint. See [setup](../../../../README.md#network-monitor).
An iOS 26.3 Simulator check received a live response during manual refresh and
confirmed stream cleanup on Stop. Android 17 opened the stream and detected the
app stopping; actual response delivery remains unverified. `DebugConnectionTests`
covers redaction, exact PID selection, Android debug gating and restart detection.

- [ ] Reproduce the acceptance case in `Tests/SimDeckCoreTests/DebugConnectionTests.swift`. Confirm the missing behavior or record existing coverage.
- [ ] Prototype local discovery, explicit pairing, per-app session binding, disconnect and uninstall. Feed only sanitized debug events into the monitor. Keep release apps and global debugger settings untouched. Start in `Sources/SimDeckCore/Features/DebugConnection.swift`.
- [ ] Run `swift test --filter DebugConnectionTests` and verify the following on supported targets. Sample apps emit success and failure. Unpaired and release builds emit nothing. Disconnect clears live status.

**Proposed defaults and state** — Disconnected until explicit setup. Provide Test Connection and Remove.

**Implementation contract** — Pair the sample debug app with an expiring code. Reject wrong app IDs and unsupported event versions. Expose adapter version.

- [x] Add a second regression case. Restart receiver with old pairing revoked. Old producer cannot post. New pairing sends one sample.
- [x] Record [verification evidence](VERIFY.md) for this item. Applicable [technical gates](CONTRACTS.md#feasibility-gates) include F3.

## N03

### Traffic Profiles

Requires [N02](network.md#n02). Report row 18.

| iOS | Android |
| --- | --- |
| Probe app-only shaping | Distinguish existing emulator-wide speed from app-only adapter |

- [ ] Reproduce the acceptance case in `Tests/SimDeckCoreTests/NetworkTests.swift`. Confirm the missing behavior or record existing coverage.
- [ ] Offer Edge, 3G, loss, offline and restore with scope labels, panel controls and CLI. Disable unavailable per-app choices. Start in `Sources/SimDeckCore/Features/Network.swift`.
- [ ] Run `swift test --filter NetworkTests` and verify the following on supported targets. In app-only mode the selected fixture fails offline while a second app and host stay online. Stop restores prior behavior.

**Proposed defaults and state** — Original speed until changed. Label scope before applying.

**Implementation contract** — Persist original profile for restoration. Isolate throttling inside the debug transport when possible. Track each request direction.

- [ ] Add a second regression case. Cancel during a delayed upload and restore. A second app and host show no latency change for app-only mode.
- [ ] Record [verification evidence](VERIFY.md) for this item. Applicable [technical gates](CONTRACTS.md#feasibility-gates) include F3.

## N04

### Network Insights

Requires [N01](network.md#n01), [U03](workspace.md#u03). Report row 19.

| iOS | Android |
| --- | --- |
| Local events | Local events |

- [ ] Reproduce the acceptance case in `Tests/SimDeckCoreTests/NetworkInsightsTests.swift`. Confirm the missing behavior or record existing coverage.
- [ ] Group by app, time and sanitized endpoint identifier. Show failures, repeated calls, cache candidates, slow and frequent endpoints in category, results and detail columns. Add refresh, search, export and delete. Start in `Sources/SimDeckCore/Features/NetworkInsights.swift`.
- [ ] Run `swift test --filter NetworkInsightsTests` and verify the following on supported targets. Three matching events and one outside the window count as three. Missing endpoint identifiers never imply duplicates.

**Proposed defaults and state** — Last 24 hours, current app, local history opt-in.

**Implementation contract** — Group by method and safe operation key. Proposed duplicate window 5 s, slow threshold 1 s, failure means transport error or HTTP 400+. Show cache hints only with cache metadata.

- [ ] Add a second regression case. Calls at 0, 5 and 5.001 s form two windows anchored to the first. Delete one range and recalculate counts.
- [ ] Record [verification evidence](VERIFY.md) for this item. Applicable [technical gates](CONTRACTS.md#feasibility-gates) include baseline.

## N05

### Network Export

Requires [N01](network.md#n01). Report row 20.

| iOS | Android |
| --- | --- |
| Shared formatter | Shared formatter |

- [ ] Reproduce the acceptance case in `Tests/SimDeckCoreTests/NetworkExportTests.swift`. Confirm the missing behavior or record existing coverage.
- [ ] Offer one-request summary, redacted export with optional schema and prompts for duplicate calls, performance and failures. Preview before copying. Start in `Sources/SimDeckCore/Features/NetworkExport.swift`.
- [ ] Run `swift test --filter NetworkExportTests` and verify the following on supported targets. Seed headers, query and JSON with secrets. None appear in clipboard, logs, exports or prompts.

**Proposed defaults and state** — Summary selected, schema excluded. Offer duplicate, latency and failure prompts.

**Implementation contract** — Construct schema from approved field names and types without values. Strip cookies, credentials and URL arguments from previews and clipboard.

- [ ] Add a second regression case. Nested secret fields and a malformed body yield no raw fallback. Empty selection disables Copy.
- [ ] Record [verification evidence](VERIFY.md) for this item. Applicable [technical gates](CONTRACTS.md#feasibility-gates) include baseline.
