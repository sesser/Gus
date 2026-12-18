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

Second pass, 2026-12-17, on `543ad684` (`git diff 6bfb959a..543ad684`). That commit changes only
`Tests/PhotoCoreTests/VideoExportTests.swift` and `status.md`. `git diff --stat 6bfb959a..543ad684 --
Sources Package.swift Scripts` is empty.

- **C1: Fixed** (`543ad684`). `status.md:76-86` lists the 2026-12-09 hang of the never-stopped
  `aTrimIsExactToTheFrame` export under "Not explained". It says this fix may not cover that hang,
  and that the test would now fail by name at its 240 s `Deadline`. `status.md:166-171` narrows
  the claim to "cannot hang from this race" and adds that the 30 runs are the count, not the
  argument.
- **C2: Fixed** (`543ad684`, `VideoExportTests.swift:373-374`). The `defer` is inside the export's
  `Task`, which is the right scope: the stream finishes when the export returns or throws, and
  never before. Checked by mutation in a scratch copy: an export that throws `emptyRange` before
  it starts made `stoppingLeavesNothing` fail at once (0.69 s) with "expected error of type
  CancellationError, but ".emptyRange" … was thrown instead", not after 240 s.
- **C3: Fixed** (`543ad684`, `VideoExportTests.swift:427-432`, `:438`). Checked by mutation in a
  scratch copy. With the `defer { Self.removeLeftovers(of:) }` at `VideoExporter.swift:94`
  removed, the per-Stop check failed 40 of 40 Stops, listing `.stopped-r-i.mov.<uuid>.partial`
  and `….partial.sb-…` files, and the final `== ["long.mov"]` check failed too. So the check
  sees the leftovers it is meant to find.

### Second pass

Reviewed: `origin/develop..HEAD` (`d6be53c2..543ad684`) again from scratch, plus the new test code.
Build and tests:
- `swift build --build-tests`: complete.
- `swift test --skip-build --filter VideoExportTests`, 30 runs, each under `alarm 900`: 30 of 30
  passed ("13 tests in 1 suite passed", 6.21 to 6.41 s each). That is 1,200 Stops in the new test
  and 30 in `stoppingLeavesNothing`, with 0 leftovers and 0 hangs.
- `--filter "Video|AudioFile"`: "140 tests in 19 suites passed" (14.8 s).
- Full `swift test` (`alarm 1500`): exit 0, "2156 tests in 272 suites passed after 127.3 s with
  1 known issue" and "85 tests in 14 suites passed" (9.0 s).

**Verdict.** Ready for QA. C1 to C3 are fixed. No new defect in `Sources/` or the tests. One Nit
(C4) in `status.md`'s record.

| # | Severity | Where | Finding | Failure | Rule |
|---|---|---|---|---|---|
| C4 | Nit | `docs/features/video-export-crash-under-load/status.md:215`, `:220` | `status.md` calls C2 and C3 "(Note)". This file rated them Nit. | The record disagrees with the review it answers. There is no effect on the code. | Accuracy of `status.md` |

**The new test code, checked and fine.**
- **No early or misplaced `finish`.** Both `defer`s are in the export's own unstructured `Task`. A
  `yield` before `finish` is kept (unbounded buffer), so a normal run still breaks out of
  `for await` on its first progress past the stop point. The wait is not already true when it
  starts: the first stop point is 0.002, and the second frame's progress is 0.0017.
- **The leftover check cannot race the export's own cleanup.** `removeLeftovers` runs in
  `export`'s `defer` (`VideoExporter.swift:94`), so it finishes before `task.value` throws. The
  check at `:429` runs only after `#expect(throws:)` has awaited `task.value`.
  - The prefix `.<name>.` matches only that export's own hidden files. The other three exports
    in the round have their own names, and `stopped-r-i.mov.` is never a prefix of another
    round's name.
  - Mutation A shows that AVFoundation itself removes some of these files asynchronously after
    `cancelWriting`. A file showing up after `removeLeftovers` would be a real R24 leftover, not
    a test flake.
  - 30 clean runs (1,200 Stops) rule out a flake rate above about 1 in 10 runs (`docs/WORKFLOW.md`,
    **Determinism claims**). Pass 1's 400 Stops add to that.
- **The gate is held for a bounded time.** Each Stop is under a 60 s `Deadline`. If one child
  throws, the group cancels the others. Each cancelled body leaves its `for await`, stops its
  export and is still bounded by its own timer. So a hang holds `.videoWork` for about 120 s at
  most. `stoppingLeavesNothing` holds it for 240 s at most.

**Sources, independent look** (`VideoExporter.swift:58-124`, `:184-377`;
`AudioFileStore.swift:345-455`; `HDRVideoTests.swift:94-146`):
- **A Stop is always honoured.** `onCancel` sets the flag, and does so at once for a task that is
  already cancelled. Each pump checks the flag before every read (`:339`). A back-pressured input
  is invoked again when it becomes ready, or when the other input's `markAsFinished` ends
  interleaving. A Stop after the pumps have returned takes the branch at `:309`. A Stop during
  `finishWriting` is caught by `Task.checkCancellation()` at `:105`, before the move.
- **Each continuation resumes exactly once.** `PumpBox.finish` is guarded and runs only on the
  pump's serial queue. `AudioFileStore` and `Deadline.blocking` each resume once from their
  Dispatch block.
- **No `cancelReading` or `cancelWriting` overlaps a read or an append.** The calls at `:291`,
  `:295-296`, `:310-312` and `:316` run before the pumps start or after both have called
  `markAsFinished`. `AVAssetWriterInput.h` guarantees no further invocations of the block after
  that. `ReaderBox.decode` and `ReadingSession.readAll` cancel their reader on the thread that
  reads.
- **No call site was missed.** A grep of `Sources` and `Tests` for `cancelReading`,
  `cancelWriting` and `copyNextSampleBuffer` finds no other caller that cancels from another
  thread.
- **No partial file is left.** The `defer` at `:94` covers every throw after the hidden name is
  chosen, including the `Transcode` initializer's. Mutation A confirms that the tests would see a
  leftover.

**Not filed** (second pass):
- **The scratch copy used for the mutations has been deleted.** It was under
  `/private/tmp/claude-501/s/284674967493/scratchpad/cr376-p2`, and the worktree is unchanged.
- **AVFoundation removes some `.sb-` and `.partial` files by itself, a moment after
  `cancelWriting`** (seen in mutation A's listings). `removeLeftovers` already copes with this:
  `try?` ignores a file that is already gone. This is noted only so that no one later reads a
  vanished file as a bug.

### Third pass

Third pass, 2026-12-17, by a new reviewer, on `222033bb` (`git diff fc4fa95d..222033bb`). That
commit changes `Tests/PhotoCoreTests/VideoAudioExportTests.swift` (one new test, +44) and
`status.md`. `git diff --stat fc4fa95d..222033bb -- Sources Package.swift Scripts` is empty.

Build and tests (worktree, each run under `perl -e 'alarm …'`):
- `swift build --build-tests`: "Build complete!".
- The new test alone, idle: 15 of 15 passed (0.95 to 1.02 s).
- The new test with every core busy (14 `yes` processes, stopped by PID afterwards): 6 of 6
  passed (1.07 to 1.29 s).
- `--filter "Video|AudioFile"`, twice: "141 tests in 19 suites passed" (15.9 s, 15.7 s).
- Full `swift test` (`alarm 1500`): exit 0, "2157 tests in 272 suites passed after 124.7 s with
  1 known issue" and "85 tests in 14 suites passed" (8.9 s).

The probes and mutations below ran in a scratch copy
(`/private/tmp/claude-501/s/284674967493/scratchpad/cr376-p3`, now deleted). In some of them a
temporary `stderr` line in `ReaderBox` showed where the stop landed.

**Verdict.** No defect in `Sources/`, and the new test is sound: it is not flaky, it holds the
gate for about a second, and it removes its 115 MB on every path that returns. Two things are open
before QA's second pass. First, the test and `status.md` claim more coverage of the changed
`ReaderBox` lines than the test gives under load (C5). Second, `status.md` still has passages that
misquote QA's numbers or overstate Stop (C7, C8). One Nit (C6). Item 3 of the brief is answered
under C7 and C8: the summary at the top is right, and no sentence left says only stopped exports
hang.

| # | Severity | Where | Finding | Failure | Rule |
|---|---|---|---|---|---|
| C5 | Should fix | `Tests/PhotoCoreTests/VideoAudioExportTests.swift:636-647`, `:671`; `docs/features/video-export-crash-under-load/status.md:296-303` | Whether the stop lands in the decode loop depends on load, and the test passes either way. Where the stop landed (scratch, `stderr` line): **idle**, 3 of 3 single runs and 2 of 2 full-suite runs inside the loop (1,164 to 1,513 s of 7,200 decoded). **All 14 cores busy**: 6 of 6 inside, but only 8 to 167 s decoded, so the stop came as the decode began. **28 busy processes**: 4 of 5 stopped before the decode started (no `ReaderBox` line), 1 at 0 s decoded. Mutations: **M1** (`cancel()` sets nothing) failed 5 of 5 on both expectations. **M2** (the loop ignores the flag: `while let buffer = …`) passed 5 of 5 (2.05 s against 1.0 s). **M3** (`ReaderBox` as on `develop`) passed 5 of 5, as `status.md` says. So the test pins "a stop during the check ends `.cancelled` and keeps nothing". It does not pin the loop's check: the "ends at once" in its comment is bounded only by the 240 s `Deadline`. The comment says it landed in the decode "in 15 of 15 probe runs"; `status.md` says 20 of 20. | A change that drops the in-loop check (a Stop then waits out the whole decode, up to the 2 GB limit) passes. On CI's 3-core runner, which also runs other suites, the stop probably lands before the decode most of the time, so the lines Q2 asked to cover would seldom run, and the record says they do. | **Tests**; the shown / inferred split; **Determinism claims** (the measured rate is given for an idle machine only) |
| C6 | Nit | `Tests/PhotoCoreTests/VideoAudioExportTests.swift:665-670` | The wait for a complete copy never checks whether `add` has already ended. | Shown by mutation **M5** (`add` throws `.copyFailed` before copying). The test spun for 243 s holding `.videoWork`, then failed with "stopping the add of long.wav did not finish within 240 s", not the add's own error. This is the same class as C2. An add that ends before the loop ever sees the full size (a pool stall of more than about 1.5 s) would fail the same way. | Tests: deadlines that fail by name (C2) |
| C7 | Should fix | `docs/features/video-export-crash-under-load/status.md:149-153` | Cause 2's **Shown** paragraph does not match `qa.md`. (i) "One Stop of 290 on that clip also hung on the branch (and one on `develop`)": `qa.md` S2 has 1 of 140 Stops on `CLIP_0001` on the branch (290 counts both clips; the 150 `NOBF_0001` Stops never hung) and 1 of 36 on `develop`. (ii) "QA's app runs cannot stop as early as the Stop race needs (200 ms in)": nothing shows the race needs an earlier Stop. `qa.md` says only that 200 ms is later than the test's failing point (1.7 %), and this file's own stress hung Stops placed from 0.1 % to 30 % (line 188). The conclusion, "may be either cause", stands. (iii) "(the sound pump had finished)" is listed as shown. A sample without an `export.audio` thread shows only that no sound block was running. A pump waiting for its input to become ready has no thread either. | The record gives a Stop hang rate on QA's clip about half the measured one, states a timing premise its own table contradicts, and lists as observed an inference that bears on the unknown cause 2. | Accuracy of `status.md`; shown / inferred / not known kept apart |
| C8 | Should fix | `docs/features/video-export-crash-under-load/status.md:247`, `:111-112`, `:60-62` | Three passages still claim more for Stop than the evidence supports. (i) "Stop behaves as specified (R24): the export ends and leaves nothing." QA had a Stop on the branch hang and leave `.<name>.<uuid>.partial` and `….sb-…` (1 of 140 on `CLIP_0001`, cause unknown). (ii) "which pump is caught depends on which read the cancel lands on" presents the issue's `export.audio` sample as a Stop. Line 72 calls that inferred, and cause 2 is not shown to spare the sound pump. (iii) "none with the fix in 1,950 Stops" is the engineer's stress test only; QA's Stop hang belongs beside it. | A reader of these lines would take every Stop on the branch as fixed, and the issue's sample as Stop's. Neither is shown. | Same as C7 |

**Checked and fine.**
- **Scope.** `Sources/`, `Package.swift` and `Scripts/` are untouched by `222033bb`. The worktree
  was clean before and after this pass, apart from this section.
- **Early stops all end `.cancelled` with nothing kept.** A probe stopped the add 0, 20, 50, …,
  400 ms after the copy reached full size, 3 times at each point (30 probes in all). Each ended
  `.cancelled` within 2 ms, with the store folder empty.
  - `AudioFileStore.check` in a task that was already cancelled: `.cancelled`, 5 of 5.
  - `AVURLAsset.load(.isReadable, .duration)` ignores task cancellation (macOS 27.3). A Stop during
    the first load therefore cannot reach the `.unreadable` mapping at `AudioFileStore.swift:259`.
    It reaches `keepsItsSamples` or `ReaderBox`, which both give `.cancelled`.
  - So the comment's claim that an earlier stop also passes holds for the whole time before the
    decode, not only for the chunk walk.
- **A late stop is not a practical risk.** The test fails only if its wake-up comes after the
  decode has finished, which is about 1.1 s after the stop's planned time here and longer on a
  slower machine.
  - A stall of the cooperative pool also stalls the add: its steps before the decode run on the
    pool, and the decode barely advanced during a stall.
  - Probes that blocked every pool thread for 1.5 to 2.5 s, starting at 0, 300 or 420 ms, still
    ended `.cancelled` (9 of 9).
  - CPU load alone moves the stop earlier, not later (C5).
- **Determinism.** 21 worktree runs and about 25 scratch runs of the unmutated test, idle, loaded
  and inside 3 full suites, all passed. That rules out a flake rate above about 1 in 15.
  Structurally, pass or fail depends only on the stop landing before the decode ends (see above).
- **The 115 MB are removed on every path that returns or throws.**
  - `RepositoryFiles.withTemporaryDirectory`'s `defer` removes them, including after a `Deadline`
    timeout (M5's 240 s run left nothing).
  - Only a killed process leaves them, as for every test using the helper.
  - No `photocore-tests-*` folder newer than this pass's start was left in `$TMPDIR`.
- **Cost.**
  - About 1 s per run (0.95 to 1.3 s), plus up to 230 MB of temporary disk (source and copy) while
    it runs.
  - It holds `.videoWork` for that second, and for at most 240 s if it fails.
  - In the full run it reported 87.7 s, which is almost all time spent waiting at the gate behind
    other video tests.
  - It shares nothing else: the store and folder are its own.
- **`status.md`'s summary** (lines 5-13), "Cause 2"'s **Suggestive** and **Not known** paragraphs,
  and the corrected passages (lines 38-41, 72-79, 93-96, 191-193, 207-213):
  - They state two causes, Stop fixed and the never-stopped hang shown but not fixed, with its cause
    not known.
  - They say the branch does not close #376 until the owner decides.
  - The counts match `qa.md`: 2 of 77, 1 of 219, 200 of 200 twice, 0.6 % and 13 %, 1 in 40 to
    1 in 100, the line numbers 339 and 330, and the sample paths.
  - No sentence left says or implies that only stopped exports hang.

**Not filed** (third pass):
- **Scratch-copy artefact.** In a scratch copy without `.git`, `InAppHelpTests` "AC2: no generated
  page … is ignored" fails (it asks git). Both instrumented full runs there failed on that one test
  only. It is not related to the diff.
- **Old leftovers in `$TMPDIR`.** There are 13 small (4.2 MB) `photocore-tests-*` folders from
  Dec 15-17 runs that were killed. None is from this test.

### Fourth pass

Fourth pass, 2026-12-17, by a new reviewer, on `f33a122b` (`git diff e8279e6f..f33a122b`). That
commit changes `Tests/PhotoCoreTests/VideoAudioExportTests.swift` (+31 −17) and `status.md` only.
`git diff --stat e8279e6f..f33a122b -- Sources Package.swift Scripts` is empty.

Build and tests (worktree, each run under `perl -e 'alarm …'`):
- `swift build --build-tests`, with the test file recompiled: "Build complete!", no warnings.
- `anAddStoppedDuringItsCheckKeepsNothing` alone, idle: 15 of 15 passed (0.962 to 1.004 s).
- `--filter "Video|AudioFile"`: "141 tests in 19 suites passed after 15.550 seconds".
- Full `swift test` (`alarm 1500`): exit 0, "2157 tests in 272 suites passed after 130.363 seconds
  with 1 known issue" and "85 tests in 14 suites passed after 9.186 seconds".

**Verdict.** C5 to C8 are fixed. The test change is sound, and nothing in `Sources/` changed.
Two new Nits (C9, C10) in `status.md`, both sentences that state more than was measured. Ready
for QA's second pass.

- **C5: Fixed** (`f33a122b`, `VideoAudioExportTests.swift:637-654`, `status.md:303-310`,
  `:323-343`). The record is fixed. The coverage gap is accepted and written down, not closed.
  - The comment and `status.md` now say what the test pins: a stop during the check ends
    `.cancelled` and keeps nothing.
  - They also say what it does not pin. A loop that ignores the flag passes, only slower (M2).
  - Where the stop lands is now tied to load, and the numbers agree with the third pass. Idle:
    every measured run inside the loop (the engineer's 20 of 20, the reviewer's 5 of 5). All
    cores busy: 6 of 6, as the decode began. 28 busy processes: 4 of 5 before the decode.
  - The 15-against-20 mismatch is resolved. The 15 are a separate probe at 300 ms, and the 20
    are runs of the test.
  - "Ends at once" is gone, and the new name no longer says "while it decodes".
  - "the chunk walk or `ReaderBox`'s first check stops it" is right. A stop during
    `asset.load` (which ignores cancellation) reaches `keepsItsSamples`, whose
    `withTaskCancellationHandler` cancels the walk before it runs (`AudioFileStore.swift:318-325`,
    `:402`). Otherwise it reaches `ReaderBox.decode`'s check before `startReading` (`:442`).
  - Not adding a time bound is argued in `status.md:339-343`, and the argument is reasonable.
- **C6: Fixed** (`f33a122b`, `VideoAudioExportTests.swift:662-684`).
  - **No data race.** `ended` is an `OSAllocatedUnfairLock<Bool>`, which is `Sendable`, so the
    add's `Task` can capture it under Swift 6. The local `copied()` captures only `folder` (`URL`)
    and `size` (`Int`). It compiles with no warning.
  - **No missed wake-up.** The wait polls, so there is no signal to lose. If the add ends between
    a `copied()` that returned false and the flag check, the next pass (2 ms later) sees the flag.
    The `defer` sets the flag after the result is computed, and `await add.value` waits for the
    task to complete, so the value returned is the add's own.
  - **No spin.** The 2 ms `Task.sleep` is kept on every pass. Once `copied()` is true, the flag is
    not needed: the 500 ms sleep, then `cancel`, then `add.value` return as soon as the add does.
  - **Checked by mutation**, test only, in a scratch copy (now deleted):
    - **A**: add a missing file, which throws `.notAFile` before copying. 3 of 3 failed in about
      0.41 s on "Expectation failed: result == .cancelled", plus "The folder “Store” doesn't
      exist" from the empty-folder check (the store never created it).
    - **B**: add a 4 kB non-audio `.wav`. It is copied, fails the check, and its incoming file is
      removed, which is the "ended after the copy left" path. 3 of 3 failed in about 0.42 s on
      "Expectation failed: result == .cancelled".
    - Neither waited out the 240 s `Deadline`.
- **C7: Fixed** (`f33a122b`, `status.md:155-163`). The counts match `qa.md` S2's table:
  - 1 of 140 Stops on the branch on `CLIP_0001` (stop 134);
  - 1 of 36 on `develop`, where the loop ended at that hang;
  - none of the 150 Stops on the branch's no-B-frame clip.

  The 200 ms premise is gone. "Sound pump had finished" is now under **Inferred, not shown**,
  with the right reason. "The app can't tell them apart" matches `qa.md:70-71`.
- **C8: Fixed** (`f33a122b`, `status.md:60-66`, `:115-117`, `:257-264`).
  - "UI and wording" no longer says Stop behaves as specified. It names QA's hung Stop and its
    leftovers.
  - The issue's `export.audio` sample is marked inferred.
  - QA's Stop hang now stands beside "none in 1,950 Stops", and that count is now limited to the
    engineer's stress runs and the new test (600 + 150 + 1,200 = 1,950).
  - No sentence says the branch closes #376. The summary (`:8-13`) still says it does not until
    the owner decides.

| # | Severity | Where | Finding | Failure | Rule |
|---|---|---|---|---|---|
| C9 | Nit | `docs/features/video-export-crash-under-load/status.md:252-253` | "This shows Stop still works and leaves nothing in the app" is still unqualified. It rests on nine scripted Stops on three soundless 1280×720 clips. C8 removed the same claim from "UI and wording". | A reader takes it as Stop leaving nothing in the app in general. `qa.md` S2 has a Stop on the branch that hung and left `.CLIP_0001.mov.<uuid>.partial` and a `….sb-…` file. "In these nine runs Stop ended and left nothing" says what was shown. | Accuracy of `status.md`; shown / inferred kept apart (as C8) |
| C10 | Nit | `docs/features/video-export-crash-under-load/status.md:336-337` | "So on a busy machine (CI's 3-core runner running other suites) the decode loop's check seldom runs" is stated as fact. CI was not measured: the evidence is 4 of 5 runs with 28 busy processes on a 14-core Mac. The third pass said "probably". | The record presents an inference about CI as observed. | Shown / inferred kept apart |

**Checked and fine** (fourth pass):
- **Scope.** Only the test and `status.md` changed. The worktree was clean before this pass, and
  after it apart from this section.
- **The test's other expectations are unchanged.** It still checks `.cancelled`, an empty store
  folder and the 240 s `Deadline`, and the 115 MB are still removed by
  `RepositoryFiles.withTemporaryDirectory`.
- **`import os`** is needed for `OSAllocatedUnfairLock` in the test target. It is the same type
  `AudioFileStore` uses.
- **The other numbers in `status.md` agree with `qa.md` and with each other:**
  - 3.3 % = 5 of 150;
  - 8 of 182 = 3 of 32 + 5 of 150;
  - 2 of 77, 1 of 219, 0.6 % and 13 %;
  - the C6 mutation's 0.42 s, reproduced here as 0.41 s.

**Not filed** (fourth pass):
- **Scratch copy deleted.** It was under
  `/private/tmp/claude-501/s/284674967493/scratchpad/cr376-p4`. The worktree is unchanged.

## CI time limits (2026-12-18)

Owner: code-reviewer. Date: 2026-12-18. Step 4 of `docs/WORKFLOW.md`, review of a test-only CI fix.
Reviewed: `bug/ci-test-time-limits-stop-history`, `a3498ee1..6a3ad8a3` (one commit). This section
also covers the History test's change (`docs/features/history-hidden-inspector/status.md`, "CI time
limit (2026-12-18)"). Build and tests: `swift build --build-tests` complete, with one new warning
(C11). The Stop test passed 10 of 10 (1.47 to 1.51 s) and the History test 10 of 10 (0.11 to
0.14 s). `--filter "Video|AudioFile"`: 5 of 6 runs "141 tests in 19 suites passed" (13.6 to 14.1 s);
1 run failed in a test this branch does not touch (see Not filed). `--filter PhotoAppTests`: "85 tests
in 14 suites passed". Full `swift test`, exit 0: "2157 tests in 272 suites passed after 128.754
seconds with 1 known issue" (the Stop test 70.5 s, its wait at the gate included) and "85 tests in
14 suites passed" (141 s in all).

### Verdict

Both tests are now correct. The two-deadline structure is sound, the History test still fails
without #415's fix, and the Stop test still catches #376: 3 of 3 runs failed by name. C11, a new
compiler warning, is a one-line fix. C12 is the larger point. By the branch's own estimate, the new
Stop test holds the video gate on a runner like run 50332201131's for longer than the 10-minute gated
suites queued behind it can spare. So on its own this branch probably does not turn `develop` green.
It fails one gated suite's limits in place of another test's (inferred, see C12). Not ready until
C11 is fixed and C12 is decided.

### Findings

| # | Severity | Where | Finding | Failure | Rule |
|---|---|---|---|---|---|
| C11 | Should fix | `Tests/PhotoCoreTests/VideoExportTests.swift:458`; `docs/features/video-export-crash-under-load/status.md:477` | The Stop's `Deadline.run` body is the single expression `await #expect(throws: CancellationError.self) { … }`. Its type is `CancellationError?`, so `run` returns that value and the call site drops it. A clean `swift build --build-tests` (a scratch copy) prints `VideoExportTests.swift:458:28: warning: result of call to 'run(_:seconds:stacks:onTimeout:_:)' is unused`. Every other `Deadline.run` in the file has a body of several statements and returns `Void`. `status.md` records the CI-toolchain build only as "Build complete!", from an incremental build that did not recompile the file. | The build is no longer clean. That is the engineer's Done condition (`docs/WORKFLOW.md` step 3), and `status.md` reports the build as passing with no mention of the warning. Fix: `_ = try await Deadline.run(…)`. | WORKFLOW step 3 (`--build-tests` clean under the CI toolchain) |
| C12 | Should fix | `Tests/PhotoCoreTests/VideoExportTests.swift:430-437`; `status.md:455-464`, `:490-497`; the gated suites' `.timeLimit(.minutes(10))` (`HDRVideoTests.swift:17`, `VideoFormatTests.swift:276`, `VideoLookTests.swift:333`, `VideoAudioExportTests.swift:16`) | The fix moves the time-limit failure from the Stop test to the gated suites behind it. In run 50332201131 the gated 10-minute suites passed after 487.3 s, 492.4 s, 505.9 s and 521.3 s. That leaves 79 to 113 s of margin. Their tests finished after the Stop test's failure line (for example "AC2: 1920×1080, 120 fps HEVC with AAC" passed after 487.6 s), so they waited behind it at the gate. In run 49882800822 (`develop` before #419, with no Stop test, green) the same suites passed after 461.8 to 503.4 s. The old Stop test held the gate there for about 178 s (16:13:55 to 16:16:53, the sample included). `status.md:458-461` estimates the new one at 6 to 8 minutes on that runner, 180 to 300 s more than that margin allows. The follow-up `status.md` proposes is confirmed (Q below): a test case's `.timeLimit` counts its wait at the gate. So those suites' tests would reach 600 s while still waiting. The engineer's own full run under 168 `yes` shows the same thing on this branch: 29 gated tests ran out of their limits. | Inferred, not shown on CI: the gate's order changes from run to run, and the new test's time on CI is an estimate. On a runner like 50332201131's, CI goes red again with "Time limit was exceeded: 600.000 seconds" in "Video audio export", "HDR video to SDR" and the others, instead of in the Stop test. CI does not run the owner's pull requests, so this shows only after the merge, on `develop`. Fixing it is one of these: take the proposed follow-up into this branch, since it is the CI fix and the change is small (drop or raise those four suite limits; AV work in them already runs under `Deadline`), or show the new test fits in the margin. The estimate says it does not. The engineer and owner choose. | **Follow-ups** rule 1 (the branch's own purpose; small); `docs/WORKFLOW.md` step 8 (a red `develop` run is a bug) |

### Questions

None for the designer or product manager.

### Checked and fine

- **Scope.** `git diff a3498ee1..6a3ad8a3 --stat` touches only `Tests/PhotoAppTests/LibraryPanelTests.swift`,
  `Tests/PhotoCoreTests/VideoExportTests.swift` and the two `status.md` files. Nothing under `Sources/`,
  `Package.swift`, `Scripts/` or `.github/` changed.
- **The two deadlines (`stop`, :442-467), on the passing path.**
  - The export task always finishes `progressed` (`defer`), so the first wait ends when the export
    passes `stopAt`, fails, or completes. It never waits forever on a dead export, which also addresses C2's concern
    for this test.
  - The second wait awaits `task.value`, so each export has ended before the leftover checks run.
  - The group awaits all four exports before the next round starts.
  - The last check (`== ["long.mov"]`, :426) runs only after every export has returned.
  - No continuation is left unresumed and no task is leaked.
  - `task` is a `Task<Void, any Error>` captured by the `@Sendable` `onTimeout`, which is Sendable. No
    other state is shared. It builds under Swift 6 with no concurrency warning.
- **The two deadlines, on the timeout paths.**
  - The first deadline's `onTimeout` cancels the export, so a slow export is stopped, not left encoding.
  - The outer deadline's cancellation reaches the group's children through `Deadline.run`'s
    `onCancel`. A child waiting for its stop point leaves `for await` (an `AsyncStream` iterator
    returns nil on cancellation), sends the Stop, and waits for it under its own 240 s.
  - So no path leaves an export running uncancelled. For the remaining case, exports still running
    after a timeout, see Not filed.
- **The 900 s cap bounds the gate hold.** The clip (`SyntheticVideo.write`) and all six rounds are
  inside the outer `Deadline.run`. Only creating and removing the temporary folder are outside it.
  The gate wait is outside it as well, in `VideoWorkTrait.provideScope`. So the test holds `.videoWork`
  for at most 900 s plus one `sample`. The per-step worst case alone is unbounded: up to 480 s per
  round over six rounds. That makes the cap the binding bound, as `status.md` says.
- **Still catches #376.** In a scratch copy with `reader.cancelReading()` and
  `soundReader?.cancelReading()` put back into `Transcode.cancel()` (as before `d680bc0d`), 3 of 3 runs
  failed after 259.7 s, 258.0 s and 258.3 s. Each failed with "Caught error: stopping stopped-1-2.mov at
  0.011913043478260868 did not finish within 240 s" (twice) or "…stopped-1-3.mov at 0.01356…" (once).
  Both of those Stops hung in every run, and the stacks show `copyNextSampleBuffer`. This agrees with
  `status.md`'s 6 of 6 at 258 to 263 s. The failure is not probabilistic in practice: two of the six
  in-range Stops hung each time.
- **Narrowing to 0.2%–4% loses no coverage that matters.**
  - The old spread found the hang only at its one Stop in range (0.017). By the engineer's runs, 0 of
    102 Stops past 4% hung.
  - The fix is structural: no `cancelReading` while a read is in flight, wherever the Stop lands.
    The test's job is to catch the race coming back, and six Stops in the range do that better than one.
  - R24's single point at 5% stays in `stoppingLeavesNothing`, and the leftover checks (C3) run for all 24 Stops.
  - The hang window was measured on this Mac only. This Mac's pre-push hook is where an owner branch is
    tested (CI skips the owner's pull requests), so this Mac's window is the one that counts.
- **Numbers in `status.md` agree with the code and the CI log.**
  - Stop points `0.002 + 0.038·k/23`: six of them (k = 6…11) fall between 0.0106 and 0.0214, and 0.0136
    is round 1, index 3.
  - Frames encoded before the Stops: about 302 now against 3,558 before. The 34 Stops past 4% account
    for 97.9% of the old test's frames.
  - The old test's round 1 covered 19.2 to 32.7 frames, and CI's label 0.0395 is old round 1, index 1.
  - 16:09:42 + 431 s = 16:16:53. The sample is dated 16:16:16.624.
  - The CI sample (log lines 7553-10874) has no `copyNextSampleBuffer`, `Transcode` or
    `AVAssetReader`/`Writer` frame. `tests.blocking-work` is in `GainMapAdjustmentTests.liveMatchesSettledForEveryAdjustment`, with
    `VTParavirtualization…` frames.
  - Shown and inferred are kept apart, in both files. One exception is C12: the 6 to 8 minute
    estimate is labelled an estimate, but its effect on the other suites is not drawn.
- **The History test.** The suite's own `.timeLimit(.minutes(10))` (`LibraryPanelTests.swift:15`)
  now applies. Without the fix (a scratch copy with `followTarget()` emptied, so nothing reads the list), the
  test failed after 601.7 s. The failures were "Time limit was exceeded: 600.000 seconds", then the cancelled wait for
  ("Contrast", "Exposure"), and `#require(model.history.reading)` → nil at :120. Ten minutes rather than one is an
  acceptable cost:
  - It is paid only when #415 regresses.
  - On CI the app tests run in the same process as PhotoCore's (2242 tests in one run), so it adds
    little to a run that already takes about 12 minutes there.
  - A cheaper sound bound is not available. Every wait in the test is model-driven, and the first one
    that fails without the fix (:111) comes before anything could start a clock that the main-actor
    stall could not also run out. The engineer's reasoning holds.
- **The proposed follow-up's claim is correct.** In a scratch package on this toolchain (Testing Library
  2503), a test-case-level `TestScoping` trait waited 70 s (suspended) before calling the test, under a
  suite `.timeLimit(.minutes(1))`. The result was "Time limit was exceeded: 60.000 seconds" at 64.0 s,
  and the body then still ran. So the time limit wraps the scoping traits and counts a wait at
  `.videoWork`. CI's durations agree: gated tests that do about a second of work report 487 to 502 s.
- **Determinism.** The structural argument holds: with the fix, a Stop cannot meet a read in flight, so
  the test cannot hang on this race. Its passes, 10 of 10 here at idle, bound nothing for CI. That is
  why its time bounds, not run counts, carry the CI case (C12).

### Not filed

- **Exports left running after a timeout, on the failure paths only.** When the first deadline runs
  out (:453), `stop` throws without waiting for the export it just cancelled. When the outer 900 s runs
  out, everything still in flight is abandoned. So a cancelled export can still be finishing as the
  temporary folder is removed and the gate passes to the next video test. The test has already failed
  by name, the export is cancelled and stops within a frame, and the old test did the same. The C2 class
  of problem, not worth a change.
- **`hdrSourcesExportAsStandardDynamicRange` flaked once.** It failed once in 6 runs of
  `--filter "Video|AudioFile"`, with `NSCocoaErrorDomain Code=512 "The file couldn't be saved."`, and
  passed alone and in the other 5. This test is untouched by this branch and runs alone under `.videoWork`. It is
  the flake `qa.md` already proposes ("Video tests fail now and then with Cocoa error 512 from
  SyntheticVideo.write"), so this is another data point for it, not a new proposal.
- **The scratch copies are deleted.** `video/` (the #376 mutation), `history/` (the #415 mutation), the
  time-limit probe package and the CI log copy were under
  `/private/tmp/claude-501/s/284674967493/scratchpad/cr-ci-limits`. No process is left running. The
  worktree is unchanged apart from this section.

### Follow-up

(For the engineer's fixes: C11 and C12, each Fixed, Not fixed or Withdrawn, with the commit.)

## CI time limits, second pass (2026-12-18)

Owner: code-reviewer. Date: 2026-12-18. Step 4 of `docs/WORKFLOW.md`, second pass, by a fresh reviewer.
Reviewed: `bug/ci-test-time-limits-stop-history`, `a3498ee1..562c0aa6` (three commits), mostly `562c0aa6`.
Build and tests (all run here, each bounded with `perl -e 'alarm …'`): clean `swift build --build-tests`
in an empty scratch path, "Build complete! (63.96 sec)", exit 0, two warnings, both pre-existing. The Stop
test passed 10 of 10 idle (1.07 to 1.14 s). The History test passed 5 of 5 (0.110 to 0.117 s).
`--filter "Video|AudioFile"`: 3 of 3 "141 tests in 19 suites passed" (13.06 to 13.21 s). Full `swift test`,
exit 0: "2157 tests in 272 suites passed after 127.957 seconds with 1 known issue" (the Stop test 38.7 s,
its wait at the gate included) and "85 tests in 14 suites passed". Another session was loading the
machine during part of this (load average 33 at the start of the video runs; none of it mine). The
Cocoa 512 flake did not show.

### Verdict

C11 and C12 are fixed, and the diff is test and docs only. The Stop test still catches #376 in the
conditions that guard an owner's branch: idle, and inside a full `swift test` as the pre-push hook runs
it. But the hang window the narrowing rests on (1.06% to 2.14%) holds only on an idle machine. Under heavy
load, hangs showed up from 0.3% to 3.3%, at a lower rate, and the narrowed test passed once with #376 back
(C13). That is a wording fix plus a trade-off for the owner to accept, not a bug. Ready for the pull
request once C13's wording is fixed. C14 to C16 are Nits.

### Findings

| # | Severity | Where | Finding | Failure | Rule |
|---|---|---|---|---|---|
| C13 | Should fix | `Tests/PhotoCoreTests/VideoExportTests.swift:394-401`; `status.md:432`, `:513-515` | The comment says the unfixed exporter hung "for none outside that range" and that "Stops further out would only hold the video gate longer". `status.md` says "no Stop outside 1.06% to 2.14% hung". Every run behind that was idle. Shown here, with `cancelReading` put back into `Transcode.cancel()` in a scratch copy: (1) In full `swift test` runs (the pre-push hook's conditions), 3 of 3 failed by name, but run 3 failed at 0.96% (`stopped-0-1`), below the idle window. (2) Under 28 `yes` plus a loop of the `GainMap` and `HDRExport` suites, the narrowed test **passed** once, in 8.5 s. The other run failed at 2.27% and 2.44% (`stopped-2-1`, `stopped-2-2`, stacks in `copyNextSampleBuffer`), above the window. (3) A scratch probe (40 Stops, four at a time, counted, not failed) found 7 of 40 hung idle, all between 1.24% and 2.13%. Under that load, over 0.2% to 4% with a 60 s bound, it found 2 and 3 of 40, at 0.30%, 1.56%, 2.15%, 2.54% and 3.32%. Two runs over 0.2% to 6% found 0 of 40 (90 s bound) and 3 of 40 (10 s bound: 0.20%, 0.65%, 6.0%). | A pass on a busy or slow machine (CI) does not show that #376 is gone. The comment and `status.md` say that only Stops inside 1.06% to 2.14% matter, and that is shown false under load. Estimate, not measured: the loaded runs saw about 1 hang in 20 Stops, wherever the Stop fell. At that rate 12 Stops catch #376 in about half of runs (1 − 0.95¹² ≈ 0.46) and 24 Stops in about 70% (1 − 0.95²⁴ ≈ 0.71). Fix: say in both places that the window was measured idle, that under load hangs were seen between 0.3% and 3.3% and the test caught #376 in 1 of 2 runs, and that it guards reliably only in the conditions where it was shown to (idle 3 of 3, full run 3 of 3 here). Keeping 12 Stops is then a stated trade-off against gate time (see Questions). | `docs/WORKFLOW.md`, **Determinism claims**; the engineer's shown/inferred rule |
| C14 | Nit | `VideoExportTests.swift:434-438`; `status.md:516-519` | "the next round over 60 s, so this test's three rounds come to roughly 3.5 minutes there, half the budget." The 60 s is a floor: that round's deadline ran out at 60 s, so the CI log does not say how long the round took. Its Stops went further than any new round's (19 to 33 frames against at most 16), which points the other way. | The estimate reads as a central value, but it is a lower bound with one argument for it being high. If a round on CI takes about 170 s or more, the test fails at 420 s ("stopping 12 exports did not finish within 420 s") with #376 fixed. Say "at least about 3.5 minutes", and give the frame-count argument for why it should not be much more. | shown/inferred |
| C15 | Nit | `Tests/PhotoCoreTests/Support/VideoWork.swift:54-55`; `status.md:545-549` | "this limit ends only waits that have none" and "A gated wait with no `Deadline` that never ends now fails after 20 minutes". Swift Testing's limit records the issue and cancels the test case. A wait that ignores cancellation, including the gate's own `withCheckedContinuation`, still holds the test and the gate until it returns: the first pass's probe saw the body run on after the limit. Also, "plus a retry of the same length was already at about 30 minutes": 17.6 + 17.6 is 35. The figure of about 30 holds only if the retry is the test run alone (about 12 minutes, with no build). | The issue is recorded at 20 minutes, but such a run still goes on to the step's 30-minute limit. The conclusion about the step limit does not change. Wording only. | shown/inferred |
| C16 | Nit | `Tests/PhotoAppTests/FailedSaveTests.swift:603-605` | "the video suites in PhotoCoreTests run 255 to 460 s there, their wait at the video gate included, and now carry 20-minute limits". Only four of the eight gated suites carry a limit. The 255 to 460 s is #410's figure (`6930eeee`); the two runs this branch cites show 462 to 521 s for those four suites. | A reader sizing a limit from this comment uses a stale range. Say "the four video suites with limits ran 462 to 521 s there (runs 49882800822 and 50332201131) … now 20 minutes". | — |

### Questions

- For the owner (through the main session), with C13: is a #376 guard that holds idle and in full runs on
  this Mac, but caught the hang in only 1 of 2 runs under heavy load, acceptable in exchange for the
  shorter gate hold? The alternative is more Stops (24 over 0.2% to 4%, the first commit's choice). By the
  branch's own estimates that holds the gate about 3 to 4.5 minutes longer on a slow runner (6 to 8
  minutes against about 3.5), and the 20-minute arithmetic would need redoing.
- The engineer's proposal to take the gate outside the time limit (per test function, `.serialized` on the
  two parameterized gated tests) is sound as described. It would make `.videoTimeLimit` unnecessary. It
  is for the owner to pick, not a finding.

### Checked and fine

- **C11 fixed** (verified). `VideoExportTests.swift:460` is `_ = try await Deadline.run(…)`. A clean build
  in an empty `--scratch-path` recompiled everything. Its only warnings are `SmartAlbumTests.swift:165`
  and `VirtualCopiesTests.swift:170`, both pre-existing; none is in a changed file. (A touch-and-rebuild of
  the eight changed files in `.build` also printed none, but Swift Build does not show whether it
  recompiled, so only the clean build counts.)
- **C12 fixed** (verified):
  - `stopBudget` is 420 s, and the per-step bounds (240 s + 240 s a round) are above it, so the budget
    binds.
  - The outer `Deadline.run` returns at 420 s plus at most one `sample`, whatever the children do, so the
    gate is held at most that long.
  - The 12 stop points, from `0.008 + 0.018·k/11`, are 0.80%, 0.96%, 1.13% … 2.44%, 2.60%. Seven of them
    (1.13% to 2.11%) lie in 1.06% to 2.14%, two below and three above, as `status.md` says.
- **Scope** (verified). `git diff --stat origin/develop...HEAD` touches only `Tests/` (eight files) and
  three files under `docs/features/`. Nothing is under `Sources/`, `Package.swift`, `Scripts/` or
  `.github/`. All three commits are signed (`%G?` = G).
- **`.videoTimeLimit` coverage** (verified by grep):
  - Every `.videoWork` suite with a time limit now takes it: "HDR video to SDR", "Video format read from
    files", "Video look rendering" (which also covers its extension in `VideoLoupeLookTests.swift:196`)
    and "Video audio export".
  - The other gated suites ("Video export", "Video trims", "Videos", "Video export job") have no limit.
  - The two gated tests (`aPresetReachesPhotosAndVideosAsOneChange` in "Video looks", and
    `aVideoTestHoldsTheGate` in "Video work gate") are in suites with no limit.
  - No test-level `.timeLimit` inside the four suites would undercut the 20 minutes.
  - `FailedVideoSaveTests` is not gated: the gate lives in PhotoCoreTests' target.
- **The 20-minute arithmetic** (verified against both CI logs, downloaded with `gh run view --log`):
  - The four limited suites passed after 487.3, 492.4, 505.9 and 521.3 s in run 50332201131, and after
    461.8 to 503.4 s in run 49882800822.
  - The test build was 317.48 s. The Test step ran 16:04:02.9 to 16:21:38.3 (17.6 minutes), and the test
    run took 710.4 s, ended by `MemoryHeavy`.
  - With about 500 s of other gated work (the larger of the two runs' figures) and 420 s plus a sample
    for the Stop test, the last gated test waits about 960 s, under 1,200 s. One run then comes to about
    21.5 minutes of the step's 30.
- **A real hang costs CI about the same as before** (reasoned from the code). AV work runs under
  `Deadline` (240 s), which fails the test and releases the gate whatever the limit is. A #376 regression
  fails 240 s after its Stop. If it hangs only in round 2 on a slow runner, it fails at the 420 s budget
  instead, under the budget's label, with the stacks still showing `copyNextSampleBuffer`. Only a wait
  with no `Deadline` that honours cancellation, in one of the four suites, now runs 10 minutes longer. A
  wait that ignores cancellation runs to the step limit, before and after alike. That is acceptable.
- **Still catches #376** (verified). The scratch copy had `reader.cancelReading()` and
  `soundReader?.cancelReading()` back in `Transcode.cancel()`; the worktree was never edited, and its
  `git status` is clean.
  - Idle: 3 of 3 failed, after 259.6, 258.0 and 258.3 s. Each failed with "stopping stopped-0-3.mov at
    0.012909… did not finish within 240 s". The stacks show `Transcode.pump` in `copyNextSampleBuffer` /
    `FigSemaphoreWaitRelative`.
  - Full `swift test`: 3 of 3 failed by name, after 318, 306 and 285 s. The failing Stops were at 1.45%
    to 1.95% (all four of round 1), at 1.62%, and at 0.96%.
  - Load: see C13.
  - The probability of a miss is not bounded by these counts: 6 of 6 rules out only a miss rate of about
    1 in 2 (`docs/WORKFLOW.md`, **Determinism claims**).
- **The History test** (verified). `562c0aa6` does not touch `LibraryPanelTests.swift`, so the first commit's
  change stands, and the first pass checked it fails without #415's fix. It passed 5 of 5 here and in the
  full run.
- **Numbers in `status.md` checked against the CI logs or the code**:
  - The History test failed after 122.9 s with the three issues quoted. Its suite took 125.2 s,
    "Adjustment editor" 125.3 s and "Culling and undo" 128.7 s.
  - The old Stop test failed after 431.0 s, at `stopped-1-1` 0.0395.
  - `stoppingLeavesNothing` took 248.1 s.
  - The C12 section's 462 to 503 s and 487 to 521 s.
  - Seven Stops in range, two below and three above.
  - Estimates are labelled as estimates, except for what C13 and C14 point out.
- **Determinism, with the fix.** The first pass's structural argument still holds (no Stop can meet a read
  in flight). Passes here: 10 of 10 idle, three filtered video runs, one full run.

### Not filed

- **The hang window moves with load.** It is a property of AVFoundation's timing, not of this branch. It
  is recorded in C13 so the test's comment says it; no issue needed.
- **The scratch copies are deleted.** The unfixed copy (with the probe
  `Tests/PhotoCoreTests/ReviewHangWindowProbe.swift`, never in the worktree) and the clean build folder
  were under `/private/tmp/claude-501/s/284674967493/scratchpad/`. Its logs stay there: `unfixed-*.log`,
  `full-unfixed-*.log`, `stop-unfixed-loaded-*.log`, `probe-*.log`. Every `yes` and test process this
  pass started has ended. The worktree is unchanged apart from this section.

### Follow-up

(For the engineer's fixes to C13 to C16, each Fixed, Not fixed or Withdrawn, with the commit.) C11 and C12
from the first pass: both **Fixed** in `562c0aa6` (see Checked and fine).

## CI time limits, third pass (2026-12-18)

Owner: code-reviewer. Date: 2026-12-18. Step 4 of `docs/WORKFLOW.md`, third pass, by a fresh reviewer.
Reviewed: `bug/ci-test-time-limits-stop-history`, `6c3854f2..204796d5` (one commit, signed, `%G?` = G).
Build and tests (each bounded with `perl -e 'alarm 900; exec @ARGV'`): clean `swift build --build-tests`
in an empty scratch path, exit 0, "Build complete! (59.97 sec)". Its only warnings are the pre-existing
`SmartAlbumTests.swift:165` and `VirtualCopiesTests.swift:170`. `swift test --filter "Video|AudioFile"` on
that build, once, exit 0: "141 tests in 19 suites passed after 12.963 seconds", plus "1 test in 1 suite
passed" (PhotoAppTests' `FailedVideoSaveTests`).

### Verdict

Ready for the pull request. `204796d5` changes comments and `status.md` only. C13 to C16 are fixed as the
second pass asked, and the numbers check out against that pass's measurements, the CI logs it verified and
`build.yml`. Three Nits remain (C17 to C19): sentences that still say a little more than was shown. Two of
them repeat the second pass's own suggested wording. The engineer may fix or drop them; none blocks.

### Findings

| # | Severity | Where | Finding | Failure | Rule |
|---|---|---|---|---|---|
| C17 | Nit | `Tests/PhotoCoreTests/VideoExportTests.swift:404-405` | "So a pass on a busy or slow runner … does not show that #376 is gone; idle and in full runs here it does." Idle, the stress runs support it: 7 Stops in a range where 11 to 14 of about 15 Stops hung each run. For full runs, the evidence is 3 of 3 failures, and one of them was at 0.96%, outside the idle range, so full runs here already behave partly like load. Three failures out of three rule out only a miss rate above about 63% (the second pass: 6 of 6 rules out about 1 in 2). | A reader treats a green pre-push run as proof that #376 is gone, which 3 of 3 does not show. `status.md:592-594` says it correctly ("guards it in the conditions it was shown in"). Suggested: "idle and inside full runs here it caught #376 every time (3 of 3 each)". | `docs/WORKFLOW.md`, **Determinism claims** |
| C18 | Nit | `VideoExportTests.swift:440-445`; `status.md:522`, `:540`, `:599-602` | "this test's three rounds come to at least about 3.5 minutes there", then "this test's rounds go to at most 16 [frames], which points to rounds shorter than it was". The 60 s is a floor for the old test's second round (Stops at 3.3% to 5.5%, frames 19 to 33), not for this test's rounds. The comment's own argument says this test's rounds are shorter. The old round most like them (Stops up to 2.5%, at most 15 frames) fit inside the 81 s together with the clip. The third round is not measured at all. | The figure is called a floor ("at least", "a floor: C14") while the next sentence argues that it overstates. This came from the second pass's own suggested wording in C14. It does not change the budget: both arguments make 420 s safer, not tighter. Suggested: "about 3.5 minutes if each later round takes as long as that round's 60 s, which is a floor for that round; an estimate, not measured". | shown/inferred |
| C19 | Nit | `Tests/PhotoCoreTests/Support/VideoWork.swift:55-58`; `status.md:555-557`, `:604-606` | "one that ignores it (the gate's own wait among them) keeps holding the test and the gate". A test that waits in `VideoWorkGate.enter()` (`withCheckedContinuation`, line 76) does not hold the gate: another test does. Trace: test B is queued, and its 20-minute limit fires. Swift Testing records the issue and cancels B, but cancelling does not resume the continuation. B keeps waiting until the holder calls `leave()`, then takes the gate and runs its body already cancelled. | Only "and the gate" is wrong for the gate's own wait. Such a wait holds its test and keeps its place in the queue, and it takes the gate only when its turn comes. The second pass's C15 used the same phrase. Suggested: "keeps holding the test (a test waiting at the gate keeps its place, and takes the gate when its turn comes)". | shown/inferred |

### Questions

- Unchanged from the second pass and still open with the owner: keep 12 Stops (a guard that holds idle
  and in full runs here) or go back to 24 (more cover under load, a longer gate hold). The commit says this
  is open: `status.md:584` "whether to go back to 24 Stops is with the owner" and `:597-598` "now a
  question for the owner". No sentence says it was decided.

### Checked and fine

- **No executable change** (verified). `git diff -U0 6c3854f2..204796d5 -- '*.swift'` has no added or
  removed line that is not a `///` comment. Files: the three test files and `status.md`. Nothing under
  `Sources/`, `Scripts/`, `Package.swift` or `.github/`. `stopCount` (12), the stop-point formula,
  `stopBudget` (420), `.videoTimeLimit` (20 minutes) and `FailedVideoSaveTests`' 10 minutes are as before.
- **C13 fixed.** The comment (`VideoExportTests.swift:395-405`) and `status.md:432-434`, `:517-518` now
  say the 1.06% to 2.14% range was measured idle only. They give the loaded results and the 1 of 2 loaded
  pass. "0.20% to 6.0%" is wider than the second pass's suggested "0.3% to 3.3%", but it is that pass's
  data: `probe-loaded-1.log` (the 10 s bound) has `HUNG` at 0.0020, 0.0065 and 0.0600. In that run every
  other Stop reached its point in 0.3 to 1.6 s and ended within its round, so a Stop still running after
  10 s is very likely a hang. The 50% and 70% figures are labelled as the reviewer's estimate, not a
  measurement (`status.md:594-597`). "3 of 3 idle and 3 of 3 inside a full `swift test`" matches.
- **C14 fixed as asked.** "At least" and the frame-count argument are both there. 19 to 33 frames checks
  out (the old Stops 4 to 7 at 3.26% to 5.5% of 600 frames), and so does at most 16 (2.60% of 600 is
  15.6). See C18 for the remaining wording.
- **C15 fixed.** The comment and `status.md` now say the limit records an issue and cancels the test. The
  retry claim checks against `.github/workflows/build.yml`: the Test step runs `swift test`, and on a
  signal-11 match it runs a second plain `swift test` in the same step. The first run has already built
  the tests (the Build step runs plain `swift build`, without the tests), so the retry recompiles nothing and is the test run
  again: 710.4 s (about 11.8 minutes) in run 50332201131. 17.6 + 11.8 ≈ 29.4, "about 30"; 17.6 × 2 = 35.2.
  Also verified: "about 25.5 minutes into the step" (317 s of build plus 1,200 s ≈ 25.3) and "about 21.5"
  (317 + 960 s ≈ 21.3).
- **C16 fixed.** "The four video suites … with limits ran 462 to 521 s … in runs 49882800822 and
  50332201131": the second pass verified 461.8 to 503.4 s and 487.3 to 521.3 s for those four suites.
- **No new contradiction** between the files. "None outside that range" (`VideoExportTests.swift:397`)
  now sits under "On an idle Mac". "Half the budget" and "would only hold the video gate longer" are gone
  from both files.

### Not filed

- `FailedSaveTests.swift:603-606`: "opening a video takes minutes on the CI runner" is backed by suite
  times that are mostly waiting at the gate. This text is from #410, before this branch, and C16 asked only
  for the numbers.
- `VideoExportTests.swift:411-412` "so it never holds the video gate longer" leaves out the stack sample
  that `stopBudget`'s own comment (`:437-438`) adds. Earlier passes reviewed it, and the sample is a few
  tens of seconds.
- The build and test outputs are in the scratchpad (`review3-build.log`, `review3-video.log`,
  `review3-build/`). This pass started no process that is still running, and the worktree is unchanged
  apart from this section.

### Follow-up

C13, C14, C15 and C16 (second pass): **Fixed** in `204796d5`, each as that pass asked (see Checked and
fine). C17 to C19: Nits for the engineer to fix or drop.

## CI time limits, fourth pass (2026-12-18)

Owner: code-reviewer. Date: 2026-12-18. Step 4 of `docs/WORKFLOW.md`, fourth pass, by a fresh reviewer.
Reviewed: `bug/ci-test-time-limits-stop-history`, `8a91e1f1..d3112381` (one commit, signed, `%G?` = G).
Build and tests: not run, by instruction (a full test run was using this worktree's build folder). The
commit changes comments and `status.md` only (below), so the third pass's build and test results still
apply.

### Verdict

Ready for the pull request. `d3112381` fixes C17, C18 and C19 as the third pass asked, and the new
wording matches the code and the measurements. One Nit remains (C20): an ambiguous half-sentence in the
C17 fix. The engineer may fix or drop it; it does not block.

### Findings

| # | Severity | Where | Finding | Failure | Rule |
|---|---|---|---|---|---|
| C20 | Nit | `Tests/PhotoCoreTests/VideoExportTests.swift:405-407`; `docs/features/video-export-crash-under-load/status.md:635-636` | "it caught #376 every time (3 of 3 each), which shows it catches it often there, not always." The last words can be read as "it does not always catch it". Nothing measured shows a miss idle or inside a full run here: 3 of 3 does not show "always", but it does not show "not always" either. | A reader takes it as a known miss rate here. Suggested: "which shows it catches it often there, not that it always does". | shown/inferred (`docs/WORKFLOW.md`, **Determinism claims**) |

### Questions

- Unchanged and still open with the owner: keep 12 Stops or go back to 24. The commit words it as open:
  `status.md:588` "whether to go back to 24 Stops is with the owner", `:601-602` "now a question for the
  owner", and `:630-631` "keeping 12 Stops or going back to 24 is still open with the owner". No sentence
  says it was decided.

### Checked and fine

- **No executable change.** `git diff -U0 8a91e1f1..d3112381 -- '*.swift'` has no added or removed line
  that is not a `///` comment. Files: `VideoWork.swift`, `VideoExportTests.swift` and `status.md`. Nothing
  under `Sources/`, `Scripts/`, `Package.swift` or `.github/`. `stopCount` (12), `stopBudget` (420) and
  `.videoTimeLimit` (20 minutes) are unchanged.
- **C17 fixed** (`VideoExportTests.swift:404-407`, `status.md:633-636`). "Idle and inside full runs here
  it does [show #376 is gone]" is gone. The comment now gives the evidence in the words the third pass
  suggested ("caught #376 every time (3 of 3 each)"). See C20 for the tail.
- **C18 fixed** (`VideoExportTests.swift:441-448`; `status.md:519-524`, `:542`, `:603-606`, `:637-642`).
  The 60 s is now a floor for the old test's second round only. The 3.5 minutes is called an estimate, "not
  a floor or a measurement for this test", under the condition that each later round took that long
  (81 + 60 + 60 s is about 3.4 minutes). The frame argument (at most 16 against 19 to 33) and "its third
  round has no CI figure" are both there. No "at least about 3.5" or "a floor: C14" is left in the three
  files. "Why 20 minutes" now says "an estimate: C18", and its 710 s (about 500 + 210 s) is unchanged.
- **C19 fixed, checked against the code** (`VideoWork.swift:55-60`; `status.md:557-561`, `:609-610`,
  `:643-650`).
  - `VideoWorkGate.enter()` (`:73-79`) suspends in `withCheckedContinuation` with no cancellation handler.
    So cancelling a queued test resumes nothing: it keeps waiting and keeps its place in `waiting`.
  - `leave()` (`:86-92`) resumes the first waiter without clearing `isTaken`, so the gate passes straight
    to it at its turn.
  - `provideScope` (`:26-36`) then calls `function()` in the same task. Swift Testing's time limit has
    already cancelled that task, so the body runs already cancelled.
  - While it waits it holds no gate: `isTaken` belongs to whichever test is running. The holder is the
    "wait inside the gate that ignores it", and only that one holds the gate.
  - The text says each of these points, and nothing in it says more than the code does.
- **No contradiction between the files.** The comment, `.videoTimeLimit` and `status.md` give the same
  numbers and the same split between a wait at the gate and a wait inside it. The rewritten C14 and C15
  entries in `status.md` point to C18 and C19 and no longer repeat the old wording. `status.md:595-598`
  ("guards it in the conditions it was shown in") agrees with the new comment.

### Not filed

- `status.md:524` is one long line where the C18 text was put in ("for this test, whose rounds stop
  earlier (C14, C18 below). The clip (600 frames, the"). The Markdown output is the same, so it is not a
  finding.
- No build or test was run, and no process was started. The worktree is unchanged apart from this
  section.

### Follow-up

C17, C18 and C19 (third pass): **Fixed** in `d3112381`. C20: a Nit for the engineer to fix or drop.
