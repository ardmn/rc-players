#!/usr/bin/env bash
# Shared simulator-boot handling for the macOS lanes. Source it; do not execute it.
#
# Booting the runner's simulator is the least reliable thing in this job, and it has now failed
# three times on three different scripts — the same wedged UDID each time. Each script had grown its
# own answer: one bounded the wait and retried, one bounded it and gave up, one bounded every call
# but never retried, and three did not bound anything at all. Which behaviour a step got therefore
# depended on which file it lived in, which is not a property anyone chose.
#
# So the behaviour lives here once. A step that boots a simulator calls `rc_await_boot`, and gets
# the deadline and the escalating retry whether or not anyone remembered to write them.

# Runs a command with a hard deadline, so a wedged `simctl` names itself quickly instead of sitting
# until the job's own ceiling with no output at all.
rc_run_bounded() {
  local seconds="$1"
  shift
  "$@" &
  local pid=$!
  local deadline=$((SECONDS + seconds))
  while kill -0 "$pid" > /dev/null 2>&1; do
    if [ "$SECONDS" -ge "$deadline" ]; then
      kill -9 "$pid" > /dev/null 2>&1 || true
      wait "$pid" > /dev/null 2>&1 || true
      echo "simulator command timed out after ${seconds}s: $*" >&2
      return 1
    fi
    sleep 1
  done
  wait "$pid"
}

# Captures the simulator's screen to a PNG, under a deadline sized from measured captures.
#
# The first capture after a launch took 4-187s across 35 hosted macos-26 jobs, almost all of it
# before `simctl` printed anything: slow, not wedged. A 120s deadline failed 5 of those jobs while
# the unbounded steps beside it passed at up to 187s; 300s covers that with room to spare.
rc_capture_screenshot() {
  local udid="$1"
  local path="$2"
  local timeout="${3:-300}"
  rc_run_bounded "$timeout" xcrun simctl io "$udid" screenshot "$path" > /dev/null
}

# Waits for a simulator to finish booting, and escalates once if it will not.
#
# The deadline stays — a boot that never completes must not eat the whole job — but a first failure
# erases and tries again rather than failing a run on a daemon that simply was not ready. The erase
# is deliberate: a simulator that hangs on first boot may be wedged in its own state, and these
# runners are ephemeral so there is nothing worth keeping.
#
# THE SECOND WAIT GETS ITS OWN, MUCH LARGER BUDGET, and that is not symmetry for its own sake. The
# first run of this helper failed exactly here: the retry fired, erased, re-booted, and then timed
# out at the same 120s — because an *erased* device's next boot is the slowest boot it will ever
# do, having to redo first-boot setup from nothing. Giving the hardest attempt the easiest
# attempt's budget made the escalation defeat itself, so a device that was merely slow was reported
# as one that would not boot at all.
#
# THE FIRST DEADLINE IS SIZED FROM MEASURED RE-BOOTS. At 120s it expired in all four
# accessibility-UI jobs we checked on hosted macos-26 runners, passing and failing alike, and the
# erased re-boots that followed took 182-232s. So a slow but healthy device was erased, and the
# tests then ran on a factory-fresh simulator still doing its first-boot work, where the
# accessibility audit once gave up with "Audit failed to complete in time". 300s covers the slowest
# erased re-boot measured there with room to spare (the first boot itself was never seen to finish,
# being cut at 120s), so only a device that is really wedged reaches the erase. Every caller of this
# helper gets the new default; the price is paid by a wedged device alone: up to 180s more before
# its erase.
rc_await_boot() {
  local udid="$1"
  local timeout="${2:-300}"
  # Deliberately generous: this covers a first boot after an erase, which is not the same operation
  # the first deadline measures.
  local erased_timeout="${3:-420}"
  local log
  log="$(mktemp)"

  if rc_run_bounded "$timeout" xcrun simctl bootstatus "$udid" -b > "$log" 2>&1; then
    rm -f "$log"
    return 0
  fi
  cat "$log" >&2
  echo "simulator $udid did not boot within ${timeout}s; erasing and retrying" >&2

  rc_run_bounded 120 xcrun simctl shutdown "$udid" > /dev/null 2>&1 || true
  rc_run_bounded 120 xcrun simctl erase "$udid" > /dev/null 2>&1 || true
  if ! rc_run_bounded 300 xcrun simctl boot "$udid" > "$log" 2>&1; then
    cat "$log" >&2
    rm -f "$log"
    echo "simulator $udid could not be booted after an erase; this is a runner failure" >&2
    return 1
  fi
  if ! rc_run_bounded "$erased_timeout" xcrun simctl bootstatus "$udid" -b > "$log" 2>&1; then
    cat "$log" >&2
    rm -f "$log"
    echo "simulator $udid did not boot within ${erased_timeout}s even after an erase;" \
      "this is a runner failure" >&2
    return 1
  fi
  rm -f "$log"
  # Said out loud so a recurring flake stays visible rather than being absorbed silently.
  echo "simulator $udid booted only on the second attempt, after an erase" >&2
}
