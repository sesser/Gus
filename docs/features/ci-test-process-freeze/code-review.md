# CI test process freeze: code review

Owner: code-reviewer. Date: 2026-12-20. Step 4 of `docs/WORKFLOW.md`.
Reviewed: `bug/ci-test-process-freeze`, `dbed5a2f..4a558d2b` (one commit). Build and tests: no Swift changed; `Scripts/test-ci-test-watchdog.sh` 5 runs of 5, 42 of 42 checks each (44 s a run); a watchdog-wrapped `swift test --filter BrandingTests` exited 0 with stdout identical to the log (`cmp`).

## Verdict

Not ready for the pull request. The mechanism works as described (sampling, ending children first, 124, pass-through of output and status, the retry rule), but the one outcome the brief calls the worst, failing a healthy run, is closer than `status.md` says: a healthy run on develop had a 219 s silence, so 300 s is 1.4 times the longest seen, not 2.2 (C1), and a run that starts printing again while it is being sampled is still ended (C2). Both are small fixes.

## Findings

| # | Severity | Where | Finding | Failure | Rule |
|---|----------|-------|---------|---------|------|
| C1 | Must fix | `Scripts/ci-test-watchdog.sh:57` (and the reasoning at :28-37, `.github/workflows/build.yml:78-80`, `status.md:48`) | The 300 s quiet time rests on two runs (longest silences 137 s and 120 s). Across 13 Test-step logs on develop since 2026-12-10, one healthy run had a **219.1 s** silence: run 49402871940 (2026-12-14, passed, no retry), 675.1 s to 894.2 s into the step, ending in `✔ Test "A decode cancelled after its unpack throws CancellationError…" passed after 416.771 seconds`. The other runs' longest silences were 113 to 150 s. | 300 s is 1.37 times the worst observed, not "more than twice the longest". A runner about 40% slower than that run, or one more slow test at the tail, fails a healthy run with 124. Suggested: at least 2 times 219 s, for example 480 s. In the frozen run that still fires at about 1039 s and is done by about 1100 s, well inside the step's 1800 s; what it costs is coverage of a hang in the signal-11 retry (see Questions). Correct the three places that say 137 s is the longest. | Brief: a false alarm fails a healthy run |
| C2 | Must fix | `Scripts/ci-test-watchdog.sh:185-194` (`on_hang`) | After the first round the watchdog never looks at the log again: it ends the command if the command is still running after round 2, whether or not output resumed during the 40 s of sampling. | Shown by running: `--quiet 3 --poll 1 --sample-seconds 1 --sample-gap 6 --grace 2 -- sh -c 'echo start; sleep 6; for i in 1 … 12; do echo "resumed $i"; sleep 1; done; echo done'` printed `resumed 1` to `resumed 7`, then `::error::The test run went quiet…`, then exit **124**; the command would have exited 0. On CI, a healthy run silent for 300 to 340 s is ended even though it went on printing. This contradicts the script's own comment ("never fails a run that keeps printing", :39) and `status.md`. Fix: read the log size after round 2 (and before `end_processes`); if it grew, keep the samples, print a `::warning::` and go on watching (or stop watching), and add a check for it. | Brief: a false alarm fails a healthy run |
| C3 | Should fix | `Scripts/test-ci-test-watchdog.sh` | Claims with no check: (a) a command that ends by itself during the sampling keeps its own status (script comment :41-42, `status.md`); (b) output resuming during sampling (C2); (c) the watchdog returns promptly once the command ends; (d) a quiet run (124) without a signal-11 line is not retried by the Test step. | (c) shown by a mutation: with the `kill -TERM $(descendants $watcher)` line (:228) removed, every check that finished passed, and each healthy Test-step case then waited the default 300 s for the watcher before returning; the suite would pass after about 20 minutes, so a watchdog that holds every CI run 300 s past the end of `swift test` goes unnoticed. (a) I checked by hand (`sh -c 'echo a; sleep 5; exit 7'` with `--quiet 2 --sample-seconds 4` exits 7, no `::error::`), but nothing keeps it true. Add: a pass case that must end within a few seconds with a large `--quiet`; (a), (b) and (d) as cases. | `CLAUDE.md`: always write tests |
| C4 | Nit | `Scripts/ci-test-watchdog.sh:201` | When `tee` cannot open the log, `stat` fails, `size` is 0 on every poll, and a run that keeps printing to stdout is ended after `--quiet` seconds. | `--log /nonexistent/dir/x.log` with a long, chatty command. Not reachable from the workflow (`$RUNNER_TEMP`). Treat a missing log as "can't watch" and stop the watcher. | |
| C5 | Nit | `Scripts/ci-test-watchdog.sh:86-87` | `for n in $quiet …` drops an empty value (zsh elides empty unquoted words), so `--quiet ''` passes validation, and `quiet` then counts as 0. | Ran: `--quiet '' --poll 1 …` fired after 1 s of silence and exited 124. Quote the words (`"$quiet"`). | |
| C6 | Nit | `Scripts/ci-test-watchdog.sh:50` | `${0:t}` inside a function is the function's name in zsh. | Ran: `--bogus` prints `usage: usage [--log FILE] …`. Capture the script name at the top (`${ZSH_ARGZERO:t}` or `me=${0:t}` outside the function). | |
| C7 | Nit | `Scripts/ci-test-watchdog.sh:183`, `:193`, `:231` | When the samples folder can't be made, samples go into `$work`, which `rm -rf "$work"` removes at the end, yet the `::error::` line says they are in that folder. | The message names a folder that no longer exists. Say the samples were lost, or keep `$work` when the watchdog fired. | |
| C8 | Nit | `Scripts/ci-test-watchdog.sh:24-26` | The comment says the copy's status wins "when the command succeeded and the copy failed"; it wins whenever the copy fails (the last non-zero, as bash's pipefail). | Ran: `--log /nonexistent/dir/x.log -- sh -c 'echo hi; exit 5'` exits 1. The behaviour matches the old `swift test 2>&1 \| tee` step; only the wording is off. | |

## Questions

- For the owner (through the main session), with C1: a longer quiet time costs coverage of a hang in the signal-11 retry. With 480 s, a hang in a retry that follows a full first run (about 1055 s) is caught only if it goes quiet in roughly the retry's first 200 s; with 300 s it was about 385 s. A false alarm on the first run costs a red run on develop and a re-run; a missed hang in the retry costs only the stacks (the step's 30-minute limit ends it as before). The reviewer's view is that the first matters more.
- Already open in `status.md`: whether a quiet run (124) should be retried. Today it is not, unless its log also has a signal-11 line (see Checked and fine).

## Checked and fine

How each was verified: **R** by running, **D** by reading.

- **Exit status through the pipe (R, D).** `command 2>&1 | tee log`, then `pipeline_status $pipestatus` (last non-zero, zsh's `$pipestatus` read on the next line). Ran: passing 0, failing 3 (the suite), a command killed by SIGSEGV gives 139 (same as `bash -o pipefail` on the old pipeline), `tee` failing gives 1 (same as bash). Mutation `pipeline_status ${pipestatus[-1]}` (tee's status only): 5 checks fail.
- **Output (R).** Real tool: `Scripts/ci-test-watchdog.sh --log … -- swift test --filter BrandingTests` exited 0 in 4 s (already built), `cmp` stdout against the log: identical; no samples folder; no watchdog process left. The script writes nothing of its own on a healthy run (the pass case compares stdout and stderr exactly, except trailing newlines, which `$(cat …)` strips).
- **Sampler missing, samples folder unmakeable, work folder unmakeable (D, plus the suite's checks R).** Missing sampler: process lists kept, 124. Unmakeable samples folder: healthy run 0, hang 124 (C7 is only the message). `mktemp` failure runs the command unwatched with the same pipeline.
- **Command exits during sampling (R).** Exits with its own status (7), no `::error::`, partial samples left in the folder (harmless; uploaded by `always()`).
- **Rounds are really timed (R).** With `--sample-seconds 5 --sample-gap 1`: `ps-tree-1` at :51, its sample written at :56, `ps-tree-2` at :57, its sample at :03, so `wait $jobs` waits.
- **Workflow (R, D).** `ruby -ryaml` parses it; steps in order Test, Upload hang samples, Upload golden failures, Collect crash reports, Upload crash reports; the only removed lines are the two `swift test` invocations. The suite's four Test-step cases (pass, failure without retry, signal-11 retry, failed retry) pass under `bash --noprofile --norc -eo pipefail`. Ran a copy of the step with short times and a stub that prints `unexpected signal code 11` and then hangs: first run 124, the signal-11 line triggers the retry, the retry passes, step exit 0, samples in `first-run/`. That is sensible: the `::error::` annotation and the uploaded samples stay on a green run. A 124 without a signal-11 line goes to `exit "$status"` (D; untested, C3d). The watchdog's own `TERM`/`KILL` of the helper makes swift-test report signal 15 or 9, never 11, so it cannot trigger the retry by itself (D). Upload step: `always()` (also runs when the Test step is skipped on a docs-only change; the folder is then absent and `if-no-files-found: ignore` keeps it quiet), path `${{ runner.temp }}/test-hang-samples` matches the step's `$RUNNER_TEMP/test-hang-samples/{first-run,retry}`. Fixed artifact name, as the existing uploads.
- **zsh on the runner and file modes (D).** `/bin/zsh` is part of macOS's sealed system volume, so it is on every macos-26 image; both scripts are `100755` in git (`git ls-files -s`). No `#!/bin/zsh` script ran on CI before this (`build-app.sh` is `sh`), so the first CI run is the first real use.
- **Process tree (R, D).** `descendants` reads one `ps -A -o pid= -o ppid=` snapshot (the `while read` runs in the current shell in zsh, so the associative array is filled) and walks parent links from the command's PID, so it finds children in other process groups (the helper's own PGID) without matching names. Only PIDs in that tree are signalled; the watchdog's own shell, the watcher and the `sample` processes are not in it. PID reuse: PIDs are only signalled within about 20 s of being listed and macOS allocates PIDs upward, so reuse in that window needs a wrap; not a concern. In the suite's hang case the child is ended first and the command prints its last line.
- **Watchdog terminated (R).** SIGTERM to the watchdog's shell alone: the shell dies, the watcher exits on its next poll (no watchdog process after 6 s), the command and `tee` keep running and the work folder is left behind, the same as SIGTERM to the old step's `bash` with `swift test | tee`. A runner VM is discarded after the job. SIGINT to the group (Ctrl-C) reaches the command as before; the watcher, a background job of a non-interactive shell, ignores SIGINT and exits within one poll (D).
- **Poll loop (D).** `/usr/bin/stat -f %z` by absolute path (a GNU `stat` earlier in `PATH` can't change it); `SECONDS` is inherited by the watcher subshell; `$$` in the subshell is the main shell's PID, so `kill -0 $main` is right; no `set -e` in the script, so a failing `ps` or `kill` can't end it early.
- **Silences in the logs (R).** Recomputed from `gh run view --log`: run 50332201131 136.8 s (512.8 to 649.6 s) and 131.1 s; run 50404969047 attempt 1 119.7 s (439.0 to 558.7 s), then 1254.8 s to the timeout; its attempt 2 (passed) 92.7 s. Ten more develop runs: 113.4 to 149.6 s, and 219.1 s in run 49402871940 (C1).
- **Privacy (R).** `ps-tree` prints `args` of the command's own tree only (`swift-test`, `swiftpm-testing-helper --test-bundle-path …`, and test children with fixture paths); no environment (`ps` shows it only with `-E`/`e`). `ps-all` prints `comm` only (executable paths, no arguments). A `sample` file's header lists process name, path, parent, times and OS version, then stacks and binary image paths; no arguments or environment. The Test step has no secrets in its environment. The repository is public, so these artifacts are public; nothing in them is sensitive.
- **Status file (D).** States diagnostics only, root cause unknown, nothing claims the freeze is fixed; the open items (sampling on the runner, cancel behaviour, retry of 124) are labelled as not checked. The estimates are labelled. The determinism argument holds (margins of seconds against 1 s polls, no shared state); my 5 runs plus the engineer's 10 bound a flake rate at about 1 in 5. The only wrong claim is the 137 s maximum (C1) and "never fails a run that keeps printing" (C2).

## Not filed

- `Scripts/test-ci-test-watchdog.sh` runs nowhere automatically (not in `Scripts/hooks/pre-push`, not in CI), like `Scripts/test-pre-push.sh`. It matters a little: the script runs for real only on CI pushes to develop, and an edit to the Test step without running it is caught only there. Worth a line in the README's script list at the product manager's next pass, not an issue.
- Race: if the command exits between the watcher's `kill -0 $top` (:191) and `: > "$work/fired"` (:192), the run keeps its own status but an `::error::` line may already be printed. A window of microseconds, and the status is still right.
- If a later toolchain started a new test helper after the watchdog listed the tree (for example a second pass after the first helper was ended), that helper is not in the `KILL` list. This repository has no XCTest tests (the XCTest pass runs 0 tests in the logs), so the Swift Testing pass is the last one today.
- `SWIFT_BACKTRACE` being off for the test process: agree with the engineer's note for #77.

## Follow-up

(After the engineer's fixes.)

## Second pass (2026-12-20)

Reviewed: `bug/ci-test-process-freeze`, `4a558d2b..439e4f9a` (the fix commit; `670632a2` is the first review). A fresh reviewer, so the whole script was read again, not only the hunks. Build and tests: no Swift changed; `Scripts/test-ci-test-watchdog.sh` 3 runs of 3, 66 of 66 checks each (100 s, 99 s, 100 s); a watchdog-wrapped `swift test --filter BrandingTests` with default settings exited 0, stdout byte-identical to the log, no process left.

How each was verified: **R** by running, **D** by reading.

### Verdict

Ready for the pull request once C9 is in. That fix is one more check in the test script and needs no change to the watchdog. The watchdog's behaviour holds up under every attack below: I found no input that makes it end or fail a run that is still printing, or change a healthy run's output or status. But the step that makes that true after a resume (re-arming the silence clock) has no check, and a regression there would fail healthy runs on `develop` without the suite noticing.

### Findings

| # | Severity | Where | Finding | Failure | Rule |
|---|----------|-------|---------|---------|------|
| C9 | Should fix | `Scripts/test-ci-test-watchdog.sh:95-104` (covering `Scripts/ci-test-watchdog.sh:266-267`) | No check pins that, after a resume, the silence is timed again from the resume. The "again" case ends in a second silence much longer than `--quiet`, so a watchdog that fires again right after a resume still passes it. | Mutation (R): with `since=$SECONDS` (:267) removed, the suite passes 66 of 66. Run directly (R), `--quiet 12 --poll 1 --sample-seconds 1 --sample-gap 1 --grace 2 -- sh -c 'echo started; sleep 15; echo resumed; sleep 11; echo done'`: the real script exits **0** in 26 s with one `::warning::`. The mutant warns, fires again at the first poll after the resume ("no output for 16 s", though the run had printed about 2 s earlier), and exits **124**, killing the command's `sleep 11`. On CI that regression would end a healthy run that printed during the sampling and was then quiet for one 5 s poll. That is the outcome the brief calls the worst. Fix: add a case where a run prints during the sampling and then stays quiet for less than `--quiet` but longer than the sampling, then exits by itself. Expect its own status, one warning and no `::error::` (the command above works; choose margins so the real script's next firing is several seconds after `done`). | Brief: a false alarm fails a healthy run; `CLAUDE.md`: always write tests |
| C10 | Nit | `docs/features/ci-test-process-freeze/status.md:60` | "It is ended only if its silence starts by about 1260 s into the step (samples complete by about 1280 s; …)". As written, this says the samples are complete at 1280 s. A silence that starts at 1260 s fires at about 1740 s and has its samples at about 1780 s. What the parenthesis presumably means is that a silence starting by about 1280 s still gets its samples (1280 + 520 = 1800). | It misleads a reader working out what a late retry hang leaves behind. Reword, for example "(a silence that starts by about 1280 s still leaves complete samples; …)". | |

### First-pass findings

| # | Result | How checked |
|---|--------|-------------|
| C1 | Fixed | R: 219.1 s recomputed from run 49402871940's attempt-1 log (`gh api …/attempts/1/logs`): 675.1 to 894.2 s into a 1000.0 s Test step, the run passed (2161 tests, 739.9 s). 180.0 s in run 47972261157 (619.1 to 799.1 s, step 918 s). D: 480 s is the default in the script (:60, reasoning :30-32), the workflow comment (`build.yml:78-80`) and `status.md` (:19, :55). The arithmetic for the frozen run holds: last output at 558.7 s, firing at 1039 to 1044 s (480 s plus up to one poll), samples by about 1085 s, ended by about 1105 s, 695 s inside the 1800 s limit. The signal-11 retry figures (1800 − 540 = 1260; 1260 − 1107 = 153, − 1055 = 205, − 920 = 340; 480 − 300 = 180) hold too. I measured run 48376429068's step at 1109.9 s (to the last line before the next step), against 1107 s in `status.md`; the difference is only where the step's end is taken. One wording slip: C10. |
| C2 | Fixed | D: the log's size is read again after round 2 (:228-237) and compared with the size at firing, so output at any time during the sampling counts. R: the suite's "resumes" case, and the C9 command against the real script. |
| C3 | Fixed | R: (a) "ends" (status 7, no `::error::`), (b) "resumes" and "again", (c) "a finished run returns at once with a long quiet time" (bounded by `alarm 20`), (d) the Test step with a 124 and no signal-11 line: one call, exit 124. |
| C4 | Fixed | D: `: > "$log"` plus `-f` (:113) or it runs unwatched; a log that becomes unreadable stops the watch (:252-255) and leaves the run alone in `on_hang` (:228-231). R: suite cases (`/nonexistent` folder: 1, `/dev/null`: 0). |
| C5 | Fixed | D: the values are quoted (:89-90). R: the empty-value checks pass. |
| C6 | Fixed | D: `me=${0:t}` at the top level (:50). R: the usage check. |
| C7 | Fixed | D: with `kept=0`, `take_round` only sleeps and the `::error::` line says no samples were kept (:242). R: suite check. |
| C8 | Fixed | D: :26-28. |

### Checked and fine

- **The resume window (D).** The window between re-reading the size (:228) and the first `TERM` (:244 → `end_processes` → one `ps -A` → `kill`) is a `stat`, a file touch, a `print` and one process listing: tens of milliseconds, after at least 480 + 40 s of silence. Output that lands in it is lost to the decision, and the run is ended anyway. That is acceptable. Narrowing it further (re-reading after `descendants`) would not change the odds in any way that matters.
- **Alternating quiet and output (R).** `--quiet 2 --sample-gap 3` around six 7 s silences, each followed by a line: exit 0, five `::warning::` lines naming rounds 1 and 2, 3 and 4, … 9 and 10. Round 11 was cut off when the command ended, and the main shell stopped the watcher. Nothing was overwritten: 1.7 MB for 11 rounds of two small processes. **No cap is needed.** On CI each episode needs 480 s of silence, so a 30-minute step fits at most 3 per run (6 rounds). At the first pass's sizes (a few hundred KB per round for `swift-test`, the helper and `ps-all`), that is a few MB at most.
- **The command exiting at each point of `on_hang` (D, R).**
  - During either round or the gap, the pipeline ends, `fired` does not exist yet, and the main shell `TERM`s the watcher and its `sample` and `sleep` children, then exits with the command's status ("ends" case, R).
  - Between :227 and :238, the window of microseconds already in Not filed: 124 for a command that ended by itself.
  - After :238, it was ended on purpose.
  - Mutation (R): with the check at :227 removed, the suite still passes 66 of 66. That is expected: the main shell kills the watcher as soon as the pipeline ends, so :227 matters only while the command is gone but `tee` is still open (see Not filed).
- **The log truncated, replaced or very large (D, R).**
  - Any size change counts as output (`!=`, not `>`), so a truncation never makes a run look quiet.
  - A large log is not a problem: 300 MB through the watchdog took 1 s and the stdout copy is identical to the log (`cmp`).
  - Replacement is under Not filed.
- **The Test step against `origin/develop`'s (R).** I extracted both steps (develop's from `dbed5a2f`) and ran each under `bash --noprofile --norc -eo pipefail` with a stand-in `swift` that writes to stdout and stderr:

  | Case | Old: exit, `swift` calls | New: exit, `swift` calls |
  |------|--------------------------|--------------------------|
  | pass | 0, 1 | 0, 1 |
  | failure | 1, 1 | 1, 1 |
  | failure with 139 | 139, 1 | 139, 1 |
  | signal 11, then the retry passes | 0, 2 | 0, 2 |
  | signal 11, then the retry fails (1) | 1, 2 | 1, 2 |
  | signal 11, then the retry fails (139) | 139, 2 | 139, 2 |

  Without a retry, stdout and stderr are byte-identical. With a retry, the only difference is that the retry's stderr now arrives on stdout (merged by the watchdog's `2>&1 | tee`, as the first run always was). The runner shows both streams in the same step log. `ruby -ryaml` parses the workflow; Upload hang samples is `if: always()`, between Test and Upload golden failures. Both scripts are `100755`.
- **Pass-through on the real tool (R).** `Scripts/ci-test-watchdog.sh --log … --samples … -- swift test --filter BrandingTests` (defaults, already built): exit 0 in 4 s, 7 tests passed, stdout (1501 bytes) identical to the log, stderr empty. No samples folder, no `::warning::`/`::error::` or watchdog line, no watchdog or helper process left afterwards.
- **The suite and determinism (R, D).** 3 of 3 runs, 66 of 66 checks, 99 to 100 s. Mutations of my own:
  - The silence clock not re-armed after a resume: survives (C9).
  - The check at :227 removed: survives, as explained above.
  - `first=1` in `on_hang`: caught by "with the second silence in rounds 3 and 4".
  - Re-derived for "resumes": firing at the second poll after the first (about 3 s), then at least 1 + 4 + 1 s of rounds, so the re-read is at 9 s or later against output at 7 s, a margin of at least 2 s.
  - With the engineer's 11 runs, 14 clean runs rule out a flake rate above about 1 in 5 at 95%. Below that, the structural argument (margins of seconds against 1 s polls, no shared state) carries the claim.
- **`status.md` (D).** It says diagnostics only, cause unknown and nothing fixed. It states what only CI can show (`sample` on the runner, a real freeze). Estimates are labelled "about". The numbers I checked match, except the wording in C10. The workflow comment matches the script.

### Questions

None new. The owner decisions already open in `status.md` (retrying a 124, and the 480 s trade-off against a late retry hang) stand.

### Not filed

- A log replaced under the watchdog (renamed over) keeps a constant size while `tee` writes to the old file, so a printing run could be ended. This can't happen on CI: the log is the watchdog's own, in `$RUNNER_TEMP`.
- `on_hang`'s check at :227 matters only when the command has exited but something it left keeps `tee` open. The old step would hang in that case too. It has no check, but it changes nothing on CI today.
- After a resume, the next "no output for N s" is timed from the end of the sampling, not from the last output. That is conservative (it waits longer); only the reported number understates.
- `sample` interrupts its targets while it runs, so a slow but healthy run that is sampled loses some speed for those 40 s. It happens only after 480 s of silence, and no test's limit is that close.
- If the watcher exits early (the log unreadable, the command gone), the main shell later `TERM`s its PID. That PID could only belong to something else after a PID wrap.

### Report notes

- This diff touches a risk area in `docs/WORKFLOW.md`: a subprocess (`sample`, `ps`, `kill`), and files written outside the library (`$RUNNER_TEMP`, published as an artifact). `/security-review` should run on the branch, as for the first pass.

## Third pass (2026-12-20)

Reviewed: `bug/ci-test-process-freeze`, `3af1e838..7f7079a3` only (the C9 and C10 fixes). A fresh reviewer. Build and tests: no Swift changed, so I did not run `swift build` or `swift test` (a full `swift test` was running in the worktree). `Scripts/test-ci-test-watchdog.sh` passed 3 runs of 3, 69 of 69 checks each, in 134 s, 136 s and 136 s. The first run was under load (load average 12 to 25 on 14 cores, alongside the mutant suite and the other `swift test`). Afterwards no watchdog or test process was left.

How each was verified: **R** by running, **D** by reading.

### Verdict

Ready for the pull request. C9 and C10 are fixed. The new case catches the regression it targets, and its real-script margins hold under load. The three findings below are Nits in comments, a check's name and stale lines. Fix them or drop them.

### Findings

| # | Severity | Where | Finding | Failure | Rule |
|---|----------|-------|---------|---------|------|
| C11 | Nit | `Scripts/test-ci-test-watchdog.sh:106-112`; `docs/features/ci-test-process-freeze/status.md:96` | The case's timing comment and the Determinism paragraph are about 1 s off at each step after the first silence is found. The re-read is at 23 to 24 s, not 24 to 25 s, because rounds of 1 s plus a 4 s pause come to 17 to 18 + 6. The real script's next firing is therefore at 39 s or later, not 40 s. A wrongly timed watchdog ends the run at about 30 to 31 s, not 33 s. | Timed run (R): silence found at 17.41 s, `resumed` at 20.16 s, `::warning::` (the re-read) at 23.79 s, `done` at 36.17 s. The mutant fired again at 24.81 s and ended the run at 31.11 s. The real margins are still at least 2 s on every side: print after detection 2 to 3 s, re-read after print at least 3 s, mutant end 5 s before `done`, real next firing at least 3 s after `done` (and it could end nothing before another 6 s of sampling). So the case is sound, and only the numbers written down are wrong. | `docs/WORKFLOW.md` Determinism claims (the written argument should match the code) |
| C12 | Nit | `Scripts/test-ci-test-watchdog.sh:117` | "and runs to its end" (`tail -1 rearm.log` is `done`) passes even when the watchdog ends the run. `end_processes` TERMs the child `sleep 16`, and `sh` then goes on to `echo done`. | Mutant suite (R): this check reports `ok` while status is 124. The timed mutant run shows `Terminated: 15 sleep 16` and then `done` at 31.13 s. The case still discriminates through the status and `::error::` checks, so nothing is untested. The check just doesn't test what its name says. Either drop it, or make it mean "not ended", for example by checking that `rearm.out` has no `Terminated` line. | |
| C13 | Nit | `docs/features/ci-test-process-freeze/status.md:5`; `Scripts/test-ci-test-watchdog.sh:7` | Two lines are stale. The state line still says "Next: code review's second pass", which is now the third and is done. The script header still says "Takes about a minute and a half", but a run now takes 135 s. | Misleads the next reader about the stage and the run time. | |

### Second-pass findings

| # | Result | How checked |
|---|--------|-------------|
| C9 | Fixed | R: I removed `since=$SECONDS` (`ci-test-watchdog.sh:267`) in a scratch copy of `Scripts/` and `build.yml`. The suite then failed 2 checks: "a run quiet again … keeps its status" (`'124'`, want `'0'`) and "with one ::warning:: line and no ::error::" (`'1 1'`, want `'1 0'`). The other 67 passed, while the unmodified suite passed 69 of 69 in parallel. D: the mutant fires at the first poll after the re-read, about 1 s later, because `since` still dates from before the first silence. It ends the run after 1 + 4 + 1 s of rounds, about 5 s before `done`. That holds while `sample` takes under about 2.5 s a round; it took about 1.2 s here, under load. The real script re-arms at the re-read (23 s or later), so it cannot fire before 39 s. Even a firing at 30 s would only sample until `done` at 36 s, and the command then keeps its status 0. The one tighter margin is shared with the earlier "resumes" case: the first silence must be found before the print at 20 s. It is found at the first poll at or after 17 whole seconds (`SECONDS` is an integer from the script's start), 17.4 s here, so about 2 s of slack. |
| C10 | Fixed | D: a silence from 1260 s fires at 1740 s (+ up to a 5 s poll) and has samples by about 1740 + 5 + 10 + 20 + 10 + a few seconds of `sample` writing, about 1785 to 1790 s. The run is then ended within 20 s (`--grace` 15 + 5), at about 1800 s: 1260 + 540, as in the first-pass budget. One from 1280 s gives 1280 + 520 = 1800 for complete samples. Step limit `timeout-minutes: 30` (`build.yml:84`). |

### Checked and fine

- `Scripts/ci-test-watchdog.sh` and `.github/workflows/build.yml` are unchanged in `7f7079a3` (R: `git diff --quiet 3af1e838..7f7079a3 -- …`).
- `status.md` still says diagnostics only, root cause unknown, and no fix (:9, :14, :15). Nothing in the commit claims otherwise.
- The status.md runs table (69 checks, about 135 s; mutation fails 2 checks) matches what I saw.
- Determinism: my 3 runs and the engineer's 11 make 14 clean runs of the 69-check suite. That rules out a flake rate above about 1 in 5 at 95%. The structural argument above (the C9 row) covers the rest.

### Not filed

- The mutation check relies on `sample` finishing a 1 s round in under about 2.5 s; on a much slower machine the mutant would survive (the real script would still pass). A "no `ps-tree-3.txt`" check would catch the mutant with about 10 s of slack, but would cut the real script's margin to about 3 s. The current trade-off is reasonable.

### Report notes

- Same risk area as before (subprocesses, files written to `$RUNNER_TEMP` and uploaded). This commit changes only a test case and docs, so it needs no new `/security-review` beyond the branch-level one already asked for.
