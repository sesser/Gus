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

## Not filed

- `VirtualCopiesTests.swift:170` warns that a `#require` is redundant
  (pre-existing, not touched here).
