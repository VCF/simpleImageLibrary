#!/usr/bin/env bats
## Tests for src/pairs.sh, and for what keeps the pairs file in step

# Each bats test runs in its own subshell, which is intended, and SIL_*
# parameters are read by the sourced code
# shellcheck disable=SC2030,SC2031,SC2034

load test_helper

setup() {
  setup_sandbox
  myDir="$PROJECT_ROOT"
  source "$PROJECT_ROOT/src/utils.sh"
  srcLib "params"
  srcLib "ingest"
  srcLib "library"
  srcLib "maintain"
  resetParams
  SIL_LIBRARY="$TEST_SANDBOX/my  lib"
  initLibrary "$SIL_LIBRARY" 2> /dev/null
  PAIRS="$SIL_LIBRARY/images/dupePairs.txt"
  ## Hashes for tests that need no images. A and B are alike as numbers
  A="1e10000000000000000000000000000000000000"
  B="1e20000000000000000000000000000000000000"
  C="cccccccccccccccccccccccccccccccccccccccc"
}

teardown() {
  teardown_sandbox
}

## Store two small images, setting ONE and TWO to their hashes, the lower
## first
storeTwo() {
  local h
  convert -size 64x64 -seed 1 plasma:fractal "one  image.png"
  convert -size 64x64 -seed 2 plasma:fractal "two  image.png"
  processURI "one  image.png" 2> /dev/null
  ONE="$_silLastHash"
  processURI "two  image.png" 2> /dev/null
  TWO="$_silLastHash"
  if [[ "$ONE" > "$TWO" ]]; then
    h="$ONE"
    ONE="$TWO"
    TWO="$h"
  fi
}

## The lines of the pairs file that aren't comments
pairLines() {
  grep -v '^#' "$PAIRS"
}

# --- reading and writing ------------------------------------------------
# bats file_tags=REQ-20

@test "a library has no pairs file until a pair is recorded" {
  assert_not_exists "$PAIRS"
  run pairsList
  assert_success
  assert_output ""
  printf '%s %s PSNR 34.2\n' "$A" "$B" | pairsAdd
  run cat "$PAIRS"
  assert_line --index 0 --partial "# SIL pairs of similar images"
  run pairsList
  assert_output "$A $B PSNR 34.2"
}

@test "pairs are written lower hash first, with one decimal, sorted" {
  printf '%s\n' "$C $B FINGERPRINT 95.3125" "$B $A PSNR 34" "$C $A CROP 97.25" | pairsAdd
  run pairLines
  assert_output "$A $B PSNR 34.0
$A $C CROP 97.2
$B $C FINGERPRINT 95.3"
}

@test "hashes that look like equal numbers aren't taken as the same" {
  local x="1000000000000000000000000000000000000000"
  local y="1000000000000000000000000000000000000001"
  printf '%s\n' "$y $x PSNR 20.0" | pairsAdd
  run pairLines
  assert_output "$x $y PSNR 20.0"
}

@test "a pair keeps one line for each metric, with its highest score" {
  printf '%s %s PSNR 9.5\n' "$A" "$B" | pairsAdd
  printf '%s %s PSNR 34.2\n%s %s CROP 99\n' "$B" "$A" "$A" "$B" | pairsAdd
  printf '%s %s PSNR 20.0\n' "$A" "$B" | pairsAdd
  run pairLines
  assert_output "$A $B CROP 99.0
$A $B PSNR 34.2"
}

@test "an image is never paired with itself" {
  printf '%s %s PSNR 34.2\n' "$A" "$A" | pairsAdd
  run pairsList
  assert_output ""
}

@test "malformed lines are ignored, but kept until REBUILD; a last line with no end is read" {
  printf 'a slip\n%s %s PSNR 34.2' "$A" "$B" > "$PAIRS"
  printf '%s %s PSNR 20.0\n' "$A" "$C" | pairsAdd
  run pairsList
  assert_output "$A $B PSNR 34.2
$A $C PSNR 20.0"
  run pairLines
  assert_line "a slip"
}

@test "recording a pair already there leaves the file alone" {
  printf '%s %s PSNR 34.2\n' "$A" "$B" | pairsAdd
  touch -d 2020-01-01 "$PAIRS"
  printf '%s %s PSNR 34.2\n' "$B" "$A" | pairsAdd
  run date -r "$PAIRS" +%Y
  assert_output 2020
}

@test "pairsRemove forgets every pair of an image, and no other" {
  printf '%s\n' "$A $B PSNR 34.2" "$A $C PSNR 20.0" "$B $C PSNR 21.0" | pairsAdd
  pairsRemove "$A"
  run pairsList
  assert_output "$B $C PSNR 21.0"
}

@test "pairsRehash follows new hashes, merging repeats and dropping an image paired with itself" {
  local new="0000000000000000000000000000000000000abc"
  printf '%s\n' "$A $B PSNR 34.2" "$A $C PSNR 20.0" "$B $C PSNR 21.0" | pairsAdd
  printf '%s %s\n' "$C" "$new" > "my map"
  pairsRehash "my map"
  run pairsList
  assert_output "$new $A PSNR 20.0
$new $B PSNR 21.0
$A $B PSNR 34.2"
  printf '%s %s\n' "$B" "$A" > "my map"
  pairsRehash "my map"
  run pairsList
  assert_output "$new $A PSNR 21.0"
}

# bats test_tags=REQ-13
@test "the pairs file follows SHARED" {
  printf '%s %s PSNR 34.2\n' "$A" "$B" | pairsAdd
  run stat -c %a "$PAIRS"
  assert_output 600
  SIL_SHARED=1
  printf '%s %s PSNR 34.2\n' "$A" "$C" | pairsAdd
  run stat -c %a "$PAIRS"
  assert_output 644
}

# --- git (REQ-10) -------------------------------------------------------
# bats file_tags=REQ-20,REQ-10

@test "an older library's .gitattributes gets the union merge line once, with its first pair" {
  sed -i '/dupePairs/d' "$SIL_LIBRARY/.gitattributes"
  printf '%s %s PSNR 34.2\n' "$A" "$B" | pairsAdd
  printf '%s %s PSNR 34.2\n' "$A" "$C" | pairsAdd
  run grep -cx "images/dupePairs.txt merge=union" "$SIL_LIBRARY/.gitattributes"
  assert_output 1
}

@test "two clones that each record pairs merge, one with an older score" {
  local lib="$SIL_LIBRARY"
  testGit() { git -c user.name=Test -c user.email=test@example.invalid "$@"; }
  storeTwo
  printf '%s %s PSNR 20.0\n' "$ONE" "$TWO" | pairsAdd
  testGit init -q "$lib"
  testGit -C "$lib" add -A
  testGit -C "$lib" commit -q -m start
  testGit clone -q "$lib" "my  clone"
  printf '%s %s PSNR 30.0\n' "$ONE" "$TWO" | pairsAdd
  testGit -C "$lib" commit -q -a -m higher
  SIL_LIBRARY="$TEST_SANDBOX/my  clone"
  printf '%s %s CROP 97.0\n' "$ONE" "$TWO" | pairsAdd
  testGit -C "my  clone" commit -q -a -m crop
  testGit -C "my  clone" pull -q --no-rebase --no-edit
  run pairsList
  assert_output "$ONE $TWO CROP 97.0
$ONE $TWO PSNR 30.0"
  run libraryCheck
  assert_success
}

# --- loading (REQ-05) ---------------------------------------------------
# bats file_tags=REQ-20,REQ-05

## Make two unrelated pictures with alike fingerprints, and load the first.
## Sets EXPECTED to the line their pair should have
loadPale() {
  local bits
  convert -size 320x240 gradient:white-gray80 "pale  sky.png"
  convert -size 640x480 gradient:gray20-black "night  sky.png"
  PALE="$(fileHash "pale  sky.png")"
  NIGHT="$(fileHash "night  sky.png")"
  processURI "pale  sky.png" 2> /dev/null
  bits="$(indexMatch "$(imageFingerprint "night  sky.png")" 90 | cut -d ' ' -f 1)"
  EXPECTED="$(printf '%s\n' "$PALE" "$NIGHT" | LC_ALL=C sort | tr '\n' ' ')FINGERPRINT $(
    awk -v b="$bits" 'BEGIN { printf "%.1f", 100 - b * 100 / 256 }')"
}

@test "an image stored despite a similar fingerprint is recorded as a pair, tagged or not" {
  loadPale
  assert_not_exists "$PAIRS"
  SIL_DUPETAG=""
  run processURI "night  sky.png"
  assert_success
  run pairLines
  assert_output "$EXPECTED"
  run libraryCheck
  assert_success
  ## Its next load is a DUPE, and another image has no pair
  processURI "night  sky.png" 2> /dev/null
  processURI "$PROJECT_ROOT/test/data/images/plasma.png" 2> /dev/null
  run pairLines
  assert_output "$EXPECTED"
}

@test "with DUPEPSNR=0 no pair is recorded" {
  loadPale
  SIL_DUPEPSNR=0
  processURI "night  sky.png" 2> /dev/null
  assert_not_exists "$PAIRS"
}

@test "each candidate is paired with its own score, but one whose file is missing isn't" {
  local gone unread
  loadPale
  convert -size 320x240 gradient:white-gray70 "gone  sky.png"
  convert -size 320x240 gradient:white-gray75 "unread  sky.png"
  storeImage "gone  sky.png" gone
  storeImage "unread  sky.png" unread
  rm "$(storedImagePath "$gone" png)"
  echo damaged > "$(storedImagePath "$unread" png)"
  # shellcheck disable=SC2317 # stand-in, called by ingestFile
  indexMatch() { printf '%s\n' "0 $gone" "8 $PALE" "16 $unread"; }
  run processURI "night  sky.png"
  assert_output --partial "[ADDED]"
  run pairsList
  assert_equal "${#lines[@]}" 2
  assert_line --regexp "$PALE.* FINGERPRINT 96\.9$"
  assert_line --regexp "$unread.* FINGERPRINT 93\.8$"
}

@test "a pair that can't be recorded gives a warning, and the load goes on" {
  loadPale
  # shellcheck disable=SC2317 # stand-in, called by recordDoubts
  pairsWrite() { return 1; }
  run processURI "night  sky.png"
  assert_success
  assert_output --partial "[!] Could not record similar images as pairs"
  assert_exists "$(storedImagePath "$NIGHT" png)"
}

# bats test_tags=REQ-14
@test "COPY and MOVE record the pair in the target, and MOVE drops the source's" {
  local mode to
  loadPale
  for mode in COPY MOVE; do
    to="to  $mode"
    rm -rf "from  here"
    "$PROJECT_ROOT/sil" LIBRARY="from  here" "night  sky.png" 2> /dev/null
    "$PROJECT_ROOT/sil" LIBRARY="$to" "pale  sky.png" 2> /dev/null
    printf '%s %s PSNR 30.0\n' "$NIGHT" "$C" > "from  here/images/dupePairs.txt"
    printf '%s from  here -> %s\n%s\n' "$mode" "$to" "$NIGHT" > "my list.txt"
    run "$PROJECT_ROOT/sil" "my list.txt"
    assert_success
    run grep -v '^#' "$to/images/dupePairs.txt"
    assert_output "$EXPECTED"
    run grep -c "$NIGHT" "from  here/images/dupePairs.txt"
    [[ "$mode" == COPY ]] && assert_output 1
    [[ "$mode" == COPY ]] || assert_output 0
  done
}

# --- removed and changed images -----------------------------------------
# bats file_tags=REQ-20

# bats test_tags=REQ-11
@test "REMOVE forgets an image's pairs, and the other image keeps its DUPETAG" {
  loadPale
  processURI "night  sky.png" 2> /dev/null
  SIL_REMOVE=1
  run processURI "$NIGHT"
  assert_output --partial "[REMOVED]"
  run pairsList
  assert_output ""
  assert_link_exists "$SIL_LIBRARY/tags/Check - Potential Duplicates/$PALE.png"
  SIL_REMOVE=""
  run libraryCheck
  assert_success
}

# bats test_tags=REQ-05
@test "a pair follows an image replaced by KEEPLARGER, or by REFETCH" {
  local new
  storeTwo
  printf '%s %s PSNR 30.0\n' "$ONE" "$TWO" | pairsAdd
  convert "one  image.png" -resize 200% "big  image.png"
  SIL_KEEPLARGER=1
  processURI "big  image.png" 2> /dev/null
  assert_equal "$_silLastOutcome" UPGRADED
  new="$_silLastHash"
  run pairsList
  assert_output --partial "$new"
  assert_output --partial " PSNR 30.0"
  SIL_KEEPLARGER=""
  SIL_REFETCH=1
  convert "big  image.png" -quality 95 "big  image.jpg"
  mv "big  image.jpg" "big  image.png"
  processURI "big  image.png" 2> /dev/null
  assert_equal "$_silLastOutcome" REFETCHED
  refute [ "$_silLastHash" = "$new" ]
  run pairsList
  assert_output --partial "$_silLastHash"
  refute_output --partial "$new"
  run libraryCheck
  assert_success
}

# --- CHECK and REBUILD (REQ-09) -----------------------------------------
# bats file_tags=REQ-20,REQ-09

@test "CHECK reports malformed pairs and images not stored, but not repeats" {
  storeTwo
  printf '%s\n' "$ONE $TWO PSNR 30.0" "$ONE $TWO PSNR 20.0" "$TWO $ONE PSNR 20.0" "" > "$PAIRS"
  run libraryCheck
  assert_success
  printf '%s\n' "a slip" "$ONE $ONE PSNR 30.0" "$ONE $TWO GUESS 30.0" "$ONE $C PSNR 30.0" >> "$PAIRS"
  cp "$PAIRS" before.txt
  run libraryCheck
  assert_failure
  assert_line --partial "Malformed pairs line 5: a slip"
  assert_line --partial "Malformed pairs line 6: $ONE $ONE"
  assert_line --partial "Malformed pairs line 7: $ONE $TWO GUESS"
  assert_line --partial "Pair recorded with an image that isn't stored: $ONE $C"
  assert_output --partial "4 problem(s) found"
  assert_files_equal before.txt "$PAIRS"
}

@test "REBUILD tidies the pairs file, and adds an older library's merge line" {
  storeTwo
  sed -i '/dupePairs/d' "$SIL_LIBRARY/.gitattributes"
  printf '%s\n' "a slip" "$TWO $ONE PSNR 30" "$ONE $TWO PSNR 20.0" "$ONE $C PSNR 30.0" > "$PAIRS"
  run libraryRebuild
  assert_success
  assert_output --partial "Removed 1 pairs with an image no longer stored"
  assert_output --partial "Removed 1 malformed lines"
  run pairLines
  assert_output "$ONE $TWO PSNR 30.0"
  grep -qx "images/dupePairs.txt merge=union" "$SIL_LIBRARY/.gitattributes"
  run libraryCheck
  assert_success
}

@test "REBUILD makes no pairs file, and keeps one whose pairs have all gone" {
  storeTwo
  libraryRebuild 2> /dev/null
  assert_not_exists "$PAIRS"
  printf '%s %s PSNR 30.0\n' "$ONE" "$C" > "$PAIRS"
  libraryRebuild 2> /dev/null
  run pairsList
  assert_output ""
  assert_exists "$PAIRS"
}

@test "REBUILD keeps the pairs of an image edited after storage" {
  local file new
  storeTwo
  printf '%s %s PSNR 30.0\n' "$ONE" "$TWO" | pairsAdd
  file="$(storedImagePath "$ONE" png)"
  convert "$file" -rotate 90 "$file"
  new="$(sha1sum "$file" | cut -c1-40)"
  libraryRebuild 2> /dev/null
  run pairsList
  assert_output "$(printf '%s\n' "$new" "$TWO" | LC_ALL=C sort | tr '\n' ' ')PSNR 30.0"
  run libraryCheck
  assert_success
}

@test "a REBUILD that can't update pairs leaves them, and the next one finishes" {
  local file new
  storeTwo
  printf '%s %s PSNR 30.0\n' "$ONE" "$TWO" | pairsAdd
  file="$(storedImagePath "$ONE" png)"
  convert "$file" -rotate 90 "$file"
  new="$(sha1sum "$file" | cut -c1-40)"
  (
    # shellcheck disable=SC2317 # stand-in, called by retargetSources
    pairsRehash() { return 1; }
    run libraryRebuild
    assert_failure
  )
  run pairsList
  assert_output "$ONE $TWO PSNR 30.0"
  libraryRebuild 2> /dev/null
  run pairsList
  assert_output --partial "$new"
  refute_output --partial "$ONE"
}

@test "REBUILD drops the pair of two images that became the same" {
  storeTwo
  printf '%s %s PSNR 30.0\n' "$ONE" "$TWO" | pairsAdd
  cp "$(storedImagePath "$ONE" png)" "$(storedImagePath "$TWO" png)"
  libraryRebuild 2> /dev/null
  run pairsList
  assert_output ""
  run libraryCheck
  assert_success
}
