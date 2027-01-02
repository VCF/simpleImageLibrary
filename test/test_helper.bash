#!/usr/bin/env bash

# Establish the project root path relative to this file
PROJECT_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
export PROJECT_ROOT

# Resolve paths to vendored libraries
BATS_SUPPORT_DIR="${PROJECT_ROOT}/test/libs/bats-support"
BATS_ASSERT_DIR="${PROJECT_ROOT}/test/libs/bats-assert"
BATS_FILE_DIR="${PROJECT_ROOT}/test/libs/bats-file"

# Force load the helper frameworks
load "${BATS_SUPPORT_DIR}/load.bash"
load "${BATS_ASSERT_DIR}/load.bash"
load "${BATS_FILE_DIR}/load.bash"

# Common Sandbox Hook: Isolate file generation side-effects, and keep the real
# ~/.sil.conf from affecting tests
setup_sandbox() {
  TEST_SANDBOX="$(mktemp -d -t bats-sandbox.XXXXXX)"
  export TEST_SANDBOX
  export HOME="$TEST_SANDBOX/home"
  mkdir -p "$HOME"
  cd "$TEST_SANDBOX" || exit 1
}

teardown_sandbox() {
  if [[ -d "${TEST_SANDBOX:-}" && "${TEST_SANDBOX}" == *bats-sandbox* ]]; then
    # Left first, as a shell started in a deleted folder prints an error
    cd / || return
    rm -rf "$TEST_SANDBOX"
  fi
}

# Turn a library into one from before the layout file (image layout 1, see
# REQ-05): each image moved into an images/xx/yy/ folder, every tag link
# pointed at its new place, and the layout file removed.
# Arguments:
#   $1 - Library folder
toLayout1() {
  local lib="$1" f name old link
  local -a files links
  rm -f "$lib/images/layout.txt"
  mapfile -t files < <(find "$lib/images" -mindepth 2 -maxdepth 2 -type f)
  for f in "${files[@]}"; do
    name="${f##*/}"
    mkdir -p "$lib/images/${name:0:2}/${name:2:2}"
    mv "$f" "$lib/images/${name:0:2}/${name:2:2}/$name"
  done
  mapfile -t links < <(find "$lib/tags" -type l)
  for link in "${links[@]}"; do
    name="${link##*/}"
    old="$lib/images/${name:0:2}/${name:2:2}/$name"
    [[ -f "$old" ]] || continue
    ln -sfn "$(realpath -ms --relative-to="${link%/*}" "$old")" "$link"
  done
}

# List every stored image by file name and content hash, whatever folder
# holds it, so the same images in another layout list the same.
# Arguments:
#   $1 - Library folder
imageMap() {
  find "$1/images" -mindepth 2 -type f -exec sha1sum {} + \
    | awk '{ n = $2; sub(/.*\//, "", n); print n, $1 }' | LC_ALL=C sort
}

# List every tag link with the name of what it reaches, or BROKEN, so the
# same tags in another image layout list the same.
# Arguments:
#   $1 - Library folder
linkMap() {
  local link target
  find "$1/tags" -type l | LC_ALL=C sort | while IFS= read -r link; do
    target="$(readlink -e "$link")" || target=BROKEN
    printf '%s -> %s\n' "${link#"$1"/}" "${target##*/}"
  done
}

# Make a short audio clip for a test (TECH-02): a sine tone, encoded as
# the kind given, with any further ffmpeg output options (eg -metadata).
# The same kind and options give the same audio, so the same ID.
# Arguments:
#   $1 - Kind: mp3, mp3vbr, mp3mono (MPEG-2), vorbis, oggflac, opus, flac,
#        aac, alac, mp4 (audio-only MP4, which file(1) calls video/mp4),
#        weba, wav, adts (raw AAC), midi (fixed bytes, not ffmpeg)
#   $2 - Output file
#   $@ - Further ffmpeg output options
makeClip() {
  local kind="$1" out="$2"
  shift 2
  local -a enc
  case "$kind" in
    mp3) enc=(-c:a libmp3lame -b:a 32k -f mp3) ;;
    mp3vbr) enc=(-c:a libmp3lame -q:a 6 -f mp3) ;;
    mp3mono) enc=(-c:a libmp3lame -b:a 16k -ar 16000 -f mp3) ;;
    vorbis) enc=(-c:a libvorbis -f ogg) ;;
    oggflac) enc=(-c:a flac -f ogg) ;;
    opus) enc=(-c:a libopus -ar 16000 -b:a 16k -f ogg) ;;
    flac) enc=(-c:a flac -f flac) ;;
    aac) enc=(-c:a aac -b:a 32k -f ipod) ;;
    alac) enc=(-c:a alac -f ipod) ;;
    mp4) enc=(-c:a aac -b:a 32k -f mp4) ;;
    weba) enc=(-c:a libopus -ar 16000 -b:a 16k -f webm) ;;
    wav) enc=(-c:a pcm_s16le -f wav) ;;
    adts) enc=(-c:a aac -b:a 32k -f adts) ;;
    midi)
      printf 'MThd\0\0\0\006\0\0\0\001\0\140MTrk\0\0\0\004\0\377\057\0' > "$out"
      return
      ;;
    *) return 1 ;;
  esac
  ffmpeg -v error -nostdin -y -f lavfi -i "sine=frequency=440:duration=0.5" -ac 1 \
    -map_metadata -1 -fflags +bitexact -flags:a +bitexact "${enc[@]}" "$@" "$out"
}

# Write a number as 4 bytes, big-endian, as a FLAC picture block holds it
# Arguments:
#   $1 - Number
_testBigEndian32() {
  local shift
  for shift in 24 16 8 0; do
    # shellcheck disable=SC2059 # The format is the byte, built as an escape
    printf "\\x$(printf %02x $((($1 >> shift) & 255)))"
  done
}

# Add cover art (a small red square) to an audio file, keeping its audio as
# it is. MP3, FLAC and MP4 get an attached picture stream. ffmpeg can't add
# one to Ogg, so Vorbis and Opus get the standard Vorbis comment
# METADATA_BLOCK_PICTURE: a FLAC picture block (front cover, MIME type,
# size, image) in base64, written from an ffmetadata file, with the file's
# own tags copied back beside it.
# Arguments:
#   $1 - Audio file
#   $2 - Output file
#   $3 - Output format for ffmpeg (eg mp3, flac, ipod, ogg)
addCoverArt() {
  local art meta
  art="$(mktemp --suffix=.png)"
  ffmpeg -v error -nostdin -y -f lavfi -i color=c=red:s=32x32 -frames:v 1 "$art"
  if [[ "$3" != ogg ]]; then
    ffmpeg -v error -nostdin -y -i "file:$1" -i "$art" -map 0:a -map 1 -c copy \
      -disposition:v attached_pic -f "$3" "$2"
    rm -f "$art"
    return
  fi
  meta="$(mktemp)"
  ## Type 3, MIME type, no description, 32x32 at 24 bits, no palette
  {
    printf ';FFMETADATA1\nMETADATA_BLOCK_PICTURE='
    {
      _testBigEndian32 3
      _testBigEndian32 9
      printf 'image/png'
      _testBigEndian32 0
      _testBigEndian32 32
      _testBigEndian32 32
      _testBigEndian32 24
      _testBigEndian32 0
      _testBigEndian32 "$(stat -c %s "$art")"
      cat "$art"
    } | base64 -w0 | sed 's/=/\\=/g'
    printf '\n'
  } > "$meta"
  ffmpeg -v error -nostdin -y -i "file:$1" -f ffmetadata -i "$meta" -map 0:a -c copy \
    -map_metadata 0:s:a:0 -map_metadata:s:a:0 1:g -metadata:s:a:0 encoder= -f ogg "$2"
  rm -f "$art" "$meta"
}

# Succeed if an audio file holds cover art that ffprobe reads as a picture
# Arguments:
#   $1 - Audio file
hasCoverArt() {
  ffprobe -v error -show_entries stream=codec_name:stream_disposition=attached_pic \
    -of compact "file:$1" < /dev/null | grep -q '^stream|codec_name=png|disposition:attached_pic=1'
}
