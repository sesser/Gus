# Library lock fails open: QA

Owner: qa-tester. Date: 2026-12-14. Step 4 of `docs/WORKFLOW.md`.
Tested: `bug/library-lock-fail-open` at e934c96 (first pass) and at cf3fae4 (rerun, see **Follow-up**), on a Mac16,8, macOS 27.2.1 (26B131), Xcode at `/Applications/Xcode.app` (the bundle's executable records SDK 27.2, `vtool -show-build`).

## Verdict

Passes at cf3fae4, with only the alert's look left for the owner (P1 to P3). First pass (e934c96): two findings went back to the engineer. Q1 (Must fix): the full `swift test` failed on `busyTimeoutWaitsOutAnotherWriter` in 2 of 3 runs. Q2 (Should fix): a `photocli` read failed with "SQLite error 14" on a catalog with no `-wal` file. Rerun (cf3fae4): both are Fixed (six full runs on a loaded Mac, all green; Q2 by script on six kinds of catalog folder), the `photocli` matrix and the bundle's refusals are unchanged, and nothing else regressed. Still open: the alert's look (P1 to P3) and the owner's question about scripted launches (below).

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
| 2, on the CLI | Script | C1 (matrix, current catalog, lock free and held: all five read commands exit 0, migrations unchanged); C2 (sha-256 of `catalog.sqlite` and its `-wal` unchanged by every read and every `--dry-run`, including `mask set` and `mask remove --dry-run` on a real mask). Unfixed: U2 (`query projects` on an older catalog migrated it to `v18`) | Pass (a catalog with no `-wal`: Pass at cf3fae4, see Q2 and R2) |
| 2, write commands refuse under the lock and still work without it | Script | C1 (`rate`, `develop`: `libraryLocked` while held, exit 0 when free) | Pass |
| 3. A write that meets another connection's write waits (busy timeout) | Test | `busyTimeoutWaitsOutAnotherWriter`: passes in the suite alone (6 of 6 runs, 0.6 s for all 11 tests). At e934c96 it failed in the full `swift test` in 2 of 3 runs with `HolderDidNotTakeTheLock` (Q1; Fixed at cf3fae4). On `develop` the same test body fails with `SQLite error 5: database is locked - while executing BEGIN IMMEDIATE TRANSACTION` (U3), so it does test the behavior | Pass at cf3fae4 (six of six full runs, 5.5 s to 6.4 s; Q1 Fixed, see R1) |
| 4a. A catalog with migrations this build doesn't know is refused before anything is written: app (alert and quit) | Test | `launchRefusedForNewerCatalog` (exit status 65, exact standard-error line, migrations unchanged, lock given back), `writerOpenRefusesNewerCatalog` | Pass |
| 4a, on the bundle | Script | A5 (`v999` added: exit 65, "migrations v999 are unknown to this one", migrations `v1..v18 v999` unchanged, lock free afterwards); unfixed: U1b (exit 0, opened). The refusal alert's text: P3 (design M4, M5) | Pass (alert Open, P3) |
| 4b. Same for `photocli`: a `CommandError`, read or write | Test | `commandsRefuseNewerCatalog` (`query`, `rate`, `develop --dry-run`: `incompatibleCatalog`, rating unchanged), `readerOpenRefusesNewerCatalog` | Pass |
| 4b, on the CLI | Script | C1 (newer catalog: every read exits 1 `incompatibleCatalog`; `rate` and `develop` too when the lock is free), C3 (`render --version` on a newer and an older catalog). Unfixed: U4 (`rate` wrote to a `v999` catalog, exit 0) | Pass |
| 4c. A read-only open of a catalog too old for this build refuses the same way | Test | `readerOpenRefusesOlderCatalog` | Pass |
| 4c, on the CLI | Script | C1 (older catalog: every read exits 1 `incompatibleCatalog` "migrations v18 have not run", migrations unchanged `v1..v17`), C3 | Pass |
| Write commands on an older catalog still migrate it (as before) | Script | C1 (`rate`, `develop` on the older catalog, lock free: exit 0, `v18` applied) | Pass |
| Nothing else opens a catalog unlocked | Read | `grep` of `Catalog.open(` and `openForReading(`: only `LibraryOpening` (under the lock), `CommandEnvironment.openLibrary` (writer only after `lockLibrary`) and `photobench` (see Not filed) | Pass |
| Whole suite green | Test | `swift test` in full: three runs at e934c96 (below), six at cf3fae4 (R1) | Pass at cf3fae4 (Q1 Fixed) |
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

**Q1 (Must fix). `busyTimeoutWaitsOutAnotherWriter` fails in the full `swift test` run.** *Fixed at cf3fae4: six of six full runs green, R1.*
Steps: from the worktree, `swift test` (the whole suite), on a Mac doing other work. Expected: pass, as it does alone. Actual: in 2 of 3 runs `LibraryLockFailOpenTests.swift:246` records `Optional(HolderDidNotTakeTheLock())`: `held.wait(timeout: .now() + 10)` in the helper (`write(_:whileHolding:versionID:)`, lines 261-265) timed out, i.e. the holder block queued on `DispatchQueue.global()` had not started its write within 10 s. In the run that passed, the test still took 14 s (it takes milliseconds alone), so the test is starved of threads under the full suite. Probable cause, not proven: the async test body blocks a cooperative-pool thread on `held.wait` while the holder needs a Dispatch worker thread, and a full run keeps both pools busy. The failure comes from the second change to the helper (code review C3: a bounded wait that fails instead of hanging), so the bound turned a hang into a red run. A failing test in the full run blocks the push (`Scripts/hooks/pre-push` runs `swift test` twice). The behavior under test is fine: the test passes alone, and on `develop` the same body fails with `SQLite error 5` (U3).
Suggested fix, engineer's call: start the holder on a dedicated `Thread` (not the Dispatch pool) and wait for it without blocking a cooperative thread (a continuation, or an async wait), keep a generous bound, and run the full suite several times (not only the suite alone) before reporting Done.

**Q2 (Should fix). `photocli` read commands fail on a catalog with no `-wal` file.** *Fixed at cf3fae4: R2 (A to E); the symlink variant (C4 of the code review) too.*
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

**Rerun scripts (cf3fae4), verbatim.** `$S` is the scratchpad, `$R=$S/qa2`, `$Q=$S/qa` (its `cl-cur` is the seed library). Run as `Q=$Q REPO=<worktree> zsh <script>`.

`$R/runs.zsh` (the six full runs, R1; the per-test time is read from `full-N.log`):
```
#!/bin/zsh
cd /Users/randy/Projects/Gus/.claude/worktrees/agent-a71763d8ae091da48
S=/private/tmp/claude-501/s/284674967493/scratchpad/qa2
for i in 1 2 3 4 5 6; do
  start=$(date +%s)
  echo "load before run $i: $(uptime | sed 's/.*load/load/')" >> $S/runs.summary
  swift test > $S/full-$i.log 2>&1
  ec=$?
  end=$(date +%s)
  echo "run $i exit=$ec secs=$((end-start)) $(grep -E 'Test run with|Executed|with [0-9]+ tests' $S/full-$i.log | tail -1) busy: $(grep -E 'busyTimeoutWaitsOutAnotherWriter' $S/full-$i.log | tail -2 | tr '\n' '|')" >> $S/runs.summary
done
echo done >> $S/runs.summary
```
`$R/q2.zsh` (R2, cases A to D2):
```
#!/bin/zsh
Q=${Q:?}; REPO=${REPO:?}; cd $REPO
P() { swift run -q photocli "$@"; }
snap() { # root: files with sizes, catalog sha, migrations (read from a temp copy of the file)
  echo "  files: $(cd $1/Library && for f in *(N) .*(N); do [[ $f == LUTs || $f == . || $f == .. ]] && continue; printf '%s(%s) ' $f $(stat -f %z $f); done)"
  local t=$(mktemp -d); cp -L $1/Library/catalog.sqlite $t/ 2>/dev/null
  echo "  catalog.sqlite sha-256 $(shasum -a 256 $1/Library/catalog.sqlite 2>/dev/null | cut -c1-16)  migrations: $(sqlite3 $t/catalog.sqlite "select group_concat(identifier,' ') from grdb_migrations" 2>&1 | cut -c1-70)"
  rm -rf $t
}
fresh() { rm -rf $Q/q2; mkdir -p $Q/q2/Library $Q/q2/Previews; cp $Q/cl-cur/Library/catalog.sqlite $Q/q2/Library/; }
runall() { for c in "query projects" "mask list --version 1" "develop --version 1 --set exposure.ev=1 --dry-run"; do
  P ${=c} --library-root $Q/q2 >$Q/q2.out 2>$Q/q2.err; echo "  $c: exit $? | $(head -c 70 $Q/q2.out | tr '\n' ' ') $(head -c 260 $Q/q2.err)"
done; }
echo "== A: only catalog.sqlite, folder writable"; fresh; echo " before"; snap $Q/q2; runall; echo " after"; snap $Q/q2
echo "== B: only catalog.sqlite, folder chmod 555"; fresh; chmod 555 $Q/q2/Library; echo " before"; snap $Q/q2; runall; echo " after"; snap $Q/q2; chmod 755 $Q/q2/Library; ls -ld $Q/q2/Library
echo "== C: symlinked catalog.sqlite, target has no -wal"
rm -rf $Q/q2s; mkdir -p $Q/q2s/Elsewhere $Q/q2s/lib/Library $Q/q2s/lib/Previews; cp $Q/cl-cur/Library/catalog.sqlite $Q/q2s/Elsewhere/; ln -s $Q/q2s/Elsewhere/catalog.sqlite $Q/q2s/lib/Library/catalog.sqlite
echo "  before: link dir: $(ls -1 $Q/q2s/lib/Library | tr '\n' ' ')| target dir: $(ls -1 $Q/q2s/Elsewhere | tr '\n' ' ')"
for c in "query projects" "mask list --version 1" "develop --version 1 --set exposure.ev=1 --dry-run"; do
  P ${=c} --library-root $Q/q2s/lib >$Q/q2.out 2>$Q/q2.err; echo "  $c: exit $? | $(head -c 70 $Q/q2.out | tr '\n' ' ') $(head -c 260 $Q/q2.err)"; done
echo "  after: link dir: $(ls -1 $Q/q2s/lib/Library | tr '\n' ' ')| target dir: $(ls -1l $Q/q2s/Elsewhere | awk 'NR>1{printf "%s(%s) ",$9,$5}')"
echo "== D: not a database"
rm -rf $Q/q2; mkdir -p $Q/q2/Library $Q/q2/Previews; head -c 5000 /dev/urandom > $Q/q2/Library/catalog.sqlite; echo " before"; echo "  files: $(ls -1 $Q/q2/Library | tr '\n' ' ') sha $(shasum -a 256 $Q/q2/Library/catalog.sqlite | cut -c1-16)"; runall; echo "  after files: $(ls -1 $Q/q2/Library | tr '\n' ' ') sha $(shasum -a 256 $Q/q2/Library/catalog.sqlite | cut -c1-16)"
echo "== D2: a valid catalog in rollback-journal (non-WAL) mode"
fresh; sqlite3 $Q/q2/Library/catalog.sqlite "pragma journal_mode=delete" >/dev/null; rm -f $Q/q2/Library/catalog.sqlite-*; echo " before"; snap $Q/q2; runall; echo " after"; snap $Q/q2
```
`$R/q2-race.zsh` (R2, case E):
```
#!/bin/zsh
Q=${Q:?}; REPO=${REPO:?}; cd $REPO
swift build -q --product photocli 2>&1 | tail -2
BIN=$(swift build --show-bin-path)/photocli
echo "== read and write started together on a catalog with only catalog.sqlite ($BIN)"
for i in 1 2 3 4 5 6 7 8; do
  rm -rf $Q/q2r; mkdir -p $Q/q2r/Library $Q/q2r/Previews; cp $Q/cl-cur/Library/catalog.sqlite $Q/q2r/Library/
  before=$(sqlite3 $Q/cl-cur/Library/catalog.sqlite "select rating from version where id=1")
  ( $BIN query projects --library-root $Q/q2r >$Q/r1.out 2>$Q/r1.err; echo $? > $Q/r1.ec ) &
  ( $BIN rate --version 1 --rating 5 --library-root $Q/q2r >$Q/r2.out 2>$Q/r2.err; echo $? > $Q/r2.ec ) &
  ( $BIN mask list --version 1 --library-root $Q/q2r >$Q/r3.out 2>$Q/r3.err; echo $? > $Q/r3.ec ) &
  wait
  t=$(mktemp -d); cp $Q/q2r/Library/catalog.sqlite* $t/
  ic=$(sqlite3 $t/catalog.sqlite "pragma integrity_check")
  rating=$(sqlite3 $t/catalog.sqlite "select rating from version where id=1")
  mig=$(sqlite3 $t/catalog.sqlite "select count(*) from grdb_migrations")
  rm -rf $t
  echo "run $i: read exit $(cat $Q/r1.ec), write exit $(cat $Q/r2.ec), mask list exit $(cat $Q/r3.ec); integrity_check $ic; rating $before -> $rating; migrations $mig; files: $(ls -1 $Q/q2r/Library | grep -v LUTs | tr '\n' ' '); errs: $(cat $Q/r1.err $Q/r2.err $Q/r3.err | head -c 200)"
done
```
`$R/cli-matrix-nowal.zsh` is `$Q/cli-matrix.zsh` (above) with `; touch $Q/m/Library/catalog.sqlite-wal` deleted from `mk`. The bundle launches of R4 are the A1 to A7 commands above on `$R/app-*` with `$R/Gus.app`.

## For a person

Only the alert can't be shown without activating the app, so nothing else is left for eyes. Three launches, each of which shows one alert. They cover the designer's M1, M3, M4 and M5 (M2 was closed by the designer). Run in zsh, one block at a time. The first block builds the bundle and makes three scratch libraries; none of it touches your own library, and every launch names `--library-root`.

P1 to P3 are unchanged at cf3fae4 (rerun: the commands and the expected texts still hold; the refusals they rely on gave exit 75, 73 and 65 again, B2 to B4 below). One caution: P1's first command, `open -n`, activates the app and can take your typing. It is there only because you run it yourself; I did not run it.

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

## Open question for the owner (still open at cf3fae4)

A scripted launch (`--debug-script`, `--benchmark-scroll`) that is refused shows no alert: it writes the reason to standard error and exits 75, 73 or 65. The engineer extended the 2026-11-07 ruling for the launch guard (an alert would keep a script from ending) to these refusals; the code reviewer raised it as Q1 of `code-review.md`. Not resolved here: confirm or change it at sign-off.

## Not filed

- (Rerun) A read of a catalog that has no `-wal` now leaves an empty `-wal` and a 32 KB `-shm` beside it (R2 case A). The catalog file's bytes and migrations are identical, and `openForReading`'s comment says so; a read on `develop` made the same two files. Not a defect.
- (Rerun) A read-only open of a catalog whose folder can't be written reads only when both `-wal` and `-shm` exist (status.md); I checked only the case with neither (R2 B, the plain-words error). The unit test covers it by the same path; not worth a finding.
- A refused launch can still change the catalog file's bytes without changing its content. GRDB's `setUpWALMode` runs `CREATE TABLE grdb_issue_102; DROP TABLE grdb_issue_102` on every writer open when the `-wal` file is absent or empty (`.build/checkouts/GRDB.swift/GRDB/Core/Database.swift:553`). On A5 the file grew by one page, the schema version went up by 2, and the `.dump` and the migration list were identical. This is the same on any launch (and on `develop`); "nothing was changed" holds for the catalog's contents, which is what the alert and the guide mean.
- `photobench` opens catalogs with `Catalog.open` and no lock (already in `status.md` and `code-review.md`; a development tool on scratch libraries).
- `~/Library/Preferences/me.sesser.gus.locktest.plist` is left by the engineer's own scratch copy; harmless and not mine to remove.
- The importer has no `--library-root` option (it opens no library), so A7 passes none; it ran as `me.sesser.gus.importer.debugtest`.

## Follow-up

### Rerun at cf3fae4 (2026-12-14)

Fixes since the first pass: `8de5c3b` (Q1 test threads, Q2 reads without a `-wal`), `51355d1` (the empty `-wal` only for a WAL-mode catalog), `cf3fae4` (C4, symlinked catalog). Same Mac (Mac16,8, macOS 27.2.1), Xcode 26 SDK in the bundle (`vtool`: sdk 27.2, minos 15.0). `git status` of the worktree clean throughout; I edited nothing but this file.

| Finding | Result |
|---|---|
| Q1 `busyTimeoutWaitsOutAnotherWriter` fails in the full run | **Fixed**: 6 of 6 full runs green (R1) |
| Q2 `photocli` read fails on a catalog with no `-wal` | **Fixed**: R2, all five sub-checks pass |
| C4 (code review, Nit): symlinked catalog | **Fixed**: R2 case C |

**R1. Full `swift test`, six runs at cf3fae4**, run back to back by `$S/qa2/runs.zsh` (`swift test > full-N.log`). The Mac was loaded by other sessions (load average 5.6, 12.3, 14.9, 18.5, 15.1, 16.0 at the start of runs 1 to 6; 14 cores), which is the condition Q1 had to survive. Each run: 2133 tests in 271 suites passed, 1 known issue (#346); no signal 11 or other failure.

| Run | Result | Whole run | `busyTimeoutWaitsOutAnotherWriter` ("The catalog waits out another connection's write instead of failing at once") |
|---|---|---|---|
| 1 | passed | 122.1 s | 5.54 s |
| 2 | passed | 123.1 s | 5.72 s |
| 3 | passed | 125.4 s | 5.97 s |
| 4 | passed | 123.3 s | 5.60 s |
| 5 | passed | 121.5 s | 6.38 s |
| 6 | passed | 123.1 s | 6.25 s |

At e934c96 the test took 14 s to 25 s here and failed twice in three runs; now it is 5.5 s to 6.4 s with 14 to 18 load, and 6 of 6 pass. (Alone it takes about 0.6 s, so the remaining time is waiting for a thread of its own under load, bounded at 30 s: the margin is five times.) The test still shows the behavior: I copied the new test and its helper (lines 313 to 392 of `LibraryLockFailOpenTests.swift`) into the scratch copy of `develop` (`047982f`, `$S/develop-047982f/Tests/PhotoCoreTests/BusyProbe.swift`, outside the checkout) and `swift test --filter BusyProbe` failed in 0.55 s with 2 issues, among them `SQLite error 5: database is locked - while executing BEGIN IMMEDIATE TRANSACTION`.

**R2. Q2, `photocli` on scratch libraries** (`$S/qa2/q2.zsh`, output `$S/qa2/q2.out`; seed catalog `$Q/cl-cur/Library/catalog.sqlite`, 581,632 bytes, sha-256 `054f7ebca06caa2c…`, migrations `v1 … v18`). Every case starts from a fresh folder holding only the file named. Commands: `query projects`, `mask list --version 1`, `develop --version 1 --set exposure.ev=1 --dry-run`, each as `swift run -q photocli … --library-root <root>`.

| Case | Before | Result | After |
|---|---|---|---|
| A. Only `catalog.sqlite`, writable folder | `catalog.sqlite(581632)` | all three exit 0 (projects listed, `"masks": []`, `"dryRun": true`) | `catalog.sqlite(581632)`, `catalog.sqlite-shm(32768)`, `catalog.sqlite-wal(0)`; sha-256 `054f7ebca06caa2c…` and migrations `v1 … v18` identical |
| B. Same, folder `chmod 555` | `catalog.sqlite(581632)` | all three exit 1, code `failed`, "The catalog in …/Library can't be read: SQLite has to create its -wal and -shm files beside it, and the folder can't be written (Permission denied). Make the folder writable, or copy the library to a disk you can write to." (no "SQLite error") | `catalog.sqlite(581632)` only; sha-256 and migrations identical; folder back to `drwxr-xr-x` (755) |
| C. `catalog.sqlite` a symlink to `Elsewhere/catalog.sqlite`, target has no `-wal` | link folder: `catalog.sqlite`; target folder: `catalog.sqlite` | all three exit 0 | link folder: `catalog.sqlite` only (nothing beside the link); target folder: `catalog.sqlite(581632)`, `-shm(32768)`, `-wal(0)` |
| D. A file that is not a database (5,000 random bytes) | `catalog.sqlite` | all three exit 1, `SQLite error 26: file is not a database` | `catalog.sqlite` only, sha-256 identical: nothing created beside it |
| D2. A valid catalog in rollback-journal (non-WAL) mode | `catalog.sqlite(581632)` | all three exit 0 | `catalog.sqlite(581632)` only, sha-256 and migrations identical (no `-wal` made for a non-WAL file) |
| E. Read and write started together (`$S/qa2/q2-race.zsh`) | only `catalog.sqlite` | 8 runs, each starting `query projects`, `rate --version 1 --rating 5` and `mask list --version 1` at once on the built `photocli`: every run all three exit 0, no error output; `pragma integrity_check` `ok` (on a copy of the catalog and its `-wal`), rating 3 to 5, 18 migrations | `catalog.sqlite`, `-shm`, `-wal`, `library.lock` |

Caveats: the processes start within milliseconds of each other, so I cannot show that the read's creation of the `-wal` overlapped the writer's open in every run; the test of the "`-wal` vanishes between creation and open" retry (one more attempt) can't be forced from outside and is covered only by reading the code. A read leaves an empty `-wal` and a 32 KB `-shm` beside the catalog; the catalog file's bytes are unchanged (documented in `openForReading`'s comment). The unit tests the engineer added (`readCommandReadsCatalogWithoutWAL`, `readCommandInReadOnlyFolderWithoutWAL`, `readCommandReadsSymlinkedCatalogWithoutWAL`, the non-WAL case in `RenderOutputProtectionTests`) all ran in the six full runs.

**R3. Regression, `photocli` matrix** (`$Q/cli-matrix.zsh` verbatim, 42 cases: current, older, newer catalog; lock free and held; five read commands, `rate`, `develop`; output `$S/qa2/matrix.out`). Identical to C1 of the first pass: reads on a current catalog exit 0 with the lock free or held, migrations unchanged; `rate` and `develop` exit 0 when free and `libraryLocked` when held; older (`v18` missing): every read `incompatibleCatalog`, migrations unchanged, `rate` and `develop` migrate to `v18` when free (as before); newer (`v999`): every read and write `incompatibleCatalog` when free, `libraryLocked` for the writes when held, unchanged. I also ran the same matrix with the `touch catalog.sqlite-wal` line removed, so no `-wal` exists (`$S/qa2/cli-matrix-nowal.zsh`, `$S/qa2/matrix-nowal.out`): the same 42 outcomes (exit codes, `code`, migrations). The only difference in the output is the harness's own "rating after" column on the six held-lock write rows: my script reads it with `sqlite3 …?mode=ro`, which fails with the same error 14 on a folder with no `-wal`, and the held-lock write is refused before anything creates one; it is not `photocli`.

**R4. Regression, `Scripts/build-app.sh all` and the bundle** (`$S/qa2/build-all.log`: exit 0, both apps built; `vtool` sdk 27.2). The bundle copied to `$S/qa2/Gus.app` (`plutil -replace CFBundleIdentifier -string me.sesser.gus.debugtest`, `codesign --force --deep --sign -`), the importer to `…importer.debugtest`; the executables run directly, never `open`, every launch with `--library-root` on a copy of the 204-photo library (`$S/qa2/app-*`). Libraries as in the first pass (`mig.sh`, `hold-lock.py` in `$S/qa2`). Results:

| Check | Launch | Result |
|---|---|---|
| B1 lock free | `$APP --library-root app-free --debug-script "wait 2; print items; quit"` | exit 0, items printed, migrations `v1 … v18` |
| B2 lock held (python holder, PID 27623) | the same on `app-held` | exit 75, no output, stderr "Refusing to open the library at …/app-held/Library: it is open in another process (process 27623). Nothing was opened; quitting."; catalog sha-256 `ad8f7af0905d` before and after |
| B3 read-only folder | `chmod 555 app-ro/Library`, same | exit 73, "its lock file could not be opened (Permission denied, errno 13)"; sha-256 unchanged, no file made; folder back to 755 |
| B4 newer catalog (`v999`) | same on `app-new` | exit 65, "a newer version of the app changed its catalog (migrations v999 are unknown to this one)"; migrations before and after `… v18 v999`; lock free afterwards (`hold-lock.py` took it) |
| B5 older catalog (`v18` missing) | same on `app-old` | exit 0, items printed, migrated to `v18` |
| B6 two copies on one root | first `wait 8; print items; quit` in the background, `pgrep -n -x Gus` 27752 (the same ID as the shell's), then a second | second exit 75 naming process 27752, no items; first exit 0 with items |
| B7 importer, library lock held elsewhere | `Gus Importer` `wait 2; quit` | exit 0, no standard error |

**Checks after the run:** no instance of either copy running (`pgrep -x Gus`, `pgrep -x "Gus Importer"` empty); `find ~/Library/Application\ Support/Gus -newer $S/qa2/start-marker` empty and the owner's library's newest file is still `catalog.sqlite-wal` of Dec 13 19:33 (3,675,072 bytes); `git status` of the worktree clean. The chmod'd scratch folders were restored to 755.

### Sign-off (2026-12-14)

The owner signed off on 2026-12-14, in the main session, with the words "Sign off both" (covering #391 and #392), on commit `3501e3a`, the branch head. Source last changed at `cf3fae4`, which is what the rerun above tested; `3501e3a` and the commits between them change only `docs/`.

**Accepted as they stand.** Signing off "as they stand" accepts two behaviours the main session put to the owner:

- A refused scripted launch (`--debug-script`, `--benchmark-scroll`) shows no alert: only the standard-error line and the exit status (75, 73 or 65). This closes the "Open question for the owner" above.
- A `photocli` read can leave an empty `catalog.sqlite-wal` and a `-shm` beside the catalog (beside a symlink's target). The catalog file's bytes and migrations are unchanged (R2 cases A and C).

**Checks left open.** The owner did not report results for the person-only checks P1 (library-in-use alert), P2 (can't-lock alert in a read-only folder) and P3 (newer-catalog alert), nor for the designer's M1, M3, M4 and M5 in `review.md` (P1 to P3 cover them; M2 was closed by the designer). They stay open in "For a person" above, are named in the pull request, are recorded at Ship as "Shipped, checks pending", and go to the standing manual-checks issue sesser/Gus#82.

| Item | Covers | Status at sign-off |
|---|---|---|
| P1, library in use | M1, M5 | Open (not reported) |
| P2, folder that can't be written | M3, M5 | Open (not reported) |
| P3, library a newer version changed | M4, M5 | Open (not reported) |
