# Degraded renders cached as correct: QA

Owner: qa-tester. Date: 2026-12-20. Step 4 of `docs/WORKFLOW.md`.
Tested: `bug/degraded-render-cached` at `1db1d474`, on a Mac with an Apple M4 Pro, macOS 27.3 (build 26C62), bundle linked against SDK 27.3 (`vtool`: sdk 27.3, minos 15.0). `xcodebuild` is denied here, so the Xcode 26.3 build was not rerun (the engineer and the code reviewer recorded it clean).

Bug fix: no PRD. The criteria are the issue's **Expected** and the owner's six rulings of 2026-12-20 (issue #397 and its comments), as listed in the task, plus the Bug section of `status.md`.

## Verdict

Passes, with one finding for the engineer (Q1, low to medium): importing a look-up table again while the photo is open in the loupe does not refresh the photo, so the picture stays without the table and the inspector caption stays until another photo is opened or an edit is made. Everything else the issue and the rulings ask for held, by test and by scripted runs of the bundle. The owner's list is P1 to P8 (P3 waits for Q1). Ready for sign-off once the owner has decided whether Q1 goes back to the engineer.

Owner's library: no instance of the app was running afterwards (`pgrep -x Gus` found none), and nothing under `~/Library/Application Support/Gus` is newer than when I started. Every launch carried `--library-root` on a scratch library; none was activated (no `open`).

## Acceptance criteria

How: Test, Script, Person. Result: Pass, Fail, Open. Test names are in `Tests/PhotoCoreTests/DegradedRenderTests.swift` (**DR**), `Tests/PhotoAppTests/MissingLookTableEditorTests.swift` (**ME**) and `DegradedRenderTextTests.swift` (**DT**). L1, L2… are the scripted launches under Scripts below.

| # | Criterion | How | Evidence | Result |
|---|---|---|---|---|
| 1 | A missing look-up table renders shown but is cached nowhere (disk, memory, 1:1, `prepare`), and is cached once the table is back | Test, Script | DR "A photo whose look-up table is missing is shown but cached nowhere, then cached once the table is back". L2: `expect preview no`, no file for the photo's hash in `Previews` while the other five have theirs. L23: 0 of 22 missing-table photos in a 66-photo library have a file in `Previews` (30 files for the others) | Pass |
| 2 | A lens or spot kernel that failed: shown, not cached | Test, Script | DR "A degraded rendition is shown, not cached, and the next request renders again" (kernel argument), "A step whose kernels fail renders without it and is reported". L27: `lens force kernelfail` + a distortion amount, then `expect preview no` | Pass |
| 3 | LibRaw's demosaic after the GPU demosaic failed: shown, not cached | Test | DR "A degraded rendition is shown, not cached…" (demosaic argument); DR "A raw whose GPU demosaic failed is reported as degraded, LibRaw's chosen demosaic is not…" ran here (1.36 s, not skipped). Not scriptable: needs a raw the system decoder refuses | Pass |
| 4 | A preview cache file that can't be decoded is deleted and regenerated | Test, Script | DR "A cached file that can't be decoded is deleted and made again". L15: a preview cut to 1000 bytes and a thumbnail of 18 bytes of text; after opening the photo both are back at their original size (53722, 17142), decode as 800 and 341 px wide | Pass |
| 5 | The Adjust tab's Look-Up Table group says the table is missing, naming it | Test, Script, Person | ME "theEditorNamesAMissingTable…", DT `theCaptionNamesTheTableAndSaysWhatToDo`. L2, L3, L9: `expect missingtable RedWash`. How it looks: P1 | Pass (state), Open (look) |
| 6 | Inspector only: no grid badge | Script | L21, L23: snapshots of the grid with missing-table photos show plain cells, no badge | Pass |
| 7 | A table at intensity 0, or the group turned off, doesn't count | Test, Script | DR "A table the library has no copy of is a degradation only when it would apply", ME (intensity 0). L3 (`adjust intensity 0` clears it, undo brings it back), L29 (`adjust off lookTable` clears it, `on` brings it back) | Pass |
| 8 | Undo of a table change keeps the caption right | Script | L3: `lut none` clears, `undo` returns `RedWash`; `adjust intensity 0` then `undo` returns it | Pass |
| 9 | Export: a photo with a missing table fails, nothing written, listed with the reason, the rest goes on | Test, Script | DR "An export of a photo whose table is missing fails with its name, writes nothing, and the others are written". L6: 3 selected, 2 written, 0 files and no `.partial` for the third; failure line `IMG_00002.JPG: its look-up table “RedWash” is missing from the library. Import it again, or choose another table.`; Activity warning "Exported 2 of 3 photos. 1 could not be written." | Pass |
| 10 | Export: a failed lens or spot kernel fails the photo the same way | Test, Script | DR "An export with a step whose kernels fail writes nothing and names the step". L28: `IMG_00005.JPG: lens correction could not be set up on this Mac. Turn it off to export the photo without it.`; no file | Pass |
| 11 | Export: demosaic fallback is exported and the log records it | Test | DR demosaic test: file written, `fallbackLogged` read from the log | Pass |
| 12 | Publishing fails the same photos as export | Test, Script | DR "A publish of a photo whose table is missing adds nothing for it, names the table, and publishes the rest". L7 on the fake Photos library: "Published 2 photos. 1 failed."; results `IMG_00002.JPG: failed; not published: its look-up table “RedWash” is missing from the library. Import it again, or choose another table.`; the fake received IMG_00001 and IMG_00003 only | Pass |
| 13 | `photocli render` of a bare file with no `--library-root` refuses a stack that uses a table | Test, Script | DR (same export test, `render` by file). L-CLI: exit 1, code `notRenderedAsEdited`, "…needs a library: give --library-root", no output file | Pass |
| 14 | `photocli render` by version with the table missing refuses; `photocli export` lists the photo under `failures` | Test, Script | L-CLI: render exit 1 `notRenderedAsEdited` ("…is not in the library"), no file; export exit 0, `failures` `[{"fileName":"IMG_00002.JPG","reason":"missingLookTable(name: \"RedWash\")"}]`, 2 written | Pass |
| 15 | Importing a table again repairs a missing or damaged copy | Test, Script | DR "Importing a table again repairs a damaged copy and leaves a readable one alone". L13: copy replaced by two lines of text, previews cleared, relaunch shows `missingtable RedWash`, `lutimport` of the same folder, other photo and back: `missingtable -`, `preview yes`, copy byte for byte the source file (`cmp`) | Pass |
| 16 | A copy that reads correctly is never replaced | Test, Script | DR (same test). L14: a copy replaced by a different table that parses, `lutimport` again: `shasum -c` OK, not equal to the source | Pass |
| 17 | Removing a table from the library deletes no file | Reading | The branch adds no `removeItem` (`git diff origin/develop..HEAD -- Sources` has none); `deleteLookTableEntry` is a catalog `deleteOne` only. No debug command removes an entry, so not scripted | Pass (by reading) |
| 18 | After the table is back, a photo not yet shown renders with it | Script | L11, L13: after `lutimport`, moving to another photo and back gives `missingtable -`, `preview yes`. The photo already open does not: see Q1 | Pass, with Q1 |
| 19 | Re-rendering a degraded photo each time it is shown is an accepted limit | Script | L17/L24: 66-photo library, 22 missing-table photos, grid loaded and keys sent: CPU 0.0 % between key presses, total CPU time 1.8 s to 2.4 s, nothing spins or piles up | Pass (measured, not a visual smoothness check: P7) |
| 20 | No correct render changes: no pipeline bump, no golden change | Test | `currentPipelineVersion` still 15; the diff touches no golden, `PreviewCacheKey`, migration, `Package.swift` or `Sources/CLibRaw`; the goldens passed in the full run | Pass |
| 21 | Video looks out of scope | — | Not tested, by ruling | n/a |
| 22 | Paste, copy and preset bring a table the library lacks | Script | L16: copy all from the missing-table photo, paste onto IMG_00003: `missingtable RedWash`; save a preset from it and apply to IMG_00004: `missingtable RedWash`, `preview no` | Pass |
| 23 | A RAW+JPEG pair | Script | L25: DNG of a pair with the missing table (`PAIR_00062`) shows its picture and `missingtable RedWash`; the other pair's DNG and the JPEG partners say `-` (edits are per file) | Pass |

Counts (rows 1 to 23, row 21 n/a): passed by test and script together: 1, 2, 4, 5, 7, 9, 10, 12, 13, 14, 15, 16 (12); by test alone: 3, 11, 20 (3); by script alone: 6, 8, 19, 22, 23 (5); by reading: 17 (1); passed with Q1 noted: 18 (1). Open for a person: the look of 5, in P1. Failed: none.

## Findings

**Q1 (Should fix; low to medium): importing a table again while the photo is open leaves the picture and the caption as they were.**
Steps (L9, L12, L31, scratch library, photo IMG_00002 with RedWash applied, RedWash's copy removed from `Library/LUTs`, `Previews` emptied):
1. Open IMG_00002 in the loupe: `print missingtable` = RedWash, `print preview` = no, snapshot shows the picture without the table.
2. Import the table again (`lutimport <folder> QAReds`, or through the sheet: `lutwindow open; lutwindow importmenu <folder>; lutwindow importrun; lutwindow close`). The copy is back in `Library/LUTs`.
3. Wait 4 s.
Expected (design review M4, and the issue's "once the cause is gone"): the caption goes and the photo shows the look at once, without relaunching.
Actual: `missingtable` is still RedWash after 4 s, and the snapshot (L31b) still shows the picture without the table. It clears when another photo is opened and the photo is opened again (L11, L13) or after any edit (the engineer's test `MissingLookTableEditorTests` triggers its re-render with an Intensity change, not with the import itself). In L12 the loupe showed the look but the caption stayed: there a preview made with the table was already in the cache, so the loupe showed that while the editor said "shown without it".
The cause I see: nothing tells the open editor that the library's tables changed; the check runs only with a frame.
Not a data problem: nothing is written wrong, and the fix is to re-render the open photo (and clear the state) when an import finishes with a table the photo uses, or when the table browser closes.

No other failures. Coverage notes, not findings:
- DR's disk and memory tests request the preview tier with no size. The grid asks for the thumbnail tier at a bucket size, which goes through `decode(_:tier:maxPixelSize:…)`. No test covers it, but L21 and L23 show the grid drawing missing-table photos (22 of 66) without a blank cell, so it works.
- The kernel-failure and demosaic paths in the bundle were scripted only for export and the cache (L27, L28); publishing with a failed kernel is covered by the shared code and DR's export test, not run on its own.

## Scripts

`S` is the scratch folder (`/private/tmp/claude-501/s/284674967493/scratchpad/qa397`, removed afterwards). It held `App.app` (copy of `build/Gus.app` with `plutil -replace CFBundleIdentifier -string me.sesser.gus.debugtest` and `codesign --force --deep --sign -`), `luts/RedWash.cube` (`TITLE "RedWash"`, `LUT_3D_SIZE 2`, eight lines `1 0 0`) and `luts/RedWash2.cube` (eight lines `0.9 0 0`), `photos` and `lib` (`photobench generate --jpeg 6 --jpeg-size 1200x800`, then `photobench import --library-root $S/lib --source $S/masters --imageio`, `masters` a copy of `photos`) and `lib2` (60 JPEGs and 3 RAW+JPEG pairs, 1600x1200; the stack of L1's IMG_00002 written by `sqlite3` into every version whose id is a multiple of 3, with its `editStackHash`). Every launch:

```
timeout 150 $S/App.app/Contents/MacOS/Gus -ApplePersistenceIgnoreState YES --library-root $S/lib --debug-script "<script>"
```

Cases with a missing table moved `Library/LUTs/e38971cd….cube` (the sha256 of `RedWash.cube`) out of the folder and emptied `Previews` by hand between launches.

- **L1** (import, apply): `await grid; lutimport $S/luts QAReds; luts; focus IMG_00002; loupe; await loupe; await render; lut RedWash; await render; await writes; expect missingtable -; await loupe; expect preview yes; snapshot $S/l1.png; quit`. Exit 0. Snapshot: IMG_00002 solid red in the loupe and film strip.
- **L2** (copy gone, previews gone): `await grid; focus IMG_00002; loupe; await loupe; await render; expect missingtable RedWash; expect preview no; focus IMG_00001; await loupe; await render; expect missingtable -; expect preview yes; focus IMG_00002; await loupe; await render; expect missingtable RedWash; expect preview no; snapshot $S/l2.png; print inspector; quit`. Exit 0, all ok. Snapshot: IMG_00002 without the table. `Previews` held files for the other five photos and none for IMG_00002.
- **L3** (intensity, undo, export): `await grid; focus IMG_00002; loupe; await loupe; await render; expect missingtable RedWash; print adjust intensity; adjust intensity 0; await render; await writes; print adjust intensity; expect missingtable -; print undo; undo; await render; await writes; print adjust intensity; expect missingtable RedWash; lut none; await render; await writes; expect missingtable -; undo; await render; await writes; expect missingtable RedWash; grid; await grid; selectall; print selection; export window; export set dest=$S/out1 reveal=off names=original; export run; print messages; expect missingtable -; quit`. Exit 0. Intensity 100, 0, 100. `selectall` handled nothing, so the export was of the one photo: `exported 0 … failed 1`, the failure line of AC 9, an empty folder (no `.partial`).
- **L6** (export beside ordinary photos): `await grid; await keyboard; focus IMG_00001; key shift+right; key shift+right; print selection; export window; export set dest=$S/out3 reveal=off names=original; export run; print messages; quit`. Selection 3. `Exported 2 of 3 photos. 1 could not be written.`; `IMG_00001.jpg` and `IMG_00003.jpg` written (73424 and 67022 bytes), nothing else in the folder; the failure line of AC 9.
- **L7** (publish, fake Photos library): `await grid; await keyboard; focus IMG_00001; key shift+right; key shift+right; print selection; publish photos fake authorized; publish sheet; publish destination photos; publish print; publish start; publish wait; publish results print; publish photos print; publish activity; quit`. Exit 0. Results as in AC 12.
- **L9, L11, L12, L31** (Q1): as in Q1; L11: `await grid; focus IMG_00002; loupe; await loupe; await render; expect missingtable RedWash; lutimport $S/luts QAReds; await writes; print missingtable; focus IMG_00001; await loupe; await render; print missingtable; focus IMG_00002; await loupe; await render; wait 2; print missingtable; print preview; …; quit` printed RedWash, `-`, `-`, preview yes.
- **L13** (damaged copy, then import again): the copy overwritten with `LUT_3D_SIZE 2` and `1 0`, `Previews` emptied, then `await grid; focus IMG_00002; loupe; await loupe; await render; expect missingtable RedWash; expect preview no; lutimport $S/luts QAReds; await writes; focus IMG_00001; await loupe; await render; focus IMG_00002; await loupe; await render; wait 2; expect missingtable -; expect preview yes; quit`. Exit 0; `cmp` of the copy and `luts/RedWash.cube` identical. (A first try with the old cached preview failed `expect preview no`: the cache held a rendition made while the table was there, which the key still names; my setup, not the product.)
- **L14** (a copy that reads is kept): the copy overwritten with a valid 2x2x2 cube of `0 1 0`, `shasum` taken, `await grid; lutimport $S/luts QAReds; await writes; quit`, `shasum -c`: OK, `cmp` with the source differs.
- **L15** (damaged cache files): a preview cut to 1000 bytes, a thumbnail replaced by the text `garbage not a jpeg`; `await grid; focus IMG_00001; loupe; await loupe; await render; expect preview yes; snapshot $S/l15.png; grid; await grid; quit`. Exit 0; both files back at 53722 and 17142 bytes; snapshot shows IMG_00001 correctly.
- **L16** (paste, preset): `await grid; focus IMG_00002; loupe; await loupe; await render; expect missingtable RedWash; copyadjust all; focus IMG_00003; await loupe; await render; expect missingtable -; pasteadjust; await render; await writes; wait 2; print missingtable; preset save QAPreset; focus IMG_00004; await loupe; await render; expect missingtable -; preset apply QAPreset; await render; await writes; wait 2; print missingtable; print preview; snapshot $S/l16.png; quit`. RedWash, RedWash, preview no.
- **L17, L24** (grid cost on `lib2`): `await grid; await keyboard; focus 0; key end; wait 3; key home; wait 3; key end; wait 3; key home; wait 20; quit` (L24 with waits of 4), with `ps -o %cpu=,cputime=,rss=` every 3 to 4 s: 0.0 % at every sample, CPU time 1.45 s to 2.4 s, RSS 420 MB to 590 MB. I could not tell from the output whether the keys scrolled the grid.
- **L18, L19, L23** (grid snapshots of `lib2`): `await grid; wait 4 (15, 6); snapshot …; quit`. L18 and L19 showed blank cells for every third photo: my fixture had set the stack but not the `editStackHash` column, so the service refused them as stale (`staleEditStack`); after fixing the column (L23) all 20 visible cells draw, the missing-table ones without the table. `focus IMG_00003; loupe; await loupe; print missingtable` then gave RedWash.
- **L20, L21** (grid of `lib` with the table missing): L20 showed IMG_00002 red from a cached thumbnail made while the table was there (the key is unchanged, so the cache is right); L21, `Previews` emptied first, shows it without the table.
- **L25** (pair): `await grid; focus PAIR_00062; loupe; await loupe; await render; print focus; print missingtable; print preview; snapshot $S/l25.png; grid; await grid; focus PAIR_00061; loupe; await loupe; await render; print missingtable; quit`. RedWash, preview no, then `-`. Snapshot shows the DNG.
- **L26, L27, L28** (kernel failure): `await grid; focus IMG_00005; loupe; await loupe; await render; lens force kernelfail; lens distortion manual; lens distortion amount 30; await render; await writes; expect missingtable -; expect preview no; …; quit` (the `lens print` of L26 showed `kernels false`, "Lens correction could not be set up on this Mac, so this group changes nothing."). L28: `await grid; await keyboard; lens force kernelfail; focus IMG_00001; key shift+right` ×5 `; print selection; export window; export set dest=$S/out7 reveal=off names=original; export run; print messages; quit`: 6 selected, 2 written (IMG_00001, IMG_00006), 3 table failures and `IMG_00005.JPG: lens correction could not be set up on this Mac. Turn it off to export the photo without it.`
- **L29**: `await grid; focus IMG_00002; loupe; await loupe; await render; expect missingtable RedWash; adjust off lookTable; await render; await writes; expect missingtable -; adjust on lookTable; await render; await writes; expect missingtable RedWash; quit`. Exit 0.
- **L30**: `inspector on; tab adjust; print inspectorwidth; buttons` on the missing-table photo: the listing has no caption and no text of the panes; not usable for M1.
- **L-CLI** (`photocli`, app not running, always with `--library-root` or a bare file): table present: `photocli render --version 2 --library-root $S/lib --out $S/cli/present.png` exit 0. Table removed: the same command, exit 1, `{"code":"notRenderedAsEdited","error":"…IMG_00002.JPG can't be rendered as edited, so nothing was written: its look-up table “RedWash” (e38971cd…) is not in the library"}`, no file. `render --version 1 …` exit 0. A bare file with `--stack stack.json` (the version's stack) and no library: exit 1, `notRenderedAsEdited`, "…needs a library: give --library-root". The same with `--library-root` and the table missing: exit 1, "…is not in the library". `render <file> --original`: exit 0. `photocli export --version 1 --version 2 --version 3 --to $S/cli/exp --library-root $S/lib`: exit 0, `failures` has IMG_00002 with `missingLookTable(name: "RedWash")`, `written` has IMG_00001 and IMG_00003, nothing else in the folder.
- **`Scripts/test-app.sh --bundle build/Gus.app`**: it did not skip (`launchctl managername` Aqua). 8 scenarios passed, 0 failed, 37 s.

Tests run (all `swift test`, bounded by `perl -e 'alarm 1500; exec @ARGV'`):
- Full run at `1db1d474`: exit 0. PhotoCoreTests 2169 tests in 273 suites passed in 121.3 s, with the one known issue (#346, `RAW decode settings`); PhotoAppTests 90 tests in 16 suites passed in 9.0 s. No video export test hung (#376 did not show). No golden failed.
- `swift test --skip-build --filter "DegradedRenderTests|MissingLookTableEditorTests|DegradedRenderTextTests"` six times: each time 12 core tests (the demosaic test ran, 1.36 s) and 5 app tests passed, exit 0. Six of six; with the engineer's 10 and the code reviewer's 10 that is 26 of 26 recorded, which bounds a flake rate above about 11% (95%) and nothing finer.
- `Scripts/build-app.sh`: exit 0 (about 2 min).

## For a person

Each takes about a minute. None needs VoiceOver, macOS 15 or 26, or an HDR display. Set up once (zsh; the app is launched on a scratch library, never your own):

```
cd /Users/randy/Projects/Gus/.claude/worktrees/agent-a1ece0c661183030f
Scripts/build-app.sh
export QA=$HOME/qa-397
mkdir -p $QA/luts
printf 'LUT_3D_SIZE 2\n1 0 0\n1 0 0\n1 0 0\n1 0 0\n1 0 0\n1 0 0\n1 0 0\n1 0 0\n' > $QA/luts/RedWash.cube
cp -R build/Gus.app $QA/App.app
plutil -replace CFBundleIdentifier -string me.sesser.gus.debugtest $QA/App.app/Contents/Info.plist
codesign --force --deep --sign - $QA/App.app
swift run -c release photobench generate --output $QA/photos --jpeg 6 --dng 0 --heic 0 --jpeg-size 1200x800
swift run -c release photobench import --library-root $QA/lib --source $QA/photos --imageio
$QA/App.app/Contents/MacOS/Gus -ApplePersistenceIgnoreState YES --library-root $QA/lib --debug-script "await grid; lutimport $QA/luts QAReds; focus IMG_00002; loupe; await loupe; await render; lut RedWash; await render; await writes; quit"
rm $QA/lib/Library/LUTs/$(shasum -a 256 $QA/luts/RedWash.cube | cut -d' ' -f1).cube
rm -rf $QA/lib/Previews
open -n $QA/App.app --args --library-root $QA/lib
```

To clean up afterwards: quit the app, then `rm -rf $QA` and `defaults delete me.sesser.gus.debugtest`.

- **P1 (covers M1). Caption at two widths.** Open IMG_00002 (double-click), the Adjust tab, the Effects heading. Under the Table menu: an orange triangle and “RedWash” is missing from the library, so this photo is shown without it. Import it again, or choose another table. Drag the inspector to its narrowest and widest. Look for: two or three lines, no clipping, the Browse button above the caption when it moves under the menu; glance at Light and Dark.
- **P2 (covers M2, M3). It goes away, and does not blink.** On that photo set Intensity to 0, turn the Look-Up Table group off, choose None, choose another table, select another photo; turn each back. The state is scripted (it clears and returns each time), so look only for how it looks: no blink while you hover several entries in the Table menu and drag Intensity.
- **P3 (covers M4). Import again.** After Q1 is fixed: with the photo open, Adjust ▸ Import Look-Up Tables…, choose the folder `~/qa-397/luts`, Import. Look for: the caption goes and the photo shows red without reopening it. For the damaged copy, quit the app and run:

```
printf 'x\n' > $QA/lib/Library/LUTs/$(shasum -a 256 $QA/luts/RedWash.cube | cut -d' ' -f1).cube
rm -rf $QA/lib/Previews
open -n $QA/App.app --args --library-root $QA/lib
```

  Check the caption is back on IMG_00002, then import the same folder again and check it goes.
- **P4 (covers M5). Export line wrap.** Select IMG_00001 to IMG_00003, File ▸ Export to a folder you make. Open Activity: the line for IMG_00002 should wrap cleanly in the popover; the other two files are in the folder and no `.partial` file is (scripted, so a glance).
- **P5 (covers M6, optional). Publish line wrap.** Only if you have an Immich server you trust: publish the same three photos and read the results line. The text is verified by script on the fake Photos library; this is only how it lays out.
- **P6 (covers M7). Effects collapsed.** Collapse the Effects heading on IMG_00002: nothing signals the fault there. Do you accept that under the "inspector only" ruling?
- **P7 (covers M8). Grid feel.** With the app quit, make a library of 66 photos, then in it apply RedWash to several photos (the loupe's Adjust tab, Look-Up Table, RedWash), quit, delete the table's copy and the previews, and scroll the grid:

```
swift run -c release photobench generate --output $QA/photos2 --jpeg 60 --dng 0 --heic 0 --jpeg-size 1600x1200
swift run -c release photobench import --library-root $QA/lib2 --source $QA/photos2 --imageio
$QA/App.app/Contents/MacOS/Gus -ApplePersistenceIgnoreState YES --library-root $QA/lib2 --debug-script "await grid; lutimport $QA/luts QAReds; focus 2; loupe; await loupe; await render; lut RedWash; await render; await writes; quit"
rm $QA/lib2/Library/LUTs/$(shasum -a 256 $QA/luts/RedWash.cube | cut -d' ' -f1).cube
rm -rf $QA/lib2/Previews
open -n $QA/App.app --args --library-root $QA/lib2
```

  (That applies the table to one photo; apply it to a few more through the Adjust tab before the `rm` lines if you want more.) I measured no CPU use at rest and no spinning; whether scrolling feels smooth is yours to say.
- **P8 (covers M9). Table menu title.** The Table menu still shows RedWash's name and no entry has a check mark. Does that read as "chosen but missing" next to the caption?

## Not filed

- A preview made while the table was there stays valid after the table's copy is deleted (the key names the stack, not the library), so the grid and loupe keep the look while the caption, which comes from the editor's own frame, says the photo is shown without it. By design of the key; the cache is deleted at any time.
- `selectall` and `cmd+a` reach nothing in a scripted launch (no key window); `focus` then `key shift+right` selects a range instead. Script limit, not the product.
- `photocli help render` says that `--version` without `--library-root` reads the app's standard library (the owner's real one): true before this branch and out of its scope; every `photocli` run here gave the root.
- No inspector caption for failed Spots, Color Alignment or Color Fringes kernels, `GuidedMaskFilter`'s silent fallback, and the code review's C3 and cache-race notes: already recorded as not filed in `status.md`, `review.md` and `code-review.md`; kernels compile on every supported Mac.
- I did not rerun the fix-reverted failures. The engineer and the code reviewer recorded them (27 issues and 14 issues); I read the tests and they check the behaviors above.

## Follow-up

(Confirmations of fixes, not issues.)

- Q1: not yet reported.
- P1 to P8: not yet reported.

## Second pass

Owner: qa-tester (a fresh tester). Date: 2026-12-20. Step 4 of `docs/WORKFLOW.md`, recheck after the fixes for Q1, C4 to C6 and owner ruling 7.
Tested: `bug/degraded-render-cached` at `3278c766`, on a Mac with an Apple M4 Pro, macOS 27.3 (build 26C62), bundle built here with `Scripts/build-app.sh` (exit 0) and linked against SDK 27.3. `xcodebuild` is denied, so the Xcode 26.3 build was not rerun (the engineer and the code reviewer recorded it clean).

### Verdict

**Ready for the owner's sign-off.** Q1 is fixed: importing the missing table again while its photo is open shows the look and clears the caption within about 0.2 s, below 100% and at 100%, through the table browser's Import and through a preset file. C6 and C5 hold. Ruling 7 is verified in the bundle: the grid's and film strip's cells for photos that use the table turn to the look within about 0.3 s of the import with no scroll, and every other cell is byte-identical. No new findings. What is left is the list P1 to P7 below, which replaces the first pass's P1 to P8.

Owner's library: no instance of the app was running afterwards (`pgrep -x Gus` found none), nothing under `~/Library/Application Support/Gus` is newer than my start mark, and every launch carried `--library-root` on a scratch library. None was activated (no `open`). The scratch folder, the copy's saved window state and its preferences are removed.

### Q1 and ruling 7

| Check | How | Result |
|---|---|---|
| **Q1**, table browser's Import path (L-A1): the missing-table photo open in the loupe, `lutimport` | Script, snapshots | Pass. `missingtable` read RedWash right after the import returned and `-` at the next poll (0.1 s later plus command time, so about 0.1 to 0.2 s); `preview yes`. Before: picture without the table; after: solid red, caption badge shown on the toolbar |
| **Q1**, the sheet's path, **at 100%** (L-A2): `zoom`, `viewport` shows magnification 1.000 and `region frame 1200x800`; `lutwindow open; lutwindow importmenu; lutwindow importrun` | Script, snapshot | Pass. `missingtable -` at the first poll, `preview yes`, histogram changed (b827a9 to 900636), snapshot red at 1:1 |
| **Q1**, through a preset file that carries the table (L-A3): `preset save` and `preset export` made `qa.guspreset` with the table present; then, table copy gone, `preset import` | Script, snapshot | Pass. "Presets imported: 1"; `missingtable` RedWash then `-` at the next poll; snapshot red. (The file needs the `.guspreset` extension: a `.preset` file reads "No Presets Imported", which is the debug command's extension rule, not a product fault.) |
| **C6** (L-C6): `original on`, `lutimport`, `original off` | Script | Pass. While the original was shown `missingtable` stayed RedWash; after `original off; await render` it is `-`, `preview yes`, snapshot red |
| **C5**, the crop case (L-CROP): `adjust crop begin` on the missing-table photo, `lutimport` | Script, snapshot | Pass. The image under the crop frame went from the picture without the table to red; `missingtable -` |
| **Ruling 7, grid** (L-G1, L-G2): grid of six photos, IMG_00002 and IMG_00004 use the missing table | Script, snapshots, `compare` of each cell | Pass. The snapshot 0.12 s after the import returned still showed the old cells; the next, 0.25 s later, showed both red. Cells IMG_00001, 3, 5 and 6 have RMSE 0 against the "before" in every snapshot. Cell colour at 150 ms steps (L-BL): old, old, red, red…: no blank or intermediate sample at that resolution |
| **Ruling 7, film strip with another photo open** (L-F1): IMG_00001 open, strip on, `lutimport` | Script, snapshots | Pass. Strip cells of IMG_00002 and IMG_00004 turned red by 0.22 s; the other four cells RMSE 0; the loupe still shows IMG_00001 unchanged; `missingtable -`, undo `-`/`-` before and after |
| **Ruling 7, 60-photo grid** (L-M1): 20 photos use the missing table | Script, snapshot | Pass. After the import exactly the cells of those photos are red, the others look as before; total CPU time of the run 2.2 s, `%CPU` 0.0 at rest between the actions (one 13 % sample right after the import, the cells rendering) |
| **Ruling 7, pair cells** (L-PR): a RAW+JPEG pair's DNG uses the missing table | Script, snapshot | Pass. Only PAIR_00003's cell turns red; the JPEG partner (a separate file) and PAIR_00004 do not; the loupe of PAIR_00003 reads `missingtable -` |
| **Grid hidden behind the loupe** (L-H1): IMG_00001 open (grid hidden), `lutimport`, `grid` | Script, snapshot | Pass. The first snapshot that shows the grid has IMG_00002's and IMG_00004's cells red |

**How long it takes** (snapshots cost about 0.12 to 0.15 s each, so these are bounds): the caption and the loupe picture, about 0.1 to 0.2 s after the import returns; a grid or film-strip cell, between 0.16 s and 0.30 s after. A snapshot taken at once after the import still shows the old cell, as the engineer found. Consecutive `snapshot` commands with no `wait` between them never show the change at all, because the script runner doesn't yield to the main actor between them; use `wait 0.01` or longer.

### Regressions from this change

| Check | How | Result |
|---|---|---|
| Nothing degraded is cached, before and after (L-K0, L-K1, `print previews`) | Script, cache folder | Pass. With IMG_00002 and IMG_00004 (stack hash `2300af11d5ab`) shown in the grid and loupe with the table missing: 0 files in `Previews` carry that hash, 8 files for other photos. After the import and a visit: 4 files carry it (thumbnail and preview of both photos). `print previews` read `disk thumbnail false`, `disk preview false`, `memory preview false` while missing and `true` after |
| An import that brings nothing a visible photo uses causes no lingering work (L-U1): the missing-table photo open with the film strip on, `lutimport` of a different table (`Other`) | Script, `ps` every 2 s | Pass. `missingtable` still RedWash (right: that table did not come); CPU time went 1.23 s to 1.39 s at the import (the import itself) and stayed there; `%CPU` 0.0 at every later sample for 12 s |
| Importing while a different photo is open (L-F1) | Script | Pass: see the film-strip row; the open photo's caption and picture are unchanged |
| The import adds no undo step | Script | Pass. `print undo` is `-`/`-` before and after the import in L-F1, L-C6 and L-U1 |
| First pass, damaged cache files replaced (L15 again) | Script | Pass. A preview cut to 1000 bytes and a thumbnail of text are back at 48616 and 15368 bytes and decode as JPEG |
| L2, L3, L29 again: caption on, `preview no`, intensity 0, `lut none`, undo, group off and on | Script | Pass, exit 0, every `expect` ok |
| L6 again: export of three photos, one with the table missing | Script | Pass. 2 written, no `.partial`, the failure line of AC 9, "Exported 2 of 3 photos. 1 could not be written." |
| L7 again: publish to the fake Photos library | Script | Pass. "Published 2 photos. 1 failed."; the fake received IMG_00001 and IMG_00003 only; the result line for IMG_00002 names the table |
| L13, L14 again: a damaged copy is replaced and a readable one is kept | Script, `cmp`, `shasum -c` | Pass. After `lutimport` the damaged copy equals the source (`cmp`); a different valid copy keeps its checksum |
| L16 again: paste and preset bring a table the library lacks | Script | Pass, exit 0 |
| L27, L28 again: failed lens kernel, shown not cached; export fails that photo | Script | Pass. (On a fresh library the lens step has to be saved first, in a launch of its own; with it, `IMG_00005.JPG: lens correction could not be set up on this Mac…`, 3 files written, none for IMG_00005.) |
| `photocli` again (render by version with the table missing, render of a table-free version, export) | Script | Pass. Render of version 2: exit 1 `notRenderedAsEdited`, no file; version 1: exit 0; export: exit 0, `failures` has IMG_00002 with `missingLookTable(name: "RedWash")`, 2 written |

Relied on tests, not rerun in the bundle: the bare-file render without `--library-root` (AC 13), the demosaic fallback (AC 3), publishing with a failed kernel, removing a table deleting no file (AC 17, by reading; the diff since `79a0331d` adds no `removeItem`).

Acceptance criteria table, rechecked: rows 1 to 17 and 19 to 23 hold as in the first pass (rows 1, 2, 4, 5 state, 7 to 10, 12, 14 to 16, 18, 22, 23 rerun or covered above; the rest by the tests below). Row 18 is now a clean Pass: the photo already open follows the import. The look of row 5 stays with the owner (P1).

### Tests

- `perl -e 'alarm 1500; exec @ARGV' swift test`: exit 0. PhotoCoreTests 2169 tests in 273 suites passed after 132.4 s with the one known issue (#346, "A small negative Exposure or Highlights does not brighten a raw"); PhotoAppTests 94 tests in 16 suites passed after 9.0 s. No warnings in the log. No video export test hung (#376 did not show). No golden failed; I did not run `UPDATE_GOLDENS`.
- `swift test --skip-build --filter "DegradedRenderTests|MissingLookTableEditorTests|DegradedRenderTextTests"` eight times: each time 12 core tests and 9 app tests passed, exit 0 (8 of 8). With the code reviewer's 60 of 60 and the engineer's 15 of 15 that is 83 of 83 since the race fix.
- `Scripts/build-app.sh`: exit 0. `Scripts/test-app.sh --bundle build/Gus.app`: it did not skip; 8 passed, 0 failed, 37 s.
- Not run: the Xcode 26.3 build (`xcodebuild` is denied), the opt-in camera-file suites, the fix-reverted failures (I read the tests; the engineer and code reviewer recorded them).

### Findings

None. Q1 is **Fixed**.

Known and accepted, not reported: C7 (a re-requested cell can rarely join a thumbnail render that began before the table arrived) and the side-by-side comparison's panes not redrawing after the import (the owner is being asked). I did not try to provoke C7.

### Scripts

`S` is a scratch folder in the session scratchpad (removed). `App.app` is a copy of `build/Gus.app` with `plutil -replace CFBundleIdentifier -string me.sesser.gus.debugtest` and `codesign --force --deep --sign -`. `lib` is six 1200x800 JPEGs made by `photobench generate` and `photobench import --imageio`; `luts/RedWash.cube` is `TITLE "RedWash"`, `LUT_3D_SIZE 2`, eight lines `1 0 0` (sha `e38971cd…`); the template library had RedWash applied to IMG_00002 and IMG_00004, then `Previews` emptied. Before each launch a fresh copy of the template had `Library/LUTs/e38971cd….cube` deleted. Every launch: `timeout 170 $S/App.app/Contents/MacOS/Gus -ApplePersistenceIgnoreState YES --library-root $S/work --debug-script "<script>"`. `$poll` is `print missingtable; wait 0.1;` twenty-five times.

- **L-A1**: `await grid; focus IMG_00002; loupe; await loupe; await render; expect missingtable RedWash; expect preview no; snapshot $S/a1-before.png; lutimport $S/luts QAReds; $poll expect missingtable -; expect preview yes; snapshot $S/a1-after.png; quit`. Exit 0: RedWash once, then `-` 24 times. Snapshots: picture without the table; solid red, and the film strip's IMG_00002 and IMG_00004 cells red, the other cells RMSE 0.
- **L-A2** (100%, sheet): `await grid; await keyboard; focus IMG_00002; loupe; await loupe; await render; expect missingtable RedWash; zoom; wait 1.5; await render; print viewport; snapshot …; lutwindow open; lutwindow importmenu $S/luts; lutwindow importrun; $poll lutwindow close; expect missingtable -; expect preview yes; wait 1; print viewport; snapshot …; quit`. Exit 0; magnification 1.000 both times; `-` at every poll.
- **L-A3** (preset file): first `…; focus IMG_00002; loupe; await loupe; await render; preset save QAPreset; preset export $S/qa.guspreset QAPreset; quit` with the table present; then, on a fresh copy with the table copy deleted: `await grid; focus IMG_00002; loupe; await loupe; await render; expect missingtable RedWash; expect preview no; snapshot …; preset import $S/qa.guspreset; $poll expect missingtable -; expect preview yes; wait 1; snapshot …; quit`. Exit 0.
- **L-C6**: `await grid; focus IMG_00002; loupe; await loupe; await render; expect missingtable RedWash; await writes; print undo; original on; wait 0.5; lutimport $S/luts QAReds; wait 1; print missingtable; snapshot …; original off; await render; wait 0.5; expect missingtable -; expect preview yes; await writes; print undo; snapshot …; quit`. Exit 0.
- **L-CROP**: `… expect missingtable RedWash; adjust crop begin; wait 1.5; adjust crop show; snapshot …; lutimport $S/luts QAReds; wait 1.5; print missingtable; adjust crop show; snapshot …; adjust crop cancel; await render; print missingtable; print undo; quit`. Exit 0; the image under the frame red after. (`print undo` shows `''` after `crop begin`, with or without the import: not from this branch, see Not filed.)
- **L-G1, L-G2, L-BL** (grid): `await grid; wait 3; snapshot $S/g-0.png; lutimport $S/luts QAReds;` then eight to sixteen of `snapshot $S/g-N.png; wait 0.1;` (L-BL `wait 0.01`, cell colour read with `magick … -scale 1x1`), `quit`. Cells compared with `compare -metric RMSE -extract`. Snapshot file times give the intervals above.
- **L-F1** (film strip): `await grid; await keyboard; focus IMG_00001; loupe; filmstrip on; await loupe; await render; wait 3; print missingtable; print undo; snapshot …; lutimport $S/luts QAReds; snapshot …; wait 0.1;` ×4, `wait 2; snapshot …; print missingtable; print undo; await writes; quit`. Exit 0.
- **L-H1**: `await grid; focus IMG_00001; loupe; await loupe; await render; wait 2; lutimport $S/luts QAReds; wait 1; grid; await grid; snapshot …; wait 0.3; snapshot …; quit`. Exit 0. (The first snapshot after `grid` still showed the loupe: the switch had not drawn; the second showed the grid with red cells.)
- **L-K0, L-K1, `print previews`**: `await grid; wait 2; focus IMG_00002; print previews; …` and the file counts above.
- **L-U1** (unrelated table, CPU): `await grid; focus IMG_00002; loupe; await loupe; await render; filmstrip on; wait 4; print missingtable; lutimport $S/luts2 Others; print missingtable; wait 14; print missingtable; print undo; snapshot …; quit` started in the background (`$S/luts2/Other.cube`, eight lines `0 0 1`), `ps -o %cpu=,cputime= -p <pid>` every 2 s, the pid from `pgrep -n -x Gus`. Exit 0.
- **L-M1** (60 photos): `lib2` is 60 JPEGs at 1600x1200; RedWash applied to IMG_00003, 6, … 60 by `lutimport` and a `focus …; loupe; await loupe; await render; lut RedWash; await render; await writes` run per photo. Then `await grid; await keyboard; focus 0; wait 4; key end; wait 3; key home; wait 4; snapshot …; lutimport $S/luts QAReds; wait 3; snapshot …; wait 12; quit` with `ps` every 2 s.
- **L-PR**: a library of two JPEGs and two RAW+JPEG pairs (`photobench generate --jpeg 2 --pairs 2`); RedWash applied to PAIR_00003, copy deleted; `await grid; wait 3; snapshot …; focus PAIR_00003; loupe; await loupe; await render; expect missingtable RedWash; expect preview no; grid; await grid; wait 1; lutimport $S/luts QAReds; wait 1; snapshot …; focus PAIR_00003; loupe; await loupe; await render; expect missingtable -; quit`. Exit 0.
- The first-pass scripts L2, L3, L6, L7, L13, L14, L15, L16, L27, L28, L29 and the `photocli` runs, as written above under "Scripts", on the new bundle, with the fixture changes noted in the regression table.

## For a person

Each takes about a minute. None needs VoiceOver, macOS 15 or 26, or an HDR display. Every launch below runs a scratch copy on a scratch library, always with `--library-root`; nothing opens your own library. This list replaces P1 to P8 of the first pass (P3, the import check, is now scripted; P5, the Immich publish line's wrap, is dropped: it needs a server and the text is verified).

Set up once (zsh). The first line goes to the worktree; the bundle there is at `3278c766` (run `Scripts/build-app.sh` first only if the branch has moved):

```
cd /Users/randy/Projects/Gus/.claude/worktrees/agent-a1ece0c661183030f
export QA=$HOME/qa-397
rm -rf $QA
mkdir -p $QA/luts
printf 'TITLE "RedWash"\nLUT_3D_SIZE 2\n1 0 0\n1 0 0\n1 0 0\n1 0 0\n1 0 0\n1 0 0\n1 0 0\n1 0 0\n' > $QA/luts/RedWash.cube
cp -R build/Gus.app $QA/App.app
plutil -replace CFBundleIdentifier -string me.sesser.gus.debugtest $QA/App.app/Contents/Info.plist
codesign --force --deep --sign - $QA/App.app
swift run -c release photobench generate --output $QA/photos --jpeg 60 --dng 0 --heic 0 --jpeg-size 1600x1200
swift run -c release photobench import --library-root $QA/lib --source $QA/photos --imageio
sc="await grid; lutimport $QA/luts QAReds;"
for i in $(seq 3 3 30); do sc="$sc focus IMG_$(printf %05d $i); loupe; await loupe; await render; lut RedWash; await render; await writes;"; done
$QA/App.app/Contents/MacOS/Gus -ApplePersistenceIgnoreState YES --library-root $QA/lib --debug-script "$sc quit"
```

That library has 60 photos; IMG_00003, 6, 9 … 30 use the table RedWash. To make the table missing and open the app (do this before P1 and again before each of P2, P3 and P5 that says so):

```
rm -f $QA/lib/Library/LUTs/$(shasum -a 256 $QA/luts/RedWash.cube | cut -d' ' -f1).cube
rm -rf $QA/lib/Previews
open -n $QA/App.app --args --library-root $QA/lib
```

- **P1 (covers M1). The caption, two widths, Light and Dark.** Missing-table state, app open. Double-click IMG_00003, open the Adjust tab and its Effects heading. Under the Table menu: an orange triangle and “RedWash” is missing from the library, so this photo is shown without it. Import it again, or choose another table. Drag the inspector to its narrowest and its widest. Look for: two or three lines, no clipping, the Browse button above the caption when it moves under the menu. Then switch System Settings to the other appearance and look again.
- **P2 (covers M2, M3). The caption doesn't blink.** On IMG_00003 set Intensity to 0 and back, choose None and undo, hover several entries in the Table menu, drag Intensity. Then, with the photo still open, Adjust ▸ Import Look-Up Tables…, choose `~/qa-397/luts`, Import. Look for: the caption appearing, going and returning without a flash or a jump in the layout around it, and going once, cleanly, at the import (the picture turns red at the same moment).
- **P3 (new, covers ruling 7; nobody has watched this). Grid and film-strip cells don't blink at the import.** Make the table missing (the three lines above), then in the grid scroll so IMG_00003, 6, 9 and 12 are in view without opening a photo. Adjust ▸ Import Look-Up Tables…, `~/qa-397/luts`, Import. Look for: each of those cells goes straight from its picture to red, with no white, black or empty frame between, and the cells of the other photos don't flicker. Then quit, make the table missing again, open IMG_00001 (a photo that doesn't use it), show the film strip, import again, and watch the strip's cells for IMG_00003 and its neighbours the same way.
- **P4 (covers M5). The export Activity line.** Make the table missing, select IMG_00001 to IMG_00003 (click IMG_00001, shift-click IMG_00003), File ▸ Export to a new folder (`~/qa-397/out`). Open Activity: the line for IMG_00003 should wrap cleanly in the popover. The two other files are in the folder and no `.partial` file is.
- **P5 (covers M7). Effects collapsed.** Make the table missing, open IMG_00003, collapse the Effects heading: nothing signals the fault there. Do you accept that under the "inspector only" ruling?
- **P6 (covers M8). Grid scroll feel.** Make the table missing, then scroll the 60-photo grid from top to bottom and back with the trackpad. I measured no CPU use at rest and no spinning; whether it feels smooth, with ten photos re-rendered each time they come into view, is yours to say.
- **P7 (covers M9). The Table menu's title.** Make the table missing, open IMG_00003: the Table menu still shows RedWash's name and no entry has a check mark. Does that read as "chosen but missing" next to the caption?

To clean up afterwards: quit the app, then:

```
rm -rf $QA
defaults delete me.sesser.gus.debugtest
```

## Not filed (second pass)

- `adjust crop begin` registers an undo step with an empty name (`print undo` gives `''`) with or without an import; the branch doesn't touch crop begin or undo, so I take it to be older behaviour, not checked on `develop`. Not part of #397.
- The debug `preset import` reads only files with the product's preset extension (`.guspreset`); a `.preset` file reports "No Presets Imported". A script limit.
- Consecutive `snapshot` commands without a `wait` between them never see async changes (the runner doesn't yield). Worth knowing when writing scripts; not a product fault.
- The Immich publish line's wrap (first pass P5, M6) is dropped from the person's list: it needs a server, and the text is verified by script on the fake Photos library.

## Follow-up (second pass)

(Confirmations of fixes, not issues.)

- Q1: **Fixed** (see "Q1 and ruling 7").
- Ruling 7: **Verified** in the bundle for grid cells, film-strip cells, pair cells and a hidden grid; the blink question is P3.
- P1 to P7: not yet reported.

## Owner sign-off (2026-12-21)

The owner signed off on #397 after being given the hand checks P1 to P7
("For a person") on the bundle built from `b6bacf46`. They reported no
problem; they did not report a result for each check one by one.

Ruling 8, given with the sign-off: the side-by-side comparison's panes are
left as they are. When a missing look-up table is imported while two photos
are compared, the panes keep the picture without the table until the
comparison is left or the photo changes. Nothing wrong is cached. A known
limit, for SCOPE.

Final checks on `b6bacf46` (main session): full `swift test` passed (2169
tests in 273 suites with the one known issue #346; 94 tests in 16 suites)
and `Scripts/build-app.sh all` built both bundles. `develop` had not moved.
