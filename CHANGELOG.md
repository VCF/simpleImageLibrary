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

## 2.22.1 - 2027-01-02

Not released: a version tag only.

### Fixed

* WebSIL: with a tag tree change queued (eg `LINK` or `TAGRENAME`), the context
  menu opens again. Since 2.21.0 it did not, in the gallery or the full window
  view, until the queue was discarded; nor did the menu of a tag in the info
  line ([WEB-24], [WEB-41], [WEB-52])
* WebSIL: with one queued, `Keep this duplicate version` and `Not duplicates`
  work again ([WEB-41], [WEB-50], [WEB-51])

## 2.22.0 - 2027-01-02

Not released: a version tag only.

### Added

* WebSIL: the right-click menu can be dragged out of the way, with its pinned
  tags, by the blank part of its top row or of the pinned tags pane. It can go
  partly out of the window, and stays where it is put until it closes ([WEB-53])
* WebSIL: a tag's menu in the tag tree can pin all the tags below it at once,
  eg `Pin all 12 child tags`, and unpin those pinned, eg `Unpin 3 child tags`.
  It asks first if it would add more than 20 pins ([WEB-52], [WEB-40])

### Changed

* WebSIL: a tag box's autocomplete list moves left if it would run past the
  window's right edge ([WEB-53])

## 2.21.0 - 2027-01-01

Not released: a version tag only.

### Added

* WebSIL: right-clicking a tag in the tag tree offers `Pin tag`, or `Unpin tag`.
  The browser keeps the pins for each library, and all of its open tabs share
  them ([WEB-52], [WEB-40])
* WebSIL: the right-click menu shows the pinned tags in a pane at its right.
  Clicking one adds it to the image or selection, or removes it, and leaves the
  menu open. Colors show whether the images have the tag or a queued change to
  it, and a count eg `Dog 3/12` if they differ. Its `×` unpins them all, after
  asking ([WEB-52], [WEB-24])
* WebSIL: right-clicking a tag in the full window view's info line, a pinned tag
  or a recent tag opens a small menu to add, remove or keep the tag there, and to
  pin or unpin it. It leaves the menu under it open, even from a recent tag. Tags
  in the filter box and the selection bar can be pinned the same way, as can
  operations, eg `SILCOPY` ([WEB-52], [WEB-05], [WEB-19], [WEB-25], [WEB-27],
  [WEB-31])
* WebSIL: bookmarks hold the pinned tags, as `pin`, eg `pin=Animal/Dog`. Opening
  one pins them, first asking whether to combine them with the browser's own pins
  or use only one set, if they differ. An address with pins is then kept up to
  date with them, so reloading it loses none ([WEB-52], [WEB-20], [WEB-45])
* WebSIL: in the full window view, Page Up and Page Down move between images with
  the right-click menu open, to tag or name one after another. So do the arrow
  keys, once the focus is out of the menu's text boxes, eg after clicking a pinned
  tag. The menu stays where it is and follows the image shown. A name typed is
  queued for the image left ([WEB-24], [WEB-26])

### Changed

* WebSIL: the right-click menu's 15 recent tags leave out those pinned, so more
  are in reach. The browser now remembers the last 100 ([WEB-25])

### Fixed

* WebSIL: the full window view's key help scrolls in a short window, rather than
  being cut off ([WEB-04])

### Internal

* Tests leave their sandbox before deleting it, so a shell started afterwards no
  longer prints `getcwd() failed`

## 2.20.0 - 2027-01-01

Not released: a version tag only.

### Added

* WebSIL: the right-click menu's name box names every selected image, when the
  one clicked is selected; it used to name only that one. A line above the box
  says how many it names. It holds the name they share, and emptying it removes
  that name from them all. If their names differ it is empty, saying how many
  there are, and changes nothing unless a name is typed ([WEB-26], [WEB-29])
* WebSIL: the selection bar sets titles (names) too. Text starting with `"` or
  `'` offers `Set title to "foo" for 12 images`, and a quote alone offers to
  clear them. The title waits beside the tags, and Add queues them together
  ([WEB-31], [WEB-28])
* WebSIL: a `?` on the selection bar shows help for it ([WEB-31])
* WebSIL: an `×` in the tag tree's Find tag box clears it ([WEB-42])

### Changed

* A load no longer stops to ask each time a URL or file brings a different `NAME`
  for an image already stored. The image keeps its name, and all such changes are
  reviewed together at the end of the run: `Y` approves one, `N` rejects it and
  `A` approves all that follow. They are saved in the library as they are found,
  so if the run is interrupted, or has no terminal to ask at, the next `sil` at a
  terminal asks them. With no terminal, the load used to halt. `HEADLESS` is as
  before ([REQ-23], [REQ-16])
* A media folder loaded with a `NAME` (`FILEFOLDER`, `IMAGEFOLDER`,
  `VIDEOFOLDER`) adds its name changes to the same review. A file already stored
  under another name used to keep it with only a note. With `HEADLESS`, each is
  now a `NEEDSANSWER` failure, as for a single file ([REQ-18], [REQ-23])
* Names given by hash on consecutive lines of a manifest, as WebSIL writes them,
  are recorded together, rather than renaming the links of every image sharing
  the name at each line. Giving 200 images one name took 112 seconds in a test,
  and now takes 13. They are recorded before any line that does something else,
  and if the run halts or is interrupted ([REQ-16])
* WebSIL: tags picked in the selection bar wrap inside its box, rather than push
  the buttons beside it onto another row ([WEB-31])
* WebSIL: text typed in the selection bar stays as a chip when Add or Remove
  asks for a selection first; it used to vanish from view, though still counted
  ([WEB-31])
* Messages are worded for the number in them, in SIL and WebSIL: `1 image`, not
  `1 images` or `1 image(s)`

## 2.19.0 - 2026-12-31

Not released: a version tag only.

### Added

* `FINDDUPES` searches a library for images showing the same picture: all of
  them (`FINDDUPES=ALL`), or one, given by hash or as a local file. Those found
  are tagged with `DUPETAG`, recorded as pairs and reported in clusters, for
  review. Nothing is removed, and images untagged after a review stay untagged
  ([REQ-20])
* `DUPEBY` sets how it compares: `PSNR` (default), as loading does, or
  `FINGERPRINT`, faster but looser, or `CROP`, for images that are crops of one
  another, whose shared part matches at `CROPSCORE` (default `90%`). `CROP` needs
  `python3-opencv`, and keeps what it learns in `cropIndex/` in the library, which
  can be deleted. No other part of SIL needs either ([REQ-20], [REQ-21])
* `SOURCESTO` has `REMOVE` give the sources of the images it removes to another
  stored image, eg the duplicate being kept, so that running an old manifest
  again doesn't download and store them again. If it doesn't name another stored
  image, nothing is removed, and the outcome is `NOTREMOVED` ([REQ-11],
  [REQ-05], [REQ-08])
* Images stored despite a similar fingerprint are recorded as pairs with those
  they resemble, in `images/dupePairs.txt`, by loads, `COPY` and `MOVE`. Pairs
  follow images that are removed, replaced or renamed; `CHECK` reports faulty
  ones and `REBUILD` drops them. Git merges the file by line, in older libraries
  too ([REQ-20], [REQ-09], [REQ-10])
* WebSIL: a Similar sort shows the images recorded as pairs side by side, surest
  first, with a colored bar under each group. It is laid over the sort chosen
  before it, as Album is, and offered when the library has pairs. The bars,
  tooltips and extended info line give how alike the images are. Run `BUILDWEB`
  to add them to the page ([WEB-49], [WEB-16])
* WebSIL: Keep this duplicate version, in the Similar sort's right-click menu,
  queues all it takes to keep one image of a group: the others' tags and name for
  it, asking if there are different names, their removal, with their sources going
  to it, and the removal of its `DUPETAG`. Run `BUILDWEB` to update the page, and
  reload tabs opened before ([WEB-50], [WEB-24], [WEB-27])
* WebSIL: Not duplicates, in the same menu, queues removing the `DUPETAG` from
  every image shown in a group, when all are worth keeping ([WEB-51], [WEB-24])

### Changed

* Tagging, untagging, naming, moving and removing an image are much faster in
  large libraries on a network drive, as SIL no longer reads the link of every
  image. It keeps a list of them in `.tmp/tagLinks.list`, checked against the tags
  folder each time, so changes made by hand are still noticed. It can be deleted,
  and is made again when next needed, which takes a little longer. `BUILDWEB` and
  runs in a library with a web page gain too ([REQ-22], [REQ-11])
* Loading images into a large library on a network drive is faster, as SIL's text
  files are written in one piece ([REQ-05])
* Manifests that tag many images are several times faster, even on a local disk,
  if the library has many named images or tags: the names are read once, not
  several times for each image. `CHECK` and `REBUILD` gain too, and SIL starts
  sooner if `sil.conf` has many comments ([REQ-16])
* WebSIL: Reset filters also returns the sort to Newest. Run `BUILDWEB` to update
  the page ([WEB-12])

### Fixed

* An image whose name starts with `next-` or `previous-`, eg `next-door cat`, no
  longer loses its date tag when another day is added or removed ([TAG-02])

### Internal

* Requirements for finding duplicates already in a library, matching crops, and
  a WebSIL sort showing similar images together ([REQ-20], [REQ-21], [WEB-49])
* Python may now be used in SIL itself, but only to match crops
  (`src/cropMatch.py`). `make lint` checks it too ([TECH-01])

## 2.18.0 - 2026-12-29

Not released: a version tag only.

### Added

* WebSIL: a notice lists queued changes that were lost, as their images have
  been removed or replaced, until dismissed. Before, they were dropped without
  a word ([WEB-48])
* WebSIL: a tag tree change queued after the library has changed says that the
  tag tree may be different now. The manifest marks each one made from old
  data, and gives when that data was built ([WEB-41], [WEB-48])

### Changed

* WebSIL: Discard all changes gives the number of changes, and says that it
  includes those from other tabs. If the queue changed while it was asking,
  nothing is discarded, and it asks again ([WEB-32], [WEB-48])
* WebSIL: the queued changes dialog says that the changes include those from
  other tabs, and to reload each tab after running the manifest ([WEB-32],
  [WEB-48])

### Fixed

* WebSIL: several tabs of one library now share one queue of changes. Before,
  each saved its own copy over the others', losing their changes and bringing
  back ones already discarded. A tab shows changes made in another, in its
  badge, tiles, info line, tag tree, menus and queued changes dialog. Reload tabs
  opened before updating ([WEB-23], [WEB-48])
* WebSIL: changing a display setting, eg the theme or layout, no longer undoes
  others changed in another tab. Open tabs keep their look until reloaded
  ([WEB-48])
* WebSIL: the bookmark button allows for display settings saved by another tab,
  so the address opens as the tab looks ([WEB-20], [WEB-48])

### Internal

* Requirements for several tabs at once, and for concurrent use of a library
  ([WEB-48], [TECH-03])
* Conventions for concurrent use: what to settle for new shared state, how to
  change it safely, and how to test it ([TECH-03])
* Browser tests with two tabs, in `test/web/test_tabs.py` ([WEB-48])

## 2.17.0 - 2026-12-28

Not released: a version tag only.

### Added

* WebSIL: the filter box also finds files by text. `Text Match: ` and the text
  typed comes first in its list, with the number of files whose name, ID, or
  audio title, artist or album holds it; Up reaches it, as the first tag stays
  marked. `~` before the text searches tags too, and `!` leaves out what
  matches. Text filters are chips in quotes, in a color of their own ([WEB-47])
* WebSIL: the bookmark button writes text filters to the page's address, as
  `text`, eg `text=!~dog` ([WEB-20], [WEB-47])
* WebSIL: the filter help (`?`) explains text matches, with examples ([WEB-47])

### Changed

* WebSIL: the eraser, Reset filters and Backspace in an empty filter box remove
  text filters too, Backspace before any tag ([WEB-12], [WEB-19])

### Internal

* Requirements for text filters ([WEB-47])

## 2.16.0 - 2026-12-28

Not released: a version tag only.

### Added

* A title too long to be given (over 200 characters, an accented letter counting
  as two) is listed with its file's hash at the top of the manifest's `.err`
  file, to be shortened and run. This covers `NAME`, automatic titles
  (`AUTOTITLE`), folders and `COPY` or `MOVE` ([REQ-08], [REQ-16], [REQ-17])
* WebSIL: picking a ticked recent tag in the image menu removes it: a tag only
  queued is taken off the queue, and one the image has is queued for removal
  ([WEB-25])

### Changed

* WebSIL: Open in new tab opens a named file by one of its tag links, so saving
  it from the tab offers its name, not its hash ([WEB-43])
* WebSIL: with several images selected, picking a recent tag that only some have
  queues it for the rest alone ([WEB-25])
* The path of the preview written by `PREVIEW` is shown in green ([REQ-18])
* A `NAME` too long for a folder is repeated above each of its files in a
  preview, as others are, so it can be shortened there ([REQ-18])

### Fixed

* A file whose name was too long was titled `Unknown Base Name` by
  `AUTOTITLE=@BaseName`. It is now left untitled, and listed in the `.err` file
  ([REQ-17], [TAG-06])
* A failed file whose `NAME` was too long lost it in the `.err` file ([REQ-08])
* WebSIL: in the tag tree, a link's own name was cut short though its target
  could still give way. The target is now cut first, down to 8 characters
  ([WEB-21], [WEB-46])

### Internal

* Requirements for 2.16.0: too-long titles, removing recent tags, opening named
  files in a new tab, and the tag tree's cut names ([REQ-08], [WEB-21],
  [WEB-25], [WEB-43])

## 2.15.0 - 2026-12-26

Not released: a version tag only.

### Added

* `DUPEPSNR` (default `18`) sets how closely two pictures must match to be
  duplicates. `0` goes back to comparing fingerprints only ([REQ-05])
* `DUPETAG` (default `Check - Potential Duplicates`) tags images stored as new
  though their fingerprint matched a stored one, and the stored images they
  matched, for review together. `DUPETAG=` gives no tag ([REQ-05])
* `tools/auditDupes.sh <library>` finds local files that earlier versions may
  have discarded as duplicates of unrelated pictures, and lists them in a
  manifest that loads them again once reviewed. URLs of images with two or more
  are listed too, to be fetched again. The library isn't changed ([REQ-19])

### Changed

* `DUPE` and `UPGRADED` report how closely the pictures match (PSNR), beside the
  fingerprint bits that differ ([REQ-05])

### Fixed

* An image was discarded as a `DUPE` of an unrelated picture that happened to
  have a similar fingerprint, or with `KEEPLARGER` replaced it. The pictures
  themselves are now compared, and if they differ the image is stored as new,
  with a note ([REQ-05])

### Internal

* Requirements for confirming fingerprint matches by PSNR (`DUPEPSNR`,
  `DUPETAG`) and for auditing past duplicates ([REQ-05], [REQ-19])
* `make lint`, `make coverage` and `make test-quick` include the scripts in
  `tools/`

## 2.14.0 - 2026-12-26

Not released: a version tag only.

### Added

* `FILEFOLDER` loads every supported file in a folder and those below it, with
  the settings given; `IMAGEFOLDER` and `VIDEOFOLDER` load only still images, or
  only videos and animated images. Hidden files, links to folders and SIL
  libraries are skipped. A folder that can't be loaded is `FOLDERFAIL`, with
  guidance ([REQ-18])
* `NAME`, or in a manifest a quoted line, before a media folder names every file
  loaded from it, numbered. Files that already have a name keep it, without a
  question. If the load is stopped early, the files loaded so far are still
  named ([REQ-18], [REQ-16])
* `PREVIEW` shows what would be loaded, without loading it ([REQ-18], [REQ-06]):
  * As a line in a manifest, eg `foo.txt`, it stops the run there. The rest is
    written to `foo.txt.preview`, a manifest to review, edit and run, with the
    settings in effect, and each media folder replaced by the files it would load
  * `sil PREVIEW foo.txt` does the same for the whole manifest, touching no
    library
  * `sil PREVIEW 'FILEFOLDER=~/Pictures' > list.txt` lists the files in a folder,
    as a manifest. It needs no library
* A local file's path can start `~/` in a manifest, for the home folder, as a
  folder's can ([REQ-03])
* `@FolderName`, or `@DirName`, is the name of the folder a local file was loaded
  from, for tags and automatic names: `TAG=Trips/@FolderName` with `FILEFOLDER`
  tags files by subfolder. Never the path above it. `CLEANUNDERSCORE` applies to
  it ([TAG-06])
* WebSIL: `@FolderName` can be queued as a tag, as `@BaseName` can ([WEB-33])

### Changed

* The next `BUILDWEB` reads every audio file again, once, as the list of tag
  fields has changed ([WEB-34])

### Fixed

* Ctrl-C always stops SIL. It was occasionally ignored, when the tool then
  running (eg to compare images) handled it itself
* The warning for a parameter that can't be set in a configuration file no longer
  suggests a manifest for those a manifest can't set either, eg `CHECK`
  ([REQ-02])

### Internal

* `make test-quick` runs only the tests for the files that changed, for use
  while editing; `docs/conventions.md` says when to run which tests
  ([TECH-02])

## 2.13.0 - 2026-12-25

Not released: a version tag only.

### Changed

* `REFETCH` of a URL or local path replaces the stored image or audio that
  records it as a source, as a hash does, eg with a new `SHRINK`, even if the
  result has fewer pixels. Before, it was a `DUPE`. The file must still show the
  same picture (`REFETCHPSNR`) or have the same audio ID; if not, or if its
  source isn't recorded, it loads as any other ([REQ-05], [AUD-02])
* `ALBUMFOLDER` with `REFETCH` replaces its stored tracks in the same way, and
  gives them what a first load would: the CD mark, so they are filed under
  `Source/CD` and kept out of git, and the folder's cover, if neither the file
  nor the stored track has art. So tracks first loaded as ordinary files can be
  made CD tracks. `REFETCH` of a single track adds neither ([AUD-02], [AUD-04])
* `REFETCH` of a hash or audio ID that gives the same file as before is reported
  as `REFETCHED`, saying so, rather than as a `DUPE`. Nothing is replaced or
  logged, and tags and names still apply ([REQ-05], [AUD-02])
* `REFETCH` gives a file the automatic tags (`AUTOTAG`, `AUDIOAUTOTAG`,
  `IMAGEAUTOTAG`) and, if it has no name, the automatic name (`AUTOTITLE` etc)
  that a first load would, even if its data didn't change. Its own tags, name
  and date are kept ([REQ-05], [TAG-07], [REQ-17])
* `REFETCH` of a hash or audio ID fills `@BaseName` and `@DomainName` from the
  source it fetched, rather than the newest one recorded ([TAG-06])
* WebSIL: the browser tab is titled `<library folder> · WebSIL`, rather than
  `WebSIL · <library folder>`, so that libraries can be told apart when many
  tabs cut titles short. The logo's tooltip follows it ([WEB-03])

## 2.12.0 - 2026-12-24

Not released: a version tag only.

### Added

* The full path of each local file loaded is kept, in `images/localSources.txt`.
  Git leaves the file out, as paths can show folder and user names;
  `images/sources.txt` still has only `file:<name>`. Paths follow their image
  through `KEEPLARGER`, `REBUILD`, `REMOVE`, `COPY` and `MOVE`. Loading a file
  again adds the path of an image stored before this version ([REQ-05])
* `REFETCH` of a hash or audio ID works for local files, read again from their
  recorded paths. URLs and paths are offered as one list, newest first
  ([REQ-05])
* `CHECK` reports faulty lines in `images/localSources.txt`, or that file missing
  from the library's `.gitignore`, which `REBUILD` corrects ([REQ-09])

### Changed

* `REFETCH` of a track loaded by `ALBUMFOLDER` keeps its CD mark, and its cover
  art if the fetched file has none, so it stays out of git ([AUD-04])
* WebSIL: the last command line, shown when the library has changed, has only the
  last part of each local path, so `GITWEB` doesn't share folder names
  ([WEB-01])
* Help, reports and messages about `REFETCH` say "fetch" rather than "download",
  as the source may be a local file ([REQ-05])
* WebSIL: so do `SILREFETCH` and the comments it writes in the manifest
  ([WEB-27])

## 2.11.1 - 2026-12-23

Not released: a version tag only.

### Changed

* The message for a `NAME` that an image already has says "(existing exact name)"
  instead of "(already)" ([REQ-16])

## 2.11.0 - 2026-12-23

Not released: a version tag only.

### Added

* `MAXEDGE` limits the dimensions of still images, in pixels along the longest
  edge, eg `MAXEDGE=1920`. A larger image is scaled down as it is added, keeping
  its format and transparency, with or without `SHRINK`. `REFETCH` of a hash
  brings an image already stored under the limit ([REQ-07])
* `MAXVIDEDGE` does the same for animations and videos. A larger video is scaled
  down in its own format with its sound kept, or as `SHRINKVID` converts it;
  animated GIF and WebP are only resized by `SHRINKVID`. HDR and 10-bit videos
  stay so: an MP4 or MOV is then encoded as HEVC ([REQ-07])
* WebSIL: a queued `SILREFETCH` lists `MAXEDGE` and `MAXVIDEDGE` among the import
  settings that can be changed ([WEB-27])

### Changed

* `SHRINKVID` keeps HDR and 10-bit videos at 10 bits per color, with their color
  labels, instead of reducing them to 8 bits. A Dolby Vision video is converted
  from the standard picture beneath it, with a note, or kept as it is if it has
  none ([REQ-07])
* Help, messages, `sil.conf` and the documentation say "file size" for bytes,
  and "pixels" or "dimensions" for width and height. No parameter has
  changed ([REQ-07])
* WebSIL: the Size filter is now "File size", the sort orders Largest and
  Smallest are "Largest file" and "Smallest file", and the statistics say "file
  size" too. Bookmarked addresses work as before ([WEB-10], [WEB-14], [WEB-16])

### Fixed

* The message halting on an invalid parameter value shows the value refused,
  which was always blank ([UI-03])

### Internal

* `docs/conventions.md` has a wording rule separating file size from pixels

## 2.10.0 - 2026-12-22

Not released: a version tag only.

### Added

* WebSIL: a recent tag too long for the image menu is shown whole with the
  mouse over it, so its full name can be read before it is picked ([WEB-25])

### Changed

* WebSIL: the tag boxes list up to 15 matching tags, not 12. The list no longer
  runs past the bottom of the window: it scrolls, or opens above the box where
  there is next to no room beneath ([WEB-28])
* WebSIL: the tag tree menu moves up when its tag box opens, to make room for
  15 tags beneath the box ([WEB-40])
* WebSIL: the Album sort goes by album name first, then disc and track. It is
  laid over the sort chosen before it, which orders images and other files; the
  address remembers both, eg `sort=album,name` ([WEB-16], [WEB-20])
* WebSIL: under the Album sort, audio tiles give the album, disc and track too
  ([WEB-35])
* WebSIL: the Album sort is offered only when the library has audio ([WEB-16])

### Internal

* WebSIL tests for all of the above, with `albums` and `crowded` test libraries
* `make lint` passes again: older flake8 faults in `test/web` are fixed

## 2.9.0 - 2026-12-21

### Added

* WebSIL: the full window view has a tag tree icon, and `T`, to open the tag
  tree beside it. A click in it toggles a tag on the file shown, and its tags
  are colored by the file: blue if assigned, green if queued, red and struck
  through if queued for removal, as the info line shows it. A tree of `LINK` aliases can then serve as a
  collection of tags often used together. The browser keeps whether it is
  open ([WEB-46], [WEB-04], [WEB-21])

### Internal

* WebSIL tests for the full window view's tag tree in
  `test/web/test_viewtree.py`

## 2.8.0 - 2026-12-21

### Added

* WebSIL: a Bookmark icon in the image menu, right of Select, bookmarks the
  page's settings and the file clicked. Opening it scrolls to the file and
  rings it, with a crosshair across the grid pointing at it; or opens it full
  window if bookmarked there ([WEB-45], [WEB-20])

### Changed

* WebSIL: the image menu's name box has a row of its own, under the icons,
  and no longer widens when focused ([WEB-26], [WEB-43])

### Fixed

* WebSIL: the gear menu, opened from the keyboard under a pointer at rest,
  keeps its first entry marked ([WEB-43])

### Internal

* WebSIL tests for file bookmarks in `test/web/test_bookmark.py`, with a
  `many` test library of 2,000 files

## 2.7.1 - 2026-12-21

Not released: a version tag only.

### Fixed

* WebSIL: button names shown on hover or keyboard focus now appear in Tor
  Browser on a page opened as a file. They stay inside the window, and show
  above a button with no room below it ([WEB-03])
* WebSIL in Tor Browser, opened as a file: the selected-image tick, the dot
  on a tile with queued changes, the ↪ of a `SEEALSO` link, the ticks and
  "No recent tags yet" in the tag menu, and the player's seek and volume
  tracks now show ([WEB-01])

### Internal

* WebSIL draws hover names with script (`#hovertip`), not CSS `::after`;
  tests for it in `test/web/test_hovertip.py`
* WebSIL uses no CSS generated content (`::before`/`::after`); real elements
  replace it. A rule in `docs/conventions.md` ("Web page"), checked by
  `test/web/test_generated.py`

## 2.7.0 - 2026-12-21

Not released: a version tag only.

### Added

* WebSIL: a tile click in selection mode flies a yellow dot between the tile
  and the selection count, and pulses the count and the Select button, so a
  click that selects rather than opens is noticed ([WEB-44])
* WebSIL: the selection count's tooltip says what the selection bar does and
  how to leave selection mode ([WEB-44])
* Requirements: selection mode feedback ([WEB-44])

### Changed

* WebSIL: the Select button is yellow while selection mode is on, as the
  selection bar is ([WEB-44])

### Internal

* Conventions: requirement IDs in the changelog link to the requirements

## 2.6.0 - 2026-12-21

Not released: a version tag only.

### Added

* WebSIL: a menu bar of icons at the top of the context menu. The gear (SIL
  utility actions) queues an operation (`SILMAKEGIF`, `SILCOPY`, `SILMOVE`,
  `SILREFETCH`, `SILREMOVE`) on the file clicked only, or copies its ID; Select
  selects or unselects it
* Requirements: the context menu's menu bar ([WEB-43])

### Changed

* WebSIL: Open image (audio) in new tab is now an icon in the menu bar, and the
  name box takes the rest of its line ([WEB-24], [WEB-27])
* WebSIL: the gear menu gives the operations friendly names with tooltips,
  marks those already queued with an arrow that cancels them, and closes alone
  when one is picked ([WEB-43])
* WebSIL: every queued operation has a chip in the full window view, not only
  `SILREMOVE`, and an operation is queued for a file at most once ([WEB-27])
* WebSIL: `SILREFETCH` no longer asks for `SHRINK`; the manifest lists the
  library's import settings, commented out, before the block, and marks what to
  edit with `TODO`. The queued changes dialog says which operations need or may
  want changes ([WEB-27], [WEB-32])
* WebSIL: the name box's hint is "Optional name", and it widens while focused
  ([WEB-26])
* WebSIL: refetches come last in the manifest, after removals ([WEB-23])
* BUILDWEB records the library's import settings for the page ([WEB-27])

### Fixed

* WebSIL: a file queued both to be refetched and removed is removed: the
  refetch, which gave it a new hash, used to come first

## 2.5.0 - 2026-12-20

Not released: a version tag only.

### Added

* WebSIL: the magnet (🧲, Gather tags) in the filter box. When on, tag tree
  clicks add required tags as before; it is kept by the browser and in the
  page's address as `gather`
* WebSIL: the eraser in the filter box clears every tag filter

### Changed

* WebSIL: with the magnet off (the default), a tag tree click replaces the
  required tags with the one clicked, with an Undo toast when it replaced
  several. Excluded tags (Shift+click) are still added
* Requirements: Gather tags, the eraser and the new click rules ([WEB-19],
  [WEB-20], [WEB-22])

## 2.4.0 - 2026-12-20

Not released: a version tag only.

### Added

* WebSIL: Find tag box in the tag tree, to show only the tags whose names hold
  some text; end it with `+` to show the tags below them too

### Changed

* WebSIL: each tag tree entry is one line, cut with `…` when long and shown
  whole on hover; names no longer slide left out of their level. Levels are
  indented less, and `SEEALSO` links show `↪` for `See also - `
* WebSIL: the tag tree's `?` opens its help on a click, rather than as a
  tooltip, and the help says how Find tag searches

### Internal

* Tag tree tests for Find tag and the help ([WEB-42]), and for its
  rows ([WEB-21])

## 2.3.0 - 2026-12-20

Not released: a version tag only.

### Added

* `TAGRENAME='SOURCE -> TARGET'` (alias `RENAMETAG`) renames a tag once, eg
  to fix a misspelling: its files move to `TARGET`, merged with any already
  there, as `REMAP` would move them, but nothing is remembered. It also
  renames a `LINK` alias, and gives a "see also" link a name of its own:
  `TAGRENAME='Mood/See also - Sad -> Glum'`. A rename of case alone, eg
  `computer/cpu -> Computer/CPU`, moves nothing and changes how the tags are
  shown
* `LINK='SOURCE -> !TARGET'` removes the alias `SOURCE`, as `SEEALSO`'s `!`
  does
* WebSIL: right-click a tag, alias or "see also" link in the tag tree to
  queue `REMAP`, `LINK`, `TAGRENAME` or `SEEALSO` on it, or remove a link.
  Queued tree changes are marked in the tree, can be unqueued from the same
  menu, and are written to the manifest after tag changes and names, each
  with a comment saying what it does. They are put in an order that keeps
  the names WebSIL showed valid: link removals, then other link changes,
  then moves of tags, a move before one that would move its tag (eg
  `Animal/Dgo` renamed before `Animal`)
* WebSIL: the tree menu's `LINK` can instead add a link as a new child of
  the tag, leaving the tag in place and moving nothing: check "Add link as
  child of selected tag", then give the link's name, which starts as the
  target's last level

### Changed

* A "see also" link given its own name keeps it when the tag it points to is
  renamed or remapped; one with the automatic name is still renamed with it
* README: the parameter tables are regrouped, with new General file
  recovery, Audio recovery and Image export sections; `THRESHOLD` moves to
  Image and video management, and `REMOVE`, `COPY`, `MOVE` and `REFETCH`
  now say they apply to all files, and WebSIL's tag tree menu is described
* Requirements: `TAGRENAME` and `LINK` removal in [REQ-11]; WebSIL's tag tree
  menu ([WEB-40]) and queued tag tree changes ([WEB-41])

## 2.2.0 - 2026-12-20

Not released: a version tag only.

### Added

* `SEEALSO='SOURCE -> TARGET'` puts a `See also - TARGET` link in tag
  `SOURCE`, pointing the way to a related tag that isn't below it. Not an
  alias: nothing counts or filters through it, and it keeps no folder from
  being removed. `SOURCE -> !TARGET` removes it; `REBUILD` removes one whose
  tag is gone
* WebSIL: the tag tree lists a tag's `SEEALSO` links first, in a color of
  their own; clicking one jumps to its tag, opening the branches above it

### Changed

* A tag starting with `See also - ` is ignored with a warning, as it would be
  mistaken for a `SEEALSO` link. WebSIL doesn't offer such text as a new tag

### Internal

* Tests for `SEEALSO`, in the CLI and WebSIL; the page data gains `seeAlso`

## 2.1.0 - 2026-12-20

Not released: a version tag only.

### Added

* WebSIL: the player has a button, between `ⓘ` and `✕`, that jumps to the full
  window view of the file it is playing, where its context menu is a
  right-click away
* WebSIL: a file queued for `SILREMOVE` shows a red `SILREMOVE` chip in the
  full window view's info line; its `×` takes the file out of the removal

### Changed

* WebSIL: the date filter's `←` and `→` skip days with no images, and stop
  (disabled) at the first and last days with images

* `TAG` and `UNTAG` report each tag as the library has it, after `REMAP`,
  `LINK` and the case of existing folders: `TAG=animal/puppy` given
  `LINK=Animal/Puppy -> Animal/Dog` is reported as `Tagged: Animal/Dog`
* WebSIL: a tag filter follows `LINK` aliases below the tag, at any depth: with
  `LINK=Pet/Dog -> Animal/Dog`, `Pet` finds `Animal/Dog` images. Tag counts in
  the tree and autocomplete include them. Exact (`=`) filters and `*` patterns
  follow no aliases
* WebSIL: tag autocomplete lists a tag typed in full first, then the rest by how
  many images have them, rather than favoring tags that start with the text

### Internal

* Links named `See also - ...` are not `LINK` aliases, ready for `SEEALSO`
* Tests for the above, and for `CLEANTREE` keeping a parent tag that holds a
  `LINK` alias

## 2.0.0 - 2026-12-19

Audio arrives: SIL loads, tags and stores music as it does images, and
WebSIL shows and plays it. Tags can now be filled in from a file's own
fields (`TAG=Audio/@Artist/@Album`). This is a major version because some
behavior changes incompatibly: `@` and `|` in a typed tag are refused rather
than removed, runs of spaces in tags merge, a WebSIL address with `from` but
no `to` shows one day, and `perl` is now required.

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

* `make test`, `test-spaces` and `webtest` run in parallel, sized to the
  cores; `make coverage` and `make webcoverage` report what no test runs.
  Every test tags a requirement, and [WEB-01] is split into [WEB-01]..[WEB-39]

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

<!-- Requirement links -->

[AUD-02]: docs/requirements.md#aud-02
[AUD-04]: docs/requirements.md#aud-04
[REQ-02]: docs/requirements.md#req-02
[REQ-03]: docs/requirements.md#req-03
[REQ-05]: docs/requirements.md#req-05
[REQ-06]: docs/requirements.md#req-06
[REQ-07]: docs/requirements.md#req-07
[REQ-08]: docs/requirements.md#req-08
[REQ-09]: docs/requirements.md#req-09
[REQ-10]: docs/requirements.md#req-10
[REQ-11]: docs/requirements.md#req-11
[REQ-16]: docs/requirements.md#req-16
[REQ-17]: docs/requirements.md#req-17
[REQ-18]: docs/requirements.md#req-18
[REQ-19]: docs/requirements.md#req-19
[REQ-20]: docs/requirements.md#req-20
[REQ-21]: docs/requirements.md#req-21
[REQ-22]: docs/requirements.md#req-22
[REQ-23]: docs/requirements.md#req-23
[TECH-01]: docs/requirements.md#tech-01
[TAG-02]: docs/requirements.md#tag-02
[TAG-06]: docs/requirements.md#tag-06
[TAG-07]: docs/requirements.md#tag-07
[TECH-02]: docs/requirements.md#tech-02
[TECH-03]: docs/requirements.md#tech-03
[WEB-01]: docs/requirements.md#web-01
[WEB-03]: docs/requirements.md#web-03
[WEB-04]: docs/requirements.md#web-04
[WEB-10]: docs/requirements.md#web-10
[WEB-12]: docs/requirements.md#web-12
[WEB-14]: docs/requirements.md#web-14
[WEB-16]: docs/requirements.md#web-16
[WEB-05]: docs/requirements.md#web-05
[WEB-19]: docs/requirements.md#web-19
[WEB-20]: docs/requirements.md#web-20
[WEB-21]: docs/requirements.md#web-21
[WEB-22]: docs/requirements.md#web-22
[WEB-23]: docs/requirements.md#web-23
[WEB-24]: docs/requirements.md#web-24
[WEB-25]: docs/requirements.md#web-25
[WEB-28]: docs/requirements.md#web-28
[WEB-29]: docs/requirements.md#web-29
[WEB-31]: docs/requirements.md#web-31
[WEB-26]: docs/requirements.md#web-26
[WEB-27]: docs/requirements.md#web-27
[WEB-32]: docs/requirements.md#web-32
[WEB-33]: docs/requirements.md#web-33
[WEB-34]: docs/requirements.md#web-34
[WEB-35]: docs/requirements.md#web-35
[WEB-39]: docs/requirements.md#web-39
[WEB-40]: docs/requirements.md#web-40
[WEB-41]: docs/requirements.md#web-41
[WEB-42]: docs/requirements.md#web-42
[WEB-43]: docs/requirements.md#web-43
[WEB-44]: docs/requirements.md#web-44
[WEB-45]: docs/requirements.md#web-45
[WEB-46]: docs/requirements.md#web-46
[WEB-47]: docs/requirements.md#web-47
[WEB-48]: docs/requirements.md#web-48
[WEB-49]: docs/requirements.md#web-49
[WEB-50]: docs/requirements.md#web-50
[WEB-51]: docs/requirements.md#web-51
[WEB-52]: docs/requirements.md#web-52
[WEB-53]: docs/requirements.md#web-53
[UI-03]: docs/requirements.md#ui-03
