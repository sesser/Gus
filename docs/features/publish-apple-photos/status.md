Issue: #299 · Complexity: Hard

# Publishing: Apple Photos: status

Owner: swift-macos-engineer. Branch `feature/publish-apple-photos` (off `develop`).
Spec: the PRD (issue #299, approved 2026-12-03 with rulings RI-1 to RI-3) and
[design.md](design.md) (AP1 to AP12; rulings in §14). Input: spike #333
(`docs/spike-publish-apple-photos`, PR #334, not merged into this branch).

**State: In progress.**

## Build and test

### Baseline (2026-12-03, branch tip 117c9d2, before any change)

- `swift build --build-tests`: clean apart from two pre-existing test warnings
  (`SmartAlbumTests.swift:165`, `VirtualCopiesTests.swift:170`).
- `swift test`: **1798 tests in 241 suites passed**.

## Plan

1. PhotoCore: the destination protocol, access states, the error mapping, the
   launch rule and the Apple Photos job beside the Immich one, sharing the
   run model, records, progress and the render step; the fake in
   PhotoFixtures; tests.
2. PhotoApp: the one adapter file that imports `Photos`, the publish sheet's
   Destination, access states and captions, Skip or New Copy, Activity,
   results, Retry Failed, the quit text, remembered choices, debug-script
   commands, the String Catalog, `Support/Info.plist`.
3. `Scripts/build-app.sh`: optional signing identity (R17).
4. User guide, debug-script checks, full runs.
