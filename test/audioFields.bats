#!/usr/bin/env bats
## Tests for audio fields (TAG-05), read through src/fields.sh, the audio
## defaults of automatic tags and names (TAG-07, REQ-17), and audio names
## (AUD-03, REQ-16)

# Each bats test runs in its own subshell, which is intended, and SIL_*
# parameters are read by the sourced code
# shellcheck disable=SC2030,SC2031,SC2034

load test_helper

setup() {
  setup_sandbox
  myDir="$PROJECT_ROOT"
  source "$PROJECT_ROOT/src/utils.sh"
  srcLib "library"
  srcLib "ingest"
  resetParams
  SIL_LIBRARY="$TEST_SANDBOX/my lib"
  initLibrary "$SIL_LIBRARY" 2> /dev/null
  mkdir -p "in put"
}

teardown() {
  teardown_sandbox
}

## Store an audio file and make it the one fields are read from, with
## itself as the source
## Arguments: $1 - the file
readClipFields() {
  local id
  _silFieldSource="$1"
  storeImage "$1" id
  fieldsFor "$id"
}

## Fill a tag's fields, level by level, from the file fields are read
## from, and print it with its levels joined by '/'
fillAudio() {
  local level out joined=""
  local -a levels
  IFS='/' read -r -a levels <<< "$1"
  for level in "${levels[@]}"; do
    fieldFillText "$level" tag out
    joined+="${joined:+/}$out"
  done
  printf '%s\n' "$joined"
}

## Run sil in the sandbox's library, without a terminal to ask at
silAudioRun() {
  run "$PROJECT_ROOT/sil" "LIBRARY=$SIL_LIBRARY" HEADLESS "$@"
}

# --- reading the fields -----------------------------------------------
# bats file_tags=TAG-05

@test "fileKind tells audio from video and images by suffix" {
  local s
  for s in mp3 ogg opus flac m4a weba wav; do
    assert_equal "$(fileKind "x/abc.$s")" Audio
  done
  assert_equal "$(fileKind x/abc.mp4)" Video
  assert_equal "$(fileKind x/abc.webm)" Video
  assert_equal "$(fileKind x/abc.png)" Image
}

@test "audioNumber, audioTrack and audioYear read the start of a value" {
  local v
  audioNumber "03/12" v && assert_equal "$v" 3
  audioNumber "0" v && assert_equal "$v" 0
  audioTrack "3/12" v && assert_equal "$v" 03
  audioTrack "104" v && assert_equal "$v" 104
  run audioNumber "A1" v
  assert_failure
  audioYear "1989-10-10" v && assert_equal "$v" 1989
  audioYear "2014-01-01T08:00:00Z" v && assert_equal "$v" 2014
  audioYear "20140101" v && assert_equal "$v" 2014
  run audioYear "89" v
  assert_failure
  run audioYear "c. 1990" v
  assert_failure
}

@test "every field is read from each audio format" {
  local kind t=0.20 want
  local -a tags=(-metadata title=Joy -metadata artist="Big Band" -metadata album_artist=Various
    -metadata album=Hits -metadata track=3/12 -metadata disc=2/3 -metadata date=1989-10-10
    -metadata genre=Rock -metadata composer=Writer)
  for kind in mp3 vorbis oggflac opus flac aac mp4 weba; do
    ## A different length each, so no two share an ID
    t="$(awk -v t="$t" 'BEGIN { print t + 0.02 }')"
    makeClip "$kind" "clip $kind" -t "$t" "${tags[@]}"
    readClipFields "clip $kind"
    want="Big Band/Various/Hits/2-03 Joy/Rock/Writer/1989"
    assert_equal "$kind $(fillAudio "@Artist/@AlbumArtist/@Album/@Disc-@Track @Title/@Genre/@Composer/@PublishedYear")" \
      "$kind $want"
  done
  makeClip wav "clip wav" -metadata title=Joy -metadata artist="Big Band" -metadata date=1989
  readClipFields "clip wav"
  assert_equal "$(fillAudio "@Artist/@Title/@PublishedYear")" "Big Band/Joy/1989"
}

@test "raw tag names are found, and the original year is preferred by fallback" {
  makeClip vorbis "raw.ogg" -metadata TRACKNUMBER=4 -metadata TRACKTOTAL=9 \
    -metadata DATE=2014 -metadata ORIGINALDATE=1976-08-25
  readClipFields "raw.ogg"
  assert_equal "$(fillAudio "@Track @OriginalYear|@PublishedYear @PublishedYear")" "04 1976 2014"
  makeClip mp3 "v24.mp3" -t 0.3 -metadata TDOR=1971
  readClipFields "v24.mp3"
  assert_equal "$(fillAudio "@OriginalYear")" 1971
  makeClip mp3 "v23.mp3" -t 0.4 -id3v2_version 3 -metadata TORY=1972
  readClipFields "v23.mp3"
  assert_equal "$(fillAudio "@OriginalYear")" 1972
  makeClip mp3 "picard.mp3" -t 0.35 -metadata originalyear=1973
  readClipFields "picard.mp3"
  assert_equal "$(fillAudio "@OriginalYear|@PublishedYear")" 1973
}

@test "an ID3v1 genre number is read by name; values are cleaned as tags" {
  makeClip mp3 "genre.mp3" -metadata "genre=(17)" -metadata "artist=AC/DC" \
    -metadata "genre=Rock; Pop"
  readClipFields "genre.mp3"
  run fillAudio "@Artist/@Genre"
  assert_line "ACDC/Rock Pop"
  assert_line --partial "[i] Artist 'AC/DC' changed to 'ACDC'"
  makeClip mp3 "number.mp3" -t 0.3 -metadata "genre=(17)"
  readClipFields "number.mp3"
  assert_equal "$(fillAudio "@Genre")" Rock
}

@test "missing or unreadable fields give Unknown <Field>, with a note" {
  makeClip mp3 "bare.mp3" -metadata track=A1 -metadata date=circa
  readClipFields "bare.mp3"
  run fillAudio "@Artist/@Track/@PublishedYear/@Disc"
  assert_line "Unknown Artist/Unknown Track/Unknown Published Year/Unknown Disc"
  assert_line --partial "[i] Track 'A1' isn't a number"
  assert_line --partial "[i] Published Year 'circa' isn't a year"
  assert_line --partial "[i] No Artist for this file"
  assert_equal "$(fillAudio "@Title|@BaseName")" "bare"
}

@test "a TDAT is never a year: ID3v2.3 and v2.4 with no date have none" {
  local v
  for v in 3 4; do
    makeClip mp3 "tdat $v.mp3" -t "0.$v" -id3v2_version "$v" -metadata TDAT=1002
    readClipFields "tdat $v.mp3"
    assert_equal "$(fillAudio "@PublishedYear|None")" None
  done
}

@test "the file's tags are preferred to the stream's" {
  makeClip vorbis "both.ogg" -metadata title=Ignored
  local id
  storeImage "both.ogg" id
  # shellcheck disable=SC2317 # Called by audioTags
  ffprobe() {
    printf 'stream|index=0|codec_name=vorbis|codec_type=audio|tag:title=From Stream|tag:album=Stream Album\n'
    printf 'format|tag:title=From File|tag:artist=A\\|B\n'
  }
  run audioTags "both.ogg"
  assert_output "$(printf 'title\tFrom File\nartist\tA|B\ntitle\tFrom Stream\nalbum\tStream Album')"
  fieldsFor "$id"
  assert_equal "$(fillAudio "@Title/@Album")" "From File/Stream Album"
}

@test "guidance lists audio fields, never ignored names, art tags or PRIV values" {
  makeClip mp3 "plain.mp3" -id3v2_version 3 -metadata title=Joy -metadata TDAT=1002 \
    -metadata "comment=line one
line two" -metadata "id3v2_priv.www.example.com=secret-order-42"
  addCoverArt "plain.mp3" "with art.mp3" mp3
  silAudioRun "TAG=Music/@Producer" "with art.mp3"
  assert_output --partial "[BADTAGFIELD] Tag 'Music/@Producer' not applied"
  assert_output --partial "* Title: Joy"
  assert_output --partial "* Base Name: with art"
  assert_output --partial "Supported fields not in this file: Album, Album Artist, Artist,"
  assert_output --partial "* Unsupported fields in this file: comment"
  refute_output --partial "TDAT"
  refute_output --partial "id3v2_priv"
  refute_output --partial "secret-order-42"
  refute_output --partial "encoder"
  refute_output --partial "Cover (front)"
  silAudioRun "TAG=Music/@TPE1" "with art.mp3"
  assert_output --partial "Did you mean @Artist?"
}

@test "@Source names each store from its marker; no marker gives Unknown Source" {
  local f
  makeClip mp3 "uits.mp3" -t 0.2 -metadata 'id3v2_priv.www.amazon.com=\x00secret-order-42'
  makeClip mp3 "song id.mp3" -t 0.3 -metadata "comment=Amazon.com Song ID: 987654"
  makeClip vorbis "band.ogg" -metadata "COMMENT=Visit https://duck.Bandcamp.com"
  makeClip flac "band.flac" -metadata "comment=https://duck.bandcamp.com"
  makeClip mp3 "fma.mp3" -t 0.4 -metadata "comment=URL: https://freemusicarchive.org/music/Duck
Curator: Someone"
  for f in uits.mp3:Amazon "song id.mp3:Amazon" band.ogg:Bandcamp band.flac:Bandcamp \
    "fma.mp3:Free Music Archive"; do
    readClipFields "${f%%:*}"
    run fillAudio "Source/@Source"
    assert_output "Source/${f#*:}"
    refute_output --partial "secret-order-42"
    refute_output --partial "987654"
  done
  makeClip mp3 "plain.mp3" -t 0.6 -metadata "comment=Recorded at home"
  readClipFields "plain.mp3"
  run fillAudio "@Source"
  assert_line "Unknown Source"
  assert_line --partial "[i] No Source for this file"
}

# bats test_tags=AUD-04
@test "@Source is CD for a CD's media tag, unless a store's marker is there too, before or after" {
  makeClip mp3 "rip.mp3" -t 0.2 -metadata TMED=CD
  readClipFields "rip.mp3"
  run fillAudio "Source/@Source"
  assert_output "Source/CD"
  makeClip flac "rip.flac" -t 0.3 -metadata MEDIA=CD-R
  readClipFields "rip.flac"
  run fillAudio "@Source"
  assert_output "CD"
  makeClip vorbis "band first.ogg" -metadata "COMMENT=https://duck.bandcamp.com" -metadata MEDIA=CD
  readClipFields "band first.ogg"
  run fillAudio "@Source"
  assert_output "Bandcamp"
  makeClip flac "cd first.flac" -t 0.4 -metadata MEDIA=CD -metadata "comment=https://duck.bandcamp.com"
  readClipFields "cd first.flac"
  run fillAudio "@Source"
  assert_output "Bandcamp"
  makeClip mp3 "vinyl.mp3" -t 0.6 -metadata TMED=Vinyl
  readClipFields "vinyl.mp3"
  run fillAudio "@Source"
  assert_line "Unknown Source"
}

@test "guidance gives the Source, never a marker's value" {
  makeClip mp3 "song id.mp3" -metadata "comment=Amazon.com Song ID: 987654"
  silAudioRun "TAG=Music/@Producer" "song id.mp3"
  assert_output --partial "* Source: Amazon"
  refute_output --partial "987654"
  makeClip flac "plain.flac" -metadata title=Joy
  silAudioRun "TAG=Music/@Producer" "plain.flac"
  assert_output --regexp "Supported fields not in this file: [^"$'\n'"]*Source"
}

@test "art in any format keeps the ID, stays in the stored file, and is never a field" {
  local kind muxer id stored art
  for kind in mp3:mp3 flac:flac aac:ipod vorbis:ogg opus:ogg; do
    muxer="${kind#*:}"
    kind="${kind%%:*}"
    makeClip "$kind" "plain $kind" -metadata title=Joy -metadata artist=Duck
    addCoverArt "plain $kind" "art $kind" "$muxer"
    silAudioRun "TAG=Music/@Producer" "art $kind"
    assert_output --partial "[ADDED]"
    assert_output --partial "* Title: Joy"
    assert_output --partial "* Artist: Duck"
    ## The picture block's start in base64: type 3, then "image/png"
    for art in Cover METADATA_BLOCK_PICTURE image/png AAAAAwAAAAlpbWFnZS9wbmc attached; do
      refute_output --partial "$art"
    done
    id="$(audioId "plain $kind" "$(audioFormat "plain $kind")")"
    stored="$SIL_LIBRARY/images/${id:0:2}/$id.$(formatSuffix "$(audioFormat "plain $kind")")"
    assert_file_exists "$stored"
    hasCoverArt "$stored" || fail "$kind art not kept in the stored file"
    _silFieldSource="art $kind"
    fieldsFor "$id"
    assert_equal "$kind $(fillAudio "@Title/@Artist")" "$kind Joy/Duck"
    run audioTags "$stored"
    refute_output --partial "METADATA_BLOCK_PICTURE"
    refute_output --partial "Cover"
  done
}

# --- defaults for audio -----------------------------------------------
# bats file_tags=TAG-07,REQ-17

@test "by default audio is tagged by artist, album and year, and named by its title" {
  makeClip mp3 "in put/track 3.mp3" -metadata "title=Shadows of the Night" \
    -metadata "artist=Pat Benatar" -metadata "album=Get Nervous" -metadata date=1982
  silAudioRun "in put/track 3.mp3"
  assert_success
  assert_output --partial "Tagged: Audio/Pat Benatar/Get Nervous, Audio/Year/1982, Source/Unknown Source"
  assert_output --partial "Named: 'Shadows of the Night' (AUDIOAUTOTITLE)"
  assert_link_exists "$SIL_LIBRARY/tags/Audio/Pat Benatar/Get Nervous/Shadows of the Night.mp3"
  assert_link_exists "$SIL_LIBRARY/tags/Audio/Year/1982/Shadows of the Night.mp3"
  assert_not_exists "$SIL_LIBRARY/tags/Untagged"
}

@test "by default audio is also tagged by its source" {
  makeClip mp3 "in put/bought.mp3" -metadata title=Joy -metadata "comment=Amazon.com Song ID: 987654"
  silAudioRun "in put/bought.mp3"
  assert_success
  assert_output --partial "Source/Amazon"
  refute_output --partial "987654"
  assert_link_exists "$SIL_LIBRARY/tags/Source/Amazon/Joy.mp3"
  makeClip vorbis "in put/home.ogg" -metadata title=Home
  silAudioRun "in put/home.ogg"
  assert_success
  assert_link_exists "$SIL_LIBRARY/tags/Source/Unknown Source/Home.ogg"
}

@test "the original year wins; untitled audio is named by its file name" {
  makeClip vorbis "in put/Big_Song.ogg" -metadata DATE=2014 -metadata ORIGINALDATE=1976
  silAudioRun CLEANUNDERSCORE "in put/Big_Song.ogg"
  assert_success
  assert_link_exists "$SIL_LIBRARY/tags/Audio/Year/1976/Big Song.ogg"
  assert_link_exists "$SIL_LIBRARY/tags/Audio/Unknown Artist/Unknown Album/Big Song.ogg"
}

# bats test_tags=REQ-05,AUD-02
@test "REFETCH of audio adds automatic tags read from the new file, keeping its own tags and name" {
  local song="in put/my  song.mp3" id uri
  makeClip mp3 "$song" -metadata title=Joy -metadata artist=Able
  id="$(audioId "$song" MP3)"
  silAudioRun "$song"
  assert_success
  for uri in "$id" "$song"; do
    ffmpeg -v error -nostdin -y -i "$song" -c copy -metadata title=Other \
      -metadata "artist=Baker ${#uri}" new.mp3
    mv new.mp3 "$song"
    silAudioRun REFETCH "$uri"
    assert_success
    assert_output --partial "replaced its file with the same audio"
    refute_output --partial "Named:"
    assert_link_exists "$SIL_LIBRARY/tags/Audio/Able/Unknown Album/Joy.mp3"
    assert_link_exists "$SIL_LIBRARY/tags/Audio/Baker ${#uri}/Unknown Album/Joy.mp3"
  done
  ## Unnamed, and the same file as before
  silAudioRun "NAME=" "$id"
  silAudioRun REFETCH "$id"
  assert_success
  assert_output --partial "same file as before"
  assert_output --partial "Named: 'Other' (AUDIOAUTOTITLE)"
}

# bats test_tags=REQ-05,TAG-04
@test "fields are read again when one run loads audio, then replaces it under its ID" {
  local song="in put/my  song.mp3" id
  makeClip mp3 "$song" -metadata title=Joy -metadata artist=Able
  id="$(audioId "$song" MP3)"
  processURI "$song" 2> /dev/null
  ffmpeg -v error -nostdin -i "$song" -c copy -metadata artist=Baker new.mp3
  mv new.mp3 "$song"
  SIL_REFETCH=1
  processURI "$song" 2> /dev/null
  assert_link_exists "$SIL_LIBRARY/tags/Audio/Baker/Unknown Album/Joy.mp3"
}

@test "images get none of the audio defaults" {
  cp "$PROJECT_ROOT/test/data/images/plasma.png" "in put/Joy.png"
  silAudioRun "in put/Joy.png"
  assert_success
  assert_not_exists "$SIL_LIBRARY/tags/Audio"
  refute_output --partial "Named:"
}

@test "cleared audio defaults hand audio back to AUTOTAG and AUTOTITLE" {
  makeClip mp3 "in put/song.mp3" -metadata title=Joy
  silAudioRun "AUDIOAUTOTAG=" "AUDIOAUTOTITLE=" "AUTOTAG=Everything" "in put/song.mp3"
  assert_success
  assert_output --partial "Tagged: Everything"
  refute_output --partial "Named:"
  local id
  id="$(audioId "in put/song.mp3" MP3)"
  assert_link_exists "$SIL_LIBRARY/tags/Everything/$id.mp3"
}

@test "the error log keeps the audio defaults, and writes them cleared" {
  # bats test_tags=REQ-08
  printf 'missing one.mp3\n' > "kept.txt"
  silAudioRun "kept.txt"
  run cat "kept.txt.err"
  assert_line "AUDIOAUTOTAG=Audio/@Artist/@Album,Audio/Year/@OriginalYear|@PublishedYear|Unknown Year,Source/@Source"
  assert_line "AUDIOAUTOTITLE=@Title|@BaseName"
  printf 'AUDIOAUTOTAG=\nAUDIOAUTOTITLE=\nmissing one.mp3\n' > "cleared.txt"
  silAudioRun "cleared.txt"
  run cat "cleared.txt.err"
  assert_line "AUDIOAUTOTAG="
  assert_line "AUDIOAUTOTITLE="
}

# --- audio names ------------------------------------------------------
# bats file_tags=AUD-03,REQ-16

@test "images and audio share names, numbered across both whatever their case" {
  makeClip mp3 "in put/song.mp3" -metadata title=JOY
  cp "$PROJECT_ROOT/test/data/images/plasma.png" "in put/pic.png"
  printf '%s\nNAME=Joy\n%s\n' "in put/song.mp3" "in put/pic.png" > "list.txt"
  silAudioRun "list.txt"
  assert_success
  local id png first second
  id="$(audioId "in put/song.mp3" MP3)"
  png="$(awk '$2 == "Joy" { print $1 }' "$SIL_LIBRARY/images/names.txt")"
  if [[ "$id" < "$png" ]]; then first=1 second=2; else first=2 second=1; fi
  assert_link_exists "$SIL_LIBRARY/tags/Untagged/Joy~$second.png"
  assert_link_exists "$SIL_LIBRARY/tags/Audio/Year/Unknown Year/JOY~$first.mp3"
}

@test "a NAME is used instead of the title; titles are cleaned as names" {
  makeClip mp3 "in put/a.mp3" -metadata "title=Joy"
  makeClip mp3 "in put/b.mp3" -t 0.3 -metadata "title=AC/DC: Live?"
  printf 'NAME=Chosen\n%s\n%s\n' "in put/a.mp3" "in put/b.mp3" > "list.txt"
  silAudioRun "list.txt"
  assert_success
  assert_output --partial "Title 'AC/DC: Live?' changed to 'ACDC Live'"
  run cut -d ' ' -f 2- "$SIL_LIBRARY/images/names.txt"
  assert_line "Chosen"
  assert_line "ACDC Live"
  refute_line "Joy"
}

@test "line breaks and tabs in tags become spaces in names and tags" {
  makeClip mp3 "in put/a.mp3" -metadata "title=$(printf 'Line one\r\nLine two')" \
    -metadata "artist=$(printf 'Tab\there')" -metadata "album=$(printf 'Two\nlines')"
  silAudioRun "in put/a.mp3"
  assert_success
  local id
  id="$(audioId "in put/a.mp3" MP3)"
  run grep "^$id " "$SIL_LIBRARY/images/names.txt"
  assert_output "$id Line one Line two"
  assert_link_exists "$SIL_LIBRARY/tags/Audio/Tab here/Two lines/Line one Line two.mp3"
}
