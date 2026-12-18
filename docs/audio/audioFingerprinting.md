Working notes on acoustic fingerprints for audio: finding the same
recording in two different files. Not a requirement yet.

Status: **deferred** (decided 2026-12-18). When built, it is an
**informative** feature: it points out likely duplicates to the user, and
never refuses, replaces or halts a load. Exact duplicates are found sooner
and more cheaply by the audio ID ([audioRequirements.md](audioRequirements.md),
AUD-02), which is a `DUPE` as for images.

# What a fingerprint is

Chromaprint (the fingerprint behind AcoustID) turns decoded audio into a
sequence of 32-bit values, about 8 a second (one per 0.124 s frame). Two
tracks are compared by sliding one against the other and, at the best
alignment, counting the share of bits that differ:

* Near 0%: the same audio (a re-encode, another format)
* Around 10-20%: the same recording, mastered or edited differently
* Near 50%: unrelated (chance)

No new package is needed: ffmpeg's own muxer writes it.

```bash
ffmpeg -i FILE -map 0:a -f chromaprint -fp_format raw -    # 32-bit values
ffmpeg -i FILE -map 0:a -f chromaprint -fp_format base64 - # compressed text
```

`fpcalc` (package `libchromaprint-tools`, 1.5.1) does the same, if ever
wanted. Neither tool compares fingerprints: comparison is SIL's to write.

# Measurements (2026-12-18)

On the 33 MP3 and Ogg samples (task 1), all 528 pairs, at the best
alignment:

| Pair | Differing bits |
|---|---|
| CD rip "Shadows of the Night" vs the same re-encoded to MP3 (LAME `-q:a 6`) | 1.2% |
| CD rip vs Amazon "Shadows Of The Night" (262 s vs 218 s) | 13.7% |
| Studio "Hell Is for Children" vs the live "Suffer the Little Children - Hell Is for Children" | 42.7% |
| Every other pair, with at least 60 s of overlap | 42.6% to 50% |

* Only the two Shadows tracks matched. With a minimum overlap of 15 s, the
  lowest unrelated pairs fell to 38%, from short overlaps at the very ends
  of tracks. A minimum of 60 s, or half the shorter track, removed those
* **The Shadows pair is not a tempo change.** Compared in 20 s windows,
  the best alignment stays at 0 or -1 frames over the whole 215 s of the
  shorter track, at 10-19% a window. The Amazon track is the same
  recording, mastered differently, ending 44 s sooner (an earlier fade or
  a single edit)

# What it can and can't match

| Case | Matched? |
|---|---|
| Re-encode, another bitrate | yes (about 1%) |
| Another format (MP3, Ogg, FLAC, AAC) | yes: the fingerprint comes from decoded audio |
| Silence or extra material before or after (one track inside another) | yes: the alignment finds it |
| Different master or edit of one recording | yes, less closely (13.7% here) |
| Changed speed or pitch | no: the frames drift out of step. Like a non-trivial crop for images |
| Live performance by the same artist | no (42.7%) |
| Cover by another artist | no. Cover-song detection is research software, not in the Ubuntu repositories |

Chromaprint matches **recordings**, not **songs**. "Same song, another
recording" is left to metadata (title and artist) and to the user.

# Cost

* Making a fingerprint decodes the track: about 1 s a track (0.9 to 1.1 s
  measured)
* Size: about 7 KB raw or 6.4 KB as base64 text for a 223 s track; 3.4 KB
  for its first 120 s (AcoustID fingerprints only the first 120 s). For
  10,000 tracks, 34 to 64 MB
* Comparing a pair at every alignment: 1.1 s in plain Python, 90 ms with
  numpy. Both are test-time tools only (TECH-01). A bash / awk version
  would be slower still
* Comparing a new track against every stored one grows with the library:
  at 90 ms a pair, 10,000 tracks is 15 minutes for each new track. That is
  too slow for every load

# Suggested design, for when it is built

* **Find candidates with an index, then align only those.** Take a few
  bits from each fingerprint value (e.g. the top 20) as lookup keys. Tracks
  sharing many keys with the new one are candidates: `sort`, `join` and
  `uniq -c` find them, and the difference in position between shared keys
  gives the alignment. At 13.7% differing bits spread evenly, about 5% of
  20-bit keys would still match exactly: about 90 for a 215 s track, all at
  one alignment. Two unrelated tracks share a few keys by chance, at
  scattered alignments. (An estimate, not measured.) This is how AcoustID works, and keeps
  each lookup about constant as the library grows
* **Rule:** at most about 25% differing bits over at least 60 s, or half
  the shorter track. Measured: 13.7% for the match, 42.6% for the closest
  unrelated pair
* **Outcome:** the load stores the track as usual (`ADDED`) and adds a note
  naming the stored track it resembles and how closely. It could also go
  in the load report and in `CHECK`. A later option could replace the
  stored copy with the better one, as `KEEPLARGER` does for images (higher
  bitrate, or lossless)
* **Where kept:** a fingerprint can be made again from the stored file at
  any time. So it could be a cache kept out of git and rebuilt by
  `REBUILD` (about 3 hours for 10,000 tracks), rather than a large file
  merged by git. The lookup keys alone are smaller, and could be kept in
  git if wanted
* **Optional:** AcoustID / MusicBrainz lookup of untagged tracks (needs the
  network, and `TOR` as for URLs). Later, if ever
