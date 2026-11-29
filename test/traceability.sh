#!/usr/bin/env bash
## Test traceability report: which requirements, parameters and outcomes the
## tests cover. Run with `make trace`, which writes docs/traceability.md
##
## Three things are traced:
##   Requirements - IDs from the headings of docs/requirements.md, against
##                  the tags tests carry: '# bats file_tags=' and
##                  '# bats test_tags=' in test/*.bats (read as bats does),
##                  and '@pytest.mark.req(...)' or 'pytestmark' in test/web
##   Parameters   - every name and alias in src/params.sh, against the
##                  upper case words in each test's name and code (SIL_X
##                  counts as X). Comment lines are not read
##   Outcomes     - the status and reason tags in the REQ-08 tables, as
##                  for parameters
##
## A count says how many tests tag or name an item. It is a map of where
## tests are, not a measure of how well they check it.
##
## Items that can't sensibly be tested are listed, with why, in
## test/traceExempt.txt, so the gaps stay worth reading.
##
## Usage: test/traceability.sh [-r root] > report.md
## The report goes to STDOUT; a summary and the gaps go to STDERR.
## Always exits 0 unless the inputs can't be read: it reports, not gates.

set -euo pipefail

traceRoot="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

declare -a reqOrder=() outcomeOrder=() paramNames=()
declare -A reqTitle=() outcomeKind=() exemptWhy=() paramAliases=()
declare -A reqTests=() reqFileTests=() featTests=() untaggedByFile=()
declare -a unknownTags=() testFiles=()
testCount=0
batsCount=0
webCount=0

#######################################
# Read requirement IDs and titles, and the REQ-08 outcome tags.
# Globals:
#   traceRoot (read); reqOrder, reqTitle, outcomeOrder, outcomeKind (set)
# Arguments:
#   None
# Returns:
#   1 if docs/requirements.md can't be read
#######################################
function loadRequirements {
    local doc="$traceRoot/docs/requirements.md" line section="" kind=""
    [[ -r "$doc" ]] || { echo "Can't read $doc" >&2; return 1; }
    local headRe='^# ([A-Z]+-[0-9]+) (.*)$'
    local rowRe='^\| *([A-Z][A-Z0-9]+) *\|'
    while IFS= read -r line || [[ -n "$line" ]]; do
        if [[ "$line" =~ $headRe ]]; then
            section="${BASH_REMATCH[1]}"
            reqOrder+=("$section")
            reqTitle[$section]="${BASH_REMATCH[2]}"
        elif [[ "$section" == REQ-08 ]]; then
            # The success table's first column is headed Status, the
            # failure table's Reason
            if [[ "$line" =~ ^\|\ *Status\  ]]; then
                kind=success
            elif [[ "$line" =~ ^\|\ *Reason\  ]]; then
                kind=failure
            elif [[ -n "$kind" && "$line" =~ $rowRe ]]; then
                outcomeOrder+=("${BASH_REMATCH[1]}")
                outcomeKind[${BASH_REMATCH[1]}]="$kind"
            fi
        fi
    done < "$doc"
}

#######################################
# Read the parameter names and aliases from src/params.sh.
# Globals:
#   traceRoot (read); paramNames, paramAliases (set)
# Arguments:
#   None
#######################################
function loadParamNames {
    local name alias
    # The file only declares data and functions, so sourcing it is safe
    # shellcheck source=src/params.sh
    source "$traceRoot/src/params.sh"
    mapfile -t paramNames < <(printf '%s\n' "${!_silParamType[@]}" | LC_ALL=C sort)
    for alias in "${!_silParamAlias[@]}"; do
        name="${_silParamAlias[$alias]}"
        paramAliases[$name]+="${paramAliases[$name]:+ }$alias"
    done
    for name in "${!paramAliases[@]}"; do
        paramAliases[$name]="$(tr ' ' '\n' <<< "${paramAliases[$name]}" |
            LC_ALL=C sort | tr '\n' ' ')"
        paramAliases[$name]="${paramAliases[$name]% }"
    done
}

#######################################
# Read test/traceExempt.txt: lines of 'KEY reason', # comments allowed.
# Globals:
#   traceRoot (read); exemptWhy (set)
# Arguments:
#   None
#######################################
function loadExempt {
    local file="$traceRoot/test/traceExempt.txt" key why
    [[ -r "$file" ]] || return 0
    while read -r key why || [[ -n "$key" ]]; do
        [[ -z "$key" || "$key" == \#* ]] && continue
        exemptWhy[$key]="$why"
    done < "$file"
}

#######################################
# List each test with its tags and the upper case words it uses.
# Arguments:
#   $@ - Test files, relative to traceRoot (*.bats or *.py)
# Outputs:
#   Writes to STDOUT, tab separated, one line per test:
#     T <file> <line> <name> <tags, comma separated>
#   then one line per distinct word in that test:
#     W <word>
#######################################
function scanTests {
    local file
    for file in "$@"; do
        case "$file" in
            *.bats) awk -v F="$file" "$_traceWords"'
                # As bats-preprocess: file_tags hold for every later test
                # until set again; test_tags only for the next test
                FNR == 1 { fileTags = ""; testTags = ""; inTest = 0 }
                /^[[:blank:]]*#[[:blank:]]*bats[[:blank:]]+file_tags=/ {
                    sub(/.*file_tags=/, ""); gsub(/[[:blank:]]/, "")
                    fileTags = $0; next
                }
                /^[[:blank:]]*#[[:blank:]]*bats[[:blank:]]+test_tags=/ {
                    sub(/.*test_tags=/, ""); gsub(/[[:blank:]]/, "")
                    testTags = $0; next
                }
                /^@test[[:blank:]]/ {
                    name = $0
                    sub(/^@test[[:blank:]]+["\047]/, "", name)
                    sub(/["\047][[:blank:]]*\{[[:blank:]]*$/, "", name)
                    tags = testTags
                    if (fileTags != "") tags = tags (tags != "" ? "," : "") fileTags
                    printf "T\t%s\t%d\t%s\t%s\n", F, FNR, name, tags
                    testTags = ""; inTest = 1; delete seen; words(name); next
                }
                inTest && /^}/ { inTest = 0; next }
                inTest && !/^[[:blank:]]*#/ { words($0) }
            ' "$traceRoot/$file" ;;
            *.py) awk -v F="$file" "$_traceWords"'
                function ids(s,   out) {
                    out = ""
                    while (match(s, /[A-Z]+-[0-9]+/)) {
                        out = out (out != "" ? "," : "") substr(s, RSTART, RLENGTH)
                        s = substr(s, RSTART + RLENGTH)
                    }
                    return out
                }
                FNR == 1 { fileTags = ""; testTags = ""; inTest = 0 }
                /^pytestmark[[:blank:]]*=/ && /mark\.req\(/ {
                    fileTags = ids($0); next
                }
                /^(@|def |class )/ { inTest = 0 }
                /^@pytest\.mark\.req\(/ {
                    t = ids($0)
                    testTags = testTags (testTags != "" && t != "" ? "," : "") t
                    next
                }
                /^def test_/ {
                    name = $0
                    sub(/^def /, "", name); sub(/\(.*/, "", name)
                    tags = testTags
                    if (fileTags != "") tags = tags (tags != "" ? "," : "") fileTags
                    printf "T\t%s\t%d\t%s\t%s\n", F, FNR, name, tags
                    testTags = ""; inTest = 1; delete seen; next
                }
                /^@/ { next }
                inTest && !/^[[:blank:]]*#/ { words($0) }
            ' "$traceRoot/$file" ;;
        esac
    done
}

# awk function shared by both scanners: print each word in a line that may
# name a parameter or outcome, once per test, upper cased, SIL_X as X.
# Upper case words always count. Others only where they are clearly used as
# a parameter, as tests check that names work in any case, but cp, mv and
# tags are also shell commands and folders:
#   followed by '='                         mv=b, tags=Fun
#   mixed case                              TaGs, SilCopy
#   given to a parameter parsing function   paramCanonical usetor
_traceWords='
function words(s,   w, next1, prev, upper) {
    prev = ""
    while (match(s, /[A-Za-z0-9_]+/)) {
        w = substr(s, RSTART, RLENGTH)
        next1 = substr(s, RSTART + RLENGTH, 1)
        s = substr(s, RSTART + RLENGTH)
        upper = toupper(w)
        if (w !~ /^[A-Z][A-Z0-9_]+$/) {
            if (!(w ~ /^[A-Za-z]+$/ && (next1 == "=" || prev ~ /[Pp]aram/ ||
                  (w ~ /[a-z]/ && w ~ /[A-Z]/)))) {
                prev = w
                continue
            }
        }
        prev = w
        sub(/^SIL_/, "", upper)
        if (length(upper) < 2 || (upper in seen)) continue
        seen[upper] = 1
        printf "W\t%s\n", upper
    }
}
'

#######################################
# Count tests per requirement tag and per word, from scanTests output.
# Globals:
#   reqTitle (read); testCount, batsCount, webCount, reqTests,
#   reqFileTests, featTests, untaggedByFile, unknownTags (set)
# Arguments:
#   None
# Inputs:
#   scanTests output on STDIN
#######################################
function countTests {
    local kind file line tagList tag short anyReq
    local -a tags
    local -A once
    # A W line's word arrives in file; the test's name is not needed
    while IFS=$'\t' read -r kind file line _ tagList; do
        if [[ "$kind" == W ]]; then
            featTests[$file]=$(( ${featTests[$file]:-0} + 1 ))
            continue
        fi
        testCount=$(( testCount + 1 ))
        short="$(shortName "$file")"
        if [[ "$file" == *.py ]]; then
            webCount=$(( webCount + 1 ))
        else
            batsCount=$(( batsCount + 1 ))
        fi
        IFS=, read -ra tags <<< "$tagList"
        once=()
        anyReq=0
        for tag in "${tags[@]}"; do
            [[ "$tag" =~ ^[A-Z]+-[0-9]+$ ]] || continue
            [[ -n "${once[$tag]:-}" ]] && continue
            once[$tag]=1
            if [[ -z "${reqTitle[$tag]:-}" ]]; then
                unknownTags+=("$tag at $file:$line")
                continue
            fi
            anyReq=1
            reqTests[$tag]=$(( ${reqTests[$tag]:-0} + 1 ))
            reqFileTests[$tag|$short]=$(( ${reqFileTests[$tag|$short]:-0} + 1 ))
        done
        if (( ! anyReq )); then
            untaggedByFile[$short]=$(( ${untaggedByFile[$short]:-0} + 1 ))
        fi
    done
}

#######################################
# Name a test file as the report shows it: test/tags.bats is 'tags',
# test/web/test_websil.py is 'web/test_websil'.
# Arguments:
#   $1 - File, relative to traceRoot
# Outputs:
#   The short name to STDOUT
#######################################
function shortName {
    local name="${1#test/}"
    echo "${name%.*}"
}

#######################################
# Write the report as markdown, and the summary and gaps to STDERR.
# Globals:
#   Everything loaded and counted above (read)
# Arguments:
#   None
# Outputs:
#   The report to STDOUT; summary and gaps to STDERR
#######################################
function writeReport {
    local id name alias file files count list
    local -a gaps=() exempt=() fileNames=()
    local reqHit=0 paramHit=0 paramAll=0 outHit=0
    local untagged=0

    for file in "${testFiles[@]}"; do
        fileNames+=("$(shortName "$file")")
    done
    for count in "${untaggedByFile[@]}"; do
        untagged=$(( untagged + count ))
    done

    # Gaps first, as the summary needs their counts
    for id in "${reqOrder[@]}"; do
        if [[ -n "${reqTests[$id]:-}" ]]; then
            reqHit=$(( reqHit + 1 ))
        elif [[ -n "${exemptWhy[$id]:-}" ]]; then
            exempt+=("$id - ${exemptWhy[$id]}")
        else
            gaps+=("Requirement $id (${reqTitle[$id]}): no test is tagged with it")
        fi
    done
    for name in "${paramNames[@]}"; do
        for alias in "$name" ${paramAliases[$name]:-}; do
            paramAll=$(( paramAll + 1 ))
            if [[ -n "${featTests[$alias]:-}" ]]; then
                paramHit=$(( paramHit + 1 ))
            elif [[ -n "${exemptWhy[$alias]:-}" ]]; then
                exempt+=("$alias - ${exemptWhy[$alias]}")
            elif [[ "$alias" == "$name" ]]; then
                gaps+=("Parameter $name: no test names it")
            else
                gaps+=("Alias $alias (of $name): no test names it")
            fi
        done
    done
    for id in "${outcomeOrder[@]}"; do
        if [[ -n "${featTests[$id]:-}" ]]; then
            outHit=$(( outHit + 1 ))
        elif [[ -n "${exemptWhy[$id]:-}" ]]; then
            exempt+=("$id - ${exemptWhy[$id]}")
        else
            gaps+=("Outcome $id (${outcomeKind[$id]}): no test names it")
        fi
    done
    for id in "${unknownTags[@]}"; do
        gaps+=("Tag $id is not a requirement in docs/requirements.md")
    done

    local summary
    summary="$testCount tests ($batsCount BATS, $webCount browser), $untagged"
    summary+=" without a requirement tag. Requirements $reqHit/${#reqOrder[@]}"
    summary+=" tagged, parameters and aliases $paramHit/$paramAll named,"
    summary+=" outcomes $outHit/${#outcomeOrder[@]} named."

    cat <<EOF
# Test traceability

Generated by \`make trace\` (test/traceability.sh); regenerate rather than
edit. Requirements are matched by the tags on tests (\`# bats file_tags=\`,
\`# bats test_tags=\`, \`@pytest.mark.req\`). Parameters and outcomes are
matched by the upper case words in each test's name and code. A count is the
number of tests that tag or name an item: where tests are, not how well they
check it. Run one requirement's tests with eg
\`test/libs/bats-core/bin/bats --filter-tags REQ-05 test/\`.

$summary

## Gaps

EOF
    if (( ${#gaps[@]} )); then
        printf -- '- %s\n' "${gaps[@]}"
    else
        echo "None."
    fi
    if (( ${#exempt[@]} )); then
        printf '\nExempt (test/traceExempt.txt):\n\n'
        printf -- '- %s\n' "${exempt[@]}"
    fi

    printf '\n## Requirements\n\n'
    echo "| ID | Requirement | Tests | By file |"
    echo "| --- | --- | ---: | --- |"
    for id in "${reqOrder[@]}"; do
        files=""
        for file in "${fileNames[@]}"; do
            count="${reqFileTests[$id|$file]:-}"
            [[ -n "$count" ]] && files+="${files:+, }$file $count"
        done
        echo "| $id | ${reqTitle[$id]} | ${reqTests[$id]:-0} | $files |"
    done

    printf '\n## Parameters\n\n'
    echo "| Parameter | Tests | Aliases (tests) |"
    echo "| --- | ---: | --- |"
    for name in "${paramNames[@]}"; do
        list=""
        for alias in ${paramAliases[$name]:-}; do
            list+="${list:+, }$alias (${featTests[$alias]:-0})"
        done
        echo "| $name | ${featTests[$name]:-0} | $list |"
    done

    printf '\n## Outcomes (REQ-08)\n\n'
    echo "| Tag | Kind | Tests |"
    echo "| --- | --- | ---: |"
    for id in "${outcomeOrder[@]}"; do
        echo "| $id | ${outcomeKind[$id]} | ${featTests[$id]:-0} |"
    done

    printf '\n## Tests without a requirement tag\n\n'
    if (( untagged )); then
        echo "| File | Tests |"
        echo "| --- | ---: |"
        for file in "${fileNames[@]}"; do
            [[ -n "${untaggedByFile[$file]:-}" ]] &&
                echo "| $file | ${untaggedByFile[$file]} |"
        done
    else
        echo "None."
    fi

    {
        echo "$summary"
        if (( ${#gaps[@]} )); then
            echo "Gaps:"
            printf '  %s\n' "${gaps[@]}"
        else
            echo "No gaps."
        fi
    } >&2
}

#######################################
# Read the options, scan the tests and write the report.
# Globals:
#   traceRoot, testFiles (set)
# Arguments:
#   -r <root> - The project to report on (default: this script's project)
#######################################
function main {
    local opt
    while getopts 'r:' opt; do
        case "$opt" in
            r) traceRoot="$(cd "$OPTARG" && pwd)" ;;
            *) echo "Usage: $0 [-r root]" >&2; return 2 ;;
        esac
    done
    loadRequirements
    loadParamNames
    loadExempt
    mapfile -t testFiles < <(cd "$traceRoot" &&
        LC_ALL=C ls -1 test/*.bats test/web/test_*.py 2>/dev/null)
    countTests < <(scanTests "${testFiles[@]}")
    writeReport
}

main "$@"
