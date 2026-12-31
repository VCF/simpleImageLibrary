#!/usr/bin/env bats
## Tests for src/params.sh

# Each bats test runs in its own subshell, which is intended
# shellcheck disable=SC2030,SC2031

load test_helper

setup() {
  setup_sandbox
  myDir="$PROJECT_ROOT"
  source "$PROJECT_ROOT/src/utils.sh"
  srcLib "params"
  resetParams
}

teardown() {
  teardown_sandbox
}

# --- helpers ---------------------------------------------------------
# bats file_tags=UI-03

@test "trim strips surrounding whitespace only" {
  run trim $'  \tMeme / Politics \t '
  assert_output "Meme / Politics"
}

@test "squeezeSpaces makes any whitespace one space, trimmed" {
  squeezeSpaces $' \t Big \t red  \n thing  ' s
  assert_equal "$s" "Big red thing"
  squeezeSpaces "  " s
  assert_equal "$s" ""
}

@test "unquote strips one matching pair of quotes" {
  run unquote "'Meme/Politics'"
  assert_output "Meme/Politics"
  run unquote '"a b"'
  assert_output "a b"
  run unquote "'mismatched\""
  assert_output "'mismatched\""
}

# --- name resolution -------------------------------------------------

@test "paramCanonical is case-insensitive and resolves aliases" {
  run paramCanonical tag
  assert_output "TAG"
  run paramCanonical TaGs
  assert_output "TAG"
  run paramCanonical usetor
  assert_output "TOR"
  run paramCanonical silstop
  assert_output "STOPSIL"
  run paramCanonical maptag
  assert_output "REMAP"
  run paramCanonical TagMap
  assert_output "REMAP"
  run paramCanonical map
  assert_output "REMAP"
  run paramCanonical RenameTag
  assert_output "TAGRENAME"
  run paramCanonical CdFolder
  assert_output "ALBUMFOLDER"
  run paramCanonical coverart
  assert_output "ALBUMART"
  run paramCanonical webgit
  assert_output "GITWEB"
  run paramCanonical UnTags
  assert_output "UNTAG"
  for name in makegif SilMakeGif EXPORTGIF gifexport; do
    run paramCanonical "$name"
    assert_output "MAKEGIF"
  done
}

@test "GITWEB has no default, so an unset value means not given" {
  [[ -z "${SIL_GITWEB:-}" ]]
  setParamToken GITWEB=off
  assert_equal "$SIL_GITWEB" 0
}

@test "paramCanonical fails on unknown or empty names" {
  run paramCanonical bogus
  assert_failure
  run paramCanonical ""
  assert_failure
}

@test "isParamToken accepts params and rejects URIs and paths" {
  isParamToken "TOR"
  isParamToken "tag=Meme"
  isParamToken "TAG = Meme"
  run isParamToken "https://example.com/a.jpg?tag=1"
  assert_failure
  run isParamToken "./TOR"
  assert_failure
  run isParamToken "f1d2d2f924e986ac86fdf7b36c94bcdf32beec15"
  assert_failure
}

# --- setting values --------------------------------------------------

@test "setParamToken sets value parameters, trimmed and unquoted" {
  setParamToken "tags = 'Humor , Politics/Humor' "
  assert_equal "$SIL_TAG" "Humor , Politics/Humor"
}

@test "repeating a parameter replaces its value" {
  setParamToken "TAG=Meme"
  setParamToken "tags=Politics"
  assert_equal "$SIL_TAG" "Politics"
}

@test "setParamToken keeps '=' inside values" {
  setParamToken "LINK=a=b"
  assert_equal "$SIL_LINK" "a=b"
}

@test "flags: bare or any value sets; 0, no, false and off unset, any case" {
  setParamToken "TOR"
  assert_equal "$SIL_TOR" 1
  setParamToken "usetor=yes"
  assert_equal "$SIL_TOR" 1
  local v
  for v in 0 no NO false False off OFF; do
    setParamToken "TOR"
    setParamToken "TOR=$v"
    assert_equal "$SIL_TOR" 0
  done
}

@test "flagIsSet reflects flag state" {
  setParamToken "TOR=0"
  run flagIsSet TOR
  assert_failure
  setParamToken "TOR"
  flagIsSet usetor
}

@test "value parameter without a value halts" {
  run setParamToken "TAG"
  assert_failure
  assert_output --partial "requires a value"
}

@test "an empty value clears TAG and UNTAG, but halts for others" {
  setParamToken "TAG=Foo"
  setParamToken "TAG="
  assert_equal "$SIL_TAG" ""
  setParamToken "UNTAG=Foo"
  setParamToken "UNTAG = "
  assert_equal "$SIL_UNTAG" ""
  run setParamToken "LINK="
  assert_failure
  assert_output --partial "requires a value"
}

# bats test_tags=TAG-07,REQ-17,REQ-05
@test "an empty value clears the automatic tags and names, and DUPETAG" {
  local p
  for p in AUTOTAG AUDIOAUTOTAG IMAGEAUTOTAG AUTOTITLE AUDIOAUTOTITLE IMAGEAUTOTITLE DUPETAG; do
    setParamToken "$p=x"
    setParamToken "$p="
    local var="SIL_$p"
    assert_equal "$p=${!var}" "$p="
  done
  assert_equal "$SIL_CLEANUNDERSCORE" 0
}

@test "a parameter's check runs when it is set, with where it was found" {
  _silParamCheck[AUTOTAG]=checkStub
  # shellcheck disable=SC2317  # Called by setParamToken
  checkStub() {
    printf 'checked %s=%s from %s\n' "$1" "$2" "$3" >&2
  }
  run setParamToken "autotag = Sites" "my list.txt line 3"
  assert_output "checked AUTOTAG=Sites from my list.txt line 3"
}

@test "unknown parameter warns and returns failure" {
  run setParamToken "BOGUS=1"
  assert_failure
  assert_output --partial "Unrecognized parameter 'BOGUS'"
}

@test "resetParams clears environment leakage and applies defaults" {
  SIL_TAG="leaked"
  resetParams
  assert_equal "${SIL_TAG+set}" ""
  assert_equal "$SIL_THRESHOLD" 90
  assert_equal "$SIL_DUPEPSNR" 18
  assert_equal "$SIL_DUPETAG" "Check - Potential Duplicates"
  assert_equal "$SIL_TOR" 0
}

# --- typed values ----------------------------------------------------

@test "parseSize: units, case, decimals, bare kb" {
  local -A cases=(
    [500]=512000 [500k]=512000 [500KB]=512000 [500 kb]=512000
    [2mb]=2097152 [2M]=2097152 [1.5mb]=1572864 [1g]=1073741824
    [10b]=10 [0]=0 [08]=8192
    # Two decimal places, one a leading zero: 1.25 and 1.05 MiB, to the byte
    [1.25mb]=1310720 [1.05m]=1101004
  )
  local k
  for k in "${!cases[@]}"; do
    run parseSize "$k"
    assert_output "${cases[$k]}"
  done
}

@test "parseSize rejects junk" {
  local bad
  for bad in "" big 5tb -1 1.5.2 kb "5 k b"; do
    run parseSize "$bad"
    assert_failure
  done
}

@test "size parameter is stored in bytes" {
  setParamToken "shrink = '500kb'"
  assert_equal "$SIL_SHRINK" 512000
}

@test "pixels parameters accept a whole number, with or without px, or 0" {
  local -A cases=([1920]=1920 [1920px]=1920 ['1920 PX']=1920 [16]=16 [0]=0 [0800]=800)
  local in
  assert_equal "$SIL_MAXEDGE" 0
  assert_equal "$SIL_MAXVIDEDGE" 0
  for in in "${!cases[@]}"; do
    setParamToken "MAXEDGE=$in"
    assert_equal "$SIL_MAXEDGE" "${cases[$in]}"
    setParamToken "MAXVIDEDGE=$in"
    assert_equal "$SIL_MAXVIDEDGE" "${cases[$in]}"
  done
}

@test "pixels parameters refuse a file size, saying the value is in pixels" {
  local bad
  for bad in 500kb 2mb 15 1 -100 19.5 50% big 99999999999999999999; do
    run setParamToken "MAXEDGE=$bad"
    assert_failure
    assert_output --partial "Invalid pixels for MAXEDGE: '$bad'"
    assert_output --partial "a number of pixels, 16 or more, not a file size"
  done
}

@test "percent parameters accept optional %, range 0-100" {
  setParamToken "SHRINKMINSAVE=30%"
  assert_equal "$SIL_SHRINKMINSAVE" 30
  setParamToken "THRESHOLD=098"
  assert_equal "$SIL_THRESHOLD" 98
  run setParamToken "THRESHOLD=101"
  assert_failure
  assert_output --partial "Invalid percent for THRESHOLD"
}

@test "number parameters accept positive decimals only" {
  setParamToken "SHRINKTRIGGER=1.5"
  assert_equal "$SIL_SHRINKTRIGGER" 1.5
  local bad
  for bad in 0 0.0 -2 two 1.; do
    run setParamToken "SHRINKTRIGGER=$bad"
    assert_failure
  done
}

@test "decibel parameters accept 0, decimals and an optional dB" {
  local -A cases=([30]=30 [27.5]=27.5 [30dB]=30 ['18 db']=18 [0]=0)
  local in
  for in in "${!cases[@]}"; do
    setParamToken "SHRINKMINPSNR=$in"
    assert_equal "$SIL_SHRINKMINPSNR" "${cases[$in]}"
  done
  setParamToken "SHRINKVIDPSNR=20"
  assert_equal "$SIL_SHRINKVIDPSNR" 20
  local bad
  for bad in -2 thirty 30% 1. 30dBs; do
    run setParamToken "SHRINKMINPSNR=$bad"
    assert_failure
    assert_output --partial "Invalid decibels for SHRINKMINPSNR"
  done
}

@test "level parameters accept names and aliases in any case" {
  local -A cases=(
    [HIGH]=HIGH [hi]=HIGH [H]=HIGH
    [Medium]=MEDIUM [med]=MEDIUM [m]=MEDIUM
    [low]=LOW [Lo]=LOW [l]=LOW
    [off]=OFF [0]=OFF [No]=OFF [false]=OFF
  )
  local k
  for k in "${!cases[@]}"; do
    setParamToken "SHRINKVID=$k"
    assert_equal "$SIL_SHRINKVID" "${cases[$k]}"
  done
}

@test "level parameters reject other values, with examples" {
  run setParamToken "SHRINKVID=best"
  assert_failure
  assert_output --partial "Invalid level for SHRINKVID"
  assert_output --partial "HIGH, MEDIUM, LOW"
}

@test "color parameters accept accent names in any case, and hex colors" {
  local -A cases=(
    [Teal]=teal [ROSE]=rose [blue]=blue
    ['#3A7BD5']='#3a7bd5' [3a7bd5]='#3a7bd5' ['#37b']='#3377bb' [ABC]='#aabbcc'
  )
  local k
  for k in "${!cases[@]}"; do
    setParamToken "WEBACCENT=$k"
    assert_equal "$SIL_WEBACCENT" "${cases[$k]}"
  done
}

@test "color parameters reject other values, with examples" {
  local bad
  for bad in purple '#12345' '#ggg' 'rgb(1,2,3)'; do
    run setParamToken "WEBACCENT=$bad"
    assert_failure
    assert_output --partial "Invalid color for WEBACCENT"
    assert_output --partial "teal"
  done
}

@test "WEBACCENT defaults to blue" {
  assert_equal "$SIL_WEBACCENT" blue
}

# bats test_tags=REQ-13
@test "SHARED defaults to off; only false-like values keep it off" {
  run flagIsSet SHARED
  assert_failure
  local value
  for value in 0 no false off; do
    setParamToken "SHARED=$value"
    run flagIsSet SHARED
    assert_failure
  done
  for value in on 1 yes; do
    setParamToken "SHARED=$value"
    flagIsSet SHARED
  done
  setParamToken SHARED
  flagIsSet SHARED
}

# bats test_tags=REQ-13
@test "the umask follows SHARED through each stage of loading settings" {
  loadParams
  assert_equal "$(umask)" 0077
  loadParams SHARED
  assert_equal "$(umask)" 0022

  mkdir lib
  echo "SHARED=on" > lib/sil.conf
  loadParams
  assert_equal "$(umask)" 0077
  SIL_LIBRARY="$TEST_SANDBOX/lib"
  saveParams
  loadLibraryParams
  assert_equal "$(umask)" 0022
  restoreParams
  assert_equal "$(umask)" 0077
  reloadParamsForLibrary "$TEST_SANDBOX/lib"
  assert_equal "$(umask)" 0022
}

# bats test_tags=REQ-02,REQ-13
@test "the command line overrides SHARED from a library's sil.conf" {
  mkdir lib
  echo "SHARED=on" > lib/sil.conf
  loadParams SHARED=off
  SIL_LIBRARY="$TEST_SANDBOX/lib"
  loadLibraryParams
  assert_equal "$(umask)" 0077
}

@test "KEEPLARGER defaults to off, and is a flag" {
  run flagIsSet KEEPLARGER
  assert_failure
  setParamToken KEEPLARGER=on
  flagIsSet KEEPLARGER
}

@test "SHRINKVID defaults to OFF" {
  assert_equal "$SIL_SHRINKVID" OFF
}

@test "GIFFOLDER defaults to gifexport; MAKEGIF has no default" {
  assert_equal "$SIL_GIFFOLDER" gifexport
  assert_equal "${SIL_MAKEGIF:-unset}" unset
  setParamToken EXPORTGIF=106b9886c90
  assert_equal "$SIL_MAKEGIF" 106b9886c90
}

@test "DUPEBY takes a metric in any case; FINDDUPES has no default, and is refused in conf files" {
  assert_equal "$SIL_DUPEBY" PSNR
  assert_equal "${SIL_FINDDUPES:-unset}" unset
  setParamToken DUPEBY=fingerPrint
  assert_equal "$SIL_DUPEBY" FINGERPRINT
  setParamToken DUPEBY=crop
  assert_equal "$SIL_DUPEBY" CROP
  run setParamToken DUPEBY=close
  assert_failure
  assert_output --partial "Invalid metric for DUPEBY: 'close'"
  assert_output --partial "PSNR, FINGERPRINT or CROP"
  printf 'DUPEBY=FINGERPRINT\nFINDDUPES=ALL\n' > my.conf
  run parseParamFile my.conf
  assert_failure
  assert_output --partial "FINDDUPES can't be set in a configuration file"
  refute_output --partial "DUPEBY"
}

@test "SOURCESTO has no default, and an empty value clears it" {
  assert_equal "${SIL_SOURCESTO:-unset}" unset
  setParamToken SourcesTo=106b9886c90
  assert_equal "$SIL_SOURCESTO" 106b9886c90
  setParamToken SOURCESTO=
  assert_equal "$SIL_SOURCESTO" ""
}

@test "CROPSCORE is a percentage, 95 by default" {
  assert_equal "$SIL_CROPSCORE" 95
  setParamToken CROPSCORE=90%
  assert_equal "$SIL_CROPSCORE" 90
  run setParamToken CROPSCORE=high
  assert_failure
}

@test "invalid size halts with examples and source" {
  run setParamToken "SHRINK=huge" "my.conf line 3"
  assert_failure
  assert_output --partial "Invalid file size for SHRINK: 'huge'"
  assert_output --partial "Expected eg: 500kb"
  assert_output --partial "my.conf line 3"
}

# --- command line ----------------------------------------------------

@test "parseCliParams splits params from URIs" {
  parseCliParams TAG=Meme TOR https://example.com/a.jpg local.jpg
  assert_equal "${_silCliParams[*]}" "TAG=Meme TOR"
  assert_equal "${_silArgs[*]}" "https://example.com/a.jpg local.jpg"
}

@test "parseCliParams halts on a parameter after a URI" {
  run parseCliParams https://example.com/a.jpg TAG=Meme
  assert_failure
  assert_output --partial "follows a URI"
}

@test "parseCliParams halts on a misspelled parameter" {
  run parseCliParams TAGG=Meme a.jpg
  assert_failure
  assert_output --partial "Unrecognized parameter 'TAGG'"
}

@test "parseCliParams ignores STOPSIL with a warning" {
  run parseCliParams stopsil TAG=Meme a.jpg
  assert_success
  assert_output --partial "STOPSIL only applies in a manifest - ignored"
  parseCliParams stopsil TAG=Meme a.jpg 2> /dev/null
  assert_equal "${_silCliParams[*]}" "TAG=Meme"
  assert_equal "${_silArgs[*]}" "a.jpg"
}

@test "parseCliParams ignores STOPCOPY and STOPMOVE, and halts on COPY and MOVE" {
  run parseCliParams STOPCOPY stopmove a.jpg
  assert_success
  assert_output --partial "STOPCOPY only applies in a manifest - ignored"
  assert_output --partial "STOPMOVE only applies in a manifest - ignored"
  local token
  for token in 'COPY=a -> b' 'cp=b' SILCOPY 'MOVE=a -> b' mv SilMove; do
    run parseCliParams "$token" a.jpg
    assert_failure
    assert_output --partial "only applies in a manifest"
  done
}

@test "saveParams and restoreParams can use a store of the caller's" {
  # shellcheck disable=SC2034  # Used by name, through saveParams
  local -A mine=()
  SIL_TAG=Outer
  saveParams
  SIL_TAG=Middle
  saveParams mine
  SIL_TAG=Inner
  restoreParams mine
  assert_equal "$SIL_TAG" Middle
  restoreParams
  assert_equal "$SIL_TAG" Outer
}

@test "parseCliParams treats an existing NAME=x file as a URI" {
  touch "weird=name.jpg"
  parseCliParams "weird=name.jpg"
  assert_equal "${_silArgs[*]}" "weird=name.jpg"
}

# --- files and precedence --------------------------------------------
# bats file_tags=REQ-02,UI-03

@test "parseParamFile skips comments and blanks, warns on junk" {
  cat > conf <<'EOF'
# comment

  shrink = "500kb"
not a param
TOR
EOF
  run parseParamFile conf
  assert_failure
  assert_output --partial "conf line 4"
  parseParamFile conf || true
  assert_equal "$SIL_SHRINK" 512000
  assert_equal "$SIL_TOR" 1
}

@test "image and action parameters are ignored with a warning in any conf file" {
  local name var kind
  local -a names=()
  : > conf
  for name in "${!_silParamScope[@]}"; do
    [[ "${_silParamScope[$name]}" == global ]] && continue
    names+=("$name")
    if [[ "${_silParamType[$name]}" == flag ]]; then
      printf '%s\n' "$name" >> conf
    else
      printf '%s=a -> b\n' "$name" >> conf
    fi
  done
  printf 'THRESHOLD=95\n' >> conf
  for kind in global library; do
    run parseParamFile conf "$kind"
    assert_failure
    for name in "${names[@]}"; do
      assert_output --partial "$name can't be set in a configuration file"
    done
    assert_output --partial "conf line 1"
  done
  parseParamFile conf global || true
  for name in "${names[@]}"; do
    var="SIL_$name"
    [[ "${!var:-0}" == 0 ]]
  done
  assert_equal "$SIL_THRESHOLD" 95
}

@test "LIBRARY is allowed in ~/.sil.conf only" {
  printf 'LIBRARY=/some/lib\n' > conf
  parseParamFile conf global
  assert_equal "$SIL_LIBRARY" /some/lib
  unset SIL_LIBRARY
  run parseParamFile conf library
  assert_failure
  assert_output --partial "only read once the library is known"
  parseParamFile conf || true
  assert_equal "${SIL_LIBRARY+set}" ""
}

@test "parseParamFile handles a missing final newline" {
  printf 'THRESHOLD=77' > conf
  parseParamFile conf
  assert_equal "$SIL_THRESHOLD" 77
}

@test "loadParams precedence: cli > library conf > global conf" {
  mkdir lib
  printf 'SHRINKMINSAVE=10\nTHRESHOLD=80%%\nSHRINKTRIGGER=3\nLIBRARY=%s\n' \
    "$TEST_SANDBOX/lib" > "$HOME/.sil.conf"
  printf 'SHRINKMINSAVE=20\nTHRESHOLD=95%%\n' > lib/sil.conf
  loadParams SHRINKMINSAVE=30 a.jpg
  loadLibraryParams
  assert_equal "$SIL_SHRINKMINSAVE" 30
  assert_equal "$SIL_THRESHOLD" 95
  assert_equal "$SIL_SHRINKTRIGGER" 3
  assert_equal "${_silArgs[*]}" "a.jpg"
}

@test "loadParams: command line LIBRARY selects the library conf" {
  mkdir lib
  printf 'SHRINKMINSAVE=20\n' > lib/sil.conf
  loadParams LIBRARY=lib a.jpg
  loadLibraryParams
  assert_equal "$SIL_SHRINKMINSAVE" 20
}

@test "cliHasParam recognizes names and aliases in any case" {
  parseCliParams usetor library=x a.jpg
  cliHasParam TOR
  cliHasParam LIBRARY
  run cliHasParam TAG
  assert_failure
}

# --- template --------------------------------------------------------

@test "templates/sil.conf examples are all valid once uncommented" {
  sed 's/^# \([A-Za-z_]*=\)/\1/' "$PROJECT_ROOT/templates/sil.conf" > sil.conf
  run parseParamFile sil.conf
  assert_success
  refute_output --partial "[!]"
}

@test "templates/sil.conf has an example for every settable parameter" {
  local canon
  for canon in "${!_silParamType[@]}"; do
    [[ -n "${_silParamScope[$canon]:-}" ]] && continue
    grep -q "^# $canon=" "$PROJECT_ROOT/templates/sil.conf" \
      || fail "No example for $canon in templates/sil.conf"
  done
}

@test "loadParams continues past ignored conf lines" {
  printf 'TAG=Bird\nTHRESHOLD=70\n' > "$HOME/.sil.conf"
  loadParams TAG=cli a.jpg
  assert_equal "$SIL_TAG" "cli"
  assert_equal "$SIL_THRESHOLD" 70
}

@test "showParams aligns on '=' and leaves out LIBRARY" {
  SIL_LIBRARY=/some/lib
  SIL_TAG=Humor
  SIL_SHRINK=1024
  SIL_THRESHOLD=90
  run showParams
  refute_output --partial "LIBRARY"
  assert_output --partial " TAG = Humor"
  assert_output --partial " SHRINK = 1024 (1.0 KB)"
  ## Every '=' is in the same column
  run awk '{ print index($0, " = ") }' <<< "$output"
  assert_equal "$(sort -u <<< "$output" | wc -l)" 1
}

@test "CLEANTREE defaults to off, and is a flag" {
  run flagIsSet CLEANTREE
  assert_failure
  setParamToken CLEANTREE=on
  flagIsSet CLEANTREE
}
