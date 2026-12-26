#!/usr/bin/env bats
## Tests for src/fields.sh: extracted tag fields (TAG-04), source fields
## (TAG-06), automatic tags (TAG-07) and automatic names (REQ-17)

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
  srcLib "copy"
  resetParams
  SIL_LIBRARY="$TEST_SANDBOX/my lib"
  initLibrary "$SIL_LIBRARY" 2> /dev/null
  DATA="$PROJECT_ROOT/test/data/images"
  storeImage "$DATA/plasma.png" plasma
  mkdir -p "in put"
  cp "$DATA/plasma.png" "in put/Big_Red Dog.png"
  cp "$DATA/transparent.png" "in put/Clear One.png"
}

teardown() {
  teardown_sandbox
}

## Use a field list with an image field read from metadata, and give the
## next file read that metadata (fileMetadata), as no real reader exists
## for images yet. Fields: Maker (Image: make, cammaker), Band (Audio only)
useTestFields() {
  printf 'Image\tMaker\tmake,cammaker\nAudio\tBand\tartist,TPE1\n' > fields.tsv
  printf 'Image\tsoftware,exif.*\n' > ignored.tsv
  _silFieldListFile="$TEST_SANDBOX/fields.tsv"
  _silFieldIgnoreFile="$TEST_SANDBOX/ignored.tsv"
  _silFieldsLoaded=0
  # shellcheck disable=SC2317  # Called by fieldsFor
  fileMetadata() {
    printf '%s\n' "${META:-}"
  }
}

## Fill a text's fields (fieldFillText) as a tag level, and print it
fillOut() {
  local out
  fieldFillText "$1" tag out
  printf '%s\n' "$out"
}

## Run sil in the sandbox's library, without a terminal to ask at
silRun() {
  run "$PROJECT_ROOT/sil" "LIBRARY=$SIL_LIBRARY" HEADLESS "$@"
}

## The tag folders, relative to tags/, sorted, without the date tags
tagDirs() {
  find "$SIL_LIBRARY/tags" -mindepth 1 -type d -printf '%P\n' | grep -v '^Date' | LC_ALL=C sort
}

# --- the lists --------------------------------------------------------
# bats file_tags=TAG-04

@test "the field list and ignore list kept with SIL follow their rules" {
  run fieldListProblems
  assert_success
  assert_output ""
}

@test "fieldListProblems refuses lists that break the rules" {
  printf 'Image\tMaker\tmake\nImage\tmaker\tother\nImage\tMaker\tx\n' > f1.tsv
  printf 'Image\tBase Name\tbn\nPhone\tModel\tmodel\nImage\tTwo  Spaces\ta\n' >> f1.tsv
  printf 'Image\tLens\tlens*\nImage\tKit\tmake\nImage\tShort\nAudio\tSource\tsrc\nAudio\tDir Name\tdn\nAudio\tFolder Name\tfn\n' >> f1.tsv
  printf 'Image\tsoftware*,le*ns\nImage\tlens*\nImage\tMAKE\n' > i1.tsv
  run fieldListProblems f1.tsv i1.tsv
  assert_failure
  assert_line --partial "'maker' is the same field as 'Maker'"
  assert_line --partial "'Maker' already has a row for Image"
  assert_line --partial "'Base Name' is SIL's own field"
  assert_line --partial "'Dir Name' is SIL's own field"
  assert_line --partial "'Folder Name' is SIL's own field"
  assert_line --partial "'Source' is SIL's own field"
  assert_line --partial "context 'Phone' isn't one of"
  assert_line --partial "field 'Two  Spaces' must be letters and digits"
  assert_line --partial "'*' isn't allowed in the field list"
  assert_line --partial "source 'make' already belongs to another field for Image"
  assert_line --partial "f1.tsv line 9: needs three columns"
  assert_line --partial "'*' is only allowed at the end of a name: 'le*ns'"
  assert_line --partial "'make' is both ignored and a source of a field for Image"
  assert_line --partial "starts with the ignored prefix 'lens*'"
}

# --- filling fields ---------------------------------------------------

@test "fieldFillText fills fields among literal text, in any case" {
  _silFieldSource="https://www.example.com/a/Big%20Dog.png"
  fieldsFor "$plasma"
  fieldFillText "Files/x" tag out
  fieldFillText "@domainname - @BASENAME" tag out
  assert_equal "$out" "example_com - Big Dog"
  assert_equal "$_silFieldTemplate" "@domainname - @BASENAME"
}

@test "a fallback takes the first field with a value, then literal text" {
  _silFieldSource="https://example.com/folder/"
  fieldsFor "$plasma"
  fieldFillText "@BaseName|@DomainName" tag out
  assert_equal "$out" "example_com"
  fieldFillText "@BaseName|No name here" tag out
  assert_equal "$out" "No name here"
  _silFieldSource="Big Dog.png"
  fieldsFor "$plasma"
  fieldFillText "@DomainName|@BaseName - x" tag out
  assert_equal "$out" "Big Dog - x"
}

@test "a field with no value gives Unknown <Field>, noted once" {
  _silFieldSource="Big Dog.png"
  fieldsFor "$plasma"
  run fillOut "@DomainName x @DomainName"
  assert_success
  assert_line "Unknown Domain Name x Unknown Domain Name"
  run grep -c "No Domain Name for this file" <<< "$output"
  assert_output 1
}

@test "@ and | out of place are refused, as are unknown fields" {
  _silFieldSource="a.png"
  fieldsFor "$plasma"
  local text rc
  for text in "Mr@Frog" "@" "@@BaseName" "a @ b" "@BaseName@DomainName" "@BaseName|x@y"; do
    rc=0
    fieldFillText "$text" tag out || rc=$?
    assert_equal "$text $rc" "$text 1"
    assert_equal "$_silFieldFault" "'@' is a reserved character for extracted tags"
  done
  for text in "Rock|Pop" "@BaseName|" "|@BaseName" "@BaseName|x|y"; do
    rc=0
    fieldFillText "$text" tag out || rc=$?
    assert_equal "$text $rc" "$text 1"
    assert_equal "$_silFieldFault" "'|' is a reserved character for field fallback"
  done
  ## Every alternative is checked, even after one has a value
  fieldFillText "@BaseName|@Producer" tag out || :
  assert_equal "$_silFieldFault" "unrecognized @Producer tag field"
  assert_equal "$_silFieldUnknown" "Producer"
}

@test "values are cleaned as tags, never splitting a level, with a note" {
  _silFieldSource="https://example.com/x/AC%2FDC%3A%20Live%2C%20Loud%21.png"
  fieldsFor "$plasma"
  run fillOut "@BaseName"
  assert_line "ACDC Live Loud"
  assert_output --partial "[i] Base Name 'AC/DC: Live, Loud!' changed to 'ACDC Live Loud'"
}

@test "a value isn't read again for fields" {
  _silFieldSource="@DomainName.png"
  fieldsFor "$plasma"
  fieldFillText "@BaseName" tag out 2> /dev/null
  assert_equal "$out" "DomainName"
}

@test "metadata fields are read by the field list, first source first" {
  useTestFields
  META=$'cammaker\tSecond\nMake\tFirst Co'
  _silFieldSource="a.png"
  fieldsFor "$plasma"
  fieldFillText "@Maker" tag out
  assert_equal "$out" "First Co"
}

@test "a field for another kind of file is skipped: the tag is left out" {
  useTestFields
  _silFieldSource="a.png"
  fieldsFor "$plasma"
  run fieldFillText "@Band" tag out
  assert_failure 3
  fieldFillText "@Band|@BaseName" tag out
  assert_equal "$out" "a"
}

@test "guidance lists the file's fields, values, missing and unsupported names" {
  useTestFields
  META=$'TPE1\tThe Novas\nsoftware\tGIMP\nexif.Thing\t1\nPX1\tsecret value'
  _silFieldSource="/home/me/Star Boogie.png"
  fieldsFor "$plasma"
  run fieldGuidance TPE1 file
  assert_line "Did you mean @Band?"
  assert_line "Tag fields related to this file:"
  assert_line "* Base Name: Star Boogie"
  assert_line "* Folder Name: me"
  assert_line "* Domain Name: none (a local file)"
  assert_line "* Supported fields not in this file: Maker"
  assert_line "* Unsupported fields in this file: TPE1, PX1"
  refute_output --partial "secret value"
  refute_output --partial "software"
  refute_output --partial "exif"
}

@test "TAG fields are filled for each image; a refused tag is BADTAGFIELD" {
  # bats test_tags=REQ-08
  printf 'TAG=Files/@BaseName, Mr@Frog, Bad/@Producer\n"Named"\n%s\n' "in put/Big_Red Dog.png" > "my list.txt"
  silRun "my list.txt"
  assert_failure
  assert_output --partial "[BADTAGFIELD]"
  run tagDirs
  assert_output "Files
Files/Big_Red Dog"
  assert_file_exists "$SIL_LIBRARY/tags/Files/Big_Red Dog/Named.png"
  run cat "my list.txt.err"
  assert_output --partial "# BADTAGFIELD:"
  assert_output --partial "#   * Base Name: Big_Red Dog"
  assert_output --partial "'Mr@Frog': '@' is a reserved character for extracted tags"
  assert_output --partial "Tag 'Bad/@Producer' not applied: unrecognized @Producer tag field."
  assert_line "in put/Big_Red Dog.png"
}

@test "UNTAG takes fields; a DUPE and a hash are tagged from the stored image" {
  silRun "TAG=Files/@BaseName" "in put/Big_Red Dog.png"
  assert_success
  assert_output --partial "[DUPE]"
  assert_dir_exists "$SIL_LIBRARY/tags/Files/Big_Red Dog"
  ## A hash has no source of its own: the last one recorded is used
  silRun "UNTAG=Files/@BaseName" "$plasma"
  assert_success
  assert_output --partial "Untagged: Files/Big_Red Dog"
}

@test "LINK and REMAP refuse fields" {
  run parseTagPair LINK "A -> @BaseName" s t
  assert_failure
  assert_output --partial "takes no fields"
  run parseTagPair REMAP "A|B -> C" s t
  assert_failure
}

# --- source fields ----------------------------------------------------
# bats file_tags=TAG-06

@test "sourceBaseName takes a local file's or URL's name, without suffix" {
  local src want
  while IFS='|' read -r src want; do
    out=""
    sourceBaseName "$src" out
    assert_equal "$out" "$want"
  done <<'EOF'
~/My Pictures/You're Crazy Dude.png|You're Crazy Dude
file:Big Dog.jpeg|Big Dog
https://example.com/img/You%27re+Crazy+Dude.png?w=600#top|You're Crazy Dude
https://example.com/img/C++%20Notes.png|C   Notes
https://example.com/a.b/archive.tar.gz|archive.tar
.hidden|.hidden
EOF
  run sourceBaseName "https://example.com/folder/" out
  assert_failure
  run sourceBaseName "https://example.com" out
  assert_failure
}

@test "CLEANUNDERSCORE reads underscores as spaces in base names only" {
  SIL_CLEANUNDERSCORE=1
  sourceBaseName "https://example.com/img/You%27re_Crazy_Dude.png" out
  assert_equal "$out" "You're Crazy Dude"
  _silFieldSource="Pat_Benatar_-_Shadows.png"
  fieldsFor "$plasma"
  fieldFillText "Lit_eral @BaseName" tag out 2> /dev/null
  assert_equal "$out" "Lit_eral Pat Benatar - Shadows"
}

@test "sourceDomain gives the host, lower case, without www, port or login" {
  local src want
  while IFS='|' read -r src want; do
    out=""
    sourceDomain "$src" out
    assert_equal "$out" "$want"
  done <<'EOF'
https://media.example.com/blah/q63afaf.jpg|media_example_com
https://www.Example.COM:8080/a.jpg|example_com
http://user:p@ss@www.example.com/a.jpg|example_com
https://example.com?x=1|example_com
EOF
  run sourceDomain "file:a.png" out
  assert_failure
}

@test "a base name a name would refuse has none" {
  _silFieldSource="0123456789abcdef0123456789abcdef01234567.png"
  fieldsFor "$plasma"
  fieldFillText "@BaseName" tag out 2> /dev/null
  assert_equal "$out" "Unknown Base Name"
}

@test "sourceFolderName takes only the folder holding a local file" {
  local src want
  while IFS='|' read -r src want; do
    out=""
    sourceFolderName "$src" out
    assert_equal "$out" "$want"
  done <<'EOF'
/home/me/My  Photos/Rome 2.0/a.jpg|Rome 2.0
/home/me/Big_Red/a.jpg|Big_Red
/Top/a.jpg|Top
/home/me/Trip//a.jpg|Trip
EOF
  for src in /a.jpg //a.jpg "file:a.jpg" "https://example.com/Rome/a.jpg" "file:///Rome/a.jpg" ""; do
    run sourceFolderName "$src" out
    assert_failure
  done
  SIL_CLEANUNDERSCORE=1
  sourceFolderName "/home/me/Big_Red/a.jpg" out
  assert_equal "$out" "Big Red"
}

@test "a folder reached by '..' after a link to a folder has its real name" {
  mkdir -p "Real One/below" "links here"
  ln -s "../Real One/below" "links here/in"
  cp "$DATA/transparent.png" "Real One/x.png"
  silRun "TAG=In/@FolderName" "links here/in/../x.png"
  assert_success
  assert_output --partial "Tagged: In/Real One"
}

@test "@FolderName, in any case or as @DirName, is cleaned as @BaseName is" {
  _silFieldSource="/home/me/Rome: Day 2.0!/a.png"
  fieldsFor "$plasma"
  for text in @FolderName @foldername @DirName @DIRNAME; do
    fieldFillText "$text" tag out 2> /dev/null
    assert_equal "$out" "Rome Day 20"
  done
  fieldFillText "@DirName" name out 2> /dev/null
  assert_equal "$out" "Rome Day 2.0"

  ## None: a folder name that a name can't be, a URL, and a file in '/'
  for _silFieldSource in "/x/CON/a.png" "https://example.com/Rome/a.png" "/a.png"; do
    fieldsFor "$plasma"
    fieldFillText "Trips - @DirName" tag out 2> /dev/null
    assert_equal "$out" "Trips - Unknown Folder Name"
    fieldFillText "@DirName|Elsewhere" tag out 2> /dev/null
    assert_equal "$out" "Elsewhere"
  done
}

@test "@FolderName of a relative path is its folder, or the current one" {
  silRun "TAG=In/@FolderName" "in put/Clear One.png"
  assert_success
  assert_output --partial "Tagged: In/in put"
  cd "in put"
  silRun "TAG=Here/@DirName" "Clear One.png"
  assert_success
  assert_output --partial "[DUPE]"
  assert_output --partial "Tagged: Here/in put"
}

@test "@FolderName in a manifest is from the manifest's folder, not the current one" {
  mkdir -p "My Trips"
  cp "$DATA/transparent.png" "My Trips/one.png"
  printf 'TAG=In/@FolderName\none.png\n' > "My Trips/list.txt"
  silRun "My Trips/list.txt"
  assert_success
  assert_output --partial "Tagged: In/My Trips"
}

@test "a stored file's @FolderName is from its latest recorded path, and none without it" {
  mkdir -p "Rome" "Oslo"
  cp "$DATA/transparent.png" "Rome/a b.png"
  cp "$DATA/transparent.png" "Oslo/a b.png"
  silRun "Rome/a b.png" "Oslo/a b.png"
  assert_success
  local hash
  hash="$(sed -n 's/^\([0-9a-f]*\) .*Rome.*/\1/p' "$SIL_LIBRARY/images/localSources.txt")"
  silRun "TAG=In/@FolderName" "$hash"
  assert_success
  assert_output --partial "Tagged: In/Oslo"

  ## A path of another name isn't that source's
  sourceRecord "$hash" "file:other.png"
  run latestSource "$hash"
  assert_output "file:other.png"
  ## A URL recorded later is the source, and has no folder
  sourceRecord "$hash" "https://example.com/Bergen/a%20b.png"
  run latestSource "$hash"
  assert_output "https://example.com/Bergen/a%20b.png"

  ## As in a clone of the library
  rm "$SIL_LIBRARY/images/localSources.txt"
  sourceRecord "$hash" "file:last.png"
  silRun "TAG=Clone/@FolderName, Bad/@Nope" "$hash"
  assert_failure
  assert_output --partial "Tagged: Clone/Unknown Folder Name"
  assert_output --partial "* Folder Name: none (the file's full path isn't recorded)"
}

@test "the same file under one source name is read again when its path changes" {
  sourceRecord "$plasma" "file:a.png"
  localSourceRecord "$plasma" "/x/Rome/a.png"
  _silFieldSource=""
  fieldsFor "$plasma"
  fieldFillText "@FolderName" tag out
  assert_equal "$out" "Rome"
  localSourceRecord "$plasma" "/x/Oslo/a.png"
  fieldsFor "$plasma"
  fieldFillText "@FolderName" tag out
  assert_equal "$out" "Oslo"
}

# --- automatic tags ---------------------------------------------------
# bats file_tags=TAG-07

@test "AUTOTAG tags new images, alongside TAG, but not a DUPE" {
  silRun "AUTOTAG=Auto/@BaseName" "TAG=Typed" "in put/Clear One.png"
  assert_success
  assert_output --partial "Tagged: Typed, Auto/Clear One"
  refute_output --partial "Untagged"
  silRun "AUTOTAG=Again/@BaseName" "in put/Big_Red Dog.png"
  assert_output --partial "[DUPE]"
  assert_dir_not_exists "$SIL_LIBRARY/tags/Again"
}

@test "IMAGEAUTOTAG takes the place of AUTOTAG for images; empty hands back" {
  silRun "AUTOTAG=General" "IMAGEAUTOTAG=Pictures" "in put/Clear One.png"
  assert_output --partial "Tagged: Pictures"
  refute_output --partial "Tagged: General"
  run autoFieldParam Image TAG
  assert_failure
  SIL_AUTOTAG=a SIL_IMAGEAUTOTAG=b SIL_AUDIOAUTOTAG=c
  assert_equal "$(autoFieldParam Image TAG)" IMAGEAUTOTAG
  assert_equal "$(autoFieldParam Video TAG)" IMAGEAUTOTAG
  assert_equal "$(autoFieldParam Audio TAG)" AUDIOAUTOTAG
  SIL_IMAGEAUTOTAG="" SIL_AUDIOAUTOTAG=""
  assert_equal "$(autoFieldParam Image TAG)" AUTOTAG
  assert_equal "$(autoFieldParam Audio TAG)" AUTOTAG
}

@test "automatic tags can be set in sil.conf, warned about once" {
  printf 'AUTOTAG=Fun!/@BaseName\n' >> "$SIL_LIBRARY/sil.conf"
  silRun "in put/Clear One.png"
  assert_success
  assert_output --partial "Tagged: Fun/Clear One"
  run grep -c "renamed to 'Fun/@BaseName'" <<< "$output"
  assert_output 1
}

@test "an automatic tag field that doesn't apply leaves the tag out quietly" {
  useTestFields
  SIL_AUTOTAG="Bands/@Band,Files/@Band|@BaseName"
  _silFieldSource="in put/Clear One.png"
  ingestFile "in put/Clear One.png" "in put/Clear One.png"
  run applyTags "$_silOutcomeHash" new
  assert_success
  assert_output --partial "Tagged: Files/Clear One"
  refute_output --partial "Bands"
  refute_output --partial "left out"
}

@test "automatic tags refused for every file halt where they are set" {
  silRun "AUTOTAG=Pics/@Artst" "in put/Clear One.png"
  assert_failure
  assert_output --partial "[!] AUTOTAG 'Pics/@Artst': unrecognized @Artst tag field"
  assert_output --partial "Supported fields: Album, Album Artist, Artist, Base Name, Composer,"
  assert_output --partial "Folder Name,"
  refute_output --partial "Dir Name"
  assert_output --partial "Set in: command line"
  assert_output --partial "SIL stopped: an automatic tag applies to every file that follows"
  refute_output --partial "[ADDED]"
  local bad
  for bad in "Date/x" "Untagged" "Mr@Frog" "Rock|Pop" "a/!!/b"; do
    silRun "IMAGEAUTOTAG=$bad" "in put/Clear One.png"
    assert_failure
    assert_output --partial "SIL stopped"
  done
}

@test "a halt in a manifest writes the logs, with the message as comments" {
  printf 'TAG=t\nIMAGEAUTOTAG=x/@Nope\n%s\n' "in put/Clear One.png" > "my list.txt"
  silRun "my list.txt"
  assert_failure
  run cat "my list.txt.err"
  assert_output --partial "# Stopped: IMAGEAUTOTAG 'x/@Nope': unrecognized @Nope tag field"
  assert_output --partial "#   Supported fields: Album, Album Artist, Artist, Base Name, Composer, Disc,"
  assert_output --partial "#   Set in: my list.txt line 2"
}

@test "the error log keeps the automatic settings for a retry" {
  # bats test_tags=REQ-08
  printf 'AUTOTAG=Auto/@BaseName\nAUTOTITLE=@BaseName\nmissing one.png\n' > "my list.txt"
  silRun "my list.txt"
  run cat "my list.txt.err"
  assert_line "AUTOTAG=Auto/@BaseName"
  assert_line "AUTOTITLE=@BaseName"
}

@test "a copy newly stored in the target gets the target's automatic tags and name" {
  # bats test_tags=REQ-14,REQ-17
  sourceAdd "$plasma" "https://example.com/pics/Red Plasma.png"
  initLibrary "$TEST_SANDBOX/other lib" 2> /dev/null
  printf 'AUTOTAG=From/@DomainName\nAUTOTITLE=@BaseName\n' >> "$TEST_SANDBOX/other lib/sil.conf"
  printf 'COPY %s -> %s\n%s\n' "$SIL_LIBRARY" "$TEST_SANDBOX/other lib" "$plasma" > "my list.txt"
  silRun "my list.txt"
  assert_success
  assert_file_exists "$TEST_SANDBOX/other lib/tags/From/example_com/Red Plasma.png"
}

# --- automatic names --------------------------------------------------
# bats file_tags=REQ-17

@test "AUTOTITLE names new images from their fields, cleaned as names" {
  silRun "AUTOTITLE=@BaseName, take 2.0!" "in put/Clear One.png"
  assert_success
  assert_output --partial "Named: 'Clear One, take 2.0' (AUTOTITLE)"
  run cat "$SIL_LIBRARY/images/names.txt"
  assert_output --partial "Clear One, take 2.0"
}

@test "a NAME is used instead of the automatic name; a DUPE gets none" {
  silRun "AUTOTITLE=@BaseName" "NAME=Chosen" "in put/Clear One.png"
  assert_output --partial "Named: 'Chosen'"
  refute_output --partial "(AUTOTITLE)"
  silRun "AUTOTITLE=@BaseName" "in put/Big_Red Dog.png"
  assert_output --partial "[DUPE]"
  refute_output --partial "Named:"
}

@test "IMAGEAUTOTITLE takes the place of AUTOTITLE for images" {
  silRun "AUTOTITLE=General" "IMAGEAUTOTITLE=Picture @BaseName" "in put/Clear One.png"
  assert_output --partial "Named: 'Picture Clear One' (IMAGEAUTOTITLE)"
}

@test "a base name REQ-16 refuses gives Unknown Base Name, numbered when shared" {
  cp "$DATA/transparent.png" "in put/CON.png"
  cp "$DATA/animated.gif" "in put/0123456789abcdef0123456789abcdef01234567.gif"
  silRun "AUTOTITLE=@BaseName" "in put/CON.png" "in put/0123456789abcdef0123456789abcdef01234567.gif"
  assert_success
  run find "$SIL_LIBRARY/tags/Untagged" -printf '%f\n'
  assert_line "Unknown Base Name~1.png"
  assert_line "Unknown Base Name~2.gif"
}

@test "a filled name REQ-16 refuses is noted and not given" {
  _silFieldSource="https://example.com/x/LPT1.png"
  run applyAutoName "$plasma"
  assert_success
  assert_output ""
  SIL_AUTOTITLE="@DomainName"
  _silFieldSource="https://con/x.png"
  run applyAutoName "$plasma"
  assert_output --partial "[i] Not named: 'con' isn't allowed as a name (REQ-16)"
  run nameOf "$plasma"
  assert_failure
}

@test "automatic names refused for every file halt where they are set" {
  local bad
  for bad in "CON" "!!!" "@Nope" "@BaseName|a|b" "Mr@Frog"; do
    silRun "AUTOTITLE=$bad" "in put/Clear One.png"
    assert_failure
    assert_output --partial "SIL stopped: an automatic name applies to every file that follows"
  done
  silRun "AUTOTITLE=CON" "in put/Clear One.png"
  assert_output --partial "Windows reserves the name 'CON'"
  silRun "AUTOTITLE=Live! @BaseName" "in put/Clear One.png"
  assert_success
  assert_output --partial "[!] AUTOTITLE: literal text in 'Live! @BaseName' changed: 'Live @BaseName'"
  assert_output --partial "Named: 'Live Clear One'"
}

# --- NFC --------------------------------------------------------------
# bats file_tags=REQ-16,TAG-03

@test "decomposed letters give the same name, tag and value as composed ones" {
  local decomposed composed
  decomposed="$(printf 'Bin\x61\xcc\x88rpilot')"
  composed="Binärpilot"
  cleanName "$decomposed" out
  assert_equal "$out" "$composed"
  run parseTags "Music/$decomposed"
  assert_output "Music/$composed"
  refute_output --partial "renamed"
  _silFieldSource="https://example.com/$decomposed.png"
  fieldsFor "$plasma"
  run fillOut "@BaseName"
  assert_output "$composed"
}

@test "nfcText leaves ASCII alone, and hands back invalid UTF-8 unchanged" {
  nfcText "plain text" out
  assert_equal "$out" "plain text"
  ## Bounded, as NFC of invalid UTF-8 once ran away with memory
  # shellcheck disable=SC2016  # Expanded by the inner shell
  run timeout 10 bash -c 'ulimit -v 1000000; source "$0/src/utils.sh"; myDir="$0"; srcLib names; nfcText "$(printf "bad\xffbyte \x61\xcc\x88")" out; printf "%s" "$out" | od -An -tx1' "$PROJECT_ROOT"
  assert_success
  assert_output --partial "62 61 64 ff 62 79 74 65 20 61 cc 88"
}
