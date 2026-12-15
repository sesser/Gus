# Wording review: a failed save (#399)

Reviewer: apple-ui-designer. Scope: the two new Activity strings, the row
title, the reason line and the changed paragraph of `docs/USER_GUIDE.md`
(Activity). Text only; no layout, no source, catalog or guide edits made here.
Bug fix, so there is no `design.md`: reviewed against the owner's ruling
(2026-12-15: keep the Activity warning, no alert, clearer text saying the
change was not saved, the photos are back to their saved values, undo history
was cleared), the Bug section of `status.md` and the HIG.

Read: `status.md`, `Sources/PhotoApp/Model/SaveFailureText.swift`,
`LibraryModel.swift` (`persist`, `saveFailed`, `finishRestore`),
`ActivityTitle.swift`, `DuplicateActions.swift`, the new entries and their
neighbours in `Localizable.xcstrings`, and the guide's Activity section and
History section. I could not run `git diff` in this session (no shell); I read
the files at the branch head instead.

## Verdict

The structure is right: it says what happened, what state things are in, and
what was lost, with no blame and no alert (HIG, Alerts: don't interrupt for
what the person can't act on; Writing: say what happened plainly). Two things
should change before sign-off: "undo history" collides with the History panel
(D1), and the row title is read from the wrong place for a failed undo or redo
and for fast bursts (D2). The rest is optional.

## Findings

**D1 (should change). "Undo history" is ambiguous in this app: use the menu
items' own names.** The app has a **History** panel (guide, History; the Info
tab's revision is bumped in `finishRestore`) that lists a photo's saved edits.
"Undo history was cleared", on a warning that also says photos went back to
saved values, can read as "the History panel was wiped". It wasn't, and that
panel is the person's way to see what is saved. The guide's own precedent
(line 750) names the menu: "empties Edit ▸ Undo". The rule served: Consistency
(the term in the warning is the term on the menu) and plain consequence. The
owner's ruling fixes the meaning, not the exact words ("undo history"), so
this is a wording refinement, not a reversal. Final text, replacing both:

- One: `The change couldn't be saved. Photos are back to their saved values, and Undo and Redo were cleared.`
- Several: `%lld changes couldn't be saved. Photos are back to their saved values, and Undo and Redo were cleared.`

If the owner prefers to keep "undo history", the fallback is harmless but D1's
risk stays; then say so in the guide next to History (see D6).

**D2 (should change). The row title is not reliably the failed step's name.**
`saveFailed` reads `undoManager.undoActionName` when the failure arrives, not
when the write was queued. Two cases give a wrong title:

- The failed write was an Undo or Redo. The step it belongs to is on the
  opposite stack, so the title names the next-older step (or none, and the row
  says "Save Changes"). "Add Keyword" over a message about a rating is worse
  than no name.
- Fast culling: the write fails after later steps were registered (the chain
  lags the UI), so the top of the stack is a newer step.

Simplest fix, and what I recommend: always title the row `Save Changes`
(`ActivityTitle.saveChanges`, already localized and already used for several).
The body already says what failed ("The change"), and a row named after the
wrong action misleads more than a generic one helps. The alternative, if the
engineer wants the name back, is to capture it in `persist`'s caller at
queue time and use it only when `!isUndoing && !isRedoing`; that touches every
caller, so I would not do it in a bug fix. Either way the title reads fine
with the body ("Save Changes" / "The change couldn't be saved. …").

**D3 (optional). Voice: "Your change" vs the catalog's impersonal voice, and
the singular and plural lines disagree with each other.** Neighbouring Activity
text is impersonal ("The key couldn't be saved", "The file couldn't be saved:
%@.", "%lld photos could not be written."), and the plural line has no "Your".
"The change couldn't be saved." is in the final text under D1; keeping "Your
change" is acceptable, but then the plural line would need "Your %lld changes",
which reads worse. Punctuation matches the neighbours: sentences end with a full stop,
contraction "couldn't" is used by this family of warnings (the catalog mixes
"couldn't" and "could not"; leave as is).

**D4 (optional, keep). "Photos are back to their saved values".** Keep
"Photos". Reasons: nearly every failing write is to photos; the owner's ruling
uses it; the sidebar items that also revert (an album or project rename, a
keyword) visibly change back, so the person sees what the sentence is about;
and a neutral sentence ("Everything is back to how it was last saved") is
vaguer for the common case (a rating or edit) than the specific one is wrong
for the rare case. This is judgment, not HIG policy. "Values" is slightly
technical, but it names ratings, flags, labels and edit settings together
better than "settings" does. The guide's paragraph already says "photos,
albums and keywords", so the guide covers the rest.

**D5 (optional, follow-up not in scope). The reason line.** Raw system reasons
are an accepted pattern here: Duplicate's failure shows
`error.localizedDescription` on a second line (`DuplicateActions.swift`),
export rows show `"\(name): \(reason)"`, and the audio-file reasons end in
`%@` with the system's text. The new row matches that (first line plain,
second line the reason, VoiceOver gets the first line). So nothing here must
change for this bug, and plain-wording the reason is not part of the owner's
ruling (which was about the first line). But "SQLite error 13: database or
disk is full" is the only warning in the app that names the storage engine
and says "database" where everything else says "library". If it is taken up
later, map only the two common result codes (both from GRDB's
`DatabaseError.resultCode`, including extended codes of the same primary) and
leave every other reason raw:

- `SQLITE_FULL`: `The disk the library is on is full.`
- `SQLITE_READONLY`: `The library's folder can't be written to.`

I would list this under **Not filed** (a one-line wording nicety with a clear
workaround, nothing in the app is wrong without it); the owner can promote it.
The reason also comes from the first failure only; fine for a burst, since one
cause (a full disk) normally explains all of them.

**D6 (should change). User guide paragraph.** Terms match the rest of the
guide except for these:

- "are emptied" vs the string: the string says "cleared" (D1). Use "cleared"
  in both, and name the menu items as the guide does elsewhere.
- "Changes saved after the failed one are kept" is ambiguous (kept in what
  sense; saved when?). The behaviour is that a change made after the failed
  one is still saved.
- "the library is the one to trust" is a figure of speech; plainer: "what the
  library holds is what counts".

Replacement paragraph (guide line 510):

```
Changes are saved to the library as you make them. If one can't be saved (the
disk is full, for example), what the library holds is what counts: photos,
albums and keywords go back to what was last saved, an open photo or video
shows its saved edits again, and **Edit ▸ Undo** and **Redo** are cleared,
since their steps may be about changes that never happened. The History panel
is not affected. Activity says so in one warning, with the reason, however
many changes failed in a row. A change made after the failed one is still
saved.
```

"The History panel is not affected" can be dropped if D1's final text is
taken (the sentence is there to keep the two terms apart); I'd keep it, one
short sentence, since the guide is where people look when a warning surprises
them. Check it is true before keeping it: the History panel reads the catalog
(`historyChanged()` in `finishRestore`), so it shows only what was saved.

**D7 (optional). Localization.** The plural string has no one/other variation
and the comment says the count is 2 or more. Counted strings elsewhere in the
catalog (`%lld photos could not be written.`) use plural variations. For
English this changes nothing, since "one" can't occur; for other languages
with more plural categories a single `%lld changes` form can be wrong.
Consistency with the neighbouring entries argues for a one/other variation
(other only is acceptable if there is no second locale planned).

## What's working

- First line is complete on its own and is what VoiceOver gets; the reason
  never has to be heard to understand the state.
- No alert and no blame; the warning is kept in Activity, with the triangle on
  the toolbar item (not color alone).
- "Save Changes" as the generic row title already exists and reads well
  with the body.
- One warning per burst, with a count, is the right amount of noise.
- Second-line reason follows the Duplicate precedent exactly.
- The product name does not appear in the strings, as the naming rules ask.

## Answers to the questions

1. Wording: right in structure; change "undo history" and "Your" (D1, D3).
   Final text under D1.
2. "Photos": keep (D4).
3. Raw reason: acceptable here, matches Duplicate and export warnings; plain
   words for disk full and read-only are a follow-up, not this bug (D5), text
   given there.
4. "Undo history was cleared" is clear about what happened but collides with
   the History panel (D1); the consequence is clearer as "Undo and Redo were
   cleared". The title as built can name the wrong step for an undo or redo
   and for lagging bursts; use "Save Changes" always (D2).
5. Guide: replace the paragraph (D6).

## Manual checks

None for wording. The status's own M-items (Info tab field after a failed
typed save, the row's two lines in the Activity popover) are for a person at
the bundle; the popover is glass and `snapshot` can't show it. Check that the
second line wraps and truncates sensibly with a long reason.

## Not filed

- Plain words for disk full and read-only reasons (D5): wording nicety,
  workaround is reading the raw line.
- Plural variation for the counted string (D7), unless a second locale is
  planned.
