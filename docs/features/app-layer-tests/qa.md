# App-layer tests (layer 1): QA

Owner: qa-tester. Date: 2026-12-14. Step 4 of `docs/WORKFLOW.md`.
Tested: `feature/app-layer-tests` at 2bd571f, on an M4 Pro Mac, macOS 27.2
(Darwin 27.2.0), default toolchain Xcode 27 (Swift 6.4.2, SDK 27.2) and the CI
toolchain Xcode 26.3 (Swift 6.2.4). Issue #403, Type Task, Complexity Hard.
Layer 1 only: layer 2 (deterministic debug script, pre-push hook) is not in
this branch by design.

## Verdict

Passes. The new `PhotoAppTests` target is deterministic (25 of 25 filtered
runs plus 3 full runs, no failure, no signal 11), safe (the owner's library,
Keychain, Preferences and Photos were not touched by any test or by my
launch) and disturbs nothing else (the 2142 PhotoCore tests pass unchanged
with one known issue, #346). No production code changed, and the app builds
and launches as before. One coverage finding (Q1, Should fix, small) from my
own mutation: a selection whose photos hold different values is not tested,
and the suite misses a mutation there. It does not block sign-off. Nothing
needs a person.

## Acceptance criteria

There is no PRD. Checked against the issue's layer-1 text and `status.md`'s
claims.

| Claim | How | Evidence | Result |
|---|---|---|---|
| Nothing under `Sources/`, `Scripts/`, `.github/` changed; `Package.swift` only gains the test target | Script | `git diff origin/develop...HEAD --stat` (Script 1) | Pass |
| A `PhotoAppTests` target imports the app target and runs under `swift test` on both toolchains | Test | 25 filtered runs, 18 tests in 3 suites each | Pass |
| The 18 tests are deterministic | Test | 16 default plus 6 CI-toolchain filtered runs, plus 3 full runs, all passed | Pass |
| The new target does not disturb existing suites | Test | 3 full `swift test` runs: 2142 PhotoCore tests, 1 known issue (#346), same as `status.md`'s baseline | Pass |
| Tests touch nothing real: no real library, Keychain, Photos, leftover temp folders or processes | Script | Script 3 (before and after diffs) | Pass (TCC unreadable, see below) |
| The app is unaffected: both bundles build, SDK as expected, a launch behaves | Script | Scripts 4 and 5 | Pass |
| The tests bite (fail without the behavior they name) | Script | My own mutation, Script 6 | Pass for what the engineer and reviewer named; one gap (Q1) |

## Findings

**Q1 (Should fix, small): no test has selected photos with different values.**
`aChangeToASelectionIsOneUndoStep` (test 5) labels three photos that all
start identical (no rating, no flag, no label). `applyCulling` groups the
targets by their new values and writes one catalog call per group
(`LibraryModel.swift`, `applyCulling`), so test 5 only ever exercises one
group. Mutation: `for (value, ids) in groups.prefix(1)` in the persist
closure, which writes only one group and drops the rest.
- Steps: apply the mutation in a scratch copy; `swift test --filter
  PhotoAppTests`.
- Expected: some test fails, since a label on photos with different ratings
  would reach only some of them.
- Actual: 3 of 3 runs passed, 18 of 18 tests. The same mutation is a real
  bug: a probe test of my own (in the scratch copy only, not in the
  checkout) rates A 1 star and B 3 stars, selects A to C, sets Blue, and
  expects all three Blue in the catalog. It failed under the mutation
  (`ProbeTests.swift:23`, "Expectation failed: colorLabels == [.blue, .blue,
  .blue]") and passed on the unmutated code.
- Fix for the engineer: in test 5 (or a new test) give the photos different
  ratings or flags before the selection-wide change, and check the catalog
  and the undo for each (undo also groups by each photo's previous values).
  A miss here is a coverage gap in the suite, not a defect in the app.

No other finding.

## Scripts

Everything ran in the worktree at 2bd571f unless noted. Scratch files are
under `/private/tmp/claude-501/s/284674967493/scratchpad`.

**Script 1: diff scope.**
`git diff origin/develop...HEAD --stat`: 9 files, 1521 insertions, all under
`Tests/PhotoAppTests/`, `docs/features/app-layer-tests/` and `Package.swift`
(4 lines: the `.testTarget` `PhotoAppTests`, dependencies `PhotoApp`,
`PhotoCore`, `PhotoUI`, `PhotoFixtures`). `git diff origin/develop...HEAD
--stat -- Sources Scripts .github` is empty. No new package dependency.

**Script 2: determinism and the rest of the suite.**

| Run | Count | Result |
|---|---|---|
| `swift test --filter PhotoAppTests` (default toolchain) | 16 | 16 of 16 passed, 18 tests in 3 suites; suite time 1.326 to 1.413 s |
| `DEVELOPER_DIR=/Applications/Xcode_26.3.app/Contents/Developer swift test --filter PhotoAppTests --scratch-path .build-xcode26.3` | 6 | 6 of 6 passed; 1.331 to 1.414 s |
| Full `swift test` (default toolchain) | 3 | 3 of 3 passed. PhotoCore: 2142 tests in 271 suites, 1 known issue each time (`A small negative Exposure or Highlights does not brighten a raw (#346)`, `failsUntilFixed`); 128.2, 126.1 and 122.9 s. PhotoAppTests: 18 tests, 1.495, 1.504, 1.511 s. Wall 133.4, 131.3, 128.2 s |

No signal 11 (#77), no failure, no warning in any run. The new suite adds
about 1.5 s to a full run (its bundle runs after PhotoCore's); the wall
times match `status.md`'s 126.8 to 130.1 s. With the engineer's and the
reviewer's runs the suite has about 150 clean runs, which with the
structural argument in `status.md` supports "deterministic". My own 25
filtered and 3 full runs alone rule out a flake rate of about 1 in 9 or
worse at roughly 95%; they do not stand without the structural argument and
the earlier counts.

**Script 3: nothing real touched.** Before the first run I recorded, and
after the last run I diffed:
- The owner's library (`~/Library/Application Support/Gus`): 418 files,
  mtime and size of each, newest 2026-12-13 19:33. After: identical. The
  `Application Support` folder list is unchanged.
- The login Keychain item list (`security dump-keychain`, service and
  account lines, 348 lines): identical before and after. No item added.
- `$TMPDIR`: 0 `PhotoAppTests-*` folders before and after.
- Processes: no `exiftool` and no `Gus` process at any point. One
  `swiftpm-testing-helper` for a `TLTests` bundle (another session's scratch
  path, started at 12:40, before my first run) was running; it is not mine
  and I left it alone.
- `~/Library/Preferences`: 103 new files after all runs. 84 are
  `PhotoAppTests.publish.<uuid>.plist`, each 42 bytes (an empty domain), left
  by the four publish tests (`removePersistentDomain` empties the domain but
  cfprefsd keeps the file; `PresetsViewChoiceTests` already does the same).
  The other 18 come from existing PhotoCore suites (`PresetsViewChoiceTests`
  3, `SourceViewSettingsTests` 9, `VideoExportTests` 3, `photocore-tests` 3)
  and the last is `me.sesser.gus.debugtest.qa403.plist` from my smoke launch,
  which I removed. `swiftpm-testing-helper.plist` (the runner's own domain)
  is unchanged in size and date (102 bytes, 12:06): it holds
  `browser.groupPairs = 0` and `edits.lutCollection = builtIn`, the two
  writes the tests cause, masked by the pinned argument domain. The existing
  suites also leave `TemporaryDirectory.*`, `golden-bayer-*.dng`,
  `lens-corrections-*` and similar in `$TMPDIR`; none are from
  `PhotoAppTests`.
- Photos: I could not read the TCC database (`~/Library/Application
  Support/com.apple.TCC/TCC.db` refuses without Full Disk Access), so I have
  no direct check that no Photos entry appeared. The evidence is indirect: no
  prompt reached the screen during any run, the harness fails any test that
  does not get `InMemoryKeyStore` and a nil Photos library (`ScratchLibrary.make`'s
  `#require`, checked by the reviewer), and `grep -rn "import Photos\|SystemPhotoLibrary" Tests/PhotoAppTests`
  finds nothing: the tests use `FakePhotoLibrary` only.

**Script 4: the app builds.** `Scripts/build-app.sh all`: exit 0 (83 s; the
release products were up to date, so the compile steps took 0.2 s and the
bundle, help book and signing steps ran). `vtool -show-build` on
`build/Gus.app/Contents/MacOS/Gus` and `build/Gus Importer.app/Contents/MacOS/Gus
Importer`: `platform MACOS`, `minos 15.0`, `sdk 27.2` for both.

**Script 5: scripted smoke launch.**
```
swift run -c release photobench generate --output $S/src --jpeg 12 --pairs 2
swift run -c release photobench import --library-root $S/lib --source $S/src
cp -R build/Gus.app $S/GusQA.app
plutil -replace CFBundleIdentifier -string me.sesser.gus.debugtest.qa403 $S/GusQA.app/Contents/Info.plist
codesign --force --deep --sign - $S/GusQA.app
$S/GusQA.app/Contents/MacOS/Gus --library-root $S/lib --debug-script "wait 2; print items; quit"
```
(`photobench generate` also made its default 100 DNG and 100 HEIC files; the
import took 216 files.) Exit 0, one line: `debug-script: items IMG_00001:0 …
IMG_00012:0` (12 items, all with 0 stars, in the first view). It started,
ran the script, and quit. No process was left; the real library was
untouched (Script 3). The `Sources/` tree is identical to `origin/develop`,
so I did not build a second copy of `develop` for comparison: the same
sources give the same executable behavior. The scratch library, its source
files and the copy of the bundle were removed afterwards. No `open`, no
launch without `--library-root`.

**Script 6: my own mutation (not in the engineer's M1 to M7 or the
reviewer's A to C).** In a scratch copy of the tree
(`$S/mut`, rsync without `.build`, `.git` and `build`; the worktree was never
changed; removed afterwards): in `applyCulling`'s `persist` closure,
`for (value, ids) in groups` became `groups.prefix(1)`. `swift build
--build-tests` clean (62 s). `swift test --filter PhotoAppTests`, 3 runs:
3 of 3 passed with 18 tests (1.466, 1.444, 1.479 s). So the suite misses
it; see Q1. With the probe test described in Q1 added to the scratch copy,
the probe failed under the mutation and passed with the mutation reverted
(confirmed `LibraryModel.swift` identical to the checkout's).

## For a person

Empty. Nothing visible changed, and nothing in this branch needs eyes.
(Not asked, by the owner's standing rulings: VoiceOver, macOS 15 or 26,
HDR displays.)

## Not filed

- 84 empty `PhotoAppTests.publish.<uuid>.plist` files in
  `~/Library/Preferences` after my runs (670 in all with earlier sessions').
  Same pattern as `PresetsViewChoiceTests`; clutter, not a failure (already
  in `code-review.md`). Cheap to clear by hand: `rm
  ~/Library/Preferences/PhotoAppTests.publish.*.plist`.
- The existing PhotoCore suites leave many files in `$TMPDIR` (lookup
  folders, synthetic DNGs). Not this branch's change.
- `Scripts/build-app.sh all` re-used up-to-date release products, so the
  Swift compile for the app was not re-run by my invocation; the branch's
  Sources are identical to `develop`'s, and the engineer's own build record
  (`status.md`) covers a cold build.

## Follow-up

Rerun, 2026-12-14, on `feature/app-layer-tests` at b5e6cd0 (the engineer's fix
for Q1 and the in-memory publish preferences; same Mac and toolchains). Short
rerun by the coordinator's brief: no full `swift test`, bundle build or
smoke launch, since no production code changed.

**Verdict: Q1 Fixed. The branch still passes.** Nothing is open for a person.

| Item | Result | Evidence |
|---|---|---|
| Q1: the suite catches a selection with different values | Fixed | My mutation (`for (value, ids) in groups.prefix(1)` in `applyCulling`'s `persist` closure), in a fresh scratch copy of b5e6cd0 (removed afterwards; the worktree was not changed): 3 of 3 runs failed. The new `aChangeToPhotosWithDifferentValuesKeepsEachOnesOwn` failed each time: `CullingUndoTests.swift:158` (the change, 3 of 3), `:163` (the undo, 2 of 3) and `:167` (the redo, 3 of 3), "Expectation failed: library.stored(before.keys) == after" or `== before`. No other test failed; the run was 19 tests, 2.4 to 2.5 s. (The undo check at `:163` failed in runs 2 and 3 only; which group `prefix(1)` keeps depends on dictionary order, so the undo check can pass by chance. The change and redo checks failed in all 3 runs.) |
| No `PhotoAppTests.publish.*` file is left | Fixed | `ls ~/Library/Preferences`: 0 `PhotoAppTests*` files before (the owner had cleared them) and 0 after 8 suite runs (5 default toolchain plus 3 Xcode 26.3). The directory listing is identical before and after, so the runs created no file there. `swiftpm-testing-helper.plist` is unchanged (102 bytes, same date; `defaults read` shows the same two keys, `browser.groupPairs = 0` and `edits.lutCollection = builtIn`, written by the library model tests and masked by the pinned argument domain). Files in that folder that changed in the same minutes (`photocore-tests-*`, `SourceViewSettingsTests-*`, `PresetsViewChoiceTests.*`, Apple's own) came from other sessions' PhotoCore runs and system daemons; I ran only `PhotoAppTests`. A later listing shows none of them, and none of them belongs to this target. |
| Suite passes on both toolchains | Pass | Default toolchain 5 of 5 (19 tests in 3 suites; 1.381 to 1.447 s). Xcode 26.3 (`--scratch-path .build-xcode26.3`) 3 of 3 (1.401 to 1.439 s). No warning, no failure. |
| Still no production change | Pass | `git diff origin/develop...HEAD --stat -- Sources Scripts .github` is empty. The commit since my first pass (b5e6cd0) touches `CullingUndoTests.swift` (+61), `PublishModelTests.swift`, the new `Support/MemoryDefaults.swift` and `status.md` only. |

Not rerun, as agreed: the full suite, the bundle build, the smoke launch,
the Keychain, library and `$TMPDIR` checks. A stray `swiftpm-testing-helper`
for another session's `TLTests` bundle (pid 46798, started 12:40) is still
running; not mine.

### Owner's sign-off

Recorded 2026-12-14, relayed by the main session. The owner signed off on
layer 1 of #403 on 2026-12-14, in the main session, with the words "Sign off",
answering "Do you sign off on layer 1 of #403?".

- Commit signed off: `177c8c4` (the branch head). The test code last changed at
  `b5e6cd0`, which the rerun above tested; `177c8c4` changed comments and
  `status.md` only.
- Checks left open: none. The "For a person" list is empty.
- Not in this branch: layer 2 of the issue (the deterministic debug script and
  the pre-push hook) and Immich publishing through `PublishModel`. #403 stays
  open after its pull request.
