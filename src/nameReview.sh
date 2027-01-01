## The review of name changes - see REQ-23 in docs/requirements.md
##
## A load that brings a different name for an image already stored doesn't
## stop to ask. The question is saved in the library, and asked with the
## others at the end of the run, or of a later run if this one can't ask.
##
## Loaded by names.sh, whose functions are used here, so load that instead

## The questions saved, in the library's .tmp folder: a line for each with
## the image's hash, the new name (maybe empty) and where it was given,
## separated by tabs. Not named 'sil.*', which clearLeftoverTemp removes
declare -g _silReviewFileName="namesToReview.tsv"

## The libraries this run has used, as absolute paths, in the order used
declare -ga _silReviewLibs=()

## Read by nameReviewRead: at the same index, each question's image hash,
## new name, and where it was given
declare -ga _silReviewHashes=() _silReviewNames=() _silReviewFroms=()

## The review under way, for nameReviewApply, which may be run by sil.sh as it
## exits. _silReviewLib is its library, empty if there is none.
## _silReviewDone is keyed by '<hash><tab><new name>' for each question
## settled: 'yes' if approved, otherwise 'no'. _silReviewGiven is the name
## approved for each image, by hash, and _silReviewStopped is 1 once the user
## ends the review early
declare -g _silReviewLib="" _silReviewStopped=0
declare -gA _silReviewDone=() _silReviewGiven=()

#######################################
# Path of the library's saved questions.
# Globals:
#   SIL_LIBRARY, _silReviewFileName
# Outputs:
#   Path to STDOUT
#######################################
function nameReviewFile {
    printf '%s\n' "$SIL_LIBRARY/.tmp/$_silReviewFileName"
}

#######################################
# Read the library's saved questions. A line that isn't whole, as a power
# failure may leave, is warned about and removed from the file, so that the
# next question saved isn't added to the end of it.
# Globals:
#   SIL_LIBRARY; sets _silReviewHashes, _silReviewNames, _silReviewFroms
# Outputs:
#   A warning to STDERR if any line was ignored
# Returns:
#   0, or 1 if a damaged file can't be written again
#######################################
function nameReviewRead {
    local file line whole bad=0
    local re=$'^([0-9a-f]{40})\t([^\t]*)\t([^\t]*)$'
    _silReviewHashes=()
    _silReviewNames=()
    _silReviewFroms=()
    file="$(nameReviewFile)"
    [[ -f "$file" ]] || return 0
    while whole=1; IFS= read -r line || { whole=0; [[ -n "$line" ]]; }; do
        ## The last line, if it has no line end, was cut short
        if (( whole )) && [[ "$line" =~ $re ]]; then
            _silReviewHashes+=("${BASH_REMATCH[1]}")
            _silReviewNames+=("${BASH_REMATCH[2]}")
            _silReviewFroms+=("${BASH_REMATCH[3]}")
        else
            bad=$(( bad + 1 ))
        fi
    done < "$file"
    (( bad )) || return 0
    msgWarn "[!] Ignored $(countOf "$bad" "name change") saved for review, cut short or damaged: $file
    Load the image again, with its NAME, to have it asked"
    nameReviewSave
}

#######################################
# Write the questions in memory to the library's file, in place of those
# there, or remove the file if there are none.
# Globals:
#   SIL_LIBRARY, _silReviewHashes, _silReviewNames, _silReviewFroms
# Outputs:
#   A warning to STDERR if the file can't be written
# Returns:
#   0 on success, 1 if the file can't be written
#######################################
function nameReviewSave {
    local i tmp file
    file="$(nameReviewFile)"
    if (( ${#_silReviewHashes[@]} == 0 )); then
        rm -f -- "$file"
        return
    fi
    if tmp="$(silMktemp)"; then
        for i in "${!_silReviewHashes[@]}"; do
            printf '%s\t%s\t%s\n' "${_silReviewHashes[i]}" "${_silReviewNames[i]}" \
                "${_silReviewFroms[i]}"
        done | writeWhole "$tmp" && sync -- "$tmp" && placeLibraryFile "$tmp" "$file" \
            && return 0
        rm -f -- "$tmp"
    fi
    msgWarn "[!] Could not write the name changes to review: $file"
    return 1
}

#######################################
# Save a question for the review: whether a stored image should be given a
# different name. It is on disk before this returns, so that no interruption
# loses it. The same name asked for again for the same image is one question.
# Globals:
#   SIL_LIBRARY
# Arguments:
#   $1 - Image hash
#   $2 - The new name, cleaned (cleanName); empty to remove its name
#   $3 - Where it was given, eg 'list.txt line 4'
# Returns:
#   0 if saved, 1 if the file can't be written
#######################################
function nameReviewAdd {
    local file from="${3//[$'\t\n']/ }" fresh=0
    file="$(nameReviewFile)"
    grep -qF -- "$1"$'\t'"$2"$'\t' "$file" 2> /dev/null && return 0
    mkdir -p -- "${file%/*}" || return 1
    [[ -e "$file" ]] || fresh=1
    { printf '%s\t%s\t%s\n' "$1" "$2" "$from" >> "$file"; } 2> /dev/null || return 1
    sync -- "$file" || return 1
    ## A new file's entry in its folder needs flushing too
    (( ! fresh )) || sync -- "${file%/*}"
}

#######################################
# Drop the questions about an image that is being removed (REMOVE, MOVE).
# Globals:
#   SIL_LIBRARY
# Arguments:
#   $1 - Image hash
# Returns:
#   0 on success, 1 if the file can't be written
#######################################
function nameReviewForget {
    local i dropped=0
    [[ -f "$(nameReviewFile)" ]] || return 0
    nameReviewRead || return 1
    for i in "${!_silReviewHashes[@]}"; do
        [[ "${_silReviewHashes[i]}" == "$1" ]] || continue
        unset '_silReviewHashes[i]' '_silReviewNames[i]' '_silReviewFroms[i]'
        dropped=1
    done
    (( dropped )) || return 0
    nameReviewSave
}

#######################################
# Move questions to new hashes, for images renamed by REBUILD or replaced
# (KEEPLARGER, REFETCH). Two that become the same are made one.
# Globals:
#   SIL_LIBRARY
# Arguments:
#   $1 - File of "<old hash> <new hash>" lines
# Returns:
#   0 on success, 1 if the file can't be written
#######################################
function nameReviewRehash {
    local old new i key moved=0
    local -A map=() seen=()
    [[ -f "$(nameReviewFile)" ]] || return 0
    nameReviewRead || return 1
    while read -r old new; do
        map[$old]="$new"
    done < "$1"
    for i in "${!_silReviewHashes[@]}"; do
        new="${map[${_silReviewHashes[i]}]:-}"
        if [[ -n "$new" ]]; then
            _silReviewHashes[i]="$new"
            moved=1
        fi
        key="${_silReviewHashes[i]} ${_silReviewNames[i]}"
        if [[ -n "${seen["$key"]:-}" ]]; then
            unset '_silReviewHashes[i]' '_silReviewNames[i]' '_silReviewFroms[i]'
        fi
        seen["$key"]=1
    done
    (( moved )) || return 0
    nameReviewSave
}

#######################################
# Note that this run uses a library, so that its questions are reviewed
# (nameReviewRun), and say how many an earlier run left. Run once for each
# library, when it is locked.
# Globals:
#   SIL_HEADLESS; updates _silReviewLibs
# Arguments:
#   $1 - Absolute library path
# Outputs:
#   How many questions are waiting, if any, to STDERR
#######################################
function nameReviewUse {
    local SIL_LIBRARY="$1" waiting
    _silReviewLibs+=("$1")
    nameReviewRead || :
    (( ${#_silReviewHashes[@]} )) || return 0
    waiting="$(countOf "${#_silReviewHashes[@]}" "name change")"
    if flagIsSet HEADLESS; then
        msgNote "[i] $waiting saved by an earlier run, to review: $1
    Left as they are, as HEADLESS is set. Run sil at a terminal without it to
    be asked"
    elif hasTerminal; then
        msgNote "[i] $waiting saved by an earlier run, to review at the end of this one: $1"
    fi
}

#######################################
# The name an image has as the review reaches it, including any change
# approved just before.
# Globals:
#   _silNames (loaded by the caller), _silReviewGiven
# Arguments:
#   $1 - Image hash
#   $2 - Name of the variable to receive the name; empty if it has none
#######################################
function nameReviewCurrent {
    if [[ -n "${_silReviewGiven[$1]+x}" ]]; then
        printf -v "$2" '%s' "${_silReviewGiven[$1]}"
    else
        printf -v "$2" '%s' "${_silNames[$1]:-}"
    fi
}

#######################################
# Count the questions that need an answer, from one of them on: those whose
# image is still stored, under a name other than the new one.
# Globals:
#   _silReviewHashes, _silReviewNames
# Arguments:
#   $1 - Index of the first to count
# Outputs:
#   The number to STDOUT
#######################################
function nameReviewNeeded {
    local i name n=0
    for i in "${!_silReviewHashes[@]}"; do
        (( i >= $1 )) || continue
        nameReviewCurrent "${_silReviewHashes[i]}" name
        [[ -n "$name" && "$name" != "${_silReviewNames[i]}" ]] || continue
        findStoredImage "${_silReviewHashes[i]}" > /dev/null && n=$(( n + 1 ))
    done
    printf '%s\n' "$n"
}

#######################################
# What the review says before its first question.
# Arguments:
#   $1 - How many questions need an answer
# Outputs:
#   The text to STDOUT
#######################################
function nameReviewHeader {
    if (( $1 == 1 )); then
        cat << EOF
1 file name request conflicts with an existing file name. Review it below to
approve (Y) or reject (N) the name update. (A) will approve all following updates.
EOF
    else
        cat << EOF
$1 file name requests conflict with existing file names. Review each below to
approve (Y) or reject (N) each name update. (A) will approve all following updates.
EOF
    fi
}

#######################################
# Show some text at the terminal, whatever STDERR is, and read a line typed
# there.
# Arguments:
#   $1 - Text to show
#   $2 - Name of the variable to receive the line
# Returns:
#   0 if a line was typed, 1 at the end of input (Ctrl-D) or if the terminal
#   has gone
#######################################
function nameReviewPrompt {
    { printf '%s\n' "$1" > /dev/tty; } 2> /dev/null || return 1
    ## STDERR is left alone here: Ctrl-C ends the run from within this read,
    ## and what sil.sh then says as it exits would go wherever STDERR did
    read -r "$2" < /dev/tty
}

#######################################
# Ask each of the library's saved questions in turn, keeping the answers for
# nameReviewApply. One that no longer needs an answer is settled with a note.
# Globals:
#   SIL_LIBRARY; sets _silReviewLib; updates _silReviewDone,
#   _silReviewGiven, _silReviewStopped
# Outputs:
#   Notes to STDERR; the questions at the terminal
#######################################
function nameReviewAsk {
    local i hash new old reply header="" intro="" all=0
    _silReviewLib="$SIL_LIBRARY"
    nameReviewRead || :
    namesLoad
    for i in "${!_silReviewHashes[@]}"; do
        hash="${_silReviewHashes[i]}"
        new="${_silReviewNames[i]}"
        nameReviewCurrent "$hash" old
        if ! findStoredImage "$hash" > /dev/null; then
            msgNote "[i] Not renamed '$new', as it is no longer in the library: ${hash:0:12}"
            reply=n
        elif [[ "$old" == "$new" ]]; then
            if [[ -n "$new" ]]; then
                msgNote "[i] Nothing to review, as it is now named '$new': ${hash:0:12}"
            else
                msgNote "[i] Nothing to review, as it now has no name: ${hash:0:12}"
            fi
            reply=n
        elif [[ -z "$old" ]]; then
            msgNote "[i] Given the name '$new', as it no longer has one: ${hash:0:12}"
            reply=y
        elif (( all )); then
            reply=y
        else
            if [[ -z "$header" ]]; then
                header="$(nameReviewHeader "$(nameReviewNeeded "$i")")"
                (( ${#_silReviewLibs[@]} < 2 )) || msgInfo "Library: $SIL_LIBRARY"
                intro="$header"$'\n'
            fi
            reply=""
            while [[ "$reply" != [yna] ]]; do
                if ! nameReviewPrompt "$intro  ${hash:0:12} [Y/N/A]
  From: $old
    To: ${new:-(no name; remove existing name)}" reply; then
                    _silReviewStopped=1
                    return 0
                fi
                intro=""
                reply="${reply,,}"
            done
            [[ "$reply" != a ]] || all=1
        fi
        if [[ "$reply" == n ]]; then
            _silReviewDone["$hash"$'\t'"$new"]=no
        else
            ## In this order, an interruption between them only asks again
            _silReviewGiven[$hash]="$new"
            _silReviewDone["$hash"$'\t'"$new"]=yes
        fi
    done
}

#######################################
# Carry out the answers given in the review under way (nameReviewAsk): record
# the names approved together (namesSetAll), then take the questions settled
# out of the library's file. Does nothing if there is no review. Also run by
# sil.sh as it exits, so that the answers given before Ctrl-C stand.
# Globals:
#   Clears _silReviewLib, _silReviewDone, _silReviewGiven
# Outputs:
#   The names given, and problems, to STDERR
# Returns:
#   0 on success, 1 if a name or the remaining questions can't be recorded, or
#   a link can't be renamed
#######################################
function nameReviewApply {
    [[ -n "$_silReviewLib" ]] || return 0
    local SIL_LIBRARY="$_silReviewLib" hash name i answer failed=0 rv=0
    local -A was=()
    if (( ${#_silReviewGiven[@]} )); then
        msgStatus "  Renaming files: ${#_silReviewGiven[@]}"
        namesLoad
        for hash in "${!_silReviewGiven[@]}"; do
            was[$hash]="${_silNames[$hash]:-}"
        done
        namesSetAll _silReviewGiven || failed=$?
        if (( failed == 1 )); then
            msgWarn "[!] Could not record the names approved in $(namesFile)
    They are still saved for review"
        else
            ## On disk before the questions go
            sync -- "$(namesFile)" "$SIL_LIBRARY/images" || :
            for hash in "${!_silReviewGiven[@]}"; do
                name="${_silReviewGiven[$hash]}"
                if [[ -z "$name" ]]; then
                    msgInfo "  Name removed: '${was[$hash]}'"
                elif [[ -z "${was[$hash]}" ]]; then
                    msgInfo "  Named: '$name'"
                elif [[ "$name" != "${was[$hash]}" ]]; then
                    msgInfo "  Named: '$name' (was '${was[$hash]}')"
                fi
            done
        fi
        (( ! failed )) || rv=1
    fi
    if (( ${#_silReviewDone[@]} )); then
        nameReviewRead || :
        for i in "${!_silReviewHashes[@]}"; do
            answer="${_silReviewDone["${_silReviewHashes[i]}"$'\t'"${_silReviewNames[i]}"]:-}"
            if [[ "$answer" == no || ( "$answer" == yes && "$failed" != 1 ) ]]; then
                unset '_silReviewHashes[i]' '_silReviewNames[i]' '_silReviewFroms[i]'
            fi
        done
        nameReviewSave || rv=1
    fi
    _silReviewLib=""
    _silReviewDone=()
    _silReviewGiven=()
    return "$rv"
}

#######################################
# Review the name changes saved in each library this run has used, in turn,
# including those left by earlier runs. Does nothing with HEADLESS, or with no
# terminal to ask at; the questions then stay saved.
# Globals:
#   SIL_HEADLESS, _silReviewLibs; SIL_<NAME> are changed for another
#   library, then restored
# Returns:
#   0 on success, 1 if the answers could not all be recorded
#######################################
function nameReviewRun {
    local lib rv=0
    local -A _reviewParams=()
    if flagIsSet HEADLESS || ! hasTerminal; then
        return 0
    fi
    saveParams _reviewParams
    for lib in "${_silReviewLibs[@]}"; do
        [[ -s "$lib/.tmp/$_silReviewFileName" ]] || continue
        ## A COPY may have been refused one in an older layout
        layoutProblem "$lib" > /dev/null || continue
        [[ "$lib" == "${SIL_LIBRARY:-}" ]] || reloadParamsForLibrary "$lib"
        nameReviewAsk
        nameReviewApply || rv=1
        (( ! _silReviewStopped )) || break
    done
    restoreParams _reviewParams
    return "$rv"
}

#######################################
# End the run's review, however the run ends: carry out the answers of one
# that was interrupted, then say how many questions are left in each library
# for a later run. With HEADLESS, nameReviewUse has said so already.
# Globals:
#   SIL_HEADLESS, _silReviewLibs
# Outputs:
#   How many questions are left, if any, to STDERR
#######################################
function nameReviewEnd {
    local SIL_LIBRARY="${SIL_LIBRARY:-}" waiting
    nameReviewApply || :
    flagIsSet HEADLESS && return 0
    for SIL_LIBRARY in "${_silReviewLibs[@]}"; do
        nameReviewRead || :
        (( ${#_silReviewHashes[@]} )) || continue
        waiting="$(countOf "${#_silReviewHashes[@]}" "name change")"
        if hasTerminal; then
            msgNote "[i] $waiting saved for review: $SIL_LIBRARY
    The next sil to use this library at a terminal will ask"
        else
            msgWarn "[!] $waiting saved for review, as there is no terminal to ask at: $SIL_LIBRARY
    The next sil to use this library at a terminal will ask. To have them
    listed as failures instead, set HEADLESS"
        fi
    done
}
