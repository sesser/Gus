# History list misses edits made while the inspector is hidden: QA

Owner: qa-tester. Date: 2026-12-17. Step 4 of `docs/WORKFLOW.md` (bug fix, issue #415).
Tested: `bug/history-hidden-inspector` at `734904aa`, compared with `origin/develop` at
`695de245`, on a Mac16,8, macOS 27.3 (26C62), Xcode at `/Applications/Xcode.app`
(macOS SDK 27.3, 26C57; Swift 6.4.4). Both bundles record SDK 27.3 (`vtool -show-build`).

## Verdict

Passes. Every line of the Bug section is shown on `develop` and gone on the branch.
The issue's steps, the presets on a second photo and the two video trims all list every
entry with the inspector hidden. Every case that must stay the same gives the same output
on both builds, apart from the times. Rapid moves, closing the loupe during a read and
having no photo open read nothing wrong, never stick on "loading" and log nothing. One
check is left for a person: the active app by hand (P1).

## Acceptance criteria

The Bug section of `status.md` stands in for the criteria. "Script" means a scripted
launch of both bundles (`develop` and the branch) with the same script. The scripts are
under **Scripts**.

| AC | How | Evidence | Result |
|---|---|---|---|
| Bug 1. Steps 1–3, **Expected**: with the inspector hidden, two edits, then Show History lists both, newest first | Test, Script | `HistoryPanelTests/theListFollowsEditsWithNoPanelOnScreen`; S1 | Pass |
| Bug 2. **Actual**: only the first edit is listed, and it stays that way | Script | S1: `develop` shows `entries(1)` before and after `history open`. The branch shows `entries(2)` ("Debug contrast", "Debug exposure") both times. | Pass (shown on `develop`, gone on the branch) |
| Bug 3. **Actual**: two presets on a second photo while hidden leave the panel "loading" with the previous photo's entry | Script, Test | S2: on `develop`, photo 2 stays `loading` with photo 1's "Debug exposure" through `history wait` and `history open`, until a move. The branch shows `empty`, then `entries(2)` ("Apply Preset B", "Apply Preset A") before and after opening. The test pins the cancel that prevents it (`readForA.isCancelled`, code review C1). | Pass |
| Bug 4. **Actual**: on a video, two trims while hidden list one | Script | S3: `develop` lists 1 ("Set In Point"). The branch lists 2 ("Set Out Point", "Set In Point") before and after opening. | Pass |
| Bug 5. **Reproduced** on the `develop` bundle | Script | S1–S3 on a `develop` bundle built here from `origin/develop` (`695de245`) | Pass (reproduced) |
| Bug 6. **Root cause**: the reload lived in the hidden panel's `.task(id:)` | Test, read | With no window at all, the new test fails on `develop`, because nothing reads the list there. On the branch the read lives in `HistoryPanelModel.followTarget`. The SwiftUI tracing in `status.md` was not repeated. | Pass (consistent) |
| Bug 7. **Fix**: the model follows the target itself, by the same rule. A target with no photo reads nothing and keeps the list, an unchanged target reads nothing, and a new target cancels the read for the previous one. `load(forVersion:)` cancels a model read. | Test, Script | The new test (C1 cancel; C2 read on return to the loupe). `aListIsKeptForThePhotoItWasReadFor` (passes). S4: a write in the grid is not read while in the grid, even after 1 s, and is read on return. S12–S14 cover no photo and closing the loupe. | Pass |
| Bug 8. **The test that fails without the fix** | Test | Scratch copy of `develop` plus the new test, minus its two `readForA` lines (`reading` does not exist there). It failed 2 of 2 runs: "Time limit was exceeded: 60.000 seconds", the first failure at the wait on line 108. The other three History tests passed. On the branch: 10 of 10 `HistoryPanelTests` runs. | Pass |
| Unchanged: inspector shown, History open, edits, revert, undo, redo | Script | S5: identical on both builds (1, 2, 3, 4, 5 entries, with "Revert to", "Undo Revert to" and "Redo Revert to") | Pass |
| Unchanged: inspector shown, History collapsed, then opened | Script | S6: identical (`entries(2)` collapsed and open) | Pass |
| Unchanged: moving between photos, grid and back, review mode (panel open) | Script | S7: identical | Pass |
| Unchanged: a write in the grid and review mode (inspector shown) | Script | S8: identical (2 in the grid, 3 back in the loupe, `absent` in review, 3 after) | Pass |
| Unchanged: a failed save's restore (#399) | Script | S9 with the inspector shown: identical (contrast back to 0, undo emptied, still 1 entry, then 2 after the next edit). With it hidden, the restore is the same, and only the later edit differs (`develop` stuck at 1, the branch 2). | Pass |
| Regression: rapid moves through many photos end on the right photo, never stuck loading | Script | S10 (hidden and shown, 24 photos, 41 `focus` moves without waits, then arrow keys). S11: 6 more runs ending on photos with 2, 1 and 0 entries. Each ended with the focused photo's own list. On `develop` (hidden) it stayed `loading` with the wrong photo's entry. | Pass |
| Regression: closing the loupe during a read | Script | S12: `focus` then `grid` at once, and `focus`/`grid`/`loupe` without waits, then review with a move. It ends right each time. In the grid the state is `absent` and the old list is kept. | Pass |
| Regression: nothing reads or logs errors with no photo open | Script, log | S13 (empty library), S14 (a search that matches nothing): state `absent`, list unchanged, identical on both builds. The unified log for every launch in this QA (`process == "Gus"`, subsystem `me.sesser.gus`) has no `history` message at all. Its only errors are the four "Saving failed" lines that S9's `failwrites` asked for. | Pass |
| The active app by hand (menus, a person's edits) | Person | P1 | Open |

Counts: 8 Bug lines, plus 8 checks that behavior is unchanged or did not regress.
Passed with a test (alone or alongside a script): Bug 1, 3, 6, 7 and 8 (5). Passed by
script alone: Bug 2, 4, 5 and the 8 other checks (11). Open for a person: 1 (P1).
Failed: 0.

## Findings

None.

## Scripts

Each launch ran a copy of the bundle under its own bundle identifier
(`me.sesser.gus.debugtest` for the branch, `me.sesser.gus.debugtest.develop` for
`develop`), re-signed ad hoc. The launch was
`<copy>/Contents/MacOS/Gus -ApplePersistenceIgnoreState YES --library-root <scratch> --debug-script "<script>"`,
bounded at 180 s (`perl -e 'alarm 180; exec @ARGV'`), on a fresh copy of a `photobench`
library. `photos`: 6 JPEGs. `many`: 24 JPEGs. `video`: 1 JPEG and 2 MOVs of 6 s.
`empty`: no photos. Preferences and saved state were deleted before and after each
launch, so the inspector starts hidden and History collapsed. Nothing was run with `open`
or activated. Every launch exited 0. "Identical" means the `debug-script` lines match
once times are removed.

**S1. The issue's steps** (`photos`):

```
await grid; print items; print inspector; loupe; await loupe; await render; history;
adjust exposure 0.5; await render; await writes; adjust contrast 20; await render; await writes;
history; history open; history wait; history; print inspector; quit
```

`develop`: `entries(1) … inspector false entries 1`, then after `history open`
`entries(1) … table true rows 1`, with only "Debug exposure". Branch:
`entries(2) … inspector false entries 2`, then `entries(2) … table true rows 2`, with
"Debug contrast" above "Debug exposure".

**S2. Two presets on a second photo while hidden** (`photos`):

```
await grid; loupe; await loupe; await render; adjust exposure 0.5; await render; await writes;
preset save A; adjust contrast 20; await render; await writes; preset save B; await writes; history;
focus 1; await loupe; await render; print focus; history;
preset apply A; await render; await writes; preset apply B; await render; await writes;
history; history wait; history; history open; history wait; history;
focus 2; await loupe; await render; history wait; history;
focus 1; await loupe; await render; history wait; history; quit
```

`develop`: photo 1 has 1 entry (should be 2). On IMG_00002, `state loading … entries 1`
with "Debug exposure" (IMG_00001's) four times, through `history open`. Only after moving
to photo 2 and back does it show 2. Branch: photo 1 has 2. IMG_00002 is `empty`, then
`entries(2)` ("Apply Preset B", "Apply Preset A") before and after opening. Photo 2 is
`empty`, and back on IMG_00002 it is `entries(2)`.

**S3. Video, two trims while hidden** (`video`):

```
await grid; focus MVI_00002; loupe; wait 3; video print; video seek 1; video in; await writes;
video seek 4; video out; await writes; video print; history; history wait; history;
history open; history wait; history; quit
```

Both builds trim to 0:01.00–0:04.20. `develop`: `video menus … history entries(1)` and
the panel lists "Set In Point" only, before and after opening. Branch: `entries(2)`,
"Set Out Point" and "Set In Point", before and after opening. (`wait 3`: `await loupe`
is for photos.)

**S4. Hidden: a write in the grid, back to the loupe, review** (`photos`):

```
await grid; loupe; await loupe; await render; adjust exposure 0.5; await render; await writes;
preset save A; adjust exposure 0; await render; await writes; history wait; history;
grid; await grid; print selection; preset apply A; await writes; history; wait 1; history;
loupe; await loupe; await render; history wait; history;
review on; history; review off; await loupe; await render; history wait; history; quit
```

Branch: 2 entries in the loupe. In the grid, after the preset write and 1 s more, the
state is `absent` with the list still at 2 (no read in the grid). Back in the loupe it is
`entries(3)` with "Apply Preset A" on top. In review it is `absent` (list kept), and after
review `entries(3)`. `develop`: stuck at 1 throughout.

**S5. Inspector shown, History open: edits, revert, undo, redo** (`photos`):

```
await grid; inspector on; loupe; await loupe; await render; history open; history wait; history;
adjust exposure 0.5; await render; await writes; history wait; history;
adjust contrast 20; await render; await writes; history wait; history;
history revert 1; await render; await writes; history wait; history; print undo;
undo; await render; await writes; history wait; history; print adjust contrast;
redo; await render; await writes; history wait; history; print adjust contrast; quit
```

Identical. `empty`, 1, 2, 3 ("Revert to “Debug exposure”"), 4 ("Undo Revert to …"),
5 ("Redo Revert to …"), each drawn by the table.

**S6. Inspector shown, History collapsed, then opened** (`photos`):

```
await grid; inspector on; loupe; await loupe; await render; history;
adjust exposure 0.5; await render; await writes; adjust contrast 20; await render; await writes;
history wait; history; history open; history wait; history; quit
```

Identical. `entries(2) expanded false … rows 2`, then `expanded true … rows 2 … keyboard true`.

**S7. Panel open: moves, grid and back, review** (`photos`):

```
await grid; inspector on; loupe; await loupe; await render; history open;
adjust exposure 0.5; await render; await writes; history wait; history;
focus 1; await loupe; await render; history wait; history;
adjust contrast 30; await render; await writes; history wait; history;
focus 2; await loupe; await render; history wait; history;
focus 0; await loupe; await render; history wait; history;
grid; await grid; history; print mode; loupe; await loupe; await render; history wait; history;
review on; print mode; history; review off; print mode; await loupe; await render; history wait; history; quit
```

Identical. 1, `empty`, 1 ("Debug contrast"), `empty`, 1 ("Debug exposure"), `absent` in
the grid, 1, `absent` in review, 1.

**S8. Inspector shown: a write in the grid, review**: S4 with `inspector on;` before
`loupe` and `history open;` after the first `await render`. Identical. 2, `absent`,
3, `absent`, 3.

**S9. A failed save's restore**, once with `inspector on; history open` and once with
`inspector off` after `await grid` (`photos`):

```
await grid; <inspector>; loupe; await loupe; await render; adjust exposure 0.5; await render; await writes;
history wait; history; failwrites 1; adjust contrast 20; await render; await writes;
print adjust contrast; print undo; history wait; history;
adjust saturation 10; await render; await writes; history wait; history;
history open; history wait; history; quit
```

(`history open` before `loupe` does nothing, so the "shown" run is shown and collapsed.)
Shown: identical. After the failed save, `adjust contrast = 0`, `undo '-' redo '-'` and
still `entries(1)`. Then `entries(2)` after the saturation edit. Hidden: the restore is the
same on both builds. After the saturation edit `develop` stays at 1 and the branch shows 2.

**S10. Rapid moves**, hidden (`inspector off`) and shown (`inspector on; loupe; history open; grid`) (`many`):

```
await grid; <inspector>; focus 0; loupe; await loupe; await render; adjust exposure 0.5; await render; await writes;
focus 5; await loupe; await render; adjust exposure 0.3; await render; await writes;
adjust contrast 10; await render; await writes; focus 0; await loupe; await render; history wait; history;
focus 1; focus 2; … focus 23; focus 22; … focus 6; focus 5; history; print focus;
await loupe; await render; history wait; history;
key left left left left left; key right right right right right; history;
await loupe; await render; history wait; print focus; history; quit
```

Branch, both variants: right after the moves `loading` (the editor is still opening),
then `focus = IMG_00006` and `entries(2)` ("Debug contrast", "Debug exposure"). The same
after the arrow keys. `develop` hidden: `loading` with IMG_00001's single entry after the
waits, and again after the keys. `develop` shown ends right.

**S11. Rapid moves, repeated** (branch, hidden, `many`): S10's edits, then
`focus 1` … `focus 23`, `focus 22` … `focus 1`, `focus <end>` with no waits, then
`await loupe; await render; history wait; print focus; history; quit`. Six runs, ending
on 5, 0, 9, 5, 0, 9: IMG_00006 `entries(2)`, IMG_00001 `entries(1)`, IMG_00010 `empty`,
the same each time.

**S12. Quick edits, closing the loupe during a read, review** (`many`, hidden):

```
await grid; inspector off; focus 0; loupe; await loupe; await render;
adjust exposure 0.5; adjust contrast 20; adjust saturation 10; await render; await writes; history wait; history;
focus 5; await loupe; await render; adjust exposure 0.3; await render; await writes;
focus 0; grid; history; await grid; wait 1; history; print focus;
loupe; await loupe; await render; history wait; history;
focus 5; grid; focus 0; loupe; focus 5; grid; await grid; loupe; await loupe; await render; history wait; print focus; history;
review on; focus 0; review off; await loupe; await render; history wait; print focus; history; quit
```

Branch: three quick edits give `entries(3)`. `focus 0; grid` gives `absent`, keeping
IMG_00006's list (the read for IMG_00001 was cancelled or not kept). Back in the loupe it
is IMG_00001 `entries(3)`. After the burst it is IMG_00006 `entries(1)`. After review it
is IMG_00001 `entries(3)`. `develop`: `entries(1)` after the quick edits and `loading`
on IMG_00006.

**S13. No photos** (`empty`):

```
await grid; print items; history; loupe; wait 1; print mode; history;
inspector on; history open; history; grid; history; quit
```

Identical. `items` is empty, the loupe does not open (`mode = grid`), the state is always
`absent`, and there are 0 entries.

**S14. A search that matches nothing** (`photos`):

```
await grid; loupe; await loupe; await render; adjust exposure 0.5; await render; await writes;
history wait; history; search zzzzqq; wait 1; print items; print focus; print mode; history;
search; await grid; wait 1; print focus; print mode; history wait; history; quit
```

Identical. With no match: `focus = -`, `mode = grid`, `absent`, and the list kept at 1.
Cleared: the focus is back on IMG_00001 in the grid, and the state is `absent`.

**Log.** `/usr/bin/log show --start "2026-12-17 08:28:00" --predicate 'process == "Gus" AND subsystem == "me.sesser.gus"'`
shows the categories `library` (4) and `sidecars` (32), and no `history` message. Its
errors are only `Saving failed: SQLite error 13: database or disk is full`, four times:
S9's `failwrites 1`, two launches on each build. The run logs have no other error lines.

### Test runs

- `develop` scratch copy plus the new test (without the `readForA` lines),
  `swift test --filter HistoryPanelTests`, twice: "Test run with 4 tests in 1 suite failed
  after 60.129 seconds with 7 issues" and "… after 60.133 seconds with 7 issues". The first
  issue is "Time limit was exceeded: 60.000 seconds", then `LibraryPanelTests.swift:109`
  (after the wait at 108). The other three tests passed.
- Branch: `swift build --build-tests`: "Build complete!", no warnings outside CLibRaw.
- Branch: `HistoryPanelTests` 10 runs (`--skip-build`): each "4 tests in 1 suite passed"
  (0.241 to 0.261 s).
- Branch: `PhotoAppTests` 3 runs: "85 tests in 14 suites passed after 8.550 / 8.615 /
  8.525 seconds".
- Branch: full `swift test` under `perl -e 'alarm 1500; exec @ARGV'`: exit 0, "Test run
  with 2155 tests in 272 suites passed after 125.228 seconds with 1 known issue" (#346's
  `RAWDecodeTests`) and "85 tests in 14 suites passed after 8.925 seconds". No hang in
  video export this time.
- `Scripts/build-app.sh` (branch and the `develop` copy): both built `build/Gus.app`, SDK 27.3.
- `Scripts/test-app.sh` (it rebuilt the bundle): "8 passed, 0 failed (38 s)", exit 0.

## For a person

**P1. The active app, by hand** (no M-number: a bug fix has no design review. It is the
check `status.md` leaves open, and #404 QA's P4).
Use the sign-off copy of the branch's bundle on a scratch library, as the main session's
command gives it.

1. Double-click a photo to open it in the loupe.
2. If the inspector is shown, choose View ▸ Hide Inspector.
3. Make two edits from the menus: Adjust ▸ Auto Tone, then Adjust ▸ Reset All Adjustments.
4. Choose View ▸ Show History (⌥⌘3).
   Expect: the inspector comes back with History expanded, listing both edits with the
   newest (the reset) on top. Not one entry, not blank, no spinner.
5. Choose View ▸ Hide Inspector again, press → to go to the next photo, and make two edits
   there (or apply two presets).
6. Choose View ▸ Show History again.
   Expect: this photo's two entries, newest first. Not the previous photo's entries, and
   not stuck loading.

## Not filed

- No unit test drives a video's trims through the model. S3 shows it in the bundle, and
  videos reach the list through the same `historyChanged()` → `revision` path the new
  test pins.
- History checks can only be scripted with `history wait` (poll, then 0.6 s) and read by
  eye: there is no `expect` or `await` for the History list, so `Scripts/test-app.sh`
  cannot cover #415. This is a tooling nicety and does not clear the filing bar.
- "The grid reads nothing" is not pinned by a test (`status.md`, code review). S4 shows it
  in the bundle: the list stays unchanged in the grid after a write there, for 1 s.

## Follow-up

## Follow-up

**Sign-off, 2026-12-17 (relayed by the main session).** The main session
prepared a scratch copy at `~/gus-qa415` (the bundle built from source head
`8cde46b0`, a scratch library of 6 JPEGs and 4 DNGs) and gave the launch
command and P1's steps. The owner launched the copy themself, removed it and
its preferences, and answered "Sign off". Asked twice what Show History
showed, they did not say, so P1 is recorded as run by the owner with no
observation reported: it is not marked observed-pass. Nothing else was run at
sign-off.

Checks left open: P1 (no observation reported).

**P1 observed, 2026-12-17 (relayed by the main session).** After the pull
request was opened the owner reported on the check they ran at sign-off:
"history works properly now. All checks out. I saw in the release version but
not this version so we're good." So the bug showed by hand in their release
build and not in the fixed copy (source head `8cde46b0`). P1 passes; no checks
are left open.
