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
