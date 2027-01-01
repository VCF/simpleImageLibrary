## User-set image names - see REQ-16 in docs/requirements.md
##
## Names are kept in images/names.txt, one "<hash> <name>" line per named
## image. Stored files keep their hash names; only tag links take the
## name, numbered (eg Duck~1, Duck~2) where images share one.

srcLib "params"
srcLib "index"
srcLib "tagList"
srcLib "nameReview"

## Separates a shared name from its number in a link name, eg Duck~2.
## Names can't contain it, so a numbered link never clashes with a name
declare -g _silNameNumberSep="~"

## Longest name in bytes, leaving room in a 255 byte file name for a
## number and suffix
declare -g _silNameMaxBytes=200

## Punctuation allowed in names, besides space, '_' and '-'. Letters are
## those allowed in tags (_silTagLatin1)
declare -g _silNamePunct='.,+=@%^'

## Letters allowed in tags and names beyond ASCII (TAG-03): the accented
## letters of Latin-1. Matched under a UTF-8 locale, as single characters
declare -g _silTagLatin1='ÀÁÂÃÄÅÆÇÈÉÊËÌÍÎÏÐÑÒÓÔÕÖØÙÚÛÜÝÞßàáâãäåæçèéêëìíîïðñòóôõöøùúûüýþÿ'

## Loaded by namesLoad: image hash -> name, and hash -> link name stem
## (the name, numbered if shared). _silNamesStamp tells when the file
## has changed since
declare -gA _silNames=()
declare -gA _silNameStems=()
declare -g _silNamesStamp=""

## A NAME waiting for the next image (nameNextSet): _silNameNextSet is 1
## while one waits, and _silNameNext is the clean name, empty to clear.
## _silNameNextFrom says where it was given, for messages
declare -g _silNameNext="" _silNameNextSet=0 _silNameNextFrom=""

## A NAME refused only as too long, waiting as _silNameNext does, so that a
## manifest can list it with its image (logLongTitle, REQ-08); empty if none
declare -g _silNameNextLong=""

## The NAME taken by the image being processed (nameTake), kept for its
## outcome: applied, or written to the retry file (REQ-08) if it failed.
## _silNameUsedFrom says where it was given
declare -g _silNameUsed="" _silNameUsedSet=0 _silNameUsedFrom=""

## The too-long title of the image being processed: the NAME given for it
## (nameTake), or else its automatic name (applyAutoName); empty if none
declare -g _silNameUsedLong=""

## Titles too long to be given (REQ-16), for the error log (logLongTitle):
## at the same index, the image's hash, its library, the title, and any
## title it had instead. _silTitleAt gives the index of '<hash> <library>'
declare -ga _silTitleHashes=() _silTitleLibs=() _silTitles=() _silTitleOthers=()
declare -gA _silTitleAt=()

## How processURI found the image, for applyName: 'set' (by hash, or newly
## stored), 'batch' (by hash, in a manifest) or 'ask' (already stored, found
## by URL or file)
declare -g _silNameMode="ask"

## While a manifest is read, _silNameBatching is 1, and names given by hash on
## consecutive lines wait here, by hash, to be recorded together
## (namesBatchApply, REQ-16); an empty one clears the image's name
declare -g _silNameBatching=0
declare -gA _silNamesBatch=()

## The names that namesSetAll has changed, by '=<name>' in lower case, whose
## sharers' links it has yet to rename. Kept until it finishes, as once the
## names file is written, a repeat can't tell what the old names were
declare -gA _silNamesTouched=()

## While a media folder is loaded with a NAME (REQ-18), _silNameHolding is 1
## and the name of each file is held here, by hash, to be given to all at
## once (namesHeldApply)
declare -g _silNameHolding=0
declare -gA _silNamesHeld=()

## Why applyName left a name undone, when it may not be asked (HEADLESS)
declare -g _silNameUnasked=""

#######################################
# Path of the library's names file.
# Globals:
#   SIL_LIBRARY
# Outputs:
#   Path to STDOUT
#######################################
function namesFile {
    printf '%s\n' "$SIL_LIBRARY/images/names.txt"
}

#######################################
# Convert text to Unicode NFC, composed form (REQ-16, TAG-03), so a
# letter a Mac or a tagger wrote decomposed ('a' and a combining mark) is
# kept as the letter rather than losing its mark when cleaned. ASCII text
# is returned as it is, without starting perl; so is text that isn't
# valid UTF-8.
# Arguments:
#   $1 - Text
#   $2 - Name of the variable to receive the converted text
# Returns:
#   0; halts (msgError) if perl's Unicode::Normalize is missing
#######################################
function nfcText {
    local LC_ALL=C
    local _nfc
    if [[ "$1" != *[![:ascii:]]* ]]; then
        printf -v "$2" '%s' "$1"
        return 0
    fi
    requirePerlModule Unicode::Normalize perl "read accented letters in names and tags"
    ## Decoded by perl itself, so that invalid UTF-8 is handed back as it
    ## is: with -CA, NFC of an invalid string runs away with memory
    if _nfc="$(perl -MUnicode::Normalize -e '
            my $s = $ARGV[0];
            utf8::decode($s) or exit 1;
            $s = NFC($s);
            utf8::encode($s);
            print $s' -- "$1" 2> /dev/null)"; then
        printf -v "$2" '%s' "$_nfc"
    else
        printf -v "$2" '%s' "$1"
    fi
}

#######################################
# Clean a user-set name (REQ-16). The name is first converted to NFC
# (nfcText). Only letters (ASCII and Latin-1
# accented, as in tags), digits, space and _ - . , + = @ % ^ are kept.
# Any whitespace becomes a space, runs of spaces become one, and leading
# and trailing spaces, '-' and '.' (leading only) are removed. Removed
# characters are warned about. Names Windows reserves (CON, NUL, COM1
# ...), names that look like an image hash, and names too long for a file
# name are refused.
# Globals:
#   _silTagLatin1, _silNamePunct, _silNameMaxBytes
# Arguments:
#   $1 - Name as given
#   $2 - Name of the variable to receive the clean name: empty if $1 is
#        empty or only spaces, which clears a name
#   $3 - 'quiet' to give no warnings or notes, for a caller that reports
#        in its own words (eg a name filled from a file's fields, REQ-17)
# Outputs:
#   Warnings to STDERR, unless quiet
# Returns:
#   0 on success, 2 if the name is refused only as too long, 1 if refused
#   for any other reason
#######################################
function cleanName {
    local LC_ALL=C.UTF-8
    local _given _name _stem _bytes _quiet=0
    [[ "${3:-}" == quiet ]] && _quiet=1
    nfcText "$1" _given
    squeezeSpaces "$_given" _given
    squeezeSpaces "${_given//[^a-zA-Z0-9 _${_silNamePunct}${_silTagLatin1}-]/}" _name
    while [[ "$_name" == [-.\ ]* ]]; do
        _name="${_name:1}"
    done

    if [[ -z "$_name" ]]; then
        if [[ -n "$_given" ]]; then
            (( _quiet )) || msgWarn "[!] Name '$_given' refused: it has no characters allowed in names
    (letters, digits, space and _ - . , + = @ % ^)"
            return 1
        fi
        printf -v "$2" '%s' ""
        return 0
    fi
    _stem="$(trim "${_name%%.*}")"
    if [[ "${_stem,,}" =~ ^(con|prn|aux|nul|com[0-9]|lpt[0-9])$ ]]; then
        (( _quiet )) || msgWarn "[!] Name '$_given' refused: Windows reserves the name '$_stem'"
        return 1
    fi
    if [[ "$_name" =~ ^[0-9A-Fa-f]{40}$ ]]; then
        (( _quiet )) || msgWarn "[!] Name '$_given' refused: it looks like an image hash"
        return 1
    fi
    _bytes="$(printf '%s' "$_name" | wc -c)"
    if (( _bytes > _silNameMaxBytes )); then
        (( _quiet )) || msgWarn "[!] Name refused: longer than $_silNameMaxBytes bytes ($_bytes): '$_given'"
        return 2
    fi
    (( _quiet )) || [[ "$_name" == "$_given" ]] || msgNote "[i] Name '$_given' changed to '$_name'"
    printf -v "$2" '%s' "$_name"
}

#######################################
# Read the names file into _silNames, and work out each named image's
# link name stem into _silNameStems. Names are grouped whatever their
# case, as Mac and Windows file systems ignore it; an image whose name is
# shared is numbered by its place among the group's hashes, sorted. If a
# hash has more than one line (eg after a git union merge), the last
# counts. Does nothing if the file hasn't changed since it was last read.
# What is read within $(...) or a pipeline is lost when that ends, so an
# operation on an image, or a loop over links, calls this first: the
# functions it then runs in $(...) find the names already read.
# Globals:
#   SIL_LIBRARY; sets _silNames, _silNameStems, _silNamesStamp
#######################################
function namesLoad {
    local LC_ALL=C.UTF-8
    local file="$SIL_LIBRARY/images/names.txt" stamp line hash key
    local -A count=() seen=()
    ## Checked often, so it starts only one process
    stamp="$(stat -c '%i %Y %s' -- "$file" 2> /dev/null)" || stamp=""
    stamp="$file $stamp"
    [[ "$stamp" == "$_silNamesStamp" ]] && return 0
    _silNames=()
    _silNameStems=()
    _silNamesStamp="$stamp"
    [[ -f "$file" ]] || return 0
    while IFS= read -r line || [[ -n "$line" ]]; do
        [[ "$line" =~ ^([0-9a-f]{40})\ (.+)$ ]] || continue
        _silNames[${BASH_REMATCH[1]}]="${BASH_REMATCH[2]}"
    done < "$file"
    (( ${#_silNames[@]} )) || return 0

    for hash in "${!_silNames[@]}"; do
        key="${_silNames[$hash],,}"
        count["$key"]=$(( ${count["$key"]:-0} + 1 ))
    done
    while IFS= read -r hash; do
        key="${_silNames[$hash],,}"
        if [[ "${count["$key"]}" == 1 ]]; then
            _silNameStems[$hash]="${_silNames[$hash]}"
        else
            seen["$key"]=$(( ${seen["$key"]:-0} + 1 ))
            _silNameStems[$hash]="${_silNames[$hash]}$_silNameNumberSep${seen["$key"]}"
        fi
    done < <(printf '%s\n' "${!_silNames[@]}" | LC_ALL=C sort)
}

#######################################
# Write _silNames to the names file, sorted by hash, one line per image,
# and read it back, for the link names it changes (namesLoad).
# Older libraries get the file's git union merge setting (REQ-10).
# Globals:
#   SIL_LIBRARY, _silNames; sets _silNameStems, _silNamesStamp
# Returns:
#   0 on success, 1 if the file can't be written
#######################################
function namesWrite {
    local tmp hash
    tmp="$(silMktemp)" || return 1
    {
        printf '%s\n' "# SIL image names - see REQ-16 in docs/requirements.md" \
            "# Each line: <image hash> <name>" \
            "# Images with no name have no line. Tag links are named after the name," \
            "# numbered (eg Duck~1, Duck~2) when several images share it"
        for hash in "${!_silNames[@]}"; do
            printf '%s %s\n' "$hash" "${_silNames[$hash]}"
        done | LC_ALL=C sort
    } | writeWhole "$tmp" || { rm -f -- "$tmp"; return 1; }
    placeLibraryFile "$tmp" "$(namesFile)" || return 1
    _silNamesStamp=""
    namesLoad
    ensureFileLine "$SIL_LIBRARY/.gitattributes" "images/names.txt merge=union"
}

#######################################
# A stored image's user-set name.
# Arguments:
#   $1 - Image hash
# Outputs:
#   The name to STDOUT
# Returns:
#   0 if it has a name, 1 otherwise
#######################################
function nameOf {
    namesLoad
    [[ -n "${_silNames[$1]:-}" ]] || return 1
    printf '%s\n' "${_silNames[$1]}"
}

#######################################
# The name a stored file's tag links are given: its image's name stem
# (namesLoad), or its hash if unnamed, with the file's suffix.
# Arguments:
#   $1 - Stored image path, or file name
#   $2 - Name of the variable to receive the link name
#######################################
function nameLinkFor {
    namesLoad
    nameLinkLoaded "$1" "$2"
}

#######################################
# As nameLinkFor, for a loop over many links: it doesn't look whether the
# names file has changed, which would start a process for every link.
# Globals:
#   _silNameStems (loaded by the caller)
# Arguments:
#   $1 - Stored image path, or file name
#   $2 - Name of the variable to receive the link name
#######################################
function nameLinkLoaded {
    local _file="${1##*/}"
    local _hash="${_file%%.*}"
    printf -v "$2" '%s.%s' "${_silNameStems[$_hash]:-$_hash}" "${_file#*.}"
}

#######################################
# The hashes of the named images sharing a name, whatever its case.
# Globals:
#   _silNames (loaded by the caller)
# Arguments:
#   $1 - Name
# Outputs:
#   One hash per line to STDOUT
#######################################
function nameSharers {
    local LC_ALL=C.UTF-8
    local hash key="${1,,}"
    [[ -n "$key" ]] || return 0
    for hash in "${!_silNames[@]}"; do
        [[ "${_silNames[$hash],,}" == "$key" ]] && printf '%s\n' "$hash"
    done
}

#######################################
# Rename tag links that don't have the name nameLinkFor gives them. Links
# moving are first set aside under a temporary name, so images swapping
# numbers (Duck~1 and Duck~2) don't overwrite each other's links. One
# left aside by an interruption has the wrong name, so CHECK reports it
# and REBUILD names it.
# Inputs:
#   One '<link path><TAB><link target>' line per link, on STDIN
# Outputs:
#   Problems to STDERR
# Returns:
#   0 on success, 1 if any link could not be renamed
#######################################
function renameTagLinks {
    local link target want aside move rv=0
    local -a moves=()
    namesLoad
    while IFS=$'\t' read -r link target; do
        [[ -n "$link" ]] || continue
        nameLinkLoaded "$target" want
        [[ "${link##*/}" == "$want" ]] && continue
        aside="${link%/*}/.sil-name.${target##*/}"
        ## One already aside (an interrupted rename) only needs its new name
        if [[ "$link" != "$aside" ]]; then
            mv -T -- "$link" "$aside" || { rv=1; continue; }
        fi
        moves+=("$aside"$'\t'"${link%/*}/$want")
    done
    for move in "${moves[@]}"; do
        aside="${move%%$'\t'*}"
        want="${move#*$'\t'}"
        if [[ -e "$want" || -L "$want" ]]; then
            msgNote "[i] Tag link not renamed, as '${want##*/}' is already there: ${aside#"$SIL_LIBRARY"/}
    Fix: sil REBUILD"
            rv=1
            continue
        fi
        mv -T -- "$aside" "$want" || rv=1
    done
    return "$rv"
}

#######################################
# Give the tag links of some images the names they should have
# (renameTagLinks). Their links are found in one search, however many images
# there are, as a media folder may name thousands.
# Globals:
#   SIL_LIBRARY
# Arguments:
#   Image hashes; repeats are harmless
# Returns:
#   0 on success, 1 if any link could not be renamed
#######################################
function nameRelinkImages {
    local hash f
    local -a files=()
    local -A seen=()
    for hash in "$@"; do
        [[ -z "${seen[$hash]:-}" ]] || continue
        seen[$hash]=1
        for f in "$SIL_LIBRARY/images/${hash:0:2}/$hash".*; do
            [[ -f "$f" ]] && files+=("${f##*/}")
        done
    done
    (( ${#files[@]} )) || return 0
    printf '%s\n' "${files[@]}" | tagListSearch files | renameTagLinks
}

#######################################
# Give every tag link reaching a stored image the name it should have
# (REBUILD).
# Globals:
#   SIL_LIBRARY
# Outputs:
#   How many links were renamed, and problems, to STDERR
# Returns:
#   0 on success, 1 if any link could not be renamed
#######################################
function nameRelinkAll {
    local n rv=0
    n="$(misnamedTagLinks | wc -l)"
    (( n )) || return 0
    find "$SIL_LIBRARY/tags" -type l -xtype f -printf '%p\t%l\n' | renameTagLinks || rv=1
    msgInfo "  Renamed $(countOf "$n" "tag link after its image's name" "tag links after their images' names")"
    return "$rv"
}

#######################################
# Find tag links reaching a stored image whose name isn't the one
# nameLinkFor gives (eg after a git merge of names, or an interrupted
# rename).
# Globals:
#   SIL_LIBRARY, _silStoredNameRe
# Outputs:
#   One link path per line to STDOUT
#######################################
function misnamedTagLinks {
    local link target want
    namesLoad
    while IFS=$'\t' read -r link target; do
        target="${target##*/}"
        [[ "$target" =~ $_silStoredNameRe ]] || continue
        nameLinkLoaded "$target" want
        [[ "${link##*/}" == "$want" ]] || printf '%s\n' "$link"
    done < <(find "$SIL_LIBRARY/tags" -type l -xtype f -printf '%p\t%l\n')
}

#######################################
# Set or clear a stored image's name, renaming its tag links, and those
# of images whose numbering changes with it (sharing the old or new name).
# Arguments:
#   $1 - Image hash
#   $2 - The name, already cleaned (cleanName); empty to clear it
# Returns:
#   0 on success, 1 if the names file can't be written or a link can't
#   be renamed
#######################################
function nameSet {
    local hash="$1" name="$2" old
    local -a affected=()
    namesLoad
    old="${_silNames[$hash]:-}"
    [[ "$old" == "$name" ]] && return 0
    mapfile -t affected < <(nameSharers "$old"; nameSharers "$name")
    if [[ -n "$name" ]]; then
        _silNames[$hash]="$name"
    else
        unset '_silNames[$hash]'
    fi
    namesWrite || return 1
    nameRelinkImages "$hash" "${affected[@]}"
}

#######################################
# Set or clear the names of many stored images at once: one write of the
# names file, then one renaming of links, including those of images whose
# numbering changes. With nameSet, each name added to a shared one would
# rename the links of all those before it. Can be run again if interrupted.
# Globals:
#   _silNames; _silNamesTouched, cleared once done
# Arguments:
#   $1 - Name of an associative array of clean names (cleanName) by image
#        hash; an empty one clears the image's name
# Returns:
#   0 on success, 1 if the names file can't be written, 2 if a link can't be
#   renamed
#######################################
function namesSetAll {
    local LC_ALL=C.UTF-8
    local -n _give="$1"
    local _hash _name _rv=0
    local -a _affected=()
    namesLoad
    for _hash in "${!_give[@]}"; do
        ## Keyed after a '=', as a name may be '@', which bash would take as
        ## every key
        _name="${_silNames[$_hash]:-}"
        _silNamesTouched["=${_name,,}"]=1
        _name="${_give[$_hash]}"
        _silNamesTouched["=${_name,,}"]=1
        if [[ -n "$_name" ]]; then
            _silNames[$_hash]="$_name"
        else
            unset '_silNames[$_hash]'
        fi
    done
    if ! namesWrite; then
        ## Those in memory aren't in the file, so are read again when needed
        _silNamesStamp=""
        _silNamesTouched=()
        return 1
    fi
    for _hash in "${!_silNames[@]}"; do
        _name="${_silNames[$_hash]}"
        [[ -z "${_silNamesTouched["=${_name,,}"]:-}" ]] || _affected+=("$_hash")
    done
    nameRelinkImages "${!_give[@]}" "${_affected[@]}" || _rv=2
    _silNamesTouched=()
    return "$_rv"
}

#######################################
# Move names to new hashes, for images renamed by REBUILD or replaced
# (KEEPLARGER, REFETCH). An image that already has a name keeps its own.
# Links are renamed for any numbering that changes. A name held for an old
# hash (nameHold) is held for the new one, a too-long title listed for
# it (logLongTitle) is listed for the new one, and name changes saved for
# review (nameReviewAdd) are asked about the new one.
# Globals:
#   Updates _silNamesHeld, _silTitleHashes, _silTitleAt
# Arguments:
#   $1 - File of "<old hash> <new hash>" lines
# Returns:
#   0 on success, 1 if the names file or the saved name changes can't be
#   written, or a link can't be renamed
#######################################
function namesRehash {
    local old new name at rv=0
    local -a moved=() names=() affected=()
    nameReviewRehash "$1" || rv=1
    namesLoad
    while read -r old new; do
        at="${_silTitleAt[$old $SIL_LIBRARY]:-}"
        if [[ -n "$at" ]]; then
            _silTitleHashes[at]="$new"
            _silTitleAt[$new $SIL_LIBRARY]="$at"
        fi
        if [[ -n "${_silNamesHeld[$old]:-}" ]]; then
            _silNamesHeld[$new]="${_silNamesHeld[$old]}"
            unset '_silNamesHeld[$old]'
        fi
        name="${_silNames[$old]:-}"
        [[ -n "$name" ]] || continue
        unset '_silNames[$old]'
        [[ -n "${_silNames[$new]:-}" ]] || _silNames[$new]="$name"
        moved+=("$new")
        names+=("$name")
    done < "$1"
    (( ${#moved[@]} )) || return "$rv"
    namesWrite || return 1
    for name in "${names[@]}"; do
        mapfile -t -O "${#affected[@]}" affected < <(nameSharers "$name")
    done
    nameRelinkImages "${moved[@]}" "${affected[@]}" || rv=1
    return "$rv"
}

#######################################
# Check the names file (CHECK): malformed lines, names of images that
# aren't stored, images with more than one name, and names cleanName
# would change. Then report tag links not named as they should be.
# Globals:
#   SIL_LIBRARY
# Arguments:
#   $1 - Name of an associative array keyed by the stored images' hashes
#   $2 - Name of the variable to receive the number of problems found
# Outputs:
#   Problems to STDERR
#######################################
function namesCheck {
    local -n _stored="$1"
    local _file _line _lineNum=0 _hash _name _clean _problems=0
    local -a _misnamed
    local -A seen=()
    _file="$(namesFile)"
    if [[ -f "$_file" ]]; then
        while IFS= read -r _line || [[ -n "$_line" ]]; do
            _lineNum=$(( _lineNum + 1 ))
            [[ -z "$_line" || "$_line" == \#* ]] && continue
            if [[ ! "$_line" =~ ^([0-9a-f]{40})\ (.+)$ ]]; then
                msgWarn "[!] Malformed names line $_lineNum: $_line
    Fix: correct or remove this line in images/names.txt"
                _problems=$(( _problems + 1 ))
                continue
            fi
            _hash="${BASH_REMATCH[1]}"
            _name="${BASH_REMATCH[2]}"
            if [[ -z "${_stored[$_hash]:-}" ]]; then
                msgWarn "[!] Name recorded for an image that isn't stored: $_line
    Fix: sil REBUILD removes it"
                _problems=$(( _problems + 1 ))
            fi
            if [[ -n "${seen[$_hash]:-}" ]]; then
                msgWarn "[!] Image named more than once (eg by a git merge): $_hash
    '${seen[$_hash]}' and '$_name'; the last line counts
    Fix: remove the unwanted line from images/names.txt, then run sil REBUILD"
                _problems=$(( _problems + 1 ))
            fi
            seen[$_hash]="$_name"
            if ! cleanName "$_name" _clean 2> /dev/null || [[ "$_clean" != "$_name" ]]; then
                msgWarn "[!] Name with characters not allowed in names, line $_lineNum: $_name
    Fix: correct it in images/names.txt, then run sil REBUILD"
                _problems=$(( _problems + 1 ))
            fi
        done < "$_file"
    fi
    mapfile -t _misnamed < <(misnamedTagLinks)
    if (( ${#_misnamed[@]} )); then
        msgWarn "[!] $(countOf "${#_misnamed[@]}" "tag link isn't named after its image's name" "tag links aren't named after their images' names"), eg:
$(printf '    %s\n' "${_misnamed[@]#"$SIL_LIBRARY"/}" | head -n 5)
    Fix: sil REBUILD"
        _problems=$(( _problems + 1 ))
    fi
    printf -v "$2" '%s' "$_problems"
}

#######################################
# Tidy the names file (REBUILD): one line per image, sorted, keeping the
# last of repeated lines, and dropping names of images no longer stored.
# Commercial audio git left out of this copy keeps its name while tag links
# reach it (linkedAbsentAudio, REQ-10).
# Globals:
#   SIL_LIBRARY, _silNames
# Outputs:
#   What was dropped to STDERR
# Returns:
#   0 on success, 1 if the file can't be written
#######################################
function namesTidy {
    local hash dropped=0
    local -A absent=()
    [[ -f "$(namesFile)" ]] || return 0
    linkedAbsentAudio absent
    _silNamesStamp=""
    namesLoad
    for hash in "${!_silNames[@]}"; do
        if [[ -z "${absent[$hash]:-}" ]] && ! findStoredImage "$hash" > /dev/null; then
            unset '_silNames[$hash]'
            dropped=$(( dropped + 1 ))
        fi
    done
    namesWrite || return 1
    (( dropped )) && msgInfo "  Removed $(countOf "$dropped" "name of an image" "names of images") no longer stored"
    return 0
}

#######################################
# Read the shorthand for NAME in a manifest: a whole line in double or
# single quotes, eg "Duck in a Tuxedo". Quotes can't appear in names, so
# such a line is never anything else.
# Arguments:
#   $1 - Manifest line, trimmed
#   $2 - Name of the variable to receive the text between the quotes
# Returns:
#   0 if the line is quoted, 1 otherwise
#######################################
function quotedNameLine {
    [[ ${#1} -ge 2 && ( "$1" == \"*\" || "$1" == \'*\' ) ]] || return 1
    printf -v "$2" '%s' "${1:1:${#1}-2}"
}

#######################################
# Make a NAME wait for the next image (REQ-16). The name is cleaned
# (cleanName); a refused name is dropped, but one too long is kept apart,
# to be listed with its image. A NAME already waiting is replaced, with a
# warning, as each NAME is for one image.
# Globals:
#   Sets _silNameNext, _silNameNextSet, _silNameNextFrom, _silNameNextLong
# Arguments:
#   $1 - Name as given; empty to clear the next image's name
#   $2 - Where it was given, eg 'list.txt line 4'
# Outputs:
#   Warnings to STDERR; the name itself is reported when applied
# Returns:
#   0 on success, 1 if the name was refused
#######################################
function nameNextSet {
    local clean refused=0
    if (( _silNameNextSet )); then
        msgWarn "[!] NAME '$_silNameNext' ($_silNameNextFrom) had no image after it - replaced by the NAME at $2"
    fi
    _silNameNextSet=0
    _silNameNextLong=""
    cleanName "$1" clean || refused=$?
    if (( refused )); then
        (( refused != 2 )) || _silNameNextLong="$1"
        msgWarn "    Found in: $2; it is not applied"
        return 1
    fi
    _silNameNext="$clean"
    _silNameNextSet=1
    _silNameNextFrom="$2"
}

#######################################
# Warn about a NAME left waiting with no image after it, and drop it. One
# too long is dropped quietly, having been warned about when it was given.
# Globals:
#   _silNameNext, _silNameNextFrom; clears _silNameNextSet, _silNameNextLong
# Arguments:
#   $1 - Why there was no image, eg 'the manifest ended'
# Returns:
#   1 if a NAME was dropped, 0 otherwise
#######################################
function nameNextDrop {
    _silNameNextLong=""
    (( _silNameNextSet )) || return 0
    _silNameNextSet=0
    msgNote "[i] NAME '$_silNameNext' ($_silNameNextFrom) ignored: $1"
    return 1
}

#######################################
# Give the waiting NAME, if any, to the image now being processed, so
# that it applies to this image only.
# Globals:
#   _silNameNext, _silNameNextSet, _silNameNextFrom, _silNameNextLong; sets
#   _silNameUsed, _silNameUsedSet, _silNameUsedFrom, _silNameUsedLong
#######################################
function nameTake {
    _silNameUsed="$_silNameNext"
    _silNameUsedSet="$_silNameNextSet"
    _silNameUsedFrom="$_silNameNextFrom"
    _silNameUsedLong="$_silNameNextLong"
    _silNameNextSet=0
    _silNameNextLong=""
}

#######################################
# Where a NAME came from, for the message reporting it, eg ' (via line
# 49)'. A manifest's path is dropped, as its lines are reported while it
# runs.
# Arguments:
#   $1 - Where the NAME was given, eg 'list.txt line 49'; may be empty
# Outputs:
#   The text to append to STDOUT; nothing if $1 is empty
#######################################
function nameVia {
    [[ -n "$1" ]] || return 0
    if [[ "$1" =~ (^|\ )(line\ [0-9]+)$ ]]; then
        printf ' (via %s)' "${BASH_REMATCH[2]}"
    else
        printf ' (via %s)' "$1"
    fi
}

#######################################
# Leave an image the name it has, though a URL, file or media folder brought
# a different one: the change is saved for the user to review at the end of
# the run (nameReviewAdd, REQ-23). Its NAME is then dropped, so that a retry
# of the file doesn't bring it again. With HEADLESS, nothing is saved, and it
# is left to the caller to report.
# Globals:
#   SIL_HEADLESS, _silNameUsed, _silNameUsedFrom; updates _silNameUsedSet,
#   _silNameUnasked
# Arguments:
#   $1 - Image hash
#   $2 - The name it has
# Outputs:
#   What was done to STDERR
# Returns:
#   0 if saved for review; 1 if the question could not be recorded; 2 if it
#   can't be asked (HEADLESS), with _silNameUnasked saying why
#######################################
function nameConflict {
    local hash="$1" old="$2" new="$_silNameUsed" via
    if flagIsSet HEADLESS; then
        _silNameUnasked="${hash:0:12} is named '$old'; not asked whether to rename it '$new'"
        [[ -n "$new" ]] || _silNameUnasked="${hash:0:12} is named '$old'; not asked whether to remove it"
        return 2
    fi
    if ! nameReviewAdd "$hash" "$new" "$_silNameUsedFrom"; then
        msgWarn "[!] Name kept: '$old'. Could not save the change to '$new' for review in $(nameReviewFile)"
        return 1
    fi
    via="$(nameVia "$_silNameUsedFrom")"
    if [[ -n "$new" ]]; then
        msgNote "[i] Name kept: '$old'. To be reviewed: '$new'$via"
    else
        msgNote "[i] Name kept: '$old'. To be reviewed: removing it$via"
    fi
    _silNameUsedSet=0
}

#######################################
# Hold the NAME taken by a file of a media folder (nameTake), to be given
# with the others at the end of the folder (namesHeldApply, REQ-18). A file
# that has a different name keeps it, and the change is saved for review
# (nameConflict). An empty NAME removes nothing, so asks nothing.
# Globals:
#   _silNameUsed, _silNameUsedFrom; updates _silNamesHeld, _silNameUsedSet
# Arguments:
#   $1 - Hash of the stored file
# Outputs:
#   Any name kept to STDERR
# Returns:
#   0 if held, or nothing is left to do; otherwise as nameConflict
#######################################
function nameHold {
    local hash="$1" new="$_silNameUsed" old
    namesLoad
    old="${_silNames[$hash]:-}"
    if [[ -z "$old" ]]; then
        [[ -z "$new" ]] || _silNamesHeld[$hash]="$new"
        return 0
    fi
    if [[ "$old" == "$new" ]]; then
        msgInfo "  Name: '$old' (existing exact name)$(nameVia "$_silNameUsedFrom")"
        return 0
    fi
    if [[ -z "$new" ]]; then
        _silNameUsedSet=0
        return 0
    fi
    nameConflict "$hash" "$old"
}

#######################################
# Give the held names (nameHold) to their files, together (namesSetAll),
# except any that has a name by now. Does nothing if none are held. Also run by
# sil.sh as it exits, so that a halted or interrupted folder load names the
# files it stored. The names are held until it finishes, so it can be run
# again if interrupted itself.
# Globals:
#   Clears _silNamesHeld, _silNameHolding
# Outputs:
#   The names given, and problems, to STDERR
# Returns:
#   0 on success, 1 if the names file can't be written or a link can't be
#   renamed
#######################################
function namesHeldApply {
    local hash name failed=0
    local -A count=()
    # shellcheck disable=SC2034  # Read by namesSetAll, through its name
    local -A give=()
    _silNameHolding=0
    (( ${#_silNamesHeld[@]} )) || return 0
    msgStatus "  Naming the files loaded: ${#_silNamesHeld[@]}"
    namesLoad
    for hash in "${!_silNamesHeld[@]}"; do
        name="${_silNamesHeld[$hash]}"
        # shellcheck disable=SC2034
        give[$hash]="${_silNames[$hash]:-$name}"
        count[$name]=$(( ${count[$name]:-0} + 1 ))
    done
    namesSetAll give || failed=$?
    if (( failed != 1 )); then
        for name in "${!count[@]}"; do
            msgInfo "  Named: '$name' (files: ${count[$name]})"
        done
    else
        msgWarn "[!] Could not record the folder's names in $(namesFile)
    To name its files: load the folder again, with its NAME"
    fi
    _silNamesHeld=()
    (( ! failed ))
}

#######################################
# Record the names waiting from consecutive manifest lines (applyName),
# together (namesSetAll, REQ-16). Does nothing if none are. Also run by sil.sh
# as it exits, so that a halted or interrupted manifest keeps the names it had
# reached. They wait until it finishes, so it can be run again if interrupted
# itself.
# Globals:
#   Clears _silNamesBatch
# Outputs:
#   How many were recorded, and problems, to STDERR
# Returns:
#   0 on success, 1 if the names file can't be written or a link can't be
#   renamed
#######################################
function namesBatchApply {
    local n="${#_silNamesBatch[@]}" failed=0
    (( n )) || return 0
    msgStatus "  Recording names: $n"
    namesSetAll _silNamesBatch || failed=$?
    if (( failed == 1 )); then
        msgWarn "[!] Could not record $(countOf "$n" "name change") in $(namesFile)
    Run the manifest's NAME lines again"
    else
        msgInfo "  Recorded $(countOf "$n" "name change")"
    fi
    _silNamesBatch=()
    (( ! failed ))
}

#######################################
# Apply the NAME taken by this image (nameTake), if any (REQ-16). A name
# given with a hash, or for a newly stored image, is applied as it is. One
# given with a hash in a manifest waits to be recorded with those on the lines
# after it (namesBatchApply).
# An image already stored, but found by URL or file (eg a DUPE), keeps a
# different name it already has, and the change is saved for review
# (nameConflict).
# Globals:
#   _silNameUsed, _silNameUsedFrom; updates _silNameUsedSet, _silNameUnasked,
#   _silNamesBatch
# Arguments:
#   $1 - Image hash
#   $2 - 'set', 'batch' or 'ask' (_silNameMode), as described above
# Outputs:
#   What was done to STDERR
# Returns:
#   0 on success, or if waiting or saved for review; 1 if the name or the question
#   could not be recorded; 2 if it can't be asked (HEADLESS), with
#   _silNameUnasked saying why
#######################################
function applyName {
    local hash="$1" new="$_silNameUsed" old via
    (( _silNameUsedSet )) || return 0
    via="$(nameVia "$_silNameUsedFrom")"
    old="$(nameOf "$hash")" || old=""
    ## An earlier line may have named it, with the name still waiting
    [[ -z "${_silNamesBatch[$hash]+x}" ]] || old="${_silNamesBatch[$hash]}"
    if [[ "$old" == "$new" ]]; then
        if [[ -n "$new" ]]; then
            msgInfo "  Name: '$new' (existing exact name)$via"
        else
            msgInfo "  Name cleared: it had none$via"
        fi
        return 0
    fi
    if [[ "$2" == ask && -n "$old" ]]; then
        nameConflict "$hash" "$old"
        return
    fi
    if [[ "$2" == batch ]]; then
        _silNamesBatch[$hash]="$new"
        if [[ -z "$new" ]]; then
            msgInfo "  Name to be removed: '$old'$via"
        elif [[ -n "$old" ]]; then
            msgInfo "  To be named: '$new' (was '$old')$via"
        else
            msgInfo "  To be named: '$new'$via"
        fi
        return 0
    fi
    if ! nameSet "$hash" "$new"; then
        msgWarn "[!] Could not record the name in $(namesFile)"
        return 1
    fi
    if [[ -n "$new" && -n "$old" ]]; then
        msgInfo "  Named: '$new' (was '$old')$via"
    elif [[ -n "$new" ]]; then
        msgInfo "  Named: '$new'$via"
    else
        msgInfo "  Name removed: '$old'$via"
    fi
}
