# Say LUT, not look-up table, in everything a person reads: QA

Owner: qa-tester. Date: 2026-12-23. Step 4 of `docs/WORKFLOW.md`.
Tested: `feature/lut-labels` at `85136d56` (last source change `34f09b8b`),
against `origin/develop`, on an M4 Pro Mac, macOS 27.3 (26C62), SDK 27.3,
Swift 6.4.4. First run at `1c0d3402`; the rerun after the owner's findings at
sign-off is under **Follow-up**, and the sections before it describe the first
run unless they say otherwise.
Issue #432 (Complexity: Routine). The issue's body is the requirement.

## Verdict

Passes at `85136d56`. Criteria 1 to 4 hold by test, search and scripted runs of
the bundled app; criterion 5 is done at Ship. No findings. Four short checks
need a person (P1 to P4, rewritten for the LUT row's new layout).

## Builds and test runs

| Command | Result |
|---|---|
| `swift test` (full) | 2354 tests in 285 suites passed (1 known issue, `RAWDecodeTests`, #346), then 163 tests in 23 suites passed |
| `Scripts/build-app.sh all` | Both bundles built; 59 help topics (library book), 3 (importer book) |
| `Scripts/test-app.sh --bundle build/Gus.app` | 9 passed, 0 failed (45 s) |
| New and changed tests on `develop` (scratch copy) | Fail there, as they should (see below) |
| Signatures, `origin/develop..HEAD` | All 5 commits `G` |

`develop` (from `git archive`, outside the checkout) with this branch's
`LocalizationTests`, `InAppHelpTests`, `DegradedRenderTests` and
`DegradedRenderTextTests`, filtered to the new and changed tests:

- `noUIStringSpellsOutLookUpTable`: 46 issues.
- `lookUpTableIsSpelledOutOnce`: 2 issues.
- `DegradedRenderTextTests` (`theCaptionNamesTheTableAndSaysWhatToDo`,
  `exportLines`, `publishLines`): 6 issues.
- `DegradedRenderTests`, the export of a photo whose table is missing: 2
  issues (the `render` message with and without a library).

No app instance was left running, and nothing in the owner's library folder is
newer than the start of the run.

## Acceptance criteria

| AC | How | Evidence | Result |
|---|---|---|---|
| 1. No catalog value and no visible literal in `Sources/` says "look-up table"; `LocalizationTests` passes | Test, Script, search | `LocalizationTests.noUIStringSpellsOutLookUpTable` (catalog keys and English values), `everyUIStringHasACatalogEntry`, `everyCatalogEntryHasAnEnglishValueWithMatchingArguments`; `DegradedRenderTextTests`, `DegradedRenderTests`. Searches below. Runs A to J and `photocli`: every message seen says LUT | Pass |
| 2. The guide says LUT except once; topic headed "LUTs"; links resolve; both books build | Test, build, search | `InAppHelpTests.lookUpTableIsSpelledOutOnce`. Built books: the library book has the phrase once, in `luts.html` ("A LUT (look-up table, a .cube file) …"), title and heading "LUTs", linked from 5 pages, no broken link or anchor on any page; the importer book has neither the phrase nor a link to the topic | Pass |
| 3. No golden, migration, edit-stack key or pipeline version changes | Search, Test | The diff touches no file under `Sources/PhotoCore/Catalog`, `Edits`, `Preview` or `Tests/…/Goldens`; `currentPipelineVersion` is 15 as before. All 50 changed Swift hunks outside the catalog differ only inside string literals. A LUT applied in run B is stored as `"kind":"lookTable"`. `GoldenTests` pass in the full run | Pass |
| 4. `swift test`, `build-app.sh all`, `test-app.sh` pass; script commands matching a renamed title still work | Test, Script | The table above. `menuitems LUT` finds Import LUTs… and Browse LUTs…; `lutwindow page` prints `page LUTs` and `page import (2 of 3 LUTs)`; unknown names print "no LUT named Nope" (`lut` and `video lut`) | Pass |
| 5. `README.md` and `docs/SCOPE.md` use LUT for current behavior | n/a | Done at Ship, after sign-off | Pending (Ship) |

### Searches

- Catalog (2142 entries): the only match for any spelling of "look-up table"
  is the key `presetPackTool.lookUpTable`, an identifier whose value is "LUT
  Mapping". 33 entries mention LUT; none has a lowercase "lut".
- Swift literals in `Sources/` (comments and `comment:` arguments left out):
  that key, three `Logger.error` messages, and `PreviewService.summary`, whose
  one caller logs. None is shown to a person.
- `git grep` for "an LUT" and "a LUTs" over all tracked files: nothing. None in
  the built help books either.
- Guide: one match, the ruled one (also with lines joined). Every other "table"
  there is the camera's lens-correction table.
- Built app: the compiled strings match only the identifier key. The matches in
  the executable are `comment:` arguments, log messages and identifiers.

### Plural forms

A script formatted the four plural keys from the built bundle with 0, 1, 2 and
12. With 1: "1 LUT", "1 LUT added", "Imported 1 LUT.", "Its 1 LUT leaves the
list. Photos that use it keep their look." With the others: "LUTs", "them".
On screen, "Imported 2 LUTs." and "Imported 1 LUT." were seen (runs A, H).

## The designer's manual checks

M1 to M3 as rewritten in `review.md`, "Review of the heading removal".

| Check | Scripted | Left for a person |
|---|---|---|
| M1 no heading, Browse… under the menu | Control positions: left edges in line for None, a short, two built-in and a very long name; Browse… does not move with the name | P1 (the inspector is blank in a snapshot: label, truncation, crowding) |
| M2 check box column and tooltips | Box at the same x as the Effects, Vignette and Grain boxes; absent with None; the three tooltips read from the controls | P1 (the look of it) |
| M3 the box, menus and Undo | A click turns the LUT off and on (photo snapshot, History rows); menu titles; undo names through `adjust off` | P2 (menu state and a real click's Undo need a key window) |
| M4 video Look section | Button **Choose LUT…** and its tooltip | Nothing |
| M5 import count and remove alert | "Imported 2 LUTs.", "Imported 1 LUT."; the alert's two forms from the built bundle | P3 |
| M6 Help search | The phrase and "LUT" are on the LUTs page of the built book | P4 |

## Findings

None.

## Scripts

Each ran in a copy of the development bundle with the identifier
`me.sesser.gus.lutsqa.debugtest`, as `<copy>/Contents/MacOS/Gus
-ApplePersistenceIgnoreState YES --library-root <lib> --debug-script "…"`, all
exit 0. `<lib>` is a `photobench` library of four JPEGs and one video. `cubes`
holds two readable `.cube` files (Red Wash, Blue Wash) and one broken one,
`one` holds one (Green Wash). `<out>` is a scratch folder. Every snapshot named
here was looked at.

**A.** Menus and the browser's pages.
`await grid; print items; menuitems LUT; lutwindow importmenu cubes; lutwindow
page; lutwindow snapshot <out>/import.png; lutwindow importrun; print messages;
lutwindow page; lutwindow manage; lutwindow page; lutwindow snapshot
<out>/manage.png; lutwindow back; lutwindow snapshot <out>/browser-grid.png;
lutwindow close; luts; quit`
Showed **Adjust ▸ Import LUTs…** and **Browse LUTs…** (disabled, no key
window); **Import LUTs** with **Not a readable LUT**; `[Import LUTs] Imported 2
LUTs.`; **Manage LUTs** with **Add LUTs…** and "Photos that use a removed LUT
keep their look."; "Open a photo or video in the loupe to preview LUTs on it."

**B.** Apply a LUT to a photo.
`await grid; windowsize 1400 900; focus IMG_00001; loupe; await loupe;
inspector on; tab adjust; await render; lut Red Wash; await writes; await
render; expect undo LUT; print undo; menuitems Undo; history; scroll 700; wait
1; buttons; snapshot <out>/loupe-lut.png; accessibility any; print
announcement; quit`
`ok undo LUT`; buttons `LUT` (tip "Turn off LUT to compare"), `Red Wash` (tip
"Choose a LUT"), `Browse…` (tip "See every LUT on this photo, import and manage
LUTs").

**C.** History and a video's look.
`await grid; windowsize 1400 900; focus IMG_00001; loupe; await loupe;
inspector on; tab adjust; await render; scroll 1700; wait 1; buttons; click
1343 500; wait 1; print undo; history open; history wait; history; focus
MVI_00005; wait 2; tab adjust; video lut Blue Wash; await writes; video look;
print undo; history; buttons; print announcement; video items; grid; await
writes; quit`
History row `LUT` for the photo and for the video; `video look 'LUT: Blue
Wash'`; buttons `Choose LUT…` (tip "Choose a LUT as this video's look").

**E.** The group's checkbox names.
`await grid; focus IMG_00001; loupe; await loupe; inspector on; tab adjust;
await render; adjust off lookTable; await writes; print undo; menuitems LUT;
history open; history wait; history; undo; await writes; print undo; adjust on
lookTable; await writes; print undo; history wait; history; quit`
`undo 'Turn Off LUT'`; History rows `Turn Off LUT`, then `Undo Turn Off LUT`.

**F, G.** A missing LUT. F applies Red Wash to a second photo:
`await grid; focus IMG_00002; loupe; await loupe; inspector on; tab adjust;
await render; lut Red Wash; await writes; expect undo LUT; quit`
Then the `.cube` copies in the scratch library's `Library/LUTs` were deleted,
with its previews, and G ran:
`await grid; focus IMG_00001; loupe; await loupe; inspector on; tab adjust;
await render; print missingtable; lut Red Wash; print messages; grid;
selectall; export set dest=<out>/export; export run; print messages; publish
photos fake authorized; publish destination photos; publish sheet; publish
start; publish wait; publish results print; activity open; activity snapshot
<out>/activity.png; quit`
(`selectall` did nothing after the loupe, so one photo was exported.)
Activity: `[LUT “Red Wash”] Red Wash is missing from the library.`; the export
line "IMG_00001.JPG: its LUT “Red Wash” is missing from the library. Import it
again, or choose another LUT."; the publish result "not published: its LUT “Red
Wash” is missing …". The popover snapshot shows the same.

**H.** One LUT, and the remove alert.
`await grid; lutimport one One; print messages; luts; lutwindow open; lutwindow
manage; wait 1; lutwindow snapshot <out>/manage2.png; lutwindow click 717 70;
wait 1; alert; lutwindow snapshot <out>/alert2.png; quit`
`Imported 1 LUT.`; the click on the trash button opened nothing (P3).

**I.** Group on, the browser with a photo, a preset, a failed import.
`await grid; focus IMG_00003; loupe; await loupe; inspector on; tab adjust;
await render; lut Green Wash; await writes; adjust off lookTable; await writes;
print undo; adjust on lookTable; await writes; print undo; lutwindow open; wait
2; lutwindow snapshot <out>/browser-loupe.png; lutwindow close; preset save
Washed; preset; preset export <out>/washed Washed; print messages; failwrites
all; lutwindow importmenu cubes; lutwindow importrun; print messages;
failwrites off; quit`
`undo 'Turn On LUT'`; `presets Washed [LUT]`; "Could not import the LUTs:
SQLite error 13: database or disk is full".

**J.** That preset (copied to `washed.guspreset`) into a second library.
`await grid; preset summary <out>/washed.guspreset; wait 1; alert; alert press
OK; print messages; quit`
Alert: "Presets imported: 1", "LUTs added to the library: 1".

**K.** `await grid; focus IMG_00001; loupe; await loupe; lut Nope; video lut
Nope; lutwindow colorspace sRGB; quit`
"no LUT named Nope", "lutwindow colorspace needs a chosen LUT and a color
space".

**photocli**, on the library after run G:
`photocli render --version 1 --library-root <lib> --out r.png` gave "… its LUT
“Red Wash” (…) is not in the library"; `render <photo> --stack <stack naming a
LUT> --out s.png` gave "… its LUT “Gone” (…) needs a library: give
--library-root". Both wrote nothing.

## For a person

If you already made `$HOME/lut-qa-432`, a rebuild does not update its copy of
the app. Quit that copy, then run this in zsh before checking:

```zsh
cd /Users/randy/Projects/Gus/.claude/worktrees/lut-labels
Scripts/build-app.sh
rm -rf "$HOME/lut-qa-432/Gus.app"
cp -R build/Gus.app "$HOME/lut-qa-432/Gus.app"
plutil -replace CFBundleIdentifier -string me.sesser.gus.debugtest "$HOME/lut-qa-432/Gus.app/Contents/Info.plist"
codesign --force --deep --sign - "$HOME/lut-qa-432/Gus.app"
open -n "$HOME/lut-qa-432/Gus.app" --args --library-root "$HOME/lut-qa-432/lib"
```

First time only, the setup. It makes a scratch library, three sample LUTs and a
copy of the app with its own identifier. Don't open that copy any other way than
with `--library-root`, as in the last line: without it the copy opens your real
library.

```zsh
cd /Users/randy/Projects/Gus/.claude/worktrees/lut-labels
Scripts/build-app.sh
mkdir -p "$HOME/lut-qa-432/one" "$HOME/lut-qa-432/two"
swift run -c release photobench generate --output "$HOME/lut-qa-432/photos" --jpeg 4 --dng 0 --heic 0 --videos 1
swift run -c release photobench import --library-root "$HOME/lut-qa-432/lib" --source "$HOME/lut-qa-432/photos" --imageio
python3 -c 'import sys;[open(p,"w").write("LUT_3D_SIZE 2\n"+"".join(f"{r*a} {g*b} {bl*c}\n" for bl in (0,1) for g in (0,1) for r in (0,1))) for p,(a,b,c) in zip(sys.argv[1:],((1,.7,.7),(.7,.7,1),(.7,1,.7)))]' "$HOME/lut-qa-432/two/red.cube" "$HOME/lut-qa-432/two/blue.cube" "$HOME/lut-qa-432/one/green.cube"
cp -R build/Gus.app "$HOME/lut-qa-432/Gus.app"
plutil -replace CFBundleIdentifier -string me.sesser.gus.debugtest "$HOME/lut-qa-432/Gus.app/Contents/Info.plist"
codesign --force --deep --sign - "$HOME/lut-qa-432/Gus.app"
open -n "$HOME/lut-qa-432/Gus.app" --args --library-root "$HOME/lut-qa-432/lib"
```

A LUT with a long name, for P1 (after the setup, once):

```zsh
mkdir -p "$HOME/lut-qa-432/long"
printf 'TITLE "A Very Long Imported Look Name That Cannot Fit The Row"\n' | cat - "$HOME/lut-qa-432/one/green.cube" > "$HOME/lut-qa-432/long/long.cube"
```

- **P1 (M1, M2).** Open a photo, then the Adjust tab ▸ **Effects**. Expect no
  **LUT** heading: directly under **Effects**, a row labeled **LUT** with its
  menu, **Browse…** under the menu, their left edges in line, and no check box
  while the menu says **None**. Import the `long` folder (**Adjust ▸ Import
  LUTs…**), then choose **Warm**, **Teal and Orange**, the long name and
  **None** in turn: **Browse…** never moves and the long name ends in an
  ellipsis. With a LUT chosen, the check box at the right of the menu's line is
  in one column with the **Effects** heading's (and Vignette's and Grain's once
  you change them). The row does not crowd **Effects**, nor **Browse…** the
  **Intensity** slider.
- **P2 (M3).** With that window in front, the **Adjust** menu shows **Import
  LUTs…** and **Browse LUTs…**, enabled. Choose a LUT: **Edit** shows **Undo
  LUT**. Uncheck the box at the end of the row: the photo shows without the
  LUT, the box stays, the menu keeps the name, and **Edit** shows **Undo Turn
  Off LUT**. Check it again: the LUT is back.
- **P3 (M5).** **Adjust ▸ Import LUTs…**, choose `lut-qa-432/two` in your home
  folder and import; do the same with `one`. **Browse…** ▸ **Manage…**, then the
  trash button on `one`: "Its 1 LUT leaves the list. Photos that use it keep
  their look." Cancel. The trash button on `two`: "Its 2 LUTs leave the list.
  Photos that use them keep their look." Cancel. If you imported these in an
  earlier round, the collections are already there: go straight to **Manage…**.
- **P4 (M6).** **Help** menu ▸ the app's help. Search "look-up table", then
  "LUT": each finds the topic **LUTs**. If the topic is headed "Look-up
  tables", Help Viewer is showing an older installed book, not this build's.

For you to know, not a check: History entries saved before this change still
read "Look-Up Table", because the panel shows the stored label (`status.md`,
Requirements issues). The designer and the engineer recommend leaving them; the
decision is yours.

## Not filed

- No test pins the `photocli render` summary or the debug script's lines
  against the old term (also in `code-review.md`): checked here by search and
  by running them.
- `CLAUDE.md` still says "look-up table" (also in `code-review.md`):
  contributor guidance, outside the issue's scope.
- After an undo, `adjust on lookTable` on a group already on left `print undo`
  showing an empty name: the debug script's own undo group around a command
  that changes nothing, not app behavior.
- The debug script's `click` on a control that edits registers no undo (it is
  not among the commands that open an undo group): a script limit, older than
  this branch.
- On a launch's first layout, inspector text buttons measure 4 pt wider and
  **Browse…** sits 30 pt, not 28, under the menu; it settles after the first
  change. **Original** and **Sharpening Map** do the same, and left edges are
  unaffected.
- No test covers the row's layout: there is no view-test seam (`status.md`).

## Follow-up

### Rerun after the owner's findings at sign-off (2026-12-23, `85136d56`)

Changes since the first run: `4459c91f` (no **LUT** heading; its check box ends
the menu's row) and `34f09b8b` (**Browse…** always under the menu). They touch
`EffectsControls.swift` and two guide sentences; no test and no catalog entry.

| Command | Result |
|---|---|
| `swift test` (full) | 2354 tests in 285 suites passed (1 known issue, `RAWDecodeTests`, #346), then 163 tests in 23 suites passed |
| `Scripts/build-app.sh all` | Exit 0; 59 help topics (library book), 3 (importer book) |
| `Scripts/test-app.sh --bundle build/Gus.app` | 9 passed, 0 failed (45 s) |
| Signatures, `origin/develop..HEAD` | All 10 commits `G` |

The tests are the ones shown to fail on `develop` in the first run; not rerun
there. No app instance was left running, and nothing in the owner's library
folder is newer than the start of the run.

| AC | Result at `85136d56` | Evidence |
|---|---|---|
| 1 | Pass | The full suite. Catalog (2142 entries): only the key `presetPackTool.lookUpTable` matches. `git grep` of `Sources`, `Scripts` and the guide, comments left out: identifiers, three `Logger.error` messages, `PreviewService.summary` (log only). No "an LUT" or "a LUTs" outside this feature's folder, or in the built bundles |
| 2 | Pass | The guide has the phrase once (line 1487). "the LUT's is at the end of its own row, under **Effects**" and "the check box at the end of the **LUT** row" match the layout below and are in the built book (`the-adjust-tab.html`, `luts.html`) |
| 3 | Pass | `git diff origin/develop...HEAD` touches no golden, catalog, migration, `Edits` or `Preview` file; `currentPipelineVersion` is 15; `lookTable` is assigned as before, only the undo name differs |
| 4 | Pass | The table above; runs U to Z below |
| 5 | Pending (Ship) | |

The inspector is blank in a `snapshot`, so the row was checked with `buttons`,
`hit`, `print` and History; snapshots show the photo and the browser's sheet.
Launches as in **Scripts**, with the copy's identifier
`me.sesser.gus.lutsqa2.debugtest`, window 1400×900, the inspector at 300 pt
(its narrowest: `panes 1 0 1100` leaves it there). `<lib>` is a new
`photobench` library; `cubes` holds Red, Blue Wash and a broken file, `long`
one LUT with a 79-character name. All exited 0 except the one noted. Every
snapshot named was looked at.

**U. Import** (before the others).
`await grid; windowsize 1400 900; print items; menuitems LUT; lutwindow
importmenu <cubes>; lutwindow page; lutwindow snapshot <out>/import.png;
lutwindow importrun; print messages; lutimport <long> Long; print messages;
luts; quit`
**Import LUTs** page with **Not a readable LUT**; "Imported 2 LUTs.", "Imported
1 LUT."; menus **Import LUTs…** and **Browse LUTs…**.

**V. Positions by name**, and with the inspector dragged wider.
`await grid; windowsize 1400 900; focus IMG_00003; loupe; await loupe;
inspector on; tab adjust; history close; await render; scroll bottom; wait 1;
print undo; buttons;` then for each of Red, Warm, Teal and Orange, the long
name and none: `lut <name>; await writes; await render; scroll bottom; wait 1;
print adjust exposure; buttons;` then `panes 1 0 900; panes; scroll bottom; wait 1; buttons; lut <long
name>; await writes; await render; scroll bottom; wait 1; buttons; quit`

- Menu and **Browse…** share a left edge (x 1197.5 to 1198) for every name, the
  same as the **Color Space** menu's. **Browse…** stays at y 429 under all four
  LUT names, 28 pt under the menu. At 420 pt wide it is still under the menu.
- The long name's menu is 133 pt wide and stops short of the box (truncated).
- With **None** there is no control named LUT; with a LUT, one check box at the
  end of the menu's line, x 1343, tip "Turn off LUT to compare". Tips "Choose a
  LUT" and "See every LUT on this photo, import and manage LUTs".
- The **Effects** heading's center is 26 pt above the menu's: no heading row
  between them.
- The same positions with the launch argument `-AppleShowScrollBars Always`:
  `await grid; windowsize 1400 900; focus IMG_00004; loupe; await loupe;
  inspector on; tab adjust; history close; await render; panes; panes 1 0 1100;
  panes; lut <long name>; await writes; await render; scroll bottom; wait 1;
  buttons; lut Warm; await writes; await render; scroll bottom; wait 1; buttons;
  lut none; await writes; await render; scroll bottom; wait 1; buttons; focus
  MVI_00005; wait 2; tab adjust; video lut Red; await writes; video look;
  buttons; grid; await writes; quit`

**W. The check box column**, with Vignette and Grain changed.
`await grid; windowsize 1400 900; focus IMG_00001; loupe; await loupe;
inspector on; tab adjust; await render; wait 1; snapshot <out>/lut-on.png;
adjust vignette -30; adjust grain 20; await writes; await render; scroll bottom;
wait 1; buttons; click 1343 401; wait 1; await writes; await render; print undo;
menuitems Undo; buttons; snapshot <out>/clicked.png; click 1343 401; wait 1;
await writes; await render; print undo; buttons; print announcement; history
open; history wait; history; quit`
(IMG_00001 had Warm from an earlier launch.) The boxes of **Effects**,
**LUT**, **Vignette** and **Grain** are all at x 1343. The clicks landed on the
**Effects** heading's box, which turned the LUT, Vignette and Grain boxes off and
on together (History: `Turn Off Effects`, `Turn On Effects`).

**X. A click on the box.**
`await grid; windowsize 1400 900; focus IMG_00002; loupe; await loupe;
inspector on; tab adjust; history close; await render; wait 1; scroll bottom;
wait 1; buttons; snapshot <out>/on.png; click 1343 397; wait 1; await writes;
await render; wait 1; print undo; menuitems Undo; buttons; snapshot
<out>/off.png; click 1343 397; wait 1; await writes; await render; wait 1;
print undo; menuitems Undo; buttons; snapshot <out>/on-again.png; history open;
history wait; history; history close; quit`
The box goes off (tip "Turn on LUT") and on again; the menu keeps **Warm**.
`off.png` shows the photo without the LUT (a sampled blue of 197, against 181
with it and 196 before it was applied). History: `LUT`, `Turn Off LUT`, `Turn
On LUT`. `print undo` stays empty after a `click`: the script opens no undo
group for it, so `registerUndo` raises (seen in the system log), the same for
the **Effects** heading's box. A real click is P2.

**Y. Undo names.** Two launches.
`await grid; windowsize 1400 900; focus IMG_00003; loupe; await loupe;
inspector on; tab adjust; history close; await render; expect undo -; lut Red;
await writes; await render; expect undo LUT; print undo; adjust off lookTable;
await writes; await render; print undo; expect undo Turn_Off_LUT; quit`
`await grid; windowsize 1400 900; focus IMG_00003; loupe; await loupe;
inspector on; tab adjust; history close; await render; adjust on lookTable;
await writes; await render; print undo; quit`
`LUT`, `Turn Off LUT`, `Turn On LUT`. The first launch exits 1 at its last line:
`expect` takes one word, so that check was wrong, not the app.

**Z. A missing LUT, Browse… and Manage.** Red's copy under `<lib>/Library/LUTs`
and the previews deleted, then:
`await grid; windowsize 1400 900; focus IMG_00003; loupe; await loupe;
inspector on; tab adjust; history close; await render; print missingtable;
scroll bottom; wait 1; buttons; snapshot <out>/missing.png; print messages;
adjust off lookTable; await writes; await render; print undo; buttons; adjust on
lookTable; await writes; await render; print undo; click 1233 429; wait 1;
lutwindow page; lutwindow snapshot <out>/browser.png; lutwindow manage;
lutwindow page; wait 1; lutwindow snapshot <out>/manage.png; lutwindow back;
lutwindow close; quit`
`missingtable = Red`. The note's space appears between **Browse…** and
**Color Space** (47 pt more than without it); its text was not read in this run
(`DegradedRenderTextTests` pins it, and the file is unchanged). The box still
shows and switches (`Turn Off LUT`, `Turn On LUT`). The click opened the browser
(`page LUTs`); **Manage LUTs** shows **Add LUTs…** and "Photos that use a removed
LUT keep their look."

The video at the end of run V's scroll bar launch: **Choose LUT…**, tip "Choose
a LUT as this video's look" (that launch ran after Red's copy was deleted, and
said "Red is missing from the library.").

### Owner's sign-off

- **Signed off:** 2026-12-23, by the owner, as relayed by the main session. After
  being given the "For a person" list (P1 to P4) for `6112756a` and asked "Do
  you sign off on this, with old History entries left as they are?", the owner
  answered "Sign off".
- **Commit signed off:** `6112756a` (`feature/lut-labels`, issue #432). Code
  under test: `85136d56`; the last source change was `34f09b8b`, and the commits
  after it change only files in this folder.
- **Checks left open:** none named by the owner. No findings reported. Which of
  P1 to P4 the owner ran was not reported.
- **Ruling on the Requirements issue:** History entries saved before this change
  keep reading "Look-Up Table": no display-time swap and no migration.
- **Still pending:** criterion 5 (`README.md`, `docs/SCOPE.md`), at Ship.
