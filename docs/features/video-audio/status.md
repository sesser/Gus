Issue: #370 · Complexity: Hard

# Video audio: status

Owner: swift-macos-engineer. Branch `feature/video-audio` (off `develop`
`338968d`).
Spec: the PRD (issue #100 body; this slice's requirements R3 to R6, and what
R1, R13 and R14 mean for sound; criteria AC1, AC4, AC5 and the sound part of
AC3) and [`../video-editing-export/design.md`](../video-editing-export/design.md)
§2, §11, §13, §14 and §17. Slices 1 (`video-trim-export`, #368) and 2
(`video-looks`, #369) are merged.

**State: Done** (2026-12-09). Every criterion this slice owns is built and
tested; the inspector's Audio section, the menu items, the loupe's sound, the
export's sound, the library's copies of added files, the strings and
`docs/USER_GUIDE.md` ("Video sound") are in. What only a person can check is
under "Manual checks"; the questions for the designer and the product manager
are at the end.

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
  remove, replace, mix), adding and replacing per design §11 (a new file mixes
  at 100/100; a replacement keeps the Original Sound choice), the stored
  operation and its strict reading.
- `Video/AudioFileStore.swift`: the library's copies of added files, in
  `<catalog folder>/Audio/<sha256>.<ext>`, beside `LUTs`, never near a master.
  `add` resolves links, refuses what is not a regular file or is over 2 GB,
  copies in 1 MB chunks off the cooperative pool while hashing (cancellable),
  into a hidden temporary name inside the store, checks the copy (not the
  original, which could change in between) by opening it with AVFoundation and
  decoding its sound up to the video's length, and only then moves it to its
  content name. A file already there is reused, so the same file added twice is
  stored once. Nothing is left behind on any failure. Copies are never deleted
  (as look-up tables), since undo, history and duplicates refer to them.
  Refusal reasons: not a file, too large, can't be read as audio, no sound,
  damaged (its sound stops early), couldn't be copied (with the system's
  reason).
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
  reader; removed sound writes no sound track. A missing library copy fails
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

Strings: 31 new entries in `Localizable.xcstrings`. "Volume" reuses the
existing key (the Info tab's disk volume has the same English word; see Not
filed).

## Acceptance criteria

| Criterion | How it is checked | Result |
|---|---|---|
| AC1 (R1): master unchanged, nothing beside it, after trim, audio, look, export | `VideoAudioExportTests.theMasterIsNeverWritten` (SHA-256, modification date, folder listing; the copy is in the store's folder); scripted launch: `Library/Audio/<sha>.wav` in the scratch library, the media folder unchanged | Pass |
| AC1 (R1): stored, survives relaunch, removable, undoable | `VideoAudioTests.aSoundRoundTripsThroughTheStoredStack`, `theEditorFollowsTheSound`; scripted launches 1 and 2 (undo, then a relaunch shows the same sound and History "Add Audio", "Added Volume", "Original Sound", "Undo Original Sound") | Pass |
| AC3, sound part: sound in step over a trim | slice 1's `VideoExportTests.soundStaysInStepWithThePicture`, now through the new sound path (every export reads sound through `VideoSound.export`); `theAddedFileStartsAtTheInPointAndStopsAtTheOutPoint` (a burst 0.5 s into the file is heard 0.5 s into a trimmed export, within 1/60 s) | Pass |
| AC4 (R3, R4): kept, removed, replaced, mixed at the chosen levels | `keptRemovedReplacedAndMixedSoundsAreAsChosen`: 1 kHz original and 3 kHz file measured apart (Goertzel); 50 % is 0.5 of full, mix 80/25 within 0.05; removed has no sound track; replaced has no original | Pass |
| AC4 (R5): short file then silence or original only; long file stops at the out point | `theAddedFileStartsAtTheInPointAndStopsAtTheOutPoint` | Pass |
| AC5 (R6): file moved or drive gone, playback and export unchanged | `theAddedFileCanGoAway` (original deleted: export level unchanged, the loupe's range still has the file's track) | Pass |
| R6: refused with the reason | `filesThatCanNotBeReadAreRefused` (text named .mp3, empty file, folder, missing path, video without sound, over the limit, AAC cut in half; nothing left in the store); scripted launch 1 (`fake.mp3`: "“fake.mp3” can't be added." / "‹app› can't read it as audio.") | Pass |
| R6: one copy per content | `aFileIsCopiedOnceUnderItsContent` | Pass |
| R13: the loupe plays what export writes | `theLoupePlaysTheSoundTheExportWrites`: the loupe's composition and mix and the export's give the same samples (largest difference under 1e-4) for a mix over a trim and a replace without one | Pass |
| R14: an edited video can be recognized | `VideoAudioTests.theItemKnowsItsSound`; scripted launch: grid word "Audio changed", "Trimmed, audio changed", VoiceOver "…, audio changed" | Pass |
| R16: a batch keeps going | `theExportJobReadsTheLibrarysCopies` (copy gone: that video fails with `missingAudioFile`, three others written) | Pass |
| §11 controls, menus, trim mode | scripted launches 1 and 3 (below) | Pass |

## Build and test results

- Baseline (`338968d`): `swift build --build-tests` clean (two warnings of
  long standing, `SmartAlbumTests.swift:165`, `VirtualCopiesTests.swift:170`);
  `swift test` 2071 tests in 266 suites passed, 1 known issue (#346).
- Latest, Xcode 26 default toolchain: `swift build --build-tests` clean (the
  same two warnings only); `swift test`: **2089 tests in 268 suites passed**,
  124.9 s, 1 known issue (#346).
- CI toolchain: `DEVELOPER_DIR=/Applications/Xcode_26.3.app/Contents/Developer
  swift build --build-tests --scratch-path .build-xcode26.3`: clean (the same
  two warnings), 80 s. `DEVELOPER_DIR=/Applications/Xcode-26.3.0.app/Contents/Developer
  swift test --scratch-path .build-xcode26.3`: **2089 tests in 268 suites
  passed**, 127.7 s, 1 known issue (#346).
- `Scripts/build-app.sh`: built, 56 help topics (the new "Video sound" among
  them).

**Determinism.** `VideoAudioExportTests` (`.videoWork`, 10-minute limit) and
`VideoAudioTests`: every test writes its own synthetic sources into its own
temporary folder, shares no state, waits on nothing by time (reads that can
hang go through `Deadline`), and measures decoded samples with tolerances
derived from the levels (a linear gain within 5 %, measured within 1 %). Runs:
10 of 10 clean in a row (18 tests each), and once with a one-thread
cooperative pool (`LIBDISPATCH_COOPERATIVE_POOL_STRICT=1`, with
`VideoExportJobTests`), which would deadlock any blocking on the pool. That
bounds a flake rate above about 1 in 3 only; the claim rests on the structural
argument.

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

The window snapshot does not draw the inspector, so the section's look is not
checked by script (see Manual checks).

## Manual checks (for a person)

- The Audio section's layout in light and dark: the check box, the dimmed
  slider when Original Sound is off, the file name's middle truncation and
  tooltip, the caption, the no-sound line.
- Listening: the loupe plays the mix at the levels shown; a slider drag is
  heard while dragging; trim mode plays only the original sound.
- The open panel as a sheet lists audio files only; the refusal sheet's text.
- An iPhone clip with sound: Original Sound at 50 % sounds half as loud in the
  loupe and the export.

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
  export fails that video with the reason. The inspector still names the file.
- Trim mode leaves the Audio section enabled (a level change is saved and heard
  after Trim/Cancel; the added file is not heard in trim mode, per §11).
- The poster frame is regenerated after a sound change (the render hash covers
  every enabled operation, CLAUDE.md); the picture is the same.

## Review findings

None yet.

## README

Nothing: no change to requirements, build commands or the repository layout
(new files sit in existing folders; the library gains an `Audio` folder inside
its own catalog folder).

## Not filed

- The catalog key "Volume" is shared by the Audio section's slider and the Info
  tab's disk volume; a translator would need two keys. Below the filing bar
  while the app is English only.
- Library copies of added files are never deleted, like look-up tables; a
  "clean up unused files" command would cover both. No user has asked.
- Mixing both sounds at 100 % can clip in the export; the mix is a plain sum,
  as in QuickTime and most editors. The levels are the person's to lower.

## Design questions

See the report; recorded here once ruled.

1. Grid and VoiceOver words for a sound change ("Audio changed", after
   "Trimmed" and "look applied"): §17.11 left this to this slice.
2. Words not in §11: the refusal reasons, the help tags of the buttons and the
   check box, the open panel's prompt ("Add" / "Replace").
3. The Audio heading has no reset arrow (Trim and Look have one).
4. Whether the caption shows only with a file (as built) or always.
5. Whether the Audio controls are dimmed in trim mode (built: not dimmed).
6. A missing library copy: the inspector says nothing (built), or a line such
   as "The added file is missing from the library."

## Requirements issues

1. The 2 GB limit on an added file is not in the PRD; it bounds the library's
   growth from one add and the copy's time. The product manager may want a
   different limit or none.
