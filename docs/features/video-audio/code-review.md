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
