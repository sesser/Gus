# In-app help: code review

Owner: code-reviewer. Date: 2026-12-04. Step 4 of `docs/WORKFLOW.md`.
Reviewed: `feature/in-app-help`, f7b7e5a..64d8b71 (5 commits; the design commit e6efb7f has no code).
Build and tests: `swift build --build-tests` clean; `swift test` 1866 tests in 246 suites passed (114.7 s);
`swift test --filter "HelpBookTests|InAppHelpTests"` passed 30 of 30 runs; `help-book` run by hand on the real
guide (exit 0) and on a copy with one link broken (exit 1, message below); the engineer's `build/Gus.app`
passes `codesign --verify --deep --strict` with `Help.help` inside.

## Verdict

Not quite ready: the code is correct and well tested, but two things should be fixed first. CI skips
building and testing a change that touches only `docs/USER_GUIDE.md`, though the guide is now a build input
that can fail the build (C1). And one test has the product name typed into it (C2). Neither blocks QA, which
can run in parallel with the fixes.

## Findings

| # | Severity | Where | Finding | Failure | Rule |
| --- | --- | --- | --- | --- | --- |
| C1 | Should fix | `.github/actions/detect-code-changes/action.yml:27` (not in the diff; the diff makes it wrong) | The CI filter treats every `docs/` and `*.md` file as documentation. Since this branch, `docs/USER_GUIDE.md` is an input to `Scripts/build-app.sh`, which fails on a link to a missing topic, a marker left open, a duplicate title or a ragged table (R7). `InAppHelpTests` also checks it (for example, `importerTopics` fails when a new chapter is left outside a `library-only` region). | A PR that changes only the guide, say by adding `[see](#exports)` (a typo for `#export`), gives `git diff --name-only` = `docs/USER_GUIDE.md`. The `grep -qvE '^(docs/\|\.claude/)\|\.md$…'` selects nothing, so `code=false` and both jobs report success without building. The PR merges green, and the next `Scripts/build-app.sh` on `develop` fails with `error: help-book: USER_GUIDE.md:<line>: link to #exports …`, in someone else's PR. | PRD R7 (the build stops a broken book) and the PRD's Staleness scenario; `docs/WORKFLOW.md` "Docs and process changes" |
| C2 | Should fix | `Tests/PhotoCoreTests/InAppHelpTests.swift:257` | `importerTopics` hardcodes the brand: `contents.contains("Gus Importer Help") && !contents.contains("<h1>Gus Help</h1>")`. The suite already has `Self.name(for:)`, which reads `Branding.xcconfig`, and `nameComesFromTheBuildValues` uses it. `BrandingTests` scans only `Sources/`, so it does not catch this. It is the only test in `Tests/` with a brand literal. | A rename by `RENAMING.md` (change `Branding.xcconfig` and `AppBranding.swift`) makes `importerTopics` fail although the books are right. | `CLAUDE.md` Naming rules: `AppBranding.swift` is the only Swift file that may contain brand values |
| C3 | Nit | `Sources/PhotoUI/HelpMenuProbe.swift:7-8` | The type's doc comment says the probe reports "whether … the system accepts it (`registerBooks`, …)". The code never calls `registerBooks`. It checks the folder, the book's `Info.plist` identifier and the access page instead, and `bookState()`'s own comment (lines 28-29) says why. | Someone reading it expects a `registerBooks` result in the `helpmenu` output and won't find one. | — |
| C4 | Nit | `Sources/HelpBook/HelpBook.swift:41-57`, `Guide.swift:118-125` | A topic's slug is not checked against the book's own file names. A `### Index` topic makes `index.html` twice, and the writer writes the topic over the contents page. A heading with no letters or digits makes `.html`. | A future `### Index` topic: the access page becomes that topic, there is no contents page, and `contentsListsEveryTopic`'s count (`topics + 2`) still passes. No such heading exists today. Suggest rejecting the slugs `index` and the empty slug in `GuideParser.parse` with a `HelpBookError`. | R3, R7 |
| C5 | Nit | `Tests/PhotoCoreTests/InAppHelpTests.swift:345-346` | `developerSentencesAreMarked` checks "the eight sentences … stay in the guide" with `marked.count >= 8`. The `## Scripting` and `## Development options` chapters alone hold more than eight `photocli` lines inside `not-in-book`, so the count holds even if all eight topic sentences were deleted. The other half (`unmarked.isEmpty`), which is what AC8 needs, is sound. | Deleting the eight RI-2 sentences from the guide leaves the test green. Count only lines that are outside those two chapters, or name the eight. | RI-2 |

## The two risks the main session asked about

**`hiutil` in `swift test` and on CI: the tests should fail, not skip.**

- `/usr/bin/hiutil` is part of the base system (on the sealed system volume; version 2.0 (68) here on 27.2).
- CI's `bundles` job runs `Scripts/build-app.sh all`, which needs `hiutil` anyway (R7). If `hiutil` can't index
  on the macOS 26 runner, that job is red whatever the tests do. A skip in `swift test` would hide only what
  the bundles job reports anyway.
- Only three tests run it (`HelpBookTests.writtenBook`, `.indexFailure`, `InAppHelpTests.indexedBook`). The
  converter tests are pure, so a `hiutil` failure on CI would show as two or three named failures with its
  message, not as a broken suite.

One risk is specific to CI. `HelpBookTests.indexHolds` reads the index's undocumented internal format: it
LZFSE-decompresses the file and looks for the phrase as UTF-8 or UTF-16LE bytes. If macOS 26's `hiutil` writes
the file differently, `writtenBook` and `indexedBook` fail at those `indexHolds` lines while the index itself is
fine, and the `hiutil -F -v` listing checks still pass. If CI fails only there, the fix is to drop the
phrase checks and keep the listing checks, not to skip the tests. The test is no evidence about Help Viewer
either way: that is M3.

**`NSHelpManager.registerBooks(in:)`.** The engineer is right not to use it as a check. A call that answers
yes for a missing folder proves nothing. AppKit registers the book `CFBundleHelpBookName` names when
`showHelp(_:)` runs, so the app needs no call of its own. The probe's own checks are what code can verify:
the declared folder exists, its `Info.plist` has the same identifier, and its access page exists. Whether Help
Viewer opens the book from an ad-hoc signed bundle in `build/` stays the owner's M1. Only the stale comment is
left (C3).

## Questions

- **For the designer (terms check at review), not blocking:** RI-2 says the eight developer sentences are
  "tagged". Five of them were clauses, so tagging them meant splitting each into a sentence of its own
  ("`photocli` can't publish either.", "`photocli render` is always SDR too.", …). That changes the words
  around the fact. RI-1's split of the import paragraph did the same ("You can turn that off in
  **Settings**." for "unless that is turned off in Settings"). My word-count comparison of the guide at f7b7e5a
  and HEAD (headings, markers and link targets ignored) finds no other content changes. The removed words are
  the old run-in labels and "below" or "above" in the cross-references that became links. The added words come
  from the About the importer topic, the new opening, these splits and T4. Please confirm the splits fall
  within the structural edits RI-1 and RI-2 allow.
- **Complexity (for the main session and the owner):** the diff touches a risk area on `docs/WORKFLOW.md`'s
  list: a subprocess (`/usr/bin/hiutil`), though it runs only at build time and in tests, never in the app.
  By the list's letter that is `hard`. The issue's field says Routine, and the engineer raised the same
  point. The owner decides.

## Checked and fine

- **Dependencies.** No package was added. `HelpBook` and `HelpBookCompiler` are local targets with no
  dependencies, and only `PhotoCoreTests` links `HelpBook`. The app targets do not, so the converter does not
  ship. The Markdown reader is our own (InlineParser, GuideParser, GuideMarkers).
- **Subprocess.** `HelpIndexer` runs `/usr/bin/hiutil` from a fixed absolute path, with arguments as an array
  and no shell. Its only inputs are the two folder paths, both absolute: the script passes
  `$APP/Contents/Resources`, and `URL(fileURLWithPath:)` makes them absolute. The pipe is read before
  `waitUntilExit` (no deadlock on a full pipe). A non-zero exit and a missing or empty index both throw, with
  the tool's output. A missing tool throws before launch. Nothing runs at app launch, and the app does not link
  the target.
- **Parser and paths.** The guide is our own file, not an outside one. File names come only from slugs, which
  hold only letters, digits, `-` and `_`, so no path leaves `en.lproj`. The writer deletes only
  `<resources>/Help.help` (a fixed name). Every `[text](address)` whose address is not `#anchor` throws, so no
  link leaves the book (R4, R6). All text is HTML-escaped, the product name included. Line numbers survive the
  marker cuts. Unclosed, stray and unknown markers, and comments that are not markers, are handled (and
  tested). The guide uses only the subset the parser reads: no fenced code, numbered or nested lists, `_`
  emphasis, backslash escapes outside code, or `|` inside a code span in a table. My search flagged three
  rows, but the matches ran across cells, and those rows are in Development options, which is not in either
  book.
- **R7 and AC9 in the script.** `set -eu` is on. `help-book` exits 1 with
  `error: help-book: USER_GUIDE.md:1288: link to #exporting-nothing: there is no such topic in the library book …`
  (run by hand), and `all` stops at the first failing app. The book is written before `codesign`, so it is
  sealed. A failed build leaves a half-assembled `build/<name>.app`, the same as any earlier step's failure
  before this branch.
- **Brand values.** The book's title, `CFBundleName`, `HPDBookTitle` and the identifier come from
  `PRODUCT_DISPLAY_NAME` and `PRODUCT_BUNDLE_IDENTIFIER` (or `IMPORTER_` ones) through the script's arguments.
  `CFBundleHelpBookName` in both `Info.plist` templates is `$(PRODUCT_BUNDLE_IDENTIFIER).help`, which matches
  `--identifier`. `BrandingTests` passes. The guide names no product (`guideDoesNotNameTheProduct`).
- **Menu wiring.** One `CommandGroup(replacing: .help)` in PhotoUI's `HelpCommands`, shared by both apps.
  `AboutCommands` gave up `.help` and keeps `.appInfo`. No focused value and no model reaches `Commands`. There
  are no key equivalents. `showHelp` runs in a button action, on the main actor. The item is dimmed when either
  plist key is missing (`HelpBookDeclaration`, tested). Using the design's §2.2 fallback is justified in
  `status.md` (the system item had ⌘? and was enabled with no book).
- **Strings.** `%@ Help` is in the String Catalog with a comment. `LocalizationTests` passes. The book's
  generated chrome is English, per design §9.
- **Swift 6 concurrency.** `HelpMenuProbe` is `@MainActor` (debug only, small file reads). `HelpBook` values
  are `Sendable`. The tool and tests are synchronous. Nothing new runs on the app's main actor beyond reading
  `Bundle.main.infoDictionary`.
- **Generated files.** `.gitignore`'s `/build/` covers the bundles. Tests write under unique temporary
  folders and remove them. `git ls-files` has no `.help/` or index file (`generatedFilesAreNotTracked`).
- **Tests against the ACs.** Every testable AC has a test that fails without the change: AC1 (both tests),
  AC2, AC5 (contents, metadata, index), AC6, AC7, AC8, AC9 (unit tests, and by hand on the tool), AC10, AC11's
  book half, and AC12. AC3, AC4 and AC11's menu are `helpmenu` checks for QA, and opening Help Viewer is the
  owner's M1 and M8. **Determinism:** structural argument plus a run count. The tests share only an immutable
  static string, each `hiutil` call has its own UUID folder, and there is no timing or ordering dependence.
  The two suites passed 30 of 30 runs, which rules out a flake of about 1 in 10 at roughly 95%.
- **Guide edits.** They stay within RI-1, RI-2, RI-3 and design §5 (word comparison above; one question on
  the splits). Every `photocli` or `` `swift run` `` line is inside a `not-in-book` region.

## Follow-up

Second pass, 2026-12-04, on 7a6318f..2248ced (a07289e, 3612439, b78628e through 2248ced). Build and tests:
`swift build --build-tests` clean; `swift test` 1868 tests in 246 suites passed (118.2 s; the two new tests are
`reservedSlugs` and `tableWrapperAndWrapping`).

| # | Result | Commit | Notes |
| --- | --- | --- | --- |
| C1 | Fixed | b78628e, 3612439 | The second condition, `! printf '%s\n' "$files" \| grep -qx 'docs/USER_GUIDE\.md'`, keeps `code=false` only when every file is documentation and none of them is exactly `docs/USER_GUIDE.md`. I ran the condition under GitHub's `bash --noprofile --norc -eo pipefail`: guide alone gives true, a `docs/features/…` file alone false, `README.md` plus the guide true, `Sources/a.swift` true, `docs/USER_GUIDE.md.bak` and `docs/archive/USER_GUIDE.md` false (`-x` matches the whole line, `\.` the dot). `--no-renames` lists both ends of a move of the guide. Both jobs in `build.yml` read this one output, so nothing else filters paths. The guide is the only Markdown file the build reads (`build-app.sh:154`). `RemoteBoundaryTests` and `DetectionMaskSourceTests` also read it, so this closes a test gap that predates the branch too. The `docs/WORKFLOW.md` wording is accurate: CI now builds and tests a guide change, and it sits where a reader of "touches only `docs/` … without building" sees it. The rest of the file stays consistent: the engineer owns the guide and changes it with the behavior; a merge conflict in the guide that is resolved by hand gets no second code pass, but the full run before Ship and CI both build the book now. One small flaw in the new line is C6. |
| C2 | Fixed | 347b771 | Both names come from `Self.name(for:)` (`Branding.xcconfig`). No brand literal is left in `Tests/` (the two `Gus` hits are a comment in `BrandingTests` and an issue reference). |
| C3 | Fixed | bd65623 | The comment now names what `bookState()` checks: the folder, its identifier and its access page. |
| C4 | Fixed | d4693ef | `Topic.slug` lowercases first, so `Index` and `INDEX` reach the `== "index"` check. That check runs before the duplicate check, over every topic. The only other file the book writes beside the pages is `help.css`, and a slug cannot contain `.`, so no other name can collide. `reservedSlugs` covers both errors, checks that `Indexes` still builds, and checks that the message names the line. The engineer saw it fail on the unfixed parser (`status.md`); I did not re-run that. |
| C5 | Fixed | 347b771 | `## Development options` (line 1864) comes before `## Scripting` (1897), so the cut leaves both development chapters out. Before 1864, exactly eight lines hold `photocli` or `` `swift run` `` (626, 847, 1041, 1197, 1296, 1619, 1820, 1844), so deleting any one makes `inTopics.count >= 8` fail. The `#expect(development < lines.endIndex)` guard stops a renamed chapter from turning the cut off without anyone noticing. The new check that no page of either book holds `photocli` or `swift run` tests AC8 against the output itself. |
| F1, F2 | Code correct (the designer confirms the design in `review.md`) | f47e54d, d4693ef | `aria-label` goes through `Renderer.escape`, which escapes `"`, so a title cannot break the attribute (`Fish &amp; Chips` is tested). Contents-page tables are labeled with the book title. One wrapper per table. The stylesheet does not touch `outline`. |
| C6 (new) | Nit, open | b78628e | See below. |

**C6 (Nit, new), `.github/actions/detect-code-changes/action.yml:30`.** The new line pipes into `grep -q`, which
stops reading at its first match. GitHub runs `shell: bash` with `-o pipefail`, so if `printf` is still
writing, it dies of SIGPIPE (status 141). The pipeline then fails, `!` turns that into true, and the job sets
`code=false`, which is the opposite of what the line is for. That needs more than one pipe buffer (64 KiB) of file
names with the guide among them. Reproduced in the scratchpad: the guide followed by 8,000
`docs/features/…/status.md` names (415 KB) gives `code=false` 5 runs of 5; 2,000 short names (49 KB) give
`code=true`. A documentation-only PR that large is unlikely, hence Nit. The fix needs no pipe:
`! grep -qx 'docs/USER_GUIDE\.md' <<<"$files"`. The line above it, which predates this branch and is not
changed by it, has the same flaw where it matters more: with 2,000 `Sources/…` names (89 KB), it gives
`code=false` and CI builds nothing. A change that renames or reformats some 1,500 files is plausible. That
should be its own issue, not this branch's (proposed in the report). The here-string fixes both lines.

**Design question closed.** The designer's ruling §14.4 (a07289e) allows the clause splits and limits them to
punctuation, capitals and sentence ends, with no word changes. That matches my word comparison.

**Determinism.** The new tests are pure: they build books from strings in memory, run no `hiutil`, share
only the static guide string and have no timing dependence. That is the structural argument. I did not
repeat them beyond the one full run.

**Verdict after the second pass.** Ready for QA. C1 to C5 are fixed. C6 is a Nit that can be fixed on this
branch with one line, or left as it is.

### Third pass

Third pass, 2026-12-04, on d7b688a..309e38d (8f4ffcf, 309e38d). Only `.github/actions/detect-code-changes/action.yml`
and `status.md` changed, so I did not rebuild or rerun `swift test`; the second pass's run stands for the Swift code.
The owner ruled on 2026-12-04 that both detection lines are fixed on this branch, so the separate issue for the
older line is not filed.

| # | Result | Commit | Notes |
| --- | --- | --- | --- |
| C6 | Fixed | 8f4ffcf | Both lines now read `grep … <<<"$files"`; no pipe is left in the condition, so `pipefail` has nothing to turn into a failure. The input is the same as before: `$(…)` strips trailing newlines and the here-string adds one, as `printf '%s\n'` did. Patterns, `-v`, `-x` and the order of the two tests are unchanged. The new comment says why there is no pipe. |

**Why the bash version does not matter.** The engineer ran only macOS bash 3.2; the `macos-26` runner's `bash`
is newer (5.x). Structural argument: bash expands a here-string and writes all of it (to a temporary file in
3.2 and 5.0; from 5.1, to a pipe when it fits the pipe's buffer and a temporary file otherwise) while setting up
the command's redirections, before `grep` is started. `grep` cannot exit while that write is in progress, and
a write that fits the buffer never blocks, so no SIGPIPE can occur in any version; the remaining data in a pipe
is simply discarded when `grep` exits. I also ran the new `run:` block under `bash --noprofile --norc -eo
pipefail` (3.2 here, stub `git`), 30 runs per list: the guide then 8,000 `docs/features/…` names 30 of 30
`true`; 2,000 `Sources/…` names 30 of 30 `true`; `docs/…`, `.claude/…` and `.gitignore` only 30 of 30 `false`;
one `docs/features/…` file 30 of 30 `false`; `workflow_dispatch` `true`. With the structural argument, the
count is a sanity check, not the evidence. The engineer's 10-of-10 failures of the old script show the fix is
needed (the failure is deterministic once the list exceeds the pipe buffer).

**Verdict after the third pass.** C1 to C6 are fixed; no findings are open. Ready for QA (running now).

### Fourth pass

Fourth pass, 2026-12-04, on 864db4c..59f0932 (8b7df0c code and tests, 59f0932 status), for the owner's sign-off
finding O1 (the contents page showed "Help ▸ ‹app name› Help"). `swift build` clean; `swift test --filter
"HelpBookTests|InAppHelpTests|BrandingTests|LocalizationTests"`: 60 tests in 4 suites passed, the four new tests
among them (run separately as well: 6 tests passed). The engineer's full run (1872 tests) and the Xcode 26.3
build are in `status.md`; I did not repeat them.

| # | Result | Commit | Notes |
| --- | --- | --- | --- |
| O1 | Fixed | 8b7df0c | `Renderer.filled(_:)` replaces exactly `‹app name›` with the build's `--name`, then `escape` runs, so the name is escaped once (`&`, `<`, `>`, `"`); `‹` and `›` are not ASCII and pass through `escape` unchanged, so the guard sees the token as written. It is filled in text and code spans (so inside `strong`, `em`, links, list items, table cells and `####` subheadings, which all render through the same inline path) and in the description before `firstSentence` cuts it, so the cut is measured on what is shown. Paragraph lines are joined with a space before parsing, so a token wrapped at its space is still found. Topic and chapter titles, the page `<title>`, the footer's Previous/Next labels and the table `aria-label` are not filled; a token there stays in the page and the guard throws. |
| C7 | New, Nit | `Sources/HelpBook/HelpBook.swift:39` | The `build` doc's **Throws** list does not name the new error (the token left in a page), and nothing a guide author reads (the guide's author note points to `Guide.swift`'s comments) says the token exists or where it may go. Failure: none at run time; an author who puts `‹app name›` in a `###` title learns the rule only from the build error, which is clear. Optional. |

**AC7 and branding.** `nameComesFromTheBuildValues` is unchanged and passes: the token is only in the lead paragraph,
which renders on `index.html` alone, so the name is still on the contents page only and a different name changes
that page only. `guideDoesNotNameTheProduct` passes (`docs/USER_GUIDE.md` is unchanged); `BrandingTests` passes and
the diff adds no brand value (the name comes from `Branding.xcconfig` through the existing `--name`). The engineer's
note is right that a later token in a topic's text would fail AC7's test on purpose; that is a spec question if it
ever happens, not a finding now.

**The guard on a valid guide.** It throws only when a page's HTML still contains `‹app name›`. After the fill that
can happen only for a token in a place that is not filled (the titles above), or if `--name` itself contained the
token; neither is a valid guide. The real guide builds for both audiences (`InAppHelpTests` passes for both), and
the other placeholders (`‹name›`, `‹n›`, `‹bundle id›`, `‹server name›`, …) do not match the token, so they never
trigger it.

**Tests prove the fix.** Structural argument for "fails without the fix": without the fill, the lead renders
`<strong>Help ▸ ‹app name› Help</strong>`, so `openingNamesTheHelpItem` (both books) and `appNameIsFilled` (both
audiences, with a name holding `<`, `&` and `"`) fail on their `contains` checks, and the guard would then throw for
the real guide, failing every test that builds it (the engineer's 17). `openingNamesTheHelpItem` also checks each
book names only its own item (the importer's name contains the library's, so it compares whole menu items, which
is correct) and that the library book keeps the other placeholders; `otherPlaceholdersStay` and
`tokenInHeadingFails` cover the two remaining claims. `everyLineIsInTheBook` now substitutes the name into the
guide fragment before comparing, the minimal change that keeps it checking the line rather than skipping it.
**Determinism:** structural; the tests build books from strings in memory, with no shared mutable state, timing,
subprocess or file access beyond reading the guide and `Branding.xcconfig`.

**Verdict after the fourth pass.** O1 is fixed and AC7 holds. C7 is an optional Nit; no Blocker or Should fix is
open. Ready to go back to qa-tester and to the owner for O1.
