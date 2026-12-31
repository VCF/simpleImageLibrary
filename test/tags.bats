#!/usr/bin/env bats
## Tests for src/tags.sh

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
  srcLib "tags"
  srcLib "library"
  SIL_LIBRARY="$TEST_SANDBOX/lib"
  initLibrary "$SIL_LIBRARY" 2> /dev/null
  storeImage "$PROJECT_ROOT/test/data/images/plasma.png" hash
}

teardown() {
  teardown_sandbox
}

# bats file_tags=TAG-01
@test "parseTags splits on commas and nests on / or :" {
  run parseTags " Humor , Animal:Mammal/ Dog ,,Meme/ "
  assert_success
  assert_output "Humor
Animal/Mammal/Dog
Meme"
}

@test "parseTags refuses . and .. levels" {
  run parseTags "ok,../../etc,a/./b"
  assert_failure
  assert_line --index 0 "ok"
  assert_output --partial "Tag '../../etc' ignored: '..' has no characters allowed"
  assert_output --partial "Tag 'a/./b' ignored"
  # The whole tag is dropped, not just its bad levels
  refute_line "etc"
  refute_line "a/b"
}

# bats test_tags=TAG-03
@test "parseTags keeps letters, digits, space, _ and -, renaming others" {
  run parseTags "Fun!, Café Crème/Ñandú, snake_case-x, v1.5 , Ā漢x"
  assert_success
  assert_line "Fun"
  assert_line "Café Crème/Ñandú"
  assert_line "snake_case-x"
  assert_line "v15"
  assert_line "x"
  assert_output --partial "[!] Tag 'Fun!' renamed to 'Fun'"
  assert_output --partial "[!] Tag 'v1.5' renamed to 'v15'"
  refute_output --partial "renamed to 'Café"
  refute_output --partial "renamed to 'snake"
}

# bats test_tags=TAG-03
@test "parseTags squeezes whitespace in a level quietly" {
  run parseTags $'Big  red  thing, Animal/ Big\t\tDog , a ! b'
  assert_success
  assert_line "Big red thing"
  assert_line "Animal/Big Dog"
  # Removing a character leaves no run of spaces
  assert_line "a b"
  refute_output --partial "renamed to 'Big"
  assert_output --partial "[!] Tag 'a ! b' renamed to 'a b'"
}

# bats test_tags=TAG-03
@test "a tag folder with a run of spaces is reused, not duplicated" {
  mkdir -p "lib/tags/Big  red  thing"
  tagImage "$hash" "Big red thing/Small"
  assert_link_exists "lib/tags/Big  red  thing/Small/$hash.png"
  run find lib/tags -mindepth 1 -maxdepth 1 -name 'Big*'
  assert_output "lib/tags/Big  red  thing"
}

# bats test_tags=TAG-03
@test "accented tags match whatever their case, in any locale" {
  export LC_ALL=C
  tagImage "$hash" "Café"
  tagImage "$hash" "CAFÉ/Crème"
  assert_link_exists "lib/tags/Café/$hash.png"
  assert_link_exists "lib/tags/Café/Crème/$hash.png"
  run find lib/tags -mindepth 1 -maxdepth 1 -type d
  assert_output "lib/tags/Café"
}

@test "tagImage links by relative path, named after the image" {
  tagImage "$hash" Animal/Dog
  local link="lib/tags/Animal/Dog/$hash.png"
  assert_link_exists "$link"
  run readlink "$link"
  assert_output "../../../images/${hash:0:2}/$hash.png"
  assert_file_exists "$link"
}

@test "tag folders are reused whatever their case" {
  mkdir -p lib/tags/Animal/Dog
  tagImage "$hash" animal/DOG
  assert_link_exists "lib/tags/Animal/Dog/$hash.png"
  run find lib/tags -mindepth 1 -type d
  assert_output "lib/tags/Animal
lib/tags/Animal/Dog"
}

@test "tagging through an alias folder links correctly" {
  ## As LINK will make: tags/Politics -> Meme/Politics
  mkdir -p lib/tags/Meme/Politics
  ln -s Meme/Politics lib/tags/Politics
  tagImage "$hash" Politics
  assert_link_exists "lib/tags/Meme/Politics/$hash.png"
  assert_file_exists "lib/tags/Meme/Politics/$hash.png"
}

@test "applyTags applies every tag in SIL_TAG, and repeats are harmless" {
  SIL_TAG="Humor, Meme/Classic"
  run applyTags "$hash"
  assert_success
  assert_output --partial "Tagged: Humor, Meme/Classic"
  applyTags "$hash" 2> /dev/null
  SIL_TAG="Humor, Fresh"
  run applyTags "$hash"
  assert_output --partial "Tagged: Humor (existed), Fresh"
  assert_link_exists "lib/tags/Humor/$hash.png"
  assert_link_exists "lib/tags/Meme/Classic/$hash.png"
}

@test "tagImage fails for an image not in the library" {
  run tagImage 0000000000000000000000000000000000000000 Humor
  assert_failure
}

# --- date tags (TAG-02) ----------------------------------------------
# bats file_tags=TAG-02

## Store a fresh image and date-tag it on a given day; sets $hash
storeOn() {
  convert -size 60x40 -seed "$2" plasma:fractal "img$2.png"
  storeImage "img$2.png" hash
  _silToday="$1" dateTagImage "$hash" 2> /dev/null
}

@test "dateTagImage links into tags/Date/YYYY/YYYY-MM-DD" {
  _silToday=2026-10-31 dateTagImage "$hash"
  assert_link_exists "lib/tags/Date/2026/2026-10-31/$hash.png"
  assert_file_exists "lib/tags/Date/2026/2026-10-31/$hash.png"
}

@test "new days link back and forth, across a year boundary" {
  storeOn 2025-12-30 1
  storeOn 2026-01-02 2
  local d=lib/tags/Date
  run readlink "$d/2026/2026-01-02/previous-2025-12-30"
  assert_output "../../2025/2025-12-30"
  run readlink "$d/2025/2025-12-30/next-2026-01-02"
  assert_output "../../2026/2026-01-02"
  assert_dir_exists "$d/2025/2025-12-30/next-2026-01-02/"
  run find "$d/2025/2025-12-30" -name 'previous-*'
  assert_output ""
}

@test "a second image on the same day adds no day links" {
  storeOn 2026-10-30 1
  storeOn 2026-10-31 2
  storeOn 2026-10-31 3
  run find lib/tags/Date -type l -name 'next-*'
  assert_equal "${#lines[@]}" 1
  run find lib/tags/Date/2026/2026-10-31 -type l ! -name 'previous-*'
  assert_equal "${#lines[@]}" 2
}

@test "a day added out of order is inserted between its neighbours" {
  storeOn 2026-10-01 1
  storeOn 2026-10-31 2
  storeOn 2026-10-15 3
  local d=lib/tags/Date/2026
  assert_link_exists "$d/2026-10-01/next-2026-10-15"
  assert_link_exists "$d/2026-10-15/previous-2026-10-01"
  assert_link_exists "$d/2026-10-15/next-2026-10-31"
  assert_link_exists "$d/2026-10-31/previous-2026-10-15"
  assert_not_exists "$d/2026-10-01/next-2026-10-31"
  dayLinksCorrect
}

@test "relinkDays repairs links after a merge of two clones' days" {
  storeOn 2026-10-30 1
  storeOn 2026-11-02 2
  ## The other clone added 11-01 after 10-30; git keeps both next links
  mkdir -p lib/tags/Date/2026/2026-11-01
  ln -s ../2026-11-01 lib/tags/Date/2026/2026-10-30/next-2026-11-01
  ln -s ../2026-10-30 lib/tags/Date/2026/2026-11-01/previous-2026-10-30
  run dayLinksCorrect
  assert_failure
  relinkDays
  dayLinksCorrect
  assert_link_exists lib/tags/Date/2026/2026-11-01/next-2026-11-02
  assert_not_exists lib/tags/Date/2026/2026-10-30/next-2026-11-02
}

@test "Date is reserved for automatic tags" {
  SIL_TAG="date/2020, Fine"
  run applyTags "$hash"
  assert_failure
  assert_output --partial "'Date' is reserved"
  assert_output --partial "Tagged: Fine"
  assert_not_exists lib/tags/date
}

# --- Untagged (TAG-03) -----------------------------------------------
# bats file_tags=TAG-03

@test "Untagged is reserved: TAG=Untagged is ignored with a hint" {
  SIL_TAG="Dog, untagged/Sub"
  run applyTags "$hash"
  assert_failure
  assert_output --partial "Tagged: Dog"
  assert_output --partial "'Untagged' is a reserved tag - if you wish to remove all tags from an image, use 'UNTAG=*'"
  assert_not_exists lib/tags/untagged
}

# bats test_tags=REQ-11
@test "TAG and UNTAG report each tag as the library has it, after REMAP, LINK and case" {
  mkdir -p "lib/tags/Big  Animal/Good Dog"
  linkTag "Pet/Good Puppy -> big animal/good dog" 2> /dev/null
  remapAdd "Canine -> PET/good puppy" 2> /dev/null
  SIL_TAG="pet/GOOD PUPPY/Small One, big animal/good dog, canine, Other Tag"
  run applyTags "$hash"
  assert_success
  assert_output --partial "Tagged: Big  Animal/Good Dog/Small One, Big  Animal/Good Dog, Other Tag"
  refute_output --partial "puppy"
  refute_output --partial "PUPPY"
  SIL_TAG="canine"
  run applyTags "$hash"
  assert_output --partial "Tagged: Big  Animal/Good Dog (existed)"
  SIL_TAG=""
  SIL_UNTAG="pet/good puppy/small one, CANINE, missing tag"
  run applyUntags "$hash"
  assert_output --partial "Untagged: Big  Animal/Good Dog/Small One, Big  Animal/Good Dog"
  assert_output --partial "Did not have tag: missing tag"
}

# bats test_tags=REQ-14,WEB-27
@test "SILCOPY and SILMOVE are reserved, but fine below another tag" {
  SIL_TAG="silcopy, SILMOVE/Sub, Misc/SilCopy"
  run applyTags "$hash"
  assert_failure
  assert_output --partial "'SILCOPY' is reserved for WebSIL, to copy images to another library - ignored: silcopy"
  assert_output --partial "'SILMOVE' is reserved for WebSIL, to move images to another library - ignored: SILMOVE/Sub"
  assert_output --partial "Tagged: Misc/SilCopy"
  assert_not_exists lib/tags/silcopy
  assert_not_exists lib/tags/SILMOVE
}

# bats test_tags=WEB-27
@test "SILREMOVE and SILREFETCH are reserved too" {
  SIL_TAG="SilRemove, silrefetch/Sub"
  run applyTags "$hash"
  assert_failure
  assert_output --partial "'SILREMOVE' is reserved for WebSIL, to remove images from the library - ignored: SilRemove"
  assert_output --partial "Otherwise, use REMOVE with their hashes"
  assert_output --partial "'SILREFETCH' is reserved for WebSIL, to fetch images again from their sources - ignored: silrefetch/Sub"
  assert_not_exists lib/tags/SilRemove
  assert_not_exists lib/tags/silrefetch
}

# bats test_tags=REQ-15,WEB-27
@test "SILMAKEGIF is reserved too" {
  SIL_TAG="SilMakeGif"
  run applyTags "$hash"
  assert_failure
  assert_output --partial "'SILMAKEGIF' is reserved for WebSIL, to export images as animated GIF - ignored: SilMakeGif"
  assert_output --partial "Otherwise, use MAKEGIF with each hash"
  assert_not_exists lib/tags/SilMakeGif
}

@test "a tag removes Untagged; a tag that existed does too" {
  markUntagged "$hash"
  assert_link_exists "lib/tags/Untagged/$hash.png"
  SIL_TAG=Dog
  applyTags "$hash" 2> /dev/null
  assert_not_exists lib/tags/Untagged
  assert_link_exists "lib/tags/Dog/$hash.png"
  markUntagged "$hash"
  applyTags "$hash" 2> /dev/null
  assert_not_exists lib/tags/Untagged
}

@test "ignored tags leave Untagged in place" {
  markUntagged "$hash"
  SIL_TAG="Untagged, Date/2020, !!"
  run applyTags "$hash"
  assert_failure
  refute_output --partial "Tagged:"
  assert_link_exists "lib/tags/Untagged/$hash.png"
}

# bats test_tags=REQ-11
@test "UNTAG of the last tag gives Untagged; UNTAG=Untagged is ignored" {
  tagImage "$hash" Animal/Dog
  tagImage "$hash" Cat
  SIL_UNTAG=Cat
  applyUntags "$hash" 2> /dev/null
  assert_not_exists lib/tags/Untagged
  SIL_UNTAG="animal/dog, Untagged"
  run applyUntags "$hash"
  assert_failure
  assert_output --partial "Untagged: Animal/Dog"
  assert_output --partial "'Untagged' is added and removed automatically - ignored"
  assert_link_exists "lib/tags/Untagged/$hash.png"
  assert_not_exists lib/tags/Animal
}

# bats test_tags=REQ-11
@test "UNTAG=* removes every tag but the date tag, giving Untagged" {
  dateTagImage "$hash" 2> /dev/null
  tagImage "$hash" Animal/Dog
  tagImage "$hash" Animal
  tagImage "$hash" Meme
  mkdir -p lib/tags/Keep
  ln -s Keep lib/tags/Alias
  tagImage "$hash" Alias
  SIL_UNTAG=" * "
  run applyUntags "$hash"
  assert_success
  assert_output --partial "Untagged: Animal, Animal/Dog, Keep, Meme"
  assert_not_exists lib/tags/Animal
  assert_not_exists lib/tags/Meme
  assert_not_exists "lib/tags/Keep/$hash.png"
  assert_link_exists lib/tags/Alias
  assert_link_exists "lib/tags/Untagged/$hash.png"
  run find lib/tags/Date -type l -name "$hash.png"
  assert_output --partial "$hash.png"
  run applyUntags "$hash"
  assert_output --partial "Had no tags to remove"
  assert_link_exists "lib/tags/Untagged/$hash.png"
}

# --- UNTAG -----------------------------------------------------------
# bats file_tags=REQ-11

@test "untagImage removes the link and prunes emptied folders" {
  tagImage "$hash" Animal/Dog
  tagImage "$hash" Animal/Cat
  untagImage "$hash" animal/dog
  assert_not_exists lib/tags/Animal/Dog
  assert_link_exists "lib/tags/Animal/Cat/$hash.png"
  untagImage "$hash" Animal/Cat
  assert_not_exists lib/tags/Animal
  assert_file_exists lib/tags/.gitkeep
}

@test "untagImage leaves tags below the one removed" {
  tagImage "$hash" Animal
  tagImage "$hash" Animal/Dog
  untagImage "$hash" Animal
  assert_not_exists "lib/tags/Animal/$hash.png"
  assert_link_exists "lib/tags/Animal/Dog/$hash.png"
}

@test "untagImage fails, creating nothing, for a tag the image lacks" {
  run untagImage "$hash" No/Such
  assert_failure
  assert_not_exists lib/tags/No
}

@test "applyUntags reports removed and absent tags; Date is reserved" {
  tagImage "$hash" Fine
  dateTagImage "$hash" 2> /dev/null
  SIL_UNTAG="Fine, Missing, Date"
  run applyUntags "$hash"
  assert_failure
  assert_output --partial "Untagged: Fine"
  assert_output --partial "Did not have tag: Missing"
  assert_output --partial "'Date' is reserved"
  run find lib/tags/Date -type l -name "$hash.png"
  assert_output --partial "$hash.png"
}

@test "pruneTagFolder keeps a folder that a LINK points to" {
  mkdir -p lib/tags/Meme/Politics
  ln -s Meme/Politics lib/tags/Politics
  pruneTagFolder "$(realpath lib/tags/Meme/Politics)"
  assert_dir_exists lib/tags/Meme/Politics
}

@test "pruneTagFolder keeps a folder whose LINK alias has a name tags can't have, or is beside a broken one" {
  mkdir -p lib/tags/Meme/Politics
  ln -s Meme/Politics lib/tags/v1.5
  ln -s gone/away lib/tags/Broken
  pruneTagFolder "$(realpath lib/tags/Meme/Politics)"
  assert_dir_exists lib/tags/Meme/Politics
  rm lib/tags/v1.5
  pruneTagFolder "$(realpath lib/tags/Meme/Politics)"
  assert_not_exists lib/tags/Meme
}

@test "pruneTagFolder searches the tag tree only for emptied folders, and once for several" {
  tagImage "$hash" Fine
  mkdir -p lib/tags/Empty/One lib/tags/Empty/Two lib/tags/Bare
  # shellcheck disable=SC2317 # stand-in, called by pruneTagFolder
  tagFolderLinks() { echo searched >> searches; }
  pruneTagFolder "$(realpath lib/tags/Fine)"
  assert_not_exists searches
  assert_link_exists "lib/tags/Fine/$hash.png"
  pruneTagFolder "$(realpath lib/tags/Empty/One)" "$(realpath lib/tags/Fine)" \
    "$(realpath lib/tags/Empty/Two)" "$(realpath lib/tags/Bare)"
  assert_not_exists lib/tags/Empty
  assert_not_exists lib/tags/Bare
  run cat searches
  assert_output searched
}

@test "tagFolderLinks lists LINK and SEEALSO links, not files or the date tag" {
  tagImage "$hash" Animal/Dog
  _silToday=2026-01-01 dateTagImage "$hash" 2> /dev/null
  _silToday=2026-01-02 dateTagImage "$hash" 2> /dev/null
  linkTag "Dog -> Animal/Dog" 2> /dev/null
  seeAlsoTag "Wolf -> Animal/Dog" 2> /dev/null
  run tagFolderLinks "$(realpath lib/tags)"
  assert_line --partial "lib/tags/Dog"
  assert_line --partial "lib/tags/Wolf/See also - "
  assert_equal "${#lines[@]}" 2
}

# bats test_tags=TAG-02
@test "pruneTagFolder removes an emptied day and relinks its neighbours" {
  local day
  for day in 2026-01-01 2026-01-02 2026-01-03; do
    _silToday="$day"
    dateTagImage "$hash" 2> /dev/null
  done
  rm "lib/tags/Date/2026/2026-01-02/$hash.png"
  pruneTagFolder "$(realpath lib/tags/Date/2026/2026-01-02)"
  assert_not_exists lib/tags/Date/2026/2026-01-02
  assert_link_exists lib/tags/Date/2026/2026-01-01/next-2026-01-03
  dayLinksCorrect
}

# bats test_tags=TAG-02
@test "an image named like a link between days keeps its date tag" {
  local other day="lib/tags/Date/2026/2026-01-02"
  storeImage "$PROJECT_ROOT/test/data/images/animated.gif" other
  nameSet "$hash" "next-door cat"
  _silToday=2026-01-02 dateTagImage "$hash" 2> /dev/null
  _silToday=2026-01-03 dateTagImage "$other" 2> /dev/null
  assert_link_exists "$day/next-door cat.png"
  assert_link_exists "$day/next-2026-01-03"
  dayLinksCorrect
  relinkDays
  pruneTagFolder "$(realpath "$day")"
  assert_link_exists "$day/next-door cat.png"
}

# --- LINK ------------------------------------------------------------
# bats file_tags=REQ-11

@test "LINK makes a new source tag a link to the target" {
  linkTag "Politics -> Meme/Politics"
  assert_link_exists lib/tags/Politics
  run readlink lib/tags/Politics
  assert_output Meme/Politics
  tagImage "$hash" politics
  assert_link_exists "lib/tags/Meme/Politics/$hash.png"
}

@test "LINK works for nested sources and is repeatable" {
  linkTag "Fun:Politics -> Meme/Politics"
  run readlink lib/tags/Fun/Politics
  assert_output ../Meme/Politics
  run linkTag "fun/politics -> meme/politics"
  assert_success
  assert_output --partial "Already linked"
}

@test "LINK replaces an empty source folder" {
  mkdir -p lib/tags/Politics/Empty
  linkTag "Politics -> Meme/Politics"
  assert_link_exists lib/tags/Politics
}

@test "LINK moves a source's images to the target when the user agrees" {
  tagImage "$hash" Politics
  tagImage "$hash" Politics/Local
  # shellcheck disable=SC2317 # stand-in answer, called by linkTag
  askYesNo() { return 0; }
  linkTag "Politics -> Meme/Politics"
  assert_link_exists lib/tags/Politics
  assert_file_exists "lib/tags/Meme/Politics/$hash.png"
  assert_file_exists "lib/tags/Meme/Politics/Local/$hash.png"
  assert_file_exists "lib/tags/Politics/Local/$hash.png"
}

@test "LINK changes nothing when the user declines" {
  tagImage "$hash" Politics
  # shellcheck disable=SC2317 # stand-in answer, called by linkTag
  askYesNo() { return 1; }
  run linkTag "Politics -> Meme/Politics"
  assert_failure
  assert_output --partial "No changes made"
  assert_file_exists "lib/tags/Politics/$hash.png"
  [[ ! -L lib/tags/Politics ]]
}

@test "LINK repoints a source that is already a link" {
  linkTag "Politics -> Meme/Politics"
  run linkTag "Politics -> News/Politics"
  assert_success
  assert_output --partial "Unlinked Politics"
  run readlink lib/tags/Politics
  assert_output News/Politics
}

@test "LINK refuses bad values, loops and reserved tags" {
  local bad reason
  while IFS='|' read -r bad reason; do
    run linkTag "$bad"
    assert_failure
    assert_output --partial "$reason"
  done <<'EOF'
Politics|needs a source and target
A,B -> C|exactly one source and one target
-> C|exactly one source and one target
A -> Date/2020|'Date' is a reserved tag
Date -> A|'Date' is a reserved tag
untagged -> A|'Untagged' is a reserved tag
A -> Untagged|'Untagged' is a reserved tag
Meme/Politics -> Meme|source can't be inside its target
Meme -> Meme/Politics|target can't be inside its source
EOF
  [[ ! -L lib/tags/Date && ! -L lib/tags/Meme && ! -e lib/tags/A ]]
}

@test "askYesNo halts when there is no terminal to ask at" {
  run setsid -w bash -c "myDir='$PROJECT_ROOT'; source '$PROJECT_ROOT/src/utils.sh'
    srcLib tags; askYesNo 'Go on?'" < /dev/null
  assert_failure
  assert_output --partial "no terminal to ask at"
}

# bats test_tags=REQ-11
@test "with HEADLESS, askYesNo asks nothing, even at no terminal, and says so" {
  run setsid -w bash -c "myDir='$PROJECT_ROOT'; source '$PROJECT_ROOT/src/utils.sh'
    srcLib tags; SIL_HEADLESS=1; askYesNo 'Move the big dogs?'" < /dev/null
  assert_failure 2
  assert_output --partial "Not asked, as HEADLESS is set, so left undone:
Move the big dogs?"
  refute_output --partial "no terminal to ask at"
}

@test "without HEADLESS, the halt at no terminal suggests it" {
  run setsid -w bash -c "myDir='$PROJECT_ROOT'; source '$PROJECT_ROOT/src/utils.sh'
    srcLib tags; askYesNo 'Go on?'" < /dev/null
  assert_output --partial "or set HEADLESS"
}

# bats test_tags=REQ-11
@test "with HEADLESS, a LINK that would move images changes nothing" {
  tagImage "$hash" "Big Dogs"
  SIL_HEADLESS=1
  run linkTag "Big Dogs -> Animal/Large Dogs"
  assert_failure 2
  assert_output --partial "No changes made: LINK Big Dogs -> Animal/Large Dogs"
  assert_link_exists "lib/tags/Big Dogs/$hash.png"
  [[ ! -L "lib/tags/Big Dogs" ]]
}

## Run a LINK through sil at a real terminal, typing the given answers
linkAtTerminal() {
  command -v script > /dev/null || skip "script (bsdutils) is not installed"
  printf '%b' "$1" | script -qec \
    "'$PROJECT_ROOT/sil' LIBRARY=lib 'LINK=Politics -> Meme/Politics'" /dev/null
}

@test "at a terminal, answering N to LINK changes nothing" {
  tagImage "$hash" Politics
  run linkAtTerminal 'n\n'
  assert_failure
  assert_output --partial "[Y/N]"
  assert_output --partial "No changes made"
  [[ ! -L lib/tags/Politics ]]
  assert_file_exists "lib/tags/Politics/$hash.png"
}

@test "at a terminal, LINK asks again until answered Y, then moves the images" {
  tagImage "$hash" Politics
  run linkAtTerminal 'maybe\nY\n'
  assert_success
  assert_link_exists lib/tags/Politics
  assert_file_exists "lib/tags/Meme/Politics/$hash.png"
}

# --- SEEALSO ---------------------------------------------------------
# bats file_tags=REQ-11

@test "SEEALSO links two tags each way, by relative path, making them if needed" {
  seeAlsoTag "GIF/Meme/Happy days -> GIF/Meme/Sad times"
  seeAlsoTag "GIF/Meme/Sad times -> GIF/Meme/Happy days"
  run readlink "lib/tags/GIF/Meme/Happy days/See also - Sad times"
  assert_output "../Sad times"
  run readlink "lib/tags/GIF/Meme/Sad times/See also - Happy days"
  assert_output "../Happy days"
}

@test "SEEALSO works across depths and keeps the case of existing tags" {
  tagImage "$hash" "Big Animal/Dog"
  run seeAlsoTag "big animal/dog -> Pet care"
  assert_success
  assert_output --partial "Linked: Big Animal/Dog/See also - Pet care -> Pet care"
  run readlink "lib/tags/Big Animal/Dog/See also - Pet care"
  assert_output "../../Pet care"
}

@test "SEEALSO is repeatable, and names a second target of the same name by its path" {
  seeAlsoTag "Pets -> Big Animal/Dog" 2> /dev/null
  run seeAlsoTag "pets -> big animal/dog"
  assert_success
  assert_output --partial "Already linked"
  seeAlsoTag "Pets -> Toy/Dog" 2> /dev/null
  assert_link_exists "lib/tags/Pets/See also - Dog"
  run readlink "lib/tags/Pets/See also - Toy - Dog"
  assert_output "../Toy/Dog"
}

@test "SEEALSO refuses bad values, a tag pointing to itself, and reserved tags" {
  local bad reason
  while IFS='|' read -r bad reason; do
    run seeAlsoTag "$bad"
    assert_failure
    assert_output --partial "$reason"
  done <<'EOF'
Happy days|needs a source and target
Happy days -> |exactly one source and one target
Happy days -> happy  days|can't point a tag to itself
Date/2026 -> Happy days|reserved tag
Happy days -> SILCOPY|reserved tag
Happy days -> Sites/@DomainName|takes no fields
EOF
  assert_not_exists "lib/tags/Happy days"
}

@test "SEEALSO follows a remap on either side" {
  remapAdd "Glad -> Happy days" 2> /dev/null
  seeAlsoTag "Glad -> Sad times" 2> /dev/null
  assert_link_exists "lib/tags/Happy days/See also - Sad times"
  assert_not_exists lib/tags/Glad
}

@test "SEEALSO with '!' before the target removes the link, and its emptied tag" {
  tagImage "$hash" "Sad times"
  seeAlsoTag "Meme/Happy days -> Sad times" 2> /dev/null
  run seeAlsoTag "meme/happy days -> ! sad times"
  assert_success
  assert_output --partial "Removed: Meme/Happy days/See also - Sad times"
  assert_not_exists lib/tags/Meme
  assert_dir_exists "lib/tags/Sad times"
  run seeAlsoTag "Meme/Happy days -> !Sad times"
  assert_success
  assert_output --partial "No see also link to remove"
}

@test "SEEALSO's '!' removes only a see also link, not a LINK alias" {
  linkTag "Fun/Politics -> Politics" 2> /dev/null
  run seeAlsoTag "Fun -> !Politics"
  assert_output --partial "No see also link to remove"
  assert_link_exists lib/tags/Fun/Politics
}

@test "tags can't start like a see also link" {
  run --separate-stderr parseTags "Meme/see also -  Happy, Fine"
  assert_failure
  assert_output Fine
  [[ "$stderr" == *"starts the names of SEEALSO links"* ]]
  run parseTags "See also, Seen also - X"
  assert_success
}

@test "pruneTagFolder keeps no folder for a see also link, and removes links left dangling" {
  tagImage "$hash" "Sad times"
  tagImage "$hash" "Happy days/Party"
  seeAlsoTag "Happy days -> Sad times" 2> /dev/null
  seeAlsoTag "Grief -> Sad times" 2> /dev/null
  seeAlsoTag "Sad times -> Happy days" 2> /dev/null
  rm "lib/tags/Sad times/$hash.png"
  pruneTagFolder "$(realpath "lib/tags/Sad times")"
  assert_not_exists "lib/tags/Sad times"
  ## Grief held only its link, so went too; Happy days has a tag below it
  assert_not_exists lib/tags/Grief
  assert_not_exists "lib/tags/Happy days/See also - Sad times"
  assert_file_exists "lib/tags/Happy days/Party/$hash.png"
}

@test "REMAP of a see also target points the link at the new tag, renamed" {
  tagImage "$hash" "Sad times"
  seeAlsoTag "Happy days -> Sad times" 2> /dev/null
  remapAdd "Sad times -> Mood/Glum" 2> /dev/null
  assert_not_exists "lib/tags/Happy days/See also - Sad times"
  run readlink "lib/tags/Happy days/See also - Glum"
  assert_output "../Mood/Glum"
}

@test "REMAP of a see also source moves its links, dropping one to the new tag itself" {
  tagImage "$hash" "Sad times"
  seeAlsoTag "Happy days -> Sad times" 2> /dev/null
  seeAlsoTag "Happy days -> Party" 2> /dev/null
  remapAdd "Happy days -> Sad times" 2> /dev/null
  assert_not_exists "lib/tags/Happy days"
  assert_not_exists "lib/tags/Sad times/See also - Sad times"
  run readlink "lib/tags/Sad times/See also - Party"
  assert_output "../Party"
}

@test "LINK of a source holding only see also links asks nothing, and moves them" {
  seeAlsoTag "Happy days -> Sad times" 2> /dev/null
  # shellcheck disable=SC2317 # fails the test if asked
  askYesNo() { return 1; }
  run linkTag "Happy days -> Mood/Happy"
  assert_success
  assert_link_exists "lib/tags/Happy days"
  run readlink "lib/tags/Mood/Happy/See also - Sad times"
  assert_output "../../Sad times"
}

# --- REMAP -----------------------------------------------------------
# bats file_tags=REQ-11

## Read the remap file again, as the next run of sil would
nextRun() {
  _silRemapsLibrary=""
  syncRemaps
}

@test "REMAP quietly applies the target instead of the source" {
  remapAdd "Dog -> Animal/Canine" 2> /dev/null
  SIL_TAG="dog"
  run applyTags "$hash"
  assert_success
  assert_output --partial "Tagged: Animal/Canine"
  refute_output --partial "[!]"
  refute_output --partial "dog"
  assert_not_exists lib/tags/Dog
  assert_not_exists lib/tags/dog
  assert_link_exists "lib/tags/Animal/Canine/$hash.png"
}

@test "remapTag follows chains and leading levels, longest source first" {
  _silRemaps=([dog]="Animal/Canine" [dog/puppy]="Young/Pup" [animal/canine/wolf]="Wild")
  run remapTag "Dog/Beagle"
  assert_output "Animal/Canine/Beagle"
  run remapTag "DOG/puppy/Small"
  assert_output "Young/Pup/Small"
  ## Every level below the source is kept
  run remapTag "Dog/Beagle/Lemon Tri/Pup"
  assert_output "Animal/Canine/Beagle/Lemon Tri/Pup"
  run remapTag "Dog/Wolf"
  assert_output "Wild"
  ## A source only matches from the top of the path
  run remapTag "Pets/Dog"
  assert_output "Pets/Dog"
}

@test "remapTag returns the tag given if remaps loop, even as they grow" {
  _silRemaps=([a]="B/x" [b]="A")
  run remapTag "A"
  assert_failure
  assert_output "A"
}

@test "UNTAG follows remaps too" {
  remapAdd "Dog -> Animal/Canine" 2> /dev/null
  tagImage "$hash" Animal/Canine
  SIL_UNTAG="Dog"
  run applyUntags "$hash"
  assert_success
  assert_output --partial "Untagged: Animal/Canine"
  assert_not_exists lib/tags/Animal/Canine
}

@test "a tag and its remapped form in one TAG are applied once" {
  remapAdd "Dog -> Animal/Canine" 2> /dev/null
  SIL_TAG="Dog,animal/canine"
  run applyTags "$hash"
  assert_success
  refute_output --partial "(existed)"
}

@test "REMAP moves a source's files to the target, reporting the count" {
  tagImage "$hash" Dog
  tagImage "$hash" Dog/Puppy
  run remapAdd "Dog -> Animal/Canine"
  assert_success
  assert_output --partial "Moved 2 files from Dog to Animal/Canine"
  assert_not_exists lib/tags/Dog
  assert_link_exists "lib/tags/Animal/Canine/$hash.png"
  assert_link_exists "lib/tags/Animal/Canine/Puppy/$hash.png"
  [[ -f "lib/tags/Animal/Canine/Puppy/$hash.png" ]]
}

@test "REMAP says nothing of moving when a source has no files, and prunes its parents" {
  mkdir -p lib/tags/Pets/Dog/Sub
  run remapAdd "Pets/Dog -> Animal"
  assert_success
  refute_output --partial "Moved"
  assert_not_exists lib/tags/Pets
  assert_not_exists lib/tags/Animal
}

@test "REMAP merges into a target that already has the image" {
  tagImage "$hash" Dog
  tagImage "$hash" Canine
  run remapAdd "Dog -> Canine"
  assert_success
  assert_output --partial "Moved 1 file from Dog to Canine"
  assert_not_exists lib/tags/Dog
  assert_link_exists "lib/tags/Canine/$hash.png"
}

@test "REMAP of a LINK alias removes only the link" {
  tagImage "$hash" Pets/Dog
  ln -s Pets/Dog lib/tags/Dog
  run remapAdd "Dog -> Animal/Canine"
  assert_success
  assert_output --partial "Removed link Dog"
  [[ ! -e lib/tags/Dog && ! -L lib/tags/Dog ]]
  assert_link_exists "lib/tags/Pets/Dog/$hash.png"
  assert_not_exists lib/tags/Animal
}

@test "REMAP points a LINK to the source at the target" {
  tagImage "$hash" Dog
  ln -s Dog lib/tags/Hound
  run remapAdd "Dog -> Animal/Canine"
  assert_success
  assert_output --partial "Link Hound now points to Animal/Canine"
  assert_not_exists lib/tags/Dog
  assert_equal "$(readlink lib/tags/Hound)" "Animal/Canine"
  [[ -f "lib/tags/Hound/$hash.png" ]]
}

@test "REMAP moves a LINK inside the source so that it still works" {
  tagImage "$hash" Other
  mkdir -p lib/tags/Dog
  ln -s ../Other lib/tags/Dog/Alias
  run remapAdd "Dog -> Animal/Canine"
  assert_success
  [[ -f "lib/tags/Animal/Canine/Alias/$hash.png" ]]
}

@test "REMAP refuses bad values, loops and reserved tags" {
  local bad reason
  while IFS='|' read -r bad reason; do
    run remapAdd "$bad"
    assert_failure
    assert_output --partial "$reason"
  done <<'EOF'
Dog|needs a source and target
A,B -> C|exactly one source and one target
-> C|exactly one source and one target
A -> B -> C|needs a source and target
A -> Date/2020|'Date' is a reserved tag
Date -> A|'Date' is a reserved tag
untagged -> A|'Untagged' is a reserved tag
A -> Untagged|'Untagged' is a reserved tag
Dog -> Dog|target can't be its source or inside it
Dog -> dog/Sub|target can't be its source or inside it
EOF
  assert_not_exists lib/RemappedTags.txt
}

@test "REMAP refuses a loop through other remaps, keeping the file as it was" {
  remapAdd "A -> B" 2> /dev/null
  remapAdd "B -> C" 2> /dev/null
  run remapAdd "C -> A"
  assert_failure
  assert_output --partial "would loop"
  run grep -c '^C ->' lib/RemappedTags.txt
  assert_output 0
  run remapTag A
  assert_output C
}

@test "a change to a remap that would loop keeps the remap as it was" {
  remapAdd "C -> A" 2> /dev/null
  remapAdd "A -> B" 2> /dev/null
  # Not run in a subshell, so its effect on the remaps in memory shows
  local rc=0
  remapAdd "A -> C" 2> err.txt || rc=$?
  assert_equal "$rc" 1
  run cat err.txt
  assert_output --partial "would loop"
  run remapTag A
  assert_success
  assert_output B
  run remapTag C
  assert_output B
  run grep '^A ->' lib/RemappedTags.txt
  assert_output "A -> B"
}

@test "REMAP to a remapped target moves files to the final target" {
  remapAdd "B -> C" 2> /dev/null
  tagImage "$hash" A
  run remapAdd "A -> B"
  assert_success
  assert_output --partial "Moved 1 file from A to C"
  assert_not_exists lib/tags/B
  assert_link_exists "lib/tags/C/$hash.png"
}

@test "REMAP keeps the file's other lines, and replaces a source's line" {
  cat > lib/RemappedTags.txt <<'EOF'
# My vocabulary
Kitty -> Feline

not a remap
dog -> Old
EOF
  run remapAdd "Dog -> Canine"
  assert_success
  assert_output --partial "Remapped: Dog -> Canine, was Old"
  run cat lib/RemappedTags.txt
  assert_output "# My vocabulary
Kitty -> Feline

not a remap
Dog -> Canine"
  run remapAdd "DOG -> canine"
  assert_success
  assert_output --partial "Already remapped"
}

@test "the first REMAP makes a file explaining itself" {
  remapAdd "Dog -> Canine" 2> /dev/null
  assert_file_contains lib/RemappedTags.txt "^# One remap per line"
  assert_file_contains lib/RemappedTags.txt "^Dog -> Canine$"
}

@test "a remap file edited by hand is acted on at the next run" {
  tagImage "$hash" Dog
  syncRemaps
  ## CRLF line endings and no final newline, as an editor might leave
  printf '# Notes\r\n\r\n  dog:puppy -> Young \r\nDog->Animal/Canine' > lib/RemappedTags.txt
  tagImage "$hash" Dog/Puppy
  run nextRun
  assert_success
  assert_output --partial "Moved 1 file from dog/puppy to Young"
  assert_output --partial "Moved 1 file from Dog to Animal/Canine"
  refute_output --partial "[!]"
  assert_not_exists lib/tags/Dog
  assert_link_exists "lib/tags/Animal/Canine/$hash.png"
  assert_link_exists "lib/tags/Young/$hash.png"
}

@test "a line removed by hand stops the remap at the next run" {
  remapAdd "Dog -> Canine" 2> /dev/null
  : > lib/RemappedTags.txt
  nextRun
  run remapTag Dog
  assert_output Dog
}

@test "a missing or empty remap file is fine, and a deleted one stops remaps" {
  run nextRun
  assert_success
  assert_output ""
  : > lib/RemappedTags.txt
  run nextRun
  assert_success
  assert_output ""
  remapAdd "Dog -> Canine" 2> /dev/null
  rm lib/RemappedTags.txt
  nextRun
  run remapTag Dog
  assert_output Dog
}

@test "problem lines in a remap file are warned about, ignored and kept" {
  cat > lib/RemappedTags.txt <<'EOF'
no arrow here
A,B -> C
Date -> D
E -> E/Sub
Good -> Fine
EOF
  cp lib/RemappedTags.txt expected
  run nextRun
  assert_success
  assert_output --partial "RemappedTags.txt line 1"
  assert_output --partial "RemappedTags.txt line 2"
  assert_output --partial "RemappedTags.txt line 3"
  assert_output --partial "RemappedTags.txt line 4"
  refute_output --partial "line 5"
  assert_files_equal lib/RemappedTags.txt expected
  nextRun 2> /dev/null
  assert_equal "${#_silRemaps[@]}" 1
  assert_equal "${_silRemaps[good]}" Fine
}

@test "a remap file with a loop or repeated source is handled" {
  tagImage "$hash" Solo
  cat > lib/RemappedTags.txt <<'EOF'
A -> B
B -> A
Twice -> First
twice -> Second
Solo -> Kept
EOF
  run nextRun
  assert_success
  assert_output --partial "REMAP loops, ignored: A -> B"
  assert_output --partial "'twice' is listed more than once; using 'Second'"
  assert_output --partial "Moved 1 file from Solo to Kept"
  nextRun 2> /dev/null
  run remapTag Twice
  assert_output Second
  ## Dropping one remap of the loop leaves the other, which no longer loops
  run remapTag B
  assert_success
  assert_output A
}

@test "a source that is a physical parent of its target stays, with a warning" {
  tagImage "$hash" Dog
  ln -s Dog lib/tags/Hound
  printf 'Dog -> Hound/Sub\n' > lib/RemappedTags.txt
  run nextRun
  assert_failure
  assert_output --partial "left in place"
  assert_link_exists "lib/tags/Dog/$hash.png"
  assert_not_exists lib/tags/Dog/Sub
}

@test "remaps are read for each library used" {
  remapAdd "Dog -> Canine" 2> /dev/null
  SIL_LIBRARY="$TEST_SANDBOX/lib2"
  initLibrary "$SIL_LIBRARY" 2> /dev/null
  syncRemaps
  run remapTag Dog
  assert_output Dog
  SIL_LIBRARY="$TEST_SANDBOX/lib"
  syncRemaps
  run remapTag Dog
  assert_output Canine
}

@test "LINK follows a remapped target and refuses a remapped source" {
  remapAdd "Dog -> Animal/Canine" 2> /dev/null
  run linkTag "Dog -> Other"
  assert_failure
  assert_output --partial "is remapped to 'Animal/Canine'"
  assert_not_exists lib/tags/Dog
  run linkTag "Hound -> Dog"
  assert_success
  assert_output --partial "Linked: Hound -> Animal/Canine"
  assert_equal "$(readlink lib/tags/Hound)" "Animal/Canine"
}

# --- LINK removal ----------------------------------------------------
# bats file_tags=REQ-11

@test "LINK with '!' before the target removes the alias, moving nothing" {
  tagImage "$hash" "Meme/Big Science"
  linkTag "Fun Stuff/Big Meme -> Meme/Big Science" 2> /dev/null
  run linkTag "fun stuff/big meme -> ! meme/big science"
  assert_success
  assert_output --partial "Removed alias: Fun Stuff/Big Meme -> Meme/Big Science"
  assert_not_exists "lib/tags/Fun Stuff"
  assert_link_exists "lib/tags/Meme/Big Science/$hash.png"
}

@test "LINK's '!' leaves alone what isn't an alias of the target" {
  tagImage "$hash" "Meme/Big Science"
  tagImage "$hash" "Fun Stuff"
  linkTag "Fun Stuff/Big Meme -> Meme/Big Science" 2> /dev/null
  seeAlsoTag "Fun Stuff -> Other Tag" 2> /dev/null
  local value
  for value in "Fun Stuff/Big Meme -> !Other Tag" "Fun Stuff -> !Meme/Big Science" \
    "No Such/Tag -> !Other Tag"; do
    run linkTag "$value"
    assert_success
    assert_output --partial "No alias to remove"
  done
  assert_link_exists "lib/tags/Fun Stuff/Big Meme"
  assert_link_exists "lib/tags/Fun Stuff/See also - Other Tag"
  assert_link_exists "lib/tags/Fun Stuff/$hash.png"
}

@test "LINK's '!' follows a remapped target, and refuses bad values" {
  tagImage "$hash" "Animal/Big Dog"
  linkTag "Big Hound -> Animal/Big Dog" 2> /dev/null
  remapAdd "Old Dog -> Animal/Big Dog" 2> /dev/null
  run linkTag "Big Hound -> !Old Dog"
  assert_success
  assert_not_exists "lib/tags/Big Hound"
  run linkTag "Big Hound -> !Date/2026"
  assert_failure
  assert_output --partial "reserved tag"
}

# --- TAGRENAME -------------------------------------------------------
# bats file_tags=REQ-11

@test "TAGRENAME moves a tag's files, keeping subfolders, and forgets it" {
  tagImage "$hash" "Animal/Big Mose"
  tagImage "$hash" "Animal/Big Mose/Young One"
  run renameTag "animal/big mose -> Animal/Big Moose"
  assert_success
  assert_output --partial "Moved 2 files from Animal/Big Mose to Animal/Big Moose"
  assert_output --partial "Renamed: Animal/Big Mose -> Animal/Big Moose"
  assert_not_exists "lib/tags/Animal/Big Mose"
  assert_link_exists "lib/tags/Animal/Big Moose/$hash.png"
  assert_link_exists "lib/tags/Animal/Big Moose/Young One/$hash.png"
  assert_not_exists lib/RemappedTags.txt
  ## The old name is a tag like any other again
  SIL_TAG="Animal/Big Mose"
  applyTags "$hash" 2> /dev/null
  assert_link_exists "lib/tags/Animal/Big Mose/$hash.png"
}

@test "TAGRENAME merges into a target that exists, and points links at it" {
  storeImage "$PROJECT_ROOT/test/data/images/transparent.png" other
  tagImage "$hash" "Big Mose"
  tagImage "$other" "Big Moose"
  tagImage "$hash" "Big Moose"
  ln -s "Big Mose" "lib/tags/Old Alias"
  run renameTag "Big Mose -> Big Moose"
  assert_success
  assert_output --partial "Link Old Alias now points to Big Moose"
  run find "lib/tags/Big Moose" -type l
  assert_equal "${#lines[@]}" 2
  assert_equal "$(readlink "lib/tags/Old Alias")" "Big Moose"
}

@test "TAGRENAME follows a remapped target, and resyncs CLEANTREE" {
  remapAdd "Big Moose -> Animal/Big Moose" 2> /dev/null
  tagImage "$hash" "Big Mose"
  : > "lib/.tmp/$_silCleanTreeFile"
  run renameTag "Big Mose -> Big Moose"
  assert_success
  assert_link_exists "lib/tags/Animal/Big Moose/$hash.png"
  assert_not_exists "lib/tags/Big Moose"
  assert_not_exists "lib/.tmp/$_silCleanTreeFile"
}

@test "TAGRENAME notes a source that doesn't exist, and changes nothing" {
  run renameTag "No Such/Tag Here -> Other Tag"
  assert_success
  assert_output --partial "No tag to rename: No Such/Tag Here"
  assert_not_exists "lib/tags/Other Tag"
  run renameTag "No Such/See also - Tag Here -> Other Tag"
  assert_success
  assert_output --partial "No see also link to rename"
}

@test "TAGRENAME refuses bad values, loops and reserved tags" {
  tagImage "$hash" "Big Mose"
  local bad reason
  while IFS='|' read -r bad reason; do
    run renameTag "$bad"
    assert_failure
    assert_output --partial "$reason"
  done <<'END'
Big Mose|needs a source and target
Big Mose -> |exactly one source and one target
Big Mose -> Big Mose/Inner Part|can't be inside its source
Big Mose -> Date/2026|reserved tag
Untagged -> Big Moose|reserved tag
Big Mose -> Sites/@DomainName|takes no fields
END
  assert_link_exists "lib/tags/Big Mose/$hash.png"
}

@test "TAGRENAME of case alone changes the case of the path, moving nothing" {
  storeImage "$PROJECT_ROOT/test/data/images/transparent.png" other
  tagImage "$hash" "home computer/spare parts/main cpu"
  tagImage "$other" "home computer/spare parts"
  tagImage "$other" "home computer/other bits"
  linkTag "Fast Chip -> home computer/spare parts/main cpu" 2> /dev/null
  seeAlsoTag "Big Ideas -> home computer/spare parts/main cpu" 2> /dev/null
  seeAlsoTag "home computer/other bits -> home computer/spare parts" 2> /dev/null
  run renameTag "Home Computer/Spare Parts/Main CPU -> Home Computer/Spare Parts/Main CPU"
  assert_success
  assert_output --partial "SIL is case-insensitive, so no content will be moved"
  assert_output --partial "Renamed: home computer/spare parts/main cpu -> Home Computer/Spare Parts/Main CPU"
  refute_output --partial "Moved"
  run find lib/tags -mindepth 1 -iname "home computer*"
  assert_output "lib/tags/Home Computer"
  assert_link_exists "lib/tags/Home Computer/Spare Parts/Main CPU/$hash.png"
  assert_link_exists "lib/tags/Home Computer/Spare Parts/$other.png"
  assert_link_exists "lib/tags/Home Computer/other bits/$other.png"
  [[ -e "lib/tags/Home Computer/Spare Parts/Main CPU/$hash.png" ]]
  ## Links into it are remade, and automatic see also names take the case
  run readlink "lib/tags/Fast Chip"
  assert_output "Home Computer/Spare Parts/Main CPU"
  run readlink "lib/tags/Big Ideas/See also - Main CPU"
  assert_output "../Home Computer/Spare Parts/Main CPU"
  run readlink "lib/tags/Home Computer/other bits/See also - Spare Parts"
  assert_output "../Spare Parts"
  run find lib/tags -xtype l
  assert_output ""
  run renameTag "home computer/spare parts/main cpu -> Home Computer/Spare Parts/Main CPU"
  assert_success
  assert_output --partial "Already named: Home Computer/Spare Parts/Main CPU"
}

@test "TAGRENAME of case alone renames a LINK alias in place" {
  tagImage "$hash" "Meme/Big Science"
  linkTag "Fun Stuff/big meme -> Meme/Big Science" 2> /dev/null
  run renameTag "fun stuff/big meme -> Fun Stuff/Big MEME"
  assert_success
  run readlink "lib/tags/Fun Stuff/Big MEME"
  assert_output "../Meme/Big Science"
  assert_not_exists "lib/tags/Fun Stuff/big meme"
}

@test "TAGRENAME to another path keeps the case of tags already there" {
  tagImage "$hash" "home computer/spare parts/main cpu"
  run renameTag "home computer/spare parts/main cpu -> Home Computer/New Parts/Main GPU"
  assert_success
  assert_link_exists "lib/tags/home computer/New Parts/Main GPU/$hash.png"
  refute_output --partial "SIL is case-insensitive"
}

@test "TAGRENAME refuses a target inside the source through a LINK" {
  tagImage "$hash" "Big Mose"
  linkTag "Some Alias -> Big Mose/Inner Part" 2> /dev/null
  run renameTag "Big Mose -> Some Alias/Deeper"
  assert_failure
  assert_output --partial "is inside source"
  assert_link_exists "lib/tags/Big Mose/$hash.png"
}

@test "TAGRENAME of a LINK alias moves the link, still pointing to its tag" {
  tagImage "$hash" "Meme/Big Science"
  linkTag "Science Stuff/Big Meme -> Meme/Big Science" 2> /dev/null
  run renameTag "science stuff/big meme -> Other Place/Big Memes"
  assert_success
  assert_output --partial "Renamed alias: Science Stuff/Big Meme -> Other Place/Big Memes (links to Meme/Big Science)"
  assert_not_exists "lib/tags/Science Stuff"
  run readlink "lib/tags/Other Place/Big Memes"
  assert_output "../Meme/Big Science"
  assert_link_exists "lib/tags/Meme/Big Science/$hash.png"
}

@test "TAGRENAME of a LINK alias refuses a path taken, or inside its target" {
  tagImage "$hash" "Meme/Big Science"
  tagImage "$hash" "Taken Tag"
  linkTag "Big Meme -> Meme/Big Science" 2> /dev/null
  run renameTag "Big Meme -> taken tag"
  assert_failure
  assert_output --partial "'taken tag' already exists"
  run renameTag "Big Meme -> Meme/Big Science/Inner Part"
  assert_failure
  assert_output --partial "it would loop"
  assert_not_exists "lib/tags/Meme/Big Science/Inner Part"
  assert_link_exists "lib/tags/Big Meme"
}

@test "TAGRENAME gives a see also link a name of its own, in its folder" {
  seeAlsoTag "Reaction/Very Confused -> Reaction/Very Concerned" 2> /dev/null
  run renameTag "reaction/very confused/see also -  very concerned -> Quite Worried"
  assert_success
  assert_output --partial "Renamed: Reaction/Very Confused/See also - Very Concerned -> See also - Quite Worried"
  run readlink "lib/tags/Reaction/Very Confused/See also - Quite Worried"
  assert_output "../Very Concerned"
  assert_not_exists "lib/tags/Reaction/Very Confused/See also - Very Concerned"
  ## With the prefix, as the whole path, or a change of case
  renameTag "Reaction/Very Confused/See also - Quite Worried -> See also - Rather Worried" 2> /dev/null
  renameTag "Reaction/Very Confused/See also - Rather Worried -> Reaction/Very Confused/See also - Worried Sick" 2> /dev/null
  run renameTag "Reaction/Very Confused/See also - Worried Sick -> worried sick"
  assert_success
  assert_link_exists "lib/tags/Reaction/Very Confused/See also - worried sick"
  run renameTag "Reaction/Very Confused/See also - worried sick -> worried sick"
  assert_output --partial "Already named"
}

@test "TAGRENAME of a see also link refuses a name taken, bad names, and moving it" {
  seeAlsoTag "Very Confused -> Very Concerned" 2> /dev/null
  seeAlsoTag "Very Confused -> Quite Worried" 2> /dev/null
  tagImage "$hash" "Very Confused/Some Tag"
  local bad reason
  while IFS='|' read -r bad reason; do
    run renameTag "$bad"
    assert_failure
    assert_output --partial "$reason"
  done <<'END'
Very Confused/See also - Very Concerned -> Quite Worried|'See also - Quite Worried' is already there
Very Confused/See also - Very Concerned -> Sad!|needs a new name
Very Confused/See also - Very Concerned -> See also - |needs a new name
Very Confused/See also - Very Concerned -> Elsewhere/See also - Here|can't move a see also link
Date/See also - Very Concerned -> Here|reserved tag
END
  assert_link_exists "lib/tags/Very Confused/See also - Very Concerned"
}

@test "a see also link's own name is kept when its target is renamed or remapped" {
  local tag
  for tag in "Very Happy" "Very Glad" "Very Merry" "Very Sad" "Mood/Very Sad"; do
    tagImage "$hash" "$tag"
  done
  seeAlsoTag "Very Happy -> Mood/Very Sad" 2> /dev/null
  seeAlsoTag "Very Glad -> Mood/Very Sad" 2> /dev/null
  seeAlsoTag "Very Merry -> Very Sad" 2> /dev/null
  seeAlsoTag "Very Merry -> Mood/Very Sad" 2> /dev/null
  assert_link_exists "lib/tags/Very Merry/See also - Mood - Very Sad"
  renameTag "Very Happy/See also - Very Sad -> The Opposite" 2> /dev/null
  run renameTag "Mood/Very Sad -> Other Mood/Quite Glum"
  assert_success
  run readlink "lib/tags/Very Happy/See also - The Opposite"
  assert_output "../Other Mood/Quite Glum"
  ## Automatic names follow, including one named by the whole path
  assert_link_exists "lib/tags/Very Glad/See also - Quite Glum"
  assert_link_exists "lib/tags/Very Merry/See also - Quite Glum"
  assert_link_exists "lib/tags/Very Merry/See also - Very Sad"
  remapAdd "Other Mood/Quite Glum -> Down Days" 2> /dev/null
  assert_link_exists "lib/tags/Very Happy/See also - The Opposite"
  assert_link_exists "lib/tags/Very Glad/See also - Down Days"
  ## Given its automatic name back, it follows its target again
  renameTag "Very Happy/See also - The Opposite -> Down Days" 2> /dev/null
  renameTag "Down Days -> Low Days" 2> /dev/null
  assert_link_exists "lib/tags/Very Happy/See also - Low Days"
}

# --- REMOVE ----------------------------------------------------------
# bats file_tags=REQ-11

@test "removeImage removes the file, its tags, index and sources lines" {
  tagImage "$hash" Animal/Dog
  dateTagImage "$hash" 2> /dev/null
  sourceAdd "$hash" https://example.com/a.png
  localSourceRecord "$hash" "/my  pics/a.png"
  storeImage "$PROJECT_ROOT/test/data/images/animated.gif" other
  sourceAdd "$other" https://example.com/b.gif
  localSourceRecord "$other" "/my  pics/b.gif"
  removeImage "$hash"
  run localSourcesOf "$hash"
  assert_output ""
  run localSourcesOf "$other"
  assert_output "/my  pics/b.gif"
  run findStoredImage "$hash"
  assert_failure
  run find lib/tags -name "$hash.*"
  assert_output ""
  assert_not_exists lib/tags/Animal
  assert_not_exists lib/tags/Date
  run grep -c "$hash" lib/images/fingerprints.txt lib/images/sources.txt
  assert_output --partial "fingerprints.txt:0"
  assert_output --partial "sources.txt:0"
  grep -q "$other" lib/images/fingerprints.txt
  grep -q "$other" lib/images/sources.txt
  ## Its emptied folder is removed too, unless the other image shares it
  [[ "${hash:0:2}" == "${other:0:2}" ]] || assert_not_exists "lib/images/${hash:0:2}"
}

@test "removeImage changes nothing if the stored file can't be removed" {
  (( EUID != 0 )) || skip "root can write to any folder"
  tagImage "$hash" Animal/Dog
  dateTagImage "$hash" 2> /dev/null
  sourceAdd "$hash" https://example.com/a.png
  chmod 555 "lib/images/${hash:0:2}"
  run removeImage "$hash"
  chmod 755 "lib/images/${hash:0:2}"
  assert_failure
  findStoredImage "$hash"
  run find lib/tags -name "$hash.*"
  assert_line --partial "lib/tags/Animal/Dog/$hash.png"
  assert_line --regexp "lib/tags/Date/.*/$hash\.png$"
  grep -q "^$hash " lib/images/fingerprints.txt
  grep -q "^$hash " lib/images/sources.txt
}

@test "removeImage given another image hands it the sources" {
  storeImage "$PROJECT_ROOT/test/data/images/animated.gif" other
  sourceAdd "$other" https://example.com/b.gif
  sourceAdd "$hash" https://example.com/a.png
  localSourceRecord "$hash" "/my  pics/a.png"
  tagImage "$hash" Animal/Dog
  removeImage "$hash" "$other"
  run sourcesOf "$other"
  assert_output "https://example.com/a.png
https://example.com/b.gif"
  run localSourcesOf "$other"
  assert_output "/my  pics/a.png"
  run grep -rc "$hash" lib/images/fingerprints.txt lib/images/sources.txt lib/images/localSources.txt
  refute_output --regexp ":[1-9]"
  ## Only the sources are given
  assert_not_exists lib/tags/Animal
}

@test "removeImage leaves sources it couldn't hand over under the old hash" {
  storeImage "$PROJECT_ROOT/test/data/images/animated.gif" other
  sourceAdd "$hash" https://example.com/a.png
  tagImage "$hash" Animal/Dog
  sourcesHandOver() { return 1; }
  run removeImage "$hash" "$other"
  assert_failure
  assert_output --partial "[!] Could not give the sources of $hash to $other"
  run sourcesOf "$hash"
  assert_output "https://example.com/a.png"
  ## The rest of the removal is still finished
  assert_not_exists lib/tags/Animal
  run indexHas "$hash"
  assert_failure
}

@test "removeImage keeps other images in shared tag folders" {
  storeImage "$PROJECT_ROOT/test/data/images/animated.gif" other
  tagImage "$hash" Shared
  tagImage "$other" Shared
  removeImage "$hash"
  assert_link_exists "lib/tags/Shared/$other.gif"
}

# bats file_tags=TAG-01
@test "redundantTagLinks picks parents of another tag, not siblings or prefixes" {
  run redundantTagLinks <<LINKS
/t/Animal/a.png	../a.png
/t/Animal/Dog/a.png	../../a.png
/t/Ani/a.png	../a.png
/t/Animal/Cat/a.png	../../a.png
/t/Plant/b.png	../b.png
/t/Plant/Tree/Oak/b.png	../../../b.png
/t/Plant/Tree/c.png	../../c.png
/t/Plant/c.png	../c.png
/t/Rock/c.png	../c.png
LINKS
  assert_success
  assert_output "/t/Animal/a.png
/t/Plant/b.png
/t/Plant/c.png"
}

@test "redundantTagLinks matches links by target, not by name" {
  run redundantTagLinks <<LINKS
/t/Animal/Rex.png	../i/a.png
/t/Animal/Dog/Fido.png	../../i/a.png
/t/Plant/Rex.png	../i/b.png
/t/Plant/Tree/Rex.png	../../i/c.png
LINKS
  assert_success
  assert_output "/t/Animal/Rex.png"
}

@test "with CLEANTREE, applyTags removes parents of the image's tags" {
  SIL_CLEANTREE=1
  tagImage "$hash" Animal
  tagImage "$hash" Plant
  SIL_TAG="Animal/Dog/Puppy"
  run applyTags "$hash"
  assert_success
  assert_output --partial "Removed parent tag (CLEANTREE): Animal"
  assert_not_exists "lib/tags/Animal/$hash.png"
  assert_link_exists "lib/tags/Animal/Dog/Puppy/$hash.png"
  assert_link_exists "lib/tags/Plant/$hash.png"
}

@test "with CLEANTREE, tagging an image with a parent it has below adds nothing" {
  SIL_CLEANTREE=1
  tagImage "$hash" Animal/Dog
  SIL_TAG="Animal"
  applyTags "$hash" 2> /dev/null
  assert_not_exists "lib/tags/Animal/$hash.png"
  assert_link_exists "lib/tags/Animal/Dog/$hash.png"
}

@test "with CLEANTREE, a parent holding a LINK alias is kept, the target's parent cleared" {
  SIL_CLEANTREE=1
  linkTag "Pet/Dog -> Big Animal/Dog" 2> /dev/null
  SIL_TAG="Pet, Big Animal, Big Animal/Dog"
  run applyTags "$hash"
  assert_success
  assert_output --partial "Removed parent tag (CLEANTREE): Big Animal"
  refute_output --partial "CLEANTREE): Pet"
  assert_link_exists "lib/tags/Pet/$hash.png"
  assert_not_exists "lib/tags/Big Animal/$hash.png"
  assert_link_exists "lib/tags/Big Animal/Dog/$hash.png"
}

@test "without CLEANTREE, a parent and child tag are both kept" {
  tagImage "$hash" Animal
  SIL_TAG="Animal/Dog"
  run applyTags "$hash"
  refute_output --partial "CLEANTREE"
  assert_link_exists "lib/tags/Animal/$hash.png"
}

@test "syncCleanTree cleans the whole tree once when turned on, and forgets when off" {
  local other
  storeImage "$PROJECT_ROOT/test/data/images/transparent.png" other
  tagImage "$hash" Animal
  tagImage "$hash" Animal/Dog
  tagImage "$other" Animal
  tagImage "$other" Animal/Cat
  tagImage "$other" Plant
  ## A LINK alias isn't followed: Pets/Dog is the real Animal/Dog folder
  mkdir lib/tags/Pets
  ln -s ../Animal/Dog lib/tags/Pets/Dog
  tagImage "$hash" Pets

  SIL_CLEANTREE=0
  run syncCleanTree
  assert_success
  refute_output --partial "CLEANTREE"
  assert_not_exists lib/.tmp/cleantree

  SIL_CLEANTREE=1
  run syncCleanTree
  assert_success
  assert_output --partial "CLEANTREE: removed 2 redundant parent tags from 2 images"
  assert_file_exists lib/.tmp/cleantree
  assert_not_exists "lib/tags/Animal/$hash.png"
  assert_not_exists "lib/tags/Animal/$other.png"
  assert_link_exists "lib/tags/Pets/$hash.png"
  assert_link_exists "lib/tags/Plant/$other.png"

  ## Marked clean, so not scanned again
  tagImage "$hash" Animal
  run syncCleanTree
  refute_output --partial "CLEANTREE"
  assert_link_exists "lib/tags/Animal/$hash.png"

  SIL_CLEANTREE=0
  syncCleanTree
  assert_not_exists lib/.tmp/cleantree
  SIL_CLEANTREE=1
  run syncCleanTree
  assert_output --partial "removed 1 redundant parent tags from 1 images"
}

@test "syncCleanTree reports a tree with nothing to clean" {
  tagImage "$hash" Animal/Dog
  SIL_CLEANTREE=1
  run syncCleanTree
  assert_output --partial "CLEANTREE: no redundant parent tags found"
}

@test "moving tags in bulk marks the tree for cleaning again" {
  : > lib/.tmp/cleantree
  tagImage "$hash" Politics
  # shellcheck disable=SC2317 # stand-in answer, called by linkTag
  askYesNo() { return 0; }
  linkTag "Politics -> Meme/Politics" 2> /dev/null
  assert_not_exists lib/.tmp/cleantree
}

## Rename every link to the image (eg as a user-set name would), keeping
## its suffix
renameLinks() {
  local link
  while IFS= read -r link; do
    mv "$link" "${link%/*}/$2.${link##*.}"
  done < <(find lib/tags -type l -lname "*/$1.*")
}

@test "an image's links are found by target, whatever they are named" {
  tagImage "$hash" Animal/Dog
  tagImage "$hash" Meme
  dateTagImage "$hash" 2> /dev/null
  renameLinks "$hash" "Rex"
  run userTagLinks "$hash"
  assert_line --partial "lib/tags/Animal/Dog/Rex.png"
  assert_line --partial "lib/tags/Meme/Rex.png"
  hasDateTag "$hash"
  hasUserTags "$hash"
  run tagLinkPath "$hash" Meme
  assert_output --partial "lib/tags/Meme/Rex.png"
}

## Record the arguments of each find in finds.txt, to see what is searched
# shellcheck disable=SC2317,SC2329 # stands in for find in the code tested
watchFind() {
  find() {
    printf '%s\n' "$*" >> "$BATS_TEST_TMPDIR/finds.txt"
    command find "$@"
  }
}

@test "an image's links are found by name, without reading every link" {
  tagImage "$hash" Animal/Dog
  tagImage "$hash" Meme
  dateTagImage "$hash" 2> /dev/null
  nameSet "$hash" "Rex"
  watchFind
  run userTagLinks "$hash"
  assert_line --partial "lib/tags/Animal/Dog/Rex.png"
  assert_line --partial "lib/tags/Meme/Rex.png"
  assert_equal "${#lines[@]}" 2
  hasDateTag "$hash"

  ## Its date tag shows that the names can be trusted
  untagImage "$hash" Meme
  untagImage "$hash" Animal/Dog
  run hasUserTags "$hash"
  assert_failure
  run grep -E "lib/tags(/Date)? -type l -lname" "$BATS_TEST_TMPDIR/finds.txt"
  assert_failure
}

@test "walkTagLinks lists links by name, and doesn't follow links to folders" {
  local files
  fileLinkPattern files
  tagImage "$hash" "Big Animal/Dog"
  ln -s "Big Animal" lib/tags/Pet
  ln -s "../../images/x.png" lib/tags/Rex.png
  run walkTagLinks lib/tags "$files"
  assert_output "lib/tags/Pet"
  run walkTagLinks lib/tags "$files" Rex.png "$hash"
  assert_line "lib/tags/Pet"
  assert_line "lib/tags/Rex.png"
  assert_line "lib/tags/Big Animal/Dog/$hash.png"
  assert_equal "${#lines[@]}" 3
  mkdir lib/tags/Empty
  run walkTagLinks lib/tags/Empty "$files"
  assert_success
  refute_output
}

@test "links are found by hash name too, but only by target" {
  local other
  storeImage "$PROJECT_ROOT/test/data/images/transparent.png" other
  tagImage "$hash" Meme
  tagImage "$other" Animal
  nameSet "$other" "Rex"
  ## Named, but its link left with the hash (eg an interrupted rename)
  printf '%s Duck\n' "$hash" >> lib/images/names.txt
  ## Another image's link, with the name this one's would have
  mv lib/tags/Animal/Rex.png lib/tags/Animal/Duck.png
  run userTagLinks "$hash"
  assert_output --partial "lib/tags/Meme/$hash.png"
  assert_equal "${#lines[@]}" 1
}

@test "a link with another name is missed beside one with the right name" {
  tagImage "$hash" Meme
  tagImage "$hash" Animal
  mv "lib/tags/Meme/$hash.png" lib/tags/Meme/Rex.png
  run userTagLinks "$hash"
  assert_output --partial "lib/tags/Animal/$hash.png"
  refute_output --partial "Rex.png"
  run imageLinks lib/tags "$hash.png" all
  assert_line "lib/tags/Meme/Rex.png"
  assert_line "lib/tags/Animal/$hash.png"
  nameRelinkAll
  run userTagLinks "$hash"
  assert_line --partial "lib/tags/Meme/$hash.png"
}

@test "tagging again adds no second link beside a renamed one" {
  tagImage "$hash" Meme
  renameLinks "$hash" "Rex"
  tagImage "$hash" Meme
  run find lib/tags/Meme -type l
  assert_output --partial "Meme/Rex.png"
  assert_equal "${#lines[@]}" 1
}

@test "untagging and removing find renamed links" {
  tagImage "$hash" Animal/Dog
  tagImage "$hash" Meme
  markUntagged "$hash"
  renameLinks "$hash" "Rex"
  untagImage "$hash" Meme
  assert_not_exists lib/tags/Meme
  dropUntagged "$hash"
  assert_not_exists lib/tags/Untagged
  removeImage "$hash"
  assert_not_exists lib/tags/Animal
}

@test "CLEANTREE removes renamed parent links" {
  tagImage "$hash" Animal
  tagImage "$hash" Animal/Dog
  renameLinks "$hash" "Rex"
  SIL_CLEANTREE=1
  run syncCleanTree
  assert_output --partial "removed 1 redundant parent tags from 1 images"
  assert_not_exists lib/tags/Animal/Rex.png
  assert_link_exists lib/tags/Animal/Dog/Rex.png
}

@test "movedLinkName renames hash-named links, keeping other names' stems" {
  run movedLinkName "aaa.jpg" "aaa.jpg" "/x/bbb.png"
  assert_output "bbb.png"
  run movedLinkName "Rex.jpg" "/y/aaa.jpg" "/x/bbb.png"
  assert_output "Rex.png"
}
