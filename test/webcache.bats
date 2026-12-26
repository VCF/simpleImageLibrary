#!/usr/bin/env bats
## Tests for src/webcache.sh: the page's audio data and its cache (WEB-34)

# Each bats test runs in its own subshell, which is intended, and SIL_*
# parameters are read by the sourced code
# shellcheck disable=SC2030,SC2031,SC2034

load test_helper

setup() {
  setup_sandbox
  myDir="$PROJECT_ROOT"
  source "$PROJECT_ROOT/src/utils.sh"
  srcLib "params"
  srcLib "web"
  srcLib "library"
  srcLib "webcache"
  resetParams
  SIL_LIBRARY="$TEST_SANDBOX/a  lib"
  initLibrary "$SIL_LIBRARY" 2> /dev/null
  mkdir -p "some  clips"
  cd "some  clips" || return 1
  ## Three tracks, two sharing a cover, one without. Different encodings,
  ## as tags don't change an ID
  makeClip mp3 "plain one.mp3" -metadata title='One "quoted" \ song' -metadata artist="The  Band" \
    -metadata album_artist="Various Artists" -metadata album="An Album: Vol/1" -metadata disc=1/2 \
    -metadata track=03/12 -metadata genre=Rock -metadata date=2014-01-01 -metadata TORY=1976 \
    -metadata composer="A  Writer" -metadata comment="https://band.bandcamp.com/track/one"
  addCoverArt "plain one.mp3" "song one.mp3" mp3
  makeClip flac "plain two.flac" -metadata title="Two" -metadata artist="The  Band" \
    -metadata album="An Album: Vol/1" -metadata disc=2 -metadata DISCTOTAL=3 -metadata track=1 \
    -metadata date=1999
  addCoverArt "plain two.flac" "song two.flac" flac
  makeClip vorbis "song three.ogg" -metadata title="Three" -metadata genre=Rock
  storeImage "song one.mp3" one
  storeImage "song two.flac" two
  storeImage "song three.ogg" three
  ## The tests that rewrite one shard need each in its own
  [[ "${one:0:2}" != "${two:0:2}" && "${one:0:2}" != "${three:0:2}" \
    && "${two:0:2}" != "${three:0:2}" ]]
  CACHE="$SIL_LIBRARY/web/cache"
}

teardown() {
  cd / && teardown_sandbox
}

## A stored file's path
function stored {
  printf '%s\n' "$SIL_LIBRARY/images/${1:0:2}/$1".*
}

## Each shard's inode and modification time, to tell which were rewritten
function shardStamps {
  find "$CACHE/audio" -type f -printf '%f %i %T@\n' | sort
}

## Set an art parameter in the library's sil.conf, which the cache's art
## follows (webArtConf), as a setting there would be
function confSet {
  printf '%s\n' "$1" >> "$SIL_LIBRARY/sil.conf"
}

## The shard lines that differ between two shardStamps
function changedShards {
  diff <(printf '%s\n' "$1") <(printf '%s\n' "$2") | sed -n 's/^> \([0-9a-f]*\)\.tsv .*/\1/p'
}

## The data file's row for an audio file, without the comma or the end of
## the data that follows it
function audioRow {
  grep "^\[\"$1\"" "$SIL_LIBRARY/web/audioData.js" | sed 's/\]};$//; s/,$//'
}

## Add a picture as an MP3's cover
## Arguments:
##   $1 - MP3 in; $2 - picture; $3 - MP3 out
function mp3WithCover {
  ffmpeg -v error -nostdin -y -i "file:$1" -i "file:$2" -map 0:a -map 1 -c copy \
    -disposition:v attached_pic -f mp3 "file:$3"
}

# --- data and cache -----------------------------------------------------
# bats file_tags=WEB-34

@test "buildWeb puts audio in the page data, and its metadata in audioData.js" {
  run buildWeb
  assert_success
  assert_output --partial "0 images and 3 audio files,"
  assert_output --partial "Audio metadata: read 3 of 3 files, the rest from web/cache/"
  run grep -c -E "^\[\"($one|$two|$three)\",\"(mp3|flac|ogg)\"" "$SIL_LIBRARY/web/imageData.js"
  assert_output 3
  ## Values as the file spells them; numbers and years read as TAG-05 reads
  ## them. Composer, the two years and Source (WEB-33) follow the art
  run audioRow "$one"
  assert_output "[\"$one\",\"One \\\"quoted\\\" \\\\ song\",0,1,0,1,2,3,0,1976,1,0,2,2014,1976,0]"
  run audioRow "$two"
  assert_output "[\"$two\",\"Two\",0,null,0,2,3,1,null,1999,0,0,null,1999,null,null]"
  run audioRow "$three"
  assert_output "[\"$three\",\"Three\",null,null,null,null,null,null,0,null,0,null,null,null,null,null]"
  run grep -x '"artists":\["The Band","Various Artists","A Writer"\],' "$SIL_LIBRARY/web/audioData.js"
  assert_success
  run grep -x '"sources":\["Bandcamp"\],' "$SIL_LIBRARY/web/audioData.js"
  assert_success
  run grep -x '"albums":\["An Album: Vol/1"\],' "$SIL_LIBRARY/web/audioData.js"
  assert_success
  ## One cover, shared, named by its SHA-1
  run find "$CACHE/art" -type f -printf '%f\n'
  assert_output "$(ffmpeg -v error -nostdin -i "file:$(stored "$one")" -map 0:v -c copy -f image2 - \
    | sha1sum | cut -c 1-40).png"
  run grep -c -v '^#' "$CACHE/audio/${one:0:2}.tsv"
  assert_output 1
}

@test "audioData.js is valid JavaScript, with quotes and backslashes in values" {
  command -v node > /dev/null || skip "node is not installed"
  buildWeb 2> /dev/null
  run node -e 'global.window = {}; require(process.argv[1]);
    const a = window.SIL_AUDIO; const r = a.audio.find((x) => x[0] === process.argv[2]);
    console.log(r[1] + "|" + a.artists[r[2]] + "|" + a.art[r[11]].length)' \
    "$SIL_LIBRARY/web/audioData.js" "$one"
  assert_success
  assert_output 'One "quoted" \ song|The Band|44'
}

# bats test_tags=WEB-33
@test "audioData.js lists the supported tag fields, SIL's own last" {
  local fields
  buildWeb 2> /dev/null
  fields="$(grep '^"fields":' "$SIL_LIBRARY/web/audioData.js")"
  assert_regex "$fields" '^"fields":\[\["Artist",\["Audio"\],\["artist","TPE1","©ART"\]\],'
  assert_regex "$fields" '\["Album Artist",\["Audio"\],\["album_artist","albumartist","album artist","TPE2","aART"\]\]'
  assert_regex "$fields" ',\["Source",\["Audio"\],\[\]\],\["Base Name",\["Image","Video","Audio"\],\[\]\],\["Folder Name",\["Image","Video","Audio"\],\[\]\],\["Domain Name",\["Image","Video","Audio"\],\[\]\]\],$'
}

@test "a library without audio gets an empty audioData.js and no audio counts" {
  rm -f -- "$(stored "$one")" "$(stored "$two")" "$(stored "$three")"
  run buildWeb
  assert_success
  assert_output --partial "0 images,"
  refute_output --partial "audio"
  run grep -c '"audio":\[\]};' "$SIL_LIBRARY/web/audioData.js"
  assert_output 1
  run grep -c '^"fields":\[\["Artist",' "$SIL_LIBRARY/web/audioData.js"
  assert_output 1
}

@test "a second build reads no file and rewrites no cache file" {
  local before
  buildWeb 2> /dev/null
  before="$(shardStamps)"
  cp -- "$SIL_LIBRARY/web/audioData.js" first.js
  run buildWeb
  assert_output --partial "read 0 of 3 files"
  assert_equal "$(shardStamps)" "$before"
  assert_files_equal first.js "$SIL_LIBRARY/web/audioData.js"
}

@test "art added in place is read, rewriting only that file's cache file" {
  local before
  buildWeb 2> /dev/null
  before="$(shardStamps)"
  addCoverArt "song three.ogg" "with art.ogg" ogg
  cat "with art.ogg" > "$(stored "$three")"
  run buildWeb
  assert_output --partial "read 1 of 3 files"
  run changedShards "$before" "$(shardStamps)"
  assert_output "${three:0:2}"
  run audioRow "$three"
  assert_output --regexp ',0(,null){4}\]$'
}

@test "metadata rewritten in place at the same size is read again" {
  local before
  buildWeb 2> /dev/null
  before="$(shardStamps)"
  ffmpeg -v error -nostdin -y -i "file:$(stored "$two")" -map 0 -c copy -metadata title=Owt \
    -f flac retitled.flac
  assert_equal "$(stat -c %s retitled.flac)" "$(stat -c %s "$(stored "$two")")"
  cat retitled.flac > "$(stored "$two")"
  run buildWeb
  assert_output --partial "read 1 of 3 files"
  run changedShards "$before" "$(shardStamps)"
  assert_output "${two:0:2}"
  run audioRow "$two"
  assert_output --partial '"Owt"'
}

@test "a change with its modification time set back (touch -r) is still read" {
  local before
  buildWeb 2> /dev/null
  touch -r "$(stored "$two")" was
  before="$(shardStamps)"
  ffmpeg -v error -nostdin -y -i "file:$(stored "$two")" -map 0 -c copy -metadata title=Owt \
    -f flac retitled.flac
  cat retitled.flac > "$(stored "$two")"
  touch -r was "$(stored "$two")"
  run buildWeb
  assert_output --partial "read 1 of 3 files"
  run changedShards "$before" "$(shardStamps)"
  assert_output "${two:0:2}"
}

@test "a file removed loses its row and cache file; art goes with its last file" {
  buildWeb 2> /dev/null
  rm -f -- "$(stored "$one")"
  run buildWeb
  assert_output --partial "read 0 of 2 files"
  assert_file_not_exists "$CACHE/audio/${one:0:2}.tsv"
  run audioRow "$one"
  assert_output ""
  run find "$CACHE/art" -type f
  assert_line --index 0 --regexp '\.png$'
  rm -f -- "$(stored "$two")"
  buildWeb 2> /dev/null
  run find "$CACHE/art" -type f
  assert_output ""
}

@test "a changed field list empties the cache, with a note, and reads every file" {
  local before
  buildWeb 2> /dev/null
  before="$(shardStamps)"
  cp -- "$_silFieldListFile" fields.tsv
  printf 'Audio\tMood\tmood\n' >> fields.tsv
  _silFieldListFile="$PWD/fields.tsv"
  run buildWeb
  assert_output --partial "[i] Emptied the page's audio cache, web/cache/"
  assert_output --partial "read 3 of 3 files"
  run changedShards "$before" "$(shardStamps)"
  assert_equal "${#lines[@]}" 3
}

@test "a changed SHRINK setting empties the cache, and remakes the art" {
  buildWeb 2> /dev/null
  confSet SHRINK=200kb
  run buildWeb
  assert_output --partial "[i] Emptied the page's audio cache"
  assert_output --partial "read 3 of 3 files"
  run buildWeb
  refute_output --partial "Emptied"
}

@test "this run's SHRINK (the command line, a manifest) leaves the cache alone" {
  confSet SHRINK=200kb
  buildWeb 2> /dev/null
  SIL_SHRINK=$(( 40 * 1024 ))
  SIL_FLATTEN=1
  run buildWeb
  refute_output --partial "Emptied"
  assert_output --partial "read 0 of 3 files"
  ## Nor is the run's setting changed
  assert_equal "$SIL_SHRINK" $(( 40 * 1024 ))
}

@test "a damaged cache row is read again, and an unreadable version empties the cache" {
  buildWeb 2> /dev/null
  sed -i 's/\t[^\t]*$//' "$CACHE/audio/${two:0:2}.tsv"
  run buildWeb
  assert_output --partial "read 1 of 3 files"
  printf 'nonsense\n' > "$CACHE/version"
  run buildWeb
  assert_output --partial "Emptied"
  assert_output --partial "read 3 of 3 files"
}

@test "a build with no cache gives the same audioData.js" {
  buildWeb 2> /dev/null
  cp -- "$SIL_LIBRARY/web/audioData.js" first.js
  rm -rf -- "$CACHE"
  run buildWeb
  refute_output --partial "Emptied"
  assert_output --partial "read 3 of 3 files"
  assert_files_equal first.js "$SIL_LIBRARY/web/audioData.js"
}

@test "reading many files is announced, with an estimate" {
  _silWebCacheAnnounce=3
  run buildWeb
  assert_output --partial "[i] Reading the metadata of 3 audio files (about 0 seconds)"
  run buildWeb
  refute_output --partial "Reading the metadata"
}

@test "large art is capped at 800 pixels; small art is copied byte for byte" {
  local art
  convert -size 1600x1200 -seed 1 plasma:fractal -quality 90 big.jpg
  mp3WithCover "plain one.mp3" big.jpg "big art.mp3"
  rm -f -- "$(stored "$one")"
  storeImage "big art.mp3" one
  buildWeb 2> /dev/null
  for art in "$CACHE"/art/*; do
    case "$(identify -format '%wx%h' "$art")" in
      800x600)
        assert_equal "${art##*.}" jpg
        assert_equal "${art##*/}" "$(sha1sum < big.jpg | cut -c 1-40).jpg"
        ;;
      32x32) assert_equal "${art##*/}" "$(sha1sum < "$art" | cut -c 1-40).png" ;;
      *) fail "art of an unexpected size: $art" ;;
    esac
  done
}

@test "SHRINK shrinks the page's art; SHRINK=0 keeps its bytes" {
  convert -size 700x700 -seed 2 plasma:fractal big.png
  mp3WithCover "plain one.mp3" big.png "big art.mp3"
  rm -f -- "$(stored "$one")"
  storeImage "big art.mp3" one
  confSet SHRINK=40kb
  buildWeb 2> /dev/null
  run find "$CACHE/art" -name "$(sha1sum < big.png | cut -c 1-40).*" -printf '%f %s\n'
  assert_output --regexp '\.jpg [0-9]+$'
  (( ${output##* } < 60 * 1024 ))
  confSet SHRINK=0
  buildWeb 2> /dev/null
  run cmp "$CACHE/art/$(sha1sum < big.png | cut -c 1-40).png" big.png
  assert_success
}

# bats test_tags=REQ-07
@test "MAXEDGE resizes the page's art, from the configuration files only" {
  convert -size 700x350 -seed 2 plasma:fractal big.png
  mp3WithCover "plain one.mp3" big.png "big art.mp3"
  rm -f -- "$(stored "$one")"
  storeImage "big art.mp3" one
  buildWeb 2> /dev/null
  SIL_MAXEDGE=100
  run buildWeb
  refute_output --partial "Emptied"
  confSet MAXEDGE=200
  run buildWeb
  assert_output --partial "[i] Emptied the page's audio cache"
  assert_equal "$(identify -format '%wx%h' "$CACHE/art/$(sha1sum < big.png | cut -c 1-40).png")" 200x100
  assert_equal "$SIL_MAXEDGE" 100
}

@test "with MAXEDGE off, the cache rules are those from before it existed" {
  local old
  old="$({
    cat -- "$_silFieldListFile"
    printf 'art %s SHRINK=0 SHRINKTRIGGER=2 SHRINKMINSAVE=25 SHRINKMINQUAL=40 SHRINKMINPSNR=30 FLATTEN=0\n' \
      "$_silWebArtPixels"
  } | sha1sum | cut -c 1-40)"
  assert_equal "$(webCacheRules)" "$old"
}

@test "transparent art is kept as it is without FLATTEN, with a note" {
  convert -size 300x300 -seed 2 plasma:fractal -alpha set -channel A -evaluate set 50% big.png
  mp3WithCover "plain one.mp3" big.png "big art.mp3"
  rm -f -- "$(stored "$one")"
  storeImage "big art.mp3" one
  confSet SHRINK=10kb
  run buildWeb
  assert_success
  assert_output --partial "[i] Cover art of $one.mp3 kept as it is: transparent"
  assert_file_exists "$CACHE/art/$(sha1sum < big.png | cut -c 1-40).png"
}

# --- git ------------------------------------------------------------------
# bats file_tags=WEB-34,REQ-10

@test "the cache is kept out of git, with GITWEB and without" {
  buildWeb 2> /dev/null
  run grep -cx '/web/cache/' "$SIL_LIBRARY/.gitignore"
  assert_output 1
  SIL_GITWEB=1
  buildWeb 2> /dev/null
  run grep -cx '/web/cache/' "$SIL_LIBRARY/.gitignore"
  assert_output 1
  run grep -cx '/web/' "$SIL_LIBRARY/.gitignore"
  assert_output 0
}

@test "a library made before the cache gains its .gitignore line" {
  sed -i '\:^/web/cache/$:d' "$SIL_LIBRARY/.gitignore"
  buildWeb 2> /dev/null
  run grep -cx '/web/cache/' "$SIL_LIBRARY/.gitignore"
  assert_output 1
}

# --- stamp ----------------------------------------------------------------
# bats file_tags=WEB-34,WEB-01

@test "audio stored or removed after a build marks the page data out of date" {
  local marker past
  buildWeb 2> /dev/null
  marker="$TEST_SANDBOX/start marker"
  past="@$(( $(date +%s) - 5 ))"
  touch -d "$past" "$marker" "$SIL_LIBRARY/web/imageData.js"
  find "$SIL_LIBRARY/tags" "$SIL_LIBRARY/images" -type d -exec touch -d "$past" {} +
  run libraryChangedSince "$SIL_LIBRARY" "$marker"
  assert_failure
  makeClip opus "four.opus"
  storeImage "four.opus" four
  run libraryChangedSince "$SIL_LIBRARY" "$marker"
  assert_success
}
