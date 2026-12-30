#!/usr/bin/env bash
## Run only the BATS files that test what has changed (make test-quick), for
## quick feedback while editing. It doesn't follow calls between libraries,
## so a break in a library that uses the changed one is left for `make test`.
##
## Changed files are those differing from the last commit, staged or not,
## plus new files git doesn't ignore.
##
## Usage:
##   test/quick.sh list  Print the test files that would run, one per line,
##                       or "test/" for the whole suite
##   test/quick.sh run   Run them
##
## Environment:
##   SINCE - compare with this commit instead of the last, to include work
##           already committed (SINCE=HEAD~3, SINCE=v2.13.0)

set -uo pipefail

quickRoot="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$quickRoot" || exit 1

#######################################
# List the files changed since a commit, including deleted and new ones.
# Globals:
#   SINCE
# Outputs:
#   Paths from the repository's root to STDOUT, each ended by a NUL
# Returns:
#   0, or git's status if SINCE isn't a commit
#######################################
function changedFiles {
  # A renamed file is listed under both names, so its old tests also count
  git diff --name-only --no-renames -z "${SINCE:-HEAD}" -- || return
  git ls-files --others --exclude-standard -z
}

#######################################
# Name the tests for one changed file. Only the exceptions to
# src/<name>.sh and tools/<name>.sh being tested in test/<name>.bats are
# listed.
# Arguments:
#   Path from the repository's root
# Outputs:
#   Test files to STDOUT, one per line; "test/" for the whole suite; nothing
#   if no BATS test covers the file
#######################################
function testsFor {
  local name
  case "$1" in
    # Used by nearly every library or test
    src/utils.sh | src/params.sh | src/colors.sh) echo test/ ;;
    test/test_helper.bash | test/libs/*) echo test/ ;;
    # Libraries tested in other files, or in several
    src/report.sh) echo test/manifest.bats ;;
    src/audio.sh)
      printf 'test/%s.bats\n' audio audioFields audioLoad ;;
    src/fields.sh | src/tagFields*.tsv)
      printf 'test/%s.bats\n' fields audioFields ;;
    src/ingest.sh) printf 'test/%s.bats\n' ingest fetch audioLoad ;;
    src/cropMatch.py) echo test/crop.bats ;;
    src/dupes.sh) printf 'test/%s.bats\n' dupes crop ;;
    src/fetch.sh) printf 'test/%s.bats\n' fetch ingest ;;
    src/*.sh)
      name="${1#src/}"
      name="test/${name%.sh}.bats"
      # A library with no test file of its own could be tested anywhere
      if [[ -f "$name" ]]; then echo "$name"; else echo test/; fi
      ;;
    tools/*.sh)
      name="${1#tools/}"
      name="test/${name%.sh}.bats"
      if [[ -f "$name" ]]; then echo "$name"; else echo test/; fi
      ;;
    sil | sil.sh) printf 'test/%s.bats\n' sil help ;;
    # Files that tests read
    templates/web/*) echo test/web.bats ;;
    templates/sil.conf) printf 'test/%s.bats\n' library params ;;
    templates/*) printf 'test/%s.bats\n' library index maintain ;;
    README.md) printf 'test/%s.bats\n' help utils ;;
    VERSION) echo test/help.bats ;;
    docs/requirements.md)
      printf 'test/%s.bats\n' manifest traceability ;;
    # Test tooling
    test/jobs.sh | test/runTimed.sh) echo test/jobs.bats ;;
    test/coverage.sh | test/bashCommands.awk) echo test/coverage.bats ;;
    test/traceability.sh | test/traceExempt.txt | test/data/trace/*)
      echo test/traceability.bats ;;
    # Sample files are shared by many tests
    test/data/*) echo test/ ;;
    test/*.bats) [[ -f "$1" ]] && echo "$1" ;;
    test/*.sh)
      [[ -f "${1%.sh}.bats" ]] && echo "${1%.sh}.bats" ;;
  esac
  return 0
}

#######################################
# Name the tests for everything changed.
# Outputs:
#   Test files to STDOUT, sorted, one per line; only "test/" if any change
#   needs the whole suite; nothing if no change has a BATS test
# Returns:
#   0, or 1 if the changes can't be listed
#######################################
function quickTests {
  local file tests
  git rev-parse --verify --quiet "${SINCE:-HEAD}^{commit}" >/dev/null || {
    echo "quick.sh: no such commit: ${SINCE:-HEAD}" >&2
    return 1
  }
  tests="$(changedFiles | while IFS= read -r -d '' file; do
    testsFor "$file"
  done | sort -u)" || return 1
  if grep -qx 'test/' <<< "$tests"; then
    echo test/
  elif [[ -n "$tests" ]]; then
    echo "$tests"
  fi
}

#######################################
# Say so if the changes could affect WebSIL, whose browser tests aren't run
# here.
# Outputs:
#   A note to STDOUT, or nothing
#######################################
function webNote {
  if changedFiles | grep -qzE \
    '^(templates/web/|test/web/|src/web(cache)?\.sh$)'; then
    echo "Web files changed: also run 'make webtest'"
  fi
}

#######################################
# Run the tests for everything changed.
# Outputs:
#   The files chosen, then the tests' output
# Returns:
#   The tests' exit status, 0 if there are none to run, or 1 if the changes
#   can't be listed
#######################################
function runQuick {
  local tests status=0
  local -a files flags
  tests="$(quickTests)" || return 1
  if [[ -z "$tests" ]]; then
    echo "No BATS tests for what changed since ${SINCE:-the last commit}"
  else
    mapfile -t files <<< "$tests"
    read -ra flags <<< "$(./test/jobs.sh flags bats)"
    echo "Testing: ${files[*]}"
    ./test/libs/bats-core/bin/bats "${flags[@]}" "${files[@]}"
    status=$?
  fi
  webNote
  return "$status"
}

case "${1:-}" in
  list) quickTests ;;
  run) runQuick ;;
  *) grep '^##   test/quick' "$0" | cut -c4- >&2; exit 2 ;;
esac
