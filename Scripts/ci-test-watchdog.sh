#!/bin/zsh
# Runs a command (CI runs `swift test`) with its stdout and stderr copied
# together to a log file and to stdout, and watches the log. When the log has
# not grown for --quiet seconds the run counts as hung (issue #421): every
# process under the command is sampled with /usr/bin/sample, twice with a pause
# between so the two rounds can be compared, the process list is saved beside
# the samples, an ::error:: line says where they are, and the processes are
# ended. Tested by Scripts/test-ci-test-watchdog.sh.
#
#   Scripts/ci-test-watchdog.sh [options] [--] command [arguments...]
#
#   --log FILE            the log (default: a temporary file, removed at the end)
#   --samples DIR         where the samples go, made only when the watchdog
#                         fires (default: $RUNNER_TEMP/test-hang-samples, or
#                         under $TMPDIR off CI)
#   --quiet SECONDS       silence that counts as a hang (default 300)
#   --sample-seconds N    length of each sample (default 10)
#   --sample-gap SECONDS  pause between the two rounds (default 20)
#   --grace SECONDS       how long the command gets to exit by itself once the
#                         processes under it are ended (default 15)
#   --poll SECONDS        how often the log's size is read (default 5)
#   --sampler PATH        the sampling tool (default /usr/bin/sample)
#
# Exit status: the command's, or the log copy's when the command succeeded and
# the copy failed (as bash's pipefail gives for `command | tee log`); 124 when
# the watchdog ended the run.
#
# Why 300 s: the longest silences in healthy CI runs were 137 s and 131 s
# (run 50332201131, a slow run on a 3-core runner) and 120 s (run 50404969047,
# which then went on printing before it froze); 300 s is more than twice the
# longest. The silences are long partly because `swift test` relays its test
# process's output through a buffer that holds back up to about 10 KB when
# its stdout is a pipe. Only a terminal would make that relay line-buffered,
# and a pseudo-terminal (`script`) changes what swift test prints (CRLF line
# ends, terminal progress), so it is not used. Instead the processes under the
# command are ended first: swift-test then writes out what it held back and
# exits by itself, so the log keeps the run's real last lines.
#
# The watchdog never fails a run that keeps printing: it acts only after
# --quiet seconds of silence, and the samples are taken while the command still
# runs. It counts as fired only if the command is still running after both
# rounds; a command that ends during the sampling keeps its own status. A
# missing or failing sampler, or a samples folder that can't be made, loses the
# samples and nothing else. If its work folder can't be made it runs the
# command unwatched.

set -u

usage() {
  print -u2 "usage: ${0:t} [--log FILE] [--samples DIR] [--quiet S] [--sample-seconds S]"
  print -u2 "       [--sample-gap S] [--grace S] [--poll S] [--sampler PATH] [--] command [arguments...]"
  exit 64
}

log=""
samples="${RUNNER_TEMP:-${TMPDIR:-/tmp}}/test-hang-samples"
quiet=300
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
for n in $quiet $sample_seconds $poll; do [[ $n == <1-> ]] || usage; done
for n in $sample_gap $grace; do [[ $n == <0-> ]] || usage; done
[[ -n $samples ]] || usage

# The status bash's pipefail gives: the last non-zero one.
pipeline_status() {
  local s result=0
  for s; do (( s )) && result=$s; done
  return $result
}

if ! work=$(mktemp -d -t ci-test-watchdog 2>/dev/null); then
  print -u2 "ci-test-watchdog: can't make a work folder; running without the watchdog."
  "$@" 2>&1 | tee "${log:-/dev/null}"
  pipeline_status $pipestatus
  exit
fi
[[ -n $log ]] || log=$work/output.log
main=$$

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
    print "ci-test-watchdog: $sampler is missing, so there are no samples." \
      | tee -a "$samples/sampler.log"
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

on_hang() {
  local top=$1 silent=$2
  local -a procs
  mkdir -p "$samples" 2>/dev/null || samples=$work
  print "ci-test-watchdog: no output for $silent s; sampling the processes under PID $top into $samples."
  procs=($(descendants $top))
  snapshot 1 $procs
  sleep $sample_gap
  procs=($(descendants $top))
  snapshot 2 $procs
  # Ended by itself during the sampling: its own status stands.
  kill -0 $top 2>/dev/null || return 0
  : > "$work/fired"
  print "::error::The test run went quiet (no output for $silent s), so the watchdog ended it. Thread samples of its processes, two rounds ${sample_gap} s apart, and the process list are in $samples."
  end_processes $top
}

watch_output() {
  local size last=-1 since=$SECONDS top=""
  while sleep $poll; do
    kill -0 $main 2>/dev/null || return 0
    size=$(/usr/bin/stat -f %z "$log" 2>/dev/null) || size=0
    if [[ $size != $last ]]; then
      last=$size
      since=$SECONDS
      continue
    fi
    (( SECONDS - since >= quiet )) || continue
    [[ -s $work/pid ]] && top=$(<"$work/pid")
    [[ -n $top ]] && kill -0 $top 2>/dev/null || return 0
    on_hang $top $(( SECONDS - since ))
    return 0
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
