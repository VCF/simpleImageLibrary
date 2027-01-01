#!/usr/bin/env bats
## Tests for src/crop.sh and src/cropMatch.py: matching crops (FINDDUPES with
## DUPEBY=CROP). What every search does is tested in dupes.bats. Those that
## match pictures need python3-opencv, and are skipped without it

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
  srcLib "crop"
  resetParams
  SIL_LIBRARY="$TEST_SANDBOX/my  lib"
  initLibrary "$SIL_LIBRARY" 2> /dev/null
  SIL_DUPEBY=CROP
  PAIRS="$SIL_LIBRARY/images/dupePairs.txt"
  INDEX="$SIL_LIBRARY/cropIndex"
}

teardown() {
  teardown_sandbox
}

needOpenCv() {
  python3 -I -c "import cv2" 2> /dev/null || skip "python3-opencv is not installed"
}

## Draw a picture with plenty of detail. A picture is always the same for a
## seed and caption
# Arguments:
#   $1 - Seed, which decides the picture
#   $2 - Output file
#   $3 - Optional caption, in large letters
drawPicture() {
  local i draw=""
  RANDOM="$1"
  for (( i = 0; i < 40; i++ )); do
    draw+="fill gray$(( RANDOM % 100 )) rectangle $(( RANDOM % 600 )),$(( RANDOM % 440 )) "
    draw+="$(( RANDOM % 600 )),$(( RANDOM % 440 )) "
  done
  convert -size 600x440 -seed "$1" plasma:fractal -draw "$draw" \
    -fill white -pointsize 110 -annotate +20+200 "${3:-}" "$2"
}

## Store a picture (WHOLE), a crop of it, resized and in another format
## (PART), and an unrelated one (OTHER)
storeCrop() {
  drawPicture 1 "whole  one.png"
  convert "whole  one.png" -crop 420x310+100+60 +repage -resize 80% -quality 80 "part  one.jpg"
  drawPicture 2 "other  one.png"
  storeImage "whole  one.png" WHOLE
  storeImage "part  one.jpg" PART
  storeImage "other  one.png" OTHER
}

## Two hashes as a pair is recorded, the lower first
ordered() {
  printf '%s\n' "$1" "$2" | LC_ALL=C sort | paste -sd ' '
}

## The hashes whose details the crop index holds, sorted
indexed() {
  python3 -I -c "
import glob, sys, numpy
for path in glob.glob(glob.escape(sys.argv[1]) + '/*.npz'):
    print(*numpy.load(path)['hashes'], sep='\n')" "$INDEX" | grep . | sort
}

## Fail if any temporary file was left behind
assert_no_temp_files() {
  run find "$SIL_LIBRARY/.tmp" -name 'sil.*'
  assert_output ""
}

# --- finding crops ------------------------------------------------------
# bats file_tags=REQ-21,REQ-20

@test "a crop is found, tagged and recorded, though a fingerprint search misses it" {
  needOpenCv
  storeCrop
  SIL_DUPEBY=FINGERPRINT
  run findDuplicates ALL
  assert_output --partial "No duplicates found"
  setParamToken "DUPEBY=crop"
  run findDuplicates ALL
  assert_success
  assert_output --partial "Searching 3 images by CROP"
  assert_output --partial "Cluster 1 of 1: 2 images"
  assert_output --regexp "Shared part 9[0-9.]+% alike, [0-9]+ of 256 bits differs?: .* \(new\)"
  assert_output --partial "Pairs found: 1, new: 1, in clusters: 1. Images tagged: 2"
  refute_output --partial "${OTHER:0:12}"
  run grep -v '^#' "$PAIRS"
  assert_output --regexp "^$(ordered "$WHOLE" "$PART") CROP 9[0-9]\.[0-9]$"
  assert_link_exists "$SIL_LIBRARY/tags/Check - Potential Duplicates/$PART.jpg"
  assert_no_temp_files
  ## The bits reported are those of the fingerprints
  run findDuplicates "$PART"
  assert_output --partial "$(fingerprintDistance "$(imageFingerprint "whole  one.png")" \
    "$(imageFingerprint "part  one.jpg")") of 256 bits differ"
  assert_output --partial "(found before)"
}

@test "two crops that overlap are a pair, and a whole copy is one too" {
  needOpenCv
  local left right copy
  drawPicture 1 "whole  one.png"
  convert "whole  one.png" -crop 400x440+0+0 +repage "left  one.png"
  convert "whole  one.png" -crop 420x440+180+0 +repage "right  one.png"
  convert "left  one.png" -resize 50% "copy  one.webp"
  storeImage "left  one.png" left
  storeImage "right  one.png" right
  storeImage "copy  one.webp" copy
  run findDuplicates ALL
  assert_success
  run grep -v '^#' "$PAIRS"
  assert_line --partial "$(ordered "$left" "$right") CROP"
  assert_line --partial "$(ordered "$left" "$copy") CROP"
}

@test "CROPSCORE sets how alike the shared part must be" {
  needOpenCv
  local one two
  drawPicture 1 "one  caption.png" "WHEN IT\nWORKS"
  drawPicture 1 "two  caption.png" "MAYBE\nTOMORROW"
  storeImage "one  caption.png" one
  storeImage "two  caption.png" two
  ## Two images made from one template, which the default is meant to leave out
  run findDuplicates ALL
  assert_success
  assert_output --partial "No duplicates found"
  setParamToken "CROPSCORE=50%"
  run findDuplicates ALL
  assert_success
  assert_output --partial "Pairs found: 1, new: 1"
}

@test "mirrored copies, and pictures with little detail, are not found" {
  needOpenCv
  local name id
  drawPicture 1 "whole  one.png"
  convert "whole  one.png" -flop "mirror  one.png"
  convert -size 300x200 xc:white "plain  one.png"
  convert -size 310x200 xc:white "plain  two.png"
  convert -size 9x9 xc:black "tiny  one.png"
  for name in *.png; do
    storeImage "$name" id
  done
  run findDuplicates ALL
  assert_success
  assert_output --partial "Searching 5 images"
  assert_output --partial "No duplicates found"
}

@test "an animation, and transparent and AVIF images, match as others do" {
  needOpenCv
  local still anim clear avif
  drawPicture 1 "whole  one.png"
  convert "whole  one.png" -crop 420x310+100+60 +repage "part  one.png"
  drawPicture 2 "other  one.png"
  convert -delay 10 "other  one.png" -delay 90 "whole  one.png" -delay 10 "other  one.png" \
    -loop 0 "an  anim.gif"
  convert "part  one.png" \( -size 420x310 xc:white -fill black -draw "rectangle 0,0 40,40" \) \
    -alpha off -compose copy_opacity -composite "clear  one.png"
  ffmpeg -v error -y -i "part  one.png" -frames:v 1 -c:v libaom-av1 -still-picture 1 \
    -crf 20 "an  avif.avif" || skip "ffmpeg can't write AVIF"
  storeImage "whole  one.png" still
  storeImage "an  anim.gif" anim
  storeImage "clear  one.png" clear
  storeImage "an  avif.avif" avif
  run findDuplicates "$still"
  assert_success
  assert_output --partial "Pairs found: 3, new: 3"
}

@test "a file that isn't stored is compared, and the crop index keeps nothing of it" {
  needOpenCv
  storeCrop
  convert "whole  one.png" -crop 400x300+20+20 +repage "outside  one.png"
  run findDuplicates "outside  one.png"
  assert_success
  assert_output --partial "outside  one.png, 400x300"
  assert_output --partial "Images matching the file: 2. Images tagged: 2"
  assert_not_exists "$PAIRS"
  run indexed
  assert_output "$(printf '%s\n' "$WHOLE" "$PART" "$OTHER" | sort)"
  assert_no_temp_files
}

@test "a large cluster names CROPSCORE as the setting to raise" {
  needOpenCv
  storeCrop
  _silClusterLarge=1
  run findDuplicates ALL
  assert_output --partial "raise CROPSCORE"
}

@test "an empty library, or one image, has no crops" {
  needOpenCv
  run findDuplicates ALL
  assert_success
  assert_output --partial "No duplicates found"
  drawPicture 1 "whole  one.png"
  storeImage "whole  one.png" WHOLE
  run findDuplicates ALL
  assert_success
  assert_output --partial "No duplicates found"
}

# --- OpenCV -------------------------------------------------------------

# bats test_tags=TECH-01,UI-01
@test "without OpenCV a CROP search halts before doing anything, and other searches don't need it" {
  storeCrop
  mkdir "my  bin"
  printf '#!/bin/bash\nexit 1\n' > "my  bin/python3"
  chmod +x "my  bin/python3"
  PATH="$TEST_SANDBOX/my  bin:$PATH"
  run findDuplicates "no  such.png"
  assert_failure
  assert_output --partial "sudo apt install python3-opencv"
  assert_output --partial "DUPEBY=PSNR doesn't need it"
  refute_output --partial "File not found"
  assert_not_exists "$INDEX"
  SIL_DUPEBY=PSNR
  run findDuplicates ALL
  assert_success
  assert_not_exists "$INDEX"
}

# --- the crop index -----------------------------------------------------

@test "every CROP search tells of the crop index, which explains itself and stays out of git" {
  needOpenCv
  storeCrop
  for _ in 1 2; do
    run findDuplicates ALL
    assert_output --regexp "\[i\] Crop index: $INDEX \([0-9.]+ KB\)"
    assert_output --partial "You may delete it when no search is running"
  done
  run cat "$INDEX/README.txt"
  assert_output --partial "You may delete this folder"
  git init -q "$SIL_LIBRARY"
  run git -C "$SIL_LIBRARY" status --porcelain --untracked-files=all
  assert_output --partial "images/"
  refute_output --partial "cropIndex"
}

@test "details are found once, added for new images, and dropped for those removed" {
  needOpenCv
  local new before
  storeCrop
  run findDuplicates ALL
  assert_output --partial "Images being added to the crop index: 3"
  assert_equal "$(indexed)" "$(printf '%s\n' "$WHOLE" "$PART" "$OTHER" | sort)"
  before="$(find "$INDEX" -type f -printf '%f %i %T@\n' | sort)"
  run findDuplicates ALL
  assert_success
  refute_output --partial "being added"
  assert_output --partial "Pairs found: 1, new: 0"
  assert_equal "$(find "$INDEX" -type f -printf '%f %i %T@\n' | sort)" "$before"
  rm "$(findStoredImage "$OTHER")"
  indexRemove "$OTHER"
  drawPicture 3 "new  one.png"
  storeImage "new  one.png" new
  run findDuplicates ALL
  assert_output --partial "Images being added to the crop index: 1"
  assert_equal "$(indexed)" "$(printf '%s\n' "$WHOLE" "$PART" "$new" | sort)"
}

@test "images sharing an index file are kept together, and one is dropped alone" {
  needOpenCv
  local work="$SIL_LIBRARY/.tmp" a b c
  a="ab$(printf '%038d' 1)" b="ab$(printf '%038d' 2)" c="cd$(printf '%038d' 3)"
  cropIndexMake
  drawPicture 1 "$work/$a.png"
  drawPicture 2 "$work/$c.png"
  printf '%s\n' "$a" "$c" | cropMatch add "$INDEX" "$work"
  mv "$work/$c.png" "$work/$b.png"
  printf '%s\n' "$b" | cropMatch add "$INDEX" "$work"
  assert_equal "$(indexed)" "$a
$b
$c"
  run cropMatch missing "$INDEX" "$work" <<< "$b"
  assert_success
  assert_output ""
  assert_equal "$(indexed)" "$b"
  assert_not_exists "$INDEX/cd.npz"
}

@test "an index that is damaged, or made by another method, is made again" {
  needOpenCv
  local file size
  storeCrop
  findDuplicates ALL 2> /dev/null
  ## One cut short, one with a byte changed among its details, one empty
  file="$INDEX/${WHOLE:0:2}.npz"
  truncate -s -4000 "$file"
  file="$INDEX/${PART:0:2}.npz"
  size="$(stat -c %s "$file")"
  printf '\0\0\0\0\0\0\0\0' | dd of="$file" bs=1 seek="$(( size / 2 ))" conv=notrunc status=none
  : > "$INDEX/${OTHER:0:2}.npz"
  run findDuplicates ALL
  assert_success
  assert_output --partial "Images being added to the crop index: 3"
  assert_output --partial "Pairs found: 1, new: 0"
  python3 -I - "$INDEX/${WHOLE:0:2}.npz" << 'PY'
import sys, numpy
held = dict(numpy.load(sys.argv[1]))
held["method"] = numpy.array("0 another way")
numpy.savez(sys.argv[1], **held)
PY
  run findDuplicates ALL
  assert_success
  assert_output --partial "Images being added to the crop index: 1"
}

@test "deleting the crop index loses nothing" {
  needOpenCv
  storeCrop
  findDuplicates ALL 2> /dev/null
  rm -r "$INDEX"
  run findDuplicates ALL
  assert_success
  assert_output --partial "Images being added to the crop index: 3"
  assert_output --partial "Pairs found: 1, new: 0"
}

@test "a crop index that can't be written gives a warning, and nothing is searched" {
  storeCrop
  requirePythonModule() { :; }
  echo "in the way" > "$INDEX"
  run findDuplicates ALL
  assert_failure
  assert_output --partial "[!] The crop index can't be written, so nothing was searched"
  assert_not_exists "$PAIRS"
}

# bats test_tags=REQ-13
@test "the crop index is private, or readable by others with SHARED" {
  needOpenCv
  storeCrop
  "$PROJECT_ROOT/sil" "LIBRARY=$SIL_LIBRARY" DUPEBY=CROP FINDDUPES=ALL 2> /dev/null
  run find "$INDEX" -perm /077
  assert_output ""
  rm -r "$INDEX"
  "$PROJECT_ROOT/sil" "LIBRARY=$SIL_LIBRARY" SHARED=on DUPEBY=CROP FINDDUPES=ALL 2> /dev/null
  run find "$INDEX" ! -perm -044
  assert_output ""
}

# bats test_tags=REQ-09
@test "CHECK and REBUILD leave the crop index alone" {
  needOpenCv
  local before
  storeCrop
  findDuplicates ALL 2> /dev/null
  before="$(sha1sum "$INDEX"/*)"
  "$PROJECT_ROOT/sil" "LIBRARY=$SIL_LIBRARY" REBUILD 2> /dev/null
  run "$PROJECT_ROOT/sil" "LIBRARY=$SIL_LIBRARY" CHECK
  assert_success
  assert_equal "$(sha1sum "$INDEX"/*)" "$before"
}

# --- faults and interruptions -------------------------------------------

@test "an unreadable image is warned of, and the search goes on" {
  needOpenCv
  storeCrop
  echo damaged > "$(findStoredImage "$OTHER")"
  run findDuplicates ALL
  assert_failure
  assert_equal "$(grep -c "Can't be read, so left out of the search: ${OTHER:0:12}" <<< "$output")" 1
  assert_output --partial "Pairs found: 1, new: 1"
  ## One already in the index, damaged since
  echo damaged > "$(findStoredImage "$PART")"
  run findDuplicates "$WHOLE"
  assert_failure
  assert_output --partial "Can't be read, so left out of the search: ${PART:0:12}"
  assert_no_temp_files
}

@test "a helper that fails is reported, records nothing, and leaves no files" {
  needOpenCv
  local step
  storeCrop
  eval "$(declare -f cropMatch | sed '1s/cropMatch/realCropMatch/')"
  cropMatch() { [[ "$1" != "$step" ]] && realCropMatch "$@"; }
  for step in missing add match score; do
    rm -rf "$INDEX"
    run findDuplicates ALL
    assert_failure
    assert_output --partial "[!] Matching crops failed"
    assert_not_exists "$PAIRS"
    assert_no_temp_files
  done
}

# bats test_tags=REQ-12
@test "a search that is cut short keeps the details of the batches it finished" {
  needOpenCv
  storeCrop
  _silCropBatch=1
  eval "$(declare -f cropMatch | sed '1s/cropMatch/realCropMatch/')"
  cropMatch() {
    [[ "$1" == add ]] || { realCropMatch "$@"; return; }
    [[ "$(find "$INDEX" -name '*.npz' | wc -l)" -lt 2 ]] && realCropMatch "$@"
  }
  run findDuplicates ALL
  assert_failure
  cropMatch() { realCropMatch "$@"; }
  run findDuplicates ALL
  assert_success
  assert_output --partial "Images being added to the crop index: 1"
  assert_output --partial "Pairs found: 1, new: 1"
}

# bats test_tags=UI-01
@test "progress is shown at a terminal while details are found" {
  needOpenCv
  storeCrop
  _silStatusTty=1
  fingerprintFrame() { sleep 1; return 1; }
  run findDuplicates ALL
  assert_failure
  assert_output --partial "Finding details: 0 of 3 images"
}

# --- the helper ---------------------------------------------------------

@test "the helper finds many copies of one picture without comparing one with itself" {
  needOpenCv
  local i work="$SIL_LIBRARY/.tmp" one
  cropIndexMake
  one="$(printf '%040d' 1)"
  drawPicture 1 "$work/$one.png"
  for i in 2 3 4 5 6 7 8 9; do
    cp "$work/$one.png" "$work/$(printf '%040d' "$i").png"
  done
  for i in 1 2 3 4 5 6 7 8 9; do printf '%040d\n' "$i"; done > hashes.txt
  cropMatch add "$INDEX" "$work" < hashes.txt
  cropMatch match "$INDEX" "$work" "$one" < hashes.txt > found.txt
  ## Every other one is found for a single image, the lower hash first
  assert_equal "$(wc -l < found.txt)" 8
  run awk '$1 >= $2' found.txt
  assert_output ""
  run cropMatch score "$work" < found.txt
  assert_equal "$(grep -c ' 100.0$' <<< "$output")" 8
}

@test "an unknown step of the helper fails" {
  needOpenCv
  run cropMatch nonsense < /dev/null
  assert_failure
  assert_output --partial "no such step: nonsense"
}
