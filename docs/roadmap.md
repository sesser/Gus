# Roadmap

Owned by the product-manager agent. This file lists significant features that
extend what the app does for the end user, and nothing else: bugs, smaller
enhancements, tooling, CI, watch items, performance work and the manual-checks
issue live only as GitHub issues (owner ruling 2026-11-30, `docs/WORKFLOW.md`,
Issues). It orders the open features; an item's problem, history and outcome are
in its issue, and a closed issue is a shipped (or dropped) one. Its stage is read
from its labels (`needs-prd`) and from `docs/features/<slug>/`.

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

Nothing is in Now. The owner picks what moves in; a PRD is required first.

## Next

Order set by the owner (2026-11-30: the first six, in this order).

1. [#297](https://github.com/sesser/Gus/issues/297) `publish-share-links`: Sharing published photos means making a link in Immich by hand
1. [#298](https://github.com/sesser/Gus/issues/298) `publish-filters`: No way to find what was published, or changed since
1. [#299](https://github.com/sesser/Gus/issues/299) `publish-apple-photos`: Getting edited photos into Apple Photos means exporting and importing by hand (spike first)
1. [#85](https://github.com/sesser/Gus/issues/85) `dng-export`: No DNG output
1. [#90](https://github.com/sesser/Gus/issues/90) `stacks`: No hand-made or burst stacks
1. [#151](https://github.com/sesser/Gus/issues/151) `panorama-merge`: No way to merge overlapping photos into a panorama. Open for the PRD: approach (Core Image if it offers stitching, the Hugin libraries, or a stitcher of our own); GRDB is the only dependency (ask first) and Hugin is GPL (owner, 2026-11-11)
1. [#107](https://github.com/sesser/Gus/issues/107) `in-app-help`: The app has no help

## Later

Roughly ordered by dependency, then by how often a photographer would hit the gap.

1. [#220](https://github.com/sesser/Gus/issues/220) `ai-sky-mask`: No sky mask beside Subject, People and Background (spike first; needs a bundled Core ML model, a new dependency); builds on the shipped AI masks
1. [#29](https://github.com/sesser/Gus/issues/29) `publishing-plugins`: Destinations beyond the built-ins need app changes
1. [#91](https://github.com/sesser/Gus/issues/91) `hierarchical-keywords`: Keywords are flat
1. [#97](https://github.com/sesser/Gus/issues/97) `second-backup-destination`: Card imports copy to one place only
1. [#100](https://github.com/sesser/Gus/issues/100) `video-editing-export`: Videos can be catalogued and played but not trimmed, edited, exported or published
1. [#105](https://github.com/sesser/Gus/issues/105) `people-recognition`: No way to find photos of a person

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
