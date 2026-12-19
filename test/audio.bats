#!/usr/bin/env bats
## Tests for src/audio.sh: recognizing audio and its IDs (AUD-01, AUD-02)

# shellcheck disable=SC2030,SC2031,SC2034

bats_require_minimum_version 1.5.0

load test_helper

setup() {
  setup_sandbox
  myDir="$PROJECT_ROOT"
  source "$PROJECT_ROOT/src/utils.sh"
  srcLib "image"
  DATA="$PROJECT_ROOT/test/data/audio"
  mkdir -p "a  clip dir"
  cd "a  clip dir" || return 1
}

teardown() {
  teardown_sandbox
}

# --- format ----------------------------------------------------------
# bats file_tags=AUD-01

@test "audioFormat recognizes each supported format by content, whatever its name" {
  local kind want
  for kind in mp3:MP3 mp3vbr:MP3 mp3mono:MP3 vorbis:OGG oggflac:OGG opus:OPUS flac:FLAC \
    aac:M4A alac:M4A mp4:M4A weba:WEBA wav:WAV; do
    want="${kind#*:}"
    kind="${kind%%:*}"
    makeClip "$kind" "a $kind clip.jpg"
    run audioFormat "a $kind clip.jpg"
    assert_success
    assert_output "$want"
    run imageFormat "a $kind clip.jpg"
    assert_success
    assert_output "$want"
  done
}

@test "each audio format has its own suffix, unlike any image or video suffix" {
  local format suffix
  for format in "${!_silAudioSuffix[@]}"; do
    suffix="$(formatSuffix "$format")"
    [[ -n "$suffix" ]]
    [[ " ${_silImageSuffix[*]} " != *" $suffix "* ]]
  done
  assert_equal "$(formatSuffix MP3)" mp3
  assert_equal "$(formatSuffix M4A)" m4a
  assert_equal "$(formatSuffix WEBA)" weba
}

@test "audio with cover art is audio in each format; an MP4 with a video stream is a video" {
  local kind want muxer
  for kind in mp3:MP3:mp3 flac:FLAC:flac aac:M4A:ipod vorbis:OGG:ogg opus:OPUS:ogg; do
    IFS=: read -r kind want muxer <<< "$kind"
    makeClip "$kind" "plain $kind"
    addCoverArt "plain $kind" "art $kind" "$muxer"
    hasCoverArt "art $kind" || fail "no art added to $kind"
    run audioFormat "art $kind"
    assert_success
    assert_output "$want"
  done
  ffmpeg -v error -nostdin -f lavfi -i "testsrc=size=64x64:rate=5:duration=1" \
    -f lavfi -i "sine=duration=1" -c:v libx264 -c:a aac -shortest -f mp4 "a video"
  run audioFormat "a video"
  assert_failure 1
  run imageFormat "a video"
  assert_success
  assert_output MP4
}

@test "an MP3 with ReplayGain, which ffprobe gives as stream side data, is MP3" {
  makeClip mp3 "a gain clip" -metadata "REPLAYGAIN_TRACK_GAIN=-6.00 dB"
  run audioFormat "a gain clip"
  assert_success
  assert_output MP3
}

@test "MIDI, raw AAC and other audio are unsupported" {
  makeClip midi "a midi"
  run audioFormat "a midi"
  assert_failure 3
  assert_output MIDI
  makeClip adts "raw aac"
  run imageFormat "raw aac"
  assert_failure 3
  assert_output --partial "audio/x-hx-aac-adts"
}

@test "audio with no readable audio stream is damaged; images are not audio" {
  makeClip flac "whole flac"
  head -c 100 "whole flac" > "cut flac"
  run audioFormat "cut flac"
  assert_failure 2
  run imageFormat "cut flac"
  assert_failure 2
  run audioFormat "$PROJECT_ROOT/test/data/images/plasma.png"
  assert_failure 1
}

# --- ID --------------------------------------------------------------
# bats file_tags=AUD-02

@test "committed clips keep their pinned IDs" {
  run audioId "$DATA/tone.mp3" MP3
  assert_output 8464450d6982b39cc9f618025485798177869d08
  run audioId "$DATA/tone.flac" FLAC
  assert_output 50df882489e53759cb58d040e75c862b1d736099
  run audioId "$DATA/tone.opus" OPUS
  assert_output d2fb8a6f5fbf96f02d2d1d084e6378aac4e38f4e
}

@test "SIL's own MP3 and FLAC IDs equal ffmpeg's" {
  local kind format
  for kind in mp3 mp3vbr mp3mono flac; do
    makeClip "$kind" "clip $kind"
    format="$(audioFormat "clip $kind")"
    assert_equal "$(audioId "clip $kind" "$format")" "$(ffmpegAudioId "clip $kind")"
  done
  makeClip mp3 "no xing" -write_xing 0
  assert_equal "$(audioId "no xing" MP3)" "$(ffmpegAudioId "clip mp3")"
}

@test "finding an MP3's audio bytes without a Xing header writes nothing to STDERR" {
  makeClip mp3 "no xing" -write_xing 0
  run --separate-stderr mp3AudioRange "no xing"
  assert_success
  assert_equal "$stderr" ""
}

## Check that every file given has the same ID, and a different sha1sum
## Arguments:
##   $1 - Format
##   $@ - Files
sameIdNewSum() {
  local format="$1" first sum
  shift
  first="$(audioId "$1" "$format")"
  [[ "$first" =~ ^[0-9a-f]{40}$ ]]
  local -A sums=()
  for f in "$@"; do
    assert_equal "$(audioId "$f" "$format")" "$first"
    sum="$(sha1sum < "$f")"
    [[ -z "${sums[$sum]:-}" ]] || fail "$f has the same sha1sum as ${sums[$sum]}"
    sums[$sum]="$f"
  done
}

@test "an MP3's ID survives retagging, art, ID3 versions and an ID3v1 trailer" {
  makeClip mp3 "plain.mp3"
  ffmpeg -v error -nostdin -i plain.mp3 -c copy -metadata "title=A  Song" -id3v2_version 3 \
    "v23.mp3"
  ffmpeg -v error -nostdin -i plain.mp3 -c copy -metadata "title=Other" -id3v2_version 4 \
    -write_id3v1 1 "v1 trailer.mp3"
  addCoverArt plain.mp3 "with art.mp3" mp3
  ffmpeg -v error -nostdin -i "with art.mp3" -map 0:a -c copy -metadata "artist=Me" \
    "art removed.mp3"
  sameIdNewSum MP3 plain.mp3 v23.mp3 "v1 trailer.mp3" "with art.mp3" "art removed.mp3"
}

@test "FLAC, Ogg Vorbis, Opus and M4A IDs survive retagging and art" {
  local kind muxer
  for kind in flac:flac vorbis:ogg opus:ogg aac:ipod; do
    muxer="${kind#*:}"
    kind="${kind%%:*}"
    makeClip "$kind" "plain $kind"
    ffmpeg -v error -nostdin -i "plain $kind" -c copy -metadata "title=Name" -f "$muxer" \
      "tagged $kind"
    addCoverArt "tagged $kind" "art $kind" "$muxer"
    hasCoverArt "art $kind" || fail "no art added to $kind"
    sameIdNewSum "$(audioFormat "plain $kind")" "plain $kind" "tagged $kind" "art $kind"
  done
}

@test "different audio gets a different ID" {
  makeClip mp3 "first.mp3"
  ffmpeg -v error -nostdin -f lavfi -i "sine=frequency=880:duration=0.5" -ac 1 \
    -c:a libmp3lame -b:a 32k "second.mp3"
  [[ "$(audioId first.mp3 MP3)" != "$(audioId second.mp3 MP3)" ]]
}

@test "fileHash gives audio its ID, recognizing it by content or stored suffix" {
  makeClip mp3 "a clip"
  local id
  id="$(audioId "a clip" MP3)"
  run fileHash "a clip"
  assert_output "$id"
  run fileHash "a clip" MP3
  assert_output "$id"
  cp "a clip" "$id.mp3"
  run storedHash "$id.mp3"
  assert_output "$id"
  run fileHash "$PROJECT_ROOT/test/data/images/plasma.png"
  assert_output "$(sha1sum < "$PROJECT_ROOT/test/data/images/plasma.png" | cut -c1-40)"
}

@test "a FLAC file whose audio is cut off has no ID" {
  makeClip flac "whole"
  head -c 100 whole > "cut"
  run audioId cut FLAC
  assert_failure
}

@test "storeImage stores audio under its ID, with no fingerprint index line" {
  srcLib "library"
  SIL_LIBRARY="$TEST_SANDBOX/my  lib"
  initLibrary "$SIL_LIBRARY" 2> /dev/null
  makeClip opus "a  song"
  local id
  storeImage "a  song" id
  assert_equal "$id" "$(audioId "a  song" OPUS)"
  assert_file_exists "$SIL_LIBRARY/images/${id:0:2}/$id.opus"
  run grep -c "^$id" "$SIL_LIBRARY/images/fingerprints.txt"
  assert_output 0
}

# --- tags and store markers ------------------------------------------
# bats file_tags=REQ-10

@test "audioTags reads container and stream tags, not cover art's, with '|' kept" {
  makeClip mp3 "a  song.mp3" -metadata "title=One | Two" -metadata "artist=Duck"
  addCoverArt "a  song.mp3" art.mp3 mp3
  run audioTags art.mp3
  assert_success
  assert_line "$(printf 'title\tOne | Two')"
  assert_line "$(printf 'artist\tDuck')"
  refute_output --partial "Cover"
  makeClip vorbis "a  song.ogg" -metadata "ARTIST=Goose"
  run audioTags "a  song.ogg"
  assert_line "$(printf 'ARTIST\tGoose')"
}

# bats test_tags=WEB-34
@test "audioProbe gives tags, then the length and the first cover's stream" {
  makeClip mp3 "a  song.mp3" -metadata "title=One"
  addCoverArt "a  song.mp3" "with art.mp3" mp3
  run audioProbe "with art.mp3"
  assert_success
  assert_line --index 0 "$(printf 'T\ttitle\tOne')"
  assert_line --regexp $'^D\t0\\.5[0-9]*$'
  assert_line --index $(( ${#lines[@]} - 1 )) "$(printf 'P\t1\tpng')"
  refute_output --partial "Cover"
  run audioProbe "a  song.mp3"
  refute_output --regexp $'(^|\n)P\t'
}

@test "audioTags decodes ffprobe's escapes; line breaks and tabs become spaces" {
  # shellcheck disable=SC1003 # The backslashes before quotes are meant literally
  makeClip mp3 "a  song.mp3" -metadata "title=$(printf 'Line one\nLine two')" \
    -metadata "artist=$(printf 'Tab\there')" -metadata "comment=$(printf 'cr\rhere')" \
    -metadata 'album=back\slash, \n kept\' -metadata 'id3v2_priv.www.amazon.com=\x00'
  run audioTags "a  song.mp3"
  assert_success
  assert_line "$(printf 'title\tLine one Line two')"
  assert_line "$(printf 'artist\tTab here')"
  assert_line "$(printf 'comment\tcr here')"
  # shellcheck disable=SC1003
  assert_line "$(printf 'album\t%s' 'back\slash, \n kept\')"
  assert_line "$(printf 'id3v2_priv.www.amazon.com\t%s' '\x00')"
}

@test "isCommercialAudio finds each store marker, in MP3, Ogg and FLAC" {
  makeClip mp3 plain.mp3 -metadata "comment=freemusicarchive.org/music/Duck"
  run isCommercialAudio plain.mp3
  assert_failure
  makeClip mp3 uits.mp3 -metadata 'id3v2_priv.www.amazon.com=\x00\x00'
  isCommercialAudio uits.mp3
  makeClip mp3 "song id.mp3" -metadata "comment=Amazon.com Song ID: 123"
  isCommercialAudio "song id.mp3"
  makeClip vorbis band.ogg -metadata "COMMENT=Visit https://duck.Bandcamp.com"
  isCommercialAudio band.ogg
  makeClip flac band.flac -metadata "comment=https://duck.bandcamp.com"
  isCommercialAudio band.flac
}

# bats test_tags=AUD-04
@test "a media tag starting CD, in any case, marks a CD rip, which is commercial; Vinyl doesn't" {
  makeClip mp3 rip.mp3 -metadata TMED=CD
  isCommercialAudio rip.mp3
  makeClip flac rip.flac -metadata MEDIA=cd-r
  isCommercialAudio rip.flac
  makeClip opus rip.opus -metadata "MEDIA=Enhanced CD"
  run isCommercialAudio rip.opus
  assert_failure
  makeClip vorbis vinyl.ogg -metadata MEDIA=Vinyl
  run isCommercialAudio vinyl.ogg
  assert_failure
}

@test "isCommercialAudio isn't fooled by a marker inside another tag's value" {
  makeClip mp3 sly.mp3 -metadata 'title=x|tag:id3v2_priv.www.amazon.com=1' \
    -metadata "artist=Amazon.com Song ID 1" -metadata "comment=Not from Amazon.com Song ID"
  run audioTags sly.mp3
  assert_line "$(printf 'title\tx|tag:id3v2_priv.www.amazon.com=1')"
  run isCommercialAudio sly.mp3
  assert_failure
}
