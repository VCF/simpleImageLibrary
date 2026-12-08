#!/usr/bin/env bash
## Run a test suite and log how long it took, so the next run's finish time
## can be estimated. Each suite (bats, web) has its own per-test rate.
##
## The estimate scales the last completed run of that suite, at the job
## count test/jobs.sh chooses now, by test count:
##   lastSeconds * currentTests / lastTests
## Runs at another job count are skipped, so changing it (installing GNU
## parallel or pytest-xdist, another machine, JOBS=) starts a new history.
##
## Usage:
##   test/runTimed.sh run <suite> <command...>  Estimate, run, log duration
##   test/runTimed.sh eta <suite>...            Estimate suites run together
## Suites are bats, bats-spaces (make test-spaces) and web
##
## The log is machine specific, so it is kept out of git:
##   test/.runTimes.tsv  suite, start (epoch), seconds, tests, exit status,
##                       jobs (missing in rows from before it, meaning 1)
## Set RUNTIMED_LOG to use another log file (for tests)

set -uo pipefail

timedRoot="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
timedLog="${RUNTIMED_LOG:-${timedRoot}/test/.runTimes.tsv}"

#######################################
# Count the tests a suite would run now.
# Arguments:
#   Suite name: bats, bats-spaces or web
# Outputs:
#   The test count to STDOUT, or nothing if it can't be counted
#######################################
function suiteTestCount {
  case "$1" in
    bats | bats-spaces)
      "${timedRoot}/test/libs/bats-core/bin/bats" --count "${timedRoot}/test/"
      ;;
    web)
      PYTHONDONTWRITEBYTECODE=1 python3 -m pytest -p no:cacheprovider \
        --collect-only -q "${timedRoot}/test/web" 2>/dev/null | grep -c '::'
      ;;
  esac
}

#######################################
# Estimate how many seconds a suite will take, from its last logged run at
# the same job count. Runs killed by a signal (status above 128) are
# skipped, as they stopped early.
# Arguments:
#   Suite name
#   Current test count
#   Job count
# Outputs:
#   Estimated seconds to STDOUT, or nothing if there is no usable run
#######################################
function suiteEstimate {
  [[ -s "$timedLog" && "$2" -gt 0 ]] || return 0
  awk -F'\t' -v suite="$1" -v now="$2" -v jobs="$3" '
    $1 == suite && $4 > 0 && $5 <= 128 && ($6 == "" ? 1 : $6) == jobs {
      secs = $3; tests = $4
    }
    END { if (tests) printf "%d\n", secs * now / tests + 0.5 }
  ' "$timedLog"
}

#######################################
# Format a number of seconds as "Xm" or "Xh Ym".
# Arguments:
#   Seconds
# Outputs:
#   The duration to STDOUT
#######################################
function formatDuration {
  local mins=$(( ($1 + 30) / 60 ))
  if (( mins >= 60 )); then
    printf '%dh %dm\n' $(( mins / 60 )) $(( mins % 60 ))
  else
    printf '%dm\n' "$mins"
  fi
}

#######################################
# Print the estimated finish time of one or more suites run at once.
# Concurrent suites share the machine, so their times are summed: a
# conservative estimate.
# Arguments:
#   Suite names
# Outputs:
#   "ETA: 6:32 AM (~25m; bats 633 tests x8)" to STDOUT, or a note that
#   there is no earlier run to go by
#######################################
function printEta {
  local suite count jobs est total=0 parts=() missing=()
  for suite in "$@"; do
    count="$(suiteTestCount "$suite")"
    jobs="$("${timedRoot}/test/jobs.sh" count "$suite")"
    est="$(suiteEstimate "$suite" "${count:-0}" "$jobs")"
    if [[ -n "$est" ]]; then
      total=$(( total + est ))
      parts+=("${suite} ${count} tests x${jobs}")
    else
      missing+=("${suite} x${jobs}")
    fi
  done
  if (( ${#parts[@]} )); then
    printf 'ETA: %s (~%s; %s)' \
      "$(date -d "@$(( $(date +%s) + total ))" '+%-I:%M %p')" \
      "$(formatDuration "$total")" "$(IFS=,; echo "${parts[*]}")"
    (( ${#missing[@]} )) && printf ' [no earlier run: %s]' \
      "$(IFS=,; echo "${missing[*]}")"
    printf '\n'
  else
    printf 'ETA: unknown, no earlier run of %s\n' "$(IFS=,; echo "${missing[*]}")"
  fi
}

#######################################
# Run a suite's command and append its duration to the log. The command
# should take its job options from `test/jobs.sh flags`, so the logged job
# count is the one it ran with.
# Arguments:
#   Suite name
#   Command and its arguments
# Outputs:
#   The estimate, then the command's output
# Returns:
#   The command's exit status
#######################################
function runSuite {
  local suite="$1" count jobs start status
  shift
  count="$(suiteTestCount "$suite")"
  jobs="$("${timedRoot}/test/jobs.sh" count "$suite")"
  printEta "$suite"
  start="$(date +%s)"
  "$@"
  status=$?
  printf '%s\t%s\t%s\t%s\t%s\t%s\n' "$suite" "$start" \
    "$(( $(date +%s) - start ))" "${count:-0}" "$status" "$jobs" >> "$timedLog"
  return "$status"
}

case "${1:-}" in
  run) shift; runSuite "$@" ;;
  eta) shift; printEta "$@" ;;
  *) grep '^##   test/runTimed' "$0" | cut -c4- >&2; exit 2 ;;
esac
