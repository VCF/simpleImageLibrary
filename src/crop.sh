## Matching crops for FINDDUPES with DUPEBY=CROP - see REQ-21
##
## Used by dupes.sh. Pictures are read here, by the tools that read every
## format SIL stores, and matched by cropMatch.py, with OpenCV

srcLib "params"
srcLib "image"
srcLib "index"

## Longest edge, in pixels, of the small copies that are matched
declare -g _silCropEdge=320

## Most pictures read at once. No more than half the cores are used, by this
## and by cropMatch.py, and at low priority, so that the machine stays usable
declare -g _silCropJobs=4

## Images whose details are found before they are added to the crop index.
## An interrupted search loses at most this many
declare -g _silCropBatch=200

#######################################
# Path of the library's crop index.
# Globals:
#   SIL_LIBRARY
# Outputs:
#   Path to STDOUT
#######################################
function cropIndexDir {
    printf '%s\n' "$SIL_LIBRARY/cropIndex"
}

#######################################
# Run a step of the Python helper, apart from the user's own Python modules,
# and at low priority.
# Globals:
#   myDir
# Arguments:
#   $@ - The step and its arguments (see cropMatch.py)
# Inputs:
#   As the step needs, on STDIN
# Outputs:
#   The step's results to STDOUT, and any fault to STDERR
# Returns:
#   0 on success, another status otherwise
#######################################
function cropMatch {
    nice -n 10 python3 -I "$myDir/src/cropMatch.py" "$@"
}

#######################################
# Make the crop index's folder, with a README for anyone who finds it, and a
# .gitignore, which leaves the folder out of git in older libraries too.
# Returns:
#   0 on success, 1 if it can't be written
#######################################
function cropIndexMake {
    local dir tmp
    dir="$(cropIndexDir)"
    mkdir -p -- "$dir" 2> /dev/null && [[ -w "$dir" ]] || return 1
    if [[ ! -f "$dir/README.txt" ]]; then
        tmp="$(silMktemp)" || return 1
        cat > "$tmp" << 'EOF'
This folder is SIL's crop index. It holds details of each image in the library,
as numbers, which let SIL find images that are crops of one another. It is made
and used only by searches with DUPEBY=CROP, eg:

  sil DUPEBY=CROP FINDDUPES=ALL

You may delete this folder when no search is running. Nothing is lost: the next
such search makes it again, which takes some minutes for thousands of images.

It holds no pictures, and git leaves it out. See REQ-21 in SIL's
docs/requirements.md
EOF
        placeLibraryFile "$tmp" "$dir/README.txt" || return 1
    fi
    if [[ ! -f "$dir/.gitignore" ]]; then
        tmp="$(silMktemp)" || return 1
        printf '%s\n' "# SIL makes this folder again as needed, so git leaves out all of it" '*' > "$tmp"
        placeLibraryFile "$tmp" "$dir/.gitignore" || return 1
    fi
}

#######################################
# Tell the user of the crop index, as every search that uses it does.
# Outputs:
#   Its path, size on disk and purpose to STDERR
#######################################
function cropIndexNotice {
    local dir bytes
    dir="$(cropIndexDir)"
    bytes="$(du -sb -- "$dir" | cut -f 1)"
    ## The path may hold a \, which msg would otherwise interpret
    msgNote "[i] Crop index: ${dir//\\/\\\\} ($(humanSize "$bytes"))
    It keeps the details that crops are matched by, to make later searches faster
    You may delete it when no search is running; the next CROP search makes it again"
}

#######################################
# Make small copies of images in shades of grey, on white, several at once.
# Animations and videos give the frame their fingerprint uses.
# Globals:
#   _silCropEdge, _silCropJobs, _silStatusTty
# Arguments:
#   $1 - Folder to write <hash>.png to. An image that can't be read has none
#   $2 - Text for the progress line
#   $3 - Images done before these, for the progress line
#   $4 - Images in all, for the progress line
#   $@ - Image hashes (dupesFile)
# Outputs:
#   Progress to STDERR
#######################################
function cropPictures {
    local dir="$1" text="$2" before="$3" total="$4" jobs job i out
    shift 4
    local -a hashes=("$@")
    jobs=$(( ($(nproc) + 1) / 2 ))
    (( jobs <= _silCropJobs )) || jobs="$_silCropJobs"
    for (( job = 0; job < jobs; job++ )); do
        (
            renice -n 10 -p "$BASHPID" > /dev/null 2>&1
            ## One thread each, so the number of jobs is the number of cores
            export MAGICK_THREAD_LIMIT=1
            for (( i = job; i < ${#hashes[@]}; i += jobs )); do
                ## Ctrl-C doesn't reach background jobs, so they stop once
                ## the run ($$) has ended
                kill -0 "$$" 2> /dev/null || exit 0
                out="$dir/${hashes[i]}.png"
                if ! fingerprintFrame "$(dupesFile "${hashes[i]}")" "$out" "$_silCropEdge" \
                    || ! convert "$out" -background white -alpha remove -alpha off \
                        -colorspace Gray -depth 8 "$out" 2> /dev/null; then
                    rm -f -- "$out"
                fi
            done
        ) &
    done
    if (( _silStatusTty )); then
        while [[ -n "$(jobs -pr)" ]]; do
            i="$(find "$dir" -name '*.png' -printf . | wc -c)"
            msgStatus "  $text: $(( before + i )) of $(countOf "$total" image)"
            sleep 0.5
        done
    fi
    wait
}

#######################################
# Warn of the images that cropPictures couldn't read.
# Arguments:
#   $1 - Folder it wrote to
#   $@ - Image hashes
# Outputs:
#   A warning for each to STDERR
# Returns:
#   0 if all were read, 1 otherwise
#######################################
function cropWarnUnread {
    local dir="$1" hash rv=0
    shift
    for hash in "$@"; do
        [[ ! -f "$dir/$hash.png" ]] || continue
        msgWarn "[!] Can't be read, so left out of the search: $(dupesLabel "$hash")"
        rv=1
    done
    return "$rv"
}

#######################################
# Bring the crop index up to date: add the details of images it lacks, and
# drop those of images not listed. Details are added in batches, so an
# interrupted search needn't find them all again.
# Globals:
#   _silCropBatch
# Arguments:
#   $1 - Work folder, on the library's disk
# Inputs:
#   Hashes of the stored images on STDIN
# Outputs:
#   Progress, and a warning for each image that can't be read, to STDERR
# Returns:
#   0 on success, 1 if an image can't be read, 2 if the index can't be made
#######################################
function cropIndexUpdate {
    local work="$1" dir list i rv=0
    local -a lacking=() batch=()
    dir="$(cropIndexDir)"
    list="$(cropMatch missing "$dir" "$work")" || return 2
    [[ -n "$list" ]] || return 0
    mapfile -t lacking <<< "$list"
    msgInfo "  Images being added to the crop index: ${#lacking[@]}"
    for (( i = 0; i < ${#lacking[@]}; i += _silCropBatch )); do
        batch=("${lacking[@]:i:_silCropBatch}")
        cropPictures "$work" "Finding details" "$i" "${#lacking[@]}" "${batch[@]}"
        printf '%s\n' "${batch[@]}" | cropMatch add "$dir" "$work" || return 2
        cropWarnUnread "$work" "${batch[@]}" || rv=1
        find "$work" -name '*.png' -delete
    done
    return "$rv"
}

#######################################
# Find the pairs of images that share part of a picture, and score them.
# Globals:
#   _silDupeOwnHash
# Arguments:
#   $1 - Work folder, on the library's disk
#   $2 - Hash of the one image to compare with the others; empty to compare
#        every image with every other
# Inputs:
#   Hashes of the images on STDIN
# Outputs:
#   One "<hash> <hash> <percent correlation>" line per pair to STDOUT, the
#   lower hash first, whatever the score. Progress and warnings to STDERR
# Returns:
#   0 on success, 1 if an image can't be read, 2 if the search failed
#######################################
function cropPairs {
    local work="$1" only="$2" rv=0
    local -a hashes=()
    if [[ -n "$_silDupeOwnHash" ]]; then
        cropPictures "$work" "Reading the file" 0 1 "$_silDupeOwnHash"
        cropWarnUnread "$work" "$_silDupeOwnHash" || return 1
    fi
    msgStatus "  Matching details, which can take a minute or more"
    cropMatch match "$(cropIndexDir)" "$work" ${only:+"$only"} > "$work/candidates.txt" || return 2
    [[ -s "$work/candidates.txt" ]] || return 0
    mapfile -t hashes < <(cut -d ' ' -f 1,2 "$work/candidates.txt" | tr ' ' '\n' | sort -u)
    cropPictures "$work" "Reading pictures that may match" 0 "${#hashes[@]}" "${hashes[@]}"
    cropWarnUnread "$work" "${hashes[@]}" || rv=1
    cropMatch score "$work" < "$work/candidates.txt" || return 2
    return "$rv"
}
