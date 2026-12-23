# Debug script and fakes out of release builds: code review

Owner: code-reviewer. Date: 2026-12-22. Step 4 of `docs/WORKFLOW.md`.
Reviewed: `feature/debug-code-out-of-release`, `8b3d1246..84471050` (#402).
Build and tests: `swift build` and `swift build --build-tests` clean;
`swift test` 2179 tests in 275 suites (1 known issue) and 94 in 16 passed;
`Scripts/build-app.sh all` and `RELEASE_BUNDLE=1 Scripts/build-app.sh all`
built, no warnings. The Xcode 26.3 builds and `test-app.sh` were not re-run.

## Verdict

The change does what the issue and both rulings ask: I found nothing
script-related or fake-related left in a release executable that should not be,
and no behavior change in a development bundle. One Should fix (nothing
compiles the release configuration before a tag) and one Nit to close before QA.

## Findings

| # | Severity | Where | Finding | Failure | Rule |
|---|---|---|---|---|---|
| C1 | Should fix | `.github/workflows/build.yml:172` (bundles job) | Nothing before a release tag compiles without `DEBUG_SCRIPT`: `swift build`, `swift test`, the pre-push hook, `test-app.sh` and CI all build with it, and `ReleaseBundleBoundaryTests` reads source text only. `status.md` raises this as an open question. | A later change calls a guarded type (`DebugScriptCheck`, `WindowSnapshot`, `AccessibilityProbe`, `InspectorSegmentedWidth`, …) or `LibraryModel.debugWriteFailures` from unguarded code. Every check passes and it merges. The first failure is the Release workflow's "Build app bundles" on an already pushed tag on `master`, so the release needs a fix merged and the tag redone. | WORKFLOW **Follow-ups** 1: small, in the feature's own behavior, no risk area |
| C2 | Nit | `Tests/PhotoCoreTests/DebugScriptAvailabilityTests.swift:146` (`entryPointsRefuse`) | For the library app the test pins the refusal only before `PhotoApplication.main()`, not before the launch guard and the library being opened, which is what ruling 2 asks. | Move `refuseLaunchIfNeeded` below `preparedLibrary = prepareLibrary(options:)` in `AppLauncher.main`: every test still passes, and a release bundle given `--library-root <folder> --debug-script …` takes the lock, then opens and migrates that catalog before it refuses. | Tests: ruling 2, "before it opens a library" |

For C1, either of these closes it:

- the step `status.md` proposes, `RELEASE_BUNDLE=1 Scripts/build-app.sh all` in
  the bundles job, with its 20-minute limit raised;
- cheaper, a compile only, since the errors in question don't depend on the
  build configuration: `RELEASE_BUNDLE=1 swift build --scratch-path
  .build-release --product PhotoApp`, and the same for `PhotoImporter`.

A CI step on push runs after the merge (the owner's pull requests are not built),
which is still before any tag. Where it goes and what it costs in CI time is the
owner's call.

For C2, also require that the refusal's range comes before
`LibraryLaunchGuard.current` and `prepareLibrary(options:`.

## Questions

None for the designer or product manager. C1's placement is for the owner.

## Checked and fine

- **Release executables**, both apps (`nm` with `swift-demangle`, and `strings`):
  no symbol of `PhotoFixtures`, any `Fake…`, `DebugScript`, any
  `Debug…Commands`, the probes, `WindowSnapshot`, `ActivityBadgeSheet`,
  `SimulatedWriteFailures` or `InspectorSegmentedWidth` (what matches is
  `LaunchOptions.namesDebugScript`, `ProjectFolder.Probe` and the app's own
  anchor probe). No "debug-script: " line and no fake server string.
  `.build-release` holds no `PhotoFixtures` artifact.
- **Guarded code a release needs:** the release build compiles, and no guarded
  whole file adds an extension or protocol conformance that shipped code could
  silently fall back from.
- **Refusal:** release copies of both apps, each with its own bundle identifier,
  exited 64 with the one line and empty standard output, with `quit` and with
  the switch last and no value. No library folder or preferences file was made.
- **Development and unscripted launches:** `isBuiltIn` is true there, so the
  refusal is nil; `debugScript` is parsed as before, so the launch guard,
  in-memory key store, Photos rule (`usesSystemLibrary`) and alerts are
  unchanged. `AboutLinks.opensInBrowser` returns the same values. The
  importer's `ImporterLauncher` is the same pattern as `AppLauncher`.
- **Manifest:** `dump-package` with `RELEASE_BUNDLE` at `1`, `0`, `1` and empty
  flipped the condition and PhotoApp's dependency each time. CI and the hook's
  builds set no such variable. `release.yml` sets it on the one step that builds.
- **Packaging** (scratch copy of the tree): exit 0 on two release bundles; exit 1
  on two development bundles and on each mixed pair. Each of the five markers is
  absent from both release executables; the library app's development
  executable has all five, the importer's has the two that apply to it.
- **Scripts:** both parse under `dash`; `package-release.sh` also ran under
  `zsh --emulate sh`. `RELEASE_BUNDLE=yes` exits 2.
- **Tests:** the refusal tests use API that is new here, and each boundary test
  checks something `develop` lacks (guards, no fake import, the refusal call,
  the script lines). Deterministic by structure: a pure function and reads of
  source files; no timing, shared state or order. `status.md` records a failing
  run with one guard removed.
- **User guide:** the new paragraph is in the `not-in-book` section and matches
  the behavior.

## Not filed

- The one-line `debug…` hooks and accessors left in app types (`status.md`,
  "Not done"): nothing in a release bundle can set them from outside.
- `--library-root --debug-script "…"` reads the switch as the folder, so it is
  not refused: a malformed command line, and the parser's shape is not new.
- `RELEASE_BUNDLE=1` exported in a shell reaches `test-app.sh` (every scenario
  exits 64) and `swift test` (does not compile): deliberate setting, fails loudly.
- No test of the switch in `Package.swift` itself: if it broke,
  `package-release.sh` would refuse the bundles.
- `CLAUDE.md` (Layout, `Sources/PhotoFixtures`) says PhotoApp links it, now true
  of development builds only: a change to propose to the owner.

## Follow-up

(After the engineer's fixes.)

### Second pass (2026-12-22): `e9599b35..ef196900`

Verdict: C1 and C2 are fixed, nothing new to fix, ready for qa-tester.

| # | State | Commit |
|---|---|---|
| C1 | Fixed, in the form the owner ruled: a compile-only step in `build.yml`'s bundles job. | `ef196900` |
| C2 | Fixed. | `7e4e9f6e` |

Build and tests on `ef196900`: `swift build` clean; `swift test` 2179 tests in
275 suites (1 known issue) and 94 in 16 passed.

**C1, what was run.** On a `git archive` copy of the tree, Xcode 26.3, the
step's script read out of the YAML and run with `bash -e` after a plain
`swift build` (so `.build` held `PhotoFixtures`, as after the job's bundle
step):

| Code in the copy | Result |
|---|---|
| As committed | exit 0, 56 s from empty; `.build-release` has no `PhotoFixtures` module |
| `import PhotoFixtures` unguarded in `AppLauncher.swift` | exit 1, `no such module 'PhotoFixtures'` |
| `InspectorSegmentedWidth` named in unguarded app code | exit 1, `cannot find 'InspectorSegmentedWidth' in scope` |

**C1, read from the workflow.**

- Runs on pushes to `develop` and `master`, outside pull requests and manual
  runs; the job's `if` leaves out only the owner's own pull requests.
- A documentation-only change skips the step like the others, and the job still
  reports.
- A failed earlier step skips it (and the job is already red); in the script,
  `bash -e` stops at the first failing build.
- It runs after "Select Xcode 26.3", which holds for the rest of the job.
- A debug compile is enough for a missing guard: the only compilation condition
  in the Swift sources is `DEBUG_SCRIPT` (no `#if DEBUG`, no `canImport`), and
  the manifest's per-configuration settings are optimizer flags. Both
  configurations see the same declarations and dependencies.
- Time: in the last 58 successful bundles jobs, adding the same run's `Build`
  step (the upper bound for this compile) gives at most about 18 of the 20
  minutes; typical is about 14.
- The YAML parses and the step's keys are ordinary ones. `actionlint` was not
  run, and GitHub has not run the step yet.

**C2.** In the copy, the library app's call moved below `prepareLibrary` fails
`entryPointsRefuse` with 2 issues, and the importer's moved below
`ImporterApplication.main()` fails it with 1; unchanged, the two suites pass (10
tests). Deterministic by structure: it reads two source files, with no timing,
shared state or order.

**Not filed (second pass).**

- The 20-minute limit has about 2 minutes to spare on the slowest runners seen:
  an estimate, and no run would have gone over; raise it if a run comes close.
- `develop`'s branch rules require only "Build and test (macos-26)", so on an
  outside pull request into `develop` a failed release compile shows but does
  not block the merge (`master` requires both jobs): a repository setting, not
  this diff, for the owner if wanted.
