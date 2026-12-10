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

(Filled in on the second pass.)
