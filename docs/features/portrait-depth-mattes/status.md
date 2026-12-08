Issue: #332 · Complexity: Hard

# Camera mattes as masks: implementation status

Feature, branch `feature/portrait-depth-mattes`, cut from `develop` at
`0c2a2a7` (plus the two design commits). The PRD is the issue body
(`gh issue view 332`, approved 2026-12-03, revised 2026-12-07). Design:
[`design.md`](design.md) (revised 2026-12-07).

**State: Done** (2026-12-07). Every acceptance criterion is built and has a
test or a scripted check; the checks only a person can make are listed under
Manual checks. The designer's rulings on DQ-2 and DQ-3 (design §13.1,
2026-12-07) are built; no question is open.

## Commits

| Commit | What |
|---|---|
| `c9c6485` | PhotoCore: `MaskShape.cameraMatte`, `CameraMatteKind`, the reader (`CameraMattes`), `CameraMatteStore`, rendering through `MaskRenderer`, `photocli mask add/list`, PhotoFixtures' `CameraMatteImages`, the three test suites. This commit alone does not build `PhotoApp` (its `MasksSection` switch is not exhaustive until the next commit); the branch builds at every later commit. |
| `8ba53d4` | PhotoApp: the From the Camera group in the Detect pull-down and Adjust ▸ New Mask, captions, the Activity warning, the debug-script commands; the String Catalog; the user guide. |
| `16ae7bc` | `photobench mattes` (synthetic Portrait photos for scripted checks) and `CameraMatteSampleTests` (real files, env-gated). |
| `4cd5670` | `status.md`; the AC5 assertion in `CameraMatteCommandTests` (stack unchanged with the master offline). |
| (this commit) | Rulings DQ-2 and DQ-3: `CameraMattes.emptyLevel = 31`; `ActivityTitle.cameraData(_:)` and the reworded detail; String Catalog; user guide sentence; `CameraMatteTests.emptyThreshold`, `CameraMatteSampleTests.emptyThreshold`. |

## Owner rulings recorded here (2026-12-07)

- **Render hash (PRD open question).** The PRD's default stands: no stored
  copy of the matte. Confirmed in the code: the stored component is
  `{"shape":"cameraSkin"}` and nothing else (`CameraMatteCommandTests.addAndList`
  checks the stored JSON and that no `maskRaster` row was written); the
  preview cache key is `PreviewCacheKey(contentHash:editStackHash:tier:)` plus
  the pipeline version, and the mattes are bytes inside the master, so a
  master whose mattes change has a different content hash and new previews.
  The in-memory `CameraMatteStore` is keyed by path, size and modification
  date, so a file replaced in place is read again
  (`CameraMatteTests.store`).
- **JPEG.** Checked with a synthetic JPEG with mattes written by ImageIO
  (`CGImageDestinationAddAuxiliaryDataInfo`) on macOS 27.2: it reads through
  the same `CGImageSourceCopyAuxiliaryDataInfoAtIndex` path as HEIC, with no
  extra work, so JPEG is kept (R1 as written). Tests: `CameraMatteTests.readsEachMatte`
  (HEIC and JPEG), and `photobench mattes` writes `portrait-jpeg.jpg`, which the
  app offers all kinds for. No real iPhone JPEG with mattes exists to check.
- **Pixel Portrait JPEGs (coordinator, 2026-12-07).** Google's Dynamic Depth
  files (`PXL_*.PORTRAIT.jpg`: a depth and a confidence map in an XMP
  container, no mattes) are a negative case: ImageIO's auxiliary-data API
  finds nothing, so they offer no camera kinds and a camera mask on them
  renders as no mask. Checked on the two owner samples by
  `CameraMatteSampleTests.noCameraData`. No Pixel or depth support is in scope.

## Baseline (develop at `0c2a2a7`, before any change)

- `swift build`: clean.
- `swift test`: 1,788 tests in 240 suites passed (114 s).

## Latest results

- `swift build`: clean, no new warnings.
- `swift test` (full): see the last line of this section.
- CI toolchain: `DEVELOPER_DIR=/Applications/Xcode_26.3.app/Contents/Developer swift build --build-tests --scratch-path .build-xcode26.3`
  (`/Applications/Xcode_26.3.app` is a symlink to `/Applications/Xcode-26.3.0.app`): see below.
- Real samples (owner's folder, read only, never copied):
  `CAMERA_MATTE_SAMPLES=<10 iPhone Portrait HEICs> CAMERA_MATTE_NONE=<6 iPhone HEICs without Portrait, 2 Pixel Portrait JPEGs> swift test --filter CameraMatteSampleTests`:
  2 tests passed; each file's SHA-256 is the same before and after. Without the
  variables both tests are skipped.
- No pipeline-version bump, no golden changed, no migration (none needed:
  existing stacks render byte-identically, `CameraMatteRenderingTests.existingStacksUnchanged`).

Results after the DQ-2 and DQ-3 rulings (2026-12-07, the rulings commit):

- `swift build`: clean, no warnings.
- `swift test` (full): **1,813 tests in 244 suites passed** (117.9 s),
  exit 0; goldens unchanged.
- CI toolchain: `DEVELOPER_DIR=/Applications/Xcode_26.3.app/Contents/Developer swift build --build-tests --scratch-path .build-xcode26.3`:
  **Build complete, exit 0** (16.8 s, incremental), no warnings in the
  rebuilt files.
- Real samples: `CAMERA_MATTE_SAMPLES=<IMG_0613 … IMG_0627, the 10 Portrait HEICs> CAMERA_MATTE_NONE=<IMG_0593 … IMG_0605, the 6 HEICs without Portrait, and the 2 PXL Portrait JPEGs> swift test --filter "CameraMatte|LocalizationTests|DetectionMaskModelTests"`:
  39 tests in 6 suites passed; the three real-file tests ran (not skipped),
  10 of the owner's samples checked by name, each file unchanged.

Earlier results at `16ae7bc` plus the `4cd5670` test change (2026-12-07):

- `swift test` (full, at `16ae7bc`): **1,811 tests in 244 suites passed**
  (116 s), exit 0; the env-gated suites (this branch's
  `CameraMatteSampleTests` among them) skipped as usual. Goldens unchanged.
  The AC5 assertion added afterwards: `swift test --filter CameraMatteCommandTests`,
  4 tests passed.
- CI toolchain: `DEVELOPER_DIR=/Applications/Xcode_26.3.app/Contents/Developer swift build --build-tests --scratch-path .build-xcode26.3`:
  **Build complete, exit 0** (63.8 s). Its only warnings are in
  `SmartAlbumTests.swift` and `VirtualCopiesTests.swift`, unchanged files
  (pre-existing); none in this branch's code.
- **User guide against the Help Book build.** The Help Book tool
  (`help-book`) reached `develop` after this branch was cut, so this branch's
  bundle has no book. A trial merge of this branch into `develop` (throwaway
  worktree, nothing committed) conflicts in `docs/USER_GUIDE.md` only:
  `develop` restructured the guide into chapters and topics. With this
  branch's two paragraphs placed in `develop`'s guide (the camera paragraph
  at the end of the "Masks from the photo" topic, the `photocli` one after
  the `mask add --shape subject` paragraph in Scripting, which is
  `not-in-book`), `develop`'s `help-book` builds the library book (53
  topics) and the paragraph appears on the "Masks from the photo" page. That
  is how the conflict should be resolved at the Ship merge.

## Acceptance criteria

| AC | State | Test or check |
|---|---|---|
| AC1 (R1) reader: each matte from HEIC/JPEG; none without, no failure; master unchanged | Done | `CameraMatteTests.readsEachMatte` (HEIC and JPEG, orientation 6, master bytes, hash and mtime unchanged), `.noMattes` (plain JPEG, gain-map HEIC, some kinds only, a `.dng` name, a missing file), `.empty`, `.emptyThreshold` (DQ-2), `.damaged`; real files: `CameraMatteSampleTests` (`.emptyThreshold` for DQ-2) |
| AC2 (R2) Skin offered; adding makes a mask that edits only there | Done | Script: `print masks` on `portrait-all` offers all five in order; `adjust mask camera skin` adds mask "Skin" (+0.3 EV), undo "Add Skin Mask"; `menupick` on the Detect pull-down adds "Hair" on `portrait-some`, and finds no Teeth or Glasses there. Rendering: `CameraMatteRenderingTests.turnedQuarterMatte`, `.combines` |
| AC3 (R3) no data: nothing offered, renders identical, goldens unchanged | Done | `CameraMatteRenderingTests.idleComponentsRenderAsWithout` (empty, absent, raw, unreadable × operations × invert: byte-equal), `.existingStacksUnchanged`; goldens untouched; script: `plain.jpg` and `pair.dng` offer `[]`, the pull-down's tooltip on `plain.jpg` is the shipped one |
| AC4 (R4) quarter-size turned matte = same shape on the oriented photo; follows crop and straighten | Done | `CameraMatteRenderingTests.turnedQuarterMatte` (orientations 6, 8, 3, 1), `.followsCropAndStraighten`, `.followsDistortion`; `CameraMatteTests.orientation` (1…8 against `CIImage.oriented`); script snapshot of `portrait-turned.heic`'s overlay sits on the upright figure |
| AC5 (R5) no table or migration; stored mask is the kind; master offline: unavailable, stack not rewritten | Done | `CameraMatteCommandTests.addAndList` (stored JSON is the kind, no raster row, offline states `unreadable`, add refused `fileNotFound`, stack unchanged); no migration in the diff. In the app, the offline master shows the existing "Original Offline" pane (design RI-2) |
| AC6 (R6) loupe, export, `photocli render` agree | Done | `CameraMatteRenderingTests.loupeExportAndCommandLineAgree` (generator, `LiveRenderSession`, `photocli render --stack --out`) |
| AC7 (R7) refined edge = CPU guided-filter reference | Done | `CameraMatteRenderingTests.refinedMatchesReference` (`GuidedFilterReference`, the AI masks' tolerance) |
| AC8 (R8) `mask list` shows the kind; `mask add --shape <camera kind>` works or errors clearly | Done | `CameraMatteCommandTests.addAndList`, `.refusals` (error names what the photo has; `--params` refused), `.described` |
| AC9 (R9) pair: the JPEG's matte mask is not on the RAW | Done | `CameraMatteCommandTests.pairKeepsItsOwn`; script: `pair.dng` offers nothing, `pair.heic` offers Portrait Subject and Skin |

Edit-stack format (R5, "older builds refuse cleanly"): a camera component is a
new `shape` name; an older build's strict reader refuses an unknown shape,
so it treats the stack as unreadable and turns editing off without writing
over it, as for the AI masks (`kindVersion` stays 1, as there).
`CameraMatteTests.strictReading` checks this build refuses an unknown
`cameraSky` and extra keys on a camera component.

## Decisions made while building (within the design)

- **Where the matte meets the geometry.** A matte is stretched over the
  decoded (oriented) frame, then goes through the same Lens ▸ Distortion warp
  as the photo (`AdjustmentRenderer.lensGeometry`, shared with the gain map's
  path), then the crop, then the guided filter, as the AI detections do.
  Without the warp a mask drifted off its subject with distortion on
  (`followsDistortion` fails without it; checked).
- **Raws never offer mattes.** `RenderContext.cameraMattes` is set only by the
  ImageIO and HDR non-raw decodes; a raw's is nil.
- **One shared store.** `CameraMatteStore.shared` (64 MB LRU, keyed by path,
  size, modification date and kind; failures are never kept, so "Open the
  photo again to try once more" is true). The loupe's survey runs off the main
  actor and never delays the editor's ready state.
- **Emptiness read cost** (design §5): reading a matte and finding whether any
  level is set took about 60 ms for the first matte of one of the owner's
  iPhone Portrait HEICs (ImageIO opening the file) and about 1.5 ms for each
  after, about 70 ms for the five, off the main actor (one timing run, not a
  benchmark). Kept; the fallback was not needed.
- **`mask list` reads the master** for the camera states, as the app does.
- **The debug override** (`adjust mask camerastate`) changes captions, menus
  and tooltips only; renders always use the file's real data.
- **The Activity warning** for unreadable data is posted once per visit to
  the photo, titled `Camera Data “Skin”` (ruling DQ-3, below).
- **Symbols** (design §5, verified in the SDK's CoreGlyphs availability list):
  `person.crop.rectangle`, `face.smiling`, `comb`, `mouth`, `eyeglasses`, all
  available from macOS 11 or earlier; no fallback needed.
- **Inspector width** (design §12.6): `print inspectorwidth` with three camera
  masks open reports `visible 283 controls 8...275 … fits`.
- **Test changed:** `DetectionMaskModelTests` read the AI kinds as the last
  three of `MaskShape.names`; the camera kinds now follow them, so it reads
  them by position after the five drawn shapes. The rule it checks is
  unchanged.

## Debug-script checks run (bundle copy, scratch library)

Bundle copy with bundle identifier `me.sesser.gus.debugtest.mattes`, library
from `swift run -c release photobench mattes --output <photos>` then
`photobench import --library-root <library> --source <photos>`; every launch
`--library-root <library> --debug-script …`. No activated (`open -W -n`) launch.

| Check | Result |
|---|---|
| `print masks` on `portrait-all` | offered `cameraPortrait, cameraSkin, cameraHair, cameraTeeth, cameraGlasses`; Teeth `empty`, others `found` |
| `adjust mask camera skin`, `cameracomponent teeth subtract`, `cameracomponent glasses intersect`, `camera portrait` | masks "Skin" (3 components) and "Portrait Subject"; undo "Add Skin Mask", "Add Portrait Subject Mask"; captions "From the camera." and "The camera found no teeth in this photo. It selects nothing." |
| `camerastate` overrides | unreadable: "The camera data in this photo could not be read. It selects nothing. Open the photo again to try once more."; absent: "This photo no longer has the camera data this mask uses. It selects nothing."; loading: no caption; each kind leaves the offered list as the design says |
| `portrait-jpeg`, `portrait-turned`, `portrait-some`, `pair.heic` | all five; all five; Skin and Hair; Portrait Subject and Skin |
| `plain`, `pair.dng` | nothing offered; pull-down tooltip "New mask from the photo: Subject, People or Background" (unchanged) |
| `buttons` with data | pull-downs' tooltips "New mask from the photo or from the camera's data" and "Add to this mask from the photo or from the camera's data" |
| `menupick` / `menuhover` on the Detect pull-down | "From the Camera" header, "Subject", "Skin", "Hair" found; "Teeth" and "Glasses" not on `portrait-some`; picking Hair adds a Hair mask |
| `print inspectorwidth` | `fits` |
| Snapshot of `portrait-turned` with the Portrait Subject overlay | overlay on the upright figure (hair, face, glasses, body), background clear |
| `menuitems From the Camera` / `menuitems Skin` (menu bar) | **Not checkable here**: with no key window the menu context is nil, so the camera items are not in Adjust ▸ New Mask (the AI items show, disabled). Needs an activated launch, which needs the owner's OK; left as manual check M1 |

## Manual checks (for the reviewers and the owner)

- **M1** Adjust ▸ New Mask on a real iPhone Portrait photo: the "From the
  Camera" header renders as a section header in the menu bar (design §8; if
  it does not, the fallback is a "From the Camera ▸" submenu in the menu bar
  only), order, each kind adds a mask that edits. The Detect pull-down too.
- **M2** The same on a camera JPEG and a raw: no group, tooltips as before.
- **M3** Each caption's wording and wrapping at the narrowest inspector,
  forced with `adjust mask camerastate`.
- **M4** The overlay flash on a real Portrait photo; Skin and Hair edges at
  full size.
- **M5** Skin, Hair and Portrait Subject combined with Intersect and Subtract.
- **M6** The volume going away with the photo open (the "Original Offline"
  pane; no stack rewrite).
- **M7** The Activity warning for unreadable camera data: title
  `Camera Data “<kind>”`, then "Couldn't read the camera data in <file>." and
  the reason (DQ-3); only a damaged real file produces it, the override does
  not.

## Design questions (closed)

Both ruled by the designer on 2026-12-07 (design §13.1 and its Revisions
entry) and built in the rulings commit.

- **DQ-2: the Empty threshold. Ruled: a peak threshold at 31.** A matte is
  Empty when its highest level is 31 or less of 255, Found at 32 or more, for
  all five kinds: `CameraMattes.emptyLevel = 31` (was 0). Row padding is not
  read as levels. As the designer noted, this changes the render as well as
  the caption: an Empty lookup carries no pixels and the renderer skips the
  component (design §6), so Invert, Intersect and Subtract of a near-empty
  matte now leave the mask as it was. A Found matte still renders all its
  levels, faint ones included; only its peak decides the state.
  - **No pipeline-version bump; the reasoning holds.** `PreviewCacheKey`'s
    pipeline version guards cached previews of stacks that exist. The
    camera shapes are new on this branch (nothing on `develop` or in any
    shipped build writes `cameraPortrait` … `cameraGlasses`), so no stored
    stack can name a camera kind, and every stack that can exist renders
    exactly as before (`CameraMatteRenderingTests.existingStacksUnchanged`,
    goldens untouched). The only previews this could leave stale are ones
    made by this branch's own pre-ruling builds on scratch libraries.
  - **The owner's samples, measured.** The ruling quotes noise peaks of 7 to
    17 and a weakest real matte of 75. Measured again from the bytes (row
    padding left out) on all ten Portrait samples, Teeth and Glasses peak at
    3, 7, 9, 10, 11, 17 and 25 where nothing is there, and the two weakest
    real ones are IMG_0624's teeth at **70** (a slight smile, teeth
    showing) and IMG_0615's glasses at 75. IMG_0626's Teeth at 25 is a faint
    line along closed lips (looked at, brightened 8×): noise, so Empty is
    right. 31 still separates the groups (anything from 26 to 69 would), but
    the margin above the highest noise is 6 levels, not the "about twice"
    the ruling gives. Not a new question: the ruling's own limit ("move the
    constant, not the rule") covers a device with noise at 32 or more.
  - Tests: `CameraMatteTests.emptyThreshold` (for each kind: peak 0 and 31
    Empty, 32 and 255 Found, a single peak pixel among faint ones and a flat
    matte; 255 in row padding ignored; a Found matte keeps its faint levels).
    It reads ImageIO's bytes directly, since both containers store mattes
    lossily and a file could not pin 31 against 32.
    `CameraMatteSampleTests.emptyThreshold` (env-gated) checks every matte
    of every sample against its independently measured peak, and the
    owner's ten files by name: Teeth Empty on IMG_0617, 0621, 0626; Glasses
    Empty on IMG_0613, 0614, 0617, 0618; IMG_0615's glasses (75) and
    IMG_0624's teeth (70) Found.
- **DQ-3: the Activity warning. Ruled.** The row title is
  `ActivityTitle.cameraData(kind)`, "Camera Data “%@”" with the kind's
  title, in place of the bare `kind.title` in
  `reportUnreadableCameraMattes`. First line unchanged ("Couldn't read the
  camera data in %@."). Second line: "The original could not be opened."
  (also the default), "The camera data is in a format this version can't
  read." (reworded; the old key "…in a form this app can't read." is
  removed from the String Catalog), "The camera data is damaged.". The
  title is not covered by an automated test (the row needs a damaged real
  file; `LocalizationTests` checks the catalog entries); it stays manual
  check M7.

## README

- `photobench` has a new command, `mattes --output DIR [--size WxH]`, which
  writes synthetic Portrait photos with camera mattes for scripted checks.
- Proposed `CLAUDE.md` command (the owner's file, not edited):
  `CAMERA_MATTE_SAMPLES=a.heic:b.heic CAMERA_MATTE_NONE=c.heic:d.jpg swift test --filter CameraMatteSampleTests`.
