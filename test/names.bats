#!/usr/bin/env bats
## Tests for src/names.sh (user-set image names)

# Each bats test runs in its own subshell, which is intended, and SIL_*
# parameters are read by the sourced code
# shellcheck disable=SC2030,SC2031,SC2034

load test_helper

setup() {
  setup_sandbox
  myDir="$PROJECT_ROOT"
  source "$PROJECT_ROOT/src/utils.sh"
  srcLib "maintain"
  srcLib "library"
  SIL_LIBRARY="$TEST_SANDBOX/lib"
  initLibrary "$SIL_LIBRARY" 2> /dev/null
  DATA="$PROJECT_ROOT/test/data/images"
  ## In hash order: trans (2f4f...) < anim (5a22...) < plasma (85b9...)
  storeImage "$DATA/transparent.png" trans
  storeImage "$DATA/animated.gif" anim
  storeImage "$DATA/plasma.png" plasma
}

teardown() {
  teardown_sandbox
}

## The names of an image's links, one per line, sorted
linkNames() {
  find lib/tags -type l -lname "*/$1.*" -printf '%P\n' | LC_ALL=C sort
}

# --- cleaning names ---------------------------------------------------
# bats file_tags=REQ-16

@test "cleanName keeps letters, digits, space and allowed punctuation" {
  cleanName "Dog in wildflower field" n
  assert_equal "$n" "Dog in wildflower field"
  cleanName "Crème Brûlée, v1.5 + 2=3 @50% ^_^ x-y" n
  assert_equal "$n" "Crème Brûlée, v1.5 + 2=3 @50% ^_^ x-y"
}

@test "cleanName removes disallowed characters with a warning" {
  run cleanName $'Bob\'s "dog" #1 $5 & *(x)`~/\\<>:|?!;[]{}\tend\a' n
  assert_success
  assert_output --partial "changed to 'Bobs dog 1 5 xend'"
  cleanName 'Ā漢 Dog' n 2> /dev/null
  assert_equal "$n" "Dog"
}

@test "cleanName tidies spaces and leading - and . quietly" {
  run cleanName "  Duck   in  a   Tuxedo  " n
  refute_output --partial "changed"
  cleanName "  Duck   in  a   Tuxedo  " n
  assert_equal "$n" "Duck in a Tuxedo"
  cleanName "-.- Hidden" n 2> /dev/null
  assert_equal "$n" "Hidden"
}

@test "cleanName gives an empty name for an empty or blank one" {
  n=x
  cleanName "" n
  assert_equal "$n" ""
  n=x
  cleanName "   " n
  assert_equal "$n" ""
}

@test "cleanName refuses names with nothing allowed in them" {
  run cleanName '"#$&*"' n
  assert_failure
  assert_output --partial "has no characters allowed in names"
}

@test "cleanName refuses Windows device names, whatever their case or suffix" {
  local name
  for name in CON nul Aux.thing com1 LPT9 "PRN .x"; do
    run cleanName "$name" n
    assert_failure
    assert_output --partial "Windows reserves"
  done
  cleanName "Console" n
  assert_equal "$n" "Console"
  cleanName "COM10" n
  assert_equal "$n" "COM10"
}

@test "cleanName refuses a hash-like name, and one too long" {
  run cleanName "$plasma" n
  assert_failure
  assert_output --partial "looks like an image hash"
  cleanName "${plasma:0:39}" n
  assert_equal "$n" "${plasma:0:39}"
  run cleanName "$(printf 'é%.0s' {1..101})" n
  assert_failure
  assert_output --partial "longer than 200 bytes (202)"
  cleanName "$(printf 'é%.0s' {1..100})" n
}

# --- the names file ---------------------------------------------------

@test "nameSet records names sorted by hash, under a header" {
  nameSet "$plasma" "Plasma"
  nameSet "$trans" "Clear"
  run nameOf "$plasma"
  assert_output "Plasma"
  run nameOf "$anim"
  assert_failure
  run grep -v '^#' lib/images/names.txt
  assert_output "$trans Clear
$plasma Plasma"
  run head -n 1 lib/images/names.txt
  assert_output --partial "REQ-16"
}

@test "nameSet with an empty name clears it" {
  nameSet "$plasma" "Plasma"
  nameSet "$plasma" ""
  run nameOf "$plasma"
  assert_failure
  run grep -c "$plasma" lib/images/names.txt
  assert_output 0
}

@test "the last of an image's repeated lines counts" {
  nameSet "$plasma" "First"
  printf '%s Second\n' "$plasma" >> lib/images/names.txt
  run nameOf "$plasma"
  assert_output "Second"
}

@test "new libraries merge the names file by union; older ones gain it" {
  grep -qx "images/names.txt merge=union" lib/.gitattributes
  grep -v names.txt lib/.gitattributes > x && mv x lib/.gitattributes
  nameSet "$plasma" "Plasma"
  run grep -c "images/names.txt merge=union" lib/.gitattributes
  assert_output 1
}

# --- link names -------------------------------------------------------

@test "naming an image renames all its links, date and Untagged included" {
  tagImage "$plasma" Animal/Dog
  dateTagImage "$plasma"
  markUntagged "$anim"
  nameSet "$plasma" "Rex"
  nameSet "$anim" "Spinner"
  run linkNames "$plasma"
  assert_line "Animal/Dog/Rex.png"
  assert_line --regexp "^Date/.*/Rex\.png$"
  assert_equal "${#lines[@]}" 2
  assert_link_exists lib/tags/Untagged/Spinner.gif
  run readlink lib/tags/Animal/Dog/Rex.png
  assert_output "../../../images/${plasma:0:2}/$plasma.png"
}

@test "a named image is tagged under its name" {
  nameSet "$plasma" "Rex"
  tagImage "$plasma" Pets
  assert_link_exists lib/tags/Pets/Rex.png
  tagImage "$plasma" Pets
  run linkNames "$plasma"
  assert_output "Pets/Rex.png"
}

@test "clearing a name gives the links their hash name again" {
  tagImage "$plasma" Pets
  nameSet "$plasma" "Rex"
  nameSet "$plasma" ""
  assert_link_exists "lib/tags/Pets/$plasma.png"
  assert_link_not_exists lib/tags/Pets/Rex.png
}

@test "shared names are numbered by hash order, in every tag" {
  tagImage "$plasma" Toys
  tagImage "$anim" Birds
  tagImage "$trans" Birds
  nameSet "$plasma" "Duck"
  nameSet "$anim" "Duck"
  nameSet "$trans" "duck"
  assert_link_exists "lib/tags/Birds/duck~1.png"
  assert_link_exists "lib/tags/Birds/Duck~2.gif"
  assert_link_exists "lib/tags/Toys/Duck~3.png"
  run readlink "lib/tags/Toys/Duck~3.png"
  assert_output --partial "$plasma.png"
}

@test "a name no longer shared loses its number; others are renumbered" {
  tagImage "$plasma" Toys
  tagImage "$anim" Birds
  tagImage "$trans" Birds
  nameSet "$plasma" "Duck"
  nameSet "$anim" "Duck"
  nameSet "$trans" "Duck"
  nameSet "$anim" ""
  assert_link_exists "lib/tags/Birds/Duck~1.png"
  assert_link_exists "lib/tags/Birds/$anim.gif"
  assert_link_exists "lib/tags/Toys/Duck~2.png"
  nameSet "$trans" "Goose"
  assert_link_exists lib/tags/Toys/Duck.png
  assert_link_exists lib/tags/Birds/Goose.png
}

@test "images swapping numbers in one folder keep their own links" {
  tagImage "$anim" Birds
  tagImage "$plasma" Birds
  nameSet "$anim" "Duck"
  nameSet "$plasma" "Duck"
  ## trans sorts first, so takes ~1 and pushes anim to ~2, plasma to ~3
  tagImage "$trans" Birds
  nameSet "$trans" "Duck"
  run readlink "lib/tags/Birds/Duck~1.png"
  assert_output --partial "$trans.png"
  run readlink "lib/tags/Birds/Duck~2.gif"
  assert_output --partial "$anim.gif"
  run readlink "lib/tags/Birds/Duck~3.png"
  assert_output --partial "$plasma.png"
  run find lib/tags -name '.sil-name.*'
  assert_output ""
}

@test "removing an image removes its name and renumbers the rest" {
  tagImage "$plasma" Toys
  tagImage "$anim" Birds
  nameSet "$plasma" "Duck"
  nameSet "$anim" "Duck"
  removeImage "$anim"
  run nameOf "$anim"
  assert_failure
  assert_link_exists lib/tags/Toys/Duck.png
}

# --- CHECK and REBUILD ------------------------------------------------

@test "CHECK reports misnamed links; REBUILD renames them" {
  tagImage "$plasma" Pets
  nameSet "$plasma" "Rex"
  mv lib/tags/Pets/Rex.png lib/tags/Pets/Wrong.png
  run libraryCheck
  assert_failure
  assert_output --partial "1 tag links aren't named after their images' names"
  assert_output --partial "tags/Pets/Wrong.png"
  run libraryRebuild
  assert_output --partial "Renamed 1 tag links"
  assert_link_exists lib/tags/Pets/Rex.png
}

@test "REBUILD finishes renames left aside by an interruption" {
  tagImage "$plasma" Pets
  nameSet "$plasma" "Rex"
  mv lib/tags/Pets/Rex.png "lib/tags/Pets/.sil-name.$plasma.png"
  libraryRebuild 2> /dev/null
  assert_link_exists lib/tags/Pets/Rex.png
}

@test "CHECK reports bad names lines; REBUILD drops names of missing images" {
  nameSet "$plasma" "Rex"
  {
    printf 'not a line\n'
    printf '%s Ghost\n' 0123456789abcdef0123456789abcdef01234567
    printf '%s Rex Two\n' "$plasma"
    printf '%s Bad*Name\n' "$anim"
  } >> lib/images/names.txt
  run libraryCheck
  assert_failure
  assert_output --partial "Malformed names line"
  assert_output --partial "Name recorded for an image that isn't stored"
  assert_output --partial "Image named more than once"
  assert_output --partial "characters not allowed in names"
  libraryRebuild 2> /dev/null
  run grep -v '^#' lib/images/names.txt
  assert_output "$anim Bad*Name
$plasma Rex Two"
}

@test "REBUILD moves a name to an edited image's new hash" {
  local file="lib/images/${plasma:0:2}/$plasma.png" new
  tagImage "$plasma" Pets
  nameSet "$plasma" "Rex"
  convert "$file" -rotate 180 "$file"
  new="$(sha1sum "$file" | cut -c1-40)"
  libraryRebuild 2> /dev/null
  run nameOf "$new"
  assert_output "Rex"
  run readlink lib/tags/Pets/Rex.png
  assert_output "../../images/${new:0:2}/$new.png"
  run libraryCheck
  assert_success
}

@test "namesRehash keeps a name the new hash already has" {
  nameSet "$plasma" "Old"
  nameSet "$anim" "Kept"
  printf '%s %s\n' "$plasma" "$anim" > map
  namesRehash map
  run nameOf "$anim"
  assert_output "Kept"
  run nameOf "$plasma"
  assert_failure
}
