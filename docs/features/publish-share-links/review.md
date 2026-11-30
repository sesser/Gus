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

## Summary for the issue

Model: claude-sonnet-5-5 · tier: hard
Design review: pass with findings, none blocking the design; F1 to F4 first (the Create Share Link page loses the password after a failed create, so a repeat press makes a public link without it; one wrong "didn't finish" count; one string; the user guide).
Ruled DQ1 (reword to "…the ‹n› photos of this run that are on the server.") and DQ2 (keep as built) and added R16-3 in design.md §16.
Open: F1 to F4 to the engineer; manual checks M1 to M8 for a person (M4 is AC17).
Not run: I have no shell; the review is code, strings, guide and status.md's scripted checks.
File: docs/features/publish-share-links/review.md
