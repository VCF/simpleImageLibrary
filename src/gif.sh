## Export stored images as animated GIF - see MAKEGIF in docs/parameters.md
## and REQ-15. GIF is the animation format most tools accept; exports are
## for passing to those tools, then discarding, so they are made outside
## the library's images and never checked against them

srcLib "params"
srcLib "index"
srcLib "replace"
srcLib "names"

## Frames shorter than this many seconds are merged by MAKEGIF. GIF times
## frames in hundredths of a second, and browsers show a frame given less
## than 0.02 seconds for 0.1, so eg a 60 fps video would play at a sixth of
## its speed
declare -g _silGifMinFrame=0.02

#######################################
# The folder MAKEGIF writes to (GIFFOLDER): an absolute path or one under
# the home folder as given, anything else inside the library.
# Globals:
#   SIL_GIFFOLDER, SIL_LIBRARY
# Outputs:
#   Absolute folder path to STDOUT, with no trailing /
#######################################
function gifFolder {
    local dir="${SIL_GIFFOLDER:-gifexport}"
    dir="${dir%/}"
    # shellcheck disable=SC2088  # Matching a literal, unexpanded '~'
    [[ "$dir" == "~" || "$dir" == "~/"* ]] && dir="$HOME${dir:1}"
    [[ "$dir" == /* ]] || dir="$SIL_LIBRARY/$dir"
    printf '%s\n' "$dir"
}

#######################################
# Keep a GIF folder inside the library out of git (REQ-10), by adding it
# to the library's .gitignore if it isn't there yet. Folders outside the
# library are left alone.
# Globals:
#   SIL_LIBRARY
# Arguments:
#   $1 - Absolute GIF folder path, as from gifFolder
# Returns:
#   0 on success or nothing to do, 1 if .gitignore can't be written
#######################################
function gifIgnore {
    local rel line ignore="$SIL_LIBRARY/.gitignore"
    rel="$(realpath -ms --relative-to="$SIL_LIBRARY" -- "$1")"
    [[ "$rel" == ..* || "$rel" == . ]] && return 0
    line="/$rel/"
    grep -qxF -- "$line" "$ignore" 2> /dev/null && return 0
    ensureFileLine "$ignore" "" \
        && ensureFileLine "$ignore" "# Animated GIFs exported by MAKEGIF (GIFFOLDER)" \
        && ensureFileLine "$ignore" "$line"
}

#######################################
# Encode an image or video as an animated GIF, keeping its frame times.
# ffmpeg chooses one palette for the whole animation from every frame
# (palettegen), and dithers colors outside it (paletteuse), which gives far
# better color than its fixed default palette. Frames shorter than
# _silGifMinFrame are merged to 50 per second. ffmpeg can't decode
# animated WebP, so ImageMagick converts those, with a palette per frame;
# WebP times frames in hundredths of a second, as GIF does, so they are
# kept exactly. Transparency is kept where the source has it, as on or
# off; sound is dropped.
# Globals:
#   _silGifMinFrame
# Arguments:
#   $1 - Source path
#   $2 - Its format, as from imageFormat
#   $3 - Output GIF path
# Outputs:
#   The converter's errors to STDOUT, when it fails
# Returns:
#   0 on success, 1 otherwise
#######################################
function encodeGif {
    local src="$1" format="$2" out="$3" vf=""
    if [[ "$format" == WEBP ]]; then
        convert "$src" -coalesce "gif:$out" 2>&1 && [[ -s "$out" ]]
        return
    fi
    if frameDurations "$src" "$format" \
        | awk -v m="$_silGifMinFrame" '$1 > 0 && $1 < m { found = 1 } END { exit !found }'; then
        vf="fps=50,"
    fi
    ## V (not v) skips cover art, which containers store as a video stream
    ffmpeg -v error -y -i "file:$src" -map 0:V:0 -an -fps_mode passthrough \
        -vf "${vf}split[a][b];[a]palettegen=stats_mode=full[p];[b][p]paletteuse=dither=sierra2_4a" \
        -loop 0 -f gif "file:$out" 2>&1 < /dev/null && [[ -s "$out" ]]
}

#######################################
# Describe how an export's size compares with its source, eg
# '8.7x larger than AVIF'.
# Arguments:
#   $1 - Export size, in bytes
#   $2 - Source size, in bytes
#   $3 - Source format, eg AVIF
# Outputs:
#   Description to STDOUT
#######################################
function gifSizeText {
    awk -v o="$1" -v s="$2" -v f="$3" 'BEGIN {
        r = (s > 0 ? o / s : 1)
        if (r >= 1) printf "%.1fx larger than %s\n", r, f
        else printf "%.1fx the size of %s\n", r, f
    }'
}

#######################################
# Report how closely an export matches its source, by the fingerprint bits
# that differ (REQ-05). Exports are used and discarded, so a poor match is
# only warned of, beyond THRESHOLD, and never stops the export.
# Globals:
#   SIL_THRESHOLD
# Arguments:
#   $1 - Source path
#   $2 - Export path
# Outputs:
#   The comparison, or a warning, to STDERR
#######################################
function gifSimilarity {
    local fpSrc fpOut bits pct
    msgStatus "  Comparing the GIF with its source"
    if ! fpSrc="$(imageFingerprint "$1")" || ! fpOut="$(imageFingerprint "$2")" \
        || ! bits="$(fingerprintDistance "$fpSrc" "$fpOut")"; then
        msgWarn "[!] The GIF could not be fingerprinted, to compare it with its source"
        return 0
    fi
    pct="$(awk -v b="$bits" 'BEGIN { printf "%.1f", 100 * (256 - b) / 256 }')"
    if fingerprintsMatch "$fpSrc" "$fpOut" "${SIL_THRESHOLD:-90}"; then
        msgInfo "    Fingerprint: $pct% similar to its source ($bits of 256 bits differ)"
    else
        msgWarn "[!] Fingerprint: only $pct% similar to its source ($bits of 256 bits differ),
    below THRESHOLD ${SIL_THRESHOLD:-90}%. Kept, but check the GIF looks right"
    fi
}

#######################################
# Export a stored image as an animated GIF (MAKEGIF), in the GIF folder
# (GIFFOLDER). It is named as the image's tag links are (REQ-16): its
# name, numbered if shared, or its full hash if it has none. A GIF is
# copied as it is; anything else is converted (encodeGif), a still image
# giving a one-frame GIF. An earlier export of the same file name is
# replaced. Reports the file (with the hash, if named), its size against
# the source, and how well its fingerprint matches. Audio is refused, as
# there is nothing to show (REQ-15).
# Globals:
#   SIL_LIBRARY, SIL_GIFFOLDER, SIL_THRESHOLD
# Arguments:
#   $1 - The image's hash, or its first characters
# Outputs:
#   Progress and outcome to STDERR
# Returns:
#   0 on success, 1 otherwise; halts (msgError) if ffmpeg is missing
#######################################
function makeGif {
    local src dir format hash out tmp err srcBytes outBytes shown file which=""
    findStoredPrefix "$1" src || return 1
    if isAudioFile "$src"; then
        msgWarn "[!] MAKEGIF: ${src##*/} is audio, which has nothing to show as a GIF"
        return 1
    fi
    dir="$(gifFolder)"
    format="$(imageFormat "$src")"
    hash="${src##*/}"
    hash="${hash%%.*}"
    nameLinkFor "$hash.gif" file
    [[ "$file" == "$hash.gif" ]] || which="${hash:0:12}; "
    out="$dir/$file"
    shown="$(realpath -ms --relative-to="$SIL_LIBRARY" -- "$out")"
    [[ "$shown" == ..* ]] && shown="$out"

    if ! mkdir -p -- "$dir" 2> /dev/null; then
        msgWarn "[!] Could not make the GIF folder (GIFFOLDER): $dir"
        return 1
    fi
    gifIgnore "$dir" || msgWarn "[!] Could not add the GIF folder to $SIL_LIBRARY/.gitignore"
    tmp="$(silMktemp .gif)" || return 1

    if [[ "$format" == GIF ]]; then
        if ! cp -- "$src" "$tmp" || ! placeLibraryFile "$tmp" "$out"; then
            rm -f -- "$tmp"
            msgWarn "[!] Could not copy the GIF to $out"
            return 1
        fi
        msgInfo "  [MAKEGIF] $shown (${which}a copy; already a GIF)"
        return 0
    fi

    requireTool ffmpeg ffmpeg "make GIFs (MAKEGIF parameter)"
    isVideoFormat "$format" && hasAudio "$src" && msgInfo "    Video has sound, which GIF can't keep"
    msgStatus "  Converting $(humanSize "$(stat -c %s -- "$src")") $format to GIF"
    if ! err="$(encodeGif "$src" "$format" "$tmp")" || ! placeLibraryFile "$tmp" "$out"; then
        rm -f -- "$tmp"
        msgWarn "[!] Could not convert ${hash:0:12} ($format) to GIF${err:+
    $err}"
        return 1
    fi
    srcBytes="$(stat -c %s -- "$src")"
    outBytes="$(stat -c %s -- "$out")"
    msgInfo "  [MAKEGIF] $shown ($which$(gifSizeText "$outBytes" "$srcBytes" "$format"))"
    gifSimilarity "$src" "$out"
}
