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

(Second pass: each finding Fixed, Not fixed (and why) or Withdrawn, with the commit.)
