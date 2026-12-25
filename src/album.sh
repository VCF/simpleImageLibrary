## Album folders: loading the folder of one ripped CD - see AUD-04

srcLib "ingest"
srcLib "report"

## Set while an album's tracks are loaded, for ingestAudio: 1 while
## loading, the cover to give a track without art ("" for none), and why
## a track's copy couldn't be changed (albumPrepare)
declare -g _silAlbumOn=0 _silAlbumArt="" _silAlbumFail=""

## Files a ripper or player leaves beside the tracks, ignored with a note:
## by suffix, and by whole name (lower case)
declare -ga _silAlbumIgnoreSuffix=(cue log nfo m3u m3u8 pls txt accurip sfv md5 ffp toc url)
declare -ga _silAlbumIgnoreName=(thumbs.db desktop.ini)

## A disc folder's name: CD, Disc or Disk, an optional space, _ or -, then
## its number, in any case (CD1, Disc 2, disk_3, CD 2 - Bonus)
declare -g _silAlbumDiscRe='^(cd|disc|disk)[ _-]?([0-9]+)([^0-9].*)?$'

## What albumScan found in one folder: tracks (paths, in name order),
## images and ignored files (names), subfolders (paths), and tracks in a
## format SIL can't mark (names, with the format)
declare -ga _silAsTracks=() _silAsImages=() _silAsIgnored=() _silAsDirs=() _silAsUnmarkable=()

#######################################
# Find what one folder of an album holds (AUD-04), by content: tracks
# (supported audio, or audio too damaged to read, which then fails as a
# track), still images, and subfolders. Hidden files are skipped
# silently; the ripper's and player's files, and anything else, are
# ignored. WAV and M4A tracks are listed apart: SIL can't mark them.
# Globals:
#   _silAlbumIgnoreSuffix, _silAlbumIgnoreName; sets _silAsTracks,
#   _silAsImages, _silAsIgnored, _silAsDirs, _silAsUnmarkable
# Arguments:
#   $1 - Folder
#######################################
function albumScan {
    local dir="$1" path name lower format rc
    _silAsTracks=()
    _silAsImages=()
    _silAsIgnored=()
    _silAsDirs=()
    _silAsUnmarkable=()
    while IFS= read -r -d '' path; do
        name="${path##*/}"
        [[ "$name" == .* ]] && continue
        if [[ -d "$path" ]]; then
            _silAsDirs+=("$path")
            continue
        fi
        lower="${name,,}"
        if [[ " ${_silAlbumIgnoreName[*]} " == *" $lower "* ]] \
            || [[ "$lower" == *.* && " ${_silAlbumIgnoreSuffix[*]} " == *" ${lower##*.} "* ]]; then
            _silAsIgnored+=("$name")
            continue
        fi
        rc=0
        format="$(audioFormat "$path")" || rc=$?
        if (( rc == 0 )) && [[ "$format" == WAV || "$format" == M4A ]]; then
            _silAsUnmarkable+=("$name ($format)")
        elif (( rc == 0 || rc == 2 )); then
            _silAsTracks+=("$path")
        elif [[ "$(file -b --mime-type -- "$path" 2> /dev/null)" == image/* ]] && ! isAnimated "$path"; then
            _silAsImages+=("$name")
        else
            _silAsIgnored+=("$name")
        fi
    done < <(find "$dir" -mindepth 1 -maxdepth 1 \( -type f -o -type d \) -print0 2> /dev/null \
        | sort -z -V)
    return 0
}

#######################################
# The album's name, for a cover named after it: the first @Album its
# tracks give (TAG-05), read from their tags.
# Arguments:
#   $@ - Track paths
# Outputs:
#   The name to STDOUT; nothing if no track has one
#######################################
function albumName {
    local track name
    for track in "$@"; do
        name="$(audioTags "$track" | awk -F '\t' 'tolower($1) == "album" && $2 != "" { print $2; exit }')"
        if [[ -n "$name" ]]; then
            printf '%s\n' "$name"
            return 0
        fi
    done
    return 0
}

#######################################
# Test whether an image's name is a cover's (AUD-04): front, cover,
# folder, album, AlbumArt* (as Windows Media Player writes) or the album's
# name, in any case, as .jpg, .jpeg or .png.
# Arguments:
#   $1 - File name
#   $2 - The album's name (optional)
# Returns:
#   0 if a cover's name, 1 if not
#######################################
function albumCoverName {
    local name="${1,,}" album="${2,,}" stem
    [[ "$name" == *.jpg || "$name" == *.jpeg || "$name" == *.png ]] || return 1
    stem="${name%.*}"
    case "$stem" in
        front | cover | folder | album | albumart*) return 0 ;;
    esac
    [[ -n "$album" && "$stem" == "$album" ]]
}

#######################################
# Test whether a file is a usable cover by content: a JPEG or PNG that
# ImageMagick can read.
# Arguments:
#   $1 - File path
# Returns:
#   0 if usable, 1 if not
#######################################
function albumCoverUsable {
    case "$(file -b --mime-type -- "$1" 2> /dev/null)" in
        image/jpeg | image/png) ;;
        *) return 1 ;;
    esac
    identify -format '%m' "$(magickInput "$1")[0]" > /dev/null 2>&1
}

#######################################
# A folder of an album's cover, by AUD-04's rule: none if it holds no
# image, its one image if that has a cover's name and is a JPEG or PNG.
# Two images or more, or one with another name, can't be told from scans
# of the back or the disc.
# Arguments:
#   $1 - Folder
#   $2 - The album's name (optional)
#   $3 - Name of the variable to receive the cover's path ("" for none)
#   $4 - Name of the variable to receive, if refused, what was found
#   $@ - From $5: the folder's images (names)
# Returns:
#   0 if usable (a cover or none), 1 if the folder is refused
#######################################
function albumFolderCover {
    local _afcDir="$1" _afcAlbum="$2" _afcVar="$3" _afcWhy="$4" _afcList
    shift 4
    printf -v "$_afcVar" '%s' ""
    (( $# )) || return 0
    if (( $# == 1 )) && albumCoverName "$1" "$_afcAlbum"; then
        if albumCoverUsable "$_afcDir/$1"; then
            printf -v "$_afcVar" '%s' "$_afcDir/$1"
            return 0
        fi
        printf -v "$_afcWhy" '%s' "$1 is not a readable JPEG or PNG"
        return 1
    fi
    _afcList="$(printf '%s, ' "$@")"
    if (( $# == 1 )); then
        printf -v "$_afcWhy" '1 image (%s)' "${_afcList%, }"
    else
        printf -v "$_afcWhy" '%s images (%s)' "$#" "${_afcList%, }"
    fi
    return 1
}

#######################################
# Refuse an album folder (NOTALBUM): report what was found and how to load
# it, and log it for a retry, set apart with the guidance as comments.
# Arguments:
#   $1 - The folder, as given
#   $2 - What was found, eg '3 images (back.jpg, cd.jpg, front.jpg)'
#   $3 - Guidance: the rule, and how to load the folder
#   $4 - The lines a retry needs: any ALBUMART, then ALBUMFOLDER
# Outputs:
#   The outcome to STDERR
# Returns:
#   1
#######################################
function albumRefuse {
    local detail="$1: $2"$'\n'"$3"
    _silLastHash=""
    reportOutcome NOTALBUM "$detail"
    logRow NOTALBUM "" "$1"
    logFailure "$4" NOTALBUM "$detail" "" 1
    return 1
}

#######################################
# The cover to embed in an album's tracks: resized and shrunk by the
# image MAXEDGE and SHRINK rules (REQ-07) if SIL would have kept the shrunk copy, as if it were
# loaded as an image, otherwise the original. A shrunk copy failing its
# PSNR check gives the original, with a warning. Either way it is a
# temporary copy, so tools that can't take every file name are given one
# they can (sil.XXXXXX).
# Arguments:
#   $1 - The cover
#   $2 - Name of the variable to receive the copy's path
# Outputs:
#   Notes and warnings to STDERR
# Returns:
#   0 on success, 1 if no temporary copy could be made
#######################################
function albumCoverCopy {
    local _accCover="$1" _accVar="$2" _accKept _accRc=0 _accCopy
    msgStatus "  Shrinking the cover: ${_accCover##*/}"
    shrinkImage "$_accCover" _accKept || _accRc=$?
    if (( _accRc == 2 )); then
        msgWarn "[!] The shrunk cover failed its check, so the original is used: $_silShrinkFailDetail"
        _accKept="$_accCover"
    elif [[ "$_accKept" != "$_accCover" ]]; then
        msgInfo "  Cover ${_accCover##*/} shrunk${_silShrinkNote:+: $_silShrinkNote}"
        printf -v "$_accVar" '%s' "$_accKept"
        return 0
    fi
    _accCopy="$(silMktemp ".${_accCover##*.}")" || return 1
    cp -- "$_accCover" "$_accCopy" || { rm -f -- "$_accCopy"; return 1; }
    printf -v "$_accVar" '%s' "$_accCopy"
}

#######################################
# Make sure the tools for marking an album's tracks are installed, for
# the formats it holds, before any track is loaded.
# Arguments:
#   $@ - Track paths
# Returns:
#   0 if they are; halts (msgError) with install instructions otherwise
#######################################
function albumRequireTools {
    local track
    for track in "$@"; do
        case "$(audioFormat "$track" 2> /dev/null)" in
            MP3) requireTool mid3v2 python3-mutagen "write cover art and the CD mark into MP3 (ALBUMFOLDER)" ;;
            FLAC) requireTool metaflac flac "write cover art and the CD mark into FLAC (ALBUMFOLDER)" ;;
            OPUS) requireTool opustags opustags "write cover art and the CD mark into Opus (ALBUMFOLDER)" ;;
            OGG) requireTool vorbiscomment vorbis-tools "write cover art and the CD mark into Ogg Vorbis (ALBUMFOLDER)" ;;
        esac
    done
}

#######################################
# Load the folder of one ripped CD (ALBUMFOLDER, AUD-04): its tracks, then
# each disc folder's, as local files, given the folder's cover as art and
# marked as a CD rip (albumPrepare, called by ingestAudio). Anything but a
# CD's folder is refused as a whole before any track is loaded
# (NOTALBUM). ALBUMART names the cover instead, and is cleared here, so it
# applies to this folder only. In a manifest, each track is a row of the
# load report, and the folder is written once to the error log if refused
# or if any track failed, with its ALBUMART, so a retry loads it alike.
# Globals:
#   SIL_ALBUMART (cleared), _silNameNextSet (a NAME waiting refuses the
#   folder, and is dropped); sets _silAlbumOn, _silAlbumArt
# Arguments:
#   $1 - The folder, as given
#   $2 - Folder that a relative path is relative to (default: current
#        folder; a manifest's folder for manifests, REQ-06)
#   $3 - Optional manifest line number, shown as '[7]'
# Outputs:
#   Progress, notes and outcomes to STDERR
# Returns:
#   0 if every track loaded, 1 otherwise
#######################################
function albumLoad {
    local given="$1" base="${2:-$PWD}" lineNum="${3:-}"
    local art="${SIL_ALBUMART:-}" folder entry why album cover track rv=0 n d dir artPath
    local -a tracks=() discs=() ignored=() skipped=() nested=() unmarkable=() covers=() temps=()
    local -a failed=()
    local -A folderCover=() coverCopy=()
    SIL_ALBUMART=""
    entry="ALBUMFOLDER=$given"
    [[ -n "$art" ]] && entry="ALBUMART=$art"$'\n'"$entry"
    msgInfo "${lineNum:+[$lineNum] }ALBUMFOLDER $given"
    requireImageTools

    folder="$given"
    # shellcheck disable=SC2088  # Matching a literal, unexpanded '~'
    [[ "$folder" == "~" || "$folder" == "~/"* ]] && folder="$HOME${folder:1}"
    [[ "$folder" == /* ]] || folder="$base/$folder"
    folder="${folder%/}"
    if [[ ! -e "$folder" ]]; then
        _silLastHash=""
        reportOutcome NOFILE "Folder not found: $folder"
        logRow NOFILE "" "$given"
        logFailure "$entry" NOFILE "Folder not found: $folder" "" ""
        return 1
    fi
    if [[ ! -d "$folder" || ! -r "$folder" || ! -x "$folder" ]]; then
        why="Not a folder"
        [[ -d "$folder" ]] && why="Folder can't be read"
        _silLastHash=""
        reportOutcome UNREADABLE "$why: $folder"
        logRow UNREADABLE "" "$given"
        logFailure "$entry" UNREADABLE "$why: $folder" "" ""
        return 1
    fi

    if (( _silNameNextSet )); then
        _silNameNextSet=0
        albumRefuse "$given" "NAME given ($_silNameNext)" \
            "NAME names one file, and an album has many tracks, so the folder
wasn't loaded.
To load it: remove the NAME; each track is named from its tags
(AUDIOAUTOTITLE)" "$entry"
        return 1
    fi

    msgStatus "  Looking through the folder"
    albumScan "$folder"
    tracks=("${_silAsTracks[@]}")
    ignored=("${_silAsIgnored[@]}")
    unmarkable=("${_silAsUnmarkable[@]}")
    local -A images=()
    images["$folder"]="$(printf '%s\n' "${_silAsImages[@]}")"
    for dir in "${_silAsDirs[@]}"; do
        n="${dir##*/}"
        if [[ "${n,,}" =~ $_silAlbumDiscRe ]]; then
            discs+=("${BASH_REMATCH[2]}"$'\t'"$dir")
        else
            skipped+=("${dir##*/}/")
        fi
    done
    mapfile -t discs < <(printf '%s\n' ${discs[@]+"${discs[@]}"} | sort -t $'\t' -k1,1n -k2,2V | cut -f 2-)
    for dir in "${discs[@]}"; do
        [[ -n "$dir" ]] || continue
        albumScan "$dir"
        tracks+=("${_silAsTracks[@]}")
        for n in "${_silAsIgnored[@]}"; do ignored+=("${dir##*/}/$n"); done
        for n in "${_silAsUnmarkable[@]}"; do unmarkable+=("${dir##*/}/$n"); done
        for d in "${_silAsDirs[@]}"; do nested+=("${dir##*/}/${d##*/}/"); done
        images["$dir"]="$(printf '%s\n' "${_silAsImages[@]}")"
    done
    mapfile -t discs < <(printf '%s\n' ${discs[@]+"${discs[@]}"} | grep -v '^$')

    if (( ${#unmarkable[@]} )); then
        n="$(printf '%s, ' "${unmarkable[@]}")"
        albumRefuse "$given" "tracks SIL can't mark as a CD: ${n%, }" \
            "ALBUMFOLDER marks each track as a CD rip, which keeps it out of git.
WAV can't hold the mark, and SIL can't write it into M4A without losing
the file's iTunes tags, so the folder wasn't loaded: its tracks would be
shared through git.
To load it: convert WAV (and ALAC M4A) tracks to FLAC, which keeps the
audio exactly; or tag M4A tracks MEDIA=CD with a tagger such as Picard,
and load them as ordinary files" "$entry"
        return 1
    fi
    if (( ! ${#tracks[@]} )); then
        albumRefuse "$given" "no audio" \
            "ALBUMFOLDER takes the folder of one ripped CD, holding its tracks, or
disc folders (CD1, Disc 2) that do. This folder holds no audio, so
wasn't loaded" "$entry"
        return 1
    fi

    if [[ -n "$art" ]]; then
        artPath="$art"
        # shellcheck disable=SC2088  # Matching a literal, unexpanded '~'
        [[ "$artPath" == "~" || "$artPath" == "~/"* ]] && artPath="$HOME${artPath:1}"
        [[ "$artPath" == /* ]] || artPath="$folder/$artPath"
        if [[ ! -f "$artPath" ]] || ! albumCoverUsable "$artPath"; then
            why="ALBUMART $art is not a readable JPEG or PNG"
            [[ -e "$artPath" ]] || why="ALBUMART $art not found"
            albumRefuse "$given" "$why" \
                "ALBUMART names the album's cover: a JPEG or PNG, inside the album
folder if a relative path, so the folder wasn't loaded.
To load it: give ALBUMART an image that is there, eg
ALBUMART=Scans/front.jpg, just before ALBUMFOLDER; or leave it out to
use the folder's own cover" "$entry"
            return 1
        fi
        for dir in "$folder" "${discs[@]}"; do
            folderCover["$dir"]="$artPath"
        done
    else
        album="$(albumName "${tracks[@]}")"
        for dir in "$folder" "${discs[@]}"; do
            mapfile -t covers < <(printf '%s' "${images[$dir]}" | grep -v '^$')
            if ! albumFolderCover "$dir" "$album" cover why ${covers[@]+"${covers[@]}"}; then
                [[ "$dir" != "$folder" ]] && why="${dir##*/}/ holds $why"
                albumRefuse "$given" "$why" \
                    "ALBUMFOLDER takes the folder of one ripped CD: its tracks, and no image
or one cover named front, cover, folder, album, AlbumArt* or the
album's name (.jpg or .png). Other images may be scans of the back or
the disc, so the folder wasn't loaded.
To load it: keep only the cover, or name it with ALBUMART=front.jpg
just before ALBUMFOLDER; or load the tracks as ordinary files" "$entry"
                return 1
            fi
            folderCover["$dir"]="$cover"
        done
        ## A disc folder without a cover of its own takes the main folder's
        for dir in "${discs[@]}"; do
            [[ -n "${folderCover[$dir]}" ]] || folderCover["$dir"]="${folderCover[$folder]}"
        done
    fi

    if (( ${#ignored[@]} )); then
        n="$(printf '%s, ' "${ignored[@]}")"
        msgNote "[i] Ignored, as not tracks or a cover: ${n%, }"
    fi
    if (( ${#skipped[@]} )); then
        n="$(printf '%s, ' "${skipped[@]}")"
        msgNote "[i] Ignored, as not disc folders (CD1, Disc 2): ${n%, }"
    fi
    if (( ${#nested[@]} )); then
        n="$(printf '%s, ' "${nested[@]}")"
        msgNote "[i] Ignored, as folders inside disc folders: ${n%, }"
    fi
    albumRequireTools "${tracks[@]}"

    for dir in "$folder" "${discs[@]}"; do
        cover="${folderCover[$dir]}"
        [[ -z "$cover" || -n "${coverCopy[$cover]:-}" ]] && continue
        if albumCoverCopy "$cover" n; then
            coverCopy["$cover"]="$n"
            temps+=("$n")
        else
            msgWarn "[!] Could not copy the cover ${cover##*/}: tracks are loaded without it"
            folderCover["$dir"]=""
        fi
    done
    [[ -n "${folderCover[$folder]}" ]] || (( ${#discs[@]} )) \
        || msgNote "[i] No cover in the folder: tracks are loaded without art, unless they have their own"

    _silAlbumOn=1
    for track in "${tracks[@]}"; do
        dir="${track%/*}"
        cover="${folderCover[$dir]:-}"
        _silAlbumArt="${cover:+${coverCopy[$cover]:-}}"
        if [[ "$dir" != "$folder" && -z "$cover" ]]; then
            msgNote "[i] No cover for ${dir##*/}/: its tracks are loaded without art, unless they have their own"
        fi
        processURI "$track" "" "$lineNum" || rv=1
        logRow "$_silLastOutcome" "$_silLastHash" "$track"
        isSuccessTag "$_silLastOutcome" \
            || failed+=("$_silLastOutcome"$'\t'"$(relativePath "$folder" "$track"): $_silLastOutcome${_silLastDetail:+, ${_silLastDetail%%$'\n'*}}")
    done
    _silAlbumOn=0
    _silAlbumArt=""
    (( ${#temps[@]} )) && rm -f -- "${temps[@]}"

    if (( ${#failed[@]} )); then
        why="$(printf '%s\n' "${failed[@]}" | cut -f 2-)"
        logFailure "$entry" "${failed[0]%%$'\t'*}" \
            "${#failed[@]} of the album's ${#tracks[@]} tracks failed:"$'\n'"$why" "" 1
    fi
    return "$rv"
}

#######################################
# The first media tag of an audio file (TMED in ID3, MEDIA elsewhere).
# Arguments:
#   $1 - Audio file path
# Outputs:
#   Its value to STDOUT; nothing if it has none
#######################################
function audioMedia {
    audioTags "$1" | awk -F '\t' 'tolower($1) == "tmed" || tolower($1) == "media" { print $2; exit }'
}

#######################################
# Test whether an audio file holds cover art: a picture ffprobe reads, as
# MP3, FLAC and M4A hold it as a picture stream, and Ogg as a
# METADATA_BLOCK_PICTURE comment.
# Arguments:
#   $1 - Audio file path
# Returns:
#   0 if it has art, 1 if not
#######################################
function audioHasArt {
    ffprobe -v error -show_entries stream_disposition=attached_pic -of default=nw=1:nk=1 "file:$1" \
        < /dev/null 2> /dev/null | grep -qx 1
}

#######################################
# Write a number as 4 bytes, big-endian, as a FLAC picture block holds it.
# Arguments:
#   $1 - Number
# Outputs:
#   The bytes to STDOUT
#######################################
function bigEndian32 {
    # shellcheck disable=SC2059  # The format is built of octal escapes
    printf "\\$(printf '%03o' $(( $1 >> 24 & 255 )))\\$(printf '%03o' $(( $1 >> 16 & 255 )))\\$(printf '%03o' $(( $1 >> 8 & 255 )))\\$(printf '%03o' $(( $1 & 255 )))"
}

#######################################
# A front cover as a FLAC picture block, as an Ogg Vorbis comment
# (METADATA_BLOCK_PICTURE) holds it in base64: type 3, the MIME type, no
# description, width, height, 24 bits of colour, no palette, the image.
# Arguments:
#   $1 - Image path (JPEG or PNG)
#   $2 - Its MIME type
# Outputs:
#   The block's bytes to STDOUT
#######################################
function pictureBlock {
    local w=0 h=0
    read -r w h < <(identify -format '%w %h\n' "$(magickInput "$1")[0]" 2> /dev/null)
    bigEndian32 3
    bigEndian32 "${#2}"
    printf '%s' "$2"
    bigEndian32 0
    bigEndian32 "${w:-0}"
    bigEndian32 "${h:-0}"
    bigEndian32 24
    bigEndian32 0
    bigEndian32 "$(stat -c %s -- "$1")"
    cat -- "$1"
}

#######################################
# Give an album track's copy its cover and CD mark (AUD-04), before it is
# stored: art only if it has none, and the mark (TMED=CD in ID3, MEDIA=CD
# elsewhere) unless its media tag already starts CD. A media tag saying
# something else is kept, with a warning. Each format is written by a tool
# that keeps every other tag and block: mid3v2 for MP3 (which writes
# ID3v2.4), metaflac for FLAC, vorbiscomment for Ogg Vorbis, opustags for
# Opus. WebM, which can't hold art, and FLAC in Ogg are written by ffmpeg,
# which keeps their tags (checked). The copy must then read back with the
# mark and any art it had or was given, and the same ID (AUD-02).
# Globals:
#   _silAlbumArt; sets _silAlbumFail
# Arguments:
#   $1 - The track's copy, changed in place
#   $2 - Its format, as from audioFormat
#   $3 - Its ID
# Outputs:
#   What was added, notes and warnings to STDERR
# Returns:
#   0 on success, 1 if the copy can't be changed as it must (see
#   _silAlbumFail)
#######################################
function albumPrepare {
    local file="$1" format="$2" id="$3" media hadArt=0 mark=0 art="" mime codec tmp before newId
    local added
    local -a cmd=()
    _silAlbumFail=""
    audioHasArt "$file" && hadArt=1
    media="$(audioMedia "$file")"
    if [[ -z "$media" ]]; then
        mark=1
    elif ! isCdMedia "$media"; then
        msgWarn "  [!] Its media tag says '$media': it won't be filed as a CD or kept out of git"
    fi
    if [[ -n "$_silAlbumArt" ]] && (( ! hadArt )); then
        if [[ "$format" == WEBA ]]; then
            msgNote "  [i] WebM can't hold cover art: stored without it"
        else
            art="$_silAlbumArt"
            mime="$(file -b --mime-type -- "$art")"
        fi
    fi
    (( mark )) || [[ -n "$art" ]] || return 0
    codec="$(ffprobe -v error -select_streams a:0 -show_entries stream=codec_name -of default=nw=1:nk=1 \
        "file:$file" < /dev/null 2> /dev/null)"
    [[ "$format" == OGG && "$codec" == flac ]] && format=OGGFLAC

    msgStatus "  Adding the cover and CD mark"
    case "$format" in
        MP3)
            (( mark )) && cmd+=(--TMED CD)
            ## mid3v2 splits its picture argument at ':', so it is given
            ## the cover's temporary name, from its own folder
            if [[ -n "$art" ]]; then
                cmd+=(-p "${art##*/}::3:$mime")
                (cd "${art%/*}" && mid3v2 "${cmd[@]}" "$file") > /dev/null 2>&1
            else
                mid3v2 "${cmd[@]}" "$file" > /dev/null 2>&1
            fi
            ;;
        FLAC)
            (( mark )) && cmd+=(--set-tag=MEDIA=CD)
            [[ -n "$art" ]] && cmd+=("--import-picture-from=3|$mime|||$art")
            metaflac "${cmd[@]}" "$file" > /dev/null 2>&1
            ;;
        OGG)
            tmp="$(silMktemp)" || return 1
            {
                (( mark )) && printf 'MEDIA=CD\n'
                [[ -n "$art" ]] && printf 'METADATA_BLOCK_PICTURE=%s\n' "$(pictureBlock "$art" "$mime" | base64 -w0)"
            } > "$tmp"
            vorbiscomment -a -R -c "$tmp" "$file" < /dev/null > /dev/null 2>&1
            rm -f -- "$tmp"
            ;;
        OPUS)
            (( mark )) && cmd+=(-a MEDIA=CD)
            [[ -n "$art" ]] && cmd+=(--set-cover "$art")
            opustags -i --raw "${cmd[@]}" "$file" < /dev/null > /dev/null 2>&1
            ;;
        WEBA | OGGFLAC)
            ## Bitexact, as ffmpeg otherwise numbers the stream at random:
            ## the same track must give the same copy (albumCarry)
            if [[ -n "$art" ]]; then
                msgNote "  [i] SIL can't add cover art to FLAC in Ogg: stored without it"
                art=""
            fi
            (( mark )) || return 0
            before="$(audioTags "$file" | grep -v -i -e '^encoder' -e '^duration' | sort)"
            tmp="$(silMktemp)" || return 1
            ffmpeg -v error -nostdin -y -i "file:$file" -map 0:a -c copy -map_metadata 0 \
                -map_metadata:s:a:0 0:s:a:0 -metadata:s:a:0 MEDIA=CD -fflags +bitexact \
                -f "$([[ "$format" == WEBA ]] && echo webm || echo ogg)" "file:$tmp" 2> /dev/null \
                && mv -f -- "$tmp" "$file"
            rm -f -- "$tmp"
            if [[ "$(audioTags "$file" | grep -v -i -e '^encoder' -e '^duration' -e '^media	' | sort)" \
                != "$before" ]]; then
                _silAlbumFail="Adding the CD mark would change its other tags"
                return 1
            fi
            ;;
        *)
            _silAlbumFail="SIL can't write $( (( mark )) && echo "the CD mark" || echo "cover art") into $format"
            return 1
            ;;
    esac

    if (( mark )) && ! isCdMedia "$(audioMedia "$file")"; then
        _silAlbumFail="The CD mark could not be written into its copy"
        return 1
    fi
    if { [[ -n "$art" ]] || (( hadArt )); } && ! audioHasArt "$file"; then
        _silAlbumFail="The cover art could not be written into its copy, or was lost"
        [[ -n "$art" ]] || _silAlbumFail="Adding the CD mark would lose its cover art"
        return 1
    fi
    if ! newId="$(audioId "$file" "${format/OGGFLAC/OGG}")" || [[ "$newId" != "$id" ]]; then
        _silAlbumFail="Adding the cover or CD mark changed its audio ID (${id:0:12} to ${newId:0:12})"
        return 1
    fi
    added=""
    [[ -n "$art" ]] && added="cover art"
    (( mark )) && added="${added:+$added and }the CD mark"
    msgInfo "  Added: $added"
    return 0
}

#######################################
# Give a refetched track the CD mark and art it should be stored with
# (AUD-04), as its original may have neither: the mark, if it has no media
# tag, and the stored track's art, if it has none. So a CD rip stays out of
# git, and an unchanged original gives the stored file again. While an album
# folder is loaded, a stored track without the mark is treated alike, and
# the folder's cover is used if neither file has art. Otherwise does nothing
# for a stored track without the mark, nor ever for one in another
# container, which refetchAudio leaves alone.
# Globals:
#   _silAlbumOn, _silAlbumArt; sets _silAlbumFail
# Arguments:
#   $1 - The fetched copy, changed in place
#   $2 - Its format, as from audioFormat
#   $3 - Its ID, the same as the stored track's
#   $4 - The stored track
# Outputs:
#   What was added, notes and warnings to STDERR
# Returns:
#   0 on success, or with nothing to do; 1 if the mark or art can't be
#   added (see _silAlbumFail). Halts (msgError) if a tool is missing
#######################################
function albumCarry {
    local file="$1" format="$2" id="$3" stored="$4" idx codec art="" marked=0 rv=0
    _silAlbumFail=""
    [[ "${stored##*.}" == "$(formatSuffix "$format")" ]] || return 0
    isCdMedia "$(audioMedia "$stored")" && marked=1
    (( marked || ${_silAlbumOn:-0} )) || return 0
    if ! audioHasArt "$file"; then
        IFS=, read -r idx codec < <(ffprobe -v error \
            -show_entries stream=index,codec_name:stream_disposition=attached_pic -of csv=p=0 \
            "file:$stored" < /dev/null 2> /dev/null | sed -n 's/,1$//p')
        if [[ -n "$idx" ]] && ! audioArtCopy "$stored" "$idx" "$codec" art; then
            _silAlbumFail="The stored track's cover art could not be read"
            return 1
        fi
    fi
    if [[ -n "$art" || -z "$(audioMedia "$file")" ]]; then
        albumRequireTools "$file"
        (( ! marked )) \
            || msgInfo "  Stored as a CD track: the fetched copy is given the same mark and art"
    fi
    ## albumPrepare reads this: the stored track's art comes before the
    ## folder's cover, which is "" outside an album folder
    local _silAlbumArt="${art:-$_silAlbumArt}"
    albumPrepare "$file" "$format" "$id" || rv=1
    if (( ! rv )) && [[ -n "$art" ]] && ! audioHasArt "$file"; then
        _silAlbumFail="The stored track's cover art could not be kept"
        rv=1
    fi
    [[ -z "$art" ]] || rm -f -- "$art"
    return "$rv"
}
