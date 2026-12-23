# Catalog backup and integrity check before migrations: code review

Owner: code-reviewer. Date: 2026-12-21. Step 4 of `docs/WORKFLOW.md`.
Reviewed: `feature/catalog-backup`, 8b3d1246..961cb678 (seven commits, #395). Build and tests: `swift test` exit 0,
2210 tests in 275 suites with the 1 known issue (#346) and 100 tests in 17 suites (PhotoAppTests); the Xcode 26.3
`swift build --build-tests` exit 0 (incremental, on the build folder already there). The app was not launched.

## Verdict

Not ready for QA: C1 has to be fixed first. When the Mac's clock is behind the dates of the copies, the copy made before
an update is deleted by the pruning that follows it, and the migration runs with no copy. The rest of the design holds:
the copy, the check, the refusals and the restore stood up to 300 damaged catalogs, 160 kills and a full disk.

## Findings

| # | Severity | Where | Finding | Failure | Rule |
|---|---|---|---|---|---|
| C1 | Must fix (Blocker) | `Sources/PhotoCore/Catalog/Backup/CatalogBackups.swift:268-276` (`removeOldCopies`), called at `makeCopy` | Pruning keeps the 5 newest **by date** and doesn't spare the copy just made. If 5 copies have later dates, the new one is the sixth and is deleted at once, and `makeCopy` still reports success. | Reproduced with `photocli rate` on a v1 catalog with 5 copies dated 2028: no word about the copy, the catalog migrated from 1 to 18 migrations, `Backups` holding only the 5 old files. The likely way there is a clock that is *behind* (reset by an empty battery, set wrong): any library with 5 ordinary copies then migrates with no copy. The weekly copy does the same at every launch, and returns `.made` with size 0. Fix: pass the new copy to `removeOldCopies` and never delete it (keep it and the 4 newest others). Add a test with 5 later-dated copies and a migration pending. | R1, R5 |
| C2 | Should fix | `CatalogBackups.swift:126-127` (`reliesOnNewestCopy`) | "The newest copy" is again the one with the latest date, so one copy dated in the future hides the before-update copy a retry should rely on. | Reproduced: 1 weekly copy dated 30 days ahead, 4 real weekly ones, a migration that always fails. Each launch made another before-update copy; after 4 launches all 4 earlier copies were gone. This is what R6 rules out. Fix: look for the newest copy not dated after `now`, or the newest before-update copy. It doesn't depend on the ruling on RI-1. Add the case to AC8's test. | R6 |
| C3 | Should fix | `Sources/PhotoCore/Catalog/Backup/CatalogRestore.swift:79-82`, `:135` (`stage`) | A copy locked in the Finder (the `uchg` flag, which `copyItem` carries over) can't be restored, and the attempt blocks every later restore: the staged file can't be deleted, so the staging folder stays. | Reproduced: `chflags uchg` on the copy, `backup restore` gives `writeFailed (Operation not permitted)` and leaves `.catalog.sqlite-restore`. With the copy unlocked again it gives `writeFailed (File exists)`, and so would any other copy, until someone finds and unlocks a hidden file. Locking a good copy so that it isn't deleted is a natural thing to do. Fix: clear the flags of the staged file (`chflags(path, 0)`) right after copying it, and before deleting a leftover staging folder. | R14, R17 |
| C4 | Nit | `CatalogRestore.swift:184-186` | When the swap fails, the side files are put back with `try?`, and then the kept folder and the staging folder are deleted whether or not that worked. | Only for a catalog SQLite can't open, or a `-wal` without its catalog, and only if the folder stops accepting renames between two steps: both remaining copies of the `-wal` are then deleted. By reading, not reproduced. Fix: if a file can't be put back, leave the kept folder. | R17, R18 |

## Questions

- **RI-1 (owner, product manager; the engineer's point): I agree it is a real risk.** After one launch with the clock
  ahead by more than a few days, the future copy stays the newest until its date has passed, so every launch makes a
  copy. The future one is never the oldest, so four launches, which can be one afternoon, replace all the earlier good
  copies with copies of today. It also ends the PRD's "at least 35 days" for a before-update copy. The engineer's rule
  (due when no copy is dated within the past 7 days) stops it. C1 and C2 are needed whatever is ruled.
- **AC21 (owner).** The PRD says the wait before an update comes back to the owner before sign-off if it is more than a few
  seconds. `status.md` gives 1.2 s for 100,000 photos, and 4.1 s, perhaps 6 to 7 s from the disk, for a 1.19 GB catalog. I
  didn't measure it again.

## Checked and fine

**Runs** (scratch libraries with `photocli`; code broken only in a copy of the tree, never in the worktree):

- *Damage:* 300 restores over catalogs damaged at random in 11 ways (header, page 1, truncated, zeroed half, page count,
  free list, random bytes in the catalog or its `-wal`). All succeeded, the result held the copy's projects, nothing
  was left beside it, and the kept catalog and `-wal` equalled the damaged ones byte for byte.
- *Kills:* 80 `kill -9` at random moments of a restore over a 24 MB catalog with a 21 MB `-wal`: 64 left the old catalog, 16
  the new, no mix, none missing. 80 more during an update: 48 had migrated and each had a sound copy of the catalog as it
  was; 32 had not migrated.
- *A really full disk* (a small HFS+ image): the update refused with `backupFailed` and the catalog as it was, and nothing left
  in `Backups`; the restore refused with the old catalog and its `-wal` contents intact.
- *A busy app:* 25 weekly copies while another task wrote 5,537 rows: all sound, no write failed, and an outside
  `sqlite3` still found the catalog locked afterward, so the second connection doesn't drop the app's locks.
- *Tests against broken code* (`CatalogBackupTests`, `CatalogRestoreTests`): each of these made the named AC's tests fail. AC1: no
  copy; copy without the `-wal`. AC9: no check; lock not released. AC16: old `-wal` neither folded in nor cleared; no lock.
  AC18: old catalog removed before the swap; no fold. AC19: `-wal` not kept; replaced catalogs pruned. Also AC17 with the
  staged copy unchecked.
- *Determinism:* no sleeps; the clock is a parameter and the seam is a task-local, so tests share no state. The three suites
  also passed 10 of 10 runs, which alone would only rule out a flake of about 3 in 10.

**By reading:**

- `Catalog.open` is the only code in `Sources` that migrates a catalog on disk (the app, `photocli` writes and `photobench` all
  use it), and the copy is finished before it opens the catalog for writing. `photobench` takes no lock, as before.
- The copy is one read transaction, turned into one file, checked, flushed, then renamed. A `.partial` can't match a listed
  name. Pruning deletes only regular files whose whole name is ours, never a replaced catalog.
- Restore: the name is only compared with the folder's list, so `..` or `/` reaches nothing; the command holds the lock for all
  of it, also with no `catalog.sqlite`; a link's target is replaced and the link kept; a reader under way refuses it.
- The engineer's stated gap (killed just before the swap over a catalog SQLite can't open) is described accurately: both files
  are already flushed to `Backups`, and nothing is lost.
- "Damaged" is only `SQLITE_CORRUPT`, `SQLITE_NOTADB` or a failed check. Permission and I/O errors are not called that.
- A refusal leaves the catalog's bytes unchanged. It can leave an empty `-wal` and a `-shm` beside it, as every read-only open
  has since #392; they hold nothing, and the guide's step 3 moves them.
- The weekly run is off the main actor, on its own read-only connection, outside the write chain. It isn't part of `QuitGuard`:
  quitting leaves a `.partial`, which the next copy removes. Its alert waits by the rule the publish results follow.
- The test seams (`onStep`, `extraMigrations`) are internal task-locals: nothing outside `PhotoCore` in a release build can set them.
- No migration, dependency, rendering or golden change; no brand value in names or code; all new strings are in the catalog
  with the name through `%@`; scripted launches show no alert.
- The changed help-book test (AC7 of #in-app-help) is justified by design §8 and no wider than needed: it allows one exact path
  on one page, and still checks that the name comes from the build value.

## Not filed

- A restore over a `-wal` whose catalog is missing keeps that `-wal` in a `…-replaced` folder that neither the command's message
  nor `backup list` mentions: harmless, and it is only a trace of an unusable file.
- A restore killed part way leaves its hidden staging folder until the next restore: disk space only.
- A replaced catalog on a disk with read errors makes `backup restore` refuse (an I/O error isn't damage): cautious, and the guide's
  Finder steps still work.

## Follow-up

None yet.

## Second pass

Fresh reviewer, 2026-12-21. Reviewed: `bfb26903..0afc3ccf` line by line, and the whole feature again
(`origin/develop...HEAD`). `swift test` exit 0: 2214 tests in 275 suites with the 1 known issue (#346), and 100 in 17
suites. Xcode 26.3 `swift build --build-tests` exit 0 (incremental). The app was not launched. Code was broken only in a
copy of the tree.

### Verdict

Not ready for QA. C1 to C4 are fixed as reported, but C2's fix opened a new hole (C5): the one copy an update relied on
can be deleted seconds after the update. C6 should be fixed in the same round. Both fixes are a few lines.

### C1 to C4

Each fix was undone on its own and `CatalogBackupTests` and `CatalogRestoreTests` run.

| # | State | Commit | Without the fix |
|---|---|---|---|
| C1 | Fixed. While the clock stays behind, the copy still lasts only until the weekly check of the same launch (C8). | `f39d3d00` | "With the clock behind the 5 copies' dates…" fails |
| C2 | Fixed, but see C5 | `f39d3d00` | "AC8: nor with a copy dated in the future" fails |
| C3 | Fixed, both halves | `ea153057` | "A copy locked in the Finder…" fails without either half |
| C4 | Fixed | `ea153057`, `1672559d` | "A -wal that can't be put back…" fails |

D1 to D4 match the designer's text. That a locked copy stays beyond the 5 (D1) was confirmed by a run.

### New findings

| # | Severity | Where | Finding | Failure | Rule |
|---|---|---|---|---|---|
| C5 | Must fix | `CatalogBackups.swift:131-146` (`reliesOnEarlierCopy`) | An update relies on a before-update copy of any age, so also on one that is next to be pruned. `f39d3d00` introduced this: before it, only the newest copy counted. | Reproduced. Copies: one before-update 36 days old, then 4 weekly, the newest 8 days old. Restore the before-update copy, then open it with a version that migrates. The update makes no copy, because the old one holds the same catalog. The weekly check of that launch is due, makes a copy of the *updated* catalog and prunes the before-update one as the oldest. No copy in the older layout is left. With the newest weekly 2 days old, the same happens at the next weekly copy. It needs the restored copy to be opened directly by the newer version (an older version would change it first). Fix: rely on a copy only when no other copy is dated later than it and not after `now`. Tried in the copy of the tree: a new copy is made and lasts, and all tests pass, C2's included. Add this case as a test. | R1, "at least 35 days" |
| C6 | Should fix | `CatalogBackups.swift:51` (`all`) | When `Backups` is a symlink to a folder, copies are written through it but can't be listed: `contentsOfDirectory(at:)` doesn't follow the link ("Not a directory"), and most callers take that for "no copies". | Reproduced with `photocli` and in a test. The copy before an update is made, then `backup list` fails with a raw Cocoa error and `backup restore` with `writeFailed`. A weekly copy is due at every launch and nothing is ever pruned, so the disk fills with one full catalog per launch. By reading: a damaged catalog would be reported as having no copy. The guide says the copies are on the same disk, so linking the folder to another one is a natural thing to try. Fix: list `folder.resolvingSymlinksInPath()`. Tried: listing, pruning and restoring through the link then work. Add a test. | R2, R5, R13, R14 |
| C7 | Nit | `CatalogBackups.swift:140`; test "R6: a retry relies on the copy…" | The second integrity check of the relied-on copy is not tested: with it removed, every test passes. The test damages a table's page, which the comparison already finds. | No wrong result today; a later change could drop the check unnoticed. Fix: also damage a page the comparison doesn't read (an index's), or drop it. | R6 |
| C8 | Nit | `status.md`, RI-1 | It says the before-update copy "survives that launch" with the clock behind. It doesn't: the weekly check runs at the end of the launch that migrated. | See the next section. The owner is ruling on RI-1 from this text. | |

### What the code does today with the clock behind (RI-1, with the owner; not a defect)

Run with 5 weekly copies dated 1 to 29 days ahead and an update pending, through `LibraryOpening.open` and
`makeWeeklyCopyIfDue`, the two calls a launch makes:

1. The update makes its before-update copy and keeps it with the 4 newest future ones.
2. The weekly check of **the same launch** finds a future newest copy, so one is due. It copies the updated catalog and
   deletes the before-update copy as the oldest of the others.
3. Each later launch replaces its predecessor's weekly copy. The 4 future copies stay.

So in the app the copy lasts seconds, not until the next launch. After a `photocli` write that updates, it lasts until
the app's next launch. The suggested rule (due when no copy is dated within the past 7 days) keeps it at least a week.
Of the two rules, only the suggested one keeps C1's fix useful in the app.

### Checked and fine

- **Wrong match (C2):** a match needs the same schema, the same row counts and every row equal by row id, then a passed
  check. The `replaced` and weekly kinds are left out. Taking a copy without comparing makes four tests fail.
- **Cost (C2):** a normal update rules earlier copies out by schema or by the list of migrations. The worst case, 4
  copies differing in one late row of a 178 MB catalog, took 7.5 s against 2.6 s. It needs several updates from the same layout.
- **Processes at once:** 40 s of two restores, two writes, `backup list` and `query` in loops: 245 restores, 386 writes
  that opened the catalog, 14,652 refused with `libraryLocked`. Afterward the catalog and all 246 copies passed the
  integrity check, nothing hidden was left. 22 `query` runs got SQLite's I/O error, as the restore's comment says.
- **The app's weekly copy** runs while the app holds the lock, so `photocli` writes and restores are refused. By reading.
- **Another volume:** with an exFAT volume mounted at `Backups`, the copy, list and restore worked.
- **Files the app didn't make:** pruning, partial files and the staging folder go by whole names of ours; finished files are
  moved to names nothing has, and the move fails if one appears. Only the catalog is ever replaced, after it is kept.
- **Determinism of the new tests**, by structure: the clock is a parameter, the seam is a task-local, each test has its own
  folder, and nothing sleeps or races.

### Not verified

- The launch alert's Help button (M1) and the alerts on screen.
- The weekly copy in the running app beside `photocli`: only by reading and the first pass's run.
- A real power cut, and `Backups` on a network volume.

### Not filed

- A reader that starts during a restore can get "disk I/O error" from `query`: harmless, and running it again works.

## Third pass

Fresh reviewer, 2026-12-21. Reviewed: `dc4c15b3..0c5cfb42` (`659a1fa2`, `0c5cfb42`). `swift test` exit 0: 2216 tests in 275
suites with the 1 known issue (#346), and 100 in 17 suites. Xcode 26.3 `swift build --build-tests` exit 0 (incremental). The app
was not launched. Code was broken only in a copy of the tree.

### Verdict

Ready for QA. C5 to C8 are fixed, and the new rule for relying on a copy held up. Two Nits, which may both be dropped.

### C5 to C8

Each fix was undone on its own and `CatalogBackupTests` and `CatalogRestoreTests` run; with the code as it is, all pass.

| # | State | Commit | Without the fix |
|---|---|---|---|
| C5 | Fixed | `659a1fa2` | "An old copy restored and opened by a newer version…" fails, for both ages |
| C6 | Fixed | `659a1fa2` | "Backups may be a link to a folder…" fails |
| C7 | Fixed | `659a1fa2` | "R6: a retry relies on the copy…" fails at the new index damage |
| C8 | Fixed | `0c5cfb42` | RI-1's text now says what the code does |

C1 to C4 are not weakened: their tests are unchanged. C1's and C2's fixes, undone again, still fail theirs; the code of C3 and
C4 is not in the diff.

### The new rule (C5) against R1 and R6

A copy relied on has no other copy dated between it and now, or is the newest of all. So it has the place in the order
that a new copy would get, and pruning treats both alike. Checked by running:

- **R1:** 682 cases: 1 to 5 copies dated from 30 days ahead to 20 days ago, one dated exactly now, the matching copy in every
  place among weekly copies or other before-update ones. Each ran the update, that launch's weekly check and five more a
  week apart. No update ran without a sound copy. The copy was gone after its own launch only where a new one would be too:
  4 copies dated ahead, which is RI-1. With none dated ahead it outlasted at least the first 4 weekly checks, its own launch's
  included. Relying on a copy instead of making one costs at most one weekly copy of that time.
- **R6:** 180 random sets of 5 copies, 12 failing launches each. With no copy's date passing between the retries, one earlier
  copy goes, as AC8 says. Setting the clock back 3 hours between retries makes no new copy. See Not filed for the exception.
- Replaced catalogs, files with other names and a "… copy.sqlite" are neither relied on, counted nor deleted. A locked old copy
  is not relied on; a locked newest one is, and stays.

### A linked `Backups` (C6)

| `Backups` links to | Result |
|---|---|
| A folder, also on another volume (exFAT image, `photocli`) | Update, retry, list, restore and pruning work. Other files, subfolders and hidden files there stay |
| Nothing (an unplugged disk), or itself | An update is refused, the weekly copy fails with a warning, `backup list` and `restore` fail. Nothing is made where the link points; the catalog is unchanged |
| A file | The same; the file is unchanged |

The only things deleted outside the library are files with the app's own names for copies and unfinished copies, in the folder
linked to. The link itself stays.

### New findings

| # | Severity | Where | Finding | Failure | Rule |
|---|---|---|---|---|---|
| C9 | Nit | `CatalogBackups.swift:53` (`all`), `:83` (`damaged`) | A link that leads nowhere reads as an error ("Not a directory"), which most callers take for "no copies". | `Backups` linked to a disk that isn't plugged in, and a damaged catalog: `damaged` counts 0 copies, so the launch alert says there is no backup copy, though they are on that disk. `backup list` prints a raw Cocoa error. Nothing is lost. A second disk is a non-goal of the PRD and the guide doesn't suggest a link, so dropping this is fine. Fix, if wanted: when `folder` is a link whose target is missing, say so in `backup list`. | R7, R13 |
| C10 | Nit | `CatalogBackups.swift:136` (`copies.prefix(1)`) | The "newest of all" half of the rule has no test: without it every test passes. | No wrong result today. If it were lost, a retry with the clock set back would make a second copy and push out an older one. Fix: in AC8's test, one more attempt dated 3 hours earlier, expecting the same files (tried: it passes); or drop. | R6 |

### Not verified

- The app itself: the scripted checks (`Scripts/test-app.sh`) were not run on these two commits, by the engineer or by me.
- The launch alert's Help button (M1) and the alerts on screen.

### Not filed

- A copy dated ahead whose date passes between two failing launches costs one more earlier copy, once for each such copy: it
  is then the newest and not a match. It needs a clock that was ahead and an update that fails for days.
- Two libraries whose `Backups` link to one folder would share the 5 copies and prune each other's: the app has one library,
  and a link is not a documented setup.
- **Determinism** of the new tests, by structure: dates are parameters, each test has its own folder, nothing sleeps or
  races. The three backup suites also passed 10 of 10 runs, which alone rules out only a flake of about 3 in 10.

## Fourth pass

Fresh reviewer, 2026-12-21. Reviewed: `23f79de7..88b598c8` (`cb72df36`, `1587b225`, `88b598c8`: S1 and Q1). `swift test` exit 0:
2219 tests in 275 suites with the 1 known issue (#346), and 100 in 17 suites. Xcode 26.3 `swift build --build-tests` exit 0, with
nothing left to compile. The app was not launched. Code was broken only in a copy of the tree.

### Verdict

Ready for QA's recheck. S1 is closed and Q1 is fixed. Two Nits, which may both be dropped.

### S1 and Q1

Each part was undone on its own and `CatalogBackupTests` and `CatalogRestoreTests` run; with the code as it is, all pass.

| # | State | Commit | Without the fix |
|---|---|---|---|
| S1, listing | Fixed | `cb72df36` | "A replaced catalog that is a link…" fails, for both layouts |
| S1, copy | Fixed; half of it has no test (C12) | `cb72df36` | "A replaced catalog whose -wal is a link…" fails |
| S1, staging folder | Fixed | `cb72df36` | "A link in the staging folder's place…" fails |
| Q1 | Fixed | `1587b225` | Text only |

With the listing and the copy both undone, the outside file's mode and contents change, as the security review said. With
either one in place they don't: each stops the write alone.

**Every place that touches a file from `Backups`:**

- *Copying* is only in `CatalogFile.copy`, used for the staged copy, the kept folder and the temporary copy `backup list` reads.
  `chmod`, the WAL fold and the unlocking after it act on the file just made, a regular one in a new folder.
- *The unlock loop* runs only on a real staging folder, and `unlock` itself doesn't follow a link inside it.
- *`keep`* makes a new folder, so a link in its place is removed or stops it; what it writes there are regular files.
- *Deleting* (unfinished copies, old copies, the staging folder) removes a link, never what it points to.

Run, with the outside files unchanged each time: a replaced folder that is itself a link, a weekly copy that is a link, a linked
`-wal` beside a weekly copy, a linked `-journal` still to be played back, a hard link to a read-only file, and a `catalog.sqlite` that
is a pipe, a folder, a broken link or a link to itself (all four `backupNotFound`).

**Legitimate cases still work:** a catalog that is a link, with `Backups` a folder or a link to one: the restore, the list, then
restoring the replaced catalog with its files locked in the Finder. The kept `-wal` is a regular file with its contents, and its
changes come back (R18). A library whose own `-wal` is a link can't be restored over ("unable to open database file", nothing
changed), but that was so before this change too.

**Q1**, with `photocli` on a scratch library: a copy with a damaged page is `older`, `usable: true`, then `damagedBackup`; a
damaged header is `unreadable` and a newer copy `newer`, both `usable: false`. That is what the guide now says.

### New findings

| # | Severity | Where | Finding | Failure | Rule |
|---|---|---|---|---|---|
| C11 | Nit | `CatalogFile.swift:157-162` (`copy`) | The copy looks at what it made, not at what it is about to copy, so a folder is copied whole before it is refused. | Reproduced: a replaced folder whose `-wal` or `-journal` is a link to a folder with a locked file in it. The restore is refused (right), but the locked file stays in `.catalog.sqlite-restore/catalog.sqlite-wal/`, which the unlock loop doesn't reach. From then on every restore, of any copy, fails with "File exists" until someone deletes the hidden folder: C3 again. Before `cb72df36` the linked folder left nothing behind. Only a folder made by hand gets there, and nothing is lost. Fix: resolve the source, require `type(source) == S_IFREG`, then copy. Tried in the copy of the tree: the next restore works and all tests pass. | R14 |
| C12 | Nit | `CatalogFile.swift:159-162` | The "refuses anything but a file" half of the copy has no test: without it every test passes. | No wrong result today. A test for C11 covers it: a `-wal` linked to a folder with a locked file, the restore refused, then another copy restored. | S1 |

### Not verified

- The app itself. `Scripts/test-app.sh` was not run by me; `status.md` records `backup` and `refusal` on these commits.
- The launch alert's Help button and the alerts on screen, still with the owner (`qa.md`, P1 to P4).

### Not filed

- "Damage is found only when it is restored" is not quite exact: damage that stops the list of migrations from being read shows
  as `unreadable`. The guide names that value in the same sentence, so nobody is misled.
- **Determinism** of the new tests, by structure: each has its own folder, the names' dates are fixed, nothing sleeps or races.
  The backup, restore, warning and in-app help suites also passed 10 of 10 runs, which alone rules out only a flake of about 3 in 10.

## Fifth pass

Date: 2026-12-22. Reviewed: `7927fc1d..13b54da0` (the `damage` helper in `Scripts/test-app.sh`, the scenario count in
`CLAUDE.md`, the sign-off and Ship docs). All four commits show a good signature. No `swift build`, `swift test` or script
run by me: a `git push` was running them in this worktree. The main session reports `backup` and `refusal` passing 2 of 2
with `trap '' PIPE`.

### Verdict

Cleared. The fix is right and complete, and nothing in the docs was found to say what the code doesn't do. No new findings
(nothing from C13 on; Must 0, Should 0, Nit 0). C11 and C12, both Nits, are as the fourth pass left them.

### The fix

The two pipelines, run on scratch files at page sizes 4096 and 16384, under the `C` and `en_US.UTF-8` locales:

| Pipeline | SIGPIPE default | SIGPIPE ignored |
|---|---|---|
| Old (`tr < /dev/zero \| dd`) | Ends (`tr` exits 141) | `tr` still running after 8 s; its process group killed by me |
| New (`head -c \| tr \| dd`) | Ends, 0 0 0 | Ends, 0 0 0 |

- **Ends by construction.** `head -c $size` is finite, so `tr` reaches end of input with or without the signal. That is
  also the determinism argument: nothing depends on timing or on a signal's disposition.
- **Same bytes as before.** The files the new pipeline wrote are identical to the old one's: exactly one page changed, at
  the page's offset, the rest and the file's length untouched.
- **Still fails the check.** On a library made from `test-app-v1-catalog.sql`, `integrity_check` is `ok` before and, after
  the new pipeline on `keyword`'s root page, "btreeInitPage() returns error code 11" under both locales. `maskRaster` was
  not tried (it needs a migrated catalog); its page gets the same bytes.
- **Nothing else like it.** No other endless producer feeds a consumer in `Scripts/test-app.sh`, `Scripts/hooks/pre-push`,
  `Scripts/ci-test-watchdog.sh` or the other scripts: the other early-exit pipelines (`build-app.sh`'s `grep -q` and
  `awk … exit`, `package-release.sh`'s `head -n 5`) all have producers that finish on their own.

### Checked and fine

- `CLAUDE.md`: "nine" matches `scenarios=(…)`; `README.md`'s nine names match it too.
- `README.md`, `docs/SCOPE.md` and the inventory row, read against `status.md` and `qa.md`: no claim found that the code
  doesn't bear out.
- What the page is filled with depends on the locale, in the old pipeline as in the new: `\245` is one byte 0xA5 under `C`
  and the two bytes 0xC2 0xA5, repeated, under a UTF-8 locale. Neither first byte is a b-tree page type, so both damage it.

### Not filed

- The helper's comment says SIGPIPE is ignored in "the pre-push hook"; the hook inherits that from what runs `git push` and
  doesn't set it. The commit message says it correctly.
- `README.md` says the nine scenarios take "about half a minute"; `status.md` and `qa.md` record 45 to 46 s.
