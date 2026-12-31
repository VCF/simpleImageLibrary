#!/usr/bin/env bats
## Tests for src/copy.sh: COPY and MOVE blocks in manifests

# Each bats test runs in its own subshell, which is intended, and SIL_*
# parameters are read by the sourced code
# shellcheck disable=SC2030,SC2031,SC2034

load test_helper

setup() {
  setup_sandbox
  myDir="$PROJECT_ROOT"
  source "$PROJECT_ROOT/src/utils.sh"
  srcLib "manifest"
  sil="$PROJECT_ROOT/sil"
  "$sil" LIBRARY=a TAG=Animal/Dog,Fun "$PROJECT_ROOT/test/data/images/plasma.png" \
    "$PROJECT_ROOT/test/data/images/animated.gif" 2> /dev/null
  "$sil" LIBRARY=b 2> /dev/null
  png="$(libHash a png)"
  gif="$(libHash a gif)"
}

teardown() {
  teardown_sandbox
}

# The hash of the one stored image of a type in a library
libHash() {
  find "$1/images" -name "*.$2" -printf '%f\n' | cut -c1-40
}

# bats file_tags=REQ-14
@test "copyBlockLine recognizes COPY and MOVE and their aliases, in any case" {
  copyBlockLine 'COPY a -> b' . mode value
  assert_equal "$mode $value" "COPY a -> b"
  copyBlockLine 'mv=b' . mode value
  assert_equal "$mode $value" "MOVE b"
  copyBlockLine 'SilCopy' . mode value
  assert_equal "$mode $value" "COPY "
  run copyBlockLine 'TAG=Fun' . mode value
  assert_failure
  run copyBlockLine 'copyright.jpg' . mode value
  assert_failure
}

@test "copyBlockLine leaves a line naming an existing file as a URI" {
  touch 'copy of cat.jpg'
  run copyBlockLine 'copy of cat.jpg' . mode value
  assert_failure
}

@test "COPY copies an image with its tags and sources, dated today" {
  printf 'COPY a -> b\n%s\n' "$png" > m.txt
  run "$sil" m.txt
  assert_success
  assert_output --partial "[COPIED] $TEST_SANDBOX/b: ADDED ${png:0:12}"
  assert_file_exists "b/images/${png:0:2}/$png.png"
  assert_link_exists "b/tags/Animal/Dog/$png.png"
  assert_link_exists "b/tags/Fun/$png.png"
  run find b/tags/Date -name "$png.png"
  assert_output --partial "/$(date +%Y-%m-%d)/"
  run grep "^$png " b/images/sources.txt
  assert_output "$png file:plasma.png"
  run grep -c '^[0-9a-f]' b/images/fingerprints.txt
  assert_output 1
  assert_file_exists "a/images/${png:0:2}/$png.png"
}

@test "COPY copies an animated AVIF, which ImageMagick can't identify unaided" {
  ## Unlike animated.gif, which is already in the source library
  convert -size 60x40 xc:red xc:blue -set delay 20 anim.gif
  ffmpeg -v error -i anim.gif -fps_mode passthrough -c:v libaom-av1 \
    -pix_fmt yuv420p anim.avif
  "$sil" LIBRARY=a anim.avif 2> /dev/null
  local avif
  avif="$(libHash a avif)"
  printf 'COPY a -> b\n%s\n' "$avif" > m.txt
  run "$sil" m.txt
  assert_success
  assert_output --partial "[COPIED] $TEST_SANDBOX/b: ADDED ${avif:0:12}"
  assert_file_exists "b/images/${avif:0:2}/$avif.avif"
}

# bats test_tags=WEB-01
@test "COPY updates the web page stamp of the target, not the source" {
  "$sil" LIBRARY=a BUILDWEB 2> /dev/null
  "$sil" LIBRARY=b BUILDWEB 2> /dev/null
  sed -i 's/"changed":[0-9]*/"changed":1/' a/web/silStamp.js b/web/silStamp.js
  printf 'COPY a -> b\n%s\n' "$png" > m.txt
  run "$sil" m.txt
  assert_success
  assert_file_contains a/web/silStamp.js '"changed":1,'
  assert_file_not_contains b/web/silStamp.js '"changed":1,'
  sed -i 's/"changed":[0-9]*/"changed":1/' a/web/silStamp.js
  printf 'MOVE a -> b\n%s\n' "$png" > m.txt
  run "$sil" m.txt
  assert_success
  assert_file_not_contains a/web/silStamp.js '"changed":1,'
  run find a/.tmp -name '*.start'
  assert_output ""
}

@test "MOVE copies, then removes the image from the source" {
  printf 'MOVE a -> b\n%s\n' "$gif" > m.txt
  run "$sil" m.txt
  assert_success
  assert_output --partial "[MOVED]"
  assert_file_exists "b/images/${gif:0:2}/$gif.gif"
  assert_link_exists "b/tags/Fun/$gif.gif"
  run find a -name "$gif.*"
  assert_output ""
  run grep -c "^$gif " a/images/fingerprints.txt a/images/sources.txt
  assert_output --partial "fingerprints.txt:0"
  assert_output --partial "sources.txt:0"
}

# bats test_tags=REQ-05
@test "COPY and MOVE take the full paths of local sources" {
  local from="$PROJECT_ROOT/test/data/images/plasma.png"
  mkdir "more  pics"
  cp "$from" "more  pics/again.png"
  "$sil" LIBRARY=a "more  pics/again.png" 2> /dev/null
  printf 'COPY a -> b\n%s\n' "$png" > m.txt
  "$sil" m.txt 2> /dev/null
  run grep "^$png " a/images/localSources.txt
  assert_output "$png $from
$png $TEST_SANDBOX/more  pics/again.png"
  run grep "^$png " b/images/localSources.txt
  assert_output "$png $from
$png $TEST_SANDBOX/more  pics/again.png"
  printf 'MOVE a -> b\n%s\n' "$png" > m.txt
  "$sil" m.txt 2> /dev/null
  run grep -c "^$png " a/images/localSources.txt b/images/localSources.txt
  assert_line "a/images/localSources.txt:0"
  assert_line "b/images/localSources.txt:2"
}

# bats test_tags=TAG-06
@test "a copy's @FolderName is from the path recorded for its latest source" {
  mkdir "more  pics"
  cp "$PROJECT_ROOT/test/data/images/plasma.png" "more  pics/again.png"
  "$sil" LIBRARY=a "more  pics/again.png" 2> /dev/null
  printf 'AUTOTAG=From/@FolderName\n' >> b/sil.conf
  printf 'COPY a -> b\n%s\n' "$png" > m.txt
  run "$sil" m.txt
  assert_success
  assert_link_exists "b/tags/From/more pics/$png.png"
}

# bats test_tags=REQ-05
@test "a MOVE that can't record a path keeps the original" {
  rm b/.gitignore
  mkdir b/.gitignore
  printf 'MOVE a -> b\n%s\n' "$png" > m.txt
  run "$sil" m.txt
  assert_failure
  assert_output --partial "[NOTMOVED]"
  assert_file_exists "a/images/${png:0:2}/$png.png"
  grep -q "^$png /" a/images/localSources.txt
}

# bats test_tags=REQ-11
@test "MOVE ignores SOURCESTO: the sources go with the copy" {
  printf 'SOURCESTO=%s\nMOVE a -> b\n%s\n' "$png" "$gif" > m.txt
  run "$sil" m.txt
  assert_success
  assert_output --partial "[MOVED]"
  run grep -h "animated.gif" a/images/sources.txt b/images/sources.txt
  assert_output "$gif file:animated.gif"
}

# bats test_tags=REQ-08
@test "a MOVE whose copy is incomplete is NOTMOVED, and a retry finishes it" {
  (( EUID != 0 )) || skip "root can write to any folder"
  chmod 555 b/tags
  printf 'MOVE a -> b\n%s\n' "$gif" > m.txt
  run "$sil" m.txt
  chmod 755 b/tags
  assert_failure
  assert_output --partial "[NOTMOVED]"
  assert_output --partial "kept in the source, as the copy is incomplete"
  assert_file_exists "a/images/${gif:0:2}/$gif.gif"
  assert_link_exists "a/tags/Fun/$gif.gif"
  cp m.txt.err retry.txt
  run "$sil" retry.txt
  assert_success
  assert_output --partial "[MOVED]"
  assert_link_exists "b/tags/Fun/$gif.gif"
  local today
  today="$(date +%F)"
  assert_link_exists "b/tags/Date/${today:0:4}/$today/$gif.gif"
  run find a -name "$gif.*"
  assert_output ""
}

# bats test_tags=REQ-08
@test "a MOVE that can't remove the original is NOTMOVED, and a retry finishes it" {
  (( EUID != 0 )) || skip "root can write to any folder"
  chmod 555 "a/images/${gif:0:2}"
  printf 'MOVE a -> b\n%s\n' "$gif" > m.txt
  run "$sil" m.txt
  chmod 755 "a/images/${gif:0:2}"
  assert_failure
  assert_output --partial "[NOTMOVED]"
  assert_output --partial "could not be removed from the source"
  assert_file_exists "a/images/${gif:0:2}/$gif.gif"
  run grep -c "^$gif " a/images/fingerprints.txt
  assert_output "1"
  assert_link_exists "a/tags/Fun/$gif.gif"
  assert_link_exists "b/tags/Fun/$gif.gif"
  cp m.txt.err retry.txt
  run "$sil" retry.txt
  assert_success
  assert_output --partial "[MOVED]"
  run find a -name "$gif.*"
  assert_output ""
}

@test "without a source, the library in use is copied from; '>' is an arrow" {
  mkdir a/lists
  printf 'COPY ../../b\n%s\nMOVE %s > ../../b\n%s\n' "$png" "$TEST_SANDBOX/a" "$gif" > a/lists/m.txt
  cd /
  run "$sil" "$TEST_SANDBOX/a/lists/m.txt"
  assert_success
  assert_output --partial "[COPIED]"
  assert_output --partial "[MOVED]"
}

@test "a duplicate in the target isn't stored again, but gains the tags" {
  "$sil" LIBRARY=b TAG=Other "$PROJECT_ROOT/test/data/images/plasma.png" 2> /dev/null
  printf 'MOVE a -> b\n%s\n' "$png" > m.txt
  run "$sil" m.txt
  assert_success
  assert_output --partial "[MOVED] $TEST_SANDBOX/b: DUPE ${png:0:12} - already in library (0 of 256 bits differ)"
  run find b/tags -name "$png.png" -path '*/Fun/*' -o -name "$png.png" -path '*/Other/*'
  assert_equal "${#lines[@]}" 2
  run grep -c '^[0-9a-f]' b/images/fingerprints.txt
  assert_output 1
  run find a/images -name "$png.png"
  assert_output ""
}

# bats test_tags=REQ-11
@test "copied tags follow the target's remaps" {
  "$sil" LIBRARY=b 'REMAP=Fun -> Humor' 2> /dev/null
  printf 'COPY a -> b\n%s\n' "$png" > m.txt
  "$sil" m.txt 2> /dev/null
  assert_link_exists "b/tags/Humor/$png.png"
  assert_not_exists b/tags/Fun
}

# bats test_tags=TAG-03
@test "TAG doesn't apply to copies; an image without tags is Untagged" {
  "$sil" LIBRARY=a UNTAG='*' "$png" 2> /dev/null
  printf 'TAG=Extra\nCOPY a -> b\n%s\n' "$png" > m.txt
  "$sil" m.txt 2> /dev/null
  assert_not_exists b/tags/Extra
  assert_link_exists "b/tags/Untagged/$png.png"
}

@test "a block ends at any other line; STOPCOPY only ends it" {
  printf 'LIBRARY=a\nCOPY a -> b\n# comment\n\n%s\nSTOPCOPY\n%s\n' "$png" "$gif" > m.txt
  run "$sil" m.txt
  assert_success
  assert_output --partial "[COPIED]"
  assert_output --partial "[FOUND] ${gif:0:12}"
  run find b/images -name '*.gif'
  assert_output ""
}

@test "STOPCOPY after a MOVE block is fine, and the block ends" {
  printf 'LIBRARY=a\nMOVE a -> b\n%s\nSTOPCOPY\n%s\n' "$gif" "$png" > m.txt
  run "$sil" m.txt
  assert_success
  assert_output --partial "[FOUND] ${png:0:12}"
}

@test "URIs after a block still need a library" {
  printf 'COPY a -> b\n%s\nSTOPCOPY\n%s\n' "$png" "$gif" > m.txt
  run "$sil" m.txt
  assert_failure
  assert_output --partial "[COPIED]"
  assert_output --partial "No library for the URIs from line 4 - rest of manifest skipped"
}

# bats test_tags=REQ-08
@test "a hash not in the source fails as NOHASH" {
  printf 'COPY a -> b\n%s\n' 0123456789abcdef0123456789abcdef01234567 > m.txt
  run "$sil" m.txt
  assert_failure
  assert_output --partial "[NOHASH]"
}

# bats test_tags=REQ-08
@test "a missing target fails the block as NOLIBRARY, creating nothing" {
  printf 'COPY a -> nowhere\n%s\n%s\n' "$png" "$gif" > m.txt
  run "$sil" m.txt
  assert_failure
  assert_output --partial "The target library does not exist: $TEST_SANDBOX/nowhere"
  assert_output --partial "Found in: m.txt line 1"
  run grep -c '^| NOLIBRARY |' m.txt.md
  assert_output 2
  assert_not_exists nowhere
}

@test "a block with no source library, and none in use, or no target is refused" {
  printf 'MOVE -> b\n%s\nCOPY a ->\n%s\n' "$png" "$gif" > "m 1.txt"
  run "$sil" "m 1.txt"
  assert_failure
  assert_output --partial "MOVE can't be carried out: No source library: give one, as MOVE SOURCE -> TARGET, or set LIBRARY"
  assert_output --partial "Found in: m 1.txt line 1"
  assert_output --partial "COPY can't be carried out: No target library: give one, as COPY SOURCE -> TARGET"
  assert_output --partial "Found in: m 1.txt line 3"
  run grep -c '^| NOLIBRARY |' "m 1.txt.md"
  assert_output 2
  # Nothing moved or copied; both blocks wait in the error log to be fixed
  assert_exists "a/images/${png:0:2}/$png.png"
  run find b/images -type f -name '*.png' -o -type f -name '*.gif'
  assert_output ""
  run grep -E '^(MOVE= -> b|COPY=a -> )$' "m 1.txt.err"
  assert_equal "${#lines[@]}" 2
}

# bats test_tags=REQ-08,WEB-27
@test "WebSIL's placeholder target, a non-library and the same library are refused" {
  mkdir plain
  touch plain/file
  printf 'COPY a -> update/this/path/to/your/desired/destination/library\n%s\nCOPY a -> plain\n%s\nCOPY a -> a\n%s\n' \
    "$png" "$png" "$png" > m.txt
  run "$sil" m.txt
  assert_failure
  assert_output --partial "still the placeholder WebSIL wrote"
  assert_output --partial "not a SIL library"
  assert_output --partial "the same library"
  assert_not_exists update
}

# bats test_tags=REQ-08,REQ-16
@test "a copy's title too long is a comment with its library, unless it is the one in use" {
  local long
  long="Dog  ball $(printf 'x%.0s' {1..200})"
  "$sil" LIBRARY="$TEST_SANDBOX/far  lib" 2> /dev/null
  printf 'LIBRARY=b\nCOPY a -> far  lib\n"%s"\n%s\nCOPY a -> b\n"%s"\n%s\n' \
    "$long" "$png" "$long" "$gif" > "m 1.txt"
  run "$sil" "m 1.txt"
  assert_failure
  assert_output --partial "Titles too long (2), to shorten and run: "
  run grep -A1 '^NAME=' "m 1.txt.err"
  assert_output "NAME=$long
$gif"
  run grep -A9 '^# In another library' "m 1.txt.err"
  assert_line "# LIBRARY=$TEST_SANDBOX/far  lib"
  assert_line "# NAME=$long"
  assert_line "# $png"
}

# bats test_tags=REQ-08
@test "a block's failures can be retried from the error log once corrected" {
  printf 'LIBRARY=a\nTAG=Fun\nhttp://127.0.0.1:1/x.jpg\nCOPY a -> later\n%s\nSTOPCOPY\nhttp://127.0.0.1:1/y.jpg\n' "$png" > m.txt
  "$sil" m.txt 2> /dev/null || :
  run grep -A1 '^COPY=a' m.txt.err
  assert_line --index 0 "COPY=a -> later"
  assert_line --index 1 "$png"
  run grep -A1 '^COPY=$' m.txt.err
  assert_line --index 1 "http://127.0.0.1:1/y.jpg"
  "$sil" LIBRARY=later 2> /dev/null
  grep -v '^http' m.txt.err > retry.txt
  run "$sil" retry.txt
  assert_output --partial "[COPIED] $TEST_SANDBOX/later"
}

# bats test_tags=REQ-08
@test "the error log writes a block's line again after another setting" {
  _silErrWritten=([COPY]="a -> b" [TAG]=x)
  run logSettingsChanged $'TAG=y\nCOPY=a -> b'
  assert_output $'TAG=y\nCOPY=a -> b'
  _silErrWritten=([COPY]="a -> b" [TAG]=x)
  run logSettingsChanged $'TAG=x\nCOPY=a -> b'
  assert_output ""
}

# bats test_tags=REQ-12
@test "a target locked by another sil fails the block without halting" {
  exec {fd}>> b/.tmp/library.lock
  flock -n "$fd"
  printf 'COPY a -> b\n%s\n' "$png" > m.txt
  run "$PROJECT_ROOT/sil" m.txt
  exec {fd}>&-
  assert_failure
  assert_output --partial "target library is in use by another sil"
  assert_output --partial "[NOLIBRARY]"
  assert_output --partial "Report: m.txt.md"
}

@test "the target's settings apply to the copy" {
  printf 'THRESHOLD=0\nDUPEPSNR=0\n' > b/sil.conf
  printf 'COPY a -> b\n%s\n%s\n' "$png" "$gif" > m.txt
  run "$sil" m.txt
  assert_success
  assert_output --partial "$TEST_SANDBOX/b: DUPE ${png:0:12}"
}

# bats test_tags=REQ-05
@test "COPY and MOVE give the target's DUPETAG to a copy, and to the image there it only resembles" {
  local mode pale night
  convert -size 320x240 gradient:white-gray80 "pale  sky.png"
  convert -size 640x480 gradient:gray20-black "night  sky.png"
  pale="$(sha1sum "pale  sky.png" | cut -c1-40)"
  night="$(sha1sum "night  sky.png" | cut -c1-40)"
  for mode in COPY MOVE; do
    "$sil" LIBRARY="from  $mode" DUPETAG=Source TAG="Night  Sky" "night  sky.png" 2> /dev/null
    "$sil" LIBRARY="to  $mode" "pale  sky.png" 2> /dev/null
    printf 'DUPETAG=Compare  Me\n' >> "to  $mode/sil.conf"
    printf '%s from  %s -> to  %s\n%s\n' "$mode" "$mode" "$mode" "$night" > "my list.txt"
    run "$sil" "my list.txt"
    assert_success
    assert_output --partial "to  $mode: ADDED ${night:0:12}"
    assert_output --partial "Not a duplicate of ${pale:0:12}"
    assert_link_exists "to  $mode/tags/Compare Me/$night.png"
    assert_link_exists "to  $mode/tags/Night Sky/$night.png"
    assert_link_exists "to  $mode/tags/Compare Me/$pale.png"
    assert_link_not_exists "to  $mode/tags/Night Sky/$pale.png"
    assert_not_exists "from  $mode/tags/Compare Me"
    ## Already there, so a DUPE, given the original's tags alone
    "$sil" LIBRARY="from  $mode" "night  sky.png" 2> /dev/null
    sed -i 's/^DUPETAG=.*/DUPETAG=Again/' "to  $mode/sil.conf"
    run "$sil" "my list.txt"
    assert_success
    assert_output --partial "to  $mode: DUPE ${night:0:12}"
    assert_not_exists "to  $mode/tags/Again"
  done
}

# bats test_tags=REQ-05
@test "MOVE isn't NOTMOVED because a similar image in the target has lost its file" {
  local night
  convert -size 320x240 gradient:white-gray80 "pale  sky.png"
  convert -size 640x480 gradient:gray20-black "night  sky.png"
  night="$(sha1sum "night  sky.png" | cut -c1-40)"
  "$sil" LIBRARY="from  here" "night  sky.png" 2> /dev/null
  "$sil" LIBRARY="to  there" "pale  sky.png" 2> /dev/null
  rm "to  there"/images/*/*.png
  printf 'MOVE from  here -> to  there\n%s\n' "$night" > "my list.txt"
  run "$sil" "my list.txt"
  assert_success
  assert_output --partial "Could not compare with"
  assert_output --partial "[MOVED]"
  refute_output --partial "Also tagged"
}

# bats test_tags=REQ-07
@test "the target's MAXEDGE resizes the copy, not the original" {
  printf 'MAXEDGE=100\n' > b/sil.conf
  printf 'COPY a -> b\n%s\n' "$png" > m.txt
  run "$sil" m.txt
  assert_success
  assert_output --partial "$TEST_SANDBOX/b: SHRINK "
  assert_output --partial "resized 320x240 -> 100x75"
  assert_equal "$(identify -format '%wx%h' b/images/*/*.png)" 100x75
  assert_equal "$(libHash a png)" "$png"
}

@test "COPY and MOVE halt on the command line; STOPCOPY is ignored there" {
  run "$sil" LIBRARY=a 'COPY=a -> b' "$png"
  assert_failure
  assert_output --partial "COPY only applies in a manifest"
  run "$sil" LIBRARY=a STOPCOPY "$png"
  assert_success
  assert_output --partial "STOPCOPY only applies in a manifest - ignored"
}

# bats test_tags=REQ-05
@test "COPY refuses a target library in an older image layout" {
  "$sil" LIBRARY=b "$PROJECT_ROOT/test/data/images/transparent.png" 2> /dev/null
  toLayout1 b
  printf 'COPY a -> b\n%s\n' "$png" > m.txt
  run "$sil" m.txt
  assert_failure
  assert_output --partial "image layout this sil can't use"
  run find b/images -name "$png.*"
  assert_output ""
}

# Libraries 'my lib' and 'other  lib' (two spaces), with the two images of
# setup, the PNG named 'Plasma  swirl' given as written (stored with one space)
spacedLibraries() {
  "$sil" LIBRARY="my lib" TAG="Animal/Dog,Fun stuff" "$PROJECT_ROOT/test/data/images/plasma.png" \
    "$PROJECT_ROOT/test/data/images/animated.gif" 2> /dev/null
  "$sil" LIBRARY="other  lib" 2> /dev/null
  "$sil" LIBRARY="my lib" NAME="Plasma  swirl" "$png" 2> /dev/null
}

# bats test_tags=REQ-16
@test "COPY carries the name, and the copy's links take it" {
  spacedLibraries
  printf 'COPY "my lib" -> '"'"'other  lib'"'"'\n%s\n%s\n' "$png" "$gif" > "my list.txt"
  run "$sil" "my list.txt"
  assert_success
  assert_output --partial "Named: 'Plasma swirl'"
  assert_link_exists "other  lib/tags/Fun stuff/Plasma swirl.png"
  assert_link_exists "other  lib/tags/Animal/Dog/Plasma swirl.png"
  run find "other  lib/tags/Date" -name 'Plasma swirl.png'
  assert_output --partial "/$(date +%Y-%m-%d)/"
  assert_link_exists "other  lib/tags/Fun stuff/$gif.gif"
  run grep -v '^#' "other  lib/images/names.txt"
  assert_output "$png Plasma swirl"
  assert_link_exists "my lib/tags/Fun stuff/Plasma swirl.png"
}

# bats test_tags=REQ-16
@test "MOVE carries the name, removing it from the source" {
  spacedLibraries
  printf 'MOVE my lib -> other  lib\n%s\n' "$png" > "my list.txt"
  run "$sil" "my list.txt"
  assert_success
  assert_output --partial "[MOVED]"
  assert_link_exists "other  lib/tags/Fun stuff/Plasma swirl.png"
  run grep -c "^$png " "my lib/images/names.txt" "other  lib/images/names.txt"
  assert_output --partial "my lib/images/names.txt:0"
  assert_output --partial "other  lib/images/names.txt:1"
  run find "my lib/tags" -name 'Plasma*'
  assert_output ""
}

# bats test_tags=REQ-16
@test "a duplicate in the target keeps its own name, or gains the copy's" {
  spacedLibraries
  "$sil" LIBRARY="my lib" NAME="Spinning thing" "$gif" 2> /dev/null
  "$sil" LIBRARY="other  lib" NAME="Plasma ball" "$PROJECT_ROOT/test/data/images/plasma.png" \
    "$PROJECT_ROOT/test/data/images/animated.gif" 2> /dev/null || :
  printf 'COPY my lib -> other  lib\n%s\n%s\n' "$png" "$gif" > "my list.txt"
  run "$sil" "my list.txt"
  assert_success
  assert_output --partial "Name kept: 'Plasma ball' (the original is named 'Plasma swirl')"
  assert_output --partial "Named: 'Spinning thing'"
  assert_link_exists "other  lib/tags/Fun stuff/Plasma ball.png"
  assert_link_exists "other  lib/tags/Fun stuff/Spinning thing.gif"
  assert_not_exists "other  lib/tags/Fun stuff/Plasma swirl.png"
}

# bats test_tags=REQ-16
@test "a NAME in a block names the next copy only, and the block goes on" {
  spacedLibraries
  printf 'COPY my lib -> other  lib\nNAME=New  swirl\n%s\n"Spinning thing"\n%s\n%s\n' \
    "$png" "$gif" "${png:0:8}" > "my list.txt"
  run "$sil" "my list.txt"
  assert_success
  assert_output --partial "Named: 'New swirl'"
  refute_output --partial "Named: 'Plasma swirl'"
  assert_link_exists "other  lib/tags/Fun stuff/New swirl.png"
  assert_link_exists "other  lib/tags/Fun stuff/Spinning thing.gif"
  run grep -cF "[COPIED]" <<< "$output"
  assert_output 3
  assert_link_exists "my lib/tags/Fun stuff/Plasma swirl.png"
}

# bats test_tags=REQ-16
@test "a copy sharing a name in the target is numbered, as is the other" {
  spacedLibraries
  "$sil" LIBRARY="other  lib" NAME="plasma SWIRL" TAG="Fun stuff" \
    "$PROJECT_ROOT/test/data/images/animated.gif" 2> /dev/null
  printf 'COPY my lib -> other  lib\n%s\n' "$png" > "my list.txt"
  run "$sil" "my list.txt"
  assert_success
  run find "other  lib/tags/Fun stuff" -type l -printf '%f\n'
  if [[ "$png" < "$gif" ]]; then
    assert_line "Plasma swirl~1.png"
    assert_line "plasma SWIRL~2.gif"
  else
    assert_line "plasma SWIRL~1.gif"
    assert_line "Plasma swirl~2.png"
  fi
}

# bats test_tags=REQ-03
@test "a block takes the first 6 or more characters of a hash" {
  printf 'COPY a -> b\n%s\n%s\n' "${png:0:6}" "${gif^^}" > m.txt
  run "$sil" m.txt
  assert_success
  assert_output --partial "[COPIED] $TEST_SANDBOX/b: ADDED ${png:0:12}"
  assert_file_exists "b/images/${png:0:2}/$png.png"
  assert_file_exists "b/images/${gif:0:2}/$gif.gif"
}

# bats test_tags=REQ-08
@test "a short hash with no match fails as NOHASH, its NAME logged with it" {
  spacedLibraries
  local missing=000000
  [[ "$png" != 000000* && "$gif" != 000000* ]] || missing=ffffff
  printf 'COPY my lib -> other  lib\n"Lost  one"\n%s\n' "$missing" > "my list.txt"
  run "$sil" "my list.txt"
  assert_failure
  assert_output --partial "[NOHASH]"
  run grep -B1 -x "$missing" "my list.txt.err"
  assert_line --index 0 "NAME=Lost one"
}

# --- audio ------------------------------------------------------------
# bats file_tags=REQ-14

@test "COPY and MOVE take audio by its ID, with its tags, sources and name" {
  makeClip mp3 "a  song.mp3"
  "$sil" LIBRARY=a TAG=Road/Trip 'NAME=Joy' "a  song.mp3" 2> /dev/null
  local id
  id="$(libHash a mp3)"
  printf 'COPY a -> b\n%s\n' "${id:0:10}" > m.txt
  run "$sil" m.txt
  assert_success
  assert_output --partial "[COPIED] $TEST_SANDBOX/b: ADDED ${id:0:12}"
  cmp "a/images/${id:0:2}/$id.mp3" "b/images/${id:0:2}/$id.mp3"
  assert_link_exists "b/tags/Road/Trip/Joy.mp3"
  run grep -c "$id file:a  song.mp3" b/images/sources.txt
  assert_output 1
  ## Retagged in the target, it is still the same audio
  ffmpeg -v error -nostdin -y -i "a/images/${id:0:2}/$id.mp3" -c copy -metadata title=New \
    "b/images/${id:0:2}/$id.mp3"
  printf 'MOVE a -> b\n%s\n' "$id" > m.txt
  run "$sil" m.txt
  assert_success
  assert_output --partial "[MOVED] $TEST_SANDBOX/b: DUPE ${id:0:12}"
  assert_file_not_exists "a/images/${id:0:2}/$id.mp3"
  "$sil" LIBRARY=b CHECK 2> /dev/null
}

# bats test_tags=REQ-10
@test "COPY lists commercial audio in the target's images/.gitignore; MOVE drops it from the source" {
  makeClip mp3 sold.mp3 -metadata "comment=Amazon.com Song ID: 1"
  "$sil" LIBRARY=a sold.mp3 2> /dev/null
  local id
  id="$(libHash a mp3)"
  assert_file_exists a/images/.gitignore
  printf 'MOVE a -> b\n%s\n' "$id" > m.txt
  run "$sil" m.txt
  assert_success
  assert_output --partial "[MOVED]"
  run grep -v '^#' b/images/.gitignore
  assert_output "/${id:0:2}/$id.mp3"
  assert_file_not_exists a/images/.gitignore
}
