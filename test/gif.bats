#!/usr/bin/env bats
## Tests for src/gif.sh: exporting stored images as animated GIF (MAKEGIF)

# Each bats test runs in its own subshell, which is intended, SIL_* parameters
# are read by the sourced code, and stand-in tools are called by it
# shellcheck disable=SC2030,SC2031,SC2034,SC2317,SC2329

load test_helper

setup() {
  setup_sandbox
  myDir="$PROJECT_ROOT"
  source "$PROJECT_ROOT/src/utils.sh"
  srcLib "params"
  srcLib "library"
  srcLib "gif"
  resetParams
  SIL_LIBRARY="$TEST_SANDBOX/lib"
  initLibrary "$SIL_LIBRARY" 2> /dev/null
  DATA="$PROJECT_ROOT/test/data/images"
}

teardown() {
  teardown_sandbox
}

## Store an animated AVIF, as SHRINKVID makes, of 4 plasma frames with
## uneven times; its hash is left in avifHash
storeAvif() {
  convert -delay 10 -size 200x150 -seed 1 plasma:fractal \
    -delay 20 -size 200x150 -seed 2 plasma:fractal \
    -delay 30 -size 200x150 -seed 3 plasma:fractal \
    -delay 40 -size 200x150 -seed 4 plasma:fractal -loop 0 anim.gif
  ffmpeg -v error -i anim.gif -fps_mode passthrough -c:v libaom-av1 -crf 30 -b:v 0 \
    -cpu-used 8 -pix_fmt yuv420p -f avif anim.avif < /dev/null
  storeImage anim.avif avifHash
}

## Fail if any temporary file was left behind
assert_no_temp_files() {
  run find "$SIL_LIBRARY/.tmp" -type f -name 'sil.*'
  assert_output ""
}

# bats file_tags=REQ-15
@test "gifFolder is inside the library unless absolute or under home" {
  assert_equal "$(gifFolder)" "$SIL_LIBRARY/gifexport"
  SIL_GIFFOLDER=out/gifs/
  assert_equal "$(gifFolder)" "$SIL_LIBRARY/out/gifs"
  SIL_GIFFOLDER=/srv/gifs
  assert_equal "$(gifFolder)" /srv/gifs
  # shellcheck disable=SC2088  # The tilde is for gifFolder to expand
  SIL_GIFFOLDER='~/gifs'
  assert_equal "$(gifFolder)" "$HOME/gifs"
}

# bats test_tags=REQ-10
@test "gifIgnore adds a folder in the library to .gitignore once" {
  run grep -cx '/gifexport/' lib/.gitignore
  assert_output 1
  gifIgnore "$SIL_LIBRARY/gifexport"
  run grep -cx '/gifexport/' lib/.gitignore
  assert_output 1
  gifIgnore "$SIL_LIBRARY/out/gifs"
  gifIgnore "$SIL_LIBRARY/out/gifs"
  run grep -cx '/out/gifs/' lib/.gitignore
  assert_output 1
}

# bats test_tags=REQ-10
@test "gifIgnore leaves .gitignore alone for folders outside the library" {
  cp lib/.gitignore before
  gifIgnore "$TEST_SANDBOX/elsewhere"
  gifIgnore "$SIL_LIBRARY"
  run diff before lib/.gitignore
  assert_success
}

@test "gifSizeText compares the export with its source" {
  assert_equal "$(gifSizeText 870 100 AVIF)" "8.7x the file size of AVIF"
  assert_equal "$(gifSizeText 100 100 GIF)" "1.0x the file size of GIF"
  assert_equal "$(gifSizeText 30 100 PNG)" "0.3x the file size of PNG"
}

@test "MAKEGIF converts an animated AVIF, keeping its frame times" {
  storeAvif
  run makeGif "${avifHash:0:8}"
  assert_success
  assert_output --regexp "\[MAKEGIF\] gifexport/$avifHash\.gif \([0-9.]+x the file size of AVIF\)"
  assert_output --regexp "Fingerprint: [0-9.]+% similar to its source \([0-9]+ of 256 bits differs?\)"
  assert_equal "$(imageFormat "lib/gifexport/$avifHash.gif")" GIF
  assert_equal "$(frameDurations "lib/gifexport/$avifHash.gif" GIF)" "$(frameDurations anim.gif GIF)"
  assert_no_temp_files
}

@test "MAKEGIF copies a GIF as it is" {
  storeImage "$DATA/animated.gif" hash
  run makeGif "$hash"
  assert_success
  assert_output --partial "[MAKEGIF] gifexport/$hash.gif (a copy; already a GIF)"
  cmp "$DATA/animated.gif" "lib/gifexport/$hash.gif"
  assert_no_temp_files
}

@test "MAKEGIF makes a one-frame GIF of a still image" {
  storeImage "$DATA/plasma.png" hash
  run makeGif "$hash"
  assert_success
  assert_output --partial "the file size of PNG"
  assert_equal "$(imageFrames "lib/gifexport/$hash.gif")" 1
}

@test "MAKEGIF converts an animated WebP" {
  convert -delay 10 -size 100x80 -seed 1 plasma:fractal \
    -delay 30 -size 100x80 -seed 2 plasma:fractal -loop 0 anim.webp
  storeImage anim.webp hash
  run makeGif "$hash"
  assert_success
  assert_output --regexp "x the file size of WEBP"
  run identify -format '%T ' "lib/gifexport/$hash.gif"
  assert_output "10 30 "
  assert_no_temp_files
}

@test "MAKEGIF merges frames too short for GIF, and notes lost sound" {
  ffmpeg -v error -f lavfi -i testsrc=d=1:s=160x120:r=60 -f lavfi -i sine=d=1 \
    -c:v libx264 -pix_fmt yuv420p -shortest v.mp4 < /dev/null
  storeImage v.mp4 hash
  run makeGif "$hash"
  assert_success
  assert_output --partial "Video has sound, which GIF can't keep"
  run frameDurations "lib/gifexport/$hash.gif" GIF
  refute_output --partial "0.010000"
  assert_output --partial "0.020000"
}

@test "MAKEGIF writes to GIFFOLDER, replacing an earlier export" {
  storeImage "$DATA/animated.gif" hash
  SIL_GIFFOLDER="$TEST_SANDBOX/out"
  mkdir out
  echo old > "out/$hash.gif"
  run makeGif "$hash"
  assert_success
  assert_output --partial "[MAKEGIF] $TEST_SANDBOX/out/$hash.gif"
  cmp "$DATA/animated.gif" "out/$hash.gif"
}

# bats test_tags=REQ-13
@test "MAKEGIF exports follow SHARED" {
  storeImage "$DATA/plasma.png" hash
  makeGif "$hash" 2> /dev/null
  assert_equal "$(stat -c %a "lib/gifexport/$hash.gif")" 600
  SIL_SHARED=1
  makeGif "$hash" 2> /dev/null
  assert_equal "$(stat -c %a "lib/gifexport/$hash.gif")" 644
}

@test "MAKEGIF warns of a poor fingerprint match, but keeps the GIF" {
  storeImage "$DATA/plasma.png" hash
  ## Fingerprints of a source and export differing in every bit
  imageFingerprint() {
    if [[ "$1" == *.gif ]]; then
      printf '%s\n' "$(head -c 32 /dev/zero | tr '\0' '\377' | base64)"
    else
      printf '%s\n' "$(head -c 32 /dev/zero | base64)"
    fi
  }
  SIL_THRESHOLD=90
  run makeGif "$hash"
  assert_success
  assert_output --partial "Fingerprint: only 0.0% similar to its source (256 of 256 bits differ)"
  assert_output --partial "below THRESHOLD 90%. Kept"
  assert_file_exists "lib/gifexport/$hash.gif"
}

@test "MAKEGIF fails cleanly when ffmpeg can't convert" {
  storeAvif
  ffmpeg() { printf 'stand-in failure\n' >&2; return 1; }
  run makeGif "$avifHash"
  assert_failure
  assert_output --partial "Could not convert ${avifHash:0:12} (AVIF) to GIF"
  assert_output --partial "stand-in failure"
  assert_not_exists "lib/gifexport/$avifHash.gif"
  assert_no_temp_files
}

@test "MAKEGIF fails, exporting nothing, without exactly one matching image" {
  storeImage "$DATA/plasma.png" hash
  run makeGif ffff
  assert_failure
  assert_output --partial "No image in the library has a hash starting 'ffff'"
  assert_not_exists lib/gifexport
}

# --- through sil, on the command line and in manifests ---------------

@test "sil MAKEGIF exports from the command line" {
  "$PROJECT_ROOT/sil" LIBRARY=lib "$DATA/animated.gif" 2> /dev/null
  hash="$(sha1sum "$DATA/animated.gif" | cut -c1-40)"
  run "$PROJECT_ROOT/sil" LIBRARY=lib "GIFEXPORT=${hash:0:10}"
  assert_success
  assert_output --partial "[MAKEGIF] gifexport/$hash.gif"
  refute_output --partial "nothing more to do"
  run "$PROJECT_ROOT/sil" LIBRARY=lib MAKEGIF=ffff
  assert_failure
}

# bats test_tags=REQ-06
@test "a manifest may export several images, each at its line" {
  "$PROJECT_ROOT/sil" LIBRARY=lib "$DATA/animated.gif" "$DATA/plasma.png" 2> /dev/null
  a="$(sha1sum "$DATA/animated.gif" | cut -c1-40)"
  b="$(sha1sum "$DATA/plasma.png" | cut -c1-40)"
  printf 'GIFFOLDER=exports\nMAKEGIF=%s\nSILMAKEGIF=%s\nMAKEGIF=ffff\n' "$a" "${b:0:12}" > lib/m.txt
  run "$PROJECT_ROOT/sil" lib/m.txt
  assert_failure
  assert_output --partial "MAKEGIF $a (line 2)"
  assert_output --partial "[MAKEGIF] exports/$a.gif"
  assert_output --partial "[MAKEGIF] exports/$b.gif"
  assert_output --partial "No image in the library has a hash starting 'ffff'"
  run grep -cx '/exports/' lib/.gitignore
  assert_output 1
}

# bats test_tags=REQ-06
@test "MAKEGIF in a manifest with no library is ignored with a warning" {
  printf 'MAKEGIF=abc\n' > m.txt
  run "$PROJECT_ROOT/sil" m.txt
  assert_failure
  assert_output --partial "MAKEGIF needs a library - ignored"
}

# --- names (REQ-16) ---------------------------------------------------

# bats test_tags=REQ-16
@test "MAKEGIF names a named image's export after it, giving its hash" {
  storeImage "$DATA/plasma.png" png
  storeImage "$DATA/animated.gif" gif
  nameSet "$png" "Duck in a  Tuxedo" 2> /dev/null
  nameSet "$gif" "Spinning thing" 2> /dev/null
  run makeGif "$png"
  assert_success
  assert_output --partial "[MAKEGIF] gifexport/Duck in a  Tuxedo.gif (${png:0:12}; "
  assert_file_exists "lib/gifexport/Duck in a  Tuxedo.gif"
  run makeGif "${gif:0:8}"
  assert_success
  assert_output --partial "[MAKEGIF] gifexport/Spinning thing.gif (${gif:0:12}; a copy; already a GIF)"
  cmp "$DATA/animated.gif" "lib/gifexport/Spinning thing.gif"
  assert_not_exists "lib/gifexport/$png.gif"
  assert_not_exists "lib/gifexport/$gif.gif"
}

# bats test_tags=REQ-16
@test "MAKEGIF numbers the exports of images sharing a name" {
  storeImage "$DATA/plasma.png" png
  storeImage "$DATA/animated.gif" gif
  nameSet "$png" "Duck" 2> /dev/null
  nameSet "$gif" "duck" 2> /dev/null
  makeGif "$png" 2> /dev/null
  makeGif "$gif" 2> /dev/null
  run find lib/gifexport -name '*.gif' -printf '%f\n'
  if [[ "$png" < "$gif" ]]; then
    assert_line "Duck~1.gif"
    assert_line "duck~2.gif"
  else
    assert_line "duck~1.gif"
    assert_line "Duck~2.gif"
  fi
  assert_equal "${#lines[@]}" 2
}

# bats test_tags=REQ-16
@test "sil exports named images, with spaces in every path" {
  local lib="$TEST_SANDBOX/my lib"
  mkdir "my pics"
  cp "$DATA/plasma.png" "my pics/Dog  photo.png"
  "$PROJECT_ROOT/sil" LIBRARY="$lib" NAME="Dog  photo" "my pics/Dog  photo.png" 2> /dev/null
  png="$(sha1sum "$DATA/plasma.png" | cut -c1-40)"
  run "$PROJECT_ROOT/sil" LIBRARY="$lib" GIFFOLDER="my gifs" MAKEGIF="${png:0:6}"
  assert_success
  assert_output --partial "[MAKEGIF] my gifs/Dog photo.gif (${png:0:12}; "
  assert_file_exists "$lib/my gifs/Dog photo.gif"
  printf 'GIFFOLDER=~/exported  gifs\nMAKEGIF=%s\n' "${png:0:6}" > "my pics/my list.txt"
  HOME="$TEST_SANDBOX" run "$PROJECT_ROOT/sil" LIBRARY="$lib" "my pics/my list.txt"
  assert_success
  assert_file_exists "$TEST_SANDBOX/exported  gifs/Dog photo.gif"
}

# bats test_tags=REQ-15
@test "MAKEGIF refuses audio, as there is nothing to show" {
  makeClip mp3 "a  song.mp3"
  local id
  storeImage "a  song.mp3" id
  run makeGif "${id:0:10}"
  assert_failure
  assert_output --partial "[!] MAKEGIF: $id.mp3 is audio, which has nothing to show as a GIF"
  assert_file_not_exists "$SIL_LIBRARY/gifexport"
}
