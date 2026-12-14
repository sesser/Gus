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
