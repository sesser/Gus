# Adjust tab: choose the order of its sections: QA

Owner: qa-tester. Date: 2026-12-25. Step 4 of `docs/WORKFLOW.md`.
Tested: `feature/adjust-section-order` at `9dbd5962` (last source commit
`333d2214`), on a Mac16,8, macOS 27.3 (26C62), macOS SDK 27.3, Swift 6.4.4.

## Verdict

**Passes. No findings for the engineer.** AC1–AC9 pass, and the scripted parts
of AC10 pass. Four checks are left for the owner (P1–P4): a drag, a real
right-click and Settings coming to the front, keyboard navigation, and a look.

### Runs

| Run | Result |
|-----|--------|
| `swift test`, first run | 2366 tests: one failed outside this feature (`aCardPutInPlaceOfTheImportedOneIsNotTouched`, see **Not filed**) and the one known issue; 172 app tests passed |
| `swift test`, three more runs | each: 2366 tests in 286 suites passed with the one known issue, and 172 in 24 suites passed |
| `Scripts/build-app.sh` | passed; library Help Book built, 59 topics; executable records SDK 27.3 |
| `Scripts/test-app.sh --bundle build/Gus.app` | 10 of 10 scenarios passed, `sections` included, 63 s |
| Own scripted launches (**Scripts**) | all passed |

No instance started for QA is still running, and no file in the owner's library
folder is newer than the start of this pass. The owner's installed copy
(`/Applications/Gus.app`) was already running from the day before; it was not
touched. No launch was activated.

## Acceptance criteria

Scenario `sections` is in `Scripts/test-app.sh`; the other script names are
under **Scripts**.

| AC | How | Evidence | Result |
|----|-----|----------|--------|
| AC1 | Script, Test | `ac1-fresh`; `AdjustSectionOrderTests/theDefaultOrderAndItsSavedNames`, `AdjustSectionOrderModelTests/theSectionsAreNamedAsTheirHeadings` | Pass |
| AC2 | Script, Test | `ac2-buttons` (moved with the pane's own buttons); `aDragMovesRowsBeforeTheDestination`, `aDragMovesAsSwiftUIMovesAnArray`. A real drag: P1 | Pass |
| AC3 | Script, Test | `ac3-crop`, `ac3-undo`, `r3-tools`; scenario `sections`; `aMoveLeavesTheEditTheUndoHistoryAndTheCropAlone` | Pass |
| AC4 | Script, Test | `ac4-same`, `ac4-other`; scenario `sections`; `aMoveIsSavedAndReadAtTheNextLaunch` | Pass |
| AC5 | Script, Test | `ac5-reorder`, `ac5-restore`, `ac5-relaunch`; `restoreDefaultsRemovesTheSavedOrderAndNothingElse` | Pass |
| AC6 | Test, diff | `GoldenTests` pass. No golden, `PreviewCacheKey`, renderer or catalog file in the diff; `Edits/CopyAdjustments.swift` changes a comment only; the order is referenced by UI code and its own type alone | Pass |
| AC7 | Test, Script | `AdjustSectionOrderTests`: `aMissingSectionInTheMiddle`, `aMissingFirstSectionGoesFirst`, `aMissingSectionGoesAfterTheOneBeforeItInTheDefaultOrder`, `severalMissingSectionsInARowKeepTheirOrder`, `anUnknownEntryIsIgnored`, `aRepeatedEntryCountsOnceAtItsFirstPlace`, `anUnreadableValueGivesTheDefaultOrder`, `whateverWasSavedEverySectionIsThereOnce`; in the app, `r7-string`, `r7-int`, `r7-partial` | Pass |
| AC8 | Script | Scenario `sections`: sets an order, `expect sections`, restores; its two runs with a wrong order and a wrong pane exit 1 with the `FAILED expect` line | Pass |
| AC9 | Test | `LocalizationTests`, the Help Book suites, `Scripts/build-app.sh`; the guide's "The Adjust tab" names **Settings** ▸ **Adjust** and the heading's **Reorder Sections…**, and is in the built book; the claims that a section has a fixed position are gone | Pass |
| AC10 | Script, Person | Scenario `sections` (item run with Settings closed and General last, and open on General; all 12 photo headings; absent on video Adjust, Info and the grid; a wrong pane fails); `ac10-first-open`, `ac2-buttons` (all 12, open and folded), `video-with-order`, `info-photo`. A real right-click and coming to the front: P2 | Pass (scripted); P2 open |

Design checks: **S1 passes** (`s1-selection`: nothing selected whenever the pane
opens, design 3.2). M1 is P1, M2 is P2, M3 is P3, M4 is P4.

The unit tests cover types this branch adds, so none can be run on `develop`.
`aMoveLeavesTheEditTheUndoHistoryAndTheCropAlone` has no window, so it guards
the model only; what the views do is shown by `ac3-crop` and `r3-tools`.

## Findings

None.

## Scripts

Each launch was
`<scratch>/App.app/Contents/MacOS/Gus -ApplePersistenceIgnoreState YES --library-root <scratch>/<library> --debug-script "<script>"`,
never activated. `App.app` is a copy of `build/Gus.app` with the identifier
`me.sesser.gus.debugtest.qa436` (its own suffix, because `.debugtest` already
held other runs' preferences), re-signed ad hoc; its preferences were deleted
afterwards. Libraries are six JPEGs, or one video for `libV`, made by
`photobench`. The scripts ran in the order below, and some start from the order
the one before saved.

### ac1-fresh (library `libA`)

```
await grid; focus IMG_00002; loupe; await loupe; inspector on; tab adjust; await render;
expect sections presets,crop,spots,develop,tone,colorMixer,blackAndWhite,colorGrading,details,lens,masks,effects; expect sectionorder presets,crop,spots,develop,tone,colorMixer,blackAndWhite,colorGrading,details,lens,masks,effects;
settings open; expect settings general; settings pane adjust; expect settings adjust; wait 1;
expect sectionorder presets,crop,spots,develop,tone,colorMixer,blackAndWhite,colorGrading,details,lens,masks,effects; expect settingsenabled -; expect settingsrow -;
settings print; settings snapshot <scratch>/ac1-settings.png; quit
```

Showed: exit 0, 7 checks. With no saved order (`defaults read` found no `adjust.sectionOrder` afterwards), the tab and the pane's model hold the default order, the three buttons are dimmed and no row is selected. `settings print`: `'Adjust' windows 1 size 480x498 rows 12 selected - content 298 visible 298`. The snapshot shows the 12 names in the default order.

### s1-selection (library `libA`)

```
await grid; focus IMG_00002; loupe; await loupe; inspector on; tab adjust; await render;
settings open; settings pane adjust; expect settings adjust; wait 1; expect settingsrow -;
settings select effects; expect settingsrow effects; expect settingsenabled Move Up;
settings pane general; expect settings general; wait 1;
settings pane adjust; expect settings adjust; wait 1;
expect settingsrow -; expect settingsenabled -;
settings select effects; expect settingsrow effects;
settings close; expect settings closed; settings open; expect settings adjust; wait 1;
expect settingsrow -; expect settingsenabled -;
settings select effects; expect settingsrow effects;
contextmenu heading crop Reorder Sections…; wait 1; expect settings adjust; expect settingsrow effects;
settings pane general; expect settings general; wait 1;
contextmenu heading masks Reorder Sections…; await settings adjust; wait 1;
expect settingsrow -; expect settingsenabled -; quit
```

Showed: exit 0, 19 checks. **S1 passes**: no row is selected, and all three buttons are dimmed, after General and back and after close and open. The same holds on arriving from General by **Reorder Sections…**. With Settings already on Adjust, choosing the item keeps the selection (design 4.1).

### ac2-buttons (library `libA`)

```
await grid; focus IMG_00002; loupe; await loupe; inspector on; tab adjust; await render;
settings open; settings pane adjust; expect settings adjust; wait 1;
settings select effects; expect settingsrow effects;
settings click Move Up;
settings click Move Up;
settings click Move Up;
settings click Move Up;
settings click Move Up;
settings click Move Up;
settings click Move Up;
settings click Move Up;
settings click Move Up;
settings click Move Up;
settings click Move Up;
expect settingsrow effects; expect settingsenabled Move Down,Restore Defaults;
settings select presets; expect settingsrow presets;
settings click Move Down;
settings click Move Down;
settings click Move Down;
settings click Move Down;
settings click Move Down;
settings click Move Down;
settings click Move Down;
settings click Move Down;
settings click Move Down;
settings click Move Down;
expect settingsrow presets; expect settingsenabled Move Up,Restore Defaults;
expect sectionorder effects,crop,spots,develop,tone,colorMixer,blackAndWhite,colorGrading,details,lens,masks,presets; expect sections effects,crop,spots,develop,tone,colorMixer,blackAndWhite,colorGrading,details,lens,masks,presets;
wait 1; settings snapshot <scratch>/ac2-settings.png;
contextmenu heading crop Expand All; wait 1;
expect headingstate effects open; expect headingmenu effects Collapse All,Expand All,-,Reorder Sections…;
expect headingstate crop open; expect headingmenu crop Collapse All,Expand All,-,Reorder Sections…;
expect headingstate spots open; expect headingmenu spots Collapse All,Expand All,-,Reorder Sections…;
expect headingstate develop open; expect headingmenu develop Collapse All,Expand All,-,Reorder Sections…;
expect headingstate tone open; expect headingmenu tone Collapse All,Expand All,-,Reorder Sections…;
expect headingstate colorMixer open; expect headingmenu colorMixer Collapse All,Expand All,-,Reorder Sections…;
expect headingstate blackAndWhite open; expect headingmenu blackAndWhite Turn On,-,Collapse All,Expand All,-,Reorder Sections…;
expect headingstate colorGrading open; expect headingmenu colorGrading Collapse All,Expand All,-,Reorder Sections…;
expect headingstate details open; expect headingmenu details Collapse All,Expand All,-,Reorder Sections…;
expect headingstate lens open; expect headingmenu lens Collapse All,Expand All,-,Reorder Sections…;
expect headingstate masks open; expect headingmenu masks Collapse All,Expand All,-,Reorder Sections…;
expect headingstate presets open; expect headingmenu presets Collapse All,Expand All,-,Reorder Sections…;
contextmenu heading crop Collapse All; wait 1;
expect headingstate effects folded; expect headingmenu effects Collapse All,Expand All,-,Reorder Sections…;
expect headingstate crop folded; expect headingmenu crop Collapse All,Expand All,-,Reorder Sections…;
expect headingstate spots folded; expect headingmenu spots Collapse All,Expand All,-,Reorder Sections…;
expect headingstate develop folded; expect headingmenu develop Collapse All,Expand All,-,Reorder Sections…;
expect headingstate tone folded; expect headingmenu tone Collapse All,Expand All,-,Reorder Sections…;
expect headingstate colorMixer folded; expect headingmenu colorMixer Collapse All,Expand All,-,Reorder Sections…;
expect headingstate blackAndWhite folded; expect headingmenu blackAndWhite Turn On,-,Collapse All,Expand All,-,Reorder Sections…;
expect headingstate colorGrading folded; expect headingmenu colorGrading Collapse All,Expand All,-,Reorder Sections…;
expect headingstate details folded; expect headingmenu details Collapse All,Expand All,-,Reorder Sections…;
expect headingstate lens folded; expect headingmenu lens Collapse All,Expand All,-,Reorder Sections…;
expect headingstate masks folded; expect headingmenu masks Collapse All,Expand All,-,Reorder Sections…;
expect headingstate presets folded; expect headingmenu presets Collapse All,Expand All,-,Reorder Sections…;
settings pane general; expect settings general; contextmenu heading effects Reorder Sections…; await settings adjust; expect settings adjust;
settings pane general; expect settings general; contextmenu heading crop Reorder Sections…; await settings adjust; expect settings adjust;
settings pane general; expect settings general; contextmenu heading spots Reorder Sections…; await settings adjust; expect settings adjust;
settings pane general; expect settings general; contextmenu heading develop Reorder Sections…; await settings adjust; expect settings adjust;
settings pane general; expect settings general; contextmenu heading tone Reorder Sections…; await settings adjust; expect settings adjust;
settings pane general; expect settings general; contextmenu heading colorMixer Reorder Sections…; await settings adjust; expect settings adjust;
settings pane general; expect settings general; contextmenu heading blackAndWhite Reorder Sections…; await settings adjust; expect settings adjust;
settings pane general; expect settings general; contextmenu heading colorGrading Reorder Sections…; await settings adjust; expect settings adjust;
settings pane general; expect settings general; contextmenu heading details Reorder Sections…; await settings adjust; expect settings adjust;
settings pane general; expect settings general; contextmenu heading lens Reorder Sections…; await settings adjust; expect settings adjust;
settings pane general; expect settings general; contextmenu heading masks Reorder Sections…; await settings adjust; expect settings adjust;
settings pane general; expect settings general; contextmenu heading presets Reorder Sections…; await settings adjust; expect settings adjust;
expect sections effects,crop,spots,develop,tone,colorMixer,blackAndWhite,colorGrading,details,lens,masks,presets; contextmenu heading crop; contextmenu heading crop Expand All; wait 1;
heading press effects; expect headingstate effects folded; heading press effects; expect headingstate effects open;
heading press crop; expect headingstate crop folded; heading press crop; expect headingstate crop open;
heading press spots; expect headingstate spots folded; heading press spots; expect headingstate spots open;
heading press develop; expect headingstate develop folded; heading press develop; expect headingstate develop open;
heading press tone; expect headingstate tone folded; heading press tone; expect headingstate tone open;
heading press colorMixer; expect headingstate colorMixer folded; heading press colorMixer; expect headingstate colorMixer open;
heading press blackAndWhite; expect headingstate blackAndWhite folded; heading press blackAndWhite; expect headingstate blackAndWhite open;
heading press colorGrading; expect headingstate colorGrading folded; heading press colorGrading; expect headingstate colorGrading open;
heading press details; expect headingstate details folded; heading press details; expect headingstate details open;
heading press lens; expect headingstate lens folded; heading press lens; expect headingstate lens open;
heading press masks; expect headingstate masks folded; heading press masks; expect headingstate masks open;
heading press presets; expect headingstate presets folded; heading press presets; expect headingstate presets open;
settings close; expect settings closed;
editvalue Roundness; key 4 0 return; await render; await writes; print adjust roundness; expect adjust roundness 40;
scroll 0; editvalue Exposure; key 1 return; await render; await writes; print adjust exposure; expect adjust exposure 1;
undo; await writes; expect adjust exposure 0; expect adjust roundness 40; undo; await writes; expect adjust roundness 0;
expect sections effects,crop,spots,develop,tone,colorMixer,blackAndWhite,colorGrading,details,lens,masks,presets; scroll 0; wait 1; snapshot <scratch>/ac2-library.png; quit
```

Showed: exit 0, 113 checks, no `reentrant operation` line. 11 clicks of **Move Up** and 10 of **Move Down** put Effects first and Presets last, in the model and in the tab's headings, each of the 12 once. Both snapshots were looked at: the Settings list shows that order; the window snapshot shows the photo (the inspector pane is blank, the known glass limit). Every heading, open and folded, listed `Collapse All, Expand All, -, Reorder Sections…` (Black & White after `Turn On, -`); the item, run from each of the 12, showed Adjust from General; each heading folded and unfolded; a value typed into Roundness (Effects, moved) and Exposure (Light) changed the photo, and two Undos took them back.

### ac4-same (library `libA`)

```
await grid; focus IMG_00002; loupe; await loupe; inspector on; tab adjust; await render; expect sections effects,crop,spots,develop,tone,colorMixer,blackAndWhite,colorGrading,details,lens,masks,presets; expect sectionorder effects,crop,spots,develop,tone,colorMixer,blackAndWhite,colorGrading,details,lens,masks,presets; quit
```

Showed: exit 0. A new launch on the same library shows the order `ac2-buttons` left.

### ac4-other (library `libB`)

```
await grid; focus IMG_00002; loupe; await loupe; inspector on; tab adjust; await render; expect sections effects,crop,spots,develop,tone,colorMixer,blackAndWhite,colorGrading,details,lens,masks,presets; expect sectionorder effects,crop,spots,develop,tone,colorMixer,blackAndWhite,colorGrading,details,lens,masks,presets; quit
```

Showed: exit 0. So does a launch on a different library root.

### ac10-first-open (library `libA`)

Before it: `defaults write me.sesser.gus.debugtest.qa436 settings.pane general`

```
await grid; focus IMG_00002; loupe; await loupe; inspector on; tab adjust; await render; expect settings closed; contextmenu heading lens Reorder Sections…; await settings adjust; expect settings adjust; wait 1; expect settingsrow -; expect sectionorder effects,crop,spots,develop,tone,colorMixer,blackAndWhite,colorGrading,details,lens,masks,presets; settings print; quit
```

Showed: exit 0, 4 checks. In a process where Settings had never been opened, with General saved as the last pane, **Reorder Sections…** opened one window on Adjust, nothing selected.

### video-with-order (library `libV`)

```
await grid; focus 0; inspector on; tab adjust; await sections presets; expect headingmenu presets Collapse All,Expand All; loupe; tab adjust; await sections presets,Look,Trim,Audio; expect headingmenu presets Collapse All,Expand All; expect headingmenu Look Collapse All,Expand All; expect headingmenu Trim Collapse All,Expand All; expect headingmenu Audio Collapse All,Expand All; tab info; await sections Keywords,Metadata,Contact; expect headingmenu Keywords Collapse All,Expand All; expect headingmenu Metadata Collapse All,Expand All; expect headingmenu Contact Collapse All,Expand All; quit
```

Showed: exit 0, 8 checks. With Presets saved last for photos, the video tab is still Presets, Look, Trim, Audio, and none of those, the grid's Presets or Keywords, Metadata and Contact has the item.

### info-photo (library `libA`)

```
await grid; focus IMG_00002; loupe; await loupe; inspector on; tab info; await sections Keywords,Metadata,Contact; expect headingmenu Keywords Collapse All,Expand All; expect headingmenu Metadata Collapse All,Expand All; expect headingmenu Contact Collapse All,Expand All; quit
```

Showed: exit 0. A photo's Info headings don't have the item either.

### ac3-crop (library `lib-ac3`)

```
sectionorder restore; await grid; focus IMG_00002; loupe; await loupe; inspector on; tab adjust; await render;
expect sections presets,crop,spots,develop,tone,colorMixer,blackAndWhite,colorGrading,details,lens,masks,effects;
contextmenu heading crop Expand All; wait 1; heading press effects; expect headingstate effects folded;
adjust crop begin; adjust crop rect 0.1 0.2 0.5 0.6; adjust crop show; adjust exposure 0.5; await render; await writes;
expect cropping yes; expect adjust exposure 0.5; expect undo Debug exposure; expect headingstate effects folded; expect headingstate crop open;
wait 1; snapshot <scratch>/ac3-before.png;
settings open; settings pane adjust; expect settings adjust; wait 1; settings select crop;
settings click Move Down;
settings click Move Down;
settings click Move Down;
settings click Move Down;
settings select effects;
settings click Move Up;
settings click Move Up;
settings click Move Up;
settings click Move Up;
settings click Move Up;
settings click Move Up;
settings click Move Up;
settings click Move Up;
settings click Move Up;
settings click Move Up;
settings click Move Up;
expect sections effects,presets,spots,develop,tone,colorMixer,crop,blackAndWhite,colorGrading,details,lens,masks; expect sectionorder effects,presets,spots,develop,tone,colorMixer,crop,blackAndWhite,colorGrading,details,lens,masks;
expect cropping yes; expect adjust exposure 0.5; expect undo Debug exposure; expect headingstate effects folded; expect headingstate crop open;
wait 1; snapshot <scratch>/ac3-after.png;
settings click Restore Defaults;
expect sections presets,crop,spots,develop,tone,colorMixer,blackAndWhite,colorGrading,details,lens,masks,effects; expect sectionorder presets,crop,spots,develop,tone,colorMixer,blackAndWhite,colorGrading,details,lens,masks,effects; expect settingsenabled Move Up;
expect cropping yes; expect adjust exposure 0.5; expect undo Debug exposure; expect headingstate effects folded; expect headingstate crop open;
settings close;
adjust crop show;
print undo;
adjust crop cancel; heading press effects; expect headingstate effects open; quit
```

Showed: exit 0, 24 checks. With a crop in use and Effects folded, **Move Down** moved Crop & Straighten itself and **Move Up** moved Effects to the top, then **Restore Defaults**. Throughout: crop in use, Exposure 0.5, Undo `Debug exposure`, Effects folded, Crop open. `adjust crop show` printed the same frame (0.1, 0.2, 0.5 x 0.6) before and after, and the two loupe snapshots show the same crop overlay.

### ac3-undo (library `lib-undo`)

```
await grid; focus IMG_00002; loupe; await loupe; inspector on; tab adjust; await render;
adjust contrast 20; await writes; adjust exposure 0.5; await render; await writes; expect undo Debug exposure;
settings open; settings pane adjust; expect settings adjust; wait 1; settings select effects;
settings click Move Up;
settings click Move Up;
settings click Move Up;
settings click Move Up;
settings click Move Up;
settings click Move Up;
settings click Move Up;
settings click Move Up;
settings click Move Up;
settings click Move Up;
settings click Move Up;
expect sectionorder effects,presets,crop,spots,develop,tone,colorMixer,blackAndWhite,colorGrading,details,lens,masks;
expect undo Debug exposure; expect redo -; settings close;
undo; await writes; expect adjust exposure 0; expect adjust contrast 20; expect undo Debug contrast;
expect sectionorder effects,presets,crop,spots,develop,tone,colorMixer,blackAndWhite,colorGrading,details,lens,masks;
undo; await writes; expect adjust contrast 0; expect undo -; sectionorder restore; quit
```

Showed: exit 0, 11 checks. After 11 moves, Undo still names the last edit and there is no Redo; two Undos take back the two edits in order and leave nothing to undo, so the moves added no step. The order stays through Undo.

### ac5-reorder (library `libA`)

```
await grid; focus IMG_00002; loupe; await loupe; inspector on; tab adjust; await render;
settings open; settings pane adjust; expect settings adjust; wait 1; settings select lens;
settings click Move Up;
settings click Move Up;
settings click Move Up;
settings click Move Up;
settings click Move Up;
settings select presets;
settings click Move Down;
settings click Move Down;
settings click Move Down;
print sectionorder; print sections; expect settingsenabled Move Up,Move Down,Restore Defaults; quit
```

Showed: exit 0. Order left as `crop,spots,develop,presets,lens,tone,colorMixer,blackAndWhite,colorGrading,details,masks,effects`.

### ac5-restore (library `libA`)

```
await grid; focus IMG_00002; loupe; await loupe; inspector on; tab adjust; await render;
print sections;
settings open; settings pane adjust; expect settings adjust; wait 1;
settings click Restore Defaults;
expect sections presets,crop,spots,develop,tone,colorMixer,blackAndWhite,colorGrading,details,lens,masks,effects; expect sectionorder presets,crop,spots,develop,tone,colorMixer,blackAndWhite,colorGrading,details,lens,masks,effects; expect settingsenabled -; quit
```

Showed: exit 0, 4 checks. **Restore Defaults** clicked: default in the tab and the model, all three buttons dimmed. `defaults export` before and after differs only by the removed `adjust.sectionOrder` (R5).

### ac5-relaunch (library `libA`)

```
await grid; focus IMG_00002; loupe; await loupe; inspector on; tab adjust; await render;
expect sections presets,crop,spots,develop,tone,colorMixer,blackAndWhite,colorGrading,details,lens,masks,effects; expect sectionorder presets,crop,spots,develop,tone,colorMixer,blackAndWhite,colorGrading,details,lens,masks,effects;
settings open; settings pane adjust; expect settings adjust; wait 1; expect settingsenabled -; settings snapshot <scratch>/ac5-settings.png; quit
```

Showed: exit 0, 4 checks. The default order is still shown after a relaunch.

### r3-tools (library `lib-r3`)

```
sectionorder restore; await grid; focus IMG_00002; loupe; await loupe; inspector on; tab adjust; await render;
contextmenu heading crop Expand All; wait 1;
heading press develop; heading press details;
adjust mask add linear; adjust mask add radial; adjust mask select 0; await render; await writes;
spots on; spot add 0.3 0.3; spot add 0.6 0.6; spot select 1; await render; await writes;
scroll 0; scroll 600; wait 1; click 1129 367; wait 1;
scroll 0; scroll 1400; wait 1; click 1075 369; wait 1;
expect headingstate develop folded; expect headingstate details folded; expect headingstate tone open; expect headingstate colorGrading open; expect headingstate masks open;
print undo;
spots print; print masks; buttons;
sectionorder set effects,masks,lens,details,colorGrading,blackAndWhite,colorMixer,tone,develop,spots,crop,presets; expect sections effects,masks,lens,details,colorGrading,blackAndWhite,colorMixer,tone,develop,spots,crop,presets; await render; wait 1;
expect headingstate develop folded; expect headingstate details folded; expect headingstate tone open; expect headingstate colorGrading open; expect headingstate masks open;
print undo;
spots print; print masks; buttons;
sectionorder restore; expect sections presets,crop,spots,develop,tone,colorMixer,blackAndWhite,colorGrading,details,lens,masks,effects; wait 1;
expect headingstate develop folded; expect headingstate details folded; expect headingstate tone open; expect headingstate colorGrading open; expect headingstate masks open;
spots print; print masks; buttons;
spots off; quit
```

Showed: exit 0, 17 checks, order reversed and restored. Spot tool on with spot 1 selected, Mask 1 of 2 selected (`spots print`, `print masks`), Tone Curve channel Red and Color Grading range Shadows (`buttons`: `selected 1`, `selected 0`), Light and Details folded: the same before, reversed and restored. The two `click` points were read from `buttons` for this window size.

### r7-string (library `libA`)

Before it: `defaults write me.sesser.gus.debugtest.qa436 adjust.sectionOrder -string effects,presets`

```
await grid; focus IMG_00002; loupe; await loupe; inspector on; tab adjust; await render; expect sections presets,crop,spots,develop,tone,colorMixer,blackAndWhite,colorGrading,details,lens,masks,effects; expect sectionorder presets,crop,spots,develop,tone,colorMixer,blackAndWhite,colorGrading,details,lens,masks,effects; quit
```

Showed: exit 0. A saved string gives the default order.

### r7-int (library `libA`)

Before it: `defaults write me.sesser.gus.debugtest.qa436 adjust.sectionOrder -int 7`

```
await grid; focus IMG_00002; loupe; await loupe; inspector on; tab adjust; await render; expect sections presets,crop,spots,develop,tone,colorMixer,blackAndWhite,colorGrading,details,lens,masks,effects; expect sectionorder presets,crop,spots,develop,tone,colorMixer,blackAndWhite,colorGrading,details,lens,masks,effects; quit
```

Showed: exit 0. A saved number gives the default order.

### r7-partial (library `libA`)

Before it: `defaults write me.sesser.gus.debugtest.qa436 adjust.sectionOrder -array effects curvesFromALaterBuild effects spots`

```
await grid; focus IMG_00002; loupe; await loupe; inspector on; tab adjust; await render; expect sections presets,crop,effects,spots,develop,tone,colorMixer,blackAndWhite,colorGrading,details,lens,masks; settings open; settings pane adjust; expect settings adjust; wait 1; settings print; quit
```

Showed: exit 0. An unknown name ignored, a repeat counted once, ten missing sections placed as R7 says.

### general (library `libA`)

Before it: `defaults delete me.sesser.gus.debugtest.qa436 adjust.sectionOrder`

```
await grid; settings open; settings pane general; expect settings general; wait 1; settings print; settings snapshot <scratch>/general.png; quit
```

Showed: exit 0. `'General' windows 1 size 480x343`; the snapshot shows both settings and the explanation, unclipped, with no scroll bar.

## For a person

Setup, in zsh, from the repository root:

```
Scripts/build-app.sh
swift run -c release photobench generate --output ~/gus-436/photos --jpeg 6 --dng 0 --heic 0 --jpeg-size 1200x800
swift run -c release photobench import --library-root ~/gus-436/library --source ~/gus-436/photos --imageio
build/Gus.app/Contents/MacOS/Gus --library-root ~/gus-436/library
```

This build shares its preferences with the installed app, so an order left here
is the one the installed app shows once it has the feature. Click **Restore
Defaults** at the end if you don't want that.

- **P1** (M1; AC2). **Settings** ▸ **Adjust**: drag a row to the top, one to the
  bottom and one by a single place. Each stays selected, the Adjust tab of the
  open photo follows at once, and Terminal prints no "reentrant operation" line.
- **P2** (M2; AC10). In a photo's Adjust tab, right-click one heading on its
  title and Control-click another on the empty part of its row: **Reorder
  Sections…** is last, after a separator. Choose it with Settings closed, open
  on **General**, and open on **Adjust** behind the library window: one Settings
  window comes to the front on **Adjust**.
- **P3** (M3). With **System Settings** ▸ **Keyboard** ▸ **Keyboard
  navigation** on, in **Settings** ▸ **Adjust**: Tab reaches the list and then
  the buttons, the arrows pick a row, and Space presses a button.
- **P4** (M4). Switch between **General** and **Adjust**: the title follows, and
  there is no clipping, scroll bar or empty band; minimize and zoom are dimmed.
  Then look at a reordered Adjust tab: separators between headings only, none
  above the first or below the last. (Snapshots showed both panes complete; the
  inspector can't be snapshotted.)

## Not filed

- `CopyImportTests/aCardPutInPlaceOfTheImportedOneIsNotTouched` failed once in four full runs here and not in 20
  runs alone: after card A was put back, `deleteSources` reported both files changed and kept them (lines
  808-809). The branch touches no card-import code, the failure deletes nothing, and one failure doesn't show
  it is over 1 in 10. A second sighting is worth an issue: the pre-push hook runs this test.
- S1 and the "open and folded" half of AC10 are not in scenario `sections`: both
  pass above, and a selection left behind would only be a highlighted row.
- Scenario `sections` folds Light, which its swap doesn't move: open state is
  kept per section, and `ac3-crop` folds a section that moves.
- In the debug script every `adjust` command, `adjust crop show` too, can leave
  an unnamed Undo step (already in `status.md`): script only, but it makes a
  later `expect undo` fail.
- `CLAUDE.md` and `README.md` still say `Scripts/test-app.sh` runs nine
  scenarios: the README is Ship's, `CLAUDE.md` is the owner's (already noted in
  `code-review.md`).

## Follow-up

(Confirmations of fixes and the owner's sign-off.)

### Owner's sign-off

- **Signed off:** 2026-12-26, by the owner, as relayed by the main session. After
  being given the "For a person" list (P1 to P4) with the run commands, the
  owner's whole reply was "Sign off".
- **Commit signed off:** `dab96257` (`feature/adjust-section-order`, issue
  #436). The last source commit is `333d2214`; the commits after it change only
  files in this folder.
- **Checks left open:** none named by the owner. No findings reported. Which of
  P1 to P4 the owner ran was not reported.
- **Follow-up issues:** none proposed by any stage, so there was nothing for the
  owner to pick.
