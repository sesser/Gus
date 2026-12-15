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

---

# Layer 2: deterministic debug script and the pre-push suite: QA

Owner: qa-tester. Date: 2026-12-14. Step 4 of `docs/WORKFLOW.md`.
Tested: `feature/debug-script-harness` at `677a820` (on `origin/develop`
`194c49d`), on an M4 Pro Mac (14 cores), macOS 27.2.1 (26B131, Darwin 27.2.0),
default toolchain Swift 6.4.2 with SDK 27.2. The Xcode 26.3 toolchain was not
run by me (the reviewer and engineer built with it; the hook's Xcode 26.3 step
was stubbed in my hook runs, see "Hook, end to end"). Issue #403, Type Task,
Complexity Hard. Scratch work was under
`/private/tmp/claude-501/s/284674967493/scratchpad` and is removed. Every launch
passed `--library-root` (the importer ignores it: it has no library), none
used `open`, none was activated.

## Verdict (layer 2)

**Layer 2 passes.** Every check the issue names holds: `await` and `expect`
work in both apps with the statuses 1, 2 and 64; the six scenarios passed in
all 23 suite runs (20 of six scenarios, 3 of a subset) with no failure, in the
default order, in five other orders, under load up to a load average of 38,
throttled to background priority, and two suites at once; the hook runs the
suite after the tests, skips a docs-only push and `SKIP_PRE_PUSH_TESTS=1`,
and a failing suite stops the push; the warm added time is 112 s and 154 s,
inside the 3-minute budget. The suite caught all four production breaks I
made (and every one of the engineer's earlier ones is still covered). Three
small findings (L2-Q1 to L2-Q3), all documentation or wording, none blocks
sign-off. Nothing real was touched. One thing could not be tried for real:
the skip without a window server session (no SSH login was possible here);
it is the one open check for the owner (P-L2-1).

## Acceptance criteria (layer 2)

| # | Requirement (issue #403, layer 2) | How | Evidence | Result |
|---|---|---|---|---|
| 1a | `await <condition> [arg] [seconds]` waits on a condition, `wait <seconds>` still works | Script, Test | Every condition once in the library app (`grid keyboard writes loupe render import export publish file`) and in the importer (`import file`); `await grid 10`, `await grid 0.001`, no limit; `wait 0.2; wait 1; wait`; `DebugScriptCheckTests` (10) in the full `swift test` | Pass |
| 1b | `expect <query> [arg] <value>` compares and asserts | Script, Test | Every query once (`items library projects selection focus mode undo redo rating flag label adjust preview file files`); value with spaces; `0.5` against `0.50`; see "Probes" | Pass |
| 1c | A failed check exits non-zero: 1 mismatch, 2 timeout, 64 unknown command, condition, query, usage or checks unavailable | Script, Test | About 70 probe launches, each exit status and its `debug-script: FAILED …` line recorded in "Probes"; suite scenario `checks` (exit 1, 2, 64 with their lines); checks unavailable by M2 (engineer's, reviewer's) | Pass |
| 2a | `Scripts/test-app.sh` with six scenarios: launch, checks, culling, editor, refusal, export | Script | 23 runs, "Suite runs" below | Pass |
| 2b | No pass depends on a sleep | Script, read | `grep -nE "(^\|[;\" ])wait [0-9]\|sleep" Scripts/test-app.sh` finds nothing; scripts use `await` and `expect` only; the only waiting in the script is a 50 ms poll of a process and the 120 s watchdog; passes under load 38, throttled (`taskpolicy -b`, 2.3 times slower) and with two suites at once | Pass |
| 2c | Scenarios catch what they claim | Script | Mutations, 4 of mine and the engineer's 3 and the reviewer's 2 | Pass |
| 3a | The hook runs the suite after the tests | Script | Hook run A, `Scripts/test-pre-push.sh` (24 ok, including the order check) | Pass |
| 3b | A docs-only push runs nothing | Script | Hook run B (0 stub calls, 0.05 s) and `test-pre-push.sh` | Pass |
| 3c | `SKIP_PRE_PUSH_TESTS` skips everything | Script | Hook run C (0 stub calls, 0.04 s) | Pass |
| 3d | A suite failure stops the push | Script | Hook run D (exit 1, remote unchanged) | Pass |
| 3e | Without a window server session the suite is skipped with a message, not failed | Script (stand-in), Person | Hook run E and `test-pre-push.sh` with a stand-in `launchctl` print the skip and exit 0; a real SSH login was not possible (Remote Login is off; `ssh localhost` is refused) | Open (P-L2-1) |
| 4 | Adds no more than about 3 minutes to a warm push | Script | 112 s (no source change, after a full `swift test`) and 154 s (after a small PhotoApp change); cold 179 s | Pass (warm); cold is at the edge |
| 5 | Nothing real is touched (library, login Keychain, Photos, network) | Script | "Nothing real touched" below; the publish probes used the in-memory fake only | Pass |
| 6 | Scripts documented elsewhere still run (unknown commands now end with 64) | Script | "Existing scripts" below | Pass |

## Runs

Same Mac throughout. Other sessions were working on it, so the load averages
below were never quiet (3 to 12 at rest).

| Run | Result |
|---|---|
| `swift build` | Clean, no warning (up to date: 0.6 s) |
| Full `swift test`, twice (once alone, once with suite runs beside it) | 2 of 2 passed: PhotoCore 2153 tests in 272 suites with 1 known issue each time (`A small negative Exposure or Highlights does not brighten a raw (#346)`, `failsUntilFixed`), 127.9 s and 126.4 s; PhotoAppTests 19 tests in 3 suites, 1.54 and 1.53 s; wall 2:13 and 2:14. No signal 11 |
| `Scripts/test-pre-push.sh` | All 24 checks ok, "all passed" |
| `Scripts/build-app.sh all` | Exit 0, 84 s (warm); both executables `minos 15.0`, `sdk 27.2` (`vtool -show-build`) |
| Stray files after `swift test` | 13 new files in `~/Library/Preferences` from existing PhotoCore suites (`SourceViewSettingsTests-*` 6, `VideoExportTests.*` 3, `PresetsViewChoiceTests.*` 2, `photocore-tests-*` 2); none from `PhotoAppTests`, `.apptest` or this branch's code (see Not filed) |

### Suite runs (`Scripts/test-app.sh`)

23 runs, all passed, none flaky. Every one used the final bundle
(`build/Gus.app` at `677a820`).

| # | How | Wall | Notes |
|---|---|---|---|
| 1 | Built the bundle (warm, right after the full `swift test`) | 112 s | The timing for "warm, no source change"; the suite itself 28 s; load 10 at start |
| 2 to 7 | `--bundle`, default order | 28 to 30 s | Load 3 to 5 |
| 8 | Reversed: `export refusal editor culling checks launch` | 29 s | |
| 9 | Shuffled: `culling export launch refusal checks editor` | 29 s | |
| 10 | Shuffled: `editor checks export culling launch refusal` | 29 s | |
| L1, L5 | Default order, a full `swift test` running beside | 30 s, 28 s | Load 10 to 38 |
| L2 | `launch checks export editor refusal culling` under load | 29 s | |
| L3, L4, L6 | Subsets under load: `refusal culling`; `editor export launch checks`; `export culling editor` | 10 s, 19 s, 14 s | Order as given; all passed |
| L7 | `refusal editor checks launch export culling` under load | 28 s | |
| C1a, C1b, C2a, C2b | Two suites at once (default order, and `culling editor export launch refusal checks`), twice | 28 s each round | Each has its own libraries and temp folder; both preference-domain deletes and saved-state deletes ran at the same time; no interference |
| T1, T2 | `taskpolicy -b` (background priority, throttled) | 67 s, 66 s | Scenarios 2 to 2.5 times slower (checks 16 s, editor 15 s); all passed |

Per scenario over the 16 runs that reported it, mean (min to max) seconds:
launch 2.6 (2.3 to 2.9), checks 6.4 (6.2 to 6.6), culling 5.0 (4.8 to 5.6),
editor 5.8 (5.5 to 6.3), refusal 4.7 (4.5 to 5.0), export 3.4 (3.3 to 3.7). Under a
load average of 38 no scenario was more than 0.6 s slower: the time is almost
all the script's own fixed pauses and the app's start, so the suite does not
ride on timing. With the engineer's 12 and 20 and the reviewer's 10 runs, the
count of clean runs on these scripts is well over 60.

Also run: `TEST_APP_LAUNCH_LIMIT=1 Scripts/test-app.sh --bundle … launch` fails
the scenario (`still running after 1 s, killed`, exit 137, exit status of the
suite 1) and leaves no process; a `SIGTERM` to the suite 4 s in (mid-launch)
ends it with 130, leaves no `Gus` process, no `test-app.*` folder and no
`.apptest` preference file.

### Timing of the added push time

| Case | How measured | Added | Budget (about 3 min, warm) |
|---|---|---|---|
| Warm, no source change, right after a full `swift test` | `time Scripts/test-app.sh` in the worktree, straight after the `swift test` | **112 s** (suite 28 s; the rest is the release rebuild the debug build forces) | Inside |
| Warm, after a small PhotoApp change | Scratch copy (`git archive HEAD`, own `.build`): comment appended to `DebugCheckCommands.swift`, `swift build --build-tests` (7 s, untimed, as the hook's tests would leave it), then `time Scripts/test-app.sh` | **154 s** (suite 27 s) | Inside |
| Cold | Same scratch copy, no `.build`: `swift build --build-tests` (69 s, not counted), then `time Scripts/test-app.sh` | **179 s** | At the edge of 3 min (not a warm case) |

The engineer's figures were 114, 155 and 179 s, so all three reproduce. The
cold figure is a hook after a fresh clone or after `swift package clean`; it
is at the budget, not over it. The hook's own real `swift test` steps were
stubbed in the scratch runs (below), so the real hook's total is the existing
tests plus these figures.

### Hook, end to end

A scratch repository (`git init`, `git archive HEAD` of the branch, committed
unsigned in the scratch repo only; no remote named `origin`) with a bare
scratch repository as its remote, `core.hooksPath` = `Scripts/hooks`. A stub
`swift` ahead of `PATH` recorded and skipped `swift test` (both toolchains)
and the Intel build, and ran the real `swift` for everything else, so the real
`Scripts/test-app.sh` built the bundle and ran the real suite. The real remote
was never touched.

| Run | Change pushed | Result |
|---|---|---|
| A | A code push (first push, no base) | Exit 0 in 105 s. Output: tests, tests again with Xcode 26.3, Intel build, "building the app and running its scripted checks", the six `ok` lines, "6 passed, 0 failed". The stub recorded the three calls in order: `default test`, `…Xcode_26.3… test --scratch-path .build-xcode26.3`, `default build --triple x86_64-apple-macosx15.0 --scratch-path .build-intel`. The remote ref advanced |
| B | A commit touching only `docs/qa-note.md` | `pre-push: no code changes, tests skipped.` Exit 0 in 0.05 s, 0 stub calls, ref advanced |
| C | A one-line code change with `SKIP_PRE_PUSH_TESTS=1` | `pre-push: SKIP_PRE_PUSH_TESTS is set, tests skipped.` Exit 0 in 0.04 s, 0 stub calls, ref advanced |
| D | The `launch` scenario's `expect items 6` changed to `expect items 7` in `Scripts/test-app.sh`, plus the earlier code change | The suite ran: `FAIL launch … launch: exit 1 (want 0)`, `debug-script: FAILED expect items: expected '7', actual '6'`, the other five `ok`, `test-app: 5 passed, 1 failed`, `pre-push: failed, push stopped.`, `error: failed to push some refs`. `git push` exit 1; the remote ref was exactly what it was before (`213b0a4…`) |
| E | A code change with a stand-in `launchctl` printing `Background` ahead of `PATH` | `test-app: skipped: no window server session here (launchctl managername: Background), so the app can't open its window.` Exit 0 in 0.2 s (no bundle build, no photobench); the push went through |

The hook's decision to skip a docs-only push or an unset code change also
holds in `Scripts/test-pre-push.sh` (24 ok).

### No window server session (a real SSH login)

Not tried for real. `ssh -o BatchMode=yes localhost true` gives `Connection
refused` (Remote Login is off, port 22 closed). I did not turn it on, change
a setting or look for another way to get a non-Aqua session (a launchd agent
limited to the `Background` session would be a system change). The skip rests
on `launchctl managername` printing something other than `Aqua` in an SSH
login (documented by Apple; `Aqua` here), and was shown with a stand-in
`launchctl` in run E, in `test-pre-push.sh`, and by the engineer. See P-L2-1.

## Probes

Scripts written for this pass. A scratch bundle copy with its own identifier
(`me.sesser.gus.debugtest.qa403l2`, and the importer's with
`me.sesser.gus.importer.debugtest.qa403l2`), re-signed ad hoc, run with
`--library-root <copy of a six-photo photobench library>` (a fresh copy per
launch), `$P` the scratch folder. Library app: 6 photos `IMG_00001` to
`IMG_00006` in one project (`Shoot-001`). About 70 launches. Each row: script,
the status I expected and got (they matched unless a row says otherwise, and
the few rows that deliberately end in a failing check say so), and the
`debug-script:` line.

Every launch ended with `quit` or with a failure; none was left running.

### Every condition, both apps

| Script | Exit | Shows |
|---|---|---|
| `await grid; await keyboard; await writes; await import; await export; await publish; await file $P/photos; await grid 5; await keyboard 5; quit` | 0 | All eight library conditions and `file` hold on a quiet library; with and without a limit |
| `await grid; await keyboard; focus IMG_00003; loupe; await loupe; await render; … adjust exposure 0.5; await render; await writes; …; undo; await render; await writes; …; redo; …; grid; quit` (full form in "Query round trip" below) | 0 | `loupe` and `render` hold in turn; the loupe path |
| `publish photos fake authorized; publish sheet; publish destination photos; publish start; await publish 60; …; quit` | 0 | `publish` holds after a publish to the in-memory fake Photos library |
| `…; publish photos hold; publish start; publish photos waithold; await publish 1.5; quit` | 2 | `await publish: not true after 1.5 s` while the fake holds the add, so the condition bites |
| `…; publish photos hold; publish start; publish photos waithold; publish photos release; await publish 60; quit` | 0 | and holds after the release |
| `await grid; dropfolders $P/imp-src; await import; waitimport; await writes; expect library 6; quit` | 0 | `import` holds after a folder import (nothing new: already in the library) |
| `await grid; focus IMG_00004; await export; export window; export set dest=$P/exp-out reveal=off; export run; await export 60; expect files $P/exp-out 1; expect file $P/exp-out/IMG_00004.jpg yes; quit` | 0 | `export` holds after the file is written |
| (same, then `expect file $P/exp-out/IMG_00004.jpg no`) | 1 | `FAILED expect file …: expected 'no', actual 'yes'` |
| Importer: `import source $P/imp-sw; import dest $P/imp-dest; import start; await import 60; await file $P/imp-dest/2023 5; expect file $P/imp-dest yes; expect file $P/imp-dest/nope no; expect files $P/imp-dest 1; quit` | 0 | `await import`, `await file`, `expect file`, `expect files` |
| Importer: `await import; await file $P/imp-dest; quit` | 0 | `await import` with no limit |

### Every query, both apps, and the edges

| Script | Exit | Shows |
|---|---|---|
| `await grid; expect items 6; expect library 6; expect projects 1; …` and the other queries on the quiet library: `selection 1`, `focus IMG_00001`, `mode grid`, `undo -`, `redo -`, `rating 0 0`, `flag 0 none`, `label IMG_00006 0`, `preview no`, `file $P/photos yes`, `file $P/nope no`, `adjust exposure no photo open (editor idle)` | 0 | Each `ok`. (My first try expected `selection 0` and `files $P/photos 6`: the first photo starts selected and `photos` holds one folder; the harness was right, I was wrong. It exited 1 with the right line.) |
| `await grid; await keyboard; focus IMG_00002; key 3; expect undo Set Rating; expect  undo   Set     Rating; print undo; print redo; quit` | 0 | A value with spaces; extra spaces in the script are folded; `ok undo Set Rating` twice |
| `…key 3; expect undo Set  Rating x; quit` | 1 | `FAILED expect undo: expected 'Set Rating x', actual 'Set Rating'` |
| `await grid; expect items 6.0; expect items 06; expect items 6.0000001; expect rating 0 0.00; quit` | 0 | Numeric compare: `6`, `6.0`, `06` equal |
| `…; focus IMG_00003; loupe; await loupe; await render; expect adjust exposure 0; adjust exposure 0.5; await render; expect adjust exposure 0.50; expect adjust exposure 0.500000; expect undo Debug exposure; await writes; await loupe; expect preview yes; undo; await render; await writes; expect adjust exposure 0; expect redo Debug exposure; redo; await render; await writes; expect adjust exposure 0.5; grid; expect mode grid; quit` | 0 | **Query round trip:** `0.5` against `0.50` and `0.500000`; adjustment, undo and redo names, preview, mode |
| `expect items 6.01` | 1 | `expected '6.01', actual '6'` |
| `expect items 6x` | 1 | text compare when one side is not a number |
| `expect focus img_00001` | 1 | text compare is exact (case) |
| `await grid; expect rating 5 0; expect label 5 0; expect flag 0 none; expect rating IMG_00006 0; quit` | 0 | A photo by index and by name |
| `await grid; await keyboard; focus 2; key 4; expect rating 2 4; expect rating IMG_00003 4; …` | 0 | The same photo by index and by name agree |
| `expect rating 6 0` (six photos) | 64 | `FAILED no photo '6' in the list of 6` |
| `expect rating -1 0` | 64 | `no photo '-1' in the list of 6` |
| `expect rating IMG_99999 0` | 64 | `no photo 'IMG_99999' in the list of 6` |
| `expect rating img_00001 0` | 64 | name lookup is exact (case) |
| `expect rating 3` | 64 | `expect rating takes 1 argument, then the expected value` |
| `expect items` | 64 | `expect items takes 0 arguments, then the expected value` |
| `expect` | 64 | `expect needs a query:` with the list |
| `await` | 64 | `await needs a condition:` with the list |
| `expect bogus 1` | 64 | `unknown query 'bogus'; known: …` |
| `await bogus` and `await bogus 5` | 64 | `unknown condition 'bogus'; known: export, file, grid, import, keyboard, loupe, publish, render, writes` |
| `wiat 1` and `frobnicate` | 64 | `unknown command 'wiat'` (also as the first command of the script) |
| `await loupe 1.5` (grid mode) | 2 | `FAILED await loupe: not true after 1.5 s` |
| `await loupe 0.5` | 2 | `not true after 0.5 s` |
| `await grid 0` | 64 | `'0' is not a time limit in seconds (more than 0, at most 86400)` |
| `await grid -1`, `await grid abc`, `await grid inf`, `await grid 86401`, `await grid 5 5` | 64 | same message, with the offending word(s) |
| `await grid; await grid 0.001; quit` | 0 | A 1 ms limit that already holds reads the condition once |
| `await file; …` | 64 | `await file takes 1 argument before the time limit` |
| `await file $P/nonexistent 1` | 2 | `not true after 1 s`, naming the path |
| `await file $P/photos 1; await file ~ 1; expect file ~ yes` | 0 | `~` is expanded |
| `expect files $P/nonexistent 0` | 64 | `no folder at …` |
| `expect file $P/photos maybe` | 1 | `expected 'maybe', actual 'yes'` |
| `wait 0.2; wait 1; wait; quit` | 0 | `wait` still works, with and without a number |
| A script spanning lines after each `;` | 0 | Line breaks after `;` are fine |
| Importer: `expect files $P/imp-dest 3` | 1 | `expected '3', actual '1'` |
| Importer: `await file $P/imp-missing 1` and `… 0.4` | 2 | `not true after 1 s`, `0.4 s` |
| Importer: `await grid`, `await writes 1` | 64 | `unknown condition 'grid'; known: file, import` |
| Importer: `expect items 6` | 64 | `unknown query 'items'; known: file, files` |
| Importer: `wait 1; frob; quit` | 64 | `unknown command 'frob'` |
| Importer: `print files $P/imp-dest` | 64 | `unknown command 'print'` (L2-Q3) |
| Importer: `await import 0`, `await import 1e300` | 64 | time-limit message |
| Importer: `expect file $P/imp-dest yes please` | 1 | `expected 'yes please', actual 'yes'` |
| Importer: `expect file`, `await`, `expect files $P/nope 0` | 64 | argument and folder messages |
| Importer: `wait 1; quit` | 0 | |

### `print` against `expect`

`await grid; print items; print library; print projects; print selection;
print focus; print mode; print undo; print redo; print rating 0; print rating
IMG_00001; print flag 0; print label IMG_00006; print adjust exposure; print
preview; print file $P/photos; print files $P/photos; quit` (exit 0).

| `print` | Line | Same value as `expect` reads |
|---|---|---|
| `library`, `focus`, `mode`, `redo`, `rating 0`, `rating IMG_00001`, `flag 0`, `label IMG_00006`, `adjust exposure`, `preview`, `file`, `files` | `debug-script: <query> [<arg>] = <value>` | Yes |
| `items`, `selection` | The older lines (`items IMG_00001:0 …`, `selection 6, focus 0`) | Documented exceptions |
| `projects` | The older line (`projects [photos=6 folder] \| sidebar shows …`) | **No, not documented** (L2-Q1) |
| `undo` | The older line (`undo 'Set Rating' redo '-'`), same data | **No, not documented** (L2-Q1) |
| `rating`, `flag`, `adjust` with no argument | `debug-script: print rating takes 1 argument`, exit 0 | Prints and goes on |
| `adjust bogus`, `rating IMG_99` | `debug-script: FAILED expect adjust: unknown adjustment 'bogus'` / `FAILED no photo 'IMG_99' in the list of 6`, **exit 0** | L2-Q2 |

### Existing scripts

Unknown top-level commands now end the run with 64, so I read every script
that is meant to run. A Python scan (`python3 -I`) of every tracked `.md` and
`.sh` file: all text after `--debug-script` in quotes (711 commands in 50
files) and, wider, every quoted or backticked string ending in `; quit` (2,964
commands in 50 files), checked against the top-level commands in
`DebugScript.run` (114) and the importer's (`wait await expect snapshot import
helpmenu about quit`). Every verb is known except: placeholders (`…`,
`<script>`, `<wait …>`), prose that merely contains `; quit`, and `wiat`,
which is `Scripts/test-app.sh`'s deliberate unknown command. That covers
`.claude/rules/ui-checks.md`, `docs/PROFILING.md` (`compare panbench …` is a
subcommand of the known `compare`), `docs/USER_GUIDE.md`, and every earlier
`qa.md`. The importer scripts in the docs use `import …`, `helpmenu`, `about`,
`wait`, `quit`, all known to the importer. I also ran the documented
examples: ui-checks.md's typical check (`await grid; await keyboard; focus
IMG_00002; key 3; expect rating IMG_00002 3; undo; expect rating IMG_00002 0;
await writes; quit`: exit 0, both `ok` lines) and `await grid; snapshot …;
quit` (exit 0; I looked at the snapshot: toolbar and the six thumbnails drawn,
sidebar pane blank, the known glass limit). Sub-commands that print and go on
(`adjust bogus` and the like) are unchanged and documented as such.

## Mutations (production breaks of my own)

Each in a scratch copy of the branch (`git archive HEAD`, own `.build`; the
worktree was never changed), its bundle built there, the scratch copy's suite
run against it with `--bundle`, then the relevant unit tests; the break
reverted after each.

| # | Break | Suite | Unit tests |
|---|---|---|---|
| M-a | `ExportNaming.fileName` returns `stem + "_x." + …` (export writes the wrong name) | `export` fails: `expect file …/exported/IMG_00004.jpg: expected 'yes', actual 'no'`; the other five pass | `ExportTests` fails (5 tests, for example `originalNamesTakeTheOutputExtension`) |
| M-b | Redo does nothing: `if undoManager.isRedoing { return }` first in `LibraryModel.applyCulling` | `culling` fails: `expect flag IMG_00002: expected 'picked', actual 'none'` (the first redo's check); the other five pass | `PhotoAppTests` fails (`undoThenRedoRestoresTheModelAndTheCatalog`, `undoAndRedoQueuedBackToBackLandInOrder`) |
| M-c | A rating is not persisted: `setCulling(rating: .unrated, …)` in `applyCulling`'s write | `culling` fails at the relaunch: `expect rating IMG_00002: expected '3', actual '0'`; the other five pass | `PhotoAppTests` fails (5 tests, among them `aRatingShowsAtOnceAndReachesTheCatalogOnTheWriteChain`) |
| M-d | The newer-catalog refusal exits 0: `case .incompatibleCatalog: 0` in `LibraryOpening` | `refusal` fails: `refusal-newer: exit 0 (want 65)`; the other five pass | `LibraryLockFailOpenTests` fails (the 65 expectation) |

Every break is caught by exactly the scenario that names it, and by a unit
test as well. (M-b and M-c are visible in the model tests too: the suite's
value here is that it proves the same through the real window, key handling
and a relaunch, which the model tests cannot.) Not caught by design, as the
engineer and reviewer already found: a write counted finished early (caught by
`WriteChainTests`), and `loadAwaitingFirstFrame` dropped from `render` (no
scenario checks a frame right after opening a photo).

## Nothing real touched

| What | Before | After |
|---|---|---|
| `~/Library/Application Support/Gus` (all files, path, size, mtime) | 418 files, listing hash `6f2beca1b53fa5f7…` | 418 files, hash `6f2beca1b53fa5f7…`; `diff` empty; `find -newermt` since 16:10 finds nothing |
| Login Keychain item list (`security dump-keychain`, service, account and class lines only; no secrets read) | 551 lines, `768f981e796236df…` | 551 lines, same hash; `diff` empty |
| `~/Library/Preferences` | 6436 files | 13 new files, all from existing PhotoCore test suites (listed in "Runs"); none for `.apptest`, `qa403`, or `PhotoAppTests`. My own probe copies' two files were removed |
| App process, `test-app.*` and `test-pre-push.*` folders in `$TMPDIR`, `.apptest` preference file, saved state | none | none |
| `~/Library/Caches`, `Saved Application State`, `HTTPStorages`, `Logs` entries for this app newer than the start | none | none |
| Photos library | Publish probes used `publish photos fake` only (`FakePhotoLibrary`, in memory); no real Photos prompt, call or file | same |
| Network | No Immich server was added or contacted; no `URLSession` path was used (no probe used a server). The scratch copy's builds resolved the one package dependency (GRDB) through SwiftPM as any build does; I did not check whether that touched the network | same |
| The real remote | Never pushed to or contacted: the hook runs used a bare repository in the scratchpad as the only remote | same |

I could not see whether the app took the keyboard from the active app: `lsappinfo
front` reported `loginwindow` for the whole of a suite run (the Mac looks locked
or at the login window while I worked), so the check is left to a person
(P-L2-2). The TCC database is unreadable without Full Disk Access, as in layer
1; the evidence for Photos is indirect, as there.

## Findings (layer 2)

None blocks sign-off. Each is for the engineer, small, and in documentation or
wording.

**L2-Q1 (Low): `print projects` and `print undo` also keep older lines, but only
`items` and `selection` are named as exceptions.**
- Steps: `await grid; print projects; print undo; quit` on a library; or
  `print undo` after `key 3`.
- Expected: per `.claude/rules/ui-checks.md` ("`print <query>` shows the value
  `expect` reads, except `print items` and `print selection`") and the
  `DebugCheckCommands` header, `debug-script: projects = 1` and `debug-script:
  undo = Set Rating`.
- Actual: `debug-script: projects [photos=6 folder] | sidebar shows -52..<808 of
  808` and `debug-script: undo 'Set Rating' redo '-'`. Those are the older
  `print projects` (`DebugLibraryOpsCommands.printProjects`, tried first in
  `DebugScript.run`) and `print undo` (`printState`) lines; the query's line
  is never reached for either. No wrong value (the undo line reads the same
  `undoName`), only the unstated exception, and a script that greps `undo =`
  or `projects =` finds nothing.
- Fix: add `projects` and `undo` to the named exceptions in `ui-checks.md`, the
  `DebugCheckCommands` header and `status.md` (or route them; the older lines
  are read by earlier QA scripts, so naming them is cheaper).

**L2-Q2 (Nit): `print` of a bad argument prints a `FAILED` line and exits 0.**
- Steps: `await grid; print adjust bogus; print rating IMG_99; quit`.
- Expected: either a failing run, or no line that begins `debug-script:
  FAILED`, since the contract says that line goes to standard error with a
  non-zero exit.
- Actual: `debug-script: FAILED expect adjust: unknown adjustment 'bogus'`
  and `debug-script: FAILED no photo 'IMG_99' in the list of 6` on standard
  output, then the run goes on and exits 0 (and the first says `expect`
  for a `print`). A log reader who searches for `FAILED` sees a failure the exit
  status doesn't report.
- Fix: print `error.message` without the `FAILED ` prefix in `printLine`, or
  say in `ui-checks.md` that `print` never fails the run.

**L2-Q3 (Nit): the importer has no `print`, and the docs don't say so.**
- Steps: `Gus Importer … --debug-script "print files <folder>; quit"` exits 64,
  `unknown command 'print'`.
- Expected: `ui-checks.md` describes `print <query>` generally; the importer
  line ("The importer has `await import|file` and `expect file|files`") does
  not say `print` is absent.
- Fix: add "no `print`" to that line, or give the importer `print file|files`.

## What I could not check

- **No window server session.** Not tried for real (see above). Stand-in
  only (P-L2-1).
- **The suite on CI's paravirtualized GPU** (not added, by design).
- **Another Mac, another display, or a locked screen.** My runs happened on a
  Mac that `lsappinfo` showed at `loginwindow`; the suite passed there. Whether
  a visible, unlocked desktop sees the windows flash or lose the keyboard is
  P-L2-2.
- **The Xcode 26.3 toolchain.** I did not run it (the hook's step for it was
  stubbed). The reviewer and engineer built with it; a real push runs it.
- **The real hook's tests on the final tree.** I ran the real `swift test` once
  alone and once under the suite, and the hook's flow with the tests stubbed;
  the first real push is the one run of all of it together.
- **Taking `loadAwaitingFirstFrame` out of `render`, and a write counted
  finished early** are not caught by the suite, by design (reviewer, L2-C1,
  L2-C3).
- A path with spaces in `file` and `files` (the arguments are one word; see
  Not filed). I read the parsing rules but did not run it.

## For a person (layer 2)

Per the owner's standing rulings, nothing about VoiceOver, macOS 15 or 26,
or HDR is asked. Two checks only, neither a blocker I would hold sign-off for.

**P-L2-1: the skip without a window server session** (requirement 3e).
Needs Remote Login on (System Settings > General > Sharing > Remote Login);
if you would rather not turn it on, leave this open. From another machine,
log in to this Mac over SSH, with the address of this Mac for `<address>`:

```
ssh <user>@<address>
```

then in that session:

```
cd /Users/randy/Projects/Gus/.claude/worktrees/agent-a4755184a6387ffa1
```

```
launchctl managername
```

```
Scripts/test-app.sh; echo "exit $?"
```

See: `managername` prints `Background` or `StandardIO`, not `Aqua`; the suite
prints one line, `test-app: skipped: no window server session here
(launchctl managername: …), so the app can't open its window.`, in well under
a second (it builds nothing, launches nothing) and `exit 0`. Then turn Remote
Login off again if you turned it on. (A `git push` over SSH of a code change
shows the same line after the hook's other steps.)

**P-L2-2: the suite doesn't take your keyboard** (owner's standing concern
about launches that take typing; the launches are never activated, but I could
not watch it: the Mac showed `loginwindow` in front while I ran). On an
unlocked desktop, with a text editor in front and typing, run:

```
Scripts/test-app.sh
```

from the checkout, and keep typing for its 30 seconds. See: the app's windows
may flash on screen and close (seven launches); your keystrokes keep going to
your editor and none is lost or swallowed; the last line is `test-app: 6
passed, 0 failed`. If any key goes missing, note which launch (the windows
change per scenario) and tell the engineer.

## Not filed

- `file` and `files` take one word each, so a path with a space in it
  (`~/Library/Application Support/…`) splits: `expect file /a b yes` reads
  `/a` as the path and `b yes` as the value, so the run would exit 1 with a
  confusing line. Not run; from the parsing rules (`parseExpect`) and the
  `yes please` probe above. Nothing in the suite or the documented scripts
  uses a spaced path, and quoting needs a parser change: a limit, not a bug.
- `launch`, `culling` and the other scenarios use `IMG_0000N` by position;
  the suite would need updating if `photobench`'s naming changed. Fine.
- 13 files `SourceViewSettingsTests-<uuid>.plist` and the like appear in
  `~/Library/Preferences` after a full `swift test`: existing PhotoCore suites,
  as in layer 1; not this branch.
- The debug build and the release build in one `.build` invalidate each other,
  which makes the hook's bundle build about 75 s longer than a no-op (the
  engineer's finding and open question); my 112 s and 154 s include it. It is
  the owner's call whether to give `build-app.sh` a scratch path of its own.
- `await <condition> [<seconds>]` in the guide omits that `file` takes a path
  first. The guide is a one-paragraph summary pointing at the source. Nothing.

## Follow-up (layer 2)

### Fixes for L2-Q1 to L2-Q3

All three closed in `7e33ea5` (the engineer's fixes), as relayed by the main
session: `print` never ends a run and prints no `FAILED` line (L2-Q2); the
importer has `print file|files` (L2-Q3); the four queries that keep older
`print` lines and the one-word arguments of `file` and `files` are documented
(L2-Q1). Code review pass 3 found all three closed with no new findings; it
probed each fix and ran the suite 4 times and the full `swift test`. I did not
rerun anything after `7e33ea5`: my QA above ran at `677a820`.

### Owner's sign-off (layer 2)

Recorded 2026-12-15, relayed by the main session. The owner signed off on
layer 2 of #403 on 2026-12-15, in the main session, with the words "Sign
off", answering "Do you sign off on layer 2 of #403?".

- Commit signed off: `334d947`, the head of `feature/debug-script-harness`
  (QA ran at `677a820`; `7e33ea5` and code review pass 3 came after it).
- Checks left open: P-L2-1 (the skip over a real SSH login) and P-L2-2 (the
  suite doesn't take the keyboard). The owner reported no result for either.
  Both stay open and go to the standing manual-checks issue #82.
- Open, not decided by the owner (so not rulings): a separate build folder
  for `Scripts/build-app.sh` (see Not filed); whether #403 closes with this
  pull request (Immich publishing through `PublishModel` is untested); the
  proposed `CLAUDE.md` text about the suite and the checks.
