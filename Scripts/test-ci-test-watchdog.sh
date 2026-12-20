#!/bin/zsh
# Tests Scripts/ci-test-watchdog.sh with short times and stand-in commands: a
# run that finishes or fails passes through untouched and at once, a run that
# keeps printing slowly, or prints again while it is sampled, is left alone,
# and a run that goes quiet is sampled (the command and the process under it),
# ended children first, and reported with status 124; and the workflow's Test
# step around it. Takes about a minute and a half. Neither the pre-push hook
# nor CI runs it; run it after changing the watchdog or the Test step:
#   Scripts/test-ci-test-watchdog.sh

set -u
watchdog="${0:A:h}/ci-test-watchdog.sh"
work=$(mktemp -d -t test-ci-test-watchdog) || exit 1
started=()
trap 'kill ${started[@]} 2>/dev/null; rm -rf "$work"' EXIT
failures=0
fast=(--quiet 2 --poll 1 --sample-seconds 1 --sample-gap 1 --grace 3)

# expect <name> <actual> <wanted>
expect() {
  if [[ "$2" == "$3" ]]; then
    echo "ok   $1"
  else
    echo "FAIL $1: '$2' (want '$3')"
    failures=$((failures + 1))
  fi
}

# run <case> [watchdog options] -- command...: output in $work/<case>.out,
# the log in $work/<case>.log, samples in $work/<case>.samples, status in $rc.
run() {
  local name=$1
  shift
  "$watchdog" --log "$work/$name.log" --samples "$work/$name.samples" "$@" > "$work/$name.out" 2>&1
  rc=$?
}

# A run that finishes: output and status unchanged, stderr in the log too.
run pass $fast -- sh -c 'echo one; echo two >&2; echo three'
expect "a finished run keeps its status" "$rc" 0
expect "its output reaches stdout" "$(cat "$work/pass.out")" "one
two
three"
expect "and the log" "$(cat "$work/pass.log")" "one
two
three"
expect "nothing is sampled" "$([[ -e "$work/pass.samples" ]] && echo yes || echo no)" no

# A run that fails passes its status through.
run fail $fast -- sh -c 'echo failing; exit 3'
expect "a failed run keeps its status" "$rc" 3
expect "and its output" "$(cat "$work/fail.out")" "failing"

# Arguments reach the command as they were given.
run args $fast -- printf '%s|' "two words" '$HOME' ''
expect "arguments are passed unchanged" "$(cat "$work/args.out")" 'two words|$HOME||'

# Output every second, with gaps shorter than the quiet time, is never a hang.
run slow --quiet 3 --poll 1 --sample-seconds 1 --sample-gap 1 --grace 3 -- \
  sh -c 'for i in 1 2 3 4 5 6; do echo $i; sleep 1; done'
expect "a run that keeps printing is left alone" "$rc" 0
expect "and is not sampled" "$([[ -e "$work/slow.samples" ]] && echo yes || echo no)" no

# A finished run returns at once, whatever the quiet time: the watch is
# stopped, not waited for. Bounded, so a watchdog that waits fails here
# instead of holding the suite.
SECONDS=0
perl -e 'alarm 20; exec @ARGV' "$watchdog" --log "$work/prompt.log" --samples "$work/prompt.samples" \
  --quiet 600 -- sh -c 'echo fine' > "$work/prompt.out" 2>&1
rc=$?
took=$SECONDS
expect "a finished run returns at once with a long quiet time" "$rc $(( took < 3 ? 1 : 0 ))" "0 1"

# A command that ends by itself during the sampling (here in the pause between
# the rounds) keeps its own status, and what was sampled is kept.
run ends --quiet 2 --poll 1 --sample-seconds 3 --sample-gap 3 --grace 3 -- \
  sh -c 'echo started; sleep 8; exit 7'
expect "a command that ends during the sampling keeps its status" "$rc" 7
expect "and no ::error:: line is printed" "$(grep -c '::error::' "$work/ends.out")" 0
expect "and the first round is kept" \
  "$([[ -s "$work/ends.samples/ps-tree-1.txt" ]] && echo yes || echo no)" yes

# A run that prints again during the sampling is not ended: it gets a warning,
# keeps the samples and its own status, and is watched again.
run resumes --quiet 2 --poll 1 --sample-seconds 1 --sample-gap 4 --grace 3 -- \
  sh -c 'echo started; sleep 7; for i in 1 2 3 4 5 6 7 8; do echo "resumed $i"; sleep 1; done; echo done'
expect "a run that prints again during the sampling keeps its status" "$rc" 0
expect "and runs to its end" "$(tail -1 "$work/resumes.log")" "done"
expect "it gets one ::warning:: line naming the samples" \
  "$(grep -c "^::warning::The test run went quiet .*rounds 1 and 2) are in $work/resumes.samples\.\$" "$work/resumes.out")" 1
expect "and no ::error:: line" "$(grep -c '::error::' "$work/resumes.out")" 0
expect "both rounds are kept" "$(ls "$work/resumes.samples" | grep -cE '^ps-tree-[12]\.txt$') \
$(ls "$work/resumes.samples" | grep -E '^sample-[12]-' | cut -d- -f2 | sort -u | tr '\n' ' ')" "2 1 2 "

# Watched again after printing: a second silence is sampled in rounds 3 and 4
# and ends the run.
run again --quiet 2 --poll 1 --sample-seconds 1 --sample-gap 4 --grace 3 -- \
  sh -c 'echo started; sleep 7; echo resumed; exec sleep 600'
expect "a run that goes quiet again after printing is ended with 124" "$rc" 124
expect "after one warning" "$(grep -c '^::warning::' "$work/again.out")" 1
expect "with the second silence in rounds 3 and 4" \
  "$(grep -c "^::error::.*(rounds 3 and 4)" "$work/again.out")" 1
expect "and the first silence's rounds kept" \
  "$(ls "$work/again.samples" | grep -cE '^ps-tree-[1234]\.txt$')" 4

# After printing during the sampling the silence is timed again from the
# check, not from before: a run quiet again for less than --quiet, then
# ending by itself, is not ended. Times from the start: the silence is found
# at 17 to 18 s, the run prints at 20 s, the log is read again at 24 to 25 s
# (rounds of 1 s and a 4 s pause), and the run ends at 36 s. Timed again
# from the check, the next firing is at 40 s or later; timed from the first
# silence, it would fire at the first poll after the check, read the log
# again by about 33 s and end the run, 3 s before it ends.
run rearm --quiet 16 --poll 1 --sample-seconds 1 --sample-gap 4 --grace 2 -- \
  sh -c 'echo started; sleep 20; echo resumed; sleep 16; echo done'
expect "a run quiet again for less than the quiet time after printing keeps its status" "$rc" 0
expect "and runs to its end" "$(tail -1 "$work/rearm.log")" "done"
expect "with one ::warning:: line and no ::error::" \
  "$(grep -c '^::warning::' "$work/rearm.out") $(grep -c '::error::' "$work/rearm.out")" "1 0"

# A run that prints and goes quiet, with a process under it, as swift test
# runs its test helper. The command writes its own and its child's PIDs, and
# prints a last line when the child ends, as swift-test writes out what it
# held back when its helper exits.
cat > "$work/hang.sh" <<'EOF'
#!/bin/sh
echo started
/bin/sleep 600 &
child=$!
echo "$$ $child" > "$1"
wait "$child"
echo "child ended, top exits by itself"
exit 1
EOF
chmod +x "$work/hang.sh"
run hang $fast -- "$work/hang.sh" "$work/hang.pids"
read -r top child < "$work/hang.pids"
started+=($top $child)
expect "a quiet run ends with 124" "$rc" 124
expect "it says so in one ::error:: line naming the samples" \
  "$(grep -c "^::error::The test run went quiet .*$work/hang.samples\.\$" "$work/hang.out")" 1
expect "its output before the silence is kept" "$(head -1 "$work/hang.log")" "started"
expect "the child was ended first, so the command wrote its last line" \
  "$(grep -c '^child ended, top exits by itself$' "$work/hang.log")" 1
for round in 1 2; do
  for pid name in $top hang.sh $child sleep; do
    f=$(print -l "$work/hang.samples/sample-$round-$pid-"*(N) | head -1)
    expect "round $round samples the $name process ($pid)" \
      "$([[ -s "$f" ]] && grep -q "^Analysis of sampling" "$f" && echo yes || echo no)" yes
  done
  expect "round $round lists the process tree" \
    "$(grep -cE "^ *($top|$child) " "$work/hang.samples/ps-tree-$round.txt")" 2
  expect "round $round lists every process" \
    "$([[ -s "$work/hang.samples/ps-all-$round.txt" ]] && echo yes || echo no)" yes
done
expect "the child's sample shows where it waits" \
  "$(grep -qE "nanosleep|__semwait_signal" "$work/hang.samples/sample-1-$child-"* && echo yes || echo no)" yes
expect "the processes are gone" "$(kill -0 $top $child 2>/dev/null && echo alive || echo gone)" gone

# A command that ignores the polite end is killed.
cat > "$work/stubborn.sh" <<'EOF'
#!/bin/sh
trap '' TERM
echo $$ > "$1"
echo started
while :; do sleep 1; done
EOF
chmod +x "$work/stubborn.sh"
run stubborn $fast --grace 1 -- "$work/stubborn.sh" "$work/stubborn.pid"
stubborn=$(<"$work/stubborn.pid")
started+=($stubborn)
expect "a command that ignores TERM still ends, with 124" "$rc" 124
expect "and is gone" "$(kill -0 $stubborn 2>/dev/null && echo alive || echo gone)" gone

# Without the sampler a hang is still reported and ended; a healthy run passes.
run nosampler $fast --sampler "$work/missing" -- sh -c 'echo started; exec sleep 600'
expect "a hang without the sampler still ends with 124" "$rc" 124
expect "and keeps the process list" \
  "$([[ -s "$work/nosampler.samples/ps-tree-1.txt" ]] && echo yes || echo no)" yes
expect "and says the samples are missing" \
  "$(grep -c "is missing, so there are no samples" "$work/nosampler.out")" 2
run nosampler-pass $fast --sampler "$work/missing" -- sh -c 'echo fine'
expect "a healthy run without the sampler passes" "$rc" 0

# A samples folder that can't be made loses the samples, nothing else.
: > "$work/file"
"$watchdog" --samples "$work/file/samples" $fast -- sh -c 'echo fine' > "$work/badfolder.out" 2>&1
expect "a healthy run never needs the samples folder" "$?" 0
"$watchdog" --samples "$work/file/samples" $fast -- sh -c 'echo started; exec sleep 600' > "$work/badfolder.out" 2>&1
expect "a hang with no samples folder still ends with 124" "$?" 124
expect "and says no samples were kept, naming no folder as theirs" \
  "$(grep -c "^::error::.*No samples were kept: $work/file/samples could not be made\.\$" "$work/badfolder.out")" 1

# A log the watch can't read is no reason to end a run: without a log file it
# runs unwatched, with the old pipeline's status (tee's failure, as before).
"$watchdog" --log "$work/no-folder/x.log" --samples "$work/nolog.samples" $fast -- \
  sh -c 'echo a; sleep 4; echo b' > "$work/nolog.out" 2>&1
expect "a log that can't be made runs unwatched with tee's status" "$?" 1
expect "and says so" "$(grep -c "running without the watchdog" "$work/nolog.out")" 1
expect "and keeps the output" "$(grep -cxE 'a|b' "$work/nolog.out")" 2
"$watchdog" --log /dev/null --samples "$work/devnull.samples" $fast -- \
  sh -c 'echo a; sleep 4; echo b' > "$work/devnull.out" 2>&1
expect "a log that isn't a plain file runs unwatched" \
  "$? $(grep -c "running without the watchdog" "$work/devnull.out")" "0 1"
expect "and is not sampled" "$([[ -e "$work/devnull.samples" ]] && echo yes || echo no)" no

# The workflow's Test step, run as GitHub runs it (bash with -e and pipefail)
# with a stand-in swift: its status, and the signal 11 retry, under the
# watchdog both times.
repo="${0:A:h:h}"
awk '/^      - name: Test$/ { inside = 1 } inside && /^        run: \|$/ { body = 1; next }
     body && /^          / { print substr($0, 11); next } body { exit }' \
  "$repo/.github/workflows/build.yml" > "$work/test-step.sh"
expect "the workflow's Test step runs the watchdog twice" \
  "$(grep -c '^ *Scripts/ci-test-watchdog.sh .* -- swift test' "$work/test-step.sh")" 2
mkdir -p "$work/bin" "$work/runner"
cat > "$work/bin/swift" <<'STUB'
#!/bin/sh
echo "$*" >> "$CALLS"
n=$(($(wc -l < "$CALLS")))
case " ${FAIL_CALLS:-} " in *" $n "*)
  [ -n "${CRASH:-}" ] && echo "error: Exited with unexpected signal code 11"
  exit "${FAIL_STATUS:-1}" ;;
esac
echo "Test run passed"
STUB
chmod +x "$work/bin/swift"
# step <name> <expected exit> <expected swift calls> [VAR=value ...]
step() {
  local name=$1 want_rc=$2 want_calls=$3
  shift 3
  : > "$work/calls"
  (cd "$repo" && env PATH="$work/bin:$PATH" CALLS="$work/calls" RUNNER_TEMP="$work/runner" "$@" \
    bash --noprofile --norc -eo pipefail "$work/test-step.sh" > "$work/step.out" 2>&1)
  local rc=$? calls=$(wc -l < "$work/calls" | tr -d ' ')
  if [[ "$rc" == "$want_rc" && "$calls" == "$want_calls" ]]; then
    echo "ok   $name"
  else
    echo "FAIL $name: exit $rc (want $want_rc), $calls swift calls (want $want_calls)"
    cat "$work/step.out"
    failures=$((failures + 1))
  fi
}
step "the Test step passes a passing run" 0 1
step "the Test step fails a failing run, without a retry" 1 1 FAIL_CALLS=1
step "the Test step retries a signal 11 crash once" 0 2 FAIL_CALLS=1 CRASH=1
step "the Test step fails a failed retry" 1 2 FAIL_CALLS="1 2" CRASH=1
expect "the retry has a log of its own" "$(cat "$work/runner/swift-test-retry.log")" \
  "error: Exited with unexpected signal code 11"
# The watchdog's 124 reaches the step like any status (the stand-in exits with
# it): retried only when the log also shows a signal 11 crash.
step "the Test step fails a quiet run (124) without a retry" 124 1 FAIL_CALLS=1 FAIL_STATUS=124
step "the Test step retries a quiet run that also crashed with signal 11" 0 2 \
  FAIL_CALLS=1 FAIL_STATUS=124 CRASH=1

# Mistakes in the options stop before anything runs.
"$watchdog" --quiet soon -- true 2> /dev/null
expect "a quiet time that isn't a number is refused" "$?" 64
"$watchdog" --quiet 0 -- true 2> /dev/null
expect "a quiet time of 0 is refused" "$?" 64
"$watchdog" --quiet '' -- true 2> /dev/null
expect "an empty quiet time is refused" "$?" 64
"$watchdog" --sample-gap '' -- true 2> /dev/null
expect "an empty pause is refused" "$?" 64
"$watchdog" --bogus 2> "$work/usage.out"
expect "the usage line names the script" "$(head -1 "$work/usage.out" | cut -d' ' -f1-2)" \
  "usage: ci-test-watchdog.sh"
"$watchdog" --log 2> /dev/null
expect "an option without its value is refused" "$?" 64
"$watchdog" --unknown 1 -- true 2> /dev/null
expect "an unknown option is refused" "$?" 64
"$watchdog" 2> /dev/null
expect "no command is refused" "$?" 64

[[ "$failures" -eq 0 ]] && echo "all passed"
exit $((failures > 0))
