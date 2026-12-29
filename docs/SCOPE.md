# Scope

What the app does today, feature by feature, with each feature's known limits,
rulings and open checks, and what it does not do yet. Owned by the
product-manager agent and updated at Ship (see `docs/WORKFLOW.md`). This was
the "Scope so far" and "Not yet" sections of `CLAUDE.md` until 2026-11-30; it
moved here so new sessions don't load it. Read the entry for the area you are
working in before changing it.

## Scope so far

Phase 1: importer, grid, loupe, culling (rating, flag, label), sidebar filters,
tests, profiling.

Phase 2: file names and type badges in the grid, RAW+JPEG pairs, keywords
(entry with autocomplete, inspector, sidebar, on-device suggestions), undo,
more metadata columns, albums, smart albums and the Dates tree, XMP sidecars
with review of outside changes, copying imports from cards and folders, videos
(catalogued and played).

Phase 3, first pass: global adjustments in the loupe's Adjust tab (a profile
group, removed later by #219; white balance, exposure with Auto, tone, presence, tone curve with histogram,
sharpening, noise reduction, color grading), an Effects heading (LUT
collections with a browser window, import and management; vignette; grain),
per-group on/off check boxes, before/after, copy/paste and presets.
Presets, second pass: a Color Mixer (hue, saturation and luminance of eight
hue bands), preset collections, presets that apply only some groups,
preset files with their LUTs embedded (`PresetFile`: xz-compressed
JSON; the extension is a brand value, declared in Info.plist so the Finder
opens them in the app, which imports them), and
import of Lightroom `.lrtemplate`, `.xmp` and `.dng` presets
(`Sources/PhotoCore/Presets/`: `CameraRawSettings` reads them,
`CameraRawMapping` converts and reports what has no equivalent).
Folders dragged from Finder onto the library window import in place, one
project per folder, queued behind each other (`FolderImportQueue`).

LUT wording (`docs/features/lut-labels/`, issue #432, branch
`feature/lut-labels`). Everything a person reads says LUT or LUTs: the app,
`photocli` and debug-script messages, and the user guide, which spells out
"look-up table" once, in its LUTs topic, so a Help search for it still finds
that topic. Type names, the stored `lookTable` key and catalog table names,
rendering and stored data are unchanged. In the Adjust tab's Effects section the
LUT group has no heading: its on/off check box ends the LUT menu's row, hidden
while no LUT is chosen, and Browse… always sits under the menu. Known limit
(owner's ruling 2026-12-23): History entries saved before the change still read
"Look-Up Table". Shipped; the owner signed off 2026-12-23 at `6112756a` and
named no check as left open (`docs/features/lut-labels/qa.md`).

Preset files and preset saves (#401, `docs/features/audit-smaller-integrity/`).
A preset file may hold 1 GiB decompressed; a larger one is listed as "too
large", and export has the same limit. Values out of range are clamped when a
preset file is read (`Edits/ParameterRanges.swift`). Edit stacks and presets
already in the catalog are not range-checked (owner's ruling 2026-12-22). The
preset manager's changes are saved in order with the window's other writes; a
failed one is said in Activity and the list shows what is saved. A group turned
on is listed once it is saved. Known limit: reading the largest allowed file can
take about 2 GB of memory.

A newer build's edits (`docs/features/adjustment-unknown-keys/`, issue #396,
branch `bug/adjustment-unknown-keys`; owner's ruling 2026-12-22). An older build
keeps what it doesn't understand in a photo's edit stack and renders without it:
whole operations (an unknown kind or a newer `kindVersion`) and, since #396,
parameters it has no name for inside an adjustment it does know
(`Adjustments.unknownParameters`, kept per kind;
`UnknownParameterRuleTests` enforces it). The editor, batch edits, presets
applied to a photo and `photocli` write them back. They belong to the photo they
are on: resets, undo, History, Duplicate and turning a group off or on keep
them, and paste and presets neither remove them nor copy them to another photo.
A preset saved from a photo leaves them out; a stored preset renamed, moved,
exported or imported keeps its own for the groups it carries. A change that
changes nothing, one that would only reorder the stored operations included,
leaves the stored stack, its ids and its render hash alone (a grid batch adds no
History entry for such a photo), and `photocli develop` then reports `changed`
and `written` false. On a video, `photocli develop --reset all` keeps the look
and all its adjustments whole when the stack holds an operation this build
doesn't know other than a trim or sound (a trim or sound it doesn't know is kept
too), and the video stays uneditable here. No migration, no pipeline version
bump, no golden changed. Known limits, accepted at sign-off or left as built:
- Reset All keeps a newer build's setting, and nothing on screen says so; the
  newer build still applies it.
- A look goes whole: Remove Look, replacing a look and `--reset all` on this
  build's own look drop a newer build's parameters inside it.
- Saving a newer build's preset in an older build (renaming it, for one) drops
  its newer groups and adjustments (not filed; the owner did not pick it).
- If both builds share a preview cache, a preview the older build made can hide
  a newer setting until the photo is edited or the cache is deleted (not filed,
  likewise).
- A new value of an existing parameter is read as its default and dropped by a
  save; it needs a new `kindVersion`.
- Builds from before #396 still strip unknown parameters.
- `photocli develop` setting a Color Alignment parameter, and `mask set`, can
  still report `written` true when nothing changed.

The owner signed off 2026-12-22 (no hand check required;
`docs/features/adjustment-unknown-keys/qa.md`). Not verified: a real later
build (its stacks were simulated).

Phase 4, first pass: export (File ▸ Export…, ⇧⌘E) of the selection to a
folder as JPEG or 8/16-bit TIFF in sRGB, Display P3, Adobe RGB or ProPhoto
RGB; templated names; full size, fit, long or short edge or percentage with
output sharpening and PPI; four metadata levels; a PNG watermark placed by
anchor; export presets (`exportPreset` table); background export with
progress.

Crop, rotate and straighten: a `crop` operation (`Edits/Crop.swift`) applied
first: quarter turns, straightening about the center, then a unit rectangle
of the turned frame. Without it a photo keeps its decoder's frame, which for
some raws is the camera's aspect crop; with it raws decode the whole sensor
(`CameraFrame` undoes the Olympus/OM System `AspectFrame` or the Panasonic
RW2 crop tags in an in-memory copy).
`CropGeometry` keeps the rectangle on the straightened image. Editing is a
session in `AdjustmentEditor` shown by `CropOverlayView` over the loupe and
saved on Done. Rotate outside a session commits at once (`Crop.turned`: a
raw without a crop takes its camera frame as the rectangle, since any crop
decodes the whole sensor). Crop is not an `Adjustments.Group`: presets never
carry it. Grid batch commands (paste, presets, Auto Tone, Reset All,
Rotate) go through `BatchEdit` (videos, offline masters when read) and
`changeAdjustments`, one undo step.

**Auto Tone** (#344, shipped 2026-12-04; `docs/features/auto-tone/`; was Auto
Exposure, which set Exposure alone from the average brightness). One press sets
Exposure, Highlights, Shadows, Whites and Blacks as ordinary slider values (no
new operation, no pipeline version change); it never touches Contrast or
anything outside the Light group, and may overwrite those five values set by
hand (undo restores them). It is the wand button in the Adjust tab's Light group
(tooltip and accessibility label "Auto Tone") and Adjust > Auto Tone, the
toolbar item and the grid's context menu item, which measure each selected
photo on its own with one undo step "Auto Tone" for the selection. The scene is
measured on the 256 px copy with the five Light values ignored (so a second
press gives the same values). Luminance sets the key: near-black pixels do not
count, and the key moves half way to mid grey, so a dark scene stays dark.
Highlight protection uses the brightest of R, G, B per pixel (0.98 or more is
near white) and ignores pixels already clipped. Shadows lifts the 10th-percentile
tone half way to two stops under mid grey, and is 0 when the lift is 0.05 stops
or less. Blacks is only ever 0 or below, and 0 where it would move the median
tone by under 0.05 EV (high-key photos). Before returning, the values are
checked with a real render of the 256 px copy through the photo's whole stack
(masks, Saturation, Vibrance, LUTs and the rest): Exposure,
Highlights and Whites are pulled back until nothing is newly clipped (0.5
percentage points tolerance). Known limits:
- The check is made on the 256 px copy, so tiny specular highlights may still
  clip at full resolution (ruling 15).
- "Before Auto" is the photo with the five Light values at 0: a sky the person
  pulled under white by hand with a negative Exposure counts as already clipped
  and may be blown again (ruling 16).
- A nearly black or nearly blown photo, and one where even the strongest
  pull-back still clips, is left unchanged with no undo step (R14, ruling 17);
  in the grid it does not join the selection's undo step.
- A slider drag stores Exposure as `n × 0.05` (2.3000000000000003), a slightly
  different value from what Auto or typing stores, so the render hashes differ
  (#347).
- Auto's model still treats Exposure as a 1:1 gain, but on a raw the system
  decoder reads a negative Exposure is applied by the decoder and darkens about
  1.4 stops per -1 EV (#346, shipped 2026-12-06), so its values may differ from
  what the check expects (#355). Each back-off candidate with a different
  negative Exposure is one more decode on such a raw, and a negative Highlights
  still costs the extended decode; the rule that such a raw's highlights render
  brighter just below 0 than at 0 now holds for Highlights only (#354).
- The debug script's `click` on a photo-changing button crashes (#345; use
  `adjust auto tone`).
- Auto White Balance is a separate measurement, unchanged.

Info tab metadata: title, description, alt text, extended description,
copyright, usage terms and the creator's contact details (IPTC Core and
Extension, `Catalog/Descriptions.swift`), edited for the whole selection as
one undo step each, kept on `image`, synced to sidecars and written on export.
Reading a file again only fills empty descriptive fields; the library's win.

Files that can't be read (`docs/features/audit-smaller-integrity/`, issue #401,
bug fix, branch `bug/audit-smaller-integrity`).
- A sidecar that exists but can't be read or parsed is never replaced; the
  failed write is said in Activity and stays queued.
- A failed batch of the metadata refresh is read again file by file. A file
  that can't be opened, that answers with nothing where the catalog has values,
  or whose volume went away keeps its values and is tried again at the next
  launch or volume change. A file deleted from a mounted volume is done with.
- ExifTool dying no longer takes the app down. When the reader fails even for a
  file that doesn't exist, the refresh run ends and marks nothing more.
- A folder that can't be read is counted as a failure by a folder import and
  named in its Activity row. The import window (both apps) names it in an alert
  and an Activity warning when the source is scanned, up to 10 paths. A source
  that can't be read at all is an error, not an empty source.

Known limits:
- A partly empty metadata answer still replaces the stored location, camera
  serial, 35 mm focal length, flash, exposure and flash compensation, white
  balance, exposure program and metering mode: it can't be told from a
  deliberate edit outside the app.
- A file that never opens, or is damaged where the catalog has values, is tried
  for good, and only the log says so.
- Values an earlier version emptied for such a file are not brought back.
- A file ExifTool dies on still costs a folder import or a card scan the whole
  run, and an Immich import that photo's metadata (#426, open).
- An unreadable folder is named, but the import can still be started and the
  card ejected.

Shipped; the owner signed off 2026-12-23 at `ba018028` after the hand checks P1
to P4 and being given P5 to P7, with no result recorded per check
(`docs/features/audit-smaller-integrity/qa.md`). Not tried: a real Immich
server, and a network volume or cloud-only file.

Phase 5: golden-image tests and CPU references for the renderer, `photocli`
over a command registry (render, adjustments, query, develop, rate, flag,
label, export), the library lock (since reworked, see "Library lock and
catalog opening"), and a spike on runtime-compiled GPU kernels.

Phase 6: local adjustments with masks (linear and radial gradients, brush,
luminance and color ranges; add, subtract, intersect, invert; Amount; local
exposure, tone, white balance, presence and sharpening). Masks live in one
`localAdjustments` operation as objects (`EditParameter.object`, schema 2
for stacks that hold one), in the mask frame (the oriented decode before
crop), read strictly and never written over when unreadable. Presets and
paste leave them out. See `docs/archive/PHASE6_PLAN.md`.

UI redesign (`docs/UI_REDESIGN.md`, steps 1–15): built with the macOS 26
SDK, VoiceOver for the grids and loupe, a menu bar on focused values,
context menus, a customizable toolbar in place of the bottom bars, the loupe
caption, system sidebar and inspector, a dynamic palette with Increase
Contrast variants and dark only in the library window, Export, LUTs
and presets as sheets, the Import window on a toolbar, an options
inspector and the shared grid, token template fields, and review mode (F).

Loupe film strip (`docs/UI_REDESIGN.md` §11, issue #25, PR #27): the
source's photos in a strip between the loupe and its caption, the focused
photo centered, resized in steps by a drag handle, View ▸ Show / Hide Film
Strip (⌥⌘B), never shown in review (`Loupe/FilmStrip*.swift`,
`FilmStripGeometry`).

UI reconciliation (`docs/features/ui-redesign/`, design.md §6 E1–E28, PR
#34): each source's own empty state, Adjust tab states as content-unavailable
views, Export enabled only when the targets include a photo, export results
in Activity only (no alert), one File ▸ Stop (⌘.) naming the newest job, one
Edit ▸ Deselect All (⇧⌘A) shared with the import window, View ▸ Play / Pause
and a video loupe context menu, Adjust ▸ Import LUTs…, Reset Crop
and Show / Hide Mask Overlay, one set of field labels (`FieldLabel`), delete
confirmations for presets, and no dead Help item (Help ▸ Search stays).

Sharpening map (`docs/features/sharpen-mask-preview/`, PR #37): the loupe
shows where Sharpening's Masking lets sharpening through, as a live estimate
while values change and at full resolution once input pauses
(`Edits/SharpeningMap.swift`). A view only: never saved, never in previews
or exports. Sharpening map scale (#72, bug fix, branch
`bug/sharpen-masking-scale`, `docs/features/sharpen-masking-scale/`, shipped
2026-12-06): the estimate comes from a reduced decode, which understates
Masking's sharpened noise at every zoom (Masking measures noise per rendered
pixel and downsampling averages noise away by a photo-dependent amount). So
while the map is shown and only Sharpening's controls have changed since the
last full-resolution refinement, frames during a drag are drawn from the
full-resolution image the refiner keeps, at fit and zoomed (about 0.033 s at
fit and 0.045 s zoomed at 24 MP), and the map no longer changes on release.
The estimate still shows before the first refinement, while other controls
change, and after three full-size frames in a row go over the 0.1 s budget
at the zoom shown; it stays until the zoom, the photo or the map's showing
changes. No rendering change (pipeline version 14, exports unchanged). Known
limit: the photo itself below 100% still understates Masking's sharpened
noise (#357).

Machine learning noise reduction for raws (`docs/features/ml-denoise/`, PR
#39): `noiseReduction.machineLearning` in the Noise Reduction group decodes
with the macOS 27 RAW decoder's version 9 (`9.dng` for DNG, `9` for camera
raws; no model shipped, and the app never starts the model's download). Off
by default; stacks that don't ask for it decode with the pinned pre-9
default, so no existing render changed. Where it can't apply (before macOS
27, camera not supported, decode failed) the photo renders classically,
keeps the setting and says why (`MachineLearningNoiseReduction`); those
fallback previews stay in memory only. A missing model can't be told apart
from a failed decode yet (RI-E6).

Library launch guard (`docs/features/library-launch-guard/`, bug fix, PR
#47): a test launch without `--library-root` is refused before anything in
the standard data or cache folders is opened or created. A test launch is
a bundle whose identifier isn't `AppBranding.bundleIdentifier` (no bundle,
as with `swift run`, included) or one with `--debug-script` or
`--benchmark-scroll`. Refused: the reason on standard error, an alert
unless the launch is scripted, then exit 64 (`Launch/LibraryLaunchGuard.swift`
in PhotoCore, asked first by `AppLauncher`, the app's `@main`;
`LibraryModel.open` checks again). `photocli`, `photobench` and the
standalone importer are not guarded. `photocli render <file>` reads no
library unless `--library-root` names one (#222, bug fix, branch
`bug/photocli-render-input-library`, `docs/features/photocli-render-input-library/`):
there only the file being rendered is refused as `--out`; `--version` renders
and named libraries keep #166's check of every master. Before, that check
opened the standard catalog read-only, and SQLite still wrote its `-shm`
file. The owner's ruling of 2026-11-19 narrows his #166 ruling of
2026-11-15 and accepts its cost: a file render without `--library-root` onto
a master of the standard library now overwrites it. Other `photocli` commands
still fall back on the standard library as documented. Follow-up: #233 (an
environment variable that guards agents' `photocli` runs against the standard
library; open). A test launch (the same definition: another bundle identifier, no
bundle, `--debug-script` or `--benchmark-scroll`) also never reads the real
app's Keychain item: `RemoteKeyStores.forLaunch` gives it an in-memory key
store, so a scripted copy cannot reach the owner's saved server keys.

Development and release bundles (`docs/features/debug-code-out-of-release/`,
issue #402, branch `feature/debug-code-out-of-release`): there are two kinds of
bundle, and the debug script belongs to one. A plain `Scripts/build-app.sh` (any
target) makes the development bundle, with `--debug-script` and its commands,
the fake Immich server and the fake Photos library. `RELEASE_BUNDLE=1` makes the
released bundles without them (built in `.build-release`; PhotoApp does not link
`PhotoFixtures`); any other value than `1`, `0` or unset stops the build.
Wherever this file says "Debug script:" or describes a scripted launch, it means
a development bundle (or `swift build`). A release bundle of either app given
`--debug-script` writes one line on standard error and exits 64, before it opens
a library or shows a window; this comes before the launch guard above.
`Scripts/package-release.sh` refuses a bundle that still has the commands, the
Release workflow sets the variable, and CI compiles the release variant (on
pushes to `develop` and `master` and other people's pull requests). The library
app's executable was 3.1 MB (7.7%) smaller, the importer's 0.4 MB (1.6%). Left
in release builds on purpose: small debug accessors inside app types, which only
the script sets, and `--benchmark-scroll`. No user-facing feature changed, no
migration, no pipeline bump, no new package. The 0.2.0 release was built before
this. Code: `Package.swift` (`DEBUG_SCRIPT`), PhotoCore
`Launch/DebugScriptAvailability.swift`, `Scripts/build-app.sh`,
`package-release.sh`; tests `DebugScriptAvailabilityTests`,
`ReleaseBundleBoundaryTests`. Shipped, checks pending; the owner signed off
2026-12-22. Open: P1, the Release workflow on the next tag (the run succeeds and
the draft release has both zips; `docs/features/debug-code-out-of-release/qa.md`,
on #82).

Library lock and catalog opening (`docs/features/library-lock-fail-open/`,
bug fix, #392, which closes #234): the app takes the library lock
(`Library/library.lock`, 2 s wait) before it opens the catalog, and refuses
instead of running unlocked (`Launch/LibraryOpening.swift`, called by
`AppLauncher` before the UI exists). It shows an alert with one Quit button
(none in a scripted launch, which gets standard error only) and exits: 75 when
another process holds the lock (naming its process ID), 73 when the lock file
can't be created (a read-only `Library` folder), 65 when a newer build has
migrated the catalog (`Catalog.IncompatibleSchema.newer`). Nothing is created
or changed on a refusal. An older catalog is still migrated by the app and by
`photocli` write commands, since #395 only after it is checked and copied, with
two more refusals (66 damaged, 74 no copy: see Catalog backups).
`photocli` read commands (`query`, `mask list`,
`render`, `export`, and `develop` or `mask add|set|remove` with `--dry-run`)
open the catalog read-only and never migrate it; they refuse a catalog not at
this build's migrations with the code `incompatibleCatalog`, and still need no
lock. A read can leave an empty `catalog.sqlite-wal` and a `-shm` beside the
catalog (beside the target of a symlinked catalog); it never writes the
catalog file. In a folder that can't be written, with those files missing, a
read fails with a message saying so. Every catalog connection now waits up to
5 s for another writer instead of failing at once. `photobench` takes no lock
(a development tool for scratch libraries).

Chromatic aberration and color fringes (`docs/features/chromatic-aberration/`,
PR #48): a Lens heading in the Adjust tab with two groups, applied to the
decoded image before the crop (`Edits/LensCorrections.swift`,
`LensRenderer.swift`, `Kernels/LensKernels.swift`). Color Fringes
(`colorFringes`) grays up to two colors near high-contrast edges, each with a
Tolerance, filled by picking from the photo (`FringePicker`) or from a short
list, with a Fringe Map. Color Alignment (`colorAlignment`) measures red/cyan
and blue/yellow edges once and stores the result, or takes hand-set values;
paste and presets measure each receiving photo, and one that can't be measured
is left unchanged. Off by default, so no existing render changed. The Pixel
Magnifier (`Edits/PixelMagnifier.swift`, `PixelMagnifierTool`;
`Loupe/PixelMagnifierView.swift`) shows the sampled image's full-resolution
pixels while picking, the pixel a click takes and its values, at a level kept
as a preference. A view only, built for other tools; only the fringe eyedropper
uses it so far. If the Lens kernels can't compile, the corrections are skipped
(RI-CR1); since #397 such a render is shown but never cached, and an export
or publish of the photo fails with the reason (see Degraded renders). Exception to "tone changes don't
affect a pick" (DQ-5, #346): Exposure below 0 on a raw the system decoder reads
is applied by the decoder, like White Balance, so a pick can go stale after a
large change there and the Fringe Map shows it. Color Alignment's automatic
measurement and Auto White Balance ignore the decoder's exposure.

Sharp live frames at 100% (`docs/features/viewport-render-1to1/`, PR #49,
and the bug fix `docs/features/viewport-render-qa-findings/`): at 100% and
above, live frames are the visible area rendered from the full-resolution
decode at the photo's own scale, matching the render after letting go,
for every live change (sliders, curve, wheels, mask handles, brush, hover
previews, Show Original, mask overlay). RAW decode settings are soft while
moving and sharp on a pause; a drag may start soft, or go soft briefly while
a mid-drag decode change (Highlights crossing 0, or any Exposure value below 0
on a raw the system decoder reads) decodes. Never
blank; the histogram stays whole-photo. The full-resolution copy is held
only at covered zooms, with no memory cap. Below 100% nothing changed; no
rendering changed.

Edit history (`docs/features/edit-history/`, branch `feature/edit-history`):
a History panel at the foot of the inspector in the loupe (both tabs;
View ▸ Show / Hide History, ⌥⌘3; not in the grid or review mode) lists the
open photo's saved edits, newest first, with a label (the undo action name,
stored as text) and a time, the current state marked. Choosing an earlier
entry writes its snapshot back as a new entry and one undo step; nothing is
erased, and reverting to a state the photo already has does nothing. Stored
per version in `editHistory` (migration v14; the stack as LZFSE-compressed
JSON, at most 100 entries and 4 MiB per version, the newest always kept; no
clear command), written in the same transaction as the stack by
`setEditStack` and the batch writers (`historyLabel` is required), so undo,
redo, revert, batch actions and `photocli` edits all record entries. Edits
only; each file of a RAW+JPEG pair has its own history; a copied version
starts empty; history is gone with its version; unreadable stacks and offline
masters have none (videos have it since #368) (`Catalog/EditHistory.swift`,
`EditHistoryPanel.swift`; `Views/HistoryPanel.swift`). No rendering changed.
Manual checks P1–P6 are open (`docs/features/edit-history/qa.md`).

RAW edge smear (`docs/features/raw-edge-smear/`, bug fix, issue #55, branch
`bug/raw-edge-smear`): a fault in Core Image's RAW decoder made some raws
(4 of 54 in one Panasonic folder, by decoding order) come out with their
left and right edges smeared, because a context reused what it prepared for
an earlier raw whose lens correction table differed. Every RAW decode now
takes its image from `RAWDecodeGraph.output(of:)`, a pass-through clamp with
bounds of its own per decode (`Preview/RAWDecodeGraph.swift`), so the shared
contexts never reuse one decode's graph for another. Previews, live frames,
the 100% region, resized exports and Color Alignment's automatic measurement
are right whatever was rendered before. `PreviewCacheKey.currentPipelineVersion`
is 8: only so previews cached smeared are made again. No golden moved; healthy
photos are not byte for byte as before (about a quarter of cached previews
differ by 1 to 4 levels in a few thousandths of a percent of their values,
float rounding). Rests on undocumented Core Image behavior observed on macOS
27.2: run `RAWEdgeSmearTests` on real files on every new macOS. Shipped,
checks pending: P2 (macOS 26 and 15, whether the fault and the fix hold
there) in `docs/features/raw-edge-smear/qa.md`. Color Alignment values
measured automatically before the fix may be slightly wrong until measured
again.

Negative Exposure on raws (`docs/features/raw-negative-exposure-brightens-highlights/`,
bug fix, issue #346, shipped 2026-12-06, branch
`bug/raw-negative-exposure-brightens-highlights`): on a raw the system decoder
reads, Exposure below 0 was applied after the decoder switched extended range
on, so a small negative value made highlights brighter. Now the decoder applies
it, before its tone curve, and extended range stays off: the photo darkens from
the first step and highlight detail comes back gradually. Midtones darken about
1.4 stops per -1 EV (1 stop per EV above 0). Each value below 0 re-decodes, like
a White Balance drag, so a drag may go soft briefly. Positive Exposure, raws
decoded by LibRaw, JPEG and HEIC are unchanged. `PreviewCacheKey.currentPipelineVersion`
is 14, so cached previews of photos with negative Exposure are made again.
Known limits: at -0.5 to -2 EV, 0.01 to 0.12 % of near-black pixels rise by up
to 12/255 levels (the decoder's curve; no highlight or midtone pixel rises;
accepted at sign-off). Highlights below 0 still uses extended range and still
renders brighter than at 0 (#354, open). Auto Tone's model is not adjusted for
the decoder's exposure (#355, open). Color Fringes: see DQ-5 in that entry.
No checks left open.

Activity popover (`docs/features/activity-popover/`, bug fix, issue #56,
branch `bug/activity-popover-anchor`): clicking the toolbar's Activity item
with nothing running and unread messages made the item vanish and the
messages count as read, so its popover never opened. The fix kept the item
while its popover was open; its "item hides once read" rule and the `showsItem`
rule are superseded by the next entry (#327). The debug script gained
`activity open|close|snapshot|click`. No rendering changed. Shipped, checks
pending: P7 and P8 (overflow menu and window close; VoiceOver), P9 (second
click with a real mouse while a job runs) and P10 (macOS 15 and 26) in
`docs/features/activity-popover/qa.md`.

Activity item that stays (`docs/features/activity-item-persistent/`, issue
#327, shipped 2026-12-03): the toolbar's Activity item is always there, with
a list symbol (not the old "i" in a circle), and no longer disappears when the
log is empty or its messages are read. While a job runs it shows progress and
title as before (Jobs, Stop, the 5-second delay and ordering unchanged). Unread
messages show a badge: the count (a capsule with digits) or, when any unread
message is a warning, a triangle with "!"; shape, not color, tells them
apart, and the help text and accessibility value give the count, never a
message. Opening the popover marks messages read (this supersedes #56's "read
when it closes") and keeps them; a message posted under an open popover is read
at once. Messages leave only through the new Clear row (all at once, running
jobs untouched) or the 20-message limit; a repeat moves to the end and counts
once as unread. A publish run's message keeps its Show Results… for as long as
it is in the log. Window ▸ Activity (⌘0, after Zoom) toggles the same popover;
it is dimmed under a sheet and in review mode, and if the toolbar is hidden the
popover anchors at the top of the browser column. The log is memory only: it
starts empty at each launch and nothing is written to disk. Known limits: the
drawn badge and menu states are looks for a person (the toolbar's glass is
blank in a snapshot); ⌘0 with the popover itself as the key window may do
nothing (Escape or a click outside closes it); the popover list's first height
is measured after it appears and may step once. Code: PhotoCore
`Browser/ActivityLog.swift` (`badge`, `clear`, `togglePopover`); PhotoApp
`ActivityToolbarItem`, `ActivityAnchorProbe`. The debug script's `activity`
commands gained `toggle`, `window`, `clear`, `post`, `badge`, and `print
activity` reports the item state; `toolbar visible on|off` and `print menustate`
check the rest. No rendering changed.

Library operations (`docs/features/library-ops/`, issue #61): rename a
project in place (sidebar, File ▸ Rename, row menu; one undo step; catalog
only, `Catalog/InPlaceRename.swift`); File ▸ Remove from Library… (⌘⌫)
removes the selected photos, either file of a RAW+JPEG pair taking both, an
original taking its copies and a copy removed alone leaving its original and
the master, and Remove Project from Library… removes a project, its photos and its own albums
and smart albums (`Catalog/LibraryRemoval.swift`: one transaction, all or
nothing, the sidecar queue paused around it). Both ask first, with no default
button (Return does nothing), say how many files go and that edits are lost,
and cannot be undone; files and sidecars are never touched, offline photos
can be removed, and a re-import gives new photos. Both are off while a folder
add or card import runs. File ▸ Show in Finder (⇧⌘R) reveals photos' masters
(one window per folder) or a project's source folder (`Browser/FinderReveal.swift`).
Cached previews of removed photos stay (#142). Shipped, checks pending: macOS
15 and 26 (confirmation keys, look) not checked by a person, in #82 and
`docs/features/library-ops/qa.md`.

Rename albums in place (`docs/features/rename-albums-in-place/`, issue #141):
albums rename in the sidebar row the way projects do (File ▸ Rename, the row's
context menu, Return; Return saves, Esc cancels, leaving the field saves; one
undo step, "Rename Album"). Projects and albums share one rename state and one
name rule (`Catalog/InPlaceRename.swift`: trims only, empty refused, no
length limit). A row that leaves the list during a rename (section hidden or
folded, sidebar hidden, review on) saves the typed name as one step. A renamed
row that moves stays selected and in view. The album Rename sheet is removed;
keywords keep their sheet (with the merge note) and smart albums keep Edit
Smart Album…. Catalog only: no migration, no pipeline bump. Known difference:
New Album still collapses inner spaces and cuts names at 200 characters, a
rename in place does not. Shipped, checks pending: P1–P6 (look, endings,
moving row, menu bar, row folded away during a rename including hiding the
sidebar, scrolling the field out of view) in #82 and
`docs/features/rename-albums-in-place/qa.md`.

Virtual copies (`docs/features/virtual-copies/`, issue #62): Duplicate makes a
copy of each selected photo or video (videos since #368): another
version of the same master (not its default) with the original's edit stack as
a snapshot, one undo step, no migration, no pipeline bump. A copy has its own
edits, history, rating, flag, label, keywords and albums (seeded from the
original, then independent), is its own marked item in the grid, loupe, film
strip and review, is placed after its original when made, then sorts by its
own values, and counts everywhere photos are counted. A copy is stackless,
never joins a RAW+JPEG pair (copies are per file) and never touches a sidecar
or the sidecar review; export names it apart from its original; the smart
album rule "is a copy" finds them. Removing an original takes its copies (the
confirmation says how many); removing a copy leaves the original and the
master. Descriptive Info fields live on the image, so they are shared with the
original (editing one on a copy queues the original's sidecar), and keyword
suggestions are per master. Naming a copy, making it the default version and
`photocli duplicate` are not built. Shipped, checks pending: P1 to P5 in #82
and `docs/features/virtual-copies/qa.md`. Known and left: removing from the
library right after undoing Duplicate asks about copies already gone and
clears undo.

Side by side comparison (`docs/features/side-by-side-comparison/`, issue #63):
a state of the loupe, also in review mode (Esc leaves review first), not a
mode of its own. S (View ▸ Compare Side by Side / Stop Comparing) shows two
different photos, each with its saved edits, from two selected photos, from one
(with the photo last compared with, else the next comparable) or from the
loupe's photo; S again leaves and selects the pair on screen, and S once more
brings the same pair back. Exactly one photo is active (ring), A switches;
culling, keywords, albums, export and Show in Finder act on the active photo
with undo. Zoom and pan are linked by default (View ▸ Link Zoom and Position,
a preference); arrow keys or a film strip click replace the active side's
photo. Refused with an alert: a video, an offline photo, the two files of one
RAW+JPEG pair shown separately. No editing while comparing (the Adjust tab says
so; Remove, Paste, Apply Preset and Duplicate are off, Duplicate also gone from
the pane menu). A photo and its copy (#62) compare as two photos, with no
shortcut to compare with a copy; a copy shows its own name and the Copy badge in
the caption and VoiceOver. Undo or redo of a Duplicate never moves the focus
off the panes: an undo that removes a compared copy ends the comparison on the
remaining photo (on the active copy's original if both go); redo never changes
a comparison. Two photos only. Code in
`Browser/Comparison.swift`, `Loupe/ComparisonView.swift` and
`Model/ComparisonActions.swift`, rules in PhotoCore. Debug script: `compare`,
`compareclick`, `compare panbench`; `photobench compare` times and measures two
full-resolution renders. No migration, no pipeline bump, no rendering changed.
Known limitation #153 (linked, after ⌘= twice and a drag, the fitted photo's
zoom state can flip and Z goes to fit instead of 100%). Shipped, checks
pending: the AC7 hitch count (zero dropped frames panning two 24 MP raws, never
measured: display asleep), animations, a real mouse and trackpad, menus and
refusal-alert keys, looks, P7 (a copy beside its photo in a narrow window) and
P8 (Duplicate while comparing: keys, menus, undo and redo), in #82 and
`docs/features/side-by-side-comparison/qa.md`. The owner acknowledged the
merged result with #155 and #62 on 2026-11-12.

Export never overwrites a master (`docs/features/export-overwrites-masters/`,
bug fix, issue #160, branch `bug/export-overwrites-masters`): Replace in the
sheet and `photocli export --policy overwrite` could write an export over a
catalogued original (the project's own folder, a RAW's name matching its
pair's JPEG, a link to the folder, `IMG_1.JPG` against `IMG_1.jpg`). Now a name
that is a master's is never given to an export, and an existing file with a
master's size and SHA-256 is never replaced: the photo gets the next free
numbered name (`IMG_1-2.jpg`), written without replacing anything. Masters are
known by place (the whole catalog, each volume at its recorded mount and
wherever it is mounted now; folders resolved through links, names compared
as the file system does, a missing master's place kept) and by content (for
volumes the catalog can't recognize; an exact copy of an original is left
alone too). Ordinary existing files are still replaced; Keep Both and Skip
are as before. If the catalog can't be read, nothing is written. The
alert says how many of the files in the way are originals (four wordings);
title and buttons are unchanged. `photocli export` prints
`protectedMasters`. Rule in PhotoCore (`Catalog/MasterFiles.swift`,
`Export/ExportNaming.swift`, `ExportJob`), shared by the app and `photocli`.
Hashing reads one reused 1 MiB buffer. No migration, no pipeline bump, no
rendering changed. Known limits: a master another app changed since the
catalog last hashed it, on a volume the catalog can't recognize, is an
ordinary file and is replaced; a 0-byte master protects every empty file;
network volumes untimed; a file that becomes a master's between the check and
the write is replaced (accepted); Activity doesn't say when Replace numbered
photos. Open follow-ups: double Return can start two exports, and the count
before the alert can't be stopped; `photocli render --out` overwriting a
master was fixed later (#166, then narrowed by #222: see the Library launch
guard entry); the importer's hashing loops may hold whole files in memory;
`photocli` reads masters at the recorded mount path (where it checks them
at all).

Raws macOS can't decode (`docs/features/raf-not-rendering/`, bug fix, issue
#161, branch `bug/raf-not-rendering`): on macOS 27.2 the system's RAW decoder
gave no image for some Fujifilm files (the X-E3's lossless compressed RAFs: a
black loupe, grey tiles, `undecodable` from `photocli`). Now, when and only
when the system decoder gives no image for a raw, `PreviewGenerator.decode`
falls back to the vendored LibRaw (`Preview/LibRawDecoder.swift`; order of
decoders in `PreviewGenerator.rawImage`). Raws the system decodes are
untouched, byte for byte, and nothing got slower. The one test of which kind a
file is, `SystemRAWDecoder.reads`, decides everywhere (Adjust tab, Auto White
Balance, live session, 100% renderer, fringe picker, Color Alignment). A LibRaw
photo is a rendered image like a JPEG: it renders, edits, exports and saves
history, but flatter than the system's, with White Balance As Shot, Auto and
Custom only and Temperature and Tint relative (a Kelvin value pasted onto it
is kept and does nothing, and the reverse) and no Color noise reduction; Use machine learning is dimmed ("Not available for this
camera."), and a pasted setting says it isn't applied and Luminance applies
instead. Fujifilm RAFs LibRaw decodes get the camera's own frame (6000x4000
for the X-E3) and the lens corrections the camera stored in the file
(distortion, lateral color, corner shading: `Preview/FujifilmRAF.swift`,
`EmbeddedLensCorrection.swift`, kernel `embeddedLens` in
`Kernels/LensKernels.swift`; math after darktable, GPL 3 or later), applied on
LibRaw's image before the crop, automatically, with no control. Other files
keep LibRaw's inset crop and get no corrections. Half-size decodes serve
thumbnails and previews (about 0.6 s); a full decode, for 100%, large exports
and tight crops, takes about 9 s for an X-E3 file (single-threaded). No
migration, no pipeline bump, no golden moved. Limits that are the owner's: a
raw over 150,000,000 sensor pixels is refused (`LibRawDecoder.maximumSensorPixels`);
the corrections are about 3 full-size pixels off the camera's own JPEG in the
outer quarter of the radius with the 35mm; files in a 1.25x crop mode are shown
uncorrected, in their frame (no sample to check); LibRaw's white level depends
on the frame's content (up to 0.4 EV between two frames of a scene); previews
cached by earlier builds of this branch stay until the preview cache is
deleted; the bundles carry no LGPL notices yet; no deflate or lossy DNGs (no
zlib or JPEG support in LibRaw here); no decoder badge or `photocli` field says
which decoder rendered. Shipped; the owner checked P1 to P7 (the window frame
and corners, the note's look, White Balance and Noise Reduction by hand, a
paste from an X-T3, switching photos, Custom from the Mode pop-up) by eye on
2026-11-15, everything fine (#82, `docs/features/raf-not-rendering/qa.md`).

About window (`docs/features/about-gus-dedication/`, issue #179, branch
`feature/about-gus`): the app menu's About and Help ▸ About open one window of
our own in both apps, replacing the system panel (`Sources/PhotoUI/About/`;
`AboutCommands` on `.appInfo` and `.help`, `AboutScenes`). It shows the version
and build from the bundle (left out with no bundle), a dedication naming the
project (Gus, also in the importer, whose menus, title and header keep its own
name), five entries (LibRaw, darktable, LightCraft, GRDB, ExifTool) each with a
sentence worded by what the project is to Gus (included, studied,
reimplemented, optional and not included), its license and a link (reported,
never opened, under the debug script; no network code), and Gus's copyright and
GPL 3-or-later statement. The one record is `Acknowledgements.all` in PhotoCore
(`About/`); `AcknowledgementConsistencyTests` fails when it disagrees with
`THIRD_PARTY_NOTICES.md`, the README's Credits or the package and vendored
source. View License buttons open a window with the project's section of
`THIRD_PARTY_NOTICES.md` or the whole `LICENSE`, read from the bundle's
`Contents/Resources` (`BundledLicenses`), byte for byte, never typed into Swift
or the String Catalog; with the files absent there are no buttons. Today's
bundles don't carry the files: #172 puts them there (this feature's packaging
test). The quit question now goes on the key or main window, never an About or
license window, and on the front-most sheet of a window that shows one
(`QuitConfirmation.host`, `frontSheet`). The notices gained GRDB (with its
second MIT notice and a note on three Swift.org-derived files whose Apache 2.0
text is not reproduced: the owner's open question) and ExifTool, and the
Credits an ExifTool line. No migration, no pipeline bump, no rendering changed.
Known: LibRaw's View License shows its notice, not the LGPL text (RI-E1); the
`Info.plist`s have no `NSHumanReadableCopyright`. Shipped; the owner checked P1
to P9 (look in light and with Increase Contrast, Keyboard Navigation, no
network, a real link click, resizing, menus by eye, Esc, ⌘W and ⌘F with a real
keyboard, a real ⌘Q during an export from About and with a sheet up, ⌘F on a
non-Latin layout) by eye on 2026-11-15, everything fine (#82,
`docs/features/about-gus-dedication/qa.md`). AC7's and AC13's packaging halves
still wait on #172.

White balance and baseline look across decoders
(`docs/features/white-balance-across-decoders/`, issue #170, covers #171,
branch `feature/libraw-color-pipeline`): a raw the system decoder gives no
image for now has the White Balance of any raw (the nine modes, Kelvin and
Tint, Auto), and an unedited one comes out close to a raw the system decodes.
This replaces #161's relative White Balance and flatter look above. LibRaw
decodes to camera RGB (balanced for the camera's neutral, not clipped at it,
no matrix, the file's white level), and a color step after the decode
(`Sources/PhotoCore/CameraColor/`: `ColorTemperature`, `CameraColor`,
`CameraProfile`, `CameraColorTransform`, `CameraColorStep`; Core Image
filters, no custom kernel) turns that into the working space for the stack's
Kelvin and Tint by the DNG specification's method (one or two matrices, forward
matrices, Bradford to D50), with a built-in profile and a baseline look
measured against the system decoder. A Kelvin or Tint alone takes the other
from as shot; Custom keeps the numbers shown (sliders' ranges 2000 to 50000 K,
±150); Kelvin pastes and presets work both ways between decoders and relative
values never render on a raw (`RenderContext.balancedByDecoder`); a raw with
no usable color data renders as shot and the tab says White Balance is
unavailable. A white balance change re-runs the step over the kept decode, at
fit and at 100%, never a new decode. Fujifilm's held-back exposure (dynamic
range 200% and 400%) is added. The stack may name a `cameraProfile`
(`Adjustments.cameraProfile`): kept and written back unchanged, not used yet.
`PreviewCacheKey.currentPipelineVersion` is 9, with version 8's previews
written before 2026-11-13 carried over at launch (`PreviewDiskCache.carryOver`),
so the library's previews survive and no LibRaw photo shows its old look. No
migration, no golden moved; photos the system decodes and JPEGs render byte for
byte as before. AC5 is measured and accepted by the owner 2026-11-14, not met
for the X-T3: as-shot Kelvin is 14% to 30% under the system decoder's (X-E3
1.5% under), partly LibRaw's matrix against the camera itself, and the user
guide says so. Rulings of 2026-11-14: the three functions that followed
Adobe's DNG SDK were written again from published sources and measurement of
the system decoder (C1, option b), AC5 accepted as measured, and Custom
storing the numbers shown, clamped to the sliders' ranges (DQ-1, design
§17.1). The 150 million pixel cap is as recorded in the #161 entry. Known: one baseline
exposure (the X-E3's) for every maker, so a Sony, Olympus or Canon raw opens
0.25 to 0.45 EV darker than the system decoder shows it; hue/saturation and
look tables are carried by the profile value and not applied. Shipped; the
owner checked P1 to P10 (the X-E3 beside the X-T3, the note, White Balance by
hand, Auto's wait, paste with real menus or keys, switching photos and Custom
with no extra undo step, the unavailable and not-applied captions, a live drag
with the mouse, light beyond the sliders' ends, the new look across a cached
library) by eye on 2026-11-15, everything fine (#82,
`docs/features/white-balance-across-decoders/qa.md`).

GPU demosaic for raws LibRaw decodes (`docs/features/gpu-demosaic/`, issue #196,
branch `feature/gpu-demosaic`; follows #195, LibRaw built with -O3, PR #197):
for a raw the system decoder gives no image for, LibRaw now only unpacks
(`Demosaic/SensorMosaic.swift`: the visible area in page-aligned memory Metal
uses in place, the pattern, per-site blacks, white span and multipliers) and
our own Metal kernels demosaic (`Demosaic/DemosaicKernels.swift`,
`GPUDemosaic.swift`, `DemosaicTables.swift`; compiled at run time in safe math
with `fp contract(off)`): Bayer by Hamilton-Adams green and color differences,
X-Trans by four directional green estimates (taps derived from the pattern, so
the same derivation gives Hamilton and Adams' on a Bayer one), blended by
inverse squared variation. The Fujifilm frame and lens corrections, the
orientation and the color step follow as before, and a white balance change
still re-runs only the color step. A fixed baseline color noise step follows
the demosaic (edge-avoiding a trous smoothing of R-G and B-G against a noise
model the file gives, in place in bands of 256 rows; `NoiseModel.swift`): no
control, no stored setting, and the Noise Reduction group is as before. Any
other pattern, any GPU failure (no device, compile, allocation, execution) and
the debug switch give LibRaw's own decode, unchanged, with a log notice naming
the reason. Written from published papers and measurement only (the list is in
`status.md`); nothing derived from another project's code. An X-E3 file at full
size is ready in 0.62 s (LibRaw's demosaic: 7.7 s; X-T3 0.65 s against 8.4 s),
a 24 MP decode peaks at about 300 MB above its start (LibRaw's own: about 550
MB), GPU time 78 to 85 ms; Bayer files 0.10 to 0.31 s against 0.40 to 0.63 s;
half-size decodes are no slower. Raws the system decodes are untouched.
`PreviewCacheKey.currentPipelineVersion` is 12, a plain bump: every cached
preview is made again once. `photocli render` prints `decoder` (`systemRAW`,
`libRaw`, `imageIO`) and, for LibRaw's, `demosaic` (`method`, `pattern` or
`reason`). Hidden switch for comparing, never a setting: launch option
`--demosaic libraw`, `RAW_DEMOSAIC=libraw` for every tool and the tests,
`photocli render … --demosaic libraw`. Checks with the owner's files (never
committed): `XTRANS_SAMPLES=a.RAF:b.RAF swift test --filter
DemosaicXTransSampleTests`, `BAYER_SAMPLES=a.RW2:b.CR2 swift test --filter
DemosaicTruthTests`, `swift run -c release photobench demosaic --mode timing
--files a.RAF` (modes `truth`, `real`, `timing`, `live`, `memory`, `pattern`).
No migration, no stack change, no golden moved. Accepted by the owner as
measured, 2026-11-16: the X-Trans kernel alone is 0.26 to 1.09 dB under
LibRaw's three passes against binned truths (AC3; the sharper kernel is #199);
AC4's per-pixel agreement with LibRaw's output is held only at ISO 800 or
lower, with three files just outside (high ISO is judged by false color,
detail and the system-decoder cross-check); AC6's detail is 0.92x to 0.94x on 5
of 28 real files (false color is 0.17x to 0.82x of LibRaw's on all 28); AC2's
edge chroma error on the E-M5 III is 1.04x LibRaw's. Known: the sample suites
record those files rather than expect them; LibRaw's own X-Trans demosaic
fails with an I/O error on frames of 450 rows or fewer (fallback path only, no
camera's frame is that small); the macOS 15 job of CI has not built the new
tests (Swift 6.2 has no `Test.cancel`; they avoid it). Shipped, checks
pending: macOS 15 and 26 (CI is the first run there). The owner checked P1 to
P4 (X-E3, X-T3 and X100S files at ISO 200 to 12800 beside `--demosaic libraw`,
high-ISO look, stopping an export, first launch with an empty cache) by eye on
2026-11-17: "no noticeable difference in rendering at 100% against the old
look; previews for X-E3 files generate a lot faster, no lag"
(`docs/features/gpu-demosaic/qa.md`).

Luminar preset packs (`docs/features/luminar-preset-import/`, issue #203,
branch `feature/luminar-preset-import`): the preset manager's Import (Adjust ▸
Import Presets… and the Presets heading's Import…) takes `.lnpc` packs, several
at once, beside the other formats. Each pack becomes one preset collection and
one LUT collection of the pack's name (never a folder's), presets in
the pack's order, named in the system language when the pack has it, English
otherwise. Importing a pack again replaces its presets by name in the same
collection (the existing rule of `saveAdjustmentPresets`, ids kept) and lists
no LUT twice (by SHA-256); a renamed collection is not recognized. A converted
preset sets only the groups it has, and one with nothing carried over imports
with none. The conversion is approximate and the owner's (Skylum documents
neither the format nor its scales): `Presets/Luminar/` (`LuminarPack`,
`LuminarTemplate`, `LuminarCurves`, `LuminarMapping`, `LuminarTool`) reads a
pack from memory with our own zip reader (`Support/ZipArchive.swift`, Apple's
Compression framework for deflate, no new package; nothing is extracted or
written), and `PresetImport` scans, converts and saves. Assumed scales are
named constants in `LuminarMapping` (Exposure ±100 = ±2 EV, Color Balance 0.2,
Warmth 0.1, Structure to Clarity 0.75, Details to Clarity 1.0, Supercontrast
gain 0.5, and the rest), pinned by `assumedScalesAreTheRecordedOnes`, with no
setting. Tools with no equivalent (Accent AI, Sky Enhancer, masks and the
rest of the left-out list) set nothing and are listed. After a pack import the
manager opens on its Import Report page (a button reopens the last one): per
pack and per preset what was mapped, approximated or left out, what is not
recognized (shown by the pack's identifier, verbatim) and which files were not
imported and why; one file that can't be read never stops the others. A LUT
tool that also sets contrast or saturation is listed under both Mapped and
Approximated (design §13). The report waits while any other sheet, dialog or
alert of the library window is up (`LibraryModal`, `LibraryModalTests`). The
one Luminar name list is the identifier-to-display-name table (36 tools,
`LuminarTool.swift`, each with a keyed `presetPackTool.<case>` catalog entry,
checked against the table by `PresetPackTableTests`); there is no file type,
UTI or `Info.plist` entry for `.lnpc`, so the Finder never opens it in the app,
and no Luminar asset ships. `PresetFile.installTables` now checks cubes
concurrently (an import of 40 presets and 36 LUTs takes about 0.7 s; `.guspreset`
imports behave as before, only faster). Limits: a pack's file at most 256 MiB, 512
MiB decompressed, 64 MiB per member (4 MiB for text), 1,000 presets, no ZIP64 or
encryption, regular files only (links followed). Known: two presets with the same
name in one pack collapse to one, the first kept, compared without regard to case,
and the report still counts both (RI-E3, kept by the owner, no suffix);
Develop's Brightness shows as "Not recognized"; a LUT two packs share is
listed in the first's collection; C11 (⌘⌫ pressed while a pack import ends, in
the one catalog read before the removal confirmation, can open the manager
before the confirmation) and C12 (`LibraryModalTests` reads `MainView` and
`SidebarView` only and doesn't count `.fileImporter`, `.fileExporter` or
`.fileMover`) are accepted. The code review lists what `/security-review`
should read (the zip reader's bounds, CRC and budgets; the file-size and
symbolic link checks; memory held across an import; the LUT checks run in
parallel): the branch adds parsers of outside files, and the other formats'
existing reads have no size cap (older than this work; the app's own preset
files have had a limit on decompressed size since #401). No migration, no
`PreviewCacheKey.currentPipelineVersion` bump, no golden moved, no rendering
changed. Shipped; the owner checked P1 to P5 (the open panel and the three
ways in, the page's look and keys, the Finder not opening packs, the report
beside other sheets and the Importing… state, the eye comparison of his four
packs' presets with the prototype's output) by eye on 2026-11-18, everything
fine (#82, `docs/features/luminar-preset-import/qa.md`). The opt-in
`PresetPackSampleTests` (`LUMINAR_PACKS`, `LUMINAR_PROTOTYPE_OUTPUT`; the
packs are never committed) finds all 40 presets of the four packs equal to the
prototype's within rounding.

Spot healing and cloning (`docs/features/healing/`, issue #86, branch
`feature/healing`): a Spots heading in the Adjust tab (Edit Spots, `H`; Adjust
▸ Spots, palette toolbar item) places circular Heal or Clone spots by clicking
the photo, each with a size, feather and opacity. Heal copies the source's
texture and blends it into the surroundings (the source plus a harmonic
membrane of the boundary differences); Clone copies as it is. The source is
chosen automatically on placement (a clean nearby patch clear of the spot,
every other spot and the edges, scored by context match; deterministic) and
can be dragged elsewhere; Adjust ▸ Spots ▸ Choose Source Automatically (one
undo step) asks the same question again, for keyboard and VoiceOver users.
Select, move, resize, change mode and delete, with the keyboard too (⌥-arrows
move, ⌥⌘-arrows move the source; bare `V` shows or hides the overlay, in
Adjust ▸ Spots); one undo step and History entry each. The heading's check
box turns every spot off and on without losing them (Turn Off / On Spots;
`spots` is an `Adjustments.Group`, off renders byte for byte as no spots).
One `spots` operation, schema 2 like masks, strict read, never written over
when unreadable, at most 100 spots (`SpotLimits.spots`; the 101st is refused
with a message). Positions are in the mask frame (oriented decode before the
crop), so spots stay on the same picture content under crop, turns and
Straighten; a raw with spots decodes its whole sensor. Rendered first among
the adjustments, after the Lens heading's steps and before white balance,
tone, masks and the crop, in `AdjustmentRenderer.spotStep` (one renderer for
loupe, live frames at 100%, previews, export and `photocli render`; every
decoder alike). Paste, presets and sync leave spots and their on/off out
(`Group.presetGroups`); spots are per file (a RAW+JPEG pair's other file is
unchanged; a virtual copy starts with the original's and is independent), are
never written to sidecars or originals, and can't be edited while comparing.
Kernels are written from published sources only (Pérez et al. 2003, Farbman et
al. 2009, Criminisi et al. 2004 for the source match; the list is in
`status.md`), compiled at run time. Code in PhotoCore `Edits/Spots/`
(`Spots.swift`, `SpotGeometry.swift`, `SpotRenderer.swift`,
`SpotSourceFinder.swift`) and PhotoApp (`Model/SpotEditing.swift`,
`SpotActions.swift`, `DebugSpotCommands.swift`; `Loupe/SpotOverlayView.swift`;
`Views/SpotsSection.swift`). A CPU reference agrees within a derived tolerance;
three new goldens (`spots-heal-dustySky`, `spots-clone-dustySky`,
`spots-healCropTurn-dustySky`); `photobench scenes` writes the dusty sky. No
migration, no pipeline bump, no existing golden moved; photos without spots
render byte for byte as before. Debug script: `spots`, `spot …`. Rulings: DQ-1
(Show / Hide Spot Overlay stays in Adjust ▸ Spots as bare `V`), DQ-2 (one 10 pt
grab distance for every event, touch included). Known: many spots are slow (100
spots cost about 102 ms of render at 2560 × 1707, a drag at 100% 44 to 56 ms
a frame with 93; accepted, one-pass render is #211); a nudge chosen from the
menu with a key still held shares one ⌘Z with the next change (C1 residual);
a spot's center held inside the crop can sit a hair off at an extreme aspect
ratio (C7, nit); a VoiceOver press on empty canvas adds no spot (adding needs a
pointer, R-3; Add Spot at Center of View is #210); if the spot kernels can't
compile, spots are skipped (as RI-CR1) and, since #397, the render is shown
but never cached and an export or publish of the photo fails with the reason; no `photocli spot`
commands; spot names wait for #92 (presets and paste of spots). Not built:
Remove brush (#208), Visualize Spots (#209). Shipped; the owner signed off
2026-11-18, P1 to P7 done, 15 of 15 criteria pass (`docs/features/healing/qa.md`).
VoiceOver, macOS 15 and macOS 26 are covered by CI only.

Profile group removed (`docs/features/remove-profile-group/`, issue #219,
branch `feature/remove-profile-group`): the Adjust tab has no Profile group (no
Look pop-up, no Decoder pop-up, no note for raws LibRaw decodes), and the
Light heading starts at White Balance. No render uses a stored `look`: the
decoder's boost amount is never set, so every photo renders with its decoder's
default (`RawDecode.storedLook`, read as stored text; `AdjustmentRenderer`
sets no boost). A photo saved with Look Neutral or Flat renders with more
contrast than before; its value is kept and written back unchanged by every
write (edit, undo, history revert, paste, batch, `photocli develop`), and only
Reset All Adjustments (`Adjustments.resettingAll()`, the loupe's menu and ⋯
command and the grid batch) clears it, by removing the whole `rawDecode`
operation with its decoder version (only a newer build's unknown parameters in
it stay, #396). A stored `decoderVersion` that is not the
machine learning one is still honoured; machine learning noise reduction is
chosen only with Use machine learning and works as before. Profile is no
preset group: an old preset or `.guspreset` with `rawDecode` values imports
without error, keeps them in its stored data and applies nothing from `look`
(a legacy machine learning decoder in a preset still turns machine learning
on; the owner accepted that an old preset whose Profile was unticked in
Include now does so too, C1). Lightroom import maps no profile to a Look; a
name outside the Standard family (Standard, Adobe Color, Adobe Standard,
default, embedded) is reported as "Profiles and creative looks", the family
is not. `photocli adjustments` lists `rawDecode` with `decoderVersion` only,
and `--set rawDecode.look=…` fails as an unknown parameter (the owner kept
`decoderVersion` settable, RI-E1). `RawDefaults.offeredDecoderVersions` and the
editor's `chooseDecoder` are gone. The render hash still covers a stored Look
(unchanged, so the corpus hashes hold), but its render changed, so
`PreviewCacheKey.currentPipelineVersion` is 13, a plain bump: every preview is
made again once. The `raw-lookNeutral` and `raw-lookFlat` goldens were deleted
in a commit of their own; no other golden moved. No catalog migration, no
stored stack rewritten. Shipped, checks pending: P2 and P5 (a photo with a
stored Flat Look, seeded with the command in `qa.md`: its History and Reset
All Adjustments by hand) in #82 and `docs/features/remove-profile-group/qa.md`.
The owner signed off by eye on 2026-11-19 (P1, P3, P4, P6 and P7 checked, fine).
Covered by CI only: VoiceOver, macOS 15 and macOS 26.

Black & White module (`docs/features/bw-module/`, issue #218, branch
`feature/bw-module`): a Black & White heading in the Adjust tab between Color
Mixer and Color Grading, with a check box that is always shown (checking it on a
fresh photo stores an explicit `on`, so an all-zero group that is on is itself an
edit and turns the photo gray), a segmented quick-set (Yellow, Orange, Red, Green,
Blue: that filter at 100, the other four at 0, one undo step) and five 0 to 100
sliders. The conversion is a normalised channel mix: Rec. 709 luminance weights
times the filters' transmittance (`t^(amount/100)`, filters multiply), divided by
their sum so a neutral gray keeps its level; a `CIColorMatrix` in the working
space with no clipping (`Edits/BlackAndWhite.swift`,
`AdjustmentRenderer.blackAndWhite`). The filter strengths are the engineer's
estimates from published filter pass bands, accepted by the owner at sign-off
(`status.md`), and if too strong the table changes, not the quick-set value. It
renders right after the Color Mixer and before Vibrance, Saturation and Color
Grading (owner ruling RI-1: the Color Mixer runs after the tone table, so it can't
also come before the Tone Curve; a per-channel Tone Curve therefore acts like an
extra filter, and Saturation and Vibrance leave the grays unchanged). Masks, the
LUT, vignette, noise reduction, sharpening and grain render after it, so
a mask's White Balance tints the gray (DQ-1) and grain stays neutral. Color
Fringes swatches keep their true colors (`LensRenderer.swatch` leaves the group
out). A normal group: per-group on/off, paste, presets, batches, virtual copies,
RAW+JPEG files separately, reset to a stack with no operation (history labels
"Turn On / Off Black & White", "Black & White Filter", "Reset Black & White");
every decoder alike; videos skipped. Adjust ▸ Black & White ▸ submenu (loupe
only; dimmed in the grid, while comparing and while cropping). A gray file shows
a caption saying the filters change nothing (`Edits/SourceColorModel.swift`).
`photocli develop` takes `blackAndWhite.*` (an explicit `on` wins; a filter set
means on). No migration, no `PreviewCacheKey.currentPipelineVersion` bump, no
existing golden moved, three new goldens (`blackAndWhite-noFilter-patchChart`,
`-red-hazyLandscape`, `-yellowGreen-hueRamp`). A fix found at sign-off:
`AppKitSegmented.fillsWidth` (off by default, on for the quick-set) keeps five
segments from widening the Adjust column past the inspector, and the debug script
gained `print inspectorwidth` (visible width, how far the controls reach, `fits`
or `overflow`). Shipped; the owner signed off by eye on 2026-11-19, no checks left
open. Covered by CI only: VoiceOver, macOS 15 and macOS 26. Known: the Tone Curve,
Color Grading and Spots mode controls are 276 pt wide and would overflow the
narrowest inspector (256 pt of content), as before this branch (follow-up).

Lens corrections (`docs/features/lens-corrections/`, issue #87, branch
`feature/lens-corrections`): Distortion and Lens Vignetting, two groups under
the Adjust tab's Lens heading (`lensDistortion` and `lensVignetting`
operations, explicit on value, off by default; `Edits/LensCorrections.swift`,
`LensRenderer`, `Kernels/LensKernels.swift`). Each has a Source, Auto or
Manual, and a signed Amount that works on any photo. Auto reads the camera's
own table from the file: Fujifilm RAF tables (vignetting; distortion where
the table has it) and DNG `WarpRectilinear` and `FixVignetteRadial`. Auto is
inert where the system decoder already corrects the raw, or Fujifilm's
built-in table does (raws LibRaw decodes): nothing is applied, the caption
says so, and Manual works on top of the camera's correction. A non-raw file
(and a RAW+JPEG pair's JPEG) has no Auto and starts in Manual; a raw with no
readable table says "No distortion table was found." The manual Amount is kept
while Source is Auto and not applied. Constrain to image (on by default)
scales the corrected photo to fill its frame. Order: distortion first in the
Lens heading, before Color Fringes and Color Alignment, all before the crop;
lens vignetting before exposure and tone, not after Effects' Vignette. The
fringe picker and Color Alignment's measurement see the corrected image (the
Pixel Magnifier plate reads "After lens correction"). R15: clicking a Source
segment while its group is off turns the group on, one step. The mask and
spot frame is the corrected frame, so a change that really moves it on a
photo with spots or masks asks first, in a narrow alert (Change default,
Cancel): once per visit to the photo, at commit for a slider drag, once with
counts for a paste or preset on several photos, never for Undo, Redo, History
or Reset All (`Adjustments.choosingLensSource` and the frame rule in
PhotoCore). A newer paste or preset ends a pending file read. Paste and
presets carry both groups, each receiving photo reading its own table; one
that can't be corrected is left unchanged and Activity says so. Reset Lens
returns the four groups to their start. Kernels that can't compile or a
corrupt table are said on the group (Color Fringes and Color Alignment still
skip with no message on the group, RI-CR1; since #397 the render is shown but
never cached and an export or publish fails with the reason). No migration, `PreviewCacheKey.currentPipelineVersion`
stays 13 (a stack without the groups renders byte for byte as before; one that
turns them on has a new render hash), five new goldens, CPU references in
`Reference/LensCorrectionReference.swift`, no existing golden moved. Rulings
2026-11-19: RI-1 (Auto inert, Manual on top), RI-3 (the frame alert), RQ-1
(Fujifilm and DNG now; other makers follow-ups), RQ-2 (DNG `GainMap` deferred),
DQ-2 (R15), DQ-3 (the "No table found" caption stays on makers not read).
Known: ⌘Z during a grid paste's file read undoes the step before the paste;
the only real DNG with `WarpRectilinear` has a no-op green plane, so
distortion read from a table has no by-eye check on real files (the XF14 and
XF23 distortion tables are zeros): it rests on the CPU references, goldens and
synthetic opcode tests; Panasonic, Olympus and Sony ARW readers (#227 Sony)
and DNG `GainMap` are follow-ups; `DeferredRenderTests` flakes now and then
(#229); Color Alignment's lensAlign kernel can read a stale area (#228). Shipped, checks pending: P5 (the frame question with real keys: Return,
Esc, ⌘., Cancel after a real slider drag, once per visit, keys with the sheet
up) in #82 and `docs/features/lens-corrections/qa.md`; the owner checked the
rest, including Lens Vignetting Auto on the XF14 and XF23 files against the
camera JPEG, by eye on 2026-11-19, everything fine. VoiceOver, macOS 15 and
macOS 26 are covered by CI only.

AI masks (`docs/features/ai-masks/`, issue #88, branch `feature/ai-masks`):
Subject, People and Background, three new mask component kinds
(`MaskShape.detection`, stored as `{"shape": "subject"|"people"|"background",
"raster": "<sha-256>"}`, no pixels; a failed detection has no `raster`; read
strictly, `kindVersion` stays 1, so older builds read the new shape names as
unknown and never write over the stack). Detection is Apple's Vision on the
Mac (`VNGenerateForegroundInstanceMaskRequest`, every instance;
`VNGeneratePersonInstanceMaskRequest`, at most four people), no model bundled,
nothing sent, no new dependency, `GenerateIterativeSegmentationRequest` not
used (`Suggestions/MaskDetector.swift`, `VisionMaskDetector`). It runs async
and cancellable on a 2560 px render of the mask frame (the oriented decode
before the crop, Distortion only, no other adjustment: `MaskDetectionRun.input`),
so earlier edits don't change it. A wand pull-down at the end of the New Mask and
Add to Mask rows (Adjust ▸ New Mask ▸ Subject, People, Background, and the
mask's ⋯ menu); a transient Detecting line with Cancel; the component enters
the stack only when the result lands (a result, an empty result or a failure),
as one undo step and one History entry; leaving the photo, closing the loupe or
starting a comparison cancels. Background is its own kind and may name
Subject's row. Add, subtract, intersect, invert and Amount as any component;
no feather or refine. Adjust ▸ Update Detection (and the mask's ⋯ and context
menus) is the only recompute (a result differs across compute devices, so it
is never silent); a change to a component a running Update covers cancels it
(`MaskDetectionUpdate.isIntact`). Migration v15: table `maskRaster` (`digest`
SHA-256 of the stored 8-bit gray PNG bytes, `width`, `height`, `instances`,
`data`, provenance; rows never updated; an empty result is a stored 1x1 black
PNG with 0 instances) and a nullable `editHistory.maskRasters` naming the rows
each history snapshot refers to. Rows no version's stack (read as text) and no
history entry name are deleted at launch, on the write chain
(`Catalog.removeUnreferencedMaskRasters`; an orphan keeps its bytes until the
next launch, so Redo finds its row); a damaged `maskRasters` list falls back
to scanning the snapshot, and an unreadable snapshot deletes nothing that
launch. Limits: raster side at most 1024 px, 2 MiB per row, row key checked
against its bytes; a row that fails any check, or is gone, is Missing
(`Catalog/MaskRasters.swift`, `Edits/Masks/MaskRaster.swift`,
`MaskRasterStore`: 48 decoded results in memory). Rendering: the result
stretched over the mask frame, through the crop, then a guided filter (He, Sun
and Tang) guided by the luminance of the image entering the mask step, at the
render's size, radius one mask pixel, epsilon 10^-3, in four runtime-compiled
stitchable kernels, variance in float without E[I²] − E[I]²
(`Edits/Masks/GuidedMaskFilter.swift`; a CPU reference and three new goldens,
`mask-subject-patchChart`, `mask-background-edgeTarget`,
`mask-peopleSubtractCropTurn-hazyLandscape`; no existing golden moved). Empty,
Failed, Unavailable and Missing components select nothing, say why, and the photo renders
byte for byte as without them. Left out of paste, presets and sync; Duplicate
shares the row; each file of a RAW+JPEG pair has its own; export and
`photocli render` use the library's `MaskRasterStore`. `photocli mask add
--shape subject|people|background` (no `--kind`; `--dry-run` reports
`detection` and stores nothing; the result and the stack in one transaction) and
`mask list` shows each detection's `state` and `instances`. The spike's code
(`photobench aimask-spike`) is deleted. No `PreviewCacheKey.currentPipelineVersion`
bump (it stays 13): no existing stack renders differently, and the render hash
covers the digest. Debug script: `adjust mask detector disc|empty|fail|
unavailable|hang`, `adjust mask detect|detectcomponent|update|cancel|raster
delete|raster corrupt|invert|operation|removecomponent|move`, `print masks`,
`flash`. Known: People can select something that is not a person (a flower
close-up at 0.999) and has no confidence threshold, both stated in the user
guide; People beyond four are a follow-up (combining Vision's two person
requests); C14, a nit left unfixed: with two identical components in one mask,
inverting the one a running Update covers reads as a move to the other twin and
the result lands there (rare; byte-identical results unless the frame
changed); Q1: a preview cached while a result's row existed still shows the
mask after the row goes missing, until the preview cache is deleted (the
loupe's live render, captions and new previews are right; AC13's last words
held in the tests, not for that cache); `raster delete` in the debug script
leaves the same stale preview (QA's Q2, the line in `status.md` corrected).
AC11 (the Vision fixture test, R13) passes on a CI runner with no usable
compute device by Vision's code 22 only and shows nothing about macOS 15 or 26;
People's mask size is seen only where it finds something; only macOS 27.2.1 on
an M4 Pro was measured (owner ruling: no hand checks on 15 and 26). The
`security-review.md` found nothing at High or Medium; its two Low findings
(the stored-PNG read, the cleanup of unreferenced rows) are fixed. Shipped; the
owner checked P1 to P7 (the Adjust menu, responsiveness on a large raw, the row
and captions at the narrowest inspector, edges and the look on his own photos,
export beside the loupe, keyboard, Update on a healthy mask) by hand on
2026-11-21, no findings, no checks left open (`docs/features/ai-masks/qa.md`).
Covered by CI only: VoiceOver, macOS 15 and macOS 26.

Preset list view (`docs/features/preset-list-view/`, issue #241, branch
`feature/preset-list-view`): the Adjust tab's Presets heading shows presets as a
list (the default) or as today's thumbnails, chosen by an icon-only two-segment
switch at the right of the Save…, Import… and Manage… row (`square.grid.2x2` and
`list.bullet`, VoiceOver names Thumbnails and List). The choice is one app-wide
preference, `adjust.presetsView` (`Presets/PresetsViewChoice.swift`: nothing
stored, an unknown string or another type gives `list`), written by
`LibraryModel.presetsView`. List view shows the same collections, headings
(open or closed as in the thumbnails) and order, one 22 pt row per preset with
its name only (tail truncation, the thumbnails' tooltip, a check mark on the
preset the photo already has), and builds no `PresetGrid`, so no thumbnail is
rendered while it shows (a list launch starts none; switching renders them as
before). A row applies like a thumbnail (loupe: the photo; grid: the selection;
one undo step; same context menu; Return, keypad Enter and Space on a focused
row, Caps Lock ignored: `PresetRowKey`). Hover previews in the loupe through
the unchanged `previewAdjustmentPreset` path in both views (live, not saved, no
undo or History entry; the 120 ms hold; nothing in the grid). The button row is
laid out by `PresetsBarLayout` over the pure `PresetsBarGeometry` in one view
order (Save, Import, Manage, switch): one line from a 276.5 pt column, else
the switch beside Import…, else beside Manage…, never on a push button, so at
the default inspector width Manage… now sits under Save… (it was always one
line before; DQ-1, the designer accepted). Code: `Views/PresetsSection.swift`,
`Views/PresetList.swift` (`PresetListRowButton` subclasses
`ImageTile.HoverButton`); `AppKitSegmented` takes `symbols` for icon-only
segments. `PresetItemRules.markedAgainst` reads the saved hash, so the mark
follows saves, undo and redo (the thumbnails' outline too). A fix on the way:
`print inspectorwidth` no longer hid the #223 overflow for a keeps-width control
stretched across the column (`InspectorSegmentedWidth.verdict`). Debug script:
`preset view`, `preset row`, `preset heading`, `hover`, `print presetsbar`. No
migration, no `PreviewCacheKey.currentPipelineVersion` bump (13), no golden
moved, no rendering changed. Shipped; the owner checked P1 to P5 (the list's
look in Light, Dark and Increase Contrast, keyboard and Full Keyboard Access,
the button row at every width, a real mouse sweep and right-click, switching and
the kept choice) by hand on 2026-11-21, no findings, no checks left open
(`docs/features/preset-list-view/qa.md`). VoiceOver, macOS 15 and macOS 26 are
covered by CI only. Not built: search or filter, a picture or group badges on a
row, a keyboard or VoiceOver way to preview without applying (hover has none for
thumbnails either), a view choice per collection.

HDR merge (`docs/features/hdr-merge/`, issue #150, branch `feature/hdr-merge`):
File ▸ Merge to HDR… (⇧⌘L, also the grid's context menu after Duplicate) merges
2 to 9 selected photos of one scene into one new, tone-mapped photo: a 16-bit
Display P3 TIFF (default) or a 16-bit floating-point linear DNG (the merged
light, not tone-mapped, opening as bright as its reference; half floats because
the system's RAW decoder gives no image for 32-bit float DNGs). The command is
off only for fewer than two targets (a lone video is one), a merge running or a
sheet up; every other refusal (a video, an offline or unreadable master, a
read-only folder, frames of different sizes, a photo with its own copy, a raw
mixed with non-raw, over 9 frames, over 150 MP a frame, over half the Mac's
memory for the held frames) is shown in the sheet before anything runs, naming
the frame, with Merge off. A RAW+JPEG pair counts once, as its raw. The sheet
(`MergeSheetState` in PhotoCore, views in PhotoApp) lists the frames; clicking a
row chooses the **reference** (default: the 0 EV frame, else the first by capture
time), which names the result, decides its folder and project (written beside it,
cataloged as a new master in its project with its metadata, rating, flag, label
and an XMP sidecar when sidecars apply), is the frame everything is aligned to
and the one that wins where something moved. The folder check, the Name line
and the refusal follow the reference. **Auto-align** and **De-ghost** are check
boxes, both on at every open and never stored: with Auto-align off nothing is
measured or warped and a frame of another scene is merged, not refused; with
De-ghost off the merge is the plain exposure-weighted blend. A name is the
reference's stem plus `_HDR`, numbered (`-2`) past any file or master of the same
stem in any extension, so a TIFF and a DNG never share a sidecar and nothing is
replaced; the file is written hidden and moved into place only when complete
(FAT32 and exFAT included), and Stop, a failure or Quit leave no file and no row
(`MergeModel.waitUntilDone`, `MainActorWait`). Undo (one step, "Merge to HDR")
takes the photo out of the catalog and leaves the file; Redo puts it back
(`Catalog/MergedMasters.swift`, which also carries `editHistory.maskRasters`).
Merging the same frames again is a new photo: every file's XMP has its own
`DocumentID`; every date is the reference's capture date. Method, from published
sources only (Debevec and Malik, Granados et al. weights, Ward 2003 with Vision's
homographic registration on luminance ranks, Grosch 2006 for ghosts, Durand and
Dorsey with a guided filter for the tone map; the list is in `status.md`): linear
decodes by the decoder each raw gets (system, LibRaw, ImageIO), exposure measured
from the pixels, rendered in bands so three 24 MP raws peak near 2.8 GB. Code:
PhotoCore `Merge/` (`HDRMerger`, `MergeGhosts`, `MergeToneMap`, `MergeSelection`,
`MergeNaming`, `LinearDNGWriter`, `HDRMergeJob`), `Catalog/MergedMasters.swift`,
`Reference/MergeReference.swift`; PhotoApp `Model/MergeModel.swift` and the sheet;
`photocli merge --version N … [--format tiff|dng] [--reference N] [--no-align]
[--no-deghost]` (refused while the app has the library open; JSON has the path,
`align` and `deghost`); `photobench merge`, and `photobench generate --brackets N`
writes bracket series for the debug script (`merge sheet|reference|align|deghost|
start|stop|…`). A merged DNG chosen beside its own source raws is neither flagged
nor refused. No migration, no `PreviewCacheKey.currentPipelineVersion` bump (13),
no golden moved, no rendering of an existing photo changed. Known limits: a JPEG,
HEIC, TIFF or PNG bracket is linearized by its color profile only, so a camera's
tone curve skews the measured exposures and a strong S-curve makes de-ghosting
see still mid-tones as movement (a follow-up: recover the response curve);
where the reference sits only a few noise σ above black (a wide bracket's
darkest frame) its noise can still be read as movement (#257); no link from a
result to its frames, no "merged" mark or smart album rule; an Activity row has no Show in Library. Shipped; the owner signed off
by eye on 2026-11-22, no checks left open (`docs/features/hdr-merge/qa.md`).
Left as nits: the Photo column cuts a seven-character name beside the
Reference mark (accepted), no test asserts that an extreme reference draws no
warning, and the debug script's `print merge` goes on printing the sheet's line
after it closes. Covered by CI only: VoiceOver, macOS 15 and macOS 26.

Choose what Copy Adjustments copies (`docs/features/copy-adjustments-selective/`,
issue #243, branch `feature/copy-adjustments-selective`): Adjust ▸ Copy
Adjustments… (⇧⌘C, the grid, loupe and video loupe context menus, the Adjust
tab's ⋯ menu, the palette's toolbar item) opens a sheet (`LibraryModal
.copyAdjustments`) with a check box per Adjust tab heading and group plus Crop &
Straighten, in the tab's starting order (whatever order the tab has been given,
#436) and with its names (22 boxes; a heading's box is mixed
when only some groups are checked; Check All and Uncheck All). Crop & Straighten,
Spots and the four Lens groups start unchecked; of the rest a group is checked
when the source changed it (a group off in the source but holding values counts)
and otherwise unchecked, marked "No changes". Defaults are worked out per copy
and not remembered; Copy (Return) is off with nothing checked; Esc keeps any
earlier copy; no sheet for a video or unreadable edits (the existing warning).
The source is the editor's saved values in the loupe, else the catalog's after
pending saves. Paste Adjustments (⇧⌘V) replaces exactly the copied items'
values and on/off state (a group at its defaults in the source resets the
target's) and nothing else: masks, the stored decode, unknown operations,
unknown parameters (#396) and the camera profile reference stay the target's. One undo step, "Paste
Adjustments", videos skipped, as before. Plain Copy then Paste no longer carries
the crop or resets groups the source never changed. Lens groups paste as before
(each photo reads its own table; Color Alignment measures each); the lens frame
question counts only the masks and spots a target already has, not those the
paste brings. Spots paste only onto a photo whose mask-frame size
(`PreviewGenerator.maskFrameSize(of:)`: the oriented whole-sensor decode, no
turns or crop, nothing decoded) equals the source's, a copy from a source with
no spots included; the others keep theirs and Activity says how many and why
(size differs; size or the source's original unreadable). The crop pastes as
stored, with no remapping. The clipboard is still in the app. Code: PhotoCore
`Edits/CopyAdjustments.swift` (`CopyItem`, `CopyRow`, `CopySheetState`,
`CopiedAdjustments`, `SpotPastePlan`) and `Edits/LensFrameQuestion.swift`;
PhotoApp `Model/CopyAdjustmentsActions.swift`, `CopyAdjustmentsText.swift`,
`DebugCopyAdjustmentsCommands.swift`, `Views/CopyAdjustmentsSheet.swift`
(`AppKitCheckbox`, system check boxes). The Paste toolbar item's tooltip names
what was copied. Debug script: `copyadjust`, `copyadjust all|<item>…`,
`copyadjust sheet …`, `print copysheet|clipboard|stacks|messages`. 18 strings
added, the Spots note now says Copy Adjustments can copy them. Rulings
2026-11-20: Q1 (changed groups only), Q2 (spots with the same-size rule), Q3
(crop unchecked); 2026-11-22: design §15 DQ-1 (a second warning when a size
can't be read) and DQ-2 (the Paste tooltip). No migration, no
`PreviewCacheKey.currentPipelineVersion` bump (13), no golden moved, no
rendering changed. Known: a one-photo Spots paste reads two files inside a
write-chain step with no Stop (C6; up to about 100 ms for a cropped RW2 or ORF,
seconds on a slow card reader or share; measuring at copy time would change
DQ-1); in the grid a ⌘Z in the first instant of a paste can undo the step before
it, and ⌘Z while a several-photo Spots paste measures does too (the measuring
paste's limit from #87); a cropped Olympus, OM System or Panasonic raw is read
whole to get its size. Shipped; the owner signed off 2026-11-22 after building
the bundle on a scratch library, no checks left open
(`docs/features/copy-adjustments-selective/qa.md`; P1 to P6 were not recorded
one by one). Covered by CI only: VoiceOver, macOS 15 and macOS 26.

Import from Immich (`docs/features/immich-import/`, issue #271, branch
`feature/immich-import`): the library app's Import window takes a server as a
third source beside a card and a folder (the Source pop-up's server rows and
Add Server…; File ▸ Add / Edit / Remove Server…; View ▸ Album, Date Range…).
A connection is a name, an address and an API key; the key lives only in the
macOS Keychain (service `<bundle id>.servers`, account the connection's uuid),
the name, address and trusted-certificate fingerprint in the catalog. The
Server sheet checks the server (reachable, is Immich, version 3.2.0 or newer,
key accepted, and the five permissions `asset.read`, `asset.view`,
`asset.download`, `album.read`, `user.read`, or `all`: RI-E1 added `user.read`
so only the key's own account's photos are listed; a sheet opened from Publish
asks for others, see Publish to Immich below) and names each failure.
Browsing shows the account's images only (no video, archived, hidden, locked,
trashed or partners' photos), newest capture first, in pages as the grid
scrolls, with thumbnails fetched on demand (six at once, memory only), a scope
(All Photos or an album, with the server's counts) and an optional capture
date range. Nothing is checked on opening, Select All takes what is loaded and
not yet imported, photos already linked are marked In Library and unchecked
and skipped, an edited asset carries an Edited badge and imports its original
(never Immich's render: every request says `edited=false`). Import copies each
original to the chosen destination by the import template, downloaded to a
hidden temporary name, verified (byte count; SHA-1 against the asset's
`checksum`; assets from an external library, whose checksum is a path hash, by
size alone and counted as such: RI-E2), then the catalog's SHA-256 and the
duplicate rule, and moved into place only when complete; description and star
rating fill the library's empty values (queued to the sidecar by the existing
triggers); favorite, tags, albums, people and Immich edits are not mapped. A
Live Photo comes as its still, its video not downloaded and counted. Stop and
the quit question work as in a card import; a failed photo (deleted on the
server, corrupt, short, name the destination refuses) is counted with its
reason and the job goes on; an unreachable server or a rejected key stops it
after bounded retries and says which, keeping what verified. A busy server
(#401, owner's rulings 2026-12-22): a download answered with 408, 429 or 500 is
asked for up to 3 more times, after 2, 10 and 30 s (a `Retry-After` can lengthen
a wait, to at most 60 s). A photo still refused with 408 or 429 stops the
import. A 500 is that photo's failure and the import goes on, stopping only when
the next photo attempted also ends in 500. A `.download-<UUID>.<ext>` file a
crash left behind (the user's own, over a day old, directly in the destination)
is removed by the next server import into that folder. A photo ExifTool dies on
is imported without metadata, with no failure listed (#426, open). Known and
left (#401): a run's total waiting has no limit, and after Stop the sidebar
doesn't show what was imported until relaunch (not filed, owner's choice). One
Activity job with counts of imported, already imported, duplicates, left out and
failed.
Catalog: migration v16, tables `remoteService` (provider, name, address,
trusted fingerprint; no key) and `remoteLink` (service, remote asset id,
remote fingerprint; one link per version, deleted with the photo in
`LibraryRemoval`'s transaction; kept when a connection is removed, so
re-adding the server finds them again; a virtual copy carries none). No
product name in any stored name; the provider is a value (`immich`), so a later
source adds a row, not a table; publishing (#28, below) builds on these tables
and the connection layer. Transport (R5 to R7): `https://` by
default; plain `http://` only to a local-network host (private ranges,
loopback, link-local, `.local`, single-label names, numeric forms decoded) and
only after the person confirms the notice that the key and photos cross the
network in the clear (the window's subtitle then says "Not encrypted"); any other host is
refused. A certificate the system does not trust is never accepted silently:
the Server sheet shows its SHA-256 fingerprint and the person may trust that
one certificate; it is then the only one accepted for that server, and a
different one fails as "certificate changed" with Review Certificate…, never a
prompt in the middle of an import. There is no switch that turns checking off.
As #271 shipped, only seven allowlisted requests were ever built (GET only,
plus the one search POST; publishing added one GET and four writes, and share
links (#297) a fifth write and the keyless `GET /server/config`, below),
checked before a request exists; the key is sent only as
`x-api-key` and only to the connection's host; redirects are never followed;
no cookies, cache or credential storage; bodies and downloads are capped.
Code: PhotoCore `Remote/` (`ServerAddress`, `RemoteKeyStore`, `RemoteTrust`,
`ImmichAPI`, `RemoteHTTPSession`, `ImmichClient`, `RemoteImporter`,
`RemoteAsset`, `RemoteBrowseRules`), `Catalog/RemoteServices.swift`; PhotoUI
`Import/ServerSource.swift`, `ServerSheet.swift`, `ServerText.swift` and the
Import window's server states; PhotoApp `DebugServerCommands.swift`;
`Sources/PhotoFixtures/FakeImmichServer.swift` (an Immich in the test
process; since #402 neither it nor the script commands are in a release
bundle). The library app's `Support/Info.plist` has `NSAppTransportSecurity`
▸ `NSAllowsLocalNetworking` and `NSLocalNetworkUsageDescription`; the
standalone importer has neither and no path to the server code, which it still
links (R24; AC16 reads "no path to the connection code", RI-E3; #273). A test launch (`--debug-script`, another bundle
identifier, no bundle) uses an in-memory key store, never the Keychain. About
and the user guide say the About window contacts nothing and the app contacts
only a server the person adds. Project reuse (owner finding O1, DQ-12, 2026-11-24):
the Project name field starts as "‹server name› - ‹scope›" (the album's name or
All Photos), and a server import adds to the oldest project whose name is
exactly the field's cleaned text (case counts, canonically equal Unicode is
equal, spaces already collapsed, an empty field is the server's address), else
makes one, chosen when the first photo verifies (so an import that brings
nothing touches no project); a reused project keeps its original source folder,
each import is still its own `importRun`, and an album keeps its own project
because its name differs. A note under the field, "Adds to the existing project
with this name.", shows while the name matches and Add to is New Project (DQ-13;
the field is stacked, label above, DQ-14; set to an existing project the field
goes). Card and folder imports are unchanged and still always make a new
project (`createProject`). The consequence: a RAW and a JPEG of one stem that
arrive in two imports of one scope now land in one project and pair by the
library's own rule (before, two projects, never paired); the RAW's values win
and the server's rating and description only fill empties. Renaming a server
changes the default name, so its next import makes a new project. Code:
`Catalog.projectForImport`, `RemoteProjectName` (`Remote/RemoteBrowseRules.swift`),
`RemoteImporter.makeTarget`. No `PreviewCacheKey.currentPipelineVersion` bump
(13), no golden moved, no rendering changed, no new package (Foundation's
`URLSession` and the Security framework). Debug script: `import server …`
(`fake start`, `add`, `sheet …`, `album`, `dates`, `scroll`, `stop`, `project`,
`print`), `import grid`; `photocli` has no server access. Rulings: the owner's
2026-11-23 defaults for Q1 to Q11 (minimum 3.2.0; local-network http after a
confirmation; per-certificate trust with no off switch; no Immich in the
standalone importer), RI-E1 to RI-E3, the designer's DQ-1 to DQ-14 (design.md
§14 and §15), and the held decisions the owner ruled on 2026-11-24: Tailscale's
100.64.0.0/10 and MagicDNS names stay non-local (plain http to them is refused,
use https), the fake test server stays linked into the app (C10; superseded by
#402 on 2026-12-22: only the development bundle links it, where only a scripted
launch starts it, on 127.0.0.1, and the release bundle has none), and the
Info.plist permission text stays plain English outside the String Catalog (the
catalog compiler writes only `Localizable.strings`). Known and left: downloads
are one at a time; the check runs in the sheet and again when the saved server
becomes the source; the project note can lag when another path makes a project
between opening the window and Import (the import is right either way);
"Imported 0 photos" in the window after a run that found only duplicates
(Activity says it right); a ⌘Q with a sheet up is ignored by AppKit for every
sheet in the app, the Server sheet included (#276); the debug script cannot
open the certificate page by itself; a compressed answer is refused at its head
(`Accept-Encoding: identity`, any other `Content-Encoding` ends `.malformed`), but
URLSession can decode before the head reaches the app: about 1 MiB of gzip with no
`Content-Type` (or `text/plain`), its body sent after its head, became 0.16 to 2.5
GB (12 to 28 MB with `application/json`), and a response head is unbounded until
the 30 s request timeout; both are URLSession behavior accepted by the owner on
2026-11-24, with a transport that never decodes left to #279. Follow-ups: #273,
#274 (a preview test that flakes), #275, #276, #279. Shipped; the owner signed off 2026-11-24 at ce3b75e after
checking P1 to P8 and P14 by hand (sheet size and the certificate page, trusting
a certificate, Remove Server three ways, alert keys and a real outage, keyboard,
toolbar at 900 pt, the Keychain prompt, ⌘Q with the sheet up, the Project name
field), no checks left open (`docs/features/immich-import/qa.md`). Covered by CI
only: VoiceOver, macOS 15 and macOS 26.

Gain-map photos shown SDR (`docs/features/heic-exposure-bright/`, bug fix, issue
#277, branch `bug/heic-exposure-bright`): on an extended-range display the loupe
showed an iPhone gain-map HEIC's HDR rendition (0.86 stops brighter by mean
luminance on the owner's file, mid-tones and shadows too) while live frames,
previews and exports were SDR, so the picture jumped on every slider release. A
gain map alone is no longer HDR content (the owner's ruling RI-1, 2026-11-24):
`decodeHDR` makes no HDR rendition for a non-raw file without HLG or PQ encoding
(`PreviewGenerator.hasHDREncoding`), so the loupe and comparison panes show the
SDR rendition, with no HDR badge, at fit, at 100% and after a release.
Floating-point DNGs and HLG or PQ images, with or without a gain map, keep their
HDR rendition; camera raws stay SDR. View ▸ Show / Hide HDR Highlights was
unchanged (renamed Show / Hide HDR by #282). No `PreviewCacheKey.currentPipelineVersion` bump (13), no golden
moved, previews and exports render as before. The opt-in real-file test is
`HEIC_GAINMAP_SAMPLE=path/to/IMG.HEIC swift test --filter
GainMapRenditionTests` (the owner's file is never committed). HDR editing of
gain-map photos came with #282 (below), as a choice per photo; a photo without it
still shows SDR as here. Known: HLG HEICs still jump on release and their fitted
render is darker than their 100% render (about 1.6 stops on synthetic files; no
real file measured; #283); HDR photos show SDR while a slider is held, as before
this fix. Shipped; the owner signed off 2026-11-24 at 53a496b, no check named as
left open (P1 to P5 were not recorded one by one,
`docs/features/heic-exposure-bright/qa.md`). Covered by CI only: VoiceOver,
macOS 15 and macOS 26.

Gain-map photos in HDR (`docs/features/gain-map-hdr-editing/`, issue #282,
branch `feature/gain-map-hdr-editing`; spike `docs/features/gain-map-hdr/`): a
HEIC or JPEG (Ultra HDR included) with a gain map macOS reads, not a raw, HLG or
PQ, has an HDR choice, off by default: the **HDR** check box after Original in
the Adjust tab and Adjust ▸ Turn On / Off HDR (macOS 26 or later). It is one
`hdr` operation in the edit stack (no group), left out of the render hash, with a
copy in `version.hdr` (migration v17) written with every stack: one undo step and
History entry, a History revert restores the entry's value, Reset All turns it
off, presets and Copy and Paste Adjustments never carry or change it, a virtual
copy starts with the original's, each file of a RAW+JPEG pair has its own. The
check box and menu item can't change it while the original is offline, while
comparing or while cropping. With it on, the loupe, review and each comparison
pane show the HDR version: the edited SDR render with the file's gain map applied
last, taken through Distortion, spots and the crop, so every adjustment works in
HDR and keeps each point's brightening; live frames (fit and 100%), settled
renders, mask overlay, crop session and Show Original are HDR, with at most one
SDR-to-HDR change on arrival; sharpening and fringe maps and the Pixel Magnifier
stay SDR. The picture is fitted to what the display allows by the gain map's own
rule and follows it; on a screen that allows less than the photo needs the first
HDR photo may change once more about 1.5 s later (accepted by the owner; the
allowance is remembered per screen for the run). The caption says **HDR** or
**SDR**, with the reason when HDR can't be shown (HDR Hidden, No HDR Display,
HDR Failed, Offline); View ▸ Show / Hide HDR still wins and keeps the choices.
The histogram describes the whole HDR version on a fixed +3 stop axis (the Tone
Curve's stays SDR). Thumbnails, cached previews, exports, `photocli render` and
automatic measurements are SDR, byte for byte the same with the choice on or off;
the Export sheet says how many photos have HDR on (exports can carry HDR since
#286, below, when Include HDR is on). `photocli develop --set
hdr.on=true|false` (refused for a file without a gain map or an unreadable
original). HLG, PQ and floating-point DNG photos behave as before. In narrow
windows the loupe caption drops items in a fixed order
(`Browser/LoupeCaptionLevels.swift`), never widening the column or dropping the
version badge or Offline. Core Image takes an Apple gain map's headroom from the
receiving image's Apple maker dictionary, so `GainMap` sets the file's on the
picture it brightens. Code: PhotoCore `Preview/GainMap.swift`,
`Preview/HDRVersionStatus.swift`, `Edits/HDRChoice.swift`,
`Edits/HDRHistogram.swift`; PhotoApp the loupe, comparison and inspector views
and `Model/HDRText.swift`. Opt-in real-file tests: `GAINMAP_SAMPLES=a.HEIC:b.HEIC
swift test --filter "GainMapAdjustmentTests/everyAdjustmentOnRealFiles"` and
`GAINMAP_TIMING=a.HEIC swift test --filter GainMapTimingTests` (the owner's files,
never committed; all three carry both ISO and Apple maps, so Apple-only was
checked on copies with the ISO map hidden, accepted by the owner 2026-11-25).
Debug script: `hdr display <h>|sdr|flat|system`, `hdr fail on|off`, `adjust hdr
on|off`, `print hdr`, `panes`. No `PreviewCacheKey.currentPipelineVersion` bump
(13), no golden moved, no new package. Known and left: comparison captions
overflow narrow windows (older, less than before); a rating can be clipped by a
map badge beside Offline at the minimum width (#291); a long file name cuts
"copy" off the narrowest window title (#292); a photo that goes offline while
open keeps its Adjust tab, so Undo, History and Reset All still act on the
choice, and one opened offline needs reopening (#290); Show / Hide HDR and a
display move return a zoomed loupe to 100% (older). Not built here: HDR export
(#286, shipped since: below), a strength control (#288), background HDR
suppression (#287). Shipped;
the owner signed off 2026-11-25 at 84791f7, no check named as left open (P1 to
P6 were not recorded one by one, `docs/features/gain-map-hdr-editing/qa.md`).
VoiceOver and macOS 26 are left to CI; nothing checks macOS 15.

Publish to Immich (`docs/features/publishing-engine/`, issue #28, branch
`feature/publishing-engine`): File ▸ Publish… (⌥⌘E; the toolbar's Publish and a
photo's context menu; the library app only, not the standalone importer or
`photocli`) uploads the selected photos, or the loupe's, to one saved Immich
server per run, rendered as an export with `ExportSettings` unchanged (the
sheet's File Settings or an export preset, always SDR, the naming setting's
file name). Targets: videos left out and counted (Export takes them since #368;
Publish does not), a RAW+JPEG pair
once from its RAW, each virtual copy on its own, an offline original failing
that photo only. The sheet chooses the server (Add Server… and Edit open the
shared Server sheet), an album (none, new, or one of the account's own),
Timeline or Archive (set by the upload; a stacked original leaves the timeline
with an archived edit), Stack with original (on), Edit Folder Map…, Check
Originals, and a description for the run that replaces each file's without
changing the library; it remembers settings, album, visibility and stacking per
server, not the description. Since #401
(`docs/features/audit-smaller-integrity/`):
- A run uses only what the sheet showed when Publish was pressed: photos,
  destination, choices, description, share link and folder map (for Apple Photos
  too). Choosing another destination while a Publish is being checked gives it
  up.
- The sheet's saves (folder map, remembered choices, a made album, export
  presets) are made in order with the window's other writes, and a failed one is
  said in Activity. A Publish waiting on a folder map that fails to save
  publishes nothing and the sheet says so.
- The form is off, with Cancel on, until the server's saved choices are loaded.
- Saved choices or a folder map that can't be read, damaged ones included, show
  a line with **Try Again** and are never written over. Until it works, the
  folder map can't be edited, Publish and Check Originals are off while Stack
  with original is on, and a run remembers neither its choices nor a new album.

Known limits of these (accepted at sign-off or left as built):
- After a failed read the form shows first-run choices and Export's current file
  settings, which may differ from the saved ones, location included. The line
  asks for a check, and publishing needs stacking turned off.
- Damaged settings stay damaged: stacking is possible again only after the
  server is removed and added again, which drops what was saved for it.
- A single damaged value inside readable choices reads as its default.
- A failed save from the sheet clears the window's Undo and Redo, as any failed
  save does (#399).

Only the file, its name, capture date and
visibility are uploaded; with no date in the file (Copyright and contact only,
None) the capture's wall-clock time is sent labelled UTC. Ratings, flags and
labels are never sent. An original is the asset the photo was imported from (a
copy takes its original's link, then the pair partner's; only one is tried),
else one found by the folder map (this Mac's folder to the server's path,
longest folder first, matched by volume identity, NFC and NFD, case counts,
same byte size); only the account's own image assets that are not trashed,
hidden, locked or published by this library qualify, and a photo with none is
published unstacked with the reason. The edit becomes the primary of the
original's stack: Immich replaces the stack it joins (the create names the
current primary, one stack at a time per original, the last edit in grid order
on top), and members in its trash drop out, except a trashed primary, which the
create must name. Every accepted upload is recorded at once (migration v18:
`remotePublication`, and `remotePublishSettings` for the remembered choices and
folder map, removed with the server; records survive removing the server and
apply again at the same address, and go with a photo removed from the library).
Photos already published to that server are asked about once, Skip (default) or
New Copy; there is no Replace. A file the server already has is reported as
already on the server and filed and stacked only if it can be read and is
neither trashed nor hidden. The Import window shows published assets In Library.
The run is one background Activity job (one publish at a time, Stop, File ▸ Stop
Publishing ⌘., the quit question, not on the undo stack); each photo's album and
stack follow its upload; a fully sent upload is waited on for up to 10 s when a
run ends, others are cancelled at once. An upload with no answer by then is
looked for by the next publish (#400, below). Temporary faults are retried; a rejected
key, changed certificate, missing permission or unreachable server stops the
run; a lost album create never makes a second album. Results (Show Results…,
File ▸ Publish Results…) list every failed, unfinished and unstacked photo;
Retry Failed repeats only unfinished steps with the run's choices, covers
unreached photos only after a fault, is called off with nothing changed by a
Stop during its server check, and lasts until quit. Keys: a sheet opened from
Publish needs only `asset.upload` and `asset.read` (an album adds `album.read`
and `albumAsset.create`, a new one `album.create`; stacking `user.read` and
`stack.create`; a missing one is named under its option), a local `http://`
server's consent covers publishing and the sheet says Not encrypted, and Edit
Server… warns when a new address would leave publish records or import links
behind (#300). The allowlist gained `GET /assets/{id}` and four writes
(upload, create album, add to album, create stack); share links (#297, below)
added the fifth and last, create a shared link, and one read sent without the
key, `GET /server/config`. So `RemoteRequestAllowlist.writes` is exactly five,
and nothing updates or deletes.
Rendered files go in a per-launch folder under the system's temporary folder,
held by a lock, and are removed when the run ends; originals and sidecars are
never written. Import changed with it: every saved key is read with its
server's row under a per-account gate (`RemoteKeyGate`), the Import window
follows a server saved again from Publish (a rename in place, a new address or
certificate chosen afresh, a running import finishing first), and a Server sheet
behind the saved server, key field empty, saves nothing and closes. Code:
PhotoCore `Remote/` (`ImmichPublishing`, `PublishJob`, `PublishRun`,
`PublishRetry`, `PublishOriginals`, `PublishSettings`,
`PublishTemporaryFolders`, `PublishCheckRecovery`, `RemoteKeyPairing`,
`RemoteServerChecks`), `Catalog/RemotePublications.swift`; PhotoApp
`Model/PublishModel.swift`, `PublishText.swift`,
`DebugPublishCommands.swift`, `Views/PublishSheet.swift`,
`PublishResultsSheet.swift`; Export's settings state and form are shared with
the publish sheet. Debug script: `publish …`. The opt-in `PublishLiveTests`
(`PUBLISH_LIVE_SERVER`, `PUBLISH_LIVE_KEY_FILE`) runs against a throwaway
Immich; behavior was checked live on 3.2.0 and 3.4.2 with synthetic data. No
`PreviewCacheKey.currentPipelineVersion` bump (13), no golden moved, no
rendering changed, no new package. Known and left: the Keychain item doesn't
record the address its key was saved for, so a copy of a library, a second app
process or a failed rollback can send a new key to a previous address (#303);
an unchanged photo with a caption or capture time may export to different bytes
after a relaunch, so New Copy adds a second copy (#302); unfinished album and
stack steps are not kept after quitting; after its own Server sheet is cancelled the publish sheet
can keep an earlier check when the address was changed in the import window
(Publish still uses the saved one); a key changed alone in the import window
isn't noticed by an open sheet; a name-only Save whose catalog write fails says
nothing; a Server sheet or Remove alert already up when a run starts isn't
checked again, and removing doesn't stop a use of the key under way. Shipped;
the owner signed off 2026-11-26 at e73cb45 and published to their own server
(AC17), no check named as left open (P1 to P6 and P8 were not recorded one by
one, `docs/features/publishing-engine/qa.md`). Covered by CI only: VoiceOver,
macOS 15 and macOS 26.

Interrupted publishes and catalog read errors (`docs/features/publish-run-journal/`,
issue #400, branch `bug/publish-run-journal`): each upload is written to the
catalog before it is sent (migration v19, `remoteUploadAttempt`; if it can't be
written, the file isn't sent) and cleared when its answer is recorded, or when
the server refuses the file outright. After a crash, a quit, a lost connection
or a failed record, the next publish or Retry Failed of that photo first looks
for the file on the server, in the key's own account only, and doesn't send it
again if it is there; it is recorded, filed and stacked. When the server can't
tell, nothing is sent and the results say why (Retry Failed). A key without
`user.read` publishes normally, but a photo with an interrupted upload is held
if a file with its checksum is listed, until the key has that permission. If the
picture was edited, or the size, format or quality changed, since, it is sent as
a new photo without the Skip or New Copy question. If only the Metadata setting
or other details (title, caption, keywords, Timeline or Archive) changed, the
server's copy is kept as sent and nothing is sent: Publish Results ("Already
There, Left as Sent"), Activity and the user guide say so, including that a
location may still be on the server and how to replace the copy (delete it in
Immich, then publish again with New Copy). Edit Server… counts unanswered
uploads in its new-address warning. For Immich and Apple Photos alike, a catalog
that can't be read is reported as a read error, never as "removed from the
library", and nothing is sent for those photos. There is no resume offer
(owner's ruling 2026-12-22: never repeat an upload). The allowlist is unchanged:
the lookup is the existing search request, a new use of it that the owner
approved. Code: PhotoCore `Remote/` (`PublishJob`, `ImmichPublishing`),
`PublishCatalogReads`; tests in `PublishInterruptionTests` and
`PublishLookupTextTests`.
Known limits: the lookup covers about 26 hours either side of the photo's date,
so a file whose date was changed on the server, or that was moved to the locked
folder, is sent again, as can one the server is still taking in (identical bytes
are still answered as a duplicate); a server or proxy that stores a file and then
refuses it would get it again; a photo is not sent, and Retry Failed can't get
past it, when more than 50,000 photos are dated within about an hour of it, or
when a lookup reaches 500 search requests (about 100,000 photos within two or
three hours of its date); each upload costs about 5 ms more; with stacking off, a
publish to a server answering 503 takes about 14.5 s to stop (about 7 s before);
an upload written while the key lacked `user.read` is looked for on every later
publish of that photo until the server has it; Apple Photos still has its own
lost-answer window (below), since add-only access can't ask Photos; a damaged
row is reported with a code-like error name. (The publish sheet's saved choices
and folder map no longer fail to read silently: #401, see Publish to Immich.)
Shipped, checks pending: not run are the lookup against a real Immich server,
and replacing a kept copy there (delete it, publish with New Copy and a stricter
Metadata setting, confirm no location). A real power cut and two real accounts
on one server are also untried. The owner signed off 2026-12-22 after being given
the hand check of Publish Results, with no result for each item
(`docs/features/publish-run-journal/qa.md`).

Export gain-map photos in HDR (`docs/features/gain-map-hdr-export/`, issue
#286, branch `feature/gain-map-hdr-export`; spike
`docs/features/gain-map-hdr-writing/`): the Export sheet has **Include HDR**,
last under File Type, off by default (macOS 26 or later; earlier it is absent
and a stored or preset value counts as off). With it on, each photo whose HDR
choice is on is written as one JPEG: the SDR export's compressed picture and
color profile byte for byte, plus a gain map in the form macOS writes: ISO
21496-1 where Core Image writes it (macOS 27.2.1), and where it writes none
(macOS 26.7.2) Core Image's XMP gain-map metadata only, with no ISO data (owner,
ruling 17). The XMP-only form is read back by macOS 26 on CI; apps outside
Apple's will probably show it in SDR (untested; the user guide says so, and
nothing in the app does). The choice goes by the content of Core Image's file,
never the macOS version; half the ISO data, or neither form, fails the photo.
Every other photo is
written as with the setting off (a RAW+JPEG pair, exported from its raw, is
SDR). The file's HDR version is the edited photo's at full brightness, whatever
the display or View ▸ Hide HDR: the gain map follows Distortion, spots, turns,
Straighten, crop and resizing, output sharpening applies to it, a watermark is
not brightened, and the file states the original's headroom. A file with only
Apple's kind of map can show up to about 0.07 stops brighter than the loupe on a
display between SDR and the photo's headroom (owner, RI-E1). Quality sets the
SDR picture only; the gain map stays at metadata None. Only sRGB and Display P3
(a product choice): with TIFF, Adobe RGB or ProPhoto RGB the box is dimmed,
keeps its value, the export is SDR, and the sheet and `photocli` say why. A line
in the sheet's header says how many photos will be written in HDR and SDR. A
photo that should be HDR and can't be fails with its reason in Activity and is
never written in SDR instead. The setting is saved in export presets (older ones
load off; default settings encode as before). `photocli export` honors it and
prints an `hdr` object (`requested`, `written`, `files`, and `sdrReason` with a
`message` when ruled out); `photocli render` stays SDR. Publishing stays SDR: no
check box there, a line says a preset's setting applies to Export only, a server
never published to starts with it off, and the publish record's picture and
metadata digests ignore it. Writing: the app encodes today's export in memory,
takes the gain map from a JPEG Core Image makes of the same pictures, attaches
it with our own code (`Export/GainMapAttachment.swift`), writes the result once
to the hidden name (exclusive create) and moves it into place, never reading
back from the destination (security review L1). Before attaching, the export
checks the gain map picture in both forms (AC19): only its one description (an
ISO segment of at most 256 bytes, content not read, or one XMP packet that
`Export/GainMapXMP.swift` accepts: ASCII, the listed gain-map and pixel-format
properties only), color profile and coding segments, one scan with nothing after
its end, and two things Core Image writes at some sizes, each checked exactly:
its restart-marker table (`AROT`, from 3,000,000 pixels) and its plain JFIF
header (pictures a few pixels across, RI-E4). Anything else fails the photo
(`hdrFailed`), so a macOS release that writes something more, XMP beside ISO
data included, fails those HDR exports until the app is updated (Include HDR off
still exports). Both extras were measured on macOS 27.2.1 only. A change to the
writer needs a test at real size: builds of this branch once failed every HDR
export of 3,000,000 pixels or more while the small-picture tests passed (QA Q9).
Metadata: the file holds the SDR
export's fields, but macOS's ImageIO, Core Image and Spotlight may not report
some that came from the original's IPTC (place names, headline, credit, source,
instructions, category, supplemental categories, urgency, job identifier,
caption writer, subject code, genre, and the IPTC dates ImageIO derives; in the
cases measured, when the file also had an XMP packet of library fields), ImageIO
reports no `{JFIF}` entry and Core Image no `{JPEG}` one, and after reading the
file's properties macOS 27.2.1 reports it as HEIC (owner, RI-E3 and Q7: accept
and document; the capture date reads; ExifTool read the fields QA checked). On
macOS 26 ImageIO may also report a `Headroom` property the SDR export lacks
(owner, ruling 18; the tests allow it in the XMP-only form only).
`HDRExportJobTests` pins exactly what is missing, measured on macOS 27.2.1 with
synthetic or ExifTool-tagged originals only; the pins matched on macOS 26.7.2 on
CI. A release that reads differently is a requirements question, not a reason to
loosen them on 27. Code: PhotoCore `Export/HDRExport.swift` (`HDRExportRule`,
`HDRExportNotice`), `Export/GainMapAttachment.swift`, `ExportRenderer`,
`ExportJob`. Debug script: `export set
hdr=on|off`, `export hdrfail on|nogainmap|off`, `publish preset apply <name>`.
Opt-in: `ULTRAHDR_SAMPLE=path.jpg swift test --filter HDRExportFidelityTests`.
No migration, no `PreviewCacheKey.currentPipelineVersion` bump (13), no golden
moved, no rendering of an existing stack changed, no new package. Known: an HDR
photo takes more time, memory and file size than its SDR export (the writing
spike measured 0.17 s against 0.09 s and about 200 MB more for 12.5 MP with
macOS writing the whole file, and a 19% larger file attached by hand; the time
and memory of the app's own writing were not measured); no agent exported a real
iPhone file (one public Ultra HDR sample was the real photo used); a few edited
photos (grain; crop with Straighten) can render a few levels differently from
run to run, in SDR exports too (#321, seen on `develop` as well); one HDR export
on CI (macOS 26.7.2) failed once with "no usable gain map" for a file that had
just exported, unexplained and not reproduced (#320); some rotated HEICs export
cropped with a black band, in SDR too (#316, older); IPTC a gain-map JPEG
original holds only in its IPTC block reaches no export (#317, older). Not
built: HDR publishing (#312), HEIC output (#313), HDR export of HLG, PQ or
floating-point DNG photos (#314), HDR TIFF, writing gain-map data ourselves
(ISO 21496-1 where macOS writes none), Adobe Ultra HDR or Apple-style gain map
metadata beyond what macOS writes. Shipped; the owner signed off 2026-11-29 at
f50607d and then reported the look check (AC15) and the viewer check (AC18)
done, naming no viewers, files or per-step results; those were about files with
ISO data, which the later build writes byte for byte on macOS 27.2.1 (apart from
IPTC record order, #302, and #321). After the macOS 26 fixes the owner signed
off again 2026-11-29 at 493bdeb (code 0930a91) with a pasted comparison showing
six files the same between two builds' export folders; their names are the
sample set's, so it does not show any iPhone photo was exported, and the check
for the owner's own large photos (P5) was not reported. The optional checks P3
and P4 were not reported; no check was named as open
(`docs/features/gain-map-hdr-export/qa.md`). VoiceOver and macOS 26 are covered
by CI only, and no viewer has been tried with an XMP-only file; nothing checks
macOS 15.

Immich share links (`docs/features/publish-share-links/`, issue #297, branch
`feature/publish-share-links`; PRD in the issue): the publish sheet has a Share
Link section with **Create share link**, off every time the sheet opens and
never remembered. With it on, the sheet says what the link exposes (an album
link opens the whole album, earlier runs' photos and photos added some other
way included; a link without an album only this run's photos), that anyone with
the link can open it and that the app can't turn a link off or delete it; for an
existing album, "Links made earlier for this album stay as they are. This makes
a new one." Choices: **Show metadata** (off at first; it includes location),
**Allow download** (available only with metadata shown, as Immich forces
download off otherwise), **Expires** (Never, 1 hour, 1 day, 7 days or 30 days
from when the link is made) and an optional password typed twice. Show metadata
and Allow download are remembered per server in the existing
`remotePublishSettings` JSON (no migration); the option, expiry and password
never are. A key without `sharedLink.create` is named under the option and
Publish stays dimmed. The run makes one link after every photo's steps, only if
it completed (no Stop, no fault) and at least one photo finished: an album link
when it files into an album, else a link to the run's photos on the server
(uploads and files the server already had, not photos skipped as already
published). The create body always sends `allowUpload` false and never a slug
or description; the expiry and password go only when given. The address is
`<base>/share/<key>`, the base being the server's external domain from
`GET /server/config` (sent without the key), else the saved address (its path
kept); a local-network or `http://` base gets "works only on that network" (and
not encrypted for `http://`), an `http://` external domain "It isn't encrypted".
The results' Share Link section shows where the link points, never the address,
and **Copy Link** (also File ▸ Copy Share Link, for the run that ended last)
copies it with the concealed pasteboard marker (`org.nspasteboard.ConcealedType`;
Universal Clipboard is allowed, R16-5). The link's key and address and the
password live only in memory until quit, and are never written to the catalog,
preferences, the Keychain, logs, Activity or debug output (searched by QA); the
answer's echo of the password is not read. A link is never read, changed or
removed. When none is made the results say why: publishing stopped (a Stop or a
fault), no photo published, or (an album run) no photo added to the album, or
the server's refusal with its reason; then **Create Link…** opens a page that
makes the same kind of link with the sheet's choices and the password typed
again, only for runs that had the option on, for photos not yet in a link made
this session (also the retried photos of a link-to-photos run, **Create Link
for ‹n› More Photos…**). A lost answer, or a 429 or 502 to 504, is "may have
been made": the create is sent once and never again by itself, and the results
offer **Create Another Link…** and say to check Immich. While a link is being
made the page's Cancel reads Close, closing doesn't stop the request, the
results show **Making the share link…** and Retry Failed waits. After a Retry
Failed that publishes or files photos and leaves Create Link… offered, the
"stopped", "no photo published" and "not added to the album" lines go from the
results and Activity (R16-7). Code: PhotoCore `Remote/ShareLinks.swift`
(`ShareLinkBody`, `ShareLinkAddress`, `ShareLinkPassword`, `ShareLinkMaker`,
`ShareLinkForm`, `ShareLinkCreations`), `ImmichEndpoint` (`serverConfig`,
`createSharedLink`), `PublishJob`, `PublishRun`; PhotoApp
`Views/ShareLinkViews.swift`, `PublishModel`, `PublishText`; tests in
`ShareLinkTests.swift`. Debug script: `publish link …`, `publish results
link|copy`, `publish menucopy`, `publish linkpage …`, `import server fake fault
domain|holdlink`, `import server fake links`. No migration, no
`PreviewCacheKey.currentPipelineVersion` bump (13), no golden moved, no new
package. Known and left: `GET /server/config` is deprecated since Immich 3.2.0
and its declared replacement (`GET /public/config`) has no external domain on
3.2.0 or 3.4.2, so if Immich removes it links fall back to the saved address
(owner: no follow-up filed); the Immich behavior was read from its source at
both tags, and the live check on throwaway 3.2.0 and 3.4.2 servers (AC17) was
listed for the owner but not reported; the job holds the password until the run
ends, a moment after the create; a Stop during the link step leaves the run
completed, affecting only the link. Shipped; the owner signed off 2026-11-30 at
8dd9bbe, no check named as left open (P1 to P11 were not recorded one by one,
`docs/features/publish-share-links/qa.md`). VoiceOver and macOS 26 are covered
by CI only; nothing checks macOS 15.

Publish Results opens by itself for a run that made a share link
(`docs/features/publish-results-on-link/`, issue #326, branch
`feature/publish-results-on-link`; PRD in the issue): when a run ends with a
link made, the same Publish Results sheet File ▸ Publish Results… shows (Share
Link first, Copy Link, Done) comes up on the library window, so the link is in
front of the person. This supersedes publishing-engine P9's "no alert at the end"
and share-links design §6.1 for those runs only; every other ending (no option,
a Stop or fault, no photo published, none filed, a refused, failed or possibly
lost link) and every Retry Failed still posts to Activity only, and the results
are reached from Show Results… or File ▸ Publish Results…. Every link-making
run opens it, not the first only (owner, Q1); nothing is remembered and there
is no don't-show-again choice. "Made a link" is decided by the ending adding a
made link to the run as stored (`PublishResultsRequest.endAddedLink`), which is
why a Retry Failed on a run that already has a link doesn't reopen it. If a
modal is up the sheet waits for the window and opens when the modal closes: an
Export, Publish, Server or other SwiftUI sheet, an alert or open panel
(`WindowModal`), the preset manager and a preset report waiting (the report
opens first), and the ⌘K keywords popover; none is dismissed and typed text is
kept. A newer run's sheet replaces a waiting one (the older stays in the Run
pop-up). The run's ending never activates the app, orders or restores the
window, notifies, bounces the Dock or touches the pasteboard (a test reads the
opening path's source for each call): with the app in the background, or hidden
(⌘H, counted as having its window), or the window minimized, the sheet is held
and is on the window when the person brings it back. With no library window
open nothing opens and nothing is queued; the results are still reached from
Activity and the menu. The Activity message stays, as do File ▸ Copy Share Link
and Copy Link; the link is never copied automatically and no key or address
reaches the Activity text, logs or debug output (searched by QA, 0 matches).
Closing the sheet leaves the run and its link; reopening works. The sheet, its
content and the strings are unchanged (no new string). Code: PhotoCore
`Remote/PublishResultsRequest.swift` (the rules, no AppKit), PhotoApp
`Model/LibraryModal.swift`, `PublishModel.finish`, `LibraryWindowObserver`
(`didEndSheetNotification`), `KeywordActions.endKeywordEntry`; tests
`PublishResultsRequestTests`, `LibraryModalTests` (PhotoApp has no test target,
so the wiring is checked by reading the source and by the scripts). Debug script:
`publish opening`, `publish window miniaturize|deminiaturize|hide|show|hideapp|
unhideapp|alert|endalert`, `publish pasteboard`, `preset close manager`. No
migration, no `PreviewCacheKey.currentPipelineVersion` bump (13), no golden
moved, no package, no request added. Known and left: a window full screen on
its own Space while the person is on another Space was reasoned from the API
(a window on another Space stays ordered in, so it should count as having its
window) and not observed, by script or by a person; if it fails the fix is one
more term in `PublishResultsRequest.hasWindow`. Not observable by script: the
Dock bounce or thumbnail, real typing in a covered sheet, a sidebar rename or
search field with the app in front (kept in the scripted check, where the
window is never key), and the look of Done as the accent-filled default. A
rating digit typed just as the sheet comes up goes to the sheet (design §4). The
Publish sheet can't be up when a run ends (a new publish is refused while one
runs), so AC7 is covered by the shared rule and a unit test only. Shipped; the
owner signed off 2026-12-02 at 3e2745c, no check named as left open (the
checks for a person, P1 to P8, were not recorded one by one,
`docs/features/publish-results-on-link/qa.md`). VoiceOver and macOS 26 are
covered by CI only; nothing checks macOS 15.

Publish to Apple Photos (`docs/features/publish-apple-photos/`, issue #299,
branch `feature/publish-apple-photos`; PRD in the issue; spike #333): the same
File ▸ Publish… sheet has a **Destination** pop-up (it was Server): Apple Photos
first, then the saved Immich servers, Add Server…. A run goes to one destination;
the library app only, not the standalone importer or `photocli`. The header names
the destination ("Publish ‹n› Photos to Apple Photos" or to “‹name›”, for Immich
too); the "No saved server" state is gone because Apple Photos is always a
choice. Targets and rendering are Export's, as for Immich (`ExportSettings`
unchanged, always SDR, the naming setting's file name, videos left out and
counted, a RAW+JPEG pair once from its RAW, each virtual copy on its own, an
offline original failing that photo only). Each file is added to the System Photo
Library as a new photo, one at a time in grid order. Access is add-only
(`.addOnly`): nothing already in Photos is read, changed or deleted, no album is
made or filled, there is no Replace, and the app sets no title, caption,
keywords, rating, flag, label, favorite or location; metadata reaches Photos only
through the rendered file at the chosen level (the Files caption says what the
file carries). The permission is asked at the first Publish to Apple Photos, never
at launch or on opening the sheet. Not asked, denied, restricted and authorized
are handled: denied and restricted stop the run before anything is rendered, name
the state and offer Open System Settings…, Check Again (**Still turned off.** or
**Still restricted.** when nothing changed) and, in a disclosure, a `tccutil
reset Photos <bundle id>` line with Copy Command for a stale grant; Publish is
dimmed while access is off, and the sheet notices access turned on in System
Settings without a button. A Skip or New Copy answer re-reads access and starts
nothing if it is off, and the job reads it again before rendering. Dates: at All
and All except location the file's own date is used and none is set; at
Copyright and contact only and None the asset's creation date is set from the
capture date, the exact moment when the capture's time-zone offset is known,
else #28's rule (the wall-clock time labelled UTC), so a photo with no offset
may show shifted by the Mac's time zone in Photos (checked by the owner, P4).
Records: every added photo is recorded the moment Photos accepts it, in
`remotePublication` with provider `applePhotos`, the fixed address
`photos:system-library`, no service and the asset's local identifier (an add
Photos accepted with no identifier is recorded as `unidentified:<uuid>` and
counts as added); no migration, and every reader of the table filters by
provider and address, so the Import window's marks and a server's address
handling never see these. They go with a photo removed from the library; nothing
else deletes a row. Photos already published (any with an Apple Photos record,
edited since or not, since the render digest holds export settings and the
pipeline version and Photos has no duplicate check) are asked about once, Skip
(default) or New Copy; the wording says "published before", never "in Photos",
because a deleted photo and a restored or switched library look the same to the
app. Immich's records and Apple Photos' are separate. Photos' errors: access
off, restricted, the library offline and a switched System Photo Library stop
the run; no space and an invalid file fail that photo; an interrupted add is
retried a bounded number of times, then fails the photo. The run is one
background Activity job (**Publish to Apple Photos**; one publish at a time
across destinations, Stop, File ▸ Stop Publishing, the quit question, not on the
undo stack), Publish Results… lists every failed and unfinished photo, and Retry
Failed repeats only unfinished ones with the run's choices, checking access
first. Remembered per destination: file settings or preset and the last
destination (`publish.lastServer` takes `photo-library`, and
`publish.photoLibrary.choices`, in preferences, saved when a run starts); the
Skip or New Copy answer is asked every run. Rendered files go in the per-launch
temporary folder (as for Immich) and are removed when the run ends; no original
or sidecar is passed to Photos. `Support/Info.plist` has
`NSPhotoLibraryAddUsageDescription` (plain English, no product name) and no
read-write key; the importer's has neither. `Scripts/build-app.sh` signs with the
keychain identity named by `SIGNING_IDENTITY` when set (failing before building
if the keychain doesn't list it) and ad hoc otherwise. Code: PhotoCore
`PhotoLibrary/` (`PhotoLibraryDestination`, `PhotoLibraryPublishJob`,
`PhotoLibraryPublishing`; `PublishRendering` lifted out of `PublishJob`
unchanged, sharing the run model and records);
PhotoApp `SystemPhotoLibrary.swift` (the only file that imports `Photos`,
constructed only by a normal bundled launch of the library app; every call
re-checks the launch rule and fails closed, so `swift test`, `photocli` and
`--debug-script` launches never reach PhotoKit and use `FakePhotoLibrary`),
`PublishModel`, `Views/PublishSheet.swift`, `PhotoLibraryDestinationRows`,
`PublishText`; tests in the suites "Apple Photos publishing rules", "… runs" and
"… boundaries" (24 tests). Debug script: `publish photos …`, `publish
destination photos`, `publish quit`. No catalog migration, no
`PreviewCacheKey.currentPipelineVersion` bump (13), no golden moved, no package;
Photos is a local framework, so no network code and the Immich allowlist is not
involved. Known and left, all by the owner's ruling: add-only access means no
albums and no Replace (albums need full access and are not planned); PhotoKit
cannot cancel an add in progress, so Stop waits at most 10 s for the add in hand
and an answer after that is not recorded and may leave a photo in Photos with
no record, which a later publish does not ask about and so adds a second copy
(the user guide says so); the macOS 27 caption and keywords calls are not used
until CI builds with Xcode 27 (no code CI cannot compile); an ad hoc signed
rebuild may lose the Photos grant or read as denied until the stale grant is
cleared, unless `SIGNING_IDENTITY` is set; whether a recorded identifier still
resolves is unverified and nothing here depends on it; a deleted, restored or
switched Photos library is not noticed; Photos is not known to refuse a
duplicate file, so New Copy makes a second photo; quitting while Stopping asks
nothing (as for Immich). A catalog read that fails is reported as a read error,
not as a removed photo (#400). Shipped; the owner signed off 2026-12-04 at f9b6586 and ran every
person check, P1 to P14 (the permission prompt, denied and stale-grant routes,
pixels and names in Photos, dates and metadata at each level, a second copy, 16-bit
TIFF, iCloud, a shell launch, a real signing identity and the sheet's looks), all
passed, no check left open (`docs/features/publish-apple-photos/qa.md`).
VoiceOver and macOS 26 are covered by CI only; nothing checks macOS 15.

In-app help (`docs/features/in-app-help/`, issue #107, branch
`feature/in-app-help`): Help ▸ ‹name› Help opens the user guide as an Apple Help
Book in Help Viewer, in both apps, and Help ▸ Search finds its topics; the item
comes first, then a separator and About (`HelpCommands` in `PhotoUI/Help/`,
`HelpBookDeclaration` in PhotoCore, the Help menu still the system's). The book
is made from `docs/USER_GUIDE.md` by `Scripts/build-app.sh` (`Sources/HelpBook`,
the `help-book` tool, indexed with `/usr/bin/hiutil`; no package added) and is
not committed. The guide's `##` chapters and `###` topics make the pages and a
contents page; `<!-- book: … -->` markers (library, importer, not in the book)
give the library app the whole guide, the importer three topics (import and
"About the importer"), and neither the `photocli`, `swift run`, Development
options and Scripting text. Cross references are links, no page links outside
the book, and the build fails naming a broken link or a missing file. The app
name is filled from the build values (the guide's `‹app name›` token; the owner
found it unfilled at sign-off, fixed). The book is offline and loads nothing
remote. A change to `docs/USER_GUIDE.md` is a code change: it changes what
ships (CI counts it so). Known limits: English only; Help Viewer caches a book
by identifier and version, so a rebuild or update that keeps the version can
show stale pages until `helpd` and Help Viewer are quit and the cached book's
folder under `~/Library/Group Containers/group.com.apple.helpviewer.content/Library/Caches/`
is deleted (`hiutil -P` does not clear it; no fix asked); no contextual help
buttons that open a topic from a window (#341); the long Immich topics (importing from, and
publishing to, a server) stay single pages (`design.md` §14). Two nits left
unfixed by the owner's choice: a link error cites the paragraph's first line
rather than the link's (Q1), and the `build` doc comment's Throws list omits
the token error (C7). Shipped; the owner signed off 2026-12-04 at 54ae57a and
ran every person check (the book opening from both apps, search, links, light
and dark, offline, the importer's book), none left open
(`docs/features/in-app-help/qa.md`).

Camera mattes as masks (`docs/features/portrait-depth-mattes/`, issue #332,
branch `feature/portrait-depth-mattes`): five new mask component kinds from the
data an iPhone Portrait photo carries, Portrait Subject, Skin, Hair, Teeth and
Glasses (`MaskShape.cameraMatte`, `CameraMatteKind`; stored as
`{"shape":"cameraPortrait"|"cameraSkin"|"cameraHair"|"cameraTeeth"|"cameraGlasses"}`
and nothing else: no pixels, no `maskRaster` row, no migration, no new package;
read strictly, `kindVersion` stays 1, so older builds read the new names as
unknown and never write over the stack). The mattes are read from the master
with ImageIO's auxiliary data (`CameraMattes`, HEIC and JPEG alike), never
written to it, through `CameraMatteStore.shared` (in memory only: 64 MB and 512
entries, least recently used out, keyed by path, size, modification date and
kind; failures are never kept). Raws never offer them. A From the Camera group
(in the Detect pull-down of the New Mask and Add to Mask rows, and Adjust ▸ New
Mask) lists only the kinds the photo has; a photo with none shows nothing new
and renders byte for byte as before (`idleComponentsRenderAsWithout`,
`existingStacksUnchanged`; goldens unchanged, `PreviewCacheKey.currentPipelineVersion`
not bumped, since no stack could name a camera kind before). A matte (about a
third of the photo's width, stored unrotated) is stretched over the mask frame
(the oriented decode before the crop), goes through the Lens ▸ Distortion warp
as the photo does, then the crop, then the AI masks' guided filter. Add,
subtract, intersect, invert and Amount as any component. A matte is Empty when
its highest level is 31 or less of 255 (`CameraMattes.emptyLevel`, ruling DQ-2:
the owner's samples have noise up to 25 where nothing is there and real mattes
from 70): the mask is added, says the camera found nothing, selects nothing,
and an Empty component is skipped by the renderer. A photo whose data can't be
read (damaged, or its volume gone) shows "The camera data in this photo could
not be read. It selects nothing. Open the photo again to try once more." and
posts one Activity warning per visit, `Camera Data “<kind>”`; when the volume
returns the masks work again with no second warning
(`LibraryModel.refreshVolumes` calls `AdjustmentEditor.volumesChanged()`).
Loupe, export and `photocli render` agree (`loupeExportAndCommandLineAgree`);
each file of a RAW+JPEG pair has its own (`pairKeepsItsOwn`). `photocli mask add
--shape cameraPortrait|cameraSkin|cameraHair|cameraTeeth|cameraGlasses` (refused
naming what the photo has when it lacks that one; `--params` refused) and `mask
list` shows each kind's state. `photobench mattes --output DIR [--size WxH]`
writes synthetic Portrait photos for scripted checks. Debug script: `adjust mask
camera`, `cameracomponent`, `camerastate`, `print masks`. Tests:
`CameraMatteTests`, `CameraMatteRenderingTests`, `CameraMatteCommandTests`, and
the env-gated `CameraMatteSampleTests` (real files: ten Portrait HEICs, six
non-Portrait HEICs, two Pixel Portrait JPEGs; `CAMERA_MATTE_SAMPLES`,
`CAMERA_MATTE_NONE`). Known and not covered: no real EXIF-rotated Portrait
sample exists, so rotation is covered by synthetic files in all eight
orientations only (P7); a master deleted or moved by another app while the photo
is open, and a stale in-memory preview after eject and remount, are not caught
(#363); Google's Dynamic Depth Pixel Portrait JPEGs carry no mattes and offer
nothing. Not done: a depth-range mask or any use of the depth map, mattes in
exports, sky (the camera writes no sky matte; #220), mattes from raws, a feather
or refine control. Shipped; the owner signed off 2026-12-07, no checks left open
(`docs/features/portrait-depth-mattes/qa.md`).

Video trim and export (`docs/features/video-trim-export/`, issue #368, branch
`feature/video-trim-export`; slice 1 of #100, design in
`docs/features/video-editing-export/design.md`). Owner ruling 2026-12-08: the app
stays photo-first, video features finish short clips and are not a video editor.
A video has at most one in and one out point, on the source's own frame times
(variable frame rate included): Adjust ▸ Video ▸ Trim… (⌘T, AVKit's trim
handles over the whole clip), I and O at the playhead (they only narrow; widen
with Trim… or Reset Trim), and a Trim section in the Adjust tab (read-only In,
Out, Duration). Outside trim mode the loupe and review play only the trimmed
range; the thumbnail comes from inside it, the badge shows its length and an
edited mark. Stored as one edit-stack operation, `videoTrim` (no migration, no
pipeline bump); one undo step each; Reset All Adjustments leaves videos alone.
Duplicate and History now take videos. A video whose stored edits this build
can't read shows Can't Edit This Video and fails to export with that reason.
Export (⇧⌘E) takes videos, edited or not, alone or with photos in one run: MOV
(first-time default) or MP4, H.264 or H.265, Original, 4K, 1080p or 720p (the
short side, never enlarged), High, Medium or Small, the source's frame rate,
always re-encoded, 8-bit SDR (an HDR source is said so in the sheet), with
photo export's names, conflict choices, master protection and four metadata
levels; progress within a video, one export at a time, no partial file after
Stop or a failure. Known limits: an MP4 keeps no keywords or camera make and
model, and one made on macOS 26 no software field either. Its movie header is
dated by the export, so apps that read only the header show that date; the MP4
also carries the capture date in a form macOS 26 and 27 both keep, and this app
dates a re-imported MP4 by its capture time. The app reads no location from an
MP4 it exported (`VideoMetadataReader` does not read the MP4's location item),
so a re-imported MP4 export has no place. A MOV re-imports with both, though its
header also holds the export time. The owner was offered a follow-up on MP4
re-import and did not take it up. A source whose
metadata AVFoundation does not report as QuickTime keys (seen with one ffmpeg
option) exports without date, location or camera. `photocli export` leaves
videos out (R27, dropped with #371); Publish stays photo-only. Shipped, checks pending: the
owner signed off 2026-12-08 at `096447e` with their own iPhone HLG clips (a low
light and a Cinematic one included); open is P5, that a trimmed HDR clip still
plays in HDR (built to, never confirmed: on the owner's monitor in HDR mode
every HDR video was overexposed on screen, though not in screenshots), in #82
and `docs/features/video-trim-export/qa.md`.

Video looks (`docs/features/video-looks/`, issue #369, branch
`feature/video-looks`; slice 2 of #100, design §10 and §17.10 to §17.13 in
`docs/features/video-editing-export/design.md`). A video has at most one look:
the color and tone parts of one preset (relative white balance, Light, Presence
with Clarity and Dehaze, tone curve, Color Mixer, Black & White, color grading
and its LUT at the preset's strength), or one LUT at full
strength. Applying either replaces the whole look and keeps the trim; there are
no sliders. Sharpening, noise reduction, vignette, grain, lens corrections and
Kelvin, named-light or Auto white balance are skipped and named ("Videos
skipped: …") in Activity, the Look section and to VoiceOver, only when a video
took the look. A preset with nothing for video changes no video and makes no
undo step for one. A video whose stored edits this build can't read is left
untouched and counted. A preset on a selection reaches photos and videos as one
undo step, offline videos included (owner, 2026-12-08); a LUT reaches
a selection only through a preset. Controls: a Look section in the Adjust tab
(the look's name, Choose LUT…, Remove Look, Show Original), the
Presets section (for a video always a list, with no hover preview and no
Save…), the LUT browser for the loupe's video, Adjust ▸ Apply Preset,
Adjust ▸ Video ▸ Remove Look (every targeted video, one step) and the context
menus. The loupe, trim mode, thumbnails and export show the look; the grid
tooltip and VoiceOver say "Look applied" or "Trimmed, look applied". Show
Original (`\`, View menu, toolbar item) shows the clip without its look in
standard range, keeps the trim and position, works in review, and ends when
trim mode starts or the look changes. An HDR clip with a look shows and exports
in standard range; without one it still plays in HDR. Loupe, posters and export
share one composition that runs the photo renderer on each frame (HDR frames
converted first by #373's compositor). Stored in the video's edit stack as a
`videoLook` operation plus the photo modules it sets (no migration, no pipeline
bump); a build with trim only refuses such a stack whole and never writes over
it. The same branch changed the LUT browser for photos too: a
double-click now picks the LUT it applies (before, Apply afterwards could put
on the one clicked earlier, the owner's finding), closing the sheet clears the
pick so every opening starts with Apply dimmed (§17.13), and the pick follows
changes made on the Manage page. Known limits: a look with Dehaze and Shadows
or Highlights renders 4K at about 30 fps on an M4 Pro, so playback may drop
frames (never the look) on 60 fps clips or slower Macs; Dehaze measures each
frame, so its strength can shift slightly as the picture changes; a video look
whose LUT is missing from the library still plays and exports without
it and says nothing (photos are different since #397: see Degraded renders);
the grid's context menu has no Remove Look; a preset on only unreadable videos
leaves an undo step that changes nothing; `photocli develop --reset` or `--set`
on a video with a look can leave it uneditable. Shipped; the owner signed off
2026-12-09 at `acab030` and named no check as left open. They reported no
results for the on-screen checks P1 to P11 (smooth 4K playback, HDR dimming,
keys, menus, layout), so those rest on tests and scripted runs
(`docs/features/video-looks/qa.md`).

Video audio (`docs/features/video-audio/`, issue #370, branch
`feature/video-audio`; slice 3 of #100, design §11 in
`docs/features/video-editing-export/design.md`, rulings in
`docs/features/video-audio/review.md`). A video's own sound can be kept or
removed, and one audio file added that replaces it or mixes with it, each at 0
to 100%. A clip with several enabled sound tracks has them all at the one
Original Sound level, and the export has one sound track. The added file starts
at the in point and stops at the out point; a shorter one is followed by the
original sound or silence. No start offset, looping or fades. A new file starts
at 100% and leaves Original Sound and its level as they were. The library keeps
its own copy, once per content, in `Audio/<sha256>.<ext>` beside `LUTs`, never
deleted. Refused with the reason, nothing added: a file that can't be opened or
read as audio, has no sound, is damaged, keeps its sound in other files (a
reference movie) or is over 2 GB. Controls: an Audio section in the Adjust tab
and Adjust ▸ Video ▸ Original Sound, Add (or Replace) Audio File… and Remove
Audio File, for the loupe's video only. The loupe plays the sound as exported;
trim mode plays the original sound without the added file. Each change is one
undo step, shows in History, and the grid tooltip and VoiceOver say "Audio
changed". If the library's copy is gone, the section says so, the loupe plays
without it and that video fails to export. Stored in the video's edit stack as a
`videoAudio` operation (no migration, no pipeline bump); a build without it
refuses such a stack whole and never writes over it. The same branch fixed two
export bugs that videos had since #368, with no audio edit needed: sound
recorded below 44.1 kHz could fail with "Cannot Encode Media", and a rate
between 44.1 and 48 kHz (47.952 kHz, say) crashed the app. Exported sound is now
44.1 kHz when the source's is, and 48 kHz otherwise. Known limits: mixing both
at 100% can clip; a very large added file takes minutes to check, with no
progress shown. Shipped; the owner signed off 2026-12-10 at `98b21b7` and named
no check as left open. They reported no results for the on-screen and listening
checks P1 to P7, so those rest on tests and scripted runs
(`docs/features/video-audio/qa.md`).

Video format (`docs/features/video-format-info/`, issue #381, branch
`feature/video-format-info`). The Info tab of a video has a Format row under
Size, such as `4K/60p H.264/AC-3`: resolution (4K, 1080 or 720, otherwise the
pixel dimensions, portrait like landscape), the file's average frame rate, the
video codec and the audio codec. A video with no audio says so; with several
audio tracks it shows the first codec and how many more there are. An HDR video
also has an HDR row: Dolby Vision (including one that also plays as HLG or
HDR10), HLG or HDR10. Both describe the original file, not its edits, and are
read from it when the video is selected, not stored in the catalog (no
migration, no re-import), so an offline or missing video has neither row, with
no error. Whatever can't be read is left out. In the library grid every video
whose size the catalog knows is marked 4K (longer side at least 3840 or shorter
at least 2160, 8K included), HD (otherwise, at least 1280 or 720) or SD, offline
videos included, and VoiceOver says it. Not included: the file type, audio
channels or sample rate, bit rate or bit depth, frame rate, codec or HDR in the
grid, the mark in the import window, search, smart album rules or `photocli`
output. Known limits: interlaced video shows `p` unless the file says it is
interlaced; an HLG clip encoded on a Mac may show Dolby Vision, because macOS's
encoder adds it by default. Shipped; the owner signed off 2026-12-10 at
`b5ee8f4` and named no check as left open. They reported no results for the
checks P1 to P4 (the look, arrowing through videos, their own iPhone HDR and
slow-motion clips, a slow network drive), so those rest on tests and scripted
runs; HDR kinds were checked on generated files only
(`docs/features/video-format-info/qa.md`).

Failed saves (`docs/features/persist-failure-rollback/`, issue #399, branch
`bug/persist-failure-rollback`). When a catalog write fails, the library window
goes back to the catalog's values: the grid, the sidebar, the Info tab and an
open photo or video editor show what is saved, and Undo and Redo are cleared for
that window. The Activity area shows one "Save Changes" warning per burst of
failures: "The change couldn't be saved. Photos are back to their saved values,
and Undo and Redo were cleared.", with the system's reason. Writes queued behind
the failed one still run. `Scripts/test-app.sh` has a seventh scenario,
`failedsave`; an eighth, `addfolder` (#404, the split of `LibraryModel`), adds a
folder without copying: it becomes a project, its files untouched, and is kept
after a relaunch. Known limits: if the catalog can't be read either, the window
can't be restored; during a long import the warning can arrive late; a later
successful write can save a value the warning said wasn't saved. Some writes
still drop errors (noted in #401, not filed): deleting an export preset from the
Export sheet, storing keyword suggestions, and saving or deleting a metadata
preset in the import window. Shipped; the
owner signed off 2026-12-15. The Info tab's Metadata field (a failed title edit
shows the saved title again) can't be scripted; it was a manual check at
sign-off (`docs/features/persist-failure-rollback/qa.md`).

Degraded renders (`docs/features/degraded-render-cached/`, issue #397, branch
`bug/degraded-render-cached`). A render that leaves a step out (a photo's
LUT missing from the library, or a lens or spot step whose kernels
can't be set up on this Mac) or makes the picture another way (LibRaw's demosaic
after the GPU's failed) is shown but never cached, on disk or in memory, so the
photo renders again next time and the right picture appears once the cause is
gone. Export and publishing (Immich and Apple Photos) write nothing for a photo
with a missing LUT or a failed step and list it with the reason and what to
do, naming the LUT or step; the rest of the batch goes on. The demosaic
fallback is exported, and the log says so. `photocli render` refuses it
(`notRenderedAsEdited`, writing nothing; a file rendered without `--library-root`
reads no library, so a stack using a LUT is refused) and `photocli export`
lists the photo under `failures`. A note under the Adjust tab's LUT menu names
the LUT when it is missing; importing it again (the browser, `lutimport` or a
preset file), a damaged library copy included, brings the look back at once in
the open photo and in the grid and film-strip cells on screen, with no edit and
no undo step. Only what the values would render counts: a LUT at intensity 0,
a group turned off or a spot at opacity 0 is no degradation, and a raw LibRaw
demosaics because the kernels don't take its pattern is cached as before. A
preview cache file that can't be decoded is deleted and made again. No pipeline
bump, no golden moved. Known limits (accepted by the owner 2026-12-20 and
2026-12-21): such a photo is rendered again every time it is shown (grid, film
strip, loupe prefetch) until the cause is gone, so a library with hundreds of
photos using a missing LUT pays for it on every scroll; live frames show the
step left out, as before; the side-by-side comparison's panes are not redrawn
when the LUT is imported, until the comparison is left or the photo changes;
video looks are unchanged (a video look whose LUT is missing still plays and
exports without it, silently); the detection masks' edge refinement still falls
back to the unrefined mask when its kernels fail, and is cached. The cells'
redraw has no automated check (scripted launches only). Shipped; the owner
signed off 2026-12-21 (`docs/features/degraded-render-cached/qa.md`).

Catalog backups (`docs/features/catalog-backup/`, issue #395, branch
`feature/catalog-backup`; PRD in the issue): the app keeps copies of the catalog
in `Library/Backups`, beside it, each one self-contained file that passed
SQLite's full integrity check, with generic names that give the date, time and
kind (`before-update`, `weekly`). One is made before any pending migration on an
existing catalog, and one at launch, in the background, when there is none or the
newest is more than 7 days old. The newest 5 of both kinds are kept, the one
just made always among them; files the app didn't make are left alone.
`Catalog.open` makes the pre-update copy, so `photocli` write commands (and
`photobench`, which takes no lock) make it too; `photocli` makes no weekly copy,
and its read commands and `--dry-run` make none. A retry of a migration that
fails at every launch relies on the earlier copy instead of using up the others.
The full check also runs on the catalog before a migration and before a weekly
copy; an ordinary launch checks nothing. Two new launch refusals, each leaving
the catalog and its copies unchanged: a damaged catalog (a migration pending, or
one SQLite can't open or read; a zero-byte catalog with copies present counts)
exits 66, `damagedCatalog`, with an alert that says how to restore and has a
Help button; a migration whose copy can't be made exits 74, `backupFailed`, with
the system's reason. Two warnings, with the library open: damage found by the
weekly check is an alert on the library window and an Activity warning, at each
launch until it passes, and no copy is made or deleted; a weekly copy that fails
is an Activity warning, tried again at the next launch. A scripted launch writes
them to standard error instead of an alert; `--benchmark-scroll` runs neither
the weekly check nor the copy. `photocli backup list` (name, date, size, kind
and whether this build can use the copy; works while the app is open and with the
catalog damaged or missing) and `photocli backup restore <name>` (refuses with
`libraryLocked` while another process holds the library; refuses a damaged copy
or one from a newer build; restores an older one without migrating it). The
catalog a restore replaces is kept in `Backups`, `-wal` changes included, listed
as replaced, not counted in the 5, never deleted by the app, and can itself be
restored; a restore that fails or is stopped leaves the old catalog or the new
one. There is no restore in the app; the user guide's Data locations topic has
the steps for the Finder, since `photocli` isn't in the download. Code: PhotoCore
`Catalog/Backup/` (`CatalogBackups`, `CatalogBackup`, `CatalogRestore`,
`CatalogFile`), `Commands/BackupCommands.swift`; PhotoApp
`Model/WeeklyBackup.swift`, `CatalogBackupText.swift`; PhotoUI
`Help/LibraryHelp.swift`; `Scripts/test-app.sh` has a ninth scenario, `backup`.
No migration, no `PreviewCacheKey.currentPipelineVersion` bump, no golden moved,
no new package.

Owner rulings and known limits:
- A missing `catalog.sqlite` with copies present still opens an empty library
  (ruled: leave as today).
- The weekly rule stays as built (ruled 2026-12-22): a newest copy dated in the
  future counts as due. On a Mac whose clock is behind the copies' dates, the
  copy made before an update is pruned by the weekly run of the same launch
  (after a `photocli` update, of the app's next launch), so no copy from before
  the update is left. After a launch with the clock set ahead, each later launch
  makes another copy while that date is still in the future, and within about
  five the older good copies are gone.
- A copy locked in the Finder is never deleted, so `Backups` can hold more
  than 5.
- Copies are on the same disk as the library and don't replace Time Machine or
  another backup. They hold the catalog only: not originals, sidecars, LUT
  files (`Library/LUTs`), previews, preferences or server keys.
- A restore goes back in time: later edits, imports and albums are gone from the
  library, newer sidecars are expected to show as outside changes, and photos
  published since are no longer known as published, so publishing them again can
  make duplicates.
- Before an update the app waits, with no window yet, for the check and copy:
  about 1.2 s for 100,000 photos (126 MB), 4 to 7 s for a 1.19 GB catalog
  (accepted by the owner 2026-12-22).
- An app left running makes no weekly copy until the next launch, and damage can
  go unnoticed until a weekly copy is due.

Shipped, checks pending: not verified by anyone are opening a restored copy in an
actual older release, a real power cut, and a library on a network volume. The
owner signed off 2026-12-22 after being given the hand checks P1 to P4 (the
alerts and their Help button, the guide's steps in the Finder) and reported no
problem, with no result for each check
(`docs/features/catalog-backup/qa.md`).

Card and folder imports that end early, duplicates and deleting originals
(`docs/features/card-import-cancel-uncatalogued/`, issue #398, branch
`bug/card-import-cancel-uncatalogued`), in the library app and the standalone
importer.

Ending early: each shot is catalogued as soon as its files are verified and in
place (a copy is read back under its hidden name, then renamed), so a Stop, a
quit, a pulled card or an error keeps what was copied and the next import takes
the rest. A Stop inside a RAW+JPEG pair takes effect after the pair. A stopped
card or folder import writes its preset sidecars (half of #275; the Immich half
stays open there). Stop and Quit waits up to 10 s for the running shot in both
apps. In the library app `{counter}` goes on after a Stop. The importer keeps
its counter after a Stop, and when an import is cut off (source or destination
lost), so that the next run finds the copies already there; other failures
move it on. With a backup folder (#97, below) Stop and Quit and the counter
follow that entry's rules.

Duplicates (owner's ruling 2026-12-22): a file whose content is another file's
of the same import, or came into the library since the scan, is not copied. The
summary counts it apart from the imported files, the question before deleting
says so, and its original is never deleted. The importer does this within one
import only. A RAW+JPEG pair is compared file by file.

Deleting originals: a source that already lies where the import would put it,
or that can't be compared with the file found there, is not deleted, so a file
is never counted as a verified copy of itself; a file found in place on a
different mount, where either is a network drive, is taken for the source. The
question, or an alert when there is nothing to delete, gives the number of files
already in place. Right before each removal the file's size, date and volume
are compared with what was copied, and a changed file is kept, with a count.
When the imported card or folder is gone, or another is in its place, nothing is
deleted and one alert says so; "Eject when done" leaves another card alone.

Known limits and accepted costs:

- In the importer, a stopped import from a card to a network drive, run again,
  leaves the files copied the first time on the card. (The library app leaves
  them there on any drive, because they are in the library.)
- A file system that calls itself local while showing another folder (some
  FUSE mounts) is believed. A source that is a hard link of the destination
  file is kept.
- An edit made while the delete question is up that keeps a file's size and
  exact date is not noticed: the file is deleted, and its copy is the version
  before the edit.
- A FAT32 card put back after a time zone or daylight saving change keeps every
  file, and so does a card without a UUID.
- In the importer, a read error on the very last file looks like a pulled card
  and holds the counter (the next card gets `0001-1` names). A full destination
  disk still moves the counter on, so importing that card again with
  `{counter}` names copies the first files again.
- In the library app, the rest of a stopped card starts `{seq}` at 1 again and
  gets `001-1` names.
- A loose copy of a pair's JPEG that sorts first brings the RAW in without its
  JPEG (with `{name}` naming into one folder and the same file name they still
  pair).
- A left-out file whose folder template gives it a folder of its own leaves
  that folder empty. A file that conflicts with a path the library knows is
  reported as not copied each time, until the naming changes or that photo is
  removed.
- A copy stays without a catalog row when another import catalogs the same
  content at that moment. A crash or force quit can leave the shot being put in
  place uncatalogued (by construction, not tested).
- If Stop and Quit takes more than 10 s, preset sidecars not yet written are
  skipped. In the importer, an error at that moment is shown nowhere.

Shipped; the owner signed off 2026-12-23 after being given the hand checks P1,
P2, P4, P5 and P6, with no result for each check. Not checked by anyone: a real
SMB, NFS or AFP destination that drops
(`docs/features/card-import-cancel-uncatalogued/qa.md`).

Choose the order of the Adjust tab's sections
(`docs/features/adjust-section-order/`, issue #436, branch
`feature/adjust-section-order`): Settings now has two panes, **General** (the
two settings it had) and **Adjust**, and reopens on the pane last used.
**Adjust** lists the 12 sections of a photo's Adjust tab in the loupe (Presets,
Crop & Straighten, Spots, Light, Tone Curve, Color Mixer, Black & White, Color
Grading, Details, Lens, Masks, Effects, which is the starting order); any can be
moved anywhere by dragging or with **Move Up** and **Move Down**, and
**Restore Defaults** removes the saved order. Each of those 12 headings has
**Reorder Sections…** in its context menu, which opens Settings on **Adjust**.
A move shows at once in an open window and leaves the photo's edits, Undo, open
and folded headings and a crop, spot or mask tool in use as they were. The order
is layout only: rendering, previews and exports are the same in any order. It is
an app preference (`adjust.sectionOrder`), so it applies to every library on the
Mac; no catalog change, no migration, no pipeline bump. A section a later build
adds goes after the one before it in the starting order; unknown and repeated
entries are ignored, and an unreadable value gives the starting order.
`Scripts/test-app.sh` has a tenth scenario, `sections`.

Rulings and limits:

- A video's Adjust tab (Presets, Look, Trim, Audio) is fixed and its headings
  have no **Reorder Sections…**; the Info tab's have none either, and nor does
  the Presets heading shown in the grid.
- The Copy Adjustments sheet, the menus, History and the Info tab keep their
  order.
- Changing the order is not an Edit ▸ Undo step; **Restore Defaults** returns
  the starting order, not an earlier custom one.
- Sections can't be dragged in the inspector itself or hidden, and the groups
  inside a section can't be reordered. No per-library order and no syncing
  between Macs.

Shipped; the owner signed off 2026-12-26 after being given the hand checks P1 to
P4 (a drag, a real right-click and Settings coming to the front, keyboard
navigation, a look at both panes), with no result for each check and none named
as left open (`docs/features/adjust-section-order/qa.md`).

Checked backup copy on card import
(`docs/features/second-backup-destination/`, issue #97, branch
`feature/second-backup-destination`; PRD in the issue), in the library app and
the standalone importer: **Also copy to a backup folder** in the import window's
options, off until turned on, remembered with the folder. Every file the import
covers is copied to the destination and the backup folder under the same
subfolder and name, and a copy counts only after it is read back from the disk
and matches the source's hash. An existing file in the backup folder is never
replaced; an identical regular file there counts as the backup (a symbolic link
doesn't). The backup folder is not added to the library and gets no sidecars.
Before anything is copied the import is refused when the folder is missing or
not writable, is, is inside or contains the source or the destination, or (library
app) holds library photos; a folder on the same disk as either is a warning,
asked at every import. In the library app, photos on the card already in the
library with their copies under the destination folder are backed up too, also
when there is nothing new to import (**Back Up N Photos**, no project made);
ones stored elsewhere are counted as not covered. An original is deleted only
when both its copies were checked. A failed backup copy leaves the destination
copy and is reported. Stop finishes both copies of the shot in progress; Stop
and Quit waits while bytes are still being written and gives up after 10 s
without progress. The importer holds `{counter}` when a file lacks either copy.

Every import with a backup ends with a summary (in place of the end alerts;
**File ▸ Show Import Summary** reopens it until the next import): what is backed
up, each failure with its reason, the files left out, and what it knows was not
covered. It never says the whole card is backed up or can be erased. The import
also looks through the rest of the source by file name, opening nothing, and
warns, with no number, about photos and videos it does not list; a part it
can't read is said too, and neither case reads as complete. The end of an import
waits for that look at most 60 s (**Looking for other photos and videos…**);
Stop ends the wait, and a Stop there deletes and ejects nothing.

These apply without a backup folder too: the library window shows what a stopped
or failed import copied and goes to its project (the selection stays when
nothing was copied); another card with the same name in the imported one's place
is scanned as a new source, thumbnails told apart by path, size and date; and
after an eject brings up another source, the line under the title names the card
that was ejected.

Code: PhotoCore `CardImport/` (`CopyImporter`, `BackupFolder`, `BackupReport`,
`BackupFolderCheck`, `BackupSummary`, `UnlistedFiles`), PhotoUI `Import/`
(`BackupImport`, `BackupText`). Debug script: `import backup <path>|on|off`,
`import summary [close|show]`. No catalog migration.

Known limits and accepted costs:

- A card import lists only `DCIM`, so videos a camera records elsewhere are not
  imported (#440, open). The backup only warns about them.
- The look knows photos and videos by name, in certain formats only, so no
  warning does not mean the source holds nothing else. It passes over a Photos
  library without saying so. `.HIF` stills are warned about but not imported
  (a bug for that was proposed and declined by the owner).
- In a folder source without `DCIM`, photos in the app's formats inside a package
  are neither listed nor warned about. A destination on the card, outside
  `DCIM`, makes earlier imports count as unlisted photos.
- A look cut off by the 60 s or by Stop reports only that the source couldn't be
  read, not what it had already found.
- A new photo whose backup copy arrived but whose destination copy failed can be
  named differently next time (`{seq}`, `{counter}`, `{import:…}`, a changed job
  code), leaving a second copy in the backup folder; the summary warns (owner's
  ruling). In the importer, any second run whose names come out differently
  makes second copies.
- A network folder was tried only as WebDAV on the same Mac, not SMB. Its checks
  can be answered from the Mac's own cache, and one that stops answering keeps
  the check before an import waiting until the system gives up or the person
  changes the folder. One file reached through two network mounts is not
  recognized as one.
- With the library app's setting for opening the window on card insert off, a
  card of another name inserted after the first is pulled leaves the window on
  the first card, its name and line unchanged.
- On FAT and exFAT, macOS writes `._` files beside the copies.

Shipped; the owner signed off 2026-12-29 at `9e68cb0a` ("Checks pass, sign
off."), no check named as left open. The checks P1 to P7 were not recorded one
by one; P6, a real network share, was optional
(`docs/features/second-backup-destination/qa.md`). VoiceOver, macOS 15 and macOS
26 were not checked by a person.

## Not yet

Not yet: hiding Adjust tab sections, dragging them in the inspector or
reordering the groups inside one, HDR or 10-bit video output, video
adjustment sliders, crop, joining or cutting from the middle, more than one added
audio file, fades, looping or a start offset for it, a timeline or log
grading (non-goals of #100), help in other languages, contextual help buttons (#341), albums in Apple Photos (full access), replacing a photo there, finding
out whether a published photo is still in Photos, Apple Photos' caption and
keywords from the macOS 27 calls (waiting for CI on Xcode 27), publishing to
servers other than Immich,
reading, listing, changing or removing share links, a custom link name,
description or visitor uploads, keeping a share link after quitting, Published to and Changed since published filters
(#298), named publish destinations, several servers or destinations in one run,
replacing or syncing what was published (no update or delete is sent), keeping
import links and publish records when a server's address changes (#300),
keeping unfinished publish steps across launches, publishing videos or HDR
(#312), separate keys for importing and publishing, importing from servers other than
Immich, Apple Photos as a source, Immich in the standalone importer or
`photocli`, importing videos, Live Photo motion, Immich's edits,
favorites, tags, albums and people, archived photos, search, other users' and
partners' photos, a photo count for All Photos (the server gives none),
re-downloading a photo changed on the server, resuming a download across
launches, moving the connection code to a library-only target (so the
standalone importer links none; #273), a stacked Job code field, Copy
Adjustments' remembering choices, copying without asking, masks
(#92) and remapping a crop or spots to another frame size, local Black & White through masks, Lightroom Black & White mapping on
import, Black & White items for a grid selection, sky and named-object masks,
picking one instance, people beyond four, a feather or refine control on AI
masks, AI masks in presets, a depth-range mask or any use of a photo's depth
map, camera mattes in raws, in exports, in presets or in paste, paste and batches, automatic dust detection, a Remove brush, automatic lens corrections from tables other than
Fujifilm RAF and DNG ones (Sony, Panasonic, Olympus; DNG GainMap), lens profiles
(no lensfun or `.lcp`), perspective and keystone, DNG export of existing
photos (the merge writes its own DNG only), a recovered camera response for
JPEG merges, a noise model for merge de-ghosting, finding merged photos (a
stored link, a mark, a smart album rule), panorama merge (#151), `.dcp` profiles
and built-in look profiles (dropped 2026-11-18, #89 and #216; a profile's
hue/saturation and look tables are not applied), a Profile group or any
Neutral or Flat base look (#219 removed it; the loss is accepted),
a sharper X-Trans demosaic (#199),
general (hand-made or burst) stacks, HDR export
as HEIC (#313) or TIFF, HDR export of HLG, PQ or floating-point DNG photos
(#314), writing ISO 21496-1 gain-map data where macOS writes none, Adobe Ultra
HDR or Apple-style gain map metadata beyond what macOS writes, an HDR strength
control or any control for light above SDR white (#288), holding HDR back while the app is in the background (#287),
HDR in the grid, film strip or cached previews, the HDR choice for a grid
selection or app-wide, gain maps in raws (iPhone ProRAW included) or other file
types, hierarchical
keywords, PTP cameras. For the import backup (#97), not built and not planned
by that issue: smaller JPEG or DNG copies made at import, culling in the import
window, more than one backup folder, scheduled or background backup, backing up
photos already in the library beyond those on the card or folder being imported,
a copy of everything on a card, and a backup for server imports, Add Folder
Without Copying or `photocli`. Writing metadata into
originals was dropped (2026-11-04, `docs/roadmap.md`): originals are never
written. MKV and AV1 export through ffmpeg, and videos in `photocli export`,
were dropped (2026-12-10, #371; the owner has no use for them now and would
revive it if someone else wants it). For catalog backups (#395): browsing,
restoring or settings for copies in the app, a chosen folder, second disk, cloud
or compression for them, a scheduled or background backup job, repairing a
damaged catalog or merging a copy with newer work, and copies of LUTs,
sidecars or originals.
