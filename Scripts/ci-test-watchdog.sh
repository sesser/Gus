#!/bin/zsh
# Runs a command (CI runs `swift test`) with its stdout and stderr copied
# together to a log file and to stdout, and watches the log. When the log has
# not grown for --quiet seconds the run may be hung (issue #421): every process
# under the command is sampled with /usr/bin/sample, twice with a pause between
# so the two rounds can be compared, and the process list is saved beside the
# samples. Then the log is read again. If it grew meanwhile, the run goes on
# (a ::warning:: line says so, the samples are kept, and the watch starts
# again). If it did not, an ::error:: line says where the samples are and the
# processes are ended. Tested by Scripts/test-ci-test-watchdog.sh.
#
#   Scripts/ci-test-watchdog.sh [options] [--] command [arguments...]
#
#   --log FILE            the log (default: a temporary file, removed at the end)
#   --samples DIR         where the samples go, made only when the log goes
#                         quiet (default: $RUNNER_TEMP/test-hang-samples, or
#                         under $TMPDIR off CI)
#   --quiet SECONDS       silence that counts as a hang (default 480)
#   --sample-seconds N    length of each sample (default 10)
#   --sample-gap SECONDS  pause between the two rounds (default 20)
#   --grace SECONDS       how long the command gets to exit by itself once the
#                         processes under it are ended (default 15)
#   --poll SECONDS        how often the log's size is read (default 5)
#   --sampler PATH        the sampling tool (default /usr/bin/sample)
#
# Exit status: 124 when the watchdog ended the run. Otherwise what bash's
# pipefail gives for `command 2>&1 | tee log`, the last non-zero status of the
# two: the command's, unless copying to the log failed.
#
# Why 480 s: the longest silence in a healthy run found in 28 Test-step logs on
# develop (2026-12-05 to 2026-12-18) is 219 s (run 49402871940, which passed);
# the next longest are 180 s and 153 s. 480 s is more than twice 219 s. The
# silences are long partly because `swift test` relays its test process's
# output through a buffer that holds back up to about 10 KB when its stdout is
# a pipe. Only a terminal would make that relay line-buffered, and a
# pseudo-terminal (`script`) changes what swift test prints (CRLF line ends,
# terminal progress), so it is not used. Instead the processes under the
# command are ended first: swift-test then writes out what it held back and
# exits by itself, so the log keeps the run's real last lines.
#
# A run is ended only when its log did not grow for --quiet seconds and then
# for the whole of the sampling as well. A command that ends during the
# sampling keeps its own status. A missing or failing sampler, or a samples
# folder that can't be made, loses the samples and nothing else. When there is
# no log it can watch (its work folder can't be made, or the log can't be
# written as a plain file) it runs the command unwatched, and it stops
# watching if the log can no longer be read.

set -u
me=${0:t}

usage() {
  print -u2 "usage: $me [--log FILE] [--samples DIR] [--quiet S] [--sample-seconds S]"
  print -u2 "       [--sample-gap S] [--grace S] [--poll S] [--sampler PATH] [--] command [arguments...]"
  exit 64
}

log=""
samples="${RUNNER_TEMP:-${TMPDIR:-/tmp}}/test-hang-samples"
quiet=480
sample_seconds=10
sample_gap=20
grace=15
poll=5
sampler=/usr/bin/sample
hang_status=124

while (( $# )); do
  case $1 in
    --log|--samples|--quiet|--sample-seconds|--sample-gap|--grace|--poll|--sampler)
      (( $# >= 2 )) || usage
      case $1 in
        --log) log=$2 ;;
        --samples) samples=$2 ;;
        --quiet) quiet=$2 ;;
        --sample-seconds) sample_seconds=$2 ;;
        --sample-gap) sample_gap=$2 ;;
        --grace) grace=$2 ;;
        --poll) poll=$2 ;;
        --sampler) sampler=$2 ;;
      esac
      shift 2 ;;
    --) shift; break ;;
    -*) usage ;;
    *) break ;;
  esac
done
(( $# )) || usage
for n in "$quiet" "$sample_seconds" "$poll"; do [[ $n == <1-> ]] || usage; done
for n in "$sample_gap" "$grace"; do [[ $n == <0-> ]] || usage; done
[[ -n $samples ]] || usage

# The status bash's pipefail gives: the last non-zero one.
pipeline_status() {
  local s result=0
  for s; do (( s )) && result=$s; done
  return $result
}

# The command as it ran before the watchdog, for when there is nothing to watch.
run_unwatched() {
  print -u2 "$me: $1; running without the watchdog."
  "${@:2}" 2>&1 | tee "${log:-/dev/null}"
  pipeline_status $pipestatus
}

if ! work=$(mktemp -d -t ci-test-watchdog 2>/dev/null); then
  run_unwatched "can't make a work folder" "$@"
  exit
fi
[[ -n $log ]] || log=$work/output.log
# The watch reads the log's size, so it must be a plain file this run writes.
if ! { : > "$log" } 2>/dev/null || [[ ! -f $log ]]; then
  run_unwatched "the log $log can't be written as a file" "$@"
  result=$?
  rm -rf "$work"
  exit $result
fi
main=$$

log_size() {
  /usr/bin/stat -f %z "$log" 2>/dev/null
}

# Prints the PID given and every process under it, from one process list.
descendants() {
  local root=$1 pid ppid
  local -A parent
  local -a found=($root) frontier=($root) next
  ps -A -o pid= -o ppid= | while read -r pid ppid; do parent[$pid]=$ppid; done
  while (( $#frontier )); do
    next=()
    for pid ppid in ${(kv)parent}; do
      (( ${frontier[(Ie)$ppid]} )) && next+=($pid)
    done
    found+=($next)
    frontier=($next)
  done
  print -l -- $found
}

# True while any of the PIDs given is alive.
alive() {
  local p
  for p; do kill -0 $p 2>/dev/null && return 0; done
  return 1
}

# wait_gone SECONDS PID...: true once none of them is alive.
wait_gone() {
  local n=$(( $1 * 10 ))
  shift
  while alive "$@"; do
    (( n-- > 0 )) || return 1
    sleep 0.1
  done
  return 0
}

# snapshot ROUND PID...: the process list, then a sample of each process, all
# at once so a round takes --sample-seconds whatever the number of processes.
snapshot() {
  local round=$1 pid name
  shift
  ps -o pid,ppid,pgid,stat,lstart,etime,time,%cpu,%mem,rss,args -p ${(j:,:)@} \
    > "$samples/ps-tree-$round.txt" 2>&1
  # Every process on the machine, without arguments (the artifact is public).
  ps -A -o pid,ppid,stat,etime,time,%cpu,rss,comm > "$samples/ps-all-$round.txt" 2>&1
  if [[ ! -x $sampler ]]; then
    print "$me: $sampler is missing, so there are no samples." \
      | tee -a "$samples/sampler.log"
    sleep $sample_seconds
    return
  fi
  local -a jobs=()
  for pid; do
    name=$(ps -o comm= -p $pid 2>/dev/null)
    name=${${name:t}//[^A-Za-z0-9._-]/_}
    "$sampler" $pid $sample_seconds -mayDie -file "$samples/sample-$round-$pid-${name:-gone}.txt" \
      >> "$samples/sampler.log" 2>&1 &
    jobs+=($!)
  done
  wait $jobs 2>/dev/null
}

# Ends the processes under the command, then the command if it hasn't exited
# by itself within --grace seconds, then kills whatever is left.
end_processes() {
  local top=$1 p
  local -a procs children
  procs=($(descendants $top))
  children=(${procs:#$top})
  (( $#children )) && kill -TERM $children 2>/dev/null
  wait_gone $grace $top || kill -TERM $top 2>/dev/null
  if ! wait_gone 5 $procs; then
    for p in $procs; do kill -0 $p 2>/dev/null && kill -KILL $p 2>/dev/null; done
  fi
}

# take_round PID KEPT: the next numbered round of process lists and samples of
# the processes under PID, or a wait as long as one when there is no folder.
take_round() {
  rounds=$(( rounds + 1 ))
  if (( $2 )); then
    snapshot $rounds $(descendants $1)
  else
    sleep $sample_seconds
  fi
}

# on_hang PID SILENT-SECONDS LOG-SIZE: samples the processes, then ends them
# if the log is still that size. Returns 0 when the run was ended or ended by
# itself, 1 when it printed again (watch on), 2 when the log can't be read.
rounds=0
on_hang() {
  local top=$1 silent=$2 size_then=$3 size_now first=$(( rounds + 1 )) kept=1
  mkdir -p "$samples" 2>/dev/null && [[ -d $samples && -w $samples ]] || kept=0
  if (( kept )); then
    print "$me: no output for $silent s; sampling the processes under PID $top into $samples."
  else
    print "$me: no output for $silent s, but $samples can't be made, so there will be no samples."
  fi
  take_round $top $kept
  sleep $sample_gap
  take_round $top $kept
  # Ended by itself during the sampling: its own status stands.
  kill -0 $top 2>/dev/null || return 0
  if ! size_now=$(log_size); then
    print -u2 "$me: can't read the log $log any more, so the run is left alone and no longer watched."
    return 2
  fi
  if [[ $size_now != $size_then ]]; then
    local where=""
    (( kept )) && where=" Samples from the quiet time (rounds $first and $rounds) are in $samples."
    print "::warning::The test run went quiet for $silent s, then printed again during the sampling, so it goes on.$where"
    return 1
  fi
  : > "$work/fired"
  if (( kept )); then
    print "::error::The test run went quiet (no output for $silent s), so the watchdog ended it. Thread samples of its processes, two rounds ${sample_gap} s apart (rounds $first and $rounds), and the process list are in $samples."
  else
    print "::error::The test run went quiet (no output for $silent s), so the watchdog ended it. No samples were kept: $samples could not be made."
  fi
  end_processes $top
  return 0
}

watch_output() {
  local size last=-1 since=$SECONDS top=""
  while sleep $poll; do
    kill -0 $main 2>/dev/null || return 0
    if ! size=$(log_size); then
      print -u2 "$me: can't read the log $log, so the run is no longer watched."
      return 0
    fi
    if [[ $size != $last ]]; then
      last=$size
      since=$SECONDS
      continue
    fi
    (( SECONDS - since >= quiet )) || continue
    [[ -s $work/pid ]] && top=$(<"$work/pid")
    [[ -n $top ]] && kill -0 $top 2>/dev/null || return 0
    on_hang $top $(( SECONDS - since )) $size
    (( $? == 1 )) || return 0
    last=$(log_size) || return 0
    since=$SECONDS
  done
}

watch_output &
watcher=$!

# The command runs as before, in the foreground of `command 2>&1 | tee log`;
# the shell in front only records its PID (exec keeps it) for the watcher.
/bin/sh -c 'echo $$ > "$1"; shift; exec "$@"' sh "$work/pid" "$@" 2>&1 | tee "$log"
pipeline_status $pipestatus
result=$?

if [[ -e $work/fired ]]; then
  wait $watcher 2>/dev/null
  result=$hang_status
else
  kill -TERM $(descendants $watcher) 2>/dev/null
  wait $watcher 2>/dev/null
fi
rm -rf "$work"
exit $result
