# Older builds strip newer parameters inside a known adjustment: QA

Owner: qa-tester. Date: 2026-12-22. Step 4 of `docs/WORKFLOW.md`.
Tested: `bug/adjustment-unknown-keys` at `eecdce0f`, against `origin/develop`
`06ace366` built in a scratch copy, on an Apple M4 Pro, macOS 27.3 (26C62),
Xcode 27.3 (SDK 27.3).

## Verdict

Pass with notes. Every write path I tried keeps a later build's parameter with
its value unchanged, the picture is byte for byte the one without it, and the
bug reproduces on `develop`. One Nit (Q1, a missing test) and three things for
the owner to judge at sign-off.

## Acceptance criteria

A bug fix has no PRD, so the rows are what issue #396, the owner's ruling and
the Bug section of `status.md` require. "Later stack" means a stack seeded as
under **Scripts**. Test names are in `UnknownParameterTests` unless named.

| # | Requirement | How | Evidence | Result |
|---|---|---|---|---|
| R1 | The bug: `develop` strips the parameter, the branch keeps it | Test, Script | S1. On `develop`'s sources 17 of the 18 core tests and the app test fail; the one that passes, "They render nothing", should | Pass |
| R2 | Editing the same or another adjustment keeps it, in the app; editing stays enabled | Test, Script | "Opened and saved…", "Editing another parameter…", `AdjustmentEditorTests/aLaterBuildsParameterSurvivesEveryEdit`; S2, S3 (editor state `ready`) | Pass |
| R3 | `photocli develop` `--set` and `--reset` keep it | Test, Script | "photocli develop keeps them…"; S4, and `mask add`, `set`, `remove` | Pass |
| R4 | Paste and a preset keep the target's and bring none of the source's | Test, Script | "A paste keeps the target's…", "A preset applied…", "A preset of a later build…"; S2, S3 (source values of 99 never arrive; a preset saved from a photo holds none) | Pass |
| R5 | Reset of a value, a heading, and Reset All keep it | Test, Script | "Resetting a heading…", "Reset All Adjustments keeps them…"; S2, S3, S4 | Pass |
| R6 | A grid batch over several photos keeps it (paste, preset, Auto Tone, Rotate, Reset All) | Test, Script | "A batch change, its undo and a History entry…"; S5 | Pass |
| R7 | Undo, redo, History revert, quit and reopen, Duplicate keep it; a group off and on | Test, Script | Same batch test, "Turning a group off and on…", app test; S2, S3, S5 | Pass |
| R8 | The photo renders as if the parameter were absent | Test, Script | "They render nothing…"; S6 (identical files, JPEG and DNG) | Pass |
| R9 | No existing stack renders differently; no golden or pipeline version change | Test, Script | `git diff origin/develop..HEAD` has nothing under `Goldens` or `Sources/PhotoCore/Preview`; `currentPipelineVersion` 15; goldens pass; S6, S10 | Pass |
| R10 | A newer schema, a damaged stack and one over the mask limits are still never written over, editing off | Script | S7 | Pass |
| R11 | A test fails when a parameter is added without being preserved | Test | `UnknownParameterRuleTests` (4), read and passing. The mutations that make it fail are recorded in `status.md` and `code-review.md`; I did not rerun them (I don't edit sources) | Pass |
| R12 | `develop --reset all` never splits a later video look, in three forms; trim and sound go | Test, Script | "…keeps a later build's look whole…", "--reset all keeps a look whole beside…", "…never leaves a video an adjustment without its look…"; S8 | Pass |
| R13 | A change that changes nothing keeps the stack and its hash; `develop` reports `changed` and `written` false; grid batches too | Test (part), Script | "A reset with nothing to reset…"; S9, S5 | Pass; Q1 |
| R14 | An ordinary library behaves as on `develop` | Script | S10: identical stacks, on/off states, History counts, Undo names and hashes | Pass |
| R15 | The User Guide paragraph is in the built Help Book | Script | `grep` finds it in `Help.help/…/presets.html` | Pass |

Suites: `swift test` once: 2251 tests in 279 suites passed with 1 known issue
(#346), then 101 tests in 17 suites passed. "A launch removes only the
temporary folders of launches that have ended" passed.
`Scripts/test-app.sh --bundle build/Gus.app`: 9 passed, 0 failed. The machine
was heavily loaded by other work during the runs; nothing failed for it.

## Findings

**Q1 (Nit): no test pins the new no-change answer of `photocli develop`, or a
`--set` of the value already there.** "A reset with nothing to reset…" covers
resets through `EditStack.applying` and the grid's Reset All. Nothing asserts
that `develop` prints `changed` and `written` false, or that a same-value
`--set` keeps a stack stored in another order. The behavior is right today
(S9); it is also the part the owner is asked to approve. To reproduce on a
scratch library:

```
photocli develop --version 1 --set tone.contrast=20 --library-root LIB
photocli develop --version 1 --set tone.contrast=20 --library-root LIB
```

Stored before the second run, in another order:
`futureModule {"x":1} | tone {"contrast":20} | exposure {"ev":0.5}`. After, the
same text and hash, no History entry, `changed` false and `written` false (on
`develop`: rewritten, new hash, a History entry, both true). Expected: a test
in `CommandTests` or `UnknownParameterTests` that says so. It does not block.

## For the owner at sign-off (judgement, not checks)

**1. What Reset All leaves (`status.md`, question Q1).** A later build stores
`tone {"contrast":40,"laterAmount":35}`. In this build you choose Reset All
Adjustments. You see the original photo, every control at its default, no
heading marked as edited, and "Reset Adjustments" in History. Nothing says
anything is left. The stored stack is `tone {"laterAmount":35}`. Open the
library in the later build and the photo is **not** the original: its newer
setting is still applied at 35, and you reset it again there. The same holds
for a reset of one heading, for every photo of a grid Reset All, and the other
way round for paste and preset: the target does not get the source's newer
setting, so the two photos differ in the later build. If both builds share the
preview cache, the later build may also show the older build's preview, without
the setting, until the photo is edited (`status.md` Q2; not checked).

**2. Videos are the exception.** A video's look goes whole. With this build's
own look holding a newer parameter, **Remove Look** in the app and
`photocli develop --reset all` delete that parameter (seen in S8: the stored
stack loses `tone.laterAmount`; Undo brings it back). This is `status.md`'s
decision ("go with the look"), and it differs from what photos do. A later
build's look (the three forms in R12) is kept whole, and the app shows such a
video as not editable.

**3. The wider change.** An edit that changes nothing, or only reorders, now
keeps the stored stack and hash. `photocli develop` then says `changed` and
`written` false (`develop` said true). In a grid batch, a photo that already
matches gets no History entry; the batch still registers one Undo step, which
does nothing visible when no photo changed (as on `develop`), and no count of
unchanged photos is shown.

## Scripts

### What was written into the scratch catalogs

Libraries came from `photobench generate --jpeg 6 --dng 1 --videos 4` and
`photobench import --imageio`, one copy per check, under the session
scratchpad. A later build was simulated with one statement per photo:

```
UPDATE version SET editStack=?, editStackHash=? WHERE id=?
```

`editStack` is the stack as canonical JSON (sorted keys). `editStackHash` is
the SHA-256 of the canonical JSON of the enabled, non-HDR operations' `kind`,
`kindVersion` and `parameters` plus `schemaVersion`; I checked that this gives
the hash `photocli` itself writes. No History rows were inserted. For the
unreadable stacks of S7 the hash is that of the raw text. After each step the
stored `editStack`, the hash and the History count were read back.

`LATER` below is
`"laterAmount":35,"laterMode":"fine","laterIsOn":true,"laterCurve":[0,0.25,1,0.75],"laterShape":{"x":0.5}`.
`CLI` stack, version 1 (schema 2): `exposure {"ev":0.5,"laterAmount":35}`,
`tone {"contrast":20,LATER}`, `grain` off `{"strength":10,"laterAmount":3}`,
`presence` kind version 2 `{"clarity":9}`, `futureModule {"x":1}`.
`APP` stack, versions 1, 4, 5 (6): `crop {"angle":1,"laterAmount":8}`,
`exposure {"ev":0.1|0.4|0.5,"laterAmount":35}`, `tone {"contrast":21|24|25,LATER}`,
`vignette {"laterAmount":7}`, `grain` off `{"strength":10,"laterAmount":3}`,
`noiseReduction {"luminance":10,"laterAmount":4}`, `presence` 2, `futureModule`.
Version 2 (paste source): `exposure {"ev":-0.3,"laterAmount":99}`,
`tone {"contrast":5,"laterAmount":99}`, `sharpen {"amount":50,"laterSourceOnly":99}`.
Version 3 (preset source): `exposure {"ev":0.25}`,
`tone {"contrast":33,"laterAmount":99}`, `grain {"strength":44,"laterAmount":99}`.

The app was a copy of the development bundle with identifier
`me.sesser.gus.debugtest`, its executable run directly:
`Gus -ApplePersistenceIgnoreState YES --library-root <scratch> --debug-script "…"`.
Each step below is one line of commands; steps were joined with `; ` and ended
with `quit`. To read the database between steps, each was followed by
`await writes; print undo; await file <marker>`.

### S1: the bug on `develop`

`photocli develop --version 1` on the `CLI` stack, built from `06ace366`:

| Command | Stored afterwards |
|---|---|
| `--set tone.contrast=30` | `exposure {"ev":0.5} \| tone {"contrast":30} \| grain OFF {"strength":10} \| presence@2 \| futureModule` |
| `--set vignette.amount=20` | every `later…` parameter gone, the same way |
| `--reset all` | `(empty)`, the unknown operations too |

In `develop`'s app, the `APP` stack, `focus IMG_00001; loupe; adjust exposure 1.2`:

```
before: crop {"angle":1,"laterAmount":8} | exposure {"ev":0.1,"laterAmount":35} | tone {"contrast":21,LATER} | vignette {"laterAmount":7} | grain OFF {"laterAmount":3,"strength":10} | noiseReduction {"laterAmount":4,"luminance":10} | presence@2 | futureModule
after:  crop {"angle":1} | exposure {"ev":1.2} | tone {"contrast":21} | noiseReduction {"luminance":10} | grain OFF {"strength":10} | presence@2 | futureModule
```

The new tests, copied into the `develop` scratch copy
(`swift test --filter 'UnknownParameterTests|aLaterBuildsParameterSurvivesEveryEdit'`):
17 of the 18 tests failed (884 issues), and the app test with 6.

### S2: edits, resets, paste, preset, undo (app, `APP` stack)

All 22 steps kept every `later…` value and both unknown operations.

```
await grid; focus IMG_00001; loupe; await loupe; await render; print adjustments
adjust contrast 50; await render; expect adjust contrast 50
adjust exposure 1.2; await render
adjust vignette -20; await render
adjust grain 25; await render
adjust off light; await render
adjust on light; await render
adjust contrast 0; await render
adjust reset details; await render
adjust reset develop; await render
undo; await render
undo; await render
redo; await render
adjust crop turn right; await render
adjust auto tone; await render
grid; focus IMG_00002; copyadjust all; focus IMG_00001; pasteadjust; wait 1
undo; wait 1
redo; wait 1
focus IMG_00003; loupe; await loupe; await render; preset save QA1; focus IMG_00001; await loupe; await render; preset apply QA1; await render
adjust reset all; await render; print adjustments
undo; await render
redo; await render
```

Then quit, and a second launch (all kept; History had 21 entries):

```
await grid; focus IMG_00001; loupe; await loupe; await render; print adjustments; history open; history wait; history
history revert 20; await render; print adjustments
adjust contrast 61; await render; expect adjust contrast 61
undo; await render
adjust exposure -0.5; await render
```

### S3: every module, masks, spots, Duplicate, a later preset (app, `APP` stack)

All kept. `later.guspreset` holds `tone {"contrast":12,"laterAmount":99}`,
`rawDecode {"laterAmount":99}` and `grain` off `{"laterAmount":99}`: imported
and exported it keeps them; applied, the photo keeps its own 35.

```
await grid; focus IMG_00001; loupe; await loupe; await render
adjust warmth 20; await render
adjust curve rgb 0,0 0.5,0.6 1,1; await render
adjust mix red 10 20 0; adjust grade shadows 200 30; await render
adjust bw toggle; await render
adjust clarity 30; adjust vignette-size 60; adjust amount 80; await render
lens distortion on; await render; lens vignetting on; await render
adjust align redcyan 5; await render
adjust mask add radial; await render; adjust mask set exposure 0.4; await render
spot add 0.4 0.4; await render
duplicate; wait 2; print copies
adjust reset all; await render
preset import <dir>/later.guspreset; wait 1; preset export <dir>/later-export.guspreset Later; wait 1; preset apply Later; await render
```

(`spot add` did nothing with Edit Spots off, and the last two steps ran on the
copy, which Duplicate had focused.) Second launch, on the original with every
module edited:

```
await grid; focus IMG_00001; loupe; await loupe; await render; print adjustments
spots on; wait 1; spot add 0.3 0.3; await render; spots print
spots off; adjust reset all; await render
undo; await render
redo; await render
```

After Reset All: `crop {"laterAmount":8} | exposure {"laterAmount":35} | tone {LATER} | vignette {"laterAmount":7} | noiseReduction {"laterAmount":4} | grain OFF {"laterAmount":3} | presence@2 | futureModule`.
A snapshot of the loupe then shows the original picture.

### S4: `photocli develop` on the `CLI` stack

Each from the seeded stack; all exit 0, `changed` and `written` true, every
`later…` value and both unknown operations kept:
`--set tone.contrast=30`, `--set tone.shadows=10`, `--set exposure.ev=1`,
`--set vignette.amount=20`, `--reset exposure.ev`, `--reset tone.contrast`,
`--reset tone`, `--reset exposure`, `--reset grain`, `--reset all`,
`--reset all --set tone.contrast=30`, `--set grain.strength=25`.
`mask add --shape radial --set exposure=0.5`, `mask set --mask 0 --set
amount=60` and `mask remove --mask 0` kept them too.

### S5: grid batches

Versions 4 to 6, `APP` stack, three selected. All kept:

```
await grid; focus IMG_00003; loupe; await loupe; await render; preset save QA1; grid; await keyboard; focus IMG_00002; copyadjust all; focus IMG_00004; key shift+right; key shift+right; print selection
pasteadjust; wait 2
undo; wait 2
redo; wait 2
preset apply QA1; wait 2
undo; wait 2
redo; wait 2
contextmenu cell 3 Auto Tone; wait 4
contextmenu cell 3 Rotate Right; wait 2
contextmenu cell 3 Reset All Adjustments; wait 2
undo; wait 2
redo; wait 2; print messages
```

A batch that changes nothing for some (version 4 already matches the preset,
5 differs, 6 matches but is stored in another order with an unknown operation
first), run on both builds:

```
await grid; focus IMG_00003; loupe; await loupe; await render; preset save QA1; grid; await grid; await keyboard; wait 2; focus IMG_00004; wait 1; key shift+right; key shift+right; wait 1; print selection; expect selection 3
preset apply QA1; wait 2; print messages
preset apply QA1; wait 2; print messages
undo; wait 2
undo; wait 2
redo; wait 2
contextmenu cell 4 Reset All Adjustments; wait 2; print messages
contextmenu cell 4 Reset All Adjustments; wait 2; print messages
undo; wait 2
undo; wait 2
```

| Photo | Branch | `develop` |
|---|---|---|
| 4, already matches | not rewritten, no History entry | the same |
| 5, differs | written, one entry; Undo restores | the same |
| 6, matches in another order | not rewritten, no History entry | reordered, new hash, an entry |
| Second apply, second Reset All | no entries; an Undo step that changes nothing | the same |

No Activity message either way.

### S6: the picture

`photocli render --version N --out a.png` of a stack with every module present,
known values in most and `LATER` in each, against `--stack` with the same stack without
`LATER`, and `--original`:

| Master | Later stack = stripped | Differs from original |
|---|---|---|
| JPEG, known values | Yes, byte for byte | Yes |
| JPEG, only later parameters | Yes | No: it is the original |
| DNG, known values | Yes | Yes |
| DNG, only later parameters | Yes | No |

`develop`'s `photocli` renders the same bytes as the branch's, with and without
`LATER`.

### S7: stacks that are still refused

Versions 2 to 5: `schemaVersion` 3; truncated JSON; 33 masks; a mask with an
unknown key; each beside `tone {"contrast":20,"laterAmount":35}`.

`develop --set tone.contrast=50`, `--reset all` and `--reset tone` exit 1 with
`unreadableEditStack`. In the app:

```
await grid; focus IMG_00006; copyadjust all
grid; focus IMG_00002; loupe; wait 3; print adjustments; adjust contrast 50; adjust reset all; wait 1; await writes; print undo
(the same for IMG_00003, IMG_00004 and IMG_00005)
grid; await keyboard; focus IMG_00002; key shift+right; key shift+right; key shift+right; print selection; pasteadjust; wait 1; await writes; contextmenu cell 2 Reset All Adjustments; wait 2; await writes; print messages; print undo
```

The editor reports `unreadable(newerVersion(3))`, `damaged`, `exceedsLimits`
and `damaged`. Activity: "3 photos were left unchanged: their edits can't be
changed in this version." for Paste and for Reset. The four stored stacks and
hashes are unchanged, with no History entries.

### S8: videos

Seeded on videos, each with a `videoTrim` and a `videoAudio`: (a) `videoLook`
2, `exposure`, `tone`; (b) `videoLook` 1, the same, and an unknown `haze`;
(c) `videoLook` 1, the same, and `presence` 2; (d) this build's look with
`tone {"contrast":20,"laterAmount":35}`.

`photocli develop --version N --reset all`, with `--dry-run` (`changed` true,
`written` false) and without (both true), then again (both false):

| Stack | Branch leaves | `develop` leaves |
|---|---|---|
| a | `exposure`, `tone`, `videoLook` 2 | empty |
| b | `exposure`, `tone`, `videoLook`, `haze` | empty |
| c | `exposure`, `tone`, `videoLook`, `presence` 2 | empty |
| d | empty (`laterAmount` goes with the look) | empty |

The command prints the whole `editStack` it left, and no note that something
was kept. In the app, (d): `video seek 0.5; video in` keeps `laterAmount`,
`video removelook` drops it, `undo` restores it. (a) and (b): the video opens
as unreadable, look controls off, `video in` and `video removelook` write
nothing.

### S9: nothing changes

Version 1, each command with and without `--dry-run`, on three stacks: as this
build writes it; in another order with an unknown operation; with `LATER`.

| Command | Branch | `develop` |
|---|---|---|
| `--set tone.contrast=20` (already 20) | `changed`, `written` false; stack, hash, History untouched | true; rewritten (new hash and entry on the last two stacks) |
| `--reset grain` (not set) | the same as above | true |
| `--reset tone.shadows` (not set) | the same | true |
| `--reset tone --set tone.contrast=20` | the same | true |
| `--set tone.contrast=30` | true; one entry (`--dry-run`: `changed` true, nothing stored) | the same |

`--set colorAlignment.red=1` a second time still reports `written` true
(`code-review.md` C6, dropped).

### S10: an ordinary library, both builds

No unknown parameters; version 2 `exposure -0.3, tone 5, sharpen 50`, version 3
`exposure 0.25, tone 33, grain 44`, version 5 `exposure 1, vignette -10`.
Identical on both builds after every step.

```
await grid; focus IMG_00001; loupe; await loupe; await render
adjust contrast 20; await render
adjust exposure 0.5; await render
adjust grain 30; await render
adjust off light; await render
adjust on light; await render
adjust reset develop; await render
undo; await render
adjust crop turn right; await render
grid; focus IMG_00002; copyadjust all; focus IMG_00001; pasteadjust; wait 1
undo; wait 1
redo; wait 1
focus IMG_00003; loupe; await loupe; await render; preset save QA1; focus IMG_00001; await loupe; await render; preset apply QA1; await render
preset apply QA1; await render
adjust reset all; await render
undo; await render
redo; await render
grid; await grid; await keyboard; wait 2; focus IMG_00002; copyadjust all; focus IMG_00004; wait 1; key shift+right; key shift+right; wait 1; expect selection 3; pasteadjust; wait 2
contextmenu cell 4 Auto Tone; wait 4
contextmenu cell 4 Reset All Adjustments; wait 2
undo; wait 2
```

### Safety

Every launch carried `--library-root`. No instance I started is still running,
and nothing under the owner's library folder is newer than the start of the
run. The worktree holds no change but this file.

## Not checked

- A real later build. Its stacks are simulated; nobody can check this yet.
- The stale preview between two builds (`status.md` Q2).
- A real camera raw (synthetic DNG only).
- Menu-bar items and a slider dragged by mouse: the launches were not
  activated, so the context menu and the script's commands stood in.
- The Xcode 26.3 and Intel builds (`status.md` records the first; the pre-push
  hook runs both).

## For a person

Nothing needs eyes to pass: no interface changed. P1 is optional, to see item 1
above before judging it.

**P1. What Reset All shows and leaves.** In the branch's worktree:

```
Scripts/build-app.sh
D=$(mktemp -d)
swift run -c release photobench generate --output $D/photos --jpeg 2 --dng 0 --heic 0 --jpeg-size 1200x800
swift run -c release photobench import --library-root $D/library --source $D/photos --imageio
sqlite3 $D/library/Library/catalog.sqlite "UPDATE version SET editStack='{\"operations\":[{\"id\":\"11111111-1111-1111-1111-111111111111\",\"isEnabled\":true,\"kind\":\"exposure\",\"kindVersion\":1,\"parameters\":{\"ev\":0.5,\"laterAmount\":35}},{\"id\":\"22222222-2222-2222-2222-222222222222\",\"isEnabled\":true,\"kind\":\"tone\",\"kindVersion\":1,\"parameters\":{\"contrast\":40,\"laterAmount\":35}}],\"schemaVersion\":1}', editStackHash='51cd589bb4c726577ab54be447a48e441c491950a6aef40d99a6d1f5319174c9' WHERE id=1"
build/Gus.app/Contents/MacOS/Gus --library-root $D/library
```

Open the first photo and the Adjust tab: Exposure 0.5 and Contrast 40. Choose
Reset All Adjustments from the menu at the top of the tab: the photo looks
original and nothing says anything is left. Quit, then:

```
sqlite3 $D/library/Library/catalog.sqlite "select editStack from version where id=1"
```

Both `laterAmount` values are still there; a later build would apply them.

## Not filed

- Photos whose stack can't be read show a blank grid tile and loupe: identical
  on `develop` (snapshots compared), and reachable only with a damaged or
  newer-format stack.
- A batch that changes nothing still registers an Undo step: as on `develop`.
- `develop` setting Color Alignment to what it is reports `written` true:
  `code-review.md` C6, dropped by the main session.
- No new follow-up issue. The two in `status.md` (stale previews; saving a
  newer build's preset) are still the owner's to pick.

## Follow-up

None yet.

## Owner sign-off (2026-12-22)

The owner signed off on #396 at `7183fccd` (QA's pass; no hand check was required, and the optional P1 was not reported
as run).

Accepted with the sign-off: Reset All keeps a newer build's setting, with nothing on screen saying so; Remove Look on a
video drops a newer build's look parameters; an edit that changes nothing leaves the stored stack alone (`photocli
develop` then reports `changed` and `written` false).

The two proposed follow-up issues (a newer build's preset saved in an older one; previews an older build made) were put
to the owner twice and not picked. Neither is filed.

Two exceptions to "an edit that changes nothing leaves the stored stack alone", both as on `develop` and recorded in
`docs/SCOPE.md`: `photocli develop` setting a Color Alignment parameter to its present value (C6, dropped as a nit) and
`photocli mask set` to the same value can still report `written` true.
