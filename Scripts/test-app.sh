#!/bin/zsh
# Runs scripted checks against the library app's bundle (issue #403): each
# scenario launches the bundle's executable on a scratch library with a
# --debug-script of `await` and `expect` commands and checks how it exits.
# The pre-push hook runs it after the tests.
#
#   Scripts/test-app.sh                 builds the bundle (Scripts/build-app.sh), then runs every scenario
#   Scripts/test-app.sh --bundle PATH   runs against that bundle, builds nothing
#   Scripts/test-app.sh --keep          keeps the temporary folder (logs, libraries) and says where
#   Scripts/test-app.sh NAME …          runs only those scenarios, in that order
#                                       (launch checks culling editor refusal export failedsave addfolder backup
#                                       sections)
#
# Every launch runs a copy of the bundle with its own bundle identifier (its
# preferences are deleted before and after) on a library made by photobench in
# a temporary folder, always with --library-root. Each scenario has a library
# and master files of its own, so none sees another's sidecars or edits and
# the order doesn't matter. Nothing is opened with `open`, so the app is never
# activated (its windows show, but don't take the keyboard). Every launch
# ignores the copy's saved window state (-ApplePersistenceIgnoreState YES):
# state can be left behind (QA saw launches restore it after the `checks`
# scenario; what leaves it is not known), and once a launch restored from it
# and opened no window, so every later launch of the copy hung the same way
# (#404, QA Q2). A launch still running after TEST_APP_LAUNCH_LIMIT seconds
# (default 120) is killed and fails. TEST_APP_PHOTOBENCH names a photobench to
# use instead of building one. Without a window server session (an SSH login),
# the app can't open its window: the run is skipped, with status 0.

set -u
zmodload zsh/datetime zsh/zselect

root=${0:A:h:h}
bundle=""
keep=0
only=()
while (( $# )); do
  case $1 in
    --bundle) [[ -n "${2:-}" ]] || { echo "test-app: --bundle needs a path" >&2; exit 64 }
              bundle=${2:A}; shift 2 ;;
    --keep) keep=1; shift ;;
    -h|--help) awk 'NR > 1 { if (!/^#/) exit; sub(/^# ?/, ""); print }' "$0"; exit 0 ;;
    -*) echo "test-app: unknown option $1" >&2; exit 64 ;;
    *) only+=("$1"); shift ;;
  esac
done
typeset -A described
described=(
  launch "launch, the grid lists the library"
  checks "a failed expect exits 1, a timed-out await 2, an unknown command 64"
  culling "rating, flag and label by key, undo, redo, kept after a relaunch"
  editor "an edit in the loupe, undo, redo, previews, kept after a relaunch"
  refusal "a library in use exits 75, a newer catalog 65"
  export "one photo exported to a folder"
  failedsave "a rating whose save fails goes back to the saved one, undo emptied, one warning"
  addfolder "a folder added without copying becomes a project, its files untouched, kept after a relaunch"
  backup "a copy before an update and one a week; a damaged catalog exits 66, a copy that can't be made 74"
  sections "the Adjust tab's section order: set, moved and restored, kept after a relaunch; Reorder Sections…"
)
scenarios=(launch checks culling editor refusal export failedsave addfolder backup sections)
for name in $only; do
  (( ${scenarios[(Ie)$name]} )) || { echo "test-app: no scenario $name (there are: $scenarios)" >&2; exit 64 }
done

# A GUI login session is "Aqua"; an SSH login's is "Background" or "StandardIO".
session=$(launchctl managername 2>/dev/null)
if [[ "$session" != Aqua ]]; then
  echo "test-app: skipped: no window server session here (launchctl managername: ${session:-nothing}), so the app can't open its window."
  exit 0
fi

setting() { sed -n -e "s/^[[:space:]]*$1[[:space:]]*=[[:space:]]*//p" "$root/Branding.xcconfig" | sed -e 's/[[:space:]]*$//' | tail -n 1 }
product=$(setting PRODUCT_NAME)
release_id=$(setting PRODUCT_BUNDLE_IDENTIFIER)
test_id="$release_id.apptest"
limit=${TEST_APP_LAUNCH_LIMIT:-120}

cd "$root" || exit 1
if [[ -z "$bundle" ]]; then
  echo "test-app: building the bundle (Scripts/build-app.sh)."
  build_log=$(mktemp -t test-app-build) || exit 1
  if ! Scripts/build-app.sh > "$build_log" 2>&1; then
    tail -n 30 "$build_log"
    rm -f "$build_log"
    echo "test-app: the bundle didn't build." >&2
    exit 1
  fi
  rm -f "$build_log"
  bundle="$root/build/$product.app"
fi
[[ -x "$bundle/Contents/MacOS/$product" ]] || { echo "test-app: no app at $bundle" >&2; exit 1 }
photobench=${TEST_APP_PHOTOBENCH:-}
if [[ -z "$photobench" ]]; then
  swift build --product photobench > /dev/null || { echo "test-app: photobench didn't build." >&2; exit 1 }
  photobench="$(swift build --show-bin-path)/photobench"
fi

# forget_window_state: removes the copy's saved window state where it can be
# found: where older systems keep it, and where AppKit writes it under
# -ApplePersistenceIgnoreState (the temporary folder). On macOS 27 the first
# is not in the home folder, which is why the launches ignore it instead.
forget_window_state() {
  rm -rf "$HOME/Library/Saved Application State/$test_id.savedState"
  rm -rf "${TMPDIR:-$(getconf DARWIN_USER_TEMP_DIR)}/$test_id.savedState"
}

work=$(mktemp -d -t test-app) || exit 1
launched=()
cleanup() {
  local pid
  for pid in $launched; do kill -KILL $pid 2>/dev/null; done
  # `defaults delete` leaves an empty file behind.
  defaults delete "$test_id" > /dev/null 2>&1
  rm -f "$HOME/Library/Preferences/$test_id.plist"
  forget_window_state
  if (( keep )); then echo "test-app: kept $work"; else rm -rf "$work"; fi
}
trap cleanup EXIT
trap 'exit 130' INT TERM

app="$work/App.app"
cp -R "$bundle" "$app" || exit 1
/usr/libexec/PlistBuddy -c "Set :CFBundleIdentifier $test_id" "$app/Contents/Info.plist" || exit 1
codesign --force --sign - "$app" > /dev/null 2>&1 || { echo "test-app: couldn't sign the copy." >&2; exit 1 }
exe="$app/Contents/MacOS/$product"
defaults delete "$test_id" > /dev/null 2>&1
forget_window_state

# The photos every scenario starts from: six JPEGs, never cataloged themselves.
"$photobench" generate --output "$work/photos" --jpeg 6 --dng 0 --heic 0 --jpeg-size 1200x800 > /dev/null ||
  { echo "test-app: photobench couldn't make the photos." >&2; exit 1 }

# fresh <name>: a library of its own at $work/<name> (one project of the six
# photos), on a copy of the photos of its own at $work/masters/<name>: culling
# writes sidecars beside its masters, which another library must not find.
fresh() {
  rm -rf "$work/$1" "$work/masters/$1"
  mkdir -p "$work/masters" && cp -R "$work/photos" "$work/masters/$1" &&
    "$photobench" import --library-root "$work/$1" --source "$work/masters/$1" --imageio > /dev/null ||
    { note "photobench couldn't make the library for $1"; return 1 }
}

failures=0
passed=0
pid=""

# start <log> <library> <script>: starts the app in the background; its id is in $pid.
# AppKit's option takes its value as the next argument; the app skips both.
start() {
  "$exe" -ApplePersistenceIgnoreState YES --library-root "$2" --debug-script "$3" > "$work/$1.out" 2> "$work/$1.err" &
  pid=$!
  launched+=($pid)
}

# finish <log> <want>: waits for $pid, at most $limit seconds; fails unless it exits <want>.
finish() {
  local log=$1 want=$2 began=$EPOCHREALTIME killed=0
  while kill -0 $pid 2>/dev/null; do
    if (( ! killed && EPOCHREALTIME - began > limit )); then
      kill -KILL $pid 2>/dev/null
      killed=1
      echo "  $log: still running after $limit s, killed" >> "$work/failure"
    fi
    zselect -t 5
  done
  wait $pid
  local rc=$?
  launched=(${launched:#$pid})
  if [[ "$rc" != "$want" ]]; then
    echo "  $log: exit $rc (want $want)" >> "$work/failure"
    # The system's sandbox notes are noise here.
    grep -v -e '^$' -e 'sandbox_extension_issue' "$work/$log.err" | tail -n 5 | sed 's/^/    /' >> "$work/failure"
    return 1
  fi
  return 0
}

# launch <log> <library> <want> <script>: one launch, run to its end.
launch() { start "$1" "$2" "$4"; finish "$1" "$3" }

# note <text>: a failed check of the suite's own, outside the app.
note() { echo "  $1" >> "$work/failure" }

# scenario <name>: runs scenario_<name> and reports it.
scenario() {
  local name=$1 description=${described[$1]} began=$EPOCHREALTIME
  : > "$work/failure"
  "scenario_$name"
  local seconds=$(printf '%.1f' $(( EPOCHREALTIME - began )))
  if [[ -s "$work/failure" ]]; then
    echo "FAIL $name: $description ($seconds s)"
    cat "$work/failure"
    failures=$((failures + 1))
  else
    echo "ok   $name: $description ($seconds s)"
    passed=$((passed + 1))
  fi
}

# (a) The launch path: the window opens on the library and the grid lists it.
scenario_launch() {
  fresh launch || return
  launch launch "$work/launch" 0 "await grid; expect items 6; expect library 6; expect projects 1; expect mode grid; quit"
}

# (a2) The checks check: each kind of failure ends the run with its status
# and says what failed. A script whose checks did nothing would exit 0.
scenario_checks() {
  fresh checks || return
  launch checks-expect "$work/checks" 1 "await grid; expect items 5; quit"
  grep -qF "debug-script: FAILED expect items: expected '5', actual '6'" "$work/checks-expect.err" ||
    note "a failed expect doesn't say what it expected and found"
  launch checks-await "$work/checks" 2 "await grid; await loupe 1; quit"
  grep -qF "debug-script: FAILED await loupe: not true after 1 s" "$work/checks-await.err" ||
    note "a timed-out await doesn't name its condition and limit"
  launch checks-unknown "$work/checks" 64 "await grid; wiat 1; quit"
  grep -qF "debug-script: FAILED unknown command 'wiat'" "$work/checks-unknown.err" ||
    note "an unknown command doesn't say so"
}

# (b) Culling through the grid's keys, undone and redone through the
# responder chain (one undo step per key), then kept by the catalog.
scenario_culling() {
  fresh culling || return
  launch culling "$work/culling" 0 "await grid; await keyboard; focus IMG_00002; expect focus IMG_00002; expect selection 1;
    key 3; expect rating IMG_00002 3; expect undo Set Rating;
    key p; expect flag IMG_00002 picked; expect undo Set Flag;
    key opt+2; expect label IMG_00002 2; expect undo Set Color Label;
    undo; expect label IMG_00002 0; expect flag IMG_00002 picked; expect redo Set Color Label;
    undo; expect flag IMG_00002 none; expect rating IMG_00002 3;
    redo; expect flag IMG_00002 picked; redo; expect label IMG_00002 2; expect redo -;
    expect rating IMG_00001 0; expect flag IMG_00001 none; await writes; quit" || return
  launch culling-relaunch "$work/culling" 0 "await grid; expect rating IMG_00002 3; expect flag IMG_00002 picked;
    expect label IMG_00002 2; expect rating IMG_00001 0; expect label IMG_00001 0; expect undo -; quit"
}

# (c) An edit in the loupe: its value, undo and redo, a preview of each
# state, and the saved value after a relaunch.
scenario_editor() {
  fresh editor || return
  launch editor "$work/editor" 0 "await grid; focus IMG_00003; loupe; await loupe; await render; expect adjust exposure 0;
    adjust exposure 0.5; await render; await writes; expect adjust exposure 0.5; expect undo Debug exposure; await loupe;
    expect preview yes;
    undo; await render; await writes; expect adjust exposure 0; expect undo -; await loupe; expect preview yes;
    redo; await render; await writes; expect adjust exposure 0.5; await loupe; expect preview yes; quit" || return
  launch editor-relaunch "$work/editor" 0 "await grid; focus IMG_00003; loupe; await loupe; await render;
    expect adjust exposure 0.5; expect preview yes; quit"
}

# (d) Refused launches: a library another copy has open (75, EX_TEMPFAIL),
# and a catalog a newer build migrated (65, EX_DATAERR), which stays unchanged.
scenario_refusal() {
  fresh refusal || return
  start refusal-holder "$work/refusal" "await grid; print items; await file $work/refusal-release 90; quit"
  local holder=$pid began=$EPOCHREALTIME
  until grep -q '^debug-script: items' "$work/refusal-holder.out" 2>/dev/null; do
    if ! kill -0 $holder 2>/dev/null || (( EPOCHREALTIME - began > 60 )); then
      note "the first copy never showed its library"
      break
    fi
    zselect -t 5
  done
  launch refusal-locked "$work/refusal" 75 "quit"
  grep -q "open in another process (process $holder)" "$work/refusal-locked.err" ||
    note "the refusal doesn't name the process holding the library ($holder)"
  : > "$work/refusal-release"
  pid=$holder
  finish refusal-holder 0

  fresh newer || return
  local catalog="$work/newer/Library/catalog.sqlite"
  sqlite3 "$catalog" "INSERT INTO grdb_migrations (identifier) VALUES ('v999-from-a-newer-build')" ||
    { note "couldn't mark the catalog as newer"; return }
  # Its content, not its bytes: opening a WAL database, GRDB creates and drops
  # a table (its issue 102), which leaves a free page behind.
  local before=$(sqlite3 "$catalog" .dump | shasum)
  launch refusal-newer "$work/newer" 65 "quit"
  grep -q "a newer version of the app changed its catalog" "$work/refusal-newer.err" ||
    note "the refusal doesn't say the catalog is newer"
  [[ "$(sqlite3 "$catalog" .dump | shasum)" == "$before" ]] || note "the newer catalog's content was changed"
}

# (e) Export of one photo to a folder: the file is written there.
scenario_export() {
  fresh export || return
  mkdir -p "$work/exported"
  launch export "$work/export" 0 "await grid; focus IMG_00004; export window; export set dest=$work/exported reveal=off;
    export run; await export; expect files $work/exported 1; expect file $work/exported/IMG_00004.jpg yes; quit"
}

# (f) A save that fails, as on a full disk (issue #399): the photo shows its
# saved rating again, undo and redo are empty, and Activity has one warning
# saying so; the next save lands, and is what a relaunch finds.
scenario_failedsave() {
  fresh failedsave || return
  launch failedsave "$work/failedsave" 0 "await grid; await keyboard; focus IMG_00002;
    key 3; await writes; expect rating IMG_00002 3; expect undo Set Rating;
    failwrites all; key 5; await writes; failwrites off;
    expect rating IMG_00002 3; expect undo -; expect redo -; print messages;
    key 4; await writes; expect rating IMG_00002 4; expect undo Set Rating; quit" || return
  local warnings=$(grep -cF "debug-script: message [Save Changes] warning The change couldn't be saved. Photos are back to their saved values, and Undo and Redo were cleared." "$work/failedsave.out")
  [[ "$warnings" == 1 ]] || note "Activity has $warnings warnings that the rating wasn't saved (want 1)"
  launch failedsave-relaunch "$work/failedsave" 0 "await grid; expect rating IMG_00002 4; expect undo -; quit"
}

# (g) Add Folder Without Copying (issue #404, L5): a folder of three new
# photos becomes a project of its own, selected, with one Activity message;
# its files are neither moved nor changed (referenced masters); a relaunch
# still lists it. Sidecar files the app may write beside them are left out
# of the comparison.
scenario_addfolder() {
  fresh addfolder || return
  "$photobench" generate --output "$work/more" --jpeg 3 --dng 0 --heic 0 --jpeg-size 640x480 > /dev/null ||
    { note "photobench couldn't make the folder to add"; return }
  local folder=(${(f)"$(print -l "$work"/more/*(/N))"})
  [[ ${#folder} == 1 ]] || { note "photobench made ${#folder} folders to add (want 1)"; return }
  local name=${folder[1]:t}
  folder_files() { (cd "$1" && find . -type f ! -name '*.xmp' | sort | xargs shasum) }
  local before=$(folder_files "$folder[1]")
  [[ $(print -r -- "$before" | wc -l) -eq 3 ]] || { note "the folder to add doesn't hold 3 files"; return }
  launch addfolder "$work/addfolder" 0 "await grid; expect projects 1; expect library 6;
    addfolder $folder[1]; await import; await grid; expect projects 2; expect library 9; expect items 3; print messages; quit" || return
  grep -qF "debug-script: message [Add Folder “$name”] Imported: 3. Already in the library: 0." "$work/addfolder.out" ||
    note "Activity doesn't say the folder's 3 photos were imported"
  [[ "$(folder_files "$folder[1]")" == "$before" ]] || note "the added folder's files changed"
  launch addfolder-relaunch "$work/addfolder" 0 "await grid; expect projects 2; expect library 9; quit"
}

# early <name>: a library at $work/<name> as the app's first version made it,
# so every later migration is pending.
early() {
  rm -rf "$work/$1"
  mkdir -p "$work/$1/Library" &&
    sqlite3 "$work/$1/Library/catalog.sqlite" < "$root/Scripts/test-app-v1-catalog.sql" &&
    [[ $(sqlite3 "$work/$1/Library/catalog.sqlite" 'PRAGMA journal_mode = WAL') == wal ]] ||
    { note "couldn't make the first version's library for $1"; return 1 }
}

# damage <catalog> <table>: overwrites the page the table begins on.
damage() {
  local size=$(sqlite3 "$1" "PRAGMA page_size")
  local page=$(sqlite3 "$1" "SELECT rootpage FROM sqlite_master WHERE name = '$2'")
  [[ -n "$page" && ! -s "$1-wal" ]] || { note "couldn't find the page of $2 to damage"; return 1 }
  # A page's worth and no more: an endless `tr < /dev/zero` never ends where SIGPIPE is ignored (the pre-push hook).
  head -c $size /dev/zero | tr '\0' '\245' | dd of="$1" bs=$size seek=$(( page - 1 )) count=1 iflag=fullblock conv=notrunc 2>/dev/null
}

# up_until <what> <command …>: with a launch waiting for $work/<its log>-release,
# waits until the command succeeds, then lets the launch quit.
up_until() {
  local log=$1 what=$2 began=$EPOCHREALTIME
  shift 2
  until "$@"; do
    if ! kill -0 $pid 2>/dev/null || (( EPOCHREALTIME - began > 60 )); then note "$log: $what"; break; fi
    zselect -t 5
  done
  : > "$work/$log-release"
  finish "$log" 0
}

# (h) Backup copies of the catalog (issue #395): one before an update, holding
# the catalog as it was; a weekly one while the library is open; none of a
# damaged catalog, which is refused with an update pending (66, EX_NOINPUT) and
# opens with a warning otherwise; and no update without a copy (74, EX_IOERR).
scenario_backup() {
  local copies catalog before
  early early || return
  catalog="$work/early/Library/catalog.sqlite"
  launch backup-update "$work/early" 0 "await grid; expect projects 1; expect items 0; quit"
  copies=("$work"/early/Library/Backups/*(DN))
  [[ ${#copies} == 1 && ${copies[1]} == *-before-update.sqlite ]] || note "Backups holds ${copies:t} (want one copy, before-update)"
  [[ $(sqlite3 "$copies[1]" "PRAGMA integrity_check; SELECT group_concat(identifier) FROM grdb_migrations; SELECT name FROM project") == $'ok\nv1\nEarly' ]] ||
    note "the copy isn't the catalog as it was before the update"
  (( $(sqlite3 "$catalog" "SELECT count(*) FROM grdb_migrations") > 1 )) || note "the catalog wasn't updated"

  fresh weekly || return
  start backup-weekly "$work/weekly" "await grid; expect items 6; await file $work/backup-weekly-release 90; quit"
  has_copy() { copies=("$work"/weekly/Library/Backups/*-weekly.sqlite(N)); (( ${#copies} == 1 )) }
  up_until backup-weekly "no weekly copy was made" has_copy
  [[ $(sqlite3 "$copies[1]" "PRAGMA integrity_check; SELECT count(*) FROM image") == $'ok\n6' ]] || note "the weekly copy isn't the library's catalog"

  # Damaged, and a week old copy: it opens, and says so without an alert.
  damage "$work/weekly/Library/catalog.sqlite" maskRaster || return
  touch -t 202001010000 "$copies[1]" && mv "$copies[1]" "${copies[1]:h}/catalog-2020-01-01-000000-weekly.sqlite" || return
  start backup-damaged "$work/weekly" "await grid; await file $work/backup-damaged-release 90; print messages; quit"
  up_until backup-damaged "nothing on standard error about the damage" grep -q "^Library check: the catalog at .* is damaged (" "$work/backup-damaged.err"
  grep -qF "message [Library Backup] warning The library's catalog is damaged, so no backup copy was made." "$work/backup-damaged.out" ||
    note "Activity doesn't warn of the damaged catalog"
  copies=("$work"/weekly/Library/Backups/*(DN))
  [[ ${copies:t} == catalog-2020-01-01-000000-weekly.sqlite ]] || note "the copies of a damaged catalog changed: ${copies:t}"

  early damaged || return
  catalog="$work/damaged/Library/catalog.sqlite"
  damage "$catalog" keyword || return
  before=$(shasum < "$catalog")
  launch backup-refused "$work/damaged" 66 "quit"
  grep -q "^Refusing to open the library at .*: its catalog is damaged (.*); 0 backup copies in .*Backups. Nothing was changed; quitting.$" "$work/backup-refused.err" ||
    note "the refusal doesn't say the catalog is damaged"
  [[ "$(shasum < "$catalog")" == "$before" && ! -e "$work/damaged/Library/Backups" ]] || note "the damaged library was changed"

  early nocopy || return
  mkdir "$work/nocopy/Library/Backups" && chmod 555 "$work/nocopy/Library/Backups"
  launch backup-nocopy "$work/nocopy" 74 "quit"
  chmod 755 "$work/nocopy/Library/Backups"
  grep -q "a backup copy could not be made before updating its catalog (Permission denied). Nothing was changed; quitting.$" "$work/backup-nocopy.err" ||
    note "the refusal doesn't say why there is no copy"
  [[ $(sqlite3 "$work/nocopy/Library/catalog.sqlite" "SELECT count(*) FROM grdb_migrations") == 1 ]] || note "the catalog was updated without a copy"
}

# (i) The Adjust tab's section order (issue #436): the tab and Settings ▸ Adjust
# show the default, then a chosen order, with the edit, Undo, a folded heading
# and a crop in use left alone; Move Down and Restore Defaults by click; the
# order kept for another library after a relaunch; and every photo heading's
# Reorder Sections…, which no video, Info or grid heading has.
scenario_sections() {
  fresh sections || return
  fresh sections-other || return
  local standard=presets,crop,spots,develop,tone,colorMixer,blackAndWhite,colorGrading,details,lens,masks,effects
  local chosen=effects,crop,spots,develop,tone,colorMixer,blackAndWhite,colorGrading,details,lens,masks,presets
  local moved=crop,effects,spots,develop,tone,colorMixer,blackAndWhite,colorGrading,details,lens,masks,presets
  local plain="Collapse All,Expand All"
  local menus="" name
  # Black & White, off until turned on, has Turn On above its group.
  for name in ${(s:,:)standard}; do
    local first=""
    [[ $name == blackAndWhite ]] && first="Turn On,-,"
    menus+="expect headingmenu $name $first$plain,-,Reorder Sections…; "
  done
  local open="await grid; focus IMG_00002; loupe; await loupe; inspector on; tab adjust; await render;"

  # The grid's Presets heading first: it has no Reorder Sections….
  launch sections "$work/sections" 0 "sectionorder restore; await grid; focus IMG_00002; inspector on; tab adjust; await sections presets;
    expect headingmenu presets $plain; $open $menus
    settings open; settings pane adjust; expect settings adjust; expect sectionorder $standard; expect settingsenabled -;
    expect sections $standard;
    heading press develop; expect headingstate develop folded; adjust crop begin; adjust exposure 0.5; await render; await writes;
    sectionorder set $chosen; expect sections $chosen; expect sectionorder $chosen; expect cropping yes;
    expect adjust exposure 0.5; expect undo Debug exposure; expect headingstate develop folded; expect headingstate tone open;
    settings select effects; expect settingsenabled Move Down,Restore Defaults; settings click Move Down;
    expect sections $moved; expect settingsrow effects; expect settingsenabled Move Up,Move Down,Restore Defaults;
    settings click Restore Defaults; expect sections $standard; expect sectionorder $standard;
    expect settingsenabled Move Up; expect settingsrow effects; expect settingsfocus list;
    expect cropping yes; adjust crop cancel; heading press develop; expect headingstate develop open;
    settings pane general; expect settings general; settings close; expect settings closed;
    contextmenu heading crop Reorder Sections…; await settings adjust; expect settings adjust;
    settings pane general; expect settings general;
    contextmenu heading masks Reorder Sections…; await settings adjust; expect settings adjust;
    settings close; sectionorder set $chosen; expect sections $chosen; await writes; quit" || return
  # AppKit's warning when many rows of the Settings list move at once.
  grep -qF "reentrant operation" "$work/sections.err" && note "the Settings list logs a reentrant operation"
  # Another library: the order is the app's.
  launch sections-relaunch "$work/sections-other" 0 "$open expect sections $chosen; expect sectionorder $chosen;
    sectionorder restore; expect sections $standard; quit" || return
  launch sections-restored "$work/sections-other" 0 "$open expect sections $standard; quit" || return
  launch sections-wrong "$work/sections-other" 1 "$open expect sections $chosen; quit"
  grep -qF "debug-script: FAILED expect sections:" "$work/sections-wrong.err" ||
    note "a wrong order doesn't fail the run"
  launch sections-wrong-pane "$work/sections-other" 1 "await grid; expect settings adjust; quit"
  grep -qF "debug-script: FAILED expect settings: expected 'adjust', actual 'closed'" "$work/sections-wrong-pane.err" ||
    note "a wrong Settings pane doesn't fail the run"

  "$photobench" generate --output "$work/clip" --jpeg 0 --dng 0 --heic 0 --videos 1 --video-seconds 1 > /dev/null &&
    "$photobench" import --library-root "$work/sections-video" --source "$work/clip" --imageio > /dev/null ||
    { note "photobench couldn't make the video library"; return }
  menus=""
  for name in presets Look Trim Audio; do menus+="expect headingmenu $name $plain; "; done
  local info=""
  for name in Keywords Metadata Contact; do info+="expect headingmenu $name $plain; "; done
  # `await loupe` is the photo loupe's: the video's waits for its headings.
  launch sections-video "$work/sections-video" 0 "await grid; focus 0; inspector on; tab adjust; await sections presets;
    expect headingmenu presets $plain; loupe; tab adjust; await sections presets,Look,Trim,Audio; $menus
    tab info; await sections Keywords,Metadata,Contact; $info quit"
}

began=$EPOCHREALTIME
echo "test-app: $bundle (as $test_id), library of 6 photos in $work"
for name in ${only:-$scenarios}; do scenario $name; done

# Nothing may outlive the suite: not a copy of the app, nor what it started.
for pid in $launched; do kill -0 $pid 2>/dev/null && { echo "FAIL a launch is still running ($pid)"; failures=$((failures + 1)) }; done
if pgrep -f "$exe" > /dev/null; then
  echo "FAIL a copy of the app is still running"
  failures=$((failures + 1))
fi

echo "test-app: $passed passed, $failures failed ($(printf '%.0f' $(( EPOCHREALTIME - began ))) s)"
(( failures == 0 ))
