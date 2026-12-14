# Design review: library lock fails open (#392)

Reviewer: apple-ui-designer. Scope: the one UI this bug fix adds, the launch
alert in `Sources/PhotoApp/AppLauncher.swift` and its four strings in
`Sources/PhotoUI/Resources/Localizable.xcstrings`. Reviewed against the Bug
section of `status.md`, the HIG (Alerts; checked live, 2026-12-14) and the
owner's ruling (alert and quit; no Retry, no read-only mode). Not reviewed:
the lock logic, the catalog checks and `photocli` (code-reviewer, qa-tester).

## Verdict

The alert's structure is right: one modal alert, the existing title, one
"Quit" button, default style. The four messages are accurate but three of
them lean on words a photographer won't know ("process", "lock") or leave out
what they most want to know. DQ1 is ruled below with replacement text for all
four. This is wording only; no behavior, no new strings beyond the four, and
the format arguments keep their order.

## DQ1 ruling: wording

Principles applied: HIG Alerts, "be direct, use a neutral, approachable tone",
"include informative text only if it adds value ... as short as possible,
complete sentences, sentence-style capitalization". Plain language, with the
detail someone needs to act kept (the process ID, the folder, the system's
reason).

Two facts the wording rests on, both from the code: only the app and `photocli`
ever take the library lock (the importer takes none; `photobench` none), so a
holder is always "another copy of the app" or "a command-line tool"; and a
`photocli` write holds the lock for moments, so "or wait for it to finish" is
real advice, not filler.

| Case | Ruling | Text (‹app› = product name via `%@`, never literal) |
|---|---|---|
| In use, ID known | Replace | "Another copy of ‹app› or a command-line tool is using this library (process ID ‹pid›). Quit it or wait for it to finish, then open ‹app› again." |
| In use, ID unknown | Replace | "Another copy of ‹app› or a command-line tool is using this library. Quit it or wait for it to finish, then open ‹app› again." |
| Can't lock | Replace | "‹app› can't open the library in ‹folder› because it can't mark the library as in use (‹reason›). Check that you can change files in that folder, then open ‹app› again." |
| Newer catalog | Replace | "This library was updated by a newer version of ‹app›, so this version can't open it. Update ‹app›, then open it again. Your library wasn't changed." |

Why each change:

- **In use.** "Process" is Activity Monitor vocabulary, not a photographer's.
  Leading with who is using the library ("another copy of ‹app›") is the
  thing they recognise; the process ID stays, in parentheses, for the person
  who needs to find it (Activity Monitor's PID column), and the unknown-ID
  variant is the same sentence without it, so the two read alike. "Wait for
  it to finish" covers the command-line case, where "quit" is the wrong verb.
  The old "such as ... or" hedge is dropped because those are the only two
  possible holders.
- **Can't lock.** "Lock" is jargon and the sentence never says what is wrong
  from the person's side. "Can't mark the library as in use" says what the app
  tried (it is the lock's purpose) without the word. The folder, the system's
  reason and the remedy are kept. The reason ("Permission denied", "Read-only
  file system") is system text and stays as the system words it; it is not
  something to hand-translate. Format arguments stay in the order name,
  folder, reason, name.
- **Newer catalog.** "Open it with that version" assumes the person has the
  other version and knows which. The usual cause is an older copy (a backup,
  a second Mac) meeting a library a newer one updated, and the fix is to
  update. The added closing sentence matches the existing launch alert's
  reassurance ("Your library wasn't opened.") and is true (status.md A5: the
  catalog's migrations are unchanged), which matters most in the one case
  where a photographer fears for their library.

Edits needed in the engineer's change when these are adopted: the String
Catalog keys are the English strings, so replace the four keys and update
`AppLauncher.message(for:locations:)` to match (`LocalizationTests` fails on a
literal without an entry); and the `docs/USER_GUIDE.md` Data locations
paragraph (around line 2301) says "(with the other process's ID)" and "open
that library with the newer version", so bring it into line ("another copy or
a command-line tool", "update the app"). Keep the guide's terms and the
alert's the same.

## Title, button, style

| Case | Title "Can't Open the Library" | Button "Quit" | Style |
|---|---|---|---|
| In use | Right. A sentence fragment in title case with no period, as the HIG asks; says what happened, and the message gives the why. | Right: a verb that names the result, and it is the result (the app quits). Not "OK" (that is for informational alerts) and not "Cancel" (nothing is cancelled). | Default (informational-warning, app icon). |
| Can't lock | Right. | Right. | Default. |
| Newer catalog | Right. | Right. | Default. |

- **Alert style.** Leave `NSAlert.alertStyle` at its default. Do not set
  `.critical` and do not add a caution symbol: the HIG limits the caution
  symbol to actions that risk unexpected data loss, and here the app refuses
  precisely so nothing is lost. The app icon macOS puts in the alert is right.
- **An alert at launch.** The HIG says to avoid alerts at startup and prefer a
  non-intrusive label, but its example is a degraded state the app can still
  work in. Here there is no state to show: no window exists, the owner has
  ruled out read-only, and the app cannot proceed. A modal alert that names
  the reason and the way out is the right choice; this is a conscious
  exception, not a violation. A window with an error view would be heavier
  and no clearer.
- **One button, no Help button.** Correct. A Help button (the HIG allows one
  on macOS) would only repeat what the message already says.
- **Folder in the can't-lock message.** `catalogDirectory.path` is a full
  path. Judgment, not a rule: abbreviate the home folder
  (`abbreviatingWithTildeInPath`) so it is shorter and reads as a place the
  person knows. Optional.

## Findings

| # | Severity | Finding | Fix |
|---|---|---|---|
| F1 | Should fix | In-use and can't-lock messages use "process" and "lock" without saying what they mean to the person. | Adopt the DQ1 text above. |
| F2 | Should fix | Newer-catalog message tells the person to "open it with that version", which they may not have, and doesn't say their library is untouched. | Adopt the DQ1 text above. |
| F3 | Minor | `message(for:)` maps every `.incompatibleCatalog` to "newer version". `LibraryOpening` only produces `.newer` at launch (the app migrates older catalogs), so it is correct today; if `.older` ever reached it the text would be false. | Match `.incompatibleCatalog(.newer)` explicitly, or note in a comment that `.older` cannot occur at launch. Engineer's call. |
| F4 | Minor | `docs/USER_GUIDE.md` Data locations (about line 2301) must use the same terms as the final alert text. | Update with the string change. |

No pass/fail table of design requirements: the bug has no `design.md`. The
Bug section's one UI requirement, "alert and quit, naming the holder's
process ID" (Expected, defect 1), passes: the ID is shown when known.

## What's working

- The refusal happens before any window exists, so there is no half-built
  UI to dismiss, and nothing opens behind the alert.
- Reuse of the existing title and "Quit" keys keeps the launch alerts
  consistent with the launch guard's.
- Scripted launches skip the alert and use standard error and the exit
  status, so scripts still end.
- The product name arrives through `%@` from `AppBranding.displayName`; the
  strings carry no brand literal.
- Single button, no Retry, no read-only mode, as ruled.

## Manual checks (for a person at the bundled app)

- **M1.** With another copy open on the same `--library-root`, start a second
  copy without `--debug-script`: the alert reads as the "In use, ID known"
  text above, with the first copy's process ID; Quit (and Return) ends the
  second copy, and the first is unaffected.
- **M2.** The "ID unknown" variant can't be reached by hand (it appears only
  when the lock file's recorded ID can't be read). Check it by a unit test of
  `AppLauncher.message(for:locations:)` if the engineer adds one; no person
  check needed.
- **M3.** Make the library folder read-only (`chmod 555 <root>/Library`)
  with no lock file, launch: the can't-lock text, with the folder and
  "Permission denied" filled in, fits in the alert without being cut off.
  Restore the permissions afterwards.
- **M4.** Add a `v999` row to a scratch catalog's `grdb_migrations` and
  launch: the newer-catalog text shows and the table is unchanged afterwards.
- **M5.** Each alert's text wraps on a few lines and the title stays on one
  (the HIG asks for no more than two title lines).

## Follow-up (commit 7a3e2cb)

Checked `Sources/PhotoApp/AppLauncher.swift`, the String Catalog and
`docs/USER_GUIDE.md` against the rulings above.

| Item | Result |
|---|---|
| DQ1, in use, ID known | Pass. Text and catalog key match exactly; arguments name, ID (`%lld`), name. |
| DQ1, in use, ID unknown | Pass. Exact text; key and `%1$@`/`%2$@` positions correct. |
| DQ1, can't lock | Pass. Exact text, arguments name, folder, reason, name. The reason now comes from `localizedFailureReason` (the short "Permission denied" form) with `strerror` as fallback: better than the long `localizedDescription` I had assumed, and it fits the parenthesis. |
| DQ1, newer catalog | Pass. Exact text, including "Your library wasn't changed." |
| F1, F2 | Pass (the four strings above). The old keys are gone; the comments name the arguments. |
| F3 | Pass. `.incompatibleCatalog(.newer)` is matched explicitly; the other case asserts in debug and falls back to the error's description in release, with a comment saying why it can't happen at launch. |
| F4 | Pass. The Data locations paragraph (USER_GUIDE.md, line 2301) uses "another copy of the app or a command-line tool", the process ID, "mark the library as in use" and "update the app", the same terms as the alerts. |
| Optional tilde folder | Done (`abbreviatingWithTildeInPath`). |
| Title, button, style | Unchanged and still right. |

**M2.** Not adding a unit test is acceptable. It can't be reached by hand
(the ID is unknown only when the lock file's recorded ID can't be read), so
as a person check it would be impossible, and the risk is small: the string
is the known-ID text minus one clause, its catalog key is present
(`LocalizationTests`), and I read its arguments (name, name) against the
call. Treat M2 as closed by this review, not as a manual check. M1, M3, M4
and M5 stand.

Follow-up verdict: DQ1, F1 to F4 all applied as ruled; no open design items.

## Not filed

- Whether the older-catalog case needs its own alert is moot at launch (the
  app migrates); only `photocli` read commands refuse it, with a
  `CommandError`, outside this review.
