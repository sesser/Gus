Issue: #403 · Complexity: Hard

# App-layer tests: implementation status

Owner: swift-macos-engineer. Task (Type `Task`; no PRD or design) for issue
#403, layer 1 of 2: model tests for the app target. Branch
`feature/app-layer-tests`, cut from `origin/develop` at `66d34d1` (after
PRs 393 and 394).

**Status: Done (layer 1), code review findings C1 to C5 and QA finding Q1 fixed** (see
"Review findings"). Layer 2, the deterministic debug script, is not
started: the owner sees layer 1 first (see "Left for layer 2"). Three code
review passes and QA with its rerun are done, with no open findings (C6
and C7, wording only, fixed after the third pass). Next: the owner's
sign-off. No UI changed, so no design review.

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
