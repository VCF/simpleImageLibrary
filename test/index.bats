#!/usr/bin/env bats
## Tests for src/index.sh

# Each bats test runs in its own subshell, which is intended, and SIL_*
# parameters are read by the sourced code
# shellcheck disable=SC2030,SC2031,SC2034

load test_helper

setup() {
  setup_sandbox
  myDir="$PROJECT_ROOT"
  source "$PROJECT_ROOT/src/utils.sh"
  srcLib "index"
  srcLib "library"
  SIL_LIBRARY="$TEST_SANDBOX/lib"
  initLibrary "$SIL_LIBRARY" 2> /dev/null
  DATA="$PROJECT_ROOT/test/data/images"
}

teardown() {
  teardown_sandbox
}

# bats file_tags=REQ-05
@test "storeImage stores under the file hash and indexes it" {
  storeImage "$DATA/plasma.png" hash
  assert_equal "$hash" "$(sha1sum "$DATA/plasma.png" | cut -c1-40)"
  assert_file_exists "lib/images/${hash:0:2}/$hash.png"
  indexHas "$hash"
  run grep -c "^$hash " lib/images/fingerprints.txt
  assert_output 1
  run head -n 1 lib/images/fingerprints.txt
  assert_output --partial "SIL fingerprint index"
}

@test "storeImage uses the content's format for the suffix" {
  convert "$DATA/plasma.png" webp:disguised.jpg
  storeImage disguised.jpg hash
  assert_file_exists "lib/images/${hash:0:2}/$hash.webp"
}

@test "storeImage twice keeps one file and one index line" {
  storeImage "$DATA/plasma.png" hash
  storeImage "$DATA/plasma.png" hash
  run grep -c "^$hash " lib/images/fingerprints.txt
  assert_output 1
}

# bats test_tags=REQ-12
@test "a copy that fails part way leaves nothing under the stored name" {
  # shellcheck disable=SC2317,SC2329  # Called by storeImage
  cp() { head -c 10 "$2" > "$3"; return 1; }
  run storeImage "$DATA/plasma.png" hash
  assert_failure
  run find lib/images lib/.tmp -type f ! -name fingerprints.txt ! -name sources.txt ! -name layout.txt
  assert_output ""
}

# bats test_tags=REQ-12
@test "an image is only in place once complete" {
  ## The stored name must not exist until the copy has finished
  local real
  real="$(command -v cp)"
  # shellcheck disable=SC2329  # Called by storeImage
  cp() {
    "$real" "$@"
    run find lib/images -name '*.png'
    assert_output ""
  }
  storeImage "$DATA/plasma.png" hash
  assert_file_exists "lib/images/${hash:0:2}/$hash.png"
}

# bats test_tags=REQ-13
@test "SHARED sets a stored image's permissions, whatever its source's" {
  local mode
  for mode in 600 644 777; do
    rm -rf lib/images/??
    command cp "$DATA/plasma.png" source.png
    chmod "$mode" source.png
    SIL_SHARED=0
    storeImage source.png hash
    run stat -c %a "lib/images/${hash:0:2}/$hash.png"
    assert_output 600

    rm -rf lib/images/??
    SIL_SHARED=1
    storeImage source.png hash
    run stat -c %a "lib/images/${hash:0:2}/$hash.png"
    assert_output 644
    rm -f source.png
  done
}

# bats test_tags=REQ-13
@test "SHARED sets the index and sources file permissions" {
  SIL_SHARED=1
  indexAdd "$(printf 'a%.0s' {1..40})" "$(imageFingerprint "$DATA/plasma.png")"
  sourceAdd "$(printf 'a%.0s' {1..40})" https://example.com/a.png
  run stat -c %a lib/images/fingerprints.txt lib/images/sources.txt
  assert_output "644
644"
  SIL_SHARED=0
  indexRemove "$(printf 'a%.0s' {1..40})"
  sourcesRemove "$(printf 'a%.0s' {1..40})"
  run stat -c %a lib/images/fingerprints.txt lib/images/sources.txt
  assert_output "600
600"
}

@test "storeImage refuses non-images" {
  run storeImage "$DATA/not-an-image.jpg" hash
  assert_failure
  run grep -c -v '^#' lib/images/fingerprints.txt
  assert_output 0
}

@test "the index stays sorted by hash as images are added" {
  local f
  for f in plasma.png animated.gif transparent.png; do
    storeImage "$DATA/$f" hash
  done
  run diff <(grep -v '^#' lib/images/fingerprints.txt) \
    <(grep -v '^#' lib/images/fingerprints.txt | LC_ALL=C sort)
  assert_success
}

# bats test_tags=REQ-04
@test "temp files go in the library's .tmp folder" {
  ## An unusable system temp folder proves it isn't used
  export TMPDIR="$TEST_SANDBOX/no-such-dir"
  storeImage "$DATA/plasma.png" hash
  assert_dir_exists lib/.tmp
  assert_dir_not_exists "$TMPDIR"
  run find lib/.tmp -type f
  assert_output ""
}

@test "findStoredImage finds by hash whatever the suffix" {
  storeImage "$DATA/animated.gif" hash
  run findStoredImage "$hash"
  assert_output "$TEST_SANDBOX/lib/images/${hash:0:2}/$hash.gif"
  run findStoredImage "${hash^^}"
  assert_success
  run findStoredImage 0000000000000000000000000000000000000000
  assert_failure
  run findStoredImage "not-a-hash"
  assert_failure
}

@test "indexMatch finds a resized copy, closest first" {
  storeImage "$DATA/plasma.png" orig
  convert -size 320x240 -seed 99 plasma:fractal other.png
  storeImage other.png other
  convert "$DATA/plasma.png" -resize 50% half.png
  run indexMatch "$(imageFingerprint half.png)" 90
  assert_success
  assert_line --index 0 --regexp "^[0-9]+ $orig$"
  refute_output --partial "$other"
}

@test "indexMatch prints nothing for a new image or empty library" {
  rm lib/images/fingerprints.txt
  run indexMatch "$(imageFingerprint "$DATA/plasma.png")" 90
  assert_success
  assert_output ""
  storeImage "$DATA/plasma.png" hash
  convert -size 320x240 -seed 99 plasma:fractal other.png
  run indexMatch "$(imageFingerprint other.png)" 90
  assert_output ""
}

@test "indexMatch reports distances, applying the threshold" {
  ## Hand-built index: fingerprints 0, 12 and 13 bits from all-zero
  local zero
  zero="$(head -c 32 /dev/zero | base64 -w0)"
  indexWriteHeader lib/images/fingerprints.txt
  {
    printf 'a%.0s' {1..40}; printf ' ff0f%060d\n' 0
    printf 'b%.0s' {1..40}; printf ' ff1f%060d\n' 0
    printf 'c%.0s' {1..40}; printf ' %064d\n' 0
  } >> lib/images/fingerprints.txt
  run indexMatch "$zero" 95
  assert_line --index 0 "0 $(printf 'c%.0s' {1..40})"
  assert_line --index 1 "12 $(printf 'a%.0s' {1..40})"
  refute_output --partial bbbb
}

@test "sourcesOf lists only that image's sources" {
  local a=0123456789abcdef0123456789abcdef01234567
  local b=1123456789abcdef0123456789abcdef01234567
  sourceAdd "$a" "https://example.com/a b"
  sourceAdd "$a" some/dir/local.png
  sourceAdd "$b" https://example.com/other
  run sourcesOf "$a"
  assert_output "https://example.com/a b
file:local.png"
}

@test "sources run oldest to newest, kept so by rehashing and removal" {
  local a=bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb
  local b=aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa
  local c=cccccccccccccccccccccccccccccccccccccccc
  sourceAdd "$a" https://example.com/z
  sourceAdd "$b" https://example.com/y
  sourceAdd "$a" https://example.com/x
  sourceAdd "$c" https://example.com/w
  run grep -v '^#' lib/images/sources.txt
  assert_output "$a https://example.com/z
$b https://example.com/y
$a https://example.com/x
$c https://example.com/w"
  ## A merge can repeat a line; any rewrite drops the repeat
  printf '%s https://example.com/y\n' "$b" >> lib/images/sources.txt
  printf '%s %s\n' "$a" "$c" > map.txt
  sourcesRehash map.txt
  sourcesRemove "$b"
  run grep -v '^#' lib/images/sources.txt
  assert_output "$c https://example.com/z
$c https://example.com/x
$c https://example.com/w"
}

@test "sourcesHandOver puts sources before the other image's own, without repeats" {
  local a=bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb
  local b=aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa
  local c=cccccccccccccccccccccccccccccccccccccccc
  sourceRecord "$a" "https://example.com/a  one"
  sourceRecord "$c" https://example.com/other
  sourceRecord "$b" https://example.com/first
  sourceRecord "$b" https://example.com/shared
  ## Shared, and listed for $a last: $b's own newest must stay its newest
  sourceRecord "$a" https://example.com/shared
  sourceRecord "$a" 'file:back\slash.png'
  localSourceRecord "$b" "/my  pics/b.png"
  localSourceRecord "$a" "/my  pics/a.png"
  sourcesHandOver "$a" "$b"
  run grep -v '^#' lib/images/sources.txt
  assert_output "$c https://example.com/other
$b https://example.com/a  one
$b file:back\\slash.png
$b https://example.com/first
$b https://example.com/shared"
  run localSourcesOf "$b"
  assert_output "/my  pics/a.png
/my  pics/b.png"
  run localSourcesOf "$a"
  assert_output ""
}

@test "sourcesHandOver to an image with no sources keeps their order" {
  local a=bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb
  local b=aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa
  sourceRecord "$a" https://example.com/z
  sourceRecord "$a" https://example.com/x
  sourcesHandOver "$a" "$b"
  run sourcesOf "$b"
  assert_output "https://example.com/z
https://example.com/x"
  assert_file_not_exists lib/images/localSources.txt
  ## Nothing to give is no failure, and changes nothing
  cp lib/images/sources.txt before.txt
  sourcesHandOver "$a" "$b"
  assert_files_equal before.txt lib/images/sources.txt
}

@test "sourceRecord keeps a source as recorded; sourceAdd records it first" {
  local h=0123456789abcdef0123456789abcdef01234567
  sourceRecord "$h" file:cat.jpg
  sourceAdd "$h" /some/where/cat.jpg
  sourceRecord "$h" https://example.com/cat.jpg
  run sourcesOf "$h"
  assert_output $'file:cat.jpg\nhttps://example.com/cat.jpg'
}

# --- full paths of local sources -------------------------------------

## The entries of the local sources file
localLines() {
  grep -v '^#' lib/images/localSources.txt
}

@test "localSourceAdd records absolute paths once each, oldest first" {
  local a=0123456789abcdef0123456789abcdef01234567
  local b=1123456789abcdef0123456789abcdef01234567
  mkdir -p "My  Pics/sub"
  touch "My  Pics/a  cat.png" "My  Pics/b.png"
  localSourceAdd "$a" "My  Pics/a  cat.png"
  localSourceAdd "$b" "$TEST_SANDBOX/My  Pics/b.png"
  cd "My  Pics/sub"
  localSourceAdd "$a" "./../b.png"
  localSourceAdd "$a" "$TEST_SANDBOX/My  Pics/a  cat.png"
  cd "$TEST_SANDBOX"
  run localLines
  assert_output "$a $TEST_SANDBOX/My  Pics/a  cat.png
$b $TEST_SANDBOX/My  Pics/b.png
$a $TEST_SANDBOX/My  Pics/b.png"
  run localSourcesOf "$a"
  assert_output "$TEST_SANDBOX/My  Pics/a  cat.png
$TEST_SANDBOX/My  Pics/b.png"
}

@test "localSourceAdd keeps symlinks as given, and paths that reach the file" {
  local h=0123456789abcdef0123456789abcdef01234567
  mkdir -p "real  one/deep" links
  touch "real  one/cat.png"
  ln -s "../real  one/cat.png" "links/my cat.png"
  ln -s "../real  one/deep" "links/in  deep"
  localSourceAdd "$h" "links/my cat.png"
  ## By text alone this would be links/cat.png, which doesn't exist
  localSourceAdd "$h" "links/in  deep/../cat.png"
  run localSourcesOf "$h"
  assert_output "$TEST_SANDBOX/links/my cat.png
$TEST_SANDBOX/links/in  deep/../cat.png"
}

@test "a path with a line break isn't recorded, with a note" {
  local h=0123456789abcdef0123456789abcdef01234567
  mkdir -p $'two\nlines'
  touch $'two\nlines/cat.png'
  run localSourceAdd "$h" $'two\nlines/cat.png'
  assert_success
  assert_output --partial "[i] Full path not recorded, as it holds a line break"
  assert_file_not_exists lib/images/localSources.txt
}

@test "sourcesRehash and sourcesRemove act on local paths without a sources line" {
  local a=aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa
  local b=bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb
  local c=cccccccccccccccccccccccccccccccccccccccc
  localSourceRecord "$a" "/my  pics/a.png"
  localSourceRecord "$b" "/my  pics/b.png"
  localSourceRecord "$c" "/my  pics/a.png"
  printf '%s %s\n' "$a" "$c" > map.txt
  sourcesRehash map.txt
  run localLines
  assert_output "$c /my  pics/a.png
$b /my  pics/b.png"
  sourcesRemove "$c"
  run localLines
  assert_output "$b /my  pics/b.png"
}

# bats test_tags=REQ-10
@test "git ignores the local paths, in a new library and an older one" {
  local h=0123456789abcdef0123456789abcdef01234567
  git -C lib init -q
  localSourceRecord "$h" "/my  pics/a.png"
  assert_files_equal lib/.gitignore "$PROJECT_ROOT/templates/gitignore"
  run git -C lib status --porcelain --untracked-files=all
  refute_output --partial localSources
  ## An older library, whose .gitignore also lacks a final newline
  rm lib/images/localSources.txt
  printf '.tmp/' > lib/.gitignore
  localSourceRecord "$h" "/my  pics/a.png"
  run cat lib/.gitignore
  assert_output ".tmp/
/images/localSources.txt"
  run git -C lib check-ignore images/localSources.txt
  assert_success
}

# bats test_tags=REQ-10
@test "no path is recorded if .gitignore can't list the file" {
  local h=0123456789abcdef0123456789abcdef01234567
  rm lib/.gitignore
  mkdir lib/.gitignore
  run localSourceRecord "$h" "/my  pics/a.png"
  assert_failure
  assert_output --partial "[!] Full path of the source not recorded"
  assert_file_not_exists lib/images/localSources.txt
}

# --- finding an image by the start of its hash -----------------------
# bats file_tags=REQ-15

## Make stand-in stored images, named by the hashes given
fakeStored() {
  local h
  for h in "$@"; do
    mkdir -p "lib/images/${h:0:2}"
    : > "lib/images/${h:0:2}/$h.avif"
  done
}

@test "findStoredPrefix finds an image by a fragment or full hash, any case" {
  local a=106b9886c901a515505b1ede4cc08c91c2ab3ff8 b=106c000000000000000000000000000000000000
  fakeStored "$a" "$b"
  findStoredPrefix 106B9886C90 found
  assert_equal "$found" "$SIL_LIBRARY/images/10/$a.avif"
  findStoredPrefix "$b" found
  assert_equal "$found" "$SIL_LIBRARY/images/10/$b.avif"
}

@test "findStoredPrefix fails when several images match, listing them" {
  local a=106b9886c901a515505b1ede4cc08c91c2ab3ff8 b=106c000000000000000000000000000000000000
  fakeStored "$a" "$b"
  run findStoredPrefix 106
  assert_failure
  assert_output --partial "2 images have a hash starting '106'"
  assert_output --partial "$a.avif"
  assert_output --partial "$b.avif"
  run findStoredPrefix 1
  assert_failure
  assert_output --partial "2 images have a hash starting '1'"
}

@test "findStoredPrefix fails when nothing matches, or the fragment isn't hex" {
  fakeStored 106b9886c901a515505b1ede4cc08c91c2ab3ff8
  run findStoredPrefix 107
  assert_failure
  assert_output --partial "No image in the library has a hash starting '107'"
  run findStoredPrefix 10x
  assert_failure
  assert_output --partial "Not an image hash or the start of one: '10x'"
  run findStoredPrefix 106b9886c901a515505b1ede4cc08c91c2ab3ff80
  assert_failure
}

@test "findStoredPrefix finds images stored by storeImage, ignoring other files" {
  storeImage "$DATA/plasma.png" hash
  : > "lib/images/${hash:0:2}/${hash:0:6}-notes.txt"
  findStoredPrefix "${hash:0:6}" found
  assert_equal "$found" "$SIL_LIBRARY/images/${hash:0:2}/$hash.png"
}

# bats test_tags=REQ-05
@test "sourceHashes lists every stored image recording a source, oldest first" {
  local a b url='https://example.com/a\b  c.png'
  convert -size 20x20 xc:red a.png
  convert -size 20x20 xc:blue b.png
  storeImage a.png a
  storeImage b.png b
  sourceAdd 0123456789abcdef0123456789abcdef01234567 "$url"
  sourceAdd "$b" "$url"
  sourceAdd "$a" "$url"
  sourceAdd "$a" "$url/more"
  run sourceHashes "$(sourcesFile)" "$url"
  assert_success
  assert_output "$b
$a"
  run sourceLookup "$url"
  assert_output "$b"
  run sourceHashes "$SIL_LIBRARY/no such file.txt" "$url"
  assert_success
  assert_output ""
}
