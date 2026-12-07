#!/usr/bin/env bats
## Tests for test/coverage.sh (make coverage) and the trace hook it relies
## on at the top of src/utils.sh

load test_helper

bats_require_minimum_version 1.5.0

setup() {
  setup_sandbox
  cover="$PROJECT_ROOT/test/coverage.sh"
  hits="$PWD/hits  file.txt"
}

teardown() {
  teardown_sandbox
}

@test "the hook records functions run, leaving sil's output unchanged" {
  run --separate-stderr "$PROJECT_ROOT/sil" --version
  local plain="$output" plainErr="$stderr"
  _silCoverage="$hits" run --separate-stderr "$PROJECT_ROOT/sil" --version
  assert_success
  assert_equal "$output" "$plain"
  assert_equal "$stderr" "$plainErr"
  # Each traced process's filter may still be writing
  sleep 1
  run grep -c ':showVersion:' "$hits"
  assert_output --regexp '^[1-9]'
  # Each location once per process
  run bash -c "sort '$hits' | uniq -d | wc -l"
  assert_output "0"
}

@test "the hook is off without _silCoverage" {
  # Unset, in case this test itself runs under make coverage
  run --separate-stderr env -u _silCoverage \
    bash -c "source '$PROJECT_ROOT/src/utils.sh'; echo \"\$-\""
  assert_success
  refute_output --partial "x"
}

@test "the report counts functions entered and lists the rest" {
  printf '%s\n' \
    "$PROJECT_ROOT/src/help.sh:showVersion:10" \
    "$PROJECT_ROOT/src/help.sh:showVersion:11" \
    "/elsewhere/sil:main:3" \
    "$PROJECT_ROOT/test/x.bats:showHelp:5" > "$hits"
  run --separate-stderr "$cover" --report "$hits"
  assert_success
  assert_line --regexp '^src/help.sh +1 / 2 +2$'
  # Only sil's own files count: showHelp ran in a test file, not help.sh
  assert_output --partial $'  src/help.sh\n    showHelp (line '
  refute_line --partial "showVersion (line"
  # Awk functions inside a bash file aren't SIL's functions
  refute_line --partial "    start (line"
  assert_line --regexp '^Function coverage: 1 of [0-9]+ functions'
}
