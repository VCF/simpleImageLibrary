# Changelog

Feature tracking for Simple Image Library (SIL), a minimum-technology media
organizer designed for Linux systems. `sil --version` shows the version
currently in use.

See these documents for more detail:

* [README](README.md): full description of SIL
* [Parameters](https://github.com/VCF/simpleImageLibrary/blob/main/docs/parameters.md):
  detailed description of supported parameters
* [Releases](https://github.com/VCF/simpleImageLibrary/releases): list of
  packaged releases

## Unreleased

### Added

* `SHRINKMINPSNR` (default `30`) and `SHRINKVIDPSNR` (default `18`): how close
  a shrunk image, or an animation shrunk to AVIF, must stay to its original,
  measured as PSNR in decibels. The outcome line now shows each shrink's
  score. `0` turns the check off
* `REFETCHPSNR` (default `18`): how closely a `REFETCH` of a hash must match
  the stored image to replace it
* WebSIL: the date filter has its own calendar, with a dot behind each day
  that grows with the images added then that pass the other filters. `←` and
  `→` move the dates a day at a time, and `Clear date filter` clears them

* `@Field` in `TAG` and `UNTAG` fills a tag from the image:
  `TAG=Sites/@DomainName` files a download by its site, and `@BaseName` takes
  the file's name. `@BaseName|Unnamed` falls back to the next with a value. An
  unknown field, or an `@` or `|` anywhere else, refuses that tag as the new
  failure `BADTAGFIELD`, with the image's fields listed in the error log
* `AUTOTAG` and `IMAGEAUTOTAG`: tags, with fields, given to every new image;
  `AUTOTITLE` and `IMAGEAUTOTITLE`: a name, with fields, given to every new
  image without a `NAME`. They can be set in `sil.conf`, and a copy newly
  stored by `COPY` or `MOVE` gets the target's. A value that can't work stops
  SIL where it is set. `AUDIOAUTOTAG` and `AUDIOAUTOTITLE` are ready for audio
* `CLEANUNDERSCORE`: read `_` as a space in names taken from file names
* Audio (MP3, Ogg, Opus, FLAC, M4A, WebM audio, WAV) can be loaded, tagged,
  copied, moved, removed and refetched as images are. It is stored as it is,
  under an ID made from its audio alone, so retagging it doesn't change it
* Audio sold by a store (Amazon, Bandcamp, by markers in its metadata) is
  listed in `images/.gitignore`, so git doesn't share purchased music. `CHECK`
  reports a file missing from the list, and `REBUILD` rewrites it; a clone
  without those files keeps their tags and names
* `MAKEGIF` refuses audio
* `BUILDWEB` writes audio files' metadata and cover art for WebSIL, through a
  cache in `web/cache/` (kept out of git), so a build reads only new or
  changed audio files and says how many it read. Cover art there is capped at
  800 pixels and follows the `SHRINK` of the configuration files (a one-off
  `SHRINK` on the command line leaves the cache alone)
* WebSIL shows and plays audio: tiles of cover art (or musical notes) with
  the title and artist, and the full window view, larger, each with a play
  button. The slideshow skips audio. The type filter groups suffixes under
  All images, All audio and All video; a new Album sort, and Newest and
  Oldest put a day's audio in album order. The count and empty grid say
  "files"
* WebSIL's player, at the bottom right: play and pause, seek, perceptual
  volume, previous and next, and the keyboard's media keys (Media Session).
  The Play audio button plays the audio shown as a playlist that wraps.
  Keys: Space plays or pauses, `S` the slideshow, Up and Down the volume,
  `M` mutes, Shift+Left and Shift+Right seek, `[` and `]` previous and next;
  the slideshow's delay moves to `,` and `.`. Keys typed into a text box go
  to the text
* WebSIL's statistics count images, video and audio apart, with the total
  playing time; the right-click menu says "audio file", and `SILMAKEGIF`
  leaves audio out
* WebSIL queues field tags such as `Audio/@Artist/@Album`: the tag boxes
  list the fields after `@`, preview what each file will get, and refuse
  what SIL would
* Audio fields, read from a file's tags: `@Artist`, `@AlbumArtist`, `@Album`,
  `@Disc`, `@Track`, `@Title`, `@Genre`, `@Composer`, `@PublishedYear` and
  `@OriginalYear`; and `@Source`, the store it came from (`Amazon`,
  `Bandcamp` or `Free Music Archive`). By default new audio is tagged
  `Audio/<Artist>/<Album>`, `Audio/Year/<year>` and `Source/<store>` (or
  `Source/Unknown Source`), and named by its title
  (or else its file name), so its tag links read as the song. Images and audio
  share names, numbered `Joy~1`, `Joy~2` across both. `AUDIOAUTOTAG=` and
  `AUDIOAUTOTITLE=` turn the defaults off
* `ALBUMFOLDER` (alias `CDFOLDER`) loads the folder of one ripped CD: each
  track as a local file, given the folder's cover if it has no art, and
  marked as a CD (`TMED`/`MEDIA`), so tagged `Source/CD` and kept out of git.
  Disc folders (`CD1/`, `Disc 2/`) load after it with their own cover or the
  main one. A folder that isn't plainly a CD's (scans beside the cover, WAV
  or M4A tracks, a `NAME`) is refused as `NOTALBUM`, with what to do.
  `ALBUMART` (alias `COVERART`) names the cover for the next one. Needs
  `mid3v2`, `metaflac`, `vorbiscomment` or `opustags` for the formats it holds
* A media tag starting `CD`, as rippers such as Picard write it, makes audio
  `@Source` `CD`, and commercial, so kept out of git. A store's marker still
  wins
* The README lists each package SIL uses and what for. `perl` is now needed
  (for its `Unicode::Normalize` module), and SIL says how to install it if
  missing

### Changed

* WebSIL: the date filter starts as a single date, showing that day only;
  `Add To` makes it a range. A bookmarked address with `from` but no `to` now
  shows that one day, where before it showed every day since
* WebSIL: date boxes are only as wide as their date, always `MM/DD/YYYY`
* A `SHRINKFAIL` gives, on three lines, the PSNR and the limit it fell below,
  the sizes before and after with the JPEG quality reached (or the
  `SHRINKMINQUAL` resize), and the settings involved. The manifest's `.err`
  file now keeps this, and a `NOMATCH`'s PSNR, above each URI, where before it
  gave only a general reason. Its comments wrap at 80 characters rather than
  being cut off
* Advice on which settings to change to reload failed images is given once,
  at the end of the run and at the top of the `.err` file
* Shrunk images and animations are checked with PSNR instead of their
  fingerprints. The fingerprint check wrongly rejected sound shrinks of images
  with a large flat background (`SHRINKFAIL`), and could not see color damage
* `REFETCH` of a hash checks the download is still the same picture with PSNR
  instead of its fingerprint (`THRESHOLD`), comparing it before shrinking, so
  a site serving the image in another format or size is no longer `NOMATCH`.
  This is checked before shrinking, so another picture is `NOMATCH` without
  being shrunk first; the shrink is then held to `SHRINKMINPSNR` as usual.
  `REFETCHED` reports the PSNR

* Tags tidy whitespace as names do: any whitespace becomes a space and runs
  of spaces become one, so `Big  red  thing` and `Big red thing` are one
  tag. A tag folder made earlier with a run of spaces is reused
* WebSIL: Escape closes the settings drawer wherever the focus is, without
  also clearing the selection
* WebSIL: Backspace in the selection bar's empty tag box no longer removes
  the last tag picked, which was easy to do by accident; a tag's × removes it

* `@` and `|` in a typed tag are refused (`BADTAGFIELD`) instead of quietly
  removed, as they now mark fields. The image is still stored, with its
  other tags. `LINK` and `REMAP` refuse them too
* Accented letters written decomposed (`a` and a combining mark, as Macs and
  some taggers write them) are kept as the letter in names and tags, instead
  of losing their accent: `Binärpilot` stays `Binärpilot`
* A manifest stopped part way writes the whole reason into its error log

### Fixed

* A manifest's error log no longer starts with an empty "To reload failed
  images" heading when two or more failures name no setting to change

* WebSIL: the settings drawer no longer opens partly off the left edge of a
  narrow window
* WebSIL: Ctrl+click (Cmd+click on a Mac) on a tag in the tag tree filters
  it exactly, as Alt+click does; many Linux desktops take Alt+click to move
  the window, so it never reached the page
* WebSIL: a statistics histogram bar sets the size filter up to its upper
  edge, no longer leaving out images in the last kilobyte below it
* WebSIL: editing an image's name in the full window view no longer leaves
  the slideshow's delay showing in the info line, as it pauses

### Internal

* `src/webcache.sh` and `test/webcache.bats`: the page's audio data and its
  cache (WEB-34). `audioProbe` reads a file's tags, length and cover in one
  ffprobe call; `audioTags` uses it
* `srcLib` keeps its variables local, so a library that loads others is
  marked as loaded, and isn't sourced again (resetting its globals) on every
  later `srcLib`
* `src/album.sh`, tested in `test/album.bats` (AUD-04); `logRow` and
  `logFailure` (src/report.sh) log what isn't one URI, such as an album folder

* `imagePsnr` (src/image.sh) measures PSNR between two images, one frame
  each, on white, at the smaller size; shared by the shrink and `REFETCH`
  checks. A new `decibels` parameter type. Tests include regressions for a
  flat background that flips ~90 fingerprint bits under any re-encoding
* `make test`, `test-spaces` and `webtest` run tests in parallel, sized to
  the cores (GNU parallel, pytest-xdist; `JOBS=N` overrides): `make test`
  drops from ~17.5 to ~3.6 minutes
* `make coverage` reports the functions and commands in `sil.sh` and `src/`
  that no BATS test runs
* `make webcoverage` reports the functions, lines and branches in
  `websil.js` that no browser test runs
* Tests added for paths the coverage reports showed untested, in bash and
  WebSIL, including videos in the grid and full window view
* Requirements: WEB-01 split into WEB-01..WEB-32, one per WebSIL feature;
  TECH-02 sets out the test tooling; every test now tags a requirement
* Removed `setTilda`, which nothing in SIL called
* Changelog upkeep set out in `docs/conventions.md`
* Requirements TAG-04 (extracted tags), TAG-06 (source fields), TAG-07
  (automatic tags) and REQ-17 (automatic names), with tests in
  `test/fields.bats`; the field lists are `src/tagFields.tsv` and
  `src/tagFieldsIgnored.tsv`, checked by a test. A test checks the README's
  package list against what SIL asks for
* `test/copy.bats` no longer shadows `storedHash` with its own helper, which
  had stopped every COPY and MOVE test since audio IDs came in

## 1.0.0 - 2026-12-05

The initial release.

### Major Features

* **Linux-centric, standard FOSS tooling**, using utilities available in
  standard repositories. The web GUI is fully self-contained HTML and
  JavaScript
* **Libraries** of plain files organized with relative symlinks, with no
  database or server: each image is stored once under its content hash,
  browsable with any file manager, movable, and usable from several at once
* **WebSIL** (`BUILDWEB`), a self-contained web page in each library:
  * Browse in a grid by tag, date, size and type, or view full window with
    zoom and slideshow
  * Explore and facet the tag library with advanced filters
  * Select several images in the grid for fast bulk edits
  * Quickly queue library edits: tags and names, images to copy or move to
    other SIL libraries, and images to remove
  * Queued edits are written as a manifest, to download as a file or copy
    and paste
* **Adding images** by web URL, onion address, local path or the hash of a
  stored image, from the command line or from manifest files
* **Manifests**: text files of image URLs and tags, with error checking that
  writes failed operations to a new manifest for retrying
* **Formats** judged by content: JPEG, PNG, GIF, WebP, BMP, TIFF and AVIF
  images, and MP4, WebM and MOV videos
* **Duplicate detection** by visual fingerprint, with every source recorded,
  and optional replacement by a larger duplicate (`KEEPLARGER`)
* **Tags** as nested, browsable folders of links, with aliases (`LINK`),
  controlled vocabularies (`REMAP`), automatic date tags and an `Untagged`
  tag
* **Image names** (`NAME`), optionally naming an image's tag symlinks
* **Media size optimization** of still images to a JPEG target size
  (`SHRINK`), and of animations and videos to animated AVIF (`SHRINKVID`),
  kept only if they still look like the original. Converting GIF to AVIF
  typically saves 95-98%

### Minor Features

* Copying and moving images between libraries with their tags, sources and
  names (`COPY`, `MOVE`)
* Removing and refetching images (`REMOVE`, `REFETCH`)
* Maintenance: `CHECK` reports problems; `REBUILD` repairs the library from
  its stored images
* Configuration globally in `~/.sil.conf` and in each library's `sil.conf`,
  with the command line and manifests taking precedence
* Downloads through Tor (`TOR`); onion addresses always use it
* Similarity threshold for duplicates (`THRESHOLD`)
* Shrink tuning: `SHRINKTRIGGER`, `SHRINKMINSAVE`, `SHRINKMINQUAL`, and
  `FLATTEN` for transparent images
* `CLEANTREE` removes a parent tag from images that have a tag below it
* `SHARED` makes a library readable by everyone; owner only by default
* `HEADLESS` asks no questions, leaving undone what needs an answer
* `MAKEGIF` exports images as animated GIF (`GIFFOLDER`), for platforms that
  don't support AVIF
* `STOPSIL` ends a manifest early
* Error reporting gives a status or specific reason for failure for each
  image, and an exit status for scripts
* WebSIL: tag filters with exclusion, exact match and wildcards; bookmarkable
  views; By Tag layout; Fit and Fill tiles; name sort; light and dark themes
  and an accent color (`WEBACCENT`); 1:1 zoom for browsers that hide the
  screen's pixel ratio (`WEBPIXELRATIO`); keyboard shortcuts; a size summary
  that shows the SIL version; an option to commit the page with the library
  (`GITWEB`)
* `sil --help`, and `sil --version` (`-v`, `VERSION`)
* One run at a time: a library lock that frees itself if SIL is killed, and
  works across machines on NFS
* Git-friendly libraries, set up so that images added by different people
  merge cleanly
