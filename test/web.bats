#!/usr/bin/env bats
## Tests for src/web.sh (BUILDWEB and the web page stamp)

# Each bats test runs in its own subshell, which is intended, and SIL_*
# parameters are read by the sourced code
# shellcheck disable=SC2030,SC2031,SC2034

load test_helper

setup() {
  setup_sandbox
  myDir="$PROJECT_ROOT"
  source "$PROJECT_ROOT/src/utils.sh"
  srcLib "web"
  srcLib "library"
  SIL_LIBRARY="$TEST_SANDBOX/lib"
  initLibrary "$SIL_LIBRARY" 2> /dev/null
  DATA="$PROJECT_ROOT/test/data/images"
  _silToday=2026-03-04
  storeImage "$DATA/plasma.png" plasma
  storeImage "$DATA/animated.gif" anim
  dateTagImage "$plasma"
  tagImage "$plasma" Animal/Dog
  tagImage "$plasma" Meme
  markUntagged "$anim"
}

teardown() {
  teardown_sandbox
}

## The data file's line for an image
function imageRow {
  grep "^\[\"$1\"" "$SIL_LIBRARY/web/imageData.js"
}

# bats test_tags=WEB-01
@test "jsonEscape escapes quotes and backslashes, and blanks control characters" {
  run jsonEscape $'a"b\\c\nd'
  assert_output 'a\"b\\c d'
}

# bats test_tags=WEB-01
@test "buildWeb writes the page, its files and data" {
  local bytes
  bytes=$(( $(stat -c %s "$DATA/plasma.png") + $(stat -c %s "$DATA/animated.gif") ))
  run buildWeb
  assert_success
  assert_output --regexp "2 images, $(humanSize "$bytes"), [0-9]+ seconds?"
  assert_output --partial "Open in a web browser: $SIL_LIBRARY/WebSIL.html"
  assert_file_exists "$SIL_LIBRARY/WebSIL.html"
  assert_file_exists "$SIL_LIBRARY/web/websil.js"
  assert_file_exists "$SIL_LIBRARY/web/websil.css"
  assert_file_exists "$SIL_LIBRARY/web/imageData.js"
  assert_file_exists "$SIL_LIBRARY/web/silStamp.js"
}

# bats test_tags=WEB-11
@test "buildWeb records the WEBACCENT color, blue by default" {
  buildWeb 2> /dev/null
  grep -q '"accent":"blue"' "$SIL_LIBRARY/web/imageData.js"
  SIL_WEBACCENT='#3a7bd5'
  buildWeb 2> /dev/null
  grep -q '"accent":"#3a7bd5"' "$SIL_LIBRARY/web/imageData.js"
}

# bats test_tags=WEB-01
@test "buildWeb records the time zone, for browsers that hide theirs" {
  TZ='America/New_York' buildWeb 2> /dev/null
  grep -q '"timeZone":"America/New_York"' "$SIL_LIBRARY/web/imageData.js"
}

# bats test_tags=WEB-08
@test "buildWeb records WEBPIXELRATIO, null by default" {
  buildWeb 2> /dev/null
  grep -q '"pixelRatio":null,' "$SIL_LIBRARY/web/imageData.js"
  SIL_WEBPIXELRATIO=1.25
  buildWeb 2> /dev/null
  grep -q '"pixelRatio":1.25,' "$SIL_LIBRARY/web/imageData.js"
}

# bats test_tags=WEB-27
@test "buildWeb records the import settings of the defaults and conf files" {
  local want
  printf 'SHRINK=1.5mb\nMAXEDGE=1920px\n' > "$HOME/.sil.conf"
  printf 'FLATTEN\nMAXVIDEDGE=1280\nSHRINKMINQUAL=55\nSHRINKVID=low\n' > "$SIL_LIBRARY/sil.conf"
  buildWeb 2> /dev/null
  want='"importSettings":{"MAXEDGE":"1920","SHRINK":"1536kb","SHRINKTRIGGER":"2","SHRINKMINSAVE":"25",'
  want+='"SHRINKMINQUAL":"55","SHRINKMINPSNR":"30","FLATTEN":"on","MAXVIDEDGE":"1280","SHRINKVID":"LOW",'
  want+='"SHRINKVIDPSNR":"18","REFETCHPSNR":"18","DUPETAG":"Check - Potential Duplicates"},'
  grep -qF "$want" "$SIL_LIBRARY/web/imageData.js"
}

# bats test_tags=WEB-27
@test "buildWeb leaves the run's own settings out of the import settings, and keeps them" {
  printf 'SHRINK=400kb\n' > "$SIL_LIBRARY/sil.conf"
  SIL_SHRINK=1000
  SIL_FLATTEN=1
  buildWeb 2> /dev/null
  grep -qF '"importSettings":{"MAXEDGE":"0","SHRINK":"400kb",' "$SIL_LIBRARY/web/imageData.js"
  grep -qF '"FLATTEN":"off",' "$SIL_LIBRARY/web/imageData.js"
  [[ "$SIL_SHRINK" == 1000 && "$SIL_FLATTEN" == 1 ]]
}

# bats test_tags=WEB-27
@test "webImportSettings writes sizes as SIL reads them" {
  local size want
  for size in 0:0 2m:2mb 300kb:300kb 1000b:1000b; do
    printf 'SHRINK=%s\n' "${size%%:*}" > "$SIL_LIBRARY/sil.conf"
    want=",\"SHRINK\":\"${size#*:}\","
    run webImportSettings
    assert_output --partial "$want"
  done
}

# bats test_tags=WEB-50
@test "webImportSettings gives DUPETAG, by default and as sil.conf sets it" {
  run webImportSettings
  assert_output --partial ',"DUPETAG":"Check - Potential Duplicates"}'
  printf 'DUPETAG=Check/Two  words, Review/@BaseName\n' > "$SIL_LIBRARY/sil.conf"
  run webImportSettings
  assert_output --partial ',"DUPETAG":"Check/Two  words, Review/@BaseName"}'
  printf 'DUPETAG=\n' > "$SIL_LIBRARY/sil.conf"
  run webImportSettings
  assert_output --partial ',"DUPETAG":""}'
}

# bats test_tags=WEB-10
@test "buildWeb records the version of SIL that built it" {
  buildWeb 2> /dev/null
  grep -qF "\"sil\":\"$(silVersion)\"," "$SIL_LIBRARY/web/imageData.js"
}

# bats test_tags=REQ-06,WEB-08
@test "WEBPIXELRATIO in a manifest is ignored with a warning" {
  printf '%s\n' "WEBPIXELRATIO=1" "$plasma" > m.txt
  run "$PROJECT_ROOT/sil" LIBRARY="$SIL_LIBRARY" m.txt
  assert_success
  assert_output --partial "WEBPIXELRATIO can't be set in a manifest"
}

# bats test_tags=WEB-01
@test "localTimeZone ignores TZ values that aren't zone names" {
  TZ='/etc/../bad"zone' run localTimeZone
  assert_success
  assert_output ''
}

# bats test_tags=WEB-01
@test "buildWeb records tags, sizes and dates, leaving out the date tag" {
  buildWeb 2> /dev/null
  local js="$SIL_LIBRARY/web/imageData.js" size
  run grep '^"tags":' "$js"
  assert_output '"tags":["Animal","Animal/Dog","Meme","Untagged"],'
  size="$(stat -c %s "lib/images/${plasma:0:2}/$plasma.png")"
  run imageRow "$plasma"
  assert_output --regexp "^\[\"$plasma\",\"png\",$size,\"2026-03-04\",\[1,2\]\]"
  run imageRow "$anim"
  assert_output --regexp ",null,\[3\]\]"
}

# bats test_tags=WEB-01
@test "buildWeb records tags and dates of renamed links" {
  find lib/tags -type l -lname "*/$plasma.png" -execdir mv {} Rex.png \;
  buildWeb 2> /dev/null
  run imageRow "$plasma"
  assert_output --regexp ",\"2026-03-04\",\[1,2\]\]"
}

# bats test_tags=WEB-01
@test "webDataJs records how many hash characters tell images apart" {
  local a b c
  a="0060d$(printf '0%.0s' {1..35})"
  b="0061a$(printf '0%.0s' {1..35})"
  c="7f$(printf '0%.0s' {1..38})"
  run webDataJs 0 < <(printf 'I\t%s.jpg\t1\n' "$a" "$b" "$c")
  assert_success
  assert_output --partial '"prefix":4,'
  assert_output --partial "[\"$a\",\"jpg\""
}

# bats test_tags=WEB-10
@test "webDataJs totals the image sizes" {
  run webDataJs 0 < <(printf 'I\t%s.jpg\t%s\n' "$(printf 'a%.0s' {1..40})" 3000000000 \
    "$(printf 'b%.0s' {1..40})" 5)
  assert_output --partial '"bytes":3000000005};'
}

# bats test_tags=WEB-01
@test "webDataJs prefix is 1 for one image, and 0 for none" {
  run webDataJs 0 < <(printf 'I\t%s.png\t1\n' "$(printf 'a%.0s' {1..40})")
  assert_output --partial '"prefix":1,'
  run webDataJs 0 < /dev/null
  assert_output --partial '"prefix":0,"bytes":0};'
}

# bats test_tags=WEB-01
@test "buildWeb numbers the first tag 0, not blank" {
  tagImage "$anim" Animal
  buildWeb 2> /dev/null
  run imageRow "$anim"
  assert_output --regexp ",null,\[0,3\]\]"
}

# bats test_tags=WEB-01
@test "buildWeb records LINK aliases once, not their contents again" {
  linkTag 'Funny -> Meme' 2> /dev/null
  buildWeb 2> /dev/null
  run grep '^"aliases":' "$SIL_LIBRARY/web/imageData.js"
  assert_output '"aliases":[["Funny","Meme"]],'
  run imageRow "$plasma"
  assert_output --partial ",[1,2]]"
  refute_output --partial "Funny"
}

# bats test_tags=WEB-01,WEB-19
@test "buildWeb records SEEALSO links apart from LINK aliases" {
  linkTag 'Big Pet/Good Dog -> Animal/Dog' 2> /dev/null
  seeAlsoTag 'Big Pet -> Meme' 2> /dev/null
  seeAlsoTag 'Meme -> Big Pet' 2> /dev/null
  buildWeb 2> /dev/null
  run grep '^"aliases":' "$SIL_LIBRARY/web/imageData.js"
  assert_output '"aliases":[["Big Pet/Good Dog","Animal/Dog"]],'
  run grep '^"seeAlso":' "$SIL_LIBRARY/web/imageData.js"
  assert_output '"seeAlso":[["Big Pet/See also - Meme","Meme"],["Meme/See also - Big Pet","Big Pet"]],'
}

# bats test_tags=WEB-01
@test "buildWeb records REMAPs, each to its final target" {
  remapAdd 'Pup -> Dog' 2> /dev/null
  remapAdd 'Dog -> Animal/Canine' 2> /dev/null
  buildWeb 2> /dev/null
  run grep '^"remaps":' "$SIL_LIBRARY/web/imageData.js"
  assert_output '"remaps":[["Dog","Animal/Canine"],["Pup","Animal/Canine"]],'
}

# bats test_tags=WEB-01
@test "buildWeb records no REMAPs for a library without them" {
  buildWeb 2> /dev/null
  run grep '^"remaps":' "$SIL_LIBRARY/web/imageData.js"
  assert_output '"remaps":[],'
}

# bats test_tags=WEB-01,WEB-49
@test "buildWeb records pairs of stored images, by their place in the data" {
  local gone third first second
  gone="$(printf 'e%.0s' {1..40})"
  storeImage "$DATA/transparent.png" third
  { printf '%s %s PSNR 34.25\n' "$plasma" "$anim"
    printf '%s %s FINGERPRINT 91\n' "$anim" "$plasma"
    printf '%s %s CROP 97.5\n' "$plasma" "$gone"; } | pairsAdd
  printf 'not a pair\n' >> "$SIL_LIBRARY/images/dupePairs.txt"
  buildWeb 2> /dev/null
  ## Images are listed by hash, and counted from 0
  read -r first second < <(printf '%s\n' "$plasma" "$anim" "$third" | LC_ALL=C sort \
    | grep -nvx "$third" | cut -d: -f1 | paste -sd ' ')
  run grep '^"pairs":' "$SIL_LIBRARY/web/imageData.js"
  assert_output --regexp "^\"pairs\":\[\[$(( first - 1 )),$(( second - 1 )),\"FINGERPRINT\",91\.0\],\
\[$(( first - 1 )),$(( second - 1 )),\"PSNR\",34\.[23]\]\],\$"
}

# bats test_tags=WEB-01,WEB-49
@test "buildWeb records no pairs for a library without them" {
  buildWeb 2> /dev/null
  run grep '^"pairs":' "$SIL_LIBRARY/web/imageData.js"
  assert_output '"pairs":[],'
}

# bats test_tags=WEB-01
@test "buildWeb data is valid JavaScript, even for an awkward library path" {
  command -v node > /dev/null || skip "node is not installed"
  local odd="$TEST_SANDBOX/it's \"odd\" \\ here"
  mv "$SIL_LIBRARY" "$odd"
  SIL_LIBRARY="$odd"
  printf '%s %s PSNR 34.2\n' "$plasma" "$anim" | pairsAdd
  buildWeb 2> /dev/null
  run node -e 'global.window = {}; require(process.argv[1]);
    const d = window.SIL_DATA; console.log(d.library, d.images.length, d.pairs.length)' "$odd/web/imageData.js"
  assert_success
  assert_output "$odd 2 1"
}

# bats test_tags=REQ-10,WEB-02
@test "buildWeb keeps the page out of git, once" {
  grep -v '^/web/$' "$SIL_LIBRARY/.gitignore" > gi && mv gi "$SIL_LIBRARY/.gitignore"
  buildWeb 2> /dev/null
  buildWeb 2> /dev/null
  run grep -c '^/web/$' "$SIL_LIBRARY/.gitignore"
  assert_output 1
}

# bats test_tags=WEB-01
@test "buildWeb leaves a stamp that doesn't call fresh data out of date" {
  buildWeb 2> /dev/null
  local built changed
  built="$(grep -o '"built":[0-9]*' "$SIL_LIBRARY/web/imageData.js")"
  changed="$(grep -o '"changed":[0-9]*' "$SIL_LIBRARY/web/silStamp.js")"
  assert_equal "${changed#*:}" "${built#*:}"
}

# bats test_tags=WEB-01
@test "webStamp does nothing for a library without a web page" {
  run webStamp
  assert_success
  assert_not_exists "$SIL_LIBRARY/web"
}

# bats test_tags=WEB-01
@test "webStamp keeps the build time and records the command" {
  buildWeb 2> /dev/null
  sed -i 's/"built":[0-9]*/"built":123/' "$SIL_LIBRARY/web/silStamp.js"
  _silWebCommand='sil TAG="Dog" x.jpg'
  webStamp "$(date +%s)"
  run cat "$SIL_LIBRARY/web/silStamp.js"
  assert_output --partial '"built":123,'
  assert_output --partial '"command":"sil TAG=\"Dog\" x.jpg"'
}

# bats test_tags=WEB-01,REQ-05
@test "webCommandLine cuts local paths to their last part, keeping URLs and tags" {
  run webCommandLine "LIBRARY=/home/me/My  Lib/" "library = '/home/me/Other  Lib'" \
    "CDFOLDER=~/Rips/Get  Nervous" ALBUMART=/scans/front.jpg GIFFOLDER=/tmp/gifs \
    "FILEFOLDER=/home/me/All  Files/" IMAGEFOLDER=~/Pics VIDEOFOLDER=../Vids \
    "FINDDUPES=/home/me/My  Pics/f.jpg" FINDDUPES=ALL TAG=Animal/Dog TOR https://example.com/a/b.jpg file:///home/me/c.jpg \
    "/home/me/My  Pics/d  e.jpg" ../list.txt 0123456789ab
  assert_output "sil LIBRARY=My  Lib library =Other  Lib CDFOLDER=Get  Nervous ALBUMART=front.jpg\
 GIFFOLDER=gifs FILEFOLDER=All  Files IMAGEFOLDER=Pics VIDEOFOLDER=Vids FINDDUPES=f.jpg FINDDUPES=ALL TAG=Animal/Dog TOR https://example.com/a/b.jpg c.jpg d  e.jpg list.txt 0123456789ab"
}

# bats test_tags=WEB-01
@test "sil runs update the stamp only when they change the library" {
  ## Dated, so CHECK finds nothing to fix (setup leaves it undated, for the
  ## null date test)
  dateTagImage "$anim"
  buildWeb 2> /dev/null
  local stamp="$SIL_LIBRARY/web/silStamp.js"
  sed -i 's/"changed":[0-9]*/"changed":1/' "$stamp"
  run "$PROJECT_ROOT/sil" LIBRARY="$SIL_LIBRARY" CHECK
  assert_success
  assert_file_contains "$stamp" '"changed":1,'
  ## Already tagged Meme: nothing changes
  run "$PROJECT_ROOT/sil" LIBRARY="$SIL_LIBRARY" TAG=Meme "$plasma"
  assert_success
  assert_file_contains "$stamp" '"changed":1,'
  run "$PROJECT_ROOT/sil" LIBRARY="$SIL_LIBRARY" TAG=Cat "$plasma"
  assert_success
  assert_file_not_contains "$stamp" '"changed":1,'
  assert_file_contains "$stamp" 'TAG=Cat'
}

# bats test_tags=WEB-01,WEB-49
@test "a search updates the stamp if it records a pair, even with no tag to give" {
  convert -size 100x80 -seed 1 plasma:fractal "one  a.png"
  convert "one  a.png" -quality 50 "one  b.jpg"
  local a b stamp="$SIL_LIBRARY/web/silStamp.js"
  storeImage "one  a.png" a
  storeImage "one  b.jpg" b
  buildWeb 2> /dev/null
  sed -i 's/"changed":[0-9]*/"changed":1/' "$stamp"
  run "$PROJECT_ROOT/sil" LIBRARY="$SIL_LIBRARY" DUPETAG= FINDDUPES="$a"
  assert_success
  assert_output --partial "new: 1"
  assert_file_not_contains "$stamp" '"changed":1,'
  ## Found before: nothing changes
  buildWeb 2> /dev/null
  sed -i 's/"changed":[0-9]*/"changed":1/' "$stamp"
  run "$PROJECT_ROOT/sil" LIBRARY="$SIL_LIBRARY" DUPETAG= FINDDUPES="$a"
  assert_success
  assert_output --partial "new: 0"
  assert_file_contains "$stamp" '"changed":1,'
}

# bats test_tags=WEB-01
@test "a run that changes the library before its BUILDWEB leaves fresh data" {
  buildWeb 2> /dev/null
  run "$PROJECT_ROOT/sil" LIBRARY="$SIL_LIBRARY" TAG=Dog BUILDWEB "$plasma"
  assert_success
  local built changed
  built="$(grep -o '"built":[0-9]*' "$SIL_LIBRARY/web/imageData.js")"
  changed="$(grep -o '"changed":[0-9]*' "$SIL_LIBRARY/web/silStamp.js")"
  assert_equal "${changed#*:}" "${built#*:}"
}

# bats test_tags=WEB-02
@test "recording GITWEB keeps the stamp's change time and command" {
  buildWeb 2> /dev/null
  local stamp="$SIL_LIBRARY/web/silStamp.js"
  sed -i 's/"changed":[0-9]*/"changed":1/; s/"command":".*"/"command":"sil TAG=\\"Dog\\" x.jpg"/' "$stamp"
  run "$PROJECT_ROOT/sil" LIBRARY="$SIL_LIBRARY" GITWEB=on
  assert_success
  assert_file_contains "$stamp" '"changed":1,'
  assert_file_contains "$stamp" '"command":"sil TAG=\\"Dog\\" x.jpg",'
  assert_file_contains "$stamp" '"gitweb":true'
}

# bats test_tags=WEB-01
@test "sil BUILDWEB builds after processing its manifests" {
  printf '%s\n' "TAG=Space Ships" "$plasma" > m.txt
  run "$PROJECT_ROOT/sil" LIBRARY="$SIL_LIBRARY" BUILDWEB m.txt
  assert_success
  assert_file_contains "$SIL_LIBRARY/web/imageData.js" '"Space Ships"'
}

# bats test_tags=REQ-06,WEB-01
@test "BUILDWEB in a manifest is ignored with a warning" {
  printf '%s\n' "BUILDWEB" "$plasma" > m.txt
  run "$PROJECT_ROOT/sil" LIBRARY="$SIL_LIBRARY" m.txt
  assert_success
  assert_output --partial "BUILDWEB can't be set in a manifest"
  assert_not_exists "$SIL_LIBRARY/web"
}

# bats test_tags=REQ-06,WEB-11
@test "WEBACCENT in a manifest is ignored with a warning" {
  printf '%s\n' "WEBACCENT=rose" "$plasma" > m.txt
  run "$PROJECT_ROOT/sil" LIBRARY="$SIL_LIBRARY" m.txt
  assert_success
  assert_output --partial "WEBACCENT can't be set in a manifest"
}

# bats test_tags=WEB-01
@test "buildWeb data is valid JavaScript for tag folders SIL wouldn't make" {
  command -v node > /dev/null || skip "node is not installed"
  mkdir -p "$SIL_LIBRARY/tags/Say \"Hi\"" "$SIL_LIBRARY/tags/Back\\slash"
  tagImage "$plasma" 'Say "Hi"'
  buildWeb 2> /dev/null
  run node -e 'global.window = {}; require(process.argv[1]);
    const d = window.SIL_DATA, im = d.images.find((i) => i[0] === process.argv[2]);
    console.log(d.tags.filter((t) => /["\\]/.test(t)).join("|"));
    console.log(im[4].map((n) => d.tags[n]).join("|"))' "$SIL_LIBRARY/web/imageData.js" "$plasma"
  assert_success
  assert_line --index 0 'Back\slash|Say "Hi"'
  assert_line --index 1 --partial 'Say "Hi"'
}

## The stamp's GITWEB value
function stampGitweb {
  grep -o '"gitweb":[a-z]*' "$SIL_LIBRARY/web/silStamp.js"
}

# bats test_tags=WEB-23
@test "web data files start with a comment saying they are generated" {
  buildWeb 2> /dev/null
  local f
  for f in WebSIL.html web/websil.js web/websil.css web/imageData.js web/silStamp.js; do
    ## The opening comment, up to its close
    run sed -n '1,/\*\/\|-->/p' "$SIL_LIBRARY/$f"
    assert_output --regexp "^(<!doctype html>.)?(/\*|<!--)"
    assert_output --regexp "[Dd]o not[[:space:]]+(\* )?edit"
  done
}

# bats test_tags=WEB-23
@test "webStamp writes one value to a line, as valid JavaScript" {
  buildWeb 2> /dev/null
  local stamp="$SIL_LIBRARY/web/silStamp.js"
  assert_file_contains "$stamp" '^  "built":[0-9]*,$'
  assert_file_contains "$stamp" '^  "gitweb":false$'
  command -v node > /dev/null || skip "node is not installed"
  run node -e 'global.window = {}; require(process.argv[1]);
    console.log(window.SIL_STAMP.gitweb, window.SIL_STAMP.built > 0)' "$stamp"
  assert_output "false true"
}

# bats test_tags=REQ-10,WEB-02
@test "GITWEB on lets git share the page, and is kept by later runs" {
  SIL_GITWEB=1
  run buildWeb
  assert_success
  assert_output --partial "git -C '$SIL_LIBRARY' add web WebSIL.html"
  assert_file_not_contains "$SIL_LIBRARY/.gitignore" '^/web/$'
  assert_file_not_contains "$SIL_LIBRARY/.gitignore" '^/WebSIL.html$'
  run stampGitweb
  assert_output '"gitweb":true'
  unset SIL_GITWEB
  webStamp
  run buildWeb
  refute_output --partial "GITWEB"
  run stampGitweb
  assert_output '"gitweb":true'
  assert_file_not_contains "$SIL_LIBRARY/.gitignore" '^/web/$'
}

# bats test_tags=REQ-10,WEB-02
@test "GITWEB off ignores the page again, and says how to remove committed copies" {
  command -v git > /dev/null || skip "git is not installed"
  SIL_GITWEB=1
  buildWeb 2> /dev/null
  git -C "$SIL_LIBRARY" init -q
  git -C "$SIL_LIBRARY" add web WebSIL.html
  SIL_GITWEB=0
  run buildWeb
  assert_success
  assert_output --partial "rm -r --cached web WebSIL.html"
  assert_file_contains "$SIL_LIBRARY/.gitignore" '^/web/$'
  assert_file_contains "$SIL_LIBRARY/.gitignore" '^/WebSIL.html$'
  run stampGitweb
  assert_output '"gitweb":false'
  run buildWeb
  refute_output --partial "cached"
}

# bats test_tags=REQ-10,WEB-02
@test "sil GITWEB without BUILDWEB records it for the next build" {
  buildWeb 2> /dev/null
  run "$PROJECT_ROOT/sil" LIBRARY="$SIL_LIBRARY" WEBGIT
  assert_success
  assert_output --partial "next BUILDWEB applies it"
  run stampGitweb
  assert_output '"gitweb":true'
  assert_file_contains "$SIL_LIBRARY/.gitignore" '^/web/$'
  run "$PROJECT_ROOT/sil" LIBRARY="$SIL_LIBRARY" BUILDWEB
  assert_success
  assert_file_not_contains "$SIL_LIBRARY/.gitignore" '^/web/$'
}

# bats test_tags=REQ-10,WEB-02
@test "sil GITWEB is ignored with a warning for a library without a web page" {
  run "$PROJECT_ROOT/sil" LIBRARY="$SIL_LIBRARY" GITWEB=on
  assert_success
  assert_output --partial "GITWEB ignored"
  assert_not_exists "$SIL_LIBRARY/web"
}

# bats test_tags=REQ-06,WEB-02
@test "GITWEB in a manifest is kept after the manifest ends" {
  buildWeb 2> /dev/null
  printf '%s\n' "GITWEB" "$plasma" > m.txt
  run "$PROJECT_ROOT/sil" LIBRARY="$SIL_LIBRARY" m.txt
  assert_success
  assert_output --partial "next BUILDWEB applies it"
  run stampGitweb
  assert_output '"gitweb":true'
  run "$PROJECT_ROOT/sil" LIBRARY="$SIL_LIBRARY" BUILDWEB
  assert_success
  assert_file_not_contains "$SIL_LIBRARY/.gitignore" '^/web/$'
}

# bats test_tags=REQ-06,WEB-02
@test "GITWEB=off in a manifest with BUILDWEB applies to that build" {
  SIL_GITWEB=1
  buildWeb 2> /dev/null
  printf '%s\n' "GITWEB=off" "$plasma" > m.txt
  run "$PROJECT_ROOT/sil" LIBRARY="$SIL_LIBRARY" BUILDWEB m.txt
  assert_success
  refute_output --partial "next BUILDWEB"
  assert_file_contains "$SIL_LIBRARY/.gitignore" '^/web/$'
  run stampGitweb
  assert_output '"gitweb":false'
}

# bats test_tags=REQ-16,WEB-01
@test "buildWeb records named images' link names, numbers included" {
  storeImage "$DATA/transparent.png" trans
  nameSet "$plasma" "Spotted  dog" 2> /dev/null
  nameSet "$anim" "spotted  DOG" 2> /dev/null
  buildWeb 2> /dev/null
  run imageRow "$plasma"
  assert_output --regexp ",\[1,2\],\"Spotted  dog~2\"\]"
  run imageRow "$anim"
  assert_output --regexp ",\[3\],\"spotted  DOG~1\"\]"
  run imageRow "$trans"
  assert_output --regexp ",\[[0-9,]*\]\],?$"
}

# bats test_tags=REQ-16,WEB-01
@test "buildWeb data is valid JavaScript for names edited by hand" {
  command -v node > /dev/null || skip "node is not installed"
  printf '%s A "quoted" \\ name\n' "$plasma" > "$SIL_LIBRARY/images/names.txt"
  buildWeb 2> /dev/null
  run node -e 'global.window = {}; require(process.argv[1]);
    console.log(window.SIL_DATA.images.find((i) => i[0] === process.argv[2])[5])' \
    "$SIL_LIBRARY/web/imageData.js" "$plasma"
  assert_success
  assert_output 'A "quoted" \ name'
}

# bats test_tags=WEB-01,WEB-34
@test "buildWeb puts audio in the data and its totals, counted apart from images" {
  local before
  buildWeb 2> /dev/null
  before="$(tail -n 1 "$SIL_LIBRARY/web/imageData.js")"
  makeClip mp3 "a  song.mp3"
  makeClip vorbis "a  song.ogg"
  local id
  storeImage "a  song.mp3" id
  tagImage "$id" Animal/Dog
  storeImage "a  song.ogg" id
  run buildWeb
  assert_success
  assert_output --partial "2 images and 2 audio files,"
  run grep -c -E '^\["[0-9a-f]{40}","(mp3|ogg)"' "$SIL_LIBRARY/web/imageData.js"
  assert_output 2
  run grep -c -E '^\["[0-9a-f]{40}","mp3",[0-9]+,(null|"[0-9-]+"),\[[0-9]+\]' "$SIL_LIBRARY/web/imageData.js"
  assert_output 1
  [[ "$(tail -n 1 "$SIL_LIBRARY/web/imageData.js")" != "$before" ]]
}
