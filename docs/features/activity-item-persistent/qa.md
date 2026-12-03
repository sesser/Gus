# Activity item that stays: QA

Owner: qa-tester. Date: 2026-12-03. Step 4 of `docs/WORKFLOW.md`.
Tested: `feature/activity-item-persistent` at 9b3979f, on a Mac16,8 (Apple M4 Pro), macOS 27.2.1 (26B131), Xcode 27.2 (the bundle records SDK 27.2, minimum 15.0).
Issue #327, Complexity Routine. Criteria: the PRD (the issue body, AC1 to AC11), [design.md](design.md), [status.md](status.md), [code-review.md](code-review.md) (two passes, no open findings), [review.md](review.md) (pass, manual checks M1 to M7).

## Verdict

Passes. All 11 acceptance criteria hold on the bundle and in the tests, there are no findings for the engineer, and the pre-fix and develop runs show what changed. Five checks remain for a person (P1 to P5): the look of the real toolbar item, the long list, ⌘0 pressed, the drawn menu, and a link-making run with a real mouse.

Safety: no instance was running at the end, the owner's library folder (`~/Library/Application Support/Gus/Library`) has no file newer than my start, `git status` is clean, and every launch was a shell-started copy of the bundle with its own identifier and `--library-root` on a scratch library (no `open`, no activated launch, no clipboard command, no `UPDATE_GOLDENS`).

## Runs

| What | Command | Result |
|---|---|---|
| Full suite | `swift test` | 1798 tests in 241 suites passed, exit 0 |
| Bundle | `Scripts/build-app.sh` | Built and signed `build/Gus.app` (bundle id `me.sesser.gus`; SDK 27.2 in `vtool -show-build`) |
| Fails without the fix | HEAD's `BrowserStateTests.swift` run against a scratch copy of `7ba95d7` (the tree before the C1 fix): `swift test --filter ActivityLogTests` | 12 of 14 pass; `aRepeatOfAnUnreadMessageIsCountedOnce` (`log.unseenCount == 1`, the badge, and the warning case) and `theUnreadCountMatchesAnIndependentCountInEverySequence` (count and warning flag, 132 issues) fail. As the engineer says, `twentyOneDistinctMessagesKeepTwentyAndARepeatMovesToTheEnd` passes on the old code; the C1 tests are the ones that pin the fix |
| Develop, for comparison | `git archive develop` into a scratch folder, `Scripts/build-app.sh` there, copy with identifier `me.sesser.gus.debugtest.develop` | Script D1 below |

## Acceptance criteria

`S` = a script below, run on a copy of the bundle (identifier `me.sesser.gus.debugtest`, ad hoc signed) with `--library-root` on a scratch library from `photobench`. The window of those runs is 760x532 points. The item is at 410,26.

| AC | How | Evidence | Result |
|---|---|---|---|
| AC1 | Script | S1: fresh library, `item rest … itemOnScreen true messages 0`; a click on the item at 410,26 opens (`popover true on screen true`, "Nothing is running." at 346x70), a second click closes, `itemOnScreen true` throughout. The `toolbar` list contains `activity` | Pass |
| AC2 | Script; Person | S4 and S5: a running publish run shows `item job`, and when it ends the item is back (`item rest`); `itemOnScreen true` at every step; the `toolbar` item list is the same at rest and with a job (`… activity NSToolbarFlexibleSpaceItem import export publish mode size filter search inspector`). That the other items do not move is a look: P1 | Pass for presence; the no-shift look is Open (P1) |
| AC3 | Script | S6: a real export of 230 photos to a scratch folder; `item job jobs [Export to “export-out” (toolbar: Export to “export-out”) \| 42 of 230]`; the open popover (snapshot read) shows the title, "52 of 230", the bar and Stop; `activity click 292 39` stops it ("Export stopped after 68 photos.", 68 files written). Also S4/S5 with a held publish run (Stop works, "Stopping. Waiting for “Home” to answer…") | Pass |
| AC4 | Test; Script; Person | Test `ActivityLogTests.theBadgeIsTheCountTheWarningOrNothing`. S2: post info → `item unread 1 … help '1 unread message'`; post warning → `item warning 2 … help '2 unread messages, including a warning'`. `activity badge` draws rest, 1, 12, 20 and warning, light and dark (read as images: a capsule with digits, or a triangle with "!", a different shape and glyph in each state, no hue). The toolbar's glass is blank in a window snapshot, so the real item is P1 | Pass; the real item's look is Open (P1) |
| AC5 | Test; Script | Test `openingThePopoverReadsTheMessagesAndKeepsThem`. S2: two unread, `activity open` → `unseen 0 … messages 2`; close and open again → `messages 2`, `print messages` lists both | Pass |
| AC6 | Test; Script | Test `clearRemovesTheMessagesAndTheUnreadStateAndNothingElse`. S2b: a real click on Clear (290,168) → `messages 0 … size 346x70`, snapshot shows "Nothing is running.", `item rest`. S5b: with a publish job running, a click on Clear (290,195) → `messages 0`, the job row still listed (`item job`, 346x119), and a click on Stop (292,39) still stops it | Pass |
| AC7 | Test; Script | Test `twentyOneDistinctMessagesKeepTwentyAndARepeatMovesToTheEnd` (asserts `== 20`, last text, one row, `.count(20)`). S3: 21 posts then a repeat of `m5` → `messages 20`, `m0` gone, one `m5`, last, `item unread 20`; the open popover (snapshot) scrolls at 346x459 with Clear pinned below | Pass |
| AC8 | Test; Script; Person | Test `theToggleOpensOnTheAnchorAskedForAndClosesWhateverItIs`. S1: `activity toggle` opens with an empty log (anchor `item`), a second `toggle` closes. S2, S5: with messages and with a job. S10: `menuitems` → `Window/Activity key cmd+"0" (after a separator)`, between Zoom and the window list (Library, Import, Bring All to Front). `print menustate` → `showActivity true` at rest, `false` in review and with the Publish sheet up, `true` again after. In a scripted launch (no key window) the item itself reads disabled and `menupress Activity` refuses: the drawn menu and ⌘0 pressed are P3 and P4 | Pass by script; Open (P3, P4) |
| AC9 | Script | S8: link-making publish run (fake server, `publish link on`), `publish results close`, `activity open; activity close; activity open` → the message is listed with Show Results…; `activity click 105 138` → popover closed, `publish opening up true` (the results sheet shows the run), `messages 1`; after closing the sheet and Clear, `publish menu` still says `results enabled … copyShareLink enabled` | Pass |
| AC10 | Test; Script | Tests `ActivityItemPersistenceTests.theLogNeverLeavesMemory` and `theItemNeverReadsAMessageForItsHelpOrItsValue` (both read sources). S7, S8, S9: a link run with a password: 0 matches of `/share/` and of the password in the whole output of each run; `grep -a` of the scratch library for the password, `/share/` and the messages' text: 0 files; the copy's preferences hold the app's usual keys and none for Activity, and a branch and a develop copy of the same run (S9 on both, fresh identifiers, `wait 3` before `quit`) leave the same preference keys and the same set of library files; a second launch on the library: `messages 0`. Note: the message itself says "the network “127.0.0.1:53610” is on" (the server's host, #326's text, untouched by this branch); it never carries the link's key or path | Pass |
| AC11 | Script | The `activity` commands `open`, `close`, `toggle`, `window`, `clear`, `post`, `snapshot`, `click`, `badge`, plus `print activity` (item state, popover, anchor, on screen, `itemOnScreen`, count, help, last), `toolbar visible on|off` and `print menustate` all ran (S1 to S11). `activity post warning` with no text prints a refusal (engineer's C4; seen in the source, not rerun) | Pass |
| R12 | Script | `help '1 unread message'`, `help '2 unread messages, including a warning'`, `help '20 unread messages'`, `help '-'` at rest (tooltip `Activity`), from the badge only; no VoiceOver check requested | Pass |

Anchors and states beyond the numbered criteria (design §8, §5), all by script:

- Toolbar hidden (`toolbar visible off`): `itemOnScreen false`; `activity toggle` opens on the window anchor (`anchor window … at 167,42`); a second `toggle` closes; toolbar on again: `itemOnScreen true`, `anchor item … at 237,39`. `activity window` with the item visible opens on the window anchor at 167,62.
- Read on open (design §5): a publish run that ends under an open popover leaves `unseen 0 … messages 1` (S4); closing and reopening lists the message. A link run that ends with the sheet up leaves `item unread 1` after the sheet is closed (the owner's ruling that the sheet opening does not read it, S7).
- Review mode: entering it closes an open popover (`popover false`); `showActivity false`; after leaving it `true` (S11). The script's own `activity toggle` is not gated by that state, as `menupress` would be.
- With a job running the popover opens further right (`at 332,36`, the item is wider) and the job row, Stop and the message list all show (S5 snapshot read).

## Develop and branch, side by side (the change of record)

Script D1 (an Add Folder import posts "Imported: 5. Already in the library: 0."; then open and close Activity, then try to open again):

| Step | develop (`0c2a2a7`) | branch |
|---|---|---|
| After the import | `activity visible true … unseen 1` | `item unread 1 … help '1 unread message'` |
| Opened | `popover true on screen true`, unseen 1 | `popover true`, `unseen 0`, `messages 1` |
| Closed | `activity visible false` (the item is gone) | `itemOnScreen true`, `messages 1` |
| Open again | `the Activity item is not shown`, nothing opens | `popover true on screen true`, the message is listed |

So on develop a message is read once and the route back is gone; on the branch the item stays and the message is found again.

## Findings

None for the engineer. Observations, none needing a fix:

- Q-note 1 (no action). The two-digit badge ("12", "20") overlaps the top lines of the symbol and the triangle overlaps its corner (the `activity badge` images). The designer accepted the placement (review.md ruling 1); P1 is where a person judges it.
- Q-note 2 (no action). The popover's snapshot comes out with a rainbow border and a flat pink fill, which is how the glass popover is drawn by `WindowSnapshot`, not a defect: the same border shows on develop's popover (D1 snapshot). The text and controls in it are legible and were read in every snapshot.
- Q-note 3 (for Ship). `docs/SCOPE.md` ll. 215 to 217 still describe `showsItem` and the old rule, `docs/UI_REDESIGN.md` l. 279 its sentence; both are the product manager's at Ship, as `status.md` and `review.md` say.
- Q-note 4 (test strength). `theLogNeverLeavesMemory` and `theItemNeverReadsAMessage…` read source text for words; they would catch the obvious regressions, not a new route to disk through an unnamed API. The scripted greps above (output, library, preferences) are the behavioral check for AC10.

## Scripts

Setup (zsh), once. `S` is a scratch folder; the copy of the bundle has its own identifier:

```
S=<scratch folder>
.build/release/photobench generate --output $S/src --jpeg 12 --dng 0 --heic 0
.build/release/photobench import --library-root $S/lib --source $S/src
Scripts/build-app.sh
mkdir -p $S/branch && cp -R build/Gus.app $S/branch/Gus.app
plutil -replace CFBundleIdentifier -string me.sesser.gus.debugtest $S/branch/Gus.app/Contents/Info.plist
codesign --force --deep --sign - $S/branch/Gus.app
cp -R $S/lib $S/lib-a
timeout 120 $S/branch/Gus.app/Contents/MacOS/Gus --library-root $S/lib-a --debug-script "<script>"
```

A fresh copy of the library (`cp -R $S/lib …`) for each run that publishes. The develop copy was made the same way from `git archive develop` in another folder, identifier `me.sesser.gus.debugtest.develop`.

`P` (prefix that saves the fake server as "Home", from #326's QA):

```
wait 3; sidebar all; search; wait 1; selectall; print selection; import server fake start 2; import server fake fault permissions all; publish sheet; publish serversheet add; publish serversheet field name Home; publish serversheet field address fake; publish serversheet field key fake; publish serversheet confirm on; publish serversheet submit; wait 2; publish stacking off
```

**S1** (AC1, AC8 with an empty log, anchors):

```
wait 2; print activity; click 410 26; wait 1; print activity; activity snapshot $S/s1-open.png; click 410 26; wait 1; print activity; activity toggle; print activity; activity toggle; print activity; activity window; print activity; activity close; print activity; menupress Activity; print activity; quit
```

Showed: `item rest … itemOnScreen true messages 0`; click opens (`popover true anchor item on screen true at 237,39 size 346x70`), click closes; `toggle` opens and closes; `window` opens with `anchor window … at 167,62`; `menupress Activity` prints `menu item Activity is disabled` (no key window in a scripted launch). Snapshot: "Nothing is running."

**S2** (AC4, AC5, rest of AC11):

```
wait 2; activity post first info message; print activity; activity post warning second a warning; print activity; activity badge $S/s2-badge; activity open; print activity; activity snapshot $S/s2-open.png; activity close; print activity; activity open; print messages; print activity; quit
```

Showed: `item unread 1 … help '1 unread message'`, then `item warning 2 … help '2 unread messages, including a warning'`; open → `unseen 0 … size 346x207 … messages 2`; close and reopen list both. The badge PNGs (light, dark): rest, "1", "12", "20", the triangle. The open snapshot: two rows (warning triangle and info circle symbols), a divider and Clear.

**S2b** (AC6):

```
wait 2; activity post first info message; activity post warning second a warning; activity open; print activity; activity click 290 168; print activity; print messages; activity snapshot $S/s2b-cleared.png; activity close; print activity; quit
```

Showed: size 346x207 with 2 messages; after the click on Clear `messages 0 size 346x70`, no rows; snapshot "Nothing is running."; `item rest`.

**S3** (AC7, long list):

```
wait 2; activity post m0; activity post m1; … activity post m20; print activity; print messages; activity post m5; print activity; activity open; activity snapshot $S/s3-open.png; print activity; activity clear; print activity; activity close; quit
```

(`activity post m<i>` for i from 0 to 20, spelled out in the run.) Showed: `messages 20 … unread 20`, `m0` gone, rows m1 to m20; the repeat of `m5` → still 20, `last … m5`; the open popover is 346x459 with the list cut at the bottom edge and Clear pinned; `activity clear` → `messages 0 size 346x70`.

**S4** (AC2, read on open, with a held run):

```
P; print activity; import server fake fault hold on; publish press; wait 1; print activity; publish job; activity open; print activity; activity snapshot $S/s4-job.png; import server fake fault hold off; publish wait; print activity; activity snapshot $S/s4-after.png; activity close; print activity; activity open; print activity; activity close; quit
```

Showed: `item job jobs [Publish to “Home” (toolbar: …) | Uploading 2 of 12] … itemOnScreen true`; the popover with a job at `332,36` size 346x119 (title, "Uploading 2 of 12", bar, Stop); the run ended under the open popover: `item rest … unseen 0 … messages 1`, the row "Published 12 photos." with Show Results… and Clear; after close and reopen the message is still there.

**S5, S5b** (AC2, AC3, AC6 with a job):

```
P; import server fake fault hold on; publish press; wait 1; toolbar; activity post posted while the job runs; print activity; activity open; print activity; activity snapshot $S/s5-jobmsg.png; activity close; print activity; quit
```

```
P; import server fake fault hold on; publish press; wait 1; activity post posted while the job runs; activity open; activity click 290 195; print activity; activity snapshot $S/s5b-clear-with-job.png; activity click 292 39; wait 1; print activity; import server fake fault hold off; publish wait; wait 1; print activity; activity snapshot $S/s5b-end.png; activity close; print activity; quit
```

Showed: the item shows `job` while the run holds, with `unseen 1` for the message posted meanwhile and no badge; the toolbar list is the same as at rest; after the click on Clear `messages 0` and the job still listed; Stop → "Stopping. Waiting for “Home” to answer…", then "Publishing stopped. Photos on the server: 2 of 12." (`publish activity` lines), `item rest`, `messages 1`.

**S6** (AC3, a real export; library of 230 photos made with `photobench generate --output $S/src-big --jpeg 30 --jpeg-size 6000x4000`, then `import`; scratch folder deleted afterwards):

```
wait 3; sidebar all; search; wait 1; selectall; export window; export set dest=$S/export-out format=jpeg size=full reveal=off; export run nowait; wait 2; print activity; activity open; wait 1; activity snapshot $S/s6-export.png; activity click 292 39; wait 3; print activity; print messages; activity snapshot $S/s6-after.png; quit
```

Showed: `item job jobs [Export to “export-out” … | 42 of 230]`; the snapshot has the title, "N of 230", the bar and Stop; after Stop `item rest … messages 1`, "Export stopped after 68 photos.", 68 files in the folder.

**S7, S8, S9** (AC9, AC10; `L` = `publish link on; publish link password QAPW-7f3a91zk; publish link confirm QAPW-7f3a91zk; publish start; publish wait; wait 1`):

```
P; L; publish opening; print activity; publish results close; wait 1; publish opening; print activity; activity open; print activity; print messages; activity snapshot $S/s7-open.png; activity close; print activity; quit
```

```
P; L; publish results close; wait 1; activity open; activity close; activity open; print activity; activity click 105 138; wait 1; print activity; publish opening; publish results print; publish results close; wait 1; activity open; activity click 290 183; print activity; publish opening; publish menu; quit
```

```
P; L; publish results close; wait 1; activity open; print activity; activity close; quit
```

Showed: after the run `up true` (#326's auto-open); after closing the sheet `item unread 1 … help '1 unread message'` (not read by the sheet), `publish opening up false`; open → `unseen 0`, the message with Show Results… and Clear; Show Results… click → popover closed, `up true`, the message still in the list; Clear after → `messages 0`, `publish menu` with Publish Results and Copy Share Link enabled. Output of each run: 0 matches of `/share/` and of `QAPW`. `grep -a` of the library copy and the copy's preferences: 0 matches of the password, `/share/` and the messages' text. A second launch on the same library: `item rest … messages 0`. S9 also ran on a develop copy (`wait 3; quit` at the end) and the preference keys and the library's file set were the same.

**S10, S11** (AC8, menu state, anchors, review):

```
wait 2; menuitems; print menustate; toolbar visible off; wait 1; print activity; activity toggle; print activity; activity snapshot $S/s10-window-anchor.png; activity toggle; print activity; toolbar visible on; wait 1; activity toggle; print activity; activity toggle; print activity; review on; wait 1; print menustate; print activity; review off; wait 1; publish sheet; print menustate; publish cancel; wait 1; print menustate; quit
```

```
wait 2; activity open; print activity; review on; wait 1; print review; print menustate; print activity; activity toggle; print activity; review off; wait 1; print menustate; quit
```

Showed: `Window/Minimize`, `Window/Zoom`, `Window/Activity key cmd+"0" … (after a separator)`, `Window/Library`, `Window/Import`, `Window/Bring All to Front`; `showActivity` true, false (review), false (Publish sheet), true (after Cancel); hidden toolbar → `itemOnScreen false`, window anchor at `167,42`; entering review closes an open popover.

**D1** (develop and branch; run on each bundle with its own library copy):

```
wait 3; addfolder $S/src2; waitimport; wait 1; print activity; print messages; activity open; print activity; activity snapshot $S/d1-open.png; activity close; wait 1; print activity; print messages; activity open; print activity; print messages; quit
```

(`src2`: five JPEGs from `photobench generate --jpeg 5 --dng 0 --heic 0 --videos 0`.) Showed: the table above.

**Launch without `quit`** (checked on the copy, then the process killed by its id): the app stays up after a script with no `quit`, which is what the owner's commands below rely on. The fake server started by a script stays up with the app (`import server fake start 2; import server add Home fake` listed `Home http://127.0.0.1:<port>`).

## For a person

Run these on a scratch library, never the real one. The owner has said no VoiceOver and no macOS 15 or 26 checks; none is asked. Numbers: P1 to P5. "E-M" is the engineer's check in `status.md`, "D-M" the designer's in `review.md`.

Commands (zsh, from the repository):

```
cd /Users/randy/Projects/Gus
git checkout feature/activity-item-persistent
Scripts/build-app.sh
mkdir -p /tmp/gus-qa-327/src
swift run -c release photobench generate --output /tmp/gus-qa-327/src --jpeg 24 --dng 0 --heic 0 --videos 0
swift run -c release photobench import --library-root /tmp/gus-qa-327/lib --source /tmp/gus-qa-327/src
open -n build/Gus.app --args --library-root /tmp/gus-qa-327/lib
```

To have messages without doing work, launch with a script that posts them and has no `quit` (the app stays open). Quit the running copy first (⌘Q) before each launch:

```
open -n build/Gus.app --args --library-root /tmp/gus-qa-327/lib --debug-script "wait 2; activity post one information; wait 1"
open -n build/Gus.app --args --library-root /tmp/gus-qa-327/lib --debug-script "wait 2; activity post warning one warning; wait 1"
posts=""; for i in {1..12}; do posts="$posts activity post message $i; "; done
open -n build/Gus.app --args --library-root /tmp/gus-qa-327/lib --debug-script "wait 2; $posts wait 1"
posts=""; for i in {1..20}; do posts="$posts activity post message $i with enough words in it to run on to a second and a third line of text so the rows are tall; "; done
open -n build/Gus.app --args --library-root /tmp/gus-qa-327/lib --debug-script "wait 2; $posts wait 1"
```

The launches use the real bundle's preferences (toolbar layout, window frame). To leave them alone, copy the bundle, give it another identifier (`plutil -replace CFBundleIdentifier -string me.sesser.gus.qa327 <copy>/Contents/Info.plist`, then `codesign --force --deep --sign - <copy>`) and open the copy the same way.

**P1. The real toolbar item** (E-M1, D-M1, D-M7; AC2 no shift, AC4 look). Launch each of: no messages; one information message; twelve messages; one warning. Look at the Activity item in the toolbar (the glass is blank in my snapshots):
- Rest, "1", "12" and the triangle are told apart at a glance, without relying on color.
- The badge is not clipped by the capsule's end, in particular with two digits, and the number or "!" is readable against the symbol it partly covers.
- The item's width does not change when the badge appears or goes, and the symbol does not look off-center or the item taller next to Export and Publish.
- Same in Dark, and with Increase Contrast and Reduce Transparency on (System Settings ▸ Accessibility ▸ Display).
- Start a job (File ▸ Export of a few photos) and watch the neighbors: Import, Export, Publish, the mode and size controls do not move when the job starts or ends.

**P2. The long list** (E-M2, D-M2). Launch with the twenty long messages, in a laptop-size window, click the item:
- The list scrolls (trackpad or wheel), Clear stays in view under it, nothing is cut at the screen's edge, and the popover does not visibly jump or resize as it opens.
- Click Clear: the list is empty, "Nothing is running." shows and the badge is gone.
- With a job running (start an Export of a few photos first, or a publish with P5's setup), Stop and Clear both respond to a real click.

**P3. ⌘0** (E-M3, D-M3, AC8). With the item visible:
- ⌘0 opens the list under the item with the arrow pointing at it; ⌘0 again closes it, never a second one.
- With the popover open, say whether ⌘0 closes it or does nothing (either is accepted, design §7); Escape and a click outside must close it in both cases, and afterwards the badge and Window ▸ Activity must still work.
- View ▸ Hide Toolbar, then ⌘0: the list opens at the top of the browser area under where the toolbar was, arrow pointing up; ⌘0 or Escape closes it; View ▸ Show Toolbar restores the item.
- With the ⌘K keywords panel open: nothing stacks.
- Narrow the window as far as it goes: the item stays in view (the engineer found it does not overflow); if it does move into the overflow menu, ⌘0 must still open the list.

**P4. The drawn menu** (E-M4, D-M4, AC8). Open Window: Activity ⌘0 is under Zoom after a separator and above the window list, and is enabled with an empty log (nothing posted, nothing running). It is dimmed while a sheet is up (File ▸ Export…, File ▸ Publish…) and in review mode (F), and no list is left open after entering review or opening a sheet.

**P5. A link-making run with a real mouse** (E-M5, D-M5, AC9). Needs a saved Immich server: the owner's own (File ▸ Publish… ▸ add the server, and a real run against it makes a real share link), or the fake server, which is only a test stand-in and lives as long as the app. For the fake one, launch with:

```
open -n build/Gus.app --args --library-root /tmp/gus-qa-327/lib --debug-script "wait 3; import server fake start 2; import server fake fault permissions all; import server add Home fake; wait 1"
```

Select a few photos, File ▸ Publish… (server Home), turn Share Link on, Publish. Then:
- The results sheet opens by itself. Close it with Done: the item shows an unread badge (the message was not read by the sheet).
- Click the item: the badge goes, the message is listed with Show Results…; click Show Results…: the list closes and the results sheet opens; close the sheet.
- Open Activity again: the message is still there. Click Clear: the list is empty. File ▸ Publish Results… still opens the results and File ▸ Copy Share Link still works (the clipboard is written by that command: skip it if you do not want your clipboard replaced).

Covered by script and so not asked of a person: read on open and a message posted under an open popover (D-M6), Clear's effect, the 20-message limit, the anchors and the menu state.

## Follow-up

### Owner's sign-off

- **Signed off:** 2026-12-03, by the owner, after the "For a person" checks P1 to P5.
- **Commit signed off:** `ed3fc31` (this QA commit). Code under test: `9b3979f`; the last source change was `6263374`, with nothing under `Sources/`, `Tests/`, `Scripts/` or `Package.swift` since.
- **Checks left open:** none. The owner named none.

| P | Covers | Done by the owner |
| --- | --- | --- |
| P1 | E-M1, D-M1, D-M7 (AC2, AC4) | 2026-12-03 |
| P2 | E-M2, D-M2 | 2026-12-03 |
| P3 | E-M3, D-M3 (AC8) | 2026-12-03 |
| P4 | E-M4, D-M4 (AC8) | 2026-12-03 |
| P5 | E-M5, D-M5 (AC9) | 2026-12-03 |

No findings were open at sign-off, and no rerun was needed. Nothing was added to the standing manual-checks issue (#82), since no check is left open.
