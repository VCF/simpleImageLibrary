## Audio files: recognizing them and their IDs - see AUD-01 and AUD-02

## Supported audio formats, as from audioFormat, and the suffix each is
## stored with. None is also an image or video suffix, so a stored file's
## suffix tells audio from video (AUD-01)
declare -gA _silAudioSuffix=(
    [MP3]=mp3
    [OGG]=ogg
    [OPUS]=opus
    [FLAC]=flac
    [M4A]=m4a
    [WEBA]=weba
    [WAV]=wav
)

## Format for each stored audio suffix, the reverse of _silAudioSuffix
declare -gA _silAudioSuffixFormat=()
for _silK in "${!_silAudioSuffix[@]}"; do
    _silAudioSuffixFormat[${_silAudioSuffix[$_silK]}]="$_silK"
done
unset _silK

## MPEG audio layer III bitrates (kbit/s) by header index, for MPEG-1 and
## for MPEG-2 and 2.5; and sample rates by index, per MPEG version (the
## header's 2-bit version field: 0 is 2.5, 2 is 2, 3 is 1)
declare -ga _silMp3Rate1=(0 32 40 48 56 64 80 96 112 128 160 192 224 256 320)
declare -ga _silMp3Rate2=(0 8 16 24 32 40 48 56 64 80 96 112 128 144 160)
declare -gA _silMp3Hz=([0]="11025 12000 8000" [2]="22050 24000 16000" [3]="44100 48000 32000")

#######################################
# Test whether a format name, as from imageFormat or audioFormat, is audio.
# Globals:
#   _silAudioSuffix
# Arguments:
#   $1 - Format name (eg MP3)
# Returns:
#   0 if an audio format, 1 otherwise
#######################################
function isAudioFormat {
    [[ -n "$1" && -n "${_silAudioSuffix[$1]:-}" ]]
}

#######################################
# Determine whether a file is supported audio, from its content (AUD-01):
# the container by file(1) MIME type, then its first audio stream's codec
# by ffprobe. An MP4 or WebM with a video stream (other than cover art)
# is a video, not audio.
# Arguments:
#   $1 - File path
# Outputs:
#   Format name to STDOUT (eg MP3), or for unsupported audio a description
#   (eg MIDI)
# Returns:
#   0 - supported audio
#   1 - not audio
#   2 - audio by its MIME type, but no readable audio stream
#   3 - audio, but an unsupported format or codec
#######################################
function audioFormat {
    local mime codec format=""
    mime="$(file -b --mime-type -- "$1" 2> /dev/null)"
    case "$mime" in
        audio/mpeg | audio/ogg | audio/flac | audio/x-flac | audio/x-m4a | audio/mp4 \
            | audio/x-wav | audio/wav | video/mp4 | video/webm) ;;
        audio/midi)
            printf 'MIDI\n'
            return 3
            ;;
        audio/x-mod | audio/x-s3m | audio/x-xm | audio/x-it)
            printf 'tracker module\n'
            return 3
            ;;
        audio/*)
            printf '%s\n' "$mime"
            return 3
            ;;
        *) return 1 ;;
    esac
    if [[ "$mime" == video/* ]]; then
        ## V (not v) skips cover art, which containers store as a video stream
        [[ -z "$(ffprobe -v error -select_streams V:0 -show_entries stream=codec_type \
            -of default=nw=1:nk=1 "file:$1" < /dev/null 2> /dev/null)" ]] || return 1
    fi
    ## Not csv: side data (eg ReplayGain) adds empty fields to a stream's line
    codec="$(ffprobe -v error -select_streams a:0 -show_entries stream=codec_name \
        -of default=nw=1:nk=1 "file:$1" < /dev/null 2> /dev/null)"
    if [[ -z "$codec" ]]; then
        ## An MP4 or WebM with neither stream is left to videoFormat to call
        ## damaged
        [[ "$mime" == video/* ]] && return 1
        printf '%s\n' "${mime#*/}"
        return 2
    fi
    case "$mime:$codec" in
        audio/mpeg:mp3) format=MP3 ;;
        audio/ogg:vorbis | audio/ogg:flac) format=OGG ;;
        audio/ogg:opus) format=OPUS ;;
        audio/*flac:flac) format=FLAC ;;
        audio/x-m4a:aac | audio/x-m4a:alac | audio/mp4:aac | audio/mp4:alac \
            | video/mp4:aac | video/mp4:alac) format=M4A ;;
        video/webm:opus | video/webm:vorbis) format=WEBA ;;
        audio/*wav:pcm_*) format=WAV ;;
    esac
    if [[ -z "$format" ]]; then
        printf '%s audio in %s\n' "$codec" "$mime"
        return 3
    fi
    printf '%s\n' "$format"
}

#######################################
# Read bytes of a file as unsigned decimal numbers.
# Arguments:
#   $1 - File path
#   $2 - Offset of the first byte
#   $3 - How many bytes
# Outputs:
#   The numbers, space separated, to STDOUT (fewer at the end of the file)
#######################################
function fileBytes {
    od -An -v -tu1 -j"$2" -N"$3" -- "$1" 2> /dev/null | tr -s ' \n' '  '
}

#######################################
# Skip any ID3v2 tags at the start of a file, as MP3 files carry and
# some FLAC files do too. Tags may be repeated; each gives its size as a
# syncsafe integer (7 bits a byte), plus 10 for a footer if flagged.
# Arguments:
#   $1 - File path
# Outputs:
#   Offset of the first byte after the tags to STDOUT
#######################################
function id3v2End {
    local pos=0
    local -a b
    while :; do
        read -r -a b <<< "$(fileBytes "$1" "$pos" 10)"
        (( ${#b[@]} == 10 && b[0] == 73 && b[1] == 68 && b[2] == 51 )) || break
        pos=$(( pos + 10 + (b[6] << 21 | b[7] << 14 | b[8] << 7 | b[9]) \
            + (b[5] & 16 ? 10 : 0) ))
    done
    printf '%s\n' "$pos"
}

#######################################
# Find an MP3's audio bytes by SIL's own rule (AUD-02): after any ID3v2
# tags, before any ID3v1 trailer, and without a first frame that holds an
# encoder summary (Xing, Info or VBRI) rather than audio.
# Arguments:
#   $1 - File path
# Outputs:
#   'start end' byte offsets (end exclusive) to STDOUT
# Returns:
#   0 on success, 1 if there are no audio bytes
#######################################
function mp3AudioRange {
    local start end size side tag kbps hz len
    local -a b rates rateHz
    start="$(id3v2End "$1")"
    size="$(stat -c %s -- "$1")" || return 1
    end="$size"
    (( size >= start + 128 )) && [[ "$(fileBytes "$1" $(( size - 128 )) 3)" == " 84 65 71 " ]] \
        && end=$(( size - 128 ))
    read -r -a b <<< "$(fileBytes "$1" "$start" 4)"
    ## A layer III frame header: 11 sync bits, then version, layer 01
    if (( ${#b[@]} == 4 && b[0] == 255 && (b[1] & 0xE6) == 0xE2 )); then
        local version=$(( b[1] >> 3 & 3 )) mono=$(( (b[3] >> 6) == 3 ))
        if (( version == 3 )); then
            side=$(( mono ? 17 : 32 ))
        else
            side=$(( mono ? 9 : 17 ))
        fi
        tag="$(dd if="$1" bs=1 skip=$(( start + 4 + side )) count=4 status=none 2> /dev/null | tr "\0" " ")"
        [[ "$tag" == Xing || "$tag" == Info ]] \
            || tag="$(dd if="$1" bs=1 skip=$(( start + 36 )) count=4 status=none 2> /dev/null | tr "\0" " ")"
        if [[ "$tag" == Xing || "$tag" == Info || "$tag" == VBRI ]]; then
            if (( version == 3 )); then rates=("${_silMp3Rate1[@]}"); else rates=("${_silMp3Rate2[@]}"); fi
            kbps="${rates[$(( b[2] >> 4 ))]:-0}"
            read -r -a rateHz <<< "${_silMp3Hz[$version]:-}"
            hz="${rateHz[$(( b[2] >> 2 & 3 ))]:-0}"
            if (( kbps && hz )); then
                len=$(( (version == 3 ? 144000 : 72000) * kbps / hz + (b[2] >> 1 & 1) ))
                start=$(( start + len ))
            fi
        fi
    fi
    (( end > start )) || return 1
    printf '%s %s\n' "$start" "$end"
}

#######################################
# Find a FLAC file's audio bytes by SIL's own rule (AUD-02): after any
# ID3v2 tags, the 'fLaC' marker and the metadata blocks (where tags and
# pictures are), to the end of the file.
# Arguments:
#   $1 - File path
# Outputs:
#   'start end' byte offsets (end exclusive) to STDOUT
# Returns:
#   0 on success, 1 if not a FLAC stream or there are no audio bytes
#######################################
function flacAudioRange {
    local pos end
    local -a b
    pos="$(id3v2End "$1")"
    end="$(stat -c %s -- "$1")" || return 1
    [[ "$(fileBytes "$1" "$pos" 4)" == " 102 76 97 67 " ]] || return 1
    pos=$(( pos + 4 ))
    while :; do
        read -r -a b <<< "$(fileBytes "$1" "$pos" 4)"
        (( ${#b[@]} == 4 )) || return 1
        pos=$(( pos + 4 + (b[1] << 16 | b[2] << 8 | b[3]) ))
        (( b[0] & 128 )) && break
    done
    (( end > pos )) || return 1
    printf '%s %s\n' "$pos" "$end"
}

#######################################
# An audio file's ID as ffmpeg computes it: the SHA-1 of its audio
# packets, without the codec's header packets (AUD-02).
# Arguments:
#   $1 - File path
# Outputs:
#   40 character hex SHA-1 to STDOUT
# Returns:
#   0 on success, 1 if ffmpeg can't read its audio
#######################################
function ffmpegAudioId {
    local out
    out="$(ffmpeg -v error -nostdin -i "file:$1" -map 0:a -c copy -f hash -hash sha160 - \
        2> /dev/null)" || return 1
    [[ "$out" =~ ^SHA160=([0-9a-f]{40})$ ]] || return 1
    printf '%s\n' "${BASH_REMATCH[1]}"
}

#######################################
# An audio file's ID (AUD-02): a SHA-1 of its audio data, without tags or
# cover art, so it is kept when the file is retagged. MP3 and FLAC by
# SIL's own rule (mp3AudioRange, flacAudioRange); other formats by ffmpeg.
# Arguments:
#   $1 - File path
#   $2 - Its format, as from audioFormat
# Outputs:
#   40 character hex SHA-1 to STDOUT
# Returns:
#   0 on success, 1 if the ID can't be computed
#######################################
function audioId {
    local range sum
    case "$2" in
        MP3) range="$(mp3AudioRange "$1")" || return 1 ;;
        FLAC) range="$(flacAudioRange "$1")" || return 1 ;;
        *)
            ffmpegAudioId "$1"
            return
            ;;
    esac
    sum="$(tail -c +$(( ${range% *} + 1 )) -- "$1" | head -c $(( ${range#* } - ${range% *} )) \
        | sha1sum)" || return 1
    printf '%s\n' "${sum:0:40}"
}

#######################################
# Read an audio file with one ffprobe call (TAG-04, WEB-34): its metadata
# tags, its length and its first cover picture. ffprobe's compact output
# keeps tag names as the file spells them and escapes line breaks and '|'
# in values. Tags are read from the container and the audio streams, not
# from cover art, whose own tags (eg comment=Cover (front)) aren't the
# file's. The file's own tags come first, then the streams' (Ogg keeps its
# tags on the stream), so a reader taking a name's first value prefers the
# file's (TAG-05). ffprobe's escapes are decoded: '\\' and '\|' give the
# character, and a line break ('\n', '\r') or tab becomes a space, keeping
# one tag per line, so 'Line one<LF>Line two' is 'Line one Line two'
# (REQ-16). A PRIV frame's NUL bytes come out as the text '\x00'.
# Arguments:
#   $1 - Audio file path
# Outputs:
#   Tab-separated records to STDOUT, tags first, then the others:
#     T <name> <value>        - one per tag
#     D <seconds>             - the length, eg 212.48, if known
#     P <stream index> <codec> - the first cover picture (attached_pic)
#######################################
function audioProbe {
    ffprobe -v error -show_entries \
        format=duration:format_tags:stream=index,codec_name,codec_type:stream_tags:stream_disposition=attached_pic \
        -of compact "file:$1" < /dev/null 2> /dev/null | awk '
        ## In one pass, so an escaped backslash is never read as the
        ## start of another escape. ffprobe writes tabs as they are
        function decode(v,   out, c, i, n) {
            n = length(v)
            for (i = 1; i <= n; i++) {
                c = substr(v, i, 1)
                if (c == "\\" && i < n) {
                    c = substr(v, ++i, 1)
                    if (c == "n" || c == "r" || c == "t") c = " "
                    else if (c != "\\" && c != "|") c = "\\" c
                } else if (c == "\t") c = " "
                out = out c
            }
            return out
        }
        ## ffprobe writes a stream index, codec and type before its
        ## disposition and tags, so they are known by the time tags come
        function take(f,   eq, name, value) {
            eq = index(f, "=")
            if (eq < 2) return
            name = substr(f, 1, eq - 1)
            value = substr(f, eq + 1)
            if (name == "index") idx = value
            else if (name == "codec_name") codec = value
            else if (name == "codec_type") kind = value
            else if (name == "duration" && section == "format" && value ~ /^[0-9.]+$/) length_ = value
            else if (name == "disposition:attached_pic" && value == 1 && pic == "") pic = idx "\t" codec
            else if (substr(name, 1, 4) == "tag:" && length(name) > 4) {
                if (section == "format") print "T\t" substr(name, 5) "\t" decode(value)
                else if (kind == "audio") later[++nLater] = "T\t" substr(name, 5) "\t" decode(value)
            }
        }
        ## The first field names the section (format or stream). A field
        ## ending in an odd run of backslashes ended in an escaped "|",
        ## which split() cut at
        {
            n = split($0, part, "|")
            section = part[1]
            idx = codec = kind = ""
            field = ""
            for (i = 2; i <= n; i++) {
                field = field part[i]
                if (i < n && match(field, /\\+$/) && RLENGTH % 2) {
                    field = field "|"
                    continue
                }
                take(field)
                field = ""
            }
        }
        END {
            for (i = 1; i <= nLater; i++) print later[i]
            if (length_ != "") print "D\t" length_
            if (pic != "") print "P\t" pic
        }'
}

#######################################
# An audio file's metadata tags (audioProbe), as TAG-04 reads them.
# Arguments:
#   $1 - Audio file path
# Outputs:
#   One '<name><TAB><value>' line per tag to STDOUT
#######################################
function audioTags {
    audioProbe "$1" | awk '/^T\t/ { print substr($0, 3) }'
}

#######################################
# A track or disc number from a tag value (TAG-05): the digits it starts
# with, without leading zeros, eg 3 from '3/12' or '03'. The album's total
# after '/' is dropped.
# Arguments:
#   $1 - Tag value
#   $2 - Name of the variable to receive the number
# Returns:
#   0 if the value starts with a digit, 1 if not (eg a vinyl side's 'A1')
#######################################
function audioNumber {
    local _anN
    [[ "$1" =~ ^[[:space:]]*([0-9]+) ]] || return 1
    _anN="${BASH_REMATCH[1]}"
    while [[ "$_anN" == 0?* ]]; do
        _anN="${_anN#0}"
    done
    printf -v "$2" '%s' "$_anN"
}

#######################################
# A track number from a tag value (TAG-05), as audioNumber gives it but at
# least two digits, so tag folders sort in album order: '3/12' gives '03'.
# Arguments:
#   $1 - Tag value
#   $2 - Name of the variable to receive the track
# Returns:
#   0 if the value starts with a digit, 1 if not
#######################################
function audioTrack {
    local _atN
    audioNumber "$1" _atN || return 1
    (( ${#_atN} < 2 )) && _atN="0$_atN"
    printf -v "$2" '%s' "$_atN"
}

#######################################
# A year from a tag value (TAG-05): the four digits it starts with, eg 1989
# from '1989-10-10' or '2014-01-01T08:00:00Z'.
# Arguments:
#   $1 - Tag value
#   $2 - Name of the variable to receive the year
# Returns:
#   0 if the value starts with four digits, 1 if not
#######################################
function audioYear {
    [[ "$1" =~ ^[[:space:]]*([0-9]{4}) ]] || return 1
    printf -v "$2" '%s' "${BASH_REMATCH[1]}"
}

## Sources whose files are commercial (REQ-10), as audioStore names them:
## stores, and CD rips, a purchase too
declare -ga _silCommercialStores=(Amazon Bandcamp CD)

#######################################
# The source a tag marks its file as coming from (TAG-05's Source; REQ-10),
# a growing list. Markers are checked by their presence only; what they hold
# is never passed on, as Amazon's holds the purchase's transaction ID.
#   * Amazon: an ID3 PRIV frame owned by www.amazon.com (its UITS purchase
#     record), or a comment starting 'Amazon.com Song ID'
#   * Bandcamp: a comment holding a bandcamp.com address
#   * Free Music Archive: a comment holding freemusicarchive.org
#   * CD: a media tag (TMED in ID3, MEDIA elsewhere) starting CD, in any
#     case, as rippers and ALBUMFOLDER (AUD-04) write it. A store's marker
#     outranks it, wherever it comes in the file (audioSourceBetter)
# Arguments:
#   $1 - Tag name, as the file spells it
#   $2 - Tag value
#   $3 - Name of the variable to receive the source
# Returns:
#   0 if the tag is a source marker, 1 if not
#######################################
function audioStore {
    local _asS=""
    case "${1,,}" in
        id3v2_priv.www.amazon.com) _asS=Amazon ;;
        tmed | media) isCdMedia "$2" && _asS=CD ;;
        comment)
            if [[ "$2" == "Amazon.com Song ID"* ]]; then
                _asS=Amazon
            elif [[ "${2,,}" == *bandcamp.com* ]]; then
                _asS=Bandcamp
            elif [[ "${2,,}" == *freemusicarchive.org* ]]; then
                _asS="Free Music Archive"
            fi
            ;;
    esac
    [[ -n "$_asS" ]] || return 1
    printf -v "$3" '%s' "$_asS"
}

#######################################
# Test whether a media tag's value (TMED, MEDIA) says a CD (AUD-04): it
# starts 'CD', in any case, eg 'CD' or 'CD-R'.
# Arguments:
#   $1 - Tag value
# Returns:
#   0 if a CD, 1 if not
#######################################
function isCdMedia {
    [[ "${1,,}" =~ ^[[:space:]]*cd ]]
}

#######################################
# Copy a cover picture out of an audio file into a new temporary file, byte
# for byte. A picture neither JPEG nor PNG is made PNG.
# Arguments:
#   $1 - Audio file path
#   $2 - Stream index of the picture
#   $3 - Its codec name, as ffprobe gives it
#   $4 - Name of the variable to receive the temporary file's path, which
#        ends .jpg or .png
# Returns:
#   0 on success; 1 if the picture can't be copied, with nothing left behind
#######################################
function audioArtCopy {
    local _aacExt=png _aacTmp
    local -a _aacCodec=(-c:v png)
    case "$3" in
        mjpeg) _aacExt=jpg; _aacCodec=(-c:v copy) ;;
        png)   _aacCodec=(-c:v copy) ;;
    esac
    _aacTmp="$(silMktemp ".$_aacExt")" || return 1
    if ! ffmpeg -v error -nostdin -y -i "file:$1" -map "0:$2" "${_aacCodec[@]}" \
        -frames:v 1 -f image2 "file:$_aacTmp" < /dev/null 2> /dev/null || [[ ! -s "$_aacTmp" ]]; then
        rm -f -- "$_aacTmp"
        return 1
    fi
    printf -v "$4" '%s' "$_aacTmp"
}

#######################################
# Test whether a source marker found later in a file should replace the
# one found so far (TAG-05): the first marker wins, except that a store's
# outranks a CD's, so a store's download tagged CD is still the store's.
# Arguments:
#   $1 - The source found so far (empty if none)
#   $2 - The source just found
# Returns:
#   0 if the new one wins, 1 if not
#######################################
function audioSourceBetter {
    [[ -z "$1" || ( "$1" == CD && "$2" != CD ) ]]
}

#######################################
# Test whether audio is commercial (REQ-10): marked in its metadata as sold
# by a store (audioStore, _silCommercialStores).
# Arguments:
#   $1 - Audio file path
# Returns:
#   0 if commercial, 1 otherwise
#######################################
function isCommercialAudio {
    local name value store
    while IFS=$'\t' read -r name value; do
        audioStore "$name" "$value" store || continue
        [[ " ${_silCommercialStores[*]} " == *" $store "* ]] && return 0
    done < <(audioTags "$1")
    return 1
}

## A line naming commercial audio in images/.gitignore (REQ-10),
## /<xx>/<ID>.<suffix>: captures the folder, the file name and the ID
declare -g _silAudioIgnoreRe='^/([0-9a-f]{2})/(([0-9a-f]{40})\.[a-z0-9]+)$'

#######################################
# Path of the library's list of commercial audio kept out of git (REQ-10).
# Git reads a .gitignore in any folder, so this one sits in images/.
# Globals:
#   SIL_LIBRARY
# Outputs:
#   Path to STDOUT
#######################################
function audioIgnoreFile {
    printf '%s\n' "$SIL_LIBRARY/images/.gitignore"
}

#######################################
# The line in images/.gitignore for a stored audio file.
# Arguments:
#   $1 - Stored file name, <ID>.<suffix>
# Outputs:
#   The line to STDOUT, eg /f1/f1d2...ec15.mp3
#######################################
function audioIgnoreLine {
    printf '/%s/%s\n' "${1:0:2}" "$1"
}

#######################################
# List the entries of images/.gitignore: every line but comments and blank
# lines, malformed ones included.
# Outputs:
#   One line per entry to STDOUT
#######################################
function audioIgnoreEntries {
    local file
    file="$(audioIgnoreFile)"
    [[ -f "$file" ]] || return 0
    grep -v -e '^#' -e '^[[:space:]]*$' -- "$file" || true
}

#######################################
# Write images/.gitignore: its explanatory header, then the entries sorted
# by ID, each once (a git union merge may repeat them). With no entries
# the file is removed, as a library without commercial audio needs none.
# The library's .gitattributes is given the line merging it by union.
# Globals:
#   SIL_LIBRARY
# Inputs:
#   Entry lines on STDIN
# Outputs:
#   A note to STDERR the first time the library lists a file
# Returns:
#   0 on success, 1 if a file can't be written
#######################################
function audioIgnoreWrite {
    local file tmp had
    file="$(audioIgnoreFile)"
    had="$(audioIgnoreEntries | head -n 1)"
    tmp="$(silMktemp)" || return 1
    {
        printf '%s\n' "# SIL commercial audio, kept out of git - see REQ-10 in docs/requirements.md" \
            "# One line per stored audio file sold by a store or ripped from a CD, as its metadata says." \
            "# Written by sil; sil CHECK reports problems and sil REBUILD rewrites it"
        grep -v -e '^#' -e '^[[:space:]]*$' | LC_ALL=C sort -u
    } > "$tmp"
    if ! grep -q -v '^#' -- "$tmp"; then
        rm -f -- "$tmp" "$file"
        return 0
    fi
    ensureFileLine "$SIL_LIBRARY/.gitattributes" "images/.gitignore merge=union" || return 1
    if cmp -s -- "$tmp" "$file"; then
        rm -f -- "$tmp"
        return 0
    fi
    placeLibraryFile "$tmp" "$file" || return 1
    [[ -n "$had" ]] || msgNote "[i] Commercial audio is now kept out of git, listed in images/.gitignore (REQ-10)
    Git still shares a file it already tracks. If one was committed before
    it was listed, untrack it with: git rm --cached <file>"
    return 0
}

#######################################
# Keep a stored audio file out of git (REQ-10), if it is commercial. Called
# before the file is put in place, so it is never in the library unlisted.
# Arguments:
#   $1 - The audio file, as it will be stored
#   $2 - Its stored file name, <ID>.<suffix>
# Returns:
#   0 on success (listed, or not commercial), 1 if the list can't be written
#######################################
function audioIgnoreAdd {
    local line
    isCommercialAudio "$1" || return 0
    line="$(audioIgnoreLine "$2")"
    audioIgnoreEntries | grep -qxF -- "$line" && return 0
    { audioIgnoreEntries; printf '%s\n' "$line"; } | audioIgnoreWrite
}

#######################################
# Drop a file's line from images/.gitignore, once it is no longer stored or
# no longer commercial.
# Arguments:
#   $1 - Its hash or audio ID
# Returns:
#   0 on success (or nothing to drop), 1 if the list can't be written
#######################################
function audioIgnoreRemove {
    audioIgnoreEntries | grep -q -- "/$1\." || return 0
    audioIgnoreEntries | grep -v -- "/$1\." | audioIgnoreWrite
}

#######################################
# Find commercial audio missing from this copy of the library: named in
# images/.gitignore but not stored, as in a git clone, where git left it
# out (REQ-10).
# Globals:
#   SIL_LIBRARY, _silAudioIgnoreRe
# Arguments:
#   $1 - Name of an associative array to fill: audio ID -> file name
#######################################
function absentAudio {
    local -n _absent="$1"
    local _line
    while IFS= read -r _line; do
        [[ "$_line" =~ $_silAudioIgnoreRe ]] || continue
        [[ -f "$SIL_LIBRARY/images$_line" ]] || _absent["${BASH_REMATCH[3]}"]="${BASH_REMATCH[2]}"
    done < <(audioIgnoreEntries)
    return 0
}

#######################################
# Find the file names tag links point at, whether or not the file is there,
# in one pass over the tags.
# Globals:
#   SIL_LIBRARY
# Arguments:
#   $1 - Name of an associative array to fill: file name -> 1
#######################################
function linkedFileNames {
    local -n _linked="$1"
    local _name
    while IFS= read -r _name; do
        _linked["$_name"]=1
    done < <(find "$SIL_LIBRARY/tags" -type l -printf '%l\n' 2> /dev/null | sed 's|.*/||')
    return 0
}

#######################################
# Find absent commercial audio (absentAudio) that tag links still reach: a
# clone's share of files git left out, rather than lines left behind.
# Arguments:
#   $1 - Name of an associative array to fill: audio ID -> file name
#######################################
function linkedAbsentAudio {
    local -n _kept="$1"
    local _id
    local -A _all=() _links=()
    absentAudio _all
    (( ${#_all[@]} )) || return 0
    linkedFileNames _links
    for _id in "${!_all[@]}"; do
        [[ -n "${_links[${_all[$_id]}]:-}" ]] && _kept["$_id"]="${_all[$_id]}"
    done
    return 0
}

#######################################
# A regular expression (POSIX extended) matching a stored audio file's
# path or name, by its suffix.
# Globals:
#   _silAudioSuffixFormat
# Outputs:
#   The expression to STDOUT, eg .*\.(mp3|ogg)
#######################################
function audioFileRe {
    printf '.*\\.(%s)\n' "$(IFS='|'; printf '%s' "${!_silAudioSuffixFormat[*]}")"
}

#######################################
# List the stored audio files.
# Globals:
#   SIL_LIBRARY
# Outputs:
#   One path per line to STDOUT, sorted
#######################################
function listAudioFiles {
    find "$SIL_LIBRARY/images" -mindepth 2 -maxdepth 2 -type f -regextype posix-extended \
        -regex "$(audioFileRe)" | LC_ALL=C sort
}

#######################################
# Rewrite images/.gitignore from the stored audio (REBUILD, REQ-10): a line
# per commercial file, keeping those for absent audio that tag links still
# reach (linkedAbsentAudio).
# Outputs:
#   What changed, and problems, to STDERR
# Returns:
#   0 on success, 1 if the list can't be written
#######################################
function audioIgnoreRebuild {
    local f id before after
    local -A absent=()
    local -a lines=()
    linkedAbsentAudio absent
    for id in "${!absent[@]}"; do
        lines+=("$(audioIgnoreLine "${absent[$id]}")")
    done
    while IFS= read -r f; do
        msgStatus "  Checking audio for store markers: ${f#"$SIL_LIBRARY"/}"
        isCommercialAudio "$f" && lines+=("$(audioIgnoreLine "${f##*/}")")
    done < <(listAudioFiles)
    before="$(audioIgnoreEntries | LC_ALL=C sort -u)"
    (( ${#lines[@]} )) && after="$(printf '%s\n' "${lines[@]}" | LC_ALL=C sort -u)"
    ## Unchanged, already sorted, and merged by union if there is a list
    if [[ "$before" == "$after" && "$(audioIgnoreEntries)" == "$after" ]] && { [[ -z "$after" ]] \
        || grep -qxF "images/.gitignore merge=union" -- "$SIL_LIBRARY/.gitattributes" 2> /dev/null; }; then
        return 0
    fi
    if ! printf '%s\n' "$after" | audioIgnoreWrite; then
        msgWarn "[!] Could not write $(audioIgnoreFile)"
        return 1
    fi
    [[ "$before" == "$after" ]] \
        || msgInfo "  Commercial audio kept out of git: $(countOf "$(grep -c . <<< "$after")" file) listed in images/.gitignore"
    return 0
}
