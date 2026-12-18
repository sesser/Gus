# Video export can crash or hang while the Mac is busy: QA

Owner: qa-tester. Date: 2026-12-17. Step 4 of `docs/WORKFLOW.md`.
Tested: `bug/video-export-crash-under-load` at `a36ad8eb` (source as of `543ad684`), against `develop` at
`d6be53c2`, on a Mac with an Apple M4 Pro (14 cores, 24 GB) running macOS 27.3 (26C62), with Xcode 27.3 (macOS 27.3 SDK;
bundles record `sdk 27.3`) and Xcode 26.3 (Swift 6.2.4) for the CI build.

## Verdict

**Not passed as a fix for #376. The fix itself is correct and stays.** The branch fixes the race it names: the new test
fails 5 of 5 runs on `develop` with the issue's stack and passes 20 of 20 on the branch, and nothing regressed. But
the bundled app still hangs in a video export with the issue's own stack (`export.video` pump inside
`-[AVAssetReaderOutput copyNextSampleBuffer]`, `FigSemaphoreWaitRelative`, 0% CPU) on exports that were never stopped,
on the branch (2 of 77) and on `develop` (1 of 219), and once on the branch after a Stop (1 of 290). The hang the person
sees is not gone, so #376 should not close on this merge (Q1).

## Acceptance criteria

The Bug section of `status.md`, line by line, and the issue (#376).

| AC | How | Evidence | Result |
|---|---|---|---|
| Steps 1–2: start a video export (SDR with sound) and stop it | Test, Script | `VideoExportTests/stoppingNeverLeavesAnExportWaiting`; scripts S2, S3 | Pass (the steps reproduce) |
| Actual, shown on `develop`: a stopped export never ends, pump in `copyNextSampleBuffer` | Test, Script | The new test on `develop` sources: 5 of 5 runs fail, "stopping stopped-0-2.mov at 0.017 did not finish within 60 s", stack below. App on `develop` (S2): stop 36 of 36 hung on `CLIP_0001`, same frames | Pass (bug shown on `develop`) |
| Expected, on the branch: the export stops within a moment and leaves no file, partial or whole (R24) | Test, Script | New test: 20 of 20 runs pass (800 Stops), including its check for hidden `.partial`/`.sb-` names. App (S2, S3): 289 of 290 Stops ended with no file and no hidden file left; **stop 134 of 140 on `CLIP_0001` hung** (sample below) and left `.CLIP_0001.mov.<uuid>.partial` plus a 3.6 MB `….partial.sb-…` | **Fail** (Q1) |
| Root cause: `cancelReading` racing `copyNextSampleBuffer` | Test, code read | Confirmed for the test path: the same test, same stop point, fails on `develop` and passes on the branch; `cancel()` now only sets the flag (`VideoExporter.swift:282-284`), readers cancelled at `:310-312` after both pumps return. **Not the only cause**: the app hangs with the same frames on exports that were never stopped (S4), where this code path is identical on both builds | Pass as a cause; **incomplete as the cause of #376** (Q1) |
| The test that fails without the fix | Test | Branch's `VideoExportTests.swift` copied onto a `git archive` of `d6be53c2` (only that file differs from `develop`; `--scratch-path` of its own): 5 of 5 fail (66 to 68 s each). On the branch: 20 of 20 pass (4.2 s idle; 12 to 24 s in the first three runs while another build ran) | Pass |
| `stoppingLeavesNothing` under a `Deadline` | Test | Part of `--filter "Video\|AudioFile"`: 5 of 5 runs pass (140 tests in 19 suites, 14.4 to 14.6 s) | Pass |
| Exports that are not stopped are unchanged | Script | S5: MOV and MP4, untrimmed (20 s) and trimmed (5.00 to 12.53 s), with sound, from both builds: the same duration, frame and audio-packet counts, codecs, brand and size to within 50 bytes; all decode without error | Pass |
| Exports that are not stopped complete | Script | S4: **hang on the branch, 2 of 77** (stopped by the stall watch at exports 48 and 24 of two loops); on `develop` 1 of 219. Not a regression: the same code runs on both builds | **Fail, pre-existing** (Q1) |
| Added audio file check (`AudioFileStore`): a normal add | Test, Script | `VideoAudioExportTests` (store adds pass inside the 5 filter runs); S6 on both builds: `music.m4a` added to a silent video, the export carries it (AAC, 44.1 kHz, 2 ch, 14.98 s); a JPEG is refused ("can't read it as audio") | Pass |
| Added audio file check: stopping it | — | No test cancels the check, and no app path cancels it (`VideoEditor.addAudioFile`'s task is never cancelled), so neither a script nor a test shows the new `ReaderBox` flag path working | Open (Q2) |
| Regression: scripted suite | Script | `Scripts/test-app.sh --bundle build/Gus.app`: 8 passed, 0 failed (37 s) | Pass |
| Regression: full `swift test` (each under `alarm 1500`, with a watch that would `sample` any test helper older than 400 s) | Test | 3 runs, none hung (140 to 143 s each). Runs 2 and 3: "2156 tests in 272 suites passed … with 1 known issue" and "85 tests in 14 suites passed". Run 1: one failure outside the diff, `HDRVideoTests.onlyHDRSourcesTakeTheCompositor`, "NSCocoaErrorDomain Code=512" from `SyntheticVideo.write` after 82.7 s (see Proposed follow-ups) | Pass (one known-class flake, not in the diff) |
| Regression: CI toolchain | Test | `DEVELOPER_DIR=/Applications/Xcode_26.3.app/Contents/Developer swift build --build-tests --scratch-path .build-xcode26.3` (symlink to `Xcode-26.3.0.app`): "Build complete! (12.15s)", exit 0 | Pass |

## Findings

**Q1 (High; blocks closing #376, not a regression).** The app still hangs in video export, with or without Stop, on
both builds.

- **Steps.** Make a 20 s 1280×720 30 fps H.264 (High, B-frames) clip with AAC stereo sound; the command is in S1.
  Import it into a scratch library and export it repeatedly from the bundled app (S4). Alternatively, stop exports of
  it (S2).
- **Expected.** Every export completes, or ends within a moment of Stop and leaves nothing.
- **Actual.**
  - Exports that were never stopped hung on both builds:
    - branch 2 of 77 (the 48th export of one loop, the 24th of another);
    - `develop` 1 of 219 (the 115th of a loop).
  - Stop hung once on the branch (stop 134 of 140 on this clip) and once on `develop` (stop 36).
  - Every hang has the same shape: the `export.video` thread is inside `-[AVAssetReaderOutput copyNextSampleBuffer]`
    (`VideoExporter.swift:339` on the branch, `:330` on `develop`), waiting in `FigSemaphoreWaitRelative` →
    `__psynch_cvwait`. There is no `export.audio` thread. CoreMedia's remaker, videomentor, readerOfflineMixer and
    writer threads are all waiting. The main thread is idle in its run loop. CPU is 0%, and the footprint is about
    150 MB.
  - The destination keeps `.<name>.<uuid>.partial` and a `….partial.sb-…` of 1.8 to 3.6 MB for as long as the app
    runs, and after it is killed.
- **What narrows it** (all exports never stopped, on the branch):
  - the same clip without B-frames, with sound: 200 of 200;
  - with B-frames, without sound: 200 of 200;
  - the B-frame clip with sound: 2 hangs in 77.

  So the hang seems to need B-frames and sound together. If each clip hung as often as the B-frame clip with sound
  (2 in 77, about 1 in 40), 200 clean runs would happen by chance 0.6% of the time. At the pooled rate of both builds
  (3 in 296, about 1 in 100), they would happen 13% of the time. The result is suggestive, not proof.
- **Stop alone.** Stops of the no-B-frame clip were clean on both builds:
  - `develop` 150 of 150;
  - branch 150 of 150 (MP4).

  In the app, the earliest a script can stop is about 200 ms in, since `export run nowait` waits 200 ms. That is later
  than the test's failing point (1.7%). So the app runs cannot tell the Stop race apart from this second hang. The two
  Stop hangs on the B-frame clip may be either one.
- **For the engineer and the main session.** `status.md` currently says only Stop hung in stress runs and that
  nothing shows an unstopped export can hang. In the app that is not so, and the record should say so. The fix in
  this branch is right and should stay, but it does not make the issue's symptom go away. The owner decides one of
  these:
  - (a) keep this branch to the Stop race. The pull request says "Part of #376" rather than "Closes #376", and the
    unstopped hang stays on #376 or a new issue (proposed below).
  - (b) the engineer continues on this branch to find and fix the unstopped hang.

  Either way, the issue's test-run hangs from 2026-12-15 and 2026-12-17 (full `swift test` runs) are not shown to be
  explained by this fix; see **What stays open**.
- Samples (scratch, may be cleared; the key frames are quoted above and below):
  - `/private/tmp/claude-501/s/284674967493/scratchpad/qa376/logs/full-b-loop.sample.txt` (branch, unstopped)
  - `/private/tmp/claude-501/s/284674967493/scratchpad/qa376/logs/full-b-loop2.sample.txt` (branch, unstopped)
  - `/private/tmp/claude-501/s/284674967493/scratchpad/qa376/logs/full-d-loop2.sample.txt` (`develop`, unstopped)
  - `/private/tmp/claude-501/s/284674967493/scratchpad/qa376/logs/stop-b-mov.sample.txt` (branch, Stop)
  - `/private/tmp/claude-501/s/284674967493/scratchpad/qa376/logs/stop-d-mov.sample.txt` (`develop`, Stop)

**Q2 (Low, missing test).** `AudioFileStore.ReaderBox`'s cancel path changed:
- the flag is now checked before `startReading` and in the read loop;
- the reader is cancelled by the reading thread.

No test cancels the check, and nothing in the app cancels it, so the changed lines run in no test or script.
`status.md` already lists this under "Not covered by a test". Expected: a test that starts `store.add` in a task,
cancels it while it reads (a file long enough to still be decoding), and expects `.cancelled`, no copy left in the
store, and an end within a deadline. It is small enough to fix on the branch.

## Scripts

All launches ran a copy of the bundle's executable directly (never `open`, never activated) with
`-ApplePersistenceIgnoreState YES --library-root <scratch library> --debug-script "…"`:
- `Branch.app` has identifier `me.sesser.gus.debugtest.qa376`, built from the branch;
- `Develop.app` has `me.sesser.gus.debugtest.qa376dev`, built from a `git archive` of `d6be53c2`.

Both were re-signed ad hoc. A runner (`run.zsh`) watched each launch's output. If there was no output for 45 s, it
ran `sample <pid> 10` before `kill -KILL <pid>`. A second watcher recorded every hidden name in the destination while
the launch ran.

**S1, library.**

```
ffmpeg -f lavfi -i testsrc2=size=1280x720:rate=30:duration=20 -f lavfi -i sine=frequency=440:sample_rate=48000:duration=20 -ac 2 -c:v libx264 -pix_fmt yuv420p -preset veryfast -c:a aac -b:a 128k masters/Sound/CLIP_0001.MOV
```

- Variants: `NOBF_0001.MOV` (`-bf 0`) and `NOSND_0001.MOV` (`-an`). `ffprobe` gives `has_b_frames=2` for
  `CLIP_0001` and `NOSND_0001`, and `0` for `NOBF_0001`.
- Audio file: `music.m4a`, a 15 s 660 Hz AAC.
- Plus `photobench generate --jpeg 2 --videos 1 --video-seconds 10`.
- Imported with `photobench import --imageio` into one library per build (6 items). About 22 MB of masters in all.

**S2, Stop loop** (generated; the wait cycles 0 to 0.95 s in 0.05 s steps).

```
await grid; focus CLIP_0001; export window; export set dest=<out> reveal=off vformat=mov; export close;
export run nowait; wait 0.05; stop; await export 300; expect files <out> 0;
export run nowait; wait 0.10; stop; await export 300; expect files <out> 0;
… (150 times) …
print files <out>; quit
```

| Build, clip | Stops | Ended, nothing left | Hung |
|---|---|---|---|
| Branch, `CLIP_0001`, MOV | 140 (two of 3, one of 134) | 139 | 1 (stop 134, wait 0.70 s) |
| `develop`, `CLIP_0001`, MOV | 36 | 35 | 1 (stop 36, wait 0.80 s) |
| `develop`, `NOBF_0001`, MOV | 150 | 150 | 0 |
| Branch, `NOBF_0001`, MP4 | 150 | 150 | 0 |

- The watcher saw one distinct `.partial` per Stop, so every Stop landed on a running writer.
- `expect files` ignores hidden names, so leftovers were checked with `ls -A` after each launch. There were none,
  except the two files of each hung export.

**S3, the hang stack in the app** (branch, Stop, `stop-b-mov.sample.txt`; the unstopped ones are the same):

```
Thread DispatchQueue: export.video (serial)
  -[AVAssetWriterInputMediaDataRequester requestMediaDataIfNecessary] (AVFCore)
    closure #1 in closure #1 in Transcode.pump(_:label:progress:) (in Gus)  VideoExporter.swift:339
      -[AVAssetReaderOutput copyNextSampleBuffer] (AVFCore)
        ??? (MediaToolbox)
          FigSemaphoreWaitRelative (CoreMedia)
            WaitOnCondition (CoreMedia)
              __psynch_cvwait
```

**S4, exports that are not stopped** (generated).

```
await grid; focus <clip>; export window; export set dest=<out> reveal=off vformat=mov; export close;
export run overwrite; await export 300; expect files <out> 1;
… (100, 150 or 200 times) …
quit
```

| Build, clip | Exports | Completed | Hung |
|---|---|---|---|
| Branch, `CLIP_0001` (B-frames, sound) | 48 + 24 | 70 | 2 (48th, 24th) |
| `develop`, `CLIP_0001` | 100 + 115 | 214 | 1 (115th) |
| Branch, `NOBF_0001` (sound, no B-frames) | 200 | 200 | 0 |
| Branch, `NOSND_0001` (B-frames, no sound; its added audio removed first with `video audio remove`) | 200 | 200 | 0 |

The completed counts above leave out the 5 exports from the probe and S5 on the branch, and the 4 from S5 on
`develop`, which also completed. Those give the 2 of 77 and 1 of 219 under Q1.

**S5, unstopped exports compared** (each build, on its own library).

```
await grid; focus CLIP_0001; export window; export set dest=<mov> reveal=off vformat=mov; export close; export run; await export 120; expect files <mov> 1; export window; export set dest=<mp4> reveal=off vformat=mp4; export close; export run; await export 120; expect files <mp4> 1; quit
```

Then trimmed:

```
await grid; focus CLIP_0001; loupe; wait 2; video seek 5; video in; video seek 12.5; video out; await writes; video print; grid; wait 1; …the same two exports…; quit
```

`video print`: "trim 76800…192512/15360 range 0:05.00–0:12.53".

| File | Branch bytes | `develop` bytes | Both (`ffprobe -count_frames`, `afinfo`, `ffmpeg -f null` decode) |
|---|---|---|---|
| MOV, 20 s | 11,410,196 | 11,410,148 | brand `qt`; H.264 High 1280×720, 600 frames; AAC 48 kHz 2 ch, 938 packets; 20.000 s; decodes clean |
| MP4, 20 s | 11,409,829 | 11,409,817 | brand `mp42`; otherwise as above |
| MOV, trimmed | 4,197,109 | 4,197,133 | `qt`; 226 frames; 354 audio packets; 7.533 s; decodes clean |
| MP4, trimmed | 4,196,814 | 4,196,826 | `mp42`; as above |

**S6, added audio file** (each build).

```
await grid; focus NOSND_0001; loupe; wait 2; video audio add <music.m4a>; await writes; video audio; video audio add <IMG_00001.JPG>; grid; wait 1; export window; export set dest=<out> reveal=off vformat=mov; export close; export run; await export 120; expect files <out> 1; quit
```

- The add was accepted: "added 'music.m4a' … result mix", and the file was copied into `Library/Audio/<sha256>.m4a`.
- The JPEG was refused: "“IMG_00001.JPG” can't be added. Gus can't read it as audio."
- Export: H.264 20 s plus AAC 44.1 kHz 2 ch 14.98 s, the same on both builds.

**Test runs.**

- The new test on `develop` sources: 5 of 5 failed.
  - Logs: `/private/tmp/claude-501/s/284674967493/scratchpad/qa376/develop-newtest-1.log` … `-5.log`.
  - Every run: "stopping stopped-0-2.mov at 0.017 did not finish within 60 s", with `Deadline`'s sample showing the
    S3 stack (`VideoExporter.swift:330`).
- On the branch: 20 of 20 passed. Logs: `/private/tmp/claude-501/s/284674967493/scratchpad/qa376/branch-newtest-1.log`
  … `-20.log`.

## For a person

**P1 (optional; covers no M-number: there is no design review).** Use one of your own phone or camera clips with
sound, so the hang's rate on real footage is known. Only you have those clips. Copy one to the name shown in the
second command, then run the commands below in order. Look for:
- **No hang:** "exit 0" and 50 "debug-script: ok files" lines.
- **A hang:** "exit 2" with "debug-script: FAILED … await export" after a 120 s wait. That is Q1's hang on real
  footage.

```
cd /Users/randy/Projects/Gus/.claude/worktrees/agent-a1ece0c661183030f && Scripts/build-app.sh && rm -rf ~/gus-qa376 && mkdir -p ~/gus-qa376/masters ~/gus-qa376/out && cp -R build/Gus.app ~/gus-qa376/Gus.app && plutil -replace CFBundleIdentifier -string me.sesser.gus.debugtest.qa376p ~/gus-qa376/Gus.app/Contents/Info.plist && codesign --force --deep --sign - ~/gus-qa376/Gus.app
```

```
cp "/path/to/a/clip/with/sound.MOV" ~/gus-qa376/masters/CLIP.MOV && cd /Users/randy/Projects/Gus/.claude/worktrees/agent-a1ece0c661183030f && swift run -c release photobench import --library-root ~/gus-qa376/library --source ~/gus-qa376/masters --imageio
```

```
s="await grid; focus CLIP; export window; export set dest=$HOME/gus-qa376/out reveal=off vformat=mov; export close;"; for i in {1..50}; do s+=" export run overwrite; await export 120; expect files $HOME/gus-qa376/out 1;"; done; ~/gus-qa376/Gus.app/Contents/MacOS/Gus -ApplePersistenceIgnoreState YES --library-root ~/gus-qa376/library --debug-script "$s quit"; echo "exit $?"
```

```
rm -rf ~/gus-qa376; defaults delete me.sesser.gus.debugtest.qa376p
```

## What stays open

- **The 2026-12-09 hang of an export that was never stopped** (`aTrimIsExactToTheFrame`'s `out.mp4`, test run).
  - QA reproduced a hang of never-stopped exports in the app, on both builds, with the same frames (Q1).
  - That test's clip also has sound.
  - So that hang is consistent with Q1's mechanism, not with the Stop race. QA did not reproduce it in the tests.
  - `stoppingNeverLeavesAnExportWaiting` does not cover it.
- **The 2026-12-17 sample with `copyNextSampleBuffer` under the main thread.** It was not reproduced. In all five app
  hangs and all five failing test runs on `develop`, the stuck read was on `export.video` and the main thread was idle
  in its run loop. QA has nothing that explains a read on the main thread.
- **The issue's full-run hangs** (2026-12-15 and 2026-12-17).
  - These remain inferred, not shown, to be the Stop race (`status.md` says the same).
  - The branch's full runs here, 3 of 3, did not hang, but neither did the engineer's 4 runs of `develop`. So full
    runs do not tell the two apart.
- **Crashes** (SIGSEGV/SIGTRAP inside `copyNextSampleBuffer`). None was seen in any QA run on either build.

## Not filed

- `expect files` and `print files` ignore hidden names, so a script cannot see `.partial` leftovers. QA checked them
  from the shell. This is by design for the photo export checks.
- `export run nowait` always sleeps 200 ms, so a script cannot stop an export as early as the test's failing point.
  This is noted only to explain why the app runs could not separate the two hang causes.
- `HDRVideoTests.onlyHDRSourcesTakeTheCompositor` failed once in 3 full runs with Cocoa error 512 from
  `SyntheticVideo.write` (test file untouched by the diff). See the proposed issue below; if the owner declines it,
  this line is its record.

## Proposed follow-ups

- **"Video export hangs in copyNextSampleBuffer on a clip with B-frames and sound, without Stop"**
  - Type `Bug`.
  - Body: Q1's steps, counts and stack, and the narrowing (200 of 200 without B-frames, 200 of 200 without sound).
  - Reason: an export that never ends is a bug a photographer would plausibly hit, about 1 export in 40 to 100 here.
    Only needed if the owner takes Q1 option (a).
- **"Video tests fail now and then with Cocoa error 512 from SyntheticVideo.write"**
  - Type `Bug`.
  - Body: `onlyHDRSourcesTakeTheCompositor` here (1 of 3 full runs, 82.7 s, Code=512), and `VideoFormatTests` "a
    portrait clip is read as shown" in #399's run 1. `SyntheticVideo.write` hides `writer.error` behind a nil pool.
  - Reason: a flaky test blocks development. The rate here, 1 in 3, is from too few runs to prove "more than 1 in
    10".

## Cleanup

Removed:
- the scratch libraries `lib-branch` and `lib-develop`;
- the masters, exports and audio file (under 200 MB in all);
- the bundle copies `Branch.app` and `Develop.app`;
- the `develop` export and its `build-develop` scratch path;
- the `defaults` domains `me.sesser.gus.debugtest.qa376` and `me.sesser.gus.debugtest.qa376dev`;
- their saved-state folders under `$TMPDIR`.

Kept: logs and samples under `/private/tmp/claude-501/s/284674967493/scratchpad/qa376/`.

Afterwards no Gus process was running. Nothing under `~/Library/Application Support/Gus/Library` or
`~/Library/Caches/Gus` was newer than the start of QA (13:45:08). `Scripts/test-app.sh` cleans up its own copy.

## Follow-up

(Reruns after fixes, and the owner's sign-off, go here.)

### Second pass

Date: 2026-12-17, by a new tester. Tested: `bug/video-export-crash-under-load` at `9b1515d8`, on the same Mac
(macOS 27.3, 26C62; Xcode 27.3, Swift 6.4.4; Xcode 26.3 for the CI build).

**What changed since the first pass (`a36ad8eb`).** `git diff --stat a36ad8eb..HEAD -- Sources Package.swift Scripts`
is empty. The diff is a new test, `VideoAudioExportTests/anAddStoppedDuringItsCheckKeepsNothing` (+58 lines), and
`status.md`, `code-review.md` and this file. Since no source changed, the bundle was not rebuilt or relaunched, and
the app runs S2 to S6 still stand as they were.

**Q2: Fixed, with the limits `status.md` states.**
- The test exists (`Tests/PhotoCoreTests/VideoAudioExportTests.swift:637-692`). It does what `status.md` says:
  - it adds a 7,200 s 8 kHz WAV;
  - it waits until the store's `.incoming-` copy has the source's size, or returns at once if the add already ended
    (C6);
  - it stops the add 500 ms later, under `Deadline.run` (240 s default);
  - it expects `.cancelled` and an empty store folder.
- Branch: 10 of 10 runs passed (0.968 to 1.020 s each). Logs:
  `/private/tmp/claude-501/s/284674967493/scratchpad/qa376-p2/q2-1.log` … `q2-10.log`.
- What it does not pin, checked: it also passes on `develop`'s sources. A `git archive` of `d6be53c2` was given the
  branch's test file, so only `AudioFileStore.ReaderBox` differs (+12 −5), and it passed 5 of 5 (0.968 to 0.987 s).
  Logs: `/private/tmp/claude-501/s/284674967493/scratchpad/qa376-p2/develop-q2-1.log` … `-5.log`. That matches
  `status.md`: "It is not shown to fail without the fix; it was asked for coverage of the changed lines". It also
  matches the test's comment, which says a loop that ignores the stop would still pass. Q2 asked for coverage, not a
  failing test, so the coverage is there. The test is a check that a stopped add keeps nothing. It is not a
  regression guard for the race.

**Q1: Recorded, not fixed (open; the owner rules where it is fixed).** It was not re-tested in the app, as instructed:
nothing in the bundle changed. `status.md` at `9b1515d8` agrees with this file's numbers:
- unstopped exports: branch 2 of 77, `develop` 1 of 219;
- Stops on `CLIP_0001`: 1 of 140 on the branch (stop 134), 1 of 36 on `develop`;
- Stops on the no-B-frame clip: 150 of 150 on the branch;
- clips with one of the two traits removed: 200 of 200 without B-frames and 200 of 200 without sound;
- by-chance odds: 0.6% and 13%;
- stack: `VideoExporter.swift:339` on the branch and `:330` on `develop`, `FigSemaphoreWaitRelative`, 0% CPU, about
  150 MB, with the `.partial` and `.sb-` files left behind;
- sample paths: the same.

Nowhere does it claim that the branch closes #376. Its opening says "#376 has two causes, and this branch fixes one …
until then this branch does not close #376". Nor does it say that only stopped exports hang:
- "Cause 2: exports that were never stopped (open, QA Q1)";
- the stress-run reading: "That does not mean unstopped exports cannot hang";
- the full-run hangs: "Cause 2 … may account for some of them";
- the hang on the HDR branch, now said to fit cause 2.

The status line reads "Done … for the Stop race". C9 and C10 are fixed in the current text (`status.md:252-255`,
`:336-337`).

One omission, not a defect: `status.md` cites the branch's 150 clean Stops of the no-B-frame clip but not
`develop`'s 150 of 150 (MOV). Nothing it says is wrong.

**Regression runs** (each under `perl -e 'alarm 1500; exec @ARGV' swift test …`, with a watch that would `sample`
the test helpers after 300 s (filtered) or 400 s (full) without output; it never fired, so there are no samples):

| Run | Result |
|---|---|
| `swift build --build-tests` | "Build complete!" |
| `--filter "Video\|AudioFile"`, 3 runs | 3 of 3 exit 0: "141 tests in 19 suites passed" (16.04 to 16.07 s) and "1 test in 1 suite passed" |
| Full `swift test`, 2 runs | 2 of 2 exit 0 (140 and 141 s): "2157 tests in 272 suites passed after 125.5 seconds with 1 known issue" and "85 tests in 14 suites passed" (9.0 to 9.2 s) |
| CI toolchain: `DEVELOPER_DIR=/Applications/Xcode_26.3.app/Contents/Developer swift build --build-tests --scratch-path .build-xcode26.3` | "Build complete! (16.47s)", exit 0, no warnings |

- The known issue is `RAWDecodeTests` "A small negative Exposure or Highlights does not brighten a raw (#346)",
  marked `failsUntilFixed`. It is not in the diff.
- No failure outside the diff this time. `HDRVideoTests.onlyHDRSourcesTakeTheCompositor`, which failed once in the
  first pass with Cocoa error 512, passed in all 5 runs that include it.
- Logs: `/private/tmp/claude-501/s/284674967493/scratchpad/qa376-p2/filter-1.log` … `-3.log`, `full-1.log`,
  `full-2.log`, `summary.txt`.

**Criteria, after this pass** (the 13 rows of the table above; only "Added audio file check: stopping it" changes,
from Open to Pass by test):

| | Count | Rows |
|---|---|---|
| Passed by test | 9 | steps 1–2, actual on `develop`, root cause (as a cause), the failing test, `stoppingLeavesNothing`, a normal audio add, the stopped audio add (Q2), full `swift test`, CI toolchain |
| Passed by script | 2 | unstopped exports unchanged (S5), `Scripts/test-app.sh` |
| Open for a person | 0 | P1 is optional |
| Failed | 2 | Stop always ends and leaves nothing in the app (1 hang in 140); unstopped exports complete (2 hangs in 77, pre-existing). Both are Q1 |

**Verdict, under each possible ruling by the owner.**
- **(a) Merged as "Part of #376", issue left open.** **Passes for its scope.** The scope is the Stop race (cause 1)
  and the `ReaderBox` cancel path. The fix is shown by a test that fails 5 of 5 on `develop` and passes 20 of 20 on
  the branch. The two failed rows are Q1, which is cause 2 and outside that scope. They stay open on #376 or on the
  follow-up issue proposed above. The pull request must say "Part of #376", not "Closes #376", and should name Q1. A
  person who stops an export of a clip like `CLIP_0001` may still, rarely, see it hang (1 in 140 here, cause not
  known). No finding is left for the engineer, so the next step is the owner's sign-off.
- **(b) Work continues on this branch.** **Not passed.** Q1 stays an open finding for the engineer. After a fix,
  QA's third pass reruns the app loops on the bundle, on the branch and on `develop`. That means S4, unstopped, with
  enough exports to tell about 1 in 40 from 0 (at least 200 on `CLIP_0001`), and S2, Stop, at least 150, plus the
  regression runs. The test for cause 2 must fail on `develop`.

**For a person.** P1 stays relevant and optional. It measures how often Q1 hangs on the owner's own clips with sound,
and its commands still work as written: the bundle built from `9b1515d8` matches `a36ad8eb` in every source. It covers
no M-number. It is most useful under (b), or to decide the priority of the follow-up under (a).

**Not filed (this pass).** None new.

**Cleanup.** This pass started no app and opened no library. It removed the scratch `develop` tree
(`qa376-p2/develop-src` and its `.build`). It started no test helper that is still running. Kept: the logs and
`run.zsh` under `/private/tmp/claude-501/s/284674967493/scratchpad/qa376-p2/`.

### Owner sign-off (2026-12-18)

The owner ruled on Q1 on 2026-12-17: this branch merges as "Part of #376",
and #376 stays open for the second cause (exports that were never stopped
hang in `copyNextSampleBuffer`, on `develop` too), to be investigated on a
new branch. On 2026-12-18 the owner signed off the Stop-race fix on those
terms.

- Checks for a person: none required. P1 (50 exports of one of the owner's
  own clips with sound) is optional and was not run; it is listed on #82.
- Final checks at `77133037` (main session): full `swift test` passed (2157
  tests in 272 suites with 1 known issue, #346; 85 tests in 14 suites);
  `Scripts/build-app.sh all` exit 0. `develop` had not moved.
- Not filed: the occasional Cocoa error 512 from `SyntheticVideo.write`
  (seen once in QA's first pass, once during #399).
