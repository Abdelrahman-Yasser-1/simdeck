# Evidence and open decisions

[Orchestrator](ORCHESTRATOR.md)

## Reference baseline

Review date 2027-01-01. The supplied report’s Features tables are the source index. Count linked feature rows consecutively from 1, excluding headings and pricing. Each numbered task points back to the corresponding guide via that row. This keeps external product names out of project files. See the upstream release history under Recent Releases, builds 346 and 349. The official index and individual articles were available as snapshots of different ages. This review establishes documented scope, not installed behavior.

| Rows | Official guide areas reviewed | Decisions and evidence still needed |
| --- | --- | --- |
| 1–6 | CLI, compact protocol, installer, browser, flows and remote control | Use SimDeck command names and versioned files. Validate selectors, timing, output escaping and repair policy against controlled replays. No wire compatibility claim. |
| 7–15 | Stills, recordings, high rate, touches, thumbnails, editing, store optimization, status and camera | Test JPEG switching, silent audio, simultaneous touch markers and actual capture rate. Recheck accepted store presets directly before enabling each profile. |
| 16–20 | Monitor, connection setup, shaping, insights and prompt export | Opt-in debug adapters and safe summaries are design choices. App-specific shaping and full detail coverage require separate experiments. |
| 21–31 | App groups, builds, lifecycle, links, pushes, location, permissions, directories, defaults, simulator controls and imports | The recent builds link discusses physical devices. Use the report for simulator UI. The permission guide names 14 individual entries and a bulk command despite a count of 15. Record the actual picker. Simulator actions and import guidance were recovered from indexed official excerpts. |
| 32–33 | Physical preview and device support | Treat discovery and streaming as distinct. Record USB, trust, Xcode and runtime requirements per action. |
| 34–40 | Comparison, grid, magnifier, animation, environment, navigation and audit | Verify actual reading order and false-positive exclusions. Score formula, severity thresholds beyond documented cases and visual tolerances remain proposals. |
| 41–44 | Build history, team insights, optimization skill and trace | The team link moved to the Build Insights section. Indexed guidance describes local-only behavior. Verify permissions, aggregation and trace handoff separately. |

## Version boundaries

Use 17.0 build 346 as the comparison baseline. Include selectable thumbnail edge, following the cursor’s display, named parameterized flows, reusable subflows, private review links, annotated and clean views, pinned comments, secret exclusion and inactive-link expiration. Review the release record again before live comparison.

Build 349 was marked upcoming in the reviewed release listing. Track preview opt-out, multiple build-log roots with removable-drive recovery, pointer animation in demo exports, CLI touch styling, simplified onboarding and foldable export sizing as forward-looking checks. Do not fail the baseline for an unreleased change.

## Product decisions

SimDeck keeps Android support, the existing sidebar and a free local workflow. Use the project’s own assets, command syntax and documentation. Pricing, advertising, license checks, seats, SSO, billing and enterprise distribution remain outside this scope. Hosted feedback and team analytics are conditional product work. Do not imply availability until infrastructure, moderation, account deletion, export, tenant isolation and retention have owners and passing tests.

The report provides a conceptual chart and prose, no reproducible screen recordings or measured design tokens. Screen dimensions, timers, default values, score weighting, class names, storage choices and thresholds in the plans are proposed unless explicitly verified above. Resolve uncertainty with the comparison procedure. Record exceptions rather than silently changing the target.
