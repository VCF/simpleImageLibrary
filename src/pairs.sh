## Pairs of similar images, images/dupePairs.txt - see REQ-20

srcLib "index"

## Line that lets git merge both sides' pairs (REQ-10)
declare -g _silPairsMerge="images/dupePairs.txt merge=union"

## A line of the pairs file: <hash> <hash> <metric> <score>
declare -g _silPairRe='^([0-9a-f]{40}) ([0-9a-f]{40}) (PSNR|FINGERPRINT|CROP) [0-9]+(\.[0-9]+)?$'

#######################################
# Path of the library's file of pairs of similar images. It is made when a
# pair is first recorded, so may not exist.
# Globals:
#   SIL_LIBRARY
# Outputs:
#   Path to STDOUT
#######################################
function pairsFile {
    printf '%s\n' "$SIL_LIBRARY/images/dupePairs.txt"
}

#######################################
# Put pairs in the form they are recorded in: the lower hash first, scores
# with one decimal place, one line for each pair and metric (the highest
# score), sorted. Comments, malformed lines and an image paired with itself
# are left out.
# Globals:
#   _silPairRe
# Inputs:
#   Lines of a pairs file on STDIN
# Outputs:
#   Pair lines to STDOUT
#######################################
function pairsNormalize {
    ## "" makes awk compare hashes as text, as one of only digits, or like
    ## 1e23..., would otherwise be compared as a number
    LC_ALL=C grep -aE -- "$_silPairRe" | LC_ALL=C awk '
        $1 "" == $2 "" { next }
        {
            key = ($1 "" < $2 "" ? $1 " " $2 : $2 " " $1) " " $3
            if (!(key in best) || $4 + 0 > best[key]) best[key] = $4 + 0
        }
        END { for (key in best) printf "%s %.1f\n", key, best[key] }' | LC_ALL=C sort
}

#######################################
# List the library's pairs, as pairsNormalize gives them.
# Outputs:
#   Pair lines to STDOUT; nothing if there are none
#######################################
function pairsList {
    local file
    file="$(pairsFile)"
    [[ -f "$file" ]] || return 0
    pairsNormalize < "$file"
}

#######################################
# List the lines of a pairs file that aren't pairs, comments or blank.
# Globals:
#   _silPairRe
# Inputs:
#   Lines of a pairs file on STDIN
# Outputs:
#   Malformed lines to STDOUT
#######################################
function pairsMalformed {
    LC_ALL=C grep -avE -- "$_silPairRe" | LC_ALL=C grep -avE '^(#|[[:space:]]*$)'
}

#######################################
# Replace the pairs file, unless it would be unchanged. Malformed lines are
# kept, as they may be a slip in a hand edit, for CHECK to report and REBUILD
# to drop. Older libraries get the file's git union merge setting (REQ-10).
# Globals:
#   SIL_LIBRARY, _silPairsMerge
# Inputs:
#   Every line the file should hold on STDIN, in any order or form
# Returns:
#   0 on success, 1 if the file or .gitattributes can't be written
#######################################
function pairsWrite {
    local file tmp lines
    file="$(pairsFile)"
    lines="$(cat)"
    tmp="$(silMktemp)" || return 1
    if ! {
        printf '%s\n' "# SIL pairs of similar images - see REQ-20 in docs/requirements.md" \
            "# Each line: <image hash> <image hash> <metric> <score>" \
            "# Lines, or the whole file, can be deleted to forget pairs" \
        && { pairsNormalize <<< "$lines"; pairsMalformed <<< "$lines"; } | LC_ALL=C sort -u
    } | writeWhole "$tmp"; then
        rm -f -- "$tmp"
        return 1
    fi
    if cmp -s -- "$tmp" "$file"; then
        rm -f -- "$tmp"
    elif ! placeLibraryFile "$tmp" "$file"; then
        rm -f -- "$tmp"
        return 1
    fi
    ensureFileLine "$SIL_LIBRARY/.gitattributes" "$_silPairsMerge" 2> /dev/null
}

#######################################
# Record pairs of similar images. One already recorded with the same metric
# keeps the higher score.
# Inputs:
#   One "<hash> <hash> <metric> <score>" line per pair on STDIN, hashes in
#   either order
# Returns:
#   0 on success, 1 if a file can't be written
#######################################
function pairsAdd {
    local file
    file="$(pairsFile)"
    {
        ## The blank line ends a last line left unfinished by a hand edit
        [[ -f "$file" ]] && cat -- "$file" && printf '\n'
        cat
    } | pairsWrite
}

#######################################
# Forget every pair an image is in (REMOVE).
# Arguments:
#   $1 - Image hash
# Returns:
#   0 on success, 1 if the file can't be written
#######################################
function pairsRemove {
    local file
    file="$(pairsFile)"
    grep -aqF -- "$1" "$file" 2> /dev/null || return 0
    LC_ALL=C grep -avF -- "$1" "$file" | pairsWrite
}

#######################################
# Change image hashes in the pairs file, keeping scores. A pair whose hashes
# become the same is dropped.
# Arguments:
#   $1 - File of "<old hash> <new hash>" lines
# Returns:
#   0 on success, 1 if the file can't be written
#######################################
function pairsRehash {
    local file
    file="$(pairsFile)"
    [[ -s "$1" && -f "$file" ]] || return 0
    LC_ALL=C awk 'NR == FNR { map[$1] = $2; next }
         /^#/ { next }
         $1 in map { $1 = map[$1] }
         $2 in map { $2 = map[$2] }
         { print }' "$1" "$file" | pairsWrite
}

#######################################
# Check the pairs file (CHECK): malformed lines, and pairs with an image that
# isn't stored. Repeats aren't problems, as git merges make them.
# Globals:
#   _silPairRe
# Arguments:
#   $1 - Name of an associative array whose keys are the hashes stored
#   $2 - Name of the variable to receive the number of problems found
# Outputs:
#   Problems to STDERR
#######################################
function pairsCheck {
    local -n _pairStored="$1"
    local _file _line _lineNum=0 _problems=0
    _file="$(pairsFile)"
    printf -v "$2" 0
    [[ -f "$_file" ]] || return 0
    while IFS= read -r _line || [[ -n "$_line" ]]; do
        _lineNum=$(( _lineNum + 1 ))
        [[ "$_line" == \#* || -z "${_line//[[:space:]]/}" ]] && continue
        if [[ ! "$_line" =~ $_silPairRe || "${BASH_REMATCH[1]}" == "${BASH_REMATCH[2]}" ]]; then
            msgWarn "[!] Malformed pairs line $_lineNum: $_line
    Fix: correct this line in images/dupePairs.txt, or sil REBUILD removes it"
            _problems=$(( _problems + 1 ))
        elif [[ -z "${_pairStored[${BASH_REMATCH[1]}]:-}" || -z "${_pairStored[${BASH_REMATCH[2]}]:-}" ]]; then
            msgWarn "[!] Pair recorded with an image that isn't stored: $_line
    Fix: sil REBUILD removes it"
            _problems=$(( _problems + 1 ))
        fi
    done < "$_file"
    printf -v "$2" '%s' "$_problems"
}

#######################################
# Tidy the pairs file (REBUILD): drop repeats, malformed lines, and pairs
# with an image no longer stored.
# Outputs:
#   What was dropped, other than repeats, to STDERR
# Returns:
#   0 on success, 1 if the file can't be written
#######################################
function pairsTidy {
    local file line one two hash dropped=0 malformed
    local -a keep=()
    local -A isStored=()
    file="$(pairsFile)"
    [[ -f "$file" ]] || return 0
    malformed="$(pairsMalformed < "$file" | wc -l)"
    while IFS= read -r line; do
        read -r one two _ <<< "$line"
        for hash in "$one" "$two"; do
            [[ -z "${isStored[$hash]:-}" ]] || continue
            isStored[$hash]=no
            findStoredImage "$hash" > /dev/null && isStored[$hash]=yes
        done
        if [[ "${isStored[$one]}${isStored[$two]}" == yesyes ]]; then
            keep+=("$line")
        else
            dropped=$(( dropped + 1 ))
        fi
    done < <(pairsList)
    printf '%s\n' "${keep[@]}" | pairsWrite || return 1
    (( dropped )) && msgInfo "  Removed $(countOf "$dropped" pair) with an image no longer stored"
    (( malformed )) && msgInfo "  Removed $(countOf "$malformed" "malformed line") from images/dupePairs.txt"
    return 0
}
