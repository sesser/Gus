# History list misses edits made while the inspector is hidden: code review

Owner: code-reviewer. Date: 2026-12-17. Step 4 of `docs/WORKFLOW.md`.
Reviewed: `bug/history-hidden-inspector`, `695de245..9fb1de26` (one commit).
Build and tests: `swift build --build-tests` clean, and clean with no warnings
on a rebuild of the changed files in a scratch copy. `swift test --skip-build
--filter PhotoAppTests`: "Test run with 85 tests in 14 suites passed after
8.593 seconds". `HistoryPanelTests`: 30 of 30 runs passed. The new test fails
on the unfixed code (`Sources` from `origin/develop`, test kept, scratch
copy): "Time limit was exceeded: 60.000 seconds", waiting at line 108. The
full suite was not run (only `Sources/PhotoApp` and one test file changed).

## Verdict

The fix is right and ready for QA after one test change. The observation
loop cannot miss a change, cannot loop, keeps nothing alive, and with the
inspector shown it behaves and costs the same as before. C1: the
cancellation that keeps an older read from overwriting a newer one is what
prevents the issue's second symptom (stuck "loading" on the previous photo's
entry), and no test pins it. A mutation run that removes it keeps every test
green.

## Findings

| # | Severity | Where | Finding | Failure | Rule |
|---|---|---|---|---|---|
| C1 | Should fix | `Sources/PhotoApp/Model/HistoryPanelModel.swift:148`; `Tests/PhotoAppTests/LibraryPanelTests.swift:116` | No test checks that a target change cancels the read for the previous target. `read` has no other guard: it keeps whatever it read unless its task was cancelled. | Mutation run in a scratch copy: I deleted `reading?.cancel()` from `readIfTargetChanged`, and `HistoryPanelTests` passed 10 of 10 ("4 tests in 1 suite passed"). Without the cancel, the reads run concurrently on GRDB's reader pool, so A's read can land after B's when the person moves A → B in the loupe. The list then holds A (`list.versionID == A`), B's state is `.loading` with A's count, and nothing reads again until the next change, because `requested` already says (B, r). That is the symptom #415 reports for presets on a second photo. The same applies to two quick edits on one photo, where the list is left one entry behind. Fix, about 5 lines: make `reading` `private(set)` (it stays `@ObservationIgnored`). In the new test, take `let readForA = try #require(model.history.reading)` before `library.open("B.JPG")` and `#expect(readForA.isCancelled)` after `waitUntil { labels(b) != nil }`. Optionally do the same around B's second edit. A finished task still reports `isCancelled == true` once cancelled (checked with a small `swiftc -swift-version 6` probe), so this does not depend on timing. | `docs/WORKFLOW.md` step 3 (tests for what the change does); the same gap as #404's C1 (`split-library-model/code-review.md`) |
| C2 | Nit | `Tests/PhotoAppTests/LibraryPanelTests.swift:129` | The last `waitUntil` is already true when it is reached: the list is kept in the grid, so it returns at once and does not show that coming back to the loupe reads again. The comment says only that the list shows again, which the test does check. To make it check the read on return, change B in the grid first (a revision bump while the target is nil) and wait for that entry back in the loupe. Otherwise drop the wait. | No wrong result today: `readIfTargetChanged` records `(nil, r)` in the grid, so the return differs and reads. The wait just tests nothing. | — |

## Questions

None.

## Checked and fine

- **No missed change.** `withObservationTracking` fires once, on `willSet`. The re-arm runs in a later main-actor job, after the setter has finished, and reads the current values. A change made between the `onChange` and the re-arm is therefore picked up by the re-arm's own read. Several changes in that gap give one read of the latest target.
- **No loop, no idle reads.** The tracked reads are `revision` on the panel model and `mode`, `review`, `focusIndex` and `itemsRevision` on `LibraryModel` (the last two only in the loupe, because `mode` short-circuits). Inside the apply closure the code writes only `@ObservationIgnored` state (`requested`, `reading`), so it never re-triggers itself. Re-arms with an unchanged target stop at `target != requested` and start nothing. Each `itemsRevision` bump in the loupe costs one main-actor hop and no read.
- **Swift 6.** `onChange` is `@Sendable`: it captures `[weak self]` of a `@MainActor` class and hops with `Task { @MainActor in … }`. The read `Task` inherits main-actor isolation. `catalog.editHistory` runs in GRDB's async `read`, off the main thread, as one indexed `SELECT id, label, createdAt` (`editHistoryListSQL`) that reads no snapshots. There is no `@unchecked Sendable` or `nonisolated(unsafe)`, and the build has no warnings.
- **Retention.** `library` is weak, `LibraryModel` owns `history`, and both closures (the observation handler and the read task) hold `self` weakly, so nothing forms a cycle. A read in flight holds the panel model, not the `LibraryModel`, and only for the read itself. The chain is armed once, from `history.library = self` at the end of `LibraryModel.init`, after every stored property is set. Once the models are gone it runs no more reads.
- **Read ordering.** All reads land on the main actor and check `Task.isCancelled` before they write `list`. A cancel issued before an older read resumes always wins. `load(forVersion:)` cancels a model read already under way, and any read started after it is newer data.
- **Same rule as the view's task.** The target is the focused photo in the loupe outside review, or nil (no read, list kept). Comparison is not part of the target, as before. Grid, review and no photo read nothing. Returning to the loupe reads again, because `(nil, r)` was recorded. Revert, undo and redo (`apply`, `applyVideoStack`, `registerEditStacksUndo`) and `finishRestore` (#399) all call `historyChanged()` once the write has landed. Videos (#368) use the same read.
- **Inspector shown.** `HistoryPanel` is in the inspector under both tabs and whether expanded or collapsed (`InspectorView.swift:48`), so with the inspector shown the old task already read on every write and focus move. The new code reads at the same moments. What is new is that it also reads while the inspector is hidden, which is the fix: one cheap read per committed write or focus move, only in the loupe.
- **The new test.** It fails on the unfixed code for the stated reason (no window, so nothing ever read the list). Its waits read `history.list`, which is tracked, so they wake on every change, and the one-minute limit bounds them. Determinism: 30 of 30 `HistoryPanelTests` runs here and 30 of 30 in `status.md`, 60 in all, which rules out a flake rate of about 1 in 20 at roughly 95%. Structurally it waits on the model's own observed changes, not on a clock, and the last read started always wins.
- **Existing History tests** now race the model's own reads with `load`. `load` cancels the reads under way, and a read started later reads the same or newer catalog state, so the outcomes hold. In the failed-read test, a read started late would fail the same way.
- **The view.** `Reload` and `.task(id:)` are removed cleanly, and `history wait` in the debug script still works (it polls `list.versionID`).
- **CLAUDE.md.** There are no new strings, brand values, dependencies, migrations, rendering or sidecar changes. Undo and `persist` are untouched.

## Not filed

- `library`'s `didSet` starts a new observation chain on every assignment, and an earlier chain is never stopped. It is assigned once, so nothing goes wrong today.
- The doc comment on `read` ("keeps them if the focus has not moved on") describes what the cancellation achieves, not a check that `read` makes itself. It predates this change.
- The panel's two `.onChange` handlers that clear `wantsKeyboard` can be dropped while the inspector is hidden. The engineer already noted this in `status.md`, and it is harmless.

## Follow-up

### Second pass

Date: 2026-12-17. Reviewed: `a552e81c..8cde46b0` (one commit, `8cde46b0`),
and the whole branch once more (`origin/develop..8cde46b0`). Build and tests:
`swift build --build-tests` clean, and no warnings on a rebuild of the two
changed files in a scratch copy. `HistoryPanelTests`: 30 of 30 runs passed
("4 tests in 1 suite passed", about 0.27 s each). `swift test --skip-build
--filter PhotoAppTests`: "Test run with 85 tests in 14 suites passed after
8.774 seconds". The full suite was not run (one access level and one test
changed).

The commit changes only `HistoryPanelModel.swift` (one line: `reading` is
now `@ObservationIgnored private(set)`), `LibraryPanelTests.swift` (the
#415 test) and `status.md`. No other behavior changed.

| # | Result | Commit | Evidence |
|---|---|---|---|
| C1 | Fixed | `8cde46b0` | The test takes `model.history.reading` before `library.open("B.JPG")` and expects it cancelled once B's list is in. I ran the mutation in a scratch copy (`reading?.cancel()` removed from `readIfTargetChanged`, the one in `load` kept). `HistoryPanelTests` failed 3 of 3 runs: "Expectation failed: readForA.isCancelled" at line 120. With the source restored it passes. The check is not vacuous. `library.open` (`AdjustmentEditorTests.swift:233`) selects and follows the photo and never calls `history.load`, so nothing else cancels that task. It does not depend on timing either. The cancel runs in the same synchronous `readIfTargetChanged` call that starts B's read, so it has happened before `labels(b) != nil` can be true, and a cancelled task keeps `isCancelled` after it finishes. It cannot hang: `#require` throws at once if `reading` were nil, and the wait before the check is bounded by the test's one-minute limit. |
| C2 | Fixed | `8cde46b0` | B is now changed in the grid (`changeAdjustments(ofVersions: [b], actionName: "Vibrance")`, which bumps `revision` inside its `persist` step while the target has no photo). The test then waits for "Vibrance, Saturation, Exposure" back in the loupe. Nothing reads in the grid (`targetVersion` is nil there), so only a read after the return can satisfy the wait. A test mutation in the scratch copy (the `model.mode = .loupe` line removed) failed at the time limit: "Time limit was exceeded: 60.000 seconds" (60.137 s in all), waiting at line 141. So the wait is no longer true on arrival, and it is bounded. |

Determinism: there is structural evidence (above), and the new lines passed
30 of 30 runs here plus 30 of 30 in `status.md`, 60 in all.

Whole branch, read again: nothing new to report. Three things were worth
checking:

- `load(forVersion:)` is now called only by tests. Sources have no caller,
  and the debug script's `history wait` polls `list.versionID`. It cancels
  the model's read but leaves `requested` as it was. In
  `aListIsKeptForThePhotoItWasReadFor`, a model read started after a `load`
  can only be for the focused photo A at an unchanged revision, and the
  later `load` calls cancel it. The final `load(b)` therefore stands: no
  new target arrives after it, because every write was settled first.
- `historyChanged()` runs inside the `persist` step for editor writes
  (`AdjustmentEditor.swift:1096`), batch changes and undo
  (`AdjustmentActions.swift:190, 220`). `settle()` therefore returns after
  the revision bump, and the waits that follow are not racing a write still
  under way.
- `private(set)` on an `@ObservationIgnored` property of an `@Observable`
  class compiles cleanly and exposes nothing writable.

Not filed (second pass): the engineer's note in `status.md` that "the grid
reads nothing" is not pinned by a test still stands. A read that does not
happen gives no event to wait for, and the rule is unchanged from the
view's task, which the first pass checked by reading.

Verdict: C1 and C2 are fixed and no findings are open. Ready for qa-tester.
