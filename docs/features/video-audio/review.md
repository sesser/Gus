Issue: #370

# Video audio: design review

Reviewer: apple-ui-designer, 2026-12-09, branch `feature/video-audio`.
Against [`../video-editing-export/design.md`](../video-editing-export/design.md)
§2, §11, §13, §14, §17, the criteria in [`status.md`](status.md), and the HIG.
By reading the code, the strings and the user guide. I did not build or run
anything, and have not seen the section on screen.

## Verdict

**Approved** (re-check, 2026-12-09, commit `fcad21b`). F1 to F7 are fixed and
the two later refusal reasons are confirmed (R9). No new findings. The manual
checks M1 to M6 are still for a person at the bundled app.

**R10**, from a QA design question after that re-check (**Add Audio File…** keeps
the Original Sound choice), is built as ruled (commit `49252d7`; checked by
reading the code, the test and the user guide, not run).

The first pass asked for changes: say when the added file's copy is missing
(F1), keep trim mode's keys working after a typed volume (F2), give the two
number fields different VoiceOver names (F3), make the size refusal say "2 GB"
(F4), dim only the video an add is running for (F6), and say when an add wasn't
applied (F7).

## Re-check

By reading the code, the String Catalog and the user guide. I did not build or
run anything; "scripted" below is the engineer's run in `status.md`.

| Finding | Result | What I confirmed |
|---|---|---|
| F1 | Fixed | The orange triangle (hidden from VoiceOver) and the specified words, wrapping in the caption style, under the name; the other controls stay. Adding the same file again clears the line and makes the loupe rebuild. Catalog entry and guide sentence match. Scripted; look is M5 |
| F2 | Fixed | `takeFocus` gives the keyboard to `playerView` while trimming, otherwise to the host. Scripted for Escape; Space and Return are M3 |
| F3 | Fixed | The fields are "Original sound volume value" and "Added audio volume value", through the existing "%@ value" key. Heard in VoiceOver: not checked |
| F4 | Fixed | The limit is 2,000,000,000 bytes, which the `.file` style writes as "2 GB", as the guide does |
| F5 | Fixed | The menu item is checked only when the video has sound. Scripted |
| F6 | Fixed | A set of version IDs; `isAddingAudio` is true only for the loupe's video. Scripted |
| F7 | Fixed | A warning in Activity under "Add Audio" or "Replace Audio", with the specified words and both names taken when the add began; no alert. Refusals keep theirs. Scripted |

## Rulings on the design questions

Cite these as "video-audio review, R1" and so on.

**R1. "Audio changed" / "audio changed": keep.** It follows §17.11 (a
participle that names the edit, lowercase after another part) and uses the
section's name. One phrase covers removed, replaced, mixed and a changed level;
the inspector says which.

**R2. The words §11 doesn't give: confirmed as built**, as one batch: the
refusal reasons, the four help tags, and the open panel's "Add" and "Replace".
The reasons complete the title "“name” can't be added." in plain language, the
help tags say what the control does, and the prompts are the verbs of the
commands that opened the panel. F4 is about the number inside one reason, not
its wording.

**R3. No reset arrow on the Audio heading.** (Judgment; the HIG says nothing on
this.) Trim and Look each hold one thing, so their arrow means one obvious
thing. Audio holds a check box, two levels and a chosen file: one unlabeled
click would also discard the file, and the command would need a menu item and an
undo name of its own. Each part already has a visible way back (the check box,
double-click on a slider, **Remove**), and Undo and History cover the rest.

**R4. The caption shows only with a file: keep.** It describes the added file,
and §11 lists it among that state's parts. Under **Add Audio File…** it would
have nothing to refer to.

**R5. Audio controls stay enabled in trim mode: keep.** This matches §17.12(a),
where Apply and Remove Look stay enabled. The changes don't touch the points
being trimmed, are saved, and are heard when trim mode ends. Trim mode playing
the original sound whatever the settings is §11 as written. The ruling depends
on F2.

**R6. A missing library copy: add the line.** Today the inspector names the file
and offers its volume while the loupe plays without it, and the person learns why
only when an export fails. HIG, Feedback: show status near the item it
describes, and help people understand why something can't be done. The app
already warns this way for a missing look-up table. Specified in F1.

Two more, from code review:

**R7. While a file is being added: no progress indicator or message, but the
dimming belongs to that video.** Added files normally copy in well under a
second, so an indicator would only flash. Dimming the controls of the video the
file was chosen for is enough, and stops a second add from racing the first.
Dimming another video's controls has no visible cause and is wrong (F6).

**R8. Moving away during an add: don't apply it, and say so.** The file was
chosen for a video that is no longer on screen; changing it from the background
would add an undo step for something the person can't see. Dropping it silently
looks like success. The app reports results like this in Activity, not in an
alert (HIG, Feedback: show people when a command can't be carried out and help
them understand why) (F7).

One more, from the fixes:

**R9. The two later refusal reasons: confirmed as built.** Both complete the
title "“name” can't be added." (R2), and the code, the String Catalog and the
guide's list of refusals agree.

- **"It couldn't be read."** and the system's reason: the same shape as "It
  couldn't be copied into the library." It keeps a file that can't be opened
  (no permission, its drive gone) apart from one that isn't audio, so the
  person knows where to look. The guide: "one that can't be opened".
- **"Its sound is kept in other files, so the library can't keep a copy of
  it."**: says what is unusual about the file and why that rules it out, with
  no jargon. The guide adds the term, "a QuickTime reference movie".

One more, from QA:

**R10. Add Audio File… keeps the Original Sound choice, as Replace… does: change
it.** This replaces §11's "original stays on, both 100%". The rule behind it,
nothing disappears unasked, still holds: on an untouched video the original is on
at 100%, so a new file mixes as before. But when the person has unchecked or
lowered the original, they did ask, and turning it back up undoes their choice as
a side effect of another command (user control; judgment, the HIG has nothing
specific on this). It also makes the result depend on the order of two steps, and
on whether the command was Add or Replace. This covers Add after **Remove** too.

To build:

- `VideoAudio.adding(_:replacing:)` becomes `adding(_:)`: it sets `added`, with
  the file's volume at 100, and leaves `keepsOriginal` and `originalVolume`
  alone. Update the doc comment.
- `VideoEditor.addAudioFile(at:)` still uses `replacing` for the undo name,
  "Add Audio" or "Replace Audio".
- `theTwoControlsGiveKeepRemoveReplaceMix`: adding to a sound with the original
  off at 30 leaves it off at 30 (result `replace`); adding to the default gives
  `mix`, both at 100.
- No new UI strings. In `docs/USER_GUIDE.md`, "Video sound", replace the text
  from "A new file plays with" through "takes it away." with: "A new file starts
  at 100% and leaves **Original Sound** and its volume as you set them: the two
  play together unless you have unchecked it, so uncheck it to hear only the
  file. The file has its own **Volume** slider; **Replace…** (**Adjust ▸ Video ▸
  Replace Audio File…**) swaps it for another, and **Remove** (**Adjust ▸ Video ▸
  Remove Audio File**) takes it away."

## Findings

As found in the first pass; all are fixed (see Re-check). F1 to F5 are most
severe first; F6 and F7 follow from R7 and R8.

### F1. A missing added file is silent in the inspector (R6)

`Views/VideoAudioSection.swift`, under the file name, when the video has an
added file and the store has no copy for it:

- `exclamationmark.triangle` in orange, then **"This file is missing from the
  library. Replace or remove it to export the video."** in the section's caption
  style, wrapping. The symbol and the words carry it, not the color; hide the
  symbol from VoiceOver.
- Everything else stays as it is: name, slider, **Replace…**, **Remove** and the
  caption.
- Choosing the same source file again with **Replace…** puts the copy back but
  leaves the stored sound unchanged, so `save` returns early
  (`VideoEditor.swift:418`). After a successful add the line must go and the
  loupe must play the file again.
- New catalog string, and one sentence in the user guide's "Video sound".

### F2. A typed volume in trim mode takes the keyboard from AVKit (§4)

A slider's value field hands the keyboard back on Return or Escape by posting
`.browserShouldTakeFocus` (`AdjustControls.swift:383`), and
`VideoLoupeHostView.takeFocus` makes the **host** first responder
(`Loupe/VideoLoupe.swift:199`). In trim mode the monitor passes every key
through, and the player view is a child of the host, so Return, Escape and Space
would no longer reach Trim, Cancel or Play until the player is clicked. §4
requires the player view to be first responder there. These two fields are new
on a tab that is usable during trim mode. Found by reading; M3 checks it.

Fix: in `takeFocus`, give the keyboard to `playerView` while
`coordinator?.isTrimming == true`, otherwise to the host.

### F3. Both number fields are "Volume value" to VoiceOver (§14)

The sliders pass `accessibilityLabel` but not `fieldAccessibilityLabel`, so each
field falls back to "\(title) value" and both titles are "Volume"
(`VideoAudioSection.swift:38` and `:61`, `AdjustControls.swift:283`). Every
other repeated label in the inspector passes both.

Fix: pass "Original sound volume value" and "Added audio volume value" (the
existing "%@ value" key with `originalVolumeLabel` and `addedVolumeLabel`).

### F4. The size refusal would read "larger than 2.15 GB"

The limit is 2 × 1024³ bytes (`AudioFileStore.swift:23`) and the reason formats
it with `countStyle: .file`, which counts in decimal on macOS, as Finder does
(`VideoText.swift:239`). The user guide says 2 GB.

Fix: make the limit `2_000_000_000`, so the alert, the guide and Finder agree.

### F5. Nit: a checked "Original Sound" menu item on a video with no sound

The item is dimmed but keeps its check mark (`LibraryMenuContext.swift:280`),
while the inspector says the video has no sound. Fix by adding
`model.video.hasSound` to `keepsOriginalSound`, or drop it.

### F6. An add dims every video's Audio controls (R7)

`isAddingAudio` is one flag on the editor (`VideoEditor.swift:51`), so after
moving on, the next video's section and menu items stay dimmed until the copy
ends.

Fix: keep the version IDs with an add running (a set, so one add finishing
doesn't clear another's), and make `isAddingAudio` true only when the loupe's
video is in it.

### F7. An add that isn't applied says nothing (R8)

When the copy succeeds but the guard at `VideoEditor.swift:359` fails (another
video, the loupe closed, review), nothing is reported.

Fix: report a warning in Activity, with "Add Audio" or "Replace Audio" as its
action: **"“music.m4a” wasn't added to “IMG_1234” because you left the video
before the file was ready. Add it again."** The first name is the file's, the
second the video's, taken when the add began. New catalog string; no alert. A
refused file keeps its alert as it is.

## Design requirements

| Requirement | Result | Note |
|---|---|---|
| §2: Audio section after Trim, no new window, toolbar item or top-level menu | Pass | |
| §11: **Original Sound** check box, on by default | Pass | |
| §11: **Volume** with percent under it, dimmed when off | Pass | Layout: M1 |
| §11: "This video has no sound." in place of the check box | Pass | |
| §11: **Add Audio File…** with no file | Pass | |
| §11: name with middle truncation and full-name tooltip, own Volume, **Replace…**, **Remove** | Pass | Layout: M1 |
| §11: caption "Starts at the in point and stops at the out point." | Pass | R4 |
| Adding or replacing a file keeps the original's choice; the file starts at 100% (R10, replaces part of §11) | Pass | Built as R10 rules, with its test and guide text |
| §11: sliders 0 to 100%, one undo step per drag | Pass | |
| §11: six undo names | Pass | |
| §11: open panel as a sheet, audio types only | Pass | M4 |
| §11: sheet alert with title and reason, nothing changes | Pass | F4 fixed; R9; M4 |
| §2, §11: Adjust ▸ Video items, checked item, title becomes **Replace Audio File…**, loupe video only | Pass | F5 fixed |
| §11: player volume and mute never stored; user guide says so | Pass | |
| §11: trim mode plays the original sound, not the added file | Pass | M3 |
| §4: the player view keeps the keyboard in trim mode | Pass | F2 fixed; Space and Return: M3 |
| §11: export carries the choices with no new sheet controls | Pass | |
| §13: strings in the catalog, app terms | Pass | |
| §14: slider names and percent values | Pass | F3 fixed |
| §14: video loupe VoiceOver value includes the audio | Pass | |
| §14: every command in the menu bar | Pass | Levels are inspector sliders, as for photos |
| §14: buttons reachable with Full Keyboard Access | Needs manual check | M6 |
| §17.11: the edited mark's tooltip and VoiceOver name the change | Pass | R1 |
| A missing library copy is visible where the file is named | Pass | R6, F1 fixed; M5 |
| An add dims only its own video's controls | Pass | R7, F6 fixed |
| An add that isn't applied is reported | Pass | R8, F7 fixed |
| `docs/USER_GUIDE.md` "Video sound": terms match the UI | Pass | Includes the missing-file line, the refusals, 2 GB and an add left behind |

## Manual checks

For a person at the bundled app, on a scratch library with a video that has
sound.

- **M1.** The Audio section in light and dark, with the inspector at its
  narrowest: check box, slider dimmed when Original Sound is off, a long file
  name truncated in the middle with its tooltip, **Replace…** and **Remove**,
  the caption, and the no-sound line on a silent video. A slider at 100% shows
  no fill, like the app's other sliders that start at 100.
- **M2.** Add a file and listen: both sounds at the levels shown, a drag heard
  while dragging, and the player's own volume leaves the sliders alone.
- **M3.** **Trim…** with a file added plays only the original sound.
  Type a value in a Volume field and press Return, then check that Space plays,
  Escape cancels and (after moving a handle) Return trims.
- **M4.** The open panel is a sheet, offers audio files only, and its button
  reads **Add** or **Replace**. A text file renamed `.mp3` gets the refusal
  sheet.
- **M5.** Quit, delete the file in the scratch library's `Audio`
  folder, relaunch. The line shows; **Replace…** with the original file clears
  it and the file is heard again.
- **M6.** With Full Keyboard Access on, Tab reaches the check box, both sliders
  and their fields, and the buttons.

## What's working

- Two controls and no mode picker; the four results fall out of them, and a new
  file never silences anything unasked.
- The loupe and the export build the sound in one place, and a drag is heard
  before it is saved.
- A level change applies to the playing item without a rebuild.
- Refusals are a sheet on the window with the file's name and a reason, and
  leave nothing changed.

## Proposed follow-up issues

None.

## Not filed

- A large file, or one on a slow volume, only dims its video's Audio controls
  while it is copied and checked, with no progress indicator (R7). Typical files
  take no noticeable time.
