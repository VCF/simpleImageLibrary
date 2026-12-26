## Preview of a manifest: what the rest of it would do, written as a new
## manifest to review, edit and run - see "Preview of a manifest" in REQ-18

srcLib "params"
srcLib "library"
srcLib "report"
srcLib "names"
srcLib "copy"
srcLib "folder"

## The preview being put together, an entry for one or more lines. An entry
## of only _silSep is left out: a NAME moved to the files it is for
declare -ga _silPvOut=()

## The NAME line waiting for its file or folder, and its entry's index in
## _silPvOut; -1 while none waits
declare -g _silPvName="" _silPvNameAt=-1

#######################################
# Write a parameter's current value as a manifest line that reads back the
# same, in quotes if its own quotes or outer spaces would be lost.
# Arguments:
#   $1 - Canonical parameter name
# Outputs:
#   The line to STDOUT
#######################################
function previewSetting {
    local value
    value="$(paramFileValue "$1")"
    value="${value//$'\n'/ }"
    [[ "$(unquote "$(trim "$value")")" == "$value" ]] || value="\"$value\""
    printf '%s=%s\n' "$1" "$value"
}

#######################################
# The settings the rest of a manifest would have had: its library, then
# those given on the command line or in the manifest. Those only from
# configuration files are left out, as they apply again when it is run.
# Globals:
#   _silCliParams, _silParamScope, _silParamClearable, _silManifestBlocked,
#   SIL_<NAME>
# Arguments:
#   $@ - The settings the manifest has made, as NAME=VALUE tokens
# Outputs:
#   Manifest lines to STDOUT, LIBRARY first, then sorted by name
#######################################
function previewSettings {
    local canon token var
    local -A chosen=()
    for token in "${_silCliParams[@]}" "$@"; do
        canon="$(paramCanonical "$(trim "${token%%=*}")")" && chosen[$canon]=1
    done
    [[ -z "${SIL_LIBRARY:-}" ]] || previewSetting LIBRARY
    for canon in $(printf '%s\n' "${!chosen[@]}" | sort); do
        [[ "${_silParamScope[$canon]:-}" == action || "$canon" == LIBRARY || "$canon" == NAME ]] \
            && continue
        var="SIL_$canon"
        if [[ -n "${_silManifestBlocked[$canon]:-}" ]]; then
            printf '# Give this on the command line again, as a manifest can'\''t set it: %s\n' \
                "$(previewSetting "$canon")"
        elif [[ -n "${!var:-}" ]]; then
            previewSetting "$canon"
        elif [[ -n "${_silParamClearable[$canon]:-}" && "${_silParamScope[$canon]:-}" != image ]]; then
            ## Cleared, where a configuration file or default may set it
            printf '%s=\n' "$canon"
        fi
    done
    [[ -z "${SIL_ALBUMART:-}" ]] || previewSetting ALBUMART
}

#######################################
# Add a NAME line to the preview, noting that it waits for a file or
# folder. One that a run would refuse is added, but doesn't wait.
# Globals:
#   Updates _silPvOut, _silPvName, _silPvNameAt
# Arguments:
#   $1 - The line, as written
#   $2 - The name it gives, empty for none
#######################################
function previewNameWaits {
    # shellcheck disable=SC2034  # Only whether it can be cleaned matters
    local clean
    _silPvOut+=("$1")
    _silPvName="$(trim "$1")"
    _silPvNameAt=-1
    cleanName "$2" clean quiet || return 0
    _silPvNameAt=$(( ${#_silPvOut[@]} - 1 ))
}

#######################################
# Add a media folder to the preview, as the files it would load, each after
# any NAME waiting for the folder, then what was found but not loaded, as
# comments by reason. A folder that would be refused, or isn't found, keeps
# its line, after a comment saying why.
# Globals:
#   HOME, SIL_REMOVE, SIL_UNTAG; updates _silPvOut, _silPvNameAt
# Arguments:
#   $1 - The parameter: FILEFOLDER, IMAGEFOLDER or VIDEOFOLDER
#   $2 - The folder, as given
#   $3 - Folder that a relative path is relative to
#   $4 - The manifest's line, trimmed
# Outputs:
#   Notes, warnings and the number of files of each kind to STDERR
# Returns:
#   0 on success, 1 if the folder, or any file in it, would fail to load
#######################################
function previewFolderBlock {
    local param="$1" given="$2" name="" why="" home="" path entry reason was="" rv=0 tilde="~"
    local -a passed=()
    ## Nothing is loaded, so a failure here is neither logged nor counted:
    ## these hide the globals from the functions called
    local _silErrLog="" _silMdLog=""
    local -A _silOutcomes=() _silRunHints=()

    if (( _silPvNameAt >= 0 )); then
        name="$_silPvName"
        _silPvOut[_silPvNameAt]="$_silSep"
        _silPvNameAt=-1
    fi
    if [[ -z "$given" ]]; then
        why="$param needs a folder, so a run would stop here"
        msgWarn "  [!] $why"
    elif ! folderAllowed "$param" "$given" || ! folderFind "$param" "$given" "$3" ""; then
        why="$_silLastOutcome: $_silLastDetail"
    fi
    if [[ -n "$why" ]]; then
        _silPvOut+=("$(logComment "$why")" ${name:+"$name"} "$4")
        return 1
    fi

    folderSort
    folderTell || rv=1
    # shellcheck disable=SC2088  # Matching a literal, unexpanded '~'
    [[ "$given" == "~" || "$given" == "~/"* ]] && home="$(realpath -ms -- "$HOME")/"
    _silPvOut+=("## $4 (files: ${#_silFsListed[@]})")
    for path in "${_silFsListed[@]}"; do
        [[ -n "$home" && "$path" == "$home"* ]] && path="$tilde/${path#"$home"}"
        _silPvOut+=(${name:+"$name"} "$path")
    done

    mapfile -d '' -t passed < <((( ! ${#_silFsPassed[@]} )) \
        || printf '%s\0' "${_silFsPassed[@]}" | LC_ALL=C sort -z -s -t "$_silSep" -k1,1)
    for path in "${_silFsUnreadable[@]}" "${_silFsClosed[@]}"; do
        passed+=("can't be read$_silSep$path")
    done
    for path in "${_silFsUnlisted[@]}"; do
        passed+=("a manifest can't hold the path$_silSep$path")
    done
    for path in "${_silFsLibraries[@]}"; do
        passed+=("a SIL library$_silSep$path")
    done
    for path in "${_silFsLinks[@]}"; do
        passed+=("a link to a folder$_silSep$path")
    done
    for entry in "${passed[@]}"; do
        reason="${entry%%"$_silSep"*}"
        path="${entry#*"$_silSep"}"
        [[ "$reason" == "$was" ]] \
            || _silPvOut+=("" "## Ignored during $param processing ($reason):")
        was="$reason"
        [[ -n "$home" && "$path" == "$home"* ]] && path="$tilde/${path#"$home"}"
        _silPvOut+=("# ${path//$'\n'/ }")
    done
    [[ -z "$was" ]] || _silPvOut+=("")
    return "$rv"
}

#######################################
# Write the preview's header.
# Arguments:
#   $1 - The manifest's file name
# Outputs:
#   Comment lines to STDOUT
#######################################
function previewHeader {
    local file="$1.preview"
    cat << EOF
# Preview of ${1//$'\n'/ }, written by sil on $(date '+%Y-%m-%d %H:%M')
# Nothing here has been carried out. Each media folder is shown as the files
# it would load. To run it, review and edit, then rename to a .txt file in this
# folder and run that:
#   mv -- ${file@Q} review.txt && sil review.txt
#
# A title (NAME, or a line in quotes) above a file already stored under another
# name asks before replacing it, where the folder itself would keep the old
# name. With a HEADLESS line, the old name is kept without asking, and the file
# is listed in the error log.

EOF
}

#######################################
# Put the preview in place, replacing any earlier one only once complete.
# Globals:
#   _silPvOut
# Arguments:
#   $1 - The preview's path
#   $2 - The manifest's file name
# Returns:
#   0 on success, 1 if it can't be written
#######################################
function previewWrite {
    local temp entry
    local -a lines=()
    for entry in "${_silPvOut[@]}"; do
        [[ "$entry" == "$_silSep" ]] || lines+=("$entry")
    done
    ## Beside it, not in the library's .tmp, which may be on another disk
    temp="$(mktemp -- "$1.XXXXXX" 2> /dev/null)" || return 1
    if {
        previewHeader "$2" \
            && { (( ! ${#lines[@]} )) || printf '%s\n' "${lines[@]}"; }
    } 2> /dev/null > "$temp" \
        && chmod "$(printf '%o' $(( 0666 & ~$(umask) )))" -- "$temp" \
        && mv -fT -- "$temp" "$1" 2> /dev/null; then
        return 0
    fi
    rm -f -- "$temp"
    return 1
}

#######################################
# Preview the rest of a manifest (REQ-18), carrying out none of it: write
# <manifest>.preview, holding the settings in effect, then the remaining
# lines as they are, but with each media folder expanded into the files it
# would load. REMOVE and UNTAG are followed, as they refuse a folder.
# Globals:
#   _silManifestBase, _silNameNext, _silNameNextSet, SIL_<NAME>; sets
#   _silLogRest
# Arguments:
#   $1 - Manifest path
#   $2 - The manifest's folder, which relative paths are relative to
#   $3 - Number of the last line read, that of PREVIEW
#   $4 - 1 if the manifest has had a URI, after which LIBRARY is ignored
#   $@ - The settings the manifest has made, as NAME=VALUE tokens
# Inputs:
#   The rest of the manifest on STDIN
# Outputs:
#   The preview file; its path and what it holds to STDERR
# Returns:
#   0 on success, 1 if the preview can't be written, or a folder or file in
#   it would fail to load
#######################################
function manifestPreview {
    local path="$1" given="$1" base="$2" lineNum="$3" seen="$4" from="$3"
    local raw line canon value library="${SIL_LIBRARY:-}" stopped=0 rv=0
    ## Followed through the preview, so kept from the caller's settings
    # shellcheck disable=SC2034  # Read by flagIsSet
    local SIL_REMOVE="${SIL_REMOVE:-0}" SIL_UNTAG="${SIL_UNTAG:-}" SIL_STOPSIL=0
    local -a rest
    shift 4
    mapfile -t rest
    msgInfo "PREVIEW: nothing from here on is carried out (line $from)"
    requireImageTools
    ## Relative paths are from the manifest's real folder
    [[ ! -L "$path" ]] || path="$(realpath -- "$path")"

    mapfile -t _silPvOut < <(previewSettings "$@")
    _silPvNameAt=-1
    (( ! _silNameNextSet )) || previewNameWaits "NAME=$_silNameNext" "$_silNameNext"
    (( ! ${#_silPvOut[@]} )) || _silPvOut+=("")

    for raw in "${rest[@]}"; do
        lineNum=$(( lineNum + 1 ))
        line="$(trim "$raw")"
        if (( stopped )) || [[ -z "$line" || "$line" == \#* ]]; then
            _silPvOut+=("$raw")
            continue
        fi
        ## In the order parseManifest tells lines apart
        if quotedNameLine "$line" value; then
            previewNameWaits "$raw" "$value"
            continue
        fi
        if copyBlockLine "$line" "$base" canon value; then
            _silPvNameAt=-1
            _silPvOut+=("$raw")
            continue
        fi
        if ! isParamToken "$line"; then
            ## A URI takes the NAME; an unrecognized setting is ignored
            if ! looksLikeParam "$line" || [[ -e "$base/$line" ]]; then
                _silPvNameAt=-1
            fi
            _silPvOut+=("$raw")
            continue
        fi

        canon="$(paramCanonical "$(trim "${line%%=*}")")"
        value=""
        [[ "$line" != *=* ]] || value="$(unquote "$(trim "${line#*=}")")"
        case "$canon" in
            PREVIEW)
                continue
                ;;
            FILEFOLDER | IMAGEFOLDER | VIDEOFOLDER)
                msgInfo "[$lineNum] $canon $value"
                previewFolderBlock "$canon" "$value" "$base" "$line" || rv=1
                ## As the folder was, even if none of its files are listed
                [[ -z "$library" ]] || seen=1
                continue
                ;;
            NAME)
                if [[ "$line" == *=* ]]; then
                    previewNameWaits "$raw" "$value"
                    continue
                fi
                ;;
            LIBRARY)
                [[ "$value" == /* || "$value" == "~"* ]] || value="$base/$value"
                value="$(libraryPath "$value")"
                if (( seen )) && [[ "$value" != "$library" ]]; then
                    msgWarn "[!] LIBRARY must come before the first URI - made a comment in the preview
    Found in: $given line $lineNum"
                    _silPvOut+=("# Not used, as LIBRARY must come before the first URI:" "# $line")
                    continue
                fi
                library="$value"
                ;;
            ALBUMFOLDER)
                _silPvNameAt=-1
                ;;
            REMOVE | STOPSIL)
                setParamToken "$line"
                ! flagIsSet STOPSIL || stopped=1
                ;;
            UNTAG)
                SIL_UNTAG="$value"
                ;;
        esac
        _silPvOut+=("$raw")
        ## An empty value goes back to the command line's, which the preview
        ## has as a setting of its own
        if [[ "${_silParamScope[$canon]:-}" != action && "$canon" != LIBRARY \
            && -z "${_silManifestBlocked[$canon]:-}" ]] \
            && emptyRestores "$canon" "$line" && cliHasParam "$canon"; then
            _silPvOut+=("# Restored to its value on the command line:" \
                "$(restoreParam "$canon" _silManifestBase; previewSetting "$canon")")
        fi
    done

    if ! previewWrite "$path.preview" "${path##*/}"; then
        msgWarn "[!] Can't write the preview: $path.preview
    Still, nothing from PREVIEW (line $from) on was carried out"
        _silLogRest="Nothing from \`PREVIEW\` (line $from) on was carried out, and its preview couldn't be written"
        return 1
    fi
    _silLogRest="Nothing from \`PREVIEW\` (line $from) on was carried out. It is in \`${path##*/}.preview\`, to review and run"
    msgInfo "Preview: $path.preview"
    msgNote "[i] Nothing from PREVIEW (line $from) on was carried out. The preview says how to run it"
    return "$rv"
}
