# Camera mattes as masks: QA

Owner: qa-tester. Date: 2026-12-07. Step 4 of `docs/WORKFLOW.md`.
Tested: `feature/portrait-depth-mattes` at `a233d52` (code at `f525a97`; later commits are docs), on a MacBook Pro
(Apple M4 Pro), macOS 27.2.1 (26B131), Xcode with the macOS 27.2 SDK (the bundle records `sdk 27.2`).
Issue #332, Complexity Hard. Inputs read: the PRD (issue body), `design.md`, `status.md`, `review.md`, `code-review.md`.

## Verdict

Passes: all nine acceptance criteria are shown by a test, and the ones the app can show were also shown in a scripted
run of a bundle copy; no failures and no findings for the engineer. Seven checks remain for a person (P1 to P7),
mostly what needs a key window or a real eye (the menu-bar header that decides F2, edge quality on real photos, the
look of the offline state); a Portrait photo stored turned (orientation other than 1) has never been tested on a real
file (P7, or a known limit).

## Acceptance criteria

| AC | How | Evidence | Result |
|---|---|---|---|
| AC1 reader returns each matte from HEIC and JPEG; none without, no failure; master hash and mtime unchanged | Test, Script | `CameraMatteTests.readsEachMatte` (HEIC and JPEG, orientation 6, bytes, SHA-256 and mtime unchanged), `.noMattes` (plain JPEG, gain-map HEIC, some kinds only, a `.dng` name, a missing file), `.empty`, `.emptyThreshold`, `.damaged`; real files `CameraMatteSampleTests` (10 Portrait HEICs read, 6 HEICs and 2 Pixel JPEGs offer none; SHA-256 of all 18 files identical before and after, checked by me with `shasum`); Script S1, S5 (offered lists per file) | Pass |
| AC2 Skin offered; the mask changes only where the matte is | Test, Script | `CameraMatteRenderingTests.turnedQuarterMatte`, `.combines`; Script S1 (offered, added, undo `Add Skin Mask`) and S2 (pixel readings of a snapshot: Skin brightens the face only, glasses subtracted from it stay as they were, Hair only the hair, Portrait Subject the figure; sky unchanged in all) | Pass |
| AC3 no camera data: nothing offered, renders identical, goldens unchanged | Test, Script | `CameraMatteRenderingTests.idleComponentsRenderAsWithout` (empty, absent, raw, unreadable x every operation x invert: byte-equal), `.existingStacksUnchanged`; full `swift test` 1,817 passed; `git diff develop...HEAD` touches no golden, no `Package.swift`, no catalog migration, no pipeline version; Script S5 (`plain.jpg`, `pair.dng`: offered `[]`, shipped tooltip) | Pass |
| AC4 quarter-size, turned matte = same shape on the oriented photo; follows crop and straighten | Test, Script (synthetic only) | `CameraMatteRenderingTests.turnedQuarterMatte` (orientations 6, 8, 3, 1), `.followsCropAndStraighten`, `.followsDistortion`; `CameraMatteTests.orientation` (1 to 8 against `CIImage.oriented`). Mutation check M-1 below: with the turn disabled `turnedQuarterMatte` fails for 6, 8 and 3 and passes for 1, as it should. Script S3 (`portrait-turned.heic`: Skin lands on the upright face). **No real turned file exists** (see P7) | Pass (synthetic); real turned file Open (P7) |
| AC5 no table or migration; stored mask holds only the kind; master offline: unavailable, stack not rewritten | Test, Script | `CameraMatteCommandTests.addAndList` (stored JSON `{"shape":"cameraSkin"}`, no `maskRaster` row, master deleted: states `unreadable`, add refused `fileNotFound`, stack byte-equal); diff has no migration; `CameraMatteTests.strictReading`, `.storeFileGoesAway`; Script S6 (volume ejected with the photo open: rows Can't be read, From the Camera group gone, one Activity warning; remount: rows back, still one warning) | Pass |
| AC6 loupe, export and `photocli render` agree | Test, Script | `CameraMatteRenderingTests.loupeExportAndCommandLineAgree` (generator, `LiveRenderSession`, `photocli render --stack --out`, within 3 % of each other and 2x on the subject); Script S4 (`photocli render` of a version with a Skin mask brightens the face only) | Pass |
| AC7 refined edge matches the guided-filter CPU reference | Test | `CameraMatteRenderingTests.refinedMatchesReference` (`GuidedFilterReference`, the AI masks' bound; also byte-equal to a detection's refined result) | Pass |
| AC8 `mask list` shows the camera kind; `mask add --shape <kind>` works or errors clearly | Test, Script | `CameraMatteCommandTests.addAndList`, `.refusals`, `.described`; Script S4 (real `photocli` against the scratch library: add, list with `state`, errors naming what the photo has, `--params` refused, dry run writes nothing) | Pass |
| AC9 a matte mask on the JPEG does not appear on the RAW | Test, Script | `CameraMatteCommandTests.pairKeepsItsOwn`; Script S7 (Skin added on `pair.heic`; `pair.dng` shows 0 masks and offers nothing; `pair.heic` still has it) | Pass |

Design requirements the designer marked as needing a manual check (M1 to M10 in `review.md`) are in "For a person",
each cited. The ones a script could show were run (S1, S2, S5, S6, S8); what stays is only what needs a key window or
an eye.

### Test runs

- `swift test` (full, this branch): **1,817 tests in 244 suites passed** (119.3 s), exit 0, goldens unchanged.
- Real files, read only, from `/Users/randy/Projects/gus-test-files/depth-maps`:
  `CAMERA_MATTE_SAMPLES` = IMG_0613, 0614, 0615, 0617, 0618, 0621, 0622, 0624, 0626, 0627;
  `CAMERA_MATTE_NONE` = IMG_0593, 0594, 0595, 0597, 0603, 0605 and the two `PXL_*.PORTRAIT.jpg`;
  `swift test --filter "CameraMatte|LocalizationTests|DetectionMaskModelTests"`: **43 tests in 6 suites passed**;
  `Camera mattes in real files` ran (13 s, not skipped). `shasum -a 256` of all 18 files before and after: identical.
- **M-1, mutation in a scratch copy of the branch** (outside the checkout, deleted after): in
  `CameraMattes.oriented`, the guard `(2...8).contains(orientation)` changed to `guard false, …` (the matte never
  turned). `--filter "CameraMatteRenderingTests|CameraMatteTests"`: 22 tests, 38 issues, exit 1. Failing:
  `turnedQuarterMatte` (6, 8, 3), `readsEachMatte` (HEIC and JPEG), `orientation` (2 to 8). The orientation tests do
  fail without the behavior.
- Reading: each AC's test asserts the behavior in the AC (a region test against the same shape drawn on the oriented
  photo, a CPU reference, byte equality for the idle cases), not only that nothing throws. `loupeExportAndCommandLineAgree`
  skips a comparison when the pixel counts differ, but asserts the sizes first, so a mismatch fails there.
  `pairKeepsItsOwn` is a catalog-level test of the shipped per-file rule, which is why S7 repeats it in the app.
- The tests this branch adds are not run N times here; the code review's structural determinism argument stands
  (own store, own temporary folder, no timing or pool order), and I ran the suite once in full and the camera suites
  twice more (the mutation run and the real-file run) without a flake.

## Findings

None for the engineer.

Observations, not findings:

- **Known limit, rotated real photos.** All of the owner's samples (10 Portrait, 6 other) are EXIF orientation 1
  (the iPhone 17 Pro stores them upright), so the turned-matte path (orientations 2 to 8) is tested only with
  synthetic files that `CameraMatteImages` writes under the reader's own assumption (the matte stored in the photo's
  stored frame, which Apple's `AVPortraitEffectsMatte.applyingExifOrientation` supports). P7 is the one real check and
  only applies if the owner has such a photo.
- **Known limit, from the code review (follow-ups in #363).** A master deleted or moved by another app while open on
  a mounted volume still reads "From the camera." while renders skip the mask (C1's render-side trigger), and a frame
  committed while the data was unreadable is kept as that edit's in-memory preview until the next change (C5). Neither
  is an AC; both are memory-only and the next launch renders correctly.
- **Debug-script note.** `focus pair.heic` does not select the HEIC half of a pair (the name has no extension in
  `focus`); `status.md`'s table says it did. `pairs grouped; focus pair; pairfile jpeg` does (S7).
- **Snapshot timing.** A snapshot taken before the full-size render settles (about 6 s on a fresh library) is a
  lighter, preview-tier picture; compare a masked snapshot only with a baseline taken after the same wait (S2).
- The branch's bundle has no Help Book (the `help-book` tool reached `develop` after the branch was cut); the guide
  text was checked by reading (P-list note under M10).

## Scripts

All of these ran against a copy of the bundle with its own identifier (`me.sesser.gus.debugtest.qa332`, re-signed ad
hoc), on a scratch library, every launch with `--library-root`; no activated (`open`) launch; the bundle was never
`open`ed. Setup:

```sh
Scripts/build-app.sh
SC=<scratch folder>
swift run -c release photobench mattes --output $SC/photos
swift run -c release photobench import --library-root $SC/lib --source $SC/photos
cp -R build/Gus.app $SC/app/Gus.app
plutil -replace CFBundleIdentifier -string me.sesser.gus.debugtest.qa332 $SC/app/Gus.app/Contents/Info.plist
codesign --force --deep --sign - $SC/app/Gus.app
# each run (Edits are saved in the library, so re-import into a fresh $SC/lib before a run that reads pixels)
$SC/app/Gus.app/Contents/MacOS/Gus --library-root $SC/lib --debug-script "<script>"
```

**S1, AC1, AC2: offered kinds, add, undo, combine** (`portrait-all.heic`)

```
wait 3; focus portrait-all; loupe; wait 3; tab adjust; print masks; adjust mask camera skin; wait 1; print masks; print undo; undo; wait 1; print masks; redo; wait 1; adjust mask cameracomponent teeth subtract; adjust mask cameracomponent glasses intersect; print masks; adjust mask camera portrait; wait 1; print masks; quit
```

Showed: offered `cameraPortrait, cameraSkin, cameraHair, cameraTeeth, cameraGlasses`, Teeth `empty`, the rest `found`;
`Skin` mask at +0.3 EV with caption "From the camera."; undo names `Add Skin Mask`, and undo leaves 0 masks; Teeth
subtract caption "The camera found no teeth in this photo. It selects nothing."; a second mask `Portrait Subject`.

**S2, AC2: the mask changes only where the matte is** (fresh library per run; baseline after the same wait)

```
wait 3; focus portrait-all; loupe; wait 6; tab adjust; snapshot $SC/f_base.png; quit
wait 3; focus portrait-all; loupe; wait 3; tab adjust; adjust mask camera hair; wait 3; snapshot $SC/f_hair.png; quit
wait 3; focus portrait-all; loupe; wait 3; tab adjust; adjust mask camera portrait; wait 3; snapshot $SC/f_portrait.png; quit
wait 3; focus portrait-all; loupe; wait 3; tab adjust; adjust mask camera skin; adjust mask cameracomponent glasses subtract; wait 3; snapshot $SC/f_skin.png; quit
```

Pixel readings (RGB, base then with the mask), looked at in the snapshots as well:

| Mask | face | hair | glasses | shirt | sky |
|---|---|---|---|---|---|
| Hair | 219,167,140 then 219,168,139 | 62,38,20 then 69,43,23 | 26,25,31 then 26,25,29 | same | same |
| Skin minus Glasses | 219,167,140 then 241,185,153 | unchanged | unchanged | unchanged | same |
| Portrait Subject | then 241,185,153 | then 69,43,23 | then 29,29,32 | 50,78,138 then 55,86,152 | same |

Each mask moves exactly the region its matte marks (about +0.3 EV) and nothing outside it. The glass panes are blank
in snapshots (known); the content area is what is read.

**S3, AC4: a photo stored turned** (`portrait-turned.heic`)

```
wait 3; focus portrait-turned; loupe; wait 6; tab adjust; snapshot $SC/t_base.png; adjust mask camera skin; wait 4; snapshot $SC/t_skin.png; quit
```

Showed: face 219,167,140 then 241,185,153; hair, glasses, shirt and sky unchanged: the Skin selection sits on the
upright face of a photo whose pixels are stored turned.

**S4, AC6, AC8: `photocli` against the scratch library** (app not running; versions from `photocli query images`)

```
photocli mask list --version 2 --library-root $SC/lib
photocli mask add --version 1 --shape cameraSkin --library-root $SC/lib --dry-run
photocli mask add --version 6 --shape cameraHair --library-root $SC/lib --dry-run
photocli mask add --version 6 --shape cameraTeeth --library-root $SC/lib
photocli mask add --version 3 --shape cameraPortrait --library-root $SC/lib
photocli mask add --version 4 --shape cameraSkin --params '{}' --library-root $SC/lib
photocli mask add --version 4 --shape cameraSkin --set exposure=1 --library-root $SC/lib
photocli mask list --version 4 --library-root $SC/lib
photocli render --version 4 --library-root $SC/lib --out $SC/cli_skin.png
```

Showed: the list names `cameraSkin` with `"state":"found"` for the mask the app added; on the raw "This photo has no
camera data for skin. It has none." (exit 2); on `portrait-some` Hair `found` (dry run, `written: false`) and Teeth
"…no camera data for teeth. It has: cameraSkin, cameraHair."; on the plain JPEG "…for the portrait subject. It has
none."; `--params` "takes no --params: the camera's data decides it"; the real add `written: true`, stored component
`{"shape":"cameraSkin"}`; the render (looked at) has +1 EV on the face only.

**S5, AC1, AC3, AC9: what each file offers** (one launch per file)

```
wait 3; focus <file without extension>; loupe; wait 3; tab adjust; print masks; quit
```

| File | `camera offered` |
|---|---|
| `portrait-all`, `portrait-turned`, `portrait-jpeg` | all five (Teeth `empty`) |
| `portrait-some` | `cameraSkin, cameraHair`; Portrait, Teeth, Glasses `absent` |
| `plain`, `pair.dng` | `[]` |
| `pair.heic` (`pairs grouped; focus pair; pairfile jpeg`) | `cameraPortrait, cameraSkin` |

**S6, AC5: the master's volume goes away with the photo open, then comes back.** A 40 MB FAT32 image
(`hdiutil create -size 40m -fs "MS-DOS FAT32" -volname QA332 -layout NONE`, attached; `portrait-all.heic` and
`plain.jpg` copied in; imported by reference). Shell timeline: app started at t=0, `hdiutil detach -force` at about
t=16 s, `hdiutil attach` at about t=28 s.

```
wait 3; focus portrait-all; loupe; wait 4; tab adjust; adjust mask camera skin; print activity; wait 14; print masks; print activity; wait 14; print masks; print activity; quit
```

Showed: after the add, Skin `found`, no Activity warning. After the eject: all five kinds `unreadable`, offered `[]`,
the Skin row "The camera data in this photo could not be read. It selects nothing. Open the photo again to try once
more.", Activity `warning true unseen 1`, last row `[Camera Data “Skin”] Couldn't read the camera data in
portrait-all.heic.`. After the remount: all five back (Teeth `empty`), "From the camera.", still `unseen 1` (no second
warning). The disk image was ejected afterwards.

**S7, AC9: pair keeps its own** (fresh library)

```
wait 3; pairs grouped; focus pair; pairfile jpeg; loupe; wait 3; tab adjust; adjust mask camera skin; wait 2; print title; print masks; pairfile raw; wait 3; print title; print masks; pairfile jpeg; wait 3; print title; print masks; quit
```

Showed: `pair.heic` has the `Skin` mask; `pair.dng` shows `masks 0` and offers nothing; back on `pair.heic` the mask is
still there.

**S8, captions, menus, tooltips** (`portrait-all`, `portrait-some`)

```
wait 3; focus portrait-all; loupe; wait 4; tab adjust; adjust mask camera skin; adjust mask cameracomponent teeth subtract; adjust mask camerastate skin unreadable; adjust mask camerastate hair absent; adjust mask camerastate teeth empty; adjust mask camerastate glasses loading; print masks; adjust mask camerastate all real; quit
wait 3; focus portrait-all; loupe; inspector on; wait 4; tab adjust; adjust mask camera skin; scroll bottom; wait 1; buttons; quit
wait 3; focus portrait-some; loupe; inspector on; wait 4; tab adjust; adjust mask camera skin; scroll bottom; wait 1; menupick 1241 330 Teeth; menupick 1241 330 Hair; print masks; quit
```

Showed: the captions as designed for unreadable and empty; an `absent` or `unreadable` kind leaves the offered list,
`loading` leaves it and shows no caption; `real` drops the override. Tooltips: with camera data "New mask from the photo
or from the camera's data" and "Add to this mask from the photo or from the camera's data"; on `plain.jpg` the shipped
"New mask from the photo: Subject, People or Background". On `portrait-some` the Detect pull-down has no Teeth
("no menu item Teeth") and picking Hair adds a `Hair` mask.

**Not checkable by script** (no key window without an activated launch, which the owner has not allowed):
`menuitems From the Camera` (the menu bar's header), key handling, pull-down appearance. These are P1 to P6.

**Safety checks after the runs:** no `Gus` process running; the owner's library
(`~/Library/Application Support/Gus/Library`) has no file newer than my start (newest is `catalog.sqlite-wal`, older
than the run); `git status` of the checkout clean (the only file I write is this one).

## For a person

Build the bundle and run it on a scratch library, never on the real one:

```sh
cd /Users/randy/Projects/Gus
Scripts/build-app.sh
swift run -c release photobench mattes --output ~/gus-qa/photos
swift run -c release photobench import --library-root ~/gus-qa/library --source ~/gus-qa/photos
build/Gus.app/Contents/MacOS/Gus --library-root ~/gus-qa/library
```

`~/gus-qa/photos` holds `portrait-all.heic`, `portrait-some.heic`, `portrait-turned.heic`, `portrait-jpeg.jpg`,
`pair.heic`/`pair.dng`, `plain.jpg`. For real Portrait photos, add a copy of some of the owner's to `~/gus-qa/photos`
before importing (copies only; the originals are not touched). No VoiceOver or other macOS version checks, by project rule.

- **P1. Menu bar header (decides F2).** Covers designer M1, engineer M1, designer M2 (menu half). Open
  `portrait-all.heic` (or a real Portrait photo) in the loupe, click the photo, open **Adjust ▸ New Mask**. Look for:
  a non-selectable "From the Camera" header over Portrait Subject, Skin, Hair, Teeth, Glasses (only the kinds the
  photo has: try `portrait-some.heic`), with **exactly one** separator above the header. If there are two separators in
  a row, the header is missing, or the header can be chosen, report which: that is F2 (remove the `Divider()` or use
  the fallback submenu). Then open `plain.jpg`: the menu has no camera group and the AI items are as before.
- **P2. Real Portrait photo: add, look and edges.** Covers designer M3, M5, M6 and engineer M1, M4, M5. On a real
  iPhone Portrait photo, in the wand pull-down of **New Mask** and of **Add to Mask**: header, separator and order read
  well, the row does not jump when you arrow between a Portrait photo and a plain one. Add Portrait Subject, Skin and
  Hair: the red overlay shows for about 1.5 s with its edge on the person, not offset; at 100% (`Z`) the edges are clean
  enough to edit (compare with a Subject mask). Add Skin, then Hair with Subtract, then Portrait Subject with
  Intersect and with Invert: the result is what the words say. Undo and Redo restore each step in one step; History
  names `Add Skin Mask`.
- **P3. Real files with nothing there.** Covers designer M4 (second half). On the owner's samples IMG_0617, 0621 and
  0626 add Teeth; on IMG_0613, 0614, 0617 and 0618 add Glasses: the row says it found none and the mask selects
  nothing, and the overlay does not flash. On IMG_0624 add Teeth and on IMG_0615 add Glasses (the weakest real mattes,
  70 and 75 of 255): the row says "From the camera." and a Teeth or Glasses edit visibly lands on the mouth or the
  glasses.
- **P4. Caption wrapping at the narrowest inspector.** Covers designer M4 (first half), engineer M3. Drag the
  inspector to its narrowest width, add a camera mask, and force each state with the debug script (launch as above with
  `--debug-script "wait 3; focus portrait-all; loupe; inspector on; tab adjust; adjust mask camera skin; adjust mask camerastate skin unreadable; wait 600"`,
  then `absent`, `empty` in a second launch) and read the Empty caption and the two problem captions: they wrap inside the row at the title's inset,
  the triangle is on the first line only for Not in the photo and Can't be read.
- **P5. A volume going away.** Covers designer M7 and M8, engineer M6 and M7. Put `portrait-all.heic` on a disk image or
  card (a FAT32 image from `hdiutil create -size 40m -fs "MS-DOS FAT32" -volname QA`, then attach it), import it by
  reference, open it in the loupe, add Skin and adjust its Exposure. Eject the disk: the Adjust tab stays, the camera
  row reads "The camera data in this photo could not be read…" with a triangle, the From the Camera group is gone from
  the pull-down and from Adjust ▸ New Mask, History has no new entry, and Activity has exactly one
  `Camera Data “Skin”` warning ("Couldn't read the camera data in portrait-all.heic." and "The original could not be
  opened."). Attach it again: the row reads "From the camera." again, the Skin mask can be edited, and no second
  warning appears. The scripted half passed (S6); this is the look and the editing. Then select a photo whose disk is
  already away: the Adjust tab shows "Original Offline" with no mask rows.
- **P6. Update Detection.** Covers designer M9. On a mask with only camera components, the row's ⋯ menu, the context
  menu and **Adjust ▸ Update Detection** have no Update item (or a dimmed one); on a mask with Subject plus Skin,
  only Subject updates.
- **P7. A real turned Portrait photo (only if the owner has one).** Covers the code review's orientation question
  (R4, AC4). Every sample so far is orientation 1. If the owner has a Portrait photo from an older iPhone (one that
  records EXIF orientation 6 or 8, typically a portrait-held shot from before the 15), import a copy, add Skin and
  Portrait Subject: the overlay and the edit sit on the person, not turned or mirrored. If there is no such photo,
  this stays a known limit: AC4's synthetic tests (all eight orientations) and Apple's
  `applyingExifOrientation` convention are the only evidence.

Note on the guide (designer M10): the guide's "Masks from the camera" paragraph was read against the String Catalog
and the UI: **From the Camera**, **Portrait Subject, Skin, Hair, Teeth, Glasses**, **From the camera.**, the Add to
Mask clause and the Activity warning sentence all match. Its Help Book rendering is covered by the Ship merge's build
(`help-book` is not in this branch's bundle), so there is no person step.

## Follow-up

No findings were raised, so there are no reruns.

**Owner's sign-off, 2026-12-07.** The owner signed off ("Sign off. Looks good") on commit `4208404` (the QA commit,
HEAD of `feature/portrait-depth-mattes`). They ran a copy of the bundle (bundle identifier `me.sesser.gus.signoff332`)
on a scratch library at `~/gus-qa/library` holding the synthetic `photobench mattes` photos plus copies of their 18
sample photos. No checks were named as left open.

- P1 (menu-bar header) passed by that sign-off: no doubled separator and the header renders, so design review F2
  needs no change.
- The owner did not say which of P2 to P6 they ran; they named none as open.
- P7 (a real turned Portrait photo) has no sample, so it is a **known limit**, not an open check: orientation is
  covered only by the synthetic tests for all eight orientations (AC4) and Apple's `applyingExifOrientation`
  convention.
- Other known limits (code review C1, render side, and C5) are tracked in #363.
