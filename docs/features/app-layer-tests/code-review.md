# App-layer tests (layer 1): code review

Owner: code-reviewer. Date: 2026-12-14. Step 4 of `docs/WORKFLOW.md`.
Reviewed: `feature/app-layer-tests`, 66d34d1..eb1705f (5262a4d, eb1705f; both
signed). Layer 1 only (model tests); layer 2 (debug script, pre-push hook) is
out of scope by design.
Build and tests: `swift build --build-tests` clean. `swift test --filter
PhotoAppTests` 30 of 30 passed (Swift 6.4.2), 17 tests each, 1.14 to 1.27 s.
Under Xcode 26.3 (`--scratch-path .build-xcode26.3`) 5 of 5 passed. One full
`swift test`: 2142 PhotoCore tests passed (1 known issue, #346) and the 17
new ones, 126.8 s wall; no signal 11 (#77).

## Verdict

Ready for QA once C1 and C2 are fixed. The harness is sound and safe. No
path reaches the real library, the Keychain, Photos or the network.
`waitUntil` is correct under Swift 6. Most tests fail when the behavior they
name breaks. Two claims are stronger than their tests, though: the undo-order
tests catch a reordered write chain only some of the time (C1), and the
move-to-another-photo test checks the crop session and the selected mask
without ever creating them (C2). Both are small fixes in the test files.

## Findings

| # | Severity | Where | Finding | Failure | Rule |
|---|----------|-------|---------|---------|------|
| C1 | Should fix | `Tests/PhotoAppTests/CullingUndoTests.swift:86-99`, `:55-82`; `AdjustmentEditorTests.swift:88` | The ordering tests catch a reordered write chain only by chance. In `undoAndRedoQueuedBackToBackLandInOrder`, the writes are 2, 5, 2 (undo), 0 (undo), 2 (redo). The expected end value 2 comes from three of the five writes, so a chain that runs them in another order still ends on 2 in about 3 of 5 orderings. `undoStepsLandInTheOrderTheyWereMade` settles before each undo, so its undos can't be reordered at all. Only its first three writes can, because `setCulling` writes the whole rating, flag and label triple. `undoAndRedoOfAnEditReachTheCatalog` counts six History entries but never checks their order. | Mutation A, in a scratch copy: `WriteChain.enqueue` runs each write in its own `Task` after a random 0 to 30 ms delay, and `tail` still waits for all of them, so `settle()` still works. Over 10 runs of the suite, test 4 failed 6 times, test 3 6 times, test 6 6 times and test 9 5 times. A run with every ordering test passing therefore has a real chance against a chain that doesn't keep order. `status.md` says these tests show the chain "runs them in the order they were asked". **Fix:** in test 9, check the History labels in order (`Exposure`, `Contrast`, `Undo Contrast`, `Undo Exposure`, `Redo Exposure`, `Redo Contrast`). That catches any reordering of the editor's writes every time. Or, in test 3, queue the three undos with no `settle()` between them: the end state (unrated, no flag, no label) is then written only by the last write. | `CLAUDE.md` Undo ("an undo runs after the change it reverses"); the test must fail without the behavior |
| C2 | Should fix | `Tests/PhotoAppTests/AdjustmentEditorTests.swift:140`, `:142` | `movingToAnotherPhotoLeavesNothingOfTheOneBefore` expects `cropSession == nil` and `selectedMaskID == nil` after the move, but the test never starts a crop or selects a mask, so both are nil whatever `follow` does. `status.md` (test 11) lists "no crop session … no selected mask" as checked. | Mutation C: `follow` no longer calls `endCrop(save: true)`, and `finishSession` no longer clears `cropSession` or `selectedMaskID`. The test still passes (run in a scratch copy). A crop left open across a move, or never saved on a move, would not be caught. **Fix:** call `editor.beginCrop()` and select a mask before `follow(b)`, and also check that the crop was saved to A, since `follow` saves it; or remove the two expectations and the claim. | The test must fail without the behavior; `docs/WORKFLOW.md` Determinism and test claims |
| C3 | Nit | `Tests/PhotoAppTests/Support/ScratchLibrary.swift:126-130`; `status.md` Determinism | "The `.timeLimit(.minutes(1))` bounds a wait that never ends" holds only for `waitUntil`, which checks for cancellation. When the limit passes, Swift Testing cancels the test's task but still waits for it to return. `settle()` uses a continuation with no cancellation handler, so a write chain that never ends hangs the whole run. | Probe in the scratchpad: a `@MainActor` suite with `.timeLimit(.minutes(1))` whose test awaits a continuation that is never resumed was still running, with nothing printed, when it was killed at 120 s. **Fix:** correct the sentence in `status.md` and the doc comment, or resume `settle()` on cancellation the way `waitUntil` does. | `docs/WORKFLOW.md` Determinism claims |
| C4 | Nit | `Tests/PhotoAppTests/Support/EventUndoManager.swift:1-13` | The harness matches AppKit's grouping for registrations made synchronously in one event (every current test). It differs for registrations made later, after an `await`. Here, a group opened outside `inEvent` stays open until the next `inEvent`, `undo` or `redo`, so two such registrations from one action become one undo step. AppKit's `groupsByEvent` closes each one's automatic group at the end of its own run-loop pass, so the app has two steps. | Example: an action whose `Task` registers undo twice, across two awaits (paths that register after an await include History revert, `AdjustmentEditor.swift:1139-1166`, and the measuring paste). A test asserting "one undo step" passes, while in the app one Undo reverses only half. No current test does this. **Fix:** say so in the type's comment and in "How to add a test": actions that register after an await are not modeled. | Undo ("each step records exactly what it changed") |

No Must fix (Blocker) findings.

## Questions

None for the designer or product manager: this is a Task with no PRD.

## Checked and fine

- **Mutations** (a scratch copy of the tree under the scratchpad, restored
  after each one; nothing in the worktree changed):
  - Mutation A (the write chain reordered): see C1. At least one test failed in each of the 10 runs.
  - Mutation B (a drag's `.changing` moves become the undo target, `committed = next`): `aGestureSavesOnceAsOneUndoStep` failed 3 of 3 (`savedAdjustments` checked during the drag).
  - Mutation C: see C2.
  - The engineer's seven mutations (M1 to M7) were not re-run. Their targets were read and match the assertions that would catch them.
- **Save once per gesture** (test 8): checks the write-chain count and the
  undo registration count before and after the release, so a save or a
  registration on `.changing` fails it. Not vacuous.
- **Last frame becomes the preview** (test 10): `showsLive` turns off in
  `seedPreviewIfRendered` right after the memory insert. The other paths
  that clear it (`showsOriginal`, `endPreview`, the overlay restore) are not
  taken, and the test also checks `memoryCachedImage`.
- **`waitUntil`** (`Support/Waiting.swift`):
  - The first check and the observation registration run in one synchronous main-actor slice (`withTaskCancellationHandler` and `withCheckedContinuation` run their bodies without suspending), so no change between them is missed.
  - `onChange` fires on `willSet`. The re-check runs after the setter, because every observed model is `@MainActor`.
  - A cancellation before `set` is handled by `OneShot`'s `fired` flag.
  - Every waited condition reads a tracked property: `itemsRevision`, `state`, `histogram`, `cameraMatteSurvey`, `showsLive`, `isLoading`, `photoLibraryChosen`, `names`, `runs`, and `slot` (a stored struct on `@Observable PublishModel`). So `!isPublishing && …`, which short-circuits, still wakes.
  - `ScratchLibrary.reload()` can't return on an older reload: `reloadItems` cancels the previous task, which stops at `WriteChain.read`'s cancellation checks.
- **Determinism**: nothing passes or fails on time. The model's 150 and
  250 ms timers only decide when a waited-for state comes, never whether.
  - My count: 30 filtered runs (default toolchain), 5 under Xcode 26.3 and 1 full run, all clean. With the engineer's 54, about 90 clean runs, which rules out a flake rate of about 1 in 30 or worse at roughly 95%.
  - Structural argument (`docs/WORKFLOW.md`): each test has its own folder, catalog, lock, model, `EventUndoManager` and `PublishModel` with its own suite. The suites are `@MainActor`, so tests interleave only at awaits.
  - What they share in one process: `UserDefaults.standard` (the runner's domain, with the keys that matter pinned), `CameraMatteStore.shared` (keyed by files in per-test folders), and the publish temporary base (one locked folder per process).
- **Preference pinning**:
  - `setVolatileDomain(_:forName: UserDefaults.argumentDomain)` works and is exercised: `~/Library/Preferences/swiftpm-testing-helper.plist` already holds `browser.groupPairs = false` (written by test 7), and test 6's `#expect(model.groupPairs)` passes.
  - Replacing the argument domain doesn't affect `LaunchOptions`, which reads `CommandLine.arguments`.
  - No PhotoCoreTests suite reads `UserDefaults.standard`, so sharing a process with them under Xcode 26.3 is safe.
  - The pinned values are valid (`SidebarSelection(storageKey: "all")`; `SourceViewSettingsStore` reads `data(forKey:)`).
- **Safety**:
  - `make` runs `try #require(model.remoteKeyStore is InMemoryKeyStore && model.publish.photoLibrary == nil)` before the undo manager is set, the import runs or any test body starts. It fails the test (recorded issue plus throw).
  - Building the model before the check has no Keychain or Photos side effect: `KeychainKeyStore.init` only stores a service name, `SystemPhotoLibrary` has no stored state, and `RemoteKeyStores` and `photoLibraryForLaunch` read only `Bundle.main` and `CommandLine`.
  - The metadata reader is ImageIO only (no ExifTool process), and the import is in place in a new temporary folder.
  - No server rows exist, so `PublishModel` has nothing to contact. The publish tests use `FakePhotoLibrary`.
  - `close()` releases the lock, and `LibraryLock.deinit` releases it on a failed `make`. 0 `PhotoAppTests-*` folders were left in `$TMPDIR` after 36 runs.
  - `PublishJob.removeLeftovers()` in each model's `init` removes only ended launches' folders in the shared publish base, the same as any app launch.
- **Project rules**:
  - Swift Testing only.
  - No new dependency: the target depends on `PhotoApp`, `PhotoCore`, `PhotoUI` and `PhotoFixtures`; `Synchronization` and `Observation` are in the standard library.
  - No brand values in the new files.
  - No UI literals in `Sources/`, so the String Catalog is unaffected.
  - No `CommandEnvironment(` construction (`HermeticCommandTests`).
  - The `Package.swift` change is the 4-line test target alone. `PhotoApp` gets no new settings, and release builds don't compile executables for testing.
- **`EventUndoManager`** for synchronous actions:
  - Registrations in one `inEvent` form one step, and events with none leave none, as `groupsByEvent` does.
  - `undo`/`redo` close the event group first, as AppKit does at grouping level 1, and registrations made during them go into the undo manager's own nested group.
  - Overriding `__registerUndoWithTarget` depends on the Foundation overlay. If it were ever bypassed, a level-0 registration with `groupsByEvent` off raises an exception and the registration counts fail, so it would fail loudly, never silently pass.
- **Unchanged production code**: `git diff 66d34d1...eb1705f -- Sources Scripts` is empty.

## Not filed

- Each publish test leaves an empty `PhotoAppTests.publish.<uuid>.plist` in
  `~/Library/Preferences` (172 there now). `removePersistentDomain` empties
  the domain but cfprefsd keeps the file. `PresetsViewChoiceTests` already
  does the same, so this is the existing pattern; it is clutter, not a
  failure.
- Test writes reach the runner's own domain (`swiftpm-testing-helper`:
  `browser.groupPairs`, `edits.lutCollection`). They are harmless because the
  pinned keys mask them. The engineer's proposed `defaults:` parameter on
  `LibraryModel` would remove this when `LibraryModel` is split.
- Test 8 checks that one undo empties the undo stack, not that it restores
  the catalog. Test 9 covers undo reaching the catalog, so this is not a gap
  in the suite.
- The editor reads `SyntheticDNG`'s 96 × 64 file with `isRaw` false (already
  in `status.md`'s Not filed).

## Follow-up

Second pass, 2026-12-14: `3fec2c1..47a9e3e` (one commit, signed; only
`Tests/PhotoAppTests/` and `status.md`). The new test files were read in full.
Mutations were re-run in a scratch copy of the tree at `47a9e3e`, restored
after each one; the worktree was never edited.

| # | State | Commit | Evidence |
|---|-------|--------|----------|
| C1 | Fixed | 47a9e3e | Under mutation A, 20 runs: test 9 (`undoAndRedoOfAnEditReachTheCatalogInOrder`) failed 20 of 20, test 3 20 of 20, test 4 15 of 20, test 6 14 of 20, test 11b 3 of 20. Test 9's check is structural. Its six writes each get a distinct History label, and the list is `ORDER BY id` (`EditHistory.swift:61`), so any other order of the editor's writes fails it. Test 3's catalog end state is written only by the last undo, so it fails whenever that undo doesn't run last. Pointing to test 9 for the every-time order check is right. Test 4's comment is not quite accurate (C5). |
| C2 | Fixed | 47a9e3e | New test `movingToAnotherPhotoSavesItsCropAndDropsTheMask` failed 3 of 3 under mutation C, on five expectations: crop session left, mask still selected, no Crop undo step, crop not saved, and the undo then removing the mask. The split lost no coverage. Test 11 dropped only the two vacuous lines; `beginCrop` turns off Edit Spots and Show Original (`AdjustmentEditor.swift:1842-1843`), which is why they can't share one test. The new test waits on observed state only: `maskFrameSize` is set in the same main-actor slice as `histogram` (`:1719`, `:1727`), and `cropSession` with `cropImage` together (`:1857-1860`). |
| C3 | Fixed | 47a9e3e | `awaitCompletion` sets the continuation before calling `start`. `OneShot`'s `fired` flag makes a second `done()`, or a `done()` after cancellation, do nothing, and an already-cancelled task resumes at once. A probe in the scratchpad used the branch's `Waiting.swift`: a test whose completion never came ended at its 1-minute limit (64 s, both issues recorded). A test that called `done()` twice in a row did not trap, though a `CheckedContinuation` resumed twice traps. A task cancelled on entry returned false with its issue. `status.md`'s Determinism paragraph is now accurate: it says `.timeLimit` bounds `waitUntil` and `settle()` only, and not an `await` on the model's own async methods. |
| C4 | Fixed | 47a9e3e | The type's comment and "How to add a test", 3, now describe what `EventUndoManager.swift` does. A group opened outside `inEvent` stays open until the next `inEvent`, `undo` or `redo` (`openEventGroupIfNeeded`, `endEvent`), so two registrations made after an await merge. |

New finding:

| # | Severity | Where | Finding | Failure | Rule |
|---|----------|-------|---------|---------|------|
| C5 | Nit | `Tests/PhotoAppTests/CullingUndoTests.swift:84-88`; `status.md` test 4 | Test 4's comment says "An undo or a redo always writes a state an earlier write wrote, so no choice of values makes the end state come from one write only". That is false for an undo back to the starting state, which no earlier write wrote. Test 3's comment, two tests up, relies on exactly that ("the third undo's"). | Example: rating 2, rating 5, undo, redo, undo, undo gives writes 2, 5, 2, 5, 2, 0. The end state (unrated) is written by the last write only. Coverage is unaffected (test 9 is the every-time check), so this is wording only. **Fix:** say "a redo, or an undo to a state other than the first", or say the test ends on a redo on purpose. | Test claims must be accurate |

**Also checked:**
- No production change: `git diff 3fec2c1..47a9e3e -- Sources Scripts Package.swift` is empty.
- No sleep, clock or `asyncAfter` in `Tests/PhotoAppTests`.
- `OneShot` was made internal (it was private) so `awaitCompletion` can use it. Fine.
- The test-only `Culling` struct shadows no production type.
- Test 9 dropped its checks of the catalog after each undo. Test 12 still checks an undo reaching the catalog for the open photo (B) and for one no longer open (A), so the suite lost no coverage.

**Runs:**
- `swift build --build-tests` clean on both toolchains.
- `swift test --filter PhotoAppTests`: 20 of 20 passed (18 tests each) with Swift 6.4.2, and 10 of 10 under Xcode 26.3.
- One full `swift test`: 2142 PhotoCore tests passed (1 known issue, #346) and the 18 new ones, 133 s wall. No signal 11.
- No `PhotoAppTests-*` folder was left in `$TMPDIR`.

**Determinism:** with both passes counted, about 120 clean runs of the suite across both toolchains and the engineer's runs. That rules out a flake rate of about 1 in 40 or worse at roughly 95%, beside the structural argument above.

**Verdict:** C1 to C4 are fixed. C5 is a wording Nit for the engineer to fix or drop, with no second pass needed for it alone. Ready for qa-tester.

### Third pass

Third pass, 2026-12-14: `be35586..b5e6cd0`. 2bd571f is C5, comment and
`status.md` wording only. b5e6cd0 adds a new test for QA's Q1 and
`Support/MemoryDefaults.swift`. The test diff, `MemoryDefaults.swift`,
`PublishModel`'s uses of its defaults, and the `status.md` changes were read
in full. Mutations were run in a fresh scratch copy of the tree at
`b5e6cd0`, restored after each one; the worktree was never edited.

| # | State | Commit | Evidence |
|---|-------|--------|----------|
| C5 | Fixed | 2bd571f | Test 4's comment (`CullingUndoTests.swift:84-89`) and `status.md` are now true. The 12 writes are 1, 2, 3, 4, 3, 2, 1, 0, 1, 2, 3, 4, so the end value 4 comes from 2 of them (the fourth rating and the last redo). Test 3 is correctly named as the test that ends on a state only its last write produces. |
| Q1 (QA's; confirmed here) | Fixed | b5e6cd0 | New test `aChangeToPhotosWithDifferentValuesKeepsEachOnesOwn` (`CullingUndoTests.swift:127-169`). Mutation Q-A, QA's (`applyCulling`'s `persist` writes only `groups.prefix(1)`): the new test failed 3 of 3, at the catalog checks after the change, after the undo and after the redo, and no other test failed. Mutation Q-B (the undo closure gives every photo the previous values of the lowest version id): the new test failed 2 of 2, on screen after the undo and in the catalog. The waits are deterministic: only `settle()` and synchronous reads. Selecting all three with `setFocus(0)` and `setFocus(last, extend: true)` doesn't depend on the list's order, and auto-advance is pinned off, so the per-photo setup can't move the focus. |

**`MemoryDefaults`** (`Support/MemoryDefaults.swift`):
- **What `PublishModel` uses.** It calls only `string(forKey:)` (`PublishModel.swift:305`, `:533`) and `set(_: Any?, forKey:)` (`:545`, `:1121`, `:1140`). Its `defaults` is `private` and is passed to nothing else. There is no `register`, KVO or `@AppStorage` use. Both methods are overridden, so what the tests exercise never reaches a real domain.
- **Probe of the other methods** (a binary of my own linking the branch's file, run with `-probeKey 7` so a value existed only in the process's volatile argument domain):
  - Typed getters it doesn't override (`float`, `stringArray`, `url`) and KVC `value(forKey:)` go through the overridden `object(forKey:)`, so they return nil and nothing falls through.
  - Setters it doesn't override (`set(Float)`, `set(URL)`) go through the overridden `set(_:forKey:)`. The values landed in memory, `UserDefaults.standard` didn't see them, and no plist was created.
  - `dictionaryRepresentation()` does fall through: it returned the argument domain's `probeKey`, so it reads the process's standard search list.
  - `register(defaults:)` falls through too: the registered value is invisible to `MemoryDefaults`' own reads and visible to `UserDefaults.standard` (registration domain, in memory).
  - Not probed: the domain-level methods (`setPersistentDomain`, `removePersistentDomain`, `addSuite`). They act on CFPreferences directly.
  - With no bundle identifier, the standard search list is the test runner's domain and the global domain, never the app's, so even these paths can't touch the app's preferences.
  - None of this is used today, so it is a documentation Nit (C6).
- **Concurrency.** The `@unchecked Sendable` reason holds: the only added state is the dictionary, guarded by an `NSLock`. Each fixture makes its own instance, so parallel tests share nothing.
- **Test 14's new assertions** (`PublishModelTests.swift:33-36`) show the model's writes reach it: the instance starts empty, and only the model writes `lastServerKey` and `photoLibraryChoicesKey`. If the model wrote to `.standard` instead, both would fail.
- **Cleanup.** No `PhotoAppTests.publish.*` file is in `~/Library/Preferences` after this pass's runs (count 0).

New findings:

| # | Severity | Where | Finding | Failure | Rule |
|---|----------|-------|---------|---------|------|
| C6 | Nit | `Tests/PhotoAppTests/Support/MemoryDefaults.swift:9-12`, `:20-22`; `status.md` ("never reads or writes disk", "nothing reaches cfprefsd") | Two claims in the comments are wrong. "Nothing falls back to the process's standard domains" is false for `register(defaults:)`, `dictionaryRepresentation()` and the persistent- and volatile-domain methods. "A suite named after nothing on disk" is also wrong: `init(suiteName: nil)` is the standard search list. | Shown by the probe above: `dictionaryRepresentation()["probeKey"]` returned the argument domain's 7, and a `register(defaults:)` value was seen by `UserDefaults.standard` and not by `MemoryDefaults`. A future model that registers its defaults would read nil from this class while the app reads the registered value. **Fix:** name the methods that are not supported. Better, override `register(defaults:)` and `dictionaryRepresentation()` (into or from `values`) so the class is closed. | Test claims must be accurate |
| C7 | Nit | `docs/features/app-layer-tests/status.md:12-13` | The status line still says "Next: code-reviewer's second pass (on opus), then qa-tester". QA and the second pass are done. | It names the wrong next step. **Fix:** "Next: code-reviewer's third pass, then the owner's sign-off", or whatever the main session decides. | `docs/WORKFLOW.md` (status kept current) |

**Also checked:**
- No production change: `git diff be35586..b5e6cd0 -- Sources Scripts Package.swift` is empty, and `lastServerKey` and `photoLibraryChoicesKey` were already readable from the tests.
- No sleeps or clocks in `Tests/PhotoAppTests`.
- No warnings from `Tests/PhotoAppTests`: the test files were touched and recompiled in the scratch copy.

**Runs:**
- `swift build --build-tests` clean on both toolchains.
- `swift test --filter PhotoAppTests`: 10 of 10 passed with 19 tests each (Swift 6.4.2), and 5 of 5 under Xcode 26.3.
- No full `swift test` this pass: only test files changed since the full run in the second pass, and nothing here gave a reason to repeat it.

**Verdict:** C5 and Q1 are fixed. `MemoryDefaults` is sound and safe for what `PublishModel` uses. C6 and C7 are wording Nits that need no further code-review pass. Ready for the next step.

---

# Layer 2, pass 1

Owner: code-reviewer. Date: 2026-12-14. Step 4 of `docs/WORKFLOW.md`.
Reviewed: `feature/debug-script-harness`, `194c49d..8840dd8` (7b42044,
2e99653, 667f3b8, 33109fe, 8ca35b8, 8840dd8; all six signed, `%G?` = G).
The diff, every changed file around its hunks, and the callers of the four
new state members were read in full. The risk area is the write chain.

Build and tests:
- `swift build`: clean.
- `swift test --filter "DebugScriptCheckTests|WriteChainTests"`: 11 of 11 runs passed (20 tests each).
- One full `swift test`: 2153 PhotoCore tests passed (1 known issue, #346) and 19 PhotoAppTests, 123 s.
- `Scripts/test-pre-push.sh`: all checks passed.
- `Scripts/test-app.sh`: 7 of 7 full runs passed (1 that built the bundle, 1 with `--keep`, 5 more with `--bundle`, run while a release build ran beside them), 20 to 21 s each.

Mutations: made in a scratch copy (`git archive HEAD`), never in the worktree. Each mutant's bundle was built there, and the worktree's suite was run against it with `--bundle`.

## Verdict

Not ready for QA yet, but close. Nothing is unsafe. Every launch uses a
scratch library, cleanup is tight, and the write-chain change is correct
under Swift 6. But the harness can pass when it should fail, in two ways
that nothing would show:
- The one wrong `isIdle` that gives `await writes` a false pass is not caught by the unit test or by the suite (L2-C1).
- With every `await` and `expect` turned into a silent no-op, 4 of the 5 scenarios still pass (L2-C4).

Also:
- `await render` holds before the editor has asked for its first frame (L2-C3).
- The scenarios share their master files, so the culling scenario's sidecar reaches every later scenario's library (L2-C2).

All four fixes are small and on the branch.

## Findings

| # | Severity | Where | Finding | Failure and evidence | What closes it |
|---|----------|-------|---------|----------------------|----------------|
| L2-C1 | Should fix | `Tests/PhotoCoreTests/WriteChainTests.swift:63-81`; `Sources/PhotoCore/Support/WriteChain.swift:39-43` | `idleOnlyWhenEveryWriteHasFinished` never checks `isIdle` while the **last** write runs. That is the one mistake that would give `await writes` a false pass: idle reported while a write is still running, so a relaunch reads stale data. The test holds the *first* write on a latch and leaves the second empty. | **Mutation M1:** `unfinishedCount -= 1` moved before `await work()`. `WriteChainTests` 10 of 10 tests passed. The suite on the M1 bundle (`culling editor`) passed 3 of 3: the writes take milliseconds, and `quit` sleeps 500 ms before `terminate`, so the relaunch checks pass even when `await writes` returns early. So for the relaunch checks the "500 ms in quit only delays" claim holds only while `isIdle` is right, and nothing checks that it is. | In the test, enqueue one write that opens a "started" latch and then waits on the gate. Await "started", then `#expect(!chain.isIdle)`, open the gate, `_ = await chain.settled()`, then `#expect(chain.isIdle)`. Show it fails under M1. About 8 lines. |
| L2-C2 | Should fix | `Scripts/test-app.sh:98-103` (`fresh`) | Each scenario gets its own copy of the *library*, but every copy points at the same masters in `$work/photos`. Sidecar writing is on by default (`sidecars.write`, `LibraryModel.swift:860`). So the culling scenario writes `photos/Shoot-001/IMG_00002.xmp`, and every later scenario's library finds a sidecar it never wrote. The scenarios therefore depend on their order, and a scenario run alone (`test-app.sh editor`) starts from another state than in the full run. | Seen in a `--keep` run: `IMG_00002.xmp` sits beside the shared masters after the suite. A launch on a fresh copy of the template made afterwards prints `changed on disk 0` at `await grid` and `changed on disk 1` 7 s later (`print disk`; `checkForDiskChanges` runs after 5 s). No current check reads IMG_00002 after culling, so nothing fails today. A future scenario that checks IMG_00002, or counts changed-on-disk photos or sidecars, would pass or fail depending on what ran before it. | Give each scenario its own masters. For example, `fresh` copies `$work/photos` to `$work/<name>/photos` and runs `photobench import --library-root $work/<name> --source $work/<name>/photos` (about 1 s each). Or turn sidecar writing off for the suite's domain and say that the suite doesn't cover sidecars. |
| L2-C3 | Should fix | `Sources/PhotoApp/Model/AdjustmentEditor.swift:1487-1494` with `:644`, `:660-664` | `isRenderSettled` is true in the gap between `state = .ready` and the load task's first `requestRender`, which comes after a 250 ms sleep. `.claude/rules/ui-checks.md` says `await render` means "the editor is not loading … or rendering", but here it holds before any frame has been asked for. `regionPrepareTask` (100% zoom) isn't counted either. | Probe on the branch bundle, `loupe; await loupe; await render; print viewport`, 3 of 3 runs: `renders 0 … region frame none … hist none` right after `await render`, and `renders 1 … hist <value>` 1 s later. The current scenarios don't depend on it: their next checks read the loaded values, and the edits come later. But "a live frame is of the values on screen" (`:1493`) is simply skipped there: `showsLive` is false, so the frame is never compared. A future `await render; snapshot` or a histogram check right after opening a photo would pass or fail by timing. | Hold `isRenderSettled` false until the load task has asked for its frame. For example, a flag set at `.ready` and cleared at `:664`, and on cancellation in `finishSession`. Decide whether `regionPrepareTask` counts. Or narrow the documented meaning to "after a change". |
| L2-C4 | Should fix | `Sources/PhotoApp/Model/DebugScript.swift:216`, `:308`; `Sources/PhotoImporter/ImporterApplication.swift:93`, `:116`; `Scripts/test-app.sh` (no negative scenario) | The suite has only expectations that pass, and `_ = await checks?.run(verb, rest)` silently does nothing when `checks` is nil. So nothing shows that the checker checks. One plausible route: #402 puts the debug code behind `#if DEBUG`, while the hook builds a **release** bundle. | **Mutation M2:** `checks = nil` in `startIfRequested`. launch, culling, editor and export passed. Only refusal failed, because its holder's `await file … 90` returned at once and the holder quit before the second copy started. | Fail when the checks are missing: `guard let checks else { fail(.usage("await/expect are not available in this build")) }`, in both apps. Add a `checks` scenario that asserts the failure statuses: `expect items 5` exits 1, `await loupe 1` in grid mode exits 2, `wiat` exits 64. That is three short launches, about 3 s. |
| L2-C5 | Nit | `Sources/PhotoCore/Launch/DebugScriptCheck.swift:60-63` | A huge time limit crashes the app instead of exiting 64. `isFinite` and `> 0` pass, then `Int64((seconds * 1000).rounded())` traps. | A probe with the same expression traps (status 133) at `1e16` and at `1e300`. So `await grid 1e300` ends in a crash and not with `FAILED`. | Cap it, for example `seconds <= 86_400`, or refuse values over a day with the usage line. Add a case to `awaitRefuses`. |
| L2-C6 | Nit | `.claude/rules/ui-checks.md:72-76`; `:60-61`; `docs/USER_GUIDE.md:2342-2343`; `DebugScript.swift:1711`, `:1742` | Documentation that doesn't match the code. | (a) The "typical check" skips `await keyboard`, which `33109fe` added so that `key` reaches the grid. Copied as written, it relies on the grid already having the keyboard. (b) "`print <query>` shows the value `expect` reads" is not true for `print items` and `print selection`: their older cases come first, so they print a list and "selection N, focus i", not the counts `expect` compares. (c) `writes` is described as "no catalog write queued or running". It covers the window's write chain and list reloads only, not sidecar sync, imports or other writers. (d) The guide says "the grid lists the library and has the keyboard", which runs `grid` and `keyboard` together. | Correct the wording. For (b), say the two exceptions, or let the query win. |

No must-fix findings.

## Questions

None for the designer or product manager (a Task, no PRD). The owner's open
questions in `status.md` (push time, windows during a push, CI) are theirs.

## Checked and fine

- **Write chain (risk area).**
  - Every exit path lowers the count. `work` is non-throwing (`persist` catches inside it), the decrement runs in the same main-actor task after `await work()`, and nothing cancels the chain's tasks. A cancelled task would still run `work` to the end and decrement.
  - A re-entrant `enqueue` from inside a write gives 1, 2, 1, 0. The new task waits on the running one's `value`, which completes only after that task's decrement.
  - `afterPendingWrites` and `settled()` see the count at zero when no write was queued meanwhile, because they await `tail.value`, which resolves after the decrement.
  - The count rises synchronously in `enqueue`, so the chain can't be idle between the call and the task starting.
  - Order, isolation and Sendable are unchanged: the class stays `@MainActor`, the task inherits it, and only an `Int` is added. `isIdle` is read only by the script.
  - The only gap is the test (L2-C1).
- **`itemsAreLoaded`.**
  - Only `reloadItems` assigns or cancels `reloadTask`.
  - With overlapping reloads, a superseded one's `defer` never sets `reloadsEnded`, whichever finishes first, and the newest sets it on every exit path: cancel, error, return.
  - The counters are `@ObservationIgnored`, so nothing redraws and nothing is added to scrolling.
  - Mutation reasoning: dropping the "ended" half makes `await grid` hold at 0 items, and `launch` would fail on `expect items 6`.
- **`showsPicture(of:)`.** `show(index:)` calls `editor.follow(item)` before it sets `shownKey`, so when `await loupe` holds, the editor is already loading or ready. That is why `await render` after `await loupe` works in `editor`. Its cost is one comparison, made only by the script.
- **The sleeps, scenario by scenario.**
  - The 1 s start is always followed by `await grid`.
  - `key` is synchronous (`window.sendEvent` → `applyCulling` updates `items` and enqueues before returning). `undo` and `redo` are synchronous selectors. So the 80 ms after a key only delays.
  - `export run` waits for the export itself, so the 800 ms after `export window` and the following `await export` only delay.
  - `refusal`'s holder is polled by its printed line, not slept on.
  - The exception is the 500 ms in `quit` (L2-C1).
  - `expect preview yes` after `await render; await writes` is deterministic: `seedPreviewIfRendered` runs from whichever of the save (`showSaved`) and the render lands second. After undo, redo and relaunch it is satisfied by previews already cached or loaded by `await loupe`. That is true, but it checks little.
- **`_exit` in `fail`.** What it skips, and what that does:
  - The library lock is a `flock`, released by the kernel.
  - Committed SQLite transactions are in the WAL. A write still queued is lost, as in a crash.
  - Undo is lost. An export or merge in flight leaves its hidden partial file, as a crash would.
  - ExifTool's `sh` watchdog kills it within about 2 s (`ExifToolMetadataReader.swift:291-298`).
  - Probe, 3 of 3: a failed `expect` right after `key 3` exits 1 with the write already landed, and a relaunch opens the library (lock free) with the rating kept.
  - Against a real library it would take `--library-root` pointed at that library on purpose: a scripted launch without it is refused (`LibraryLaunchGuard`, `.scriptedLaunch`). The risk is then a crash's, not more.
  - It can't make a later scenario pass wrongly: each launch's status is checked, and a scenario stops at its first failed launch (`|| return`). The shared masters (L2-C2) are a separate matter.
- **`test-app.sh` safety.**
  - Every launch is `"$exe" --library-root "$2"` on a folder under `mktemp -d`. No `open` and no activation. The copy is re-signed ad hoc with identifier `<PRODUCT_BUNDLE_IDENTIFIER>.apptest`, read from `Branding.xcconfig`, not a literal.
  - `--bundle` only copies the given bundle, and `--keep` keeps only `$work`.
  - Each `rm -rf` and `defaults delete` is quoted and derived. `$work` is set before the trap, and an empty identifier would only target `.apptest`.
  - Processes are killed by PID from `$!`. The final `pgrep -f "$exe"` reports and kills nothing, and `$exe` is under the unique temp folder.
  - Scripted launches use `InMemoryKeyStore` and `FakePhotoLibrary`, and no server rows exist.
  - After my runs: no `.apptest` plist and no `test-app.*` folder were left (I removed my own `--keep` folder), and no process.
- **Hook.**
  - A docs-only push, `SKIP_PRE_PUSH_TESTS`, `--no-verify` and `PRE_PUSH_TEST_COMMAND` behave as before (`test-pre-push.sh`), and the SSH keep-alive is untouched.
  - A suite failure exits non-zero through `run_tests` and stops the push (checked by "failed app checks stop the push").
  - The `launchctl managername` skip can't turn a failure into a pass. It runs before anything is built or launched, prints a skip line, and fires only when the session isn't `Aqua` (this shell: `Aqua`).
  - `build/` is git-ignored, so the hook's bundle build doesn't trip the next push's untracked-files check.
- **Unknown commands now exit 64.** I extracted the top-level verbs from `DebugScript.run` and checked every live script against them: `docs/PROFILING.md:618`, `.claude/rules`, `.claude/agents`, `Scripts/`, the tests' `--debug-script` arguments and `.github/workflows` (no script). Every verb is known. Nothing reads the old "unknown command" line. Old `qa.md` and `status.md` files are records, not run again.
- **Unknown subcommands still print and go on.** No false pass in the current suite: each subcommand's effect is checked by a later `expect` or by the relaunch. If `focus IMG_00003` or `export set dest=…` silently failed, the relaunch's `adjust exposure 0.5` or the file checks would fail. Left under Not filed.
- **Comparison and parsing.**
  - Non-finite values and `-` compare as text.
  - `Double("0x6")` reads hex, which is harmless.
  - Words are split on single spaces with empty pieces dropped, so `Set  Rating` matches `Set Rating`.
  - `wait` reads the condition once more after the deadline.
  - The 10 `DebugScriptCheckTests` check behavior (read counts, statuses, messages), not just shape.
  - Not unit-tested: `DebugScriptChecks.run` and `printLine` in PhotoUI, which has no test target. The suite covers them positively only (see L2-C4).
- **Project rules.**
  - No brand value in the diff, and `.apptest` is derived.
  - No UI literals (only `print` lines). `LocalizationTests` and `BrandingTests` pass in the full run.
  - No `#if DEBUG`. The new code is in three types plus four read-only members, so #402 can separate it.
  - No new dependency. No change to `Package.swift`, `Package.resolved`, `CLAUDE.md` or `Sources/CLibRaw`. All six commits are signed.
- **Determinism.**
  - My 7 clean suite runs, the engineer's 47 and the 5 after the last source change make 59. That rules out a per-run flake rate of about 5% or worse at roughly 95%.
  - Structurally, the only timing exposure I found is L2-C3, and no current check depends on it. The unit tests are 11 of 11 here. Their structural argument in `status.md` holds: reads are counted, and only a never-holding wait's duration varies.

## Not filed

- 64 LaunchServices records of deleted suite copies (`/private/var/folders/…/test-app.*/App.app`) each claim the app's URL scheme and preset type. LaunchServices skips missing bundles: `urlForApplication(toOpen:)` for the scheme still returns `/Applications/<app>.app`. This is clutter, as with QA's copies.
- Unknown subcommands (`adjust exposre`, `export set revael=off`) still print and go on. That is a risk for future scenarios only. A wrong `reveal` would open Finder during a push, and a misspelled change followed by an `expect` of the unchanged value would pass.
- `expect preview yes` after `await loupe` is close to implied by it, since the loupe's rendition comes from the same cache. It is true, but adds little.
- `await export` after `export run` is redundant, because `export run` waits for the export itself.

## Follow-up

(Second pass, after the engineer's fixes.)

# Layer 2, pass 2

Owner: code-reviewer. Date: 2026-12-14. Reviewed: `9d953e3..46eb4ee`.
- `ce9210c`: source, tests, scripts and docs.
- `46eb4ee`: `status.md`.

Both are signed (`G`). The diff was read in full, along with the `AdjustmentEditor` load task, `finishSession` and the region-prepare paths around it.

Mutations: made in a new scratch copy (`git archive HEAD`), never in the
worktree. Each mutant's bundle was built there, and the worktree's suite was
run against it with `--bundle`.

Runs:
- `swift build`: clean.
- `swift test --filter "DebugScriptCheckTests|WriteChainTests"`: 11 of 11 runs passed.
- One full `swift test`: 2153 PhotoCore tests passed (known issue #346) and 19 PhotoAppTests, 129 s.
- `Scripts/test-pre-push.sh`: all checks passed.
- `Scripts/test-app.sh`: 10 of 10 full runs passed, 27 to 28 s each:
  - 1 that built the bundle;
  - 3 in reversed order (`export refusal editor culling checks launch`);
  - 1 with `--keep`;
  - 5 more in the default order.
  - Several ran while a release build of a mutant ran beside them.

| # | State | Commit | Evidence |
|---|-------|--------|----------|
| L2-C1 | Fixed | ce9210c | The test now holds the last write: it waits until that write has started, then checks `!isIdle` while it runs. Under M1 (count lowered before `await work()`), `WriteChainTests` fails at `WriteChainTests.swift:85` (`Expectation failed: !chain.isIdle`) and the other 9 pass. The failure is structural, not timed: under M1, by the time `lastStarted` opens, both decrements have run. I accept keeping `quit`'s 500 ms and leaving M1 to the unit test. The writes take milliseconds, so the suite could catch M1 only some of the time. The unit test is the deterministic place for it, and `status.md` now says so. |
| L2-C2 | Fixed | ce9210c | `fresh` removes and makes only `$work/<name>` and `$work/masters/<name>` (quoted; names come from the checked `scenarios` list). A failure is noted and stops the scenario (`|| return`). Cleanup still removes `$work` whole. After a `--keep` run, the only sidecar is `masters/culling/Shoot-001/IMG_00002.xmp`; `photos/` and the other six master folders have none. Order: 3 reversed runs passed. `${only:-$scenarios}` expands to separate words in zsh (checked), and an unknown name still exits 64. |
| L2-C3 | Fixed | ce9210c | See the notes below the table. |
| L2-C4 | Fixed | ce9210c | Both apps call the static `DebugScriptChecks.run`, which ends the run with 64 and `<verb>: checks are not available in this build` when there are no checks. **M2** (`checks = nil`): all 6 scenarios fail, each with exit 64 and that line. In `checks`, the unknown-command launch exits 64 but still fails its message check ("an unknown command doesn't say so"), so the scenario can't pass on a 64 from another cause. **M2b** (the guard made a silent `return`, with M2 kept): `checks` fails (`checks-expect: exit 0 (want 1)`, `checks-await: exit 0 (want 2)`), and so does `refusal`. The other four pass, as expected, since their own checks are all positive. The `checks` scenario is deterministic: in grid mode `await loupe 1` can never hold, and `expect items 5` reads 6 after `await grid`. Each status is tied to its exact `FAILED` line (`grep -F`). Exit 1 and 2 come only from `.expectation` and `.timedOut`, and the launch guard's statuses are 75, 73 and 65. |
| L2-C5 | Fixed | ce9210c | `seconds <= 86_400` before the conversion: `86400 * 1000` fits `Int64` easily, and the message names the range. The tests add `86400` (accepted) and `86400.5`, `1e16`, `1e300`, `inf` and `nan` (refused, `EX_USAGE`). |
| L2-C6 | Fixed | ce9210c | (a) The typical check has `await keyboard`. (b) `print items` and `print selection` are documented as exceptions in `ui-checks.md`, the `DebugCheckCommands` header and `status.md`. Keeping their lines is reasonable: older QA scripts read them. (c) `writes` is described as the window's write chain and list reloads, not sidecar sync, imports or exports. (d) The guide lists `grid` and `keyboard` separately. |

**L2-C3 in detail.** The new state is set and cleared correctly, and changes nothing a user sees.
- **Only reader.** `loadAwaitingFirstFrame` is read only by `isRenderSettled`, so nothing users see changes. The cost is one `Int` set per photo opened, nothing per live frame.
- **Where it is set.** Only inside `writes.read`'s `apply`, next to `state = .ready` (`:652-653`).
- **Every path that sets it reaches the `defer` (`:668`).**
  - `read` cannot throw once `apply` has run: it returns right after.
  - The cancel and error `catch` paths return before `defer`, but only on paths where `apply` never ran, so nothing was set.
  - After the `defer`, every exit clears it: the guard (`:669`), the cancelled sleep (`:673`), and the end after `requestRender` (`:674`). It clears after the request, so `pendingRender` is already set and there is no gap.
- **Moves and reopens.** `finishSession` clears it. The load numbering keeps an old load's `defer` from clearing a newer load's flag when a photo is left and reopened.
- **`regionPrepareTask`.** Every path in `runRegionPrepare`, the scheduled task's guard path, `setLoupeViewport(nil)` and `finishSession` sets it back to nil (unchanged code).
- **Probe 1** (branch bundle, 3 of 3): `loupe; await loupe; await render; print viewport` gives `renders 1 … hist <value>`. Before the fix it gave `renders 0 … hist none`.
- **Probe 2** (3 of 3, all exit 0, no timeout): `await render` holds each time across these steps:
  - three loupe moves in a row (`key right; key right; key left`), so loads were cancelled;
  - `zoom` to 100%, which starts the region prepare;
  - `adjust exposure 0.3`;
  - `grid`;
  - `loupe; key right; grid; loupe`, so a load was left and reopened.
- **Not caught by the suite.** Taking `loadAwaitingFirstFrame` out of the guard would not fail the suite, since no scenario checks a frame right after opening a photo. The fix is a correctness fix of the condition, shown by the probes. That is acceptable.

**New findings:** none. Also checked:
- **The new launches.** The `checks` scenario's three launches and the per-scenario imports pass `--library-root` under `$work`, never use `open`, and leave nothing behind. After my runs: no `.apptest` preferences, no process, and no `test-app.*` folder (I removed my two `--keep` folders).
- **`-h`.** It prints the whole new header (`2,22p`).
- **Time.** The suite went from about 21 s to 27 to 28 s: six more `photobench import` runs and the `checks` scenario's three launches. The hook's diff is unchanged in this pass, and `test-pre-push.sh` passes.
- **Determinism.** In this pass:
  - Suite: my 10 runs and the engineer's 12 make 22 clean runs on the fixed bundle, which rules out a per-run flake rate of about 13% or worse at roughly 95%. Counting pass 1 (the scenarios that were already there are unchanged), the total is about 80.
  - Structural: the new waits read state that is set and cleared in the same main-actor slice as the work they stand for, and the `checks` scenario's failures can't come early or late.

**Verdict:** L2-C1 to L2-C6 are all fixed, with no new findings. Ready for QA.

# Layer 2, pass 3

Owner: code-reviewer. Date: 2026-12-14. Reviewed: `12da78a..7e33ea5`, one commit (`7e33ea5`, signed `G`): the engineer's fixes for QA's L2-Q1 to L2-Q3 (`qa.md`, "Layer 2"). The diff was read in full, along with the `print` dispatch in `DebugScript.run`, `printState`, and the importer's script.

Mutations: made in a scratch copy (`git archive HEAD`), restored after each one, never in the worktree.

Runs:
- `swift build`: clean.
- `swift test --filter "DebugScriptCheckTests|WriteChainTests"`: 10 of 10 runs passed (21 tests each).
- One full `swift test`: 2154 PhotoCore tests passed (known issue #346) and 19 PhotoAppTests, 127 s.
- `Scripts/test-pre-push.sh`: all checks passed.
- `Scripts/test-app.sh`: 4 of 4 full runs passed, 27 to 28 s each: 1 that built the bundle, 2 with `--bundle`, 1 in reversed order.
- `Scripts/build-app.sh importer`: exit 0.

## What changed, checked

- **L2-Q1: which `print`s keep their older line.**
  - I took every name `print` handles before it falls back to the queries: the `case "print" where rest.first == …` cases, the `if rest.first == …` branches under `case "print":` and the cases in `printState`. I compared them with the 15 queries `expect` reads.
  - The overlap is exactly `items`, `projects`, `selection` and `undo`, which is what the docs now say.
  - My own pass-1 Nit (b) listed only two of these. `print projects` is a guarded case in `run` that my check of `printState` missed.
- **L2-Q2: `print` never fails the run.**
  - What `print` prints is unchanged: a value `print rating IMG_00001 = 0`, or a `takes 1 argument` line when the argument is missing. Only a query it can't read changes. Before, it printed a `FAILED` line and the script went on with exit 0; now it prints `debug-script: print <query> <args>: <reason>`. In neither version did `print` end the run.
  - I accept "print never ends the run". `print` is for looking. A `FAILED` line from a script that exits 0 was misleading. Exit statuses come from `expect` and `await`.
  - Probe on the branch bundle: `print rating IMG_99`, `print adjust bogus`, `print files /nonexistent` and `print rating` (no argument) each printed their line with no `FAILED`, and the run went on to `quit`, exit 0.
- **The importer gets `print`.**
  - `print file`, `print files`, and `nothing to print for …` for anything else.
  - Probe on a copy of the importer bundle (its own identifier, `--library-root` on a scratch folder; its preferences deleted afterwards):
    - `print files <dir> = 2`, `print file … = yes` and `= no`;
    - `print files <missing>: no folder at …`;
    - `nothing to print for nosuch`;
    - `print files takes 1 argument`;
    - exit 0;
    - `expect files <dir> 3` exits 1 with `expected '3', actual '2'`.
  - `print` used to be an unknown command in the importer and ended its run with 64. Now it goes on. That is by design, and it is the only command that used to end a run and no longer does.
- **No `expect` or `await` failure changed its status.**
  - `within` maps only `.usage` to `.usage`. `exitStatus` and the three non-usage texts are unchanged, and `message` is still `debug-script: FAILED ` plus the old text.
  - Probe on the branch bundle:

    | Script | Exit | Line |
    |--------|------|------|
    | `expect items 5` | 1 | `FAILED expect items: expected '5', actual '6'` |
    | `await loupe 1` | 2 | `FAILED await loupe: not true after 1 s` |
    | `wiat 1` | 64 | `FAILED unknown command 'wiat'` |
    | `expect rating IMG_99 3` | 64 | `FAILED expect rating IMG_99: no photo 'IMG_99' in the list of 6` |
    | `expect adjust bogus 1` | 64 | `FAILED expect adjust bogus: unknown adjustment 'bogus'` |
    | `expect files /nonexistent 0` | 64 | `FAILED expect files /nonexistent: no folder at /nonexistent` |
    | `expect nosuch 1` | 64 | `FAILED expect: unknown query 'nosuch'; known: …` |
    | `await grid 90000` | 64 | the over-a-day message |

  - The usage lines now name the whole command. Before, two of them said only `expect adjust:` or `expect files:`, and the missing-photo line named no command.
- **The `checks` scenario and the hook.**
  - The scenario's three `grep -F` strings in `Scripts/test-app.sh` are byte-for-byte the lines above. Neither the script nor its matches changed in this commit, so nothing was loosened.
  - The hook and `test-pre-push.sh` match no message.
- **The new tests check behavior.**
  - Mutation A: `printLine`'s failure branch uses `failure.message` (puts `FAILED` back). `printLines` failed 3 checks: both exact strings and `!contains("FAILED")`.
  - Mutation B: `within` returns `self` always. `failureMessages` failed at `DebugScriptCheckTests.swift:130`, on the exact `FAILED expect rating IMG_99: …` line.
  - A wrong success line (`= value`) would fail the first `#expect` in `printLines`, since every check is an exact match.
  - Not covered by a unit test: the call to `within` in `DebugScriptChecks.check`, since PhotoUI has no test target. If it were dropped, the message would lose its command words but the status would stay 64, so it is wording only. The probe above shows it is called.
- **Docs.**
  - `ui-checks.md`, the `DebugScript` and `DebugCheckCommands` headers and the importer's header now agree on the four exceptions, the `print` failure format and the importer's `print`.
  - "Arguments are one word, so a `file` or `files` path can't contain spaces" is right: commands split on single spaces.
- **Nothing left behind.**
  - My probes on the kept test copy recreated the `.apptest` preferences file after the suite's cleanup had run; I deleted it the same way the suite does.
  - Afterwards: no `.apptest` or `.crreview` preferences, no `test-app.*` folder, no process.
  - `~/Library/Application Support` and `~/Library/Caches` had no entry newer than the probes.

## New findings

None.

## Verdict

QA's L2-Q1 to L2-Q3 are fixed. No exit status changed, the `checks` scenario's matches hold, and nothing that ended a run now goes on except `print`, by design. The new tests fail when `printLine` or `within` is wrong. There are no open code review findings: the branch is ready for the owner's sign-off.
