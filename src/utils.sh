## Utility function library

## Presuming this file is in the same folder as the main script, it
## can be reliably invoke from within the main script with:

# my_dir="$(dirname "$0")"
# source "$my_dir/utils.sh"

## Copyright (C) 2017,2026 Charles A. Tilford
##   Where I have used (or been inspired by) public code it will be noted
##   This file intially cloned from another of my repos:
##     https://github.com/VCF/installers/blob/master/games/launchers/_util_functions.sh

# Using dirname for calling directory: https://stackoverflow.com/a/192305
# Sourcing script with '.' :
#   http://www.unix.com/302168850-post2.html?s=34e24e03a7ea3080fed2982f1a0f038d

## Opt-in coverage, for `make coverage` (test/coverage.sh): with
## _silCoverage naming a file, trace every command this process runs and
## append each file:function:line, once per process, to that file. The
## trace goes to its own descriptor, so output and tests are unchanged. A
## subshell, already tracing, keeps its parent's
if [[ -n "${_silCoverage:-}" && "$-" != *x* ]]; then
    # Unit separators mark the location, as a traced command's text can
    # hold anything and run over several lines
    exec {_silCoverageFd}> >(awk -F'\x1f' \
        '$2 != "" && !seen[$2]++ { print $2; fflush() }' >> "$_silCoverage")
    BASH_XTRACEFD=$_silCoverageFd
    PS4=$'+\x1f${BASH_SOURCE[0]}:${FUNCNAME[0]}:${LINENO}\x1f '
    set -x
fi

function srcLib {
    ## Just a simple function to pull in another bash library
    ## The function will also track if a library was already loaded.
    ## Local, as the library sourced may load others: a global flag name
    ## would then be theirs, and this library never marked as loaded
    local libFile="$1" libPath chkFlag
    if [[ -z "$libFile" ]]; then
        msgError "Function libFile needs to be provided with a filename
The file is expected to be in src, and should not include '.sh'"
    fi
    libPath="$myDir/src/$1.sh"
    if [[ -s "$libPath" ]]; then
        ## There appears to be a bash file here!
        ## Have we loaded it already?
        ##    variable indirection: https://unix.stackexchange.com/a/251896
        chkFlag="sil_loaded_$1"
        if [[ -z "${!chkFlag}" ]]; then
            # shellcheck source=/dev/null
            source "$libPath"
            printf -v "$chkFlag" '%s' "Loaded"
        fi
        # msgDebug "Loaded $libPath"
    else
        msgError "Could not find library to load: $1
  Path: $libPath"
    fi
}

srcLib "colors"

## 1 if STDERR is a terminal, where msgStatus can show transient lines
## and later messages overwrite them; 0 for logs and pipes. Tests may set
## it
declare -g _silStatusTty=0
[[ -t 2 ]] && _silStatusTty=1

## Function msgError calls with its message before halting, if any: a
## manifest uses it to finish its logs
declare -g _silHaltHook=""

function ansiStart {
    ## Starting ANSI codes
    ## $1 - additional codes to add, presumably colors
    echo -e "\033[1;${1}m"
}

function ansiEnd {
    ## Closing ANSI codes - static string
    echo -e "\033[0m"
}

#######################################
# Print a colorized message to STDERR. Base for the msg* functions.
# Arguments:
#   $1 - ANSI color code(s), eg "$FgBlue" or "$BgYellow;$FgRed".
#        Defaults to green
#   $2 - The text to print
# Outputs:
#   Message to STDERR
#######################################
function msg {
    local col="${1:-$FgGreen}"
    ## Overwrite any status line left by msgStatus
    (( _silStatusTty )) && >&2 printf '\r\033[K'
    >&2 echo -e "$(ansiStart "$col")${2}$(ansiEnd)"
}

#######################################
# Show a transient status line describing current activity: the next
# message (or status) overwrites it. Cut to the terminal's width, as a
# wrapped line can't be fully overwritten. Shown only when STDERR is a
# terminal.
# Globals:
#   _silStatusTty
# Arguments:
#   $1 - The text to show
# Outputs:
#   Status line, without a newline, to STDERR
#######################################
function msgStatus {
    (( _silStatusTty )) || return 0
    local size cols=80
    size="$(stty size 0<&2 2> /dev/null)" && cols="${size#* }"
    >&2 printf '\r\033[K%s%s%s' "$(ansiStart "$FgCyan")" \
        "${1:0:cols-1}" "$(ansiEnd)"
}

#######################################
# Informational message for the user (UI-02: blue).
# Arguments:
#   $1 - The text to print
# Outputs:
#   Message to STDERR
#######################################
function msgInfo {
    msg "$FgBlue" "$1"
}

#######################################
# Warning; a problem, but execution continues (UI-02: red).
# Arguments:
#   $1 - The text to print
# Outputs:
#   Message to STDERR
#######################################
function msgWarn {
    msg "$FgRed" "$1"
}

#######################################
# Note; something the user should know, eg an input adjusted or skipped,
# but not a problem (UI-02: magenta). Start the text with '[i]'.
# Arguments:
#   $1 - The text to print
# Outputs:
#   Message to STDERR
#######################################
function msgNote {
    msg "$FgMagenta" "$1"
}

#######################################
# Fatal error; halts execution (UI-02: red on yellow). Runs _silHaltHook
# first, if set.
# Globals:
#   _silHaltHook (cleared)
# Arguments:
#   $1 - The text to print
# Outputs:
#   Message to STDERR
# Returns:
#   Does not return; exits with status 1
#######################################
function msgError {
    msg "$BgYellow;$FgRed" "$1"
    if [[ -n "${_silHaltHook:-}" ]]; then
        local hook="$_silHaltHook"
        _silHaltHook=""
        "$hook" "$1"
    fi
    exit 1
}

#######################################
# Developer debugging message.
# Arguments:
#   $1 - The text to print
# Outputs:
#   Message to STDERR, prefixed with [DEBUG]
#######################################
function msgDebug {
    msg "$BgCyan;$FgMagenta" "[DEBUG] $1"
}

#######################################
# Relative path from one directory to another, eg for symlink targets.
# Purely lexical: neither path needs to exist and symlinks are not
# resolved.
# Arguments:
#   $1 - Directory to start from
#   $2 - Path to reach
# Outputs:
#   Relative path to STDOUT ('.' if they are the same)
#######################################
function relativePath {
    realpath -ms --relative-to="$1" "$2"
}

#######################################
# Halt with install instructions if a command is not available (UI-01).
# Arguments:
#   $1 - Command name
#   $2 - Debian/Ubuntu package that provides it
#   $3 - What SIL needs it for
# Returns:
#   0 if available; otherwise halts (msgError)
#######################################
function requireTool {
    command -v "$1" > /dev/null && return 0
    msgError "[!] Required tool '$1' is not installed
    It is needed to: $3
    Install it with:
      sudo apt install $2"
}

## Perl modules found by requirePerlModule, so each is looked for once
declare -gA _silPerlModules=()

#######################################
# Halt with install instructions if a perl module is not available
# (UI-01). A plain 'perl' command isn't enough: Ubuntu's perl-base gives
# the command without most modules, which come with the 'perl' package.
# Globals:
#   _silPerlModules
# Arguments:
#   $1 - Module name, eg Unicode::Normalize
#   $2 - Debian/Ubuntu package that provides it
#   $3 - What SIL needs it for
# Returns:
#   0 if available; otherwise halts (msgError)
#######################################
function requirePerlModule {
    [[ -n "${_silPerlModules[$1]:-}" ]] && return 0
    if perl -M"$1" -e 1 2> /dev/null; then
        _silPerlModules[$1]=1
        return 0
    fi
    msgError "[!] Required perl module '$1' is not installed
    It is needed to: $3
    Install it with:
      sudo apt install $2"
}

#######################################
# Halt with install instructions if a Python module is not available
# (UI-01), or Python itself isn't. Python is asked as SIL runs its helpers,
# with -I, which leaves out modules from the user's own folders.
# Arguments:
#   $1 - Module name, eg cv2
#   $2 - Debian/Ubuntu package that provides it
#   $3 - What SIL needs it for
# Returns:
#   0 if available; otherwise halts (msgError)
#######################################
function requirePythonModule {
    python3 -I -c "import $1" 2> /dev/null && return 0
    msgError "[!] Required Python module '$1' is not installed
    It is needed to: $3
    Install it with:
      sudo apt install $2"
}

#######################################
# Format a byte count for people, eg 512000 -> '500 KB'.
# Arguments:
#   $1 - Byte count
# Outputs:
#   Formatted size to STDOUT
#######################################
function humanSize {
    awk -v b="$1" 'BEGIN {
        split("B KB MB GB TB", u, " ")
        for (i = 1; b >= 1024 && i < 5; i++) b /= 1024
        printf (i == 1 ? "%d %s\n" : "%.1f %s\n"), b, u[i]
    }'
}

#######################################
# Test whether there is a terminal to ask the user at, whatever STDIN is.
# Returns:
#   0 if there is, 1 otherwise
#######################################
function hasTerminal {
    { : < /dev/tty; } 2> /dev/null
}

#######################################
# Ask the person running SIL to choose one of several options, lettered
# a), b) and so on, waiting for an answer. Asked at the terminal, not on
# STDIN, which may be a manifest being read. Not asked with HEADLESS, as
# if there were no terminal.
# Globals:
#   SIL_HEADLESS
# Arguments:
#   $1 - Name of the variable to receive the index chosen, from 0
#   $2 - The question, shown above the options
#   $@ - The options (at most 26)
# Returns:
#   0 once one is chosen; 1 if there is no terminal to ask at, or
#   HEADLESS is set
#######################################
function askChoice {
    local _var="$1" _question="$2" _letters="abcdefghijklmnopqrstuvwxyz"
    local _answer _i
    shift 2
    [[ "${SIL_HEADLESS:-0}" == 1 ]] && return 1
    hasTerminal || return 1
    while true; do
        printf '%s\n' "$_question" > /dev/tty
        for (( _i = 0; _i < $# && _i < 26; _i++ )); do
            printf '  %s) %s\n' "${_letters:_i:1}" "${@:_i+1:1}" > /dev/tty
        done
        read -r -p "Choice: " _answer < /dev/tty 2> /dev/tty || _answer=""
        _answer="${_answer,,}"
        if [[ "$_answer" =~ ^[a-z]$ ]]; then
            _i="${_letters%%"$_answer"*}"
            _i="${#_i}"
            if (( _i < $# )); then
                printf -v "$_var" '%s' "$_i"
                return 0
            fi
        fi
    done
}

#######################################
# Count things in words, for messages, so that one of them isn't '1 images'.
# Arguments:
#   $1 - How many
#   $2 - What one is called, eg 'image'
#   $3 - What any other number are called (default: $2 and an 's'). Both can
#        hold a verb, eg 'image has' and 'images have'
# Outputs:
#   eg '1 image', '13 images' to STDOUT
#######################################
function countOf {
    if (( $1 == 1 )); then
        printf '%d %s\n' "$1" "$2"
    else
        printf '%d %s\n' "$1" "${3:-$2s}"
    fi
}

#######################################
# How far apart two fingerprints are, in words, for messages.
# Arguments:
#   $1 - Number of bits differing
# Outputs:
#   eg '1 of 256 bits differs', '8 of 256 bits differ' to STDOUT
#######################################
function bitsDiffer {
    printf '%d of 256 bits differ%s\n' "$1" "$( (( $1 != 1 )) || echo s)"
}

#######################################
# The current time in microseconds, as a start mark for elapsedText.
# EPOCHREALTIME's decimal point follows the locale, so either is dropped.
# Outputs:
#   Microseconds since the epoch to STDOUT
#######################################
function clockMark {
    printf '%s\n' "${EPOCHREALTIME/[.,]/}"
}

#######################################
# Time since a clockMark, for people: whole seconds under a minute,
# otherwise minutes to one decimal place, eg '5 seconds', '8.3 minutes'.
# Arguments:
#   $1 - Start mark, from clockMark
#   $2 - Optional end mark (default: now), for tests
# Outputs:
#   Elapsed time to STDOUT
#######################################
function elapsedText {
    local us=$(( ${2:-$(clockMark)} - $1 )) secs tenths
    secs=$(( (us + 500000) / 1000000 ))
    if (( secs < 60 )); then
        countOf "$secs" second
    else
        ## Tenths of a minute, rounded: us / 6,000,000
        tenths=$(( (us + 3000000) / 6000000 ))
        printf '%d.%d minutes\n' $(( tenths / 10 )) $(( tenths % 10 ))
    fi
}

#######################################
# Folder for temporary files: <library>/.tmp once a library is known
# (REQ-04), otherwise the system default. Created if needed.
# Globals:
#   SIL_LIBRARY, TMPDIR
# Outputs:
#   Folder path to STDOUT
# Returns:
#   0 on success, 1 if it can't be created
#######################################
function silTempDir {
    local dir="${TMPDIR:-/tmp}"
    [[ -n "${SIL_LIBRARY:-}" ]] && dir="$SIL_LIBRARY/.tmp"
    mkdir -p -- "$dir" && printf '%s\n' "$dir"
}

#######################################
# Create a temporary file in silTempDir. Callers remove it when done.
# Arguments:
#   $1 - Optional suffix, eg .png
# Outputs:
#   File path to STDOUT
# Returns:
#   0 on success, 1 otherwise
#######################################
function silMktemp {
    local dir
    dir="$(silTempDir)" || return 1
    mktemp --tmpdir="$dir" --suffix="${1:-}" sil.XXXXXX
}

#######################################
# Write a file that is put together from parts, such as a header and sorted
# lines. Each part written by itself would leave the next out of step with the
# file system's blocks, and an NFS client then waits for the server at each
# write: over a second for a 700kb file, against 0.05.
# Arguments:
#   $1 - Path to write to (overwritten)
# Inputs:
#   The whole content, on STDIN
# Returns:
#   0 on success, 1 if the file can't be written
#######################################
function writeWhole {
    dd of="$1" bs=128k iflag=fullblock status=none
}

#######################################
# Add a line to a text file, unless it is already there.
# Arguments:
#   $1 - File path; created if missing
#   $2 - The line
# Returns:
#   0 on success, 1 if the file can't be written
#######################################
function ensureFileLine {
    grep -qxF -- "$2" "$1" 2> /dev/null && return 0
    ## $(...) drops a final newline, so this is only non-empty without one
    if [[ -n "$(tail -c 1 -- "$1" 2> /dev/null)" ]]; then
        printf '\n' >> "$1" || return 1
    fi
    printf '%s\n' "$2" >> "$1"
}

#######################################
# SIL's version, from the VERSION file: its first line is the
# release, set by hand; its second is '$Format:...$', which git archive
# replaces with the archive's commit and date (.gitattributes,
# export-subst). In a git clone the line is left as it is, so the commit
# is read from git, marked 'modified' if tracked files have changed.
#   1.0.0 (06423dc, 2026-12-05)
# Globals:
#   myDir
# Outputs:
#   The version to STDOUT, as above
#######################################
function silVersion {
    local release="unknown" build=""
    if [[ -r "$myDir/VERSION" ]]; then
        { IFS= read -r release; IFS= read -r build; } < "$myDir/VERSION"
    fi
    # shellcheck disable=SC2016  # git archive's placeholder, not a variable
    if [[ "$build" == '$Format:'* || -z "$build" ]]; then
        build=""
        ## Only SIL's own clone, not a repository it happens to sit in
        if [[ "$(git -C "$myDir" rev-parse --show-toplevel 2> /dev/null)" == "$myDir" ]]; then
            build="$(git -C "$myDir" log -1 --format='%h %cs' 2> /dev/null)"
            if [[ -n "$build" ]] && ! git -C "$myDir" diff --quiet HEAD 2> /dev/null; then
                build="$build modified"
            fi
        fi
    fi
    printf '%s%s\n' "$release" "${build:+ (${build// /, })}"
}
