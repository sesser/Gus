# Publishing: Immich share links and Copy Link: design review

Reviewer: apple-ui-designer. Date: 2026-11-30. Issue: #297. Tier: hard.
Branch `feature/publish-share-links` at 63e3c9e, against [design.md](design.md) (S1 to S15,
§15 rulings), the PRD's UI-bearing criteria and the HIG.

**How this was reviewed.** I have no shell, so I did not run the bundle. I read
`ShareLinkViews.swift`, `PublishSheet.swift`, `PublishResultsSheet.swift`,
`PublishText.swift`, `PublishModel.swift` (the link parts), `ShareLinks.swift` (the form,
the run rules, the maker), `PublishJob.swift`'s link step, `LibraryCommands.swift`,
`LibraryMenuContext.swift`, `ActivityToolbarItem.swift`, `ServerText.swift`'s key
captions, the added catalog keys and the user guide's new text, and relied on
status.md's "Scripted checks" (A, B, C) for what the running bundle showed. "Pass" below
means the code and the engineer's scripted evidence agree with the design; it is not a
screen I saw. What only a person can see is in the manual checks.

## Verdict

**Pass with findings; nothing blocks sign-off on the design's terms, but F1 to F3 should
be fixed first.** The structure is the one designed: one shared control view for the
sheet and the Create Share Link page, system controls only, nothing custom, the section
after Album, the results section first, no Copy Link on Activity, every end state with its
own words, and no address, key or password in any text, hint or label. F3 is the one
that matters: after a failed Create Link on the page the password is gone, and the next
Return makes a public link without it. Rulings on DQ1 and DQ2 are in design.md §16.

## Design requirements

| Req | Result | Notes |
|---|---|---|
| S1 section after Album, before Stacking | Pass | `PublishForm`: album, `ShareLinkSection`, stacking, files |
| S2 checkbox, off at every opening; off state is one row and a caption | Pass | `begin()` and `start()` call `reset()`; the off caption is `shareLinkOffCaption` |
| S3 order: permission gap, exposure, earlier-links note, warning, Show metadata, Allow download, Expires, Password, Confirm | Pass | `ShareLinkControls`; the gap sits above the exposure as §3 says |
| S4 download indented, unchecked and dimmed with its reason, cleared and not restored | Pass | `padding(.leading, 16)`, `.disabled`, caption and hint; the form's `didSet`s clear it |
| S5 exposure by album, live | Pass | `ShareLinkExposure`, new album named and unnamed, none; note only for an existing album |
| S6 missing `sharedLink.create` under the option, Publish dimmed, Server section line | Pass | `Missing.shareLink` joins `isEmpty`; asked only with the option on |
| S7 secure fields, confirmation, mismatch, Publish dimmed, never remembered | Pass | `SecureField`s with `.textContentType(nil)`; confirmation only while Password is not empty; `passwordIssue` feeds `canPublish` and its hint |
| S8 remembers Show metadata and Allow download only | Pass | `PublishChoices` keys, saved only by a run with the option on |
| S9 Activity "Making the share link…", spinner, Stop | Pass | `.linking` is indeterminate in `ActivityToolbarItem` |
| S10 Copy Link in results and File menu only | Pass | File ▸ Copy Share Link directly after Publish Results…; no Activity action |
| S11 host only; "Copied" for two seconds | Pass | `address.host`; `Label(copied, systemImage: "checkmark")`; "Link copied" announced |
| S12 link kept with its run, shown again unchanged | Pass | `PublishRun.linkAttempts`; `copiedLink` reset on appear |
| S13 every end state has its words | Pass | made, local, not made with reason, may exist, nothing finished, stopped; Activity row is a warning for not made and may exist only. R16-2 covers the one case the design left out |
| S14 one Create Link… command and page | Pass with F3 | page is a page of the results sheet; Cancel/Esc and default Create Link; title variants by offer |
| S15 nothing elsewhere | Pass | no Settings, toolbar, context menu, importer or `photocli` change |
| §3 key captions | Pass | both hosts carry **A share link also needs sharedLink.create.** |
| §6.2 captions: opens, gap, kept until quit, local-only line | Pass with F2 | |
| §8 hints and announcements | Pass | permission gap and mismatch are `AnnouncedIssue`s and the control's hint; Copy Link hint |
| §9 strings | Pass with F1 | all 60 keys present, counts have plural variations, none names the product, a key or a link. One line changes by R16-1 |
| Typography, color, motion | Pass | 11 pt captions via the house `Caption`, no new color, no glass, no custom chrome; Reduce Motion honored for the scroll |
| User guide terms | Pass with F4 | **Share Link**, **Create share link**, **Show metadata**, **Allow download**, **Expires**, **Password**, **Copy Link**, **Create Link…**, **Create Another Link…**, **Create Link for ‹n› More Photos…**, **File ▸ Copy Share Link** all match the UI |

UI-bearing criteria: AC6, AC8, AC12, AC13, AC21, AC22, AC25 pass on the code and the
scripted evidence; AC10 and AC20's UI side (no address, key or password in any text, hint,
tooltip, accessibility label or debug print) passes on the read: the only place the
address is read out is `ShareLinkAddress.revealed`, called once, from `copy(_:)`.

## Findings for the engineer

**F1 (Should). Apply R16-1.** In `PublishText.createLinkCovers`, the photos case reads
**This link opens the ‹n› photos of this run that are on the server.** (one new catalog
key with plural variations; replace the old key, do not leave it unused). Reason in
design.md §16.

**F2 (Should). The "didn't finish" count is too high when a photo was left alone.**
`PublishRun.gap(of:)` counts `items.count` minus the photos in the link. `items` also holds
photos the run left alone (already there but in the server's trash, hidden or unreadable;
`item.alreadyThere != nil`), and `linkablePhotos` excludes them. A run with one such photo
says "1 photo that didn't finish isn't in the album, so it isn't in the link. Retry Failed
adds it to the album", which is false: Retry Failed does nothing with it, and the results
list it under "Already There, Nothing Else Done". Count only the photos that failed or are
unfinished (`hasFailed || isUnfinished`), and add a test with an already-there photo in
the trash. Check the album case and the individual case.

**F3 (Should). Apply R16-3: the Create Share Link page keeps the password until the
attempt is made.** In `PublishModel.createLink()` the password is cleared before the
connection check. After any failure the page shows empty password fields with Create Link
still the default button, so the next Return makes a public link without the password the
person chose; after a lost answer the same press makes a second public link. Per design.md
§16: clear both fields only when the attempt is made (and on Cancel and sheet close); keep
them for a failure with an answer or a failed check; for a lost answer, close the page so
the results show the "may have been made" text and **Create Another Link…**. Test: a 500
then a second press sends the typed password; a lost answer closes the page and the
reopened page has no password.

**F4 (Should). The user guide's Share links paragraph.** It says the link covers "the
photos this run put on the server"; use the R16-1 wording ("the photos of this run that
are on the server"), because photos the server already had are in it. Also add: Create
Link… is offered after a create that got an answer and failed (the results say **No share
link was made.** with the server's reason); it is offered only for a run that had **Create
share link** on; Activity says **Making the share link…** while it is made; and the
results' line **It isn't encrypted: its address starts with http://.** shows when Immich's
external domain is plain http (R16-2).

## Improvements (judgment, not violations)

- **I1. Scroll anchor.** `proxy.scrollTo(anchor, anchor: .top)` always scrolls, even when
  the section is already in view, and it puts the checkbox row at the top so the **Share
  Link** section title is hidden. Prefer scrolling only if the new rows would be below the
  fold, or anchor so the title stays visible. Judgment; M3 shows how it feels.
- **I2. The page repeats itself.** For an album link the page's top line (**This link opens
  the album “‹name›”.**) and the exposure text under it (**The link opens the album
  “‹name›”: every photo in it…**) say the same thing twice. The top line is the cheaper
  one to drop for an album; keep the count line for photos.
- **I3. "Copied" changes the button's width.** "Copy Link" to "Copied" with a check mark
  may shift the row's label. If M5 shows it, give the button a fixed minimum width. Not
  worth code before then.

## What's working

One `ShareLinkControls` for the sheet and the page, so the two cannot drift. The host-only
row with Copy Link in a `LabeledContent`. The password type that prints without its text,
and the debug commands that print only "present". Copy Link not being the sheet's default.
The Activity row carrying the end state without any address and without a button. Download
shown as dependent by indentation, dimming and a caption. The permission gap above the
exposure text, announced, and repeated as the checkbox's hint. A server-check failure on
the page named in place rather than as an alert.

## Manual checks (for a person, in the bundle)

Build with `Scripts/build-app.sh`, run with `--library-root` on a scratch library
(`photobench`) and a fake or throwaway Immich. These are design.md §14's checks plus
what the review added.

- **M1** (design §4.3): with a password typed in the publish sheet and on the Create Share
  Link page, macOS offers nothing on focus, typing or pressing Publish: no saved password,
  no strong password, no offer to save to the Keychain.
- **M2** (design §6.3): paste a copied link into Notes or Messages (it must paste); in a
  clipboard manager, if one is installed, the link should not be kept; with Universal
  Clipboard on, it pastes on another device (R16-5).
- **M3** (design §8): the publish sheet at its smallest height, option on, keyboard only
  from **Create share link** to **Publish** (Allow download skipped while dimmed). Turn
  the option on with Reduce Motion off and on: the section is scrolled into view with no
  animation under Reduce Motion, and no jump when it was already in view (I1).
- **M4** (AC17, the owner's): throwaway Immich 3.2.0 and 3.4.2; an album link and a link
  to photos opened signed out, without the key; metadata and download honored; an album
  link showing a photo added after it was made (design §11: if it does, the album exposure
  text gains "and any added later").
- **M5**: Allow download reads as dependent on Show metadata without its caption (by eye);
  Copy Link reads **Copied** with a check mark for two seconds and the row does not shift
  (I3).
- **M6**: the results sheet with a link and several lists (Failed, Not Finished) at its
  ideal height: the Share Link section is first and the sheet scrolls; Done stays
  visible. The Create Share Link page with a password and confirmation typed and a
  mismatch showing: Cancel and Create Link stay visible.
- **M7**: the Activity row for a run with a link, and for a local-network link (the
  longest line), at the popover's width: nothing truncated, **Show Results…** still the
  one action.
- **M8** (after F3): fail a create on the page (fake server 500), confirm the password
  fields still hold what was typed, press Create Link again, and see the server's link
  carry a password. Then lose an answer and see the page close to the results.

## Requirements issues

None. R16-1 to R16-3 change wording and the page's failure behavior inside the PRD's
R12, R13, R15 and R18; none changes scope. RI-E1 (the external domain read) is
informational and the product manager's to note in R17.

## Summary for the issue (first pass)

Model: claude-sonnet-5-5 · tier: hard
Design review: pass with findings, none blocking the design; F1 to F4 first (the Create Share Link page loses the password after a failed create, so a repeat press makes a public link without it; one wrong "didn't finish" count; one string; the user guide).
Ruled DQ1 (reword to "…the ‹n› photos of this run that are on the server.") and DQ2 (keep as built) and added R16-3 in design.md §16.
Open: F1 to F4 to the engineer; manual checks M1 to M8 for a person (M4 is AC17).
Not run: I have no shell; the review is code, strings, guide and status.md's scripted checks.
File: docs/features/publish-share-links/review.md

---

# Second pass: the fixes confirmed (2026-11-30)

Reviewer: apple-ui-designer. Branch `feature/publish-share-links` at 3d285ba.

**How this was reviewed.** Again no shell and no bundle run. I read `ShareLinkCreations.swift`
(new), the share-link parts of `ShareLinks.swift` (`gap(of:)`, `nothingToLink`,
`createLinkOffer`, `shownLinkAttempts`, `linkWarns`), `ShareLinkViews.swift`,
`PublishResultsSheet.swift`, `PublishModel.swift` (retry refusal, `createLink`,
`closeLinkPage`), `PublishText.swift`, the catalog keys, the new tests in
`ShareLinkTests.swift` (`failureKeepsPassword`, `lostAnswerCloses`, `closeWhileMaking`) and
the user guide, and took status.md's scripted checks D, E and F as what the bundle showed.
"Pass" means code, tests and that evidence agree with the design.

## Verdict

**F1 to F4 are closed. R16-4 and R16-6 were built as ruled. Nothing blocks sign-off on the
design's terms.** One new finding, F5, applies the ruling on DQ3 (R16-7); it is a small
change in two text rules and has no effect on the rest. The manual checks below are what
remains for a person.

## F1 to F4

| Finding | Result | Evidence |
|---|---|---|
| F1 (R16-1 wording) | Closed | `createLinkCovers` reads **This link opens the ‹n› photos of this run that are on the server.**; the catalog key has the plural variations ("…the 1 photo of this run that is on the server."); the old "This link covers…" key is gone from the source and the catalog; the album line and the "didn't finish" captions are unchanged as ruled |
| F2 (gap count) | Closed | `gap(of:)` counts `needsRetry` photos not in the link, so a photo left alone as already there no longer counts; `gapLeavesOutAlreadyThere` (album and individual: no gap) and `gapCountsFailedBesideAlreadyThere` (a failed upload beside one: 1) cover both kinds |
| F3 (R16-3 password kept) | Closed | `ShareLinkCreations.begin()` copies the password into the ticket and leaves the form as typed; `finish` closes the page only for a made link or a lost answer and leaves a failure (answered refusal, failed check, missing permission) on the page with the fields as typed; Cancel, Close, Esc and the sheet closing drop the page and so the fields; a reopened page starts empty. `failureKeepsPassword` and `lostAnswerCloses` pin it, and script D shows the dots still in the field and the server's link carrying the password |
| F4 (user guide) | Closed | the Share links paragraphs use the R16-1 wording; say Activity shows **Making the share link…**; say **Create Link…** follows an answered refusal and only for a run that had **Create share link** on; say the results show **It isn't encrypted: its address starts with http://.** for a plain-http external domain; and add R16-4's sentence, the 502 and 504 case (code review C1), the page's keep-the-password behavior and R16-6's Close and Making row. The terms match the UI (**Close**, **Making the share link…**, **A share link is being made.**, **Create Link for ‹n› More Photos…**) |

## R16-4 and R16-6 as built

| Ruling | Result | Notes |
|---|---|---|
| R16-4: album run, photos on the server, none filed | Pass | `ShareLinkOutcome.nothingFiled` from `nothingToLink` (album run, a photo `isAccepted`, `linkablePhotos` empty), one key, **No share link was made: no photo was added to the album.**, in Activity and the results; no **Create Link…** until a photo is filed; `linkWarns` false so the row warns through its counts; "no photo was published" kept for a run where nothing reached the server. Script F shows it |
| R16-6: the Making row | Pass | while the run is in `making`, the results' Share Link section shows a small spinner and **Making the share link…** (combined into one accessibility element) in place of **Create Link…**; the page will not open for the run (`open` refuses) and `begin()` refuses a second press |
| R16-6: Retry Failed's caption | Pass | `RetryRefusal.makingLink` is checked before the server lookup; Retry Failed is dimmed with **A share link is being made.** by the existing refusal path, and `retry` and `createLink` refuse each other |
| R16-6: Close while making | Pass | the page's dismissing button reads **Close** when `dismissCloses` (state `making`), Esc runs the same `closeLinkPage()`, the page's controls are disabled while making, and closing clears the form while the run stays making; the sheet closing does the same through `onDisappear`. The answer is appended to its run whether or not the page is open (`closeWhileMaking`, script E), and the page closes on a made link and a lost answer and stays on a failure |

## F5 (Should). Apply R16-7, the ruling on DQ3

Ruled in design.md §16 as **R16-7**: option (b), with one refinement. After a Retry Failed
that has ended, and while **Create Link…** is offered, the three "never tried" sentences
(**…publishing was stopped.**, **…no photo was published.**, **…no photo was added to the
album.**) are left out of the results' Share Link section and out of the retry's Activity
message. A made link, **No share link was made.** with the server's reason, and **A share
link may have been made…** stay in both places: they are still true, and the last is the
only prompt to check Immich. The engineer's reading dropped the link line from every retry
message; that would silence the may-have-been-made prompt, so do not do it. Before any
retry, and after a retry that leaves no **Create Link…**, the three sentences stay, because
they then explain why there is no link or no button. Tests are listed in R16-7. Add one
sentence to the user guide's Share links paragraph: after **Retry Failed**, the results show
only **Create Link…** where they had said no photo was published, stopped, or added.

## Improvements (judgment, none required)

I1 to I3 from the first pass stand, unchanged and not built; M3 and M5 below decide whether
they are worth it.

- **I4. A dead branch.** `ShareLinkResultsSection` shows **Making the share link…** as a
  caption when `run.linkAttempts.isEmpty` and again as the spinner row when the run is in
  `making`. A run with the option on always records an attempt when it ends (the comment
  says so), so the two cannot both show today. If that ever stops being true the section
  would say it twice; dropping the first branch is safer than keeping an unreachable one.

## What's working (added)

The Making row and the Retry Failed caption say the same thing in two places, which is the
right redundancy: the row is where the person looked for **Create Link…**, the caption is
where they looked for **Retry Failed**. The page keeping the typed password after a failure
is the behavior a person expects from any form that is refused. **Close** over **Cancel**
promises only what the button does.

## Manual checks (for a person, in the bundle)

M1 to M8 above still stand and none was run by me. M8 now covers F3 and R16-3 (fail a create
on the page with the fake server's 500, see the fields hold what was typed, press **Create
Link**, and see the link carry the password; lose an answer and see the page close). Added:

- **M9** (R16-6): with the fake server's held answer (`import server fake fault holdlink on`
  in the debug script, or a slow real server), press **Create Link**: the page shows the
  spinner, **Making the share link…** and a **Close** button, and the controls are dimmed.
  Press Esc and then Done, and reopen **Publish Results…**: the Share Link section shows the
  spinner row, **Retry Failed** is dimmed with **A share link is being made.**, and the two
  lines do not read as a repeat of each other or truncate at the sheet's width. Release the
  answer: the link appears without reopening. With the keyboard only, Tab reaches **Close** and Esc
  triggers it.
- **M10** (R16-4 and R16-7, after F5): a new album whose album create is refused; the
  results say **…no photo was added to the album.** with no **Create Link…**; after **Retry
  Failed** files the photos, the results show **Create Link…** alone, and the Activity
  message for the retry has no link line. Repeat with a run that was stopped with some
  photos finished: before a retry the results say publishing was stopped and offer **Create
  Link…**; after one, only the button.

## Requirements issues

None. R16-7 changes wording rules for one state inside the PRD's R12, R13 and R15; no scope
change.

## Summary for the issue

Model: claude-sonnet-5-5 · tier: hard
Design review, second pass: F1 to F4 confirmed closed; R16-4 (no photo added to the album) and R16-6 (Making row, Retry Failed caption, Close while making) built as ruled. Read from code, tests, guide and status.md's scripted checks D to F; no shell, bundle not run by me.
Ruled DQ3 as R16-7 in design.md §16: option (b) refined; after a Retry Failed that leaves Create Link… offered, drop the three "never tried" sentences from the results and the retry's Activity message, keep made, not made with reason, and may have been made. New finding F5 (Should) applies it.
Open: F5 to the engineer; manual checks M1 to M10 for a person (M4 is AC17).
File: docs/features/publish-share-links/review.md

---

# Third pass: F5 and I4 confirmed (2026-11-30)

Reviewer: apple-ui-designer. Branch `feature/publish-share-links` at 9bf6150.

**How this was reviewed.** No shell, no bundle run. I read `ShareLinks.swift`
(`ShareLinkOutcome.neverTried`, `shownLinkAttempts`, `hidesNeverTried`,
`activityLinkAttempt`, `createLinkOffer`), `PublishJob.swift` (where `hasBeenRetried` is set),
`PublishRun.swift`, `PublishText.activityLinkLine` and `activityLines`, `PublishModel.finish`
and `retry`, `ShareLinkViews.swift`, the suite `Share link after Retry Failed` and the user
guide's Share links paragraphs, and took status.md's scripted checks F again and G as what the
bundle showed.

## Verdict

**F5 and I4 are closed. Nothing blocks sign-off on the design's terms.** The two choices the
engineer recorded are acceptable. What is left is for a person: M1 to M11.

## F5 against R16-7

| R16-7 requirement | Result | Evidence |
|---|---|---|
| The three never-tried sentences leave the results' Share Link section after a retry that has ended, while Create Link… is offered | Pass | `hidesNeverTried = hasBeenRetried && createLinkOffer != nil`; `shownLinkAttempts` drops `neverTried` outcomes (`.stopped`, `.nothingFinished`, `.nothingFiled`) when it is true. The button then stands alone under the section title |
| The retry's Activity message has no link line for them | Pass | `activityLinkLine` reads `activityLinkAttempt`, which returns nil for a stale never-tried first attempt; `finish` builds the message from `activityLines` at the retry's end |
| Made link, **No share link was made.** with the reason, and **may have been made** stay in both places | Pass | `neverTried` is false for `.made`, `.notMade`, `.mayExist`; `activityLinkAttempt` returns the attempt unchanged; `answeredAttemptsStay` asserts results and Activity for a 500 and for a lost answer. I checked the one thing the ruling cared about most: a retry does not silence the may-have-been-made line |
| Before any retry, and after a retry that leaves no Create Link…, the sentences stay | Pass | `hasBeenRetried` false, or `createLinkOffer == nil`; `album()` asserts both states, `individual()` the first |
| A retry stopped before it started on a photo does not count | Pass | `retry` returns nil when `calledOff`, and the flag is set only `!calledOff`; `individual()` asserts the run is unchanged |
| Album and individual runs; no new string | Pass | `album()` (`.nothingFiled`) and `individual()` (`.stopped`) both hide after a retry; no catalog key was added |
| User guide sentence | Pass | "Once a **Retry Failed** has ended with **Create Link…** offered, the results show only that button where they had said publishing was stopped, no photo was published or no photo was added to the album, and Activity drops that line; a link that may have been made, or a refusal with the server's reason, is still shown." Terms match the UI |

One more thing I checked, because the rule is computed rather than stored: `shownLinkAttempts`
is evaluated live, so once a Create Link… covers every photo and `createLinkOffer` goes nil,
`hidesNeverTried` turns false. It does not bring the stale sentence back, because the filter
shows only made links, may-exist attempts and the newest attempt, and the old never-tried
attempt is none of those once a newer one exists. Pass.

## I4

Closed. `ShareLinkResultsSection` has no `linkAttempts.isEmpty` caption; **Making the share
link…** is shown only by the `isMakingLink` row, which replaces Create Link… (R16-6).

## The engineer's two choices

1. **A retry stopped by its server check doesn't count as a retry: acceptable.** It also fits
   the ruling's reason. R16-7 hides the sentences because the results' counts and the sentence
   disagree; a retry that stopped at its check uploaded and filed nothing, so the counts
   haven't moved and the sentence is still the true explanation of why there is no link.
   Showing it again is the right thing. The retry's own Activity message says the check failed,
   and the old sentence is true beside it. One consequence the ruling did not spell out and
   that is fine: such a run can have both a check-failure stop line and the old link line in
   its Activity message.
2. **After "publishing was stopped", a retry, and a Create Link… that covers every photo,
   Activity still describes the first attempt: acceptable.** Activity's message is a record
   posted when the run or its retry ended; the retry's own message already left the stale
   sentence out (F5), and the link made afterwards is shown in the results, where the person
   copies it. Rewriting an Activity entry afterwards would make the log say things it did not
   say at the time, and R16-7 asked for nothing there. I read the code to be sure the entry is
   not recomputed: the results sheet recomputes only the first count line (`PublishResultsSheet`),
   never the link line, so no stale sentence can come back through that route. Judgment, not
   an HIG rule.

## A Share Link section holding only Create Link…

The engineer's question. By the HIG, a button in a grouped form needs its section to say what
it is for, and the title **Share Link** does that; the button's own title (**Create Link…**,
with the ellipsis for the page it opens) says what it does. A lone button row under a section
header is the standard shape for a grouped form's action (Settings panes use it), so I do not
expect it to read as stray. What can make it look stray is placement, not presence: if the
button sits flush left under a header while the sections above hold labeled rows, it may look
orphaned. That is a matter of how it looks, so it is M11, and I have not asked for a change.
If M11 fails, the fix is to put the button in a `LabeledContent` row with a one-line caption
("Make a link to the photos on the server." or similar), which needs a new string and a
ruling from me, not a guess.

## Findings

None. F5 and I4 closed.

## Manual checks for a person, final list

Build with `Scripts/build-app.sh`, run with `--library-root` on a scratch library from
`photobench` and a fake or throwaway Immich. M1 to M10 are as written in the first and
second passes; none has been run by me. In short:

- **M1** No system password offers (saved, strong, save to Keychain) on the publish sheet and
  the Create Share Link page.
- **M2** The copied link pastes in Notes or Messages; a clipboard manager does not keep it; with
  Universal Clipboard on it pastes on another device.
- **M3** The sheet at its smallest height, option on, keyboard only from **Create share link**
  to **Publish**; the section scrolls into view, with no animation under Reduce Motion and no
  jump when already in view (I1).
- **M4** (AC17, the owner's) Immich 3.2.0 and 3.4.2: album link and photos link opened signed
  out, without the key; metadata and download honored; whether an album link shows a photo
  added later.
- **M5** Allow download reads as dependent without its caption; Copy Link reads **Copied** with
  a check mark for two seconds and the row does not shift (I3).
- **M6** Results sheet with a link and several lists at its ideal height: the Share Link section
  first, Done visible; the page with a mismatch showing keeps Cancel and Create Link visible.
- **M7** The Activity row for a run with a link and for a local-network link, at the popover's
  width: nothing truncated, **Show Results…** the one action.
- **M8** A create refused on the page (fake 500): the fields keep what was typed, a second
  **Create Link** sends the password; a lost answer closes the page to the results.
- **M9** The held answer (`import server fake fault holdlink on`): the page shows the spinner,
  **Making the share link…** and **Close**, controls dimmed; after Esc and Done, the results'
  Share Link section shows the spinner row and **Retry Failed** is dimmed with **A share link
  is being made.**; the two lines do not read as a repeat or truncate; releasing the answer
  shows the link without reopening; Tab reaches **Close** and Esc triggers it.
- **M10** (R16-4, R16-7) A new album whose album create is refused: **…no photo was added to
  the album.**, no Create Link…; after Retry Failed files the photos, **Create Link…** alone and
  no link line in the retry's Activity message. A run stopped with some photos finished: before
  a retry, **…publishing was stopped.** with **Create Link…**; after one, the button alone.
  Also, a run whose own create was lost (may have been made): after a Retry Failed the results
  and Activity still say a link may have been made.
- **M11** (new, judgment) The results' Share Link section holding only **Create Link…**, as in
  M10: by eye, it reads as the section's action and not as a stray button (alignment against
  the rows above, spacing under the header), in Light and Dark.

## Summary for the issue

Model: claude-sonnet-5-5 · tier: hard
Design review, third pass: F5 (R16-7) and I4 confirmed closed from the code, tests (`Share link after Retry Failed`), user guide and status.md's scripted checks F and G; no shell, bundle not run by me. May-have-been-made and the server's reason stay after a retry, as ruled.
Engineer's two choices acceptable: a retry stopped by its server check isn't a retry (the counts did not move, so the old sentence is still true); Activity keeps describing the first attempt after a later Create Link… (it is a record, not recomputed).
Lone Create Link… in a Share Link section: not a violation; a person judges its look (M11).
Open: no findings; manual checks M1 to M11 for a person (M4 is AC17).
File: docs/features/publish-share-links/review.md
