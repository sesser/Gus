Issue: #415 · Complexity: Hard

# History list misses edits made while the inspector is hidden: status

Status: Done (2026-12-17), on `bug/history-hidden-inspector`, cut from
`develop` at `695de245`.

## Bug

**Steps** (from #415; found in #404 part 2, `docs/features/split-library-model/qa.md`):

1. Open a photo in the loupe with the inspector hidden.
2. Make two edits (for example `adjust exposure 0.5`, then `adjust contrast 20`).
3. View ▸ Show History.

**Expected:** both edits are listed, newest first.

**Actual:** only the first edit is listed, and it stays that way. With two
presets applied on a second photo while hidden, the panel stays "loading"
and holds the previous photo's entry. The same on a video (two trims while
hidden list one).

**Reproduced** on the `develop` bundle (`695de245`) before any change, with a
copy of the bundle under its own identifier on a `photobench` scratch library
(fresh preferences, so the inspector starts hidden): three edits while hidden,
then `history open`, list `entries 1 … rows 1` ("Debug exposure" only), and
still one entry after `history wait`.

**Root cause.** The list was reloaded only by the panel's view:
`HistoryPanel` had a `.task(id:)` keyed on the focused version and
`history.revision`. `HistoryPanel` is inside `InspectorView`, which is the
content of `.inspector(isPresented:)`. While the inspector is hidden, SwiftUI
keeps that content out of the window but still evaluates it, and it does not
reliably run the content's update actions. A traced build (temporary
`print`s, not committed) showed on one run:

- an AppKit probe view in the panel had no window until the inspector was
  shown (`viewDidMoveToWindow` with a window only at `history open`);
- `body` was evaluated with revision 1, 2 and 3 as each edit landed;
- `.task(id:)` started for revision 1 only, and a test `.onChange(of:
  revision)` ran for 1 and 2 but not 3. Which actions run is not predictable
  (no other window update accompanies them; why some do is SwiftUI's own
  scheduling, not found);
- once the inspector was shown, `body` ran some 65 more times at revision 3
  and the task never restarted: SwiftUI had already recorded the new id, so
  showing the panel compared equal and started nothing. That is why showing
  the inspector, and going to another photo and back (whose id changes were
  dropped the same way), did not recover it, and why only a change made with
  the panel on screen did.

The catalog and `historyChanged()` were right throughout: the revision was
bumped on every write; nothing acted on it.

**Fix.** The reload moved from the view's lifecycle into the model.
`HistoryPanelModel` follows its target itself, panel on screen or not: the
focused photo in the loupe outside review, and `revision`. It watches them
with `withObservationTracking` (re-armed after each change), starts a read
when the target differs from the last one asked for, and cancels the read for
the previous one. That is the same rule the view's task followed (a target
with no photo reads nothing and keeps the list; an unchanged target reads
nothing). `HistoryPanel`'s `.task(id:)` and its `Reload` key are gone.
`load(forVersion:)` stays for the tests and now cancels a read the model
started, so an explicit read is never overwritten by an earlier one.

**The test that fails without the fix:**
`HistoryPanelTests/theListFollowsEditsWithNoPanelOnScreen`
(`Tests/PhotoAppTests/LibraryPanelTests.swift`). It runs the model with no
window: two edits, an undo, a move to a second photo and two edits there, out
of the loupe and back, waiting (`waitUntil`, no sleeps) for the list to hold
each step's entries. Nothing in the test asks for a read, so it passes only
when the model reloads by itself. It has a one-minute time limit. With the
fix removed (Sources reverted, test kept) it fails: "Time limit was exceeded:
60.000 seconds", waiting at line 108 for "Contrast, Exposure"; the other
three History tests pass. With the fix it passes in about 0.3 s.

## Code review findings (first pass, `code-review.md`)

- **C1 (Should fix): fixed.** Nothing checked that a change of target
  cancels the read for the previous one, which is what keeps an older read
  from landing after a newer one and leaving the previous photo's list (the
  issue's second symptom). `reading` is now `private(set)` (still
  `@ObservationIgnored`). The new test takes the read for A before opening B
  and expects it cancelled once B's list is in. A finished task that was
  cancelled still reports `isCancelled`, so this does not depend on timing.
  Mutation, `reading?.cancel()` removed from `readIfTargetChanged`:
  `HistoryPanelTests` fails 3 of 3 runs ("Expectation failed:
  readForA.isCancelled", line 120). Restored, it passes.
- **C2 (Nit): fixed.** The last wait was already true when reached. Now B is
  changed in the grid (`changeAdjustments`, "Vibrance": a write while the
  target has no photo), and the test waits for "Vibrance, Saturation,
  Exposure" back in the loupe, which only a read after the grid write can
  give. I first also expected the list unchanged while in the grid, and
  dropped that check: a mutation that reads in the grid too still passed it,
  because that read lands later. So "the grid reads nothing" is not pinned:
  there is no event to wait for when nothing happens. The rule is unchanged
  from the view's task, and the review checked it by reading.
- Runs after the fixes: `swift build --build-tests` clean; `HistoryPanelTests`
  30 of 30 (`--skip-build`); `PhotoAppTests` "85 tests in 14 suites passed
  after 8.771 seconds"; Xcode 26.3 test build "Build complete! (17.08s)".
  The full suite was not rerun: one test file and one access level changed.

## Checks

| What | How | Result |
|---|---|---|
| New test fails without the fix | `swift test --filter HistoryPanelTests`, Sources reverted | fails (time limit, 60.1 s), other 3 pass |
| New test passes with the fix | same, fix applied | 4 of 4 pass |
| Determinism of the new test | `HistoryPanelTests` 30 runs (`--skip-build`) | 30 of 30 pass; structurally it waits on the model's own observed changes, no clock |
| `PhotoAppTests` | 5 runs | each "85 tests in 14 suites passed" (8.8 to 9.0 s) |
| Full `swift test`, bounded (`alarm 1500`) | see Build and tests | see Build and tests |

### Scripted checks (bundle)

Each launch ran a copy of the bundle with the identifier
`com.example.reprotest.h415`, `-ApplePersistenceIgnoreState YES`,
`--library-root` on a fresh `photobench` library (six JPEGs; one JPEG and two
MOVs for the video runs) under the scratchpad, preferences deleted before and
after; never `open`, never activated. The same scripts ran on the unfixed
bundle (`develop`) and the fixed one; the History lines (`history`) were
compared.

| Variant | Unfixed | Fixed |
|---|---|---|
| Hidden, 3 edits, then open | 1 entry | 3 entries |
| Hidden, 2 edits, then open | 1 entry | 2 entries, before and after opening |
| Hidden, 2 edits, open, 3rd edit | 1, then 3 | 2, then 3 |
| Presets: 2 edits on photo 0, then `preset apply A`, `B` on photo 1 while hidden, open, to photo 2 and back | photo 0 shows 1 of 3; photo 1 stays `loading` with photo 0's entry until the panel is open and the photo changes | photo 0: 3; photo 1: empty, 1, 2 ("Apply Preset B", "Apply Preset A") before and after opening; photo 2 empty; back to photo 1: 2 |
| Inspector shown, History open, 2 edits | 1, then 2 | identical |
| Inspector shown, History collapsed, 2 edits, then open | 2 entries (the table one row behind at the first print, as QA's Q1) | 2 entries, table up to date |
| Revert to row 1, undo, redo (panel open) | 2, 3, 4, 5 entries with "Revert to", "Undo Revert to", "Redo Revert to" | identical |
| Loupe, to the grid and back (panel open) | entries(1), absent, entries(1) | identical |
| Video, hidden, Set In and Set Out Point, then open | 1 entry ("Set In Point") | 2 entries |
| Video, inspector shown and History open | 2 entries | identical |

All launches exited 0. Identical means the same lines apart from the times.

## Build and tests

- Baseline (before any change): `swift build --build-tests` "Build complete!
  (1.01 sec)"; `Scripts/build-app.sh` built `build/Gus.app`.
- `swift build --build-tests` (selected Xcode, `/Applications/Xcode.app`):
  "Build complete!", no new warnings.
- CI toolchain: `DEVELOPER_DIR=/Applications/Xcode_26.3.app/Contents/Developer
  swift build --build-tests --scratch-path .build-xcode26.3`: "Build
  complete! (18.15s)", exit 0, no warnings in the changed files.
- Full `swift test` under `perl -e 'alarm 1500; exec @ARGV'`: the first run
  hung in video export (`-[AVAssetReaderOutput copyNextSampleBuffer]`, a
  `sample` of the helper showed it; #376) with no failure before it; I
  stopped that helper by its PID. The rerun: "Test run with 2155 tests in 272
  suites passed after 123.044 seconds with 1 known issue" and "85 tests in
  14 suites passed after 9.158 seconds", exit 0.
- `Scripts/build-app.sh`: built `build/Gus.app`. The hidden-inspector repro
  on that bundle: 3 entries before and after `history open`, exit 0.
- `Scripts/test-app.sh --bundle build/Gus.app`: "8 passed, 0 failed (38 s)".

## UI and wording

No change to what the panel shows, its layout, its copy or its keyboard: the
fix only changes who decides when the list is read. No design review needed.
`docs/USER_GUIDE.md` is unchanged: it already says what the fixed behavior is.

## Not checked

- With the app active and someone using the menus (P4 of #404's QA): every
  launch here was scripted and never activated (no activated launches without
  the owner's OK). The cause is in SwiftUI's handling of the hidden inspector,
  not in the script, and the fix no longer depends on it, so the active app
  should behave the same; a person can confirm it at sign-off.

## CI time limit (2026-12-18)

On `bug/ci-test-time-limits-stop-history`, from `develop` at `a3498ee1`.
Test-only: nothing under `Sources/`, `Package.swift` or `.github/` changed.

**What CI showed.** `develop`'s run 50332201131 (macos-26 runner, about 3
cores, paravirtual GPU; 710 s for the whole run against about 128 s here)
failed `theListFollowsEditsWithNoPanelOnScreen`: "Time limit was exceeded:
60.000 seconds", then the cancelled wait (`Waiting.swift:25`) and "B.JPG did
not open for editing: .loading" (`AdjustmentEditorTests.swift:238`, the
`open` helper); failed after 123 s.

- Shown: the test had got through photo A (its edits, the list's waits and
  the undo) and was opening photo B, which was still loading when its own
  one-minute limit ran out. The other four tests of the suite passed after
  121 to 125 s there (0.1 s each here), as did the app suites around it
  ("Adjustment editor" 125 s, "Culling and undo" 129 s).
- Shown (test code): the one-minute limit was the test's own
  (`@Test(.timeLimit(.minutes(1)))`, added so the unfixed model would fail
  in one minute rather than ten) and covered the whole test: making the
  library, importing, and opening two photos in the editor (decode and
  render on the GPU) as well as the list's reloads.
- Inferred: the open was slow for the reason every test there was, the
  runner's stall in the first two minutes (issue #410 measured 60 to 110 s
  and raised every one-minute limit to ten minutes for it). The test ended
  63 s after its limit, presumably as the main actor got to run again.

**What changed** (`Tests/PhotoAppTests/LibraryPanelTests.swift`): the
test's own limit is gone, so the suite's ten minutes applies, as #410 set
for the app suites. The cost: the unfixed model now fails after ten
minutes instead of one. Not done: a shorter bound on the list's waits
alone, after the photos open. `waitUntil` has no clock by design, a clock
there would still be exposed to the main actor stalling, and no CI timing
exists to size it.

**Runs** (each bounded with `perl -e 'alarm 1500; exec @ARGV'`):

| Run | Result |
|---|---|
| Without the fix (scratch copy, `followTarget()` returning at once, so nothing reloads the list) | 2 of 2 failed, 606 and 612 s: "Time limit was exceeded: 600.000 seconds" while waiting for the first list ("Contrast, Exposure"), then the expectations after it. A first try that put a bare `return` before `withObservationTracking` passed 2 of 2: Swift reads the next line as the value returned, so nothing was turned off |
| Idle | 20 of 20 passed, 0.11 to 0.13 s |
| Filtered, under 168 `yes` + a full `swift test` in another copy, alternating | before 4 of 4 passed, after 4 of 4 passed (0.8 to 1.2 s): this load alone does not reach a minute |
| Full `swift test` under 168 `yes` (CI's start: every test at once) | before (`develop`): failed, "Time limit was exceeded: 60.000 seconds" at 61 s, in `ScratchLibrary`'s select; after: passed in 79.6 s |
| `swift test --filter PhotoAppTests` | 3 of 3: "85 tests in 14 suites passed" (8.7 s) |
| Full `swift test` | 2 of 2, exit 0: "2157 tests in 272 suites passed after 128.3 / 127.6 seconds with 1 known issue" and "85 tests in 14 suites passed" (9.0 s), 140 s each |
| CI toolchain, `DEVELOPER_DIR=/Applications/Xcode_26.3.app/Contents/Developer swift build --build-tests --scratch-path .build-xcode26.3` | "Build complete! (15.37s)", exit 0 |

Determinism: unchanged from above (it waits on the model's observed
changes, no clock). Only the bound changed: it ends a passing run only if
the runner stalls the test for ten minutes.

## Not filed

- The panel's two `.onChange` handlers that clear `wantsKeyboard` (focus and
  state changes) are view actions too and can be dropped the same way while
  the inspector is hidden. Harmless: `wantsKeyboard` is set only by View ▸
  Show History, which shows the panel first. Left alone.
