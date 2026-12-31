## Tagging - see TAG, UNTAG, LINK and REMAP in docs/parameters.md

srcLib "index"
## Link names (REQ-16), and _silTagLatin1, the letters allowed in tags
srcLib "names"
## Pairs of similar images (REQ-20), which follow an image's removal
srcLib "pairs"
## Fields in tags (TAG-04) and automatic tags (TAG-07)
srcLib "fields"

## Reserved top-level tag for date tags (TAG-02); users can't apply it
declare -g _silDateTag="Date"

## Reserved top-level tag for images with no other tags (TAG-03); kept
## up to date automatically, users can't apply or remove it
declare -g _silUntaggedTag="Untagged"

## Reserved top-level tags that WebSIL offers as tags, to queue SIL
## operations on images rather than tagging them. Never applied as tags.
## Tag -> "what it does|how to do it without WebSIL", for the warning
declare -gA _silOpTags=(
    [SILCOPY]="copy images to another library|put 'COPY <source library> -> <target library>' in a manifest, followed by their hashes"
    [SILMOVE]="move images to another library|put 'MOVE <source library> -> <target library>' in a manifest, followed by their hashes"
    [SILREMOVE]="remove images from the library|use REMOVE with their hashes"
    [SILREFETCH]="fetch images again from their sources|use REFETCH with their hashes"
    [SILMAKEGIF]="export images as animated GIF|use MAKEGIF with each hash"
)

## Set by applyTags: how many tags the image got or already had. Stored images
## given DUPETAG beside it aren't counted
declare -g _silTagsApplied=0

## Tag links made and removed by TAG and UNTAG over the run, for the
## run summary. Tags an image already had, or didn't have, aren't counted
declare -g _silTagsAdded=0 _silTagsRemoved=0

## Start of the name of a "see also" link to a tag folder, eg
## 'See also - Dog' (SEEALSO). Unlike a LINK alias, such a link is a
## pointer, not the same tag: filters don't follow it, and it keeps no
## folder from being pruned. Tag levels may not start with it (parseTags)
declare -g _silSeeAlsoPrefix="See also - "

## Name patterns (for find) of the links between neighbouring days (TAG-02).
## The whole date is matched, as an image may be named eg 'next-door cat'
declare -g _silNextDay='next-[0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9]'
declare -g _silPreviousDay='previous-[0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9]'

## Marker in a library's .tmp folder that its tag tree has been cleaned
## (CLEANTREE) and kept clean since; see syncCleanTree
declare -g _silCleanTreeFile="cleantree"

## File of tag remaps in a library (REMAP), kept for hand editing
declare -g _silRemapFile="RemappedTags.txt"

## Remaps in force, keyed by lowercase source tag: the target tag, and the
## source as written. _silRemapsLibrary is the library they were read from
declare -gA _silRemaps=()
declare -gA _silRemapSource=()
declare -g _silRemapsLibrary=""

#######################################
# Split a TAG value into tag paths. The value is first converted to NFC
# (nfcText). Tags are separated by commas; levels
# within a tag by '/' or ':'. Whitespace around each tag and level is
# removed, as are empty levels, and within a level any run of whitespace
# becomes one space (squeezeSpaces). Levels keep only the characters
# allowed in tags (TAG-03): letters (ASCII and Latin-1 accented), digits,
# space, '_' and '-'; a tag changed by this, beyond its whitespace, is
# warned about. A tag with a level
# left empty (eg '.', '..' or '!!') is left out, so a tag can never
# reach outside the tags folder, as is one with a level starting like a
# "see also" link (_silSeeAlsoPrefix), which it could be mistaken for.
#   'Humor , Animal:Mammal/ Dog' -> 'Humor' and 'Animal/Mammal/Dog'
#   'Big  red  thing' -> 'Big red thing'
#   'Fun!' -> 'Fun', with a warning
# Globals:
#   _silTagLatin1, _silSeeAlsoPrefix
# Arguments:
#   $1 - TAG value
# Outputs:
#   One tag path per line to STDOUT, levels joined with '/'; warnings
#   to STDERR
# Returns:
#   0 on success; 1 if any tag was left out
#######################################
function parseTags {
    local LC_ALL=C.UTF-8
    local value tag level clean path given rv=0
    local -a tags levels
    nfcText "$1" value
    IFS=',' read -r -a tags <<< "$value"
    for tag in "${tags[@]}"; do
        IFS='/:' read -r -a levels <<< "$tag"
        path=""
        given=""
        for level in "${levels[@]}"; do
            squeezeSpaces "$level" level
            [[ -z "$level" ]] && continue
            given="${given:+$given/}$level"
            ## Dropping a character may leave spaces either side of it
            squeezeSpaces "${level//[^a-zA-Z0-9 _${_silTagLatin1}-]/}" clean
            if [[ -z "$clean" ]]; then
                msgWarn "[!] Tag '$(trim "$tag")' ignored: '$level' has no characters allowed in tags (letters, digits, space, _ and -)"
                rv=1
                continue 2
            fi
            if [[ "${clean,,}" == "${_silSeeAlsoPrefix,,}"* ]]; then
                msgWarn "[!] Tag '$(trim "$tag")' ignored: '${_silSeeAlsoPrefix% }' starts the names of SEEALSO links, so can't start a tag"
                rv=1
                continue 2
            fi
            path="${path:+$path/}$clean"
        done
        [[ "$path" != "$given" ]] && msgWarn "[!] Tag '$given' renamed to '$path'"
        [[ -n "$path" ]] && printf '%s\n' "$path"
    done
    return "$rv"
}

#######################################
# Find the entry in a folder whose name matches a tag level
# case-insensitively: a tag folder, or a link to one (LINK). Whitespace
# in the entry's name is squeezed first, so a folder made before tags
# were (eg 'Big  red  thing') is still found by its tag, not duplicated.
# Arguments:
#   $1 - Folder to look in
#   $2 - Tag level, eg Dog
# Outputs:
#   The entry's path (not resolved) to STDOUT
# Returns:
#   0 if found, 1 otherwise
#######################################
function tagEntry {
    ## Case-insensitive for accented letters too
    local LC_ALL=C.UTF-8
    local entry name
    for entry in "$1"/*/; do
        entry="${entry%/}"
        squeezeSpaces "${entry##*/}" name
        if [[ "${name,,}" == "${2,,}" && -d "$entry" ]]; then
            printf '%s\n' "$entry"
            return 0
        fi
    done
    return 1
}

#######################################
# Find or create the folder for a tag path. Each level reuses an existing
# folder whose name matches case-insensitively, keeping its original
# case; otherwise a folder is created with the case given.
# Globals:
#   SIL_LIBRARY
# Arguments:
#   $1 - Tag path, eg Animal/Dog
#   $2 - 'find' to only find an existing folder, creating nothing
# Outputs:
#   The folder's physical path (symlinks resolved) to STDOUT
# Returns:
#   0 on success; 1 if a folder can't be created, or with 'find', doesn't
#   exist
#######################################
function tagFolder {
    local dir="$SIL_LIBRARY/tags" level found
    local -a levels
    IFS='/' read -r -a levels <<< "$1"
    for level in "${levels[@]}"; do
        if found="$(tagEntry "$dir" "$level")"; then
            dir="$found"
        elif [[ "${2:-}" == find ]]; then
            return 1
        else
            dir="$dir/$level"
            mkdir -p -- "$dir" || return 1
        fi
    done
    realpath -- "$dir"
}

#######################################
# Tag a stored image: link to it from the tag's folder (TAG-01). The link
# is named after the image file and points to it by relative path.
# Existing links are left as they are.
# Globals:
#   SIL_LIBRARY
# Arguments:
#   $1 - Image hash
#   $2 - Tag path, eg Animal/Dog
#   $3 - Optional: variable to set to the tag the link is in, as the
#        library has it (tagPathOf), eg Animal/Dog for animal/puppy with
#        LINK 'Animal/Puppy -> Animal/Dog'
# Returns:
#   0 on success, 1 if the image isn't stored or the link can't be made
#######################################
function tagImage {
    local _dir
    _dir="$(tagFolder "$2")" || return 1
    [[ -n "${3:-}" ]] && tagPathOf "$_dir" "$3"
    linkImageInto "$1" "$_dir"
}

#######################################
# The tag a tag folder holds: its path below the tags folder, with the
# case of the folders on disk.
# Globals:
#   SIL_LIBRARY
# Arguments:
#   $1 - Tag folder's physical path (tagFolder)
#   $2 - Variable to set to the tag path, eg Animal/Dog
#######################################
function tagPathOf {
    local _root
    _root="$(realpath -- "$SIL_LIBRARY/tags")"
    printf -v "$2" '%s' "${1#"$_root"/}"
}

#######################################
# The name a stored image's tag links are given: its user-set name
# (REQ-16, nameLinkFor), or else its stored file name. A link is only ever
# taken for an image's by its target; the name is where to look first
# (imageLinks, imageLinkIn).
# Arguments:
#   $1 - Stored image path, or file name
# Outputs:
#   Link name to STDOUT
#######################################
function imageLinkName {
    local name
    nameLinkFor "$1" name
    printf '%s\n' "$name"
}

#######################################
# Name a link should take when its image's stored file is renamed (eg by
# REBUILD or REPLACE). A link named after the old file takes the new
# file's name; any other name keeps its stem, with the new suffix.
# Arguments:
#   $1 - Link name
#   $2 - Old stored file name (or path)
#   $3 - New stored file name (or path)
# Outputs:
#   The new link name to STDOUT
#######################################
function movedLinkName {
    if [[ "$1" == "${2##*/}" ]]; then
        imageLinkName "$3"
    else
        printf '%s.%s\n' "${1%.*}" "${3##*.}"
    fi
}

#######################################
# Find a stored image's link in one folder, whatever the link is named:
# the one whose target names the image's stored file. Broken links count,
# so one left by a move is still found. The link under the image's usual
# name (imageLinkName) is checked first, so a large folder (eg Untagged)
# is only searched when that is missing.
# Arguments:
#   $1 - Folder (physical path)
#   $2 - Stored image path
# Outputs:
#   The link path to STDOUT, if found
# Returns:
#   0 if found, 1 otherwise
#######################################
function imageLinkIn {
    local file="${2##*/}" link
    link="$1/$(imageLinkName "$2")"
    if [[ -L "$link" && "$(readlink -- "$link")" == */"$file" ]]; then
        printf '%s\n' "$link"
        return 0
    fi
    link="$(find "$1" -mindepth 1 -maxdepth 1 -type l -lname "*/$file" -print -quit 2> /dev/null)"
    [[ -n "$link" ]] && printf '%s\n' "$link"
}

#######################################
# Pattern matching the names of links to stored files, which end in a suffix
# SIL stores files with, eg '.jpg'. No tag does, as tags can't hold a '.'
# (parseTags).
# Globals:
#   _silImageSuffix, _silAudioSuffix
# Arguments:
#   $1 - Name of the variable to receive the pattern, for [[ == ]]
#######################################
function fileLinkPattern {
    local IFS='|'
    local -a _suffixes=("${_silImageSuffix[@]}" "${_silAudioSuffix[@]}")
    printf -v "$1" '*.@(%s)' "${_suffixes[*]}"
}

#######################################
# List links in a folder and those below it, choosing by name alone: links
# named like one of a given image's, and those not named like a stored file's,
# which may point to tag folders. Links to folders aren't followed.
# Not done with find, which asks what each entry is, to know which are
# folders. NFS often can't tell without a request for each, so that takes many
# seconds in a large library. Here the names tell, and only folders are asked
# about.
# Arguments:
#   $1 - Folder
#   $2 - Pattern of the names of links to stored files (fileLinkPattern)
#   $3 - Name of the image's links (optional)
#   $4 - Image hash, as its links may be named instead (optional)
# Outputs:
#   One link path per line to STDOUT
#######################################
function walkTagLinks {
    ## Bytes match faster than characters, and whole paths faster than names
    ## cut from them, which counts with thousands of links
    local LC_ALL=C entry
    for entry in "$1"/*; do
        # shellcheck disable=SC2053 # $2 is a pattern
        if [[ "$entry" == $2 ]]; then
            [[ -n "${3:-}" && ( "$entry" == "$1/$3" || "$entry" == "$1/$4".* ) && -L "$entry" ]] \
                && printf '%s\n' "$entry"
        elif [[ -L "$entry" ]]; then
            printf '%s\n' "$entry"
        elif [[ -d "$entry" ]]; then
            walkTagLinks "$entry" "$2" "${3:-}" "${4:-}"
        fi
    done
    return 0
}

#######################################
# Find all of a stored image's links in a folder and those below it, usually
# the whole tag tree. Reading every link of a large library takes many seconds
# over a network, so only links with the name the image's should have
# (nameLinkFor), or its hash, are read. If it has none at all, every link is.
# So if only some of an image's links have another name (eg after a git merge
# of names), those are missed until REBUILD renames them; ask for 'all' where
# that would lose a tag. Search the whole tree where possible: finding the date
# tag shows that the names can be trusted.
# Broken links count, so an image's links can be found after its file is gone.
# Arguments:
#   $1 - Folder (physical path)
#   $2 - Stored image path, or file name
#   $3 - 'all' to find links with any name, though others were found by name
#        (optional)
# Outputs:
#   One link path per line to STDOUT
#######################################
function imageLinks {
    local file="${2##*/}" files name link links=""
    if [[ "${3:-}" != all ]]; then
        nameLinkFor "$file" name
        fileLinkPattern files
        links="$(walkTagLinks "$1" "$files" "$name" "${file%%.*}" | while IFS= read -r link; do
            # shellcheck disable=SC2053 # $files is a pattern
            [[ "${link##*/}" == $files && "$(readlink -- "$link")" == */"$file" ]] \
                && printf '%s\n' "$link"
        done)" || true
    fi
    [[ -n "$links" ]] || links="$(find "$1" -type l -lname "*/$file")"
    [[ -z "$links" ]] || printf '%s\n' "$links"
}

#######################################
# Link a stored image into a folder (imageLinkName), by relative path.
# If the folder already has a link to the image, it is left as it is.
# Arguments:
#   $1 - Image hash
#   $2 - Folder (physical path, symlinks resolved)
# Returns:
#   0 on success, 1 if the image isn't stored or the link can't be made
#######################################
function linkImageInto {
    local image
    image="$(findStoredImage "$1")" || return 1
    image="$(realpath -- "$image")"
    imageLinkIn "$2" "$image" > /dev/null && return 0
    ln -s -- "$(relativePath "$2" "$image")" "$2/$(imageLinkName "$image")"
}

#######################################
# Today's date, as YYYY-MM-DD in local time. Tests may set _silToday.
# Outputs:
#   Date to STDOUT
#######################################
function todayDate {
    if [[ -n "${_silToday:-}" ]]; then
        printf '%s\n' "$_silToday"
    else
        date '+%Y-%m-%d'
    fi
}

#######################################
# List the day folders of the date tag, oldest first.
# Globals:
#   SIL_LIBRARY, _silDateTag
# Outputs:
#   One physical path per line to STDOUT
#######################################
function dateDayFolders {
    [[ -d "$SIL_LIBRARY/tags/$_silDateTag" ]] || return 0
    find "$(realpath -- "$SIL_LIBRARY/tags/$_silDateTag")" -mindepth 2 -maxdepth 2 -type d \
        -name '[0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9]' | LC_ALL=C sort
}

#######################################
# Link two day folders as neighbours: <earlier>/next-<later> and
# <later>/previous-<earlier>, replacing any next/previous links they had.
# Globals:
#   _silNextDay, _silPreviousDay
# Arguments:
#   $1 - Earlier day folder
#   $2 - Later day folder
#######################################
function linkDays {
    local a="$1" b="$2"
    find "$a" -maxdepth 1 -type l -name "$_silNextDay" -delete
    find "$b" -maxdepth 1 -type l -name "$_silPreviousDay" -delete
    ln -s -- "$(relativePath "$a" "$b")" "$a/next-$(basename -- "$b")"
    ln -s -- "$(relativePath "$b" "$a")" "$b/previous-$(basename -- "$a")"
}

#######################################
# Give a newly stored image its date tag (TAG-02): a link in
# tags/Date/YYYY/YYYY-MM-DD/, for today unless a day is given. A new day
# folder is linked into the chain of days, between the nearest earlier
# and later days.
# Globals:
#   SIL_LIBRARY, _silDateTag
# Arguments:
#   $1 - Image hash
#   $2 - Day as YYYY-MM-DD (optional, default today)
# Returns:
#   0 on success, 1 if the link can't be made
#######################################
function dateTagImage {
    local day dir d prev="" next=""
    day="${2:-$(todayDate)}"
    dir="$SIL_LIBRARY/tags/$_silDateTag/${day:0:4}/$day"
    if [[ ! -d "$dir" ]]; then
        mkdir -p -- "$dir" || return 1
        dir="$(realpath -- "$dir")"
        while IFS= read -r d; do
            [[ "$d" == "$dir" ]] && continue
            if [[ "$(basename -- "$d")" < "$day" ]]; then
                prev="$d"
            elif [[ -z "$next" ]]; then
                next="$d"
            fi
        done < <(dateDayFolders)
        [[ -n "$prev" ]] && linkDays "$prev" "$dir"
        [[ -n "$next" ]] && linkDays "$dir" "$next"
    fi
    linkImageInto "$1" "$(realpath -- "$dir")"
}

#######################################
# The next/previous links the chain of day folders should have.
# Outputs:
#   One "<link path> <relative target>" line per link to STDOUT
#######################################
function expectedDayLinks {
    local prev="" d
    while IFS= read -r d; do
        if [[ -n "$prev" ]]; then
            printf '%s %s\n' "$prev/next-$(basename -- "$d")" "$(relativePath "$prev" "$d")"
            printf '%s %s\n' "$d/previous-$(basename -- "$prev")" "$(relativePath "$d" "$prev")"
        fi
        prev="$d"
    done < <(dateDayFolders)
}

#######################################
# Test whether a stored image has a date tag (TAG-02).
# Globals:
#   SIL_LIBRARY, _silDateTag
# Arguments:
#   $1 - Image hash
# Returns:
#   0 if it has, 1 if not or the image isn't stored
#######################################
function hasDateTag {
    local image root
    image="$(findStoredImage "$1")" || return 1
    root="$SIL_LIBRARY/tags/$_silDateTag"
    [[ -d "$root" ]] || return 1
    [[ -n "$(imageLinks "$(realpath -- "$root")" "$image")" ]]
}

#######################################
# Date a stored image found again (eg a DUPE or REFETCHED) that has no date tag, as
# the run that stored it failed before dating it: today's date tag, and
# Untagged (TAG-03) if it has no user tags. Without this, a retry would
# leave it undated, as a DUPE is never dated.
# Globals:
#   _silUntaggedTag
# Arguments:
#   $1 - Image hash
# Outputs:
#   What was done, and problems, to STDERR
# Returns:
#   0 on success or if it was dated already, 1 if a tag can't be made
#######################################
function dateIfUndated {
    local day
    hasDateTag "$1" && return 0
    day="$(todayDate)"
    if ! dateTagImage "$1" "$day"; then
        msgWarn "[!] Could not apply the date tag"
        return 1
    fi
    msgInfo "  Dated $day, as it had no date tag"
    hasUserTags "$1" && return 0
    if ! markUntagged "$1"; then
        msgWarn "[!] Could not apply the $_silUntaggedTag tag"
        return 1
    fi
    msgInfo "  Tagged: $_silUntaggedTag"
}

#######################################
# The next/previous links the day folders actually have.
# Globals:
#   SIL_LIBRARY, _silDateTag, _silNextDay, _silPreviousDay
# Outputs:
#   One "<link path> <target>" line per link to STDOUT
#######################################
function actualDayLinks {
    [[ -d "$SIL_LIBRARY/tags/$_silDateTag" ]] || return 0
    find "$(realpath -- "$SIL_LIBRARY/tags/$_silDateTag")" -mindepth 3 -maxdepth 3 \
        -type l \( -name "$_silNextDay" -o -name "$_silPreviousDay" \) -printf '%p %l\n'
}

#######################################
# Test whether the day folders' next/previous links are as they should
# be (eg not after a git merge of two clones that each added a day).
# Returns:
#   0 if correct, 1 otherwise
#######################################
function dayLinksCorrect {
    [[ "$(expectedDayLinks | LC_ALL=C sort)" == "$(actualDayLinks | LC_ALL=C sort)" ]]
}

#######################################
# Remake every next/previous link between day folders.
# Globals:
#   SIL_LIBRARY, _silDateTag, _silNextDay, _silPreviousDay
#######################################
function relinkDays {
    local prev="" d
    while IFS= read -r d; do
        find "$d" -maxdepth 1 -type l \( -name "$_silNextDay" -o -name "$_silPreviousDay" \) -delete
    done < <(dateDayFolders)
    while IFS= read -r d; do
        [[ -n "$prev" ]] && linkDays "$prev" "$d"
        prev="$d"
    done < <(dateDayFolders)
}

#######################################
# The reserved tag a tag path falls under, if any: the date tag (TAG-02),
# the Untagged tag (TAG-03), or the operation tags of WebSIL (SILCOPY,
# SILMOVE, SILREMOVE, SILREFETCH), matched case-insensitively.
# Globals:
#   _silDateTag, _silUntaggedTag, _silOpTags
# Arguments:
#   $1 - Tag path, eg Date/2026
# Outputs:
#   The reserved tag's name to STDOUT
# Returns:
#   0 if reserved, 1 otherwise
#######################################
function reservedTag {
    local top="${1%%/*}" reserved
    for reserved in "$_silDateTag" "$_silUntaggedTag" "${!_silOpTags[@]}"; do
        if [[ "${top,,}" == "${reserved,,}" ]]; then
            printf '%s\n' "$reserved"
            return 0
        fi
    done
    return 1
}

#######################################
# Split a TAG or UNTAG value into tag paths (parseTags), each changed to
# what it is remapped to (REMAP) and listed once, leaving out any the user
# may not use: the reserved tags (reservedTag), and tags parseTags leaves
# out.
# Globals:
#   _silDateTag, _silOpTags, _silRemaps
# Arguments:
#   $1 - TAG or UNTAG value
#   $2 - 'TAG' (default) or 'UNTAG', for the warnings given
# Outputs:
#   One tag path per line to STDOUT; warnings for any left out to STDERR
# Returns:
#   0 if every tag was usable, 1 if any was left out
#######################################
function parseUserTags {
    local LC_ALL=C.UTF-8
    local tags tag reserved op rv=0
    local -A seen=()
    tags="$(parseTags "$1")" || rv=1
    while IFS= read -r tag; do
        [[ -n "$tag" ]] || continue
        tag="$(remapTag "$tag")" || msgWarn "[!] Remaps of tag '$tag' loop; not remapped"
        [[ -n "${seen[${tag,,}]:-}" ]] && continue
        seen[${tag,,}]=1
        if reserved="$(reservedTag "$tag")"; then
            if [[ "$reserved" == "$_silDateTag" ]]; then
                msgWarn "[!] '$_silDateTag' is reserved for automatic date tags - ignored: $tag"
            elif [[ -n "${_silOpTags[$reserved]:-}" ]]; then
                op="${_silOpTags[$reserved]}"
                msgWarn "[!] '$reserved' is reserved for WebSIL, to ${op%%|*} - ignored: $tag
    It can only be a tag below another, eg Misc/$reserved. Otherwise, ${op#*|}"
            elif [[ "${2:-TAG}" == UNTAG ]]; then
                msgWarn "[!] '$reserved' is added and removed automatically - ignored. To remove all tags from an image, use 'UNTAG=*'"
            else
                msgWarn "[!] '$reserved' is a reserved tag - if you wish to remove all tags from an image, use 'UNTAG=*'"
            fi
            rv=1
            continue
        fi
        printf '%s\n' "$tag"
    done <<< "$tags"
    return "$rv"
}

#######################################
# Give a stored image tags ready to use (parseUserTags), for applyTags. If it
# is given any, it loses its Untagged tag (TAG-03), and with CLEANTREE any
# redundant parent tags.
# Globals:
#   SIL_CLEANTREE; adds the links made to _silTagsAdded
# Arguments:
#   $1 - Image hash
#   $2 - Tag paths, one per line
#   $3 - Name of the variable to receive how many tags the image got or
#        already had
#   $4 - 'also' if it isn't the image being loaded, so messages name it,
#        or 'quiet' to show only problems, naming it too (optional)
# Outputs:
#   The tags, as the library has them (after REMAP, LINK and the case of
#   existing folders), marking any the image already had '(existed)', and
#   problems, to STDERR
# Returns:
#   0 on success, 1 if any tag could not be applied
#######################################
function applyTagList {
    local _tag _link _existed _shown _applied="" _count=0 _rv=0
    local -A _seen=()
    while IFS= read -r _tag; do
        [[ -n "$_tag" ]] || continue
        _existed=""
        _link="$(tagLinkPath "$1" "$_tag")" && [[ -L "$_link" ]] && _existed=" (existed)"
        if tagImage "$1" "$_tag" _shown; then
            ## Two tags given may be one folder, eg an alias and its target
            [[ -n "${_seen[$_shown]:-}" ]] && continue
            _seen[$_shown]=1
            _applied="${_applied:+$_applied, }$_shown$_existed"
            _count=$(( _count + 1 ))
            [[ -z "$_existed" ]] && _silTagsAdded=$(( _silTagsAdded + 1 ))
        else
            msgWarn "[!] Could not apply tag${4:+ to ${1:0:12}}: $_tag"
            _rv=1
        fi
    done <<< "$2"
    if (( _count )); then
        if [[ "${4:-}" == quiet ]]; then
            :
        elif [[ -n "${4:-}" ]]; then
            msgInfo "  Also tagged ${1:0:12}: $_applied"
        else
            msgInfo "  Tagged: $_applied"
        fi
        dropUntagged "$1"
        flagIsSet CLEANTREE && cleanImageTags "$1"
    fi
    printf -v "$3" '%s' "$_count"
    return "$_rv"
}

#######################################
# Apply every tag in SIL_TAG to a stored image, its fields filled from the
# image (TAG-04), and for a newly stored or REFETCHED image the automatic
# tags for its kind (TAG-07), then DUPETAG if it was stored despite a similar
# fingerprint (REQ-05). The stored images it resembles are given that DUPETAG
# too, and no other tag. Its fields are filled once, from the new image, so that
# they share a folder. An image given any tag loses its Untagged tag (TAG-03). A
# tag with a field refused is left out, and recorded in _silTagFieldFault
# (BADTAGFIELD).
# Globals:
#   SIL_TAG, SIL_*AUTOTAG, SIL_DUPETAG, _silDupeRejected; sets
#   _silTagsApplied, adds to _silTagsAdded and
#   _silTagFieldFault
# Arguments:
#   $1 - Image hash
#   $2 - 'new' if the image has just been stored or REFETCHED, for
#        automatic tags
# Outputs:
#   Applied tags (applyTagList) and problems, to STDERR
# Returns:
#   0 on success, 1 if any tag could not be applied
#######################################
function applyTags {
    local tags rv=0 given="" auto="" doubt="" param var similar
    # shellcheck disable=SC2034  # The count is only wanted for the new image
    local ignored
    _silTagsApplied=0
    if [[ "${2:-}" == new ]] && fieldsFor "$1" \
        && param="$(autoFieldParam "$_silFieldFileKind" TAG)"; then
        var="SIL_$param"
        expandFieldTags "${!var}" "$1" AUTO auto || rv=1
    fi
    if [[ "${2:-}" == new && -n "${SIL_DUPETAG:-}" ]] && (( ${#_silDupeRejected[@]} )); then
        expandFieldTags "$SIL_DUPETAG" "$1" AUTO doubt || rv=1
        auto+="${auto:+${doubt:+,}}$doubt"
    fi
    if [[ -n "${SIL_TAG:-}" ]]; then
        expandFieldTags "$SIL_TAG" "$1" TAG given || rv=1
    fi
    [[ -n "$given" || -n "$auto" ]] || return "$rv"
    syncRemaps || rv=1
    tags="$(parseUserTags "$given${given:+${auto:+,}}$auto" TAG)" || rv=1
    applyTagList "$1" "$tags" _silTagsApplied || rv=1
    [[ -n "$doubt" ]] || return "$rv"

    ## Any problem with these tags was reported above, for the new image
    tags="$(parseUserTags "$doubt" TAG 2> /dev/null)"
    for similar in "${_silDupeRejected[@]}"; do
        ## confirmMatch has warned of a missing file, which can't be linked
        findStoredImage "$similar" > /dev/null || continue
        applyTagList "$similar" "$tags" ignored also || rv=1
    done
    return "$rv"
}

#######################################
# Give a stored image the Untagged tag (TAG-03).
# Globals:
#   SIL_LIBRARY, _silUntaggedTag
# Arguments:
#   $1 - Image hash
# Returns:
#   0 on success, 1 if the image isn't stored or the link can't be made
#######################################
function markUntagged {
    local dir="$SIL_LIBRARY/tags/$_silUntaggedTag"
    mkdir -p -- "$dir" || return 1
    linkImageInto "$1" "$(realpath -- "$dir")"
}

#######################################
# Remove the Untagged tag (TAG-03) from a stored image, if it has it. The
# folder is removed if left empty; it can't be a LINK target, so the
# fuller checks of pruneTagFolder aren't needed.
# Globals:
#   _silUntaggedTag
# Arguments:
#   $1 - Image hash
#######################################
function dropUntagged {
    local link
    link="$(tagLinkPath "$1" "$_silUntaggedTag")" && [[ -L "$link" ]] || return 0
    rm -f -- "$link"
    rmdir -- "$(dirname -- "$link")" 2> /dev/null || true
}

#######################################
# Find a stored image's links in user tags: every tag except the date
# and Untagged tags. Links through a LINK alias aren't followed, so each
# tag is found once, at its real folder (imageLinks).
# Globals:
#   SIL_LIBRARY, _silDateTag, _silUntaggedTag
# Arguments:
#   $1 - Image hash
# Outputs:
#   One link path (physical) per line to STDOUT
# Returns:
#   0 on success, 1 if the image isn't stored
#######################################
function userTagLinks {
    local image root link
    image="$(findStoredImage "$1")" || return 1
    root="$(realpath -- "$SIL_LIBRARY/tags")"
    while IFS= read -r link; do
        [[ "$link" == "$root/$_silDateTag"/* || "$link" == "$root/$_silUntaggedTag"/* ]] \
            || printf '%s\n' "$link"
    done < <(imageLinks "$root" "$image")
}

#######################################
# Test whether a stored image has any user tag (userTagLinks).
# Arguments:
#   $1 - Image hash
# Returns:
#   0 if it has, 1 otherwise
#######################################
function hasUserTags {
    [[ -n "$(userTagLinks "$1")" ]]
}

#######################################
# Test whether a folder is a day folder of the date tag (TAG-02).
# Globals:
#   SIL_LIBRARY, _silDateTag
# Arguments:
#   $1 - Folder (physical path)
# Returns:
#   0 if a day folder, 1 otherwise
#######################################
function isDayFolder {
    local root
    root="$(realpath -- "$SIL_LIBRARY/tags/$_silDateTag" 2> /dev/null)" || return 1
    [[ "$1" =~ ^"$root"/[0-9]{4}/[0-9]{4}-[0-9]{2}-[0-9]{2}$ ]]
}

#######################################
# Test whether a tag folder is empty but for links that keep no folder:
# "see also" links (SEEALSO) and, in a day folder, its next/previous links.
# Globals:
#   _silSeeAlsoPrefix, _silNextDay, _silPreviousDay
# Arguments:
#   $1 - Tag folder (physical path)
# Returns:
#   0 if empty, 1 otherwise
#######################################
function isTagFolderEmpty {
    local -a ignore=(-name "$_silSeeAlsoPrefix*")
    isDayFolder "$1" && ignore=(-name "$_silNextDay" -o -name "$_silPreviousDay")
    [[ -z "$(find "$1" -mindepth 1 -maxdepth 1 ! \( -type l \( "${ignore[@]}" \) \) -print -quit)" ]]
}

#######################################
# List the links in the tag tree that may point to tag folders (LINK and
# SEEALSO), outside the date tag, by name (walkTagLinks).
# Globals:
#   _silDateTag
# Arguments:
#   $1 - The library's tags folder (physical path)
# Outputs:
#   One link path per line to STDOUT
#######################################
function tagFolderLinks {
    local files link
    fileLinkPattern files
    while IFS= read -r link; do
        [[ "$link" == "$1/$_silDateTag"/* ]] || printf '%s\n' "$link"
    done < <(walkTagLinks "$1" "$files")
}

#######################################
# Remove tag folders left empty (eg by UNTAG or REMOVE), then any
# parents left empty, up to the tags folder. A folder that a LINK points
# to is kept, so the link isn't broken. "See also" links (SEEALSO) count
# for neither: a folder holding only them is empty, and is removed with
# them, and links to a removed folder are removed too, which may leave
# their own folders empty in turn. A day folder of the date tag counts
# as empty when only its next/previous links remain; the chain of days
# is then relinked around it.
# The tree is only searched for links once a folder is found to be empty, and
# once however many are: give all the folders of an operation in one call.
# Globals:
#   SIL_LIBRARY, _silSeeAlsoPrefix, _silNextDay, _silPreviousDay
# Arguments:
#   $@ - Tag folders (physical paths)
#######################################
function pruneTagFolder {
    local dir link root targets="" searched=0 relink=0 removed=0
    local -a aliases=() seeAlso=() emptied=()
    root="$(realpath -- "$SIL_LIBRARY/tags")"
    for dir in "$@"; do
        while [[ "$dir" == "$root"/* && -d "$dir" ]]; do
            isTagFolderEmpty "$dir" || break
            if (( ! searched )); then
                while IFS= read -r link; do
                    if [[ "${link##*/}" == "$_silSeeAlsoPrefix"* ]]; then
                        seeAlso+=("$link")
                    else
                        aliases+=("$link")
                    fi
                done < <(tagFolderLinks "$root")
                ## Fails if any is broken, but still gives the rest
                targets="$(printf '%s\0' "${aliases[@]}" | xargs -0 realpath -- 2> /dev/null)" || true
                searched=1
            fi
            grep -qxF -- "$dir" <<< "$targets" && break
            isDayFolder "$dir" && relink=1
            find "$dir" -mindepth 1 -maxdepth 1 -type l \( -name "$_silSeeAlsoPrefix*" \
                -o -name "$_silNextDay" -o -name "$_silPreviousDay" \) -delete
            rmdir -- "$dir" 2> /dev/null || break
            removed=1
            dir="$(dirname -- "$dir")"
        done
    done
    (( relink )) && relinkDays
    (( removed )) || return 0
    for link in "${seeAlso[@]}"; do
        [[ -L "$link" && ! -e "$link" ]] || continue
        rm -f -- "$link"
        emptied+=("$(dirname -- "$link")")
    done
    (( ${#emptied[@]} )) && pruneTagFolder "${emptied[@]}"
    return 0
}

#######################################
# Path of a stored image's link in an existing tag's folder: the link it
# has there (imageLinkIn), or else the path a new link would have.
# Nothing is created.
# Arguments:
#   $1 - Image hash
#   $2 - Tag path, eg Animal/Dog
# Outputs:
#   The link path to STDOUT
# Returns:
#   0 on success, 1 if the tag folder doesn't exist or the image isn't
#   stored
#######################################
function tagLinkPath {
    local dir image
    dir="$(tagFolder "$2" find)" || return 1
    image="$(findStoredImage "$1")" || return 1
    imageLinkIn "$dir" "$image" || printf '%s\n' "$dir/$(imageLinkName "$image")"
}

#######################################
# Remove a tag from a stored image: its link in the tag's folder. Tags
# below it (eg Animal/Dog for Animal) are not affected. A folder left
# empty is removed (pruneTagFolder).
# Globals:
#   SIL_LIBRARY
# Arguments:
#   $1 - Image hash
#   $2 - Tag path, eg Animal/Dog
#   $3 - Optional: variable to set to the tag removed, as the library has
#        it (tagPathOf)
# Returns:
#   0 if removed, 1 if the image didn't have the tag
#######################################
function untagImage {
    local _link
    _link="$(tagLinkPath "$1" "$2")" && [[ -L "$_link" ]] || return 1
    rm -f -- "$_link"
    [[ -n "${3:-}" ]] && tagPathOf "$(dirname -- "$_link")" "$3"
    pruneTagFolder "$(dirname -- "$_link")"
}

#######################################
# Remove every tag in SIL_UNTAG from a stored image, its fields filled from
# the image (TAG-04). '*' removes all of its tags, except its date tag. An
# image left with no tags is given the Untagged tag (TAG-03).
# Globals:
#   SIL_UNTAG, SIL_LIBRARY; adds to _silTagsRemoved
# Arguments:
#   $1 - Image hash
# Outputs:
#   Removed tags, as the library has them (tagPathOf), tags the image
#   didn't have, and problems, to STDERR
# Returns:
#   0 on success, 1 if any tag could not be used
#######################################
function applyUntags {
    local tags tag link root shown rv=0 removed="" absent="" given
    local -a emptied=()
    [[ -n "${SIL_UNTAG:-}" ]] || return 0
    if [[ ",$SIL_UNTAG," =~ ,[[:space:]]*\*[[:space:]]*, ]]; then
        root="$(realpath -- "$SIL_LIBRARY/tags")"
        while IFS= read -r link; do
            [[ -n "$link" ]] || continue
            rm -f -- "$link"
            tag="$(dirname -- "$link")"
            removed="${removed:+$removed, }${tag#"$root"/}"
            _silTagsRemoved=$(( _silTagsRemoved + 1 ))
            emptied+=("$tag")
        done <<< "$(userTagLinks "$1" | LC_ALL=C sort)"
        pruneTagFolder "${emptied[@]}"
        if [[ -n "$removed" ]]; then
            msgInfo "  Untagged: $removed"
        else
            msgInfo "  Had no tags to remove"
        fi
        markUntagged "$1" || rv=1
        return "$rv"
    fi

    syncRemaps || rv=1
    expandFieldTags "$SIL_UNTAG" "$1" UNTAG given || rv=1
    tags="$(parseUserTags "$given" UNTAG)" || rv=1
    while IFS= read -r tag; do
        [[ -n "$tag" ]] || continue
        if untagImage "$1" "$tag" shown; then
            removed="${removed:+$removed, }$shown"
            _silTagsRemoved=$(( _silTagsRemoved + 1 ))
        else
            absent="${absent:+$absent, }$tag"
        fi
    done <<< "$tags"
    [[ -n "$removed" ]] && msgInfo "  Untagged: $removed"
    [[ -n "$absent" ]] && msgInfo "  Did not have tag: $absent"
    if [[ -n "$removed" ]] && ! hasUserTags "$1"; then
        markUntagged "$1" || rv=1
    fi
    return "$rv"
}

#######################################
# Pick out the tag links that CLEANTREE removes: an image's link in a
# folder that has another of its links in a folder below it. With
# Animal/x.jpg and Animal/Dog/x.jpg, Animal/x.jpg is redundant. Links
# are matched by the image they point to, not by name.
# Inputs:
#   One '<link path (physical)><TAB><link target>' line per link, on
#   STDIN; only the target's file name is used
# Outputs:
#   The redundant link paths, sorted, to STDOUT
#######################################
function redundantTagLinks {
    LC_ALL=C awk -F'\t' '
        {
            img = $2
            sub(/.*\//, "", img)
            k = match($1, /\/[^\/]*$/)
            n = ++count[img]
            dir[img, n] = substr($1, 1, k - 1)
            link[img, n] = $1
        }
        END {
            for (img in count)
                for (i = 1; i <= count[img]; i++)
                    for (j = 1; j <= count[img]; j++)
                        if (index(dir[img, j], dir[img, i] "/") == 1) {
                            print link[img, i]
                            break
                        }
        }' | LC_ALL=C sort
}

#######################################
# Remove a stored image's parent tags that a tag below them makes
# redundant (CLEANTREE): an image with Animal and Animal/Dog loses Animal.
# The parent's folder still holds the child, so no folder is left empty.
# Globals:
#   SIL_LIBRARY
# Arguments:
#   $1 - Image hash
# Outputs:
#   Tags removed to STDERR
#######################################
function cleanImageTags {
    local root link removed=""
    root="$(realpath -- "$SIL_LIBRARY/tags")"
    while IFS= read -r link; do
        [[ -n "$link" ]] || continue
        rm -f -- "$link"
        link="${link%/*}"
        removed="${removed:+$removed, }${link#"$root"/}"
    done < <(userTagLinks "$1" | awk -v img="$1" '{ print $0 "\t" img }' | redundantTagLinks)
    [[ -n "$removed" ]] && msgInfo "  Removed parent tag (CLEANTREE): $removed"
    return 0
}

#######################################
# Remove every redundant parent tag in the library (CLEANTREE; see
# cleanImageTags). The date and Untagged tags are left alone, and LINK
# aliases aren't followed, so each tag is judged at its real folder.
# Globals:
#   SIL_LIBRARY, _silDateTag, _silUntaggedTag
# Outputs:
#   What was removed to STDERR
# Returns:
#   0 on success, 1 if a link can't be removed
#######################################
function cleanTagTree {
    local root link target rv=0
    local -a links
    local -A images=()
    root="$(realpath -- "$SIL_LIBRARY/tags")"
    mapfile -t links < <(find "$root" \( -path "$root/$_silDateTag" -o -path "$root/$_silUntaggedTag" \) -prune \
        -o -type l ! -xtype d -printf '%p\t%l\n' | redundantTagLinks)
    for link in "${links[@]}"; do
        target="$(readlink -- "$link")"
        rm -f -- "$link" || { rv=1; continue; }
        images[${target##*/}]=1
    done
    if (( ${#links[@]} )); then
        msgInfo "CLEANTREE: removed ${#links[@]} redundant parent tags from ${#images[@]} images"
    else
        msgInfo "CLEANTREE: no redundant parent tags found"
    fi
    return "$rv"
}

#######################################
# Keep the library's marker of a clean tag tree (CLEANTREE) in step with
# the setting. With CLEANTREE on and no marker, the whole tree is cleaned
# (cleanTagTree) and the marker made; from then on, applyTags keeps each
# image clean. With it off, the marker is removed, so turning it on again
# cleans the whole tree. Cheap when nothing has changed, so it is called
# after anything that may move tags (REMAP, LINK) as well as on choosing a
# library.
# Globals:
#   SIL_LIBRARY, SIL_CLEANTREE, _silCleanTreeFile
# Outputs:
#   What was cleaned to STDERR
# Returns:
#   0 on success, 1 if the tree can't be cleaned
#######################################
function syncCleanTree {
    local marker
    [[ -n "${SIL_LIBRARY:-}" ]] || return 0
    marker="$SIL_LIBRARY/.tmp/$_silCleanTreeFile"
    if ! flagIsSet CLEANTREE; then
        rm -f -- "$marker"
        return 0
    fi
    [[ -e "$marker" ]] && return 0
    cleanTagTree || return 1
    : > "$marker"
}

#######################################
# Note that tags have been moved in bulk (REMAP, LINK), which may have left
# an image with a parent and child tag, so the next syncCleanTree cleans the
# whole tree again if CLEANTREE is on.
# Globals:
#   SIL_LIBRARY, _silCleanTreeFile
#######################################
function cleanTreeStale {
    rm -f -- "$SIL_LIBRARY/.tmp/$_silCleanTreeFile"
}

#######################################
# Ask the person running SIL a yes/no question, waiting for an answer.
# The question is asked at the terminal, not on STDIN, which may be a
# manifest being read. With HEADLESS, nothing is asked: the question is
# warned about, and the caller leaves undone what needed the answer,
# for a manifest's error log to retry (REQ-08).
# Globals:
#   SIL_HEADLESS
# Arguments:
#   $1 - Question
# Outputs:
#   With HEADLESS, the question unasked to STDERR
# Returns:
#   0 for yes, 1 for no, 2 if not asked (HEADLESS); halts (msgError) if
#   there is no terminal to ask at, without HEADLESS
#######################################
function askYesNo {
    local answer
    if flagIsSet HEADLESS; then
        msgWarn "[!] Not asked, as HEADLESS is set, so left undone:
$1"
        return 2
    fi
    if ! { : < /dev/tty; } 2> /dev/null; then
        msgError "[!] SIL needs an answer, but has no terminal to ask at:
    $1
    Run sil from a terminal, or set HEADLESS to leave such things undone
    (a manifest's error log then lists them, to retry)"
    fi
    while true; do
        read -r -p "$1 [Y/N] " answer < /dev/tty 2> /dev/tty || answer=""
        case "${answer,,}" in
            y|yes) return 0 ;;
            n|no) return 1 ;;
        esac
    done
}

#######################################
# Find a link in one folder to another folder, eg a "see also" link
# (SEEALSO), whatever the link is named.
# Arguments:
#   $1 - Folder to look in (physical path)
#   $2 - Folder linked to (physical path)
#   $3 - Optional start of the link's name, eg _silSeeAlsoPrefix
# Outputs:
#   The link path to STDOUT, if found
# Returns:
#   0 if found, 1 otherwise
#######################################
function folderLinkIn {
    local link
    for link in "$1/${3:-}"*; do
        if [[ -L "$link" && -d "$link" && "$(realpath -- "$link")" == "$2" ]]; then
            printf '%s\n' "$link"
            return 0
        fi
    done
    return 1
}

#######################################
# Move the contents of a tag folder into another, keeping subfolders
# (matched case-insensitively, as tags are). Links to images and folders
# are made again, to point correctly from their new place; other files
# are moved. A link to a folder (eg SEEALSO) is dropped if the folder
# it lands in is its target, or already links there.
# Arguments:
#   $1 - Folder to empty (physical path)
#   $2 - Tag path to move into, eg Meme/Politics
# Returns:
#   0 on success, 1 if anything could not be moved
#######################################
function moveTagContents {
    local from="$1" to="$2" item rel dest image rv=0
    local -a items
    mapfile -t items < <(find "$from" -mindepth 1 ! -type d | sort)
    namesLoad
    for item in "${items[@]}"; do
        rel="${item#"$from"/}"
        if [[ "$rel" == */* ]]; then
            dest="$(tagFolder "$to/${rel%/*}")" || { rv=1; continue; }
        else
            dest="$(tagFolder "$to")" || { rv=1; continue; }
        fi
        if [[ -L "$item" && -d "$item" ]]; then
            image="$(realpath -- "$item")"
            if [[ "$image" != "$dest" ]] && ! folderLinkIn "$dest" "$image" > /dev/null; then
                ln -s -- "$(relativePath "$dest" "$image")" "$dest/${item##*/}" || { rv=1; continue; }
            fi
            rm -f -- "$item"
        elif [[ -L "$item" ]] && image="$(realpath -e -- "$item" 2> /dev/null)"; then
            imageLinkIn "$dest" "$image" > /dev/null \
                || ln -s -- "$(relativePath "$dest" "$image")" "$dest/${item##*/}" \
                || { rv=1; continue; }
            rm -f -- "$item"
        else
            mv -n -- "$item" "$dest/" && [[ ! -e "$item" && ! -L "$item" ]] || rv=1
        fi
    done
    find "$from" -mindepth 1 -depth -type d -empty -delete
    (( ${#items[@]} )) && cleanTreeStale
    return "$rv"
}

#######################################
# Split a 'SOURCE -> TARGET' value (LINK, REMAP) into two tag paths. Neither
# may be a reserved tag (reservedTag), or hold '@' or '|', which only TAG
# and UNTAG take, for fields (TAG-04).
# Arguments:
#   $1 - Parameter name, for messages
#   $2 - Value, eg 'Politics -> Meme/Politics'
#   $3 - Name of the variable to set to the source tag path
#   $4 - Name of the variable to set to the target tag path
#   $5 - Optional location of the value, for messages
# Outputs:
#   Problems to STDERR
# Returns:
#   0 on success, 1 if the value is invalid
#######################################
function parseTagPair {
    local _param="$1" _value="$2" _src _target _reserved
    local _where="${5:+$'\n'    Found in: $5}"
    if [[ "$_value" != *"->"* || "$_value" == *"->"*"->"* ]]; then
        msgWarn "[!] $_param needs a source and target, eg: $_param='Source -> Target'
    Got: $_value$_where"
        return 1
    fi
    if [[ "$_value" == *[@\|]* ]]; then
        msgWarn "[!] $_param takes no fields: '@' and '|' are reserved for TAG and UNTAG: $_value$_where"
        return 1
    fi
    _src="$(parseTags "${_value%%->*}")"
    _target="$(parseTags "${_value#*->}")"
    if [[ -z "$_src" || -z "$_target" || "$_src" == *$'\n'* || "$_target" == *$'\n'* ]]; then
        msgWarn "[!] $_param needs exactly one source and one target tag: $_value$_where"
        return 1
    fi
    if _reserved="$(reservedTag "$_src")" || _reserved="$(reservedTag "$_target")"; then
        msgWarn "[!] '$_reserved' is a reserved tag; it can't be used in a $_param: $_value$_where"
        return 1
    fi
    printf -v "$3" '%s' "$_src"
    printf -v "$4" '%s' "$_target"
}

#######################################
# Make one tag an alias of another (LINK): replace the source tag with a
# link to the target tag's folder. The target is created if needed. A
# source holding images is merged into the target, only if the user
# agrees (askYesNo); a source that is already a link is pointed at the
# new target. Reserved tags (reservedTag) can't be used on either side. A
# remapped target (REMAP) is followed; a remapped source is refused, as the
# link would be removed by the next run. A '!' before the target removes
# the alias instead (unlinkTag), as SEEALSO's does.
# Globals:
#   SIL_LIBRARY, _silRemaps
# Arguments:
#   $1 - LINK value: 'SOURCE -> TARGET', eg 'Politics -> Meme/Politics',
#        or 'SOURCE -> !TARGET'
# Outputs:
#   What was done, and problems, to STDERR
# Returns:
#   0 on success, 1 if the value is invalid or the link can't be made,
#   2 if the merge wasn't asked (HEADLESS); halts (msgError) if the user
#   declines the merge
#######################################
function linkTag {
    local value="$1" src target parent name entry entryDir targetDir parentDir
    local count was answer
    if [[ "$value" == *"->"* && "$(trim "${value#*->}")" == '!'* ]]; then
        unlinkTag "$value"
        return
    fi
    parseTagPair LINK "$value" src target || return 1
    syncRemaps || :
    if [[ "$(remapTag "$src")" != "$src" ]]; then
        msgWarn "[!] LINK source '$src' is remapped to '$(remapTag "$src")', so can't be a link
    To use it, remove its line from $_silRemapFile: $value"
        return 1
    fi
    target="$(remapTag "$target")" || :

    name="${src##*/}"
    parent=""
    [[ "$src" == */* ]] && parent="${src%/*}"
    targetDir="$(tagFolder "$target")" || return 1
    if [[ -n "$parent" ]]; then
        parentDir="$(tagFolder "$parent")" || return 1
    else
        parentDir="$(realpath -- "$SIL_LIBRARY/tags")"
    fi
    if [[ "$parentDir" == "$targetDir" || "$parentDir" == "$targetDir"/* ]]; then
        msgWarn "[!] LINK source can't be inside its target, it would loop: $value"
        pruneTagFolder "$targetDir"
        return 1
    fi

    if entry="$(tagEntry "$parentDir" "$name")"; then
        name="${entry##*/}"
        if [[ -L "$entry" ]]; then
            was="$(realpath -- "$entry")"
            if [[ "$was" == "$targetDir" ]]; then
                msgInfo "  Already linked: $src -> $target"
                return 0
            fi
            rm -f -- "$entry"
            msgInfo "  Unlinked $src from ${was#"$(realpath -- "$SIL_LIBRARY")"/}"
        elif entryDir="$(realpath -- "$entry")" \
            && [[ "$targetDir" == "$entryDir" || "$targetDir" == "$entryDir"/* ]]; then
            msgWarn "[!] LINK target can't be inside its source, it would loop: $value"
            pruneTagFolder "$targetDir"
            return 1
        else
            count="$(find "$entry" -mindepth 1 ! -type d ! \( -type l -name "$_silSeeAlsoPrefix*" \) | wc -l)"
            if (( count )); then
                answer=0
                askYesNo "Source tag '$src' has $count images present - move images to '$target' and replace with symlink?" \
                    || answer=$?
                if (( answer == 2 )); then
                    msgNote "[i] No changes made: LINK $value"
                    return 2
                fi
                (( answer == 0 )) || msgError "[!] No changes made: LINK $value"
                if ! moveTagContents "$entryDir" "$target"; then
                    msgWarn "[!] Some of $src could not be moved to $target; left in place, not linked"
                    return 1
                fi
                msgInfo "  Moved $count images from $src to $target"
            fi
            ## "See also" links (SEEALSO) go with the tag, to its target
            if [[ -n "$(find "$entry" -mindepth 1 ! -type d -print -quit)" ]] \
                && ! moveTagContents "$entryDir" "$target"; then
                msgWarn "[!] Some of $src could not be moved to $target; left in place, not linked"
                return 1
            fi
            find "$entry" -depth -type d -empty -delete
            if [[ -e "$entry" ]]; then
                msgWarn "[!] Could not remove the $src folder, not linked"
                return 1
            fi
        fi
    fi

    ln -s -- "$(relativePath "$parentDir" "$targetDir")" "$parentDir/$name" || return 1
    msgInfo "  Linked: ${parent:+$parent/}$name -> $target"
}

#######################################
# Remove a LINK alias (LINK='SOURCE -> !TARGET'), if it links to TARGET
# (remaps followed). Nothing moves, as the files were always in TARGET.
# The alias's folder is removed if left empty.
# Globals:
#   SIL_LIBRARY
# Arguments:
#   $1 - LINK value: 'SOURCE -> !TARGET'
# Outputs:
#   What was done, and problems, to STDERR
# Returns:
#   0 on success or if SOURCE is no alias of TARGET, 1 if the value is
#   invalid
#######################################
function unlinkTag {
    local value="$1" src target parentDir entry targetDir
    target="$(trim "${value#*->}")"
    parseTagPair LINK "${value%%->*}-> ${target#!}" src target || return 1
    syncRemaps || :
    target="$(remapTag "$target")" || :
    if [[ "$src" == */* ]]; then
        parentDir="$(tagFolder "${src%/*}" find)" || parentDir=""
    else
        parentDir="$(realpath -- "$SIL_LIBRARY/tags")"
    fi
    if [[ -n "$parentDir" ]] && entry="$(tagEntry "$parentDir" "${src##*/}")" \
        && [[ -L "$entry" && "${entry##*/}" != "$_silSeeAlsoPrefix"* ]] \
        && targetDir="$(tagFolder "$target" find)" \
        && [[ "$(realpath -- "$entry")" == "$targetDir" ]]; then
        rm -f -- "$entry"
        tagPathOf "$targetDir" target
        msgInfo "  Removed alias: ${entry#"$(realpath -- "$SIL_LIBRARY/tags")"/} -> $target"
        pruneTagFolder "$parentDir"
        return 0
    fi
    msgNote "[i] No alias to remove: $src -> $target"
}

#######################################
# The name for a new "see also" link (SEEALSO) in a folder: the prefix
# and the target's last level, eg 'See also - Sad'. If a link of that
# name already points elsewhere, the target's whole tag path is used,
# levels joined by ' - ', eg 'See also - GIF - Meme - Sad'.
# Globals:
#   SIL_LIBRARY, _silSeeAlsoPrefix
# Arguments:
#   $1 - Folder the link goes in (physical path)
#   $2 - Target tag folder (physical path)
#   $3 - Variable to set to the link name
#######################################
function seeAlsoName {
    local _path
    tagPathOf "$2" _path
    printf -v "$3" '%s%s' "$_silSeeAlsoPrefix" "${2##*/}"
    [[ -L "$1/${!3}" || -e "$1/${!3}" ]] || return 0
    printf -v "$3" '%s%s' "$_silSeeAlsoPrefix" "${_path//\// - }"
}

#######################################
# Whether a "see also" link's name is one seeAlsoName gives for its target:
# the prefix and the target's last level, or its whole tag path joined by
# ' - ', compared case-insensitively. Any other name was given by the user
# (TAGRENAME), and is kept when the target moves (repointTagLinks).
# Globals:
#   SIL_LIBRARY, _silSeeAlsoPrefix
# Arguments:
#   $1 - Link name, eg 'See also - Sad'
#   $2 - Target tag folder (physical path)
# Returns:
#   0 if the name is automatic, 1 otherwise
#######################################
function seeAlsoAutomatic {
    local LC_ALL=C.UTF-8
    local name="${1,,}" path last
    tagPathOf "$2" path
    last="${_silSeeAlsoPrefix}${2##*/}"
    path="${_silSeeAlsoPrefix}${path//\// - }"
    [[ "$name" == "${last,,}" || "$name" == "${path,,}" ]]
}

#######################################
# Add or remove a "see also" link from one tag to another (SEEALSO): a
# link in the source tag's folder to the target's, named by seeAlsoName.
# It only points the way to a related tag: it isn't an alias (LINK), so
# isn't followed by filters, counted, or kept from pruning
# (pruneTagFolder). Links may form loops. Both tags are created if
# needed, and remaps (REMAP) followed; reserved tags (reservedTag) can't
# be used. A '!' before the target removes the link instead, eg
# 'GIF/Meme/Happy -> !GIF/Meme/Sad', and then the source folder if left
# empty.
# Globals:
#   SIL_LIBRARY, _silSeeAlsoPrefix
# Arguments:
#   $1 - SEEALSO value: 'SOURCE -> TARGET' or 'SOURCE -> !TARGET'
# Outputs:
#   What was done, and problems, to STDERR
# Returns:
#   0 on success (including nothing to do), 1 if the value is invalid or
#   the link can't be made
#######################################
function seeAlsoTag {
    local value="$1" src target srcDir targetDir link name remove=0
    if [[ "$value" == *"->"* ]]; then
        target="$(trim "${value#*->}")"
        if [[ "$target" == '!'* ]]; then
            remove=1
            value="${value%%->*}-> ${target#!}"
        fi
    fi
    parseTagPair SEEALSO "$value" src target || return 1
    syncRemaps || :
    src="$(remapTag "$src")" || :
    target="$(remapTag "$target")" || :

    if (( remove )); then
        if srcDir="$(tagFolder "$src" find)" && targetDir="$(tagFolder "$target" find)" \
            && link="$(folderLinkIn "$srcDir" "$targetDir" "$_silSeeAlsoPrefix")"; then
            rm -f -- "$link"
            msgInfo "  Removed: ${link#"$(realpath -- "$SIL_LIBRARY/tags")"/} -> $target"
            pruneTagFolder "$srcDir"
        else
            msgNote "[i] No see also link to remove: $src -> $target"
        fi
        return 0
    fi

    srcDir="$(tagFolder "$src")" || return 1
    targetDir="$(tagFolder "$target")" || return 1
    if [[ "$srcDir" == "$targetDir" ]]; then
        msgWarn "[!] SEEALSO can't point a tag to itself: $1"
        pruneTagFolder "$srcDir"
        return 1
    fi
    if link="$(folderLinkIn "$srcDir" "$targetDir")"; then
        msgInfo "  Already linked: ${link#"$(realpath -- "$SIL_LIBRARY/tags")"/} -> $target"
        return 0
    fi
    seeAlsoName "$srcDir" "$targetDir" name
    ln -s -- "$(relativePath "$srcDir" "$targetDir")" "$srcDir/$name" || return 1
    tagPathOf "$srcDir" src
    tagPathOf "$targetDir" target
    msgInfo "  Linked: $src/$name -> $target"
}

#######################################
# The tag a tag path ends up as after remaps (REMAP). The longest source
# matching the path or its leading levels applies, case-insensitively, so
# with 'Dog -> Animal/Canine', Dog/Puppy becomes Animal/Canine/Puppy. Remaps
# are followed until none applies: A -> B and B -> C make A into C.
# Globals:
#   _silRemaps
# Arguments:
#   $1 - Tag path, eg Dog/Puppy
# Outputs:
#   The final tag path to STDOUT, or the path given if remaps loop
# Returns:
#   0 on success, 1 if remaps loop
#######################################
function remapTag {
    local LC_ALL=C.UTF-8
    local path="$1" head rest hops=0
    ## A chain that doesn't loop uses each remap at most once
    while (( hops <= ${#_silRemaps[@]} )); do
        head="$path"
        rest=""
        while [[ -z "${_silRemaps[${head,,}]:-}" ]]; do
            if [[ "$head" != */* ]]; then
                printf '%s\n' "$path"
                return 0
            fi
            rest="/${head##*/}$rest"
            head="${head%/*}"
        done
        path="${_silRemaps[${head,,}]}$rest"
        hops=$(( hops + 1 ))
    done
    printf '%s\n' "$1"
    return 1
}

#######################################
# Read the library's remap file (REMAP) into memory. The file is only
# read here, never corrected: a problem line is warned about and ignored,
# as are remaps that loop. If a source is listed twice, the last line wins.
# Globals:
#   SIL_LIBRARY, _silRemapFile; sets _silRemaps, _silRemapSource
# Outputs:
#   Problems to STDERR
#######################################
function loadRemaps {
    local LC_ALL=C.UTF-8
    local file="$SIL_LIBRARY/$_silRemapFile"
    local line lineNum=0 src target key
    local -a keys
    _silRemaps=()
    _silRemapSource=()
    [[ -f "$file" ]] || return 0
    if [[ ! -r "$file" ]]; then
        msgWarn "[!] Can't read $file; tags won't be remapped"
        return 0
    fi
    while IFS= read -r line || [[ -n "$line" ]]; do
        lineNum=$(( lineNum + 1 ))
        line="$(trim "$line")"
        [[ -z "$line" || "$line" == \#* ]] && continue
        parseTagPair REMAP "$line" src target "$file line $lineNum" || continue
        key="${src,,}"
        if [[ "${target,,}" == "$key" || "${target,,}" == "$key"/* ]]; then
            msgWarn "[!] REMAP target can't be its source or inside it: $line
    Found in: $file line $lineNum"
            continue
        fi
        if [[ -n "${_silRemaps[$key]:-}" && "${_silRemaps[$key],,}" != "${target,,}" ]]; then
            msgNote "[i] REMAP source '$src' is listed more than once; using '$target'
    Found in: $file line $lineNum"
        fi
        _silRemaps[$key]="$target"
        _silRemapSource[$key]="$src"
    done < "$file"

    (( ${#_silRemaps[@]} )) || return 0
    mapfile -t keys < <(printf '%s\n' "${!_silRemaps[@]}" | LC_ALL=C sort)
    for key in "${keys[@]}"; do
        if ! remapTag "${_silRemapSource[$key]}" > /dev/null; then
            msgWarn "[!] REMAP loops, ignored: ${_silRemapSource[$key]} -> ${_silRemaps[$key]}
    Found in: $file"
            unset '_silRemaps[$key]' '_silRemapSource[$key]'
        fi
    done
}

#######################################
# Point every LINK alias of a folder, or of a folder below it, at the same
# place under a tag, so the folder can go. "See also" links (SEEALSO) are
# pointed there too. One with the automatic name for its old target
# (seeAlsoAutomatic) is renamed for the new one (seeAlsoName); one given
# its own name (TAGRENAME) keeps it. One left pointing at its own folder,
# or at a folder already linked from there, is removed.
# Globals:
#   SIL_LIBRARY, _silDateTag, _silSeeAlsoPrefix
# Arguments:
#   $1 - Folder (physical path)
#   $2 - Tag path taking its place
# Outputs:
#   Links changed, to STDERR
# Returns:
#   0 on success, 1 if a link can't be remade
#######################################
function repointTagLinks {
    local from="$1" to="$2" pair rv=0
    local -a pairs
    mapfile -t pairs < <(tagLinksInto "$from")
    for pair in "${pairs[@]}"; do
        repointLink "${pair%%$'\t'*}" "${pair#*$'\t'}" "$from" "$to" || rv=1
    done
    return "$rv"
}

#######################################
# List the folder links in the tag tree (LINK aliases and "see also"
# links) that lead to a folder or to a folder below it. Date folders are
# skipped.
# Globals:
#   SIL_LIBRARY, _silDateTag
# Arguments:
#   $1 - Folder (physical path)
# Outputs:
#   One 'LINK<tab>DEST' line per link to STDOUT: the link's physical path
#   and the physical path it leads to
#######################################
function tagLinksInto {
    local from="$1" root link dest
    root="$(realpath -- "$SIL_LIBRARY/tags")"
    while IFS= read -r link; do
        dest="$(realpath -- "$link")"
        [[ "$dest" == "$from" || "$dest" == "$from"/* ]] || continue
        printf '%s\t%s\n' "$link" "$dest"
    done < <(find "$root" -type l -xtype d ! -path "$root/$_silDateTag/*")
}

#######################################
# Remake one folder link (tagLinksInto) for its folder's new place
# (repointTagLinks): it leads to the same place under the new tag path.
# Globals:
#   SIL_LIBRARY, _silSeeAlsoPrefix
# Arguments:
#   $1 - The link (physical path)
#   $2 - Where it led (physical path), at or below $3
#   $3 - The folder it led into (physical path), as it was
#   $4 - Tag path taking that folder's place
# Outputs:
#   The change, to STDERR
# Returns:
#   0 on success, 1 if the link can't be remade
#######################################
function repointLink {
    local link="$1" dest="$2" from="$3" to="$4" root dir home name
    root="$(realpath -- "$SIL_LIBRARY/tags")"
    dir="$(tagFolder "$to${dest#"$from"}")" || return 1
    rm -f -- "$link"
    if [[ "${link##*/}" == "$_silSeeAlsoPrefix"* ]]; then
        home="$(dirname -- "$link")"
        if [[ "$home" == "$dir" ]] || folderLinkIn "$home" "$dir" > /dev/null; then
            msgInfo "  Removed ${link#"$root"/}, as it now leads where its tag is or already links"
            return 0
        fi
        if seeAlsoAutomatic "${link##*/}" "$dest"; then
            seeAlsoName "$home" "$dir" name
            link="$home/$name"
        fi
    fi
    ln -s -- "$(relativePath "$(dirname -- "$link")" "$dir")" "$link" || return 1
    msgInfo "  Link ${link#"$root"/} now points to $to${dest#"$from"}"
}

#######################################
# Clear a remapped tag out of the tag folders: its contents are moved to
# the target, and the source folder removed (mergeTagFolder). A source
# that is a LINK alias is only removed, as its images belong to the tag it
# points to.
# Arguments:
#   $1 - Source tag path, eg Dog
#   $2 - Target tag path, fully remapped, eg Animal/Canine
# Outputs:
#   What was done, including the count of files moved, and problems, to
#   STDERR
# Returns:
#   0 on success or if the source doesn't exist, 1 if it can't be cleared
#######################################
function clearRemappedTag {
    local src="$1" target="$2" parentDir entry
    if [[ "$src" == */* ]]; then
        parentDir="$(tagFolder "${src%/*}" find)" || return 0
    else
        parentDir="$(realpath -- "$SIL_LIBRARY/tags")"
    fi
    entry="$(tagEntry "$parentDir" "${src##*/}")" || return 0
    if [[ -L "$entry" ]]; then
        rm -f -- "$entry"
        msgInfo "  Removed link $src, as it is remapped to $target"
        pruneTagFolder "$parentDir"
        return 0
    fi
    mergeTagFolder REMAP "$src" "$(realpath -- "$entry")" "$target"
}

#######################################
# Move a tag folder into another tag (REMAP, TAGRENAME): links to it, and
# to folders below it, are pointed at the target (repointTagLinks); its
# contents are moved there, keeping subfolders, merged with any already
# there (moveTagContents); and the source folder is removed.
# Arguments:
#   $1 - Parameter name, for messages
#   $2 - Source tag path, eg Dog
#   $3 - Source tag folder (physical path)
#   $4 - Target tag path, eg Animal/Canine
# Outputs:
#   What was done, including the count of files moved, and problems, to
#   STDERR
# Returns:
#   0 on success, 1 if the source can't be moved, and is left in place
#######################################
function mergeTagFolder {
    local param="$1" src="$2" entryDir="$3" target="$4" targetDir count files
    if ! targetDir="$(tagFolder "$target")"; then
        msgWarn "[!] Could not create tag folder for $target; $src left in place"
        return 1
    fi
    if [[ "$targetDir" == "$entryDir" || "$targetDir" == "$entryDir"/* ]]; then
        msgWarn "[!] $param target '$target' is inside source '$src' (through a LINK); $src left in place"
        pruneTagFolder "$targetDir"
        return 1
    fi
    if ! repointTagLinks "$entryDir" "$target"; then
        msgWarn "[!] Some links to $src could not be changed; $src left in place"
        return 1
    fi
    count="$(find "$entryDir" -mindepth 1 ! -type d | wc -l)"
    if (( count )); then
        if ! moveTagContents "$entryDir" "$target"; then
            msgWarn "[!] Some of $src could not be moved to $target; left in place"
            return 1
        fi
        files="files"
        (( count == 1 )) && files="file"
        msgInfo "  Moved $count $files from $src to $target"
    fi
    find "$entryDir" -mindepth 1 -depth -type d -empty -delete
    pruneTagFolder "$entryDir"
    pruneTagFolder "$targetDir"
}

#######################################
# Rename a tag, a LINK alias or a "see also" link (TAGRENAME), once: unlike
# REMAP, nothing is remembered, and the old name may be used again.
#   * A tag folder is moved into the target as REMAP would move it
#     (mergeTagFolder), merged with the target if it exists. A remapped
#     target is followed
#   * A LINK alias is moved to the target's path, still pointing where it
#     did. Nothing else moves
#   * A "see also" link, given by its path (eg 'Mood/See also - Sad'), is
#     given the target as its new name, after the prefix (eg 'Glum', for
#     'Mood/See also - Glum'), in the same folder. A name other than the
#     automatic one is kept when its target moves (repointTagLinks)
#   * A target that differs from the source only in case changes the
#     case of the folders and links on its path (recaseTag): tags match
#     case-insensitively, so nothing moves. A target that differs otherwise
#     keeps the case of the folders it shares with tags already there
# A source that doesn't exist is noted, not an error. Refused: a target
# inside the source, one already there (for a link), and the reserved
# tags (parseTagPair).
# Globals:
#   SIL_LIBRARY, _silSeeAlsoPrefix
# Arguments:
#   $1 - TAGRENAME value: 'SOURCE -> TARGET'
# Outputs:
#   What was done, and problems, to STDERR
# Returns:
#   0 on success or with no source, 1 if the value is invalid or the
#   rename can't be done
#######################################
function renameTag {
    local LC_ALL=C.UTF-8
    local value="$1" given level src target parentDir entry
    nfcText "${value%%->*}" given
    squeezeSpaces "${given##*[/:]}" level
    if [[ "$value" == *"->"* && "${level,,}" == "${_silSeeAlsoPrefix,,}"* ]]; then
        renameSeeAlso "$value"
        return
    fi
    parseTagPair TAGRENAME "$value" src target || return 1
    syncRemaps || :
    target="$(remapTag "$target")" || :
    if [[ "${target,,}" == "${src,,}"/* ]]; then
        msgWarn "[!] TAGRENAME target can't be inside its source: $value"
        return 1
    fi
    if [[ "$src" == */* ]]; then
        parentDir="$(tagFolder "${src%/*}" find)" || parentDir=""
    else
        parentDir="$(realpath -- "$SIL_LIBRARY/tags")"
    fi
    if [[ -z "$parentDir" ]] || ! entry="$(tagEntry "$parentDir" "${src##*/}")"; then
        msgNote "[i] No tag to rename: $src"
        return 0
    fi
    if [[ "${target,,}" == "${src,,}" ]]; then
        recaseTag "$target"
        return
    fi
    if [[ -L "$entry" ]]; then
        renameAlias "$src" "$entry" "$target"
        return
    fi
    tagPathOf "$(realpath -- "$entry")" src
    mergeTagFolder TAGRENAME "$src" "$(realpath -- "$entry")" "$target" || return 1
    msgInfo "  Renamed: $src -> $target"
}

#######################################
# Change the case of a tag (TAGRENAME): each folder or LINK alias on the
# tag's path is given the case of its level in the path given. Tags
# match case-insensitively, so nothing moves; links into a folder whose
# case changes are remade for it (recaseEntry).
# Globals:
#   SIL_LIBRARY
# Arguments:
#   $1 - Tag path in the case wanted, eg Computer/Parts/CPU for
#        computer/parts/cpu. It must exist, in some case
# Outputs:
#   What was done, and problems, to STDERR
# Returns:
#   0 on success or if the case is already so, 1 if an entry can't be
#   renamed
#######################################
function recaseTag {
    local LC_ALL=C.UTF-8
    local target="$1" dir entry level old="" changed=0
    local -a levels
    dir="$(realpath -- "$SIL_LIBRARY/tags")"
    IFS='/' read -r -a levels <<< "$target"
    for level in "${levels[@]}"; do
        entry="$(tagEntry "$dir" "$level")" || return 1
        old="${old:+$old/}${entry##*/}"
        if [[ "${entry##*/}" != "$level" ]]; then
            if ! recaseEntry "$entry" "$level"; then
                msgWarn "[!] TAGRENAME could not rename ${old} to $level"
                return 1
            fi
            entry="${entry%/*}/$level"
            changed=1
        fi
        dir="$entry"
    done
    if (( ! changed )); then
        msgInfo "  Already named: $target"
        return 0
    fi
    msgNote "[i] SIL is case-insensitive, so no content will be moved as a result of this rename. However, the displayed case for affected tags will be updated to reflect your new tag capitalization"
    msgInfo "  Renamed: $old -> $target"
}

#######################################
# Rename a tag folder or LINK alias to a name differing only in case
# (recaseTag), through a temporary name, as a filesystem that ignores case
# may refuse the rename directly. Links into a folder (tagLinksInto) are
# remade for its new name (repointLink), as on a filesystem with case they
# would break.
# Globals:
#   SIL_LIBRARY
# Arguments:
#   $1 - The entry (path, not resolved)
#   $2 - Its new name
# Outputs:
#   Links changed, to STDERR
# Returns:
#   0 on success, 1 if it can't be renamed or a link can't be remade
#######################################
function recaseEntry {
    local entry="$1" name="$2" dir tmp from="" to toTag pair link rv=0
    local -a pairs=()
    dir="$(dirname -- "$entry")"
    if [[ ! -L "$entry" ]]; then
        from="$(realpath -- "$entry")"
        mapfile -t pairs < <(tagLinksInto "$from")
    fi
    tmp="$dir/.recase-$$"
    mv -T -- "$entry" "$tmp" || return 1
    if ! mv -T -- "$tmp" "$dir/$name"; then
        mv -T -- "$tmp" "$entry"
        return 1
    fi
    [[ -n "$from" ]] || return 0
    to="$(realpath -- "$dir/$name")"
    tagPathOf "$to" toTag
    for pair in "${pairs[@]}"; do
        link="${pair%%$'\t'*}"
        ## A link inside the folder has moved with it
        [[ "$link" == "$from"/* ]] && link="$to${link#"$from"}"
        repointLink "$link" "${pair#*$'\t'}" "$from" "$toTag" || rv=1
    done
    return "$rv"
}

#######################################
# Move a LINK alias to another tag path (TAGRENAME), still pointing to the
# same tag folder. Folders on the new path are created as needed; the old
# path's folder is removed if left empty. Refused if something is already
# at the new path, or the alias would be inside its own target (a loop).
# Globals:
#   SIL_LIBRARY
# Arguments:
#   $1 - Alias tag path, eg Fun/Politics
#   $2 - The alias link (path, not resolved)
#   $3 - New tag path, eg Meme/Politics
# Outputs:
#   What was done, and problems, to STDERR
# Returns:
#   0 on success, 1 if refused or the link can't be made
#######################################
function renameAlias {
    local src="$1" link="$2" target="$3" linkTo parentDir name
    linkTo="$(realpath -- "$link")"
    ## The alias as the library has it, for messages
    tagPathOf "$(dirname -- "$link")/${link##*/}" src
    name="${target##*/}"
    if [[ "$target" == */* ]]; then
        parentDir="$(tagFolder "${target%/*}")" || return 1
    else
        parentDir="$(realpath -- "$SIL_LIBRARY/tags")"
    fi
    if [[ "$parentDir" == "$linkTo" || "$parentDir" == "$linkTo"/* ]]; then
        msgWarn "[!] TAGRENAME can't put alias '$src' inside the tag it links to, it would loop: $src -> $target"
        pruneTagFolder "$parentDir"
        return 1
    fi
    if tagEntry "$parentDir" "$name" > /dev/null || [[ -e "$parentDir/$name" || -L "$parentDir/$name" ]]; then
        msgWarn "[!] TAGRENAME can't rename alias '$src': '$target' already exists"
        return 1
    fi
    ln -s -- "$(relativePath "$parentDir" "$linkTo")" "$parentDir/$name" || return 1
    rm -f -- "$link"
    pruneTagFolder "$(dirname -- "$link")"
    tagPathOf "$linkTo" linkTo
    msgInfo "  Renamed alias: $src -> $target (links to $linkTo)"
}

#######################################
# Give a "see also" link (SEEALSO) a name of the user's own (TAGRENAME),
# kept when its target moves. The link stays in its folder, pointing where
# it did. The new name takes the characters tags take (parseTags), and may
# be given alone ('Glum'), with the prefix, or as the link's whole new path
# ('Mood/See also - Glum'). Giving the automatic name (seeAlsoName) makes
# the link automatic again.
# Globals:
#   SIL_LIBRARY, _silSeeAlsoPrefix, _silTagLatin1
# Arguments:
#   $1 - TAGRENAME value: '<tag>/See also - <name> -> <new name>'
# Outputs:
#   What was done, and problems, to STDERR
# Returns:
#   0 on success or if there is no such link, 1 if the value is invalid
#   or the name taken
#######################################
function renameSeeAlso {
    local LC_ALL=C.UTF-8
    local value="$1" src parent="" old new newParent="" dir link cur where reserved
    if [[ "$value" == *"->"*"->"* ]]; then
        msgWarn "[!] TAGRENAME needs a source and target, eg: TAGRENAME='Source -> Target'
    Got: $value"
        return 1
    fi
    nfcText "${value%%->*}" src
    nfcText "${value#*->}" new
    squeezeSpaces "${src##*[/:]}" old
    [[ "$src" == *[/:]* ]] && parent="$(parseTags "${src%[/:]*}")"
    if [[ "$new" == *[/:]* ]]; then
        newParent="$(parseTags "${new%[/:]*}")"
        new="${new##*[/:]}"
        if [[ "${newParent,,}" != "${parent,,}" ]]; then
            msgWarn "[!] TAGRENAME can't move a see also link to another tag, only rename it: $value"
            return 1
        fi
    fi
    squeezeSpaces "$new" new
    ## The prefix alone, squeezed, has lost its final space
    if [[ "${new,,}" == "${_silSeeAlsoPrefix,,}"* ]]; then
        new="${new:${#_silSeeAlsoPrefix}}"
    elif [[ "${new,,} " == "${_silSeeAlsoPrefix,,}" ]]; then
        new=""
    fi
    if [[ -z "$new" || "$new" == *[^a-zA-Z0-9\ _${_silTagLatin1}-]* ]]; then
        msgWarn "[!] TAGRENAME of a see also link needs a new name, of letters, digits, space, _ and -: $value"
        return 1
    fi
    if [[ "$parent" == *$'\n'* ]] || { [[ "$src" == *[/:]* ]] && [[ -z "$parent" ]]; }; then
        msgWarn "[!] TAGRENAME needs a see also link's whole path, eg 'Mood/See also - Sad -> Glum': $value"
        return 1
    fi
    if reserved="$(reservedTag "$parent")"; then
        msgWarn "[!] '$reserved' is a reserved tag; it can't be used in a TAGRENAME: $value"
        return 1
    fi
    if [[ -n "$parent" ]]; then
        dir="$(tagFolder "$parent" find)" || dir=""
    else
        dir="$(realpath -- "$SIL_LIBRARY/tags")"
    fi
    if [[ -z "$dir" ]] || ! link="$(tagEntry "$dir" "$old")" || [[ ! -L "$link" ]]; then
        msgNote "[i] No see also link to rename: ${parent:+$parent/}$old"
        return 0
    fi
    tagPathOf "$dir" where
    [[ "$dir" == "$(realpath -- "$SIL_LIBRARY/tags")" ]] && where=""
    cur="${link##*/}"
    new="$_silSeeAlsoPrefix$new"
    if [[ "$cur" == "$new" ]]; then
        msgInfo "  Already named: ${where:+$where/}$new"
        return 0
    fi
    ## A change of case only is the same entry
    if [[ "${cur,,}" != "${new,,}" ]] \
        && { tagEntry "$dir" "$new" > /dev/null || [[ -e "$dir/$new" || -L "$dir/$new" ]]; }; then
        msgWarn "[!] TAGRENAME can't rename '${where:+$where/}$cur': '$new' is already there"
        return 1
    fi
    mv -T -- "$link" "$dir/$new" || return 1
    msgInfo "  Renamed: ${where:+$where/}$cur -> $new"
}

#######################################
# Bring the library in line with its remap file, once per run for each
# library used: read the file (loadRemaps), which may have been edited by
# hand, and clear out any source tag that has a folder (clearRemappedTag).
# Sources below others go first, so each moves to its own target.
# Globals:
#   SIL_LIBRARY, _silRemaps, _silRemapSource; sets _silRemapsLibrary
# Outputs:
#   What was done, and problems, to STDERR
# Returns:
#   0 on success or with no library yet, 1 if a tag can't be cleared
#######################################
function syncRemaps {
    local key rv=0
    local -a keys
    [[ -n "${SIL_LIBRARY:-}" && "$_silRemapsLibrary" != "$SIL_LIBRARY" ]] || return 0
    _silRemapsLibrary="$SIL_LIBRARY"
    loadRemaps
    (( ${#_silRemaps[@]} )) || return 0
    mapfile -t keys < <(printf '%s\n' "${!_silRemaps[@]}" | LC_ALL=C sort -r)
    for key in "${keys[@]}"; do
        clearRemappedTag "${_silRemapSource[$key]}" \
            "$(remapTag "${_silRemapSource[$key]}")" || rv=1
    done
    return "$rv"
}

#######################################
# Write a remap to the library's remap file, created with a header if
# needed. Any line for the same source is replaced; all others, including
# comments and lines with problems, are kept as they are.
# Globals:
#   SIL_LIBRARY, _silRemapFile
# Arguments:
#   $1 - Source tag path
#   $2 - Target tag path
# Returns:
#   0 on success, 1 if the file can't be written
#######################################
function writeRemap {
    local LC_ALL=C.UTF-8
    local file="$SIL_LIBRARY/$_silRemapFile" new="$1 -> $2" key="${1,,}"
    local line trimmed src out="" placed=0
    if [[ -f "$file" ]]; then
        while IFS= read -r line || [[ -n "$line" ]]; do
            trimmed="$(trim "$line")"
            if [[ "$trimmed" != \#* && "$trimmed" == *"->"* ]]; then
                src="$(parseTags "${trimmed%%->*}" 2> /dev/null)"
                if [[ "${src,,}" == "$key" ]]; then
                    (( placed )) || out+="$new"$'\n'
                    placed=1
                    continue
                fi
            fi
            out+="$line"$'\n'
        done < "$file"
    else
        out+="# Remapped tags - see REMAP in SIL's docs/parameters.md
#
# One remap per line, as: Source -> Target
# A tag given as Source is applied as Target instead. Case doesn't matter, and
# tags below Source follow it, so with 'Dog -> Animal/Canine', Dog/Puppy becomes
# Animal/Canine/Puppy.
#
# This file can be edited directly. SIL acts on changes the next time it runs,
# moving any files found in a Source tag to its Target. To stop remapping a tag,
# delete its line. Blank lines and lines starting with # are ignored.
"
    fi
    (( placed )) || out+="$new"$'\n'
    printf '%s' "$out" > "$file"
}

#######################################
# Remap one tag to another (REMAP): from now on, the source is quietly
# applied as the target (see remapTag and parseUserTags). The remap is
# saved in the library's remap file, and the source folder, if any, cleared
# out (clearRemappedTag). Reserved tags (reservedTag) can't be used.
# Globals:
#   SIL_LIBRARY, _silRemapFile; updates _silRemaps, _silRemapSource
# Arguments:
#   $1 - REMAP value: 'SOURCE -> TARGET', eg 'Dog -> Animal/Canine'
# Outputs:
#   What was done, and problems, to STDERR
# Returns:
#   0 on success, 1 if the value is invalid, the remap would loop, or the
#   source can't be cleared
#######################################
function remapAdd {
    local LC_ALL=C.UTF-8
    local value="$1" src target key was wasSource
    parseTagPair REMAP "$value" src target || return 1
    key="${src,,}"
    if [[ "${target,,}" == "$key" || "${target,,}" == "$key"/* ]]; then
        msgWarn "[!] REMAP target can't be its source or inside it: $value"
        return 1
    fi
    syncRemaps || :
    was="${_silRemaps[$key]:-}"
    wasSource="${_silRemapSource[$key]:-}"
    if [[ "${was,,}" == "${target,,}" ]]; then
        msgInfo "  Already remapped: $src -> $was"
        return 0
    fi

    _silRemaps[$key]="$target"
    _silRemapSource[$key]="$src"
    if ! remapTag "$src" > /dev/null; then
        msgWarn "[!] REMAP would loop with another remap, ignored: $value
    To change it, edit: $SIL_LIBRARY/$_silRemapFile"
        if [[ -n "$was" ]]; then
            _silRemaps[$key]="$was"
            _silRemapSource[$key]="$wasSource"
        else
            unset '_silRemaps[$key]' '_silRemapSource[$key]'
        fi
        return 1
    fi
    if ! writeRemap "$src" "$target"; then
        msgWarn "[!] Could not save the remap to: $SIL_LIBRARY/$_silRemapFile"
        return 1
    fi
    msgInfo "  Remapped: $src -> $target${was:+, was $was}"
    clearRemappedTag "$src" "$(remapTag "$src")"
}

#######################################
# Remove a stored image from the library (REMOVE): the image file, every
# tag link to it (including its date tag), its name, its pairs (REQ-20), and
# its lines in the fingerprint index, sources file and images/.gitignore
# (REQ-10). Folders left empty are removed.
# The file goes first, so if it can't be removed, nothing has changed. Any
# handover of its sources is next, to be the least likely to be interrupted.
# Globals:
#   SIL_LIBRARY
# Arguments:
#   $1 - Image hash
#   $2 - Optional full hash of another stored image, to be given its sources
#        (SOURCESTO)
# Outputs:
#   A warning to STDERR if the sources couldn't be given
# Returns:
#   0 on success, 1 if the image isn't stored or can't be removed, or its
#   sources couldn't be given; they then stay recorded under its hash
#######################################
function removeImage {
    local hash="$1" keeper="${2:-}" image link given=1
    local -a links emptied=()
    image="$(findStoredImage "$hash")" || return 1
    image="$(realpath -- "$image")"
    rm -f -- "$image" || return 1
    if [[ -n "$keeper" ]] && ! sourcesHandOver "$hash" "$keeper"; then
        given=0
        msgWarn "[!] Could not give the sources of $hash to $keeper
    Its lines are still in images/sources.txt and images/localSources.txt
    Fix: make those files writable, then change its hash in them to the other"
    fi
    mapfile -t links < <(imageLinks "$(realpath -- "$SIL_LIBRARY/tags")" "$image")
    for link in "${links[@]}"; do
        [[ "$(realpath -m -- "$link")" == "$image" ]] || continue
        rm -f -- "$link"
        emptied+=("$(realpath -- "$(dirname -- "$link")")")
    done
    pruneTagFolder "${emptied[@]}"
    ## Fails, as it should, while the folder holds other images
    rmdir -- "$(dirname -- "$image")" 2> /dev/null || true
    indexRemove "$hash" && { (( ! given )) || sourcesRemove "$hash"; } \
        && nameSet "$hash" "" && pairsRemove "$hash" && audioIgnoreRemove "$hash" \
        && (( given ))
}
