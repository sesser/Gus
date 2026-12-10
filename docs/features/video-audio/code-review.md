# Video audio: code review

Owner: code-reviewer. Date: 2026-12-09. Step 4 of `docs/WORKFLOW.md`.
Reviewed: `feature/video-audio`, 338968d..90197ea (4322ba0, 90197ea). Build
and tests: `swift build --build-tests` clean (only the two long-standing
`#require` warnings); full `swift test` 2089 tests in 268 suites passed, 1
known issue (#346); `--filter VideoAudio` (18 tests, 2 suites) 20 of 20 clean
in a row.

## Verdict

Ready for QA. The sound edit is stored, read strictly, put together in one
place for the loupe and the export, and tested against every criterion this
slice owns. The two findings are Nits in the refusal wording. The questions
about what an add in progress does are for the designer.

## Findings

| # | Severity | Where | Finding | Failure | Rule |
|---|---|---|---|---|---|
| C1 | Nit | `Sources/PhotoCore/Video/AudioFileStore.swift:23`, `Sources/PhotoApp/Model/VideoText.swift` (`reason(.tooLarge)`), `docs/USER_GUIDE.md` ("Video sound") | The limit is 2 GiB (2 147 483 648 bytes), but `ByteCountFormatter` `.file` style counts in decimal units. | A 2.1 GB file (2 100 000 000 bytes) is accepted, although the guide says files "larger than 2 GB" are refused. A refused file's alert says "It is larger than 2.15 GB." (checked: `ByteCountFormatter.string(fromByteCount: 2*1024*1024*1024, countStyle: .file)` gives "2.15 GB"). Use `2_000_000_000` or a `.memory` count style, so that the guide, the alert and the limit agree. | R6 (refused with the reason) |
| C2 | Nit | `Sources/PhotoCore/Video/AudioFileStore.swift:136-141, 159-165` | If the source can't be opened or read (permission denied, a drive ejected during the copy), the result is `.unreadable`. | A WAV with mode 000, or one on a card pulled out during the copy, is refused with "‹app› can't read it as audio." That is not the reason. `.copyFailed(error.localizedDescription)` (or a "can't be opened" case) would give the system's reason. | R6 (refused with the reason) |

## Questions

For the designer (relay through the main session):

1. **An add in progress has no visible state.** While a file is copied and
   checked, `VideoEditor.isAddingAudio` dims every Audio control with no
   progress indicator or message. A large WAV takes seconds to copy and
   decode-check. The flag belongs to the editor, not the video, so if the person
   moves to another video meanwhile, that video's Audio controls stay dimmed
   until the copy ends. Should the section show that an add is running
   (a spinner and the file's name), and should it be scoped to its video?
2. **Moving away during an add drops it silently**
   (`VideoEditor.addAudioFile`: `guard self.versionID == versionID … else
   { return nil }`). The copy is kept, but the video is unchanged and nothing
   says so, so a person who comes back finds no added audio. Is that the
   intent, or should the add still apply to the video it was started on (one
   undo step under that video), or say that it was not applied?

These overlap the engineer's Design questions 1 to 6 in `status.md` but are not
among them.

## Checked and fine

- **Stored format.** `videoAudio` v1 is written only when not the default, so
  an untouched video keeps its stack and reset gives the identity hash. It is
  read strictly in `VideoAudio.init(parameters:)` and checked in
  `EditStack.decode`: unknown parameters, fractional or out-of-range levels, a
  file without its name, or a non-store `file` make the stack unreadable. Two
  audio operations or a newer kind version are refused as a whole. No
  migration. The stand-in kind in older tests was renamed (`videoLater`), not
  loosened.
- **Edits are preserved.** No `VideoEdits` is built from parts anywhere in
  `Sources/`. Look replace and remove, trim saves, History revert and preset
  application all go through `VideoEdits.read` and keep the sound
  (`aLookKeepsTheSound`).
- **Rendering.** No existing stack renders differently, and the pipeline
  version and goldens are untouched (correctly). The sound op enters the render
  hash, so posters regenerate after a sound change. The engineer notes this,
  and it is harmless.
- **Store paths.** `AudioFileStore` paths stay inside
  `<catalog>/Audio` (`isValid`: 64 lowercase hex characters plus a short
  `[a-z0-9]` extension). Copies go to a temporary file in the store and are
  hashed while copied. The copy, not the source, is checked, then moved to its
  content name. An add of the same content that races another is handled.
  Nothing is written near a master (`theMasterIsNeverWritten`). Copies are
  never deleted, so undo, History and duplicates stay valid.
- **Concurrency.** Blocking copy and decode run on Dispatch threads, not the
  cooperative pool, and both poll cancellation. The written reasons for
  `ReaderBox`, `VideoSound.Export` and `Transcode` `@unchecked Sendable` hold.
  On the main actor, the loupe does only a `fileExists` and an `AVURLAsset`
  init. The package sets no `NonisolatedNonsendingByDefault`, so
  `AudioFileStore.add` runs off the main actor.
- **Export.**
  - A second `AVAssetReader` reads the sound composition at source times with
    `timeRange = range`, and is started, cancelled and failure-checked with the
    picture reader.
  - Removed sound writes no audio track.
  - A missing copy fails that video with `missingAudioFile` and the batch goes
    on (R16).
  - `audioFormat` takes the first track's rate and the widest channel count,
    clamped to stereo and 48 kHz.
  - Photo publish jobs set no `includesVideos`, so their `audioFiles` being nil
    has no effect. `photocli export` skips videos.
- **Loupe.**
  - `playsSameTracks` separates a level change (new `audioMix` on the same
    item) from a change of tracks (rebuild at the same time). The case where a
    drag happens while an item is being built is handled (`shownAudio` is
    applied when the item lands).
  - Trim mode plays the clip itself and skips level updates. Leaving trim mode
    rebuilds with the current sound.
  - `playsNow` waits for the stack of an item that has an audio edit.
- **Editor.** One undo step per action through `applyVideoStack`, with §11's
  names. A drag saves once on `.committed`, and a no-op save is skipped. The
  Audio section shows only in the `.ready` state, so "This video has no
  sound." never flashes while loading. Menus read `LibraryMenuState` through
  the focused value. The debug script's `video audio <action>` opens an undo
  group (`changesVideo`).
- **UI rules, strings and dependencies.** No SwiftUI `ScrollView`; the controls
  are `AppKitButton` and `AppKitCheckbox`. Every new string is in the catalog
  (`LocalizationTests` pass), and the alert reaches the product name only
  through `AppBranding.displayName`. No brand values in code and no new
  dependency (AVFoundation and CryptoKit only).
- **Tests and determinism.** Tests exist for AC1, AC4 (kept, removed,
  replaced and mixed at levels; short and long files), AC5, the sound part of
  AC3 (slice 1's sync test, now on the new path, plus the in-point burst),
  R6's refusals, R13 parity (loupe and export samples within 1e-4) and R14.
  Determinism has both kinds of evidence from `docs/WORKFLOW.md`:
  - A structural argument that holds: each test uses its own temporary folder
    and synthetic sources, shares no state, and `Deadline` is only a timeout,
    never a sleep.
  - Runs: the engineer's 10 plus 20 here, all clean, 30 in all. That rules out
    a flake rate of about 1 in 10 at roughly 95%.

## Not filed

- `.incoming-<uuid>.<ext>` temporaries left by a crash during an add are never
  removed (up to 2 GB each). This takes a crash at that moment, so it is below
  the filing bar.
- A stored `videoAudio` operation that is disabled reads as the default, and
  the next save drops it. Trim and look do the same, and nothing in the app
  disables video operations.
- The `video audio print` debug command opens an empty undo group
  (`words.count > 2`). It does no harm.
- `SliderFormat.percent.value(from:)` doesn't strip U+202F, which some locales
  put before "%". The app is English only.

## Follow-up

Second pass, 2026-12-09: `fcad21b` (the fixes; `e6c4086` only commits the
review files). Build and tests: `swift build --build-tests` clean; full
`swift test` 2092 tests in 268 suites passed, 1 known issue (#346);
`--filter VideoAudio` (21 tests, 2 suites) 10 of 10 clean in a row. The S1
guard was probed with the real `AudioFileStore.add` from a throwaway package
outside the repository (`/private/tmp/claude-501/s/426908648982/scratchpad/probe`,
`swift run probe editlist`), on macOS 27.2.

**Verdict of this pass: not ready for QA.** C1, C2 and S2 are fixed. S1 is
reopened as C3: a reference movie with an edit list still gets in, and its
sound comes from the other file.

| # | Result | Commit | Note |
|---|---|---|---|
| C1 | Fixed | `fcad21b` | `standardMaximumBytes = 2_000_000_000`; `ByteCountFormatter` `.file` now gives "2 GB", so the guide, the alert and the limit agree. |
| C2 | Fixed | `fcad21b` | `AddFailure.readFailed(localizedDescription)` on open and read failures; "It couldn't be read." plus the system's reason; `aFileThatCanNotBeOpenedGivesTheSystemsReason` (mode 000, skipped when root). |
| S1 | **Reopened (C3)** | `fcad21b` | The plain reference movie (the engineer's fixture) is refused, but the guard checks the wrong part of the media. See C3. |
| S2 | Fixed | `fcad21b` | Checked that the sweep can delete nothing else. It reads only the store folder (`contentsOfDirectory` of `directory`, not recursive). It takes only names starting `.incoming-`, which a store name (64 hex digits) never does. It needs `isRegularFile`, which is false for a symlink (checked: a `.incoming-` link to a file and one to a folder, both two years old, read `regular false symlink true`, so they are skipped; `removeItem` would only unlink anyway). It also needs an mtime over an hour old. One edge case is harmless: an add stalled for over an hour (say, on a hung network read) can lose its temporary copy to another add. Its open handle keeps writing to the unlinked file, and the check then fails it as unreadable. Nothing wrong is kept. |

New findings:

| # | Severity | Where | Finding | Failure | Rule |
|---|---|---|---|---|---|
| C3 | Should fix (reopens S1) | `Sources/PhotoCore/Video/AudioFileStore.swift:366-380` (`ChunkWalk.run`), `:264-266` | The walk starts at the first sample in **media decode order** and stops when the decode time passes `seconds`. What is heard is the track's **presentation** range `[0, seconds]`, which a track's edit list can map to any media time. So the check reads chunks that are never played, and skips the ones that are. | Reproduced with the real `add`. `song.m4a` (82 kB) has one audio track. Its media is 6 s of a 1 kHz tone stored in the file itself (12 chunks), then 4 s that reference `Elsewhere/private.m4a` (a 3 kHz tone, 5 chunks, `copySampleData: false`). The first 6 s are removed from the edit list (`AVMutableMovieTrack.removeTimeRange`). Its one segment is media 6.0–10.1 s → presentation 0–4.1 s. `add(song, checkedSeconds: nil / 2 / 4)` is **accepted** each time: the walk sees only own chunks before it stops at decode time > `seconds`. The store copy, read the way `VideoSound.insert` reads it (`assetOptions` with `forbidAll`, enabled tracks over `[0, min(length, range)]`), plays the other file: 3 kHz level 0.246, 1 kHz 0.000. So the export and the loupe carry another local file's sound, and they lose it when that file moves (R6). The `.m4a` name passes the open panel's `.audio` filter. Fix: walk the media that is heard. For each track, map `[0, seconds]` through `track.segments` (each non-empty segment's `timeMapping.source`) and walk the chunks of those media ranges (a cursor at the segment's media start, `makeSampleCursor(presentationTimeStamp:)` or a decode-order step, until its media end). Simpler: walk every chunk of the track with no time limit. That is cheap: in the probe (debug build, extra per-chunk work) a 1 h file took 0.04 s as WAV (7 200 chunks) and about 1 s as MP3 or ADTS (150 000 to 169 000 chunks, one per frame). Add a test with this fixture: `SyntheticAudio.writeReferenceMovie` plus a local part and `removeTimeRange`, built from a `.mov` working copy, since `AVMutableMovie(url:)` refused an `.m4a` (-11838). | S1; `docs/WORKFLOW.md` risk area (parser of outside files) |
| C4 | Nit | `AudioFileStore.swift:299-303` (doc comment), `:371` (`guard let storage … else { break }`), `status.md` S1 row | The comment and `status.md` say MP3 and ADTS report no chunk storage and pass at their first sample. On macOS 27.2 they do report it. | Every format tried reported its own file for every chunk, and none gave a nil storage URL: `a.mp3` 210 chunks, an ID3-tagged MP3 too, `a.aac` (ADTS) 236, WAV, AIFF, AIFC (IMA4), CAF, FLAC, AAC and ALAC `.m4a`, an `afconvert` `.m4a`, and a fragmented `.m4a` (10). So the "nil passes" branch has no known legitimate user. Correct the comment, and consider refusing a nil storage URL after a chunk that reported one: a track that stops saying where its samples are partway through would then not pass unchecked. | S1 |

Also checked in `fcad21b`, and fine:

- **Ordinary files are not wrongly refused.** All 12 formats above were
  accepted by the real `add` and play their own 1 kHz tone (level 0.12 to
  0.125). The walk compares `resolvingSymlinksInPath().standardizedFileURL.path`
  on both sides, so the `/private/tmp` form matches, as the suite's temporary
  folders show.
- **The engineer's observation holds.** `forbidAll` is not honored on
  macOS 27.2: the copy opened with `AudioFileStore.assetOptions` still played
  the referenced file in the C3 probe. Keeping the option for systems that
  honor it costs nothing.
- **Tracks.** The check and the sound (`VideoSound.insert`, loupe and export)
  both use `enabledAudioTracks`, so a disabled track that references elsewhere
  is never played, and several enabled tracks are each walked. Every format
  tried had `canProvideSampleCursors` true, so no track was skipped for that.
- **Other routes in.** No code path copies a `videoAudio` operation to
  another, longer video without an add: duplicates keep the length, and
  presets and looks don't carry sound. Each add re-checks its temporary copy
  against its own video's length, even when the content's copy already
  exists. The open panel's `.audio` does not admit `.m3u8`, `.m3u` or `.pls`
  playlists, `.mov` or `.mp4`, but it does admit `.m4a`, `.m4b`, `.m4r`,
  `.m4p` and `.qta`, all of which can hold a QuickTime reference. So C3 is
  reachable from the panel.
- **F1 to F7, code side** (the designer re-checks the UI):
  - F1: `missingAudioCopy` is looked up on load and in `catalogChanged`, which
    the persist chain calls after every save, undo and History revert. A
    same-file add bumps `restoredAudioCopies`, so the loupe rebuilds even when
    the save is a no-op. While trimming, the rebuild waits and runs after.
  - F2: `takeFocus` hands the keyboard to `playerView` while trimming.
  - F3: distinct field labels through the existing "%@ value" key.
  - F5: `keepsOriginalSound` needs `hasSound`.
  - F6: `addingAudio` is a per-version `Set` on the `@Observable` editor, and
    `canChangeAudio` reads it.
  - F7: the names are taken when the add starts, and the warning names the
    action.
  - New strings are in the catalog (`LocalizationTests` pass).
- **The `addlater` debug command** flips `groupsByEvent` for the length of the
  add. This is debug-only and documented.
- **Determinism of the three new tests.** The structural argument holds: each
  test has its own temporary folder, and there is no time dependence (the S2
  test's stale file is set 2 h back against a 1 h threshold). Runs: 10 by the
  engineer and 10 here, 20 clean. That rules out a flake rate of about 1 in 7
  at roughly 95 %. The claim rests on the structure.

Not filed (second pass):

- A missing copy put back by an add on another video (same file) leaves the
  first video's missing line until it is opened again. The line is right
  again on the next load, and it only says less than it could.
- `AudioFileStore.add` accepts any extension and relies on the caller (the
  open panel's `.audio`, or the debug script) to keep out playlists and
  movies. No path from a user reaches it otherwise.

Third pass, 2026-12-09, which is also the security re-check of the S1 guard:
`91d3557` only (fixes C3 and C4; `14e054f` only commits review files). Build
and tests: `swift build --build-tests` clean; full `swift test` 2093 tests in
268 suites passed, 1 known issue (#346); `--filter VideoAudio` (22 tests, 2
suites) 11 of 11 clean. The guard was probed with the real `AudioFileStore.add`
from a throwaway package outside the repository
(`/private/tmp/claude-501/s/426908648982/scratchpad/probe3`, built against
this worktree), on macOS 27.2. Each probe reads the store copy the way
`VideoSound.insert` does: `assetOptions`, enabled audio tracks, through a
composition.

**Verdict of this pass: ready for QA.** C3 is closed. The C3 case and four
other ways to take samples from another file are refused. The C4 rule refuses
none of 19 ordinary files. S1 is closed.

| # | Result | Commit | Note |
|---|---|---|---|
| C3 | Fixed | `91d3557` | `ChunkWalk.run` now walks every chunk of every enabled, cursored audio track, with no time limit. The second pass's `song.m4a` (12 chunks of its own, 5 from `Elsewhere/private.m4a`, its own part cut from the edit list) is now refused with `checkedSeconds` nil, 2 and 4. The walk sees all 17 chunks. The new test `referenceMoviesBehindAnEditListAreRefused` builds the same file. It first checks that the file plays only the other file's tone, so the fixture is real, and then that `add` refuses it and keeps nothing. Without the fix the old walk accepted this file (second pass). The step logic stops only at the end: it walked 17 of 17, 10 of 10 and 8 of 8 chunks in the cases below. |
| C4 | Fixed | `91d3557` | The comment now describes what was seen. A missing storage URL after a reported one refuses the file. A track whose first chunk reports none passes only when `AVMovie` can't open the file with tracks. I checked that this refuses no ordinary file. `AVMovie` opens only the MPEG-4 files (AAC `.m4a` plain, faststart, and fragmented three ways; ALAC). It fails (-11800) on every MP3, ADTS, AC3, MP2, FLAC, WAV, AIFF and AU file. Every MPEG-4 file reported its own storage for every chunk, so the movie rule is never reached for them. I could not reproduce the engineer's MP3 with no storage: five MP3s (ffmpeg CBR, VBR, without a Xing header and without ID3, with ID3v2.4; `lame`) each reported their own file for all 193 chunks. All 19 files (the ones above, plus 16- and 24-bit WAV) were accepted and play their own 1 kHz tone (level 0.118 to 0.125). They were also accepted from a library whose path holds "è" (NFC and NFD) and from one reached through a symlink. |
| S1 | Closed | `fcad21b`, `91d3557` | Both the plain reference movie (`plainref`) and the edit-list one are refused. Neighbors were tried (below). None got in. |

Neighbors of C3 (other ways for a played track to take samples from outside
the stored copy), each checked with the real `add`:

- **A second enabled track that references another file**, with the first
  track self-contained (`twotracks`): refused. The walk goes through every
  track, and the second track's 5 chunks name `private.m4a`.
- **A fragmented MPEG-4 file whose data reference points elsewhere.** This is
  ffmpeg's `empty_moov` output with 8 fragments. Its `dref` `url ` entry was
  rewritten by hand to point at another file, and every `mdat` was zeroed.
  Read directly, it plays only the other file's 3 kHz (0.125, and 1 kHz
  0.000), so the fragments really are read from there. Cursors walk the
  fragments: the walk saw 8 of 8 chunks, and 10 of 10 for an ordinary
  10-fragment file. The file was refused with an absolute `file://`
  reference, with a relative one (`Elsewhere/private.m4a`), and with one to a
  file that doesn't exist (the walk still reports that URL, so it is refused
  by path rather than by the C4 rule).
- **A local HLS playlist** naming a `file://` ADTS segment. As `.m3u8` it
  fails to load with `assetOptions` (-11800 / -16913). As `.m4a` it isn't
  sniffed as a playlist (-11829 "Cannot Open"). So it is refused as
  unreadable either way, and the panel already keeps out `.m3u8`.
- **The check and playback resolve relative references in the same
  folder**: the temporary copy and the kept copy are both in the store
  folder. A relative reference that resolves to another file at check time
  is refused by path. One that resolves to nothing is refused because the
  walk still reports its URL, or by the C4 rule if it reports none. A
  self-reference to the temporary name can't be written ahead of time,
  because the name holds a fresh UUID.

Determinism of `referenceMoviesBehindAnEditListAreRefused`: the structural
argument holds (its own temporary folder, a fixture built in the test, and
nothing time-dependent). Runs: 10 by the engineer and 11 here, 21 clean. That
rules out a flake rate of about 1 in 7 at roughly 95 %. The claim rests on
the structure.

Not filed (third pass):

- Tracks that can't provide sample cursors (`canProvideSampleCursors` false,
  or no first cursor) are skipped, which lets them pass. Every track tried,
  across all 19 formats, the crafted movies and the fragmented files,
  provided cursors, and no file I could make reaches that branch. It would be
  a one-line hardening (treat it like `.unreported`), not a reproducible
  hole.
- `isMovie` returns false (and so passes) when `AVMovie` throws. This
  matters only for a movie whose first chunk reports no storage, which
  nothing produced. Same reasoning as above.
- The `.unreported` branch has no test. No file produced it, so there is no
  fixture to write. It is not an acceptance criterion.
- `status.md`'s S1 row still says the walk is "over the part that can be
  heard". It goes on to point at C3, so it reads as history.

Fourth pass, 2026-12-09: `49252d7` only (QA's Q1 to Q3 and design ruling
R10; `a3363b2` only commits `qa.md`). Build and tests: `swift build
--build-tests` clean; full `swift test` 2096 tests in 268 suites passed, 1
known issue (#346); `--filter Video` (116 tests, 17 suites) passed;
`--filter VideoAudio` (25 tests, 2 suites) 10 of 10 clean; the guide,
localization and branding suites passed. Commit signed (`G`). The export rule
was probed with the real `VideoExporter` from a throwaway package outside the
repository (`/private/tmp/claude-501/s/426908648982/scratchpad/probe4`, built
against this worktree, sources made with ffmpeg), and the AAC encoder's
accepted bit rates were read with `AudioConverter`
(`/private/tmp/claude-501/s/426908648982/scratchpad/ratecheck`), on macOS 27.2.

**Verdict of this pass: ready for QA's re-check once C5 is fixed** (one line
and a test case). Q1's cases are fixed, and so are 32 kHz, which QA did not
try, and rates above 48 kHz. One gap is left in the same rule: a rate between
44.1 and 48 kHz that AAC can't use crashes the app. Q2, Q3 and R10 are
correct.

| # | Result | Commit | Note |
|---|---|---|---|
| Q1 | Fixed, except C5 | `49252d7` | `writtenRate` writes 48 kHz below 44.1 kHz and above 48 kHz. The encoder's ranges explain the failures: its maximum is 48 kbps mono and 96 kbps stereo at 16 kHz, 64 and 128 kbps at 22.05 kHz, 96 and 192 kbps at 32 kHz, and 256 and 320 kbps at 44.1 and 48 kHz. So 32 kHz sound at High (256 kbps stereo, 128 kbps mono) failed too, and the new rule covers it. `soundBelow44kHzIsExported` fails under the old rule by reading (22.05 kHz mono at High asks for 128 kbps, over the 64 kbps maximum), as the engineer's throwaway edit showed. |
| Q2 | Fixed | `49252d7` | `theLimitIsTwoGigabytes` pins the constant and refuses a 2 000 000 001-byte sparse file, with the store folder never created. |
| Q3 | Fixed | `49252d7` | Without the `min(length, range.duration)` cut, the loupe's composition holds the 20 s track. The three long-file cases then fail both the new length check (`loupe` reads the whole composition, `range: nil`) and the composition-duration check. |
| R10 | Built as ruled | `49252d7` | `adding(_:)` sets the file at 100 and leaves `keepsOriginal` and `originalVolume` alone. `VideoEditor` is its only caller and keeps `replacing` only for the undo name. The test covers the default (mix 100/100), off at 30 (stays off, `replace`), and a replacement at 60 (kept, the file back to 100). The guide's paragraph is word for word the ruling's. No new strings. A silent video is unaffected: `keepsOriginal` is true by default there, as before. |

The rate rule against the other cases it now affects, each exported by the
real `VideoExporter` at High, Medium and Small (`ffprobe` of the result):

| Source sound | Before (`338968d`) | Now |
|---|---|---|
| 22.05 kHz stereo AAC | High and Medium fail | 48 kHz stereo, all three written |
| 32 kHz stereo AAC | 32 kHz (fails at High by the encoder's range) | 48 kHz stereo, all three written |
| 44.1 kHz mono AAC | 44.1 kHz | 44.1 kHz mono, all three written (unchanged) |
| 48 kHz 5.1 AAC | 48 kHz stereo | 48 kHz stereo, all three written (unchanged) |
| 88.2 kHz mono PCM | 48 kHz | 48 kHz mono, all three written (unchanged) |
| 96 kHz stereo 24-bit PCM | 48 kHz | 48 kHz stereo, all three written (unchanged) |
| **47.952 kHz stereo PCM** | **crash** | **crash (C5)** |

New finding:

| # | Severity | Where | Finding | Failure | Rule |
|---|---|---|---|---|---|
| C5 | Should fix | `Sources/PhotoCore/Export/VideoExporter.swift:177-180` (`writtenRate`), used at `:254-258` | `writtenRate` passes through every rate from 44 100 to 48 000. AAC accepts only 44.1 and 48 kHz in that span. For any other rate there, `AVAssetWriterInput(mediaType:outputSettings:)` raises an Objective-C exception, which Swift can't catch. | A `.mov` whose sound is 47.952 kHz PCM (48 kHz pulled down for NTSC, as some field recorders and conform workflows write), exported at any quality, kills the process: "47952 Hz is not a valid sample rate for Format ID 'aac '", uncaught `NSInvalidArgumentException` (probe4, all three qualities; `AVAssetWriterInput` alone reproduces it in `ratecheck/w.swift`). In the app that ends the whole export batch and the app. With this slice it is also reachable by **Add Audio File…** with such a WAV (the store's check decodes it fine) and Original Sound unchecked, since the added file is then the first track. `develop` has it too (`min(rate, 48_000)`), but this rule was just rewritten to keep the encoder from refusing a rate, and it still lets this through. Fix: `rate == 44_100 ? 44_100 : 48_000` (any rate other than 44.1 kHz goes to 48 kHz, since the reader's output resamples). Add `47_952` and, say, `46_000` to `theExportWritesSoundAt44To48kHz`, and correct the doc comment ("that rate from 44.1 to 48 kHz"). | Correctness (a video that can't be exported fails with a reason, as R16's batch rule expects, never a crash); QA Q1 |

Also checked in `49252d7`, and fine:

- **Fixtures.** `SyntheticVideo.Options.toneSampleRate` defaults to 48 000 at
  128 kbps, so every existing caller (tests, `photobench`) writes what it did
  before. The 48 kbps used below 44.1 kHz is inside the encoder's range at
  16 kHz stereo (96 kbps maximum). The `try` removed from
  `AVMutableMovie(url:options:)` resolves to the non-throwing initializer on
  both SDKs (the 26.3 SDK's `AVMovie.h` declares the same two), and the
  engineer's Xcode 26.3 build from a fresh scratch path is clean.
- **Channels.** These are still the widest track's, at most 2, so 5.1 is
  mixed to stereo as before, and mono gets half the quality's bit rate. The
  rate is taken from the first track only, so a mono 16 kHz original with a
  stereo added file is written as 48 kHz stereo at 256 kbps, inside the range.
- **No pipeline bump needed.** Video exports aren't cached, and photos don't
  go through this path.
- **Determinism of the new and extended tests.** The structural argument
  holds: each test has its own temporary folder, and the sources are built in
  the test. `theExportWritesSoundAt44To48kHz` is pure. The 2 GB file is
  sparse, so nothing is written and nothing is timed. Runs: 10 by the engineer
  (plus 2 with a one-thread cooperative pool) and 10 here, 20 clean. That
  rules out a flake rate of about 1 in 7 at roughly 95 %. The claim rests on
  the structure.

Not filed (fourth pass):

- A 32 kHz or 24 kHz original is now written at 48 kHz, where `develop`
  wrote its own rate (or failed at High). That is a change to exported
  files, but no exported sound is lost, and the reader resamples.
- An 88.2 kHz source goes to 48 kHz rather than 44.1 kHz (an exact halving).
  The difference can't be heard, and `develop` did the same.

Fifth pass, 2026-12-09: `4a88be2` only, a confirmation of C5. Build and
tests: `swift test --filter VideoAudio` 25 tests in 2 suites passed; the full
suite was not rerun here (the engineer reports 2096 tests in 268 suites passed
on the default and the Xcode 26.3 toolchains, 1 known issue #346). Commit
signed (`G`).

| # | Result | Commit | Note |
|---|---|---|---|
| C5 | Fixed | `4a88be2` | `writtenRate` is now `rate == 44_100 ? 44_100 : 48_000`, its only caller is `audioFormat`, and the doc comment says what it does. Probe4, rebuilt against this commit, exports the 47.952 kHz stereo PCM `.mov` at High, Medium and Small without a crash: each written as 48 kHz stereo AAC (`ffprobe`). The other six sources from the fourth pass's table, at all three qualities, are written as before: 44.1 kHz mono stays 44.1 kHz mono, and 22.05, 32, 48 (5.1), 88.2 (mono) and 96 kHz are written at 48 kHz with their channels (5.1 as stereo). `theExportWritesSoundAt44To48kHz` now checks 44 101, 46 000 and 47 952 Hz. Under the old rule it would fail on all three, because the old rule returned each one unchanged. |

**Verdict of this pass: C5 is closed and there are no open findings.** The
branch is ready for QA's re-check.
