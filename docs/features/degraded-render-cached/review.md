Issue: #397 · Reviewer: apple-ui-designer · Branch `bug/degraded-render-cached`

# Degraded renders cached as correct: design review

Bug fix with no PRD or `design.md`. Reviewed against the **Bug** section and
"For the designer" in `status.md`, the HIG, `docs/UI_REDESIGN.md` (inspector
captions, Activity) and `docs/USER_GUIDE.md`. I read the code and the String
Catalog; I did not run the app and could not see the UI. I had no shell, so I
read files rather than the diff: the findings come from the files the
status names, not from `git diff`.

## Verdict

**Pass with changes.** The structure is right: the caption sits in the
inspector, next to the control it explains, as the owner ruled; the tooltip it
replaces is gone; export and publish fail the photo instead of writing a wrong
picture. Two wording gaps keep it from being done. The caption and the failure
lines say what is wrong but not what to do next (DQ1, DQ2), and the lens line
uses a name the person never sees as a group (DQ2). One behavior gap makes
"import it again" untrue in one case (D1). No finding needs a layout change.

## Requirements table

There is no `design.md`; the rows are the changes the status lists and the
owner's rulings.

| Requirement | Result |
|---|---|
| Missing table is told in the inspector only, no grid badge (owner ruling 3) | Pass (code: `EffectsControls.swift` caption; no badge anywhere) |
| Caption names the table, under the Table menu | Pass |
| Caption replaces the orange triangle with a tooltip | Pass: the right call (DQ1) |
| Caption gone at Intensity 0, group off, table back | Needs manual check (M2; logic is in `AdjustmentRenderer.degradations`, tested) |
| Caption does not flicker on hover previews or an Intensity drag | Needs manual check (M3; `show(_:)` only reads frames of the photo's own table) |
| Caption hidden-symbol, text read by assistive technology | Pass by reading (symbol `accessibilityHidden`, the text is a plain `Text`); not announced when it appears, as the other captions are not |
| Export lists the photo with the reason; the rest goes on | Pass in code and strings; wording changes below |
| Publish says the same in its own voice | Pass in code and strings; wording changes below |
| Seven new strings are in the catalog | Pass (all seven found: 1 inspector, 3 export, 3 publish) |
| User guide matches | Pass in substance; two edits below (D2, D3) |
| One name for the thing everywhere | Pass (see Consistency) |

## Design question answers

### DQ1. The caption: Should fix (wording); Suggestion (symbol color)

**Placement: keep.** Under the Table row and above Intensity is where the
person is looking when they wonder why the photo looks plain, and it is the
same place and style as the Lens group's captions (`.caption`, secondary,
`padding(.top, 4)`). Keep it full width, not indented under the menu: the
name of a table can be long and a narrow inspector wraps it.

**Replacing the triangle-with-tooltip: right.** A tooltip is a help tag: the
HIG's Offering help says one "describes only the control that people indicate
interest in" and keeps to 60 to 75 characters. It is not where the one fact
that explains the whole picture should live. It needs a hover, so a
keyboard-only person never sees it, and the status says the old check also did
file I/O in the view body. The HIG's own example for a problem that is not an
emergency is "a nonintrusive label that describes the problem" in context
(Alerts), which is what a caption is.

**Wording: it says what happened and not what to do.** "“X” is missing from the
library, so it is not applied." leaves a person asking "so what do I do?" The
fix is one of two things, and both are in reach: import the table again (the
copy's name is its content hash, so importing the same `.cube` file gives the
same table and the photo picks it up) or choose another table. Say so. Also:
"it" is "the table", which sits a clause back; "this photo is shown without
it" says the thing the person is actually seeing, and the app's own captions
use contractions ("isn't", "can't"), so "isn't" and not "is not".

Final wording (catalog keys change with it):

- Named: `“%@” is missing from the library, so this photo is shown without it. Import it again, or choose another table.`
- No recorded name: `This table is missing from the library, so this photo is shown without it. Import it again, or choose another table.`

That is about 110 characters: three lines in a typical inspector width, like
the Lens captions. Check M1.

**Symbol: keep it, and I would make it orange (Suggestion).** The repository
is split on this and the status says the Lens captions were the model. Looking
at what each caption means: the Lens captions with a triangle say "this group
does nothing", and the White Balance "Not applied" and machine learning "Not
applied" captions (`AdjustView.swift`, orange) say "your stored setting is not
applied". A missing table is the second kind (the setting is kept, the render
leaves it out) and it makes the picture on screen wrong, which is more than
the Lens captions say. It was orange before, and an orange triangle is the
cue the person already knows for "stored but not applied". The HIG asks for
caution symbols to be used sparingly; this is a real case. Color is not the
only signal either way: the symbol and the sentence carry the message, and
the symbol is hidden from assistive technology because the sentence says it.
Either is acceptable; if you keep secondary, nothing else changes.

**Assistive technology.** The sentence is a plain `Text` and the decorative
symbol is hidden, so the label is the sentence. The caption is not announced
when it appears (there is no live-region announcement), which matches the
other inspector captions. The person reaches it by moving through the Look-Up
Table group, and the Table menu's title still shows the table's recorded name
as if applied, so the caption directly below is the first thing a keyboard
user meets after it. Nothing to change.

### DQ2. Export and publish lines: Should fix

**Lens: one name is acceptable but "Lens" is the wrong one.** `Lens` in the
Adjust tab is the heading over four groups (Distortion, Lens Vignetting,
Color Fringes, Color Alignment; `AdjustControls.swift` comment on the heading),
and Color Alignment and Color Fringes have their own steps. So "Lens can't be
rendered" says too much (it implies all four) and reads like a problem with
the lens. Naming both groups would claim a group the photo may not use. What
the person already sees for this fault is the Lens group's caption: "Lens
correction could not be set up on this Mac, so this group changes nothing."
Use that name for the step: **lens correction**. The other three steps keep
their group titles (Color Alignment, Color Fringes, Spots), which are what the
person sees in the inspector.

**Voice.** "can't be rendered" is the app talking about its internals;
"rendered" appears in the publish line "it couldn't be rendered" but not in
anything a person does. The existing sentence for this very fault says "could
not be set up on this Mac", so use it, and keep "on this Mac" (the fault is
the Mac's compile of its kernels; I could not confirm it is permanent, so the
wording does not say it is).

**What to do.** The person can do something here: turn the step off and the
photo exports without it. That is a choice, not an app failure to hide. The
publish line already has the precedent of a second sentence with an action
("The watermark image is missing. Choose it again."), and the export line for
a missing watermark has none, so adding a sentence to only the two that have
a remedy is consistent with UI_REDESIGN's rule for warnings: "the person asked
for something that did not happen and can make it happen by acting".

Final strings. The step's name (`%@`) is "lens correction", "Color Alignment",
"Color Fringes" or "Spots"; the engineer picks how the step's name is
produced (a new helper beside `AdjustText.title(step)` is the least work), as
long as the Lens one reads "lens correction":

Export (Activity):

- `%@: its look-up table “%@” is missing from the library. Import it again, or choose another table.`
- `%@: its look-up table is missing from the library. Import it again, or choose another table.`
- `%@: %@ could not be set up on this Mac. Turn it off to export the photo without it.`

Publish results:

- `not published: its look-up table “%@” is missing from the library. Import it again, or choose another table.`
- `not published: its look-up table is missing from the library. Import it again, or choose another table.`
- `not published: %@ could not be set up on this Mac. Turn it off to publish the photo without it.`

For the lens line "Turn it off" turns off the correction the person set
(Distortion or Lens Vignetting), not the whole Lens heading; the Lens
caption already says "this group", so the sentence matches what they see.

### Consistency: Pass, with one note

- "look-up table" is the term in the export lines, the publish lines, the
  Activity row title (`Look-Up Table “X”`), the browser's Activity line
  ("X is missing from the library."), the guide and the Look-Up Table group.
  "Table" alone appears in the inspector because it sits under the Look-Up
  Table heading and its Table menu; that is fine and the final inspector
  wording keeps it.
- "missing from the library" is the one phrase for this state everywhere, and
  it matches the existing line for a table that is listed but whose copy is
  gone. Keep it.
- Not "look": the guide uses "look" for a video's whole look ("Video looks"),
  and the new text never does. Good, keep it that way.
- Note: the guide calls a step "correction steps" (CLI paragraph) and
  "corrections" (Export paragraph); the app's new line calls it a thing that
  "could not be set up". See D3.

### What the change makes confusing

- **A photo that renders again each time it is shown.** The only
  explanation is the inspector caption, and the person sees that only on the
  Adjust tab with Effects open. The owner ruled "inspector only", so I do not
  propose a badge. The cost is that someone scrolling the grid sees a plain
  photo, a slower cell, and no reason. I accept it as the ruling's cost; the
  status records it as a known limit and the guide says it. The proposed
  SCOPE text should keep the sentence about re-rendering.
- **Table menu still shows the missing table's name** as if it were chosen,
  with no check mark in the list (it isn't in the collections). With the
  caption under it that reads fine; it is why the caption must not be
  dropped on a narrow inspector. Nothing to change.
- **Export sheet's plan line** counts HDR photos and says "a photo that then
  fails or is skipped is reported in Activity". A photo with a missing table
  is therefore found out only after the export, never in the sheet. Not
  worth a sheet check for a rare case; Activity names the photo and the
  remedy once DQ2 is applied.

## Findings

### D1. "Import it again" does not repair a damaged copy: Should fix

`RenderDegradation.missingLookTable` is also raised when the library has a copy
but `cube(for:)` can't read it (`LookTableStore.cube(for:)` returns nil
for an unparsable file; the status says the new check covers "an unreadable
copy"). `LookTableStore.install` writes a table's file only
`if !fileManager.fileExists(...)`, so importing the same `.cube` over a damaged
copy leaves the damaged file and the photo stays degraded. Two things
follow: the caption and lines say "missing" for a file that exists, and the
remedy I ask them to give ("Import it again") does not work in that case.

Fix, in the engineer's code (not mine to edit): make `install` replace a file
that exists but does not parse as a table (write the new data atomically over
it), and add a test for it. If that is judged too much for this fix, say so
in the status and in the guide ("a copy that can't be read counts as
missing") rather than leave "import it again" to fail silently. The first is
the right fix: the person did what the app told them.

### D2. The guide's Look-up tables paragraph: Should fix

The paragraph in "Look-up tables" ends with a long run-on:

> If the library's own copy of a photo's table is gone, the photo is shown
> without it, and the Look-Up Table group says so under the Table menu, naming
> the table. Its preview is made again each time it is shown rather than kept,
> and exporting the photo fails with that reason, until the table is imported
> again. Presets can carry a look-up table, …

Content is right, but it hides the remedy and tacks onto the Presets
sentence, which has nothing to do with it. Make it a short paragraph of its
own, and say what to do:

> If the library's copy of a photo's table is gone, the photo is shown without
> it, and the **Look-Up Table** group says so under the **Table** menu, naming
> the table. To get the look back, import the table again (the same file gives
> the same table) or choose another. Until then the photo's preview is made
> again each time it is shown rather than kept, and exporting or publishing it
> fails with that reason.
>
> Presets can carry a look-up table, and a preset file exported from
> **Manage Presets…** carries its tables with it.

(Keep the sentence about Photos that use a removed table where it is.) The
phrase "import the table again (the same file gives the same table)" is true
only once D1 is settled for a damaged copy; for a deleted copy it is true now.

### D3. The guide's Export and Scripting paragraphs: Suggestion

Export paragraph: "this Mac can't run one of its corrections (Lens, Color
Alignment, Color Fringes or Spots)" names the heading "Lens", the same
ambiguity as DQ2, and "corrections" for Spots is odd (heal and clone is not a
correction). Replacement:

> A photo that can't be exported as edited is not exported: its look-up table
> is missing from the library (see [Look-up tables](#look-up-tables)), or this
> Mac can't set up a lens correction, Color Alignment, Color Fringes or Spots
> it uses. Nothing is written for it, Activity lists it with the reason and
> what to do, and the rest of the export goes on. Publishing does the same.

Scripting paragraph (CLI): "this Mac can't run one of its correction steps"
→ "this Mac can't set up one of its steps (a lens correction, Color
Alignment, Color Fringes or Spots)". The JSON codes stay as they are.

### D4. Spots, Color Alignment and Color Fringes have no inspector caption: Suggestion, not filed

Only the Lens group has a caption for failed kernels
(`LensCorrectionText.caption(.kernelsUnavailable)`). The other three first
tell the person in the export's Activity line. Before this change they said
nothing at all, so this is not a regression, and the status records that the
kernels compile on every supported Mac. Not proposed as an issue (no
sighting); it is listed under **Not filed**.

### D5. The caption has no "Remove" shortcut: Suggestion, not filed

The remedy "choose another table" is in the menu directly above. Offering a
"Remove" button in the caption would be a second control for something the
menu's None does. Not filed.

## What's working

- The caption's place and style match the Lens captions; the symbol is hidden
  from assistive technology because the sentence says the same thing.
- The caption names the table, so the person knows which of several tables
  to look for.
- A table at Intensity 0 or a group turned off is not a fault, so the caption
  does not nag about something the person has switched off.
- A failed photo is listed with its reason, the batch carries on, nothing is
  written half done.
- The catalog comments carry the file name, table name and group title, so a
  translator can order the sentence.
- Publishing fails the same photos as exporting: sending a wrong picture to a
  server or Apple Photos would be worse than writing one. I agree with the
  engineer's reading (Requirements issue 1); the owner confirms it at
  sign-off.

## Not filed

- No inspector caption for failed Spots, Color Alignment and Color Fringes
  kernels (D4): no sighting, kernels compile on every supported Mac.
- A caption "Remove" button (D5): the Table menu's None does it.
- A grid or loupe hint that a photo is shown without its table: the owner
  ruled inspector only.

## Manual checks for the owner (M1, M2, …)

I can't see the running app. These are the things only a person at the
bundled app can check. Every launch uses `--library-root`; none needs
VoiceOver or macOS 15 or 26.

- **M1. Caption at three widths.** A photo whose table copy is gone (delete
  the copy in the library's `LUTs` folder, delete the preview cache): the
  caption under the Table menu, at the inspector's default width and at its
  narrowest. It should wrap to two or three lines, not clip, and the Browse
  button, when it drops under the menu, stays above the caption. Look in Light
  and Dark, and with Increase Contrast.
- **M2. It goes away.** The caption is gone at Intensity 0, with the Look-Up
  Table group turned off, after choosing None or another table, after
  importing the table again (the photo shows the look at once, without
  relaunching), and on the next photo. If D1 is fixed, also with a damaged
  copy (replace the file's contents) and Import again.
- **M3. No flicker.** Hover several tables in the Table menu, and drag
  Intensity, on the photo: the caption must not blink on and off.
- **M4. Activity line.** Export two photos, one with the missing table, to a
  folder: the line in Activity reads as in DQ2, wraps cleanly in its popover,
  the other photo is written, and no `.partial` file is left. Publish to the
  fake or a real Immich server: the results line.
- **M5. Effects collapsed.** With the Effects heading collapsed nothing
  signals the fault: confirm that is acceptable to you under the "inspector
  only" ruling.
- **M6. Grid cost.** In a library where a few photos use a missing table,
  scroll the grid: the plain photos should not stutter. The status says they
  render again each time they scroll into view.
- **M7. Table menu title.** The Table menu still shows the missing table's
  name, and no entry has a check mark. Does it read as chosen but missing
  next to the caption?

## Recheck

Read at the current worktree after the engineer's fixes (commits `b7835bdc`,
`cf54a06d` per `status.md`). I compared each string character for
character with the text in this file, in the String Catalog, in the Swift
call sites, and in the guide. I did not run the app or the tests.

| Finding | Result |
|---|---|
| DQ1 caption wording, named | Fixed, exact: `“%@” is missing from the library, so this photo is shown without it. Import it again, or choose another table.` (catalog and `LookTableText.missing`) |
| DQ1 caption wording, unnamed | Fixed, exact: `This table is missing from the library, so this photo is shown without it. Import it again, or choose another table.` |
| DQ1 symbol | Fixed: orange `exclamationmark.triangle`, still hidden from assistive technology, the sentence still `.caption` and secondary; placement and padding unchanged |
| DQ2 export lines (3) | Fixed, exact, in `ExportModel.swift` and the catalog |
| DQ2 publish lines (3) | Fixed, exact, in `PublishText.swift` and the catalog |
| DQ2 "lens correction" | Fixed: new key `lens correction` behind `AdjustText.stepName(_:)`; the other three steps use their group titles. Both lines use it; the old `title(step)` helper and the old strings ("can't be rendered on this Mac", "so it is not applied") are gone from the catalog and the code |
| D1 | Fixed in the code: `LookTableStore.install` now replaces a copy that doesn't parse and never one that does; the built-ins written at launch are only checked for existence (a deliberate exception, and `cube(for:)` rewrites an unreadable built-in), and `importFile` goes through the replacing path, so importing the same file repairs the photo. The guide's "import the table again (the same file gives the same table)" is therefore true for a gone copy and for a damaged one |
| D2 guide, Look-up tables | Fixed, as written, as its own paragraph; Presets sentence separate |
| D3 guide, Export and Scripting | Fixed, as written |
| D4, D5 | Dropped by the owner; nothing to do |

**New findings: none.** Two notes, no action:

- The guide says the copy is "gone" while the caption says "missing" for a
  gone or a damaged copy. Close enough for a case that is rare; I did not
  ask for more words.
- The two fixed strings that the person reads most, the caption and the
  export line, are now about 110 and 100 characters. Whether they wrap well
  is still a manual check (M1, M4 below).

Verdict after recheck: **Pass.** What remains is for a person at the
bundled app.

### Hand checks for the owner (final list)

Each takes about a minute. Every launch uses `--library-root`; nothing here
needs VoiceOver or macOS 15 or 26. Set up once: open a library with a photo
that has an imported look-up table applied, quit, delete that table's `.cube`
copy in the library's `LUTs` folder (the file named with a long hash) and the
preview cache, relaunch.

- **M1. Caption at two widths.** Select the photo, open the Adjust tab and the
  Effects heading. Under the Table menu there should be an orange triangle and
  the sentence naming the table. Drag the inspector to its narrowest and its
  widest: the sentence wraps to two or three lines and never clips, and the
  Browse button, when it moves under the menu, stays above the caption. Glance
  at Light and Dark.
- **M2. It goes away.** The caption disappears when you set Intensity to 0,
  when you turn the Look-Up Table group off, when you choose None or another
  table, and when you select another photo. Turn them back to check it
  returns.
- **M3. No flicker.** With the photo still missing its table, hover several
  entries in the Table menu and drag Intensity: the caption must not blink.
- **M4. Import again.** In the Look-Up Table browser choose Import…, import the
  same `.cube` file. The caption disappears and the photo shows the look at
  once, without relaunching. Then do it once more with a damaged copy: replace
  the copy's contents with a few lines of text, relaunch, confirm the caption
  appears, import the same file again, confirm it goes.
- **M5. Export line.** Select the missing-table photo and one ordinary photo,
  Export to a scratch folder. Open Activity: the line for the missing-table
  photo reads `<file name>: its look-up table “<table>” is missing from the
  library. Import it again, or choose another table.` and wraps cleanly in
  the popover. The ordinary photo is in the folder; the other is not, and no
  `.partial` file is left.
- **M6. Publish line.** Publish the same two photos to an Immich server you
  trust (or the fake one). The results say `not published: its look-up table
  “<table>” is missing from the library. Import it again, or choose another
  table.` for that photo only.
- **M7. Effects collapsed.** Collapse the Effects heading on the missing-table
  photo: nothing signals the fault there. Confirm you accept that under the
  "inspector only" ruling.
- **M8. Grid cost.** With three or four photos in a folder that all use the
  missing table, scroll the grid up and down: it should not stutter. (The
  photos render again each time they scroll into view; accepted limit.)
- **M9. Table menu title.** The Table menu still shows the missing table's name
  and no entry has a check mark. Does it read as "chosen but missing" next to
  the caption?
