Issue: #403 · Complexity: Hard

# App-layer tests: implementation status

Owner: swift-macos-engineer. Task (Type `Task`; no PRD or design) for issue
#403, layer 1 of 2: model tests for the app target. Branch
`feature/app-layer-tests`, cut from `origin/develop` at `66d34d1` (after
PRs 393 and 394).

**Status: Done (layer 1).** Layer 2, the deterministic debug script, is not
started: the owner sees layer 1 first (see "Left for layer 2"). Next:
code-reviewer on opus (Complexity Hard; the tests drive the undo and
`persist` chain), then qa-tester. No UI changed, so no design review.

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
  (`withObservationTracking`), with no clock; a condition that never comes
  true is ended by the suite's `.timeLimit(.minutes(1))`, which also
  resumes the wait.
- `Support/EventUndoManager.swift`: an `UndoManager` subclass that groups
  the way AppKit's event loop does, without it: the first registration of a
  simulated event opens its group and the event's end closes it, so an event
  that registers nothing leaves no step (`UndoManager` keeps empty groups,
  found by the first run of the gesture test). It counts registrations, so a
  test can say "exactly one". `groupsByEvent` itself can't be used: it
  closes its group when the main run loop next goes idle, a matter of timing
  in a test run.
- `CullingUndoTests.swift` (7), `AdjustmentEditorTests.swift` (6),
  `PublishModelTests.swift` (4); the list is below.

### Tests

Culling and undo through the library model:

1. `aRatingShowsAtOnceAndReachesTheCatalogOnTheWriteChain`: the model shows
   the rating before the write; after the chain, the catalog has it, the
   other photo is untouched, the undo step is named Set Rating.
2. `undoThenRedoRestoresTheModelAndTheCatalog`: flag, undo, redo, each in
   the model at once and in the catalog after the chain.
3. `undoStepsLandInTheOrderTheyWereMade`: rating, flag, label queued
   without waiting, then three undos; the catalog passes back through each
   earlier state.
4. `undoAndRedoQueuedBackToBackLandInOrder`: two ratings, undo, undo, redo
   queued with no wait; model and catalog end on the first rating.
5. `aChangeToASelectionIsOneUndoStep`: a label on three selected photos;
   one undo puts all three back and leaves nothing to undo.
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
9. `undoAndRedoOfAnEditReachTheCatalog`: two edits, two undos, two redos;
   editor and catalog agree at each step; six History entries.
10. `theLastFrameBecomesTheSavedEditsPreview`: after a drag and its
    release, the editor's live frame of the saved values goes into the
    memory cache as the new edit's preview and `showsLive` turns off (the
    render loop, on the GPU).
11. `movingToAnotherPhotoLeavesNothingOfTheOneBefore`: with an edit saved,
    a frame, a histogram, the camera matte survey, Edit Spots on and Show
    Original on, moving to another photo leaves, before it loads: state
    loading, the new item, identity values (on screen and saved), no frame,
    no histogram, `showsLive`, `showsOriginal` and `isEditingSpots` off, no
    crop session, no camera matte survey, no selected mask; then it loads
    its own (identity) stack from its own file.
12. `undoReachesAPhotoNoLongerOpen`: edit A, move to B, edit B, undo twice:
    both stacks revert in the catalog, B stays open; redo reaches A only.
13. `anEditToAPairsRawLeavesItsJPEGAlone`: edits are per file.

Publish model with Apple Photos (`FakePhotoLibrary`; a `PublishModel` of
the test's own, with a `UserDefaults` suite removed afterwards):

14. `aRunAddsEachPhotoAndRecordsItsResults`: File ▸ Publish… on two photos
    chooses Apple Photos (no server), Publish starts and closes the sheet;
    the run completes with 2 published, Photos got 2 adds and no access
    request, the catalog records both (`remotePublication`).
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
   `await library.settle()` before reading the catalog.
4. Wait on the model's own completion points, never a sleep: `settle()` for
   the write chain, an awaited async method, or `waitUntil { … }` on a
   property the Observation framework tracks (not `@ObservationIgnored`:
   `items` and `editor.frame` are ignored, so wait on `itemsRevision` or
   `frameRevision` and read them after).
5. Use `FakePhotoLibrary` for Photos and `FakeImmichServer` for a server.
   Never touch `UserDefaults.standard` outside `TestDefaults`.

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

**Builds**

| Command | Result |
|---|---|
| `swift build --build-tests` (Swift 6.4.2) | Clean; no warning from `Tests/PhotoAppTests` (files touched and recompiled to check) |
| `DEVELOPER_DIR=/Applications/Xcode_26.3.app/Contents/Developer swift build --build-tests --scratch-path .build-xcode26.3` (CI toolchain, Swift 6.2.4) | Clean, no warnings |
| `Scripts/build-app.sh all` | Exit 0; `build/Gus.app` and `build/Gus Importer.app` both record `sdk 27.2`, `minos 15.0` (`vtool -show-build`) |

**Tests**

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
`PublishModel` (with its own preferences suite); the preferences pinned in
the argument domain are the same constant values for every test. The
`.timeLimit(.minutes(1))` bounds a wait that never ends. Run count: 54 clean
runs of the suite (43 default, 11 under Xcode 26.3, counting the full runs),
which rules out a flake rate of about 1 in 18 or worse at roughly 95%
(`docs/WORKFLOW.md`, Determinism claims).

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
