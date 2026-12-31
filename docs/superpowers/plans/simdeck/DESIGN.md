# SimDeck interaction and visual specification

[Orchestrator](ORCHESTRATOR.md) · [Verification](VERIFY.md)

The supplied chart describes relationships. It does not establish pixel dimensions. The following are proposed macOS points and timings for an original SimDeck implementation. Measure a running reference before calling a difference equivalent. Keep macOS window chrome and the existing device sidebar.

## Layout rules

| Surface | Initial geometry | Behavior under constraint |
| --- | --- | --- |
| Docked panel | 296 wide, 8 from target, 44 high separate tab strip, 8 gap, content up to 540 high | Clamp width to 260–340 and height to visible screen. Scroll card vertically with strip fixed. If neither side fits, try below, then float within screen bounds. |
| Tab strip | 6 visible 36×32 buttons plus More, 16 pt symbols, 2 pt underline | Overflow Trace first. Each button has a name, tooltip and selected state. Left and right move focus, Return activates. |
| Content | 16 outer radius, 12 padding, 8 row gaps, 16 between groups, 32 minimum control height | Wrap long labels, truncate IDs in the middle with selectable full value in help. Never shrink text to fit. |
| App header | 32 icon, two lines of name and version, trailing picker, second row of four actions | No app shows Choose app. Keep device tools usable. Restore per-target tab and scroll position. |
| Main window | 1060×720, 210 sidebar, 240 category column for insights, remaining width for table | Collapse categories into picker below 900. Keep device and app in toolbar. |
| Settings | 760×540, toolbar categories, 180 label column | Scroll long panes. Preserve last pane. Open one instance from every entry point. |
| Inspector | 960×640, 44 toolbar, 52 list rows, 28 status footer, 190 detail sidebar | Under 760 open details as a sheet. Escape dismisses details and restores selection. |
| Editor | 1120×760, right inspector 304, 96 timeline, 52 action bar | Aspect-fit preview never crops source. Under 900 use a collapsible inspector. Hide timeline for stills. |
| Thumbnails | 204 wide, 12 screen inset, 8 vertical gaps, three visible cards | Newest nearest Dock. Show older items in a list. Reflow on Dock resize and display removal. |

## Appearance and motion

Use system 13 pt body, 11 pt secondary labels, 15 pt semibold headings and monospaced digits for time. Use dynamic label and secondaryLabel, control accent for selection, success/check, warning/triangle and error/cross. Keep status readable without color. Use GlassStyle for macOS 26 and material fallback for 14–15. With Reduce Transparency use opaque window background. With Increase Contrast add a one-point separator. At 1× and 2× align lines to device pixels.

Use a 260 ms spring with damping fraction 0.88 after move completion. During dragging follow the window directly. Keep the current edge until the alternative has 24 pt more room to prevent jitter. Animate thumbnail entry over 180 ms and dismissal over 140 ms. Reduce Motion replaces movement with immediate placement. Minimized 28×44 SimDeck tab stays reachable by keyboard. Never steal focus on attach or capture.

## Interaction contracts

- Start with device discovery. No devices shows Launch instructions and Rescan. A disconnected target freezes pending actions, clears live badges and preserves unsaved edits with the original target label. Never select a replacement for an in-flight command.
- For every action expose title, target, enabled reason, shortcut and busy state through one command registry. Command-click minimization is optional alongside the permanent More menu command. Tooltips never carry the only explanation.
- Captures shows explanatory rows first. Compact mode keeps current values and offers bezel, touch, audio and speed toggles above GIF, MP4 and PNG. Recording replaces the active button with Stop and elapsed time. Keep Stop accessible from menu even while minimized.
- Network puts scope and speed first, last three rows next and Open Monitor plus Clear last. Show connecting, connected, disconnected, import and paused as text. Request details separate overview, request, response, headers, metrics and export. Keyboard search filters the active pane.
- Compare keeps ruler, grid and speed toggles above Compare and Magnifier segments. Order image picker, alignment, comparison mode, then collapsed Advanced. Escape releases overlay interaction before closing a panel.
- Accessibility keeps Toggles, Reading Order and Audit segments. Audit orders rerun and copy, score, error and warning totals, expandable rules, then element count. Focus on a finding also highlights its device bounds.
- Editor keeps preview left, styling, touches and output groups right. Trim handles support keyboard increments of one frame. Dirty close presents Apply, Discard and Cancel. Failed conversion preserves the edit draft and restores focus to Retry.
- A destructive dialog names app, device, data scope and reversibility. Cancel is default. Announce completion once with VoiceOver. For long jobs show progress and Cancel. Secure fields never appear in prompts or accessibility exports.
