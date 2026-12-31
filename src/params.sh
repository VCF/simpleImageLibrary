## Parameter registry and parsing - see docs/parameters.md (UI-03, REQ-02)
##
## Parameters are stored as global variables SIL_<NAME>. Internal state
## uses the _sil prefix so it can never collide with a parameter name.
##
## NOTE: srcLib sources this file from inside a function, so every
## declare here MUST use -g or it will be local to srcLib.

## Canonical parameter names and their type. Types other than 'value'
## are validated and normalized by normalizeParamValue:
##   flag    - 1 or 0
##   size    - bytes, from eg '500kb', '2mb', '1.5m'
##   pixels  - 0 (off), or a whole number of pixels, 16 or more, from eg
##             '1920' or '1920px'
##   percent - integer 0-100, from eg '25' or '25%'
##   number  - positive decimal, eg '2' or '1.5'
##   decibels - decimal, 0 or more, from eg '30', '27.5' or '30dB'
##   level   - HIGH, MEDIUM, LOW or OFF, from eg 'hi', 'm', 'Lo', 'no'
##   metric  - PSNR, FINGERPRINT or CROP: how images are compared (REQ-20)
##   color   - a name from _silAccentNames, or a hex color as '#rrggbb',
##             from eg 'Teal', '#3A7', '3a7bd5'
declare -gA _silParamType=(
    [LIBRARY]=value
    [TAG]=value
    [UNTAG]=value
    [NAME]=value
    [REMOVE]=flag
    [SOURCESTO]=value
    [LINK]=value
    [SEEALSO]=value
    [REMAP]=value
    [TAGRENAME]=value
    [MAXEDGE]=pixels
    [SHRINK]=size
    [SHRINKTRIGGER]=number
    [SHRINKMINSAVE]=percent
    [SHRINKMINQUAL]=percent
    [SHRINKMINPSNR]=decibels
    [MAXVIDEDGE]=pixels
    [SHRINKVID]=level
    [SHRINKVIDPSNR]=decibels
    [FLATTEN]=flag
    [REFETCH]=flag
    [REFETCHPSNR]=decibels
    [KEEPLARGER]=flag
    [CLEANTREE]=flag
    [SHARED]=flag
    [THRESHOLD]=percent
    [DUPEPSNR]=decibels
    [DUPETAG]=value
    [FINDDUPES]=value
    [DUPEBY]=metric
    [CROPSCORE]=percent
    [CHECK]=flag
    [REBUILD]=flag
    [BUILDWEB]=flag
    [GITWEB]=flag
    [WEBACCENT]=color
    [WEBPIXELRATIO]=number
    [TOR]=flag
    [STOPSIL]=flag
    [HEADLESS]=flag
    [COPY]=value
    [MOVE]=value
    [STOPCOPY]=flag
    [STOPMOVE]=flag
    [MAKEGIF]=value
    [GIFFOLDER]=value
    [AUTOTAG]=value
    [AUDIOAUTOTAG]=value
    [IMAGEAUTOTAG]=value
    [AUTOTITLE]=value
    [AUDIOAUTOTITLE]=value
    [IMAGEAUTOTITLE]=value
    [CLEANUNDERSCORE]=flag
    [ALBUMFOLDER]=value
    [ALBUMART]=value
    [FILEFOLDER]=value
    [IMAGEFOLDER]=value
    [VIDEOFOLDER]=value
    [PREVIEW]=flag
)

## Alias -> canonical name
declare -gA _silParamAlias=(
    [TAGS]=TAG
    [UNTAGS]=UNTAG
    [RENAME]=NAME
    [USETOR]=TOR
    [MAPTAG]=REMAP
    [TAGMAP]=REMAP
    [MAP]=REMAP
    [RENAMETAG]=TAGRENAME
    [WEBGIT]=GITWEB
    [SILSTOP]=STOPSIL
    [CP]=COPY
    [SILCOPY]=COPY
    [MV]=MOVE
    [SILMOVE]=MOVE
    [SILMAKEGIF]=MAKEGIF
    [EXPORTGIF]=MAKEGIF
    [GIFEXPORT]=MAKEGIF
    [CDFOLDER]=ALBUMFOLDER
    [COVERART]=ALBUMART
)

## Values applied by resetParams before any source is read
declare -gA _silParamDefault=(
    [MAXEDGE]=0
    [SHRINK]=0
    [SHRINKTRIGGER]=2
    [SHRINKMINSAVE]=25
    [SHRINKMINQUAL]=40
    [SHRINKMINPSNR]=30
    [MAXVIDEDGE]=0
    [SHRINKVID]=OFF
    [SHRINKVIDPSNR]=18
    [REFETCHPSNR]=18
    [FLATTEN]=0
    [REMOVE]=0
    [REFETCH]=0
    [KEEPLARGER]=0
    [CLEANTREE]=0
    [SHARED]=0
    [THRESHOLD]=90
    [DUPEPSNR]=18
    [DUPETAG]="Check - Potential Duplicates"
    [DUPEBY]=PSNR
    [CROPSCORE]=90
    [TOR]=0
    [HEADLESS]=0
    [WEBACCENT]=blue
    [GIFFOLDER]=gifexport
    [CLEANUNDERSCORE]=0
    [AUDIOAUTOTAG]="Audio/@Artist/@Album,Audio/Year/@OriginalYear|@PublishedYear|Unknown Year,Source/@Source"
    [AUDIOAUTOTITLE]="@Title|@BaseName"
)

## Accent colors WEBACCENT knows by name. WebSIL holds a dark and a light
## shade of each, in websil.js
declare -ga _silAccentNames=(blue teal green amber violet rose)

## Parameters that an empty value clears (eg 'TAG='), rather than halting.
## COPY and MOVE are set by their block in a manifest, and cleared where it
## ends, so a retry file (REQ-08) writes the block's line before its hashes.
## 'NAME=' removes the next image's name (REQ-16)
declare -gA _silParamClearable=(
    [TAG]=1
    [UNTAG]=1
    [NAME]=1
    [SOURCESTO]=1
    [COPY]=1
    [MOVE]=1
    [AUTOTAG]=1
    [AUDIOAUTOTAG]=1
    [IMAGEAUTOTAG]=1
    [DUPETAG]=1
    [AUTOTITLE]=1
    [AUDIOAUTOTITLE]=1
    [IMAGEAUTOTITLE]=1
)

## Parameter -> function that checks its value once set, halting if it
## can't be used: setParamToken runs it with the name, value and where it
## was found. Filled in by the libraries that own the checks (fields.sh)
declare -gA _silParamCheck=()

## Parameters that only mean something in a manifest. Ignored with a
## warning on the command line, except COPY and MOVE, which halt, as the
## hashes given with them would otherwise be acted on in the wrong way
declare -gA _silManifestOnly=(
    [STOPSIL]=warn
    [STOPCOPY]=warn
    [STOPMOVE]=warn
    [COPY]=halt
    [MOVE]=halt
)

## Parameters restricted in configuration files. Unlisted parameters
## are library-wide settings, allowed anywhere.
##   image  - applied to individual images; never in a conf file
##   action - a one-time operation; never in a conf file
##   global - allowed in ~/.sil.conf, but not a library's own sil.conf
declare -gA _silParamScope=(
    [TAG]=image
    [UNTAG]=image
    [NAME]=image
    [REMOVE]=image
    [SOURCESTO]=image
    [LINK]=action
    [SEEALSO]=action
    [REMAP]=action
    [TAGRENAME]=action
    [CHECK]=action
    [REBUILD]=action
    [BUILDWEB]=action
    [GITWEB]=action
    [STOPSIL]=action
    [COPY]=image
    [MOVE]=image
    [STOPCOPY]=action
    [STOPMOVE]=action
    [MAKEGIF]=action
    [FINDDUPES]=action
    [ALBUMFOLDER]=action
    [ALBUMART]=action
    [FILEFOLDER]=action
    [IMAGEFOLDER]=action
    [VIDEOFOLDER]=action
    [PREVIEW]=action
    [LIBRARY]=global
    [HEADLESS]=global
)

## Populated by parseCliParams
declare -ga _silCliParams=()
declare -ga _silArgs=()

#######################################
# Remove leading and trailing whitespace.
# Arguments:
#   $1 - Text to trim
# Outputs:
#   Trimmed text to STDOUT (no trailing newline)
#######################################
function trim {
    local s="$1"
    s="${s#"${s%%[![:space:]]*}"}"
    s="${s%"${s##*[![:space:]]}"}"
    printf '%s' "$s"
}

#######################################
# Tidy whitespace in user-given text such as a tag level or a name: each
# whitespace character (tab, newline ...) becomes a space, runs of spaces
# become one, and leading and trailing spaces are removed. Done without a
# subshell, as tagEntry calls it for every folder it looks through.
#   ' Big \t red  thing ' -> 'Big red thing'
# Arguments:
#   $1 - Text to tidy
#   $2 - Name of the variable to receive the result
#######################################
function squeezeSpaces {
    local _s="${1//[[:space:]]/ }"
    while [[ "$_s" == *"  "* ]]; do
        _s="${_s//  / }"
    done
    _s="${_s# }"
    printf -v "$2" '%s' "${_s% }"
}

#######################################
# Remove one pair of matching surrounding quotes (single or double).
# Shells strip quotes on the command line, but conf and manifest files
# are read literally, so TAG='Meme/Politics' needs this.
# Arguments:
#   $1 - Text to unquote
# Outputs:
#   Unquoted text to STDOUT (no trailing newline)
#######################################
function unquote {
    local s="$1"
    if [[ ${#s} -ge 2 && ( "$s" == \'*\' || "$s" == \"*\" ) ]]; then
        s="${s:1:${#s}-2}"
    fi
    printf '%s' "$s"
}

#######################################
# Convert a human file size to bytes. Units are case-insensitive and
# 1024-based; a bare number is kilobytes.
#   500 = 500k = 500kb = 512000, 2mb = 2097152, 1.5m, 10b, 1g
# Arguments:
#   $1 - File size text
# Outputs:
#   Integer byte count to STDOUT
# Returns:
#   0 if parsed, 1 if not a valid file size
#######################################
function parseSize {
    local txt="${1,,}"
    [[ "$txt" =~ ^([0-9]+)(\.([0-9]+))?[[:space:]]*([kmg]?)(b?)$ ]] || return 1
    local whole="${BASH_REMATCH[1]}" frac="${BASH_REMATCH[3]}"
    local unit="${BASH_REMATCH[4]}" bytesOnly="${BASH_REMATCH[5]}"
    local mult=1024
    case "$unit" in
        m) mult=$(( 1024 ** 2 )) ;;
        g) mult=$(( 1024 ** 3 )) ;;
        '') [[ -n "$bytesOnly" ]] && mult=1 ;;
    esac
    local bytes=$(( 10#$whole * mult ))
    [[ -n "$frac" ]] && bytes=$(( bytes + 10#$frac * mult / 10 ** ${#frac} ))
    printf '%s\n' "$bytes"
}

#######################################
# Validate and normalize a parameter value according to its type.
# Arguments:
#   $1 - Type, from _silParamType
#   $2 - Value (already trimmed and unquoted)
# Outputs:
#   Normalized value to STDOUT
# Returns:
#   0 if valid, 1 otherwise
#######################################
function normalizeParamValue {
    local type="$1" value="$2"
    case "$type" in
        size)
            parseSize "$value"
            ;;
        pixels)
            ## At most 7 digits, far beyond any image, so it can't overflow
            [[ "${value,,}" =~ ^([0-9]{1,7})\ ?(px)?$ ]] || return 1
            local pixels=$(( 10#${BASH_REMATCH[1]} ))
            (( pixels == 0 || pixels >= 16 )) || return 1
            printf '%s\n' "$pixels"
            ;;
        percent)
            [[ "$value" =~ ^([0-9]{1,3})%?$ ]] || return 1
            (( 10#${BASH_REMATCH[1]} <= 100 )) || return 1
            printf '%s\n' "$(( 10#${BASH_REMATCH[1]} ))"
            ;;
        number)
            [[ "$value" =~ ^[0-9]*\.?[0-9]+$ && "$value" =~ [1-9] ]] || return 1
            printf '%s\n' "$value"
            ;;
        decibels)
            [[ "${value,,}" =~ ^([0-9]*\.?[0-9]+)\ ?(db)?$ ]] || return 1
            printf '%s\n' "${BASH_REMATCH[1]}"
            ;;
        level)
            case "${value,,}" in
                high|hi|h)          printf 'HIGH\n' ;;
                medium|med|m)       printf 'MEDIUM\n' ;;
                low|lo|l)           printf 'LOW\n' ;;
                off|0|no|false)     printf 'OFF\n' ;;
                *)                  return 1 ;;
            esac
            ;;
        metric)
            [[ "${value^^}" =~ ^(PSNR|FINGERPRINT|CROP)$ ]] || return 1
            printf '%s\n' "${value^^}"
            ;;
        color)
            local hex="${value,,}"
            hex="${hex#\#}"
            if [[ " ${_silAccentNames[*]} " == *" ${value,,} "* ]]; then
                printf '%s\n' "${value,,}"
            elif [[ "$hex" =~ ^[0-9a-f]{6}$ ]]; then
                printf '#%s\n' "$hex"
            elif [[ "$hex" =~ ^([0-9a-f])([0-9a-f])([0-9a-f])$ ]]; then
                printf '#%s\n' "${BASH_REMATCH[1]}${BASH_REMATCH[1]}${BASH_REMATCH[2]}${BASH_REMATCH[2]}${BASH_REMATCH[3]}${BASH_REMATCH[3]}"
            else
                return 1
            fi
            ;;
        *)
            printf '%s\n' "$value"
            ;;
    esac
}

#######################################
# Resolve a parameter name or alias (any case) to its canonical name.
# Globals:
#   _silParamType, _silParamAlias
# Arguments:
#   $1 - Parameter name or alias
# Outputs:
#   Canonical uppercase name to STDOUT
# Returns:
#   0 if recognized, 1 otherwise
#######################################
function paramCanonical {
    local name="${1^^}"
    [[ -n "$name" ]] || return 1
    [[ -n "${_silParamAlias[$name]:-}" ]] && name="${_silParamAlias[$name]}"
    [[ -n "${_silParamType[$name]:-}" ]] || return 1
    printf '%s\n' "$name"
}

#######################################
# Test whether a token is a recognized parameter, either NAME or
# NAME=VALUE.
# Arguments:
#   $1 - Token to test
# Returns:
#   0 if the token is a known parameter, 1 otherwise
#######################################
function isParamToken {
    [[ "$1" =~ ^[[:space:]]*([A-Za-z_][A-Za-z0-9_]*)[[:space:]]*(=|$) ]] \
        || return 1
    paramCanonical "${BASH_REMATCH[1]}" > /dev/null
}

#######################################
# Test whether a token is shaped like NAME=VALUE, regardless of whether
# NAME is recognized. Used to catch misspelled parameters.
# Arguments:
#   $1 - Token to test
# Returns:
#   0 if parameter-shaped, 1 otherwise
#######################################
function looksLikeParam {
    [[ "$1" =~ ^[[:space:]]*[A-Za-z_][A-Za-z0-9_]*[[:space:]]*= ]]
}

#######################################
# Parse a NAME or NAME=VALUE token and set the matching SIL_<NAME>
# variable. Flags become 1, or 0 if given 0/no/false/off (any case).
# Value parameters are trimmed and unquoted. An empty value clears a
# parameter listed in _silParamClearable.
# Globals:
#   _silParamType, _silParamClearable, _silParamCheck; sets SIL_<NAME>
# Arguments:
#   $1 - Token, eg 'tag = Meme' or 'TOR'
#   $2 - Optional source description for messages
# Returns:
#   0 on success, 1 if the parameter is unrecognized.
#   Halts (msgError) if a value is missing or invalid for its type, or
#   refused by its check (_silParamCheck)
#######################################
function setParamToken {
    local token="$1"
    local src="${2:-command line}"
    local name value canon normal
    local hasValue=0

    if [[ "$token" == *=* ]]; then
        name="${token%%=*}"
        value="${token#*=}"
        hasValue=1
    else
        name="$token"
    fi
    name="$(trim "$name")"

    if ! canon="$(paramCanonical "$name")"; then
        msgWarn "[!] Unrecognized parameter '$name' ($src) - ignored"
        return 1
    fi

    value="$(unquote "$(trim "$value")")"
    local type="${_silParamType[$canon]}"
    if [[ "$type" == flag ]]; then
        if (( hasValue )) && [[ "${value,,}" =~ ^(0|no|false|off)$ ]]; then
            value=0
        else
            value=1
        fi
    elif (( hasValue )) && [[ -z "$value" && -n "${_silParamClearable[$canon]:-}" ]]; then
        value=""
    elif (( ! hasValue )) || [[ -z "$value" ]]; then
        msgError "[!] Parameter $canon requires a value, eg: $canon=something
    Found in: $src"
    elif normal="$(normalizeParamValue "$type" "$value")"; then
        value="$normal"
    else
        local -A example=(
            [size]="500kb, 2mb, 1.5m"
            [pixels]="1920 or 1920px: a number of pixels, 16 or more, not a file size; 0 is off"
            [percent]="25 or 25%"
            [number]="2 or 1.5"
            [decibels]="30, 27.5 or 30dB"
            [level]="HIGH, MEDIUM, LOW (or H, M, L) or OFF"
            [metric]="PSNR, FINGERPRINT or CROP"
            [color]="${_silAccentNames[*]}, or a hex color such as #3a7bd5"
        )
        msgError "[!] Invalid ${type/#size/file size} for $canon: '$value'
    Expected eg: ${example[$type]}
    Found in: $src"
    fi

    printf -v "SIL_$canon" '%s' "$value"
    [[ -n "${_silParamCheck[$canon]:-}" ]] && "${_silParamCheck[$canon]}" "$canon" "$value" "$src"
    return 0
}

#######################################
# Test whether a flag parameter is on.
# Arguments:
#   $1 - Parameter name or alias
# Returns:
#   0 if SIL_<NAME> is 1, 1 otherwise
#######################################
function flagIsSet {
    local canon
    canon="$(paramCanonical "$1")" || return 1
    local var="SIL_$canon"
    [[ "${!var:-0}" == 1 ]]
}

#######################################
# Clear all SIL_<NAME> variables, then apply defaults. Prevents values
# leaking in from the calling environment.
# Globals:
#   _silParamType, _silParamDefault; sets/unsets SIL_<NAME>
#######################################
function resetParams {
    local canon
    for canon in "${!_silParamType[@]}"; do
        unset "SIL_$canon"
    done
    for canon in "${!_silParamDefault[@]}"; do
        printf -v "SIL_$canon" '%s' "${_silParamDefault[$canon]}"
    done
}

#######################################
# Split command line arguments into parameter tokens and remaining
# arguments (URIs / manifests). Parameters must precede the first URI.
# Nothing is applied here; see loadParams for precedence handling.
# Globals:
#   Sets _silCliParams, _silArgs
# Arguments:
#   $@ - Command line arguments
# Outputs:
#   A warning to STDERR for STOPSIL and the like, which only apply in
#   manifests (_silManifestOnly)
# Returns:
#   Halts (msgError) on an unrecognized NAME=VALUE token, a parameter
#   following a URI, or COPY or MOVE.
#######################################
function parseCliParams {
    _silCliParams=()
    _silArgs=()
    local arg canon
    for arg in "$@"; do
        if isParamToken "$arg"; then
            if (( ${#_silArgs[@]} )); then
                msgError "[!] Parameter '$arg' follows a URI
    Parameters must come before any URIs or manifests, eg:
      sil TAG=Meme https://example.com/funny.jpg"
            fi
            canon="$(paramCanonical "$(trim "${arg%%=*}")")"
            case "${_silManifestOnly[$canon]:-}" in
                warn)
                    msgWarn "[!] $canon only applies in a manifest - ignored"
                    continue
                    ;;
                halt)
                    msgError "[!] $canon only applies in a manifest
    Put it in a .txt file, followed by the hashes of the images, eg:
      $canon ~/Pictures/sil -> ~/Pictures/other
      0123456789abcdef0123456789abcdef01234567
    then run: sil that-file.txt"
                    ;;
            esac
            _silCliParams+=("$arg")
        elif looksLikeParam "$arg" && [[ ! -e "$arg" ]]; then
            msgError "[!] Unrecognized parameter '${arg%%=*}'
    Run 'sil --help' for recognized parameters.
    If this is a file name, prefix it with ./"
        else
            _silArgs+=("$arg")
        fi
    done
}

#######################################
# Test whether a parameter may be set in a given kind of conf file,
# warning the user if not.
# Globals:
#   _silParamScope, _silManifestBlocked
# Arguments:
#   $1 - Canonical parameter name
#   $2 - Conf kind: 'global' (~/.sil.conf) or 'library' (sil.conf)
#   $3 - Source description for messages
# Returns:
#   0 if allowed, 1 if not (after warning)
#######################################
function paramAllowedInConf {
    local canon="$1" kind="$2" src="$3"
    local why where="on the command line or in a manifest"
    [[ -z "${_silManifestBlocked[$canon]:-}" ]] || where="on the command line"
    case "${_silParamScope[$canon]:-}" in
        image)
            why="it applies to individual images, not a whole library" ;;
        action)
            why="it is a one-time action, not a setting" ;;
        global)
            [[ "$kind" == global ]] && return 0
            why="a library's own sil.conf is only read once the library is known"
            [[ "$canon" == LIBRARY ]] \
                || why="it suits the person running sil, not the library; set it in ~/.sil.conf" ;;
        *)
            return 0 ;;
    esac
    msgWarn "[!] $canon can't be set in a configuration file - ignored
    Reason: $why
    Set it $where instead
    Found in: $src"
    return 1
}

#######################################
# Read parameter settings from a configuration file. Blank lines and
# lines starting with # are skipped; other lines must be parameters
# allowed in that kind of file (see _silParamScope).
# Arguments:
#   $1 - Path to the file
#   $2 - Conf kind: 'global' (~/.sil.conf) or 'library' (default)
# Returns:
#   0 on success (including a missing file), 1 if any line was ignored
#######################################
function parseParamFile {
    local path="$1"
    local kind="${2:-library}"
    local line lineNum=0 rv=0 canon
    [[ -f "$path" ]] || return 0

    while IFS= read -r line || [[ -n "$line" ]]; do
        lineNum=$(( lineNum + 1 ))
        ## Before trim, which starts a process: a sil.conf is mostly comments
        [[ "$line" =~ ^[[:space:]]*(#|$) ]] && continue
        line="$(trim "$line")"
        if isParamToken "$line"; then
            canon="$(paramCanonical "$(trim "${line%%=*}")")"
            if paramAllowedInConf "$canon" "$kind" "$path line $lineNum"; then
                setParamToken "$line" "$path line $lineNum"
            else
                rv=1
            fi
        else
            msgWarn "[!] Not a parameter setting, ignored: '$line'
    Found in: $path line $lineNum"
            rv=1
        fi
    done < "$path"
    return "$rv"
}

#######################################
# Test whether a parameter was given on the command line.
# Globals:
#   _silCliParams
# Arguments:
#   $1 - Parameter name or alias
# Returns:
#   0 if given, 1 otherwise
#######################################
function cliHasParam {
    local want token
    want="$(paramCanonical "$1")" || return 1
    for token in "${_silCliParams[@]}"; do
        [[ "$(paramCanonical "$(trim "${token%%=*}")")" == "$want" ]] && return 0
    done
    return 1
}

#######################################
# Apply command line parameters, which outrank conf files.
# Globals:
#   _silCliParams; sets SIL_<NAME>
#######################################
function applyCliParams {
    local token
    for token in "${_silCliParams[@]}"; do
        setParamToken "$token"
    done
}

#######################################
# First stage of REQ-02 precedence: defaults < ~/.sil.conf < command
# line. The library is not known yet; once it is (resolveLibrary), call
# loadLibraryParams. Manifest parameters are applied during manifest
# parsing.
# Globals:
#   HOME; sets SIL_<NAME>, _silCliParams, _silArgs
# Arguments:
#   $@ - Command line arguments
#######################################
function loadParams {
    resetParams
    parseCliParams "$@"
    ## Problems in conf files are reported as warnings, not fatal
    parseParamFile "$HOME/.sil.conf" global || :
    applyCliParams
    applyFilePrivacy
}

#######################################
# Set the permissions of files and folders SIL creates from here on, from
# SHARED: readable by the owner only (600/700), or by everyone (644/755).
# Temp files made by mktemp ignore this; see placeLibraryFile.
# Globals:
#   SIL_SHARED
#######################################
function applyFilePrivacy {
    if flagIsSet SHARED; then
        umask 022
    else
        umask 077
    fi
}

#######################################
# Second stage of REQ-02 precedence: apply the library's sil.conf, then
# the command line again so it still wins. SIL_LIBRARY keeps the
# absolute path from resolveLibrary, rather than the command line text.
# Globals:
#   SIL_LIBRARY; sets SIL_<NAME>
#######################################
function loadLibraryParams {
    local lib="$SIL_LIBRARY"
    parseParamFile "$lib/sil.conf" library || :
    applyCliParams
    SIL_LIBRARY="$lib"
    applyFilePrivacy
}

## Saved by saveParams: name -> value, or unset marker
declare -gA _silSavedParams=()

#######################################
# Save all current SIL_<NAME> values, eg before a manifest changes them.
# Globals:
#   _silParamType, SIL_<NAME>; sets _silSavedParams, or the given array
# Arguments:
#   $1 - Optional name of an associative array to save into instead of
#        _silSavedParams, so saves can nest (eg COPY within a manifest)
#######################################
function saveParams {
    ## A reference to an associative array, which shellcheck can't see, so
    ## it takes the keys below for arithmetic (SC2004)
    local -n _saveTo="${1:-_silSavedParams}"
    local _canon _var
    _saveTo=()
    for _canon in "${!_silParamType[@]}"; do
        _var="SIL_$_canon"
        if [[ -n "${!_var+x}" ]]; then
            # shellcheck disable=SC2004
            _saveTo[$_canon]="=${!_var}"
        else
            # shellcheck disable=SC2004
            _saveTo[$_canon]="unset"
        fi
    done
}

#######################################
# Restore the SIL_<NAME> values saved by saveParams.
# Globals:
#   _silSavedParams, or the given array; sets SIL_<NAME>
# Arguments:
#   $1 - Optional name of the array given to saveParams
#######################################
function restoreParams {
    local -n _restoreFrom="${1:-_silSavedParams}"
    local _canon _saved
    for _canon in "${!_restoreFrom[@]}"; do
        _saved="${_restoreFrom[$_canon]}"
        if [[ "$_saved" == unset ]]; then
            unset "SIL_$_canon"
        else
            printf -v "SIL_$_canon" '%s' "${_saved#=}"
        fi
    done
    applyFilePrivacy
}

#######################################
# Test whether a manifest line gives a setting an empty value that
# restores it (restoreParam): one that isn't a flag (where 'NAME=' means
# on) or cleared by an empty value (_silParamClearable, eg TAG).
# Globals:
#   _silParamType, _silParamClearable
# Arguments:
#   $1 - Canonical parameter name
#   $2 - The line, eg 'SHRINK='
# Returns:
#   0 if the line restores the setting, 1 otherwise
#######################################
function emptyRestores {
    [[ "$2" == *=* && -z "$(unquote "$(trim "${2#*=}")")" ]] || return 1
    [[ "${_silParamType[$1]}" != flag && -z "${_silParamClearable[$1]:-}" ]]
}

#######################################
# Restore one parameter from values saved by saveParams.
# Globals:
#   Sets SIL_<NAME>
# Arguments:
#   $1 - Canonical parameter name
#   $2 - Name of the array given to saveParams
#######################################
function restoreParam {
    local -n _restoreOne="$2"
    local _saved="${_restoreOne[$1]:-unset}"
    if [[ "$_saved" == unset ]]; then
        unset "SIL_$1"
    else
        printf -v "SIL_$1" '%s' "${_saved#=}"
    fi
}

#######################################
# Reload every parameter for a newly chosen library, in REQ-02 order:
# defaults < ~/.sil.conf < library sil.conf < command line < the given
# tokens (eg those a manifest has set so far).
# Globals:
#   HOME, _silCliParams; sets SIL_<NAME>
# Arguments:
#   $1 - Absolute library path
#   $@ - Further NAME=VALUE tokens to apply last
#######################################
function reloadParamsForLibrary {
    local lib="$1" token
    shift
    resetParams
    parseParamFile "$HOME/.sil.conf" global || :
    applyCliParams
    SIL_LIBRARY="$lib"
    loadLibraryParams
    for token in "$@"; do
        setParamToken "$token"
    done
    SIL_LIBRARY="$lib"
}

#######################################
# Describe a parameter's current value for the user: file sizes also show
# a readable form, eg '204800 (200.0 KB)'.
# Globals:
#   _silParamType, SIL_<NAME>
# Arguments:
#   $1 - Canonical parameter name
# Outputs:
#   The value, or 'unset', to STDOUT (no trailing newline)
#######################################
function paramValueText {
    local canon="$1" var="SIL_$1"
    if [[ -z "${!var+x}" ]]; then
        printf 'unset'
    elif [[ "${_silParamType[$canon]}" == size && "${!var}" != 0 ]]; then
        printf '%s (%s)' "${!var}" "$(humanSize "${!var}")"
    else
        printf '%s' "${!var}"
    fi
}

#######################################
# Report current parameter values to the user (UI-01), aligned on the
# '=' with names right justified. LIBRARY is left out, as it is
# reported separately.
# Globals:
#   _silParamType, SIL_<NAME>
# Outputs:
#   One msgInfo line per set parameter, to STDERR
#######################################
function showParams {
    local canon var width=0
    local -a shown=()
    for canon in $(printf '%s\n' "${!_silParamType[@]}" | sort); do
        var="SIL_$canon"
        [[ "$canon" != LIBRARY && -n "${!var+x}" ]] || continue
        shown+=("$canon")
        (( ${#canon} > width )) && width=${#canon}
    done
    for canon in "${shown[@]}"; do
        msgInfo "$(printf '  %*s = %s' "$width" "$canon" "$(paramValueText "$canon")")"
    done
}
