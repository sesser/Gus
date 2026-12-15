#!/bin/zsh
# Tests Scripts/hooks/pre-push with a stand-in `swift` and app checks that
# record how they were called, and Scripts/install-hooks.sh, in a throwaway
# repository; and that Scripts/test-app.sh skips without a window server
# session. Run it after changing any of them:
#   Scripts/test-pre-push.sh

set -u
hook="${0:A:h}/hooks/pre-push"
installer="${0:A:h}/install-hooks.sh"
app_checks="${0:A:h}/test-app.sh"
work=$(mktemp -d -t test-pre-push) || exit 1
trap 'rm -rf "$work"' EXIT
failures=0

mkdir -p "$work/bin" "$work/Xcode 26.app/Contents/Developer" "$work/repo/docs"
cat > "$work/bin/swift" <<'STUB'
#!/bin/zsh
echo "${DEVELOPER_DIR:-default} $*" >> "$CALLS"
[[ -n "${GIT_DIR:-}${SDKROOT:-}" ]] && exit 99
n=$(wc -l < "$CALLS")
if [[ "$n" -eq "${FAIL_CALL:-0}" ]]; then
  [[ -n "${CRASH:-}" ]] && echo "unexpected signal code 11"
  exit 1
fi
exit 0
STUB
chmod +x "$work/bin/swift"
# The app checks, recorded with the swift calls.
mkdir -p "$work/repo/Scripts"
cat > "$work/repo/Scripts/test-app.sh" <<'STUB'
#!/bin/zsh
echo "suite $*" >> "$CALLS"
[[ -n "${GIT_DIR:-}${SDKROOT:-}" ]] && exit 99
n=$(wc -l < "$CALLS")
[[ "$n" -eq "${FAIL_CALL:-0}" ]] && exit 1
exit 0
STUB
chmod +x "$work/repo/Scripts/test-app.sh"

cd "$work/repo" || exit 1
git init -q
commit() { git add -A && git -c user.name=t -c user.email=t@example.com -c commit.gpgsign=false commit -qm "$1" }
echo a > code.swift; commit one; one=$(git rev-parse HEAD)
echo b > code.swift; commit two; two=$(git rev-parse HEAD)
echo c > docs/note.md; commit three; three=$(git rev-parse HEAD)
git mv code.swift docs/code.swift; commit four; four=$(git rev-parse HEAD)

# check <name> <expected exit> <expected swift and app check calls> <base> <head> [VAR=value ...]
check() {
  local name=$1 want_rc=$2 want_calls=$3 base=$4 head=$5
  shift 5
  git checkout -q "${CHECKOUT:-$head}"
  : > "$work/calls"
  echo "refs/heads/x $head refs/heads/x $base" |
    env -u PRE_PUSH_TEST_COMMAND -u SKIP_PRE_PUSH_TESTS \
      PATH="$work/bin:$PATH" CALLS="$work/calls" PRE_PUSH_XCODE26="$work/Xcode 26.app" "$@" \
      "$hook" > "$work/out" 2>&1
  local rc=$? calls=$(wc -l < "$work/calls" | tr -d ' ')
  if [[ "$rc" == "$want_rc" && "$calls" == "$want_calls" ]]; then
    echo "ok   $name"
  else
    echo "FAIL $name: exit $rc (want $want_rc), $calls swift calls (want $want_calls)"
    cat "$work/out"
    failures=$((failures + 1))
  fi
}

check "a code push tests twice, builds for Intel, then checks the app" 0 4 $one $two
if [[ "$(cat "$work/calls")" != "default test
$work/Xcode 26.app/Contents/Developer test --scratch-path .build-xcode26.3
default build --triple x86_64-apple-macosx15.0 --scratch-path .build-intel
suite " ]]; then
  echo "FAIL the runs use the selected Xcode, then Xcode 26.3, then build for Intel, then check the app"
  cat "$work/calls"
  failures=$((failures + 1))
fi
check "a docs push tests nothing" 0 0 $two $three
check "the tests don't inherit git's GIT_DIR" 0 4 $one $two GIT_DIR="$work/repo/.git"
check "the tests don't inherit git's SDKROOT" 0 4 $one $two SDKROOT=/selected.sdk
check "a first failure stops before the second run" 1 1 $one $two FAIL_CALL=1
check "a second-run failure stops the push" 1 2 $one $two FAIL_CALL=2
check "a failed Intel build stops the push" 1 3 $one $two FAIL_CALL=3
check "failed app checks stop the push" 1 4 $one $two FAIL_CALL=4
check "a signal 11 crash is retried" 0 5 $one $two FAIL_CALL=1 CRASH=1
check "a missing Xcode 26.3 stops the push" 1 0 $one $two PRE_PUSH_XCODE26="$work/missing.app"
check "skipping runs nothing" 0 0 $one $two SKIP_PRE_PUSH_TESTS=1
check "an override runs once" 0 1 $one $two PRE_PUSH_TEST_COMMAND="swift only"
check "a failed retry stops the push" 1 2 $one $two PRE_PUSH_TEST_COMMAND="swift only; false" CRASH=1 FAIL_CALL=1
check "moving code into docs/ is tested" 0 4 $three $four
CHECKOUT=$three check "a commit that isn't checked out stops the push" 1 0 $one $two
git checkout -q $two
echo dirty > code.swift
check "an uncommitted code change stops the push" 1 0 $one $two
git checkout -q -- code.swift
echo new > "new file.swift"
check "an untracked source file stops the push" 1 0 $one $two
rm "new file.swift"
mkdir -p docs; echo n > "docs/a note.md"
check "an untracked note doesn't stop the push" 0 4 $one $two
rm "docs/a note.md"

# Without a window server session the app checks are skipped, before they build anything.
mkdir -p "$work/session"
printf '#!/bin/sh\necho Background\n' > "$work/session/launchctl"
chmod +x "$work/session/launchctl"
: > "$work/calls"
PATH="$work/session:$work/bin:$PATH" CALLS="$work/calls" "$app_checks" > "$work/out" 2>&1
rc=$?
if [[ "$rc" == 0 && ! -s "$work/calls" ]] && grep -q "skipped: no window server session" "$work/out"; then
  echo "ok   the app checks skip without a window server session"
else
  echo "FAIL the app checks skip without a window server session: exit $rc, $(wc -l < "$work/calls" | tr -d ' ') swift calls"
  cat "$work/out"
  failures=$((failures + 1))
fi

# expect <name> <actual> <wanted>
expect() {
  if [[ "$2" == "$3" ]]; then
    echo "ok   $1"
  else
    echo "FAIL $1: '$2' (want '$3')"
    failures=$((failures + 1))
  fi
}

# The installer reads only this repository's settings here, not the user's.
export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1
"$installer" > /dev/null
expect "installing sets the hooks path" "$(git config core.hooksPath)" "Scripts/hooks"
expect "installing keeps the connection alive" "$(git config core.sshCommand)" "ssh -o ServerAliveInterval=30"
"$installer" > /dev/null
expect "installing twice changes nothing" "$(git config --get-all core.sshCommand)" "ssh -o ServerAliveInterval=30"
git config core.sshCommand "ssh -i key"
"$installer" > "$work/out"
expect "an ssh command of your own is kept" "$(git config core.sshCommand)" "ssh -i key"
expect "and you're told what to add" "$(grep -c 'ServerAliveInterval=30 to it' "$work/out")" "1"

[[ "$failures" -eq 0 ]] && echo "all passed"
exit $((failures > 0))
