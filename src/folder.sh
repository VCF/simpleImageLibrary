## Media folders: loading the files of a folder tree - see REQ-18

srcLib "ingest"
srcLib "report"
srcLib "names"

## What each folder parameter loads: the kinds from folderFileKind it
## takes, and their name in messages
declare -gA _silFolderKinds=(
    [FILEFOLDER]="still moving audio"
    [IMAGEFOLDER]="still"
    [VIDEOFOLDER]="moving"
)
declare -gA _silFolderKindText=(
    [FILEFOLDER]="images, videos or audio"
    [IMAGEFOLDER]="still images"
    [VIDEOFOLDER]="videos or animated images"
)

## Folders SIL keeps in a library, which are never loaded from
declare -ga _silFolderOwn=(images tags web .tmp replacedWithHigherRes)

## SIL format names for the file(1) MIME types of supported images.
## Videos are in _silVideoMime, and audioFormat knows audio
declare -gA _silFolderImageMime=(
    [image/jpeg]=JPEG
    [image/png]=PNG
    [image/gif]=GIF
    [image/webp]=WEBP
    [image/bmp]=BMP
    [image/x-ms-bmp]=BMP
    [image/tiff]=TIFF
    [image/avif]=AVIF
)

## What folderScan found: the files to load, in order, and the kind of
## each (still, moving, audio or unreadable); folders that can't be read;
## libraries skipped; links to folders; and the files ignored, each as
## '<reason><_silSep><path>', and their number by '<reason><_silSep><suffix>'
declare -ga _silFsFiles=() _silFsKinds=() _silFsClosed=() _silFsLibraries=()
declare -ga _silFsLinks=() _silFsPassed=()
declare -gA _silFsIgnored=()

## The files folderScan found, as folderSort divides them for a preview:
## those a manifest can list, those that can't be read, and those whose
## path can't be a manifest line
declare -ga _silFsListed=() _silFsUnreadable=() _silFsUnlisted=()

#######################################
# Resolve a folder given to ALBUMFOLDER or a media folder parameter, and
# check that it can be read. A failure is reported, and logged for a retry.
# Arguments:
#   $1 - The folder, as given
#   $2 - Folder that a relative path is relative to
#   $3 - The lines a retry needs
#   $4 - Name of the variable to receive the path, with no trailing '/'
# Outputs:
#   Any failure to STDERR
# Returns:
#   0 if it can be read, 1 if not (NOFILE or UNREADABLE)
#######################################
function folderResolve {
    local _path="$1" _why="" _tag=UNREADABLE
    # shellcheck disable=SC2088  # Matching a literal, unexpanded '~'
    [[ "$_path" == "~" || "$_path" == "~/"* ]] && _path="$HOME${_path:1}"
    [[ "$_path" == /* ]] || _path="$2/$_path"
    [[ "$_path" == / ]] || _path="${_path%/}"
    if [[ ! -e "$_path" ]]; then
        _tag=NOFILE
        _why="Folder not found"
    elif [[ ! -d "$_path" ]]; then
        _why="Not a folder"
    elif [[ ! -r "$_path" || ! -x "$_path" ]]; then
        _why="Folder can't be read"
    fi
    if [[ -n "$_why" ]]; then
        _silLastHash=""
        reportOutcome "$_tag" "$_why: $_path"
        logRow "$_tag" "" "$1"
        logFailure "$3" "$_tag" "$_why: $_path" "" ""
        return 1
    fi
    printf -v "$4" '%s' "$_path"
}

#######################################
# Test whether a folder is a SIL library, or is (or is inside) one that
# SIL keeps in a library, eg images/. Any other folder in a library, eg
# incoming/, is the user's own.
# Globals:
#   _silFolderOwn
# Arguments:
#   $1 - Folder path
# Outputs:
#   What it is to STDOUT, if so, eg "a SIL library"
# Returns:
#   0 if so, 1 if not
#######################################
function folderIsLibrarys {
    local lib real top
    lib="$(findLibrary "$1")" || return 1
    real="$(realpath -- "$1")"
    if [[ "$real" == "$lib" ]]; then
        echo "a SIL library"
        return 0
    fi
    top="${real#"${lib%/}"/}"
    top="${top%%/*}"
    [[ " ${_silFolderOwn[*]} " == *" $top "* ]] || return 1
    echo "part of the SIL library $lib"
}

#######################################
# The kind of a file, from its MIME type and, where that doesn't settle it,
# its content: a GIF, WebP or AVIF moves if it has several frames, and an
# MP4 or WebM may hold only audio. Damage isn't looked for, as loading the
# file reports it.
# Globals:
#   _silFolderImageMime, _silVideoMime
# Arguments:
#   $1 - File path
#   $2 - Its MIME type, from file(1)
#   $3 - Name of the variable to receive the kind: still, moving, audio,
#        unsupported (a format SIL doesn't take) or other (not media)
#   $4 - A temporary path with no suffix, replaced here by a link to a WebP:
#        ImageMagick would read meaning into some file names
#######################################
function folderFileKind {
    local _format="${_silFolderImageMime[$2]:-}" _file="$1" _kind=other _rc=0 _frames
    case "$2" in
        image/gif | image/webp | image/avif)
            if [[ "$_format" == WEBP ]]; then
                ln -sf -- "$1" "$4" && _file="$4"
            fi
            _frames="$(frameDurations "$_file" "$_format" | wc -l)"
            _kind=still
            (( _frames > 1 )) && _kind=moving
            ;;
        image/*)
            _kind=unsupported
            [[ -n "$_format" ]] && _kind=still
            ;;
        audio/* | video/*)
            ## By way of a link, its MIME type would be the link's
            [[ -L "$_file" ]] && _file="$(realpath -- "$_file")"
            audioFormat "$_file" > /dev/null || _rc=$?
            case "$_rc" in
                0 | 2) _kind=audio ;;
                3) _kind=unsupported ;;
                *)
                    _kind=unsupported
                    [[ -n "${_silVideoMime[$2]:-}" ]] && _kind=moving
                    ;;
            esac
            ;;
    esac
    printf -v "$3" '%s' "$_kind"
}

#######################################
# Find the files a folder parameter loads (REQ-18), in the folder and those
# below it, in path order. Hidden files and folders are passed over. Links
# to folders aren't followed, and SIL libraries aren't entered; both are
# noted. A file or folder that can't be read is listed, as it is a failure
# to report. Needs no library.
# Globals:
#   _silFolderKinds; sets _silFsFiles, _silFsKinds, _silFsClosed,
#   _silFsLibraries, _silFsLinks, _silFsPassed, _silFsIgnored
# Arguments:
#   $1 - Folder path, absolute
#   $2 - The parameter, eg IMAGEFOLDER
# Returns:
#   0 on success, 1 if no temporary file could be made
#######################################
function folderScan {
    local records=() readable=() mimes=() rec path name suffix kind reason link i=0
    _silFsFiles=()
    _silFsKinds=()
    _silFsClosed=()
    _silFsLibraries=()
    _silFsLinks=()
    _silFsPassed=()
    _silFsIgnored=()
    link="$(silMktemp)" || return 1

    ## Each path is marked with what it is: C a closed (unreadable) folder,
    ## S a SIL library, L a link to a folder, F a file, U an unreadable
    ## file or a broken link. The sort is by path, after the mark
    mapfile -d '' -t records < <(find -H "$1" -mindepth 1 \
        \( -name '.*' -prune \) \
        -o \( -type d ! \( -readable -executable \) -printf 'C%p\0' -prune \) \
        -o \( -type d -exec test -d '{}/images' -a -d '{}/tags' ';' -printf 'S%p\0' -prune \) \
        -o \( -type l -xtype d -printf 'L%p\0' \) \
        -o \( -xtype f -readable -printf 'F%p\0' \) \
        -o \( \( -xtype f -o -xtype l \) -printf 'U%p\0' \) \
        2> /dev/null | sort -z -V -k1.2)
    for rec in "${records[@]}"; do
        [[ "$rec" == F* ]] && readable+=("${rec:1}")
    done
    ## One file(1) for many files, as a process each would be slow. It gives
    ## each name, then its type, both ended by a NUL
    if (( ${#readable[@]} )); then
        mapfile -d '' -t mimes < <(printf '%s\0' "${readable[@]}" \
            | xargs -0 file -L -00 -N --mime-type -- 2> /dev/null)
    fi

    for rec in "${records[@]}"; do
        path="${rec:1}"
        case "$rec" in
            C*) _silFsClosed+=("$path"); continue ;;
            S*) _silFsLibraries+=("$path"); continue ;;
            L*) _silFsLinks+=("$path"); continue ;;
            U*) kind=unreadable ;;
            *)
                folderFileKind "$path" "${mimes[i * 2 + 1]:-}" kind "$link"
                i=$(( i + 1 ))
                ;;
        esac
        if [[ "$kind" == unreadable || " ${_silFolderKinds[$2]} " == *" $kind "* ]]; then
            _silFsFiles+=("$path")
            _silFsKinds+=("$kind")
            continue
        fi
        case "$kind" in
            other) reason="not media" ;;
            unsupported) reason="format not supported" ;;
            *) reason="not ${_silFolderKindText[$2]}" ;;
        esac
        _silFsPassed+=("$reason$_silSep$path")
        name="${path##*/}"
        suffix="no suffix"
        [[ "$name" =~ \.([A-Za-z0-9]{1,10})$ ]] && suffix=".${BASH_REMATCH[1],,}"
        reason+="$_silSep$suffix"
        _silFsIgnored[$reason]=$(( ${_silFsIgnored[$reason]:-0} + 1 ))
    done
    rm -f -- "$link"
    return 0
}

#######################################
# Note what folderScan passed over: libraries, links to folders, and files
# of no use to the load, counted by reason and suffix.
# Globals:
#   _silFsLibraries, _silFsLinks, _silFsIgnored
# Outputs:
#   Up to one note for each, to STDERR
#######################################
function folderScanNotes {
    local path key reason was="" text="" total=0
    for path in "${_silFsLibraries[@]}"; do
        msgNote "[i] Skipped, as a SIL library: $path"
    done
    (( ${#_silFsLinks[@]} == 0 )) \
        || msgNote "[i] Links to folders not followed: ${#_silFsLinks[@]}"
    (( ${#_silFsIgnored[@]} )) || return 0
    while IFS= read -r key; do
        reason="${key%%"$_silSep"*}"
        if [[ "$reason" == "$was" ]]; then
            text+=", "
        else
            text+="${was:+; }$reason: "
            was="$reason"
        fi
        text+="${_silFsIgnored[$key]} ${key#*"$_silSep"}"
        total=$(( total + _silFsIgnored[$key] ))
    done < <(printf '%s\n' "${!_silFsIgnored[@]}" | LC_ALL=C sort)
    msgNote "[i] Files ignored: $total ($text)"
}

#######################################
# The NAME line a retry needs before a folder, or a file of one, if a NAME
# is in use for it.
# Globals:
#   _silNameUsed, _silNameUsedSet
# Arguments:
#   $1 - Name of the variable to receive the line, ending in a line break;
#        empty if there is no NAME
#######################################
function folderNameLine {
    printf -v "$1" '%s' ""
    (( ! _silNameUsedSet )) || printf -v "$1" 'NAME=%s\n' "$_silNameUsed"
}

#######################################
# Refuse a media folder (FOLDERFAIL): report why and what to do instead,
# and log it for a retry, with any NAME given for it, set apart with the
# guidance as comments.
# Arguments:
#   $1 - The parameter, eg FILEFOLDER
#   $2 - The folder, as given
#   $3 - Why
#   $4 - Guidance, of one or more lines
# Outputs:
#   The outcome to STDERR
# Returns:
#   1
#######################################
function folderRefuse {
    local detail="$2: $3"$'\n'"$4" nameLine
    folderNameLine nameLine
    _silLastHash=""
    reportOutcome FOLDERFAIL "$detail"
    logRow FOLDERFAIL "" "$2"
    logFailure "$nameLine$1=$2" FOLDERFAIL "$detail" "" 1
    return 1
}

#######################################
# Refuse a media folder if REMOVE or UNTAG is set, so that one line can't
# undo many files.
# Globals:
#   SIL_REMOVE, SIL_UNTAG
# Arguments:
#   $1 - The parameter, eg FILEFOLDER
#   $2 - The folder, as given
# Outputs:
#   Any refusal to STDERR
# Returns:
#   0 if it may be loaded, 1 if refused
#######################################
function folderAllowed {
    local what=UNTAG off="clear it with 'UNTAG='"
    if flagIsSet REMOVE; then
        what=REMOVE
        off="turn it off with 'REMOVE=off'"
    elif [[ -z "${SIL_UNTAG:-}" ]]; then
        return 0
    fi
    folderRefuse "$1" "$2" "$what is set" \
        "$1 only loads files, so that one line can't remove or untag many.
To load it: $off. To remove or untag files, give
their paths or hashes"
}

#######################################
# Test whether a path can be a manifest line, which can't hold a line break,
# nor space at its end.
# Arguments:
#   $1 - Full path
# Returns:
#   0 if it can, 1 if not
#######################################
function folderPathFitsLine {
    [[ "$1" != *$'\n'* && "$1" != *[[:space:]] ]]
}

#######################################
# Log a file or folder below that failed, by its full path, so that a retry
# reads only those, after any NAME in use for it. A path that can't be a
# manifest line is only named in a comment.
# Globals:
#   _silLastOutcome, _silLastDetail, _silLastHash, _silLastHints
# Arguments:
#   $1 - Full path
#   $2 - The parameter to load it with, for a folder (optional)
#######################################
function folderLogFailure {
    local entry
    folderNameLine entry
    entry+="${2:+$2=}$1"
    if ! folderPathFitsLine "$1"; then
        ## With no NAME, which would be taken by the next line
        entry="# Not retried, as a manifest can't hold its path: ${1//$'\n'/ }"
    fi
    logFailure "$entry" "$_silLastOutcome" "$_silLastDetail" "$_silLastHints" ""
}

#######################################
# Warn of tracks just added that will be shared through git (REQ-10), having
# neither a CD mark nor a store's marker, so not listed in images/.gitignore.
# Arguments:
#   $@ - Audio IDs of the tracks added
# Outputs:
#   One warning, with their number, to STDERR
#######################################
function folderWarnShared {
    local id ignored n=0
    (( $# )) || return 0
    ignored="$(audioIgnoreEntries)"
    for id in "$@"; do
        [[ "$ignored" == *"/$id."* ]] || n=$(( n + 1 ))
    done
    (( n )) || return 0
    msgWarn "[!] Audio tracks added that will be shared through git: $n
    They have no mark of a CD or store. For ripped CDs, use ALBUMFOLDER,
    which marks each track and so keeps it out of git"
}

#######################################
# Find what a folder parameter loads, for a load or a preview (REQ-18):
# check the folder given, look through it (folderScan), and note what is
# passed over. A missing folder, a library, or one with nothing to load is
# reported, and logged for a retry.
# Globals:
#   _silFolderKindText; sets those of folderScan
# Arguments:
#   $1 - The parameter: FILEFOLDER, IMAGEFOLDER or VIDEOFOLDER
#   $2 - The folder, as given
#   $3 - Folder that a relative path is relative to
#   $4 - Any NAME line a retry needs first (folderNameLine)
# Outputs:
#   Notes, or the failure, to STDERR
# Returns:
#   0 if there is anything to load, or that can't be read; 1 otherwise
#######################################
function folderFind {
    local param="$1" given="$2" folder what
    folderResolve "$given" "$3" "$4$param=$given" folder || return 1
    folder="$(localSourcePath "$folder")"
    if what="$(folderIsLibrarys "$folder")"; then
        folderRefuse "$param" "$given" "it is $what" \
            "$param loads folders of your own files, not a library's.
To take files from another library: use COPY or MOVE in a manifest"
        return 1
    fi

    msgStatus "  Looking through the folder"
    if ! folderScan "$folder" "$param"; then
        _silLastHash=""
        reportOutcome STOREFAIL "No temp space"
        logRow STOREFAIL "" "$given"
        logFailure "$4$param=$given" STOREFAIL "No temp space" "" ""
        return 1
    fi
    folderScanNotes
    if (( ${#_silFsFiles[@]} + ${#_silFsClosed[@]} == 0 )); then
        folderRefuse "$param" "$given" "nothing to load" \
            "$param loads ${_silFolderKindText[$param]}, and none were found in this
folder or those below it. Hidden files, links to folders and SIL
libraries are skipped"
        return 1
    fi
}

#######################################
# Load the files of a folder and those below it (FILEFOLDER, IMAGEFOLDER,
# VIDEOFOLDER; REQ-18), each as if its path had been given. REMOVE and UNTAG
# refuse the folder, so that one line can't undo many files. A NAME waiting
# is for every file, recorded once at the end (nameHold, namesHeldApply),
# and an empty one leaves new files without an automatic name. In a manifest,
# each file is a row of the load report, and each that failed is written to
# the error log by its own path.
# Globals:
#   SIL_REMOVE, SIL_UNTAG; _silNameNext, _silNameNextSet, _silNameNextFrom
#   (taken); _silNameHolding
# Arguments:
#   $1 - The parameter: FILEFOLDER, IMAGEFOLDER or VIDEOFOLDER
#   $2 - The folder, as given
#   $3 - Folder that a relative path is relative to (default: current
#        folder; a manifest's folder for manifests, REQ-06)
#   $4 - Optional manifest line number, shown as '[7]'
# Outputs:
#   Progress, notes and outcomes to STDERR
# Returns:
#   0 if every file loaded, 1 otherwise
#######################################
function folderLoad {
    local param="$1" given="$2" base="${3:-$PWD}" lineNum="${4:-}"
    local path rv=0 i total name named nameFrom nameLine
    local -a files kinds closed added=()
    msgInfo "${lineNum:+[$lineNum] }$param $given"
    requireImageTools

    ## For this folder only, even if it is refused
    nameTake
    name="$_silNameUsed"
    named="$_silNameUsedSet"
    nameFrom="$_silNameUsedFrom"
    folderNameLine nameLine
    folderAllowed "$param" "$given" || return 1
    folderFind "$param" "$given" "$base" "$nameLine" || return 1
    files=("${_silFsFiles[@]}")
    kinds=("${_silFsKinds[@]}")
    closed=("${_silFsClosed[@]}")
    total="${#files[@]}"

    _silNameHolding="$named"
    for (( i = 0; i < total; i++ )); do
        path="${files[i]}"
        ## Each file takes the NAME as a single file would
        _silNameNext="$name"
        _silNameNextSet="$named"
        _silNameNextFrom="$nameFrom"
        processURI "$path" "" "$lineNum" "$(( i + 1 ))/$total" || rv=1
        logRow "$_silLastOutcome" "$_silLastHash" "${path//$'\n'/ }"
        isSuccessTag "$_silLastOutcome" || folderLogFailure "$path"
        ## Newly stored, even if a tag was then refused (BADTAGFIELD)
        if [[ "${kinds[i]}" == audio && "$_silLastOutcome" != REFETCHED ]] \
            && (( _silAutoNameDue )); then
            added+=("$_silLastHash")
        fi
    done
    namesHeldApply || rv=1
    ## The last file may have dropped it (nameHold)
    _silNameUsedSet="$named"
    for path in "${closed[@]}"; do
        _silLastHash=""
        reportOutcome UNREADABLE "Folder can't be read: $path"
        logRow UNREADABLE "" "${path//$'\n'/ }"
        folderLogFailure "$path" "$param"
        rv=1
    done
    folderWarnShared "${added[@]}"
    return "$rv"
}

#######################################
# Divide the files folderScan found into those a manifest can list, those
# that can't be read, and those whose path can't be a manifest line.
# Globals:
#   _silFsFiles, _silFsKinds; sets _silFsListed, _silFsUnreadable,
#   _silFsUnlisted
#######################################
function folderSort {
    local i path
    _silFsListed=()
    _silFsUnreadable=()
    _silFsUnlisted=()
    for i in "${!_silFsFiles[@]}"; do
        path="${_silFsFiles[i]}"
        if [[ "${_silFsKinds[i]}" == unreadable ]]; then
            _silFsUnreadable+=("$path")
        elif folderPathFitsLine "$path"; then
            _silFsListed+=("$path")
        else
            _silFsUnlisted+=("$path")
        fi
    done
}

#######################################
# Tell the user what a preview found in a folder (folderSort): what can't be
# read or listed, then the number of files and their total file size by kind.
# Globals:
#   _silFsFiles, _silFsKinds, _silFsClosed, _silFsUnreadable, _silFsUnlisted
# Outputs:
#   Warnings and totals to STDERR
# Returns:
#   0, or 1 if a file or folder can't be read, so would fail to load
#######################################
function folderTell {
    local i path kind bytes rv=0
    local -a paths
    local -A kindText=(
        [still]="Still images"
        [moving]="Animations and videos"
        [audio]="Audio"
    )
    for path in "${_silFsClosed[@]}" "${_silFsUnreadable[@]}"; do
        msgWarn "  [!] Can't be read, so would fail to load: $path"
        rv=1
    done
    for path in "${_silFsUnlisted[@]}"; do
        msgWarn "  [!] Would be loaded, but not listed, as a manifest can't hold its path: ${path//$'\n'/ }"
    done
    for kind in still moving audio; do
        paths=()
        for i in "${!_silFsFiles[@]}"; do
            [[ "${_silFsKinds[i]}" != "$kind" ]] || paths+=("${_silFsFiles[i]}")
        done
        (( ${#paths[@]} )) || continue
        bytes="$(printf '%s\0' "${paths[@]}" | xargs -0 stat -L -c %s -- \
            | awk '{ sum += $1 } END { printf "%.0f", sum }')"
        msgInfo "  ${kindText[$kind]}: ${#paths[@]} ($(humanSize "$bytes"))"
    done
    return "$rv"
}

#######################################
# List the files one folder parameter would load (PREVIEW, REQ-18), changing
# nothing. The list can be run as a manifest, so has only what one can load:
# a file that can't be read, or a path that can't be a line, is a warning.
# Globals:
#   _silStatusTty, _silFsListed
# Arguments:
#   $1 - The parameter: FILEFOLDER, IMAGEFOLDER or VIDEOFOLDER
#   $2 - The folder, as given, relative to the current folder
# Outputs:
#   Full paths to STDOUT, one per line in load order; notes, then the number
#   and total file size of each kind, to STDERR
# Returns:
#   0 on success, 1 if the folder, or any file in it, would fail to load as
#   it can't be read, or the folder would be refused
#######################################
function folderPreview {
    msgInfo "PREVIEW $1 $2"
    folderFind "$1" "$2" "$PWD" "" || return 1
    folderSort
    ## The list may share the terminal with the status line
    (( _silStatusTty )) && >&2 printf '\r\033[K'
    (( ! ${#_silFsListed[@]} )) || printf '%s\n' "${_silFsListed[@]}"
    folderTell
}

#######################################
# Carry out a command line with PREVIEW (REQ-18): list what each media folder
# given would load. Anything else to act on halts it before it starts, so
# that a run with PREVIEW never changes a library. Settings are allowed and
# have no effect, so PREVIEW can be added to the command it is a preview of.
# Globals:
#   _silArgs, _silParamType, _silParamScope, SIL_<NAME>; SIL_LIBRARY (unset,
#   as temporary files would otherwise go in it, creating it)
# Outputs:
#   The list to STDOUT; messages to STDERR
# Returns:
#   0 on success, 1 if any folder couldn't be fully listed. Halts (msgError)
#   if given with a URI, a manifest or another action, or with no folder
#######################################
function previewFolders {
    local canon var others="" given=0 rv=0
    for canon in $(printf '%s\n' "${!_silParamType[@]}" | sort); do
        var="SIL_$canon"
        ## Off is as good as not given, eg CHECK=off
        [[ -n "${!var:-}" ]] || continue
        [[ "${_silParamType[$canon]}" == flag && "${!var}" == 0 ]] && continue
        case "$canon" in
            PREVIEW) ;;
            FILEFOLDER | IMAGEFOLDER | VIDEOFOLDER) given=1 ;;
            REMOVE | UNTAG) others+=", $canon" ;;
            *) [[ "${_silParamScope[$canon]:-}" != action ]] || others+=", $canon" ;;
        esac
    done
    (( ${#_silArgs[@]} == 0 )) || others+=", ${_silArgs[0]}"
    if [[ -n "$others" ]]; then
        msgError "[!] PREVIEW can't be used with: ${others#, }
    It lists what FILEFOLDER, IMAGEFOLDER or VIDEOFOLDER would load, and does
    nothing else. Nothing was done"
    elif (( ! given )); then
        msgError "[!] PREVIEW needs a folder to list, eg:
      sil PREVIEW 'FILEFOLDER=~/Pictures'
    It works with FILEFOLDER, IMAGEFOLDER and VIDEOFOLDER"
    fi
    requireImageTools
    unset SIL_LIBRARY
    for canon in FILEFOLDER IMAGEFOLDER VIDEOFOLDER; do
        var="SIL_$canon"
        [[ -z "${!var:-}" ]] || folderPreview "$canon" "${!var}" || rv=1
    done
    if cliHasParam NAME; then
        msgNote "[i] NAME isn't in the list, which has only paths. To use it: load the
    folder itself, without PREVIEW"
    fi
    msgInfo "Preview only: nothing was loaded"
    return "$rv"
}
