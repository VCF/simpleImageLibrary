#!/usr/bin/env bats
## Tests for test/jobs.sh, which sizes parallel test runs, and the job
## count test/runTimed.sh keeps estimates apart by. Stand-in parallel,
## nproc and python3 commands, first on PATH, play the machine

load test_helper

# bats file_tags=TECH-02

bats_require_minimum_version 1.5.0

setup() {
  setup_sandbox
  jobs="$PROJECT_ROOT/test/jobs.sh"
  stubs="$TEST_SANDBOX/stub bin"
  mkdir -p "$stubs"
  PATH="$stubs:$PATH"
  unset JOBS
}

teardown() {
  teardown_sandbox
}

# Make a stand-in command that prints its text and exits with a status.
# Arguments:
#   $1 - Command name
#   $2 - Text to print
#   $3 - Exit status, default 0
stub() {
  printf '#!/usr/bin/env bash\nprintf "%%s\\n" "%s"\nexit %s\n' \
    "$2" "${3:-0}" > "$stubs/$1"
  chmod +x "$stubs/$1"
}

# Install stand-ins for a machine with both parallel runners and some cores.
# Arguments:
#   $1 - Core count
machine() {
  stub nproc "$1"
  stub parallel "GNU parallel 20231122"
  stub python3 ""
}

@test "jobs: BATS runs one job per core with GNU parallel" {
  machine 8
  run --separate-stderr "$jobs" flags bats
  assert_success
  assert_output "--jobs 8"
  [[ -z "$stderr" ]]
}

@test "jobs: make test-spaces runs BATS in parallel only within each file" {
  machine 8
  run --separate-stderr "$jobs" flags bats-spaces
  assert_output "--jobs 8 --no-parallelize-across-files"
  # bats refuses the second option without the first
  machine 1
  run --separate-stderr "$jobs" flags bats-spaces
  assert_output ""
}

@test "jobs: web runs half the cores, at most 4, with pytest-xdist" {
  machine 6
  run --separate-stderr "$jobs" flags web
  assert_output "-n 3"
  machine 32
  run --separate-stderr "$jobs" flags web
  assert_output "-n 4"
}

@test "jobs: one core runs serially, with no options" {
  machine 1
  run --separate-stderr "$jobs" flags bats
  assert_success
  assert_output ""
  [[ -z "$stderr" ]]
  run --separate-stderr "$jobs" count bats
  assert_output "1"
  run --separate-stderr "$jobs" count web
  assert_output "1"
}

@test "jobs: without GNU parallel BATS runs serially and says what to install" {
  machine 8
  stub parallel "parallel: moreutils" 1
  run --separate-stderr "$jobs" flags bats
  assert_success
  assert_output ""
  [[ "$stderr" == *"GNU parallel not found"*"apt install parallel"* ]]
  run --separate-stderr "$jobs" count bats
  assert_output "1"
}

@test "jobs: without pytest-xdist web runs serially and says what to install" {
  machine 8
  stub python3 "" 1
  run --separate-stderr "$jobs" flags web
  assert_success
  assert_output ""
  [[ "$stderr" == *"pytest-xdist not found"*"python3-pytest-xdist"* ]]
}

@test "jobs: JOBS overrides the core count, but not a missing runner" {
  machine 8
  JOBS=3 run --separate-stderr "$jobs" flags bats
  assert_output "--jobs 3"
  JOBS=1 run --separate-stderr "$jobs" flags web
  assert_output ""
  JOBS=junk run --separate-stderr "$jobs" count bats
  assert_output "8"
  stub python3 "" 1
  JOBS=3 run --separate-stderr "$jobs" count web
  assert_output "1"
}

@test "jobs: an unknown mode or suite shows usage" {
  run --separate-stderr "$jobs" flags nope
  assert_failure 2
  [[ "$stderr" == *"test/jobs.sh count <suite>"* ]]
  run --separate-stderr "$jobs"
  assert_failure 2
}

@test "runTimed: an estimate comes only from runs at the same job count" {
  machine 8
  local log="$TEST_SANDBOX/run times.tsv" count
  count="$("$PROJECT_ROOT/test/libs/bats-core/bin/bats" --count \
    "$PROJECT_ROOT/test")"
  # An old row without a job count is serial; the x8 run took 60s
  printf 'bats\t1\t6000\t%s\t0\n' "$count" > "$log"
  printf 'bats\t2\t60\t%s\t0\t8\n' "$count" >> "$log"
  printf 'bats\t3\t5\t%s\t130\t8\n' "$count" >> "$log"
  RUNTIMED_LOG="$log" run --separate-stderr \
    "$PROJECT_ROOT/test/runTimed.sh" eta bats
  assert_output --regexp "^ETA: .* \(~1m; bats ${count} tests x8\)$"
  JOBS=1 RUNTIMED_LOG="$log" run --separate-stderr \
    "$PROJECT_ROOT/test/runTimed.sh" eta bats
  assert_output --regexp "^ETA: .* \(~1h 40m; bats ${count} tests x1\)$"
  JOBS=4 RUNTIMED_LOG="$log" run --separate-stderr \
    "$PROJECT_ROOT/test/runTimed.sh" eta bats
  assert_output "ETA: unknown, no earlier run of bats x4"
}

@test "runTimed: a run logs the job count it ran with" {
  machine 8
  local log="$TEST_SANDBOX/run times.tsv"
  RUNTIMED_LOG="$log" JOBS=5 run --separate-stderr \
    "$PROJECT_ROOT/test/runTimed.sh" run bats true
  assert_success
  run awk -F'\t' '{ print $1, $5, $6 }' "$log"
  assert_output "bats 0 5"
}
