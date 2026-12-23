## WebSIL audio data and its cache - see WEB-34 in docs/requirements.md
##
## BUILDWEB writes web/audioData.js, each audio file's metadata and art,
## from a cache in web/cache/, so a build probes only the files that are
## new or have changed:
##   web/cache/version     - the cache's format, and a SHA-1 of the rules
##                           its values were read under; if either differs,
##                           the cache is emptied
##   web/cache/audio/xx.tsv - one row per audio file whose ID starts xx
##                           (_silWebCacheColumns), sorted by ID
##   web/cache/art/<sha1>.<jpg|png> - covers, by the SHA-1 of the picture
##                           as the file holds it, capped and shrunk
## Everything in it is derived: deleting it costs one slow build.

srcLib "fields"
srcLib "shrink"

## The cache's format number, part of web/cache/version. Change it when
## the rows' columns or meaning change
declare -g _silWebCacheFormat=2

## The columns of a cache row, in order, for people reading the files
declare -g _silWebCacheColumns="ID, bytes, modified, changed, art, title, artist, album artist, album, disc, discs, track, genre, year, seconds, composer, published year, original year, source"

## The cache's columns: a row with any other number is damaged, so a miss
declare -g _silWebCacheWidth=19

## The largest width or height of page art, in pixels (WEB-34): larger
## covers are scaled down to fit, so the browser decodes no more than it
## can show
declare -g _silWebArtPixels=800

## Probing at least this many files is announced first, with a time
declare -g _silWebCacheAnnounce=20

## How long a probe takes, in milliseconds, for the announcement: about
## 45 ms a file over NFS, plus the art
declare -g _silWebCacheProbeMs=50

## Counts from the last webCacheUpdate, for buildWeb's summary: audio
## files, and those read
declare -g _silWebAudioCount=0 _silWebAudioRead=0

## The parameters the cache's art follows, as shrinkImage reads them
declare -ga _silWebArtParams=(MAXEDGE SHRINK SHRINKTRIGGER SHRINKMINSAVE SHRINKMINQUAL SHRINKMINPSNR FLATTEN)

#######################################
# Path of the library's web page cache.
# Globals:
#   SIL_LIBRARY
# Outputs:
#   Path to STDOUT
#######################################
function webCacheDir {
    printf '%s\n' "$SIL_LIBRARY/web/cache"
}

#######################################
# The art settings (_silWebArtParams) as the configuration files give
# them, ~/.sil.conf then the library's sil.conf, over the defaults: not
# the command line or a manifest, so a one-off SHRINK neither empties the
# cache nor shrinks its art. Worked out in a subshell, leaving this run's
# settings alone; the files' warnings were given when they were read.
# Globals:
#   HOME, SIL_LIBRARY, _silWebArtParams
# Outputs:
#   One NAME<tab>VALUE line per setting that is set, to STDOUT
#######################################
function webArtConf {
    (
        lib="$SIL_LIBRARY"
        resetParams
        parseParamFile "$HOME/.sil.conf" global
        parseParamFile "$lib/sil.conf" library
        for name in "${_silWebArtParams[@]}"; do
            var="SIL_$name"
            [[ -n "${!var+x}" ]] && printf '%s\t%s\n' "$name" "${!var}"
        done
    ) 2> /dev/null
}

#######################################
# The rules the cache's values depend on, as one SHA-1: the field list
# (TAG-05) and the art rule (the pixel cap, and MAXEDGE and SHRINK with the
# parameters it reads, REQ-07, as webCacheUpdate sets them from webArtConf), so
# changing any of them reads every file again. MAXEDGE is only named when
# set, so caches made before SIL had it are kept.
# Globals:
#   _silFieldListFile, _silWebArtPixels, SIL_MAXEDGE, SIL_SHRINK, SIL_SHRINKTRIGGER,
#   SIL_SHRINKMINSAVE, SIL_SHRINKMINQUAL, SIL_SHRINKMINPSNR, SIL_FLATTEN
# Outputs:
#   The SHA-1 to STDOUT
#######################################
function webCacheRules {
    {
        cat -- "$_silFieldListFile"
        printf 'art %s SHRINK=%s SHRINKTRIGGER=%s SHRINKMINSAVE=%s SHRINKMINQUAL=%s SHRINKMINPSNR=%s FLATTEN=%s\n' \
            "$_silWebArtPixels" "${SIL_SHRINK:-0}" "${SIL_SHRINKTRIGGER:-}" "${SIL_SHRINKMINSAVE:-}" \
            "${SIL_SHRINKMINQUAL:-}" "${SIL_SHRINKMINPSNR:-}" "${SIL_FLATTEN:-0}"
        (( ${SIL_MAXEDGE:-0} > 0 )) && printf 'MAXEDGE=%s\n' "$SIL_MAXEDGE"
    } | sha1sum | cut -c 1-40
}

#######################################
# Make sure the cache was made under the current format and rules
# (webCacheRules): if not, empty it, with a note, rather than mix rows
# read under different rules. Then record them.
# Globals:
#   _silWebCacheFormat
# Outputs:
#   A note to STDERR when the cache is emptied
# Returns:
#   0 on success, 1 if the cache can't be written
#######################################
function webCacheCheckVersion {
    local cache line want tmp
    cache="$(webCacheDir)"
    want="$_silWebCacheFormat $(webCacheRules)"
    line="$(grep -v '^#' -- "$cache/version" 2> /dev/null | head -n 1)"
    [[ "$line" == "$want" ]] && [[ -d "$cache/audio" && -d "$cache/art" ]] && return 0
    if [[ -n "$(find "$cache/audio" "$cache/art" -type f -print -quit 2> /dev/null)" ]]; then
        msgNote "[i] Emptied the page's audio cache, web/cache/: SIL's fields or the art settings (MAXEDGE, SHRINK) have changed, so every audio file is read again"
    fi
    rm -rf -- "$cache/audio" "$cache/art"
    mkdir -p -- "$cache/audio" "$cache/art" || return 1
    tmp="$(silMktemp)" || return 1
    printf '%s\n' \
        '# WebSIL audio cache, made by sil BUILDWEB: do not edit. Everything in' \
        '# web/cache/ is derived from the stored files, and can be deleted at the' \
        '# cost of one slow build. The line below is the cache format, then a' \
        '# SHA-1 of the fields and art settings its values were read under.' \
        "$want" > "$tmp" && placeLibraryFile "$tmp" "$cache/version"
}

#######################################
# Tidy one metadata value for the cache: NFC (nfcText), control characters
# as spaces, runs of spaces squeezed (squeezeSpaces), then '\' escaped, so
# the row stays one line and the value can go straight into a JSON string.
# Arguments:
#   $1 - Value
#   $2 - Name of the variable to receive the value
#######################################
function webCacheValue {
    local _wcv
    nfcText "$1" _wcv
    _wcv="${_wcv//[[:cntrl:]]/ }"
    squeezeSpaces "$_wcv" _wcv
    printf -v "$2" '%s' "${_wcv//\\/\\\\}"
}

#######################################
# Scale a picture down to fit _silWebArtPixels each way, or MAXEDGE if that
# is less, so it is encoded once, if larger, keeping its format. JPEG keeps
# its quality, as ImageMagick reuses the quality it estimates from the
# original.
# Globals:
#   _silWebArtPixels, SIL_MAXEDGE
# Arguments:
#   $1 - Picture path; replaced by the scaled copy
# Returns:
#   0 if it fits or was scaled; 1 if ImageMagick fails, leaving it as it is
#######################################
function webArtCap {
    local pic="$1" size tmp max="$_silWebArtPixels"
    (( ${SIL_MAXEDGE:-0} > 0 && SIL_MAXEDGE < max )) && max="$SIL_MAXEDGE"
    requireTool identify imagemagick "limit the dimensions of cover art for the web page"
    size="$(identify -format '%w %h' -- "${pic}[0]" 2> /dev/null)" || return 1
    (( ${size% *} > max || ${size#* } > max )) || return 0
    tmp="$(silMktemp ".${pic##*.}")" || return 1
    if convert -- "${pic}[0]" -auto-orient -resize "${max}x${max}>" -strip "$tmp" 2> /dev/null; then
        mv -- "$tmp" "$pic"
    else
        rm -f -- "$tmp"
        return 1
    fi
}

#######################################
# Put a file's cover picture in the cache's art folder, unless an earlier
# file brought the same one: copied byte for byte (ffmpeg -c:v copy), named
# by the copy's SHA-1, then capped (webArtCap) and shrunk by SHRINK as an
# image would be (shrinkImage). Shrinking that would refuse it leaves it as
# it is, with a note, as it is a derived copy. Pictures neither JPEG nor
# PNG are made PNG.
# Arguments:
#   $1 - Audio file path
#   $2 - Stream index of the picture (audioProbe)
#   $3 - Its codec name, as ffprobe gives it
#   $4 - Name of the variable to receive the art's file name, eg <sha1>.jpg
# Outputs:
#   Notes and warnings to STDERR
# Returns:
#   0 with the name set; 1 if the picture can't be copied
#######################################
function webCacheArt {
    local _wcaFile="$1" _wcaIdx="$2" _wcaExt=png _wcaTmp _wcaSha _wcaKept _wcaRc=0 _wcaArt
    local -a _wcaCodec=(-c:v png) _wcaOld
    _wcaArt="$(webCacheDir)/art"
    case "$3" in
        mjpeg) _wcaExt=jpg; _wcaCodec=(-c:v copy) ;;
        png)   _wcaCodec=(-c:v copy) ;;
    esac
    _wcaTmp="$(silMktemp ".$_wcaExt")" || return 1
    if ! ffmpeg -v error -nostdin -y -i "file:$_wcaFile" -map "0:$_wcaIdx" "${_wcaCodec[@]}" \
        -frames:v 1 -f image2 "file:$_wcaTmp" < /dev/null 2> /dev/null || [[ ! -s "$_wcaTmp" ]]; then
        rm -f -- "$_wcaTmp"
        return 1
    fi
    _wcaSha="$(sha1sum < "$_wcaTmp" | cut -c 1-40)"
    _wcaOld=("$_wcaArt/$_wcaSha".*)
    if [[ -f "${_wcaOld[0]}" ]]; then
        rm -f -- "$_wcaTmp"
        printf -v "$4" '%s' "${_wcaOld[0]##*/}"
        return 0
    fi
    webArtCap "$_wcaTmp" || msgNote "[i] Cover art of ${_wcaFile##*/} kept at its full dimensions: ImageMagick couldn't scale it"
    shrinkImage "$_wcaTmp" _wcaKept || _wcaRc=$?
    if (( _wcaRc == 2 )); then
        msgNote "[i] Cover art of ${_wcaFile##*/} kept as it is: $_silShrinkFailDetail"
        _wcaKept="$_wcaTmp"
    elif [[ "$_silShrinkNote" == "As is (transparent"* ]]; then
        msgNote "[i] Cover art of ${_wcaFile##*/} kept as it is: transparent (set FLATTEN to shrink onto white)"
    fi
    if [[ "$_wcaKept" != "$_wcaTmp" ]]; then
        rm -f -- "$_wcaTmp"
        _wcaExt="${_wcaKept##*.}"
    fi
    placeLibraryFile "$_wcaKept" "$_wcaArt/$_wcaSha.$_wcaExt" || return 1
    printf -v "$4" '%s' "$_wcaSha.$_wcaExt"
}

#######################################
# Read an audio file for the cache (WEB-34): one probe (audioProbe), its
# fields read as TAG-05 reads them (the first of each field's sources with
# a value; numbers by audioNumber, years by audioYear) but kept as the file
# spells them, and its art (webCacheArt).
#   * Disc and the number of discs both come from the disc tag ('1/2'), or
#     the number of discs from a total tag (disctotal, totaldiscs)
#   * The year is @OriginalYear|@PublishedYear, for the page to show; both
#     years follow, with Composer and Source (audioStore), for the page's
#     preview of field tags (WEB-33)
#   * The length is in whole seconds
# Globals:
#   _silFieldSources
# Arguments:
#   $1 - Audio file path
#   $2 - Its ID
#   $3 - The row's file facts: bytes, modified and changed, tab separated
# Outputs:
#   The cache row (_silWebCacheColumns) to STDOUT; notes on art to STDERR
#######################################
function webCacheRow {
    local file="$1" kind name value key src seconds="" art="" picIdx="" picCodec="" v
    local disc="" discs="" track="" year="" published="" original="" store="" found
    local -A meta=() field=()
    local -a srcs
    fieldsLoad
    while IFS=$'\t' read -r kind name value; do
        case "$kind" in
            T)
                [[ -n "$value" && -z "${meta[${name,,}]+x}" ]] && meta[${name,,}]="$value"
                audioStore "$name" "$value" found && audioSourceBetter "$store" "$found" && store="$found"
                ;;
            D) LC_ALL=C printf -v seconds '%.0f' "$name" 2> /dev/null || seconds="" ;;
            P) picIdx="$name"; picCodec="$value" ;;
        esac
    done < <(audioProbe "$file")
    for key in title artist albumartist album disc track genre composer originalyear publishedyear; do
        IFS=',' read -r -a srcs <<< "${_silFieldSources[Audio|$key]:-}"
        for src in "${srcs[@]}"; do
            src="$(trim "$src")"
            v="${meta[${src,,}]:-}"
            [[ -n "$v" ]] && { field[$key]="$v"; break; }
        done
    done
    audioNumber "${field[disc]:-}" disc || disc=""
    if [[ "${field[disc]:-}" =~ /[[:space:]]*([0-9]+) ]]; then
        audioNumber "${BASH_REMATCH[1]}" discs || discs=""
    else
        audioNumber "${meta[disctotal]:-${meta[totaldiscs]:-}}" discs || discs=""
    fi
    audioNumber "${field[track]:-}" track || track=""
    audioYear "${field[originalyear]:-}" original || original=""
    audioYear "${field[publishedyear]:-}" published || published=""
    year="${original:-$published}"
    if [[ -n "$picIdx" ]] && ! webCacheArt "$file" "$picIdx" "$picCodec" art; then
        msgNote "[i] Couldn't copy the cover art of ${file##*/} for the web page"
        art=""
    fi
    printf '%s\t%s\t%s' "$2" "$3" "$art"
    for key in title artist albumartist album; do
        webCacheValue "${field[$key]:-}" v
        printf '\t%s' "$v"
    done
    printf '\t%s\t%s\t%s' "$disc" "$discs" "$track"
    webCacheValue "${field[genre]:-}" v
    printf '\t%s\t%s\t%s' "$v" "$year" "$seconds"
    webCacheValue "${field[composer]:-}" v
    printf '\t%s\t%s\t%s\t%s\n' "$v" "$published" "$original" "$store"
}

#######################################
# Bring the cache up to date with the stored audio (WEB-34). A row is
# kept while its file size, modification time and change time (to the
# nanosecond) match; anything else is a miss, read again (webCacheRow).
# Rows of files no longer stored are dropped, and art no row names is
# removed. Only shard files whose rows changed are rewritten, each through
# a temporary file, so an interrupted build leaves every file whole.
# The art follows the configuration files' MAXEDGE and SHRINK
# (webArtConf), not this run's.
# Globals:
#   SIL_LIBRARY, _silWebCacheAnnounce, _silWebCacheProbeMs; sets
#   _silWebAudioCount and _silWebAudioRead
# Outputs:
#   An announcement when many files are read, and notes, to STDERR
# Returns:
#   0 on success, 1 if the cache can't be written
#######################################
function webCacheUpdate {
    local cache work id bytes modified changed path count=0 missing shard rc=0 name value
    ## Shadowed for everything called from here (webCacheRules, shrinkImage)
    local SIL_MAXEDGE SIL_SHRINK SIL_SHRINKTRIGGER SIL_SHRINKMINSAVE SIL_SHRINKMINQUAL SIL_SHRINKMINPSNR SIL_FLATTEN
    while IFS=$'\t' read -r name value; do
        printf -v "SIL_$name" '%s' "$value"
    done < <(webArtConf)
    cache="$(webCacheDir)"
    _silWebAudioCount=0
    _silWebAudioRead=0
    webCacheCheckVersion || return 1
    work="$(silMktemp)" && rm -f -- "$work" && mkdir -m 700 -- "$work" || return 1
    ## The files as stored: ID, bytes, modified, changed, path
    find "$SIL_LIBRARY/images" -mindepth 2 -maxdepth 2 -type f -regextype posix-extended \
        -regex "$(audioFileRe)" -printf '%f\t%s\t%T@\t%C@\t%p\n' \
        | awk -F'\t' -v OFS='\t' '{ sub(/\..*/, "", $1); print }' | LC_ALL=C sort > "$work/files"
    ## Rows whose facts still match are kept; the rest are listed to read.
    ## A row with too few columns (a damaged file) never matches
    find "$cache/audio" -maxdepth 1 -type f -name '??.tsv' -exec cat -- {} + > "$work/rows" 2> /dev/null
    awk -F'\t' -v rows="$work/rows" -v keep="$work/kept" -v miss="$work/missing" -v width="$_silWebCacheWidth" '
        FILENAME == rows { if ($1 !~ /^#/ && NF == width) row[$1 "\t" $2 "\t" $3 "\t" $4] = $0; next }
        {
            k = $1 "\t" $2 "\t" $3 "\t" $4
            if (k in row) print row[k] > keep
            else print > miss
        }' "$work/rows" "$work/files"
    touch -- "$work/kept" "$work/missing"
    _silWebAudioCount="$(wc -l < "$work/files")"
    missing="$(wc -l < "$work/missing")"
    if (( missing >= _silWebCacheAnnounce )); then
        msgInfo "[i] Reading the metadata of $missing audio files (about $(elapsedText 0 \
            $(( missing * _silWebCacheProbeMs * 1000 )) ))"
    fi
    if (( missing )); then
        requireTool ffprobe ffmpeg "read audio metadata for the web page"
        requireTool ffmpeg ffmpeg "copy cover art for the web page"
    fi
    while IFS=$'\t' read -r id bytes modified changed path; do
        count=$(( count + 1 ))
        (( missing > 1 )) && msgStatus "  Reading audio $count of $missing: ${path##*/}"
        webCacheRow "$path" "$id" "$bytes"$'\t'"$modified"$'\t'"$changed" >> "$work/kept"
    done < "$work/missing"
    _silWebAudioRead="$missing"

    ## One file per ID prefix, compared with what is there
    mkdir -- "$work/audio"
    LC_ALL=C sort -t $'\t' -k 1,1 -- "$work/kept" | awk -F'\t' -v dir="$work/audio" -v cols="$_silWebCacheColumns" '
        {
            p = substr($1, 1, 2)
            if (p != last) {
                if (last != "") close(out)
                out = dir "/" p ".tsv"
                print "# WebSIL audio cache, made by sil BUILDWEB: do not edit. Columns:\n# " cols > out
                last = p
            }
            print > out
        }'
    ## Old shards first, as placing a new one moves it out of the work folder
    for shard in "$cache/audio"/*; do
        [[ -f "$shard" && ! -f "$work/audio/${shard##*/}" ]] && rm -f -- "$shard"
    done
    for shard in "$work/audio"/*.tsv; do
        [[ -f "$shard" ]] || continue
        cmp -s -- "$shard" "$cache/audio/${shard##*/}" && continue
        placeLibraryFile "$shard" "$cache/audio/${shard##*/}" || rc=1
    done
    ## Art no row names any more
    cut -f 5 -- "$work/kept" | grep -v '^$' | LC_ALL=C sort -u > "$work/art"
    find "$cache/art" -maxdepth 1 -type f -printf '%f\n' | LC_ALL=C sort \
        | LC_ALL=C comm -23 - "$work/art" | while IFS= read -r path; do
            rm -f -- "$cache/art/$path"
        done
    rm -rf -- "$work"
    return "$rc"
}

#######################################
# The supported tag fields, as JSON, for the page to check and preview
# field tags (WEB-33): each [name as SIL spells it, [kinds of file], [source
# names]], in the field list's order, then SIL's own (Source, Base Name,
# Domain Name), which have no source names.
# Globals:
#   _silFieldListFile, _silFieldName, _silFieldKind, _silFieldSources,
#   _silFieldOwn, _silFieldContexts
# Outputs:
#   The JSON array to STDOUT
#######################################
function webFieldsJs {
    local ctx field key kind out="" kinds srcs src
    local -A seen=()
    local -a keys=() list
    fieldsLoad
    while IFS=$'\t' read -r ctx field _ || [[ -n "$ctx" ]]; do
        [[ -z "$ctx" || "$ctx" == \#* ]] && continue
        key="${field// /}"
        key="${key,,}"
        [[ -n "${seen[$key]:-}" ]] || keys+=("$key")
        seen[$key]=1
    done < "$_silFieldListFile"
    keys+=(source basename domainname)
    for key in "${keys[@]}"; do
        kinds=""
        srcs=""
        for kind in "${_silFieldContexts[@]}"; do
            [[ "${_silFieldKind[$key]}" == *" $kind "* ]] || continue
            kinds+="${kinds:+,}\"$kind\""
            IFS=',' read -r -a list <<< "${_silFieldSources[$kind|$key]:-}"
            for src in "${list[@]}"; do
                src="$(trim "$src")"
                [[ ",$srcs," == *",\"$(jsonEscape "$src")\","* ]] && continue
                srcs+="${srcs:+,}\"$(jsonEscape "$src")\""
            done
        done
        out+="${out:+,}[\"$(jsonEscape "${_silFieldName[$key]}")\",[$kinds],[$srcs]]"
    done
    printf '[%s]' "$out"
}

#######################################
# Write the page's audio data from the cache (WEB-34): each audio file's
# metadata, with artists, albums, genres and art as numbers into lists, in
# the order the rows first name them, and the supported tag fields
# (webFieldsJs, WEB-33). Takes no probing. Values were escaped
# for JSON strings when cached (webCacheValue), but for '"'. A library
# without audio has empty lists.
# Globals:
#   _silWebCacheColumns
# Outputs:
#   JavaScript to STDOUT
#######################################
function webAudioJs {
    local cache
    cache="$(webCacheDir)"
    find "$cache/audio" -maxdepth 1 -type f -name '??.tsv' -exec cat -- {} + 2> /dev/null \
        | grep -v '^#' | LC_ALL=C sort -t $'\t' -k 1,1 | WEBSIL_FIELDS="$(webFieldsJs)" awk -F'\t' '
        function q(s) { gsub(/"/, "\\\"", s); return "\"" s "\"" }
        function n(s) { return s == "" ? "null" : s }
        ## The number of a value in its list, adding it the first time
        function num(list, s) {
            if (s == "") return "null"
            if (!((list, s) in seen)) {
                seen[list, s] = count[list]++
                text[list] = text[list] (seen[list, s] ? "," : "") q(s)
            }
            return seen[list, s]
        }
        {
            rows = rows (NR > 1 ? ",\n" : "\n") "[" q($1) "," ($6 == "" ? "null" : q($6)) "," \
                num("artists", $7) "," num("artists", $8) "," num("albums", $9) "," \
                n($10) "," n($11) "," n($12) "," num("genres", $13) "," n($14) "," n($15) "," \
                num("art", $5) "," num("artists", $16) "," n($17) "," n($18) "," \
                num("sources", $19) "]"
        }
        END {
            printf "/*\n * WebSIL audio data: the metadata of every audio file in this library,\n"
            printf " * for WebSIL.html. Each file is [ID, title, artist, album artist, album,\n"
            printf " * disc, discs, track, genre, year, seconds, art, composer, published year,\n"
            printf " * original year, source], artists, albums, genres, art and sources being\n"
            printf " * numbers into their lists, and null where the file has no value. Art\n"
            printf " * files are in web/cache/art/. \"fields\" are the tag fields SIL supports,\n"
            printf " * [name, [kinds of file], [source names]].\n *\n"
            printf " * Generated by sil BUILDWEB, from web/cache/, on each build: do not edit.\n */\n"
            printf "window.SIL_AUDIO = {\"version\":1,\n\"artists\":[%s],\n\"albums\":[%s],\n", text["artists"], text["albums"]
            printf "\"genres\":[%s],\n\"art\":[%s],\n\"sources\":[%s],\n", text["genres"], text["art"], text["sources"]
            printf "\"fields\":%s,\n\"audio\":[%s]};\n", ENVIRON["WEBSIL_FIELDS"], rows
        }'
}
