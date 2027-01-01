#!/usr/bin/env bats
## Tests for src/names.sh (user-set image names)

# Each bats test runs in its own subshell, which is intended, and SIL_*
# parameters are read by the sourced code
# shellcheck disable=SC2030,SC2031,SC2034

load test_helper

setup() {
  setup_sandbox
  myDir="$PROJECT_ROOT"
  source "$PROJECT_ROOT/src/utils.sh"
  srcLib "maintain"
  srcLib "library"
  srcLib "ingest"
  resetParams
  SIL_LIBRARY="$TEST_SANDBOX/lib"
  initLibrary "$SIL_LIBRARY" 2> /dev/null
  DATA="$PROJECT_ROOT/test/data/images"
  ## In hash order: trans (2f4f...) < anim (5a22...) < plasma (85b9...)
  storeImage "$DATA/transparent.png" trans
  storeImage "$DATA/animated.gif" anim
  storeImage "$DATA/plasma.png" plasma
}

teardown() {
  teardown_sandbox
}

## The names of an image's links, one per line, sorted
linkNames() {
  find lib/tags -type l -lname "*/$1.*" -printf '%P\n' | LC_ALL=C sort
}

# --- cleaning names ---------------------------------------------------
# bats file_tags=REQ-16

@test "cleanName keeps letters, digits, space and allowed punctuation" {
  cleanName "Dog in wildflower field" n
  assert_equal "$n" "Dog in wildflower field"
  cleanName "Crème Brûlée, v1.5 + 2=3 @50% ^_^ x-y" n
  assert_equal "$n" "Crème Brûlée, v1.5 + 2=3 @50% ^_^ x-y"
}

@test "cleanName removes disallowed characters with a warning" {
  run cleanName $'Bob\'s "dog" #1 $5 & *(x)`~/\\<>:|?!;[]{}\tend\a' n
  assert_success
  # The tab is whitespace, so becomes a space; the bell is removed
  assert_output --partial "changed to 'Bobs dog 1 5 x end'"
  cleanName 'Ā漢 Dog' n 2> /dev/null
  assert_equal "$n" "Dog"
}

@test "cleanName tidies spaces and leading - and . quietly" {
  run cleanName "  Duck   in  a   Tuxedo  " n
  refute_output --partial "changed"
  cleanName "  Duck   in  a   Tuxedo  " n
  assert_equal "$n" "Duck in a Tuxedo"
  cleanName $'Duck\tin \t a\nTuxedo' n
  assert_equal "$n" "Duck in a Tuxedo"
  cleanName "-.- Hidden" n 2> /dev/null
  assert_equal "$n" "Hidden"
}

@test "cleanName gives an empty name for an empty or blank one" {
  n=x
  cleanName "" n
  assert_equal "$n" ""
  n=x
  cleanName "   " n
  assert_equal "$n" ""
}

@test "cleanName refuses names with nothing allowed in them" {
  run cleanName '"#$&*"' n
  assert_failure
  assert_output --partial "has no characters allowed in names"
}

@test "cleanName refuses Windows device names, whatever their case or suffix" {
  local name
  for name in CON nul Aux.thing com1 LPT9 "PRN .x"; do
    run cleanName "$name" n
    assert_failure
    assert_output --partial "Windows reserves"
  done
  cleanName "Console" n
  assert_equal "$n" "Console"
  cleanName "COM10" n
  assert_equal "$n" "COM10"
}

@test "cleanName refuses a hash-like name, and one too long" {
  run cleanName "$plasma" n
  assert_failure
  assert_output --partial "looks like an image hash"
  cleanName "${plasma:0:39}" n
  assert_equal "$n" "${plasma:0:39}"
  run cleanName "$(printf 'é%.0s' {1..101})" n
  assert_failure 2
  assert_output --partial "longer than 200 bytes (202)"
  cleanName "$(printf 'é%.0s' {1..100})" n
}

# --- the names file ---------------------------------------------------

@test "nameSet records names sorted by hash, under a header" {
  nameSet "$plasma" "Plasma"
  nameSet "$trans" "Clear"
  run nameOf "$plasma"
  assert_output "Plasma"
  run nameOf "$anim"
  assert_failure
  run grep -v '^#' lib/images/names.txt
  assert_output "$trans Clear
$plasma Plasma"
  run head -n 1 lib/images/names.txt
  assert_output --partial "REQ-16"
}

@test "nameSet with an empty name clears it" {
  nameSet "$plasma" "Plasma"
  nameSet "$plasma" ""
  run nameOf "$plasma"
  assert_failure
  run grep -c "$plasma" lib/images/names.txt
  assert_output 0
}

@test "the last of an image's repeated lines counts" {
  nameSet "$plasma" "First"
  printf '%s Second\n' "$plasma" >> lib/images/names.txt
  run nameOf "$plasma"
  assert_output "Second"
}

## Have namesLoad add a line to the file 'reads' each time it reads the names
## file, in subshells too, rather than finding it unchanged
countNameReads() {
  eval "$(declare -f namesLoad | sed '1s/namesLoad/realNamesLoad/')"
  # shellcheck disable=SC2317
  namesLoad() {
    local was="$_silNamesStamp"
    realNamesLoad
    [[ "$was" == "$_silNamesStamp" ]] || echo read >> reads
  }
  : > reads
}

@test "the names file is read once for many images, and once more per NAME" {
  nameSet "$trans" "Big  Duck" 2> /dev/null
  nameSet "$anim" "Big Dog" 2> /dev/null
  _silNamesStamp=""
  countNameReads
  SIL_CLEANTREE=1
  SIL_TAG="Farm Animal,Farm Animal/Water Bird"
  processURI "$trans" 2> /dev/null
  processURI "$anim" 2> /dev/null
  processURI "$plasma" 2> /dev/null
  assert_equal "$(wc -l < reads)" 1
  assert [ -L "lib/tags/Farm Animal/Water Bird/Big Dog.gif" ]

  nameNextSet "Red Plasma" test
  processURI "$plasma" 2> /dev/null
  processURI "$anim" 2> /dev/null
  assert_equal "$(wc -l < reads)" 2
  assert [ -L "lib/tags/Farm Animal/Water Bird/Red Plasma.png" ]
}

@test "moving a tag's images reads the names file once" {
  nameSet "$trans" "Big Duck" 2> /dev/null
  tagImage "$trans" "Old Tag"
  tagImage "$anim" "Old Tag"
  tagImage "$plasma" "Old Tag"
  _silNamesStamp=""
  countNameReads
  moveTagContents "$(realpath "lib/tags/Old Tag")" "New Tag"
  assert_equal "$(wc -l < reads)" 1
  assert [ -L "lib/tags/New Tag/Big Duck.png" ]
}

@test "namesWrite leaves the link names it changed ready to use" {
  local link
  nameSet "$trans" "Duck"
  nameLinkLoaded "$trans.png" link
  assert_equal "$link" "Duck.png"
  nameSet "$anim" "duck"
  nameLinkLoaded "$trans.png" link
  assert_equal "$link" "Duck~1.png"
}

@test "new libraries merge the names file by union; older ones gain it" {
  grep -qx "images/names.txt merge=union" lib/.gitattributes
  grep -v names.txt lib/.gitattributes > x && mv x lib/.gitattributes
  nameSet "$plasma" "Plasma"
  run grep -c "images/names.txt merge=union" lib/.gitattributes
  assert_output 1
}

# --- link names -------------------------------------------------------

@test "naming an image renames all its links, date and Untagged included" {
  tagImage "$plasma" Animal/Dog
  dateTagImage "$plasma"
  markUntagged "$anim"
  nameSet "$plasma" "Rex"
  nameSet "$anim" "Spinner"
  run linkNames "$plasma"
  assert_line "Animal/Dog/Rex.png"
  assert_line --regexp "^Date/.*/Rex\.png$"
  assert_equal "${#lines[@]}" 2
  assert_link_exists lib/tags/Untagged/Spinner.gif
  run readlink lib/tags/Animal/Dog/Rex.png
  assert_output "../../../images/${plasma:0:2}/$plasma.png"
}

@test "a named image is tagged under its name" {
  nameSet "$plasma" "Rex"
  tagImage "$plasma" Pets
  assert_link_exists lib/tags/Pets/Rex.png
  tagImage "$plasma" Pets
  run linkNames "$plasma"
  assert_output "Pets/Rex.png"
}

@test "clearing a name gives the links their hash name again" {
  tagImage "$plasma" Pets
  nameSet "$plasma" "Rex"
  nameSet "$plasma" ""
  assert_link_exists "lib/tags/Pets/$plasma.png"
  assert_link_not_exists lib/tags/Pets/Rex.png
}

@test "shared names are numbered by hash order, in every tag" {
  tagImage "$plasma" Toys
  tagImage "$anim" Birds
  tagImage "$trans" Birds
  nameSet "$plasma" "Duck"
  nameSet "$anim" "Duck"
  nameSet "$trans" "duck"
  assert_link_exists "lib/tags/Birds/duck~1.png"
  assert_link_exists "lib/tags/Birds/Duck~2.gif"
  assert_link_exists "lib/tags/Toys/Duck~3.png"
  run readlink "lib/tags/Toys/Duck~3.png"
  assert_output --partial "$plasma.png"
}

@test "a name no longer shared loses its number; others are renumbered" {
  tagImage "$plasma" Toys
  tagImage "$anim" Birds
  tagImage "$trans" Birds
  nameSet "$plasma" "Duck"
  nameSet "$anim" "Duck"
  nameSet "$trans" "Duck"
  nameSet "$anim" ""
  assert_link_exists "lib/tags/Birds/Duck~1.png"
  assert_link_exists "lib/tags/Birds/$anim.gif"
  assert_link_exists "lib/tags/Toys/Duck~2.png"
  nameSet "$trans" "Goose"
  assert_link_exists lib/tags/Toys/Duck.png
  assert_link_exists lib/tags/Birds/Goose.png
}

@test "images swapping numbers in one folder keep their own links" {
  tagImage "$anim" Birds
  tagImage "$plasma" Birds
  nameSet "$anim" "Duck"
  nameSet "$plasma" "Duck"
  ## trans sorts first, so takes ~1 and pushes anim to ~2, plasma to ~3
  tagImage "$trans" Birds
  nameSet "$trans" "Duck"
  run readlink "lib/tags/Birds/Duck~1.png"
  assert_output --partial "$trans.png"
  run readlink "lib/tags/Birds/Duck~2.gif"
  assert_output --partial "$anim.gif"
  run readlink "lib/tags/Birds/Duck~3.png"
  assert_output --partial "$plasma.png"
  run find lib/tags -name '.sil-name.*'
  assert_output ""
}

@test "removing an image removes its name and renumbers the rest" {
  tagImage "$plasma" Toys
  tagImage "$anim" Birds
  nameSet "$plasma" "Duck"
  nameSet "$anim" "Duck"
  removeImage "$anim"
  run nameOf "$anim"
  assert_failure
  assert_link_exists lib/tags/Toys/Duck.png
}

# --- CHECK and REBUILD ------------------------------------------------

@test "CHECK reports misnamed links; REBUILD renames them" {
  tagImage "$plasma" Pets
  nameSet "$plasma" "Rex"
  mv lib/tags/Pets/Rex.png lib/tags/Pets/Wrong.png
  run libraryCheck
  assert_failure
  assert_output --partial "1 tag link isn't named after its image's name"
  assert_output --partial "tags/Pets/Wrong.png"
  run libraryRebuild
  assert_output --partial "Renamed 1 tag link"
  assert_link_exists lib/tags/Pets/Rex.png
}

@test "REBUILD finishes renames left aside by an interruption" {
  tagImage "$plasma" Pets
  nameSet "$plasma" "Rex"
  mv lib/tags/Pets/Rex.png "lib/tags/Pets/.sil-name.$plasma.png"
  libraryRebuild 2> /dev/null
  assert_link_exists lib/tags/Pets/Rex.png
}

@test "CHECK reports bad names lines; REBUILD drops names of missing images" {
  nameSet "$plasma" "Rex"
  {
    printf 'not a line\n'
    printf '%s Ghost\n' 0123456789abcdef0123456789abcdef01234567
    printf '%s Rex Two\n' "$plasma"
    printf '%s Bad*Name\n' "$anim"
  } >> lib/images/names.txt
  run libraryCheck
  assert_failure
  assert_output --partial "Malformed names line"
  assert_output --partial "Name recorded for an image that isn't stored"
  assert_output --partial "Image named more than once"
  assert_output --partial "characters not allowed in names"
  libraryRebuild 2> /dev/null
  run grep -v '^#' lib/images/names.txt
  assert_output "$anim Bad*Name
$plasma Rex Two"
}

@test "REBUILD moves a name to an edited image's new hash" {
  local file="lib/images/${plasma:0:2}/$plasma.png" new
  tagImage "$plasma" Pets
  nameSet "$plasma" "Rex"
  convert "$file" -rotate 180 "$file"
  new="$(sha1sum "$file" | cut -c1-40)"
  libraryRebuild 2> /dev/null
  run nameOf "$new"
  assert_output "Rex"
  run readlink lib/tags/Pets/Rex.png
  assert_output "../../images/${new:0:2}/$new.png"
  run libraryCheck
  assert_success
}

@test "namesSetAll gives, changes and clears names together, renumbering those shared" {
  local -A give
  tagImage "$trans" Pets
  tagImage "$anim" Pets
  tagImage "$plasma" Pets
  nameSet "$trans" "Duck"
  nameSet "$anim" "Duck"
  nameSet "$plasma" "Rex"
  give=([$trans]="@" [$plasma]="duck")
  namesSetAll give
  run linkNames "$trans"
  assert_line "Pets/@.png"
  run linkNames "$anim"
  assert_line "Pets/Duck~1.gif"
  run linkNames "$plasma"
  assert_line "Pets/duck~2.png"
  give=([$plasma]="")
  namesSetAll give
  run linkNames "$plasma"
  assert_line "Pets/$plasma.png"
  run linkNames "$anim"
  assert_line "Pets/Duck.gif"
  run misnamedTagLinks
  assert_output ""
}

@test "namesSetAll interrupted once the file is written still renumbers the old sharers when repeated" {
  local -A give
  tagImage "$trans" "Big Pets"
  tagImage "$anim" "Big Pets"
  nameSet "$trans" "Big Duck"
  nameSet "$anim" "Big Duck"
  give=([$trans]="Rex")
  ## Ends before any link is renamed, as Ctrl-C would
  eval "realRelink() $(declare -f nameRelinkImages | tail -n +2)"
  # shellcheck disable=SC2317 # called by the code under test
  nameRelinkImages() { exit 130; }
  ( trap 'nameRelinkImages() { realRelink "$@"; }; namesSetAll give' EXIT
    namesSetAll give ) || :
  run linkNames "$anim"
  assert_line "Big Pets/Big Duck.gif"
  run linkNames "$trans"
  assert_line "Big Pets/Rex.png"
}

@test "namesRehash keeps a name the new hash already has" {
  nameSet "$plasma" "Old"
  nameSet "$anim" "Kept"
  printf '%s %s\n' "$plasma" "$anim" > map
  namesRehash map
  run nameOf "$anim"
  assert_output "Kept"
  run nameOf "$plasma"
  assert_failure
}

# --- NAME, through processURI -----------------------------------------
# Spaces everywhere: in the library's folder, the image's folder and file
# name, tags and names

## Use a new, empty library in a folder with spaces, with images to add
## in another
spacedLibrary() {
  SIL_LIBRARY="$TEST_SANDBOX/my lib"
  initLibrary "$SIL_LIBRARY" 2> /dev/null
  mkdir -p "my pics"
  cp "$DATA/plasma.png" "my pics/Dog photo.png"
  cp "$DATA/animated.gif" "my pics/Spinning  thing.gif"
}

@test "quotedNameLine reads a line in either kind of quotes, and nothing else" {
  quotedNameLine '"Duck in a Tuxedo"' v
  assert_equal "$v" "Duck in a Tuxedo"
  quotedNameLine "'Christmas in Norway'" v
  assert_equal "$v" "Christmas in Norway"
  quotedNameLine '""' v
  assert_equal "$v" ""
  run quotedNameLine "\"Mixed'" v
  assert_failure
  run quotedNameLine '"' v
  assert_failure
  run quotedNameLine 'https://example.com/"a".png' v
  assert_failure
}

@test "a new image found by a path with spaces is named, links and all" {
  spacedLibrary
  SIL_TAG="Animal/Big Dog"
  nameNextSet "  Rex   the Dog " "test" 2> /dev/null
  run processURI "my pics/Dog photo.png"
  assert_success
  assert_output --partial "Named: 'Rex the Dog'"
  refute_output --partial "To be reviewed"
  run find "my lib/tags" -type l -name 'Rex the Dog.png'
  assert_equal "${#lines[@]}" 2
  assert_line "my lib/tags/Animal/Big Dog/Rex the Dog.png"
  [[ -e "my lib/tags/Animal/Big Dog/Rex the Dog.png" ]]
  run nameOf "$plasma"
  assert_output "Rex the Dog"
}

@test "a NAME applies to the next image only" {
  spacedLibrary
  nameNextSet "Rex" "test" 2> /dev/null
  processURI "my pics/Dog photo.png" 2> /dev/null
  processURI "my pics/Spinning  thing.gif" 2> /dev/null
  run nameOf "$anim"
  assert_failure
  assert_link_exists "my lib/tags/Untagged/$anim.gif"
}

@test "a NAME given with a short hash replaces a name without asking" {
  nameSet "$plasma" "Old name"
  nameNextSet "New name" "test" 2> /dev/null
  run processURI "${plasma:0:6}"
  assert_success
  assert_output --partial "[FOUND]"
  assert_output --partial "Named: 'New name' (was 'Old name')"
  refute_output --partial "To be reviewed"
}

@test "a hash in capitals, or whole, selects the image" {
  nameNextSet "Upper" "test" 2> /dev/null
  processURI "${plasma^^}" 2> /dev/null
  run nameOf "$plasma"
  assert_output "Upper"
}

@test "an empty NAME with a hash removes the name" {
  tagImage "$plasma" Pets
  nameSet "$plasma" "Rex"
  nameNextSet "" "test" 2> /dev/null
  run processURI "${plasma:0:10}"
  assert_output --partial "Name removed: 'Rex'"
  assert_link_exists "lib/tags/Pets/$plasma.png"
}

@test "an empty NAME for an image without a name still reports where it came from" {
  nameNextSet "" "my list.txt line 7" 2> /dev/null
  run processURI "${plasma:0:10}"
  assert_success
  assert_output --partial "Name cleared: it had none (via line 7)"
}

@test "nameVia shows a manifest's line, or the whole source otherwise" {
  run nameVia "my work/list one.txt line 49"
  assert_output " (via line 49)"
  run nameVia "command line"
  assert_output " (via command line)"
  run nameVia ""
  assert_output ""
}

@test "a NAME is reported only when applied, with where it was given" {
  run nameNextSet "Beach sunset" "list.txt line 51"
  assert_success
  assert_output ""
  ## Again outside run, which keeps nothing it sets
  nameNextSet "Beach sunset" "list.txt line 51"
  run processURI "${plasma:0:10}"
  assert_output --partial "Named: 'Beach sunset' (via line 51)"
}

@test "fewer than 6 hex characters is a path, not a hash" {
  run processURI "${plasma:0:5}"
  assert_failure
  refute_output --partial "[NOHASH]"
  run uriKind "${plasma:0:5}"
  assert_output path
  run uriKind "${plasma:0:6}"
  assert_output hash
}

@test "a hash matching no image, or several, is NOHASH and names nothing" {
  nameNextSet "Ghost" "test" 2> /dev/null
  run processURI "abcdef1"
  assert_failure
  assert_output --partial "[NOHASH] No single image in the library has a hash starting abcdef1"
  [[ ! -f lib/images/names.txt ]]
}

@test "a file named like a hash, where given, is a path" {
  mkdir "base dir"
  cp "$DATA/plasma.png" "base dir/abcdef12"
  run uriKind "abcdef12" "$TEST_SANDBOX/base dir"
  assert_output path
  run uriKind "abcdef12" "$TEST_SANDBOX"
  assert_output hash
  nameNextSet "From file" "test" 2> /dev/null
  run processURI "abcdef12" "$TEST_SANDBOX/base dir"
  assert_output --partial "[DUPE]"
}

@test "a DUPE with no name takes the NAME without asking" {
  spacedLibrary
  processURI "my pics/Dog photo.png" 2> /dev/null
  nameNextSet "Rex" "test" 2> /dev/null
  run processURI "my pics/Dog photo.png"
  assert_output --partial "Named: 'Rex'"
  refute_output --partial "To be reviewed"
}

# bats test_tags=REQ-23
@test "a DUPE bringing a different name keeps its name, and saves the change for review" {
  spacedLibrary
  nameNextSet "Old name" "test" 2> /dev/null
  processURI "my pics/Dog photo.png" 2> /dev/null
  nameNextSet "New name" "my list.txt line 4" 2> /dev/null
  run processURI "my pics/Dog photo.png"
  assert_success
  assert_output --partial "[DUPE]"
  assert_output --partial "Name kept: 'Old name'. To be reviewed: 'New name' (via line 4)"
  run nameOf "$plasma"
  assert_output "Old name"
  run cat "my lib/.tmp/namesToReview.tsv"
  assert_output "$plasma"$'\tNew name\tmy list.txt line 4'
}

@test "a DUPE with the same name, whatever the spaces, has nothing to review" {
  spacedLibrary
  nameNextSet "Rex the Dog" "test" 2> /dev/null
  processURI "my pics/Dog photo.png" 2> /dev/null
  nameNextSet " Rex  the Dog" "test" 2> /dev/null
  run processURI "my pics/Dog photo.png"
  refute_output --partial "To be reviewed"
  assert_output --partial "Name: 'Rex the Dog' (existing exact name)"
}

# bats test_tags=REQ-23
@test "a known source URL bringing an empty NAME saves the removal of its name for review" {
  spacedLibrary
  processURI "my pics/Dog photo.png" 2> /dev/null
  sourceAdd "$plasma" "https://example.com/a b.png"
  nameSet "$plasma" "Rex"
  nameNextSet "" "test" 2> /dev/null
  run processURI "https://example.com/a b.png"
  assert_success
  assert_output --partial "[DUPE]"
  assert_output --partial "Name kept: 'Rex'. To be reviewed: removing it"
  run cat "my lib/.tmp/namesToReview.tsv"
  assert_output "$plasma"$'\t\ttest'
}

@test "NAME is ignored for an image removed, and for one that fails" {
  nameNextSet "Gone" "test" 2> /dev/null
  SIL_REMOVE=1
  run processURI "$plasma"
  assert_output --partial "NAME ignored, as the image is removed"
  SIL_REMOVE=0
  nameNextSet "Never" "test" 2> /dev/null
  run processURI "no such file.png"
  assert_failure
  refute_output --partial "Named"
  ## Taken by the failed image, so not left for the next
  nameNextSet "Never" "test" 2> /dev/null
  processURI "no such file.png" 2> /dev/null || true
  processURI "$anim" 2> /dev/null
  run nameOf "$anim"
  assert_failure
}

@test "a refused NAME leaves nothing waiting; a second NAME replaces the first" {
  run nameNextSet "CON" "list.txt line 3"
  assert_failure
  assert_output --partial "Found in: list.txt line 3"
  nameNextSet "CON" "x" 2> /dev/null || true
  assert_equal "$_silNameNextSet" 0
  nameNextSet "First" "line 1" 2> /dev/null
  run nameNextSet "Second" "line 2"
  assert_output --partial "NAME 'First' (line 1) had no image after it"
  run nameNextDrop "the manifest ended"
  assert_failure
}

# --- HEADLESS ---------------------------------------------------------

# bats test_tags=REQ-23
@test "with HEADLESS, a DUPE bringing a new name keeps its name, as NEEDSANSWER" {
  spacedLibrary
  nameNextSet "Old name" "test" 2> /dev/null
  processURI "my pics/Dog photo.png" 2> /dev/null
  SIL_HEADLESS=1
  nameNextSet "New  name" "test" 2> /dev/null
  status=0
  processURI "my pics/Dog photo.png" 2> err.txt || status=$?
  assert_equal "$status" 1
  run cat err.txt
  assert_output --partial "[DUPE]"
  assert_output --partial "[NEEDSANSWER] ${plasma:0:12} is named 'Old name'; not asked whether to rename it 'New name'"
  run nameOf "$plasma"
  assert_output "Old name"
  ## The DUPE is no longer counted, as the URI failed
  assert_equal "${_silOutcomes[DUPE]:-}" ""
  assert_equal "${_silOutcomes[NEEDSANSWER]}" 1
  assert_equal "${_silOutcomes[ADDED]}" 1
  ## The error log has it, so it isn't saved for review too
  assert_not_exists "my lib/.tmp/namesToReview.tsv"
}
