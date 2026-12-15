# A failed catalog write leaves the grid and undo stack out of step (#399): QA

Owner: qa-tester. Date: 2026-12-15. Step 4 of `docs/WORKFLOW.md`.
Tested: `bug/persist-failure-rollback` at `672f078` (on `origin/develop` `2d9ee0f`), on a MacBook with an M4 Pro (14 cores), macOS 27.3 (26C62), Xcode (selected) with the macOS 27.3 SDK, and Xcode 26.3 for the CI-toolchain build.

## Verdict

**The fix passes.** I found no functional failure: in the real app, on scratch libraries, every write family the debug script can drive went back to the catalog's values, undo and redo were empty, and Activity held the one warning, titled Save Changes, with exactly the ruled text and the system's reason on a second line; nothing was lost that had been reported saved. The full suite, the app-layer tests (24 of 24 runs, 12 under load), `test-app.sh` (5 of 5) and every build were clean. Four test gaps (Q1 to Q4, none a failure; Q1 the one worth fixing before sign-off) are for the engineer, and two checks only a person can make (P1, P2) are open.

*Update, 2026-12-15 (see Follow-up and Sign-off): Q1, Q2 and Q4 were closed by new tests, P1 and P2 were checked by the owner at sign-off, and the owner signed off.*

## Acceptance criteria

Bug fix: the criteria are the Bug section of `status.md`, the owner's rulings of 2026-12-15 on the issue, and the seven points of the QA brief. T = Test, S = Script (scripts under **Scripts**), P = Person (under **For a person**).

| # | Criterion | How | Evidence | Result |
|---|---|---|---|---|
| 1a | After a failed save the list is the catalog's: rating, flag, label, a mixed selection kept, both halves of a RAW+JPEG pair | T, S | `aFailedCullingWriteRestoresTheCatalogsValuesAndEmptiesUndoAndRedo`, `aFailedChangeToASelectionKeepsTheSelection`, `aFailedWriteToAPairRestoresBothHalves`; scripts S1, S2, S3, `test-app.sh failedsave` | Pass |
| 1b | The sidebar is the catalog's (albums, projects, smart albums, keywords and their counts) | T, S | `aFailedAlbumChangeShowsTheCatalogsAlbum`, `aFailedKeywordChangeLeavesNoStepAndNoKeyword`; S4, S5, S16 (see Q3: the restore's own re-read is not what these tests exercise) | Pass |
| 1c | The Info tab's fields, keyword chips and suggestions are the catalog's, a typed field shows the saved text again | S for the catalog side, P for the field | S6 (`print metadata` reads the catalog), S14; the window's Info tab cannot be read by script | Pass: P1 checked by the owner at sign-off (see Sign-off); P3 not run (optional, suggestions were not seeded). Q2's re-read now has a test (Follow-up) |
| 1d | History shows only saved entries | S | S20 (panel rows after a failed edit: the saved one only) | Pass |
| 1e | An open photo editor shows its saved stack, no preview of the unsaved one; a gesture or crop over saved values is left alone | T, S | `aFailedEditSaveRestoresTheSavedStackAndCachesNoPreviewOfIt`, `aRefusedWriteOverAnUnreadableStackTurnsTheEditorOff`; S7, S19. "Left alone" had no test (Q4, now covered: Follow-up); S19 shows an unrelated failed rating leaves the editor as it was | Pass |
| 1f | An open video editor shows its saved stack | S | S21 (and the mutation run: with the restore removed the loupe kept the unsaved trim end). No test when I ran (Q1); the engineer's added test covers it (Follow-up, not re-checked by me) | Pass |
| 2 | Undo and redo are empty afterwards | T, S | `eachFailureOfABurstEmptiesUndoAtOnce`, `theRestoreWaitsForQueuedWritesAndEmptiesUndoAgain`, `aFailureInsideAnOpenUndoGroupEmptiesTheStackWhenTheGroupCloses`; `expect undo -` and `expect redo -` after every failure in S1 to S21 | Pass |
| 3a | One warning in Activity, no alert, titled Save Changes, "The change couldn't be saved. Photos are back to their saved values, and Undo and Redo were cleared." with the reason on a second line | T, S | `print messages` in every script printed `[Save Changes] warning The change couldn't be saved. Photos are back to their saved values, and Undo and Redo were cleared.` then `SQLite error 13: database or disk is full`; `alert` printed `none` and `print activity` showed the warning state (S19); `test-app.sh failedsave` greps the line | Pass |
| 3b | A burst gives one warning with the count | T, S | `aBurstOfFailuresGivesOneWarningAndALaterFailureItsOwn`; S9: 12 failed saves gave one row, "12 changes couldn't be saved. Photos are back to their saved values, and Undo and Redo were cleared." | Pass |
| 3c | The two-line row reads well in the Activity popover | P | P2 | Pass: checked by the owner at sign-off (see Sign-off) |
| 4 | Every caller of the shared write path is covered | T, S | Driven in the real app: culling (S1, S2), RAW+JPEG pairs (S3), keyword add, undo and redo of it (S4), album create, rename, add, remove, undo of create, project rename, smart album create (S5, S16), descriptive fields on one and on several photos (S6), photo editor (S7), paste and preset onto several photos (S8, S18), duplicate and its undo, rotate and its undo (S13), suggestion accept and undo (S14), mask detection (S15), video editor (S21), merge undo (S22), an undo or a redo being saved (S4, S11, S5, S13). Not driven: keyword remove through the Info chip, keyword rename and delete, album delete through its confirmation, Auto Tone, Reset All, Remove Look, History revert (no script command reaches them; all go through `persist`) | Pass for what was driven |
| 5 | Writes queued behind a failed one still run, and what they saved is what the window shows | T, S | `aFailedWriteFollowedByASuccessfulOneEndsWithTheModelEqualToTheCatalog`, `theRestoreWaitsForQueuedWritesAndEmptiesUndoAgain`; S10 (failure, then edits kept, undone and redone), S9b (on a 150,000-photo library `failwrites 1; key 5` then two ratings on other photos: photos 2 and 3 were saved, window and catalog agree); the mutation "queued writes skipped" fails 15 checks | Pass |
| 6 | A detection's result is saved with the stack that names it, never one without the other | T, S | `DetectionSaveTests` (2), `MaskRasterCatalogTests.stackAndResultsTogether`; S15: with the landing failing, no mask, no stack, no `maskRaster` row (catalog read after quit); the next detection stored both | Pass |
| 7 | Nothing else regressed | T, S | Full suite, `test-app.sh` (culling, editor scenarios), S23: the same session (cull, keyword, album, edit, then 6 undos and 6 redos) printed identical lines on `origin/develop`'s bundle and this branch's, no warning; S18: a paste over an unreadable stack still says "1 photo was left unchanged", posts no Save Changes row and keeps its undo step | Pass |

Counts: 14 rows. Passed with a named test (and scripts): 1a, 1b, 1e, 2, 3a, 3b, 5, 6, 7 (9). Passed by script alone: 1d, 1f, 4 (3; 4 also rests on the `persist` tests of each family it names; 1f has a test since Q1 was closed). Open for a person: 1c, 3c (2) when I wrote this, both since checked by the owner at sign-off (P1, P2; P3 not run). Failed: 0.

## Runs

All on this Mac, 2026-12-15, in the worktree unless said.

| Run | Result |
|---|---|
| `swift build --build-tests` | complete (worktree: nothing to rebuild). Full clean build of a `git archive HEAD` copy (scratch): 61 s, the two warnings that were already there (`SmartAlbumTests.swift:165`, `VirtualCopiesTests.swift:170`) and no others |
| Xcode 26.3 (`DEVELOPER_DIR=/Applications/Xcode_26.3.app/Contents/Developer swift build --build-tests --scratch-path …`, scratch copy) | complete, 87 s, the same two warnings; `PhotoAppTests` on 26.3: 37 passed |
| Intel build as the hook does (`swift build --triple x86_64-apple-macosx15.0`, scratch copy) | complete, 39 s, no error |
| Full `swift test`, run 1 | 2155 tests in 272 suites passed, 1 known issue (#346), 127.5 s; then the 37 app-layer tests passed. No GPU, Cocoa error 512 or video-export failure |
| Full `swift test`, run 2 | the same: 2155 passed, 1 known issue, 124.4 s; 37 app-layer tests passed |
| `swift test --filter PhotoAppTests` | 12 of 12 plain (37 tests, 2.17 to 2.30 s) and 12 of 12 with 14 `yes` loops on the 14 cores (3.23 to 3.59 s; started and stopped by PID). 24 of 24; with the engineer's 35 and the reviewer's 15 that is 74 runs without a failure |
| `Scripts/test-pre-push.sh` | all passed (5 s). The hook itself needs a push; I ran what it runs instead: two `swift test` (the second with Xcode 26.3: build and `PhotoAppTests` only, not the full suite), the Intel build, and `test-app.sh` |
| `Scripts/build-app.sh all` | both bundles built and signed, no warning, 82 s |
| `Scripts/test-app.sh` × 5 | 5 of 5: 7 scenarios passed, 33 s each (`failedsave` 4.8 to 4.9 s; the suite was about 28 s before). Added to a warm push: the scenario's 5 s, the 37 tests twice (about 2.3 s each) and a little compile time, far under the 3 minutes budgeted |
| Develop bundle | `git archive origin/develop` in the scratchpad, `Scripts/build-app.sh`, 150 s, used for S23 and the video comparison |

Nothing recurred from the flakes you named (GPU rendering, Cocoa error 512, video export hang): none appeared in 2 full runs, 5 `test-app.sh` runs and 24 app-layer runs.

## Scripts

How every one was run. The copy of the bundle has its own identifier and ad-hoc signature, each script ran on a library of its own made by `photobench` (`generate` then `import`, 6 JPEGs and 2 RAW+JPEG pairs, one project), and the executable was started directly with `--library-root`. After a script the catalog was read with `sqlite3 -readonly` (and `photocli query images` for ratings, flags, labels and keywords), never while the app held it.

```
App=<scratch>/App.app          cp -R build/Gus.app; plutil -replace CFBundleIdentifier -string me.sesser.gus.debugtest.qa399 …/Info.plist; codesign --force --deep --sign - App.app
photobench generate --output P --jpeg 6 --dng 0 --heic 0 --pairs 2 --jpeg-size 1200x800 --dng-size 1200x800
photobench import --library-root L --source M --imageio           (M a copy of P)
App.app/Contents/MacOS/Gus --library-root L --debug-script "<script>"
```

Every script below ends with `quit` where written; line breaks after `;` are only for reading. "→" says what it showed.

**S1. One photo: rating, flag and label, each failing.**
```
await grid; await keyboard; focus IMG_00002; key 3; await writes; expect rating IMG_00002 3; expect undo Set Rating;
failwrites all; key 5; await writes; expect rating IMG_00002 3; expect undo -; expect redo -; print messages;
key p; await writes; expect flag IMG_00002 none; expect undo -; expect redo -;
key opt+2; await writes; expect label IMG_00002 0; expect undo -; print messages; failwrites off; print items; quit
```
→ all expects ok; one warning row (the later bursts have the same text and title, so Activity merges them: `docs/features/persist-failure-rollback/status.md`, Not filed); catalog: IMG_00002 rating 3, flag 0, label 0.

**S2. A selection of three with different ratings, flags and labels.**
```
await grid; await keyboard;
focus IMG_00001; key 1; key p; key opt+1; focus IMG_00002; key 2; key x; key opt+2; focus IMG_00003; key 3; await writes;
focus IMG_00001; key shift+right; key shift+right; expect selection 3;
failwrites all; key 5; key p; key opt+4; await writes; failwrites off;
expect rating IMG_00001 1; expect rating IMG_00002 2; expect rating IMG_00003 3;
expect flag IMG_00001 picked; expect flag IMG_00002 rejected; expect flag IMG_00003 none;
expect label IMG_00001 1; expect label IMG_00002 2; expect label IMG_00003 0;
expect selection 3; expect undo -; expect redo -; print messages; quit
```
→ every photo kept its own value, the selection stayed 3 (focus 2), catalog the same (1/1/1, 2/-1/2, 3/0/0).

**S3. A RAW+JPEG pair (pairs shown separately, items 6 and 7).**
```
await grid; await keyboard; pairs separate; await grid; focus 6; key 4; key p; key opt+3; await writes;
expect rating 6 4; expect rating 7 4; expect flag 7 picked; expect label 7 3; expect undo Set Color Label;
failwrites all; key 2; await writes; expect rating 6 4; expect rating 7 4; expect undo -;
key x; await writes; expect flag 6 picked; expect flag 7 picked;
key opt+5; await writes; expect label 6 3; expect label 7 3; expect redo -; failwrites off;
pairs grouped; await grid; focus PAIR_00007; expect rating PAIR_00007 4; pairfile jpeg; expect rating PAIR_00007 4; print messages; quit
```
→ both halves kept the saved 4, picked, label 3 in the window and the catalog (PAIR_00007.DNG and .JPG both 4, 1, 3).

**S4. Keywords: add, undo of add and redo of add, each failing.**
```
await grid; await keyboard; focus IMG_00001; addkeywords alpha, beta; await writes; print keywords; expect undo Add Keywords;
focus IMG_00002; failwrites all; addkeywords gamma; await writes; print keywords; expect undo -; failwrites off;
focus IMG_00003; addkeywords delta; await writes; print keywords; expect undo Add Keyword;
failwrites all; undo; await writes; print keywords; expect undo -; expect redo -; failwrites off;
focus IMG_00004; addkeywords epsilon; await writes; undo; await writes; print keywords; expect redo Add Keyword;
failwrites all; redo; await writes; print keywords; expect undo -; expect redo -; failwrites off; print messages; quit
```
→ sidebar keywords after each failure `alpha=1 beta=1`, then `alpha=1 beta=1 delta=1` (the failed undo left delta, the failed redo did not bring epsilon back); catalog `alpha[1] beta[1] delta[3]`.

**S5. Albums.** Create, add photos to one (through the grid's context menu), create failing, rename failing, remove-from-album failing, undo of a create failing.
```
await grid; await keyboard; focus IMG_00001; album Trip; await writes; sidebar all; await grid;
focus IMG_00002; failwrites all; contextmenu cell 1 Add to Album/Trip; await writes; failwrites off; print albums; expect undo -; await writes; print sidebar;
failwrites all; focus IMG_00003; album Nope; await writes; failwrites off; print albums; print title; expect undo -; expect redo -;
sidebar all; await grid; sidebar album 0; await grid; print albums; renamealbum; text Renamed; failwrites all; key return; await writes; failwrites off; print albums; expect undo -;
sidebar album 0; await grid; print items; focus IMG_00001; failwrites all; remove; await writes; failwrites off; print albums; print items; expect undo -;
sidebar all; await grid; focus IMG_00004; album Temp; await writes; failwrites all; undo; await writes; failwrites off; print albums; print title; expect undo -; expect redo -; print messages; quit
```
→ `[Trip=1]` after the failed add, after the failed create ("Nope" absent, source back on All Photos) and after the failed rename ("Renamed" absent); still 1 photo in Trip after the failed remove; `[Temp=1, Trip=1]` after the failed undo of Temp's creation. Catalog `1:Trip[1] 2:Temp[4]`. Controls without `failwrites` (`S5c`: the same rename and remove) did rename to "Renamed" and empty the album, so the failing runs were not vacuous.

**S6. Descriptive fields, one photo and several.**
```
await grid; await keyboard; focus IMG_00001; metadata caption Saved caption; await writes; print metadata; expect undo Change Description;
failwrites all; metadata title Lost title; await writes; print metadata; expect undo -; metadata caption Overwritten; await writes; print metadata; expect undo -; failwrites off; print messages; quit
```
and, on a second library, `… focus IMG_00001; metadata caption Saved caption; await writes; selectall; metadata rights Joint; await writes; print metadata; failwrites all; metadata rights Failed; await writes; print metadata; expect undo -; failwrites off; quit`
→ `caption=Saved caption`, no title, after each failure; with the selection `caption=* | rights=Joint` before and after; catalog: caption "Saved caption" on image 1 only, rights "Joint" on all three. `print metadata` reads the catalog, so this shows the catalog, not the Info tab (P1).

**S7. Exposure edit in the loupe, then a later edit.**
```
await grid; await keyboard; focus IMG_00003; loupe; await loupe; await render; expect adjust exposure 0;
adjust exposure 0.5; await render; await writes; expect adjust exposure 0.5; expect undo Debug exposure;
failwrites all; adjust exposure 1.5; await render; await writes; failwrites off; await render;
expect adjust exposure 0.5; expect undo -; expect redo -; await loupe; expect preview yes; print adjustments; print messages;
adjust exposure 1.0; await render; await writes; expect adjust exposure 1.0; expect undo Debug exposure; quit
```
→ after the failed 1.5 the editor was at 0.5 with the saved stack hash (`live false`), a preview existed, the next edit saved; catalog stack ev 1, two History rows (0.5 and 1.0, none for the failure).

**S8. Paste of adjustments onto three photos.**
```
await grid; await keyboard; focus IMG_00001; loupe; await loupe; await render; adjust exposure 0.7; await render; await writes; grid; await grid; await keyboard; copyadjust all;
focus IMG_00002; key shift+right; key shift+right; key shift+right; expect selection 3;
failwrites all; pasteadjust; await writes; failwrites off; expect undo -; expect redo -; expect selection 3; print stacks; print messages;
pasteadjust; await writes; expect undo Paste Adjustments; print stacks; undo; await writes; print stacks; quit
```
→ the failed paste left IMG_00003 to IMG_00005 at no edits and selection 3; the second paste put ev 0.7 on exactly those three; its undo took it off.

**S9. A burst.** Library of 150,000 versions (`photobench synthesize --library-root L --count 150000` after a normal import) so the restore takes longer than the script's 80 ms between keys; on a 10-photo library each key is its own burst.
```
await grid; await keyboard; focus IMG_00001; failwrites all; key 1 2 3 4 5 1 2 3 4 5 1 2; await writes; failwrites off; print messages; expect rating IMG_00001 0; expect undo -; expect redo -; quit
```
→ `[Save Changes] warning 12 changes couldn't be saved. Photos are back to their saved values, and Undo and Redo were cleared.` then the reason; one row. (With 8 keys on 40,000 versions: one row "2 changes…" and one "The change…".)

**S9b. Writes queued behind a failure, same 150,000-photo library.**
```
await grid; await keyboard; focus IMG_00001; failwrites 1; key 5; focus IMG_00002; key 4; focus IMG_00003; key 3; await writes;
expect rating IMG_00001 0; expect rating IMG_00002 4; expect rating IMG_00003 3; expect undo -; print messages; quit
```
→ ok; catalog ratings 0, 4, 3. The undo steps of the two saved ratings were emptied too (they were registered during the restore: `status.md` Decision 3 says so).

**S10. A failure, then changes that are kept, undone and redone.**
```
await grid; await keyboard; focus IMG_00001; key 1; await writes; failwrites 1; key 5; await writes; expect rating IMG_00001 1; expect undo -; expect redo -;
focus IMG_00002; key 4; await writes; expect rating IMG_00002 4; expect undo Set Rating; undo; await writes; expect rating IMG_00002 0; expect redo Set Rating; redo; await writes; expect rating IMG_00002 4; expect undo Set Rating; print messages; quit
```
→ ok.

**S11. A failure while an undo or a redo is being saved.**
```
await grid; await keyboard; focus IMG_00002; key 3; await writes; failwrites all; undo; await writes; expect rating IMG_00002 3; expect undo -; expect redo -; failwrites off;
key 4; await writes; undo; await writes; expect rating IMG_00002 3; expect redo Set Rating; failwrites all; redo; await writes; expect rating IMG_00002 3; expect undo -; expect redo -; failwrites off; print messages; quit
```
→ the failed undo left 3 on screen (the catalog has 3), the failed redo left 3 (not the 4 it would have saved); catalog 3.

**S12. A failure, then quit, then relaunch.**
```
await grid; await keyboard; focus IMG_00002; key 3; await writes; failwrites all; key 5; await writes; failwrites off;
focus IMG_00003; key 4; await writes; expect rating IMG_00002 3; expect rating IMG_00003 4; failwrites all; focus IMG_00004; key 2; quit
```
then `await grid; await keyboard; print items; expect rating IMG_00002 3; expect rating IMG_00003 4; expect rating IMG_00004 0; expect undo -; quit`
→ catalog after the first launch: 3, 4, 0 (the last failed write was still in flight at `quit` and was not saved); the relaunch showed the same, undo empty. Nothing reported saved was lost.

**S13. Duplicate and rotate.**
```
await grid; await keyboard; focus IMG_00001; failwrites all; duplicate; await writes; failwrites off; expect items 8; print messages;
focus IMG_00002; duplicate; await writes; expect items 9; expect undo Duplicate; failwrites all; undo; await writes; expect items 9; print copies; expect undo -; expect redo -; failwrites off; quit
```
and `… focus IMG_00003; contextmenu cell 2 Rotate Left; await writes; print stacks; expect undo Rotate; failwrites all; contextmenu cell 2 Rotate Left; await writes; failwrites off; print stacks; expect undo -; expect redo -; print messages; contextmenu cell 4 Rotate Right; await writes; failwrites all; undo; await writes; failwrites off; print stacks; quit`
→ a failed Duplicate gave its own warning "[Duplicate] The photos couldn't be duplicated. The library is unchanged." (outside `persist`, as the status says) and no copy; a failed undo of a Duplicate left the copy (9 items) with undo and redo empty; a failed second rotate left 3 quarter turns, a failed undo of a rotate left it rotated. (Note: after a failed Duplicate `expect undo -` shows an empty name, not `-`: that is the script's own undo group around the command, which holds no step of the app's; it is cleared by the next failure. Not a product issue.)

**S14. Suggestions** (two rows put into `keywordSuggestion` for image 1 with `sqlite3` before the launch, since synthetic photos give no suggestions).
```
await grid; await keyboard; focus IMG_00001; print suggestions; failwrites all; accept sunset; await writes; failwrites off; print suggestions; print keywords; expect undo -;
accept beach; await writes; print suggestions; print keywords; expect undo Add Suggested Keyword; failwrites all; undo; await writes; failwrites off; print suggestions; print keywords; expect undo -; quit
```
→ after the failed accept: both still suggested, no keyword; after the accept that saved and the failed undo of it: `beach` stays a keyword, `sunset` stays suggested.

**S15. Mask detection landing, failing, then a later success.**
```
await grid; await keyboard; focus IMG_00003; loupe; await loupe; await render; adjust mask detector disc;
failwrites all; adjust mask detect subject; await writes; failwrites off; await render; print masks; expect undo -; expect redo -; print messages; quit
```
→ no mask in the editor; after quit the catalog had no stack change and 0 `maskRaster` rows. A run that went on (`adjust exposure 0.5; await render; await writes; adjust mask detect subject; await writes`) ended with 1 mask, its raster row, and a stack that names the digest.

**S16. Project rename and smart albums.**
```
await grid; await keyboard; project 0; await grid; print projects; renameproject; text Renamed; failwrites all; key return; await writes; failwrites off; print projects; expect undo -;
smartalbum Good; await writes; failwrites all; smartalbum Bad; await writes; failwrites off; print sidebar; expect undo -; print messages; quit
```
→ project still `s16` (a control without the failure renamed it to `Renamed`), smart albums `Good` only.

**S18. Paste and a preset over an unreadable stack (point 7).** `editStack` of version 4 set to `{"operations":[],"schemaVersion":999}` with `sqlite3` first.
```
await grid; await keyboard; focus IMG_00001; loupe; await loupe; await render; adjust exposure 0.7; await render; await writes; grid; await grid; await keyboard; copyadjust all;
focus IMG_00003; key shift+right; key shift+right; pasteadjust; await writes; print messages; expect undo Paste Adjustments; print stacks;
preset save QAPreset; focus IMG_00006; preset apply QAPreset; await writes; print stacks; failwrites all; undo; await writes; failwrites off; print messages; expect undo -; quit
```
→ "1 photo was left unchanged: its edits can't be changed in this version." and the existing spots notice, no Save Changes row, the paste's undo step kept, IMG_00005 and then IMG_00006 got the edit; the failed undo gave the one Save Changes row, undo empty.

**S19. An unrelated failure in the loupe.**
```
await grid; await keyboard; focus IMG_00003; loupe; await loupe; await render; adjust exposure 0.5; await render; await writes; key 2; await writes;
failwrites all; key 4; await writes; failwrites off; await render; expect rating IMG_00003 2; expect adjust exposure 0.5; expect mode loupe; expect undo -; alert; print activity; print messages;
adjust exposure 0.9; await render; await writes; expect adjust exposure 0.9; expect undo Debug exposure; key 5; await writes; expect rating IMG_00003 5; quit
```
→ `alert none`; `print activity` `item warning … unseen 1 warning true … messages 1 … last [Save Changes] The change couldn't be saved. …`; editor and loupe stayed; later edits and rating saved.

**S20. History after a failed edit.**
```
await grid; await keyboard; focus IMG_00003; loupe; await loupe; await render; history open; adjust exposure 0.5; await render; await writes; history wait; history;
failwrites all; adjust exposure 1.5; await render; await writes; failwrites off; await render; history wait; history; quit
```
→ one row, "Debug exposure", before and after.

**S21. Video editor.** A library of 2 JPEGs and 2 4-second `.MOV` (`photobench generate --jpeg 2 --dng 0 --heic 0 --videos 2 --video-seconds 4`).
```
await grid; await keyboard; focus MVI_00003; loupe; wait 3; video seek 2; video in; await writes; video print; expect undo Set In Point;
video seek 3; failwrites all; video out; await writes; failwrites off; video print; expect undo -; print messages; quit
```
→ `video state … trim 1200…-/600 range 0:02.00–0:04.00` before and after the failed Set Out Point (the catalog holds only the in point); `[Save Changes]` warning. The same script on a bundle with the video restore removed (mutation below) printed `trim 1200…1920/600 range 0:02.00–0:03.20`: the unsaved out point stayed on screen. (`await loupe` times out on a video, so `wait 3`.)

**S22. Merge to HDR and a failing undo.** Three 3-frame JPEG bracket files from `photobench generate --brackets 1` (`Jpeg-0`).
```
await grid; await keyboard; selectall; expect selection 3; merge sheet; merge format tiff; merge start; await writes; print items; print merge; expect undo Merge to HDR;
failwrites all; undo; await writes; print items; expect undo -; expect redo -; failwrites off; print merge; quit
```
→ the merged `JPEG_102_HDR` stayed in the list and the catalog after the failed undo; undo and redo empty.

**S23. Normal session, no failure, on `origin/develop`'s bundle and this branch's.**
```
await grid; await keyboard; focus IMG_00002; key 3; await writes; key p; await writes; key opt+2; await writes;
addkeywords sky, sea; await writes; print keywords;
album Trip; await writes; sidebar all; await grid; print albums;
focus IMG_00003; loupe; await loupe; await render; adjust exposure 0.5; await render; await writes; print undo; grid; await grid; await keyboard;
print items; print messages;
undo; await writes; print undo; undo; await writes; print undo; print albums; undo; await writes; print undo; print keywords; undo; await writes; print undo; undo; await writes; print undo; undo; await writes; print undo; print items; expect undo -;
redo; await writes; redo; await writes; redo; await writes; print albums; print keywords; redo; await writes; redo; await writes; redo; await writes; print undo; print items; print keywords; print albums; print messages; expect redo -; quit
```
→ output identical line for line (`diff` of the two, without the stack hashes) and no warning in either.

**S24. Edge: a source or search change while the restore runs, and a failed save during an import.** On the 150,000-photo library: `await grid; await keyboard; sidebar all; await grid; focus IMG_00001; failwrites all; key 5; search IMG_0000; await writes; failwrites off; print title; expect rating IMG_00001 0; expect undo -; wait 1; search; wait 2; await grid; await writes; print title; expect rating IMG_00001 0; expect items 150000; failwrites all; key 4; sidebar month 0; await writes; failwrites off; print title; sidebar all; wait 1; await grid; expect rating IMG_00001 0; expect items 150000; print messages; quit` → ok: the filtered list (112,500 of 150,000), then the month's 120 photos, then all 150,000 showed the saved rating. On a library plus a 300-photo folder: `await grid; await keyboard; focus IMG_00001; addfolder <folder>; failwrites 1; key 5; waitimport; await writes; failwrites off; expect rating IMG_00001 0; print title; print messages; expect library 308; quit` → the rating failed (one Save Changes row), the import went on and finished ("Imported: 300"), the window switched to the new project with its 300 photos, catalog 310 versions, rating 0. I cannot time the race inside the restore from a script (the script's next command runs about 80 ms after `key`, which on the big library is probably inside the restore's read but is not shown to be); the guarded races are the unit tests `aSourceChangedDuringTheRestoreKeepsTheNewSourcesList`, `aSearchEditWithoutANewTermDuringTheRestoreStillRestoresTheList` and `aReloadBegunDuringTheRestoreKeepsWhatItRead`, and the mutations of the code review (removed stale checks) show they bite.

**Scenario in the suite:** `Scripts/test-app.sh failedsave` (5 of 5), as the engineer wrote it.

## Do the tests bite

Mutations of my own, in a `git archive HEAD` copy under the scratchpad (never the worktree), each built and run against all 37 `PhotoAppTests` (unmutated 37 of 37). None of these is one the status or the review already tried.

| Break | Result | Caught by |
|---|---|---|
| Warning posted per failure (each later failure of a burst also posts its own row) | caught | `aBurstOfFailuresGivesOneWarningAndALaterFailureItsOwn` (2 checks) |
| Writes queued behind a failed one skipped (`persist` returns early while a burst is open) | caught, 15 checks | `aFailedWriteFollowedByASuccessfulOneEndsWithTheModelEqualToTheCatalog`, `aBurstOf…`, `aWaitingSpotNudgeDoesNotCarryOffTheResult` (the run also took 60 s: a test waited out its limit) |
| The reason line dropped from the warning | caught | `aFailedCullingWrite…`, `eachFailureOfABurstEmptiesUndoAtOnce`, `aBurstOf…` |
| The restore does not re-read the sidebar (projects, keywords, albums, counts, dates) | **not caught** | nothing; see Q3 |
| The video editor not restored (`video.restoreSaved` removed) | **not caught by any test**; caught by script S21 on a release bundle of the mutated copy | Q1 |
| Info tab, suggestions and History not told to read again (the three revision bumps) | **not caught** | Q2 |
| The Info field's `restoreRevision` input removed | **not caught** | Q2 (this is manual check P1) |
| The source's total ("x of y") not read again | **not caught** | Q3 |
| `AdjustmentEditor.restoreSaved` acts even when the saved values equal the catalog's | **not caught** | Q4 |

"A partner of a pair not restored" has no separate production line to break: the restore replaces the whole list from the catalog, so a half cannot stay behind unless the list is not restored, which `aFailedWriteToAPairRestoresBothHalves` and the reviewer's mutations catch.

## Findings

Severities: Medium = a ruled requirement with no automated guard; Low = defence in depth or a narrow guard unguarded. None is a failure of the fix.

**Q1 (Medium). The video editor's restore has no test and no scenario in the suite.** The owner's ruling names "the photo and video editors". Steps: in a scratch copy remove `if let saved = state.video { video.restoreSaved(…) }` from `LibraryModel.finishRestore`, run `swift test --filter PhotoAppTests`. Expected: a test fails. Actual: 37 of 37 pass. Script S21 on a bundle of the mutated copy shows the effect: after a failed Set Out Point the loupe's range read `0:02.00–0:03.20` (unsaved) against the catalog's in point only. Suggest a `FailedSaveTests` test over a library with a video (`VideoEditor`, as `aFailedEditSaveRestores…` does for the photo editor) and, optionally, S21 in `test-app.sh`.

**Q2 (Low). The Info tab, suggestions and History re-read, and the Info field's saved text, are unguarded.** Removing `descriptionRevision += 1; suggestionRevision += 1; historyChanged()` from `finishRestore` (or `restoreRevision: model.failedSaveRestores` from `MetadataSection`) leaves all tests passing. The revisions are plain observed properties, so one test can assert that each moved after a failed save; the field itself stays a manual check (P1).

**Q3 (Low). The restore's own re-read of the sidebar and of the source's total is unguarded, and for the paths I could drive it is redundant.** Removing the three sidebar reads from `restoreAfterFailedSaves`, or `sourceTotal = state.sourceTotal`, passes all tests. Each caller already refreshes its own sidebar part after its write (`afterPendingWrites { … refreshSidebar() }`, "what the catalog holds, should the write have failed"), which is why `aFailedAlbumChangeShowsTheCatalogsAlbum` would pass without the restore's reads. Either a test that fails a write whose caller doesn't refresh (nothing I found) or a note that the reads are a safety net.

**Q4 (Low). "Act only when the saved values differ" is unguarded.** Without that `guard` in `AdjustmentEditor.restoreSaved` all tests pass; the behaviour it protects (a gesture or open crop over values that were saved is left alone after an unrelated failed save) is shown only in the one real-app case S19 (a rating failing while an exposure edit is saved), not a gesture under way.

## What I could not check

- The Info tab's field and chips, and the suggestions chips, as the window shows them (SwiftUI, not in `accessibility` without an assistive app): P1, P3.
- The Activity popover's layout (glass pane, `snapshot` leaves it blank): P2.
- A failure during an open crop session or with the lens frame question up (the `NSAlert` blocks a scripted run; engineer and reviewer cover it by tests and reading).
- Keyword remove through the Info chip, keyword rename and delete, album delete through its confirmation, Auto Tone, Reset All, Remove Look and History revert: no script command reaches them without a key window or a click.
- The race windows inside the restore in the real app (see S24).
- A real full disk or read-only catalog; `failwrites` makes SQLite refuse the commit with `SQLITE_FULL`, as the status describes.
- A gesture (a slider drag) under way during the restore, a long import's reload stream, and the full `swift test` with Xcode 26.3 (only its build and `PhotoAppTests`).
- VoiceOver, macOS 15 and 26, HDR: not asked.

## For a person

Both checks use a scratch copy of the bundle on a scratch library made by `photobench`, with the debug script's `failwrites all` left on so every save fails and the app stays open (no `quit` in the script). Run these one at a time. The paths assume the worktree `/Users/randy/Projects/Gus/.claude/worktrees/agent-a162adfcf8a8e9988`; the main session's sign-off build command can replace the first four.

Build the bundle.

```
cd /Users/randy/Projects/Gus/.claude/worktrees/agent-a162adfcf8a8e9988 && Scripts/build-app.sh
```

Make six photos.

```
mkdir -p ~/gus-qa399 && cd /Users/randy/Projects/Gus/.claude/worktrees/agent-a162adfcf8a8e9988 && swift run -c release photobench generate --output ~/gus-qa399/photos --jpeg 6 --dng 0 --heic 0 --jpeg-size 1200x800
```

Make the scratch library from them.

```
cd /Users/randy/Projects/Gus/.claude/worktrees/agent-a162adfcf8a8e9988 && swift run -c release photobench import --library-root ~/gus-qa399/library --source ~/gus-qa399/photos --imageio
```

Copy the bundle under its own identifier, so your preferences are not touched.

```
rm -rf ~/gus-qa399/Gus.app && cp -R /Users/randy/Projects/Gus/.claude/worktrees/agent-a162adfcf8a8e9988/build/Gus.app ~/gus-qa399/Gus.app && plutil -replace CFBundleIdentifier -string me.sesser.gus.qa399 ~/gus-qa399/Gus.app/Contents/Info.plist && codesign --force --deep --sign - ~/gus-qa399/Gus.app
```

Optional, for P3: two suggestions for the first photo.

```
sqlite3 ~/gus-qa399/library/Library/catalog.sqlite "insert into keywordSuggestion(imageId,name,confidence,state) values (1,'sunset',0.9,0),(1,'beach',0.8,0)"
```

Start it (the library is the scratch one; the script gives IMG_00001 a saved title, turns saves off, and makes one rating fail so Activity already holds the warning).

```
open -n ~/gus-qa399/Gus.app --args --library-root ~/gus-qa399/library --debug-script "await grid; await keyboard; focus IMG_00001; metadata title Saved title; await writes; failwrites all; key 5; await writes"
```

(I ran this script's commands by launching the same executable directly and checked it leaves the app running and prints the warning; I did not run `open`, which activates the app.)

**P1. The Info tab's text field shows the saved value again** (status.md manual check 1; designer's review, manual checks). Steps: with IMG_00001 selected, open the Info tab (inspector) and find Metadata, Title: it reads "Saved title". Click in the field, type ` edited`, press Return. Expect: within a moment the field reads "Saved title" again (not "Saved title edited"); the photo stays unrated (the script's earlier `5` did not stick); Edit ▸ Undo and Redo are dimmed. Also look at the toolbar's Activity item: it shows a warning mark.

**P2. The two-line row in the Activity popover** (status.md manual check 2; review.md, Manual checks). Steps: click the Activity toolbar item. Expect a row titled Save Changes, first line "The change couldn't be saved. Photos are back to their saved values, and Undo and Redo were cleared." and below it "SQLite error 13: database or disk is full", both fully readable, wrapping (not cutting the first line), the reason visibly secondary. Press Return in the title field again to add a second failure: the row is the same one (same text), moved to the newest.

**P3 (optional, only if you ran the suggestions command). Suggestions stay suggested.** With IMG_00001 selected, in the Info tab click the suggestion "sunset" to accept it. Expect: after a moment it is still offered as a suggestion, not a keyword on the photo, and Undo stays dimmed.

When finished, quit the copy with ⌘Q, then clean up.

```
defaults delete me.sesser.gus.qa399
```

```
rm -rf ~/gus-qa399 ~/Library/Preferences/me.sesser.gus.qa399.plist "$HOME/Library/Saved Application State/me.sesser.gus.qa399.savedState"
```

## Not filed

- The script's own empty undo group: after a failed `duplicate` command `expect undo` reads an empty name instead of `-` until the next failure (the command's group holds no step). A script artefact, documented in `ui-checks.md`.
- A video's item badge read `edited false` after a relaunch although its trim is saved (`video print`/`video items`), and `Trimmed` only live; identical on `origin/develop`'s bundle. Not this branch, not investigated; a photographer may not see it (the grid's mark may not cover trims).
- `swift test` leaves preference files in `~/Library/Preferences` (`SourceViewSettingsTests-*`, `PresetsViewChoiceTests.*`, `VideoExportTests.*`, `photocore-tests-*`: 12 new ones in these runs, the folder holds thousands from earlier runs). Existing behaviour of the suites; I removed the ones this session made.
- A second burst with the same text and title merges into the first row in Activity (S1, S2): the status already notes it as by design of `ActivityLog`.
- The raw `SQLite error 13: database or disk is full` line: the designer's D5, already under Not filed in `review.md`.

## Follow-up

**Reruns after fixes.** I did not re-check these commits; this is what the main session relayed on 2026-12-15, and `code-review.md` (pass 5) and `status.md` are their record.

- Q1 (video editor restore had no test): Fixed, as reported: three new `FailedSaveTests` in commit `3f7bcb8`, each failing under the matching break of mine.
- Q2 (Info tab, suggestions and History re-read unguarded): Fixed, as reported, by one of those tests.
- Q4 ("act only when the saved values differ" unguarded): Fixed, as reported, by one of those tests.
- Q3 (the restore's own sidebar and total re-read unguarded, redundant with each caller's refresh): Not changed by design, as reported: the engineer kept the re-reads as defence in depth and said so in a comment.
- Code review pass 5 (commit `2a806fc`) had no finding, as reported.

**P items.**

- P1 (Info tab field shows the saved title again): checked by the owner at sign-off. The owner gave no separate description of what it showed; the sign-off answer below is the record.
- P2 (two-line warning in the Activity popover): checked by the owner at sign-off, on the same basis.
- P3 (suggestions stay suggested, optional): not run; the suggestions were not seeded in the owner's scratch library. Nothing left open.

## Sign-off

2026-12-15. The owner launched the scratch copy of the bundle with the P1/P2 command on a scratch library the main session prepared, ran the cleanup, and answered the question "Did the Title field go back and the Activity warning read well, and do you sign off on #399?" with:

> Sign off

Commit signed off: `2a806fc`, the branch head after code review pass 5 as relayed by the main session (it holds `3f7bcb8`). Checks left open: none (P3 was optional and not run). The owner gave no separate account of what P1 and P2 showed, so those two rest on the sign-off answer. Next: step 6 (the merge of `develop` and the full run), then the pull request.

## Safety

Before and after this session: a SHA-1 of a `stat` listing (name, size, mtime) of `~/Library/Application Support/Gus` `ffde2ef6a013f6e22b33605678893ee705befdb4` both times, with no file newer than the session's start; a SHA-1 of the sorted login-keychain `svce` and `acct` names `03146dc22110bc9950ecc943219bb091660f485c` both times (names only, nothing printed); no `Gus` or `Gus Importer` process and no `yes` loop left; the preference files this session made (my three `me.sesser.gus.debugtest.qa399*` and 12 test-suite ones) removed, the folder listing equal to the start; the worktree `git status` clean; the scratch folders `qa399-*` under the scratchpad removed after this file was written.
