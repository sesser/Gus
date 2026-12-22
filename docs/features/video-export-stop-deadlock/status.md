Issue: #376 · Complexity: Hard

# A stopped video export can wait forever in `cancelReading`: status

Status: Done (2026-12-22), on `bug/video-export-stop-deadlock`, cut from
`develop` at `06ace366`. One decision to confirm, under **Questions**.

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

- **Shown: it is the sound's reader.** The frame is `Transcode.run + 112` at
  an address ending in `1dc`. This commit built here with Xcode 26.3 has
  the second of the two `cancelReading` calls at that offset (`…17cd1dc`,
  return address `…17cd1e0`). So the picture's reader had been cancelled; none
  of its threads (`videomentor`, `videomediaconverter`) is in the sample,
  and they are in a sample of a running export.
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
Core Media stall. It makes a Stop independent of it.

**Fix.** An export that ends early, by Stop or by a failure, is taken apart by
`ReaderTeardown` (`Sources/PhotoCore/Video/ReaderTeardown.swift`) on a Dispatch
queue of its own, never the cooperative pool:

1. `writer.cancelWriting()`, waited for in full: it stops the writer and
   removes its file;
2. the readers' `cancelReading()`, waited for at most 5 seconds;
3. the export then removes what is left (R24) and ends, as before.

A normal Stop is as before: the readers stop in milliseconds, and the source is
no longer being read when the export ends. If one never stops, the Stop ends
after 5 seconds, still with no file. The cost is then one thread and that
export's readers and writer in memory until the app quits.
`AudioFileStore`'s check of an added file uses the same helper.

Failures now take the same path. Before, a failed export could leave a reader
still reading to be torn down by its `dealloc`, on the cooperative pool.
Exports that complete are untouched: no pipeline version or golden change.

**The test that fails without the fix:**
`VideoExportTests/aStopEndsThoughTheReadersDoNot`. It replaces the readers'
cancel (`VideoExporter.readerTeardown`, internal) with one that waits until the
Stop is over, allows it 0.1 s instead of 5, and expects the Stop to end with
`CancellationError` and no file, and both readers then to be cancelled on
`reader.teardown`. With the old order
put back in a scratch copy it failed 3 of 3, by name: "stopping an export whose
readers don't stop did not finish within 240 s".

**Determinism.** Structural: the block is a semaphore the test holds, not Core
Media's race, and the Stop is sent from the picture's own pump, so it lands at
a set frame on any machine. The test shows that a Stop does not depend on
`cancelReading`; it does not show that Core Media's stall is gone.

## Limits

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
  `/Applications/Xcode-26.3.0.app`): "Build complete! (59.46s)", exit 0.
- No new warnings in either. The two there are pre-existing
  (`SmartAlbumTests.swift:165`, `VirtualCopiesTests.swift:170`).
- Not run: `Scripts/build-app.sh`, `Scripts/test-app.sh`, and a Stop in the
  app.

## Questions

- **For the owner: is it right to leave a stuck reader behind after 5 seconds?**
  Stop has to end, and `cancelReading` can't be relied on to, so a limit is the
  only way found to give both. 5 seconds is a choice: whole Stops took up to
  1.2 s here, and 4.8 s with sixteen at once under 100 busy processes. A
  reader that is only slow finishes by itself after the limit. The alternative is no limit: the
  rest of the app would keep running, but a stuck export would never end.

## UI and wording

None. `docs/USER_GUIDE.md` unchanged.

## README

"A video export can crash or hang while the Mac is busy (#376)" stays true: the
unstopped hang is open. No change to requirements, build commands or layout.

## Not filed

- `VideoFrameTimes.readStarts` reads on the cooperative pool and, when
  cancelled, leaves its reader to `dealloc`. It reads the sample table and no
  media data, and has not been seen to hang.
- `HDRVideoTests.ReadingSession` cancels its reader on a Dispatch thread, only
  after its test has already failed at its deadline. Left as it is.
