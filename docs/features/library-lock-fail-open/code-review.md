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

### Second pass

Date: 2026-12-14. Reviewed: `7a3e2cb` (on `84fd6cc`). It changes only `Sources/PhotoApp/AppLauncher.swift`, `Sources/PhotoUI/Resources/Localizable.xcstrings`, `Tests/PhotoCoreTests/LibraryLockFailOpenTests.swift`, `docs/USER_GUIDE.md` and `status.md`. Tests: `swift test --filter "LibraryLockFailOpenTests|LocalizationTests|BrandingTests|HelpBookTests"` ran 49 tests in 4 suites, and all passed (run as a non-root user, so the C2 test ran and was not skipped).

| # | Result | Evidence |
|---|---|---|
| C1 | Fixed, `7a3e2cb` | `AppLauncher.swift:86-87` uses `localizedFailureReason ?? String(cString: strerror(code))`. I ran a Swift script on this macOS. For codes 13, 30, 1, 2, 28 and 45, `localizedFailureReason` gives the short reason ("Permission denied", "Read-only file system", …), the same text `strerror` gives. For an unknown code (999) it is nil, and the fallback gives "Unknown error: 999". The parenthesis now holds a short reason in every case. |
| C2 | Fixed, `7a3e2cb` | `LibraryLockFailOpenTests.swift:80` has `.enabled(if: getuid() != 0)` and a comment saying why. |
| C3 | Fixed, `7a3e2cb` | The doc comment is now accurate. `done` is signalled from a `defer` in the holder block, so a holder whose `write` throws still signals it. Both waits are bounded at 10 s. If `held` times out, the helper returns `HolderDidNotTakeTheLock`. Its only caller, `busyTimeoutWaitsOutAnotherWriter`, expects `nil`, so a timeout fails the test instead of passing it. The `defer { done.wait }` is declared before the `guard`, so it runs on both return paths. **Without the busy timeout the test still fails**, for two independent reasons. (1) The `busyMode` check records an issue for anything other than `.timeout`. (2) `held` is signalled inside the holder's write transaction, after GRDB's `BEGIN IMMEDIATE`, so the writer's own `BEGIN IMMEDIATE` meets a held write lock. Under `.immediateError` that returns `SQLITE_BUSY` at once, and `failure` is non-nil. I reasoned this through and did not run it, because running it would mean editing `Catalog.swift`. |

The rest of the commit:

- **The String Catalog matches the call sites.**
  - The four new keys are exactly the Swift interpolations: `String` gives `%@` and `Int` gives `%lld`.
  - A script checked each `en` value against its key with sequential positions. All four matched: 4, 3, 2 and 2 arguments, in the call sites' order (name, folder, reason, name; name, ID, name; name, name; name, name).
  - The four old keys are gone from the catalog, and nothing in `Sources` or the guide still uses them.
  - The product name enters only through `%@` from `AppBranding.displayName`.
  - The text matches the DQ1 ruling in `review.md` word for word.
  - `LocalizationTests` and `BrandingTests` pass.
- **The `.older` fallback cannot fire at launch.** `LibraryOpening.open` turns an `IncompatibleSchema` into `.incompatibleCatalog` only when it is caught from `Catalog.open` (`LibraryOpening.swift:83`). `Catalog.open` calls `schemaMismatch(db, requiringAll: false)`, which returns `.older` only when `requiringAll` is true (`Catalog.swift:79`). Its other step is the migrator, and GRDB's `migrate` never throws `IncompatibleSchema`. Only `openForReading` (requiringAll: true) produces `.older`, and nothing calls it on the launch path. So in a Debug build the `assertionFailure` at `AppLauncher.swift:99` cannot be reached in a real launch. The `.newer` case is matched explicitly.
- **`abbreviatingWithTildeInPath`.** In my script, a path under the home folder became `~/Library/Application Support/X`, and `/Volumes/Ext/Lib` was left as it is. The app is not sandboxed (the repository has no `app-sandbox` entitlement), so `~` is the real home folder. The standard-error line still gives the full path, which is right for scripts.
- **`docs/USER_GUIDE.md`.** The Data locations paragraph uses the alerts' terms and stays inside its existing book section. `HelpBookTests` passes.
- **Nothing else changed:** no other source or test file, no migration, rendering, dependency or network change.

Remaining findings: none open.

Verdict (second pass): ready for qa-tester.

### Third pass

Date: 2026-12-14. Reviewed: the QA fixes `8de5c3b` and `51355d1` (`git diff e934c96..HEAD -- Sources Tests`, head `980dac7`; `980dac7` and `96cb915` are docs only). They change `Catalog.swift` (`openForReading`, `UnwritableFolder`, `createEmptyWALIfMissing`, `isWALDatabase`), one `catch` in `CommandRegistry.swift`, and `LibraryLockFailOpenTests.swift`.

Build and tests:
- `swift build --build-tests` after touching both changed files gave no new warnings (Swift 6 language mode, tools 6.0).
- `swift test --filter "LibraryLockFailOpenTests|RenderOutputProtectionTests|CommandTests|MaskCommand|CameraMatteCommand|DetectionMaskCommand|RenderInputLibrary|BatchCommand|LensCommand|HermeticCommand|CommandLine|CatalogTests"` passed: 107 tests in 20 suites.
- `swift test --skip-build --filter LibraryLockFailOpenTests` passed 13 of 13 in each of 20 runs (load average 3 to 10).
- I did not run the full suite, and I did not launch the app.

Scripted checks with `.build/debug/photocli` on a `photobench` library under the scratchpad (`cr3/`). Each case copies only `catalog.sqlite` unless the case says otherwise:

| Case | Result |
|---|---|
| A. Catalog at 0664, umask 022, no `-wal` | exit 0. The `-wal` ends up 0 bytes and **0664**: SQLite's `robust_open` resets the mode of an empty journal or WAL it opens to the catalog's mode, so our umask-masked `open` is corrected in the same call, and when run as root SQLite `fchown`s it too. "With the catalog's permissions" holds. |
| B. `chmod 555` folder, empty `-wal`, no `-shm` | exit 1, `UnwritableFolder` ("… (Permission denied) …"). |
| C. `chmod 555` folder, `-shm` present, no `-wal` | exit 1, the same message. |
| D. `-wal` is a directory | `O_EXCL` gives `EEXIST`. Nothing is created. The open retries once and then reports the raw "SQLite error 14". Acceptable for a damaged folder. |
| E. `-wal` is a dangling symlink | `O_CREAT\|O_EXCL` fails on any symlink with `EEXIST`, so nothing is created at the target. Then the raw error 14. Nothing is written outside the folder. |
| F. `catalog.sqlite` is a symlink to a file in another folder | exit 1 (raw error 14), and an empty `catalog.sqlite-wal` is left beside the **link**. See C4. |
| G. A stale `-shm` whose header claims 12 KB of WAL frames (copied from a live connection), no `-wal` | exit 0. SQLite takes the exclusive dead-man lock on the `-shm`, resets it and recovers from the empty `-wal`, so it reads the catalog file (ratings 0, the state the file holds). The catalog's sha-256 is unchanged. |
| H. Race: `photocli rate` (a writer) and `photocli query images` started together on a catalog with no `-wal`, 40 times | 40 of 40: both exit 0, the rating is 5, and `integrity_check` is ok. |

#### Q2: SQLite's WAL rules, checked against SQLite's documented behavior and its source, not the summary in `status.md`

- **A zero-length `-wal` is a state SQLite makes itself.** It is valid and holds no frames. The WAL format reads a WAL with no valid 32-byte header as empty. `wal_checkpoint(TRUNCATE)` leaves a file like this, and on this Mac so does every close: `photobench import` left a 0-byte `-wal` (Apple's persistent WAL). A reader or writer that opens it runs recovery, finds `mxFrame = 0` and reads the catalog file. A writer starts the WAL by writing its header with new salts. A checkpoint of it has nothing to copy. So the empty `-wal` cannot make anyone see a stale or truncated database. It cannot lose a committed transaction either, because a commit lives in the `-wal` and we never open an existing one.
- **Creating at the same moment as a writer.** SQLite opens the `-wal` with `O_RDWR|O_CREAT`, without `O_EXCL`, and never truncates it on open. Our `O_EXCL` means exactly one side creates the file. If we create it first, the writer opens our empty file, which is the same state it would have made. If the writer creates it first, we get `EEXIST` and touch nothing, even if frames are already in it. We open with `O_WRONLY` and write nothing, and `O_EXCL` excludes truncating a file someone else made. Case H exercised this.
- **The last writer closes and removes the `-wal`** (SQLite without persistent WAL; not macOS's own build, as case A's seed shows). `sqlite3WalClose` deletes the file only while it holds an EXCLUSIVE lock on the catalog. That lock is available only when no other connection holds SHARED, and a WAL-mode connection holds SHARED for as long as its WAL is open. Two orders are possible:
  - We create the file, the closer deletes it, and then our first statement opens the WAL. Our open's first statement (GRDB's `PRAGMA synchronous`, which reads the schema) fails with `SQLITE_CANTOPEN` inside `DatabaseQueue.init`. That is caught at `Catalog.swift:96`, and the retry creates the file again.
  - We have already opened the WAL. Then the closer cannot get EXCLUSIVE, so it does not delete it.

  A second closer in the retry window would need another writer, which the library lock excludes. The single retry is enough. If it is not, the raw error is reported, not a wrong read.
- **A hot `-wal` is absent but a `-shm` is present.** The `-wal` can be absent while a connection is open only if someone deleted a hot WAL, and that corrupts the copy whatever we do. Otherwise no connection holds the `-shm`. The first connection opens it read-write (a read-only connection still does), takes the dead-man lock and truncates it, and recovers from the empty `-wal`. Case G showed this.
- **The header check** (`Catalog.swift:129-134`) is bounds-safe:
  - `read(upToCount: 20)` returns a new `Data` that starts at index 0, and its count must be 20 before `[18]` and `[19]` are read.
  - A shorter file returns false. So does an empty file, a directory (the read throws `EISDIR`, and `try?` makes that false), an unreadable file (`FileHandle` throws) and a file that is not a database (the magic does not match).

  #222's guarantee holds. `RenderOutputProtectionTests.unreadableStandardLibraryIsNotRead` passes, and its garbage catalog gets nothing beside it. The `||` treats a file with only byte 18 = 2 as WAL, although SQLite takes the WAL path on byte 19 alone. The worst case is an empty, harmless `-wal` beside an odd file (see Not filed).
- **Read-only folder.** SQLite's WAL page, "Read-Only Databases", says that since 3.22.0 a read-only WAL database opens only if the `-shm` and `-wal` exist or can be created, or with `immutable`. So the folder really is unreadable without both files, and cases B and C showed it. The message says SQLite "has to create its -wal and -shm files". In case B only the `-shm` is missing, but the sentence is still true of what SQLite needs, and its advice (make the folder writable, or copy the library) fixes both cases. `UnwritableFolder` is raised only when the open failed with `SQLITE_CANTOPEN` and either our create failed or `access(W_OK)` fails, so a writable folder never gets it.
- **CLAUDE.md rules.** The only file created is `Library/catalog.sqlite-wal`, inside the library's catalog folder, far from any master. `O_EXCL` refuses every symlink, so nothing is created elsewhere. The catalog file is opened read-only for the header and by a `readonly` connection, and its sha-256 was unchanged in cases A to G. No migration, rendering, sidecar, pair, network or dependency change.
- **Doc comment and guide.** The `openForReading` doc comment (`Catalog.swift:65-85`) now matches what I saw: an empty `-wal` only for a WAL-mode header with none, the catalog's permissions, the `-shm` written by every read, nothing beside a damaged file, and `UnwritableFolder` in a folder that can't be written. `docs/USER_GUIDE.md:2402-2408` says reads open the catalog "read-only", never update an older library, and stop with `incompatibleCatalog`. All of that is still true, and the guide says nothing about the folder being left untouched, so nothing there is now wrong. The `status.md` paragraph "What a read touches" matches cases A and G.

#### Q1: the busy test (`LibraryLockFailOpenTests.swift:293-369`)

- **Sendability.** `Thread(block:)` takes a `@Sendable` closure. Everything it captures is `Sendable`: `Catalog`, `DispatchSemaphore`, `CheckedContinuation`, `Int64`, and `Flag` (a final class whose only stored property is a `let` `Mutex<Bool>`). The language mode is Swift 6, and the file compiles with no warning. There is no `@unchecked` or `nonisolated(unsafe)`.
- **The continuation is resumed exactly once.** Only the writer thread resumes it, and it does so as its last statement (`:366`), with no early return or `throw` before it. Every wait on that path is bounded: `held` at 30 s, the write by the 5 s busy timeout, and `holderDone` at 30 s. So it is always reached, and the holder thread never resumes. If the holder fails before taking the lock, it signals `held` itself, and the writer reports `HolderDidNotTakeTheLock` through the flag. The flag is set before `held.signal()`, so the writer never reads a stale value.
- **It still fails without the fix**, deterministically. With `.immediateError`, the `busyMode` check at `:298-302` records "No busy timeout configured" whatever the scheduling. The behavioral half fails too unless the writer thread is delayed more than 0.5 s after the signal. The engineer showed it failing with `SQLite error 5` with `busyMode` set back, which `status.md` records.
- **Determinism: the structural argument holds.**
  - The holder and the writer are new kernel threads, so neither waits for a worker of the Dispatch or cooperative pool, which was the cause of Q1.
  - GRDB's synchronous `write` runs on the calling thread (`dispatch_sync` on the connection's serial queue).
  - The semaphore orders the write after the lock is held.
  - The only timing left is the 0.5 s hold against the 5 s busy timeout. The test could fail only if the holder thread were descheduled for more than about 4.5 s while it holds the lock. A late writer just writes uncontended and passes.

  Evidence: the structural argument, plus 20 of 20 suite runs here and the engineer's 5 full runs under load. Twenty runs alone bound a flake rate only to about 1 in 7; the argument is the claim.
- **The new tests.**
  - `readCommandReadsCatalogWithoutWAL` checks exit 0, the catalog's bytes unchanged and an empty `-wal`. On `e934c96` it would fail with error 14 (QA's U5, and the engineer's run).
  - `readCommandInReadOnlyFolderWithoutWAL` is skipped for root, and its `defer` restores 0755 before the temporary folder is removed.
  - `keepOnlyCatalogFile` checkpoints with `TRUNCATE` before it removes the WAL files, so the catalog file is complete.

#### Third-pass findings

| # | Severity | Where | Finding | Failure | Rule |
|---|---|---|---|---|---|
| C4 | Nit | `Sources/PhotoCore/Catalog/Catalog.swift:118-121` | `createEmptyWALIfMissing` reads the header and creates the `-wal` at `url.path`, the symlink when `catalog.sqlite` is one. SQLite resolves the symlink and looks for the `-wal` beside the target (checked: system `sqlite3` on a symlinked catalog created `-wal` and `-shm` in the target's folder). | Case F: a `catalog.sqlite` symlink whose target has no `-wal`. `photocli query projects` exits 1 with raw "SQLite error 14", and leaves an empty `catalog.sqlite-wal` beside the link. On `develop` the same read worked, because a writer created the `-wal` beside the target. This is rare: it takes a symlink to the catalog file itself, not to a folder, and a target never opened by the app, since any open leaves a `-wal` behind. It harms nothing, because the stray file is empty. Fix: use `url.resolvingSymlinksInPath()` for the header check and the `-wal` path. | Correctness (Q2's case, not covered) |

#### Third-pass Not filed

- `isWALDatabase` accepts byte 18 = 2 alone, but SQLite reads the WAL only when byte 19 = 2. A file with only byte 18 set (no SQLite writes one) would get a harmless empty `-wal`.
- A catalog that can't be read (mode 000) in a folder that can't be written gets the `UnwritableFolder` message, which names the folder and not the file. This needs two faults at once, and the message still names a real one.
- In a writable folder, a `-wal` that is a directory or a dangling symlink gives the raw "SQLite error 14" after one retry. These are damaged folders, and the result is a clear failure, not a wrong read.

#### `/security-review`

Not warranted for these commits:
- **Parser of outside files.** The only reading is a fixed 20-byte compare of the catalog's header, with its count checked first. It allocates nothing that depends on the file and passes nothing on.
- **File writing outside the library.** Nothing is written outside it. The one file created is `catalog.sqlite-wal` inside the library's catalog folder, `O_EXCL` refuses symlinks (case E), and with C4 fixed the file goes beside the real catalog.

There is no subprocess or network code.

Remaining findings: C4 (Nit, the engineer fixes or drops it). Q1 and Q2 are fixed as far as code review can tell.

Verdict (third pass): ready for the QA rerun.

### Fourth pass

Date: 2026-12-14. Reviewed: `cf3fae4` only (`Catalog.swift`, `LibraryLockFailOpenTests.swift`, `status.md`; nothing else changed). `swift test --filter LibraryLockFailOpenTests`: 14 of 14 pass.

- **C4: Fixed in `cf3fae4`.** `openForReading` resolves `url` once and uses the resolved path for the header check, the `-wal` and the `UnwritableFolder` folder. It still opens SQLite with `url`, and SQLite resolves the link itself, so both now look in the same folder. `Catalog.swift:124` is the only place in `Sources` that builds a `-wal` or `-shm` path. For a library folder that is itself a symlink nothing changes: the physical path is the same before and after.
- **The new test fails without the fix** (read, not run). Without the fix, `isWALDatabase` follows the link and returns true, so the `-wal` is made beside the link. SQLite then looks beside the target, finds none, and fails with `SQLITE_CANTOPEN`. The link's folder is writable, so the open retries once, the second create gets `EEXIST`, and error 14 is thrown. Three of the test's expectations fail: the exit code, the `-wal` beside the target and no `-wal` beside the link. This matches the engineer's note in `status.md`. Determinism: structural, since there is no timing, only file state.
- **The new consequence, an empty `-wal` beside a target outside the library, is acceptable.** It is made only when the target is a readable file with a WAL-mode SQLite header and has no `-wal`. A master (an image or a video) never has that header, so masters are never touched. `O_CREAT|O_EXCL` creates a 0-byte file with the target's mode and refuses an existing file or symlink. SQLite then makes the `-shm` there whether we act or not: any writer open on `develop` makes and writes both files in that folder. So the branch writes less outside the library than `develop` does. If the target's folder can't be written, `UnwritableFolder` now names that folder, which is the one that needs fixing.
- **`/security-review`: worth running, scoped to `cf3fae4`.** The commit changes where a file is written, and the new place can be outside the library, which is the rule's trigger. I expect it to find nothing: the target is chosen by a symlink in the library the user points at, the file is created empty with `O_EXCL`, and only beside an existing SQLite WAL database.

Remaining findings: none. Verdict (fourth pass): ready for the QA rerun.
