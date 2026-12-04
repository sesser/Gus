Issue: #107 · Complexity: Routine

# In-app help: status

Owner: swift-macos-engineer. Branch `feature/in-app-help`. Spec: the PRD (issue #107's body,
approved 2026-12-04) and [`design.md`](design.md).

**State: Done** (first-pass findings fixed, see Findings). Every acceptance criterion is built and has a test or a named manual check; nothing is
blocked. Open for the owner: the on-screen checks in "For a person" below (Help Viewer is a separate app
the debug script cannot see). One Complexity question for the main session (see "Complexity").

## Build and test

| Check | Command | Result |
| --- | --- | --- |
| Baseline before any change | `Scripts/build-app.sh all` | built, both bundles, exit 0 |
| Full tests | `swift test` | 1866 tests in 246 suites passed (118 s), before the last small edits (the `-a` flag off `hiutil`, the guide's author's note, a doc comment) |
| Final full tests | `swift test`, after the last edit | 1866 tests in 246 suites passed (108 s) |
| Bundles | `Scripts/build-app.sh all` | both built and signed; each holds `Help.help` (library 52 topics, importer 3); `codesign --verify --deep --strict` passes on both |
| CI toolchain | `DEVELOPER_DIR=/Applications/Xcode_26.3.app/Contents/Developer swift build --build-tests --scratch-path .build-xcode26.3` | Build complete (Swift 6.2.4, exit 0); no warning from the new files (52 warnings, all in code this branch does not touch) |

`/Applications/Xcode_26.3.app` is a symlink to `/Applications/Xcode-26.3.0.app` on this Mac, so the
pinned path exists. **hiutil on CI is not verified:** it ran here (macOS 27.2). The tests and the
build both run `/usr/bin/hiutil -I corespotlight -C -f <index> <dir>`; CI (macOS 26) is the first check
that its headless runner can build the index. If it cannot, `HelpBookTests` and `InAppHelpTests`
(`indexedBook`) fail on CI with hiutil's message.

## Answers to the open questions

- **Q3 (topics): headings in the guide.** Done as the default: `##` chapters and `###` topics, 52 topics
  in 7 chapters for the library book. Whole topic blocks were moved and the leads retitled as design §5
  lists (record below).
- **Q5 (registration): partly confirmed.** What I could check without Help Viewer, on an ad-hoc signed copy
  of the bundle with its own identifier: the `Info.plist` keys are read (`helpmenu` reports the declared
  folder and name, the folder is found, its own `Info.plist` names the same identifier, and its access page
  exists); the system's own item is **not usable** (below), so the explicit item of design §2.2 is used.
  **Not confirmed:** that Help Viewer opens the book and that Help ▸ Search lists its topics from a bundle
  in `build/`: both need Help Viewer on screen (a launch that steals focus), so they are the owner's checks
  M1 and M3. `NSHelpManager.registerBooks(in:)` answers yes even for a folder that does not exist, so it
  proves nothing and is not used. `hiutil` ran fine, and its listing (`-F -v`) shows each page's title and
  its description, so the book's metadata is what Help Viewer will read.
- **Why the system's Help item is not used (design §2.2's own tests):** in the bundle, SwiftUI's default item
  carried ⌘? (`key 1048576:?`) and was **enabled in a bundle with no book** (it would show AppKit's "no help"
  alert). Both are what the design says to avoid, so `HelpCommands` replaces the group:
  `Button("%@ Help") { NSApp.showHelp(nil) }`, disabled unless the bundle declares a book, then a divider,
  then About. Catalog key `%@ Help` added by hand. No key equivalent on either item.
- **Q-E1 (book metadata), confirmed with `hiutil` and the tests, not on screen:** the book's own
  `Info.plist` carries `HPDBookAccessPath` (`index.html`), `HPDBookCSIndexPath` (`search.cshelpindex`),
  `HPDBookTitle`, `HPDBookType` 3, `CFBundleIdentifier` (`<bundle id>.help`, which the app names in
  `CFBundleHelpBookName`), `CFBundleSignature` `hbwr`, `CFBundlePackageType` `BNDL`: the keys Apple's own
  book in `/Applications/Numbers Creator Studio.app/.../FunctionHelp.bundle` has. Only the Spotlight index
  is built (macOS 10.14 and later; the app's minimum is 15), not the old LSM one. `<meta name="description">`
  is what `hiutil -F -v` reports as the page's description. `<meta name="robots" content="noindex">` on the
  contents page is honored (it is left out of the index, so a search word does not match it for every
  title). `AppleTitle` is on the contents page. Whether Help Viewer shows the description under a result
  is M3.
- **Q-E2 (book icon): not done.** It cannot be checked without Help Viewer, and a wrong `HPDBookIconPath`
  is a silent failure. Should, not Must.
- **Q-E3 (`helpmenu`): done.** It prints each item's enabled state, key equivalent and action, and whether
  the bundle declares a book and what it declares is there.
- **Q-E4: done.** The item's enabled state follows `CFBundleHelpBookFolder` and `CFBundleHelpBookName`
  (`HelpBookDeclaration`, tested): dimmed in a copy of the bundle with the keys removed (checked).

## Acceptance criteria

Tests are in `Tests/PhotoCoreTests/HelpBookTests.swift` (the converter on small guides) and
`InAppHelpTests.swift` (the real guide, both books). `AboutWiringTests` was updated for the moved Help
group.

| AC | How checked | State |
| --- | --- | --- |
| AC1 (book matches guide) | `InAppHelpTests.everyLineIsInTheBook` (every guide line that belongs in a book, after markup, is in its pages: more than 1500 lines for the library, with a floor), `editFlowsThrough` (a sentence edited in the guide changes in the book and no other page changes, in both books) | Done |
| AC2 (nothing generated is tracked) | `generatedFilesAreNotTracked` (`git ls-files` has no `.help/` or index file; `git check-ignore` confirms `build/` is ignored) | Done |
| AC3 (Help menu, opens the book) | `helpmenu` on a copy of the bundle: `[Gus Help {enabled, no key}, —, About Gus {enabled, no key}]`, book found. Opening Help Viewer: **manual M1** | Menu done; opening is the owner's check |
| AC4 (Help ▸ Search stays) | `helpmenu` reports the Help menu is the one in the menu bar that AppKit treats as the help menu (`in menu bar true`); the search field is the system's, added to that menu. The wiring test checks `HelpCommands` does not touch it. On screen: M1 | Done; M1 |
| AC5 (contents, topics, index) | `contentsListsEveryTopic` (every topic is listed and linked, one `h1`, a way back, page count is topics + 2), `titlesAndDescriptions`, `indexedBook` (index lists every topic and not the contents page, holds a phrase from a topic body, and not `photocli`). Search result on screen: **manual M3** | Done; M3 |
| AC6 (no network) | `nothingIsLoadedFromOutside` (no script, import, font, image, form, `src`, `url(`; every `href` is one of the book's own files), `noRemoteResources`. The allowlist tests are unchanged and pass in the full run | Done |
| AC7 (name only from build values) | `nameComesFromTheBuildValues` (the product name is in `index.html` only; building with another name changes that page and no other), `guideDoesNotNameTheProduct`; `BrandingTests` passes | Done |
| AC8 (nothing for developers) | `nothingForDevelopers` (no link leaves the book; no `photocli`, `swift run`, `README`, `--library-root`, "Development options", "Scripting" in any page; Data locations is in the library book only), `developerSentencesAreMarked` (all eight sentences, and every `photocli` or `swift run` line, are in a not-in-book region) | Done |
| AC9 (broken guide fails) | `HelpBookTests.missingTarget`, `brokenMarkers`, `linkToTheOtherBooksTopic`, `structureErrors`, `indexFailure`; by hand, the real tool with a copy of the guide whose link points at a missing topic: `error: help-book: USER_GUIDE.md:<line>: link to #exporting-nothing: there is no such topic in the library book …`, exit 1; the script's `set -eu` stops the build (`scriptMakesTheBooks` checks nothing hides the exit status) | Done |
| AC10 (cross-references are links) | `crossReferencesAreLinks`: both books build (an unresolved link throws), at least 13 links, no `see **Title**` that names a topic is left as bold words | Done |
| AC11 (importer's book) | `importerTopics` (exactly About the importer, Importing from a card or folder, Import options; a title unlike the library's), `importerMentionsNothingItLacks` (no publish, album, Immich, keyword, adjust, export, stack, sidebar, loupe, mask, crop, HDR; no library, server, Settings, catalog or project outside the About page; `preset` only as "metadata preset"); `helpmenu` on a copy of the importer: `[Gus Importer Help {enabled, no key}, —, About Gus Importer {enabled, no key}]`. Opening it: **manual M8** | Menu done; opening is the owner's check |
| AC12 (markers) | `markersAreInvisibleOnGitHub` (every `<!--` is a valid marker alone on its line, balanced, or the one author's note), `regionsLandInTheirBook` (a second scanner of the regions: library-only sentences only in the library book, importer-only only in the importer's, not-in-book in neither; all three kinds present), `HelpBookTests` (`markersChooseTheBook`, `regionsCompose`, `paragraphJoinsAfterACut`, line numbers kept) | Done |

R-level notes: R4 and R10 (relative units, system colors, `color-scheme`, no `px` text) are tested in
`noRemoteResources`; R7's three failures (missing file, bad link, `hiutil` failing) are `HelpBookError`s that
the tool prints and exits 1 on; R8 is AC10. The design's optional previous/next links are built.

## The guide's edits (RI-1 to RI-3)

All in `docs/USER_GUIDE.md`, written by a one-off script and checked by a word-by-word comparison with the
guide at `e6efb7f` (only the words below changed; everything else is moved or has a heading or a marker
added). What is not a pure move, so the designer can check it in the design review:

- **Structure (G2).** `##` chapters: Importing, Browsing and culling, Organizing, Editing, HDR, Exporting and
  publishing, About and data. Topics per design §5.2, each with a `###` heading; the bold
  run-in leads that were only labels (Film strip, Keywords, Suggested keywords, Albums and smart albums,
  Renaming…, Copies, Merging to HDR, Removing…, XMP sidecars, HDR, HDR photos with a gain map, Masks from the
  photo, Editing at 100%, Raw files macOS can't decode, Sharpening Map, Stacking…, Publishing again…, Share
  links, the two Apple Photos topics, History, Undo, About, Importing from a card, Importing from an Immich
  server) became the heading and their sentence now starts with a capital; the leads that are a sentence's
  subject (Review, Comparing two photos, Show in Finder, Videos, Crop & Straighten, Spots, Masks, Black &
  White, Machine learning noise reduction, Lens, Color Fringes, Color Alignment, Presets, the preset and
  Copy leads, Export, Publishing to an Immich server) stay in the text under their heading.
  Moved whole: Videos, Offline photos, Show in Finder, the HDR merge, History and Undo, the Publishing run
  and results paragraphs (to sit with Publishing to an Immich server, as design §5.2 says), the keyboard
  table (a `### Keyboard shortcuts` heading was added; it had none).
- **G1, G6.** The opening says the guide is the app's help and that **Help ▸ Search** finds its topics (it
  names no product); the README line is kept for repository readers, marked not-in-book.
- **G3.** Retitled: "Publishing again to an Immich server", "Publishing again to Apple Photos", "Importing
  from a card or folder". "Activity" and "Culling and filtering" are split from the one paragraph that held both.
- **G4.** Thirteen cross-references became links (design §7.1's table). One differs from the design's
  table: L1107 ("match the menu commands below") links **Saving and importing presets** and **Managing
  presets** only, since Copy and paste adjustments is not what the **Save…**, **Import…** and **Manage…**
  buttons match. The same-topic "see below" and "(below)" and the Immich run's "described above" stay as words.
- **T4.** "listed under **Library ▸ Changed on Disk**" now reads "under **Changed on Disk** in the sidebar's
  Library section". T8 and T9 (optional) were left.
- **RI-1, the mixed import paragraph.** Split by sentence, so each book gets whole sentences: the shared
  sentences say the same as before ("lists cards and chosen folders", "the same menu shows videos"); the
  clauses that were library-only became sentences of their own, marked library-only: "**File ▸ Import from
  Card or Folder…** (⌘I) opens the import window.", "You can turn that off in **Settings**." (was "unless that
  is turned off in Settings"), "The pop-up also lists the Immich servers you added (see …)", "The same menu
  also shows the photos already in the library (marked In Library and never imported).", "It also sets the
  project: a new one named from a template, or an existing one." (the project was in the list of what the
  options set). The one importer-only text is the new topic **About the importer** (six sentences: what it
  is, no library, servers, Settings or catalog, that it only copies and leaves the card alone unless told,
  new sidecars only, no duplicate marking, the library app can import the copies later; all as
  `SCOPE.md` and `CLAUDE.md` record the importer).
- **RI-2, the eight sentences.** Each is its own line or sentence inside a not-in-book region. Five were
  clauses, so the sentence was split and the developer part became a sentence of its own (the facts are
  unchanged, the words around them are not): "`photocli render` is always SDR too." (gain map), "`photocli
  render` shows them too." (Spots), "`photocli` applies the same correction too." (Color Alignment),
  "`photocli` can't publish either." (Immich), "`photocli` can't publish to Apple Photos either." (Apple
  Photos); the three whole sentences (Black & White, History, About's `swift run`) were only marked. The
  remaining "The standalone importer can't publish" sentences stay in the book.
- **Markers.** `<!-- book: library-only -->`, `<!-- book: importer-only -->`, `<!-- book: not-in-book -->`,
  closed by `<!-- /book -->`; regions compose when nested. Unmarked text is in both books, so every
  chapter except Importing is wrapped as library-only; a new chapter outside a region would go to the
  importer, which `importerTopics` (exactly three topics) catches. Cost on GitHub: the marker lines are
  invisible, but a comment line ends a paragraph there, so where a marker sits inside a paragraph GitHub
  shows it as two or three short paragraphs (the book joins them). Marked text is never searchable (test).
  The development sections (`## Development options`, `## Scripting`) are wrapped as not-in-book.
- One author's note comment under the title points at the converter's doc comments for the structure and the
  markers; the converter drops it and GitHub hides it.

## Design questions

None blocking. For the designer's review, FYI:

1. **Topic length.** Importing from an Immich server (137 lines) and Publishing to an Immich server (128)
   are one page each, as design §5.2's map lists them, though §5.1 asks to split a topic past about 120
   lines. The Immich import has no sub-leads to split at. Splitting means new headings and moving
   paragraphs, so I did not; the cost of splitting is a guide edit and links, about an hour. Recommendation:
   leave it (the follow-up "edit the guide for readers" in design §13 is where it belongs).
2. **Keyboard shortcuts' search description** is generated, "Columns: key, grid, loupe.", because the topic
   opens with a table and has no sentence. A one-line introduction in the guide would be better text but is
   new copy (design §3.1 forbids). Recommendation: leave it.

## Requirements issues

None. R11's marker form was left to me by RI-1: line-level, begin and end markers, regions compose.

## Complexity

The field says Routine and nothing here breaks the PRD's two conditions for Hard (no file writing outside the
library, no parser beyond the guide's own Markdown). But `docs/WORKFLOW.md`'s risk list names "a subprocess",
and `HelpIndexer` runs `/usr/bin/hiutil` (at build time in `help-book` and in the tests; never in the app).
Whether that makes it `hard` for the code reviewer's model (opus) is the main session's and the owner's call;
I would run the reviewer on opus for it, since the converter is also a new parser. `/security-review` is not
needed in my view: nothing is read from outside the repository and nothing runs at launch.

## Findings

First-pass reviews ([`code-review.md`](code-review.md), [`review.md`](review.md)), fixed on 2026-12-04. The reviewers
confirm each fix in their own file. The commit hashes are on the branch.

| # | Finding | Result | Commit |
| --- | --- | --- | --- |
| C1 | CI treated `docs/USER_GUIDE.md` as documentation | Fixed (owner ruling): `detect-code-changes/action.yml` reports `code=true` when the changed files include `docs/USER_GUIDE.md`, alone or with other docs. Checked the shell logic on four file lists (docs only: false; guide alone: true; guide with docs: true; source: true). The `docs/WORKFLOW.md` exception was the main session's (3612439), not edited here | b78628e |
| C2 | `importerTopics` had the product name typed in | Fixed: both names come from `Self.name(for:)` | 347b771 |
| C3 | `HelpMenuProbe` doc comment named `registerBooks` | Fixed: the comment says what the probe checks (folder, identifier, access page) | bd65623 |
| C4 | A `### Index` topic or an empty slug would overwrite or break the contents page | Fixed: `GuideParser.parse` throws a `HelpBookError` with the line for the slug `index` (any case) and for an empty slug. New test `reservedSlugs`; it fails on the unfixed parser (run, four expectations failed) and `Indexes` still builds | d4693ef |
| C5 | `developerSentencesAreMarked` passed on a bare count that the development chapters alone satisfied | Fixed: the test counts developer lines only before `## Development options` (at least eight: the eight sentences are still in the guide), requires every one to be in a not-in-book region, and checks no page of either book holds `photocli` or `swift run`. Not run against a guide with the eight deleted (by reading: the count is of topic lines only, the 8 are lines 626, 847, 1041, 1197, 1296, 1619, 1820, 1844) | 347b771 |
| F1 | The opening said "the first item of the Help menu" | Fixed, in the wording the review gave: "In the app, **Help ▸ ‹app name› Help** opens this guide, and **Help ▸ Search** finds its topics." Both books carry it (read in the built `index.html`) | f47e54d |
| F2 | Table wrapper not keyboard-reachable; long tokens did not wrap | Fixed: `<div class="table" role="region" aria-label="‹topic title, escaped›" tabindex="0">`, and `code, td { overflow-wrap: anywhere; }` in `help.css`. The focus ring is untouched (a test checks the stylesheet has no `outline`). Tests: `listsAndTables` (updated) and `tableWrapperAndWrapping`. On screen: M4 (Tab reaches the table, arrows scroll it) | d4693ef |
| Designer's ruling §14.4 | Clause splits | Stands: no wording change | none |
| C6 | Both detection lines piped `printf` into `grep -q`, so under `pipefail` a SIGPIPE made `!` true and the job set `code=false` | Fixed (owner ruling 2026-12-04, both lines: the new `docs/USER_GUIDE.md` line and the older docs-filter line): `detect-code-changes/action.yml` now reads `grep … <<<"$files"` in both; behavior is otherwise identical, and a comment says why there is no pipe. Results below | 8f4ffcf |

| O1 | Owner finding at sign-off (2026-12-04): each book's contents page showed the guide's placeholder literally, "In the app, **Help ▸ ‹app name› Help** opens this guide…" (library and importer, seen in Help Viewer). Expected "Help ▸ Gus Help" and "Help ▸ Gus Importer Help". The designer had accepted the literal placeholder; the owner's finding overrides that | Root cause: F1's wording put the token in the guide, and nothing in `HelpBook.build` filled it. Fixed: `Renderer.filled(_:)` replaces `HelpBook.appNameToken` (`‹app name›`, and only it) with the `--name` the build passes (the value that also titles the book), in running text, code spans and topic descriptions, before escaping. A token left anywhere else (a heading) makes `build` throw, so it cannot ship as a placeholder. `docs/USER_GUIDE.md` is unchanged (`guideDoesNotNameTheProduct` passes). The other `‹…›` (`‹name›`, `‹n›`, `‹bundle id›`, `‹server name›`, `‹album or All Photos›`, `‹total›`) are untouched. Tests: `InAppHelpTests.openingNamesTheHelpItem` (both books: own menu item, not the other's, no token in any page, the other placeholders still in the library book), `HelpBookTests.appNameIsFilled` (both audiences, a name with `<`, `&` and `"` escaped; text, code span, description), `otherPlaceholdersStay`, `tokenInHeadingFails`. With the fill disabled, 17 tests failed (run); `everyLineIsInTheBook` now replaces the token with the name before comparing. Read in the built books: library "Help ▸ Gus Help", importer "Help ▸ Gus Importer Help", no `‹app name›` in any page | 8b7df0c |

**AC7 and O1.** `nameComesFromTheBuildValues` (the name is in `index.html` only; another name changes that page only) needed no change: the token occurs only in the contents page's opening, so the fill lands on `index.html` alone. If a later guide edit put the token in a topic, that test would fail on purpose, since the name would then be on a topic page and AC7's wording ("only from the build values", the contents page) would need a ruling; the token in a topic's text is the one case it would catch.

**C6 run results.** I extracted the step's `run:` block from the old and the new `action.yml` and ran each under `bash --noprofile --norc -eo pipefail` (GitHub's invocation; the bash here is macOS 3.2.57, no newer bash installed), with `GITHUB_EVENT_NAME=push`, a scratch `GITHUB_OUTPUT`, and a stub `git` on `PATH` printing the list under test. Each list ran 10 times per version:

| File list | Expected | New (10 runs) | Old (10 runs) |
| --- | --- | --- | --- |
| the guide alone | true | 10 true | 10 true |
| `docs/features/x/status.md` alone | false | 10 false | 10 false |
| `README.md` plus the guide | true | 10 true | 10 true |
| `Sources/PhotoCore/a.swift` | true | 10 true | 10 true |
| `docs/archive/USER_GUIDE.md` | false | 10 false | 10 false |
| 8,000 `docs/features/…/status.md` names (335 KB) then the guide | true | 10 true | 10 true |
| the guide, then the same 8,000 names | true | 10 true | 10 false (the C6 bug) |
| 2,000 `Sources/…` names (94 KB) | true | 10 true | 10 false (the older line's bug) |

The old version's failures are deterministic (grep exits at its first match while `printf` is still writing; 10 of 10), so the fix is shown by the unfixed script failing. The new version cannot take a SIGPIPE: no pipe is left in the condition. Scripts and lists are in the session scratchpad, not committed.

## Manual checks (for a person)

The debug script cannot see Help Viewer, and a test launch that opens it would take focus from whoever is
typing, so none was made. The owner starts a bundle the usual way. Design §10.2 lists M1 to M9; the ones that
decide whether this feature works at all:

- **M1.** Library app: Help menu: search field, **Gus Help**, a separator, **About Gus**. Choose **Gus Help**:
  Help Viewer opens on "Gus Help" with the chapters and topics. **This is Q5's open half: if nothing opens,
  or Help Viewer reports no book, tell me.**
- **M2.** ⌘? opens the Help menu with the search field ready; neither item shows a key.
- **M3.** Help ▸ Search "sidecar": a Help Topics result **XMP sidecars** appears (with its description line if
  Help Viewer shows one) and opens that topic.
- **M4.** Follow a link (Publishing to an Immich server → Share links), Back, the Contents link, Keyboard
  shortcuts at a narrow width (the table scrolls).
- **M5, M6.** Light and dark and Increase Contrast; Help Viewer's text size.
- **M7.** Wi-Fi off: help opens and searches.
- **M8.** The importer's menu and book (three topics; "job code" finds a topic; "sidecar" is not a library
  topic there, though the About topic mentions sidecars).
- **M9.** After rebuilding with an edited sentence, quit Help Viewer and reopen: the new sentence shows. If
  the old one does, Help Viewer's cache holds it: `rm -rf ~/Library/Caches/com.apple.helpd` (the macOS 27
  folder is `com.apple.helpd`; the design's `com.apple.help*` matches it), or `hiutil -P`, which quits Help
  Viewer and purges its caches.

A bundle copy for the checks above (own identifier, scratch library from `photobench`) was used for every
`helpmenu` run; the owner's library and preferences were not touched.

## Debug-script results

On `HelpCheck.app` (a copy of `build/Gus.app`, identifier `me.sesser.gus.helpcheck`, its book named
`me.sesser.gus.helpcheck.help`), a scratch library from `photobench generate --jpeg 4 --dng 0 --heic 0` and
`photobench import`, `--library-root` on every launch:

- `helpmenu`: Help menu in the menu bar true; items `[Gus Help {enabled, no key, action menuAction:}, —, About
  Gus {enabled, no key, …}]`; book folder `Help.help`, found, identifier matches, access page present.
- Without the two plist keys (`NoBook.app`): `[Gus Help {disabled, no key}, —, About Gus {…}]`, "book not declared".
- `about menus` and `about open help`: the Help menu has About Gus at 2 of 3 and it opens the one About
  window (as before the change). The importer copy: `[Gus Importer Help {enabled, no key}, —, About Gus
  Importer {enabled, no key}]`, and the same About checks.

## README (for the product manager at Ship)

- Repository layout: two new SwiftPM targets, `Sources/HelpBook` (the converter library) and
  `Sources/HelpBookCompiler` (the `help-book` tool), like `catalog-strings`; `Sources/PhotoCore/Help`
  (`HelpBookDeclaration`) and `Sources/PhotoUI/Help` (`HelpCommands`).
- Build: `Scripts/build-app.sh` now also builds `help-book` and puts `Help.help` in each bundle's
  `Contents/Resources`; both `Info.plist` templates declare it. The build needs `/usr/bin/hiutil` (macOS
  provides it) and fails with a message if the guide cannot be turned into a book.
- The user guide is now also the Help Book: a change to it changes what ships, and it has chapter and
  topic headings and book markers (the structure is in `Sources/HelpBook/Guide.swift`, the markers in
  `GuideMarkers.swift`).
- Proposed lines for `CLAUDE.md` (the owner's file): in Layout, `Sources/HelpBook` and
  `Sources/HelpBookCompiler` (the guide to the two Help Books, run by `Scripts/build-app.sh`); in the
  guide rules, that `docs/USER_GUIDE.md` is the Help Book's one source and that its `##`, `###` and
  `<!-- book: … -->` structure is read by the build.

## Follow-ups proposed (not done)

1. *Edit the user guide for readers* (enhancement, Routine), from design §13: lead each topic with a
   one-sentence summary (it becomes the search description), break long paragraphs, split the Immich topics.
2. *Guide: describe the Adjust tab's basic controls* (enhancement, Routine), from design §13.
3. *Contextual help buttons* (enhancement), from design §13, once topic titles are stable.
4. *Book icon for Help Viewer's search results* (enhancement, Routine): Q-E2, needs Help Viewer on screen.

## Next step

code-reviewer (opus, see Complexity) and the designer's review, then qa-tester. The owner's M1 and M3 decide
whether the system registers the book; if they fail, come back to the engineer with what Help Viewer showed.

## Final run (after O1, 8b7df0c)

`swift test` (1872 tests in 246 suites passed after 113.7 s, exit 0); `Scripts/build-app.sh all` (exit 0, both
bundles built and signed); `DEVELOPER_DIR=/Applications/Xcode_26.3.app/Contents/Developer swift build
--build-tests --scratch-path .build-xcode26.3` (Build complete, exit 0; no warning from the files touched). No
launch was made. Both built `index.html` files read: "Help ▸ Gus Help" and "Help ▸ Gus Importer Help".

## Earlier final run

After the last source edit (d4693ef), in this order: `Scripts/build-app.sh all` (exit 0, both bundles built
and signed); `swift test` (1868 tests in 246 suites passed after 120.8 s, exit 0);
`DEVELOPER_DIR=/Applications/Xcode_26.3.app/Contents/Developer swift build --build-tests --scratch-path
.build-xcode26.3` (Build complete, exit 0, no warning from the files this pass touched). The earlier run's
numbers (1866 tests) are superseded: two tests were added.
