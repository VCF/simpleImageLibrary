Working notes for turning the audio proposal into requirements: the
decisions made and still to make, what is not yet ready, and (at the end)
draft requirements. Once the requirements are written into
`docs/requirements.md`, this file can be removed or reduced to a pointer.

Status: **in progress**. Foundations settled 2026-12-18; drafts for an MVP
of loading audio (AUD-01 to AUD-03 and the lines they add to existing
requirements) are at the end, ready for review. Revised the same day: metadata updates allowed,
commercial audio kept out of git, the ID defined by SIL's own rule, and
`REFETCH` for audio. Also drafted: extracted tags (TAG-04, with `|`
fallback), the audio fields (TAG-05) and source fields (TAG-06,
`CLEANUNDERSCORE`), ready for review. They span all media, so they merge
into `docs/requirements.md` with the first group that uses them. Then
automatic tags (TAG-07: `AUTOTAG`, `AUDIOAUTOTAG`, `IMAGEAUTOTAG`), and
queueing field tags in WebSIL (WEB-33), drafted for review. Then automatic
names (REQ-17: `AUTOTITLE`, `AUDIOAUTOTITLE`, `IMAGEAUTOTITLE`), which AUD-03
now relies on for naming audio, so the MVP needs the field mechanism too.
Then, from three Free Music Archive (FMA) samples: licence notices kept like
store identifiers, more ignored names (`TDAT`, `id3v2_priv.*` by prefix), how
metadata is read, and NFC before cleaning names and tags

# Using this file

* A scratch space tracked in git: guidance stays at the top, and draft
  requirements are built at the end, under "Draft requirements"
* Requirement IDs:
  * A new, audio-only requirement is `AUD-##`
  * One that extends an existing requirement keeps that ID (e.g. `REQ-10`
    for git), and gives only the lines to add or change
  * One that fits an existing category better takes that prefix and its next
    free number, e.g. `WEB-34` onward for playback in WebSIL (`WEB-33` is
    drafted for fields)
* Merging into `docs/requirements.md`: a group at a time, just before it is
  implemented. `make trace` reads only `docs/requirements.md`, so tests
  tagged with an ID still here would show as tagging an unknown requirement.
  Merging one group at a time keeps this file small to re-read while the
  rest is being worked out, and the large file is changed in small, targeted
  edits rather than read whole. Once merged, a group here is reduced to a
  pointer

# Implementation plan (settled 2026-12-18)

The MVP is built in three steps, each merged into `docs/requirements.md` just
before it is built, with its tests:

1. **Fields on images** (built 2026-12-18): NFC, the field mechanism (TAG-04),
   source fields (TAG-06, `CLEANUNDERSCORE`), `BADTAGFIELD`, automatic tags
   (TAG-07) and names (REQ-17), and the README's package list with its test.
   All six automatic parameters exist, but `AUDIOAUTOTAG` and
   `AUDIOAUTOTITLE` default to empty until step 3
2. **Audio storage:** AUD-01, AUD-02, REQ-09 (`CHECK`, `REBUILD`), REQ-10
   (`images/.gitignore`), REQ-11, REQ-14, REQ-15, the `BUILDWEB` guard
   (WEB-01), TECH-02's test clips
3. **Audio fields:** TAG-05, the audio defaults of TAG-07 and REQ-17, AUD-03

Also decided: metadata is read with ffprobe `-of compact` (TAG-04); `perl` is
checked by its module (`perl -MUnicode::Normalize -e1`), as `perl-base` gives
the command alone; the draft commercial markers (REQ-10) are accepted for
the MVP. Full wording in `audioLibrary.md`, "Settled questions".

# Read first

1. [audioLibrary.md](audioLibrary.md): the proposal, then the findings of
   task 1 (metadata), task 2 (playback in WebSIL) and task 3 (review). Its
   problem numbers (C1-C3, H1-H6, M1-M6, L1-L2) are used here. The proposal's
   storage layout is superseded (see below)
2. The "Settled questions" at the end of `audioLibrary.md`: already
   decided, not to be reopened without reason
3. [audioFingerprinting.md](audioFingerprinting.md): acoustic fingerprints,
   deferred
4. `docs/requirements.md` sections the audio work touches (under "Existing
   requirements to amend" below)
5. `docs/conventions.md`, for how requirements, parameters and tests are
   tied together

# Method

* Settle the questions one or a few at a time with the user. Later questions
  depend on earlier answers
* Record each decision in `audioLibrary.md` under "Settled questions", dated
* Write requirements only once the questions they depend on are settled.
  A draft for one group can be reviewed before the next is started
* Keep requirements in the style of `docs/requirements.md`: an
  `<a id="...">` anchor, a `# ID Title` heading, short bullets, links to
  other requirements as `[REQ-05](#req-05)`. New parameters also get a
  section in `docs/parameters.md`, and new outcomes their place in REQ-08
* Tests tag requirement IDs (`# bats file_tags=`, `@pytest.mark.req`), and
  `make trace` reports any requirement without tests. So each new ID will
  need tests before `make trace` is clean again: keep IDs few and broad
  rather than many and thin

# Settled on 2026-12-18 (summary)

Full wording in `audioLibrary.md`, "Settled questions".

* Audio is stored in `images/` as images are, `images/xx/<id>.<suffix>`,
  named by a SHA-1 of the audio stream. No `audio/` folder, no path index;
  browsing is through the existing tags. `images/` keeps its name
* Names are REQ-16's, from the title, with its characters, cleaning and
  library-wide `~N` numbering, across images and audio alike
* Exact duplicates by ID are a `DUPE`; fingerprints deferred, informative only
* `CHECK` verifies audio with ffmpeg
* Album art lives inside the audio file
* SIL may update a file's metadata (tags, art), as long as it keeps to the
  store's licence: store identifiers (e.g. Amazon's UITS frame) are never
  removed or changed. Purchased files come with art, so this isn't needed
  yet. Nor are copyright and licence notices (eg a Creative Commons licence in
  `TCOP`), which Bandcamp's terms and Creative Commons licences require to be
  kept intact (added the same day, from the FMA samples)
* Commercial audio is kept out of git (draft below, REQ-10)
* A plain-folder export (like `MAKEGIF`) and automatic artist / album tags
  come later

So these review questions are closed or moot: identity (C1), the index,
name rules (H1), moves (C3), drift (H4), cleanup of stored names (H3),
tag link names (C2), the shared tag tree, and duplicates. H6 (recognizing
audio) is drafted in AUD-01.

# Not yet ready for a requirement

Points raised but not settled. None of them blocks the MVP drafts below.

* **Album art inside the file.** Updating metadata is now allowed (settled
  above); purchased files already carry art, so this is for files without it
  (e.g. the CD rip's `folder.jpg`). Tested 2026-12-18, with ffmpeg alone, no
  new package:
  * MP3, FLAC, M4A: added as a cover-picture stream (`-disposition:v
    attached_pic`), without re-encoding
  * Ogg Vorbis and Opus: ffmpeg 6.1 can't add a picture stream to Ogg
    ("Unsupported codec id"), but Ogg has a standard place for art: a Vorbis
    comment `METADATA_BLOCK_PICTURE`, holding a FLAC picture block (type 3
    for a front cover, MIME type, size, then the image) in base64. SIL builds
    the block with `printf` and `base64`, and ffmpeg writes it from an
    `ffmetadata` file, since a cover is too large for a command-line
    argument (311 KB of text for a 233 KB JPEG). The file's own tags must be
    written back with it (`-map_metadata 0:s:a:0` into the same file),
    otherwise they are lost; `-metadata:s:a:0 encoder=` stops ffmpeg adding
    its own. ffprobe then shows the cover as an attached picture, and
    extracting it gives back the same JPEG byte for byte
  * In every case the audio ID stayed the same, so the stored name and
    `CHECK` are unaffected; the file's `sha1sum` changes
  * Amazon's UITS frame survived ffmpeg rewriting an MP3's tags unchanged. But
    ffmpeg drops the ID3v1 trailer unless given `-write_id3v1 1`
  * (Other tools, not needed: `vorbiscomment` in `vorbis-tools`, `metaflac`
    in `flac`, `opustags`, `kid3-cli`)
  * WebSIL can't read art from inside a file (`file://` refuses `fetch`), so
    `BUILDWEB` would extract a copy for the page's icons into `web/`, kept
    out of git and remade from the files
* **Git (H5).** Commercial audio is kept out of git (draft REQ-10 below).
  Still open:
  * The size of everything else (git keeps every version). Options in
    `audioLibrary.md` H5 (git-annex, Git LFS, separate libraries, as is)
  * A user whose git remote is only their own backup loses commercial files
    from it. A parameter to turn the rule off for a library may be wanted
  * Is a Bandcamp file commercial? Its comment names the store, but free
    downloads carry the same comment. The draft counts it, to be safe
  * Markers for other stores (e.g. iTunes `ownr` / `apID`) can't be tested
    without a sample
  * FMA files aren't commercial: their comment names `freemusicarchive.org`,
    which isn't a marker, so they go into git. That suits the three samples,
    under CC BY-NC-SA 3.0 US (sharing allowed if not commercial, notices
    intact), but FMA tracks carry each artist's own licence, and some don't
    allow sharing. Whether to judge "shareable" by licence (eg a
    `creativecommons.org` licence in `TCOP`) rather than by store is open.
    Sharing by store marker alone is a guard against accidents, not a
    licence check
  * FMA's terms (s.6(e), read 2026-12-18) forbid "automated requests" to the
    site, and s.6(d) "deep links" to its MP3 files from other sites. A manifest
    of many FMA URLs, or a `REFETCH` of them, could count as the first. A note
    in the manual, at least
* **Metadata file.** The MVP reads only the title. Since stored files are
  unchanged, all other metadata (artist, album, track and disc, year,
  genre, duration) can be read from the store at any time. So a metadata
  file for WebSIL and automatic tags can come later and be built from the
  stored files. The captured / ignored field list and the report of unknown
  keys (names only, never values: M6) belong with it. The source file's own
  modification time (M1), lost once stored, is covered by a requirement the
  user has pending
  * FMA files keep their licence in `copyright` (`TCOP`), eg "Attribution-
    Noncommercial-Share Alike 3.0 United States: http://creativecommons.org/
    ...". It was left out of TAG-05 as free form and often empty, but here it
    is meaningful: a candidate for a later `@License` field, or for judging
    what may be shared (Git, above)
* **Automatic artist and album tags** (next session): reserved top levels
  or not, the track artist (settled 2026-12-17), artist spellings and
  aliases (H2), `feat.`, and whether they count for `Untagged` (M2)
* **The ID no longer depends on ffmpeg's version for MP3 and FLAC.** The draft
  AUD-02 defines the ID by which bytes it covers. Tested 2026-12-18: for all
  18 MP3 samples and generated FLAC, ffmpeg's `-f hash` gives exactly the
  SHA-1 of those bytes, so the two methods agree, and SIL can compute MP3 and
  FLAC IDs itself with `head`, `tail`, `od` and `sha1sum`. Still open:
  * Ogg, MP4 and WebM interleave audio with their own framing, so their IDs
    come from ffmpeg. Committed test clips with pinned IDs catch a change.
    The Ogg demuxer is simple and long stable, so the risk is low
  * Untested MP3 variants: APE tags before the ID3v1 trailer, Fraunhofer's
    `VBRI` header in place of `Xing`, junk between frames, and ID3v2.4's
    footer and appended tags (none in the sample)
  * Tested 2026-12-18 with the three FMA samples, where SIL's rule and
    ffmpeg's agree: ID3v2.4 tags, a file with no ID3v1 trailer, CBR 320 kb/s
    files with no `Xing` / `Info` header (so no frame is left out), and an old
    LAME's `Info` header
  * If the rule ever has to change, an ID version recorded in the library
    (like `images/layout.txt`) would make the change a `REBUILD`, as a layout
    change is
* **Feedback for extracted tags** (TAG-04, backlog): the guidance for an
  unsupported `@` field should end by saying where to ask for a new field, or
  for a file's name to be read as a supported field (eg an issues page). Where
  SIL takes feedback isn't decided
* **A better-tagged local copy** of a stored track has the same ID, so it is
  a `DUPE` and discarded. Replacing the stored file with it could be an
  option, as `REFETCH` does for a URL (draft AUD-02)
* Smaller points, to confirm while writing the later groups:
  * M4: document `./` for file names shaped like `NAME=VALUE` or in quotes
  * M5: mention `SHARED` for libraries read by a media server
  * L2: confirm in a real browser that the next track can start from `ended`
    before the player bar requirement is final

# Requirements still to write

IDs are placeholders.

| Draft ID | Covers | Depends on |
|---|---|---|
| AUD-04 Audio metadata | the metadata file, captured / ignored fields, unknown keys, file date | above |
| AUD-05 Artist aliases | spellings and aliases of artists (H2), `feat.`; the fields themselves are drafted as [TAG-05](#tag-05). Example: an FMA file's artist is `Binärpilot` and its album artist `Binaerpilot`; matching that treats `ä`, `ae` and `a` alike could suggest aliases | TAG-05 |
| AUD-06 Album art | art inside the file, adding art, copies for WebSIL | above |
| AUD-07 Exporting to a plain folder | like `MAKEGIF`: no symlinks, names safe for FAT32, numbered for play order, optional transcoding, optional ASCII names (`Binärpilot` to `Binarpilot`) for players that can't show accents | – |
| AUD-08 Rendering MIDI | optional `fluidsynth`, renders in `web/render/`, out of git | task 2 |
| – Acoustic fingerprints | [audioFingerprinting.md](audioFingerprinting.md) | deferred |
| WEB-34.. Playing audio | player bar and playlist, By Album, Album order, type filter groups, release year filter, Media Session, slideshow with audio, no true gapless, `web/audioData.js` | AUD-04 |
| REQ-10 Git | per H5 | above |

Task 2's "Needs a requirement" list in `audioLibrary.md` maps onto the
WebSIL rows; check it off as each is written.

# Existing requirements to amend

Drafted below for the MVP: REQ-05, REQ-08, REQ-09, REQ-10, REQ-11, REQ-14,
REQ-15, REQ-16, WEB-01, TECH-02. REQ-17 (automatic names) is new, beside
REQ-16. TAG-02 and TAG-03 apply to audio unchanged
(AUD-02). Still to do with the later groups:

* **REQ-03 / REQ-04:** nothing in the MVP (audio arrives as images do); later
  perhaps sites that serve audio
* **REQ-06:** manifests, for any new parameters
* **REQ-10:** git: the rest of H5
* **REQ-13:** permissions apply to audio as stored files: likely no change
* **TECH-01:** `perl` joins the dependencies, for NFC
  ([REQ-16](#req-16-audio)); not drafted as its own block
* **WEB-15, WEB-16, WEB-18, WEB-23, WEB-27:** type filter, sort, layouts,
  queue and manifest identity, operation tags

# Constraints to keep in mind

* TECH-01: repository tools only; ffmpeg / ffprobe are already
  dependencies and cover nearly everything (metadata, IDs, art,
  fingerprints, loudness). Python is test-only: no `mutagen` or `mido` at
  run time
* WEB-01: no JavaScript libraries, no server; the page reads nothing but
  SIL's data files (task 2: `file://` refuses `fetch`)
* SIL is public: defaults must suit FAT32 / exFAT sticks, Macs and Windows
  clones (case-insensitive names, refused characters), not only ext4 / NFS
* Purchased music must never enter SIL's own repository, e.g. as test files
* Metadata may be written into files, keeping to each store's licence (never
  remove or change store identifiers, or copyright and licence notices).
  Tracker modules are later scope

# Draft requirements

Ready for review: enough to build an MVP that loads, stores, names, tags,
checks and removes audio files. WebSIL leaves audio out until WEB-34 onward.

<a id="aud-01"></a>
# AUD-01 Audio files

Audio files are loaded wherever images are: local files, URLs, manifests and
hashes ([REQ-03](#req-03))

* The format is judged from content, never from the file or URL suffix, as
  for images ([REQ-05](#req-05)). `file --mime-type` gives the container
  first, and ffprobe then confirms a readable audio stream
  * A container with a video stream is a video ([REQ-05](#req-05)), even
    with sound, unless its only video is a cover picture (disposition
    `attached_pic`, as MP3, FLAC and M4A files carry art). Otherwise a file
    with an audio stream is audio. So an audio-only MP4 or WebM, which `file`
    calls `video/mp4` or `video/webm`, is audio
* Supported, with the suffix each is stored with:

  | `file --mime-type` | Container | Codecs | Suffix |
  |---|---|---|---|
  | `audio/mpeg` | MP3 | MP3 | `.mp3` |
  | `audio/ogg` | Ogg | Vorbis, FLAC | `.ogg` |
  | `audio/ogg` | Ogg | Opus | `.opus` |
  | `audio/flac` | FLAC | FLAC | `.flac` |
  | `audio/x-m4a`, `video/mp4` | MP4 | AAC, ALAC | `.m4a` |
  | `video/webm` | WebM | Opus, Vorbis | `.weba` |
  | `audio/x-wav` | WAV | PCM | `.wav` |

  * Audio suffixes differ from those of images and videos, so anything
    walking the library can tell audio from video by suffix alone: an
    audio-only MP4 is `.m4a`, never `.mp4`
* Not supported for now (`UNSUPPORTED`, [REQ-08](#req-08)): MIDI
  (`audio/midi`; later, AUD-08), tracker modules (`audio/x-mod`; later scope),
  and any other audio, e.g. raw AAC (`audio/x-hx-aac-adts`)
* A file that is audio by its MIME type, but has no readable audio stream,
  or whose ID ([AUD-02](#aud-02)) can't be computed, is `BADIMAGE`
* Audio is stored as loaded: never shrunk or converted. Its metadata changes
  only when SIL is asked to change it (a later requirement), and never a
  store's identifiers or a copyright or licence notice (eg `TCOP`, or a
  comment naming the licence). `SHRINK`, `SHRINKVID`, `FLATTEN` and `KEEPLARGER` don't
  apply to it
  ([REQ-07](#req-07)), and `THRESHOLD` doesn't, as audio is matched by ID
  rather than by fingerprint

<a id="aud-02"></a>
# AUD-02 Audio identity and storage

Each stored audio file has one identifier, its **ID**: a SHA-1 of its audio
stream, not of the whole file

* The ID is a SHA-1, as 40 lower-case hex characters, of the file's audio
  data, without its tags or cover art. So it stays the same when a file is
  retagged, its art is added or removed, or its ID3 version changes, while
  its `sha1sum` changes each time. Which bytes count is SIL's rule, not a
  tool's, so a new tool version can't change an ID:
  * MP3: the bytes after an ID3v2 tag and before an ID3v1 trailer, leaving
    out the first frame if it is a `Xing` / `Info` header (it holds the
    encoder's summary, not audio). Computed by SIL itself (`head`, `tail`,
    `od`, `sha1sum`)
  * FLAC: the bytes after the metadata blocks (where its tags and pictures
    are). Computed by SIL itself
  * Ogg, MP4, WebM and WAV: the audio packets in order, without the codec's
    header packets: `ffmpeg -i FILE -map 0:a -c copy -f hash -hash sha160
    -`. For MP3 and FLAC this gives the same ID as the rules above
* Stored as images are ([REQ-05](#req-05)): `images/xx/<id>.<suffix>`, where
  `xx` is the first two characters of the ID and the suffix is from
  [AUD-01](#aud-01), eg `images/f1/f1d2d2f924e986ac86fdf7b36c94bcdf32beec15.mp3`
* An ID has the same form as an image hash, and is used wherever a hash is: a
  hash URI ([REQ-03](#req-03)), the load report, `sources.txt`,
  `names.txt`, `COPY` and `MOVE` ([REQ-14](#req-14)), and `REMOVE` and
  `UNTAG` ([REQ-11](#req-11))
* A file whose ID is already stored, under any suffix, is a `DUPE`
  ([REQ-08](#req-08)) of it: the stored file is kept, and remaining
  operations (eg tagging) apply to it. Audio is never compared by
  fingerprint, and has no line in `images/fingerprints.txt`
* Sources are recorded as for images ([REQ-05](#req-05)): a URL as given, a
  local file as `file:<name>`. A URL already recorded is a `DUPE` without
  being downloaded
* Tags work as for images: tag links in `tags/`, a date tag for the day it was
  first stored ([TAG-02](#tag-02)), and `Untagged` while it has no other tag
  ([TAG-03](#tag-03)). Images and audio share one tag tree
* `CHECK` and `REBUILD` verify and rename audio by its ID
  ([REQ-09](#req-09))
* `REFETCH` ([REQ-05](#req-05) and `parameters.md`):
  * With `REFETCH` on, an audio URL already recorded as a source is
    downloaded again and identified by ID, as any new file is: `ADDED` or
    `DUPE`
  * `REFETCH` of an audio ID downloads it again from its recorded URL
    sources, chosen as for images. Local sources are skipped, as they are
    recorded by name only; with no URL source it is `NOSOURCE`
  * A download with the same ID that is identical to the stored file is a
    `DUPE`, and nothing changes. One with the same ID but different bytes
    (e.g. new tags or art) replaces the stored file, which keeps its ID,
    name, tags and date: `REFETCHED`. The replaced file is kept in
    `replacedWithHigherRes/` and logged in `ReplacedImages.tsv`, as for
    images
  * A download with a different ID is `NOMATCH`, and nothing changes: without
    fingerprints SIL can't tell a better copy of the same recording from
    different audio. Once fingerprints exist
    ([audioFingerprinting.md](audioFingerprinting.md)), a close match could
    replace it instead

<a id="aud-03"></a>
# AUD-03 Audio names

A newly stored audio file is named after its title, so its tag links read as
the song rather than the ID

* Audio is named by automatic names ([REQ-17](#req-17)), whose default for
  audio, `AUDIOAUTOTITLE=@Title|@BaseName`, gives its title, or else its
  source's file name. The name is kept in `images/names.txt` and given to
  every tag link, as with `NAME` ([REQ-16](#req-16)), eg
  `tags/Driving/Shadows of the Night.ogg`
* The title is read with ffprobe from the file's tags (MP3 `TIT2`, Vorbis
  `TITLE`, MP4 `©nam`), as `@Title` ([TAG-05](#tag-05)). Ogg keeps tags on the
  audio stream rather than on the file, so both are read
* The base name is the file name its source gives (a local file, or the last
  part of a URL's path), without its suffix: `@BaseName`
  ([TAG-06](#tag-06)). With `CLEANUNDERSCORE`, its underscores become spaces
* Images and audio share one set of names: a `Joy.jpg` and a `Joy.mp3` become
  `Joy~1` and `Joy~2`. Several in one tag folder (`Joy~1.ogg`, `Joy~2.ogg`),
  or many `Intro~N`, are accepted; the user can rename, eg `NAME=The Last
  Stand - Intro`
* So the MVP needs REQ-17 and the field mechanism of TAG-04, with `@Title`
  ([TAG-05](#tag-05)) and `@BaseName` ([TAG-06](#tag-06))

<a id="tag-04"></a>
# TAG-04 Extracted tags

Merged into `docs/requirements.md` (step 1, 2026-12-18). Left for step 3, with
the audio fields:

* Audio's metadata function: ffprobe `-of compact`, reading the file's tags
  and the audio stream's, never a cover picture's stream (eg its `comment=Cover
  (front)`). Check how it shows the NUL bytes of a `PRIV` frame
* `fileKind` gains the audio suffixes (AUD-01), so `Audio` fields apply

<a id="tag-05"></a>
# TAG-05 Audio tag fields

The first fields for extracted tags ([TAG-04](#tag-04)), for audio files:
`TAG=Music/@Artist/@Album` files a song by its artist and album

* Ten fields, in the context `Audio`:

  | Field | Requested as |
  |---|---|
  | Artist | `@Artist` |
  | Album Artist | `@AlbumArtist` |
  | Album | `@Album` |
  | Disc | `@Disc` |
  | Track | `@Track` |
  | Title | `@Title` |
  | Genre | `@Genre` |
  | Composer | `@Composer` |
  | Published Year | `@PublishedYear` |
  | Original Year | `@OriginalYear` |

* **Artist** is the track artist (MP3 `TPE1`, Vorbis `ARTIST`): on a
  compilation each song goes under its own performer. Joint credits
  ("Eurythmics, Annie Lennox, Dave Stewart") are kept as one value; aliases
  (H2) are a later requirement
* **Album Artist** is the artist of the whole album (MP3 `TPE2`), eg
  "VARIOUS ARTISTS" on a compilation. Many files lack it: `@AlbumArtist|@Artist`
  ([TAG-04](#tag-04)) keeps an album together under one name where it can
* **Album** is used as it is, edition and all: "Greatest Hits (2024
  Remaster)" stays apart from "Greatest Hits"
* **Track** and **Disc** are numbers, without the album's total
  * Read by `audioNumber` (in `src/audio.sh`): a value starting with digits
    gives that number, without leading zeros, eg `3` from `3/12` or `03`.
    Anything else (eg a vinyl side's `A1`) is `Unknown Track` or `Unknown
    Disc`, with a note
  * A track is given at least two digits (`03`, `12`, `104`), so tag folders
    sort in album order in a file manager, as Amazon's file names do. A disc
    is not (`1`, `2`): few sets reach ten
  * Both are meant to be combined with other fields, eg `@Disc-@Track
    @Title` gives `2-07 Summer of 69`. On its own, a level of `01`, `02` from
    every album means little
* **Title** is read from the same tags as the file's name
  ([AUD-03](#aud-03)), but is never replaced by the source's file name: a file
  with no title tag is `Unknown Title`. `@Title|@BaseName`
  ([TAG-06](#tag-06)) gives the file name instead
* **Genre** is used as the file gives it, a store's category in purchases
  ("Rock", "Dance & DJ"). ffprobe shows an ID3v1 genre number (`(17)`) by its
  name (`Rock`), so SIL needs no map (tested 2026-12-18). Several genres in
  one value ("Rock; Pop") are kept as one, cleaned to `Rock Pop`
* **Composer** is used as it is. Amazon gives one name even for songs with
  several writers
* **Published Year** is the year of this edition, from the file's date. It may
  be a reissue's (Boston's 1976 debut says 2014), not the first release's
* **Original Year** is the year of the first release, where the file records
  it (mostly files tagged by MusicBrainz Picard). None of the sample files
  has it. `@OriginalYear|@PublishedYear` gives the best year the file has
* Both years are read by `audioYear` (in `src/audio.sh`): a value starting
  with four digits gives those digits, eg `1989` from `1989-10-10` or iTunes'
  `2014-01-01T08:00:00Z`. Anything else is `Unknown Published Year` or
  `Unknown Original Year`, with a note
* Each field is read from the file's tags and its audio stream's tags, as
  ffprobe gives them ([AUD-03](#aud-03): Ogg keeps tags on the stream). When
  both hold a value, the file's is used
* The rows these add to `src/tagFields.tsv`, sources in order of preference:

  | Context | Field | Sources |
  |---|---|---|
  | Audio | Artist | `artist`, `TPE1`, `©ART` |
  | Audio | Album Artist | `album_artist`, `albumartist`, `album artist`, `TPE2`, `aART` |
  | Audio | Album | `album`, `TALB`, `©alb` |
  | Audio | Disc | `disc`, `discnumber`, `TPOS`, `disk` |
  | Audio | Track | `track`, `tracknumber`, `TRCK`, `trkn` |
  | Audio | Title | `title`, `TIT2`, `©nam` |
  | Audio | Genre | `genre`, `TCON`, `©gen`, `gnre` |
  | Audio | Composer | `composer`, `TCOM`, `©wrt` |
  | Audio | Published Year | `date`, `year`, `TDRC`, `TYER`, `©day` |
  | Audio | Original Year | `originaldate`, `originalyear`, `TDOR`, `TORY` |

  * ffprobe gives the first source in each row for MP3, Ogg Vorbis, Opus,
    FLAC, M4A and WebM alike (tested 2026-12-18 with ffmpeg 6.1: it renames
    `TPE1`, `TPE2`, `TPOS`, Vorbis `TRACKNUMBER`, `ALBUMARTIST` and
    `DISCNUMBER`, MP4 `©ART` and so on). The raw names after it are there for
    a reader that doesn't rename them, and so that `@TPE1` suggests
    `@Artist` ([TAG-04](#tag-04))
  * Passed through unrenamed, and found as names match without regard to
    case: Vorbis `DATE`, `YEAR`, `ORIGINALDATE` and `TRACKTOTAL`; ID3 `TDOR`
    (v2.4) and `TORY` (v2.3); and Picard's `TXXX:originalyear`, shown as
    `originalyear`
* The row this adds to the ignore list, `src/tagFieldsIgnored.tsv`
  ([TAG-04](#tag-04)):

  | Context | Sources |
  |---|---|
  | Audio | `encoder`, `major_brand`, `minor_version`, `compatible_brands`, `handler_name`, `vendor_id`, `language`, `duration`, `tracktotal`, `totaltracks`, `disctotal`, `totaldiscs`, `TDAT`, `id3v2_priv.*` |

  * These are ffmpeg's own technical tags, track and disc totals (`Track` and
    `Disc` keep only the number), and ID3 `PRIV` frames by prefix: Amazon's
    purchase record, whose value must never be shown (REQ-10 draft), and
    Windows Media Player's `PeakValue` and `AverageLevel` (FMA samples)
  * `TDAT` is ignored, and is never a source for a year. In the FMA samples
    (ID3v2.4) ffprobe shows a full timestamp under it, a copy of `date`. In
    ID3v2.3 it is the day and month as `DDMM`, four digits that `audioYear`
    would read as a year (`1002`)
  * The `date` itself may be a time of upload rather than of release: FMA
    gives `2017-02-10T15:08:16`. Its year is still the Published Year
* Tests use ffmpeg-generated clips in each format above, tagged with
  `-metadata`, plus clips given raw names (Vorbis `TRACKNUMBER`, `TRACKTOTAL`,
  `DATE`, `ORIGINALDATE`; ID3 `TDOR`, `TORY`), and clips lacking each field.
  Also: ID3v2.3 and v2.4 clips with a `TDAT` and no date (no Published Year),
  a multi-line comment, a `PRIV` frame and a cover picture with its own
  `comment`, none of which may reach a field or the list of unsupported
  fields

Seen in the sample (task 1) and deliberately not fields: `copyright` (`TCOP`,
free form, often empty in purchases; FMA files keep their licence there, a
candidate for a later field), `comment` (a store URL or Amazon's Song ID),
`performer` (`TPE3`, empty or wrong), `TSRC` (ISRC), MusicBrainz IDs, sort
names (`ARTISTSORT`, `ALBUMARTISTSORT`) and `DISCID`. They are not ignored
either, so they are still listed as unsupported fields in the file. Whether
some join the ignore list is for the metadata requirement (AUD-04)

<a id="tag-06"></a>
# TAG-06 Source tag fields

Merged into `docs/requirements.md` (step 1, 2026-12-18), with `CLEANUNDERSCORE`
in `parameters.md`. Its mention of an audio file's default name comes with
AUD-03 (step 3)

<a id="tag-07"></a>
# TAG-07 Automatic tags

Merged into `docs/requirements.md` (step 1, 2026-12-18), with all three
parameters. Left for step 3: `AUDIOAUTOTAG`'s default,
`Audio/@Artist/@Album,Audio/Year/@OriginalYear|@PublishedYear` (empty until
then), its `templates/sil.conf` example, and writing `AUDIOAUTOTAG=` in the
`.err` file when the default was cleared (`logSettings` writes only values
that aren't empty)

<a id="req-17"></a>
# REQ-17 Automatic names

Merged into `docs/requirements.md` (step 1, 2026-12-18), with all three
parameters. Left for step 3: `AUDIOAUTOTITLE`'s default, `@Title|@BaseName`
(empty until then), and `AUDIOAUTOTITLE=` in the `.err` file when cleared, as
for TAG-07

<a id="web-33"></a>
# WEB-33 Queueing field tags

WebSIL queues tags with fields ([TAG-04](#tag-04)) as it queues any tag, so
`Audio/@Artist/@Album` can be added to a selection and SIL fills in each file's
values when the manifest runs

* The page can't read a file's metadata ([WEB-01](#web-01)), so it never knows
  a field's value. It queues the tag as written, and SIL fills it in per file,
  from the stored copy ([TAG-04](#tag-04): hashes are tagged from the library)
* `BUILDWEB` writes the supported fields into the page's data: each field's
  name as SIL spells it, the kinds of file it applies to (from
  `src/tagFields.tsv`, plus `Base Name` and `Domain Name`, [TAG-06](#tag-06)).
  Only names: no file's values
* Where fields are taken: the selection bar's tag box ([WEB-31](#web-31)) and
  the context menu's ([WEB-25](#web-25)), for both Add and Remove (`TAG` and
  `UNTAG`). Not the filter box: images can't be filtered by values the page
  doesn't have. An `@` typed there matches nothing
* Autocomplete ([WEB-28](#web-28)): after `@`, the supported fields are listed
  under the box by their requested names (`@AlbumArtist`), with the name as
  SIL spells it beside them. Those supported for none of the target files are
  listed after the others, dimmed. Picking one completes the field and leaves
  the box open, so the user can go on typing (` - @Album`, `/`, `|@Title`)
* Checked as the user picks or adds it, by TAG-04's rules, so the manifest
  never holds a tag SIL would refuse. Refused with a toast saying why: a field
  SIL doesn't support for any kind of file (with a suggestion where TAG-04
  would give one, eg `@TPE1` → `@Artist`), `@` or `|` out of place, a literal
  fallback that isn't last. Literal text is cleaned as any new tag is
  ([WEB-28](#web-28), [TAG-03](#tag-03))
* A tag whose fields none of the target files support (eg `@Artist` on images
  only) is still queued, with a toast saying SIL will leave those files out,
  as TAG-04 does
* A field tag is a chip in its own color, distinct from the library's tags,
  new tags and operation tags, with fields shown as written (`@Artist`). It
  follows the queued tags on the info line ([WEB-05](#web-05)) in the same
  color
* Queued as any tag: one entry per value, in the manifest's tag changes
  ([WEB-23](#web-23)), as a `TAG=` or `UNTAG=` block. A value with `|` needs no
  quotes in a manifest. Queueing a value already queued for an image, or its
  opposite, is handled as for any tag, by its text: `@Artist` and `@ARTIST`
  are the same, as fields match without regard to case
* As the page can't tell what a field tag became, it is done once the data is
  rebuilt after it was queued, as operations are ([WEB-27](#web-27))
* Field tags join the recent tags ([WEB-25](#web-25)), so a rule used once is
  easy to repeat. They are not offered among the library's tags, and a value
  filled in by SIL appears as a plain tag after the next `BUILDWEB`
* Until WebSIL shows audio (WEB-34 onward), only `Base Name` and `Domain Name`
  apply to the files it shows; the audio fields are listed dimmed

## Lines for existing requirements

<a id="req-14-autotag"></a>
# REQ-14 (extends) Copying and moving images between libraries

Merged (step 1, 2026-12-18)

<a id="tag-03-fields"></a>
# TAG-03 (extends) Untagged images and tag names

Merged (step 1, 2026-12-18)

<a id="req-08-fields"></a>
# REQ-08 (extends) Handling issues and problems

Merged: `BADTAGFIELD` (step 1, 2026-12-18)

<a id="req-05-audio"></a>
# REQ-05 (extends) Image hashing, fingerprints and storage

* Under "Hashing and storage", replace "Any stored file can be checked
  against its name with `sha1sum`" with: any stored image can be checked
  against its name with `sha1sum`, and any stored audio file with ffmpeg
  ([AUD-02](#aud-02))
* Under "Format", add: audio files are also accepted, and stored as they are
  ([AUD-01](#aud-01))

<a id="req-08-audio"></a>
# REQ-08 (extends) Handling issues and problems

Outcome names are kept; their meanings widen:

* `DUPE`: matched by fingerprint, or for audio by ID ([AUD-02](#aud-02))
* `NOTIMAGE`: not an image, video or audio file
* `BADIMAGE`: an image, video or audio file, but damaged, or for audio with
  no readable audio stream or no ID ([AUD-01](#aud-01))
* `UNSUPPORTED`: add MIDI, tracker modules and other audio formats
  ([AUD-01](#aud-01))
* `REFETCHED`: for audio, the stored file was replaced by a download with the
  same ID; reported with both file sizes ([AUD-02](#aud-02))
* `NOMATCH`: for audio, the download has a different ID ([AUD-02](#aud-02))

<a id="req-09-audio"></a>
# REQ-09 (extends) Library maintenance

* `CHECK` reports a stored audio file whose ID ([AUD-02](#aud-02)) doesn't
  match its name, in place of the `sha1sum` check. It reads each audio file
  whole: about 0.1 s for an 8 MB MP3 on a local disk, more over NFS
* Audio files are expected in `images`, and have no fingerprint index line.
  `CHECK` reports an index line for one, and `REBUILD` drops it
* `REBUILD` renames each stored audio file to its current ID and suffix
  ([AUD-01](#aud-01)), as it does images by `sha1sum`, and regenerates the
  fingerprint index from images only
* "Files not readable as images" become: not readable as images or audio
* `CHECK` reports a stored commercial audio file missing from
  `images/.gitignore`, and a line there for a file that isn't stored or isn't
  commercial ([REQ-10](#req-10-audio)). `REBUILD` rewrites the file from the
  stored audio
* A tag link to commercial audio that isn't in this copy of the library (a
  clone, where git left it out) is reported as a note, not a problem: it
  doesn't make `CHECK` fail, and `REBUILD` leaves the link alone

<a id="req-10-audio"></a>
# REQ-10 (extends) Git-friendly libraries

Commercial audio is kept out of git, so that purchased music isn't shared by
accident

* Audio is **commercial** if its metadata says it was sold by a store. The
  markers, kept as a growing list:
  * An ID3 `PRIV` frame owned by `www.amazon.com` (Amazon's UITS purchase
    record, or its zero-filled placeholder)
  * A comment starting `Amazon.com Song ID`
  * A comment holding a `bandcamp.com` address
* Markers are checked by their presence only: what they hold is never
  copied into SIL's files, messages or reports (task 1)
* Other audio, including free downloads such as the Free Music Archive's
  (comment naming `freemusicarchive.org`), isn't commercial and is shared
  through git as images are. Its licence is the user's to respect: SIL keeps
  its copyright and licence notices intact ([AUD-01](#aud-01))
* Each stored commercial file is listed in `images/.gitignore`, a file SIL
  keeps, one line per file, sorted by ID, after an explanatory header, eg
  `/f1/f1d2d2f924e986ac86fdf7b36c94bcdf32beec15.mp3`. Git reads a `.gitignore` in any folder. It is merged by
  `union` ([REQ-10](#req-10)), so two clones adding files combine their lines
* Everything else about a commercial file is shared as usual: its tag links,
  name, source and date. A clone then has its links but not the file
  ([REQ-09](#req-09-audio))
* A line is added when the file is stored, and removed with it
  ([REQ-11](#req-11)). A `COPY` or `MOVE` adds it in the target, which sees
  the same markers
* Git ignores only files it doesn't already track: one committed before it
  was listed stays in the repository and its history. SIL doesn't run git
  (REQ-10), so it can't check this. The first time a library gains a line,
  a note says so

<a id="req-11-audio"></a>
# REQ-11 (extends) Changing and removing images

* A local file identifies a stored audio file if it has the same ID
  ([AUD-02](#aud-02)), even if retagged. Removing audio removes the same
  things as an image, apart from the fingerprint index line it doesn't have,
  and also its `images/.gitignore` line ([REQ-10](#req-10-audio))

<a id="req-14-audio"></a>
# REQ-14 (extends) Copying and moving images between libraries

* Audio IDs are accepted as hashes are. In the target, audio is matched by
  ID, not by fingerprint ([AUD-02](#aud-02)), and its name goes with it as an
  image's does

<a id="req-15-audio"></a>
# REQ-15 (extends) Exporting as GIF

* `MAKEGIF` of an audio ID is refused: there is nothing to show

<a id="req-16-audio"></a>
# REQ-16 (extends) Image names

NFC, Latin-1 letters and automatic names merged (step 1, 2026-12-18). Left for
step 3, with audio:

* Audio is named by default, from its title ([AUD-03](#aud-03)). Images and
  audio share one set of names: numbering (`~N`) and case-insensitive matching
  run across both
* A link takes its stored file's suffix, eg `Joy~2.mp3`

<a id="web-01-audio"></a>
# WEB-01 (extends) WebSIL web page

* Until WebSIL plays audio (WEB-34 onward), `BUILDWEB` leaves audio files
  out of `web/imageData.js` and the page's statistics, and says how many it
  left out. The page is otherwise unchanged

<a id="tech-02-audio"></a>
# TECH-02 (extends) Testing

* Test audio is made with ffmpeg at test time, e.g. a sine tone encoded as
  MP3, Ogg Vorbis, Opus, FLAC, M4A (AAC and ALAC), audio-only WebM and WAV,
  with tags and cover art added with `-metadata` and `attached_pic`. No
  music is committed: purchased files may not be shared
* Tests show that the ID stays the same when a file is retagged, its art is
  added or removed, its ID3 version is changed or its ID3v1 trailer removed,
  while its `sha1sum` changes
* Tests check that SIL's own MP3 and FLAC IDs equal ffmpeg's, and pin the IDs
  of a few small committed clips (generated tones, a few KB each), so a tool
  update that changed an ID fails a test
* Commercial markers are tested on generated clips given a fake `PRIV` frame
  or store comment, never on purchased files
* Free downloads (eg Creative Commons tracks from FMA) aren't committed
  either: their licences require credit and notices, and may not allow
  sharing at all
* NFC: a name, a typed tag and a field value given in decomposed form (`a`
  and a combining mark) give the same name or tag as the composed form, with
  no warning ([REQ-16](#req-16-audio))

