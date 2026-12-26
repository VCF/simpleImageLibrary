#!/usr/bin/env bats
## Tests for test/coverage.sh (make coverage), the trace hook it relies on
## at the top of src/utils.sh, and test/bashCommands.awk

load test_helper

# bats file_tags=TECH-02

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
  # help.sh's commands are on lines 10 and 22
  assert_line --regexp '^src/help.sh +1 / 2 +1 / 2$'
  # Only sil's own files count: showHelp ran in a test file, not help.sh
  assert_output --partial $'  src/help.sh\n    showHelp (line '
  refute_line --partial "showVersion (line"
  # Awk functions inside a bash file aren't SIL's functions
  refute_line --partial "    start (line"
  assert_line --regexp '^Function coverage: 1 of [0-9]+ functions'
  assert_line --regexp '^Command coverage: 1 of [0-9]+ commands'
  assert_output --partial $'  src/help.sh\n           22: cat << \'EOF\''
}

@test "the report covers the scripts in tools" {
  printf '%s\n' "$PROJECT_ROOT/tools/auditDupes.sh:main:5000" > "$hits"
  run --separate-stderr "$cover" --report "$hits"
  assert_success
  assert_line --regexp '^tools/auditDupes.sh +1 / [0-9]+ +0 / [0-9]+$'
  refute_line --partial "    main (line"
}

@test "the command finder gives each command's lines, leaving out keywords" {
  local script="$PWD/a script.sh"
  cat > "$script" << 'SAMPLE'
function f {
    local a=1  # it's a comment
    if [[ $a == 1 ]]; then
        echo one \
            two
    elif [[ $a == 2 ]]; then
        echo "multi
line"
    else
        x="$(printf 'q' \
            | cat)"
    fi
    case "$a" in
        1) echo case1 ;;
        0) ;;
        2 | 3)
            arr=(
                x
            )
            ;;
    esac
    cat << 'EOT'
body $x " '
EOT
    printf '%s\n' "it's" # a ' quote
    echo $'a\'b'
    (
        echo sub
    ) | cat
    return 0
}
SAMPLE
  run --separate-stderr awk -f "$PROJECT_ROOT/test/bashCommands.awk" "$script"
  assert_success
  assert_equal "$(tr '\n' ',' <<< "$output")" \
    "2 2,3 3,4 5,6 6,7 8,10 11,13 13,14 14,17 19,22 22,25 25,26 26,28 28,30 30,"
}

@test "a command spanning lines is run if xtrace saw any of its lines" {
  # xtrace gives some such commands' last line, eg one with a multi-line
  # string; take the first in params.sh, and give only its last line
  local file="$PROJECT_ROOT/src/params.sh" first last
  read -r first last < <(awk -f "$PROJECT_ROOT/test/bashCommands.awk" "$file" |
    awk '$2 > $1 { print; exit }')
  printf '%s\n' "$file:x:$last" > "$hits"
  run --separate-stderr "$cover" --report "$hits"
  assert_success
  assert_line --regexp '^src/params.sh +0 / [0-9]+ +1 / [0-9]+$'
  refute_line --regexp "^ +${first}(-[0-9]+)?: "
}
