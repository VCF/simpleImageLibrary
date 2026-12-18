Working document: adding audio files to SIL libraries. This captures the
initial idea as stated; it is not yet a requirement. Decisions made while
working through [audioTasks.md](audioTasks.md) get recorded here, and settled
parts move into `docs/requirements.md` when implementation starts.

Status: **idea, under discussion** (started 2026-12-17)

# Motivation and sources

Bring a music collection into a SIL library alongside images. Expected
sources:

* Digital storefront purchases: Amazon Digital Music and Bandcamp (currently)
* A long-accumulated, inconsistent collection of MP3 and Ogg files ripped from
  CDs over the years
* Later, possibly: free / open source music, which could be captured from a URL
  much as images are (REQ-03)

Most files are expected to come from local storage (purchases or rips).

Sample files to explore are in `/abyss/Common/ToFile/Pending Music/`:

* `Sabaton - The Last Stand.mp3` from Bandcamp
* 17 MP3s from Amazon Digital Music (`NN - Title.mp3`)
* `Pat_Benatar/Best_Shots/`: an old CD rip, Ogg files plus `folder.jpg`
* `MIDI MOD/`: one MIDI file and two tracker modules (`.mod`, later scope)

# What carries over from images

Nearly all of the image library's character should carry over:

* Simple command line interactions
* Library browsable with an ordinary file manager
* Symlinks when a file needs to appear in more than one place
* A rich HTML UI (WebSIL)
* Fully open source tooling from the standard Ubuntu repositories (TECH-01)
* An aggressive test framework (TECH-02)

# Where audio differs

The two media differ fundamentally, so audio will not fit the image framework
in its entirety:

* **No hashing or fingerprints** (REQ-05 does not apply); see below
* **No downsampling.** Audio files are stored as loaded; there is no
  equivalent of image shrinking (REQ-07)

# Tags

* Tags in some form are wanted, implemented in the file system as symlinks as
  for images (TAG-01)
* Whether audio shares the image tag tree is **undecided** (leaning shared)
* Embedded metadata is hoped to be far richer than for images, and should be
  auto-extracted into tags
* Arbitrary user-specified tags must be possible
* The Date structure (date first seen in the library, TAG-02) is used
* Release year (when the recording was released / published) should also be
  captured

# Storage layout

A library gains an `audio/` folder once it holds at least one audio file. The
core structure is `audio/$ARTIST/$ALBUM/file`:

1. The first folder is the file's **artist** (a person, band, etc.), taken
   from the file's metadata; `Unknown Artist` when there is none
2. The next folder is the file's **album**, from metadata; `Unknown Album`
   when there is none
3. The file itself sits at the bottom of this structure

Tags for audio live in the library's existing `tags/` folder, not under
`audio/`, so `audio/` holds only files.

Formats: the initial focus is **MP3, Ogg and possibly MIDI** (`.mid` /
`.midi`); tracker modules (`.mod`) are deferred to a later scope. If audio
works out, more formats will follow, so nothing should assume a fixed list.

File names:

* By default the name is kept as presented
* Optional parameter flags will clean names up: for example drop the track
  number, and drop the album name from the file name since the folder already
  holds it

Example:

```
audio/
├── Alice Bayson/
│   ├── Best of Bayson/
│   │   ├── Pet the Dog.mp3
│   │   └── Polka Fiesta.mp3
│   ├── Wuthering Heights/
│   │   ├── Not Too High.ogg
│   │   └── Thats Too Low.mid
│   └── Unknown Album/
│       └── Live at the gazebo.mp3
├── Barry Munchkin/
│   └── A Fire Upon the Deep/
│       ├── Burn Baby.ogg
│       └── Sparkly.ogg
└── Unknown Artist/
    └── Unknown Album/
        └── crickets by the shed.mp3
```

## Album art

Both forms are supported:

* **Art embedded in each file**, as Amazon and Bandcamp files carry it. This
  keeps the art with the file
* **An album folder image** such as `folder.jpg`, the older convention (the CD
  rip uses it)

Either way, album art must also serve as the **icon in WebSIL** for the file
and album. How the art reaches WebSIL (extracted to a file, read from the
audio file in the browser, ...) is for tasks 2 and 3.

## Moving files within the core structure

* The structure is populated automatically on load, but files can be moved
* A tag of the form `TAG=audio/$ARTIST/$ALBUM` is read as a **move request**
* A file lives in only one place in this core structure, so such a tag moves
  the file (a "tag move") rather than adding a second location

# No hashing

Audio files are **not** hashed. For images, hashing is an organizational
layer for managing large collections and tracking duplicates; it is not clear
it helps audio. Any case for it is a discussion point in task 3.

# Out of scope: writing metadata into files

Updating the files' own metadata (ID3 / Vorbis tags) is of interest, as is
writing EXIF into images, but it is a **future topic** for both media and is
out of scope for this work.

# Findings: sample metadata (task 1)

Explored 2026-12-17 on copies of the sample files: 1 Bandcamp MP3,
17 Amazon MP3s, 15 Ogg files from the CD rip, 1 MIDI file, 2 modules.

## Field by source

"N/M" means present in N of M files; a field not listed for a source is
absent.

| Field | Bandcamp (MP3) | Amazon (MP3) | CD rip (Ogg) | MIDI | Module |
|---|---|---|---|---|---|
| Tag format | ID3v2.3 | ID3v2.3 + ID3v1 | Vorbis comments | meta events | fixed header |
| Artist | TPE1 | TPE1; joint credits in one string ("Eurythmics, Annie Lennox, Dave Stewart") | ARTIST | – | credits in sample names (1 of 2) |
| Album artist | TPE2 | TPE2; "VARIOUS ARTISTS" on a compilation | ALBUMARTIST | – | – |
| Album | TALB, edition in name | TALB, edition / remaster in name | ALBUM | – | – |
| Title | TIT2 | TIT2, sometimes with "[Clean]" | TITLE | track name event | song title, lower case, may misspell |
| Track number | "7", no total | "N/total" | TRACKNUMBER + TRACKTOTAL | – | – |
| Disc number | – | TPOS "1/1", "1/2" | DISCNUMBER, no total | – | – |
| Date | year (2026, the edition) | year; original or reissue, mixed | full date (1989-10-10) | in copyright ("YAMAHA 1997") | – |
| Genre | – | TCON, store vocabulary | GENRE | – | – |
| Composer | – | TCOM 11/17, a single name | COMPOSER 3/15 | – | – |
| Label | – | only inside TCOP | – | text event (publisher) | – |
| Copyright | – | TCOP 9/17 (often empty) | – | copyright event | – |
| ISRC | TSRC | only inside the UITS block, 15/17 | – | – | – |
| UPC (barcode) | – | only inside UITS, 15/17 | – | – | – |
| MusicBrainz IDs | – | – | album, artist, album artist, track, disc | – | – |
| Sort names | – | – | ARTISTSORT, ALBUMARTISTSORT | – | – |
| Comment | store URL | "Amazon.com Song ID: N" | – | text event | sample names |
| Store / purchase IDs | – | Song ID; UITS transaction ID | CDDB DISCID | – | – |
| ReplayGain | LAME header only | LAME header only, 1/17 | – | – | – |
| Lyrics | – | – | – | no lyric events | – |
| Embedded art | 1 JPEG 700×700, 161 KB | 1 JPEG 600×600 (one 600×548), 24–260 KB | none; `folder.jpg` 800×791 | – | – |

Notes on the table:

* No ID3v2.4, ID3v1-only or Latin-1 files in the sample. Text frames are
  UTF-16, Vorbis comments UTF-8; no encoding damage found. Older rips in the
  wider collection may well be ID3v1 only or wrongly encoded: that is not
  covered by this sample
* Amazon's ID3v1 trailer repeats the v2 tag, cut to 30 characters (the
  Song ID is truncated). It adds nothing; read ID3v2 when both exist
* Amazon also writes empty TPE3 (conductor) and often empty TCOM / TCOP
  frames. Empty means absent. One TPE3 holds a name that is not a conductor
* Amazon dates are unreliable as a release year: Boston's 1976 debut says
  2014 (a reissue), "Greatest Hits (2024 Remaster)" says 1988. The Bandcamp
  date is the edition year (2026 for a 10th anniversary edition)
* Amazon genres are store categories ("Rock", "Pop", "Classic Rock",
  "Dance & DJ" for Eurythmics), not a curated vocabulary
* Amazon gives one composer even for songs with several writers
* The CD rip's tags are the richest: written by a MusicBrainz-aware ripper,
  so every file carries MusicBrainz IDs and sort names. Every file has the
  same set of keys, apart from COMPOSER

## Audio properties

| Source | Codec | Bitrate | Encoder | Rate / channels |
|---|---|---|---|---|
| Bandcamp | MP3 | VBR ~264 kb/s | LAME 3.99 `-V 0` | 44.1 kHz stereo |
| Amazon | MP3 | VBR 255–283 kb/s, one CBR 256 | libavcodec (15), older LAME (2) | 44.1 kHz stereo |
| CD rip | Vorbis | ~105 kb/s (112 nominal) | libVorbis 1.3.5 | 44.1 kHz stereo |
| Modules | ProTracker `M.K.` | – | – | rendered |
| MIDI | – | – | – | – |

Durations: MP3 and Ogg are reported by every tool; modules by ffprobe
(through libopenmpt); MIDI by none of the tools tried.

## File names vs metadata

* **Amazon:** `NN - Title.mp3`, where NN is the track number in two
  digits and Title is the title tag, apart from "[Clean]", which is
  dropped. No artist, album or disc number, so tracks from different albums
  share prefixes (eight `01 - ...`), and disc 2 of a set would collide with
  disc 1. The name is only usable together with the tags
* **Bandcamp:** `Artist - Title.mp3` (a single-track download); the track
  number (7) is in the tag only
* **CD rip:** `Title_With_Underscores.ogg` under
  `Pat_Benatar/Best_Shots/`. Spaces, quotes, brackets and `/` became `_`,
  so the folder and file names are a lossy copy of the tags. No track number
* **MIDI:** `[0] Matrix.mid`; the track name event says "Matrix"
* **Modules:** `Awakening 3.58.mod` and `Azeid Revolution 3.55.mod`: the
  number is the playing time (3:58 and 3:55, as rendered). The internal
  titles are lower case and one is spelled differently ("azied revolution")

## Personal data and DRM

* **No DRM** in any file: plain MP3 and Vorbis streams that play anywhere
* **Amazon** files (15 of 17) carry a **UITS** block (an RSA-signed XML
  purchase record in an ID3 PRIV frame): distributor, UPC, ISRC, a SHA-256
  of the media, a nonce, the transaction type ("Download - Paid") and a
  **transaction ID** that is different in each file. There is no name or
  email in the clear, but the transaction ID ties each file to one purchase,
  and so to the buyer's account at the store. The other two files carry a
  zero-filled placeholder of the same frame. Also present: a catalog "Song
  ID" in the comment (not personal)
* **Bandcamp:** nothing personal; the comment is the band's store URL
* **CD rip:** nothing personal; DISCID and MUSICBRAINZ_DISCID identify the
  disc, not the owner
* Since files are stored as loaded, a shared or published library would
  carry the Amazon transaction IDs. ffprobe exposes the whole block as an
  `id3v2_priv.www.amazon.com` tag (several KB, padded with NULs), so it must
  never be copied into tags or into anything WebSIL publishes

Licensing (store terms checked 2026-12-17):

* **Amazon** forbids removing the identifiers. Its Music Terms of Use (last
  updated 2026-09-30) say the customer may not "modify, reverse engineer,
  circumvent, decompile, disassemble, dupe, or otherwise tamper with ... (c)
  the Unique Identifiers" (section 3.3). Section 4.3 defines them as the
  identifiers record companies require in the metadata, and says they "may
  contain information that can be used to identify you as the owner".
  Section 3.1 also limits Purchased Music to "personal, non-commercial
  purposes" and forbids sharing it or editing it. Stripping the UITS block
  would plainly breach section 3.3. Sharing the files at all is already
  outside the licence, whether stripped or not
* **Bandcamp**'s Terms of Use (effective 2026-05-07) say nothing about
  identifiers, watermarks, DRM or tag editing. The fan licence is to "use,
  modify and reproduce the Content ... solely for personal, non-commercial
  use", and users must "abide by and maintain all copyright notices"
* Consequence for SIL: store purchased files exactly as loaded (the plan
  already does this) and never strip or rewrite the UITS frame. The
  protection that matters is the rule above: never copy the frame's
  contents into tags, manifests or WebSIL output. A library meant for
  sharing would have to leave out store purchases, not clean them

The UITS media hash did not match a SHA-256 of the file's audio bytes (with
the ID3 tags removed), so it cannot serve as a ready-made duplicate key
without knowing exactly what it covers.

## MIDI and modules

* **MIDI** (`[0] Matrix.mid`, format 0, one track): a track name
  ("Matrix"), a copyright event ("YAMAHA 1997"), and a text event naming the
  producer (Yamaha Musicsoft Europe). Also a tempo (133 bpm), 22 SysEx
  messages and the General MIDI programs used. No lyrics, no artist or
  album, no duration from any tool. ffprobe cannot read it; mediainfo
  recognizes it but reports nothing else
* **Modules** (`M.K.`, 31 samples): a 20-character song title, and sample
  names that hold the credits by convention. One file has "#by bjorn lynne",
  "#by el cubo", "#ripped by nemesis1" and "#from crusader's experiments";
  the other has only disk / sample names ("st-07:SpHitItNow"). ffprobe
  returns the title, the tracker ("Generic ProTracker or compatible"), all
  sample names joined as the comment, and the duration
* **File dates:** the MIDI file's is 2004 (copyright 1997) and the modules'
  are 1990 and 1995. For these formats the file date may be the only clue
  to age, so it is worth keeping. For purchases it is just the download
  time (all today), and for the rip it is the rip date (2020-01-17)

## What can become folders and tags

Folders:

* **Artist (the track artist)** is the first folder (decided; see "Settled
  questions"). It is present in every tagged file. A compilation is
  deliberately spread out, one folder per performer: Amazon's "Soft Rock
  Classics" track by John Parr goes under `John Parr/Soft Rock Classics/`.
  Album artist ("VARIOUS ARTISTS" there) stays available as metadata. Joint
  credits in one string ("Eurythmics, Annie Lennox, Dave Stewart") make an
  untidy folder name: for task 3
* **Album** is present in every tagged file. Edition suffixes ("(Reissue -
  Deluxe Edition)", "(2024 Remaster)") are part of it, so editions of one
  album stay apart
* **Track and disc number** are reliable enough to sort by, and to prefix
  file names during cleanup. Disc numbers are needed to avoid collisions
* MIDI and modules have no artist or album: they would land in `Unknown
  Artist/Unknown Album`, unless module credits are parsed (not reliable)

Auto-tags (reliable enough):

* **Genre** (Amazon, CD rip): present wherever there is a tag, but a store
  vocabulary
* **Year** from the date, read as "release of this edition", not original
  release. Only the CD rip gives the release date of the album itself
* **Composer**: partial; a single name on Amazon, rare on the rip

Worth keeping but not as tags: ISRC, UPC and MusicBrainz IDs (for
duplicate detection and lookup), the store and sort names.

Not usable: copyright text (free form and often empty), comments, the
Amazon UITS block (personal; see above), TPE3.

The same song arrives from two sources in the sample: "Shadows Of The
Night" (Amazon, from a 1994 compilation, 218 s) and "Shadows of the Night"
(CD rip, 262 s). The case of the title differs, and so do the
recordings. This is an example for the duplicates question in task 3.

## Extraction tool

**Recommended: `ffprobe`** (package `ffmpeg`, already a SIL dependency).

* Reads ID3v2 / ID3v1, Vorbis comments and (through libopenmpt) tracker
  modules; gives duration, codec, bitrate, sample rate and channels; one
  call takes about 40 ms
* Shows embedded art as an attached-picture stream with its size.
  `ffmpeg -i FILE -an -c:v copy -f image2 cover.jpg` extracted the Bandcamp
  cover byte for byte
* Caveats: tags sit on the *format* for MP3 but on the *stream* for Ogg; it
  lower-cases names it knows (`album_artist`, `track`, `disc`) and passes
  others through unchanged (`TSRC`, `MUSICBRAINZ_ALBUMID`), so names need
  normalizing. It does not say whether a file is VBR or CBR, and shows
  ReplayGain from the LAME header only as side data. Ignore
  `id3v2_priv.*`
* **MIDI is not covered.** The meta events (track name, copyright, text)
  take a short parser, or the file name alone could serve. `python3-mido`
  is in the repositories, but Python is test-only in SIL today

Others:

| Tool | Package | Installed | Notes |
|---|---|---|---|
| `mediainfo` | `mediainfo` | yes | recognizes MIDI, but reports nothing else for it; adds nothing over ffprobe here |
| `mid3v2` / mutagen | `python3-mutagen` | yes | the most exact (raw frames, ID3 version, VBR mode); good for tests, would add Python to the runtime |
| `exiftool` | `libimage-exiftool-perl` | no (12.76 available) | not tried |
| `id3v2` | `id3v2` | no | ID3 only |
| `vorbiscomment` | `vorbis-tools` | no | Ogg only |
| `openmpt123`, `xmp` | same names | no | module players / renderers, for task 2 |
| `fluidsynth`, `timidity` | same names | no | MIDI renderers, for task 2 |

# Findings: playback in WebSIL (task 2)

Tested 2026-12-17 in headless Firefox 162 and Chromium 158 (Linux Mint, the
`.deb` builds), with a probe page opened both from `file://` and from
Python's `http.server`. It used the task 1 samples and short clips made
with ffmpeg, all muted. Unmuted playback and the autoplay policy were tested
with and without the browsers' autoplay settings. Media keys, the desktop's
now-playing controls and background tabs could not be tested headlessly;
what is said about them below is the browsers' documented behaviour, still
to be confirmed in a real session.

## Formats

| Format | Firefox | Chromium |
|---|---|---|
| MP3 | plays | plays |
| Ogg Vorbis | plays | plays |
| Opus (`.opus`, Ogg, WebM) | plays | plays |
| FLAC (`.flac`, in Ogg) | plays | plays |
| AAC (`.m4a`; raw `.aac`) | plays (raw `.aac` duration 10% long) | plays |
| WAV | plays | plays |
| MIDI, tracker module | error: no decoder | error: no decoder |

* Every format in the initial scope and the "later" list plays natively.
  `canPlayType` gives "maybe" in Firefox for MP3 and FLAC even though both
  play, so the page should not rely on it
* Both browsers trim the MP3 encoder delay: a 1.000 s clip reports 1.000 s
* An `<audio>` element plays any of these. One kept for the whole page
  (rather than one per track) is simplest

## Hosting: `file://` vs a server

`file://` is the better host for audio, which suits WEB-01:

| | `file://` | Python `http.server` |
|---|---|---|
| Seeking | works in both | Chromium: **none at all**; Firefox: works, but MP3 only within the part downloaded so far |
| Duration | exact in both | Chromium: Ogg wrong (3 s clip said 0.57 s), Opus and Ogg FLAC unknown |
| `fetch` / XHR of a file | **refused** in both | works |
| Web Audio from an `<audio>` element | silence in both (cross-origin) | real samples |

* The server column is about Python 3.12's `http.server`, which has no
  HTTP Range support. The WebSIL tests use it (`test/web/conftest.py`), and
  a user might use `python3 -m http.server` to share a library. The test
  server needs Range support before any test can seek
* Because `fetch` is refused on `file://`, **the page cannot read a file's
  bytes**: no tags, no embedded art, no decoding. Everything it shows must
  come from SIL's data files, as for images
* Web Audio gets silence on `file://`. That rules out a level meter or
  visualizer and true gapless playback (below). Volume still works on the
  element. ReplayGain could be applied as volume, but only to make tracks
  quieter: volume can't go above 1, so positive gains are capped
* Both browsers count `file://` as a secure context, so Media Session is
  available

## Autoplay

* Both refuse unmuted `play()` with no user gesture. Headless Chromium
  refused even muted playback; Firefox allows muted
  (`getAutoplayPolicy` says `allowed-muted`)
* A click on Play, a tile or a key is the gesture that starts playback. Both
  browsers then remember that the user has interacted with the page, so
  starting the next track from the `ended` event should be allowed. Not
  testable headlessly: confirm early in implementation. Reusing the same
  one or two elements, rather than creating new ones, is the safe pattern

## Moving between tracks (gapless)

Measured from the `ended` event of one 1 s clip to the `playing` event of the
next:

| Method | Firefox | Chromium |
|---|---|---|
| Two elements, the next loaded ahead | 0 ms | 1 ms |
| One element, `src` changed | 1–6 ms | 8–15 ms |

* Two elements, alternating, with the next track loaded ahead, give the
  shortest gap. This matches the full window view, which already loads the
  next image ahead (WEB-04)
* The events don't measure what is heard, which adds output latency, so
  even two elements are not truly gapless. True gapless needs Web Audio
  with decoded data, which `file://` rules out. Albums meant to play
  continuously (live, classical, DJ mixes) will have a short break between
  tracks. I suggest accepting this
* **Background tabs:** playback continues in a hidden tab. Timers in hidden
  tabs are throttled (Chromium: once a second, and once a minute after 5
  minutes, except while the tab is playing sound). So the playlist must move
  on from the `ended` event, never from a timer

## Media Session

* `navigator.mediaSession` exists in both, on `file://` too
* Set `metadata` (title, artist, album, artwork) for each track, and
  handlers for `play`, `pause`, `previoustrack`, `nexttrack` and `seekto`.
  The keyboard's media keys and the desktop's now-playing controls (MPRIS on
  Linux) then work
* Untested: whether the desktop shows artwork given as a `file://` URL

## Album art

* The browser can't read embedded art: `fetch` is refused (above), and a
  `<video>` element given an MP3 with a cover shows nothing (0×0 in both)
* So SIL must extract it to an image file, at load.
  `ffmpeg -i FILE -an -c:v copy` copies it byte for byte (task 1)
* Proposed: one image per album folder. Use the source's `folder.jpg` (or
  `cover.jpg` etc.) if there is one, otherwise extract the first track's
  embedded art. It would be kept in the album folder as `folder.jpg`, the
  convention other players and some file managers read. Extracting at load
  means `BUILDWEB` never has to run ffmpeg. Where art is kept, and art that
  differs between tracks of one album, are for task 3
* The sample's art is 600–800 px and 24–260 KB, which is fine for 180 px
  tiles. Tracks of one album share one file, which the browser loads once

## MIDI

| Option | Verdict |
|---|---|
| JavaScript synthesizer with a SoundFont | **No**: WEB-01 allows no vendored libraries, and a General MIDI SoundFont is large (FluidR3, 142 MB) |
| Render to audio with `fluidsynth` | **Recommended**: `[0] Matrix.mid` (4:11) rendered in 4.9 s; 3.8 MB as Opus 128 kb/s |
| Render with `timidity` | Works (7.5 s for the same file, using the same SoundFont) |
| No playback | The fallback when no renderer is installed |

* `fluidsynth` and `fluid-soundfont-gm` are in Ubuntu's universe
  repository (2.3.4 and 3.1). Both should be optional: without them, a MIDI
  file is listed but doesn't play, and a note gives the install command
* The render peaked at 0 dB, so it may clip. Render with lower gain (`-g`)
* The sound depends on the SoundFont, so a render is **derived**, not part
  of the library: keep it in `web/` (e.g. `web/render/`), out of git
  (WEB-02), made by `BUILDWEB` for any MIDI file that has none yet. Collections
  of MIDI files are small, so the cost is a few seconds per new file

## Tracker modules (later scope)

* **ffmpeg already renders them**, through libopenmpt (`libopenmpt0t64`,
  installed with ffmpeg): `Awakening 3.58.mod` rendered in 3.5 s, its
  length exact (238.2 s). No new package is needed; `openmpt123` and `xmp`
  are in the repositories if ever wanted
* libopenmpt as WebAssembly (what chiptune web players use) is ruled out
  by WEB-01, as for a MIDI synthesizer
* So modules can be handled like MIDI: rendered into `web/render/`

## How audio reaches the page

* Today `BUILDWEB` writes `web/imageData.js` from `find` over `images/` and
  the tag links. It never opens an image, so it is fast
* Audio needs per-track metadata. ffprobe took **45 ms a file** over NFS (18
  MP3s in 0.81 s), so probing at each build would take about 7–8 minutes
  for 10,000 tracks
* Proposed: extract metadata once, at load, into a library file, and have
  `BUILDWEB` only read it. It belongs with the loader's list of captured
  fields (see "Settled questions")
* A separate `web/audioData.js`, also loaded with `<script src>`, would keep
  image-only libraries as they are. Each row would hold path, suffix, bytes,
  date added, tags, title, artist, album, disc, track, release year,
  duration and art. Artist, album and art would be numbers indexing lists,
  as tags are now. At about 120 bytes a row, 50,000 tracks make about 6 MB,
  which is fine
* **Identity:** the queue and manifest name images by hash (WEB-23). Audio
  has none, so a queued change has to name a file some other way. A path
  relative to `audio/` is the obvious choice, but a tag move changes it.
  A short ID given at load would not change. This ties into task 3's
  hashing question

## On the page

* **Tiles:** the album art, fitted or filled as for images (WEB-17); with no
  art, a note glyph and the title. A label as for video, e.g. `♪ mp3`. The
  tooltip: title, artist, album, track, release year, duration, tags
* **Layout:** a third layout, **By Album**, like By Tag (WEB-18): a header
  `Artist / Album (year)` over the tracks in disc and track order
* **Full window view:** the art large, with the player's controls. The info
  line (WEB-05) shows `track n/total`, title, artist, album, year, duration
  and tags. The keys stay as for images: Space plays or pauses, Left and
  Right go to the previous and next track. Shift+Left and Shift+Right could
  seek 10 s
* **Filters:** the type filter (WEB-15) already works by suffix. It could
  add *All images* and *All audio* above the suffixes, which saves a new
  filter. The date filter works as it is (date added, TAG-02). New: a
  release year range. Tags and size work as they are
* **Sort:** a new *Album order* (artist, album, disc, track), which suits
  audio best. Name sorts by title. Newest, Oldest, Largest, Smallest and
  Random work as they are. Possible later: Artist, Release year, Duration
* **Statistics** (WEB-10): the total playing time

## Mixed libraries and the slideshow

Proposed: keep the player separate from the view.

* A **player bar** in the toolbar holds the **playlist**: the audio the
  filters showed, in the sort order, when Play was pressed. It is a fixed
  snapshot, so changing the filters while music plays doesn't jump to
  another track. A button refills it from the current filters
* The player keeps going while the user browses, filters, or runs the image
  slideshow. That gives "images shown while music plays" without mixing the
  two in one sequence
* The Slideshow button (WEB-07) runs images as now. If the filters show only
  audio, it fills the playlist and plays it
* In the full window view of an image, stepping and the slideshow skip
  audio entries. Otherwise a mixed filter would stop at every track
* The alternative, one sequence where a track plays until it ends and then
  the slideshow moves on, mixes two kinds of timing and is harder to
  explain. Not recommended

## Testing headlessly

* pytest and Selenium in Chromium, as now. Add
  `--autoplay-policy=no-user-gesture-required`, as headless Chromium refused
  even muted playback, and `--mute-audio`
* Make the clips with ffmpeg at test time, as `video_clip` does, so the
  repository holds no binary audio. 1 s clips are enough: `ended` fired
  reliably in both browsers, so the playlist moving on can be tested
* The test server must support HTTP Range, or Chromium can't seek and reports
  wrong durations. That means a small Range handler in `conftest.py`
* Media Session: check that `metadata` and the action handlers are set.
  The keys themselves can't be pressed in a headless browser
* Firefox: no repository package provides `geckodriver` for the `.deb`
  Firefox. Mint's `firefox-geckodriver` is an empty transitional package;
  only the Firefox snap includes the driver (`firefox.geckodriver`). So on
  this machine Selenium runs Chromium only. The probe instead ran Firefox
  headless and had the page post its results back to a small local server.
  That needs no driver, and could cover a few Firefox checks if wanted

## Needs a requirement

* Formats played natively, and which are rendered (MIDI, later modules)
* Album art: extracted at load, where kept, and the fallback order
* MIDI rendering: optional dependency, the message when it is missing, where
  renders live
* Metadata extracted at load, and the audio data file for WebSIL
* How the queue and manifest name an audio file (identity, above)
* The player bar and playlist; By Album layout; Album order sort; the type
  filter's groups; the release year filter
* The slideshow with audio, and skipping audio in the image view
* Media Session support
* Accepting short breaks between tracks (no true gapless) on `file://`

# Settled questions

* Core structure is `audio/$ARTIST/$ALBUM`, with no `Artist` level; tags use
  the existing `tags/` folder (2026-12-17)
* `.ogm` in the first draft meant `.ogg` (2026-12-17)
* `$ARTIST` is the **track artist** (TPE1 / ARTIST), not the album artist:
  the performer is the most informative first level, and a compilation is
  spread out by performer on purpose (2026-12-17)
* Metadata keys will be handled through a growing list of **known,
  captured** and **known, ignored** fields. The loader reports any key on
  neither list so that it can be considered, and the same list records how
  each field is normalized (2026-12-17)
* Album art: both embedded and folder images; it must work as the WebSIL icon
  (2026-12-17)
* Tracker modules (`.mod`) are a later scope, not the initial one
  (2026-12-17)
