#!/bin/zsh
# Tests Scripts/ci-test-watchdog.sh with short times and stand-in commands: a
# run that finishes or fails passes through untouched, a run that keeps
# printing slowly is left alone, and a run that goes quiet is sampled (the
# command and the process under it), ended children first, and reported with
# status 124. Takes about half a minute. Run it after changing the watchdog:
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
  exit 1 ;;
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

# Mistakes in the options stop before anything runs.
"$watchdog" --quiet soon -- true 2> /dev/null
expect "a quiet time that isn't a number is refused" "$?" 64
"$watchdog" --quiet 0 -- true 2> /dev/null
expect "a quiet time of 0 is refused" "$?" 64
"$watchdog" --log 2> /dev/null
expect "an option without its value is refused" "$?" 64
"$watchdog" --unknown 1 -- true 2> /dev/null
expect "an unknown option is refused" "$?" 64
"$watchdog" 2> /dev/null
expect "no command is refused" "$?" 64

[[ "$failures" -eq 0 ]] && echo "all passed"
exit $((failures > 0))
