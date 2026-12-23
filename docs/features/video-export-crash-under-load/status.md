Issue: #376 · Complexity: Hard

# Video export can crash or hang while the Mac is busy: status

Status: Done (2026-12-17) for the Stop race, on
`bug/video-export-crash-under-load`, cut from `develop` at `d6be53c2`.

**#376 has two causes, and this branch fixes one.** (1) Stop cancelled the
readers while a read ran: shown, fixed here. (2) Exports that were never
stopped also hang, with the same frames, on `develop` and on this branch
(QA Q1, `qa.md`): shown by QA in the app, cause not known, not fixed. The
owner is deciding whether (2) is fixed on this branch or separately; until
then this branch does not close #376.

## Bug

### Cause 1: Stop (fixed on this branch)

**Steps** (from #376 and `docs/features/hdr-video-first-frame/status.md`,
"Pre-existing"):

1. Start a video export (an SDR clip with sound is enough).
2. Stop it while it runs (File ▸ Stop, or the job's Stop; in the tests,
   cancelling the export's task).

**Expected:** the export stops within a moment and leaves no file (R24).

**Actual:** now and then the export never ends: one of its two pumps sits
for good inside `-[AVAssetReaderOutput copyNextSampleBuffer]`
(`FigSemaphoreWaitRelative`, 0% CPU), so the job never finishes. Sometimes
the process crashes there instead (SIGSEGV at address 0 in
`FigSemaphoreWaitRelative`, or in `FigVisualContextGetEarliestSequentialImageTime`,
SIGTRAP in `CFDictionaryGetValue` under
`CMVideoFormatDescriptionMatchesImageBuffer`). In the test runs the one
export test that stops an export is `VideoExportTests/stoppingLeavesNothing`:
it had no deadline, so a hang of it would hold the `.videoWork` gate (one
video test at a time, `Tests/PhotoCoreTests/Support/VideoWork.swift`) for
the rest of the run, and every later video test would wait at the gate. That
would match the issue's 2026-12-15 report ("2088 tests passed, then 42 video
tests sat until their 600 s limit"), but it is inferred, not observed (see
below), and cause 2 could produce the same picture.

**Root cause.** `Transcode.cancel()` (`Sources/PhotoCore/Export/VideoExporter.swift`)
called `reader.cancelReading()` and `soundReader?.cancelReading()` from the
task's cancellation handler, on whatever thread cancelled it, while the
pumps could be inside `copyNextSampleBuffer` on their own queues. The SDK
forbids exactly that: `AVAssetReader.h`, on `-cancelReading`: "This method
should not be called concurrently with any calls to
-[AVAssetReaderOutput copyNextSampleBuffer]." The code's comment said the
opposite ("which AVFoundation allows from any thread"). When the cancel lands
while a read waits for its sample, the read is left waiting on a semaphore
(`FigSemaphoreWaitRelative`) that nothing signals any more: the hang. What
happens inside AVFoundation is not visible; the stacks show only where the
read waits. `AudioFileStore`'s
`ReaderBox` (checking an added audio file) and `HDRVideoTests.ReadingSession`
(its deadline's timeout) did the same.

What is shown and what is inferred:

- **Shown:** the hang, with the issue's stack, on a cancelled export (below),
  at 3.3% of single Stops and 6 of 6 runs of the new test. With the fix,
  none in 1,950 Stops of my stress runs and the new test (small synthetic
  clips). Beside that: in QA's app runs on the branch, 1 Stop of 140 on a
  720p B-frame clip with sound hung with the same frames and left its
  `.partial` and `.sb-` files (QA S2); whether that was this race in a form
  the fix does not cover or cause 2 is not known.
- **Consistent, not proven:** the crashes. The three 2026-12-10 crash
  reports on this Mac
  (`~/Library/Logs/DiagnosticReports/swiftpm-testing-helper-2026-12-10-*.ips`)
  are one SIGSEGV at address 0 in `FigSemaphoreWaitRelative` on
  `export.audio` and two in `FigVisualContextGetEarliestSequentialImageTime`
  on `export.video`, all inside `copyNextSampleBuffer` from the pump: a
  reader torn down under a read, which is what a racing `cancelReading`
  does. The reports do not say which test was running, and my stress runs
  hung rather than crashed, so I did not reproduce a crash.
- **Inferred, not observed:** that the full-run hangs of the issue were
  `stoppingLeavesNothing`. It is the only video test that stops an export,
  one of the few exports in the tests with no deadline (the others, apart
  from `VideoExportJobTests`' job runs, which never stop, fail by name after
  240 s, and the reported hangs were silent), and a hang of it explains the
  gated tests timing out together. I had no hang in 4 full runs of unfixed
  `develop` (each 140 s), so I did not catch one in a full run. Cause 2
  (below) may account for some of them instead: it is not shown which.
- **Not explained:** the issue's 2026-12-17 sample with `copyNextSampleBuffer`
  under the main queue (`com.apple.main-thread`). No code in `Sources/` or
  `Tests/` reads samples on the main actor (every `copyNextSampleBuffer`
  caller runs on a Dispatch queue or, for `VideoFrameTimes`, a
  cooperative-pool thread), and that sample was not kept, so I could not
  check it. If it recurs with the fix in, keep the `sample` output.
- **Not explained (code review C1):** the earlier hang recorded in
  `docs/features/hdr-video-first-frame/status.md`, "Pre-existing": during
  that branch's Xcode 26.3 build, one of five runs of the video suites
  hung with the video pump in `copyNextSampleBuffer` on an export that was
  never stopped (`aTrimIsExactToTheFrame`'s `out.mp4`). There was no
  `.videoWork` gate then, so `stoppingLeavesNothing` may have been running
  beside it, but nothing shows that one export's Stop can stall another
  export's read. QA has since shown that exports that are never stopped
  hang on their own (cause 2 below), which fits this record better. If it
  recurs, the test that hit it now fails by name at its 240 s `Deadline`
  with every thread's stack on stderr.

**Hang stack, reproduced** (cancelled export, unfixed; Deadline's `sample`):

```
Thread  DispatchQueue: export.video  (serial)
  -[AVAssetWriterInputMediaDataRequester requestMediaDataIfNecessary]  (AVFCore)
    closure #1 in closure #1 in Transcode.pump(_:label:progress:)  VideoExporter.swift:330
      -[AVAssetReaderOutput copyNextSampleBuffer]  (AVFCore)
        ???  (MediaToolbox)
          FigSemaphoreWaitRelative  (CoreMedia)
            WaitOnCondition  (CoreMedia)
              __psynch_cvwait
```

The issue's 2026-12-15 sample has the same frames on `export.audio`. That
it was a Stop is inferred, not shown (see above): cause 2 could leave the
sound pump waiting just as well, since nothing shows it spares that pump.

**Fix.** `cancel()` now only sets the locked flag. Each pump already checked
the flag before every read; it now is the only way a pump learns of a Stop,
so it stops after the read in flight (one frame or sound buffer). `run`
cancels both readers and the writer once both pumps have returned, when no
read can be in flight. `AudioFileStore.ReaderBox` and the HDR test's
`ReadingSession` follow the same rule (flag checked in the read loop, the
reader cancelled by the loop's own thread). Exports that are not stopped are
untouched: the change is only in the cancel path, so every file written is
as before (all video export tests pass unchanged, goldens untouched).

**The test that fails without the fix:**
`VideoExportTests/stoppingNeverLeavesAnExportWaiting`
(`Tests/PhotoCoreTests/VideoExportTests.swift`). It writes a 20 s 640×360
clip with sound and stops 40 exports, four at a time, each at a different
point between 0.2% and 30% of its progress, each Stop under a 60 s deadline
(a Stop takes well under a second), and expects `CancellationError` and no
file. Without the fix (`VideoExporter.swift` reverted, test kept) it failed
6 of 6 runs, each time "stopping stopped-0-2.mov at 0.017 did not finish
within 60 s" with the stack above; with the fix it passed 30 of 30 runs
(about 4.2 to 4.8 s). The failure is a race, but at that stop point it was
hit every time here; the other 39 Stops add margin for a machine where the
timing differs.

`stoppingLeavesNothing` now waits for its Stop under a `Deadline`, so any
future hang there fails by name instead of holding the video gate.

### Cause 2: exports that were never stopped (open, QA Q1)

**Shown (QA, `qa.md` Q1, in the bundled app).** A 20 s 1280×720 30 fps
H.264 High clip with B-frames and AAC stereo sound, exported again and
again and never stopped, hung on this branch 2 of 77 times and on `develop`
(`d6be53c2`) 1 of 219 times. Each hang: the `export.video` thread inside
`-[AVAssetReaderOutput copyNextSampleBuffer]` from `Transcode.pump`
(`VideoExporter.swift:339` on the branch, `:330` on `develop`), waiting in
`FigSemaphoreWaitRelative` → `__psynch_cvwait`; no `export.audio` thread
in the sample; CoreMedia's own threads waiting; 0% CPU, about 150 MB. The
`.partial` and `….partial.sb-…` files stay. With Stop on that clip (QA S2),
1 of 140 Stops hung on the branch and 1 of 36 on `develop` (where the loop
ended at that hang); the 150 Stops of the clip without B-frames on the
branch never hung. Those two Stop hangs may be either cause: the app can't
tell them apart.

**Inferred, not shown.** That the sound pump had finished: a sample without
an `export.audio` thread shows only that no sound block was running at that
moment; a pump waiting for its input to become ready has no thread either.

Samples:
`/private/tmp/claude-501/s/284674967493/scratchpad/qa376/logs/full-b-loop.sample.txt`,
`full-b-loop2.sample.txt` (branch, never stopped), `full-d-loop2.sample.txt`
(`develop`, never stopped), `stop-b-mov.sample.txt`, `stop-d-mov.sample.txt`
(scratch: may be cleared).

**Suggestive, not proven.** The same clip without B-frames (with sound)
and with B-frames but no sound were each 200 of 200 clean, so it seems to
need both. At the B-frame-with-sound rate (about 1 in 40), 200 clean runs
happen by chance 0.6% of the time; at the pooled rate of both builds (about
1 in 100), 13%.

**Not known.** The cause: this branch's change does not touch the path of
an export that is never stopped, which is the same on both builds. B-frames
and sound are not enough on their own either: `SyntheticVideo` writes H.264
High with B-frames by default (`ffprobe` of a clip from it:
`profile=High`, `has_b_frames=2`), so my 4,800 unstopped stress exports
(320×240, 10 fps, 10 s, a 440 Hz tone) were B-frame clips with sound, and
none hung. QA's clip is larger (1280×720, 30 fps, 20 s, stereo AAC). Not
worked on, by instruction, until the owner decides.

## Runs

### Reproduction (unfixed, scratch stress test, not committed)

A scratch suite (`STRESS_376=1`) ran exports in one process; each under a
`Deadline`, progress written to a file so a stall could be told from
buffered output.

| Variant | Result |
|---|---|
| 8 exports at once × 10 rounds (SDR + sound, 10 s 320×240) | 80 of 80 finished |
| 32 at once × 200 rounds | stopped by me (not hung: output buffered, sample showed 1,254 threads working) |
| 16 at once × 150 rounds | 2,400 of 2,400 finished, 240 s |
| 16 at once × 150 rounds, trimmed (3 to 7 s), MOV and MP4 | 2,400 of 2,400 finished |
| Stop: 4 at once × 8 rounds (20 s 640×360 + sound, Stop at 0.1% to 30%) | **3 of 32 hung** (60 s deadline), stopped there |
| Stop: 1 at a time × 150 | **5 of 150 hung** (10 s deadline) |

So in my stress runs (synthetic 10 s 320×240 clips) concurrent exports,
plain or trimmed, never hung, and Stop did. That does not mean unstopped
exports cannot hang: QA's larger clip did (cause 2).
Full `swift test` on unfixed `develop`, 4 runs: 4 of 4 passed (140 to 142 s).

### With the fix

| Run | Result |
|---|---|
| Stop stress, 4 at once × 150 rounds | 600 of 600 stopped, 0 hung |
| Stop stress, 1 at a time × 150 | 150 of 150 stopped, 0 hung |
| `stoppingNeverLeavesAnExportWaiting`, 30 runs | 30 of 30 passed (1,200 Stops) |
| Video suites (`--filter "Video|AudioFile"`, 140 tests in 19 suites), idle | 30 of 30 passed (18 s each) |
| Video suites, every core busy (14 `yes` processes on 14 cores) | 20 of 20 passed (90 to 160 s) |
| Full `swift test`, bounded (stall watch 400 s, `alarm 5400`) | 6 of 6 passed: "2156 tests in 272 suites passed … with 1 known issue" (126 to 132 s) and "85 tests in 14 suites passed" (8.8 to 9.0 s) |

The full runs show no regression; they do not by themselves show the fix,
since unfixed `develop` also passed 4 of 4 here. The Stop stress and the new
test are the evidence for cause 1: 8 of 182 Stops hung before, 0 of 1,950
after (plus the new test's 6 of 6 failing runs before, 30 of 30 passing
after). They say little about cause 2: their clips have B-frames and sound
but are small, and at QA's rate (about 1 in 40 to 1 in 100) on QA's clip
they would not be expected to show it.

Determinism of the new test: with the fix there is no path left on which a
Stop races a read (structural: `cancel` touches no AVFoundation object), so
the test cannot hang from this race. That says nothing about a hang with
another cause (see the unexplained hang above); each Stop's 60 s `Deadline`
would fail it by name. Its other checks are the existing R24 ones. 30 of 30
runs is the count, not the argument.

## Build and tests

- Baseline: `swift build --build-tests` "Build complete! (1.05 sec)" at
  `d6be53c2`.
- `swift build --build-tests` (selected Xcode, `/Applications/Xcode.app`):
  "Build complete!", no warnings in the changed files (the one warning is
  pre-existing, see Not filed).
- CI toolchain: `DEVELOPER_DIR=/Applications/Xcode_26.3.app/Contents/Developer
  swift build --build-tests --scratch-path .build-xcode26.3` (a symlink to
  `/Applications/Xcode-26.3.0.app`): "Build complete! (19.36s)", exit 0.
- `Scripts/build-app.sh`: built `build/Gus.app`, exit 0.
- `Scripts/test-app.sh --bundle build/Gus.app`: "8 passed, 0 failed (38 s)"
  (its `export` scenario exports a photo, not a video).
- Scripted video Stop on that bundle (scratch script, not committed): a copy
  with the identifier `com.example.reprotest.i376`, `--library-root` on a
  `photobench` library (one JPEG, three 30 s 1280×720 videos, no sound),
  preferences deleted after; never activated. Nine times `export run
  nowait; stop; await export 60; expect files <out> 0`, then one export run
  to the end (`expect files <out> 1`): exit 0, every check ok. In these nine
  runs Stop worked and left nothing in the app; at a few percent per Stop
  it would rarely have hung before either, so it is not a check that tells
  fixed from unfixed.

## UI and wording

None: no screen, menu or wording changes. Stop does not yet behave as
specified everywhere (R24: the export ends and leaves nothing): QA had 1
Stop of 140 hang on the branch, on a 720p B-frame clip with sound, leaving
its `.partial` and `.sb-` files, cause 1 or 2 not known. The fix's only
other difference a person could notice is that a Stop waits for the frame
being read (milliseconds). `docs/USER_GUIDE.md` unchanged.

## README

No change to requirements, build commands or layout.

## Code review findings (first pass, `code-review.md`)

No defect found in `Sources/`; three findings, all fixed in tests and this
file (no `Sources/` change).

- **C1 (Should fix): fixed.** The hang of an export that was never stopped,
  from the HDR branch's "Pre-existing" notes, is now listed under "Not
  explained", and the determinism claim is narrowed to "cannot hang from
  this race".
- **C2 (Nit): fixed.** `stoppingLeavesNothing` now finishes its `started`
  stream when the export task ends (`defer { started.continuation.finish() }`,
  as the new test does), so an export that fails before 5% fails the test
  at once with its own error instead of waiting out the 240 s `Deadline`
  while holding the video gate.
- **C3 (Nit): fixed.** `stoppingNeverLeavesAnExportWaiting` now checks,
  after each Stop, that the folder holds neither the export's file nor any
  hidden name starting with it (`.<name>.<uuid>.partial` and AVFoundation's
  `….partial.sb-…`), and at the end that the folder holds only the source.
- Runs after the fixes (all bounded with `perl -e 'alarm …'`):
  `swift build --build-tests` "Build complete!", no new warnings;
  `swift test --skip-build --filter VideoExportTests` 5 of 5 passed ("13
  tests in 1 suite passed", 6.2 to 6.3 s each); one full `swift test`
  (stall watch 400 s, `alarm 1500`): exit 0 in 137 s, "2156 tests in 272
  suites passed after … with 1 known issue" and "85 tests in 14 suites
  passed".

## QA findings (first pass, `qa.md`)

- **Q1 (High): recorded, not fixed.** This file no longer says or implies
  that only stopped exports hang or that this branch fixes all of #376:
  see the summary at the top, "Cause 2", and the corrected passages under
  Cause 1 (the C1 bullet, the stress-run reading and the evidence line).
  The second cause is not worked on until the owner decides where.
- **Q2 (Low): fixed, with limits (see C5 below).** New test, now named
  `VideoAudioExportTests/anAddStoppedDuringItsCheckKeepsNothing`: adds a
  two-hour 8 kHz WAV (115 MB in the test's temporary folder), waits until
  the store's incoming copy has the source's size, stops the add half a
  second later, and expects `.cancelled`, an empty store folder and an end
  within its 240 s `Deadline`. Nothing outside the store says when the
  check starts decoding, so the stop is timed. It is not shown to fail
  without the fix; it was asked for coverage of the changed lines.
- Runs after these changes (bounded with `perl -e 'alarm …'`):
  `swift build --build-tests` "Build complete!", no new warnings; the new
  test 10 of 10; `swift test --skip-build --filter "Video|AudioFile"` 3 of 3
  ("141 tests in 19 suites passed", 15.7 to 16.0 s); one full `swift test`
  (stall watch 400 s): exit 0 in 140 s, "2157 tests in 272 suites passed …
  with 1 known issue" and "85 tests in 14 suites passed".

## Code review findings (third pass, `code-review.md`)

No `Sources/` defect; four findings in the new audio test and this file,
all fixed without a `Sources/` change.

- **C5 (Should fix): fixed by saying what the test pins.** What
  `anAddStoppedDuringItsCheckKeepsNothing` checks is that a stop during the
  check ends `.cancelled` and keeps nothing. Where the stop lands depends
  on load:
  - idle, measured by me with a temporary `stderr` line in `ReaderBox`
    (scratch, removed): 20 of 20 runs of the test inside the decode loop,
    about a sixth of the way through (and 15 of 15 runs of an earlier probe
    that stopped 300 ms after the copy, each ending within 3 ms of the
    stop); the reviewer, idle: 5 of 5 inside;
  - the reviewer, all 14 cores busy: 6 of 6 inside, but as the decode began;
  - the reviewer, 28 busy processes: 4 of 5 stopped before the decode
    started, 1 at its start.

  So on a busy machine the decode loop's check seldom runs (measured only
  with 28 busy processes on this 14-core Mac; CI was not measured). A mutation that makes the loop ignore
  the flag passes (the reviewer's M2: 2.05 s against 1.0 s), so the test
  does not pin that the loop stops promptly. I did not add a time bound:
  a correct stop ends within milliseconds here, but a bound tight enough
  to catch M2 (under a second) would be close to a busy runner's
  scheduling delays, and on a busy runner M2 is not reached anyway. The
  test's name, comment and this file now say this; "ends at once" is gone.
- **C6 (Nit): fixed.** The wait for the complete copy now checks whether
  the add has already ended (a flag the add's task sets as it returns) and
  if so returns its result at once. Checked with a throwaway edit of the
  test (an add of a missing file, test only, reverted): it failed in 0.42 s
  on "Expectation failed: result == .cancelled", not after 240 s.
- **C7 (Should fix): fixed.** Cause 2's paragraph now gives QA's counts as
  `qa.md` has them (1 of 140 Stops on the B-frame clip on the branch, none
  of 150 on the other clip; 1 of 36 on `develop`), drops the claim that the
  app can't stop early enough for the race (my own stress hung Stops placed
  from 0.1% to 30%), and moves "the sound pump had finished" to inferred.
- **C8 (Should fix): fixed.** "UI and wording" no longer says Stop behaves
  as specified everywhere; the issue's `export.audio` sample is marked as
  inferred to be a Stop; QA's hung Stop on the branch now stands beside
  "none in 1,950 Stops".
- Runs after these changes (bounded with `perl -e 'alarm …'`):
  `swift build --build-tests` "Build complete!", no new warnings; the audio
  test 10 of 10 (0.97 to 1.0 s); `swift test --skip-build --filter
  "Video|AudioFile"` 2 of 2 ("141 tests in 19 suites passed", 15.6 s); one
  full `swift test` (stall watch 400 s): exit 0 in 144 s, "2157 tests in
  272 suites passed … with 1 known issue" and "85 tests in 14 suites
  passed".

## CI time limits (2026-12-18)

On `bug/ci-test-time-limits-stop-history`, from `develop` at `a3498ee1`
(the merge of this branch). Test-only: nothing under `Sources/`,
`Package.swift` or `.github/` changed.

**What CI showed.** `develop`'s run 50332201131 (macos-26 runner, about 3
cores, paravirtual GPU; the whole run took 710 s against about 128 s here)
failed `stoppingNeverLeavesAnExportWaiting`: "stopping stopped-1-1.mov at
0.0395 did not finish within 60 s", and the other three exports of round 1
at the same moment; the test failed after 431 s. `stoppingLeavesNothing`
passed after 248 s.

**What the 60 s covered and where the time went.**

- Shown (test code): each export's one 60 s `Deadline` began before the
  export was launched and covered all of it: the asset loads, the
  composition and sound, starting the writer and readers, the export up to
  its stop point (19 to 33 frames for round 1, four exports at once), and
  the Stop.
- Shown (log timestamps): the deadline's `sample` is dated 16:16:16, so
  round 1 began at about 16:15:16, and the test ended about 37 s after the
  deadline (the stack sample, on that runner). The gated tests ending just
  before were `stoppingLeavesNothing`, `aRotatedSourceExportsUpright` and
  `variableFrameRatesAreKept`, 248 to 252 s after the 16:09:42 start
  (about 16:13:55).
- Inferred from those: the gate passed to this test at about 16:13:55 (the
  log does not record it), so the clip and round 0 took about 81 s.
- Shown (the stack sample the deadline printed in the job log): no thread
  in `copyNextSampleBuffer`, `Transcode` or an `AVAssetReader`/`Writer`, so
  not the #376 hang. The three `tests.blocking-work` threads were in
  `GainMapAdjustmentTests.liveMatchesSettledForEveryAdjustment`, decoding
  HEIC gain maps (ImageIO, CMPhoto, `VTTileDecompressionSessionDecodeTile`,
  `VTParavirtualizationGuestSupportSendRawMessageToHost`); others were in
  Core Image kernel compiles (`CI::KernelCompileQueue`, `MTLCompiler`) and
  Metal waits. The gain-map suites ran from the start to 614 and 624 s.
- Inferred, not shown: the four exports were waiting, not hung (a pump
  waiting for its writer input to become ready has no thread), behind GPU
  and VideoToolbox work that on this runner all goes to one paravirtual
  host. How the 60 s split between launch, getting to the stop point and
  the Stop is not recorded anywhere.

**Measured here** (a scratch copy with timing lines, not committed; old
test):

| Load | Test | Clip | Getting to the stop point | The Stop |
|---|---|---|---|---|
| idle | 4.2 s | 0.7 s | 0.08 to 0.56 s, rising with the stop point | 0.015 to 0.054 s |
| 56 `yes` + a full `swift test` | 86 s | 15 s | 1.3 to 9.9 s | 0.1 to 2.2 s (longest: the first, at 0.2%) |
| 168 `yes` + a full `swift test` | 119 s | 35 s | 0.4 to 12.5 s | 0.04 to 1.1 s |
| 168 `yes` + three loops of the video and gain-map suites | 124 s | 35 s | up to 17.1 s | up to 1.6 s |

So nearly all of the time is getting to the stop point, which grows with
it; the Stop takes a few seconds at most. No local load came near the 60 s
CI hit (`taskpolicy -b` with 56 `yes` starved the test so far that it had
not written the clip after 12 minutes; stopped at its alarm).

**Where the hang is.** A scratch stress test (not committed) against the
unfixed exporter (`cancelReading` back in `cancel()`), 40 Stops four at a
time, each Stop given 10 s and counted rather than failed:

| Stops spread over | Runs | Hung |
|---|---|---|
| 0.2% to 30% (about the old test's spread) | 3 | 1 of 40 each time, always the Stop at 0.0173 |
| 0.2% to 3% | 3 | 11, 14 and 14 of 40, all between 0.0106 and 0.0214 |

None hung outside 1.1% to 2.1% (frames 6 to 13 of the 20 s clip), on an
idle Mac: all these runs were idle. Under load the range does not hold (see
the second pass, C13, below). The old
test's 6 of 6 failures were all at 0.017 for the same reason: only one of
its 40 Stops fell there. Its 34 Stops past 4% account for about 98% of the
frames its exports encoded, and found nothing.

**What changed, first commit** (`6a3ad8a3`,
`Tests/PhotoCoreTests/VideoExportTests.swift`; the Stops, the budget and
the gated suites' limits changed again after code review, see "Code review
C11 and C12" below):

- Each export now has two deadlines: getting to the stop point has the
  usual `Deadline.seconds` (240 s, "one export … on a busy 3-core
  runner"), with the export cancelled if it runs out; the Stop has its own
  240 s from the moment it is sent, under the old label ("stopping … at …"),
  so a #376 hang still fails by that name. 240 s rather than 60 s: the
  Stop's own time was up to 2.2 s here under load and is not known on CI,
  and the hang is for good, so a longer bound only makes a failing run
  slower.
- 24 Stops (six rounds of four) spread over 0.2% to 4% instead of 40 over
  0.2% to 30%: about six fall in the hang range instead of one, and the
  exports encode about 300 frames before their Stops instead of about
  3,560 (the 600-frame clip is written in both); idle 1.4 s instead of
  4.2 s. Four at a time stays, as the hang was reproduced that way.
- The whole test, the clip included (it had no deadline), runs under one
  `Deadline` of 900 s (`stopBudget`).

**Worst-case time holding the video gate, first commit:** 900 s plus one stack sample
(about 37 s on that runner), whatever happens. Before: up to 600 s for the
ten rounds plus the clip, which had no bound. A #376 hang now fails 240 s
after its Stop. Estimated, not measured, for a runner as slow as run
50332201131: its clip and first round took about 81 s and its second round
more than 60 s, and this test's six rounds are like those two, so roughly 6
to 8 minutes; 900 s leaves room above that, and the Test step's 30 minutes
is far off. `.timeLimit` was not used: Swift
Testing applies it around the test's scoping traits, so it would count the
wait at the video gate too (see Follow-up proposed).

**Runs, first commit** (each bounded with `perl -e 'alarm 1500; exec @ARGV'`):

| Run | Result |
|---|---|
| New test without the fix (scratch copy, `cancelReading` back in `cancel()`) | 6 of 6 failed by name, 258 to 263 s each: "stopping stopped-1-3.mov at 0.0136 did not finish within 240 s" (3 times), at 0.0103, 0.0119 and 0.0169 once each; the stacks show `Transcode.pump` in `copyNextSampleBuffer` (`FigSemaphoreWaitRelative`) |
| New test, idle | 20 of 20 passed, 1.41 to 1.47 s |
| The two tests, filtered, under 168 `yes` + a full `swift test` in another copy, alternating | old test 4 of 4 passed (118 to 128 s); new test 4 of 4 passed (62 to 70 s) |
| Full `swift test` under 168 `yes`, `develop` (old tests; a copy without `.git`) | the old stop test passed (412 s, its wait at the gate included); the run failed: 43 tests of the gated video suites ran out of their ten-minute limits (see Follow-up proposed), the History test at its 60 s, and `InAppHelpTests` AC2 (the copy has no `.git`) |
| Full `swift test` under 168 `yes`, this branch | the new stop test passed (374 s, its wait at the gate included); the run failed: 29 tests of the gated video suites ran out of their ten-minute limits, and two of them then failed their expectations as cancelled |
| `swift test --filter "Video|AudioFile"` | 3 of 3: "141 tests in 19 suites passed" (13.1 to 13.3 s; 15.6 to 16.0 s before) |
| Full `swift test` | 2 of 2, exit 0: "2157 tests in 272 suites passed after 128.3 / 127.6 seconds with 1 known issue" and "85 tests in 14 suites passed" (9.0 s), 140 s each |
| CI toolchain, `DEVELOPER_DIR=/Applications/Xcode_26.3.app/Contents/Developer swift build --build-tests --scratch-path .build-xcode26.3` (a symlink to `/Applications/Xcode-26.3.0.app`) | "Build complete! (15.37s)", exit 0 |

No local load reproduced CI's 60 s miss of the old test: the filtered runs
under load passed both before and after. The full runs under load are the
closest to CI here, and their failures are the gated suites' ten-minute
limits, before and after alike.

Determinism: with the fix no Stop can race a read (structural, above), so
the test cannot hang from this race. Its bounds sit well above what was
measured here under load: a Stop at most 2.2 s against 240 s, getting to a
stop point at most 17.1 s against 240 s, the whole test at most 70 s
(filtered) against 900 s.

**Follow-up first proposed, then taken into this branch (C12 below):** the
gated video suites' ten-minute `.timeLimit`s count each test's wait at the
video gate. Swift
Testing's runner calls `withTimeLimit` around `_applyScopingTraits` for each
test case (`Sources/Testing/Running/Runner.swift`), and `.videoWork` is a
per-case scope. On run 50332201131 the last gated tests ended 505 to 509 s
into their 600 s; in the full runs under load here 43 (`develop`) and 29
(this branch) ran out.

### Code review C11 and C12 (2026-12-18, second commit)

- **C11 (Should fix): fixed.** The Stop's `Deadline.run` returned the
  `#expect`'s `CancellationError?` unused; the call is now `_ = try await
  Deadline.run(…)`. A clean `swift build --build-tests` of a copy (no
  `.build`) prints no warning in a changed file; its only two warnings are
  pre-existing (`SmartAlbumTests.swift:165`, `VirtualCopiesTests.swift:170`).
- **C12 (Should fix): fixed, both parts.**
  - (a) The Stop test's gate hold is cut without leaving the hang range:
    12 Stops (three rounds of four) over 0.8% to 2.6% instead of 24 over
    0.2% to 4%. Seven fall between 1.06% and 2.14% (0.0113 to 0.0211; six
    did before), two lie below and three above as a margin. What is cut:
    Stops further outside the range; in the stress runs above (six runs of
    40, all idle) no Stop outside 1.06% to 2.14% hung. Under load that does
    not hold (C13 below), so this cut does cost coverage on a busy runner.
    The budget (`stopBudget`) goes from 900 s to 420 s. Estimated, not
    measured, for a runner like run 50332201131's: its clip and a round of
    four Stops at 0.2% to 2.5% took about 81 s and the old test's next
    round over 60 s (a floor for that round), so about 3.5 minutes if each
    later round took that long: an estimate, not a floor or a measurement
    for this test, whose rounds stop earlier (C14, C18 below). The clip (600 frames, the
    largest part under load here) stays: the hang range was measured on it.
  - (b) Every `.videoWork` suite or test with a time limit now has
    `.videoTimeLimit` (20 minutes, `Tests/PhotoCoreTests/Support/VideoWork.swift`)
    in place of `.timeLimit(.minutes(10))`: "HDR video to SDR", "Video format
    read from files", "Video look rendering" and "Video audio export", the
    only four. The other gated suites ("Video export", "Video trims",
    "Videos", "Video export job") and the two gated tests have no limit.
    `FailedVideoSaveTests` (PhotoAppTests, not gated) keeps ten minutes; its
    comment now says the video suites carry 20.
- **Why 20 minutes.** A gated test's limit counts its wait at the gate, and
  the last one in the queue waits for all the others. On CI the gated suites
  ended 462 to 503 s into run 49882800822 (`develop` before #419, no
  `stoppingNeverLeavesAnExportWaiting`) and 487 to 521 s into run
  50332201131, where the old Stop test held the gate about 178 s before it
  failed. Taking about 500 s for the other gated tests, the worst wait on
  such a runner is the new Stop test at its budget plus a stack sample
  (about 460 s): about 960 s, under 1,200 s by about 240 s. The expected
  case (the Stop test at about 3.5 minutes, an estimate: C18) is about 710 s.
- **What worst case remains, and the 30-minute step.** CI's Test step
  (`timeout-minutes: 30`, `.github/workflows/build.yml`, not changed)
  builds the tests (317 s in run 50332201131) and runs them (710 s there,
  ended by the "MemoryHeavy" suite, not the gate chain, which ended at
  521 s), and on signal 11 runs them a second time. With the gate chain at
  its worst (about 960 s) one run comes to about 16 minutes and the step
  to about 21.5; a signal-11 retry on top of that would pass 30 minutes.
  The retry is a second plain `swift test` in the same step
  (`build.yml`), so it rebuilds nothing and is the test run again, about 12
  minutes there: run 50332201131's step (17.6 minutes) plus such a retry
  was already about 30 minutes before this change, so with a retry the
  step limit was and stays the binding one. Without a retry it is not. For
  a gated wait with no `Deadline` that never ends, the limit now records
  its issue and cancels the test after 20 minutes of test time instead of
  10 (about 25.5 minutes into the step); a wait that honours cancellation
  ends there, and one inside the gate that ignores it keeps holding the
  test and the gate up to the step's limit, as before (C15). A test still
  waiting at the gate holds only itself: it keeps its place, takes the gate
  when its turn comes and runs already cancelled (C19).
- **Not done, proposed instead:** taking the gate outside the time limit.
  Swift Testing applies a test function's own scoping (`testCase == nil`)
  outside the per-case `withTimeLimit`, so `VideoWorkTrait.scopeProvider`
  could take the gate per test function instead of per case. The cost: the
  cases of a parameterized gated test (`arguments: [false, true]` in "HDR
  video to SDR" and "Video look rendering") would then run side by side
  inside the gate, which is what the gate exists to prevent (#369), unless
  each such test is also `.serialized`. Small, but it changes how video
  tests run together; left for the owner.

**Runs, second commit** (each bounded with `perl -e 'alarm 1500; exec @ARGV'`):

| Run | Result |
|---|---|
| Clean `swift build --build-tests` (a copy with no `.build`) | "Build complete! (62.25 sec)"; no warning in a changed file |
| Stop test without the #376 fix (that copy, `cancelReading` back in `cancel()`) | 3 of 3 failed by name, 258 to 265 s: "stopping stopped-0-3.mov at 0.0129 did not finish within 240 s" each time; the stacks show `Transcode.pump` in `copyNextSampleBuffer` |
| Stop test, idle | 20 of 20 passed, 1.07 to 1.11 s |
| `swift test --filter "Video|AudioFile"` | 3 of 3: "141 tests in 19 suites passed" (12.7 to 13.3 s) |
| Full `swift test`, idle | exit 0 in 140 s: "2157 tests in 272 suites passed after 127.841 seconds with 1 known issue" and "85 tests in 14 suites passed" |
| Full `swift test` under 168 `yes`, this branch | exit 0 in 1,121 s: "2157 tests in 272 suites passed after 1002.424 seconds with 1 known issue", "85 tests in 14 suites passed"; no time limit ran out. The Stop test passed after 286 s (its wait included); the last gated suite ended at 1,002 s, past ten minutes and under twenty |
| Full `swift test` under 168 `yes`, `develop` (`a3498ee1`, a copy without `.git`), same load session | exit 1 in 1,074 s: 39 gated tests ran out of their ten-minute limits (10 in "HDR video to SDR", 10 in "Video format read from files", 10 in "Video look rendering", 6 in "Video audio export", and 3 more of "Video look rendering" in `VideoLoupeLookTests.swift`), the History test of #415 at its 60 s, and `InAppHelpTests` AC2 (the copy has no `.git`); the old Stop test passed after 453 s. Before against after under this load: 39 gated tests out of time against 0 |
| CI toolchain, `DEVELOPER_DIR=/Applications/Xcode_26.3.app/Contents/Developer swift build --build-tests --scratch-path .build-xcode26.3` | "Build complete! (35.03s)", no warning in a changed file |

### Code review, second pass: C13 to C16 (2026-12-18, third commit)

Comments and this file only; the Stops, their range, the budget and the
limits are unchanged (whether to go back to 24 Stops is with the owner).

- **C13 (Should fix): fixed.** The 1.06% to 2.14% range was measured idle
  only, and the test's comment and this file now say so. Code review's
  measurements (scratch copies with #376 put back, not mine): under heavy
  load hangs were seen anywhere from 0.20% to 6.0%, less often than idle;
  the narrowed test passed one of two loaded runs, and failed 3 of 3 idle
  and 3 of 3 inside a full `swift test`. So a pass on a busy or slow
  runner, CI included, does not show that #376 is gone; the test guards it
  in the conditions it was shown in (idle, and full runs on this Mac, as
  the pre-push hook runs them). The reviewer estimates, from about one hang
  in 20 loaded Stops wherever they fell, that 12 Stops catch #376 in about
  half of loaded runs and 24 in about 70%; that is the reviewer's estimate,
  not a measurement. Keeping 12 is a trade-off against gate time, now a
  question for the owner.
- **C14 (Nit): fixed, then reworded by C18.** The 60 s is a floor for run
  50332201131's second round, which ran out of it. The new
  rounds go to at most 16 frames against that round's 19 to 33, which
  points to shorter rounds. Both are now said in the comment and above.
- **C15 (Nit): fixed.** `.videoTimeLimit`'s comment and the step paragraph
  above now say that the limit records an issue and cancels the test, and
  that a wait which ignores cancellation keeps holding the test (for the
  gate's own wait, see C19). The retry arithmetic: `build.yml`'s retry
  is a second plain `swift test` in the same step, which rebuilds nothing,
  so it is the test run alone (about 12 minutes there), and 17.6 + 12 is
  about 30 minutes; 17.6 + 17.6 would have been 35.
- **C16 (Nit): fixed.** `FailedVideoSaveTests`' comment now says the four
  video suites with limits ran 462 to 521 s on runs 49882800822 and
  50332201131 and carry 20 minutes, in place of #410's 255 to 460 s and
  "the video suites".

**Runs, third commit** (bounded with `perl -e 'alarm 1500; exec @ARGV'`):

| Run | Result |
|---|---|
| Clean `swift build --build-tests` in an empty scratch path | "Build complete! (63.43 sec)"; the only warnings are the pre-existing `SmartAlbumTests.swift:165` and `VirtualCopiesTests.swift:170` |
| Stop test, idle | 5 of 5 passed, 1.09 to 1.14 s |
| `swift test --filter "Video|AudioFile"` | "141 tests in 19 suites passed after 12.969 seconds" |

### Code review, third pass: C17 to C19 (2026-12-18, fourth commit)

Comments and this file only; the Stops, range, budget and limits are
unchanged, and keeping 12 Stops or going back to 24 is still open with the
owner.

- **C17 (Nit): fixed.** The Stop test's comment no longer says that idle
  and full runs here show #376 gone. It now says what was shown: it caught
  #376 every time, 3 of 3 idle and 3 of 3 inside a full run, which shows it
  catches it often there, not always.
- **C18 (Nit): fixed.** The 60 s is a floor for the old test's second round
  only. The 3.5 minutes is now called an estimate built from that floor
  (if each later round took as long), neither a floor nor a measurement
  for this test, whose rounds stop earlier (at most 16 frames against 19 to
  33) and whose third round has no CI figure. Changed in the `stopBudget`
  comment and the C12 and "Why 20 minutes" passages above.
- **C19 (Nit): fixed.** Checked against `VideoWorkGate`: `enter()` waits in
  `withCheckedContinuation` with no cancellation handler, and `leave()`
  resumes the first waiter. So a test whose limit fires while it waits at
  the gate is cancelled but keeps waiting and its place; it takes the gate
  at its turn and runs its body already cancelled. It does not hold the
  gate meanwhile. A wait inside the gate that ignores cancellation is the
  case that keeps holding the gate. Changed in `.videoTimeLimit`'s comment
  and the step paragraph above.

Build (bounded with `perl -e 'alarm 1500; exec @ARGV'`): a clean `swift
build --build-tests` in an empty scratch path, "Build complete! (67.13
sec)"; the only warnings are the pre-existing `SmartAlbumTests.swift:165`
and `VirtualCopiesTests.swift:170`.

### Owner ruling: 12 Stops (2026-12-18)

The owner ruled on the question left open above: the Stop test keeps 12
Stops and does not go back to 24. The weaker guard on a busy or slow runner
(C13) is accepted. The fourth review pass's optional Nit C20 was left as it
is. Final checks on the branch tip: full `swift test` passed (2157 tests in
272 suites with 1 known issue, #346; 85 tests in 14 suites) and
`Scripts/build-app.sh all` built both bundles. No QA pass was run: the
change is tests and docs only.

## Not filed

- `VirtualCopiesTests.swift:170` warns that a `#require` is redundant
  (pre-existing, not touched here).
- `stoppingLeavesNothing` keeps one 240 s deadline over its whole export
  (launch to the end of the Stop). It passed on CI (248 s with its wait at
  the gate) and stops at 5%, outside the hang range, so it is not a check of
  #376; left alone.
