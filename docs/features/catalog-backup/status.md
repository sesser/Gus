Issue: #395 · Complexity: Hard

# Catalog backup and integrity check before migrations: status

Owner: swift-macos-engineer. Spec: the issue's body (PRD, approved 2026-12-21) and `design.md`.
Branch `feature/catalog-backup`, cut from `develop` at `8b3d1246`.

**Status: Done.** Everything in the spec is built and every criterion has passed its tests. The owner signed off on
2026-12-22 after being given the hand checks (`qa.md`, P1 to P4) and reported no problem; no result for each check was
given, so EQ1 (the launch alert's Help button) is recorded as not reported wrong, not as seen by the main session.

States: Not started · In progress · Done · Blocked · Deferred.

## What was built

- `Sources/PhotoCore/Catalog/Backup/`: `CatalogBackups` (when a copy is due, making, checking, listing and
  thinning them), `CatalogBackup` (names, kinds, dates, the refusals' values, the tests' seam),
  `CatalogRestore` (the restore), `CatalogFile` (one catalog file as SQLite and the file system see it).
- `Catalog.open(at:)` calls `CatalogBackups.prepareForOpening` before it opens the catalog for writing. It is the
  only place that migrates, so the app, every `photocli` write and `photobench` are covered by one call.
- `LibraryOpening`: two refusals, `damagedCatalog` and `backupFailed`; `AppLauncher` shows their alerts.
- `Sources/PhotoApp/Model/WeeklyBackup.swift`: the weekly run after the library has loaded, on a background
  thread, and its warnings. `CatalogBackupText.swift`: every text of design §2 to §4.
- `photocli backup list` and `photocli backup restore <name>` (`Commands/BackupCommands.swift`).
- `Sources/PhotoUI/Help/LibraryHelp.swift`: the Help button's action.
- The user guide: Data locations, Development options, Scripting. `Scripts/test-app.sh`: a `backup` scenario.

No migration, no dependency, no pipeline version bump, no golden touched.

## Decisions

**Copy method: SQLite's online backup** (GRDB's `backup(to:)`), from a read-only connection of its own, in one
step, so it is one read transaction: everything committed when it began, the `-wal` included, while the app goes on
writing. Then `PRAGMA journal_mode = DELETE` on the copy makes it one file (the copied header says write-ahead
logging), the full check runs on it, and only then does it get its name; until then it is a hidden `.….partial`.
Not `VACUUM INTO`: it renumbers the rows of tables without an integer key, does more work, and GRDB runs it on the
writer.

**The restore (R17).** A catalog is up to two files and no file system swaps two at once, so the old one is first
made one file: (1) the copy is staged in a hidden folder beside the catalog and checked there; (2) the catalog and its
`-wal` are copied to `Backups/…-replaced` and flushed; (3) SQLite folds the `-wal` into the old catalog and leaves
write-ahead logging; (4) one `rename` puts the staged file in its place. Stopped before 4 the library has its old
catalog, after it the copy. A catalog SQLite can't open at all skips 3: its `-wal` is moved aside just before 4 and
back if 4 fails. A kill in that instant leaves the unopenable catalog without its `-wal`, which is in the replaced
folder; nothing readable is lost.

- *Linked catalog:* the file the link points to is replaced, with the side files SQLite keeps there. The link stays.
- *A `photocli` read under way* makes step 3 fail (it needs the only connection), after SQLite's 5 s wait: the
  restore is refused with `libraryLocked` and nothing changed. A read that opens the old catalog between 3 and 4 gets
  an error at its next query (`SQLITE_IOERR_VNODE`: macOS's SQLite sees the file was replaced). A read gives the old
  catalog, the new one or an error, never a mix.
- A restore killed between 2 and 4 can leave an extra "replaced" folder. It is a true copy of the catalog in place.

**R6** compares contents, not bytes (GRDB makes and drops a table on every open): the same schema and the same rows
by row id. A retry relies on the newest copy, or on the newest not dated in the future, if it is a before-update copy that holds
this catalog and passes its check again. Never on one with newer copies in front of it: it could be pruned next.

**Pruning (R5)** never deletes the copy just made: it stays with the 4 newest others.

**Names, codes, statuses.** `backup.list`, `backup.restore`; codes `damagedCatalog`, `backupFailed`,
`damagedBackup`, `incompatibleBackup`, `backupNotFound`, and the existing `libraryLocked`, `libraryNotFound`,
`writeFailed`. App exit statuses: **66** (`EX_NOINPUT`) damaged, **74** (`EX_IOERR`) no copy before an update.
`backup restore` is the one write that needs no catalog (`CommandSpec.needsCatalog`).

**EQ1, EQ2.** Not settled: it has not been tried. Opening Help takes the keyboard, and the Mac was in use the whole time, so
a stand-alone trial (an alert before `run()`, its Help button pressed by code) waited over 35 minutes for five idle
ones and was stopped. What is built: `AHGotoPage` with the topic's page, `data-locations.html`, and
`NSApp.showHelp(nil)`, the contents page, if that request can't be sent. `AHGotoPage` is not deprecated, and its result
says only that the request went to Help Viewer. It needs no change to `HelpBook`. The other way,
`NSHelpManager.openHelpAnchor`, needs an anchor in the page, which changes that page's entry in the search index
(`/x.html` becomes `/x.html#x`), and reports no failure. If P2 finds that nothing opens, A goes back to the designer.

**EQ3.** Practical, and done: a zero-byte `catalog.sqlite` is refused as damaged when there are copies, and created
as today when there are none. A *missing* one still starts an empty library (OQ1 below; nothing was built for it).

**EQ4.** A `--benchmark-scroll` launch runs neither the weekly check nor the copy (it quits when the benchmark ends,
so there is no "after"). Checked by a benchmark launch on a scratch library: exit 0, no `Backups` folder.

**Seams for tests.** `CatalogBackupStep.onStep`, a task-local called as each step begins (throw to fail it, wait to
hold it, copy the folder to see what a kill leaves); `now:` on `LibraryOpening.open`, `makeWeeklyCopyIfDue`,
`makeWeeklyBackup` and `restore`; `CatalogSchema.extraMigrations`, a task-local for a migration that fails.

**A changed test.** `InAppHelpTests` AC7 (#in-app-help) allowed the product name on the contents page only. Design §8
puts `‹app name›` in step 2's path, so the test now also allows exactly that path on the Data locations page, and
checks that it comes from the build value.

## Acceptance criteria

`B` is `CatalogBackupTests`, `R` is `CatalogRestoreTests`, `W` is `CatalogBackupWarningTests` (PhotoAppTests), `H` is
`InAppHelpTests`, `S` is `Scripts/test-app.sh backup`.

| AC | State | Checked by |
|---|---|---|
| AC1 | Done | B "AC1: the launch…", "AC1: photocli rate…" (rows only in the `-wal`); S |
| AC2 | Done | B "AC2: a new library…", "AC2: read commands…" |
| AC3 | Done | B "AC3: a weekly copy is made when…" and "AC3: … photocli writes…", 7 ages each |
| AC4 | Done | W "AC4: while the weekly copy is held up…" (held before its first page, off the main thread) |
| AC5 | Done | B "AC5: a copy cut short…" at 3 steps, "AC5: a copy that fails…"; by hand: a `kill -9` 0.3 s into a 1.19 GB copy (Runs) |
| AC6 | Done | B "AC6: …" (opened alone in a folder that can't be written; brand scan of every name) |
| AC7 | Done | B "AC7: …" (failed at 5 steps, 6 foreign files and a folder named like a copy) |
| AC8 | Done | B "AC8: a migration that fails…", "AC8: nor with a copy dated in the future" (10 opens each) |
| AC9 | Done | B "AC9, AC10: …", "AC9: … -wal is unchanged too"; S (exit 66, bytes compared) |
| AC10 | Done | B "AC9, AC10: …" with the header overwritten |
| AC11 | Done | W "AC11: what the alerts and warnings say…" |
| AC12 | Done | B "AC12: …" (a damaged page), W "AC12: …"; S (opens, exit 0, warning in Activity and on standard error) |
| AC13 | Done | B "AC13: …"; S (exit 74) |
| AC14 | Done | W "AC14: …" |
| AC15 | Done | R "AC15: …" with 5 states of the catalog, the lock held, bytes of the whole folder compared |
| AC16 | Done | R "AC16, AC19: …" with the same 5 states |
| AC17 | Done | R "AC17: a damaged, a newer…", "AC17: a copy from an older build…" |
| AC18 | Done | R "AC18: a restore that fails…" (5 states × 7 steps), "AC18: a restore killed…" (the folder as it is at each step) |
| AC19 | Done | R "AC16, AC19: …", "AC19: the replaced catalog…" |
| AC20 | Done | H, the four "#395" tests; `Scripts/build-app.sh all`; the by-hand steps followed (Runs) |
| AC21 | Done | below |

**The tests fail without the code.** Each line of code was broken on its own, `CatalogBackupTests` and
`CatalogRestoreTests` run, and the code put back:

| Broken | Fails |
|---|---|
| AC1: no copy before a migration | both AC1 tests, AC6, AC8, AC13, R6 |
| AC1: the file copied without its `-wal` | both AC1 tests, AC3, AC8 |
| AC9: no check before a migration | "AC9, AC10" |
| AC16: the old `-wal` left in place | "AC16, AC19", AC17 (older), both AC18 tests, linked catalog, reader |
| AC18: the old catalog removed before the swap | both AC18 tests |
| AC18: side files not put back | "AC18: a restore that fails" |
| R6: a retry always copies | AC8, R6, AC17 (older) |
| AC19: the `-wal` not kept | AC19, "AC16, AC19", AC18 (killed), linked catalog |

No test sleeps or depends on timing: the clock is a parameter, and AC4 holds the copy on a semaphore the test opens.

## AC21: how long it takes

Apple M4 Pro, internal SSD, the app's own code (`PhotoCore` is compiled optimized in every build). Three runs each.

| Catalog | Check | Copy | Check of the copy | Before an update | Weekly, in the background | A retry (R6) |
|---|---|---|---|---|---|---|
| 100,000 photos, 126 MB | 0.52–0.54 s | 0.16 s | 0.51–0.53 s | **1.20–1.23 s** | 1.2 s (first run 1.8 s) | 1.2 s |
| 100,000 photos, 500,000 history entries, 833,340 keyword links, 1.19 GB | 1.45–1.46 s | 1.18 s | 1.45–1.48 s | **4.1 s** | 4.1 s (first run 6.4 s) | 3.6 s |

The first run read part of the file from the disk; the others found it in memory. A launch after an update may be
like the first: up to about 2 s for the first catalog and 6 to 7 s for the second, before any window appears.
An ordinary launch, with nothing due, opens either in under 4 ms and checks nothing. A restore: 1.0 s and 4.2 s.

## Runs

- Baseline: `swift build` at `0f1c249f` passed. The suite was not run before the change.
- `swift test`: exit 0. 2219 tests in 275 suites passed in 135.0 s,
  with the 1 known issue (#346); 100 tests in 17 suites (PhotoAppTests) in 9.9 s. (Before the review: 2210 and 100.)
- Xcode 26.3: `DEVELOPER_DIR=/Applications/Xcode_26.3.app/Contents/Developer swift build --build-tests --scratch-path
  .build-xcode26.3` exits 0. Its two warnings are in files this branch doesn't touch (`SmartAlbumTests`,
  `VirtualCopiesTests`).
- `Scripts/build-app.sh all`: exit 0; 59 topics in the library's book, 3 in the importer's.
- `Scripts/test-app.sh`: 9 scenarios passed, 0 failed (46 s), `backup` in 7.4 s. After the last fixes (S1, Q1), with a new
  bundle: `backup` and `refusal` passed (13 s); the others were not run again.
- By hand, on a scratch library with its own bundle identifier: a weekly copy made; a photo rated 5 afterward, whose
  change was still in the `-wal` after the app quit; steps 1 to 6 (file operations in the shell, not clicks in the
  Finder): the photo unrated again; step 7's undo: rated 5 again; `backup restore` of the same copy, then `backup list`
  with the replaced catalog in it.
- By hand: the app killed (`kill -9`) 0.3 s into copying the 1.19 GB catalog. Left: a 279 MB `.partial` and its
  journal. `backup list` showed no copy. The next launch made a complete one and both files were gone.

## For a person to check

These need eyes on the app; none was seen by me.

- P1. The launch alerts (damaged with copies, damaged without, no copy before an update): layout, line breaks, the
  Help button on the first two only. After `Scripts/test-app.sh --keep backup`, the kept folder's `damaged` library
  shows the second and, with its `Backups` folder made read-only, `nocopy` the third.
- P2. **First, and the one that decides EQ1.** Open a damaged library that has a copy, and press the alert's Help button.
  Expected: Help opens at Data locations and stays after Quit. Its contents page is acceptable; nothing is not. Then the
  same button on the library window's alert (P3).
- P3. The library window's alert: it comes up by itself after the weekly check, waits for an open sheet, and has OK and
  the Help button. Activity's Library Backup rows.
- P4. The guide's by-hand steps in the Finder itself (menu names, pasting, renaming).

## Open questions

- **OQ1: ruled by the owner, leave as today.** A missing `catalog.sqlite` with copies present starts an empty library.
- **RI-1 (product manager).** R2 says a newest copy dated in the future counts as due. After one launch with the
  Mac's clock set ahead, every later launch finds a "future" newest copy and makes another, and the future one is never
  the oldest, so within 5 launches the other good copies are gone and only today's remain. Built as written.
  Suggested rule: due when no copy is dated within the past 7 days. **Ruled by the owner, 2026-12-22: keep the rule as
  built.** What follows is a known limit.
  The same rule decides what a clock that is *behind* the copies' dates does. The update makes its before-update copy and
  keeps it (C1), but the weekly check at the end of **the same launch** sees a "future" newest copy, copies the updated
  catalog, and prunes the before-update copy as the oldest of the others. So in the app that copy lasts seconds; after a
  `photocli` write that updates, until the app's next launch. The suggested rule keeps it at least a week. (The code
  review ran this: `code-review.md`, second pass.)
- **DQ-1, DQ-2: answered in the design review.** The "another command is reading" text and leaving the note about
  replaced catalogs out of the in-app book are approved as built; the failed-restore text is D3 below.

## Review findings

Code review, first pass (`code-review.md`, `961cb678`). Each fix was undone on its own and its test then failed.

| # | State | What changed | Test |
|---|---|---|---|
| C1 | Fixed | `removeOldCopies(keeping:)`: the copy just made is never pruned; the 4 newest others stay | B "With the clock behind the 5 copies' dates…" (before an update, and weekly) |
| C2 | Fixed | `reliesOnEarlierCopy`: every before-update copy is asked, not only the newest copy by date | B "AC8: nor with a copy dated in the future" (the future one weekly, and before-update) |
| C3 | Fixed | `CatalogFile.copy` clears the locked and append-only flags of what it writes; a leftover staging folder's files are unlocked before it is deleted. The copy in `Backups` stays locked | R "A copy locked in the Finder…" (fails without either half) |
| C4 | Fixed | The kept folder is deleted only when every side file was put back | R "A -wal that can't be put back…" |

Code review, second pass (`0afc3ccf`): C1 to C4 confirmed. Each fix below, and C2's again, was undone on its own and its
test then failed.

| # | State | What changed | Test |
|---|---|---|---|
| C5 | Fixed | `reliesOnEarlierCopy` asks only the newest copy and the newest not dated in the future, no longer any older one | R "An old copy restored and opened by a newer version…" (newest weekly 2 and 8 days old, and the weekly copies of four weeks after) |
| C6 | Fixed | `CatalogBackups.all` lists the folder a linked `Backups` points to | B "Backups may be a link to a folder…" (update, weekly, list, prune, restore, the damaged refusal's count) |
| C7 | Fixed | Test only | B "R6: a retry relies on the copy…" now also damages an index page, which only the check finds |
| C8 | Fixed | RI-1's text above | |

Security review (read-only) and QA, first pass (`qa.md`: passed). S1 was reproduced in a test first; each of its three
parts was then undone on its own and its test failed.

| # | State | What changed | Test |
|---|---|---|---|
| S1 (Low) | Fixed | A `-replaced` folder made by hand, whose `catalog.sqlite` is a link: the restore changed the linked file's mode and contents, even when it then refused the copy. Now `CatalogBackups.all` lists a replaced catalog only when the file in it is a regular one (`lstat`), and `CatalogFile.copy` copies what a link points to, never the link, and refuses anything but a file | R "A replaced catalog that is a link…" (current and newer: `backupNotFound`, nothing changed), "A replaced catalog whose -wal is a link…" |
| S1, guard | Fixed | A link in the staging folder's place is removed, not followed | R "A link in the staging folder's place…" |
| Q1 (Nit) | Fixed | Guide, Scripting: `usable` is about the copy's `schema`; damage is found only on restoring. The same in `photocli help` | |

Design review (`review.md`, `032c0f62`): pass with changes, all made with the designer's text.

| # | State | What changed |
|---|---|---|
| D1 | Fixed | Guide: a copy locked in the Finder stays beyond the 5 (**How many**), and a pasted one has to be unlocked (**Step 5**) |
| D2 | Fixed | Guide, **Step 7**: undoing a restore copies all the files in "Old catalog" back |
| D3 | Fixed | A failed restore ends "The library is as it was."; the same in the guide's Scripting chapter |
| D4 | Fixed | The comments of "Can't Open the Library" and "Quit" name the two new refusals, in the catalog and at every use |

**Known exception to R5, approved by the designer:** a copy the person locked in the Finder is never deleted, so `Backups`
can hold more than 5. The app doesn't override a lock a person set.

## README

- `Scripts/test-app.sh` has nine scenarios, not eight; add `backup` to the list.

## Proposed text

**`docs/SCOPE.md`**, after "Library lock and catalog opening":

> Catalog backups (`docs/features/catalog-backup/`, issue #395): the app keeps the newest 5 copies of the catalog in
> `Library/Backups`, each one self-contained file that passed SQLite's full integrity check. One is made before any
> migration (also by `photocli`'s write commands), and one at launch, in the background, when the newest is more than 7
> days old. A damaged catalog with a migration pending, or one SQLite can't read, is refused unchanged (exit 66,
> `damagedCatalog`); so is a migration whose copy can't be made (74, `backupFailed`). Damage the weekly check finds
> is an alert on the library window and an Activity warning at each launch; a weekly copy that fails is an Activity
> warning. `photocli backup list` and `backup restore <name>` list and restore copies; the replaced catalog is kept in
> `Backups` and never deleted by the app. Known limits: copies are on the library's disk and hold the catalog only; an
> app left running makes no weekly copy; an ordinary launch checks nothing, so damage can go unnoticed for a week;
> there is no restore in the app (the user guide has steps for the Finder); a missing `catalog.sqlite` still starts an
> empty library.

**`CLAUDE.md`**: under Commands, "six scenarios" becomes "nine scenarios"; `photocli`'s list of write commands gains
`backup restore`. Under Architecture rules, Catalog: "Only `Catalog.open` migrates, after `CatalogBackups` has checked
and copied the catalog; nothing else may run the migrator on a library. Never open and close a plain file descriptor on
the catalog while the app has it open: that drops SQLite's locks."

## Follow-ups

**Not filed:** `photobench` takes no library lock, as before, though opening an older library with it now also makes a copy.
