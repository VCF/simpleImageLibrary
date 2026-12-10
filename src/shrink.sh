## Reduce image file size - see SHRINK and SHRINKVID in docs/parameters.md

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

## Set by shrinkImage: what shrinking did, or why it left the image as
## is, for the outcome line. Empty when shrinking is off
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
#   $4 - Size of the original, in bytes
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
# at a lower resolution, the largest found at which SHRINK can be met at
# that quality. Each step estimates the scale from the size at
# SHRINKMINQUAL, as JPEG size roughly follows pixel count, and is at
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
# an animation SHRINKVIDPSNR. Animations need a lower bar: AV1 smooths
# away GIF dithering and grain, which looks clean but costs PSNR.
# Globals:
#   SIL_SHRINK, SIL_SHRINKVID, SIL_SHRINKMINSAVE, SIL_SHRINKMINPSNR,
#   SIL_SHRINKVIDPSNR, SIL_SHRINKMINQUAL, _silShrinkResize; sets
#   _silShrinkNote, _silShrinkFailDetail, _silFailHints
# Arguments:
#   $1 - Reference image the shrunk copy should match
#   $2 - Shrunk copy
#   $3 - Size of the original, in bytes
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
    if (( saved < ${SIL_SHRINKMINSAVE:-25} )); then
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
    _silShrinkNote+=" (saved ${saved}%${psnrNote})"
}

#######################################
# Re-encode an animated GIF or WebP, or a video, as animated AVIF (AV1),
# at the SHRINKVID quality level, then check the result with
# verifyShrunk. Frames are placed on white, as AVIF is written without
# transparency, and any sound is dropped.
# Helper for shrinkAnimation, which handles cleanup.
# Globals:
#   SIL_SHRINKVID, SIL_SHRINKVIDPSNR, _silShrinkVidCrf, _silFlattenVf
# Arguments:
#   $1 - Original animation path
#   $2 - Its format: GIF, WEBP or a video format (eg MP4)
#   $3 - Output path for the AVIF
#   $4 - Size of the original, in bytes
# Outputs:
#   Warnings to STDERR
# Returns:
#   As verifyShrunk: 0 keep the AVIF, 1 keep the original, 2 the AVIF
#   failed its check
#######################################
function encodeAnimation {
    local src="$1" format="$2" out="$3" srcBytes="$4"
    local durations frames="" errTxt rc=0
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

    msgStatus "  Shrinking $(humanSize "$srcBytes") animation to AVIF (SHRINKVID=$SIL_SHRINKVID)"
    errTxt="$(ffmpeg -v error -y "${input[@]}" -fps_mode passthrough \
        -vf "$_silFlattenVf,pad=ceil(iw/2)*2:ceil(ih/2)*2" \
        -c:v libaom-av1 -crf "${_silShrinkVidCrf[$SIL_SHRINKVID]}" -b:v 0 \
        -cpu-used 6 -row-mt 1 -pix_fmt yuv420p -loop 0 \
        -f avif "file:$out" 2>&1 < /dev/null)" || rc=$?
    [[ -n "$frames" ]] && rm -rf -- "$frames"
    if (( rc )) || [[ ! -s "$out" ]]; then
        msgWarn "[!] ffmpeg could not shrink the animation, keeping original
    $errTxt"
        return 1
    fi

    verifyShrunk "$src" "$out" "$srcBytes" SHRINKVID
}

#######################################
# Shrink an animated GIF or WebP, or a video, by re-encoding it as
# animated AVIF (SHRINKVID). Other animations, eg already AVIF, are left
# unchanged. Transparency and sound are lost, with a warning.
# Globals:
#   SIL_SHRINKVID; sets _silShrinkNote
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
    local _src="$1" _resultVar="$2"
    if [[ "${SIL_SHRINKVID:-OFF}" == OFF ]]; then
        _silShrinkNote="As is (animated; SHRINKVID is off)"
        return 0
    fi
    local _format
    _format="$(imageFormat "$_src")"
    if [[ "$_format" != GIF && "$_format" != WEBP ]] && ! isVideoFormat "$_format"; then
        _silShrinkNote="As is (animated $_format)"
        return 0
    fi
    requireTool ffmpeg ffmpeg "shrink animations (SHRINKVID parameter)"
    if hasTransparency "$_src"; then
        msgNote "[i] Animation has transparency, which AVIF will lose: placing it on white"
    fi
    if isVideoFormat "$_format" && hasAudio "$_src"; then
        msgNote "[i] Video has sound, which AVIF will lose"
    fi

    local _out _rc=0
    _out="$(silMktemp .avif)" || return 0
    _silShrinkFailDetail=""
    encodeAnimation "$_src" "$_format" "$_out" "$(stat -c %s -- "$_src")" || _rc=$?
    if (( _rc == 0 )); then
        printf -v "$_resultVar" '%s' "$_out"
    else
        rm -f -- "$_out"
    fi
    (( _rc == 2 )) && return 2
    return 0
}

#######################################
# Shrink an image. Animations and videos go to shrinkAnimation
# (SHRINKVID); other images are re-encoded as JPEG of about SIL_SHRINK
# bytes (ImageMagick jpeg:extent), at a lower resolution if that is needed
# to stay at or above SHRINKMINQUAL. The original is kept if shrinking is
# off, not triggered, not possible, saves too little, or changes the image.
# Transparent images are only shrunk to JPEG with FLATTEN, which places
# them on a white background first.
# A kept shrunk copy is a new temporary file (silMktemp) that the caller
# removes when done; the original is never modified.
# Globals:
#   SIL_SHRINK, SIL_SHRINKVID, SIL_SHRINKTRIGGER, SIL_SHRINKMINSAVE,
#   SIL_SHRINKMINQUAL, SIL_FLATTEN; sets _silShrinkNote
# Arguments:
#   $1 - Image path
#   $2 - Name of the variable to receive the path to keep (the shrunk
#        copy or the original). A variable rather than STDOUT so that
#        missing tools can halt (msgError) instead of dying in a subshell
# Outputs:
#   Warnings to STDERR
# Returns:
#   0 normally, with the path to keep set; 2 if the shrunk copy failed its
#   check (see _silShrinkFailDetail), so the image should not be added;
#   halts (msgError) if ImageMagick or (for animations)
#   ffmpeg are missing
#######################################
function shrinkImage {
    local _src="$1" _resultVar="$2"
    local _target="${SIL_SHRINK:-0}"
    _silShrinkNote=""
    printf -v "$_resultVar" '%s' "$_src"
    (( _target > 0 )) || [[ "${SIL_SHRINKVID:-OFF}" != OFF ]] || return 0

    requireTool convert imagemagick "shrink images (SHRINK parameter)"

    if isAnimated "$_src"; then
        shrinkAnimation "$_src" "$_resultVar"
        return
    fi
    (( _target > 0 )) || return 0

    local _srcBytes _trigger
    _srcBytes="$(stat -c %s -- "$_src")"
    _trigger="$(awk -v t="$_target" -v f="${SIL_SHRINKTRIGGER:-2}" \
        'BEGIN { printf "%d", t * f }')"
    if (( _srcBytes < _trigger )); then
        _silShrinkNote="As is ($(humanSize "$_srcBytes") < $(humanSize "$_trigger"))"
        return 0
    fi

    local _ref="$_src"
    if hasTransparency "$_src"; then
        if ! flagIsSet FLATTEN; then
            _silShrinkNote="As is (transparent; set FLATTEN to shrink onto white)"
            return 0
        fi
        _ref="$(silMktemp .png)" || return 0
    fi

    local _out
    if ! _out="$(silMktemp .jpg)"; then
        [[ "$_ref" != "$_src" ]] && rm -f -- "$_ref"
        return 0
    fi
    local _rc=0
    _silShrinkFailDetail=""
    encodeShrunk "$_src" "$_ref" "$_out" "$_srcBytes" || _rc=$?
    if (( _rc == 0 )); then
        printf -v "$_resultVar" '%s' "$_out"
    else
        rm -f -- "$_out"
    fi
    [[ "$_ref" != "$_src" ]] && rm -f -- "$_ref"
    (( _rc == 2 )) && return 2
    return 0
}
