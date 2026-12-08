# Camera mattes as masks: code review

Owner: code-reviewer. Date: 2026-12-07. Step 4 of `docs/WORKFLOW.md`.
Reviewed: `feature/portrait-depth-mattes`, `0c2a2a7..bdee597` (the code; `0c09ac2`, the design review commit
that landed during this review, changes docs only). Build and tests: `swift build` clean; `swift test`
**1,813 tests in 244 suites passed** (121.7 s, exit 0), goldens unchanged; the real-file suite
(`CAMERA_MATTE_SAMPLES` = the ten Portrait HEICs, `CAMERA_MATTE_NONE` = the six other HEICs and two Pixel
JPEGs) 3 of 3 passed, the owner's files' SHA-256 unchanged before and after; `swift test --filter
"CameraMatte|DetectionMaskModelTests"` 10 of 10 runs clean. The CI-toolchain build (Xcode 26.3) was not rerun
here; `status.md` records it clean.

## Verdict

Close: the format change, reader, store, renderer, `photocli` and menus are sound and well tested. One Should fix
remains: when the master's volume goes away while the photo is open, camera masks stop rendering while their rows
still say "From the camera." and no warning is posted (design §6 and C8 are not built). The three Nits can wait.

## Findings

| # | Severity | Where | Finding | Failure | Rule |
|---|---|---|---|---|---|
| C1 | Should fix | `Sources/PhotoApp/Model/CameraMatteEditing.swift:207-217`, `Sources/PhotoCore/Preview/CameraMattes.swift:226-228` | The row's state comes from one survey taken in `follow()` (`cameraMatteSurvey` is set nowhere else). Renders go through `CameraMatteStore.survey`, which runs `stat` on the file first and returns `.unreadable(.fileUnreadable)` when that fails, even with the matte already in memory (`CameraMatteTests.store`, lines 253-255, pins this). The editor stays `.ready` when a volume unmounts: `state = .offline` is set only in `follow()` (`AdjustmentEditor.swift:536`), and `canSetHDR`'s comment says the Adjust tab stays. | Open a Portrait HEIC on an external disk and add Skin (+0.3 EV): the row says "From the camera.". Eject the disk and drag the Skin mask's Exposure slider. The live session still has the decoded base, so the frame renders, but `store.lookup` fails the `stat`, the component is skipped and the slider does nothing. The row still says "From the camera.", no "Camera Data “Skin”" warning is posted, and the Adjust tab is not "Original Offline". Design §6 says this case "reads as Can't be read, with an Activity warning" (also §7, C8). The expected result in status M6 and in the designer's M7 ("the Adjust tab shows Original Offline") is not what happens either. Fix: build §6 as written (for example, read the survey again when the volume list changes, or when a render's lookup fails, then call `reportUnreadableCameraMattes`). If serving the matte already in memory while the file is gone is preferred, that is a Design question for the designer. | Design §6, C8; CLAUDE.md "Volumes can go offline" |
| C2 | Nit | `Sources/PhotoCore/Preview/CameraMattes.swift:84-86` | The size check `data.count >= rowBytes * (height - 1) + width` multiplies before checking `rowBytes`'s range. `rowBytes` has only a lower bound (`>= width`), and Swift traps on overflow, `-O` builds included. | `CameraMattes.lookup` given a description with `BytesPerRow` = 2^62 and `Height` = 3 traps (the process crashes) instead of returning `.unreadable(.damaged)`. I could not show that ImageIO hands a file's own `BytesPerRow` through: on the samples it is ImageIO's decode stride (1536 for width 1512). So this hardens the parser boundary and is not a crash anyone has reproduced. Use `multipliedReportingOverflow`, or bound `rowBytes` (for example `rowBytes <= data.count`) before multiplying. | CLAUDE.md, Security: parsers check sizes before use |
| C3 | Nit | `Sources/PhotoCore/Preview/CameraMattes.swift:265-285` | `.absent` and `.empty` entries count 0 bytes, so the LRU's eviction loop (`while bytes > byteCapacity`) never runs because of them. Every HEIC or JPEG opened in the loupe adds five keys (the editor's survey) that stay for the life of the process. `cached()` does a linear `order.firstIndex(of:)` under the lock for each kind. | Browse 10,000 ordinary JPEGs in the loupe in one session: 50,000 keys are kept, and every survey or render lookup scans up to 50,000 keys (each with a path string) while it holds the mutex. Memory grows without bound, slowly. Cap the number of entries as well as the bytes, or don't keep `.absent`. | Correctness (bounded cache) |
| C4 | Nit | `Sources/PhotoApp/Model/CameraMatteEditing.swift:209-212` | Cancelling `cameraMatteTask` does not cancel the inner `Task.detached`, which is unstructured. Each survey reads all five mattes (about 70 ms on the owner's files, `status.md`) and puts about 15 MB in the shared 64 MB store. | Hold → through a folder of Portrait HEICs: every photo passed gets a full survey. Surveys that finish after the photo you stop on can evict its mattes (about four photos fit), so its first render with a camera mask reads the file again, blocking inside the render. This costs time only, with no wrong result. Check `Task.isCancelled` before the read, or skip the survey when the photo has already changed. | CLAUDE.md Concurrency: work is cancellable |

## Questions

- **Orientation on real files (designer or owner, information).** All ten of the owner's Portrait samples and the
  six other HEICs are EXIF orientation 1 (iPhone 17 Pro stores the pixels upright). For example, IMG_0618 is 5712 x 4284
  with its mattes 2016 x 1512, and IMG_0617 is 4284 x 5712 with 1512 x 2016. So the turned-matte path
  (orientations 2 to 8, R4 and AC4) is tested only with synthetic files. `CameraMatteImages` writes those on the
  same assumption the reader makes (the matte in the stored frame). Apple's `AVPortraitEffectsMatte.applyingExifOrientation`
  supports that assumption, and the AC4 test is correct as specified. A Portrait photo from an older iPhone
  that records orientation 6 would be the one real check. Worth adding to the manual list if the owner has one;
  otherwise record it as a known limit.

## Checked and fine

- **Edit-stack format.** `cameraPortrait` … `cameraGlasses` are new `shape` names read strictly: no key besides
  `shape`, `operation` and `invert`. A build that predates them throws `.invalid("mask shape …")`, which
  `EditStack.decode` turns into `ReadFailure.damaged`, so the stack is refused and never written over, as for the
  AI masks (`strictReading`). No `maskRaster` row or digest (`maskRasterDigests` excludes them). Nothing to add to
  `AdjustmentParameters.swift`: it is a mask shape, not a module.
- **Render hash and pipeline version.** No bump is right. The refactors of `detection()` into `refined()` and of
  `gainMapGeometry` into `lensGeometry` build the same graph as before. `RenderContext.cameraMattes` is read only by
  camera components and is not used as a cache key anywhere. No golden changed, and `existingStacksUnchanged` and
  `idleComponentsRenderAsWithout` compare byte for byte. The preview key's content hash covers the mattes.
- **Geometry.** The matte is stretched over the decode extent (the oriented frame before the crop), moved by
  Distortion's warp, then cropped and refined. `LiveRegionRenderer` and the overlay (`maskAlpha`) pass the full
  source, so the mask frame is right when zoomed. Raws never get a URL. LibRaw's path has none, and the ImageIO
  fallback's URL is filtered out by the extension and UTType checks in `survey`.
- **Reader.** Only HEIC or JPEG by name, then by content (`GainMap.eligibleTypes`). Only `L008` is read. Each side
  is at most 8192 and padding is not read as levels. The orientation table matches `CIImage.oriented` for 1 to 8.
  The master is opened read-only with `kCGImageSourceShouldCache: false`. The real samples are unchanged
  (checked above).
- **Concurrency.** `CameraMatteStore` is `Sendable` through `Mutex`, with no `@unchecked`. The survey runs off the
  main actor, its result is dropped when the photo changed (`versionID`), and state is reset in `finishSession`.
  `MaskRenderer`'s closures are not shared across tasks.
- **`photocli`.** `mask add --shape camera…` refuses `--params`, names the kinds the photo has, and returns
  `fileNotFound` with the master offline, leaving the stack unchanged (`addAndList`). `mask list` reads the states
  from the master. The write takes the library lock (`.writeUnlessDryRun`).
- **Undo and pairs.** Adding goes through `changeMasks` (one step, `persist` chain). The debug commands run under
  `adjust`, which is in `changing`. Writes are per version, with no `ImagePairing` (R9: edits are per file).
- **UI rules.** The menu reads `LibraryMenuState.cameraMatteKinds` through the focused value. There is no SwiftUI
  `ScrollView`. Tooltips are unchanged on photos without data. `canUpdateDetection` counts only detection
  components.
- **Strings and branding.** Every new string is in `Localizable.xcstrings` (spot-checked "Camera Data “%@”",
  "%@ mask added.", "From the Camera"; the old "…in a form this app can't read." key is gone). `LocalizationTests`
  and `BrandingTests` pass. No product name in the persisted identifiers.
- **Dependencies, migrations, masters.** No package, no migration, no catalog table. Nothing writes near masters:
  `photobench mattes` writes to `--output` and the fixtures to temporary folders.
- **Tests.** Each AC has a test that fails without the change (AC5's offline check is in `addAndList`). Swift
  Testing, no sleeps. **Determinism (structural argument):** inputs are seeded synthetic files in their own
  temporary folders. The rendering tests use a fresh `CameraMatteStore`, or the shared one keyed by a unique
  temporary path. The byte-equal comparisons render the same graph in one process. No timing or pool-order
  dependence. The 10 clean runs above add only a weak bound (a flake rate above about 30%).
- **Known item (not a finding).** `docs/USER_GUIDE.md` will conflict with `develop`'s Help Book restructure at the
  Ship merge; `status.md` records how to resolve it.

## Follow-up

Second pass, 2026-12-07: `80edf02..f525a97` (one commit, `f525a97`). Build and tests: `swift build` clean;
`swift test` **1,817 tests in 244 suites passed** (117.9 s, exit 0), goldens unchanged; with
`CAMERA_MATTE_SAMPLES` (the ten Portrait HEICs) and `CAMERA_MATTE_NONE` (the six other HEICs and two Pixel JPEGs),
`--filter "CameraMatte|DetectionMaskModelTests"` 40 tests in 5 suites passed and `CameraMatteSampleTests` ran its
3 tests (not skipped); the 18 files' SHA-256 unchanged before and after; `--filter CameraMatteTests` 10 of 10 runs
clean. The CI-toolchain build was not rerun here (`status.md` records it clean for this commit).

| # | Result | Commit | Notes |
|---|---|---|---|
| C1 | Fixed (the volume case) | `f525a97` | `LibraryModel.refreshVolumes` (main actor) calls `AdjustmentEditor.volumesChanged()` only when the online set changes; `volumesChanged` re-runs the survey with the open photo's `sourceURL` when the editor is ready or loading (`.offline` has no `sourceURL`, so it is a no-op there). The previous survey task is cancelled, the result is dropped unless the same version is still open, the rows keep the old survey until the new one lands, and `cameraMatteWarned` (reset only in `finishSession`) keeps the warning to one per visit. The store's contract it rests on (`stat` first, so a gone file is `.fileUnreadable` for every kind even with the mattes in memory; back with the same size and date, served from memory) is pinned by `storeFileGoesAway`; the editor wiring by the engineer's scripted FAT32 eject and remount check, shown failing without the call. A remount at another mount point leaves `sourceURL` and the live session on the old path, so the rows say Can't be read and the renders skip the mask until the photo is reopened: consistent, not a drift. **The render-side trigger is acceptable as a follow-up**, and is not built: a master deleted or moved by another app while open on a mounted volume still shows "From the camera." while renders skip the mask (the drift C1 described, from a rarer cause). The volume list is the app's offline signal everywhere else, nothing else in the editor re-checks the file mid-session, and a callback from the off-main renderer per frame is a larger change than this branch should carry. Propose it as a Bug issue (title below), together with C5. |
| C2 | Fixed | `f525a97` | `rowBytes >= width, rowBytes <= data.count` before any arithmetic, then `multipliedReportingOverflow` and `lastRow <= data.count - width` (a negative right side when `data.count < width` fails the guard, as it should). With `rowBytes <= data.count` and `height <= 8192` the product cannot overflow, so the overflow check is belt and braces. The copy loop reads at most `rowBytes * (height - 1) + width` bytes, which the guard bounds. `strideOverflow` covers `Int.max`, 2^62, `Int.max / 2 + 1` and a short last row. |
| C3 | Fixed | `f525a97` | `entryCapacity` (default 512, floored at 1) evicts least recently used first alongside the byte cap, in the same loop under the lock; `order` and `entries` stay in step (an update of an existing key does not append). `storeEntryCapacity` would hold 15 entries without the cap. |
| C4 | Fixed | `f525a97` | `withTaskCancellationHandler { await read.value } onCancel: { read.cancel() }`: the handler runs at once if the outer task was already cancelled, `read` is a `Task` (Sendable), and `{ Task.isCancelled }` is called synchronously inside the detached task, so it reads that task's flag. The store asks before reading and before keeping; renderers use the default `{ false }` and are unchanged. A cancelled survey's partial result is dropped by the `!Task.isCancelled` guard. `storeCancelled` pins both points. |
| C5 | New, Nit | `Sources/PhotoApp/Model/AdjustmentEditor.swift:1180-1191` (`seedPreviewIfRendered`) | Found on this pass, in first-pass code (not introduced by `f525a97`). Camera mattes are the one render input read from the master on every frame, and a committed frame is seeded into the memory cache as the new edit hash's preview. Trace: open a Portrait HEIC on an external disk, add Skin; eject (rows now read Can't be read, correctly); drag the Skin mask's Exposure to +1 and let go. The commit saves hash H2, the frame renders without the Skin component (`lookup` fails the `stat`), and `insertIntoMemory` stores it as H2's preview; `showsLive` goes false, so the loupe shows that rendition. Remount: the rows go back to "From the camera.", but the loupe (and any revisit this session, since `PreviewService.image(for:)` returns a memory hit first) shows H2 without the Skin edit until another change or eviction. Memory only: a relaunch renders H2 correctly from the master. Fix, when the follow-up is taken: skip the seed while a used camera kind is `.unreadable`, and request a render when a re-survey turns it back to found. Fits the same follow-up issue as the deleted-master case. |

New-code tests: Swift Testing, no sleeps. **Determinism (structural argument):** each new test has its own
`CameraMatteStore` and its own temporary folder; `storeCancelled`'s cancellation is a counted closure, not a task;
`storeFileGoesAway` relies on a same-volume rename keeping the size and modification date, which it does. Nothing
depends on timing or pool order. The 10 clean runs only bound a flake rate above about 30%. "Fails without the fix"
I confirmed by reading (C3: 15 entries, not 7; C4: 5 entries kept, not 0; C2: `Int.max * 2` traps), not by running
the unfixed code.

Doc points for the main session to relay: `review.md`'s M7 (the designer's) still expects "Original Offline with no
mask rows" for a volume taken away with the photo open; what happens, and what design §6 says, is the editor staying
ready with the rows reading Can't be read and one Activity warning (status M6, corrected). Its C8 and AC5 rows say
the same "Original Offline" for the mid-session case. The designer should correct M7 before QA uses it.

Proposed follow-up issue (Type Bug, Complexity Routine or Hard by the main session's call; it touches the editor's
preview hand-off, not a risk-area format): **"Camera masks: a master deleted or moved while open on a mounted disk
still reads From the camera, and a frame rendered without the matte is kept as the edit's preview."** Body: the two
cases above (C1's render-side trigger, C5), with the traces, slug `portrait-depth-mattes`.

Second-pass verdict: C1 to C4 are fixed and the new code is correct under Swift 6 concurrency; C5 is a Nit that can
go with the follow-up. Ready for QA.

### Merge resolution (8eaab7e)

Third pass, 2026-12-07, limited to the hand-resolved conflicts of `8eaab7e` (develop `43e73c4` into the branch;
`git show --remerge-diff 8eaab7e`). Build and tests: the main session's full run after the merge (1,978 tests in
255 suites, 1 known issue) stands; here `swift test --filter "CameraMatte|AdjustmentsTests|DecoderExposure"`
98 tests in 12 suites passed. **No findings.**

- `EditStackRenderer.swift`: `RenderContext` keeps both `decoderExposure` (#346) and `cameraMattes` (#332), both
  stored in the init; `cameraMattes` comes last, so every labelled call on either side still compiles in order.
  Every construction checked on the merged tree: the system RAW decode sets `decoderExposure` and leaves
  `cameraMattes` nil (raws select no camera matte, as documented); LibRaw sets neither; the three ImageIO decodes
  and `decodeHDR` set `cameraMattes: url` (exposure 0 is right there). `LiveRenderSession` (`source(of:)`,
  drafts), `LiveRegionRenderer`, `SharpeningMapRefiner`, `MaskDetector`, `FringePicker` and
  `ColorAlignmentMeasurement` copy `decoded.context` whole, so nothing auto-merged drops either field.
  `AdjustmentEditor.renderContextKind` (swatches) carries develop's `decoderExposure` and never had `cameraMattes`
  on the branch either. `applyLocal`'s `RenderContext(scale:isRaw: false)` drops both, unchanged from both
  sides and correct: `globalSteps` draws no masks, and a mask's own Exposure is a delta the decoder never applied.
- `docs/USER_GUIDE.md`: every line the branch added since the merge base is present in the merged guide (checked
  line by line). The camera paragraph ends "Masks from the photo" (before "Editing at 100%", outside any book
  marker, as before); the `photocli` paragraph follows the `mask add --shape subject` text in Scripting (inside
  that chapter's existing not-in-book block). The rest of the conflict is develop's restructured guide taken whole.
