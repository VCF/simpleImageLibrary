#!/usr/bin/env bats
## Tests for tools/auditDupes.sh, which lists files possibly discarded as
## false duplicates. The library functions are loaded to build libraries and
## check them; the script itself is always run as a user would

# Each bats test runs in its own subshell, which is intended, and SIL_*
# parameters are read by the sourced code
# shellcheck disable=SC2030,SC2031,SC2034

load test_helper

# bats file_tags=REQ-19

setup() {
  setup_sandbox
  myDir="$PROJECT_ROOT"
  source "$PROJECT_ROOT/src/utils.sh"
  srcLib "params"
  srcLib "ingest"
  srcLib "library"
  resetParams
  SIL_LIBRARY="$TEST_SANDBOX/my  lib"
  initLibrary "$SIL_LIBRARY" 2> /dev/null
  mkdir "in  coming"
  AUDIT="$PROJECT_ROOT/tools/auditDupes.sh"
}

teardown() {
  [[ -n "${SERVER_PID:-}" ]] && kill "$SERVER_PID" 2> /dev/null
  teardown_sandbox
}

## Store two different pictures, with their paths recorded: PALE, light above
## and dark below, and PLASMA. "in  coming" also gets, not loaded: "night
## sky.png", unlike either but with a fingerprint like PALE's, and "copy.jpg",
## a true copy of PALE
makePictures() {
  convert -size 320x240 gradient:white-gray80 "in  coming/pale  sky.png"
  convert -size 640x480 gradient:gray20-black "in  coming/night  sky.png"
  convert "in  coming/pale  sky.png" -resize 50% "in  coming/copy.jpg"
  cp "$PROJECT_ROOT/test/data/images/plasma.png" "in  coming/plasma.png"
  processURI "in  coming/pale  sky.png" 2> /dev/null
  PALE="$_silLastHash"
  processURI "in  coming/plasma.png" 2> /dev/null
  PLASMA="$_silLastHash"
  NIGHT="$(fileHash "in  coming/night  sky.png")"
}

## Record a local file as a source of an image, as a DUPE would
# Arguments:
#   $1 - Image hash
#   $2 - Path
recordFile() {
  sourceAdd "$1" "$2"
  localSourceAdd "$1" "$2"
}

## Every file and folder in the library, with its content, mode and times
librarySnapshot() {
  find "$SIL_LIBRARY" -printf '%P %y %m %T@ %C@ %l\n' | LC_ALL=C sort
  find "$SIL_LIBRARY" -type f -exec sha1sum {} + | LC_ALL=C sort
}

## The manifest's lines that aren't comments or blank
manifestLines() {
  grep -v -e '^#' -e '^$' "$1"
}

# --- local files -------------------------------------------------------

@test "a local file unlike its image is listed, and a true copy isn't" {
  makePictures
  recordFile "$PALE" "in  coming/night  sky.png"
  recordFile "$PALE" "in  coming/copy.jpg"
  nameSet "$PALE" "Pale  Sky" 2> /dev/null
  local name
  name="$(nameOf "$PALE")"
  run "$AUDIT" "my  lib"
  assert_success
  assert_output --partial "Local files that may be false duplicates: 1"
  run manifestLines auditDupes.txt
  assert_output "LIBRARY=$TEST_SANDBOX/my  lib
$TEST_SANDBOX/in  coming/night  sky.png"
  run cat auditDupes.txt
  assert_line "# Stored image: $PALE"
  assert_line "#   Name: $name"
  assert_line "#   Path: $(findStoredImage "$PALE")"
  assert_line --regexp '^# PSNR [0-9.]+ dB, fingerprint: [0-9]+ of 256 bits differs?$'
  refute_output --partial "copy.jpg"
  refute_output --partial "REFETCH"
}

@test "the library is not changed, nor are temporary files left behind" {
  makePictures
  recordFile "$PALE" "in  coming/night  sky.png"
  librarySnapshot > before
  mkdir "temp  files"
  TMPDIR="$PWD/temp  files" run "$AUDIT" "my  lib" "found  files.txt"
  assert_success
  assert_file_exists "found  files.txt"
  assert_equal "$(stat -c %a "found  files.txt")" 600
  librarySnapshot > after
  run diff before after
  assert_success
  run ls -A "temp  files"
  assert_output ""
}

@test "running the manifest stores the picture, which a later audit doesn't list" {
  makePictures
  recordFile "$PALE" "in  coming/night  sky.png"
  "$AUDIT" "my  lib" first.txt 2> /dev/null
  run "$PROJECT_ROOT/sil" first.txt
  assert_success
  assert_output --partial "[ADDED] ${NIGHT:0:12}"
  assert_exists "$(storedImagePath "$NIGHT" png)"
  assert_exists "$(storedImagePath "$PALE" png)"
  run "$AUDIT" "my  lib" second.txt
  assert_success
  assert_output --partial "no manifest was written"
  assert_not_exists second.txt
}

@test "suspects are grouped by image, the least alike first" {
  makePictures
  convert -size 320x240 xc:gray45 "in  coming/grey.png"
  convert -size 320x240 xc:black "in  coming/black.png"
  convert "in  coming/plasma.png" -negate "in  coming/negative.png"
  ## Recorded in neither order
  recordFile "$PALE" "in  coming/grey.png"
  recordFile "$PLASMA" "in  coming/negative.png"
  recordFile "$PALE" "in  coming/black.png"
  run "$AUDIT" "my  lib"
  assert_success
  assert_equal "$(grep -c '^# Stored image' auditDupes.txt)" 2
  ## Black, the least alike of all, brings its whole group first
  run bash -c "grep -o '^/.*' auditDupes.txt | sed 's/.*coming.//'"
  assert_output "black.png
grey.png
negative.png"
}

@test "a file recorded for several images is listed only if unlike all, under the closest" {
  makePictures
  convert -size 320x240 xc:gray50 "in  coming/grey.png"
  recordFile "$PALE" "in  coming/grey.png"
  recordFile "$PLASMA" "in  coming/grey.png"
  recordFile "$PALE" "in  coming/night  sky.png"
  recordFile "$PLASMA" "in  coming/copy.jpg"
  recordFile "$PALE" "in  coming/copy.jpg"
  run "$AUDIT" "my  lib"
  assert_success
  assert_equal "$(grep -c 'coming/grey.png$' auditDupes.txt)" 1
  refute grep -q 'copy.jpg' auditDupes.txt
  run bash -c "grep -B1 -A9 '$PLASMA' auditDupes.txt | grep '^/'"
  assert_output "$TEST_SANDBOX/in  coming/grey.png"
}

@test "names that ImageMagick would interpret are compared like any other" {
  makePictures
  cp "in  coming/copy.jpg" "in  coming/100% [2] a:b.html"
  cp "in  coming/night  sky.png" "in  coming/%d [0].txt"
  recordFile "$PALE" "in  coming/100% [2] a:b.html"
  recordFile "$PALE" "in  coming/%d [0].txt"
  run "$AUDIT" "my  lib"
  assert_success
  refute_output --partial "could not be judged"
  run bash -c "grep '^/' auditDupes.txt"
  assert_output "$TEST_SANDBOX/in  coming/%d [0].txt"
}

@test "files that are gone, unreadable or can't be a manifest line are comments" {
  makePictures
  recordFile "$PALE" "in  coming/night  sky.png"
  cp "in  coming/night  sky.png" "in  coming/gone.png"
  recordFile "$PALE" "in  coming/gone.png"
  rm "in  coming/gone.png"
  echo "not a picture" > "in  coming/notes.png"
  recordFile "$PALE" "in  coming/notes.png"
  mkdir "in  coming/folder.png"
  recordFile "$PALE" "in  coming/folder.png"
  cp "in  coming/night  sky.png" "in  coming/trailing "
  localSourceRecord "$PALE" "$PWD/in  coming/trailing "
  run "$AUDIT" "my  lib"
  assert_success
  assert_output --partial "Local files that could not be judged or listed: 4"
  run manifestLines auditDupes.txt
  assert_output "LIBRARY=$TEST_SANDBOX/my  lib
$TEST_SANDBOX/in  coming/night  sky.png"
  run cat auditDupes.txt
  assert_line "# Gone: $TEST_SANDBOX/in  coming/gone.png"
  assert_line "# Can't be compared: $TEST_SANDBOX/in  coming/notes.png"
  assert_line "# Can't be read: $TEST_SANDBOX/in  coming/folder.png"
  assert_line --regexp "^# Another picture than ${PALE:0:12} .*/trailing $"
}

@test "audio is skipped" {
  makeClip mp3 "in  coming/tone.mp3"
  processURI "in  coming/tone.mp3" 2> /dev/null
  local id="$_silLastHash"
  makeClip flac "in  coming/other.flac"
  recordFile "$id" "in  coming/other.flac"
  sourceAdd "$id" "https://example.com/a.mp3"
  sourceAdd "$id" "https://example.com/b.mp3"
  run "$AUDIT" "my  lib"
  assert_success
  assert_output --partial "Comparing 0 local files"
  assert_not_exists auditDupes.txt
}

# --- settings ----------------------------------------------------------

@test "the library's DUPEPSNR decides what is a suspect" {
  makePictures
  recordFile "$PALE" "in  coming/night  sky.png"
  echo "DUPEPSNR=1" >> "$SIL_LIBRARY/sil.conf"
  run "$AUDIT" "my  lib"
  assert_success
  assert_output --partial "no manifest was written"
}

@test "with DUPEPSNR off, the default is used, and set in the manifest" {
  makePictures
  recordFile "$PALE" "in  coming/night  sky.png"
  echo "DUPEPSNR=0" >> "$SIL_LIBRARY/sil.conf"
  run "$AUDIT" "my  lib"
  assert_success
  assert_output --partial "DUPEPSNR is off in this library"
  run manifestLines auditDupes.txt
  assert_output "LIBRARY=$TEST_SANDBOX/my  lib
DUPEPSNR=18
$TEST_SANDBOX/in  coming/night  sky.png"
  run "$PROJECT_ROOT/sil" auditDupes.txt
  assert_output --partial "[ADDED] ${NIGHT:0:12}"
}

# --- URLs --------------------------------------------------------------

@test "URLs of images with several are listed after the local files, with REFETCH" {
  makePictures
  recordFile "$PALE" "in  coming/night  sky.png"
  sourceAdd "$PALE" "https://example.com/one.png"
  sourceAdd "$PALE" "https://example.com/two.png?a=b#c"
  ## A single URL beside a local file is only counted
  sourceAdd "$PLASMA" "https://example.com/alone.png"
  run "$AUDIT" "my  lib"
  assert_success
  assert_output --partial "Images with two or more URLs, to check by fetching: 1"
  run manifestLines auditDupes.txt
  assert_output "LIBRARY=$TEST_SANDBOX/my  lib
$TEST_SANDBOX/in  coming/night  sky.png
REFETCH=1
REFETCHPSNR=99
https://example.com/one.png
https://example.com/two.png?a=b#c"
  run cat auditDupes.txt
  assert_line "# Number of such images: 1"
  refute_output --partial "alone.png"
}

@test "a URL recorded for several images is neither listed nor counted" {
  makePictures
  sourceAdd "$PALE" "https://example.com/shared.png"
  sourceAdd "$PLASMA" "https://example.com/shared.png"
  sourceAdd "$PALE" "https://example.com/own.png"
  run "$AUDIT" "my  lib"
  assert_success
  assert_output --partial "to check by fetching: 0"
  assert_output --partial "not listed: 1"
  assert_not_exists auditDupes.txt
}

@test "the manifest's URLs recover a lost picture, and leave the stored one" {
  makePictures
  mkdir www
  cp "in  coming/night  sky.png" www/lost
  cp "in  coming/copy.jpg" www/copy
  python3 -u -m http.server 0 --bind 127.0.0.1 --directory www > server.log 2>&1 &
  SERVER_PID=$!
  local i port=""
  for i in {1..50}; do
    port="$(grep -o 'port [0-9]*' server.log | grep -o '[0-9]*' || true)"
    [[ -n "$port" ]] && break
    sleep 0.1
  done
  sourceAdd "$PALE" "http://127.0.0.1:$port/lost"
  sourceAdd "$PALE" "http://127.0.0.1:$port/copy"
  run "$AUDIT" "my  lib"
  assert_success
  run "$PROJECT_ROOT/sil" auditDupes.txt
  assert_success
  assert_output --partial "[ADDED] ${NIGHT:0:12}"
  assert_output --partial "[DUPE] ${PALE:0:12}"
  assert_exists "$(storedImagePath "$PALE" png)"
}

# --- refusals ----------------------------------------------------------

@test "an existing file is not overwritten, nor one that sil can't run written" {
  makePictures
  recordFile "$PALE" "in  coming/night  sky.png"
  echo "mine" > auditDupes.txt
  run "$AUDIT" "my  lib"
  assert_failure 1
  assert_output --partial "won't be overwritten"
  assert_equal "$(cat auditDupes.txt)" "mine"
  run "$AUDIT" "my  lib" "found.md"
  assert_failure 1
  assert_not_exists "found.md"
  run "$AUDIT" "my  lib" "no such/found.txt"
  assert_failure 1
  assert_output --partial "Can't write"
}

@test "a folder that isn't a library, or is in an old layout, is refused unchanged" {
  run "$AUDIT" "in  coming"
  assert_failure 1
  assert_output --partial "Not a SIL library"
  run ls -A "in  coming"
  assert_output ""
  makePictures
  toLayout1 "$SIL_LIBRARY"
  librarySnapshot > before
  run "$AUDIT" "my  lib"
  assert_failure 1
  assert_output --partial "REBUILD"
  librarySnapshot > after
  run diff before after
  assert_success
}

@test "a library with no images or layout file has nothing to list, and gains no file" {
  rm -f "$SIL_LIBRARY/images/layout.txt"
  run "$AUDIT" "my  lib"
  assert_success
  assert_output --partial "no manifest was written"
  assert_not_exists "$SIL_LIBRARY/images/layout.txt"
}

@test "help is shown when asked for, and usage without a library" {
  run "$AUDIT" --help
  assert_success
  assert_output --partial "tools/auditDupes.sh <library> [manifest]"
  refute_output --partial "myDir"
  run "$AUDIT"
  assert_failure 1
  assert_output --partial "Give the library to audit"
}
