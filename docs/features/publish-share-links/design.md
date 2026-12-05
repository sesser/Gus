# Publishing: Immich share links and Copy Link: design

Owner: apple-ui-designer. Date: 2026-11-30.
Issue: #297. Status: complete against the PRD as approved 2026-11-30 (rulings Q1 to Q6).
Q8 (where everything sits) is answered here. The three Requirements issues (§12) and
the four owner questions (§13) are ruled (§15, 2026-11-30); none is open.

**Inputs.**

- Requirements: the PRD, the body of issue #297. Cited "R‹n›", "AC‹n›", "Q‹n›".
- House design extended: [`../publishing-engine/design.md`](../publishing-engine/design.md)
  ("PE": the publish sheet §3, permissions §5, the run §9, results §10, the keyboard
  and accessibility rules §13, rulings §17). Its patterns are reused, not replaced.
- Code read: `PublishSheet` (`PublishForm`, `AnnouncedIssue`, `InfoLine`, `IssueText`,
  `Caption`), `PublishResultsSheet`, `PublishModel` (`begin()`, `choose(_:)`,
  `canPublish`), `PublishChoices` (the remembered choices; custom decoder, so new
  keys are optional), `PublishRun`, `ActivityLog.Message` (one optional `actionID`),
  `ServerSheet`'s `SecureField`.
- HIG pages read 2026-11-30 (markdown): Text fields, Toggles. Sheets, Keyboards,
  Menus and Alerts are applied as PE cites them (read 2026-11-25). Cited points:
  secure fields for passwords and "validate a password before people move to another
  field" (Text fields); checkboxes, not switches, for a hierarchy of settings, shown
  by alignment and indentation (Toggles).
- Not verified (I cannot build): the exact SwiftUI/AppKit API for suppressing
  password AutoFill on macOS (§4.3), and `NSPasteboard` concealed-type behavior
  (§6.3). Both are marked where they matter; the engineer verifies.

**Custom chrome.** None. Every surface is a system component: grouped `Form`
section, `Toggle` (checkbox), `Picker` (pop-up), `SecureField`, `Button`,
`LabeledContent`, menu item. Nothing is drawn.

## 1. Rulings in one place (the engineer's index)

| # | Ruling | Section |
|---|---|---|
| S1 | A new **Share Link** section on the publish sheet, directly after **Album** and before **Stacking** | §2 |
| S2 | The option is a checkbox, **Create share link**, off at every opening; when off, the section is that one row and a one-line caption | §2.1 |
| S3 | With the option on, the section shows, in order: exposure text, the not-removable warning, **Show metadata**, **Allow download** (indented under it), **Expires**, **Password**, and **Confirm password** once a password is typed | §2.2 |
| S4 | **Allow download** is indented under **Show metadata**; with metadata off it is unchecked, dimmed, and a caption says why. Turning metadata off clears download and does not restore it | §2.3 |
| S5 | The exposure text names the album's whole contents for an album link and says "this run's photos only" for an individual link; the album's text changes live with the Album pop-up | §2.2 |
| S6 | A missing `sharedLink.create` is named under the option, dims Publish, and joins the Server section's permission buttons | §3 |
| S7 | The password is a `SecureField`, empty at every opening, never remembered, cleared when a run starts; a confirmation field guards typos, and Publish is dimmed until they match | §4 |
| S8 | Remembered per server: **Show metadata** and **Allow download** only (if `PublishChoices` takes them without a migration; else not remembered). Never remembered: the option, expiry, password | §4.1 |
| S9 | While the link is made, the Activity job reads **Making the share link…**; Stop behaves as PE §9 | §5 |
| S10 | Copy Link lives in the **Publish Results** sheet, in a **Share Link** section at the top of the form, and in **File ▸ Copy Share Link**. Not in Activity | §6 |
| S11 | The results show the link's host, never the address or key; Copy Link switches to **Copied** for two seconds | §6.2, §6.3 |
| S12 | The link is kept in memory with its run until quit; the results sheet shows it again, unchanged, whenever it is reopened | §6.4 |
| S13 | Every end state has its own words: made, made but local-only, not made (and why), may have been made, not made because stopped or none finished | §6.5 |
| S14 | One **Create Link…** command in the results covers R14's retry offer and R15; it opens a page of the results sheet with the same controls | §7 |
| S15 | Nothing is added to Settings, the toolbar, the context menu, the standalone importer or `photocli` | §10 |

## 2. The publish sheet

### 2.1 Where and why

A new **Share Link** `Section` in `PublishForm`, between **Album** and **Stacking**.

Why there and not last. The link's meaning depends on the album choice (an album link
or a link to this run's photos), so the two should be near each other and the exposure
text can follow the pop-up above it. It is also the feature's point: at the sheet's
640 pt ideal height, a section after **Files** sits below the fold, and an option
nobody scrolls to is an option nobody finds. PE §3.1 ordered sections "where, how it
is filed, what it sits on, what file is sent"; this adds "who can see it" after "how it
is filed". That is judgment, not HIG policy.

```
┌ Album ───────────────────────────────────────────────────────┐
│   Album           [ Trip ▾ ]                                 │
│   Show in         [ Timeline | Archive ]                     │
├ Share Link ──────────────────────────────────────────────────┤
│   ☑ Create share link                                        │
│     The link opens the album “Trip”: every photo in it,      │
│     including photos from earlier runs and photos added      │
│     some other way.                                          │
│     Links made earlier for this album stay as they are.      │
│     This makes a new one.                                    │
│   ⚠ Anyone who has the link can open it. This app can't     │
│     turn a link off or delete it; do that in Immich.         │
│   ☐ Show metadata                                            │
│     Visitors see each photo's details, including its         │
│     location when it has one.                                │
│       ☐ Allow download          (dimmed)                     │
│       Immich allows downloading only when metadata is shown. │
│   Expires         [ Never ▾ ]                                │
│   Password        [ Optional                     ]           │
│                   Visitors must enter it to open the link.   │
│                   It isn't saved, and the app can't show it  │
│                   again, so note it down.                    │
├ Stacking ────────────────────────────────────────────────────┤
```

With the option off:

```
├ Share Link ──────────────────────────────────────────────────┤
│   ☐ Create share link                                        │
│     Makes a link to what this run publishes. Anyone who      │
│     has it can open it.                                      │
```

- Controls are system checkboxes in the form's body (HIG Toggles: checkboxes, not
  switches, where a hierarchy of settings is shown; and the same style as **Stack with
  original** above it). Section title **Share Link**, labels in the house sentence
  case, as **Stacking** does.
- Like **Stacking**, turning the option off hides the rows below it and the sheet's
  size does not change (PE §3.5). The form scrolls; when the option is turned on, the
  engineer scrolls the section into view so the new rows are not left below the fold
  (`ScrollViewReader` on the form, or `scrollPosition`; the sheet has no toolbar, so
  CLAUDE.md's "no SwiftUI `ScrollView` under the toolbar" rule does not apply to it).
- The option is **never remembered and never preselected** (R1): `begin()` sets it
  off, and so does a run starting. It is the only control in the sheet whose reset is
  a safety rule rather than a convenience, which is why it is not in
  `PublishChoices`.
- It is enabled while the server check runs (like **Stack with original**); the
  permission note appears when the check has passed (§3).

### 2.2 The exposure text (R7)

Two sentences, always visible with the option on, in two different styles because
they say two different things.

1. **What it covers** (`Caption`, 11 pt secondary). Follows the Album pop-up at once:

   | Album | Text |
   |---|---|
   | An existing album | **The link opens the album “‹name›”: every photo in it, including photos from earlier runs and photos added some other way.** then, as a second paragraph, **Links made earlier for this album stay as they are. This makes a new one.** |
   | New Album… with a name | **The link opens the new album “‹name›”: every photo in it.** (no second paragraph: it has no earlier links) |
   | New Album… with the name still empty | **The link opens the new album: every photo in it.** |
   | None | **The link opens only this run's photos: the ones it uploads and any the server already had. Photos skipped as already published aren't in it.** |

   The second paragraph is shown for **any existing album**, not only one this app
   published to (§12, RI-2): the app cannot see links made in Immich, so "this album
   has a link" is not something the sheet can know, and the same sentence is true
   either way.
2. **Who can open it, and that the app cannot undo it** (`IssueText`, with
   `exclamationmark.triangle`, 11 pt secondary): **Anyone who has the link can open
   it. This app can't turn a link off or delete it; do that in Immich.**

   The triangle is judgment, not HIG policy. The reasoning is PE §8's: what the app
   publishes it cannot take back, so the permanent facts get the warning icon (and the
   not-encrypted line already works this way in the Server section). It is not
   announced when it appears: it appears on the person's own action and says what the
   checkbox they just ticked does, and an announcement would repeat the label.
   It is, however, the checkbox's accessibility hint (§8).

### 2.3 Show metadata and Allow download (R5)

- **Show metadata**: checkbox, off at first for a server never published to (AC22).
  Caption, always shown (not only when it is on), so the reason is read before the
  choice: **Visitors see each photo's details, including its location when it has
  one.**
- **Allow download**: checkbox, indented one level (16 pt, the indent PE's results
  rows use) under **Show metadata**, so the dependency is shown by position, not
  only by a dimmed control (HIG Toggles: show dependencies by alignment and
  indentation).

  | Show metadata | Allow download reads | Caption under it |
  |---|---|---|
  | On | Enabled, with the person's choice | none |
  | Off | **Unchecked, dimmed** | **Immich allows downloading only when metadata is shown.** |

  The caption sits under the dimmed control, not only in a tooltip: a dimmed control
  with no visible reason is the failure the owner named. It is also the control's
  accessibility hint while dimmed, so VoiceOver gives the reason on the control.
- **Turning Show metadata off clears Allow download and does not restore it** when
  metadata is turned on again. The shown state must be what the request will send and
  what Immich will honor (AC6); a download box that silently comes back would be a
  second, invisible change. The remembered value (§4.1) is saved with download off in
  that case.
- The pair never offers a combination Immich ignores (R5): no state in which download
  is checked and metadata is not.

### 2.4 Expires (R6)

A pop-up `Picker`, label **Expires**, **Never** first and preselected:

**Never · In 1 hour · In 1 day · In 7 days · In 30 days**

- The list is a design choice (the PRD says "a short list"): it follows the short end
  of the durations Immich's own web app offers, and stays under the HIG's guidance to
  use a pop-up above about five choices. No custom date. Judgment, not HIG.
- When one is chosen, a caption under the pop-up: **Counted from when the link is
  made.** The link is made when the run's uploads end, not when Publish is pressed, so
  a one-hour link does not lose its time to a long run. The engineer computes
  `expiresAt` at the moment of the create (assumption A1, §12).
- Never remembered (R1, R5).

### 2.5 Password (R18)

See §4: field behavior, confirmation, lifecycle.

## 3. Missing permission (R12) and Publish's state

PE §5's table gains one row, and the same issue pattern:

| Needs | When | Shown under | Text |
|---|---|---|---|
| `sharedLink.create` | **Create share link** is on | The option's checkbox, above the exposure text | **A share link needs ‹sharedLink.create› on this key. Add it, or turn off Create share link.** |

- `AnnouncedIssue` (triangle, announced medium priority, the checkbox's accessibility
  hint), as every other permission gap.
- It appears when the check has passed and the key lacks the permission, and clears
  when the option is turned off or **Check Again** finds it.
- **Publish is dimmed** while the option is on and the permission is missing, like an
  album permission (PE §3.8). With the option off, `sharedLink.create` is never
  required: the check asks for it only with the option on, and the Server sheet from
  Publish still requires only `asset.upload` and `asset.read` (PE §4).
- The Server section's single "Add the permissions in Immich, or choose Edit Server…"
  line with **Check Again** and **Edit Server…** shows for this gap too, so
  `PublishMissing.isEmpty` must include it.
- Key captions (PE §4.1) get one more sentence so a person making a key can know:
  **A share link also needs sharedLink.create.** appended to the publish-hosted key
  caption's permission sentence, and added to the import-hosted caption's second line
  (strings, §9).
- The key's account-level rights (the PRD notes an album link needs album share rights
  and photo links need photo share rights) are not key permissions the sheet can
  check. A refusal for them shows as a run-time failure (§6.5), with the server's
  words.

Publish stays dimmed too while a password is typed and its confirmation does not
match (§4.2).

## 4. The password

### 4.1 What is and isn't remembered

| Thing | Remembered |
|---|---|
| **Create share link** | Never. Off at every opening and after every run starts (R1) |
| **Expires** | Never. **Never** at every opening |
| **Password**, **Confirm password** | Never; not prefilled; held in memory only (R18) |
| **Show metadata**, **Allow download** | Per server, in the existing publish settings, saved when a run **with the option on** starts. A run with it off leaves the saved values as they were. If `remotePublishSettings`' JSON cannot take two new optional keys without a migration, they are not remembered and both start off every time; the sheet does not change either way (§11, Q7) |

A server with nothing remembered starts with both off (AC22). Choosing another server
loads that server's two values; the option, expiry and password stay as typed, since
they belong to this run, not to a server.

### 4.2 Fields and lifecycle

- **Password**: `SecureField`, label **Password**, prompt **Optional**. HIG Text
  fields: "always use a secure text field when your app asks for sensitive data, such
  as a password".
- **Confirm password**: a second `SecureField`, label **Confirm password**, prompt
  **Type it again**, shown **only while Password is not empty**. This is a design
  decision, not in the PRD, with a reason: the password is never shown back (a
  non-goal) and a secure field hides what was typed, so a typo would make a public
  link whose password the person cannot give to anyone, with no way to see it and no
  way for this app to remove the link. HIG Text fields: "when creating a … password,
  validation needs to happen before people switch to another field" and the Mac
  convention for creating a password is to type it twice. It is an owner question
  (§13, OQ1) with the default yes.
- **Mismatch.** While Confirm password is not empty and differs from Password, an
  `AnnouncedIssue` under it: **The passwords don't match.** While it is empty and
  Password is not, no message (the prompt says what to do). In both cases **Publish is
  dimmed** and its accessibility hint says **Confirm the share link password.** or the
  mismatch text. Emptying Password hides the confirmation field and clears it.
- Whitespace is kept exactly as typed: not trimmed (unlike the description). The
  PRD says none is sent when none is typed, so an empty field sends no `password` key
  (AC19); a field of only spaces is a password.
- The caption under the password (always, while the option is on): **Visitors must
  enter it to open the link. It isn't saved, and the app can't show it again, so note
  it down.** It states R18's "not remembered" and the consequence.
- **Return** in either field does what Return does in **Description** (PE §13: the
  default button, or nothing: either is acceptable). With a password typed and not
  confirmed, Publish is dimmed, so a Return there cannot start a run.
- **When it clears** (to `""`, both fields, also freed from the observable model as
  soon as it is not needed):
  - `begin()`, so reopening the sheet shows it empty (AC21), also after a run that
    used one and also for a server with remembered choices;
  - Cancel and Esc;
  - Publish, at the moment the run starts: the run takes its own copy for the one
    create request, and the model's fields are emptied before the sheet closes. The
    run releases its copy when the create request has been sent, and keeps nothing
    afterward (R18). `PublishRun` therefore never holds it; the R15 command (§7) asks
    again;
  - the chosen server being removed does **not** clear it (it is the run's, not the
    server's).
  - It is **kept** across the hidden close and reopen of PE §4 (the Server sheet
    detour) and across the File Settings and Folder Map pages, exactly as the typed
    description is: those are the same sheet session, and losing a typed password to
    editing a server would be an annoyance with no safety gain, since it never leaves
    memory.
- It is never in the debug script's output, the Activity text, logs or crash text:
  the debug commands that set it say "set", the ones that print the sheet's state say
  only whether a password is present (AC20). The model property should not be
  `CustomStringConvertible`-printed anywhere; the engineer wraps it in a type whose
  description is redacted, so a stray `print(model)` cannot leak it.

### 4.3 AutoFill

The sheet is a native Mac sheet, not a web form, so the system's saved-password
suggestions normally do not appear. The design intent is nothing offered: **no saved
password suggested, no "Use Strong Password", no offer to save the password to the
Keychain.** The field must not be given the "new password" content type (that is what
produces the strong-password suggestion and the save offer), and the engineer checks
at the bundle that nothing appears on focus or on pressing Publish. If the system does
offer something, the field takes `textContentType(nil)` or the AppKit equivalent. I
have not verified which SwiftUI/AppKit API on macOS 15 and 26 does this; the review
checks the behavior (manual check M1), not the API.

## 5. While the run makes the link

- The link is made after the run's uploads and filing have ended (R2). During it, the
  one Activity job's detail reads **Making the share link…**, indeterminate spinner in
  place of the bar, **Stop** enabled. It shows only if the option is on and at least
  one photo finished and the run was not stopped by the person or by a fault (§12,
  RI-3).
- **Stop** during it is PE §9's ending: the request is small and fully sent, so the
  app waits at most the existing bound for the answer, detail **Stopping. Waiting for
  “‹name›” to answer…**, **Stop** dimmed. If the answer arrives in time the link is
  made and shown as made; if not, it is §6.5's "may have been made". No second
  request is ever sent (R13).
- **Quit** during it uses PE §9's **Quit While Publishing?** unchanged.
- Nothing else about the run's job, progress, Stop or quit rules changes. With the
  option off, nothing is added to any of them (AC1).

## 6. The end of the run: results, Copy Link, messages

### 6.1 Where Copy Link lives (R9)

| Surface | What it has | Why |
|---|---|---|
| **Publish Results** sheet | A **Share Link** section at the top of the form with the **Copy Link** button | The run's end and its detail are shown there already (PE §10); Retry Failed and the Run pop-up are there |
| **File ▸ Copy Share Link** | Menu command, no shortcut | Every command should be reachable from the menu bar, and Copy Link must be reachable by keyboard without opening a sheet |
| **Activity row** | Text only (§6.5). **No Copy Link button** | `ActivityLog.Message` carries one action (**Show Results…**); a second action means changing the message type for a convenience the menu already gives, and the row's text must never hold the address (R9) |

The path from the end of a run is therefore: Activity row ▸ **Show Results…** ▸ **Copy
Link**; or **File ▸ Copy Share Link** straight away. Judgment: two routes are enough.

**File ▸ Copy Share Link**:

- Placed directly after **Publish Results…** (File menu order of PE §2.1 otherwise
  unchanged). Always present, dimmed when unavailable (HIG Menus).
- Enabled when the run **Publish Results…** would open (the one that ended last) has a
  link. With more than one link in that run (§7), it copies the newest. Ellipsis-free:
  it needs no more input.
- Reads `LibraryMenuContext` through `@FocusedValue` like the others; a new
  `hasShareLink` flag beside `hasPublishResults`. It does not copy while a publish is
  running if the newest ended run is another run's: the newest ended run's link is
  still the right one (the sheet and the menu agree).

### 6.2 The Share Link section of the results sheet

Shown only for a run whose option was on (and, for the §7 command, only then). It is
the first `Section` in the form, above the counts, because it is what the person most
likely came for. The sheet's width (520 pt) and height are unchanged; it grows by the
section.

```
┌ Publish to “Home Server” ────────────────────────────────────┐
│ 2:14 PM                                                      │
├ Share Link ──────────────────────────────────────────────────┤
│   Link to photos.example.com                 [ Copy Link ]   │
│   Opens the album “Trip”.                                    │
│   2 photos that didn't finish aren't in the album, so they   │
│   aren't in the link. Retry Failed adds them to it.          │
│   The app keeps this link until you quit. After that, find   │
│   it in Immich.                                              │
├ (counts) ────────────────────────────────────────────────────┤
│   Published 10   …                                           │
```

- **Link to ‹host›** is a `LabeledContent`: the label is the whole sentence, the
  trailing control is the **Copy Link** button. The text shows the scheme-less host
  (and port, if the address has one) so the person can see where the link points
  without the key. **The key and the full address are never shown**, in this sheet or
  anywhere: not in a text field, not selectable text, not a tooltip, not an
  accessibility label (R9). The person who wants to read the address pastes it.
- Second line (`Caption`): what it opens, **Opens the album “‹name›”.** or **Opens ‹n›
  photos.** (plural variations).
- Caption: what is not in it, only when some photo of the run is not in the link:
  - album link, **‹n› photos that didn't finish aren't in the album, so they aren't in
    the link. Retry Failed adds them to it.** (plural variations);
  - individual link, **‹n› photos that didn't finish aren't in this link. Retry Failed
    doesn't change it.** (R14);
  - after a Retry Failed that finished more photos: the first adds nothing and the
    caption becomes **The album link already shows the photos Retry Failed
    finished.**; the second keeps its caption and the **Create Link…** button of §7
    appears.
- Caption, always with a link: **The app keeps this link until you quit. After that,
  find it in Immich.** (R9: kept in memory only; PRD ruling Q4).
- Where R11 applies (§6.5), the local-network line (`IssueText`, triangle) sits under
  the link row.
- The count lines already in the sheet (**Failed**, **Not finished**…) stay as they
  are; the "what is not in it" caption does not replace them (R14: results "name what
  is not in it": those lists name the photos; the caption says what that means for the
  link).

### 6.3 Copy Link (R9)

- A standard bordered `Button` titled **Copy Link**. Not the sheet's default (Done
  stays the default for Return and Esc, PE §10.2): copying a secret is deliberate.
- Pressing it writes the address to the general pasteboard as a plain string and the
  button's title becomes **Copied** (with a `checkmark` image) for two seconds, then
  returns. It is announced once, **Link copied** (`AccessibilityText.announce`, medium
  priority). The button stays enabled and can be pressed again; the title resets when
  the sheet appears.
- No sound, no animation, no alert. Reduce Motion needs nothing: the change is text.
- The pasteboard write should mark the item concealed
  (`org.nspasteboard.ConcealedType`, the community convention clipboard managers
  honor; not an Apple API), because the address's key opens the photos and a clipboard
  history that keeps it for days is a copy the app cannot clear. It is judgment, a
  Could; paste into any app still works. The engineer checks it does not stop a normal
  paste (M2).
- The same action is the menu's. Neither writes the address anywhere else: not the
  catalog, preferences, logs, Activity text or debug output (AC10). The debug script's
  check prints whether the pasteboard holds a link and its host, never the address.

### 6.4 After the sheet is closed and reopened

- The link lives with its `PublishRun`, in memory, until quit (R9, ruling Q4). Closing
  the sheet (Done, Esc) does nothing to it; **File ▸ Publish Results…**, **Show
  Results…** or the Run pop-up (which reaches earlier runs, each with its own link)
  shows the same section as before, with **Copy Link** reset from **Copied**.
- After quit, nothing remains: the sheet's caption has said so, and the user guide
  does (R19).
- **No quit alert** for an unseen or uncopied link (judgment): the link stays in
  Immich, and an alert at every quit that follows a link-making run would interrupt
  more people than it protects.
- A server removed or changed after the run does not remove the link; it is a
  finished result, and **Copy Link** keeps working. Only **Create Link…** (§7) depends
  on the server.
- During a **Retry Failed** the run's section is shown with **Copy Link** unchanged:
  the existing link is still good. (The Run pop-up and sheet show only ended runs, PE
  §10.2; the sheet's Retry Failed closes it.)

### 6.5 What the person is told, by end state

One state per run per link attempt. The Activity row (PE §10.1) gets one line, and
the results section gets the matching text. Neither carries the address.

| State | Activity row line (after the last count, before **Show Results…**) | Results Share Link section |
|---|---|---|
| **Made** (https, or an external domain) | **A share link was made. Copy it from the results.** | The §6.2 section |
| **Made, local-network or http, no external domain** (R11) | **A share link was made. It works only on the network “‹host›” is on. Copy it from the results.** For http: **… on the network “‹host›” is on, and it isn't encrypted.** | §6.2 plus `IssueText`: **This link works only on the network “‹host›” is on.** For http add **It isn't encrypted: its address starts with http://.** |
| **Not made, an answer came** (R12): missing permission, rejected key, server error | **No share link was made.** | `IssueText` **No share link was made.** and under it, selectable, the reason: for a 403 naming it, **The API key is missing sharedLink.create.**; otherwise **The server answered ‹status›.** with the quoted message as PE D-4 words it, cut at 200 characters with any key or URL removed. |
| **May have been made** (R13): answer lost | **A share link may have been made. Check your links in Immich.** | `IssueText` **A share link may have been made, but the app didn't get the server's answer. Check your links in Immich before making another.** No **Copy Link** |
| **Not made, nothing finished** | **No share link was made: no photo was published.** | the same sentence |
| **Not made, stopped** (R2) | **No share link was made: publishing was stopped.** | the same, and the **Create Link…** command if some photo finished (§7) |

For "not made, an answer came" the uploads were not affected (R12); the counts below
the section say so already, so no extra sentence is added. (I considered **Your photos
were published** and dropped it: it would claim success for a run whose counts say 2
failed.)

- The Activity row is a **warning** row when a link could not be made or may exist
  (both are things the person should look at), an information row otherwise. A
  local-only link alone does not make a warning.
- All the link's lines are announced as part of the Activity message, as the others
  are; nothing extra is announced.
- With the option off, none of these lines or the section appears, and no state is
  recorded (AC1).

## 7. Create Link… after the fact (R14, R15)

R14 (Should) says that after Retry Failed on a run with an individual link, the app
"offers a new one for the retried photos". The offer needs the same command as R15
(Could): a link made later, from the results. They are one control here (§12, RI-1
asks the product manager to promote R15 to cover it).

- **Create Link…** sits in the results sheet's Share Link section, as a plain button
  on its own row, shown when the run's option was on and:
  - the run was stopped by the person, and some photo finished (R15): no link yet;
  - the create failed with an answer (R12): none was made (the button is a second try,
    which the person starts);
  - an individual link exists and a later Retry Failed finished more photos (R14):
    the button reads **Create Link for ‹n› More Photos…** (plural variation); the
    first link is untouched and keeps its row;
  - the answer was lost (R13): the button reads **Create Another Link…**, because the
    person has been told to check Immich and a second link is their decision.
  In every other case it is not shown. With a link made and nothing to add, nothing.
  It is dimmed while another publish runs or when the server was removed or its
  address changed, with the reason on a line beside it, as Retry Failed is (PE §10.3).
- It opens a **page of the results sheet** (not a second sheet: HIG Sheets, one sheet
  at a time; PE already uses pages), titled **Create Share Link**, holding the same
  controls as §2.2 to §2.5 (one shared view, so the two cannot drift): the exposure
  text, **Show metadata**, **Allow download**, **Expires**, **Password**, **Confirm
  password**, prefilled from the run's choices except the password and expiry, which
  start empty and **Never**. A line at the top says what it will cover: **This link
  covers the ‹n› photos that finished.** or **This link opens the album “‹name›”.**.
  Buttons **Cancel** (Esc) and **Create Link** (Return, dimmed while the passwords
  mismatch), as PE's other pages (no Back button as well).
- Pressing **Create Link** checks the server as Retry Failed does and sends the one
  request. The page shows **Making the share link…** with a spinner while it waits, a
  failure in place with **Try Again** missing on purpose (a second create is the
  person's call, by pressing Create Link again), and a success returning to the main
  page with the new row. It runs as part of no Activity job: it is one small request
  under the person's own press.
- It is the one place a link is made outside a run, so it is Could for R15 and a
  dependency of R14's retry offer; if the product manager keeps R15 at Could, the
  retry offer is dropped, and §6.2's captions for an individual link after a retry
  read only **Retry Failed doesn't change it.**

## 8. Keyboard, accessibility, appearance

- **Publish sheet.** Every new control is a system control in the tab order, top to
  bottom as drawn: **Create share link**, **Show metadata**, **Allow download** (skipped
  while dimmed, the system's rule), **Expires**, **Password**, **Confirm password**.
  Checkboxes toggle with Space; pop-ups open with Space or the arrow keys; Full
  Keyboard Access reaches all of them. Return is Publish and Esc is Cancel as before.
  The password is typed and confirmed without the pointer.
- **Hints.** The checkbox's hint is the exposure text and the not-removable warning.
  **Allow download**'s hint, while dimmed, is the reason. **Password**'s hint is its
  caption. **Publish**'s hint carries the mismatch or the missing permission.
  Issues are `AnnouncedIssue`s as PE §13 requires (icon and text, announced, and the
  control's hint). Allow download's reason is a plain caption, not announced: it
  appears with the person's own action and the control's state change is announced by
  the system.
- **Results.** **Copy Link** has an accessibility hint **Copies the share link to the
  pasteboard.** and its label is its title; the host text is read as "Link to ‹host›"
  and the address is never available to VoiceOver. **Copied** is announced once.
  **Create Link…** and its page follow the same rules as the publish sheet's controls.
- **Menu.** **Copy Share Link** is a normal menu item; it has no shortcut, and none is
  proposed (no clash risk; Copy's ⌘C belongs to the grid and the text fields).
- **Color and motion.** No new color, glass or motion. Triangles and checkmarks plus
  words carry every state; nothing is color only. Increase Contrast, Reduce
  Transparency and Reduce Motion need nothing extra.
- After any sheet closes the keyboard returns to the grid or loupe, as PE §13 says.
- VoiceOver and older macOS releases are left to CI (the owner's standing ruling).

## 9. Strings (the engineer adds each to the String Catalog by hand)

No string contains the product name, a link or a key; the permission name is passed as
an argument (`%@`), as PE's strings do. Every count has plural variations. Existing
strings reused unchanged are not listed.

**Publish sheet**

| Key (the English text) | Where | Notes |
|---|---|---|
| Share Link | Section title, results section title and page title prefix | |
| Create share link | Checkbox | |
| Makes a link to what this run publishes. Anyone who has it can open it. | Caption, option off | |
| The link opens the album “%@”: every photo in it, including photos from earlier runs and photos added some other way. | Exposure, existing album | |
| Links made earlier for this album stay as they are. This makes a new one. | Existing album, second paragraph | |
| The link opens the new album “%@”: every photo in it. | New album, named | |
| The link opens the new album: every photo in it. | New album, empty name | |
| The link opens only this run's photos: the ones it uploads and any the server already had. Photos skipped as already published aren't in it. | No album | |
| Anyone who has the link can open it. This app can't turn a link off or delete it; do that in Immich. | Warning, `IssueText` | |
| A share link needs %@ on this key. Add it, or turn off Create share link. | Permission gap | argument: `sharedLink.create` |
| Show metadata | Checkbox | |
| Visitors see each photo's details, including its location when it has one. | Caption | |
| Allow download | Checkbox | |
| Immich allows downloading only when metadata is shown. | Caption under the dimmed box, and its hint | |
| Expires | Pop-up label | |
| Never · In 1 hour · In 1 day · In 7 days · In 30 days | Pop-up items | one string each |
| Counted from when the link is made. | Caption when an expiry is chosen | |
| Password | Field label | |
| Optional | Prompt | |
| Visitors must enter it to open the link. It isn't saved, and the app can't show it again, so note it down. | Caption | |
| Confirm password | Field label | |
| Type it again | Prompt | |
| The passwords don't match. | Issue | |
| Confirm the share link password. | Publish's hint | |
| A share link also needs sharedLink.create. | Key captions (PE §4.1), both hosts | the permission name is an argument |

**Activity and results**

| Key | Where |
|---|---|
| Making the share link… | Activity detail |
| A share link was made. Copy it from the results. | Activity line |
| A share link was made. It works only on the network “%@” is on. Copy it from the results. | Activity line, local or http |
| A share link was made. It works only on the network “%@” is on, and it isn't encrypted. Copy it from the results. | Activity line, http |
| No share link was made. | Activity line, results title |
| A share link may have been made. Check your links in Immich. | Activity line |
| No share link was made: no photo was published. | Both |
| No share link was made: publishing was stopped. | Both |
| Link to %@ | Results row label |
| Copy Link · Copied | Button (title changes) |
| Copies the share link to the pasteboard. | Hint |
| Link copied | Announcement |
| Opens the album “%@”. · Opens %lld photos. | Caption (plural) |
| %lld photos that didn't finish aren't in the album, so they aren't in the link. Retry Failed adds them to it. | Caption (plural) |
| %lld photos that didn't finish aren't in this link. Retry Failed doesn't change it. | Caption (plural) |
| The album link already shows the photos Retry Failed finished. | Caption |
| The app keeps this link until you quit. After that, find it in Immich. | Caption |
| This link works only on the network “%@” is on. | Results `IssueText` |
| It isn't encrypted: its address starts with http://. | Results, appended for http |
| The API key is missing %@. | Reason (reuses the stop wording if it exists) |
| A share link may have been made, but the app didn't get the server's answer. Check your links in Immich before making another. | Results |
| Create Link… · Create Another Link… · Create Link for %lld More Photos… | §7 button (plural) |
| Create Share Link | §7 page title |
| This link covers the %lld photos that finished. · This link opens the album “%@”. | §7 page, top line |
| Create Link | §7 page button |
| Copy Share Link | File menu |

The server's quoted reason uses PE D-4's existing sentence (**The server answered
‹status›.** and the quoted message), not a new string.

## 10. Not in this design

Settings, the toolbar, the sidebar, the context menu, the standalone importer and
`photocli` get nothing. No second sheet, no custom link address or description, no
visitor uploads, no reading, listing, updating or deleting of links, no "manage links"
screen, no link for Apple Photos or an import (PRD non-goals). No new shortcut. The
Server sheet's check still requires only `asset.upload` and `asset.read`.

## 11. For the engineer (not decisions, things to settle against the code or a server)

- **PRD Q7** is the engineer's: the address form, the replacement for the deprecated
  `GET /server/config`, `sharedLink.create` on both versions' permission lists, and
  whether `PublishChoices` takes two new optional keys with a custom decoder (it
  already decodes each key with a default, so I expect yes). Whichever way, the sheet
  is as designed (§4.1).
- **Host for R11** comes from the base address chosen by R8; the results need only its
  host and whether it is http or a local-network host under the existing address
  rules.
- **Exposure when the album is new**: the album link covers a new album made by this
  run. If a live check (AC17) shows an album link also shows photos added to the album
  after the link was made, the exposure text for an album should say so: **… and any
  added later.** I believe it does (an album link is a view of the album) and have not
  verified it; the PRD's wording is used until a check says.
- **Account rights.** An album link needs album sharing rights and a photo link photo
  sharing rights (PRD Dependencies). A refusal shows as the server answered ‹status›
  with its message (§6.5); no pre-check is designed.
- **The address type.** Keep the address in a type whose description and debug
  description are redacted, so it cannot reach a log, the Activity text or a debug
  print by accident. The password the same (§4.2).
- **Where the run holds the link.** `PublishRun` gains the made link(s) with their
  covered photo counts and the attempt's state; nothing is written to the catalog.
- **`ActivityLog.Message`** needs no new action (§6.1).

## 12. Requirements issues (for the product manager)

- **RI-1. R14's retry offer depends on R15.** R14 (Should) says that after Retry
  Failed on an individual-link run the app "offers a new one for the retried photos".
  Offering it is the same command as R15's Create Link (Could): a button, the same
  options (a public link needs its metadata, download, expiry and password again) and
  a fresh request. A Should that rests on a Could cannot both hold. **Default:**
  promote R15 to Should and fold R14's offer into it, as §7 designs. **Alternative:**
  keep R15 at Could and drop R14's offer; the sheet then says only that the old link
  is unchanged.
- **RI-2. R10 is wider than the PRD says.** The PRD has the sheet say "a new link is
  made" when the album was published to before by this app. The app cannot see links
  made in Immich, so it also cannot know that an existing album has none. **Default:**
  the sheet shows the sentence for any existing album (§2.2). **Alternative:** show it
  only when the publication records show this app published to that album (needs the
  album id on those records; the engineer says whether they carry it).
- **RI-3. Does a run stopped by a fault make the link?** R2 names only the person's
  Stop as making none, which reads as: a run that ended on a fault still tries the
  create. But the faults include "the certificate has changed", "the key was
  rejected" and "the server stopped responding": the first must send nothing, the
  second and third would fail. **Default:** no link attempt after a fault stop; the
  results say **No share link was made: publishing was stopped.** (the same string as
  the person's Stop) and **Create Link…** is offered for the photos that finished once
  the problem is fixed. **Alternative:** try the create after a fault stop except for
  a changed certificate.

Assumptions (stated, not blocking):

- A1. **Expiry counts from when the link is made**, not from pressing Publish (§2.4).
- A2. **The expiry list** is Never, 1 hour, 1 day, 7 days, 30 days (§2.4).
- A3. **R15 and R14 only for runs that had the option on.** A run with it off never
  offers Create Link…: the option is the person's decision to make a public link, and
  offering it after a run that declined would reverse R1's intent. A person who wants
  a link later for an old run makes it in Immich.

## 13. Questions for the owner (each answerable in one line, default first)

- **OQ1.** Ask for the password twice (a **Confirm password** field, Publish dimmed
  until they match, §4.2)? **Default: yes.** The alternative is one secure field, and
  a typo makes a public link whose password nobody knows.
- **OQ2.** Put the **Share Link** section after **Album**, above the fold (§2.1)?
  **Default: yes.** The alternative is last, after **Files**, which keeps the run's
  order but leaves the feature below the fold at the sheet's ideal height.
- **OQ3.** Copy Link in the results sheet and **File ▸ Copy Share Link**, with no
  button on the Activity row (§6.1)? **Default: yes.** The alternative adds a second
  action to `ActivityLog.Message`, a larger change for one fewer click.
- **OQ4.** Expiry list **Never, 1 hour, 1 day, 7 days, 30 days** (§2.4)? **Default:
  yes.** Say if you want a different list.

## 14. Checks the design review will make

Debug-script commands are the engineer's to name. The review needs to drive: open the
sheet and print the Share Link section's rows and states (option, metadata, download
enabled and its caption, expiry, whether a password is present, never its text) with
and without an album, with a new album named and unnamed; tick and untick the option
and Show metadata and print Allow download's state; type a password, confirm, mismatch,
clear; reopen the sheet and print that all are reset after a run that used them; run
against the fake server with each permission removed and print the issue and Publish's
state; run with the option on and print the Activity detail and lines in each §6.5
state (fake server: made, https with and without external domain, http local, 403, 500,
answer lost, config read failing, stop mid-run, fault stop, partial failure, retry);
open the results and print the Share Link section's text, the button's title and state,
and **Copy Link**'s result as the pasteboard's host and whether it holds a key (never
the key); press **File ▸ Copy Share Link** and print its enabled state; open **Create
Link…** and print the page. The checks AC1 to AC22 name for tests and for the
catalog, preferences, logs and debug-output search are the engineer's and QA's.

For a person (to be numbered in `review.md`):

- M1: with a password typed, nothing is offered by the system on focus, typing or
  pressing Publish (no saved password, no strong password, no save to Keychain).
- M2: paste the copied link into Messages or Notes (a concealed pasteboard item must
  still paste); and look in a clipboard manager, if one is installed, for the address.
- M3: the sheet at its smallest height, with the option on, scrolled with the keyboard
  only from **Create share link** to **Publish**.
- M4: the real servers (AC17), a link opened without the key, in a browser signed out.
- M5: the dimmed **Allow download** reads as dependent on **Show metadata** without
  the caption (by eye).

## 15. Rulings (owner, 2026-11-30)

All defaults were accepted. The sections named carry the full text.

| # | Ruling | Where |
|---|---|---|
| OQ1 | Ask for the password twice: a **Confirm password** field, Publish dimmed until they match | §4.2 |
| OQ2 | The **Share Link** section sits after **Album** | §2.1 |
| OQ3 | Copy Link in the results sheet and **File ▸ Copy Share Link** only; no Activity-row button | §6.1 |
| OQ4 | Expiry list: Never, 1 hour, 1 day, 7 days, 30 days | §2.4 |
| RI-1 | R15 is promoted to Should, and R14's retry offer is folded into it: the one **Create Link…** command | §7 |
| RI-2 | The "links made earlier stay as they are" note shows for any existing album | §2.2 |
| RI-3 | No create after a fault stop; the results say publishing was stopped, and **Create Link…** is offered for the photos that finished | §5, §6.5, §7 |

The product manager records RI-1 to RI-3 in the PRD. Assumptions A1 to A3 (§12) stand
as written.

## 16. Rulings on the engineer's Design questions and the design review (2026-11-30)

Cited "R16-n". The engineer's questions are DQ1 and DQ2 in `status.md`; R16-3 comes from
reading the built Create Share Link page (see `review.md`, F3).

| # | Ruling | Supersedes |
|---|---|---|
| R16-1 | DQ1: the Create Share Link page's top line for a link to photos reads **This link opens the ‹n› photos of this run that are on the server.** (plural variations: **…the 1 photo of this run that is on the server.**). Not the engineer's "put on the server": a link to photos also covers photos the server already had that the run filed (R3), and this run did not put those there. "Finished" is wrong in the other direction: after a Stop, a photo that is uploaded but not stacked counts as not finished in the results and is in the link. The album line stays **This link opens the album “‹name›”.** The caption **‹n› photos that didn't finish aren't in this link** stays | §7 and §9, the line **This link covers the ‹n› photos that finished.** |
| R16-2 | DQ2: keep it as built (the engineer's option a). An `http://` external domain on a public host gets, in the results, the existing **It isn't encrypted: its address starts with http://.** with its triangle under the link row, and the plain Activity line. No new Activity string. Reason: the link works for the person it is sent to, so Activity's "Copy it from the results" is true; the fact that matters, that the key and any password cross the network unprotected, is shown at the place where the person copies the link, which is where they act on it. Activity's extra clause in §6.5 exists because a local-only link does not work for the recipient, which is a different failure | §6.5 (this case was not covered) |
| R16-3 | The Create Share Link page does not lose the password to a request that sent nothing public. Pressing **Create Link** still takes the password for the one request, but the page clears both fields only when the attempt ends as **made**, and on **Cancel** or the sheet closing. When nothing was made and an answer came (a refusal, a server error, a missing permission, a failed server check, a changed certificate), the page stays with its choices and the password as typed, with the failure in place, so pressing **Create Link** again sends what the person chose. When the answer was lost (**may have been made**), the page closes to the results main page, which now carries the **A share link may have been made…** text and **Create Another Link…**; reopening the page starts with the password empty (§7), so a second create is a fresh decision. The password is still memory-only and never read back (R18) | §7 (the page's failure state) |

R16-3 reason: after a failure the page would otherwise show two empty password fields,
with **Create Link** still the default button, and the next Return would make a public
link without the password the person chose. That is the failure this design's password
rules exist to prevent (§4.2), only reached by a different route.

Rulings from the code review's questions (code-review.md Q-D1, Q-D2, C2), same day:

| # | Ruling | Supersedes |
|---|---|---|
| R16-4 | Q-D1: an album run whose photos are on the server but none is in the album gets its own words, **No share link was made: no photo was added to the album.**, in Activity and in the results (same string, one catalog key). "Added to" is the words the failure list already uses (**not added to “‹album›”**). The rule: for an album run, if at least one photo is on the server (`isAccepted`) and `linkablePhotos` is empty, use this; **No share link was made: no photo was published.** stays for a run where no photo reached the server (and for any run without an album). The engineer chooses the shape (a new `ShareLinkOutcome` case such as `.nothingFiled`, or a flag on `.nothingFinished`); `createLinkOffer` and `linkWarns` treat it as `.nothingFinished` does, and Activity's row is a warning (the counts already warn). No Create Link… until Retry Failed files a photo, and then the offer appears by the existing rule; the user guide says so | §6.5 row "Not made, nothing finished" for album runs |
| R16-5 | Q-D2: **keep Universal Clipboard allowed.** Do not use `.currentHostOnly`. The link is copied to be sent, often from a phone, and Universal Clipboard moves it only between the person's own devices, briefly and encrypted; the concealed marker is for clipboard managers that keep history for days, which is the actual leak (§6.3). A design judgment, not Apple policy; it is the owner's to reverse, and doing so is the one line `prepareForNewContents(with: .currentHostOnly)` plus a user-guide sentence. The password is never on the pasteboard, so nothing else is exposed this way. Add to manual check M2: with Universal Clipboard on, the link pastes on another device | §6.3 (silent on this) |
| R16-6 | Code review C2: **the page closes, and the run carries a "making" state.** Cancel, Esc and closing the sheet during **Making the share link…** do not leave the create unrecorded. The model holds a per-run set (`makingLinkRunIDs`), added when the create is sent and removed on every end of its task. While a run is in it: the results' Share Link section shows a row **Making the share link…** with a small spinner in place of **Create Link…**; **Create Link…** is not offered for that run; **Retry Failed** is dimmed with the caption **A share link is being made.** (a new case of `RetryRefusal`, one catalog key), as for the other refusals (PE §10.3); `createLink()` refuses a second create for the run. While the page is open and making, its dismissing button reads **Close** (not **Cancel**, which would promise to stop a request that cannot be called back), and Esc does the same. Closing clears the page's fields (the create already holds its own copy). When the answer lands, it is appended to the run as an attempt and the results show it by §6.5, including **may have been made** with **Create Another Link…**; if the page is still open it closes on a made link and stays on a failure, by R16-3. It is not disabled-Cancel: a sheet that cannot be dismissed for up to the request's timeout is the worse failure, and the per-run state is needed anyway for the sheet closing by other routes. No quit alert (§6.4 stands) | R16-3 for the closed-page case; §7 |

Ruling on the engineer's DQ3 (status.md), design review second pass, same day:

| # | Ruling | Supersedes |
|---|---|---|
| R16-7 | DQ3: **option (b), refined; no new string.** Three sentences describe a run that never tried to make a link: **No share link was made: publishing was stopped.**, **…no photo was published.**, **…no photo was added to the album.** Once a Retry Failed has ended (the run has been retried) and **Create Link…** is offered, they are stale: the results' counts say photos are on the server while the line above the button says none were added. Then (1) the results' Share Link section leaves the sentence out and shows **Create Link…** alone (the section's title and the button say what to do); (2) the Activity message posted at the retry's end has no link line for these three outcomes. Everything else stays true after a retry and stays: a made link with its row, **No share link was made.** with the server's reason, and above all **A share link may have been made…** (its Activity line is the only prompt to check Immich, so a retry does not silence it). This differs from the engineer's reading of (b), which dropped the link line from every retry message. Before any retry the three sentences stay: RI-3 and §6.5 need them to explain why there is no link. After a retry that leaves **Create Link…** not offered (nothing linkable yet) they also stay, since they then explain the missing button. A retry that was stopped before it started on a photo is not an ending (PRD revision 7) and does not count as a retry. Reason: a status line must describe the state the person is looking at (HIG Feedback; judgment, not a quoted rule); (a) leaves a contradiction beside a button that resolves it, (c) adds a sentence for a state the button already explains. The engineer chooses how a run records "has been retried" (a flag set where a retry's ending replaces the run, or the existing ending's kind). Tests: after a retry that files or uploads photos, the three outcomes are not shown and the retry's Activity lines omit them, for album and individual runs; **notMade** and **mayExist** are still shown and still in Activity after the same retry; with no retry, or a retry that leaves no offer, the three are shown | §6.5 and §7, for the state after a Retry Failed |
