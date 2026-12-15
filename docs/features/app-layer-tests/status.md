Issue: #403 · Complexity: Hard

# App-layer tests: implementation status

Owner: swift-macos-engineer. Task (Type `Task`; no PRD or design) for issue
#403, layer 1 of 2: model tests for the app target. Branch
`feature/app-layer-tests`, cut from `origin/develop` at `66d34d1` (after
PRs 393 and 394).

**Status: Layer 1 shipped (PR 405, merged as `194c49d`). Layer 2 Done**
on branch `feature/debug-script-harness` (see "Layer 2: a deterministic
debug script", at the end). Next for layer 2: code review (it touches the
write chain, a risk area, and adds a step to the pre-push hook), then QA. No UI changed, so no design review.

Layer 1's record follows unchanged: it was Done with code review findings
C1 to C5 and QA finding Q1 fixed (see "Review findings"), three code
review passes and QA with its rerun, and the owner's sign-off.

States: Not started · In progress · Done · Blocked · Deferred.

## The task

About 39k lines of app logic (`LibraryModel`, `AdjustmentEditor`'s render
loop and undo closures, `PublishModel`) had no test target; the only
harness was the timing-based `--debug-script`. Layer 1 adds a
`PhotoAppTests` target that imports the app target and drives those models
headless under `swift test`, on a scratch library in a temporary folder,
with `FakePhotoLibrary` for publishing. Layer 2 (replace the debug script's
sleeps with waits on conditions, add `expect` commands, run a scripted suite
from the pre-push hook) is a later pass.

## The structural question: can a test target import the app target?

**Yes, as it stands.** `.testTarget(name: "PhotoAppTests", dependencies:
["PhotoApp", …])` with `@testable import PhotoApp` builds and runs on both
toolchains, with no change to the `PhotoApp` target:

- Default toolchain (Xcode 27, Swift 6.4.2, Swift Build): builds per-target
  test bundles (`.build/out/Products/Debug/PhotoAppTests.xctest`).
- CI toolchain (Xcode 26.3 at `/Applications/Xcode_26.3.app`, a symlink to
  `/Applications/Xcode-26.3.0.app`; Swift 6.2.4, native build system): links
  every test target into one bundle, `PhotoWorkspacePackageTests.xctest`, so
  these tests share a process with PhotoCoreTests there.

SwiftPM supports testing executable targets on macOS: in debug builds it
compiles every executable target's module with its entry point renamed
(`-Xfrontend -entry-point-function-name -Xfrontend PhotoApp_main`, seen in
`.build-xcode26.3/debug.yaml`; it did so before this change too), so the
test bundle links `AppLauncher` without running it. `AppLauncher.main()`,
`PhotoApplication` and the SwiftUI scene are never started by a test; the
tests build the models directly. No library/executable split is needed.
`Scripts/build-app.sh all` still builds both bundles from the unchanged
executable targets (results below).

What a test process gets from the launch rules, checked on both toolchains
with a probe test: `Bundle.main.bundleIdentifier` is nil (the runner is
`swiftpm-testing-helper`), so `RemoteKeyStores.forLaunch()` gives
`InMemoryKeyStore` and `PublishModel.photoLibraryForLaunch()` gives nil (no
`SystemPhotoLibrary`). The harness requires both before any test runs
(`ScratchLibrary.make`), so a runner that ever gains a bundle identifier
fails the tests instead of reaching the Keychain or Photos.

## What was added

`Package.swift`: one `.testTarget` `PhotoAppTests` (dependencies
`PhotoApp`, `PhotoCore`, `PhotoUI`, `PhotoFixtures`). Swift Testing, like
PhotoCoreTests. No new package dependency.

`Tests/PhotoAppTests/`:

- `Support/ScratchLibrary.swift`: a library in a new temporary folder. It
  writes synthetic masters (`SyntheticImages` JPEGs; a RAW+JPEG pair is a
  `SyntheticDNG` and a JPEG of one name), opens the catalog the way a launch
  does (`LibraryOpening.open`, lock held), imports the masters in place with
  `Importer`, and builds `LibraryModel` with the parts `LibraryModel.open(_:)`
  gives it, except the metadata reader, which is ImageIO's alone (no ExifTool
  process). `with(_:_:)` runs a test and then releases the lock and removes
  the folder. Helpers: `settle()` (waits on the model's own
  `afterPendingWrites`), `inEvent`, `undo`, `redo`, `item`, `select`,
  `version`, `versionID(ofFile:)`, `open` (the editor, as the loupe does).
  `TestDefaults` pins the preferences a new model reads that decide what it
  shows (All Photos with no filter, no auto-advance, pairs grouped, no
  sidecar writes) in the process's argument domain, which is volatile and
  read first.
- `Support/Waiting.swift`: `waitUntil(_:)`, which re-checks a condition
  each time an observed property it reads changes
  (`withObservationTracking`), with no clock; and `awaitCompletion`, which
  `settle()` uses. Both return as soon as the test's task is cancelled (the
  suite's `.timeLimit(.minutes(1))` cancels it) and record an issue, so a
  condition that never comes true or a write chain that never ends fails
  the test instead of hanging the run.
- `Support/EventUndoManager.swift`: an `UndoManager` subclass that groups
  the way AppKit's event loop does, without it: the first registration of a
  simulated event opens its group and the event's end closes it, so an event
  that registers nothing leaves no step (`UndoManager` keeps empty groups,
  found by the first run of the gesture test). It counts registrations, so a
  test can say "exactly one". `groupsByEvent` itself can't be used: it
  closes its group when the main run loop next goes idle, a matter of timing
  in a test run. It matches AppKit only for registrations made synchronously
  within one event (see "How to add a test", 3).
- `Support/MemoryDefaults.swift`: a `UserDefaults` subclass for
  `PublishModel(defaults:)` that holds what the model reads and writes in
  memory (`object`, `set` and `removeObject(forKey:)`, and the typed
  readers it overrides). It is made on the standard search list
  (`init(suiteName: nil)`), and the methods it doesn't override still use
  it: `register(defaults:)` writes the process-wide registration domain,
  `dictionaryRepresentation()` reads the standard domains, and
  `setPersistentDomain` and `removePersistentDomain` reach cfprefsd; for
  the typed accessors it doesn't override (`url`, `float`, `stringArray`,
  the `Float` and `URL` setters), whether Foundation routes them through
  the overrides was not checked. `PublishModel` calls none of them; the
  type's comment lists them. A `UserDefaults(suiteName:)` suite left an
  empty plist in `~/Library/Preferences` on every run, even after
  `removePersistentDomain(forName:)` (QA, Not filed).
- `CullingUndoTests.swift` (8), `AdjustmentEditorTests.swift` (7),
  `PublishModelTests.swift` (4): 19 tests, listed below.

### Tests

Culling and undo through the library model:

1. `aRatingShowsAtOnceAndReachesTheCatalogOnTheWriteChain`: the model shows
   the rating before the write; after the chain, the catalog has it, the
   other photo is untouched, the undo step is named Set Rating.
2. `undoThenRedoRestoresTheModelAndTheCatalog`: flag, undo, redo, each in
   the model at once and in the catalog after the chain.
3. `undoStepsLandInTheOrderTheyWereMade`: rating, flag, label queued
   without waiting, then three undos queued without waiting; the model shows
   each earlier state at once, and the catalog's two checked states are each
   written by one write only (the third action's, the third undo's), so
   they show only if that write ran last of its batch.
4. `undoAndRedoQueuedBackToBackLandInOrder`: four ratings, four undos, four
   redos queued with no wait; model and catalog end on the fourth rating.
   This sequence ends on a state 2 of its 12 writes produce, so a
   reordered chain can still pass it; test 3 ends on a state only its last
   write produces, and test 9 is the order check that fails every time.
5. `aChangeToASelectionIsOneUndoStep`: a label on three selected photos;
   one undo puts all three back and leaves nothing to undo.
5b. `aChangeToPhotosWithDifferentValuesKeepsEachOnesOwn`: three photos with
   different ratings, flags and labels; a label on all three keeps each
   one's own rating and flag, on screen and in the catalog; the undo puts
   back each one's own previous values and the redo the new ones, checked
   per photo. `applyCulling` writes one catalog call per distinct value,
   for the change and for its undo, so this is the test with more than one
   group on either side (QA Q1).
6. `aGroupedPairsPartnerFollowsTheChangeAndItsUndo`: rating and flag on a
   grouped RAW+JPEG pair reach both files in the catalog (`ImagePairing`),
   and so do the undos.
7. `anUngroupedPairsOtherHalfShowsTheChangeAtOnce`: pairs shown apart; a
   label on the JPEG shows on the RAW's cell before the write; undo puts
   both back in the model and the catalog.

Adjustment editor:

8. `aGestureSavesOnceAsOneUndoStep`: three `.changing` moves save nothing
   and register nothing; the `.committed` release queues one write and one
   registration; the catalog has the released value and one History entry;
   the grid's item gets the new hash; one undo empties the stack.
9. `undoAndRedoOfAnEditReachTheCatalogInOrder`: two edits, two undos, two
   redos queued with no wait; the editor shows each step at once; the
   catalog ends on both edits; the six History labels are, oldest first,
   Exposure, Contrast, Undo Contrast, Undo Exposure, Redo Exposure, Redo
   Contrast. Every write has a label of its own, so any other order of the
   chain fails this test.
10. `theLastFrameBecomesTheSavedEditsPreview`: after a drag and its
    release, the editor's live frame of the saved values goes into the
    memory cache as the new edit's preview and `showsLive` turns off (the
    render loop, on the GPU).
11. `movingToAnotherPhotoLeavesNothingOfTheOneBefore`: with an edit saved,
    a frame, a histogram, the camera matte survey, Edit Spots on and Show
    Original on, moving to another photo leaves, before it loads: state
    loading, the new item, identity values (on screen and saved), no frame,
    no histogram, `showsLive`, `showsOriginal` and `isEditingSpots` off, no
    camera matte survey; then it loads its own (identity) stack from its own
    file.
11b. `movingToAnotherPhotoSavesItsCropAndDropsTheMask`: with a radial mask
    added and selected and a crop session open with a new frame (Edit Spots
    turns both off, so they get a test of their own), moving to another
    photo leaves no crop session, no crop image and no selected mask; the
    crop is saved to the photo it was made on as its own undo step named
    Crop, with the mask; undoing it removes the crop and keeps the mask.
12. `undoReachesAPhotoNoLongerOpen`: edit A, move to B, edit B, undo twice:
    both stacks revert in the catalog, B stays open; redo reaches A only.
13. `anEditToAPairsRawLeavesItsJPEGAlone`: edits are per file.

Publish model with Apple Photos (`FakePhotoLibrary`; a `PublishModel` of
the test's own, with its preferences in memory, `MemoryDefaults`):

14. `aRunAddsEachPhotoAndRecordsItsResults`: File ▸ Publish… on two photos
    chooses Apple Photos (no server), Publish starts and closes the sheet;
    the run completes with 2 published, Photos got 2 adds and no access
    request, the catalog records both (`remotePublication`), and the model
    remembers Apple Photos and its settings in its preferences (which also
    shows `MemoryDefaults` receives the model's writes).
15. `aRefusedAddIsCountedAndNotRecorded`: one add refused: 1 published, 1
    failed, only the published one recorded, the failed one is the retry
    candidate.
16. `publishingAgainAsksAndSkipAddsNothing`: a second Publish asks Skip or
    New Copy (2 of 2 published); Skip runs, skips 2, adds nothing.
17. `refusedAccessPublishesNothing`: access asked at Publish and refused:
    one request, the sheet stays with access denied, no run, no add, no
    record.

### Do the tests catch what they claim? (mutation checks)

Each mutation was applied to the production file, the named suite run, and
the file restored with `git checkout` (nothing under `Sources/` is changed on
the branch).

| Mutation | Caught by |
|---|---|
| M1 `applyCulling` skips the pair partner's cell | 7 |
| M2 `persist` runs its work in a bare `Task` instead of on the write chain | 1-9, 12 (most fail; `settle` waits on that chain) |
| M3 the editor saves on every `.changing` move | 8 |
| M4 `finishSession` keeps the histogram | 11 |
| M5 the undo closure targets the open photo instead of its own version | 12 |
| M6 Skip publishes the already-published photos too | 16 |
| M7 refused access is not checked before the run | 17 (the job's own check still kept the adds at zero) |

Second pass, after code review (findings C1 to C3), each in a scratch copy
of the tree under the scratchpad (rsync of the worktree without `.build`
and `.git`), removed afterwards; the worktree was never changed:

| Mutation | Runs | Result |
|---|---|---|
| A (code review's): `WriteChain.enqueue` runs each write in its own task after a random 0 to 30 ms delay; the tail still waits for all, so `settle()` works | 10 | Test 9 failed 10 of 10, test 3 10 of 10, test 4 9 of 10, test 6 6 of 10, test 11b 3 of 10. At least one test failed in every run, and test 9 in every run |
| C (code review's): `follow` no longer calls `endCrop(save: true)`; `finishSession` no longer clears `cropSession` or `selectedMaskID` | 10 | Test 11b failed 10 of 10 (crop session left, mask left selected, crop not saved, no Crop undo step) |
| D: `WriteChain.afterPendingWrites` never runs its body, so `settle()` would wait forever (C3) | 1 | The test failed at its time limit with "Cancelled (the time limit?) while waiting for the write chain"; the run ended after 60.1 s instead of hanging |

## Production code changes

**None.** Every seam already existed: `LibraryModel`'s memberwise
`init(locations:catalog:importer:previews:lookTables:maskRasters:)`, its
settable `undoManager`, `PublishModel.init(defaults:photoLibrary:)` and its
`library` property, `WriteChain.queuedCount` (public) and
`LibraryModel.afterPendingWrites`.

What the tests still share with the process, and why it is safe:

- `LibraryModel` reads and writes `UserDefaults.standard`. In a test process
  that is the runner's own domain (`swiftpm-testing-helper`, no bundle
  identifier), never the app's. Reads that matter are pinned (above); a
  write a test causes (`groupPairs = false`) lands in the runner's domain,
  where the pinned argument domain masks it.
- `PublishJob.removeLeftovers()` (called by every `LibraryModel.init`)
  removes only publish folders of launches that have ended; a running
  app's folder is locked and left alone (`PublishTemporaryFolders`).

## How to add a test

1. Put it in `Tests/PhotoAppTests/`, in a `@MainActor` suite with
   `.timeLimit(.minutes(1))`.
2. Make a library with `try await ScratchLibrary.with([.jpeg("A"),
   .pair("P")]) { library throws in … }` (`loadsVolumes: true` when the
   editor or anything else opens the masters' files). Write `throws in`: the
   closure's `throws` is inferred from the code before macros expand, so a
   test whose only `try` is inside `#expect` doesn't compile otherwise.
3. Drive the model as a person's action would: one action per
   `library.inEvent { … }` (its undo registrations are one step), then
   `await library.settle()` before reading the catalog. `EventUndoManager`
   matches AppKit's grouping only for registrations made synchronously in
   the event. An action that registers undo after an `await` (History's
   revert, a measuring paste) is not modeled: two such registrations are one
   step here and two in the app, so don't assert "one undo step" for it.
4. To show an order, check something each write leaves a distinct trace of
   (History labels), not an end state an earlier write could also have
   written.
5. Wait on the model's own completion points, never a sleep: `settle()` for
   the write chain, an awaited async method, or `waitUntil { … }` on a
   property the Observation framework tracks (not `@ObservationIgnored`:
   `items` and `editor.frame` are ignored, so wait on `itemsRevision` or
   `frameRevision` and read them after).
6. Use `FakePhotoLibrary` for Photos and `FakeImmichServer` for a server.
   Never touch `UserDefaults.standard` outside `TestDefaults`; give a model
   that takes a `UserDefaults` a `MemoryDefaults()`, never a named suite
   (it leaves a file in `~/Library/Preferences`).

## Left for layer 2

- The debug script's sleeps replaced with waits on conditions, with a time
  limit; `expect` commands that end the run with a non-zero status.
- A small scripted suite against the bundle, run from the pre-push hook,
  every launch with `--library-root`.
- Publishing to a server through `PublishModel` (`FakeImmichServer`): not
  done here. The model's `remoteKeyStore` is a `let` filled by
  `RemoteKeyStores.forLaunch()`; it is the in-memory store in a test
  process, so a test could save the fake server's key in it, but the
  server path also needs the connection saved through the Server sheet's
  flow (`Catalog.saveRemoteService(_:checkedWith:opened:keys:)`) and the
  certificate trust. Worth doing, as its own step.
- Not covered by these tests: the views, the grid and loupe's key handling
  (AppKit event routing), menus (`LibraryCommands`), and anything needing a
  window. That is layer 2's ground.

## Results

All on this Mac (M4 Pro, macOS 27.2), 2026-12-14. Other agent sessions
were running on the machine, so wall times are higher than `CLAUDE.md`'s
figure; compare the pairs, not the absolute values.

**Baseline** (`origin/develop` at `66d34d1`, this worktree before any
change): `swift build --build-tests` clean, 59.5 s wall; two warnings, both
pre-existing in PhotoCoreTests (`SmartAlbumTests.swift:165`,
`VirtualCopiesTests.swift:170`).

**Builds** (first pass)

| Command | Result |
|---|---|
| `swift build --build-tests` (Swift 6.4.2) | Clean; no warning from `Tests/PhotoAppTests` (files touched and recompiled to check) |
| `DEVELOPER_DIR=/Applications/Xcode_26.3.app/Contents/Developer swift build --build-tests --scratch-path .build-xcode26.3` (CI toolchain, Swift 6.2.4) | Clean, no warnings |
| `Scripts/build-app.sh all` | Exit 0; `build/Gus.app` and `build/Gus Importer.app` both record `sdk 27.2`, `minos 15.0` (`vtool -show-build`) |

**Tests** (first pass, 17 tests)

| Run | Count | Result |
|---|---|---|
| `swift test --filter PhotoAppTests` | 40 runs (30, then 10 after the last harness edit) | 40 of 40 passed, 17 tests each; suite 1.09 to 1.17 s |
| The same under Xcode 26.3 (`--scratch-path .build-xcode26.3`) | 10 runs | 10 of 10 passed |
| Full `swift test` (Swift 6.4.2) | 3 runs | 3 of 3 passed: 2142 PhotoCore tests (1 known issue, #346's `failsUntilFixed`, on `develop` already) and the 17 new; 126.8, 130.1, 129.6 s wall |
| Full `swift test --skip PhotoAppTests` | 1 run | 2142 passed, 126.9 s wall |
| Full `swift test` under Xcode 26.3 (one process for all targets) | 1 run | 2159 tests passed (1 known issue, #346); 129.4 s wall; the three new suites 8.8 to 9.0 s there, run beside PhotoCoreTests |

No signal 11 (#77) in any run.

**Time.** The suite itself runs in about 1.1 to 1.3 s with the default
toolchain (per-target bundles run one after another, so this is what it adds
to `swift test`); the full run with and without it (126.8 to 130.1 s against
126.9 s) differs by less than the run-to-run spread. Under Xcode 26.3 it
runs in parallel with PhotoCoreTests. Build: a cold `swift build
--build-tests` took 64.1 s wall and 575 s CPU on `origin/develop`, 67.6 s
wall and 666 s CPU on this branch (one sample each, separate fresh scratch
paths, run one after the other): about 3.5 s wall and 16% more CPU. An edit
to a test file rebuilds in about 2 to 3 s.

**Determinism.** Structural argument: no test passes or fails on time. Each
waits on the model's own completion points: `settle()` is the write chain's
`afterPendingWrites`; `waitUntil` resumes on an observed property's change
and re-checks on the main actor, where every change it observes is made;
async methods (`confirm`, `refreshVolumes`, `importFolder`) are awaited. The
model's own timers (the editor's 250 ms before its first frame, the 150 ms
refinement, the 300 ms sidebar refresh) only decide when something happens,
never whether a waited-for condition comes true. Tests share no mutable
state: each has its own folder, catalog, lock, model, undo manager and
`PublishModel` (with its own preferences, in memory); the preferences pinned in
the argument domain are the same constant values for every test. A wait
that never ends is bounded by `.timeLimit(.minutes(1))` only because every
wait in the harness (`waitUntil`, `settle()`) returns when the task is
cancelled: Swift Testing cancels the test's task at its limit but still
waits for it to return (code review C3). An `await` on the model's own
async methods (`confirm`, `refreshVolumes`, `importFolder`) is not bounded
that way; a model method that never returned would still hang the run. Run
count before the second pass: 54 clean runs of the suite (43 default, 11
under Xcode 26.3, counting the full runs), which rules out a flake rate of
about 1 in 18 or worse at roughly 95% (`docs/WORKFLOW.md`, Determinism
claims). After it: 16 more (below).

**Second pass (code review findings C1 to C4), 18 tests**

| Command | Result |
|---|---|
| `swift build --build-tests` | Clean; no warning from `Tests/PhotoAppTests` (files touched and recompiled) |
| `swift test --filter PhotoAppTests`, 10 runs | 10 of 10 passed, 18 tests each; suite 1.31 to 1.37 s |
| CI toolchain build (`DEVELOPER_DIR=/Applications/Xcode_26.3.app/Contents/Developer swift build --build-tests --scratch-path .build-xcode26.3`) | Clean, no warnings |
| The suite under Xcode 26.3, 5 runs | 5 of 5 passed |
| Full `swift test` (Swift 6.4.2), 1 run | Passed: 2142 PhotoCore tests (1 known issue, #346) and the 18 new; 131 s wall; no signal 11 |

`Scripts/build-app.sh` was not run again: only test files changed.

**Third pass (QA finding Q1, `MemoryDefaults`), 19 tests**

| Command | Result |
|---|---|
| `swift build --build-tests` | Clean; no warning from `Tests/PhotoAppTests` (files touched and recompiled) |
| `swift test --filter PhotoAppTests`, 10 runs | 10 of 10 passed, 19 tests each |
| CI toolchain build (`DEVELOPER_DIR=/Applications/Xcode_26.3.app/Contents/Developer swift build --build-tests --scratch-path .build-xcode26.3`) | Clean, no warnings |
| The suite under Xcode 26.3, 5 runs | 5 of 5 passed |
| Full `swift test` (Swift 6.4.2), 1 run | Passed: 2142 PhotoCore tests (1 known issue, #346) and the 19 new; 133 s wall; no signal 11 |
| `~/Library/Preferences` | No `PhotoAppTests.publish.*` file after any of these runs (0 before, 0 after). A run of the suite created or modified no file there at all (`find -newer` a marker touched just before it: none; 6382 entries before and after) |

Mutations for Q1, in a scratch copy of the tree under the scratchpad (rsync
without `.build`, `.git` and `build`; removed afterwards; the worktree was
never changed):

| Mutation | Runs | Result |
|---|---|---|
| Q1 (QA's): `applyCulling`'s `persist` writes `groups.prefix(1)`, one value group only | 10 | Test 5b failed 10 of 10 (it passed QA's 3 of 3 runs before) |
| U: the undo closure restores only one photo's previous values | 10 | Tests 5 and 5b failed 10 of 10 |
| U2: the undo closure gives every photo one photo's previous values (the undo side's one-group case) | 10 | Test 5b failed 10 of 10; test 5, whose photos start identical, can't see it |

## Review findings

From `code-review.md` (first pass, commit `3fec2c1`). All four fixed in the
test files; no production code changed.

- **C1 (Should fix), the order tests caught a reordered write chain only by
  chance.** Test 9 now queues its six writes with no wait and checks the
  History labels in order; it is renamed
  `undoAndRedoOfAnEditReachTheCatalogInOrder`. Test 3 queues its three undos
  with no wait, so its end state is written by one write only. Test 4 now
  runs four ratings, four undos and four redos; it ends on a state 2 of its
  12 writes produce, and its comment says so. (The first version of this
  entry said no sequence could end on a state only the last write produces;
  that was wrong, as test 3 shows: code review C5, second pass, wording
  only.) Under the reviewer's
  mutation A, test 9 and test 3 failed 10 of 10 runs (table above).
- **C2 (Should fix), test 11 checked a crop session and a selected mask it
  never made.** Edit Spots turns a selected mask off and `beginCrop` turns
  Edit Spots and Show Original off, so one test can't hold them all. Test
  11 keeps Edit Spots and Show Original, and the crop and mask checks moved
  to the new test 11b, which makes both, moves, and checks the crop was
  saved to the first photo as its own undo step. Under the reviewer's
  mutation C, 11b failed 10 of 10.
- **C3 (Nit), `settle()` ignored cancellation.** `settle()` now goes through
  `awaitCompletion`, which, like `waitUntil`, returns on cancellation and
  records an issue. Shown by mutation D (the run ended at the limit). The
  Determinism paragraph says what the limit bounds and what it doesn't.
- **C4 (Nit), `EventUndoManager` models only synchronous registrations.**
  Said in the type's comment and in "How to add a test", 3.

From `qa.md` (commit `2b83739`):

- **Q1 (Should fix), no selection with different values.** New test 5b
  (above); test 5 stays as the plain one-step case. QA's mutation and two
  on the undo side now fail every run (third pass table).
- **Not filed there, the empty plists from the publish tests.** Fixed:
  `MemoryDefaults` in place of a named suite, so the model's reads and
  writes stay in memory (the methods it doesn't override are listed in the
  type's comment; code review C6).
  No production change was needed, since `PublishModel` already takes its
  `UserDefaults`.

## README

`README.md`'s layout table (line 443) lists `Tests/PhotoCoreTests` only;
add `Tests/PhotoAppTests` (model tests for the library app: scratch
libraries, the editor, publishing with fakes). No build command or
requirement changed: `swift test` runs it.

## Open questions

None blocking. For the main session:

- `CLAUDE.md` should name the new target (proposed text in the report; the
  owner's file).
- A `defaults: UserDefaults` parameter on `LibraryModel.init` (about 37
  `UserDefaults.standard` uses in `Sources/PhotoApp`) would let each test
  have its own preferences instead of pinning keys in the argument domain.
  Not needed for these tests; a candidate when `LibraryModel` is split.

## Not filed

- The editor reports `isRaw` false for `SyntheticDNG`'s 96 x 64 file (the
  system decoder gives it no `RawDefaults`); which decoder reads it was not
  looked into. Test 13's claim (edits are per file) doesn't depend on it.

---

# Layer 2: a deterministic debug script

Branch `feature/debug-script-harness`, cut from `origin/develop` at
`194c49d` (layer 1 merged). **Status: Done.** Code review pass 1
findings L2-C1 to L2-C6 fixed and closed by pass 2; QA passed with
findings L2-Q1 to L2-Q3, fixed (see "Review findings (layer 2)"). Next: the
owner's sign-off.

The goal: make `--debug-script` usable as a deterministic end-to-end check
of the real app, and run a small suite of such scripts against the built
bundle from the pre-push hook (owner's decision, 2026-12-14). Not in CI in
this pass (CI's paravirtualized GPU has the known signal-11 problem); a
possible later step.

## What was added

**Commands** (both apps; the library app's conditions and queries are in
`Sources/PhotoApp/Model/DebugCheckCommands.swift`, the shared ones and the
runner in `Sources/PhotoUI/DebugScriptChecks.swift`, the parsing,
comparison, polling and failures in
`Sources/PhotoCore/Launch/DebugScriptCheck.swift`):

    await <condition> [<argument>] [<seconds>]   default 30 s, polled every 20 ms
    expect <query> [<argument>] <value>          the rest of the command is the value, spaces kept
    print <query> [<argument>]                   the value expect reads ("debug-script: <query> = <value>"),
                                                 except items, selection, projects and undo (their older
                                                 lines); never ends the run: a query it can't read prints
                                                 "debug-script: print <query> …: <reason>"

Arguments are one word each (the script splits a command at spaces), so a
`file` or `files` path can't contain spaces.

| Condition | Holds when |
|---|---|
| `grid` | the model has started, the list has loaded and no reload is under way, and the grid's collection view lists as many items as the model |
| `keyboard` | the grid, the loupe or the video loupe is first responder (`browserHasKeyboard`), so `key` reaches it |
| `writes` | the window's write chain has nothing queued or running (`WriteChain.isIdle`) and no reload of the list is under way. That covers what the window saves (culling, edits, undo, pastes); not sidecar sync, imports or exports, which have conditions or files of their own |
| `loupe` | the loupe is open and shows a picture of the focused photo: a rendition (preview or better) of its current edit hash, or the editor's live frames |
| `render` | the editor has loaded and its load has asked for its first frame (it waits 250 ms to), nothing is rendering, measuring or waiting to render, no full-resolution decode for 100% is under way, and a live frame on screen is a full-quality frame of the values on screen |
| `import` | no folder import and no import-window copy is running |
| `export` | no export is being asked for or running |
| `publish` | no publish is running |
| `file <path>` | a file or folder is at the path (shared; the importer has `import` and `file`, the queries `file` and `files`, and `print` of those two) |

| Query | Value |
|---|---|
| `items` | photos the grid lists |
| `library` | photos in the library (the count the sidebar shows) |
| `projects` | projects in the sidebar |
| `selection` | photos selected |
| `focus` | the focused photo's name as the grid shows it, `-` for none |
| `mode` | `grid` or `loupe` |
| `undo`, `redo` | Edit ▸ Undo's or Redo's action name, `-` when there is none |
| `rating <photo>` | 0–5; a photo by its index or its name (one word), as `focus` takes it |
| `flag <photo>` | `picked`, `rejected` or `none` |
| `label <photo>` | 0–7 (0 none, 1 red … 7 gray) |
| `adjust <name>` | the open photo's value on screen, by the names `adjust` takes (`exposure`, `contrast`, …) |
| `preview` | `yes` when the focused photo has a preview of its current edit, in memory or on disk |
| `file <path>` | `yes` or `no` (shared) |
| `files <folder>` | entries in the folder, hidden ones left out (shared) |

Values compare as numbers when both sides read as finite numbers (within a
millionth of the expected value, or of 1 below 1), otherwise as exact text.

**Failures end the run at once** (chosen over running on: a failed check
leaves state that makes later checks meaningless, and failing fast keeps a
failed push short). The process writes one `debug-script: FAILED …` line to
standard error and exits with `_exit` (no quit question, no atexit handlers
racing the renderer's threads):

| Failure | Status |
|---|---|
| an `expect` found another value (expected and actual named) | 1 |
| an `await` did not hold within its time limit (condition and limit named) | 2 |
| an unknown command, an unknown condition or query, missing arguments, a bad time limit (not a number, 0 or less, over a day), a photo that isn't in the list, `await` or `expect` in a build without the checks | 64 (`EX_USAGE`) |

A passing `expect` prints `debug-script: ok …` on standard output. A script
with no failure exits 0 at `quit`, as before. `wait <seconds>` is unchanged.

**Changed behavior: unknown commands.** Before, an unknown top-level
command printed `debug-script: unknown command <verb>` on standard output
and the run went on (exit 0). Now it ends the run with status 64, in both
apps. Unknown subcommands (`activity`, `import`, `adjust mask` …) still
print their own message and go on, as before: not silent, and changing
each dispatcher was out of scope.

Also: a script may break its lines after a `;` (commands are trimmed of
line breaks as well as spaces), which the suite's long scripts use.

**Production changes** (all read-only state for the conditions, plus the
dispatch):

- `WriteChain.isIdle` (PhotoCore): a count of writes queued and not yet
  finished, decremented at the end of each write's task.
- `LibraryModel.itemsAreLoaded`: reloads started and the newest one ended
  (a reload a newer one cancelled doesn't count as the end).
- `AdjustmentEditor.isRenderSettled`, with `loadAwaitingFirstFrame` (the
  number of the load that is ready but hasn't asked for its first frame;
  loads are numbered so a cancelled load of the same photo, opened again,
  can't clear the new one's), and `LoupeController.showsPicture(of:)`.
- `DebugScript` and `ImporterDebugScript`: `await` and `expect` (through
  `DebugScriptChecks.run`, which ends the run with 64 when the checks are
  missing rather than skipping them), the unknown-command failure, `print <query>` falling back to the queries;
  `print undo` now reads the same `undoName` / `redoName` as `expect`.
  `DebugScript.window` is internal (was private) for the conditions.

Nothing is gated on `#if DEBUG` (issue #402 covers keeping debug commands
out of release builds); the new code lives in its own types
(`DebugScriptCheck`, `DebugScriptChecks`, `DebugCheckCommands`) and four
small read-only members, so #402 can exclude it with the rest.

**The suite**, `Scripts/test-app.sh` (zsh): builds the bundle with
`Scripts/build-app.sh` (or takes `--bundle PATH`), copies it into a
temporary folder with the bundle identifier `<release id>.apptest`
(re-signed ad hoc; its preferences and saved window state are deleted
before and after), builds `photobench` (debug) and makes six 1200×800
JPEGs, gives each scenario a library of its own on a copy of the photos of
its own (one project; `photobench import`, well under a second), so no
scenario sees another's sidecars or edits and the order doesn't matter
(scenario names on the command line run in the order given), and runs each launch with `--library-root` and `--debug-script`, checking the
exit status. Each launch runs the executable directly (never `open`, never
activated) and is killed if still running after `TEST_APP_LAUNCH_LIMIT`
seconds (120). It ends with a check that no copy of the app is running,
prints one line per scenario and a summary, and removes everything
(`--keep` keeps the logs). Without a window server session it prints a skip
line and exits 0 (see "Pre-push hook").

| Scenario | Launches | What it checks |
|---|---|---|
| `launch` | 1 | the real launch path: `await grid`; 6 items, library 6, 1 project, grid mode |
| `checks` | 3 | the checks check: `expect items 5` exits 1 with `expected '5', actual '6'`; `await loupe 1` in the grid exits 2 with `not true after 1 s`; `wiat 1` exits 64 with `unknown command 'wiat'` |
| `culling` | 2 | `key 3`, `key p`, `key opt+2` on IMG_00002 through the window's first responder, each its own undo step with its name; undo, undo, redo, redo through the responder chain, each checked; the neighbor untouched; `await writes`, quit; relaunch: rating 3, picked, label 2 kept by the catalog, nothing to undo |
| `editor` | 2 | loupe on IMG_00003, `adjust exposure 0.5`; value, Undo's name, a preview of the new edit; undo (value 0, nothing to undo, preview of the original); redo (0.5, preview); relaunch: the loupe loads 0.5 and its preview |
| `refusal` | 3 | a first copy holds the library (it prints its items, then waits for a file); a second exits 75 and names the first's process ID; a copy of the library whose catalog records an unknown migration exits 65, says so, and its content (`sqlite3 .dump`) is unchanged |
| `export` | 1 | `export window`, `set dest=<scratch> reveal=off`, `export run`, `await export`; one file in the folder, `IMG_00004.jpg` |

No sleep decides a pass: every check is an `expect` after a synchronous
command or an `await`. The sleeps that remain are the script's existing
pauses (1 s before the first command, 80 ms after each key, 800 ms after
`export window`, 500 ms in `quit`), which only delay, and the time limits,
which only bound a failure.

One of them does more than delay if `await writes` is wrong (code review
L2-C1): the relaunch checks read what the first launch saved, and `quit`'s
500 ms would let a write that `await writes` didn't wait for land anyway.
So `await writes` holding exactly when the chain's last write has ended is
checked where it can be checked deterministically: `WriteChainTests`
holds the last write on a latch and checks the chain is not idle while it
runs (the mutation that lowers the count before the write runs now fails
it). The suite keeps the sleep in `quit`: taking it out would not make the
suite catch that mutation (the writes take milliseconds, so a relaunch
would still find them almost always: a check that fails only sometimes),
and other scripts rely on it to let sheets close.

Two things the suite cannot be: AppKit's own undo grouping by event (a
launch from a shell is not active and has no key window, so `key` sends the
event to the window directly and the script groups per command, as an
event would; posting through the event queue needs an activated launch,
which the owner's standing rule excludes); and the windows are visible
while it runs (they appear and close without taking the keyboard).

### How to add a scenario

In `Scripts/test-app.sh`: write `scenario_<name>()`, which calls `fresh
<name> || return` for a library and photos of its own and `launch <log>
<library> <status> "<script>"` for each launch (or `start` and `finish` when
a launch must stay up while something else runs, as `refusal` does); add
`<name>` to the `scenarios` list and its description to `described`. End every script with `quit`; check with `expect` after an `await`
for whatever the command started (`await writes` before a relaunch reads
the catalog, `await render` after `adjust`, `await loupe` after `loupe`),
never a `wait`. Use `note "<text>"` for a check of the suite's own (a file,
a log line). A new condition or query goes in `DebugCheckCommands` (read
state only; add a member to the model if the state is private) and in the
lists above, in `.claude/rules/ui-checks.md` and in the `DebugScript`
header.

## Pre-push hook

`Scripts/hooks/pre-push` runs `Scripts/test-app.sh` after the Intel
build, through the same `run_tests` (one retry on signal 11; a failure
stops the push). The existing rules hold: a docs-only push runs nothing,
`SKIP_PRE_PUSH_TESTS=1` and `--no-verify` skip everything,
`PRE_PUSH_TEST_COMMAND` runs only its command (no app checks), the SSH
keep-alive setting is untouched. `Scripts/test-pre-push.sh` checks the new
step's order and that a failure of it stops the push, and that the suite
skips without a window server session before building anything.

**Window server detection:** `launchctl managername` prints `Aqua` in a GUI
login session and `Background` (or `StandardIO`) in an SSH login, where the
app can't connect to the window server. Anything but `Aqua` gives
`test-app: skipped: no window server session here (launchctl managername:
…), so the app can't open its window.` and exit 0. (Tested with a stand-in
`launchctl`; no SSH session was available here.)

**The hook builds the bundle** (release, `Scripts/build-app.sh`, into
`build/`, which then matches the pushed code). A debug bundle was measured
as the alternative: it builds in 29 s, but `build-app.sh`'s linker flags
differ from `swift test`'s, so each invalidates the other's debug build
(the next plain `swift build` took 22 s and 215 s of CPU), and it would put
a debug app in `build/`.

**Added push time** (the new step, `Scripts/test-app.sh`: the bundle
build, `photobench`, the suite; measured on this M4 Pro, 14 cores):

Measured again after code review pass 1 added the `checks` scenario and
a library per scenario (the suite went from 21 s to 28 s):

| Case | Added | Of which |
|---|---|---|
| Warm, no source change since the last bundle build, right after a full `swift test` (as in the hook) | 114 s | bundle build ~80 s, suite 28 s, photobench 1–6 s |
| Warm, after a change in `Sources/PhotoApp` | 155 s | bundle build ~125 s, suite 28 s |
| Warm, after a change in `Sources/PhotoCore` (bundle build alone) | ~110–130 s + suite | bundle build 109 s measured once |
| Cold (no release build; the debug build done, as the hook's tests leave it) | ~179 s | measured 172 s with the 5-scenario suite (bundle build ~148 s); the suite is 7 s longer now, not measured cold again |

Why "unchanged" still costs ~75 s: SwiftPM's default build system keeps one
build description for both configurations in `.build`, and any debug build
(the hook's `swift test`, even `swift build --product photobench`) makes the
next release bundle build recompile the optimized modules: measured
`swift build --product photobench` then `build-app.sh` 74 s; `swift build`
then `build-app.sh` 78 s; `build-app.sh` twice in a row 4.4 s. So in the
hook the bundle build is never a no-op. Everything is under the 3-minute
warm budget; see Open questions for a way to save about 70 s.

## Results (layer 2)

- `swift build`: clean, no new warnings (the two in `SmartAlbumTests` and
  `VirtualCopiesTests` were there before).
- Unit tests: `DebugScriptCheckTests` (10 tests: script splitting, `await`
  and `expect` parsing and refusals, the comparison, the wait holding at
  once / on a later read / never, failure lines and statuses) and
  `WriteChainTests` gains `idleOnlyWhenEveryWriteHasFinished`. Filtered
  `DebugScriptCheckTests|WriteChainTests`: 10/10 runs (Swift 6.4.2) and 5/5
  (Xcode 26.3). Determinism, structurally: no shared state; the waits either
  hold at a counted read or never, so only the never-holding test's duration
  varies (it checks a lower bound only); the write-chain test awaits a
  latch the last write opens before it holds (so that write is running
  when the test checks), and awaits `afterPendingWrites`, whose body runs
  after the last write's task has ended, decrement included.
- Full `swift test`: passed twice (2153 PhotoCore tests with 1 known issue,
  #346, plus the 19 PhotoAppTests), about 125–145 s while other work ran.
- CI toolchain: `DEVELOPER_DIR=/Applications/Xcode_26.3.app/Contents/Developer
  swift build --build-tests --scratch-path .build-xcode26.3` clean (cold 90 s;
  again after the last source change, 11 s). `/Applications/Xcode_26.3.app` is
  a symlink to `/Applications/Xcode-26.3.0.app`.
- `Scripts/build-app.sh all`: exit 0, 136 s; both executables record SDK 27.2
  (`vtool -show-build`).
- `Scripts/test-pre-push.sh`: all 24 checks pass (22 before, plus the
  check of the runs' order, which prints only on failure; new: a failure of
  the app checks stops the push, and the skip without a window server
  session; the order check now includes the app checks after the Intel
  build).
- **The suite, 20 runs in a row on the final bundle: 20/20 passed**, 20–21 s
  each. Per scenario, mean (min–max) seconds: launch 2.6 (2.6–2.8), culling
  4.9 (4.7–5.1), editor 5.0 (4.9–5.2), refusal 4.5 (4.4–4.6), export 3.3
  (3.2–3.5). On the bundle before the `keyboard` condition (the only later
  change to what the suite runs): 20/20 in a row as well. The first run of
  all failed `refusal` on the suite's own byte comparison of the catalog
  (see Not filed), fixed by comparing content; no run failed since.
- **Under load: 7/7 passed** while a full `swift test` ran (load averages
  3.5 to 49): 4 on the final bundle, 3 on the one before; 21–22 s each, no
  scenario slower than 5.7 s. In all, 47 clean runs in a row, which bound a
  per-run flake rate at about 6% (95%); the final bundle's 24 at about 12%.
- Importer (`build/<importer>.app` copy with its own identifier): `wait 1;
  quit` exits 0; `await import; expect files <dir> 2; expect file <f> yes`
  exits 0; `await file <missing> 1` exits 2; `expect files <dir> 3` exits 1
  (expected '3', actual '2'); `await grid` exits 64 (unknown condition);
  an unknown command exits 64.
- Library app probes: `wiat 2` exits 64; `expect items 5` exits 1 (expected
  '5', actual '6'); `await loupe 1.5` in the grid exits 2 after 1.5 s; `expect
  rating IMG_99 3` exits 64 (no such photo); `print rating IMG_00001` prints
  `debug-script: rating IMG_00001 = 0`.
- The last source change (`print <query>` without the query's argument
  printed a line instead of indexing past the end; found reviewing the
  diff) came after the runs above: on its bundle, `build-app.sh all` exit
  0, the suite 5/5, `print rating` prints `debug-script: print rating takes
  1 argument`, and both toolchains' `--build-tests` builds are clean.
- **After code review pass 1** (on `ce9210c`'s bundle):
  - The suite, **12 runs in a row: 12/12 passed**, 27–28 s each; runs 7
    and 10 reversed (`export refusal editor culling checks launch`), 8 and
    11 shuffled (`culling export launch refusal checks editor`, `editor
    checks export culling launch refusal`). Per scenario, mean (min–max)
    seconds: launch 2.6 (2.3–2.7), checks 6.3 (6.2–6.3), culling 5.0
    (4.8–5.2), editor 5.7 (5.6–6.0; the first frame is now awaited),
    refusal 4.6 (4.5–4.6), export 3.4 (3.3–3.6).
  - Under load (a full `swift test` beside it, load averages 4 to 31): 3/3
    passed, 28–29 s. Plus 2 timing runs that built the bundle: passed.
  - Full `swift test`: passed (2153 PhotoCore tests with 1 known issue,
    #346, plus 19 PhotoAppTests), 146 s.
  - Filtered `DebugScriptCheckTests|WriteChainTests`: 10/10 runs (Swift
    6.4.2) and 1/1 (Xcode 26.3), 20 tests each.
  - CI toolchain: `DEVELOPER_DIR=/Applications/Xcode_26.3.app/Contents/Developer
    swift build --build-tests --scratch-path .build-xcode26.3`: exit 0, no
    new warnings.
  - `Scripts/build-app.sh all`: exit 0; both executables record SDK 27.2.
  - `Scripts/test-pre-push.sh`: all passed.
  - The owner's library: its file listing's hash is unchanged
    (`3b540b05…`), no file newer than this session's start; no
    `.apptest` or scratch preferences file, no `test-app.*` folder and no
    app process left.
- Watchdog: with `TEST_APP_LAUNCH_LIMIT=1` the launches are killed (exit
  137), the scenarios fail, and no copy of the app is left running.
- Nothing real touched: every launch passed `--library-root`; the owner's
  library (`~/Library/Application Support/<name>`, 418 files) has no file
  modified since before this session began (`find -newermt`), and its file
  list with sizes and times is unchanged between the middle and the end of
  the session. The suite deletes its preferences domain, the empty
  `<release id>.apptest.plist` that `defaults delete` leaves in
  `~/Library/Preferences` (found and fixed during these runs), and its
  saved window state after each run. No app process left after any run,
  passing, failing or killed.

### Does the suite catch what it claims? (mutation checks)

Each mutation made in a scratch copy of the branch (`git archive HEAD`;
never the worktree), its bundle built there, and the worktree's suite run
against it with `--bundle`:

| Mutation | Result |
|---|---|
| A: `applyCulling`'s write saves color label none (the window still shows the label) | `culling` failed: the relaunch's `expect label IMG_00002: expected '2', actual '0'`; the other four passed |
| B: an edit's undo re-applies the edit instead of the previous stack | `editor` failed: `expect adjust exposure: expected '0', actual '0.5'` after the undo; the other four passed |
| C: the app releases the library lock right after opening the catalog | `refusal` failed: the second copy exited 0 (want 75) and named no process; the other four passed |
| M1 (code review): the write chain counts a write finished before it runs | `WriteChainTests` fails (see L2-C1); the suite does not catch it (by design, see above) |
| M2 (code review): the library app has no checks (`checks = nil`) | all six scenarios fail, exit 64 |
| M2b: missing checks skipped silently, the behavior before L2-C4 | `checks` and `refusal` fail; the other four pass, as the reviewer found before the fix |

## Review findings (layer 2)

Code review pass 1 (`code-review.md`, "Layer 2, pass 1"): no must-fix; four
should-fix and two nits, all fixed in `ce9210c`. Mutations were made in a
scratch copy of the branch (`git archive HEAD`), never the worktree.

| # | What changed | Proof it is closed |
|---|---|---|
| L2-C1 | `idleOnlyWhenEveryWriteHasFinished` holds the *last* write on a latch, waits until it has started, and checks `!isIdle` while it runs, then idle once it has ended. The suite keeps `quit`'s 500 ms (see "No sleep decides a pass" above for why the unit test, not the suite, is where this is caught). | Reviewer's M1 (`unfinishedCount -= 1` moved before `await work()`): `WriteChainTests` fails, `Expectation failed: !chain.isIdle` at the new check (WriteChainTests.swift:85); the other 9 pass. Without the mutation: 10/10 filtered runs (see Results). |
| L2-C2 | `fresh <name>` copies the generated photos to `$work/masters/<name>` and runs `photobench import` there into `$work/<name>`: each scenario has masters of its own (sidecar writing stays on, so culling still writes and proves its sidecar path as before). Scenario names on the command line now run in the order given. | A `--keep` run: the only sidecar is `masters/culling/Shoot-001/IMG_00002.xmp`; `photos/` and every other scenario's masters have none. 12 runs in a row, 4 of them in other orders (reversed twice, two shuffles), all passed. |
| L2-C3 | `isRenderSettled` also needs `loadAwaitingFirstFrame == nil` (set with `state = .ready`, cleared by a `defer` in the load task after its `requestRender`, so no gap, and in `finishSession`) and `regionPrepareTask == nil` (a full-resolution decode for 100% counts as rendering). Loads are numbered so a cancelled load of the same photo, opened again, can't clear the new load's flag. No work added to live frames: one comparison, read only by the script. | The reviewer's probe, `await grid; focus IMG_00003; loupe; await loupe; await render; print viewport`, 3/3: `renders 1 … hist <value>` right after `await render` (before: `renders 0 … hist none`). |
| L2-C4 | `DebugScriptChecks.run(_:_:_:)` (static) ends the run with 64, `<verb>: checks are not available in this build`, when the checks are missing; both apps call it instead of `checks?.run`. New `checks` scenario: `expect items 5` must exit 1, `await loupe 1` in the grid 2, `wiat 1` 64, each with its `FAILED` line. | Reviewer's M2 (`checks = nil`): all 6 scenarios fail (exit 64, "checks are not available"). M2b, M2 with the guard turned back into a silent skip (the old behavior): `checks` fails (`checks-expect: exit 0 (want 1)`, `checks-await: exit 0 (want 2)`) and `refusal` fails; before the fix 4 of 5 passed and only `refusal` failed. |
| L2-C5 | A time limit over 86,400 s is a usage error (64), named in the message. | `awaitRefuses` gains `86400.5`, `1e16`, `1e300`, `inf`, `nan`; `awaitParses` accepts `86400`. Importer probe: `await import 1e300` exits 64, `'1e300' is not a time limit in seconds (more than 0, at most 86400)`. |
| L2-C6 | (a) the typical check has `await keyboard`; (b) `print items` and `print selection` are named as keeping their older lines (ui-checks.md, the `DebugCheckCommands` header, this file), not changed, since earlier QA scripts read those lines; (c) `writes` is described as the window's write chain and list reloads, not sidecar sync, imports or exports; (d) the guide lists `grid` and `keyboard` separately. | Wording; the guide's Help Book builds (`build-app.sh all`). |

Code review pass 2 closed L2-C1 to L2-C6 with nothing new. QA
(`qa.md`, "Layer 2") passed with three findings, fixed after it:

| # | What changed | Proof it is closed |
|---|---|---|
| L2-Q1 (Low) | `print projects` and `print undo` named as keeping their older lines, beside `items` and `selection`, in ui-checks.md, the `DebugCheckCommands` and `DebugScript` headers and this file. Every query was compared with the `print` cases that run before the queries (`case "print" where rest.first == …` in `DebugScript.run`, then `printState`): those four are the only queries with an older line; `library`, `focus`, `mode`, `redo`, `rating`, `flag`, `label`, `adjust`, `preview`, `file`, `files` all reach the query. Not rerouted, since earlier QA scripts read the older lines. | Wording; the probe below shows both older lines. |
| L2-Q2 (Nit) | `print` never ends the run (chosen because `print` has always been a diagnostic that goes on: `nothing to print for …` and the missing-argument line both continue, and earlier QA scripts print state between steps, so ending the run on a bad `print` would turn a harmless dump into a failure). A query it can't read now prints `debug-script: print <query> <args>: <reason>`, with no `FAILED` (`DebugScriptCheck.printLine` in PhotoCore, and `Failure.detail`). Queries no longer name `expect` in their usage text; `expect` adds its own words (`Failure.within`), so `expect adjust bogus 1` says `FAILED expect adjust bogus: unknown adjustment 'bogus'` and `expect rating IMG_99 3` now names its command too (`FAILED expect rating IMG_99: no photo …`, was `FAILED no photo …`); still 64. | New test `printLines` and three new checks in `failureMessages` (`DebugScriptCheckTests`, 11 tests now). Probe `await grid; print adjust bogus; print rating IMG_99; print files <missing>; print rating; quit`, before: `debug-script: FAILED expect adjust: unknown adjustment 'bogus'`, `debug-script: FAILED no photo 'IMG_99' in the list of 6`, `debug-script: FAILED expect files: no folder at …`, exit 0. After: `debug-script: print adjust bogus: unknown adjustment 'bogus'`, `debug-script: print rating IMG_99: no photo 'IMG_99' in the list of 6`, `debug-script: print files …: no folder at …`, `debug-script: print rating takes 1 argument`, exit 0; the same `print projects` / `print undo` give `projects [photos=6 folder] \| sidebar shows …` and `undo '-' redo '-'`. |
| L2-Q3 (Nit) | The importer gains `print` (two lines in `ImporterDebugScript.run`, through the shared `DebugScriptChecks.printLine`): `print file <path>` and `print files <folder>`; anything else prints `nothing to print for …`, as in the library app. Documented in ui-checks.md and the importer's header. QA's note: arguments are one word, so a `file`/`files` path can't contain spaces, now said in ui-checks.md and here. | Importer probe: `print files <photos>/Shoot-001` → `files … = 6`, `print file <photos>` → `file … = yes`, `print files <missing>` → `print files …: no folder at …`, `print grid` → `nothing to print for grid`, exit 0. |

After these fixes: `swift build` clean; `DebugScriptCheckTests|WriteChainTests`
21 tests passed; `Scripts/build-app.sh all` exit 0; `Scripts/test-app.sh` 3/3
runs passed (6 scenarios, 27 s each); the Xcode 26.3 `--build-tests` build
clean; `Scripts/test-pre-push.sh` all passed; no scratch preferences file or
app process left.

## README (layer 2)

For the product manager at Ship:

- The pre-push paragraph (README line ~389): the hook now also builds the
  app bundle and runs `Scripts/test-app.sh` after the Intel build; it skips
  that step without a window server session (an SSH login), and adds about
  2 to 3 minutes to a push.
- The commands: `Scripts/test-app.sh` (the scripted app checks; `--bundle
  PATH`, `--keep`, scenario names, run in the order given).

## Open questions (layer 2)

None blocking. For the owner:

- **Push time.** The new step adds about 1.8 minutes to a push with no
  source change since the last bundle build, about 2.5 with an app change
  and about 3 cold (table above). About 70 s of it is the release build
  recompiling after the hook's debug builds. Option: `build-app.sh` builds
  in a scratch path of its own (say `.build-app`), so debug and release stop
  invalidating each other; the step would then cost about 25 s when nothing
  changed. Cost: a change to `build-app.sh`, about 1 GB more on disk, and a
  cold first build there. Not done: it changes where every bundle build
  keeps its products, which is the owner's call.
- **Windows during a push.** Launches are never activated, so they don't
  take the keyboard, but the app's window appears and closes seven times
  during the step (about 20 s).
- **CI.** Not added (CI's paravirtualized GPU and its known signal 11). A
  possible later step, with `launchctl managername` deciding as here.
- `CLAUDE.md` should mention the suite and the checks (proposed text in the
  report).

## Not filed (layer 2)

- A refused launch on a catalog from a newer build leaves the catalog's
  content unchanged but adds a free page to its file: GRDB creates and drops
  a table when it opens a WAL database (`grdb_issue_102`, `Database.swift`)
  before the schema check runs. Content is what "your library wasn't
  changed" means; the suite compares `sqlite3 .dump`.
- Unknown subcommands (`activity …`, `import …`, `adjust mask …`) still
  print a line and go on rather than ending the run; only unknown top-level
  commands, conditions and queries fail it.
- Debug and release builds in one `.build` invalidate each other (above);
  it costs every bundle build after a test run, not only the hook's.
