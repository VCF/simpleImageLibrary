#!/usr/bin/env bash

## This script's real folder, used to source in other code. readlink -f
## resolves symlinks, so sil can be linked into eg ~/bin or ~/.local/bin
myDir="$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")"

## Load in basic functions
# shellcheck source=src/utils.sh
source "$myDir/src/utils.sh"

## Help if there are no arguments, or if asked for anywhere among them. This
## comes first, so that eg 'sil LIBRARY=new --help' doesn't create a library.
## A file really named -h can be given as ./-h
wantHelp=0
(( $# == 0 )) && wantHelp=1
for arg in "$@"; do
    [[ "$arg" == -h || "$arg" == --help ]] && wantHelp=1
done
if (( wantHelp )); then
    srcLib "help"
    showHelp
    exit 0
fi

## Likewise the version, as -v, --version or VERSION in any case. A file
## really named VERSION can be given as ./VERSION
for arg in "$@"; do
    if [[ "$arg" == -v || "$arg" == --version || "${arg^^}" == VERSION ]]; then
        srcLib "help"
        showVersion
        exit 0
    fi
done

## Shown to any other sil refused by this run's lock on a library (REQ-12)
_silCommandLine="sil $*"
_silCommandLine="${_silCommandLine//$'\n'/ }"

srcLib "params"
srcLib "library"
srcLib "manifest"
srcLib "maintain"
srcLib "web"
srcLib "gif"
srcLib "dupes"
srcLib "album"
srcLib "folder"
srcLib "preview"

## As the web page records it, without the folders of local paths (WEB-01)
_silWebCommand="$(webCommandLine "$@")"

## However the run ends, record the names a manifest had given by hash
## (REQ-16), name the files a media folder had loaded (REQ-18), and carry out
## the answers given in a review of name changes (REQ-23), then tell the open
## web page of any library this run changed that its data is out of date
## (BUILDWEB)
trap 'namesBatchApply; namesHeldApply; nameReviewEnd; stampChangedLibraries' EXIT
## Ctrl-C ends the run even if the tool then running handles it itself, which
## bash would otherwise take as a reason to go on
trap 'trap - INT; kill -INT $$' INT

## REQ-02 precedence: defaults < ~/.sil.conf < library sil.conf < command
## line < manifest
loadParams "$@"

## PREVIEW only shows what would be done (REQ-18), so ends here, before any
## library is chosen, created or locked
if flagIsSet PREVIEW; then
    previewCommandLine
    exit
fi

## Whether any media folder was given (REQ-18)
folders="${SIL_FILEFOLDER:-}${SIL_IMAGEFOLDER:-}${SIL_VIDEOFOLDER:-}"

## With no library yet, manifests may name one (REQ-06); anything else
## needs one now
needLibrary=0
if flagIsSet CHECK || flagIsSet REBUILD || flagIsSet BUILDWEB || [[ -n "${SIL_LINK:-}${SIL_SEEALSO:-}${SIL_REMAP:-}${SIL_TAGRENAME:-}${SIL_GITWEB:-}${SIL_MAKEGIF:-}${SIL_FINDDUPES:-}${SIL_ALBUMFOLDER:-}$folders" ]]; then
    needLibrary=1
fi
for arg in "${_silArgs[@]}"; do
    [[ -f "$arg" && "${arg,,}" == *.txt ]] || needLibrary=1
done
## CHECK and REBUILD may use a library in an older image layout (REQ-05)
maintainMode=""
if flagIsSet CHECK || flagIsSet REBUILD; then
    maintainMode="maintain"
fi
if lib="$(chooseLibrary)"; then
    useLibrary "$lib" "$maintainMode"
    loadLibraryParams
    msgInfo "Library: $SIL_LIBRARY"
elif (( needLibrary || ${#_silArgs[@]} == 0 )); then
    noLibraryError
else
    unset SIL_LIBRARY
    msgInfo "Library: to be set by the manifest"
fi
showParams

## One date for the whole run, even past midnight (TAG-02)
_silToday="$(todayDate)"
if (( ${#_silArgs[@]} )) || [[ -n "${SIL_ALBUMFOLDER:-}$folders" ]] && ! flagIsSet REMOVE && [[ -z "${SIL_UNTAG:-}" ]]; then
    msgInfo "New images will be tagged $_silDateTag/${_silToday:0:4}/$_silToday"
fi

## Exit status is 1 if anything failed, for use in scripts
status=0

## Act on any hand edits to the library's remapped tags (REMAP), then
## clean its tag tree if CLEANTREE was just turned on
syncRemaps || status=1
syncCleanTree || status=1

## REQ-09 maintenance actions; rebuild first so a check sees the result
if flagIsSet REBUILD; then
    libraryRebuild || status=1
fi
if flagIsSet CHECK; then
    libraryCheck || status=1
fi
## Nothing else may change a library still in an older image layout, as
## REBUILD reported (or CHECK, run alone)
if [[ -n "$maintainMode" && -n "${SIL_LIBRARY:-}" ]] && ! layoutProblem "$SIL_LIBRARY" > /dev/null; then
    if (( ${#_silArgs[@]} )) || flagIsSet BUILDWEB || [[ -n "${SIL_LINK:-}${SIL_SEEALSO:-}${SIL_REMAP:-}${SIL_TAGRENAME:-}${SIL_GITWEB:-}${SIL_MAKEGIF:-}${SIL_FINDDUPES:-}${SIL_ALBUMFOLDER:-}$folders" ]]; then
        msgWarn "[!] Nothing more was done, as the library's images are still in an older layout"
    fi
    exit 1
fi
## REMAP first, so a LINK given with it follows the new remap; then
## TAGRENAME, so LINK and SEEALSO may use the new name
if [[ -n "${SIL_REMAP:-}" ]]; then
    msgInfo "REMAP $SIL_REMAP"
    remapAdd "$SIL_REMAP" || status=1
fi
if [[ -n "${SIL_TAGRENAME:-}" ]]; then
    msgInfo "TAGRENAME $SIL_TAGRENAME"
    renameTag "$SIL_TAGRENAME" || status=1
fi
if [[ -n "${SIL_LINK:-}" ]]; then
    msgInfo "LINK $SIL_LINK"
    linkTag "$SIL_LINK" || status=1
fi
if [[ -n "${SIL_SEEALSO:-}" ]]; then
    msgInfo "SEEALSO $SIL_SEEALSO"
    seeAlsoTag "$SIL_SEEALSO" || status=1
fi
## REMAP, TAGRENAME and LINK may have merged a parent tag with one below it
if [[ -n "${SIL_REMAP:-}${SIL_TAGRENAME:-}${SIL_LINK:-}" ]]; then
    syncCleanTree || status=1
fi
## Exports read the library after any tag changes above
if [[ -n "${SIL_MAKEGIF:-}" ]]; then
    msgInfo "MAKEGIF $SIL_MAKEGIF"
    makeGif "$SIL_MAKEGIF" || status=1
fi
## Before any URIs, which are checked for duplicates as they load
if [[ -n "${SIL_FINDDUPES:-}" ]]; then
    msgInfo "FINDDUPES $SIL_FINDDUPES"
    findDuplicates "$SIL_FINDDUPES" || status=1
fi
## GITWEB is recorded in the stamp now, and applied to .gitignore by BUILDWEB
if [[ -n "${SIL_GITWEB:-}" ]] && ! flagIsSet BUILDWEB; then
    webStamp || status=1
    webGitNote
fi

## NAME is for one image (REQ-16): the first URI given, not a manifest.
## With no URI, a NAME given with ALBUMFOLDER is for the album, which
## refuses it (AUD-04). Given with media folders, it is for them (REQ-18)
named=0
if cliHasParam NAME; then
    images=0
    for arg in "${_silArgs[@]}"; do
        [[ -f "$arg" && "${arg,,}" == *.txt ]] || images=$(( images + 1 ))
    done
    if [[ -n "$folders" ]]; then
        named=1
        if (( images )) || [[ -n "${SIL_ALBUMFOLDER:-}" ]]; then
            msgWarn "[!] NAME is for the media folder, and not for anything else given with it"
        fi
    elif (( images == 0 )) && [[ -n "${SIL_ALBUMFOLDER:-}" ]]; then
        nameNextSet "$SIL_NAME" "command line" || :
        named=1
    elif (( images == 0 )); then
        msgWarn "[!] NAME ignored: it names one image, and no image was given
    In a manifest, put NAME on the line before the image"
        status=1
        named=1
    elif (( images > 1 )); then
        msgWarn "[!] NAME names one image: only the first of the $images given"
    fi
fi

## ALBUMART is for the ALBUMFOLDER given with it (AUD-04)
if [[ -n "${SIL_ALBUMART:-}" && -z "${SIL_ALBUMFOLDER:-}" ]]; then
    msgWarn "[!] ALBUMART '$SIL_ALBUMART' ignored: it is the cover for an ALBUMFOLDER, and none was given"
    SIL_ALBUMART=""
    status=1
fi

## Command line paths are relative to the current folder (REQ-03). An
## album folder is loaded first (AUD-04), then media folders (REQ-18),
## before any URIs
started="$(clockMark)"
if [[ -n "${SIL_ALBUMFOLDER:-}" ]]; then
    albumLoad "$SIL_ALBUMFOLDER" || status=1
fi
for param in FILEFOLDER IMAGEFOLDER VIDEOFOLDER; do
    value="SIL_$param"
    [[ -n "${!value:-}" ]] || continue
    if cliHasParam NAME; then
        nameNextSet "$SIL_NAME" "command line" || status=1
    fi
    folderLoad "$param" "${!value}" || status=1
    printf -v "$value" '%s' ""
done
if [[ -n "${SIL_ALBUMFOLDER:-}$folders" ]] && (( ${#_silArgs[@]} == 0 )); then
    outcomeSummary "$started"
    nameReviewRun || status=1
    flagIsSet BUILDWEB && { buildWeb || status=1; }
    exit "$status"
fi
SIL_ALBUMFOLDER=""
if (( ${#_silArgs[@]} == 0 )); then
    ## An earlier run may have left some to review
    nameReviewRun || status=1
    if flagIsSet BUILDWEB; then
        buildWeb || status=1
    elif ! flagIsSet REBUILD && ! flagIsSet CHECK && [[ -z "${SIL_LINK:-}${SIL_SEEALSO:-}${SIL_REMAP:-}${SIL_TAGRENAME:-}${SIL_GITWEB:-}${SIL_MAKEGIF:-}${SIL_FINDDUPES:-}" ]]; then
        msgInfo "No images or manifests given, nothing more to do"
    fi
    exit "$status"
fi
for arg in "${_silArgs[@]}"; do
    if [[ -f "$arg" && "${arg,,}" == *.txt ]]; then
        ## REQ-06: manifests are text files with a .txt suffix
        parseManifest "$arg" || status=1
    elif [[ -z "${SIL_LIBRARY:-}" ]]; then
        noLibraryError
    else
        if cliHasParam NAME && (( ! named )); then
            named=1
            nameNextSet "$SIL_NAME" "command line" || status=1
        fi
        processURI "$arg" || status=1
    fi
done
outcomeSummary "$started"
## With everything loaded, and before the page is built, to show the new names
nameReviewRun || status=1
## Last, so the page shows everything this run did. Manifests restore the
## library they started from, so this is the command line's library
if flagIsSet BUILDWEB; then
    buildWeb || status=1
fi
exit "$status"
