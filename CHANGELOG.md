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

### Changed

* WebSIL: Backspace in the selection bar's empty tag box no longer removes
  the last tag picked, which was easy to do by accident; a tag's × removes it

### Fixed

* WebSIL: Ctrl+click (Cmd+click on a Mac) on a tag in the tag tree filters
  it exactly, as Alt+click does; many Linux desktops take Alt+click to move
  the window, so it never reached the page
* WebSIL: a statistics histogram bar sets the size filter up to its upper
  edge, no longer leaving out images in the last kilobyte below it
* WebSIL: editing an image's name in the full window view no longer leaves
  the slideshow's delay showing in the info line, as it pauses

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
