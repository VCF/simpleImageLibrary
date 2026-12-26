#!/usr/bin/env bash
## Function and command coverage of SIL's bash code by the bats tests:
## which functions in sil.sh, src/*.sh and tools/*.sh no test ever enters,
## and which commands never run (test/bashCommands.awk finds them).
##
## kcov isn't in the Ubuntu or Mint repositories, so this uses bash's own
## xtrace: with _silCoverage naming a file, src/utils.sh traces every SIL
## process and test that loads it, appending each file:function:line run
## (see the hook at the top of src/utils.sh). A command is run if xtrace
## reported any line of it. xtrace can't see within a line, so eg
## `[[ -n "$x" ]] && return` counts as run even if it never returned.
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
  for file in "${covRoot}/sil.sh" "${covRoot}"/src/*.sh "${covRoot}"/tools/*.sh; do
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
  sed -nE 's#^.*/((src|tools)/[^/:]+\.sh|sil\.sh|sil):([A-Za-z_][A-Za-z0-9_]*):[0-9]+$#\1\t\3#p' "$1" |
    sed -E 's#^sil\t#sil.sh\t#' | sort -u
}

#######################################
# Turn hits into "file<TAB>line" pairs for SIL's own files.
# Arguments:
#   Hits file
# Outputs:
#   Unique pairs to STDOUT
#######################################
function linesRun {
  sed -nE 's#^.*/((src|tools)/[^/:]+\.sh|sil\.sh|sil):[A-Za-z0-9_]*:([0-9]+)$#\1\t\3#p' "$1" |
    sed -E 's#^sil\t#sil.sh\t#' | sort -u
}

#######################################
# Count the commands in each of SIL's files, and find those never run.
# Globals:
#   covRoot
# Arguments:
#   File of "file<TAB>line" pairs run, from linesRun
# Outputs:
#   "file<TAB>commands<TAB>run<TAB>first lines never run" per file to
#   STDOUT, those lines space separated, a run of commands next to each
#   other as first-last. Commands that run before tracing starts aren't
#   counted: those of sil.sh and tools/ before they load src/utils.sh, and
#   utils.sh's up to the end of its coverage hook
#######################################
function commandsRun {
  local pairs="$1" file from
  for file in "${covRoot}/sil.sh" "${covRoot}"/src/*.sh "${covRoot}"/tools/*.sh; do
    case "${file#"${covRoot}/"}" in
      sil.sh | tools/*) from=$(grep -n -m1 'source .*src/utils\.sh' "$file" | cut -d: -f1) ;;
      src/utils.sh) from=$(grep -n -m1 '^[[:space:]]*set -x$' "$file" | cut -d: -f1) ;;
      *) from=0 ;;
    esac
    awk -f "${covRoot}/test/bashCommands.awk" "$file" |
      awk -v rel="${file#"${covRoot}/"}" -v from="$(( ${from:-0} + 1 ))" '
        FNR == NR { split($0, p, "\t"); if (p[1] == rel) hit[p[2]]; next }
        $1 <= from { next }
        {
          total++
          for (n = $1; n <= $2; n++) if (n in hit) { ran++; last = 0; next }
          if (last) { runs[k] = start "-" $1 } else { k++; start = $1; runs[k] = $1 }
          last = 1
        }
        END {
          out = ""
          for (i = 1; i <= k; i++) out = out (i > 1 ? " " : "") runs[i]
          printf "%s\t%d\t%d\t%s\n", rel, total, ran, out
        }' "$pairs" -
  done
}

#######################################
# Report the functions each file defines that were never entered.
# Arguments:
#   Hits file
# Outputs:
#   The report to STDOUT
#######################################
function coverageReport {
  local hits="$1" pairs
  local -A entered=() commands=() ran=() never=() total=() covered=() missed=()
  local file name line n run runs all=0 hit=0 cmds=0 cmdsRun=0
  while IFS=$'\t' read -r file name; do
    entered["$file:$name"]=1
  done < <(enteredFunctions "$hits")
  pairs="$(mktemp)"
  linesRun "$hits" > "$pairs"
  while IFS=$'\t' read -r file n run runs; do
    commands["$file"]=$n
    ran["$file"]=$run
    never["$file"]="$runs"
    cmds=$(( cmds + n ))
    cmdsRun=$(( cmdsRun + run ))
  done < <(commandsRun "$pairs")
  rm -f -- "$pairs"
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

  printf 'Function coverage: %d of %d functions in sil.sh, src/ and tools/ entered by the tests (%d%%)\n' \
    "$hit" "$all" $(( all ? 100 * hit / all : 0 ))
  printf 'Command coverage: %d of %d commands in sil.sh, src/ and tools/ run by the tests (%d%%)\n\n' \
    "$cmdsRun" "$cmds" $(( cmds ? 100 * cmdsRun / cmds : 0 ))
  printf '%-18s %9s %11s\n' "File" "Functions" "Commands"
  while IFS= read -r file; do
    printf '%-18s %4d / %-3d %5d / %d\n' "$file" "${covered["$file"]:-0}" "${total["$file"]:-0}" \
      "${ran["$file"]:-0}" "${commands["$file"]:-0}"
  done < <(printf '%s\n' "${!commands[@]}" | sort)
  printf '\nNever entered:\n'
  while IFS= read -r file; do
    [[ -n "$file" ]] && printf '  %s\n%s' "$file" "${missed["$file"]}"
  done < <(printf '%s\n' "${!missed[@]}" | sort)
  (( hit == all )) && printf '  (none)\n'
  printf '\nCommands never run, by line (a run of them as first-last):\n'
  while IFS= read -r file; do
    [[ -n "${never["$file"]}" ]] || continue
    printf '  %s\n' "$file"
    for run in ${never["$file"]}; do
      printf '    %9s: %.66s\n' "$run" "$(sed -n "${run%-*}{s/^[[:space:]]*//;p;q}" "${covRoot}/${file}")"
    done
  done < <(printf '%s\n' "${!never[@]}" | sort)
  (( cmdsRun == cmds )) && printf '  (none)\n'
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
