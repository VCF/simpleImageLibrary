#!/usr/bin/env bats
## Tests for album folders (AUD-04) in src/album.sh: what a folder may
## hold, its cover, the CD mark, and loading from the command line and
## manifests. Album folders are built from generated clips, with covers
## made by ImageMagick

# Each bats test runs in its own subshell, which is intended, and SIL_*
# parameters are read by the sourced code
# shellcheck disable=SC2030,SC2031,SC2034

load test_helper

setup() {
  setup_sandbox
  myDir="$PROJECT_ROOT"
  source "$PROJECT_ROOT/src/utils.sh"
  srcLib "params"
  srcLib "library"
  srcLib "manifest"
  resetParams
  SIL_LIBRARY="$TEST_SANDBOX/my  lib"
  initLibrary "$SIL_LIBRARY" 2> /dev/null
  ALB="$TEST_SANDBOX/My  Rips/Get  Nervous"
  mkdir -p "$ALB"
}

teardown() {
  teardown_sandbox
}

## Make an album's tracks, one per kind, as '0N  track.<suffix>' in a
## folder, each of a different length so each has its own ID, all with the
## album's name in their tags
## Arguments: $1 - folder; $2 - first track number; $@ - from $3, kinds
## (as makeClip takes them)
fillAlbum() {
  local dir="$1" n="$2" kind suffix
  shift 2
  mkdir -p "$dir"
  for kind in "$@"; do
    case "$kind" in
      vorbis) suffix=ogg ;;
      aac) suffix=m4a ;;
      *) suffix="$kind" ;;
    esac
    makeClip "$kind" "$dir/0$n  track.$suffix" -t "0.$n" -metadata album="Get Nervous"
    n=$(( n + 1 ))
  done
}

## Make a cover image
## Arguments: $1 - path; $2 - size (default 64x64)
makeCover() {
  convert -size "${2:-64x64}" xc:red "$1"
}

## The stored file of a source track, by its ID
## Arguments: $1 - source track
storedTrack() {
  local id
  id="$(audioId "$1" "$(audioFormat "$1")")"
  findStoredImage "$id"
}

## Width of the cover art in an audio file
## Arguments: $1 - audio file
artWidth() {
  ffprobe -v error -show_entries stream=width:stream_disposition=attached_pic -of csv=p=0 \
    "file:$1" < /dev/null | awk -F, '$2 == 1 { print $1 }'
}

## Codec of the cover art in an audio file
## Arguments: $1 - audio file
artCodec() {
  ffprobe -v error -show_entries stream=codec_name:stream_disposition=attached_pic -of csv=p=0 \
    "file:$1" < /dev/null | awk -F, '$2 == 1 { print $1 }'
}

## Run sil in the sandbox's library, without a terminal to ask at
silAlbumRun() {
  run "$PROJECT_ROOT/sil" "LIBRARY=$SIL_LIBRARY" HEADLESS "$@"
}

# --- the CD mark and the cover ---------------------------------------
# bats file_tags=AUD-04

@test "each track is stored with the cover and CD mark, under the source's ID, sources unchanged" {
  local track stored
  fillAlbum "$ALB" 1 mp3 flac vorbis opus weba
  makeCover "$ALB/cover.png"
  sha1sum "$ALB"/* > before.sha
  silAlbumRun TAG=Driving "ALBUMFOLDER=$ALB/"
  assert_success
  sha1sum -c --quiet before.sha
  assert_equal "$(grep -c '\[ADDED\]' <<< "$output")" 5
  assert_output --partial "WebM can't hold cover art: stored without it"
  for track in "$ALB"/*track*; do
    stored="$(storedTrack "$track")"
    assert_file_exists "$stored"
    isCdMedia "$(audioMedia "$stored")"
    grep -qxF "$(audioIgnoreLine "${stored##*/}")" "$SIL_LIBRARY/images/.gitignore"
    if [[ "$track" == *.weba ]]; then
      run audioHasArt "$stored"
      assert_failure
    else
      hasCoverArt "$stored"
    fi
  done
  assert_equal "$(find "$SIL_LIBRARY/tags/Source/CD" -type l | wc -l)" 5
  assert_equal "$(find "$SIL_LIBRARY/tags/Driving" -type l | wc -l)" 5
  ## The cover is in the tracks only, not an image of the library
  assert_equal "$(find "$SIL_LIBRARY/images" -name '*.png' | wc -l)" 0
  run grep -vc '^#' "$SIL_LIBRARY/images/fingerprints.txt"
  assert_output 0
}

# bats test_tags=AUD-02,REQ-05
@test "REFETCH of unchanged CD tracks changes nothing: the mark and cover are added again first" {
  local track cover
  local -a ids=()
  ## FLAC in Ogg and WebM are marked by ffmpeg, the others by their own tools
  for cover in png jpg; do
    fillAlbum "$ALB/$cover" "$(( ${#ids[@]} + 1 ))" mp3 flac vorbis opus weba
    makeClip oggflac "$ALB/$cover/flac.oga" -t "0.2$(( ${#ids[@]} + 1 ))"
    makeCover "$ALB/$cover/cover.$cover"
    silAlbumRun "ALBUMFOLDER=$ALB/$cover"
    assert_success
    for track in "$ALB/$cover"/*.{mp3,flac,ogg,opus,weba,oga}; do
      ids+=("$(audioId "$track" "$(audioFormat "$track")")")
    done
  done
  sha1sum "$ALB"/*/* > before.sha
  find "$SIL_LIBRARY/images" -type f -name '*.*' ! -name '*.txt' -exec sha1sum {} + > stored.sha
  silAlbumRun REFETCH "${ids[@]}"
  assert_success
  assert_equal "$(grep -c '\[REFETCHED\] .* - same file as before' <<< "$output")" 12
  sha1sum -c --quiet before.sha
  sha1sum -c --quiet stored.sha
  assert_not_exists "$SIL_LIBRARY/replacedWithHigherRes"
}

# bats test_tags=AUD-02,REQ-10
@test "REFETCH of a retagged CD track keeps its mark, cover and place out of git" {
  local track="$ALB/01  track.flac" stored
  fillAlbum "$ALB" 1 flac
  makeCover "$ALB/cover.png"
  silAlbumRun "ALBUMFOLDER=$ALB"
  assert_success
  stored="$(storedTrack "$track")"
  metaflac --set-tag="TITLE=New  Title" "$track"
  silAlbumRun REFETCH "$(basename "${stored%.*}")"
  assert_success
  assert_output --partial "[REFETCHED]"
  audioTags "$stored" | grep -qi 'title.New  Title'
  assert_equal "$(audioMedia "$stored")" CD
  assert_equal "$(artWidth "$stored")" 64
  grep -qxF "$(audioIgnoreLine "${stored##*/}")" "$SIL_LIBRARY/images/.gitignore"
  ## The file's own art and media tag are kept over the stored track's
  makeCover other.png 48x48
  metaflac --import-picture-from=other.png --set-tag=MEDIA=Vinyl "$track"
  silAlbumRun REFETCH "$(basename "${stored%.*}")"
  assert_success
  assert_output --partial "Its media tag says 'Vinyl'"
  assert_equal "$(artWidth "$stored")" 48
  assert_equal "$(audioMedia "$stored")" Vinyl
}

# bats test_tags=AUD-02,REQ-05
@test "ALBUMFOLDER with REFETCH replaces its stored tracks, keeping their mark and cover" {
  local stored other
  fillAlbum "$ALB" 1 flac mp3
  makeCover "$ALB/cover.png"
  silAlbumRun "ALBUMFOLDER=$ALB"
  assert_success
  stored="$(storedTrack "$ALB/01  track.flac")"
  other="$(sha1sum < "$(storedTrack "$ALB/02  track.mp3")")"
  metaflac --set-tag="TITLE=New  Title" "$ALB/01  track.flac"
  silAlbumRun REFETCH "ALBUMFOLDER=$ALB"
  assert_success
  assert_output --regexp "\[REFETCHED\] [0-9a-f]{12} - replaced its file with the same audio"
  assert_output --regexp "\[REFETCHED\] [0-9a-f]{12} - same file as before"
  refute_output --partial "without the CD mark"
  audioTags "$stored" | grep -qi 'title.New  Title'
  assert_equal "$(audioMedia "$stored")" CD
  assert_equal "$(artWidth "$stored")" 64
  assert_equal "$(sha1sum < "$(storedTrack "$ALB/02  track.mp3")")" "$other"
}

# bats test_tags=AUD-02,REQ-10
@test "ALBUMFOLDER with REFETCH adds the mark and cover to tracks stored without them" {
  local track stored
  fillAlbum "$ALB" 1 mp3 flac vorbis opus weba
  silAlbumRun "$ALB"/*track*
  assert_success
  assert_not_exists "$SIL_LIBRARY/tags/Source/CD"
  sha1sum "$ALB"/* > before.sha
  makeCover "$ALB/cover.png"
  silAlbumRun REFETCH "ALBUMFOLDER=$ALB"
  assert_success
  assert_equal "$(grep -c '\[REFETCHED\] .* - replaced its file with the same audio' <<< "$output")" 5
  refute_output --partial "without the CD mark"
  refute_output --partial "Stored as a CD track"
  sha1sum -c --quiet before.sha
  for track in "$ALB"/*track*; do
    stored="$(storedTrack "$track")"
    assert_equal "$(audioMedia "$stored")" CD
    grep -qxF "$(audioIgnoreLine "${stored##*/}")" "$SIL_LIBRARY/images/.gitignore"
    [[ "$track" == *.weba ]] || assert_equal "$(artWidth "$stored")" 64
  done
  assert_equal "$(find "$SIL_LIBRARY/tags/Source/CD" -type l | wc -l)" 5
  ## Again, there is nothing left to add
  silAlbumRun REFETCH "ALBUMFOLDER=$ALB"
  assert_success
  assert_equal "$(grep -c '\[REFETCHED\] .* - same file as before' <<< "$output")" 5
}

# bats test_tags=AUD-02
@test "ALBUMFOLDER with REFETCH gives the cover only if neither the file nor the stored track has art" {
  local stored
  ## 1: marked, no art. 2: marked, its art only in the stored track.
  ## 3: unmarked, likewise. 4: unmarked, the file has its own art
  fillAlbum "$ALB" 1 flac flac flac flac
  makeCover "$TEST_SANDBOX/own  art.png" 48x48
  cp "$ALB/02  track.flac" "$ALB/03  track.flac" "$TEST_SANDBOX"
  metaflac "--import-picture-from=$TEST_SANDBOX/own  art.png" \
    "$ALB/02  track.flac" "$ALB/03  track.flac" "$ALB/04  track.flac"
  silAlbumRun "$ALB/03  track.flac" "$ALB/04  track.flac"
  assert_success
  mkdir "$TEST_SANDBOX/aside"
  mv "$ALB/03  track.flac" "$ALB/04  track.flac" "$TEST_SANDBOX/aside"
  silAlbumRun "ALBUMFOLDER=$ALB"
  assert_success
  mv "$TEST_SANDBOX/aside"/* "$ALB"
  mv "$TEST_SANDBOX/02  track.flac" "$TEST_SANDBOX/03  track.flac" "$ALB"
  makeCover "$ALB/cover.png"
  silAlbumRun REFETCH "ALBUMFOLDER=$ALB"
  assert_success
  assert_equal "$(grep -c '\[REFETCHED\]' <<< "$output")" 4
  assert_equal "$(artWidth "$(storedTrack "$ALB/01  track.flac")")" 64
  for stored in 02 03 04; do
    stored="$(storedTrack "$ALB/$stored  track.flac")"
    assert_equal "$(artWidth "$stored")" 48
    assert_equal "$(audioMedia "$stored")" CD
  done
}

# bats test_tags=AUD-02,REQ-10
@test "ALBUMFOLDER with REFETCH keeps another media tag, with one warning, and adds the cover" {
  local stored
  makeClip mp3 "$ALB/01 vinyl.mp3" -t 0.3 -metadata TMED=Vinyl
  silAlbumRun "$ALB/01 vinyl.mp3"
  assert_success
  makeCover "$ALB/cover.png"
  silAlbumRun REFETCH "ALBUMFOLDER=$ALB"
  assert_success
  assert_output --partial "[REFETCHED]"
  assert_equal "$(grep -c "Its media tag says 'Vinyl'" <<< "$output")" 1
  refute_output --partial "Stored before without the CD mark"
  stored="$(storedTrack "$ALB/01 vinyl.mp3")"
  assert_equal "$(audioMedia "$stored")" Vinyl
  assert_equal "$(artWidth "$stored")" 64
  ## Never made, as nothing stored is commercial
  assert_not_exists "$SIL_LIBRARY/images/.gitignore"
}

# bats test_tags=AUD-02,REQ-10
@test "REFETCH of a single track stored without the mark adds neither mark nor cover" {
  local stored uri
  fillAlbum "$ALB" 1 mp3
  makeCover "$ALB/cover.png"
  silAlbumRun "$ALB/01  track.mp3"
  assert_success
  stored="$(storedTrack "$ALB/01  track.mp3")"
  for uri in "$ALB/01  track.mp3" "$(basename "${stored%.*}")"; do
    silAlbumRun REFETCH "$uri"
    assert_success
    assert_output --partial "same file as before"
    cmp "$stored" "$ALB/01  track.mp3"
  done
}

# bats test_tags=AUD-02,REQ-05
@test "ALBUMFOLDER with REFETCH of a track whose path isn't recorded is a DUPE, then replaces it" {
  local stored
  fillAlbum "$ALB" 1 mp3
  cp "$ALB/01  track.mp3" "$TEST_SANDBOX/else  where.mp3"
  silAlbumRun "$TEST_SANDBOX/else  where.mp3"
  assert_success
  stored="$(storedTrack "$ALB/01  track.mp3")"
  silAlbumRun REFETCH "ALBUMFOLDER=$ALB"
  assert_success
  assert_output --partial "[DUPE]"
  assert_output --partial "Stored before without the CD mark, and left without it"
  cmp "$stored" "$ALB/01  track.mp3"
  silAlbumRun REFETCH "ALBUMFOLDER=$ALB"
  assert_success
  assert_output --partial "[REFETCHED]"
  assert_equal "$(audioMedia "$stored")" CD
}

# bats test_tags=AUD-02,REQ-08
@test "REFETCH leaves a CD track as it was if the mark can't be added: STOREFAIL" {
  local stored sum
  makeClip aac "$ALB/plain.m4a"
  ## As a tagger marks it, which ffmpeg writes only this way
  ffmpeg -v error -nostdin -i "$ALB/plain.m4a" -c copy -movflags use_metadata_tags \
    -metadata MEDIA=CD "$ALB/marked.m4a"
  silAlbumRun "$ALB/marked.m4a"
  assert_success
  stored="$(storedTrack "$ALB/marked.m4a")"
  isCdMedia "$(audioMedia "$stored")"
  sum="$(sha1sum < "$stored")"
  mv "$ALB/plain.m4a" "$ALB/marked.m4a"
  silAlbumRun REFETCH "$(basename "${stored%.*}")"
  assert_failure
  assert_output --partial "[STOREFAIL] SIL can't write the CD mark into M4A"
  assert_equal "$(sha1sum < "$stored")" "$sum"
}

# bats test_tags=REQ-05
@test "each track's full path is recorded, not that of a prepared copy" {
  fillAlbum "$ALB" 1 mp3 flac
  makeCover "$ALB/cover.png"
  silAlbumRun "ALBUMFOLDER=$ALB/"
  assert_success
  run bash -c 'grep -v "^#" "$1" | cut -c 42- | sort' - "$SIL_LIBRARY/images/localSources.txt"
  assert_output "$ALB/01  track.mp3
$ALB/02  track.flac"
}

@test "a track's own art is never replaced, and a track marked by its ripper isn't marked again" {
  local stored
  makeClip mp3 "plain.mp3" -t 0.3 -metadata TMED=CD-R
  addCoverArt plain.mp3 "$ALB/01 own art.mp3" mp3
  makeClip flac "$ALB/02 marked.flac" -t 0.4 -metadata MEDIA=CD
  makeCover "$ALB/front.png" 64x64
  silAlbumRun "ALBUMFOLDER=$ALB"
  assert_success
  stored="$(storedTrack "$ALB/01 own art.mp3")"
  assert_equal "$(artWidth "$stored")" 32
  assert_equal "$(audioMedia "$stored")" CD-R
  cmp "$stored" "$ALB/01 own art.mp3"
  stored="$(storedTrack "$ALB/02 marked.flac")"
  assert_equal "$(artWidth "$stored")" 64
  assert_equal "$(audioMedia "$stored")" CD
  assert_output --partial "Added: cover art"
  refute_output --partial "and the CD mark"
}

@test "a media tag saying something else is kept, with a warning; a store's marker outranks CD" {
  makeClip mp3 "$ALB/01 vinyl.mp3" -t 0.3 -metadata TMED=Vinyl
  makeClip flac "$ALB/02 bandcamp.flac" -t 0.4 -metadata "comment=https://duck.bandcamp.com"
  silAlbumRun "ALBUMFOLDER=$ALB"
  assert_success
  assert_output --partial "Its media tag says 'Vinyl': it won't be filed as a CD or kept out of git"
  assert_output --partial "No cover in the folder"
  assert_equal "$(audioMedia "$(storedTrack "$ALB/01 vinyl.mp3")")" Vinyl
  assert_file_exists "$SIL_LIBRARY/tags/Source/Bandcamp/02 bandcamp.flac"
  run grep -c '^/' "$SIL_LIBRARY/images/.gitignore"
  assert_output 1
}

@test "MP3 keeps frames ffmpeg would drop (UFID), and FLAC its other blocks (SEEKTABLE)" {
  local stored
  makeClip mp3 "$ALB/01 a.mp3" -t 0.3 -metadata title=Joy \
    -metadata 'id3v2_priv.www.example.com=keep me' -write_id3v1 1
  mid3v2 -e --UFID 'http\://musicbrainz.org:abc-123' "$ALB/01 a.mp3"
  makeClip flac "$ALB/02 b.flac" -t 0.4 -metadata title=Hope
  metaflac --add-seekpoint=2x "$ALB/02 b.flac"
  makeCover "$ALB/folder.jpg"
  silAlbumRun "ALBUMFOLDER=$ALB"
  assert_success
  stored="$(storedTrack "$ALB/01 a.mp3")"
  audioTags "$stored" | grep -qx $'id3v2_priv.www.example.com\tkeep me'
  mid3v2 -l "$stored" | grep -q '^UFID='
  [[ "$(tail -c 128 "$stored" | head -c 3)" == TAG ]]
  assert_equal "$(artCodec "$stored")" mjpeg
  stored="$(storedTrack "$ALB/02 b.flac")"
  audioTags "$stored" | grep -qix $'title\tHope'
  metaflac --list --block-type=SEEKTABLE "$stored" | grep -q 'type: 3'
}

@test "a large PNG cover is shrunk to JPEG by SHRINK, and kept as is with SHRINK=0" {
  convert -size 600x600 plasma: "$ALB/front.png"
  fillAlbum "$ALB" 1 mp3
  silAlbumRun SHRINK=20kb "ALBUMFOLDER=$ALB"
  assert_success
  assert_output --partial "Cover front.png shrunk"
  assert_equal "$(artCodec "$(storedTrack "$ALB/01  track.mp3")")" mjpeg
  rm -rf "$SIL_LIBRARY"
  initLibrary "$SIL_LIBRARY" 2> /dev/null
  silAlbumRun SHRINK=0 "ALBUMFOLDER=$ALB"
  assert_success
  assert_equal "$(artCodec "$(storedTrack "$ALB/01  track.mp3")")" png
}

# bats test_tags=REQ-07
@test "a cover over MAXEDGE is resized, keeping its format" {
  convert -size 600x400 plasma: "$ALB/front.png"
  fillAlbum "$ALB" 1 mp3
  silAlbumRun MAXEDGE=300 "ALBUMFOLDER=$ALB"
  assert_success
  assert_output --partial "Cover front.png shrunk: resized 600x400 -> 300x200"
  local track
  track="$(storedTrack "$ALB/01  track.mp3")"
  assert_equal "$(artCodec "$track")" png
  ffmpeg -v error -nostdin -y -i "file:$track" -map 0:v -c copy -f image2 "art out.png"
  assert_equal "$(identify -format '%wx%h' "art out.png")" 300x200
}

@test "the mark survives a COPY: the copy is commercial in the target too" {
  local id
  fillAlbum "$ALB" 1 opus
  silAlbumRun "ALBUMFOLDER=$ALB"
  assert_success
  id="$(audioId "$ALB/01  track.opus" OPUS)"
  "$PROJECT_ROOT/sil" "LIBRARY=$TEST_SANDBOX/other" 2> /dev/null
  printf 'COPY %s -> %s\n%s\n' "$SIL_LIBRARY" "$TEST_SANDBOX/other" "$id" > "copy it.txt"
  run "$PROJECT_ROOT/sil" "copy it.txt"
  assert_success
  grep -q "/$id.opus" "$TEST_SANDBOX/other/images/.gitignore"
}

@test "a track already stored without the mark is a DUPE, left as it is, with a warning" {
  local stored
  fillAlbum "$ALB" 1 mp3 flac
  silAlbumRun "$ALB/01  track.mp3"
  stored="$(storedTrack "$ALB/01  track.mp3")"
  cp "$stored" before.mp3
  silAlbumRun "ALBUMFOLDER=$ALB"
  assert_success
  assert_output --partial "[DUPE]"
  assert_output --partial "Stored before without the CD mark, and left without it: it stays shared through git"
  cmp "$stored" before.mp3
}

# --- what the folder holds -------------------------------------------

@test "the cover names: front, cover, folder, album, AlbumArt*, the album's name; .jpg, .jpeg, .png" {
  local name
  for name in front.jpg Cover.JPEG FOLDER.png album.jpg "AlbumArt_{0AB1}_Large.jpg" \
    AlbumArtSmall.jpg "Get Nervous.png"; do
    albumCoverName "$name" "get nervous" || fail "$name is a cover's name"
  done
  for name in back.jpg cd.jpg inlay.png tray.jpg scan01.jpg front.gif front.bmp front "Get Nervous.png"; do
    run albumCoverName "$name" "Other Album"
    assert_failure
  done
}

@test "disc folders load after the main folder, in disc order, with their own cover or else the main one" {
  fillAlbum "$ALB" 1 mp3
  fillAlbum "$ALB/Disc 10" 2 mp3
  fillAlbum "$ALB/CD 2 - Bonus" 3 mp3
  fillAlbum "$ALB/disk_3" 4 flac
  makeCover "$ALB/front.jpg" 64x64
  makeCover "$ALB/CD 2 - Bonus/cover.png" 48x48
  mkdir -p "$ALB/disk_3/Scans"
  makeCover "$ALB/disk_3/Scans/back.jpg"
  silAlbumRun "ALBUMFOLDER=$ALB"
  assert_success
  assert_output --partial "Ignored, as folders inside disc folders: disk_3/Scans/"
  ## In disc order: 2, 3, 10
  assert_equal "$(grep -o '[^/]*/0[1-4]  track' <<< "$output" | tr '\n' ',')" \
    "Get  Nervous/01  track,CD 2 - Bonus/03  track,disk_3/04  track,Disc 10/02  track,"
  assert_equal "$(artWidth "$(storedTrack "$ALB/01  track.mp3")")" 64
  assert_equal "$(artWidth "$(storedTrack "$ALB/CD 2 - Bonus/03  track.mp3")")" 48
  assert_equal "$(artWidth "$(storedTrack "$ALB/disk_3/04  track.flac")")" 64
  assert_equal "$(artWidth "$(storedTrack "$ALB/Disc 10/02  track.mp3")")" 64
}

@test "other subfolders and the ripper's files are ignored, named in a note; hidden files silently" {
  fillAlbum "$ALB" 1 mp3
  mkdir -p "$ALB/Scans" "$ALB/Artwork"
  makeCover "$ALB/Scans/back.jpg"
  makeCover "$ALB/Scans/cd.jpg"
  printf 'FILE "x.wav"\n' > "$ALB/rip one.cue"
  printf 'log\n' > "$ALB/rip.log"
  printf 'x' > "$ALB/Thumbs.db"
  printf 'x' > "$ALB/._01  track.mp3"
  printf 'x' > "$ALB/.DS_Store"
  ffmpeg -v error -nostdin -y -f lavfi -i color=c=red:s=32x32:d=0.2 -c:v mpeg4 "$ALB/clip.mp4"
  silAlbumRun "ALBUMFOLDER=$ALB"
  assert_success
  assert_output --regexp "Ignored, as not tracks or a cover: [^"$'\n'"]*rip one\.cue"
  local line
  line="$(grep 'Ignored, as not tracks or a cover' <<< "$output")"
  for name in clip.mp4 rip.log Thumbs.db; do
    [[ "$line" == *"$name"* ]] || fail "$name is not named as ignored"
  done
  line="$(grep 'Ignored, as not disc folders (CD1, Disc 2)' <<< "$output")"
  [[ "$line" == *Artwork/* && "$line" == *Scans/* ]]
  refute_output --partial "DS_Store"
  refute_output --partial "._01"
  assert_equal "$(grep -c '\[ADDED\]' <<< "$output")" 1
}

# --- refused folders --------------------------------------------------

@test "a folder with images other than one cover is NOTALBUM, with guidance, and nothing loaded" {
  fillAlbum "$ALB" 1 mp3
  makeCover "$ALB/front.jpg"
  makeCover "$ALB/back.jpg"
  makeCover "$ALB/cd.jpg"
  silAlbumRun "ALBUMFOLDER=$ALB"
  assert_failure
  assert_output --partial "[NOTALBUM] $ALB: 3 images (back.jpg, cd.jpg, front.jpg)"
  assert_output --partial "keep only the cover, or name it with ALBUMART=front.jpg"
  run find "$SIL_LIBRARY/images" -name '*.mp3'
  assert_output ""
  rm "$ALB/back.jpg" "$ALB/front.jpg"
  silAlbumRun "ALBUMFOLDER=$ALB"
  assert_failure
  assert_output --partial "[NOTALBUM] $ALB: 1 image (cd.jpg)"
  mkdir -p "$ALB/CD2"
  mv "$ALB/cd.jpg" "$ALB/CD2/front.jpg"
  makeCover "$ALB/CD2/back.jpg"
  silAlbumRun "ALBUMFOLDER=$ALB"
  assert_output --partial "[NOTALBUM] $ALB: CD2/ holds 2 images (back.jpg, front.jpg)"
}

@test "a cover's name on a file that isn't a JPEG or PNG is NOTALBUM" {
  fillAlbum "$ALB" 1 mp3
  convert -size 8x8 xc:red "gif:$ALB/front.jpg"
  silAlbumRun "ALBUMFOLDER=$ALB"
  assert_failure
  assert_output --partial "[NOTALBUM] $ALB: front.jpg is not a readable JPEG or PNG"
}

@test "a folder with no audio, or with WAV or M4A tracks, is NOTALBUM" {
  makeCover "$ALB/front.jpg"
  mkdir -p "$ALB/Scans"
  fillAlbum "$ALB/Scans" 1 mp3
  silAlbumRun "ALBUMFOLDER=$ALB"
  assert_failure
  assert_output --partial "[NOTALBUM] $ALB: no audio"
  assert_output --partial "This folder holds no audio, so"
  fillAlbum "$ALB" 2 flac wav aac
  silAlbumRun "ALBUMFOLDER=$ALB"
  assert_failure
  assert_output --partial "[NOTALBUM] $ALB: tracks SIL can't mark as a CD: 03  track.wav (WAV), 04  track.m4a (M4A)"
  assert_output --partial "convert WAV (and ALAC M4A) tracks to FLAC"
  assert_output --partial "tag M4A tracks MEDIA=CD with a tagger such as Picard"
  run find "$SIL_LIBRARY/images" -name '*.flac'
  assert_output ""
}

@test "a NAME for the album is NOTALBUM; with a URI too, NAME is the URI's" {
  fillAlbum "$ALB" 1 mp3
  silAlbumRun NAME=Duck "ALBUMFOLDER=$ALB"
  assert_failure
  assert_output --partial "[NOTALBUM] $ALB: NAME given (Duck)"
  refute_output --partial "NAME ignored"
  makeClip flac "solo.flac"
  silAlbumRun NAME=Duck "ALBUMFOLDER=$ALB" solo.flac
  assert_success
  assert_output --partial "Named: 'Duck'"
  ## Loaded before the URI
  [[ "${output%%solo.flac*}" == *"01  track.mp3"* ]]
}

@test "a missing or unreadable folder is NOFILE or UNREADABLE" {
  silAlbumRun "ALBUMFOLDER=$TEST_SANDBOX/no such"
  assert_failure
  assert_output --partial "[NOFILE] Folder not found: $TEST_SANDBOX/no such"
  touch "a file"
  silAlbumRun "ALBUMFOLDER=a file"
  assert_output --partial "[UNREADABLE] Not a folder: $TEST_SANDBOX/a file"
}

# --- ALBUMART ---------------------------------------------------------

@test "ALBUMART names the cover, relative to the album folder or absolute, over the folder's images" {
  fillAlbum "$ALB" 1 mp3
  mkdir -p "$ALB/Scans"
  makeCover "$ALB/scan01.jpg" 40x40
  makeCover "$ALB/scan02.jpg" 30x30
  makeCover "$ALB/Scans/front.jpg" 72x72
  silAlbumRun ALBUMART=Scans/front.jpg "ALBUMFOLDER=$ALB"
  assert_success
  assert_equal "$(artWidth "$(storedTrack "$ALB/01  track.mp3")")" 72
  fillAlbum "$ALB" 2 flac
  makeCover "elsewhere.png" 56x56
  silAlbumRun "COVERART=$TEST_SANDBOX/elsewhere.png" "CDFOLDER=$ALB"
  assert_success
  assert_equal "$(artWidth "$(storedTrack "$ALB/02  track.flac")")" 56
}

@test "ALBUMART missing or not an image is NOTALBUM; without ALBUMFOLDER it is ignored" {
  fillAlbum "$ALB" 1 mp3
  silAlbumRun ALBUMART=gone.jpg "ALBUMFOLDER=$ALB"
  assert_failure
  assert_output --partial "[NOTALBUM] $ALB: ALBUMART gone.jpg not found"
  printf 'text' > "$ALB/notes.jpg"
  silAlbumRun ALBUMART=notes.jpg "ALBUMFOLDER=$ALB"
  assert_output --partial "[NOTALBUM] $ALB: ALBUMART notes.jpg is not a readable JPEG or PNG"
  silAlbumRun ALBUMART=notes.jpg
  assert_failure
  assert_output --partial "ALBUMART 'notes.jpg' ignored: it is the cover for an ALBUMFOLDER, and none was given"
}

@test "ALBUMFOLDER and ALBUMART can't be set in configuration files" {
  run paramAllowedInConf ALBUMFOLDER library "sil.conf line 1"
  assert_failure
  assert_output --partial "one-time action"
  run paramAllowedInConf ALBUMART global "$HOME/.sil.conf line 1"
  assert_failure
}

# --- manifests --------------------------------------------------------

@test "in a manifest, ALBUMART is for the next ALBUMFOLDER only, and a refused folder goes to the .err" {
  local mf="$TEST_SANDBOX/My  Rips/load  them.txt"
  fillAlbum "$ALB" 1 mp3
  makeCover "$ALB/scan01.jpg"
  makeCover "$ALB/scan02.jpg"
  fillAlbum "$TEST_SANDBOX/My  Rips/Second" 2 flac
  makeCover "$TEST_SANDBOX/My  Rips/Second/scan03.jpg"
  printf 'LIBRARY=%s\nALBUMART=scan01.jpg\nALBUMFOLDER=Get  Nervous\nALBUMFOLDER=Second/\nALBUMART=x.jpg\n' \
    "$SIL_LIBRARY" > "$mf"
  run "$PROJECT_ROOT/sil" HEADLESS "$mf"
  assert_failure
  assert_output --partial "[3] ALBUMFOLDER Get  Nervous"
  assert_output --regexp "\[3\] /.*/Get  Nervous/01  track\.mp3"
  assert_output --partial "[NOTALBUM] Second/: 1 image (scan03.jpg)"
  assert_output --partial "ALBUMART 'x.jpg' ($mf line 5) ignored: no ALBUMFOLDER follows it"
  run cat "$mf.err"
  assert_output --partial "# Second/: 1 image (scan03.jpg)"
  assert_output --partial "#   To load it: keep only the cover"
  assert_line "ALBUMFOLDER=Second/"
  refute_line "ALBUMFOLDER=Get  Nervous"
  run cat "$mf.md"
  assert_output --partial "| NOTALBUM | Second/ |"
  assert_output --regexp "\| ADDED \| [0-9a-f]{12} \| /.*/Get  Nervous/01  track\.mp3 \|"
}

@test "a NAME too long isn't given to an album's track; a track's own title is listed" {
  local mf="$TEST_SANDBOX/My  Rips/load.txt"
  local long id
  long="$(printf 'x%.0s' {1..200}) Song"
  mkdir -p "$ALB"
  makeClip mp3 "$ALB/01  track.mp3" -t 0.5 -metadata title="$long"
  makeClip mp3 "$ALB/02  track.mp3" -t 0.7 -metadata title="Fine"
  printf 'LIBRARY=%s\nNAME=Given %s\nALBUMFOLDER=Get  Nervous\n' "$SIL_LIBRARY" "$long" > "$mf"
  run "$PROJECT_ROOT/sil" HEADLESS "$mf"
  assert_failure
  id="$(storedTrack "$ALB/01  track.mp3")"
  id="${id##*/}"
  id="${id%%.*}"
  run grep -A1 '^NAME=' "$mf.err"
  assert_output "NAME=$long"$'\n'"$id"
  # An audio ID finds its file as a hash does
  sed 's/^NAME=.*/NAME=A  song/' "$mf.err" > "$TEST_SANDBOX/My  Rips/short.txt"
  run "$PROJECT_ROOT/sil" HEADLESS "$TEST_SANDBOX/My  Rips/short.txt"
  assert_success
  assert_output --partial "To be named: 'A song'"
  # A failed track has no line of its own for its title, so is listed too
  printf 'LIBRARY=%s\nTAG=Rock/@Nope\nALBUMFOLDER=Get  Nervous\n' "$SIL_LIBRARY" > "$mf"
  "$PROJECT_ROOT/sil" "LIBRARY=$SIL_LIBRARY" REMOVE "$id" 2> /dev/null
  run "$PROJECT_ROOT/sil" HEADLESS "$mf"
  assert_failure
  assert_output --partial "[BADTAGFIELD]"
  run grep -A1 '^NAME=' "$mf.err"
  assert_output "NAME=$long"$'\n'"$id"
}

@test "a failed track writes its ALBUMFOLDER line once to the .err; the retry gives DUPE for the rest" {
  local mf="$TEST_SANDBOX/My  Rips/rips.txt"
  local range
  fillAlbum "$ALB" 1 mp3 flac
  ## FLAC cut off after its metadata: audio by content, with no audio ID
  makeClip flac whole.flac -t 0.9
  range="$(flacAudioRange whole.flac)"
  head -c "${range% *}" whole.flac > "$ALB/03  broken.flac"
  cp "$ALB/03  broken.flac" "$ALB/04  broken.flac"
  makeCover "$ALB/front.jpg"
  printf 'LIBRARY=%s\nTAG=Rock\nALBUMART=front.jpg\nALBUMFOLDER=Get  Nervous/\n' "$SIL_LIBRARY" > "$mf"
  run "$PROJECT_ROOT/sil" HEADLESS "$mf"
  assert_failure
  assert_equal "$(grep -c '\[ADDED\]' <<< "$output")" 2
  assert_equal "$(grep -c '^ALBUMFOLDER=Get  Nervous/$' "$mf.err")" 1
  run cat "$mf.err"
  assert_output --partial "# 2 of the album's 4 tracks failed:"
  assert_output --partial "#   03  broken.flac: BADIMAGE"
  assert_output --partial "#   04  broken.flac: BADIMAGE"
  assert_line "TAG=Rock"
  assert_line "ALBUMART=front.jpg"
  mv "$mf.err" "$TEST_SANDBOX/My  Rips/retry.txt"
  run "$PROJECT_ROOT/sil" HEADLESS "$TEST_SANDBOX/My  Rips/retry.txt"
  assert_equal "$(grep -c '\[DUPE\]' <<< "$output")" 2
  assert_equal "$(grep -c '\[BADIMAGE\]' <<< "$output")" 2
  refute_output --partial "NOTALBUM"
}
