Issue: #421 · Complexity: Hard

# CI test process freeze: status

**State: Done** (2026-12-20). Next: code review (the diff touches CI and adds a subprocess-driving script), then QA.

## Bug

This branch adds **diagnostics only**: a watchdog that leaves thread stacks behind when the CI test run freezes. It does not find or fix the freeze. Once a run has stacks, the cause is a separate piece of work.

- **Steps to reproduce.** Not reproducible on demand. It happened on `develop` after PR 420, GitHub run 50404969047 (attempt 1, `dbed5a2f`, macos-26 runner, Xcode 26.3, about 3 cores).
- **Expected.** `swift test` in the Test step of `.github/workflows/build.yml` runs to the end (about 710 s of tests in run 50332201131) and passes or fails with the failures named.
- **Actual.** Tests started at 23:00:38 and ran at the usual pace. The last output came at 23:05:40, 559 s into the step. Then nothing was printed for 1255 s, until the step's `timeout-minutes: 30` ended it at 23:26:35. No test failed, no time limit printed (the Stop test's 420 s budget and the suites' ten-minute limits came due during the silence), and the log has no stacks.
- **Root cause.** Unknown. Candidates named in the issue: PR 420's changes, the open export hang of #376, or the runner's virtual GPU (#77 is its signal-11 crash, a different failure). The stacks this branch collects are the evidence needed to tell.
- **The test that fails without the fix.** Not applicable: there is no fix. Without the watchdog a frozen run leaves no stacks; `Scripts/test-ci-test-watchdog.sh` shows that with it, a run that goes quiet is sampled, ended and reported.

## What was built

- `Scripts/ci-test-watchdog.sh` (zsh, like the other scripts; the workflow runs it as an executable from its `bash` step). It runs the command given (`swift test` on CI) as `command 2>&1 | tee LOG`, so the output and the exit status are what they were. A background loop reads the log's size every `--poll` seconds (default 5). When the log has not grown for `--quiet` seconds (default 300) it:
  1. writes `ps-tree-1.txt` (the command and every process under it, with state, CPU time and arguments) and `ps-all-1.txt` (every process on the machine, names only, no arguments since the artifact is public),
  2. samples every process in the tree with `/usr/bin/sample PID 10 -mayDie`, all at once (`sample-1-<pid>-<name>.txt`),
  3. waits `--sample-gap` seconds (default 20), then takes round 2 the same way, so the two rounds can be compared (a stack that moved is slow, one that didn't is stuck),
  4. if the command is still running, prints one line, `::error::The test run went quiet (no output for N s), so the watchdog ended it. Thread samples … are in DIR.`, and ends the processes: first everything under the command (`swiftpm-testing-helper`), then, if the command has not exited within `--grace` seconds (default 15), the command, then `SIGKILL` for anything left after 5 s more,
  5. exits 124.

  Options: `--log`, `--samples` (default `$RUNNER_TEMP/test-hang-samples`), `--quiet`, `--sample-seconds`, `--sample-gap`, `--grace`, `--poll`, `--sampler` (default `/usr/bin/sample`; the tests pass a missing one). A bad option or value exits 64 before anything runs.
- `.github/workflows/build.yml`, Test step: both runs (the first and the signal-11 retry) go through the watchdog, with samples in `$RUNNER_TEMP/test-hang-samples/first-run` and `…/retry`. The retry's output also goes to its own log, `swift-test-retry.log` (it had none). The retry rule and the step's exit status are unchanged. A new step, **Upload hang samples** (`actions/upload-artifact@v4`, artifact `test-hang-samples-macos-26`, `if: always()`, `if-no-files-found: ignore`), comes right after the Test step. It uses `always()` rather than `failure()` because a quiet first run that had also crashed with signal 11 is retried, and the retry may pass.
- `Scripts/test-ci-test-watchdog.sh` (zsh, in the pattern of `Scripts/test-pre-push.sh`: `ok`/`FAIL` lines, `all passed`, non-zero on any failure; about 45 s).

## Findings that shaped the design

- **Which processes.** With both the default toolchain (Xcode, Swift 6.4.4) and Xcode 26.3 (Swift 6.2.4), `swift test` execs `swift-test`, which runs the tests in a child, `…/usr/libexec/swift/pm/swiftpm-testing-helper --test-bundle-path …` (the XCTest pass and then the Swift Testing pass). The watchdog does not match names: it takes every process under the command's PID at the moment it fires, so it also finds whatever else is there then (an exit-test child, a different helper on a later toolchain).
- **Ending `swift-test` orphans the helper.** `kill` on `swift-test` left `swiftpm-testing-helper` running, reparented to PID 1. So the watchdog lists the whole tree before ending anything and signals every member.
- **`swift-test` holds back the end of the output.** It reads the helper's stdout and stderr through pipes of its own (`lsof`: fds 14 and 16) and relays them through a buffer. With a test that printed and then blocked, through a pipe as on CI, it held back all of 4.4 KB (40 lines), 7.6 KB of 40 KB (400 lines) and about 10 KB of 400 KB (4000 lines), whether or not the test called `fflush`. Ending only the helper made `swift-test` write out everything it held, print its summary and exit by itself. So on CI the last output before a freeze is up to about 10 KB older than what the tests had really printed, and the watchdog ends the helper first so the log gets those lines back.
- **Line-buffering.** Only a terminal makes that relay line-buffered. Under a pseudo-terminal (`script -q /dev/null swift test`) the output arrived at once, but it changed: CRLF line ends, `^D` written by `script` at the start, and `swift-test` sees a terminal (its progress output differs). That changes what `swift test` does, so the watchdog does not do it; the bursts are allowed for in the quiet time instead.
- **`SWIFT_BACKTRACE` is off for the test process.** The CI log shows "swift runtime: backtrace-on-crash is not supported for privileged executables." just before "◇ Test run started.", and the same appears locally for the probe package's test run: the Swift runtime turns its crash backtracer off for these processes, so the step's `SWIFT_BACKTRACE` setting probably never printed a backtrace for a test crash. The retry still works, because `swift-test` prints "unexpected signal code 11" either way. Not changed here (out of scope); see Not filed.
- **`sample` needs no privileges** for a process of the same user here: SIP on, Developer mode on (`DevToolsSecurity -status`), user in `admin` and `_developer`, helper ad-hoc signed without hardened runtime (`get-task-allow` in the default Xcode, linker-signed in 26.3). It also sampled SIP-protected `/bin/sleep` and `/bin/sh`. GitHub's macOS image build runs `sudo /usr/sbin/DevToolsSecurity --enable` (`images/macos/scripts/build/configure-machine.sh` in actions/runner-images), and the runner user is an admin, so it should work there too; only a CI run can show it.

## How the quiet time was chosen

Gaps between consecutive timestamped lines of the Test step, from the logs (script in the session scratchpad; the numbers are what matters):

| Run | Longest gaps | Note |
|-----|--------------|------|
| 50332201131 (healthy, slow: 1055 s step, 2242 tests in 710 s) | 136.8 s (512.8 to 649.6 s into the step), 131.1 s, 88.0 s, 64.8 s (test build) | 5 test failures, no crash, no retry |
| 50404969047 attempt 1 (froze) | 119.7 s (439.0 to 558.6 s), then the freeze: 1254.8 s from 558.7 s until the step's limit | the 119.7 s gap ended in more output, so it was a healthy gap |

The longest healthy silence is 137 s, and both runs had gaps of 120 to 137 s, so they are normal on these runners; the relay buffer above makes them longer than the tests' own pauses. 300 s is 2.2 times the longest. A runner 50% slower than the slow run would stretch it to about 205 s, still well under. Smaller would leave little margin for a slow runner; larger costs the retry: in the frozen run the watchdog would fire about 860 s into the step and be done by about 925 s (sampling 10 + 20 + 10 s, ending up to 20 s), well inside 1800 s. A hang in the signal-11 retry after a full first run (1055 s) is caught only in roughly its first 400 s; after that the step's 30-minute limit ends it as before.

## Runs

All on this Mac (macOS 27.3, 14 cores), 2026-12-20, at `dbed5a2f` plus this branch's changes. Every run was bounded with `perl -e 'alarm N; exec @ARGV'`.

| What | Command | Result |
|------|---------|--------|
| Healthy run under the watchdog | `Scripts/ci-test-watchdog.sh --log … --samples … -- swift test` (quiet 300 s) | exit 0 in 147 s; 2157 tests in 272 suites passed (1 known issue), then 85 tests in 14 suites passed; no samples folder, no `::error::` line; stdout byte-identical to the log (`cmp`) |
| Deliberate hang, default toolchain | scratch copy (`git archive HEAD`) with a never-committed `WatchdogProbeTests.blocksForeverOnPurpose()` that blocks on a semaphore; `swift test --filter "WatchdogProbeTests\|BrandingTests"` under the watchdog with `--quiet 60`, other settings default | exit 124 after 108 s. Two rounds each of `swift-test` and `swiftpm-testing-helper` (96 KB and 171 KB), `ps-tree-1/2`, `ps-all-1/2`. The helper's sample names the test: `WatchdogProbeTests.blocksForeverOnPurpose()` at `WatchdogProbeTests.swift:9`, then `watchdogProbeBlockForever()` at line 15, then `_dispatch_semaphore_wait_slow` and `semaphore_wait_trap`, in 7783 of 7783 samples, and round 2 has the same stack. During the 60 s of silence the log held only the build output: the test's own lines (the Branding suite's results and the probe's "about to block forever") arrived after the `::error::` line, when the helper was ended and `swift-test` wrote out what it held. The helper ran in a process group of its own (PGID 24941, not `swift-test`'s 24847) |
| Deliberate hang, Xcode 26.3 | probe package (one test that prints 40 lines and blocks), `DEVELOPER_DIR=…/Xcode_26.3.app/… swift test` under the watchdog, `--quiet 10` | exit 124 after 19 s; all 40 held lines arrived after the `::error::` line; the helper's sample names `blocksWhenAsked()` at `ProbeTests.swift:13` in `semaphore_wait_trap` |
| Script tests | `Scripts/test-ci-test-watchdog.sh` | 42 checks, all passed, about 45 s a run; 10 runs out of 10 |
| Mutations | the checks were run against broken copies | ending the command before its children: 1 check fails ("the child was ended first"); sampling only the top process: 3 fail; a workflow whose retry runs plain `swift test` and whose first run drops `\|\| status=$?`: 4 fail |
| CI toolchain build | `DEVELOPER_DIR=/Applications/Xcode_26.3.app/Contents/Developer swift build --build-tests --scratch-path .build-xcode26.3` | `Build complete!`, exit 0 (no Swift changed on this branch) |
| Workflow YAML | `ruby -ryaml` load of `build.yml` | parses; steps in order Test, Upload hang samples, Upload golden failures, Collect crash reports, Upload crash reports |

What the script tests cover: a finished run keeps its output (stdout and stderr, to stdout and to the log) and status 0; a failed run keeps status 3; arguments reach the command unchanged; output every second with a 3 s quiet time is never sampled; a run that prints and goes quiet with a child process is sampled in both rounds (the command and its child, non-empty files that `sample` wrote, the child's stack in `nanosleep`), both are listed in `ps-tree-1/2`, the child is ended first (the command then prints its own last line), the run ends with 124 and one `::error::` line naming the samples folder, and both processes are gone; a command that ignores `SIGTERM` is killed; a missing sampler still gives 124 and the process lists, and a healthy run without it passes; a samples folder that can't be made changes nothing for a healthy run and still gives 124 for a hang; the workflow's Test step, extracted from `build.yml` and run as GitHub runs it (`bash --noprofile --norc -eo pipefail`) with a stand-in `swift`, passes a passing run, fails a failing one without a retry, retries a signal-11 crash once (under the watchdog, with its own log) and fails a failed retry; bad options exit 64.

**Determinism.** The checks depend on timing only with wide margins: the hang cases are silent for 600 s against a 2 s quiet time; the "keeps printing" case prints every 1 s against a 3 s quiet time read every second, so it fails only if a 1 s `sleep` and an `echo` take over 2 s; the quick commands end in milliseconds, before the first read of the log at 1 s. No check reads shared state: each run has its own log, samples folder and temporary folder, and each kills only the PIDs its command wrote. The final script passed 10 runs out of 10 (42 checks each), no stray processes afterwards. Ten runs rule out a flake rate above about 1 in 3 at 95%; the margins above are the argument for the rest.

## Open

- Only a CI run can show: that `sample` attaches on the runner, and that a real freeze is caught (it fires only on the next freeze).
- **Owner decision**: whether a quiet run (status 124) should be retried like a signal-11 crash. Today it is not (the retry rule is unchanged, as asked).

- Not checked here: GitHub's runner cancelling or timing out the step while the watchdog is waiting. The watchdog stops by itself within one poll once its parent shell is gone, and the runner ends the step's process tree, so nothing should be left behind. The relay-buffer numbers were measured with SwiftPM 6.4.4 (default Xcode); with 26.3 only the 40-line case was run, and it held everything back in the same way.

## Not filed

- The step's comment says `SWIFT_BACKTRACE` prints a backtrace of every thread on a crash, but the Swift runtime turns the backtracer off for the test process ("not supported for privileged executables", on CI and here). Changing the env block was out of scope for this branch; whoever works on #77 should know.

## README

No change to requirements, build commands or the repository layout that the README covers. `Scripts/ci-test-watchdog.sh` and `Scripts/test-ci-test-watchdog.sh` are new scripts; the product manager may list them where the README lists scripts.
