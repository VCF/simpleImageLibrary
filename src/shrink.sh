## Reduce image dimensions and file size - see MAXEDGE, SHRINK, MAXVIDEDGE
## and SHRINKVID in docs/parameters.md

srcLib "image"

## Set when shrinking is rejected (SHRINKFAIL): why, for the outcome
declare -g _silShrinkFailDetail=""

## Set with a failed check (verifyShrunk, refetchMatches): the parameters
## to change for the image to pass, space separated, for the reload advice
## (UI-04). Taken, and cleared, by reportOutcome
declare -g _silFailHints=""

## Set by resizeForQuality: how SHRINKMINQUAL resized the image, for
## _silShrinkNote. Empty when it was not resized
declare -g _silShrinkResize=""

## Set by shrinkImage: how MAXEDGE or MAXVIDEDGE resized the file, eg
## 'resized 4000x3000 -> 1920x1440'. Empty when it was not resized
declare -g _silEdgeResize=""

## Set by shrinkImage: what resizing and shrinking did, or why the image
## was left as is, for the outcome line. Empty when both are off
declare -g _silShrinkNote=""

## AV1 quality (crf, lower is better) for each SHRINKVID level. Measured
## on seven sample animations (19 KB - 100 MB), the AVIF was 4-60% of the
## original GIF at HIGH, 2-45% at MEDIUM and 1-30% at LOW. Even LOW kept
## very good fidelity to the original
declare -gA _silShrinkVidCrf=(
    [HIGH]=20
    [MEDIUM]=30
    [LOW]=40
)

## Set by probeVideo: what the encoders need to know of a video, by
## ffprobe's names (eg pix_fmt). Empty for GIF and WebP animations
declare -gA _silVideo=()

#######################################
# Re-encode an image as JPEG of about SIL_SHRINK bytes, then check the
# result saves enough and still matches. Helper for shrinkImage, which
# handles cleanup.
# Globals:
#   SIL_SHRINK, SIL_SHRINKMINSAVE, SIL_SHRINKMINPSNR; sets _silShrinkResize
# Arguments:
#   $1 - Original image path
#   $2 - Reference path: the original, or a path at which to write a
#        flattened copy (FLATTEN). The result is verified against this,
#        since flattening is an intended change
#   $3 - Output path for the shrunk JPEG
#   $4 - File size to measure the saving from, in bytes: the original's, or
#        that of the resized copy it would replace (MAXEDGE)
# Outputs:
#   Warnings to STDERR
# Returns:
#   0 if the shrunk JPEG should be kept; 1 to keep the original instead;
#   2 if the shrunk JPEG failed its check (see _silShrinkFailDetail), so
#   the image should not be added
#######################################
function encodeShrunk {
    local src="$1" ref="$2" out="$3" srcBytes="$4"
    local errTxt
    if [[ "$ref" != "$src" ]]; then
        msgStatus "  Flattening transparency onto white"
        if ! errTxt="$(convert "$(magickInput "$src")[0]" -background white -flatten "$ref" 2>&1)"; then
            msgWarn "[!] ImageMagick could not flatten the image, keeping original
    $errTxt"
            return 1
        fi
    fi

    msgStatus "  Shrinking $(humanSize "$srcBytes") to JPEG"
    if ! errTxt="$(convert "${ref}[0]" -define "jpeg:extent=$SIL_SHRINK" "$out" 2>&1)" \
        || [[ ! -s "$out" ]]; then
        msgWarn "[!] ImageMagick could not shrink the image, keeping original
    $errTxt"
        return 1
    fi
    _silShrinkResize=""
    resizeForQuality "$ref" "$out"

    verifyShrunk "$ref" "$out" "$srcBytes" SHRINK || return
    _silShrinkNote+="$_silShrinkResize"
    [[ "$ref" != "$src" ]] && _silShrinkNote+=", flattened onto white"
    return 0
}

#######################################
# If fitting SHRINK forced the JPEG quality under SHRINKMINQUAL, re-encode
# at a lower resolution, the highest found at which SHRINK can be met at
# that quality. Each step estimates the scale from the file
# size at SHRINKMINQUAL, as it roughly follows pixel count, and is at
# least a 10% reduction, so the search ends. Downscaling packs detail
# more densely, so the estimate tends to be optimistic and may take a
# few steps. Helper for encodeShrunk.
# Globals:
#   SIL_SHRINK, SIL_SHRINKMINQUAL; sets _silShrinkResize
# Arguments:
#   $1 - Reference image to encode from
#   $2 - The JPEG encoded at full resolution; replaced if resized
# Outputs:
#   Warnings to STDERR
# Returns:
#   0; on any failure the full resolution JPEG is left as is
#######################################
function resizeForQuality {
    local ref="$1" out="$2"
    local minQ="${SIL_SHRINKMINQUAL:-0}" q w h
    (( minQ > 0 )) || return 0
    q="$(identify -format '%Q' "$out" 2> /dev/null)" || return 0
    [[ "$q" =~ ^[0-9]+$ ]] && (( q < minQ )) || return 0
    read -r w h <<< "$(identify -format '%w %h' "${ref}[0]" 2> /dev/null)"
    [[ "$w" =~ ^[0-9]+$ && "$h" =~ ^[0-9]+$ ]] || return 0
    msgStatus "  JPEG quality $q is under SHRINKMINQUAL $minQ: reducing resolution"

    local probe scale=1 geom="${w}x${h}" bytes errTxt
    probe="$(silMktemp .jpg)" || return 0
    while :; do
        if ! convert "${ref}[0]" -resize "$geom" -quality "$minQ" "$probe" 2> /dev/null; then
            msgWarn "[!] ImageMagick could not resize the image; keeping JPEG quality $q"
            break
        fi
        bytes="$(stat -c %s -- "$probe")"
        if (( bytes <= SIL_SHRINK )); then
            if errTxt="$(convert "${ref}[0]" -resize "$geom" \
                -define "jpeg:extent=$SIL_SHRINK" "$probe" 2>&1)" && [[ -s "$probe" ]]; then
                mv -f -- "$probe" "$out"
                q="$(identify -format '%Q' "$out" 2> /dev/null)"
                _silShrinkResize=", resized ${w}x${h} -> $(identify -format '%wx%h' "$out") (quality $q)"
            else
                msgWarn "[!] ImageMagick could not shrink the resized image; keeping JPEG quality $q
    $errTxt"
            fi
            break
        fi
        scale="$(awk -v s="$scale" -v t="$SIL_SHRINK" -v b="$bytes" \
            'BEGIN { f = 0.95 * sqrt(t / b); if (f > 0.9) f = 0.9; print s * f }')"
        geom="$(awk -v s="$scale" -v w="$w" -v h="$h" \
            'BEGIN { printf "%dx%d", w * s + 0.5, h * s + 0.5 }')"
        if [[ "$geom" =~ ^([0-9]+)x([0-9]+)$ ]] \
            && (( BASH_REMATCH[1] < 16 || BASH_REMATCH[2] < 16 )); then
            msgWarn "[!] SHRINK can't be met at SHRINKMINQUAL $minQ above 16 pixels; keeping JPEG quality $q"
            break
        fi
    done
    rm -f -- "$probe"
    return 0
}

#######################################
# Check a shrunk copy saves at least SHRINKMINSAVE, and that its PSNR
# against its reference (imagePsnr) is at least SHRINKMINPSNR, or for
# an animation SHRINKVIDPSNR. An animation resized to MAXVIDEDGE need not
# save anything, as that limit is strict. Animations need a lower bar: AV1 smooths
# away GIF dithering and grain, which looks clean but costs PSNR.
# Globals:
#   SIL_SHRINK, SIL_SHRINKVID, SIL_SHRINKMINSAVE, SIL_SHRINKMINPSNR,
#   SIL_SHRINKVIDPSNR, SIL_SHRINKMINQUAL, SIL_MAXEDGE, SIL_MAXVIDEDGE,
#   _silShrinkResize, _silEdgeResize; sets _silShrinkNote, _silShrinkFailDetail,
#   _silFailHints
# Arguments:
#   $1 - Reference image the shrunk copy should match
#   $2 - Shrunk copy
#   $3 - File size of the original, in bytes
#   $4 - Parameter that controls this shrink (SHRINK or SHRINKVID), for
#        advice when the check fails
# Returns:
#   0 if the shrunk copy should be kept; 1 to keep the original instead;
#   2 if the shrunk copy failed its check (see _silShrinkFailDetail, which
#   gives the settings involved and what was measured, UI-04)
#######################################
function verifyShrunk {
    local ref="$1" out="$2" srcBytes="$3" param="$4"
    local outBytes saved psnr="" psnrNote="" seen q target
    local psnrParam=SHRINKMINPSNR minPsnr
    [[ "$param" == SHRINKVID ]] && psnrParam=SHRINKVIDPSNR
    minPsnr="SIL_$psnrParam"
    minPsnr="${!minPsnr:-0}"
    outBytes="$(stat -c %s -- "$out")"
    saved=$(( 100 * (srcBytes - outBytes) / srcBytes ))
    if (( saved < ${SIL_SHRINKMINSAVE:-25} )) \
        && [[ "$param" != SHRINKVID || -z "$_silEdgeResize" ]]; then
        _silShrinkNote="As is (saves only ${saved}% < SHRINKMINSAVE ${SIL_SHRINKMINSAVE:-25}%)"
        return 1
    fi
    if [[ "$minPsnr" != 0 ]]; then
        msgStatus "  Checking the shrunk copy against the original"
        if ! psnr="$(imagePsnr "$ref" "$out")"; then
            _silShrinkFailDetail="Shrunk copy could not be compared with the original"
            return 2
        fi
        if [[ "$psnr" == identical ]]; then
            psnrNote=", identical"
        elif awk -v p="$psnr" -v m="$minPsnr" 'BEGIN { exit !(p < m) }'; then
            ## Three lines (UI-04): what failed, what was measured, and the
            ## settings involved
            seen="$(humanSize "$srcBytes") -> $(humanSize "$outBytes")"
            if [[ "$param" == SHRINKVID ]]; then
                seen+=" AVIF"
                target="SHRINKVID=$SIL_SHRINKVID"
                _silFailHints="SHRINKVIDPSNR"
                [[ "$SIL_SHRINKVID" != HIGH ]] && _silFailHints+=" SHRINKVID"
                if [[ -n "$_silEdgeResize" ]]; then
                    seen="$_silEdgeResize, $seen"
                    target+="   MAXVIDEDGE=$SIL_MAXVIDEDGE"
                fi
            else
                if [[ -n "$_silShrinkResize" ]]; then
                    seen+="$_silShrinkResize"
                elif q="$(identify -format '%Q' "$out" 2> /dev/null)"; then
                    seen+=", JPEG quality $q"
                fi
                target="$(humanSize "$SIL_SHRINK")"
                target="${target/.0 / }"
                target="SHRINK=${target// /}"
                _silFailHints="SHRINK SHRINKMINPSNR"
                if (( ${SIL_SHRINKMINQUAL:-0} > 0 )); then
                    target+="   SHRINKMINQUAL=$SIL_SHRINKMINQUAL"
                    _silFailHints+=" SHRINKMINQUAL"
                fi
                if [[ -n "$_silEdgeResize" ]]; then
                    seen="$_silEdgeResize, $seen"
                    target+="   MAXEDGE=$SIL_MAXEDGE"
                fi
            fi
            printf -v _silShrinkFailDetail '%s\n%s\n%s' \
                "PSNR $psnr dB <- below $psnrParam" "$seen" "$psnrParam=$minPsnr   $target"
            return 2
        else
            psnrNote=", PSNR $psnr dB"
        fi
    fi

    _silShrinkNote="$(humanSize "$srcBytes") -> $(humanSize "$outBytes")"
    [[ "$param" == SHRINKVID ]] && _silShrinkNote+=" AVIF"
    ## A resized animation may be a larger file than its original
    if (( saved >= 0 )); then
        _silShrinkNote+=" (saved ${saved}%${psnrNote})"
    elif [[ -n "$psnrNote" ]]; then
        _silShrinkNote+=" (${psnrNote#, })"
    fi
}

#######################################
# Read what the encoders need to know of a video, in one ffprobe call: its
# codec, pixel format, Dolby Vision profile and whether a WebM has
# transparency.
# Globals:
#   Sets _silVideo
# Arguments:
#   $1 - Video path
#######################################
function probeVideo {
    local key value
    _silVideo=()
    while IFS='=' read -r key value; do
        [[ -n "$key" ]] && _silVideo[${key,,}]="$value"
    done < <(ffprobe -v error -select_streams V:0 -show_entries \
        stream=codec_name,pix_fmt:stream_side_data=dv_profile,dv_bl_signal_compatibility_id:stream_tags=alpha_mode \
        -of default=nw=1 "file:$1" < /dev/null 2> /dev/null)
}

#######################################
# Test whether the video last read by probeVideo has more than 8 bits per
# color, as HDR video does.
# Globals:
#   _silVideo
# Returns:
#   0 if it has, 1 otherwise
#######################################
function videoIsDeep {
    [[ "${_silVideo[pix_fmt]:-}" =~ (9|1[0-6])(le|be)$ ]]
}

#######################################
# Test whether the video last read by probeVideo has transparency. ffprobe
# gives it as part of the pixel format, except in WebM, which has a tag.
# Globals:
#   _silVideo
# Returns:
#   0 if it has, 1 otherwise
#######################################
function videoHasAlpha {
    [[ "${_silVideo[tag:alpha_mode]:-}" == 1 \
        || "${_silVideo[pix_fmt]:-}" =~ ^(yuva|gbrap|rgba|argb|bgra|abgr|ya[0-9]|ayuv|vuya) ]]
}

#######################################
# The ffmpeg filter scaling frames down to MAXVIDEDGE along their longest
# edge. Both dimensions come out even, as the encoders need. It would
# enlarge smaller frames, so is only for a file over the limit.
# Globals:
#   SIL_MAXVIDEDGE
# Outputs:
#   The filter to STDOUT
#######################################
function edgeScaleVf {
    printf 'scale=%d:%d:force_original_aspect_ratio=decrease:force_divisible_by=2:flags=lanczos\n' \
        "$SIL_MAXVIDEDGE" "$SIL_MAXVIDEDGE"
}

#######################################
# Record how an animation was resized, for the outcome. A phone's video is
# often stored on its side with a note to turn it, which ffmpeg does as it
# encodes, so the original's dimensions are given the same way up.
# Globals:
#   Sets _silEdgeResize
# Arguments:
#   $1 - Dimensions of the original, eg 1920x1080
#   $2 - Resized copy
#######################################
function noteVideoResize {
    local from="$1" to
    to="$(imageDimensions "$2")"
    if (( (${from%x*} - ${from#*x}) * (${to%x*} - ${to#*x}) < 0 )); then
        from="${from#*x}x${from%x*}"
    fi
    _silEdgeResize="resized $from -> $to"
}

#######################################
# Re-encode an animated GIF or WebP, or a video, as animated AVIF (AV1),
# at the SHRINKVID quality level, then check the result with
# verifyShrunk. Frames are placed on white, as AVIF is written without
# transparency, and any sound is dropped. A video of more than 8 bits per
# color, eg HDR, becomes a 10-bit AVIF and keeps its color labels; placing
# on white works in 8-bit RGB, so is skipped unless it has transparency.
# Helper for shrinkAnimation, which handles cleanup.
# Globals:
#   SIL_SHRINKVID, SIL_SHRINKVIDPSNR, _silShrinkVidCrf, _silFlattenVf,
#   _silVideo
# Arguments:
#   $1 - Original animation path
#   $2 - Its format: GIF, WEBP or a video format (eg MP4)
#   $3 - Output path for the AVIF
#   $4 - File size of the original, in bytes
#   $5 - Dimensions of the original if it is over MAXVIDEDGE, so is to be
#        scaled down too; otherwise empty
# Outputs:
#   Warnings to STDERR
# Returns:
#   As verifyShrunk: 0 keep the AVIF, 1 keep the original, 2 the AVIF
#   failed its check
#######################################
function encodeAnimation {
    local src="$1" format="$2" out="$3" srcBytes="$4" overDims="$5"
    local durations frames="" errTxt rc=0 vf="$_silFlattenVf," pixFmt=yuv420p
    local -a input
    durations="$(frameDurations "$src" "$format")"

    if [[ "$format" == WEBP ]]; then
        msgStatus "  Extracting animation frames"
        ## ffmpeg can't decode animated WebP: ImageMagick writes the frames,
        ## and an ffconcat list gives ffmpeg each frame's duration. A frame
        ## rate of 100 keeps WebP's centisecond times exact. ffmpeg gives
        ## the last listed frame 0.01 seconds whatever its duration, so the
        ## last frame is listed twice: the AVIF gains an unseen 0.01 second
        ## frame at its end. Frames are named relative to the list, so
        ## nothing in the library's path needs escaping for ffmpeg
        if ! frames="$(mktemp -d --tmpdir="$(silTempDir)" sil.XXXXXX)" \
            || ! convert "$src" -coalesce "$frames/f%05d.png" 2> /dev/null; then
            [[ -n "$frames" ]] && rm -rf -- "$frames"
            msgWarn "[!] ImageMagick could not read the animation frames, keeping original"
            return 1
        fi
        awk 'BEGIN { print "ffconcat version 1.0" }
            { printf "file f%05d.png\noption framerate 100\nduration %s\n", NR - 1, $1 }
            END { printf "file f%05d.png\noption framerate 100\n", NR - 1 }' \
            <<< "$durations" > "$frames/list.txt"
        input=(-f concat -safe 0 -i "file:$frames/list.txt")
    else
        input=(-i "file:$src")
    fi
    ## V (not v) skips cover art, which containers store as a video stream
    input+=(-map 0:V:0 -an)
    if videoIsDeep && ! videoHasAlpha; then
        vf=""
        pixFmt=yuv420p10le
    fi
    [[ -n "$overDims" ]] && vf+="$(edgeScaleVf),"

    msgStatus "  Shrinking $(humanSize "$srcBytes") animation to AVIF (SHRINKVID=$SIL_SHRINKVID)"
    errTxt="$(ffmpeg -v error -y "${input[@]}" -fps_mode passthrough \
        -vf "${vf}pad=ceil(iw/2)*2:ceil(ih/2)*2" \
        -c:v libaom-av1 -crf "${_silShrinkVidCrf[$SIL_SHRINKVID]}" -b:v 0 \
        -cpu-used 6 -row-mt 1 -pix_fmt "$pixFmt" -loop 0 \
        -f avif "file:$out" 2>&1 < /dev/null)" || rc=$?
    [[ -n "$frames" ]] && rm -rf -- "$frames"
    if (( rc )) || [[ ! -s "$out" ]]; then
        msgWarn "[!] ffmpeg could not shrink the animation, keeping original
    $errTxt"
        return 1
    fi

    [[ -n "$overDims" ]] && noteVideoResize "$overDims" "$out"
    verifyShrunk "$src" "$out" "$srcBytes" SHRINKVID
}

#######################################
# Read a video's HDR10 metadata (the display it was mastered on, and its
# peak brightness) as libx265 options, as ffmpeg doesn't pass it on.
# x265 counts color coordinates in 1/50000 and brightness in 1/10000 cd/m2.
# Arguments:
#   $1 - Video path
# Outputs:
#   Options to STDOUT, each preceded by a colon; nothing if it has none
#######################################
function hdr10Params {
    ffprobe -v error -select_streams V:0 -read_intervals '%+#1' \
        -show_entries frame=pts:frame_side_data:stream=index:stream_side_data \
        -of default=nw=1 "file:$1" < /dev/null 2> /dev/null \
        | awk -F= '
            function units(key, per,   n) {
                split(v[key], n, "/")
                return sprintf("%d", n[1] / (n[2] ? n[2] : 1) * per + 0.5)
            }
            function xy(key) { return "(" units(key "_x", 50000) "," units(key "_y", 50000) ")" }
            !($1 in v) { v[$1] = $2 }
            END {
                if ("red_x" in v && "white_point_x" in v && "max_luminance" in v)
                    printf ":master-display=G%sB%sR%sWP%sL(%s,%s)", xy("green"), xy("blue"), \
                        xy("red"), xy("white_point"), units("max_luminance", 10000), \
                        units("min_luminance", 10000)
                if ("max_content" in v)
                    printf ":max-cll=%d,%d", v["max_content"], v["max_average"]
            }'
}

#######################################
# Scale a video down to MAXVIDEDGE pixels along its longest edge, in its
# own container, with its sound copied and each frame's timing kept. WebM
# is encoded as VP9, with any transparency; MP4 and MOV as H.264, or HEVC
# if they have more than 8 bits per color, eg HDR, as few players decode
# such H.264. Bit depth and color labels are kept by ffmpeg.
# Helper for shrinkAnimation, which handles cleanup.
# Globals:
#   SIL_MAXVIDEDGE, _silVideo
# Arguments:
#   $1 - Video path
#   $2 - Its format: MP4, MOV or WEBM
#   $3 - Output path, with the suffix of that format
#   $4 - Dimensions of the original
# Outputs:
#   A warning to STDERR on failure
# Returns:
#   As verifyResized: 0 keep the copy, 2 it failed its check; or 1 if it
#   could not be resized, so to keep the original
#######################################
function resizeVideo {
    local src="$1" format="$2" out="$3" dims="$4" errTxt
    local -a decoder=() encoder
    if [[ "$format" == WEBM ]]; then
        encoder=(-c:v libvpx-vp9 -crf 24 -b:v 0 -deadline good -cpu-used 1 -row-mt 1)
        ## ffmpeg's own VP8 and VP9 decoders ignore transparency
        if videoHasAlpha; then
            decoder=(-c:v libvpx-vp9)
            [[ "${_silVideo[codec_name]:-}" == vp8 ]] && decoder=(-c:v libvpx)
        fi
    elif videoIsDeep; then
        ## Apple players need the hvc1 tag
        encoder=(-c:v libx265 -preset slow -crf 18 -tag:v hvc1
            -x265-params "log-level=error$(hdr10Params "$src")" -movflags +faststart)
    else
        encoder=(-c:v libx264 -preset slow -crf 18 -movflags +faststart)
    fi

    msgStatus "  Resizing $dims video to at most $SIL_MAXVIDEDGE pixels"
    ## The input's time base keeps uneven frame times exact. Without
    ## bitexact a WebM holds a random ID, so the same video downloaded twice
    ## (REFETCH) would be stored as two different files
    if ! errTxt="$(ffmpeg -v error -y "${decoder[@]}" -i "file:$src" \
        -map 0:V:0 -map '0:a?' -c:a copy -fps_mode passthrough -enc_time_base -1 \
        -vf "$(edgeScaleVf)" "${encoder[@]}" -fflags +bitexact "file:$out" 2>&1 < /dev/null)" \
        || [[ ! -s "$out" ]]; then
        msgWarn "[!] The video could not be resized to MAXVIDEDGE, keeping its full dimensions
    $errTxt"
        return 1
    fi
    noteVideoResize "$dims" "$out"
    verifyResized "$src" "$out" SHRINKVIDPSNR MAXVIDEDGE
}

#######################################
# Resize and shrink an animation or video, as set. With SHRINKVID, an
# animated GIF or WebP, or a video, is re-encoded as animated AVIF, scaled
# down in the same encoding if over MAXVIDEDGE; transparency and sound are
# lost, with a note. Without it, a video over MAXVIDEDGE is resized in its
# own format. Other animations, eg already AVIF, are left unchanged.
# Globals:
#   SIL_SHRINKVID, SIL_MAXVIDEDGE, _silVideo; sets _silShrinkNote,
#   _silShrinkFailDetail
# Arguments:
#   $1 - Animation path
#   $2 - Name of the variable to receive the path to keep, as for
#        shrinkImage
# Outputs:
#   Warnings to STDERR
# Returns:
#   As shrinkImage; halts (msgError) if ffmpeg is missing
#######################################
function shrinkAnimation {
    local _src="$1" _resultVar="$2" _edge="${SIL_MAXVIDEDGE:-0}"
    local _format _dims="" _over="" _toAvif=""
    [[ "${SIL_SHRINKVID:-OFF}" != OFF ]] && _toAvif=1
    _format="$(imageFormat "$_src")"
    if (( _edge > 0 )); then
        requireTool ffmpeg ffmpeg "resize animations and videos (MAXVIDEDGE parameter)"
        _dims="$(imageDimensions "$_src")" || _dims=""
        if [[ -n "$_dims" ]] && (( ${_dims%x*} > _edge || ${_dims#*x} > _edge )); then
            _over="; $_dims is over MAXVIDEDGE $_edge"
        else
            _dims=""
        fi
    fi

    _silVideo=()
    if isVideoFormat "$_format"; then
        if [[ -z "$_toAvif" && -z "$_over" ]]; then
            _silShrinkNote="As is (animated; SHRINKVID is off)"
            return 0
        fi
    elif [[ -z "$_toAvif" ]]; then
        _silShrinkNote="As is (animated; SHRINKVID is off$_over)"
        return 0
    elif [[ "$_format" != GIF && "$_format" != WEBP ]]; then
        _silShrinkNote="As is (animated $_format$_over)"
        return 0
    fi
    requireTool ffmpeg ffmpeg "shrink animations (SHRINKVID parameter)"

    if isVideoFormat "$_format"; then
        probeVideo "$_src"
        if [[ -n "${_silVideo[dv_profile]:-}" ]]; then
            ## Such video (eg profile 5) has colors only Dolby Vision
            ## players can read, which any other encoding would get wrong
            if [[ "${_silVideo[dv_bl_signal_compatibility_id]:-0}" == 0 ]]; then
                msgWarn "[!] Dolby Vision video with no standard picture beneath it, which SIL can't convert: keeping it as it is"
                _silShrinkNote="As is (Dolby Vision only$_over)"
                return 0
            fi
            msgNote "[i] Video has Dolby Vision, which will be lost: keeping the standard picture beneath it"
        fi
        if [[ -z "$_toAvif" && "$_format" != WEBM ]] && videoHasAlpha; then
            _silShrinkNote="As is (transparent $_format, which SIL can't write$_over)"
            return 0
        fi
    fi

    local _out _rc=0 _suffix=avif
    [[ -z "$_toAvif" ]] && _suffix="$(formatSuffix "$_format")"
    _out="$(silMktemp ".$_suffix")" || return 0
    _silShrinkFailDetail=""
    if [[ -n "$_toAvif" ]]; then
        if hasTransparency "$_src"; then
            msgNote "[i] Animation has transparency, which AVIF will lose: placing it on white"
        fi
        if isVideoFormat "$_format" && hasAudio "$_src"; then
            msgNote "[i] Video has sound, which AVIF will lose"
        fi
        encodeAnimation "$_src" "$_format" "$_out" "$(stat -c %s -- "$_src")" "$_dims" || _rc=$?
        if (( _rc == 0 )) && [[ -n "$_silEdgeResize" ]]; then
            _silShrinkNote="$_silEdgeResize, $_silShrinkNote"
        fi
    else
        resizeVideo "$_src" "$_format" "$_out" "$_dims" || _rc=$?
    fi
    if (( _rc == 0 )); then
        printf -v "$_resultVar" '%s' "$_out"
    else
        rm -f -- "$_out"
    fi
    (( _rc == 2 )) && return 2
    return 0
}

#######################################
# Scale a still image down to MAXEDGE pixels along its longest edge, in
# its own format, keeping any transparency. JPEG is encoded at the quality
# ImageMagick estimates for the original, which it reuses by itself, as it
# does for lossless WebP; lossy WebP doesn't record one, so gets 90.
# ImageMagick can't write AVIF in Ubuntu's repositories (it silently makes
# a PNG instead), so ffmpeg does, or an AVIF with transparency becomes a
# PNG. Helper for shrinkImage.
# Globals:
#   SIL_MAXEDGE
# Arguments:
#   $1 - Image path
#   $2 - Its format, as from imageFormat
#   $3 - Name of the variable to receive the copy's path, a temporary file
# Outputs:
#   A warning to STDERR on failure
# Returns:
#   0 on success, 1 if it could not be resized, leaving no copy; halts
#   (msgError) if ffmpeg is needed and missing
#######################################
function resizeToEdge {
    local _reSrc="$1" _reFormat="$2" _reOut _rePng="" _reErr _reRc=0 _reCoder
    local -a _reOps=(-resize "${SIL_MAXEDGE}x${SIL_MAXEDGE}>")
    _reCoder="$_reFormat"
    case "$_reFormat" in
        AVIF)
            _reCoder=PNG
            if hasTransparency "$_reSrc"; then
                msgNote "[i] AVIF has transparency, which SIL can't write: storing it as PNG"
                _reFormat=PNG
            else
                requireTool ffmpeg ffmpeg "resize AVIF images (MAXEDGE parameter)"
            fi
            ;;
        ## The frame may not fill the GIF's canvas
        GIF) _reOps=(-coalesce "${_reOps[@]}") ;;
        WEBP)
            [[ "$(identify -format '%Q' "${_reSrc}[0]" 2> /dev/null)" == 100 ]] \
                || _reOps+=(-quality 90)
            ;;
    esac
    ## PNG otherwise records the file's times, so the same image downloaded
    ## twice (REFETCH) would be stored as two different files
    _reOps+=(+set date:create +set date:modify)

    _reOut="$(silMktemp ".$(formatSuffix "$_reFormat")")" || return 1
    if [[ "$_reFormat" == AVIF ]]; then
        if ! _rePng="$(silMktemp .png)"; then
            rm -f -- "$_reOut"
            return 1
        fi
    fi
    _reErr="$(convert "$(magickInput "$_reSrc")[0]" "${_reOps[@]}" \
        "$_reCoder:${_rePng:-$_reOut}" 2>&1)" || _reRc=$?
    if (( _reRc == 0 )) && [[ -n "$_rePng" ]]; then
        ## Full color resolution (yuv444p), and colors tagged as what they
        ## are, as readers otherwise guess
        _reErr="$(ffmpeg -v error -y -i "file:$_rePng" \
            -vf scale=out_color_matrix=bt709:out_range=full -color_range pc \
            -colorspace bt709 -color_primaries bt709 -color_trc iec61966-2-1 \
            -c:v libaom-av1 -still-picture 1 -crf 15 -b:v 0 -cpu-used 4 \
            -pix_fmt yuv444p -f avif "file:$_reOut" 2>&1 < /dev/null)" || _reRc=$?
    fi
    [[ -n "$_rePng" ]] && rm -f -- "$_rePng"
    if (( _reRc )) || [[ ! -s "$_reOut" ]]; then
        rm -f -- "$_reOut"
        msgWarn "[!] The image could not be resized to MAXEDGE, keeping its full dimensions
    $_reErr"
        return 1
    fi
    printf -v "$3" '%s' "$_reOut"
}

#######################################
# Check a resized copy that is to be kept (MAXEDGE, MAXVIDEDGE): its PSNR
# against the original, scaled to match, must be at least SHRINKMINPSNR, or
# for a video SHRINKVIDPSNR. Helper for shrinkImage and resizeVideo.
# Globals:
#   SIL_SHRINKMINPSNR, SIL_SHRINKVIDPSNR, SIL_MAXEDGE, SIL_MAXVIDEDGE,
#   _silEdgeResize, _silShrinkNote; sets _silShrinkNote,
#   _silShrinkFailDetail, _silFailHints
# Arguments:
#   $1 - Original image
#   $2 - Resized copy
#   $3 - Parameter giving the lowest PSNR
#   $4 - Parameter giving the pixel limit
# Returns:
#   0 if it should be kept; 2 if it failed the check
#######################################
function verifyResized {
    local psnrParam="$3" edgeParam="$4"
    local minPsnr="SIL_$psnrParam" edge="SIL_$edgeParam"
    local psnr psnrNote="" sizes unshrunk=""
    minPsnr="${!minPsnr:-0}"
    sizes="$(humanSize "$(stat -c %s -- "$1")") -> $(humanSize "$(stat -c %s -- "$2")")"
    if [[ "$minPsnr" != 0 ]]; then
        msgStatus "  Checking the resized copy against the original"
        if ! psnr="$(imagePsnr "$1" "$2")"; then
            _silShrinkFailDetail="Resized copy could not be compared with the original"
            return 2
        fi
        if [[ "$psnr" == identical ]]; then
            psnrNote=" (identical)"
        elif awk -v p="$psnr" -v m="$minPsnr" 'BEGIN { exit !(p < m) }'; then
            printf -v _silShrinkFailDetail '%s\n%s\n%s' \
                "PSNR $psnr dB <- below $psnrParam" "$_silEdgeResize, $sizes" \
                "$psnrParam=$minPsnr   $edgeParam=${!edge}"
            _silFailHints="$edgeParam $psnrParam"
            return 2
        else
            psnrNote=" (PSNR $psnr dB)"
        fi
    fi
    ## Why SHRINK then left it, eg 'As is (transparent; ...)'
    [[ -n "$_silShrinkNote" ]] && unshrunk=", not shrunk ${_silShrinkNote#As is }"
    _silShrinkNote="$_silEdgeResize, $sizes$psnrNote$unshrunk"
}

#######################################
# Shrink a still image to JPEG of about SIL_SHRINK bytes (SHRINK), if it is
# large enough and can be. Helper for shrinkImage.
# Globals:
#   SIL_SHRINK, SIL_SHRINKTRIGGER, SIL_FLATTEN; sets _silShrinkNote
# Arguments:
#   $1 - Image to encode: the original, or its resized pixels held
#        losslessly (MAXEDGE)
#   $2 - File size to measure from, in bytes: the original's, or that of
#        its resized copy
#   $3 - Name of the variable to receive the path of the shrunk JPEG, a
#        temporary file; only set when it should be kept
# Outputs:
#   Warnings to STDERR
# Returns:
#   As encodeShrunk: 0 keep the JPEG, 1 keep what it was made from, 2 the
#   JPEG failed its check
#######################################
function shrinkStill {
    local _ssSrc="$1" _ssBytes="$2" _ssTrigger _ssRef="$1" _ssOut _ssRc=0
    _ssTrigger="$(awk -v t="$SIL_SHRINK" -v f="${SIL_SHRINKTRIGGER:-2}" \
        'BEGIN { printf "%d", t * f }')"
    if (( _ssBytes < _ssTrigger )); then
        _silShrinkNote="As is ($(humanSize "$_ssBytes") < $(humanSize "$_ssTrigger"))"
        return 1
    fi
    if hasTransparency "$_ssSrc"; then
        if ! flagIsSet FLATTEN; then
            _silShrinkNote="As is (transparent; set FLATTEN to shrink onto white)"
            return 1
        fi
        _ssRef="$(silMktemp .png)" || return 1
    fi
    if ! _ssOut="$(silMktemp .jpg)"; then
        [[ "$_ssRef" != "$_ssSrc" ]] && rm -f -- "$_ssRef"
        return 1
    fi
    encodeShrunk "$_ssSrc" "$_ssRef" "$_ssOut" "$_ssBytes" || _ssRc=$?
    [[ "$_ssRef" != "$_ssSrc" ]] && rm -f -- "$_ssRef"
    if (( _ssRc )); then
        rm -f -- "$_ssOut"
        return "$_ssRc"
    fi
    printf -v "$3" '%s' "$_ssOut"
}

#######################################
# Resize and shrink an image, as set. Animations and videos go to
# shrinkAnimation (SHRINKVID, MAXVIDEDGE). Other images over MAXEDGE pixels along
# their longest edge are first scaled down to it (resizeToEdge), then
# re-encoded as JPEG of about SIL_SHRINK bytes (ImageMagick jpeg:extent),
# at a still lower resolution if that is needed to stay at or above
# SHRINKMINQUAL. That JPEG is made from the resized pixels, not the resized
# copy, so it is only compressed once. If shrinking is off, not triggered,
# not possible or saves too little, the resized copy is kept, or the
# original if it was not resized.
# Transparent images are only shrunk to JPEG with FLATTEN, which places
# them on a white background first.
# A kept copy is a new temporary file (silMktemp) that the caller
# removes when done; the original is never modified.
# Globals:
#   SIL_MAXEDGE, SIL_MAXVIDEDGE, SIL_SHRINK, SIL_SHRINKVID, SIL_SHRINKTRIGGER,
#   SIL_SHRINKMINSAVE, SIL_SHRINKMINQUAL, SIL_FLATTEN; sets
#   _silShrinkNote, _silEdgeResize, _silShrinkFailDetail
# Arguments:
#   $1 - Image path
#   $2 - Name of the variable to receive the path to keep (the resized or
#        shrunk copy, or the original). A variable rather than STDOUT so
#        that missing tools can halt (msgError) instead of dying in a
#        subshell
# Outputs:
#   Warnings to STDERR
# Returns:
#   0 normally, with the path to keep set; 2 if the copy failed its
#   check (see _silShrinkFailDetail), so the image should not be added;
#   halts (msgError) if ImageMagick or (for animations and AVIF)
#   ffmpeg are missing
#######################################
function shrinkImage {
    local _src="$1" _resultVar="$2"
    local _target="${SIL_SHRINK:-0}" _edge="${SIL_MAXEDGE:-0}"
    _silShrinkNote=""
    _silEdgeResize=""
    _silShrinkFailDetail=""
    printf -v "$_resultVar" '%s' "$_src"
    (( _target > 0 || _edge > 0 || ${SIL_MAXVIDEDGE:-0} > 0 )) || [[ "${SIL_SHRINKVID:-OFF}" != OFF ]] || return 0

    requireTool convert imagemagick "resize and shrink images (MAXEDGE and SHRINK parameters)"

    if isAnimated "$_src"; then
        shrinkAnimation "$_src" "$_resultVar"
        return
    fi

    local _dims _format _sized="" _pixels="$_src" _out="" _rc=1
    local -a _canvas=()
    if (( _edge > 0 )) && _dims="$(imageDimensions "$_src")" \
        && (( ${_dims%x*} > _edge || ${_dims#*x} > _edge )); then
        msgStatus "  Resizing $_dims to at most $_edge pixels"
        _format="$(imageFormat "$_src")"
        [[ "$_format" == GIF ]] && _canvas=(-coalesce)
        if resizeToEdge "$_src" "$_format" _sized; then
            _silEdgeResize="resized $_dims -> $(imageDimensions "$_sized")"
        fi
    fi

    if (( _target > 0 )); then
        if [[ -n "$_sized" ]]; then
            ## MIFF is ImageMagick's own format, holding pixels losslessly
            ## with their profiles and orientation
            if ! _pixels="$(silMktemp .miff)" || ! convert "$(magickInput "$_src")[0]" \
                "${_canvas[@]}" -resize "${_edge}x${_edge}>" "$_pixels" 2> /dev/null; then
                [[ -n "$_pixels" ]] && rm -f -- "$_pixels"
                _pixels="$_sized"
            fi
        fi
        _rc=0
        shrinkStill "$_pixels" "$(stat -c %s -- "${_sized:-$_src}")" _out || _rc=$?
        [[ "$_pixels" != "$_src" && "$_pixels" != "$_sized" ]] && rm -f -- "$_pixels"
    fi

    if (( _rc == 0 )); then
        [[ -n "$_silEdgeResize" ]] && _silShrinkNote="$_silEdgeResize, $_silShrinkNote"
        [[ -n "$_sized" ]] && rm -f -- "$_sized"
        printf -v "$_resultVar" '%s' "$_out"
        return 0
    fi
    if [[ -n "$_sized" ]]; then
        (( _rc == 2 )) || verifyResized "$_src" "$_sized" SHRINKMINPSNR MAXEDGE || _rc=$?
        if (( _rc == 2 )); then
            rm -f -- "$_sized"
        else
            printf -v "$_resultVar" '%s' "$_sized"
        fi
    fi
    (( _rc == 2 )) && return 2
    return 0
}
