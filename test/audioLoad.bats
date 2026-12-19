#!/usr/bin/env bats
## Tests for loading, finding, removing and refetching audio through
## src/ingest.sh (AUD-01, AUD-02, REQ-11). Downloads are stand-ins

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
  mkdir -p "some  clips"
  makeClip mp3 "some  clips/a  song.mp3"
  ID="$(audioId "some  clips/a  song.mp3" MP3)"
  STORED="$SIL_LIBRARY/images/${ID:0:2}/$ID.mp3"
}

teardown() {
  teardown_sandbox
}

## Replace downloads with a stand-in: each URL serves the file of its last
## part from the 'served' folder; a URL holding 'gone' is NOTFOUND.
## Called in each test, as setup's srcLib would replace a stand-in
## defined here
stubFetch() {
  mkdir -p served
  # shellcheck disable=SC2317 # stand-in, called by fetchURI
  fetchURL() {
    [[ "$1" == *gone* ]] && { fetchFailed NOTFOUND "HTTP 404"; return; }
    cp "served/${1##*/}" "$2"
  }
}

# bats file_tags=AUD-01

@test "a local audio file is ADDED under its ID, tagged, with no fingerprint" {
  SIL_TAG="Road  Trip"
  run processURI "some  clips/a  song.mp3"
  assert_success
  assert_output --partial "[ADDED] ${ID:0:12}"
  assert_file_exists "$STORED"
  cmp "$STORED" "some  clips/a  song.mp3"
  ## Runs of spaces in a tag become one (TAG-03)
  run find "$SIL_LIBRARY/tags/Road Trip" -type l
  assert_output --regexp '\.mp3$'
  run grep -c "^$ID " "$SIL_LIBRARY/images/fingerprints.txt"
  assert_output 0
  run sourcesOf "$ID"
  assert_output "file:a  song.mp3"
  run libraryCheck
  assert_success
}

@test "audio is never shrunk, whatever SHRINK says" {
  SIL_SHRINK=1024
  run processURI "some  clips/a  song.mp3"
  assert_output --partial "[ADDED]"
  cmp "$STORED" "some  clips/a  song.mp3"
}

@test "unsupported and damaged audio: UNSUPPORTED, BADIMAGE" {
  makeClip midi "a  tune.mid"
  run processURI "a  tune.mid"
  assert_failure
  assert_output --partial "[UNSUPPORTED] MIDI is not supported"
  makeClip flac "whole.flac"
  head -c 100 whole.flac > "cut  short.flac"
  run processURI "cut  short.flac"
  assert_failure
  assert_output --partial "[BADIMAGE]"
  run find "$SIL_LIBRARY/images" -name '*.flac'
  assert_output ""
}

# bats file_tags=AUD-02

@test "the same audio retagged, or in another container, is a DUPE" {
  processURI "some  clips/a  song.mp3" 2> /dev/null
  ffmpeg -v error -nostdin -i "some  clips/a  song.mp3" -c copy -metadata "title=New  Name" \
    "re tagged.mp3"
  SIL_TAG=Second
  run processURI "re tagged.mp3"
  assert_success
  assert_output --partial "[DUPE] ${ID:0:12} - already in library (same audio ID)"
  cmp "$STORED" "some  clips/a  song.mp3"
  assert_link_exists "$SIL_LIBRARY/tags/Second/$ID.mp3"
  run sourcesOf "$ID"
  assert_output --partial "file:re tagged.mp3"
  makeClip opus "a.opus"
  makeClip weba "a.weba"
  processURI a.opus 2> /dev/null
  run processURI a.weba
  assert_output --partial "[DUPE]"
}

@test "a local audio file finds its stored copy by ID, even retagged: UNTAG, REMOVE" {
  SIL_TAG="Keep  Me"
  processURI "some  clips/a  song.mp3" 2> /dev/null
  assert_link_exists "$SIL_LIBRARY/tags/Keep Me/$ID.mp3"
  addCoverArt "some  clips/a  song.mp3" "with art.mp3" mp3
  SIL_TAG=""
  SIL_UNTAG="Keep  Me"
  run processURI "with art.mp3"
  assert_success
  assert_output --partial "[FOUND] ${ID:0:12}"
  assert_link_exists "$SIL_LIBRARY/tags/Untagged/$ID.mp3"
  assert_not_exists "$SIL_LIBRARY/tags/Keep Me"
  SIL_UNTAG=""
  SIL_REMOVE=1
  run processURI "with art.mp3"
  assert_success
  assert_output --partial "[REMOVED] ${ID:0:12}"
  assert_not_exists "$STORED"
  run sourcesOf "$ID"
  assert_output ""
  run libraryCheck
  assert_success
}

@test "an audio ID is a hash URI, and its start is enough" {
  processURI "some  clips/a  song.mp3" 2> /dev/null
  SIL_TAG=Found
  run processURI "${ID:0:10}"
  assert_success
  assert_output --partial "[FOUND] ${ID:0:12}"
  assert_link_exists "$SIL_LIBRARY/tags/Found/$ID.mp3"
}

@test "an audio URL already recorded is a DUPE without downloading; REFETCH identifies it again" {
  stubFetch
  cp "some  clips/a  song.mp3" served/song.mp3
  run processURI https://example.com/song.mp3
  assert_output --partial "[ADDED] ${ID:0:12}"
  rm served/song.mp3
  run processURI https://example.com/song.mp3
  assert_output --partial "[DUPE] ${ID:0:12}"
  ffmpeg -v error -nostdin -y -i "some  clips/a  song.mp3" -c copy -metadata "title=T" \
    served/song.mp3
  SIL_REFETCH=1
  run processURI https://example.com/song.mp3
  assert_output --partial "[DUPE] ${ID:0:12} - already in library (same audio ID)"
}

@test "REFETCH of an ID: identical is a DUPE, new tags REFETCHED, other audio NOMATCH" {
  stubFetch
  cp "some  clips/a  song.mp3" served/song.mp3
  SIL_TAG="Road  Trip"
  processURI https://example.com/song.mp3 2> /dev/null
  SIL_TAG=""
  SIL_REFETCH=1
  run processURI "$ID"
  assert_success
  assert_output --partial "[DUPE] ${ID:0:12} - unchanged"

  local before
  before="$(sha1sum < "$STORED" | cut -c1-12)"
  touch -d 2026-01-02 "$STORED"
  ffmpeg -v error -nostdin -y -i "some  clips/a  song.mp3" -c copy -metadata "title=Tagged" \
    served/song.mp3
  run processURI "$ID"
  assert_success
  assert_output --partial "[REFETCHED] ${ID:0:12} - replaced its file with the same audio"
  cmp "$STORED" served/song.mp3
  cp served/song.mp3 refetched.mp3
  run stat -c %y "$STORED"
  assert_output --partial 2026-01-02
  assert_file_exists "$SIL_LIBRARY/replacedWithHigherRes/$ID-$before.mp3"
  run grep -c "$ID	$ID" "$SIL_LIBRARY/ReplacedImages.tsv"
  assert_output 1
  assert_link_exists "$SIL_LIBRARY/tags/Road Trip/$ID.mp3"

  ffmpeg -v error -nostdin -y -f lavfi -i "sine=frequency=880:duration=0.5" -ac 1 \
    -c:a libmp3lame -b:a 32k served/song.mp3
  run processURI "$ID"
  assert_failure
  assert_output --partial "[NOMATCH] No longer the same audio as ${ID:0:12}"
  cmp "$STORED" refetched.mp3
  run libraryCheck
  assert_success
}

@test "REFETCH of an audio ID with only a local source is NOSOURCE" {
  processURI "some  clips/a  song.mp3" 2> /dev/null
  SIL_REFETCH=1
  run processURI "$ID"
  assert_failure
  assert_output --partial "[NOSOURCE]"
}

# bats file_tags=REQ-09

@test "CHECK reports audio that doesn't match its ID, and an index line for audio" {
  processURI "some  clips/a  song.mp3" 2> /dev/null
  run libraryCheck
  assert_success
  printf '%s %s\n' "$ID" "$(printf '0%.0s' {1..64})" >> "$SIL_LIBRARY/images/fingerprints.txt"
  run libraryCheck
  assert_failure
  assert_output --partial "Fingerprint index lists audio, which has no fingerprint"
  run libraryRebuild
  assert_success
  assert_output --partial "Fingerprint index rebuilt: 0 images"
  run libraryCheck
  assert_success
  makeClip mp3vbr other.mp3
  cp other.mp3 "$STORED"
  run libraryCheck
  assert_failure
  assert_output --partial "Its audio ID is $(audioId other.mp3 MP3)"
}

@test "REBUILD renames audio to its ID and suffix, keeping its tags, sources and name" {
  SIL_TAG="Road  Trip"
  processURI "some  clips/a  song.mp3" 2> /dev/null
  ## As an older SIL would have stored it: by sha1sum, with a wrong suffix
  local sum old
  sum="$(sha1sum < "$STORED" | cut -c1-40)"
  old="$SIL_LIBRARY/images/${sum:0:2}/$sum.jpg"
  mkdir -p "${old%/*}"
  mv "$STORED" "$old"
  ln -sfn "../../images/${sum:0:2}/$sum.jpg" "$SIL_LIBRARY/tags/Road Trip/$sum.jpg"
  rm "$SIL_LIBRARY/tags/Road Trip/$ID.mp3"
  sed -i "s/$ID/$sum/" "$SIL_LIBRARY/images/sources.txt"
  run libraryRebuild
  assert_success
  assert_output --partial "Renamed: images/${sum:0:2}/$sum.jpg -> images/${ID:0:2}/$ID.mp3"
  assert_file_exists "$STORED"
  assert_link_exists "$SIL_LIBRARY/tags/Road Trip/$ID.mp3"
  run sourcesOf "$ID"
  assert_output "file:a  song.mp3"
  run libraryCheck
  assert_success
}
