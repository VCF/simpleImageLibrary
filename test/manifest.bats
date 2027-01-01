#!/usr/bin/env bats
## Tests for src/manifest.sh

# Each bats test runs in its own subshell, which is intended, and SIL_*
# parameters are read by the sourced code
# shellcheck disable=SC2030,SC2031,SC2034

load test_helper
bats_require_minimum_version 1.5.0

setup() {
  setup_sandbox
  myDir="$PROJECT_ROOT"
  source "$PROJECT_ROOT/src/utils.sh"
  srcLib "manifest"
  srcLib "library"
  resetParams
  SIL_LIBRARY="$TEST_SANDBOX/lib"
  initLibrary "$SIL_LIBRARY" 2> /dev/null
  mkdir -p work
  cp "$PROJECT_ROOT/test/data/images/plasma.png" \
    "$PROJECT_ROOT/test/data/images/animated.gif" work/
}

teardown() {
  teardown_sandbox
}

# bats file_tags=REQ-06
@test "parameters apply to the URIs after them; paths are manifest-relative" {
  cat > work/m.txt <<'EOF'
# comment

  tag = First
plasma.png
TAG=Second
animated.gif
EOF
  cd /
  run parseManifest "$TEST_SANDBOX/work/m.txt"
  assert_success
  cd "$TEST_SANDBOX"
  run find lib/tags/First lib/tags/Second -type l
  assert_line --partial "First/"
  assert_line --partial "Second/"
  assert_equal "${#lines[@]}" 2
}

@test "a manifest that isn't there, or can't be read, is reported" {
  run parseManifest "$TEST_SANDBOX/no such manifest.txt"
  assert_failure
  assert_output --partial "Manifest not found or not readable: $TEST_SANDBOX/no such manifest.txt"
  printf 'plasma.png\n' > "work/locked m.txt"
  chmod 000 "work/locked m.txt"
  run parseManifest "work/locked m.txt"
  chmod 644 "work/locked m.txt"
  assert_failure
  assert_output --partial "Manifest not found or not readable: work/locked m.txt"
  run find lib/images -type f -name '*.png'
  assert_output ""
}

@test "GITWEB in a manifest with no library is ignored, saying where" {
  unset SIL_LIBRARY
  printf '# no LIBRARY\nGITWEB=on\n' > "work/m 1.txt"
  run parseManifest "work/m 1.txt"
  assert_failure
  assert_output --partial "GITWEB needs a library - ignored"
  assert_output --partial "Found in: work/m 1.txt line 2"
}

@test "TAG= clears an earlier TAG; URIs are shown with line numbers" {
  printf 'TAG=First\nplasma.png\nTAG=\nanimated.gif\n' > work/m.txt
  run parseManifest work/m.txt
  assert_success
  assert_output --partial "[2] plasma.png"
  assert_output --partial "[4] animated.gif"
  run find lib/tags/First lib/tags/Untagged -type l
  assert_line --regexp "First/.*\\.png$"
  assert_line --regexp "Untagged/.*\\.gif$"
  assert_equal "${#lines[@]}" 2
}

@test "settings are restored after the manifest" {
  SIL_TAG=Outer
  printf 'TAG=Inner\nTHRESHOLD=99\nplasma.png\n' > work/m.txt
  parseManifest work/m.txt 2> /dev/null
  assert_equal "$SIL_TAG" Outer
  assert_equal "$SIL_THRESHOLD" 90
}

@test "CHECK and REBUILD are ignored in a manifest" {
  printf 'CHECK\nREBUILD\nplasma.png\n' > work/m.txt
  run parseManifest work/m.txt
  assert_success
  assert_output --partial "CHECK can't be set in a manifest"
  assert_output --partial "REBUILD can't be set in a manifest"
  assert_output --partial "[ADDED]"
}

@test "STOPSIL ends the manifest at its line" {
  printf 'TAG=First\nplasma.png\nSTOPSIL\nanimated.gif\n' > work/m.txt
  run parseManifest work/m.txt
  assert_success
  assert_output --partial "STOPSIL: rest of manifest skipped (line 3)"
  refute_output --partial "animated.gif"
  run find lib/images -name '*.gif'
  assert_output ""
  parseManifest work/m.txt 2> /dev/null
  assert_equal "${SIL_STOPSIL+set}" ""
}

@test "SILSTOP is an alias for STOPSIL" {
  printf 'plasma.png\nSILSTOP\nanimated.gif\n' > work/m.txt
  run parseManifest work/m.txt
  assert_success
  assert_output --partial "STOPSIL: rest of manifest skipped (line 2)"
  refute_output --partial "animated.gif"
}

@test "STOPSIL=off does not stop the manifest" {
  printf 'plasma.png\nSTOPSIL=off\nanimated.gif\n' > work/m.txt
  run parseManifest work/m.txt
  assert_success
  refute_output --partial "rest of manifest skipped"
  assert_output --partial "[3] animated.gif"
}

@test "LIBRARY in a manifest is used, created if needed, then restored" {
  printf 'LIBRARY=%s\nplasma.png\n' "$TEST_SANDBOX/other" > work/m.txt
  run parseManifest work/m.txt
  assert_success
  assert_output --partial "Library: $TEST_SANDBOX/other (line 1)"
  run grep -cv '^#' other/images/fingerprints.txt
  assert_output 1
  run grep -cv '^#' lib/images/fingerprints.txt
  assert_output 0
  parseManifest work/m.txt 2> /dev/null
  assert_equal "$SIL_LIBRARY" "$TEST_SANDBOX/lib"
}

@test "a relative LIBRARY is relative to the manifest's folder" {
  printf 'LIBRARY=../rel\nplasma.png\n' > work/m.txt
  cd /
  parseManifest "$TEST_SANDBOX/work/m.txt" 2> /dev/null
  assert_dir_exists "$TEST_SANDBOX/rel/images"
}

@test "the manifest's library settings apply, below the manifest's own" {
  initLibrary "$TEST_SANDBOX/other" 2> /dev/null
  printf 'THRESHOLD=70\nSHRINKTRIGGER=3\n' > other/sil.conf
  printf 'SHRINKTRIGGER=4\nLIBRARY=%s\nplasma.png\n' "$TEST_SANDBOX/other" > work/m.txt
  ## Check settings while the manifest runs, from within processURI
  # shellcheck disable=SC2317  # Called by parseManifest
  processURI() { echo "seen $SIL_THRESHOLD $SIL_SHRINKTRIGGER" >&2; }
  run parseManifest work/m.txt
  assert_output --partial "seen 70 4"
}

@test "manifest settings are echoed with the value they replace, except TAG" {
  printf 'SHRINK=200k\nSHRINKVID=LOW\nTHRESHOLD=90\nTAG=First\n' > work/m.txt
  processURI() { :; }
  SIL_SHRINK=3072
  run parseManifest work/m.txt
  assert_output --partial "SHRINK = 204800 (200.0 KB), was 3072 (3.0 KB) (line 1)"
  assert_output --partial "SHRINKVID = LOW, was OFF (line 2)"
  assert_output --partial "THRESHOLD = 90, unchanged (line 3)"
  refute_output --partial "TAG ="
}

@test "LIBRARY after the first URI is ignored" {
  printf 'plasma.png\nLIBRARY=%s\nanimated.gif\n' "$TEST_SANDBOX/other" > work/m.txt
  run parseManifest work/m.txt
  assert_failure
  assert_output --partial "LIBRARY must come before the first URI"
  assert_dir_not_exists other
}

@test "a repeat of the LIBRARY in use, after the first URI, is passed over quietly" {
  mkdir "my lib" "my work"
  initLibrary "$TEST_SANDBOX/my lib" 2> /dev/null
  cp work/plasma.png "my work/plasma one.png"
  cp work/animated.gif "my work/animated one.gif"
  printf 'LIBRARY=../my lib\nplasma one.png\nLIBRARY="%s/"\nLIBRARY = ../my work/../my lib\nanimated one.gif\n' \
    "$TEST_SANDBOX/my lib" > "my work/pasted list.txt"
  run parseManifest "my work/pasted list.txt"
  assert_success
  refute_output --partial "LIBRARY must come before the first URI"
  assert_output --partial "[ADDED]"
  run find "my lib/images" -type f -name '*.gif'
  assert_equal "${#lines[@]}" 1
}

@test "a manifest with no library at all is skipped" {
  unset SIL_LIBRARY
  printf 'plasma.png\n' > work/m.txt
  run parseManifest work/m.txt
  assert_failure
  assert_output --partial "No library for this manifest"
}

@test "a manifest inside a library uses it, at any depth, then restores" {
  unset SIL_LIBRARY
  mkdir -p lib/lists/old
  cp work/plasma.png lib/lists/old/
  printf 'THRESHOLD=70\n' > lib/sil.conf
  printf 'THRESHOLD=90\nplasma.png\n' > lib/lists/old/m.txt
  run parseManifest lib/lists/old/m.txt
  assert_success
  assert_output --partial "Library: $TEST_SANDBOX/lib (contains this manifest)"
  assert_output --partial "THRESHOLD = 90, was 70"
  run grep -cv '^#' lib/images/fingerprints.txt
  assert_output 1
  parseManifest lib/lists/old/m.txt 2> /dev/null
  assert_equal "${SIL_LIBRARY+set}" ""
}

@test "a manifest's own library beats the current one" {
  initLibrary "$TEST_SANDBOX/other" 2> /dev/null
  cp work/plasma.png other/
  printf 'plasma.png\n' > other/m.txt
  run parseManifest other/m.txt
  assert_success
  run grep -cv '^#' other/images/fingerprints.txt
  assert_output 1
  run grep -cv '^#' lib/images/fingerprints.txt
  assert_output 0
  parseManifest other/m.txt 2> /dev/null
  assert_equal "$SIL_LIBRARY" "$TEST_SANDBOX/lib"
}

@test "LIBRARY in a manifest beats the library containing it" {
  initLibrary "$TEST_SANDBOX/other" 2> /dev/null
  cp work/plasma.png lib/
  printf 'LIBRARY=../other\nplasma.png\n' > lib/m.txt
  unset SIL_LIBRARY
  run parseManifest lib/m.txt
  assert_success
  run grep -cv '^#' other/images/fingerprints.txt
  assert_output 1
  run grep -cv '^#' lib/images/fingerprints.txt
  assert_output 0
}

# bats test_tags=REQ-11
@test "REMAP before any URI acts on the library containing the manifest" {
  unset SIL_LIBRARY
  printf 'REMAP=Dog -> Animal/Canine\n' > lib/m.txt
  run parseManifest lib/m.txt
  assert_success
  assert_file_contains lib/RemappedTags.txt 'Dog'
}

@test "an unknown parameter is reported, not treated as a file" {
  printf 'TAGG=Oops\nplasma.png\n' > work/m.txt
  run parseManifest work/m.txt
  assert_failure
  assert_output --partial "Unrecognized parameter 'TAGG'"
  assert_output --partial "[ADDED]"
}

# bats test_tags=REQ-08
@test "a failed URI fails the manifest, but later URIs still run" {
  printf 'missing.png\nplasma.png\n' > work/m.txt
  run parseManifest work/m.txt
  assert_failure
  assert_output --partial "[NOFILE]"
  assert_output --partial "[ADDED]"
}

# --- logs (REQ-08) ---------------------------------------------------
# bats file_tags=REQ-08

@test "the error log lists failures with reasons, as a manifest" {
  printf 'TAG=Before\nmissing-a.png\nplasma.png\nTAG=After\nmissing-b.png\n' > work/m.txt
  parseManifest work/m.txt 2> /dev/null || true
  run grep -v '^#' work/m.txt.err
  assert_line --index 0 "LIBRARY=$(realpath lib)"
  assert_line --index 1 "AUDIOAUTOTAG=Audio/@Artist/@Album,Audio/Year/@OriginalYear|@PublishedYear|Unknown Year,Source/@Source"
  assert_line --index 2 "AUDIOAUTOTITLE=@Title|@BaseName"
  assert_line --index 3 "CLEANUNDERSCORE=off"
  assert_line --index 4 "CROPSCORE=90%"
  assert_line --index 5 "DUPEBY=PSNR"
  assert_line --index 6 "DUPEPSNR=18"
  assert_line --index 7 "DUPETAG=Check - Potential Duplicates"
  assert_line --index 8 "FLATTEN=off"
  assert_line "TAG=Before"
  assert_line "TAG=After"
  assert_line "missing-a.png"
  assert_line "missing-b.png"
  refute_line "plasma.png"
  run grep -c '^THRESHOLD=' work/m.txt.err
  assert_output 1
  run grep -B1 '^missing-a.png$' work/m.txt.err
  assert_line --index 0 "# NOFILE: Local file does not exist"
}

@test "the error log groups failures by reason, with the first TAG on its own" {
  printf 'TAG=First\nmissing-a.png\nbad|.invalid\nmissing-b.png\n' > work/m.txt
  printf 'http://127.0.0.1:1/a.jpg\nTAG=Second\nmissing-c.png\n' >> work/m.txt
  parseManifest work/m.txt 2> /dev/null || true
  run sed -n '/^[A-Z]/,$p' work/m.txt.err
  assert_line --index 0 "LIBRARY=$(realpath lib)"
  assert_line --index 1 "AUDIOAUTOTAG=Audio/@Artist/@Album,Audio/Year/@OriginalYear|@PublishedYear|Unknown Year,Source/@Source"
  assert_line --index 2 "AUDIOAUTOTITLE=@Title|@BaseName"
  assert_line --index 3 "CLEANUNDERSCORE=off"
  assert_line --index 4 "CROPSCORE=90%"
  assert_line --index 5 "DUPEBY=PSNR"
  assert_line --index 6 "DUPEPSNR=18"
  assert_line --index 7 "DUPETAG=Check - Potential Duplicates"
  assert_line --index 8 "FLATTEN=off"
  run grep -A2 '^TOR=' work/m.txt.err
  assert_output "TOR=off

TAG=First"
  run grep -c '^# NOFILE' work/m.txt.err
  assert_output 1
  run sed -n '/^# NOFILE/,/^$/p' work/m.txt.err
  assert_output "# NOFILE: Local file does not exist
missing-a.png
bad|.invalid
missing-b.png
TAG=Second
missing-c.png"
  run sed -n '/^# UNREACHABLE/,/^$/p' work/m.txt.err
  assert_output "# UNREACHABLE: Could not connect to the website
TAG=First
http://127.0.0.1:1/a.jpg"
}

@test "failures from before the first TAG stay before it in the error log" {
  printf 'missing-a.png\nhttp://127.0.0.1:1/a.jpg\nTAG=Late\nmissing-b.png\n' > work/m.txt
  parseManifest work/m.txt 2> /dev/null || true
  run grep -v '^#' work/m.txt.err
  refute_line --index 0 --partial "TAG="
  run grep -c '^# NOFILE' work/m.txt.err
  assert_output 2
  run sed -n '/^http/,$p' work/m.txt.err
  assert_output "http://127.0.0.1:1/a.jpg

# NOFILE: Local file does not exist
TAG=Late
missing-b.png"
}

@test "an error log from a manifest that set LIBRARY retries into it" {
  printf 'LIBRARY=../lib\nlate.png\n' > work/m.txt
  parseManifest work/m.txt 2> /dev/null || true
  cp work/plasma.png work/late.png
  mv work/m.txt.err work/retry.txt
  unset SIL_LIBRARY
  run parseManifest work/retry.txt
  assert_success
  assert_output --partial "[ADDED]"
}

@test "a regrouped error log retries each URI with its own TAG" {
  printf 'TAG=One\nlate-a.png\nhttp://127.0.0.1:1/a.jpg\nTAG=Two\nlate-b.png\n' > work/m.txt
  parseManifest work/m.txt 2> /dev/null || true
  cp work/plasma.png work/late-a.png
  convert -size 64x64 -seed 3 plasma:fractal work/late-b.png
  grep -v 127.0.0.1 work/m.txt.err > work/retry.txt
  parseManifest work/retry.txt 2> /dev/null
  run find lib/tags/One lib/tags/Two -type l
  assert_equal "${#lines[@]}" 2
  assert_line --partial "tags/One/"
  assert_line --partial "tags/Two/"
}

@test "error log comments wrap at 80 characters, during and after a run" {
  ## During: comments hold the detail of the failure, which can be any length
  logStart work/m.txt
  _silLastOutcome=NOFILE
  _silLastHash=""
  _silLastDetail="$(printf 'x%.0s' {1..100}) end of a long detail"$'\n'"Second line"
  logOutcome missing.png
  ## Wrapped at spaces where it can be, so nothing is lost; later lines
  ## are indented, and wrapped parts more so
  run grep -A4 '^# NOFILE' work/m.txt.err
  assert_output "# NOFILE:
#     $(printf 'x%.0s' {1..74})
#     $(printf 'x%.0s' {1..26}) end of a long detail
#   Second line
missing.png"
  ## After: comments hold each reason's meaning
  local tag comment
  for tag in "${!_silOutcomeMeaning[@]}"; do
    isSuccessTag "$tag" && continue
    comment="# $tag: ${_silOutcomeMeaning[$tag]}"
    (( ${#comment} <= 80 ))
  done
}

@test "the error log is written as failures happen, in case the run is interrupted" {
  ## The run never finishing, so the log is not regrouped
  # shellcheck disable=SC2317 # stand-in, called by parseManifest
  logFinish() { :; }
  printf 'TAG=Partial\nmissing.png\n' > work/m.txt
  parseManifest work/m.txt 2> /dev/null || true
  run cat work/m.txt.err
  assert_line "TAG=Partial"
  assert_line "# NOFILE: File not found"
  assert_line "missing.png"
}

@test "the error log clears TAG, so a retry leaves later URIs untagged" {
  printf 'TAG=First\nlate-a.png\nTAG=\nlate-b.png\n' > work/m.txt
  parseManifest work/m.txt 2> /dev/null || true
  run sed -n '/^# NOFILE/,$p' work/m.txt.err
  assert_output "# NOFILE: Local file does not exist
late-a.png
TAG=
late-b.png"
  cp work/plasma.png work/late-a.png
  convert -size 64x64 -seed 3 plasma:fractal work/late-b.png
  mv work/m.txt.err work/retry.txt
  parseManifest work/retry.txt 2> /dev/null
  run find lib/tags/First -type l
  assert_equal "${#lines[@]}" 1
  run find lib/tags/Untagged -type l
  assert_equal "${#lines[@]}" 1
}

@test "the error log clears UNTAG, so a retry adds later URIs" {
  printf 'UNTAG=Foo\nmissing.png\nUNTAG=\nlate.png\n' > work/m.txt
  parseManifest work/m.txt 2> /dev/null || true
  assert_file_contains work/m.txt.err '^UNTAG=$'
  cp work/plasma.png work/late.png
  mv work/m.txt.err work/retry.txt
  run parseManifest work/retry.txt
  assert_output --partial "[NOTSTORED]"
  assert_output --partial "[ADDED]"
}

@test "a clear is written only where a failure needs it, across reason groups" {
  printf 'TAG=First\nmissing-a.png\nTAG=\nhttp://127.0.0.1:1/a.jpg\nmissing-b.png\n' > work/m.txt
  parseManifest work/m.txt 2> /dev/null || true
  run sed -n '/^# NOFILE/,$p' work/m.txt.err
  assert_output "# NOFILE: Local file does not exist
missing-a.png
TAG=
missing-b.png

# UNREACHABLE: Could not connect to the website
http://127.0.0.1:1/a.jpg"
}

@test "a renamed error log retries the failures, with the same settings" {
  printf 'SHRINK=20kb\nTAG=Retry\nlate.png\n' > work/m.txt
  parseManifest work/m.txt 2> /dev/null || true
  cp work/plasma.png work/late.png
  mv work/m.txt.err work/retry.txt
  SIL_TAG=Ignored
  run parseManifest work/retry.txt
  assert_success
  assert_output --partial "[SHRINK]"
  run find lib/tags/Retry -type l
  assert_output --regexp '\.jpg$'
}

@test "the report lists outcomes, with legends only for tags that occur" {
  printf 'plasma.png\nplasma.png\nmissing.png\n' > work/m.txt
  parseManifest work/m.txt 2> /dev/null || true
  run cat work/m.txt.md
  assert_line --index 0 "# Load report for m.txt"
  assert_line --partial "- **ADDED** - "
  assert_line --partial "- **DUPE** - "
  refute_line --partial "**SHRINK**"
  assert_line --regexp '^\| ADDED \| [0-9a-f]{12} \| plasma.png \|$'
  assert_line "# Failed image download"
  assert_line --partial "- **NOFILE** - "
  refute_line --partial "**NOTFOUND**"
  assert_line "| NOFILE | missing.png |"
}

@test "with no failures, the report has no failure section" {
  printf 'plasma.png\n' > work/m.txt
  parseManifest work/m.txt 2> /dev/null
  run grep -c "Failed image download" work/m.txt.md
  assert_output 0
  run grep -v '^#' work/m.txt.err
  assert_output ""
  run tail -n 1 work/m.txt.err
  assert_output "# No failures"
}

@test "logs are overwritten on each run" {
  printf 'missing.png\n' > work/m.txt
  parseManifest work/m.txt 2> /dev/null || true
  printf 'plasma.png\n' > work/m.txt
  parseManifest work/m.txt 2> /dev/null
  run grep -c 'missing.png' work/m.txt.err work/m.txt.md
  assert_output "work/m.txt.err:0
work/m.txt.md:0"
}

@test "| in a URI is escaped in the report" {
  printf 'a|b.png\n' > work/m.txt
  parseManifest work/m.txt 2> /dev/null || true
  assert_file_contains work/m.txt.md 'a\\|b.png'
}

# bats test_tags=REQ-07,UI-04
@test "a shrink that fails its check is SHRINKFAIL, logged for retry" {
  convert -size 320x240 -seed 9 plasma:fractal other.png
  ## Stand-in convert whose JPEG encoding produces a different picture
  convert() {
    if [[ "$*" == *jpeg:extent* ]]; then
      command convert "$TEST_SANDBOX/other.png" -quality 50 "${@: -1}"
    else
      command convert "$@"
    fi
  }
  printf 'SHRINK=50kb\nplasma.png\n' > work/m.txt
  run parseManifest work/m.txt
  assert_failure
  assert_output --partial "[SHRINKFAIL]"
  run grep -cv '^#' lib/images/fingerprints.txt
  assert_output 0
  ## Advice on what to change, then the reason, then each image set apart
  ## with what was measured and the settings involved (UI-04)
  run --keep-empty-lines sed -n '/^# To reload/,/^plasma.png$/p' work/m.txt.err
  assert_line --index 0 "# To reload failed images, try one or more of:"
  assert_line --index 1 "#   * Increase SHRINK (target file size)"
  assert_line --index 2 --partial "#   * Decrease SHRINKMINPSNR ("
  assert_line --index 3 --partial "#   * Decrease SHRINKMINQUAL ("
  assert_line --index 4 ""
  assert_line --index 5 "# SHRINKFAIL: Shrunk copy too far from the original (PSNR check)"
  assert_line --index 6 ""
  assert_line --index 7 --regexp "^# PSNR [0-9.]+ dB <- below SHRINKMINPSNR$"
  assert_line --index 8 --regexp "^#   [0-9.]+ KB -> [0-9.]+ KB, JPEG quality [0-9]+$"
  assert_line --index 9 "#   SHRINKMINPSNR=30   SHRINK=50KB   SHRINKMINQUAL=$SIL_SHRINKMINQUAL"
  assert_line --index 10 "plasma.png"
  assert_file_contains work/m.txt.err '^SHRINK=51200b$'
  run grep -c '' <(grep '^#' work/m.txt.err | awk 'length > 80')
  assert_output 0
  assert_file_contains work/m.txt.md 'SHRINKFAIL'
}

# bats test_tags=UI-04
@test "the error log keeps each NOMATCH's measured PSNR, not other details" {
  logStart work/m.txt
  _silLastHash=""
  _silLastOutcome=NOMATCH
  _silLastDetail="No longer matches 0123456789ab (PSNR 12.5 dB < REFETCHPSNR 18); left unchanged"
  _silLastHints=REFETCHPSNR
  logOutcome a.png
  _silLastOutcome=NOFILE
  _silLastDetail="File not found"
  _silLastHints=""
  logOutcome b.png
  logFinish 2> /dev/null
  run sed -n '/^# To reload/,/^a.png$/p' work/m.txt.err
  assert_output "# To reload failed images, try one or more of:
#   * Decrease REFETCHPSNR (how closely a fetched file must match)

# NOMATCH: REFETCH of a hash: the file no longer matches the stored image

# No longer matches 0123456789ab (PSNR 12.5 dB < REFETCHPSNR 18); left unchanged
a.png"
  run grep -B1 '^b.png$' work/m.txt.err
  assert_line --index 0 "# NOFILE: Local file does not exist"
}

# bats test_tags=REQ-11
@test "LINK runs at its line in a manifest, and isn't logged for retry" {
  cat > work/m.txt <<'EOF2'
LINK=Politics -> Meme/Politics
TAG=Politics
plasma.png
REMOVE
missing.png
EOF2
  run parseManifest work/m.txt
  assert_failure
  assert_link_exists lib/tags/Politics
  run find lib/tags/Meme/Politics -type l
  assert_output --regexp '\.png$'
  run cat work/m.txt.err
  refute_output --partial "LINK"
  assert_output --partial "REMOVE=on"
  assert_output --partial "# NOTSTORED"
}

# bats test_tags=REQ-11
@test "SEEALSO runs at its line in a manifest, any number of times, and isn't logged for retry" {
  cat > work/m.txt <<'EOF2'
SEEALSO=GIF/Meme/Happy days -> GIF/Meme/Sad times
SEEALSO=GIF/Meme/Sad times -> GIF/Meme/Happy days
TAG=GIF/Meme/Happy days
plasma.png
missing.png
EOF2
  run parseManifest work/m.txt
  assert_failure
  assert_link_exists "lib/tags/GIF/Meme/Happy days/See also - Sad times"
  assert_link_exists "lib/tags/GIF/Meme/Sad times/See also - Happy days"
  run cat work/m.txt.err
  refute_output --partial "SEEALSO"
  assert_output --partial "# NOFILE"
}

# bats test_tags=REQ-11
@test "REMAP runs at its line in a manifest, and isn't logged for retry" {
  cp "$PROJECT_ROOT/test/data/images/transparent.png" work/
  cat > work/m.txt <<'EOF2'
TAG=Dog
plasma.png
REMAP=Dog -> Animal/Canine
TAG=Dog
transparent.png
REMOVE
missing.png
EOF2
  run parseManifest work/m.txt
  assert_failure
  assert_output --partial "Moved 1 file from Dog to Animal/Canine"
  assert_not_exists lib/tags/Dog
  run find lib/tags/Animal/Canine -type l
  assert_equal "${#lines[@]}" 2
  assert_file_contains lib/RemappedTags.txt '^Dog -> Animal/Canine$'
  run cat work/m.txt.err
  refute_output --partial "REMAP"
}

# bats test_tags=REQ-11
@test "TAGRENAME and RENAMETAG run at their line in a manifest, and aren't logged for retry" {
  cat > work/m.txt <<'EOF2'
TAG=Big Mose
plasma.png
TAGRENAME=Big Mose -> Animal/Big Moose
LINK=Big Meme -> Meme/Big Science
RENAMETAG=Big Meme -> Fun Stuff/Big Memes
LINK=Fun Stuff/Big Memes -> !Meme/Big Science
missing.png
EOF2
  run parseManifest work/m.txt
  assert_failure
  assert_output --partial "Renamed: Big Mose -> Animal/Big Moose"
  assert_output --partial "Renamed alias: Big Meme -> Fun Stuff/Big Memes"
  assert_output --partial "Removed alias: Fun Stuff/Big Memes"
  assert_not_exists "lib/tags/Big Mose"
  assert_not_exists "lib/tags/Fun Stuff"
  run find "lib/tags/Animal/Big Moose" -type l
  assert_equal "${#lines[@]}" 1
  assert_not_exists lib/RemappedTags.txt
  run cat work/m.txt.err
  refute_output --partial "TAGRENAME"
  refute_output --partial "RENAMETAG"
  assert_output --partial "# NOFILE"
}

# --- what a manifest may hold (REQ-06) ---------------------------------
# bats file_tags=REQ-06

@test "a manifest can't name another manifest: it is a file like any other" {
  printf 'TAG=Inner\nplasma.png\n' > work/inner.txt
  printf 'inner.txt\nanimated.gif\n' > work/m.txt
  run parseManifest work/m.txt
  assert_failure
  assert_output --partial "[NOTIMAGE] Not an image or audio (text/plain)"
  assert_output --partial "[ADDED]"
  run find lib/images -name '*.png'
  assert_output ""
  assert_not_exists lib/tags/Inner
  assert_not_exists work/inner.txt.err
}

@test "a manifest with Windows line endings works" {
  printf 'TAG=Crlf\r\nplasma.png\r\n' > work/m.txt
  run parseManifest work/m.txt
  assert_success
  assert_output --partial "[ADDED]"
  run find lib/tags/Crlf -type l
  assert_output --regexp '\.png$'
}

@test "an empty manifest succeeds, with logs saying nothing happened" {
  : > work/m.txt
  run parseManifest work/m.txt
  assert_success
  assert_file_contains work/m.txt.md "No images were added"
  assert_file_contains work/m.txt.err "No failures"
}

@test "a manifest can hold hash URIs, and files named like parameters" {
  local hash
  hash="$(fileHash work/plasma.png)"
  cp work/animated.gif "work/NOTAPARAM=x"
  processURI work/plasma.png 2> /dev/null
  printf 'TAG=ByHash\n%s\nTAG=\nNOTAPARAM=x\n' "$hash" > work/m.txt
  run parseManifest work/m.txt
  assert_success
  assert_output --partial "[FOUND]"
  assert_output --partial "[ADDED]"
  assert_link_exists "lib/tags/ByHash/$hash.png"
}

@test "a URL holding # is not cut short" {
  printf 'http://127.0.0.1:1/a.jpg#part\n' > work/m.txt
  run parseManifest work/m.txt
  assert_output --partial "[1] http://127.0.0.1:1/a.jpg#part"
  assert_file_contains work/m.txt.err '^http://127.0.0.1:1/a.jpg#part$'
}

# bats test_tags=REQ-11
@test "REMOVE=off and UNTAG= in a manifest end those operations" {
  processURI work/plasma.png 2> /dev/null
  printf 'REMOVE\nplasma.png\nREMOVE=off\nplasma.png\nUNTAG=Foo\nplasma.png\nUNTAG=\nanimated.gif\n' > work/m.txt
  run parseManifest work/m.txt
  assert_success
  assert_output --partial "[REMOVED]"
  assert_output --partial "[ADDED]"
  assert_output --partial "[FOUND]"
  run grep -c '^| ADDED ' work/m.txt.md
  assert_output 2
}

# bats test_tags=REQ-11,REQ-08
@test "SOURCESTO in a manifest applies until cleared, and a failure keeps it for a retry" {
  local plasma anim clear
  cp "$PROJECT_ROOT/test/data/images/transparent.png" work/
  processURI work/plasma.png 2> /dev/null
  processURI work/animated.gif 2> /dev/null
  processURI work/transparent.png 2> /dev/null
  plasma="$(fileHash work/plasma.png)"
  anim="$(fileHash work/animated.gif)"
  clear="$(fileHash work/transparent.png)"
  printf '%s\n' REMOVE "SOURCESTO=$plasma" "$anim" "$plasma" SOURCESTO= "$clear" missing.png \
    REMOVE=off > work/m.txt
  run parseManifest work/m.txt
  assert_failure
  assert_output --partial "[REMOVED] ${anim:0:12} - 1 source given to ${plasma:0:12}"
  assert_output --partial "[NOTREMOVED] ${plasma:0:12}"
  assert_output --partial "[REMOVED] ${clear:0:12}"
  refute_output --partial "[REMOVED] ${clear:0:12} -"
  run sourcesOf "$plasma"
  assert_output "file:animated.gif
file:plasma.png"
  ## The retry has SOURCESTO for the one failure, and not for the next
  run grep -v '^#' work/m.txt.err
  assert_output --regexp "SOURCESTO=$plasma"$'\n+'"$plasma"$'\n+'"SOURCESTO="$'\n'"missing.png"
}

@test "an empty SHRINK restores the setting from before the manifest" {
  SIL_SHRINK=$(( 100 * 1024 ))
  printf 'SHRINK=2mb\nSHRINK=\nTHRESHOLD=\n' > work/m.txt
  run parseManifest work/m.txt
  assert_success
  assert_output --partial "SHRINK = 2097152 (2.0 MB), was 102400 (100.0 KB) (line 1)"
  assert_output --partial "SHRINK = 102400 (100.0 KB), restored; was 2097152 (2.0 MB) (line 2)"
  assert_output --partial "THRESHOLD = 90, restored; was 90 (line 3)"
}

@test "after LIBRARY, an empty SHRINK restores that library's own" {
  printf 'SHRINK=300kb\n' > lib/sil.conf
  printf 'SHRINK=2mb\nLIBRARY=%s\nSHRINK=\n' "$TEST_SANDBOX/lib" > work/m.txt
  unset SIL_LIBRARY
  run parseManifest work/m.txt
  assert_success
  assert_output --partial "SHRINK = 307200 (300.0 KB), restored; was 2097152 (2.0 MB) (line 3)"
}

# bats test_tags=WEB-27,REQ-05
@test "WebSIL blocks end REFETCH and REMOVE for the lines after them" {
  processURI work/plasma.png 2> /dev/null
  processURI work/animated.gif 2> /dev/null
  plasma="$(fileHash work/plasma.png)"
  anim="$(fileHash work/animated.gif)"
  printf 'SHRINK=500kb\nREFETCH\n%s\nREFETCH=off\nSHRINK=\n%s\nREMOVE\n%s\nREMOVE=off\n%s\n' \
    "$plasma" "$plasma" "$anim" "$plasma" > work/m.txt
  run parseManifest work/m.txt
  assert_success
  ## The page knows only the hash; SIL finds the recorded path (REQ-05)
  assert_output --partial "Refetching $TEST_SANDBOX/work/plasma.png"
  assert_output --partial "[REFETCHED] ${plasma:0:12} - same file as before"
  assert_output --partial "SHRINK = 0, restored"
  assert_output --partial "[REMOVED] ${anim:0:12}"
  run grep -c '^| FOUND ' work/m.txt.md
  assert_output 2
}

# bats test_tags=REQ-11
@test "LINK and REMAP before any library are reported and ignored" {
  unset SIL_LIBRARY
  printf 'LINK=A -> B\nREMAP=C -> D\n' > work/m.txt
  run parseManifest work/m.txt
  assert_failure
  assert_output --partial "LINK needs a library"
  assert_output --partial "REMAP needs a library"
}

@test "manifests and their images may be in folders with spaces" {
  mkdir "my work"
  cp work/plasma.png "my work/my pic.png"
  printf 'TAG=Spaced\nmy pic.png\n' > "my work/my list.txt"
  run parseManifest "my work/my list.txt"
  assert_success
  assert_output --partial "[ADDED]"
  assert_file_exists "my work/my list.txt.md"
}

# --- logs: other cases (REQ-08) ----------------------------------------
# bats file_tags=REQ-08

@test "every outcome is documented, within the length limit" {
  local tags
  tags="$(awk -F'|' '/^## Outcomes/,/^## Reporting/ {
      gsub(/ /, "", $2); if ($2 ~ /^[A-Z]+$/ && $2 !~ /^(Status|Reason)$/) print $2
    }' "$PROJECT_ROOT/docs/requirements.md" | sort)"
  assert_equal "$tags" "$(printf '%s\n' "${!_silOutcomeMeaning[@]}" | sort)"
  local tag
  for tag in $tags; do
    (( ${#tag} <= 12 ))
  done
}

# bats test_tags=REQ-05
@test "an upgrade is listed in the report with its new hash" {
  convert work/plasma.png -resize 200% work/big.png
  printf 'plasma.png\nKEEPLARGER\nbig.png\n' > work/m.txt
  run parseManifest work/m.txt
  assert_success
  assert_file_contains work/m.txt.md "^| UPGRADED | $(fileHash work/big.png | cut -c1-12) | big.png |$"
  assert_file_contains work/m.txt.md '^- \*\*UPGRADED\*\* - '
}

@test "if the manifest's folder can't be written, SIL warns and runs without logs" {
  (( EUID != 0 )) || skip "root can write to any folder"
  printf 'plasma.png\n' > work/m.txt
  chmod a-w work
  run parseManifest work/m.txt
  chmod u+w work
  assert_success
  assert_output --partial "Can't write logs beside the manifest"
  refute_output --partial "Permission denied"
  assert_output --partial "[ADDED]"
  assert_not_exists work/m.txt.err
  assert_not_exists work/m.txt.md
}

# --- halting part way (REQ-08) -----------------------------------------
# bats file_tags=REQ-08

# bats test_tags=REQ-11
@test "declining a LINK halts, with the results so far in the logs" {
  # shellcheck disable=SC2317 # stand-in answer, called by linkTag
  askYesNo() { return 1; }
  printf 'TAG=Old\nplasma.png\nmissing.png\nLINK=Old -> New/Old\nanimated.gif\n' > work/m.txt
  run parseManifest work/m.txt
  assert_failure 1
  assert_output --partial "No changes made: LINK Old -> New/Old"
  assert_output --partial "Report: work/m.txt.md"
  assert_output --partial "Failures, ready to retry: "$'\033[1;'"${FgRed}mwork/m.txt.err"
  refute_output --partial "animated.gif"
  [[ ! -L lib/tags/Old ]]

  run cat work/m.txt.md
  assert_line --regexp '^\| ADDED \| [0-9a-f]{12} \| plasma.png \|$'
  assert_line "| NOFILE | missing.png |"
  assert_line "**Stopped early; the rest of the manifest did not run:** No changes made: LINK Old -> New/Old"

  run cat work/m.txt.err
  assert_line "# NOFILE: Local file does not exist"
  assert_line "missing.png"
  assert_line "# Stopped early; the rest of the manifest did not run"
  assert_line "# Stopped: No changes made: LINK Old -> New/Old"
}

@test "a halt with no failures still says the manifest did not finish" {
  # shellcheck disable=SC2317 # stand-in answer, called by linkTag
  askYesNo() { return 1; }
  printf 'TAG=Old\nplasma.png\nLINK=Old -> New/Old\nanimated.gif\n' > work/m.txt
  run parseManifest work/m.txt
  assert_failure 1
  run cat work/m.txt.err
  assert_line "# No failures"
  assert_line "# Stopped early; the rest of the manifest did not run"
}

@test "a bad value halts a manifest, with the results so far in the logs" {
  printf 'plasma.png\nSHRINK=lots\nanimated.gif\n' > work/m.txt
  run parseManifest work/m.txt
  assert_failure 1
  assert_output --partial "Invalid file size for SHRINK"
  assert_file_contains work/m.txt.md '^| ADDED | '
  assert_file_contains work/m.txt.md "Stopped early"
}

@test "a finished manifest leaves no halt hook behind" {
  printf 'plasma.png\n' > work/m.txt
  parseManifest work/m.txt 2> /dev/null
  assert_equal "$_silHaltHook" ""
  run grep -c "Stopped early" work/m.txt.md work/m.txt.err
  assert_output "work/m.txt.md:0
work/m.txt.err:0"
}

# --- NAME (REQ-16) ----------------------------------------------------
# bats file_tags=REQ-16
# Spaces everywhere: the manifest's folder, image file names, tags, names

## A manifest folder with spaces, holding images with spaces in their names
spacedWork() {
  mkdir -p "my work"
  cp work/plasma.png "my work/Dog photo.png"
  cp work/animated.gif "my work/Spinning  thing.gif"
  PLASMA="$(fileHash work/plasma.png)"
  ANIM="$(fileHash work/animated.gif)"
}

@test "NAME= and quoted lines name the next image, by path, hash or prefix" {
  spacedWork
  cat > "my work/list one.txt" <<'LIST'
TAG=Animal/Big Dog
NAME=Dog in wildflower field
Dog photo.png
"Spinning thing"
Spinning  thing.gif
LIST
  run parseManifest "my work/list one.txt"
  assert_success
  assert_output --partial "Named: 'Dog in wildflower field' (via line 2)"
  assert_output --partial "Named: 'Spinning thing' (via line 4)"
  refute_output --partial "for the next image"
  assert_link_exists "lib/tags/Animal/Big Dog/Dog in wildflower field.png"
  assert_link_exists "lib/tags/Animal/Big Dog/Spinning thing.gif"
  printf "'Christmas in Norway'\n%s\nRENAME = \"Duck in a Tuxedo\"\n%s\n" \
    "${PLASMA:0:9}" "${ANIM^^}" > "my work/list two.txt"
  run parseManifest "my work/list two.txt"
  assert_success
  assert_link_exists "lib/tags/Animal/Big Dog/Christmas in Norway.png"
  assert_link_exists "lib/tags/Animal/Big Dog/Duck in a Tuxedo.gif"
  refute_output --partial "ASKED"
}

@test "a manifest NAME is for one image, and NAME= removes a name" {
  spacedWork
  printf '"Rex"\nDog photo.png\nSpinning  thing.gif\n' > "my work/m.txt"
  parseManifest "my work/m.txt" 2> /dev/null
  run nameOf "$ANIM"
  assert_failure
  printf 'NAME=\n%s\n' "$PLASMA" > "my work/m.txt"
  run parseManifest "my work/m.txt"
  assert_success
  assert_output --partial "Name to be removed: 'Rex'"
  run nameOf "$PLASMA"
  assert_failure
}

## Store the two images and give each a tag and a name with spaces, then
## count writes of the names file and renamings of links, in counts.txt
namedPair() {
  spacedWork
  printf 'TAG=Big Pets\n"Old  dog"\nDog photo.png\n"Spin"\nSpinning  thing.gif\n' \
    > "my work/first.txt"
  parseManifest "my work/first.txt" 2> /dev/null
  : > counts.txt
  eval "realWrite() $(declare -f namesWrite | tail -n +2)"
  eval "realRelink() $(declare -f nameRelinkImages | tail -n +2)"
  # shellcheck disable=SC2317 # called by the code under test
  namesWrite() { echo write >> counts.txt; realWrite; }
  # shellcheck disable=SC2317
  nameRelinkImages() { echo relink >> counts.txt; realRelink "$@"; }
}

@test "names given by hash on consecutive lines are recorded together" {
  namedPair
  cat > "my work/m.txt" <<LIST
# Names
NAME=Big Duck
$PLASMA

"big duck"
# A comment or blank line doesn't part them
${ANIM:0:8}
LIST
  run parseManifest "my work/m.txt"
  assert_success
  assert_output --partial "To be named: 'Big Duck' (was 'Old dog') (via line 2)"
  assert_output --partial "Recorded 2 name changes"
  assert_equal "$(< counts.txt)" $'write\nrelink'
  assert_link_exists "lib/tags/Big Pets/big duck~1.gif"
  assert_link_exists "lib/tags/Big Pets/Big Duck~2.png"
  run misnamedTagLinks
  assert_output ""
}

@test "an image named twice on consecutive lines takes the last name" {
  namedPair
  printf '"One"\n%s\n"Two"\n%s\n"Two"\n%s\nNAME=\n%s\n' \
    "$PLASMA" "$PLASMA" "$PLASMA" "$ANIM" > "my work/m.txt"
  run parseManifest "my work/m.txt"
  assert_success
  assert_output --partial "To be named: 'Two' (was 'One')"
  assert_output --partial "Name: 'Two' (existing exact name)"
  assert_output --partial "Name to be removed: 'Spin'"
  assert_output --partial "Recorded 2 name changes"
  assert_link_exists "lib/tags/Big Pets/Two.png"
  assert_link_exists "lib/tags/Big Pets/$ANIM.gif"
  ## Back to the name it has on disk
  printf '"One"\n%s\n"Two"\n%s\n' "$PLASMA" "$PLASMA" > "my work/m.txt"
  parseManifest "my work/m.txt" 2> /dev/null
  assert_equal "$(nameOf "$PLASMA")" "Two"
}

@test "names waiting are recorded before a line that does something else" {
  local line
  namedPair
  # shellcheck disable=SC2317
  namesBatchApply() {
    (( ! ${#_silNamesBatch[@]} )) || echo "recorded before line $lineNum" >> order.txt
    _silNamesBatch=()
  }
  for line in "TAG=Other" "$ANIM" "Dog photo.png" "MAKEGIF=$ANIM" "STOPSIL" \
    "COPY=$TEST_SANDBOX/no lib" "PREVIEW"; do
    : > order.txt
    printf '"New dog"\n%s\n%s\n' "$PLASMA" "$line" > "my work/m.txt"
    parseManifest "my work/m.txt" 2> /dev/null || :
    assert_equal "$line: $(< order.txt)" "$line: recorded before line 3"
  done
}

@test "with REFETCH, a name given by hash isn't left waiting" {
  namedPair
  printf 'REFETCH=on\n"New dog"\n%s\n"New spin"\n%s\n' "$PLASMA" "$ANIM" > "my work/m.txt"
  run parseManifest "my work/m.txt"
  refute_output --partial "To be named"
  assert_output --partial "Named: 'New dog' (was 'Old dog')"
}

@test "a line that fails among the names doesn't part them, and is logged with its own" {
  namedPair
  printf '"New dog"\n%s\n"Nobody"\n0123456789\n"New spin"\n%s\n' "$PLASMA" "$ANIM" \
    > "my work/m.txt"
  run parseManifest "my work/m.txt"
  assert_failure
  assert_output --partial "Recorded 2 name changes"
  assert_equal "$(< counts.txt)" $'write\nrelink'
  run grep -A1 '^NAME=' "my work/m.txt.err"
  assert_output $'NAME=Nobody\n0123456789'
}

@test "names waiting that can't be recorded are a failure" {
  namedPair
  # shellcheck disable=SC2317
  namesWrite() { return 1; }
  printf '"New dog"\n%s\n' "$PLASMA" > "my work/m.txt"
  run parseManifest "my work/m.txt"
  assert_failure
  assert_output --partial "Could not record 1 name change in $SIL_LIBRARY/images/names.txt"
  refute_output --partial "Recorded"
  run nameOf "$PLASMA"
  assert_output "Old dog"
}

@test "Ctrl-C while a manifest gives names records those it had reached" {
  local i status=0
  namedPair
  printf '"New dog"\n%s\n' "$PLASMA" > "my work/m.txt"
  for (( i = 0; i < 300; i++ )); do
    printf '"Spin %s"\n%s\n' "$i" "$ANIM"
  done >> "my work/m.txt"
  ## Job control gives sil its own process group, to be interrupted as a
  ## terminal would
  # shellcheck disable=SC2016 # Expanded by the inner bash
  timeout 60 bash -c '
    set -m
    "$1" "LIBRARY=$2" "$3" > screen.txt 2>&1 &
    until grep -qF "(via line 5)" screen.txt; do sleep 0.05; done
    kill -INT -- "-$!"
    wait "$!"' - "$PROJECT_ROOT/sil" "$SIL_LIBRARY" "my work/m.txt" || status=$?
  assert_equal "$status" 130
  run cat screen.txt
  assert_output --partial "Recorded 2 name changes"
  refute_output --partial "Done:"
  assert_link_exists "lib/tags/Big Pets/New dog.png"
  run misnamedTagLinks
  assert_output ""
}

@test "NAME isn't echoed or restored as a setting" {
  spacedWork
  printf 'NAME=Rex\nDog photo.png\n' > "my work/m.txt"
  run parseManifest "my work/m.txt"
  refute_output --partial "NAME = "
  refute_output --partial "NAME = Rex, was"
}

@test "a NAME with no image after it is ignored with a warning" {
  spacedWork
  printf '"First"\n"Second"\nDog photo.png\nNAME=Left over\n' > "my work/m.txt"
  run parseManifest "my work/m.txt"
  assert_failure
  assert_output --partial "NAME 'First' (my work/m.txt line 1) had no image after it"
  assert_output --partial "NAME 'Left over' (my work/m.txt line 4) ignored: no image follows it"
  run nameOf "$PLASMA"
  assert_output "Second"
}

@test "a NAME before a COPY block, or without a value, is ignored" {
  spacedWork
  mkdir other
  initLibrary "$TEST_SANDBOX/other" 2> /dev/null
  printf 'Dog photo.png\n"Lost"\nCOPY=%s\n%s\nSTOPCOPY\nNAME\n' \
    "$TEST_SANDBOX/other" "$PLASMA" > "my work/m.txt"
  run parseManifest "my work/m.txt"
  assert_failure
  assert_output --partial "NAME 'Lost' (my work/m.txt line 2) ignored: a COPY or MOVE block follows it"
  assert_output --partial "NAME needs a value"
}

@test "a refused name is warned about, at its line, and names nothing" {
  spacedWork
  printf '"$*&"\nDog photo.png\nNAME=nul\nSpinning  thing.gif\n' > "my work/m.txt"
  run parseManifest "my work/m.txt"
  assert_failure
  assert_output --partial "has no characters allowed in names"
  assert_output --partial "Windows reserves the name 'nul'"
  [[ ! -f lib/images/names.txt ]]
}

@test "the error log keeps each failure's NAME with it, for a retry" {
  spacedWork
  printf 'TAG=Big Dog\n"Rex the Dog"\nlate photo.png\nmissing.png\n"Spot"\nother missing.png\n' \
    > "my work/m.txt"
  parseManifest "my work/m.txt" 2> /dev/null || true
  run grep -v '^#' "my work/m.txt.err"
  assert_line "TAG=Big Dog"
  refute_line --partial "NAME=Spot
missing.png"
  run grep -A1 '^NAME=' "my work/m.txt.err"
  assert_output "NAME=Rex the Dog
late photo.png
--
NAME=Spot
other missing.png"
  cp work/plasma.png "my work/late photo.png"
  mv "my work/m.txt.err" "my work/retry list.txt"
  run parseManifest "my work/retry list.txt"
  assert_link_exists "lib/tags/Big Dog/Rex the Dog.png"
}

# --- titles too long (REQ-08, REQ-16, REQ-17) -------------------------

## A title over 200 bytes, starting with the words given
longTitle() {
  printf '%s %s' "$1" "$(printf 'x%.0s' {1..200})"
}

@test "a title too long is listed with its hash, and runs once shortened" {
  spacedWork
  local long gif
  long="$(longTitle "Dog & ball")"
  printf 'TAG=Big Dog\n"%s"\nDog photo.png\nSpinning  thing.gif\n' "$long" > "my work/m.txt"
  run parseManifest "my work/m.txt"
  assert_failure
  assert_output --partial "Titles too long (1), to shorten and run: "$'\033[1;'"${FgRed}mmy work/m.txt.err"
  refute_output --partial "Failures, ready"
  run grep -v '^#' "my work/m.txt.err"
  assert_output "
LIBRARY=$SIL_LIBRARY


NAME=$long
$PLASMA"
  run cat "my work/m.txt.err"
  assert_output --partial "at most 200 characters"
  refute_output --partial "No failures"
  refute_output --partial "Its title now"
  run cat "my work/m.txt.md"
  refute_output --partial "Failed"

  # Unshortened, it is listed again; shortened, it is given
  cp "my work/m.txt.err" "my work/same  again.txt"
  run parseManifest "my work/same  again.txt"
  assert_failure
  assert_file_contains "my work/same  again.txt.err" "^$PLASMA\$"
  sed 's/^NAME=.*/NAME=Dog and  ball/' "my work/m.txt.err" > "my work/short  one.txt"
  run parseManifest "my work/short  one.txt"
  assert_success
  assert_link_exists "lib/tags/Big Dog/Dog and ball.png"
}

@test "titles too long come after LIBRARY, before settings for the failures" {
  spacedWork
  local long lost
  long="$(longTitle "Dog  photo")"
  lost="$(longTitle "Lost  photo")"
  printf 'TAG=Big Dog\n"%s"\nDog photo.png\nREFETCH\n"%s"\nmissing.png\n' \
    "$long" "$lost" > "my work/m.txt"
  run parseManifest "my work/m.txt"
  assert_failure
  assert_output --partial "Failures, ready to retry, and titles too long (1), to shorten: "$'\033[1;'"${FgRed}m"
  run grep -E '^[^#]' "my work/m.txt.err"
  assert_line --index 0 "LIBRARY=$SIL_LIBRARY"
  assert_line --index 1 "NAME=$long"
  assert_line --index 2 "$PLASMA"
  assert_line "TAG=Big Dog"
  # The failure keeps its own, and isn't in the block
  run grep -c "^NAME=" "my work/m.txt.err"
  assert_output 2
  run grep -A1 "^NAME=Lost" "my work/m.txt.err"
  assert_output "NAME=$lost
missing.png"
}

# bats test_tags=REQ-17
@test "an automatic title too long is listed as filled, without failing" {
  spacedWork
  local base
  base="$(longTitle "Red_dog")"
  mv "my work/Dog photo.png" "my work/$base.png"
  printf 'CLEANUNDERSCORE\nAUTOTITLE=My @BaseName\n%s.png\n' "$base" > "my work/m.txt"
  run parseManifest "my work/m.txt"
  assert_success
  assert_output --partial "[i] Not named, as longer than 200 bytes: 'My Red dog xxx"
  run grep -A1 '^NAME=' "my work/m.txt.err"
  assert_output "NAME=My ${base/_/ }
$PLASMA"
  [[ ! -f lib/images/names.txt ]]
}

@test "a file with another title has it in a comment; only a NAME given is listed" {
  spacedWork
  local long
  long="$(longTitle "Dog")"
  printf 'AUTOTITLE=Pup\n"%s"\nDog photo.png\nAUTOTITLE=@BaseName\n"%s"\nSpinning  thing.gif\n%s\n"%s"\n' \
    "$long" "$long" "Dog photo.png" "$(longTitle "unused")" > "my work/m.txt"
  parseManifest "my work/m.txt" 2> /dev/null || true
  run grep -B1 -A1 '^NAME=' "my work/m.txt.err"
  assert_output "# Its title now: Pup
NAME=$long
$PLASMA
--
# Its title now: Spinning thing
NAME=$long
$ANIM"
  # A later line that names it is what the comment gives
  printf '"%s"\nDog photo.png\nNAME=Rex the  dog\n%s\n' "$long" "$PLASMA" > "my work/m 2.txt"
  parseManifest "my work/m 2.txt" 2> /dev/null || true
  assert_file_contains "my work/m 2.txt.err" "^# Its title now: Rex the dog\$"
}

@test "an interrupted run has its titles too long as comments" {
  spacedWork
  local long
  long="$(longTitle "Dog")"
  printf '"%s"\nDog photo.png\n' "$long" > "my work/m.txt"
  # shellcheck disable=SC2317 # stand-in, as if the run ended before it
  logFinish() { :; }
  parseManifest "my work/m.txt" 2> /dev/null || true
  assert_file_contains "my work/m.txt.err" "^# NAME=$long\$"
  assert_file_contains "my work/m.txt.err" "^# $PLASMA\$"
  run grep '^NAME=' "my work/m.txt.err"
  assert_output ""
}

@test "a title too long isn't kept for a later image, nor logged after the manifest" {
  spacedWork
  local long
  long="$(longTitle "Dog")"
  printf '"%s"\nCOPY=%s\nSTOPCOPY\nDog photo.png\n' "$long" "$TEST_SANDBOX/lib" > "my work/m.txt"
  parseManifest "my work/m.txt" 2> /dev/null || true
  assert_file_contains "my work/m.txt.err" "No failures"
  nameNextSet "$long" "command line" 2> /dev/null || true
  processURI "my work/Spinning  thing.gif" 2> /dev/null
  run cat "my work/m.txt.err"
  refute_output --partial "NAME="
}

@test "a REFETCHED or replaced image's title too long follows it to its new hash" {
  local new=1111111111111111111111111111111111111111
  spacedWork
  logStart "my work/m.txt"
  logLongTitle "$PLASMA" "$SIL_LIBRARY" "$(longTitle "Dog")" ""
  printf '%s %s\n' "$PLASMA" "$new" > map
  namesRehash map
  logLongTitle "$new" "$SIL_LIBRARY" "$(longTitle "Cat")" ""
  run logLongTitles "$SIL_LIBRARY"
  assert_line "NAME=$(longTitle "Cat")"
  assert_line "$new"
  refute_line "$PLASMA"
  refute_line --partial "NAME=Dog"
}

# --- HEADLESS (REQ-08, REQ-11, REQ-16) --------------------------------

@test "with HEADLESS, a manifest's unasked LINK and NAME go to its error log" {
  spacedWork
  printf 'TAG=Big Dogs\n"Old name"\nDog photo.png\n' > "my work/first list.txt"
  parseManifest "my work/first list.txt" 2> /dev/null
  cat > "my work/m.txt" <<'LIST'
HEADLESS
LINK=Big Dogs -> Animal/Large Dogs
"New name"
Dog photo.png
"Spun"
Spinning  thing.gif
LIST
  run parseManifest "my work/m.txt"
  assert_failure
  assert_output --partial "[NEEDSANSWER] LINK needs a yes or no to move images: Big Dogs -> Animal/Large Dogs"
  assert_output --partial "[NEEDSANSWER] ${PLASMA:0:12} is named 'Old name'"
  refute_output --partial "no terminal"
  assert_link_exists "lib/tags/Big Dogs/Old name.png"
  assert_link_exists "lib/tags/Untagged/Spun.gif"
  run sed -n '/^# NEEDSANSWER/,/^$/p' "my work/m.txt.err"
  assert_line --index 0 --partial "# NEEDSANSWER: Needs a yes or no"
  assert_line "LINK=Big Dogs -> Animal/Large Dogs"
  assert_line "NAME=New name"
  assert_line "Dog photo.png"
  refute_line "Spinning  thing.gif"
  run grep -c '^HEADLESS' "my work/m.txt.err"
  assert_output 1
  run cat "my work/m.txt.md"
  assert_output --partial "| NEEDSANSWER | LINK=Big Dogs -> Animal/Large Dogs |"
  assert_output --partial "| NEEDSANSWER | Dog photo.png |"
}
