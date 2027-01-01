## Searching the library for duplicates: FINDDUPES and DUPEBY - see REQ-20

srcLib "params"
srcLib "index"
srcLib "pairs"
srcLib "names"
srcLib "fetch"
srcLib "fields"
srcLib "tags"
srcLib "ingest"
srcLib "crop"
srcLib "maintain"

## A cluster of more images than this is probably a chain of unrelated ones
declare -g _silClusterLarge=10

## Most pictures compared at once. Each holds two decoded pictures in memory,
## so this is kept low however many cores there are
declare -g _silDupeJobs=4

## The file searched for, if it isn't stored: its hash, which stands for it
## among the stored images' hashes, a copy of it to read, and its path. Set
## by dupesQuery
declare -g _silDupeOwnHash="" _silDupeOwnCopy="" _silDupeOwnPath=""

#######################################
# Work out which image FINDDUPES names: a stored one, by hash or as an
# identical local file, or a local file that isn't stored, of which a
# temporary copy is made for the caller to remove.
# Globals:
#   Sets _silDupeOwnHash, _silDupeOwnCopy and _silDupeOwnPath, empty for a
#   stored image
# Arguments:
#   $1 - Hash, the first characters of one, or a local path
#   $2 - Folder a relative path is relative to; empty for the current one
#   $3 - Name of the variable to receive the image's hash
# Outputs:
#   Why it can't be used, if so, to STDERR
# Returns:
#   0 on success, 1 if there is no such image, or it can't be compared
#######################################
function dupesQuery {
    local _path="$1" _copy _format _stored _hash _rc=0
    _silDupeOwnHash=""
    _silDupeOwnCopy=""
    _silDupeOwnPath=""
    if [[ "$(uriKind "$1" "$2")" == url ]]; then
        msgWarn "[!] FINDDUPES can't search for a URL: $1
    Load it instead, which checks it for duplicates, or download it and give the file"
        return 1
    fi
    # shellcheck disable=SC2088  # Matching a literal, unexpanded '~'
    [[ "$_path" == "~/"* ]] && _path="$HOME${_path:1}"
    [[ -z "$2" || "$_path" == /* ]] || _path="$2/$_path"

    if [[ ! -e "$_path" && "$1" =~ ^[0-9A-Fa-f]{1,40}$ ]]; then
        findStoredPrefix "$1" _stored || return 1
        if isAudioFile "$_stored"; then
            msgWarn "[!] FINDDUPES: ${_stored##*/} is audio, which has no picture to compare"
            return 1
        fi
        _hash="${_stored##*/}"
        printf -v "$3" '%s' "${_hash%%.*}"
        return 0
    fi

    ## A copy with a plain name, as when loading, since ImageMagick gives
    ## some characters and suffixes in a file name a meaning
    _copy="$(silMktemp)" || return 1
    if ! fetchPath "$_path" "$_copy"; then
        msgWarn "[!] FINDDUPES: $_silFetchDetail: $_path"
        rm -f -- "$_copy"
        return 1
    fi
    _format="$(imageFormat "$_copy")" || _rc=$?
    if (( _rc )) || isAudioFormat "$_format"; then
        case "$_rc" in
            0) msgWarn "[!] FINDDUPES: audio has no picture to compare: $_path" ;;
            2) msgWarn "[!] FINDDUPES: damaged $_format file: $_path" ;;
            3) msgWarn "[!] FINDDUPES: $_format files are not supported: $_path" ;;
            *) msgWarn "[!] FINDDUPES: not an image or video: $_path" ;;
        esac
        rm -f -- "$_copy"
        return 1
    fi
    if ! _hash="$(fileHash "$_copy" "$_format")"; then
        msgWarn "[!] FINDDUPES: can't be read: $_path"
        rm -f -- "$_copy"
        return 1
    fi
    printf -v "$3" '%s' "$_hash"
    if findStoredImage "$_hash" > /dev/null; then
        rm -f -- "$_copy"
        msgInfo "  This file is stored, as ${_hash:0:12}"
        return 0
    fi
    _silDupeOwnHash="$_hash"
    _silDupeOwnCopy="$_copy"
    _silDupeOwnPath="$_path"
}

#######################################
# The file to read for an image in a search.
# Globals:
#   _silDupeOwnHash, _silDupeOwnCopy
# Arguments:
#   $1 - Image hash
# Outputs:
#   Path to STDOUT
# Returns:
#   0 if found, 1 otherwise
#######################################
function dupesFile {
    if [[ -n "$_silDupeOwnHash" && "$1" == "$_silDupeOwnHash" ]]; then
        printf '%s\n' "$_silDupeOwnCopy"
    else
        findStoredImage "$1"
    fi
}

#######################################
# List the hashes of the stored images. Audio is left out, as it is matched
# by ID.
# Outputs:
#   One hash per line to STDOUT, sorted (C locale), each once
#######################################
function dupesStored {
    local name
    while IFS= read -r name; do
        isAudioFile "$name" || printf '%s\n' "${name%%.*}"
    done < <(listStoredNames) | uniq
}

#######################################
# Find the pairs of images with similar fingerprints, by the rule of
# indexMatch. Perl compares 25 million pairs, all those of 7,000 images, in
# about 3 seconds.
# Arguments:
#   $1 - Similarity percentage, eg $SIL_THRESHOLD
#   $2 - Hash of the one image to compare with the others; empty to compare
#        every image with every other
# Inputs:
#   Fingerprint index lines, one per image, on STDIN
# Outputs:
#   One "<differing bits> <hash> <hash>" line per pair to STDOUT, the lower
#   hash first
#######################################
function dupesSimilar {
    perl -e '
        my ($most, $only) = @ARGV;
        my (@hash, @print, @from);
        while (<STDIN>) {
            /^([0-9a-f]{40}) ([0-9a-f]{64})$/ or next;
            push @from, scalar @hash if $1 eq $only;
            push @hash, $1;
            push @print, pack("H64", $2);
        }
        @from = 0 .. $#hash if $only eq "";
        for my $i (@from) {
            for my $j (($only eq "" ? $i + 1 : 0) .. $#hash) {
                next if $i == $j;
                ## The number of 1 bits in the two combined by XOR
                my $bits = unpack("%32b*", $print[$i] ^ $print[$j]);
                print join(" ", $bits, sort $hash[$i], $hash[$j]), "\n" if $bits <= $most;
            }
        }' -- "$(( 256 * (100 - $1) / 100 ))" "$2"
}

#######################################
# Measure the PSNR (imagePsnr) of many pairs, several at once.
# Globals:
#   _silDupeJobs, _silStatusTty
# Arguments:
#   $1 - Name of an array of "<differing bits> <hash> <hash>" lines
#   $2 - Name of the array to receive, at the same index, each PSNR,
#        'identical', or 'failed' if they couldn't be compared
# Outputs:
#   Progress to STDERR
# Returns:
#   0, or 1 if no temporary file can be made
#######################################
function dupesPsnrs {
    local -n _dpPairs="$1" _dpResults="$2"
    local _jobs _job _i _psnr _out _one _two _count="${#_dpPairs[@]}"
    local -a _outs=()
    _dpResults=()
    _jobs="$(nproc)"
    (( _jobs <= _silDupeJobs )) || _jobs="$_silDupeJobs"
    (( _jobs <= _count )) || _jobs="$_count"
    for (( _job = 0; _job < _jobs; _job++ )); do
        _out="$(silMktemp)" || { (( ! ${#_outs[@]} )) || rm -f -- "${_outs[@]}"; return 1; }
        _outs+=("$_out")
    done
    for (( _job = 0; _job < _jobs; _job++ )); do
        (
            for (( _i = _job; _i < _count; _i += _jobs )); do
                ## Ctrl-C doesn't reach background jobs, so they stop once
                ## the run ($$) has ended
                kill -0 "$$" 2> /dev/null || exit 0
                read -r _ _one _two <<< "${_dpPairs[_i]}"
                _psnr="$(imagePsnr "$(dupesFile "$_one")" "$(dupesFile "$_two")")" || _psnr=failed
                printf '%s %s\n' "$_i" "$_psnr"
            done > "${_outs[_job]}"
        ) &
    done
    if (( _silStatusTty )); then
        while [[ -n "$(jobs -pr)" ]]; do
            msgStatus "  Comparing pictures: $(cat -- "${_outs[@]}" | wc -l) of $(countOf "$_count" pair)"
            sleep 0.5
        done
    fi
    wait
    ## A job that was killed leaves its pairs as failed
    for (( _i = 0; _i < _count; _i++ )); do
        _dpResults[_i]=failed
    done
    while read -r _i _psnr; do
        [[ -z "$_psnr" ]] || _dpResults[_i]="$_psnr"
    done < <(cat -- "${_outs[@]}")
    (( ! _count )) || rm -f -- "${_outs[@]}"
    return 0
}

#######################################
# Warn of what kept pairs from being compared: each image that can't be read,
# once, or the pair if both can.
# Arguments:
#   $@ - The pairs, as "<differing bits> <hash> <hash>"
# Outputs:
#   Warnings to STDERR
#######################################
function dupesWarnFailed {
    local pair one two hash tmp
    local -A readable=()
    tmp="$(silMktemp .png)" || return 0
    for pair in "$@"; do
        read -r _ one two <<< "$pair"
        for hash in "$one" "$two"; do
            [[ -z "${readable[$hash]:-}" ]] || continue
            readable[$hash]=yes
            fingerprintFrame "$(dupesFile "$hash")" "$tmp" && continue
            readable[$hash]=no
            msgWarn "[!] Can't be read, so left out of the search: $(dupesLabel "$hash")"
        done
        [[ "${readable[$one]}${readable[$two]}" != yesyes ]] \
            || msgWarn "[!] Could not be compared: $(dupesLabel "$one") and $(dupesLabel "$two")"
    done
    rm -f -- "$tmp"
}

#######################################
# Keep the pairs with similar fingerprints whose pictures are alike too, by
# PSNR (DUPEBY=PSNR). A pair recorded with a PSNR keeps it, uncompared, as
# stored files don't change.
# Globals:
#   SIL_DUPEPSNR
# Arguments:
#   $1 - Name of the array to receive "<PSNR> <differing bits> <hash> <hash>"
#        lines, for pairs of at least DUPEPSNR
# Inputs:
#   "<differing bits> <hash> <hash>" lines on STDIN (dupesSimilar)
# Outputs:
#   Progress and warnings to STDERR
# Returns:
#   0 on success, 1 if any pair couldn't be compared
#######################################
function dupesByPsnr {
    local _line _bits _one _two _metric _score _i _rv=0
    local -a _todo=() _scored=() _psnrs=() _unread=()
    local -A _recorded=()
    while read -r _one _two _metric _score; do
        [[ "$_metric" != PSNR ]] || _recorded["$_one $_two"]="$_score"
    done < <(pairsList)
    while read -r _bits _one _two; do
        _score="${_recorded["$_one $_two"]:-}"
        if [[ -n "$_score" ]]; then
            _scored+=("$_score $_bits $_one $_two")
        else
            _todo+=("$_bits $_one $_two")
        fi
    done
    if (( ${#_todo[@]} )); then
        msgInfo "  Pairs with similar fingerprints, whose pictures are being compared: ${#_todo[@]}"
        dupesPsnrs _todo _psnrs || return 1
    fi
    for _i in "${!_todo[@]}"; do
        if [[ "${_psnrs[_i]}" == failed ]]; then
            _unread+=("${_todo[_i]}")
        else
            _scored+=("${_psnrs[_i]/identical/100} ${_todo[_i]}")
        fi
    done
    if (( ${#_unread[@]} )); then
        dupesWarnFailed "${_unread[@]}"
        _rv=1
    fi
    ## 100 stands for identical pictures too, so is always enough
    mapfile -t "$1" < <(
        (( ! ${#_scored[@]} )) || printf '%s\n' "${_scored[@]}" | LC_ALL=C awk -v min="$SIL_DUPEPSNR" '
            $1 >= 100 { $1 = 100 }
            $1 >= 100 || $1 >= min + 0 { printf "%.1f %s %s %s\n", $1, $2, $3, $4 }'
    )
    return "$_rv"
}

#######################################
# Find the pairs of images that share part of a picture (DUPEBY=CROP).
# Globals:
#   SIL_CROPSCORE, _silDupeOwnHash
# Arguments:
#   $1 - Name of the array to receive "<score> <differing bits> <hash> <hash>"
#        lines, for pairs of at least CROPSCORE
#   $2 - Hash of the one image to compare with the others; empty to compare
#        every image with every other
# Inputs:
#   Fingerprint index lines, one per image, on STDIN, including any for a
#   file that isn't stored
# Outputs:
#   Progress, warnings and the notice of the crop index to STDERR
# Returns:
#   0 on success, 1 if an image couldn't be compared, or the search failed
#######################################
function dupesByCrop {
    local _dir _work _rc=0 _rv=0
    if ! cropIndexMake; then
        msgWarn "[!] The crop index can't be written, so nothing was searched: $(cropIndexDir)"
        return 1
    fi
    _dir="$(silTempDir)" && _work="$(mktemp -d --tmpdir="$_dir" sil.XXXXXX)" || return 1
    grep . > "$_work/prints.txt"
    cut -d ' ' -f 1 "$_work/prints.txt" > "$_work/hashes.txt"
    grep -vxF -- "${_silDupeOwnHash:-none}" "$_work/hashes.txt" \
        | cropIndexUpdate "$_work" || _rc=$?
    cropIndexNotice
    if (( _rc < 2 )); then
        _rv="$_rc"
        _rc=0
        cropPairs "$_work" "$2" < "$_work/hashes.txt" > "$_work/pairs.txt" || _rc=$?
    fi
    if (( _rc > 1 )); then
        msgWarn "[!] Matching crops failed, for the reason given above"
        rm -rf -- "$_work"
        return 1
    fi
    (( ! _rc )) || _rv=1
    mapfile -t "$1" < <(perl -e '
        my ($least, $prints, $pairs) = @ARGV;
        my %print;
        open my $in, "<", $prints or exit 1;
        while (<$in>) { $print{$1} = pack("H64", $2) if /^(\w{40}) (\w{64})$/ }
        open $in, "<", $pairs or exit 1;
        while (<$in>) {
            my ($one, $two, $score) = split;
            my $bits = unpack("%32b*", $print{$one} ^ $print{$two});
            print "$score $bits $one $two\n" if $score >= $least;
        }' -- "$SIL_CROPSCORE" "$_work/prints.txt" "$_work/pairs.txt")
    rm -rf -- "$_work"
    return "$_rv"
}

#######################################
# Gather pairs into clusters: pairs sharing an image are in the same one,
# without limit (REQ-20).
# Inputs:
#   "<score> <differing bits> <hash> <hash>" lines on STDIN
# Outputs:
#   The same lines, each after its cluster's number, to STDOUT. Clusters are
#   numbered from 1, and sorted, by their best score, and pairs by theirs
#######################################
function dupesClusters {
    LC_ALL=C sort -k1,1gr -k3,3 -k4,4 | LC_ALL=C awk '
        ## The image standing for the cluster that image x is in, so far
        function top(x) {
            while (parent[x] != x) { parent[x] = parent[parent[x]]; x = parent[x] }
            return x
        }
        {
            ## The space makes awk take hashes as text, never as numbers
            one = " " $3; two = " " $4
            line[NR] = $0; image[NR] = one
            if (!(one in parent)) parent[one] = one
            if (!(two in parent)) parent[two] = two
            parent[top(one)] = top(two)
        }
        END {
            for (i = 1; i <= NR; i++) {
                t = top(image[i])
                if (!(t in number)) number[t] = ++count
                print number[t], line[i]
            }
        }' | LC_ALL=C sort -s -k1,1n
}

#######################################
# Name an image in messages: the start of its hash, or the path of the file
# searched for.
# Globals:
#   _silDupeOwnHash, _silDupeOwnPath
# Arguments:
#   $1 - Image hash
# Outputs:
#   The name to STDOUT
#######################################
function dupesLabel {
    if [[ -n "$_silDupeOwnHash" && "$1" == "$_silDupeOwnHash" ]]; then
        printf '%s\n' "$_silDupeOwnPath"
    else
        printf '%s\n' "${1:0:12}"
    fi
}

#######################################
# Describe the images of a cluster, the one with the most pixels first.
# Arguments:
#   $@ - Image hashes
# Outputs:
#   One "<hash> <description>" line per image to STDOUT, eg
#   '0a4d... 0a4d12345678, 1200x900, 312.4 KB, Duck in a Tuxedo'
#######################################
function dupesDescribe {
    local hash file dims pixels bytes name
    for hash in "$@"; do
        file="$(dupesFile "$hash")" || continue
        bytes="$(stat -c %s -- "$file")"
        pixels=0
        if dims="$(imageDimensions "$file")"; then
            pixels=$(( ${dims%x*} * ${dims#*x} ))
        else
            dims="dimensions unknown"
        fi
        name="$(nameOf "$hash")" || name=""
        printf '%s %s %s %s, %s, %s%s\n' "$pixels" "$bytes" "$hash" "$(dupesLabel "$hash")" \
            "$dims" "$(humanSize "$bytes")" "${name:+, $name}"
    done | LC_ALL=C sort -k1,1nr -k2,2nr -k3,3 | cut -d ' ' -f 3-
}

#######################################
# Give images DUPETAG, its fields filled from one image so that all share a
# folder.
# Globals:
#   SIL_DUPETAG, _silDupeOwn*; changes the _silField* state of fieldsFor
# Arguments:
#   $1 - Hash of the image that fills any fields
#   $2 - Name of the variable to receive the tags given, for messages
#   $3 - Name of the array to receive the hashes of the images tagged
#   $4 - Name of the associative array to receive, as keys, the hashes of
#        those that couldn't be given every tag
#   $@ - Hashes of the images to tag
# Outputs:
#   Problems to STDERR
#######################################
function dupesTag {
    ## Prefixed apart from the locals of expandFieldTags and applyTagList
    local -n _dtDone="$3" _dtFailed="$4"
    local _dtLead="$1" _dtShownVar="$2" _dtFilled="" _dtTags _dtHash _dtGiven _dtBad=0
    shift 4
    _dtDone=()
    printf -v "$_dtShownVar" '%s' ""
    [[ -n "${SIL_DUPETAG:-}" ]] || return 0
    _silFieldSource=""
    _silTagFieldFault=""
    if [[ "$_dtLead" == "$_silDupeOwnHash" ]]; then
        _silFieldSource="$(localSourcePath "$_silDupeOwnPath")"
        fieldsFrom "$_silDupeOwnCopy" "$_dtLead" "$_silFieldSource" \
            "$(fileKind "x.$(formatSuffix "$(imageFormat "$_silDupeOwnCopy")")")"
    fi
    expandFieldTags "$SIL_DUPETAG" "$_dtLead" AUTO _dtFilled || _dtBad=1
    [[ -z "$_silTagFieldFault" ]] || msgWarn "[!] $_silTagFieldFault"
    _silTagFieldFault=""
    _silFieldSource=""
    _dtTags="$(parseUserTags "$_dtFilled" TAG)" || _dtBad=1
    for _dtHash in "$@"; do
        _dtGiven=0
        applyTagList "$_dtHash" "$_dtTags" _dtGiven quiet || _dtFailed["$_dtHash"]=1
        (( ! _dtBad )) || _dtFailed["$_dtHash"]=1
        (( ! _dtGiven )) || _dtDone+=("$_dtHash")
    done
    printf -v "$_dtShownVar" '%s' "${_dtTags//$'\n'/, }"
}

#######################################
# Tag and report one cluster, and list its pairs to be recorded. Only images
# in a pair not recorded before are tagged, so one that was reviewed and
# untagged stays so. A pair is left out of those to record if either image
# couldn't be tagged, so that the next search tries again.
# Globals:
#   SIL_DUPEBY, SIL_DUPETAG, _silClusterLarge, _silDupeOwnHash
# Arguments:
#   $1 - Heading, eg 'Cluster 1 of 3'
#   $2 - Name of the associative array whose keys are the pairs recorded
#        before, as "<hash> <hash>"
#   $3 - Name of the array to add the pairs to record to (pairsAdd)
#   $4 - Name of the associative array to add the images tagged to, as keys
#   $@ - The pairs, as "<score> <differing bits> <hash> <hash>", best first
# Outputs:
#   The cluster to STDERR
# Returns:
#   0 on success, 1 if an image couldn't be tagged
#######################################
function dupesCluster {
    local -n _dcKnown="$2" _dcRecord="$3" _dcTagged="$4"
    local _heading="$1" _text="" _lead="" _tags="" _hash _about _pair _score _bits _one _two _setting
    # shellcheck disable=SC2034  # Filled and read through dupesTag's namerefs
    local -a _toTag=() _done=()
    local -A _images=() _isNew=() _failed=()
    shift 4
    for _pair in "$@"; do
        read -r _score _bits _one _two <<< "$_pair"
        _images[$_one]=1
        _images[$_two]=1
        [[ -z "${_dcKnown["$_one $_two"]:-}" ]] || continue
        _isNew[$_one]=1
        _isNew[$_two]=1
    done

    while read -r _hash _about; do
        [[ -n "$_lead" ]] || _lead="$_hash"
        _text+=$'\n'"    $_about"
    done < <(dupesDescribe "${!_images[@]}")
    if [[ -n "$_silDupeOwnHash" ]]; then
        _lead="$_silDupeOwnHash"
        unset '_isNew[$_silDupeOwnHash]'
    fi
    if (( ${#_isNew[@]} )); then
        dupesTag "$_lead" _tags _done _failed "${!_isNew[@]}"
        for _hash in "${_done[@]}"; do
            _dcTagged["$_hash"]=1
        done
    fi

    for _pair in "$@"; do
        read -r _score _bits _one _two <<< "$_pair"
        case "$SIL_DUPEBY" in
            PSNR) _text+=$'\n'"      PSNR $_score dB" ;;
            CROP) _text+=$'\n'"      Shared part $_score% alike" ;;
            *) _text+=$'\n'"      $_score% similar" ;;
        esac
        _text+=", $(bitsDiffer "$_bits"): $(dupesLabel "$_one") and $(dupesLabel "$_two")"
        [[ -z "$_silDupeOwnHash" ]] || continue
        if [[ -z "${_dcKnown["$_one $_two"]:-}" ]]; then
            _text+=" (new)"
            [[ -z "${_failed[$_one]:-}${_failed[$_two]:-}" ]] || continue
        else
            _text+=" (found before)"
        fi
        _dcRecord+=("$_one $_two $SIL_DUPEBY $_score")
    done
    (( ! ${#_done[@]} )) || _text+=$'\n'"    Tagged ${#_done[@]}: $_tags"
    ## A file's path may hold a \, which msg would otherwise interpret
    msgInfo "  $_heading: $(countOf "${#_images[@]}" image)${_text//\\/\\\\}"

    if (( ${#_images[@]} > _silClusterLarge )); then
        _setting=THRESHOLD
        [[ "$SIL_DUPEBY" != PSNR ]] || _setting=DUPEPSNR
        [[ "$SIL_DUPEBY" != CROP ]] || _setting=CROPSCORE
        _text="[!] This cluster has ${#_images[@]} images, so is likely to be a chain of unrelated pictures
    To find only closer pairs, raise $_setting"
        [[ -n "$_silDupeOwnHash" ]] || _text+=". To forget pairs already found, delete their
    lines, or the whole file: images/dupePairs.txt"
        msgWarn "$_text"
    fi
    return "$(( ${#_failed[@]} > 0 ))"
}

#######################################
# Search the stored images for ones showing the same picture (FINDDUPES,
# REQ-20), by the metric DUPEBY: tag those found for review, record them as
# pairs, and report them in clusters. No image is removed or replaced.
# Globals:
#   SIL_LIBRARY, SIL_DUPEBY, SIL_THRESHOLD, SIL_DUPEPSNR, SIL_CROPSCORE,
#   SIL_DUPETAG
# Arguments:
#   $1 - ALL, or the one image to search for: a stored image's hash or its
#        first characters, or a local file
#   $2 - Folder a relative path is relative to (default: current folder; a
#        manifest's folder for manifests)
# Outputs:
#   Progress, clusters and totals to STDERR
# Returns:
#   0 on success, whether or not any are found; 1 if the search can't be
#   made, or an image couldn't be compared, tagged or recorded. Halts
#   (msgError) if a needed tool is missing
#######################################
function findDuplicates {
    local only="" rv=0
    if [[ "$SIL_DUPEBY" == CROP ]]; then
        requirePythonModule cv2 python3-opencv "match crops (DUPEBY=CROP); DUPEBY=PSNR doesn't need it"
    fi
    requireImageTools
    ## Only for this search
    local SIL_DUPEPSNR="$SIL_DUPEPSNR"
    if [[ "$SIL_DUPEBY" == PSNR && ! "$SIL_DUPEPSNR" =~ [1-9] ]]; then
        SIL_DUPEPSNR="${_silParamDefault[DUPEPSNR]}"
        msgNote "[i] DUPEPSNR is off, which would find unrelated pictures too; searching with the default, $SIL_DUPEPSNR"
    fi
    _silDupeOwnHash=""
    _silDupeOwnCopy=""
    [[ "${1^^}" == ALL ]] || dupesQuery "$1" "${2:-}" only || return 1
    dupesSearch "$only" || rv=1
    [[ -z "$_silDupeOwnCopy" ]] || rm -f -- "$_silDupeOwnCopy"
    _silDupeOwnHash=""
    _silDupeOwnCopy=""
    return "$rv"
}

#######################################
# Make the search for findDuplicates, once its settings and image are known.
# Globals:
#   As findDuplicates; _silDupeOwn*
# Arguments:
#   $1 - Hash of the one image to search for; empty for every image
# Outputs:
#   As findDuplicates
# Returns:
#   As findDuplicates
#######################################
function dupesSearch {
    local only="$1" rv=0 stored prints missing count hex="" text
    local number last="" pair one two clusters fresh=0
    local -a similar=() found=() numbered=() record=() members=()
    # shellcheck disable=SC2034  # Read through dupesCluster's namerefs
    local -A known=() tagged=()

    stored="$(dupesStored)"
    ## The first line of each stored image, should a merge have left two
    prints="$(LC_ALL=C awk 'NR == FNR { stored[" " $1]; next }
        length($2) == 64 && (" " $1) in stored && !seen[" " $1]++' \
        <(printf '%s\n' "$stored") "$(indexFile)" 2> /dev/null)"
    missing="$(LC_ALL=C comm -23 <(printf '%s\n' "$stored") \
        <(cut -d ' ' -f 1 <<< "$prints" | LC_ALL=C sort) | grep .)" || missing=""
    if [[ -n "$missing" ]]; then
        count="$(wc -l <<< "$missing")"
        text="$(head -n 10 <<< "$missing" | sed 's/^/      /')"
        (( count <= 10 )) || text+=$'\n'"      and $(( count - 10 )) more"
        msgWarn "[!] Images with no fingerprint in the index, so left out of the search: $count
$text
    Fix: sil REBUILD"
        rv=1
        if [[ -n "$only" && $'\n'"$missing"$'\n' == *$'\n'"$only"$'\n'* ]]; then
            msgWarn "[!] The image to search for is one of them, so nothing was searched"
            return 1
        fi
    fi
    if [[ -n "$_silDupeOwnHash" ]]; then
        if ! hex="$(imageFingerprint "$_silDupeOwnCopy")" || ! hex="$(fingerprintToHex "$hex")"; then
            msgWarn "[!] FINDDUPES: could not be fingerprinted: $_silDupeOwnPath"
            return 1
        fi
        prints+=$'\n'"$_silDupeOwnHash $hex"
    fi

    count="$(grep -c . <<< "$prints")"
    if [[ -n "$only" ]]; then
        msgInfo "  Searching $(countOf "$(( count - 1 ))" "other image") by $SIL_DUPEBY"
    else
        msgInfo "  Searching $(countOf "$count" image) by $SIL_DUPEBY"
    fi
    if [[ "$SIL_DUPEBY" != CROP ]]; then
        msgStatus "  Comparing fingerprints"
        mapfile -t similar < <(dupesSimilar "$SIL_THRESHOLD" "$only" <<< "$prints")
    fi
    if [[ "$SIL_DUPEBY" == CROP ]]; then
        dupesByCrop found "$only" <<< "$prints" || rv=1
    elif (( ${#similar[@]} == 0 )); then
        :
    elif [[ "$SIL_DUPEBY" == PSNR ]]; then
        dupesByPsnr found < <(printf '%s\n' "${similar[@]}") || rv=1
    else
        mapfile -t found < <(printf '%s\n' "${similar[@]}" \
            | LC_ALL=C awk '{ printf "%.1f %s\n", (256 - $1) * 100 / 256, $0 }')
    fi
    if (( ${#found[@]} == 0 )); then
        msgInfo "  No duplicates found"
        return "$rv"
    fi

    while read -r one two _; do
        known["$one $two"]=1
    done < <(pairsList)
    for pair in "${found[@]}"; do
        read -r _ _ one two <<< "$pair"
        [[ -n "${known["$one $two"]:-}" ]] || fresh=$(( fresh + 1 ))
    done
    mapfile -t numbered < <(printf '%s\n' "${found[@]}" | dupesClusters)
    clusters="${numbered[-1]%% *}"
    [[ -z "${SIL_DUPETAG:-}" ]] || syncRemaps || rv=1
    ## The extra, empty line ends the last cluster
    for pair in "${numbered[@]}" ""; do
        number="${pair%% *}"
        if [[ "$number" != "$last" && -n "$last" ]]; then
            msgStatus "  Tagging and describing cluster $last of $clusters"
            dupesCluster "Cluster $last of $clusters" known record tagged "${members[@]}" || rv=1
            members=()
        fi
        last="$number"
        members+=("${pair#* }")
    done

    ## Once all are tagged, so that a search cut short is finished by another
    if (( ${#record[@]} )) && ! printf '%s\n' "${record[@]}" | pairsAdd; then
        msgWarn "[!] Could not record the pairs in $(pairsFile), or its line in .gitattributes"
        rv=1
    fi
    if [[ -n "$_silDupeOwnHash" ]]; then
        text="Images matching the file: ${#found[@]}"
    else
        text="Pairs found: ${#found[@]}, new: $fresh, in clusters: $clusters"
    fi
    msgInfo "  $text. Images tagged: ${#tagged[@]}"
    return "$rv"
}
