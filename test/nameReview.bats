#!/usr/bin/env bats
## Tests for src/nameReview.sh: the review of name changes at the end of a run

# Each bats test runs in its own subshell, which is intended, and SIL_*
# parameters are read by the sourced code
# shellcheck disable=SC2030,SC2031,SC2034

load test_helper

setup() {
  setup_sandbox
  myDir="$PROJECT_ROOT"
  source "$PROJECT_ROOT/src/utils.sh"
  srcLib "manifest"
  srcLib "maintain"
  resetParams
  SIL="$PROJECT_ROOT/sil"
  LIB="$TEST_SANDBOX/my lib"
  SAVED="$LIB/.tmp/namesToReview.tsv"
  DATA="$PROJECT_ROOT/test/data/images"
  useLibrary "$LIB" 2> /dev/null
  mkdir "my pics"
  cp "$DATA/plasma.png" "my pics/Dog photo.png"
  cp "$DATA/animated.gif" "my pics/Spinning  thing.gif"
  ## In hash order: anim (5a22...) < plasma (85b9...)
  storeImage "my pics/Spinning  thing.gif" anim
  storeImage "my pics/Dog photo.png" plasma
  tagImage "$anim" "Big Pets"
  tagImage "$plasma" "Big Pets"
  nameSet "$anim" "Spin"
  nameSet "$plasma" "Big Dog"
  ## Stand in for the terminal: each question is shown, and answered with the
  ## next of ANSWERS. With none left, it is the end of input
  ANSWERS=()
  # shellcheck disable=SC2317 # called by the code under test
  hasTerminal() { [[ -z "${NO_TERMINAL:-}" ]]; }
  # shellcheck disable=SC2317
  nameReviewPrompt() {
    printf 'ASKED: %s\n' "$1" >&2
    (( ${#ANSWERS[@]} )) || return 1
    printf -v "$2" '%s' "${ANSWERS[0]}"
    ANSWERS=("${ANSWERS[@]:1}")
  }
}

teardown() {
  teardown_sandbox
}

## Run the review here rather than with `run`, which would lose what it sets,
## and leave its messages in $output and its status in $status
review() {
  status=0
  nameReviewRun 2> review.txt || status=$?
  output="$(< review.txt)"
}

## The names of the saved questions, one per line; '-' for an empty one
savedNames() {
  [[ -f "$SAVED" ]] || return 0
  awk -F'\t' '{ print ($2 == "" ? "-" : $2) }' "$SAVED"
}

# bats file_tags=REQ-23

# --- saving -----------------------------------------------------------

@test "a question is a line of hash, name and where it was given, asked once" {
  nameReviewAdd "$plasma" "Chonky Dog" $'my\tlist.txt line 4'
  nameReviewAdd "$plasma" "Chonky Dog" "other.txt line 9"
  nameReviewAdd "$plasma" "Chonky" "other.txt line 10"
  nameReviewAdd "$plasma" "" "command line"
  run cat "$SAVED"
  assert_output "$plasma"$'\tChonky Dog\tmy list.txt line 4\n'"$plasma"$'\tChonky\tother.txt line 10\n'"$plasma"$'\t\tcommand line'
}

@test "a question that can't be saved is a failure, and the name is kept" {
  mkdir "$SAVED"
  nameNextSet "Chonky Dog" "test"
  run processURI "my pics/Dog photo.png"
  assert_failure
  assert_output --partial "Could not save the change to 'Chonky Dog' for review"
  run nameOf "$plasma"
  assert_output "Big Dog"
}

@test "a line cut short by a power failure is ignored with a warning, and removed" {
  printf '%s\tChonky Dog\tlist.txt line 1\nnot a question\n%s\tSpun\tlist.t' "$plasma" "$anim" > "$SAVED"
  run nameReviewRead
  assert_success
  assert_output --partial "Ignored 2 name changes saved for review"
  run nameReviewRead
  assert_output ""
  nameReviewAdd "$anim" "Spun" "list.txt line 2"
  run savedNames
  assert_output $'Chonky Dog\nSpun'
}

# bats test_tags=REQ-06, REQ-08
@test "a manifest loads on past a conflict, its logs as they would be without the NAME" {
  printf '"Chonky Dog"\nDog photo.png\n"Spin"\nSpinning  thing.gif\nmissing.png\n' > "my pics/m.txt"
  run parseManifest "my pics/m.txt"
  assert_failure
  assert_output --partial "To be reviewed: 'Chonky Dog' (via line 1)"
  assert_output --partial "Name: 'Spin' (existing exact name)"
  run cat "my pics/m.txt.md"
  assert_output --partial "| DUPE | ${plasma:0:12} | Dog photo.png |"
  run cat "my pics/m.txt.err"
  assert_line "missing.png"
  refute_output --partial "Chonky"
  refute_output --partial "Dog photo"
  run savedNames
  assert_output "Chonky Dog"
}

# bats test_tags=TAG-04
@test "an image to retry for its tags doesn't bring the name again" {
  printf 'TAG=Pets/@Nope\n"Chonky Dog"\nDog photo.png\n' > "my pics/m.txt"
  run parseManifest "my pics/m.txt"
  assert_output --partial "[BADTAGFIELD]"
  run cat "my pics/m.txt.err"
  assert_line "Dog photo.png"
  refute_output --partial "Chonky"
  run savedNames
  assert_output "Chonky Dog"
}

# --- the review -------------------------------------------------------

@test "Y approves and N rejects, in either case, and anything else asks again" {
  nameReviewAdd "$plasma" "Chonky Dog" "list.txt line 1"
  nameReviewAdd "$anim" "Spun" "list.txt line 3"
  ANSWERS=(yes "" Y n)
  review
  assert_equal "$status" 0
  cat > expected.txt <<TEXT
ASKED: 2 file name requests conflict with existing file names. Review each below to
approve (Y) or reject (N) each name update. (A) will approve all following updates.
  ${plasma:0:12} [Y/N/A]
  From: Big Dog
    To: Chonky Dog
ASKED:   ${plasma:0:12} [Y/N/A]
  From: Big Dog
    To: Chonky Dog
ASKED:   ${plasma:0:12} [Y/N/A]
  From: Big Dog
    To: Chonky Dog
ASKED:   ${anim:0:12} [Y/N/A]
  From: Spin
    To: Spun
TEXT
  run grep -v 'Named:' review.txt
  assert_output "$(< expected.txt)"
  assert_file_contains review.txt "Named: 'Chonky Dog' (was 'Big Dog')"
  assert_link_exists "$LIB/tags/Big Pets/Chonky Dog.png"
  assert_link_not_exists "$LIB/tags/Big Pets/Big Dog.png"
  assert_link_exists "$LIB/tags/Big Pets/Spin.gif"
  assert_not_exists "$SAVED"
  ## Neither is asked again
  review
  assert_output ""
}

@test "an empty name is asked as a removal" {
  nameReviewAdd "$plasma" "" "list.txt line 1"
  ANSWERS=(y)
  review
  assert_output --partial "    To: (no name; remove existing name)"
  assert_output --partial "Name removed: 'Big Dog'"
  run nameOf "$plasma"
  assert_failure
  assert_link_exists "$LIB/tags/Big Pets/$plasma.png"
}

# bats test_tags=REQ-16
@test "A approves this and all that follow, as one write of the names file" {
  nameReviewAdd "$plasma" "Duck" "list.txt line 1"
  nameReviewAdd "$anim" "duck" "list.txt line 3"
  eval "real_$(declare -f namesWrite)"
  # shellcheck disable=SC2317 # called by the code under test
  namesWrite() { echo write >> writes.txt; real_namesWrite; }
  ANSWERS=(a)
  review
  run grep -c ASKED review.txt
  assert_output 1
  run cat writes.txt
  assert_output "write"
  assert_link_exists "$LIB/tags/Big Pets/duck~1.gif"
  assert_link_exists "$LIB/tags/Big Pets/Duck~2.png"
  run misnamedTagLinks
  assert_output ""
}

@test "several names for one image are asked in order, each from the name then approved" {
  nameReviewAdd "$plasma" "Chonky Dog" "list.txt line 1"
  nameReviewAdd "$plasma" "Chonkier Dog" "list.txt line 3"
  ANSWERS=(y y)
  review
  assert_output --partial "  From: Chonky Dog
    To: Chonkier Dog"
  assert_output --partial "Named: 'Chonkier Dog' (was 'Big Dog')"
  run nameOf "$plasma"
  assert_output "Chonkier Dog"
}

@test "the end of input stops the review: answers stand, and the rest stay saved" {
  nameReviewAdd "$plasma" "Chonky Dog" "list.txt line 1"
  nameReviewAdd "$anim" "Spun" "list.txt line 3"
  ANSWERS=(y)
  review
  run nameOf "$plasma"
  assert_output "Chonky Dog"
  run nameOf "$anim"
  assert_output "Spin"
  run savedNames
  assert_output "Spun"
  run nameReviewEnd
  assert_output --partial "1 name change saved for review: $LIB"
}

@test "a question that needs no answer by now is settled with a note" {
  nameReviewAdd "$plasma" "Chonky Dog" "list.txt line 1"
  nameReviewAdd "$anim" "Spun" "list.txt line 3"
  nameReviewAdd "1111111111111111111111111111111111111111" "Ghost" "list.txt line 5"
  nameSet "$plasma" "Chonky Dog"
  nameSet "$anim" ""
  review
  refute_output --partial "ASKED"
  assert_output --partial "Nothing to review, as it is now named 'Chonky Dog': ${plasma:0:12}"
  assert_output --partial "Given the name 'Spun', as it no longer has one: ${anim:0:12}"
  assert_output --partial "Not renamed 'Ghost', as it is no longer in the library: 111111111111"
  run nameOf "$anim"
  assert_output "Spun"
  assert_not_exists "$SAVED"
}

@test "those needing no answer aren't counted" {
  nameReviewAdd "$anim" "Spin" "list.txt line 1"
  nameReviewAdd "$plasma" "Chonky Dog" "list.txt line 3"
  ANSWERS=(n)
  review
  assert_output --partial "ASKED: 1 file name request conflicts with an existing file name. Review it below to"
}

@test "names approved that can't be recorded stay saved; those rejected don't" {
  nameReviewAdd "$plasma" "Chonky Dog" "list.txt line 1"
  nameReviewAdd "$anim" "Spun" "list.txt line 3"
  # shellcheck disable=SC2317 # called by the code under test
  namesWrite() { return 1; }
  ANSWERS=(y n)
  review
  assert_equal "$status" 1
  assert_output --partial "Could not record the names approved"
  run savedNames
  assert_output "Chonky Dog"
}

@test "each library used is reviewed in turn, with its path, and the run's own kept" {
  nameReviewAdd "$plasma" "Chonky Dog" "list.txt line 1"
  useLibrary "$TEST_SANDBOX/other lib" 2> /dev/null
  storeImage "my pics/Dog photo.png" plasma
  nameSet "$plasma" "Rex"
  nameReviewAdd "$plasma" "Rex the Dog" "list.txt line 1"
  ANSWERS=(y y)
  review
  assert_output --regexp "Library: $LIB.*From: Big Dog.*Library: $TEST_SANDBOX/other lib.*From: Rex"
  assert_equal "$SIL_LIBRARY" "$TEST_SANDBOX/other lib"
  run nameOf "$plasma"
  assert_output "Rex the Dog"
  run grep "^$plasma" "$LIB/images/names.txt"
  assert_output "$plasma Chonky Dog"
}

# --- images replaced and removed ---------------------------------------

# bats test_tags=REQ-05
@test "questions follow an image KEEPLARGER replaces" {
  local big
  convert "my pics/Dog photo.png" -resize 200% big.png
  big="$(fileHash big.png)"
  indexAdd "$plasma" "$(imageFingerprint "my pics/Dog photo.png")"
  nameReviewAdd "$plasma" "Chonky Dog" "list.txt line 1"
  SIL_KEEPLARGER=1
  run processURI big.png
  assert_output --partial "[UPGRADED]"
  run cat "$SAVED"
  assert_output "$big"$'\tChonky Dog\tlist.txt line 1'
}

# bats test_tags=REQ-09
@test "questions follow an edited image through REBUILD, two the same becoming one" {
  local file new
  nameReviewAdd "$plasma" "Duck" "list.txt line 1"
  nameReviewAdd "$anim" "Duck" "list.txt line 3"
  printf '%s %s\n' "$plasma" "$anim" > map
  nameReviewRehash map
  run cat "$SAVED"
  assert_output "$anim"$'\tDuck\tlist.txt line 1'
  file="$(findStoredImage "$anim")"
  convert "$file" -rotate 180 "$file"
  new="$(fileHash "$file")"
  libraryRebuild 2> /dev/null
  run cat "$SAVED"
  assert_output "$new"$'\tDuck\tlist.txt line 1'
}

# bats test_tags=REQ-11
@test "REMOVE drops an image's questions, and no others" {
  nameReviewAdd "$plasma" "Chonky Dog" "list.txt line 1"
  nameReviewAdd "$anim" "Spun" "list.txt line 3"
  SIL_REMOVE=1
  processURI "$plasma" 2> /dev/null
  run savedNames
  assert_output "Spun"
}

# --- whole runs -------------------------------------------------------

## Run a command at a pseudo-terminal, typing text as it is asked for, then
## the end of input. The screen is left in screen.txt
## Arguments:
##   Pairs of text to wait for on the screen, and text to type then, as a
##   printf format; then '--' and the command
atTerminal() {
  local -a pairs=()
  while [[ "$1" != -- ]]; do
    pairs+=("$1")
    shift
  done
  shift
  : > screen.txt
  typeWhenAsked "${pairs[@]}" \
    | timeout 60 script -qefc "exec $(printf '%q ' "$@")" screen.txt > /dev/null
}

typeWhenAsked() {
  while (( $# )); do
    # shellcheck disable=SC2016 # Expanded by the inner bash
    timeout 30 bash -c 'until grep -qF -- "$1" screen.txt; do sleep 0.1; done' - "$1"
    # shellcheck disable=SC2059 # A format, for control characters
    printf "$2"
    shift 2
  done
}

## Let go of the locks taken in setup, for sil to take them
releaseLibraries() {
  local lib fd
  for lib in "${!_silLibraryLocks[@]}"; do
    fd="${_silLibraryLocks[$lib]}"
    exec {fd}>&-
  done
}

@test "without a terminal, a load saves its questions with a warning, and succeeds" {
  printf '"Chonky Dog"\nDog photo.png\n' > "my pics/m.txt"
  releaseLibraries
  run setsid -w "$SIL" "LIBRARY=$LIB" "my pics/m.txt" < /dev/null
  assert_success
  assert_output --partial "1 name change saved for review, as there is no terminal to ask at: $LIB"
  run savedNames
  assert_output "Chonky Dog"
}

# bats test_tags=WEB-01
@test "a later run at a terminal says what is waiting, and asks before BUILDWEB" {
  nameReviewAdd "$plasma" "Chonky Dog" "list.txt line 1"
  releaseLibraries
  atTerminal '[Y/N/A]' 'y\n' -- "$SIL" "LIBRARY=$LIB" BUILDWEB
  run tr -d '\r' < screen.txt
  assert_output --partial "1 name change saved by an earlier run, to review at the end of this one: $LIB"
  assert_output --partial "1 file name request conflicts with an existing file name. Review it below to
approve (Y) or reject (N) the name update. (A) will approve all following updates.
  ${plasma:0:12} [Y/N/A]
  From: Big Dog
    To: Chonky Dog
y"
  refute_output --partial "saved for review"
  assert_file_contains "$LIB/web/imageData.js" "Chonky Dog"
  assert_not_exists "$SAVED"
}

@test "a load at a terminal asks after everything is loaded" {
  printf '"Chonky Dog"\nDog photo.png\n"Spun"\nSpinning  thing.gif\n' > "my pics/m.txt"
  releaseLibraries
  atTerminal '[Y/N/A]' 'a\n' -- "$SIL" "LIBRARY=$LIB" "my pics/m.txt"
  run grep -c 'Y/N/A' screen.txt
  assert_output 1
  run cat screen.txt
  assert_output --regexp "Done: 2 DUPE.*2 file name requests"
  run nameOf "$anim"
  assert_output "Spun"
}

# bats test_tags=REQ-18
@test "a folder's name changes are asked with the others, after its new names" {
  convert -size 96x96 -seed 7 plasma:fractal "my pics/new  one.png"
  releaseLibraries
  atTerminal '[Y/N/A]' 'n\n' 'To: Trip' 'y\n' -- \
    "$SIL" "LIBRARY=$LIB" "NAME=Trip  snap" "FILEFOLDER=my pics"
  run tr -d '\r' < screen.txt
  assert_output --regexp "Named: 'Trip snap' \(files: 1\).*2 file name requests"
  ## In the order loaded: Dog photo, then Spinning thing
  run nameOf "$plasma"
  assert_output "Big Dog"
  run nameOf "$anim"
  assert_output "Trip snap"
  assert_not_exists "$SAVED"
  assert_equal "$(grep -c ' Trip snap$' "$LIB/images/names.txt")" 2
}

# bats test_tags=REQ-18
@test "a folder's name change that can't be saved is a failure, and the name is kept" {
  mkdir "$SAVED"
  nameNextSet "Trip" "test"
  run folderLoad IMAGEFOLDER "$TEST_SANDBOX/my pics"
  assert_failure
  assert_output --partial "Could not save the change to 'Trip' for review"
  run nameOf "$plasma"
  assert_output "Big Dog"
}

@test "Ctrl-C in the review ends the run, keeping what was answered and the rest" {
  local status=0
  nameReviewAdd "$plasma" "Chonky Dog" "list.txt line 1"
  nameReviewAdd "$anim" "Spun" "list.txt line 3"
  releaseLibraries
  ## Ctrl-C discards what is typed but not yet read, so is typed at the
  ## second question
  atTerminal '[Y/N/A]' 'y\n' 'To: Spun' '\003' -- "$SIL" "LIBRARY=$LIB" BUILDWEB || status=$?
  assert_equal "$status" 130
  run cat screen.txt
  assert_output --partial "Named: 'Chonky Dog' (was 'Big Dog')"
  assert_output --partial "1 name change saved for review: $LIB"
  refute_output --partial "BUILDWEB: building"
  run nameOf "$plasma"
  assert_output "Chonky Dog"
  run savedNames
  assert_output "Spun"
}

@test "a run that halts part way says how many questions are saved" {
  printf '"Chonky Dog"\nDog photo.png\nSHRINK=lots\n' > "my pics/m.txt"
  releaseLibraries
  run setsid -w "$SIL" "LIBRARY=$LIB" "my pics/m.txt" < /dev/null
  assert_failure
  assert_output --partial "Invalid file size for SHRINK"
  assert_output --partial "1 name change saved for review"
  run savedNames
  assert_output "Chonky Dog"
}

# bats test_tags=REQ-08
@test "HEADLESS leaves questions saved earlier as they are, and says how many" {
  nameReviewAdd "$plasma" "Chonky Dog" "list.txt line 1"
  nameReviewAdd "$anim" "Spun" "list.txt line 3"
  releaseLibraries
  run setsid -w "$SIL" "LIBRARY=$LIB" HEADLESS < /dev/null
  assert_success
  assert_output --partial "2 name changes saved by an earlier run, to review: $LIB"
  refute_output --partial "no terminal"
  run savedNames
  assert_output $'Chonky Dog\nSpun'
}

# bats test_tags=REQ-14
@test "MOVE drops the image's questions in the library it leaves" {
  nameReviewAdd "$plasma" "Chonky Dog" "list.txt line 1"
  releaseLibraries
  run setsid -w "$SIL" "LIBRARY=other lib" < /dev/null
  printf 'MOVE=%s -> %s\n%s\n' "$LIB" "$TEST_SANDBOX/other lib" "$plasma" > m.txt
  run setsid -w "$SIL" m.txt < /dev/null
  assert_output --partial "[MOVED]"
  assert_not_exists "$SAVED"
}
