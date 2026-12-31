# Design and accessibility

[Orchestrator](ORCHESTRATOR.md) · [Testing and file conventions](ORCHESTRATOR.md#delivery-checks)

## Q01

### Comparison

Requires [U01](workspace.md#u01). Report row 34.

| iOS | Android |
| --- | --- |
| Simulator overlay | Emulator overlay |

- [ ] Reproduce the acceptance case in `Tests/SimDeckAppTests/ComparisonTests.swift`. Confirm the missing behavior or record existing coverage.
- [ ] Drop, paste or select images. Add image list, opacity and split handle, alignment, zoom and X/Y offsets. Start in `Sources/SimDeck/Sections/DesignOverlaySection.swift`.
- [ ] Run `swift test --filter ComparisonTests` and verify the following on supported targets. Align a marked corner at two display scales. Resizing preserves the anchor and split position.

**Proposed defaults and state** — Overlay at 50 percent, centered, fit, offsets zero. Persist recipe per image.

**Implementation contract** — Map source design to content rectangle. Split handle changes clipping only. Reset restores fit without deleting images.

- [ ] Add a second regression case. Drag split from 0 to 100 percent. Device bounds and source crop do not move. Paste invalid input and retain prior image.
- [ ] Record [verification evidence](VERIFY.md) for this item. Applicable [technical gates](CONTRACTS.md#feasibility-gates) include F1 F2.

## Q02

### Rulers

Requires [Q01](quality.md#q01). Report row 35.

| iOS | Android |
| --- | --- |
| Screen points | Density-aware coordinates |

- [ ] Reproduce the acceptance case in `Tests/SimDeckAppTests/RulersTests.swift`. Confirm the missing behavior or record existing coverage.
- [ ] Extend grid spacing and colors, click rulers and Shift distance readout. Start in `Sources/SimDeck/Sections/GridRulerSection.swift`.
- [ ] Run `swift test --filter RulersTests` and verify the following on supported targets. Markers 40 logical units apart read 40 before and after zoom.

**Proposed defaults and state** — Grid hidden, 8 pt spacing, rulers hidden.

**Implementation contract** — Store horizontal and vertical lines in content units. Shift shows distances to neighbors and edges. Drag outside or use context menu to delete.

- [ ] Add a second regression case. At 2× set lines at 8 and 24. Show 16 logical units. Delete one and verify edge measurement.
- [ ] Record [verification evidence](VERIFY.md) for this item. Applicable [technical gates](CONTRACTS.md#feasibility-gates) include F1 F2.

## Q03

### Magnifier

Requires [Q01](quality.md#q01). Report row 36.

| iOS | Android |
| --- | --- |
| SwiftUI, UIKit and AppKit output | Add Android hex output |

- [ ] Reproduce the acceptance case in `Tests/SimDeckAppTests/MagnifierTests.swift`. Confirm the missing behavior or record existing coverage.
- [ ] Add a loupe that can sample beyond the device with permission and copy color in the selected format. Start in `Sources/SimDeck/Sections/Magnifier.swift`.
- [ ] Run `swift test --filter MagnifierTests` and verify the following on supported targets. A known red swatch exports #FF0000. Denied access stops sampling.

**Proposed defaults and state** — Sample under pointer at 4×. Default to platform code format.

**Implementation contract** — Convert to sRGB before formatting. Pause when outside allowed capture region. Escape restores cursor.

- [ ] Add a second regression case. Sample semitransparent red in all formats. Alpha persists and denial never copies last successful sample.
- [ ] Record [verification evidence](VERIFY.md) for this item. Applicable [technical gates](CONTRACTS.md#feasibility-gates) include F1 F2.

## Q04

### Slow Animations

Requires [U01](workspace.md#u01). Report row 37.

| iOS | Android |
| --- | --- |
| Probe runtime multiplier | Animator scales where available |

- [ ] Reproduce the acceptance case in `Tests/SimDeckCoreTests/SlowAnimationsTests.swift`. Confirm the missing behavior or record existing coverage.
- [ ] Expose a speed toggle and multiplier to the shared command registry. Save previous values per target. Start in `Sources/SimDeckCore/Features/SlowAnimations.swift`.
- [ ] Run `swift test --filter SlowAnimationsTests` and verify the following on supported targets. Toggle twice and verify the prior nondefault speed returns.

**Proposed defaults and state** — Off, proposed 0.25× playback. Display effective speed.

**Implementation contract** — Translate playback factor into platform duration scale. Snapshot all changed settings and restore individually.

- [ ] Add a second regression case. Start at duration scale 2, enable slow playback then detach. On reconnect offer recovery without overwriting newer settings.
- [ ] Record [verification evidence](VERIFY.md) for this item. Applicable [technical gates](CONTRACTS.md#feasibility-gates) include F1 F2.

## Q05

### Environment

Requires [U01](workspace.md#u01). Report row 38.

| iOS | Android |
| --- | --- |
| Dynamic Type, contrast, motion, transparency, borders, filters, glass, appearance and StandBy where supported | Font scale, contrast, motion and appearance where supported |

- [ ] Reproduce the acceptance case in `Tests/SimDeckCoreTests/AccessibilityTests.swift`. Confirm the missing behavior or record existing coverage.
- [ ] Build a Toggles view with reset and SwiftUI size snippet. Keep simulated color vision filters in the overlay. Start in `Sources/SimDeckCore/Features/Accessibility.swift`.
- [ ] Run `swift test --filter AccessibilityTests` and verify the following on supported targets. Reset restores initial values. Overlay changes no system setting. Unsupported controls explain the limitation.

**Proposed defaults and state** — Read effective environment before enabling controls. Filters off.

**Implementation contract** — Distinguish device changes from simulated overlays. Map text sizes to code snippets. Retain original per-setting values.

- [ ] Add a second regression case. Change text size, contrast and simulated color filter. Reset selected text setting only, then restore all.
- [ ] Record [verification evidence](VERIFY.md) for this item. Applicable [technical gates](CONTRACTS.md#feasibility-gates) include F1 F2.

## Q06

### Reading Order

Requires [A02](automation.md#a02). Report row 39.

| iOS | Android |
| --- | --- |
| VoiceOver order if exposed | TalkBack order if exposed |

- [ ] Reproduce the acceptance case in `Tests/SimDeckCoreTests/ReadingOrderTests.swift`. Confirm the missing behavior or record existing coverage.
- [ ] Number elements, list roles and provide rotor filters and arrow navigation. Mark inferred order explicitly. Start in `Sources/SimDeckCore/Features/ReadingOrder.swift`.
- [ ] Run `swift test --filter ReadingOrderTests` and verify the following on supported targets. Navigate three controls with arrows. Filtering headings updates highlights and hidden elements are skipped.

**Proposed defaults and state** — All roles, traversal source displayed. Arrows step through current filter.

**Implementation contract** — Track focused node by stable ID across refresh. Use inferred order only when labeled. Keep rotor filtering independent of source numbering.

- [ ] Add a second regression case. Remove focused item while filtering links. Select nearest remaining link and announce count without stale highlight.
- [ ] Record [verification evidence](VERIFY.md) for this item. Applicable [technical gates](CONTRACTS.md#feasibility-gates) include F1 F2.

## Q07

### Accessibility Audit

Requires [Q06](quality.md#q06). Report row 40.

| iOS | Android |
| --- | --- |
| 44 pt target baseline | 48 dp target baseline |

- [ ] Reproduce the acceptance case in `Tests/SimDeckCoreTests/AccessibilityAuditTests.swift`. Confirm the missing behavior or record existing coverage.
- [ ] Build a versioned rule catalog targeting 20 checks, starting with labels, size, overlap, headings and contrast. Group findings by severity with highlights, totals, rerun, CLI and Copy Prompt. Score rounded percent of evaluated rules passed. Start in `Sources/SimDeckCore/Features/AccessibilityAudit.swift`.
- [ ] Run `swift test --filter AccessibilityAuditTests` and verify the following on supported targets. Four passing rules of five yield 80. No evaluated rules yields unavailable. Boundary-size controls pass. Rerun clears corrected findings.

**Proposed defaults and state** — Manual audit, all severities visible. Separate heuristic warnings from definite failures.

**Implementation contract** — Use the rule catalog in VERIFY.md. Attach rule ID, node ID, severity, bounds and explanation. Copy only checked findings with layout preservation instructions.

- [ ] Add a second regression case. Audit a screen containing an icon and identical neighboring label. Show a suggestion, not a definite failure. Rerun removes stale findings.
- [ ] Record [verification evidence](VERIFY.md) for this item. Applicable [technical gates](CONTRACTS.md#feasibility-gates) include F1 F2.
