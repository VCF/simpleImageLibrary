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
  assert_output --regexp "^[^ ]*\.miff\[0\] "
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
