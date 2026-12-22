Issue: #402 · Complexity: Routine

# Debug script and fakes out of release builds: status

Status: Done (2026-12-22), on `feature/debug-code-out-of-release`, cut from
`develop` at `8b3d1246`. An issue of Type Task: no PRD or design, so this file
opens with what stands in for acceptance criteria (the bug-fix path).

## Task

**Problem.** The released apps held `--debug-script`, its commands (about 8,000
lines), the fake Immich server and the fake Photos library. `PhotoApp` linked
`PhotoFixtures` in every build.

**Done when** (from the issue): a release bundle refuses `--debug-script`,
contains no fake server, and the scripted checks in
`.claude/rules/ui-checks.md` still work on the development bundle.

**Owner's rulings (2026-12-22).**

1. A plain `Scripts/build-app.sh` (any target) still makes the development
   bundle, commands in. A release build is opt-in through an environment
   variable that the release workflow sets. `Scripts/package-release.sh`
   refuses a bundle that still has the commands.
2. A release bundle given `--debug-script` writes one line on standard error
   saying it has no debug script and exits 64, before it opens a library or
   shows a window. The importer too.

**Approach.**

- The variable is `RELEASE_BUNDLE=1`. `Package.swift` reads it: without it,
  PhotoCore, PhotoUI, PhotoApp and PhotoImporter are compiled with
  `DEBUG_SCRIPT` and PhotoApp depends on `PhotoFixtures`; with it, neither.
  The build configuration can't be the switch, since the development bundle is
  `-c release` too. Plain `swift build` and `swift test` have the commands.
- Every file that exists for the script alone is wrapped whole in
  `#if DEBUG_SCRIPT` (34 files), as are `ImporterDebugScript`, the two
  `startIfRequested` calls, `LibraryModel.debugWriteFailures` and the About
  links' "report, don't open" branch.
- `DebugScriptAvailability` (PhotoCore `Launch/`) holds the refusal rule as a
  plain function. Both apps call it first in `main`; the importer got an
  `ImporterLauncher` entry point for that.
- `build-app.sh` builds a release bundle in `.build-release`, and stops on any
  `RELEASE_BUNDLE` other than `1`, `0` or unset.
- `release.yml` sets the variable on "Build app bundles".
- `build.yml`'s bundles job compiles the release variant (**CI compile of the
  release variant**, below).

**Scratch path.** SwiftPM did re-evaluate the manifest and rebuild correctly
when the variable flipped in one `.build` (development, release, development:
the fake server's symbols went and came back, 816 to 0 to 816, and the
executable returned to the same 41,370,680 bytes). The release build still has
its own `--scratch-path .build-release`: each flip recompiled for about 100 s,
and a `PhotoFixtures` module left in a shared folder could let an unguarded
import compile. Cost: about 0.9 GB and one full build, once, locally; CI starts
empty either way. `.gitignore` lists it.

**How packaging tells them apart.** `package-release.sh` searches each bundle's
executable: `debug-script: `, `DebugScriptChecks`, `FakeImmichServer`,
`FakePhotoLibrary` and `PhotoFixtures` must be absent, and the refusal line
must be found first (every build has it, so finding it shows the search reads
the file). It reads the product, so no marker file can disagree with it. It
does not run the app: on a development bundle that would start the app under
the release identifier, and its 64 for an unknown command is the same status
as the refusal.

## Checks

| Part | Proof |
|---|---|
| A release bundle refuses `--debug-script`, both apps | `DebugScriptAvailabilityTests`; `ReleaseBundleBoundaryTests/entryPointsRefuse`; the launches in Evidence 1 |
| No fake server, fake Photos library or commands in a release bundle | `ReleaseBundleBoundaryTests` (source); Evidence 2 (product) |
| Scripted checks still work on the development bundle | Evidence 3 |
| Packaging refuses a development bundle | Evidence 4; `ReleaseBundleBoundaryTests/releaseScriptsAgree` |
| Plain build and test keep the commands | `testBuildHasTheCommands`; full `swift test` |

## Build and test

Baseline on the untouched branch: `swift build` clean.

| Command | Result (2026-12-22) |
|---|---|
| `swift build` | Clean |
| `swift test` | 2179 tests in 275 suites passed, 1 known issue (the existing #346 expectation); then 94 tests in 16 suites passed |
| `Scripts/build-app.sh all` | Built, no warnings |
| `RELEASE_BUNDLE=1 Scripts/build-app.sh all` | Built, no warnings |
| `Scripts/test-app.sh` | 8 passed, 0 failed |
| `DEVELOPER_DIR=/Applications/Xcode_26.3.app/Contents/Developer swift build --build-tests --scratch-path .build-xcode26.3` | Clean (Swift 6.2.4) |
| Release mode under Xcode 26.3 (`RELEASE_BUNDLE=1`, `-c release`, products `PhotoApp` and `PhotoImporter`, a scratch path of its own) | Clean, no warnings |

`ReleaseBundleBoundaryTests` was run once with the guard taken off
`WindowSnapshot.swift`: 3 failures (the file not empty without the condition,
and its two `debug-script:` lines). The guard is back. The tests read source
files and call a pure function; no timing, shared state or order.

## Review findings

`code-review.md` (e9599b35).

| # | State |
|---|---|
| C1 (Should fix): nothing compiles the release configuration before a tag | Closed. Owner's ruling (2026-12-22): a compile-only check of the release variant in CI. Added to `build.yml`'s bundles job (below); the pre-push hook is unchanged. |
| C2 (Nit): `entryPointsRefuse` pinned the library app's refusal only before `PhotoApplication.main()` | Fixed. It must now also come before `LibraryLaunchGuard.current` and `prepareLibrary(options:`. The importer has neither, so `ImporterApplication.main()` stays its one bound. With the call moved below `prepareLibrary` the suite failed (2 issues, the two new bounds); the call is back. After the fix the two suites pass (10 tests). |

## CI compile of the release variant (C1)

The step "Compile the release variant", after "Build app bundles" and under the
same `if`, so a documentation-only change still skips it and the required check
still reports. With `RELEASE_BUNDLE=1`, on the job's Xcode 26.3:

```zsh
swift build --scratch-path .build-release --product PhotoApp
swift build --scratch-path .build-release --product PhotoImporter
```

**Debug configuration, though the release bundle is `-c release`.** What can
break is a name that isn't there without `DEBUG_SCRIPT` or `PhotoFixtures`.
Nothing in `Sources/` is conditional on anything else (no other `#if`), and
the only settings that depend on the configuration are optimizer flags
(`Package.swift`), so both configurations see the same declarations. Debug
compiles faster.

**Job and time limit.** Its own scratch path means a compile from empty in
either job, so it went to the job with room: bundles runs beside the longer
test job, so the workflow takes no longer. Measured here (14 cores, Xcode
26.3, from empty): the step 56 s (`PhotoApp` 54 s, `PhotoImporter` 2 s), a
plain `swift build` 57 s. CI's `Build` step, that same plain build, took 315 to
354 s in the last three successful runs on `develop`, and "Build app bundles"
478 to 486 s. So about 6 minutes more and about 14 in all: the 20-minute limit
stays. An estimate until it has run on CI.

**Shown.** The step's script, read out of the YAML and run with `bash -e` from
the repository root, with the selected Xcode and with 26.3:

| Code | Result |
|---|---|
| As committed | exit 0 (44 s from empty with the selected Xcode) |
| `DebugScriptCheck` called from `AppLauncher.main` | exit 1, `cannot find 'DebugScriptCheck' in scope`; a plain build of the same code exits 0 |
| `WindowSnapshot` named in `ImporterLauncher.main` | exit 1, `cannot find 'WindowSnapshot' in scope` |
| `import PhotoFixtures` unguarded in `AppLauncher.swift` | exit 1, the module is not found |

The sources were restored and the step passed again. The workflow parses as
YAML (Ruby's parser); `actionlint` is not installed here, so GitHub's schema is
not checked. The step first runs on CI at the push to `develop` after the merge.

## Evidence

Launches ran copies of the bundles, each with its own bundle identifier, on
scratch folders, always with `--library-root`.

**1. Release bundles given the switch.** For both apps, with `quit`, with
`await grid; quit`, and with the switch last and no value: exit 64, nothing on
standard output, and on standard error

    This build has no debug script (--debug-script). Nothing was opened; quitting.

Neither the library folder nor a preferences file was created.

**2. Release executables.** For both apps, `nm` piped through
`swift-demangle` shows no symbol of `PhotoFixtures`, `FakeImmichServer`,
`FakePhotoLibrary`, `DebugScript`, `ImporterDebugScript`, `DebugScriptCheck`,
any `Debug…Commands`, the probes, `WindowSnapshot`, `ActivityBadgeSheet`,
`SimulatedWriteFailures` or `InspectorSegmentedWidth`. (What still matches
"DebugScript" is the refusal rule's own `LaunchOptions.namesDebugScript`.)
`grep` finds none of the five packaging markers in either executable, and no
file in either bundle names the fakes. `.build-release` holds no
`PhotoFixtures` artifact: it is not compiled, so not linked.

| Executable | Development | Release | Smaller by |
|---|---|---|---|
| Library app | 41,130,320 bytes | 37,983,040 bytes | 3,147,280 (7.7%) |
| Importer | 24,650,880 bytes | 24,249,488 bytes | 401,392 (1.6%) |

**3. Development bundle.** `Scripts/test-app.sh` passes (8 of 8). It touches
neither fake, so also by script: `publish photos fake authorized` published 6
photos to the fake library; `import server fake start 2` and `import server add
Home fake` connected and listed the fake server's 2 photos; exit 0. The
importer imported 6 photos into a scratch folder, passed `expect files`, and
exit 0.

**4. Packaging** (run from a scratch copy of the repository files, so
`build/release` was left alone). Exit 1 naming the marker for both
development, release app with development importer, and development app with
release importer; exit 0 with both zips and the notes for two release bundles.
`RELEASE_BUNDLE=yes Scripts/build-app.sh` exits 2.

**Release app without the switch.** `--benchmark-scroll` on a scratch library:
the app opened it, listed its 6 items and started measuring, then stalled until
the 120 s watchdog ended it. The development bundle stalls at the same line;
the Mac's display was off, so display links did not run. So the launch is
shown, the benchmark finishing is not.

## For a person

- M1. A release bundle opens a scratch library normally, and in About a
  project's link opens in the browser (the script-only "report instead" branch
  is compiled out there). Commands:

```zsh
cd /Users/randy/Projects/Gus
RELEASE_BUNDLE=1 Scripts/build-app.sh
swift run -c release photobench generate --output /tmp/issue402/photos --jpeg 6 --dng 0 --heic 0
swift run -c release photobench import --library-root /tmp/issue402/library --source /tmp/issue402/photos --imageio
build/Gus.app/Contents/MacOS/Gus --library-root /tmp/issue402/library
```

- M2. The first tagged release after the merge: the Release workflow builds and
  packages. It can't be run without a tag.

## README

For the product manager at Ship (build commands and layout):

- Build section: "builds a release `.app`" becomes "builds an optimized
  `.app`", followed by: "This is the development bundle, with the
  `--debug-script` checks. The released apps are built with
  `RELEASE_BUNDLE=1 Scripts/build-app.sh all`, which leaves out the debug
  script, the fake Immich server and the fake Photos library;
  `Scripts/package-release.sh` packages only those."
- Layout table, `Sources/PhotoFixtures`: "(the library app also links it in
  development builds, so its debug script can start the fakes)".

## Not done, and not filed

- One-line hooks and `debugState` accessors inside app types (the loupe's
  `debugDisplayHeadroom`, `ComparisonView.debugAnimates` and the like) stay in
  release builds. The app's own code reads many of them, nothing but the script
  sets them, and guarding each would put dozens of `#if` blocks through
  production files.
- `--benchmark-scroll` stays in release builds: not part of this issue.
- `.claude/agents/`: unchanged, their commands behave as before.

## Summary for the issue

Model: claude-sonnet-5-6 · tier: routine
`RELEASE_BUNDLE=1` builds bundles with no debug script, fake server or fake Photos library; a plain build is unchanged.
A release bundle given `--debug-script` exits 64 with one line; `package-release.sh` refuses development bundles.
`swift test` (2179 + 94), Xcode 26.3 build and `test-app.sh` (8/8) pass. Library executable 3.1 MB smaller.
CI now compiles the release variant (C1). Open: M1, M2 in `status.md`.
docs/features/debug-code-out-of-release/status.md
