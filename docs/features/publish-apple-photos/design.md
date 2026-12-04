# Publish to Apple Photos: design

Owner: apple-ui-designer. Date: 2026-12-03.
Issue: #299. Status: complete against the PRD as approved 2026-12-03. The three
Requirements issues (§14) were resolved by the owner on 2026-12-03, each
confirming the design's reading. No Design question is open.

**Inputs.**

- Requirements: the PRD, the body of issue #299. Cited as "R‹n›", "AC‹n›", "P‹n›".
- The spike, `docs/features/publish-apple-photos/spike.md` (issue #333, on its own
  branch when this was written). Cited as "spike ‹finding›".
- House designs extended, not replaced: [`../publishing-engine/design.md`](../publishing-engine/design.md)
  ("PE": the sheet, Skip or New Copy, Activity, results, Retry Failed, quit),
  [`../publish-share-links/design.md`](../publish-share-links/design.md) ("SL": the
  Share Link section) and [`../publish-results-on-link/design.md`](../publish-results-on-link/design.md).
- Code read: `PublishSheet`, `PublishResultsSheet`, `PublishModel`, `PublishText`,
  `DebugPublishCommands`; `docs/SCOPE.md`'s publishing entries.
- HIG pages read 2026-12-03 (markdown versions): Privacy (requesting permission,
  purpose strings, pre-alert screens), Alerts. Sheets, Menus and Toolbars are
  applied as PE cites them. Where the HIG is silent I say so and label the point
  judgment.

**Custom chrome.** None. Every surface is the existing publish sheet, results sheet,
Activity job and alert, built from system controls (`Form`, `Menu` with an inline
`Picker`, `Button`, `DisclosureGroup`; the sheet's old no-server
`ContentUnavailableView` is no longer reached, see §3.1). The only new control is a **Copy Command** button, which reuses the
share-link **Copy Link** pattern (SL §6.3); §3.3 justifies it. Nothing is drawn
custom, nothing imitates the system permission alert (HIG Privacy: no pre-alert
screen with extra buttons, no annotation of the alert).

## 1. Rulings in one place (the engineer's index)

| # | Ruling | Section |
|---|---|---|
| AP1 | Apple Photos is a **destination in the same pop-up** as the saved servers. The Server section becomes **Destination**; the command, the menu items, the toolbar item and the sheet's frame do not change | §2, §3.1 |
| AP2 | With Apple Photos chosen the sheet shows **Destination and Files only**: no Album, Show in, Share Link or Stacking, and no folder map or Check Originals. Their remembered values stay untouched and are never applied to a Photos run | §3.2 |
| AP3 | Choosing Apple Photos **reads** the access state (no prompt) and shows it; the **request is made only when Publish is pressed**, before records are looked up and before the Skip or New Copy question | §3.3, §3.5 |
| AP4 | **Denied** and **restricted** are blocks under the destination (title, detail, buttons), dim Publish, and name System Settings ▸ Privacy & Security ▸ Photos. The state is read again when the app is activated and on **Check Again** | §3.3 |
| AP5 | The stale-grant fix is a **closed disclosure** in the denied block: the `tccutil reset Photos ‹identifier›` line in selectable text, a **Copy Command** button, built from the running bundle's identifier at run time, never in the String Catalog | §3.3 |
| AP6 | **Open System Settings…** opens the Photos pane of Privacy & Security; if that deep link fails it opens System Settings. The words alone always give the route | §3.3 |
| AP7 | Files caption for Photos says what the file carries at each metadata level, that the capture date is set on the photo at Copyright-only and None, and, once, the iCloud sentence (R9, R18) | §3.4 |
| AP8 | Skip or New Copy: same alert, **Skip** default. Title **‹n› photos were published before**; the text never says "in Photos" or "already there" (R7) | §4 |
| AP9 | The run is the same Activity job, titled **Publish to Apple Photos**; its verbs are **Adding** and **Checking access to Photos…**; the Stop wait is for the add in hand, bounded as Immich's | §5 |
| AP10 | Results and Activity reuse every Immich line that applies; four new stop lines and five new failure sentences cover Photos' errors (R12). An access stop adds one line naming the route to Settings | §6 |
| AP11 | Remembered per destination: file settings and preset; and the last destination. The question's Skip default is not remembered (see RI-1) | §3.6 |
| AP12 | No usage string names the product; the add-only string is given in §7 | §7 |

## 2. Where the command lives

Nothing moves. **Publish…** (⌥⌘E), **Publish Results…**, **Stop Publishing** (⌘.), the
toolbar's **Publish** and the context menu's **Publish…** stay as PE §2 ruled them. PE
named the command without a destination on purpose ("a later destination uses the
same command"); this is that destination, and no item gains a second Apple Photos
twin (R1: one run, one destination).

- **Toolbar tooltip.** The one string that named a server changes:
  **Publish the selected photos to Apple Photos or a server**. Judgment, not HIG:
  tooltips name what the control does, and "a server" alone is now incomplete.
- **Standalone importer and `photocli`.** Unchanged. No Photos destination is
  constructed there (R1, R14).
- **A launch with no Photos destination** (a `--debug-script` launch that is not
  given the fake, or any other that would not construct the adapter, R14): the
  pop-up does not list Apple Photos at all. It never lists an item that would
  prompt or fail. A debug or test launch lists the fake under the same name, so what
  is checked is what a person sees (§11).

## 3. The publish sheet

### 3.1 Destination (R1)

PE §3.3's **Server** section becomes **Destination**, its row **Destination**. The
pop-up is the same `Menu` with an inline `Picker`:

```
  ✓ Apple Photos
  ───────────────
    Home Server
    Studio
  ───────────────
    Add Server…
    Edit “Home Server”…        (only with a server chosen)
```

- **Order.** Apple Photos first: it is always available and has no connection to
  check. Then the saved servers by name, as before. Dividers only; no section headers
  (judgment: a menu of three to five destinations does not need them, and a server
  named "Apple Photos" is the owner's own doing; the line under the pop-up tells the
  two apart).
- **No Edit item for Apple Photos.** It has nothing to edit; the item is left out, as
  PE leaves it out when no server is chosen.
- **What is under the pop-up** follows the choice. A server: the address, the **Not
  encrypted** line, the check state, as PE §3.3. Apple Photos: the lines of §3.3 and
  §3.4.
- **Preselected**: the destination last published to (a server or Apple Photos);
  else, as today, the only server, else the first by name; else, with no server saved
  and no publish yet, **Apple Photos**. A person who only ever used Immich sees the
  same sheet as before apart from the label.
- **Opening the sheet contacts nothing.** With a server preselected it checks that
  server, as PE ruled (II D3). With Apple Photos preselected it reads the access
  state and asks nothing.
- **The old "No saved server" state is not reached any more**: Apple Photos is
  always there. `Add a Server to Publish To` and its description leave the catalog.
  This is the one visible change to Immich's sheet besides the label (RI-2).
- **The chosen server is removed** while the sheet is open (PE D-13): the pop-up
  reads **None** with **This server was removed.**, nothing of the server stays, and
  the sheet **does not choose Apple Photos by itself**: a destination is the one
  thing publishing cannot take back, so it changes only when the person changes it.
  With no server left the same state shows, with the removal line (PE's rule for "no
  saved server left" no longer applies, since Apple Photos is a choice). Publish is
  dimmed until a destination is chosen.
- Choosing Apple Photos **turns Create share link off** and leaves the other Immich
  choices as they were. Choosing a server again loads that server's remembered
  choices, as PE §3.7.

```
┌ [thumb] Publish 12 Photos ───────────────────────────────────┐
│         From Iceland · 1 video is skipped                    │
├──────────────────────────────────────────────────────────────┤
│ Destination                                                  │
│   Destination     [ Apple Photos ▾ ]                         │
│     Photos are added to your Photos library as new photos.   │
│     This app can't see, change or delete anything already    │
│     in it.                                                   │
│     ⓘ If iCloud Photos is on, published photos are uploaded  │
│       to iCloud with everything in the file.                 │
│     ⓘ macOS asks for permission the first time you publish.  │
│ Files                                                        │
│   Preset          [ None ▾ ]                                 │
│   Settings        JPEG 90% · sRGB · Full Size · All metadata │
│                                      [ Edit Settings… ]      │
│   Description     [ Leave empty to keep each photo's own ]   │
│     Each file is added with its name. Ratings, flags and     │
│     labels are never sent. Location is included. Photos      │
│     decides which of a file's tags it shows.                 │
├──────────────────────────────────────────────────────────────┤
│                           [ Cancel ] [ Publish 12 Photos ]   │
└──────────────────────────────────────────────────────────────┘
```

The last ⓘ line (permission) shows only while access has not been asked (§3.3).
The sheet's header, its **originals are offline** and **HDR** lines, the 560 pt
width and the height rules are unchanged (`presentationSizing(.fitted)` shrinks the
form; the minimum stays 480).

### 3.2 What is left out for Apple Photos (R3)

Not shown, not required, not sent: **Album**, **Show in**, **Share Link**,
**Stacking** (with its folder map and **Check Originals**). They are Immich
concepts; Photos has no album or stack step under add-only access (R3, non-goals).
Hiding is right here and not dimming: there is no state of Apple Photos in which they
apply (PE's "dim, don't hide" is for items that can apply later in the same context).

- Their values are kept in the model for the server they belong to and are never
  applied to a Photos run. Share link is reset to off on choosing Apple Photos
  (SL §2.1: never remembered).
- Nothing in Publish's dimming rules for those sections applies to a Photos run
  (§3.5).

### 3.3 Access: the states (R4, R5)

The state is read with the non-prompting status call when Apple Photos is chosen
(including at open), when the app becomes active while the sheet is up (so changing
the setting in System Settings and coming back is enough), and on **Check Again**. It
is never requested at launch or on opening the sheet (R4, AC4). Reading the status
is not a request (spike finding 1: `authorizationStatus(for:)` reads without
prompting); the engineer confirms that on the first build (P1).

| State | Shown under Destination | Publish |
|---|---|---|
| Not asked yet | `ⓘ macOS asks for permission the first time you publish.` | enabled |
| Authorized (a limited grant counts as authorized) | nothing | enabled |
| Denied | the denied block below, announced | dimmed |
| Restricted | the restricted block below, announced | dimmed |
| A status this build does not know | the denied block | dimmed |

**Denied block** (judgment on the layout; it mirrors PE's failed-check block, so
nobody learns a second pattern):

```
⚠ Adding to Photos is turned off
  Turn on Photos for this app in System Settings ▸ Privacy & Security ▸ Photos,
  then choose Check Again. Nothing was sent.
  [ Check Again ]  [ Open System Settings… ]
  ▸ Still off after you turned it on?
```

Opened:

```
  ▾ Still off after you turned it on?
    After the app is rebuilt or replaced, macOS can keep an old answer that no
    longer matches it. To clear it, paste this line into Terminal, then choose
    Check Again.
    tccutil reset Photos me.example.app             [ Copy Command ]
```

**Restricted block:**

```
⚠ Photos access is restricted on this Mac
  Something on this Mac, such as Screen Time or a management profile, doesn't let
  this app add photos, and the app can't change that. System Settings ▸ Privacy &
  Security ▸ Photos shows the current setting. Nothing was sent.
  [ Check Again ]  [ Open System Settings… ]
```

Why each piece (R5):

- **The route is in words and in a button.** The words always work; the button is a
  convenience (HIG Privacy: people can see and change their choice in Settings ▸
  Privacy, so the app points there and does not try to work around it). **Open System
  Settings…** opens the Photos pane of Privacy & Security
  (`x-apple.systempreferences:com.apple.preference.security?Privacy_Photos` is the
  long-standing deep link; the engineer checks it on this macOS, P1, and falls back to
  opening System Settings with `NSWorkspace` if the URL does not open, with no error
  shown: the words already said where to go). The ellipsis follows Apple's own
  "Open System Settings…" buttons; judgment, the HIG has no rule for it.
- **Restricted gets the same route** because R5 asks for it and the setting is where
  the person can see why. The text says plainly that the app cannot change it.
- **Denied is the common failure, and a stale grant looks like denied** (R5, R17,
  spike finding 6: an ad hoc rebuild may read as denied until the grant is cleared).
  The ordinary denied text must not accuse a person who did turn it on, so the stale
  case sits in a disclosure under it, closed, and says why it happens in one sentence.
  Only the denied block has it: a restriction is not a stale grant.
- **The command carries the running bundle's identifier**, `Bundle.main.bundleIdentifier`
  at run time, not `AppBranding.bundleIdentifier` and not a catalog string: a QA copy
  of the bundle has its own identifier and is its own privacy client (spike finding
  6), so the release identifier would clear the wrong entry. The line is
  `Text(verbatim:)` with `.textSelection(.enabled)`, in a monospaced 11 pt font; only
  the sentence around it is localized. No product name enters the catalog, and
  `BrandingTests` has nothing to flag.
- **Copy Command** is the one added control. Justification: the identifier is long,
  the person will paste it into Terminal, and a retyped identifier that is one
  character off clears nothing and says nothing. It reuses Copy Link's behavior: the
  button reads **Copied** for a moment (existing string) and announces **Command
  copied**. It copies the command text only, with no trailing newline.
- **Check Again** reads the state again and clears the block if it has passed. It is
  also what follows turning the setting on, so the person is never left to guess that
  they must reopen the sheet.
- **No pre-alert screen.** The sheet's captions are information on the form, not a
  step in front of the system alert, and there is no button that postpones the alert
  (HIG Privacy: a pre-alert view has one button that opens the alert; this design has
  none at all, Publish opens it).
- **Not determined is not an issue**: an `info.circle` line, not a warning, because
  nothing is wrong. It says the prompt is expected so it is not a surprise. It does
  not name the answer to give.

### 3.4 Files for Apple Photos (R8, R9, R18)

The Files section is PE §3.6's, unchanged, including the preset menu, the settings
page, the missing-watermark issue and the Description field. Only two captions
change, and the iCloud sentence is added.

- **Description** (judgment; the PRD is silent): kept. It is a file field. Typed text
  goes into each rendered file as Immich's does, which is "through the rendered
  file" in R8's sense and sets nothing on the asset. At a level that omits
  descriptions it is dimmed with **Not sent: Include is set to “‹level›”.** (existing
  string). Because Photos may not read a file's tags (P4), the Files caption below
  says Photos decides what it shows.
- **Files caption**, always, then one sentence per level:

| Level | Caption |
|---|---|
| All metadata | **Each file is added with its name. Ratings, flags and labels are never sent. Location is included. Photos decides which of a file's tags it shows.** |
| All except location | **Each file is added with its name. Ratings, flags and labels are never sent. Location is left out. Photos decides which of a file's tags it shows.** |
| Copyright and contact only | **Each file is added with its name. Ratings, flags and labels are never sent. The files carry only creator, copyright and contact details: no capture date, title, caption or keywords. The capture date is set on each photo as it is added.** |
| None | **Each file is added with its name. Ratings, flags and labels are never sent. The files carry no metadata, only the picture. The capture date is set on each photo as it is added.** |

  At the last two levels the capture date is the one value besides pixels that leaves
  the app (spike finding 3), so the caption states it where the person chooses the
  level (R9). A photo with no capture date at all gets none set.
- **iCloud sentence** (R18, AC17), an `info.circle` line under the destination, shown
  whenever Apple Photos is chosen, never dismissed: **If iCloud Photos is on,
  published photos are uploaded to iCloud with everything in the file.** It sits with
  the destination, not with Files, because the fact is about where the photos go.
  Judgment: one sentence, always visible, no warning icon; it is a fact about the
  destination, not an error.
- **Held string, not shipped** unless P4 shows it: **Photos may show this time in
  another time zone.** (R9's known risk). A string that warns of an unverified
  behavior would worry people for no known reason. If P4 shows a shift, it joins the
  Copyright-only and None rows by a ruling recorded here (§15); until then the user
  guide's published text says nothing about time zones either.
- **Place of Photos' own handling**: nothing in the sheet claims what Photos displays
  for title, caption, keywords or place; those are P4.

### 3.5 Pressing Publish (R4, R5, R7)

PE §3.8 stands. For Apple Photos the order is fixed:

1. **Publish N Photos** pressed: the button bar shows a spinner and **Checking…**,
   the form is dimmed, Cancel stays on (PE §3.8).
2. **Access.** The app reads the state. Authorized: go on. Denied or restricted: the
   block of §3.3 shows in the sheet, Publish is dimmed, nothing is rendered, recorded
   or sent, and the sheet stays. Not asked yet: the system prompt is requested now
   and the button bar reads **Waiting for permission…** until it is answered.
   - **Allow**: go on to step 3.
   - **Don't Allow**: the sheet stays and shows the denied block, announced, so the
     route is in front of the person at the moment it matters.
   - **Cancel or Esc while the prompt is up**: the sheet closes and nothing runs. The
     prompt stays on screen until answered, as the system owns it; its answer is
     remembered by macOS and the next Publish finds it. Judgment: a person must be
     able to leave, and nothing was sent.
3. **Records and the question.** Photos published before: §4's alert. Then the sheet
   closes and the run starts.

Publish is dimmed while: no destination is chosen; access is denied or restricted; a
settings issue stands (the missing watermark); a publish is running; or confirming.
Nothing about albums, stacking or share links applies. The access check comes before
the question so that no one answers Skip or New Copy and is then refused.

### 3.6 What is remembered (R19, AC18)

- **Per destination**: the render settings and the preset they match, saved when a run
  starts, never on Cancel. Apple Photos starts, the first time, with a copy of
  Export's current settings, like a server never published to (PE §3.7), and never
  writes back into Export's.
- **Also remembered**: which destination was last published to (§3.1), saved when a
  run starts.
- **Never remembered**: the description; the share-link option; the Skip or New Copy
  answer (RI-1).
- Where the values live is the engineer's (PRD open question 1); this section fixes
  only the behavior: quit, reopen, choose Apple Photos, and its settings are back.

## 4. Skip or New Copy (R7, AC6)

The PE §8 alert on the sheet, once per run, with **Skip** the default (Return), **New
Copy**, **Cancel** (Esc). Neither button is destructive-styled; a new copy cannot be
removed by the app, so the reflex answer is the one that adds nothing (HIG Alerts: do
not make the riskier choice the default; verbs for buttons).

> **3 photos were published before**
> Skip leaves them out. New Copy adds them to Apple Photos again as new photos;
> nothing already in your library is replaced or deleted. The app knows only that it
> published them before, not whether you have deleted them since. The other 9 photos
> are published either way.
>
> [ Skip ] [ New Copy ] [ Cancel ]

- One published photo: title **1 photo was published before**; message **Skip leaves
  it out. New Copy adds it to Apple Photos again as a new photo; nothing already in
  your library is replaced or deleted. The app knows only that it published it before,
  not whether you have deleted it since.** The last sentence is left out when every
  photo has a record, as PE's is.
- **Wording rules (R7).** No Apple Photos string says "in Photos" or "already there",
  and none claims a photo is present: records mean "published before", and the app
  cannot tell a deleted or restored library from a present photo (spike finding 5).
  The phrase "published before" is in the title. The deleted-in-Photos scenario is
  answered by the message itself: New Copy puts it back. A test can list every Photos
  string and assert both banned phrases are absent (§11, D14).
- **Why the name "Apple Photos" is in the message and not the title**: the title is
  two lines at most (HIG Alerts: titles that wrap past two lines are too long), and
  the destination is the one the sheet shows.
- The same digest rule as Immich decides which photos are asked about (R7). An
  edited photo is not asked about.
- The alert closes unanswered when the chosen destination is removed or changed, as
  PE D-13 and D-15 rule for a server. For Apple Photos only the destination being
  switched to a server applies, which cannot happen while the alert is up.

## 5. While it runs (R10, AC9)

The same Activity job, with the same Stop, **File ▸ Stop Publishing** (⌘.) and quit
question; not on the undo stack; one publish at a time across destinations (PE §9).

| Place | Text |
|---|---|
| Job title (toolbar form, results title) | **Publish to Apple Photos** |
| Starting a retry, and any check | **Checking access to Photos…** (indeterminate, Stop enabled) |
| Rendering | **Rendering 3 of 12** (unchanged) |
| Handing over | **Adding 3 of 12** (in place of "Uploading") |
| Ending, an add in hand | **Stopping. Waiting for Photos to finish adding…**, spinner, Stop dimmed |
| Ending, nothing in hand | **Stopping…** (unchanged) |
| Quit alert message | **Photos already added to Apple Photos stay there. Photos that failed can't be retried after quitting, and the rest are not published.** Title and buttons unchanged: **Quit While Publishing?**, **Keep Publishing**, **Stop and Quit** |

- **Stop** (R10): the add in hand is recorded; later photos are not sent. PhotoKit
  cannot cancel a change in progress, so the ending waits for it, for **at most the
  10 s** PE §9 allows at quit, from the moment the run starts ending. Nothing
  restarts or extends that. A change committed and answered inside the bound is
  recorded and counts as published; an answer that does not come in time leaves the
  photo counted as not published, and the photo may be in Photos without a record. A
  later publish of it as New Copy then makes a second one (the user guide says so,
  §10; RI-3). Judgment, matching PE R17's footing: a bounded wait keeps Stop and Quit
  from hanging on a framework call the app cannot interrupt.
- **Stop during the permission prompt** cannot happen in a first publish: the prompt is
  raised in the sheet, before the job exists, and its control is Cancel (§3.5). During
  a **retry**, the access check is the job's own checking phase: a Stop there is PE
  D-10's (not an ending; the run stays as it was; no message; **Stopping…** until the
  check returns), and a prompt that is still up when the run is called off is simply
  answered later, with no effect on the run.
- **Publish and the Photos menu items stay unavailable** until the run has ended, as
  PE ruled: the menu item, toolbar item, context-menu item and **Retry Failed**
  (**A publish is already running.**).
- **Edit Server… / Remove Server…** are not involved: there is no server.

## 6. Results and Retry Failed (R11, R12, AC10, AC11)

No alert and no sheet appears by itself, whatever stopped the run (PE §10; the one
exception, a run that made a share link, is not reachable here). The Activity item
keeps its warning mark until read.

### 6.1 The Activity row and the Publish Results sheet

Every line and section of PE §10.1 and §10.2 applies unchanged where it can; the
rest never show, since they are drawn only for a count above zero and Apple Photos
cannot produce them: **already on the server** and its three reasons, **stacked**,
**not stacked**, **on the server but not finished**, the Share Link section, **Already
There, Nothing Else Done**. The sheet's header is **Publish to Apple Photos** and the
**Run** pop-up's rows read **‹time›, Apple Photos** (the run's destination name where
a server's name was). **Published** counts photos Photos accepted.

Only the two lines below differ for a person's own Stop and for a fault:

- Stop by the person: **Publishing stopped. Photos added to Apple Photos: 5 of 12.**
  (two numbers, no noun after them, as PE D-6).
- A fault stops the run: **Publishing stopped: ‹title›.** with the titles below. For
  an access stop one more line follows it, only for that stop, so the way out is in
  the row and not only in the sheet:

| Stop (R12) | Title after "Publishing stopped:" | Extra line in the Activity row and results header |
|---|---|---|
| Access denied during the run | **Access to Photos was turned off** | **Turn it on in System Settings ▸ Privacy & Security ▸ Photos, then choose Retry Failed.** |
| Access restricted | **Access to Photos is restricted on this Mac** | **System Settings ▸ Privacy & Security ▸ Photos shows the current setting.** |
| Library offline | **The Photos library isn't available** | **Its disk may not be connected. Connect it, then choose Retry Failed.** |
| Library switched | **The System Photo Library was switched** | none |

- A retry whose access check fails is a stop at that check and reads the same
  (PE D-5): **Publishing stopped: Access to Photos was turned off.** The title is the
  one the sheet would show for that state (**Adding to Photos is turned off** there;
  the two differ in tense on purpose: the sheet describes the current setting, the
  results describe what happened to the run).
- The extra line is plain text: neither the Activity row nor the results sheet gains a
  button. Opening Publish… gives the block and its **Open System Settings…** (§3.3).
  Judgment: adding a button to a message row would be new chrome for a rare event.

### 6.2 Per-photo failures

Appended to PE §10.2's table; the render, offline, unreadable, removed-from-library
and record sentences are reused as they are. Where Photos gave a reason, it follows
the sentence, as the system's words, selectable, cut at 200 characters.

| Cause (R12) | Sentence |
|---|---|
| Not enough space | **not published: there isn't enough free space to add it.** |
| Invalid file | **not published: Photos couldn't use the file.** ‹system reason› |
| Interrupted, bound reached | **not published: Photos was interrupted while adding it, even after trying again.** |
| Any other Photos error | **not published: Photos couldn't add it.** ‹system reason› |
| The photo that met an access stop | **not published: access to Photos was turned off.** or **…is restricted on this Mac.** |
| The photo that met a library stop | **not published: the Photos library isn't available.** or **…the System Photo Library was switched.** |

A photo not yet handed over when a fault stops the run is counted under **Not
published because publishing stopped**, as for Immich, and is what **Retry Failed**
covers after a fault (PE §10.3). After the person's own Stop it is not.

### 6.3 Retry Failed (R11)

PE §10.3 as ruled, minus the refusals that need a server. It repeats only unfinished
photos, with the run's destination, settings and description, and asks no Skip or New
Copy question. Its access check is the job's first phase (§5), so a retry after
turning access back on needs nothing else. **A publish is already running.** is the
only refusal that can apply.

## 7. The usage string and the other plist text (R15, AC14)

`Support/Info.plist` only, never the importer's. Plain English, no product name,
because plist strings take no argument.

**`NSPhotoLibraryAddUsageDescription`:**
**This app adds the photos you publish to your Photos library. It can't see, change or delete anything already in your library.**

- HIG Privacy: a brief, complete, active sentence in sentence case with a period,
  specific about use. This is two short sentences; the second says what the add-only
  level means, which is what the person is judging when they decide. It replaces the
  spike's proposed wording, which began with a bare verb.
- The prompt shows this text after the app's name and above Allow and Don't Allow;
  how macOS 27 words the rest is unverified (P1). `NSPhotoLibraryUsageDescription`
  is not added: nothing asks for read-write.
- `NSLocalNetworkUsageDescription` stays as PE §4.1 ruled it; it is about servers and
  needs no change.

## 8. Strings

New keys for the String Catalog, entered by hand. Rows marked "plural" need
plural variations; none holds two numbers (the compiler inflects only a first one,
PE D-6). "Apple Photos" is a catalog string, so it can be localized (Apple's own
name for the app varies by language); **Photos** alone, in running text, names the
same app. No string contains the product name. Reused existing strings are not
repeated: **Check Again**, **Copied**, **Skip**, **New Copy**, **Cancel**, **Keep
Publishing**, **Stop and Quit**, **Quit While Publishing?**, **Rendering ‹n› of
‹total›**, **Stopping…**, **Published ‹n› photos.**, **‹n› were skipped.**, **‹n›
videos were left out.**, **‹n› failed.**, **‹n› were not published because publishing
stopped.**, **No photos were published.**, **The other ‹n› photos are published
either way.**, the settings summary pieces, **Not sent: Include is set to “‹level›”.**,
and PE's record, render, offline, unreadable and removed-from-library sentences.

| Where | Text | Notes |
|---|---|---|
| Sheet: section and row | **Destination** | replaces Server for the section and the row; the Server sheet keeps its own |
| Sheet: pop-up item | **Apple Photos** | |
| Toolbar tooltip | **Publish the selected photos to Apple Photos or a server** | replaces the old tooltip |
| Destination caption | **Photos are added to your Photos library as new photos. This app can't see, change or delete anything already in it.** | |
| iCloud sentence | **If iCloud Photos is on, published photos are uploaded to iCloud with everything in the file.** | R18 |
| Not asked yet | **macOS asks for permission the first time you publish.** | |
| Publish pressed, request open | **Waiting for permission…** | button bar |
| Denied: title | **Adding to Photos is turned off** | |
| Denied: detail | **Turn on Photos for this app in System Settings ▸ Privacy & Security ▸ Photos, then choose Check Again. Nothing was sent.** | |
| Restricted: title | **Photos access is restricted on this Mac** | |
| Restricted: detail | **Something on this Mac, such as Screen Time or a management profile, doesn't let this app add photos, and the app can't change that. System Settings ▸ Privacy & Security ▸ Photos shows the current setting. Nothing was sent.** | |
| Button | **Open System Settings…** | |
| Disclosure label | **Still off after you turned it on?** | |
| Disclosure text | **After the app is rebuilt or replaced, macOS can keep an old answer that no longer matches it. To clear it, paste this line into Terminal, then choose Check Again.** | the command itself is `Text(verbatim:)` |
| Button | **Copy Command** | |
| Announcement | **Command copied** | |
| Files caption, base | **Each file is added with its name. Ratings, flags and labels are never sent.** | |
| Files caption, All | **Location is included. Photos decides which of a file's tags it shows.** | appended to the base |
| Files caption, All except location | **Location is left out. Photos decides which of a file's tags it shows.** | appended |
| Files caption, Copyright and contact only | **The files carry only creator, copyright and contact details: no capture date, title, caption or keywords. The capture date is set on each photo as it is added.** | appended |
| Files caption, None | **The files carry no metadata, only the picture. The capture date is set on each photo as it is added.** | appended |
| Alert title | **‹n› photos were published before** | plural: **1 photo was published before** |
| Alert message | §4's two forms | singular and plural; the "other ‹n› photos" tail is the existing string |
| Job title, results header | **Publish to Apple Photos** | |
| Activity detail | **Checking access to Photos…** | |
| Activity detail | **Adding ‹n› of ‹total›** | |
| Activity detail | **Stopping. Waiting for Photos to finish adding…** | |
| Quit message | **Photos already added to Apple Photos stay there. Photos that failed can't be retried after quitting, and the rest are not published.** | |
| Stop line | **Publishing stopped. Photos added to Apple Photos: ‹n› of ‹total›.** | two numbers, no noun |
| Stop titles | **Access to Photos was turned off**; **Access to Photos is restricted on this Mac**; **The Photos library isn't available**; **The System Photo Library was switched** | after "Publishing stopped:" |
| Stop extra lines | the three in §6.1's table | |
| Failure sentences | the six in §6.2 | |
| Plist | the sentence in §7 | plain text in `Support/Info.plist`, not the catalog |

## 9. Keyboard, accessibility, appearance

- Return is Publish, Esc is Cancel, as PE §13. The destination pop-up, the state
  buttons, the disclosure and **Copy Command** are system controls in the form's tab
  order. The disclosure opens with Space.
- The denied and restricted blocks are announced when they appear and when their
  words change, through `AnnouncedIssue`'s pattern, and their text is also the
  Destination pop-up's hint. **Copy Command** announces **Command copied**. Progress
  and the **Waiting for permission…** line are status elements. Colour is never the
  only signal: every issue is an icon and words.
- No new colour, glass or motion; the sheet is the existing one and takes the
  system's appearance and Increase Contrast, Reduce Transparency and Reduce Motion
  as it did. The command is monospaced at 11 pt; the HIG's smallest recommended Mac
  size is 10 pt.
- VoiceOver, macOS 15 and macOS 26 are not asked of the owner; no macOS 15 tailoring.

## 10. The user guide (the engineer's)

It must use these terms and say these facts. Wording beyond the strings above is the
engineer's.

- Terms: **Destination**, **Apple Photos**, **published before**, **Open System
  Settings…**, **Check Again**, **Copy Command**, **System Photo Library**.
- Facts: add-only access, asked for the first time you publish to Apple Photos; the
  app never reads, changes or deletes anything in Photos and creates no album; every
  publish adds new photos; Skip or New Copy rests on the app's own record of what it
  published, so a photo you deleted in Photos is still offered as Skip and New Copy
  puts it back; the capture date is set on the photo at Copyright and contact only
  and at None; iCloud Photos uploads what is published; Photos decides which of a
  file's tags it shows; a rebuilt or reinstalled app can read as denied until the
  grant is cleared, and how; if publishing ends just after a photo was handed to
  Photos, the photo may be in Photos with no record, and publishing it again as New
  Copy makes a second one (PE R17's counterpart; RI-3); a switched or restored System
  Photo Library is not noticed.

## 11. Debug-script checks

The engineer names the commands. The review needs to drive, against the fake
destination, and print:

| # | Check | Covers |
|---|---|---|
| D1 | Open the sheet with no server saved: Destination reads **Apple Photos**; no Album, Show in, Share Link or Stacking section; the form's text listing | R1, AP1, AP2 |
| D2 | With a server saved and last published to: it is preselected; choose Apple Photos and back: its album, stacking and visibility choices are as they were, share link off | AP2, AP11 |
| D3 | Print the pop-up's items in a launch with the fake and in one with no destination: Apple Photos listed, and not listed | §2 |
| D4 | Fake in each state, set from the script: not asked, authorized, denied, restricted. Print the lines under Destination, the buttons present, Publish's enabled state, and the number of status reads and requests made: none requested at open | R4, R5, AC4 |
| D5 | Not asked: press Publish; print the button bar (**Waiting for permission…**), then answer allow and deny from the script; allow proceeds to the question or the run, deny shows the denied block and starts nothing | §3.5 |
| D6 | Denied: print the block, open the disclosure and print the command (it carries the running bundle's identifier, not the release one for a copy); press **Copy Command**, print the pasteboard; change the fake to authorized, send the app-activated event, print that the block is gone; press **Check Again** and print the same | AP4, AP5 |
| D7 | Press **Open System Settings…** with the fake's settings opener: print the URL asked for (the fake, not the real System Settings, in a scripted launch) | AP6 |
| D8 | Cancel while the request is open: print that the sheet closed, no job, no records | §3.5 |
| D9 | Skip or New Copy: print the alert's title and message at 1 and at 3 photos, and with every photo published; assert "published before" present and "in Photos" and "already there" absent from every Photos string in the catalog | R7, AC6 |
| D10 | A run: print the Activity title and detail at each phase (**Checking access…** on a retry, **Rendering**, **Adding**), and the row's lines at the end | §5, §6 |
| D11 | Stop with the fake holding an add: print **Stopping. Waiting for Photos to finish adding…**, Stop dimmed, **File ▸ Stop Publishing** dimmed, Publish refused; release the add inside the bound and print the record and the counts; again with the add held past the bound and print that the photo is not counted as published | R10, AC9 |
| D12 | Quit during a run: print the alert's text | §5 |
| D13 | Each fake error: denied, restricted, library offline, library switched, no space, invalid file, interrupted until the bound, interrupted once then fine: print the Activity lines, the results sections and the sentences, and that the first four stop and the rest do not | R12, AC11 |
| D14 | The text listing of the Apple Photos sheet and results, with every metadata level chosen in turn: the Files caption of §3.4's table is printed for each, and the iCloud sentence is present | R18, AC17 |
| D15 | Retry Failed after two failures and after an access stop with access restored: print the photos retried and that no question is asked | R11, AC10 |
| D16 | Quit and reopen: print the destination and its settings | R19, AC18 |
| D17 | Publish to a server and then to Apple Photos with the fake: print that the second run's question is not asked about the first's records | AC19 |
| D18 | The Publish Results **Run** pop-up with a server run and a Photos run: print the row labels | §6.1 |

## 12. Manual checks

For a person at the built bundle, in the order of the PRD's safety list (a second
user account with an empty Photos library and no iCloud, a macOS 27 virtual machine,
or the owner's own library with a few synthetic photos). P1 to P8 of the PRD stay as
they are; these add what the design asks a person to look at. No VoiceOver and no
macOS 15 or 26 checks.

- M1. The sheet with Apple Photos chosen at the smallest window the sheet allows, in
  each state (not asked, denied, restricted, authorized): nothing clipped, the
  disclosure opens inside the form and scrolls into view.
- M2. Keyboard only, from ⌥⌘E to a finished run: Tab to Destination, choose Apple
  Photos, Publish; Space opens the disclosure; Return and Esc as ruled.
- M3. **Open System Settings…** lands on Privacy & Security ▸ Photos on this macOS,
  or on System Settings if the deep link fails, with no error shown (with P1).
- M4. The permission prompt's wording with the §7 string inside it, read as a whole
  (with P1).
- M5. **Copy Command** pasted into Terminal clears the grant for the running bundle,
  and **Check Again** (or reopening the sheet) then shows not asked or authorized.
  Record whether the app had to be relaunched (with P2); if it did, the disclosure
  text says so by a ruling here.
- M6. A Don't Allow, then turning access on in System Settings and returning to the
  app: the denied block goes without any button pressed (the activation read), and
  Publish works (with P1).
- M7. The Activity row, the Publish Results sheet and the quit alert for a real run,
  by eye, including an access stop made by revoking access mid-run if that can be
  done safely.
- M8. The Skip or New Copy alert and the Files caption at each level, read for
  tone, and that "published before" reads naturally.

## 13. For the engineer (assumptions and things to settle against the code)

Not decisions; things to settle or confirm. Report any addition as a Design question.

1. **Status reads** at choose, at activation and on Check Again are the only
   PhotoKit calls before Publish; no request is made before step 2 of §3.5. Treat a
   limited status as authorized and an unknown status as denied (`@unknown default`).
2. **Destination model.** `PublishModel`'s `service` and `serviceID` are Immich-shaped.
   The sheet needs a destination that is either a server or Apple Photos, a run needs a
   display name for the job title and the **Run** pop-up, and `PublishText.jobTitle`,
   `detail`, `quitMessage`, `stopTitle`, `failure` and the count lines take that
   destination. The shape is the engineer's (PRD open question 2).
3. **Hidden sections' state.** Share link goes off on choosing Apple Photos. A hidden
   Immich control never alters a Photos run, and Publish's dimming rules for them are
   skipped.
4. **Banned phrases.** Add a test that gathers every Apple Photos string and asserts
   neither "in Photos" nor "already there" appears (AC6); the Immich strings are not
   scanned.
5. **The command.** `Bundle.main.bundleIdentifier`, fallback `AppBranding.bundleIdentifier`
   if it is nil; `Text(verbatim:)`; not a catalog entry.
6. **Settings opener** goes through an injectable closure so the debug script can
   check the URL without opening System Settings (R14).
7. **Remembered choices.** Last destination and per-destination settings; storage and
   any migration are the engineer's (PRD open question 1). If a catalog row with no
   address or key is chosen, `remotePublishSettings` readers elsewhere must not treat it
   as a server.
8. **Import window.** Records for Apple Photos have a fixed address that no server has;
   confirm the window's "In Library" reads and the address-change warning ignore them.
9. **Removed strings.** **Add a Server to Publish To** and **Photos are published to
   an Immich server.** leave the catalog with their only use; check
   `LocalizationTests` for unused keys.
10. **The stop bound.** The 10 s wait is PE's constant, shared; do not add a second.

## 14. Requirements issues (for the product manager)

All three resolved by the owner on 2026-12-03; each confirms the design's reading.

**RI-1. R19 lists "Skip or New Copy default" among remembered choices.** R7 says Skip
is the default, and Immich does not remember the answer: it is asked every time with
Skip pre-selected, because the reflex answer should be the one that adds nothing.
*Resolved 2026-12-03:* Skip or New Copy is asked every run, Skip is the default, and
the answer is not remembered. What is remembered is the render settings, the preset
and the last destination. AC18 ("the choices made for this destination are back")
covers those. The PRD's R19 is being amended to match.

**RI-2. R16 says Immich publishing is unchanged, and R1 puts Apple Photos beside the
servers.** Two visible changes follow that are not behavior but are visible: the
section and row are labelled **Destination** where they said **Server**, and the "No
saved server" state of the sheet can no longer appear (Apple Photos is always a
choice). *Resolved 2026-12-03:* "Immich unchanged" means what an Immich run does,
not what the sheet is called. The **Destination** label and the loss of the "No saved
server" state are accepted as part of R1.

**RI-3. R10 says a photo already handed to Photos when Stop arrives is recorded, and
PhotoKit cannot cancel a change in progress.** The design waits for the add in hand
for at most 10 s, like Immich's quit wait. A change that answers later than that is not
recorded, so the photo may be in Photos with no record, and a later New Copy makes a
second one. *Resolved 2026-12-03:* the 10 s Stop bound and its consequence (a photo
in Photos with no record, so New Copy can make a second) are an accepted known limit,
stated in the user guide as Immich's R17 is.

## 15. Rulings

None yet. The next rulings (engineer's Design questions, the held time-zone string
after P4, the relaunch note after M5) are recorded here as numbered sections the
engineer can cite.
