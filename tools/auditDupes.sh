#!/usr/bin/env bash
## List local files and URLs that SIL may have wrongly discarded as duplicates
## of unrelated pictures, before DUPEPSNR confirmed matches (REQ-19). They are
## written as a manifest, which loads them again once reviewed. The library is
## only read, and nothing is fetched.
##
## Usage:
##   tools/auditDupes.sh <library> [manifest]
##
##   library   The SIL library to audit
##   manifest  File to write, ending in .txt (default: auditDupes.txt in the
##             current folder). An existing file is not overwritten

## SIL's folder, as in sil.sh, so that srcLib finds its libraries
myDir="$(dirname "$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")")"

# shellcheck source=src/utils.sh
source "$myDir/src/utils.sh"
srcLib "params"
srcLib "library"
srcLib "index"
srcLib "ingest"
srcLib "folder"

## Folder for temporary files, made by main
auditTemp=""

## Stored images, not audio: hash -> path
declare -A auditImages=()

## Local suspects, by position: the image each was matched to, its PSNR
## against that image, the fingerprint bits differing, and its path
declare -a suspectHash=() suspectPsnr=() suspectBits=() suspectPath=()

## Local files that can't be judged, each as '<why>: <path>'
declare -a unjudged=()

## Images whose URLs are listed, in the order recorded, and hash -> those
## URLs, one per line; the number of images with one URL beside local files
declare -a urlImages=()
declare -A urlsOf=()
declare singleUrls=0

#######################################
# Folder for temporary files, in place of the one in src/utils.sh, which is
# inside the library: an audit must not write there.
# Globals:
#   auditTemp
# Outputs:
#   Folder path to STDOUT
#######################################
function silTempDir {
    printf '%s\n' "$auditTemp"
}

#######################################
# Select the library to audit, and load its settings as SIL would. It isn't
# locked, as that would write to it.
# Globals:
#   Sets SIL_LIBRARY and the other SIL_<NAME>
# Arguments:
#   $1 - Library path
# Returns:
#   0 on success; halts (msgError) if it isn't a library, can't be read, or
#   is in an image layout this SIL can't use
#######################################
function openLibrary {
    local lib problem file
    lib="$(libraryPath "$1")"
    isLibrary "$lib" || msgError "[!] Not a SIL library: $lib"
    [[ -r "$lib/images" && -x "$lib/images" ]] \
        || msgError "[!] Can't read the library's images folder: $lib/images"
    ## With neither, there are no images, and libraryLayout would write a
    ## layout file
    if [[ -f "$(layoutFile "$lib")" \
        || -n "$(find "$lib/images" -mindepth 1 -maxdepth 1 -type d -print -quit)" ]]; then
        problem="$(layoutProblem "$lib")" || msgError "$problem"
    fi
    loadParams
    SIL_LIBRARY="$lib"
    loadLibraryParams
    for file in "$(sourcesFile)" "$(localSourcesFile)"; do
        [[ ! -e "$file" || -r "$file" ]] || msgError "[!] Can't read $file"
    done
}

#######################################
# Find every stored image. Audio is left out, as it is matched by ID.
# Globals:
#   SIL_LIBRARY; sets auditImages
#######################################
function findImages {
    local path name
    while IFS= read -r -d '' path; do
        name="${path##*/}"
        [[ "$name" =~ $_silStoredNameRe ]] || continue
        isAudioFile "$path" || auditImages["${name%%.*}"]="$path"
    done < <(find "$SIL_LIBRARY/images" -mindepth 2 -maxdepth 2 -type f -print0)
}

#######################################
# Compare one local file with each image recording it, and note it as a
# suspect of the closest if it shows the same picture as none of them.
# Globals:
#   SIL_DUPEPSNR, auditImages, auditTemp; adds to suspect* and unjudged
# Arguments:
#   $1 - Path of the file
#   $2 - Hashes of the images, separated by spaces
#######################################
function auditFile {
    local path="$1" copy="$auditTemp/picture" own hash how rc bits
    local best="" bestHash="" failed=0
    if [[ ! -e "$path" ]]; then
        unjudged+=("Gone: $path")
        return
    fi
    ## A copy with a plain name, as SIL makes when loading, since ImageMagick
    ## gives some characters and suffixes in a file name a meaning
    if [[ ! -f "$path" ]] || ! cp -- "$path" "$copy" 2> /dev/null; then
        unjudged+=("Can't be read: $path")
        return
    fi
    own="$(fileHash "$copy")"
    [[ " $2 " != *" $own "* ]] || return
    for hash in $2; do
        rc=0
        comparePicture "$copy" "$hash" DUPEPSNR how || rc=$?
        case "$rc" in
            0) return ;;
            1)
                how="${how#PSNR }"
                how="${how%% *}"
                if [[ -z "$best" ]] \
                    || awk -v a="$how" -v b="$best" 'BEGIN { exit !(a > b) }'; then
                    best="$how"
                    bestHash="$hash"
                fi
                ;;
            *) failed=1 ;;
        esac
    done
    if (( failed )); then
        unjudged+=("Can't be compared: $path")
        return
    fi
    if ! folderPathFitsLine "$path"; then
        unjudged+=("Another picture than ${bestHash:0:12} (PSNR $best dB), but a manifest can't hold a path ending in a space: $path")
        return
    fi
    bits="$(fingerprintDistance "$(imageFingerprint "$copy")" \
        "$(imageFingerprint "${auditImages[$bestHash]}")")" || bits="unknown"
    suspectHash+=("$bestHash")
    suspectPsnr+=("$best")
    suspectBits+=("$bits")
    suspectPath+=("$path")
}

#######################################
# Audit every recorded local path whose image is still stored.
# Globals:
#   auditImages, _silStatusTty; adds to suspect* and unjudged
# Outputs:
#   Progress to STDERR
#######################################
function auditLocalFiles {
    local file line hash path done=0
    local -a paths=()
    local -A hashesOf=()
    file="$(localSourcesFile)"
    [[ -f "$file" ]] || return 0
    while IFS= read -r line || [[ -n "$line" ]]; do
        [[ "$line" =~ ^([0-9a-f]{40})\ (/.*)$ ]] || continue
        hash="${BASH_REMATCH[1]}"
        path="${BASH_REMATCH[2]}"
        [[ -n "${auditImages[$hash]:-}" ]] || continue
        [[ -n "${hashesOf["$path"]:-}" ]] || paths+=("$path")
        hashesOf["$path"]+="$hash "
    done < "$file"
    msgInfo "Comparing ${#paths[@]} local files with the images they were matched to"
    for path in "${paths[@]}"; do
        done=$(( done + 1 ))
        msgStatus "  $done of ${#paths[@]}: ${path##*/}"
        auditFile "$path" "${hashesOf["$path"]}"
    done
}

#######################################
# Find the images with two or more URLs, any of which may have been a wrong
# match. A URL recorded for several images is passed over, as its picture was
# stored apart.
# Globals:
#   auditImages; sets urlImages, urlsOf, singleUrls
#######################################
function auditUrls {
    local file line hash source
    local -a order=()
    local -A ownerOf=() hasFile=()
    file="$(sourcesFile)"
    [[ -f "$file" ]] || return 0
    while IFS= read -r line || [[ -n "$line" ]]; do
        [[ "$line" =~ ^([0-9a-f]{40})\ (.+)$ ]] || continue
        hash="${BASH_REMATCH[1]}"
        source="${BASH_REMATCH[2]}"
        [[ -n "${auditImages[$hash]:-}" ]] || continue
        if [[ "$(uriKind "$source")" != url ]]; then
            hasFile[$hash]=1
        elif [[ -z "${ownerOf["$source"]:-}" ]]; then
            ownerOf["$source"]="$hash"
            order+=("$source")
        elif [[ "${ownerOf["$source"]}" != "$hash" ]]; then
            ownerOf["$source"]=several
        fi
    done < "$file"
    for source in "${order[@]}"; do
        hash="${ownerOf["$source"]}"
        [[ "$hash" != several ]] || continue
        [[ -n "${urlsOf[$hash]:-}" ]] || urlImages+=("$hash")
        urlsOf[$hash]+="$source"$'\n'
    done
    ## Keep only those with two or more
    order=("${urlImages[@]}")
    urlImages=()
    for hash in "${order[@]}"; do
        if [[ "${urlsOf[$hash]}" == *$'\n'?* ]]; then
            urlImages+=("$hash")
        elif [[ -n "${hasFile[$hash]:-}" ]]; then
            singleUrls=$(( singleUrls + 1 ))
        fi
    done
}

#######################################
# Write the comments that start the manifest, and its library.
# Globals:
#   SIL_LIBRARY, SIL_DUPEPSNR, SIL_DUPETAG
# Arguments:
#   $1 - Where the manifest will be, to show how to run it
#   $2 - 1 if DUPEPSNR is off in the library, so must be set
# Outputs:
#   Manifest lines to STDOUT
#######################################
function manifestHeader {
    local tagged=""
    [[ -z "${SIL_DUPETAG:-}" ]] || tagged="
# New images, and the stored images they resemble, may also be tagged for review:
#   $SIL_DUPETAG"
    cat << HEADER
# Files that SIL may have wrongly discarded as duplicates (REQ-19)
# Made by SIL's tools/auditDupes.sh on $(date +%Y-%m-%d). The library was not changed
#
# A file is listed if it doesn't look like the stored image it was taken to be
# a duplicate of. A file edited or replaced since it was loaded is listed too.
# URLs are listed uncompared (see below, if there are any)
#
# To use it:
#   1. Compare each file with the stored image named above it
#   2. Delete, or comment out with '#', the lines you don't want loaded
#   3. Run: sil $(printf '%q' "$(realpath -ms -- "$1")")
# Add TAG lines above the files to tag them$tagged
#
# The stored image keeps the wrong file as a source, and any tags the file gave
# it, as SIL can't tell them from its own. Remove unwanted tags with UNTAG

LIBRARY=$SIL_LIBRARY
HEADER
    if (( $2 )); then
        printf '\n%s\n%s\n' "# DUPEPSNR is off in this library, so the files would be discarded again" \
            "DUPEPSNR=$SIL_DUPEPSNR"
    fi
}

#######################################
# Write the comments naming the stored image a group was matched to.
# Globals:
#   auditImages
# Arguments:
#   $1 - Image hash
# Outputs:
#   Manifest lines to STDOUT
#######################################
function manifestImage {
    local name
    name="$(nameOf "$1")" || name="(no name)"
    printf '\n# Stored image: %s\n#   Name: %s\n#   Path: %s\n' \
        "$1" "$name" "${auditImages[$1]}"
}

#######################################
# Write the local suspects, grouped by stored image: the group holding the
# least alike file first, and the least alike first within each.
# Globals:
#   suspectHash, suspectPsnr, suspectBits, suspectPath
# Outputs:
#   Manifest lines to STDOUT
#######################################
function manifestFiles {
    local i hash last=""
    (( ${#suspectPath[@]} )) || return 0
    printf '\n# --- Local files: %d ---\n' "${#suspectPath[@]}"
    while read -r hash i; do
        [[ "$hash" == "$last" ]] || manifestImage "$hash"
        last="$hash"
        printf '# PSNR %s dB, %s of 256 fingerprint bits differ\n%s\n' \
            "${suspectPsnr[i]}" "${suspectBits[i]}" "${suspectPath[i]}"
    done < <(
        for i in "${!suspectPath[@]}"; do
            printf '%s %s %s\n' "${suspectPsnr[i]}" "${suspectHash[i]}" "$i"
        done | LC_ALL=C sort -k1,1g -k3,3n | awk '
            !($2 in place) { place[$2] = ++groups }
            { print place[$2], NR, $2, $3 }' | sort -k1,1n -k2,2n | cut -d' ' -f3-
    )
}

#######################################
# Write the URLs of images with several, and the settings that load them
# without replacing a stored image by a true copy.
# Globals:
#   urlImages, urlsOf
# Outputs:
#   Manifest lines to STDOUT
#######################################
function manifestUrls {
    local hash
    (( ${#urlImages[@]} )) || return 0
    printf '\n# --- URLs of images with two or more (images: %d) ---\n' "${#urlImages[@]}"
    cat << 'URLS'
# These have not been compared, as the audit fetches nothing. Most are likely
# true copies. With the settings below, each URL is fetched again, and:
#   * Another picture is stored as a new image
#   * A true copy is a DUPE, and discarded again (or UPGRADED, with KEEPLARGER)
#   * One that serves exactly the stored picture is REFETCHED: stored again
#     with the library's current settings, such as SHRINK

REFETCH=1
REFETCHPSNR=99
URLS
    for hash in "${urlImages[@]}"; do
        manifestImage "$hash"
        printf '%s' "${urlsOf[$hash]}"
    done
}

#######################################
# Write what could not be judged, as comments.
# Globals:
#   unjudged, singleUrls
# Outputs:
#   Manifest lines to STDOUT
#######################################
function manifestUnjudged {
    if (( ${#unjudged[@]} )); then
        printf '\n# --- Local files that could not be judged or listed: %d ---\n' "${#unjudged[@]}"
        printf '# %s\n' "${unjudged[@]}"
    fi
    if (( singleUrls )); then
        printf '\n# Not listed: the URLs of images with a single URL beside local files.\n'
        printf '# Number of such images: %d\n' "$singleUrls"
    fi
}

#######################################
# Audit a library, and write the manifest if there is anything to list.
# Globals:
#   Sets auditTemp, SIL_DUPEPSNR
# Arguments:
#   $1 - Library path
#   $2 - Manifest to write (optional)
# Outputs:
#   Progress and a summary to STDERR
# Returns:
#   0 on success, with or without suspects; 1 if the manifest can't be
#   written; halts (msgError) with status 1 if the audit can't be made
#######################################
function main {
    local out="${2:-auditDupes.txt}" psnrOff=0 rv=0
    if [[ "${1:-}" == -h || "${1:-}" == --help ]]; then
        ## The comments that start this file
        awk 'NR > 1 { if (!sub(/^## ?/, "")) exit; print }' "${BASH_SOURCE[0]}"
        return 0
    fi
    if (( $# < 1 || $# > 2 )) || [[ -z "$1" ]]; then
        msgError "[!] Give the library to audit, eg:
      tools/auditDupes.sh ~/Pictures/sil
    For more: tools/auditDupes.sh --help"
    fi
    ## Checked before the comparisons, which can take long
    [[ "${out,,}" == *.txt ]] \
        || msgError "[!] The manifest's name must end in .txt, for sil to run it: $out"
    [[ ! -e "$out" && ! -L "$out" ]] \
        || msgError "[!] Already exists, and won't be overwritten: $out"
    [[ -d "$(dirname -- "$out")" && -w "$(dirname -- "$out")" ]] \
        || msgError "[!] Can't write to the folder of the manifest: $out"
    requireImageTools
    openLibrary "$1"
    ## The manifest has full local paths, so is private even if SHARED
    umask 077
    auditTemp="$(mktemp -d -t sil.auditDupes.XXXXXX)" \
        || msgError "[!] Can't make a folder for temporary files"
    trap 'rm -rf -- "$auditTemp"' EXIT
    ## Ctrl-C ends the audit, not only the tool then running (as in sil.sh)
    trap 'rm -rf -- "$auditTemp"; trap - INT; kill -INT $$' INT

    msgInfo "Library: $SIL_LIBRARY"
    if [[ ! "${SIL_DUPEPSNR:-0}" =~ [1-9] ]]; then
        psnrOff=1
        SIL_DUPEPSNR="${_silParamDefault[DUPEPSNR]}"
        msgNote "[i] DUPEPSNR is off in this library; using the default, $SIL_DUPEPSNR"
    fi
    findImages
    auditLocalFiles
    auditUrls
    msgInfo "Local files that may be false duplicates: ${#suspectPath[@]}
Images with two or more URLs, to check by fetching: ${#urlImages[@]}"
    (( ! ${#unjudged[@]} )) || msgNote "[i] Local files that could not be judged or listed: ${#unjudged[@]}"
    (( ! singleUrls )) || msgNote "[i] Images with a single URL beside local files, not listed: $singleUrls"
    if (( ! ${#suspectPath[@]} && ! ${#urlImages[@]} )); then
        msgInfo "Nothing to list, so no manifest was written"
        return 0
    fi

    namesLoad
    {
        manifestHeader "$out" "$psnrOff"
        manifestFiles
        manifestUrls
        manifestUnjudged
    } > "$auditTemp/manifest" || rv=1
    ## noclobber, in case the file was made during the audit
    if (( rv )) || ! ( set -o noclobber; cat -- "$auditTemp/manifest" > "$out" ) 2> /dev/null; then
        msgWarn "[!] Could not write the manifest: $out"
        return 1
    fi
    msgInfo "Manifest to review, then run with sil: $out"
}

main "$@"
