#!/usr/bin/env bats
## Tests for src/preview.sh: PREVIEW in a manifest (REQ-18), which ends its run
## and writes the rest as a new manifest, or given with one on the command line.
## PREVIEW of folders alone is in folder.bats

# Each bats test runs in its own subshell, which is intended, and SIL_*
# parameters are read by the sourced code
# shellcheck disable=SC2030,SC2031,SC2034

load test_helper

bats_require_minimum_version 1.5.0

setup() {
  setup_sandbox
  myDir="$PROJECT_ROOT"
  source "$PROJECT_ROOT/src/utils.sh"
  srcLib "params"
  srcLib "library"
  srcLib "manifest"
  resetParams
  LIB="$TEST_SANDBOX/my  lib"
  initLibrary "$LIB" 2> /dev/null
  PICS="$TEST_SANDBOX/My  Pics"
  MF="$TEST_SANDBOX/load  them all.txt"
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

## Two still images, one in a folder below
fillPics() {
  mkdir -p "$PICS/day  2"
  makeStill "$PICS/a  one.png" 1
  makeStill "$PICS/day  2/b two.png" 2
}

## Write the manifest, a line for each argument
manifest() {
  printf '%s\n' "$@" > "$MF"
}

## Run the manifest, with any further parameters, without a terminal
runManifest() {
  run "$PROJECT_ROOT/sil" "LIBRARY=$LIB" "$@" "$MF"
}

## The preview without its header, blank lines or trailing blanks
body() {
  sed '1,/^$/d' "$MF.preview" | grep -v '^$'
}

## The number of images in the library
stored() {
  find "$LIB/images" -mindepth 2 -type f | wc -l
}

# --- stopping the manifest -------------------------------------------
# bats file_tags=REQ-18,REQ-06

@test "PREVIEW stops the manifest: nothing after it is carried out, and folders are expanded" {
  fillPics
  makeStill "$TEST_SANDBOX/other  one.png" 3
  manifest PREVIEW '"Sun  set"' "IMAGEFOLDER=My  Pics" "LINK=A -> B" "other  one.png"
  runManifest
  assert_success
  assert_output --partial "Still images: 2 ("
  assert_output --partial "Preview: "$'\033[1;'"${FgGreen}m$MF.preview"
  assert_output --partial "Nothing from PREVIEW (line 1) on was carried out"
  refute_output --partial "[ADDED]"
  assert_equal "$(stored)" 0
  assert_not_exists "$LIB/tags/A"
  ## The header says what becomes of names, as for the folder (REQ-23)
  run sed '/^$/q' "$MF.preview"
  assert_output --partial "is asked about at the end of the run, as it is for the folder"
  run body
  assert_output "LIBRARY=$LIB
## IMAGEFOLDER=My  Pics (files: 2)
\"Sun  set\"
$PICS/a  one.png
\"Sun  set\"
$PICS/day  2/b two.png
LINK=A -> B
other  one.png"
}

@test "PREVIEW after whitespace, in any case, or as PREVIEW=on stops; PREVIEW=off doesn't" {
  local line
  fillPics
  for line in "  preview  " "Preview = on"; do
    manifest "$line" "IMAGEFOLDER=$PICS"
    runManifest
    assert_success
    assert_equal "$(stored)" 0
    rm "$MF.preview"
  done
  manifest PREVIEW=off "IMAGEFOLDER=$PICS"
  runManifest
  assert_success
  assert_equal "$(stored)" 2
  assert_not_exists "$MF.preview"
}

@test "if the preview can't be written it fails, and still nothing is carried out" {
  fillPics
  mkdir "$MF.preview"
  manifest PREVIEW "IMAGEFOLDER=$PICS" "$PICS/a  one.png"
  runManifest
  assert_failure
  assert_output --partial "Can't write the preview: $MF.preview"
  assert_equal "$(stored)" 0
  run find "$TEST_SANDBOX" -maxdepth 1 -name '*.preview.*'
  assert_output ""
  (( EUID )) || skip "root can write anywhere"
  mkdir "read  only"
  mv "$MF" "read  only/list.txt"
  chmod a-w "read  only"
  run "$PROJECT_ROOT/sil" "LIBRARY=$LIB" "read  only/list.txt"
  assert_failure
  assert_output --partial "Can't write the preview"
  assert_equal "$(stored)" 0
}

@test "a PREVIEW line is for its own manifest only" {
  fillPics
  manifest PREVIEW "$PICS/a  one.png"
  printf '%s\n' "$PICS/day  2/b two.png" > "second  list.txt"
  run "$PROJECT_ROOT/sil" "LIBRARY=$LIB" "$MF" "second  list.txt"
  assert_success
  assert_equal "$(stored)" 1
  assert_not_exists "second  list.txt.preview"
}

# bats test_tags=REQ-08
@test "lines above PREVIEW run, and the report says where the rest went" {
  fillPics
  printf 'stale text\n' > "$MF.preview"
  manifest TAG=Dog "$PICS/a  one.png" PREVIEW "$PICS/day  2/b two.png"
  runManifest
  assert_success
  assert_equal "$(stored)" 1
  run cat "$MF.md"
  assert_output --partial "| ADDED |"
  assert_output --partial "\`load  them all.txt.preview\`"
  run body
  assert_output "LIBRARY=$LIB
TAG=Dog
$PICS/day  2/b two.png"
  run cat "$MF.preview"
  refute_output --partial "stale text"
}

# bats test_tags=REQ-08
@test "with nothing carried out above PREVIEW, earlier logs are left as they are" {
  fillPics
  manifest TAG=Dog PREVIEW "$PICS/a  one.png"
  runManifest
  assert_success
  assert_not_exists "$MF.err"
  assert_not_exists "$MF.md"
  printf 'earlier err\n' > "$MF.err"
  printf 'earlier md\n' > "$MF.md"
  runManifest
  assert_success
  assert_equal "$(cat "$MF.err")" "earlier err"
  assert_equal "$(cat "$MF.md")" "earlier md"
}

# bats test_tags=REQ-14
@test "an open COPY block ends at PREVIEW, and one below it is copied, not carried out" {
  local other="$TEST_SANDBOX/other  lib" hash
  initLibrary "$other" 2> /dev/null
  fillPics
  manifest "$PICS/a  one.png"
  runManifest
  hash="$(basename "$(find "$LIB/images" -mindepth 2 -type f)" .png)"
  manifest "COPY $LIB -> $other" PREVIEW "$hash" '"Waits"' "COPY $LIB -> $other" "$hash" \
    "IMAGEFOLDER=$PICS/day  2"
  runManifest
  assert_success
  assert_equal "$(find "$other/images" -mindepth 2 -type f | wc -l)" 0
  run body
  assert_output "LIBRARY=$LIB
$hash
\"Waits\"
COPY $LIB -> $other
$hash
## IMAGEFOLDER=$PICS/day  2 (files: 1)
$PICS/day  2/b two.png"
}

# --- settings carried ------------------------------------------------

# bats test_tags=REQ-02
@test "settings from the command line and lines above are carried, not those of sil.conf" {
  printf 'THRESHOLD=80\nAUTOTAG=Conf\n' > "$LIB/sil.conf"
  manifest "TAG= Big  Dog/Red " MAXEDGE=900 SHRINKMINSAVE=30 TOR=off AUTOTAG= PREVIEW "x  y.png"
  runManifest SHRINK=2mb MAXEDGE=500 SHARED HEADLESS
  assert_success
  run body
  assert_output "LIBRARY=$LIB
AUTOTAG=
HEADLESS=on
MAXEDGE=900
# Give this on the command line again, as a manifest can't set it: SHARED=on
SHRINK=2097152b
SHRINKMINSAVE=30%
TAG=Big  Dog/Red
TOR=off
x  y.png"
}

@test "previewSetting keeps quotes and outer spaces that reading back would drop" {
  local SIL_TAG value
  for value in " Dog " "'Dog'" '"Big  Dog"' "Dog's"; do
    SIL_TAG="$value"
    setParamToken "$(previewSetting TAG)"
    assert_equal "$SIL_TAG" "$value"
  done
}

# bats test_tags=REQ-02
@test "an empty value below PREVIEW still restores the command line's" {
  manifest SHRINK=100kb PREVIEW "a  a.png" SHRINK= THRESHOLD= "b  b.png"
  runManifest SHRINK=2mb
  assert_success
  run body
  assert_output "LIBRARY=$LIB
SHRINK=102400b
a  a.png
SHRINK=
# Restored to its value on the command line:
SHRINK=2097152b
THRESHOLD=
b  b.png"
}

# bats test_tags=REQ-16
@test "a NAME waiting at PREVIEW goes to each file of the folder, and to nothing after it" {
  fillPics
  manifest '"Sun  set"' PREVIEW TAG=Sky "IMAGEFOLDER=$PICS" "IMAGEFOLDER=$PICS/day  2"
  runManifest
  assert_success
  refute_output --partial "ignored"
  run body
  assert_output "LIBRARY=$LIB
TAG=Sky
## IMAGEFOLDER=$PICS (files: 2)
NAME=Sun set
$PICS/a  one.png
NAME=Sun set
$PICS/day  2/b two.png
## IMAGEFOLDER=$PICS/day  2 (files: 1)
$PICS/day  2/b two.png"
}

# bats test_tags=REQ-16
@test "a NAME taken by a file, or refused, isn't given to a folder" {
  fillPics
  manifest PREVIEW "NAME=One  duck" "x  y.png" "NAME=***" "IMAGEFOLDER=$PICS/day  2"
  runManifest
  assert_success
  run body
  assert_output "LIBRARY=$LIB
NAME=One  duck
x  y.png
NAME=***
## IMAGEFOLDER=$PICS/day  2 (files: 1)
$PICS/day  2/b two.png"
}

# bats test_tags=REQ-16
@test "a NAME too long is kept in the preview for each file of its folder, to be shortened" {
  local long
  long="Sun  set $(printf 'x%.0s' {1..200})"
  fillPics
  manifest "\"$long\"" PREVIEW "IMAGEFOLDER=$PICS"
  runManifest
  assert_failure
  run body
  assert_output "LIBRARY=$LIB
## IMAGEFOLDER=$PICS (files: 2)
NAME=$long
$PICS/a  one.png
NAME=$long
$PICS/day  2/b two.png"
}

# bats test_tags=AUD-04
@test "an ALBUMART waiting at PREVIEW is kept for its ALBUMFOLDER" {
  manifest "ALBUMART=my  cover.jpg" PREVIEW "ALBUMFOLDER=My  Pics"
  runManifest
  assert_success
  refute_output --partial "ignored"
  run body
  assert_output "LIBRARY=$LIB
ALBUMART=my  cover.jpg
ALBUMFOLDER=My  Pics"
}

@test "a LIBRARY line the manifest would have ignored is made a comment" {
  fillPics
  manifest "$PICS/a  one.png" PREVIEW "LIBRARY=$LIB" "LIBRARY=new  lib" "x  y.png"
  runManifest
  assert_success
  assert_output --partial "LIBRARY must come before the first URI"
  assert_not_exists "new  lib"
  run body
  assert_output "LIBRARY=$LIB
LIBRARY=$LIB
# Not used, as LIBRARY must come before the first URI:
# LIBRARY=new  lib
x  y.png"
  ## With no URI above, it would have been used, so is kept, but not created
  manifest PREVIEW "LIBRARY=new  lib" "x  y.png"
  runManifest
  assert_success
  assert_not_exists "new  lib"
  run body
  assert_line "LIBRARY=new  lib"
}

# --- the lines below -------------------------------------------------

@test "other lines, comments and blanks are copied as written, and PREVIEW lines left out" {
  manifest PREVIEW "# My  notes" "" "  TAG = Dog  " PREVIEW "https://example.com/a  b.jpg#c" \
    "Not A Param=1" "back\\slash.png" "preview=off" "NOTAPARAM=1"
  runManifest
  assert_success
  run sed '1,/^LIBRARY=/d' "$MF.preview"
  assert_output "
# My  notes

  TAG = Dog  
https://example.com/a  b.jpg#c
Not A Param=1
back\\slash.png
NOTAPARAM=1"
}

@test "nothing is expanded after STOPSIL, but is after STOPSIL=off" {
  fillPics
  manifest PREVIEW STOPSIL=off "IMAGEFOLDER=$PICS/day  2" STOPSIL "IMAGEFOLDER=$PICS" \
    PREVIEW "x  y.png"
  runManifest
  assert_success
  run body
  assert_output "LIBRARY=$LIB
STOPSIL=off
## IMAGEFOLDER=$PICS/day  2 (files: 1)
$PICS/day  2/b two.png
STOPSIL
IMAGEFOLDER=$PICS
PREVIEW
x  y.png"
}

@test "with REMOVE or UNTAG in effect a folder keeps its line and NAME, and isn't listed" {
  local line
  fillPics
  for line in REMOVE "UNTAG=Big  Dog"; do
    ## Set above PREVIEW, then below it
    manifest "$line" PREVIEW "NAME=My duck" "IMAGEFOLDER=$PICS"
    runManifest
    assert_failure
    assert_output --partial "[FOLDERFAIL] $PICS: ${line%%=*} is set"
    refute_output --partial "failed:"
    run body
    assert_line --partial "# FOLDERFAIL: $PICS: ${line%%=*} is set"
    assert_output --partial "NAME=My duck"$'\n'"IMAGEFOLDER=$PICS"
    refute_output --partial ".png"
    manifest PREVIEW "$line" "IMAGEFOLDER=$PICS"
    runManifest
    assert_failure
    run body
    assert_line "IMAGEFOLDER=$PICS"
    refute_output --partial ".png"
  done
  ## Turned off below, the folder is listed again
  manifest REMOVE UNTAG=Dog PREVIEW REMOVE=off UNTAG= "IMAGEFOLDER=$PICS"
  runManifest
  assert_success
  run body
  assert_line "$PICS/a  one.png"
}

# bats test_tags=REQ-11
@test "REMOVE and SOURCESTO in effect are carried into a preview, as is clearing it" {
  local hash=0123456789abcdef0123456789abcdef01234567
  manifest REMOVE SOURCESTO=106b9886c90 PREVIEW "$hash" SOURCESTO= REMOVE=off
  runManifest
  assert_success
  run body
  assert_output --partial "REMOVE=on
SOURCESTO=106b9886c90
$hash
SOURCESTO=
REMOVE=off"
}

@test "a folder not found, refused or not given keeps its line after the reason" {
  mkdir "empty  one"
  manifest PREVIEW "IMAGEFOLDER=no  such" "FILEFOLDER=empty  one" "VIDEOFOLDER=$LIB" \
    "FILEFOLDER="
  runManifest
  assert_failure
  assert_not_exists "$MF.err"
  run body
  assert_line --partial "# NOFILE: Folder not found: "
  assert_line "IMAGEFOLDER=no  such"
  assert_line --partial "# FOLDERFAIL: empty  one: nothing to load"
  assert_line "FILEFOLDER=empty  one"
  assert_line "VIDEOFOLDER=$LIB"
  assert_line --partial "# FILEFOLDER needs a folder"
  assert_line "FILEFOLDER="
}

@test "files found but not loaded are comments by reason, with ~/ kept" {
  local dir="$HOME/My  Vacation"
  mkdir -p "$dir/sub  a" "$dir/old lib/images" "$dir/old lib/tags"
  makeStill "$dir/1  a.png" 1
  cp "$PROJECT_ROOT/test/data/images/animated.gif" "$dir/ferris  wheel.gif"
  makeClip flac "$dir/sub  a/song  b.flac"
  printf 'text' > "$dir/notes  c.txt"
  printf '<svg xmlns="http://www.w3.org/2000/svg" width="9" height="9"/>\n' > "$dir/logo  d.svg"
  cp "$dir/1  a.png" "$dir/line"$'\n'"break.png"
  ln -s "$PICS" "$dir/link  e"
  touch "$dir/.hidden"
  # shellcheck disable=SC2088  # SIL expands it
  manifest PREVIEW "IMAGEFOLDER=~/My  Vacation" "x.png"
  runManifest
  assert_success
  run body
  assert_output "LIBRARY=$LIB
## IMAGEFOLDER=~/My  Vacation (files: 1)
~/My  Vacation/1  a.png
## Ignored during IMAGEFOLDER processing (format not supported):
# ~/My  Vacation/logo  d.svg
## Ignored during IMAGEFOLDER processing (not media):
# ~/My  Vacation/notes  c.txt
## Ignored during IMAGEFOLDER processing (not still images):
# ~/My  Vacation/ferris  wheel.gif
# ~/My  Vacation/sub  a/song  b.flac
## Ignored during IMAGEFOLDER processing (a manifest can't hold the path):
# ~/My  Vacation/line break.png
## Ignored during IMAGEFOLDER processing (a SIL library):
# ~/My  Vacation/old lib
## Ignored during IMAGEFOLDER processing (a link to a folder):
# ~/My  Vacation/link  e
x.png"
}

@test "a file or folder that can't be read is a comment, and the exit status 1" {
  (( EUID )) || skip "root can read any file"
  fillPics
  cp "$PICS/a  one.png" "$PICS/shut  file.png"
  mkdir "$PICS/shut  folder"
  chmod 000 "$PICS/shut  file.png" "$PICS/shut  folder"
  manifest PREVIEW "IMAGEFOLDER=$PICS"
  runManifest
  assert_failure
  run body
  assert_line "$PICS/a  one.png"
  assert_line "## Ignored during IMAGEFOLDER processing (can't be read):"
  assert_line "# $PICS/shut  file.png"
  assert_line "# $PICS/shut  folder"
}

# --- running the preview ---------------------------------------------

# bats test_tags=REQ-03,REQ-16
@test "the preview runs as its header says, loading what the manifest would have" {
  local command
  mkdir -p "$HOME/My  Vacation/day  2"
  makeStill "$HOME/My  Vacation/a  one.png" 1
  makeStill "$HOME/My  Vacation/day  2/b two.png" 2
  makeStill "third  one.png" 3
  MF="$TEST_SANDBOX/it's  my list.txt"
  # shellcheck disable=SC2088  # SIL expands it
  manifest TAG=Sky PREVIEW '"Sun set"' "FILEFOLDER=~/My  Vacation" "third  one.png"
  runManifest
  assert_success
  assert_equal "$(stored)" 0
  command="$(sed -n 's/^#   mv/mv/p' "$MF.preview")"
  PATH="$PROJECT_ROOT:$PATH"
  run bash -c "$command"
  assert_success
  assert_output --partial "Done: 3 ADDED"
  assert_not_exists "$MF.preview"
  assert_equal "$(find "$LIB/tags/Sky" -type l -name 'Sun set~*' | wc -l)" 2
  assert_equal "$(find "$LIB/tags/Sky" -type l | wc -l)" 3
}

@test "a manifest reached by a link has its preview beside the real one, so paths work" {
  fillPics
  mkdir "far  away"
  manifest PREVIEW "My  Pics/a  one.png"
  ln -s "$MF" "far  away/link.txt"
  run "$PROJECT_ROOT/sil" "LIBRARY=$LIB" "far  away/link.txt"
  assert_success
  assert_exists "$MF.preview"
  assert_not_exists "far  away/link.txt.preview"
}

# --- a whole manifest, from the command line --------------------------

@test "PREVIEW with a manifest previews all of it, carrying the settings given" {
  fillPics
  manifest "# My  notes" TAG=Dog PREVIEW '"Sun  set"' "IMAGEFOLDER=My  Pics" "LINK=A -> B" \
    SHRINK=50kb SHRINK= "x  y.png"
  run --separate-stderr "$PROJECT_ROOT/sil" "LIBRARY=my  lib" SHRINK=100kb "TAG=Big  Sky" PREVIEW "$MF"
  assert_success
  assert_output ""
  [[ "$stderr" == *"Nothing in the manifest was carried out"* ]]
  [[ "$stderr" != *"line 0"* ]]
  assert_equal "$(stored)" 0
  assert_not_exists "$LIB/tags/A"
  run body
  assert_output "LIBRARY=$LIB
SHRINK=102400b
TAG=Big  Sky
# My  notes
TAG=Dog
## IMAGEFOLDER=My  Pics (files: 2)
\"Sun  set\"
$PICS/a  one.png
\"Sun  set\"
$PICS/day  2/b two.png
LINK=A -> B
SHRINK=50kb
SHRINK=
# Restored to its value on the command line:
SHRINK=102400b
x  y.png"
}

## The state of every file in the sandbox but previews, to show that nothing
## else was changed. Their folder's own times change with them
otherState() {
  find "$TEST_SANDBOX" ! -name '*.preview' ! -path "$TEST_SANDBOX" -printf '%p %s %T@ %C@\n' | sort
}

@test "PREVIEW previews each manifest given, after listing any folders" {
  local before
  fillPics
  export TMPDIR="$BATS_TEST_TMPDIR/temp  files"
  mkdir -p "$TMPDIR" "far  away"
  manifest "IMAGEFOLDER=My  Pics/day  2"
  ## Relative to its own folder, and one of its folders is missing
  printf '%s\n' "IMAGEFOLDER=../My  Pics" "IMAGEFOLDER=no  such" > "far  away/second  list.TXT"
  before="$(otherState)"
  run --separate-stderr "$PROJECT_ROOT/sil" PREVIEW TAG=Dog "IMAGEFOLDER=My  Pics" \
    "far  away/second  list.TXT" "$MF"
  assert_failure
  assert_output "$PICS/a  one.png
$PICS/day  2/b two.png"
  [[ "$stderr" == *"Preview: "$'\033[1;'"${FgGreen}mfar  away/second  list.TXT.preview"* ]]
  [[ "$stderr" == *"Preview: "$'\033[1;'"${FgGreen}m$MF.preview"* ]]
  ## The folder on the command line isn't a setting, so isn't carried
  run body
  assert_output "TAG=Dog
## IMAGEFOLDER=My  Pics/day  2 (files: 1)
$PICS/day  2/b two.png"
  run cat "far  away/second  list.TXT.preview"
  assert_line "$PICS/a  one.png"
  assert_line "IMAGEFOLDER=no  such"
  run find "$TMPDIR" -mindepth 1
  assert_output ""
  ## The folder holding the second preview has a new time, and only it
  assert_equal "$(otherState | grep -v '/far  away [0-9]')" \
    "$(grep -v '/far  away [0-9]' <<< "$before")"
}

# bats test_tags=REQ-12
@test "PREVIEW with a manifest neither creates a library, nor waits for a locked one" {
  local before
  fillPics
  manifest "IMAGEFOLDER=$PICS" "LIBRARY=other  new" "x  y.png"
  run "$PROJECT_ROOT/sil" "LIBRARY=new  lib" PREVIEW "$MF"
  assert_success
  assert_not_exists "new  lib"
  assert_not_exists "other  new"
  run body
  assert_line --index 0 "LIBRARY=$TEST_SANDBOX/new  lib"
  ## A run would have ignored it, as files came first
  assert_line "# LIBRARY=other  new"
  mkdir -p "$LIB/.tmp"
  exec 8> "$LIB/.tmp/library.lock"
  flock 8
  before="$(find "$LIB" -printf '%p %s %T@ %C@\n' | sort)"
  run "$PROJECT_ROOT/sil" "LIBRARY=$LIB" PREVIEW "$MF"
  exec 8>&-
  assert_success
  assert_equal "$(find "$LIB" -printf '%p %s %T@ %C@\n' | sort)" "$before"
  run body
  assert_line --index 0 "LIBRARY=$LIB"
}

# bats test_tags=REQ-02
@test "LIBRARY is in a whole manifest's preview only if given, but a late LIBRARY line is still checked" {
  fillPics
  printf 'LIBRARY=%s\nSHRINK=1mb\n' "$TEST_SANDBOX/conf  lib" > "$HOME/.sil.conf"
  manifest "IMAGEFOLDER=$PICS/day  2" "LIBRARY=conf  lib" "LIBRARY=other  lib"
  run "$PROJECT_ROOT/sil" PREVIEW "$MF"
  assert_success
  assert_not_exists "conf  lib"
  run body
  assert_output "## IMAGEFOLDER=$PICS/day  2 (files: 1)
$PICS/day  2/b two.png
LIBRARY=conf  lib
# Not used, as LIBRARY must come before the first URI:
# LIBRARY=other  lib"
  ## A manifest inside a library uses that one, whatever is configured
  MF="$LIB/in  coming/list  one.txt"
  mkdir "$LIB/in  coming"
  manifest "IMAGEFOLDER=$PICS/day  2" "LIBRARY=$LIB" "LIBRARY=$TEST_SANDBOX/conf  lib"
  run "$PROJECT_ROOT/sil" PREVIEW "$MF"
  assert_success
  run body
  assert_line "LIBRARY=$LIB"
  assert_line "# LIBRARY=$TEST_SANDBOX/conf  lib"
}

# bats test_tags=REQ-08
@test "PREVIEW with a manifest leaves its earlier logs as they are" {
  manifest "x  y.png"
  printf 'old errors\n' > "$MF.err"
  printf 'old report\n' > "$MF.md"
  run "$PROJECT_ROOT/sil" "LIBRARY=$LIB" PREVIEW "$MF"
  assert_success
  assert_equal "$(cat "$MF.err")" "old errors"
  assert_equal "$(cat "$MF.md")" "old report"
}

# bats test_tags=REQ-16
@test "a NAME given with only manifests to preview is ignored with a warning" {
  manifest "x  y.png"
  run "$PROJECT_ROOT/sil" "LIBRARY=$LIB" "NAME=My  duck" PREVIEW "$MF"
  assert_failure
  assert_output --partial "NAME ignored"
  run body
  assert_output "LIBRARY=$LIB
x  y.png"
}

@test "a manifest that can't be read is reported, and the others are still previewed" {
  (( EUID )) || skip "root can read any file"
  manifest "x  y.png"
  printf 'x\n' > "shut  list.txt"
  chmod 000 "shut  list.txt"
  run "$PROJECT_ROOT/sil" PREVIEW "shut  list.txt" "$MF"
  assert_failure
  assert_output --partial "Manifest not readable: shut  list.txt"
  assert_not_exists "shut  list.txt.preview"
  assert_exists "$MF.preview"
}

@test "the preview of a whole manifest runs, giving what the manifest would have" {
  fillPics
  manifest PREVIEW TAG=Sky '"Sun set"' "IMAGEFOLDER=My  Pics"
  run "$PROJECT_ROOT/sil" "LIBRARY=new  lib" PREVIEW "$MF"
  assert_success
  mv "$MF.preview" "my  review.txt"
  run "$PROJECT_ROOT/sil" "my  review.txt"
  assert_success
  assert_output --partial "Done: 2 ADDED"
  assert_equal "$(find "new  lib/tags/Sky" -type l -name 'Sun set~*' | wc -l)" 2
}
