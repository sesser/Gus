# In-app help: design

Owner: apple-ui-designer. Date: 2026-12-04.
Issue: #107. Status: complete, with three Requirements issues (§13). RI-1 is
needed before the importer's book can be built as AC11 says; the design
proceeds on the assumptions stated there.

**Inputs.**

- Requirements: the PRD (issue #107's body, approved 2026-12-04), R1 to R10
  and AC1 to AC11, cited as "R‹n›" and "AC‹n›". Questions Q3 and Q5 are the
  engineer's; Q4 is answered in §2 and §3.
- Conventions: [`../about-gus-dedication/design.md`](../about-gus-dedication/design.md)
  §2.1 (the planned Help menu order) and §2.3 (which name), and
  [`../ui-redesign/design.md`](../ui-redesign/design.md) N13, I28 and RI-1
  (the dead item was removed, Help ▸ Search stays, help content is this
  feature) and RI-5 (the engineer owns `docs/USER_GUIDE.md`, the designer
  checks its terms).
- Code read on `feature/in-app-help` at `ce888da`: `Sources/PhotoUI/About/AboutView.swift`
  (`AboutCommands` replaces `.appInfo` and `.help`),
  `Sources/PhotoUI/HelpMenuProbe.swift`, both `ImporterApplication.swift` and
  `PhotoApplication.swift` command lists, `ImportCommands.swift` and the
  options form in `ImportWindow.swift` (what the importer shows),
  `Support/Info.plist`, `Support/Importer-Info.plist`, `Branding.xcconfig`
  (`PRODUCT_DISPLAY_NAME`, `IMPORTER_PRODUCT_DISPLAY_NAME`), and the
  `Localizable.xcstrings` keys named in §8.
- `docs/USER_GUIDE.md` read in full at this commit (1,760 lines).
- HIG read on 2026-12-04: The menu bar, Help menu ("The Help menu … provides
  access to an app's help documentation. When you use the Help Book format
  for this documentation, macOS automatically includes a search field at the
  top of the Help menu"; the table rows "*YourAppName* Help: when the content
  uses the Help Book format, opens the content in the built-in Help Viewer"
  and "Additional Item: use a separator between your primary help
  documentation and additional items … Keep the total number of items you
  list in the Help menu small"); Keyboards, Standard keyboard shortcuts
  ("Command-Question mark: Open the app's Help menu"); Offering help ("Avoid
  bloating your help content by explaining how standard components or
  patterns work"; "Use relevant and consistent language … in your help
  content"). The HIG says nothing about how a Help Book's pages should look;
  §4 is judgment, labelled as such. Apple's Help Book authoring documentation
  is a legacy archive (Carbon-era); every Help Book meta tag and Info.plist
  key named in this file is for the engineer to confirm against it and on
  screen (§11).

**Custom chrome: a stylesheet and one row of links, justified in §4.6.**
The Help menu uses system menu items only. Help Viewer itself is the system's
window; the book's pages are HTML, which has no system components, so the
pages use plain semantic HTML with the system font and system colors. No
logos, banners, images, scripts or web fonts.

---

## 1. Principle

Someone with only the `.app` should be able to look a thing up, the way they
would in any Mac app: choose Help, find the topic, read it, go back. So the
design keeps to what a Mac user already knows (the Help menu with its search
field, Help Viewer, its Back and Forward and its search) and adds nothing to
learn. The content is the guide, unrewritten; the design's work is the
menu, the page structure, and making the guide's shape fit pages.

Native beats novel: no in-app guide window (PRD non-goal), no landing page of
our own, no "Getting started" copy the guide does not already have.

## 2. Menus (R2, R9; Q4; AC3, AC4, AC11)

### 2.1 Order and titles

| App | Help menu, top to bottom |
| --- | --- |
| Library app | Search field (system, added by macOS), **‹displayName› Help**, separator, **About ‹displayName›** |
| Standalone importer | Search field, **‹importerDisplayName› Help**, separator, **About ‹importerDisplayName›** |

- **Title: `%@ Help`**, the HIG's "*YourAppName* Help". The argument is the
  running app's own name (`AppBranding.displayName`, or
  `importerDisplayName` in the importer): the same rule as About (about
  design §2.3). It is not the project name: the importer's book is the
  importer's, and its menu says so.
- **No ellipsis.** It opens a window with information and asks for nothing
  more (HIG Menus: ellipsis only when more input follows). It is a
  separate app, Help Viewer, but so is every Help item on the Mac.
- **No shortcut of its own.** Decision on the PRD's Q4, with a HIG reason:
  the HIG's standard shortcuts table gives ⌘? as "Open the app's Help
  menu", and its Help menu table lists no shortcut for the Help item. In
  practice ⌘? puts the cursor in the Help menu's search field, which is how a
  Mac user looks something up from the keyboard; giving the item the same
  key would take that away. Rule: neither item in the Help menu has a key
  equivalent in code; ⌘? stays the system's. (Judgment on what ⌘? does in
  macOS 26's Help menu; the HIG says "opens the Help menu". M2 checks it.)
- **Search field first, the item second.** macOS puts the field at the top of
  the Help menu when the app has a Help Book; the item sits directly under
  it, which is where every Mac app has it. Do not try to reorder them.
- **About after a separator**, as `about-gus-dedication/design.md` §2.1
  planned and the HIG's "use a separator between your primary help
  documentation and additional items" asks. That file's "Until then About is
  the Help menu's only item, with no separator" no longer applies; no edit
  is needed there. The Help menu stays three entries (field, item, About):
  the HIG's "keep the total small".
- Help ▸ About is not HIG-listed; the owner ruled for it (about design
  §2.1). It is unchanged.

### 2.2 Which component

First choice: **the system's own "‹name› Help" item**, with About added
below it in the same menu (`CommandGroup(after: .help)` plus a `Divider`),
and the current `CommandGroup(replacing: .help)` removed. The system item
opens the book registered in `Info.plist`, is dimmed when there is none (a
`swift run` launch), is named by the system, and costs no code. If the
engineer finds on screen that it does not work from an ad-hoc signed
bundle, or its title is not "‹CFBundleName› Help", or it carries a ⌘?
shortcut of its own (§2.1), or SwiftUI orders About above it, use the
fallback: one `CommandGroup(replacing: .help)` holding an
explicit `Button` (catalog key in §8) that calls `NSApp.showHelp(_:)`, a
`Divider`, and the About button. Either way, one place owns the whole Help
group (SwiftUI should not get two groups that both claim `.help`), and it
lives where both apps share it (`PhotoUI`; `AboutCommands` is not the right
name for it any more).

Whichever is used, the behavior is the same:

- **Enabled exactly when the running bundle declares a Help Book**
  (`CFBundleHelpBookName` present). A bundle with no book dims the item; our
  code never shows an alert about it (AppKit's own message for a missing
  book is not ours to design around).
- **Needs no window and no focused value**, like About (about design §2.2):
  works with no key window, with a sheet up, and in the importer. It reads
  no model.
- **Opens the book's contents page**, not the last page read (Help Viewer
  remembers a window; when it is already open, `showHelp` brings it forward
  and Help Viewer decides the page; that is the system's behavior and
  fine).
- Importer and library app each register their own book with a **different
  title** (§6), so choosing Help in one never opens the other's book.

### 2.3 Name and brand

The title comes from `AppBranding` through `%@`; no literal name in Swift or
in the catalog (R5). The book's own title and its metadata come from the
`PRODUCT_DISPLAY_NAME` and `IMPORTER_PRODUCT_DISPLAY_NAME` build values
(§3.1).

## 3. The book (R3, R5; AC5, AC7)

### 3.1 Cover or contents: contents only (Q4)

**No cover page.** The book's home page (the page Help Viewer opens, and the
one its Home button returns to) is the contents page itself. Reasons:

1. A cover that is not the contents costs every reader a second click to get
   to what they came for.
2. Anything a cover would say ("Welcome to …", "Getting started", a
   what's-new list) is copy the guide does not have; inventing it is a
   content decision, not a design one (PRD non-goal: no rewrite).
3. Search and the Help menu land directly on topics anyway.
4. HIG Offering help: don't bloat the help.

Contents page, top to bottom:

| Part | Content | Source |
| --- | --- | --- |
| `h1` | **‹name› Help** (the display name from the build values, plus the word "Help") | build values |
| Lead | The guide's opening paragraph, as edited by the engineer (§5.3 G1) | guide |
| One section per chapter | An `h2` with the chapter's name, then a list of the chapter's topic titles, each a link, in the guide's order | guide headings |

No one-line descriptions under the topics (they would be new text), no
alphabetical index (Help Viewer's search is the other way in), no
collapsing. A single column.

### 3.2 Topic pages

One page per topic (R3). Each page, top to bottom:

1. A small **"Contents" link** at the top (to the contents page). Help Viewer
   has its own Back and Forward (and a Home button; confirm on screen),
   which is the primary navigation; the link is for the reader who followed a
   search result straight to a topic and wants the list.
2. `h1`: the topic's title.
3. The topic's text. Sub-sections inside a topic are `h2`.
4. A footer with the same "Contents" link. **Could:** "Previous: ‹title›" and
   "Next: ‹title›" links in contents order, within the chapter and across
   chapter boundaries, because the guide is largely sequential. Cheap for a
   generator, no extra text; drop first if time is short.

There are no breadcrumbs of chapter names (one level of hierarchy is shown
on the contents page; a second on every page is chrome).

### 3.3 Search

R3, AC5. Design needs per page, all derived from the guide, none written by
hand:

- `<title>` is the topic title alone (no product name; search results show
  the title).
- `<meta name="description">` is the topic's first sentence, cut at a word
  boundary to about 150 characters, because Help Viewer shows a page's
  description under its title in search results (confirm on screen, M3). No
  topic title is repeated in it.
- The contents page's `<title>` is the book's title ("‹name› Help").
- Keep the guide's command names in the page text as they are
  (**File ▸ Export…**, **Reset All Adjustments**): that is what people type
  into Help ▸ Search.

## 4. How the pages look (R4, R10)

All of this is judgment (HIG is silent on Help Book pages), aimed at one
thing: a page that looks like Apple's own Help in the same viewer, light and
dark, without us owning any of it.

### 4.1 Typography

- System font: `font-family: -apple-system, system-ui, sans-serif` (SF
  Pro). Code: `ui-monospace, "SF Mono", Menlo, monospace`. No web fonts.
- Sizes in **relative units only** (`rem`, `em`, `%`), never px for text, so
  Help Viewer's own text-size controls scale the whole page (R10: "Dynamic-
  style text sizing" means this, not Dynamic Type, which macOS doesn't
  have).
- Body 1rem with line-height 1.5 (Help Viewer's default web size is larger
  than the Mac UI's 13 pt, and these are reading pages, not controls).
  Weight steps give the hierarchy, not extra sizes: `h1` 1.75rem semibold;
  `h2` 1.25rem semibold, extra space above; `h3` (rare) 1.05rem semibold.
  UI names in the guide are bold (`<strong>`); keep them bold at semibold
  weight, so they stand out of the text without shouting.
- The glyphs the guide uses (⌘ ⌥ ⇧ ▸ ⌫ ± × …) are SF-supported; do not
  replace them with images or `<kbd>` boxes. Shortcuts stay as the guide
  writes them.
- `<html lang="en">`.

### 4.2 Layout

- One column, text measure about 40rem (roughly 70 characters), centered in
  the window with side padding of 1.5rem, so a wide Help Viewer window does
  not stretch lines and a narrow one does not clip.
- Paragraph spacing about 0.75em; lists keep native bullets and numbers,
  indented; nothing floats.
- **Tables** (the guide's keyboard table, 3 columns): a real `<table>` with a
  header row (`<th scope="col">`), one-pixel hairline row separators, cell
  padding 0.4em 0.6em, text wraps in cells. The table sits in a wrapper with
  `overflow-x: auto`, so a window narrower than the table scrolls the table,
  not the page.
- `code` spans: 0.9em monospace, a faint neutral background
  (`rgba(127,127,127,0.15)`), small padding and radius. No code blocks occur
  in the book's chapters today; if the generator meets one, the same
  treatment as a block with horizontal scrolling.
- No images, no icons, no decoration, no hover effects, no animation (so
  nothing for Reduce Motion to disable).

### 4.3 Light and dark, contrast (R10)

- `<meta name="color-scheme" content="light dark">` and
  `color-scheme: light dark` in CSS. Colors are CSS **system colors**
  (`Canvas`, `CanvasText`, `LinkText`, `GrayText`) and the neutral
  `rgba` values above, never a fixed hex for text or background. The book
  then follows the system appearance (and Increase Contrast) the way the
  rest of Help Viewer does, with no media query to keep in step.
- Secondary text (the footer links' labels, table separators) is `GrayText`
  or the 15% neutral; never smaller than body minus 10%. Body text uses no
  tertiary tone.
- Body text and link contrast at least 4.5:1 in both appearances (the system
  colors give this; M5 is the on-screen check). If a system color keyword
  turns out to be too weak in dark in Help Viewer, set the link color with a
  `prefers-color-scheme: dark` rule rather than drop the keywords.

### 4.4 Links

- Links are underlined in running text, so they are not marked by color
  alone. Link text is the destination's name ("Export", "Share links"),
  never "here". The browser's focus ring is left alone (no `outline: none`).
- A link to a web address is not made by the generator at all (R4): the guide
  has none as a link, only `https://` and `http://` in code spans as text.
  Bare URLs in text are not auto-linked.
- Links between topics are relative file links; none leaves the book (§7).

### 4.5 Semantics (accessibility)

Plain landmarks and headings so Help Viewer's own reading and keyboard
navigation work: one `h1` per page, headings in order, `<main>`, a
`<nav aria-label="Contents">` around the contents lists and the link rows,
`<table>` markup as in §4.2, lists as lists, `lang`, and no information in
color alone. No script, so there is nothing to make keyboard-accessible.

### 4.6 Why this much custom styling

WORKFLOW requires a written reason for custom chrome. Help Book pages are
HTML in a web view; macOS gives them no text styles, no list or table
components and no appearance handling beyond what a stylesheet asks for.
Unstyled HTML would render in a serif at the browser default size, with
the link color and spacing of 1995, in an app whose every other surface is
system-styled. The stylesheet is therefore the least that makes the book
read as native: one file, about 60 lines, system font, system colors,
relative sizes, one column. It adds no component of its own (no cards, no
callouts, no side navigation) and is written once for both books.

## 5. How the guide becomes topics (R3, R8; Q3)

Q3 (how topics are made) is the engineer's. The design needs the result
below; how the engineer gets there (headings in the guide, the default, or
splitting on bold leads) is theirs, with these constraints.

### 5.1 What the design needs

1. **A topic is one self-contained subject** a person would look up by name,
   about as large as one bold lead of the guide plus the paragraphs that
   follow it with no lead of their own. Where that exceeds about 120 lines
   (Publishing to an Immich server, Lens), split at the guide's own sub-
   leads (§5.2).
2. **Unique, stable titles.** No two topics share a title (the guide has
   "Publishing again." twice; §5.3 G3), and a title does not change when the
   guide is edited unless its heading is edited, so links keep working.
3. **Chapters** group topics on the contents page, in task order. The guide
   has four `##` sections, one of which holds 1,660 lines; the contents page
   needs the chapters of §5.2, so the engineer adds `##` (chapter) and `###`
   (topic) headings and, where a chapter's topics are not next to each other
   in the guide, **moves whole topic blocks** (a move, not a rewrite).
4. **Title style: sentence case**, as the guide's own leads already are
   ("Comparing two photos", "Raw files macOS can't decode"), with UI names in
   their own spelling (**Black & White**, **HDR**). A command name that ends
   in an ellipsis loses it in the title ("Copy Adjustments", not "Copy
   Adjustments…") and keeps it in the text.
5. **A run-in lead becomes the heading and leaves the sentence** when it was
   only a label ("**Film strip**: the loupe shows…" becomes heading "Film
   strip", text "The loupe shows…"). When the lead is the sentence's subject
   ("**Spots** (after Crop & Straighten) removes dust…", "**Videos** (MOV,
   MP4, M4V) are catalogued…") it stays in the sentence under the heading;
   the repetition is acceptable and a rewrite is not in scope.

### 5.2 Topic map for the library book

Guide lines are approximate, at this commit, to help the engineer; the
headings the engineer adds are the real source. "App" says where the topic
appears: **L** library book only, **L+I** both books.

**Importing** (chapter)

| Topic title | Guide source | App |
| --- | --- | --- |
| Importing from a card or folder | "Importing from a card" lead, L8 to 19 (sources, choosing photos, Selection menu, Import, Stop) | L+I |
| Import options | same paragraph, L19 to 32 (options inspector, destination, templates, project or job, job code, metadata preset, delete originals, eject) | L+I |
| Importing from an Immich server | L34 to 170 | L |
| Adding photos without copying | L172 to 188 (Add Folder Without Copying…, dragging folders) | L |
| Videos | L534 to 542 | L |

**Browsing and culling**

| Topic title | Guide source | App |
| --- | --- | --- |
| Keyboard shortcuts | the table, L190 to 219 (no lead today; needs a heading) | L |
| Culling and filtering | the unled paragraph L294 to 300 | L |
| Activity | L300 to 311 ("Activity" is bold inside that paragraph) | L |
| Review | L221 to 225 | L |
| Comparing two photos | L227 to 273 | L |
| Film strip | L275 to 292 | L |
| RAW+JPEG pairs | the unled paragraph L313 to 318 | L |

**Organizing**

| Topic title | Guide source | App |
| --- | --- | --- |
| Keywords | L320 | L |
| Suggested keywords | L329 | L |
| Albums and smart albums | L337 | L |
| Renaming a project or an album | L350 | L |
| Copies | L363 to 396 | L |
| Show in Finder | L475 | L |
| Removing photos from the library | L490 | L |
| Removing a project | L511 | L |
| XMP sidecars | L521 | L |
| Offline photos | the unled paragraph L1645 to 1647 | L |

**Editing**

| Topic title | Guide source | App |
| --- | --- | --- |
| Crop and straighten | L631 | L |
| Spots | L652 | L |
| Masks | L714 to 718 | L |
| Masks from the photo | L720 to 765 | L |
| Editing at 100% | L767 to 793 (with the raw base-rendering paragraph, L790) | L |
| Raw files macOS can't decode | L795 | L |
| Black & White | L858 | L |
| Sharpening Map | L905 | L |
| Machine learning noise reduction | L930 | L |
| Lens | L950 to 1021 (Distortion, Lens Vignetting, Constrain to image) | L |
| Color Fringes | L1022 to 1070 (with Fringe Map) | L |
| Color Alignment | L1072 | L |
| Presets | L1087 to 1110 | L |
| Copy and paste adjustments | L1111 to 1134 | L |
| Saving and importing presets | L1135 to 1177 | L |
| Managing presets | L1179 to 1185 | L |
| History | L1607 | L |
| Undo | L1640 to 1643 | L |

**HDR**

| Topic title | Guide source | App |
| --- | --- | --- |
| HDR | L544 to 554 | L |
| HDR photos with a gain map | L556 to 629 | L |
| Merging to HDR | L398 to 473 | L |

**Exporting and publishing**

| Topic title | Guide source | App |
| --- | --- | --- |
| Export | L1187 to 1288 | L |
| Publishing to an Immich server | L1290 to 1371 and the run and results paragraphs, L1418 to 1463 | L |
| Stacking on the original | L1372 to 1403 | L |
| Publishing again to an Immich server | L1405 to 1416 (lead "Publishing again.", retitled; §5.3 G3) | L |
| Share links | L1465 to 1525 | L |
| Publishing to Apple Photos | L1527 to 1572 | L |
| Publishing again to Apple Photos | L1574 to 1605 | L |

**About and data**

| Topic title | Guide source | App |
| --- | --- | --- |
| About | L1649 to 1666 | L |
| Data locations | the `##` section, L1668 to 1677 (stays, owner ruling Q2) | L |

**Not in the book** (R6, AC8): "Development options" and "Scripting" (the
`##` sections at L1679 and L1712). The engineer may regroup chapters and
merge or split a topic where a sentence boundary makes it better; what must
hold is §5.1.

### 5.3 Edits the design needs in `docs/USER_GUIDE.md`

The guide is the engineer's; each is structure or a link, none rewrites
what a topic says. G4 and G5 are the ones that need the product manager's
answer (§13).

- **G1, the opening.** The lead names "importing, culling, keywords, albums,
  sidecars, videos and HDR" and sends readers to the README to build the app.
  It is stale (editing, exporting and publishing are most of the guide) and
  the README sentence has no meaning in the book (R6). Replace with a lead
  that says what the guide covers and, in one clause, that Help ▸
  **‹app name› Help** opens it. The build instruction stays out of the book (G5's
  mechanism, or move it).
- **G2, headings** (§5.1) and the `##` regrouping.
- **G3, titles that clash or don't match the UI.** "Publishing again." (twice,
  L1405 and L1574) becomes "Publishing again to an Immich server" and
  "Publishing again to Apple Photos". "Importing from a card" becomes
  "Importing from a card or folder" (the paragraph and the menu item,
  **File ▸ Import from Card or Folder…**, both cover folders).
- **G4, cross-references** become Markdown links (§7). "below" and "above"
  go with them, since across pages they point nowhere.
- **G5, passages that don't belong in a book or in one book** (§13 RI-1 and
  RI-2): library-only clauses in the shared import topics, and the
  developer-facing sentences.
- **G6, one sentence about Help** in the About topic or the lead: Help ▸
  **‹app name› Help** opens this guide (the About topic already says Help ▸
  About is the same item as the app menu's).

## 6. The importer's book (R9; AC11)

### 6.1 Menu

As §2.1: **‹importerDisplayName› Help**, separator, **About
‹importerDisplayName›**, with the search field above. The importer has no Settings and no library, and
`ImportCommands(includesLibraryItems: false)` already leaves out the
library's items; nothing else changes in its menus.

### 6.2 Book

Title **‹importerDisplayName› Help** (from `IMPORTER_PRODUCT_DISPLAY_NAME`),
different from the library book's title so the two never collide in Help
Viewer if both apps are installed. Same stylesheet, same page anatomy, same
contents-only home page. One chapter, **Importing**, with the topics tagged
L+I in §5.2:

| Topic | Notes for the importer's text |
| --- | --- |
| About the importer (new, see RI-1) | What the app is: copies a card or folder to a folder, with no library; the library app can import those copies later (this is what `ImporterApplication` says of itself and SCOPE records). Three or four sentences. It does not mention features the importer lacks except to say it has no library |
| Importing from a card or folder | The card, Choose Folder (⌘O), Rescan (⌘R), the checkboxes, shift-click, Select All and Deselect All, Show Videos, RAW+JPEG pairs as one tile, Import and Stop (⌘.), the read-back and hash check. The importer opens its window by itself when a card is inserted and always follows cards; there is no Settings switch |
| Import options | Options inspector (⌥⌘I), destination, **Subfolders** and **File names** templates and tokens, **Job code**, the **Metadata** preset written to new sidecars next to the copies, **After Import** (delete originals, eject). The importer's section is **Job**, not **Project** |

That is a small book, about three pages. It is right for it: PRD R9 asks
for the import topics only, and the guide has about 25 lines on them. Do not
pad it (a "Videos" page with two sentences, a "Keyboard shortcuts" page of
four rows): merge rather than stub. The importer's contents page is the
same shape as the library's, with one chapter.

AC11's test (no page mentions publishing, albums, editing, library) is a
text check on the generated pages, which only works if library-only
passages are kept out by the build, not by the reader's judgment (RI-1).

## 7. Cross-references and repository links (R6, R8; AC8, AC10)

### 7.1 Links between topics

Each cross-reference in the guide becomes a link whose text is the
destination topic's name; the sentence otherwise reads as before. The design
needs the engineer to write them as ordinary Markdown links in the guide
(`[Export](#export)`, resolved by topic anchor), because that also works
for people reading the guide on GitHub, and a check can resolve them (AC10).
The cases at this commit:

| Guide | Today | Link target |
| --- | --- | --- |
| L12 to 13 | "see **Importing from an Immich server** below" | Importing from an Immich server |
| L44 to 45 | "see **Publishing to an Immich server** below" | Publishing to an Immich server |
| L553 | "gain-map photos (below)" | HDR photos with a gain map |
| L554 | "the choices below are kept" | HDR photos with a gain map |
| L626 | "(see **Export** below)" | Export |
| L773 | "a raw the app decodes itself, below" | Raw files macOS can't decode |
| L1107 | "match the menu commands below" | Copy and paste adjustments; Saving and importing presets; Managing presets |
| L1210 | "see **HDR photos with a gain map**" | HDR photos with a gain map |
| L1294 to 1295 | "see **Publishing to Apple Photos** below" | Publishing to Apple Photos |
| L1334 | "see **Share links** below" | Share links |
| L1341 | "(on at first): see below" | Stacking on the original |
| L1440 | "(see **Share links**)" | Share links |
| L1676 | "(above)" | Raw files macOS can't decode |

Same-topic references stay as plain words and need no link: L230 ("see
below", Comparing two photos) and L1235 ("(below)", Export). L1444
("described above", about a lost answer, which L1427 to 1431 describe)
stays plain only if those paragraphs end on the same page; otherwise link it
to the topic they land in.

Link text is the destination's name, so "see below" becomes "see
[Export](#export)": the words "below" and "above" are dropped in each
case (G4). Where the guide's bold name is already the title, the bold is
replaced by the link; the link is not also bold.

A link whose target does not exist fails the build (R7), by title, naming
the line.

### 7.2 Repository links

- `[README](../README.md)` (L4): a build instruction for contributors; not in
  the book (G1). The contents lead has no link out of the book.
- `[PROFILING.md](PROFILING.md)` and `DebugScript.swift` (L1688, L1710) are in
  "Development options", which is out (AC8).
- No other file link exists in the book's chapters. The guide's remaining
  `https://` and `http://` are code spans of text the reader may type; they
  are not links (R4).
- A generated page may link only to another page of its own book (AC8).

## 8. Terms check, guide against the UI (RI-5)

Checked now against `Localizable.xcstrings`, `LibraryCommands`,
`ImportCommands` and the import window: the import chapter, the menu names
and shortcuts the guide quotes (⌘I, ⇧⌘I, ⌘O, ⌘R, ⌘0, ⌘K, ⇧⌘K, ⌘D, ⇧⌘L,
⇧⌘R, ⇧⌘E, ⌥⌘E, ⌥⌘B, ⌥⌘I, ⌥⌘1 to 3, ⇧⌘C, ⇧⌘V, ⌘N, ⌥⌘N), about 100 UI
strings (sheet and section names, toolbar items, badges, the publish and
Apple Photos messages), and the importer's options form. They agree. The
full term check of the changed guide is part of the design review
(`review.md`). Mismatches found now:

| # | Where | Guide says | UI says | Why it matters | Fix |
| --- | --- | --- | --- | --- | --- |
| T1 | L8 to 9 | A card opens the import window by itself "unless that is turned off in **Settings**" | The importer has no Settings and always follows cards (ui-redesign I27) | The importer's book would state a setting the importer lacks | Library-only clause (RI-1) |
| T2 | L26 | Options set "the project (a new one named from a template, or an existing one)" | The importer's section is **Job** with only **Job code** (no project): `ImportOptionsForm` | Same | Library-only clause (RI-1) |
| T3 | L18 to 19 | The Selection menu "shows videos and the photos already in the library (marked In Library…)" | The importer has **Show Videos** only; no In Library marking (`includesLibraryItems: false`, copies only) | Same | Library-only clause (RI-1) |
| T4 | L530 | "listed under **Library ▸ Changed on Disk**" | A row in the sidebar's Library section; there is no Library menu in the menu bar | **A ▸** path reads as a menu command, and a reader looks in the menu bar | Say "the sidebar's **Changed on Disk**" (Library section) |
| T5 | L1405, L1574 | Two topics led "**Publishing again.**" | n/a | Duplicate titles break search results and links | G3 |
| T6 | L8 | Lead "**Importing from a card**" | The command is **Import from Card or Folder…**; the paragraph covers folders | Title should match the menu item the reader looks for | G3 |
| T7 | L1 to 4 | Lists "importing, culling, keywords, albums, sidecars, videos and HDR" | The guide now also covers editing, presets, export and publishing | A book's opening line that is wrong undermines the rest | G1 |
| T8 | L18 | "Select All" and "none" | Menu items are **Select All** and **Deselect All** | Low: a reader looking for "Select None" finds Deselect All | Optional: write "Deselect All" |
| T9 | L12 | "⌘O chooses another folder" | The File menu item is **Choose Folder…** | Low: the command is never named | Optional: "**File ▸ Choose Folder…** (⌘O)" |

None of T4 to T9 changes what a topic says. T1 to T3 are why RI-1 exists.

## 9. Strings

The book's text, its chrome ("Contents", "Previous", "Next") and its metadata
are generated, English only, and not String Catalog entries (PRD non-goal:
no translation); `LocalizationTests` is about UI literals in Swift and does
not see them. The one catalog change:

| Id | Key (English) | Argument | Comment | Needed when |
| --- | --- | --- | --- | --- |
| S-HELP | `%@ Help` | the running app's name (`displayName`, or `importerDisplayName`) | Help menu: opens the app's help in Help Viewer; the argument is the app's name | Only if the system's own Help item is not used (§2.2 fallback) |

`About %@` already exists (about design §8). If the system item works, no
catalog key is added.

The book title and the contents page's `h1` ("‹name› Help") are built in
the build script from `PRODUCT_DISPLAY_NAME` and
`IMPORTER_PRODUCT_DISPLAY_NAME`; the pages themselves never contain the
product name except where the title and `h1` put it (AC7). The guide's own
text says "the app" throughout; nothing in the guide today names the
product.

## 10. Checks

### 10.1 For the debug script and tests (the engineer's; QA runs them)

- `helpmenu` in both apps lists, in order: the items as AppKit sees them,
  a separator, then About. Extend it to print each item's **enabled** state
  and **key equivalent** (so "no shortcut on either item" and "enabled with a
  book, dimmed without" are checkable without a keystroke). AC3, AC4, AC11.
- A bundle without a Help Book key has the item dimmed (the `swift run`
  case, or a copy of the bundle with the key removed).
- On the generated pages: the contents page links every topic page and each
  topic page links back to the contents page; no `href` leaves the book; no
  resource URL starts `http`; one `h1` per page; each page has a unique
  `<title>`; each page has a `description` of 150 characters or fewer;
  each topic's title is unique; the stylesheet has no `url(http…)`, no
  `@import`, no `@font-face` with a remote source; no `<script>`. (AC5,
  AC6, AC8, AC10.)
- The importer's pages contain none of: "publish", "album", "Immich",
  "keyword", "adjust", "export", "preset" other than the **Metadata**
  preset, "library" other than to say the importer has none (adjust the
  list to the final text; AC11).

### 10.2 For a person (these become M-checks in `review.md` and the "For a person" list in `qa.md`)

The owner starts the bundle in the way they usually do, with a scratch or
their own library. None needs VoiceOver, macOS 15 or macOS 26, or a
scripted activated launch.

- **M1.** Library app: open the Help menu. The search field is first, then
  **‹name› Help**, a separator, **About ‹name›**. Choose **‹name› Help**:
  Help Viewer opens on a page titled "‹name› Help" that lists the chapters
  and topics (AC3).
- **M2.** Press ⌘?. The Help menu opens with the search field ready; the
  book is not opened by it, and neither item shows a shortcut.
- **M3.** In Help ▸ Search type "sidecar". A "Help Topics" result for **XMP
  sidecars** appears; choose it, and Help Viewer opens on that topic. The
  result shows the topic's title and, if Help Viewer shows one, its
  description line (AC5).
- **M4.** In Help Viewer: open **Publishing to an Immich server**; follow
  its link to **Share links**; use Back; use the "Contents" link; open
  **Keyboard shortcuts** and look at the table at a narrow window width
  (it should scroll, not clip).
- **M5.** Appearance: with Help Viewer open on a topic, change System
  Settings ▸ Appearance between Light and Dark, and turn Increase Contrast
  on and off. Text, links, the table's lines and inline code stay legible
  in all four, and the page background follows (R10).
- **M6.** Use Help Viewer's text-size controls (bigger, smaller): the page
  scales, nothing overlaps or clips.
- **M7.** Offline: turn Wi-Fi off. Help still opens, topics read, and the
  search still finds topics (R4).
- **M8.** Importer: the same menu (**‹importer name› Help**, About) and M1;
  its book lists only import topics, with a title different from the
  library's; Help ▸ Search for a word from them ("job code") finds a topic;
  the library's topics (for example "sidecar") do not appear in it (AC11).
- **M9.** After rebuilding with a changed sentence in the guide, quit Help
  Viewer, and open the topic: the new sentence shows. If the old one does,
  Help Viewer's cache holds it (`rm -rf ~/Library/Caches/com.apple.help*`
  is the usual remedy; the engineer notes it in `status.md`).

## 11. Questions for the engineer

Answer in `status.md`; come back to me only if an answer changes something
above.

- **Q3 (topics).** Headings in the guide (default) or splitting on bold
  leads; §5 states what the result must be. If the answer is "split on
  bold leads", say how the unled paragraphs of §5.2 (Keyboard shortcuts,
  Culling and filtering, Activity, RAW+JPEG pairs, Offline photos) and the
  run-in-lead rule of §5.1 item 5 are handled.
- **Q5 (registration).** Does an ad-hoc signed bundle run from `build/`
  register its book, and does the system "‹name› Help" item (§2.2) open it?
  Which fails first decides primary or fallback.
- **Q-E1 (meta tags and plist keys).** Confirm against Apple's Help Book
  documentation and on screen: the Help Book's own `Info.plist` keys and
  access page, `AppleTitle`, the `description` and `robots` meta tags, and
  that search shows `description`. If a tag does nothing in current Help
  Viewer, drop it from the generator; the design's only hard need is a
  title and a findable page.
- **Q-E2 (the book icon).** Help Viewer can show an icon for the book (in
  its search results). If the build can make a small PNG from
  `Support/AppIcon.png` with `sips` at no cost, use it, for both books; if
  not, none (Should, not Must).
- **Q-E3 (`helpmenu`).** Extend the probe as §10.1 says.
- **Q-E4 (the fallback).** If §2.2's fallback is used, `NSApp.showHelp(_:)`
  needs the Info.plist keys; check the item's enabled state follows them as
  §2.2 requires.

## 12. Assumptions

- **A-1.** Topic pages are the guide's units (§5), not its `##` sections: AC5's
  "no page is longer than one guide section" is read as "no page holds more
  than one topic".
- **A-2.** "Dynamic-style text sizing" (R10) means Help Viewer's own text
  size controls working, through relative units; macOS has no Dynamic Type.
- **A-3.** Neither Help item takes a shortcut (§2.1); the PRD's own
  assumption.
- **A-4.** No cover page and no new copy of any kind (§3.1).
- **A-5.** The book's English text is not in the String Catalog (PRD
  non-goal).
- **A-6.** The importer's book has no About topic: AC11 limits it to import
  topics, and its About window is one menu item away.
- **A-7.** Help ▸ About stays in both apps (owner ruling, about design §2.1).

## 13. Requirements issues (for the product manager)

- **RI-1 (needed before the importer's book can meet AC11).** The shared
  import text cannot be made true for the importer by structure alone, and
  the guide has no text about the importer itself.
  - The one paragraph the importer's book would be built from (L8 to 32)
    mixes both apps: it mentions Settings (the importer has none: T1), a
    project (the importer has **Job**: T2), photos "already in the library"
    (the importer has no library: T3), and sends the reader to the Immich
    server topic (the importer has no servers). AC11 forbids the book
    mentioning library features; AC1 says the text matches the guide; R9
    says the book is built from the same guide. These cannot all hold
    unless some part of the guide is marked as "library only" and the
    build leaves it out of the importer's book.
  - The guide has no description of the importer (what it is, that it has no
    library, no servers, no Settings), which R9's "a smaller Help Book"
    needs as its first topic (§6.2); PRD non-goal "no rewrite of the guide's
    content for readers" reads against adding it.
  - **Recommendation.** Allow in the guide: (a) a marker (the engineer picks
    the form; a Markdown comment on its own line before a paragraph or
    heading, so the file renders on GitHub unchanged) that says "library
    book only", applied to whole paragraphs, with the mixed paragraph split
    so each clause lives in a paragraph of its own; (b) one short new topic,
    "About the importer", marked "importer book only", stating facts SCOPE
    already records; AC1 then reads "the text of each topic matches the
    guide, except text marked for the other book". Not a parser beyond the
    guide's Markdown (the marker is line-level), so Complexity stays
    Routine; if the owner prefers a separate hand-written importer page, say
    so and AC1 and R1 change.
  - **Design proceeds** on the recommendation (§6).
- **RI-2 (not blocking).** Eight sentences in topics that stay in the book
  are developer-facing. `photocli` is named in HDR photos with a gain map
  (L624, "`photocli render`"), Spots (L689), Black & White (L896), Color
  Alignment (L1075), Publishing to an Immich server (L1463), Publishing to
  Apple Photos (L1604) and History (L1638); "`swift run`" is named in About
  (L1664). The `.app` does not contain `photocli`,
  so a reader of the book meets a tool they don't have. AC8 forbids only
  `photocli` and "Scripting" as topics, so these stay unless ruled.
  **Recommendation:** mark each as "not in the book" with RI-1's marker
  (sentence-level), so the guide still tells repository readers and the book
  leaves them out; AC1 reads "except marked passages". Alternative: leave
  them (honest but confusing).
- **RI-3 (not blocking; assumed yes).** Confirm the non-goal "no rewrite of
  the guide's content" allows the edits G1 to G6: headings, moving whole
  topic blocks, retitling two duplicate leads and one that misnames its
  topic, cross-references written as links without "below" and "above", a
  corrected opening paragraph and one sentence about Help. None adds a
  fact; T4's rewording of one path is the only change to a sentence's
  content.

Not requirements issues, but for the main session:

**Proposed follow-up issues** (not on the roadmap; for the owner to file or
drop):

1. *Edit the user guide for readers* (enhancement, Routine). The guide
   was written as a record; in Help Viewer its long single-paragraph topics
   (Raw files macOS can't decode is one 60-line paragraph; Importing from an
   Immich server is 137 lines in five) read badly and the HIG asks help not
   to bloat. Body: lead each topic with a one-sentence summary (which also
   becomes its search description), break long paragraphs, and separate edge
   cases from the main task.
2. *Guide: describe the Adjust tab's basic controls* (enhancement, Routine).
   The guide's leads show no topic for Light, Tone Curve, Color Mixer,
   Color Grading, Details or Effects: only their interactions. A book that
   opens at Crop & Straighten and Spots starts mid-way for someone who has
   not read the app.
3. *Contextual help buttons* (enhancement; PRD non-goal today): a "?" in the
   Publish and Export sheets that opens the matching topic, once topic
   titles are stable.

## 14. Rulings from the design review (2026-12-04)

Answers to the engineer's Design questions in `status.md`; the review is
[`review.md`](review.md).

- **14.1 Topic length (amends §5.1 item 1).** A topic longer than about 120
  lines that has **no sub-leads of its own** stays one page. That covers
  Importing from an Immich server (137 lines) and Publishing to an Immich
  server (128). Reasons: a split would need headings that are not in the
  guide, cut at paragraph edges where the longest paragraph is still about
  60 lines, so the pages stay walls of text; Help Viewer's in-page find
  (⌘F) covers finding a passage; and the cure that works (an authored lead
  per paragraph) is the "edit the guide for readers" pass the owner declined
  to file. The rule's split-at-sub-leads half stands for any topic that has
  them; none over 120 lines does today. This is a known limit, not a defect
  to fix on this branch.
- **14.2 Description of a topic with no sentence.** Leave the generated
  "Columns: key, grid, loupe." on Keyboard shortcuts. Do not special-case a
  topic: the same cause gives weak descriptions on Culling and filtering
  ("Changes are saved to the catalog immediately.") and Data locations (a
  path), and one authored lead per topic fixes all three, which is again the
  readers' pass. The generator must not invent a better sentence (§3.1).
- **14.3 Book icon (Q-E2).** Not needed. It is a Should; Help Viewer falls
  back to its own default if a book names none, and nothing in the HIG asks
  for one. Do not build it blind (a wrong `HPDBookIconPath` fails silently).
  What Help Viewer shows without it is a check for the owner at M1 and M3;
  only if it shows something that looks broken does it become a bug issue.
  (Judgment: I have not seen current Help Viewer's use of the icon, so this
  is not verified.)
- **14.4 Clauses split into sentences for the markers (code reviewer's
  question).** Allowed. The five developer clauses (RI-2) and the library-only
  clauses of the import paragraph (RI-1) were split so each has its own
  sentence. The PRD's R11 makes the marker line-level, so a clause can only
  be tagged once it is a sentence on its own lines; RI-1 already approved
  splitting the mixed paragraph ("each clause lives in a paragraph of its
  own") and RI-2 approved marking at sentence level. The limit on such a
  split: it changes punctuation, capitals and where a sentence ends, and no
  words, which the word-by-word comparison with `e6efb7f` shows. I read all
  of them in the guide: each reads right in the book (the removed sentence
  leaves the sentence before it whole, for example "...in previews and
  exports." and "...The standalone importer can't publish."), and on GitHub
  as a short sentence of its own ("`photocli can't publish either.`" after
  "The standalone importer can't publish.", "`photocli render` shows them
  too.") with a paragraph break where the marker comment is, which GitHub
  shows and which is the cost RI-1 accepted. No wording change is needed. A
  later edit that needs a split must keep to the same limit; one that needs
  different words goes to the product manager.
