# In-app help: QA

Owner: qa-tester. Date: 2026-12-04. Step 4 of `docs/WORKFLOW.md`.
Tested: `feature/in-app-help` at d7b688a, on a Mac16,8 (Apple M4 Pro), macOS 27.2.1 (26B131), Xcode 27 SDK 27.2 (Swift 6.4.2). Bundles built by `Scripts/build-app.sh all`; the CI toolchain build (`DEVELOPER_DIR=/Applications/Xcode_26.3.app/Contents/Developer swift build --build-tests --scratch-path .build-xcode26.3`) completes.
The branch moved to 309e38d while I worked (8f4ffcf, C6: a CI action file; and `status.md`). Nothing under `Sources/`, `Tests/`, `Scripts/` or `Package.swift` changed between the two, so the results below stand for both. I checked the new CI logic by hand (see Scripts, S8).

## Verdict

**Passes, with four acceptance criteria still open for a person (AC3, AC4, AC5, AC11): each is proved as far as files, tests and the debug script can go, and what is left is Help Viewer on screen.** No criterion failed and I have no finding that blocks sign-off; one nit (Q1) is for the engineer. M1 and M3 decide whether the system registers the book from a bundle in `build/`, which nothing but a person can show.

## Acceptance criteria

How is Test, Script or Person. Evidence names the test (suite `In-app help` is `InAppHelpTests`, suite `Help Book converter` is `HelpBookTests`), the script in "Scripts" below, or the P-number in "For a person". For every row marked Test I read the test and, for the ones that matter most, broke the behavior in a scratch copy and watched it fail (S6, S7).

| AC | How | Evidence | Result |
| --- | --- | --- | --- |
| AC1 (book matches the guide; an edit flows through) | Test, Script | `everyLineIsInTheBook` (every guide line that belongs in a book is in its pages, both books, with a floor of 1500 lines for the library), `editFlowsThrough` (one sentence edited: only its page changes, in both books). By hand, S5: one sentence edited in a copy of the guide, rebuilt with the real tool, `diff -r` of the two books shows the one page and the index differ. Bundles contain `Contents/Resources/Help.help` (S1) | Pass |
| AC2 (nothing generated is tracked) | Test | `generatedFilesAreNotTracked`. Also: `git ls-files` has no `.help/` or index file, `git check-ignore -v` names `.gitignore:4:/build/` for the book path, `git status` is clean after two builds | Pass |
| AC3 (Help menu lists "‹name› Help" first, then About; choosing it opens Help Viewer) | Script, Person | Menu: S2, `helpmenu` in the library app: `[Gus Help {enabled, no key}, —, About Gus {enabled, no key}]`, book folder found, identifier matches, access page present. Wiring: `helpMenuWiring`, `helpTitleIsInTheCatalog`, `declaration`. Opening Help Viewer: P1 | Open (menu Pass) |
| AC4 (Help ▸ Search is still there and the menu is the help menu) | Script, Person | S2: `help menu 'Help' in menu bar true` (it is `NSApp.helpMenu`, which is where AppKit puts the search field), and the menu bar is `[Gus, File, Edit, View, Photo, Adjust, Window, Help]`. The search field itself is the system's and is not an `NSMenuItem` the probe lists, so seeing it is P1 and P3. `helpMenuWiring` checks `HelpCommands` does not touch it | Open (menu Pass) |
| AC5 (contents lists every topic; one page per topic; the index lists a known word; a search result) | Test, Person | `contentsListsEveryTopic` (every topic linked from the contents page, a way back on each page, one `h1`, page count is topics plus two), `titlesAndDescriptions` (unique titles, descriptions of 150 or fewer), `indexedBook`, `HelpBookTests.writtenBook`. By hand, S3: `hiutil` lists 52 topics for the library and 3 for the importer, no contents page, "XMP sidecars" with its title and description; the decompressed index holds "a moment after they change" (UTF-16) and neither `photocli` nor `swift run`. Search result on screen: P2 | Open (index Pass) |
| AC6 (no network reference; allowlist tests unchanged) | Test | `nothingIsLoadedFromOutside` (no script, import, font, image, form, `src`, `url(`; every `href` is a file of the book), `noRemoteResources`. By hand, S4: the only `http` in either book is `<code>https://</code>` text in three Immich topics; the one stylesheet is local. `git diff develop...HEAD -- Tests` touches only the three help tests and `AboutWiringTests`; `RemoteBoundaryTests` passes in the full run. S7 (guide with an `<img>` or `<script>`) shows raw HTML is escaped as text and any link or image that leaves the book fails the build | Pass |
| AC7 (name only from the build values) | Test, Script | `nameComesFromTheBuildValues` (the name is in `index.html` only; another name changes that page and no other), `guideDoesNotNameTheProduct`; `BrandingTests` passes. S4: the name is in `index.html` and the book's `Info.plist` only, in each book | Pass |
| AC8 (no outside links; nothing for developers) | Test, Script | `nothingForDevelopers`, `developerSentencesAreMarked`. S4: in the built books no `photocli`, `swift run`, `--library-root`, `debug-script`, README, Scripting or Development options, and no `href` that is not a book page. S6 (mutation): taking the marker off one developer sentence fails four tests | Pass |
| AC9 (a broken guide fails the build with a message naming the problem) | Test, Script | `missingTarget`, `brokenMarkers`, `linkToTheOtherBooksTopic`, `structureErrors`, `indexFailure`, `scriptMakesTheBooks` (`set -eu`, no `|| true`). By hand, S5: a link to a missing topic: `error: help-book: USER_GUIDE.md:28: link to #exporting-nothing: there is no such topic in the library book …`, exit 1, no book written; an unclosed marker: exit 1 naming line 1949; a link, image or `../README.md` that leaves the book: exit 1; the real guide: exit 0. I did not run `Scripts/build-app.sh` against a broken guide (it would rebuild a scratch tree); the script's stop is by `set -eu` and the test that reads it. See Q1 for the line number | Pass |
| AC10 (cross-references are links) | Test | `crossReferencesAreLinks` (both books build, so no link is unresolved; at least 13 links; no `see **Title**` that names a topic is left as bold words). Read the guide: 13 `](#…)` links | Pass |
| AC11 (the importer's book is the import topics only; its Help menu; opens in Help Viewer) | Test, Script, Person | Book: `importerTopics` (exactly About the importer, Importing from a card or folder, Import options; a title different from the library's), `importerMentionsNothingItLacks`. S3: `hiutil` lists those three. Menu: S2, `helpmenu` in the importer: `[Gus Importer Help {enabled, no key}, —, About Gus Importer {enabled, no key}]`, book found. Opening: P4 | Open (book and menu Pass) |
| AC12 (markers: library-only, importer-only and not-in-book land where they should; invisible on GitHub) | Test | `regionsLandInTheirBook` (a second scanner of the regions), `markersAreInvisibleOnGitHub` (every `<!--` is a valid marker alone on its line, balanced, or the one author's note), `HelpBookTests` (`markersChooseTheBook`, `regionsCompose`, `paragraphJoinsAfterACut`, line numbers kept). I checked the guide has no fenced code (where a comment would show) and that every comment line begins at column 0. S6 and S7 (mutations) show the importer test and the developer tests react to a removed marker | Pass |

The design's "needs manual check" items (M1 to M11) are all in "For a person"; none was scriptable without opening Help Viewer.

## Counts

Twelve criteria. Passed by test: 8 (AC1, AC2, AC6, AC7, AC8, AC9, AC10, AC12), AC1, AC8 and AC9 also by hand. Passed by script: 0 whole; the menu halves of AC3, AC4 and AC11 passed by script. Open for a person: 4 (AC3, AC4, AC5, AC11), each with its test or script half passed. Failed: 0.

Tests run: `swift test`, 1868 tests in 246 suites passed (107.8 s). Focused: `swift test --filter "HelpBookTests|InAppHelpTests|AboutWiringTests|BrandingTests|LocalizationTests|RemoteBoundaryTests"`, 68 tests in 7 suites passed.

## Findings

**Q1 (Nit, for the engineer). A link error cites the paragraph's first line, not the link's.** The guide's error says `USER_GUIDE.md:<line>` and names the bad anchor, so AC9's "naming it" holds. But the line is where the paragraph starts in the book's text. With a link to a missing topic put on line 40 of `docs/USER_GUIDE.md`, it reports line 28 (the start of the import paragraph that the markers cut into pieces); a link on line 718 reports 712. The Immich paragraphs run to about 60 lines, so the number can be that far off. Expected: the line of the link (or, if that cannot be known after the join, "in the paragraph starting at line N"). Steps: S5. Not blocking; the message's anchor finds the link with one search.

No other finding. Observations, not findings:

- `helpmenu` does not list the search field: it is the system's item, not part of the menu's items. AC4's "present" is therefore on screen (P1, P3), and the script proves only that the menu is the one AppKit treats as the help menu.
- `hiutil` on CI (macOS 26) is unverified, as `status.md` says: it ran here on macOS 27.2. If CI fails, it fails by name in `writtenBook`, `indexedBook` or `indexFailure`, or in the bundles job.
- The new tests have no "fails on develop" run: they need the `HelpBook` target and the Help Book code, which `develop` lacks, so they cannot compile there. I broke the behavior instead (S6, S7).
- Complexity: the diff runs a subprocess (`/usr/bin/hiutil`) at build time and in tests, a risk area by the letter of `docs/WORKFLOW.md`. Both reviewers raised it; the owner decides. It changes nothing in what I tested.

## Scripts

Everything ran from `/private/tmp/claude-501/s/915634400680/scratchpad/qa` with copies of the bundles, given their own identifiers and re-signed, and a scratch library from `photobench`. No `open`, no activation: every launch was the executable with `--library-root`.

**S0, setup**

```
Scripts/build-app.sh all
swift run -c release photobench generate --output $S/qa/photos --jpeg 4 --dng 0 --heic 0
swift run -c release photobench import --library-root $S/qa/lib --source $S/qa/photos
cp -R build/Gus.app QA.app
cp -R "build/Gus Importer.app" QAImp.app
plutil -replace CFBundleIdentifier -string me.sesser.gus.debugtest QA.app/Contents/Info.plist
plutil -replace CFBundleIdentifier -string me.sesser.gus.importer.debugtest QAImp.app/Contents/Info.plist
cp -R QA.app NoBook.app
plutil -remove CFBundleHelpBookFolder NoBook.app/Contents/Info.plist
plutil -remove CFBundleHelpBookName NoBook.app/Contents/Info.plist
codesign --force --deep --sign - QA.app; codesign --force --deep --sign - QAImp.app; codesign --force --deep --sign - NoBook.app
```

`$S` is the scratchpad folder. The books keep their own identifiers (`me.sesser.gus.help`, `me.sesser.gus.importer.help`): the probe checks they match what `CFBundleHelpBookName` names, and they do.

**S1, the book on disk.** `find QA.app/Contents/Resources/Help.help -type f`: the book's `Contents/Info.plist` (`HPDBookAccessPath` index.html, `HPDBookCSIndexPath` search.cshelpindex, `HPDBookTitle` "Gus Help", `HPDBookType` 3, identifier `me.sesser.gus.help`), and in `Contents/Resources/en.lproj`: 53 pages (the contents page and 52 topics), `help.css` and `search.cshelpindex` (dated at my build). The importer's book: `index.html`, three topic pages, `help.css`, the index; title "Gus Importer Help".

**S2, the Help menu (AC3, AC4, AC11)**

```
QA.app/Contents/MacOS/Gus --library-root $S/qa/lib --debug-script "wait 2; helpmenu; quit"
NoBook.app/Contents/MacOS/Gus --library-root $S/qa/lib --debug-script "wait 2; helpmenu; quit"
"QAImp.app/Contents/MacOS/Gus Importer" --library-root $S/qa/lib --debug-script "wait 2; helpmenu; quit"
```

Library app: `help menu 'Help' in menu bar true items [Gus Help {enabled, no key, action menuAction:}, —, About Gus {enabled, no key, action menuAction:}] | book folder Help.help name me.sesser.gus.help found true identifier matches true access page true | menu bar [Gus, File, Edit, View, Photo, Adjust, Window, Help]`.
Copy with the two keys removed: `[Gus Help {disabled, no key}, —, About Gus {enabled, …}] | book not declared`: the item is dimmed, as design §2.2 asks.
Importer: `[Gus Importer Help {enabled, no key, …}, —, About Gus Importer {enabled, no key, …}] | book folder Help.help name me.sesser.gus.importer.help found true identifier matches true access page true | menu bar [Gus Importer, File, Edit, View, Window, Help]`. Each run exited 0 and no process was left.

**S3, the index (AC5, AC11)**

```
hiutil -I corespotlight -F -v -f QA.app/Contents/Resources/Help.help/Contents/Resources/en.lproj/search.cshelpindex
compression_tool -decode -a lzfse -i <that index> -o idx.raw
```

52 pages listed for the library, none of them `index.html`; `/xmp-sidecars.html` has Title "XMP sidecars" and a description that starts "Ratings, flags, labels, keywords, creator, copyright…". The importer's index lists `/about-the-importer.html`, `/importing-from-a-card-or-folder.html` and `/import-options.html`. In the decompressed library index, "a moment after they change" is present as UTF-16LE, and `photocli` and `swift run` are in neither encoding. The guide has 53 `###` headings; one is the importer-only topic, so 52 is right.

**S4, a scan of the built pages, independent of the tests (AC6, AC7, AC8)**

```
grep -ho "https\?://[^\"' <]*" $R/*.html $R/*.css
grep -il -E "<script|src=|url\(|@import|@font-face|<img|<iframe" $R/*.html $R/*.css
grep -ho '<link[^>]*>' $R/*.html | sort | uniq -c
grep -il -E "photocli|swift run|library-root|debug-script|README|scripting|development options" $R/*.html
grep -ho 'href="[^"]*"' $R/*.html | sort -u | grep -v -E 'href="[a-z0-9_-]+\.html"|href="help.css"'
grep -l "Gus" -r Help.help
```

Both books: the only `http` is `<code>https://</code>` or `<code>http://</code>` text, in importing-from-an-immich-server, publishing-to-an-immich-server and share-links; no script, `src`, `url(`, `@import`, font, image or frame; the only `<link>` on any page is `<link rel="stylesheet" href="help.css">`; no developer word; every `href` is a page of the book or `help.css`, and none dangles; "Gus" is in `index.html` and the book's `Info.plist` only. `help.css` uses `Canvas`, `CanvasText`, `LinkText`, `rem` and `em`, and `color-scheme: light dark`.

**S5, the tool on edited and broken copies of the guide (AC1, AC9)**

```
BIN=.build/out/Products/Release
help-book docs/USER_GUIDE.md library --name Gus --identifier me.sesser.gus.qa.help --version 1 --build 1 broken/okout
help-book broken/guide-edit.md library … broken/editout
diff -rq broken/okout/Help.help broken/editout/Help.help
help-book broken/guide-link.md library … broken/out-link
help-book broken/guide-link2.md library … broken/out-l2
help-book broken/guide-marker.md library … broken/out-marker
```

- Real guide: `52 topics for the library book`, exit 0.
- `guide-edit.md`: "Every copy is read back and compared by hash before it counts." replaced by one sentence of my own. The two books differ in `importing-from-a-card-or-folder.html` and `search.cshelpindex` only, and "QA edit" is in that page only.
- `guide-link.md`: the first `(#importing-from-an-immich-server)` changed to `(#exporting-nothing)` (guide line 40): `error: help-book: USER_GUIDE.md:28: link to #exporting-nothing: there is no such topic in the library book (a topic's anchor is its heading in lowercase with hyphens)`, exit 1, nothing written.
- `guide-link2.md`: the link on line 718 changed to `(#nope)`: the error says line 712 (the paragraph's start). That is Q1.
- `guide-marker.md`: a `library-only` marker opened at the end and never closed: `error: … USER_GUIDE.md:1949: the library-only region is never closed with <!-- /book -->`, exit 1.

**S6, mutations of the guide in a scratch clone of the checkout, run with `swift test --filter InAppHelpTests` (the clone is deleted)**

- Deleted the two marker lines around "`photocli render` is always SDR too." (guide line 1296): `developerSentencesAreMarked` fails three expectations, `nothingForDevelopers` fails for the library book, and `indexedBook` fails ("nothing marked not-in-book is searchable"). Four tests report the same sentence.
- Deleted the two `library-only` marker lines around "You can turn that off in **Settings**." (line 33): `importerMentionsNothingItLacks` fails (the importer's book mentions Settings).

**S7, the tool with outside references added to the library book's text (AC6, AC8)**

A line inserted before `## Browsing and culling`: `![logo](https://example.com/a.png)`, `[the site](https://example.com)` and `[readme](../README.md)` each exit 1 with `link to “…” leaves the book; only links to topics (#anchor) are kept, so mark the text <!-- book: not-in-book --> or remove the link`. `<img src="https://…">` and `<script src="https://…">` written in the text are escaped to `&lt;img …&gt;` on the page, not emitted as tags; a bare `https://…` stays text.

**S8, the CI change that arrived while I worked (8f4ffcf)**: the new condition run under `bash --noprofile --norc -eo pipefail` with four file lists: `docs/USER_GUIDE.md` alone gives code true; `docs/features/a/status.md` alone gives false; `README.md` with the guide gives true; `Sources/a.swift` gives true.

**After the run.** No `Gus` or `Gus Importer` process is running (`pgrep -x`, and a `pgrep -f` for the three copies). `find ~/Library/Application\ Support/Gus -newer <marker taken before the first build>` found nothing. The two copies' own preference files were the only new files under Library with "gus" in the name (my identifiers `…debugtest`); I removed the importer's. `git status` in the checkout is clean (`build/` is ignored).

## For a person

Help Viewer is a separate app the debug script cannot see, and a launch that opens it takes the keyboard from whoever is typing, so I made none. The list is in the order that matters: P1 and P2 say whether the feature works at all. None of these needs VoiceOver, macOS 15 or macOS 26.

To build the bundles and start them on a scratch library (zsh):

```
cd /Users/randy/Projects/Gus
git switch feature/in-app-help
Scripts/build-app.sh all
mkdir -p "$TMPDIR/help-qa"
swift run -c release photobench generate --output "$TMPDIR/help-qa/photos" --jpeg 4 --dng 0 --heic 0
swift run -c release photobench import --library-root "$TMPDIR/help-qa/lib" --source "$TMPDIR/help-qa/photos"
open -n build/Gus.app --args --library-root "$TMPDIR/help-qa/lib"
```

The importer, for P4: `open -n "build/Gus Importer.app" --args --library-root "$TMPDIR/help-qa/lib"`.

- **P1 (M1: AC3, AC4, AC11's library half).** In the library app, open the Help menu. Look for: the search field first, then **Gus Help**, a separator, **About Gus**, and no key shown on either item. Choose **Gus Help**. Help Viewer should open on a page titled "Gus Help" with seven chapters and the topics under them. If nothing opens, or Help Viewer says it has no book, that is the one open half of the book's registration from a bundle in `build/`: note what it showed and come back. Also note what the book's icon and title bar look like (design ruling 14.3: only something that looks broken becomes a bug).
- **P2 (M3: AC5).** Help ▸ Search, type `sidecar`. Look for: a Help Topics result **XMP sidecars** (with a description line, if Help Viewer shows one) next to any matching menu commands; choosing it opens that topic. Also type `keyboard` and note what the description line says (design ruling 14.2 accepts "Columns: key, grid, loupe.").
- **P3 (M2, and M10 if it fails).** Press ⌘?. Look for: the Help menu opens with the search field ready, and the book is not opened. If ⌘? does nothing at all (no menu opens), say so: the design's choice rests on it, and the fix would be to give **Gus Help** that key.
- **P4 (M8 and M11: AC11).** In the importer: the Help menu shows the search field, **Gus Importer Help**, a separator, **About Gus Importer**. Choose the first: the title is "Gus Importer Help", with three topics (About the importer, Importing from a card or folder, Import options). Search `job code`: a topic is found. Search `sidecar`: no library topic such as XMP sidecars appears (the About topic mentions sidecars, so it may). On the contents page of each book the opening reads "**Help ▸ Gus Importer Help** opens this guide, and **Help ▸ Search** finds its topics" in the importer's, and "**Help ▸ Gus Help** …" in the library's (P9 checks the lead).
- **P5 (M4).** In the library book: open **Publishing to an Immich server**, follow its link to **Share links**, go Back, use the Contents link. Open **Keyboard shortcuts** and narrow the window: the table scrolls and the page does not. With the keyboard, Tab should reach the table and the arrows scroll it (F2).
- **P6 (M5, M6).** With a topic open, switch System Settings ▸ Appearance between Light and Dark and turn Increase Contrast on and off: text, links, the table's lines and inline code stay legible and the page background follows. Use Help Viewer's text-size controls: the page scales and nothing overlaps or clips.
- **P7 (M7, may be left open).** With Wi-Fi off, help still opens and searches. Tests and my scan show no page loads anything from outside, so this is a confirmation, not a risk.
- **P8 (M9, may be left open).** Edit a sentence in `docs/USER_GUIDE.md`, rebuild, quit Help Viewer and reopen the topic: the new sentence shows. If the old one does, `hiutil -P` quits Help Viewer and purges its caches (or `rm -rf ~/Library/Caches/com.apple.helpd`). Undo the edit afterwards.
- **P9 (O1, M11).** On the contents page of each book (the library's in P1, the importer's in P4), read the first sentence: it names that book's own menu item exactly as the Help menu shows it ("Help ▸ Gus Help", "Help ▸ Gus Importer Help"), and the text "‹app name›" appears nowhere in either book. Other angle-bracket placeholders in the library book (‹name›, ‹n›, ‹bundle id›, ‹server name›, ‹album or All Photos›, ‹total›) are meant to stay.

## Follow-up

Reruns after fixes and the owner's sign-off go here. The sign-off is at the end.

### Rerun after O1 (fix 8b7df0c; branch at 6c0ca62), 2026-12-04

The owner's finding O1: each book's contents page showed "‹app name›" literally. Fixed in 8b7df0c (`status.md`, O1); code review (fourth pass) and the designer's follow-up confirm it. Nothing under `Sources/`, `Tests/`, `Scripts/` or `Package.swift` changed after 8b7df0c.

- **Suites.** `swift test --filter "InAppHelpTests|HelpBookTests"`: 50 tests in 2 suites pass, among them `InAppHelpTests.openingNamesTheHelpItem` ("R5: the contents page's opening names this book's menu item, from the build values", both books), `AC7: the product name is in the contents page and nowhere else, whatever it is` and the fill tests in `HelpBookTests`. Full `swift test`: 1872 tests in 246 suites pass.
- **Build.** `Scripts/build-app.sh all` completes (library and importer; the importer's book has 3 topics).
- **The built books** (`build/Gus.app` and `build/Gus Importer.app`, `Contents/Resources/Help.help`), read with `grep` over every file of each book:
  - Library `index.html`: "Help ▸ Gus Help". Importer: "Help ▸ Gus Importer Help".
  - `‹app name›` (and the words "app name") occur in no file of either book: 0 files each.
  - Other placeholders stay in the library book: ‹name› (10), ‹n› (4), ‹album or All Photos›, ‹bundle id›, ‹server name›, ‹total› (1 each). The importer's book has none (its three topics use none).
- **Lead tied to the menu title.** A scratch copy of each bundle (own identifier `….debugtest`, ad-hoc signed, `--library-root` on a photobench library, not activated), script `wait 2; helpmenu; quit`:
  - Library: items `[Gus Help, —, About Gus]`, book `me.sesser.gus.help` found, identifier matches, access page true.
  - Importer: items `[Gus Importer Help, —, About Gus Importer]`, book `me.sesser.gus.importer.help` found, identifier matches, access page true.
  The first menu item's title is the name in each book's lead.
- **After the run.** No `Gus` or `Gus Importer` process is running; nothing under `~/Library/Application Support/Gus` is newer than when I started; no launch was activated and Help Viewer was not opened. `git status` is clean before this file.

Result: O1 is fixed; AC7 and AC11 still pass; no new finding. P4's expected lead is updated and P9 is new (the owner reads the corrected lead in both books in Help Viewer, the one thing the script cannot show).

| Item | Result |
| --- | --- |
| Q1 | Open (nit) |
| O1 | Fixed (8b7df0c), confirmed by tests, the built books and `helpmenu` |
| P1 to P9 | Open |

### Owner's sign-off, 2026-12-04

The owner signed off on 2026-12-04 at commit 54ae57a (the bundles they checked were built from that source). Recorded by qa-tester from the main session's relay; nothing committed by me.

- **Checks left open: none.** The owner named none, so P1 to P9 count as done by the owner. The Open entries above (AC3, AC4, AC5, AC11 and the P rows) are closed by this sign-off.
- **O1** (the literal "‹app name›" on the contents page), found by the owner at the first round of checks: fixed in 8b7df0c and confirmed by the owner (and earlier by the rerun above).
- **Nits left unfixed by the owner's choice:** Q1 (a link error cites the paragraph's first line, not the link's) and C7 (the `build` doc comment's Throws list does not name the token error). Neither blocks; no issue was asked for.

**Known limit of P8 (observed by the owner while checking O1).** After a rebuild, Help Viewer kept showing the old page. helpd caches the book by identifier and version (`me.sesser.gus.help*0.1.0`) in `~/Library/Group Containers/group.com.apple.helpviewer.content/Library/Caches/`, and `hiutil -P` did not clear that copy. What cleared it: quit `helpd` and Help Viewer (the Tips process), then delete that cached book's folder. So a rebuild, or an update that keeps the same version, can show stale help until the version changes or the cache is cleared. This is wider than P8's own hint (`hiutil -P`, or `rm -rf ~/Library/Caches/com.apple.helpd`), which did not suffice here. The owner did not ask for a fix.

| Item | Final result |
| --- | --- |
| AC3, AC4, AC5, AC11 | Done by the owner (P1 to P9) |
| O1 | Fixed (8b7df0c), confirmed |
| P1 to P9 | Done by the owner, none left open |
| P8 | Done; known limit above (stale cache for an unchanged version) |
| Q1, C7 | Nits, not fixed, by the owner's choice |
