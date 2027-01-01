## Manifest handling - see REQ-06

srcLib "params"
srcLib "ingest"
srcLib "report"
srcLib "library"
srcLib "copy"
srcLib "gif"
srcLib "dupes"
srcLib "album"
srcLib "folder"
srcLib "preview"

## Parameters that can't change within a manifest
declare -gA _silManifestBlocked=(
    [CHECK]="it is an action on the whole library; run sil CHECK"
    [REBUILD]="it is an action on the whole library; run sil REBUILD"
    [BUILDWEB]="it is an action on the whole library; run sil BUILDWEB"
    [SHARED]="it applies to the whole library; set it in sil.conf"
    [WEBACCENT]="it colors the web page, built by BUILDWEB; set it in sil.conf"
    [CLEANTREE]="it applies to the whole library's tags; set it in sil.conf"
    [WEBPIXELRATIO]="it sets the web page's 1:1 zoom, built by BUILDWEB; set it in sil.conf"
)

## Settings as the manifest found them, once its library is chosen: what
## an empty value (eg 'SHRINK=') restores
declare -gA _silManifestBase=()

#######################################
# Whether a manifest line only gives another name by hash, so that the names
# waiting (namesBatchApply) can go on waiting: a NAME, or a hash with a NAME
# before it. REFETCH of a hash may replace the image, so isn't one.
# Globals:
#   _silNameNextSet, SIL_REFETCH
# Arguments:
#   $1 - Manifest line, trimmed
#   $2 - Folder that relative paths are relative to
# Returns:
#   0 if it does, 1 otherwise
#######################################
function nameLineFollows {
    local _
    quotedNameLine "$1" _ && return 0
    if isParamToken "$1"; then
        [[ "$(paramCanonical "$(trim "${1%%=*}")")" == NAME ]]
        return
    fi
    (( _silNameNextSet )) && ! flagIsSet REFETCH && [[ "$(uriKind "$1" "$2")" == hash ]]
}

#######################################
# Process a manifest (REQ-06). Parameter lines change settings for the
# URIs after them; every other line is a URI. Relative paths are
# relative to the manifest's folder. Unless the command line names a
# library, a manifest inside a library starts out using it. LIBRARY may be
# set before the first URI, and the library's settings are then loaded
# (REQ-02). An empty value for a setting that isn't a flag (eg 'SHRINK=')
# restores what it was before the manifest changed it. LINK, SEEALSO, REMAP
# and TAGRENAME are carried out at their line, LINK waiting for the user if it
# must ask.
# GITWEB is recorded in the web page's stamp at its line, so it lasts.
# MAKEGIF exports its image at its line, and FINDDUPES searches for
# duplicates at its (findDuplicates, REQ-20). ALBUMFOLDER loads an album folder
# at its line (albumLoad, AUD-04), with the ALBUMART given before it.
# FILEFOLDER, IMAGEFOLDER and VIDEOFOLDER likewise load a folder tree
# (folderLoad, REQ-18).
# NAME, or a line in quotes ("Duck"), names the next image only (REQ-16),
# or every file of the next folder tree (REQ-18). Names given by hash on
# consecutive lines are recorded together, before any other line is carried
# out (nameLineFollows, namesBatchApply).
# STOPSIL ends the manifest at its line, leaving the remaining lines unread.
# PREVIEW does too, writing them to <manifest>.preview (manifestPreview,
# REQ-18). If nothing was carried out before it, earlier logs are kept.
# A COPY or MOVE line starts a block: the hashes (or their first 6 or
# more characters) on the lines after it are copied or moved to another
# library (copyStored), until any other line (comments, blank lines and
# NAME lines aside) ends it. STOPCOPY and STOPMOVE do
# nothing but end a block, for legibility. Each
# setting other than TAG and UNTAG is echoed with its previous value, so
# overrides of the library's settings are visible. Settings,
# including the library, are restored afterwards, so each manifest is
# self-contained. Outcomes are logged beside the
# manifest in <manifest>.err (failures, as a manifest) and <manifest>.md
# (report), overwriting earlier logs (REQ-08); if SIL halts part way, eg
# when the user declines a LINK, they are finished first (logHalted). A
# library locked by another run halts with the logs untouched (REQ-12).
# A manifest can't name another manifest: only the command line runs
# them, so a .txt line here is a URI like any other (NOTIMAGE).
# Globals:
#   SIL_<NAME> (changed, then restored); sets _silHaltHook, _silNameBatching
# Arguments:
#   $1 - Manifest path
# Outputs:
#   Progress and outcomes to STDERR
# Returns:
#   0 if every URI succeeded, 1 otherwise
#######################################
function parseManifest {
    local path="$1"
    local base line lineNum=0 canon lib home was now rv=0 urisSeen=0
    local mode value token artFrom="" previewed=0
    local -a tokens=()

    if [[ ! -f "$path" || ! -r "$path" ]]; then
        msgWarn "[!] Manifest not found or not readable: $path"
        return 1
    fi
    base="$(dirname -- "$(realpath -- "$path")")"
    msgInfo "Manifest: $path"
    saveParams
    logStart "$path" || :
    _silHaltHook=logHalted

    if ! cliHasParam LIBRARY && home="$(findLibrary "$base")" \
        && [[ "$home" != "${SIL_LIBRARY:-}" ]]; then
        useLibrary "$home"
        reloadParamsForLibrary "$home"
        msgInfo "  Library: $home (contains this manifest)"
        syncRemaps || rv=1
        syncCleanTree || rv=1
    fi
    saveParams _silManifestBase
    _silNameBatching=1

    # shellcheck disable=SC2094  # PREVIEW writes <manifest>.preview instead
    while IFS= read -r line || [[ -n "$line" ]]; do
        lineNum=$(( lineNum + 1 ))
        ## Only whole lines starting with '#' are comments, so URLs
        ## containing '#' survive
        line="$(trim "$line")"
        [[ -z "$line" || "$line" == \#* ]] && continue

        if (( ${#_silNamesBatch[@]} )) && ! nameLineFollows "$line" "$base"; then
            namesBatchApply || rv=1
        fi

        ## "Duck in a Tuxedo": shorthand for NAME (REQ-16)
        if quotedNameLine "$line" value; then
            nameNextSet "$value" "$path line $lineNum" || rv=1
            continue
        fi
        if copyBlockLine "$line" "$base" mode value; then
            nameNextDrop "a COPY or MOVE block follows it" || rv=1
            openCopyBlock "$mode" "$value" "$base" "$path line $lineNum" || rv=1
            continue
        fi
        if [[ -n "$_silCopyMode" ]]; then
            if [[ "$line" =~ ^[0-9A-Fa-f]{6,40}$ ]]; then
                urisSeen=1
                logErrBegin
                copyStored "$line" "$lineNum" "${tokens[@]}" || rv=1
                logOutcome "$line"
                continue
            fi
            ## A NAME names the next copy, so leaves the block open
            if ! isParamToken "$line" \
                || [[ "$(paramCanonical "$(trim "${line%%=*}")")" != NAME ]]; then
                closeCopyBlock
            fi
        fi

        if isParamToken "$line"; then
            canon="$(paramCanonical "$(trim "${line%%=*}")")"
            if [[ -n "${_silManifestBlocked[$canon]:-}" ]]; then
                msgWarn "[!] $canon can't be set in a manifest - ignored
    Reason: ${_silManifestBlocked[$canon]}
    Found in: $path line $lineNum"
                continue
            fi
            if [[ "$canon" == PREVIEW ]]; then
                setParamToken "$line" "$path line $lineNum"
                flagIsSet PREVIEW || continue
                previewed=1
                ## It reads the rest of the manifest, from STDIN
                manifestPreview "$path" "$base" "$lineNum" "$urisSeen" "${tokens[@]}" || rv=1
                ## Still waiting, but now in the preview
                _silNameNextSet=0
                _silNameNextLong=""
                SIL_ALBUMART=""
                break
            fi
            if [[ "$canon" == LIBRARY ]]; then
                if (( urisSeen )); then
                    ## Manifests pasted together repeat their LIBRARY:
                    ## harmless if it's the one already in use
                    lib="$(unquote "$(trim "${line#*=}")")"
                    [[ "$lib" == /* || "$lib" == "~"* ]] || lib="$base/$lib"
                    [[ -n "${SIL_LIBRARY:-}" && "$(libraryPath "$lib")" == "$SIL_LIBRARY" ]] \
                        && continue
                    msgWarn "[!] LIBRARY must come before the first URI - ignored
    Found in: $path line $lineNum"
                    rv=1
                    continue
                fi
                setParamToken "$line" "$path line $lineNum"
                lib="$SIL_LIBRARY"
                [[ "$lib" == /* || "$lib" == "~"* ]] || lib="$base/$lib"
                useLibrary "$lib"
                reloadParamsForLibrary "$SIL_LIBRARY"
                saveParams _silManifestBase
                for token in "${tokens[@]}"; do
                    setParamToken "$token"
                done
                msgInfo "  Library: $SIL_LIBRARY (line $lineNum)"
                syncRemaps || rv=1
                syncCleanTree || rv=1
                continue
            fi
            if [[ "$canon" == LINK || "$canon" == REMAP || "$canon" == SEEALSO \
                || "$canon" == TAGRENAME ]]; then
                if [[ -z "${SIL_LIBRARY:-}" ]]; then
                    msgWarn "[!] $canon needs a library - ignored
    Found in: $path line $lineNum"
                    rv=1
                    continue
                fi
                logErrBegin
                setParamToken "$line" "$path line $lineNum"
                msgInfo "  $canon (line $lineNum)"
                if [[ "$canon" == LINK ]]; then
                    linkTag "$SIL_LINK" || logUnanswered $? "$line" \
                        "LINK needs a yes or no to move images: $SIL_LINK" || rv=1
                elif [[ "$canon" == SEEALSO ]]; then
                    seeAlsoTag "$SIL_SEEALSO" || rv=1
                elif [[ "$canon" == TAGRENAME ]]; then
                    renameTag "$SIL_TAGRENAME" || rv=1
                else
                    remapAdd "$SIL_REMAP" || rv=1
                fi
                syncCleanTree || rv=1
                continue
            fi
            ## Loaded at its line (AUD-04). ALBUMART is for the next
            ## ALBUMFOLDER only, so not kept with the settings
            if [[ "$canon" == ALBUMFOLDER || "$canon" == ALBUMART ]]; then
                if [[ -z "${SIL_LIBRARY:-}" ]]; then
                    msgWarn "[!] $canon needs a library - ignored
    Found in: $path line $lineNum"
                    rv=1
                    continue
                fi
                setParamToken "$line" "$path line $lineNum"
                if [[ "$canon" == ALBUMART ]]; then
                    artFrom="$path line $lineNum"
                    msgInfo "  ALBUMART = $SIL_ALBUMART, for the next ALBUMFOLDER (line $lineNum)"
                    continue
                fi
                urisSeen=1
                artFrom=""
                albumLoad "$SIL_ALBUMFOLDER" "$base" "$lineNum" || rv=1
                SIL_ALBUMFOLDER=""
                continue
            fi
            ## Loaded at its line (REQ-18), so not kept with the settings
            if [[ "$canon" == FILEFOLDER || "$canon" == IMAGEFOLDER \
                || "$canon" == VIDEOFOLDER ]]; then
                if [[ -z "${SIL_LIBRARY:-}" ]]; then
                    msgWarn "[!] $canon needs a library - ignored
    Found in: $path line $lineNum"
                    rv=1
                    continue
                fi
                setParamToken "$line" "$path line $lineNum"
                value="SIL_$canon"
                urisSeen=1
                folderLoad "$canon" "${!value}" "$base" "$lineNum" || rv=1
                printf -v "$value" '%s' ""
                continue
            fi
            ## For the next image or folder only, so not kept with the settings
            if [[ "$canon" == NAME ]]; then
                if [[ "$line" != *=* ]]; then
                    msgWarn "[!] NAME needs a value, eg NAME=Duck, or NAME= to remove a name - ignored
    Found in: $path line $lineNum"
                    rv=1
                    continue
                fi
                nameNextSet "$(unquote "$(trim "${line#*=}")")" "$path line $lineNum" || rv=1
                continue
            fi
            if [[ "$canon" == MAKEGIF ]]; then
                if [[ -z "${SIL_LIBRARY:-}" ]]; then
                    msgWarn "[!] MAKEGIF needs a library - ignored
    Found in: $path line $lineNum"
                    rv=1
                    continue
                fi
                logErrBegin
                setParamToken "$line" "$path line $lineNum"
                msgInfo "  MAKEGIF $SIL_MAKEGIF (line $lineNum)"
                makeGif "$SIL_MAKEGIF" || rv=1
                continue
            fi
            if [[ "$canon" == FINDDUPES ]]; then
                if [[ -z "${SIL_LIBRARY:-}" ]]; then
                    msgWarn "[!] FINDDUPES needs a library - ignored
    Found in: $path line $lineNum"
                    rv=1
                    continue
                fi
                logErrBegin
                setParamToken "$line" "$path line $lineNum"
                msgInfo "  FINDDUPES $SIL_FINDDUPES (line $lineNum)"
                findDuplicates "$SIL_FINDDUPES" "$base" || rv=1
                continue
            fi
            ## Kept in the web page's stamp at once, as manifest settings
            ## are undone when it ends
            if [[ "$canon" == GITWEB ]]; then
                if [[ -z "${SIL_LIBRARY:-}" ]]; then
                    msgWarn "[!] GITWEB needs a library - ignored
    Found in: $path line $lineNum"
                    rv=1
                    continue
                fi
                logErrBegin
                setParamToken "$line" "$path line $lineNum"
                msgInfo "  GITWEB (line $lineNum)"
                srcLib "web"
                webStamp || rv=1
                flagIsSet BUILDWEB || webGitNote
                continue
            fi
            ## Only end a block, which the line has done already
            [[ "$canon" == STOPCOPY || "$canon" == STOPMOVE ]] && continue
            if [[ "$canon" == STOPSIL ]]; then
                setParamToken "$line" "$path line $lineNum"
                if flagIsSet STOPSIL; then
                    msgInfo "  STOPSIL: rest of manifest skipped (line $lineNum)"
                    break
                fi
                continue
            fi
            was="$(paramValueText "$canon")"
            if emptyRestores "$canon" "$line"; then
                restoreParam "$canon" _silManifestBase
                ## Later libraries (LIBRARY, COPY) then use their own value
                for token in "${!tokens[@]}"; do
                    [[ "$(paramCanonical "$(trim "${tokens[$token]%%=*}")")" == "$canon" ]] \
                        && unset 'tokens[token]'
                done
                tokens=("${tokens[@]}")
                msgInfo "  $canon = $(paramValueText "$canon"), restored; was $was (line $lineNum)"
                continue
            fi
            setParamToken "$line" "$path line $lineNum"
            tokens+=("$line")
            ## TAG and UNTAG aren't echoed: the tags applied are shown
            ## for each image instead
            if [[ "$canon" != TAG && "$canon" != UNTAG ]]; then
                now="$(paramValueText "$canon")"
                if [[ "$now" == "$was" ]]; then
                    msgInfo "  $canon = $now, unchanged (line $lineNum)"
                else
                    msgInfo "  $canon = $now, was $was (line $lineNum)"
                fi
            fi
        elif looksLikeParam "$line" && [[ ! -e "$base/$line" ]]; then
            msgWarn "[!] Unrecognized parameter '$(trim "${line%%=*}")' - ignored
    Found in: $path line $lineNum"
            rv=1
        else
            ## A COPY or MOVE block names its own libraries, so URIs may
            ## have been seen without one
            if [[ -z "${SIL_LIBRARY:-}" ]]; then
                if (( urisSeen )); then
                    msgWarn "[!] No library for the URIs from line $lineNum - rest of manifest skipped: $path"
                else
                    msgWarn "[!] No library for this manifest - skipped: $path"
                fi
                msgNote "    Set LIBRARY at the top of the manifest, give one on the command line,
    or keep the manifest inside a library folder"
                rv=1
                break
            fi
            urisSeen=1
            logErrBegin
            processURI "$line" "$base" "$lineNum" || rv=1
            logOutcome "$line"
        fi
    done < "$path"

    namesBatchApply || rv=1
    _silNameBatching=0
    nameNextDrop "no image follows it" || rv=1
    if [[ -n "$artFrom" && -n "${SIL_ALBUMART:-}" ]]; then
        msgWarn "[!] ALBUMART '$SIL_ALBUMART' ($artFrom) ignored: no ALBUMFOLDER follows it"
        rv=1
    fi
    closeCopyBlock
    if (( previewed && ! _silErrBegun )); then
        logDrop
    else
        logFinish
    fi
    ## Anything given after the manifest isn't its to log
    _silErrLog=""
    _silMdLog=""
    _silHaltHook=""
    restoreParams
    return "$rv"
}
