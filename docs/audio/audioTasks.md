Task list for working out audio support. The idea itself is in
[audioLibrary.md](audioLibrary.md); each task records its findings and any
decisions back there. Tasks are meant to be taken one at a time in a fresh
session.

| # | Task | Status |
|---|------|--------|
| 1 | Explore sample metadata | done 2026-12-17 |
| 2 | Playback in WebSIL | done 2026-12-17 |
| 3 | Review the proposal | done 2026-12-18 |
| 4 | Settle questions, write requirements ([audioRequirements.md](audioRequirements.md)) | in progress: MVP built 2026-12-18 (branch `audio-mvp`); later groups to write |

# 1. Explore sample metadata

**Goal:** learn how rich the embedded metadata is, and how it differs by
source, to judge what can become tags and folder names automatically.

**Inputs:** `/abyss/Common/ToFile/Pending Music/` (read only; copy into a
scratch folder before running anything that might write)

* Bandcamp: `Sabaton - The Last Stand.mp3`
* Amazon Digital Music: 17 `NN - Title.mp3` files
* CD rip: `Pat_Benatar/Best_Shots/*.ogg` and `folder.jpg`
* `MIDI MOD/`: one MIDI file (`[0] Matrix.mid`) and two tracker modules
  (`Awakening 3.58.mod`, `Azeid Revolution 3.55.mod`, 1990s; modules are
  a later scope, so a brief look only). Neither format has artist / album
  tags as such: note what each does carry (MIDI text and track-name events,
  copyright; a module's song title, sample names, which often hold credits)
  and whether file dates are worth keeping

**Do:**

* Dump every tag from each file with repository tools (candidates:
  `ffprobe`, `mediainfo`, `exiftool`, `id3v2`, `vorbiscomment`; note which
  package each comes from)
* Per source, tabulate which fields are present: artist, album artist,
  album, title, track / disc number, release date or year, genre, composer,
  label, copyright, ISRC, MusicBrainz IDs, comments, purchase / store
  identifiers, ReplayGain, lyrics
* Note the tag format and version (ID3v2.3 / v2.4, ID3v1, Vorbis comments)
  and character encoding problems
* Embedded album art: present? size, format, how many images per file
* Audio properties: codec, bitrate (constant / variable), sample rate,
  channels, duration
* How the file names relate to the metadata (does the name repeat the track
  number, album or artist?)
* Anything personal embedded in purchased files (buyer name, email, order
  IDs) — matters if libraries are shared or published

**Output:** a findings section in `audioLibrary.md`: a field-by-source table,
which fields are reliable enough for folders and auto-tags, and the
extraction tool recommended.

# 2. Playback in WebSIL

**Goal:** listen from WebSIL, one file at a time or as a playlist that
behaves like the slideshow (WEB-07): queue the files matching the current
filters and sort order, then play them in turn.

**Do:**

* Check which formats the HTML `<audio>` element plays in current Firefox and
  Chromium on Ubuntu: MP3 and Ogg first, then Opus, FLAC, AAC / M4A for later
* MIDI: browsers do not play it natively. Options: a JavaScript synthesizer
  with a SoundFont, rendering to Ogg on load (e.g. `fluidsynth` /
  `timidity`), or no playback
* Tracker modules (`.mod`, later scope; note findings only): also not
  native. Options: libopenmpt compiled to WebAssembly (as chiptune players
  use), rendering to Ogg on load (e.g. `openmpt123`, `xmp`), or no
  playback; check what is in the Ubuntu repositories
* Album art as the tile / album icon: embedded art vs `folder.jpg`, and
  whether the browser can read embedded art itself or needs it extracted
* WebSIL's hosting (`file://` vs a local server) and what that means for
  loading audio, reading its metadata, seeking, and autoplay rules
* Gapless playback between tracks, and continuing while the tab is in the
  background
* Media Session API: keyboard media keys and the desktop's now-playing
  controls
* How audio would appear on the page: tiles (album art?), full window view
  info line, filters (type, date, release year), sort orders that make sense
  for audio (track number, album order)
* Mixed libraries: what a slideshow does when the filter returns both images
  and audio (separate modes, or images shown while music plays?)
* How audio is listed for WebSIL (whatever feeds image data today) and the
  cost for large collections
* How to test playback headlessly with pytest / Selenium

**Output:** a playback section in `audioLibrary.md` listing the challenges,
the proposed approach, and anything that needs a requirement.

# 3. Review the proposal

**Goal:** a critical pass over `audioLibrary.md`, informed by tasks 1 and 2:
technical and operational problems, suggestions, and opportunities.

**Do:** consider at least

* Artist / album as folder names: characters illegal or awkward in paths,
  case and spelling variants ("The Beatles" vs "Beatles"), "feat."
  artists, compilations and soundtracks (album artist vs track artist),
  multi-disc albums, very long names
* Name collisions in one album folder (same title, different versions), and
  what file-name cleanup does to them
* Folders derived from metadata vs the user moving files: what happens when
  the metadata is edited later, or a file is re-loaded
* Whether hashing offers anything for audio (it is not planned: see "No
  hashing" in the proposal). Duplicates may still matter: the same track
  bought and also ripped, or loaded twice. Options to weigh: none, name /
  metadata match, audio-stream checksum ignoring tags, acoustic fingerprint
  (Chromaprint / `fpcalc`); and "same song" vs "same recording" (remasters,
  live versions)
* Shared vs separate tag tree; how auto-extracted tags are named so they do
  not swamp user tags (e.g. `genre/...`, `year/...`)
* Album art: where extracted art is kept, keeping embedded and folder art
  in step, art that differs between tracks of one album
* The `audio/` move-tag semantics vs ordinary tags, and how WebSIL's queued
  changes (WEB-23, WEB-27) would express a move
* Library size, git-friendliness (REQ-10), manifest files (REQ-06),
  recovery (REQ-04), and copy / move between libraries (REQ-14) for audio
* Purchased files that carry personal data; DRM (should be none from
  Bandcamp / Amazon MP3, but worth confirming)
* Opportunities: playlists stored as tags or M3U files, MusicBrainz lookup for
  untagged rips, ReplayGain for even volume, lyrics, linking album art to the
  image side of the library

Out of scope: writing metadata back into files (a future topic for audio
and images alike).

**Output:** a review section in `audioLibrary.md` with problems ranked by
severity, suggestions, and the questions to settle before writing
requirements.
