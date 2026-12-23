#!/usr/bin/env bats
## Tests for src/shrink.sh. Images are generated with ImageMagick's
## plasma, which compresses poorly and so makes large PNGs

# Each bats test runs in its own subshell, which is intended, SIL_* parameters
# are read by the sourced code, and stand-in tools are called by it
# shellcheck disable=SC2030,SC2031,SC2034,SC2317

load test_helper

setup() {
  setup_sandbox
  myDir="$PROJECT_ROOT"
  source "$PROJECT_ROOT/src/utils.sh"
  srcLib "params"
  srcLib "shrink"
  resetParams
  ## Temp files then go to $TEST_SANDBOX/.tmp, where tests can see them
  SIL_LIBRARY="$TEST_SANDBOX"
  SIL_SHRINK=$(( 100 * 1024 ))
  convert -size 600x400 -seed 1 plasma:fractal big.png
}

teardown() {
  teardown_sandbox
}

## Write a 4 frame plasma animation, with uneven frame times
makeAnimation() {
  convert -delay 10 -size 200x150 -seed 1 plasma:fractal \
    -delay 20 -size 200x150 -seed 2 plasma:fractal \
    -delay 30 -size 200x150 -seed 3 plasma:fractal \
    -delay 40 -size 200x150 -seed 4 plasma:fractal -loop 0 "$1"
}

## Fail if any temporary file was left behind
assert_no_temp_files() {
  [[ -d "$TEST_SANDBOX/.tmp" ]] || return 0
  run find "$TEST_SANDBOX/.tmp" -type f
  assert_output ""
}

# bats file_tags=REQ-07
@test "SHRINK of 0 keeps the original untouched" {
  SIL_SHRINK=0
  shrinkImage big.png kept
  assert_equal "$kept" big.png
  assert_no_temp_files
}

@test "files under SHRINK x SHRINKTRIGGER are not shrunk" {
  SIL_SHRINK=$(( 1024 * 1024 ))
  shrinkImage big.png kept
  assert_equal "$kept" big.png
  [[ "$_silShrinkNote" == "As is ("*" < 2.0 MB)" ]]
  assert_no_temp_files
}

@test "SHRINKTRIGGER sets how large an image must be to be shrunk" {
  local bytes
  bytes="$(stat -c %s big.png)"
  SIL_SHRINK="$bytes"
  ## Exactly at the trigger, so it is tried, whether or not it saves enough
  SIL_SHRINKTRIGGER=1
  shrinkImage big.png kept
  [[ "$_silShrinkNote" != "As is ("[0-9]* ]]
  ## Just under the trigger, so it is not
  SIL_SHRINKTRIGGER=1.01
  shrinkImage big.png kept
  assert_equal "$kept" big.png
  [[ "$_silShrinkNote" == "As is ("[0-9]*" < "* ]]
}

@test "large image is shrunk to about the target and verified" {
  shrinkImage big.png kept
  assert_not_equal "$kept" big.png
  assert_file_exists big.png
  run imageFormat "$kept"
  assert_output JPEG
  local bytes
  bytes="$(stat -c %s "$kept")"
  (( bytes <= SIL_SHRINK ))
  [[ "$_silShrinkNote" =~ " -> "[0-9.]+" KB (saved "[0-9]+"%, PSNR "[0-9.]+" dB)"$ ]]
}

@test "resolution is kept when SHRINK is met at SHRINKMINQUAL" {
  shrinkImage big.png kept
  run identify -format '%wx%h' "$kept"
  assert_output 600x400
  [[ "$_silShrinkNote" != *resized* ]]
}

@test "resolution is reduced when SHRINK would go under SHRINKMINQUAL" {
  ## At full resolution, 25 KB needs a JPEG quality of about 68
  SIL_SHRINK=$(( 25 * 1024 ))
  SIL_SHRINKMINQUAL=80
  shrinkImage big.png kept
  assert_not_equal "$kept" big.png
  local w h q bytes
  read -r w h q <<< "$(identify -format '%w %h %Q' "$kept")"
  (( w < 600 && h < 400 ))
  (( q >= 80 ))
  bytes="$(stat -c %s "$kept")"
  (( bytes <= SIL_SHRINK ))
  [[ "$_silShrinkNote" == *", resized 600x400 -> ${w}x${h} (quality $q)" ]]
  run find "$TEST_SANDBOX/.tmp" -type f
  assert_output "$kept"
}

@test "resolution isn't reduced below 16 pixels to meet SHRINK" {
  ## No JPEG of 16x16 pixels or more fits in 300 bytes at quality 80
  SIL_SHRINK=300
  SIL_SHRINKMINQUAL=80
  ## A 300 byte JPEG of 600x400 is rightly too damaged to pass the check
  SIL_SHRINKMINPSNR=0
  shrinkImage big.png kept 2> err.txt || :
  run cat err.txt
  assert_output --regexp "SHRINK can't be met at SHRINKMINQUAL 80 above 16 pixels; keeping JPEG quality [0-9]+"
  # The full resolution JPEG is kept, as small as ImageMagick could make it
  [[ "$_silShrinkNote" != *", resized "* ]]
  run identify -format '%wx%h' "$kept"
  assert_output 600x400
  run find "$TEST_SANDBOX/.tmp" -type f
  assert_output "$kept"
}

# bats test_tags=UI-04
@test "a rejected shrink reports a SHRINKMINQUAL resize among what it measured" {
  SIL_SHRINK=$(( 25 * 1024 ))
  SIL_SHRINKMINQUAL=80
  SIL_SHRINKMINPSNR=99
  local rc=0
  shrinkImage big.png kept 2> /dev/null || rc=$?
  assert_equal "$rc" 2
  mapfile -t lines <<< "$_silShrinkFailDetail"
  assert_equal "${#lines[@]}" 3
  assert_regex "${lines[0]}" "^PSNR [0-9.]+ dB <- below SHRINKMINPSNR$"
  assert_regex "${lines[1]}" "^[0-9.]+ [KM]?B -> [0-9.]+ KB, resized 600x400 -> [0-9]+x[0-9]+ \(quality [0-9]+\)$"
  assert_equal "${lines[2]}" "SHRINKMINPSNR=99   SHRINK=25KB   SHRINKMINQUAL=80"
  assert_equal "$_silFailHints" "SHRINK SHRINKMINPSNR SHRINKMINQUAL"
  assert_no_temp_files
}

@test "SHRINKMINQUAL of 0 never reduces resolution" {
  SIL_SHRINK=$(( 25 * 1024 ))
  SIL_SHRINKMINQUAL=0
  shrinkImage big.png kept
  run identify -format '%wx%h' "$kept"
  assert_output 600x400
}

@test "if ImageMagick can't resize, the full resolution JPEG is kept" {
  SIL_SHRINK=$(( 25 * 1024 ))
  SIL_SHRINKMINQUAL=80
  convert() {
    [[ "$*" == *-resize* ]] && return 1
    command convert "$@"
  }
  shrinkImage big.png kept 2> err.txt
  run identify -format '%wx%h' "$kept"
  assert_output 600x400
  run cat err.txt
  assert_output --partial "could not resize the image"
  run find "$TEST_SANDBOX/.tmp" -type f
  assert_output "$kept"
}

@test "too little saving keeps the original" {
  SIL_SHRINKMINSAVE=100
  shrinkImage big.png kept
  assert_equal "$kept" big.png
  [[ "$_silShrinkNote" == "As is (saves only "*"% < SHRINKMINSAVE 100%)" ]]
  assert_no_temp_files
}

@test "transparent images are not shrunk without FLATTEN" {
  convert big.png -alpha set -channel A -evaluate set 50% +channel alpha.png
  shrinkImage alpha.png kept
  assert_equal "$kept" alpha.png
  [[ "$_silShrinkNote" == *"set FLATTEN"* ]]
  assert_no_temp_files
}

@test "FLATTEN shrinks transparent images and cleans up" {
  convert big.png -alpha set -channel A -evaluate set 50% +channel alpha.png
  SIL_FLATTEN=1
  shrinkImage alpha.png kept
  assert_not_equal "$kept" alpha.png
  [[ "$_silShrinkNote" == *", flattened onto white" ]]
  run hasTransparency "$kept"
  assert_failure
  ## Only the kept JPEG remains; the flattened copy is gone
  run find "$TEST_SANDBOX/.tmp" -type f
  assert_output "$kept"
}

@test "FLATTEN verifies against the flattened image" {
  ## A disc on a fully transparent background: flattening onto white
  ## changes the fingerprint, so checking against the original would fail
  convert big.png \( -size 600x400 xc:black -fill white \
    -draw 'circle 300,200 300,40' \) -alpha off -compose CopyOpacity \
    -composite disc.png
  SIL_FLATTEN=1
  shrinkImage disc.png kept
  assert_not_equal "$kept" disc.png
}

@test "animations are not shrunk without SHRINKVID" {
  makeAnimation anim.gif
  SIL_SHRINK=1
  shrinkImage anim.gif kept
  assert_equal "$kept" anim.gif
  assert_equal "$_silShrinkNote" "As is (animated; SHRINKVID is off)"
  assert_no_temp_files
}

# bats test_tags=UI-04
@test "a conversion that damages the image is rejected" {
  convert -size 600x400 -seed 9 plasma:fractal other.png
  ## Stand-in convert whose JPEG encoding produces a different picture
  convert() {
    if [[ "$*" == *jpeg:extent* ]]; then
      command convert other.png -quality 50 "${@: -1}"
    else
      command convert "$@"
    fi
  }
  local rc=0
  shrinkImage big.png kept 2> /dev/null || rc=$?
  assert_equal "$rc" 2
  ## What failed, what was measured, and the settings involved (UI-04)
  mapfile -t lines <<< "$_silShrinkFailDetail"
  assert_equal "${#lines[@]}" 3
  assert_regex "${lines[0]}" "^PSNR [0-9.]+ dB <- below SHRINKMINPSNR$"
  assert_regex "${lines[1]}" "^[0-9.]+ [KM]?B -> [0-9.]+ KB, JPEG quality [0-9]+$"
  assert_equal "${lines[2]}" "SHRINKMINPSNR=30   SHRINK=100KB   SHRINKMINQUAL=${SIL_SHRINKMINQUAL}"
  assert_no_temp_files
}

@test "SHRINKMINPSNR of 0 skips the check" {
  convert -size 600x400 -seed 9 plasma:fractal other.png
  ## Stand-in convert whose JPEG encoding produces a different picture
  convert() {
    if [[ "$*" == *jpeg:extent* ]]; then
      command convert other.png -quality 50 "${@: -1}"
    else
      command convert "$@"
    fi
  }
  SIL_SHRINKMINPSNR=0
  shrinkImage big.png kept
  assert_not_equal "$kept" big.png
  [[ "$_silShrinkNote" == *"(saved "*"%)" ]]
}

## Regression: a flat background whose shade sits on findimagedupes'
## black/white cut flips about 90 fingerprint bits under any JPEG
## re-encoding, so the fingerprint check this replaced rejected this
## sound shrink
@test "a shrink of an image with a flat background is kept" {
  convert -size 400x400 'xc:gray(42)' \( -size 300x300 -seed 3 plasma:fractal \) \
    -gravity center -composite flat.png
  SIL_SHRINK=$(( 30 * 1024 ))
  shrinkImage flat.png kept
  assert_not_equal "$kept" flat.png
  [[ "$_silShrinkNote" == *", PSNR "*" dB)"* ]]
}

@test "imagePsnr reports identical images" {
  cp big.png copy.png
  run imagePsnr big.png copy.png
  assert_success
  assert_output identical
  assert_no_temp_files
}

@test "imagePsnr crops padding off a larger copy" {
  convert -size 201x151 -seed 1 plasma:fractal odd.png
  convert odd.png -background white -extent 202x152 padded.png
  run imagePsnr odd.png padded.png
  assert_output identical
}

@test "imagePsnr compares a smaller copy with the reference at its size" {
  convert big.png -resize 50% -quality 90 half.jpg
  run imagePsnr big.png half.jpg
  assert_success
  assert_output --regexp '^[0-9]+\.[0-9]$'
  awk -v p="$output" 'BEGIN { exit !(p >= 30) }'
}

@test "imagePsnr scales a larger second image to the first" {
  convert big.png -resize 50% -quality 90 half.jpg
  run imagePsnr half.jpg big.png
  assert_success
  assert_output --regexp '^[0-9]+\.[0-9]$'
  awk -v p="$output" 'BEGIN { exit !(p >= 30) }'
}

@test "imagePsnr crops padding off a larger first image" {
  convert -size 201x151 -seed 1 plasma:fractal odd.png
  convert odd.png -background white -extent 202x152 padded.png
  run imagePsnr padded.png odd.png
  assert_output identical
}

@test "imagePsnr compares transparent images on white" {
  convert -size 100x100 xc:none -fill red -draw 'circle 50,50 50,20' alpha.png
  convert alpha.png -background white -flatten flat.png
  run imagePsnr alpha.png flat.png
  assert_output identical
}

@test "imagePsnr fails on an unreadable image" {
  echo "not an image" > bad.png
  run imagePsnr big.png bad.png
  assert_failure
  assert_no_temp_files
}

@test "if ImageMagick can't shrink, the original is kept, with a warning" {
  convert() {
    if [[ "$*" == *jpeg:extent* ]]; then
      echo "stand-in failure" >&2
      return 1
    fi
    command convert "$@"
  }
  shrinkImage big.png kept 2> err.txt
  assert_equal "$kept" big.png
  run cat err.txt
  assert_output --partial "could not shrink the image, keeping original"
  assert_output --partial "stand-in failure"
  assert_no_temp_files
}

@test "if ImageMagick can't flatten, the original is kept, with a warning" {
  convert big.png -alpha set -channel A -evaluate set 50% +channel alpha.png
  convert() {
    if [[ "$*" == *-flatten* ]]; then
      return 1
    fi
    command convert "$@"
  }
  SIL_FLATTEN=1
  shrinkImage alpha.png kept 2> err.txt
  assert_equal "$kept" alpha.png
  run cat err.txt
  assert_output --partial "could not flatten the image, keeping original"
  assert_no_temp_files
}

@test "a shrunk copy that can't be compared is rejected" {
  imagePsnr() { return 1; }
  local rc=0
  shrinkImage big.png kept 2> /dev/null || rc=$?
  assert_equal "$rc" 2
  assert_equal "$_silShrinkFailDetail" "Shrunk copy could not be compared with the original"
  assert_equal "$kept" big.png
  assert_no_temp_files
}

# --- MAXEDGE -----------------------------------------------------------

## Fail unless an image has this format and these dimensions
## Arguments: $1 - image; $2 - eg 'PNG 300x200'
assert_image() {
  assert_equal "$(imageFormat "$1") $(imageDimensions "$1")" "$2"
}

@test "MAXEDGE scales down the longest edge, with SHRINK off, keeping the format" {
  SIL_SHRINK=0
  SIL_MAXEDGE=300
  shrinkImage big.png kept
  assert_image "$kept" "PNG 300x200"
  assert_equal "${kept##*.}" png
  assert_regex "$_silShrinkNote" "^resized 600x400 -> 300x200, [0-9.]+ [KM]B -> [0-9.]+ [KM]B \((identical|PSNR [0-9.]+ dB)\)$"
  assert_image big.png "PNG 600x400"
  run find "$TEST_SANDBOX/.tmp" -type f
  assert_output "$kept"
  ## Height, when that is the longest
  convert big.png -rotate 90 "tall one.png"
  shrinkImage "tall one.png" kept
  assert_image "$kept" "PNG 200x300"
}

@test "an image within MAXEDGE is left as it is, never enlarged" {
  SIL_SHRINK=0
  local edge
  for edge in 600 5000; do
    SIL_MAXEDGE="$edge"
    shrinkImage big.png kept
    assert_equal "$kept" big.png
    assert_equal "$_silShrinkNote" ""
  done
  assert_no_temp_files
}

@test "MAXEDGE is strict: SHRINKTRIGGER and SHRINKMINSAVE don't apply" {
  SIL_SHRINK=0
  SIL_SHRINKTRIGGER=1000
  SIL_SHRINKMINSAVE=100
  SIL_MAXEDGE=599
  shrinkImage big.png kept
  assert_image "$kept" "PNG 599x399"
}

@test "MAXEDGE keeps a JPEG's quality" {
  SIL_SHRINK=0
  SIL_MAXEDGE=300
  convert big.png -quality 71 q.jpg
  shrinkImage q.jpg kept
  assert_image "$kept" "JPEG 300x200"
  assert_equal "$(identify -format '%Q' "$kept")" 71
}

@test "MAXEDGE keeps the format of WebP, GIF, BMP, TIFF and AVIF, whatever the file is called" {
  SIL_SHRINK=0
  SIL_MAXEDGE=301
  local -A made=([webp]=WEBP [gif]=GIF [bmp]=BMP3 [tif]=TIFF)
  local ext
  for ext in "${!made[@]}"; do
    convert big.png "${made[$ext]}:a  file"
    shrinkImage "a  file" kept
    assert_image "$kept" "${made[$ext]} 301x201"
    assert_equal "${kept##*.}" "$ext"
  done
  ffmpeg -v error -y -i big.png -c:v libaom-av1 -still-picture 1 -crf 10 -f avif "a  file" < /dev/null
  shrinkImage "a  file" kept
  assert_image "$kept" "AVIF 301x201"
  assert_equal "$(file -b --mime-type "$kept")" image/avif
}

@test "MAXEDGE keeps lossless WebP lossless" {
  SIL_SHRINK=0
  SIL_MAXEDGE=300
  convert big.png -define webp:lossless=true big.webp
  shrinkImage big.webp kept
  LC_ALL=C grep -qaF VP8L "$kept"
}

@test "MAXEDGE keeps transparency; an AVIF with it becomes a PNG, with a note" {
  SIL_SHRINK=0
  SIL_MAXEDGE=300
  convert big.png -alpha set -channel A -evaluate set 50% +channel alpha.png
  shrinkImage alpha.png kept
  assert_image "$kept" "PNG 300x200"
  hasTransparency "$kept"
  ## Not every ffmpeg can write a transparent AVIF, so stand in for one
  imageFormat() { [[ "$1" == alpha.png ]] && printf 'AVIF\n' || printf 'PNG\n'; }
  shrinkImage alpha.png kept 2> err.txt
  assert_equal "${kept##*.}" png
  hasTransparency "$kept"
  run cat err.txt
  assert_output --partial "[i] AVIF has transparency"
}

@test "MAXEDGE leaves animations alone" {
  makeAnimation anim.gif
  SIL_SHRINK=0
  SIL_MAXEDGE=100
  shrinkImage anim.gif kept
  assert_equal "$kept" anim.gif
  assert_no_temp_files
}

@test "MAXEDGE then SHRINK: one JPEG, made from the resized pixels" {
  SIL_MAXEDGE=500
  SIL_SHRINK=$(( 40 * 1024 ))
  convert() {
    printf '%s\n' "$*" >> convert.log
    command convert "$@"
  }
  convert big.png -quality 95 big.jpg
  shrinkImage big.jpg kept
  assert_image "$kept" "JPEG 500x333"
  (( $(stat -c %s "$kept") <= SIL_SHRINK ))
  assert_regex "$_silShrinkNote" "^resized 600x400 -> 500x333, .* KB \(saved [0-9]+%, PSNR [0-9.]+ dB\)$"
  run grep jpeg:extent convert.log
  assert_output --regexp "^$TEST_SANDBOX/\.tmp/sil\.[^ /]*\.miff\[0\] "
  run find "$TEST_SANDBOX/.tmp" -type f
  assert_output "$kept"
}

@test "SHRINKTRIGGER is measured from the resized image, which is then kept" {
  SIL_MAXEDGE=100
  (( $(stat -c %s big.png) > 2 * SIL_SHRINK ))
  shrinkImage big.png kept
  assert_image "$kept" "PNG 100x67"
  assert_regex "$_silShrinkNote" "^resized 600x400 -> 100x67, .*, not shrunk \([0-9.]+ KB < 200.0 KB\)$"
}

@test "SHRINKMINQUAL can reduce the dimensions below MAXEDGE" {
  SIL_MAXEDGE=500
  SIL_SHRINK=$(( 15 * 1024 ))
  SIL_SHRINKMINQUAL=80
  shrinkImage big.png kept
  (( $(identify -format '%w' "$kept") < 500 ))
  assert_regex "$_silShrinkNote" "^resized 600x400 -> 500x333, .*, resized 500x333 -> [0-9]+x[0-9]+ \(quality [0-9]+\)$"
}

@test "a transparent image is resized when SHRINK leaves it, and says why" {
  convert big.png -alpha set -channel A -evaluate set 50% +channel alpha.png
  SIL_MAXEDGE=500
  SIL_SHRINK=1024
  shrinkImage alpha.png kept
  assert_image "$kept" "PNG 500x333"
  [[ "$_silShrinkNote" == *", not shrunk (transparent; set FLATTEN to shrink onto white)" ]]
}

# bats test_tags=UI-04
@test "a resized copy too far from the original is rejected, naming MAXEDGE" {
  SIL_SHRINK=0
  SIL_MAXEDGE=300
  SIL_SHRINKMINPSNR=99
  convert big.png -quality 60 q.jpg
  local rc=0
  shrinkImage q.jpg kept 2> /dev/null || rc=$?
  assert_equal "$rc" 2
  mapfile -t lines <<< "$_silShrinkFailDetail"
  assert_regex "${lines[0]}" "^PSNR [0-9.]+ dB <- below SHRINKMINPSNR$"
  assert_regex "${lines[1]}" "^resized 600x400 -> 300x200, "
  assert_equal "${lines[2]}" "SHRINKMINPSNR=99   MAXEDGE=300"
  assert_equal "$_silFailHints" "MAXEDGE SHRINKMINPSNR"
  assert_no_temp_files
  ## With SHRINK too, its rejected JPEG names both
  SIL_SHRINK=$(( 10 * 1024 ))
  rc=0
  shrinkImage big.png kept 2> /dev/null || rc=$?
  assert_equal "$rc" 2
  mapfile -t lines <<< "$_silShrinkFailDetail"
  assert_regex "${lines[1]}" "^resized 600x400 -> 300x200, "
  assert_regex "${lines[2]}" "SHRINK=10KB .*MAXEDGE=300$"
  assert_no_temp_files
  SIL_SHRINK=0
  SIL_SHRINKMINPSNR=0
  shrinkImage q.jpg kept
  assert_image "$kept" "JPEG 300x200"
}

@test "if the image can't be resized, it is kept at full dimensions, with a warning" {
  SIL_SHRINK=0
  SIL_MAXEDGE=300
  convert() { echo "stand-in failure" >&2; return 1; }
  shrinkImage big.png kept 2> err.txt
  assert_equal "$kept" big.png
  run cat err.txt
  assert_output --partial "could not be resized to MAXEDGE, keeping its full dimensions"
  assert_output --partial "stand-in failure"
  assert_no_temp_files
}

# --- SHRINKVID ---------------------------------------------------------

@test "SHRINKVID shrinks an animated GIF to AVIF, keeping its timing" {
  makeAnimation anim.gif
  SIL_SHRINK=0
  SIL_SHRINKVID=LOW
  shrinkImage anim.gif kept
  assert_not_equal "$kept" anim.gif
  run imageFormat "$kept"
  assert_output AVIF
  [[ "$_silShrinkNote" == *" AVIF (saved "* ]]
  assert_equal "$(frameDurations "$kept" AVIF)" "$(frameDurations anim.gif GIF)"
  (( $(stat -c %s "$kept") < $(stat -c %s anim.gif) ))
}

@test "SHRINKVID shrinks an animated WebP to AVIF, keeping its timing" {
  makeAnimation anim.gif
  convert anim.gif -quality 95 anim.webp
  SIL_SHRINKVID=MEDIUM
  shrinkImage anim.webp kept
  run imageFormat "$kept"
  assert_output AVIF
  ## Plus an unseen 0.01 second frame at the end (see encodeAnimation)
  assert_equal "$(frameDurations "$kept" AVIF | awk '{ printf "%.2f\n", $1 }')" \
    "$(frameDurations anim.webp WEBP; echo 0.01)"
  ## Only the kept AVIF remains; the extracted frames are gone
  run find "$TEST_SANDBOX/.tmp" -mindepth 1
  assert_output "$kept"
}

@test "SHRINKVID shrinks an animated WebP whatever the library is called" {
  makeAnimation anim.gif
  convert anim.gif -quality 95 anim.webp
  SIL_SHRINKVID=LOW
  local lib
  for lib in "with space" "it's" "per%cent"; do
    SIL_LIBRARY="$TEST_SANDBOX/$lib"
    shrinkImage anim.webp kept
    assert_equal "${kept#"$SIL_LIBRARY"/}" ".tmp/${kept##*/}"
    run imageFormat "$kept"
    assert_output AVIF
  done
}

@test "the AVIF loops forever, as GIFs and WebPs do" {
  makeAnimation anim.gif
  ffmpeg() {
    printf '%s\n' "$*" >> ffmpeg.log
    command ffmpeg "$@"
  }
  SIL_SHRINKVID=LOW
  shrinkImage anim.gif kept
  run grep -c -- '-loop 0 -f avif' ffmpeg.log
  assert_output 1
}

@test "if ffmpeg can't shrink an animation, the original is kept, with a warning" {
  makeAnimation anim.gif
  ffmpeg() {
    if [[ "$*" == *" avif "* ]]; then
      echo "stand-in failure" >&2
      return 1
    fi
    command ffmpeg "$@"
  }
  SIL_SHRINKVID=LOW
  shrinkImage anim.gif kept 2> err.txt
  assert_equal "$kept" anim.gif
  run cat err.txt
  assert_output --partial "ffmpeg could not shrink the animation, keeping original"
  assert_output --partial "stand-in failure"
  assert_no_temp_files
}

@test "if a WebP's frames can't be read, the original is kept, with a warning" {
  makeAnimation anim.gif
  convert anim.gif anim.webp
  convert() {
    if [[ "$*" == *f%05d.png* ]]; then
      return 1
    fi
    command convert "$@"
  }
  SIL_SHRINKVID=LOW
  shrinkImage anim.webp kept 2> err.txt
  assert_equal "$kept" anim.webp
  run cat err.txt
  assert_output --partial "could not read the animation frames, keeping original"
  run find "$TEST_SANDBOX/.tmp" -mindepth 1
  assert_output ""
}

@test "SHRINKVID shrinks a video to AVIF, warning that sound is lost" {
  ffmpeg -v error -f lavfi -i testsrc=size=320x240:rate=10:duration=2 \
    -f lavfi -i sine=d=2 -c:v libx264 -crf 10 -pix_fmt yuv420p -shortest v.mp4
  SIL_SHRINK=0
  SIL_SHRINKVID=LOW
  shrinkImage v.mp4 kept 2> err.txt
  run cat err.txt
  assert_output --partial "Video has sound, which AVIF will lose"
  run imageFormat "$kept"
  assert_output AVIF
  run hasAudio "$kept"
  assert_failure
  assert_equal "$(frameDurations "$kept" AVIF)" "$(frameDurations v.mp4 MP4)"
}

@test "SHRINKVID off leaves a video as is" {
  ffmpeg -v error -f lavfi -i testsrc=size=160x120:rate=10:duration=1 \
    -c:v libvpx-vp9 v.webm
  shrinkImage v.webm kept
  assert_equal "$kept" v.webm
  assert_equal "$_silShrinkNote" "As is (animated; SHRINKVID is off)"
  assert_no_temp_files
}

@test "SHRINKVID leaves still images to SHRINK" {
  SIL_SHRINK=0
  SIL_SHRINKVID=LOW
  shrinkImage big.png kept
  assert_equal "$kept" big.png
  assert_no_temp_files
}

@test "SHRINKVID warns about lost transparency, and shrinks onto white" {
  convert -size 200x150 -seed 1 plasma:fractal -fill none -draw 'color 0,0 reset' \
    -alpha set -channel A -fx 'i < w/2 ? 0 : 1' +channel -duplicate 3 \
    -set delay 20 -set dispose background anim.gif
  SIL_SHRINKVID=LOW
  shrinkImage anim.gif kept 2> err.txt
  run cat err.txt
  assert_output --partial "transparency, which AVIF will lose"
  [[ "$_silShrinkNote" == *" AVIF (saved "* ]]
}

@test "SHRINKVID keeps the original when it saves too little" {
  makeAnimation anim.gif
  SIL_SHRINKVID=HIGH
  SIL_SHRINKMINSAVE=100
  shrinkImage anim.gif kept
  assert_equal "$kept" anim.gif
  [[ "$_silShrinkNote" == "As is (saves only "* ]]
  assert_no_temp_files
}

@test "SHRINKVID leaves animations in other formats unchanged" {
  makeAnimation anim.gif
  ffmpeg -v error -i anim.gif -fps_mode passthrough -c:v libaom-av1 \
    -pix_fmt yuv420p anim.avif
  SIL_SHRINKVID=LOW
  shrinkImage anim.avif kept
  assert_equal "$kept" anim.avif
  assert_equal "$_silShrinkNote" "As is (animated AVIF)"
  assert_no_temp_files
}

@test "an animation conversion that damages the image is rejected" {
  makeAnimation anim.gif
  convert -size 200x150 -seed 9 plasma:fractal -duplicate 3 -set delay 25 other.gif
  ## Stand-in ffmpeg whose AVIF encoding is of a different animation
  ffmpeg() {
    if [[ "$*" == *" avif "* ]]; then
      command ffmpeg -v error -y -i other.gif -c:v libaom-av1 -pix_fmt yuv420p \
        -f avif "${@: -1}"
    else
      command ffmpeg "$@"
    fi
  }
  SIL_SHRINKVID=LOW
  local rc=0
  shrinkImage anim.gif kept 2> /dev/null || rc=$?
  assert_equal "$rc" 2
  mapfile -t lines <<< "$_silShrinkFailDetail"
  assert_regex "${lines[0]}" "^PSNR [0-9.]+ dB <- below SHRINKVIDPSNR$"
  assert_regex "${lines[1]}" "^.* -> .* AVIF$"
  assert_equal "${lines[2]}" "SHRINKVIDPSNR=18   SHRINKVID=LOW"
  assert_equal "$_silFailHints" "SHRINKVIDPSNR SHRINKVID"
  assert_no_temp_files
}

@test "animations are checked against SHRINKVIDPSNR, not SHRINKMINPSNR" {
  makeAnimation anim.gif
  SIL_SHRINKVID=HIGH
  SIL_SHRINKMINSAVE=0
  SIL_SHRINKMINPSNR=99
  shrinkImage anim.gif kept
  assert_not_equal "$kept" anim.gif
  [[ "$_silShrinkNote" == *" AVIF (saved "*"%, PSNR "*" dB)" ]]
  SIL_SHRINKVIDPSNR=99
  local rc=0
  shrinkImage anim.gif kept 2> /dev/null || rc=$?
  assert_equal "$rc" 2
  assert_regex "$_silShrinkFailDetail" "SHRINKVIDPSNR=99   SHRINKVID=HIGH$"
  ## SHRINKVID is already at its best, so only SHRINKVIDPSNR is advised
  assert_equal "$_silFailHints" "SHRINKVIDPSNR"
}

# --- MAXVIDEDGE --------------------------------------------------------

## Write a 0.8 second test clip, 320x180, with a tone for sound
# Arguments:
#   $1 - Output file
#   $@ - Further ffmpeg output options, eg the codecs
makeVideo() {
  local out="$1"
  shift
  ffmpeg -v error -nostdin -y -f lavfi -i testsrc=size=320x180:rate=10:duration=0.8 \
    -f lavfi -i sine=duration=0.8 -pix_fmt yuv420p "$@" "$out"
}

## Write a clip as a phone records HDR: HEVC, 10-bit, HDR10 metadata
makeHdr() {
  makeVideo "$1" -vf scale=out_color_matrix=bt2020 -pix_fmt yuv420p10le -c:v libx265 \
    -x265-params "log-level=error:master-display=G(13250,34500)B(7500,3000)R(34000,16000)WP(15635,16450)L(10000000,50):max-cll=1000,400" \
    -color_range tv -color_primaries bt2020 -color_trc smpte2084 -colorspace bt2020nc
}

## Show a video stream's codec, dimensions and any further entries given
videoInfo() {
  ffprobe -v error -select_streams V:0 -show_entries "stream=codec_name,width,height${2:+,$2}" \
    -of csv=p=0 "$1"
}

## Show a checksum of a file's sound, as encoded
soundSum() {
  ffmpeg -v error -nostdin -i "$1" -map 0:a -c copy -f md5 -
}

@test "MAXVIDEDGE resizes a video in its own format, copying its sound" {
  local kind
  local -A want=([mp4]=h264 [mov]=h264 [webm]=vp9)
  makeVideo "a  clip.mp4" -c:v libx264
  makeVideo "a  clip.mov" -c:v libx264 -c:a pcm_s16le
  makeVideo "a  clip.webm" -c:v libvpx-vp9 -c:a libopus
  SIL_SHRINK=0
  SIL_MAXVIDEDGE=160
  for kind in mp4 mov webm; do
    shrinkImage "a  clip.$kind" kept
    assert_equal "$(videoInfo "$kept")" "${want[$kind]},160,90"
    assert_equal "$(imageFormat "$kept")" "${kind^^}"
    assert_equal "$(soundSum "$kept")" "$(soundSum "a  clip.$kind")"
    assert_regex "$_silShrinkNote" "^resized 320x180 -> 160x90, .* -> .* \(PSNR [0-9.]+ dB\)$"
    rm -- "$kept"
  done
  assert_no_temp_files
}

@test "a video within MAXVIDEDGE, or with it off, is left as it is" {
  local edge
  makeVideo v.mp4 -c:v libx264
  SIL_SHRINK=0
  for edge in 0 320 4000; do
    SIL_MAXVIDEDGE="$edge"
    shrinkImage v.mp4 kept
    assert_equal "$kept" v.mp4
  done
  ## MAXEDGE is for still images
  SIL_MAXVIDEDGE=0
  SIL_MAXEDGE=160
  shrinkImage v.mp4 kept
  assert_equal "$kept" v.mp4
  assert_no_temp_files
}

@test "MAXVIDEDGE leaves still images alone" {
  SIL_SHRINK=0
  SIL_MAXVIDEDGE=160
  shrinkImage big.png kept
  assert_equal "$kept" big.png
  assert_no_temp_files
}

@test "MAXVIDEDGE is strict, and gives even dimensions" {
  makeVideo v.mp4 -c:v libx264 -crf 45
  SIL_SHRINK=0
  SIL_SHRINKMINSAVE=100
  SIL_MAXVIDEDGE=319
  shrinkImage v.mp4 kept
  assert_equal "$(videoInfo "$kept")" h264,318,180
  ## A better encoding of a poor original: a larger file, yet kept
  (( $(stat -c %s "$kept") > $(stat -c %s v.mp4) ))
  SIL_SHRINKVID=HIGH
  shrinkImage v.mp4 kept 2> /dev/null
  assert_equal "$(imageFormat "$kept")" AVIF
  assert_equal "$(videoInfo "$kept")" av1,318,180
  [[ "$_silShrinkNote" == "resized 320x180 -> 318x180, "* ]]
  refute_regex "$_silShrinkNote" "saved -"
}

@test "MAXVIDEDGE keeps uneven frame times" {
  local kind
  makeVideo v.mp4 -c:v libx264 -an -enc_time_base 1/10000 -fps_mode passthrough \
    -vf "setpts='(N*0.0731+N*N*0.01)/TB'"
  ffmpeg -v error -nostdin -i v.mp4 -fps_mode passthrough -c:v libvpx-vp9 v.webm
  times() {
    ffprobe -v error -select_streams V:0 -show_entries packet=pts_time -of csv=p=0 "$1" | sort -n
  }
  SIL_SHRINK=0
  SIL_MAXVIDEDGE=160
  for kind in mp4 webm; do
    shrinkImage "v.$kind" kept
    assert_not_equal "$kept" "v.$kind"
    assert_equal "$(times "$kept")" "$(times "v.$kind")"
  done
}

@test "a video stored on its side is resized upright, and reported so" {
  makeVideo flat.mp4 -c:v libx264
  ffmpeg -v error -nostdin -display_rotation 90 -i flat.mp4 -c copy phone.mp4
  SIL_SHRINK=0
  SIL_MAXVIDEDGE=160
  shrinkImage phone.mp4 kept
  assert_equal "$(videoInfo "$kept")" h264,90,160
  [[ "$_silShrinkNote" == "resized 180x320 -> 90x160, "* ]]
}

@test "MAXVIDEDGE keeps HDR: 10-bit HEVC, with its color labels and HDR10 metadata" {
  local wanted=pix_fmt,color_space,color_transfer,color_primaries
  makeHdr "h dr.mov"
  assert_regex "$(hdr10Params "h dr.mov")" "^:master-display=G\(13250,34500\)B\(7500,3000\)R\(34000,16000\)WP\(15635,16450\)L\(10000000,50\):max-cll=1000,400$"
  SIL_SHRINK=0
  SIL_MAXVIDEDGE=160
  shrinkImage "h dr.mov" kept
  assert_equal "$(videoInfo "$kept" "$wanted")" \
    hevc,160,90,yuv420p10le,bt2020nc,smpte2084,bt2020
  assert_equal "$(hdr10Params "$kept")" "$(hdr10Params "h dr.mov")"
  assert_equal "$(soundSum "$kept")" "$(soundSum "h dr.mov")"
}

@test "MAXVIDEDGE keeps a 10-bit WebM 10-bit, and a WebM's transparency" {
  makeVideo ten.webm -c:v libvpx-vp9 -pix_fmt yuv420p10le -c:a libopus
  makeVideo clear.webm -an -c:v libvpx-vp9 -vf "format=yuva420p,colorchannelmixer=aa=0.5" \
    -pix_fmt yuva420p
  SIL_SHRINK=0
  SIL_MAXVIDEDGE=160
  shrinkImage ten.webm kept
  assert_equal "$(videoInfo "$kept" pix_fmt)" vp9,160,90,yuv420p10le
  shrinkImage clear.webm kept
  ffmpeg -v error -nostdin -c:v libvpx-vp9 -i "$kept" -frames:v 1 frame.png
  assert_equal "$(identify -format '%wx%h' frame.png)" 160x90
  run hasTransparency frame.png
  assert_success
}

@test "a MOV with transparency is kept as it is, saying why" {
  makeVideo clear.mov -an -c:v qtrle -vf format=argb -pix_fmt argb
  SIL_SHRINK=0
  SIL_MAXVIDEDGE=160
  shrinkImage clear.mov kept
  assert_equal "$kept" clear.mov
  assert_equal "$_silShrinkNote" "As is (transparent MOV, which SIL can't write; 320x180 is over MAXVIDEDGE 160)"
  assert_no_temp_files
}

@test "SHRINKVID scales to MAXVIDEDGE in the same encoding, keeping timing" {
  makeAnimation "an im.gif"
  makeAnimation "an im.webp"
  makeVideo "v id.mp4" -c:v libx264 -crf 10
  local file
  SIL_SHRINK=0
  SIL_SHRINKVID=LOW
  SIL_MAXVIDEDGE=100
  for file in "an im.gif" "an im.webp" "v id.mp4"; do
    shrinkImage "$file" kept 2> /dev/null
    assert_equal "$(imageFormat "$kept")" AVIF
    assert_regex "$_silShrinkNote" "^resized [0-9]+x[0-9]+ -> 100x[0-9]+, .* AVIF"
    [[ "$(videoInfo "$kept")" == av1,100,* ]]
  done
  shrinkImage "an im.gif" kept
  assert_equal "$(frameDurations "$kept" AVIF)" "$(frameDurations "an im.gif" GIF)"
}

@test "SHRINKVID keeps HDR at 10 bits, with its color labels, resized or not" {
  local edge
  makeHdr hdr.mp4
  SIL_SHRINK=0
  SIL_SHRINKVID=HIGH
  for edge in 0:320,180 160:160,90; do
    SIL_MAXVIDEDGE="${edge%%:*}"
    ## So small a clip may save nothing, which isn't being tested
    verifyShrunk() { return 0; }
    shrinkImage hdr.mp4 kept 2> /dev/null
    assert_equal "$(videoInfo "$kept" pix_fmt,color_space,color_transfer)" \
      "av1,${edge#*:},yuv420p10le,bt2020nc,smpte2084"
  done
  ## 8-bit videos stay 8-bit
  makeVideo sdr.mp4 -c:v libx264
  shrinkImage sdr.mp4 kept 2> /dev/null
  assert_equal "$(videoInfo "$kept" pix_fmt)" av1,160,90,yuv420p
}

@test "animations SHRINKVID won't convert are kept, saying they are over MAXVIDEDGE" {
  makeAnimation anim.gif
  makeAnimation anim.webp
  ffmpeg -v error -nostdin -i anim.gif -fps_mode passthrough -c:v libaom-av1 -cpu-used 8 \
    -pix_fmt yuv420p anim.avif
  local kind
  SIL_SHRINK=0
  SIL_MAXVIDEDGE=100
  for kind in gif webp avif; do
    shrinkImage "anim.$kind" kept
    assert_equal "$kept" "anim.$kind"
    assert_equal "$_silShrinkNote" "As is (animated; SHRINKVID is off; 200x150 is over MAXVIDEDGE 100)"
  done
  SIL_SHRINKVID=LOW
  shrinkImage anim.avif kept
  assert_equal "$kept" anim.avif
  assert_equal "$_silShrinkNote" "As is (animated AVIF; 200x150 is over MAXVIDEDGE 100)"
  assert_no_temp_files
}

@test "Dolby Vision is lost with a note, or kept if nothing standard is beneath it" {
  makeVideo v.mp4 -c:v libx264
  ## Nothing in Ubuntu can write Dolby Vision, so stand in for reading it
  local compat=4
  probeVideo() {
    _silVideo=([codec_name]=hevc [pix_fmt]=yuv420p10le [dv_profile]=8
      [dv_bl_signal_compatibility_id]=$compat)
  }
  SIL_SHRINK=0
  SIL_MAXVIDEDGE=160
  shrinkImage v.mp4 kept 2> err.txt
  assert_not_equal "$kept" v.mp4
  run cat err.txt
  assert_output --partial "[i] Video has Dolby Vision, which will be lost"
  rm -- "$kept"
  compat=0
  local level
  for level in OFF LOW; do
    SIL_SHRINKVID="$level"
    shrinkImage v.mp4 kept 2> err.txt
    assert_equal "$kept" v.mp4
    assert_equal "$_silShrinkNote" "As is (Dolby Vision only; 320x180 is over MAXVIDEDGE 160)"
    run cat err.txt
    assert_output --partial "[!] Dolby Vision video with no standard picture"
  done
  assert_no_temp_files
}

# bats test_tags=UI-04
@test "a resized video too far from the original is rejected, naming MAXVIDEDGE" {
  makeVideo v.mp4 -c:v libx264
  SIL_SHRINK=0
  SIL_MAXVIDEDGE=160
  SIL_SHRINKVIDPSNR=99
  local rc=0
  shrinkImage v.mp4 kept 2> /dev/null || rc=$?
  assert_equal "$rc" 2
  mapfile -t lines <<< "$_silShrinkFailDetail"
  assert_regex "${lines[0]}" "^PSNR [0-9.]+ dB <- below SHRINKVIDPSNR$"
  assert_regex "${lines[1]}" "^resized 320x180 -> 160x90, "
  assert_equal "${lines[2]}" "SHRINKVIDPSNR=99   MAXVIDEDGE=160"
  assert_equal "$_silFailHints" "MAXVIDEDGE SHRINKVIDPSNR"
  SIL_SHRINKVID=LOW
  rc=0
  shrinkImage v.mp4 kept 2> /dev/null || rc=$?
  assert_equal "$rc" 2
  mapfile -t lines <<< "$_silShrinkFailDetail"
  assert_regex "${lines[1]}" "^resized 320x180 -> 160x90, .* AVIF$"
  assert_equal "${lines[2]}" "SHRINKVIDPSNR=99   SHRINKVID=LOW   MAXVIDEDGE=160"
  assert_no_temp_files
}

@test "if ffmpeg can't resize a video, it is kept at full dimensions, with a warning" {
  makeVideo v.mp4 -c:v libx264
  ffmpeg() { echo "stand-in failure" >&2; return 1; }
  SIL_SHRINK=0
  SIL_MAXVIDEDGE=160
  shrinkImage v.mp4 kept 2> err.txt
  assert_equal "$kept" v.mp4
  run cat err.txt
  assert_output --partial "could not be resized to MAXVIDEDGE, keeping its full dimensions"
  assert_output --partial "stand-in failure"
  assert_no_temp_files
}
