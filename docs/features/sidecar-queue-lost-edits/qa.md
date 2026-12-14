# Sidecar queue loses edits: QA

Owner: qa-tester. Date: 2026-12-14. Step 4 of `docs/WORKFLOW.md`.
Tested: `bug/sidecar-queue-lost-edits` at `47940b1` (source identical to `c9b9dab`: `47940b1` changes only
`code-review.md`), on an Apple M4 Pro, macOS 27.2.1 (26B131), executable linked against SDK 27.2
(`vtool -show-build`).

## Verdict

Passes. Every item of the Bug section and of the issue's Expected list is covered by a unit test that fails on
`develop` (`047982f`) and passes on the branch, and the part the app's debug script can reach (a failed write is
reported once per run, stays queued, and is written by the next run) behaves as the issue expects on a bundled copy.
No findings. The mid-run race and the C1 case can only be shown by unit tests; the owner's question about a
vanished folder is carried unresolved, and two checks are left for a person (P1, P2).

## Acceptance criteria

The Bug section's items, and the issue's Expected list, are the criteria.

| # | Criterion | How | Evidence | Result |
|---|-----------|-----|----------|--------|
| B1 | Steps "Edit lost during a run": a re-rate made while a run is writing reaches the sidecar (issue Expected 1: a master leaves the queue only when the library's values still equal the ones written, checked in the same write transaction; otherwise it is picked up again in the same run) | Test only (a race inside one run: the debug script cannot place a change between the write and the dequeue) | `SidecarSyncTests/aChangeMadeDuringARunIsWritten`. On `develop` it fails twice: sidecar keeps rating 2, `written == 1` | Pass |
| B1b | The conditional dequeue itself: compares the owner's values, same transaction, pair rows go together, a changed owner stays | Test | `pairsAreDequeuedByTheirOwnersValues` (stale values keep the row, current values remove the JPEG's and the RAW's) | Pass |
| B2 | Steps "Failure never retried", write failure (read-only folder): the photo stays queued, is skipped for the rest of that run (no loop), and is written by the next run once the cause is gone | Test and Script | `aFailedWriteIsRetriedOnTheNextRun` (fails on `develop`: queue empty after the failure, retry writes 0). Scripts B, C, D, E, F, G below | Pass |
| B2b | The same for an unreadable (unparsable) `.xmp`; other photos in the run are not held up | Test | `anUnreadableSidecarIsRetried` (fails on `develop`: not queued, retry writes 0, 4 issues). Not scripted: no debug command damages a sidecar | Pass |
| B3 | "Activity warns once per run that has failures" | Script | B (two failures, one message "Could not write 2 sidecar files."), C, E, G. The warning's wiring (`report.failed > 0` in `SidecarActions.scheduleSidecarSync`) is unchanged by the branch | Pass |
| B4 | "Tried again by the next run (next edit, launch, volume mount)" | Script, Test | Script D (a launch with no edit writes both waiting sidecars), F and G (an edit of another photo). Volume mount: `keepingTheLibraryOfflineWritesWhenTheVolumeReturns` (offline queue then run with the volume mounted) | Pass |
| B5 | RAW+JPEG pair behaves the same | Script, Test | Scripts B to F use `PAIR_00005` (DNG+JPG): one failure counted for the pair, both queue rows kept, one `PAIR_00005.xmp` written afterwards. Tests `pairsAreDequeuedByTheirOwnersValues`, `skippedOwnersDoNotStarveTheQueue` (paging past skipped pair rows; the 256-pair case itself is too slow for the suite, see Not filed) | Pass |
| B6 | "Other callers": `resolve` (Changed on Disk) offline, `writeSidecars` (import) | Test | `keepingTheLibraryOfflineWritesWhenTheVolumeReturns` (fails on `develop`: `written == 0`, 2 issues), `aFailedImportSidecarIsRetried` (fails on `develop`: not queued, retry writes 0). Not scripted: needs another app editing a sidecar, and an import with preset metadata | Pass |
| B7 | Review C1: Keep Library during a queue run whose write has to wait (volume offline, folder read-only) must not lose the owed write | Test only (needs `resolve` to run between a run's read and its dequeue) | `aReviewSettledDuringARunKeepsItsWriteOffline`, `aReviewSettledDuringARunKeepsItsWriteReadOnly`. Both fail at `1e26b59` per `status.md` (3 issues each); both pass now. I read them: the hook runs `resolve(.keepLibrary)` from the seam, then the test checks the queue still holds the master, the next run writes the other app's rating back to the library's and the caption, and the queue empties | Pass |
| B8 | No migration, no trigger change (owner ruling) | Review of diff | `git diff 047982f HEAD --stat`: `SidecarState.swift`, `SidecarSync.swift`, the test file, and docs. `CatalogSchema.swift` untouched | Pass |
| B9 | Nothing else regressed | Test | `swift test` in full: 2128 tests in 270 suites passed, 1 known issue (in "RAW decode settings", not this change's, as `status.md` says). `Scripts/build-app.sh`: exit 0 | Pass |

Do the tests fail without the fix? Run in a scratch copy of `develop` (`047982f`, from `git archive`, outside the
checkout) with the engineer's test file and only the test seam (`setAfterQueuedSync`) added, the two tests that use
new catalog API (`pairsAreDequeuedByTheirOwnersValues`, `skippedOwnersDoNotStarveTheQueue`) removed because they
do not compile there: `swift test --filter SidecarSyncTests` gave "Test run with 17 tests in 1 suite failed ...
with 20 issues". All 7 remaining `#391` tests failed (`aChangeMadeDuringARunIsWritten`, `aFailedWriteIsRetriedOnTheNextRun`,
`anUnreadableSidecarIsRetried`, `keepingTheLibraryOffline...`, `aFailedImportSidecarIsRetried`, and both
`aReviewSettledDuringARun...`; the last two at `develop` also fail because there the seam-run drops the owed write),
and the 10 older tests passed. This agrees with `status.md`'s table.

## Findings

None.

Questions carried, not resolved (for the owner):

- Q-owner. A queued photo whose folder is gone (deleted or moved in Finder, volume still mounted) now fails on
  every run, because `SidecarFiles.write` cannot create the file: the master stays queued and "Could not write N
  sidecar files." appears after every edit to any photo, until the photo is removed or relinked. Before this branch it
  warned once and gave up. This follows the ruling "warn once per run that has failures", but the person cannot
  fix it the way they can a read-only folder. Should such a photo wait silently, as an offline one does? I did not
  test this case; it is the code reviewer's reading, carried from `code-review.md` and `status.md`.

## Scripts

Setup (all under the scratchpad, `S=/private/tmp/claude-501/s/284674967493/scratchpad`):

```
swift run -c release photobench generate --output $S/src --jpeg 4 --dng 0 --heic 0 --videos 0 --pairs 2 --per-folder 100 --jpeg-size 800x600 --dng-size 800x600
mkdir -p $S/src2/RO $S/src2/RW
mv $S/src/Shoot-001/IMG_00001.JPG $S/src/Shoot-001/PAIR_00005.* $S/src2/RO/
mv $S/src/Shoot-001/* $S/src2/RW/
swift run -c release photobench import --library-root $S/lib --source $S/src2
cp -R build/Gus.app $S/Gus.app
plutil -replace CFBundleIdentifier -string me.sesser.gus.debugtest $S/Gus.app/Contents/Info.plist
codesign --force --deep --sign - $S/Gus.app
```

Eight files in two folders: `RO` (`IMG_00001.JPG`, pair `PAIR_00005.DNG/.JPG`), `RW` (`IMG_00002..4.JPG`, pair `PAIR_00006`).
Every launch is the copy's executable run from the shell, with `--library-root $S/lib`
(`$S/Gus.app/Contents/MacOS/Gus --library-root $S/lib --debug-script "…"`). Writing sidecars is on by default.
After a run the queue is read with `sqlite3 -readonly $S/lib/Library/catalog.sqlite "select … from sidecarQueue"`.
`focus <name>; key <n>` rates the photo.

**A. A rating change writes the sidecar.**
`wait 3; print items; focus IMG_00002; key 3; wait 1; print selection; wait 4; print messages; print activity; quit`
Showed `src2/RW/IMG_00002.xmp` with `<xmp:Rating>3</xmp:Rating>`, no Activity message.

**B. Read-only folder (`chmod a-w $S/src2/RO`): the warning once for the run, photos stay queued.**
`wait 3; focus IMG_00001; key 4; focus PAIR_00005; key 4; focus IMG_00003; key 4; wait 6; print messages; print activity; quit`
Showed one message, `[Save Changes] warning Could not write 2 sidecar files.` (IMG_00001 and the pair, one
failure each), `activity item warning 1 … messages 1`. `RW/IMG_00003.xmp` was written in the same run (the
failures did not hold it up). `RO` had no new `.xmp`. Queue: 3 rows (IMG_00001's, and the pair's DNG and JPEG rows).

**C. Still read-only, edit another photo.**
`wait 3; focus IMG_00004; key 2; wait 6; print messages; quit`
Showed one message, "Could not write 2 sidecar files." (the same two photos tried again); `IMG_00004.xmp` written;
queue still 3 rows. This is P2's behavior: each later run warns again while the cause stands.

**D. Permissions restored (`chmod 755`), a launch with no edit.**
`wait 8; print messages; print activity; quit`
No message. `RO` now held `IMG_00001.xmp` and `PAIR_00005.xmp` (one file for the pair, the RAW's name), each
`xmp:Rating` 4; queue 0 rows.

**E. Read-only again, re-rate the same two photos (5).**
`wait 3; focus IMG_00001; key 5; focus PAIR_00005; key 5; wait 6; print messages; quit`
One warning, "Could not write 2 sidecar files."; the files kept rating 4; queue 3 rows.

**F. Writable again, a session that edits another photo.**
`wait 3; focus IMG_00004; key 3; wait 6; print messages; quit`
Queue 0 rows; `IMG_00001.xmp` and `PAIR_00005.xmp` rating 5. A relaunch also runs the queue (D), so F
alone does not tell the launch run from the edit's run; G does.

**G. One session: the folder made writable by a background `chmod` while the app runs.**
`(sleep 8; chmod 755 $S/src2/RO) &` with `chmod a-w` first, then
`wait 3; focus IMG_00001; key 1; wait 6; print messages; print activity; sidecars off; wait 1; sidecars on; focus IMG_00004; key 5; wait 5; print messages; quit`
First half: one warning, "Could not write 1 sidecar file.", activity warning 1. After the `chmod` and the edit of
`IMG_00004`: no second warning, queue 0 rows, `RO/IMG_00001.xmp` rating 1 with no further edit to that photo.
(The `sidecars off/on` pair, which itself asks for a run, was there to hold the debug script's pace; the run that
wrote the file is therefore the toggle's or the edit's, both a "next run".)

Restored: `RO` and `RW` are `drwxr-xr-x` again. After the runs no `Gus` process was left (`pgrep -x Gus` empty),
`find ~/Library/Application Support/Gus -newer <start>` printed nothing (the owner's library untouched), and
`git status` in the checkout was clean.

## Covered only by unit tests

- B1, B1b: the mid-run change (cannot be placed between the write and the dequeue from the script).
- B2b: an unparsable `.xmp` (no debug command makes one; could be done by hand-editing a file, but the test is exact).
- B6: `resolve` and the import's `writeSidecars` (need another app editing a sidecar, and an import with preset metadata).
- B7: the C1 race (a `resolve` between a run's read and its dequeue).
- The 256+ skipped RAW+JPEG pairs starvation (`skippedOwnersDoNotStarveTheQueue` checks the query with `limit: 1`; no
  full-size run).

## For a person

Run in zsh. Both cover `status.md`'s P1 and P2. They need the Mac's screen, so they are not scripted: the
Activity warning's wording and how often it comes is a judgment. No `review.md` exists (no UI change), so there is
no M-number.

Build, make the scratch library and start the copy (the first command assumes the branch is checked out in this
worktree; use your checkout of `bug/sidecar-queue-lost-edits` otherwise):

```
cd /Users/randy/Projects/Gus/.claude/worktrees/agent-ab5a5385400d4e179
Scripts/build-app.sh
rm -rf /tmp/gus-391
mkdir -p /tmp/gus-391
swift run -c release photobench generate --output /tmp/gus-391/photos --jpeg 6 --dng 0 --heic 0 --videos 0 --pairs 0 --per-folder 3 --jpeg-size 800x600
swift run -c release photobench import --library-root /tmp/gus-391/lib --source /tmp/gus-391/photos
cp -R build/Gus.app /tmp/gus-391/Gus.app
plutil -replace CFBundleIdentifier -string me.sesser.gus.debugtest391 /tmp/gus-391/Gus.app/Contents/Info.plist
codesign --force --deep --sign - /tmp/gus-391/Gus.app
chmod a-w /tmp/gus-391/photos/Shoot-001
/tmp/gus-391/Gus.app/Contents/MacOS/Gus --library-root /tmp/gus-391/lib
```

- **P1 (read-only folder, retry).** In the window, pick `IMG_00001` (it is in the read-only `Shoot-001`) and give it
  4 stars. After about two seconds the Activity item shows a warning, "Could not write 1 sidecar files." Look at
  `ls /tmp/gus-391/photos/Shoot-001`: no `IMG_00001.xmp`. Quit the app. In the shell:
  `chmod 755 /tmp/gus-391/photos/Shoot-001`, then start it again with the last command above, and with
  `IMG_00002`, `IMG_00003` untouched wait five seconds: `IMG_00001.xmp` appears, holding `<xmp:Rating>4`
  (`grep Rating /tmp/gus-391/photos/Shoot-001/IMG_00001.xmp`), and there is no warning. Then redo the same without
  relaunching: `chmod a-w` the folder again, rate `IMG_00001` 5 (warning), `chmod 755` it, rate `IMG_00004` (in the writable
  `Shoot-002`) 3: within a few seconds `IMG_00001.xmp` shows rating 5 and no new warning appears. This is the
  one-sentence outcome: a failed sidecar is written by a later run without another edit to that photo.
- **P2 (how often the warning repeats).** With the folder read-only again, rate `IMG_00004`, then `IMG_00005`, one at a time
  with a few seconds between. Each run warns again, "Could not write 1 sidecar files." Check that one warning per
  edit-run reads as reasonable and not noisy, and whether the Activity badge keeps count sensibly (it is the
  owner's ruling that it warns once per run that has failures). Also decide the carried question: should a photo
  whose folder was deleted or moved in Finder (volume still there) wait silently instead of warning at every run?
  To see it: `mv /tmp/gus-391/photos/Shoot-002 /tmp/gus-391/photos/Shoot-002-gone`, rate `IMG_00004` in the app
  and read the warning, then rate any other photo and see it warn again. Put it back with
  `mv /tmp/gus-391/photos/Shoot-002-gone /tmp/gus-391/photos/Shoot-002`.

When done:

```
chmod 755 /tmp/gus-391/photos/Shoot-001
rm -rf /tmp/gus-391
```

## Not filed

- `skippedOwnersDoNotStarveTheQueue` shows the paging with `limit: 1`, not the 256-pair case: a `processQueue` run
  that shows it needs 256 skipped pairs, too slow for the suite (the engineer's reasoning). The query is tested
  directly and I read it: not worth a slow test.
- A change that only differs in the case of a keyword never reaches a sidecar (`sameAs` ignores case, as the sync
  does). Long-standing, by design, and in the engineer's Not filed; I did not retest it.
- A relaunch also runs the queue (script D), which is more than the issue's list required ("next edit, launch,
  volume mount"). It matches the Expected list, so nothing to report.

## Follow-up

Proposed issue (from the code review, folded with the engineer's Not filed item; it clears the filing bar: lost or
wrong sidecar and catalog data, older than this branch):

- **Title:** Changed on Disk review applies the values loaded with the list, not the current ones
- **Type:** Bug
- **Body:** `SidecarSync.resolve` acts on the `DiskChange` the review loaded. (1) Library side: a per-field
  resolution writes the library values from load time back into the catalog for the fields it keeps, undoing a
  change made since. (2) File side: Keep Library and per-field resolutions write the sidecar (`SidecarFiles.write`,
  which sets every field) without checking the file is still the one that was flagged, so a second edit by another
  app between the listing and the click is overwritten with no new review. `resolve` should re-read the current
  values and file state, and flag again (or merge only the fields being decided) when they moved.
- **Reason:** sidecar data from another app can be overwritten without review, and a per-field resolution can
  revert a library edit; both are in the XMP sidecar risk area and older than #391.

Nothing else clears the bar.

### Sign-off

- **Signed off:** 2026-12-14, by the owner in the main session, with the words "Sign off both" (covering #391 and
  #392).
- **Commit signed off:** `ac89e5b` (the branch head). The source last changed at `c9b9dab`; QA ran at `47940b1`,
  whose source is the same, so the sign-off covers the code QA tested.
- **Checks left open:** the owner did not report results for the two person-only checks above. Both stay open and go
  to the standing manual-checks issue (#82, slug `ui-redesign-onscreen-check`), and the pull request names them:
  - **P1.** Read-only folder, retry: a photo whose sidecar could not be written (read-only folder) stays queued, shows
    the Activity warning, and its sidecar is written by a later run once the folder is writable again, with no further
    edit to that photo.
  - **P2.** How often the warning repeats: with the folder still read-only, each edit-run warns again ("Could not write
    1 sidecar files."); check that one warning per run reads as reasonable and not noisy, and that the Activity badge
    keeps count sensibly.
- **Question not changed by the sign-off:** signing off "as it stands" leaves the question carried above (Q-owner:
  should a queued photo whose folder is gone, on a mounted volume, wait silently like an offline one instead of
  warning on every run) unchanged on this branch. It stays an open question and is not part of this fix.
