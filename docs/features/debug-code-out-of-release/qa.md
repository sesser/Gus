# Debug script and fakes out of release builds: QA

Owner: qa-tester. Date: 2026-12-22. Step 4 of `docs/WORKFLOW.md`.
Tested: `feature/debug-code-out-of-release` at `599fb0ca` (`develop` at `8b3d1246`), on a Mac16,8
(M4 Pro), macOS 27.3 (26C62), Xcode 27.3 SDK; the release build and packaging also under Xcode 26.3
(Swift 6.2.4, SDK 26.2).

## Verdict

**Passes.** Every "Done when" item, both rulings and each claim in `status.md`'s opening section held
in a run of my own; no findings. One check is left, which needs a pushed tag (P1); the new CI step also
has not run on GitHub yet, and first does at the push to `develop` after the merge.

Safety: no instance was left running, `~/Library/Application Support/Gus` has no file newer than the
start of this run, and the owner's two preference files are unchanged. Every launch ran a copy's
executable (or `test-app.sh`'s own copy) with its own bundle identifier and `--library-root` on a
scratch folder. Nothing was opened with `open`. The screen was locked throughout, so no window was seen
by anyone; snapshots, the window list and the files written stand in for that.

## Acceptance criteria

The criteria are the issue's "Done when" (D1 to D3), the owner's two rulings (R1, R2) and the other
claims of `status.md`'s opening section (S1 to S6).

| AC | How | Evidence | Result |
|---|---|---|---|
| D1: a release bundle refuses `--debug-script` | Test, Script | `DebugScriptAvailabilityTests/releaseRefuses`; script A | Pass |
| D2: it contains no fake server, fake Photos library or script commands | Test, Script | `ReleaseBundleBoundaryTests/scriptFilesAreGuarded`, `shippedCodeHasNoFakesOrScriptOutput`; script B | Pass |
| D3: the scripted checks of `ui-checks.md` still work on the development bundle | Script | `Scripts/test-app.sh` 8 of 8; scripts C | Pass |
| R1a: a plain `Scripts/build-app.sh` makes the development bundle | Test, Script | `testBuildHasTheCommands`; script D | Pass |
| R1b: a release build is opt-in, and the release workflow asks for it | Test, Script | `releaseScriptsAgree`; `release.yml` read (the variable is on "Build app bundles"); script F | Pass |
| R1c: `package-release.sh` refuses a bundle with the commands | Script | script E | Pass |
| R2: one line on stderr, exit 64, before a library or window; the importer too | Test, Script | `refusalShape`, `entryPointsRefuse`; script A | Pass |
| S1: `PhotoApp` does not link `PhotoFixtures` in a release build | Script | `swift package dump-package` with the variable unset, `0` and `1`; script B | Pass |
| S2: building one kind after the other leaves each bundle what it claims to be | Script | script D | Pass |
| S3: `RELEASE_BUNDLE` other than `1`, `0` or unset stops the build | Script | `yes`, `true` and `2`: exit 2 with the message, before anything is built | Pass |
| S4: CI compiles the release variant | Script | the step's two `swift build` lines, Xcode 26.3, exit 0; `build.yml` read | Pass (not yet run on GitHub) |
| S5: a release bundle launched without the switch works as before | Script | scripts G and H | Pass |
| S6: About's links open in the browser in a release bundle | Script | script H | Pass |

**Tests.** `swift test`: 2179 tests in 275 suites passed, 1 known issue (#346), then 94 tests in 16
suites passed. `swift test --filter 'DebugScriptAvailabilityTests|ReleaseBundleBoundaryTests'`: 10 tests
in 2 suites passed. They read source files or call a pure function (no timing, shared state or order).

**They fail without the change.** In a scratch copy of `develop` I added the new test file, plus
`DebugScriptAvailability.swift` and `LaunchOptions.swift` so that it compiles. The same filter failed
with 547 issues: `scriptFilesAreGuarded` (34 files), `shippedCodeHasNoFakesOrScriptOutput` (509),
`entryPointsRefuse`, `releaseScriptsAgree` (2) and `testBuildHasTheCommands` (`develop`'s manifest does
not define the condition). The tests of the pure rule pass there, because the rule was copied in.

**The problem on `develop`.** Its bundles have the script and, in the library app, all five packaging
markers (`debug-script: `, `DebugScriptChecks`, `FakeImmichServer`, `FakePhotoLibrary`,
`PhotoFixtures`) and no refusal. The branch's release bundles have the refusal and none of the markers.

## Findings

None.

## Scripts

`$Q` is a scratch folder. Copies were made like this, with identifiers `…debugtest.qa402rel`, `…dev`,
`…develop` and `…rel263`:

```zsh
cp -R build/Gus.app $Q/copy.app
plutil -replace CFBundleIdentifier -string me.sesser.gus.debugtest.qa402rel $Q/copy.app/Contents/Info.plist
codesign --force --deep --sign - $Q/copy.app
```

Libraries: `photobench generate --output $Q/photos --jpeg 6 --dng 0 --heic 0 --jpeg-size 1200x800`,
then `photobench import --library-root $Q/lib/<name> --source <a copy of the photos> --imageio`.

### A. Release copies given the switch (both apps)

```zsh
$exe --library-root $Q/lib/never-made --debug-script quit
$exe --debug-script "await grid; quit" --library-root $Q/lib/never-made
$exe --library-root $Q/lib/never-made --debug-script
$exe --library-root $Q/lib/never-made --debug-script ""
$exe --library-root $Q/lib/refusal --debug-script quit
$exe --library-root $Q/lib/never-made --benchmark-scroll $Q/never.json --debug-script quit
```

All twelve: exit 64, nothing on stdout, and on stderr exactly
`This build has no debug script (--debug-script). Nothing was opened; quitting.`
`never-made` was never created, no report was written, and every file of the existing library kept its
content and modification time. No preferences file, defaults domain, saved state, Caches or Application
Support folder existed for either release identifier afterwards.

Two controls show that the refusal comes before the library is opened (library app, `--debug-script
quit`): on a catalog marked with a migration from a newer build it exits 64 (opening it gives 65) and
changes nothing; on a library a running development copy holds it exits 64, where a development copy on
the same library exits 75. The Xcode 26.3 release build refused the same way.

### B. Release executables

`nm | swift-demangle`, then a search for what exists only inside `#if DEBUG_SCRIPT` blocks or in
`Sources/PhotoFixtures`: 75 type names, 221 function names and 880 string literals of 16 bytes or more
(shorter Swift strings are not stored as text).

| Executable | Types found | Strings found | Functions found |
|---|---|---|---|
| Library, development (control) | 74 | many | 105 |
| Library, release | 0 | 0 | 5 |
| Importer, release | 0 | 0 | 5 |

The five are GRDB's own `TransactionObserver` methods (`databaseDidChange` and so on), which
`SimulatedWriteFailures` also implements. No file in either release bundle names a fake, and `otool -L`
shows no fixtures library. Sizes match `status.md`: 41,130,320 to 37,983,040 bytes (library) and
24,650,880 to 24,249,488 (importer).

`dump-package`: with the variable unset or `0`, `PhotoApp` depends on `PhotoCore`, `PhotoUI` and
`PhotoFixtures` and the four targets define `DEBUG_SCRIPT`; with `1`, no fixtures and no define.

### C. Development bundle

`Scripts/test-app.sh`: 8 passed, 0 failed (launch, checks, culling, editor, refusal, export, failedsave,
addfolder). As a control, `--bundle <release Gus.app> launch checks` fails both with exit 64 and the
refusal line, so a release bundle can't pass the suite by mistake.

The development build has every global symbol `develop`'s has, in both apps (0 missing); the 20 new
ones are `DebugScriptAvailability` and `LaunchOptions.namesDebugScript`.

Library app, `--library-root $Q/lib/sweep`, exit 0:

```
await grid; expect items 6; await keyboard; focus IMG_00002; key 4; expect rating IMG_00002 4; await writes;
print items; print selection; buttons; hit 700 400; menuitems Compare; accessibility AXImage; snapshot $Q/snap-grid.png;
loupe; await loupe; await render; snapshot $Q/snap-loupe.png; grid;
selectall; publish photos fake authorized; publish sheet; publish destination photos; publish start; publish wait; publish photos print;
about open app; about link GRDB; about close;
import server fake start 2; import server add Home fake; import server list; import server fake stop; quit
```

Both `expect` passed; `buttons`, `hit`, `menuitems` and `accessibility` (6 `AXImage`) printed; both
snapshots showed the photos (glass panes blank, the known limit). The fake Photos library took 1 add
("Published 1 photo."; `selectall` ran before the grid had the keyboard again, my script's mistake).
The About link printed `about link would open https://github.com/groue/GRDB.swift`, so no browser
started. The fake server started, was added as `Home` and listed.

Importer, exit 0:

```
import source $Q/imp-src; import dest $Q/imp-dest; import run; await import 60; expect files $Q/imp-dest/2023/2023-11-14 6;
snapshot $Q/snap-importer.png; helpmenu; about open app; about link GRDB; about close; quit
```

6 files copied, the snapshot showed the six tiles and "Imported 6 files", the Help menu listed its
items, and the About link was reported, not opened.

### D. One kind after the other, in the checkout

Each step read back from the executables in `build/` (refusal present, five markers):

| Step | `build/Gus.app` | `build/Gus Importer.app` |
|---|---|---|
| `Scripts/build-app.sh all` | development | development |
| `RELEASE_BUNDLE=1 Scripts/build-app.sh all` | release | release |
| `Scripts/build-app.sh all` | development | development |
| `RELEASE_BUNDLE=1 Scripts/build-app.sh` | release | development |
| `Scripts/build-app.sh`, then `RELEASE_BUNDLE=1 Scripts/build-app.sh importer` | development | release |

No build had a warning. Both kinds go to `build/<name>.app`, so the last build of each app wins, and
the two apps can differ in kind; script E shows that packaging refuses that. `.build-release` holds no
`PhotoFixtures` module or object file. `build/` was left with development bundles of both apps.
`build/release` was not touched (packaging ran in a copy).

### E. Packaging

`Scripts/package-release.sh`, run from a copy of `Scripts/`, `Support/`, `Branding.xcconfig` and the two
license files, with each pair copied into the copy's `build/`:

| Pair | Exit | Says |
|---|---|---|
| development + development | 1 | `Gus.app still has development code ('debug-script: ' …)` |
| release library + development importer | 1 | the same for `Gus Importer.app` |
| development library + release importer | 1 | the same for `Gus.app` |
| bundles built from `develop` | 1 | `does not have the --debug-script refusal, so it can't be checked` |
| release + release, tag `9.9.9` | 1 | the tag is not `MARKETING_VERSION` |
| release + release, tag `0.2.0` | 0 | two zips and the notes; the unzipped apps are release bundles |

### F. The release workflow's two build steps, under Xcode 26.3, from empty

In a `git archive` copy of the branch with `DEVELOPER_DIR` set to Xcode 26.3:
`RELEASE_BUNDLE=1 Scripts/build-app.sh all`, then `Scripts/package-release.sh 0.2.0`. Both exit 0, no
warnings, two release bundles with valid signatures (`codesign --verify --strict`), SDK 26.2, minimum
15.0, two zips and the notes. Then the CI step's two `swift build` lines there: exit 0.

### G. Release copies launched without the switch

`$exe -ApplePersistenceIgnoreState YES --library-root $Q/lib/launch`, then after 8 s the window list,
a second launch on the same library, and `NSRunningApplication.terminate()` on the copy's own process ID.

| | Release library app | `develop`'s library app (control) |
|---|---|---|
| Window on screen | 1320 x 860 | 1320 x 860 |
| Written under the library root | the lock, 8 built-in looks, 6 thumbnails | the same |
| Second copy, development, `quit` | exit 75, naming the release copy's process | the same |
| Quit | exit 0 | exit 0 |

The Xcode 26.3 release build gave the same. The release importer showed its 1200 x 780 window and quit
with exit 0.

### H. The benchmark stall, and the About link

`SCROLL_BENCHMARK_RUNS=120x3000 SCROLL_BENCHMARK_SECONDS=1 $exe -ApplePersistenceIgnoreState YES
--library-root <copy of a six-photo library> --benchmark-scroll $Q/bench.json`

| Copy | Exit | Frames | Visible cells filled |
|---|---|---|---|
| `develop`, development | 0 (4.3 s) | 60 | 100% |
| branch, development | 0 (3.9 s) | 60 | 100% |
| branch, release | 0 (3.8 s) | 60 | 100% |

**The stall did not reproduce.** The display was awake (screen locked). The engineer saw it with the
display off; I did not turn the display off, so whether `develop` stalls then is not shown. The branch
does not touch `ScrollBenchmark.swift`, and on each bundle the engineer tried it stalled at the same
line, so nothing points at the branch. The frontmost process stayed `loginwindow` during the runs.

**About link.** In the release executable, `AboutLinks.action`'s closure is one instruction, a jump to
`OpenURLAction.Result.systemAction`: every link goes to the system. On `develop` an unscripted launch
did the same.

## For a person

- **P1** (M2 in `status.md`): the Release workflow on a tag. It can't run without one. After the next
  version is tagged (`0.2.0` is already released):

```zsh
cd /Users/randy/Projects/Gus
gh run list --workflow=Release --limit 1
gh run watch "$(gh run list --workflow=Release --limit 1 --json databaseId -q '.[0].databaseId')" --exit-status
gh release view "$(gh run list --workflow=Release --limit 1 --json headBranch -q '.[0].headBranch')" --json isDraft,assets -q '.isDraft, .assets[].name'
```

  Look for: the listed run is the new tag's, it ends in success, and the last command prints `true`
  (a draft) with the library and importer zips. "Package" passing means both apps were release bundles.

**M1 is dropped as a check.** The normal launch is scripts G and H, the About link is script H, and no
UI changed. To look at a release bundle anyway at sign-off (this runs it under the release identifier,
so it uses your preferences; rebuild with a plain `Scripts/build-app.sh` afterwards):

```zsh
cd /Users/randy/Projects/Gus
RELEASE_BUNDLE=1 Scripts/build-app.sh
swift run -c release photobench generate --output /tmp/issue402/photos --jpeg 6 --dng 0 --heic 0
swift run -c release photobench import --library-root /tmp/issue402/library --source /tmp/issue402/photos --imageio
build/Gus.app/Contents/MacOS/Gus --library-root /tmp/issue402/library
```

## Not filed

- `package-release.sh` leaves the library zip in `build/release` when it then refuses the importer: it
  exits 1, so the workflow stops and no draft is made.
- `.claude/rules/ui-checks.md` says the boundary test fails on any unguarded `Debug*` file; by name it
  checks `Debug*` only under `Sources/PhotoApp`. Dropped: its other checks cover script output and fake
  imports everywhere.
- `CLAUDE.md` says `test-app.sh` runs six scenarios; it runs eight, as on `develop`. For the owner,
  with the `PhotoFixtures` line `code-review.md` already names.
- Left by this run: a small preferences file (104 to 1,053 bytes) for each test copy that was launched
  normally or scripted,
  `~/Library/Preferences/me.sesser.gus.debugtest.qa402{rel,dev,develop,rel263}.plist` and
  `me.sesser.gus.importer.debugtest.qa402{rel,dev}.plist`. A safety check refused my cleanup command,
  so they were not removed.

## Follow-up

**Owner sign-off (step 5), 2026-12-22.** The owner signed off issue #402 on
`feature/debug-code-out-of-release` at `448d2b80` (the QA commit; the code tested was `599fb0ca`, and
the only change between the two is this file). No findings were sent back.

- **Left open by the owner's choice:** P1, the Release workflow on the next tag. It stays under **For a
  person**, is to be named in the pull request and added to the standing manual-checks issue (#82).
- The optional look at a release bundle (under M1 above) is not a check, and the owner did not say
  whether they ran it.

**After the sign-off**, on the same day:

- `49632b50` merged `develop` into the branch with no conflicts, bringing in the catalog backup feature
  (#395). The results above were taken before that merge. The pre-Ship full run on the merged branch is
  not recorded here.
- `5df5b0ca` updated `CLAUDE.md` on the owner's instruction: the `RELEASE_BUNDLE=1` command and what the
  two kinds of bundle are, "the development bundle's executable" for UI checks, and the `PhotoFixtures`
  line under Layout.
