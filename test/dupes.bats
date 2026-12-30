#!/usr/bin/env bats
## Tests for src/dupes.sh: searching for duplicates (FINDDUPES, DUPEBY)

# Each bats test runs in its own subshell, which is intended, SIL_* parameters
# are read by the sourced code, and stand-ins are called by it
# shellcheck disable=SC2030,SC2031,SC2034,SC2317,SC2329

load test_helper

setup() {
  setup_sandbox
  myDir="$PROJECT_ROOT"
  source "$PROJECT_ROOT/src/utils.sh"
  srcLib "params"
  srcLib "library"
  srcLib "dupes"
  resetParams
  SIL_LIBRARY="$TEST_SANDBOX/my  lib"
  initLibrary "$SIL_LIBRARY" 2> /dev/null
  PAIRS="$SIL_LIBRARY/images/dupePairs.txt"
  REVIEW="$SIL_LIBRARY/tags/Check - Potential Duplicates"
}

teardown() {
  teardown_sandbox
}

## Store one picture three times: SMALL (100x80), WIDE (200x160) and ROUGH
## (100x80, low quality), and an unrelated one, OTHER, uncompared, as if
## loaded with a stricter THRESHOLD
storeCopies() {
  convert -size 100x80 -seed 1 plasma:fractal "small  one.png"
  convert "small  one.png" -resize 200% "wide  one.png"
  convert "small  one.png" -quality 50 "rough  one.jpg"
  convert -size 100x80 -seed 9 plasma:fractal "other  one.png"
  storeImage "small  one.png" SMALL
  storeImage "wide  one.png" WIDE
  storeImage "rough  one.jpg" ROUGH
  storeImage "other  one.png" OTHER
}

## Store two unrelated pictures with alike fingerprints, PALE and NIGHT
storeAlike() {
  convert -size 320x240 gradient:white-gray80 "pale  sky.png"
  convert -size 640x480 gradient:gray20-black "night  sky.png"
  storeImage "pale  sky.png" PALE
  storeImage "night  sky.png" NIGHT
}

## The lines of the pairs file that aren't comments
pairLines() {
  grep -v '^#' "$PAIRS"
}

## Two hashes as a pair is recorded, the lower first
ordered() {
  printf '%s\n' "$1" "$2" | LC_ALL=C sort | paste -sd ' '
}

## The names of the images in the review tag, sorted
reviewed() {
  find "$REVIEW" -type l -printf '%f\n' 2> /dev/null | cut -d . -f 1 | sort
}

## Fail if any temporary file was left behind
assert_no_temp_files() {
  run find "$SIL_LIBRARY/.tmp" -name 'sil.*'
  assert_output ""
}

# --- comparing and clustering -------------------------------------------
# bats file_tags=REQ-20

@test "dupesSimilar finds the pairs indexMatch would, for all images or one" {
  local a b c d zeros
  a="1e10000000000000000000000000000000000000"
  b="1e20000000000000000000000000000000000000"
  c="0000000000000000000000000000000000000003"
  d="ffffffffffffffffffffffffffffffffffffffff"
  zeros="$(printf '%056d' 0)"
  ## From a: b differs by 25 bits, the most 90% allows, c by 26, d by 32
  printf '%s\n' "$a ${zeros}00000000" "$b ${zeros}01ffffff" "$c ${zeros}03ffffff" \
    "$d ${zeros}ffffffff" "malformed line" > prints.txt
  run dupesSimilar 90 "" < prints.txt
  assert_success
  assert_equal "${#lines[@]}" 4
  assert_line "25 $a $b"
  assert_line "1 $c $b"
  assert_line "7 $b $d"
  assert_line "6 $c $d"
  refute_output --partial "$c $a"
  run dupesSimilar 90 "$a" < prints.txt
  assert_output "25 $a $b"
  run dupesSimilar 100 "" < prints.txt
  assert_output ""
}

@test "dupesClusters joins pairs sharing an image, best score first" {
  run dupesClusters <<< "20.0 9 a b
99.0 2 y z
100.0 1 x y
8.5 9 c d
30.0 3 b c
40.0 3 1e1 1e2
50.0 3 10 m"
  assert_output "1 100.0 1 x y
1 99.0 2 y z
2 50.0 3 10 m
3 40.0 3 1e1 1e2
4 30.0 3 b c
4 20.0 9 a b
4 8.5 9 c d"
}

@test "dupesPsnrs gives every pair its own result, whatever the number of jobs" {
  local i
  local -a pairs=() results=()
  storeCopies
  imagePsnr() { [[ "$1" != *"$OTHER"* ]] || return 1; [[ "$2" == *"$WIDE"* ]] && echo 30.5 || echo identical; }
  for i in 1 2 3; do
    pairs+=("0 $SMALL $WIDE" "0 $OTHER $WIDE" "0 $SMALL $ROUGH")
  done
  for _silDupeJobs in 1 2 20; do
    dupesPsnrs pairs results
    assert_equal "${results[*]}" "30.5 failed identical 30.5 failed identical 30.5 failed identical"
  done
  assert_no_temp_files
}

# bats test_tags=UI-01
@test "progress is shown at a terminal while pictures are compared" {
  local -a pairs=() results=()
  _silStatusTty=1
  imagePsnr() { sleep 1; echo 20.0; }
  storeCopies
  pairs=("0 $SMALL $WIDE" "0 $SMALL $ROUGH")
  run dupesPsnrs pairs results
  assert_success
  assert_output --partial "Comparing pictures: 0 of 2 pairs"
}

# --- a whole library ----------------------------------------------------

@test "FINDDUPES=ALL tags, records and reports copies, and changes no image" {
  local before
  storeCopies
  before="$(imageMap "$SIL_LIBRARY")"
  run findDuplicates all
  assert_success
  assert_output --partial "Searching 4 images by PSNR"
  assert_output --partial "Cluster 1 of 1: 3 images"
  ## The most pixels first
  assert_output --regexp "Cluster 1 of 1: 3 images"$'\n'"    ${WIDE:0:12}, 200x160, [0-9.]+ KB"
  assert_output --regexp "PSNR [0-9.]+ dB, [0-9]+ of 256 bits differ: .* \(new\)"
  assert_output --partial "Tagged 3: Check - Potential Duplicates"
  assert_output --partial "Pairs found: 3, new: 3, in clusters: 1. Images tagged: 3"
  refute_output --partial "${OTHER:0:12}"
  assert_equal "$(reviewed)" "$(printf '%s\n' "$SMALL" "$WIDE" "$ROUGH" | sort)"
  run pairLines
  assert_equal "${#lines[@]}" 3
  assert_line --regexp "^$(ordered "$SMALL" "$WIDE") PSNR [0-9]+\.[0-9]$"
  assert_equal "$(imageMap "$SIL_LIBRARY")" "$before"
  assert_no_temp_files
}

@test "a pair found before is reported, uncompared, and not tagged again" {
  storeCopies
  findDuplicates ALL 2> /dev/null
  rm -r "$REVIEW"
  imagePsnr() { echo "compared" >> compared.txt; return 1; }
  run findDuplicates ALL
  assert_success
  assert_output --partial "(found before)"
  refute_output --partial "(new)"
  assert_output --partial "Pairs found: 3, new: 0, in clusters: 1. Images tagged: 0"
  assert_not_exists compared.txt
  assert_equal "$(reviewed)" ""
}

@test "a pair recorded by another metric isn't new, but its images are tagged if in a new pair" {
  storeCopies
  printf '%s %s FINGERPRINT 99.0\n' "$SMALL" "$WIDE" | pairsAdd
  run findDuplicates "$SMALL"
  assert_success
  assert_output --partial "Pairs found: 2, new: 1, in clusters: 1. Images tagged: 2"
  assert_equal "$(reviewed)" "$(printf '%s\n' "$SMALL" "$ROUGH" | sort)"
  run pairLines
  assert_line "$(ordered "$SMALL" "$WIDE") FINGERPRINT 99.0"
  assert_line --partial "$(ordered "$SMALL" "$WIDE") PSNR"
}

@test "DUPEBY=FINGERPRINT also finds unrelated pictures, and PSNR doesn't" {
  local bits score
  storeAlike
  run findDuplicates ALL
  assert_success
  assert_output --partial "No duplicates found"
  assert_not_exists "$PAIRS"
  setParamToken "DUPEBY=fingerprint"
  run findDuplicates ALL
  assert_success
  assert_output --partial "% similar, "
  bits="$(fingerprintDistance "$(imageFingerprint "pale  sky.png")" "$(imageFingerprint "night  sky.png")")"
  score="$(awk -v b="$bits" 'BEGIN { printf "%.1f", 100 - b * 100 / 256 }')"
  run pairLines
  assert_output "$(ordered "$PALE" "$NIGHT") FINGERPRINT $score"
}

# bats test_tags=REQ-05
@test "DUPEPSNR sets how close pictures must be; 0 searches with the default" {
  storeCopies
  storeAlike
  SIL_DUPEPSNR=99
  run findDuplicates ALL
  assert_output --partial "No duplicates found"
  SIL_DUPEPSNR=0
  run findDuplicates ALL
  assert_success
  assert_output --partial "[i] DUPEPSNR is off"
  assert_output --partial "the default, 18"
  assert_output --partial "Pairs found: 3, new: 3"
  ## With a fingerprint search it isn't used, so there is no note
  SIL_DUPEBY=FINGERPRINT
  run findDuplicates ALL
  refute_output --partial "DUPEPSNR"
}

@test "identical pictures score 100, whatever DUPEPSNR" {
  storeCopies
  convert "small  one.png" -define png:compression-level=1 -set comment again "again  one.png"
  storeImage "again  one.png" AGAIN
  refute [ "$AGAIN" = "$SMALL" ]
  SIL_DUPEPSNR=120
  run findDuplicates ALL
  assert_success
  run pairLines
  assert_output "$(ordered "$AGAIN" "$SMALL") PSNR 100.0"
}

@test "DUPEBY=CROP is refused, with nothing searched" {
  storeCopies
  setParamToken "DUPEBY=crop"
  run findDuplicates ALL
  assert_failure
  assert_output --partial "[!] DUPEBY=CROP is not yet available"
  assert_not_exists "$PAIRS"
  assert_equal "$(reviewed)" ""
}

@test "an animation matches a still of its middle frame" {
  local still anim
  convert -size 100x80 -seed 1 plasma:fractal still.png
  convert -delay 10 -size 100x80 -seed 5 plasma:fractal -delay 50 still.png \
    -delay 10 -seed 7 plasma:fractal -loop 0 anim.gif
  storeImage still.png still
  storeImage anim.gif anim
  run findDuplicates ALL
  assert_success
  assert_output --partial "Pairs found: 1, new: 1"
}

@test "an empty library, and audio, have no duplicates" {
  local id
  run findDuplicates ALL
  assert_success
  assert_output --partial "No duplicates found"
  makeClip mp3 "a  tone.mp3"
  storeImage "a  tone.mp3" id
  run findDuplicates ALL
  assert_success
  assert_output --partial "Searching 0 images"
  refute_output --partial "no fingerprint"
}

# --- tagging ------------------------------------------------------------

@test "with DUPETAG empty nothing is tagged, but pairs are recorded" {
  storeCopies
  setParamToken "DUPETAG="
  run findDuplicates ALL
  assert_success
  assert_output --partial "Images tagged: 0"
  refute_output --partial "Tagged 3"
  assert_equal "$(reviewed)" ""
  run pairLines
  assert_equal "${#lines[@]}" 3
}

# bats test_tags=TAG-04
@test "fields in DUPETAG are filled once for each cluster, from its image with the most pixels" {
  storeCopies
  sourceAdd "$SMALL" "small  one.png"
  sourceAdd "$WIDE" "wide  one.png"
  setParamToken "DUPETAG=Check/@BaseName"
  run findDuplicates ALL
  assert_success
  assert_output --partial "Tagged 3: Check/wide one"
  run ls "$SIL_LIBRARY/tags/Check"
  assert_output "wide one"
  run ls "$SIL_LIBRARY/tags/Check/wide one"
  assert_equal "${#lines[@]}" 3
}

# bats test_tags=TAG-02,TAG-03
@test "tagged images keep their tags and date, and lose Untagged" {
  storeCopies
  tagImage "$SMALL" "Animal"
  _silToday=2026-01-02
  dateTagImage "$SMALL"
  markUntagged "$WIDE"
  run findDuplicates ALL
  assert_success
  assert_link_exists "$SIL_LIBRARY/tags/Animal/$SMALL.png"
  assert_link_exists "$SIL_LIBRARY/tags/Date/2026/2026-01-02/$SMALL.png"
  assert_not_exists "$SIL_LIBRARY/tags/Untagged"
}

@test "a pair isn't recorded if an image couldn't be tagged, so is tagged next time" {
  storeCopies
  eval "$(declare -f tagImage | sed '1s/tagImage/realTagImage/')"
  tagImage() { [[ "$1" != "$ROUGH" ]] && realTagImage "$@"; }
  run findDuplicates ALL
  assert_failure
  assert_output --partial "[!] Could not apply tag to ${ROUGH:0:12}"
  run pairLines
  assert_equal "${#lines[@]}" 1
  refute_output --partial "$ROUGH"
  tagImage() { realTagImage "$@"; }
  run findDuplicates ALL
  assert_success
  assert_output --partial "Pairs found: 3, new: 2"
  assert_link_exists "$REVIEW/$ROUGH.jpg"
}

@test "pairs that can't be recorded give a warning and exit status 1" {
  storeCopies
  pairsAdd() { cat > /dev/null; return 1; }
  run findDuplicates ALL
  assert_failure
  assert_output --partial "[!] Could not record the pairs in"
}

# --- images that can't be compared --------------------------------------

# bats test_tags=REQ-09
@test "an image missing from the index is left out, with a warning" {
  storeCopies
  indexRemove "$ROUGH"
  run findDuplicates ALL
  assert_failure
  assert_output --partial "left out of the search: 1"
  assert_output --partial "$ROUGH"
  assert_output --partial "Fix: sil REBUILD"
  assert_output --partial "Pairs found: 1, new: 1"
  run findDuplicates "$ROUGH"
  assert_failure
  assert_output --partial "so nothing was searched"
}

@test "an unreadable image is warned of once, and the search goes on" {
  storeCopies
  echo damaged > "$(findStoredImage "$ROUGH")"
  run findDuplicates ALL
  assert_failure
  assert_equal "$(grep -c "Can't be read, so left out of the search: ${ROUGH:0:12}" <<< "$output")" 1
  assert_output --partial "Pairs found: 1, new: 1"
  assert_no_temp_files
}

@test "a pair that can't be compared, though both can be read, is warned of" {
  storeCopies
  imagePsnr() { return 1; }
  run findDuplicates "$SMALL"
  assert_failure
  assert_output --partial "[!] Could not be compared: "
  assert_output --partial "No duplicates found"
}

# --- one image ----------------------------------------------------------

# bats test_tags=REQ-03
@test "FINDDUPES with a hash, whole or shortened, compares one image with the others" {
  storeCopies
  run findDuplicates "${SMALL^^}"
  assert_success
  assert_output --partial "Searching 3 other images"
  assert_output --partial "Pairs found: 2, new: 2, in clusters: 1. Images tagged: 3"
  refute_output --partial ": $(ordered "${WIDE:0:12}" "${ROUGH:0:12}" | sed 's/ / and /')"
  run findDuplicates "${OTHER:0:8}"
  assert_success
  assert_output --partial "No duplicates found"
}

@test "FINDDUPES with a file already stored is taken as that image" {
  storeCopies
  run findDuplicates "small  one.png"
  assert_success
  assert_output --partial "This file is stored, as ${SMALL:0:12}"
  assert_output --partial "Pairs found: 2, new: 2"
  assert_no_temp_files
}

@test "a file that isn't stored tags its matches each time, and nothing of it is kept" {
  local before
  storeCopies
  mkdir "my  pics"
  convert "small  one.png" -resize 90% "my  pics/out[1]  side.jpg"
  before="$(imageMap "$SIL_LIBRARY")"
  setParamToken "DUPETAG=Check/@BaseName,Check/In @FolderName"
  ## Twice, the second time after a review
  for _ in 1 2; do
    run findDuplicates "my  pics/out[1]  side.jpg"
    assert_success
    assert_output --partial "Cluster 1 of 1: 4 images"
    assert_output --partial "my  pics/out[1]  side.jpg, 90x72, "
    assert_output --partial "Images matching the file: 3. Images tagged: 3"
    refute_output --partial "(new)"
    run ls "$SIL_LIBRARY/tags/Check"
    assert_output "In my pics
out1 side"
    run ls "$SIL_LIBRARY/tags/Check/out1 side"
    assert_equal "${#lines[@]}" 3
    rm -r "$SIL_LIBRARY/tags/Check"
  done
  assert_not_exists "$PAIRS"
  assert_equal "$(imageMap "$SIL_LIBRARY")" "$before"
  run grep -c side "$(sourcesFile)"
  assert_output 0
  assert_no_temp_files
}

@test "a file named ALL is given as ./ALL, and one under home as ~/" {
  storeCopies
  cp "other  one.png" ALL
  run findDuplicates ./ALL
  assert_output --partial "This file is stored, as ${OTHER:0:12}"
  mv ALL "$HOME/a  file"
  # shellcheck disable=SC2088  # The tilde is for findDuplicates to expand
  run findDuplicates "~/a  file"
  assert_output --partial "This file is stored, as ${OTHER:0:12}"
}

@test "what can't be searched for is refused, and nothing is searched" {
  local id arg
  storeCopies
  makeClip mp3 "a  tone.mp3"
  storeImage "a  tone.mp3" id
  echo "some text" > "a  note.txt"
  head -c 60 "small  one.png" > "cut  short.png"
  echo '<svg xmlns="http://www.w3.org/2000/svg" width="9" height="9"/>' > "a  drawing.svg"
  mkdir "a  folder"
  for arg in "https://example.com/a.jpg|can't search for a URL" \
    "ffffffff|No image in the library" "no  such.png|File not found" \
    "a  folder|Not a readable file" "a  note.txt|not an image or video" \
    "cut  short.png|damaged PNG" "a  drawing.svg|not supported" \
    "$id|is audio" "a  tone.mp3|audio has no picture"; do
    run findDuplicates "${arg%|*}"
    assert_failure
    assert_output --partial "${arg#*|}"
    refute_output --partial "Searching"
  done
  assert_not_exists "$PAIRS"
  assert_no_temp_files
}

# --- large clusters -----------------------------------------------------

@test "a cluster of more than 10 images is warned of, with the setting to raise" {
  storeCopies
  run findDuplicates ALL
  refute_output --partial "likely to be a chain"
  _silClusterLarge=2
  run findDuplicates ALL
  assert_success
  assert_output --partial "[!] This cluster has 3 images"
  assert_output --partial "raise DUPEPSNR"
  assert_output --partial "images/dupePairs.txt"
  SIL_DUPEBY=FINGERPRINT
  run findDuplicates ALL
  assert_output --partial "raise THRESHOLD"
}

# --- command line and manifests -----------------------------------------
# bats file_tags=REQ-20,REQ-06

@test "sil FINDDUPES searches from the command line, and CHECK is content after" {
  storeCopies
  ## Gives the images the date tags that loading would have
  "$PROJECT_ROOT/sil" "LIBRARY=$SIL_LIBRARY" REBUILD 2> /dev/null
  run "$PROJECT_ROOT/sil" "LIBRARY=$SIL_LIBRARY" FINDDUPES=ALL
  assert_success
  assert_output --partial "Pairs found: 3, new: 3"
  refute_output --partial "nothing more to do"
  run "$PROJECT_ROOT/sil" "LIBRARY=$SIL_LIBRARY" CHECK
  assert_success
  run "$PROJECT_ROOT/sil" "LIBRARY=$SIL_LIBRARY" FINDDUPES=ffffffff
  assert_failure
  run "$PROJECT_ROOT/sil" FINDDUPES=ALL
  assert_failure
}

@test "FINDDUPES in a manifest searches at its line, with paths from its folder" {
  convert -size 100x80 -seed 1 plasma:fractal "small  one.png"
  mkdir "my  lists"
  convert "small  one.png" -resize 200% "my  lists/wide  one.png"
  convert "small  one.png" -quality 50 "my  lists/rough  one.jpg"
  cat > "my  lists/find.txt" << EOF2
LIBRARY=$SIL_LIBRARY
../small  one.png
FINDDUPES=wide  one.png
THRESHOLD=100
DUPEPSNR=99
wide  one.png
DUPEBY=FINGERPRINT
THRESHOLD=90
FINDDUPES=ALL
rough  one.jpg
EOF2
  run "$PROJECT_ROOT/sil" "my  lists/find.txt"
  assert_success
  assert_output --partial "FINDDUPES wide  one.png (line 3)"
  assert_output --partial "Images matching the file: 1. Images tagged: 1"
  assert_output --partial "FINDDUPES ALL (line 9)"
  ## The file loaded after it isn't searched
  assert_output --partial "Searching 2 images by FINGERPRINT"
}

@test "FINDDUPES in a manifest with no library is ignored with a warning" {
  printf 'FINDDUPES=ALL\n' > m.txt
  run "$PROJECT_ROOT/sil" m.txt
  assert_failure
  assert_output --partial "FINDDUPES needs a library - ignored"
}

# bats test_tags=REQ-12
@test "Ctrl-C ends a search and its background jobs, recording nothing, and another finishes it" {
  local run i
  storeCopies
  ## A slow stand-in, noting each comparison started
  mkdir "my  bin"
  cat > "my  bin/compare" << EOF2
#!/bin/bash
echo started >> "$TEST_SANDBOX/started.txt"
sleep 2
exec $(command -v compare) "\$@"
EOF2
  chmod +x "my  bin/compare"
  ## env gives back the INT that bash has background commands ignore
  PATH="$TEST_SANDBOX/my  bin:$PATH" env --default-signal=INT "$PROJECT_ROOT/sil" \
    "LIBRARY=$SIL_LIBRARY" FINDDUPES=ALL 2> /dev/null 3>&- &
  run=$!
  for (( i = 0; i < 200; i++ )); do
    [[ ! -s started.txt ]] || break
    sleep 0.1
  done
  assert_exists started.txt
  kill -INT "$run"
  wait "$run" || true
  ## Its jobs hold the lock until they have ended
  run flock -w 15 "$SIL_LIBRARY/.tmp/library.lock" true
  assert_success
  assert_not_exists "$PAIRS"
  run "$PROJECT_ROOT/sil" "LIBRARY=$SIL_LIBRARY" FINDDUPES=ALL
  assert_success
  assert_output --partial "Pairs found: 3, new: 3"
  assert_no_temp_files
}
