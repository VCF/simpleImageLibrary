## Replacing a stored image: with a duplicate that has more pixels
## (KEEPLARGER), or with a fresh copy of its source (REFETCH)
## - see docs/parameters.md

srcLib "tags"

## Record of replacements, and the replaced files, in a library's root
declare -g _silReplacedLog="ReplacedImages.tsv"
declare -g _silReplacedDir="replacedWithHigherRes"

#######################################
# Record a replacement in the library's log, one line per source of the
# replaced image, so that each stands alone for grep and git merges. Tabs
# in a source, possible in a local file name, become spaces.
# Globals:
#   SIL_LIBRARY, _silReplacedLog
# Arguments:
#   $1 - Hash of the replaced image, whose sources are still recorded
#   $2 - Hash of its replacement
#   $3 - Dimensions of the replaced image, as WIDTHxHEIGHT
#   $4 - Dimensions of its replacement
#   $5 - Fingerprint bits differing between them
#   $6 - Source of the replacement, as a URL or local path
# Returns:
#   0 on success, 1 if the log can't be written
#######################################
function replacedLogAdd {
    local file="$SIL_LIBRARY/$_silReplacedLog"
    local day high low
    local -a lows
    if [[ ! -s "$file" ]]; then
        printf 'date\toldHash\tnewHash\toldWxH\tnewWxH\tbitsDiffering\tlowResURL\thighResURL\n' \
            > "$file" || return 1
    fi
    day="$(todayDate)"
    high="$(sourceName "$6")"
    mapfile -t lows < <(sourcesOf "$1")
    (( ${#lows[@]} )) || lows=(-)
    for low in "${lows[@]}"; do
        printf '%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\n' "$day" "$1" "$2" "$3" "$4" "$5" \
            "${low//$'\t'/ }" "${high//$'\t'/ }" >> "$file" || return 1
    done
}

#######################################
# Point all of an image's tag links at another stored image, each renamed
# for its new target (movedLinkName). Links of any name are found. Its date
# tag is one of these, so the replacement keeps the date the image first
# entered the library.
# Globals:
#   SIL_LIBRARY
# Arguments:
#   $1 - Path of the stored image the links point to
#   $2 - Path of the stored image they should point to
# Returns:
#   0 on success, 1 if any link could not be replaced
#######################################
function moveTagLinks {
    local old="$1" new="$2" real link dir rv=0
    local -a links
    real="$(realpath -- "$old")"
    mapfile -t links < <(imageLinks "$(realpath -- "$SIL_LIBRARY/tags")" "$old" all)
    for link in "${links[@]}"; do
        [[ "$(realpath -m -- "$link")" == "$real" ]] || continue
        dir="$(dirname -- "$link")"
        rm -f -- "$link" || rv=1
        ln -s -- "$(relativePath "$dir" "$new")" \
            "$dir/$(movedLinkName "${link##*/}" "$old" "$new")" || rv=1
    done
    return "$rv"
}

#######################################
# Move a stored image's tags, sources, name, pairs and place to its
# replacement, which must already be stored. The replaced file is copied to the library's
# replaced folder and logged first, so that nothing is lost if this fails.
# Globals:
#   SIL_LIBRARY, _silReplacedDir, _silReplacedLog
# Arguments:
#   $1 - Hash of the image being replaced
#   $2 - Hash of its replacement
#   $3 - Dimensions of the replaced image, as WIDTHxHEIGHT
#   $4 - Dimensions of its replacement
#   $5 - Fingerprint bits differing between them
#   $6 - Source of the replacement, as a URL or local path
# Returns:
#   0 on success; 1 if the replaced file or log can't be written, with
#   the library unchanged; 2 if its records could not all be updated
#######################################
function replaceStored {
    local old="$1" new="$2"
    local oldFile newFile dir map rv=0
    oldFile="$(findStoredImage "$old")" || return 1
    newFile="$(findStoredImage "$new")" || return 1
    dir="$SIL_LIBRARY/$_silReplacedDir"

    if ! { mkdir -p -- "$dir" \
        && cp -- "$oldFile" "$dir/" \
        && ensureFileLine "$SIL_LIBRARY/.gitignore" "$_silReplacedDir/" \
        && ensureFileLine "$SIL_LIBRARY/.gitattributes" "$_silReplacedLog merge=union" \
        && replacedLogAdd "$old" "$new" "$3" "$4" "$5" "$6"; }; then
        rm -f -- "$dir/${oldFile##*/}"
        return 1
    fi

    moveTagLinks "$oldFile" "$newFile" || rv=2
    map="$(silMktemp)" || return 2
    printf '%s %s\n' "$old" "$new" > "$map"
    sourcesRehash "$map" || rv=2
    namesRehash "$map" || rv=2
    pairsRehash "$map" || rv=2
    rm -f -- "$map"
    indexRemove "$old" || rv=2
    if (( rv == 0 )); then
        rm -f -- "$oldFile"
        ## Fails, as it should, while the folder holds other images
        rmdir -- "$(dirname -- "$oldFile")" 2> /dev/null || true
    fi
    return "$rv"
}

#######################################
# Decide what to do with a duplicate under KEEPLARGER: replace the stored
# image it matched if the duplicate has more pixels and both are still,
# or both animated. Otherwise the outcome already set (DUPE) stands.
# Globals:
#   _silOutcomeHash, the image matched; sets _silOutcome,
#   _silOutcomeDetail, _silOutcomeHash
# Arguments:
#   $1 - The duplicate, as it would be stored (after any shrinking)
#   $2 - Its raw fingerprint
#   $3 - Fingerprint bits differing from the stored image
#   $4 - Its source, as a URL or local path
#   $5 - How closely it matched (confirmMatch), eg 'PSNR 31.2 dB'; empty if
#        not compared
# Returns:
#   0 if the outcome is a success, 1 if replacing failed
#######################################
function keepLarger {
    local file="$1" fp="$2" bits="$3" source="$4" psnr="${5:-}"
    local old="$_silOutcomeHash" oldFile oldDims newDims
    local oldMoves=0 newMoves=0
    oldFile="$(findStoredImage "$old")" || return 0
    if ! oldDims="$(imageDimensions "$oldFile")" || ! newDims="$(imageDimensions "$file")"; then
        msgWarn "[!] Could not compare the dimensions of ${old:0:12} and its duplicate; keeping the stored image"
        return 0
    fi
    (( ${newDims%x*} * ${newDims#*x} > ${oldDims%x*} * ${oldDims#*x} )) || return 0

    isAnimated "$oldFile" && oldMoves=1
    isAnimated "$file" && newMoves=1
    if (( oldMoves != newMoves )); then
        _silOutcomeDetail+="; kept although $newDims has more pixels than $oldDims, as one is animated and the other still"
        return 0
    fi

    replaceWith "$file" "$fp" "$bits" "$source" "$oldDims" "$newDims" UPGRADED \
        "($oldDims -> $newDims, ${psnr:+$psnr, }$bits of 256 bits differ)"
}

#######################################
# Replace the stored image a fetched file matched with that file, whatever
# its dimensions, as REFETCH asks (ingestFile). Shown with both
# file sizes, as a changed SHRINK is the usual reason, and how closely it
# matched. A file identical to the stored one is REFETCHED too, but nothing is
# replaced, kept or logged.
# Globals:
#   _silOutcomeHash, the image matched; sets _silOutcome,
#   _silOutcomeDetail, _silOutcomeHash
# Arguments:
#   $1 - The fetched file, as it would be stored (after any shrinking)
#   $2 - Its raw fingerprint
#   $3 - Fingerprint bits differing from the stored image; '?' if unknown
#   $4 - Its source, as a URL or local path
#   $5 - How closely it matched (refetchMatches), eg 'PSNR 31.2 dB'
# Returns:
#   0 if the outcome is a success, 1 if replacing failed
#######################################
function refetchReplace {
    local file="$1" fp="$2" bits="${3:-?}" source="$4" psnr="$5"
    local oldFile oldDims newDims sizes
    oldFile="$(findStoredImage "$_silOutcomeHash")" || return 0
    if cmp -s -- "$file" "$oldFile"; then
        setOutcome REFETCHED "${_silOutcomeHash:0:12} - same file as before; the current settings made no difference"
        return
    fi
    oldDims="$(imageDimensions "$oldFile")" || oldDims="?"
    newDims="$(imageDimensions "$file")" || newDims="?"
    sizes="$(humanSize "$(stat -c %s -- "$oldFile")") -> $(humanSize "$(stat -c %s -- "$file")")"
    replaceWith "$file" "$fp" "$bits" "$source" "$oldDims" "$newDims" REFETCHED \
        "($sizes, $oldDims -> $newDims, $psnr, $bits of 256 bits differ)"
}

#######################################
# Replace a stored audio file with a fetched copy of the same audio (same ID,
# AUD-02) but different bytes, eg new tags or art, as REFETCH asks. The file keeps its ID, so its name, tags, date and sources stay as
# they are. The replaced file is first kept in the replaced folder, named
# with the start of its sha1sum as several may share an ID, and logged.
# The same audio in another container (eg Opus in WebM, not Ogg) is left
# as it is, as replacing it would change its suffix. Its line in
# images/.gitignore follows any change to its store markers (REQ-10).
# Globals:
#   SIL_LIBRARY, _silReplacedDir, _silReplacedLog; _silOutcomeHash, its
#   ID; sets _silOutcome, _silOutcomeDetail; clears _silFieldHash
# Arguments:
#   $1 - The fetched file
#   $2 - Its format
#   $3 - The stored file
#   $4 - Its source, as a URL or local path
# Returns:
#   0 if the outcome is a success, 1 if replacing failed
#######################################
function refetchAudio {
    local file="$1" format="$2" stored="$3" source="$4" id="$_silOutcomeHash"
    local dir kept sizes tmp
    if [[ "${stored##*.}" != "$(formatSuffix "$format")" ]]; then
        setOutcome DUPE "${id:0:12} - the same audio as $format, not .${stored##*.}; unchanged"
        return
    fi
    sizes="$(humanSize "$(stat -c %s -- "$stored")") -> $(humanSize "$(stat -c %s -- "$file")")"
    dir="$SIL_LIBRARY/$_silReplacedDir"
    kept="$dir/$id-$(sha1sum < "$stored" | cut -c1-12).${stored##*.}"
    if ! { mkdir -p -- "$dir" && cp -- "$stored" "$kept" \
        && ensureFileLine "$SIL_LIBRARY/.gitignore" "$_silReplacedDir/" \
        && ensureFileLine "$SIL_LIBRARY/.gitattributes" "$_silReplacedLog merge=union" \
        && replacedLogAdd "$id" "$id" - - - "$source"; }; then
        setOutcome STOREFAIL "Could not keep ${id:0:12} in $_silReplacedDir, or log it; left unchanged"
        return
    fi
    ## Its time is when it was stored, which REBUILD dates it by (TAG-02).
    ## Its store markers may have changed: listed before it is in place,
    ## unlisted after (REQ-10)
    if ! { audioIgnoreAdd "$file" "${stored##*/}" && tmp="$(silMktemp)" \
        && cp -- "$file" "$tmp" && touch -r "$stored" -- "$tmp" \
        && placeLibraryFile "$tmp" "$stored"; }; then
        rm -f -- "$tmp"
        setOutcome STOREFAIL "Could not write to the library"
        return
    fi
    ## Replaced under the same ID, so its tag fields (TAG-04) are read again
    _silFieldHash=""
    if ! isCommercialAudio "$stored" && ! audioIgnoreRemove "$id"; then
        setOutcome STOREFAIL "Replaced ${id:0:12}, but could not update $(audioIgnoreFile)"
        return
    fi
    setOutcome REFETCHED "${id:0:12} - replaced its file with the same audio ($sizes)"
}

#######################################
# Store a file and move the matched image's tags, sources and place to it
# (replaceStored), unless the file is already stored, which is then the
# outcome (DUPE). Shared by keepLarger and refetchReplace.
# Globals:
#   _silOutcomeHash, the image being replaced; sets _silOutcome,
#   _silOutcomeDetail, _silOutcomeHash
# Arguments:
#   $1 - The replacement, as it would be stored
#   $2 - Its raw fingerprint
#   $3 - Fingerprint bits differing from the stored image
#   $4 - Its source, as a URL or local path
#   $5 - Dimensions of the image being replaced, as WIDTHxHEIGHT
#   $6 - Dimensions of its replacement
#   $7 - Outcome on success, eg UPGRADED
#   $8 - What changed, for the outcome line
# Returns:
#   0 if the outcome is a success, 1 if replacing failed
#######################################
function replaceWith {
    local file="$1" fp="$2" bits="$3" source="$4" oldDims="$5" newDims="$6"
    local tag="$7" change="$8"
    local old="$_silOutcomeHash" new rc=0

    ## A closer match can hide the same file, stored under its own hash
    new="$(fileHash "$file")" || return 0
    if findStoredImage "$new" > /dev/null; then
        _silOutcomeHash="$new"
        setOutcome DUPE "${new:0:12} - already in library, unchanged"
        return
    fi

    msgStatus "  Replacing ${old:0:12} ($oldDims) with ${new:0:12} ($newDims)"
    if ! storeImage "$file" new "$fp"; then
        setOutcome STOREFAIL "Could not write to the library"
        return
    fi
    replaceStored "$old" "$new" "$oldDims" "$newDims" "$bits" "$source" || rc=$?
    case "$rc" in
        0)
            _silOutcomeHash="$new"
            setOutcome "$tag" "${new:0:12} - replaced ${old:0:12} $change"
            ;;
        1)
            removeImage "$new"
            setOutcome STOREFAIL "Could not keep ${old:0:12} in $_silReplacedDir, or log it; left unchanged"
            ;;
        *)
            setOutcome STOREFAIL "Replacing ${old:0:12} with ${new:0:12} did not finish; see sil CHECK"
            ;;
    esac
}
