# A stopped video export can wait forever in `cancelReading`: code review

Owner: code-reviewer. Date: 2026-12-22. Step 4 of `docs/WORKFLOW.md`.
Reviewed: `bug/video-export-stop-deadlock`, `06ace366`..`bae30b69`. Build and
tests: `swift build` clean; the CI toolchain (Xcode 26.3, scratch copy) builds
with only the two old warnings; video suites 142 of 142 (54 s); full
`swift test` passed (2,230 tests with 1 known issue, and 100 tests; 157 s).

## Verdict

The code is right and I found no defect in its logic. Not ready for QA until
C1 to C3 are fixed: one log line, and three things `status.md` leaves out, one
of which the owner needs for the open question.

## Findings

| # | Severity | Where | Finding | Failure | Rule |
|---|---|---|---|---|---|
| C1 | Should fix | `status.md:67`, `:102`–`:107`; `VideoExporter.swift:317` | "It makes a Stop independent of it" is too strong, and Limits names only `cancelWriting()` as a wait that is left. `transcode` still waits without limit for both pumps, and a pump sees the flag only before its next read. | An export whose pump is stuck in `copyNextSampleBuffer` (the open hang) never ends when stopped: `tearDown` is not reached, and the 5 s limit does not apply. By `status.md`'s own inference (one read scheduler per disk) that is most likely for exports running beside or after a stalled one. Say so in Fix and Limits. No code change asked: the writer can't be cancelled while an append may follow, so this belongs to the open part of #376. | Honest status |
| C2 | Should fix | `ReaderTeardown.swift:42` | When the limit runs out, nothing is logged. | If the stall happens again, the Stop ends normally and `stoppingNeverLeavesAnExportWaiting` passes, so neither CI nor a user's log shows that a reader was left behind. A later hang in the same process would then look unrelated, while #376 is still being investigated. Log an error when the timer, not the readers, ends the wait (`VideoExporter.log` is the pattern). | #376 stays open |
| C3 | Should fix | `status.md:80`, `:179`; `ReaderTeardown.swift:11` | The cost of a reader left behind is given as a thread and memory. It also keeps the source video open. | Shown with a cancel that blocks: after the Stop had ended, `lsof` still listed the source under our process, and no longer did once the cancel returned. For a master on an external disk, macOS should then refuse to eject the disk until the app quits (inferred, not tried). The owner should know this before ruling. | Volumes can go offline |
| C4 | Nit | `status.md:97`; `VideoExportTests.swift:487` | "Lands at a set frame on any machine" is not quite true. | The Stop is skipped until `running` holds the task, so a delay there moves it to a later frame. The test holds anyway; the argument is under Checked. Say "within the clip, with both readers still reading". | Determinism claims |
| C5 | Nit | `status.md:42`–`:45` | The conclusion (the sound's reader) is right, the addresses are not. | `sample` prints return addresses (checked with a small program), so `+112` is the return address of the call, not the call. In my Xcode 26.3 build of `06ace366` the picture's cancel returns at `+100` (line 310) and the sound's at `+112` (line 311, as the sample says). | |

## Questions

None for the designer or product manager. My view on the owner's question
(5 seconds, or no limit): keep the limit.

- **With it**, a stall costs a thread, that export's memory and an open source
  file until the app quits, and the batch and the app's own quit are not held
  up. A reader that is only slow finishes later and is then released.
- **Without it**, the same things are held, and the export also never ends.
- **What it doesn't buy:** other exports in that session may still hang (C1),
  so after a stall, quitting is the real cure.
- 5 s is above the longest whole Stop measured (4.8 s, under extreme load).
  Running over it by mistake does no harm beyond a later export starting while
  the reader is still stopping.

## Checked and fine

- **Every early exit of `Transcode`.**
  - `startWriting` fails: `cancelWriting` is new on this path. It is a no-op
    (status is failed); tried with a missing folder and an existing file, no
    exception. The readers never started, so they are skipped.
  - `startReading` fails for either reader: the writer is cancelled, then only
    a reader that is reading. No pump has started. By reading, not run.
  - A read fails, Stop, or task cancellation: both pumps have returned, so no
    read or append is running, as both headers require.
  - The writer fails part-way: run on a full 3 MB disk image. It ended in 0.4 s
    with "Disk Full", both readers were cancelled, and no file was left.
  - `finishWriting` fails: `cancelWriting` is a no-op, and `removeLeftovers`
    removes the file.
  - Stop during or after `finishWriting`: `export` throws at its last check and
    removes the file.
- **R24.** `cancelWriting` is waited for in full before `removeLeftovers`, and a
  reader left behind writes nothing.
- **`ReaderTeardown` concurrency.** The continuation is taken under a lock and
  resumed outside it, so exactly once. The timer keeps only that lock. `run`'s
  caller touches no reader or writer afterwards; the queue's closure keeps
  `Transcode` alive while a cancel is stuck, so nothing is deallocated under
  it. Released later, it goes on that queue (the test's second half).
- **`AudioFileStore`.** Its reading queue is done before the teardown starts, and
  cancelling still gives `CancellationError`.
- **Completed exports.** Same calls in the same order as before; the teardown is
  never reached. No pipeline version or golden change is needed.
- **The new test fails without the fix.** With the old order put back in a
  scratch copy it failed by name at 240 s (1 of 1; the failure is not a matter
  of chance).
- **Its determinism claim: structural, and it holds.** The block is a semaphore.
  The Stop is offered again on each of about 600 frames. Both readers must
  still be reading: the writer took only 5.8 s of sound with no picture at all,
  so the 20 s sound can't end before a Stop in the first 14 s or so. 11 of 11
  passes here, as a check and not as the evidence.
- **Evidence.** The sample matches the claims: three threads in
  `cancelReading`, three in `CMSampleBufferMakeDataReady`, no picture reader
  threads, no pump. The Stops in the table add up to 1,248, and 1 in 400 is the
  right bound. That the stall was not reproduced is said plainly.
- Commits are signed. README's #376 line stays true.

## Not filed

- `tearDown` waits for `cancelWriting()` without limit: never seen stuck, and
  R24 needs its end. Already in `status.md`.
- If the picture's reader sticks, the sound's is never cancelled: it is left
  behind with it, and nothing waits for either.
- No test stops `AudioFileStore`'s check with a reader that doesn't stop: the
  helper is the same and is tested.

## Follow-up

Second pass, 2026-12-22: `5b47d0ff` only. **Ready for QA.** C1 to C5 are fixed
and the fixes brought in no new finding.

| # | State | Commit | Checked |
|---|---|---|---|
| C1 | Fixed | `5b47d0ff` | Fix and Limits now say that a Stop of an export stuck in a read never ends, and why. What Limits adds about `AudioFileStore`'s check is right: its wait ends only when `decode` returns. |
| C2 | Fixed | `5b47d0ff` | An error is logged when the timer ends the wait, and only then. |
| C3 | Fixed | `5b47d0ff` | The open source file is in Fix, in the owner's question and in the doc comment, with what was shown and what is inferred kept apart. |
| C4 | Fixed | `5b47d0ff` | Both places say "within the clip, with both readers still reading". |
| C5 | Fixed | `5b47d0ff` | Line 311 and the return addresses `+100` and `+112` match what I found in the first pass. |

**Checked in the fix commit**

- **Resumed exactly once, in both orders.** Each side takes the continuation
  under the lock, which leaves nil, and resumes only what it took. The timer
  first: this test, whose readers finish later. The readers first: every
  normal Stop, whose timer then finds nil, and so logs nothing. No continuation
  misuse was reported in a full run. The timer now also holds the teardown's
  settings for up to 5 s, but no reader or writer.
- **The log line has nothing private in it:** fixed text and the limit. Seen in
  the system log as "A video or audio reader had not stopped 0.1 s after it was
  cancelled; left behind".
- **The test's new check.** With the log line taken out in a scratch copy, it
  failed by name (1 of 1, its wait cut to 15 s; not a matter of chance).
- **Determinism claim.** Structural for the Stop, as in the first pass. The line
  is written before the Stop ends, and only this test uses 0.1 s. One thing is
  outside the test: the log daemon has to hand the line back, which nothing
  documents. `status.md` names it. No flake is suspected. 16 of 16 passes here
  (8 idle, 6 in a row with 100 busy processes during the first two, 1 in the
  video suites beside 28 busy processes, 1 in a full run) and the engineer's 22
  bound it at about 1 in 13 (95%), no better. Two older tests read the log the
  same way and passed on the three latest green CI runs of `develop` that I
  looked at (one of them exists only in the newest).
- **Time.** In the 11 runs I timed, the first read found the line. A read took
  1.2 to 1.5 s, once 3.7 s, and 4.4 s beside 100 busy processes, against 240 s
  allowed. The test takes about 2.1 s alone. Its three deadlines add up to 12
  minutes, inside `.videoTimeLimit` (20).
- **Build and tests.** `swift build --build-tests` and the CI toolchain
  (Xcode 26.3, scratch copy) build, the latter with only the two old warnings.
  Video suites 142 of 142 beside 28 busy processes (161 s). Full `swift test`
  in the scratch copy, 124 s: everything passed but the known issue and the
  Help Book test that asks git, which can't pass in a copy that is not a
  repository; its suite passes in the real one (26 of 26).
- The commit is signed.

**Not filed**

- `logged` throws if the log store can't be read, where the two older tests try
  again. Not seen to happen, and the failure would say why.
- Each read of the log holds one cooperative thread for its 1 to 4 s, as in the
  older tests.

The owner's question (5 seconds, or no limit) is still open. QA can start
without it; a ruling for no limit would change `ReaderTeardown` and this test,
and need another pass.

### Third pass, 2026-12-22: `360f82db` only (the tests for QA's Q1)

**Not ready for QA yet: C6 is one line in a test.** The tests answer Q1: both
reach the failure branch and check what they say. C7 has to be closed before
the pull request, not before QA. No source changed, so nothing in the exporter
is in question.

| # | Severity | Where | Finding | Failure | Rule |
|---|---|---|---|---|---|
| C6 | Should fix | `VideoExportTests.swift:610`; `status.md:133` | `aFailureCancelsTheReaderStillReading` depends on time, though `status.md` says neither test does. It leaves `readerTeardown.grace` at 5 s and reads `cancels` as soon as the export ends. | Shown in a scratch copy: with a `cancelReading` that took 5.5 s, the export ended at its limit and the test failed at line 625 with no cancel recorded (1 of 1). With `grace` at 240 the same slow cancel passed. A cancel took 1.4 ms here, so this needs a starved runner or Core Media's stall, which is what CI had. The stall would then look like a missing teardown. Set `exporter.readerTeardown.grace = Deadline.seconds`: a slow cancel passes, and one that never returns fails by name at the deadline, with stacks. Correct the Determinism paragraph too. | Determinism claims |
| C7 | Should fix, before the pull request | `VideoExportTests.swift:559`, `:600`; `status.md:140` | Both tests rest on how AVFoundation answers two broken clips, seen on macOS 27.3 only. **Their behaviour on CI's macOS 26 is unverified**, and there is no macOS 26 to test on here. | CI skips the owner's pull requests, so the first macOS 26 run would be `develop`'s, after the merge. The second test goes red there if the writer refuses the `zzzz` track, if the exporter gives `unsupported`, or if the sound's reader starts and fails only at its first read (the picture is then read to its end and nothing is cancelled). The first goes red if the damaged sound decodes without an error. None of these is known to happen. See below. | Tests are deterministic |

**Closing C7.** `build.yml` has `workflow_dispatch`, so it can run on the pushed
branch before the pull request: `gh workflow run build.yml --ref
bug/video-export-stop-deadlock`. It has its own concurrency group, so it does
not cancel `develop`'s run. If both tests pass, record the run in `status.md`;
no code is needed. If one doesn't, skip it where its premise doesn't hold, as
`GPUDemosaicDecodeTests.systemReadsSmallXTrans` does: an `.enabled(if:)` with a
reason, whose condition writes the clip and asks a reader set up as
`Transcode`'s (under a `Deadline`) whether it refuses to start, or fails
part-way. The condition must not go through `VideoExporter`, or a broken
exporter would skip its own test. `Test.cancel` is not in CI's Swift 6.2.

**Checked and fine**

- **The branch is reached.** With a print in `run`'s `catch` (scratch copy), the
  first test gave "Cannot Decode", sound failed, picture completed. The second
  gave -11800 (`fmt?`), sound failed, picture still reading. The writer was
  writing in both. `Failure.failed` is made only in `Transcode.failure`, called
  only inside `run`.
- **What each catches, as `status.md` says.** 1 of 1 each, not a matter of
  chance:

  | Taken out | First test | Second test |
  |---|---|---|
  | The whole teardown | passes | fails, line 625 |
  | The queue (cancel in place) | passes | fails, line 625 |
  | `cancelWriting` only | passes | passes |

- **The rest of the determinism argument is structural and holds.** The index
  is the last 0.4% of the file or less, so the damage is always in the media.
  The picture is read to its end whatever the sound does, so the hidden file
  is looked for at every frame written. In the second test nothing has read
  from the picture's reader, so it can't have completed.
  `AVAssetReader.h` says `startReading` validates the outputs' settings, which
  supports the refusal at the start but doesn't promise it for this format.
- **Runs here, as a check.** The two tests 30 of 30 (load average 22 to 40),
  which bounds a flake at about 1 in 10 and no better. Full `swift test`, 144 s:
  2,232 tests with the 1 known issue, and 100 tests.
- **Conventions.** Both take the suite's `.videoWork` gate and run the export
  under a `Deadline`. The clips are written outside it, as in the suite's other
  tests. They hold the gate for 0.3 to 4 s, and an export that hangs for 240 s.
- No test support or fixture code changed. The commit is signed.

**Correction to my second pass.** I wrote that `aStopEndsThoughTheReadersDoNot`
is "inside `.videoTimeLimit`". The "Video export" suite does not take that
trait; the deadlines alone bound it, and these two tests. That was already so
on `develop` and was accepted in the review of PR #419.

**The proposed issue** (a damaged picture exports as a success) is accurate for
what it describes. On this branch, whose reading and completion code is
`develop`'s, the silent damaged clip exported with no error, 4.0 s long, with
80, 81 and 82 of 120 frames in three runs (the clip is encoded anew each time,
so say "about 81"). One thing to add, since it points at a fix: it is the
video composition output that says nothing. A plain
`AVAssetReaderTrackOutput` on the same clip failed with "Cannot Decode" after
47 to 50 frames. Tried with an SDR clip and no look only.

**Not filed**

- The first test doesn't fail without the teardown, and no test covers a writer
  that fails while both readers read. Both are in `status.md`; the second needs
  a full disk, and was run by hand in the first pass and by QA (S5).

### Fourth pass, 2026-12-22: `20b1409c` only (the answer to C6)

**Ready for QA to confirm Q1.** C6 is fixed and there is no new finding. C7 is
still open: it has to be closed before the pull request, not before QA.

| # | State | Commit | Checked |
|---|---|---|---|
| C6 | Fixed | `20b1409c` | The test sets the limit to `2 * Deadline.seconds`; the runs below show what that changes. `status.md`'s Determinism paragraph now matches the code. |
| C7 | Open, before the pull request | | Neither failure test has run on macOS 26. It needs the branch pushed and a CI run, which is the owner's decision. `status.md` says so in its header, in Determinism and under Review findings, with the fallback. |

**The doubling is right, and my `Deadline.seconds` was not.** Two Dispatch
timers of the same length do not run in the order they were set. In a small
program, with 10 s timers set 5 ms apart, the second ran first 91 and 99 times
out of 200. With equal limits, a cancel that never returns could therefore
still have failed as a missing teardown. At twice the length, the deadline
comes about 240 s before the teardown's limit.

**What the test does now** (scratch clone, 1 of 1 each; none is a matter of
chance):

| Change | Result |
|---|---|
| Cancel takes 5.5 s, limit as committed | passes |
| The same cancel, limit back at 5 s | fails, no cancel recorded (C6 again) |
| Cancel never returns, deadline cut to 10 s (so the limit is 20 s) | fails by name at the deadline; the stacks show `reader.teardown` |
| Teardown taken out | still fails at the check of the recorded cancels |

**Determinism claim: structural, and it holds.** The cancel is recorded before
the teardown can end the export, unless the limit runs out first, and the
deadline now comes before that. The premise about AVFoundation is C7. As a
check, not as the evidence: the two failure tests 20 of 20 here with no load
added, and the video suites 144 and 1 (20 s). The full `swift test` was not run
again, since only one line of one test changed; the engineer's passed.

The app's 5 s is unchanged, no source changed, and the commit is signed.
