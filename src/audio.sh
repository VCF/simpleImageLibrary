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
            -of csv=p=0 "file:$1" < /dev/null 2> /dev/null)" ]] || return 1
    fi
    codec="$(ffprobe -v error -select_streams a:0 -show_entries stream=codec_name \
        -of csv=p=0 "file:$1" < /dev/null 2> /dev/null)"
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
        tag="$(dd if="$1" bs=1 skip=$(( start + 4 + side )) count=4 status=none 2> /dev/null)"
        [[ "$tag" == Xing || "$tag" == Info ]] \
            || tag="$(dd if="$1" bs=1 skip=$(( start + 36 )) count=4 status=none 2> /dev/null)"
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
