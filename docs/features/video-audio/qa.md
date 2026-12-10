# Video audio: QA

Owner: qa-tester. Date: 2026-12-09. Step 4 of `docs/WORKFLOW.md`.
Tested: `feature/video-audio` at `c46f600` (last source change `91d3557`; the
commit after it touches only `docs/`), on an M4 Pro Mac, macOS 27.2.1, SDK
27.2, Swift 6.4.2.
Issue #370 (Complexity: Hard). Requirements: PRD #100, R3 to R6, and R1, R13
and R14 for sound; criteria AC1, AC4, AC5 (with the 2 GB limit) and the sound
part of AC3. Design: `../video-editing-export/design.md` §11 and §14, and the
rulings and manual checks in `review.md`.

## Verdict

Does not pass yet, because of one finding. Every criterion holds by test and by
a scripted run of the bundled app for 44.1 and 48 kHz sound. **Q1:** an export
fails ("Cannot Encode Media") when the sound it writes starts from a file below
44.1 kHz. That happens when a 22.05 or 16 kHz voiceover replaces the original
sound, or is added to a video with no sound. Q2 and Q3 are missing tests (one
line each). What needs ears and eyes is P1 to P7.

## Builds and test runs

| Command | Result |
|---|---|
| `swift build --build-tests` | Build complete, exit 0 |
| `swift test` (full) | 2093 tests in 268 suites passed, 124.3 s, 1 known issue (`RAWDecodeTests`, #346, not this branch) |
| `Scripts/build-app.sh` | Built and signed; Help Book 56 topics ("Video sound" among them); `vtool -show-build`: minos 15.0, sdk 27.2 |
| `swift test --skip-build --filter VideoAudio` (22 tests, 2 suites), 10 times | 10 of 10 passed, 2.0 to 2.1 s each |
| `swift test --skip-build --filter Video` (113 tests, 17 suites), 3 times | 3 of 3 passed, 8.6 to 8.7 s each |
| CI toolchain (Xcode 26.3) | Not rerun: nothing under `Sources/`, `Tests/`, `Scripts/` or `Package.swift` changed after `91d3557`, which `status.md` records as built and tested with it |
| Signatures, `338968d..HEAD` | All 7 commits `G` |

**Mutations.** Each mutation went into a scratch copy of `HEAD` (`git archive`,
outside the checkout). I rebuilt it and ran `--filter VideoAudio`, then put the
file back. Baseline: 22 of 22 passed. Afterwards `diff -r` of `Sources/`
against the checkout was empty.

| Mutation (what it breaks) | Tests that failed |
|---|---|
| `VideoSound.mix` ignores the levels (every track at 100 %) | `keptRemovedReplacedAndMixedSoundsAreAsChosen` |
| `VideoSound.insert` keeps the original sound when it is off | `keptRemovedReplacedAndMixedSoundsAreAsChosen`, `theAddedFileStartsAtTheInPointAndStopsAtTheOutPoint` |
| The added file starts 0.5 s before the in point | `theAddedFileStartsAtTheInPointAndStopsAtTheOutPoint`, `theLoupePlaysTheSoundTheExportWrites`, `theAddedFileCanGoAway`, `theExportJobReadsTheLibrarysCopies` |
| A missing library copy exports without the file instead of failing | `aMissingCopyFailsTheVideo`, `theExportJobReadsTheLibrarysCopies` |
| A failed add leaves its temporary copy in the store | `aFileIsCopiedOnceUnderItsContent`, `filesThatCanNotBeReadAreRefused`, `referenceMoviesAreRefused`, `referenceMoviesBehindAnEditListAreRefused` |
| A stored `file` that is not a store name is read | `storedSoundsThatDoNotReadMakeTheStackUnreadable` |
| **The limit is 2 GiB (2 147 483 648) instead of 2 GB** | **none** (Q2) |
| **The added file is not cut at the range's length in `VideoSound.insert`** | **none** (Q3) |

## Acceptance criteria

| AC / requirement | How | Evidence | Result |
|---|---|---|---|
| AC1 (R1): after trim, audio, look and export the master's SHA-256 and modification time are unchanged, nothing beside it | Test, Script | `VideoAudioExportTests.theMasterIsNeverWritten`. Runs 1 to 11: the masters' SHA-256 and modification times before the later runs equal those after the last run. The first three video masters match the files they were copied from, so they are unchanged since import. Shoot-001's listing is unchanged. Every copy is in `lib/Library/Audio/<sha256>.<ext>` | Pass |
| R1: stored, survives relaunch, each part removable, Undo and Redo | Test, Script | `VideoAudioTests.aSoundRoundTripsThroughTheStoredStack`, `theEditorFollowsTheSound`, `aSoundThisBuildCanNotReadIsRefusedNotDropped`. Run 1: one undo step per action with §11's names ("Add Audio", "Added Volume", "Original Volume", "Original Sound"); a drag makes no step until its release; Undo of Original Sound gives the mix back, Redo offered. Run 2 (relaunch): the same sound, and History lists the five steps. Run 2: Remove, then Original Sound back on, gives the clip's own sound | Pass |
| AC3, sound part: sound in step over a trim | Test, Script | `VideoExportTests.soundStaysInStepWithThePicture` (now through `VideoSound.export`), `theAddedFileStartsAtTheInPointAndStopsAtTheOutPoint` (a burst 0.5 s into the file is heard 0.5 s into the trimmed export, within 1/60 s). Run 2: Counting_01 trimmed 2.00 to 7.03 s: picture and sound both 5.033 s in every export with sound | Pass |
| AC4 (R3, R4): kept, removed, replaced and mixed exports carry the expected sound at the chosen levels | Test, Script | `keptRemovedReplacedAndMixedSoundsAreAsChosen`. Run 4, Tone_02 (440 Hz) with Tone3k.wav (3 kHz), band levels measured with ffmpeg: Original at 50 % is −6.02 dB from 100 % (0.50); Added at 40 % is −7.96 dB from 100 % (0.40); the original at 0 % is −84 dB. The iPhone clip (IMG_0628, AAC stereo) at 50 % is −6.02 dB from its 100 % export. Run 2: removed gives no sound track; replaced gives the file only (mono) | **Fail (Q1)**: holds for 44.1 and 48 kHz sound; a file below 44.1 kHz that replaces the sound, or is added to a silent video, fails the export |
| AC4 (R5): a short file ends in silence or the original only; a long one stops at the out point | Test, Script | `theAddedFileStartsAtTheInPointAndStopsAtTheOutPoint`. Run 2: Voiceover (3.27 s) mixed into the 5.03 s trim: sound track 5.03 s. Run 3: Voiceover replacing (Small quality): sound track 3.27 s, picture 8.0 s. Run 5: Music.m4a (30 s) on the 6 s silent video: sound 6.0 s. The loupe's player: the file's track ends at 3.27 s, Tone3k's at the range's end | Pass (Q3 for the loupe's cut) |
| AC5 (R6): the added file moved or its drive gone: playback and export unchanged | Test, Script | `theAddedFileCanGoAway`. Run 5: Tone3k.wav moved out of its folder, relaunch: the player still has both tracks, and the 3 kHz level of the export is −18.075 dB before and after the move | Pass |
| AC5 (R6): a file over 2 GB is refused as too large; video and library unchanged | Script, Test (smaller limit only) | Run 5: a 2 000 000 001-byte file (`huge.wav`, sparse): "“huge.wav” can't be added." / "It is larger than 2 GB."; Tone_02's stored stack identical, no undo step, nothing new in `Library/Audio`. `filesThatCanNotBeReadAreRefused` checks the refusal with a 400 kB limit. No test pins the 2 GB value (Q2) | Pass (Q2) |
| R6: refused with the reason, nothing added | Test, Script | `filesThatCanNotBeReadAreRefused`, `aFileThatCanNotBeOpenedGivesTheSystemsReason`, `referenceMoviesAreRefused`, `referenceMoviesBehindAnEditListAreRefused`, `abandonedTemporaryCopiesAreRemoved`. Run 1: "Not really audio.mp3": "“Not really audio.mp3” can't be added." / "Gus can't read it as audio."; nothing changed, store empty. The sheet itself is P4 | Pass |
| R6: one copy per content | Test, Script | `aFileIsCopiedOnceUnderItsContent`. Run 6: the same file added again reuses its name | Pass |
| R6, design review F1: a missing library copy | Test, Script | `aMissingCopyFailsTheVideo`, `theExportJobReadsTheLibrarysCopies`. Run 6: copy deleted, relaunch: `missing true`, the player has the original track only; export: "1 video could not be written." with "Tone_02.mov: its added audio file is missing from the library.", nothing written; adding the same file again: `missing false`, both tracks, export written. The line on screen is P5 | Pass |
| R13: the loupe plays what export writes | Test, Script, Person | `theLoupePlaysTheSoundTheExportWrites` (samples within 1e-4). Every scripted change: the player's tracks and levels match the stored choice (for example `2:50% 3:40%`), and a drag changes the player's level before it is saved. Trim mode: the clip itself, one track, no added file (§11). Hearing it is P2 and P3 | Pass (scripted); P2, P3 open |
| R14: an edited video can be recognized | Test, Script | `VideoAudioTests.theItemKnowsItsSound`. Runs 1, 2, 4: grid words "Audio changed", "Trimmed, audio changed"; VoiceOver label "Counting_01, video, 0:05, Trimmed, audio changed", loupe value "…, Trimmed to 5 of 12 seconds, audio changed". A sound back at its default writes no operation (Tone_02 played the plain clip again) | Pass |
| R16: a batch goes on when a copy is missing | Test | `theExportJobReadsTheLibrarysCopies` | Pass |
| R12: a duplicate keeps the sound | Script | Run 10: "Counting_01 copy" has the same stack (trim and audio) and the words "Trimmed, audio changed" | Pass |
| §11: the controls, menus, a video with no sound | Script, Person | Runs 1, 5: the section's buttons (Original Sound check box, Add Audio File…, then Replace… and Remove with their help tags); the menu state (Original Sound checked, "Add Audio File…" becoming "Replace Audio File…", Remove Audio File); NoSound video: `hasSound false`, Original Sound dimmed and unchecked, Add Audio File… available. The look, the open panel and the menus with a key window are P1, P2, P4 | Pass (scripted); P1, P4 open |
| Design review F6, F7: an add left behind | Script | Run 9: a 1.9 GB WAV started on MVI_00003, then another video: only MVI_00003's controls dimmed (`adding true`), not Tone_02's; when the add finished elsewhere, Activity: [Replace Audio] "“huge-real.wav” wasn't added to “MVI_00003” because you left the video before the file was ready. Add it again."; MVI_00003's stack hash unchanged, no undo step | Pass |
| Design review F2: a typed volume in trim mode | Script, Person | Run 8: Trim…, `editvalue Volume`, typed 70, Return: the keyboard is AVKit's `AVDesktopButton` in the player, trim mode still on, level 70 % saved and heard after Cancel. Space, Escape and Return in trim mode need a key window: P3 | Pass (scripted); P3 open |
| §14: slider names, Full Keyboard Access | Reading, Person | The labels and field labels are in the catalog and code ("Original sound volume", "Added audio volume", and "… value"); VoiceOver itself is not asked of the owner (standing ruling). Full Keyboard Access is P6 | P6 open (optional) |

Counts: of the four criteria this slice owns, AC1, AC3's sound part and AC5
pass by test and by script. AC4 fails for files below 44.1 kHz (Q1). The
requirement rows pass by test, by script or both. Seven checks are left for a
person (P1 to P7, P6 optional).

## Findings

**Q1 (should fix). An export fails when its sound starts from a file below
44.1 kHz.**
Steps (runs 2, 3 and 11):
1. In the loupe, on a video with sound, choose **Add Audio File…** and pick a
   22.05 kHz mono voiceover (`say -o Voiceover.aiff "…"` writes one), then
   uncheck **Original Sound**.
2. **File ▸ Export…**, MOV or MP4, H.264, Original size, High.

Expected: the video is exported with the voiceover as its sound.
Actual: "1 video could not be written." and "Counting_01.mov: Cannot Encode
Media". Nothing is written.

The same failure, measured:

| Sound written | High | Medium | Small |
|---|---|---|---|
| 22.05 kHz mono, replacing | fails | fails | written |
| 22.05 kHz stereo, replacing | fails | | |
| 16 kHz mono, replacing | fails | | fails |
| 16 kHz mono added to a video without sound | fails | | |
| 44.1 or 48 kHz mono, replacing | written | | |
| 22.05 kHz mono mixed into a 48 kHz original | written | written | written |

Cause, by reading: `VideoExporter.audioFormat` takes the first sound track's
rate (anything from 8 kHz). With the original off, or on a video with no
sound, that first track is the added file. The writer then asks AAC for
`audioBitRate`: 256 kbps stereo or 128 kbps mono at High, 64 kbps mono at
Small. At 22.05 or 16 kHz that is more than the encoder accepts. A video whose
own sound is at 16 or 22.05 kHz fails the same way with no audio edit (run 7,
`Low16k_05`, `Low22k_06`). That code's logic is unchanged since `develop`
(`338968d`), so `develop` very likely has this for such videos. I did not run
it there.

This slice makes the failure easy to reach: voiceovers are often written at
22.05 or 16 kHz (speech synthesis, dictation), and replacing the sound with one
is a PRD scenario. A possible fix is in `audioFormat`: write 48 kHz when the
first track is below 44.1 kHz, since the reader's output resamples. Another is
to cap the bit rate at what the encoder accepts for the rate. Either is a few
lines. Add a test that replaces the sound with a 22.05 kHz mono file and
exports at High.

**Q2 (missing test, minor). No test pins the 2 GB limit (AC5).**
`filesThatCanNotBeReadAreRefused` checks the refusal with an injected 400 kB
limit. Changing `standardMaximumBytes` to 2 GiB, the value the design review's
F4 removed, fails no test. The scripted run shows the limit and the wording.
Add a check that `AudioFileStore.standardMaximumBytes == 2_000_000_000`, or that
an `AudioFileStore(locations:)` store refuses a 2 000 000 001-byte sparse file.
That is a one-line test or a short one.

**Q3 (missing test, minor). The cut of a long file at the out point is not
tested for the loupe (R5, R13).**
With `min(length, range.duration)` in `VideoSound.insert` replaced by the file's
whole length, every test passes. The export is also cut by its reader's time
range, so it stays right. By reading, the loupe's composition would then run as
long as the file: a 30 s song on a 6 s clip would play 24 s past the picture. A
case in `theLoupePlaysTheSoundTheExportWrites` with a file longer than the
range would catch this: the length check there compares the loupe's samples
with the export's.

## Design questions

1. **A new file turns Original Sound back on at 100 %.** §11 says a newly added
   file mixes ("original stays on, both 100%"). As built, and tested
   (`theTwoControlsGiveKeepRemoveReplaceMix`), adding a file to a video whose
   Original Sound is off or lowered turns it on at 100 %. Run 3: Tone_02 with
   Original Sound off, then Add Audio File…, gave `original true 100%`. Take
   the PRD's "replace wind noise with music": someone who unchecks Original
   Sound first and then adds the music hears the wind again until they uncheck
   it a second time. **Replace…** keeps the choice. Should **Add Audio File…**
   keep it too, when the person has already changed the original sound?
   The guide's wording ("A new file plays with the original sound, both at
   100%") matches what is built.

## Scripts

Setup (scratch only; `Q=/private/tmp/claude-501/s/426908648982/scratchpad/qa370`,
`A=$Q/audio`):

```
swift run -c release photobench generate --output $Q/media --jpeg 2 --dng 0 --heic 0 --videos 2 --video-seconds 6
# Counting_01.mov: testsrc 1280x720 30 fps, 12 s, a voice saying "zero" … "eleven" on each second (say + ffmpeg), AAC stereo 48 kHz
# Tone_02.mov: testsrc2 1280x720, 8 s, 440 Hz sine, AAC stereo 48 kHz
# IMG_0628.mov: a copy of the owner's iPhone clip in ~/gus-looks-qa (H.264 1080p, AAC stereo, 21.9 s)
# audio: Tone3k.wav (3 kHz, 20 s, 48 kHz mono), Music.m4a (30 s), Voiceover.aiff (say, 22.05 kHz mono, 3.27 s),
#        Voice48k/44k/16k.wav and Voice22k-stereo.wav (the same voice resampled), Not really audio.mp3 (text)
photobench import --library-root $Q/lib --source $Q/media/Shoot-001
cp -R build/Gus.app $Q/app/Gus.app
plutil -replace CFBundleIdentifier -string me.sesser.gus.debugtest370qa $Q/app/Gus.app/Contents/Info.plist
codesign --force --deep --sign - $Q/app/Gus.app
```

Every launch: `timeout … $Q/app/Gus.app/Contents/MacOS/Gus --library-root
$Q/lib --debug-script "…"` from a shell, never activated (no `open`).
`E="vformat=mov vcodec=h264 vsize=original vquality=high names=original"`.
Levels: `ffmpeg -ss 0.5 -t 6 -i <file> -af
"aformat=channel_layouts=mono,bandpass=f=<Hz>:width_type=h:w=60,bandpass=…,astats"`,
RMS level; the iPhone clip broadband.

**Run 1, add, refuse, levels, undo** (Counting_01):
```
wait 3; sort fileName; focus Counting_01; loupe; wait 5; inspector on; adjust tab adjust; wait 2; video print;
video audio; buttons; video audio add $A/Not really audio.mp3; video audio; video audio add $A/Tone3k.wav;
video audio; print undo; video audio volume added 40 drag; video audio; print undo; video audio volume added 40;
video audio; print undo; video audio volume original 50; video audio; print undo; video audio original off;
video audio; print undo; undo; video audio; print undo; buttons; video items; quit
```
Refusal as quoted under R6, nothing changed. Tone3k: `result mix`, player
`[2:100% 3:100%]`, "Replace Audio File…", undo "Add Audio", grid "Audio
changed". Drag to 40: player `3:40%`, undo unchanged; release: "Added
Volume". Original 50: `2:50%`, "Original Volume". Off: `result replace`, one
track `[2:40%]`, menu unchecked, "Original Sound". Undo: mix again, redo
"Original Sound". Stored: `{"file":"da0f….wav","fileName":"Tone3k.wav","fileVolume":40,"original":true,"originalVolume":50}`.
(The first try, with `tab adjust`, an unknown command, before `focus`, printed
the photo's inspector: the video was not loaded yet. Not the app's fault.)

**Run 2, relaunch, trim, trim mode, exports** (Counting_01):
```
wait 3; sort fileName; focus Counting_01; loupe; wait 5; video audio; history open; history wait; history;
video seek 2; video in; video seek 7; video out; video print; video audio; video trim; video audio;
video press Cancel; video audio; export window; export set $E dest=$Q/out/c-mix; export run;
video audio original off; export window; export set $E dest=$Q/out/c-replace; export run;
video audio add $A/Voiceover.aiff; video audio; print undo; export window; export set $E dest=$Q/out/c-replace-short;
export run; video audio original on; export window; export set $E dest=$Q/out/c-mix-short; export run;
video audio original off; video audio remove; video audio; print undo; export window;
export set $E dest=$Q/out/c-removed; export run; video audio original on; video audio; video print; quit
```
After relaunch the same mix; History "Add Audio" … "Undo Original Sound".
Trim 2.00 to 7.03 s: player 5.03 s with both tracks; Trim…: `clip duration
12.00 tracks 1 mix []`; Cancel: both again. Exports (ffprobe): mix stereo
5.033 s; replace mono 5.033 s; mix with the short voiceover stereo 5.033 s;
removed: video only. **Replace with Voiceover.aiff: "Cannot Encode Media"
(Q1).** Remove: "Add Audio File…" again, undo "Remove Audio".

**Run 3, Q1 by rate and quality** (Tone_02):
```
wait 3; sort fileName; focus Tone_02; loupe; wait 5; video audio add $A/Voiceover.aiff; video audio original off;
video audio; export window; export set $E vquality=high dest=$Q/out/v-high; export run; [medium, small];
video audio add $A/Voice48k.wav; … v48-high; video audio add $A/Voice44k.wav; … v44-high;
video audio add $A/Voice22k-stereo.wav; … v22s-high; video audio add $A/Voice16k.wav; … v16-high; … v16-small;
… vformat=mp4 … v16-high-mp4; quit
```
Results in Q1's table. A first version without `original off` (each add
mixed) wrote all eight. It also showed the design question: an add after
Original Sound was off turned it on at 100 %.

**Run 4, levels** (Tone_02, then the iPhone clip):
```
wait 3; sort fileName; focus Tone_02; loupe; wait 5; video audio remove; video audio original on; video audio;
export window; export set $E dest=$Q/out/t-keep; export run; video audio add $A/Tone3k.wav;
video audio volume original 50; video audio volume added 40; video audio; export window;
export set $E dest=$Q/out/t-mix50-40; export run; video audio volume original 0; video audio volume added 100;
video audio; export window; export set $E dest=$Q/out/t-added100; export run; focus IMG_0628; wait 5; video audio;
export window; export set $E dest=$Q/out/i-keep; export run; video audio volume original 50; video audio;
export window; export set $E dest=$Q/out/i-50; export run; video items; quit
```

| Export | 440 Hz | 3 kHz |
|---|---|---|
| t-keep (original 100 %) | −21.10 dB | −108 dB |
| t-mix50-40 | −27.12 dB (−6.02: 0.50) | −26.03 dB |
| t-added100 (original 0 %, file 100 %) | −84 dB | −18.08 dB (mix50-40 is −7.96 from it: 0.40) |

iPhone clip: 100 % −33.88 dB, 50 % −39.90 dB (−6.02: 0.50).

**Run 5, the source moved, 2 GB, a silent video:** before it, `mv
$A/Tone3k.wav $Q/moved/`, `huge.wav` truncated to 2 000 000 001 bytes.
```
wait 3; sort fileName; focus Tone_02; loupe; wait 5; video audio; export window;
export set $E dest=$Q/out/t-added100-moved; export run; video audio add $Q/big/huge.wav; video audio; print undo;
focus MVI_00003; wait 5; video audio; video audio add $A/Music.m4a; video audio; export window;
export set $E dest=$Q/out/m-music; export run; quit
```
3 kHz −18.075 dB, as before the move. huge.wav refused as quoted under AC5,
stack byte-identical (`diff` of the stored JSON), no new store file. MVI_00003
(no sound): `hasSound false`, menu `original false checked false`; Music: one
track at 100 %; export sound 6.0 s, stereo 48 kHz.

**Run 6, missing copy:** before it, the store's `da0f….wav` moved out.
```
wait 3; sort fileName; focus Tone_02; loupe; wait 5; video audio; export window;
export set $E dest=$Q/out/t-missing; export run; print messages; video audio add $Q/moved/Tone3k.wav; video audio;
print undo; export window; export set $E dest=$Q/out/t-restored; export run; quit
```
As under R6, F1; `t-missing` stayed empty; the add put the copy back with no
undo step (the stored sound is the same).

**Run 7, a video whose own sound is 16 or 22.05 kHz, no edit:**
`Low16k_05.mov` and `Low22k_06.mov` (ffmpeg, AAC mono) imported into the same
library. `wait 3; project all; sort fileName; focus Low16k_05; … export run;
focus Low22k_06; … export run; quit`: both "Cannot Encode Media" (Q1).

**Run 8, F6 and F2:**
```
wait 3; sort fileName; focus MVI_00004; loupe; wait 5; video audio; video audio addlater $Q/big/long.wav; video audio;
focus Tone_02; wait 1; video audio; wait 15; print messages; focus MVI_00004; wait 4; video audio; focus Counting_01;
wait 5; video trim; video keyboard; editvalue Volume; text 70; key return; video keyboard; video audio;
video press Cancel; video audio; quit
```
`adding true` and the buttons dimmed while the 614 MB file was added; it
finished before the focus moved, so it was applied. Trim mode: keyboard
`AVDesktopPlayerViewContentView`, then `AVDesktopButton` after Return; 70 %
saved; after Cancel the player has `2:70%`.

**Run 9, F6 and F7** (a 1.88 GB WAV):
```
wait 3; sort fileName; focus MVI_00003; loupe; wait 5; video audio addlater $Q/big/huge-real.wav; focus Tone_02;
video audio; focus MVI_00003; video audio; focus Tone_02; wait 20; print messages; print undo; focus MVI_00003;
wait 4; video audio; quit
```
As under F6, F7. (`video audio` right after `focus` printed the previous
video's state once, before the new one loaded.)

**Run 10, duplicate:** `wait 3; sort fileName; focus Counting_01; duplicate;
print copies; video items; quit`. Result as under R12.

**Run 11, Q1 on a silent video:** MVI_00004 (no sound), `video audio add
$A/Voice16k.wav`, export as above: "Cannot Encode Media".

After every run: no instance of the test copy left running. Nothing under the
owner's `~/Library/Application Support/Gus/Library`, and not
`me.sesser.gus.plist`, is newer than the start of the session. The test
copy's preferences were deleted. The owner's sign-off copy
(`~/gus-looks-qa/Gus.app`, two instances on `~/gus-hdr373-qa/library`) was
running throughout and was not touched. The large WAVs and their store copies
were deleted from the scratch area afterwards.

## For a person

Everything here is in the bundled app on `~/gus-audio-qa`, a library I built
for this from synthetic clips and a copy of your iPhone clip:

- **Counting_01**: 12 s; the picture shows a running counter, and a voice says
  each second's number.
- **IMG_0628**: your iPhone clip, with sound.
- **NoSound_03** and **NoSound_04**: no sound.
- Two photos.
- Files to add, in `~/gus-audio-qa/audio`: **Music.m4a** (30 s of notes),
  **Voiceover.m4a** (3 s, a voice), a long-named copy of the music, and **Not
  really audio.mp3** (a text file).

Paste this block, then use the app (it starts with your typing going to it):

```sh
cd /private/tmp/claude-501/s/426908648982/scratchpad/audio-wt
Scripts/build-app.sh
rm -rf ~/gus-audio-qa/Gus.app
ditto build/Gus.app ~/gus-audio-qa/Gus.app
plutil -replace CFBundleIdentifier -string me.sesser.gus.qa370 ~/gus-audio-qa/Gus.app/Contents/Info.plist
codesign --force --deep --sign - ~/gus-audio-qa/Gus.app
open -n ~/gus-audio-qa/Gus.app --args --library-root ~/gus-audio-qa/library
```

Always open it with that last line: without `--library-root` it opens your
real library. After a rebuild (a fix), run the whole block again. To start
over with an untouched library, quit the app and run:

```sh
rm -rf ~/gus-audio-qa/library
cd /private/tmp/claude-501/s/426908648982/scratchpad/audio-wt
swift run -c release photobench import --library-root ~/gus-audio-qa/library --source ~/gus-audio-qa/media/Shoot-001
```

(If the scratchpad has been cleared since, the worktree is gone: check out
`feature/video-audio` anywhere and run the same lines from there.)

The checks, in order (open a video with a double-click, and use the Adjust
tab's **Audio** section under **Trim**):

- **P1 (M1, and M5's look).** Look at the Audio section, in light and dark
  and with the inspector at its narrowest. On Counting_01: the Original Sound
  check box and its Volume slider, dimmed when you uncheck it. Add the
  long-named music file: the name is shortened in the middle and shows in full
  when you hover; **Replace…**, **Remove** and the caption "Starts at the in
  point and stops at the out point." On NoSound_03: "This video has no sound."
- **P2 (M2).** On Counting_01, **Add Audio File…** ▸ Music.m4a and play: you
  hear the voice and the notes together. Drag the music's Volume down while
  it plays: it gets quieter as you drag. Lower the player's own volume
  control: the sliders don't move. On IMG_0628, set Original Sound's Volume
  to 50 %: it sounds about half as loud.
- **P3 (M3).** On Counting_01 with the music added, press **Trim…**: you hear
  only the voice, no music. Click into a Volume number, type 60 and press
  Return. Then Space plays and pauses, Escape cancels trim mode, and (after
  **Trim…** again and moving a handle) Return trims.
- **P4 (M4).** **Add Audio File…** opens as a sheet on the window, its button
  says **Add**, and only sound files can be picked (the videos and photos are
  dimmed). With a file added, **Replace…**'s button says **Replace**. Pick
  "Not really audio.mp3": a sheet says "“Not really audio.mp3” can't be
  added." and "Gus can't read it as audio.", and nothing changes. Adjust ▸
  Video shows Original Sound with a check mark, and **Add Audio File…** reads
  **Replace Audio File…** once a file is added.
- **P5 (M5).** Quit the app. Delete the newest file in
  `~/gus-audio-qa/library/Library/Audio` (the copy of the file you added
  last), then open the app again with the last line above. That video's
  Audio section shows an orange triangle and "This file is missing from the
  library. Replace or remove it to export the video." **Replace…** with the
  same file removes the line, and the file is heard again.
- **P6 (M6, optional).** With Full Keyboard Access on (System Settings ▸
  Keyboard), Tab reaches the check box, both sliders and their number fields,
  and the buttons.
- **P7 (the PRD's goal for sound).** Trim Counting_01 (for example from
  "two" to "seven"), keep the music mixed at a lower level, and **File ▸
  Export…** it to `~/gus-audio-qa/out`. Play the file in QuickTime Player:
  it sounds as it did in the app, and the music starts with the first word
  and stops at the end. Use Music.m4a or Voiceover.m4a, both 48 kHz: a
  22.05 kHz file fails the export (Q1).

Not on the list: VoiceOver reading the slider names (standing ruling); the
names were checked by reading.

## Not filed

- After an add left behind (F7), its library copy is kept with nothing
  naming it: in run 9, a 1.88 GB copy. That is by design, since copies are
  never deleted. `status.md`'s Not filed already covers a clean-up command.
- The debug script's `video audio` printed the previous video's state once,
  right after `focus`, before the new video loaded. This is a tooling quirk; a
  `wait` avoids it.
- `print undo` after the scripted add shows `''`: that is the script's own
  undo group, not the app's.

## Follow-up

(None yet.)

## Summary for the issue

Model: claude-opus-5-5 · tier: hard
QA does not pass yet. AC1, AC3's sound part and AC5 (2 GB refusal included) hold by test and by scripted runs of the bundle: master hashes, a relaunch, levels measured in exports (50 % = −6.02 dB, 40 % = −7.96 dB, iPhone clip at 50 % = −6.02 dB), trim mode, a moved source, a missing copy, an add left behind, and a duplicate. Full `swift test` passed 2093 tests (1 known issue, #346). The audio suites passed 10 of 10 times.
Q1 (should fix): an export fails with "Cannot Encode Media" when its sound starts from a file below 44.1 kHz, for example a 22.05 or 16 kHz voiceover replacing the sound or added to a silent video. AC4 holds for 44.1 and 48 kHz sound only.
Q2 and Q3 (missing tests): no test pins the 2 GB value; no test checks the loupe's cut of a long file at the out point. Six other mutations were each caught.
Design question: Add Audio File… turns Original Sound back on at 100 % even after the person turned it off.
Open for the owner: P1 to P7 (the section's look, listening, trim-mode keys, the open panel and refusal sheet, a missing copy, Full Keyboard Access (optional), an exported file in QuickTime Player), on `~/gus-audio-qa`.
Details: docs/features/video-audio/qa.md
