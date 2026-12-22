# A stopped video export can wait forever in `cancelReading`: QA

Owner: qa-tester. Date: 2026-12-22. Step 4 of `docs/WORKFLOW.md`.
Tested: `bug/video-export-stop-deadlock` at `86558a5c`, on a 14-core Mac, macOS 27.3 (26C62), Swift 6.4.4, SDK 27.3.
The Mac was shared with other sessions (load averages 5 to 58 during the test runs).

## Verdict

**Passes.** The new test fails with `develop`'s order (the thread waits on the cooperative pool, as on CI) and passes
on the branch, and 100 Stops in the bundled app each ended at once, left nothing and were followed by a complete export.
One minor finding, a missing test (Q1). #376 stays open: an export stuck in `copyNextSampleBuffer` still never ends.
Core Media's stall itself was not reproduced here, so nothing shows that it is gone.

## Acceptance criteria

A bug fix has no PRD; each row is a part of the **Bug** section of `status.md` or of issue #376's 2026-12-22 comment.

| Part | How | Evidence | Result |
|---|---|---|---|
| B1. Steps: a Stop of an export with sound ends | Test, Script | `VideoExportTests/stoppingLeavesNothing`, `stoppingNeverLeavesAnExportWaiting`; S1 to S3: 100 of 100 Stops ended within 0.63 s (0.5 s of that is the script's own pause) | Pass |
| B2. Expected: a Stop leaves no file (R24) | Test, Script | The same two tests; S1 to S3: `expect files … 0` after every Stop, and `ls -A` showed no hidden file at the end | Pass |
| B3. Actual and root cause: a Stop does not depend on `cancelReading` returning | Test | `aStopEndsThoughTheReadersDoNot`: with `develop`'s order it failed at its 240 s deadline (S7); on the branch 15 of 15 | Pass |
| B4. The cancel is off Swift's cooperative pool | Test | The same test expects both readers cancelled on `reader.teardown` | Pass |
| B5. The wait for the readers is limited, to 5 s | Test, source | The same test with a 0.1 s limit. The default of 5 is `ReaderTeardown.grace`; no test pins the number | Pass |
| B6. A reader left behind is logged, and only then | Test, Script | The same test reads the line. The system log for the whole session has 5 such lines, all 0.1 s ones from that test's runs; none from the app | Pass |
| B7. After a normal Stop the source is no longer being read | Script | S1 to S3: `lsof` of the running app after the Stops lists no master, and `sample` shows no `reader.teardown` thread | Pass |
| B8. A following export of the same clip completes | Script | S1 to S3: 600 frames, 938 audio packets, 20.000 s, decodes with no error | Pass |
| B9. A failure takes the same path, ends and leaves no file | Script | S4 (damaged source: "Cannot Decode"), S5 (full disk: "Disk Full"). No automated test (Q1) | Pass |
| B10. `AudioFileStore`'s check uses the same helper | Test, Script | `VideoAudioExportTests/anAddStoppedDuringItsCheckKeepsNothing` (cancel); S3 (an add that succeeds) | Pass |
| B11. Completed exports are unchanged | Test, Script | Video suites; S6: `develop` and branch exports have identical decoded picture and sound | Pass |
| B12. Limit, as stated: a Stop of an export already stuck in a read never ends | Source | `status.md`, **Limits**. It cannot be provoked on demand, and this branch does not claim to fix it | Not fixed, stays on #376 |

### Runs

| Run | Result |
|---|---|
| `swift test --filter "Video\|AudioFile"` (limit 25 min), 3 times | 3 of 3: 142 tests in 19 suites, and 1 test in 1 suite; 15 to 24 s |
| The four Stop tests by name (`aStopEndsThoughTheReadersDoNot`, `stoppingNeverLeavesAnExportWaiting`, `stoppingLeavesNothing`, `anAddStoppedDuringItsCheckKeepsNothing`) | 4 of 4 |
| `aStopEndsThoughTheReadersDoNot` alone, repeated | 10 of 10, 2 to 15 s each |
| Full `swift test` (limit 25 min) | Passed: 2230 tests in 277 suites with 1 known issue (#346), and 100 tests in 17 suites; opt-in tests skipped |
| `Scripts/build-app.sh` | Exit 0, no warning, SDK 27.3 |
| `Scripts/test-app.sh --bundle build/Gus.app` | 9 passed, 0 failed (45 s) |

After the runs no copy of the app that QA started was running, and the owner's library folder had no file newer than
the start of the session.

## Findings

**Q1 (minor, does not block): no test runs a video export that fails after it has started.**
- Steps: in a scratch copy of the branch, record every non-cancellation error that reaches the `catch` in
  `Transcode.run`, then run `swift test --filter "Video|AudioFile"`.
- Expected: at least one test goes down that path, since the fix changed it ("Failures now take the same path").
- Actual: nothing was recorded, with all 143 tests passing. The path works when tried by hand (S4, S5).
- What a test can do cheaply: export a clip whose middle bytes are overwritten and expect a throw and no file (S4 shows
  that AVFoundation fails on such a clip; not tried with a `SyntheticVideo` clip). It would catch a failure that no
  longer ends or that crashes in the teardown. It would not fail if the teardown were removed, because `export` removes
  its leftovers anyway, and a writer failure that leaves readers reading needs a full disk. Add it, or say why not.

## Scripts

Every launch ran a copy of the development bundle's executable directly (never `open`, never activated), with its own
identifier `me.sesser.gus.debugtest`, ad-hoc re-signed, with `-ApplePersistenceIgnoreState YES --library-root <lib>
--debug-script "…"`. `<S>` is a scratch folder. A wrapper timed each output line, listed hidden files appearing in the
destination, and would have sampled and killed a launch silent for 90 s (none was).

**Library.** Two clips made with ffmpeg, a damaged copy, an added sound, and `photobench` files:

```
ffmpeg -f lavfi -i testsrc2=size=1280x720:rate=30:duration=20 -f lavfi -i sine=frequency=440:sample_rate=48000:duration=20 -ac 2 -c:v libx264 -bf 0 -pix_fmt yuv420p -preset veryfast -c:a aac -b:a 128k <S>/masters/Sound/NOBF_0001.MOV
ffmpeg -f lavfi -i testsrc2=size=1280x720:rate=30:duration=20 -f lavfi -i sine=frequency=330:sample_rate=48000:duration=20 -ac 2 -c:v libx264 -pix_fmt yuv420p -preset veryfast -c:a aac -b:a 128k <S>/masters/Sound/CLIP_0001.MOV
ffmpeg -f lavfi -i sine=frequency=660:duration=15 -c:a aac <S>/music.m4a
swift run -c release photobench generate --output <S>/masters/Extra --jpeg 2 --dng 0 --heic 0 --videos 1 --video-seconds 10 --jpeg-size 1200x800
swift run -c release photobench import --library-root <S>/lib --source <S>/masters --imageio
```

`DAMAGED_0001.MOV` is `NOBF_0001.MOV` with 600,000 random bytes written from two fifths of the way in.
`CLIP_0001` has B-frames; `NOBF_0001` has none.

**S1 to S3, Stop loops.** An export of these clips takes about 2 s; the Stops came 0.2 to 1.15 s after its start.

```
await grid; print selection; focus <clip>; export window; export set dest=<out> reveal=off vformat=<fmt>; export print; export close;
export run nowait; wait 0.00; print activity; stop; await export 30; expect files <out> 0;
export run nowait; wait 0.05; print activity; stop; await export 30; expect files <out> 0;
… (the wait rises by 0.05 s to 0.95, then starts again) …
print messages; print items; await file <S>/<name>.release 120;
export window; export run; await export 120; expect files <out> 1; quit
```

While it waited for the release file, the wrapper ran `lsof -p <pid>` and `sample <pid> 3`, then created the file.

| Script | Clip and setup | Stops | Result |
|---|---|---|---|
| S1 | `NOBF_0001`, MOV | 40 | All ended, 0 files each; following export complete |
| S2 | `CLIP_0001` (B-frames), MP4 | 40 | The same |
| S3 | `NOBF_0001` with added audio, MOV: before `export window`, `loupe; wait 2; video audio add <S>/music.m4a; await writes; video audio; grid; wait 1;` | 20 | The same |

- `print activity` showed the export's job running just before every Stop, and each Stop had a new `.partial` file, so
  all 100 landed on a running writer.
- Activity: "Export stopped after 0 videos."
- A first run of S3 ended at `await loupe` (exit 2): that condition never holds for a video. `wait 2` replaced it.

**S4, a source that fails part-way.**

```
await grid; focus DAMAGED_0001; export window; export set dest=<out> reveal=off vformat=mov; export run; await export 60; print messages; expect files <out> 0; focus CLIP_0001; export window; export set dest=<good>; export run; await export 120; expect files <good> 1; quit
```

Showed `exported 0 … failed 1`, "DAMAGED_0001.MOV: Cannot Decode", no file (a `.partial` had appeared, so the writer had
started), then "Exported 1 video." for the next clip.

**S5, a destination that fills up.** A 3 MB HFS+ disk image mounted at `<S>/fullmnt` with `-nobrowse`.

```
await grid; focus NOBF_0001; export window; export set dest=<S>/fullmnt reveal=off vformat=mov; export run; await export 60; print messages; expect files <S>/fullmnt 0; quit
```

Showed "NOBF_0001.MOV: Disk Full", `ls -A` empty, nothing holding the volume, and the image detached.

**S6, completed exports on `develop` (`06ace366`, from `git archive`) and on the branch**, each on a fresh library.

```
await grid; focus NOBF_0001; export window; export set dest=<out> reveal=off vformat=mov; export close; export run; await export 120; focus CLIP_0001; export window; export set vformat=mp4; export close; export run; await export 120; expect files <out> 2; quit
```

For both files the `framemd5` of the decoded picture and of the decoded sound matched between the builds (SSIM 1.0);
600 frames and 938 audio packets each. File sizes differ by 36 bytes (MOV) and 0 (MP4).

**S7, the bug on `develop`.** `develop` cannot compile the new test as it is, because the test replaces the readers'
cancel. In a `git archive` of `develop` outside the checkout, QA added the branch's `VideoExportTests.swift` and only
the names it needs: a `ReaderTeardown` struct whose `cancelReading` is called synchronously at the two places
`develop` calls `reader.cancelReading()`, in the same order. Then
`swift test --filter aStopEndsThoughTheReadersDoNot`:

```
Deadline: stopping an export whose readers don't stop did not finish within 240 s.
  DispatchQueue_15: com.apple.root.default-qos.cooperative
    Transcode.run(progress:)  VideoExporter.swift:314
      closure #1 in closure #1 in VideoExportTests.aStopEndsThoughTheReadersDoNot()
        _dispatch_semaphore_wait_slow
```

## For a person

Nothing is required: no part of this fix needs eyes.

For the sign-off, if the owner wants to press Stop by hand (this covers no M-number; there is no designer review). The
two-minute clip has sound and no B-frames, so it takes long enough to stop and keeps clear of the open hang:

```
cd /Users/randy/Projects/Gus
Scripts/build-app.sh
d=$(mktemp -d)
mkdir -p $d/masters $d/out
ffmpeg -v error -f lavfi -i testsrc2=size=1920x1080:rate=30:duration=120 -f lavfi -i sine=frequency=440:duration=120 -ac 2 -c:v libx264 -bf 0 -pix_fmt yuv420p -preset veryfast -c:a aac $d/masters/LONG_0001.MOV
swift run -c release photobench import --library-root $d/lib --source $d/masters --imageio
echo $d/out
build/Gus.app/Contents/MacOS/Gus --library-root $d/lib
```

Export the video to the folder it printed, choose File ▸ Stop part-way, and look for: the job ends at once, the folder
is empty, and a second export of the clip finishes and plays.

**Open with the owner (a decision, not a check):** keep the 5 s limit, which leaves a stuck reader behind (a thread,
memory and the source file held open until the app quits), or have no limit, so the stuck export never ends.

## Not filed

- No test pins the 5 s default of `ReaderTeardown.grace`: it is a choice the owner has still to confirm.
- `await loupe` never holds on a video's loupe (the debug script's condition); `wait` does the job.
- Proposed follow-up issues: none. The unstopped hang is already #376.

## Follow-up
