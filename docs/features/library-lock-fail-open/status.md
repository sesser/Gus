Issue: #392 · Complexity: Hard

# Library lock fails open: implementation status

Owner: swift-macos-engineer. Bug fix (no PRD or design; `docs/WORKFLOW.md`,
"Bug fixes") for issue #392, which folds in and closes #234. Branch
`bug/library-lock-fail-open`, cut from `develop` at `047982f`. Owner rulings
of 2026-12-14 are in the issue; they are not reopened here.

**Status: Done.** Next: code-reviewer (on opus: Complexity Hard, and the
diff touches the catalog's open path, `photocli` writes and a lock shared
across processes), then qa-tester. The designer only for the alert's wording
(Design questions in the report); the fix adds an alert but no other UI.

States: Not started · In progress · Done · Blocked · Deferred.

## Bug

Four defects, from the code audit of 2026-12-14 (data-integrity item 3).

### 1. The app opens a library another process has locked

**Steps to reproduce** (at `047982f`).
1. Make a scratch library (`photobench generate`, `photobench import
   --library-root <lib>`).
2. Hold `<lib>/Library/library.lock` from another process (any `flock`
   holder; here a short Python script).
3. Run the bundle's executable with `--library-root <lib> --debug-script
   "wait 2; print items; quit"`.

**Expected.** The app says the library is in use (naming the holder's
process ID) and quits without opening the catalog.

**Actual.** It waits 2 s, logs a warning, opens the catalog unlocked and
runs: the script printed the library's items and the app exited 0
(evidence E1 below). Two processes can then write one library.

**Root cause.** `LibraryModel.open` caught any `LibraryLock.acquire`
failure, logged it and went on with `lock = nil`
(`Sources/PhotoApp/Model/LibraryModel.swift`, lines 894-902 at `047982f`).
`.unavailable(errno:)` (lock file can't be created) was swallowed the same
way.

### 2. `photocli` read commands migrate the catalog (#234)

**Steps.** Run `photocli query projects --library-root <lib>` on a library
whose catalog lacks the newest migration.

**Expected.** Nothing in the catalog changes; the command says the catalog
is too old for it.

**Actual.** The newest migration runs: a newer `photocli` that only reads
upgrades the library, which an older app may then not open.

**Root cause.** `CommandEnvironment.openLibrary` called `Catalog.open` (a
`DatabasePool` writer that runs the migrator) for every command, reads
included, without the lock.

### 3. No busy timeout

**Expected.** A write that meets another connection's write (another
process, or a second pool) waits for it.

**Actual.** It fails at once with `SQLITE_BUSY` ("database is locked",
evidence E2).

**Root cause.** `Catalog.makeConfiguration` left GRDB's `busyMode` at
`.immediateError`.

### 4. Newer catalogs are not refused

**Expected.** A build that finds migrations it does not know in a catalog
refuses it before writing anything (app: alert and quit; `photocli`: a
`CommandError`). A read-only open of a catalog too old for the build refuses
the same way.

**Actual.** `Catalog.open` ran the migrator, which skips identifiers it
doesn't know, and the build went on writing to a schema it doesn't know.
`Catalog.openForReading` opened any catalog, so a query on one too old or too
new threw an SQL error, or worse, read it wrongly.

**Root cause.** No check of `grdb_migrations` against the build's migrator.

### Tests that fail without the fix

`Tests/PhotoCoreTests/LibraryLockFailOpenTests.swift`. Run against
`047982f`'s sources (the first seven tests, written against the old API with
untyped error checks, before any source change), 6 of 7 failed with 15
issues; the seventh is a regression guard that passed before and after:

| Test | Before the fix |
|---|---|
| `readCommandDoesNotMigrate` | exit 0, no `incompatibleCatalog`, and the catalog was migrated to `v18` |
| `commandsRefuseNewerCatalog` | `query`, `rate` and `develop --dry-run` all ran; `rate` wrote the rating |
| `writerOpenRefusesNewerCatalog` | no error, and `v18` was applied to a catalog holding `v999` |
| `readerOpenRefusesNewerCatalog` | no error |
| `readerOpenRefusesOlderCatalog` | no error |
| `busyTimeoutWaitsOutAnotherWriter` | no busy timeout; `SQLite error 5: database is locked - while executing BEGIN IMMEDIATE TRANSACTION` |
| `readCommandsWorkUnderTheLock` | passed (guard: reads still need no lock) |

The launch tests (`launchRefusedWhileLocked`, `launchRefusedWhenLockUnavailable`,
`launchRefusedForNewerCatalog`, `launchMigratesOlderCatalog`) test
`LibraryOpening`, which is new; the app's fail-open before the fix is shown by
evidence E1 (the unfixed bundle opening a locked library).

## What changed

- `Sources/PhotoCore/Launch/LibraryOpening.swift` (new): the app's open
  decision, testable in PhotoCore. Takes the lock (2 s wait), then opens and
  migrates the catalog. Returns `.opened(lock:catalog:)` or
  `.refused(Refusal)`: `.locked(processID:)`, `.lockUnavailable(errno:)`,
  `.incompatibleCatalog(Catalog.IncompatibleSchema)`, each with a standard
  error line and an exit status (`EX_TEMPFAIL` 75, `EX_CANTCREAT` 73,
  `EX_DATAERR` 65). On a refusal nothing was created or changed and the
  lock is not held. Other failures throw as before.
- `Sources/PhotoApp/AppLauncher.swift`: after `LibraryLaunchGuard`, resolves
  the library's folders, calls `LibraryOpening.open`, and on a refusal writes
  the reason to standard error, shows the alert (not in a scripted launch,
  as the guard does) and exits, all before `PhotoApplication.main()`. The
  opened lock and catalog are handed to `LibraryLoader`
  (`takePreparedLibrary`). Other failures go to the library window's error
  view as before.
- `Sources/PhotoApp/Model/LibraryModel.swift`: `open(options:)` split into
  `locations(options:)` and `open(_ prepared:)`; the fail-open `catch` is
  gone.
- `Sources/PhotoApp/PhotoApplication.swift`: `LibraryLoader` takes the
  prepared library (once per launch).
- `Sources/PhotoCore/Catalog/Catalog.swift`: `IncompatibleSchema`
  (`newer(unknownMigrations:)`, `older(missingMigrations:)`); `open` refuses
  `newer` before migrating; `openForReading` refuses both; `busyMode =
  .timeout(5)` in the shared configuration.
- `Sources/PhotoCore/Commands/CommandRegistry.swift`: `CommandInvocation`
  carries `writes` (the same `Access.writes(arguments)` that decides the
  lock) and `openLibrary()`; `CommandEnvironment.openLibrary(_:forWriting:)`
  opens read-only for reads and as a writer for writes; new code
  `incompatibleCatalog`. Every caller in `LibraryCommands`, `MaskCommands`,
  `MergeCommands` and `RenderCommands` now calls `invocation.openLibrary()`.
- `Sources/PhotoUI/Resources/Localizable.xcstrings`: four alert messages;
  the comments of "Can't Open the Library" and "Quit" now name the new alerts.
- Doc comments: `LibraryLock`, `RemoteKeyGate` (which said the app opens a
  locked library).
- `docs/USER_GUIDE.md`: Data locations (one copy at a time, the refusals),
  Development options (exit statuses), Scripting (read-only reads,
  `incompatibleCatalog`).

## Decisions and why

- **Where the decision lives.** The catalog is opened in `AppLauncher`,
  before SwiftUI exists, so a refusal can alert and `exit` the same way the
  launch guard does, with nothing of the app built. `LibraryLoader` used to
  open it inside SwiftUI's `@State` initializer, where a modal alert and
  `exit` would run in the middle of building the scene.
- **Scripted launches** (`--debug-script`, `--benchmark-scroll`) get standard
  error and the exit status only, no alert, following the owner's ruling of
  2026-11-07 for the launch guard (an alert keeps a script from ending).
- **Which commands read.** Every command whose access is `.read`, and every
  `.writeUnlessDryRun` one with `--dry-run`: `query projects`, `query
  images`, `mask list`, `render` (file with `--library-root`, or
  `--version`), `export`, `develop --dry-run`, `mask add|set|remove
  --dry-run`. `export` is `.read` (it writes files, not the catalog) and so
  is read-only now too; its tests pass.
- **Older catalogs.** The app and write commands migrate them as before;
  only a read-only open refuses (it can't migrate, and the queries assume the
  current schema).
- **Busy timeout 5 s.** GRDB writers begin `IMMEDIATE`, so SQLite's busy
  handler covers the whole write in WAL mode; a `DatabasePool`'s readers
  already had GRDB's 10 s. 5 s outlasts any single catalog write and is short
  enough that a wedged writer surfaces as an error.
- **Lock in tests.** Held from the test process with a second
  `LibraryLock.acquire`. `flock` locks belong to an open file description,
  and each `acquire` opens the file anew, so a second one conflicts exactly
  as another process's would. No child process, no timing: deterministic by
  construction. (`launchRefusedWhileLocked` gives `open` a 100 ms wait,
  which only bounds how long it retries a lock that is certainly held.)
- **Busy test** (rebuilt for Q1). The holder and the writer each run on a
  `Thread` of their own; the test awaits a continuation. The holder takes
  the write lock, sets a flag, signals a semaphore and keeps the lock 0.5 s;
  the writer waits for the signal (bounded, 30 s), checks the flag, and
  writes. With the fix the write waits (timeout 10x the hold), so it passes
  whatever the scheduling. The 0.5 s is how long the lock is held, not a
  wait for an event. Without the fix it fails unless the writer thread is
  delayed more than 0.5 s after the signal (checked: with `busyMode` set
  back to `.immediateError` it fails with `SQLite error 5`).

## Verification

Scratch library: `photobench generate --jpeg 6` and `photobench import`
into a scratchpad folder (206 photos). Bundle copies under the scratchpad
with the bundle identifier `<release id>.locktest`, every launch with
`--library-root`, none activated (no `open`). The lock holder is a
12-line Python script that `flock`s `Library/library.lock` and writes its
process ID, independent of `photocli` and the app.

| Check | Command (shortened) | Result |
|---|---|---|
| Baseline build, `047982f` | `swift build --build-tests` | clean; 2 warnings in tests (`SmartAlbumTests.swift:165`, `VirtualCopiesTests.swift:170`), pre-existing |
| E1, before the fix | unfixed bundle, lock held, `--debug-script "wait 2; print items; quit"` | exit 0 after 8 s, items printed: the locked library was opened |
| E2, before the fix | `swift test --filter LibraryLockFailOpenTests` on `047982f` sources | 6 of 7 failed, 15 issues (table above) |
| Build | `swift build --build-tests` | clean, no new warnings |
| Suite | `swift test --filter LibraryLockFailOpenTests` | 11 of 11 pass |
| Command suites | `swift test --filter "CommandTests\|MaskCommand\|CameraMatteCommand\|DetectionMaskCommand\|RenderInputLibrary\|RenderOutputProtection\|BatchCommand\|LensCommand\|HermeticCommand"` (with the suite) | 70 tests pass |
| Full run | `swift test` | 2130 tests in 271 suites pass, 1 known issue (#346, `RAWDecodeTests`, pre-existing) |
| CI toolchain | `DEVELOPER_DIR=/Applications/Xcode_26.3.app/Contents/Developer swift build --build-tests --scratch-path .build-xcode26.3` | Build complete, the same 2 pre-existing warnings only |
| Bundle | `Scripts/build-app.sh` | built; executable's SDK 27.2 (`vtool -show-build`) |
| A1 lock held | fixed bundle, lock held by the script | exit 75 after 2 s; stderr `Refusing to open the library at …/lib/Library: it is open in another process (process <pid>). Nothing was opened; quitting.` |
| A2 lock free | same launch, holder gone | exit 0, items printed |
| A3 two copies, one root | first copy `--debug-script "wait 10; quit"`, second started 4 s later | second exit 75 in 2 s naming the first's process ID; first exit 0 |
| A4 read-only folder | `chmod 555 Library`, no lock file | exit 73, `its lock file could not be opened (Permission denied, errno 13)` |
| A5 newer catalog | `v999` added to `grdb_migrations` | exit 65, `a newer version of the app changed its catalog (migrations v999 are unknown to this one)`; the catalog's migrations unchanged (`v1`…`v18`, `v999`) |
| A1, A5 again | rebuilt bundle (`Scripts/build-app.sh all`) after the standard-error wording was tightened | same exits, final wording |
| Importer | `Scripts/build-app.sh all`, test copy of the importer, `--debug-script "wait 2; quit"` | exit 0 |
| C1 `photocli query` under a held lock | `photocli query projects` | exit 0, the project listed |
| C2 `photocli rate` under a held lock | | exit 1, `libraryLocked` (as before) |
| C3 `photocli` on a newer catalog | `query projects`, `rate` | both exit 1, `incompatibleCatalog`; rating unchanged |

The standalone importer opens no catalog and takes no lock (nothing in
`Sources/PhotoImporter` changed); its bundle builds (`Scripts/build-app.sh
all`). No debug-script command, fixture or script opens a second catalog
or runs a command in process on the app's library; sequential scripted
launches on one root (A1 to A3) work, since the lock goes with the process.

**After the review fixes** (C1 to C3, DQ1, F3, F4):

| Check | Result |
|---|---|
| `swift test --filter "LibraryLockFailOpenTests\|LocalizationTests\|BrandingTests\|HelpBookTests\|InAppHelpTests"` | 71 tests in 5 suites pass |
| `swift test` | 2130 tests in 271 suites pass, 1 known issue (#346, pre-existing) |
| `DEVELOPER_DIR=/Applications/Xcode_26.3.app/Contents/Developer swift build --build-tests --scratch-path .build-xcode26.3` | Build complete, no errors or warnings in the changed files |
| `Scripts/build-app.sh` | built; the bundle's `en.lproj/Localizable.strings` has the two new in-use messages (keys and values) |

**For a person** (an alert can't be checked by script without activating
the app; the design review's M1, M3 to M5): start the test copy without
`--debug-script` while another copy has the same `--library-root` open; an
alert titled "Can't Open the Library" with the DQ1 in-use text and the other
copy's process ID, and one Quit button, should appear; Quit ends the app
with nothing opened. Likewise a read-only `Library` folder (can't-mark text,
"~/…" folder and "Permission denied") and a `v999` catalog (newer text).

## Open questions

None.

DQ1 (the alert's wording), as asked: title "Can't Open the Library", one
"Quit" button; in use "The library is in use by another process (process ID
‹pid›), such as another copy of ‹app› or a change from the command line. Quit
it, then open ‹app› again." (and without the ID); can't lock "‹app› can't lock
the library in ‹folder› (‹system reason›). …"; newer "This library was changed
by a newer version of ‹app›. Open it with that version."

**Ruled** by apple-ui-designer, `review.md` (DQ1, 2026-12-14): title, button
and default alert style kept; the four messages replaced with the designer's
text, format arguments in the same order:
- in use, ID known: "Another copy of ‹app› or a command-line tool is using
  this library (process ID ‹pid›). Quit it or wait for it to finish, then open
  ‹app› again."
- in use, ID unknown: "Another copy of ‹app› or a command-line tool is using
  this library. Quit it or wait for it to finish, then open ‹app› again."
- can't lock: "‹app› can't open the library in ‹folder› because it can't mark
  the library as in use (‹reason›). Check that you can change files in that
  folder, then open ‹app› again."
- newer catalog: "This library was updated by a newer version of ‹app›, so
  this version can't open it. Update ‹app›, then open it again. Your library
  wasn't changed."

## Review findings

First pass: `code-review.md` and `review.md` (commit `84fd6cc`). All fixed in
one commit after it.

| # | From | Finding | Fix |
|---|---|---|---|
| C1 | code review, Should fix | The can't-lock alert put `NSError(...).localizedDescription` in parentheses, a whole sentence ("The operation couldn’t be completed. Permission denied"). | `localizedFailureReason ?? strerror(code)`: "Permission denied" (`AppLauncher.message(for:locations:)`). |
| C2 | code review, Nit | `launchRefusedWhenLockUnavailable` assumes a non-root user. | `.enabled(if: getuid() != 0)` with a comment. |
| C3 | code review, Nit | The busy-test helper's comment said its semaphores never block a task (they block a cooperative-pool thread briefly); a holder whose write failed early would hang the test. | Comment corrected; the holder signals `done` from a `defer`; both waits are bounded (10 s) and a holder that never takes the lock returns `HolderDidNotTakeTheLock`, failing the test. |
| F1, F2 | design review, Should fix | Wording ("process", "lock"; "open it with that version"). | DQ1 text above in the String Catalog (old four keys removed, new four added) and `AppLauncher.message(for:locations:)`. |
| F3 | design review, Minor | `message(for:)` mapped every `.incompatibleCatalog` to the newer-version text. | Matches `.incompatibleCatalog(.newer)` explicitly; `.older` (which a launch never gives, since `Catalog.open` migrates) is an `assertionFailure` that falls back to the English description. |
| F4 | design review, Minor | `docs/USER_GUIDE.md` Data locations must use the alert's terms. | Reworded: "another copy of the app or a command-line tool", "wait for it to finish", "mark the library as in use", "update the app". |
| Optional | design review | Abbreviate the folder path with a tilde. | Done (`abbreviatingWithTildeInPath`, one line). |

Second round: `qa.md` (commit `96cb915`).

| # | From | Finding | Cause | Fix |
|---|---|---|---|---|
| Q1 | QA, Must fix | `busyTimeoutWaitsOutAnotherWriter` failed in 2 of 3 full `swift test` runs with `HolderDidNotTakeTheLock` (and took 14 s when it passed). | The holder was a block on `DispatchQueue.global()`, a concurrent queue whose worker pool is shared by the whole test process and capped. In a full parallel run other tests' blocking work (synchronous GRDB writes, semaphores, renders) occupies its workers, so the holder's block waited in the queue past the 10 s bound. Shown in isolation: with 200 blocking blocks queued on `global()`, a newly queued block started after 5.9 s and a new `Thread` after 1 ms (scratch program, 14-core M4 Pro). Blocking a cooperative thread on the semaphore was not the cause but was also removed. | Holder and writer each on a dedicated `Thread`; GRDB's synchronous `write` runs on the calling thread (`dispatch_sync` on its serial queue), so neither depends on a shared pool. The test awaits a `CheckedContinuation`. Bounds 30 s; a holder that failed is reported, not passed uncontended. Still fails without the busy timeout (above). |
| Q2 | QA, Should fix | `photocli` reads failed with "SQLite error 14: unable to open database file - while executing PRAGMA synchronous = NORMAL" on a catalog with only `catalog.sqlite`. | Not the pragma: a read-only SQLite connection can't create the `-wal` of a WAL database, and every statement fails without it. Checked with `sqlite3 -readonly` (3.54, the system's): no `-wal` fails with error 14 whatever the statement, an empty `-wal` reads (SQLite creates the `-shm`); in a read-only folder it reads only when both `-wal` and `-shm` exist. The pragma is simply GRDB's first statement. macOS's SQLite keeps the `-wal` when the last connection closes (persistent WAL), which is why the app and `photocli` writes leave one and the case needs a copy of the catalog file alone. | `Catalog.openForReading` creates an empty `-wal` (with the catalog's permissions, `O_CREAT \| O_EXCL`) when there is none and the file's SQLite header says WAL mode (bytes 18 and 19), then opens read-only. A file that isn't a WAL database gets nothing beside it: the first version created the `-wal` for any file, and my first full run caught it (`RenderOutputProtectionTests.unreadableStandardLibraryIsNotRead`, #222's guarantee that a damaged standard catalog is left alone). A zero-length `-wal` holds no transactions: it is the state SQLite itself creates and leaves, and the catalog file is not written. In a folder that can't be written (and lacks a file), the open throws `Catalog.UnwritableFolder`, which `photocli` reports with code `failed`: "The catalog in ‹folder› can't be read: SQLite has to create its -wal and -shm files beside it, and the folder can't be written (Permission denied). Make the folder writable, or copy the library to a disk you can write to." If the `-wal` vanishes between its creation and the open (the last writer closing), it tries once more. Not `immutable=1`. Doc comment corrected. |

Third pass: `code-review.md` ("Third pass").

| # | From | Finding | Fix |
|---|---|---|---|
| C4 | code review, Nit | With `catalog.sqlite` a symlink, SQLite keeps the `-wal` and `-shm` beside the link's target (checked with `sqlite3`: both appeared beside the target, none beside the link), but `openForReading` made the `-wal` beside the link, so the read failed with the raw error 14 and left a stray empty `-wal`. | The header check, the `-wal` and the unwritable-folder check use `url.resolvingSymlinksInPath()`. Test `readCommandReadsSymlinkedCatalogWithoutWAL` (failed before: exit 1, no `-wal` beside the target, one beside the link). |

After C4: `swift test --filter "LibraryLockFailOpenTests|RenderOutputProtectionTests"` 23 of 23 pass; full `swift test` 2133 tests in 271 suites pass, 1 known issue (#346); `DEVELOPER_DIR=/Applications/Xcode_26.3.app/Contents/Developer swift build --build-tests --scratch-path .build-xcode26.3` Build complete, no errors or warnings in the changed files.

**What a read touches in the library folder** (owner's sign-off): never
`catalog.sqlite` itself, nor the file it links to (sha-256 and modification time unchanged, check
Q2-C below). If `catalog.sqlite-wal` is missing, the read creates it empty (beside the
file a symlinked `catalog.sqlite` points to, where SQLite looks for it)
(0 bytes, the catalog's permissions); SQLite then creates
`catalog.sqlite-shm` (32 KB, the WAL index) if it is missing, and every read
writes the `-shm`, as before (#222). Both files stay after the read. On
`develop` the same read went through a writer, which created both files
too and could migrate.

**Runs after the QA fixes** (`51355d1`). The Mac was shared with other
agents' builds throughout (load average 12 to 20 on 14 cores), the condition
Q1 failed under.

| Check | Result |
|---|---|
| `swift test --filter LibraryLockFailOpenTests` | 13 of 13 pass |
| Busy test with `busyMode` set back to `.immediateError` (temporary, not committed) | fails: `SQLite error 5: database is locked - while executing BEGIN IMMEDIATE TRANSACTION` |
| Full `swift test`, run 1 (at `8de5c3b`, before the header check) | 1 failure: `RenderOutputProtectionTests.unreadableStandardLibraryIsNotRead` (stray `-wal` beside a damaged catalog), fixed in `51355d1`; busy test passed (5.9 s) |
| Full `swift test` at `51355d1`, run 1 | 2132 tests pass, 1 known issue (#346); busy test 5.8 s |
| run 2 | pass; busy test 6.0 s |
| run 3 | pass; busy test 5.8 s |
| run 4 | pass; busy test 5.7 s |
| run 5 | busy test passed (6.3 s); the test process then died with signal 11 in `VideoExportTests.aTrimIsExactToTheFrame`, inside `SyntheticVideo.write` → `CVPixelBufferPoolCreatePixelBuffer` (crash report `swiftpm-testing-helper-2026-12-14-084324.ips`). Not this branch's code; the pre-push hook retries a run once on signal 11 (#77). Proposed as an issue in the report |
| `DEVELOPER_DIR=/Applications/Xcode_26.3.app/Contents/Developer swift build --build-tests --scratch-path .build-xcode26.3` | Build complete; only the 2 pre-existing test warnings |
| `Scripts/build-app.sh all` | both bundles built |
| Q2-C, CLI: a library with only `catalog.sqlite` | `query projects`, `develop --dry-run`, `mask list` exit 0; catalog sha-256 and mtime unchanged; afterwards `catalog.sqlite-wal` 0 bytes and `catalog.sqlite-shm` 32 KB |
| Q2-C, CLI: the same in a `chmod 555` folder | exit 1, code `failed`, the `UnwritableFolder` message with "Permission denied" |

The busy test takes about 6 s in a full run, as every test that builds a
library with `CommandTests.withLibrary` does there (6.3 to 7.8 s for its
neighbours in the same run): it is the import under load, not the wait.
Alone it takes 0.6 s for the whole suite.

Determinism (structural, Q1): the holder and the writer are kernel threads
of their own, so neither waits for a worker of a shared pool; GRDB's
synchronous writes run on those threads; the semaphore orders the writer
after the holder holds the lock, so the only timing is the 0.5 s hold
against the 5 s busy timeout, and a writer delayed past the hold still
succeeds (uncontended); the holder failing is reported, not passed. Plus
5 of 5 full runs under load with the busy test passing (the fifth ended by an
unrelated crash after it passed).

Tests that fail without the fix: `readCommandReadsCatalogWithoutWAL` (exit
1, "SQLite error 14 … PRAGMA synchronous = NORMAL", no `-wal`) and
`readCommandInReadOnlyFolderWithoutWAL` (the raw SQLite error instead of the
folder message), both run against the branch before this change.

The design review's M2 (a unit test of the ID-unknown message) is not
added: `AppLauncher` is in the `PhotoApp` executable, which the test target
can't import; the string is covered by `LocalizationTests` (catalog entry
exists) and is the ID-known sentence without its parenthesis.

## README

No change to requirements, build commands or layout.

## For Ship

`docs/SCOPE.md` (product manager): the `photocli` entry names #234 as an
open follow-up (read commands open the catalog as a writer); it is fixed
here. The library-lock behaviour changes: the app refuses a library another
process holds, a read-only one and a newer one; read commands open
read-only and refuse a catalog too old or too new (`incompatibleCatalog`).

## Not filed

- `photobench` opens catalogs with `Catalog.open` and takes no lock. It is a
  development tool run on scratch libraries; it now refuses a newer catalog
  like everything else.
