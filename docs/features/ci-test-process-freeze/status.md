Issue: #421 · Complexity: Hard

# CI test process freeze: status

**State: Done** (2026-12-20, after code review C1 to C10). Next: code review's second pass, then QA.

## Bug

This branch adds **diagnostics only**: a watchdog that leaves thread stacks behind when the CI test run freezes. It does not find or fix the freeze. Once a run has stacks, the cause is a separate piece of work.

- **Steps to reproduce.** Not reproducible on demand. It happened on `develop` after PR 420, GitHub run 50404969047 (attempt 1, `dbed5a2f`, macos-26 runner, Xcode 26.3, about 3 cores).
- **Expected.** `swift test` in the Test step of `.github/workflows/build.yml` runs to the end (about 710 s of tests in run 50332201131) and passes or fails with the failures named.
- **Actual.** Tests started at 23:00:38 and ran at the usual pace. The last output came at 23:05:40, 559 s into the step. Then nothing was printed for 1255 s, until the step's `timeout-minutes: 30` ended it at 23:26:35. No test failed, no time limit printed (the Stop test's 420 s budget and the suites' ten-minute limits came due during the silence), and the log has no stacks.
- **Root cause.** Unknown. Candidates named in the issue: PR 420's changes, the open export hang of #376, or the runner's virtual GPU (#77 is its signal-11 crash, a different failure). The stacks this branch collects are the evidence needed to tell.
- **The test that fails without the fix.** Not applicable: there is no fix. Without the watchdog a frozen run leaves no stacks; `Scripts/test-ci-test-watchdog.sh` shows that with it, a run that goes quiet is sampled, ended and reported.

## What was built

- `Scripts/ci-test-watchdog.sh` (zsh, like the other scripts; the workflow runs it as an executable from its `bash` step). It runs the command given (`swift test` on CI) as `command 2>&1 | tee LOG`, so the output and the exit status are what they were. A background loop reads the log's size every `--poll` seconds (default 5). When the log has not grown for `--quiet` seconds (default 480) it:
  1. writes `ps-tree-N.txt` (the command and every process under it, with state, CPU time and arguments) and `ps-all-N.txt` (every process on the machine, names only, no arguments since the artifact is public),
  2. samples every process in the tree with `/usr/bin/sample PID 10 -mayDie`, all at once (`sample-N-<pid>-<name>.txt`),
  3. waits `--sample-gap` seconds (default 20), then takes round N+1 the same way, so the two rounds can be compared (a stack that moved is slow, one that didn't is stuck),
  4. reads the log's size again. If the command ended by itself meanwhile, its status stands. If the log grew, the run is not ended: one line, `::warning::The test run went quiet for N s, then printed again during the sampling, so it goes on. Samples from the quiet time (rounds a and b) are in DIR.`, and the watch starts again (a later silence takes the next round numbers, so nothing is overwritten). If it did not grow, one line, `::error::The test run went quiet (no output for N s), so the watchdog ended it. Thread samples … are in DIR.`, then it ends the processes: first everything under the command (`swiftpm-testing-helper`), then, if the command has not exited within `--grace` seconds (default 15), the command, then `SIGKILL` for anything left after 5 s more,
  5. exits 124 when it ended the run.

  Options: `--log`, `--samples` (default `$RUNNER_TEMP/test-hang-samples`), `--quiet`, `--sample-seconds`, `--sample-gap`, `--grace`, `--poll`, `--sampler` (default `/usr/bin/sample`; the tests pass a missing one). A bad, empty or missing value, or an unknown option, exits 64 before anything runs.

  When it has no log it can watch it runs the command unwatched, with the same pipeline: its work folder can't be made, or the log can't be written as a plain file (a missing folder, `/dev/null`); it stops watching if the log can't be read any more. When the samples folder can't be made the `::error::` line says no samples were kept.
- `.github/workflows/build.yml`, Test step: both runs (the first and the signal-11 retry) go through the watchdog, with samples in `$RUNNER_TEMP/test-hang-samples/first-run` and `…/retry`. The retry's output also goes to its own log, `swift-test-retry.log` (it had none). The retry rule and the step's exit status are unchanged: a 124 is retried only when its log also has a signal-11 line. A new step, **Upload hang samples** (`actions/upload-artifact@v4`, artifact `test-hang-samples-macos-26`, `if: always()`, `if-no-files-found: ignore`), comes right after the Test step. It uses `always()` rather than `failure()` because samples are also kept when a run printed again during the sampling and passed, and when a quiet first run that had also crashed with signal 11 is retried and the retry passes.
- `Scripts/test-ci-test-watchdog.sh` (zsh, in the pattern of `Scripts/test-pre-push.sh`: `ok`/`FAIL` lines, `all passed`, non-zero on any failure; 69 checks, about 135 s).

## Findings that shaped the design

- **Which processes.** With both the default toolchain (Xcode, Swift 6.4.4) and Xcode 26.3 (Swift 6.2.4), `swift test` execs `swift-test`, which runs the tests in a child, `…/usr/libexec/swift/pm/swiftpm-testing-helper --test-bundle-path …` (the XCTest pass and then the Swift Testing pass). The watchdog does not match names: it takes every process under the command's PID at the moment it fires, so it also finds whatever else is there then (an exit-test child, a different helper on a later toolchain).
- **Ending `swift-test` orphans the helper.** `kill` on `swift-test` left `swiftpm-testing-helper` running, reparented to PID 1. So the watchdog lists the whole tree before ending anything and signals every member.
- **`swift-test` holds back the end of the output.** It reads the helper's stdout and stderr through pipes of its own (`lsof`: fds 14 and 16) and relays them through a buffer. With a test that printed and then blocked, through a pipe as on CI, it held back all of 4.4 KB (40 lines), 7.6 KB of 40 KB (400 lines) and about 10 KB of 400 KB (4000 lines), whether or not the test called `fflush`. Ending only the helper made `swift-test` write out everything it held, print its summary and exit by itself. So on CI the last output before a freeze is up to about 10 KB older than what the tests had really printed, and the watchdog ends the helper first so the log gets those lines back.
- **Line-buffering.** Only a terminal makes that relay line-buffered. Under a pseudo-terminal (`script -q /dev/null swift test`) the output arrived at once, but it changed: CRLF line ends, `^D` written by `script` at the start, and `swift-test` sees a terminal (its progress output differs). That changes what `swift test` does, so the watchdog does not do it; the bursts are allowed for in the quiet time instead.
- **`SWIFT_BACKTRACE` is off for the test process.** The CI log shows "swift runtime: backtrace-on-crash is not supported for privileged executables." just before "◇ Test run started.", and the same appears locally for the probe package's test run: the Swift runtime turns its crash backtracer off for these processes, so the step's `SWIFT_BACKTRACE` setting probably never printed a backtrace for a test crash. The retry still works, because `swift-test` prints "unexpected signal code 11" either way. Not changed here (out of scope); see Not filed.
- **`sample` needs no privileges** for a process of the same user here: SIP on, Developer mode on (`DevToolsSecurity -status`), user in `admin` and `_developer`, helper ad-hoc signed without hardened runtime (`get-task-allow` in the default Xcode, linker-signed in 26.3). It also sampled SIP-protected `/bin/sleep` and `/bin/sh`. GitHub's macOS image build runs `sudo /usr/sbin/DevToolsSecurity --enable` (`images/macos/scripts/build/configure-machine.sh` in actions/runner-images), and the runner user is an admin, so it should work there too; only a CI run can show it.

## How the quiet time was chosen

Gaps between consecutive timestamped lines of the Test step, in every attempt's log of every Build and test run on `develop` from 2026-12-05 to 2026-12-18 (50 attempts downloaded with `gh api …/attempts/N/logs`; 28 have a Test step, one of them cancelled during the build; none of the 28 retried). A silence counts as healthy when output followed it; the frozen attempt's last 1254.8 s are the hang.

| Run | Longest healthy silence | Into the step | Note |
|-----|-------------------------|---------------|------|
| 49402871940 | **219.1 s** | 675.1 to 894.2 s | passed (2161 tests in 740 s), step 999 s; ended in `✔ Test "A decode cancelled after its unpack throws Canc…"` |
| 47972261157 | 180.0 s | 619.1 to 799.1 s | step 917 s |
| 48658286058 | 152.6 s | 584.2 to 736.8 s | |
| 49838008319, 48472887805, 48617282475 | 149.6, 148.9, 146.0 s | | |
| 50332201131 | 136.8 s | 512.8 to 649.6 s | step 1055 s |
| 50404969047 attempt 1 (froze) | 119.7 s | 439.0 to 558.6 s | then the freeze, 1254.8 s from 558.7 s |
| the other 20 | 92.7 to 142.6 s | | |

The first pass rested on two runs and chose 300 s as "more than twice 137 s"; code review found the 219 s silence (C1), so 300 s was only 1.37 times the worst. The quiet time is now **480 s**, 2.19 times 219.1 s and 2.7 times the next longest (180 s). The relay buffer above makes these silences longer than the tests' own pauses.

What 480 s costs, against the step's 1800 s limit. The watchdog's work after a silence starts takes about 480 s, plus up to one poll (5 s), plus the two rounds (10 + 20 + 10 s, and a few seconds for `sample` to write each file), plus up to 20 s to end the processes: about 540 s in all, 520 s until the samples are written.

- **The frozen run** (last output 558.7 s into the step): the watchdog would fire at about 1040 s, have the samples by about 1085 s and end the run by about 1105 s, 695 s inside the limit.
- **A hang in the signal-11 retry.** It is ended by the watchdog only if its silence starts by about 1260 s into the step (it then fires at about 1740 s and has its samples by about 1785 s). A silence that starts by about 1280 s still leaves complete samples (1280 + 520 = 1800), though the step's limit ends the run; one that starts later leaves only the samples finished before the limit, and they are uploaded. After a first run as long as the slowest step seen (1107 s, run 48376429068) that is the retry's first 150 s; after one of 1055 s (run 50332201131), its first 205 s; after a median one (about 920 s), its first 340 s. The retry needs no build, so its tests start about 20 s in. With 300 s each would have been about 180 s longer. A hang late in a retry is ended by the step's limit as before, without stacks. The reviewer's view, which I share: a false alarm that fails a healthy run on `develop` costs more than missing the stacks of a hang in a retry.

## Runs

All on this Mac (macOS 27.3, 14 cores), 2026-12-20. Every run was bounded with `perl -e 'alarm N; exec @ARGV'`.

### Third pass (C9, the test script only)

| What | Command | Result |
|------|---------|--------|
| Script tests | `Scripts/test-ci-test-watchdog.sh` | 69 checks, all passed, 135 to 136 s a run; 10 runs out of 10, plus 1 before them; no stray processes afterwards |
| Mutation | `since=$SECONDS` after a resume removed (`ci-test-watchdog.sh:267`) | 2 checks fail (status `124`, warning/error lines `1 1`), 67 pass; the real script 69 of 69 in the same parallel run |

### Second pass (after code review)

| What | Command | Result |
|------|---------|--------|
| Script tests | `Scripts/test-ci-test-watchdog.sh` | 66 checks, all passed, 98 to 99 s a run; 10 runs out of 10, plus 1 before them; no stray processes afterwards |
| Mutations | the checks run against broken copies | each makes checks fail: `pipeline_status ${pipestatus[-1]}` (tee's status only) 8; the watcher-kill line removed 1 ("a finished run returns at once": `142 0`, the bounded run killed at 20 s; that copy's suite also hit its own 500 s bound after 51 checks, every healthy case waiting for the watcher); the log-size check after the rounds removed (`if false`) 7; the option values unquoted again 1 ("an empty quiet time is refused") |
| Healthy run under the watchdog | `Scripts/ci-test-watchdog.sh --log … --samples … -- swift test` (defaults: quiet 480 s) | exit 0 in 139 s; 2157 tests in 272 suites passed (1 known issue), then 85 tests in 14 suites passed; no samples folder, no `::error::` or `::warning::` line; stdout byte-identical to the log (`cmp`); no watchdog process left |
| Deliberate hang | scratch copy (`git archive HEAD` plus the working-tree scripts) with a never-committed `WatchdogProbeTests.blocksForeverOnPurpose()` that blocks on a semaphore; `swift test --filter "WatchdogProbeTests\|BrandingTests"` under the watchdog with `--quiet 60`, other settings default | exit 124 after 107 s; `ps-tree-1/2`, `ps-all-1/2` and two rounds each of `swift-test` and `swiftpm-testing-helper`; the `::error::` line names rounds 1 and 2 and the folder. Both rounds of the helper's samples name `WatchdogProbeTests.blocksForeverOnPurpose()` at `WatchdogProbeTests.swift:9`, then `watchdogProbeBlockForever()` at line 15, then `semaphore_wait_trap` (8632 of 8632 and 8665 of 8665 samples). The probe's "about to block forever", held back by `swift-test`, again arrived after the `::error::` line. No process of the copy left |
| CI toolchain build | `DEVELOPER_DIR=/Applications/Xcode_26.3.app/Contents/Developer swift build --build-tests --scratch-path .build-xcode26.3` | `Build complete!`, exit 0 (no Swift changed on this branch) |
| Workflow YAML | `ruby -ryaml` load of `build.yml` | parses; steps in order Detect code changes, Select Xcode 26.3, Toolchain, Build, Test, Upload hang samples, Upload golden failures, Collect crash reports, Upload crash reports |

### First pass (commit 4a558d2b, quiet 300 s)

| What | Command | Result |
|------|---------|--------|
| Healthy run under the watchdog | `Scripts/ci-test-watchdog.sh --log … --samples … -- swift test` (quiet 300 s) | exit 0 in 147 s; 2157 tests in 272 suites passed (1 known issue), then 85 tests in 14 suites passed; no samples folder, no `::error::` line; stdout byte-identical to the log (`cmp`) |
| Deliberate hang, default toolchain | as in the second pass | exit 124 after 108 s. Two rounds each of `swift-test` and `swiftpm-testing-helper` (96 KB and 171 KB), `ps-tree-1/2`, `ps-all-1/2`. The helper's sample names the test: `WatchdogProbeTests.blocksForeverOnPurpose()` at `WatchdogProbeTests.swift:9`, then `watchdogProbeBlockForever()` at line 15, then `_dispatch_semaphore_wait_slow` and `semaphore_wait_trap`, in 7783 of 7783 samples, and round 2 has the same stack. During the 60 s of silence the log held only the build output: the test's own lines (the Branding suite's results and the probe's "about to block forever") arrived after the `::error::` line, when the helper was ended and `swift-test` wrote out what it held. The helper ran in a process group of its own (PGID 24941, not `swift-test`'s 24847) |
| Deliberate hang, Xcode 26.3 | probe package (one test that prints 40 lines and blocks), `DEVELOPER_DIR=…/Xcode_26.3.app/… swift test` under the watchdog, `--quiet 10` | exit 124 after 19 s; all 40 held lines arrived after the `::error::` line; the helper's sample names `blocksWhenAsked()` at `ProbeTests.swift:13` in `semaphore_wait_trap` |
| Script tests | 42 checks | 10 runs out of 10 |
| Mutations | | ending the command before its children: 1 check fails; sampling only the top process: 3 fail; a workflow whose retry runs plain `swift test` and whose first run drops `\|\| status=$?`: 4 fail |

What the script tests cover: a finished run keeps its output (stdout and stderr, to stdout and to the log) and status 0, and returns within 3 s with a 600 s quiet time (the watch is stopped, not waited for); a failed run keeps status 3; arguments reach the command unchanged; output every second with a 3 s quiet time is never sampled; a command that ends by itself between the two rounds keeps its status (7), prints no `::error::` and keeps the first round; a run that prints again during the sampling keeps its status (0), runs to its end, gets one `::warning::` naming rounds 1 and 2 and the folder, no `::error::`, and keeps both rounds; a run that prints again and then goes quiet again is ended with 124 after one warning, its second silence sampled in rounds 3 and 4 and the first silence's lists kept; a run that prints during the sampling and is then quiet again for less than `--quiet` before ending by itself keeps status 0 with one warning and no `::error::` (the silence is timed again from the check); a run that prints and goes quiet with a child process is sampled in both rounds (the command and its child, non-empty files that `sample` wrote, the child's stack in `nanosleep`), both are listed in `ps-tree-1/2`, the child is ended first (the command then prints its own last line), the run ends with 124 and one `::error::` line naming the samples folder, and both processes are gone; a command that ignores `SIGTERM` is killed; a missing sampler still gives 124 and the process lists, and a healthy run without it passes; a samples folder that can't be made changes nothing for a healthy run, still gives 124 for a hang, and the `::error::` line says no samples were kept; a log in a missing folder runs unwatched with `tee`'s status 1 (as the old pipeline) and the output kept, and `--log /dev/null` runs unwatched and passes; the workflow's Test step, extracted from `build.yml` and run as GitHub runs it (`bash --noprofile --norc -eo pipefail`) with a stand-in `swift`, passes a passing run, fails a failing one without a retry, retries a signal-11 crash once (under the watchdog, with its own log), fails a failed retry, fails a 124 without a signal-11 line without a retry, and retries a 124 with one; bad options (not a number, 0, empty, missing value, unknown, no command) exit 64, and the usage line names the script.

**Determinism.** The checks depend on timing only with margins of seconds against 1 s polls: the hang cases are silent for 600 s against a 2 s quiet time; the "keeps printing" case prints every 1 s against a 3 s quiet time; the "ends during the sampling" command ends at 8 s, after the silence is found (3 to 4 s) and before the second round (9 to 10 s); the "prints again" commands print at 7 s, after the silence is found (3 to 4 s, first round to 5 s) and before the log is read again (9 to 10 s); the re-timing case (C9) prints at 20 s, at least 2 s after the silence is found (17 to 18 s) and 4 s before the log is read again (24 to 25 s), and ends at 36 s, 4 s before the real script's next firing (40 s or later) and 3 s after a wrongly timed one would have ended it (about 33 s); the quick commands end in milliseconds, before the first read of the log at 1 s. No check reads shared state: each run has its own log, samples folder and temporary folder, and each kills only the PIDs its command wrote. The second-pass script passed 11 runs out of 11 (66 checks each); the third-pass script: 11 runs out of 11 (69 checks each). Eleven runs rule out a flake rate above about 1 in 4 at 95%; the margins above are the argument for the rest.

## Code review findings (first pass, `code-review.md`)

| # | Finding | Answer |
|---|---------|--------|
| C1 | 300 s was 1.37 times a 219 s healthy silence (run 49402871940) | Fixed. Checked: 219.1 s, 675.1 to 894.2 s into the step, and the run passed; across 28 Test steps on `develop` it is the longest (next 180.0 s). Default now 480 s; the reasoning is corrected in the script, the workflow comment and above, with what it costs a hang in the retry |
| C2 | a run that printed again during the sampling was still ended | Fixed: the log is read again after the second round; if it grew, a `::warning::` names the samples, they are kept, and the watch starts again |
| C3 | no checks for: ending during the sampling, output resuming, returning promptly, a 124 without signal 11 not retried | Fixed: all four are checks now, plus a second silence after a resume and a 124 with signal 11 retried |
| C4 | a log `tee` can't open read as size 0 and a printing run would be ended | Fixed: a log that can't be written as a plain file (also `/dev/null`) runs the command unwatched; a log that can't be read later stops the watch |
| C5 | `--quiet ''` was accepted | Fixed (the values are quoted); empty values are checks |
| C6 | usage printed `usage: usage` | Fixed (the name is taken at the top); a check reads it |
| C7 | the `::error::` line named a folder that was then deleted | Fixed: with no samples folder the line says no samples were kept, and nothing is written to the work folder; a check reads it |
| C8 | exit-status comment wrong | Fixed: the last non-zero of the command and the log copy, as bash's pipefail |
| C9 (second pass) | no check that the silence is timed again from a resume | Fixed: a case where the run prints during the sampling, is quiet again for 12 s (less than `--quiet` 16, longer than the 6 s of sampling) and ends by itself must keep status 0 with one `::warning::` and no `::error::`. Margins of at least 2 s against the 1 s poll (worked out in the test's comment). Mutation (`since=$SECONDS` after the resume removed): 2 checks fail, status `124` and warning/error lines `1 1`; against the real script all 69 pass |
| C10 (second pass) | the retry-coverage sentence said the samples are complete by 1280 s | Fixed: a silence starting by about 1260 s is ended by the watchdog (fires about 1740 s, samples by about 1785 s); one starting by about 1280 s still leaves complete samples |

## Open

- Only a CI run can show: that `sample` attaches on the runner, and that a real freeze is caught (it fires only on the next freeze).
- `Scripts/test-ci-test-watchdog.sh` runs nowhere automatically: neither the pre-push hook nor CI runs it, as with `Scripts/test-pre-push.sh`. Run it by hand after changing the watchdog or the Test step.
- **Owner decision**: whether a quiet run (status 124) should be retried like a signal-11 crash. Today it is not (the retry rule is unchanged, as asked); a 124 is retried only when its log also has a signal-11 line.
- **Owner decision, with C1**: 480 s trades coverage of a hang late in a signal-11 retry (see How the quiet time was chosen) for a margin of more than twice the longest healthy silence.
- Not checked here: GitHub's runner cancelling or timing out the step while the watchdog is waiting. The watchdog stops by itself within one poll once its parent shell is gone, and the runner ends the step's process tree, so nothing should be left behind. The relay-buffer numbers were measured with SwiftPM 6.4.4 (default Xcode); with 26.3 only the 40-line case was run, and it held everything back in the same way.

## Owner sign-off (2026-12-20)

The owner signed off on the watchdog for a pull request into `develop`, with the two decisions above left as built: the quiet time is 480 s, and a run the watchdog ends (status 124) is not retried. Review nits C11 to C13 were left as they are, and there was no QA pass (no app change). #421 stays open: the cause of the freeze is unknown, and this branch adds diagnostics only. The re-run of the frozen CI run (50404969047, attempt 2) passed, so the freeze is intermittent.

## Not filed

- The step's comment says `SWIFT_BACKTRACE` prints a backtrace of every thread on a crash, but the Swift runtime turns the backtracer off for the test process ("not supported for privileged executables", on CI and here). Changing the env block was out of scope for this branch; whoever works on #77 should know.

## README

No change to requirements, build commands or the repository layout that the README covers. `Scripts/ci-test-watchdog.sh` and `Scripts/test-ci-test-watchdog.sh` are new scripts; the product manager may list them where the README lists scripts, with the note that the test script is run by hand.
