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
- **Busy test.** One catalog takes the write lock on a dispatch queue,
  signals a semaphore and keeps the lock 0.5 s; the other writes after the
  signal. With the fix the write waits (timeout 10x the hold), so it passes
  whatever the scheduling. The 0.5 s is how long the lock is held, not a
  wait for an event. Without the fix it fails unless the writer is delayed
  more than 0.5 s after the signal.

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

**For a person** (an alert can't be checked by script without activating
the app): start the test copy without `--debug-script` while another copy has
the same `--library-root` open; an alert titled "Can't Open the Library"
with the in-use message and the other copy's process ID, and one Quit
button, should appear; Quit ends the app with nothing opened.

## Open questions

- **DQ1 (designer): the alert's wording.** Title "Can't Open the Library"
  (the existing key), one button "Quit" (existing key). Messages:
  - in use, ID known: "The library is in use by another process (process ID
    ‹pid›), such as another copy of ‹app› or a change from the command line.
    Quit it, then open ‹app› again."
  - in use, ID unknown: the same without "(process ID ‹pid›)".
  - can't lock: "‹app› can't lock the library in ‹folder› (‹system reason›).
    Check that you can change files in that folder, then open ‹app› again."
  - newer catalog: "This library was changed by a newer version of ‹app›.
    Open it with that version."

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
