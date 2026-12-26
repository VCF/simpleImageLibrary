#!/usr/bin/env bats
## Tests for test/quick.sh (make test-quick), which picks the test files for
## what has changed. It runs in a small repository of its own, with a
## stand-in for bats that prints its arguments

load test_helper

# bats file_tags=TECH-02

bats_require_minimum_version 1.5.0

setup() {
  setup_sandbox
  repo="$TEST_SANDBOX/a  repo"
  mkdir -p "$repo"/{src,docs,templates/web,test/web,test/libs/bats-core/bin}
  cd "$repo" || exit 1
  cp "$PROJECT_ROOT/test/quick.sh" test/
  printf '#!/usr/bin/env bash\n' > test/jobs.sh
  # shellcheck disable=SC2016  # expanded by the stand-in, not here
  printf '#!/usr/bin/env bash\necho "bats: $*"\nexit "${BATS_EXIT:-0}"\n' \
    > test/libs/bats-core/bin/bats
  chmod +x test/jobs.sh test/libs/bats-core/bin/bats
  touch src/{fields,tags,names,report,utils}.sh README.md docs/notes.md \
    templates/web/websil.js test/{fields,tags,names,manifest}.bats
  git init -q .
  git config user.name Tester
  git config user.email tester@example.com
  commit
}

teardown() {
  teardown_sandbox
}

# Commit everything in the test repository
commit() {
  git add -A
  git commit -qm "Test commit"
}

@test "quick: changed libraries select their own tests" {
  echo x >> src/tags.sh
  echo x >> src/fields.sh
  git add src/fields.sh
  run test/quick.sh list
  assert_success
  assert_output "test/audioFields.bats
test/fields.bats
test/tags.bats"
}

@test "quick: report.sh selects the manifest tests" {
  echo x >> src/report.sh
  run test/quick.sh list
  assert_output "test/manifest.bats"
}

@test "quick: a shared library or helper selects only the whole suite" {
  echo x >> src/tags.sh
  echo x >> src/utils.sh
  run test/quick.sh list
  assert_output "test/"
  git checkout -q .
  touch test/test_helper.bash
  run test/quick.sh list
  assert_output "test/"
}

@test "quick: a library without a test file selects the whole suite" {
  touch "src/brand new.sh"
  run test/quick.sh list
  assert_output "test/"
}

@test "quick: tools select their own tests, or the whole suite without any" {
  mkdir tools
  touch tools/names.sh
  run test/quick.sh list
  assert_output "test/names.bats"
  touch "tools/brand new.sh"
  run test/quick.sh list
  assert_output "test/"
}

@test "quick: test files select themselves, unless deleted" {
  echo x >> test/names.bats
  touch "test/new  one.bats"
  rm test/tags.bats
  run test/quick.sh list
  assert_output "test/names.bats
test/new  one.bats"
}

@test "quick: SINCE includes work already committed" {
  echo x >> src/names.sh
  commit
  run test/quick.sh list
  assert_output ""
  SINCE=HEAD~1 run test/quick.sh list
  assert_output "test/names.bats"
  SINCE=nope run test/quick.sh run
  assert_failure 1
  assert_output "quick.sh: no such commit: nope"
}

@test "quick: run passes the files to bats and returns its status" {
  echo x >> src/names.sh
  touch "test/new  one.bats"
  run test/quick.sh run
  assert_success
  assert_line "bats: test/names.bats test/new  one.bats"
  BATS_EXIT=1 run test/quick.sh run
  assert_failure 1
}

@test "quick: run with nothing to test says so and succeeds" {
  echo x >> docs/notes.md
  run test/quick.sh run
  assert_success
  assert_output "No BATS tests for what changed since the last commit"
}

@test "quick: a WebSIL change asks for the browser tests too" {
  echo x >> templates/web/websil.js
  BATS_EXIT=1 run test/quick.sh run
  assert_failure 1
  assert_line "bats: test/web.bats"
  assert_line "Web files changed: also run 'make webtest'"
}

@test "quick: every test file it names exists" {
  local name
  while read -r name; do
    assert_file_exists "$PROJECT_ROOT/test/$name.bats"
  done < <(sed -n -e "s/.*printf 'test\/%s.bats\\\\n' \([A-Za-z ]*\).*/\1/p" \
    -e 's/.*echo test\/\([A-Za-z]*\)\.bats.*/\1/p' \
    "$PROJECT_ROOT/test/quick.sh" | tr ' ' '\n' | sed '/^$/d')
}

@test "quick: an unknown mode shows usage" {
  run test/quick.sh nope
  assert_failure 2
  assert_output --partial "test/quick.sh list"
}
