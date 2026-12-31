## Stored images and the fingerprint index - see REQ-05

srcLib "params"
srcLib "image"

## A stored image's file name: <hash>.<suffix>
declare -g _silStoredNameRe='^([0-9a-f]{40})\.[a-z0-9]+$'

## Image layout (REQ-05), recorded in each library's images/layout.txt:
##   1 - images/<hash 1-2>/<hash 3-4>/<hash>.<suffix>, until 2026-11
##   2 - images/<hash 1-2>/<hash>.<suffix>
declare -g _silImageLayout=2

#######################################
# Move a finished temp file to its final place in the library, with the
# permissions SHARED calls for. mktemp's private mode ignores the umask, and
# a move would otherwise keep it.
# Globals:
#   SIL_SHARED
# Arguments:
#   $1 - Finished temp file
#   $2 - Final path
# Returns:
#   0 on success, 1 otherwise
#######################################
function placeLibraryFile {
    local mode=600
    flagIsSet SHARED && mode=644
    chmod "$mode" -- "$1" && mv -- "$1" "$2"
}

#######################################
# Path of the library's fingerprint index.
# Globals:
#   SIL_LIBRARY
# Outputs:
#   Path to STDOUT
#######################################
function indexFile {
    printf '%s\n' "$SIL_LIBRARY/images/fingerprints.txt"
}

#######################################
# Write the explanatory header that starts every fingerprint index.
# Arguments:
#   $1 - Path to write to (overwritten)
#######################################
function indexWriteHeader {
    cat > "$1" << 'EOF'
# SIL fingerprint index - see REQ-05 in docs/requirements.md
# Each line: <image hash> <fingerprint as 64 hexadecimal characters>
# Regenerate from the stored images with: sil REBUILD
EOF
}

#######################################
# Path of a library's layout file, which records the image layout its
# images are stored in (_silImageLayout).
# Arguments:
#   $1 - Library path
# Outputs:
#   Path to STDOUT
#######################################
function layoutFile {
    printf '%s\n' "$1/images/layout.txt"
}

#######################################
# Record that a library's images are stored in the current layout.
# Arguments:
#   $1 - Library path
# Returns:
#   0 on success, 1 if the layout file can't be written
#######################################
function layoutWrite {
    {
        printf '# SIL image layout - see REQ-05 in docs/requirements.md\n'
        printf '# Images are stored as images/<first 2 characters of hash>/<hash>.<suffix>\n'
        printf '# Written by sil. Libraries in older layouts are moved to this one by: sil REBUILD\n'
        printf 'layout %s\n' "$_silImageLayout"
    } 2> /dev/null > "$(layoutFile "$1")"
}

#######################################
# The image layout a library's images are stored in. Libraries from before
# the layout file are layout 1, unless images holds no folders at all: with
# no images to move, such a library (new, a fresh clone, or made by hand)
# is given a layout file and is current.
# Arguments:
#   $1 - Library path
# Outputs:
#   Layout number to STDOUT; 0 if the layout file is unreadable
#######################################
function libraryLayout {
    local lib="$1" file line
    file="$(layoutFile "$lib")"
    if [[ -f "$file" ]]; then
        line="$(grep -v '^#' -- "$file" 2> /dev/null | head -n 1)"
        if [[ "$line" =~ ^layout\ ([0-9]+)$ ]]; then
            printf '%s\n' "${BASH_REMATCH[1]}"
        else
            printf '0\n'
        fi
    elif [[ -z "$(find "$lib/images" -mindepth 1 -maxdepth 1 -type d -print -quit 2> /dev/null)" ]]; then
        layoutWrite "$lib"
        printf '%s\n' "$_silImageLayout"
    else
        printf '1\n'
    fi
}

#######################################
# Path at which an image with a given hash and suffix is stored.
# Globals:
#   SIL_LIBRARY
# Arguments:
#   $1 - Image hash
#   $2 - Suffix, eg jpg
# Outputs:
#   Path to STDOUT
#######################################
function storedImagePath {
    printf '%s\n' "$SIL_LIBRARY/images/${1:0:2}/$1.$2"
}

#######################################
# Find a stored image by its hash, whatever its suffix.
# Globals:
#   SIL_LIBRARY
# Arguments:
#   $1 - Image hash
# Outputs:
#   Path to STDOUT
# Returns:
#   0 if found, 1 otherwise
#######################################
function findStoredImage {
    local hash="${1,,}" f
    [[ "$hash" =~ ^[0-9a-f]{40}$ ]] || return 1
    for f in "$SIL_LIBRARY/images/${hash:0:2}/$hash".*; do
        if [[ -f "$f" ]]; then
            printf '%s\n' "$f"
            return 0
        fi
    done
    return 1
}

#######################################
# Find the one stored image whose hash starts with a given fragment, as
# people may abbreviate a hash, eg 106b9886c90. A full hash is a fragment
# too. Fails with a warning if no image or several images match.
# Globals:
#   SIL_LIBRARY
# Arguments:
#   $1 - Hash, or its first characters (case-insensitive)
#   $2 - Name of the variable to receive the stored image's path
# Outputs:
#   A warning to STDERR when it fails
# Returns:
#   0 if exactly one image matches, 1 otherwise
#######################################
function findStoredPrefix {
    local _frag="${1,,}" _resultVar="$2" _f _name
    local -a _found=() _files
    if [[ ! "$_frag" =~ ^[0-9a-f]{1,40}$ ]]; then
        msgWarn "[?] Not an image hash or the start of one: '$1'"
        return 1
    fi
    ## Images are kept in folders named by their hash's first 2 characters
    if (( ${#_frag} == 1 )); then
        _files=("$SIL_LIBRARY/images/$_frag"?/"$_frag"*)
    else
        _files=("$SIL_LIBRARY/images/${_frag:0:2}/$_frag"*)
    fi
    for _f in "${_files[@]}"; do
        _name="${_f##*/}"
        [[ -f "$_f" && "$_name" =~ $_silStoredNameRe ]] && _found+=("$_f")
    done
    if (( ${#_found[@]} == 0 )); then
        msgWarn "[!] No image in the library has a hash starting '$_frag'"
        return 1
    fi
    if (( ${#_found[@]} > 1 )); then
        msgWarn "[?] ${#_found[@]} images have a hash starting '$_frag'; give more of it:
$(printf '    %s\n' "${_found[@]##*/}" | head -n 10)"
        return 1
    fi
    printf -v "$_resultVar" '%s' "${_found[0]}"
}

#######################################
# Test whether an image hash is in the fingerprint index.
# Arguments:
#   $1 - Image hash
# Returns:
#   0 if present, 1 otherwise
#######################################
function indexHas {
    grep -q "^$1 " "$(indexFile)" 2> /dev/null
}

#######################################
# Write a fingerprint index: the header, then entry lines sorted by hash
# with repeats removed. Sorting (in the C locale, so it is identical on
# every machine) keeps git diffs and merges small (REQ-10).
# Arguments:
#   $1 - Path to write to (overwritten)
# Inputs:
#   Entry lines on STDIN; comment lines are dropped
#######################################
function indexWriteSorted {
    {
        indexWriteHeader /dev/stdout
        grep -v '^#' | LC_ALL=C sort -u
    } | writeWhole "$1"
}

#######################################
# Add an image to the fingerprint index, unless already present, keeping
# the index sorted.
# Arguments:
#   $1 - Image hash
#   $2 - Raw fingerprint (base64)
# Returns:
#   0 on success, 1 if the fingerprint is malformed or the index can't
#   be written
#######################################
function indexAdd {
    local index hex tmp
    index="$(indexFile)"
    hex="$(fingerprintToHex "$2")" || return 1
    indexHas "$1" && return 0
    tmp="$(silMktemp)" || return 1
    { [[ -f "$index" ]] && cat -- "$index"; printf '%s %s\n' "$1" "$hex"; } \
        | indexWriteSorted "$tmp"
    placeLibraryFile "$tmp" "$index"
}

#######################################
# Remove an image from the fingerprint index.
# Arguments:
#   $1 - Image hash
# Returns:
#   0 on success (including when it wasn't listed), 1 if the index
#   can't be written
#######################################
function indexRemove {
    local index tmp
    index="$(indexFile)"
    indexHas "$1" || return 0
    tmp="$(silMktemp)" || return 1
    grep -v "^$1 " -- "$index" | indexWriteSorted "$tmp"
    placeLibraryFile "$tmp" "$index"
}

#######################################
# Find indexed images similar to a fingerprint (see REQ-05 for the rule).
# Arguments:
#   $1 - Raw fingerprint (base64)
#   $2 - Similarity percentage, eg $SIL_THRESHOLD
# Outputs:
#   One "<differing bits> <hash>" line per match to STDOUT, closest
#   first; nothing if there are no matches
# Returns:
#   0 on success, 1 if the fingerprint is malformed
#######################################
function indexMatch {
    local index hex
    index="$(indexFile)"
    hex="$(fingerprintToHex "$1")" || return 1
    [[ -f "$index" ]] || return 0
    awk -v q="$hex" -v maxbits="$(( 256 * (100 - $2) / 100 ))" '
        BEGIN {
            ## pop["xy"]: bits differing between hex digits x and y
            h = "0123456789abcdef"
            for (i = 0; i < 16; i++) for (j = 0; j < 16; j++) {
                x = i; y = j; c = 0
                for (b = 0; b < 4; b++) {
                    if (x % 2 != y % 2) c++
                    x = int(x / 2); y = int(y / 2)
                }
                pop[substr(h, i + 1, 1) substr(h, j + 1, 1)] = c
            }
        }
        /^#/ || NF != 2 || length($2) != 64 { next }
        {
            d = 0
            for (k = 1; k <= 64 && d <= maxbits; k++)
                d += pop[substr(q, k, 1) substr($2, k, 1)]
            if (d <= maxbits) print d, $1
        }' "$index" | sort -n -k1,1
}

#######################################
# Store an image file in the library under its hash, and add it to the
# fingerprint index. Does not check for similar images; callers do that
# first with indexMatch. Audio is stored under its ID, with no index line
# (AUD-02); commercial audio is listed in images/.gitignore (REQ-10).
# Arguments:
#   $1 - Image or audio file (already shrunk etc; stored exactly as is)
#   $2 - Name of the variable to receive the image hash
#   $3 - Optional raw fingerprint of the file, if already computed
# Returns:
#   0 on success; 1 if not a supported, readable image, or it can't be
#   written to the library
#######################################
function storeImage {
    local _src="$1" _resultVar="$2" _fp="${3:-}"
    local _format _hash _dest _tmp _audio=""
    _format="$(imageFormat "$_src")" || return 1
    isAudioFormat "$_format" && _audio=1
    _hash="$(fileHash "$_src" "$_format")" || return 1
    [[ -n "$_audio" || -n "$_fp" ]] || _fp="$(imageFingerprint "$_src")" || return 1
    _dest="$(storedImagePath "$_hash" "$(formatSuffix "$_format")")"
    ## Commercial audio is listed first, so it is never stored unlisted
    [[ -z "$_audio" ]] || audioIgnoreAdd "$_src" "${_dest##*/}" || return 1
    if [[ ! -f "$_dest" ]]; then
        ## Copied in full, then moved into place, so an interrupted run can't
        ## leave part of an image under the name that marks it as stored
        _tmp="$(silMktemp)" || return 1
        if ! { mkdir -p -- "$(dirname -- "$_dest")" \
            && cp -- "$_src" "$_tmp" && placeLibraryFile "$_tmp" "$_dest"; }; then
            rm -f -- "$_tmp"
            return 1
        fi
    fi
    [[ -n "$_audio" ]] || indexAdd "$_hash" "$_fp" || return 1
    printf -v "$_resultVar" '%s' "$_hash"
}

#######################################
# Path of the library's sources file (REQ-05).
# Globals:
#   SIL_LIBRARY
# Outputs:
#   Path to STDOUT
#######################################
function sourcesFile {
    printf '%s\n' "$SIL_LIBRARY/images/sources.txt"
}

#######################################
# Write a sources file: its header, then entry lines in the order given,
# oldest first, with repeats (eg from a git union merge) removed.
# Arguments:
#   $1 - Path to write to (overwritten)
# Inputs:
#   Entry lines on STDIN; comment lines are dropped
#######################################
function sourcesWrite {
    {
        cat << 'EOF'
# SIL image sources - see REQ-05 in docs/requirements.md
# Each line: <image hash> <source URI>
# One line per distinct source of each image; removed with the image
EOF
        awk '!/^#/ && !seen[$0]++'
    } | writeWhole "$1"
}

## Line that keeps the full paths of local sources out of git (REQ-10)
declare -g _silLocalSourcesIgnore="/images/localSources.txt"

#######################################
# Path of the library's file of full paths of local sources (REQ-05). It
# is made when a path is first recorded, so may not exist.
# Globals:
#   SIL_LIBRARY, _silLocalSourcesIgnore
# Outputs:
#   Path to STDOUT
#######################################
function localSourcesFile {
    printf '%s\n' "$SIL_LIBRARY$_silLocalSourcesIgnore"
}

#######################################
# Write a local sources file, as sourcesWrite does a sources file.
# Arguments:
#   $1 - Path to write to (overwritten)
# Inputs:
#   Entry lines on STDIN; comment lines are dropped
#######################################
function localSourcesWrite {
    {
        cat << 'EOF'
# SIL full paths of local image sources - see REQ-05 in docs/requirements.md
# Each line: <image hash> <absolute path>
# Private to this copy of the library: .gitignore keeps it out of git
EOF
        awk '!/^#/ && !seen[$0]++'
    } | writeWhole "$1"
}

#######################################
# Add a line to the end of a sources or local sources file, unless it is
# already there.
# Arguments:
#   $1 - The file; made if missing
#   $2 - Function that writes it: sourcesWrite or localSourcesWrite
#   $3 - The line
# Returns:
#   0 on success, 1 if the file can't be written
#######################################
function sourceLineAdd {
    local file="$1" tmp
    grep -qxF -- "$3" "$file" 2> /dev/null && return 0
    tmp="$(silMktemp)" || return 1
    { [[ -f "$file" ]] && cat -- "$file"; printf '%s\n' "$3"; } | "$2" "$tmp"
    placeLibraryFile "$tmp" "$file"
}

#######################################
# The form in which a source is recorded: URLs as given, local files as
# file:<name>, without their folders, as the library may be shared.
# Arguments:
#   $1 - Source: a URL, or a local path
# Outputs:
#   The recorded form to STDOUT
#######################################
function sourceName {
    if [[ "$1" =~ ^[A-Za-z][A-Za-z0-9+.-]*:// ]]; then
        printf '%s\n' "$1"
    else
        printf 'file:%s\n' "$(basename -- "$1")"
    fi
}

#######################################
# Record where an image came from, unless already recorded.
# Arguments:
#   $1 - Image hash
#   $2 - Source: a URL, or a local path
# Returns:
#   0 on success, 1 if the file can't be written
#######################################
function sourceAdd {
    sourceRecord "$1" "$(sourceName "$2")"
}

#######################################
# Record a source already in its recorded form (sourceName), unless
# already recorded, eg one copied from another library's sources file.
# It is added at the end, so the file runs oldest to newest.
# Arguments:
#   $1 - Image hash
#   $2 - Source, as recorded: a URL, or file:<name>
# Returns:
#   0 on success, 1 if the file can't be written
#######################################
function sourceRecord {
    sourceLineAdd "$(sourcesFile)" sourcesWrite "$1 $2"
}

#######################################
# Make sure git leaves out the full paths of local sources (REQ-10).
# Globals:
#   SIL_LIBRARY, _silLocalSourcesIgnore
# Returns:
#   0 on success, 1 if .gitignore can't be written
#######################################
function localSourcesIgnore {
    ensureFileLine "$SIL_LIBRARY/.gitignore" "$_silLocalSourcesIgnore" 2> /dev/null
}

#######################################
# The form in which a local source's full path is recorded: absolute, from
# the current folder, keeping any symlinks in it as given.
# Arguments:
#   $1 - Path of the source, which exists
# Outputs:
#   The absolute path to STDOUT
#######################################
function localSourcePath {
    local path="$1" full
    [[ "$path" == /* ]] || path="$PWD/$path"
    ## Tidied by text alone, which is wrong for a '..' after a symlink to a
    ## folder: such a path is kept as it is
    full="$(realpath -ms -- "$path")"
    [[ "$full" -ef "$path" ]] || full="$path"
    printf '%s\n' "$full"
}

#######################################
# Record the full path of an image's local source, unless already
# recorded (localSourcePath).
# Arguments:
#   $1 - Image hash
#   $2 - Path of the source, which exists
# Outputs:
#   Why the path wasn't recorded, if so, to STDERR
# Returns:
#   0 on success, or if the path can't be written as a line; 1 if a file
#   can't be written
#######################################
function localSourceAdd {
    if [[ "$2" == *$'\n'* || ( "$2" != /* && "$PWD" == *$'\n'* ) ]]; then
        msgNote "[i] Full path not recorded, as it holds a line break"
        return 0
    fi
    localSourceRecord "$1" "$(localSourcePath "$2")"
}

#######################################
# Record an absolute path as it stands, eg one copied from another
# library. The file must be listed in .gitignore first, or nothing is
# recorded, so that a path is never shared.
# Arguments:
#   $1 - Image hash
#   $2 - Absolute path, with no line break
# Outputs:
#   A warning to STDERR when it fails
# Returns:
#   0 on success, 1 if .gitignore or the file can't be written
#######################################
function localSourceRecord {
    if ! localSourcesIgnore; then
        msgWarn "[!] Full path of the source not recorded, as $SIL_LIBRARY/.gitignore can't be changed to keep it out of git
    Fix: make that file writable, then load the file again"
        return 1
    fi
    sourceLineAdd "$(localSourcesFile)" localSourcesWrite "$1 $2" && return 0
    msgWarn "[!] Could not record the full path of the source in $(localSourcesFile)"
    return 1
}

#######################################
# List the stored images that a sources or local sources file records with
# a given source, oldest first. Lines whose image is gone are passed over.
# Arguments:
#   $1 - The file; may be missing
#   $2 - Source, exactly as recorded: a URL, or in a local sources file an
#        absolute path
# Outputs:
#   One image hash per line to STDOUT
#######################################
function sourceHashes {
    local hash
    [[ -f "$1" ]] || return 0
    ## ENVIRON, not -v, so backslashes in the source are not interpreted
    while IFS= read -r hash; do
        findStoredImage "$hash" > /dev/null && printf '%s\n' "$hash"
    done < <(SIL_SOURCE="$2" awk '!/^#/ && substr($0, 42) == ENVIRON["SIL_SOURCE"] { print $1 }' "$1")
    return 0
}

#######################################
# Find a stored image already recorded with a given source: the oldest, if
# several are.
# Arguments:
#   $1 - Source, exactly as recorded (eg a URL)
# Outputs:
#   The image hash to STDOUT
# Returns:
#   0 if a stored image has this source, 1 otherwise
#######################################
function sourceLookup {
    local hash
    hash="$(sourceHashes "$(sourcesFile)" "$1")"
    [[ -n "$hash" ]] || return 1
    printf '%s\n' "${hash%%$'\n'*}"
}

#######################################
# List an image's entries in a sources or local sources file, oldest
# first.
# Arguments:
#   $1 - The file; may be missing
#   $2 - Image hash
# Outputs:
#   One source or path per line to STDOUT
#######################################
function sourceLinesOf {
    [[ -f "$1" ]] || return 0
    awk -v h="$2" '$1 == h { print substr($0, 42) }' "$1"
}

#######################################
# List the recorded sources of an image, oldest first.
# Arguments:
#   $1 - Image hash
# Outputs:
#   One source per line to STDOUT
#######################################
function sourcesOf {
    sourceLinesOf "$(sourcesFile)" "$1"
}

#######################################
# List the full paths of an image's local sources, oldest first.
# Arguments:
#   $1 - Image hash
# Outputs:
#   One absolute path per line to STDOUT
#######################################
function localSourcesOf {
    sourceLinesOf "$(localSourcesFile)" "$1"
}

#######################################
# Drop an image's lines from a sources or local sources file.
# Arguments:
#   $1 - The file; may be missing
#   $2 - Function that writes it: sourcesWrite or localSourcesWrite
#   $3 - Image hash
# Returns:
#   0 on success, 1 if the file can't be written
#######################################
function sourceLinesRemove {
    local tmp
    grep -q "^$3 " -- "$1" 2> /dev/null || return 0
    tmp="$(silMktemp)" || return 1
    grep -v "^$3 " -- "$1" | "$2" "$tmp"
    placeLibraryFile "$tmp" "$1"
}

#######################################
# Forget every source of an image, and their full paths (REMOVE).
# Arguments:
#   $1 - Image hash
# Returns:
#   0 on success, 1 if either file can't be written
#######################################
function sourcesRemove {
    local rv=0
    sourceLinesRemove "$(sourcesFile)" sourcesWrite "$1" || rv=1
    sourceLinesRemove "$(localSourcesFile)" localSourcesWrite "$1" || rv=1
    return "$rv"
}

#######################################
# Give an image's lines in a sources or local sources file to another image.
# They go before the other's own, as the newest source must stay one of its
# own (REQ-05); one it already has is dropped. With none of its own, they
# stay where they are.
# Arguments:
#   $1 - The file; may be missing
#   $2 - Function that writes it: sourcesWrite or localSourcesWrite
#   $3 - Hash of the image giving them
#   $4 - Hash of the image receiving them
# Returns:
#   0 on success, 1 if the file can't be written
#######################################
function sourceLinesHandOver {
    local tmp
    grep -q "^$3 " -- "$1" 2> /dev/null || return 0
    tmp="$(silMktemp)" || return 1
    awk -v from="$3" -v to="$4" '
        /^#/ { next }
        { n++; line[n] = $0; hash[n] = $1; source[n] = substr($0, 42) }
        $1 == to { own[source[n]] = 1; if (!first) first = n }
        END {
            for (i = 1; i <= n; i++) {
                if (i == first)
                    for (j = 1; j <= n; j++)
                        if (hash[j] == from && !(source[j] in own)) print to " " source[j]
                if (hash[i] != from) print line[i]
                else if (!first) print to " " source[i]
            }
        }' "$1" | "$2" "$tmp"
    placeLibraryFile "$tmp" "$1"
}

#######################################
# Give every source of an image, and their full paths, to another image
# (SOURCESTO).
# Arguments:
#   $1 - Hash of the image giving them
#   $2 - Hash of the image receiving them
# Returns:
#   0 on success, 1 if either file can't be written
#######################################
function sourcesHandOver {
    local rv=0
    sourceLinesHandOver "$(sourcesFile)" sourcesWrite "$1" "$2" || rv=1
    sourceLinesHandOver "$(localSourcesFile)" localSourcesWrite "$1" "$2" || rv=1
    return "$rv"
}

#######################################
# Change image hashes in a sources or local sources file.
# Arguments:
#   $1 - The file; may be missing
#   $2 - Function that writes it: sourcesWrite or localSourcesWrite
#   $3 - File of "<old hash> <new hash>" lines
# Returns:
#   0 on success, 1 if the file can't be written
#######################################
function sourceLinesRehash {
    local tmp
    [[ -s "$3" && -f "$1" ]] || return 0
    tmp="$(silMktemp)" || return 1
    awk 'NR == FNR { map[$1] = $2; next }
         /^#/ { next }
         { h = $1; if (h in map) h = map[h]; print h substr($0, length($1) + 1) }' \
        "$3" "$1" | "$2" "$tmp"
    placeLibraryFile "$tmp" "$1"
}

#######################################
# Change image hashes in the sources and local sources files, keeping
# every source.
# Arguments:
#   $1 - File of "<old hash> <new hash>" lines
# Returns:
#   0 on success, 1 if either file can't be written
#######################################
function sourcesRehash {
    local rv=0
    sourceLinesRehash "$(sourcesFile)" sourcesWrite "$1" || rv=1
    sourceLinesRehash "$(localSourcesFile)" localSourcesWrite "$1" || rv=1
    return "$rv"
}
