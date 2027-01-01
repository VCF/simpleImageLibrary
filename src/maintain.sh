## Library maintenance: CHECK and REBUILD - see REQ-09

srcLib "index"
srcLib "tags"

#######################################
# List every file under the library's images folder, except the
# fingerprint index, sources, local sources, layout, names and pairs files
# and the list of commercial audio (images/.gitignore).
# Globals:
#   SIL_LIBRARY
# Outputs:
#   One path per line to STDOUT, sorted
#######################################
function listImageFiles {
    find "$SIL_LIBRARY/images" -type f ! -path "$(indexFile)" \
        ! -path "$(sourcesFile)" ! -path "$(localSourcesFile)" \
        ! -path "$(layoutFile "$SIL_LIBRARY")" \
        ! -path "$(namesFile)" ! -path "$(pairsFile)" \
        ! -path "$(audioIgnoreFile)" | sort
}

#######################################
# List files named like stored images that are too deep in the images
# folder for the current layout: in an images/xx/yy/ folder of layout 1,
# or deeper.
# Globals:
#   SIL_LIBRARY
# Outputs:
#   One path per line to STDOUT, sorted
#######################################
function listLegacyImageFiles {
    find "$SIL_LIBRARY/images" -mindepth 3 -type f -regextype posix-extended \
        -regex '.*/[0-9a-f]{40}\.[a-z0-9]+' | LC_ALL=C sort
}

#######################################
# List the names of the stored images, wherever they are in the images
# folder, each once.
# Globals:
#   SIL_LIBRARY
# Outputs:
#   One file name per line to STDOUT, sorted (C locale)
#######################################
function listStoredNames {
    find "$SIL_LIBRARY/images" -mindepth 2 -type f -regextype posix-extended \
        -regex '.*/[0-9a-f]{40}\.[a-z0-9]+' -printf '%f\n' | LC_ALL=C sort -u
}

#######################################
# Count the tag links, date tag included, that reach a stored image.
# Globals:
#   SIL_LIBRARY
# Outputs:
#   The count to STDOUT
#######################################
function countImageLinks {
    find "$SIL_LIBRARY/tags" -type l -xtype f -printf '%l\n' \
        | grep -cE '/[0-9a-f]{40}\.[a-z0-9]+$' || true
}

#######################################
# Point broken tag links back at their images. A tag link's target ends
# in its image's file name, so a link whose image has moved, but not
# changed, is found by that name: in the current place for it, or else
# stored under the same hash with another suffix (the link is then
# renamed, movedLinkName). Needs no record of what moved, so works after
# an interrupted REBUILD. Links whose image isn't stored are left for
# CHECK to report.
# Globals:
#   SIL_LIBRARY, _silStoredNameRe
# Outputs:
#   How many links were fixed, to STDERR
#######################################
function relinkBrokenTags {
    local link dir target hash image fixed=0
    namesLoad
    while IFS= read -r link; do
        target="$(readlink -- "$link")"
        target="${target##*/}"
        [[ "$target" =~ $_silStoredNameRe ]] || continue
        hash="${BASH_REMATCH[1]}"
        image="$SIL_LIBRARY/images/${hash:0:2}/$target"
        if [[ ! -f "$image" ]] && ! image="$(findStoredImage "$hash")"; then
            continue
        fi
        dir="${link%/*}"
        if [[ "${image##*/}" == "$target" ]]; then
            ## Replaced in one step (ln makes the new link, then renames it
            ## over the old), so an interruption can't lose the tag
            ln -sfn -- "$(relativePath "$dir" "$image")" "$link" || continue
        else
            if ! imageLinkIn "$dir" "$image" > /dev/null; then
                ln -s -- "$(relativePath "$dir" "$image")" \
                    "$dir/$(movedLinkName "${link##*/}" "$target" "$image")" || continue
            fi
            rm -f -- "$link"
        fi
        fixed=$(( fixed + 1 ))
        (( fixed % 100 )) || msgStatus "  Relinked $fixed tag links: ${link#"$SIL_LIBRARY"/}"
    done < <(find "$SIL_LIBRARY/tags" -xtype l | LC_ALL=C sort)
    (( fixed )) && msgInfo "  Relinked $(countOf "$fixed" "tag link to its image" "tag links to their images")"
    return 0
}

#######################################
# Remove "see also" links (SEEALSO) whose target tag is gone, eg one
# deleted by hand, and then their folders if that leaves them empty
# (pruneTagFolder).
# Globals:
#   SIL_LIBRARY, _silSeeAlsoPrefix
# Outputs:
#   How many links were removed, to STDERR
#######################################
function dropBrokenSeeAlso {
    local link
    local -a links
    mapfile -t links < <(find "$SIL_LIBRARY/tags" -xtype l -name "$_silSeeAlsoPrefix*" 2> /dev/null | LC_ALL=C sort)
    for link in "${links[@]}"; do
        ## An earlier prune may have removed it already
        [[ -L "$link" ]] || continue
        rm -f -- "$link"
        pruneTagFolder "$(realpath -- "$(dirname -- "$link")")"
    done
    (( ${#links[@]} )) && msgInfo "  Removed $(countOf "${#links[@]}" "see also link to a tag that is gone" "see also links to tags that are gone")"
    return 0
}

#######################################
# Move stored images from an older layout (REQ-05) to the current one, and
# relink their tags. Files are moved by name, so even unreadable ones are
# moved; repairStoredImages then deals with their contents. If a file of
# the same name is already in place, an identical older copy is removed,
# and a different one is left where it is and reported.
#
# Safety: it can be interrupted and run again, as each file move is a
# rename, and relinkBrokenTags needs no record of earlier moves. Afterwards
# it confirms that every image name, and every tag link reaching an image,
# is still there. The layout file is only updated once no image is left
# in an older layout and those checks pass, so until then SIL won't use
# the library for anything but CHECK and REBUILD.
# Globals:
#   SIL_LIBRARY, _silImageLayout
# Outputs:
#   Progress, a summary and problems to STDERR
# Returns:
#   0 if the library is now in the current layout, 1 otherwise
#######################################
function migrateImageLayout {
    local f name want n=0 moved=0 dropped=0 failed=0 rv=0
    local namesBefore namesAfter missing linksBefore linksAfter
    local -a legacy
    mapfile -t legacy < <(listLegacyImageFiles)
    if (( ${#legacy[@]} == 0 )); then
        (( "$(libraryLayout "$SIL_LIBRARY")" == _silImageLayout )) && return 0
        if ! layoutWrite "$SIL_LIBRARY"; then
            msgWarn "[!] Could not write $(layoutFile "$SIL_LIBRARY")"
            return 1
        fi
        msgInfo "  Recorded image layout $_silImageLayout in images/layout.txt"
        return 0
    fi

    msgInfo "Moving $(countOf "${#legacy[@]}" image) from images/xx/yy/ to images/xx/
    If this is interrupted, run sil REBUILD again to finish"
    if ! namesBefore="$(silMktemp)" || ! namesAfter="$(silMktemp)"; then
        msgError "[!] Could not write to the library's temp folder: $SIL_LIBRARY/.tmp"
    fi
    listStoredNames > "$namesBefore"
    linksBefore="$(countImageLinks)"

    for f in "${legacy[@]}"; do
        n=$(( n + 1 ))
        (( n % 100 )) || msgStatus "  Moving $n of ${#legacy[@]}: ${f#"$SIL_LIBRARY"/}"
        name="${f##*/}"
        want="$SIL_LIBRARY/images/${name:0:2}/$name"
        if [[ -e "$want" || -L "$want" ]]; then
            if cmp -s -- "$f" "$want"; then
                rm -f -- "$f"
                dropped=$(( dropped + 1 ))
            else
                msgWarn "[!] Not moved, as a different file is already in its place: ${f#"$SIL_LIBRARY"/}
    Compare it with ${want#"$SIL_LIBRARY"/}, remove whichever is wrong, then run sil REBUILD again"
                failed=$(( failed + 1 ))
            fi
        elif { [[ -d "${want%/*}" ]] || mkdir -p -- "${want%/*}"; } && mv -- "$f" "$want"; then
            moved=$(( moved + 1 ))
        else
            msgWarn "[!] Could not move ${f#"$SIL_LIBRARY"/} to ${want#"$SIL_LIBRARY"/}"
            failed=$(( failed + 1 ))
        fi
    done
    find "$SIL_LIBRARY/images" -mindepth 2 -type d -empty -delete
    msgInfo "  Moved $(countOf "$moved" image); removed $(countOf "$dropped" copy copies) identical to one already moved"
    relinkBrokenTags

    listStoredNames > "$namesAfter"
    missing="$(LC_ALL=C comm -23 "$namesBefore" "$namesAfter")"
    rm -f -- "$namesBefore" "$namesAfter"
    if [[ -n "$missing" ]]; then
        msgWarn "[!] These images were in the library before the move, but are not now:
$missing
    Restore them from a backup, then run sil REBUILD again"
        rv=1
    fi
    linksAfter="$(countImageLinks)"
    if (( linksAfter < linksBefore )); then
        msgWarn "[!] $(countOf "$linksBefore" "tag link") reached an image before the move, but only $(countOf "$linksAfter" "does" "do") now
    'sil CHECK' lists broken tag links"
        rv=1
    fi
    if (( failed || rv )); then
        msgWarn "[!] The library stays in the older image layout until the problems above are fixed
    and sil REBUILD is run again"
        return 1
    fi
    if ! layoutWrite "$SIL_LIBRARY"; then
        msgWarn "[!] Could not write $(layoutFile "$SIL_LIBRARY")"
        return 1
    fi
    msgInfo "  All images moved, and $(countOf "$linksAfter" "tag link") checked. Library now uses image layout $_silImageLayout"
}

## Moves made by repairStoredImages: old absolute path -> new absolute
## path. Read by retargetTagLinks and retargetSources
declare -gA _silMoved=()

## Journal of those moves in the library's .tmp folder, one 'old<TAB>new'
## line each, relative to the library, written before each move and
## removed once links, sources, names and pairs follow. A REBUILD interrupted in
## between leaves it for the next one (loadMovesJournal). Not named sil.*,
## so clearLeftoverTemp keeps it
declare -g _silMovesFile="rebuild.moves"

#######################################
# Path of the moves journal (_silMovesFile).
# Globals:
#   SIL_LIBRARY, _silMovesFile
# Outputs:
#   The path to STDOUT
#######################################
function movesJournal {
    printf '%s\n' "$SIL_LIBRARY/.tmp/$_silMovesFile"
}

#######################################
# Record a move in _silMoved, and in the journal unless loading it. An
# earlier move to the old path now leads to the new one, so a link left
# from an interrupted REBUILD follows both.
# Globals:
#   SIL_LIBRARY; updates _silMoved
# Arguments:
#   $1 - Old absolute path
#   $2 - New absolute path
#   $3 - 'nojournal' when loading the journal (optional)
# Returns:
#   0 on success, 1 if the journal can't be written
#######################################
function recordMove {
    local key
    if [[ "${3:-}" != nojournal ]]; then
        printf '%s\t%s\n' "${1#"$SIL_LIBRARY"/}" "${2#"$SIL_LIBRARY"/}" \
            >> "$(movesJournal)" 2> /dev/null || return 1
    fi
    for key in "${!_silMoved[@]}"; do
        [[ "${_silMoved[$key]}" == "$1" ]] && _silMoved[$key]="$2"
    done
    _silMoved["$1"]="$2"
    return 0
}

#######################################
# Start _silMoved from a journal left by an interrupted REBUILD. Only
# moves that happened count: the new file exists and the old doesn't, as
# a line is written just before its move.
# Makes the .tmp folder, for the journal, if missing.
# Globals:
#   SIL_LIBRARY; sets _silMoved
# Outputs:
#   How many moves were recovered, if any, to STDERR
#######################################
function loadMovesJournal {
    local journal old new n=0
    _silMoved=()
    journal="$(movesJournal)"
    mkdir -p -- "${journal%/*}" 2> /dev/null
    [[ -f "$journal" ]] || return 0
    while IFS=$'\t' read -r old new; do
        [[ -n "$old" && -n "$new" && -f "$SIL_LIBRARY/$new" && ! -e "$SIL_LIBRARY/$old" ]] \
            || continue
        recordMove "$SIL_LIBRARY/$old" "$SIL_LIBRARY/$new" nojournal
        n=$(( n + 1 ))
    done < "$journal"
    (( n )) && msgInfo "  Finishing $(countOf "$n" "file move") from an interrupted REBUILD"
    return 0
}

#######################################
# Give every stored image its correct name and place (REQ-05): named by
# its current sha1sum, with the suffix of its current format, in its
# images/xx/ folder. Fixes images edited after storage, misplaced
# files, and wrong suffixes. If the correct name is already taken (the
# same image stored twice), the extra copy is removed. Files not named
# like stored images, or not readable as images, are left alone. Each move
# is journaled first (recordMove), and a file whose move can't be
# journaled is left alone.
# Globals:
#   SIL_LIBRARY, _silStoredNameRe; adds to _silMoved
# Outputs:
#   Status lines, one line per change, and problems, to STDERR
# Returns:
#   0 on success, 1 if any file could not be repaired
#######################################
function repairStoredImages {
    local f name format hash want failed=0 n=0
    while IFS= read -r f; do
        n=$(( n + 1 ))
        msgStatus "  Checking name $n: ${f#"$SIL_LIBRARY"/}"
        name="$(basename -- "$f")"
        [[ "$name" =~ $_silStoredNameRe ]] || continue
        if ! format="$(imageFormat "$f")"; then
            msgWarn "[!] Not a readable, supported image, left alone: ${f#"$SIL_LIBRARY"/}"
            failed=$(( failed + 1 ))
            continue
        fi
        hash="$(fileHash "$f" "$format")"
        want="$(storedImagePath "$hash" "$(formatSuffix "$format")")"
        [[ "$f" == "$want" ]] && continue

        if ! recordMove "$f" "$want"; then
            msgWarn "[!] Could not write $(movesJournal), left alone: ${f#"$SIL_LIBRARY"/}"
            failed=$(( failed + 1 ))
            continue
        fi
        if [[ -f "$want" ]]; then
            rm -f -- "$f"
            msgInfo "  Removed second copy: ${f#"$SIL_LIBRARY"/} (same as ${want#"$SIL_LIBRARY"/})"
        elif mkdir -p -- "$(dirname -- "$want")" && mv -- "$f" "$want"; then
            msgInfo "  Renamed: ${f#"$SIL_LIBRARY"/} -> ${want#"$SIL_LIBRARY"/}"
        else
            msgWarn "[!] Could not move ${f#"$SIL_LIBRARY"/} to ${want#"$SIL_LIBRARY"/}"
            unset '_silMoved[$f]'
            failed=$(( failed + 1 ))
            continue
        fi
    done < <(listImageFiles)

    ## Folders emptied by moves
    find "$SIL_LIBRARY/images" -mindepth 1 -type d -empty -delete
    (( failed == 0 ))
}

#######################################
# Point tag links at images moved by repairStoredImages. Each link is
# replaced by one renamed for the image's new file (movedLinkName), with
# a new relative target. Links to images that weren't moved are untouched.
# Globals:
#   SIL_LIBRARY, _silMoved
# Outputs:
#   One line per link updated, to STDERR
#######################################
function retargetTagLinks {
    (( ${#_silMoved[@]} )) || return 0
    local link dir target new newLink
    while IFS= read -r link; do
        dir="$(dirname -- "$link")"
        target="$(realpath -m -- "$dir/$(readlink -- "$link")")"
        new="${_silMoved[$target]:-}"
        [[ -n "$new" ]] || continue
        newLink="$dir/$(movedLinkName "${link##*/}" "$target" "$new")"
        rm -f -- "$link"
        [[ -L "$newLink" ]] || ln -s -- "$(relativePath "$dir" "$new")" "$newLink"
        msgInfo "  Updated tag: ${link#"$SIL_LIBRARY"/} -> ${newLink#"$SIL_LIBRARY"/}"
    done < <(find "$SIL_LIBRARY/tags" -type l | sort)
}

#######################################
# Find stored images whose Untagged tag (TAG-03) is wrong: those with no
# user tags and no Untagged tag (eg stored before TAG-03), and those
# with both. One pass over the tags folder, for large libraries. Links
# are matched to images by target, not name.
# Globals:
#   SIL_LIBRARY, _silDateTag, _silUntaggedTag, _silStoredNameRe
# Outputs:
#   One "add <hash>" or "drop <hash>" line per image to STDOUT
#######################################
function untaggedMismatches {
    local root name f
    local -A user=() untagged=()
    root="$(realpath -- "$SIL_LIBRARY/tags")"
    while IFS= read -r name; do
        user[$name]=1
    done < <(find "$root" \( -path "$root/$_silDateTag" -o -path "$root/$_silUntaggedTag" \) \
        -prune -o -type l -printf '%l\n' | sed 's|.*/||')
    if [[ -d "$root/$_silUntaggedTag" ]]; then
        while IFS= read -r name; do
            untagged[$name]=1
        done < <(find "$root/$_silUntaggedTag" -mindepth 1 -maxdepth 1 -type l -printf '%l\n' \
            | sed 's|.*/||')
    fi
    while IFS= read -r f; do
        name="$(basename -- "$f")"
        [[ "$name" =~ $_silStoredNameRe ]] || continue
        if [[ -n "${user[$name]:-}" && -n "${untagged[$name]:-}" ]]; then
            printf 'drop %s\n' "${BASH_REMATCH[1]}"
        elif [[ -z "${user[$name]:-}" && -z "${untagged[$name]:-}" ]]; then
            printf 'add %s\n' "${BASH_REMATCH[1]}"
        fi
    done < <(listImageFiles)
}

#######################################
# Find stored images with no date tag (TAG-02), eg stored by a run that
# failed before dating them. One pass over the date tag, for large
# libraries.
# Globals:
#   SIL_LIBRARY, _silDateTag, _silStoredNameRe
# Outputs:
#   One stored image path per line to STDOUT
#######################################
function undatedImages {
    local root f
    local -A dated=()
    root="$SIL_LIBRARY/tags/$_silDateTag"
    if [[ -d "$root" ]]; then
        root="$(realpath -- "$root")"
        while IFS= read -r f; do
            dated[$f]=1
        done < <(find "$root" -mindepth 3 -maxdepth 3 -type l -printf '%l\n' | sed 's|.*/||')
    fi
    while IFS= read -r f; do
        [[ "${f##*/}" =~ $_silStoredNameRe ]] || continue
        [[ -n "${dated[${f##*/}]:-}" ]] || printf '%s\n' "$f"
    done < <(listImageFiles)
}

#######################################
# Date every image with no date tag (undatedImages) by the day its file
# was stored: its modification time, which storing sets and REBUILD keeps.
# Outputs:
#   How many images were dated, and problems, to STDERR
# Returns:
#   0 on success, 1 if any image could not be dated
#######################################
function repairDateTags {
    local f hash dated=0 rv=0
    while IFS= read -r f; do
        [[ "${f##*/}" =~ $_silStoredNameRe ]] || continue
        hash="${BASH_REMATCH[1]}"
        if dateTagImage "$hash" "$(date -r "$f" '+%Y-%m-%d')"; then
            dated=$(( dated + 1 ))
        else
            rv=1
        fi
    done < <(undatedImages)
    (( dated )) && msgInfo "  Dated $(countOf "$dated" "image with no date tag, by when it was" "images with no date tag, by when they were") stored"
    (( rv )) && msgWarn "[!] Some images could not be given a date tag"
    return "$rv"
}

#######################################
# Correct every stored image's Untagged tag (untaggedMismatches).
# Outputs:
#   How many images were changed, and problems, to STDERR
# Returns:
#   0 on success, 1 if any image could not be tagged
#######################################
function repairUntagged {
    local action hash added=0 dropped=0 rv=0
    while read -r action hash; do
        if [[ "$action" == add ]]; then
            if markUntagged "$hash"; then
                added=$(( added + 1 ))
            else
                rv=1
            fi
        else
            dropUntagged "$hash"
            dropped=$(( dropped + 1 ))
        fi
    done < <(untaggedMismatches)
    (( added )) && msgInfo "  Tagged $_silUntaggedTag: $(countOf "$added" image) with no tags"
    (( dropped )) && msgInfo "  Removed $_silUntaggedTag from $(countOf "$dropped" image) with other tags"
    (( rv )) && msgWarn "[!] Some images could not be tagged $_silUntaggedTag"
    return "$rv"
}

#######################################
# Regenerate the fingerprint index from the stored images. The new index
# is built in the library's temp folder and replaces the old one only
# once complete.
# Globals:
#   SIL_LIBRARY, _silStoredNameRe
# Outputs:
#   Progress and problems to STDERR
# Returns:
#   0 on success, 1 if any stored image could not be fingerprinted;
#   halts (msgError) if the index can't be written
#######################################
function indexRebuild {
    local entries new f name hash fp hex
    local count=0 failed=0
    if ! entries="$(silMktemp)" || ! new="$(silMktemp)"; then
        msgError "[!] Could not write to the library's temp folder: $SIL_LIBRARY/.tmp"
    fi

    msgInfo "Rebuilding fingerprint index"
    while IFS= read -r f; do
        name="$(basename -- "$f")"
        ## Unexpected files are reported by CHECK, not indexed
        [[ "$name" =~ $_silStoredNameRe ]] || continue
        hash="${BASH_REMATCH[1]}"
        ## Audio is matched by ID, never by fingerprint (AUD-02)
        isAudioFile "$f" && continue
        msgStatus "  Fingerprinting $(( count + failed + 1 )): ${f#"$SIL_LIBRARY"/}"
        if ! fp="$(imageFingerprint "$f")" || ! hex="$(fingerprintToHex "$fp")"; then
            msgWarn "[!] Could not fingerprint, left out of the index: ${f#"$SIL_LIBRARY"/}"
            failed=$(( failed + 1 ))
            continue
        fi
        printf '%s %s\n' "$hash" "$hex" >> "$entries"
        count=$(( count + 1 ))
    done < <(listImageFiles)

    indexWriteSorted "$new" < "$entries"
    rm -f -- "$entries"
    placeLibraryFile "$new" "$(indexFile)"
    msgInfo "Fingerprint index rebuilt: $(countOf "$count" image)"
    (( failed == 0 ))
}

#######################################
# Update the sources, local sources, names and pairs files for images moved
# by repairStoredImages, so each keeps its sources, name and pairs under its
# new hash.
# Globals:
#   _silMoved
# Returns:
#   0 on success, 1 if any of the files can't be written
#######################################
function retargetSources {
    (( ${#_silMoved[@]} )) || return 0
    local map old rv=0
    map="$(silMktemp)" || return 1
    for old in "${!_silMoved[@]}"; do
        printf '%s %s\n' "$(basename -- "${old%.*}")" \
            "$(basename -- "${_silMoved[$old]%.*}")" >> "$map"
    done
    sourcesRehash "$map" || rv=1
    namesRehash "$map" || rv=1
    pairsRehash "$map" || rv=1
    rm -f -- "$map"
    return "$rv"
}

#######################################
# Give everything in the library the permissions SHARED calls for, including
# files made earlier or by git. Symbolic modes keep the owner's own access and
# any execute bits, as on git hooks. chmod -R doesn't follow the tag links.
# Globals:
#   SIL_LIBRARY, SIL_SHARED
# Outputs:
#   Progress and problems to STDERR
# Returns:
#   0 on success, 1 if anything could not be changed
#######################################
function repairPermissions {
    local mode="go-rwx" text="owner only"
    if flagIsSet SHARED; then
        mode="go+rX"
        text="everyone"
    fi
    msgInfo "Making library readable by $text"
    if ! chmod -R "$mode" -- "$SIL_LIBRARY"; then
        msgWarn "[!] Could not set permissions on everything in the library"
        return 1
    fi
}

#######################################
# REBUILD (REQ-09): restore missing library files, keep the full paths of
# local sources out of git (localSourcesIgnore), move images from an
# older layout (REQ-05; stopping there if that fails), relink broken tag
# links, repair stored image names and places while keeping their tags,
# sources and pairs, tidy the pairs file (REQ-20), correct the
# Untagged tag (TAG-03), relink the date tag's days, rewrite the list of
# commercial audio (images/.gitignore, REQ-10), regenerate the
# fingerprint index, then apply SHARED to the permissions of everything.
# A library web page is rebuilt if images were moved to a new layout, as
# it finds images by the layout.
# Globals:
#   SIL_LIBRARY
# Outputs:
#   Progress and problems to STDERR
# Returns:
#   0 on success, 1 if anything could not be repaired; halts (msgError)
#   if needed tools are missing
#######################################
function libraryRebuild {
    requireTool convert imagemagick "inspect and fingerprint stored images"
    requireTool findimagedupes findimagedupes "fingerprint stored images"
    requireTool ffmpeg ffmpeg "fingerprint stored animations and videos"
    local rv=0 layout started
    started="$(clockMark)"
    msgInfo "Rebuilding library: $SIL_LIBRARY"
    libraryEnsureFiles "$SIL_LIBRARY"
    ## Made again from the links themselves, when first needed (REQ-22)
    rm -f -- "$(tagListFile)"
    if [[ -e "$(localSourcesFile)" ]] && ! localSourcesIgnore; then
        msgWarn "[!] Could not add $_silLocalSourcesIgnore to $SIL_LIBRARY/.gitignore, so git may share the full paths in it"
        rv=1
    fi
    layout="$(libraryLayout "$SIL_LIBRARY")"
    ## Before repairStoredImages, whose record of moves is only for links
    ## that work when it starts. If the move is incomplete, stop: images
    ## have only been moved by name, so the user can see what to fix
    if ! migrateImageLayout; then
        msgWarn "[!] REBUILD stopped before repairing anything else"
        return 1
    fi
    relinkBrokenTags
    loadMovesJournal
    repairStoredImages || rv=1
    retargetTagLinks
    ## The journal is kept, for the next REBUILD, until sources, names and
    ## pairs follow too. Pairs are only tidied then, as those left with an old
    ## hash would be dropped
    if retargetSources; then
        rm -f -- "$(movesJournal)"
        pairsTidy || rv=1
    else
        rv=1
    fi
    repairDateTags || rv=1
    dropBrokenSeeAlso
    repairUntagged || rv=1
    audioIgnoreRebuild || rv=1
    namesTidy || rv=1
    nameRelinkAll || rv=1
    relinkDays
    indexRebuild || rv=1
    repairPermissions || rv=1
    ## BUILDWEB, if given, builds it once REBUILD is done
    if (( layout != _silImageLayout )) && [[ -d "$SIL_LIBRARY/web" ]] && ! flagIsSet BUILDWEB \
        && layoutProblem "$SIL_LIBRARY" > /dev/null; then
        srcLib "web"
        buildWeb || rv=1
    fi
    msgInfo "REBUILD finished: $(elapsedText "$started")"
    return "$rv"
}

#######################################
# Check the list of commercial audio kept out of git (REQ-10) against the
# stored audio: each commercial file listed, and each line naming a stored
# commercial file or, in a clone, one git left out that tag links still
# reach (linkedAbsentAudio), reported as a note.
# Globals:
#   SIL_LIBRARY, _silAudioIgnoreRe
# Arguments:
#   $1 - Name of an associative array: stored hash -> path in the library
#   $2 - Name of an associative array: stored audio ID -> 1
#   $3 - Name of an associative array to fill with the absent audio
#        (linkedAbsentAudio): ID -> file name
#   $4 - Name of the variable to receive the number of problems found
# Outputs:
#   Problems and notes to STDERR
#######################################
function audioIgnoreCheck {
    local -n _stored="$1" _audio="$2" _absent="$3"
    local _line _id _rel _problems=0 _absentCount=0
    local -A _listed=()
    linkedAbsentAudio _absent
    while IFS= read -r _line; do
        if [[ ! "$_line" =~ $_silAudioIgnoreRe ]]; then
            msgWarn "[!] Unexpected line in images/.gitignore: $_line
    Fix: sil REBUILD rewrites the file"
            _problems=$(( _problems + 1 ))
            continue
        fi
        _id="${BASH_REMATCH[3]}"
        _listed[$_id]=1
        if [[ -n "${_absent[$_id]:-}" ]]; then
            _absentCount=$(( _absentCount + 1 ))
        elif [[ -z "${_audio[$_id]:-}" || "${_stored[$_id]}" != "images$_line" ]]; then
            msgWarn "[!] images/.gitignore lists a file that isn't stored: $_line
    Fix: sil REBUILD removes the line"
            _problems=$(( _problems + 1 ))
        elif ! isCommercialAudio "$SIL_LIBRARY/${_stored[$_id]}"; then
            msgWarn "[!] images/.gitignore lists audio that isn't commercial: ${_stored[$_id]}
    Fix: sil REBUILD removes the line, so git shares it"
            _problems=$(( _problems + 1 ))
        fi
    done < <(audioIgnoreEntries)
    for _id in "${!_audio[@]}"; do
        [[ -n "${_listed[$_id]:-}" ]] && continue
        _rel="${_stored[$_id]}"
        msgStatus "  Checking audio for store markers: $_rel"
        if isCommercialAudio "$SIL_LIBRARY/$_rel"; then
            msgWarn "[!] Commercial audio not listed in images/.gitignore, so git would share it: $_rel
    Fix: sil REBUILD"
            _problems=$(( _problems + 1 ))
        fi
    done
    if (( ${#_listed[@]} )) \
        && ! grep -qxF "images/.gitignore merge=union" -- "$SIL_LIBRARY/.gitattributes" 2> /dev/null; then
        msgWarn "[!] .gitattributes doesn't merge images/.gitignore by union, so git merges may conflict
    Fix: sil REBUILD"
        _problems=$(( _problems + 1 ))
    fi
    (( _absentCount )) && msgNote "[i] $(countOf "$_absentCount" "commercial audio file isn't" "commercial audio files aren't") in this copy of the library, as git leaves such files out (REQ-10)
    Tags, names and sources are kept. To add a file, load it again"
    printf -v "$4" '%s' "$_problems"
}

#######################################
# Check the lines of a sources or local sources file (REQ-05): each a hash
# and its source, for an image that is stored.
# Globals:
#   SIL_LIBRARY
# Arguments:
#   $1 - Name of an associative array whose keys are the hashes stored, or
#        known to be absent (linkedAbsentAudio)
#   $2 - The file; may be missing
#   $3 - Regular expression a source must match in full
#   $4 - Name of the variable to receive the number of problems found
# Outputs:
#   Problems to STDERR
#######################################
function sourceLinesCheck {
    local -n _hashes="$1"
    local _rel="${2#"$SIL_LIBRARY"/}" _re="^([0-9a-f]{40}) $3\$" _line _lineNum=0 _count=0
    local _what="sources" _one="Source"
    [[ "$2" == "$(localSourcesFile)" ]] && _what="local sources" && _one="Full path"
    printf -v "$4" 0
    [[ -f "$2" ]] || return 0
    while IFS= read -r _line || [[ -n "$_line" ]]; do
        _lineNum=$(( _lineNum + 1 ))
        [[ "$_line" == \#* ]] && continue
        if [[ ! "$_line" =~ $_re ]]; then
            msgWarn "[!] Malformed $_what line $_lineNum: $_line
    Fix: correct or remove this line in $_rel"
            _count=$(( _count + 1 ))
        elif [[ -z "${_hashes[${BASH_REMATCH[1]}]:-}" ]]; then
            msgWarn "[!] $_one recorded for an image that isn't stored: $_line
    Fix: if the image was removed on purpose, remove this line from $_rel"
            _count=$(( _count + 1 ))
        fi
    done < "$2"
    printf -v "$4" '%s' "$_count"
}

#######################################
# Check the library for problems (REQ-09), reporting each with a fix.
# Changes nothing.
# Globals:
#   SIL_LIBRARY, _silStoredNameRe, _silSeeAlsoPrefix
# Outputs:
#   Problems and a summary to STDERR
# Returns:
#   0 if no problems were found, 1 otherwise
#######################################
function libraryCheck {
    local problems=0 indexProblems=0 n=0 oldLayout=0
    local -A stored=() indexed=() audio=() absent=() known=()
    local f rel name hash dir expected actual fix idName
    local index line lineNum=0 action added=0 dropped=0 nameProblems ignoreProblems sourceProblems pairProblems
    local -a undated

    msgInfo "Checking library: $SIL_LIBRARY"

    for f in sil.conf .gitignore .gitattributes tags/.gitkeep \
        images/fingerprints.txt images/sources.txt; do
        if [[ ! -e "$SIL_LIBRARY/$f" ]]; then
            msgWarn "[!] Missing library file: $f
    Fix: sil REBUILD adds it"
            problems=$(( problems + 1 ))
        fi
    done

    while IFS= read -r f; do
        rel="${f#"$SIL_LIBRARY"/}"
        n=$(( n + 1 ))
        msgStatus "  Checking $n: $rel"
        name="$(basename -- "$f")"
        if [[ ! "$name" =~ $_silStoredNameRe ]]; then
            msgWarn "[!] Unexpected file in images: $rel
    Fix: move it out of images; to add it to the library, use sil"
            problems=$(( problems + 1 ))
            continue
        fi
        hash="${BASH_REMATCH[1]}"
        expected="images/${hash:0:2}"
        dir="$(dirname -- "$rel")"
        if [[ "$dir" == images/*/* ]]; then
            ## An older layout: summed up below, rather than one per image
            oldLayout=$(( oldLayout + 1 ))
        elif [[ "$dir" != "$expected" ]]; then
            msgWarn "[!] Stored in the wrong folder: $rel
    Fix: sil REBUILD moves it to $expected/, keeping its tags"
            problems=$(( problems + 1 ))
        fi
        actual="$(storedHash "$f")"
        idName=sha1sum
        if isAudioFile "$f"; then
            audio[$hash]=1
            idName="audio ID"
        fi
        if [[ "$actual" != "$hash" ]]; then
            msgWarn "[!] File does not match its name, it may be damaged or edited: $rel
    Its $idName is ${actual:-not readable}
    Fix: if the change was intended, sil REBUILD renames it, keeping its
    tags; otherwise restore it from a backup"
            problems=$(( problems + 1 ))
        fi
        if [[ -n "${stored[$hash]:-}" ]]; then
            msgWarn "[!] Image stored twice: ${stored[$hash]} and $rel
    Fix: sil REBUILD keeps one, moving tags to it"
            problems=$(( problems + 1 ))
        fi
        stored[$hash]="$rel"
    done < <(listImageFiles)

    if (( oldLayout )); then
        msgWarn "[!] $(countOf "$oldLayout" "image is" "images are") stored in the older images/xx/yy/ layout (REQ-05)
    Fix: sil REBUILD moves such images to images/xx/, keeping their tags. First back up
    the library, and update sil on every computer sharing it"
        problems=$(( problems + 1 ))
    elif (( "$(libraryLayout "$SIL_LIBRARY")" != _silImageLayout )); then
        msgWarn "[!] The image layout file is missing or out of date: images/layout.txt
    Fix: sil REBUILD"
        problems=$(( problems + 1 ))
    fi

    audioIgnoreCheck stored audio absent ignoreProblems
    problems=$(( problems + ignoreProblems ))

    index="$(indexFile)"
    if [[ -f "$index" ]]; then
        while IFS= read -r line || [[ -n "$line" ]]; do
            lineNum=$(( lineNum + 1 ))
            [[ "$line" == \#* ]] && continue
            if [[ ! "$line" =~ ^([0-9a-f]{40})\ [0-9a-f]{64}$ ]]; then
                msgWarn "[!] Malformed fingerprint index line $lineNum: $line"
                indexProblems=$(( indexProblems + 1 ))
                continue
            fi
            hash="${BASH_REMATCH[1]}"
            if [[ -n "${indexed[$hash]:-}" ]]; then
                msgWarn "[!] Image listed twice in fingerprint index: $hash"
                indexProblems=$(( indexProblems + 1 ))
            elif [[ -z "${stored[$hash]:-}" ]]; then
                msgWarn "[!] Fingerprint index lists an image that isn't stored: $hash"
                indexProblems=$(( indexProblems + 1 ))
            elif [[ -n "${audio[$hash]:-}" ]]; then
                msgWarn "[!] Fingerprint index lists audio, which has no fingerprint: ${stored[$hash]}"
                indexProblems=$(( indexProblems + 1 ))
            fi
            indexed[$hash]=1
        done < "$index"
    fi
    for hash in "${!stored[@]}"; do
        if [[ -z "${indexed[$hash]:-}" && -z "${audio[$hash]:-}" ]]; then
            msgWarn "[!] Not in fingerprint index: ${stored[$hash]}"
            indexProblems=$(( indexProblems + 1 ))
        fi
    done
    if (( indexProblems )); then
        msgNote "    Fix for fingerprint index problems: sil REBUILD"
        problems=$(( problems + indexProblems ))
    fi

    ## Sources and names of absent commercial audio are kept (REQ-10)
    for hash in "${!stored[@]}" "${!absent[@]}"; do
        # shellcheck disable=SC2034  # Read by the checks below, through its name
        known[$hash]=1
    done
    sourceLinesCheck known "$(sourcesFile)" '.+' sourceProblems
    problems=$(( problems + sourceProblems ))
    sourceLinesCheck known "$(localSourcesFile)" '/.*' sourceProblems
    problems=$(( problems + sourceProblems ))
    if [[ -e "$(localSourcesFile)" ]] \
        && ! grep -qxF -- "$_silLocalSourcesIgnore" "$SIL_LIBRARY/.gitignore" 2> /dev/null; then
        msgWarn "[!] images/localSources.txt isn't listed in .gitignore, so git would share the full paths in it
    Fix: sil REBUILD"
        problems=$(( problems + 1 ))
    fi
    namesCheck known nameProblems
    problems=$(( problems + nameProblems ))
    pairsCheck stored pairProblems
    problems=$(( problems + pairProblems ))

    while IFS= read -r f; do
        fix="remove the link"
        [[ "${f##*/}" == "$_silSeeAlsoPrefix"* ]] && fix="sil REBUILD removes it"
        name="$(readlink -- "$f")"
        name="${name##*/}"
        if [[ "$name" =~ $_silStoredNameRe && "${absent[${BASH_REMATCH[1]}]:-}" == "$name" ]]; then
            ## Commercial audio git left out of this copy: noted above
            continue
        fi
        if [[ "$name" =~ $_silStoredNameRe ]] && findStoredImage "${BASH_REMATCH[1]}" > /dev/null; then
            fix="sil REBUILD points it at its image"
        fi
        msgWarn "[!] Broken tag link: ${f#"$SIL_LIBRARY"/} -> $(readlink -- "$f")
    Fix: $fix"
        problems=$(( problems + 1 ))
    done < <(find "$SIL_LIBRARY/tags" -xtype l 2> /dev/null | sort)

    while read -r action hash; do
        if [[ "$action" == add ]]; then
            added=$(( added + 1 ))
        else
            dropped=$(( dropped + 1 ))
        fi
    done < <(untaggedMismatches)
    if (( added )); then
        msgWarn "[!] $(countOf "$added" "image has no tags, but isn't" "images have no tags, but aren't") tagged $_silUntaggedTag
    Fix: sil REBUILD"
        problems=$(( problems + 1 ))
    fi
    if (( dropped )); then
        msgWarn "[!] $(countOf "$dropped" "image is" "images are") tagged $_silUntaggedTag, but with other tags too
    Fix: sil REBUILD"
        problems=$(( problems + 1 ))
    fi

    mapfile -t undated < <(undatedImages)
    if (( ${#undated[@]} )); then
        msgWarn "[!] $(countOf "${#undated[@]}" "image has" "images have") no date tag (TAG-02)
    Fix: sil REBUILD dates each by when it was stored"
        problems=$(( problems + 1 ))
    fi

    if ! tagListCorrect; then
        msgWarn "[!] The list of tag links differs from the links in tags/ (REQ-22), so earlier
    changes may have missed some, leaving the problems above
    Fix: sil REBUILD makes the list again"
        problems=$(( problems + 1 ))
    fi

    if ! dayLinksCorrect; then
        msgWarn "[!] Date tag next/previous links are out of date (eg after a git merge)
    Fix: sil REBUILD"
        problems=$(( problems + 1 ))
    fi

    if (( problems )); then
        msgWarn "[!] $(countOf "$problems" problem) found in $(countOf "${#stored[@]}" "stored image")"
        return 1
    fi
    msgInfo "No problems found in $(countOf "${#stored[@]}" "stored image")"
}
