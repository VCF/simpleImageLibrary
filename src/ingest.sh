## Adding images: the per-URI pipeline and outcome reporting (REQ-08)

srcLib "fetch"
srcLib "shrink"
srcLib "tags"
srcLib "replace"
srcLib "report"

## Successful outcome tags, in reporting order; anything else is a failure
declare -ga _silSuccessTags=(ADDED SHRINK UPGRADED REFETCHED DUPE FOUND REMOVED COPIED MOVED)

## Outcome tag -> count, for the run summary
declare -gA _silOutcomes=()

## Set by ingestFile: outcome tag, explanation, and image hash
declare -g _silOutcome="" _silOutcomeDetail="" _silOutcomeHash=""

## Set by ingestFile: hashes of the stored images with a similar fingerprint, if
## none was confirmed as the same picture (confirmMatch), so that applyTags gives
## them and the new image DUPETAG, and recordDoubts pairs them with it; and the
## fingerprint bits by which each differs, in the same order
declare -ga _silDupeRejected=() _silDupeRejectedBits=()

## Set by ingestURI: 1 if the URI's file may be given an automatic name
## (REQ-17): newly stored (ADDED or SHRINK), or REFETCHED with no name
declare -g _silAutoNameDue=0

## Set by reportOutcome: the most recent URI's outcome, for manifest logs
declare -g _silLastOutcome="" _silLastDetail="" _silLastHash=""

## Set by reportOutcome: the parameters to change for the most recent
## URI to load (_silFailHints), and for any failure this run, as keys
declare -g _silLastHints=""
declare -gA _silRunHints=()

## Reload advice for each parameter a failed check names (UI-04), in the
## order it is given
declare -ga _silHintOrder=(SHRINK MAXEDGE MAXVIDEDGE SHRINKVID SHRINKMINPSNR
    SHRINKVIDPSNR SHRINKMINQUAL REFETCHPSNR)
declare -gA _silHintText=(
    [SHRINK]="Increase SHRINK (target file size)"
    [MAXEDGE]="Increase MAXEDGE (most pixels allowed along the longest edge)"
    [MAXVIDEDGE]="Increase MAXVIDEDGE (as MAXEDGE, for animations and videos)"
    [SHRINKVID]="Increase SHRINKVID (animation quality: LOW, MEDIUM, HIGH)"
    [SHRINKMINPSNR]="Decrease SHRINKMINPSNR (similarity between original image and altered one)"
    [SHRINKVIDPSNR]="Decrease SHRINKVIDPSNR (similarity of altered animation to original)"
    [SHRINKMINQUAL]="Decrease SHRINKMINQUAL (overall image quality measure)"
    [REFETCHPSNR]="Decrease REFETCHPSNR (how closely a fetched file must match)"
)

#######################################
# Advice on which parameters to change to load images that failed a
# check (UI-04), given once for all of them.
# Globals:
#   _silHintOrder, _silHintText
# Arguments:
#   $@ - Parameters named by the failures, in any order, repeats allowed
# Outputs:
#   The advice lines to STDOUT; nothing if no parameters are given
#######################################
function reloadAdvice {
    local p named=" $* "
    ## Not ${*// /}, which removes spaces from each argument and then
    ## joins them with spaces, so two empty ones give " "
    [[ -n "${named// /}" ]] || return 0
    printf 'To reload failed images, try one or more of:\n'
    for p in "${_silHintOrder[@]}"; do
        [[ "$named" == *" $p "* ]] && printf '  * %s\n' "${_silHintText[$p]}"
    done
    return 0
}

#######################################
# Test whether an outcome tag is a success.
# Arguments:
#   $1 - Outcome tag
# Returns:
#   0 if a success, 1 if a failure
#######################################
function isSuccessTag {
    local tag
    for tag in "${_silSuccessTags[@]}"; do
        [[ "$1" == "$tag" ]] && return 0
    done
    return 1
}

#######################################
# Count and report the outcome for a URI.
# Globals:
#   _silOutcomes, _silRunHints; sets _silLastOutcome, _silLastDetail,
#   _silLastHash, _silLastHints; clears _silFailHints
# Arguments:
#   $1 - Outcome tag (REQ-08), eg ADDED or NOTFOUND
#   $2 - Explanation (optional); later lines are indented under the first
#   $3 - Hash of the resulting image (optional)
# Outputs:
#   The outcome to STDERR: msgInfo for success, msgWarn for failure
#######################################
function reportOutcome {
    local p
    _silLastOutcome="$1"
    _silLastDetail="${2:-}"
    _silLastHash="${3:-}"
    _silLastHints=""
    _silOutcomes[$1]=$(( ${_silOutcomes[$1]:-0} + 1 ))
    if isSuccessTag "$1"; then
        msgInfo "  [$1]${2:+ $2}"
    else
        _silLastHints="$_silFailHints"
        for p in $_silFailHints; do
            _silRunHints[$p]=1
        done
        msgWarn "  [!] [$1]${2:+ ${2//$'\n'/$'\n'        }}"
    fi
    _silFailHints=""
}

#######################################
# Change the reported outcome of the URI being processed, as something
# after it failed (eg NEEDSANSWER, when the NAME of a DUPE needed an
# answer). The earlier outcome is no longer counted.
# Globals:
#   _silLastOutcome, _silLastHash; updates _silOutcomes
# Arguments:
#   $1 - The new outcome tag
#   $2 - Explanation
# Outputs:
#   The new outcome to STDERR
#######################################
function reviseOutcome {
    local was="$_silLastOutcome"
    if [[ -n "$was" && -n "${_silOutcomes[$was]:-}" ]]; then
        _silOutcomes[$was]=$(( _silOutcomes[$was] - 1 ))
        (( _silOutcomes[$was] )) || unset '_silOutcomes[$was]'
    fi
    reportOutcome "$1" "$2" "$_silLastHash"
}

#######################################
# Set the outcome of ingestFile.
# Globals:
#   Sets _silOutcome, _silOutcomeDetail
# Arguments:
#   $1 - Outcome tag
#   $2 - Explanation
# Returns:
#   0 for a success tag, 1 for a failure
#######################################
function setOutcome {
    _silOutcome="$1"
    _silOutcomeDetail="$2"
    isSuccessTag "$1"
}

#######################################
# Add a recovered file to the library (REQ-05, REQ-07): check it is a
# supported image, resize and shrink it, then store it, or match it to a similar
# stored image showing the same picture (confirmMatch), which KEEPLARGER may
# replace with it. Given an image to
# replace (REFETCH of a hash), the file must first show the same picture
# as that image (refetchMatches; NOMATCH otherwise). It is then shrunk as
# now set, held to the same SHRINK checks as any new image, as a changed
# SHRINK is the usual reason to refetch, and replaces the stored image
# whatever its dimensions, unless identical to it. Given instead the images
# that record its source (REFETCH of a URL or path), the file replaces the
# closest that shows the same picture (refetchClosest) in the same way; if
# none does, it is added as any other. Temporary files made here are
# removed; the input file is left for the caller.
# Globals:
#   SIL_THRESHOLD, SIL_DUPEPSNR, SIL_KEEPLARGER; sets _silOutcome, _silOutcomeDetail,
#   _silOutcomeHash, and _silDupeRejected and _silDupeRejectedBits (cleared
#   here, set by confirmMatch)
# Arguments:
#   $1 - Recovered file (in the library's temp folder, no suffix)
#   $2 - The URI it came from, for the record of any replacement
#   $3 - Hash of the stored image it should replace (optional)
#   $4 - Hashes of stored images it may replace, newest first, separated by
#        whitespace (optional; refetchCandidates)
# Returns:
#   0 if added or matched, 1 on failure
#######################################
function ingestFile {
    local file="$1" source="$2" replace="${3:-}" candidates="${4:-}"
    local format rc kept fp match hash mime psnr bits
    _silOutcomeHash=""
    _silFailHints=""
    _silDupeRejected=()
    _silDupeRejectedBits=()

    msgStatus "  Checking image"
    format="$(imageFormat "$file")"
    rc=$?
    mime="$(file -b --mime-type -- "$file" 2> /dev/null)"
    case "$rc:$mime" in
        0:*) ;;
        2:audio/*) setOutcome BADIMAGE "Damaged audio, with no readable audio stream ($mime)"; return ;;
        3:audio/*) setOutcome UNSUPPORTED "$format is not supported"; return ;;
        2:*) setOutcome BADIMAGE "Damaged $format image"; return ;;
        3:*) setOutcome UNSUPPORTED "$format images are not supported"; return ;;
        *)
            setOutcome NOTIMAGE "Not an image or audio${mime:+ ($mime)}"
            return
            ;;
    esac
    if isAudioFormat "$format"; then
        ingestAudio "$file" "$format" "$source" "$replace" "$candidates"
        return
    fi

    if [[ -n "$replace" ]]; then
        msgStatus "  Comparing with the stored image"
        if ! refetchMatches "$file" "$replace" psnr; then
            setOutcome NOMATCH "No longer matches ${replace:0:12} ($psnr); left unchanged"
            return
        fi
    elif [[ -n "$candidates" ]]; then
        msgStatus "  Comparing with the stored image"
        refetchClosest "$file" "$candidates" replace psnr || true
    fi

    if ! shrinkImage "$file" kept; then
        setOutcome SHRINKFAIL "$_silShrinkFailDetail"
        return
    fi
    msgStatus "  Fingerprinting"
    if ! fp="$(imageFingerprint "$kept")"; then
        [[ "$kept" != "$file" ]] && rm -f -- "$kept"
        setOutcome BADIMAGE "Could not be fingerprinted"
        return
    fi

    msgStatus "  Comparing with library"
    if [[ -n "$replace" ]]; then
        _silOutcomeHash="$replace"
        setOutcome DUPE "${replace:0:12} - unchanged"
        match="$(indexMatch "$fp" 0 | awk -v h="$replace" '$2 == h' | head -n 1)"
        refetchReplace "$kept" "$fp" "${match%% *}" "$source" "$psnr"
    elif match="$(indexMatch "$fp" "$SIL_THRESHOLD")" && [[ -n "$match" ]] \
        && confirmMatch "$file" "$kept" "$match" hash bits psnr; then
        _silOutcomeHash="$hash"
        setOutcome DUPE "${hash:0:12} - already in library (${psnr:+$psnr, }$(bitsDiffer "$bits"))"
        if flagIsSet KEEPLARGER; then
            keepLarger "$kept" "$fp" "$bits" "$source" "$psnr"
        fi
    elif storeImage "$kept" hash "$fp"; then
        _silOutcomeHash="$hash"
        if [[ "$kept" != "$file" ]]; then
            setOutcome SHRINK "${hash:0:12}${_silShrinkNote:+ - $_silShrinkNote}"
        else
            setOutcome ADDED "${hash:0:12}${_silShrinkNote:+ - $_silShrinkNote}"
        fi
    else
        setOutcome STOREFAIL "Could not write to the library"
    fi
    rc=$?
    [[ "$kept" != "$file" ]] && rm -f -- "$kept"
    return "$rc"
}

#######################################
# Add a recovered audio file to the library (AUD-02): stored as it is,
# under its ID, or a DUPE of the stored file with that ID. A track of an
# album folder (_silAlbumOn, AUD-04) is first given its cover and CD mark
# (albumPrepare); a DUPE stored without the mark is left without it, with a
# warning (albumWarnUnmarked). Given a stored
# file to replace (REFETCH of an ID), the fetched file must have the same
# ID (NOMATCH otherwise). It is given the CD mark and art of a stored CD
# track, or those of the album folder being loaded (albumCarry), as the
# original may lack them; if its bytes then differ (eg new tags) it replaces
# the stored file (refetchAudio), and if not it is REFETCHED with nothing
# changed. So too if the stored file with its ID is one that records its
# source (REFETCH of a URL or path).
# Globals:
#   _silAlbumOn, _silAlbumFail; sets _silOutcome, _silOutcomeDetail,
#   _silOutcomeHash
# Arguments:
#   $1 - Recovered file
#   $2 - Its format, as from audioFormat
#   $3 - The URI it came from
#   $4 - ID of the stored audio it should replace (optional)
#   $5 - Hashes of stored files it may replace, separated by whitespace
#        (optional; refetchCandidates)
# Returns:
#   0 if added or matched, 1 on failure
#######################################
function ingestAudio {
    local file="$1" format="$2" source="$3" replace="${4:-}" id stored
    msgStatus "  Identifying audio"
    if ! id="$(audioId "$file" "$format")"; then
        setOutcome BADIMAGE "Damaged $format audio: no audio ID could be computed"
        return
    fi
    [[ -z "$replace" && " ${5//$'\n'/ } " == *" $id "* ]] && replace="$id"
    if [[ -n "$replace" ]]; then
        if [[ "$id" != "$replace" ]]; then
            setOutcome NOMATCH "No longer the same audio as ${replace:0:12} (its ID is now ${id:0:12}); left unchanged"
            return
        fi
        _silOutcomeHash="$id"
        stored="$(findStoredImage "$id")"
        ## Here, not at the top of this file, as album.sh loads this one
        srcLib "album"
        if ! albumCarry "$file" "$format" "$id" "$stored"; then
            setOutcome STOREFAIL "${_silAlbumFail:-Its CD mark or cover art could not be kept}; ${id:0:12} left unchanged"
            return
        fi
        if cmp -s -- "$file" "$stored"; then
            setOutcome REFETCHED "${id:0:12} - same file as before"
        else
            refetchAudio "$file" "$format" "$stored" "$source" || return
        fi
        ## Left as it was, in another container. Otherwise albumCarry has
        ## added the mark, or warned of another media tag
        [[ "$_silOutcome" != DUPE ]] || albumWarnUnmarked "$stored"
        return 0
    fi
    if stored="$(findStoredImage "$id")"; then
        _silOutcomeHash="$id"
        setOutcome DUPE "${id:0:12} - already in library (same audio ID)"
        albumWarnUnmarked "$stored"
    elif (( ${_silAlbumOn:-0} )) && ! albumPrepare "$file" "$format" "$id"; then
        setOutcome STOREFAIL "$_silAlbumFail"
    elif storeImage "$file" id; then
        _silOutcomeHash="$id"
        setOutcome ADDED "${id:0:12}"
    else
        setOutcome STOREFAIL "Could not write to the library"
    fi
}

#######################################
# While an album folder is loaded, warn that a track already stored, and
# not replaced (DUPE), has no CD mark (AUD-04).
# Globals:
#   _silAlbumOn
# Arguments:
#   $1 - The stored track
# Outputs:
#   The warning to STDERR
#######################################
function albumWarnUnmarked {
    (( ${_silAlbumOn:-0} )) || return 0
    isCdMedia "$(audioMedia "$1")" \
        || msgWarn "  [!] Stored before without the CD mark, and left without it: it stays shared through git"
}

#######################################
# Choose which of the stored images with a similar fingerprint a file is a
# duplicate of (REQ-05, "Confirming a match"): the closest that shows the
# same picture, by PSNR, as unrelated pictures can share a fingerprint. A
# stored file identical to the one to be stored is chosen uncompared, as is
# the closest if DUPEPSNR is 0.
# Globals:
#   SIL_DUPEPSNR; sets _silDupeRejected to every candidate if none is chosen,
#   for DUPETAG and pairs, and _silDupeRejectedBits to their differing bits
# Arguments:
#   $1 - The file as fetched, which is compared
#   $2 - The file as it would be stored (after any shrinking)
#   $3 - The candidates, as '<differing bits> <hash>' lines, closest first
#        (indexMatch)
#   $4 - Name of the variable to receive the hash chosen
#   $5 - Name of the variable to receive its differing bits
#   $6 - Name of the variable to receive how closely it matched, eg
#        'PSNR 31.2 dB' or 'identical'; empty if it wasn't compared
# Outputs:
#   To STDERR, a warning for each candidate that can't be compared, and if
#   none is chosen, a note for each that shows another picture
# Returns:
#   0 if one is chosen; 1 if none is, with no variable set
#######################################
function confirmMatch {
    local _file="$1" _matches="$3" _line="" _own _bits _hash _how _rc
    local -a _lines _notes=() _rejected=() _rejectedBits=()
    if [[ ! "${SIL_DUPEPSNR:-0}" =~ [1-9] ]]; then
        _line="${_matches%%$'\n'*}"
    elif _own="$(fileHash "$2")"; then
        _line="$(awk -v h="$_own" '$2 == h { print; exit }' <<< "$_matches")"
    fi
    if [[ -n "$_line" ]]; then
        printf -v "$4" '%s' "${_line#* }"
        printf -v "$5" '%s' "${_line%% *}"
        printf -v "$6" '%s' ""
        return 0
    fi

    msgStatus "  Comparing with similar images"
    mapfile -t _lines <<< "$_matches"
    for _line in "${_lines[@]}"; do
        _bits="${_line%% *}"
        _hash="${_line#* }"
        _rc=0
        comparePicture "$_file" "$_hash" DUPEPSNR _how || _rc=$?
        case "$_rc" in
            0)
                printf -v "$4" '%s' "$_hash"
                printf -v "$5" '%s' "$_bits"
                printf -v "$6" '%s' "$_how"
                return 0
                ;;
            1) _notes+=("  [i] Not a duplicate of ${_hash:0:12}: similar fingerprint ($(bitsDiffer "$_bits")), but another picture ($_how)") ;;
            *) msgWarn "  [!] Could not compare with ${_hash:0:12}, which has a similar fingerprint ($(bitsDiffer "$_bits")); not treated as a duplicate of it" ;;
        esac
        _rejected+=("$_hash")
        _rejectedBits+=("$_bits")
    done
    for _line in "${_notes[@]}"; do
        msgNote "$_line"
    done
    _silDupeRejected=("${_rejected[@]}")
    _silDupeRejectedBits=("${_rejectedBits[@]}")
    return 1
}

#######################################
# Record a newly stored image as a pair (REQ-20) with each stored image it
# was stored despite resembling (confirmMatch), scored by fingerprint, as that
# is all that matched. One whose file is missing is passed over, as CHECK would
# report its pair.
# Globals:
#   _silDupeRejected, _silDupeRejectedBits
# Arguments:
#   $1 - Hash of the new image
# Outputs:
#   A warning to STDERR if the pairs can't be recorded
# Returns:
#   0 always, as the load goes on without them
#######################################
function recordDoubts {
    local i
    local -a lines=()
    for i in "${!_silDupeRejected[@]}"; do
        findStoredImage "${_silDupeRejected[i]}" > /dev/null || continue
        lines+=("${_silDupeRejected[i]} ${_silDupeRejectedBits[i]}")
    done
    (( ${#lines[@]} )) || return 0
    printf '%s\n' "${lines[@]}" \
        | LC_ALL=C awk -v new="$1" '{ printf "%s %s FINGERPRINT %.1f\n", new, $1, (256 - $2) * 100 / 256 }' \
        | pairsAdd \
        || msgWarn "[!] Could not record similar images as pairs in $(pairsFile), or its line in .gitattributes"
    return 0
}

#######################################
# Compare a fetched file with a stored image, as PSNR (imagePsnr), against
# the lowest that counts as the same picture. The file is given as fetched,
# before any shrinking, as the stored image may itself be shrunk.
# Globals:
#   SIL_<NAME> of the parameter given
# Arguments:
#   $1 - The fetched file
#   $2 - Hash of the stored image
#   $3 - Parameter holding the lowest PSNR: DUPEPSNR or REFETCHPSNR
#   $4 - Name of the variable to receive the PSNR, eg 'PSNR 31.2 dB' or
#        'identical'; if it isn't the same picture, why
# Returns:
#   0 if the same picture, 1 if another, 2 if they could not be compared
#######################################
function comparePicture {
    local _cpStored _cpPsnr _cpMin="SIL_$3"
    _cpMin="${!_cpMin:-0}"
    if ! _cpStored="$(findStoredImage "$2")" || ! _cpPsnr="$(imagePsnr "$1" "$_cpStored")"; then
        printf -v "$4" '%s' "could not be compared"
        return 2
    fi
    if [[ "$_cpPsnr" == identical ]]; then
        printf -v "$4" '%s' identical
        return 0
    fi
    printf -v "$4" 'PSNR %s dB' "$_cpPsnr"
    awk -v p="$_cpPsnr" -v m="$_cpMin" 'BEGIN { exit !(p >= m) }' && return 0
    printf -v "$4" 'PSNR %s dB < %s %s' "$_cpPsnr" "$3" "$_cpMin"
    return 1
}

#######################################
# Test whether a fetched file is still the picture of the stored image it is
# to replace (REFETCH): its PSNR against that image (comparePicture)
# must be at least REFETCHPSNR.
# Globals:
#   SIL_REFETCHPSNR; sets _silFailHints on a PSNR mismatch
# Arguments:
#   $1 - The fetched file
#   $2 - Hash of the stored image
#   $3 - Name of the variable to receive the PSNR, eg 'PSNR 31.2 dB' or
#        'identical'; on a mismatch, why, for NOMATCH
# Returns:
#   0 if it matches, 1 otherwise
#######################################
function refetchMatches {
    local _rc=0
    comparePicture "$1" "$2" REFETCHPSNR "$3" || _rc=$?
    (( _rc != 1 )) || _silFailHints="REFETCHPSNR"
    return "$(( _rc > 0 ))"
}

#######################################
# List the stored files that a URL or local path may replace under REFETCH:
# those already recording that URL, or that full path, as a source. A
# file:<name> alone isn't enough, as many files can share a name.
# Arguments:
#   $1 - URI kind, from uriKind: url or path
#   $2 - The URL, or the local path (resolved against any base folder)
# Outputs:
#   One hash per line to STDOUT, newest first
#######################################
function refetchCandidates {
    if [[ "$1" == url ]]; then
        sourceHashes "$(sourcesFile)" "$2"
    else
        sourceHashes "$(localSourcesFile)" "$(localSourcePath "$2")"
    fi | tac
}

#######################################
# Choose which stored image a fetched file replaces, of those recording its
# source: the closest that still shows the same picture (refetchMatches),
# the newest of equals. Several can record one, eg a URL whose content has
# changed. Stored audio is passed over.
# Globals:
#   Clears _silFailHints, as no match is not a failure
# Arguments:
#   $1 - The fetched file
#   $2 - Hashes of the images, newest first, separated by whitespace
#   $3 - Name of the variable to receive the hash chosen
#   $4 - Name of the variable to receive how closely it matched, eg
#        'PSNR 31.2 dB' or 'identical'
# Returns:
#   0 if one matches; 1 if none does, with neither variable set
#######################################
function refetchClosest {
    local _rcHash _rcMatch _rcScore _rcBest=-1
    for _rcHash in $2; do
        isAudioFile "$(findStoredImage "$_rcHash")" && continue
        refetchMatches "$1" "$_rcHash" _rcMatch || continue
        ## Tenths of a dB, as imagePsnr gives one decimal place
        _rcScore=1000000
        if [[ "$_rcMatch" =~ ([0-9]+)\.([0-9]) ]]; then
            _rcScore=$(( 10#${BASH_REMATCH[1]}${BASH_REMATCH[2]} ))
        fi
        (( _rcScore > _rcBest )) || continue
        _rcBest="$_rcScore"
        printf -v "$3" '%s' "$_rcHash"
        printf -v "$4" '%s' "$_rcMatch"
    done
    _silFailHints=""
    (( _rcBest >= 0 ))
}

#######################################
# Find the stored image a URI already identifies, without downloading:
# a URL recorded as a source, or a local file identical to a stored
# image (same hash; a shrunk image differs from its original).
# Arguments:
#   $1 - URI kind, from uriKind: url or path
#   $2 - The URL, or the local path (resolved against any base folder)
# Outputs:
#   The image hash to STDOUT
# Returns:
#   0 if found, 1 otherwise
#######################################
function knownImage {
    local hash
    case "$1" in
        url)
            sourceLookup "$2"
            ;;
        path)
            [[ -f "$2" && -r "$2" ]] || return 1
            msgStatus "  Looking for the same file in the library"
        hash="$(fileHash "$2")" && findStoredImage "$hash" > /dev/null || return 1
            printf '%s\n' "$hash"
            ;;
        *)
            return 1
            ;;
    esac
}

#######################################
# Find the image that SOURCESTO names, to be given the sources of an image
# about to be removed.
# Globals:
#   SIL_SOURCESTO
# Arguments:
#   $1 - Hash of the image to be removed
#   $2 - Name of the variable to receive the full hash
# Outputs:
#   Why it can't be used, if so, to STDERR
# Returns:
#   0 if it names one other stored image, 1 otherwise
#######################################
function sourcesKeeper {
    local _path _full
    if [[ ! "$SIL_SOURCESTO" =~ ^[0-9A-Fa-f]{6,40}$ ]]; then
        msgWarn "[!] SOURCESTO needs a hash, or at least its first 6 characters: '$SIL_SOURCESTO'"
        return 1
    fi
    findStoredPrefix "$SIL_SOURCESTO" _path || return 1
    _full="${_path##*/}"
    _full="${_full%%.*}"
    if [[ "$_full" == "$1" ]]; then
        msgWarn "[!] SOURCESTO names the image to be removed"
        return 1
    fi
    printf -v "$2" '%s' "$_full"
}

#######################################
# Remove a stored image (REMOVE), first giving its sources to the image that
# SOURCESTO names, if set. If that can't be used, the image is kept.
# Globals:
#   SIL_SOURCESTO
# Arguments:
#   $1 - Image hash
# Outputs:
#   The outcome to STDERR
# Returns:
#   0 on success, 1 on failure
#######################################
function removeStored {
    local hash="$1" keeper="" note="" count
    if [[ -n "${SIL_SOURCESTO:-}" ]]; then
        if ! sourcesKeeper "$hash" keeper; then
            reportOutcome NOTREMOVED "${hash:0:12} kept, as SOURCESTO=$SIL_SOURCESTO isn't another stored image
Correct it, or to remove the image and forget its sources, leave SOURCESTO out" "$hash"
            return 1
        fi
        count="$(sourcesOf "$hash" | wc -l)"
        note=" - $(countOf "$count" source) given to ${keeper:0:12}"
    fi
    if removeImage "$hash" "$keeper"; then
        reportOutcome REMOVED "${hash:0:12}$note" "$hash"
        return 0
    fi
    reportOutcome STOREFAIL "Could not remove ${hash:0:12} from the library" "$hash"
    return 1
}

#######################################
# Act on a stored image that a URI identified: remove it (REMOVE), or
# report it FOUND and apply SIL_UNTAG then SIL_TAG, so that
# 'TAG=New UNTAG=*' replaces every tag with New.
# Globals:
#   SIL_REMOVE, SIL_SOURCESTO, SIL_TAG, SIL_UNTAG
# Arguments:
#   $1 - Image hash
#   $2 - How it was identified, for the FOUND report (optional)
# Outputs:
#   The outcome and changes to STDERR
# Returns:
#   0 on success, 1 on failure
#######################################
function updateStored {
    local hash="$1" rv=0
    if flagIsSet REMOVE; then
        removeStored "$hash"
        return
    fi
    reportOutcome FOUND "${hash:0:12}${2:+ - $2}" "$hash"
    applyUntags "$hash" || rv=1
    applyTags "$hash" || rv=1
    return "$rv"
}

#######################################
# List the sources a stored image can be fetched from again, newest first:
# its URLs, and the full paths of its local files. A path takes the place
# of its file:<name> source; one whose name isn't a source comes last. A
# file:<name> with no recorded path can't be fetched, so isn't listed.
# Arguments:
#   $1 - Image hash
# Outputs:
#   One URL or absolute path per line to STDOUT
#######################################
function refetchSources {
    local source i
    local -a paths
    mapfile -t paths < <(localSourcesOf "$1" | grep '^/' | tac)
    {
        while IFS= read -r source; do
            if [[ "$source" != file:* || "$source" == file://* ]]; then
                [[ "$(uriKind "$source")" == url ]] && printf '%s\n' "$source"
                continue
            fi
            for i in "${!paths[@]}"; do
                [[ "${paths[i]##*/}" == "${source#file:}" ]] || continue
                printf '%s\n' "${paths[i]}"
                unset 'paths[i]'
            done
        done < <(sourcesOf "$1" | tac)
        (( ! ${#paths[@]} )) || printf '%s\n' "${paths[@]}"
    } | awk '!seen[$0]++'
}

#######################################
# Give a REFETCHED file what a first load would (REQ-05, "Refetching"),
# keeping the metadata it has: SIL_TAG and the automatic tags beside its
# own tags, a date tag if it has none, and Untagged if left with no tags.
# An automatic name is left to processURI, as a NAME takes its place.
# Globals:
#   Sets _silAutoNameDue if it has no name
# Arguments:
#   $1 - Hash of the file, as now stored
# Outputs:
#   What was done, and problems, to STDERR
# Returns:
#   0 on success, 1 if a tag could not be applied
#######################################
function refetchedMetadata {
    local hash="$1" link rv=0
    [[ -n "$(nameOf "$hash")" ]] || _silAutoNameDue=1
    applyTags "$hash" new || rv=1
    dateIfUndated "$hash" || rv=1
    if ! hasUserTags "$hash" \
        && ! { link="$(tagLinkPath "$hash" "$_silUntaggedTag")" && [[ -L "$link" ]]; }; then
        if markUntagged "$hash"; then
            msgInfo "  Tagged: $_silUntaggedTag"
        else
            msgWarn "[!] Could not apply the $_silUntaggedTag tag"
            rv=1
        fi
    fi
    return "$rv"
}

#######################################
# Fetch a stored image again from its recorded sources, URLs or local
# files (refetchSources), and replace it with the result (REFETCH of a
# hash), with the SHRINK now in force.
# With more than one source, the person running SIL chooses, from a list
# newest first (askChoice), as a later source is likely the better copy.
# With no terminal to ask at, they are tried newest first until one can
# be fetched. The file must still show the same picture (refetchMatches;
# NOMATCH otherwise), as a site may now serve something else, or a local
# file have changed; it then replaces the image whatever its dimensions,
# keeping its tags, date and sources (refetchReplace). SIL_UNTAG is then
# applied, and SIL_TAG with what a first load would add
# (refetchedMetadata); SIL_TAG alone if the result was a DUPE.
# Globals:
#   SIL_REFETCHPSNR, SIL_TAG, SIL_UNTAG; sets _silFieldSource to the
#   source fetched
# Arguments:
#   $1 - Image hash
# Outputs:
#   Progress and the outcome to STDERR
# Returns:
#   0 on success, 1 on failure
#######################################
function refetchStored {
    local hash="$1" source tmp="" rv choice name
    local -a sources
    mapfile -t sources < <(refetchSources "$hash")
    if (( ! ${#sources[@]} )); then
        name="$(sourcesOf "$hash" | sed -n 's/^file://p' | tail -n 1)"
        [[ -z "$name" ]] || name="
Its local file '$name' was loaded without recording its full path.
Load that file again to record it, then REFETCH"
        reportOutcome NOSOURCE "${hash:0:12} has no URL or local path to fetch again; left unchanged$name" "$hash"
        return 1
    fi
    if (( ${#sources[@]} > 1 )); then
        if askChoice choice "Multiple sources available for REFETCH on hash ${hash:0:12}.
Please choose the source to fetch (shown newest to oldest):" "${sources[@]:0:26}"; then
            sources=("${sources[choice]}")
        else
            msgInfo "  ${#sources[@]} sources, and no terminal to choose at: trying newest first"
        fi
    fi
    for source in "${sources[@]}"; do
        msgInfo "  Refetching $source"
        fetchURI "$source" tmp && break
        msgWarn "  [!] $_silFetchReason: $_silFetchDetail"
        tmp=""
    done
    if [[ -z "$tmp" ]]; then
        reportOutcome "$_silFetchReason" "No source of ${hash:0:12} could be fetched; left unchanged" "$hash"
        return 1
    fi

    ingestFile "$tmp" "$source" "$hash"
    rv=$?
    rm -f -- "$tmp"
    reportOutcome "$_silOutcome" "$_silOutcomeDetail" "$_silOutcomeHash"
    (( rv == 0 )) || return 1
    rv=0
    _silFieldSource="$source"
    applyUntags "$_silOutcomeHash" || rv=1
    if [[ "$_silOutcome" == REFETCHED ]]; then
        refetchedMetadata "$_silOutcomeHash" || rv=1
    else
        applyTags "$_silOutcomeHash" || rv=1
    fi
    return "$rv"
}

#######################################
# Make sure the tools for adding images are installed.
# Returns:
#   0 if they are; halts (msgError) with install instructions otherwise
#######################################
function requireImageTools {
    requirePerlModule Unicode::Normalize perl "read accented letters in names and tags"
    requireTool identify imagemagick "inspect images"
    requireTool findimagedupes findimagedupes "fingerprint images"
    requireTool ffmpeg ffmpeg "fingerprint animations and videos"
}

#######################################
# Process one URI (REQ-03): a hash selects a stored image, which REFETCH
# fetches again from its sources (refetchStored); a URL already
# recorded as a source is a DUPE of its image, unless REFETCH; any other
# URL or local path is recovered and added, or with REFETCH may replace a
# stored file that records it (refetchCandidates). The URI is recorded as a source of
# the resulting image (REQ-05), with a local file's full path kept apart,
# out of git (localSourceAdd). A newly stored image gets today's date
# tag (TAG-02), and tags in SIL_TAG are applied; a newly stored image
# given none is tagged Untagged (TAG-03). A DUPE or its replacement
# (KEEPLARGER) keeps the tags already there, as does a REFETCHED file,
# which is also given what a first load would add (refetchedMetadata). The outcome is reported and
# counted.
# With REMOVE or UNTAG, the URI must identify an image already stored
# (knownImage), which is then removed or untagged; nothing is downloaded.
# A NAME waiting for the next image (nameNextSet) is taken by this one,
# and applied once it succeeds (applyName, REQ-16), with those on the lines
# after it for a hash in a manifest (namesBatchApply), or for a file of a media
# folder held until the folder's end (nameHold, REQ-18); without one, a newly
# stored image, or a REFETCHED one that has no name, is given its
# automatic name (applyAutoName, REQ-17). A title too long is listed for a
# manifest (logLongTitle, REQ-08), unless the file came with a folder and
# has kept a name it had, or failed and so keeps its NAME line. A tag
# whose fields were refused (TAG-04) makes the outcome BADTAGFIELD, though
# the image keeps its other tags.
# Globals:
#   SIL_TAG, SIL_UNTAG, SIL_REMOVE, SIL_SOURCESTO, SIL_THRESHOLD, SIL_DUPEPSNR, SIL_DUPETAG,
#   SIL_REFETCH, SIL_KEEPLARGER; _silNameNext, _silNameNextSet, _silNameHolding; _silTagFieldFault,
#   _silAutoNameDue, _silNameUsedLong, _silAlbumOn
# Arguments:
#   $1 - URI
#   $2 - Folder that relative paths are relative to (default: current
#        folder; a manifest's folder for manifests, REQ-06)
#   $3 - Optional manifest line number, shown before the URI as '[7]'
#   $4 - Optional place in a folder being loaded, shown as '(12/340)'
# Outputs:
#   Progress and the outcome to STDERR
# Returns:
#   0 on success, 1 on failure; halts (msgError) if needed tools are
#   missing
#######################################
function processURI {
    local rv=0 named
    ## With no library, ingestURI is never reached (sil.sh, parseManifest)
    namesLoad
    nameTake
    _silNameMode=ask
    _silLastOutcome=""
    _silLastHash=""
    _silTagFieldFault=""
    _silAutoNameDue=0
    ingestURI "$@" || rv=1
    if (( _silAutoNameDue && ! _silNameUsedSet )); then
        applyAutoName "$_silLastHash" || rv=1
    elif (( _silNameUsedSet )); then
        if flagIsSet REMOVE; then
            msgNote "[i] NAME ignored, as the image is removed"
        elif [[ -n "$_silLastHash" ]] && isSuccessTag "$_silLastOutcome"; then
            named=0
            if (( _silNameHolding )); then
                nameHold "$_silLastHash" || named=$?
            else
                applyName "$_silLastHash" "$_silNameMode" || named=$?
            fi
            if (( named == 2 )); then
                reviseOutcome NEEDSANSWER "$_silNameUnasked"
                rv=1
            elif (( named )); then
                rv=1
            fi
        fi
    fi
    ## After the name, which a stored image still takes. NEEDSANSWER, which
    ## a retry needs a terminal for, is kept rather than replaced
    if [[ -n "$_silTagFieldFault" ]] && isSuccessTag "$_silLastOutcome"; then
        reviseOutcome BADTAGFIELD "$_silTagFieldFault"
        rv=1
    fi
    if [[ -n "$_silNameUsedLong" && -n "$_silLastHash" ]] && ! flagIsSet REMOVE; then
        if [[ -n "${4:-}" ]] && (( ! _silAutoNameDue )) && nameOf "$_silLastHash" > /dev/null; then
            _silNameUsedLong=""
        elif isSuccessTag "$_silLastOutcome" || (( ${_silAlbumOn:-0} )); then
            ## A failed album track is retried by its folder, which can't
            ## take a NAME, so its title is listed too
            logLongTitle "$_silLastHash" "$SIL_LIBRARY" "$_silNameUsedLong" \
                "$(nameOf "$_silLastHash")"
        fi
    fi
    return "$rv"
}

#######################################
# Process one URI for processURI, which then applies any NAME. A hash,
# or its first 6 or more characters, selects a stored image.
# Globals:
#   As processURI; _silNameBatching; sets _silNameMode to 'set' for an image
#   selected by hash or newly stored, or 'batch' for a hash in a manifest
# Arguments:
#   As processURI
# Returns:
#   0 on success, 1 on failure
#######################################
function ingestURI {
    local uri="$1" base="${2:-}" lineNum="${3:-}"
    local kind path tmp hash stored rv isNew=0 fresh="" candidates=""
    msgInfo "${lineNum:+[$lineNum] }${4:+($4) }$uri"
    requireImageTools

    kind="$(uriKind "$uri" "$base")"
    path="$uri"
    # shellcheck disable=SC2088  # Matching a literal, unexpanded '~'
    [[ "$kind" == path && "$path" == "~/"* ]] && path="$HOME${path:1}"
    if [[ "$kind" == path && -n "$base" && "$path" != /* ]]; then
        path="$base/$path"
    fi
    ## For the source fields (TAG-06), which take a hash's recorded source
    ## instead, and need a local file's folder
    case "$kind" in
        hash) _silFieldSource="" ;;
        path) _silFieldSource="$(localSourcePath "$path")" ;;
        *)    _silFieldSource="$uri" ;;
    esac

    if [[ "$kind" == hash ]]; then
        if ! findStoredPrefix "$uri" stored; then
            reportOutcome NOHASH "No single image in the library has a hash starting ${uri,,}"
            return 1
        fi
        hash="${stored##*/}"
        hash="${hash%%.*}"
        _silNameMode="set"
        if flagIsSet REFETCH && ! flagIsSet REMOVE; then
            refetchStored "$hash"
        else
            (( ! _silNameBatching )) || _silNameMode="batch"
            updateStored "$hash"
        fi
        return
    fi

    if flagIsSet REMOVE || [[ -n "${SIL_UNTAG:-}" ]]; then
        if ! hash="$(knownImage "$kind" "$path")"; then
            reportOutcome NOTSTORED "Not a known source or stored file; REMOVE and UNTAG never download"
            return 1
        fi
        updateStored "$hash" "$([[ "$kind" == url ]] && echo "a known source" || echo "same file")"
        return
    fi

    ## A URL already recorded as a source is a DUPE, without downloading,
    ## unless REFETCH. Not for local files: they are recorded by name only
    if [[ "$kind" == url ]] && ! flagIsSet REFETCH && hash="$(sourceLookup "$uri")"; then
        reportOutcome DUPE "${hash:0:12} - known source, not downloaded (REFETCH to check)" "$hash"
        applyTags "$hash"
        return
    fi

    if ! fetchURI "$path" tmp; then
        reportOutcome "$_silFetchReason" "$_silFetchDetail"
        return 1
    fi

    flagIsSet REFETCH && candidates="$(refetchCandidates "$kind" "$path")"
    ingestFile "$tmp" "$uri" "" "$candidates"
    rv=$?
    rm -f -- "$tmp"
    reportOutcome "$_silOutcome" "$_silOutcomeDetail" "$_silOutcomeHash"
    (( rv == 0 )) || return 1

    sourceAdd "$_silOutcomeHash" "$uri" \
        || msgWarn "[!] Could not record the source in $(sourcesFile)"
    ## It gives its own warning, and the load goes on without the path
    [[ "$kind" != path ]] || localSourceAdd "$_silOutcomeHash" "$path" || true
    rv=0
    if [[ "$_silOutcome" == REFETCHED ]]; then
        refetchedMetadata "$_silOutcomeHash"
        return
    fi
    [[ "$_silOutcome" == ADDED || "$_silOutcome" == SHRINK ]] && isNew=1
    if (( isNew )); then
        _silNameMode="set"
        _silAutoNameDue=1
        fresh=new
        dateTagImage "$_silOutcomeHash" || { msgWarn "[!] Could not apply the date tag"; rv=1; }
    fi
    applyTags "$_silOutcomeHash" "$fresh" || rv=1
    (( isNew )) && recordDoubts "$_silOutcomeHash"
    if (( isNew && _silTagsApplied == 0 )); then
        if markUntagged "$_silOutcomeHash"; then
            msgInfo "  Tagged: $_silUntaggedTag"
        else
            msgWarn "[!] Could not apply the $_silUntaggedTag tag"
            rv=1
        fi
    elif [[ "$_silOutcome" == DUPE ]]; then
        dateIfUndated "$_silOutcomeHash" || rv=1
    fi
    return "$rv"
}

#######################################
# Report the totals of all outcomes so far, the tags added and removed
# (as +added/-removed TAGGED, '/-removed' only when some were), and how
# long they took.
# Globals:
#   _silOutcomes, _silSuccessTags, _silTagsAdded, _silTagsRemoved,
#   _silRunHints
# Arguments:
#   $1 - Optional start mark (clockMark); adds the elapsed time
# Outputs:
#   Summary lines to STDERR
#######################################
function outcomeSummary {
    local tag ok="" failed="" nFailed=0
    for tag in "${_silSuccessTags[@]}"; do
        [[ -n "${_silOutcomes[$tag]:-}" ]] && ok="${ok:+$ok, }${_silOutcomes[$tag]} $tag"
    done
    for tag in $(printf '%s\n' "${!_silOutcomes[@]}" | sort); do
        isSuccessTag "$tag" && continue
        failed="${failed:+$failed, }${_silOutcomes[$tag]} $tag"
        nFailed=$(( nFailed + _silOutcomes[$tag] ))
    done
    if (( _silTagsAdded || _silTagsRemoved )); then
        tag="+$_silTagsAdded"
        (( _silTagsRemoved )) && tag="$tag/-$_silTagsRemoved"
        ok="${ok:+$ok, }$tag TAGGED"
    fi
    msgInfo "Done: ${ok:-nothing added}${1:+. $(elapsedText "$1")}"
    (( nFailed )) || return 0
    msgWarn "[!] $nFailed failed: $failed"
    tag="$(reloadAdvice "${!_silRunHints[@]}")"
    [[ -n "$tag" ]] && msgNote "[i] $tag"
    return 0
}
