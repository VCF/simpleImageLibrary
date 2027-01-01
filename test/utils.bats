#!/usr/bin/env bats
## Tests for src/utils.sh

bats_require_minimum_version 1.5.0

load test_helper

setup() {
  myDir="$PROJECT_ROOT"
  source "$PROJECT_ROOT/src/utils.sh"
}

# bats test_tags=REQ-10
@test "relativePath: child, same, trailing slashes" {
  run relativePath /lib /lib/images/f1
  assert_output "images/f1"
  run relativePath /lib/ /lib/
  assert_output "."
}

# bats test_tags=REQ-10
@test "relativePath backs up for tag symlink targets" {
  run relativePath /lib/tags/Animal/Dog /lib/images/f1/d2/f1d2.jpg
  assert_output "../../../images/f1/d2/f1d2.jpg"
}

# bats test_tags=UI-02
@test "msgError halts with status 1" {
  run msgError "boom"
  assert_failure 1
  assert_output --partial "boom"
}

# bats test_tags=UI-02
@test "messages have their colors, and go to STDERR only" {
  local fn code
  while read -r fn code; do
    run --separate-stderr "$fn" "text"
    assert_equal "$output" ""
    [[ "$stderr" == *$'\033[1;'"$code"m* ]]
    [[ "$stderr" == *text* ]]
  done <<EOF
msgInfo $FgBlue
msgWarn $FgRed
msgNote $FgMagenta
msgError $BgYellow;$FgRed
msgDebug $BgCyan;$FgMagenta
EOF
}

# bats test_tags=UI-02
@test "msgError runs the halt hook once, with its message, before halting" {
  # shellcheck disable=SC2317 # called by msgError
  noteHalt() { echo "hook saw: $1 [${_silHaltHook}]"; }
  _silHaltHook=noteHalt
  run msgError "boom"
  assert_failure 1
  assert_output --partial "hook saw: boom []"
}

# bats test_tags=UI-01
@test "requireTool passes for present tools, halts with install hint" {
  requireTool bash bash "test"
  run requireTool no-such-tool-xyz some-pkg "do things"
  assert_failure
  assert_output --partial "sudo apt install some-pkg"
  assert_output --partial "do things"
}

# bats test_tags=TECH-01
@test "requirePerlModule passes for present modules, halts with install hint" {
  requirePerlModule Unicode::Normalize perl "test"
  run requirePerlModule No::Such::ModuleXyz some-pkg "do things"
  assert_failure
  assert_output --partial "Required perl module 'No::Such::ModuleXyz' is not installed"
  assert_output --partial "sudo apt install some-pkg"
}

# bats test_tags=TECH-01
@test "requirePythonModule passes for present modules, halts with install hint" {
  requirePythonModule sys python3 "test"
  run requirePythonModule no_such_module_xyz some-pkg "do things"
  assert_failure
  assert_output --partial "Required Python module 'no_such_module_xyz' is not installed"
  assert_output --partial "sudo apt install some-pkg"
  assert_output --partial "do things"
}

## Every package SIL asks for when a tool is missing is in the README's
## package table, with the command or module asked for, and the required
## ones in its apt install line (TECH-01)
# bats test_tags=TECH-01
@test "the README lists every package SIL asks for, with its commands" {
  local readme="$PROJECT_ROOT/README.md" tool pkg row apt found=0
  apt="$(grep -m 1 '^ *sudo apt install git ' "$readme")"
  while read -r tool pkg; do
    found=$(( found + 1 ))
    row="$(grep -F "| \`$pkg\` |" "$readme")" \
      || fail "package '$pkg' (for $tool) isn't in the README's package table"
    [[ "$row" == *"$tool"* ]] || fail "the README's row for '$pkg' doesn't name '$tool'"
    if [[ "$row" == *"| Required |" ]]; then
      [[ " $apt " == *" $pkg "* ]] || fail "required package '$pkg' isn't in the README's apt install line"
    fi
  done < <(grep -ohE 'require(Tool|PerlModule|PythonModule) [A-Za-z0-9:]+ [a-z0-9.+-]+' \
             "$PROJECT_ROOT/sil.sh" "$PROJECT_ROOT"/src/*.sh | awk '{print $2, $3}' | sort -u)
  (( found > 5 )) || fail "found only $found packages SIL asks for"
}

# bats test_tags=UI-01
@test "humanSize formats bytes" {
  run humanSize 500
  assert_output "500 B"
  run humanSize 1023
  assert_output "1023 B"
  run humanSize 1024
  assert_output "1.0 KB"
  run humanSize 512000
  assert_output "500.0 KB"
  run humanSize 1572864
  assert_output "1.5 MB"
  run humanSize 2199023255552
  assert_output "2.0 TB"
}

# bats test_tags=UI-01
@test "countOf and bitsDiffer are worded for the number" {
  run countOf 1 image
  assert_output "1 image"
  run countOf 0 image
  assert_output "0 images"
  run countOf 12 copy copies
  assert_output "12 copies"
  run countOf 1 "image is" "images are"
  assert_output "1 image is"
  run bitsDiffer 1
  assert_output "1 of 256 bits differs"
  run bitsDiffer 8
  assert_output "8 of 256 bits differ"
}

# bats test_tags=UI-01
@test "elapsedText gives seconds under a minute, then minutes to a tenth" {
  run elapsedText 0 400000
  assert_output "0 seconds"
  run elapsedText 0 1000000
  assert_output "1 second"
  run elapsedText 1000000 6400000
  assert_output "5 seconds"
  run elapsedText 0 59400000
  assert_output "59 seconds"
  run elapsedText 0 59600000
  assert_output "1.0 minutes"
  run elapsedText 0 498000000
  assert_output "8.3 minutes"
}

# bats test_tags=UI-01
@test "clockMark gives microseconds, and elapsedText measures from it" {
  local mark
  mark="$(clockMark)"
  assert_regex "$mark" '^[0-9]{16,}$'
  run elapsedText "$mark"
  assert_output "0 seconds"
}

# bats test_tags=UI-01
@test "msgStatus shows only on a terminal; the next message overwrites it" {
  _silStatusTty=0
  run msgStatus "Working"
  assert_output ""
  _silStatusTty=1
  run msgStatus "Working"
  assert_output --partial $'\r\033[K'
  assert_output --partial "Working"
  refute_output --partial $'\n'
  run msgInfo "Done"
  assert_output --regexp $'^\r\033\\[K'
}

# bats test_tags=REQ-05
@test "writeWhole writes all it is given, in one piece, or fails" {
  local dir="$BATS_TEST_TMPDIR"
  { echo "# header"; seq 1 50000; } > "$dir/want"
  echo "old content" > "$dir/got"
  { echo "# header"; seq 1 25000; sleep 0.2; seq 25001 50000; } | writeWhole "$dir/got"
  cmp "$dir/want" "$dir/got"
  run writeWhole "$dir/no such folder/got" < "$dir/want"
  assert_failure
}

# bats test_tags=REQ-10
@test "ensureFileLine adds a line once, after a final line with no newline" {
  local dir
  dir="$(mktemp -d)"
  printf 'first' > "$dir/f"
  ensureFileLine "$dir/f" "second"
  ensureFileLine "$dir/f" "second"
  ensureFileLine "$dir/new" "only"
  run cat "$dir/f" "$dir/new"
  assert_output "first
second
only"
  rm -rf "$dir"
}

# bats test_tags=REQ-11
@test "askChoice with HEADLESS asks nothing, as with no terminal" {
  SIL_HEADLESS=1
  run askChoice pick "Which?" one two
  assert_failure 1
  assert_output ""
}
