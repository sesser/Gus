# Library lock fails open: code review

Owner: code-reviewer. Date: 2026-12-14. Step 4 of `docs/WORKFLOW.md`.
Reviewed: `bug/library-lock-fail-open`, `047982f..819418c` (commits `5cfe84d`, `819418c`). Build and tests: `swift build --build-tests` clean; `swift test --filter LibraryLockFailOpenTests` passed 11 of 11 in each of 5 runs; command, CLI, catalog, render, remote-security, localization and branding suites (`CommandTests|MaskCommand|CameraMatteCommand|DetectionMaskCommand|RenderInputLibrary|RenderOutputProtection|BatchCommand|LensCommand|HermeticCommand|CommandLine|Catalog|RemoteSecurity|LocalizationTests|BrandingTests`) passed 157 tests in 35 suites; `HelpBookTests|InAppHelpTests` passed 50; full `swift test`: 2130 tests in 271 suites passed, with 1 known issue (#346, `RAWDecodeTests`, already on `develop`). I did not launch the app.

## Verdict
Ready for qa-tester after one small wording fix (C1). The fix closes every path I could find that opened the catalog without the lock. The schema guard is correct against GRDB 7.11.1's bookkeeping. `photocli` reads open read-only with no stray writes. The tests would fail without the fix. C1 is a user-visible defect in the alert for a lock that can't be taken. C2 and C3 are test nits.

## Findings
| # | Severity | Where | Finding | Failure | Rule |
|---|---|---|---|---|---|
| C1 | Should fix | `Sources/PhotoApp/AppLauncher.swift:87` | The "can't lock" alert puts `NSError(domain: NSPOSIXErrorDomain, code:).localizedDescription` in parentheses. For a POSIX error that is a whole sentence ("The operation couldn’t be completed. Permission denied"), not the short reason DQ1 shows. | A library folder at 0555 (status A4) gives: "‹app› can't lock the library in …/Library (The operation couldn’t be completed. Permission denied). Check that you can change files in that folder, …". I checked this with a Swift script: `localizedDescription` for code 13 prints that text, and `localizedFailureReason` prints "Permission denied". The alert could not be scripted, so A4 only saw the standard-error line, which uses `strerror` and is correct. Fix: `.localizedFailureReason ?? String(cString: strerror(code))`. | DQ1 wording; user-facing strings |
| C2 | Nit | `Tests/PhotoCoreTests/LibraryLockFailOpenTests.swift:79-94` (`launchRefusedWhenLockUnavailable`) | The test relies on `open(O_CREAT)` failing in a 0555 folder. Root ignores the mode bits. | Run as root, the lock is taken, `open` returns `.opened` and the `#expect` fails. CI (`runner`) and the pre-push hook do not run as root, so this is theoretical. An `.enabled(if: getuid() != 0)` trait would make the assumption explicit. Cleanup is correct: the `defer` restores 0755 before `withTemporaryDirectory` removes the folder, whether or not the expectations pass. | Tests |
| C3 | Nit | `Tests/PhotoCoreTests/LibraryLockFailOpenTests.swift:249-265` (`write(_:whileHolding:)`) | (a) The doc comment says "Synchronous, so the semaphores never block a task". The helper is called from the async test body, so `held.wait()` blocks a cooperative-pool thread for up to 0.5 s. That cannot deadlock, because the holder runs on a Dispatch global queue, but the comment is wrong. (b) The holder's write is `try?`. If it ever threw before its closure ran, `held` would never be signalled and the test would hang rather than fail. | Use `held.wait(timeout: .now() + 10)` and record a timeout, or signal from a `defer`. Fix the comment. | Tests (deterministic, no hang) |

## Questions
- **For the owner (Q1, scripted launches):** on a refusal, a `--debug-script` or `--benchmark-scroll` launch writes the reason to standard error and exits 75, 73 or 65 with no alert. The engineer extended the launch-guard ruling of 2026-11-07 (an alert keeps a script from ending) to these refusals. The code does this correctly and consistently (`AppLauncher.swift:40` uses the same test as `LibraryLaunchGuard`'s `scripted`). It is still a new application of that ruling, so it is for the owner to confirm.
- **For the designer:** DQ1 in `status.md` (the alert's wording) is still open. C1 is a code defect in how the system reason is filled in, whatever the wording.

## Checked and fine
- **No unlocked open remains.** `Catalog.open` is called only from `LibraryOpening.open` (under the lock), `CommandEnvironment.openLibrary(forWriting: true)` (only when `Access.writes`, after `lockLibrary` succeeded in `CommandRegistry.run`) and `photobench` (see Not filed). The other openers:
  - `LibraryModel.open(_:)` now only wraps a `PreparedLibrary`.
  - The standalone importer opens no catalog: nothing in `Sources/PhotoImporter` or `PhotoUI` references `Catalog`, `LibraryLock` or the registry.
  - No debug-script command opens a second catalog or runs the registry in process.
  - There is no retry in `LibraryErrorView`.
  - `LibraryLoader.loaded` stops a rebuilt loader from opening again. On `develop` a second `LibraryLoader()` would have re-run `LibraryModel.open`.
- **Lock lifetime and release.** The lock goes `PreparedLibrary` → `LibraryModel.libraryLock`, and the model is held strongly by `LibraryLoader.loaded` for the life of the process. Nothing nils or releases it. Release on refusal:
  - `.held` and `.unavailable`: the lock was never taken.
  - `IncompatibleSchema`: released before returning.
  - Any other error: released, then rethrown.
  - `launchRefusedForNewerCatalog` checks that the lock is free after a refusal.
- **Other failures.** Errors from `LibraryModel.locations`, a damaged catalog or a failed migration become `.failure`, which goes to the library window's error view as before, with no lock held. Errors other than the three refusals never exit the app.
- **Launch order and isolation.** The order is `LibraryLaunchGuard` → `DataDirectoryMigrator` (standard location only) → `createDirectories` → lock → catalog. A refused guard therefore touches nothing, as before. `AppLauncher.main`, `prepareLibrary`, `preparedLibrary` and `LibraryLoader.loaded` are all main-actor. The 2 s lock wait and the migration ran on the main thread before too (in SwiftUI's `@State` initializer), and now run before any window exists. The alert path is the same pattern the guard already used.
- **`Catalog.IncompatibleSchema` against GRDB 7.11.1.**
  - `appliedIdentifiers` returns every row of `grdb_migrations`, unknown identifiers included. With no such table it returns `[]`.
  - `migrations` is the registered list. `CatalogSchema` uses no `merging:` identifiers and no `eraseDatabaseOnSchemaChange`, so "applied minus registered" is exactly the newer case (the same test as GRDB's `hasBeenSuperseded`).
  - A fresh, empty catalog gives `[]`, so there is no mismatch and it migrates. `launchRefusedWhileLocked` opens a new catalog this way.
  - `openForReading` on a file with no migrations table reports `.older` with every migration missing. `photocli` refuses before that when there is no file at all.
- **No race between the check and the migration.** The newer check runs in a pool read before `migrate`, not in the same transaction, but no build with this fix migrates without the lock (app and write commands). An older build can only apply migrations this one knows, so it cannot make the catalog "newer" in that gap. A read-only open that overlaps an app migration sees whole migrations (each is one transaction), so at worst it refuses as `.older`.
- **`photocli` routing.**
  - Every `openLibrary` call in `LibraryCommands`, `MaskCommands` (four), `MergeCommands` and `RenderCommands` goes through `invocation.openLibrary()`.
  - `CommandInvocation` is built only in `CommandRegistry.run`, with the same `writes` that decided the lock.
  - Read commands write nothing to the catalog. `query`, `mask list`, `render` (`details`, `masterFiles`), `export` (`exportPresets`, `version`, `ExportJob`: `details`, `keywords`, `masterFiles`) and `MaskRasterStore` (in-memory) only read.
  - The `--dry-run` paths of `develop` and `mask add|set|remove` skip `setEditStack(s)`, and the detection raster is stored only in that skipped call.
  - No `try?` swallows a catalog write on any of these paths.
- **Read-only open and WAL (#222).** The read-only `DatabaseQueue` gets `busyMode .timeout(5)` (GRDB's `readonlyBusyMode` is nil for a queue). It still touches `-shm`, as the doc comment says. A read-only folder that has no `-wal`/`-shm` fails to open, as `Catalog.open` did before, so nothing regresses.
- **Busy timeout.** GRDB writers begin `IMMEDIATE`, so the busy handler covers a write that meets another connection's write. Pool readers already had 10 s (`DatabasePool.swift:137`, only when unset). PhotoApp and PhotoUI make no synchronous `database.read`/`write` call (all are `await`). The app has one writer, and `photocli` cannot write while the app holds the lock, so no main-actor caller can newly block for 5 s. No test expects `SQLITE_BUSY`.
- **Tests fail without the fix.** I reasoned this through and did not re-run it; the engineer's run on `047982f` is in `status.md`.
  - `readCommandDoesNotMigrate`: the old `Catalog.open` migrates.
  - `commandsRefuseNewerCatalog`, `writerOpenRefusesNewerCatalog` and `readerOpenRefuses*`: there was no guard before.
  - `busyTimeoutWaitsOutAnotherWriter`: the old default was `.immediateError`.
  - The four launch tests exercise `LibraryOpening`, which is new. The app's wiring is shown by status evidence E1 and A1-A5, and qa-tester re-checks it.
- **Determinism, structural argument plus 5 clean runs of the suite.**
  - The lock tests hold the `flock` from the test process through a second open file description, which conflicts as another process would. They involve no timing: the 100 ms only bounds retries of a lock that is certainly held.
  - The busy test is ordered by the semaphore, and the waiter's 5 s is 10x the 0.5 s hold. It could fail only if the holder thread were delayed more than about 4.5 s after it signals.
  - Five runs rule out only a flake more frequent than about 1 in 2. The structural argument is the evidence.
- **Strings and guide.**
  - The four new keys are in `Localizable.xcstrings` with comments and positional `en` values.
  - The interpolations match the keys: `Int` gives `%lld`, `String` gives `%@`. The product name comes only from `AppBranding.displayName` via `%@`.
  - `LocalizationTests` and `BrandingTests` pass.
  - The three `docs/USER_GUIDE.md` edits sit in existing sections (Data locations in the book; Development options and Scripting in `not-in-book`), and `HelpBookTests` pass.
- **No other rules affected.** No migration, rendering, edit-stack, sidecar, pair, undo, network or dependency change. No `@unchecked Sendable` or `nonisolated(unsafe)`. `RemoteKeyGate`'s and `LibraryLock`'s doc comments are now accurate.

## Not filed
- `photobench` opens catalogs with `Catalog.open` and takes no lock. It is a development tool that always needs `--library-root` (scratch libraries), and it now refuses a newer catalog. This agrees with `status.md`.
- `DataDirectoryMigrator` runs before the lock (as on `develop`). The lock's path depends on the migrated location, and it matters only on the first launch after a rename while an old-named copy is running.
- `docs/USER_GUIDE.md:2310` has a `<!-- /book -->` with no matching opener. It was already there on `develop` (line 2301), and the Help Book build accepts it.
- The standard-error line says "Nothing was opened" for a newer catalog, which was in fact opened for one read. Wording only; nothing was changed.
- A file system without `flock` (some network mounts) now refuses with exit 73 instead of opening unlocked. A WAL catalog does not work on network file systems anyway.

## Follow-up
(Second pass.)
