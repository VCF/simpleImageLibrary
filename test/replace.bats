#!/usr/bin/env bats
## Tests for src/replace.sh (KEEPLARGER)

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
  srcLib "maintain"
  resetParams
  SIL_LIBRARY="$TEST_SANDBOX/lib"
  initLibrary "$SIL_LIBRARY" 2> /dev/null
  DATA="$PROJECT_ROOT/test/data/images"
  ## small.png is plasma.png; big.png is the same picture at twice the size
  cp "$DATA/plasma.png" small.png
  convert small.png -resize 200% big.png
  SMALL="$(fileHash small.png)"
  BIG="$(fileHash big.png)"
  _silToday=2026-10-31
}

teardown() {
  teardown_sandbox
}

## Add small.png, then offer big.png with KEEPLARGER set
upgrade() {
  processURI small.png 2> /dev/null
  _silToday=2026-11-06
  SIL_KEEPLARGER=1
  processURI big.png 2> /dev/null
}

# --- when it replaces ------------------------------------------------
# bats file_tags=REQ-05

@test "without KEEPLARGER a larger duplicate is a DUPE, changing nothing" {
  processURI small.png 2> /dev/null
  run processURI big.png
  assert_output --partial "[DUPE]"
  assert_exists "$(storedImagePath "$SMALL" png)"
  assert_not_exists lib/ReplacedImages.tsv
  assert_not_exists lib/replacedWithHigherRes
}

@test "a larger duplicate replaces the stored image" {
  processURI small.png 2> /dev/null
  SIL_KEEPLARGER=1
  run processURI big.png
  assert_success
  assert_output --partial "[UPGRADED] ${BIG:0:12} - replaced ${SMALL:0:12} (320x240 -> 640x480,"
  assert_output --regexp "-> 640x480, PSNR [0-9.]+ dB, [0-9]+ of 256 bits differs?\)"
  assert_exists "$(storedImagePath "$BIG" png)"
  assert_not_exists "$(storedImagePath "$SMALL" png)"
  assert_files_equal "lib/replacedWithHigherRes/$SMALL.png" small.png
}

@test "a duplicate of the same or smaller size is a DUPE" {
  processURI big.png 2> /dev/null
  SIL_KEEPLARGER=1
  run processURI small.png
  assert_output --partial "[DUPE] ${BIG:0:12}"
  convert big.png -resize 640x480! -quality 50 same.jpg
  run processURI same.jpg
  assert_output --partial "[DUPE] ${BIG:0:12}"
  assert_not_exists lib/ReplacedImages.tsv
}

@test "a fingerprint is replaced in the index, leaving the library consistent" {
  upgrade
  run grep -c "^$SMALL " lib/images/fingerprints.txt
  assert_output 0
  run grep -c "^$BIG " lib/images/fingerprints.txt
  assert_output 1
  run libraryCheck
  assert_success
}

# --- what moves ------------------------------------------------------

# bats test_tags=TAG-02
@test "tags move to the replacement, which keeps the old date" {
  SIL_TAG=Animal/Dog
  processURI small.png 2> /dev/null
  SIL_TAG=Other
  _silToday=2026-11-06
  SIL_KEEPLARGER=1
  processURI big.png 2> /dev/null
  [[ -e "lib/tags/Animal/Dog/$BIG.png" ]]
  [[ -e "lib/tags/Other/$BIG.png" ]]
  [[ ! -L "lib/tags/Animal/Dog/$SMALL.png" ]]
  [[ -e "lib/tags/Date/2026/2026-10-31/$BIG.png" ]]
  assert_dir_not_exists lib/tags/Date/2026/2026-11-06
}

@test "a renamed link keeps its name when its image is replaced" {
  SIL_TAG=Animal/Dog
  processURI small.png 2> /dev/null
  mv "lib/tags/Animal/Dog/$SMALL.png" lib/tags/Animal/Dog/Rex.png
  _silToday=2026-11-06
  SIL_KEEPLARGER=1
  processURI big.png 2> /dev/null
  run readlink lib/tags/Animal/Dog/Rex.png
  assert_output "../../../images/${BIG:0:2}/$BIG.png"
}

# bats test_tags=REQ-16
@test "a name moves to the replacement, and its links keep it" {
  SIL_TAG=Animal/Dog
  processURI small.png 2> /dev/null
  nameSet "$SMALL" "Rex"
  _silToday=2026-11-06
  SIL_KEEPLARGER=1
  processURI big.png 2> /dev/null
  run nameOf "$BIG"
  assert_output "Rex"
  run nameOf "$SMALL"
  assert_failure
  run readlink lib/tags/Animal/Dog/Rex.png
  assert_output "../../../images/${BIG:0:2}/$BIG.png"
}

# bats test_tags=TAG-03
@test "an Untagged image stays Untagged, unless now given a tag" {
  upgrade
  [[ -e "lib/tags/Untagged/$BIG.png" ]]
  convert small.png -resize 300% bigger.png
  SIL_TAG=Now
  processURI bigger.png 2> /dev/null
  local hash
  hash="$(fileHash bigger.png)"
  [[ -e "lib/tags/Now/$hash.png" ]]
  assert_dir_not_exists lib/tags/Untagged
}

@test "sources move to the replacement, which adds its own" {
  upgrade
  run grep -v '^#' lib/images/sources.txt
  assert_output "$BIG file:small.png
$BIG file:big.png"
  run sourceLookup file:small.png
  assert_output "$BIG"
}

@test "local paths move to the replacement, which adds its own" {
  upgrade
  run grep -v '^#' lib/images/localSources.txt
  assert_output "$BIG $TEST_SANDBOX/small.png
$BIG $TEST_SANDBOX/big.png"
}

# --- the log ---------------------------------------------------------

@test "the log has a header, then one tab-separated line" {
  upgrade
  local bits
  bits="$(fingerprintDistance "$(imageFingerprint small.png)" "$(imageFingerprint big.png)")"
  run cat lib/ReplacedImages.tsv
  assert_line --index 0 "$(printf 'date\toldHash\tnewHash\toldWxH\tnewWxH\tbitsDiffering\tlowResURL\thighResURL')"
  assert_line --index 1 "$(printf '2026-11-06\t%s\t%s\t320x240\t640x480\t%s\tfile:small.png\tfile:big.png' "$SMALL" "$BIG" "$bits")"
  assert_equal "${#lines[@]}" 2
}

@test "an image with several sources is logged once per source" {
  processURI small.png 2> /dev/null
  cp small.png again.png
  processURI again.png 2> /dev/null
  SIL_KEEPLARGER=1
  processURI big.png 2> /dev/null
  run cut -f7 lib/ReplacedImages.tsv
  assert_output "lowResURL
file:small.png
file:again.png"
}

@test "an image with no sources is logged with a dash" {
  storeImage small.png stored
  SIL_KEEPLARGER=1
  processURI big.png 2> /dev/null
  run cut -f7 lib/ReplacedImages.tsv
  assert_line --index 1 "-"
}

@test "further replacements add to the log, keeping one header" {
  upgrade
  convert small.png -resize 300% bigger.png
  processURI bigger.png 2> /dev/null
  run grep -c '^date' lib/ReplacedImages.tsv
  assert_output 1
  ## The first replacement moved two sources to the image the second replaced
  run wc -l lib/ReplacedImages.tsv
  assert_output --partial "4 "
}

# --- still and animated ----------------------------------------------

@test "a larger still does not replace an animation" {
  processURI "$DATA/animated.gif" 2> /dev/null
  local frame
  frame="$(silMktemp .png)"
  fingerprintFrame "$DATA/animated.gif" "$frame"
  convert "$frame" -resize 300% still.png
  rm "$frame"
  SIL_KEEPLARGER=1
  run processURI still.png
  assert_output --partial "[DUPE]"
  assert_output --partial "one is animated and the other still"
  assert_not_exists lib/ReplacedImages.tsv
}

@test "a larger animation does not replace a still" {
  local frame
  frame="$(silMktemp .png)"
  fingerprintFrame "$DATA/animated.gif" "$frame"
  cp "$frame" still.png
  rm "$frame"
  processURI still.png 2> /dev/null
  convert "$DATA/animated.gif" -coalesce -resize 300% bigger.gif
  SIL_KEEPLARGER=1
  run processURI bigger.gif
  assert_output --partial "[DUPE]"
  assert_output --partial "one is animated and the other still"
  assert_not_exists lib/ReplacedImages.tsv
}

@test "a larger animation replaces an animation" {
  processURI "$DATA/animated.gif" 2> /dev/null
  convert "$DATA/animated.gif" -coalesce -resize 200% bigger.gif
  SIL_KEEPLARGER=1
  run processURI bigger.gif
  assert_output --partial "[UPGRADED]"
  assert_output --partial "(120x120 -> 240x240,"
}

# --- other cases -----------------------------------------------------

@test "a match with the same file stored separately replaces nothing" {
  storeImage small.png stored
  storeImage big.png stored
  sourceAdd "$SMALL" small.png
  _silOutcomeHash="$SMALL"
  SIL_KEEPLARGER=1
  keepLarger big.png "$(imageFingerprint big.png)" 2 big.png
  assert_equal "$_silOutcome" DUPE
  assert_equal "$_silOutcomeHash" "$BIG"
  assert_exists "$(storedImagePath "$SMALL" png)"
  assert_not_exists lib/ReplacedImages.tsv
}

@test "if the log can't be written, the library is left unchanged" {
  processURI small.png 2> /dev/null
  mkdir lib/ReplacedImages.tsv
  SIL_KEEPLARGER=1
  run processURI big.png
  assert_failure
  assert_output --partial "[STOREFAIL]"
  assert_exists "$(storedImagePath "$SMALL" png)"
  assert_not_exists "$(storedImagePath "$BIG" png)"
  assert_not_exists "lib/replacedWithHigherRes/$SMALL.png"
  rmdir lib/ReplacedImages.tsv
  run libraryCheck
  assert_success
}

# bats test_tags=REQ-08
@test "a replacement that stops part way is STOREFAIL, pointing to CHECK" {
  processURI small.png 2> /dev/null
  # shellcheck disable=SC2317 # stand-in, called by replaceStored
  indexRemove() { return 1; }
  SIL_KEEPLARGER=1
  run processURI big.png
  assert_failure
  assert_output --partial "[STOREFAIL] Replacing ${SMALL:0:12} with ${BIG:0:12} did not finish; see sil CHECK"
  ## Nothing is lost: the old image is still there, and saved
  assert_exists "$(storedImagePath "$SMALL" png)"
  assert_files_equal "lib/replacedWithHigherRes/$SMALL.png" small.png
}

# bats test_tags=REQ-07
@test "a larger duplicate is shrunk before it replaces the stored image" {
  processURI small.png 2> /dev/null
  SIL_KEEPLARGER=1
  SIL_SHRINK=51200
  run processURI big.png
  assert_success
  assert_output --partial "[UPGRADED]"
  assert_output --partial "(320x240 -> 640x480,"
  run find lib/images -name '*.jpg'
  assert_equal "${#lines[@]}" 1
  assert_not_exists "$(storedImagePath "$SMALL" png)"
  run libraryCheck
  assert_success
}

@test "REFETCH of a known URL replaces its image, with or without KEEPLARGER" {
  ## A stand-in download: the site now serves a larger copy
  # shellcheck disable=SC2317 # stand-in, called by fetchURI
  fetchURL() { cp big.png "$2"; }
  processURI small.png 2> /dev/null
  sourceAdd "$SMALL" https://example.com/pic
  SIL_KEEPLARGER=1
  run processURI https://example.com/pic
  assert_output --partial "[DUPE] ${SMALL:0:12} - known source"
  SIL_REFETCH=1
  run processURI https://example.com/pic
  assert_output --partial "[REFETCHED] ${BIG:0:12} - replaced ${SMALL:0:12}"
  run sourceLookup https://example.com/pic
  assert_output "$BIG"
}

# --- REFETCH of a hash -------------------------------------------------
# bats file_tags=REQ-05,REQ-08

## Replace downloads with a stand-in: each URL serves the file named after
## its last part, eg https://example.com/small.png serves small.png; a URL
## holding 'gone' is NOTFOUND. Called in each test, as setup's srcLib
## would replace a stand-in defined here
stubFetch() {
  # shellcheck disable=SC2317 # stand-in, called by fetchURI
  fetchURL() {
    [[ "$1" == *gone* ]] && { fetchFailed NOTFOUND "HTTP 404"; return; }
    cp "${1##*/}" "$2"
  }
}

@test "REFETCH of a hash replaces it with a fresh download, shrunk as now set" {
  stubFetch
  processURI https://example.com/small.png 2> /dev/null
  SIL_TAG=Dog; applyTags "$SMALL" 2> /dev/null; SIL_TAG=""
  SIL_SHRINK=$(( 100 * 1024 ))
  SIL_REFETCH=1
  run processURI "$SMALL"
  assert_success
  assert_output --partial "Refetching https://example.com/small.png"
  assert_output --regexp "\[REFETCHED\] [0-9a-f]{12} - replaced ${SMALL:0:12} \(407\.3 KB -> [0-9.]+ KB, 320x240 -> 320x240,"
  assert_not_exists "$(storedImagePath "$SMALL" png)"
  new="$(sourceLookup https://example.com/small.png)"
  assert_exists "$(storedImagePath "$new" jpg)"
  assert_link_exists "lib/tags/Dog/$new.jpg"
  assert_link_exists "lib/tags/Date/2026/2026-10-31/$new.jpg"
  assert_exists "lib/replacedWithHigherRes/$SMALL.png"
  run libraryCheck
  assert_success
}

# bats test_tags=REQ-07
@test "REFETCH of a hash brings a stored image under MAXEDGE" {
  stubFetch
  processURI "https://example.com/a dir/big.png" 2> /dev/null
  SIL_TAG="My  Dog/Big one"; applyTags "$BIG" 2> /dev/null; SIL_TAG=""
  ## Setting the limit changes nothing already stored
  SIL_MAXEDGE=400
  run processURI "$BIG"
  assert_output --partial "[FOUND]"
  assert_exists "$(storedImagePath "$BIG" png)"
  SIL_REFETCH=1
  run processURI "$BIG"
  assert_success
  assert_output --regexp "\[REFETCHED\] [0-9a-f]{12} - replaced ${BIG:0:12} \(.*, 640x480 -> 400x300,"
  assert_not_exists "$(storedImagePath "$BIG" png)"
  local new
  new="$(sourceLookup "https://example.com/a dir/big.png")"
  assert_equal "$(identify -format '%m %wx%h' "$(storedImagePath "$new" png)")" "PNG 400x300"
  assert_link_exists "lib/tags/My Dog/Big one/$new.png"
  assert_link_exists "lib/tags/Date/2026/2026-10-31/$new.png"
  assert_exists "lib/replacedWithHigherRes/$BIG.png"
  ## Again, from a newer download: the same resized file, so nothing changes
  touch -d 2020-01-01 big.png
  run processURI "$new"
  assert_success
  assert_output --partial "[REFETCHED] ${new:0:12} - same file as before"
  run libraryCheck
  assert_success
}

# bats test_tags=REQ-07
@test "REFETCH of a hash applies MAXEDGE and SHRINK to the original together" {
  stubFetch
  processURI https://example.com/big.png 2> /dev/null
  SIL_MAXEDGE=400
  SIL_SHRINK=$(( 50 * 1024 ))
  SIL_REFETCH=1
  run processURI "$BIG"
  assert_success
  assert_output --regexp "\[REFETCHED\] .*640x480 -> 400x300,"
  local new
  new="$(sourceLookup https://example.com/big.png)"
  assert_equal "$(identify -format '%m' "$(storedImagePath "$new" jpg)")" JPEG
  (( $(stat -c %s "$(storedImagePath "$new" jpg)") <= SIL_SHRINK ))
}

# bats test_tags=REQ-07
@test "REFETCH of a hash brings a stored video under MAXVIDEDGE, with its sound" {
  local kind old new url
  local -a codecs
  soundSum() { ffmpeg -v error -nostdin -i "$1" -map 0:a -c copy -f md5 -; }
  stubFetch
  for kind in mp4 webm; do
    codecs=(-c:v libx264)
    [[ "$kind" == webm ]] && codecs=(-c:v libvpx-vp9 -c:a libopus)
    ffmpeg -v error -nostdin -f lavfi -i testsrc=size=320x180:rate=10:duration=0.8 \
      -f lavfi -i sine=duration=0.8 -pix_fmt yuv420p "${codecs[@]}" "my clip.$kind"
    url="https://example.com/a dir/my clip.$kind"
    SIL_MAXVIDEDGE=0
    SIL_REFETCH=0
    ## The two clips look alike
    SIL_THRESHOLD=100
    [[ "$kind" == webm ]] && rm -rf -- "$SIL_LIBRARY" && initLibrary "$SIL_LIBRARY" 2> /dev/null
    processURI "$url" 2> /dev/null
    old="$(sourceLookup "$url")"
    SIL_TAG="My  Dog/Big one"; applyTags "$old" 2> /dev/null; SIL_TAG=""
    ## Setting the limit changes nothing already stored
    SIL_MAXVIDEDGE=160
    run processURI "$old"
    assert_output --partial "[FOUND]"
    SIL_REFETCH=1
    run processURI "$old"
    assert_success
    assert_output --regexp "\[REFETCHED\] [0-9a-f]{12} - replaced ${old:0:12} \(.*, 320x180 -> 160x90,"
    assert_not_exists "$(storedImagePath "$old" "$kind")"
    new="$(sourceLookup "$url")"
    assert_equal "$(imageDimensions "$(storedImagePath "$new" "$kind")")" 160x90
    assert_equal "$(soundSum "$(storedImagePath "$new" "$kind")")" "$(soundSum "my clip.$kind")"
    assert_link_exists "lib/tags/My Dog/Big one/$new.$kind"
    assert_link_exists "lib/tags/Date/2026/2026-10-31/$new.$kind"
    assert_exists "lib/replacedWithHigherRes/$old.$kind"
    ## Again: the same resized file, so nothing changes
    run processURI "$new"
    assert_success
    assert_output --partial "[REFETCHED] ${new:0:12} - same file as before"
    run libraryCheck
    assert_success
  done
}

@test "REFETCH of a hash tries each source until one can be fetched" {
  stubFetch
  processURI https://example.com/small.png 2> /dev/null
  ## Newest, so tried first
  sourceAdd "$SMALL" https://example.com/gone/small.png
  ## No terminal in tests, so no choice
  # shellcheck disable=SC2317 # stand-in, called by refetchStored
  askChoice() { return 1; }
  SIL_SHRINK=$(( 100 * 1024 ))
  SIL_REFETCH=1
  run processURI "$SMALL"
  assert_success
  assert_output --partial "2 sources, and no terminal to choose at: trying newest first"
  assert_output --regexp "gone/small.png.*NOTFOUND: HTTP 404.*Refetching https://example.com/small.png.*REFETCHED"
}

@test "REFETCH of a hash with several sources asks which, newest first" {
  stubFetch
  processURI https://example.com/old/small.png 2> /dev/null
  sourceAdd "$SMALL" https://example.com/mid/small.png
  sourceAdd "$SMALL" https://example.com/new/small.png
  ## Choose b), recording what was asked
  # shellcheck disable=SC2317 # stand-in, called by refetchStored
  askChoice() {
    printf '%s\n' "$2" "${@:3}" > asked.txt
    printf -v "$1" '%s' 1
  }
  SIL_SHRINK=$(( 100 * 1024 ))
  SIL_REFETCH=1
  run processURI "$SMALL"
  assert_success
  assert_output --partial "Refetching https://example.com/mid/small.png"
  refute_output --partial "Refetching https://example.com/new/small.png"
  refute_output --partial "Refetching https://example.com/old/small.png"
  assert_output --partial "[REFETCHED]"
  run cat asked.txt
  assert_output "Multiple sources available for REFETCH on hash ${SMALL:0:12}.
Please choose the source to fetch (shown newest to oldest):
https://example.com/new/small.png
https://example.com/mid/small.png
https://example.com/old/small.png"
}

@test "REFETCH of a hash fails if no source can be fetched, leaving it unchanged" {
  stubFetch
  processURI small.png 2> /dev/null
  rm small.png
  sourceAdd "$SMALL" https://example.com/gone/small.png
  SIL_HEADLESS=1
  SIL_REFETCH=1
  run processURI "$SMALL"
  assert_failure
  ## Newest first, so the local file is the last tried
  assert_output --regexp "NOTFOUND: HTTP 404.*Refetching $TEST_SANDBOX/small.png.*NOFILE: File not found"
  assert_output --partial "[NOFILE] No source of ${SMALL:0:12} could be fetched; left unchanged"
  assert_exists "$(storedImagePath "$SMALL" png)"
}

@test "REFETCH of a hash with no URL or local path is NOSOURCE, saying how to record one" {
  processURI small.png 2> /dev/null
  ## As stored before full paths were kept
  rm lib/images/localSources.txt
  SIL_REFETCH=1
  run processURI "$SMALL"
  assert_failure
  assert_output --partial "[NOSOURCE] ${SMALL:0:12} has no URL or local path to fetch again; left unchanged"
  assert_output --partial "Its local file 'small.png' was loaded without recording its full path."
  ## Loading it again, as advised, makes it work
  SIL_REFETCH=0
  processURI small.png 2> /dev/null
  SIL_REFETCH=1
  run processURI "$SMALL"
  assert_success
  assert_output --partial "same file as before"
}

@test "REFETCH of a hash reads its local file again, shrunk as now set, without changing it" {
  mkdir -p "My  Pics"
  cp small.png "My  Pics/a  pic.png"
  processURI "My  Pics/a  pic.png" 2> /dev/null
  SIL_SHRINK=$(( 100 * 1024 ))
  SIL_REFETCH=1
  run processURI "$SMALL"
  assert_success
  assert_output --partial "Refetching $TEST_SANDBOX/My  Pics/a  pic.png"
  assert_output --regexp "\[REFETCHED\] [0-9a-f]{12} - replaced ${SMALL:0:12}"
  cmp small.png "My  Pics/a  pic.png"
  ## The path follows the image, and stays out of the shared log
  local new
  new="$(sourceLookup "file:a  pic.png")"
  run localSourcesOf "$new"
  assert_output "$TEST_SANDBOX/My  Pics/a  pic.png"
  assert_file_contains lib/ReplacedImages.tsv 'file:a  pic.png$'
  run grep -c "My  Pics" lib/ReplacedImages.tsv
  assert_output 0
  ## So it can be fetched again
  run processURI "$new"
  assert_success
  assert_output --partial "same file as before"
}

@test "REFETCH of a hash whose local file now holds another picture is NOMATCH" {
  processURI small.png 2> /dev/null
  convert -size 320x240 gradient:black-white small.png
  SIL_REFETCH=1
  run processURI "$SMALL"
  assert_failure
  assert_output --partial "[NOMATCH] No longer matches ${SMALL:0:12}"
  assert_exists "$(storedImagePath "$SMALL" png)"
}

@test "refetchSources lists URLs and local paths together, newest first" {
  sourceAdd "$SMALL" https://example.com/old.png
  sourceAdd "$SMALL" "/one  dir/a  pic.png"
  sourceAdd "$SMALL" https://example.com/new.png
  sourceAdd "$SMALL" "/lost/no path.png"
  localSourceRecord "$SMALL" "/one  dir/a  pic.png"
  localSourceRecord "$SMALL" "/not a source/b.png"
  localSourceRecord "$SMALL" "/two  dir/a  pic.png"
  localSourceRecord "$BIG" "/another image/a  pic.png"
  run refetchSources "$SMALL"
  assert_output "https://example.com/new.png
/two  dir/a  pic.png
/one  dir/a  pic.png
https://example.com/old.png
/not a source/b.png"
}

@test "REFETCH of a hash that now serves another picture is NOMATCH" {
  stubFetch
  processURI https://example.com/small.png 2> /dev/null
  convert -size 320x240 gradient:black-white small.png
  SIL_REFETCH=1
  run processURI "$SMALL"
  assert_failure
  assert_output --regexp "\[NOMATCH\] No longer matches ${SMALL:0:12} \(PSNR [0-9.]+ dB < REFETCHPSNR 18\)"
  assert_exists "$(storedImagePath "$SMALL" png)"
  run find lib/images -type f -name '*.png'
  assert_equal "${#lines[@]}" 1
}

@test "REFETCH of a hash reports how closely the download matched" {
  stubFetch
  processURI https://example.com/small.png 2> /dev/null
  cp big.png small.png
  SIL_REFETCH=1
  run processURI "$SMALL"
  assert_success
  assert_output --regexp "\[REFETCHED\] ${BIG:0:12} - replaced ${SMALL:0:12} \(.*, 320x240 -> 640x480, PSNR [0-9.]+ dB, [0-9]+ of 256 bits differs?\)"
}

@test "REFETCHPSNR sets how closely a refetch must match" {
  stubFetch
  processURI https://example.com/small.png 2> /dev/null
  convert small.png -quality 60 jpeg:small.png
  SIL_REFETCH=1
  SIL_REFETCHPSNR=99
  run processURI "$SMALL"
  assert_failure
  assert_output --regexp "\[NOMATCH\] .*\(PSNR [0-9.]+ dB < REFETCHPSNR 99\)"
  SIL_REFETCHPSNR=0
  run processURI "$SMALL"
  assert_success
  assert_output --partial "[REFETCHED]"
}

@test "REFETCH of a hash checks the picture before shrinking it" {
  stubFetch
  processURI https://example.com/small.png 2> /dev/null
  convert -size 320x240 gradient:black-white small.png
  # shellcheck disable=SC2317 # stand-in, called by ingestFile
  shrinkImage() { touch shrink-called; printf -v "$2" '%s' "$1"; }
  SIL_SHRINK=$(( 100 * 1024 ))
  SIL_REFETCH=1
  run processURI "$SMALL"
  assert_failure
  assert_output --partial "[NOMATCH]"
  assert_not_exists shrink-called
}

@test "REFETCH of a hash holds its shrink to SHRINKMINPSNR" {
  stubFetch
  processURI https://example.com/small.png 2> /dev/null
  SIL_SHRINK=$(( 100 * 1024 ))
  SIL_SHRINKMINPSNR=99
  SIL_REFETCH=1
  run processURI "$SMALL"
  assert_failure
  assert_output --partial "[SHRINKFAIL]"
  assert_output --partial "SHRINKMINPSNR=99"
  assert_exists "$(storedImagePath "$SMALL" png)"
  assert_not_exists lib/replacedWithHigherRes
}

## Regression: a flat background whose shade sits on findimagedupes'
## black/white cut flips about 90 fingerprint bits under any JPEG
## re-encoding, so the fingerprint match this replaced was NOMATCH
@test "REFETCH of a hash matches a site's re-encoding of a flat background" {
  stubFetch
  convert -size 400x400 'xc:gray(42)' \( -size 300x300 -seed 3 plasma:fractal \) \
    -gravity center -composite flat.png
  processURI https://example.com/flat.png 2> /dev/null
  local flat
  flat="$(fileHash flat.png)"
  convert flat.png -quality 80 jpeg:flat.png
  SIL_REFETCH=1
  run processURI "$flat"
  assert_success
  assert_output --partial "[REFETCHED]"
}

@test "REFETCH of a hash to an identical file is REFETCHED, replacing nothing" {
  stubFetch
  processURI https://example.com/small.png 2> /dev/null
  SIL_REFETCH=1
  ## Only accepts or refuses a shrink, so can't change the result
  SIL_SHRINKMINPSNR=10
  run processURI "$SMALL"
  assert_success
  assert_output --partial "[REFETCHED] ${SMALL:0:12} - same file as before; the current settings made no difference"
  assert_files_equal "$(storedImagePath "$SMALL" png)" small.png
  assert_not_exists lib/replacedWithHigherRes
  assert_not_exists lib/ReplacedImages.tsv
}

# bats test_tags=REQ-11,REQ-16
@test "REFETCH of a hash to an identical file still applies tags and a name" {
  stubFetch
  SIL_TAG="Old  Tag"
  processURI https://example.com/small.png 2> /dev/null
  SIL_REFETCH=1
  SIL_TAG="My  Dog/Big one"
  SIL_UNTAG="Old Tag"
  nameNextSet "My  Pic"
  run processURI "$SMALL"
  assert_success
  assert_output --partial "[REFETCHED] ${SMALL:0:12} - same file as before"
  run find lib/tags -type l -path '*/My Dog/Big one/*'
  assert_equal "${#lines[@]}" 1
  assert_not_exists "lib/tags/Old Tag"
  run nameOf "$SMALL"
  assert_output "My Pic"
}

@test "REFETCH of a hash giving another stored image is a DUPE of it" {
  stubFetch
  processURI https://example.com/small.png 2> /dev/null
  ## Stored despite looking the same
  storeImage big.png hash "$(imageFingerprint big.png)"
  cp big.png small.png
  SIL_REFETCH=1
  run processURI "$SMALL"
  assert_success
  assert_output --partial "[DUPE] ${BIG:0:12} - already in library, unchanged"
  assert_exists "$(storedImagePath "$SMALL" png)"
  assert_not_exists lib/replacedWithHigherRes
}

# --- REFETCH of a URL or local path --------------------------------------
# bats file_tags=REQ-05,REQ-08

@test "REFETCH of a local path replaces the image recording it, shrunk as now set" {
  mkdir -p "My  Pics"
  cp small.png "My  Pics/a  pic.png"
  SIL_TAG="Old  Tag"
  processURI "My  Pics/a  pic.png" 2> /dev/null
  SIL_TAG="My  Dog/Big one"
  _silToday=2026-11-06
  SIL_SHRINK=$(( 100 * 1024 ))
  SIL_REFETCH=1
  ## The same path, given another way
  run processURI "./My  Pics/../My  Pics/a  pic.png"
  assert_success
  assert_output --regexp "\[REFETCHED\] [0-9a-f]{12} - replaced ${SMALL:0:12} \(407\.3 KB -> [0-9.]+ KB, 320x240 -> 320x240, "
  cmp small.png "My  Pics/a  pic.png"
  assert_not_exists "$(storedImagePath "$SMALL" png)"
  assert_exists "lib/replacedWithHigherRes/$SMALL.png"
  local new
  new="$(sourceLookup "file:a  pic.png")"
  assert_link_exists "lib/tags/Old Tag/$new.jpg"
  assert_link_exists "lib/tags/My Dog/Big one/$new.jpg"
  assert_link_exists "lib/tags/Date/2026/2026-10-31/$new.jpg"
  assert_dir_not_exists lib/tags/Date/2026/2026-11-06
  run localSourcesOf "$new"
  assert_output "$TEST_SANDBOX/My  Pics/a  pic.png"
  run libraryCheck
  assert_success
}

# bats test_tags=REQ-06
@test "REFETCH of a path relative to its manifest finds the image recording it" {
  mkdir -p "My  Pics"
  cp small.png "My  Pics/a  pic.png"
  processURI "a  pic.png" "$TEST_SANDBOX/My  Pics" 2> /dev/null
  SIL_SHRINK=$(( 100 * 1024 ))
  SIL_REFETCH=1
  run processURI "a  pic.png" "$TEST_SANDBOX/My  Pics"
  assert_success
  assert_output --partial "- replaced ${SMALL:0:12}"
}

@test "REFETCH of a URL or path replaces an image with a smaller result" {
  stubFetch
  cp big.png pic.png
  processURI https://example.com/pic.png 2> /dev/null
  processURI pic.png 2> /dev/null
  cp small.png pic.png
  SIL_KEEPLARGER=1
  SIL_REFETCH=1
  run processURI https://example.com/pic.png
  assert_success
  assert_output --regexp "\[REFETCHED\] ${SMALL:0:12} - replaced ${BIG:0:12} \(.*, 640x480 -> 320x240, "
  convert small.png -resize 50% pic.png
  run processURI pic.png
  assert_success
  assert_output --regexp "\[REFETCHED\] [0-9a-f]{12} - replaced ${SMALL:0:12} \(.*, 320x240 -> 160x120, "
}

@test "REFETCH doesn't replace an image that records only the file's name" {
  mkdir -p "one  dir" "two  dir"
  cp big.png "one  dir/a  pic.png"
  cp small.png "two  dir/a  pic.png"
  processURI "one  dir/a  pic.png" 2> /dev/null
  SIL_REFETCH=1
  run processURI "two  dir/a  pic.png"
  assert_success
  assert_output --partial "[DUPE] ${BIG:0:12} - already in library"
  assert_exists "$(storedImagePath "$BIG" png)"
  assert_not_exists lib/replacedWithHigherRes
}

@test "REFETCH of a file whose path wasn't recorded records it, then replaces its image" {
  processURI small.png 2> /dev/null
  ## As stored before full paths were kept
  rm lib/images/localSources.txt
  cp big.png small.png
  SIL_REFETCH=1
  run processURI small.png
  assert_success
  assert_output --partial "[DUPE] ${SMALL:0:12}"
  run processURI small.png
  assert_success
  assert_output --partial "[REFETCHED] ${BIG:0:12} - replaced ${SMALL:0:12}"
}

@test "REFETCH of a URL not recorded loads it as any other" {
  stubFetch
  processURI small.png 2> /dev/null
  SIL_REFETCH=1
  run processURI https://example.com/big.png
  assert_success
  assert_output --partial "[DUPE] ${SMALL:0:12} - already in library"
  SIL_KEEPLARGER=1
  run processURI https://example.com/other/big.png
  assert_output --partial "[UPGRADED] ${BIG:0:12}"
}

@test "REFETCH of a path that now holds another picture adds it, with no NOMATCH" {
  processURI small.png 2> /dev/null
  convert -size 320x240 -seed 99 plasma:fractal small.png
  SIL_REFETCH=1
  run processURI small.png
  assert_success
  assert_output --partial "[ADDED]"
  assert_exists "$(storedImagePath "$SMALL" png)"
  assert_not_exists lib/replacedWithHigherRes
}

@test "REFETCHPSNR sets how closely a URL's file must match to replace its image" {
  stubFetch
  cp small.png pic.png
  processURI https://example.com/pic.png 2> /dev/null
  convert small.png -quality 60 jpeg:pic.png
  SIL_REFETCH=1
  SIL_REFETCHPSNR=99
  processURI https://example.com/pic.png 2> /dev/null
  assert_equal "$_silLastOutcome" DUPE
  assert_equal "$_silLastHints" ""
  SIL_REFETCHPSNR=18
  run processURI https://example.com/pic.png
  assert_output --partial "[REFETCHED]"
}

@test "REFETCH replaces the closest of the images recording a URL" {
  stubFetch
  local other
  cp small.png pic.png
  processURI https://example.com/pic.png 2> /dev/null
  ## Newer, and another picture
  convert -size 320x240 -seed 99 plasma:fractal other.png
  processURI other.png 2> /dev/null
  other="$_silLastHash"
  sourceAdd "$other" https://example.com/pic.png
  cp big.png pic.png
  SIL_REFETCH=1
  ## Accepts any picture, so only closeness decides
  SIL_REFETCHPSNR=0
  run processURI https://example.com/pic.png
  assert_success
  assert_output --partial "[REFETCHED] ${BIG:0:12} - replaced ${SMALL:0:12}"
  assert_exists "$(storedImagePath "$other" png)"
}

@test "refetchClosest takes the first of equals, passes over audio, and gives no hint" {
  local hash="" psnr="" same audio
  ## The same pixels in another file
  convert small.png -define png:compression-level=1 -set comment other same.png
  storeImage small.png hash
  storeImage same.png same
  refute [ "$same" = "$SMALL" ]
  makeClip mp3 "a  song.mp3"
  storeImage "a  song.mp3" audio
  hash=""
  refetchClosest small.png "$audio $same $SMALL" hash psnr
  assert_equal "$hash" "$same"
  assert_equal "$psnr" identical
  refetchClosest small.png "$SMALL $same" hash psnr
  assert_equal "$hash" "$SMALL"
  convert -size 320x240 -seed 99 plasma:fractal other.png
  hash=""
  refute refetchClosest other.png "$audio $same $SMALL" hash psnr
  assert_equal "$hash" ""
  assert_equal "$_silFailHints" ""
}

# bats test_tags=REQ-11,REQ-16
@test "REFETCH of a path to an identical file is REFETCHED, and still applies tags and a name" {
  processURI small.png 2> /dev/null
  SIL_REFETCH=1
  SIL_TAG="My  Dog/Big one"
  nameNextSet "My  Pic"
  run processURI small.png
  assert_success
  assert_output --partial "[REFETCHED] ${SMALL:0:12} - same file as before; the current settings made no difference"
  run nameOf "$SMALL"
  assert_output "My Pic"
  run find "lib/tags/My Dog/Big one" -type l
  assert_equal "${#lines[@]}" 1
  assert_not_exists lib/replacedWithHigherRes
  assert_not_exists lib/ReplacedImages.tsv
}

# bats test_tags=TAG-02
@test "REFETCH of a path dates an image left with no date tag, as a DUPE does" {
  processURI small.png 2> /dev/null
  rm -r lib/tags/Date
  SIL_REFETCH=1
  run processURI small.png
  assert_success
  assert_output --partial "[REFETCHED]"
  assert_output --partial "Dated 2026-10-31, as it had no date tag"
}

# --- REFETCH does what a first load does ---------------------------------
# bats file_tags=REQ-05,TAG-07,REQ-17

@test "REFETCH adds automatic tags and a name, for a path or hash, though the file is the same" {
  local uri
  cp small.png "a  pic.png"
  for uri in "a  pic.png" "$SMALL"; do
    SIL_AUTOTAG="" SIL_AUTOTITLE="" SIL_TAG="Old  Tag" SIL_REFETCH=0
    _silToday=2026-10-31
    processURI "a  pic.png" 2> /dev/null
    SIL_AUTOTAG="Auto/@BaseName" SIL_AUTOTITLE="My @BaseName" SIL_TAG="" SIL_REFETCH=1
    _silToday=2026-11-06
    run processURI "$uri"
    assert_success
    assert_output --partial "same file as before"
    assert_output --partial "Tagged: Auto/a pic"
    assert_output --partial "Named: 'My a pic' (AUTOTITLE)"
    assert_link_exists "lib/tags/Auto/a pic/My a pic.png"
    assert_link_exists "lib/tags/Old Tag/My a pic.png"
    assert_link_exists "lib/tags/Date/2026/2026-10-31/My a pic.png"
    assert_dir_not_exists lib/tags/Date/2026/2026-11-06
    removeImage "$SMALL"
  done
}

# bats test_tags=TAG-06
@test "REFETCH of a hash fills @FolderName from the path it fetched" {
  mkdir "My  Trip"
  cp small.png "My  Trip/a.png"
  processURI "My  Trip/a.png" 2> /dev/null
  SIL_AUTOTAG="In/@FolderName" SIL_REFETCH=1
  run processURI "$SMALL"
  assert_success
  assert_output --partial "Tagged: In/My Trip"
}

@test "REFETCH that replaces an image keeps its name and tags, adding automatic tags" {
  stubFetch
  SIL_TAG="Old  Tag"
  nameNextSet "My  Pic"
  processURI https://example.com/small.png 2> /dev/null
  cp big.png small.png
  SIL_TAG="Typed  Tag" SIL_AUTOTAG="Sites/@DomainName" SIL_AUTOTITLE="@BaseName" SIL_REFETCH=1
  run processURI https://example.com/small.png
  assert_success
  assert_output --partial "[REFETCHED] ${BIG:0:12} - replaced ${SMALL:0:12}"
  assert_output --partial "Tagged: Typed Tag, Sites/example_com"
  refute_output --partial "Named:"
  assert_link_exists "lib/tags/Old Tag/My Pic.png"
  assert_link_exists "lib/tags/Typed Tag/My Pic.png"
  assert_link_exists "lib/tags/Sites/example_com/My Pic.png"
  run libraryCheck
  assert_success
}

@test "a NAME given with REFETCH is used instead of the automatic name" {
  processURI small.png 2> /dev/null
  SIL_REFETCH=1 SIL_AUTOTITLE="@BaseName"
  nameNextSet "My  Pic"
  run processURI small.png
  assert_success
  assert_output --partial "Named: 'My Pic'"
  refute_output --partial "(AUTOTITLE)"
}

# bats test_tags=TAG-06
@test "REFETCH of a hash fills fields from the source fetched, not the newest" {
  stubFetch
  processURI https://example.com/small.png 2> /dev/null
  sourceAdd "$SMALL" https://other.example.org/gone/small.png
  SIL_REFETCH=1 SIL_AUTOTAG="Sites/@DomainName"
  run processURI "$SMALL"
  assert_success
  assert_output --partial "Tagged: Sites/example_com"
}

# bats test_tags=REQ-11
@test "UNTAG comes before the automatic tags of a REFETCH" {
  SIL_TAG="Old  Tag"
  processURI small.png 2> /dev/null
  SIL_TAG="" SIL_UNTAG="*" SIL_REFETCH=1 SIL_AUTOTAG="Auto  Tag"
  run processURI "$SMALL"
  assert_success
  assert_link_exists "lib/tags/Auto Tag/$SMALL.png"
  assert_not_exists "lib/tags/Old Tag"
  assert_not_exists lib/tags/Untagged
}

# bats test_tags=TAG-02,TAG-03
@test "REFETCH leaves a file with no tags Untagged, and dates one with no date" {
  local uri
  processURI small.png 2> /dev/null
  SIL_REFETCH=1
  for uri in small.png "$SMALL"; do
    rm -r lib/tags/Untagged
    run processURI "$uri"
    assert_success
    assert_output --partial "Tagged: Untagged"
    assert_link_exists "lib/tags/Untagged/$SMALL.png"
    run processURI "$uri"
    refute_output --partial "Tagged:"
    rm -r lib/tags/Date
    run processURI "$uri"
    assert_output --partial "Dated 2026-10-31, as it had no date tag"
  done
}

@test "REFETCH giving a DUPE of another image adds no automatic tags or name" {
  stubFetch
  processURI https://example.com/small.png 2> /dev/null
  storeImage big.png hash "$(imageFingerprint big.png)"
  cp big.png small.png
  SIL_REFETCH=1 SIL_AUTOTAG=Auto SIL_AUTOTITLE="@BaseName"
  run processURI "$SMALL"
  assert_success
  assert_output --partial "[DUPE] ${BIG:0:12}"
  refute_output --partial "Named:"
  assert_not_exists lib/tags/Auto
}

@test "a SILREFETCH block uses the library's automatic tags; a refused one halts it" {
  processURI small.png 2> /dev/null
  printf 'REFETCH\n%s\nREFETCH=off\n%s\n' "$SMALL" "$SMALL" > "my list.txt"
  printf 'AUTOTAG=Auto/@BaseName\n' >> lib/sil.conf
  run "$PROJECT_ROOT/sil" LIBRARY=lib HEADLESS "my list.txt"
  assert_success
  assert_output --partial "Tagged: Auto/small"
  assert_equal "$(grep -c 'Tagged:' <<< "$output")" 1
  assert_not_exists lib/tags/Untagged
  run "$PROJECT_ROOT/sil" LIBRARY=lib HEADLESS "AUTOTAG=Pics/@Nope" "my list.txt"
  assert_failure
  assert_output --partial "SIL stopped: an automatic tag applies"
  refute_output --partial "[REFETCHED]"
}

@test "REFETCH of a video adds automatic tags and a name" {
  cp "$PROJECT_ROOT/test/data/images/animated.gif" "my  clip.gif"
  ffmpeg -v error -nostdin -i "my  clip.gif" -pix_fmt yuv420p -vf "scale=64:64" "my  clip.mp4"
  processURI "my  clip.mp4" 2> /dev/null
  SIL_REFETCH=1 SIL_AUTOTAG="Auto  Tag" SIL_AUTOTITLE="@BaseName"
  run processURI "my  clip.mp4"
  assert_success
  assert_output --partial "[REFETCHED]"
  assert_link_exists "lib/tags/Auto Tag/my clip.mp4"
}

# --- REFETCH that fails --------------------------------------------------
# bats file_tags=REQ-05,REQ-08

@test "REFETCH of a path whose shrink fails its check is SHRINKFAIL, changing nothing" {
  processURI small.png 2> /dev/null
  SIL_REFETCH=1
  SIL_SHRINK=$(( 20 * 1024 ))
  SIL_SHRINKMINPSNR=90
  run processURI small.png
  assert_failure
  assert_output --partial "[SHRINKFAIL]"
  assert_exists "$(storedImagePath "$SMALL" png)"
  assert_not_exists lib/replacedWithHigherRes
}

# bats test_tags=REQ-11
@test "a hash with REMOVE and REFETCH is removed, not downloaded" {
  stubFetch
  processURI https://example.com/small.png 2> /dev/null
  SIL_REFETCH=1
  SIL_REMOVE=1
  run processURI "$SMALL"
  assert_success
  assert_output --partial "[REMOVED]"
  refute_output --partial "Refetching"
}

@test "REFETCHED, NOSOURCE and NOMATCH have report legends" {
  isSuccessTag REFETCHED
  isSuccessTag NOSOURCE && return 1
  isSuccessTag NOMATCH && return 1
  srcLib "report"
  [[ -n "${_silOutcomeMeaning[REFETCHED]}" ]]
  [[ -n "${_silOutcomeMeaning[NOSOURCE]}" ]]
  [[ -n "${_silOutcomeMeaning[NOMATCH]}" ]]
}

# bats test_tags=REQ-10
@test "new libraries already ignore the replaced folder" {
  assert_file_contains lib/.gitignore '^replacedWithHigherRes/$'
  assert_file_contains lib/.gitattributes '^ReplacedImages.tsv merge=union$'
}

# bats test_tags=REQ-10
@test "older libraries gain the git settings at their first replacement" {
  printf '.tmp/' > lib/.gitignore
  : > lib/.gitattributes
  upgrade
  convert small.png -resize 300% bigger.png
  processURI bigger.png 2> /dev/null
  run cat lib/.gitignore
  assert_output ".tmp/
/images/localSources.txt
replacedWithHigherRes/"
  run cat lib/.gitattributes
  assert_output "ReplacedImages.tsv merge=union"
}

@test "UPGRADED is a success with a report legend" {
  isSuccessTag UPGRADED
  srcLib "report"
  [[ -n "${_silOutcomeMeaning[UPGRADED]}" ]]
}
