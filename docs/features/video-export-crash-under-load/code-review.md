# Video export can crash or hang while the Mac is busy: code review

Owner: code-reviewer. Date: 2026-12-17. Step 4 of `docs/WORKFLOW.md`.
Reviewed: `bug/video-export-crash-under-load`, `d6be53c2..d680bc0d`. Build and tests:
`swift build --build-tests` complete; `VideoExportTests` 13 of 13 passed; `--filter "Video|AudioFile"`
140 tests in 19 suites passed (14.8 s); full `swift test` "2156 tests in 272 suites passed … with
1 known issue" (127 s) and "85 tests in 14 suites passed" (8.8 s).

## Verdict

Ready for QA once C1 is fixed. The fix is correct and complete for the race it names: the header
text is real, every `cancelReading` and `cancelWriting` now runs only after `markAsFinished` on
both inputs, and the new test fails without the fix (3 of 3 runs) for the stated reason and passes
with it. C1 asks `status.md` to record one earlier observation that the Stop race does not explain,
so the issue does not close on a stronger claim than the evidence supports.

## Findings

| # | Severity | Where | Finding | Failure | Rule |
|---|---|---|---|---|---|
| C1 | Should fix | `docs/features/video-export-crash-under-load/status.md:49-75`, `:155-158` | The Bug section's Steps cite `docs/features/hdr-video-first-frame/status.md` "Pre-existing", but leave out one observation it records (line 263): a hang of an export that was **not** stopped, "the video pump blocked in `copyNextSampleBuffer`, the stuck export `aTrimIsExactToTheFrame`'s `out.mp4`". `aTrimIsExactToTheFrame` never cancels its export (`VideoExportTests.swift:81-100`, through `export(_:…)` at :67-77, which cancels only after its 240 s deadline has already passed). This fix does not explain that hang. It happened before the `.videoWork` gate, when `stoppingLeavesNothing` could have run alongside it, but nothing shows that a cancel on one export's reader can stop another export's read. The determinism paragraph also says the new test "cannot hang". That holds for this race only. | Someone reading the Bug section would close #376 believing every recorded hang was a Stop. If an unstopped export hangs again, nothing in the record points back to the 2026-12-09 observation. | `docs/WORKFLOW.md` Bug fixes (root cause); the Bug section's own shown / inferred / not explained split; **Determinism claims** |
| C2 | Nit | `Tests/PhotoCoreTests/VideoExportTests.swift:372-378` | `stoppingLeavesNothing`'s `started` stream is never finished when the export fails before 5 %. The new test handles this with `defer { progressed.continuation.finish() }` (:410), but this test does not. | An export failing early (for example the VideoToolbox failures the gate exists for) shows up as "stopping the export of long.mov did not finish within 240 s" and holds the video gate for 240 s, instead of failing at once with the export's own error. | Tests: deadlines that fail by name |
| C3 | Nit | `Tests/PhotoCoreTests/VideoExportTests.swift:425` | The new test checks only that the final `stopped-r-i.mov` is absent. It does not check for the hidden `.stopped-r-i.mov.<uuid>.partial` file or the `….sb-…` files the writer leaves (`removeLeftovers`), although its doc comment says "no file". The test's 40 stop points, from 0.2 % on, cover R24 more widely than `stoppingLeavesNothing`'s single point. | None found today. A scratch copy with the check added passed 10 of 10 runs (400 Stops, 0 leftovers). Without the check, a future leftover at an early stop point would go unseen. | R24 "Stop leaves no file, partial or whole" |

## Questions

- For the main session or the owner: with C1 recorded, should #376 close on merge, with a note to
  reopen if a hang recurs whose `sample` shows no Stop (no `stopped…`/`long.mov` export in flight)
  or shows `copyNextSampleBuffer` on the main thread? The two observations this fix does not
  explain (the 2026-12-09 unstopped export and the 2026-12-17 main-thread sample) are both
  unconfirmed and could not be re-checked.

## Checked and fine

- **The header claim.** The selected SDK's `AVAssetReader.h` (`-cancelReading`) says: "This method
  should not be called concurrently with any calls to -[AVAssetReaderOutput copyNextSampleBuffer]."
  `AVAssetWriter.h` (`-cancelWriting`) says the same about `appendSampleBuffer:`.
  `AVAssetWriterInput.h` (`-markAsFinished`) says: "After invoking this method from the serial
  queue passed to -requestMediaDataWhenReadyOnQueue:usingBlock:, the receiver is guaranteed to
  issue no more invocations of the block." The old comment ("which AVFoundation allows from any
  thread") was wrong.
- **Cancel and teardown ordering** (`VideoExporter.swift:282-351`). The pumps' continuations are
  resumed only in `PumpBox.finish`, after `markAsFinished`, on the pump's own queue. When `run`
  passes `await (pictures, sound)`, neither block can be invoked again, so `cancelReading` and
  `cancelWriting` at :310-312 never overlap a read or an append. The other `cancelReading` and
  `cancelWriting` calls (:291, :295-296, :316) run before the pumps start or after they return.
- **Every path ends.**
  - A Stop before the pumps start: their first invocation sees the flag.
  - A Stop while an input is back-pressured: the next invocation sees the flag. Before the fix this
    case also needed the block to be called again, since `cancelReading` never wakes a block.
  - A Stop after both pumps have finished: the cancel branch runs, or `finishWriting` completes and
    `export`'s `Task.checkCancellation()` at :105 throws before the move.
  - A Stop after the move: the export has succeeded.
  - `withTaskCancellationHandler` runs `onCancel` at once for an already cancelled task.
  - `finish` is guarded, so each continuation resumes and each input is marked finished exactly once.
  - If one pump ends, its `markAsFinished` releases the other input from interleaving, as the
    header says.
- **Stop leaves nothing; only a complete file is moved.** The `defer` at :94 removes the hidden
  file and its `.sb-` companions on every throw. The move at :106-110 runs only after `run` returns
  with the writer `.completed`. The scratch run with the extra check (C3) found 0 leftovers in
  400 Stops.
- **Other callers of these calls** (grep of `Sources` and `Tests` for `cancelReading`,
  `cancelWriting`, `cancelExport`, `cancelAllCGImageGeneration`, `copyNextSampleBuffer`,
  `requestMediaDataWhenReady`):
  - `AudioFileStore.ReaderBox`: correct, and it now also checks the flag before `startReading`, so
    a Stop before the read is `.cancelled` rather than `.damaged`.
  - `HDRVideoTests.ReadingSession`: correct.
  - `VideoFrameTimes.readStarts`, `VideoExportTests.soundOnsets` and `VideoAudioExportTests.ReadBox`
    never cancel a reader.
  - `VideoFormat.read`'s `AVAsset.cancelLoading` has no thread rule in `AVAsset.h`.
  - Nothing calls `cancelExport` or `cancelAllCGImageGeneration`.
- **The main-thread sample (status "Not explained") is confirmed unexplained.** Nothing in
  `Sources` or `Tests` calls `copyNextSampleBuffer` on the main actor or the main queue.
  - Every caller is a Dispatch queue (`export.*`, `audio.check`, `tests.deadline.blocking`) or,
    for `VideoFrameTimes.load` and `soundOnsets`, a nonisolated `async` function.
  - Those run on the global executor: `Package.swift` sets Swift 6 mode without
    `NonisolatedNonsendingByDefault`, and `VideoEditor` calls `load` from a `nonisolated static`
    function anyway.
  - In the test process the main thread runs the MainActor executor (`CFMainExecutor.run()` →
    `CFRunLoopRun` in the stacks I captured). Only MainActor code or a main-queue block could put
    a read there, and none does.
- **Swift 6 concurrency.**
  - The flag is an `OSAllocatedUnfairLock`. `PumpBox.finished` is touched only on its pump's
    queue.
  - The `@unchecked Sendable` reasons in the three changed classes now match what the code does.
  - The changed files add no warnings, and no `nonisolated(unsafe)` is added.
- **The new test** (`stoppingNeverLeavesAnExportWaiting`):
  - **Fails without the fix, for the stated reason.** In a scratch copy with only
    `VideoExporter.swift` reverted to `d6be53c2`, it failed 3 of 3 runs (66 to 68 s each), every
    time with "stopping stopped-0-2.mov at 0.017 did not finish within 60 s". The `sample` showed
    `export.video` → `Transcode.pump` → `-[AVAssetReaderOutput copyNextSampleBuffer]` →
    `FigSemaphoreWaitRelative` → `__psynch_cvwait`, the issue's stack.
  - **Passes with the fix**: 10 of 10 runs of `--filter VideoExportTests/stopping` (both stop
    tests, 4.8 s each), with C3's extra check.
  - **Soundness.**
    - Every stop point (at most 0.2945) is below 1, so it is reached.
    - An early failure ends the wait (`defer finish`) and fails at the `#expect(throws:)`.
    - A hang fails by name within 60 s, and the first failing round ends the test, so it holds
      the gate for at most about 67 s.
    - On success it adds about 5 s to the suite.
  - **Determinism.** Before the fix the hang is reproducible here at the same stop point every
    time (3 of 3 in my runs, 6 of 6 in the engineer's), so "fails without the fix" rests on failing
    runs, as the workflow asks. With the fix, the structural argument holds for this race. For other
    failures, the 10 of 10 runs here plus the engineer's 30 of 30 (40 clean runs) rule out a rate
    above about 1 in 13.
- **`stoppingLeavesNothing`'s Deadline** bounds the wait for progress, the Stop and
  `task.value` (240 s default). It is correct apart from C2.
- **Project rules.**
  - No rendering change: no `PreviewCacheKey` bump, no golden touched (the diff is 5 files: 2 in `Sources`,
    2 in `Tests`, and `status.md`).
  - No new dependency, no UI string, no brand value, no persisted name.
  - The edit stack, catalog, sidecars and masters are untouched.
- **The Bug section has every part the workflow asks for**: Steps, Expected, Actual, Root cause,
  and the test that fails without the fix. Its shown / consistent / inferred / not explained split
  is honest about the crashes and the main-thread sample, apart from C1.

## Not filed

- **Four exports at once inside one `.videoWork` test case** (the new test). The gate exists
  because parallel VideoToolbox sessions failed about 1 run in 10, but the engineer's 2,400
  concurrent exports (16 at once) were clean here. CI (paravirtual GPU, 3 cores) is untested: watch
  the first CI run, and see the threshold in **Follow-ups** if it flakes.
- **`VideoFrameTimes.readStarts` blocks a cooperative-pool thread** in `copyNextSampleBuffer`.
  This predates the branch, is outside the diff, and is not the main thread.
- **A writer that fails mid-export while the other input waits for readiness.** Whether
  AVFoundation calls that input's block again is unverified. This predates the branch, the diff
  does not change it, and a Stop could not break it before the fix either.
- **`HDRVideoTests.frames`' `onTimeout`** can no longer free a read stuck inside
  `copyNextSampleBuffer`. It never could do so legally, and the deadline still fails by name.

## Follow-up

(Second pass: fill in after the engineer's fixes.)
