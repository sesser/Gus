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
