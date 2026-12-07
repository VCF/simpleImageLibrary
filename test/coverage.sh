#!/usr/bin/env bash
## Function coverage of SIL's bash code by the bats tests: which functions
## in sil.sh and src/*.sh no test ever enters.
##
## kcov isn't in the Ubuntu or Mint repositories, so this uses bash's own
## xtrace: with _silCoverage naming a file, src/utils.sh traces every SIL
## process and test that loads it, appending each file:function:line run
## (see the hook at the top of src/utils.sh).
##
## Usage:
##   test/coverage.sh [bats files or folders...]   Default: test/
##   test/coverage.sh --report <hits file>         Report on an earlier run
## The report goes to STDOUT and test/.coverage.txt, and the raw hits to
## test/.coverageHits.txt; both are kept out of git. The tests run slower
## traced, taking about five times as long.

set -uo pipefail

covRoot="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
covReport="${covRoot}/test/.coverage.txt"
covHits="${covRoot}/test/.coverageHits.txt"

#######################################
# Run bats with every SIL process traced.
# Arguments:
#   File the hits are appended to
#   Bats files or folders to run
# Returns:
#   bats's exit status
#######################################
function runTraced {
  local hits="$1" status
  shift
  : > "$hits"
  _silCoverage="$hits" "${covRoot}/test/libs/bats-core/bin/bats" "$@"
  status=$?
  # Each traced process's filter may still be writing as it exits
  sleep 2
  return "$status"
}

#######################################
# List the functions SIL defines, as `function name {`.
# Globals:
#   covRoot
# Outputs:
#   One "file<TAB>name<TAB>line" per function to STDOUT, file relative to
#   the project, eg "src/tags.sh"
#######################################
function definedFunctions {
  local file
  for file in "${covRoot}/sil.sh" "${covRoot}"/src/*.sh; do
    grep -nE '^[[:space:]]*function[[:space:]]+[A-Za-z_][A-Za-z0-9_]*[[:space:]]*\{[[:space:]]*$' "$file" |
      sed -E "s|^([0-9]+):[[:space:]]*function[[:space:]]+([A-Za-z_][A-Za-z0-9_]*).*|${file#"${covRoot}/"}\t\2\t\1|"
  done
}

#######################################
# Turn hits into "file<TAB>function" pairs for SIL's own files.
# Arguments:
#   Hits file, of "path:function:line" lines
# Outputs:
#   Unique pairs to STDOUT; 'sil' (the entry point's link) is sil.sh
#######################################
function enteredFunctions {
  sed -nE 's#^.*/(src/[^/:]+\.sh|sil\.sh|sil):([A-Za-z_][A-Za-z0-9_]*):[0-9]+$#\1\t\2#p' "$1" |
    sed -E 's#^sil\t#sil.sh\t#' | sort -u
}

#######################################
# Count the lines run in each of SIL's files.
# Arguments:
#   Hits file
# Outputs:
#   "file<TAB>lines" to STDOUT
#######################################
function linesRun {
  sed -nE 's#^.*/(src/[^/:]+\.sh|sil\.sh|sil):[A-Za-z0-9_]*:([0-9]+)$#\1\t\2#p' "$1" |
    sed -E 's#^sil\t#sil.sh\t#' | sort -u | cut -f1 | uniq -c |
    awk '{ print $2 "\t" $1 }'
}

#######################################
# Report the functions each file defines that were never entered.
# Arguments:
#   Hits file
# Outputs:
#   The report to STDOUT
#######################################
function coverageReport {
  local hits="$1"
  local -A entered=() lines=() total=() covered=() missed=()
  local file name line n all=0 hit=0
  while IFS=$'\t' read -r file name; do
    entered["$file:$name"]=1
  done < <(enteredFunctions "$hits")
  while IFS=$'\t' read -r file n; do
    lines["$file"]=$n
  done < <(linesRun "$hits")
  while IFS=$'\t' read -r file name line; do
    total["$file"]=$(( ${total["$file"]:-0} + 1 ))
    all=$(( all + 1 ))
    if [[ -n "${entered["$file:$name"]:-}" ]]; then
      covered["$file"]=$(( ${covered["$file"]:-0} + 1 ))
      hit=$(( hit + 1 ))
    else
      missed["$file"]+="    ${name} (line ${line})"$'\n'
    fi
  done < <(definedFunctions)

  printf 'Function coverage: %d of %d functions in sil.sh and src/ entered by the tests (%d%%)\n\n' \
    "$hit" "$all" $(( all ? 100 * hit / all : 0 ))
  printf '%-18s %9s %10s\n' "File" "Functions" "Lines run"
  while IFS= read -r file; do
    printf '%-18s %4d / %-3d %10d\n' "$file" "${covered["$file"]:-0}" "${total["$file"]}" \
      "${lines["$file"]:-0}"
  done < <(printf '%s\n' "${!total[@]}" | sort)
  printf '\nNever entered:\n'
  while IFS= read -r file; do
    [[ -n "$file" ]] && printf '  %s\n%s' "$file" "${missed["$file"]}"
  done < <(printf '%s\n' "${!missed[@]}" | sort)
  (( hit == all )) && printf '  (none)\n'
  return 0
}

if [[ "${1:-}" == --report ]]; then
  coverageReport "${2:?a hits file}"
  exit 0
fi
(( $# )) || set -- "${covRoot}/test/"
runTraced "$covHits" "$@"
status=$?
coverageReport "$covHits" | tee "$covReport"
printf '\nTests exited %d. Report saved in %s\n' "$status" "${covReport#"${covRoot}/"}"
exit "$status"
