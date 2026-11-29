# Roadmap

Owned by the product-manager agent. Every feature and bug is a GitHub issue
(`docs/WORKFLOW.md`, Issues); this file only orders the open ones. An item's
problem, history and outcome are in its issue, and a closed issue is a shipped
(or dropped) one. Its stage is read from its labels (`needs-prd`) and from
`docs/features/<slug>/`.

Moved from a file-based roadmap to issues on 2026-11-10. The earlier roadmap,
with its change log and Shipped table, is kept in
[`archive/ROADMAP_2026-11-10.md`](archive/ROADMAP_2026-11-10.md). Specs for
work shipped before that are in `docs/features/<slug>/`, and the phase plans
(`docs/archive/PHASE1_PLAN.md` … `PHASE6_PLAN.md`) and `docs/UI_REDESIGN.md` stay
as the historical record.

## Vision and principles

Accepted by owner 2026-11-04.

The app is a native Mac photo library and RAW editor for photographers who
keep their files in their own folders and drives. It catalogs photos where
they already are, never changes them, and makes culling, organizing, editing
and exporting fast from the keyboard. It is not a cloud service, a sync
engine or a copy of another app's interface.

Principles (drawn from `README.md` and `CLAUDE.md`):

1. **Originals are sacred.** Masters are referenced, never moved, copied or
   written; edits are a list of steps applied at render time.
2. **The library is the source of truth, but other apps' work is never
   overwritten.** Outside changes to sidecars wait for review.
3. **On the Mac, private by default.** Analysis (keyword suggestions) runs on
   device; nothing leaves the Mac unless the user sends it. Connecting to a
   server the user adds (Immich import #271, publishing #28) is the user's
   act: the app contacts only that server and no other host. It sends the API
   key and read requests and, only when the user publishes, the rendered
   photos and the four writes that file them there (upload, create an album,
   add to an album, create a stack). It never sends a request that updates or
   deletes anything on the server.
4. **Native first.** System components and Apple's HIG before custom chrome;
   macOS 15 stays supported.
5. **Keyboard-first culling**, with every command also in a menu.
6. **Few dependencies, checkable output.** GRDB as the only package, plus
   the vendored LibRaw (LGPL 2.1, owner ruling 2026-11-13, #161); renders pinned by
   goldens and CPU references; everything scriptable through `photocli`.

## Now (maximum three)

Set by the owner 2026-11-20 (replacing #219, #218 and #87, all done); #241 and #88 left it when they shipped (2026-11-21) and #150 when it shipped (2026-11-22), so all three slots are free. #243 moved in on 2026-11-22 and shipped the same day. A PRD is required for every Now item before any work starts. The owner picks what moves in. On 2026-11-24 the owner started #282, the follow-up of bug #277; it shipped 2026-11-25 (branch `feature/gain-map-hdr-editing`), so all three slots are free again.

On 2026-11-25 the owner moved publishing (#28) into Now, ahead of #286, and cut it to its first slice, publishing to Immich; it shipped 2026-11-26 (branch `feature/publishing-engine`), so all three slots are free again.

On 2026-11-28 the owner picked HDR export of gain-map photos (#286) as the next feature and it moved into Now; two slots are free.

1. [#286](https://github.com/sesser/Gus/issues/286) `gain-map-hdr-export`: An HDR edit of a gain-map photo can't leave the app, since exports are SDR

## Next

Order set by the owner 2026-11-06 (library and project operations first, then
virtual copies, then side-by-side comparison; the rest in the order it had). HDR merge (#150) was put after
side-by-side comparison on 2026-11-11, ahead of the rest.
On 2026-11-17 the owner put healing (#86, shipped 2026-11-18), lens corrections (#87), AI masks (#88)
and DCP profiles (#89) first, in that order.
On 2026-11-18 the owner dropped #89, then #216 (built-in looks) the same day, in favour of
removing the Profile group (#219) and a B&W module (#218). Both shipped (2026-11-19), and
so did lens corrections (#87, 2026-11-19).
On 2026-11-20 the owner set Now to AI masks (#88), the preset list view (#241) and HDR merge (#150); they are no longer in Next. The preset list view (#241) shipped 2026-11-21, and HDR merge (#150) 2026-11-22.
On 2026-11-20 the owner asked for a choice of what Copy Adjustments copies (#243); it went first in Next (Now was full), moved to Now on 2026-11-22 and shipped 2026-11-22.
On 2026-11-23 the owner dropped the closed items (#64, #65, #71, #73) and set Next to features: #28, #85, #90, #151, #199, #110, #108, #107, #104, in that order. The bugs and tooling items that were in Next went to the top of Later: none has affected the owner's use of the app, so features come first until a bug does (or others report one on GitHub).
On 2026-11-23 the owner also placed Import from Immich (#271) first in Next, ahead of #28, whose Immich target reuses the connection layer #271 creates. #271 shipped 2026-11-24 (branch `feature/immich-import`), so #28 became first in Next and builds on its `remoteService` and `remoteLink` tables and connection layer. Later that day HDR export of gain-map photos (#286), split out of #282, was placed ahead of it.
On 2026-11-25 #28 moved to Now and its later slices (share links, published filters, Apple Photos) took its place here; the Folder destination it proposed was dropped, since Export covers it. #28 shipped 2026-11-26.
On 2026-11-28 #286 moved to Now.
The small fixes and tooling items can each go as a bug fix (`docs/WORKFLOW.md`).

1. [#297](https://github.com/sesser/Gus/issues/297) `publish-share-links`: Sharing published photos means making a link in Immich by hand
1. [#298](https://github.com/sesser/Gus/issues/298) `publish-filters`: No way to find what was published, or changed since
1. [#299](https://github.com/sesser/Gus/issues/299) `publish-apple-photos`: Getting edited photos into Apple Photos means exporting and importing by hand (spike first)
1. [#85](https://github.com/sesser/Gus/issues/85) `dng-export`: No DNG output
1. [#90](https://github.com/sesser/Gus/issues/90) `stacks`: No hand-made or burst stacks
1. [#151](https://github.com/sesser/Gus/issues/151) `panorama-merge`: No way to merge overlapping photos into a panorama. Open for the PRD: approach (Core Image if it offers stitching, the Hugin libraries, or a stitcher of our own); GRDB is the only dependency (ask first) and Hugin is GPL (owner, 2026-11-11)
1. [#199](https://github.com/sesser/Gus/issues/199) `xtrans-demosaic-sharper`: A sharper X-Trans demosaic (homogeneity-directed); the GPU demosaic's X-Trans kernel from #196 is 0.3 to 1.1 dB under LibRaw's three passes and softer on some files (owner, 2026-11-17)
1. [#110](https://github.com/sesser/Gus/issues/110) `ml-denoise-missing-model`: On a Mac with macOS 27 but without the RAW 9 model, a photo that asks for machine learning noise reduction would say "could not be…
1. [#108](https://github.com/sesser/Gus/issues/108) `viewport-faster-frames`: At 100% on the owner's display a typical stack draws 6 to 7 sharp frames a second while a value moves (p95 about 140–160 ms);
1. [#107](https://github.com/sesser/Gus/issues/107) `in-app-help`: The app has no help;
1. [#104](https://github.com/sesser/Gus/issues/104) `mcp-server`: No MCP access to the command registry

## Later

Roughly ordered by dependency, then by how often a photographer would hit the gap.

1. [#66](https://github.com/sesser/Gus/issues/66) `adjust-tab-rebuild-on-arrival`: With the inspector open on Adjust, every arrival at a photo rebuilds the whole Adjust tab (the editor goes loading, then ready) and its…
1. [#67](https://github.com/sesser/Gus/issues/67) `raw-edge-smear-stored-alignment`: Photos whose Color Alignment was measured with Align automatically before the raw-edge-smear fix may store slightly wrong values (red…
1. [#68](https://github.com/sesser/Gus/issues/68) `raw-edge-smear-os-watch`: The raw-edge-smear fix rests on undocumented Core Image behavior seen on macOS 27.2 only
1. [#69](https://github.com/sesser/Gus/issues/69) `loupe-caption-narrow`: At narrow window widths the loupe caption's items collide
1. [#70](https://github.com/sesser/Gus/issues/70) `classical-noise-strength`: The classical noise sliders (RAW decoder and Core Image filter) are mild at 100;
1. [#72](https://github.com/sesser/Gus/issues/72) `sharpen-masking-scale`: Masking holds back much more noise at fit than in a full-size export:
1. [#74](https://github.com/sesser/Gus/issues/74) `slider-field-shift-step`: ⇧↑ / ⇧↓ in an adjustment slider's value field likely don't step by 10 as the design asks
1. [#75](https://github.com/sesser/Gus/issues/75) `export-missing-file-reason`: An export whose original is missing from a connected volume says "the volume … is not connected"
1. [#76](https://github.com/sesser/Gus/issues/76) `appkitbutton-enablement`: Some inspector buttons look enabled when they should be dimmed (the mask eye button and other Adjust tab buttons are likely affected):
1. [#77](https://github.com/sesser/Gus/issues/77) `ci-test-crash`: The test process sometimes crashes on CI (signal 11), so that run reports nothing about the tests that had not finished
1. [#78](https://github.com/sesser/Gus/issues/78) `sharpening-map-tests-flaky`: SharpeningMapTests (and once a grain test in EffectsTests) fail now and then under GPU load:
1. [#79](https://github.com/sesser/Gus/issues/79) `debug-script-undo-groups`: Debug-script commands that change nothing (ml wait, ml ready, ml override, a key with no effect, adjust crop show, adjust crop begin)…
1. [#80](https://github.com/sesser/Gus/issues/80) `debug-resignkeyboard-inactive`: The debug command magnifier resignkeyboard can silently do nothing in a process that isn't active:
1. [#81](https://github.com/sesser/Gus/issues/81) `qa-test-gaps`: Three tests don't check what they are named for
1. [#82](https://github.com/sesser/Gus/issues/82) `ui-redesign-onscreen-check`: Shipped work that only a person can check
1. [#29](https://github.com/sesser/Gus/issues/29) `publishing-plugins`: Destinations beyond the built-ins need app changes
1. [#83](https://github.com/sesser/Gus/issues/83) `pick-colors-magnifier`: The Color Range mask's Pick Colors doesn't use the Pixel Magnifier, so the person can't see which pixel a click takes or read its values
1. [#84](https://github.com/sesser/Gus/issues/84) `apple-feedback-raw-lens-state`: Core Image's RAW decoder reuses a context's prepared lens correction regions for a different raw with the same graph digest, which…
1. [#91](https://github.com/sesser/Gus/issues/91) `hierarchical-keywords`: Keywords are flat
1. [#92](https://github.com/sesser/Gus/issues/92) `masks-in-presets-and-paste`: Presets, paste and sync leave masks out;
1. [#93](https://github.com/sesser/Gus/issues/93) `whole-mask-invert`: Inverting a whole mask takes a first Subtract component
1. [#94](https://github.com/sesser/Gus/issues/94) `local-dehaze-exact`: Soft-edged local dehaze is much stronger mid-edge than the slider
1. [#95](https://github.com/sesser/Gus/issues/95) `local-tone-edge-margin`: On macOS 26 an Apple filter bug moves edge pixels between renders
1. [#96](https://github.com/sesser/Gus/issues/96) `ptp-camera-import`: Cameras that do not mount as disks cannot be imported
1. [#97](https://github.com/sesser/Gus/issues/97) `second-backup-destination`: Card imports copy to one place only
1. [#98](https://github.com/sesser/Gus/issues/98) `export-extras`: No text watermarks or export of originals
1. [#99](https://github.com/sesser/Gus/issues/99) `photo-pasteboard`: Photos can't be copied (⌘C) or dragged into other apps or the Finder;
1. [#100](https://github.com/sesser/Gus/issues/100) `video-editing-export`: Videos can be catalogued and played but not trimmed, edited, exported or published
1. [#101](https://github.com/sesser/Gus/issues/101) `avchd-video`: MTS/M2TS files are not catalogued
1. [#102](https://github.com/sesser/Gus/issues/102) `second-loupe-display`: No loupe on a second display
1. [#287](https://github.com/sesser/Gus/issues/287) `hdr-background-suppression`: Whether the loupe should hold back HDR while the app is in the background, as macOS 26 may ask, is unchecked
1. [#288](https://github.com/sesser/Gus/issues/288) `gain-map-hdr-strength`: No control over how much of a gain-map photo's HDR brightening is applied
1. [#103](https://github.com/sesser/Gus/issues/103) `cli-writes-while-open`: photocli cannot write while the app has the library open
1. [#105](https://github.com/sesser/Gus/issues/105) `people-recognition`: No way to find photos of a person
1. [#106](https://github.com/sesser/Gus/issues/106) `metadata-reader-status`: When ExifTool isn't installed, metadata silently comes from ImageIO, which changes what the Info tab, smart albums and sidecar…
1. [#109](https://github.com/sesser/Gus/issues/109) `viewport-large-photos`: Above 24 MP, sharp frames at 100% are slower (over 100 ms even in small windows at 54 MP) and the full-resolution copy held at 100%…

## Dropped

| Slug | Date | Reason |
|------|------|--------|
| film-strip-size-slider | 2026-11-04 | Owner revision: the slider pushed the centered thumbnail off the photo's center; replaced by a drag handle with fixed steps. Issue #25 still asks for a slider. `UI_REDESIGN.md` §11 decision 3 |
| write-metadata-to-originals | 2026-11-04 | Owner: conflicts with the referenced-masters principle (originals are never written). Sidecars carry the library's metadata. Was on CLAUDE.md "Not yet" and README "Not there yet" |
| dcp-profiles ([#89](https://github.com/sesser/Gus/issues/89)) | 2026-11-18 | Owner: the spike showed a profile's look after the system decoder matches Lightroom only for the Canon; the owner prefers a few generic built-in looks plus LUTs. Replaced by [#216](https://github.com/sesser/Gus/issues/216) (`builtin-looks`), itself dropped the same day. The spike is kept on branch `feature/dcp-profiles` |
| builtin-looks ([#216](https://github.com/sesser/Gus/issues/216)) | 2026-11-18 | Owner direction: no built-in look profiles; Profile group removed ([#219](https://github.com/sesser/Gus/issues/219)) and B&W module ([#218](https://github.com/sesser/Gus/issues/218)) instead |
| film-strip-left-anchor | 2026-11-04 | Owner decision: the focused photo is centered in the strip, not at the left edge as issue #25 asks. `UI_REDESIGN.md` §11 decision 2 |

## Shipped

Closed issues: <https://github.com/sesser/Gus/issues?q=is%3Aissue+is%3Aclosed>.
Each carries its slug, its pull request and, where there is one, its folder.
