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

@test "REFETCH of a known URL can upgrade its image" {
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
  assert_output --partial "[UPGRADED] ${BIG:0:12}"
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
  assert_output --regexp "\[REFETCHED\] ${BIG:0:12} - replaced ${SMALL:0:12} \(.*, 320x240 -> 640x480, PSNR [0-9.]+ dB, [0-9]+ of 256 bits differ\)"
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
