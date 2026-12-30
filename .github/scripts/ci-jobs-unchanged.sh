#!/usr/bin/env bash
# Succeeds when `ci.yml` is the same at two commits, apart from the jobs named.
#
#   ci-jobs-unchanged.sh BASE HEAD IGNORED_JOB...
#
# For the filters in `ci.yml`'s `apple-changes`. A new module adds its tasks to the Linux jobs'
# lists, and that is no reason to spend an hour of macOS runners on jobs the edit doesn't reach.
# Everything else in the file counts: the triggers, the filters, and any job not named here, so a
# new job counts until somebody says it doesn't. Comments between jobs don't count.
#
# Fails for anything it can't tell, which makes a filter run its jobs: a commit that can't be read,
# or an ignored job that HEAD doesn't have (renamed, probably).
set -euo pipefail

base="$1" head="$2"
shift 2
workflow=.github/workflows/ci.yml

# The workflow at commit $1, without the ignored jobs.
rest() {
  git show "$1:$workflow" | awk -v ignored=" ${*:2} " '
    /^jobs:/ { jobs = 1 }
    /^ ? ?#/ { next }
    /^[^ ]/ { skip = 0 }
    jobs && /^  [A-Za-z0-9_-]+:/ {
      name = $1
      sub(/:.*/, "", name)
      skip = index(ignored, " " name " ") > 0
    }
    !skip && NF
  '
}

for job in "$@"; do
  # Not `grep -q`, which can close the pipe early and fail `git show` under `pipefail`.
  git show "$head:$workflow" | grep -E "^  $job:" > /dev/null
done
before="$(rest "$base" "$@")"
after="$(rest "$head" "$@")"
[ -n "$before" ] && [ "$before" = "$after" ]
