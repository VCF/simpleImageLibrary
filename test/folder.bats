#!/usr/bin/env bats
## Tests for media folders (REQ-18) in src/folder.sh: what each parameter
## takes from a folder tree, what it skips, notes or refuses, and loading
## from the command line and manifests

# Each bats test runs in its own subshell, which is intended, and SIL_*
# parameters are read by the sourced code
# shellcheck disable=SC2030,SC2031,SC2034

# For run --separate-stderr
bats_require_minimum_version 1.5.0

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
  PICS="$TEST_SANDBOX/My  Pics"
  mkdir -p "$PICS"
}

teardown() {
  ## Folders made unreadable by a test couldn't be removed
  chmod -R u+rwX "$TEST_SANDBOX"
  teardown_sandbox
}

## Make a still image, a different picture for each seed
## Arguments: $1 - path; $2 - seed
makeStill() {
  convert -size 96x96 -seed "$2" plasma:fractal "$1"
}

## Make a short silent video
## Arguments: $1 - path, ending .mp4 or .webm
makeVideo() {
  ffmpeg -v error -nostdin -y -f lavfi -i testsrc=duration=0.4:size=96x96:rate=10 \
    -pix_fmt yuv420p "$1"
}

## One file of each kind, with misleading or missing suffixes
fillMixed() {
  makeStill "$PICS/a  still.png" 1
  makeStill still.gif 2
  mv still.gif "$PICS/one frame.gif"
  cp "$PROJECT_ROOT/test/data/images/animated.gif" "$PICS/moves.jpg"
  convert -delay 10 -size 96x96 xc:red xc:blue "$PICS/moves [1].webp"
  makeVideo video.mp4
  mv video.mp4 "$PICS/video"
  makeClip flac "$PICS/song.flac"
  makeClip mp4 "$PICS/song.mp4" -t 0.3
  printf 'https://example.com/a.jpg\n' > "$PICS/list.txt"
  printf '<svg xmlns="http://www.w3.org/2000/svg" width="9" height="9"/>\n' > "$PICS/logo.SVG"
}

## The names of the files folderScan listed, in order, joined by '|'
scanned() {
  local path text=""
  folderScan "$PICS" "$1"
  for path in "${_silFsFiles[@]}"; do
    text+="${text:+|}${path#"$PICS"/}"
  done
  printf '%s\n' "$text"
}

## Run sil in the sandbox's library, without a terminal to ask at
silFolderRun() {
  run "$PROJECT_ROOT/sil" "LIBRARY=$SIL_LIBRARY" HEADLESS "$@"
}

# --- what each parameter takes ---------------------------------------
# bats file_tags=REQ-18

@test "each parameter takes its kinds by content, not suffix" {
  fillMixed
  run scanned IMAGEFOLDER
  assert_output "a  still.png|one frame.gif"
  run scanned VIDEOFOLDER
  assert_output "moves.jpg|moves [1].webp|video"
  run scanned FILEFOLDER
  assert_output "a  still.png|moves.jpg|moves [1].webp|one frame.gif|song.flac|song.mp4|video"
}

@test "an AVIF is still or moving by its frames" {
  makeStill still.png 1
  convert still.png "$PICS/still.avif"
  ffmpeg -v error -nostdin -y -i "$PROJECT_ROOT/test/data/images/animated.gif" \
    -pix_fmt yuv420p "$PICS/moves.avif" || skip "ffmpeg can't write animated AVIF"
  run scanned IMAGEFOLDER
  assert_output "still.avif"
  run scanned VIDEOFOLDER
  assert_output "moves.avif"
}

@test "files are taken in path order, numbers by value, through folders below" {
  mkdir -p "$PICS/Day 10" "$PICS/Day 2/inner"
  makeStill x.png 1
  cp x.png "$PICS/Day 10/a.png"
  cp x.png "$PICS/Day 2/inner/img10.png"
  cp x.png "$PICS/Day 2/inner/img9.png"
  cp x.png "$PICS/"$'line\nbreak.png'
  run scanned IMAGEFOLDER
  assert_output "Day 2/inner/img9.png|Day 2/inner/img10.png|Day 10/a.png|"$'line\nbreak.png'
}

@test "hidden files and folders are passed over without a note" {
  mkdir -p "$PICS/.thumbnails"
  makeStill "$PICS/a.png" 1
  cp "$PICS/a.png" "$PICS/._a.png"
  cp "$PICS/a.png" "$PICS/.thumbnails/a.png"
  run scanned FILEFOLDER
  assert_output "a.png"
  folderScan "$PICS" FILEFOLDER
  run folderScanNotes
  assert_output ""
}

@test "a link to a file is loaded, a link to a folder only counted, and the folder may be a link" {
  mkdir -p elsewhere
  makeStill elsewhere/a.png 1
  cp "$PROJECT_ROOT/test/data/images/animated.gif" elsewhere/b.gif
  makeClip mp4 elsewhere/song.mp4
  ln -s ../elsewhere/a.png "$PICS/a.png"
  ln -s ../elsewhere/b.gif "$PICS/b.gif"
  ln -s ../elsewhere/song.mp4 "$PICS/song.mp4"
  ln -s ../elsewhere "$PICS/folder"
  ln -s . "$PICS/loop"
  run scanned FILEFOLDER
  assert_output "a.png|b.gif|song.mp4"
  folderScan "$PICS" FILEFOLDER
  assert_equal "${_silFsKinds[*]}" "still moving audio"
  run folderScanNotes
  assert_output --partial "Links to folders not followed: 2"
  ln -s "My  Pics" "$TEST_SANDBOX/by link"
  silFolderRun IMAGEFOLDER="by link"
  assert_success
  assert_output --partial "(1/1) $TEST_SANDBOX/by link/a.png"
}

@test "a library below is skipped with a note naming it" {
  makeStill "$PICS/a.png" 1
  mkdir -p "$PICS/old  lib/images" "$PICS/old  lib/tags"
  cp "$PICS/a.png" "$PICS/old  lib/images/b.png"
  run scanned FILEFOLDER
  assert_output "a.png"
  folderScan "$PICS" FILEFOLDER
  run folderScanNotes
  assert_output --partial "Skipped, as a SIL library: $PICS/old  lib"
}

@test "files of no use are counted in one note, by reason and suffix" {
  fillMixed
  printf 'more' > "$PICS/more.TXT"
  printf 'text' > "$PICS/README"
  folderScan "$PICS" IMAGEFOLDER
  run folderScanNotes
  assert_output --partial "Files ignored: 9 (format not supported: 1 .svg; not media: 2 .txt, 1 no suffix; not still images: 1 .flac, 1 .jpg, 1 .mp4, 1 .webp, 1 no suffix)"
  folderScan "$PICS" FILEFOLDER
  run folderScanNotes
  assert_output --partial "Files ignored: 4 (format not supported: 1 .svg; not media: 2 .txt, 1 no suffix)"
}

@test "folderScan needs no library, and leaves no temporary file" {
  unset SIL_LIBRARY
  export TMPDIR="$TEST_SANDBOX/tmp"
  mkdir -p "$TMPDIR"
  fillMixed
  run scanned VIDEOFOLDER
  assert_output "moves.jpg|moves [1].webp|video"
  assert_equal "$(find "$TMPDIR" -mindepth 1 | wc -l)" 0
}

# --- loading ----------------------------------------------------------

@test "FILEFOLDER loads every kind with the settings given, leaving the sources unchanged" {
  fillMixed
  find "$PICS" -type f -exec sha1sum {} + > before.sha
  silFolderRun TAG=Wallpaper "FILEFOLDER=$PICS/"
  assert_success
  sha1sum -c --quiet before.sha
  assert_equal "$(grep -c '\[ADDED\]' <<< "$output")" 7
  assert_equal "$(find "$SIL_LIBRARY/tags/Wallpaper" -type l | wc -l)" 7
  assert_output --partial "(1/7) $PICS/a  still.png"
  assert_output --partial "(7/7) $PICS/video"
  refute_output --partial "example.com"
  grep -qF "$PICS/a  still.png" "$SIL_LIBRARY/images/localSources.txt"
}

# bats test_tags=TAG-06
@test "@FolderName tags and names each file by the folder it is in" {
  mkdir -p "$PICS/Rome/Old_Town"
  makeStill "$PICS/top.png" 1
  makeStill "$PICS/Rome/a.png" 2
  makeStill "$PICS/Rome/Old_Town/b.png" 3
  silFolderRun CLEANUNDERSCORE "TAG=Trips/@FolderName" "AUTOTITLE=@DirName - @BaseName" "FILEFOLDER=$PICS"
  assert_success
  assert_file_exists "$SIL_LIBRARY/tags/Trips/My Pics/My Pics - top.png"
  assert_file_exists "$SIL_LIBRARY/tags/Trips/Rome/Rome - a.png"
  assert_file_exists "$SIL_LIBRARY/tags/Trips/Old Town/Old Town - b.png"
}

@test "similar files in a folder are DUPE, and KEEPLARGER keeps the one with most pixels" {
  makeStill "$PICS/1.png" 1
  convert "$PICS/1.png" -resize 200% "$PICS/2.png"
  silFolderRun "IMAGEFOLDER=$PICS"
  assert_success
  assert_output --partial "1 ADDED, 1 DUPE"
  silFolderRun KEEPLARGER "IMAGEFOLDER=$PICS"
  assert_success
  assert_output --partial "[UPGRADED]"
}

# bats test_tags=REQ-05
@test "REFETCH applies to each file of a folder" {
  makeStill "$PICS/1.png" 1
  silFolderRun "IMAGEFOLDER=$PICS"
  assert_success
  silFolderRun REFETCH "IMAGEFOLDER=$PICS"
  assert_success
  assert_output --partial "[REFETCHED]"
}

@test "one of each parameter is loaded, before any URI, relative to the current folder" {
  fillMixed
  makeStill solo.png 7
  silFolderRun "VIDEOFOLDER=My  Pics" "IMAGEFOLDER=My  Pics" solo.png
  assert_success
  assert_equal "$(grep -c '\[ADDED\]' <<< "$output")" 6
  ## Images first, whatever order they were given in, then the URI
  [[ "$output" == *"IMAGEFOLDER My"*"VIDEOFOLDER My"*"(3/3)"*"solo.png"* ]]
  assert_output --partial "(2/2) $PICS/one frame.gif"
}

# bats test_tags=REQ-10
@test "one warning counts the added tracks that will be shared, not those with a CD or store mark" {
  makeClip flac "$PICS/1.flac" -t 0.1
  makeClip flac "$PICS/2.flac" -t 0.2
  makeClip flac "$PICS/3.flac" -t 0.3 -metadata MEDIA=CD
  silFolderRun "FILEFOLDER=$PICS"
  assert_success
  assert_equal "$(grep -c 'will be shared through git: 2' <<< "$output")" 1
  assert_output --partial "use ALBUMFOLDER"
  ## Nothing added the second time
  silFolderRun "FILEFOLDER=$PICS"
  refute_output --partial "will be shared"
}

@test "damaged and unreadable files fail, and the load goes on" {
  makeStill "$PICS/1.png" 1
  head -c 300 "$PICS/1.png" > "$PICS/2 cut.png"
  makeStill "$PICS/3.png" 3
  chmod a-r "$PICS/3.png"
  ln -s nowhere "$PICS/4.png"
  makeStill "$PICS/5.png" 5
  mkdir "$PICS/closed"
  chmod a-rx "$PICS/closed"
  [[ ! -r "$PICS/closed" ]] || skip "running as root, who can read everything"
  silFolderRun "IMAGEFOLDER=$PICS"
  assert_failure
  assert_output --partial "[BADIMAGE]"
  assert_output --partial "[UNREADABLE] Not a readable file"
  assert_output --partial "[NOFILE]"
  assert_output --partial "[UNREADABLE] Folder can't be read: $PICS/closed"
  assert_equal "$(grep -c '\[ADDED\]' <<< "$output")" 2
}

# --- refusals ---------------------------------------------------------

@test "a missing folder is NOFILE, and a file given as one UNREADABLE" {
  silFolderRun "FILEFOLDER=$TEST_SANDBOX/no such"
  assert_failure
  assert_output --partial "[NOFILE] Folder not found: $TEST_SANDBOX/no such"
  touch "a file"
  silFolderRun "VIDEOFOLDER=a file"
  assert_failure
  assert_output --partial "[UNREADABLE] Not a folder: $TEST_SANDBOX/a file"
}

@test "REMOVE or UNTAG with a folder is FOLDERFAIL, and changes nothing" {
  makeStill "$PICS/1.png" 1
  silFolderRun TAG=Dog "FILEFOLDER=$PICS"
  silFolderRun REMOVE "FILEFOLDER=$PICS"
  assert_failure
  assert_output --partial "[FOLDERFAIL] $PICS: REMOVE is set"
  assert_output --partial "turn it off with 'REMOVE=off'"
  silFolderRun "UNTAG=*" "IMAGEFOLDER=$PICS"
  assert_failure
  assert_output --partial "[FOLDERFAIL] $PICS: UNTAG is set"
  assert_output --partial "clear it with 'UNTAG='"
  assert_equal "$(find "$SIL_LIBRARY/tags/Dog" -type l | wc -l)" 1
}

@test "a library, or a folder SIL keeps in one, is FOLDERFAIL; another folder in it is loaded" {
  silFolderRun "FILEFOLDER=$SIL_LIBRARY"
  assert_failure
  assert_output --partial "[FOLDERFAIL] $SIL_LIBRARY: it is a SIL library"
  mkdir -p "$SIL_LIBRARY/images/ab" "$SIL_LIBRARY/incoming/images"
  ln -s "$SIL_LIBRARY/images" "to images"
  for dir in "$SIL_LIBRARY/images/ab" "$SIL_LIBRARY/tags" "to images"; do
    silFolderRun "FILEFOLDER=$dir"
    assert_failure
    assert_output --partial "[FOLDERFAIL] $dir: it is part of the SIL library $SIL_LIBRARY"
  done
  makeStill "$SIL_LIBRARY/incoming/images/1.png" 1
  silFolderRun "FILEFOLDER=$SIL_LIBRARY/incoming"
  assert_success
  assert_output --partial "[ADDED]"
}

@test "a folder holding nothing the parameter loads is FOLDERFAIL, saying what was ignored" {
  printf 'text' > "$PICS/notes.txt"
  silFolderRun "IMAGEFOLDER=$PICS"
  assert_failure
  assert_output --partial "Files ignored: 1 (not media: 1 .txt)"
  assert_output --partial "[FOLDERFAIL] $PICS: nothing to load"
  assert_output --partial "IMAGEFOLDER loads still images"
}

@test "the folder parameters can't be set in configuration files" {
  local param
  for param in FILEFOLDER IMAGEFOLDER VIDEOFOLDER; do
    run paramAllowedInConf "$param" library "sil.conf line 1"
    assert_failure
    assert_output --partial "one-time action"
  done
}

# --- naming -----------------------------------------------------------
# bats file_tags=REQ-18,REQ-16

## The names of the links in a tag, sorted, joined by '|', any hash as HASH
## Arguments: $1 - tag path
linksIn() {
  find "$SIL_LIBRARY/tags/$1" -type l -printf '%f\n' \
    | sed -E 's/^[0-9a-f]{40}/HASH/' | LC_ALL=C sort | paste -sd '|'
}

@test "NAME names every file of the folder, numbered by hash, and not a URI beside it" {
  makeStill "$PICS/1.png" 1
  makeStill "$PICS/2.png" 2
  makeClip flac "$PICS/song.flac"
  makeStill solo.png 7
  silFolderRun TAG=Sky "NAME=Sunset  wallpaper" "FILEFOLDER=$PICS" solo.png
  assert_success
  assert_output --partial "NAME is for the media folder, and not for anything else"
  assert_equal "$(grep -c 'Named: ' <<< "$output")" 1
  assert_output --partial "Named: 'Sunset wallpaper' (files: 3)"
  run linksIn Sky
  assert_output --regexp '^HASH\.png\|Sunset wallpaper~1\.[a-z]+\|Sunset wallpaper~2\.[a-z]+\|Sunset wallpaper~3\.[a-z]+$'
  assert_equal "$(grep -c ' Sunset wallpaper$' "$SIL_LIBRARY/images/names.txt")" 3
  srcLib "names"
  run misnamedTagLinks
  assert_output ""
}

@test "NAME applies to each folder given, joining files already sharing it" {
  makeStill "$PICS/1.png" 1
  makeStill first.png 5
  cp "$PROJECT_ROOT/test/data/images/animated.gif" "$PICS/moves.gif"
  silFolderRun TAG=Sky NAME=duck first.png
  assert_success
  assert_equal "$(linksIn Sky)" "duck.png"
  silFolderRun TAG=Sky NAME=Duck "IMAGEFOLDER=$PICS" "VIDEOFOLDER=$PICS"
  assert_success
  assert_equal "$(grep -c "Named: 'Duck' (files: 1)" <<< "$output")" 2
  assert_equal "$(linksIn Sky | tr '[:upper:]|' '[:lower:]\n' | sed 's/\..*//' | sort | paste -sd '|')" "duck~1|duck~2|duck~3"
}

# bats test_tags=REQ-23
@test "a stored file takes the folder's name if it has none; another name is saved for review" {
  makeStill "$PICS/1 named.png" 1
  makeStill "$PICS/2 unnamed.png" 2
  makeStill "$PICS/3 same.png" 3
  silFolderRun TAG=Sky NAME=Goose "$PICS/1 named.png"
  silFolderRun TAG=Sky "$PICS/2 unnamed.png"
  silFolderRun TAG=Sky NAME=Duck "$PICS/3 same.png"
  run setsid -w "$PROJECT_ROOT/sil" "LIBRARY=$SIL_LIBRARY" NAME=Duck "IMAGEFOLDER=$PICS" < /dev/null
  assert_success
  assert_output --partial "Name kept: 'Goose'. To be reviewed: 'Duck' (via command line)"
  assert_output --partial "1 name change saved for review, as there is no terminal"
  run cut -f 2- "$SIL_LIBRARY/.tmp/namesToReview.tsv"
  assert_output $'Duck\tcommand line'
  ## Loaded again, it is still one question
  run setsid -w "$PROJECT_ROOT/sil" "LIBRARY=$SIL_LIBRARY" NAME=Duck "IMAGEFOLDER=$PICS" < /dev/null
  assert_success
  assert_output --partial "1 name change saved for review"
  assert_output --partial "Name: 'Duck' (existing exact name)"
  assert_equal "$(linksIn Sky)" "Duck~1.png|Duck~2.png|Goose.png"
}

# bats test_tags=REQ-23, REQ-08, REQ-06
@test "with HEADLESS, a folder's file stored under another name is NEEDSANSWER, to retry with the NAME" {
  makeStill "$PICS/1 named.png" 1
  makeStill "$PICS/2 new.png" 2
  silFolderRun TAG=Sky NAME=Goose "$PICS/1 named.png"
  printf '"Big  Duck"\nIMAGEFOLDER=%s\n' "$PICS" > "my  list.txt"
  silFolderRun TAG=Sky "my  list.txt"
  assert_failure
  assert_output --partial "[NEEDSANSWER]"
  assert_output --partial "is named 'Goose'; not asked whether to rename it 'Big Duck'"
  assert_output --partial "Named: 'Big Duck' (files: 1)"
  assert_equal "$(linksIn Sky)" "Big Duck.png|Goose.png"
  assert_not_exists "$SIL_LIBRARY/.tmp/namesToReview.tsv"
  ## Only the file that failed, under the folder's NAME
  run cat "my  list.txt.err"
  assert_output --partial "NAME=Big Duck"$'\n'"$PICS/1 named.png"
  refute_output --partial "2 new.png"
  run cat "my  list.txt.md"
  assert_output --partial "| NEEDSANSWER |"
}

# bats test_tags=REQ-17
@test "an empty NAME= gives new files no automatic name, and removes none" {
  makeStill "$PICS/1.png" 1
  makeStill "$PICS/2.png" 2
  silFolderRun TAG=Sky NAME=Goose "$PICS/1.png"
  silFolderRun TAG=Sky "AUTOTITLE=@BaseName" NAME= "IMAGEFOLDER=$PICS"
  assert_success
  refute_output --partial "Named:"
  ## Nor asks to, as one for a single file does
  assert_equal "$(linksIn Sky)" "Goose.png|HASH.png"
  run setsid -w "$PROJECT_ROOT/sil" "LIBRARY=$SIL_LIBRARY" NAME= "IMAGEFOLDER=$PICS" < /dev/null
  assert_success
  assert_not_exists "$SIL_LIBRARY/.tmp/namesToReview.tsv"
  ## With no NAME, automatic names are given
  makeStill "$PICS/3.png" 3
  silFolderRun TAG=Sky "AUTOTITLE=@BaseName" "IMAGEFOLDER=$PICS"
  assert_success
  assert_output --partial "Named: '3' (AUTOTITLE)"
}

# bats test_tags=REQ-05
@test "a file replaced in the same folder load passes on the name waiting for it" {
  makeStill "$PICS/1.png" 1
  convert "$PICS/1.png" -resize 200% "$PICS/2.png"
  silFolderRun TAG=Sky KEEPLARGER NAME=Duck "IMAGEFOLDER=$PICS"
  assert_success
  assert_output --partial "[UPGRADED]"
  assert_output --partial "Named: 'Duck' (files: 1)"
  assert_equal "$(linksIn Sky)" "Duck.png"
  assert_equal "$(grep -c ' Duck$' "$SIL_LIBRARY/images/names.txt")" 1
}

@test "an interrupted folder load names the files loaded so far, and a second run the rest" {
  local i real
  for i in 1 2 3 4; do makeStill "$PICS/$i.png" "$i"; done
  ## Stands in for file 3's fingerprint, to interrupt sil at that point
  real="$(command -v findimagedupes)"
  mkdir bin
  cat > bin/findimagedupes << EOF
#!/usr/bin/env bash
if grep -qF '(3/4)' "$TEST_SANDBOX/out" && [[ ! -e "$TEST_SANDBOX/done" ]]; then
  touch "$TEST_SANDBOX/done"
  kill -TERM "\$(cat "$TEST_SANDBOX/pid")"
  exit 1
fi
exec "$real" "\$@"
EOF
  chmod +x bin/findimagedupes
  run env PATH="$TEST_SANDBOX/bin:$PATH" bash -c 'echo $$ > pid; exec "$@" > out 2>&1' _ \
    "$PROJECT_ROOT/sil" "LIBRARY=$SIL_LIBRARY" HEADLESS TAG=Sky NAME=Duck "IMAGEFOLDER=$PICS"
  assert_failure 143
  [[ -e "$TEST_SANDBOX/done" ]]
  run cat out
  refute_output --partial "(4/4)"
  assert_output --partial "Named: 'Duck' (files: 2)"
  assert_equal "$(linksIn Sky)" "Duck~1.png|Duck~2.png"
  silFolderRun TAG=Sky NAME=Duck "IMAGEFOLDER=$PICS"
  assert_success
  assert_equal "$(linksIn Sky)" "Duck~1.png|Duck~2.png|Duck~3.png|Duck~4.png"
}

@test "Ctrl-C ends the load, named so far, even if the tool running takes no notice" {
  local i real
  for i in 1 2 3; do makeStill "$PICS/$i.png" "$i"; done
  ## Stands in for file 2's fingerprint: sil is sent Ctrl-C's signal, but
  ## the tool finishes as usual
  real="$(command -v findimagedupes)"
  mkdir bin
  cat > bin/findimagedupes << EOF
#!/usr/bin/env bash
grep -qF '(2/3)' "$TEST_SANDBOX/out" && kill -INT "\$(cat "$TEST_SANDBOX/pid")"
exec "$real" "\$@"
EOF
  chmod +x bin/findimagedupes
  ## A test runner may have its tests ignore INT, which bash can't undo
  run env --default-signal=INT PATH="$TEST_SANDBOX/bin:$PATH" \
    bash -c 'echo $$ > pid; exec "$@" > out 2>&1' _ \
    "$PROJECT_ROOT/sil" "LIBRARY=$SIL_LIBRARY" HEADLESS TAG=Sky NAME=Duck "IMAGEFOLDER=$PICS"
  assert_failure 130
  run cat out
  refute_output --partial "(3/3)"
  assert_output --partial "Named: 'Duck' (files: 1)"
}

@test "if the names can't be recorded, the load fails, saying to load the folder again" {
  srcLib "folder"
  makeStill "$PICS/1.png" 1
  namesWrite() { return 1; }
  nameNextSet Duck "command line"
  run folderLoad IMAGEFOLDER "$PICS"
  assert_failure
  assert_output --partial "[ADDED]"
  assert_output --partial "Could not record the folder's names"
  assert_output --partial "load the folder again, with its NAME"
}

# --- manifests --------------------------------------------------------
# bats file_tags=REQ-18

# bats test_tags=REQ-06,REQ-08
@test "in a manifest, each is loaded at its line, with a row for each file, and only failures are retried" {
  local mf="$TEST_SANDBOX/load  them.txt"
  mkdir -p "$PICS/sub"
  makeStill "$PICS/1.png" 1
  makeStill "$PICS/sub/2.png" 2
  head -c 300 "$PICS/1.png" > "$PICS/sub/3 cut.png"
  mkdir empty
  printf '%s\n' "LIBRARY=$SIL_LIBRARY" TAG=Dog "IMAGEFOLDER=My  Pics" \
    "VIDEOFOLDER=empty" > "$mf"
  run "$PROJECT_ROOT/sil" HEADLESS "$mf"
  assert_failure
  assert_output --partial "[3] IMAGEFOLDER My  Pics"
  assert_output --partial "[3] (2/3) $PICS/sub/2.png"
  run cat "$mf.md"
  assert_output --regexp "\| ADDED \| [0-9a-f]{12} \| $PICS/sub/2.png \|"
  assert_output --partial "| BADIMAGE | $PICS/sub/3 cut.png |"
  assert_output --partial "| FOLDERFAIL | empty |"
  run cat "$mf.err"
  assert_line "TAG=Dog"
  assert_line "$PICS/sub/3 cut.png"
  refute_line "$PICS/1.png"
  refute_line "IMAGEFOLDER=My  Pics"
  assert_line "VIDEOFOLDER=empty"
  assert_line "# empty: nothing to load"
  sed -i '/FOLDER=/d' "$mf.err"
  mv "$mf.err" retry.txt
  makeStill "$PICS/sub/3 cut.png" 3
  run "$PROJECT_ROOT/sil" HEADLESS retry.txt
  assert_success
  assert_output --partial "Done: 1 ADDED"
}

# bats test_tags=REQ-08
@test "a failed path no manifest line can hold is only a comment, and a closed folder keeps its parameter" {
  local mf="$TEST_SANDBOX/load.txt"
  makeStill whole.png 1
  head -c 300 whole.png > "$PICS/"$'a\nb.png'
  cp "$PICS/"$'a\nb.png' "$PICS/c.png "
  printf '%s' 'GIF89a' > "$PICS/d.gif"
  mkdir "$PICS/closed"
  chmod a-rx "$PICS/closed"
  [[ ! -r "$PICS/closed" ]] || skip "running as root, who can read everything"
  printf '%s\n' "LIBRARY=$SIL_LIBRARY" "FILEFOLDER=$PICS" > "$mf"
  run "$PROJECT_ROOT/sil" HEADLESS "$mf"
  assert_failure
  run cat "$mf.err"
  assert_line "# Not retried, as a manifest can't hold its path: $PICS/a b.png"
  assert_line --partial "# Not retried, as a manifest can't hold its path: $PICS/c.png"
  assert_line "$PICS/d.gif"
  assert_line "FILEFOLDER=$PICS/closed"
  refute_line "b.png"
}

# bats test_tags=REQ-06,REQ-08,REQ-16
@test "a folder's NAME too long is listed for each file, but not one keeping a name it had" {
  local mf="$TEST_SANDBOX/name  them.txt" long
  long="Sun  set $(printf 'x%.0s' {1..200})"
  mkdir -p "$PICS/sub" "one  more"
  makeStill "$PICS/1.png" 1
  makeStill "$PICS/sub/2.png" 2
  makeStill "$PICS/sub/3.png" 3
  makeStill "one  more/4.png" 4
  head -c 300 "$PICS/1.png" > "$PICS/5 cut.png"
  "$PROJECT_ROOT/sil" "LIBRARY=$SIL_LIBRARY" "NAME=Kept" "$PICS/1.png" 2> /dev/null
  printf '%s\n' "LIBRARY=$SIL_LIBRARY" "NAME=$long" "IMAGEFOLDER=My  Pics" \
    "IMAGEFOLDER=one  more" "NAME=$long" "FILEFOLDER=no such" > "$mf"
  run "$PROJECT_ROOT/sil" HEADLESS "$mf"
  assert_failure
  assert_output --partial "titles too long (2), to shorten"
  run grep -cE '^[0-9a-f]{40}$' "$mf.err"
  assert_output 2
  run cat "$mf.err"
  refute_output --partial "Its title now"
  assert_output --partial "NAME=$long"$'\n'"$PICS/5 cut.png"
  assert_output --partial "NAME=$long"$'\n'"FILEFOLDER=no such"
}

# bats test_tags=REQ-06,REQ-08,REQ-16
@test "in a manifest, a NAME or quoted line is for the next folder only, and goes with its failures" {
  local mf="$TEST_SANDBOX/name  them.txt"
  mkdir -p "$PICS/closed" empty more
  makeStill "$PICS/1.png" 1
  head -c 300 "$PICS/1.png" > "$PICS/2 cut.png"
  head -c 300 "$PICS/1.png" > "$PICS/"$'3\ncut.png'
  makeStill more/4.png 4
  chmod a-rx "$PICS/closed"
  [[ ! -r "$PICS/closed" ]] || skip "running as root, who can read everything"
  printf '%s\n' "LIBRARY=$SIL_LIBRARY" TAG=Sky '"Sun set"' "IMAGEFOLDER=My  Pics" \
    "IMAGEFOLDER=more" NAME=Goose "VIDEOFOLDER=empty" NAME=Swan "FILEFOLDER=no such" > "$mf"
  run "$PROJECT_ROOT/sil" HEADLESS "$mf"
  assert_failure
  assert_output --partial "Named: 'Sun set' (files: 1)"
  assert_equal "$(linksIn Sky)" "HASH.png|Sun set.png"
  run cat "$mf.err"
  assert_output --partial "NAME=Sun set"$'\n'"$PICS/2 cut.png"
  assert_output --partial "NAME=Sun set"$'\n'"IMAGEFOLDER=$PICS/closed"
  assert_output --partial "NAME=Goose"$'\n'"VIDEOFOLDER=empty"
  assert_output --partial "NAME=Swan"$'\n'"FILEFOLDER=no such"
  ## The path no line can hold has no NAME, which the next line would take
  refute_output --partial "NAME=Sun set"$'\n'"#"
}

# bats test_tags=REQ-08,TAG-04
@test "a failed file that kept its own name is retried without the folder's" {
  local mf="$TEST_SANDBOX/load.txt"
  makeStill "$PICS/1.png" 1
  silFolderRun NAME=Goose "$PICS/1.png"
  printf '%s\n' "LIBRARY=$SIL_LIBRARY" "TAG=@Nonsense" NAME=Duck "IMAGEFOLDER=$PICS" > "$mf"
  ## Without HEADLESS, which would make the name a failure of its own
  run setsid -w "$PROJECT_ROOT/sil" "$mf" < /dev/null
  assert_failure
  assert_output --partial "[BADTAGFIELD]"
  assert_output --partial "To be reviewed: 'Duck'"
  run cat "$mf.err"
  assert_line "$PICS/1.png"
  refute_output --partial "NAME=Duck"
}

# --- preview ----------------------------------------------------------
# bats file_tags=REQ-18

## Every file and folder in the sandbox, with its size and times, to show
## that nothing was changed
sandboxState() {
  find "$TEST_SANDBOX" -printf '%p %s %T@ %C@\n' | sort
}

@test "PREVIEW gives only the full paths on STDOUT, in load order, and changes nothing" {
  local before
  export TMPDIR="$BATS_TEST_TMPDIR/temp  files"
  mkdir -p "$TMPDIR" "$PICS/Day 10" "$PICS/Day 2"
  makeStill "$PICS/Day 10/a.png" 1
  makeStill "$PICS/Day 2/b.png" 2
  printf 'text' > "$PICS/notes.txt"
  before="$(sandboxState)"
  run --separate-stderr "$PROJECT_ROOT/sil" PREVIEW "FILEFOLDER=My  Pics"
  assert_success
  assert_output "$PICS/Day 2/b.png"$'\n'"$PICS/Day 10/a.png"
  [[ "$stderr" == *"Files ignored: 1 (not media: 1 .txt)"* ]]
  [[ "$stderr" == *"nothing was loaded"* ]]
  assert_equal "$(sandboxState)" "$before"
  assert_equal "$(find "$TMPDIR" -mindepth 1 | wc -l)" 0
}

@test "PREVIEW counts the files and their total file size by kind, following links" {
  fillMixed
  head -c 3000 /dev/zero >> "$PICS/a  still.png"
  mv "$PICS/one frame.gif" one.gif
  ln -s ../one.gif "$PICS/one frame.gif"
  local bytes
  bytes=$(( $(stat -c %s "$PICS/a  still.png") + $(stat -c %s one.gif) ))
  run --separate-stderr "$PROJECT_ROOT/sil" PREVIEW "FILEFOLDER=$PICS"
  assert_success
  assert_equal "${#lines[@]}" 7
  [[ "$stderr" == *"Still images: 2 ($(humanSize "$bytes"))"* ]]
  [[ "$stderr" == *"Animations and videos: 3 ("* ]]
  [[ "$stderr" == *"Audio: 2 ("* ]]
}

@test "PREVIEW lists each folder given, by its parameter's kinds" {
  fillMixed
  run --separate-stderr "$PROJECT_ROOT/sil" PREVIEW "VIDEOFOLDER=$PICS" "IMAGEFOLDER=$PICS"
  assert_success
  assert_line --index 0 "$PICS/a  still.png"
  assert_line --index 1 "$PICS/one frame.gif"
  assert_line --index 2 "$PICS/moves.jpg"
  assert_equal "${#lines[@]}" 5
  [[ "$stderr" != *"Audio:"* ]]
}

# bats test_tags=REQ-12
@test "PREVIEW neither creates a library, nor uses one that is given, set or locked" {
  makeStill "$PICS/1.png" 1
  run "$PROJECT_ROOT/sil" PREVIEW "LIBRARY=new  lib" "IMAGEFOLDER=$PICS"
  assert_success
  assert_not_exists "new  lib"
  printf 'LIBRARY=%s\n' "$TEST_SANDBOX/conf lib" > "$HOME/.sil.conf"
  run "$PROJECT_ROOT/sil" PREVIEW "IMAGEFOLDER=$PICS"
  assert_success
  assert_not_exists "conf lib"
  cd "$SIL_LIBRARY"
  mkdir -p .tmp
  exec 8> .tmp/library.lock
  flock 8
  run "$PROJECT_ROOT/sil" PREVIEW "IMAGEFOLDER=$PICS"
  exec 8>&-
  assert_success
  assert_line "$PICS/1.png"
  refute_output --partial "Library:"
}

@test "the list from PREVIEW runs as a manifest" {
  makeStill "$PICS/a = b.png" 1
  makeStill "$PICS/#2 [x].png" 2
  "$PROJECT_ROOT/sil" PREVIEW "IMAGEFOLDER=$PICS" > "my  list.txt" 2> /dev/null
  silFolderRun "AUTOTITLE=Sun set" "my  list.txt"
  assert_success
  assert_output --partial "Done: 2 ADDED"
  assert_equal "$(find "$SIL_LIBRARY/tags/Untagged" -name 'Sun set~*' | wc -l)" 2
}

@test "PREVIEW halts if given with a URI or another action, even with a manifest" {
  local arg
  makeStill "$PICS/1.png" 1
  printf '%s\n' "$PICS/1.png" > "my  list.txt"
  for arg in "$PICS/1.png" "no  such.txt" https://example.com/a.jpg; do
    run --separate-stderr "$PROJECT_ROOT/sil" "LIBRARY=new" PREVIEW "FILEFOLDER=$PICS" \
      "my  list.txt" "$arg"
    assert_failure
    assert_output ""
    [[ "$stderr" == *"PREVIEW can't be used with: $arg"* ]]
  done
  for arg in REMOVE "UNTAG=*" CHECK REBUILD BUILDWEB GITWEB "LINK=A -> B" \
    "SEEALSO=A -> B" "REMAP=A -> B" "TAGRENAME=A -> B" MAKEGIF=abcdef \
    FINDDUPES=ALL \
    "ALBUMFOLDER=$PICS" ALBUMART=a.jpg; do
    run --separate-stderr "$PROJECT_ROOT/sil" "LIBRARY=new" PREVIEW "$arg" "FILEFOLDER=$PICS" \
      "my  list.txt"
    assert_failure
    assert_output ""
    [[ "$stderr" == *"PREVIEW can't be used with: ${arg%%=*}"* ]]
  done
  assert_not_exists new
  assert_not_exists "my  list.txt.preview"
}

@test "PREVIEW needs a folder or manifest, and turned off, or with other actions off, is as if not given" {
  run "$PROJECT_ROOT/sil" "LIBRARY=new" PREVIEW
  assert_failure
  assert_output --partial "PREVIEW needs a folder or a manifest"
  assert_not_exists new
  makeStill "$PICS/1.png" 1
  run "$PROJECT_ROOT/sil" PREVIEW CHECK=off REMOVE=no "FILEFOLDER=$PICS"
  assert_success
  silFolderRun PREVIEW=off "FILEFOLDER=$PICS"
  assert_success
  assert_output --partial "[ADDED]"
}

# bats test_tags=REQ-16
@test "PREVIEW ignores settings, and notes that a NAME isn't in the list" {
  makeStill "$PICS/1.png" 1
  run --separate-stderr "$PROJECT_ROOT/sil" PREVIEW TAG=Dog SHRINK=10kb "IMAGEFOLDER=$PICS"
  assert_success
  [[ "$stderr" != *"NAME"* ]]
  run --separate-stderr "$PROJECT_ROOT/sil" PREVIEW TAG=Dog NAME=Duck "IMAGEFOLDER=$PICS"
  assert_success
  assert_output "$PICS/1.png"
  [[ "$stderr" == *"NAME isn't in the list"* ]]
}

@test "PREVIEW warns of what can't be read, or can't be a manifest line, and doesn't list it" {
  makeStill "$PICS/1.png" 1
  cp "$PICS/1.png" "$PICS/"$'line\nbreak.png'
  cp "$PICS/1.png" "$PICS/end "
  run --separate-stderr "$PROJECT_ROOT/sil" PREVIEW "IMAGEFOLDER=$PICS"
  assert_success
  assert_output "$PICS/1.png"
  [[ "$stderr" == *"not listed"*"$PICS/end "* ]]
  [[ "$stderr" == *"$PICS/line break.png"* ]]
  [[ "$stderr" == *"Still images: 3"* ]]
  (( EUID )) || skip "root can read any file"
  cp "$PICS/1.png" "$PICS/2.png"
  mkdir "$PICS/closed"
  chmod 000 "$PICS/2.png" "$PICS/closed"
  run --separate-stderr "$PROJECT_ROOT/sil" PREVIEW "IMAGEFOLDER=$PICS"
  assert_failure
  assert_output "$PICS/1.png"
  [[ "$stderr" == *"would fail to load: $PICS/2.png"* ]]
  [[ "$stderr" == *"would fail to load: $PICS/closed"* ]]
}

@test "PREVIEW of a folder that would be refused reports it, and fails" {
  mkdir empty
  run --separate-stderr "$PROJECT_ROOT/sil" PREVIEW "FILEFOLDER=$SIL_LIBRARY" \
    "IMAGEFOLDER=empty" "VIDEOFOLDER=no such"
  assert_failure
  assert_output ""
  [[ "$stderr" == *"[FOLDERFAIL] $SIL_LIBRARY: it is a SIL library"* ]]
  [[ "$stderr" == *"[FOLDERFAIL] empty: nothing to load"* ]]
  [[ "$stderr" == *"[NOFILE] Folder not found: $TEST_SANDBOX/no such"* ]]
}

# bats test_tags=REQ-02,REQ-06
@test "PREVIEW is ignored with a warning in configuration files" {
  makeStill "$PICS/1.png" 1
  printf 'PREVIEW\n' > "$HOME/.sil.conf"
  silFolderRun "IMAGEFOLDER=$PICS"
  assert_success
  assert_output --partial "PREVIEW can't be set in a configuration file - ignored"
  assert_output --partial "Set it on the command line or in a manifest instead"
  assert_output --partial "[ADDED]"
}
