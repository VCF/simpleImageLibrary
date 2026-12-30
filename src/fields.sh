## Extracted tag fields - see TAG-04 and TAG-06 in docs/requirements.md
##
## A '@Field' in a TAG or UNTAG value, an automatic tag (TAG-07) or an
## automatic name (REQ-17) is filled from the file it is applied to: from
## the file's metadata, by the field list (src/tagFields.tsv), or from
## where the file came from (Base Name, Folder Name, Domain Name; TAG-06).
##
## Field keys are field names in lower case without their spaces, as they
## are requested: 'Album Artist' is 'albumartist', requested as
## @AlbumArtist.

srcLib "params"
srcLib "index"
srcLib "names"
srcLib "audio"

## The field list and the ignore list, kept with SIL rather than a library
declare -g _silFieldListFile="$myDir/src/tagFields.tsv"
declare -g _silFieldIgnoreFile="$myDir/src/tagFieldsIgnored.tsv"

## Kinds of file a field can apply to, as written in the lists
declare -ga _silFieldContexts=(Image Video Audio)

## SIL's own fields, read by SIL rather than named in the field list: key
## -> name. Each is for every kind of file (TAG-06's), unless
## _silFieldOwnKind names the one it is for (TAG-05's Source)
declare -gA _silFieldOwn=(
    [basename]="Base Name"
    [foldername]="Folder Name"
    [domainname]="Domain Name"
    [source]="Source"
)
declare -gA _silFieldOwnKind=([source]=Audio)

## Other names a field can be requested by: key as requested -> field key.
## They aren't listed in guidance, and placeholders use the field's name
declare -gA _silFieldAlias=([dirname]=foldername)

## Fields whose value is read from the metadata by a function of their own
## (TAG-05): key -> 'function|what it reads', the second for the note when
## a value can't be read. The function takes the value and the name of the
## variable to receive the result, and fails when it can't read one
declare -gA _silFieldReader=(
    [track]="audioTrack|a number"
    [disc]="audioNumber|a number"
    [publishedyear]="audioYear|a year"
    [originalyear]="audioYear|a year"
)

## Loaded by fieldsLoad: key -> name as SIL spells it; key -> kinds it
## applies to, as ' Image Audio '; 'Kind|key' -> its source names, comma
## separated, in order of preference; 'Kind|source' (lower case) -> key;
## 'Kind|name' (lower case) -> 1 for each ignored name, and 'Kind' -> the
## ignored prefixes, lower case, one per line
declare -gA _silFieldName=() _silFieldKind=() _silFieldSources=()
declare -gA _silFieldSourceKey=() _silFieldIgnored=() _silFieldIgnoredPrefix=()
declare -g _silFieldsLoaded=0

## The file fields are being read from (fieldsFor): its hash, its source
## (as recorded, or as given in this load), its kind, and its metadata:
## name (lower case) -> value, and the names as the file spells them; and
## for audio, the source its markers name (TAG-05's Source, audioSourceBetter)
declare -g _silFieldHash="" _silFieldSrc="" _silFieldFileKind="" _silFieldStore=""
declare -gA _silFieldMeta=()
declare -ga _silFieldMetaNames=()

## Notes already given for the file fields are read from (fieldNote), so a
## field used in several tags and a name is noted once
declare -gA _silFieldNoted=()

## The source given in this load, for TAG-06 (set by ingestURI): a URL, or
## a local file's absolute path (localSourcePath). Empty for a hash or a
## copy, whose most recent recorded source is used instead
declare -g _silFieldSource=""

## Set by fieldFillText when it refuses: why, and for an unrecognized
## field the name as typed (for fieldGuidance). _silFieldTemplate is the
## text with its literal parts cleaned and its fields as written, and
## _silFieldSkipped the first field that doesn't apply to this kind of file
declare -g _silFieldFault="" _silFieldUnknown="" _silFieldTemplate="" _silFieldSkipped=""

## Refused field tags for the URI being processed (BADTAGFIELD), with
## guidance; set by expandFieldTags, cleared by processURI
declare -g _silTagFieldFault=""

## Automatic tag and name values already checked (paramCheckAuto), so a
## setting read again (eg the command line, after a library's sil.conf)
## is warned about once
declare -gA _silAutoChecked=()

#######################################
# Read the field list and the ignore list (TAG-04), once.
# Globals:
#   _silFieldListFile, _silFieldIgnoreFile, _silFieldOwn; sets the
#   _silField* tables and _silFieldsLoaded
#######################################
function fieldsLoad {
    (( _silFieldsLoaded )) && return 0
    local LC_ALL=C.UTF-8
    local line ctx field sources key src kind
    local -a kinds srcs
    _silFieldsLoaded=1
    for key in "${!_silFieldOwn[@]}"; do
        _silFieldName[$key]="${_silFieldOwn[$key]}"
        _silFieldKind[$key]=" ${_silFieldOwnKind[$key]:-${_silFieldContexts[*]}} "
    done
    while IFS=$'\t' read -r ctx field sources || [[ -n "$ctx" ]]; do
        [[ -z "$ctx" || "$ctx" == \#* ]] && continue
        key="${field// /}"
        key="${key,,}"
        _silFieldName[$key]="$field"
        IFS=',' read -r -a kinds <<< "$ctx"
        IFS=',' read -r -a srcs <<< "$sources"
        for kind in "${kinds[@]}"; do
            kind="$(trim "$kind")"
            _silFieldKind[$key]="${_silFieldKind[$key]:- }$kind "
            _silFieldSources[$kind|$key]="$sources"
            for src in "${srcs[@]}"; do
                src="$(trim "$src")"
                _silFieldSourceKey[$kind|${src,,}]="$key"
            done
        done
    done < "$_silFieldListFile"
    while IFS=$'\t' read -r ctx sources || [[ -n "$ctx" ]]; do
        [[ -z "$ctx" || "$ctx" == \#* ]] && continue
        IFS=',' read -r -a kinds <<< "$ctx"
        IFS=',' read -r -a srcs <<< "$sources"
        for kind in "${kinds[@]}"; do
            kind="$(trim "$kind")"
            for src in "${srcs[@]}"; do
                src="$(trim "$src")"
                if [[ "$src" == *\* ]]; then
                    _silFieldIgnoredPrefix[$kind]+="${src%\*}"$'\n'
                    _silFieldIgnoredPrefix[$kind]="${_silFieldIgnoredPrefix[$kind],,}"
                else
                    _silFieldIgnored[$kind|${src,,}]=1
                fi
            done
        done
    done < "$_silFieldIgnoreFile"
}

#######################################
# Check the field list and the ignore list against the rules of TAG-04 and
# TAG-06, for a test (or CHECK) to refuse lists that break them.
# Globals:
#   _silFieldContexts, _silFieldOwn, _silFieldAlias
# Arguments:
#   $1 - Field list (default: _silFieldListFile)
#   $2 - Ignore list (default: _silFieldIgnoreFile)
# Outputs:
#   One line per problem to STDOUT, with its file and line number
# Returns:
#   0 if there are none, 1 otherwise
#######################################
function fieldListProblems {
    local LC_ALL=C.UTF-8
    local list="${1:-$_silFieldListFile}" ignore="${2:-$_silFieldIgnoreFile}"
    local line n=0 ctx field sources extra key kind src where rv=0
    local -a kinds srcs
    local -A spelled=() ctxSeen=() owner=() ignored=() prefixes=()
    while IFS= read -r line || [[ -n "$line" ]]; do
        n=$(( n + 1 ))
        [[ -z "$line" || "$line" == \#* ]] && continue
        where="$list line $n"
        IFS=$'\t' read -r ctx field sources extra <<< "$line"
        if [[ -z "$sources" || -n "$extra" ]]; then
            printf '%s: needs three columns, tab-separated\n' "$where"
            rv=1
            continue
        fi
        if [[ ! "$field" =~ ^[A-Za-z][A-Za-z0-9]*(\ [A-Za-z0-9]+)*$ ]]; then
            printf "%s: field '%s' must be letters and digits, with single spaces, starting with a letter\n" "$where" "$field"
            rv=1
        fi
        key="${field// /}"
        key="${key,,}"
        if [[ -n "${_silFieldOwn[$key]:-}${_silFieldAlias[$key]:-}" ]]; then
            printf "%s: '%s' is SIL's own field, not for the list\n" "$where" "$field"
            rv=1
        fi
        if [[ -n "${spelled[$key]:-}" && "${spelled[$key]}" != "$field" ]]; then
            printf "%s: '%s' is the same field as '%s'\n" "$where" "$field" "${spelled[$key]}"
            rv=1
        fi
        spelled[$key]="$field"
        [[ "$sources" == *\** ]] && { printf "%s: '*' isn't allowed in the field list\n" "$where"; rv=1; }
        IFS=',' read -r -a kinds <<< "$ctx"
        IFS=',' read -r -a srcs <<< "$sources"
        for kind in "${kinds[@]}"; do
            kind="$(trim "$kind")"
            if [[ " ${_silFieldContexts[*]} " != *" $kind "* ]]; then
                printf "%s: context '%s' isn't one of %s\n" "$where" "$kind" "${_silFieldContexts[*]}"
                rv=1
            fi
            if [[ -n "${ctxSeen[$kind|$key]:-}" ]]; then
                printf "%s: '%s' already has a row for %s\n" "$where" "$field" "$kind"
                rv=1
            fi
            ctxSeen[$kind|$key]=1
            for src in "${srcs[@]}"; do
                src="$(trim "$src")"
                if [[ -n "${owner[$kind|${src,,}]:-}" && "${owner[$kind|${src,,}]}" != "$key" ]]; then
                    printf "%s: source '%s' already belongs to another field for %s\n" "$where" "$src" "$kind"
                    rv=1
                fi
                owner[$kind|${src,,}]="$key"
            done
        done
    done < "$list"

    n=0
    while IFS= read -r line || [[ -n "$line" ]]; do
        n=$(( n + 1 ))
        [[ -z "$line" || "$line" == \#* ]] && continue
        where="$ignore line $n"
        IFS=$'\t' read -r ctx sources extra <<< "$line"
        if [[ -z "$sources" || -n "$extra" ]]; then
            printf '%s: needs two columns, tab-separated\n' "$where"
            rv=1
            continue
        fi
        IFS=',' read -r -a kinds <<< "$ctx"
        IFS=',' read -r -a srcs <<< "$sources"
        for kind in "${kinds[@]}"; do
            kind="$(trim "$kind")"
            for src in "${srcs[@]}"; do
                src="$(trim "$src")"
                if [[ "${src%\*}" == *\** ]]; then
                    printf "%s: '*' is only allowed at the end of a name: '%s'\n" "$where" "$src"
                    rv=1
                elif [[ "$src" == *\* ]]; then
                    prefixes[$kind]+="${src%\*}"$'\n'
                else
                    ignored[$kind|${src,,}]=1
                fi
            done
        done
    done < "$ignore"

    for key in "${!owner[@]}"; do
        kind="${key%%|*}"
        src="${key#*|}"
        if [[ -n "${ignored[$key]:-}" ]]; then
            printf "%s: '%s' is both ignored and a source of a field for %s\n" "$ignore" "$src" "$kind"
            rv=1
        fi
        while IFS= read -r line; do
            [[ -n "$line" && "$src" == "${line,,}"* ]] || continue
            printf "%s: '%s', a source of a field for %s, starts with the ignored prefix '%s*'\n" \
                "$ignore" "$src" "$kind" "$line"
            rv=1
        done <<< "${prefixes[$kind]:-}"
    done
    return "$rv"
}

#######################################
# The kind of a stored file, as the field lists name it, from its suffix.
# Arguments:
#   $1 - Stored file path
# Globals:
#   _silAudioSuffixFormat
# Outputs:
#   Image, Video or Audio to STDOUT
#######################################
function fileKind {
    local suffix="${1##*.}"
    if [[ -n "${_silAudioSuffixFormat[$suffix]:-}" ]]; then
        echo Audio
        return 0
    fi
    case "$suffix" in
        mp4|webm|mov) echo Video ;;
        *)            echo Image ;;
    esac
}

#######################################
# A stored file's metadata, for fields read from it: an audio file's tags
# (audioTags). Images and video have no fields of their own yet, so nothing
# is read for them.
# Arguments:
#   $1 - Stored file path
#   $2 - Its kind (fileKind)
# Outputs:
#   One '<name><TAB><value>' line per tag to STDOUT, names as the file
#   spells them, line breaks in values escaped
#######################################
function fileMetadata {
    [[ "$2" == Audio ]] && audioTags "$1"
    return 0
}

#######################################
# A stored file's most recent recorded source, for TAG-06. A local file is
# recorded there by name alone, so is given by its full path if one with
# that name is recorded for it (localSourcesOf), the newest if several.
# Arguments:
#   $1 - Hash of the stored file
# Outputs:
#   A URL, an absolute path, or file:<name> to STDOUT; nothing if the file
#   has no recorded source
#######################################
function latestSource {
    local src path full=""
    src="$(sourcesOf "$1" | tail -n 1)"
    if [[ "$src" == file:* && "$src" != file://* ]]; then
        while IFS= read -r path; do
            [[ "$path" == /* && "${path##*/}" == "${src#file:}" ]] && full="$path"
        done < <(localSourcesOf "$1")
    fi
    printf '%s\n' "${full:-$src}"
}

#######################################
# Make a stored file the one fields are read from: its kind, its metadata,
# and its source, as given in this load (_silFieldSource) or else its most
# recent recorded one (latestSource). Kept until another file or source is
# asked for.
# Globals:
#   _silFieldSource; sets _silFieldHash, _silFieldSrc, _silFieldFileKind,
#   _silFieldMeta, _silFieldMetaNames, _silFieldStore
# Arguments:
#   $1 - Hash of the stored file
# Returns:
#   0 on success, 1 if the file isn't stored
#######################################
function fieldsFor {
    local hash="$1" src="$_silFieldSource" file
    [[ -n "$src" ]] || src="$(latestSource "$hash")"
    [[ "$hash" == "$_silFieldHash" && "$src" == "$_silFieldSrc" ]] && return 0
    file="$(findStoredImage "$hash")" || return 1
    fieldsFrom "$file" "$hash" "$src" "$(fileKind "$file")"
}

#######################################
# Make any file the one fields are read from, stored or not. With
# _silFieldSource set to its source, fieldsFor then keeps it for its hash.
# Globals:
#   Sets _silFieldHash, _silFieldSrc, _silFieldFileKind, _silFieldMeta,
#   _silFieldMetaNames, _silFieldStore
# Arguments:
#   $1 - The file
#   $2 - Its hash
#   $3 - Its source, as latestSource gives it
#   $4 - Its kind (fileKind)
#######################################
function fieldsFrom {
    local file="$1" name value store
    fieldsLoad
    _silFieldHash="$2"
    _silFieldSrc="$3"
    _silFieldFileKind="$4"
    _silFieldMeta=()
    _silFieldMetaNames=()
    _silFieldNoted=()
    _silFieldStore=""
    while IFS=$'\t' read -r name value; do
        [[ -n "$name" ]] || continue
        _silFieldMetaNames+=("$name")
        [[ -n "${_silFieldMeta[${name,,}]+x}" ]] || _silFieldMeta[${name,,}]="$value"
        if [[ "$_silFieldFileKind" == Audio ]] && audioStore "$name" "$value" store \
            && audioSourceBetter "$_silFieldStore" "$store"; then
            _silFieldStore="$store"
        fi
    done < <(fileMetadata "$file" "$_silFieldFileKind")
}

#######################################
# Give a note about the file fields are read from, once for that file.
# Globals:
#   _silFieldNoted
# Arguments:
#   $1 - The note
# Outputs:
#   The note to STDERR, the first time
#######################################
function fieldNote {
    [[ -n "${_silFieldNoted[$1]:-}" ]] && return 0
    _silFieldNoted[$1]=1
    msgNote "$1"
}

#######################################
# The base name a source gives (TAG-06): a local file's name, or the last
# part of a URL's path, without query, fragment or suffix. In a URL, '+'
# is a space and '%' escapes are decoded. With CLEANUNDERSCORE, '_'
# becomes a space. Not yet cleaned.
# Arguments:
#   $1 - Source: a URL, a local path, or file:<name> as recorded
#   $2 - Name of the variable to receive the base name
# Returns:
#   0 if the source has one, 1 if not (eg a URL ending in '/')
#######################################
function sourceBaseName {
    local _s="$1" _b
    if [[ "$_s" =~ ^[A-Za-z][A-Za-z0-9+.-]*:// ]]; then
        _s="${_s#*://}"
        _s="${_s%%#*}"
        _s="${_s%%\?*}"
        [[ "$_s" == */* ]] || return 1
        _b="${_s##*/}"
        _b="${_b//+/ }"
        _b="${_b//\\/\\\\}"
        printf -v _b '%b' "${_b//%/\\x}"
    else
        _b="${_s#file:}"
        _b="${_b##*/}"
    fi
    [[ "$_b" == ?*.* ]] && _b="${_b%.*}"
    flagIsSet CLEANUNDERSCORE && _b="${_b//_/ }"
    [[ -n "$_b" ]] || return 1
    printf -v "$2" '%s' "$_b"
}

#######################################
# The folder name a source gives (TAG-06): that of the folder holding a
# local file, without the path above it. With CLEANUNDERSCORE, '_' becomes
# a space. Not yet cleaned.
# Arguments:
#   $1 - Source: a URL, an absolute path, or file:<name> as recorded
#   $2 - Name of the variable to receive the folder name
# Returns:
#   0 if the source has one, 1 if not (a URL, a file directly in '/', or
#   one whose path isn't known)
#######################################
function sourceFolderName {
    local _d
    [[ "$1" == /* ]] || return 1
    _d="${1%/*}"
    ## localSourcePath keeps a path untidied if it has a '..' after a link
    ## to a folder
    [[ "$_d" == */ || "$_d" == */. || "$_d" == */.. ]] && _d="$(realpath -m -- "$_d")"
    _d="${_d##*/}"
    flagIsSet CLEANUNDERSCORE && _d="${_d//_/ }"
    [[ -n "$_d" ]] || return 1
    printf -v "$2" '%s' "$_d"
}

#######################################
# The domain name of a URL source (TAG-06): its host, in lower case,
# without a leading 'www.', a port, or a user name or password, with its
# dots as '_', as tags don't allow '.'.
# Arguments:
#   $1 - Source
#   $2 - Name of the variable to receive the domain name
# Returns:
#   0 if the source has one, 1 if not (eg a local file)
#######################################
function sourceDomain {
    local _h="$1"
    [[ "$_h" =~ ^[A-Za-z][A-Za-z0-9+.-]*:// ]] || return 1
    _h="${_h#*://}"
    _h="${_h%%[/?#]*}"
    _h="${_h##*@}"
    if [[ "$_h" == \[* ]]; then
        _h="${_h%%]*}]"
    else
        _h="${_h%%:*}"
    fi
    _h="${_h,,}"
    _h="${_h#www.}"
    [[ -n "$_h" ]] || return 1
    printf -v "$2" '%s' "${_h//./_}"
}

#######################################
# Test whether a field applies to the kind of file fields are read from.
# Globals:
#   _silFieldKind, _silFieldFileKind
# Arguments:
#   $1 - Field key
# Returns:
#   0 if it does, 1 otherwise
#######################################
function fieldApplies {
    [[ "${_silFieldKind[$1]:-}" == *" $_silFieldFileKind "* ]]
}

#######################################
# A field's value in the file fields are read from (fieldsFor), as the
# file or its source gives it, before cleaning. For a metadata field, the
# first of its sources the file holds with a value.
# Globals:
#   _silFieldSrc, _silFieldFileKind, _silFieldSources, _silFieldMeta,
#   _silFieldStore
# Arguments:
#   $1 - Field key
#   $2 - Name of the variable to receive the value
# Returns:
#   0 if it has a value, 1 if not
#######################################
function fieldRaw {
    local _key="$1" _src _v=""
    local -a _srcs
    case "$_key" in
        basename)   sourceBaseName "$_silFieldSrc" _v || return 1 ;;
        foldername) sourceFolderName "$_silFieldSrc" _v || return 1 ;;
        domainname) sourceDomain "$_silFieldSrc" _v || return 1 ;;
        source)     _v="$_silFieldStore" ;;
        *)
            IFS=',' read -r -a _srcs <<< "${_silFieldSources[$_silFieldFileKind|$_key]:-}"
            for _src in "${_srcs[@]}"; do
                _src="$(trim "$_src")"
                _v="${_silFieldMeta[${_src,,}]:-}"
                [[ -n "$_v" ]] && break
            done
            ;;
    esac
    [[ -n "$_v" ]] || return 1
    printf -v "$2" '%s' "$_v"
}

#######################################
# Clean literal text, or a field's value, for a tag level (TAG-03) or a
# name (REQ-16): characters not allowed are removed. Spaces are not
# squeezed, as the text may be one part of a level.
# Globals:
#   _silTagLatin1, _silNamePunct
# Arguments:
#   $1 - 'tag' or 'name'
#   $2 - Text
#   $3 - Name of the variable to receive the cleaned text
#######################################
function fieldCleanText {
    local LC_ALL=C.UTF-8
    if [[ "$1" == name ]]; then
        printf -v "$3" '%s' "${2//[^a-zA-Z0-9 _${_silNamePunct}${_silTagLatin1}-]/}"
    else
        printf -v "$3" '%s' "${2//[^a-zA-Z0-9 _${_silTagLatin1}-]/}"
    fi
}

#######################################
# A field's value, cleaned for a tag level (TAG-04: '/', ':' and ','
# never make a new level or tag) or a name (REQ-17). A field with a reader
# of its own (_silFieldReader, eg a year from a date) has it read first,
# and has none, with a note, if it can't be (TAG-05). A base or folder
# name is first cleaned as a name, and has none if REQ-16 refuses it
# (TAG-06), unless it is only too long and is for a name: the name is then
# too long, which applyAutoName reports. A change is a note, as the user
# didn't type the value.
# Arguments:
#   $1 - Field key
#   $2 - 'tag' or 'name'
#   $3 - Name of the variable to receive the value
# Outputs:
#   Notes to STDERR
# Returns:
#   0 if it has a value once cleaned, 1 if not
#######################################
function fieldValue {
    local _fvKey="$1" _fvMode="$2" _fvRaw _fvV _fvReader _fvRefused=0
    fieldRaw "$_fvKey" _fvRaw || return 1
    nfcText "$_fvRaw" _fvRaw
    _fvV="$_fvRaw"
    _fvReader="${_silFieldReader[$_fvKey]:-}"
    if [[ -n "$_fvReader" ]]; then
        if ! "${_fvReader%%|*}" "$_fvRaw" _fvV; then
            fieldNote "[i] ${_silFieldName[$_fvKey]} '$_fvRaw' isn't ${_fvReader#*|}"
            return 1
        fi
        _fvRaw="$_fvV"
    fi
    if [[ "$_fvKey" == basename || "$_fvKey" == foldername ]]; then
        cleanName "$_fvV" _fvV quiet || _fvRefused=$?
        if (( _fvRefused )) && [[ "$_fvRefused" != 2 || "$_fvMode" != name ]]; then
            return 1
        fi
    fi
    fieldCleanText "$_fvMode" "$_fvV" _fvV
    squeezeSpaces "$_fvV" _fvV
    [[ -n "$_fvV" ]] || return 1
    [[ "$_fvV" != "$_fvRaw" ]] && fieldNote "[i] ${_silFieldName[$_fvKey]} '$_fvRaw' changed to '$_fvV'"
    printf -v "$3" '%s' "$_fvV"
}

#######################################
# Fill the fields in one tag level, or one name, from the file fields are
# read from (fieldsFor), by TAG-04's rules: '@Field' is replaced by its
# value; '@A|@B' is the first with a value; a last alternative of literal
# text is used when none has one; otherwise the first field that applies
# gives 'Unknown <Field>', with a note. Literal text is cleaned as the
# mode's rules say. Every field is checked, even after one has a value.
# In a check mode, nothing is read: the text's form and field names are
# checked only (for an automatic tag or name, when it is set).
# Globals:
#   Sets _silFieldFault, _silFieldUnknown, _silFieldTemplate and
#   _silFieldSkipped
# Arguments:
#   $1 - The level or name
#   $2 - 'tag', 'name', 'check-tag' or 'check-name'
#   $3 - Name of the variable to receive the filled text, not squeezed
# Outputs:
#   Notes on values and placeholders to STDERR
# Returns:
#   0 if filled; 1 if refused (an unrecognized field, or '@' or '|' out of
#   place), with _silFieldFault saying why; 3 if a field group applies to
#   no field of this kind of file, so the tag or name isn't given
#######################################
function fieldFillText {
    local LC_ALL=C.UTF-8
    local _rest="$1" _mode="${2#check-}" _check=0 _out="" _tmpl="" _prev=""
    local _lit _name _key _fb _hasFb _v _k _first _skip=0 _group
    local -a _keys
    [[ "$2" == check-* ]] && _check=1
    _silFieldFault=""
    _silFieldUnknown=""
    _silFieldSkipped=""
    fieldsLoad
    while [[ -n "$_rest" ]]; do
        if [[ "$_rest" =~ ^([^@|]+)(.*)$ ]]; then
            _lit="${BASH_REMATCH[1]}"
            _rest="${BASH_REMATCH[2]}"
            fieldCleanText "$_mode" "$_lit" _v
            _out+="$_v"
            _tmpl+="$_v"
            _prev="${_lit: -1}"
            continue
        fi
        if [[ "$_rest" == \|* ]]; then
            _silFieldFault="'|' is a reserved character for field fallback"
            return 1
        fi
        ## An '@' starts a field only after a character that can't be part
        ## of a word, so 'Mr@Frog' is refused
        if [[ "$_prev" =~ ^[[:alnum:]]$ ]] || [[ ! "$_rest" =~ ^@([A-Za-z0-9]+)(.*)$ ]]; then
            _silFieldFault="'@' is a reserved character for extracted tags"
            return 1
        fi
        _keys=()
        _group=""
        _hasFb=0
        _fb=""
        while :; do
            _name="${BASH_REMATCH[1]}"
            _rest="${BASH_REMATCH[2]}"
            _key="${_name,,}"
            _key="${_silFieldAlias[$_key]:-$_key}"
            if [[ -z "${_silFieldName[$_key]:-}" ]]; then
                _silFieldFault="unrecognized @$_name tag field"
                _silFieldUnknown="$_name"
                return 1
            fi
            _keys+=("$_key")
            _group+="@$_name"
            _prev="${_name: -1}"
            [[ "$_rest" == \|* ]] || break
            _rest="${_rest:1}"
            _group+="|"
            [[ "$_rest" =~ ^@([A-Za-z0-9]+)(.*)$ ]] && continue
            if [[ -z "$_rest" ]]; then
                _silFieldFault="'|' is a reserved character for field fallback"
                return 1
            elif [[ "$_rest" == *@* ]]; then
                _silFieldFault="'@' is a reserved character for extracted tags"
                return 1
            elif [[ "$_rest" == *\|* ]]; then
                _silFieldFault="'|' is a reserved character for field fallback"
                return 1
            fi
            fieldCleanText "$_mode" "$_rest" _fb
            _group+="$_fb"
            _hasFb=1
            _rest=""
            break
        done
        _tmpl+="$_group"
        if (( _check )); then
            _out+="$_group"
            continue
        fi
        _v=""
        _first=""
        for _k in "${_keys[@]}"; do
            fieldApplies "$_k" || continue
            [[ -n "$_first" ]] || _first="$_k"
            fieldValue "$_k" "$_mode" _v && break
            _v=""
        done
        if [[ -z "$_v" && -n "$_first" ]]; then
            if (( _hasFb )); then
                _v="$_fb"
            else
                _v="Unknown ${_silFieldName[$_first]}"
                fieldNote "[i] No ${_silFieldName[$_first]} for this file: '$_v'"
            fi
        elif [[ -z "$_first" ]]; then
            _skip=1
            [[ -n "$_silFieldSkipped" ]] || _silFieldSkipped="@${_silFieldName[${_keys[0]}]// /}"
        fi
        _out+="$_v"
    done
    _silFieldTemplate="$_tmpl"
    printf -v "$3" '%s' "$_out"
    (( _skip )) && return 3
    return 0
}

#######################################
# Guidance for an unrecognized field (TAG-04): a field it may have been
# meant for, then the fields of the file fields are read from, with their
# values; or, with no file, every supported field.
# Globals:
#   _silFieldName, _silFieldSourceKey, _silFieldFileKind, _silFieldSrc,
#   _silFieldMeta, _silFieldMetaNames
# Arguments:
#   $1 - The unrecognized field name, as typed
#   $2 - 'file' to describe the current file, or 'none'
# Outputs:
#   The guidance lines to STDOUT
#######################################
function fieldGuidance {
    local LC_ALL=C.UTF-8
    local name="$1" kind key v line missing="" unsupported="" n
    local -a keys
    for kind in "${_silFieldContexts[@]}"; do
        key="${_silFieldSourceKey[$kind|${name,,}]:-}"
        if [[ -n "$key" ]]; then
            printf 'Did you mean @%s?\n' "${_silFieldName[$key]// /}"
            break
        fi
    done
    mapfile -t keys < <(for key in "${!_silFieldName[@]}"; do
        printf '%s\t%s\n' "${_silFieldName[$key]}" "$key"; done | sort | cut -f 2)
    if [[ "$2" != file ]]; then
        line=""
        for key in "${keys[@]}"; do
            line="${line:+$line, }${_silFieldName[$key]}"
        done
        printf 'Supported fields: %s\n' "$line"
        return 0
    fi
    printf 'Tag fields related to this file:\n'
    for key in "${keys[@]}"; do
        [[ -n "${_silFieldOwn[$key]:-}" && -z "${_silFieldOwnKind[$key]:-}" ]] && continue
        fieldApplies "$key" || continue
        if fieldRaw "$key" v; then
            printf '* %s: %s\n' "${_silFieldName[$key]}" "$v"
        else
            missing="${missing:+$missing, }${_silFieldName[$key]}"
        fi
    done
    if fieldRaw basename v; then
        printf '* Base Name: %s\n' "$v"
    else
        printf '* Base Name: none\n'
    fi
    if fieldRaw foldername v; then
        printf '* Folder Name: %s\n' "$v"
    elif [[ "$_silFieldSrc" == file:* && "$_silFieldSrc" != file://* ]]; then
        printf "* Folder Name: none (the file's full path isn't recorded)\n"
    else
        printf '* Folder Name: none\n'
    fi
    if fieldRaw domainname v; then
        printf '* Domain Name: %s\n' "$v"
    elif [[ "$_silFieldSrc" =~ ^[A-Za-z][A-Za-z0-9+.-]*:// ]]; then
        printf '* Domain Name: none\n'
    else
        printf '* Domain Name: none (a local file)\n'
    fi
    [[ -n "$missing" ]] && printf '* Supported fields not in this file: %s\n' "$missing"
    for n in "${_silFieldMetaNames[@]}"; do
        [[ -n "${_silFieldSourceKey[$_silFieldFileKind|${n,,}]:-}" ]] && continue
        [[ -n "${_silFieldIgnored[$_silFieldFileKind|${n,,}]:-}" ]] && continue
        while IFS= read -r line; do
            [[ -n "$line" && "${n,,}" == "$line"* ]] && continue 2
        done <<< "${_silFieldIgnoredPrefix[$_silFieldFileKind]:-}"
        unsupported="${unsupported:+$unsupported, }$n"
    done
    [[ -n "$unsupported" ]] && printf '* Unsupported fields in this file: %s\n' "$unsupported"
    return 0
}

#######################################
# A tag as typed, with its levels tidied and joined by '/', for comparing
# with the tag it gives once cleaned: 'Fun! : @Artist' -> 'Fun!/@Artist'.
# Arguments:
#   $1 - The tag
#   $2 - Name of the variable to receive it
#######################################
function tagLevelsJoined {
    local _tljLevel _tljJoined=""
    local -a _tljLevels
    IFS='/:' read -r -a _tljLevels <<< "$1"
    for _tljLevel in "${_tljLevels[@]}"; do
        squeezeSpaces "$_tljLevel" _tljLevel
        [[ -n "$_tljLevel" ]] && _tljJoined+="${_tljJoined:+/}$_tljLevel"
    done
    printf -v "$2" '%s' "$_tljJoined"
}

#######################################
# Fill the fields of a TAG or UNTAG value, or of an automatic tag, for one
# stored file (TAG-04). Tags without '@' or '|' are passed on as written,
# for parseTags to clean. A tag holding a field that doesn't apply to this
# kind of file is left out, with a note (quietly for an automatic tag,
# TAG-07). A refused tag is left out, and recorded with guidance in
# _silTagFieldFault, for BADTAGFIELD.
# Globals:
#   Adds to _silTagFieldFault
# Arguments:
#   $1 - The value: tags separated by commas
#   $2 - Hash of the stored file
#   $3 - 'TAG', 'UNTAG' or 'AUTO'
#   $4 - Name of the variable to receive the value, fields filled
# Outputs:
#   Notes and warnings to STDERR
# Returns:
#   0 on success, 1 if any tag was refused
#######################################
function expandFieldTags {
    local _value _hash="$2" _how="$3" _tag _given _joined _level _filled _path _tmpl _rc _out="" _rv=0
    local -a _tags _levels
    nfcText "$1" _value
    IFS=',' read -r -a _tags <<< "$_value"
    for _tag in "${_tags[@]}"; do
        if [[ "$_tag" != *[@\|]* ]]; then
            _out+="${_out:+,}$_tag"
            continue
        fi
        squeezeSpaces "$_tag" _given
        if ! fieldsFor "$_hash"; then
            msgWarn "[!] Tag '$_given' not applied: ${_hash:0:12} isn't stored"
            _rv=1
            continue
        fi
        IFS='/:' read -r -a _levels <<< "$_tag"
        _path=""
        _tmpl=""
        for _level in "${_levels[@]}"; do
            squeezeSpaces "$_level" _level
            [[ -n "$_level" ]] || continue
            _rc=0
            fieldFillText "$_level" tag _filled || _rc=$?
            if (( _rc == 1 )); then
                if [[ -n "$_silFieldUnknown" ]]; then
                    _silTagFieldFault+="${_silTagFieldFault:+$'\n'}Tag '$_given' not applied: unrecognized @$_silFieldUnknown tag field."
                    _silTagFieldFault+=$'\n'"$(fieldGuidance "$_silFieldUnknown" file)"
                else
                    _silTagFieldFault+="${_silTagFieldFault:+$'\n'}'$_given': $_silFieldFault"
                fi
                _rv=1
                continue 2
            elif (( _rc == 3 )); then
                [[ "$_how" == AUTO ]] || msgNote "[i] Tag '$_given' left out: $_silFieldSkipped isn't a field of ${_silFieldFileKind,,} files"
                continue 2
            fi
            squeezeSpaces "$_filled" _filled
            if [[ -z "$_filled" ]]; then
                msgWarn "[!] Tag '$_given' ignored: '$_level' has no characters allowed in tags (letters, digits, space, _ and -)"
                continue 2
            fi
            squeezeSpaces "$_silFieldTemplate" _silFieldTemplate
            _path+="${_path:+/}$_filled"
            _tmpl+="${_tmpl:+/}$_silFieldTemplate"
        done
        tagLevelsJoined "$_tag" _joined
        [[ "$_how" != AUTO && "$_tmpl" != "$_joined" ]] && msgWarn "[!] Tag '$_given' renamed to '$_tmpl'"
        [[ -n "$_path" ]] && _out+="${_out:+,}$_path"
    done
    printf -v "$4" '%s' "$_out"
    return "$_rv"
}

#######################################
# The automatic tag or name parameter that applies to a kind of file
# (TAG-07, REQ-17): AUDIOAUTO* for audio or IMAGEAUTO* for images and
# video, if not empty, else AUTO*.
# Arguments:
#   $1 - Kind of file: Image, Video or Audio
#   $2 - 'TAG' or 'TITLE'
# Outputs:
#   The parameter's name to STDOUT
# Returns:
#   0 if one applies, 1 if all that could are empty
#######################################
function autoFieldParam {
    local specific="IMAGEAUTO$2" general="AUTO$2"
    [[ "$1" == Audio ]] && specific="AUDIOAUTO$2"
    local s="SIL_$specific" g="SIL_$general"
    if [[ -n "${!s:-}" ]]; then
        printf '%s\n' "$specific"
    elif [[ -n "${!g:-}" ]]; then
        printf '%s\n' "$general"
    else
        return 1
    fi
}

#######################################
# Halt for an automatic tag or name that would be refused for every file
# (TAG-07, REQ-17), naming the parameter, its value and where it was set.
# Arguments:
#   $1 - Parameter name
#   $2 - Its value
#   $3 - Why it is refused
#   $4 - Where it was set
#   $5 - Further guidance lines (optional)
#   $6 - 'tag' or 'name'
# Returns:
#   Doesn't: halts (msgError)
#######################################
function autoParamRefuse {
    local what="an automatic tag applies"
    [[ "$6" == name ]] && what="an automatic name applies"
    msgError "[!] $1 '$2': $3${5:+
    ${5//$'\n'/$'\n'    }}
    Set in: $4
    SIL stopped: $what to every file that follows"
}

#######################################
# Check an automatic tag value, or DUPETAG, when it is set (TAG-07): halt if it would be
# refused for every file (an unrecognized field, '@' or '|' out of place, a
# reserved tag, or a level left empty), and warn once about literal text
# the tag rules change. Run by setParamToken (_silParamCheck).
# Globals:
#   _silAutoChecked
# Arguments:
#   $1 - Parameter name, eg AUTOTAG
#   $2 - Its value
#   $3 - Where it was set
# Returns:
#   0 if usable; halts (msgError) otherwise
#######################################
function paramCheckAutoTag {
    local canon="$1" value tag level filled tmpl given joined reserved
    local -a tags levels
    [[ -n "$2" && -z "${_silAutoChecked[$1=$2]:-}" ]] || return 0
    _silAutoChecked[$1=$2]=1
    nfcText "$2" value
    IFS=',' read -r -a tags <<< "$value"
    for tag in "${tags[@]}"; do
        squeezeSpaces "$tag" given
        [[ -n "$given" ]] || continue
        IFS='/:' read -r -a levels <<< "$tag"
        tmpl=""
        for level in "${levels[@]}"; do
            squeezeSpaces "$level" level
            [[ -n "$level" ]] || continue
            if ! fieldFillText "$level" check-tag filled; then
                local guide=""
                [[ -n "$_silFieldUnknown" ]] && guide="$(fieldGuidance "$_silFieldUnknown" none)"
                autoParamRefuse "$canon" "$2" "$_silFieldFault" "$3" "$guide" tag
            fi
            squeezeSpaces "$_silFieldTemplate" filled
            [[ -n "$filled" ]] || autoParamRefuse "$canon" "$2" "level '$level' has no characters allowed in tags (letters, digits, space, _ and -)" "$3" "" tag
            tmpl+="${tmpl:+/}$filled"
        done
        if [[ "${tmpl%%/*}" != *@* ]] && reserved="$(reservedTag "$tmpl")"; then
            autoParamRefuse "$canon" "$2" "'$reserved' is a reserved tag" "$3" "" tag
        fi
        tagLevelsJoined "$tag" joined
        [[ "$tmpl" != "$joined" ]] && msgWarn "[!] $canon: tag '$given' renamed to '$tmpl'"
    done
    return 0
}

#######################################
# Check an automatic name value when it is set (REQ-17): halt if it would
# be refused for every file (an unrecognized field, '@' or '|' out of
# place, or literal text alone that REQ-16 refuses or cleans away), and
# warn once about literal text REQ-16 changes. Run by setParamToken
# (_silParamCheck).
# Globals:
#   _silAutoChecked
# Arguments:
#   $1 - Parameter name, eg AUTOTITLE
#   $2 - Its value
#   $3 - Where it was set
# Returns:
#   0 if usable; halts (msgError) otherwise
#######################################
function paramCheckAutoTitle {
    local canon="$1" value filled clean
    [[ -n "$2" && -z "${_silAutoChecked[$1=$2]:-}" ]] || return 0
    _silAutoChecked[$1=$2]=1
    nfcText "$2" value
    squeezeSpaces "$value" value
    if ! fieldFillText "$value" check-name filled; then
        local guide=""
        [[ -n "$_silFieldUnknown" ]] && guide="$(fieldGuidance "$_silFieldUnknown" none)"
        autoParamRefuse "$canon" "$2" "$_silFieldFault" "$3" "$guide" name
    fi
    if [[ "$value" != *@* ]]; then
        if ! cleanName "$value" clean quiet || [[ -z "$clean" ]]; then
            ## cleanName's own warning says why
            autoParamRefuse "$canon" "$2" "not allowed as a name (REQ-16)" "$3" \
                "$(cleanName "$value" clean 2>&1 | sed -e 's/\x1b\[[0-9;]*m//g' -e 's/^\[!\] //')" name
        fi
        [[ "$clean" != "$value" ]] && msgWarn "[!] $canon: name '$value' changed to '$clean'"
    else
        squeezeSpaces "$_silFieldTemplate" filled
        [[ "$filled" != "$value" ]] && msgWarn "[!] $canon: literal text in '$value' changed: '$filled'"
    fi
    return 0
}

#######################################
# Name a newly stored file, or a REFETCHED one that has no name (as the
# caller checks), from its fields (REQ-17), by the automatic
# name parameter that applies to its kind (autoFieldParam). The filled name
# is cleaned by REQ-16's rules, with a note for a change; a name that
# REQ-16 refuses leaves the file unnamed, with a note, and one too long is
# kept to be listed (REQ-08), unless a NAME given was too long too. A name
# holding a field that doesn't apply to this kind of file isn't given,
# quietly.
# Globals:
#   Sets _silNameUsedLong
# Arguments:
#   $1 - Hash of the stored file
# Outputs:
#   What was done to STDERR
# Returns:
#   0 on success, or if no name was given; 1 if it couldn't be recorded
#######################################
function applyAutoName {
    local hash="$1" param var filled clean rc=0 refused=0
    fieldsFor "$hash" || return 0
    param="$(autoFieldParam "$_silFieldFileKind" TITLE)" || return 0
    var="SIL_$param"
    nfcText "${!var}" filled
    fieldFillText "$filled" name filled || rc=$?
    (( rc == 3 )) && return 0
    if (( rc )); then
        msgWarn "[!] $param '${!var}': $_silFieldFault; not named"
        return 0
    fi
    squeezeSpaces "$filled" filled
    cleanName "$filled" clean quiet || refused=$?
    if (( refused == 2 )); then
        [[ -n "$_silNameUsedLong" ]] || _silNameUsedLong="$filled"
        msgNote "[i] Not named, as longer than $_silNameMaxBytes bytes: '$filled' ($param)"
        return 0
    fi
    if (( refused )) || [[ -z "$clean" ]]; then
        msgNote "[i] Not named: '$filled' isn't allowed as a name (REQ-16)"
        return 0
    fi
    [[ "$clean" != "$filled" ]] && msgNote "[i] Name '$filled' changed to '$clean'"
    if ! nameSet "$hash" "$clean"; then
        msgWarn "[!] Could not record the name in $(namesFile)"
        return 1
    fi
    msgInfo "  Named: '$clean' ($param)"
}

_silParamCheck[AUTOTAG]=paramCheckAutoTag
_silParamCheck[AUDIOAUTOTAG]=paramCheckAutoTag
_silParamCheck[IMAGEAUTOTAG]=paramCheckAutoTag
_silParamCheck[DUPETAG]=paramCheckAutoTag
_silParamCheck[AUTOTITLE]=paramCheckAutoTitle
_silParamCheck[AUDIOAUTOTITLE]=paramCheckAutoTitle
_silParamCheck[IMAGEAUTOTITLE]=paramCheckAutoTitle
