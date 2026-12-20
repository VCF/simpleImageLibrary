#!/usr/bin/env bats
## Tests for the sil.sh entry point

load test_helper

setup() {
  setup_sandbox
}

teardown() {
  teardown_sandbox
}

# bats file_tags=REQ-01
@test "sil runs through a chain of symlinks" {
  mkdir bin other
  ln -s "$PROJECT_ROOT/sil" other/sil
  ln -s "$TEST_SANDBOX/other/sil" bin/sil
  run bin/sil
  assert_success
  assert_output --partial "Simple Image Library"
}

# bats test_tags=REQ-02
@test "sil creates a library from LIBRARY alone and reports settings" {
  run "$PROJECT_ROOT/sil" LIBRARY=newlib SHRINK=500kb
  assert_success
  assert_output --partial "Creating new library"
  assert_output --partial "Library: $TEST_SANDBOX/newlib"
  assert_output --partial "SHRINK = 512000 (500.0 KB)"
  assert_output --partial "nothing more to do"
  assert_dir_exists newlib/images
}

## Run a real process holding a library's lock, leaving its PID in holderPid.
## fd 3 is closed so that bats doesn't wait for it
startHolder() {
  bash -c '
    myDir="$PROJECT_ROOT"
    source "$PROJECT_ROOT/src/utils.sh"
    srcLib params
    srcLib library
    useLibrary "$1" 2> /dev/null
    : > ready
    while :; do sleep 0.1; done
  ' holder "$1" 3>&- &
  holderPid=$!
  timeout 10 bash -c 'until [[ -e ready ]]; do sleep 0.1; done'
}

# bats test_tags=REQ-12
@test "a second sil is refused while one runs, and works once it is killed" {
  mkdir -p lib/images lib/tags
  startHolder lib
  run "$PROJECT_ROOT/sil" LIBRARY=lib CHECK
  kill -9 "$holderPid" 2> /dev/null || :
  assert_failure
  assert_output --partial "Library is in use by another sil"
  assert_output --partial "Held by PID $holderPid"
  refute_output --partial "Checking library"

  ## The holder's last 'sleep' has the lock open until it ends
  sleep 0.5
  run "$PROJECT_ROOT/sil" LIBRARY=lib
  assert_success
  assert_output --partial "nothing more to do"
}

# bats test_tags=REQ-12
@test "sil notes its command line for any run it refuses" {
  mkdir -p lib/images lib/tags
  run "$PROJECT_ROOT/sil" LIBRARY=lib
  assert_success
  run cat lib/.tmp/library.owner
  assert_line --index 3 "sil LIBRARY=lib"
}

# bats test_tags=REQ-12
@test "help needs no lock" {
  mkdir -p lib/images lib/tags
  startHolder lib
  run "$PROJECT_ROOT/sil" LIBRARY=lib --help
  kill -9 "$holderPid" 2> /dev/null || :
  assert_success
}

# bats test_tags=REQ-12
@test "running the same manifest twice leaves the first run's logs alone" {
  mkdir -p lib/images lib/tags work
  cp "$PROJECT_ROOT/test/data/images/plasma.png" work/
  printf 'LIBRARY=%s\nplasma.png\n' "$TEST_SANDBOX/lib" > work/m.txt
  printf 'from the first run\n' | tee work/m.txt.err > work/m.txt.md
  startHolder lib
  run "$PROJECT_ROOT/sil" work/m.txt
  kill -9 "$holderPid" 2> /dev/null || :
  assert_failure
  assert_output --partial "Library is in use by another sil"
  run cat work/m.txt.err
  assert_output "from the first run"
  run cat work/m.txt.md
  assert_output "from the first run"
}

# bats test_tags=REQ-12
@test "a manifest inside a locked library leaves its logs alone" {
  mkdir -p lib/images lib/tags
  cp "$PROJECT_ROOT/test/data/images/plasma.png" lib/
  printf 'plasma.png\n' > lib/m.txt
  printf 'from the first run\n' | tee lib/m.txt.err > lib/m.txt.md
  startHolder lib
  run "$PROJECT_ROOT/sil" lib/m.txt
  kill -9 "$holderPid" 2> /dev/null || :
  assert_failure
  assert_output --partial "Library is in use by another sil"
  run cat lib/m.txt.err
  assert_output "from the first run"
}

## Modes of everything real in a library, one distinct "<type> <mode>" per line.
## Only what SHARED governs: .tmp's temp files are SIL's own business
libModes() {
  find "$1" -path "$1/.tmp" -prune -o \( -type f -o -type d \) -printf '%y %m\n' | sort -u
}

# bats test_tags=REQ-13
@test "a library is readable only by its owner by default" {
  run "$PROJECT_ROOT/sil" LIBRARY=lib TAG=Dog "$PROJECT_ROOT/test/data/images/plasma.png"
  assert_success
  run libModes lib
  assert_output "d 700
f 600"
}

# bats test_tags=REQ-13
@test "SHARED makes a new library readable by everyone" {
  run "$PROJECT_ROOT/sil" LIBRARY=lib SHARED TAG=Dog "$PROJECT_ROOT/test/data/images/plasma.png"
  assert_success
  run libModes lib
  assert_output "d 755
f 644"
}

# bats test_tags=REQ-13
@test "SHARED in a library's sil.conf applies to images added later" {
  run "$PROJECT_ROOT/sil" LIBRARY=lib
  chmod -R go+rX lib
  echo "SHARED=on" >> lib/sil.conf
  run "$PROJECT_ROOT/sil" LIBRARY=lib TAG=Dog "$PROJECT_ROOT/test/data/images/plasma.png"
  assert_success
  run libModes lib
  assert_output "d 755
f 644"
}

# bats test_tags=REQ-06,REQ-13
@test "a manifest can't set SHARED, or write it to a retry file" {
  mkdir -p lib/images lib/tags
  printf 'SHARED=on\nno-such-file.png\n' > lib/m.txt
  run "$PROJECT_ROOT/sil" lib/m.txt
  assert_failure
  assert_output --partial "SHARED can't be set in a manifest"
  assert_file_exists lib/m.txt.err
  run grep -c SHARED lib/m.txt.err
  assert_output 0
}

# bats test_tags=UI-01
@test "sil halts with instructions when no library is known" {
  run "$PROJECT_ROOT/sil" https://example.com/a.jpg
  assert_failure
  assert_output --partial "No image library found"
}

# bats test_tags=REQ-08
@test "sil adds images inside a library, summarizes, and fails if any fail" {
  mkdir -p lib/images lib/tags
  cd lib
  run "$PROJECT_ROOT/sil" TAG=Test "$PROJECT_ROOT/test/data/images/plasma.png" missing.jpg
  assert_failure 1
  assert_output --partial "Library: $TEST_SANDBOX/lib"
  assert_output --partial "[ADDED]"
  assert_output --regexp "Done: 1 ADDED, \+1 TAGGED\. [0-9]+ seconds?"
  assert_output --partial "1 failed: 1 NOFILE"
}

# bats test_tags=REQ-06
@test "sil runs a manifest" {
  mkdir -p lib/images lib/tags
  cp "$PROJECT_ROOT/test/data/images/plasma.png" .
  printf 'TAG=FromManifest\nplasma.png\n' > m.txt
  run "$PROJECT_ROOT/sil" LIBRARY=lib m.txt
  assert_success
  assert_output --partial "Manifest: m.txt"
  run find lib/tags/FromManifest -type l
  assert_output --regexp '\.png$'
}

# bats test_tags=REQ-06
@test "sil takes the library from a manifest when none is given" {
  cp "$PROJECT_ROOT/test/data/images/plasma.png" .
  printf 'LIBRARY=%s\nTAG=Fine\nplasma.png\n' "$TEST_SANDBOX/fromManifest" > m.txt
  run "$PROJECT_ROOT/sil" m.txt
  assert_success
  assert_output --partial "Library: to be set by the manifest"
  assert_output --partial "[ADDED]"
  assert_dir_exists fromManifest/tags/Fine
}

# bats test_tags=REQ-06
@test "sil takes the library from the manifest's location when none is given" {
  mkdir -p lib/images lib/tags lib/lists
  cp "$PROJECT_ROOT/test/data/images/plasma.png" lib/lists/
  printf 'TAG=Fine\nplasma.png\n' > lib/lists/m.txt
  run "$PROJECT_ROOT/sil" lib/lists/m.txt
  assert_success
  assert_output --partial "Library: $TEST_SANDBOX/lib (contains this manifest)"
  assert_dir_exists lib/tags/Fine
}

# bats test_tags=REQ-02,REQ-06
@test "the manifest's location beats ~/.sil.conf, but not the command line" {
  mkdir -p lib/images lib/tags conf/images conf/tags cli/images cli/tags
  cp "$PROJECT_ROOT/test/data/images/plasma.png" lib/
  printf 'plasma.png\n' > lib/m.txt
  echo "LIBRARY=$TEST_SANDBOX/conf" > "$HOME/.sil.conf"
  run "$PROJECT_ROOT/sil" lib/m.txt
  assert_success
  run find lib/images conf/images -type f -name '*.png'
  assert_output --partial "lib/images/"
  refute_output --partial "conf/images/"
  run "$PROJECT_ROOT/sil" LIBRARY=cli lib/m.txt
  assert_success
  run find cli/images -type f -name '*.png'
  assert_output --partial "cli/images/"
}

# bats test_tags=REQ-06
@test "sil still needs a library for URIs outside manifests" {
  cp "$PROJECT_ROOT/test/data/images/plasma.png" .
  printf 'LIBRARY=%s\nplasma.png\n' "$TEST_SANDBOX/fromManifest" > m.txt
  run "$PROJECT_ROOT/sil" plasma.png
  assert_failure
  assert_output --partial "No image library found"
  run "$PROJECT_ROOT/sil" m.txt plasma.png
  assert_failure
  assert_output --partial "No image library found"
}

# bats test_tags=REQ-11
@test "sil LINK makes a tag alias without any URIs" {
  run "$PROJECT_ROOT/sil" LIBRARY=lib 'LINK=Politics -> Meme/Politics'
  assert_success
  assert_output --partial "Linked: Politics -> Meme/Politics"
  refute_output --partial "nothing more to do"
  assert_link_exists lib/tags/Politics
}

# bats test_tags=REQ-11
@test "sil SEEALSO links tags without any URIs" {
  run "$PROJECT_ROOT/sil" LIBRARY=lib 'SEEALSO=Happy days -> Sad times'
  assert_success
  assert_output --partial "Linked: Happy days/See also - Sad times -> Sad times"
  refute_output --partial "nothing more to do"
  assert_link_exists "lib/tags/Happy days/See also - Sad times"
}

# bats test_tags=REQ-11
@test "sil TAGRENAME works without any URIs, and before a LINK given with it" {
  cp "$PROJECT_ROOT/test/data/images/plasma.png" .
  "$PROJECT_ROOT/sil" LIBRARY=lib TAG="Big Mose" plasma.png 2> /dev/null
  run "$PROJECT_ROOT/sil" LIBRARY=lib 'RENAMETAG=Big Mose -> Big Moose' \
    'LINK=Large Elk -> Big Moose'
  assert_success
  assert_output --partial "Renamed: Big Mose -> Big Moose"
  refute_output --partial "nothing more to do"
  assert_not_exists "lib/tags/Big Mose"
  assert_equal "$(readlink "lib/tags/Large Elk")" "Big Moose"
}

# bats test_tags=REQ-11
@test "sil REMAP works without any URIs, and applies before URIs given with it" {
  cp "$PROJECT_ROOT/test/data/images/plasma.png" .
  run "$PROJECT_ROOT/sil" LIBRARY=lib 'REMAP=Dog -> Animal/Canine'
  assert_success
  assert_output --partial "Remapped: Dog -> Animal/Canine"
  refute_output --partial "nothing more to do"
  run "$PROJECT_ROOT/sil" LIBRARY=lib 'REMAP=Cat -> Animal/Feline' TAG=cat plasma.png
  assert_success
  assert_output --partial "Tagged: Animal/Feline"
  assert_not_exists lib/tags/cat
}

# bats test_tags=REQ-11
@test "sil acts on a hand-edited remap file with nothing else to do" {
  cp "$PROJECT_ROOT/test/data/images/plasma.png" .
  "$PROJECT_ROOT/sil" LIBRARY=lib TAG=Dog plasma.png 2> /dev/null
  echo 'Dog -> Canine' > lib/RemappedTags.txt
  run "$PROJECT_ROOT/sil" LIBRARY=lib
  assert_success
  assert_output --partial "Moved 1 file from Dog to Canine"
  assert_not_exists lib/tags/Dog
}

# bats test_tags=REQ-11
@test "sil REMOVE and UNTAG act on stored images" {
  cp "$PROJECT_ROOT/test/data/images/plasma.png" .
  "$PROJECT_ROOT/sil" LIBRARY=lib TAG=A,B plasma.png 2> /dev/null
  run "$PROJECT_ROOT/sil" LIBRARY=lib UNTAG=a plasma.png
  assert_success
  assert_output --partial "Untagged: A"
  assert_not_exists lib/tags/A
  run "$PROJECT_ROOT/sil" LIBRARY=lib REMOVE plasma.png
  assert_success
  assert_output --partial "Done: 1 REMOVED"
  assert_not_exists lib/tags/B
}

# bats test_tags=UI-02
@test "sil writes nothing to STDOUT when processing images" {
  cp "$PROJECT_ROOT/test/data/images/plasma.png" .
  printf 'plasma.png\nmissing.png\n' > m.txt
  "$PROJECT_ROOT/sil" LIBRARY=lib plasma.png missing.png m.txt > out.txt 2> err.txt || true
  assert_file_not_empty err.txt
  assert_file_empty out.txt
}

# bats test_tags=REQ-06
@test "manifests given together don't share settings" {
  cp "$PROJECT_ROOT/test/data/images/plasma.png" .
  convert -size 64x64 -seed 3 plasma:fractal other.png
  printf 'TAG=First\nplasma.png\n' > a.txt
  printf 'other.png\n' > b.txt
  run "$PROJECT_ROOT/sil" LIBRARY=lib a.txt b.txt
  assert_success
  run find lib/tags/First lib/tags/Untagged -type l
  assert_equal "${#lines[@]}" 2
  assert_line --regexp "First/"
  assert_line --regexp "Untagged/"
}

# bats test_tags=REQ-02
@test "the command line beats the sil.conf of a library named by a manifest" {
  mkdir -p other/images other/tags
  printf 'THRESHOLD=70\n' > other/sil.conf
  printf 'LIBRARY=other\nTHRESHOLD=90\n' > m.txt
  run "$PROJECT_ROOT/sil" THRESHOLD=55 m.txt
  assert_output --partial "THRESHOLD = 90, was 55"
}

# bats test_tags=REQ-08,REQ-11
@test "with no terminal to ask at, a manifest's LINK halts but still reports" {
  cp "$PROJECT_ROOT/test/data/images/plasma.png" .
  printf 'TAG=Old\nplasma.png\nLINK=Old -> New/Old\nmissing.png\n' > m.txt
  run setsid -w "$PROJECT_ROOT/sil" LIBRARY=lib m.txt < /dev/null
  assert_failure 1
  assert_output --partial "no terminal to ask at"
  assert_output --partial "Report: m.txt.md"
  assert_file_contains m.txt.md '^| ADDED | '
  assert_file_contains m.txt.md 'SIL needs an answer'
  [[ ! -L lib/tags/Old ]]
}

# --- sharing a library with git (REQ-10) -------------------------------
# bats file_tags=REQ-10

## Commit everything in a library
commitAll() {
  git -C "$1" add -A
  git -C "$1" -c user.name=Test -c user.email=test@example.invalid \
    commit -q -m "$2"
}

@test "two clones that add different images merge into a consistent library" {
  convert -size 64x64 -seed 1 plasma:fractal first.png
  convert -size 64x64 -seed 2 plasma:fractal second.png
  cp "$PROJECT_ROOT/test/data/images/plasma.png" .
  "$PROJECT_ROOT/sil" LIBRARY=origin plasma.png 2> /dev/null
  git init -q origin
  commitAll origin start
  git clone -q origin clone
  "$PROJECT_ROOT/sil" LIBRARY=origin TAG=First first.png 2> /dev/null
  commitAll origin first
  "$PROJECT_ROOT/sil" LIBRARY=clone TAG=Second second.png 2> /dev/null
  commitAll clone second
  git -C clone -c user.name=Test -c user.email=test@example.invalid \
    pull -q --no-rebase --no-edit
  run "$PROJECT_ROOT/sil" LIBRARY=clone CHECK
  assert_success
  assert_output --partial "No problems found in 3 stored images"
  run grep -cv '^#' clone/images/sources.txt
  assert_output 3
}

@test "a library still passes CHECK after it is moved" {
  cp "$PROJECT_ROOT/test/data/images/plasma.png" .
  "$PROJECT_ROOT/sil" LIBRARY=lib TAG=Animal/Dog plasma.png 2> /dev/null
  mkdir elsewhere
  mv lib elsewhere/renamed
  run "$PROJECT_ROOT/sil" LIBRARY=elsewhere/renamed CHECK
  assert_success
  assert_output --partial "No problems found in 1 stored images"
}

# --- Image layout (REQ-05) ----------------------------------------------
# bats file_tags=REQ-05

## A library of one tagged image, in image layout 1
oldLibrary() {
  "$PROJECT_ROOT/sil" LIBRARY=lib TAG=Dog "$PROJECT_ROOT/test/data/images/plasma.png" 2> /dev/null
  toLayout1 lib
  find lib -path lib/.tmp -prune -o -printf '%p %y %l\n' | LC_ALL=C sort > before.txt
}

## Fail if the library has changed since oldLibrary
assertUnchanged() {
  find lib -path lib/.tmp -prune -o -printf '%p %y %l\n' | LC_ALL=C sort > after.txt
  assert_files_equal before.txt after.txt
}

@test "sil won't change a library in an older image layout" {
  oldLibrary
  run "$PROJECT_ROOT/sil" LIBRARY=lib TAG=Cat "$PROJECT_ROOT/test/data/images/animated.gif"
  assert_failure
  assert_output --partial "This library stores its images in an older layout"
  assert_output --partial "sil LIBRARY='$TEST_SANDBOX/lib' REBUILD"
  assert_output --partial "Update sil on every computer sharing the library"
  assertUnchanged
}

@test "sil CHECK on an older layout only checks, even with images given" {
  oldLibrary
  run "$PROJECT_ROOT/sil" LIBRARY=lib CHECK "$PROJECT_ROOT/test/data/images/animated.gif"
  assert_failure
  assert_output --partial "1 images are stored in the older images/xx/yy/ layout"
  assert_output --partial "Nothing more was done"
  assertUnchanged
}

@test "sil REBUILD moves an older layout, then adds images given with it" {
  oldLibrary
  run "$PROJECT_ROOT/sil" LIBRARY=lib REBUILD TAG=Cat "$PROJECT_ROOT/test/data/images/animated.gif"
  assert_success
  assert_output --partial "Library now uses image layout 2"
  run find lib/images -mindepth 2 -type f -name '*.*'
  assert_line --regexp '^lib/images/[0-9a-f]{2}/[0-9a-f]{40}\.png$'
  assert_line --regexp '^lib/images/[0-9a-f]{2}/[0-9a-f]{40}\.gif$'
  run find lib/tags -xtype l
  assert_output ""
  run "$PROJECT_ROOT/sil" LIBRARY=lib CHECK
  assert_success
}

@test "sil won't use a library from a newer SIL, even to REBUILD it" {
  oldLibrary
  printf 'layout 3\n' > lib/images/layout.txt
  find lib -path lib/.tmp -prune -o -printf '%p %y %l\n' | LC_ALL=C sort > before.txt
  run "$PROJECT_ROOT/sil" LIBRARY=lib REBUILD
  assert_failure
  assert_output --partial "made by a newer version of SIL"
  assert_output --partial "layouts up to 2"
  assertUnchanged
}

@test "a manifest can't switch to a library in an older image layout" {
  oldLibrary
  "$PROJECT_ROOT/sil" LIBRARY=other 2> /dev/null
  printf 'LIBRARY=%s\n%s\n' "$TEST_SANDBOX/lib" "$PROJECT_ROOT/test/data/images/animated.gif" > m.txt
  run "$PROJECT_ROOT/sil" LIBRARY=other m.txt
  assert_failure
  assert_output --partial "This library stores its images in an older layout"
  assertUnchanged
}

# bats file_tags=REQ-01,TAG-01
@test "CLEANTREE on the command line cleans the library's tags" {
  local plasma="$PROJECT_ROOT/test/data/images/plasma.png"
  "$PROJECT_ROOT/sil" LIBRARY=lib TAG=Animal,Animal/Dog "$plasma" 2> /dev/null
  assert_dir_exists lib/tags/Animal/Dog
  [[ -n "$(find lib/tags/Animal -maxdepth 1 -type l)" ]]
  run "$PROJECT_ROOT/sil" LIBRARY=lib CLEANTREE
  assert_success
  assert_output --partial "CLEANTREE: removed 1 redundant parent tags from 1 images"
  [[ -z "$(find lib/tags/Animal -maxdepth 1 -type l)" ]]
}

# bats test_tags=REQ-06
@test "CLEANTREE in a manifest is ignored with a warning" {
  printf '%s\n' "CLEANTREE" "$PROJECT_ROOT/test/data/images/plasma.png" > m.txt
  run "$PROJECT_ROOT/sil" LIBRARY=lib m.txt
  assert_success
  assert_output --partial "CLEANTREE can't be set in a manifest"
}

# --- NAME (REQ-16) ----------------------------------------------------
# bats file_tags=REQ-16

## Images in a folder with spaces in its name, and their own
spacedPics() {
  mkdir -p "my pics"
  cp "$PROJECT_ROOT/test/data/images/plasma.png" "my pics/Dog photo.png"
  cp "$PROJECT_ROOT/test/data/images/animated.gif" "my pics/Spinning  thing.gif"
}

@test "sil NAME names the image given, with spaces throughout" {
  spacedPics
  run "$PROJECT_ROOT/sil" "LIBRARY=my lib" "TAG=Big Dogs" "NAME=  Rex  the Dog" "my pics/Dog photo.png"
  assert_success
  assert_output --partial "Named: 'Rex the Dog'"
  assert_link_exists "my lib/tags/Big Dogs/Rex the Dog.png"
  [[ -e "my lib/tags/Big Dogs/Rex the Dog.png" ]]
}

@test "sil RENAME by short hash; NAME names only the first of several images" {
  spacedPics
  "$PROJECT_ROOT/sil" "LIBRARY=my lib" "my pics/Dog photo.png" 2> /dev/null
  run "$PROJECT_ROOT/sil" "LIBRARY=my lib" "RENAME=Duck" 85b903 "my pics/Spinning  thing.gif"
  assert_success
  assert_output --partial "NAME names one image: only the first of the 2 given"
  assert_output --partial "Named: 'Duck'"
  run find "my lib/tags/Untagged" -type l -printf '%f\n'
  assert_line "Duck.png"
  assert_line --regexp '^[0-9a-f]{40}\.gif$'
}

@test "sil NAME with only a manifest is ignored with a warning" {
  spacedPics
  printf '"In the list"\nDog photo.png\n' > "my pics/a list.txt"
  run "$PROJECT_ROOT/sil" "LIBRARY=my lib" "NAME=Lost" "my pics/a list.txt"
  assert_failure
  assert_output --partial "NAME ignored: it names one image, and no image was given"
  assert_link_exists "my lib/tags/Untagged/In the list.png"
}

@test "NAME in a conf file is ignored with a warning" {
  spacedPics
  "$PROJECT_ROOT/sil" "LIBRARY=my lib" 2> /dev/null
  printf 'NAME=Everything\n' >> "my lib/sil.conf"
  run "$PROJECT_ROOT/sil" "LIBRARY=my lib" "my pics/Dog photo.png"
  assert_output --partial "NAME"
  assert_output --partial "applies to individual images"
  [[ ! -f "my lib/images/names.txt" ]]
}

## Run sil at a pseudo terminal, answering with the finite text $1. The
## command is quoted with printf %q, as script runs it through a shell
silAtTerminal() {
  command -v script > /dev/null || skip "script (bsdutils) is not installed"
  local answers="$1" cmd
  shift
  cmd="$(printf '%q ' "$PROJECT_ROOT/sil" "$@")"
  printf '%b' "$answers" | timeout 120 script -qec "$cmd" /dev/null
}

@test "at a terminal, a DUPE bringing a new name asks: N keeps, Y renames" {
  spacedPics
  "$PROJECT_ROOT/sil" "LIBRARY=my lib" "TAG=Big Dogs" "NAME=Old name" "my pics/Dog photo.png" 2> /dev/null
  cp "my pics/Dog photo.png" "my pics/Same dog, again.png"
  run silAtTerminal 'n\n' "LIBRARY=my lib" "NAME=New name" "my pics/Same dog, again.png"
  assert_success
  assert_output --partial "Rename it from 'Old name' to 'New name'? [Y/N]"
  assert_output --partial "Name kept: 'Old name'"
  assert_link_exists "my lib/tags/Big Dogs/Old name.png"
  run silAtTerminal 'what\ny\n' "LIBRARY=my lib" "NAME=New name" "my pics/Same dog, again.png"
  assert_success
  assert_output --partial "Named: 'New name' (was 'Old name')"
  assert_link_exists "my lib/tags/Big Dogs/New name.png"
  assert_link_not_exists "my lib/tags/Big Dogs/Old name.png"
}

# --- HEADLESS ---------------------------------------------------------

@test "sil HEADLESS with no terminal leaves a LINK undone, rather than halting" {
  mkdir -p "my pics"
  cp "$PROJECT_ROOT/test/data/images/plasma.png" "my pics/Dog photo.png"
  "$PROJECT_ROOT/sil" "LIBRARY=my lib" "TAG=Big Dogs" "my pics/Dog photo.png" 2> /dev/null
  run setsid -w "$PROJECT_ROOT/sil" "LIBRARY=my lib" HEADLESS "LINK=Big Dogs -> Large Dogs" < /dev/null
  assert_failure 1
  assert_output --partial "Not asked, as HEADLESS is set"
  assert_output --partial "No changes made: LINK Big Dogs -> Large Dogs"
  [[ ! -L "my lib/tags/Big Dogs" ]]
}

@test "HEADLESS is refused in a library's sil.conf, but allowed in ~/.sil.conf" {
  "$PROJECT_ROOT/sil" "LIBRARY=my lib" 2> /dev/null
  printf 'HEADLESS\n' >> "my lib/sil.conf"
  run "$PROJECT_ROOT/sil" "LIBRARY=my lib"
  assert_output --partial "it suits the person running sil, not the library; set it in ~/.sil.conf"
  assert_output --partial "HEADLESS = 0"
  sed -i '/^HEADLESS$/d' "my lib/sil.conf"
  printf 'HEADLESS\n' > "$HOME/.sil.conf"
  run "$PROJECT_ROOT/sil" "LIBRARY=my lib"
  assert_output --partial "HEADLESS = 1"
}
