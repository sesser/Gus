# Say LUT, not look-up table, in everything a person reads: QA

Owner: qa-tester. Date: 2026-12-23. Step 4 of `docs/WORKFLOW.md`.
Tested: `feature/lut-labels` at `1c0d3402` (last source change `335e67b9`),
against `origin/develop`, on an M4 Pro Mac, macOS 27.3 (26C62), SDK 27.3,
Swift 6.4.4.
Issue #432 (Complexity: Routine). The issue's body is the requirement.

## Verdict

Passes. Criteria 1 to 4 hold by test, search and scripted runs of the bundled
app; criterion 5 is done at Ship. No findings. Four short checks need a person
(P1 to P4).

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

| Check | Scripted | Left for a person |
|---|---|---|
| M1 heading and menu label | Heading checkbox named LUT; menu and Browse… on one row at the default width, the menu's left edge on the Color Space menu's | P1 (the text labels are not drawn in a snapshot) |
| M2 tooltips | All three read from the controls: "Choose a LUT", "See every LUT on this photo, import and manage LUTs", "Turn off LUT to compare" | Nothing |
| M3 menus and Undo | Menu titles; undo names "LUT", "Turn Off LUT", "Turn On LUT"; History rows the same | P2 (enabled state needs a key window) |
| M4 video Look section | "LUT: Blue Wash", button **Choose LUT…**, tooltip "Choose a LUT as this video's look" | Nothing |
| M5 import count and remove alert | "Imported 2 LUTs."; the alert's two forms from the built bundle | P3 (the alert did not open from a scripted click) |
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

Set up once, in zsh. It makes a scratch library, three sample LUTs and a copy
of the app with its own identifier. Don't open that copy any other way than the
last line: without `--library-root` it opens your real library.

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

- **P1 (M1).** Open a photo, then the Adjust tab ▸ **Effects**. Expect a
  heading **LUT**, and under it a row labeled **LUT** with its menu and
  **Browse…** beside it, the label not cut off. Make the inspector as narrow as
  it goes, or choose a LUT with a long name: **Browse…** should drop under the
  menu and line up with it.
- **P2 (M3).** With that window in front, open the **Adjust** menu: **Import
  LUTs…** and **Browse LUTs…** are there and enabled. Choose a LUT in the
  inspector: **Edit** shows **Undo LUT**. Uncheck the **LUT** heading's box:
  **Edit** shows **Undo Turn Off LUT**.
- **P3 (M5).** **Adjust ▸ Import LUTs…**, choose `lut-qa-432/two` in your home
  folder and import (Activity: "Imported 2 LUTs."); do the same with `one`
  ("Imported 1 LUT."). **Browse…** ▸ **Manage…**, then the trash button on
  `one`: "Its 1 LUT leaves the list. Photos that use it keep their look."
  Cancel. The trash button on `two`: "Its 2 LUTs leave the list. Photos that
  use them keep their look." Cancel.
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

## Follow-up

None yet.
