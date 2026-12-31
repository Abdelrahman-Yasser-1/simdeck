# Capture and editing

[Orchestrator](ORCHESTRATOR.md) · [Testing and file conventions](ORCHESTRATOR.md#delivery-checks)

## C01

### Screenshots

Requires [U01](workspace.md#u01). Report row 7.

| iOS | Android |
| --- | --- |
| Simulator PNG | Emulator PNG |

- [ ] Reproduce the acceptance case in `Tests/SimDeckCoreTests/ScreenshotTests.swift`. Confirm the missing behavior or record existing coverage.
- [ ] Extend clipboard and file capture with device finishes, shadow, transparent, solid and mesh backgrounds. Add full and compact controls. Start in `Sources/SimDeckCore/Features/Screenshot.swift`.
- [ ] Run `swift test --filter ScreenshotTests` and verify the following on supported targets. Capture a known frame in both modes. Raw PNG retains alpha and framed output matches selected finish.

**Proposed defaults and state** — Raw PNG, unframed, transparent canvas. Optimization visibly switches the format to JPEG.

**Implementation contract** — Composite frame finish, shadow, device pixels and background separately. Preserve original scale when styling is off.

- [ ] Add a second regression case. Export dark and light variants from one source. Transparent corners survive PNG. JPEG contains no alpha.
- [ ] Record [verification evidence](VERIFY.md) for this item. Applicable [technical gates](CONTRACTS.md#feasibility-gates) include F4.

## C02

### Recording

Requires [C01](capture.md#c01). Report row 8.

| iOS | Android |
| --- | --- |
| Simulator video and audio probe | Emulator video and audio probe |

- [ ] Reproduce the acceptance case in `Tests/SimDeckCoreTests/RecordingTests.swift`. Confirm the missing behavior or record existing coverage.
- [ ] Add GIF and MP4 start/stop, app audio, optional microphone, rotation and Auto, 1:1, 5:4, 4:3, 3:2 and 16:9 crops. Start in `Sources/SimDeckCore/Features/Recording.swift`.
- [ ] Run `swift test --filter RecordingTests` and verify the following on supported targets. Rotate mid-recording and inspect playback, dimensions and sync. Microphone denial still allows silent capture.

**Proposed defaults and state** — MP4 at 30 fps, auto aspect, microphone off. GIF has no audio.

**Implementation contract** — Use one monotonic media timeline. Keep initial canvas fixed and fit rotated frames. Provide 1:1, 5:4, 4:3, 3:2 and 16:9 overrides.

- [ ] Add a second regression case. Stop twice rapidly. Produce one playable file. A microphone denial never discards video or leaves a busy state.
- [ ] Record [verification evidence](VERIFY.md) for this item. Applicable [technical gates](CONTRACTS.md#feasibility-gates) include F4.

## C03

### High Frame Rate

Requires [C02](capture.md#c02). Report row 9.

| iOS | Android |
| --- | --- |
| Probe source and HEVC encoder | Probe source and HEVC encoder |

- [ ] Reproduce the acceptance case in `Tests/SimDeckCoreTests/HighFrameRateTests.swift`. Confirm the missing behavior or record existing coverage.
- [ ] Offer up to 120 fps in Settings and CLI only after measuring distinct frame delivery on supported hardware. Start in `Sources/SimDeckCore/Features/HighFrameRate.swift`.
- [ ] Run `swift test --filter HighFrameRateTests` and verify the following on supported targets. A 30 fps source never advertises 120. Verify timestamps and dropped frames on a moving test pattern.

**Proposed defaults and state** — 120 fps off. Require source, encoder and write throughput checks.

**Implementation contract** — Probe HEVC with moving content and record requested versus effective fps, dropped frames and thermal fallback.

- [ ] Add a second regression case. Throttle disk during a trial. Show measured degradation and offer 30 fps without relabeling an existing recording.
- [ ] Record [verification evidence](VERIFY.md) for this item. Applicable [technical gates](CONTRACTS.md#feasibility-gates) include F4.

## C04

### Touch Indicators

Requires [C02](capture.md#c02). Report row 10.

| iOS | Android |
| --- | --- |
| Simulator pointer events | Emulator pointer events |

- [ ] Reproduce the acceptance case in `Tests/SimDeckCoreTests/TouchIndicatorsTests.swift`. Confirm the missing behavior or record existing coverage.
- [ ] Record timed positions separately. Render adjustable circles, stroke, color, attention tracking and two fingers for pinch or rotate. Start in `Sources/SimDeckCore/Features/TouchIndicators.swift`.
- [ ] Run `swift test --filter TouchIndicatorsTests` and verify the following on supported targets. Replay two touches across rotation. Both markers align and disabling removes them from export.

**Proposed defaults and state** — Touch overlay off. When enabled use accent fill, 24 pt diameter and 2 pt ring.

**Implementation contract** — Persist pointer tracks with media time. Attention follows cursor. Option and Shift gestures synthesize the appropriate second marker when supported.

- [ ] Add a second regression case. Scrub before and after pinch. Two markers appear only during gesture. CLI and editor use identical color and size.
- [ ] Record [verification evidence](VERIFY.md) for this item. Applicable [technical gates](CONTRACTS.md#feasibility-gates) include F4.

## C05

### Thumbnail

Requires [C01](capture.md#c01). Report row 11.

| iOS | Android |
| --- | --- |
| Shared macOS UI | Shared macOS UI |

- [ ] Reproduce the acceptance case in `Tests/SimDeckAppTests/ThumbnailTests.swift`. Confirm the missing behavior or record existing coverage.
- [ ] Stack device, format and duration cards above the Dock. Add drag, copy, save as, Quick Look, open editor, trash and swipe dismissal. Start in `Sources/SimDeck/Sections/Thumbnail.swift`.
- [ ] Run `swift test --filter ThumbnailTests` and verify the following on supported targets. Drag the older of two captures into Finder. Dismissing the newer card leaves its saved file intact.

**Proposed defaults and state** — Trailing edge, follow pointer display off, dismiss after 8 s of inactivity.

**Implementation contract** — Pause timeout on hover, keyboard focus or drag. Live-update all thumbnails when placement changes. Distinguish dismissal from trash.

- [ ] Add a second regression case. Move stack to another display during hover. Swipe dismisses border and image together and the source remains.
- [ ] Record [verification evidence](VERIFY.md) for this item. Applicable [technical gates](CONTRACTS.md#feasibility-gates) include F4.

## C06

### Capture Editor

Requires [C04](capture.md#c04), [C05](capture.md#c05). Report row 12.

| iOS | Android |
| --- | --- |
| Shared renderer | Shared renderer |

- [ ] Reproduce the acceptance case in `Tests/SimDeckAppTests/CaptureEditorTests.swift`. Confirm the missing behavior or record existing coverage.
- [ ] Place GPU preview left, styling, touches, metadata, app badge, title, subtitle, optional watermark and ratio inspector right. Add filmstrip trim, playback, edited state, Convert and Apply/Discard/Cancel. Start in `Sources/SimDeck/Sections/CaptureEditor.swift`.
- [ ] Run `swift test --filter CaptureEditorTests` and verify the following on supported targets. Trim a ten-second clip to seconds two through six. Export lasts four seconds within one frame. Cancel preserves source bytes.

**Proposed defaults and state** — Original range, metadata and watermark off. Remember styling separately from source.

**Implementation contract** — Keep non-destructive edit history and output preview. Show title/subtitle counts, app badge, dirty indicator and valid range. Clamp trim to one frame minimum.

- [ ] Add a second regression case. Type a title, cancel close and simulate full disk on Convert. Draft and original remain available for retry.
- [ ] Record [verification evidence](VERIFY.md) for this item. Applicable [technical gates](CONTRACTS.md#feasibility-gates) include F4.

## C07

### Store Export

Requires [C06](capture.md#c06). Report row 13.

| iOS | Android |
| --- | --- |
| App Store presets | Play Store presets |

- [ ] Reproduce the acceptance case in `Tests/SimDeckCoreTests/StoreExportTests.swift`. Confirm the missing behavior or record existing coverage.
- [ ] Version preset dimensions and codec checks. Flatten alpha for JPEG and offer H.264 previews capped at 30 fps for applicable presets. Validate current store requirements before release. Start in `Sources/SimDeckCore/Features/StoreExport.swift`.
- [ ] Run `swift test --filter StoreExportTests` and verify the following on supported targets. Inspect exported dimensions, alpha, codec and rate. Reject a mismatched preset before writing.

**Proposed defaults and state** — Manual preset selection with device and orientation preview.

**Implementation contract** — Version output sizes and codecs by store. Trim empty edges only after preview. Add silent track where required. Check actual output before publishing.

- [ ] Add a second regression case. Run portrait, landscape, missing-audio and unsupported foldable fixtures. Reject unknown target dimensions without changing source.
- [ ] Record [verification evidence](VERIFY.md) for this item. Applicable [technical gates](CONTRACTS.md#feasibility-gates) include F4.

## C08

### Status Bar

Requires [C01](capture.md#c01). Report row 14.

| iOS | Android |
| --- | --- |
| simctl status overrides | Demo mode where supported |

- [ ] Reproduce the acceptance case in `Tests/SimDeckCoreTests/StatusBarTests.swift`. Confirm the missing behavior or record existing coverage.
- [ ] Add a 09:41 full signal and battery preset plus custom time, carrier, signal and battery. Save and restore prior state. Start in `Sources/SimDeckCore/Features/StatusBar.swift`.
- [ ] Run `swift test --filter StatusBarTests` and verify the following on supported targets. Apply preset then clear. Confirm original indicators return and another device stays unchanged.

**Proposed defaults and state** — System indicators initially. Clean preset sets 09:41, full battery and signal.

**Implementation contract** — Save supported original values, validate custom time and battery 0–100 before dispatch. Explicitly label unavailable fields.

- [ ] Add a second regression case. Reject 24:00 and 101 percent. Clear the preset after rotation without changing a second device.
- [ ] Record [verification evidence](VERIFY.md) for this item. Applicable [technical gates](CONTRACTS.md#feasibility-gates) include F4.

## C09

### Camera

Requires [N02](network.md#n02). Report row 15.

| iOS | Android |
| --- | --- |
| Debug camera adapter feasibility | Emulator camera mapping feasibility |

- [ ] Reproduce the acceptance case in `Tests/SimDeckCoreTests/CameraTests.swift`. Confirm the missing behavior or record existing coverage.
- [ ] Offer Mac camera, Continuity Camera and None. Show active source, permission and disconnect state. Stop streaming on detach. Start in `Sources/SimDeckCore/Features/Camera.swift`.
- [ ] Run `swift test --filter CameraTests` and verify the following on supported targets. Scan a test code in a sample app. None and permission denial both exercise the no-camera path.

**Proposed defaults and state** — None initially, source list refreshed on attach.

**Implementation contract** — Start after explicit grant. Negotiate orientation and pixel format, bound queued frames and stop on disconnect. Show camera-in-use state.

- [ ] Add a second regression case. Remove active camera while another is available. Return to None without switching sources automatically.
- [ ] Record [verification evidence](VERIFY.md) for this item. Applicable [technical gates](CONTRACTS.md#feasibility-gates) include F3 F4.
