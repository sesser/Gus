# Publish to Apple Photos: design review

Owner: apple-ui-designer. Date: 2026-12-03. Issue: #299.
Reviewed: branch `feature/publish-apple-photos` at a97e960, against
[design.md](design.md), the PRD (issue #299, approved 2026-12-03 with RI-1 to RI-3),
[status.md](status.md), the owner's remarks of 2026-12-03 and the HIG.

Read: `PublishSheet.swift`, `PhotoLibraryDestinationRows.swift`, `PublishResultsSheet.swift`,
`ActivityToolbarItem.swift`, `PublishModel.swift` (opening, choosing, access, request,
question, start), `PublishText.swift` (the whole Apple Photos extension and the shared
results text), the String Catalog entries, `Support/Info.plist`, and the user guide's
Apple Photos sections. I have no shell and did not run the app: everything below is
judged from source and strings, and what needs eyes is in the manual checks.

## Verdict

**Pass with changes.** The build follows the design closely: every string in the design's
tables is in the catalog verbatim, the sheet is built from system controls with no
custom chrome, access is read on choosing and asked only at Publish, and the user
guide uses the design's terms and carries every fact of §10. Nothing breaks a
platform convention or accessibility rule. Four findings go back to the engineer: one
answers the owner's remark about the header (F1), one is a wrong word on a shared
caption (F2), and two are small gaps I left in the design and now rule on (F3, F4).
One Requirements issue (RI-R1) is about which photos are asked about; it needs the product
manager, and the build matches the PRD as written either way.

## The owner's remarks

### "Remembering the last destination is fine as long as it's obvious which destination is selected."

Judged from source: the destination is shown in four places once the sheet is up (the
pop-up, whose title is the destination's name and which is the first row under the
header; the lines under it, which differ for a server and for Apple Photos; the Files
caption; and the Publish button's hint for the dimmed case). That is enough for a
person who looks at the form. It is not enough at the point that matters: the sheet now
opens on a destination the person did not choose this time, the header (the first thing
read, and what the Publish button repeats) says only **Publish 12 Photos**, and a
publish to Photos cannot be taken back by the app. The engineer's note is right.
Ruling, **F1** below: put the destination in the header's title.

### "Most people will have Immich or Apple Photos, probably not both."

Judged against the build, this holds the design up and changes nothing in it:

- **One destination only.** Immich only: the only server is preselected, as before, so
  the sheet is what it was apart from the label (and F1's title). Apple Photos only:
  nothing is saved, so Apple Photos is preselected, and **Add Server…** at the foot of
  the pop-up is the only trace of Immich. No empty state, no choice to make.
- **Both.** This is the case the remembered destination serves, and the case F1
  protects: the pop-up is the only thing that tells them apart, so the header should.
- **Pop-up order** (Apple Photos first, servers after): keep it. A person with one
  destination rarely opens the pop-up, and a fixed first item does not move as servers
  are added or removed. Judgment, not HIG.
- **Nothing to hide for a person without a server.** I considered hiding Apple Photos
  from an Immich-only person and Add Server… from an Apple-Photos-only person, and
  advise against it: both items are one row in a closed pop-up, and a preference to hide
  a destination would be a setting for a problem that costs nothing.

## Findings for the engineer

Most severe first. F1 is the owner's remark; the rest are small.

**F1. The header does not say where the photos go (owner remark; ruling).**
`PublishHeader` shows `PublishText.title(count)` ("Publish 12 Photos"), which is also the
button's label. Ruling:

- The header **title** names the destination: **Publish ‹n› Photos to Apple Photos**
  and **Publish ‹n› Photos to “‹server name›”** (curly quotes round a server's name, as
  every other Immich string does; none round Apple Photos, a product name).
- Plural variations as for the button (**Publish 1 Photo to Apple Photos**), one number
  in each, so the compiler's plural handling works (design §8).
- **No destination** (none chosen, the chosen server removed, the servers still
  loading): the plain **Publish ‹n› Photos**, as now. The title follows the pop-up at
  once, without waiting for a server's check.
- **The button stays** **Publish ‹n› Photos**: a verb and a count, and a server's name
  would make it grow and jump.
- One line, never wrapping. Fit a long server name into the width by shortening the name
  in the middle and keeping the words and the count whole, as the toolbar's status line
  does (`MiddleTruncation.fit`); the budget is the 560 pt sheet less 20 pt padding each
  side and the 44 pt thumbnail and its 12 pt gap, about 464 pt, measured in the title's
  13 pt semibold. `ToolbarMetrics.statusLine` is tied to the toolbar's width and font:
  use `MiddleTruncation` directly. The full name stays in the pop-up and the Activity
  title, so nothing is lost by the cut.
- The subtitle (**From ‹source›**) and the offline and HDR lines are unchanged.
- The debug script's text listing prints the title, so a check can see it for each
  destination.
- Why the title and not the subtitle: it is what the person reads first and the weight
  that says what the sheet does; it matches the Activity and results titles ("Publish to
  Apple Photos"); it is the cheapest change that makes the remembered choice safe.
  HIG area: Sheets and Alerts both lead with a title that names the task and its object;
  the HIG has no rule for naming a destination, so this is judgment (consistency
  principle: Activity, results and sheet then say the same thing).
- This is one more visible change to Immich's sheet than R16 and RI-2 list. It is the
  same kind (a label that follows from R1) and answers the owner's remark; the PRD's
  Revisions should record it (see "For the main session").

**F2. Retry Failed's caption says "uploaded" for an Apple Photos run.**
`PublishText.retryLeavesOut` (**Photos not yet uploaded when you stopped aren't
included.**) is shown for any run where `retryLeavesOutUnreached` is true, which includes
an Apple Photos run the person stopped. Photos are **added** there (design §5); "uploaded"
is Immich's word and is wrong with iCloud off. Fix: for `run.isPhotoLibrary` show
**Photos not yet added when you stopped aren't included.** (new catalog entry).
HIG area: Writing, plain words that match what happens. The rest of the shared results
text was checked for Immich wording that can reach a Photos run: the count lines, the
`failure` sentences and the retry refusals are guarded by what a Photos run can produce
(no "on the server" count is nonzero; **This server was removed.** and the address
refusal cannot arise) and read correctly.

**F3. Check Again shows nothing when the state has not changed.**
`PhotoLibraryAccessBlock`'s **Check Again** calls `readPhotoAccess()`, a synchronous read.
If the setting is still off the block stays exactly as it was, so the button looks
broken; Immich's **Check Again** has a spinner and a result, and the design's text
("clears the block if it has passed") left the unchanged case unsaid. Ruling: after a
Check Again that finds the same state, show one secondary 11 pt line beside the buttons,
**Still turned off.** (denied, and an unknown state) or **Still restricted.**
(restricted), and announce it (`AccessibilityText.announce`, medium). It stays until the
state changes or the sheet closes; the activation read (coming back from System Settings)
shows nothing, since the person pressed nothing. Two new catalog entries. HIG area:
feedback for a control's action; the person must be able to tell the press registered.

**F4. A dimmed Publish has no accessibility hint for Apple Photos.**
`publishHint` returns `startIssue` and the share-link and password hints, all empty for an
Apple Photos run, so Publish is dimmed by a denied or restricted state with no reason in
its hint (the pop-up's hint carries it, which is what design §9 asked for, but a person
on the button hears nothing). Fix: when `photoLibraryChosen` and access is denied or
restricted, the hint is `PublishText.photoLibraryAccessIssue(publish.photoAccess)` (no
new string). Since no VoiceOver check is asked of the owner, this is for the code.

### Improvements (judgment, not rules)

- **I1. The Destination section may read as four separate rows.** In a grouped `Form`
  each item of a `Section` is its own row, and macOS draws a hairline between rows. With
  Apple Photos chosen the section holds the pop-up, the caption, the iCloud line and the
  not-asked line as separate items (`PhotoLibraryDestinationRows` emits three views
  straight into the section). Immich's address, **Not encrypted** and check lines already
  sit this way, so this is the house pattern and not a defect; but three sentences about
  one destination chopped by hairlines read heavier than they are. If M10 shows
  that, wrap the caption, the iCloud line and the not-asked line in one
  `VStack(alignment: .leading, spacing: 6)` so they are one row; keep the access
  block as its own row. Decide after the check; no ruling needed.
- **I2. The toolbar title: keep it fixed.** See the next section.
- **I3. The denied block's wording against the Settings pane.** The detail says **Turn on
  Photos for this app**. With add-only access macOS's Photos pane offers choices (the
  names I expect are "Add Only", "Read and Write" and off), and I could not verify the
  current names. Check at M6 that "Turn on" still points at what the pane shows;
  if the pane's own words are different, the detail should use them. Unverified, label:
  judgment.

## The Activity toolbar title

The engineer asked whether the fixed **Publish to Apple Photos** clips in the capsule.
From source: the toolbar's status text is shown whole (`toolbarStatusText()`: one line,
`fixedSize`), and a server's title is fitted into `maxStatusTextWidth` = 260 pt in the
13 pt monospaced-digit system font. **Publish to Apple Photos** is 23 characters,
about 150 to 160 pt at that size, so it sits well inside the same 260 pt budget a long
server title is allowed to use, with the 100 pt progress bar and the 8 pt capsule
insets in the same item. I expect no clipping and **advise against a shorter toolbar
form**: the Activity popover, the results sheet and the toolbar then say the same words,
and a second form would be a string to localize for no gain. If M9 shows a clip in some
window width, the system's own toolbar overflow is the cause (the item moves into the
overflow menu), not the text, and the answer there is the window width, not the string.
The estimate is mine, not a measurement.

## User guide: terms and facts

Checked `docs/USER_GUIDE.md` (the Immich section's Destination wording, **Publishing to
Apple Photos**, **Publishing again to Apple Photos**, and the build section's
`SIGNING_IDENTITY`) against the UI and design §10.

- **Terms: pass.** Destination, Apple Photos, published before ("counted as published
  before"), Open System Settings…, Check Again, Copy Command, System Photo Library,
  Add Server…, Edit “‹name›”…, Skip, New Copy, Retry Failed, Stop, File ▸ Stop
  Publishing, Checking access to Photos…, Adding ‹n› of ‹total›, Stopping. Waiting for
  Photos to finish adding…, Publish to Apple Photos, Adding to Photos is turned off,
  Photos access is restricted on this Mac, Still off after you turned it on?: each is
  the UI's exact text.
- **Facts: pass.** All of §10's facts are there: add-only and when it is asked; never
  reads, changes or deletes, no album; every publish adds new photos; Skip or New Copy
  rests on the app's record and a deleted photo is still offered; the capture date at
  Copyright and contact only and at None; iCloud Photos; Photos decides which tags it
  shows; the stale grant and its command; the 10 s Stop bound with the second copy that
  may follow; a switched library not noticed.
- **To change with the findings:** F1 (the header's title is now the destination, one
  sentence under the sheet's description), F3 (**Check Again** says **Still turned
  off.** when nothing changed), and RI-R1 if it is ruled the other way (the guide's
  sentence "A photo edited since it was published isn't asked about; it is added as a new
  photo." is the one that would change).
- One sentence in the Immich bullet is long and now carries the Apple Photos
  clause ("the sheet chooses no other destination, not even Apple Photos"); it is
  accurate. No change asked.

## Design requirements

`pass` is from source and strings; "needs manual check" means it depends on how it
renders or on macOS.

| # | Requirement | Result |
|---|---|---|
| AP1 | Destination in the same pop-up, Apple Photos first, divider, servers by name, divider, Add Server… and Edit; no Edit for Apple Photos; command, menus, toolbar item, frame unchanged; tooltip reads **Publish the selected photos to Apple Photos or a server** | Pass. Menu and picker built as §3.1; the old tooltip is gone from the catalog |
| AP1 | Preselection: last destination; else only or first server; else Apple Photos; opening contacts nothing for Apple Photos | Pass (`PublishModel.open`). A remembered Apple Photos with no Photos destination (scripted launch) falls to the first server, as the design wants. Flash on opening: needs manual check (M11) |
| AP1 | A launch with no Photos destination lists no Apple Photos item | Pass (`publish.photoLibrary != nil`) |
| §3.1 | Chosen server removed: **None**, **This server was removed.**, Apple Photos not chosen by itself | Pass (`chosenServerWasRemoved`) |
| AP2 | Only Destination and Files for Apple Photos; hidden values kept and never applied; share link off on choosing | Pass (`PublishForm`, `choosePhotoLibrary`, `canPublishToPhotoLibrary`) |
| AP3 | Status read on choose, activation and Check Again, never a request; the request only at Publish, before records and the question | Pass (`readPhotoAccess`, `requestPhotoLibraryPublish` order); the PhotoKit read itself is P1 |
| AP4 | Denied and restricted: block (title, detail, buttons), Publish dimmed, route named; read again on activation and Check Again; announced | Pass, with F3 (no feedback when unchanged) and F4 (Publish's own hint) |
| AP4 | Not asked: info line; Publish enabled; authorized: nothing; unknown status: denied block | Pass (`PhotoLibraryDestinationRows`; the unknown-status mapping is in the adapter, unverified here: covered by `status.md`'s tests) |
| AP5 | Closed disclosure, command from the running bundle in `Text(verbatim:)` monospaced 11 pt with selection, **Copy Command** (**Copied** then back, **Command copied** announced), never in the catalog | Pass. Narrow-width layout: needs manual check (M1) |
| AP6 | **Open System Settings…** opens the Privacy ▸ Photos pane, else System Settings, no error | Pass in source (injectable opener, fallback). Lands correctly: needs manual check (M3) |
| AP7 | Files caption per level and the iCloud sentence, wording as §3.4 | Pass: all four captions and the base sentence match the table verbatim |
| §3.4 | Held time-zone string not shipped | Pass (absent from the catalog) |
| AP8 | Skip or New Copy alert: Skip default, titles and messages (1, n, all), no "in Photos" or "already there" | Pass: strings match §4 verbatim; plural variations present in the catalog. Which photos are asked about: RI-R1 |
| §3.5 | Order: Checking…, access (request only when never asked, **Waiting for permission…**, Cancel closes with nothing run), records and the question | Pass (`requestPhotoLibraryPublish`) |
| AP9 | Activity job title, **Checking access to Photos…**, **Adding n of total**, **Stopping. Waiting for Photos to finish adding…**, quit message | Pass (`photoLibraryDetail`, `photoLibraryJobTitle`, `photoLibraryQuitMessage`). Toolbar title clip: needs manual check (M9) |
| AP10 | Results: Run pop-up labels, stop lines, four stop titles with their extra lines, per-photo sentences | Pass in source; F2 for one shared caption. By eye: M7 |
| AP11 | Remembered per destination and the last destination; Skip not remembered | Pass (`photoLibraryChoicesKey`, `lastServerKey`; the question is built per run) |
| AP12 | Usage string; no read-write key | Pass: `NSPhotoLibraryAddUsageDescription` reads exactly §7's two sentences, no product name |
| §9 | Return and Esc as PE; announcements; no new colour, glass or motion; monospaced 11 pt | Pass; F4 for one hint. VoiceOver is not asked of the owner |
| §10 | The user guide's terms and facts | Pass (see above) |
| Owner remark | Obvious which destination is selected | Fail until F1; pass after it |
| Custom chrome | None; every control a system control | Pass: `Form`, `Menu`, `Picker`, `Button`, `DisclosureGroup`, `Label` |

## Requirements issues (for the product manager)

**RI-R1. Which published photos are asked about (answers status.md's RI-a; also
corrects my own design §4).** AC6 and design §4 say an edited photo is not asked about,
"the same digest rule as Immich". The engineer found the rule is not Immich's: Immich asks
about any photo that has a record for that server, and its digest only decides "already on
the server". For Apple Photos the build asks only when the record's picture digest equals
the photo's now. I wrote §4 on a misreading, so the miss is the design's, not the build's.
What matters beyond that:

- The digest (`PublishJob.pictureDigest`) covers the master, the edit stack, **the render
  settings** and the pipeline version. So the question is skipped not only for an edited
  photo but for an unedited one published again with different File Settings (another size
  or quality, a preset change). That is a likely thing to do ("publish them again, smaller")
  and it adds a second copy to the person's library with no question. The user guide says
  only "edited".
- A photo added to Photos cannot be removed by the app (add-only). The design's own
  principle for this alert was that the reflex answer adds nothing, because an add cannot
  be taken back; a rule that adds without asking in more cases leans the other way.
- Against asking about every recorded photo: an edited photo then gets the question, and
  Skip, the default, would leave out the person's new edit if they press Return without
  reading. The title says **published before**, the count is in it, and nothing is lost
  (Cancel and New Copy are one click), so I count that the smaller harm.

Recommendation (design judgment; the scope call is the product manager's and the
owner's): **ask about every photo that has an Apple Photos record, as Immich does**, and
say in the message that the photo may have been changed since: for the plural,
"Skip leaves them out. New Copy adds them to Apple Photos again as new photos, including
any you have changed since; nothing already in your library is replaced or deleted. The
app knows only that it published them before, not whether you have deleted them since."
(singular form to match). If the owner prefers the build's behavior, keep it and change
the guide to say "a photo whose edit or file settings changed since it was published".
Either way the PRD's "same as Immich" wording should say which. Not a blocker: nothing
else depends on it, and the build is correct against AC6 as written.

## For the main session

- Post the summary below on #299 as the design-review comment.
- F1 adds a visible change to Immich's sheet (the header's title) beyond what R16 and RI-2
  list; the product manager should note it in the PRD's Revisions on the next revision.
- Rulings F1, F3 and the F2 wording are recorded here; design.md §15 is untouched by this
  pass (my instructions were to edit nothing else). Say the word and I will copy the three
  rulings into design.md §15 as numbered sections, which is where the engineer cites them.

## Manual checks

For a person at the built bundle, in the order of the PRD's safety list (a second user
account with an empty Photos library and no iCloud, a macOS 27 VM, or the owner's own
library with a few synthetic photos). M1 to M8 are design §12's checks in the same order,
so QA can fold them; M9 to M14 are new. No VoiceOver and no macOS 15 or 26 checks.

- **M1.** Apple Photos chosen at the smallest window the sheet allows, in each state
  (not asked, denied, restricted, authorized): nothing clipped; the denied block's
  disclosure opens inside the form and scrolls into view; the command line wraps and
  **Copy Command** stays whole at the narrowest width, and **Copied** with its check
  does not push the command off.
- **M2.** Keyboard only, from ⌥⌘E to a finished run: Tab to Destination, choose Apple
  Photos, Publish; Space opens the disclosure; Return and Esc as ruled.
- **M3.** **Open System Settings…** lands on Privacy & Security ▸ Photos on this macOS, or
  on System Settings if the deep link fails, with no error shown (with P1).
- **M4.** The permission prompt's wording with the plist sentence inside it, read as a
  whole (with P1).
- **M5.** **Copy Command** pasted into Terminal clears the grant for the running bundle,
  and **Check Again** (or reopening the sheet) then shows not asked or authorized.
  Record whether the app had to be relaunched (with P2); if it did, the disclosure text
  needs a ruling.
- **M6.** A Don't Allow, then turning access on in System Settings and returning to the
  app: the denied block goes without any button pressed, and Publish works (with P1).
  Also read the block's **Turn on Photos for this app** against the words of the Photos
  pane (I3).
- **M7.** The Activity row, the Publish Results sheet and the quit alert for a real run,
  by eye, including an access stop made by revoking access mid-run if that can be done
  safely. Read the Retry Failed caption after a Stop (F2).
- **M8.** The Skip or New Copy alert and the Files caption at each level, read for tone;
  that **published before** reads naturally.
- **M9.** The Activity toolbar item during an Apple Photos run (rendering, adding,
  stopping), at the window's default and a narrow width, with a long and a short server
  name run beside it: the title is whole and not clipped in the capsule (the engineer's
  question).
- **M10.** How the Destination section renders with Apple Photos chosen: whether the
  caption, the iCloud line and the not-asked line read as one block or are chopped by
  hairlines (I1), and the sheet's height when switching between Apple Photos and a server
  (the form shrinks and grows; the sheet should settle without a jump that moves the
  pop-up away from the pointer).
- **M11.** Opening the sheet with Apple Photos remembered and servers saved: the form
  never flashes a server's address, **Checking “‹name›”…** or a server's check before it
  shows Apple Photos (the opening sets the destination after the servers load).
- **M12.** After F1: the header's title for Apple Photos, a short server, a very long
  server name (cut in the middle, words and count whole) and with no destination chosen;
  the Publish button still reads **Publish ‹n› Photos**.
- **M13.** After F3: with access still off, **Check Again** shows **Still turned off.**
  beside the buttons and the line goes when access is on or the sheet is closed;
  restricted shows **Still restricted.**
- **M14.** Light and dark appearance and Increase Contrast on the sheet with the denied
  block and the opened disclosure: the warning icon, the monospaced command and the
  secondary text stay legible (4.5:1 for the 11 pt secondary text is the floor).

## Second pass (2026-12-03)

Confirms review round 1 (status.md, tip f43ed41). Judged from source, the String
Catalog and the user guide; I have no shell and did not run the app or the tests, so
the engineer's debug-script results (R1 to R3) are taken from status.md and not
re-run. M12 and M13 stay as manual checks.

**Verdict: F1 to F4 confirmed fixed; RI-R1 ruled (below). No open design findings.**

| Finding | Result | What I read |
|---|---|---|
| F1 header names the destination | **Confirmed** | `PublishHeaderTitle.text(for:)`: Apple Photos gives `titleToApplePhotos`; a server gives `titleToServer` with the name fitted by `MiddleTruncation.fit` in the title's own 13 pt semibold font within `PublishSheetMetrics.titleWidth` (560 − 2×20 − 44 − 12 = 464 pt); no destination (none, removed server, still loading) gives the plain `title(count)`. The title follows `photoLibraryChosen` and `publish.service`, so it changes at once with the pop-up, with no wait for a check. `.lineLimit(1)`, header trait kept. The Publish button still uses `PublishText.title`. Catalog: `Publish %lld Photos to Apple Photos` and `Publish %lld Photos to “%@”`, each with a one and an other variation, curly quotes round the server only, one number in each. The debug listing prints the title (`DebugPublishCommands`). Long-name behavior is in status.md's R2 (77-character name cut in the middle, words and count whole). |
| F2 Retry Failed caption | **Confirmed** | `retryLeavesOut(run)` returns `retryLeavesOutPhotoLibrary` (**Photos not yet added when you stopped aren't included.**) for `run.isPhotoLibrary`; `PublishResultsSheet` calls that form; the Immich string is unchanged. Catalog entry present. |
| F3 Check Again feedback | **Confirmed** | `checkPhotoAccessAgain()` reads, and only when the state is the same blocked state sets `photoAccessUnchanged` and announces the line at medium priority. `photoAccess`'s `didSet` clears the flag on any change; `open` and `choosePhotoLibrary` clear it; the activation read (`applicationBecameActive`) never sets it. The line is a 11 pt secondary `Text` beside the two buttons. Wording **Still turned off.** and **Still restricted.** is in the catalog. An unknown status is read as denied by the adapter, so it gets **Still turned off.** |
| F4 Publish's hint | **Confirmed** | `publishHint` returns `photoLibraryAccessIssue(photoAccess)` first when Apple Photos is chosen and access is denied or restricted; nil otherwise, so the other hints are unchanged. No new string, as ruled. |
| User guide | **Confirmed** | The Destination bullet carries the title sentence (**Publish ‹n› Photos to “‹name›”**, a long name shortened in the middle, **… to Apple Photos**); **Still turned off.** and **Still restricted.** appear with Check Again; **Publishing again to Apple Photos** now says every recorded photo is asked about, "whether or not you have edited it or changed the file settings since, as for a server; New Copy adds the photo as it is now", says the answer re-reads access, and says an unrecorded photo gets a second copy with no question. Terms match the UI. |

### RI-R1: ruled (answers the engineer's Design question)

The owner's ruling (every photo with an Apple Photos record is asked about, as Immich)
is built, and the PRD's "same as Immich" now means the same thing. The engineer's
singular is **confirmed as shipped, verbatim, one catalog key**:

> Skip leaves it out. New Copy adds it to Apple Photos again as a new photo, even if
> you have changed it since; nothing already in your library is replaced or deleted.
> The app knows only that it published it before, not whether you have deleted it since.

Why it is right: it keeps the plural's three claims in the same order (what Skip does;
what New Copy does, including the edited case, and that nothing is replaced; what the
app does not know), uses "even if you have changed it since" where the plural says
"including any you have changed since" because "any" has no meaning for one photo,
and keeps "published … before" as the title does. The title for one is **1 photo was
published before** (catalog variation present). The plural is as I gave it; both
strings are in the catalog exactly as written. With other photos in the run, the
shared sentence **The other ‹n› photos are published either way.** follows either form.
Nothing to change in code, the catalog or the guide.

### Left as before

I1 (hairlines in the Destination section), I3 (the Settings pane's words) and M1 to
M14 are unchanged and still need a person at the bundle. The two for this round are
M12 (header title for Apple Photos, a short and a very long server name, and no
destination; the button stays **Publish ‹n› Photos**) and M13 (**Still turned off.**
beside the buttons, gone when access is on or the sheet closes; **Still restricted.**).
For the main session: design.md §15 still does not carry the F1 to F3 rulings; say the
word and I will copy them in as numbered sections. The PRD's Revisions should record
F1 (the Immich sheet's title) and RI-R1's scope.
