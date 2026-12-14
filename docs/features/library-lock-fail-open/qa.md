# Library lock fails open: QA

Owner: qa-tester. Date: 2026-12-14. Step 4 of `docs/WORKFLOW.md`.
Tested: `bug/library-lock-fail-open` at e934c96, on a Mac16,8, macOS 27.2.1 (26B131), Xcode at `/Applications/Xcode.app` (the bundle's executable records SDK 27.2, `vtool -show-build`).

## Verdict

Does not pass yet: two findings go back to the engineer. Q1 (Must fix): the full `swift test` fails on the new `busyTimeoutWaitsOutAnotherWriter` in 2 of 3 runs here, so the pre-push gate would stop a push. Q2 (Should fix): a `photocli` read command now fails with "SQLite error 14" on a catalog that has no `-wal` file, where it worked on `develop`. Everything else in the Bug section and the issue's Expected list passes by test or by script, except the alert itself, which only a person can see (P1 to P3).

## Acceptance criteria

The bug has no PRD; its criteria are the **Bug** section of `status.md` (defects 1 to 4) and the **Expected** list of issue #392 (which closes #234). Unfixed behavior is `047982f` (`develop`), built in a scratch tree outside the checkout.

| AC | How | Evidence | Result |
|---|---|---|---|
| 1a. A lock held by another process: the app refuses, naming the holder's process ID, and quits without opening the catalog (no read-only mode, no Retry) | Test | `Library lock and catalog versions` / `launchRefusedWhileLocked` (refusal `.locked(processID:)`, exit status 75, no catalog file created, the app's own lock then blocks a CLI write) | Pass |
| 1a, on the bundle | Script | A1 (python holder, exit 75 after 3 s, stderr names the holder's PID, catalog sha-256 unchanged); A3 (two copies on one root, second exit 75 naming the first's PID, first exit 0). Unfixed: U1 (exit 0, items printed) | Pass |
| 1a, the alert (title "Can't Open the Library", DQ1 text with the PID, one Quit button, Return quits) | Person | P1 (design M1, M5) | Open |
| 1b. The lock file can't be opened (read-only folder): refuse and quit, not open unlocked | Test | `launchRefusedWhenLockUnavailable` (`.lockUnavailable(errno: EACCES)`, exit status 73, no catalog created) | Pass |
| 1b, on the bundle | Script | A4 (`chmod 555 Library`: exit 73, "Permission denied, errno 13", catalog sha-256 unchanged) | Pass |
| 1b, the alert's text (folder shown with `~`, short reason, fits) | Person | P2 (design M3, M5) | Open |
| 1c. Lock free: the app opens normally; an older catalog is migrated as before | Test | `launchRefusedWhileLocked` (opens once the lock is released), `launchMigratesOlderCatalog` | Pass |
| 1c, on the bundle | Script | A2 (lock free: exit 0, items printed), A6 (older catalog `v1..v17`: exit 0, migrated to `v18`) | Pass |
| 1d. The standalone importer is unaffected | Script | A7 (importer copy, `wait 2; quit`, with a library's lock held by another process: exit 0). `grep` finds no `Catalog`, `LibraryLock`, `LibraryLocations` or `library-root` in `Sources/PhotoImporter` | Pass |
| 2. `photocli` read commands (`query`, `mask list`, `render`, `develop`/`mask --dry-run`) open read-only, migrate nothing, take no lock | Test | `readCommandDoesNotMigrate` (older catalog, lock held: `incompatibleCatalog`, not migrated), `readCommandsWorkUnderTheLock` | Pass |
| 2, on the CLI | Script | C1 (matrix, current catalog, lock free and held: all five read commands exit 0, migrations unchanged); C2 (sha-256 of `catalog.sqlite` and its `-wal` unchanged by every read and every `--dry-run`, including `mask set` and `mask remove --dry-run` on a real mask). Unfixed: U2 (`query projects` on an older catalog migrated it to `v18`) | Pass for a catalog that has its `-wal` file; see Q2 |
| 2, write commands refuse under the lock and still work without it | Script | C1 (`rate`, `develop`: `libraryLocked` while held, exit 0 when free) | Pass |
| 3. A write that meets another connection's write waits (busy timeout) | Test | `busyTimeoutWaitsOutAnotherWriter`: passes in the suite alone (6 of 6 runs, 0.6 s for all 11 tests). Fails in the full `swift test` in 2 of 3 runs with `HolderDidNotTakeTheLock` (Q1). On `develop` the same test body fails with `SQLite error 5: database is locked - while executing BEGIN IMMEDIATE TRANSACTION` (U3), so it does test the behavior | Fail (Q1: the test, not the behavior) |
| 4a. A catalog with migrations this build doesn't know is refused before anything is written: app (alert and quit) | Test | `launchRefusedForNewerCatalog` (exit status 65, exact standard-error line, migrations unchanged, lock given back), `writerOpenRefusesNewerCatalog` | Pass |
| 4a, on the bundle | Script | A5 (`v999` added: exit 65, "migrations v999 are unknown to this one", migrations `v1..v18 v999` unchanged, lock free afterwards); unfixed: U1b (exit 0, opened). The refusal alert's text: P3 (design M4, M5) | Pass (alert Open, P3) |
| 4b. Same for `photocli`: a `CommandError`, read or write | Test | `commandsRefuseNewerCatalog` (`query`, `rate`, `develop --dry-run`: `incompatibleCatalog`, rating unchanged), `readerOpenRefusesNewerCatalog` | Pass |
| 4b, on the CLI | Script | C1 (newer catalog: every read exits 1 `incompatibleCatalog`; `rate` and `develop` too when the lock is free), C3 (`render --version` on a newer and an older catalog). Unfixed: U4 (`rate` wrote to a `v999` catalog, exit 0) | Pass |
| 4c. A read-only open of a catalog too old for this build refuses the same way | Test | `readerOpenRefusesOlderCatalog` | Pass |
| 4c, on the CLI | Script | C1 (older catalog: every read exits 1 `incompatibleCatalog` "migrations v18 have not run", migrations unchanged `v1..v17`), C3 | Pass |
| Write commands on an older catalog still migrate it (as before) | Script | C1 (`rate`, `develop` on the older catalog, lock free: exit 0, `v18` applied) | Pass |
| Nothing else opens a catalog unlocked | Read | `grep` of `Catalog.open(` and `openForReading(`: only `LibraryOpening` (under the lock), `CommandEnvironment.openLibrary` (writer only after `lockLibrary`) and `photobench` (see Not filed) | Pass |
| Whole suite green | Test | `swift test` in full, three runs (below) | Fail (Q1) |
| `Scripts/build-app.sh all` | Script | Built both apps, exit 0; library executable's SDK 27.2 | Pass |

### Full runs

`swift test` at e934c96, 2130 tests in 271 suites, 1 known issue (#346, `RAWDecodeTests`):

| Run | Result |
|---|---|
| 1 (after a cold build) | Failed: `busyTimeoutWaitsOutAnotherWriter`, `HolderDidNotTakeTheLock`, test took 25.0 s |
| 2 | Passed (the same test took 13.96 s) |
| 3 | Failed: the same test, the same error, 16.7 s |

Other Claude sessions were building and testing in other worktrees on this Mac while I ran, so the machine was loaded; a test the pre-push hook depends on still has to hold up under that, and the hook retries a run only on signal 11.

## Findings

**Q1 (Must fix). `busyTimeoutWaitsOutAnotherWriter` fails in the full `swift test` run.**
Steps: from the worktree, `swift test` (the whole suite), on a Mac doing other work. Expected: pass, as it does alone. Actual: in 2 of 3 runs `LibraryLockFailOpenTests.swift:246` records `Optional(HolderDidNotTakeTheLock())`: `held.wait(timeout: .now() + 10)` in the helper (`write(_:whileHolding:versionID:)`, lines 261-265) timed out, i.e. the holder block queued on `DispatchQueue.global()` had not started its write within 10 s. In the run that passed, the test still took 14 s (it takes milliseconds alone), so the test is starved of threads under the full suite. Probable cause, not proven: the async test body blocks a cooperative-pool thread on `held.wait` while the holder needs a Dispatch worker thread, and a full run keeps both pools busy. The failure comes from the second change to the helper (code review C3: a bounded wait that fails instead of hanging), so the bound turned a hang into a red run. A failing test in the full run blocks the push (`Scripts/hooks/pre-push` runs `swift test` twice). The behavior under test is fine: the test passes alone, and on `develop` the same body fails with `SQLite error 5` (U3).
Suggested fix, engineer's call: start the holder on a dedicated `Thread` (not the Dispatch pool) and wait for it without blocking a cooperative thread (a continuation, or an async wait), keep a generous bound, and run the full suite several times (not only the suite alone) before reporting Done.

**Q2 (Should fix). `photocli` read commands fail on a catalog with no `-wal` file.**
Steps: copy only `catalog.sqlite` of a scratch library into `<root>/Library/` (no `-wal`, no `-shm`: a library copied, restored from a backup, or closed by every connection), then `swift run photocli query projects --library-root <root>`. Expected: the catalog is read, as on `develop`. Actual: exit 1, `{"code":"failed","error":"Could not open the catalog: SQLite error 14: unable to open database file - while executing PRAGMA synchronous = NORMAL"}`; the same for `mask list` and `develop --dry-run`. On `develop` (U5) the same catalog is read and the `-wal` and `-shm` files are created, because `Catalog.open` is a `DatabasePool` writer. Cause: `Catalog.openForReading` opens a read-only `DatabaseQueue`, and a read-only SQLite connection can't create the missing `-wal` (GRDB's own comment in `Database.setUpWALMode` says its presence avoids error 14). The doc comment on `openForReading` ("SQLite may create the catalog's `-wal` and `-shm` files if they are absent") is therefore wrong for a read-only connection, and the code review's check covered only a read-only folder, not a writable one. Every read command now goes through it, so a state that was harmless is an obscure failure. It is not common (the app and `photocli` writes leave a `-wal` behind), which is why it is Should fix and not Must. With an empty `-wal` file present the read works and refuses older and newer catalogs correctly (C1 used `touch catalog.sqlite-wal`).
Suggested fix, engineer's call: when `-wal` is absent, create an empty one (not a catalog write) before the read-only open, or fall back to a writer open under the lock; either way add a test of a read command on a catalog with only `catalog.sqlite`. Say in the doc comment what really happens.

## Scripts

Scratch space: `$S` = `/private/tmp/claude-501/s/284674967493/scratchpad`, `Q=$S/qa`. The bundle copy is `Scripts/build-app.sh all`'s `build/Gus.app` with the identifier `me.sesser.gus.debugtest` (`plutil -replace CFBundleIdentifier …`, `codesign --force --deep --sign - …`), the importer's `…importer.debugtest`. Library: `photobench generate --output $Q/src --jpeg 4` then `photobench import --library-root $Q/lib --source $Q/src` (204 photos). Every launch below carries `--library-root`, and the importer (which has none) opens no catalog. No `open`, nothing activated. Catalogs are read through copies of their files so reading doesn't touch them.

Helpers, verbatim.

`$Q/hold-lock.py`, an independent process that holds the library lock:
```
import fcntl, os, sys, time
path, secs = sys.argv[1], float(sys.argv[2])
f = open(path, "a+")
fcntl.flock(f, fcntl.LOCK_EX | fcntl.LOCK_NB)
f.seek(0); f.truncate(); f.write(f"{os.getpid()}\n"); f.flush()
print(os.getpid(), flush=True)
time.sleep(secs)
```
`$Q/mig.sh <library root>`, the migration list from a copy of the catalog's files:
```
#!/bin/zsh
t=$(mktemp -d)
cp "$1"/Library/catalog.sqlite* "$t"/
sqlite3 "$t/catalog.sqlite" "select group_concat(identifier, ' ') from grdb_migrations"
rm -rf "$t"
```
Variants of the library: `lib-a1`, `lib-a3` (copies of `lib`), `lib-old` (`drop table remotePublication; drop table remotePublishSettings; delete from grdb_migrations where identifier='v18'`), `lib-new` (`insert into grdb_migrations(identifier) values('v999')`), `lib-ro`.

**A1, lock held by another process** (`APP=$Q/Gus.app/Contents/MacOS/Gus`):
```
python3 $Q/hold-lock.py $Q/lib-a1/Library/library.lock 30 > $Q/holder.pid &
$APP --library-root $Q/lib-a1 --debug-script "wait 2; print items; quit"
```
Showed: exit 75 after 3 s; stderr `Refusing to open the library at …/lib-a1/Library: it is open in another process (process 7885). Nothing was opened; quitting.` (7885 was the holder's PID); no output on standard out; `shasum -a 256` of `catalog.sqlite` identical before and after; the migrations unchanged; only `library.lock` (made by the holder) added.

**A2, lock free** (holder gone, same root): same launch. Showed: exit 0, `debug-script: items IMG_00001:0 …`, migrations `v1..v18`.

**A3, two copies on one root:**
```
$APP --library-root $Q/lib-a3 --debug-script "wait 10; print items; quit" &
sleep 4
pgrep -n -x Gus
$APP --library-root $Q/lib-a3 --debug-script "print items; quit"
```
Showed: `pgrep` gave 8032; the second copy exited 75 after 2 s with `… it is open in another process (process 8032) …` and printed no items; the first copy exited 0 and printed its items.

**A4, read-only library folder** (no lock file):
```
chmod 555 $Q/lib-ro/Library
$APP --library-root $Q/lib-ro --debug-script "wait 2; print items; quit"
chmod 755 $Q/lib-ro/Library
```
Showed: exit 73; `… its lock file could not be opened (Permission denied, errno 13). Nothing was opened; quitting.`; `catalog.sqlite` sha-256 unchanged, no lock file or other file made.

**A5, newer catalog** (`lib-new`):
```
$APP --library-root $Q/lib-new --debug-script "wait 2; print items; quit"
```
Showed: exit 65; `… a newer version of the app changed its catalog (migrations v999 are unknown to this one). Nothing was opened; quitting.`; `./mig.sh` before and after: `v1 … v18 v999`; the lock was free afterwards (`hold-lock.py` took it at once). The file's bytes did change, which is not a catalog change: see Not filed.

**A6, older catalog** (`lib-old`, `v18` missing): same launch. Showed: exit 0, items printed, migrations after `v1 … v18` (the app migrates an older catalog, as before).

**A7, importer unaffected:**
```
python3 $Q/hold-lock.py $Q/lib-a1/Library/library.lock 12 &
"$Q/Gus Importer.app/Contents/MacOS/Gus Importer" --debug-script "wait 2; quit"
```
Showed: exit 0, no standard error. (An earlier run with `print items` printed `debug-script: unknown command print`: the importer has its own script commands.)

**C1, `photocli` against current, older and newer catalogs, lock free and held** (`$Q/cli-matrix.zsh`, run as `Q=$Q REPO=<worktree> ./cli-matrix.zsh`). It copies the seed library (`cl-cur`, a current catalog with an empty `-wal`) for every case, makes the older (`v18` removed as above) or newer (`v999`) variant, holds the lock with `hold-lock.py` for the "held" rows, runs `swift run -q photocli <command> --library-root $Q/m`, and prints the exit status, the `code` of an error and whether the migration list changed:
```
#!/bin/zsh
Q=${Q:?set Q}; REPO=${REPO:?set REPO}; cd $REPO
ID=1
mk() { # kind
  rm -rf $Q/m; mkdir -p $Q/m/Library $Q/m/Previews; cp $Q/cl-cur/Library/catalog.sqlite $Q/m/Library/
  case $1 in
    old) sqlite3 $Q/m/Library/catalog.sqlite "drop table remotePublication; drop table remotePublishSettings; delete from grdb_migrations where identifier='v18';" ;;
    new) sqlite3 $Q/m/Library/catalog.sqlite "insert into grdb_migrations(identifier) values('v999');" ;;
  esac
  rm -f $Q/m/Library/catalog.sqlite-wal $Q/m/Library/catalog.sqlite-shm; touch $Q/m/Library/catalog.sqlite-wal
}
run() { # kind lock command...
  local kind=$1 lock=$2; shift 2
  mk $kind
  local holder=""
  if [[ $lock == held ]]; then python3 $Q/hold-lock.py $Q/m/Library/library.lock 20 > $Q/m.pid & holder=$!; sleep 0.7; fi
  local before=$($Q/mig.sh $Q/m)
  local out; out=$(swift run -q photocli "$@" --library-root $Q/m 2>&1 >/dev/null); local ec=$?
  [[ $ec == 0 ]] && out=ok
  local after=$($Q/mig.sh $Q/m)
  [[ -n $holder ]] && { kill $holder 2>/dev/null; wait $holder 2>/dev/null; }
  local code=$(print -r -- $out | python3 -c 'import sys,json
try: print(json.loads(sys.stdin.read().strip().splitlines()[-1])["code"])
except Exception: print("-")')
  printf '%-4s %-5s %-34s exit=%s code=%-20s migrations %s\n' $kind $lock "${*[1,3]}" $ec ${code:-ok} $([[ $before == $after ]] && echo unchanged || echo "CHANGED")
}
for kind in cur old new; do
  for lock in free held; do
    run $kind $lock query projects
    run $kind $lock query images
    run $kind $lock mask list --version $ID
    run $kind $lock develop --version $ID --set exposure.ev=1 --dry-run
    run $kind $lock mask add --version $ID --shape linear --dry-run
    run $kind $lock rate --version $ID --rating 5
    run $kind $lock develop --version $ID --set exposure.ev=1
  done
done
```
(The version in the repository scratch file also prints the rating before and after; it is the same run.) Showed, 42 cases:

| Catalog | Lock | `query projects`, `query images`, `mask list`, `develop --dry-run`, `mask add --dry-run` | `rate`, `develop` (writes) |
|---|---|---|---|
| current | free | exit 0, unchanged | exit 0 (rating 3 to 5) |
| current | held | exit 0, unchanged (reads need no lock) | exit 1 `libraryLocked`, nothing written |
| older (`v18` missing) | free | exit 1 `incompatibleCatalog` ("v18 have not run"), migrations unchanged | exit 0, migrated to `v18` (as before) |
| older | held | exit 1 `incompatibleCatalog`, unchanged | exit 1 `libraryLocked`, unchanged |
| newer (`v999`) | free | exit 1 `incompatibleCatalog` ("v999 are unknown"), unchanged | exit 1 `incompatibleCatalog`, rating unchanged |
| newer | held | exit 1 `incompatibleCatalog`, unchanged | exit 1 `libraryLocked` (the lock is checked first), unchanged |

**C2, reads and `--dry-run` write nothing** (`$Q/cli-hash.zsh`): copies the seed library, then after each command prints the first 12 hex digits of the sha-256 of `catalog.sqlite` and of `catalog.sqlite-wal`:
```
#!/bin/zsh
Q=${Q:?}; REPO=${REPO:?}; cd $REPO
rm -rf $Q/h; mkdir -p $Q/h/Library $Q/h/Previews; cp $Q/cl-cur/Library/catalog.sqlite* $Q/h/Library/
sum() { shasum -a 256 $Q/h/Library/catalog.sqlite $Q/h/Library/catalog.sqlite-wal | awk '{print substr($1,1,12)}' | tr '\n' ' '; }
echo "start:                        $(sum)"
for c in "query projects" "query images" "mask list --version 1" "develop --version 1 --set exposure.ev=1 --dry-run" "mask add --version 1 --shape linear --dry-run" "mask set --version 1 --mask nonexistent --set amount=5 --dry-run" "mask remove --version 1 --mask nonexistent --dry-run"; do
  swift run -q photocli ${=c} --library-root $Q/h >/dev/null 2>&1; ec=$?
  printf '%-62s exit=%s  %s\n' "$c" $ec "$(sum)"
done
```
Showed: the pair `054f7ebca06c e3b0c44298fc` (an empty `-wal`) after every command. The last two exit 2 because the mask doesn't exist, so I then ran `photocli mask add --version 1 --shape linear` for real, took the new mask's id, and ran `mask set --version 1 --mask <id> --set amount=0.5 --dry-run` and `mask remove --version 1 --mask <id> --dry-run`: both exit 0 with `"dryRun" : true`, `"changed" : true`, and the digests stayed `2f3cc54ec228 e3b0c44298fc`.

**C3, `render` on bad catalogs:** `swift run -q photocli render --version 1 --out $Q/r.png --library-root $Q/cl-new` (and `cl-old`). Showed: `incompatibleCatalog` ("v999 are unknown", "v18 have not run"), no file written, migrations unchanged.

**Unfixed behavior on `develop` (`git archive 047982f` into `$S/develop-047982f`, `Scripts/build-app.sh`, `swift build --product photocli`):**
- U1: `$Q/dev-app/Gus.app` (that bundle, identifier `…debugtest`) with `hold-lock.py` holding `lib-dev`'s lock, `--library-root $Q/lib-dev --debug-script "wait 2; print items; quit"`: exit 0 after 7 s and the items printed (the locked library was opened).
- U1b: the same bundle on a `v999` catalog: exit 0, items printed.
- U2: `.build/debug/photocli query projects --library-root $Q/cl-dev` on a catalog without `v18`: exit 0, migrations after `v1 … v18` (migrated by a read).
- U3: the busy test body (lines 233 to 290 of `LibraryLockFailOpenTests.swift`, copied as `Tests/PhotoCoreTests/BusyProbe.swift` in the scratch tree only), `swift test --filter BusyProbe`: fails with `SQLite error 5: database is locked - while executing BEGIN IMMEDIATE TRANSACTION` after 0.56 s.
- U4: `photocli rate --version 1 --rating 4 --library-root $Q/cl-dev2` on a `v999` catalog: exit 0, wrote the rating.
- U5: `photocli query projects` on a catalog with no `-wal`: exit 0 and `-wal` and `-shm` created. The branch gives the error of Q2 on a copy of the same file.

**Owner's library:** `find ~/Library/Application Support/Gus -newer <start marker>` is empty after all runs and its newest file's modification time (19:33:46 on 2026-12-13) is the one I recorded at the start; no instance of the copies was left running (`ps` for `scratchpad/qa` and `scratchpad/develop`). The preferences of the copies went to `me.sesser.gus.debugtest`, which existed before.

## For a person

Only the alert can't be shown without activating the app, so nothing else is left for eyes. Three launches, each of which shows one alert. They cover the designer's M1, M3, M4 and M5 (M2 was closed by the designer). Run in zsh, one block at a time. The first block builds the bundle and makes three scratch libraries; none of it touches your own library, and every launch names `--library-root`.

Setup:
```
cd /Users/randy/Projects/Gus/.claude/worktrees/agent-a71763d8ae091da48
Scripts/build-app.sh
rm -rf ~/gus-lock-qa
mkdir -p ~/gus-lock-qa
cp -R build/Gus.app ~/gus-lock-qa/Gus.app
plutil -replace CFBundleIdentifier -string me.sesser.gus.locktest ~/gus-lock-qa/Gus.app/Contents/Info.plist
codesign --force --deep --sign - ~/gus-lock-qa/Gus.app
swift run -c release photobench generate --output ~/gus-lock-qa/media --jpeg 6 --dng 0 --heic 0
swift run -c release photobench import --library-root ~/gus-lock-qa/library --source ~/gus-lock-qa/media
swift run -c release photobench import --library-root ~/gus-lock-qa/library-ro --source ~/gus-lock-qa/media
swift run -c release photobench import --library-root ~/gus-lock-qa/library-new --source ~/gus-lock-qa/media
```

**P1 (M1, M5): a library in use.** Start one copy, then a second on the same root:
```
open -n ~/gus-lock-qa/Gus.app --args --library-root ~/gus-lock-qa/library
sleep 6
pgrep -n -f "gus-lock-qa/Gus.app/Contents/MacOS/Gus"
~/gus-lock-qa/Gus.app/Contents/MacOS/Gus --library-root ~/gus-lock-qa/library
echo "exit status $?"
```
Look for: the first copy's window opens. The second command shows an alert titled "Can't Open the Library" (one line) with one button, Quit, and the text "Another copy of Gus or a command-line tool is using this library (process ID N). Quit it or wait for it to finish, then open Gus again.", where N is the number `pgrep` printed. The text wraps over a few lines and isn't cut off. Return presses Quit; the terminal then prints a "Refusing to open the library … (process N)" line and `exit status 75`. No second window opens, and the first copy is unaffected and still usable. Quit the first copy (Cmd-Q) afterwards.

**P2 (M3, M5): a folder that can't be written.**
```
rm -f ~/gus-lock-qa/library-ro/Library/library.lock
chmod 555 ~/gus-lock-qa/library-ro/Library
~/gus-lock-qa/Gus.app/Contents/MacOS/Gus --library-root ~/gus-lock-qa/library-ro
echo "exit status $?"
chmod 755 ~/gus-lock-qa/library-ro/Library
```
Look for: the same title and Quit button, and the text "Gus can't open the library in ~/gus-lock-qa/library-ro/Library because it can't mark the library as in use (Permission denied). Check that you can change files in that folder, then open Gus again." (the folder written with `~`, the reason a short phrase and not a long sentence). It fits without being cut off. After Quit: `exit status 73`.

**P3 (M4, M5): a library a newer version changed.**
```
sqlite3 ~/gus-lock-qa/library-new/Library/catalog.sqlite "insert into grdb_migrations(identifier) values('v999')"
~/gus-lock-qa/Gus.app/Contents/MacOS/Gus --library-root ~/gus-lock-qa/library-new
echo "exit status $?"
sqlite3 ~/gus-lock-qa/library-new/Library/catalog.sqlite "select group_concat(identifier, ' ') from grdb_migrations"
```
Look for: the same title and Quit button, and the text "This library was updated by a newer version of Gus, so this version can't open it. Update Gus, then open it again. Your library wasn't changed." After Quit: `exit status 65`, and the last command prints `v1 v2 … v18 v999` (no new migration).

Clean up when done:
```
rm -rf ~/gus-lock-qa
```

## Open question for the owner

A scripted launch (`--debug-script`, `--benchmark-scroll`) that is refused shows no alert: it writes the reason to standard error and exits 75, 73 or 65. The engineer extended the 2026-11-07 ruling for the launch guard (an alert would keep a script from ending) to these refusals; the code reviewer raised it as Q1 of `code-review.md`. Not resolved here: confirm or change it at sign-off.

## Not filed

- A refused launch can still change the catalog file's bytes without changing its content. GRDB's `setUpWALMode` runs `CREATE TABLE grdb_issue_102; DROP TABLE grdb_issue_102` on every writer open when the `-wal` file is absent or empty (`.build/checkouts/GRDB.swift/GRDB/Core/Database.swift:553`). On A5 the file grew by one page, the schema version went up by 2, and the `.dump` and the migration list were identical. This is the same on any launch (and on `develop`); "nothing was changed" holds for the catalog's contents, which is what the alert and the guide mean.
- `photobench` opens catalogs with `Catalog.open` and no lock (already in `status.md` and `code-review.md`; a development tool on scratch libraries).
- `~/Library/Preferences/me.sesser.gus.locktest.plist` is left by the engineer's own scratch copy; harmless and not mine to remove.
- The importer has no `--library-root` option (it opens no library), so A7 passes none; it ran as `me.sesser.gus.importer.debugtest`.

## Follow-up

(Empty. Reruns after Q1 and Q2 are fixed, and the owner's sign-off, go here.)
