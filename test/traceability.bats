#!/usr/bin/env bats
## Tests for test/traceability.sh (make trace), against the small project in
## test/data/trace, then against this one

load test_helper

# bats file_tags=TECH-02

bats_require_minimum_version 1.5.0

setup() {
  trace="$PROJECT_ROOT/test/traceability.sh"
  fixture="$PROJECT_ROOT/test/data/trace"
}

@test "requirement tags follow bats: file_tags carry on, test_tags don't" {
  run --separate-stderr "$trace" -r "$fixture"
  assert_success
  assert_line "| REQ-01 | First | 5 | one 4, web/test_two 1 |"
  assert_line "| REQ-02 | Second | 3 | one 1, web/test_two 2 |"
  assert_line "| one | 2 |"
}

@test "pytest marks on a module and a test both count" {
  run --separate-stderr "$trace" -r "$fixture"
  assert_line "| REQ-08 | Outcomes | 1 | web/test_two 1 |"
  assert_output --partial "8 tests (6 BATS, 2 browser), 2 without a requirement tag."
}

@test "untested and unknown requirements are gaps; exempt ones are not" {
  run --separate-stderr "$trace" -r "$fixture"
  assert_line "- Requirement UI-01 (Untested): no test is tagged with it"
  assert_line "- Tag REQ-99 at test/one.bats:26 is not a requirement in docs/requirements.md"
  assert_line "- REQ-03 - Not testable here"
  refute_line --partial "Requirement REQ-03"
}

@test "parameters count as named, but not in comments or as shell commands" {
  run --separate-stderr "$trace" -r "$fixture"
  assert_line "| COPY | 0 | CP (2) |"
  assert_line "| TAG | 0 | TAGS (2) |"
  assert_line "| SHRINK | 1 |  |"
}

@test "outcomes come from the REQ-08 tables" {
  run --separate-stderr "$trace" -r "$fixture"
  assert_line "| ADDED | success | 1 |"
  assert_line "| DUPE | success | 1 |"
  assert_line "| NOFILE | failure | 0 |"
  assert_line "| BADIMAGE | failure | 0 |"
}

@test "the summary and gaps go to STDERR" {
  run --separate-stderr "$trace" -r "$fixture"
  [[ "$stderr" == "8 tests (6 BATS, 2 browser)"* ]]
  [[ "$stderr" == *"  Outcome NOFILE (failure): no test names it"* ]]
}

@test "every requirement tag in this project's tests is a requirement" {
  run --separate-stderr "$trace"
  assert_success
  refute_output --partial "is not a requirement"
}

@test "this project's tags agree with bats --filter-tags" {
  run --separate-stderr "$trace"
  assert_line --regexp '^\| REQ-12 \| One run at a time \| [0-9]+ \|'
  local line
  line="$(grep '^| REQ-12 |' <<< "$output")"
  run "$PROJECT_ROOT/test/libs/bats-core/bin/bats" --count --filter-tags REQ-12 \
    "$PROJECT_ROOT/test"
  assert_success
  [[ "$line" == "| REQ-12 | One run at a time | $output |"* ]]
}
