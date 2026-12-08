#!/usr/bin/env bash
## Choose how many tests a suite runs at once, from the cores this process
## may use (nproc honours CPU affinity and cgroup limits) and whether the
## package that runs tests in parallel is installed. Without it the suite
## runs one test at a time, with a note to STDERR saying what to install.
##
##   bats  GNU parallel (apt: parallel) drives `bats --jobs`. One job per
##         core: most of a test's time is spent in ImageMagick and ffmpeg
##   bats-spaces
##         As bats, for make test-spaces, but parallel only within each test
##         file: bats-core 1.13 hands GNU parallel its test list path
##         unquoted when spreading files across jobs, which fails when TMPDIR
##         has a space in it
##   web   pytest-xdist (apt: python3-pytest-xdist) drives `pytest -n`. Each
##         worker starts its own browser and web server, which weigh more
##         than a core, so half the cores, at most 4
##
## Usage:
##   test/jobs.sh count <suite>  The number of jobs, 1 meaning serial
##   test/jobs.sh flags <suite>  The runner's options for that many jobs, or
##                               nothing for serial; a note goes to STDERR
##                               if the package is missing
##
## Environment:
##   JOBS - use this many jobs instead (JOBS=1 runs serially), still only
##          when the package is installed

set -uo pipefail

#######################################
# Say whether a suite's parallel runner is installed. moreutils also has a
# `parallel`, which bats can't use, so GNU's is checked for by name.
# Arguments:
#   Suite name: bats, bats-spaces or web
# Returns:
#   0 if installed, 1 if not
#######################################
function hasRunner {
  case "$1" in
    bats | bats-spaces)
      parallel --version 2>/dev/null | grep -q '^GNU parallel' ;;
    web) python3 -c 'import xdist' &>/dev/null ;;
    *) return 1 ;;
  esac
}

#######################################
# Count the jobs a suite should run at once.
# Arguments:
#   Suite name: bats, bats-spaces or web
# Outputs:
#   The count to STDOUT, at least 1
#######################################
function jobCount {
  local cores jobs
  if ! hasRunner "$1"; then
    echo 1
    return 0
  fi
  if [[ "${JOBS:-}" =~ ^[1-9][0-9]*$ ]]; then
    echo "$JOBS"
    return 0
  fi
  cores="$(nproc 2>/dev/null)" || cores=1
  case "$1" in
    bats | bats-spaces) jobs="$cores" ;;
    web)
      jobs=$(( cores / 2 ))
      (( jobs > 4 )) && jobs=4
      ;;
  esac
  (( jobs < 1 )) && jobs=1
  echo "$jobs"
}

#######################################
# Print the runner options for a suite's job count, or a note to STDERR on
# what to install when it must run serially for want of the package.
# Arguments:
#   Suite name: bats, bats-spaces or web
# Outputs:
#   Options to STDOUT, such as "--jobs 8" or "-n 4"; nothing for serial
#######################################
function jobFlags {
  local jobs
  jobs="$(jobCount "$1")"
  if ! hasRunner "$1"; then
    case "$1" in
      bats | bats-spaces) echo "jobs.sh: GNU parallel not found," \
        "running tests serially (sudo apt install parallel)" >&2 ;;
      web) echo "jobs.sh: pytest-xdist not found, running tests serially" \
        "(sudo apt install python3-pytest-xdist)" >&2 ;;
    esac
    return 0
  fi
  (( jobs > 1 )) || return 0
  case "$1" in
    bats) echo "--jobs ${jobs}" ;;
    bats-spaces) echo "--jobs ${jobs} --no-parallelize-across-files" ;;
    web) echo "-n ${jobs}" ;;
  esac
}

case "${1:-}:${2:-}" in
  count:bats | count:bats-spaces | count:web) jobCount "$2" ;;
  flags:bats | flags:bats-spaces | flags:web) jobFlags "$2" ;;
  *) grep '^##   test/jobs' "$0" | cut -c4- >&2; exit 2 ;;
esac
