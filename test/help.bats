#!/usr/bin/env bats
## Tests for src/help.sh and how sil.sh invokes it

load test_helper

setup() {
  setup_sandbox
  myDir="$PROJECT_ROOT"
  source "$PROJECT_ROOT/src/utils.sh"
  srcLib "params"
  srcLib "help"
}

teardown() {
  teardown_sandbox
}

# bats file_tags=REQ-01,UI-03
@test "sil shows help and succeeds with no arguments, -h and --help" {
  local args
  for args in "" "-h" "--help"; do
    # shellcheck disable=SC2086  # Empty args must expand to no argument
    run "$PROJECT_ROOT/sil" $args
    assert_success
    assert_output --partial "Usage:"
  done
}

@test "sil help is written to STDOUT, so that it can be piped" {
  # shellcheck disable=SC2016  # $0 is expanded by the inner shell
  run bash -c '"$0" --help 2> /dev/null' "$PROJECT_ROOT/sil"
  assert_success
  assert_output --partial "Usage:"
}

@test "sil --help anywhere shows help without acting on other arguments" {
  run "$PROJECT_ROOT/sil" LIBRARY=newlib TAG=Dog dog.jpg --help
  assert_success
  assert_output --partial "Usage:"
  assert_not_exists newlib
}

@test "sil treats ./-h as a file rather than a request for help" {
  run "$PROJECT_ROOT/sil" LIBRARY=lib ./-h
  assert_failure
  assert_output --partial "NOFILE"
  refute_output --partial "Usage:"
}

@test "sil shows its version and succeeds with -v, --version and VERSION" {
  local arg
  for arg in -v --version VERSION version; do
    run "$PROJECT_ROOT/sil" LIBRARY=newlib "$arg" dog.jpg
    assert_success
    assert_output --regexp '^SIL [0-9]+\.[0-9]+\.[0-9]+'
  done
  assert_not_exists newlib
}

@test "sil --help wins over --version" {
  run "$PROJECT_ROOT/sil" --version --help
  assert_success
  assert_output --partial "Usage:"
}

@test "sil treats ./VERSION as a file rather than a request for the version" {
  run "$PROJECT_ROOT/sil" LIBRARY=lib ./VERSION
  assert_failure
  assert_output --partial "NOFILE"
  refute_output --regexp '^SIL [0-9]'
}

@test "showVersion reads the commit git archive wrote into VERSION" {
  # A release archive: no .git, and VERSION filled in by export-subst
  myDir="$TEST_SANDBOX/sil 1.0.0"
  mkdir -p "$myDir"
  printf '1.0.0\nabc1234 2026-12-05\n' > "$myDir/VERSION"
  run showVersion
  assert_success
  assert_output "SIL 1.0.0 (abc1234, 2026-12-05)"
}

@test "showVersion outside a git clone, with VERSION not filled in, gives the release" {
  myDir="$TEST_SANDBOX/sil copy"
  mkdir -p "$myDir"
  # shellcheck disable=SC2016  # The placeholder is literal
  printf '1.0.0\n$Format:%%h %%cs$\n' > "$myDir/VERSION"
  run showVersion
  assert_success
  assert_output "SIL 1.0.0"
}

@test "showVersion in SIL's git clone gives its commit" {
  run showVersion
  assert_success
  assert_output --regexp "^SIL $(head -n 1 "$PROJECT_ROOT/VERSION") \([0-9a-f]{7,}, [0-9]{4}-[0-9]{2}-[0-9]{2}(, modified)?\)$"
}

@test "showHelp lists every parameter and alias" {
  local helpText name
  helpText="$(showHelp)"
  for name in "${!_silParamType[@]}" "${!_silParamAlias[@]}"; do
    grep -qw "$name" <<< "$helpText" || fail "$name is not in the help"
  done
}

@test "showHelp fits in 80 columns" {
  run bash -c "$(declare -f showHelp); showHelp | awk 'length > 80'"
  assert_success
  assert_output ""
}

@test "README parameter table lists every parameter and alias" {
  local name
  for name in "${!_silParamType[@]}"; do
    grep -q "^| \`$name\`" "$PROJECT_ROOT/README.md" \
      || fail "No README table row for $name"
  done
  for name in "${!_silParamAlias[@]}"; do
    grep -qE "^\| .*\`$name\`" "$PROJECT_ROOT/README.md" \
      || fail "Alias $name is not in the README table"
  done
}
