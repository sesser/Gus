# Catalog backup and integrity check before migrations: QA

Owner: qa-tester. Date: 2026-12-21. Step 4 of `docs/WORKFLOW.md`.
Tested: `feature/catalog-backup` at `d5c1bbc3`, on a MacBook Pro (Apple M4 Pro, 24 GB), macOS 27.3 (26C62), bundle linked with the
macOS 27.3 SDK.

## Verdict

**Passes; ready for the owner's sign-off.** Every criterion passed by test, and most also in the built bundle or with `photocli`.
One Nit (Q1, one sentence of the guide). Still open for a person: the alerts on screen, and first of all the launch alert's Help
button (P1), which nobody has seen work. Two points are for the owner to know before signing off: the clock rule (below) and the
wait before an update (AC21).

## Acceptance criteria

`B` is `CatalogBackupTests`, `R` is `CatalogRestoreTests`, `W` is `CatalogBackupWarningTests`, `H` is `InAppHelpTests`. I read each
test and saw it pass in the full run; none passes without the behavior it names, as far as reading shows. I broke no code
myself: `status.md` and `code-review.md` record that. S-numbers are under Scripts.

| AC | How | Evidence | Result |
|---|---|---|---|
| AC1 | Test, Script | B "AC1: the launch…", "AC1: photocli rate…". S1: a catalog one migration behind, with 6 photos; the copy has the old layout and a rating that was only in the `-wal` | Pass |
| AC2 | Test, Script | B "AC2: a new library…", "AC2: read commands…". S1: `query` and `--dry-run` make no `Backups` | Pass |
| AC3 | Test, Script | B "AC3" (both, 7 ages each). S2: none, 6 d 23 h, 7 d 5 s, 1 h ahead; a `photocli` write makes none. That no check runs is shown by the test only | Pass |
| AC4 | Test | W "AC4: while the weekly copy is held up…" | Pass |
| AC5 | Test, Script | B "AC5" (both). S6: the app killed in the middle of a copy; not listed, gone after the next launch | Pass |
| AC6 | Test | B "AC6" | Pass |
| AC7 | Test, Script | B "AC7". S2: the oldest unlocked copy goes; a locked copy, a replaced catalog and two files of a person's own stay | Pass |
| AC8 | Test | B "AC8" (both), "R6: a retry…" | Pass |
| AC9 | Test, Script | B "AC9, AC10", "AC9: … -wal…". S3: exit 66, `damagedCatalog`, catalog and copies byte for byte the same | Pass |
| AC10 | Test, Script | B "AC9, AC10". S3: the same with the header overwritten | Pass |
| AC11 | Test | W "AC11: what the alerts and warnings say…", "The launch refusals are one alert…". On screen: P1 to P3 | Pass |
| AC12 | Test, Script | B "AC12", W "AC12". S4: opened twice, a rating saved each time, warned each time, the 5 copies unchanged | Pass |
| AC13 | Test, Script | B "AC13". S3: exit 74 with "Permission denied", and on a disk with 120 KB left "No space left on device"; the update runs once the folder is writable | Pass |
| AC14 | Test, Script | W "AC14". S4: warning with "Permission denied"; the next launch makes the copy | Pass |
| AC15 | Test, Script | R "AC15" (5 states). S5: with the app open, and over a damaged, an empty and a missing catalog | Pass |
| AC16 | Test, Script | R "AC16, AC19" (5 states). S5: over changes in the `-wal`, a damaged page, a damaged header, an empty and a missing catalog; `libraryLocked` while the app runs | Pass |
| AC17 | Test, Script | R "AC17" (both). S5: damaged, newer, unknown, `../catalog.sqlite`, `./…`, `Backups/…`, a full path, `..`, an empty name: all refused, nothing changed | Pass |
| AC18 | Test, Script | R "AC18" (5 states × 7 steps, and killed at each). S6: 64 restores stopped with `kill -9` | Pass |
| AC19 | Test, Script | R "AC16, AC19", "AC19". S5: the replaced catalog kept byte for byte, listed, and restored again with its `-wal` change. That five later copies leave it is shown by the test only | Pass |
| AC20 | Test, Script | H, the "#395" tests; both Help Books build (59 and 3 topics). S7: the by-hand steps and their undo. In the Finder: P4 | Pass |
| AC21 | Read | `status.md` has the times: 1.2 s for 100,000 photos (126 MB); 4.1 s for 1.19 GB, perhaps 6 to 7 s from disk. My own run on a 67 MB catalog: 0.63 s for a whole `photocli rate` with the update, which fits | Pass |

**AC21, for the owner:** the PRD brings this back before sign-off if it is "more than a few seconds". It is for a catalog of over 1 GB.

**Runs.** `swift test`: exit 0, 2216 tests in 275 suites (131.8 s) with the 1 known issue (#346), and 100 tests in 17 suites (9.8 s).
`Scripts/build-app.sh all`: exit 0. `Scripts/test-app.sh`: 9 of 9 scenarios (46 s).

## Copies dated ahead of the Mac's clock (R2, with the owner; not a finding)

What the bundle does, as built:

- **All 5 copies dated ahead, an update pending** (the Mac's clock is behind). The launch makes the before-update copy, updates the
  catalog, then about one second later makes a weekly copy of the *updated* catalog and deletes the before-update one. After that
  one launch there is **no copy from before the update**.
- **One copy dated 3 days ahead** (the clock was ahead once), 3 ordinary copies, an update pending. Every launch makes another
  weekly copy. The before-update copy was there after launches 1 to 3 and **gone at launch 4**, with all the ordinary earlier copies.

With no copy dated ahead, neither happens.

## Findings

| # | Severity | Finding |
|---|---|---|
| Q1 | Nit (fix or drop) | The guide's Scripting chapter says `usable` means "whether this `photocli` can restore it". A copy whose data is damaged but whose list of migrations can be read is listed `usable: true`. |

**Q1.** Steps: overwrite the page where the `keyword` table begins in a copy; `photocli backup list`; `photocli backup restore` of that
copy. Expected, by the guide: `usable: false`, or a sentence saying that damage isn't looked for. Actual: `usable: true`, then
`damagedBackup`, nothing changed. The command does what R13 asks (current, older or newer), so only the text is off. For example:
"`usable`: whether this `photocli` can restore a copy of that `schema`; damage is found only when it is restored."

## Scripts

All on scratch libraries (six `photobench` JPEGs), with a copy of the bundle under its own identifier, never activated, always with
`--library-root`. `$APP` is the copy's executable, `$L` the library. "One migration behind" is a real library put back to v17:
`DROP TABLE remotePublication; DROP TABLE remotePublishSettings; DELETE FROM grdb_migrations WHERE identifier='v18';`.

- **S1, an update.** `$APP --library-root $L --debug-script "await grid; expect items 6; wait 2; print messages; quit"`: exit 0,
  one `…-before-update.sqlite` with 17 migrations, integrity `ok`, 6 photos; the catalog has 18. A second launch adds nothing.
  `photocli rate --version 2 --rating 3` on another, with photo 1 rated 5 only in the `-wal`: the copy has that rating.
- **S2, weekly and pruning.** The same launch after renaming and dating the copy. Pruning: 5 weekly copies of 8 to 12 days, a locked
  before-update copy of 40 days, a replaced catalog, `notes.txt` and `my own copy.sqlite`; only the 12-day copy went.
- **S3, refusals.** `$APP --library-root $L --debug-script "quit"`, then `photocli rate`, then checksums. A damaged page or header:
  66. `Backups` with mode 555, or a disk image with 120 KB left: 74, the catalog unchanged. The refusal leaves only `library.lock` and
  SQLite's `-shm` and empty `-wal`.
- **S4, damage found weekly.** `await grid; expect items 6; await keyboard; wait 2; focus IMG_00002; key 3; expect rating IMG_00002 3;
  await writes; print messages; quit` with `maskRaster`'s page overwritten and copies of 8 to 12 days: exit 0, the line on standard error and the
  Library Backup warning, both times. Without copies the warning says there is none to restore.
- **S5, `photocli backup list` and `backup restore`.** As in the table. With `catalog.sqlite` a link: the update and the restore reach
  the file it points to, the link stays, the copies are in the library's own `Backups`.
- **S6, kills.** A 67 MB catalog with a rating only in its `-wal`; a restore takes about 0.35 s. 40 kills 10 ms apart and 24 around the
  swap, a new library each time. 56 left the old catalog with its rating, 8 the copy; all passed the integrity check. After
  the first 40, running the restore again worked every time and left nothing behind. The app killed at 7 moments of an update: 4 before
  it (17 migrations, no finished new copy), 3 after it (18 migrations, a finished copy); never updated without one.
- **S7, the guide's steps 1 to 7, as file operations.** Restored: the later ratings gone, 6 photos, the app writes to it. The undo:
  both later ratings back, one of which was only in the `-wal`. No step is wrong or missing. A locked copy pasted
  without unlocking doesn't open, as step 5 warns; unlocked, it does. A missing catalog with copies present opens an empty library
  and leaves the copies (ruling 10).
- **Help Book.** `data-locations.html` in the built library book has all the new text, the real folder name in step 2, and
  nothing about `photocli`.

## For a person

Four checks, P1 first. Run each block on its own, in this order. They use a copy of the app and four small libraries in
`~/gus-395-qa`; your library and preferences are not touched. The copy's Help Book has a name of its own, because the installed app
has a book with the same name and version, and Help could show that older page instead.

**Set up**

```bash
cd /Users/randy/Projects/Gus/.claude/worktrees/catalog-backup
```

```bash
Scripts/build-app.sh
```

```bash
mkdir -p ~/gus-395-qa
```

```bash
cp -R build/Gus.app ~/gus-395-qa/Gus.app
```

```bash
plutil -replace CFBundleIdentifier -string me.sesser.gus.qa395 ~/gus-395-qa/Gus.app/Contents/Info.plist
```

```bash
plutil -replace CFBundleHelpBookName -string me.sesser.gus.qa395.help ~/gus-395-qa/Gus.app/Contents/Info.plist
```

```bash
plutil -replace CFBundleIdentifier -string me.sesser.gus.qa395.help ~/gus-395-qa/Gus.app/Contents/Resources/Help.help/Contents/Info.plist
```

```bash
codesign --force --deep --sign - ~/gus-395-qa/Gus.app
```

```bash
swift run photobench generate --output ~/gus-395-qa/photos --jpeg 6 --dng 0 --heic 0 --jpeg-size 1200x800
```

```bash
swift run photobench import --library-root ~/gus-395-qa/weekly --source ~/gus-395-qa/photos --imageio
```

```bash
mkdir -p ~/gus-395-qa/weekly/Library/Backups
```

```bash
sqlite3 ~/gus-395-qa/weekly/Library/catalog.sqlite "VACUUM INTO '$HOME/gus-395-qa/weekly/Library/Backups/catalog-2026-12-01-120000-weekly.sqlite'"
```

```bash
cp -R ~/gus-395-qa/weekly ~/gus-395-qa/damaged
```

```bash
cp -R ~/gus-395-qa/weekly ~/gus-395-qa/hand
```

```bash
dd if=/dev/zero of="$HOME/gus-395-qa/damaged/Library/catalog.sqlite" bs=100 count=1 conv=notrunc
```

```bash
dd if=/dev/zero of="$HOME/gus-395-qa/weekly/Library/catalog.sqlite" bs=4096 count=1 conv=notrunc seek=$(( $(sqlite3 ~/gus-395-qa/weekly/Library/catalog.sqlite "SELECT rootpage FROM sqlite_master WHERE name='maskRaster'") - 1 ))
```

```bash
mkdir -p ~/gus-395-qa/nocopy/Library/Backups
```

```bash
sqlite3 ~/gus-395-qa/nocopy/Library/catalog.sqlite < Scripts/test-app-v1-catalog.sql
```

```bash
chmod 555 ~/gus-395-qa/nocopy/Library/Backups
```

**P1 (M1; decides EQ1). The launch alert's Help button.**

```bash
open -n ~/gus-395-qa/Gus.app --args --library-root ~/gus-395-qa/damaged
```

Expect "Can't Open the Library", naming a backup copy from Dec 1, 2026, with Quit and a Help button. Press Help: Help opens at
**Data locations**, with "Restoring a copy in the Finder" further down. Press Quit: Help stays open. The book's contents page is
acceptable; nothing, or an error page, is not (the designer has already ruled what to do then, in `review.md`).

**P2 (M2). The library window's alert.**

```bash
open -n ~/gus-395-qa/Gus.app --args --library-root ~/gus-395-qa/weekly
```

Expect the library with 6 photos and, after a moment, "The library's catalog is damaged." with OK and a Help button that opens the same
page. After OK, Activity has a Library Backup warning. Quit the app. (M2's second half, the alert waiting for an open sheet, can't be
tried by hand here: the check of so small a library ends before you could open one. W "The damage alert waits…" covers the rule.)

**P3 (M3). The other two launch alerts.** Nothing is cut off, and the text reads well.

```bash
open -n ~/gus-395-qa/Gus.app --args --library-root ~/gus-395-qa/nocopy
```

Expect "…couldn't make a backup copy first (Permission denied)…" with Quit and **no** Help button.

```bash
mv ~/gus-395-qa/damaged/Library/Backups ~/gus-395-qa/moved-backups
```

```bash
open -n ~/gus-395-qa/Gus.app --args --library-root ~/gus-395-qa/damaged
```

Expect "…there is no backup copy of it…", naming the folder `~/gus-395-qa/damaged/Library`, with a Help button.

**P4 (M4; AC20). The guide's steps in the Finder.**

```bash
open -n ~/gus-395-qa/Gus.app --args --library-root ~/gus-395-qa/hand
```

Give a photo 5 stars, then follow steps 1 to 7 of Restoring a copy in the Finder (in Help from P1), with
`~/gus-395-qa/hand/Library` as the folder in step 2. **In step 6 use the command above again, never a double-click.** Expect the
photo without its stars. Then undo it as step 7 says: the stars are back. Look for a menu name or a step that doesn't match what you see.

**Clean up** (quit the test copy first)

```bash
rm -rf ~/gus-395-qa
```

```bash
defaults delete me.sesser.gus.qa395
```

```bash
rm -f ~/Library/Preferences/me.sesser.gus.qa395.plist
```

## Not verified

- Anything on screen in the alerts, and Help opening (P1 to P3); clicks in the Finder (P4).
- A real power cut, and a library on a network volume.
- Going back to an actual older release after a restore: only that the restored copy keeps its old layout.

## Not filed

- After an update that keeps the version number, Help can go on showing the old page (a known limit, `docs/features/in-app-help/qa.md`,
  P8). The installed app and this build are both 0.2.0, and the installed book has nothing about backup copies. A release with
  a new version number should not be affected.
- When the library can't be opened for another reason (a locked `catalog.sqlite`), a scripted launch never ends, because the script
  starts only with the library: by reading, as before this branch, and `Scripts/test-app.sh` has a time limit.
- On a completely full disk with no `library.lock` yet, the app refuses with status 73 and `photocli` gives a raw "unavailable(errno: 28)":
  the lock's message from #392; nothing is changed.

## Follow-up

None yet.

## Second pass

Fresh tester, 2026-12-21. Tested: `feature/catalog-backup` at `0b32ca69`, same Mac, macOS 27.3 (26C62), bundle linked with the macOS
27.3 SDK. Changed since the first pass: `cb72df36` (S1, the security review's finding) and `1587b225` (Q1).

### Verdict

**Passes; ready for the owner's sign-off.** S1 and Q1 are fixed, no new findings. P1 to P4 are still open, and the list above stands.

### Runs

| What | Result |
|---|---|
| `swift test` | Exit 0: 2219 tests in 275 suites (128.5 s) with the 1 known issue (#346), and 100 in 17 suites (9.4 s) |
| `Scripts/build-app.sh all` | Exit 0; Help Books of 59 and 3 topics |
| `Scripts/test-app.sh --bundle build/Gus.app` | 9 passed, 0 failed (45 s), on that bundle |

The acceptance criteria stand as in the first pass: their tests are in the run above, and the scripted checks below repeat part of
AC1, AC3, AC9, AC10, AC12, AC13, AC15 to AC17, AC19 and AC20.

### Fixes

| # | State | Evidence |
|---|---|---|
| S1 | Fixed | The cases below. The same script on `photocli` built from `23f79de7`, without the fix, fails 17 checks; on this build, none |
| Q1 | Fixed | The guide and `photocli help` agree with what `backup list` and `backup restore` do (below) |

**S1, with `photocli`.** Compared before and after each command: the outside folder's files, with their bytes, mode, flags, inode and
date. Run with the outside file at mode 444 and again at 644. It was unchanged every time, no staging folder was left, and
`Library/catalog.sqlite` was a regular file.

| In `Backups` | `backup list` | `backup restore` |
|---|---|---|
| `-replaced` folder, `catalog.sqlite` a link to a valid catalog (with and without a `-wal`), another SQLite file, a text file, nothing | Not listed | `backupNotFound`, library unchanged |
| The `-replaced` folder itself a link; a weekly copy that is a link | Not listed | `backupNotFound` |
| `-wal` a link to that catalog's own `-wal` | Listed | Restored with the changes in the `-wal` (444: see Not filed) |
| `-wal` a link to another catalog, another SQLite file, nothing | Listed | Restored without it: SQLite ignores what isn't its log (the first two at 444: `writeFailed`) |
| `-journal` or `-shm` a link to another file | Listed | Restored without it (`-journal` at 444: `unreadable`, then `writeFailed`) |
| A weekly copy with a linked `-wal` beside it; a hard link to an outside file | Listed | Restored (the first at 444: `writeFailed`) |

A later `photocli rate` changed only the library. A link in the place of the staging folder, or of the hidden name of an unfinished
copy (for a restore and for an update), was removed or passed over, and the locked files behind the first stayed locked.

To repeat the main case, with `$S` a folder holding a scratch library `lib` and `$CLI` the path of `photocli`:

```
R=$S/lib/Library/Backups/catalog-2026-12-10-120000-replaced
mkdir -p $S/outside $R
sqlite3 $S/lib/Library/catalog.sqlite "VACUUM INTO '$S/outside/ext.sqlite'"
chmod 444 $S/outside/ext.sqlite
ln -s $S/outside/ext.sqlite $R/catalog.sqlite
$CLI backup list --library-root $S/lib
$CLI backup restore ${R:t} --library-root $S/lib
stat -f '%Sp %N' $S/outside/ext.sqlite; stat -f %HT $S/lib/Library/catalog.sqlite
```

Here: an empty list, `backupNotFound`, `-r--r--r--`, `Regular File`. Without the fix: listed as usable, restored, `-rw-r--r--`,
`Symbolic Link`.

**What has to keep working.** Restoring a weekly copy over a catalog with a change only in its `-wal`, then restoring the replaced
catalog it kept: the change is back, the kept files are byte for byte the old ones, the copy is unchanged, the library can be
written and nothing is left behind. Six ways, all passed: plain; `catalog.sqlite` a link; `Backups` a link; both; the copy and the
kept files locked in the Finder's way; locked with both links. The links stay links.

**Q1.** `backup list`, then a restore of each:

| Copy | `schema` | `usable` | Restore |
|---|---|---|---|
| Sound | `current` | true | Restored |
| One migration behind | `older` | true | Restored, still `older` |
| With an unknown migration | `newer` | false | `incompatibleBackup` |
| A damaged page | `current` | true | `damagedBackup` |
| A damaged header | `unreadable` | false | `damagedBackup` |

That is what the guide's Scripting chapter and `photocli help` now say. The chapter is marked `not-in-book`, so the sentence isn't in
the built Help Book, as intended; the book's Data locations page has the by-hand steps and doesn't mention `photocli`.

### The bundle again

A copy with its own identifier, its executable run directly with `--library-root` and `--debug-script`, never activated.

- **Update:** exit 0, one `…-before-update.sqlite` with 17 migrations, integrity `ok`, 6 photos; the catalog has 18. A second launch adds none.
- **Damaged header:** 66 with one copy and with none, the number named; `photocli rate`: `damagedCatalog`. With one copy I compared the
  files: the catalog and the copy are unchanged.
- **`Backups` not writable, an update pending:** 74, "Permission denied", the catalog unchanged.
- **Weekly:** a library with no copy gets one; the next launch adds none. Damaged, with an old copy: exit 0, the line on standard error
  and the Library Backup warning, no copy added.
- **The guide's steps as file operations:** 5 stars gone after the restore, back after the undo.

### For a person: the first pass's list stands

P1 to P4 above are unchanged; nothing on screen changed since. I ran the set-up commands from `mkdir` to `chmod`, with only the
folder and the identifier replaced, and the folder's clean-up: all worked, and the four libraries behave as P1 to P4 say when
launched with a script. Not run: the `open` lines, and what they show. Two things to know:

- **P4:** the first launch of `hand` also makes a weekly copy, so `Backups` has two. Either will do: both are from before the stars.
- `~/Library/Preferences/me.sesser.gus.qa395.plist` is already there, from before this pass. The clean-up removes it.

### Not verified

- P1 to P4: the alerts on screen, the Help button, clicks in the Finder.
- The first pass's kill tests (S6), the nearly full disk, pruning and AC21's times were not repeated in the bundle or by hand; their
  tests passed.

### Not filed

- A copy or replaced catalog whose `-wal` or `-journal` is read-only can't be restored (`writeFailed`; for a `-wal`, "Read-only file system"):
  the restore makes only the catalog file writable. Nothing is changed, and only files altered by hand get there.

## Owner sign-off (2026-12-22)

The owner signed off on #395 after being given the hand checks P1 to P4 (set up in `~/gus-395-qa`), and reported no
problem. No result was given for each check.

Rulings given with the sign-off:

- **The weekly rule stays as built (RI-1).** A newest copy dated in the future counts as due. Known limit: on a Mac whose
  clock is behind the copies' dates, the copy made before an update is pruned in the same launch; after a launch with the
  clock ahead, later launches each make a copy until the future-dated one is the only older copy left.
- **AC21.** The wait before an update (1.2 s for 100,000 photos; 4 to 7 s for a 1.19 GB catalog) was put to the owner
  with the sign-off and accepted.

Not checked by anyone: opening a restored copy in an actual older release, a real power cut, a library on a network
volume.
