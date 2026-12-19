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
* Added 2026-12-18, from the Free Music Archive (FMA): `Alien Operator -
  Acid Planet.mp3`, `Alien Operator - Alien Operator.mp3` and `Binärpilot -
  Ah Celebrate.mp3`. See "Findings: Free Music Archive samples"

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

> **Superseded 2026-12-18:** audio is stored in `images/` by its audio ID,
> as images are, and browsed through tags. See "Settled questions".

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

> **Superseded 2026-12-18:** audio is stored in `images/` by its audio ID,
> as images are, and browsed through tags. See "Settled questions".

Audio files are **not** hashed. For images, hashing is an organizational
layer for managing large collections and tracking duplicates; it is not clear
it helps audio. Any case for it is a discussion point in task 3.

# Out of scope: writing metadata into files

> **Superseded 2026-12-18:** SIL may update metadata, keeping to each
> store's licence. See "Settled questions".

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

## Free Music Archive samples

Explored 2026-12-18: three MP3s, two by Alien Operator (album "Acid Planet
Zuberon", tracks 2 and 3) and one by Binärpilot ("Remember C64?", track 6).

| Field | FMA (MP3) |
|---|---|
| Tag format | ID3v2.4, UTF-8 text (genre UTF-16 in two); ID3v1 trailer in 2 of 3 |
| Artist / album artist | TPE1 / TPE2; `Binärpilot` / `Binaerpilot` in one file |
| Album, title, track | TALB, TIT2, TRCK as a bare number ("2"), no total |
| Date | TDRC as a full timestamp ("2017-02-10 15:08:16"): the upload, not the release. ffprobe gives it as `date` with a `T`, and again as `TDAT` |
| Genre | "Acid", "Chip Music" |
| Copyright | TCOP holds the licence: "Attribution-Noncommercial-Share Alike 3.0 United States: http://creativecommons.org/licenses/by-nc-sa/3.0/us/" |
| Comment | several lines, CRLF: `URL:` (the track's FMA page), `Comments:`, `Curator:`, `Copyright:` (the licence again) |
| Other | `PRIV` frames `PeakValue` and `AverageLevel` (Windows Media Player) in 2 of 3 |
| Embedded art | JPEG 1000×1000, 570 KB, in 2 of 3; the picture's stream has its own `comment=Cover (front)` |
| Audio | CBR 320 kb/s with no `Xing` header (2); CBR 192 kb/s, LAME 3.93 with `Info` header (1); 44.1 kHz stereo |

* SIL's MP3 ID rule (AUD-02 draft) gives ffmpeg's ID for all three: the
  first ID3v2.4 files, and the first without an ID3v1 trailer
* `TDAT` holds a full timestamp here, but in ID3v2.3 it is `DDMM`, so it is
  ignored, never read as a year (TAG-05 draft)
* The file names are `Artist - Title.mp3`, as Bandcamp's. FMA's own URL for
  Binärpilot drops the letter (`Binrpilot`)
* `ä` is a Latin-1 letter, which REQ-16 and TAG-03 already keep. The file
  name and tags are in composed form (NFC). Decomposed `ä` (as a Mac writes)
  would lose its mark in SIL's cleaning, so text is to be converted to NFC
  first (REQ-16 draft)
* Nothing personal, no DRM, no store identifiers

Licensing (FMA terms, https://freemusicarchive.org/terms_of_use, undated,
read 2026-12-18; CC BY-NC-SA 3.0 US legal code):

* FMA adds no terms of its own to a track: each carries its artist's licence
  (s.7, s.11(a)), and its License Guide says FMA "cannot alter nor change the
  terms of a music licence". Licences vary by track, so "from FMA" doesn't
  mean "shareable"
* The three samples are CC BY-NC-SA 3.0 US: copying and sharing are allowed
  when not "primarily intended for or directed toward commercial advantage"
  (s.4(c)). Every copy must keep "all copyright notices" intact, credit the
  author and title, and include the licence or its URI (s.4(a), 4(d)).
  Adaptations must be labelled and shared under the same licence (s.3(b),
  4(b))
* Nothing on tags, identifiers or DRM, beyond s.4(a)'s ban on adding
  "technological measures". Whether editing tags or adding art makes an
  adaptation isn't said; it seems unlikely, as the recording is unchanged
* FMA forbids "automated requests" to the site (s.6(e)) and "deep links" to
  its MP3 files from other sites (s.6(d))
* Compared with the stores: more open than Amazon (personal use only, no
  sharing, identifiers untouchable) and Bandcamp (personal use only,
  "maintain all copyright notices")
* Consequences for SIL: keep copyright and licence notices intact, as store
  identifiers are kept (see "Settled questions"). FMA files carry no
  commercial marker, so they go into git (REQ-10 draft), which these
  samples' licence allows. They aren't committed to SIL's own repository as
  test files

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

# Review of the proposal (task 3)

Reviewed 2026-12-18 against the findings of tasks 1 and 2 and the image
requirements. The checks below ran on copies of the samples: an audio-stream
checksum before and after tag edits, Chromaprint fingerprints of a re-encode
and of different recordings, loudness, and how `file(1)` and SIL's current
format check see audio files.

Problems are ranked **critical** (shapes the design: settle before anything
else), **high** (will bite with real collections), **medium** and **low**.
The numbers (C1, H2, ...) are referred to in the questions at the end.

## Critical

**C1. An audio file has no identity.** The image side relies on the hash
throughout. Broken tag links are repaired by the file name they point to
(REQ-09). `REMOVE` and `UNTAG` find a stored image by hash, source or
identical file (REQ-11). `COPY` and `MOVE` accept only hashes (REQ-14). The
WebSIL queue and manifest name images by hash (WEB-23), and sources and
names are keyed by it (REQ-05, REQ-16). An audio file's only name is its
path, which a move changes. Without an identity:

* A file moved in a file manager breaks every tag link to it, and nothing
  records where it went
* A WebSIL manifest can't name a file. A path relative to `audio/` breaks on
  a move, and REQ-06 reads relative paths against the manifest's own folder
  (often Downloads), not the library
* A file loaded twice is stored twice
* The metadata file that feeds WebSIL (task 2) has no stable key, so git
  can't merge it line by line

Suggestion: give each file an **ID taken from a checksum of its audio
stream**, not of the whole file:
`ffmpeg -i FILE -map 0:a -c copy -f hash -hash sha160 -`. Tested: the ID
stayed the same after changing the title and artist, removing the cover art,
rewriting ID3v2.3 as v2.4 and cutting off Amazon's ID3v1 trailer, and for an
Ogg file whose TITLE was changed. The file's `sha1sum` changed every time.
It takes 0.1 s for an 8 MB MP3.

* This keeps "no hashing" as the proposal meant it: files are not named or
  stored by hash, and there are no fingerprints on the normal path. The ID
  only identifies
* Kept in an index, e.g. `audio/tracks.txt` with lines `<id> <path>`, and
  accepted wherever a hash URI is. A 40-hex SHA-1 has the same shape as an
  image hash, so one URI form would serve both
* `CHECK` can't verify an ID with `sha1sum`; it needs ffmpeg and a read of
  the whole file: about 17 minutes for 10,000 tracks on a local disk, more
  over NFS. It could be an option rather than part of every `CHECK`

**C2. Tag links collide.** An image's tag links are named by its hash, or
by its name numbered `~1`, `~2` (REQ-16). The proposal implies an audio
link is named after the file, which is unique only within one album folder.
A tag folder gathers tracks from many albums, and so does each day of
`tags/Date`. "Heartbreaker" exists by Pat Benatar and by Led Zeppelin, and
every album has an "Intro". In the sample, the Amazon `07 - Shadows Of The
Night.mp3` and the rip's `Shadows_of_the_Night.ogg` differ only in suffix
and case once names are cleaned up. Suggestion: name links
`Artist - Title.ext` from the metadata, numbered `~N` on a clash, ignoring
case, as REQ-16 does. The file name in the album folder is unaffected.

**C3. The `audio/` move tag can't carry real names, and a move isn't a
tag.** TAG-03 allows only letters, digits, space, `_` and `-` in tags. The
sample's albums include "Greatest Hits (2024 Remaster)", "Touch (Reissue -
Deluxe Edition)" and "The Last Stand (10th Anniversary Edition)"; common
artists include "AC/DC", "Guns N' Roses" and "Earth, Wind & Fire".
`TAG=audio/Journey/Greatest Hits (2024 Remaster)` would be cleaned to
`Greatest Hits 2024 Remaster` and would move the file into a new folder
beside the real one. And none of the tag machinery fits a move:

* `UNTAG`, `UNTAG=*`, `LINK` and `REMAP` (REQ-11) would mean nothing, or
  something wrong
* `Untagged` (TAG-03) and the tag tree (WEB-21) would treat a move as a tag
* The queue's rule that an addition cancels a queued removal (WEB-23) has no
  meaning for a move
* `audio` becomes a word users can't have as an ordinary tag

Suggestion: a parameter of its own, e.g. `PLACE=Artist/Album`, following the
folder name rules (H1) and applying to later URIs as `TAG` does. In WebSIL
it would be an operation like those of WEB-27 (say `SILPLACE`) that asks for
the place. The same parameter serves files with no metadata at load (MIDI,
modules, old rips): set the place up front instead of moving the files
later.

## High

**H1. Folder and file names need their own character rules.** Metadata holds
characters that file systems refuse, and that the name rules remove:

* `/` appears in a sample title ("Suffer the Little Children / Hell Is for
  Children (live)") and in artists ("AC/DC"); `"` in another sample title
  ("Invincible (Theme From "The Legend of Billie Jean")"). `:` `?` `*` are
  common in titles and refused by FAT32, exFAT, NTFS and SMB shares
* `'`, `(`, `)`, `&`, `!` and `[ ]` are everywhere ("Don't Stop Believin'",
  "Summer Of '69", "St. Elmo's Fire (Man In Motion)", "Africa [Clean]").
  REQ-16 removes them ("Dont Stop Believin"), and TAG-03 removes more
* REQ-16 and TAG-03 allow only Latin-1 letters. A Japanese, Cyrillic or Greek
  artist name would be emptied, and every such artist would land in
  `Unknown Artist`
* Leading dots ("...And Justice for All") make hidden folders. Windows
  refuses trailing dots and spaces, and device names (`CON`, `AUX`)
* Macs write Unicode in decomposed form (NFD): "Björk" from a Mac and from
  Linux would make two folders
* Length: ext4 allows 255 bytes per name and FAT32 255 characters; some
  Windows tools stop at 260 characters for the whole path. Classical titles
  can pass 200 bytes. "The Best Of Asia 20th Century Masters The Millennium
  Collection" (sample) is 63

Suggestion: for folder and file names (not tags), keep UTF-8, normalize to
NFC, and replace only what some file system refuses (`/ \ : * ? " < > |`
and control characters), for example `/` with `-` and `"` with `'`. Remove
leading dots and trailing dots and spaces, add a prefix to a device name, and
cut each part to a limit, e.g. 100 bytes, at a character boundary. The
metadata file keeps the exact strings for WebSIL to show. This departs from
REQ-16 deliberately (Q3).

**H2. One artist, many spellings.** The sample has "Eurythmics, Annie
Lennox, Dave Stewart". Elsewhere: "The Beatles" and "Beatles", "Pat
Benatar" and "PAT BENATAR", "Artist feat. Other". Splitting at commas would
be wrong ("Earth, Wind & Fire", "Crosby, Stills, Nash & Young"). On a file
system that ignores case (Mac, Windows, FAT32, and a git clone on any of
them), "Pat Benatar" and "Pat benatar" are one folder, and git can't check
both out. Suggestions:

* Match an existing folder ignoring case (after NFC), and reuse its
  spelling: the first in wins, as names are matched ignoring case (REQ-16)
* Remove a trailing ` feat. X`, ` ft. X` or ` featuring X` from the folder
  name, keeping the full string in the metadata
* An alias file the user edits, as `RemappedTags.txt` is for tags (REQ-11):
  `Eurythmics, Annie Lennox, Dave Stewart` → `Eurythmics`, applied at load
* The load report lists each new artist folder, and flags names with `,`,
  `&`, `/` or `feat`, so the user can add aliases early
* MusicBrainz artist IDs (on the rip only) can join spellings where present
* No automatic handling of a leading "The"

**H3. Collisions and order inside an album folder.**

* Amazon names don't carry the disc number. Disc 1 and disc 2 of Bryan
  Adams' "Anthology" (disc 1/2 in the sample) both have `01 - ...` names: no
  clash unless the titles match too, but the discs interleave in a file
  manager's name order
* Two tracks with one title in one album: a studio and a live version, or a
  deluxe edition's demo of the same song if the title doesn't say so
* Untagged rips named `Track 01.mp3` from different CDs all go to `Unknown
  Artist/Unknown Album/` and clash for certain
* Cleanup that drops the track number loses album order, in a file manager
  and in any player that plays a folder by name, and makes same-title clashes
  more likely

Suggestion: a clash is numbered `~N` as in REQ-16. It never overwrites, and
is never a duplicate unless the ID matches (C1). Cleanup should rewrite the
number rather than drop it: `07 Title.mp3`, or `2-07 Title.mp3` on a
multi-disc album. A file with no album metadata keeps its name.

**H4. Location and metadata drift apart.** The place is set from the
metadata at load. Later:

* The user edits tags with another program (Picard, EasyTag). The file's
  `sha1sum` changes but its ID (C1) doesn't; the folder no longer matches
  the artist. Should SIL move the file?
* The user moves the file in a file manager: its tag links break (C1)
* The file is loaded again, from another folder or a fresh download

Suggestion: **the place is decided once, at load, and changes only by an
explicit move**: `PLACE`, the alias file, or a file-manager move that
`REBUILD` then records. Loading a file again finds it by ID as a duplicate:
it gains any new tags and keeps its place and date, as an image `DUPE`
does. `CHECK` reports files whose size or modification time differs from
the index (metadata edited since load), and audio files missing from the
index. `REBUILD` re-reads their metadata and relinks moved files by ID, but
doesn't move anything back.

**H5. Library size and git (REQ-10).** The sample's MP3s average 8.3 MB
(Ogg 3.7 MB), so 10,000 tracks is about 80 GB. With git, every clone
holds all of it, and history keeps every file ever removed (REQ-10's known
limits). Git handles large binary files poorly (long repacks and clones).
And purchased files may not be shared at all (task 1, licensing). Options:

* Keep `audio/` out of git and share only tags and metadata. Tag links to
  audio then dangle in a clone
* git-annex (10.20240129) or Git LFS (3.4.1), both in the repositories: git
  holds pointers, and the content lives elsewhere. git-annex already works
  with symlinks and needs no server
* Separate audio libraries, so an image library's repository stays small
* Audio files in git as they are, accepting the size

At least, the audio index and metadata files should be merged by `union` in
`.gitattributes`, as `sources.txt` is (Q9).

**H6. Recognizing audio by content.** SIL judges a file's format by its
content (REQ-04). `file(1)` gives `audio/mpeg`, `audio/ogg`, `audio/midi`,
`audio/x-mod` and `audio/x-m4a` for MP3, Ogg, MIDI, a module and an M4A.
That makes the MIME type a good first test, and it covers MIDI, which
ffprobe can't read. But an audio-only MP4 or WebM (Opus in WebM is common
in downloads) is `video/mp4` or `video/webm`. SIL's video check
(`videoFormat` in `src/image.sh`) then finds no video stream, so the file
would fail as a damaged video. The rule needs to be: a video container with
an audio stream and no video stream other than cover art is audio. Today an
audio file fails as `NOTIMAGE`; it needs its own path, and the outcome names
and messages in REQ-08 assume images.

## Medium

**M1. File dates and REBUILD.** Task 1 found that the file date may be the
only clue to a MIDI file's or module's age. But `REBUILD` dates an undated
image by its file's modification time (REQ-09), which storing sets. A module
stored with its 1990 modification time would be dated 1990 in `tags/Date`.
Suggestion: record the original file date in the metadata at load, and set
the modification time as for images.

**M2. Automatic tags.**

* Put them under reserved top-level tags, as `Date` is: e.g. `Genre/Rock`,
  `Released/1989`. If users can't apply them with `TAG` (as for `Date`), the
  tree stays a true copy of the metadata, and `REBUILD` can remake it
* Genre needs TAG-03's characters ("Dance & DJ" becomes "Dance DJ"),
  matching ignoring case, and a map for numeric ID3v1 genres (`(17)`),
  which older rips may have
* Leave composer, label, ISRC and the like out of tags: they would add a tag
  for each person. WebSIL can filter on them from the data
* A release year tag helps in a file manager, but WebSIL's year filter
  (task 2) doesn't need it, and the year is often the edition's, not the
  original release's (task 1)
* `Untagged` (TAG-03): automatic tags shouldn't count, so `Untagged` still
  means "the user hasn't tagged it"
* Shared tag tree (leaning shared): suggest yes. A tag such as `Favorites`
  across images and music is natural, and WebSIL's type filter separates
  them. But every action that walks tags (`CHECK`, `REBUILD`, `BUILDWEB`,
  `UNTAG`, `REMAP`) must tell links into `audio/` from links into `images/`,
  and `CHECK`'s image rules (links named by REQ-16, targets named by hash)
  must not apply to audio
* Size: Date, Genre and Released make three links a track, 30,000 for
  10,000 tracks. That is fine, but every tag walk reads them

**M3. Album art.**

* Spreading a compilation by track artist (settled) gives many one-track
  album folders: "Soft Rock Classics" could become 25, each with a copy of
  one `folder.jpg` (git stores identical files once). WebSIL's By Album
  layout (task 2) should group by album and album artist, not by folder, or
  the compilation is never seen whole
* A second load into an existing album folder may bring different art:
  keep the first, and report it
* Tracks of one album with different art (singles collections, some
  compilations): use folder art for the album, and keep per-track art only
  where it differs, in a derived cache named by the art's own `sha1sum`
  (e.g. `web/art/`), so each picture is kept once
* `CHECK` must accept `folder.jpg` (and whichever other names are adopted) in
  album folders, rather than reporting it as an unexpected file

**M4. Manifest lines that look like something else.** REQ-06 reads a line
shaped `NAME=VALUE` as a parameter (reported and ignored if unknown), and a
line in quotes as a name (REQ-16). Music file names hit both: `E=MC2.mp3`
is taken as an unknown parameter `E` (`looksLikeParam` in `src/params.sh`),
and a file named `"Heroes".mp3` would be read as a name. Images have the same
problem, but song titles make it far more likely. Starting the path with
`./` avoids it. Suggest saying so in the manual, or treating such a line as
a file when a file of that name exists.

**M5. Permissions (REQ-13).** The default, `600` / `700`, stops a media
server that runs as its own user (MiniDLNA, for example) from reading the
music. `SHARED` solves it, but the manual should say so for audio libraries.

**M6. Personal data in later formats.** Task 1 covers Amazon's UITS block.
For later AAC support: songs bought from the iTunes Store carry the buyer's
name and Apple ID email in the clear (in iTunes-specific MP4 atoms such as
`ownr` and `apID`; widely reported, but there is no sample here to
check). The captured / ignored field list (settled) keeps them
out of SIL's data, since only captured fields are written. Make sure the
loader's report of unknown keys gives key names only, not values, as logs
may be kept or shared.

## Low

**L1. ReplayGain in WebSIL.** The page can only lower volume (task 2).
Measured with ffmpeg's `ebur128` filter (0.8 s a track): Sabaton is
-7.8 LUFS and the Pat Benatar rip -12.1 LUFS. Normalizing to ReplayGain 2's
-18 LUFS needs -10.2 dB and -5.9 dB, both fine; quiet recordings
(classical, -23 LUFS) would need gain and stay quiet. Computing it at load
adds 0.8 s a track. Optional.

**L2. Untested browser behaviour.** Task 2 couldn't test headlessly
whether the next track may start from `ended` without a new click, or the
desktop's now-playing controls. The player bar depends on the first:
confirm it in a real browser before building anything else on it.

## Duplicates

Options:

| Option | Finds | Cost | Verdict |
|---|---|---|---|
| None | nothing | none | leaves C1 unsolved |
| Name / metadata match (artist + title, ignoring case) | same song, any version | free, from the metadata | false matches: the sample's two "Shadows of the Night" match by title but are 218 s and 262 s long. A note in the load report at most |
| Audio-stream checksum | the same audio, retagged | 0.1 s, reads the whole file | **recommended**, as the ID (C1); an ID match is a `DUPE` |
| Acoustic fingerprint (Chromaprint) | the same recording, any encoding | 0.5 s a track (decodes it); about 8 KB a track | worth having later, for reports only |

The fingerprint needs no new package: ffmpeg's own `chromaprint` muxer
(`-f chromaprint`) works. `fpcalc` is in `libchromaprint-tools` (1.5.1) if
ever wanted. Measured as the share of differing fingerprint bits at the best
alignment:

| Pair | Differing bits |
|---|---|
| CD rip "Shadows of the Night" vs the same re-encoded to MP3 (LAME `-q:a 6`) | 1.2% |
| CD rip vs Amazon "Shadows Of The Night" (262 s vs 218 s) | 13.7% |
| "Shadows of the Night" vs "We Belong" (different songs) | 48% |

Unrelated audio is near 50% (chance), and a re-encode near 0. The 13.7%
between the Amazon and rip tracks points to the same recording in a
different edit or master, not another performance.

Further measurements and a suggested design are in
[audioFingerprinting.md](audioFingerprinting.md).

"Same song" vs "same recording": SIL should not decide this for the user.

* Same audio (ID match): a `DUPE`, as for images
* Same recording (fingerprint close, e.g. under 5%): stored, with a note in
  the load report; it may be a better copy. Something like `KEEPLARGER`
  (prefer the higher bitrate or the lossless file) could follow later
* Same song, another recording (remaster, live, edit): not a duplicate.
  Metadata and the By Album layout show it

## Opportunities

* **Playlists.** A tag is already an unordered playlist: a folder of links
  that most players can open. For order, derived M3U files per tag (relative
  paths, in album order), written by `BUILDWEB` or an action of their own.
  Hand-made ordered M3U files can be kept by the user, and SIL can rewrite
  their paths after a move, once moves are recorded (C1)
* **Export to a plain folder.** Copy chosen tags or albums to a USB stick or
  phone as an ordinary tree: no symlinks, names safe for FAT32 (H1),
  numbered for play order (H3), and optionally transcoded (e.g. Ogg to MP3)
  for players that lack a format. Most portable players need exactly this
* **Store tags.** An automatic `Store/Amazon` or `Store/Bandcamp` tag,
  detected from the UITS frame and the comment's store URL. A `COPY` to a
  library meant for sharing could then leave purchases out (task 1,
  licensing)
* **MusicBrainz / AcoustID lookup** for untagged rips: needs the network
  (and `TOR`, as for URLs: REQ-04). Results would go into SIL's own
  metadata, not the file, since writing to files is out of scope. Later
* **ReplayGain** (L1)
* **Lyrics:** an `.lrc` file kept beside the track. None in the sample; low
  priority
* **Album art in the image library.** Extracted art could also be stored as
  an ordinary image (hashed, de-duplicated, tagged e.g. `Album Art`),
  linking the two sides. `folder.jpg` stays a real file, not a link, so that
  players and exports still find it

## Questions to settle before requirements

1. **Identity (C1):** adopt the audio-stream checksum as the ID? SHA-1, for
   one URI form with image hashes?
2. **Index:** `audio/tracks.txt` (`<id> <path>`), merged by `union`?
3. **Name rules (H1):** UTF-8 with only refused characters replaced, or
   REQ-16's rules for consistency? Which limit for each part?
4. **Moves (C3):** a `PLACE` parameter and a WebSIL operation instead of
   the `audio/` tag?
5. **Tag link names (C2):** `Artist - Title.ext`, numbered `~N`?
6. **Artists (H2):** an alias file, first spelling wins, `feat.` removed?
7. **Cleanup (H3):** rewrite numbers as `07 Title` / `2-07 Title` rather
   than drop them? Should cleanup be the default?
8. **Drift (H4):** the place is fixed after load unless explicitly moved?
9. **Git (H5):** audio in git as is, git-annex or Git LFS, kept out of git,
   or separate audio libraries?
10. **Automatic tags (M2):** which ones (Genre, Released, Store)? Reserved
    top levels? Not counted for `Untagged`?
11. **Duplicates:** exact matches by ID now, fingerprint reports later?
12. **Album art (M3):** folder art only, or a per-track cache too?
13. **Tag tree:** confirm one tree shared with images

# Settled questions

* ~~Core structure is `audio/$ARTIST/$ALBUM`, with no `Artist` level; tags use
  the existing `tags/` folder (2026-12-17)~~ Replaced on 2026-12-18 (below)
* `.ogm` in the first draft meant `.ogg` (2026-12-17)
* (Recorded for the `audio/` layout, now dropped; may still apply to
  automatic artist tags) `$ARTIST` is the **track artist** (TPE1 / ARTIST), not the album artist:
  the performer is the most informative first level, and a compilation is
  spread out by performer on purpose (2026-12-17)
* Metadata keys will be handled through a growing list of **known,
  captured** and **known, ignored** fields. The loader reports any key on
  neither list so that it can be considered, and the same list records how
  each field is normalized (2026-12-17)
* ~~Album art: both embedded and folder images; it must work as the WebSIL icon
  (2026-12-17)~~ Narrowed on 2026-12-18 (below)
* Tracker modules (`.mod`) are a later scope, not the initial one
  (2026-12-17)
* **Storage and identity:** audio is stored in `images/`, as images are:
  `images/xx/<id>.<suffix>`, where the ID is a SHA-1 of the audio stream
  (`ffmpeg ... -map 0:a -c copy -f hash -hash sha160`), not of the whole
  file. One 40-hex URI form serves images and audio. There is no `audio/`
  folder and no path index; browsing is through the existing tags
  (2026-12-18)
* `images/` keeps its name, though it now holds all media (2026-12-18)
* `CHECK` verifies audio IDs with ffmpeg; its cost is accepted (2026-12-18).
  Since refined: MP3 and FLAC IDs are computed by SIL's own rule, the rest
  with ffmpeg (AUD-02)
* **Names:** audio uses REQ-16 names unchanged, taken from the title: the same
  characters and cleaning, and `~N` numbering across the whole library
  whatever the folder or media type (`Joy.jpg` and `Joy.mp3` become `Joy~1`
  and `Joy~2`). Several `Joy~N` in one tag folder, or many `Intro~N`, are
  accepted. The user can rename, e.g. "The Last Stand - Intro" (2026-12-18)
* **Duplicates:** exact matches by ID are a `DUPE`. Acoustic fingerprints are
  deferred, and when built only inform, never halt a load
  ([audioFingerprinting.md](audioFingerprinting.md)) (2026-12-18)
* **Album art:** kept inside the audio file. No `folder.jpg` handling
  (2026-12-18). Open points are in [audioRequirements.md](audioRequirements.md)
* **Plain-folder export** (e.g. for a USB stick, where symlinks don't
  work): a feature like `MAKEGIF`, to be specified later (2026-12-18)
* Automatic artist / album organization through the existing tag structure:
  to be specified later (2026-12-18)
* **Metadata updates** (tags, art) are allowed, keeping to each store's
  licence: store identifiers such as Amazon's UITS frame are never removed or
  changed. Purchased files already carry art, so this isn't needed yet
  (2026-12-18)
  * Copyright and licence notices (eg a Creative Commons licence in `TCOP`
    or the comment) are kept intact too, as Bandcamp's terms and Creative
    Commons licences require (2026-12-18, from the FMA samples)
* **Accented letters:** Latin-1 letters stay as they are (`Binärpilot`), as
  REQ-16 and TAG-03 already allow; no downgrading to `a` or `ae` in the
  library. Text is converted to NFC before cleaning. ASCII names, if wanted,
  belong to the plain-folder export (2026-12-18)
* **More ignored names** (TAG-05): `TDAT`, and `PRIV` frames by the prefix
  `id3v2_priv.*`, a new form in the ignore list (2026-12-18)
* **Commercial audio** (marked as sold by a store in its metadata) is kept
  out of git through the library's ignore rules, to avoid sharing it by
  accident (2026-12-18)
* **Extracted tags:** `@Field` in a `TAG` value is filled from the file's
  metadata (`TAG=Music/@Artist - @Album`), case-insensitive, not recursive;
  a missing supported field gives `Unknown <Field>`; an unsupported field or a
  misplaced `@` is a failure logged to `.err` with guidance, and processing
  continues. Fields come from a three-column list (context, SIL field, source
  names), with an ignore list to quiet the report of unsupported fields. This
  is the "known, captured / known, ignored" list above. Drafted as TAG-04 in
  [audioRequirements.md](audioRequirements.md) (2026-12-18)
  * Field names in the list keep their spaces (`Production Year`), and are
    requested without them (`@ProductionYear`) (2026-12-18)
  * A field supported for other kinds of file but not this one is skipped
    with a note, not a failure (2026-12-18)
  * A field with several values uses the first, for now (2026-12-18)
  * Faults are checked per file, even `Mr@Frog`, so the error log is
    exhaustive (2026-12-18)
  * Where users send feedback on fields: backlog (2026-12-18)
  * **Fallback:** `@A|@B` uses the first field with a value; the last
    alternative may be literal text (`|Undated`); otherwise `Unknown <first
    field>` (2026-12-18)
  * **Audio fields** (TAG-05): Artist, Album Artist, Album, Disc, Track,
    Title, Genre, Composer, Published Year, Original Year (2026-12-18)
  * **Source fields** (TAG-06): `@BaseName` and `@DomainName`, a new
    requirement rather than part of TAG-04. A domain drops a leading `www.`
    and its dots become `_` (`media_example_com`). `CLEANUNDERSCORE` (flag,
    default off) turns `_` into spaces in names taken from file names and
    URLs; typed underscores are kept (2026-12-18)
* **Automatic names** (REQ-17), as automatic tags are: `AUTOTITLE` (default
  empty), `AUDIOAUTOTITLE` (default `@Title|@BaseName`) and `IMAGEAUTOTITLE`
  (default empty), the specific one taking precedence when not empty; set at
  any level including `sil.conf`; cleared with an empty value; applied only
  on first load; a field unsupported for the file means no name; a missing
  field gives `Unknown <Field>`. AUD-03 names audio through it (2026-12-18)
* **Reading metadata:** ffprobe's `-of compact` output, which keeps tag
  names as the file spells them (`my key.x`; `-of flat` rewrites it as
  `my_key_x`) and escapes line breaks and `|` in values (`-of default`
  doesn't, so a multi-line comment would give false names). No `jq` or other
  new package. How it shows the NUL bytes of a `PRIV` frame is checked when
  the audio fields are built (2026-12-18)
* **`@` fields in `TAG`** are part of the MVP, not a later step: AUD-03's
  "Fields in `TAG` itself could follow" is dropped (2026-12-18)
* **Dependencies:** `perl` (for `Unicode::Normalize`, NFC) is the only new
  package. As `perl-base` alone also gives a `perl` command, SIL checks for
  the module itself (`perl -MUnicode::Normalize -e1`), not for the command.
  The README lists every package SIL uses, with its commands, what for, and
  whether it is required or optional, and a test fails if a package SIL asks
  for (`requireTool`) is missing from it (2026-12-18)
* **Commercial audio:** the draft REQ-10 markers are accepted for the MVP,
  Bandcamp counted as commercial; a parameter to turn the rule off is
  deferred (2026-12-18)
* **Build order:** (1) the field mechanism, source fields, automatic tags and
  names, and NFC, on images; (2) audio loading and storage, with `CHECK`,
  `REBUILD`, `.gitignore` and the hash operations; (3) the audio fields and
  the `AUDIOAUTOTAG` / `AUDIOAUTOTITLE` defaults. The audio defaults stay
  empty until (3), as the fields they name don't exist before it
  (2026-12-18)
* **No year:** `AUDIOAUTOTAG`'s default ends `|Unknown Year`, so a file with
  neither year goes under `Audio/Year/Unknown Year` rather than TAG-04's
  placeholder `Unknown Original Year` (2026-12-18)
* **Album folders (`ALBUMFOLDER`, AUD-04):** only for a ripped CD's folder.
  The main folder and each disc folder hold no image, or one cover named
  `front`, `cover`, `folder`, `album`, `AlbumArt*` or the album's name;
  anything else is refused as a whole (`NOTALBUM`), with guidance on the
  command line and in the `.err` file, to revisit if other patterns turn up.
  Tracks are marked as a CD rip by a media tag (`TMED` / `MEDIA` = `CD`),
  so `@Source` gives `CD` and they are commercial (out of git), wherever the
  file goes. `ALBUMART` is relative to the album folder and applies to the
  next `ALBUMFOLDER` only. A failed track puts the `ALBUMFOLDER` line in the
  `.err` file (2026-12-19)
* **WebSIL audio** (WEB-34 to WEB-39 in
  [audioRequirements.md](audioRequirements.md), from the prototype in
  `hacks/audioPlayer/`) (2026-12-19):
  * **The player:** the custom floating player, prototype variant C (with the
    cover), opening at the bottom right each time; a dragged spot lasts until
    it is closed. Volume follows loudness as heard (slider squared). It is
    built on one `<audio>` element so it can fall back to the browser's own
    controls by one switch, tested in both modes, should a browser change
    ever block it
  * **Keys:** text boxes take every key first. Space is always the player
    while it is open; `S` works the slideshow; Up and Down are the volume
    while the player is open; the slideshow's delay moves to `,` / `<` and
    `.` / `>`, Shift-insensitive. In a playlist `|◀◀` within 3 seconds goes
    to the previous file
  * **Playlists** wrap after the last file. Playing a file in the playlist
    jumps to it, keeping the playlist. In By Tag, a file is played once. The
    Play audio button (a note with a play triangle) is disabled, not hidden,
    with no audio shown
  * **Tiles and info:** art fitted or filled as the Tiles setting says;
    theme and accent (`WEBACCENT`) as for the rest of the page; the artist
    under the title; the play button on hover only. A disc is shown only with
    evidence of two or more (a total of 2 or more, or a disc of 2 or more)
  * **Cache:** a metadata cache from the start, in `web/cache/`, with the
    cover art; listed in `.gitignore` whenever the library uses git. Laid out
    for surgical updates (per ID prefix), and watched for drift: size,
    modification and change times, and the field list
  * **Statistics:** size bins keep doubling as far as the largest file needs
  * **`@` fields in WebSIL** (WEB-33): queue the rule, preview each file's
    value
  * **`SILMAKEGIF`** isn't offered for audio. A later `SILEXPORT` will move
    SIL's formats to more widely played ones (AVIF to GIF, any audio to MP3)
    and subsume `SILMAKEGIF`, kept as a name for compatibility
  * **Second answers** (2026-12-19): the page's copy of cover art follows
    `SHRINK` (the file keeps its own); the volume starts at full on each
    load; no art for Media Session (a generic icon); playing a file outside
    the playlist replaces it; Space in the grid does nothing with the player
    closed; the type filter becomes a hierarchy (All images, All audio, All
    video, each with its suffixes; `avif` and `gif` under video); an Album
    sort, with same-day audio in album order under Newest and Oldest; the
    keys `M`, Shift+←/→ and `[` `]`. Tor Browser isn't a target for playing
    audio: use Firefox
