## Manifest logs: <manifest>.err and <manifest>.md - see REQ-08

srcLib "names"

## Meaning of each outcome tag, for the report legends (REQ-08)
declare -gA _silOutcomeMeaning=(
    [ADDED]="Recovered and added to the library"
    [SHRINK]="Recovered, shrunk or resized, and added"
    [UPGRADED]="Replaced a copy with fewer pixels in the library, keeping its tags (KEEPLARGER)"
    [REFETCHED]="Fetched again (REFETCH): replaced the stored file, or was the same"
    [DUPE]="Already in the library; the hash is of the existing image"
    [FOUND]="Hash or known source matched a stored image"
    [REMOVED]="Removed from the library (REMOVE)"
    [COPIED]="Copied to another library (COPY); the hash is of the copy"
    [MOVED]="Moved to another library (MOVE); the hash is of the copy"
    [UNREACHABLE]="Could not connect to the website"
    [TIMEOUT]="Website did not respond in time"
    [NOTFOUND]="Website available, but the URL was not found"
    [RATELIMIT]="Website refused: too many requests"
    [HTTPERROR]="Other HTTP error"
    [NOTIMAGE]="Not an image, eg a login or error page"
    [BADIMAGE]="Image damaged, or could not be fingerprinted"
    [UNSUPPORTED]="Unsupported image format or URL type"
    [TORFAIL]="Failed through Tor"
    [NOFILE]="Local file does not exist"
    [UNREADABLE]="Local file can't be read"
    [NOHASH]="No single image in the library has this hash, or starts with it"
    [NOTREMOVED]="Not removed, as SOURCESTO isn't the hash of another stored image"
    [NOTSTORED]="Not a stored image; REMOVE and UNTAG never download"
    [NOSOURCE]="REFETCH of a hash: the image has no URL or local path to fetch again"
    [NOMATCH]="REFETCH of a hash: the file no longer matches the stored image"
    [STOREFAIL]="Could not write to the library"
    [SHRINKFAIL]="Shrunk copy too far from the original (PSNR check)"
    [NOLIBRARY]="COPY or MOVE source or target is not a usable library"
    [NOTMOVED]="Copied, but kept in the source library; retry to finish the MOVE"
    [NEEDSANSWER]="Needs a yes or no, not asked (HEADLESS); retry at a terminal"
    [BADTAGFIELD]="Stored, but a tag's @field was refused; correct the TAG and retry"
    [NOTALBUM]="Not loaded, as not the folder of one ripped CD (ALBUMFOLDER)"
    [FOLDERFAIL]="Folder not loaded: a library, nothing to load, or REMOVE or UNTAG"
)

## Separates fields in _silLogRows. Not a tab: read merges consecutive
## whitespace separators, losing empty fields such as a failure's hash
declare -g _silSep=$'\x1f'

## State for the manifest being logged
declare -g _silErrLog="" _silMdLog="" _silLogName=""

## Whether this manifest's error log has replaced any from an earlier run
declare -g _silErrBegun=0

## Whether logStart created the error log, there being none before
declare -g _silErrMade=0

## Where the rest of a manifest ended by PREVIEW went (REQ-18), for the
## report; empty if none did
declare -g _silLogRest=""

## Why the run halted part way, if it did (logHalted): the first line of
## the message, and the whole message
declare -g _silLogHaltNote="" _silLogHaltText=""
declare -gA _silErrWritten=()
declare -ga _silLogRows=()

## Failures, for regrouping the error log by reason in logFinish: one
## "<tag><sep><uri>" row per failure, with the settings in effect for it
## (CANON=value lines, as from logSettings), its detail and the parameters
## to change for it to load (_silLastHints) at the same index. A failure
## whose detail is always kept with it when regrouped (an album folder's,
## AUD-04) is 1 in _silErrKeep
declare -ga _silErrRows=() _silErrSettings=() _silErrDetails=() _silErrHints=() _silErrKeep=()

## Failures whose detail is kept with each URI when the error log is
## regrouped: those to a measured limit the user sets, eg SHRINKMINPSNR,
## giving the settings involved and what was measured (UI-04), and refused
## tag fields, giving the guidance for each file (TAG-04)
declare -gA _silMetricTags=([SHRINKFAIL]=1 [NOMATCH]=1 [BADTAGFIELD]=1)

#######################################
# A parameter's current value, written so it reads back the same from a
# manifest (eg file sizes in bytes as '512000b', percents as '25%').
# Arguments:
#   $1 - Canonical parameter name
# Outputs:
#   Value to STDOUT; nothing if the parameter is unset
#######################################
function paramFileValue {
    local var="SIL_$1"
    [[ -n "${!var:-}" ]] || return 0
    case "${_silParamType[$1]}" in
        size) [[ "${!var}" == 0 ]] && echo 0 || echo "${!var}b" ;;
        percent) echo "${!var}%" ;;
        flag) [[ "${!var}" == 1 ]] && echo on || echo off ;;
        *) printf '%s\n' "${!var}" ;;
    esac
}

#######################################
# Write text as comment lines of at most 80 characters. Lines after the
# first are indented, and any too long are wrapped at spaces where they can
# be, indented further.
# Arguments:
#   $1 - Text, of one or more lines
# Outputs:
#   Comment lines to STDOUT
#######################################
function logComment {
    local line first rest lead="# "
    while IFS= read -r line; do
        first="$(fold -s -w $(( 80 - ${#lead} )) <<< "$line" | head -n 1)"
        rest="${line:${#first}}"
        rest="${rest#"${rest%%[! ]*}"}"
        printf '%s%s\n' "$lead" "${first%"${first##*[! ]}"}"
        [[ -n "$rest" ]] && fold -s -w 74 <<< "$rest" | sed -e 's/ *$//' -e 's/^/#     /'
        lead="#   "
    done <<< "$1"
}

#######################################
# Write the error log's header.
# Globals:
#   _silLogName
# Outputs:
#   Header comment lines to STDOUT
#######################################
function logErrHeader {
    cat << EOF
# Failed URIs from $_silLogName, written by sil on $(date '+%Y-%m-%d %H:%M')
# Failures are grouped under a comment giving their reason. Settings in
# effect are written before the failures they applied to. To retry,
# review and edit, then rename to a .txt file in this folder and run it:
#   mv '$_silLogName.err' retry.txt && sil retry.txt

EOF
}

#######################################
# Prepare the logs for a manifest, checking they can be written. Any from
# an earlier run are kept until logErrBegin, as this run may yet be refused
# by a library's lock, and those logs may belong to the run holding it.
# Globals:
#   Sets _silErrLog, _silMdLog, _silLogName, _silErrBegun, _silErrWritten,
#   _silLogRows, _silErrRows, _silErrSettings, _silLogHaltNote, _silErrMade,
#   _silLogRest; clears the titles listed (logLongTitle)
# Arguments:
#   $1 - Manifest path
# Returns:
#   0 on success, 1 if the logs can't be written (logging is then off)
#######################################
function logStart {
    _silLogName="$(basename -- "$1")"
    _silErrLog="$1.err"
    _silMdLog="$1.md"
    _silErrBegun=0
    _silErrWritten=()
    _silLogRows=()
    _silErrRows=()
    _silErrSettings=()
    _silErrDetails=()
    _silErrHints=()
    _silErrKeep=()
    _silTitleHashes=()
    _silTitleLibs=()
    _silTitles=()
    _silTitleOthers=()
    _silTitleAt=()
    _silLogHaltNote=""
    _silLogRest=""
    _silErrMade=0
    [[ -e "$_silErrLog" ]] || _silErrMade=1
    ## Braces, so that the error from the redirection itself is hidden too
    if ! { : >> "$_silErrLog"; } 2> /dev/null; then
        msgWarn "[!] Can't write logs beside the manifest: $_silErrLog"
        _silErrLog=""
        _silMdLog=""
        return 1
    fi
}

#######################################
# End logging for a manifest that carried nothing out (PREVIEW, REQ-18),
# leaving any logs from an earlier run as they were.
# Globals:
#   _silErrMade; clears _silErrLog, _silMdLog
#######################################
function logDrop {
    if [[ -n "$_silErrLog" ]] && (( _silErrMade )); then
        rm -f -- "$_silErrLog"
    fi
    _silErrLog=""
    _silMdLog=""
}

#######################################
# Replace any earlier error log with this run's header, once per manifest.
# The log is then written as failures happen, so it survives an interrupted
# run; logFinish rewrites it grouped by reason.
# Globals:
#   _silErrLog; updates _silErrBegun
#######################################
function logErrBegin {
    [[ -n "$_silErrLog" ]] && (( ! _silErrBegun )) || return 0
    _silErrBegun=1
    logErrHeader > "$_silErrLog"
}

#######################################
# The settings in effect that a retry needs: every set parameter except
# one-time actions (eg LINK) and those a manifest can't set. LIBRARY comes first, as a manifest needs it
# before any other setting or URI; it is already an absolute path, so a
# moved retry file still finds the library. COPY and MOVE come last, as
# any other line after them would end their block before its hashes.
# A clearable parameter with a default that has been cleared (eg
# AUDIOAUTOTAG=) is written with no value, so a retry doesn't restore it.
# Globals:
#   _silParamType, _silParamScope, _silManifestBlocked, _silParamDefault,
#   _silParamClearable, SIL_<NAME>
# Outputs:
#   CANON=value lines to STDOUT, LIBRARY then the rest sorted by name
#######################################
function logSettings {
    local canon value
    [[ -n "${SIL_LIBRARY:-}" ]] && printf 'LIBRARY=%s\n' "$SIL_LIBRARY"
    for canon in $(printf '%s\n' "${!_silParamType[@]}" | grep -vx 'COPY\|MOVE' | sort) COPY MOVE; do
        [[ "${_silParamScope[$canon]:-}" == action || "$canon" == LIBRARY || "$canon" == NAME ]] \
            && continue
        [[ -n "${_silManifestBlocked[$canon]:-}" ]] && continue
        value="$(paramFileValue "$canon")"
        if [[ -n "$value" ]]; then
            printf '%s=%s\n' "$canon" "$value"
        elif [[ -n "${_silParamDefault[$canon]:-}" && -n "${_silParamClearable[$canon]:-}" ]]; then
            ## A cleared default, so a retry doesn't bring it back
            printf '%s=\n' "$canon"
        fi
    done
    return 0
}

#######################################
# Record one URI's outcome in the logs. Failures are appended to the
# error log at once (logFailure).
# Globals:
#   _silLastOutcome, _silLastDetail, _silLastHash, _silLastHints,
#   _silNameUsedSet, _silNameUsed, _silNameUsedLong
# Arguments:
#   $1 - The URI, as written in the manifest
#######################################
function logOutcome {
    [[ -n "$_silErrLog" ]] || return 0
    local uri="$1" entry="$1"
    logRow "$_silLastOutcome" "$_silLastHash" "$uri"
    isSuccessTag "$_silLastOutcome" && return 0

    ## A NAME is for one image (REQ-16), so it is written with the URI it
    ## was for, rather than with the settings. One too long is kept too
    if (( _silNameUsedSet )); then
        entry="NAME=$_silNameUsed"$'\n'"$uri"
    elif [[ -n "$_silNameUsedLong" ]]; then
        entry="NAME=$_silNameUsedLong"$'\n'"$uri"
    fi
    logFailure "$entry" "$_silLastOutcome" "$_silLastDetail" "$_silLastHints" ""
}

#######################################
# Add a row to the load report, eg for each track of an album folder.
# Globals:
#   Updates _silLogRows
# Arguments:
#   $1 - Outcome tag
#   $2 - Hash (optional)
#   $3 - The URI, file or folder
#######################################
function logRow {
    [[ -n "$_silErrLog" ]] || return 0
    logErrBegin
    _silLogRows+=("$1$_silSep${2:0:12}$_silSep$3")
}

#######################################
# Write a failure to the error log at once, preceded by any settings that
# changed since the last failure written, and keep it for logFinish to
# regroup.
# Globals:
#   Updates _silErrWritten, _silErrRows, _silErrSettings, _silErrDetails,
#   _silErrHints, _silErrKeep
# Arguments:
#   $1 - The lines a retry needs, eg the URI, or NAME then the URI
#   $2 - Outcome tag
#   $3 - Its detail
#   $4 - Parameters to change for it to load (optional)
#   $5 - 1 to keep the detail with it when regrouped, as for a measured
#        limit (_silMetricTags); optional
#######################################
function logFailure {
    [[ -n "$_silErrLog" ]] || return 0
    local settings
    logErrBegin
    settings="$(logSettings)"
    _silErrRows+=("$2$_silSep$1")
    _silErrSettings+=("$settings")
    _silErrDetails+=("$3")
    _silErrHints+=("${4:-}")
    _silErrKeep+=("${5:-}")
    {
        logSettingsChanged "$settings"
        logComment "$2: $3"
        printf '%s\n\n' "$1"
    } >> "$_silErrLog"
}

#######################################
# List a title too long to be given to an image (REQ-16), for the user to
# shorten. It is added to the error log at once as comments, in case the run
# is interrupted, and kept for logErrGrouped. A later one for the same image
# replaces it. Does nothing if no manifest is being logged.
# Globals:
#   _silErrLog; updates _silTitleHashes, _silTitleLibs, _silTitles,
#   _silTitleOthers, _silTitleAt
# Arguments:
#   $1 - Image hash
#   $2 - Its library
#   $3 - The title
#   $4 - The title the image has instead; empty if none
#######################################
function logLongTitle {
    [[ -n "$_silErrLog" ]] || return 0
    local at="${_silTitleAt[$1 $2]:-${#_silTitles[@]}}"
    logErrBegin
    _silTitleAt[$1 $2]="$at"
    _silTitleHashes[at]="$1"
    _silTitleLibs[at]="$2"
    _silTitles[at]="$3"
    _silTitleOthers[at]="$4"
    {
        logComment "Title too long, so not given. Library: $2"
        printf '# NAME=%s\n# %s\n\n' "$3" "$1"
    } >> "$_silErrLog"
}

#######################################
# Write the block of titles too long to be given (logLongTitle), each before
# its image's hash, to be shortened and run (REQ-08). Those for images of
# another library (COPY, MOVE) come last, as comments, as a manifest has
# only one library.
# Globals:
#   SIL_LIBRARY, _silTitleHashes, _silTitleLibs, _silTitles, _silTitleOthers
# Arguments:
#   $1 - The library the error log is for; empty if none
# Outputs:
#   Manifest lines and comments to STDOUT
#######################################
function logLongTitles {
    local i pass lib title lead
    ## Read once here, not in each $(nameOf)
    [[ -z "${SIL_LIBRARY:-}" ]] || namesLoad
    printf '# %s\n' "Titles too long: SIL allows at most 200 characters in a title, an" \
        "accented letter counting as two. These files were loaded without the" \
        "title given. Shorten each title before running this file"
    printf '\n'
    for pass in own other; do
        for i in "${!_silTitles[@]}"; do
            lib="${_silTitleLibs[i]}"
            title="${_silTitleOthers[i]}"
            lead=""
            if [[ "$lib" == "$1" ]]; then
                [[ "$pass" == own ]] || continue
            else
                [[ "$pass" == other ]] || continue
                lead="# "
                logComment "In another library, so to be run in a manifest of its own, with:"
                printf '# LIBRARY=%s\n' "$lib"
            fi
            ## A later line may have named it since
            [[ "$lib" != "${SIL_LIBRARY:-}" ]] || title="$(nameOf "${_silTitleHashes[i]}")"
            [[ -z "$title" ]] || logComment "Its title now: $title"
            printf '%sNAME=%s\n%s%s\n\n' "$lead" "${_silTitles[i]}" "$lead" "${_silTitleHashes[i]}"
        done
    done
}

#######################################
# Log a manifest line that needed an answer it wasn't asked for
# (HEADLESS), as a NEEDSANSWER failure, so the error log retries it.
# Other failures are only passed on.
# Globals:
#   Sets _silNameUsedSet, _silNameUsedLong (no NAME goes with the line)
# Arguments:
#   $1 - Status of what failed: 2 if not asked, as askYesNo
#   $2 - The manifest line, eg LINK=A -> B
#   $3 - Explanation
# Returns:
#   1, as something failed
#######################################
function logUnanswered {
    (( $1 == 2 )) || return 1
    _silNameUsedSet=0
    _silNameUsedLong=""
    _silLastHash=""
    reportOutcome NEEDSANSWER "$3"
    logOutcome "$2"
    return 1
}

#######################################
# Write the settings of a failure that differ from those already written
# to the error log, and note them as written. A clearable setting already
# written but no longer set is written with no value, clearing it on retry.
# Any other line ends a COPY or MOVE block, so its line (last in the
# settings) is written again after any other.
# Globals:
#   _silParamClearable; updates _silErrWritten
# Arguments:
#   $1 - Settings, as from logSettings
# Outputs:
#   CANON=value lines to STDOUT
#######################################
function logSettingsChanged {
    local line canon written=0
    for canon in $(printf '%s\n' "${!_silParamClearable[@]}" | sort); do
        [[ -n "${_silErrWritten[$canon]:-}" ]] || continue
        grep -q "^$canon=" <<< "$1" && continue
        printf '%s=\n' "$canon"
        unset "_silErrWritten[$canon]"
        written=1
    done
    while IFS= read -r line; do
        [[ -n "$line" ]] || continue
        canon="${line%%=*}"
        if [[ -n "${_silErrWritten[$canon]+x}" && "${_silErrWritten[$canon]}" == "${line#*=}" ]]; then
            if [[ "$canon" != COPY && "$canon" != MOVE ]] || (( ! written )); then
                continue
            fi
        fi
        printf '%s\n' "$line"
        _silErrWritten[$canon]="${line#*=}"
        written=1
    done <<< "$1"
}

#######################################
# Rewrite the error log with failures grouped under one comment per
# reason. Settings of the first failure come first, with TAG and the
# other image settings in a block of their own; after that, settings are
# written only where they change before a URI, including TAG= and UNTAG=
# where one is cleared. Failures from before a setting was first set stay
# before it: failures are grouped in runs, starting a new run wherever a
# setting is first set; reasons can appear once in each run. A failure
# to a measured limit (_silMetricTags) is set apart by a blank line, and
# keeps its own detail as a comment just before its URI, after any
# settings, as does an album folder's (_silErrKeep). Advice on what to
# change for those to load (reloadAdvice) comes before the failures. Any
# titles too long (logLongTitles) come just after LIBRARY, before settings
# that would act on their images; there may be no failures but these.
# Globals:
#   _silErrLog, _silErrRows, _silErrSettings, _silErrDetails,
#   _silErrHints, _silErrKeep, _silParamScope, _silMetricTags, _silOutcomeMeaning,
#   _silTitles; resets _silErrWritten
# Outputs:
#   The error log file
#######################################
function logErrGrouped {
    local i j start end tag uri line library=""
    local -a image=() other=() tags=()
    local -A seen=()
    _silErrWritten=()

    while IFS= read -r line; do
        [[ -n "$line" ]] || continue
        if [[ "${_silParamScope[${line%%=*}]:-}" != image ]]; then
            other+=("$line")
        elif [[ "$line" == TAG=* ]]; then
            image=("$line" "${image[@]}")
        else
            image+=("$line")
        fi
    done <<< "${_silErrSettings[0]-LIBRARY=${SIL_LIBRARY:-}}"

    {
        logErrHeader
        if (( ${#_silTitles[@]} )); then
            ## First, if set at all (logSettings)
            if [[ "${other[0]:-}" == LIBRARY=?* ]]; then
                library="${other[0]#*=}"
                _silErrWritten[LIBRARY]="$library"
                printf 'LIBRARY=%s\n\n' "$library"
                other=("${other[@]:1}")
            fi
            logLongTitles "$library"
        fi
        for line in "${other[@]}" "" "${image[@]}"; do
            [[ -n "$line" ]] && _silErrWritten[${line%%=*}]="${line#*=}"
            printf '%s\n' "$line"
        done
        (( ${#image[@]} )) && printf '\n'
        line="$(reloadAdvice ${_silErrHints[@]+"${_silErrHints[@]}"})"
        ## Each line of the advice fits in a comment as is
        [[ -n "$line" ]] && printf '# %s\n\n' "${line//$'\n'/$'\n'# }"

        start=0
        while (( start < ${#_silErrRows[@]} )); do
            ## End the run where a failure has a setting the one before lacked
            end=$(( start + 1 ))
            while (( end < ${#_silErrRows[@]} )); do
                while IFS= read -r line; do
                    [[ -n "$line" ]] || continue
                    grep -q "^${line%%=*}=" <<< "${_silErrSettings[end - 1]}" || break 2
                done <<< "${_silErrSettings[end]}"
                end=$(( end + 1 ))
            done

            tags=()
            seen=()
            for (( i = start; i < end; i++ )); do
                tag="${_silErrRows[i]%%"$_silSep"*}"
                [[ -n "${seen[$tag]:-}" ]] || tags+=("$tag")
                seen[$tag]=1
            done
            for tag in "${tags[@]}"; do
                logComment "$tag: ${_silOutcomeMeaning[$tag]:-}"
                for (( j = start; j < end; j++ )); do
                    [[ "${_silErrRows[j]%%"$_silSep"*}" == "$tag" ]] || continue
                    uri="${_silErrRows[j]#*"$_silSep"}"
                    if [[ -n "${_silMetricTags[$tag]:-}${_silErrKeep[j]:-}" && -n "${_silErrDetails[j]:-}" ]]; then
                        printf '\n'
                        logSettingsChanged "${_silErrSettings[j]}"
                        logComment "${_silErrDetails[j]}"
                    else
                        logSettingsChanged "${_silErrSettings[j]}"
                    fi
                    printf '%s\n' "$uri"
                done
                printf '\n'
            done
            start=$end
        done
    } > "$_silErrLog"
}

#######################################
# Escape text for a markdown table cell.
# Arguments:
#   $1 - Text
# Outputs:
#   Escaped text to STDOUT
#######################################
function mdCell {
    local s="${1//\\/\\\\}"
    printf '%s' "${s//|/\\|}"
}

#######################################
# Write a legend of the outcome tags used in a set of rows, in order of
# first appearance.
# Arguments:
#   $1 - 'success' or 'failure': which tags to include
#   $@ - Rows, as from _silLogRows
# Outputs:
#   Markdown bullets to STDOUT
#######################################
function logLegend {
    local which="$1" row tag
    local -A seen=()
    shift
    for row in "$@"; do
        tag="${row%%"$_silSep"*}"
        [[ -n "${seen[$tag]:-}" ]] && continue
        if isSuccessTag "$tag"; then
            [[ "$which" == success ]] || continue
        else
            [[ "$which" == failure ]] || continue
        fi
        seen[$tag]=1
        printf -- '- **%s** - %s\n' "$tag" "${_silOutcomeMeaning[$tag]:-}"
    done
}

#######################################
# Finish the logs of a manifest that SIL is halting part way through, eg
# when the user declines a LINK, so the results so far aren't lost. Run by
# msgError (_silHaltHook).
# Globals:
#   Sets _silLogHaltNote, _silLogHaltText
# Arguments:
#   $1 - The message SIL is halting with; its first line is the reason
# Outputs:
#   As logFinish
#######################################
function logHalted {
    _silLogHaltText="$1"
    _silLogHaltNote="${1%%$'\n'*}"
    _silLogHaltNote="${_silLogHaltNote#\[!\] }"
    logFinish
}

#######################################
# Finish the logs: write the markdown report, regroup the error log by
# reason, with any titles too long, and report both paths. Both note if the
# run halted part way.
# Globals:
#   _silMdLog, _silErrLog, _silLogName, _silLogRows, _silLogHaltNote,
#   _silLogRest, _silTitles
# Outputs:
#   The report file; log paths to STDERR
#######################################
function logFinish {
    [[ -n "$_silMdLog" ]] || return 0
    local row tag hash uri nFailed=0 nTitles="${#_silTitles[@]}"
    logErrBegin
    for row in "${_silLogRows[@]}"; do
        isSuccessTag "${row%%"$_silSep"*}" || nFailed=$(( nFailed + 1 ))
    done

    {
        printf '# Load report for %s\n\n' "$_silLogName"
        # shellcheck disable=SC2016  # Backticks are markdown, not expansion
        printf 'Run %s into `%s`\n\n' "$(date '+%Y-%m-%d %H:%M')" "$SIL_LIBRARY"
        if [[ -n "$_silLogHaltNote" ]]; then
            printf '**Stopped early; the rest of the manifest did not run:** %s\n\n' \
                "$_silLogHaltNote"
        fi
        [[ -z "$_silLogRest" ]] || printf '%s\n\n' "$_silLogRest"
        if (( ${#_silLogRows[@]} > nFailed )); then
            logLegend success "${_silLogRows[@]}"
            printf '\n| Status | Hash | URI |\n| --- | --- | --- |\n'
            for row in "${_silLogRows[@]}"; do
                IFS="$_silSep" read -r tag hash uri <<< "$row"
                isSuccessTag "$tag" || continue
                printf '| %s | %s | %s |\n' "$tag" "$hash" "$(mdCell "$uri")"
            done
        else
            printf 'No images were added.\n'
        fi
        if (( nFailed )); then
            printf '\n# Failed image download\n\n'
            logLegend failure "${_silLogRows[@]}"
            printf '\n| Reason | URI |\n| --- | --- |\n'
            for row in "${_silLogRows[@]}"; do
                IFS="$_silSep" read -r tag hash uri <<< "$row"
                isSuccessTag "$tag" && continue
                printf '| %s | %s |\n' "$tag" "$(mdCell "$uri")"
            done
        fi
    } > "$_silMdLog"

    msgInfo "Report: $_silMdLog"
    if (( nFailed && nTitles )); then
        logErrGrouped
        msgInfo "Failures, ready to retry, and titles too long ($nTitles), to shorten: $(ansiStart "$FgRed")$_silErrLog"
    elif (( nTitles )); then
        logErrGrouped
        msgInfo "Titles too long ($nTitles), to shorten and run: $(ansiStart "$FgRed")$_silErrLog"
    elif (( nFailed )); then
        logErrGrouped
        msgInfo "Failures, ready to retry: $(ansiStart "$FgRed")$_silErrLog"
    else
        printf '# No failures\n' >> "$_silErrLog"
    fi
    if [[ -n "$_silLogHaltNote" ]]; then
        {
            printf '\n# Stopped early; the rest of the manifest did not run\n'
            ## Its other lines, unindented, as logComment indents them
            logComment "Stopped: $(while IFS= read -r line; do
                printf '%s\n' "${line#"${line%%[! ]*}"}"
            done <<< "${_silLogHaltText#\[!\] }")"
        } >> "$_silErrLog"
    fi
}
