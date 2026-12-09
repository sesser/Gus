# HDR video exports start with one brighter frame: code review

Owner: code-reviewer. Date: 2026-12-08. Step 4 of `docs/WORKFLOW.md`.
Reviewed: `bug/hdr-video-first-frame`, `01bcd39..149f265` (4 commits, all signed).
Build and tests: `swift build --build-tests` clean; `swift test` 2020 tests in
260 suites passed (1 known issue, `RAWDecodeTests`, #346, not this branch);
`--filter "HDRVideoTests|VideoExportTests|VideoTests|VideoTrimTests|AutoToneTests"`
77 tests passed; `--filter HDRVideoTests` 30 of 30 clean runs (idle).

## Verdict

Not ready. The export fix itself is sound and well tested. But the poster change
gives corrupted pictures at small sizes (C1, the import window's thumbnails on a
1x display), and the compositor fails the whole export of an HDR file whose video
starts with an empty edit (C2). `develop` handles both. Both fixes are local to
the two files.

## Findings

| # | Severity | Where | Finding | Failure | Rule |
|---|---|---|---|---|---|
| C1 | Blocker | `Sources/PhotoCore/Video/VideoFrames.swift:19-25` | An HDR clip's poster now goes through `VideoFrameCompositor` and then `AVAssetImageGenerator.maximumSize`. When the result's short side is below about 150 px, the generator's downscale of the compositor's BGRA frame comes out as garbage: cyan and white blocks with tiles of the picture. | `VideoFrames.poster(of: IMG_0628.MOV, longEdge: 256)` (4K24 iPhone HLG, the owner's QA clip) gives a 256×144 image of cyan and white tiles; mean green 205 against 127 at 270 px and in the full-size poster. IMG_0634 (rotated, 1080p) breaks at 256 (144×256) and is fine at 300 (168×300). The thresholds seen: broken at long edge 260 or less for 16:9 (short side 146 or less), fine at 270 (151) and above. The result is the same on every run (not a race): waiting for the Core Image render (`CIRenderDestination` + `waitUntilCompleted`) or locking the buffer changes nothing. AVFoundation's own composition on the same clip and sizes is fine. Who hits it: the import window's cells ask for `cellSize × backingScaleFactor` (`ImportGrid.swift:127`; cells are about 180 to 250 pt), so on any 1x display every HDR video in a card shows a corrupted thumbnail. The library grid asks for 512 or 2560 and is not affected for 16:9 or 9:16 clips. No test covers a poster with a `longEdge`: `everyReadingOfAnHDRClipIsTheExportsPicture` uses `nil` only. Repro (scratch package, not committed): `/private/tmp/claude-501/s/426908648982/scratchpad/probe373`, `.build/debug/probe dump <clip> <dir>`. A lead, not verified: make the composition render at the poster's size (scale `renderSize` and the instruction transform), or leave `maximumSize` unset and scale the `CGImage` yourself. The first also saves rendering a full 4K frame for each thumbnail (the render context is 3840×2160 at every `maximumSize`). | Bug section, Expected: "The grid's poster ... show the picture the export has"; Tests: a test that fails without the fix for each behavior the Bug section describes |
| C2 | Should fix | `Sources/PhotoCore/Video/VideoFrameCompositor.swift:147-152` (with the single instruction built at `:180-208`) | The compositor's one instruction spans the whole composition and requires its track. Where the track has no media (an empty edit), `sourceFrame(byTrackID:)` is nil, so the request fails with `noSourceFrame` and the reader fails. AVFoundation's compositor (slice 1, and `develop`) draws black there. | I made `gap.mov` from IMG_0634 with a 1 s empty edit before the video (an `AVMutableComposition`, passthrough export; ffmpeg writes the same edit list when a file's first video timestamp is above 0). Reading it through slice 1's composition gives 212 frames, status completed. Through the branch's compositor it gives 0 frames: the reader fails with `VideoFrameCompositor.Failure.noSourceFrame`. `VideoExporter().export` of `gap.mov` throws `failed("… VideoFrameCompositor.Failure error 1.")`, while the same file without the gap exports. A video whose sound outlasts its picture (no empty edit) exports fine (checked). iPhone clips have no empty edit (the five QA clips I checked each have one segment), so this hits files from other tools. Suggested: when there is no source frame, finish with a cleared (black) buffer, as AVFoundation's own compositor does, and add a fixture or test with a leading empty edit. | Correctness: an export that worked on `develop` now fails |

## Questions

None.

## Checked and fine

- **Root cause and routing.** Only a track with `.containsHDRVideo` takes the compositor. The SDR branch of `VideoExporter.composition` is byte-for-byte slice 1's, and `onlyHDRSourcesTakeTheCompositor` pins both branches. Slice 1's `hdrSourcesExportAsStandardDynamicRange` still passes through the new path.
- **The composition.** Color properties are set to nil explicitly. `sourceTrackIDForFrameTiming` is kept, so variable frame rates stay. The instruction's transform comes from AVFoundation's own layer instruction, falling back to `preferredTransform`. The zero render size guard still applies after either branch.
- **Orientation.** `flipIn`, the instruction transform, `renderTransform` and `flipOut` were checked against `aRotatedHDRClipExportsUpright` (its marked fixture catches both a turn and a mirror). The full-size rotated real-clip poster is upright too (IMG_0634 by quadrant means).
- **Compositor contract.** Every request is finished inside `startRequest`, so a no-op `cancelAllPendingVideoCompositionRequests` is correct. A failed transfer fails the request rather than writing an unconverted frame. Core Image's synchronous `render(_:to:bounds:colorSpace:)` waits for the GPU (an explicit `waitUntilCompleted` gave identical output).
- **Concurrency.** Both new types are checked `Sendable`. The VideoToolbox session and pool are reached only inside `OSAllocatedUnfairLock.withLockUnchecked`; the buffer that leaves the lock is a fresh pool buffer, not shared state. The comment's reason holds. The shared `CIContext` is thread-safe. No decoding on the main actor: poster callers are `PreviewService` lanes and the `SourceThumbnails` actor.
- **Pipeline version.** The bump to 15 is in its own commit (`e9e3775`) with a one-line reason; `AutoToneTests` pins it. No golden changed (they are photos). No tolerance was loosened: `2f3aabb` rewrites a bound in a test new on this branch, now derived from -1 EV.
- **Fixtures.** `SyntheticVideo` gains the `pq` and `marked` options. Their defaults leave every existing fixture as it was.
- **Tests fail without the fix.** `status.md` records a run of the unfixed wiring: 4 of 5 tests failed, with the numbers given. I did not re-run the unfixed wiring. The PQ export case and the poster case are the ones that guard the bug; the HLG export case is honestly marked as not reproducing it.
- **Determinism.** Structural argument in `status.md`: each test has its own clip and folder, there is no timing dependence, and the bounds sit 5 to 30 times away from the observed values. The engineer ran the suites 45 times; I ran the new suite 30 more times idle with no failure. 30 clean runs rule out a 1-in-10 flake at about 95%.
- **Speed.** Posters of 4K clips take 0.03 to 0.04 s against 0.03 s before (the first call 0.14 s while Metal warms up).
- **Project rules.** No original is written. No new string, dependency, network access, subprocess or parser. No brand value: the context name is `video-frames`. Nothing is taken from another application.

## Pre-existing crash and hang in the export reader

I don't think this diff makes it worse in the app. Every recorded stack is in
`copyNextSampleBuffer` on an SDR source with sound, whose composition this
branch leaves unchanged (`VideoExporter.swift:107-111`). The new compositor runs
only for HDR tracks. It finishes each request before returning, takes no lock
but its own short one around one VideoToolbox transfer, and waits on nothing
AVFoundation owns, so it cannot add a deadlock to `Transcode.pump`. In a test
run, the 7 new HDR tests add more AVFoundation work alongside the slice 1
suites, which may raise load slightly. The measured rates (3 of 20 on `develop`,
1 of 20 here, under load) cannot tell the two apart. I agree with the
engineer's proposal to file it (a crash a person can hit; more than 1 in 10
under load): see the report.

## Not filed

- `VideoFrames.poster` loads `.mediaCharacteristics` twice for an HDR clip (here, then in `VideoExporter.composition`). The second load comes from AVFoundation's cache: no cost worth a change.
- Posters render the full-size frame through the compositor whatever `maximumSize` asks. It is measured no slower than before; it is only noted here because the fix for C1 may change it anyway.
- A track whose frames carry no transfer-function attachment while the track says HDR would go to Core Image untagged. I have no such file and found no evidence one exists, so this is not a finding.

## Follow-up

Second pass, 2026-12-08: `da0b8e7..137cc0d` (`b89cc65` the fixes and two
tests, `137cc0d` status; both signed). Build and tests: `swift build
--build-tests` clean; `swift test --filter
"HDRVideoTests|VideoExportTests|VideoTests|VideoTrimTests"` 34 tests passed;
`--filter HDRVideoTests` 15 of 15 clean runs (idle), on top of the engineer's
20.

| # | Result | Commit | Evidence |
|---|---|---|---|
| C1 | Fixed | `b89cc65` | `VideoFrameCompositor.fit` sets the poster composition's `renderSize` to the poster's size and the compositor scales the upright full-size frame with Lanczos (edges clamped), so the generator's `maximumSize` no longer shrinks anything. The math checks out: `flipOut` and the crop use the full upright height (`context.size / outputScale`), Lanczos `scale` × `aspectRatio` gives `outputScale.width` horizontally; exports keep `outputScale` 1×1 and take the old path unchanged. Real clips with the fix (the first pass's probe, rebuilt against `137cc0d`): IMG_0628 (4K) and IMG_0634 (rotated) at long edges 1024 down to 160 give the right sizes (160×90, 90×160), upright, no tiles; quadrant means stay within 3 levels of the 1024 poster (looked at the 160 px images). The new test `smallPostersOfAnHDRClipAreTheFullPosterMadeSmaller(rotated:)` fails without the fix: I ran it on `da0b8e7` with only the test file from `137cc0d` (throwaway worktree, removed), 6 issues at long edges 96, 160 and 256, plain and rotated, as `status.md` records. |
| C2 | Fixed | `b89cc65` | Where `sourceFrame(byTrackID:)` is nil the compositor now draws black over the render bounds instead of failing the request. The first pass's real-clip repro (IMG_0634 with a 1 s leading empty edit, passthrough) now exports: `gap-out.mov`, 8.03 s, where the first pass got `Failure error 1`. `anHDRClipAfterAnEmptyEditExports` fails without the fix (same throwaway run: the export throws `VideoFrameCompositor.Failure error 1`) and checks black first, then the ramp. |

Determinism of the two new tests: structural (own clip and folder, no
timing; C1's bound sits at mean 3 against 0.2 to 1.7 measured and 65 to 137
broken), plus 35 clean runs between the engineer and me, which rules out a
1-in-12 flake at about 95%.

No new findings. Not filed, from this pass:

- A frame in an empty edit is drawn black without passing through the instruction's `finish`. Nothing uses `finish` yet; #369 should decide whether a look that lifts blacks applies to gaps (AVFoundation's own black is unaffected by anything, so black is a defensible default).
- For a poster, `finish` (#369's look) will run on the already-scaled frame. Fine for per-pixel looks; worth knowing in #369 if a look ever depends on pixel scale.
- `Failure.noSourceFrame` now means "no instruction of ours" (its doc comment says so); the case name is internal and misleading only to a reader of the enum.
- `fit`'s comment and `status.md` say a thumbnail no longer renders the full 4K frame; the output buffer is small, but VideoToolbox still converts and Lanczos still reads the full frame. Measured 0.02 to 0.05 s per poster, as before, so no cost; only the wording overstates.
