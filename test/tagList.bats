#!/usr/bin/env bats
## Tests for src/tagList.sh

# Each bats test runs in its own subshell, which is intended, and SIL_*
# parameters are read by the sourced code
# shellcheck disable=SC2030,SC2031,SC2034

load test_helper
bats_require_minimum_version 1.5.0

setup() {
  setup_sandbox
  myDir="$PROJECT_ROOT"
  source "$PROJECT_ROOT/src/utils.sh"
  srcLib "params"
  srcLib "tags"
  srcLib "library"
  SIL_LIBRARY="$TEST_SANDBOX/my lib"
  initLibrary "$SIL_LIBRARY" 2> /dev/null
  tags="$SIL_LIBRARY/tags"
  storeImage "$PROJECT_ROOT/test/data/images/plasma.png" hash
}

teardown() {
  teardown_sandbox
}

## Save the list however little changed, with every folder old enough to trust:
## one changed in the last seconds is read again anyway, hiding what is tested
settle() {
  _silTagListSave=0
  sleep 3.1
  tagListSearch stored > /dev/null
}

## Change a link in the list alone, so that whatever gives it back used the list
markList() {
  sed -i "s|L$hash.png/|LFromList.png/|g" "$(tagListFile)"
}

# bats file_tags=REQ-22
@test "tagListSearch lists links by the file they point to, whatever their name" {
  tagImage "$hash" "Big Animal/Dog"
  mkdir -p "$tags/Other"
  ln -s "../../images/${hash:0:2}/$hash.png" "$tags/Other/Rex.png"
  ln -s "../../images/00/0000000000000000000000000000000000000000.png" "$tags/Other/$hash.png"
  run tagListSearch files <<< "$hash.png"
  assert_line --partial "/tags/Big Animal/Dog/$hash.png"$'\t'
  assert_line --partial "/tags/Other/Rex.png"$'\t'"../../images/${hash:0:2}/$hash.png"
  assert_equal "${#lines[@]}" 2
  run tagListSearch stored
  assert_equal "${#lines[@]}" 3
}

@test "tagListSearch lists LINK and SEEALSO links, not files or the date tag" {
  tagImage "$hash" Animal/Dog
  _silToday=2026-01-01 dateTagImage "$hash" 2> /dev/null
  _silToday=2026-01-02 dateTagImage "$hash" 2> /dev/null
  linkTag "Dog -> Animal/Dog" 2> /dev/null
  seeAlsoTag "Wolf -> Animal/Dog" 2> /dev/null
  ## Told by its target, though named like a file
  ln -s "Animal/Dog" "$tags/Dog.jpg"
  run tagListSearch folders
  assert_line --partial "/tags/Dog"$'\t'
  assert_line --partial "/tags/Dog.jpg"$'\t'
  assert_line --partial "/tags/Wolf/See also - "
  assert_equal "${#lines[@]}" 3
}

@test "a folder that hasn't changed is taken from the list, not read" {
  tagImage "$hash" Meme
  settle
  markList
  run tagListSearch stored
  assert_output --partial "/tags/Meme/FromList.png"
}

@test "links added, removed, renamed or replaced by hand are all noticed" {
  local other="0000000000000000000000000000000000000000.png"
  tagImage "$hash" Added
  tagImage "$hash" Removed
  tagImage "$hash" Renamed
  tagImage "$hash" Replaced
  tagImage "$hash" Deep/Er/Est
  tagImage "$hash" Gone/Below
  settle
  ln -s "../../images/00/$other" "$tags/Added/$other"
  rm "$tags/Removed/$hash.png"
  mv "$tags/Renamed/$hash.png" "$tags/Renamed/Rex.png"
  ln -sfn "../../images/00/$other" "$tags/Replaced/$hash.png"
  mkdir "$tags/Deep/Er/New"
  ln -s "../../../../images/00/$other" "$tags/Deep/Er/New/$other"
  rm -r "$tags/Gone"
  tagListSearch stored | LC_ALL=C sort > got
  find "$(realpath "$tags")" -type l -printf '%p\t%l\n' | LC_ALL=C sort > want
  run diff want got
  assert_success
  refute_output
}

@test "folders that swap names are noticed" {
  tagImage "$hash" A/Below
  mkdir -p "$tags/B/Below"
  settle
  mv "$tags/A" "$tags/C"
  mv "$tags/B" "$tags/A"
  mv "$tags/C" "$tags/B"
  run tagListSearch stored
  assert_output --partial "/tags/B/Below/$hash.png"
  assert_equal "${#lines[@]}" 1
}

@test "a folder changed just before it is read isn't trusted next time" {
  tagImage "$hash" Meme
  _silTagListSave=0
  tagListSearch stored > /dev/null
  markList
  run tagListSearch stored
  assert_output --partial "/tags/Meme/$hash.png"
}

@test "a missing, damaged, cut short or foreign list is made again" {
  tagImage "$hash" Meme
  settle
  local list
  list="$(tagListFile)"
  markList
  cp -- "$list" good
  head -c -2 good > "$list"
  run tagListSearch stored
  assert_output --partial "/tags/Meme/$hash.png"
  sed 's/^SIL tag links 1/SIL tag links 9/' good > "$list"
  run tagListSearch stored
  assert_output --partial "/tags/Meme/$hash.png"
  echo garbage > "$list"
  run tagListSearch stored
  assert_output --partial "/tags/Meme/$hash.png"
  rm -r "$SIL_LIBRARY/.tmp"
  run tagListSearch stored
  assert_output --partial "/tags/Meme/$hash.png"
  assert_file_exists "$list"
}

@test "links are found though the list can't be saved" {
  tagImage "$hash" Meme
  rm -rf "$SIL_LIBRARY/.tmp"
  ## In the way of the folder, which works for root too
  : > "$SIL_LIBRARY/.tmp"
  run tagListSearch stored
  assert_success
  assert_output --partial "/tags/Meme/$hash.png"
  assert_equal "${#lines[@]}" 1
}

@test "many folders, read by several processes, are all listed" {
  local n
  for n in {1..60}; do
    mkdir -p "$tags/Many/$n/Below"
    ln -s "../../../../images/${hash:0:2}/$hash.png" "$tags/Many/$n/Below/$n.png"
  done
  run tagListSearch files <<< "$hash.png"
  assert_equal "${#lines[@]}" 60
  settle
  run tagListSearch files <<< "$hash.png"
  assert_equal "${#lines[@]}" 60
}

@test "names with newlines and tabs don't spoil the list for others" {
  tagImage "$hash" Meme
  mkdir "$tags/Odd"$'\n'"E"
  ln -s "nowhere" "$tags/Odd"$'\n'"E/x"$'\n\t'"y"
  settle
  run tagListSearch files <<< "$hash.png"
  assert_output --partial "/tags/Meme/$hash.png"
  assert_equal "${#lines[@]}" 1
}

@test "newer finds a folder changed since a file was, and no other" {
  tagImage "$hash" Animal/Dog
  touch -d '1 hour ago' old
  run tagListSearch newer old
  assert_success
  assert_output --partial "/tags"
  touch -d '1 minute' new
  run tagListSearch newer new
  assert_success
  refute_output
}

@test "with no tags folder, tagListSearch fails" {
  rm -r "$tags"
  run tagListSearch stored
  assert_failure
  refute_output
}

# bats test_tags=REQ-12
@test "a run left with an old list, as another machine changed tags, acts on what is there" {
  tagImage "$hash" Meme
  settle
  cp -- "$(tagListFile)" old
  ## Another machine, with its own copy of the list
  tagImage "$hash" Animal
  untagImage "$hash" Meme
  settle
  cp -- old "$(tagListFile)"
  removeImage "$hash"
  run find "$tags" -type l
  refute_output
}

# bats test_tags=REQ-09
@test "CHECK reports a list that differs from the links, and REBUILD makes it again" {
  tagImage "$hash" Meme
  dateTagImage "$hash" 2> /dev/null
  settle
  srcLib "maintain"
  run libraryCheck
  assert_success
  markList
  run libraryCheck
  assert_failure
  assert_output --partial "The list of tag links differs"
  libraryRebuild 2> /dev/null
  run libraryCheck
  assert_success
}

## Log what each find is given, by sil and all it runs
# shellcheck disable=SC2317,SC2329 # stands in for find in the code tested
find() {
  [[ -z "${FIND_LOG:-}" ]] || printf '%s\n' "$*" >> "$FIND_LOG"
  command find "$@"
}

# bats test_tags=REQ-11, REQ-14, REQ-16
@test "everyday operations never walk the whole of tags or images" {
  local sil="$PROJECT_ROOT/sil" lib="$SIL_LIBRARY" other
  local data="$PROJECT_ROOT/test/data/images"
  cp "$data/transparent.png" "$data/plasma.png" .
  export -f find
  export FIND_LOG="$TEST_SANDBOX/finds.txt"
  ## With a page, whose stamp asks at exit whether the library changed
  mkdir "$lib/web"
  "$sil" LIBRARY="$lib" CLEANTREE=on "TAG=Animal/Dog" transparent.png
  other="$(sha1sum transparent.png)"
  other="${other%% *}"
  "$sil" LIBRARY="$lib" CLEANTREE=on TAG=Animal,Meme "$other"
  "$sil" LIBRARY="$lib" NAME=Rex "$other"
  "$sil" LIBRARY="$lib" UNTAG=Meme "$other"
  "$sil" LIBRARY="$lib" REFETCH=on "$other"
  "$sil" LIBRARY="$lib" "UNTAG=*" "$other"
  printf 'MOVE %s -> %s\n%s\n' "$lib" "$TEST_SANDBOX/lib 2" "$other" > move.txt
  LIBRARY="" "$sil" LIBRARY="$TEST_SANDBOX/lib 2"
  "$sil" LIBRARY="$lib" move.txt
  "$sil" LIBRARY="$lib" REMOVE=on "$hash"
  run command find "$lib/images" "$lib/tags" -name '*.png'
  refute_output
  assert_file_exists "$FIND_LOG"
  run bash -c "grep -E '/(tags|images)( |\$)' '$FIND_LOG' | grep -v -e -maxdepth"
  refute_output
}
