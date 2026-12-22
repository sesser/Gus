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
