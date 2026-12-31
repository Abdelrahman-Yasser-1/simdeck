# Verification and release procedure

[Orchestrator](ORCHESTRATOR.md) · [Evidence ledger](evidence.csv) · [Technical gates](CONTRACTS.md#feasibility-gates)

## Per-item procedure

1. Read the linked report row, version notes, dependencies and two scenarios. Seed an isolated sample app on two targets, one with an identical app name and a different ID. Use synthetic traffic, images, accounts and build logs. Record exact host OS, display scale, toolchain, target OS, app version and commit.
2. Run the same steps on the reference where supported. Record preconditions, initial values, gestures, output, intermediate states, cancellation, timing and side effects. Save sanitized captures privately. If unavailable mark unobserved. Android uses independent expected outcomes.
3. Add the failing case in the named suite. Ensure failure reflects the expected behavior. Implement the smallest change, run the focused test and confirm a nonzero test count. Test both success and edge scenario. Repeat across relevant surfaces and unsupported capabilities.
4. Capture SimDeck with the same geometry, language, appearance, data and scale. Compare command results, exported media and persistent state before judging appearance. Diff only matching content regions. Exclude live clocks, system chrome and distinct brand assets. Masking must never hide a functional control.
5. Record pass, fail, blocked or unobserved separately per platform. Preserve failure evidence, fix, then rerun affected dependencies and consumers. A missing reference, skipped test or unavailable device is never a parity pass. Put extra runs in a separate dated evidence file linked from the ledger.

## Reproducible fixtures

| Fixture | Setup | Check |
| --- | --- | --- |
| Window | Two displays or simulated bounds at 1× and 2×, 320 and 430 pt content widths, portrait and landscape, light and dark | No clipped controls or inaccessible focus. Overlay anchors within 1 logical point. Compare SimDeck against approved SimDeck snapshots with a proposed 1 percent changed-pixel review threshold. |
| Input | Duplicate labels, empty screen, secure field, rotated view and stale tree | One action per request. Stale state produces no action. No secret appears in outputs. |
| Media | Moving numbered frames for 10 s with a one-second audio tick, two pointers and rotation at 5 s | Inspect dimensions, frame timing, codec and tracks. Proposed drift limit 50 ms and trim error one frame. Record actual distinct fps. |
| Requests | Success, delayed 503, duplicate completion, canceled upload, missing body, private fields and over-limit file | Verify row counts, scoped clear, filters, clipboard redaction and atomic rejection. |
| Storage | Full disk, interrupted writes, invalid schema, externally edited profile and app reinstall | Prior state survives. Retry remains possible and no write crosses a target boundary. |
| Build | Two schemes, durations 1–20 s, duplicate log, corrupt log and removable volume | Verify nearest-rank 15 and 19, denominator, grouping and no duplicates after reconnect. |
| Sharing | Host plus second Mac, viewer and controller, expired link and two teams | No input by viewer. Revocation ends streaming. No cross-team data. Local-only mode sends nothing. |

## Audit catalog

Implement each rule with a positive and negative fixture plus one skipped example for missing evidence. Split rule identifiers by condition. Keep heuristics reviewable.

| Family | Conditions | Controls against false positives |
| --- | --- | --- |
| Naming | Missing interactive name, unnamed exposed image, asset-like name, uninformative name | Ignore decorative hidden images. Do not expose secure values. |
| Wording | Sentence punctuation, unusual case, over six words or 50 characters, repeated words or neighbor text, likely decoration, repeated role, identical announcements | Flag as suggestions. Test locale-specific case, native controls, static text, acronyms and headings. |
| State | Adjustable control without value, missing selected state | Test sliders, steppers, tabs and segmented controls with a known selected item. |
| Geometry | Small target, overlapping targets, unreachable offscreen content | iOS 44 pt threshold and severe below 28 pt. Test 27, 28, 43 and 44 squares. Android proposal 48 dp. Ignore legitimate scroll content. |
| Structure | Hidden actionable child, fragmented group, missing screen heading, likely title missing heading trait | Compare combined rows with independently actionable children. Use reading order for spoken findings only. |
| Contrast | Low foreground versus background contrast | Sample rendered content only when measurable. Mark gradients and uncertain backgrounds inconclusive. |

Proposed score is rounded 100 times passed evaluated rules divided by evaluated rules. An unevaluated rule does not enter the denominator. Show counts alongside the score. Keep exact reference weights open until measured.

## Release gates

- [ ] Run the document checker with `python3 check_plans.py` from this directory. Resolve every missing case, link and dependency.
- [ ] From the verified checkout run `swift test`, `swift build --product SimDeck`, `swift build --product simdeckctl` and `swift run simdeckctl --help`. Attach summaries, including test counts. Test macOS 14/15 fallback and macOS 26 styling on appropriate hosts.
- [ ] Run the two-device regression including Android SMS, battery, signal, hardware buttons and snapshots. Exercise denied permissions, launch without GUI, minimized recording and detached USB.
- [ ] Review evidence per task. Report measured matches, intentional differences, defects and unobserved cells separately. Re-run after toolchain or OS changes. Never calculate parity from checklist completion alone.
