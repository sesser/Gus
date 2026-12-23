---
paths:
  - "Sources/PhotoApp/**"
  - "Sources/PhotoUI/**"
  - "Sources/PhotoImporter/**"
  - "Scripts/**"
  - "Sources/PhotoCore/Launch/**"
  - "Sources/PhotoCore/Commands/**"
  - "Sources/PhotoBench/**"
  - "docs/features/*/qa.md"
---

# Scripted UI checks

The script is in development bundles, which is what `Scripts/build-app.sh`
makes. A release bundle (`RELEASE_BUNDLE=1`, what the release workflow
builds) has no commands or fakes and refuses `--debug-script` with status 64.
A new file that exists for the script is wrapped whole in `#if DEBUG_SCRIPT`,
as `DebugScript.swift` is (`ReleaseBundleBoundaryTests` fails on an unguarded
`Debug*`, `*DebugCommands` or `*Probe` file).

To check UI changes without screen recording permission, run the bundle's
executable with `--library-root <folder> --debug-script "await grid; snapshot /tmp/a.png; quit"`
(see `Sources/PhotoApp/Model/DebugScript.swift` for every command: keywords,
albums, sidecars, the import window, folder drops…). In the current design
`snapshot` leaves the glass panes (sidebar, inspector, toolbar items) blank:
it renders the window's layers, which cannot draw them. The content area
comes out right; check the panes with `buttons`, `hit` and `print`.
`accessibility <role>` lists what the grid and loupe tell VoiceOver and runs
their actions; SwiftUI builds its accessibility tree only for an attached
assistive app, so SwiftUI elements (the import tiles) are not found this way.
The script turns off `groupsByEvent` and opens an undo group only around
commands that change photos (`changing` in `DebugScript`): a new command that
changes photos without one makes `registerUndo` raise an Objective-C
exception, which unwinds through Swift and crashes later. A command whose
change is saved after an await (a measuring paste) must wait inside its undo
group (`waitForBatchMeasuring`). App
launch options must always take a value: AppKit treats a stray argument as a
document and then does not open the main window. A process started from a shell is not the active app, so it has
no key window: scripted keys go straight to the window, and local event
monitors (the video loupe's) never see them. To test those, launch with
`open -W -n --stdout <log> build/*.app --args --library-root <folder> …`,
which activates the app. Every launch passes `--library-root`: without it
the app opens the real library, whatever its bundle identifier (that only
separates preferences). macOS may refuse to activate it while you use
another app (`print responder` then shows `key nil`); bring the running
process forward by its ID (`pgrep -n -x <executable>`, then System Events:
`set frontmost of (first process whose unix id is <pid>) to true`). Never
run `open` on the bundle again for this: if the scripted copy has already
quit, that starts a new one on the real library. Menu state needs a key window:
`menuitems <text>` prints items as AppKit sees them (after the update an
opening menu gets), `menupress <title>` runs one. `menukey` turns grouping
undo by event on while its posted keys are handled.
A FAT32 disk image (`hdiutil create -fs "MS-DOS FAT32" …`, then `hdiutil
attach`) stands in for a camera card. `docs/PROFILING.md` has the benchmark
commands.

## Waiting and checking

Prefer conditions to `wait <seconds>` (which still works): `await <condition>
[<argument>] [<seconds>]` waits until it holds, 30 s by default, and
`expect <query> [<argument>] <value>` compares. A failed `expect` (exit 1), an
`await` that times out (exit 2) and an unknown command or one whose words
don't fit (exit 64) end the run at once, with a `debug-script: FAILED …` line
on standard error; passing checks print `debug-script: ok …`. Conditions:
`grid` (loaded, the grid lists every item), `keyboard` (the grid or loupe has
the keyboard, so `key` reaches it), `writes` (the window's write chain has
nothing queued or running and no reload of the list is under way, the one
after a failed save included; that is culling, edits, undo and the other
changes the window saves, not sidecar sync, imports or exports, which have
conditions or files of their own),
`loupe` (it shows a picture of the focused photo), `render` (the editor has
loaded and asked for its first frame, and nothing is rendering, measuring
or waiting to; a live frame is of the values on screen), `import`, `export`,
`publish` (none running), `file <path>`. Queries: `items`, `library`,
`projects`, `selection`, `focus`, `mode`, `undo`, `redo` (`-` for none),
`rating|flag|label <photo>` (index or name, one word), `adjust <name>` (the
names `adjust` takes), `preview` (the focused photo has a preview of its
current edit), `file <path>` (yes/no), `files <folder>` (count). Arguments
are one word, so a `file` or `files` path can't contain spaces. `print
<query> [<argument>]` shows the value `expect` reads (`debug-script: <query>
= <value>`), except `print items`, `print selection`, `print projects` and
`print undo`, which keep their older lines (the first items with their
ratings; the selection and focus; the projects and the sidebar's rows;
Undo's and Redo's names) for the scripts that read them. `print` never ends
the run: a query it can't read (an unknown adjustment, a photo not in the
list, no folder) prints `debug-script: print <query> …: <reason>` and the
script goes on. The importer has `await import|file`, `expect file|files`
and `print file|files`. The commands are in
`DebugCheckCommands` (library app) and `DebugScriptChecks` (PhotoUI); the
rules are `DebugScriptCheck` in PhotoCore. Commands may span lines after a
`;`. A typical check: `await grid; await keyboard; focus IMG_00002; key 3;
expect rating IMG_00002 3; undo; expect rating IMG_00002 0; await writes;
quit`. `failwrites all|<n>|off` makes the catalog's writes (all, or the
next n) fail as on a full disk, to check what a failed save does (issue
#399). After a
change, await what it starts (`await writes` before a relaunch reads the
catalog, `await render` after `adjust`) rather than sleeping.

`Scripts/test-app.sh` is the scripted suite (the pre-push hook runs it after
the tests): it builds the bundle (or takes `--bundle PATH`), copies it with
the identifier `<release id>.apptest`, gives each scenario a six-photo
library of its own on master files of its own (`photobench`), and runs each
scenario's launches, checking their exit status; `--keep` keeps the logs,
and names after the options run only those scenarios, in that order. The
`checks` scenario makes sure a failed `expect`, a timed-out `await` and an
unknown command still fail (1, 2, 64). To add a scenario, write a
`scenario_<name>` function that calls `fresh <name> || return` and `launch
<log> <library> <status> "<script>"` (or `start` and `finish` for a launch
that must stay up), and add the name to `scenarios` and `described`; end
every script with `quit`, and check with `await` and `expect`, never a
sleep. Without a window server session (an SSH login;
`launchctl managername` is not `Aqua`) it skips with status 0.
