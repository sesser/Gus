Issue: #370 · Complexity: Hard

# Video audio: status

Owner: swift-macos-engineer. Branch `feature/video-audio` (off `develop`
`338968d`).
Spec: the PRD (issue #100 body; this slice's requirements R3 to R6, and what
R1, R13 and R14 mean for sound; criteria AC1, AC4, AC5 and the sound part of
AC3) and [`../video-editing-export/design.md`](../video-editing-export/design.md)
§2, §11, §13, §14 and §17. Slices 1 (`video-trim-export`, #368) and 2
(`video-looks`, #369) are merged.

**State: Done** (2026-12-09, after QA's findings). Every criterion this slice
owns is built and tested; the inspector's Audio section, the menu items, the
loupe's sound, the export's sound, the library's copies of added files, the
strings and `docs/USER_GUIDE.md` ("Video sound") are in. Every finding of the
design review (F1 to F7), the code review (C1 to C4), the security review
(S1, S2) and QA (Q1 to Q3) is fixed, and design ruling R10 is built: see
"Review findings" (C3 reopened S1 on the second pass). What only a person can
check is under "Manual checks".

## Answers to the PRD's open questions

**What "original sound" means for a clip with more than one audio track.**
Every *enabled* audio track of the clip, mixed together at the one Original
Sound level. That is what QuickTime Player and the loupe already play: a phone
clip's second track (spatial audio, a disabled alternate language, a commentary
track marked disabled) is left out when it is disabled and mixed in when it is
enabled. With Original Sound off none of them is exported. The export has one
sound track: the mix (stereo when the source's widest track is stereo, as in
slice 1; mono for a mono file replacing the sound). Exporting each source track
separately was not done: the PRD asks for one level, and a second track in the
export plays doubled in most players. Code: `VideoSound.insert`,
`AudioFileStore.enabledAudioTracks`.

**How the edit is stored.** As one more edit-stack operation, like the trim and
the look, with no migration: kind `videoAudio`, version 1, written only when the
sound is not the default (so a video with untouched sound stores exactly what
it did before). Parameters: `original` (bool), `originalVolume` (whole percent
0 to 100), and, with an added file, `file` (the library copy's name,
`<sha256>.<ext>`), `fileName` (the name the person chose, shown in the
inspector) and `fileVolume`. Anything else in it (an unknown parameter, a
level out of range, a `file` that is not a store name, a file without its
name) makes the stack unreadable rather than guessed at
(`VideoAudio.init(parameters:)`, `EditStack.decode`'s validation). Order in the
stack: trim, look operations, audio.

**An older build and a stack with audio.** Builds before this one refuse any
video operation they don't know (`VideoEdits` since slice 1): the video shows
"Can't Edit This Video", plays the whole original, its stack is never written
over, and its export fails with "unreadable edits" rather than drop the sound
choice. Tested on this build with a stand-in kind (`videoLater`, which replaced
the `videoAudio` stand-in the earlier slices' tests used) and with a
`videoAudio` operation of a later version
(`aSoundThisBuildCanNotReadIsRefusedNotDropped`).

## What is built

PhotoCore (no AppKit or SwiftUI):

- `Video/VideoAudio.swift`: the typed sound choice (Original Sound on or off
  and its level, an optional added file and its level), the four results (keep,
  remove, replace, mix), adding and replacing (the file at 100 %, Original
  Sound and its level left as they were: design review R10, which replaced
  §11's "original stays on, both 100%"), the stored operation and its strict
  reading.
- `Video/AudioFileStore.swift`: the library's copies of added files, in
  `<catalog folder>/Audio/<sha256>.<ext>`, beside `LUTs`, never near a master.
  `add` resolves links, refuses what is not a regular file or is over 2 GB
  (2 000 000 000 bytes, as Finder counts),
  copies in 1 MB chunks off the cooperative pool while hashing (cancellable),
  into a hidden temporary name inside the store, checks the copy (not the
  original, which could change in between) by opening it with AVFoundation and
  decoding its sound up to the video's length, and only then moves it to its
  content name. A file already there is reused, so the same file added twice is
  stored once. Nothing is left behind on any failure. Copies are never deleted
  (as look-up tables), since undo, history and duplicates refer to them.
  Refusal reasons: not a file, too large, couldn't be read (the system's
  reason), can't be read as audio, its sound is kept in other files (a
  reference movie), no sound, damaged (its sound stops early), couldn't be
  copied (the system's reason). Temporary copies an add left behind are
  removed by a later add once an hour old.
- `Video/VideoSound.swift`: the one place the sound is put together, for the
  loupe and for the export: the original's enabled tracks over the range, the
  added file's enabled tracks from the in point for at most the range's length,
  and an `AVAudioMix` with the two levels. `VideoSound.export` builds the
  export's sound at the source's own times; the loupe's composition puts the
  same tracks at zero.
- `VideoEdits` reads and writes the audio operation; `VideoEditState` holds the
  sound and whether the clip has any; `CatalogItem.videoEditParts` gains
  `.audio`; `VideoLoupeAsset.range` builds a composition when the sound is not
  the default, and `playsSameTracks` tells a level change (applied to the
  playing item in place) from a change of tracks (rebuilt).
- `VideoExporter` reads the sound through a second `AVAssetReader` over
  `VideoSound.export`'s composition with its mix, alongside the picture's
  reader; removed sound writes no sound track. The AAC is written at
  44.1 kHz when the first track is 44.1 kHz and at 48 kHz otherwise
  (`writtenRate`, QA Q1, code review C5). A missing library copy fails
  that video with `missingAudioFile` (`ExportJob.Reason.missingAudioFile`),
  never an export without its sound. `ExportJob.audioFiles` carries the store.

App:

- `Views/VideoAudioSection.swift`: the Audio section after Trim (§11):
  **Original Sound** check box with its **Volume** slider (dimmed when off) or
  "This video has no sound."; **Added Audio**: **Add Audio File…**, or the file's
  name (middle truncation, full name as tooltip), its **Volume** slider,
  **Replace…**, **Remove** and the caption. Sliders show a percent and take
  typed values (`SliderFormat.percent`), with the VoiceOver labels of §14.
- `Model/VideoEditor.swift`: the actions (each one undo step with §11's names, a
  slider one step per drag), the open panel as a sheet limited to audio types,
  and the refusal sheet ("“name” can't be added." and the reason).
- `Loupe/VideoLoupe.swift`: plays the sound as exported; a level change is
  applied to the playing item without a rebuild, a change of tracks rebuilds at
  the same moment; trim mode plays the original sound and not the added file
  (§11). The player's own volume is AVKit's and is never read or stored.
- Menus (`LibraryCommands`, `LibraryMenuContext`): Adjust ▸ Video ▸ Original
  Sound (checked), Add Audio File… / Replace Audio File…, Remove Audio File;
  loupe video only.
- Grid and VoiceOver: "Audio changed" / "…, audio changed" after the trim and
  look words (§17.11 left the wording for this slice; see Design questions).
- `ExportModel` passes the store to the job and words the missing-copy reason.
- `DebugVideoCommands`: `video audio [original on|off | volume original|added N
  [drag] | add <path> | remove]`, printing the state, the buttons, the menus,
  the player's tracks and levels, and the item's words.

Strings: 35 new entries in `Localizable.xcstrings` (31, then 4 for the
review fixes). "Volume" reuses the
existing key (the Info tab's disk volume has the same English word; see Not
filed).

## Acceptance criteria

| Criterion | How it is checked | Result |
|---|---|---|
| AC1 (R1): master unchanged, nothing beside it, after trim, audio, look, export | `VideoAudioExportTests.theMasterIsNeverWritten` (SHA-256, modification date, folder listing; the copy is in the store's folder); scripted launch: `Library/Audio/<sha>.wav` in the scratch library, the media folder unchanged | Pass |
| AC1 (R1): stored, survives relaunch, removable, undoable | `VideoAudioTests.aSoundRoundTripsThroughTheStoredStack`, `theEditorFollowsTheSound`; scripted launches 1 and 2 (undo, then a relaunch shows the same sound and History "Add Audio", "Added Volume", "Original Sound", "Undo Original Sound") | Pass |
| AC3, sound part: sound in step over a trim | slice 1's `VideoExportTests.soundStaysInStepWithThePicture`, now through the new sound path (every export reads sound through `VideoSound.export`); `theAddedFileStartsAtTheInPointAndStopsAtTheOutPoint` (a burst 0.5 s into the file is heard 0.5 s into a trimmed export, within 1/60 s) | Pass |
| AC4 (R3, R4): kept, removed, replaced, mixed at the chosen levels | `keptRemovedReplacedAndMixedSoundsAreAsChosen`: 1 kHz original and 3 kHz file measured apart (Goertzel); 50 % is 0.5 of full, mix 80/25 within 0.05; removed has no sound track; replaced has no original. Sound below 44.1 kHz (QA Q1): `soundBelow44kHzIsExported` (a 22.05 kHz file replacing at High and Medium, 16 kHz at High and Small, 16 kHz on a video without sound, a clip's own stereo sound at 16 and 22.05 kHz: each written at 48 kHz and heard), `theExportWritesSoundAt44To48kHz`; scripted launch 6 | Pass |
| AC4 (R5): short file then silence or original only; long file stops at the out point | `theAddedFileStartsAtTheInPointAndStopsAtTheOutPoint` (export); `theLoupePlaysTheSoundTheExportWrites` for the loupe (QA Q3: a 20 s file on the 6 s clip, replacing with and without a trim and mixed, lasts the range) | Pass |
| AC5 (R6): over 2 GB refused | `theLimitIsTwoGigabytes` (QA Q2: the constant is 2 000 000 000 and a default store refuses a 2 000 000 001-byte sparse file, copying nothing); QA run 5 for the wording | Pass |
| AC5 (R6): file moved or drive gone, playback and export unchanged | `theAddedFileCanGoAway` (original deleted: export level unchanged, the loupe's range still has the file's track) | Pass |
| R6: refused with the reason | `filesThatCanNotBeReadAreRefused` (text named .mp3, empty file, folder, missing path, video without sound, over the limit, AAC cut in half; nothing left in the store), `aFileThatCanNotBeOpenedGivesTheSystemsReason` (C2), `referenceMoviesAreRefused` (S1); scripted launch 1 (`fake.mp3`: "“fake.mp3” can't be added." / "‹app› can't read it as audio.") | Pass |
| R6: nothing left behind | `abandonedTemporaryCopiesAreRemoved` (S2) | Pass |
| R6: no sound from other files | `referenceMoviesAreRefused` (S1), `referenceMoviesBehindAnEditListAreRefused` (C3) | Pass |
| R6: one copy per content | `aFileIsCopiedOnceUnderItsContent` | Pass |
| R13: the loupe plays what export writes | `theLoupePlaysTheSoundTheExportWrites`: the loupe's composition and mix and the export's give the same samples (largest difference under 1e-4) for a mix over a trim and a replace without one | Pass |
| R14: an edited video can be recognized | `VideoAudioTests.theItemKnowsItsSound`; scripted launch: grid word "Audio changed", "Trimmed, audio changed", VoiceOver "…, audio changed" | Pass |
| R16: a batch keeps going | `theExportJobReadsTheLibrarysCopies` (copy gone: that video fails with `missingAudioFile`, three others written) | Pass |
| §11 controls, menus, trim mode | scripted launches 1 and 3 (below) | Pass |

## Build and test results

- Baseline (`338968d`): `swift build --build-tests` clean (two warnings of
  long standing, `SmartAlbumTests.swift:165`, `VirtualCopiesTests.swift:170`);
  `swift test` 2071 tests in 266 suites passed, 1 known issue (#346).
- First pass, both toolchains: 2089 tests in 268 suites passed, 1 known issue
  (#346).
- After the first review fixes: 2092 tests on both toolchains.
- Latest (after C3 and C4), Xcode 26 default toolchain: `swift build
  --build-tests` clean (the same two warnings only); `swift test`: **2093
  tests in 268 suites passed**, 126.8 s, 1 known issue (#346).
- CI toolchain: `DEVELOPER_DIR=/Applications/Xcode_26.3.app/Contents/Developer
  swift build --build-tests --scratch-path .build-xcode26.3`: clean.
  `DEVELOPER_DIR=/Applications/Xcode-26.3.0.app/Contents/Developer
  swift test --scratch-path .build-xcode26.3`: **2093 tests in 268 suites
  passed**, 131.1 s, 1 known issue (#346).
- `Scripts/build-app.sh`: built, 56 help topics (the new "Video sound" among
  them).
- After QA's findings (Q1 to Q3) and R10, Swift 6.4.2 (Xcode 26 default
  toolchain): `swift test`: **2096 tests in 268 suites passed**, 129.8 s, 1
  known issue (#346).
- CI toolchain, from a fresh scratch path:
  `DEVELOPER_DIR=/Applications/Xcode-26.3.0.app/Contents/Developer swift build
  --build-tests --scratch-path <fresh>`: clean, the two warnings of long
  standing only (the fixture warning `SyntheticAudio.swift:99`, a needless
  `try` from the C3 fixture, is fixed). `DEVELOPER_DIR=/Applications/Xcode-26.3.0.app/Contents/Developer
  swift test --scratch-path .build-xcode26.3`: **2096 tests in 268 suites
  passed**, 126.2 s, 1 known issue (#346).
- `Scripts/build-app.sh`: built (56 topics).
- After C5: default toolchain `swift test` **2096 tests in 268 suites
  passed**, 124.5 s, 1 known issue (#346); CI toolchain
  (`DEVELOPER_DIR=/Applications/Xcode-26.3.0.app/Contents/Developer`)
  `swift build --build-tests --scratch-path .build-xcode26.3` clean, `swift
  test --scratch-path .build-xcode26.3` **2096 tests in 268 suites passed**,
  123.5 s, 1 known issue (#346).

**Determinism.** `VideoAudioExportTests` (`.videoWork`, 10-minute limit) and
`VideoAudioTests`: every test writes its own synthetic sources into its own
temporary folder, shares no state, waits on nothing by time (reads that can
hang go through `Deadline`), and measures decoded samples with tolerances
derived from the levels (a linear gain within 5 %, measured within 1 %). Runs:
10 of 10 clean in a row (18 tests each), 20 more by the code reviewer, 10 of
10 again after the review fixes (21 tests each), 10 more after C3 (22 tests
each), 10 of 10 after QA's findings (25 tests each, 2.9 s), and four times with a one-thread
cooperative pool (twice after QA's findings) (`LIBDISPATCH_COOPERATIVE_POOL_STRICT=1`, with
`VideoExportJobTests`), which would deadlock any blocking on the pool. That
rules out a flake rate of about 1 in 10 at roughly 95 %; the claim rests on
the structural argument.

## Scripted UI checks

Copy of the bundle as `me.sesser.gus.debugtest370`, scratch library and media
under the scratchpad (a `photobench` video without sound, a JPEG, and an
ffmpeg-made 6 s clip with a 440 Hz tone; audio files: a 3 s WAV, a 20 s M4A, a
text file named `.mp3`), every launch with `--library-root`, none activated.

1. Add `fake.mp3`: refused with the reason, nothing changed. Add the WAV: mix,
   100/100, Replace…/Remove/menu "Replace Audio File…", player composition with
   two tracks at 100 %; a drag to 40 % changes the player's level without
   saving, the release saves "Added Volume"; Original Sound off: replace, one
   track; undo: mix again. Grid: "Audio changed".
2. Relaunch: the same sound, and History lists the four steps.
3. Trim 1 to 4.5 s: the composition is 3.53 s; Trim…: the player plays the
   whole clip with its own sound only (one track, no mix); Cancel: back to the
   two tracks. Export (MOV): `ffprobe` gives video and stereo sound both
   3.533 s. Original off then Remove: no tracks, menu back to "Add Audio File…".
4. The `photobench` video without sound: `hasSound false`, the section's
   no-sound line instead of the check box, Adjust ▸ Video ▸ Original Sound
   dimmed, Add Audio File… still available.

5. Review fixes (new debug commands `video keyboard` and `video audio addlater`):
   - F1: the WAV's copy deleted from `Library/Audio`, relaunch: `missing true`,
     the player has the original track only; adding the same WAV again:
     `missing false`, the player has both tracks again.
   - F5: the video without sound: menu `checked false`.
   - F6, F7: a 1.96 GB WAV started on `SND_00001`, then `MVI_00202` focused:
     the first video's controls dimmed while it ran (`adding true`), the
     second's not (`adding false`); when it finished, Activity had one warning,
     [Add Audio] "“huge.wav” wasn't added to “SND_00001” because you left the
     video before the file was ready. Add it again.", and `SND_00001` was
     unchanged.
   - F2: trim mode, `editvalue Volume`, Return: the first responder is AVKit's
     `AVDesktopButton` inside the player view; Escape then ends trim mode.
     Without the fix (a throwaway build) the same script left
     `VideoLoupeHostView` with the keyboard, which reproduces the finding.
     Return and Space in trim mode after that were not driven by script.

6. QA's findings and R10 (a copy as `me.sesser.gus.debugtest370r10`, its
   own scratch library with copies of QA's `Tone_02` and `MVI_00004`):
   - R10: Tone_02, Original Volume 30, Original Sound off, then Add Audio
     File… `Voiceover.aiff`: `original false 30%`, `result replace`, the
     player has the file's track only, undo "Add Audio". After Remove,
     Original Sound on at 100 and Add `Voice16k.wav`: `result mix`, both
     tracks at 100 %.
   - Q1: that replace (22.05 kHz mono, High) exported: `ffprobe` gives AAC
     mono 48 kHz, 3.27 s, beside 8 s of picture. `MVI_00004` (no sound) with
     the 22.05 kHz file, and again with the 16 kHz one: exported, 48 kHz.
     Before the fix these were "Cannot Encode Media" (QA runs 2, 3, 11).
   - (A first try used `focus Tone_02`, which matched nothing, so the script
     ran on `MVI_00004`; `focus 1` was used after.)

The window snapshot does not draw the inspector, so the section's look is not
checked by script (see Manual checks). A first try of `addlater` crashed the
scripted app: the add finished on the same video and saved outside an undo
group while the script runs with `groupsByEvent` off, and `registerUndo`
raised inside the task. The command now groups by event while it runs; the
app itself groups by event always.

## Manual checks (for a person)

- The Audio section's layout in light and dark: the check box, the dimmed
  slider when Original Sound is off, the file name's middle truncation and
  tooltip, the caption, the no-sound line.
- Listening: the loupe plays the mix at the levels shown; a slider drag is
  heard while dragging; trim mode plays only the original sound.
- The open panel as a sheet lists audio files only; the refusal sheet's text.
- R10: uncheck Original Sound, then Add Audio File…: only the file is heard,
  and the check box stays unchecked.
- QA's P7 with a 22.05 or 16 kHz voiceover replacing the sound: the export is
  written and sounds as in the loupe.
- An iPhone clip with sound: Original Sound at 50 % sounds half as loud in the
  loupe and the export.
- The design review's M1 to M6 (`review.md`), in particular M3 (after a typed
  volume in trim mode, Space plays, Escape cancels, Return trims), M5 (the
  missing-copy line and Replace… putting the copy back) and M6 (Full Keyboard
  Access).

## Decisions taken (within the spec; listed for review)

- Original sound = every enabled audio track at one level (above).
- A file that is shorter than the trim, with Original Sound off: the export's
  sound track ends with the file (R5: "the rest has no added sound"); the
  picture goes on and players play silence. Padding the composition track
  with an empty edit to the out point was tried: the exported sound track
  still ended with the file, so it was taken out again.
- Validation decodes only the first part of a file, as long as the video (the
  rest is never heard), so a long file whose end is damaged can be added to a
  short video. A WAV cut short reads as a shorter, sound file (AVFoundation
  takes its length from the data) and is added.
- A missing library copy: the loupe plays without the file (and logs it); the
  export fails that video with the reason; the inspector names the file and
  says it is missing (review F1).
- Trim mode leaves the Audio section enabled (a level change is saved and heard
  after Trim/Cancel; the added file is not heard in trim mode, per §11).
- The poster frame is regenerated after a sound change (the render hash covers
  every enabled operation, CLAUDE.md); the picture is the same.

## Review findings

Design review (`review.md`, rulings R1 to R8) and code review
(`code-review.md`):

| # | Finding | Fix | Check |
|---|---|---|---|
| F1 (R6) | A missing library copy was silent in the inspector | `VideoEditor.missingAudioCopy` (looked up when the stack is read or changes, and after an add), the orange triangle and "This file is missing from the library. Replace or remove it to export the video." under the name; adding the same file again clears it and the loupe rebuilds (`restoredAudioCopies`), though the stored sound is unchanged; a sentence in the guide | Scripted launch 5 |
| F2 | A typed volume in trim mode gave the keyboard to the host, not AVKit | `VideoLoupeHostView.takeFocus` gives it to `playerView` while trimming | Scripted launch 5, reproduced without the fix; M3 for Return and Space |
| F3 | Both volume fields were "Volume value" to VoiceOver | `fieldAccessibilityLabel`: "Original sound volume value", "Added audio volume value" (the existing "%@ value" key) | By reading; M6 |
| F4 = C1 | The limit was 2 GiB, the text said 2.15 GB | `standardMaximumBytes = 2_000_000_000` | `filesThatCanNotBeReadAreRefused` (limit from the store) |
| F5 | Original Sound checked in the menu for a video without sound | `keepsOriginalSound` needs `hasSound` | Scripted launch 5 |
| F6 (R7) | An add dimmed every video's Audio controls | `addingAudio: Set<Int64>`; `isAddingAudio` is true only for the loupe's video | Scripted launch 5 |
| F7 (R8) | An add left behind said nothing | Activity warning with "Add Audio" or "Replace Audio": "“file” wasn't added to “video” because you left the video before the file was ready. Add it again." (names taken when the add began) | Scripted launch 5 |
| C2 | Open or read failures were worded "can't read it as audio" | New `AddFailure.readFailed(reason)`: "It couldn't be read." and the system's reason | `aFileThatCanNotBeOpenedGivesTheSystemsReason` (mode 000) |

Second pass of the code review (`code-review.md`, Follow-up):

| # | Finding | Fix | Check |
|---|---|---|---|
| C3 (reopens S1) | A reference movie whose edit list cuts out its own samples passed: the walk went in decode order and stopped at the heard length, while playback follows the track's segments, so it saw only the file's own (never played) chunks | `ChunkWalk` walks **every** chunk of every enabled audio track, with no time limit (the reviewer's simpler option, which no edit list can get around). It also stops if a step doesn't move the cursor forward. Cost measured with the real `add`, release build, `checkedSeconds` 10: an hour of WAV 0.27 s, M4A 0.02 s, MP3 2.35 s, ADTS AAC 2.52 s, copy included | `referenceMoviesBehindAnEditListAreRefused`: new fixture `SyntheticAudio.writeEditedReferenceMovie` (6 s of its own 1 kHz samples, then 4 s of another file's 3 kHz by reference, the first 6 s cut from the edit list). The test checks that it plays only the other file, then that `add` refuses it with `checkedSeconds` nil and 2. Before the fix it was accepted both times (the test failed) |
| C4 (nit) | The comment said MP3 and ADTS report no chunk storage | The comment now says what was seen. On macOS 27.2 most formats report their own file. One MP3 written by ffmpeg reported none in an early experiment. A chunk with no storage after one that had storage now refuses the file. A track whose first chunk reports none passes only when the file is not a QuickTime or MPEG-4 movie (`AVMovie` opens it with tracks), since those are the formats that can point at other files | Real formats accepted by `add` in the probe above (ffmpeg MP3, ADTS, WAV, M4A, FLAC). The unreported branch has no test: no fixture in the package makes a file that reports no storage |

QA (`qa.md`, Findings) and the design ruling on QA's question:

| # | Finding | Fix | Check |
|---|---|---|---|
| Q1 (should fix) | An export failed ("Cannot Encode Media") when its sound started from a track below 44.1 kHz: a 22.05 or 16 kHz file replacing the sound or on a video without sound, or a clip whose own sound is that rate (the code dates from slice 1, so `develop` has it for such clips) | Root cause: `audioFormat` wrote AAC at the first track's rate, and the quality's bit rate (256 kbps stereo or 128 kbps mono at High, 64 kbps mono at Small) is more than the encoder accepts at 16 or 22.05 kHz. `VideoExporter.writtenRate`: the first track's rate from 44.1 to 48 kHz, else 48 kHz; the reader's output resamples. Capping the bit rate instead was not taken: it needs the encoder's accepted range per rate and channel count, and would write low-band sound at a "High" setting | `soundBelow44kHzIsExported`: with the old rule (a throwaway edit) it failed with "Cannot Encode Media"; `theExportWritesSoundAt44To48kHz`; scripted launch 6 |
| Q2 | No test pinned the 2 GB value | | `theLimitIsTwoGigabytes` |
| Q3 | No test caught the loupe's composition running past the range with a long file | Three cases in `theLoupePlaysTheSoundTheExportWrites` with a 20 s file, and checks of the loupe's sound length and composition length | With `min(length, range.duration)` replaced by the file's length (a throwaway edit) the test fails on all three |
| C5 (code review, fourth pass) | Q1's rule passed any rate from 44.1 to 48 kHz through, but AAC has only 44.1 and 48 kHz there, and `AVAssetWriterInput` raises an uncatchable Objective-C exception for another (47.952 kHz crashed the app) | `writtenRate`: 44.1 kHz for 44.1 kHz, else 48 kHz | `theExportWritesSoundAt44To48kHz` now also checks 44 101, 46 000 and 47 952 Hz |
| R10 (design ruling on QA's question) | Add Audio File… turned Original Sound back on at 100 % | `VideoAudio.adding(_:)` sets the file at 100 % and leaves Original Sound and its level; `VideoEditor` keeps `replacing` for the undo name only; the guide's paragraph as the ruling words it | `theTwoControlsGiveKeepRemoveReplaceMix` (the default gives `mix` 100/100; off at 30 stays off at 30, `replace`; a replacement keeps 60); scripted launch 6 |

Security review (relayed by the main session, not in a file):

| # | Finding | Fix | Check |
|---|---|---|---|
| S1 (medium-low) | No reference restrictions: a reference movie named `.m4a` could pull samples from other local files into an export, and break R6 | **`AVURLAssetReferenceRestrictionsKey: forbidAll` alone does not stop it on macOS 27.2.** The fixture (`SyntheticAudio.writeReferenceMovie`: an `AVMutableMovie` whose track points at another file's samples, 1.3 kB on disk) is followed with and without `forbidAll` by `AVAssetReader`, directly and through a composition; with the other file moved away it plays nothing, so it really is a reference. So: both opening points use `AudioFileStore.assetOptions` (`forbidAll`, kept for systems that honor it), **and** `check` walks the copy's sample chunks (`AVSampleCursor.currentChunkStorageURL`, over the part that can be heard) and refuses any chunk stored outside the copy (`AddFailure.refersToOtherFiles`, "Its sound is kept in other files, so the library can't keep a copy of it."). How formats that report no chunk storage are handled is under C4 | `referenceMoviesAreRefused`: shows the fixture is followed and needs its other file, the store refuses it and keeps nothing, and the store's assets carry `forbidAll`. With the chunk check turned off (a throwaway edit) the add succeeded and the test failed, so the test catches the hole. The first version of the walk was bounded by time and missed an edit list: see C3 |
| S2 (low) | `.incoming-*` temporaries from a crash or force quit were never removed | `removeStaleIncoming` runs at the start of every add's copy and removes `.incoming-*` files last written over an hour ago (an add in progress writes its copy continuously) | `abandonedTemporaryCopiesAreRemoved` (an old one goes; a fresh one and an unrelated hidden file stay) |

Rulings R1 to R5 confirmed what was built (the grid words, the invented
wording, no reset arrow, the caption with a file only, controls enabled in
trim mode).

## README

Nothing: no change to requirements, build commands or the repository layout
(new files sit in existing folders; the library gains an `Audio` folder inside
its own catalog folder).

## Not filed

- QA Q1 also hit clips whose own sound is below 44.1 kHz with no audio edit
  (the rule dates from slice 1, so `develop` has it). Fixed here
  (`writtenRate`) and shipped with this branch, so no separate bug.

- The chunk walk grows with the file: a 2 GB MP3 (days of sound) would take
  about two to three minutes to check, with that video's Audio controls dimmed
  and no progress shown (review R7 ruled out an indicator for typical files).
  Real added files are minutes long.

- A master video that is itself a reference movie is played and exported as
  before (masters are the person's own files, and slices 1 and 2 open them
  without restrictions). Below the bar: only an added file is copied into the
  library on the strength of a check.
- The catalog key "Volume" is shared by the Audio section's slider and the Info
  tab's disk volume; a translator would need two keys. Below the filing bar
  while the app is English only.
- Library copies of added files are never deleted, like look-up tables; a
  "clean up unused files" command would cover both. No user has asked.
- Mixing both sounds at 100 % can clip in the export; the mix is a plain sum,
  as in QuickTime and most editors. The levels are the person's to lower.

## Design questions

None open. R1 to R6 ruled the first ones, R9 confirmed the two later refusal
reasons, and R10 ruled QA's question (built).

## Requirements issues

None open. The 2 GB limit is now in the PRD (R6, AC5).
