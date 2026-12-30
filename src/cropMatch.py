"""Match crops for FINDDUPES with DUPEBY=CROP (REQ-21), using OpenCV.

Run only by src/crop.sh, which makes the pictures it reads: small PNG copies
in shades of grey, named <hash>.png in the work folder. Hashes and candidates
are read from STDIN, one per line, and results are written to STDOUT.

    cropMatch.py missing INDEX WORK   hashes in, those with no details out
    cropMatch.py add INDEX WORK       hashes in, their details added to INDEX
    cropMatch.py match INDEX WORK [HASH]
                                      hashes in, candidates out; only those
                                      with HASH, if given
    cropMatch.py score WORK           candidates in, "<hash> <hash> <percent>"
                                      out

A candidate is "<hash> <hash> <six numbers>": two images with details in the
same arrangement, and the affine matrix, row by row, that places the first
over the second.

The crop index (INDEX) has a file for each first two characters of a hash, eg
0a.npz, replaced whole, so that an interrupted search keeps those finished.
"""

import os
import re
import signal
import sys
import zipfile
from collections import defaultdict
from concurrent.futures import ThreadPoolExecutor

import cv2
import numpy as np

# How details are found. Recorded in each index file: one made another way is
# made again, so change the first number with anything that alters the details
DETAILS = 150
CONTRAST = 0.02
METHOD = f"1 SIFT {DETAILS} {CONTRAST}"

# Details match if their squared distance is under this
NEAR = 9000
# Matches sought for each detail. The nearest is usually itself
NEIGHBOURS = 8
# How many details the search tree looks at: more is surer, but slower
CHECKS = 96
# Details searched at once, which bounds memory: 512 bytes each and the tree or,
# for one image, a distance from each of its own to each
TREE_SIZE = 500_000
ALONE_SIZE = 200_000
# Shared details needed, before and after requiring one arrangement
ENOUGH = 8
# How far apart, in pixels of the small copies, two placed details may be
PLACED = 3
# Pixels the shared part needs to be compared
OVERLAP = 1500

# Half the cores at most, so that the machine stays usable during a search
THREADS = max(1, min((os.cpu_count() or 1) // 2, 4))


def no_details():
    """Give the details of a picture with none.

    Returns:
        tuple[np.ndarray, np.ndarray]: As find_details.
    """
    return np.zeros((0, 2), np.float32), np.zeros((0, 128), np.uint8)


def read_picture(work, name):
    """Read a small copy of an image.

    Args:
        work: Work folder.
        name: Image hash.

    Returns:
        np.ndarray | None: Its shades of grey, or None if it can't be read.
    """
    return cv2.imread(os.path.join(work, name + ".png"), cv2.IMREAD_GRAYSCALE)


def find_details(picture):
    """Find the distinctive details of a picture.

    Args:
        picture: Shades of grey.

    Returns:
        tuple[np.ndarray, np.ndarray]: The place of each detail (x, y), and
        its description: 128 bytes (RootSIFT), compared by distance.
    """
    if min(picture.shape) < 16:
        return no_details()
    sift = cv2.SIFT_create(nfeatures=DETAILS, contrastThreshold=CONTRAST)
    points, found = sift.detectAndCompute(picture, None)
    if found is None:
        return no_details()
    # SIFT may give a few more than asked for
    places = np.float32([p.pt for p in points[:DETAILS]])
    found = found[:DETAILS]
    found = np.sqrt(found / np.maximum(found.sum(1, keepdims=True), 1e-9))
    return places, np.uint8(found * 255)


def shard_path(index, shard):
    """Give the path of one file of the crop index.

    Args:
        index: The crop index's folder.
        shard: First two characters of its hashes.

    Returns:
        str: The path.
    """
    return os.path.join(index, shard + ".npz")


def read_shard(index, shard):
    """Read one file of the crop index.

    Args:
        index: The crop index's folder.
        shard: First two characters of its hashes.

    Returns:
        dict[str, tuple]: Details by hash. Empty if the file is missing,
        damaged, or made by another method, so that it is made again.
    """
    try:
        # Every array is read whole, which checks it against its CRC
        with np.load(shard_path(index, shard), allow_pickle=False) as data:
            if str(data["method"]) != METHOD:
                return {}
            hashes, counts = data["hashes"].tolist(), data["counts"]
            places, found = data["places"], data["details"]
        ends = np.cumsum(counts)
        total = int(ends[-1]) if len(ends) else 0
        if (len(counts) != len(hashes) or places.shape != (total, 2)
                or found.shape != (total, 128) or found.dtype != np.uint8):
            return {}
        return {name: (places[end - count:end], found[end - count:end])
                for name, count, end in zip(hashes, counts, ends)}
    except (OSError, ValueError, KeyError, EOFError, IndexError, TypeError,
            zipfile.BadZipFile):
        return {}


def write_shard(index, work, shard, entries):
    """Replace one file of the crop index, in one step.

    Args:
        index: The crop index's folder.
        work: Work folder, on the same disk.
        shard: First two characters of its hashes.
        entries: Details by hash. With none, the file is removed.
    """
    if not entries:
        os.remove(shard_path(index, shard))
        return
    names = sorted(entries)
    draft = os.path.join(work, shard + ".npz")
    np.savez(draft, method=np.array(METHOD), hashes=np.array(names),
             counts=np.array([len(entries[n][0]) for n in names], np.int64),
             places=np.concatenate([entries[n][0] for n in names]),
             details=np.concatenate([entries[n][1] for n in names]))
    os.replace(draft, shard_path(index, shard))


def by_shard(hashes):
    """Group hashes by the index file that holds them.

    Args:
        hashes: Image hashes.

    Returns:
        dict[str, list[str]]: Hashes by their first two characters, sorted.
    """
    groups = defaultdict(list)
    for name in sorted(set(hashes)):
        groups[name[:2]].append(name)
    return groups


def missing(index, work, hashes):
    """Print the hashes with no details, and drop details no longer wanted.

    Args:
        index: The crop index's folder.
        work: Work folder.
        hashes: Hashes of every stored image.
    """
    groups = by_shard(hashes)
    for name in os.listdir(index):
        if re.fullmatch(r"[0-9a-f]{2}\.npz", name) and name[:2] not in groups:
            os.remove(os.path.join(index, name))
    for shard, wanted in groups.items():
        entries = read_shard(index, shard)
        kept = {name: entries[name] for name in wanted if name in entries}
        if len(kept) < len(entries):
            write_shard(index, work, shard, kept)
        for name in wanted:
            if name not in kept:
                print(name)


def add(index, work, hashes):
    """Add the details of images to the crop index.

    Args:
        index: The crop index's folder.
        work: Work folder, with their small copies. Those without are left
            out.
        hashes: Their hashes.
    """
    def details_of(name):
        picture = read_picture(work, name)
        return None if picture is None else find_details(picture)

    with ThreadPoolExecutor(THREADS) as pool:
        for shard, names in by_shard(hashes).items():
            fresh = {name: found for name, found
                     in zip(names, pool.map(details_of, names)) if found}
            if fresh:
                write_shard(index, work, shard,
                            {**read_shard(index, shard), **fresh})


def near_pairs(details, queries, alone):
    """Find pairs of alike details.

    Args:
        details: Descriptions of all the details, one per row.
        queries: Numbers of the details to find matches for.
        alone: Whether they are of one image. Every match is then found, by
            comparing them with all others. Otherwise a search tree finds
            most of the nearest few for each.

    Yields:
        tuple[np.ndarray, np.ndarray]: Numbers of the details matched, and
        of what each matches, which may be itself.
    """
    size = ALONE_SIZE if alone else TREE_SIZE
    for start in range(0, len(details), size):
        part = details[start:start + size]
        if alone:
            near = [(queries[m.queryIdx], m.trainIdx + start) for found
                    in cv2.BFMatcher(cv2.NORM_L2SQR).radiusMatch(
                        details[queries], part, NEAR)
                    for m in found if m.distance < NEAR]
            if near:
                yield tuple(np.array(near).T)
            continue
        part = part.astype(np.float32)
        tree = cv2.flann_Index(part, {"algorithm": 1, "trees": 4})
        count = min(NEIGHBOURS, len(part))

        def search(chunk, tree=tree, count=count):
            return tree.knnSearch(details[chunk].astype(np.float32), count,
                                  params={"checks": CHECKS})

        chunks = np.array_split(queries, max(1, len(queries) // 20_000))
        with ThreadPoolExecutor(THREADS) as pool:
            for chunk, (found, apart) in zip(chunks, pool.map(search, chunks)):
                row, col = np.nonzero((apart < NEAR) & (found >= 0))
                yield chunk[row], found[row, col] + start


def place(first, second):
    """Work out how one picture fits over another.

    Args:
        first: Places of the shared details in the first.
        second: Their places in the second, in the same order.

    Returns:
        np.ndarray | None: The 2x3 matrix taking the first to the second, or
        None if too few details agree on one, or it isn't by moving and
        resizing alone.
    """
    matrix, agree = cv2.estimateAffinePartial2D(
        first, second, ransacReprojThreshold=PLACED, maxIters=2000)
    if matrix is None or agree.sum() < ENOUGH:
        return None
    scale = np.hypot(matrix[0, 0], matrix[1, 0])
    turn = abs(np.degrees(np.arctan2(matrix[1, 0], matrix[0, 0])))
    return matrix if 0.2 < scale < 5 and turn <= 3 else None


def match(index, work, hashes, only):
    """Print the pairs of images whose details have one arrangement.

    Args:
        index: The crop index's folder.
        work: Work folder, with a small copy of the one image if it isn't in
            the index.
        hashes: Hashes of the images to compare.
        only: The one image to compare with the others, or None for all.
    """
    entries = {}
    for shard, wanted in by_shard(hashes).items():
        held = read_shard(index, shard)
        entries.update((name, held[name]) for name in wanted if name in held)
    if only and only not in entries:
        picture = read_picture(work, only)
        if picture is not None:
            entries[only] = find_details(picture)
    names = sorted(name for name in entries if len(entries[name][0]) >= ENOUGH)
    if len(names) < 2 or (only and only not in names):
        return
    places = np.concatenate([entries[name][0] for name in names])
    details = np.concatenate([entries[name][1] for name in names])
    owner = np.repeat(np.arange(len(names)),
                      [len(entries[name][0]) for name in names])
    del entries
    queries = np.arange(len(details))
    if only:
        queries = queries[owner == names.index(only)]

    # Each match once, the image with the lower hash first, though it may
    # have been found from both sides
    matches = []
    for one, two in near_pairs(details, queries, bool(only)):
        differ = owner[one] != owner[two]
        one, two = one[differ], two[differ]
        matches.append(np.stack([np.minimum(one, two), np.maximum(one, two)]))
    del details
    one, two = np.unique(np.concatenate(matches, axis=1), axis=1)
    pair = owner[one] * len(names) + owner[two]
    order = np.argsort(pair, kind="stable")
    one, two, pair = one[order], two[order], pair[order]
    starts = np.flatnonzero(np.diff(pair, prepend=-1))
    groups = [(start, end) for start, end
              in zip(starts, np.append(starts[1:], len(pair)))
              if end - start >= ENOUGH]

    def place_group(group):
        chosen = slice(*group)
        return place(places[one[chosen]], places[two[chosen]])

    with ThreadPoolExecutor(THREADS) as pool:
        for (start, _), matrix in zip(groups, pool.map(place_group, groups)):
            if matrix is not None:
                print(names[owner[one[start]]], names[owner[two[start]]],
                      *(repr(float(value)) for value in matrix.flat))


def correlate(first, second, matrix):
    """Compare the part that two pictures share.

    Args:
        first: Shades of grey of the first.
        second: Shades of grey of the second.
        matrix: Takes the first to the second.

    Returns:
        float: Correlation of the shared part, as a percentage; 0 if it is
        too small, too plain, or not alike at all.
    """
    # The one with more detail is scaled down to the other, blurred first by
    # as much as it shrinks
    scale = np.hypot(matrix[0, 0], matrix[1, 0])
    if scale > 1:
        first, second, scale = second, first, 1 / scale
        matrix = cv2.invertAffineTransform(matrix)
    height, width = second.shape
    whole = np.full_like(first, 255)
    if scale < 1:
        blur = 0.5 * np.sqrt(1 / scale ** 2 - 1)
        first = cv2.GaussianBlur(first, (0, 0), max(blur, 0.1))
    moved = cv2.warpAffine(first, matrix, (width, height))
    shared = cv2.warpAffine(whole, matrix, (width, height)) > 250
    if shared.sum() < OVERLAP:
        return 0.0
    # A slight blur, so that compression and small misfits matter less
    one, two = (cv2.GaussianBlur(p, (0, 0), 1.2)[shared].astype(float)
                for p in (moved, second))
    if one.std() <= 3 or two.std() <= 3:
        return 0.0
    return max(0.0, 100 * float(np.corrcoef(one, two)[0, 1]))


def score(work, candidates):
    """Print the score of each candidate, in the order given.

    Args:
        work: Work folder, with the small copies of the images. Candidates
            without both are left out.
        candidates: Lines printed by match.
    """
    def score_line(line):
        one, two, *numbers = line.split()
        first, second = read_picture(work, one), read_picture(work, two)
        if first is None or second is None:
            return None
        matrix = np.array(numbers, float).reshape(2, 3)
        return f"{one} {two} {correlate(first, second, matrix):.1f}"

    with ThreadPoolExecutor(THREADS) as pool:
        for text in pool.map(score_line, candidates):
            if text:
                print(text)


def main(args):
    """Carry out one of the steps in the module's description.

    Args:
        args: The step's name, then its folders and any hash.
    """
    # Ctrl-C ends it silently, as it does SIL
    signal.signal(signal.SIGINT, signal.SIG_DFL)
    # Threads are used for whole pictures instead
    cv2.setNumThreads(1)
    cv2.setRNGSeed(1)
    step, *rest = args
    lines = [line for line in sys.stdin.read().splitlines() if line]
    if step == "missing":
        missing(*rest, lines)
    elif step == "add":
        add(*rest, lines)
    elif step == "match":
        match(rest[0], rest[1], lines, rest[2] if len(rest) > 2 else None)
    elif step == "score":
        score(*rest, lines)
    else:
        sys.exit(f"cropMatch.py: no such step: {step}")


if __name__ == "__main__":
    main(sys.argv[1:])
