Working notes for turning the audio proposal into requirements: the
decisions made and still to make, what is not yet ready, and (at the end)
draft requirements. Once the requirements are written into
`docs/requirements.md`, this file can be removed or reduced to a pointer.

Status: **MVP built** on branch `audio-mvp` (2026-12-18) and reviewed; every
MVP draft is merged into `docs/requirements.md`. Next: the review's follow-up
tasks (below), one per session. Still drafts here: WEB-33 (fields), and
WebSIL audio, WEB-34 to WEB-39 with lines for existing WEB requirements
(drafted and decided 2026-12-19, at the end, with its build plan; one point
is left to settle when WEB-34 is built)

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
2. **Audio storage** (built 2026-12-18): AUD-01, AUD-02, REQ-09 (`CHECK`, `REBUILD`), REQ-10
   (`images/.gitignore`), REQ-11, REQ-14, REQ-15, the `BUILDWEB` guard
   (WEB-01), TECH-02's test clips
3. **Audio fields** (built 2026-12-18): TAG-05, the audio defaults of TAG-07
   and REQ-17, AUD-03

Also decided: metadata is read with ffprobe `-of compact` (TAG-04); `perl` is
checked by its module (`perl -MUnicode::Normalize -e1`), as `perl-base` gives
the command alone; the draft commercial markers (REQ-10) are accepted for
the MVP. Full wording in `audioLibrary.md`, "Settled questions".

# Review follow-up (settled 2026-12-18)

From the review of the MVP. One task per session, each with its own commit
and tests, in this order:

1. **Line break bug.** *(Done 2026-12-18.)* `audioTags` passed on
   ffprobe's compact escapes, so a title `Line one⏎Line two` became the
   name `Line onenLine two`, and a tab was removed (`Tabhere`). Decode
   `\n`, `\r`, `\t`, `\\` in `audioTags`; whitespace becomes a space
   before cleaning (REQ-16). Add a test
2. **Album art tests.** *(Done 2026-12-19.)* For every format that holds art (MP3, FLAC, M4A,
   Ogg Vorbis, Opus): the ID is kept, the file is still audio, the art never
   reaches fields or guidance. Ogg art is a `METADATA_BLOCK_PICTURE` comment
   (method under "Album art inside the file" below). Fix the misnamed test
   in `test/audio.bats` ("... survive retagging and art", which adds art to
   FLAC only). WAV and `.weba` have no art support for now
3. **Docs pass.** *(Done 2026-12-19.)*
   * REQ-05: audio is checked by ID, MP3 and FLAC by SIL's own rule, the rest
     with ffmpeg (not "with ffmpeg"); same in `audioLibrary.md`'s settled
     question
   * NFC moves from REQ-16 to TAG-03 / TECH-01; one glossary line that
     "image" in older requirements means any stored file (no renaming)
   * TECH-01 cleanup; TAG-05's test list moves to TECH-02's Audio section
   * AUD-03 trimmed to the default and shared numbering (it repeats TAG-05,
     TAG-06, REQ-17)
   * This file: shorten the status paragraph; drop TECH-01 from "Existing
     requirements to amend" (done); add the backlog items below
4. **`@Source` field.** *(Done 2026-12-19: in TAG-05, the file's digital
   source, a store or later physical media; no marker gives `Unknown
   Source`.)* A reader function (no metadata name), giving
   `Amazon` or `Bandcamp` from the store markers `isCommercialAudio` checks,
   and `Free Music Archive` from its comment; it grows as markers are
   learned. Default becomes
   `AUDIOAUTOTAG=Audio/@Artist/@Album,Audio/Year/@OriginalYear|@PublishedYear|Unknown Year,Source/@Source`.
   To settle while writing: the name beside TAG-06 ("Source tag fields" is
   Base Name / Domain Name); files with no source get `Unknown Source`
   (placeholder) unless decided otherwise
5. **`ALBUMFOLDER` requirements** *(Done 2026-12-19: AUD-04, merged. The
   design below was refined while drafting; AUD-04 governs where they
   differ, eg one cover or none per folder, and the CD mark.)*, then
6. **`ALBUMFOLDER` build.** *(Done 2026-12-19: `src/album.sh`,
   `test/album.bats`. ffmpeg can't write M4A's `MEDIA` tag without losing
   iTunes tags, so M4A is refused as WAV is. ffmpeg also loses MP3 frames,
   FLAC blocks and an Ogg track's cover, so, as decided, the art and mark
   are written by mid3v2, metaflac, vorbiscomment and opustags (WebM by
   ffmpeg); AUD-04 updated. The CD mark gives `@Source` `CD`, so the
   default tags file tracks under `Source/CD` in place of `Unknown
   Source`.)* Agreed design:
   * `ALBUMFOLDER=~/path/` loads an album folder: refused unless it holds
     audio, and if it holds more images than an album would; `.cue`,
     `.log`, `.nfo`, `.m3u`, `.txt` and the like ignored, with one note
   * Disc-like subfolders (`CD1/`, `Disc 2/`) are taken, each with its own
     art or else the parent's; other subfolders (eg `Scans/`) ignored with a
     note
   * Art: one image in the folder is used; otherwise by name: `front`,
     `cover`, `folder`, `album`, `AlbumArt*_Large` before `*Small`,
     `<Album name>`, as `.jpg` or `.png`; names like `back`, `cd`, `disc`,
     `inlay`, `tray` skipped; no clear choice adds no art, with a note.
     `ALBUMART=path` names the image explicitly
   * Art is written only into files that have none, never replacing art,
     into a temporary copy before storing (sources untouched; ID unchanged)
   * Art goes through the image `SHRINK` rules and their keep metrics, as
     if the image were loaded normally; the shrunk version is embedded when
     SIL would have kept it
   * Art stays inside the audio file; it is not stored as a library image
   * Each file is processed as a normal load: `TAG` and automatic tags
     apply; `NAME` is refused (one name for every track). Works on the
     command line and in manifests
   * Files are also tagged `Source/CD` (may be wrong; the user retags). To
     settle: this should stand in for `@Source`'s `Unknown Source`, not sit
     beside it
7. **Before merging `audio-mvp`:** run `make webtest` first, then the rest
   *(Done 2026-12-19: webtest 214 passed; `make test` and `make test-spaces`
   808 passed each; lint clean; trace 66/66, no gaps.)*

Not changing: REFETCH follows the new file's store markers (a download
without Amazon's marker is taken as a non-commercial copy).

WebSIL (separate, later task): the tag tree is a file browser. Folders
holding only audio appear, and counts tally all media below them. Today
`BUILDWEB` gives them with 0 images, as audio isn't in the page's data.

Backlog, for later:
* `CHECK` doesn't detect damage to tags or art (the ID covers audio only)
* Art (or better tags) from a `DUPE`: a local copy with art is discarded
  today, while a URL `REFETCH` would replace the stored file
* Lyrics: an `.lrc` beside the track, or in its tags
* MusicBrainz / AcoustID lookup (the user has notes for its requirements)
* ReplayGain (L1): measured with ffmpeg `ebur128`, stored as tags or for
  WebSIL; could be applied when exporting (AUD-07)
* M3U playlists: a later task, being drafted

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
* `CHECK` verifies audio by its ID: MP3 and FLAC by SIL's own rule, the rest
  with ffmpeg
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
* **Artist and album tags, beyond the MVP:** the MVP files audio under
  `Audio/@Artist/@Album` and `Audio/Year/...` by default (TAG-07, built
  2026-12-18), the track artist as settled 2026-12-17. Still open: artist
  spellings and aliases (H2), `feat.`, and whether `Audio` should be a
  reserved top level. Automatic tags count as tags, so such files aren't
  `Untagged` (M2)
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
| AUD-09 Audio metadata | the metadata file, captured / ignored fields, unknown keys, file date | above |
| AUD-05 Artist aliases | spellings and aliases of artists (H2), `feat.`; the fields themselves are drafted as [TAG-05](#tag-05). Example: an FMA file's artist is `Binärpilot` and its album artist `Binaerpilot`; matching that treats `ä`, `ae` and `a` alike could suggest aliases | TAG-05 |
| AUD-06 Album art | art inside the file, adding art (from an album folder: AUD-04), copies for WebSIL | above |
| AUD-07 Exporting to a plain folder | like `MAKEGIF`: no symlinks, names safe for FAT32, numbered for play order, optional transcoding, optional ASCII names (`Binärpilot` to `Binarpilot`) for players that can't show accents | – |
| AUD-08 Rendering MIDI | optional `fluidsynth`, renders in `web/render/`, out of git | task 2 |
| – Acoustic fingerprints | [audioFingerprinting.md](audioFingerprinting.md) | deferred |
| WEB-34.. Playing audio | drafted 2026-12-19 (WEB-34 to WEB-39, at the end), with a metadata cache in `web/` in place of a file written at load (AUD-09). Still later: By Album layout, release year filter | – |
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

The MVP's drafts are all merged into `docs/requirements.md` (2026-12-18), and
are pointers below. Still drafts here: WEB-33, and WebSIL audio (WEB-34 to
WEB-39, at the end). WebSIL leaves audio out until WEB-34 is built.

<a id="aud-01"></a>
# AUD-01 Audio files

Merged into `docs/requirements.md` (step 2, 2026-12-18)

<a id="aud-02"></a>
# AUD-02 Audio identity and storage

Merged into `docs/requirements.md` (step 2, 2026-12-18)

<a id="aud-03"></a>
# AUD-03 Audio names

Merged into `docs/requirements.md` (step 3, 2026-12-18)

<a id="tag-04"></a>
# TAG-04 Extracted tags

Merged into `docs/requirements.md` (step 1, 2026-12-18; audio's reading
function in step 3)

<a id="tag-05"></a>
# TAG-05 Audio tag fields

Merged into `docs/requirements.md` (step 3, 2026-12-18)

<a id="tag-06"></a>
# TAG-06 Source tag fields

Merged into `docs/requirements.md` (steps 1 and 3, 2026-12-18), with
`CLEANUNDERSCORE` in `parameters.md`

<a id="tag-07"></a>
# TAG-07 Automatic tags

Merged into `docs/requirements.md` (step 1, 2026-12-18), with the audio
default in step 3

<a id="req-17"></a>
# REQ-17 Automatic names

Merged into `docs/requirements.md` (step 1, 2026-12-18), with the audio
default in step 3

<a id="aud-04"></a>
# AUD-04 Album folders

Merged into `docs/requirements.md` (review task 5, 2026-12-19), with
`ALBUMFOLDER` and `ALBUMART` in `parameters.md`, and its lines in AUD-01,
TAG-05, REQ-06, REQ-08, REQ-10 and TECH-02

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

## WEB-33 revisited (2026-12-19): rule or values? **Decided: both**

The user proposed queueing each file's value: picking `Artist/@Artist/@Album`
for a *Best Shots* track queues `Artist/Pat Benatar/Best Shots`, while the
recent tags keep `Artist/@Artist/@Album` for reuse. Once WEB-34 gives the page
the audio fields' values, it can do this. The two ways:

| | Queue the rule (draft above) | Queue the values (proposed) |
|---|---|---|
| Who fills in the value | SIL, by TAG-04 exactly | the page, copying TAG-03 and TAG-04's cleaning in JavaScript (NFC, characters dropped, `AC/DC` to `ACDC`, fallbacks, `Unknown Album`, two-digit tracks) |
| Many files at once | one entry; each file gets its own value | one entry for each value |
| `@BaseName`, `@DomainName` | work | the page has no sources: unavailable |
| What the user sees before running | the rule | the values |
| Done | when the data is rebuilt | when the file has the tag |
| If page and SIL differ | can't happen | the manifest holds a tag SIL would have made differently |

**Decided (2026-12-19): both**, as suggested. Queue the rule, and show each file's value as SIL will
make it: in the autocomplete (`@Artist  Pat Benatar`), and on the queued chip
and info line (`Artist/Pat Benatar/Best Shots`, in the field tag's color, the
rule in its tooltip). It is done when the file has the predicted tag, or the
data is rebuilt. A mistake in the page's prediction then shows a wrong
preview, never a wrong tag in the library

On the rest of the proposal (**Decided**, as suggested below; the WEB-33 draft
above is to be updated to match when it is merged):

* **"Leading @":** TAG-04 starts a field after anything but a letter or digit,
  so `@Artist - @Album` and `Files/@DomainName` are fields; only `Mr@Frog` is
  refused. The box should follow TAG-04: autocomplete at any field start
  (after `/`, a space, `-` or `|` too), and a warning, with no autocomplete,
  for an `@` after a letter or digit
* **"Supported and available in that image":** for one file, the fields it
  has first, each with its value, then the supported fields it lacks, dimmed
  (they give `Unknown Album`). For a selection, the share of the files having
  each (`@Album 14/16`)
* **Recent tags keep the rule:** as drafted above
* **Filters:** `@` stays out of the filter box (as drafted). Fields already
  reach the filters as tags, through automatic tags (`Audio/@Artist/@Album`,
  [TAG-07](#tag-07)). Searching titles and artists without tags would be the
  name search in the filter box, parked when names were built
  ([REQ-16](#req-16))
* **Names:** `@` is a legal name character ([REQ-16](#req-16)), so the name
  box can't take fields without a new rule. Not proposed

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

Merged (step 2, 2026-12-18)

<a id="req-08-audio"></a>
# REQ-08 (extends) Handling issues and problems

Merged (step 2, 2026-12-18)

<a id="req-09-audio"></a>
# REQ-09 (extends) Library maintenance

Merged (step 2, 2026-12-18)

<a id="req-10-audio"></a>
# REQ-10 (extends) Git-friendly libraries

Merged (step 2, 2026-12-18)

<a id="req-11-audio"></a>
# REQ-11 (extends) Changing and removing images

Merged (step 2, 2026-12-18)

<a id="req-14-audio"></a>
# REQ-14 (extends) Copying and moving images between libraries

Merged (step 2, 2026-12-18)

<a id="req-15-audio"></a>
# REQ-15 (extends) Exporting as GIF

Merged (step 2, 2026-12-18)

<a id="req-16-audio"></a>
# REQ-16 (extends) Image names

Merged (steps 1 and 3, 2026-12-18)

<a id="web-01-audio"></a>
# WEB-01 (extends) WebSIL web page

Merged (step 2, 2026-12-18)

<a id="tech-02-audio"></a>
# TECH-02 (extends) Testing

Merged (step 2, 2026-12-18)

# WebSIL audio (drafted 2026-12-19)

Drafts for showing, playing and tagging audio in WebSIL, from the user's
outline of 2026-12-19 and task 2's findings (`audioLibrary.md`, "Findings:
playback in WebSIL"). Prototype: `hacks/audioPlayer/audioPlayerPrototypes.html`
(local, gitignored), built by `hacks/audioPlayer/buildProtoData.sh`. Points
marked **Open** wait on the user; the rest is as asked, or follows from it.
The user's answers of 2026-12-19 (second round) are written in place, marked
**Decided**; the prototype follows them, keeping only the choices still open
(and the browser's own controls, as the fallback)

## Build plan (2026-12-19)

On a branch, `websil-audio`, merged to main once all of it is built and
reviewed. One step a session. Each step:

1. Merge its drafts into `docs/requirements.md` (and `parameters.md` where a
   parameter changes), reducing them here to pointers, as the MVP did
2. Build it, with the tests TECH-02 asks for, tagged with the IDs; `make
   trace` shows none untested
3. `make test`, `make webtest` and `make test-spaces` pass; commit

Steps:

1. **Data** (WEB-34, the WEB-01 line, the cache part of TECH-02). `BUILDWEB`
   puts audio rows in `imageData.js` and writes `audioData.js`, from
   `web/cache/` (`version`, `audio/xx.tsv`, `art/`, shrunk by `SHRINK`); the
   `.gitignore` line; `silStamp.js` counts audio. BATS tests for each kind of
   drift. Settle first: the pixel cap on art. The page still leaves audio
   out (its guard stays until step 2), so main is never half done
2. **Showing** (WEB-35, WEB-36, the WEB-03 terms, WEB-15's kinds, WEB-16's
   Album sort). Tiles, the full window view, the slideshow skipping audio, no
   playback yet. Browser tests on ffmpeg-made clips; the test server gains
   HTTP Range support, and Chromium its autoplay and mute flags
3. **Playing** (WEB-37, WEB-38). The player on one `<audio>` element, with
   the native fallback switch tested in both modes; playlists that wrap and
   jump; one file playing at a time; Media Session without art
4. **Keys** (WEB-39, the WEB-04 and WEB-07 lines). Space, `S`, Up and Down,
   the delay on `,<` `.>`, `M`, Shift+←/→, `[` `]`; typing comes first, with
   the test of every key in every box
5. **The rest of the page** (WEB-10 statistics, WEB-24 context menu)
6. **Fields** (WEB-33, with its revisit): queue the rule, preview the
   values. Needs step 1's values
7. **Review and merge**: a code review of the branch, the README (cache,
   `.gitignore`), the prototype's real-browser checks in Firefox and
   Chromium, then merge to main

<a id="web-34"></a>
# WEB-34 Audio in the page's data

`BUILDWEB` puts audio files in the page's data, with what the page shows of
their metadata and art. It replaces WEB-01's "Audio" guard, which leaves them
out

* Audio files are rows of `web/imageData.js` as any stored file is (ID,
  suffix, size, date added, tags, name), so tag filters, the selection, the
  queue and the manifest work on them unchanged: an ID is used wherever a
  hash is ([AUD-02](#aud-02))
* Their metadata is in `web/audioData.js`, loaded the same way
  ([WEB-01](#web-01)), so a library without audio loads nothing more. For each
  file: Title, Artist, Album Artist, Album, Disc, the number of discs, Track,
  Genre, the year (`@OriginalYear|@PublishedYear`, [TAG-05](#tag-05)), the
  length in seconds, and its art. Artist, album, genre and art are numbers
  into lists, as tags are
  * The number of discs is the only thing kept that TAG-05 drops: the page
    shows the disc only with evidence of two or more ([WEB-37](#web-37)).
    Single-disc purchases say `1/1`; Bryan Adams' *Anthology* says `1/2`
  * Values are read and cleaned as TAG-05 reads them, but kept as the file
    spells them (spaces, `/`, `:`), as they are shown, not made into tags
  * Nothing else from the file: no comments, `PRIV` frames, copyright or
    licence text, or store markers' values ([REQ-10](#req-10), TAG-05)
* **A cache** keeps the build fast (**Decided:** built from the start):
  ffprobe takes about 45 ms a file over NFS, so probing every file at each
  build would take 7 to 8 minutes for 10,000 tracks. A build probes only files
  that are new or have changed, and drops what it holds for files no longer
  stored. A build that probes many says so first: `[i] Reading the metadata of
  812 audio files (about 40 s)`
  * Everything in `web/cache/` is derived: deleting it costs one slow build,
    never data. It needs no change to loading, and libraries loaded before
    this work need no upgrade
  * **Layout**, made so a change rewrites as little as possible:
    * `web/cache/version`: the cache's format number, and a SHA-1 of what its
      values depend on: the field list (`src/tagFields.tsv`, TAG-05), and the
      art rule (below). If it differs (SIL upgraded, a field added), the
      cache is emptied, with a notice, rather than mixing rows read under
      different rules
    * `web/cache/audio/xx.tsv`: one file per ID prefix, as `images/xx/`, one
      row per audio file, sorted by ID: the ID, size, modification time and
      change time (both to the nanosecond, `stat -c '%.9Y %.9Z'`), the art's
      SHA-1 (or empty), then the values, cleaned as TAG-05 cleans them but
      spelled as the file spells them. Tab-separated, with tab, line break and
      `\` escaped. A build rewrites only the files whose rows changed, each to
      a temporary file renamed over the old one, so an interrupted build leaves
      every file whole
    * `web/cache/art/<sha1>.<jpg|png>`: the covers (below), by content
    * `web/audioData.js` is written from these at every build, which takes no
      probing
  * **Drift:** a row is used only while the file still matches it. Anything
    else is a miss, which costs a probe, never a stale value. Each way the
    library can change under the cache, and how it is caught:
    * A file stored or removed (loading, `REBUILD`, operations): the IDs in
      `images/` against the rows. Rows for IDs no longer stored are dropped
    * A file changed in place, keeping its ID, as only the audio stream is
      hashed ([AUD-02](#aud-02)): art added by `ALBUMFOLDER`, a `REFETCH`, a
      metadata write, an outside tag editor. Its size, modification time or
      change time differs. The change time is checked as well because tools
      can set the modification time back (`touch -r`, tag editors that keep
      timestamps) but not the change time, and because an ID3 rewrite within
      its padding keeps the size. A change of owner or mode also moves it,
      which costs one needless probe
    * SIL's fields or cleaning changed: `version`
    * The library copied, restored or cloned: every row misses once (the
      change times are new, or a git clone has no cache), and the build says
      how many it reads
    * Art that no row names: removed at the end of the build
    * A row that can't be read (a damaged file): a miss
  * Tests (TECH-02) make each change above to one file and check that the next
    build probes only that file and rewrites only its cache file
* **Art:** a file's first cover picture (the stream with disposition
  `attached_pic`) is copied byte for byte (`ffmpeg -an -c:v copy`) to
  `web/cache/art/<sha1>.<jpg|png>`, named by the SHA-1 of the picture, so
  tracks sharing a cover share one file, which the browser loads once (the 15
  tracks of the sample CD rip share one). Art is in the cache because it is
  derived from the files, and comes and goes with them
  * A tile or view whose art fails to load (eg a git clone before its first
    `BUILDWEB`) shows the notes, as for a file with no art
  * **Decided:** the page's copy of the art follows the library's image rules,
    `SHRINK` and its parameters ([REQ-07](#req-07)), as `ALBUMART` covers do
    when stored (AUD-04). Only the copy in `web/cache/art/` is shrunk: the
    audio file keeps its own art, as store files are kept as sold. It is a
    derived copy, so where shrinking would refuse an image (`SHRINKFAIL`,
    transparency without `FLATTEN`, ImageMagick failing) the art is copied as
    it is, with a note, and the build goes on. `SHRINK=0` copies it as it is.
    The `SHRINK` parameters are part of `version`'s hash, so changing them
    makes the art again
  * `SHRINK` caps bytes, not pixels: a 3000-pixel cover fitting 400 KB stays
    3000 pixels, and the browser decodes it at full size (about 36 MB of
    memory) for a 180-pixel tile. Image tiles already do the same, so audio
    adds nothing new; thumbnails for tiles, of images and art alike, would be
    a separate improvement. **Open, to settle when WEB-34 is built:** also cap
    the page's art at, say, 1000 pixels
  * Art no file uses any more is removed by the build
  * A file with no art has none: no `folder.jpg` is looked for, as art lives
    in the file (AUD-04 puts it there)
* **Git (Decided):** whenever the library uses git ([REQ-10](#req-10)), its
  `.gitignore` lists `web/cache/`, with `GITWEB` ([WEB-02](#web-02)) or
  without: the cache is derived, and purchased covers are the store's. So all
  art is kept out, not only that of commercial files
* `web/silStamp.js` changes ([WEB-01](#web-01)) count audio stored or removed,
  as for images, so the notice says when the data is out of date
* Library statistics count audio ([WEB-10](#web-10))

<a id="web-35"></a>
# WEB-35 Audio tiles

* An audio tile shows its art, fitted or filling it as the user's Tiles
  setting says ([WEB-17](#web-17)), as image tiles do (**Decided**); covers are
  about square, so the two differ little
* Colors follow the page's theme button ([WEB-11](#web-11)) and accent
  (`WEBACCENT`), as everything else on the page does (**Decided**); audio adds
  no theme or accent of its own
* With no art, it shows musical notes on a plain background in the theme's
  colors: one inline SVG symbol, reused by every tile (no image to load). Not
  tinted by album (**Decided**, by the user's choice of extras)
* Its title, in white with a dark shadow so it reads over any art, light or
  dark, along the bottom from the left, up to two lines, then cut with `…`.
  The title is the file's name ([REQ-16](#req-16)), as on image tiles' tooltips:
  a queued name in place of its own, a shared name with its number (`Joy~2`).
  A name is the metadata title unless renamed ([AUD-03](#aud-03)), and showing
  the name means renaming one changes what the tile says. With no name, the
  title metadata, else the short ID
  * **Decided:** under the title, smaller, the artist, on one line cut with
    `…`; left out when the file has none. No type and length, and no shade
    under the title (the shadow alone). A video's `▶ mp4` label is in the
    bottom right corner, which the play button takes, so audio has no corner
    label
* A play button, a triangle in a circle, in the bottom right corner, shown
  only while the pointer is over the tile (**Decided**), and always on the
  tile of the file the player holds. Where there is no hover (a touch screen,
  `@media (hover: none)`), always shown. Clicking it plays the file
  ([WEB-37](#web-37); in a playlist, [WEB-38](#web-38)) and doesn't open the
  full window view. The tile of the file the player holds is outlined in the
  accent color, and its button is a pause button while it plays, so the
  pointer is already on Pause
* Clicking anywhere else on the tile opens the full window view as for an
  image; in selection mode it selects, and the play button still plays
* The tick box, the queued dot and the selected outline are as for images
  ([WEB-03](#web-03), [WEB-31](#web-31)). The playing outline is the accent
  color, so it doesn't look like a selection (yellow)
* The tooltip: the name, `Artist, Year`, the album, `type · length · size`,
  the date added and the tags, leaving out what the file lacks
* Tiles out of view don't load their art ([WEB-30](#web-30))

<a id="web-36"></a>
# WEB-36 Full window view of audio

* The full window view steps through audio as through images
  ([WEB-04](#web-04)): an audio file is shown as its art (or the notes),
  fitted to the window. Zoom ([WEB-06](#web-06)) doesn't apply, as for video
* The title as on its tile, large, over the bottom of the art with the same
  shadow, and `Artist · Year` under it, smaller
* A larger play button at the bottom right of the art, as on the tile. Clicking
  elsewhere steps, as for images (left third back)
* The info line ([WEB-05](#web-05)) as for any file, with the length after the
  size, and in Extended the type
* Arriving at an audio file never plays it: the player plays only what it is
  asked to
* The slideshow ([WEB-07](#web-07)) skips audio: it moves to the next image,
  and ends at the last image as now
* The art of the next file is loaded ahead, as the next image is

<a id="web-37"></a>
# WEB-37 The player

A small player floating over the page plays one file, or a playlist
([WEB-38](#web-38)). **Decided:** prototype variant C, "With cover": the art
(or the notes), 58 pixels square, at the left, the full height of the first
two rows; beside it the title row, then `|◀◀`, Play / Pause and `▶▶|` on one
line with the track; the playlist line under both. About 430 pixels wide

* **Fallback to the browser's own controls (Decided):** the custom player was
  chosen over `<audio controls>`, but must be easy to give up if a browser
  change ever blocks it. So:
  * One `<audio>` element does all the playing, and is the only source of
    truth: the custom controls only call its methods (`play`, `pause`,
    `currentTime`, `volume`) and redraw from its events (`play`, `pause`,
    `timeupdate`, `ended`, `volumechange`, `error`). Playlists, Media Session
    and the keys work through the same calls, never through the controls
  * In native mode the player keeps its frame, title, `|◀◀`, `▶▶|`, `ⓘ`, `✕`
    and playlist line, and shows the element's own controls in place of Play,
    the track and the volume (prototype variant D)
  * The mode is one switch near the top of `websil.js`, so the change is one
    line and a rebuild. A browser test runs in each mode, so native mode stays
    working while it isn't used

* It opens when something is played, and stays, playing or paused, while the
  user browses: grid and full window view, filters, sort, the address
  ([WEB-20](#web-20)). Only its ✕ closes it, which stops playback, empties
  the playlist and hides it
* It floats over the grid and the full window view, under dialogs, the context
  menu, the key help and toasts
* **Where:** it opens at the bottom right, 18 pixels from the edges, clear of
  the toolbar (top centre), the tag tree (left), toasts (bottom centre) and
  the info line's middle. It can be dragged by any part that isn't a control
  and stays where it is dropped, wholly in the window. It keeps to the
  nearest corner as the window is resized, so a player dropped bottom right
  stays bottom right
  * **Decided:** it always opens at the bottom right. A dragged spot lasts
    while the player is open; once closed, it opens at the bottom right
    again, and nothing is kept per browser
  * Not under the pointer: the tile's own button becoming Pause (WEB-35)
    gives "pause is under the pointer" without moving the player
* **Parts:**
  * The title at the top, as on the tile, cut with `…` (the full title in its
    tooltip and the info). At its right, the volume, `ⓘ` and `✕`
  * Play / Pause, which starts paused when opened by a key or with autoplay
    refused, else playing (a click is the gesture browsers require)
  * `|◀◀` back to 0:00, and `▶▶|` to the end: a single file then sits paused
    at the end, with the elapsed time equal to the total; a playlist moves to
    the next file. **Decided:** in a playlist, `|◀◀` within the first 3
    seconds of a file goes to the previous one, as most players do (from the
    first, to the last, as the playlist wraps, [WEB-38](#web-38)); its
    tooltip says so. A single file always goes back to 0:00
  * The track: elapsed time at its left from `0:00`, the total at its right,
    which doesn't change (from the data, WEB-34). Clicking it moves playback to
    that point; dragging along it does too. Times are `m:ss`, or `h:mm:ss`
    from an hour
  * In a playlist, a line under the track: `Next: <name>` (on the last file,
    the first, as the playlist wraps), and its place, `3 / 16`, at the right
* **Volume:** a small speaker whose icon shows the level (muted, low, high).
  Hovering or clicking it, the wheel over it, or a volume key opens a slider
  about 100 pixels tall beside the player (above it, or below near the top of
  the window, never over its controls), with the level as a number at its
  top: top is full, bottom mutes. The wheel and dragging change it; it closes
  a moment after the pointer leaves. It starts at full
  * **Decided:** the slider follows loudness as heard ("perceptual"): the
    element's volume is the slider's position squared, so half way is a
    quarter of full power rather than barely quieter. The number shown is the
    slider's position
  * **Decided:** it starts at full on each load; the level isn't kept
* **Info:** hovering `ⓘ` shows, until the pointer leaves it, only the fields
  the file has, with no placeholders:
  * The title (the metadata title, else the name)
  * `Artist · Year`
  * Genre
  * Album, and under it, indented, `Disc 2 - Track 7`. **Decided:** the disc
    is shown only with evidence of two or more discs: a total of 2 or more
    (`1/2`), or a disc number of 2 or more (`2`, with no total). Not for `1/1`
    or a bare `1`, so most files say just `Track 7`
  * `size · length · type`
  * Clicking `ⓘ` pins it, with its own `✕`, until that or `ⓘ` is clicked
* One file plays at a time: starting any playback stops what was playing,
  whatever started it. Videos in the full window view play muted
  ([WEB-04](#web-04)), so they don't count
* Its buttons don't take the keyboard's focus, so Space never presses the last
  one clicked as well as playing or pausing ([WEB-39](#web-39))
* A file that fails to play (eg missing, or not supported by this browser)
  says so in a toast; a playlist moves to the next
* **Media Session:** the title, artist, album and art are given to the
  browser, with play, pause, stop, previous, next and seek, so the keyboard's
  media keys and the desktop's now-playing panel work. Chromium 158 refuses
  art given as a `file://` address ("MediaImage src can only be of
  http/https/data/blob scheme"), and the page can't read an image's bytes to
  make a `data:` address (WEB-01): `fetch` is refused, and drawing a `file://`
  image on a canvas taints it, so `toDataURL` throws. Without a fix the
  desktop's panel and the media-key pop-up show the title and artist with a
  generic icon. **Decided:** accepted; no art is given to Media Session. (A
  later option: a small `data:` thumbnail per cover, `web/cache/art/<sha1>.js`,
  loaded with a `<script>` element when its file starts playing)

<a id="web-38"></a>
# WEB-38 Playlists from the view

* A Play audio button, right of the Slideshow button ([WEB-03](#web-03)),
  plays the audio files shown, as the slideshow shows the images: its tooltip
  says `Play 12 audio files in the current view`
  * **Decided:** with no audio shown, it is disabled, with the tooltip "No
    audio files in the current view", so the buttons after it never move
  * **Decided:** its icon is a note with a play triangle (prototype candidate
    "Note and play triangle")
  * Its tooltip, as every toolbar tooltip, is drawn over the tiles and the
    tree, never under them (the prototype had it under the tiles; WebSIL's
    toolbar already stacks above them, z-index 20, and a browser test keeps it
    so)
* The playlist is the audio shown when it is pressed, in the order shown (the
  sort, [WEB-16](#web-16)), each file once even where By Tag shows it under
  several tags ([WEB-18](#web-18)), at its first place (**Decided**). Images
  are left out. Shuffling is Random sort and Shuffle, as for images
* It is fixed when made: changing the filters or sort while it plays doesn't
  change it. Pressing the button again replaces it with what is shown now,
  from its first file
* **Decided:** playing a file that is in the playlist (a tile's button, the
  full window view's button) keeps the playlist and jumps to that file, which
  plays from its start; the files after it follow as before. Playing the file
  already playing pauses or resumes it, as its button shows
  * **Decided:** a file not in the playlist (shown since by a filter change)
    replaces the playlist and plays on its own, as with no playlist, so a
    playlist is changed only by the Play audio button or by this
* Each file plays from the start, the next starting when it ends (from the
  `ended` event, never a timer, so it continues in a background tab). The
  player shows the file playing and the next ([WEB-37](#web-37))
* There may be a short break between files: true gapless playback needs Web
  Audio, which gets silence from `file://` pages (task 2). Accepted
* **Decided:** the playlist wraps: after the last file the first plays, and
  so on until paused or closed. `▶▶|` on the last file goes to the first, and
  `|◀◀` within 3 seconds of the first goes to the last. A playlist of one
  file plays it again. No toast at the wrap; the player's `1 / 16` shows it
* **Formal playlists** (M3U) are a later requirement

<a id="web-39"></a>
# WEB-39 Player keys

Keys, with no dialog or context menu open, as for the other keys
([WEB-04](#web-04)). The key help lists them

* **Typing comes first (Decided):** while the focus is in anything that takes
  text (the filter box, the tag boxes of the selection bar and the context
  menu, the name box, the note, the info line's name being edited: `input`,
  `textarea`, `select` or `contenteditable`), or an input method is composing
  (`isComposing`), every key goes to the text and none to the player or the
  view. Space types a space, `M` an `m`, `,` a comma. Escape keeps its WEB-04
  use of leaving the box first. A browser test types each player key into
  each box, with music playing, and checks the text and that playback didn't
  change
* **Space (Decided):**
  * With the player open: plays or pauses it, always, in the grid and the full
    window view alike, on an image or not
  * Otherwise, in the full window view: on an audio file, plays it on its own
    (never as a playlist of one); on an image, starts the slideshow, as now
    ([WEB-07](#web-07))
  * Otherwise, in the grid: nothing at all (**Decided**): the page takes the
    key, so the browser doesn't scroll either
* **`S` (Decided):** starts or pauses the slideshow in the full window view,
  whether or not the player is open, so images can be shown while music
  plays. In the grid, as the Slideshow button. Shift-insensitive
* **Up and Down (Decided):** in the full window view, while the player is
  open, volume, 5 points a press, showing the slider for a moment. Otherwise
  they step, as WEB-04's Left and Right do. They no longer change the
  slideshow's delay
* **`,` / `<` and `.` / `>` (Decided):** in the full window view, step the
  slideshow's delay down and up through WEB-07's steps (1 to 60 seconds,
  without wrapping), with or without Shift, matched by the character
  (`event.key`), so a layout with `<` on its own key works too. While the
  slideshow is paused they set the delay it will use, with the same toast
* **Decided**, while the player is open, in the grid and full window view
  (none used today):
  * `M` mutes, and again restores the level
  * Shift+Left and Shift+Right seek back and forward 10 seconds (unshifted
    they still step)
  * `[` and `]` go to the previous and next file of a playlist
* The keyboard's media keys, through Media Session ([WEB-37](#web-37)), work
  even when the page isn't focused

## Lines for existing requirements (WebSIL audio)

<a id="web-01-audio-play"></a>
# WEB-01 (extends) WebSIL web page

* The "Audio" section is replaced by: audio files are in the page's data
  ([WEB-34](#web-34)), shown ([WEB-35](#web-35), [WEB-36](#web-36)) and played
  ([WEB-37](#web-37))
* The browser keeps nothing new: the player opens at the bottom right and at
  full volume on each load (**Decided**, [WEB-37](#web-37))

<a id="web-03-audio"></a>
# WEB-03 (extends) Page layout and terms

* Terms: **Player**, the floating player ([WEB-37](#web-37)); **Playlist**, the
  files it plays in turn ([WEB-38](#web-38)); **Play audio button**
* Toolbar: the Play audio button follows the Slideshow button
* "images" in the page's text becomes "files" where it counts audio too: the
  count's tooltip ("n of m files shown"), "No files match these filters.",
  Select all shown

<a id="web-07-audio"></a>
# WEB-04 and WEB-07 (extend) Full window view and slideshow

* The slideshow's delay moves from Up and Down to `,` / `<` and `.` / `>`,
  with or without Shift, whether the player is open or not; Up and Down
  always step, or set the volume while the player is open
  ([WEB-39](#web-39)). The key help and WEB-04's text say so
* `S` starts or pauses the slideshow, as Space does when the player is
  closed

<a id="web-15-audio"></a>
# WEB-15 (extends) Type filter

* **Decided:** the type list is a hierarchy of kinds, each kind followed by
  its suffixes, indented, alphabetically:

  ```
  All types
  All images
     jpg
     png
  All audio
     flac
     mp3
  All video
     avif
     gif
  ```

  * Choosing a kind shows every suffix under it; choosing a suffix, that
    suffix only, as now. A kind is listed only if the library holds one of
    its suffixes
  * Kinds are told by suffix, from one list in `websil.js` shared with the
    statistics' colors ([WEB-10](#web-10)): video and animation (`avif`,
    `gif`, `mp4`, `mov`, `webm`, as the user listed; `avif` is there as
    `SHRINKVID` writes animated AVIF), audio (AUD-01's suffixes), and images
    (the rest). A still AVIF or GIF is counted as video, as the page can't
    tell without opening it
  * In the address as `type=images`, `type=audio` or `type=video`, or a
    suffix as now ([WEB-20](#web-20)). Old addresses keep working
  * The indent must show in the open list in Firefox and Chromium alike. A
    `<select>` draws `<option>` padding differently in each, so the indent is
    in the text (leading em spaces) unless the control is already custom

<a id="web-16-audio"></a>
# WEB-16 (extends) Sort order

* **Problem:** Newest puts files added on one day in name order. An album is
  loaded in one day, so under the default sort a playlist of it plays its
  tracks alphabetically, not in album order
* **Decided:** a new sort, **Album**: by album artist (else artist), album,
  disc, track, then name; images after audio, in Newest order. And within
  Newest and Oldest, audio added the same day in Album order rather than name
  order, so an album added today plays in order under the default sort.
  `sort=album` in the address

<a id="web-24-audio"></a>
# WEB-24 (extends) Context menu

* For an audio file: `Open audio in new tab` (the browser's own player), then
  the name box, the tags and the note, as for images. Right-click, and `/`,
  `'` and `"` in the full window view, open it as for images
* Operation tags ([WEB-27](#web-27)): `SILMAKEGIF` isn't offered for audio
  ([REQ-15](#req-15)); with a selection mixing images and audio, it is queued
  for the images only, and a toast says so. The others apply to audio as to
  images (**Decided**)
  * Later: a general `SILEXPORT` operation (a future task, not part of this
    work) will move SIL's formats to more widely played ones: AVIF to GIF, as
    `SILMAKEGIF` does now, and any audio to MP3, for players that take
    little else. It will subsume `SILMAKEGIF`, which is kept as a name for
    backwards compatibility

<a id="web-10-audio"></a>
# WEB-10 (extends) Library statistics

* Counts are of files, and the dialog says how many are images, audio and
  video, with the audio's total playing time
* The size histogram stacks each bar from three colors: images; video and
  animations; and audio, with a legend. Hovering a bar gives each part's count
  as well as the total
  * Video and animations are told by suffix (`mp4`, `webm`, `mov`, `gif`), so
    a still GIF counts as animation, and an animated WebP or PNG as an image.
    The page has nothing better without opening each file
  * The three colors are new tokens, readable in both themes, distinct from
    one another and from the colors that mean something already (queued
    green, selected yellow, excluded red, operations purple, and the accent,
    which the library sets)
* The By Type table colors each suffix, under Type, with its kind's color, so
  the table is the legend too
* Clicking a bar still sets only the size filter ([WEB-14](#web-14)), not the
  type
* **Decided:** bins keep doubling (log2, as now) as far as the largest file
  needs, with no "and over" bin: FLAC tracks of 20 to 60 MB get their own
  bars rather than all sitting in "16 MB and over". The bins may be adjusted
  later

<a id="tech-02-websil-audio"></a>
# TECH-02 (extends) Testing

* Browser tests make 1 to 3 second clips with ffmpeg at test time (no music
  committed), with and without art, in each format a browser plays
* Chromium runs with `--autoplay-policy=no-user-gesture-required` and
  `--mute-audio` (task 2: headless Chromium refused even muted playback)
* The test server (`test/web/conftest.py`) gains HTTP Range support, without
  which Chromium can't seek and gives Ogg wrong lengths (task 2)
* Media Session is checked by its metadata and handlers being set; media keys
  can't be pressed headlessly
* The player is tested in both modes, custom and the browser's own controls
  ([WEB-37](#web-37)), so the fallback stays working
* Every player key is typed into every text box with music playing: the text
  gets it, and playback is unchanged ([WEB-39](#web-39))
* The cache ([WEB-34](#web-34)): for each kind of drift, one file is changed
  (art added, metadata rewritten in place at the same size, modification time
  set back with `touch -r`, the file removed, the field list changed) and the
  next build must probe that file only and rewrite only its cache file (all
  of them for the field list). Deleting `web/cache/` gives the same
  `audioData.js` after a build
* The real-browser checks the headless tests can't make (the next file
  starting from `ended` with no click, the desktop's now-playing panel and
  its art) are in the prototype's Checks panel. Confirmed in headless Chromium
  2026-12-19: the next file starts from `ended`
