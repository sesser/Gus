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
