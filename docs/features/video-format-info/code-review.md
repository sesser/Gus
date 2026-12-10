# Video format on the Info tab and a size mark in the grid: code review

Owner: code-reviewer. Date: 2026-12-10. Step 4 of `docs/WORKFLOW.md`.
Reviewed: `feature/video-format-info`, 5b4eeae (merge base with `origin/develop`)..c16c1df (3 commits, all signed).
Build and tests: `swift build --build-tests` clean; `swift test --filter 'VideoFormat|Localization|Branding'`
33 tests in 4 suites passed; full `swift test`: 2119 tests in 270 suites passed, 1 known issue (pre-existing, RAW decode settings), 127 s.

## Verdict

Ready for QA after one small fix (C1: three codec names the designer's ruling
added to design §3.3 during this review). The reading, the line, the rows' state table and the grid mark do
what the PRD and design say; every criterion whose logic is in PhotoCore has a
test that fails without the change (AC15's layout and AC16's label live in
PhotoApp, which has no test target, and were checked by the engineer's scripted
run B, for qa-tester to repeat), and I found no correctness, concurrency or
project-rule problem beyond C1. One question on the spec remains for the designer.

## Findings

| # | Severity | Where | Finding | Failure | Rule |
|---|---|---|---|---|---|
| C1 | Should fix | `Sources/PhotoCore/Video/VideoFormatText.swift:111` (`names`); `Tests/PhotoCoreTests/VideoFormatTests.swift:108` (`codecNames`) | The codec table lacks `dva1` and `dvav` (H.264) and `dav1` (AV1), which design §3.3 now lists after the designer's ruling §11.1 on the engineer's question (in the working tree's `design.md`, not yet committed when I reviewed). | A Dolby Vision on H.264 clip (`dvav` sample entry) shows `4K/30p dvav/AAC` with HDR `Dolby Vision`; the design says `4K/30p H.264/AAC`. | Design §3.3, §11.1; R9 |

## Questions

For the designer (apple-ui-designer); it does not block QA.

- **Q1. Digits in the frame rate.** `VideoFormatText.rate`
  (`Sources/PhotoCore/Video/VideoFormatText.swift:95`, `:99`) formats the rate
  with `locale`, which changes the digits as well as the decimal separator, while
  `1080`, `720` and the dimensions are verbatim ASCII (design §8). Checked with
  Foundation on this Mac: in `ar_SA` the rate is `٦٠` and `٢٩٫٩٧`, in `fa_IR`
  `۶۰`, so the line reads `1080/٦٠p H.264/AAC`. Design §3.2 asks only for the
  locale's decimal separator. Ruling wanted: keep (locale digits throughout the
  rate) or ASCII digits with the locale's separator. The app is English-only
  today, so this is cosmetic until a translation exists.
- The engineer's question on Dolby Vision on H.264 or AV1 was ruled by the
  designer during this review (design §11.1: name them); it is now C1.

## Checked and fine

- **Reading** (`VideoFormat.read`): AVFoundation's async loads, run off the
  main actor (a nonisolated `async` function; `Package.swift` sets no
  `NonisolatedNonsendingByDefault`), `cancelLoading` on cancel, and a
  `Task.isCancelled` check before returning, so a cancelled read gives nil. Every
  load is `try?`: a part that can't be read is left out (R12), a file whose
  tracks can't be read gives nil (the `not-a-movie.mov` case in `missingFile`).
  No catalog, sidecar or master write; no migration (R4).
- **Outside data**: the four-character code is accepted only as four printable
  ASCII bytes, trailing spaces trimmed (design §3.3), so nothing unprintable
  reaches the UI; sizes come from 16-bit and 16.16 fixed-point fields, so
  `Int(abs(…).rounded())` can't trap; `rate` rejects non-finite and non-positive
  values before converting.
- **HDR kind** (R3): Dolby Vision by sample entry or `dvcC`/`dvvC`/`dvwC` box
  first, then HLG, then PQ; covered both from built format descriptions and from
  encoded files (plain HLG with insertion mode None, PQ, per-frame Dolby Vision).
- **Fractional rates**: the 0.005 tolerance is five times tighter than the
  nearest whole rate (24 is 0.024 from 23.976); `rates` covers the Float values
  AVFoundation returns, 24/30/25 staying whole, 29.6 and 239.76 rounding.
- **Line composition** against design §3.4 and §3.5, row by row
  (`missingParts`, `audioTracks`), including "No audio" alone and the
  `N audio tracks` form when the first codec is unreadable.
- **Info tab state** (`VideoFormatRows.rows`, `InspectorView`): the read is
  tagged with its version and the rows are computed from the version `details`
  describes, so while details trail the focus the row holds its place (`.reading`)
  and another video's line never shows (AC11). The task's key includes the URL
  (nil while offline), so reconnecting re-reads (AC5); a new task clears the old
  read first, and a cancelled task never writes. `isOffline` and `sourceURL`
  come from the same `volumes` load, so an online video always has a URL and the
  row can't stay in `.reading`.
- **Grid mark** (`PhotoCell`): from the catalog's size (R18, offline included),
  text image cached per label in `Badges.markText` (`@MainActor`, same sRGB
  premultiplied 2× drawing as `Badges.image`), `sizeLayer` kept at contents
  scale 2 and left out of `viewDidChangeBackingProperties` on purpose (its image
  is 2×, centered). Position: bottom-leading of the image frame; in RTL only with
  the strip shown. Traced the layout at 80 pt: the mark (x pad+4 … pad+26) is clear
  of the flag (x width−pad−16) and the label dot (top right); the offline and copy
  marks are at the image's top. Reused cells: width recomputed only when the
  text changes, frame set in `layout()`.
- **VoiceOver**: `gridLabel` only on grid cells; loupe and film strip keep
  `label(for:)` (design §7).
- **Strings**: the seven new keys exist once each in `Localizable.xcstrings`
  (no duplicate JSON keys), the two plurals have `one`/`other`, `+\($0)` maps to
  `%lld`; `LocalizationTests` and `BrandingTests` pass. No product name in any
  persisted name or string.
- **Debug script** `video format`: read-only, so no undo group; documented in
  the `DebugVideoCommands` header.
- **Fixture** (`SyntheticVideo`): new options default to the old behavior
  (`dolbyVision: nil` keeps the encoder's default, so existing HDR suites write
  the same files); the passthrough polling sleep matches the existing writer loop.
- **User guide**: the Videos topic describes the mark and both rows, in the
  same change (`docs/USER_GUIDE.md`); the Help Book build is covered by the full
  test run.
- **Determinism**: I accept the engineer's structural argument and checked it.
  The value tests have no shared state. The file tests each write and read their
  own clip in their own temporary folder, serialized by `.videoWork`, and compare
  what AVFoundation reports about the file; `Deadline` is only a hang guard.
  `cancelledRead` cancels a task whose first step is a one-hour sleep;
  cancellation is sticky, so the read always starts cancelled, whatever thread
  runs first. No run count is claimed.
- No new dependency, no network, no subprocess, no file writing; commits signed.

## Not filed

- `cancelledRead` would also pass without `withTaskCancellationHandler` (the
  `Task.isCancelled` guards alone return nil), so that the loads actually stop
  on cancel is not tested; checking AVFoundation's I/O stopping needs a slow
  volume, which is the manual AC11 check already in `status.md`.
- `Int(whole)` in `VideoFormatText.rate` traps for a rate of 2⁶³ or more. Not a
  finding: with a 32-bit sample count and AVFoundation's `Int32` timescale the
  largest rate a file can describe is about 9.0 × 10¹⁸, under `Int.max`; I could
  not construct a file that reaches it. Named for `/security-review` to look at.
- A movie whose only tracks are `.muxed` (old DV captures) would show "No audio"
  although its muxed stream has sound. MOV/MP4 from current cameras and phones
  don't do this, and a muxed-only file has no video track either.
- CI on macOS 26 is the first run of the fixture's new encoder paths
  (`HDRMetadataInsertionMode` None, `VTHDRPerFrameMetadataGenerationSession`,
  AC-3/Opus passthrough). If the runner's encoder differs, it shows at step 7.

## Follow-up

Second pass, 2026-12-10: `8e86e2f..4262ee1` (one commit, signed). Build and
tests: `swift build --build-tests` clean; `swift test --filter
'VideoFormat|Localization|Branding'` 33 tests in 4 suites passed; full
`swift test` 2119 tests in 270 suites passed, 1 known issue (pre-existing, RAW
decode settings), 128 s.

| # | Result | Commit | Notes |
|---|---|---|---|
| C1 (= review.md F2) | Fixed | 4262ee1 | `names` maps `dva1` and `dvav` to `H.264` and `dav1` to `AV1`, as design §3.3 and §11.1 say; `codecNames` covers all three. Before the fix `dvav` gave `dvav`, so the test fails on the old code. |
| Q1 (design §11.2) | Fixed | 4262ee1 | `rate` formats with `latinDigits(locale)`, which is the locale with its numbering system set to `latn`. Checked with Foundation on this Mac: `ar_SA`, `fa_IR`, `ar_SA@numbers=arab` and `hi_IN@numbers=deva` give `29.97`, `de_DE` gives `29,97`, and a region override (`en_US@rg=dezzzz` gives `29,97`) is kept. A positive number gets no bidi marks, so `rates` can safely check `count == 6`. Before the fix `ar_SA` gave `٦٠p`. |
| review.md F1 | Fixed | 4262ee1 | `focusedIsOnline` is now tested before the trailing-section guard. The inspector computes it from `model.focusedItem` (`InspectorView.swift:145`), not from the trailing `details`, so it describes the new focus. Traced cases: offline to offline is `.hidden` throughout (was `.reading` for a moment); online to offline is `.hidden` at once (was `.reading` until the details arrived, then `.hidden`); offline to online is unchanged (`.reading`); an empty selection is `.hidden` (was `.reading`). `rowStates` tests the first case with and without a read, and the old code returned `.reading` for both. |
| S1 (security review) | Fixed | 4262ee1 | `rate` returns nil above `maximumRate` (10 000) before the guard on `Int(whole)`, so the conversion only gets values from 1 to 10 000. The fractional path never converts. `rates` covers 1e30, `Float.greatestFiniteMagnitude`, infinity, 10 000 (`10000p`, no grouping) and 10 001; 1e30 reached the trapping conversion on the old code. This closes the `Int(whole)` item under Not filed above. |
| review.md N1, N2 | Fixed | 4262ee1 | Guide wording only. The Help Book build passes in the full run. |

No new findings. Determinism: the new expectations are pure value checks with
no shared state or timing (structural argument; no run count claimed).

Not filed (second pass):

- `latinDigits` rebuilds the locale from its components, which drops a custom
  decimal separator set in Language & Region. This is not a regression: the old
  `.locale(Locale.current)` format style ignored it too (with
  `-AppleICUNumberSymbols` setting `,` on `en_US`, both gave `29.97`), and the
  Size row has the same limit.
- A file that claims more than 10 000 frames a second has its rate left out of
  the line, as any unreadable part is (design §3.5). Design §3.2 doesn't name the
  limit. No camera or phone file stores a playback rate near it.
