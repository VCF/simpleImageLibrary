#!/usr/bin/env bats
## Tests for src/ingest.sh, through real downloads. URLs are served by a local
## Python web server, so no network access is needed. See fetch.bats for what
## is sent to curl and how its failures are reported

# Each bats test runs in its own subshell, which is intended, and SIL_*
# parameters are read by the sourced code
# shellcheck disable=SC2030,SC2031,SC2034

load test_helper

setup() {
  setup_sandbox
  myDir="$PROJECT_ROOT"
  source "$PROJECT_ROOT/src/utils.sh"
  srcLib "params"
  srcLib "ingest"
  srcLib "library"
  resetParams
  SIL_LIBRARY="$TEST_SANDBOX/lib"
  initLibrary "$SIL_LIBRARY" 2> /dev/null
  DATA="$PROJECT_ROOT/test/data/images"
}

teardown() {
  [[ -n "${SERVER_PID:-}" ]] && kill "$SERVER_PID" 2> /dev/null
  teardown_sandbox
}

## Serve the sandbox's www folder; sets URL to its base address
startServer() {
  mkdir -p www
  python3 -u -m http.server 0 --bind 127.0.0.1 --directory www > server.log 2>&1 &
  SERVER_PID=$!
  local i port
  for i in {1..50}; do
    port="$(grep -o 'port [0-9]*' server.log | grep -o '[0-9]*' || true)"
    [[ -n "$port" ]] && break
    sleep 0.1
  done
  [[ -n "$port" ]] || { echo "The test web server did not start" >&2; return 1; }
  URL="http://127.0.0.1:$port"
}

## Fail if any temporary file was left behind
assert_no_temp_files() {
  [[ -d lib/.tmp ]] || return 0
  run find lib/.tmp -type f
  assert_output ""
}

# --- classification --------------------------------------------------
# bats file_tags=REQ-03

@test "uriKind tells URLs, hashes and paths apart" {
  run uriKind https://example.com/a.jpg
  assert_output url
  run uriKind 85B903EE6717F8B93AE17684CB4284638094A8EA
  assert_output hash
  run uriKind some/file.jpg
  assert_output path
  touch 85b903ee6717f8b93ae17684cb4284638094a8ea
  run uriKind 85b903ee6717f8b93ae17684cb4284638094a8ea
  assert_output path
}

# --- local files -----------------------------------------------------
# bats file_tags=REQ-03,REQ-08

@test "a local image is ADDED and tagged; no temp files remain" {
  SIL_TAG=Test
  run processURI "$DATA/plasma.png"
  assert_success
  assert_output --partial "[ADDED]"
  assert_output --partial "Tagged: Test"
  refute_output --partial "Tagged: Untagged"
  assert_not_exists lib/tags/Untagged
  run find lib/tags/Test -type l
  assert_output --regexp '\.png$'
  assert_no_temp_files
}

# bats test_tags=REQ-07
@test "a large image is shrunk (SHRINK)" {
  SIL_SHRINK=51200
  run processURI "$DATA/plasma.png"
  assert_success
  assert_output --partial "[SHRINK]"
  run find lib/images -name '*.jpg'
  assert_output --regexp '\.jpg$'
  assert_no_temp_files
}

# bats test_tags=REQ-07
@test "a shrunk image is a normal new image, known only by its stored file" {
  _silToday=2026-10-31
  SIL_SHRINK=51200
  processURI "$DATA/plasma.png" 2> /dev/null
  local hash="$_silLastHash"
  ## Named by the hash of the stored JPEG, not of the original
  assert_equal "$hash" "$(fileHash "$(findStoredImage "$hash")")"
  assert_link_exists "lib/tags/Date/2026/2026-10-31/$hash.jpg"
  assert_link_exists "lib/tags/Untagged/$hash.jpg"
  srcLib "maintain"
  run libraryCheck
  assert_success
  ## REQ-11: the original no longer identifies it, but the stored file does
  cp "$(findStoredImage "$hash")" stored.jpg
  SIL_REMOVE=1
  run processURI "$DATA/plasma.png"
  assert_failure
  assert_output --partial "[NOTSTORED]"
  run processURI stored.jpg
  assert_success
  assert_output --partial "[REMOVED]"
}

# bats test_tags=REQ-05
@test "a video URL is ADDED and stored with its own suffix" {
  startServer
  ffmpeg -v error -f lavfi -i testsrc=size=160x120:rate=10:duration=1 \
    -c:v libvpx-vp9 www/clip.webm
  run processURI "$URL/clip.webm"
  assert_success
  assert_output --partial "[ADDED]"
  run find lib/images -name '*.webm'
  assert_output --regexp '\.webm$'
  assert_no_temp_files
}

# bats test_tags=REQ-04
@test "a .gifv URL fetches its .mp4 video, and records the .gifv source" {
  startServer
  ffmpeg -v error -f lavfi -i testsrc=size=160x120:rate=10:duration=1 \
    -c:v libx264 -pix_fmt yuv420p -f mp4 www/clip.mp4
  echo '<html><video src="clip.mp4"></video></html>' > www/clip.gifv
  run processURI "$URL/clip.GIFV?s=1"
  assert_success
  assert_output --partial "[ADDED]"
  assert_output --partial "$URL/clip.mp4?s=1"
  run find lib/images -name '*.mp4'
  assert_output --regexp '\.mp4$'
  run cat "$(sourcesFile)"
  assert_output --partial " $URL/clip.GIFV?s=1"
  assert_no_temp_files
}

# bats test_tags=REQ-05
@test "the same image again is a DUPE, and new tags go to the original" {
  processURI "$DATA/plasma.png" 2> /dev/null
  SIL_TAG=Again
  run processURI "$DATA/plasma.png"
  assert_success
  assert_output --partial "[DUPE]"
  assert_output --partial "(0 of 256 bits differ)"
  run find lib/images -type f -name '*.png'
  assert_line --index 0 --regexp 'png$'
  assert_equal "${#lines[@]}" 1
  run find lib/tags/Again -type l
  assert_output --regexp '\.png$'
}

# bats test_tags=REQ-05
@test "a resized copy is a DUPE of the original" {
  processURI "$DATA/plasma.png" 2> /dev/null
  convert "$DATA/plasma.png" -resize 50% half.png
  run processURI half.png
  assert_output --partial "[DUPE]"
}

@test "a hash URI is FOUND and tagged; an unknown one is NOHASH" {
  processURI "$DATA/plasma.png" 2> /dev/null
  local hash
  hash="$(sha1sum "$DATA/plasma.png" | cut -c1-40)"
  SIL_TAG=ByHash
  run processURI "${hash^^}"
  assert_success
  assert_output --partial "[FOUND]"
  assert_link_exists "lib/tags/ByHash/$hash.png"
  run processURI 0000000000000000000000000000000000000000
  assert_failure
  assert_output --partial "[NOHASH]"
}

@test "an unreadable local file is UNREADABLE" {
  (( EUID != 0 )) || skip "root can read any file"
  cp "$DATA/plasma.png" locked.png
  chmod 000 locked.png
  run processURI locked.png
  assert_failure
  assert_output --partial "[UNREADABLE]"
}

@test "local failures: NOFILE, NOTIMAGE, UNSUPPORTED, BADIMAGE" {
  run processURI missing.jpg
  assert_failure
  assert_output --partial "[NOFILE]"

  run processURI "$DATA/not-an-image.jpg"
  assert_output --partial "[NOTIMAGE] Not an image or audio (text/html)"

  printf '<svg xmlns="http://www.w3.org/2000/svg" width="9" height="9"/>' > pic.svg
  run processURI pic.svg
  assert_output --partial "[UNSUPPORTED] SVG images are not supported"

  convert "$DATA/plasma.png" whole.jpg
  head -c 3000 whole.jpg > cut.jpg
  run processURI cut.jpg
  assert_output --partial "[BADIMAGE]"
  assert_no_temp_files
}

# bats test_tags=REQ-05
@test "an image that can't be fingerprinted is BADIMAGE, leaving nothing behind" {
  # shellcheck disable=SC2317 # stand-in, called by ingestFile
  imageFingerprint() { return 1; }
  run processURI "$DATA/plasma.png"
  assert_failure
  assert_output --partial "[BADIMAGE] Could not be fingerprinted"
  assert_no_temp_files
  run grep -cv '^#' lib/images/fingerprints.txt
  assert_output 0
}

@test "an image that can't be written is STOREFAIL" {
  # shellcheck disable=SC2317 # stand-in, called by ingestFile
  storeImage() { return 1; }
  run processURI "$DATA/plasma.png"
  assert_failure
  assert_output --partial "[STOREFAIL] Could not write to the library"
  assert_no_temp_files
}

@test "an image that can't be removed is STOREFAIL" {
  # shellcheck disable=SC2317 # stand-in, called by updateStored
  removeImage() { return 1; }
  processURI "$DATA/plasma.png" 2> /dev/null
  SIL_REMOVE=1
  run processURI "$DATA/plasma.png"
  assert_failure
  assert_output --partial "[STOREFAIL] Could not remove"
}

@test "local files may have awkward names" {
  local name
  for name in "with space.png" "brackets[1].png" "percent%d.png" "-dash.png" "it's.png"; do
    ## To STDOUT, as ImageMagick would expand a % in the file name
    convert -size 64x64 -seed "${#name}" plasma:fractal png:- > "./$name"
    run processURI "$name"
    assert_success
    assert_output --partial "[ADDED]"
    grep -qF " file:$name" lib/images/sources.txt
  done
  assert_no_temp_files
}

@test "a path starting ~/ is in the home folder, whatever the base folder" {
  mkdir -p "$HOME/My  Pics"
  cp "$DATA/plasma.png" "$HOME/My  Pics/a  b.png"
  # shellcheck disable=SC2088  # SIL expands it
  run processURI "~/My  Pics/a  b.png" "$TEST_SANDBOX"
  assert_success
  assert_output --partial "[ADDED]"
  assert_equal "$(cut -d ' ' -f 2- lib/images/localSources.txt | tail -n 1)" "$HOME/My  Pics/a  b.png"
}

@test "relative paths resolve against a base folder" {
  mkdir sub
  cp "$DATA/plasma.png" sub/pic.png
  run processURI pic.png "$TEST_SANDBOX/sub"
  assert_success
  assert_output --partial "[ADDED]"
}

# --- URLs ------------------------------------------------------------
# bats file_tags=REQ-03,REQ-04,REQ-08

@test "a URL image is ADDED, whatever its URL looks like" {
  startServer
  cp "$DATA/plasma.png" www/picture
  run processURI "$URL/picture?utm_source=test"
  assert_success
  assert_output --partial "[ADDED]"
  run find lib/images -name '*.png'
  assert_output --regexp '\.png$'
  assert_no_temp_files
}

@test "URL failures: NOTFOUND, NOTIMAGE, UNREACHABLE, UNSUPPORTED" {
  startServer
  cp "$DATA/not-an-image.jpg" www/login.jpg
  run processURI "$URL/missing.jpg"
  assert_failure
  assert_output --partial "[NOTFOUND] HTTP 404"
  run processURI "$URL/login.jpg"
  assert_output --partial "[NOTIMAGE]"
  run processURI "http://127.0.0.1:1/a.jpg"
  assert_output --partial "[UNREACHABLE]"
  run processURI "ftp://example.com/a.jpg"
  assert_output --partial "[UNSUPPORTED]"
  assert_no_temp_files
}

# --- summary ---------------------------------------------------------
# bats file_tags=REQ-08

@test "outcomeSummary counts successes and failures" {
  processURI "$DATA/plasma.png" 2> /dev/null || true
  processURI "$DATA/plasma.png" 2> /dev/null || true
  processURI missing.jpg 2> /dev/null || true
  run outcomeSummary
  assert_output --partial "Done: 1 ADDED, 1 DUPE"
  assert_output --partial "1 failed: 1 NOFILE"
  ## No failed check, so no advice on settings
  refute_output --partial "To reload"
}

# bats test_tags=UI-04
@test "reloadAdvice gives nothing for failures that name no setting, however many" {
  run reloadAdvice "" "" ""
  assert_output ""
  run reloadAdvice "" SHRINK ""
  assert_line --index 0 "To reload failed images, try one or more of:"
}

# bats test_tags=UI-04
@test "outcomeSummary ends with advice on the settings failed checks name" {
  _silFailHints="SHRINKMINPSNR SHRINK"
  reportOutcome SHRINKFAIL "PSNR 20 dB <- below SHRINKMINPSNR"$'\n'"Second line" 2> /dev/null
  _silFailHints="SHRINK"
  reportOutcome SHRINKFAIL "Again" 2> /dev/null
  reportOutcome NOFILE "File not found" 2> /dev/null
  assert_equal "$_silFailHints" ""
  run outcomeSummary
  assert_line --index 1 --partial "3 failed: 1 NOFILE, 2 SHRINKFAIL"
  assert_line --index 2 --partial "[i] To reload failed images, try one or more of:"
  assert_line --index 3 "  * Increase SHRINK (target file size)"
  assert_line --index 4 --partial "  * Decrease SHRINKMINPSNR (similarity"
  assert_equal "${#lines[@]}" 5
}

# bats test_tags=UI-04
@test "an outcome's later lines are indented under its tag" {
  run reportOutcome SHRINKFAIL "First"$'\n'"Second"
  assert_line --index 0 --partial "  [!] [SHRINKFAIL] First"
  assert_line --index 1 --partial "        Second"
}

@test "outcomeSummary counts tags added and removed, not those already had" {
  SIL_TAG="A, B"
  processURI "$DATA/plasma.png" 2> /dev/null
  processURI "$DATA/plasma.png" 2> /dev/null
  run outcomeSummary
  assert_output --partial "Done: 1 ADDED, 1 DUPE, +2 TAGGED"
  SIL_TAG=C
  SIL_UNTAG="A, Absent"
  processURI "$DATA/plasma.png" 2> /dev/null
  run outcomeSummary
  assert_output --partial "Done: 1 ADDED, 1 DUPE, 1 FOUND, +3/-1 TAGGED"
  SIL_TAG=
  SIL_UNTAG='*'
  processURI "$DATA/plasma.png" 2> /dev/null
  run outcomeSummary
  assert_output --partial "+3/-3 TAGGED"
}

# --- sources and date tags -------------------------------------------
# bats file_tags=REQ-05

# bats test_tags=TAG-02
@test "a new image gets today's date tag; a DUPE does not" {
  _silToday=2026-10-31
  processURI "$DATA/plasma.png" 2> /dev/null
  run find lib/tags/Date -type l
  assert_output --regexp '2026-10-31/[0-9a-f]{40}\.png$'
  _silToday=2026-11-01
  processURI "$DATA/plasma.png" 2> /dev/null
  assert_dir_not_exists lib/tags/Date/2026/2026-11-01
}

# bats test_tags=TAG-02,TAG-03
@test "a DUPE of an image left with no date tag is dated, and Untagged without tags" {
  ## As if the run that stored it failed before tagging it
  _silToday=2026-10-31
  processURI "$DATA/plasma.png" 2> /dev/null
  find lib/tags -type l -name '*.png' -delete
  find lib/tags -mindepth 1 -type d -empty -delete
  _silToday=2026-11-01
  run processURI "$DATA/plasma.png"
  assert_success
  assert_output --partial "[DUPE]"
  assert_output --partial "Dated 2026-11-01, as it had no date tag"
  run find lib/tags -type l -name '*.png'
  assert_line --regexp '/Date/2026/2026-11-01/[0-9a-f]{40}\.png$'
  assert_line --regexp '/Untagged/[0-9a-f]{40}\.png$'
  ## Dated once: a further DUPE leaves it alone
  _silToday=2026-11-02
  run processURI "$DATA/plasma.png"
  refute_output --partial "Dated"
}

@test "sources: one line per distinct source, local files without folders" {
  mkdir -p a b
  cp "$DATA/plasma.png" a/pic.png
  cp "$DATA/plasma.png" b/pic.png
  cp "$DATA/plasma.png" other.png
  processURI a/pic.png 2> /dev/null
  processURI b/pic.png 2> /dev/null
  processURI other.png 2> /dev/null
  local hash
  hash="$(sha1sum "$DATA/plasma.png" | cut -c1-40)"
  run grep -v '^#' lib/images/sources.txt
  assert_output "$hash file:pic.png
$hash file:other.png"
}

@test "sources: URLs are recorded as given, a DUPE's too" {
  startServer
  cp "$DATA/plasma.png" www/one
  convert "$DATA/plasma.png" -resize 50% www/two
  processURI "$URL/one?x=1" 2> /dev/null
  processURI "$URL/two" 2> /dev/null
  processURI "$URL/one?x=1" 2> /dev/null
  run grep -v '^#' lib/images/sources.txt
  assert_equal "${#lines[@]}" 2
  assert_line --partial " $URL/one?x=1"
  assert_line --partial " $URL/two"
}

@test "local files have their full paths kept apart, for a DUPE too" {
  mkdir -p "a  dir" b
  cp "$DATA/plasma.png" "a  dir/my  pic.png"
  cp "$DATA/plasma.png" "b/my  pic.png"
  processURI "a  dir/my  pic.png" 2> /dev/null
  processURI "b/my  pic.png" 2> /dev/null
  processURI "b/my  pic.png" 2> /dev/null
  local hash
  hash="$(sha1sum "$DATA/plasma.png" | cut -c1-40)"
  run grep -v '^#' lib/images/sources.txt
  assert_output "$hash file:my  pic.png"
  run localSourcesOf "$hash"
  assert_output "$TEST_SANDBOX/a  dir/my  pic.png
$TEST_SANDBOX/b/my  pic.png"
}

@test "loading a file again gives a path to an image stored without one" {
  cp "$DATA/plasma.png" "my  pic.png"
  processURI "my  pic.png" 2> /dev/null
  rm lib/images/localSources.txt
  run processURI "my  pic.png"
  assert_output --partial "[DUPE]"
  run localSourcesOf "$(fileHash "my  pic.png")"
  assert_output "$TEST_SANDBOX/my  pic.png"
}

@test "URLs, failed files and a hash record no local path" {
  startServer
  cp "$DATA/plasma.png" www/pic
  echo "not an image" > "bad  one.png"
  processURI "$URL/pic" 2> /dev/null
  run processURI "bad  one.png"
  assert_failure
  processURI "$(fileHash www/pic)" 2> /dev/null
  assert_file_not_exists lib/images/localSources.txt
}

@test "a load goes on when .gitignore can't list the local paths" {
  rm lib/.gitignore
  mkdir lib/.gitignore
  run processURI "$DATA/plasma.png"
  assert_success
  assert_output --partial "[ADDED]"
  assert_output --partial "[!] Full path of the source not recorded"
  assert_file_not_exists lib/images/localSources.txt
  grep -q ' file:plasma.png$' lib/images/sources.txt
}

# bats test_tags=REQ-06
@test "a manifest's relative paths are recorded from its own folder" {
  mkdir -p "My  Lists/pics"
  cp "$DATA/plasma.png" "My  Lists/pics/a  pic.png"
  echo "pics/a  pic.png" > "My  Lists/to load.txt"
  run "$PROJECT_ROOT/sil" "LIBRARY=$SIL_LIBRARY" "My  Lists/to load.txt"
  assert_success
  run localSourcesOf "$(fileHash "My  Lists/pics/a  pic.png")"
  assert_output "$TEST_SANDBOX/My  Lists/pics/a  pic.png"
}

# bats test_tags=REQ-10
@test "full paths reach no file that git shares, or WebSIL's data" {
  mkdir -p "Secret  Folder"
  cp "$DATA/plasma.png" "Secret  Folder/small.png"
  convert "Secret  Folder/small.png" -resize 200% "Secret  Folder/big.png"
  printf 'small.png\nbig.png\n' > "Secret  Folder/list.txt"
  ## The full path given here is in the command line web/silStamp.js records
  "$PROJECT_ROOT/sil" "LIBRARY=$SIL_LIBRARY" KEEPLARGER GITWEB=on BUILDWEB \
    "$TEST_SANDBOX/Secret  Folder/list.txt" 2> /dev/null
  assert_file_contains lib/web/silStamp.js '"command":"sil LIBRARY=lib .* list.txt"'
  assert_file_exists lib/ReplacedImages.tsv
  assert_file_exists lib/web/imageData.js
  ## .tmp, which git ignores, has the lock's record of the command line
  run grep -rlF --exclude-dir=.tmp "Secret  Folder" lib
  assert_output lib/images/localSources.txt
}

# --- confirming a match (DUPEPSNR) -------------------------------------
# bats file_tags=REQ-05

## Make two unrelated pictures with alike fingerprints, both light above and
## dark below: "pale  sky.png", and "night  sky.png" with more pixels
makeLookalikes() {
  convert -size 320x240 gradient:white-gray80 "pale  sky.png"
  convert -size 640x480 gradient:gray20-black "night  sky.png"
  PALE="$(fileHash "pale  sky.png")"
  NIGHT="$(fileHash "night  sky.png")"
}

@test "an unrelated picture with a similar fingerprint is ADDED, with a note" {
  makeLookalikes
  processURI "pale  sky.png" 2> /dev/null
  run indexMatch "$(imageFingerprint "night  sky.png")" 90
  assert_output --regexp "^[0-9]+ $PALE$"
  run processURI "night  sky.png"
  assert_success
  assert_output --partial "[ADDED] ${NIGHT:0:12}"
  assert_output --regexp "Not a duplicate of ${PALE:0:12}: .*\([0-9]+ of 256 bits differs?\).*\(PSNR [0-9.]+ dB < DUPEPSNR 18\)"
  assert_exists "$(storedImagePath "$PALE" png)"
  assert_exists "$(storedImagePath "$NIGHT" png)"
  assert_no_temp_files
}

@test "KEEPLARGER never replaces an unrelated picture" {
  makeLookalikes
  processURI "pale  sky.png" 2> /dev/null
  SIL_KEEPLARGER=1
  run processURI "night  sky.png"
  assert_output --partial "[ADDED] ${NIGHT:0:12}"
  assert_exists "$(storedImagePath "$PALE" png)"
  assert_not_exists lib/ReplacedImages.tsv
}

@test "DUPEPSNR=0 takes the closest fingerprint, uncompared" {
  makeLookalikes
  processURI "pale  sky.png" 2> /dev/null
  # shellcheck disable=SC2317 # stand-in, called by comparePicture
  imagePsnr() { touch compared; return 1; }
  SIL_DUPEPSNR=0.0
  run processURI "night  sky.png"
  assert_output --regexp "\[DUPE\] ${PALE:0:12} - already in library \([0-9]+ of 256 bits differs?\)"
  assert_not_exists compared
}

@test "DUPEPSNR sets how closely a duplicate must match, reported with its PSNR" {
  processURI "$DATA/plasma.png" 2> /dev/null
  convert "$DATA/plasma.png" -quality 60 copy.jpg
  SIL_DUPEPSNR=99
  run processURI copy.jpg
  assert_output --partial "[ADDED]"
  assert_output --partial "dB < DUPEPSNR 99"
  convert "$DATA/plasma.png" -quality 50 another.jpg
  SIL_DUPEPSNR=18
  run processURI another.jpg
  assert_output --regexp "\[DUPE\] .* \(PSNR [0-9.]+ dB, [0-9]+ of 256 bits differs?\)"
  refute_output --partial "Not a duplicate"
}

@test "a later candidate can be the match, and those passed over aren't mentioned" {
  local hash="" bits="" psnr=""
  makeLookalikes
  storeImage "pale  sky.png" hash
  storeImage "$DATA/plasma.png" hash
  local plasma="$hash"
  convert "$DATA/plasma.png" -quality 60 copy.jpg
  hash=""
  confirmMatch copy.jpg copy.jpg "2 $PALE"$'\n'"9 $plasma" hash bits psnr 2> err.txt
  assert_equal "$hash" "$plasma"
  assert_equal "$bits" 9
  assert_regex "$psnr" '^PSNR [0-9.]+ dB$'
  run cat err.txt
  refute_output --partial "${PALE:0:12}"
}

@test "an identical stored file is the match, uncompared, though another is as close" {
  local hash="" bits="" psnr="unset" same
  convert "$DATA/plasma.png" -define png:compression-level=1 -set comment other same.png
  storeImage same.png same
  storeImage "$DATA/plasma.png" hash
  local plasma="$hash"
  hash=""
  # shellcheck disable=SC2317 # stand-in, called by comparePicture
  imagePsnr() { touch compared; return 1; }
  confirmMatch "$DATA/plasma.png" "$DATA/plasma.png" "0 $same"$'\n'"0 $plasma" hash bits psnr
  assert_equal "$hash" "$plasma"
  assert_equal "$bits" 0
  assert_equal "$psnr" ""
  assert_not_exists compared
}

@test "a similar image that can't be compared is not a match, with a warning" {
  processURI "$DATA/plasma.png" 2> /dev/null
  local stored="$_silLastHash"
  rm "$(storedImagePath "$stored" png)"
  convert "$DATA/plasma.png" -quality 60 copy.jpg
  run processURI copy.jpg
  assert_success
  assert_output --partial "[!] Could not compare with ${stored:0:12}"
  assert_output --partial "[ADDED]"
}

@test "the file is compared as fetched, before shrinking" {
  processURI "$DATA/plasma.png" 2> /dev/null
  local stored="$_silLastHash"
  convert "$DATA/plasma.png" -resize 200% big.png
  # shellcheck disable=SC2317 # stand-in, called by comparePicture
  imagePsnr() { fileHash "$1" > compared; echo 40.0; }
  SIL_MAXEDGE=100
  run processURI big.png
  assert_output --partial "[DUPE] ${stored:0:12} - already in library (PSNR 40.0 dB,"
  assert_equal "$(cat compared)" "$(fileHash big.png)"
}

## What the manifest of past duplicates relies on (REQ-19)
@test "REFETCH with a high REFETCHPSNR recovers a URL's lost picture, and replaces nothing" {
  makeLookalikes
  startServer
  cp "night  sky.png" www/lost
  convert "pale  sky.png" -resize 50% -quality 60 jpeg:www/copy
  processURI "pale  sky.png" 2> /dev/null
  sourceAdd "$PALE" "$URL/lost"
  sourceAdd "$PALE" "$URL/copy"
  SIL_REFETCH=1
  SIL_REFETCHPSNR=99
  run processURI "$URL/lost"
  assert_output --partial "[ADDED] ${NIGHT:0:12}"
  run processURI "$URL/copy"
  assert_output --partial "[DUPE] ${PALE:0:12}"
  assert_exists "$(storedImagePath "$PALE" png)"
  assert_not_exists lib/replacedWithHigherRes
}

# --- tagging unconfirmed matches (DUPETAG) -----------------------------
# bats file_tags=REQ-05

DUPETAG_DEFAULT="Check - Potential Duplicates"

@test "an image stored despite a similar fingerprint is given DUPETAG, as is the stored one" {
  makeLookalikes
  processURI "pale  sky.png" 2> /dev/null
  assert_link_exists "lib/tags/Untagged/$PALE.png"
  run processURI "night  sky.png"
  assert_success
  assert_output --partial "Tagged: $DUPETAG_DEFAULT"
  refute_output --partial "Untagged"
  assert_link_exists "lib/tags/$DUPETAG_DEFAULT/$NIGHT.png"
  assert_output --partial "Also tagged ${PALE:0:12}: $DUPETAG_DEFAULT"
  assert_link_exists "lib/tags/$DUPETAG_DEFAULT/$PALE.png"
  assert_not_exists "lib/tags/Untagged"
}

# bats test_tags=TAG-02,TAG-07
@test "a stored image given DUPETAG keeps its tags and date, and gets no TAG or AUTOTAG" {
  makeLookalikes
  SIL_TAG="Pale  Things/My Sky"
  processURI "pale  sky.png" 2> /dev/null
  rm -r lib/tags/Date
  dateTagImage "$PALE" 2020-02-03
  SIL_TAG="Typed  Tag" SIL_AUTOTAG="Auto Tag"
  run processURI "night  sky.png"
  assert_success
  assert_output --partial "Also tagged ${PALE:0:12}: $DUPETAG_DEFAULT"
  run userTagLinks "$PALE"
  assert_line --partial "/tags/Pale Things/My Sky/$PALE.png"
  assert_line --partial "/tags/$DUPETAG_DEFAULT/$PALE.png"
  assert_equal "${#lines[@]}" 2
  run find lib/tags/Date -name "$PALE.png"
  assert_output "lib/tags/Date/2020/2020-02-03/$PALE.png"
}

@test "DUPETAG's fields are filled once, from the new image, for every image given it" {
  makeLookalikes
  processURI "pale  sky.png" 2> /dev/null
  SIL_DUPETAG="Review/@BaseName, Look  Again"
  run processURI "night  sky.png"
  assert_success
  assert_output --partial "Also tagged ${PALE:0:12}: Review/night sky, Look Again"
  run ls "lib/tags/Review/night sky"
  assert_line "$PALE.png"
  assert_line "$NIGHT.png"
  assert_not_exists "lib/tags/Review/pale sky"
}

@test "every similar stored image is given DUPETAG, but one whose file is missing is skipped" {
  local grey gone
  makeLookalikes
  storeImage "pale  sky.png" PALE
  convert -size 320x240 gradient:white-gray70 "grey  sky.png"
  convert -size 320x240 gradient:white-gray75 "gone  sky.png"
  storeImage "grey  sky.png" grey
  storeImage "gone  sky.png" gone
  rm "$(storedImagePath "$gone" png)"
  run processURI "night  sky.png"
  assert_success
  assert_output --partial "Could not compare with ${gone:0:12}"
  assert_output --partial "Also tagged ${PALE:0:12}: $DUPETAG_DEFAULT"
  assert_output --partial "Also tagged ${grey:0:12}: $DUPETAG_DEFAULT"
  refute_output --partial "tagged ${gone:0:12}"
  refute_output --partial "Could not apply"
  run ls "lib/tags/$DUPETAG_DEFAULT"
  assert_equal "${#lines[@]}" 3
}

@test "no image passed over is given DUPETAG if a later one is confirmed" {
  makeLookalikes
  storeImage "pale  sky.png" PALE
  storeImage "night  sky.png" NIGHT
  convert "night  sky.png" -quality 60 "night  copy.jpg"
  # shellcheck disable=SC2317 # stand-in, called by ingestFile
  indexMatch() { printf '%s\n' "1 $PALE" "9 $NIGHT"; }
  run processURI "night  copy.jpg"
  assert_output --partial "[DUPE] ${NIGHT:0:12}"
  assert_not_exists "lib/tags/$DUPETAG_DEFAULT"
}

# bats test_tags=REQ-08
@test "tags given to stored images by DUPETAG are counted, but not those they had" {
  makeLookalikes
  "$PROJECT_ROOT/sil" LIBRARY=lib "pale  sky.png" 2> /dev/null
  run "$PROJECT_ROOT/sil" LIBRARY=lib "night  sky.png"
  assert_output --partial "+2 TAGGED"
  "$PROJECT_ROOT/sil" LIBRARY=lib REMOVE "$NIGHT" 2> /dev/null
  run "$PROJECT_ROOT/sil" LIBRARY=lib "night  sky.png"
  assert_output --partial "Also tagged ${PALE:0:12}: $DUPETAG_DEFAULT (existed)"
  assert_output --partial "+1 TAGGED"
}

# bats test_tags=TAG-03
@test "a DUPETAG whose field images don't have is given to neither image" {
  makeLookalikes
  processURI "pale  sky.png" 2> /dev/null
  SIL_DUPETAG="@Artist"
  run processURI "night  sky.png"
  assert_output --partial "Tagged: Untagged"
  refute_output --partial "Also tagged"
  assert_link_exists "lib/tags/Untagged/$PALE.png"
}

@test "with CLEANTREE, a stored image given DUPETAG loses its parent tag" {
  makeLookalikes
  SIL_TAG="Review"
  processURI "pale  sky.png" 2> /dev/null
  SIL_TAG="" SIL_CLEANTREE=1 SIL_DUPETAG="Review/Look  Alike"
  run processURI "night  sky.png"
  assert_success
  assert_link_exists "lib/tags/Review/Look Alike/$PALE.png"
  assert_link_not_exists "lib/tags/Review/$PALE.png"
}

# bats test_tags=TAG-07
@test "DUPETAG is given beside TAG and automatic tags, and can be several, with fields" {
  makeLookalikes
  processURI "pale  sky.png" 2> /dev/null
  SIL_TAG="Typed  Tag" SIL_AUTOTAG="Auto Tag" SIL_DUPETAG="Review/@BaseName, Look  Again"
  run processURI "night  sky.png"
  assert_success
  assert_output --partial "Tagged: Typed Tag, Auto Tag, Review/night sky, Look Again"
}

@test "neither the next image, nor a DUPE of the tagged one, is given DUPETAG" {
  makeLookalikes
  processURI "pale  sky.png" 2> /dev/null
  processURI "night  sky.png" 2> /dev/null
  run processURI "$DATA/plasma.png"
  assert_output --partial "[ADDED]"
  ## Not in a subshell, so that what the last image left behind is seen
  processURI "$DATA/animated.gif" 2> err.txt
  assert_equal "$_silLastOutcome" ADDED
  SIL_DUPETAG="Another  Tag"
  processURI "night  sky.png" 2> /dev/null
  assert_equal "$_silLastOutcome" DUPE
  assert_not_exists "lib/tags/Another Tag"
  run ls "lib/tags/$DUPETAG_DEFAULT"
  assert_line "$NIGHT.png"
  assert_line "$PALE.png"
  assert_equal "${#lines[@]}" 2
}

@test "an image that couldn't be compared is given DUPETAG" {
  processURI "$DATA/plasma.png" 2> /dev/null
  rm "$(storedImagePath "$_silLastHash" png)"
  convert "$DATA/plasma.png" -quality 60 copy.jpg
  run processURI copy.jpg
  assert_output --partial "[!] Could not compare with"
  assert_output --partial "Tagged: $DUPETAG_DEFAULT"
}

@test "an empty DUPETAG, or DUPEPSNR=0, gives no tag" {
  makeLookalikes
  processURI "pale  sky.png" 2> /dev/null
  SIL_DUPETAG=""
  run processURI "night  sky.png"
  assert_output --partial "Not a duplicate of ${PALE:0:12}"
  assert_output --partial "Tagged: Untagged"
  removeImage "$NIGHT" 2> /dev/null
  SIL_DUPETAG="$DUPETAG_DEFAULT" SIL_DUPEPSNR=0
  run processURI "night  sky.png"
  assert_output --partial "[DUPE] ${PALE:0:12}"
  assert_not_exists "lib/tags/$DUPETAG_DEFAULT"
}

# bats test_tags=TAG-07
@test "REFETCH gives DUPETAG to an image stored as new, not to one REFETCHED" {
  makeLookalikes
  cp "pale  sky.png" "my  sky.png"
  processURI "my  sky.png" 2> /dev/null
  SIL_REFETCH=1
  run processURI "my  sky.png"
  assert_output --partial "[REFETCHED]"
  assert_not_exists "lib/tags/$DUPETAG_DEFAULT"
  cp "night  sky.png" "my  sky.png"
  run processURI "my  sky.png"
  assert_output --partial "[ADDED] ${NIGHT:0:12}"
  assert_output --partial "Tagged: $DUPETAG_DEFAULT"
  assert_output --partial "Also tagged ${PALE:0:12}: $DUPETAG_DEFAULT"
}

# bats test_tags=REQ-11
@test "REMAP applies to DUPETAG" {
  makeLookalikes
  "$PROJECT_ROOT/sil" LIBRARY=lib "REMAP=$DUPETAG_DEFAULT -> To  Review" 2> /dev/null
  processURI "pale  sky.png" 2> /dev/null
  run processURI "night  sky.png"
  assert_output --partial "Tagged: To Review"
  assert_output --partial "Also tagged ${PALE:0:12}: To Review"
  assert_link_exists "lib/tags/To Review/$PALE.png"
}

# bats test_tags=REQ-02,TAG-07
@test "DUPETAG can be set in sil.conf, and a refused value halts SIL" {
  makeLookalikes
  printf 'DUPETAG=Look  Twice\n' >> lib/sil.conf
  run "$PROJECT_ROOT/sil" LIBRARY=lib "pale  sky.png" "night  sky.png"
  assert_success
  assert_output --partial "Tagged: Look Twice"
  local bad
  for bad in "Date/x" "Untagged" "Check/@Nope" "a/!!/b"; do
    run "$PROJECT_ROOT/sil" LIBRARY=lib "DUPETAG=$bad" "$DATA/plasma.png"
    assert_failure
    assert_output --partial "[!] DUPETAG '$bad':"
    assert_output --partial "SIL stopped"
    refute_output --partial "[ADDED]"
  done
}

# --- known sources (REFETCH) -----------------------------------------
# bats file_tags=REQ-05

@test "a URL already recorded is a DUPE without downloading" {
  startServer
  cp "$DATA/plasma.png" www/pic
  processURI "$URL/pic" 2> /dev/null
  ## Gone from the server: a download would now be NOTFOUND
  rm www/pic
  SIL_TAG=Again
  run processURI "$URL/pic"
  assert_success
  assert_output --partial "[DUPE]"
  assert_output --partial "not downloaded"
  run find lib/tags/Again -type l
  assert_output --regexp '\.png$'
  run grep -c "GET /pic" server.log
  assert_output 1
}

@test "REFETCH downloads a recorded URL again" {
  startServer
  cp "$DATA/plasma.png" www/pic
  processURI "$URL/pic" 2> /dev/null
  SIL_REFETCH=1
  run processURI "$URL/pic"
  assert_output --partial "[REFETCHED]"
  assert_output --partial "same file as before"
  rm www/pic
  run processURI "$URL/pic"
  assert_output --partial "[NOTFOUND]"
}

@test "a URL with new content under REFETCH records both images" {
  startServer
  cp "$DATA/plasma.png" www/pic
  processURI "$URL/pic" 2> /dev/null
  local first="$_silLastHash"
  convert -size 320x240 -seed 99 plasma:fractal png:www/pic
  SIL_REFETCH=1
  run processURI "$URL/pic"
  assert_output --partial "[ADDED]"
  local second
  second="$(fileHash www/pic)"
  run grep -v '^#' lib/images/sources.txt
  assert_line "$first $URL/pic"
  assert_line "$second $URL/pic"
}

@test "a recorded source whose image is gone is downloaded again" {
  startServer
  cp "$DATA/plasma.png" www/pic
  sourceAdd 0123456789abcdef0123456789abcdef01234567 "$URL/pic"
  run processURI "$URL/pic"
  assert_output --partial "[ADDED]"
}

@test "local files are always fingerprinted, even with a recorded name" {
  mkdir a b
  cp "$DATA/plasma.png" a/pic.png
  convert -size 320x240 -seed 99 plasma:fractal b/pic.png
  processURI a/pic.png 2> /dev/null
  run processURI b/pic.png
  assert_output --partial "[ADDED]"
}

# --- REMOVE and UNTAG --------------------------------------------------
# bats file_tags=REQ-11

@test "REMOVE by hash removes the image: REMOVED" {
  processURI "$DATA/plasma.png" 2> /dev/null
  local hash="$_silLastHash"
  SIL_REMOVE=1
  run processURI "$hash"
  assert_success
  assert_output --partial "[REMOVED] ${hash:0:12}"
  run findStoredImage "$hash"
  assert_failure
  run processURI "$hash"
  assert_failure
  assert_output --partial "[NOHASH]"
}

@test "REMOVE does not also apply TAG" {
  processURI "$DATA/plasma.png" 2> /dev/null
  SIL_REMOVE=1
  SIL_TAG=New
  run processURI "$_silLastHash"
  assert_output --partial "[REMOVED]"
  assert_not_exists lib/tags/New
}

@test "REMOVE by known URL never downloads; the URL can then be added again" {
  startServer
  cp "$DATA/plasma.png" www/pic
  processURI "$URL/pic" 2> /dev/null
  SIL_REMOVE=1
  run processURI "$URL/pic"
  assert_output --partial "[REMOVED]"
  run grep -c "GET /pic" server.log
  assert_output 1
  run processURI "$URL/pic"
  assert_failure
  assert_output --partial "[NOTSTORED]"
  SIL_REMOVE=0
  run processURI "$URL/pic"
  assert_output --partial "[ADDED]"
}

@test "REMOVE by local file needs the identical stored file" {
  processURI "$DATA/plasma.png" 2> /dev/null
  convert "$DATA/plasma.png" -resize 50% half.png
  SIL_REMOVE=1
  run processURI half.png
  assert_failure
  assert_output --partial "[NOTSTORED]"
  run processURI "$DATA/plasma.png"
  assert_success
  assert_output --partial "[REMOVED]"
}

# bats test_tags=REQ-05
@test "REMOVE with SOURCESTO: a removed image's URL is then a DUPE of the one kept" {
  local keep gone
  startServer
  cp "$DATA/plasma.png" www/keep
  cp "$DATA/animated.gif" www/gone
  processURI "$URL/keep" 2> /dev/null
  keep="$_silLastHash"
  processURI "$URL/gone" 2> /dev/null
  gone="$_silLastHash"
  SIL_REMOVE=1
  SIL_SOURCESTO="${keep:0:8}"
  run processURI "$gone"
  assert_success
  assert_output --partial "[REMOVED] ${gone:0:12} - 1 source given to ${keep:0:12}"
  run sourcesOf "$keep"
  assert_output "$URL/gone
$URL/keep"
  ## Run again by its URL, which now identifies the image kept
  run processURI "$URL/gone"
  assert_failure
  assert_output --partial "[NOTREMOVED]"
  findStoredImage "$keep"
  ## An old manifest doesn't bring it back
  SIL_REMOVE=0
  SIL_SOURCESTO=""
  run processURI "$URL/gone"
  assert_success
  assert_output --partial "[DUPE] ${keep:0:12} - known source"
  run grep -c "GET /gone" server.log
  assert_output 1
}

@test "a SOURCESTO that isn't one other stored image keeps the image: NOTREMOVED" {
  local hash bad
  cp "$DATA/plasma.png" "red  plasma.png"
  SIL_TAG="Big  Dog"
  processURI "red  plasma.png" 2> /dev/null
  hash="$_silLastHash"
  cp lib/images/sources.txt before.txt
  SIL_REMOVE=1
  ## Not a hash, too short, not stored, and the image itself
  for bad in "not a hash" "${hash:0:5}" 0123456789ab "${hash^^}" "${hash:0:10}"; do
    SIL_SOURCESTO="$bad"
    run processURI "$hash"
    assert_failure
    assert_output --partial "[NOTREMOVED] ${hash:0:12} kept, as SOURCESTO=$bad"
    findStoredImage "$hash"
    assert_link_exists "lib/tags/Big Dog/$hash.png"
    assert_files_equal before.txt lib/images/sources.txt
  done
  ## Several images starting alike
  mkdir -p "lib/images/${hash:0:2}"
  touch "lib/images/${hash:0:2}/${hash:0:8}00000000000000000000000000000000.png"
  SIL_SOURCESTO="${hash:0:8}"
  run processURI "$hash"
  assert_failure
  assert_output --partial "2 images have a hash starting"
  assert_output --partial "[NOTREMOVED]"
  findStoredImage "$hash"
}

@test "SOURCESTO does nothing without REMOVE" {
  processURI "$DATA/plasma.png" 2> /dev/null
  SIL_SOURCESTO="not a hash"
  run processURI "$_silLastHash"
  assert_success
  assert_output --partial "[FOUND]"
}

@test "UNTAG removes tags from a known image, alongside TAG" {
  processURI "$DATA/plasma.png" 2> /dev/null
  SIL_TAG=Old
  processURI "$DATA/plasma.png" 2> /dev/null
  SIL_TAG=New
  SIL_UNTAG=Old
  run processURI "$DATA/plasma.png"
  assert_success
  assert_output --partial "[FOUND]"
  assert_output --partial "Tagged: New"
  assert_output --partial "Untagged: Old"
  assert_not_exists lib/tags/Old
  assert_dir_exists lib/tags/New
}

@test "UNTAG finds images by hash and by known URL, never downloading" {
  startServer
  cp "$DATA/plasma.png" www/pic
  SIL_TAG="One, Two"
  processURI "$URL/pic" 2> /dev/null
  local hash="$_silLastHash"
  SIL_TAG=
  SIL_UNTAG=One
  run processURI "$hash"
  assert_output --partial "[FOUND]"
  assert_not_exists lib/tags/One
  SIL_UNTAG=Two
  run processURI "$URL/pic"
  assert_output --partial "[FOUND] ${hash:0:12} - a known source"
  assert_not_exists lib/tags/Two
  run grep -c "GET /pic" server.log
  assert_output 1
}

# bats test_tags=TAG-03
@test "a new image without tags is Untagged; tagging it later removes that" {
  run processURI "$DATA/plasma.png"
  assert_output --partial "Tagged: Untagged"
  processURI "$DATA/plasma.png" 2> /dev/null
  local hash="$_silLastHash"
  assert_link_exists "lib/tags/Untagged/$hash.png"
  SIL_TAG=Dog
  run processURI "$DATA/plasma.png"
  assert_output --partial "[DUPE]"
  assert_not_exists lib/tags/Untagged
  assert_link_exists "lib/tags/Dog/$hash.png"
  ## TAG= keeps earlier tags, and doesn't make the image Untagged
  SIL_TAG=
  processURI "$DATA/plasma.png" 2> /dev/null
  assert_not_exists lib/tags/Untagged
  assert_link_exists "lib/tags/Dog/$hash.png"
}

# bats test_tags=TAG-03
@test "TAG=New UNTAG=* replaces every tag" {
  SIL_TAG="Old, Older"
  processURI "$DATA/plasma.png" 2> /dev/null
  SIL_TAG=New
  SIL_UNTAG='*'
  run processURI "$DATA/plasma.png"
  assert_success
  assert_output --partial "Untagged: Old, Older"
  assert_output --partial "Tagged: New"
  assert_not_exists lib/tags/Old
  assert_not_exists lib/tags/Untagged
  assert_link_exists "lib/tags/New/$_silLastHash.png"
}

@test "UNTAG never adds an unknown image" {
  SIL_UNTAG=Any
  run processURI "$DATA/plasma.png"
  assert_failure
  assert_output --partial "[NOTSTORED]"
  run find lib/images -name '*.png'
  assert_output ""
}
