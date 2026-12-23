Issue: #376 · Complexity: Hard

# A stopped video export can wait forever in `cancelReading`: status

Status: Done (2026-12-22), on `bug/video-export-stop-deadlock`, cut from
`develop` at `06ace366`. The owner signed off on commit `7ec33a18` on 2026-12-22
and ruled to keep the 5 s limit (**Questions**). C7, the last finding
open before the pull request, was closed by a CI run (**Review findings**).

This is the third hang recorded on #376, and the only one fixed here:

| Hang | State |
|---|---|
| Stop cancelled the readers while a read ran | Fixed by PR #419 (`docs/features/video-export-crash-under-load/`) |
| **Stop's own `cancelReading` never returns, after both pumps have** | **Contained here** |
| An export that was never stopped hangs in `copyNextSampleBuffer` | Open; seen again here (below), so this branch does not close #376 |

## Bug

**Steps.** Stop a video export with sound soon after it starts, on a very busy
Mac with few cores. Seen once: CI run 51114543972 (`develop` at `06ace366`,
macOS 26.7.3, Xcode 26.3, 3 cores), in
`VideoExportTests/stoppingNeverLeavesAnExportWaiting`, on three of the four
exports stopped at about 1%.

**Expected.** The export stops within a moment and leaves no file (R24).

**Actual.** The export never ends. Each of the three held one of the three
threads of Swift's cooperative pool, so no task in the process could run:
1,256 started tests never finished, and the watchdog ended the run. In the app
each such Stop would hold one of those threads for good, and its job would
never finish.

**Root cause.**

*Ours, shown:* `Transcode.run` called `cancelReading()` synchronously, on the
cooperative pool, and could not end until it returned. When it does not
return, the export hangs and its thread is lost to every other task.

*Core Media's, not known:* why `cancelReading()` did not return. From the
sample (`evidence/sample-1-13810-swiftpm-testing-helper.txt`; a second one 20 s
later was identical, 0% CPU):

- **Shown: it is the sound's reader.** The frame is `Transcode.run + 112`,
  `VideoExporter.swift:311`, the second of the two `cancelReading` calls.
  `sample` prints return addresses: in `06ace366` built here with Xcode 26.3,
  the picture's cancel (line 310) returns at `+100` and the sound's at `+112`.
  So the picture's reader had been cancelled; none of its threads
  (`videomentor`, `videomediaconverter`) is in the sample, and they are in a
  sample of a running export.
- **Shown: the wait.** `cancelReading` waits for a mutex in
  `FigMediaProcessorWaitUntilCompletelyStopped`. One thread per stuck reader,
  on `com.apple.coremedia.boss.makedataready.shared`, waits in
  `CMSampleBufferMakeDataReady` → `FigReadSchedulerExpediteRequest` for a read
  of the source file. No thread is doing that read.
- **Inferred:** the thread preparing sample data holds that mutex, and the read
  it waits for was lost. On macOS 27.3 that wait ends only when Core Media's
  read scheduler runs a completion on a queue of its own, and there is one
  scheduler per storage device, shared by all readers. That would fit three
  exports stopping together. It was read from 27.3's code, not 26.7.3's, and
  no fault was found in it.
- **Shown: our calls keep the documented rules.** Both pumps had returned
  (no `export.video` or `export.audio` thread), so no `copyNextSampleBuffer`
  was running, which is all `AVAssetReader.h` asks of `cancelReading`.
  `markAsFinished` was called from each input's own queue, after which
  `AVAssetWriterInput.h` promises no further block.

**Not reproduced.** None of 1,248 Stops of the unfixed exporter hung on this
Mac (macOS 27.3, 14 cores); see Runs. So the fix is not shown to prevent the
Core Media stall. It lets a Stop end when the stall is in `cancelReading`. A
Stop of an export already stuck in a read still never ends (**Limits**).

**Fix.** An export that ends early, by Stop or by a failure, is taken apart by
`ReaderTeardown` (`Sources/PhotoCore/Video/ReaderTeardown.swift`) on a Dispatch
queue of its own, never the cooperative pool:

1. `writer.cancelWriting()`, waited for in full: it stops the writer and
   removes its file;
2. the readers' `cancelReading()`, waited for at most 5 seconds; if that runs
   out, an error is logged (category `video`), the only trace of it;
3. the export then removes what is left (R24) and ends, as before.

A normal Stop is as before: the readers stop in milliseconds, and the source is
no longer being read when the export ends. If one never stops, the Stop ends
after 5 seconds, still with no file. The cost, until that reader stops or the
app quits:

- one thread, and that export's readers and writer in memory;
- the source video stays open. Shown in code review with a cancel that blocks:
  `lsof` listed the source after the Stop had ended, and no longer did once the
  cancel returned. So macOS may refuse to eject an external disk that holds it
  (inferred, not tried).

All this starts only once both pumps have returned, and that wait has no limit
(**Limits**). `AudioFileStore`'s check of an added file uses the same helper.

Failures now take the same path. Before, a failed export could leave a reader
still reading to be torn down by its `dealloc`, on the cooperative pool.
Exports that complete are untouched: no pipeline version or golden change.

**The test that fails without the fix:**
`VideoExportTests/aStopEndsThoughTheReadersDoNot`. It replaces the readers'
cancel (`VideoExporter.readerTeardown`, internal) with one that waits until the
Stop is over, allows it 0.1 s instead of 5, and expects the Stop to end with
`CancellationError` and no file, both readers then to be cancelled on
`reader.teardown`, and the error to be in the log. With the old order put back
in a scratch copy it failed 3 of 3, by name: "stopping an export whose readers
don't stop did not finish within 240 s". With only the log line taken out it
failed 1 of 1 at the log check (its wait cut to 15 s for that run).

**Determinism.** Structural: the block is a semaphore the test holds, not Core
Media's race. The Stop is sent from the picture's own pump and offered again at
every frame, so it lands within the clip, with both readers still reading,
though not at a set frame. The log line names the test's own 0.1 s, so no other
export's matches; it is written before the Stop ends, and the test asks for it
again until the log daemon has it, for up to 240 s, as two older tests do for
theirs. The test shows that a Stop does not depend on `cancelReading`; it does
not show that Core Media's stall is gone.

**The failure path (QA Q1).** Two more tests in `VideoExportTests` run an
export that fails inside `Transcode.run`. No source change was needed.

| Test | How it fails | Catches | Doesn't catch |
|---|---|---|---|
| `aSourceThatFailsPartWayLeavesNothing` | The clip's middle fifth is overwritten: its sound stops decoding after the export has started writing | A failure that is not reported, never ends (240 s), crashes in the teardown or leaves a file | A missing teardown: both readers have ended by then, and `export` removes its hidden file itself |
| `aFailureCancelsTheReaderStillReading` | The sound is in a format with no decoder: its reader refuses to start when the picture's already has | A missing teardown, or a cancel on the cooperative pool | A missing `cancelWriting`, for the same reason. It fails at the start, not part-way |

QA expected that a failure with a reader still reading needs a full disk; the
second clip gives one without. Checked by changing a scratch copy: with
`tearDown` not called, and with the cancel done in place instead of on
`reader.teardown`, the second test failed (1 of 1 each) and the first passed.
With only `cancelWriting` taken out both passed. A writer that fails while both
readers read (QA's full disk, S5) still has no automated test.

*Determinism.* Structural for the order of events; time enters only through
each test's `Deadline` (240 s). The damage is at fixed places in the file's
media, clear of its index, and the test waits for the export's own end. The
second fails before anything is read, so the picture's reader can't have ended.
It reads the recorded cancel when the export ends, and an export may end
without it once `ReaderTeardown`'s limit runs out. At the app's 5 s a slow
cancel would have failed the test as if the teardown were missing (C6), so the
test sets the limit to twice its deadline: a slow cancel passes, and one that
never returns fails by name at the deadline, with stacks. `Failure.failed`, which both expect, is
thrown only inside `Transcode`, so neither can pass without reaching the
branch. A temporary print in that branch (scratch copy, not committed) showed
it in every one of 120 runs, with the same states each time: sound failed;
picture ended in the first test, still reading in the second. What the tests
do rest on is how AVFoundation answers these two clips. That was seen on macOS
27.3, and in one run on CI's macOS 26 (C7, closed).

## Limits

- **A Stop still waits, without limit, for both pumps to return.** A pump sees
  the Stop only before its next read. So stopping an export that is already
  stuck in `copyNextSampleBuffer` (the open hang, below) never ends: `tearDown`
  is not reached and the 5 seconds don't apply. If the inference above is right
  (one read scheduler per disk), that is likeliest beside or after a stalled
  export. The writer can't be cancelled while an append may follow, so this
  belongs to the open part of #376. Cancelling `AudioFileStore`'s check
  waits for its read in the same way.
- After such a stall, other reads of the same disk in the app may be stuck too
  (one scheduler per device, above). Not known: no stalled process was
  available to try.
- A Stop still waits for `cancelWriting()`. No sample has shown it stuck.

## Runs

This Mac: macOS 27.3 (26C62), 14 cores. It was shared with other work, so
"idle" means no load added. Stops and exports were made by a scratch program
(not committed) calling `VideoExporter`; a Stop or export counted as hung after
20 to 60 s.

**Trying to reproduce the stall: Stops of the unfixed exporter**

| Conditions | Stopped | Hung |
|---|---|---|
| Four at once, Stops at 0.2% to 3% | 200 | 0 |
| The same, source evicted from the file cache | 200 | 0 |
| Sixteen at once, evicted | 320 | 0 |
| Sixteen at once, evicted, 100 busy processes | 240 | 0 |
| Four at once (three runs of 48) | 144 | 0 |
| Four at once, every read of the source slowed by about 2, 20 or 100 ms | 144 | 0 |

If the stall happened here at all, these runs bound it at about 1 Stop in 400
(95%). Three more loaded runs were cut off by their time limit before they
printed a count, and are left out.

**With the fix**

| Run | Result |
|---|---|
| `aStopEndsThoughTheReadersDoNot`, old order put back | failed 3 of 3 by name, at its 240 s deadline |
| It and the three other Stop tests, idle | 20 of 20 |
| Video suites (`--filter "Video\|AudioFile"`, 142 tests in 19 suites), idle | 20 of 20 |
| Video suites, 28 busy processes | 6 of 6 (201 to 310 s each) |
| Full `swift test` (limit 25 minutes) | 3 of 3, 140 to 151 s: 2,230 tests in 277 suites with 1 known issue (#346), and 100 tests in 17 suites |

After the review fixes (the log line and its check):

| Run | Result |
|---|---|
| `aStopEndsThoughTheReadersDoNot`, idle | 20 of 20 |
| Video suites, 142 tests in 19 suites | 1 of 1, 15 s |
| Full `swift test` (limit 25 minutes) | 1 of 1, 148 s: the same counts and known issue |

After QA (the two failure tests; no source change):

| Run | Result |
|---|---|
| The two tests, no load added | 100 of 100, failure branch reached 100 times by each |
| The two tests, 28 busy processes | 20 of 20, branch reached 20 times by each |
| The two tests, built with Xcode 26.3, run here | 1 of 1 |
| Video suites (144 tests in 19 suites, and 1 in 1), partly beside those 28 processes | 3 of 3, 19 to 203 s |
| Full `swift test` (limit 25 minutes) | 1 of 1, 143 s: 2,232 tests in 277 suites with 1 known issue (#346), and 100 tests in 17 suites |

After the third review pass (C6; the test's limit only, no source change):

| Run | Result |
|---|---|
| The two failure tests, no load added | 50 of 50 |
| Scratch copy, a cancel that takes 5.5 s: limit 5 s, as before | failed 1 of 1, no cancel recorded |
| The same cancel, limit 480 s, as now | passed 1 of 1 |
| Scratch copy, a cancel that outlasts the test: deadline cut to 10 s, limit 20 s | failed 1 of 1, by name at the deadline |
| Video suites (144 tests in 19 suites, and 1 in 1) | 1 of 1, 19 s |
| Full `swift test` (limit 9.5 minutes) | 1 of 1, 180 s with the build check: 2,232 tests in 277 suites with 1 known issue (#346), and 100 tests in 17 suites |

Before the push (`develop` at `cd1043ec` merged in, no conflicts: `97fa9507`),
run by the main session:

| Run | Result |
|---|---|
| Full `swift test` | passed: 2,261 and 105 tests, 1 known issue |
| `Scripts/build-app.sh all` | exit 0 |
| Pre-push hook | passed: both Xcodes, the Intel build, `test-app.sh` 9 of 9 |

On CI (C7): `build.yml` run
[51212103309](https://github.com/sesser/Gus/actions/runs/51212103309), started
by `workflow_dispatch` on 2026-12-23 UTC at `97fa9507`, macOS 26 with Xcode
26.3. Both jobs succeeded. Times include the wait at the video gate on a slow
runner:

| Test step | Result |
|---|---|
| `aFailureCancelsTheReaderStillReading` | passed after 135.7 s |
| `aSourceThatFailsPartWayLeavesNothing` | passed after 401.1 s |
| `stoppingNeverLeavesAnExportWaiting` | passed after 417.2 s |
| `aStopEndsThoughTheReadersDoNot` | passed after 424.1 s |
| Whole run | passed after 723.7 s: 2,366 tests in 296 suites with 1 known issue (#346) |

The run's log has no watchdog message, no signal-11 retry and no "left behind"
line. This is one run: it shows that the two failure tests' clips behave on
macOS 26 as on 27.3, and says nothing about how often Core Media's stall occurs.

A first version of the fix did not wait for the readers at all. 1,480 Stops of
it left no file and none hung, but one of 15 idle runs of the video suites
failed: an export that was never stopped (`burst.mov` in
`theAddedFileStartsAtTheInPointAndStopsAtTheOutPoint`) hung in
`copyNextSampleBuffer`, right after a test that stops an audio reader. That is
the open hang below, but a reader still stopping while the next export starts
could not be ruled out as making it likelier. So the fix now waits, up to its
limit. To check the final version, a Stop was followed at once by an export
that was never stopped, 2,000 times each on the old code and the new: none hung
on either.

## The hang of exports that were never stopped (open)

Reproduced twice on this Mac. Once in the suite run above. Once with QA's clip (20 s 1280×720 H.264 with B-frames,
AAC sound; S1 in `../video-export-crash-under-load/qa.md`) and the unfixed
exporter: export 247 of a loop, four at a time, was still waiting after 60 s in
`copyNextSampleBuffer` on `export.video`, every other thread idle. No thread
was in `CMSampleBufferMakeDataReady`, so it is not shown to be the same stall.

Tried, inconclusive: giving the sound's reader its own `AVURLAsset` instead of
the one the picture's reader uses. It can't be the whole cause: the sound of
`burst.mov` comes from another file altogether. 0 of 750 exports hung with it,
against 1 of about 1,000 without (0 of the 756 run side by side with it). Not
included in the fix.

## Build and tests

- `swift build --build-tests` (Xcode 27 toolchain): "Build complete!".
- CI toolchain: `DEVELOPER_DIR=/Applications/Xcode_26.3.app/Contents/Developer
  swift build --build-tests --scratch-path .build-xcode26.3` (a symlink to
  `/Applications/Xcode-26.3.0.app`): "Build complete! (59.46s)", exit 0. After
  the review fixes, incremental: "Build complete! (18.92s)", exit 0. With
  the two failure tests, incremental: "Build complete! (31.03s)", exit 0. After
  C6, incremental: "Build complete! (17.98s)", exit 0.
- No new warnings in either. The two there are pre-existing
  (`SmartAlbumTests.swift:165`, `VirtualCopiesTests.swift:170`).
- `Scripts/build-app.sh all` and `Scripts/test-app.sh` passed before the push
  (**Runs**). Not run: a Stop in the app.

## Questions

- **For the owner: is it right to leave a stuck reader behind after 5 seconds?**
  Stop has to end, and `cancelReading` can't be relied on to, so a limit is the
  only way found to give both. 5 seconds is a choice: whole Stops took up to
  1.2 s here, and 4.8 s with sixteen at once under 100 busy processes. A
  reader that is only slow finishes by itself after the limit. One that never
  stops also keeps the source video open, so an external disk may not eject
  until the app quits (**Fix**). The alternative is no limit: the rest of the
  app would keep running, but the same things would be held and the stuck
  export would never end.

  **Answered: the owner ruled on 2026-12-22 to keep the 5 s limit**, and signed
  off on commit `7ec33a18`.

## Review findings

First pass (`code-review.md`), all fixed; for the reviewer to confirm.

| # | What was done |
|---|---|
| C1 | Fix and Limits say that a Stop of an export stuck in a read never ends. No code change. |
| C2 | `ReaderTeardown` logs an error when the limit ends the wait, with no file name; `aStopEndsThoughTheReadersDoNot` checks for it. |
| C3 | The open source file is in Fix, in the owner's question and in the doc comment. |
| C4 | Determinism and the test's comment say where the Stop lands. |
| C5 | Return addresses checked again in a build of `06ace366`: `+100` and `+112`, as the reviewer found. |

Third pass, of the two failure tests:

| # | State | What was done |
|---|---|---|
| C6 | Fixed; for the reviewer to confirm | `aFailureCancelsTheReaderStillReading` sets `readerTeardown.grace` to `2 * Deadline.seconds`, and Determinism is corrected. The reviewer proposed `Deadline.seconds`. Two timers of the same length, started moments apart, leave their order to Dispatch, and if the teardown's came first the failure would again look like a missing teardown. That was not seen (8 of 8 failed by name with both at 10 s); doubling it rules it out. The app's 5 s is unchanged. |
| C7 | Closed 2026-12-23 (UTC) | Both failure tests passed on CI's macOS 26, in `build.yml` run 51212103309 at `97fa9507`. See **Runs**. |

Not needed, as both passed. If one ever fails there because AVFoundation
answers its clip differently, the reviewer's fallback for C7 is to skip that test where its premise doesn't hold:
an `.enabled(if:)` with a reason, whose condition writes the clip and asks a
reader set up as `Transcode`'s, under a `Deadline`, whether it refuses to start
(or fails part-way). The condition must not go through `VideoExporter`, or a
broken exporter would skip its own test. `systemReadsSmallXTrans` in
`GPUDemosaicDecodeTests` is the pattern.

QA (`qa.md`):

| # | What was done |
|---|---|
| Q1 | Two tests added: a clip damaged part-way, and a failure with a reader still reading. See **The failure path** in Fix. |

## UI and wording

None. `docs/USER_GUIDE.md` unchanged.

## README

"A video export can crash or hang while the Mac is busy (#376)" stays true: the
unstopped hang is open. No change to requirements, build commands or layout.

## Proposed issue

For the owner to pick at sign-off. Found while writing Q1's test; not caused by
this branch, and not changed by it.

At sign-off (2026-12-22) the owner said "not now" to filing it.

- **A video with a damaged picture exports with frames missing and no error**
  (Bug). AVFoundation leaves out the frames it can't decode and its reader still
  ends `completed`, so the export counts as done. On `develop` (`06ace366`), a
  silent 4 s clip with its middle fifth overwritten exported "successfully" with
  about 81 of 120 frames (80 to 82 in code review, on this branch). It is the
  video composition output that says nothing: a plain `AVAssetReaderTrackOutput`
  failed on the same clip with "Cannot Decode" (code review). With sound it is reported, but only because the sound fails
  too. Clears the bar as wrong export output: nothing tells the person the copy
  is incomplete. The original is not touched.

## Not filed

- `VideoFrameTimes.readStarts` reads on the cooperative pool and, when
  cancelled, leaves its reader to `dealloc`. It reads the sample table and no
  media data, and has not been seen to hang.
- `HDRVideoTests.ReadingSession` cancels its reader on a Dispatch thread, only
  after its test has already failed at its deadline. Left as it is.
