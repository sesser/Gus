# In-app help: design review

Owner: apple-ui-designer. Date: 2026-12-04. Issue: #107 (Routine). Branch
`feature/in-app-help`, reviewed at `64d8b71`.

Reviewed against [`design.md`](design.md), the PRD (issue #107's body, as set
2026-12-04), and the HIG. I read: `status.md`; the edited `docs/USER_GUIDE.md`
(structure, markers, the opening, the About and Data locations topics, the
whole importing chapter); `Sources/PhotoUI/Help/HelpCommands.swift` with its
wiring in `PhotoApplication.swift` and `ImporterApplication.swift`, the
`%@ Help` catalog entry and both `Info.plist` keys; the generated library
book (`build/Gus.app/.../Help.help`: `Info.plist`, `help.css`, the contents
page, nine topic pages read in full, and searches across all pages for every
description, cross-reference link and remaining "above" and "below") and the
importer's whole book. I did not
open Help Viewer (a separate app the debug script cannot see; the checks are
M1 to M10). I did not refetch the HIG: the design read it today and the Help
menu, shortcut and Help-content guidance it cites has not changed in the
hours since.

## Verdict

**Pass, with one low-severity finding.** The Help menu is what the design
asked for, built on the fallback the design allowed and for the reason it
named; the book is plain, relative-unit, system-color HTML that will look
like Apple's own pages; the guide's structure, markers and links hold; and
the importer's book is a true subset that states nothing the importer lacks.
Whether Help Viewer registers and opens the books is not something a review
of files can prove: M1 and M3 decide it.

## Rulings on the engineer's Design questions

Recorded in `design.md` §14 so the engineer can cite them.

1. **Immich import (137 lines) and publish (128 lines) stay single pages
   (§14.1).** Accepted, and §5.1 item 1 is amended: a topic past about 120
   lines with no sub-leads of its own stays whole. Splitting would need
   headings the guide does not have, cut at paragraph edges where the
   longest paragraph is about 60 lines, so the pages would still be walls of
   text. The fix that works is an authored lead per paragraph, which is the
   readers' pass the owner declined to file. It is a known limit.
2. **"Columns: key, grid, loupe." stays (§14.2).** Do not special-case it:
   the same cause gives weak descriptions on Culling and filtering and Data
   locations, and one cure fixes all three.
3. **Book icon (Q-E2) does not matter (§14.3).** A Should; the failure mode
   is Help Viewer's default, and a wrong icon key fails silently, so do not
   build it blind. Judgment: I have not seen current Help Viewer's use of the
   icon, so it is unverified; M1 and M3 show what it displays, and only
   something that looks broken becomes a bug issue.

## Design requirements

| # | Requirement | Result | Notes |
| --- | --- | --- | --- |
| §2.1 | Help menu: search field (system), **‹name› Help**, separator, **About ‹name›**; titles from the running app's name; no ellipsis | Pass in code; order on screen M1 | `HelpCommands` holds the whole group; both apps list it; the importer passes `importerDisplayName`. The search field is the system's (`helpmenu` reports the menu is the help menu) |
| §2.1 | No key equivalent on either item | Pass in code; M2 | No `keyboardShortcut` on either button. See M10 for what happens if ⌘? does nothing |
| §2.2 | Fallback taken because the system item had ⌘? and was enabled with no book | Pass | Both reasons are the design's own tests. One owner of the group; `AboutCommands` now owns only the app menu's About (its comment says so) |
| §2.2 | Enabled exactly when the bundle declares a book; no window or focused value needed | Pass | `.disabled(!HelpBookDeclaration.isDeclared())`; no `@FocusedValue`; `NoBook.app` copy showed it dimmed |
| §2.2 | Library and importer books have different titles | Pass | "Gus Help" and "Gus Importer Help", different `CFBundleHelpBookName` values via the bundle identifiers |
| §2.3, §9 | Name only from brand values; one catalog key `%@ Help`; book text not in the catalog | Pass | Catalog entry present with the design's comment; the product name appears in `index.html`, the book's `Info.plist` and nowhere else |
| §3.1 | Contents page is the home page; `h1`, lead, one `h2` and list per chapter, no cover, no new copy | Pass | 52 topics in 7 chapters; importer one chapter, three topics |
| §3.2 | Topic page: Contents link at top and foot, one `h1`, Previous and Next across chapters | Pass | Read on the pages I opened; the first and last topics drop the missing neighbour (About the importer, Import options, Data locations) |
| §3.3 | `<title>` is the topic alone; description about 150 characters or fewer, cut at a word boundary; contents page titled "‹name› Help" | Pass | Every description in both books is a sentence or a word-boundary cut ending in an ellipsis. Quality of some is poor (ruling 2); that is the guide, not the converter |
| §4.1 | System font, relative units only, weight steps, no web fonts, `lang="en"` | Pass | `help.css`: `-apple-system, system-ui`; every size in `rem`/`em`; `font-weight: 600` for `h1` to `h3` and `strong`. The `code` rule uses the `font` shorthand, which resets line height; harmless here |
| §4.2 | One column about 40rem, centred, 1.5rem side padding; tables in a scrolling wrapper with `th scope="col"` | Pass, one low finding (F2) | `main { max-width: 40rem }`; `.table { overflow-x: auto }`; header row present |
| §4.3 | `color-scheme: light dark`, `<meta>` as well, CSS system colors, no fixed hex | Pass; contrast on screen M5 | `Canvas`, `CanvasText`, `LinkText`; the neutral `rgba` for rules and `code` only |
| §4.4 | Links underlined, text is the destination's name, focus ring left alone, no web links | Pass | `a { text-decoration: underline }`; no `outline` rule; no `http` link anywhere in either book (test and my reading) |
| §4.5 | `main`, `nav` landmarks with labels, one `h1`, headings in order, no script | Pass | Three labelled `nav`s ("Contents", "Book", "Topics") |
| §4.6 | Custom styling justified | Pass | 20 lines, no component of its own |
| §5.1, §5.2 | Topics as the map says: unique sentence-case titles, ellipsis stripped, chapters in task order | Pass | All 52 titles match the map one for one. Note the contents page has a chapter "HDR" whose first topic is also "HDR" (see Improvements) |
| §5.3 G1, G6 | Opening corrected, one sentence about Help | Pass on content, see F1 | The lead no longer names the README or a stale feature list |
| §5.3 G2 | Headings and regrouping, whole blocks moved | Pass | Word-by-word comparison with `e6efb7f` is in `status.md`; spot-read of the moves agrees |
| §5.3 G3 | Retitles: the two "Publishing again", "Importing from a card or folder" | Pass | |
| §5.3 G4, §7.1 | Thirteen cross-references as links, "below" and "above" gone where they crossed pages | Pass | I counted thirteen in the library pages; the eleven remaining "above" and "below" are same-page (Comparing two photos, Export, Masks "the sliders below", Publishing's "described above" now on the same page as its paragraph) or mean position on screen (Black & White's "row ... above the sliders", Spots, HDR's "above white"). The one differing from my table (Presets links two topics, not three) is right |
| §5.3 G5, §13 RI-1, RI-2 | Marked regions; eight developer sentences not in the book | Pass | No `photocli`, `swift run`, README or Scripting in either book. About's version-line sentence is cut whole |
| §6 | Importer's book: About the importer, Importing from a card or folder, Import options; nothing it lacks | Pass | No Settings, project, library-marking, servers or Immich sentence on the two import pages; About the importer states what it is not, once |
| §7.2 | No link leaves the book | Pass | |
| §8 | Terms check | Pass, one low | Table below |
| §10.1 | `helpmenu` prints enabled state and key; dimmed without a book | Pass | Per `status.md`'s runs; the probe's output is the evidence |

## Terms check (RI-5): the edited guide against the UI

I checked the guide's menu paths, commands and shortcuts in the importing
chapter against `ImportCommands`, `ImportWindow`, `LibraryCommands` and the
catalog (**Import from Card or Folder…**, **Add Folder Without Copying…**,
**Choose Folder…** ⌘O, **Rescan** ⌘R, **Deselect All** ⇧⌘A, **Show Videos**,
**Import N Photos**, **Stop** ⌘., **Changed on Disk**, the options inspector
⌥⌘I, the importer's **Job**), and the new About the importer, About and Data
locations text.

| # | Result | Notes |
| --- | --- | --- |
| T1 | Fixed | "Turn that off in **Settings**" is its own library-only sentence; the importer's page has no Settings |
| T2 | Fixed | "It also sets the project" is library-only; the importer's options page is clean |
| T3 | Fixed | The In Library sentence is library-only |
| T4 | Fixed | "under **Changed on Disk** in the sidebar's Library section"; the sidebar row exists |
| T5 | Fixed | Two distinct "Publishing again to ..." titles |
| T6 | Fixed | "Importing from a card or folder" for the paragraph; the menu item keeps its own name |
| T7 | Fixed, with F1 | The opening is true now; its "first item" wording is not (F1) |
| T8 | Left | "pick all or none" beside **Select All** and **Deselect All**: low, accepted |
| T9 | Left | "⌘O chooses another folder" without naming **Choose Folder…**: low, accepted |
| T10 (new) | F1 | "the first item of the **Help** menu": the first row is the system's search field |

New text checked: About the importer says the importer "has no servers, no
Settings and no catalog" and "marks no duplicates": all true of
`ImportCommands(includesLibraryItems: false)` and of `SCOPE.md`. The About
topic's "**Help ▸ About** ... is the same item" is still true with the new
order.

## Findings for the engineer

**F1 (Low, terms): the opening's "first item of the Help menu".** In the
Help menu the first row is the search field and **‹app name› Help** is the
item under it, so the sentence points a reader at the wrong row. In
`docs/USER_GUIDE.md` line 4 to 5, say what the menu shows instead, in the
guide's own convention for the app's name (the About topic writes "About
followed by the app's name"; other topics use ‹name›): "In the app, **Help ▸
‹app name› Help** opens this guide, and **Help ▸ Search** finds its topics."
This is the corrected opening RI-3 allows (G1). Rebuild so both books pick
it up (`editFlowsThrough` already covers the guide-to-book path).

**F2 (Low, judgment: WebKit does not make a scrolling area keyboard-focusable
the way some browsers do): the table wrapper and long tokens.** Two cheap
changes in the converter and `help.css`:

- The `.table` wrapper scrolls sideways at a narrow window width (M4) but a
  keyboard-only reader cannot reach it to scroll. Emit it as
  `<div class="table" role="region" aria-label="‹the topic's title›" tabindex="0">`
  (the title is already known to the generator) and leave the focus ring
  alone, per design §4.4.
- Add `overflow-wrap: anywhere` to `code` and `td`, so a token with no
  break (the path in Data locations, a template token) wraps instead of
  pushing the page wider than the window.

Neither changes a test's meaning; `nothingIsLoadedFromOutside` and the
structure tests stay as they are. If the engineer judges F2 not worth a
second review pass, say so in `status.md` and I will not hold the branch on
it: it is the only one of the two I would call optional.

## Improvements (judgment, not violations)

- **The contents page has "HDR" as a chapter and as its first topic.** The
  heading reads twice in a row. Retitling the chapter (for example "HDR
  photos and merges"; the guide's `##` heading) is a heading edit RI-3
  allows. Low value; do it only with a guide edit already open.
- **Weak search descriptions follow from the guide's shape.** Culling and
  filtering opens "Changes are saved to the catalog immediately." on a page
  where "Changes" has no antecedent (the sentence followed the keyboard table
  in the guide); Keyboard shortcuts and Data locations are similar. This is
  the clearest case for the readers' pass; it is outside this feature's
  non-goal and the owner has declined it, so no action here.
- **Dense pages.** Black & White is two paragraphs of about 3,000
  characters; the book reads as the guide does. Same cause, same answer.

## What's working

- The explicit Help item with a dim state is the better outcome than the
  system's item here, and the code comment records why. Keep the
  one-owner-of-the-group shape.
- The pages: one stylesheet of twenty lines, no color of its own, no image or
  script, links that say where they go, Previous and Next at the foot. Do not
  add chrome.
- The marker design is invisible on GitHub, composes, and is checked by two
  independent scanners; the importer's book is exactly three topics and a
  test fails if a new chapter leaks into it.
- Rebuilding from the guide with a hard stop on a broken link, rather than
  shipping a partial book (R7).

## Requirements issues

**None blocking.** One for the product manager, optional: the non-goal "no
rewrite of the guide's content" has no room for one-word antecedent fixes
(Culling and filtering's "Changes ...", see Improvements). Ask only if the
owner wants these; otherwise this stays a known limit and is already covered
by the declined readers' pass.

## Manual checks (for QA to collect)

None needs VoiceOver, macOS 15, macOS 26, or a scripted activated
`open -W -n` launch. The owner starts the bundle the way they usually do,
with a scratch library or their own. M1 to M9 are `design.md` §10.2's, as
`status.md` lists them; the ones that decide whether the feature works are
M1 and M3. Added by this review:

- **M1.** Library app: Help menu shows the search field, **Gus Help**, a
  separator, **About Gus**. Choose **Gus Help**: Help Viewer opens on "Gus
  Help" with seven chapters. If nothing opens or Help Viewer says it has no
  book, that is Q5's open half: tell the engineer what it showed. Also note
  what the book's icon and title bar look like (ruling 3).
- **M2.** Press ⌘?: the Help menu opens with the search field ready; neither
  item shows a key.
- **M3.** Help ▸ Search "sidecar": a result **XMP sidecars** appears and
  opens that topic. Note whether a description line shows under it, and what
  it says for "keyboard" (ruling 2).
- **M4.** Publishing to an Immich server → Share links link → Back →
  Contents; Keyboard shortcuts at the narrowest window width: the table
  scrolls, the page does not. After F2, Tab reaches the table and arrows
  scroll it.
- **M5, M6, M7, M8, M9.** As in design §10.2 (appearance and Increase
  Contrast; text size; Wi-Fi off; the importer's menu and book; cache after
  a rebuild).
- **M10 (new).** If M2 shows ⌘? does nothing at all in this app (no menu
  opens), tell the designer: §2.1's choice rests on ⌘? opening the Help menu,
  and the fix would then be to give **‹name› Help** ⌘? itself.
- **M11 (new; expected text updated 2026-12-04 for O1).** On the contents
  page of each book, the lead names the real menu item. Library book: "In the
  app, **Help ▸ Gus Help** opens this guide, and **Help ▸ Search** finds its
  topics." Importer's book: "In the app, **Help ▸ Gus Importer Help** opens
  this guide, and **Help ▸ Search** finds its topics." No "‹app name›" appears
  on either contents page, and the importer's book says "Gus Importer Help" in
  its title bar. Also open the app's Help menu and compare: the item's title is
  the same words as the bold run in the lead.

## Follow-up (2026-12-04): fixes for F1 and F2 confirmed

Checked at `2248ced` (fixes `f47e54d` and `d4693ef`) against `docs/USER_GUIDE.md`,
the rebuilt books under `build/` and `help.css`. Files only: I did not open
Help Viewer, so what a reader sees on screen is still M1 to M4 and M11.

| # | Result | Evidence |
| --- | --- | --- |
| F1 | **Confirmed fixed** | `docs/USER_GUIDE.md` lines 4 to 5 read "In the app, **Help ▸ ‹app name› Help** opens this guide, and **Help ▸ Search** finds its topics." The built `index.html` of the library book and of the importer's book both carry it, as `<strong>` runs. The "first item" wording is gone, so T10 closes. |
| F2, table wrapper | **Confirmed fixed** | The only table in either book (Keyboard shortcuts, library book) is wrapped in `<div class="table" role="region" aria-label="Keyboard shortcuts" tabindex="0">`; the label is the topic's title, and the header row still has `th scope="col"`. `help.css` has no `outline` rule, so the system focus ring shows (§4.4). |
| F2, long tokens | **Confirmed fixed** | `help.css` line 13: `code, td { overflow-wrap: anywhere; }`. |

Two notes, neither a finding.

- The lead now says "‹app name›" literally in both books, including the
  importer's whose title bar says "Gus Importer Help". That is the guide's own
  placeholder convention (the opening is one source for both books) and reads
  correctly in both: the reader sees the menu item's name replaced by a
  placeholder, as the About topic does. Judgment: acceptable. A book that
  filled in the real name would need a marker the guide does not have;
  not worth it.
- Only one table exists in the books, so the region role has one instance.
  The Tab-to-scroll behavior is a manual check (M4), unchanged.

**Open findings: none.** The feature has no design-review finding left open.

M4 and M11 stand as written above; M11 should now be read as "the lead
reads **Help ▸ ‹app name› Help** and **Help ▸ Search**" in both books.
(Superseded by the next follow-up: M11 now expects the real names.)

## Follow-up (2026-12-04): the owner's finding O1, the app's name filled in

At sign-off the owner saw the guide's placeholder literally on each book's
contents page ("Help ▸ ‹app name› Help") in Help Viewer. The follow-up above
accepted that as the guide's own convention; the owner's finding overrides it,
and that acceptance is withdrawn. I was wrong to call it acceptable: a reader
of a book opened from the app's own Help menu should see the item as the menu
shows it, and the About topic's "followed by the app's name" convention is
prose for the guide read on GitHub, not something a shipped book should repeat.
Checked at `8b7df0c` against the built books under `build/`, `status.md`'s O1
entry and the menu code. Files only: I did not open Help Viewer, so what a
reader sees on screen is M11.

| Check | Result | Evidence |
| --- | --- | --- |
| Library book's lead | **Pass** | `build/Gus.app/…/Help.help/Contents/Resources/en.lproj/index.html` line 14: "In the app, **Help ▸ Gus Help** opens this guide, and **Help ▸ Search** finds its topics." (`<strong>` runs). |
| Importer book's lead | **Pass** | `build/Gus Importer.app/…/en.lproj/index.html` line 14: "… **Help ▸ Gus Importer Help** …", same structure. |
| Wording matches the menu item titles | **Pass** | `HelpCommands` builds the item as `"\(appName) Help"`: `PhotoApplication` passes `AppBranding.displayName` ("Gus"), `ImporterApplication` passes `AppBranding.importerDisplayName` ("Gus Importer"). The books' `--name` comes from `PRODUCT_DISPLAY_NAME` and `IMPORTER_PRODUCT_DISPLAY_NAME` in `Branding.xcconfig` (via `build-app.sh`'s prefix), the same two values. Each book's `<title>`, `AppleTitle` and `<h1>` read "Gus Help" and "Gus Importer Help". Menu item, lead and book title are one string per app. |
| "Help ▸ Search" | **Pass** | The Help menu keeps the system's search field, whose label is the system's; unchanged by this fix. |
| No placeholder left on the contents pages | **Pass** | No `‹…›` text in either `index.html`. The other `‹…›` tokens (`‹name›`, `‹n›`, …) are menu-label notation in the topics and stay, as the owner's note says. |
| Name from the build, not hard-coded | **Pass** | The fill takes the `--name` the build passes, so a renamed product (`RENAMING.md`) updates the books and the menu together; the guide is unchanged. |

One note, not a finding. The menu's title is localizable (`"%@ Help"` in the
String Catalog) and the book's is not: if a translation ever reorders the
words, the lead would name the English title. Only English exists and the
Help Book is English-only in this feature, so nothing to do now; a translation
of the app would need its own book anyway.

**Open findings: none.** M11 above is updated to the real names for QA.

## Summary for the issue

Model: claude-sonnet-5-5 · tier: routine
Follow-up (2026-12-04, O1): the owner's finding is confirmed fixed at 8b7df0c. The library book's lead reads "Help ▸ Gus Help", the importer's "Help ▸ Gus Importer Help", and both match the Help menu item titles (`"\(appName) Help"`) and the books' titles. My earlier acceptance of the literal ‹app name› is withdrawn. M11 now expects those names; no design finding is open.
Follow-up (2026-12-04): F1 and F2 confirmed fixed at 2248ced, no design finding open; remaining are the owner's on-screen M1 to M4 and M11 (see Manual checks). Earlier summary follows.
Design review: pass with one low finding. The Help menu (explicit item, then About; dimmed with no book, no key on either), both books and the guide's structure, markers, links and terms match design.md; both Design questions ruled and recorded in design.md §14 (Immich pages stay whole; keep the generated description; no book icon needed).
Findings: F1 the opening says "first item of the Help menu" (it is the search field; reword to Help ▸ ‹app name› Help); F2 table wrapper not keyboard-reachable and long tokens do not wrap (optional).
Open: owner's on-screen M1 and M3 (does Help Viewer open and search the book); M10 only if ⌘? does nothing.
File: docs/features/in-app-help/review.md
