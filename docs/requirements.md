Project requirements for Simple Image Library (SIL), formated for both human and
agent consumption

* "Image" in the older requirements means any stored file (image, video or
  audio), as in `images/`, image names and the image layout, unless the text is
  about pictures alone (eg shrinking or fingerprints). Audio's own rules are
  under AUD ([AUD-01](#aud-01))

<a id="tech-01"></a>
# TECH-01 Keep it simple

* Use core bash wherever possible
* Beyond that, use only tools from the standard Debian / Ubuntu repositories,
  eg ImageMagick, ffmpeg (ffprobe, for video and audio) and perl
* Python is for tests ([TECH-02](#tech-02)), with one exception: matching crops
  ([REQ-21](#req-21)), which needs OpenCV. It is optional, and SIL asks for it
  only when crop matching is used
* Every package SIL uses is listed in the README's installation section, with
  the commands it gives, what SIL uses it for, and whether it is required or
  optional. A test fails if a package SIL asks for when a tool is missing
  (`requireTool`, `requirePerlModule`, and the same for a Python module) isn't
  in that list
  * A command alone isn't always enough: Ubuntu's `perl-base` gives `perl`
    without the `Unicode::Normalize` module that NFC needs
    ([TAG-03](#tag-03)), so SIL checks for the module itself
* Modularize functionality to allow independent usage and ease testing
* This codebase / repository _is_ the application. There is no compilation
* Each library is simply a folder structure: stored files, symlinks to them
  (tags), and a few plain text files

<a id="tech-02"></a>
# TECH-02 Testing

* Tests use only tools from the standard Ubuntu and Mint repositories, as SIL
  does: BATS-core (kept in `test/libs`) for the bash code, and pytest with
  Selenium for WebSIL in a headless browser
* `make test` runs the BATS tests, and `make test-spaces` runs them again under
  a folder with a space in its name; `make webtest` runs the browser tests
* `make test-quick` runs only the BATS tests for the files that changed, for use
  while editing
* `make trace` writes `docs/traceability.md`: which requirements, parameters and
  outcomes the tests cover, and the gaps. Items no test could sensibly cover are
  listed, with why, in `test/traceExempt.txt`
* `make coverage` lists the functions in `sil.sh`, `src/` and `tools/` that no
  BATS test enters, and the commands that never run; `make webcoverage` lists
  the functions, lines and branches of `websil.js` that no browser test runs
* These reports show where tests are, not how well they check: they report, and
  fail only when a test does

## Audio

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
* Fields ([TAG-05](#tag-05)) are tested on clips in each format, tagged with
  `-metadata`, plus clips given raw names, clips lacking each field, ID3v2.3
  and v2.4 clips with a `TDAT` and no date, and a clip with a multi-line
  comment, a `PRIV` frame and a cover picture, none of which may reach a field
  or the list of unsupported fields
* `@Source` ([TAG-05](#tag-05)) is tested on clips given each store's
  marker, and on one with none (`Unknown Source`); its markers' values never
  reach a tag, a note or the guidance
* NFC: a name, a typed tag and a field value given in decomposed form (`a`
  and a combining mark) give the same name or tag as the composed form, with
  no warning ([TAG-03](#tag-03))
* Album folders ([AUD-04](#aud-04)) are built at test time from generated
  clips (names with spaces), with covers made by ImageMagick. Tests check:
  * each cover name, and each reason for `NOTALBUM`, with its guidance on the
    command line and in the `.err` file
  * disc folders with and without their own cover; `Scans/` and ignored files
    named in a note; hidden files silent
  * art added only to tracks without it, in each format that holds art
    (`addCoverArt`, `hasCoverArt` in `test/test_helper.bash`); none in `.weba`
  * the mark written and read back (`@Source` `CD`, `Source/CD`, a line in
    `images/.gitignore`), surviving a `COPY`; a track already marked by its
    ripper; a store marker winning over it
  * source files unchanged (`sha1sum`), stored IDs equal to the sources'
  * a large PNG cover shrunk to JPEG by `SHRINK`, and kept as is with
    `SHRINK=0`
  * `ALBUMART` relative and absolute, and cleared after one folder
  * a failed track writing the `ALBUMFOLDER` line to the `.err` file, and the
    retry giving `DUPE` for the rest
  * `REFETCH` adding the mark and cover to stored tracks without them, keeping
    art already stored; a single track's `REFETCH` adding neither
* Media folders ([REQ-18](#req-18)) are built at test time, from generated
  images, videos and clips with misleading suffixes, links, hidden files and a
  library below them
* The page's audio cache ([WEB-34](#web-34)), on generated clips: for each
  kind of drift, one file is changed (art added, metadata rewritten in place
  at the same file size, modification time set back with `touch -r`, the file
  removed) and the next build must read that file only and rewrite only its
  cache file; a changed field list, `SHRINK` or `version` file, or a damaged
  row, reads again. Deleting `web/cache/` gives the same `audioData.js` after
  a build. Art is checked shared, capped, shrunk, kept by `SHRINK=0`, and
  removed with its last file
* WebSIL's audio ([WEB-35](#web-35) to [WEB-38](#web-38)), in the browser tests:
  1 to 3 second clips made with ffmpeg at test time (no music committed), with
  and without art, in MP3, FLAC and Ogg Vorbis. The test server answers HTTP
  Range requests, without which Chromium can't seek audio and misreads Ogg
  lengths. Chromium runs with `--autoplay-policy=no-user-gesture-required` and
  `--mute-audio`, Firefox with the matching preferences, as headless Chromium
  refuses even muted playback otherwise. The player's tests run in both its
  modes, custom and native ([WEB-37](#web-37))

<a id="tech-03"></a>
# TECH-03 Concurrency

Several SIL runs, browser tabs and machines may use one library at once, each
with its own, perhaps old, view of it. None may lose or misapply another's work
unnoticed

## Principles

* **Name files by identity.** A saved or handed-over change names a file by its
  full hash or audio ID, never by its position, name or path, so it reaches that
  file or none
* **Reread, change, save.** Whatever keeps shared state rereads it just before
  changing it, applies only its own change, and saves the result. It never saves
  a copy read earlier. If the steps can be interrupted by another writer, a lock
  covers them all ([REQ-12](#req-12))
* **Old views are expected.** A page or manifest may be days older than the
  library. A change that can't be named by identity, eg a tag's, records the
  data it was made from, and the user is told when that is old
* **Running twice is safe.** A manifest may be run again, or overlap another, so
  a change already made should have no further effect. Where it can't be so (eg
  an export, or a file removed then loaded again), its requirement says so
* **Nothing is lost silently.** A change that can no longer be made is reported,
  never just dropped

## For new work

* A requirement that adds saved or shared state (a library file, browser storage,
  a manifest line) says:
  * Who may read and write it at once: runs, tabs, machines
  * What happens when two of them change it, and when one of them is stale
  * Whether an older SIL, or a tab opened before an update, can still read and
    write it, and what is lost if it does
* State that one tab or run alone uses is kept there, and not saved
* Where the last writer wins is acceptable (eg a display setting), the
  requirement says so, so that it is a choice
* Shared state has a test with two writers, one of them stale

## Where it stands

| State | Kept safe by |
| ----- | ------------ |
| Library files | A lock for each run ([REQ-12](#req-12)) |
| A library in git, on several machines | Files that merge by line ([REQ-10](#req-10)) |
| Pairs of similar images | The run's lock, and merging by line ([REQ-20](#req-20)) |
| The tag link list | Checked against the tags folder at every use, and the run's lock ([REQ-22](#req-22)) |
| Name changes to review | The run's lock, and applied against the names as they are when answered ([REQ-23](#req-23)) |
| The crop index | The run's lock. Out of git, and made again when missing or out of date ([REQ-21](#req-21)) |
| WebSIL's queue and display settings | Reread, change, save ([WEB-48](#web-48)) |
| WebSIL's recent tags | Nothing: the last tab to add one wins ([WEB-25](#web-25)). Accepted, as only a convenience is lost |
| WebSIL's pinned tags | Reread, change, save ([WEB-52](#web-52)) |
| Manifest file names | Nothing: the name has the minute the queued changes dialog was opened, so two downloaded from one dialog, or from two opened in one minute, share it ([WEB-32](#web-32)). Accepted, as browsers keep both files, but the command shown may name the other one |

<a id="ui-01"></a>
# UI-01 User transparency & messaging

* Provide verbose feedback to user
* If an operation fails, determine (as best as possible) why it failed
* If the user needs to take action outside of SIL (eg install a tool) print out
  the command to do so (but do not run), explain why the action is needed, and
  how SIL will be limited if the action is not taken

<a id="ui-02"></a>
# UI-02 User messaging

* Core internal functions will be used to standardize how messaging is presented
* ANSI color coding will be used to visually highlight different kinds of
  messages
* Message functions share the `msg` prefix, avoiding collisions with system
  commands (eg `/usr/bin/info`) and shell conventions
* `msgError` - Red with yellow background. Halts execution
* `msgWarn` - Red, indicates a problem but exection can continue
* `msgNote` - Magenta, worth knowing but not a problem, eg input that was
  adjusted or harmlessly skipped
* `msgInfo` - Blue, information for user
  * A file SIL wrote for the user to act on is picked out in the message naming
    it: a `.err` file in red ([REQ-08](#req-08)), a `.preview` file in green
    ([REQ-18](#req-18))
* `msgDebug` - Developer debugging output

<a id="ui-03"></a>
# UI-03 Parameters and command line usage

See [parameters.md](./parameters.md) for details on parameter specification

See also [REQ-02](#req-02) for accepted mechanisms to specify parameters

<a id="ui-04"></a>
# UI-04 Actionable feedback for load failures

* If an image fails to load because it can't meet a limit the user sets, the
  terminal output, and for manifests the error log (`.err`,
  [REQ-08](#req-08)), give enough to adjust the settings and load it on retry:
  * The parameter(s) responsible for the failure
  * The value set for each
  * The values actually measured while loading the image
* This covers:
  * `SHRINKFAIL`, given on three lines: the PSNR and the limit it fell below
    (`SHRINKMINPSNR`, or `SHRINKVIDPSNR`); the file sizes before and after, and
    the JPEG quality reached or how `MAXEDGE` or `SHRINKMINQUAL` resized the
    image; then the settings involved, as `NAME=value`:

    ```
    [!] [SHRINKFAIL] PSNR 23.4 dB <- below SHRINKMINPSNR
          2.3 MB -> 394.1 KB, resized 1600x2000 -> 1138x1423 (quality 42)
          SHRINKMINPSNR=30   SHRINK=400KB   SHRINKMINQUAL=40
    ```

  * `NOMATCH`: the PSNR measured against `REFETCHPSNR`
* Advice on which parameters to change is given once, for all the failures
  together, rather than with each: at the end of the terminal output, and in
  the error log before the failed URIs. It names only the parameters the
  failures involved:

  ```
  To reload failed images, try one or more of:
    * Increase SHRINK (target file size)
    * Decrease SHRINKMINPSNR (similarity between original image and altered one)
    * Decrease SHRINKMINQUAL (overall image quality measure)
  ```
* The goal is to let the user decide which parameters to change, balancing the
  criteria involved: generally good quality against small file size

<a id="req-01"></a>
# REQ-01 Command line operation

* The tool will function from a linux command line
* Interaction will be via `sil.sh`, which will be symlinked to `sil`
* Functionality will be broken into bash scripts within `src/`
* `sil.sh` will source in functions as needed, via `srcLib`. Functions can
  source additional functions as needed

<a id="req-02"></a>
# REQ-02 Configuration and customization

See also [UI-03](#ui-03) for more details on parameters

`sil.sh` will consume parameters from four sources:

  1. `~/.sil.conf` - the user's global preference file. Hidden, in `$HOME`
  2. From `sil.conf` within a specific image library folder (not hidden). These
     parameters take precedence over the global preference file for that
     library. New libraries get a copy of `templates/sil.conf`
  3. From the command line, which takes precedence over the preference files
  4. From parsing a manifest file, which will takes precedence to any other
     parameter sources

<a id="req-03"></a>
# REQ-03 Image URIs

SIL will locate images through the following URIs:

* URLs, either standard web or onion links
* Local file paths, either relative or absolute, or starting `~/` for the home
  folder
  * On the command line, relative paths are relative to the current folder
  * In a manifest, relative paths are relative to the manifest's folder
    ([REQ-06](#req-06))
* Internal image hash, or its first 6 or more characters. Any line of only hex
  characters (`0-9`, `a-f`, in any case) is looked up this way, unless a file of
  that name exists. No match, or several, is `NOHASH` ([REQ-08](#req-08)); the
  images matched are listed
* Any mixture of the above, recorded one per line in a manifest file

<a id="req-04"></a>
# REQ-04 Image recovery

* URLs will be recovered via curl
  * Only `http` and `https` URLs are supported (`UNSUPPORTED` otherwise)
  * Requests use a single generic User-Agent (matching Tor Browser's) for both
    Tor and normal fetches, so SIL requests aren't fingerprinted
  * Requests time out (30 seconds to connect, 5 minutes in all)
  * Images are initially recovered to a temp directory pending later processing
  * Onion URLs are always recovered with torsocks
  * All URLs can optionally be recovered with torsocks if the `TOR` parameter is
    set
  * A URL ending `.gifv` (Imgur's convention: an HTML page wrapping a video) is
    fetched from the same address with suffix `.mp4`. The source is recorded as
    given, with `.gifv`
* Local files (via filepath) are copied to a temp directory pending later
  processing
* Files in the temp directory are saved without a suffix, so their format is
  judged by content alone ([REQ-05](#req-05))
* All temporary files SIL makes, for any operation, are kept in the library's
  own `.tmp` folder, never the system temp folder. This keeps them on the same
  disk as the library, so moving finished files into place is instant, and
  leftovers are easy to find. The one exception is a manifest's preview
  ([REQ-18](#req-18)), completed beside the manifest. `.tmp` is excluded from git ([REQ-10](#req-10)).
  Leftovers from a run that was killed are removed by the next run
  ([REQ-12](#req-12))
* Image hashes simply identify an already-ingested file for further operations

<a id="req-05"></a>
# REQ-05 Image hashing, fingerprints and storage

Each stored image has two identifiers with different jobs:

* Its **hash** - the SHA1 of the stored file (`sha1sum`). Names the file and
  identifies the image exactly
* Its **fingerprint** - from `findimagedupes`. Used only to find similar images

## Hashing and storage

* The hash is computed after all other image manipulation (eg [REQ-07](#req-07)
  shrinking), from the file exactly as stored
* The stored file name is the hash plus a suffix for its format, eg `.jpg`
* Images are stored within an `images` folder at the base level of the library
* There is one additional subdirectory level in the `images` folder, named for
  the leftmost two characters of the hash
  * So an image `f1d2d2f924e986ac86fdf7b36c94bcdf32beec15.jpg` is stored at:
    * `images/f1/f1d2d2f924e986ac86fdf7b36c94bcdf32beec15.jpg`
  * The 256 subdirectories keep any one folder from holding too many files: a
    million images is about 4,000 per folder. That stays well inside the limits
    of FAT32 USB drives (about 13,000 SIL names per folder), shell globs, file
    managers and network shares, while a whole-library walk (`CHECK`,
    `BUILDWEB`) reads only 257 folders, which matters over NFS or SMB
* Any stored image can be checked against its name with `sha1sum`. A stored
  audio file is checked by its ID ([AUD-02](#aud-02), [REQ-09](#req-09)): MP3
  and FLAC by SIL's own rule, the rest with ffmpeg

## Image layout

* How images are arranged in `images` is the library's *image layout*, numbered
  and recorded in `images/layout.txt` (`layout 2`), which is shared through git
  * Layout 1, used until November 2026, had a second subdirectory level for the
    next two characters of the hash: `images/f1/d2/f1d2...ec15.jpg`
  * Layout 2 is the single level above
  * A library with no `layout.txt` is layout 1, unless `images` holds no folders
    (new, a fresh clone, or made by hand). That has nothing to move, so is given
    a `layout.txt` and used
* SIL only uses a library in its own layout:
  * In an older layout, only `CHECK` and `REBUILD` may run. Anything else, a
    manifest switching to it, and `COPY`/`MOVE` to or from it are refused,
    showing the `REBUILD` to run. A run given `REBUILD` with images or other
    actions does them once the library has been moved
  * In a newer layout (made by a newer SIL), nothing runs, and the user is told
    to update SIL. An older SIL can't safely rearrange a layout it doesn't know
* `REBUILD` moves a library from layout 1 ([REQ-09](#req-09)):
  * Files named like stored images that are below `images/xx/` are moved to
    `images/xx/` by name, without reading them, so even damaged files move
  * A file already in the new place is kept. An identical older copy is removed;
    a different one is left in place and reported, and nothing else is changed
  * Tag links are relinked by name (each is named after its image's file), so
    nothing needs to be recorded between steps. An interrupted `REBUILD` is
    finished by running it again
  * Afterwards it confirms the same image names are stored, and that no tag link
    that reached an image before has stopped doing so
  * `layout.txt` is only written once no image is left in the older layout and
    those checks pass. Until then the library stays limited to `CHECK` and
    `REBUILD`, and `REBUILD` stops after the move, repairing nothing else
  * A library web page (`BUILDWEB`) is rebuilt, as the page finds images by the
    layout
* Every computer sharing a library through git must update SIL before it is
  moved, as an older SIL puts images back in the older layout. `CHECK` reports
  images in an older layout as one problem, with a count, and finds any brought
  back by a git merge from an older SIL; `REBUILD` moves them

## Format

* Image format is determined from content with ImageMagick (`identify -format
  %m`), never from the file or URL suffix
  * Supported: JPEG, PNG, GIF, WEBP, BMP, TIFF, AVIF. SVG is shelved for now
  * ImageMagick recognizes AVIF by the `avif` brand alone, missing animated
    AVIFs (brand `avis`, as `SHRINKVID` writes). Files that `file --mime-type`
    calls `image/avif` are given to ImageMagick as `AVIF:` explicitly
  * A file `file --mime-type` calls an image, but which ImageMagick can't read,
    is `BADIMAGE` if its format is supported, and `UNSUPPORTED` otherwise (eg
    JPEG XL), rather than `NOTIMAGE`
* Videos are also accepted, and handled as animations: MP4 (including M4V), WebM
  and MOV (QuickTime). ImageMagick can't decode video, so the container is
  recognized by `file --mime-type` and checked with ffprobe for a readable video
  stream. Only the header is checked, so damage further into a video is not
  caught as `BADIMAGE`
* Audio files are also accepted, and stored as they are ([AUD-01](#aud-01))
  * Videos are stored as is, with suffix `.mp4`, `.webm` or `.mov`, unless
    `SHRINKVID` converts them
  * ImageMagick sees only the first frame of an animated AVIF, so frames of GIF
    and AVIF animations, and videos, are counted and read with ffmpeg; WebP
    animations with ImageMagick, as ffmpeg can't decode them
  * Files are inspected without a suffix, as ImageMagick otherwise takes hints
    from it (eg attempting to render `.html` files)

## Fingerprints and similarity

* The goal is similarity, not identity: images that would look the same to a
  person (eg a meme rescaled or converted to another format) count as the same.
  Heavily compressed copies may legitimately fail to match
* A fingerprint is 256 bits: a heavily blurred, contrast-stretched 16x16
  black-and-white thumbnail of the image. Similar images have fingerprints
  differing in a few bits; their hashes are unrelated
* Similarity is the share of bits two fingerprints have in common. Following
  findimagedupes, at a similarity of `T`% at most `int(2.56 x (100 - T))` bits
  may differ: 90% allows 25 bits, 95% allows 12
* The fingerprint is computed from one frame, as a temporary copy stripped of
  profiles and metadata (`convert -strip`), as findimagedupes rejects some
  harmless flaws, eg "iCCP: known incorrect sRGB profile"
  * Still images: the first frame
  * Animations: the frame on screen halfway through (by frame durations), placed
    on a white background. Animations often open on a blank or title frame,
    which would make unrelated animations look alike
* An empty or malformed fingerprint means the image could not be read
  (`BADIMAGE`, [REQ-08](#req-08))

## Fingerprint index

* Fingerprints of all stored images are kept in `images/fingerprints.txt`, a
  plain text file. Lines starting with `#` are comments; every other line is:
  * `<hash> <fingerprint as 64 hexadecimal characters>`
  * Lines are kept sorted by hash (C locale), so changes and merges stay small
    under git ([REQ-10](#req-10))
* It contains hashes, not paths, so a library can be moved or renamed freely
* A new image is compared against every fingerprint in the index at the
  `THRESHOLD` similarity. Matches are only candidates, each confirmed by
  comparing the pictures themselves ([Confirming a match](#confirming-a-match),
  below)
  * No confirmed match: the image is new, and is stored and added to the index
  * One or more: the image is a `DUPE` ([REQ-08](#req-08)) of the closest
    confirmed match (fewest differing bits). The existing image is kept, the new
    one discarded, and remaining operations (eg tagging) apply to the existing
    image, unless `KEEPLARGER` replaces it (below)
* The index can be regenerated from the stored images at any time
  ([REQ-09](#req-09))

## Confirming a match

A fingerprint keeps only which parts of a picture are lighter than the rest, so
unrelated pictures can match: a drawing on a pale gradient and a night landscape
are both "light above, dark below", and differed by 12 bits. A stricter
`THRESHOLD` can't separate them, as true duplicates differ by up to 25 bits. The
pictures' PSNR does: 2 dB for that pair, 33 dB or more for true duplicates

* Candidates are taken closest first (fewest differing bits). The first whose
  PSNR against the new file is at least `DUPEPSNR` is the match, and the rest
  aren't compared
* The new file is compared as fetched, before any shrinking, as `REFETCH` does,
  with the same frame and scaling (`imagePsnr`, [REQ-07](#req-07))
* A file whose result, as it would be stored, is byte for byte a stored image is
  a `DUPE` of it, without a comparison
* `KEEPLARGER` acts only on a confirmed match, so a different picture never
  replaces a stored image
* A `DUPE` found this way is reported with its PSNR beside the bits that differ,
  as is an `UPGRADED`
* If no candidate is confirmed, the file is stored as new (`ADDED` or `SHRINK`).
  A note for each candidate gives its hash, the bits differing and the PSNR, and
  the new file and every candidate are given the `DUPETAG` tag, for review. If a
  later candidate is confirmed, those passed over are neither mentioned nor
  tagged
* A candidate that can't be compared (eg its file is missing or unreadable) is
  not a match, as a spare duplicate is easier to put right than a lost picture.
  A warning names it, and if the file is stored as new both are given `DUPETAG`
  too. A candidate whose file is missing can't be tagged, so is skipped, which
  isn't a failure
* The new file and each candidate passed over, compared or not, are also
  recorded as a pair ([REQ-20](#req-20)), so WebSIL can show them together
  ([WEB-49](#web-49)), except one whose file is missing, as `CHECK` would report
  the pair. This is so even if `DUPETAG` is empty. If a pair can't be
  recorded, a warning says so, and the load goes on
* `DUPEPSNR=0` turns this off: the closest candidate is the match, uncompared,
  and nothing is given `DUPETAG` or recorded as a pair
* `DUPETAG` is a tag, by default `Check - Potential Duplicates`, or several, as
  `TAG` takes them. It is a tag like any other: `REMAP` and `LINK` apply, and a
  file given it isn't `Untagged`. Empty (`DUPETAG=`), no tag is given, but the
  notes are still shown
* A search for duplicates ([REQ-20](#req-20)) gives the same tag to what it
  finds, so everything to review is in one place
* The new file is given it with any `TAG` and automatic tags
  ([TAG-07](#tag-07)). The candidates are given it alone, and keep their own tags
  and date. Each candidate tagged is reported with its hash
* Its `@Field`s are filled once, from the new file, and the candidates are given
  the same result, so that images to compare share a folder. A field such as
  `@BaseName` gives each new file, with those it resembles, a folder of its own
* `UNTAG` applies to one image at a time, so is needed for each of them after a
  review
* It can be set in configuration files. A value refused as an automatic tag
  would be (TAG-07) halts SIL in the same way
* It covers `COPY` and `MOVE` ([REQ-14](#req-14)) too, with the target's
  settings: the copy and the target's candidates are tagged, and nothing in the
  source
* It doesn't cover a URL already recorded as a source, which is a `DUPE` without
  being fetched, nor audio, which is matched by ID ([AUD-02](#aud-02))
* Limits: a cropped, bordered or recolored copy may be stored as new, and nearly
  blank pictures (eg pages of text) may still be confirmed though they differ.
  Crops aren't looked for on load, as that is too slow for each file; a search
  finds them ([REQ-21](#req-21))

## Replacing an image with a higher resolution duplicate

With `KEEPLARGER` (see [parameters.md](./parameters.md)), a duplicate replaces
its confirmed match if it has more pixels (width x height), as it would be stored
(after [REQ-07](#req-07)), and both are still or both animated. Otherwise it is
a `DUPE`

* The replacement is stored under its own hash, and takes over every tag link
  and source of the old image, and its pairs ([REQ-20](#req-20)). The old
  image's index entry is removed. Later operations (eg tagging) apply to the
  replacement
* No date tag is added: the replacement keeps the old image's date
  ([TAG-02](#tag-02))
* The old file moves to `replacedWithHigherRes/` in the library, and the change
  is logged in `ReplacedImages.tsv`, both before anything else changes
* If the same file as the duplicate is already stored under another entry, it is
  a `DUPE` of that one, and nothing is replaced

## Sources

* Where each image came from is kept in `images/sources.txt`, a plain text file.
  Lines starting with `#` are comments; every other line is:
  * `<hash> <source>`
* A line is added when an image is stored, and when a `DUPE` arrives from a new
  source; the `DUPE`'s source is recorded against the existing image
* The same source for the same image is never recorded twice. The same source
  for a different image is (eg a URL whose content has changed)
* URLs are recorded exactly as given. Local files are recorded as `file:<name>`,
  without their folders, as the library may be shared. Their full paths are
  kept apart, out of git ([Local paths](#local-paths), below)
* Hash URIs are not sources, and are not recorded
* Sources are the first duplicate check: a URL already recorded for a stored
  image is a `DUPE` of it without being downloaded, unless `REFETCH` is set.
  This assumes a URL rarely changes to show a different image. Local files are
  always fingerprinted, as `file:<name>` doesn't identify a file uniquely
* Unlike the fingerprint index, sources can't be regenerated, so lines are only
  removed with their image (`REMOVE`, [REQ-11](#req-11)), which can instead give
  them to another image (`SOURCESTO`, below). `REBUILD` changes
  hashes in it when it renames an image ([REQ-09](#req-09)), and `KEEPLARGER`
  when it replaces one; neither removes a line
* Lines are added at the end, so the file runs oldest to newest; `REFETCH` of a
  hash lists an image's sources newest first. Git merges it by union
  ([REQ-10](#req-10)), keeping both sides' lines; a line both sides added is
  repeated, and dropped the next time SIL rewrites the file

### Local paths

The full path of each local source is kept too, so that `REFETCH` can read the
file again. Paths show folder names, and often a user name, so they are never
shared through git

* They are kept in `images/localSources.txt`, a plain text file. Lines starting
  with `#` are comments; every other line is:
  * `<hash> <absolute path>`
* The file is made when a path is first recorded. The library's `.gitignore`
  must list it first (`/images/localSources.txt`): new libraries have the line
  from their template, others are given it then. If it can't be added, the path
  isn't recorded, with a warning, and the load goes on
* A path is recorded whenever a `file:<name>` source is, including for a
  `DUPE`, and also when that `file:<name>` is already recorded. So loading a
  file again gives a path to an image stored before paths were kept
* A relative path is made absolute, from the current folder or its manifest's
  ([REQ-06](#req-06)). Symlinks in it are kept as given, not resolved
* A path holding a line break can't be recorded, and is left out with a note
* The same path for the same image is never recorded twice. Lines are added at
  the end, so the file runs oldest to newest
* A path is a record, not a duplicate check: local files are always checked by
  what they hold, as a file may have changed since
* Paths follow their image as its other sources do: removed with it (`REMOVE`,
  [REQ-11](#req-11)) or given to another image (`SOURCESTO`, below), given its new
  hash by `REBUILD`, `KEEPLARGER` and `REFETCH`, and taken to the other library
  by `COPY` and `MOVE` ([REQ-14](#req-14))
* Full paths are never written to `sources.txt`, `ReplacedImages.tsv` or
  WebSIL's data, which may be shared. WebSIL has only a file's name; a manifest
  queued there names the image by its hash, and SIL finds the path when it runs
  the manifest
* A clone of the library has no paths, and works without them

### Handing sources over

When one of several duplicates is chosen and the others removed, their sources
would be forgotten, so a manifest run again would fetch and store them again.
`REMOVE` with `SOURCESTO=<hash>` ([REQ-11](#req-11)) gives them to the image kept

* Both the sources and the local paths of the removed image become the kept
  image's. One the kept image already has isn't repeated, and keeps its place
* They go before the kept image's own, in the order they had. The newest source
  is the first choice of `REFETCH`, and the one that source fields are filled from
  ([TAG-06](#tag-06)), and this must stay one of the kept image's own. If it has
  none of its own, the newest handed over is used
* A URL handed over is then a `DUPE` of the kept image, without being downloaded.
  This isn't so for a local file, which is always checked by what it holds. It is
  a `DUPE` only if it matches the kept image as any file must, so a removed crop
  is stored as new if its file is loaded again

### Refetching

`REFETCH` of a hash fetches a stored file again from one of its sources, URL or
local path. See [parameters.md](./parameters.md)

* URLs and local paths are one list, newest first. A local path takes the place
  of its `file:<name>` line in `sources.txt`; several with that name are
  together there, newest first. A path whose name isn't in `sources.txt` comes
  last
* A `file:<name>` with no recorded path can't be fetched, so isn't listed
* With more than one source, SIL asks at the terminal which to use. With no
  terminal, they are tried in order until one can be fetched. A local file that
  is gone is `NOFILE`, one that can't be read `UNREADABLE`
* An image with neither a URL nor a local path is `NOSOURCE`. If it has a
  `file:<name>`, the message says to load that file again to record its path
* A local file is held to the same checks as a download, as it may have changed:
  it must show the same picture (`REFETCHPSNR`), or for audio have the same ID,
  or it is `NOMATCH`
* The original is only read, never changed

With `REFETCH` on, a URL or local path is fetched too, and may replace a stored
image as a hash does

* It may only replace an image that already records that URL, or that full path,
  as a source. A `file:<name>` alone isn't enough. So a thumbnail loaded with
  `REFETCH` on can't replace a better image it happens to match. A local file
  loaded before paths were kept has its path recorded by the first load, and
  replaces its image from the next
* The fetched file, before any shrinking, must show the same picture as that
  image (`REFETCHPSNR`). If several images record the source (eg a URL whose
  content has changed), the closest match is replaced, the newest of equals
* If none matches, the file is loaded as any other: `ADDED`, `SHRINK`, or a
  `DUPE` of another image. It isn't `NOMATCH`, which is only for a hash

Both ways, a match is then replaced:

* The file is resized and shrunk as now set, and replaces the image even if it
  is smaller or has fewer pixels. The replaced file is kept in
  `replacedWithHigherRes/`
* If the result is byte for byte the stored file, there is nothing to replace.
  It is still `REFETCHED`, saying that the file is the same as before, and so
  that the current settings made no difference (eg only `SHRINKMINPSNR` was
  changed, which accepts or refuses a result but never alters it). No copy is
  kept and nothing is logged in `ReplacedImages.tsv`
* If the result is already stored as another image, it is a `DUPE` of that one,
  and nothing is replaced
* `REFETCH` is for a file's data: it processes the file again as if first
  stored, and its metadata is secondary. So everything a first load does is
  done for a `REFETCHED` file, but only adds to the metadata it has, and never
  replaces it. This is so for images, video and audio, given a hash, audio ID,
  URL or path, and whether or not the data changed:
  * Automatic tags ([TAG-07](#tag-07)) are added beside its tags, and none are
    removed. One the user had removed comes back
  * An automatic name ([REQ-17](#req-17)) is given only if it has no name
  * Its date tag is kept. One without is dated, as a `DUPE` is
    ([TAG-02](#tag-02))
  * If it still has no tags, it is `Untagged` ([TAG-03](#tag-03))
* Fields are filled from the file as now stored, and from the source it was
  fetched from ([TAG-06](#tag-06))
* A `TAG`, `UNTAG` or `NAME` given with it is applied by the usual rules for a
  stored image. `UNTAG` comes first, so an automatic tag it removes is added
  again
* A result that isn't `REFETCHED` (eg a `DUPE` of another image) gets no
  automatic tags or name, unless newly stored

<a id="req-06"></a>
# REQ-06 Manifest files

* Leading and trailing whitespace is ignored on each line of the manifest file
* Lines beginning with `#` are comment lines and are ignored
* Blank lines are ignored
* A manifest file contains one or more image URIs for recovery or other image
  operations
* Each URI occupies one line of the file with no other information
* The file also may contain zero or more parameter settings
* Parameters are specified by `PARAM=VALUE`
  * `PARAM` will be parsed case-insensitive
  * Parameters apply to all URIs following them
  * Parameters can be changed an arbitrary number of times in the manifest.
    Changes apply to all subsequent URIs, unless changed again
* Manifest files are provided on the command line, in the same context as URIs,
  but are recognized as such by being text files with a `.txt` suffix.
* A manifest can't run another manifest. A `.txt` file named in a manifest is
  treated as any other file, so fails as `NOTIMAGE`
* Relative local paths in a manifest are relative to the manifest's own folder,
  not the current folder, so a manifest works wherever SIL is run from
* Parameter changes last only until the end of the manifest; settings are then
  restored, so each manifest gives the same result however it is run
* An empty value for a setting that isn't a flag (eg `SHRINK=`) restores the
  value it had before the manifest changed it: from the command line, the
  library's `sil.conf` (after any `LIBRARY` line), `~/.sil.conf` or the default.
  `TAG=`, `UNTAG=`, `SOURCESTO=`, `COPY=` and `MOVE=` clear their setting
  instead, and a flag is set off with `NAME=off`
* `LIBRARY` may be set in a manifest, before its first URI (later, it is ignored
  with a warning). The library is created if needed, and its `sil.conf` applied
  below the manifest's own settings ([REQ-02](#req-02)). A relative path is
  relative to the manifest's folder
  * Unless the command line gives `LIBRARY`, a manifest inside a library (at any
    depth) uses that library, ahead of the library containing the current folder
    and `~/.sil.conf`. A `LIBRARY` line in the manifest still takes precedence
  * If no library comes from the command line, the manifest's location, the
    current folder or `~/.sil.conf`, SIL waits for the manifest to name one. A
    manifest that names none is skipped with a warning
* `CHECK` and `REBUILD` can't be set in a manifest, and are ignored with a
  warning
* `STOPSIL` ends the manifest at its line; later lines are ignored
* `COPY` and `MOVE` start a block of hashes to copy or move to another library
  ([REQ-14](#req-14)). A block ends at the next line that isn't a hash, a
  comment or blank; `STOPCOPY` and `STOPMOVE` only end one
* `LINK` is carried out at its line, once, rather than applying to later URIs.
  If it must ask the user ([REQ-11](#req-11)), processing waits for the answer.
  It is not written to the error log, so a retry doesn't repeat it
* `REMAP` is likewise carried out at its line, and not written to the error log.
  It has no need to ask the user
* `ALBUMFOLDER` is carried out at its line ([AUD-04](#aud-04)). `ALBUMART`
  applies to the next `ALBUMFOLDER` only, and isn't restored at the end of the
  manifest, as it is cleared once used. An `ALBUMART` with no `ALBUMFOLDER`
  after it is ignored with a warning, as `NAME` is
* `FILEFOLDER`, `IMAGEFOLDER` and `VIDEOFOLDER` are likewise carried out at their
  line ([REQ-18](#req-18)), with the settings, and any `NAME`, given before it.
* `PREVIEW` ends the run of a manifest at its line: nothing from there on is
  carried out. The rest is written as a new manifest, `foo.txt.preview`, with its
  media folders expanded ([REQ-18](#req-18)). `PREVIEW=off` has no effect
* A line shaped like `NAME=VALUE` with an unrecognized `NAME` is reported and
  ignored, rather than treated as a file
* A failed URI is reported and processing continues with the next line
* Each URI's progress starts with its line number, eg `[7]
  https://example.com/dog.jpg`
* `TAG=` or `UNTAG=` with no value clears the earlier setting for the URIs after
  it

<a id="req-07"></a>
# REQ-07 Image shrinking

Optional reduction of two separate things, which may be used alone or together
(see [parameters.md](./parameters.md) for each parameter):

* **File size** (kb, mb): `SHRINK`, `SHRINKVID`, `SHRINKTRIGGER`,
  `SHRINKMINSAVE`, `SHRINKMINQUAL`, `SHRINKMINPSNR`, `SHRINKVIDPSNR` and
  `FLATTEN`
* **Width and height** (pixels): `MAXEDGE` for still images, `MAXVIDEDGE` for
  animations and videos

Both happen after recovery and before fingerprinting ([REQ-05](#req-05))

## Pixel limits (`MAXEDGE`, `MAXVIDEDGE`)

* Each is the most pixels allowed along the longest edge, width or height. A
  file over it is scaled down until its longest edge is the limit, keeping its
  proportions. A file within it is never enlarged, nor changed by it
* Both are off (`0`) by default. A value is a whole number of pixels, 16 or
  more, with or without `px` (`1920`, `1920px`). A file size (`500kb`) is
  refused, saying that the value is in pixels
* The limits are strict: a file over its limit is resized however little file
  size that saves, or even if it grows. `SHRINKTRIGGER` and `SHRINKMINSAVE`
  have no say in it
* They apply only as a file is brought into a library: when added, when copied
  or moved in from another library ([REQ-14](#req-14)), and by `REFETCH`.
  Setting one changes nothing already stored
* `REFETCH` is how stored files are brought under a limit: the
  original is fetched again, checked against the stored image as before any
  resizing (`REFETCHPSNR`), then resized and shrunk as now set, and replaces
  the stored image, keeping its tags, date and sources
* A resized file is reported as `SHRINK` ([REQ-08](#req-08)), with its
  dimensions before and after, eg `resized 4000x3000 -> 1920x1440`
* The PSNR checks apply to resized files too, against the original scaled to
  match: `SHRINKMINPSNR` for still images, `SHRINKVIDPSNR` for animations and
  videos. A failure is `SHRINKFAIL`
* If the tool resizing a file fails, the file is kept at its full dimensions,
  with a warning

### Still images (`MAXEDGE`)

* Works with `SHRINK` off. The image keeps its format and any transparency; a
  JPEG is encoded at the quality ImageMagick estimates for the original
* A still AVIF is written by ffmpeg, as the ImageMagick in Ubuntu's repositories
  reads AVIF but can't write it. One with transparency becomes a PNG, to
  keep it
* With `SHRINK` too, the pixel limit comes first: `SHRINKTRIGGER` and
  `SHRINKMINSAVE` are then measured from the resized image's file size, and
  where `SHRINK` keeps "the original" (below), it keeps the resized image. A
  JPEG made by both is encoded once, from the resized pixels, not from an
  already compressed copy
* `SHRINKMINQUAL` may still reduce the dimensions further, to meet `SHRINK`
* Applies to cover art as `SHRINK` does: `ALBUMART` covers
  ([AUD-04](#aud-04)) and the art in WebSIL's cache, which also has its own cap

### Animations and videos (`MAXVIDEDGE`)

* With `SHRINKVID` on, what it converts to AVIF is scaled in the same encoding.
  It is then kept whatever it saves, as the limit is strict
* With `SHRINKVID` off, a video over the limit is encoded again in its own
  container, with its sound copied unchanged: MP4 and MOV as H.264, WebM as
  VP9, at a high quality. Each frame keeps its timing
* HDR and 10-bit videos keep their bit depth and color labels ("HDR video",
  below). An MP4 or MOV is then encoded as HEVC, not H.264, as few players
  decode 10-bit H.264. Its HDR10 metadata (mastering display and peak
  brightness) is kept too; WebM loses that, as does the AVIF `SHRINKVID` makes
* A WebM keeps any transparency. A MOV with transparency is kept as it is, and
  the outcome says why, as neither H.264 nor HEVC can hold it here
* The same video resized twice gives the same file, so a repeated `REFETCH`
  changes nothing
* Dimensions are rounded to even numbers, as these encodings need
* Animated GIF and WebP are only resized when `SHRINKVID` converts them.
  Otherwise, and for animated AVIF, which is never encoded again, the file is
  kept as it is and the outcome says that it is over the limit

### HDR video

For both `MAXVIDEDGE` and `SHRINKVID`:

* A video with more than 8 bits per color, as HDR has, is never reduced to 8
  bits, and keeps the labels saying how its colors are to be read. An AVIF gets
  10 bits. The exception is a video with transparency converted by `SHRINKVID`,
  as placing it on white is done in 8 bits
* Dolby Vision is an extra layer over a standard picture, usually HDR, and is
  lost by encoding again. The standard picture is kept, and the user told
* A Dolby Vision video with no standard picture beneath it (eg profile 5) would
  come out in the wrong colors, so is kept as it is, with a warning

## Still images (`SHRINK`)

* An image is only shrunk if it is at least `SHRINK` x `SHRINKTRIGGER` bytes
* Shrinking re-encodes as JPEG using ImageMagick's `jpeg:extent`, which picks
  the JPEG quality that fits the target file size
* If that quality is under `SHRINKMINQUAL` (unless it is `0`), the image is
  scaled down, in steps of at least 10%, until the target file size is met at
  `SHRINKMINQUAL` or better. The highest resolution found is kept, encoded at
  the best quality that fits. If resizing fails, or would go under 16 pixels,
  the full resolution JPEG is used, with a warning
* The original is kept, and the user told why, if:
  * The image has transparency (which JPEG cannot store), unless `FLATTEN` is
    set, in which case it is first placed on a white background
  * ImageMagick fails
  * The saving is less than `SHRINKMINSAVE`
* The image is not added at all, failing with `SHRINKFAIL` ([REQ-08](#req-08)),
  if the shrunk image's PSNR against the original (or, with `FLATTEN`, the
  flattened image) is under `SHRINKMINPSNR`, or the two can't be compared. A
  shrunk image of lower resolution (`SHRINKMINQUAL`) is compared with the
  original scaled to its dimensions. This catches conversions that ImageMagick
  has damaged. `SHRINKMINPSNR=0` skips the check. In a manifest the image goes
  to the error log, to retry with a different `SHRINK` (or `SHRINK=0` to store
  it unshrunk)
* PSNR replaced an earlier fingerprint comparison, which rejected sound
  shrinks of images with a large flat background: the background's shade can
  sit on the fingerprint's black/white cut, so any re-encoding flipped about
  30 of its 256 bits at once
* A kept shrunk image replaces the original for the rest of processing, and its
  stored suffix becomes `.jpg`

## Animations (`SHRINKVID`)

* Animated GIF and WebP images, and videos, are re-encoded as animated AVIF with
  ffmpeg (libaom AV1) at the `SHRINKVID` quality level. Other animations are
  kept
* Sound is dropped, as animated AVIF has no audio. The user is warned when a
  video had sound
* Each frame keeps its original duration
* Frames are placed on a white background, as the AVIF is written without
  transparency. The user is warned when an animation had transparency
* HDR and 10-bit videos stay 10-bit ("HDR video", above)
* `SHRINKTRIGGER` does not apply. The original is kept, and the user told why,
  if ffmpeg fails or the saving is less than `SHRINKMINSAVE` (which has no say
  over an animation resized to `MAXVIDEDGE`)
* The same PSNR check and `SHRINKFAIL` apply as for still images, comparing
  the middle frames ([REQ-05](#req-05)) of the original and the AVIF, but
  against `SHRINKVIDPSNR`. Animations need a lower bar: AV1 smooths away GIF
  dithering and grain, which looks clean but lowers PSNR. In testing, dithered
  GIFs scored 28-32 dB, grainy ones 19-22 dB, and a pixel-art GIF whose colors
  AV1 visibly smeared 13 dB
* A kept AVIF replaces the original for the rest of processing, and its stored
  suffix becomes `.avif`

<a id="req-08"></a>
# REQ-08 Handling issues and problems during image processing

There are a variety of events or issues that can occur when a request is made
against an image URI. Each is reported to the user (`msgWarn` for failures,
`msgInfo` otherwise), naming the URI, and processing moves on to the next URI.

## Outcomes

Successful outcomes, with their status tag:

| Status  | Meaning                                                     |
| ------- | ----------------------------------------------------------- |
| ADDED   | Recovered and added to the library                          |
| SHRINK  | Recovered, shrunk or resized to a pixel limit ([REQ-07](#req-07)), and added |
| UPGRADED | Recovered and replaced a duplicate with fewer pixels (`KEEPLARGER`, [REQ-05](#req-05)). Reported with the new hash and the old one |
| REFETCHED | With `REFETCH`, a stored image was fetched again from its source, a URL or local file, and replaced by the result. The URI is its hash, or a source it records ([REQ-05](#req-05)). If the result is the same file as before, it says so, and nothing is replaced. Otherwise reported with the new hash and the old one, both file sizes, and how closely they matched (PSNR and fingerprint bits). For audio, a fetched file with the same ID but different bytes (eg new tags) replaced it ([AUD-02](#aud-02)) |
| DUPE    | Already in the library: recovered, matched by fingerprint and confirmed by PSNR (`DUPEPSNR`, [REQ-05](#req-05); reported with how many bits differ, and the PSNR) or, for audio, by ID ([AUD-02](#aud-02)), or a URL already recorded as a source and not downloaded (`REFETCH`). Reported with the existing image's hash; remaining operations (eg tagging) apply to the existing image |
| FOUND   | A hash URI ([REQ-03](#req-03)) matched a stored image, or with `UNTAG` a known source or identical file did ([REQ-11](#req-11)); remaining operations apply to it |
| REMOVED | The image was removed from the library (`REMOVE`, [REQ-11](#req-11)) |
| COPIED  | The image was copied to another library (`COPY`, [REQ-14](#req-14)). Reported with the copy's hash, and its outcome in the target (eg `ADDED`, `DUPE`) |
| MOVED   | As `COPIED`, and the image was then removed from its library (`MOVE`) |

Failures, with their reason tag. No further action is taken on the image. This
list is expected to grow as new failure modes are found; tags are at most 12
characters.

| Reason      | Meaning                                                     |
| ----------- | ----------------------------------------------------------- |
| UNREACHABLE | Could not connect to the website (eg DNS failure, refused)  |
| TIMEOUT     | Website did not respond in time                             |
| NOTFOUND    | Website available, but the URL was not found (HTTP 404/410) |
| RATELIMIT   | Website refused because of too many requests (HTTP 429). Common over Tor, where many users share few exit nodes |
| HTTPERROR   | Any other HTTP error, eg 403 forbidden or 500 server error  |
| NOTIMAGE    | Something was returned, but not an image, video or audio file, eg an HTML login or "not allowed" page |
| BADIMAGE    | An image, video or audio file, but damaged (eg truncated) or could not be fingerprinted; for audio, no readable audio stream or no ID ([AUD-01](#aud-01)) |
| UNSUPPORTED | An image or audio file, but in an unsupported format (eg SVG, MIDI, tracker modules, raw AAC; [AUD-01](#aud-01)) |
| TORFAIL     | The request failed within Tor (eg Tor service not running)  |
| NOFILE      | Local file does not exist                                   |
| UNREADABLE  | Local file exists but cannot be read (permissions)          |
| NOHASH      | A hash URI ([REQ-03](#req-03)) does not match exactly one image in the library |
| NOTREMOVED  | With `REMOVE`, `SOURCESTO` doesn't name another stored image to give the sources to ([REQ-11](#req-11)), so the image was kept, unchanged |
| NOTSTORED   | With `REMOVE` or `UNTAG`, the URI is not a known source or a stored file ([REQ-11](#req-11)); nothing is downloaded |
| NOSOURCE    | With `REFETCH`, a hash URI's image has no source to fetch again: no URL, and no recorded path of a local file ([REQ-05](#req-05)) |
| NOMATCH     | With `REFETCH`, a hash URI's image was fetched again, but no longer shows the same picture (PSNR under `REFETCHPSNR`), so was left as it is. For audio, the fetched file has a different ID ([AUD-02](#aud-02)) |
| STOREFAIL   | The image could not be written into the library (eg disk full) |
| SHRINKFAIL  | The shrunk copy failed its quality (PSNR) check ([REQ-07](#req-07)), so the image was not added; retry with a different `SHRINK` (or `SHRINKVID`) |
| NOLIBRARY   | The source or target of a `COPY` or `MOVE` block is missing, not a library, the same library, or in use by another run ([REQ-14](#req-14)) |
| NEEDSANSWER | SIL needed a yes or no, and `HEADLESS` was set, so didn't ask; the part needing it was left undone (eg a `NAME`, [REQ-16](#req-16)). Retry at a terminal |
| NOTMOVED    | With `MOVE`, the image was copied but kept in the source, as part of the copy (eg a tag) failed, or it could not be removed; retrying finishes it |
| BADTAGFIELD | A `TAG` or `UNTAG` used an `@` field SIL doesn't support for any kind of file, or an `@` or `|` out of place ([TAG-04](#tag-04)). The image is still stored, with its other tags; the guidance goes in the error log as comments before its URI, as for `SHRINKFAIL` |
| NOTALBUM    | An `ALBUMFOLDER` wasn't loaded, as it isn't the folder of one ripped CD: no audio, images other than one cover, a WAV or M4A track, a `NAME` given, or an `ALBUMART` that is missing or not a JPEG or PNG ([AUD-04](#aud-04)). Nothing in it was loaded; the guidance goes in the error log as comments before it |
| FOLDERFAIL  | A `FILEFOLDER`, `IMAGEFOLDER` or `VIDEOFOLDER` wasn't loaded ([REQ-18](#req-18)): it holds nothing the parameter loads, is a SIL library, or was given with `REMOVE` or `UNTAG`. The guidance goes in the error log as comments before it |

## Reporting

* All messages go to STDERR, for both command line and manifest usage
* `sil` exits with status 1 if any URI or manifest failed, 0 otherwise
* For manifest file parsing, reports are also written to two log files beside
  the manifest. If the original manifest was `foo.txt`, then:
  * Both files are overwritten on each run
  * An error log named `foo.txt.err`
    * Formatted as a manifest, so failures can be reviewed, edited, and re-run
      by renaming it to a `.txt` file. The `.err` suffix deliberately stops it
      being used as a manifest by accident
    * Written as failures happen, so it is useful even if a run is interrupted,
      then rewritten grouped by reason when the run finishes. A header explains
      how to retry
    * All parameters in effect (except `LINK`, `REMAP`, `CHECK` and `REBUILD`)
      are written before the first failed URI, `LIBRARY` first as an absolute
      path, and each one again whenever it differs before a later failed URI. A
      retry therefore uses the original settings, whatever the configuration
      files or command line say then
      * The first failure's image parameters (`TAG` first, then `REMOVE`,
        `SOURCESTO` and `UNTAG`) follow the others after a blank line
    * Values are written so they read back the same, eg file sizes in bytes
      (`SHRINK=512000b`) and percents with `%`
    * Relative paths are kept as written; they still work for a renamed copy in
      the same folder
    * With no failures, it holds only its header and `# No failures`
    * Titles that were too long ([REQ-16](#req-16)) are listed in a block of
      their own, whether or not anything failed (then in place of
      `# No failures`), so they can be shortened and given again
      * It starts with a comment saying that SIL allows at most 200 characters
        in a title, an accented letter counting as two, that these files were
        loaded without the title given, and to shorten each before running the
        file
      * Then for each file, live lines: `NAME=` with the title as it was given
        (or as filled, for an automatic one), and the file's full hash. A file
        that has another title has it in a comment above them
      * The block comes just after `LIBRARY`, before every other setting, so a
        `TAG`, `REFETCH` or `REMOVE` written for the failures isn't applied to
        these files
      * A title for a copy in another library (`COPY`, `MOVE`) is commented out,
        with that library's path, as a manifest has only one library. If it is
        the library in use, the lines are live
      * A file is listed once: with the title given, if its automatic title was
        too long as well
      * A file of a folder ([REQ-18](#req-18)) that keeps a name it already had
        isn't listed, as it wouldn't have been given the folder's. A track of
        an `ALBUMFOLDER` ([AUD-04](#aud-04)) is listed even if it failed, as its
        retry is the folder's line, which can't take a `NAME`
      * While the manifest runs they are written as comments, so an interrupted
        run still lists them
      * The terminal names the `.err` file, as for failures. Titles aren't
        failures in the `.md` report
      * A failed URI whose title was too long keeps the title, as a `NAME` line
        before it, as any other title is kept, and isn't in the block
    * Failed URIs are written one per line, grouped by reason. Each group starts
      with a comment giving the reason tag and its meaning, and URIs keep their
      manifest order within it
    * A failure to a limit the user sets (`SHRINKFAIL`, `NOMATCH`) is set apart
      by a blank line, with its own detail ([UI-04](#ui-04)) as a comment just
      before its URI. Advice on the parameters to change for these comes before
      the failed URIs
    * Comments are wrapped to lines of 80 characters or less, except a title,
      library or path given as one
    * A `TAG`, `UNTAG` or `SOURCESTO` cleared in the manifest is written with no
      value (eg `TAG=`) before the next failed URI it applied to
    * Failures from before a parameter was first set are kept before it: groups
      start again where a parameter is first set, and a reason may then appear
      more than once
  * An informative log named `foo.txt.md`
    * A compact markdown file
    * An h1 header `# Load report for foo.txt`, then the run's date and library
    * A bulleted list legend for each status that occurs in the run
    * A markdown table with three columns
      * Status - per the outcome table above
      * Hash - The leftmost 12 characters of the stored image's hash
        ([REQ-05](#req-05)); for a `DUPE`, the hash of the existing image it
        matched
      * URI - The URL, path or full hash of the image, as requested by the user
    * If any URIs failed, an h1 header `# Failed image download`, followed by:
      * A bulleted list legend of the reason tags that occur in the run, and
        only those
      * A markdown table with two columns: Reason and URI
  * `|` in a URI is escaped, so the tables stay intact
  * If SIL halts part way through a manifest, eg the user declines a `LINK`
    ([REQ-11](#req-11)), both files are still written with the results so far,
    and each says that the rest of the manifest did not run
  * If the manifest's folder can't be written, SIL warns and runs without logs

<a id="req-09"></a>
# REQ-09 Library maintenance

Tools to check a library's consistency and rebuild what can be derived from the
stored images. Run as action parameters, eg `sil CHECK` (see
[parameters.md](./parameters.md)), from within a library or with `LIBRARY`

* `CHECK` reports problems without changing anything, and exits with status 1 if
  any are found:
  * A stored file whose `sha1sum` does not match its name (damaged, or edited
    after storage)
  * A stored file in the wrong `images/xx/` folder for its name
  * Stored files in an older image layout, or a missing or out of date
    `images/layout.txt` ([REQ-05](#req-05))
  * An unexpected file in `images` (not named `<hash>.<suffix>`)
  * A stored image missing from the fingerprint index, or an index entry with no
    stored image
  * A malformed or repeated index line
  * A malformed sources line, or a source for an image that isn't stored
  * The same for a line of `images/localSources.txt` ([REQ-05](#req-05)), or
    that file not being listed in `.gitignore`, which `REBUILD` corrects.
    Whether the paths still exist isn't checked, as a drive may be unplugged
  * A malformed names line, a name for an image that isn't stored, an image
    named more than once, or a name with characters not allowed
    ([REQ-16](#req-16))
  * A malformed line in `images/dupePairs.txt` ([REQ-20](#req-20)), or a pair
    with an image that isn't stored. A repeated pair isn't a problem, as git
    merges make them, and a library without the file has none
  * Tag links not named after their image's name ([REQ-16](#req-16))
  * A tag symlink whose target no longer exists. If its image is stored
    elsewhere, `REBUILD` is given as the fix
  * A stored image with no date tag ([TAG-02](#tag-02))
  * Date tag next/previous links that are missing or out of date
    ([TAG-02](#tag-02))
  * A list of tag links that differs from the links in `tags/`, once checked
    against it, which `REBUILD` makes again ([REQ-22](#req-22)). Bringing the
    list up to date is the one thing `CHECK` writes, in `.tmp`
  * A missing standard library file ([REQ-10](#req-10))
* `REBUILD` repairs what can be derived from the stored images, keeping tags
  wherever possible:
  * Adds any missing standard library files ([REQ-10](#req-10))
  * Moves images from an older image layout ([REQ-05](#req-05))
  * Points broken tag links at their image, found by the file name the link
    points to, if it is stored elsewhere
  * Renames each stored image to its current `sha1sum` and format suffix, in its
    correct `images/xx/` folder. This covers images edited after storage,
    misplaced files and wrong suffixes
  * Tag links to a renamed image are replaced by links pointing to its new file.
    Its sources, name ([REQ-16](#req-16)) and pairs ([REQ-20](#req-20)) move to
    its new hash
  * Each rename is recorded in the library's `.tmp` folder before it is made,
    and the record is removed once links, sources, names and pairs follow. A
    `REBUILD` interrupted in between leaves it, and the next `REBUILD` finishes
    them
  * If an image's correct name is already taken by an identical image, the extra
    copy is removed and its tags and pairs moved to the remaining one
  * Files not named like stored images, or not readable as images, are left
    alone and reported
  * Dates any image with no date tag by the day its file was stored (its
    modification time, which storing sets and moves keep). A library cloned with
    git has its files' times set by the clone, so is dated then
  * Tidies `images/names.txt` (one line per image, dropping names of images no
    longer stored), and renames tag links to their images' names
    ([REQ-16](#req-16))
  * Tidies `images/dupePairs.txt`, dropping repeats, malformed lines and pairs
    with an image no longer stored ([REQ-20](#req-20)). It never searches for
    pairs
  * Remakes the date tag's next/previous links between days ([TAG-02](#tag-02))
  * Finally regenerates the fingerprint index, replacing the existing index only
    once the new one is complete
* Neither reads or changes the crop index ([REQ-21](#req-21))
* Each problem found by `CHECK` is reported with the action that would fix it,
  eg running `REBUILD`

## Audio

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
  commercial ([REQ-10](#req-10)). `REBUILD` rewrites the file from the stored
  audio
* In a clone, where git left commercial audio out, a line for a file that
  isn't stored is kept while tag links still reach it. `CHECK` gives one note
  for such files, not a problem; their tag links, sources and names aren't
  reported, and `REBUILD` keeps them. Once no tag link reaches the file, its
  line is reported, and `REBUILD` drops it

<a id="req-10"></a>
# REQ-10 Git-friendly libraries

A library can be shared as a git repository: others `git clone` it, keep up to
date with `git pull`, and can add images themselves and `git push`

* A library is git-ready from creation. New libraries (and `REBUILD`, for older
  ones) get these files from `templates/`:
  * `.gitignore` - excludes the `.tmp` folder, manifest log files (`*.txt.err`,
    `*.txt.md`, [REQ-08](#req-08)) and previews (`*.txt.preview`,
    [REQ-18](#req-18)), images replaced by `KEEPLARGER`
    (`replacedWithHigherRes/`) and the full paths of local sources
    (`images/localSources.txt`, [REQ-05](#req-05))
  * `.gitattributes` - merges `images/fingerprints.txt`, `images/sources.txt`,
    `images/.gitignore` (commercial audio, below),
    `images/names.txt`, `images/dupePairs.txt` ([REQ-20](#req-20)),
    `RemappedTags.txt` and `ReplacedImages.tsv` with git's
    built-in `union` driver, so images and remaps added by two people are
    combined rather than reported as a conflict
* Libraries older than `KEEPLARGER` get its `.gitignore` and `.gitattributes`
  lines added at their first replacement, and those older than names
  ([REQ-16](#req-16)) get theirs when an image is first named. Those older than
  pairs get their `.gitattributes` line when a pair is first recorded
* The crop index keeps itself out of git, with a `.gitignore` of its own
  ([REQ-21](#req-21))
* Git does not keep empty folders, so `tags/.gitkeep` and the fingerprint index
  header keep `tags` and `images` in a fresh clone, which is then still
  recognized as a library
* Everything in a library is plain files and relative symlinks, so the same
  repository works wherever it is cloned
* SIL does not run git itself; sharing is up to the user. After a `git pull`,
  `sil CHECK` confirms the library is consistent, and `sil REBUILD` repairs a
  merged fingerprint index (eg a line repeated by a union merge)
* Known limits:
  * Tag links are symlinks, which git on Windows does not create by default
  * Git keeps every version of every image, so a repository only grows; images
    removed later still take space in its history

<a id="req-10-audio"></a>
## Audio

Commercial audio is kept out of git, so that purchased music isn't shared by
accident

* Audio is **commercial** if its metadata says it was sold by a store or
  ripped from a CD (a purchase too): it holds a marker for Amazon, Bandcamp
  or a CD, from the list in
  [TAG-05](#tag-05)'s `Source`, kept as a growing list:
  * An ID3 `PRIV` frame owned by `www.amazon.com` (Amazon's UITS purchase
    record, or its zero-filled placeholder)
  * A comment starting `Amazon.com Song ID`
  * A comment holding a `bandcamp.com` address
  * A media tag starting `CD` (`TMED` in ID3, `MEDIA` elsewhere), as
    `ALBUMFOLDER` writes ([AUD-04](#aud-04))
* Markers are checked by their presence only: what they hold is never copied
  into SIL's files, messages or reports
* Other audio, including free downloads such as the Free Music Archive's
  (comment naming `freemusicarchive.org`), isn't commercial and is shared
  through git as images are. Its licence is the user's to respect: SIL keeps
  its copyright and licence notices intact ([AUD-01](#aud-01))
* Each stored commercial file is listed in `images/.gitignore`, a file SIL
  keeps, one line per file, sorted by ID, after an explanatory header, eg
  `/f1/f1d2d2f924e986ac86fdf7b36c94bcdf32beec15.mp3`. Git reads a
  `.gitignore` in any folder. It is merged by `union` (its `.gitattributes`
  line is added when the file is first written), so two clones adding files
  combine their lines. A library with no commercial audio has no such file
* Everything else about a commercial file is shared as usual: its tag links,
  name, source and date. A clone then has its links but not the file
  ([REQ-09](#req-09))
* A line is added before the file is stored, so it is never in the library
  unlisted, and removed with it ([REQ-11](#req-11)). A `REFETCH` that
  replaces the file follows the new file's markers. A `COPY` or `MOVE` adds
  it in the target, which sees the same markers
* Git ignores only files it doesn't already track: one committed before it
  was listed stays in the repository and its history. SIL doesn't run git, so
  it can't check this. The first time a library gains a line, a note says so,
  giving `git rm --cached` as the way to untrack a file

<a id="req-11"></a>
# REQ-11 Changing and removing images

Tags can be removed from images (`UNTAG`), images removed from the library
(`REMOVE`), one tag made an alias of another (`LINK`), one tag pointed to a
related one (`SEEALSO`), one tag quietly replaced by another (`REMAP`), and
one tag renamed once (`TAGRENAME`). See [parameters.md](./parameters.md) for
each

* `REMOVE` and `UNTAG` act only on images already in the library. The URI must
  identify a stored image without downloading anything:
  * A hash URI
  * A URL recorded as a source ([REQ-05](#req-05))
  * A local file identical to a stored image (the same hash). A shrunk image
    differs from its original, so the original file doesn't identify it
  * Anything else is `NOTSTORED` ([REQ-08](#req-08)). Images are never matched
    by fingerprint here, which could act on a similar but different image
* Removing an image removes, in one step: the stored file; every tag link to it,
  including its date tag ([TAG-02](#tag-02)); its fingerprint index line; its
  source lines and local paths ([REQ-05](#req-05)); its name
  ([REQ-16](#req-16)); and every pair it is in ([REQ-20](#req-20)). Adding one of
  its sources later adds it again as new, unless they were given to another image
  (`SOURCESTO`, below)
  * The other image of a pair keeps its `DUPETAG`, as it may be in other pairs,
    or have been given the tag by the user
  * The stored file goes first, so if it can't be removed (`STOREFAIL`, or
    `NOTMOVED` for a `MOVE`) the image is left as it was, with its tags
* `SOURCESTO=<hash>` has `REMOVE` give the sources and local paths of each image it
  removes to another stored image, the one kept ([REQ-05](#req-05), "Handing
  sources over"). It is a setting of `REMOVE`, and does nothing without it, so
  that a removal and its handover can't be separated
  * It is a stored image's hash, or its first 6 or more characters. It is looked
    up for each image removed, so may name one stored earlier in the manifest
  * It is checked before anything is changed. If it isn't a hash, matches no
    image or several, or is the image to remove, that image is kept, unchanged,
    and is `NOTREMOVED` ([REQ-08](#req-08))
  * In a manifest it applies to every removal after it, until changed or cleared
    (`SOURCESTO=`). It can't be set in a configuration file
  * Only sources are given. Tags, the name and pairs go with the image
  * `MOVE` ([REQ-14](#req-14)) ignores it, as its sources go with the copy
  * Running it again changes nothing: a removed hash is `NOHASH`, and a URL handed
    over now identifies the kept image, which is `NOTREMOVED`
  * It changes the two sources files under the run's lock ([REQ-12](#req-12)). If
    they can't be written, the image is gone, but its lines stay under its old
    hash rather than being lost; this is `STOREFAIL`, with a warning naming both
    hashes
  * In git, a clone that adds a source to an image that another removes with
    `SOURCESTO` is left with that line under the removed hash, which `CHECK`
    reports
  * An older SIL ignores the line with a warning, and so forgets the sources of
    the images it removes
* A tag folder left empty by `UNTAG` or `REMOVE` is removed, as are parents left
  empty, except a folder that a `LINK` points to. A date tag's day left empty is
  removed and the chain of days relinked around it
* An image's tag links are found by the file they point to, whatever they are
  named, and links to tag folders likewise, from a list that is checked against
  the tags folder at each use ([REQ-22](#req-22))
* A `SEEALSO` link, `See also - <tag>` in a tag's folder, only points the way to
  a related tag. It is not an alias: nothing counts or filters through it, and
  it keeps no folder from being removed. A folder holding nothing but such links
  counts as empty, and the links to a removed folder are removed with it. They
  may form loops, and follow their target through a `REMAP`. `CHECK` reports
  one whose target is gone, and `REBUILD` removes it
* `LINK` asks before moving images out of a source tag. The question is asked at
  the terminal, even within a manifest, and SIL waits for the answer. With no
  terminal at all, SIL halts without changing anything. With `HEADLESS`, it
  isn't asked: the `LINK` is left undone as `NEEDSANSWER`, and a manifest's
  error log lists its line to retry
* `REMAP` moves files out of a source tag without asking, as removing that tag
  is its purpose. Remaps are kept in `RemappedTags.txt` in the library, which
  can be edited directly. Every run reads it and acts on any changes
* `TAGRENAME` (alias `RENAMETAG`) renames a tag once, eg to fix a misspelling.
  It is carried out at its line, as `REMAP` is, and can't be set in `sil.conf`
  * On a tag folder it does to the library what `REMAP` does: links to it, and
    to tags below it, are pointed at the target; its contents, subfolders
    included, move into the target, created if needed and merged if it exists;
    and the source folder is removed. Unlike `REMAP`, nothing is written to
    `RemappedTags.txt`, so the source can be used as a tag again afterwards
  * Refused as `REMAP` is: a target that is the source or inside it, reserved
    tags, `@` and `|`. A remapped target is followed, as `LINK` follows it
  * On a `LINK` alias, the link is renamed: it moves to the target's path,
    pointing to the same tag folder, and nothing else moves. Refused if the
    target already exists, as a tag, alias or see-also link
  * On a `SEEALSO` link, given by its path, the target is its new name, after
    the prefix: `Reaction/Confused/See also - Concerned -> Worried` gives
    `Reaction/Confused/See also - Worried`. The link stays in its folder,
    pointing where it did; refused if that name is taken
    * A link given its own name keeps it when its target is renamed or
      remapped. Only one with the automatic name for its old target (the last
      level, or the whole path joined by ` - `) is renamed for the new one
    * Renaming it back to the automatic name makes it automatic again
  * Tags match case-insensitively, so a tag shows the case of the folder first
    made. A target that differs from the source only in case moves nothing:
    each folder or alias on the path is given the target's case, links into a
    renamed folder are remade, automatic see-also names follow, and a note
    says so. Any other target keeps the case of existing folders, and makes
    missing ones in the case given
  * A source that doesn't exist, or a target identical to it, gets a note and
    nothing is done; neither is an error
  * As with `REMAP`, `CHECK` doesn't report it and a manifest's error log
    doesn't list it
* `LINK='SOURCE -> !TARGET'` removes the alias `SOURCE` if it is a link to
  `TARGET`, as `SEEALSO`'s `!` does. Nothing moves, as the files were always in
  `TARGET`, and a parent folder left empty is removed. If `SOURCE` isn't an
  alias of `TARGET`, a note says so and nothing is done
* A local file identifies a stored audio file if it has the same ID
  ([AUD-02](#aud-02)), even if retagged. Removing audio removes the same
  things as an image, apart from the fingerprint index line it doesn't have,
  and also its `images/.gitignore` line ([REQ-10](#req-10-audio))

<a id="req-12"></a>
# REQ-12 One run at a time

Library files are updated by reading them, changing a copy and replacing the
original, so two runs at once would silently undo each other's changes

* A run locks each library it uses, from when it chooses the library until it
  exits. This covers every action, including `CHECK`, whose results would
  otherwise include false alarms. `--help` needs no library, so no lock
* A run that finds its library locked halts at once rather than waiting, with an
  error naming the process holding the lock: its PID, machine, start time and
  command line
  * A refused manifest leaves any existing logs beside it untouched
    ([REQ-08](#req-08)), as they may belong to the run holding the lock
  * If a manifest moves to a locked library, the run halts there, with any
    earlier manifests on its command line already finished
  * A `COPY` or `MOVE` library ([REQ-14](#req-14)) that is locked doesn't halt
    the run: the block's hashes fail as `NOLIBRARY`, and the manifest goes on
* The lock is held by the operating system (`flock`), and ends with the process
  however it stops, including `kill -9` or a power failure. A leftover lock file
  means nothing, so there are no stale locks to detect
  * A killed run's child programs (eg `ffmpeg`) hold the lock until they exit
  * On NFS, the lock also keeps out other machines if the mount supports locks.
    If a machine holding one never returns, the server may keep it. The error
    then shows how to delete the lock file, which is safe only once nothing is
    using the library
* The lock file, `.tmp/library.lock`, and the note of who holds it,
  `.tmp/library.owner`, are excluded from git with the rest of `.tmp`
  ([REQ-10](#req-10)). Each clone of a library has its own lock
* The first run to lock a library removes temporary files (`sil.*`) in its
  `.tmp` folder, as holding the lock proves no other run is using them
* Stored images are copied to `.tmp` in full, then moved into place, so an
  interrupted run can't leave part of an image under its final name

<a id="req-13"></a>
# REQ-13 File permissions

* The `SHARED` parameter decides who can read what SIL creates in a library:
  * Off, the default: the owner only (files `600`, folders `700`)
  * On: everyone (files `644`, folders `755`)
* The setting comes from `~/.sil.conf`, the library's `sil.conf` or the command
  line. Manifests can't set it (ignored with a warning), or leave it in their
  failure logs ([REQ-08](#req-08)), as it applies to a whole library
* Stored images and library records get these permissions whatever those of the
  file they came from
* Manifest logs follow the setting too, wherever the manifest is
* `REBUILD` applies the setting to everything already in the library, including
  `.git`, keeping execute permission where it exists (eg git hooks). `CHECK`
  does not report differences, as a library works whichever is set

<a id="req-14"></a>
# REQ-14 Copying and moving images between libraries

Images can be copied (`COPY`) or moved (`MOVE`) from one library to another,
from a manifest. See [parameters.md](./parameters.md) for both

* A `COPY` or `MOVE` line names the source and target libraries, and the hashes
  on the lines after it are the images. Only hashes are accepted, as they name a
  stored image exactly; the first 6 or more characters serve if no other image
  in the source starts with them ([REQ-03](#req-03))
* Both libraries must already exist; neither is created. Both are locked
  ([REQ-12](#req-12)) for the rest of the run
* In the target, each image is handled as a newly added one ([REQ-05](#req-05),
  [REQ-07](#req-07)), with the target's settings: shrunk, matched by
  fingerprint, and not stored again if a duplicate is there
* The copy takes the original's user tags (not its date tag), recorded sources
  (with any local paths, [REQ-05](#req-05)) and name ([REQ-16](#req-16)), and is dated the day it is copied. A duplicate
  already in the target gains them, keeping its own date, and its own name if it
  has one. A `NAME` in the block names the next copy instead
* A copy newly stored in the target is given the target's automatic tags
  ([TAG-07](#tag-07)), after the original's user tags, and if the original has
  no name, the target's automatic name ([REQ-17](#req-17)). A duplicate already
  there is given neither. A copy stored though its fingerprint matched is also
  given the target's `DUPETAG`, as are the target's images it matched
  ([REQ-05](#req-05)), and they are recorded as pairs in the target
* The original's own pairs ([REQ-20](#req-20)) aren't copied, as the target may
  not have the other image. A move removes them with the original
* A move removes the original only once everything about its copy succeeded, so
  an image is never lost between libraries
* [WEB-27](#web-27): WebSIL offers the reserved tags `SILCOPY` and `SILMOVE` to
  queue blocks. It can't know the target library, so writes a placeholder that
  SIL refuses until it is replaced

## Audio

* Audio IDs are accepted as hashes are. In the target, audio is matched by
  ID, not by fingerprint ([AUD-02](#aud-02)), and its name goes with it as an
  image's does

<a id="req-15"></a>
# REQ-15 Exporting as GIF

Any stored image can be exported as an animated GIF (`MAKEGIF`), to help tools
and frameworks that can't show AVIF or other video formats. See
[parameters.md](./parameters.md) for `MAKEGIF` and `GIFFOLDER`, and
[videoCompatibility.md](./videoCompatibility.md) for which tools need it

* The image is named by its hash, or the first characters of it. No match, or
  several, is an error, and nothing is exported
* The export is written to `GIFFOLDER` (default `gifexport/` in the library),
  named as the image's tag links are ([REQ-16](#req-16)): its name, numbered if
  shared, or its full hash if it has none. A folder in the library is kept out
  of git ([REQ-10](#req-10))
* A GIF is copied; anything else is converted, keeping its frame times
* Success reports the file (and, for a named image, its hash), its file size
  against the source's (eg `8.7x the file size of AVIF`), and the fingerprint
  bits that differ from the source. A poor match is warned of but never
  rejected, as exports are used and then discarded
* The library itself is not changed
* `MAKEGIF` of an audio ID is refused: there is nothing to show
* [WEB-27](#web-27): WebSIL offers the reserved tag `SILMAKEGIF` to queue
  exports

<a id="req-16"></a>
# REQ-16 Image names

Images can be given a name of the user's choosing, so that tags are browsable by
name rather than by hash

* Stored files are unchanged, named by their hash ([REQ-05](#req-05)). Only tag
  links, in every tag including `Date` and `Untagged`, take the name, with the
  stored file's suffix, eg `tags/Animal/Duck in a Tuxedo.png`
* Names are kept in `images/names.txt`, a plain text file. Lines starting with
  `#` are comments; every other line is:
  * `<hash> <name>`
* An image with no name has no line, and its links keep its hash name
* Names never include a suffix. They may contain only letters (as in tags,
  [TAG-03](#tag-03): ASCII plus the accented letters of Latin-1), digits, space
  and `_ - . , + = @ % ^`. Other characters are removed with a warning; these
  include every character a Linux, Mac or Windows file system refuses, and those
  awkward at a terminal (eg quotes, `$ & * ( ) ~ ! ;`)
  * Any whitespace becomes a space, and runs of spaces become one; leading and
    trailing spaces, and leading `-` and `.`, are removed
  * Refused, with a warning: names Windows reserves for devices (`CON`, `PRN`,
    `AUX`, `NUL`, `COM1`-`COM9`, `LPT1`-`LPT9`, whatever follows a `.`), a name
    of 40 hex characters (it looks like a hash), and names over 200 bytes (an
    accented letter is two)
  * An image whose name is refused is still loaded, without that name. One too
    long, whether given or automatic ([REQ-17](#req-17)), is never cut short by
    SIL: in a manifest, it is listed with the image's hash in the `.err` file,
    to be shortened by the user ([REQ-08](#req-08))
* Several images may share a name. Their links are then numbered, eg `Duck~1`
  and `Duck~2`, by the order of their hashes. `~` can't appear in a name, so a
  number never clashes with another image's name
  * Names are shared whatever their case (`Duck` and `duck`), as Mac and Windows
    file systems ignore case
  * Numbers are kept wherever the links are, even in a tag with only one of the
    images
  * Naming or renaming an image renames the links of every image whose number
    changes, eg the last other `Duck` loses its number
* An image's name goes with it when `REBUILD` renames it ([REQ-09](#req-09)) or
  `KEEPLARGER` or `REFETCH` replaces it ([REQ-05](#req-05)), unless the new
  image already has a name. `REMOVE` removes it ([REQ-11](#req-11)). `COPY` and
  `MOVE` give it to the copy, unless the target already has the image with a
  name ([REQ-14](#req-14)). `MAKEGIF` names its export after it
  ([REQ-15](#req-15))
* Names are given with `NAME` (alias `RENAME`), or in a manifest a line in
  quotes; see [parameters.md](./parameters.md). Each applies to one image only,
  or to every file of a media folder, which has its own rules
  ([REQ-18](#req-18)). A name given with a hash, or for a new image, is applied
  as given; one brought by a URL or file that turns out to be an image already
  stored, with a different name, is applied only if the user agrees, in a review
  at the end of the run ([REQ-23](#req-23)). With `HEADLESS`, it isn't asked:
  the image keeps its name, as a `NEEDSANSWER` failure ([REQ-08](#req-08))
* Names given by hash on consecutive lines of a manifest, as WebSIL writes them
  ([WEB-29](#web-29)), are recorded together: one write of the names file, and
  one renaming of links. Giving many files one name would otherwise rename the
  links of all those before it each time. They are recorded before any line that
  does something else, and if the run halts or is interrupted
  * Each line says what its image is to be named, and a line then gives how many
    were recorded. An image named twice takes the last name
  * Comments and blank lines don't part them, nor does a hash that isn't stored.
    A hash with no name before it does, and with `REFETCH`, which may replace
    the image, each name is recorded at its line
* Git merges the file by union ([REQ-10](#req-10)). An image named on both sides
  then has two lines; the last counts, and `CHECK` reports it
* [WEB-29](#web-29): WebSIL shows names, numbers in another color, and queues
  `NAME=` lines, from the full window view's info line and the right-click menu
* Files can also be named automatically from their fields ([REQ-17](#req-17))
* Audio is named by default, from its title ([AUD-03](#aud-03)). Images and
  audio share one set of names: numbering (`~N`) and case-insensitive matching
  run across both. A link takes its stored file's suffix, eg `Joy~2.mp3`
* Names are converted to Unicode NFC before they are cleaned, as tags are
  ([TAG-03](#tag-03))
* Latin-1 letters are kept as they are, as tags allow: `Binärpilot` stays
  `Binärpilot` in names and tags. Case is matched across them (`BINÄRPILOT` is
  `binärpilot`). Letters outside Latin-1 are still removed

<a id="req-17"></a>
# REQ-17 Automatic names

A library can name every file it loads from the file's fields
([TAG-04](#tag-04)), as [TAG-07](#tag-07) tags them, without a `NAME` on each
load: `AUTOTITLE=@BaseName`

* Three parameters, each holding one name in REQ-16's format
  ([REQ-16](#req-16)), with fields, literal text and `|` fallbacks as TAG-04
  describes
  * `AUTOTITLE`: for every kind of file. Default: empty
  * `AUDIOAUTOTITLE`: for audio files, in place of `AUTOTITLE`. Default:
    `@Title|@BaseName` ([AUD-03](#aud-03))
  * `IMAGEAUTOTITLE`: for images and video, in place of `AUTOTITLE`. Default:
    empty
* For each file, the one that applies is chosen as for TAG-07:
  `AUDIOAUTOTITLE` (for audio) or `IMAGEAUTOTITLE` (for images and video) if it
  isn't empty, else `AUTOTITLE`. If that is empty too, the file isn't named.
  `IMAGEAUTOTITLE=` clears a value, handing images back to `AUTOTITLE`
* As for TAG-07, they can be set at any level: configuration files (`sil.conf`,
  [REQ-02](#req-02)), the command line and manifests, and each replaces its
  earlier value
* The value is one name, not a list: `,` is literal text, as REQ-16 allows it
  in names, and there are no levels, so a literal fallback runs to the end of
  the value (`@BaseName|Untitled, live`)
* An automatic name is given when a file is first stored (`ADDED` or
  `SHRINK`), or `REFETCHED` without a name ([REQ-05](#req-05), "Refetching").
  Not to a `DUPE`, a hash URI (`FOUND`) or a file that has a name, whatever its
  fields, and nothing is asked
* A `NAME` given for the file in the same load is used instead, as REQ-16 says
* A `COPY` or `MOVE` ([REQ-14](#req-14)) gives the copy the original's name, as
  REQ-16 says. A copy newly stored in the target without a name is given the
  target's automatic name, from the target's settings, as it is given the
  target's automatic tags
* Fields are filled as for `TAG` ([TAG-04](#tag-04)):
  * A name holding a field SIL doesn't support for this kind of file isn't
    given, quietly, as for TAG-07. A fallback with a supported alternative is
    still used
  * A supported field the file lacks gives `Unknown <Field>`, with a note, eg
    `Unknown Base Name` for a URL ending in `/`. Such files are numbered
    `Unknown Base Name~1`, `Unknown Base Name~2` (REQ-16)
* The filled name is cleaned by REQ-16's rules, not by tag rules: `.`, `,`,
  `+` and the others REQ-16 allows are kept, and `/`, `~` and the rest are
  removed, eg "AC/DC" becomes "ACDC" and "Don't Stop Believin'" becomes "Dont
  Stop Believin". As the user didn't type the values, a change is a note, not a
  warning
* A filled name REQ-16 refuses (eg 40 hex characters, a device name, over 200
  bytes) leaves the file unnamed, with a note: its links keep its hash. In a
  manifest, one too long is listed in the `.err` file ([REQ-08](#req-08)). It
  isn't a failure, so doesn't change the exit status
* Names are numbered library-wide as REQ-16 says, eg `Intro~1`, `Intro~2`; the
  user can rename with `NAME`
* **Refused values halt SIL**, as for TAG-07: a field SIL doesn't support for
  any kind of file, `@` or `|` out of place, or literal text alone that is
  empty once cleaned or that REQ-16 refuses (eg `AUTOTITLE=CON`). The message
  names the parameter, its value and where it was set, with TAG-04's guidance.
  Literal text REQ-16 would change (eg `Live!` to `Live`) is warned about once,
  when the parameter is read
* In the `.err` file, the automatic name parameters are written with the others
  in effect ([REQ-08](#req-08)), so a retry uses the same rules, a cleared
  default with no value (`AUDIOAUTOTITLE=`), as for TAG-07

<a id="req-18"></a>
# REQ-18 Media folders

`FILEFOLDER` loads every supported file in a folder and the folders below it,
each as if its path had been given:
`sil TAG=Wallpaper 'FILEFOLDER=~/Pictures/Sunsets'`

* `IMAGEFOLDER` and `VIDEOFOLDER` do the same for one kind of file. The kind is
  decided by content, never by suffix:

  | Parameter     | Loads                                                  |
  | ------------- | ------------------------------------------------------ |
  | `FILEFOLDER`  | Every supported file: images, animations, videos, audio |
  | `IMAGEFOLDER` | Still images                                           |
  | `VIDEOFOLDER` | Whatever moves: videos, and images of several frames (GIF, WebP, AVIF), as `SHRINKVID` and `MAXVIDEDGE` have it |

* The value is a local folder. A relative path is relative to the current
  folder, or in a manifest to the manifest's folder ([REQ-06](#req-06)). A
  missing folder is `NOFILE`; one that can't be read, or isn't a folder, is
  `UNREADABLE` ([REQ-08](#req-08))
* Each is a one-time action, so can't be set in configuration files. On the
  command line, one of each can be given, and they are loaded before any URIs.
  In a manifest each is carried out at its line, as many as needed
* The settings in effect (`TAG`, `SHRINK`, `REFETCH`, `KEEPLARGER` ...) apply to
  every file in the folder
* `REMOVE` and `UNTAG` can't be used with a folder: it is refused (below), so
  that one line can't remove or untag many files
* The source files are only read, never changed or moved

## What a folder load takes

* Files are loaded in the order of their paths (`sort -V`, so `2` comes before
  `10`), the same on every run. Each file's progress shows its place, eg
  `(12/340)`
* Skipped without a note: hidden files and folders (names starting `.`, eg
  `.thumbnails`, macOS's `._` copies)
* A link to a file is loaded as the file. A link to a folder isn't followed, as
  it may lead back to a folder above it; one note counts them. The folder given
  may itself be a link
* A SIL library below the folder is skipped, with a note naming it. A folder that
  is itself a library, or is one of the folders SIL keeps in one (`images`,
  `tags` ...), is refused: `COPY` is for that ([REQ-14](#req-14)). Any other
  folder inside a library, eg `incoming/`, can be loaded
* Files of no use to the load are ignored, not failures. One note counts them by
  suffix, saying why: not media, a format SIL doesn't support (eg SVG), or, for
  `IMAGEFOLDER` and `VIDEOFOLDER`, another kind
* A media file that is damaged (`BADIMAGE`), or any file that can't be read
  (`UNREADABLE`), is a failure, and the load goes on. So is a folder below that
  can't be read
* A `.txt` file is never run as a manifest
* Files are compared with the library as any other is, so with each other too:
  similar photos (eg a burst) may be within `THRESHOLD`, and then only the first
  is stored and the rest are `DUPE`. With `KEEPLARGER` the one with most pixels
  is kept. The documentation suggests a higher `THRESHOLD` for such folders
* Audio is loaded as single files are, not as an album: no cover or CD mark is
  added ([AUD-04](#aud-04)). After the load, one warning counts the tracks added
  that will be shared through git, having neither a CD mark nor a store marker
  ([REQ-10](#req-10-audio)), and suggests `ALBUMFOLDER` for ripped CDs

## Naming

* A `NAME` given for a folder, or in a manifest a quoted line before it, names
  every file loaded from it, numbered as any shared name is
  ([REQ-16](#req-16)): `Sunset wallpaper~1`, `Sunset wallpaper~2`. It applies to
  that folder only
* On the command line, `NAME` applies to the folders given, and not to any URI
  given with them, with a warning
* New files, and files already stored without a name, are given the folder's
  name without a question. A file already stored under a different name is a
  conflict: it keeps its name for now, and the change joins the review at the end
  of the run ([REQ-23](#req-23)). With `HEADLESS` it is a `NEEDSANSWER` failure,
  as for a single file ([REQ-16](#req-16))
* An empty `NAME=` leaves new files without an automatic name
  ([REQ-17](#req-17)). It removes no names
* With no `NAME`, files are given automatic names as usual
* The names are recorded, and links renamed, once at the end of the folder:
  numbers follow the order of the hashes, so naming one file at a time would
  rename the links of all the others each time. If the run halts or is
  interrupted, the files loaded so far are named first. If even that is
  prevented, loading the folder again names those left without

## Refusals, failures and retries

* A refused folder is `FOLDERFAIL` ([REQ-08](#req-08)), and nothing in it is
  loaded: given with `REMOVE` or `UNTAG`, a SIL library, or holding nothing the
  parameter loads. The message says which, and what to do instead
* In a manifest's load report, each file has its own row with its full path; a
  refused folder has one row
* In its error log, each failed file is written by its full path, with the
  folder's `NAME` before it, so a retry reads only the files that failed. A
  refused folder is written as its own line, set apart with the message as
  comments, as `NOTALBUM` is. A folder below that can't be read is written as
  the same parameter with that folder
* A path holding a line break can't be a manifest line: the file is loaded, but
  if it fails, it is only named in a comment
* WebSIL's record of the last command has only the folder's name, not its path
  ([WEB-01](#web-01))

## Preview

* `PREVIEW` lists what the folders given with it would load, and changes
  nothing: `sil PREVIEW 'FILEFOLDER=~/Pictures'`
* The files' full paths go to STDOUT, one per line in load order, as they are
  the result asked for. So `sil PREVIEW 'FILEFOLDER=~/Pictures' > list.txt`
  makes a manifest that can be edited, then run
* The list has only what a manifest can load. A file or folder that can't be read
  is a warning instead, and the exit status is 1, as for the load. So is a path
  that can't be a manifest line (it holds a line break, or ends in a space), but
  with no effect on the exit status, as the folder's load would take it
* The notes a load would give, then the number of files and their total file size
  for each kind (still images, animations and videos, audio), go to STDERR
* It needs no library, and neither creates, locks nor changes one. So it doesn't
  say which files are already stored
* It is only for these three parameters, and manifests (below). Given with a URI
  or any other action, SIL halts before doing anything, so a run with `PREVIEW`
  on the command line never changes a library. Configuration files can't set it
* Folders and manifests can be given together, as in a load: the folders are
  listed first, then each manifest is previewed. STDOUT has only the folders'
  files, as each manifest's preview is a file of its own
* Settings (`TAG`, `SHRINK`, `LIBRARY` ...) are allowed, so that `PREVIEW` can be
  added to the command it is a preview of. They have no effect on the list, and
  are carried into a manifest's preview
* A `NAME` is allowed likewise, with a note that it isn't in the list: it can't
  be, as a `NAME` line names only the next file, and the list has only paths
* A folder that would be refused, or isn't found, is reported as for a load

## Preview of a manifest

`PREVIEW` in a manifest means "look before acting": SIL does nothing from that
line on, and writes what it would have done as a new manifest, to be reviewed,
edited and run

* For `foo.txt` the preview is `foo.txt.preview`, in the same folder, so relative
  paths still work. The suffix stops it being run by accident, as `.err` does
  ([REQ-08](#req-08)). It replaces any earlier one, once complete
* The message naming it (`Preview: foo.txt.preview`) has its path in green
* Lines above `PREVIEW` are carried out as usual, and aren't in the preview
* `sil PREVIEW foo.txt` previews the whole manifest, as if `PREVIEW` were its
  first line, for each manifest given. It neither creates, locks nor changes a
  library, and leaves the manifest's logs as they are. `LIBRARY` is written to
  the preview only if given on the command line, as a full path: otherwise
  running the preview finds the library as running the manifest would. A `NAME`
  given with manifests only is ignored with a warning, as in a run, and the exit
  status is 1
* A `PREVIEW` line is for its own manifest only: others on the command line run
* If the preview can't be written, that is a failure, and still nothing from
  `PREVIEW` on is carried out

The preview holds, in order:

* A comment header: the manifest, the date, how to run it, and that a title above
  a file already stored under another name is asked about at the end of the run,
  as it is for the folder ([REQ-23](#req-23)). With `HEADLESS` the old name is
  kept without asking, and the file listed in the error log
* The settings in effect at `PREVIEW`, so that running the preview gives what the
  rest of the manifest would have: `LIBRARY` first, if one is in use, then those
  set by the command line or the lines above. Values from configuration files
  aren't written, as they apply again when it is run. A `NAME` or `ALBUMART`
  still waiting for its image or folder is kept for it
* Every line below `PREVIEW` as it is written, comments and blank lines too, but
  for media folders (below) and:
  * Further `PREVIEW` lines, which are left out, or the preview couldn't be run
  * A `LIBRARY` line that the manifest would have ignored, as URIs came before it
    above `PREVIEW`. It is made a comment, or files would go to another library
  * Lines after `STOPSIL`, which are copied with nothing expanded
  * An empty value (eg `SHRINK=`) restoring one given on the command line. That
    value is written after it, as in the preview it is a setting like any other

Each `FILEFOLDER`, `IMAGEFOLDER` or `VIDEOFOLDER` line becomes a block:

* A comment with the line itself and the number of files, then the files in load
  order, one per line. Paths start `~/` if the folder's did, and are otherwise
  full paths
* A `NAME` or quoted line for the folder is written above each file instead of
  once, as in a manifest it names only the next file
* Last, as comments, the files found but not loaded, by reason:

  ```
  ## Ignored during IMAGEFOLDER processing (not still images):
  # ~/My Vacation/ferris wheel.mov
  # ~/My Vacation/music/oktoberfest.mp3
  ```

  Likewise files that aren't media, formats not supported, files and folders
  that can't be read, paths that can't be a manifest line, SIL libraries, and
  links to folders. Hidden files aren't listed, as a load has no note of them
* A folder that would be refused, or isn't found, keeps its line, and any `NAME`,
  after a comment saying why. This matters most with `REMOVE` or `UNTAG` in
  effect: the folder is refused, but a list of its files would remove or untag
  them. So those two are followed through the preview, as a run would

Messages give the preview's name, the number of files and total file size by
kind, as for a folder, and that nothing from `PREVIEW` on was carried out. The
exit status is 1 if a line above failed, a folder would be refused or isn't
found, or a file or folder can't be read. If nothing above `PREVIEW` was carried
out, logs from an earlier run ([REQ-08](#req-08)) are left as they are;
otherwise the report says where the rest went

<a id="req-19"></a>
# REQ-19 Auditing past duplicates

Before `DUPEPSNR` ([REQ-05](#req-05)), a file could be discarded as a duplicate
of an unrelated picture. `tools/auditDupes.sh <library>` finds local files and
URLs this may have happened to, and writes a manifest that loads them again

* A utility script beside SIL, not a parameter: it is for a one-time review. It
  uses SIL's own functions to compare pictures and find stored images
* It never changes the library. It writes only the manifest, in the current
  folder as `auditDupes.txt`, or at a path given as a second argument, which
  must end in `.txt` for SIL to run it. An existing file isn't overwritten. As
  it holds full local paths, only the owner can read it
* As locking a library writes to it, the library isn't locked. One in an older
  image layout is refused, as `REBUILD` must move its images first
* Every path in `images/localSources.txt` is compared with each image recording
  it. A path is a suspect if its PSNR is under `DUPEPSNR` (as SIL would use it
  for this library, [REQ-02](#req-02)) for all of them, and is listed under the
  image it is closest to. So a suspect loaded again, and now stored as itself,
  isn't listed by a later audit
  * If `DUPEPSNR` is off, the default is used, and set in the manifest, as the
    files would otherwise be discarded again
* URLs are listed without being compared, as the audit fetches nothing. Those of
  each image with two or more URLs are listed, as any of them may have been a
  wrong match. A URL recorded for more than one image isn't listed or counted, as
  its picture was already stored apart
* The manifest starts with comments saying what it is and how to use it, then
  `LIBRARY=` as an absolute path. Local suspects follow, grouped by the image
  they were matched to, least alike first. The URLs come after all of them, also
  grouped by image
  * Before each group, comments give the stored image's hash, name and path
  * Before each local suspect, a comment gives its PSNR and the fingerprint bits
    differing
  * Before the URLs, the manifest sets `REFETCH=1`, as a recorded URL is
    otherwise a `DUPE` without being fetched, and `REFETCHPSNR=99`, so that a true
    copy isn't used to replace the stored image: it stays a `DUPE` (or `UPGRADED`,
    with `KEEPLARGER`), and another picture is stored as new. A URL that
    serves exactly the stored picture is `REFETCHED`, with the library's current
    settings; the manifest's comments say so
  * A suspect is a plain line, so the manifest can be run once reviewed. Lines
    not wanted are deleted or commented out
* Listed as comments, as they can't be judged: paths whose file is gone, or
  can't be read or compared, and how many images have a single URL beside local
  files, whose URL isn't listed. So is a suspect whose path ends in a space,
  which a manifest can't hold
* Audio is skipped, as it is matched by ID ([AUD-02](#aud-02))
* The stored image keeps the wrong source and any tags the discarded file gave
  it, which SIL can't tell apart from its own. The manifest's header says so
* It exits with 0 whether or not suspects are found, and 1 if the library can't
  be read or the manifest can't be written. With no local suspects or URLs to
  list, no manifest is written

<a id="req-20"></a>
# REQ-20 Finding duplicates

`FINDDUPES` searches the stored images for ones that show the same picture, eg
those stored before `DUPEPSNR` or under a stricter `THRESHOLD`, and crops, which
a load doesn't look for. It only advises: it tags and reports what it finds, and
never removes, replaces or merges an image

## What is searched

* `FINDDUPES=ALL` (any case) compares every stored image with every other
* `FINDDUPES=<image>` compares one image with all the others. It is either:
  * A stored image's hash, or its first characters ([REQ-03](#req-03))
  * A local file. One identical to a stored image is taken as that image. Any
    other is only compared: it is not loaded, and nothing of it is kept. A file
    named `ALL` is given as `./ALL`
* It is an action, carried out at its line in a manifest, so files loaded above
  it are searched too. On the command line, it comes before any URIs. It can't be
  set in a configuration file
* A URL is refused, saying to load it, which checks it for duplicates, or to
  download it first. A hash matching no image or several, a missing or
  unreadable file, and a file that isn't an image or video are errors, as for
  `MAKEGIF` ([REQ-15](#req-15)), and nothing is searched
* Animations and videos are compared by the frame their fingerprint uses
  ([REQ-05](#req-05)), so can match a still image. Audio is left out, as it is
  matched by ID ([AUD-02](#aud-02)); an audio ID or file is refused

## How images are compared

`DUPEBY` chooses the metric. It can be set in configuration files

| `DUPEBY` | A pair is found when | Score |
| -------- | -------------------- | ----- |
| `PSNR` (default) | Fingerprints match at `THRESHOLD`, and the pictures' PSNR is at least `DUPEPSNR`: what makes a file a `DUPE` on loading | PSNR in dB. Identical pictures, and any over 100, score 100 |
| `FINGERPRINT` | Fingerprints match at `THRESHOLD`. Fast, but finds unrelated pictures too | Percent of the 256 bits that are the same |
| `CROP` | One picture is a crop of the other, or both show part of the same one, and the shared part scores at least `CROPSCORE` ([REQ-21](#req-21)) | Percent correlation of the shared part |

* Higher is closer for each, but scores of different metrics can't be compared
* Fingerprints are read from the index ([REQ-05](#req-05)). An image missing from
  it is left out, with a warning giving `REBUILD` as the fix. If it is the one
  searched for, nothing is searched
* `DUPEPSNR=0` turns off the check on loading, but `DUPEBY=PSNR` would then be
  `FINGERPRINT`, so the search uses the default, with a note
* A pair already recorded with a PSNR isn't compared again, as stored files don't
  change
* An image that can't be read is left out with a warning, and the search goes on

## Pairs

* Each pair found is recorded in `images/dupePairs.txt`, a plain text file. Lines
  starting with `#` are comments; every other line is:
  * `<hash> <hash> <metric> <score>`, eg `0a4d... f1d2... PSNR 34.2`
  * The lower hash comes first, and scores have one decimal place. Lines are kept
    sorted (C locale), so changes and merges stay small under git
    ([REQ-10](#req-10))
  * A pair has at most one line for each metric. If there are more, eg after a
    git merge, the highest score counts, and the rest are dropped the next time
    SIL rewrites the file
  * A malformed line is ignored, but kept for the user to correct until `REBUILD`
    drops it
* Three things record pairs: a search; a load that stores a file despite a
  similar fingerprint ([REQ-05](#req-05), "Confirming a match"); and a `COPY` or
  `MOVE` that does so, in the target ([REQ-14](#req-14)). The last two are
  recorded as `FINGERPRINT`, as that is all that matched
* A pair follows its images: it is removed with either ([REQ-11](#req-11)), and
  given the new hash when `REBUILD`, `KEEPLARGER` or `REFETCH` changes one. It
  keeps its score, which may then be slightly out. If both hashes become the
  same, it is dropped
* The file is made when a pair is first recorded, and can be deleted, or lines in
  it, to forget pairs. A later search then finds, and tags, them as new

## Tagging and review

* Both images of each new pair are given `DUPETAG` ([REQ-05](#req-05)), beside
  their own tags, keeping their dates. Empty (`DUPETAG=`), none is given, and the
  pairs are still recorded and reported
* **Untagging is the review.** A pair already recorded, by any metric, is reported
  but not tagged again, so an image the user has looked at and untagged stays
  untagged. An image reviewed before is tagged again if it is in a new pair
* `@Field`s in `DUPETAG` are filled once for each cluster (below), from its image
  with the most pixels, so images to compare share a folder
* Comparing with a file that isn't stored tags every match each time, with fields
  filled from that file, as there is no pair to record
* Images are tagged before their pair is recorded. So a search that is
  interrupted is finished by running it again, and never leaves a pair recorded
  that wasn't tagged. Nor is a pair recorded if either image couldn't be tagged

## Clusters and the report

* Pairs are gathered into *clusters*: pairs sharing an image are in the same one,
  without limit. With A and B a pair, and B and X, the cluster is A, B and X,
  though A and X may not be alike
* The report has the clusters of the pairs this search found, new or not, best
  score first:
  * For each image, the one with the most pixels first: its hash, name if it has
    one, dimensions and file size
  * For each pair, its score, the fingerprint bits that differ, and whether it is
    new
* It ends with the number of pairs, how many are new, the clusters, and the
  images tagged. Finding none is said plainly, and isn't a failure
* A cluster of more than 10 images is likely to be a chain of unrelated pictures,
  as a loose minimum makes: `FINGERPRINT` at 90% made one of 131 from 7,000
  images. A warning gives its number of images, the setting to raise
  (`THRESHOLD`, `DUPEPSNR` or `CROPSCORE`), and how to forget its pairs
* Progress is shown, as a search can take minutes ([UI-01](#ui-01)). Up to four
  pairs of pictures are compared at once, fewer with fewer cores, to limit memory
* The exit status is 0 whether or not pairs are found, and 1 if an image couldn't
  be compared, tagged or recorded

## Concurrent use

* A search holds the library's lock throughout ([REQ-12](#req-12)), so other runs
  are refused until it ends
* Two clones may each record pairs. Git keeps both sides' lines
  ([REQ-10](#req-10)). A pair one clone recorded with an image the other removed
  is reported by `CHECK` and dropped by `REBUILD`; WebSIL ignores it
* An older SIL works with the library, but doesn't know the file: its `CHECK`
  reports `dupePairs.txt` as unexpected, and its `REMOVE` or `REBUILD` leaves
  pairs with hashes no longer stored, which a newer `REBUILD` drops

<a id="req-21"></a>
# REQ-21 Matching crops

A crop has another fingerprint: of images cropped to 90% of each side, about one
in six still matched at 90% similarity, and to 80%, one in 25. `DUPEBY=CROP`
([REQ-20](#req-20)) instead looks for small details the pictures share, in the
same arrangement, then compares the part they have in common

## The comparison

* Two images are a pair if enough distinctive details match, one fits over the
  other by moving and resizing alone, and the shared part, once aligned, has a
  correlation of at least `CROPSCORE` percent
* `CROPSCORE` is a percentage, 90 by default, and can be set in configuration
  files. In a trial on 7,000 memes, 59 pairs scored 90 or more. In 45 of them the
  user removed an image as a copy, and 9 of those scored under 95
* Whole copies are found too, whatever their dimensions, format or compression
* Images made from one template, eg a meme with other captions, are different
  images that a collector wants to keep. Many score under the default, so aren't
  found, but those whose captions cover little of the shared part are. They are
  dismissed after a look ([WEB-51](#web-51)). A lower `CROPSCORE` includes more
* Crops keeping 80% or more of each side are nearly always found, and those of 70%
  nine times in ten. At 50% it is about seven in ten, and at 35% four in ten (measured with
  `CROPSCORE=95%`; a lower one finds no fewer)
* Not found: mirrored copies, those turned by more than about 3 degrees, and
  pictures with little detail (eg plain shapes, or a few words on a blank
  background)
* Of many copies of one picture, `ALL` may not find every pair, but finds enough
  for them to share a cluster. A search for one image finds all of its matches
* It is never used on loading, only by a search

## OpenCV

* It needs Python with OpenCV (`python3-opencv`), which is optional. Without it,
  a `CROP` search halts before doing anything, giving the command to install it,
  and `DUPEBY=PSNR` as the choice that doesn't need it. Nothing else in SIL asks
  for it, even with `DUPEBY=CROP` in a configuration file
* Every format SIL stores is compared, including those OpenCV can't read (eg
  AVIF), as SIL gives it each picture in one it can, as a small copy
* It runs at low priority, on at most half the cores and no more than four, so that
  the machine stays usable
* It uses only modules installed for all users, so nothing in the user's own
  folders is run

## The crop index

* The details of each image are slow to find, so are kept for later searches in
  `cropIndex/`, at the top of the library. Expect about 20 KB an image, eg 140 MB
  for 7,000
* It is kept apart from the rest of the library. Only a `CROP` search reads or
  writes it, and nothing is lost by deleting it: the next one makes it again
* Every `CROP` search tells the user of it: its path, what it is for, its size on
  disk, and that it may be deleted when no search is running
* It holds a `README.txt` saying the same, for anyone who finds the folder, and a
  `.gitignore` that keeps all of it out of git, in new and older libraries alike
* Entries are by full hash. A search adds the images it lacks and drops those no
  longer stored, so an image's details outlast `REMOVE` until the next `CROP`
  search. It holds no pictures, only details as numbers
* It records the method and settings it was made with. One made by another
  version, or that is damaged, is made again
* A search that is interrupted keeps the details found so far, but for the last
  few hundred images, and never leaves a damaged index
* A search with a file that isn't stored adds nothing about that file
* It follows `SHARED` ([REQ-13](#req-13)) as other library files do

<a id="req-22"></a>
# REQ-22 Tag link list

Finding an image's tags means finding its links. In a library of 20000 links on a
network drive, reading them all takes about 25 seconds, and most operations would
need to. So SIL keeps a list of them: `.tmp/tagLinks.list`, holding each tag folder,
the links in it and where they point

* The tags folder is always the truth, and the list only a copy. Deleting it is
  always safe: it is made again when next needed
* The list is never trusted as it stands. At every use, each folder is asked for
  its inode and change time, which the file system updates whenever something in
  the folder is added, removed or renamed. A folder that differs from the list is
  read again. So changes made by hand, by git, by another machine or by an older
  SIL are noticed without any of them having to update the list
  * Asking costs one request per folder rather than one or more per link. With
    many folders, four processes ask at once, as nearly all the time is waiting
  * A folder changed within 2 seconds of being read isn't trusted next time, as a
    second change in the same tick of a coarse clock would leave the same time.
    The time is taken from the library's own file system, not this machine
* Nothing else that changes tags has to update the list, so new code can't forget
* The list is under the run's lock ([REQ-12](#req-12)). It is written in full
  beside the old one, then moved into place, and has an end mark; one that is
  damaged, or from another version, is made again. It is saved only once enough
  has changed to be worth it, as an old list is as safe as a new one. If it can't
  be saved, SIL works without it
* It is out of git with the rest of `.tmp` ([REQ-10](#req-10)). A list copied with
  a library to a new place doesn't match its folders, so is made again. An older
  SIL ignores it
* Known limit: a network drive's client may give a folder's old time for up to a
  minute after another machine changed it, as it may give old folder contents
  with no list at all. A run then may miss a link just made elsewhere. The list is
  corrected at the next use, and what the run missed shows in `CHECK`: an image
  removed leaves a broken link, and one renamed a link with the wrong name
* `CHECK` and `REBUILD` don't rely on the list. `CHECK` reads every link itself, and
  reports a list that differs. `REBUILD` deletes the list before it starts, then
  repairs the links as they are on disk ([REQ-09](#req-09))
* `REMOVE`, `TAG`, `UNTAG`, `NAME`, `COPY`, `MOVE` and `REFETCH` never search the
  whole of `tags/` or `images/` by other means. A test checks this

<a id="req-23"></a>
# REQ-23 Reviewing name changes

A name brought by a URL or file for an image already stored under a different
name ([REQ-16](#req-16), [REQ-18](#req-18)) needs the user's agreement. Loads
don't stop to ask: the questions are kept, and asked together at the end

## Collecting

* When a conflict is found, the image keeps its name, a message says that the
  new one is to be reviewed, and the load goes on. The file's outcome, tags and
  logs are as they would be without the `NAME`
* No question is kept for a name given by hash, the name the image already has, or
  an image with no name. An empty `NAME`, which asks to remove the name, is kept
  for a single file, but not for a folder, where it removes none
* The same name asked for twice for one image is one question. Different names for
  one image are a question each, in the order they came
* `LINK` still asks when it is reached ([REQ-11](#req-11)), as what follows may
  depend on the answer

## Surviving an interruption

* Each question is saved in the library as it is found, before the load goes on,
  in `.tmp/namesToReview.tsv`: a line with the image's full hash, the new name
  (maybe empty) and where it was given, separated by tabs. It is flushed to disk,
  so Ctrl-C, a halt or a power failure loses none already found
* A line cut short by a power failure is ignored, with a warning
* A run that ends with questions unasked says how many are saved, and that the
  next run at a terminal will ask them
* The next run to use the library at a terminal, whatever it does, says at its
  start how many are waiting, and asks them in its own review, before its own
* A question leaves the file only once answered, and if approved, once the new
  name is recorded. So a power failure during the review can ask again, but
  never loses an answer unnoticed
* The file is out of git with the rest of `.tmp` ([REQ-10](#req-10)), so each
  clone has its own. It is read and written under the run's lock
  ([REQ-12](#req-12)), which the run keeps while it waits for answers. An older
  SIL ignores the file and leaves it for a newer one

## The review

* It comes after everything given has been loaded, and before the web page is
  built by a `BUILDWEB` on the command line ([WEB-01](#web-01)), so the page has
  the new names. With several libraries in one run, each is reviewed in turn,
  with its path shown
* It starts with, where `13` is the number of questions:

  ```
  13 file name requests conflict with existing file names. Review each below to
  approve (Y) or reject (N) each name update. (A) will approve all following updates.
  ```

  With one question, it is:

  ```
  1 file name request conflicts with an existing file name. Review it below to
  approve (Y) or reject (N) the name update. (A) will approve all following updates.
  ```

* Then each is asked in turn, the answer being typed on the line below it:

  ```
    6f272217313d [Y/N/A]
    From: Big Dog
      To: Chonky Dog
  ```

* If the new name is empty, the last line is `To: (no name; remove existing name)`
* `Y` approves the change and `N` rejects it, in either case of letter. `A`
  approves this one and all those after it, without asking again. Anything else
  asks the same question again
* `From` is the name as it is then, including changes approved just before. A
  question is settled without asking, with a note, if the image now has that name,
  or is no longer in the library. If the image no longer has a name, it is given
  the new one
* An image replaced meanwhile (`KEEPLARGER`, `REFETCH`, `REBUILD`) takes its
  questions with it, to its new hash. `REMOVE` and `MOVE` drop them
* Approved names are recorded together, as one write of the names file and one
  renaming of links, when the review ends, however it ends
* Ctrl-C, or the end of input (Ctrl-D), stops the review: what was answered stands,
  and the rest stay saved
* A rejected change isn't a failure, and isn't asked again unless a later load
  brings it

## With no one to ask

* With `HEADLESS`, a conflict is a `NEEDSANSWER` failure ([REQ-08](#req-08)), not
  saved for review, as the error log has it. Questions saved by earlier runs are
  left as they are, with a note of how many
* With no terminal and no `HEADLESS`, the questions are saved for the next run at a
  terminal, with a warning, rather than halting the load. That alone isn't a
  failure

<a id="tag-01"></a>
# TAG-01 Tagging

Tags are the core of SIL. Core image storage is not conducive for browsing, as
images are named after their hash and stored in a directory structure meant to
manage file system usage but not be friendly to humans.

Tagging requirements are broken out in the `TAG` section of
[parameters.md](parameters.md)

<a id="tag-02"></a>
# TAG-02 Date tags

Every image is tagged with the day it was first added to the library, making the
library browsable by date

* `Date` is a reserved top-level tag, at `tags/Date`. Users can't apply it
  (`TAG=Date/...` is ignored with a warning, in any case)
* When an image is first stored (`ADDED` or `SHRINK`, [REQ-08](#req-08)), it is
  linked into `tags/Date/YYYY/YYYY-MM-DD/` for the current local date, with
  folders created as needed. A `DUPE` gets no new date tag
  * Unless it has none, as the run that stored it failed before dating it.
    Retrying finds it as a `DUPE`, and dates it that day; with no other tags, it
    is also tagged `Untagged` ([TAG-03](#tag-03)). So too for a `REFETCHED` file
* Each day folder links to its neighbouring days, for browsing:
  * `previous-YYYY-MM-DD` - links to the most recent earlier day folder
  * `next-YYYY-MM-DD` - links to the next later day folder
  * Neighbours are found across years, eg `2026-01-02` links back to
    `2025-12-30`
  * The links are named after their target day, so if two clones of a library
    each add a day, a git merge keeps both links rather than conflicting.
    `CHECK` reports the extra link and `REBUILD` remakes the chain
* A new day is normally the latest, but one earlier than an existing day (eg
  from a clock change, or a merge) is inserted between its neighbours

<a id="tag-03"></a>
# TAG-03 Untagged images and tag names

Every image can be found through `tags`, even one never given a tag

* `Untagged` is a reserved top-level tag, at `tags/Untagged`. An image is linked
  there exactly when it has no tags other than its date tag ([TAG-02](#tag-02))
  * A new image (`ADDED` or `SHRINK`) given no tags is tagged `Untagged`, and
    reported like any other tag (`Tagged: Untagged`). So is a `REFETCHED` file
    left with none. A `DUPE` is left as it is
  * Giving an image any tag removes its `Untagged` tag
  * `UNTAG` removing an image's last tag, or `UNTAG=*` removing them all, tags
    it `Untagged`
  * Users can't apply or remove `Untagged` (`TAG=Untagged`, `UNTAG=Untagged`),
    or use it in a `LINK` or `REMAP`; it is ignored with a warning, and
    processing continues
  * `CHECK` reports images with no tags that aren't `Untagged` (eg added before
    [TAG-03](#tag-03)), and images that are `Untagged` with other tags too.
    `REBUILD` fixes both
* Tag names may contain only letters, digits, space, `_` and `-`. Letters are
  ASCII plus the accented letters of Latin-1; other Unicode is not supported for
  now. Other characters are removed with a warning. Whitespace is tidied as in
  names ([REQ-16](#req-16)): none leading or trailing, and no runs of it, as
  `Big  red  thing` and `Big red thing` would otherwise be two tags. See `TAG`
  in [parameters.md](parameters.md)
* `@` stays outside the characters a tag may hold, but isn't quietly removed
  from a typed tag: it starts a field ([TAG-04](#tag-04)), and an `@` anywhere
  else is refused as `BADTAGFIELD`. One inside a field's value is removed, as
  any other character is
* `|` likewise: it joins fields as fallbacks ([TAG-04](#tag-04)), and is
  refused as `BADTAGFIELD` anywhere else
* No level of a tag may start with `See also - `, case ignored, as that starts
  the names of `SEEALSO` links ([REQ-11](#req-11)). Such a tag is ignored with a
  warning
* Text is converted to Unicode NFC (composed form) before it is cleaned:
  tags, names ([REQ-16](#req-16)), field values ([TAG-04](#tag-04)) and literal
  text, whether typed, read from a file's metadata or taken from a file name. A
  Mac, and some taggers, write `ä` decomposed, as `a` and a combining mark. The
  cleaning keeps Latin-1 letters but removes the mark, so without NFC
  `Binärpilot` becomes `Binarpilot`, and a name or tag differs from the same one
  typed on Linux
  * NFC changes nothing visible, so it gives no warning or note
  * Done with perl's `Unicode::Normalize`, in Ubuntu's `perl` package, a
    dependency ([TECH-01](#tech-01)). Text that isn't valid UTF-8 is left as
    it is

<a id="tag-04"></a>
# TAG-04 Extracted tags

A tag level can be filled from the file being tagged, so a manifest can file
each one by eg where it came from without the user typing it:
`TAG=Sites/@DomainName`. This sets out the mechanism for all kinds of file; the
fields themselves are added by other requirements ([TAG-05](#tag-05),
[TAG-06](#tag-06)), one or a few at a time

* In a `TAG` value, `@` followed by a field name is a **field**: it is
  replaced by that field's value from the file being tagged
  * `TAG=@DomainName` tags by the domain alone, eg `example_com`
  * Literal levels and fields mix: `TAG=Sites/@DomainName` gives
    `Sites/example_com`
  * A level may combine fields and literal text: `TAG=Files/@DomainName -
    @BaseName` gives `Files/example_com - Cats`
  * A field name is the run of letters and digits after the `@`, so it ends at
    a space, `-`, `/` or anything else. The literal text around it is kept as
    written, then the whole level is tidied as any tag is
    ([TAG-03](#tag-03)): trimmed, runs of spaces made one
* **Fallback:** fields joined by `|` are alternatives, and the first with a
  value is used: `TAG=@BaseName|@DomainName` gives the base name if the source
  has one, else the domain name
  * `|` joins only the fields on either side of it: `@BaseName|@DomainName -
    x` is the base name or else the domain name, then ` - x`
  * A field has no value when the file lacks it, when it is empty once cleaned,
    when its reading function finds none, or when it isn't supported for this
    kind of file. The next one is then tried, without a note
  * The last alternative may be literal text, used when no field has a value:
    `@BaseName|Unnamed`. It runs to the end of the level (the next `/` or
    `,`), so a literal fallback ends its level. It is the user's own text, so it
    is cleaned as a typed tag is, with a warning for a change
    ([TAG-03](#tag-03)), and may hold no `@` or `|`
  * With no literal text and no value, the first field that applies to the
    file gives the placeholder, with a note: `Unknown Base Name`
  * Every alternative is checked, even after one has a value: a field
    unsupported for any kind of file anywhere in a fallback refuses the tag
  * `|` anywhere else is refused: `[!] 'Rock|Pop': '|' is a reserved character
    for field fallback`, and likewise `@BaseName|` or `|@BaseName`
  * On the command line, a value with `|` must be quoted, or the shell takes it
    as a pipe: `sil 'TAG=Files/@BaseName|Unnamed' cat.png`. A manifest needs
    no quotes
* A field is requested by its name without its spaces: `Base Name` is
  `@BaseName`. Names are matched without regard to case (`@BASENAME` is
  `@BaseName`), but SIL always uses the field's own spelling, spaces and all,
  eg in `Unknown Base Name`
* Values are put in once and never read again for fields: a file named
  `@PolarBear.png` is not looked up as the field `PolarBear`. Its `@` is
  removed as TAG-03 removes any character not allowed in a tag
* A value is cleaned as a typed tag is ([TAG-03](#tag-03)), but a `/`, `:` or
  `,` in it never makes a new level or a new tag: `AC/DC` is the level `ACDC`.
  As the user didn't type the value, a change is a note, not a warning, given
  once for each file
* A field SIL supports for this kind of file, but which the file lacks (or
  which is empty, or empty once cleaned), gives `Unknown <Field>`, eg `Unknown
  Domain Name` for a local file, with a note
* An `@` anywhere but at the start of a field is refused: `[!] 'Mr@Frog': '@'
  is a reserved character for extracted tags`. A field starts after anything
  but a letter or digit: `Files/@BaseName` and `@DomainName - @BaseName` are
  fields; `Mr@Frog` and `@` alone are not
* If a field holds several values, the first is used. This may be revisited
* A field SIL supports for other kinds of file, but not this one, is left out
  of that file's tags with a note. Its other tags are applied, and it isn't a
  failure
* A field SIL doesn't support for any kind of file is refused, with the fields
  it does support for this file and those the file holds, eg:

  ```
  [42] ~/Pictures/Star Boogie.png
    [!] [BADTAGFIELD] Tag 'Music/@Producer' not applied: unrecognized
        @Producer tag field.
        Tag fields related to this file:
        * Base Name: Star Boogie
        * Folder Name: Pictures
        * Domain Name: none (a local file)
  ```

  * Supported fields are shown with their values, then `Supported fields not
    in this file`, then `Unsupported fields in this file`: metadata names the
    file holds that no field reads, by name only, as their values may be
    personal (eg a store's purchase record). Names in the ignore list (below)
    are not listed
  * If the name given is one of a supported field's source names, the
    message suggests that field, eg `Did you mean @Artist?` for `@TPE1`
* Fields are checked for each file, even where the fault doesn't depend on the
  file (eg `Mr@Frog`), so the error log lists every file affected
* A refused tag is a failure, `BADTAGFIELD` ([REQ-08](#req-08)): the file is
  still stored and given its other tags, but not the refused one, and takes a
  `NAME` given for it. In a manifest it goes in the error log with the
  guidance above as comments, so a corrected copy can be re-run. Processing
  continues
* With no refusals, tags are applied and reported as any tag is
  ([TAG-01](#tag-01)), with the values in place: `Tagged: Sites/example_com`
* A field is read from the stored file, so a `DUPE`, or a hash URI (`FOUND`),
  is tagged from the copy already in the library. A manifest of hashes can
  then tag files already stored
* `UNTAG` takes fields too, read the same way: `UNTAG=Sites/@DomainName`.
  `LINK` and `REMAP` don't; an `@` or `|` in them is refused
* **The field list**, `src/tagFields.tsv` in SIL (not in the library), is a
  plain text file of three tab-separated columns. Lines starting with `#` are
  comments
  * Context: the kinds of file the row applies to, one or more of `Image`,
    `Video` and `Audio`, separated by commas
  * Field: the field's name as SIL spells it in tags: letters, digits and
    single spaces, starting with a letter (eg `Artist`, `Production Year`).
    Users write it after `@` without its spaces. No two fields may be the
    same once spaces are removed, whatever their case
  * Sources: the names the field is found under in files, separated by
    commas, in order of preference: the first one the file holds is used, eg
    `Audio\tArtist\tartist,TPE1,author` (`\t` a tab)
  * A field may have several rows, for different contexts. No context repeats
    for one field
  * All names are matched without regard to case. Within one context, a
    source name belongs to one field at most, so a file's field can never
    mean two things. A test refuses a list that breaks this
* **The ignore list**, `src/tagFieldsIgnored.tsv` in SIL, holds source names
  SIL has seen and chosen not to use, so they aren't listed as unsupported in
  the guidance for a refused field. It only affects that message: no field is
  read from it. It is laid out as the field list but without the Field
  column: Context, then Sources, tab-separated, with `#` comments
  * A name ending in `*` is a prefix: it ignores every name starting with the
    rest, eg `id3v2_priv.*`. `*` is allowed nowhere else, and only in the
    ignore list, never in the field list
  * Within one context, a name may not be both in the ignore list and a
    field's source, nor a field's source start with an ignored prefix. A test
    refuses lists that break this
* Reading a field: each kind of file has one function that reads all its
  metadata names and values once. Values then come from the field list. Images
  and video have no metadata fields yet, so nothing is read from them
  * Audio ([AUD-01](#aud-01), told by its stored suffix): ffprobe `-of
    compact`, reading the file's tags and its audio streams' tags, never a
    cover picture's stream (eg its `comment=Cover (front)`). The file's own
    tags come first, so where both hold a name, the file's value is used. A
    `PRIV` frame's NUL bytes come out as the text `\x00`, never as NUL bytes
  * Values may hold line breaks and NUL bytes, so the reading function reads an
    output format that escapes them, and a line in a value is never taken for a
    new name. The escapes are decoded; a line break or tab becomes a space, so
    a title `Line one⏎Line two` gives the name `Line one Line two`. Names keep
    the file's spelling
  * A field that needs more (eg a year from a full date) has its own function,
    named in the requirement that adds it

<a id="tag-05"></a>
# TAG-05 Audio tag fields

The first fields for extracted tags ([TAG-04](#tag-04)) read from a file's
metadata, for audio files: `TAG=Music/@Artist/@Album` files a song by its
artist and album

* Eleven fields, in the context `Audio`:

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
  | Source | `@Source` |

* **Artist** is the track artist (MP3 `TPE1`, Vorbis `ARTIST`): on a
  compilation each song goes under its own performer. Joint credits
  ("Eurythmics, Annie Lennox, Dave Stewart") are kept as one value; aliases
  are a later requirement
* **Album Artist** is the artist of the whole album (MP3 `TPE2`), eg
  "VARIOUS ARTISTS" on a compilation. Many files lack it: `@AlbumArtist|@Artist`
  ([TAG-04](#tag-04)) keeps an album together under one name where it can
* **Album** is used as it is, edition and all: "Greatest Hits (2024
  Remaster)" stays apart from "Greatest Hits"
* **Track** and **Disc** are numbers, without the album's total
  * Read by `audioNumber` (in `src/audio.sh`): a value starting with digits
    gives that number, without leading zeros, eg `3` from `3/12` or `03`.
    Anything else (eg a vinyl side's `A1`) has no value, with a note (`[i]
    Track 'A1' isn't a number`), so it is `Unknown Track` or `Unknown Disc`
    unless a fallback gives another
  * A track is given at least two digits (`03`, `12`, `104`), so tag folders
    sort in album order in a file manager, as Amazon's file names do. A disc
    is not (`1`, `2`): few sets reach ten
  * Both are meant to be combined with other fields, eg `@Disc-@Track
    @Title` gives `2-07 Summer of 69`. On its own, a level of `01`, `02` from
    every album means little
* **Title** gives an audio file its name by default ([AUD-03](#aud-03)), but
  is never replaced by the source's file name: a file with no title tag is
  `Unknown Title`. `@Title|@BaseName`
  ([TAG-06](#tag-06)) gives the file name instead
* **Genre** is used as the file gives it, a store's category in purchases
  ("Rock", "Dance & DJ"). ffprobe shows an MP3's ID3v1 genre number (`(17)`)
  by its name (`Rock`), so SIL needs no map. Several genres in one value
  ("Rock; Pop") are kept as one, cleaned to `Rock Pop`
* **Composer** is used as it is. Amazon gives one name even for songs with
  several writers
* **Published Year** is the year of this edition, from the file's date. It may
  be a reissue's (Boston's 1976 debut says 2014), not the first release's. The
  date may be a time of upload rather than of release (the Free Music Archive
  gives `2017-02-10T15:08:16`); its year is still the Published Year
* **Original Year** is the year of the first release, where the file records
  it (mostly files tagged by MusicBrainz Picard). `@OriginalYear|@PublishedYear`
  gives the best year the file has. With neither, the placeholder would be the
  first field's, `Unknown Original Year` ([TAG-04](#tag-04)), so the default
  automatic tag ([TAG-07](#tag-07)) ends with the literal `|Unknown Year`
* Both years are read by `audioYear` (in `src/audio.sh`): a value starting
  with four digits gives those digits, eg `1989` from `1989-10-10` or iTunes'
  `2014-01-01T08:00:00Z`. Anything else has no value, with a note (`[i]
  Published Year 'circa' isn't a year`)
* **Source** is the file's digital source: the online store it came from, or
  later the physical medium (a CD rip). It isn't where it was loaded from,
  which is [TAG-06](#tag-06)'s `@BaseName` and `@DomainName`. It is read by
  `audioStore` (in `src/audio.sh`) from store markers, kept as a growing
  list, and is the first the file's tags hold:

  | Source | Marker |
  |---|---|
  | `Amazon` | an ID3 `PRIV` frame owned by `www.amazon.com`, or a comment starting `Amazon.com Song ID` |
  | `Bandcamp` | a comment holding a `bandcamp.com` address |
  | `Free Music Archive` | a comment holding `freemusicarchive.org` |
  | `CD` | a media tag (`TMED` in ID3, `MEDIA` elsewhere) starting `CD`, any case (`CD`, `CD-R`), as `ALBUMFOLDER` ([AUD-04](#aud-04)) and rippers write it |

  * Other media values (`Vinyl`, `Digital Media`) give no value for now, and
    the list grows as for markers. Store markers come first, so a Bandcamp
    download tagged `Digital Media` by Picard is still `Bandcamp`

  * The same markers tell commercial audio ([REQ-10](#req-10)): Amazon's,
    Bandcamp's and a CD's are, the Free Music Archive's isn't
  * Markers are checked by their presence only: their values (Amazon's
    holds a transaction ID) are never shown
  * It has no metadata name, so it isn't in the field list
    (`src/tagFields.tsv`), which can't use it. A file with no marker has no
    value, giving `Unknown Source` with a note ([TAG-04](#tag-04)), eg in
    the default automatic tag `Source/@Source` ([TAG-07](#tag-07))
* Each field is read from the file's tags and its audio stream's tags
  ([TAG-04](#tag-04): Ogg keeps tags on the stream). When both hold a value,
  the file's is used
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
    FLAC, M4A and WebM alike (ffmpeg 6.1 renames `TPE1`, `TPE2`, `TPOS`,
    Vorbis `TRACKNUMBER`, `ALBUMARTIST` and `DISCNUMBER`, MP4 `©ART` and so
    on). The raw names after it are there for a reader that doesn't rename
    them, and so that `@TPE1` suggests `@Artist` ([TAG-04](#tag-04))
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
    purchase record, whose value must never be shown ([REQ-10](#req-10)), and
    Windows Media Player's `PeakValue` and `AverageLevel`
  * `TDAT` is ignored, and is never a source for a year. In ID3v2.4 ffprobe
    may show a full timestamp under it, a copy of `date`. In ID3v2.3 it is the
    day and month as `DDMM`, four digits that `audioYear` would read as a year
    (`1002`)
* Seen in files and deliberately not fields: `copyright` (`TCOP`, free form,
  often empty in purchases, though Free Music Archive files keep their licence
  there), `comment` (a store URL or Amazon's Song ID), `performer` (`TPE3`),
  `TSRC` (ISRC), MusicBrainz IDs, sort names (`ARTISTSORT`, `ALBUMARTISTSORT`)
  and `DISCID`. They are not ignored either, so they are listed as unsupported
  fields in the guidance for a refused field, by name only
* Tests: [TECH-02](#tech-02), "Audio"

<a id="tag-06"></a>
# TAG-06 Source tag fields

Fields filled from where the file came from rather than from its metadata, so
a manifest can file downloads by site, or files by their names:
`TAG=Sites/@DomainName`

* Three fields, for every kind of file: `@BaseName`, `@FolderName` (alias
  `@DirName`) and `@DomainName`. They work as metadata fields do
  ([TAG-04](#tag-04)): they mix with literal text and other fields, fall back
  with `|`, and give `Unknown Base Name`, `Unknown Folder Name` or `Unknown
  Domain Name`, with a note, when the source doesn't give a value
* **Base Name** is the source's file name, without its folders or suffix
  * A local file: `~/My Pictures/You're Crazy Dude.png` gives `Youre Crazy
    Dude`
  * A URL: the last part of its path, after the query (`?...`) and fragment
    (`#...`) are removed, and `%` escapes decoded, with `+` read as a space:
    `https://example.com/img/You%27re+Crazy+Dude.png?w=600` gives `Youre
    Crazy Dude`. A path that ends in `/`, or has no last part, has no base
    name
  * The name is cleaned as a name is ([REQ-16](#req-16)), and then as any
    field's value ([TAG-04](#tag-04)). A name REQ-16 refuses (eg 40 hex
    characters) has no base name. One only too long has none for a tag, but
    is kept for an automatic name, which is then too long and listed
    ([REQ-17](#req-17)) rather than `Unknown Base Name`. `+` in a URL is always a space, so `C++
    Notes.png` gives `C Notes`
* **Folder Name** is the name of the folder holding a local file, eg to tag a
  folder load by subfolder ([REQ-18](#req-18)): `TAG=Trips/@FolderName` tags
  `~/Photos/Rome/a.jpg` as `Trips/Rome`
  * Only that folder's name, never the path above it. A relative path is made
    absolute first, so `sil a.jpg` gives the current folder's name
  * It is cleaned as Base Name is. A URL, or a file directly in `/`, has none
  * For a stored file, it comes from the full path recorded for that source in
    `images/localSources.txt` ([REQ-05](#req-05)). With no path recorded (eg in
    a clone) it has none. If several recorded paths have that source's file
    name, the newest is used
  * Full paths are kept out of git, but a tag is shared as any other is, so a
    folder name is shared only when the user asks for it as a tag or name
  * `@DirName` is the same field by another name, so its placeholder is also
    `Unknown Folder Name`
* **Domain Name** is the URL's host name, lower case, without a leading
  `www.`, a port, or any user name or password before `@` (never used: it may
  hold a password). Its dots become `_`, as tags don't allow `.`
  ([TAG-03](#tag-03)): `https://media.example.com/blah/q63afaf.jpg` gives
  `media_example_com`, and `https://www.example.com:8080/a.jpg` gives
  `example_com`. A local file has no domain name
* The source is the one given in this load: the local file or URL a `DUPE`
  arrived from, not the stored file's first source. For a hash URI with
  `REFETCH`, it is the source the file was fetched from. For any other hash
  URI, which isn't a source, and for a copy ([REQ-14](#req-14)), it is the file's most
  recent line in `images/sources.txt` ([REQ-05](#req-05)). A local file is
  recorded there as `file:<name>`, which still gives a base name
* `CLEANUNDERSCORE` turns underscores into spaces in names taken from file
  names, folders and URLs: `@BaseName` and `@FolderName`, wherever they are used
  (`TAG`, automatic tags and names). `https://example.com/img/You%27re_Crazy_Dude.png`
  then gives `Youre Crazy Dude`. Underscores the user types (in `TAG`, `NAME` or
  literal text) and those in metadata are kept
* `@Source` ([TAG-05](#tag-05)), despite its name, is not one of these: it
  is an audio file's digital source (a store), read from its metadata
* Audio with no title tag is named after its base name by default
  ([AUD-03](#aud-03)), `AUDIOAUTOTITLE=@Title|@BaseName`
* `Base Name`, `Folder Name`, `Dir Name` and `Domain Name` are SIL's own: the
  field list (`src/tagFields.tsv`) can't use them, and a test refuses a list
  that does. The guidance for a refused field ([TAG-04](#tag-04)) lists them
  with the file's values, eg `* Base Name: Star Boogie`

<a id="tag-07"></a>
# TAG-07 Automatic tags

Tags a library applies to every file it loads, filled from the file's fields
([TAG-04](#tag-04)), so files are filed without a `TAG` on each load:
`AUTOTAG=Sites/@DomainName`

* Three parameters, each holding tags in `TAG`'s format: several tags
  separated by commas, with fields, literal text and `|` fallbacks as TAG-04
  describes
  * `AUTOTAG`: for every kind of file. Default: empty
  * `AUDIOAUTOTAG`: for audio files, in place of `AUTOTAG`. Default:
    `Audio/@Artist/@Album,Audio/Year/@OriginalYear|@PublishedYear|Unknown Year,Source/@Source`
    ([TAG-05](#tag-05)), eg `Audio/Pat Benatar/Get Nervous`,
    `Audio/Year/1982` and `Source/Amazon`
  * `IMAGEAUTOTAG`: for images and video, in place of `AUTOTAG`. Default:
    empty
* For each file, the one that applies is `AUDIOAUTOTAG` (for audio) or
  `IMAGEAUTOTAG` (for images and video) if it isn't empty, else `AUTOTAG`. If
  that is empty too, nothing is added. `IMAGEAUTOTAG=` clears a value, handing
  images back to `AUTOTAG`. So with the defaults, `AUTOTAG=People/@BaseName`
  reaches only images and video: audio has its own default, and
  `AUDIOAUTOTAG=` clears it, handing audio back to `AUTOTAG`
* Unlike `TAG`, they can be set in configuration files (`sil.conf`,
  [REQ-02](#req-02)), as they are rules for a library rather than for one file.
  They can also be set on the command line and in manifests, and each, like any
  parameter, replaces its earlier value
* Automatic tags are applied when a file is first stored (`ADDED` or
  `SHRINK`), alongside any `TAG`, and when it is `REFETCHED`, beside the tags it
  has ([REQ-05](#req-05), "Refetching"). Any other file already in the library
  gets none: not a `DUPE` or a hash URI (`FOUND`). Files stored before a
  rule was set are tagged by `REFETCH`, or explicitly, with the same value as a
  `TAG` in a manifest of their hashes ([TAG-04](#tag-04))
* A `COPY` or `MOVE` ([REQ-14](#req-14)) is first storage in the target: a copy
  newly stored there gets the target's automatic tags, from the target's
  settings, as it is shrunk by them. A duplicate already in the target gets
  none
* They are reported as `TAG`'s are ([TAG-01](#tag-01)), and are tags like any
  other: a file with only automatic tags isn't `Untagged` ([TAG-03](#tag-03))
* Fields are filled as for `TAG` ([TAG-04](#tag-04)), `Unknown <Field>`
  placeholders included
  * One exception: a tag holding a field SIL doesn't support for this kind of
    file is left out quietly, without TAG-04's note, as it could never have a
    value for that file. A fallback with a supported alternative is still used
* **Refused values halt SIL.** Faults that don't depend on the file are found
  when the parameter is read, before any file it would apply to: a field SIL
  doesn't support for any kind of file, `@` or `|` out of place, a reserved
  tag (`Date`, `Untagged`), or a level left empty. As the rule would refuse the
  same tag on every file that follows, SIL halts there, as for an invalid
  parameter value, rather than give each file `BADTAGFIELD` (as TAG-04 does
  for `TAG`)
  * The message names the parameter and its value, then gives TAG-04's
    guidance, without a file's own fields:

    ```
    [!] AUTOTAG 'Sites/@Domian': unrecognized @Domian tag field
        Supported fields: Base Name, Folder Name, Domain Name
        Set in: ~/Pictures/sil/sil.conf line 3
        SIL stopped: an automatic tag applies to every file that follows
    ```

  * In a manifest, the logs are written with the results so far, and say
    that the rest of the manifest didn't run ([REQ-08](#req-08)). The `.err`
    file also holds the message as comments
  * Characters the tag rules quietly remove or rename in literal text (eg
    `Fun!` to `Fun`, [TAG-03](#tag-03)) are warned about once, when the
    parameter is read, not for each file
* In the `.err` file, the automatic tag parameters are written with the others
  in effect ([REQ-08](#req-08)), so a retry uses the same rules. A default
  that was cleared is written with no value (`AUDIOAUTOTAG=`), so the retry
  doesn't bring it back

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
  only when SIL is asked to change it (`ALBUMFOLDER` adds art and a CD mark,
  [AUD-04](#aud-04)), and never a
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
    out the first frame if it is a `Xing`, `Info` or `VBRI` header (it holds
    the encoder's summary, not audio). Computed by SIL itself (`head`, `tail`,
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
    downloaded again and identified by ID, as any new file is. If the stored
    file with that ID records the URL as a source, it is replaced as below; so
    too for a local file whose full path it records. Otherwise the file is
    `ADDED` or a `DUPE`
  * `REFETCH` of an audio ID fetches it again from its recorded sources, URL
    or local path, chosen as for images; with neither it is `NOSOURCE`
  * A stored track with the CD mark ([AUD-04](#aud-04)) keeps it, and its art.
    One without it is given the mark only by `ALBUMFOLDER`
  * A fetched file with the same ID that is identical to the stored file is
    `REFETCHED`, saying that it is the same as before, and nothing is replaced.
    One with the same ID but different bytes
    (e.g. new tags or art) replaces the stored file, which keeps its ID,
    name, tags and date: `REFETCHED`. The replaced file is kept in
    `replacedWithHigherRes/` and logged in `ReplacedImages.tsv`, as for
    images
  * Either way, automatic tags are added beside its own, filled from the file as
    now stored, and it is given an automatic name if it has none
    ([REQ-05](#req-05), "Refetching")
  * With `REFETCH` of an ID, a fetched file with a different ID is `NOMATCH`, and nothing changes: without
    fingerprints SIL can't tell a better copy of the same recording from
    different audio. Once fingerprints exist
    ([audioFingerprinting.md](audioFingerprinting.md)), a close match could
    replace it instead

<a id="aud-03"></a>
# AUD-03 Audio names

A newly stored audio file is named after its title, so its tag links read as
the song rather than the ID

* Audio is named by automatic names ([REQ-17](#req-17)), whose default for
  audio, `AUDIOAUTOTITLE=@Title|@BaseName`, gives its title
  ([TAG-05](#tag-05)), or else its source's file name ([TAG-06](#tag-06)), eg
  `tags/Driving/Shadows of the Night.ogg`. A `NAME` given for the file is used
  instead. `AUDIOAUTOTITLE=` clears the default, handing audio back to
  `AUTOTITLE`; with that empty too, audio links keep the ID as their name
* Images and audio share one set of names ([REQ-16](#req-16)): a `Joy.jpg` and
  a `Joy.mp3` become `Joy~1` and `Joy~2`. Several in one tag folder
  (`Joy~1.ogg`, `Joy~2.ogg`), or many `Intro~N`, are accepted; the user can
  rename, eg `NAME=The Last Stand - Intro`

<a id="aud-04"></a>
# AUD-04 Album folders

`ALBUMFOLDER` loads the folder of one ripped CD: each track is loaded as a
file is, given the folder's cover as art and marked as a CD rip, so it is
filed as `Source/CD` and kept out of git:
`sil 'ALBUMFOLDER=~/Rips/Pat Benatar - Get Nervous/'`

* The value is a local folder. A relative path is relative to the current
  folder, or in a manifest to the manifest's folder ([REQ-06](#req-06)), as for
  any local file. A missing folder is `NOFILE`, one that can't be read
  `UNREADABLE` ([REQ-08](#req-08))
* It is a one-time action, so can't be set in configuration files. On the
  command line, one `ALBUMFOLDER` can be given, and it is loaded before any
  URIs. In a manifest it is carried out at its line, and a manifest may have
  several, one per album
* Only for a ripped CD's folder. Anything else is refused as a whole, before
  any track is loaded (`NOTALBUM`, below), so a folder of photos, scans or
  mixed downloads is never loaded by accident. Other folders are loaded as
  ordinary files

## What the folder holds

* **Tracks:** every file that is audio by its content ([AUD-01](#aud-01)),
  loaded in name order (`sort -V`, so `2` comes before `10`). A folder with
  no audio, in it or in its disc folders, is refused
* **Disc folders:** a subfolder named `CD`, `Disc` or `Disk`, then an optional
  space, `_` or `-`, then a number, in any case, eg `CD1`, `Disc 2`,
  `disk_3`, `CD 2 - Bonus`. Its tracks are loaded after the main folder's, in
  disc order. Only one level: folders inside a disc folder are ignored with a
  note
* **Other subfolders** (eg `Scans/`, `Artwork/`) are ignored, with one note
  naming them. Their images don't count against the art rule
* **Ignored files**, with one note naming them: the ripper's and player's
  files, by suffix (`.cue`, `.log`, `.nfo`, `.m3u`, `.m3u8`, `.pls`, `.txt`,
  `.accurip`, `.sfv`, `.md5`, `.ffp`, `.toc`, `.url`), Windows' `Thumbs.db`
  and `desktop.ini`, and anything else that is neither audio nor a still image
  by content (eg a video). Hidden files (names starting `.`, as macOS's `._`
  copies) are ignored without a note
* **Art:** the main folder and each disc folder may each hold no image, or one
  cover (Art, below). Anything else refuses the folder

## Art

* A folder's cover is its one still image, if its name (without the suffix,
  in any case) is `front`, `cover`, `folder`, `album`, starts `AlbumArt` (as
  Windows Media Player writes), or is the album's own name (its tracks'
  `@Album`, [TAG-05](#tag-05)), and its suffix is `.jpg`, `.jpeg` or `.png`.
  It must be a JPEG or PNG by content, and readable by ImageMagick
* The folder is refused if it holds two images or more, or one with another
  name (eg `back.jpg`, `cd.jpg`, `inlay.png`, `scan01.jpg`): SIL can't tell a
  cover from a scan of the back or the disc. Images in ignored subfolders
  aren't counted
* A disc folder's tracks are given its own cover, or else the main folder's.
  No cover in either: the tracks are loaded without art, with a note
* `ALBUMART=path` names the cover instead, for a folder the rule would refuse
  (eg a cover called `scan01.jpg`, or several scans beside it):
  * A relative path is inside the album folder (`ALBUMART=Scans/front.jpg`);
    an absolute path, or one starting `~/`, is used as is
  * It applies to the next `ALBUMFOLDER` only, then is cleared, so one album's
    art never reaches the next. It is the art for every disc, and the folders'
    own images are then neither counted nor used
  * It must be a JPEG or PNG, as above; if it is missing, or isn't one, the
    folder is refused
* The cover goes through the image `SHRINK` rules ([REQ-07](#req-07)) once per
  album, as if it were loaded as an image: the shrunk JPEG is used when SIL
  would have kept it (eg it saves at least `SHRINKMINSAVE`), otherwise the
  original. If the shrunk copy fails its PSNR check (`SHRINKFAIL` for an
  image), the original is used, with a warning. `FLATTEN` applies as for an
  image. With `SHRINK=0` the original is used
* The cover is not stored as an image of the library, nor fingerprinted: it
  lives only inside the tracks ([AUD-01](#aud-01))

## Each track

* Each track is loaded as a local file is ([AUD-01](#aud-01),
  [AUD-02](#aud-02)): its source recorded as `file:<name>`, its own outcome
  (`ADDED`, `DUPE`, `BADIMAGE` ...) reported and in the load report, `TAG`
  and the automatic tags and names applied ([TAG-07](#tag-07),
  [REQ-17](#req-17)). In a manifest, each track's progress starts with the
  `ALBUMFOLDER` line's number
* `NAME` can't be used: one name can't be every track's. With a `NAME` given
  for it (or, in a manifest, a quoted line before it), the folder is refused
* Before it is stored, a new track is copied to SIL's temporary folder, and
  the copy is changed. The source files are never changed
  * **Art** is added only to a track with none; a track's own art is never
    replaced. It is the front cover: a picture stream (`attached_pic`) in
    MP3 and FLAC, a `METADATA_BLOCK_PICTURE` comment in Ogg Vorbis and
    Opus. WebM (`.weba`) can't hold art: stored without it, with a note
  * **The CD mark:** a media tag saying `CD`, `TMED` in MP3 (ID3) and `MEDIA`
    in FLAC, Ogg, Opus and WebM, as rippers such as Picard write it. Not
    written if the track's media tag already starts `CD`. A
    media tag with another value (eg `Vinyl`) is kept, with a warning that the
    track won't be filed as a CD or kept out of git
  * The track's tags, store markers, copyright and licence notices, and an
    ID3v1 trailer are kept ([AUD-01](#aud-01)). ffmpeg can't do this: it
    drops MP3 frames it doesn't read (eg `UFID`, Picard's MusicBrainz
    recording ID, and `POPM`) and FLAC's `SEEKTABLE`, `CUESHEET` and
    `APPLICATION` blocks, and turns an Ogg track's cover into a picture
    stream its Ogg muxer can't write back. Each format is written instead by
    a tool that only adds: `mid3v2` (python3-mutagen) for MP3, `metaflac`
    (flac) for FLAC, `vorbiscomment` (vorbis-tools) for Ogg Vorbis,
    `opustags` for Opus. They are needed only for the formats a folder
    holds, and asked for before any track is loaded. `mid3v2` saves the
    tag as ID3v2.4, converting a v2.3 tag's frames (eg `TYER` and `TDAT`
    become `TDRC`). WebM and FLAC in Ogg take only the mark, written by
    ffmpeg, which keeps their tags (checked); FLAC in Ogg is given no art
  * The changed copy must read back with the mark, with any art it had or
    was given, and, for ffmpeg, with its other tags unchanged; otherwise it
    isn't stored (`STOREFAIL`)
  * The copy's ID must equal the source's ([AUD-02](#aud-02)); if it doesn't,
    the track isn't stored (`STOREFAIL`). Its `sha1sum` changes, as expected
  * A format SIL can't mark refuses the folder, as the tracks would be shared
    through git:
    * WAV can't hold the mark. Converting the tracks to FLAC keeps the audio
      exactly and is the usual way to keep a CD
    * M4A can hold it (Picard writes `----:com.apple.iTunes:MEDIA`, which
      ffprobe reads as `MEDIA`), but ffmpeg can't write it without harm: a
      plain remux drops the `MEDIA` tag, the other freeform tags (eg `ISRC`,
      MusicBrainz IDs) and the iTunes store atoms (`apID`, `ownr`, `purd`,
      `cnID`, `atID`); `-movflags use_metadata_tags` keeps `MEDIA` but turns
      every tag into QuickTime `mdta` keys that iTunes and car players don't
      read, and drops the cover (checked with ffmpeg 6.1, 2026-12-19). A
      track with no art would lose the same tags when art is added. To load
      M4A rips: tag them `MEDIA=CD` with a tagger such as Picard and load them
      as ordinary files, which files them under `Source/CD` and keeps them
      out of git; or convert ALAC tracks to FLAC
* A track already stored (`DUPE`) is left as it is, unless `REFETCH` replaces it
  (below): no art or mark is added to the stored file. If it has no mark, a
  warning says that it stays shared through git
* With the mark, the track is a CD rip: `@Source` gives `CD`, unless a store
  marker comes first ([TAG-05](#tag-05)), so the default automatic tags file
  it under `Source/CD` (the user retags any that weren't from a CD). And it is
  commercial, so listed in `images/.gitignore` ([REQ-10](#req-10)). Being in
  the file, the mark goes with it through `COPY`, `MOVE` and `REBUILD`, as
  store markers do
* `REFETCH` of a stored track with the mark reads the original, which has
  neither the mark nor art added when it was loaded. Before the two are
  compared, the fetched copy is given:
  * The mark, if it has no media tag. One with another value (eg `Vinyl`) is
    kept, with the warning above
  * The stored track's art, if it has none of its own, where its format can
    hold it

  So a refetch never leaves a CD rip shared through git, and an unchanged
  original changes nothing (`REFETCHED`, the same file as before). The copy is
  checked as when loaded, and needs the same tools; if the mark or art can't be
  added, the stored track is left as it was (`STOREFAIL`)
* `ALBUMFOLDER` with `REFETCH` goes further, as if each track were first stored
  ([REQ-05](#req-05), "Refetching"). A stored track that records the track's
  full path as a source is replaced by a copy given:
  * The mark, by the same rule, even if the stored track has none, eg as it was
    loaded as an ordinary file. It is then a CD rip: tagged `Source/CD` and
    listed in `images/.gitignore`. Only the fetched file's own media tag counts,
    not the stored track's
  * Art, if it has none of its own: the stored track's, or, if that has none
    either, the folder's cover. So art already stored is never replaced by the
    cover

  A stored track that doesn't record the path is a `DUPE`, as above, but the
  path is then recorded, so the next `REFETCH` replaces it
* `REFETCH` of a single track, by ID, URL or path, adds neither the mark nor art
  to a stored track without the mark: only `ALBUMFOLDER` says that it is from a
  CD

## Refused folders and retries

* A refused folder is `NOTALBUM` ([REQ-08](#req-08)): nothing in it is loaded.
  The message gives what was found, the rule and how to load it, eg:

  ```
  [!] [4] ALBUMFOLDER ~/Rips/Get Nervous/: NOTALBUM, 3 images (back.jpg, cd.jpg, front.jpg)
      ALBUMFOLDER takes the folder of one ripped CD: its tracks, and no image
      or one cover named front, cover, folder, album, AlbumArt* or the
      album's name (.jpg or .png). Other images may be scans of the back or
      the disc, so the folder wasn't loaded.
      To load it: keep only the cover, or name it with ALBUMART=front.jpg
      just before ALBUMFOLDER; or load the tracks as ordinary files
  ```

  The other reasons are no audio, a WAV or M4A track, `NAME` given, and an
  `ALBUMART` that is missing or not a JPEG or PNG
* In the manifest's error log ([REQ-08](#req-08)), a refused folder, or one
  with any failed track, is written as its `ALBUMFOLDER` line, after its
  `ALBUMART` if one was given, so a retry loads it with the same art and mark.
  Tracks already stored come back as `DUPE`
  * A refused folder is set apart, with the message above as comments before
    it, as for `SHRINKFAIL`
  * A folder with failed tracks lists them, with their reasons, as comments
    before it. It appears once, under its first failed track's reason
* In the load report, a refused folder is one `NOTALBUM` row with the folder's
  path; otherwise each track has its own row

<a id="web-01"></a>
# WEB-01 WebSIL web page

Each library can have a web page, WebSIL, for browsing it and queueing changes
to it in a web browser. `BUILDWEB` builds it (see
[parameters.md](parameters.md)). [WEB-03](#web-03) names the page's parts, as
the WEB requirements use them

* Entirely local: `WebSIL.html` at the top of the library, with everything it
  uses in `web/`. No server, network, or files outside the library. Plain
  JavaScript, with no libraries to vendor
* Works opened as a file in Tor Browser, which shows no CSS generated content
  there: everything the page shows is in its markup or drawn by its script
* The page loads its data with `<script src>`, as browsers refuse `fetch()` of
  `file://` URLs:
  * `web/imageData.js` - every stored file's hash (an audio file's ID),
    suffix, file size, date added, tag numbers and link name ([REQ-16](#req-16),
    eg `Duck~2`) if named, plus the tag folders, `LINK` aliases, `SEEALSO`
    links, `REMAP`s, the pairs of similar images ([WEB-49](#web-49)), and how
    many leading hash characters tell every image
    apart. Rebuilt only by `BUILDWEB`, as a large library takes a while
  * `web/silStamp.js` - when a run last changed the library, its command line
    with each local path cut to its last part ([REQ-05](#req-05)), and when the data was built. Written at exit by each run that changed what
    the page shows (images stored or removed, tags or tag links made or removed,
    pairs recorded)
    in a library that has a `web` folder, so eg a `COPY` source or a `CHECK`
    that finds nothing to fix leaves it alone
* The page rereads `web/silStamp.js` when its window regains focus. A notice
  under the toolbar then says if the library has changed since the data was
  built, giving the `BUILDWEB` command that updates it (and, on hover, the last
  run's command line), or that newer data is ready, with a Reload button
* If the data hasn't been built, can't be read, or the page fails to start, the
  grid is replaced by a message saying so, with the `BUILDWEB` command where it
  would help, and the toolbar is disabled
* A page can't change the library, so changes made on it are queued, and given
  to the user as a manifest to run with SIL ([WEB-23](#web-23))
* What the browser keeps, in its local storage, so a reload keeps it:
  * For each library: the queue ([WEB-23](#web-23)), the changes lost from it
    ([WEB-48](#web-48)), the recent tags ([WEB-25](#web-25)) and the pinned tags
    ([WEB-52](#web-52))
  * For every library alike: Tiles ([WEB-17](#web-17)), Layout
    ([WEB-18](#web-18)), Gather tags ([WEB-22](#web-22)), the theme ([WEB-11](#web-11)), the pixel ratio
    chosen with `P` ([WEB-08](#web-08)), and whether the full window view's tag
    tree is open ([WEB-46](#web-46))
  * Nothing else: filters, sort, the tag tree and the selection start afresh,
    unless the page's address holds them ([WEB-20](#web-20)), and the player
    opens at the bottom right and at full volume ([WEB-37](#web-37))
  * A browser that refuses local storage (eg some private windows) keeps
    nothing, and the page still works
  * Tabs open at once share all of it, as [WEB-48](#web-48) says

## Audio

* `BUILDWEB` puts audio files in `web/imageData.js`, and their metadata and
  art in `web/audioData.js` and `web/cache/` ([WEB-34](#web-34))
* The page shows them as tiles ([WEB-35](#web-35)) and in the full window view
  ([WEB-36](#web-36)), and plays them in a floating player
  ([WEB-37](#web-37)), one at a time or as a playlist ([WEB-38](#web-38)).
  The statistics count files, and say how many are audio ([WEB-10](#web-10))
* Data built without `web/audioData.js` (by an older SIL) still shows its audio
  files, by name, with no metadata or art

<a id="web-02"></a>
# WEB-02 WebSIL in git

* `web/` and `WebSIL.html` are derived, and kept out of git ([REQ-10](#req-10)),
  unless `GITWEB` is on. The setting is kept in `web/silStamp.js`, and applied
  to `.gitignore` by `BUILDWEB`

<a id="web-03"></a>
# WEB-03 Page layout and terms

## Terms

The WEB requirements name the page's parts as follows

* **Toolbar** - the bar floating at the top of the page, over the grid
* **Grid** - the files shown, as tiles, below the toolbar
* **Tile** - one file in the grid: an image, a video or an audio file
  ([WEB-35](#web-35))
* **Filter box** - the toolbar's box of tag filters ([WEB-19](#web-19)) and text
  filters ([WEB-47](#web-47))
* **Chip** - one tag or text filter in the filter box, or one tag in the
  selection bar or the info line, with a × that removes it; or one pinned tag
* **Settings drawer** - the panel the settings button opens under it, holding
  the date, file size and type filters, Sort, Tiles and Layout
  ([WEB-12](#web-12))
* **Tag tree** - the pane beside the grid listing the library's tags
  ([WEB-21](#web-21))
* **Selection mode** and **selection bar** - for choosing images, and tagging
  them together ([WEB-31](#web-31))
* **Full window view** - one image filling the window ([WEB-04](#web-04))
* **Info line** - the line over the bottom of the full window view's image
  ([WEB-05](#web-05))
* **Key help** - the full window view's list of keys ([WEB-04](#web-04))
* **Context menu** - the menu a right-click on an image opens
  ([WEB-24](#web-24))
* **Pinned tags** - tags chosen to stay at hand, shown in a pane beside the context
  menu ([WEB-52](#web-52))
* **Chip menu** - the menu a right-click on a tag's chip opens
  ([WEB-52](#web-52))
* **Queue** - the changes made on the page, waiting to be run by SIL; a
  **manifest** is the queue written as a SIL manifest ([WEB-23](#web-23))
* **Queued changes dialog** - where the manifest is downloaded or copied
  ([WEB-32](#web-32))
* **Operation tags** - reserved tags that queue a SIL operation rather than a
  tag ([WEB-27](#web-27))
* **Statistics dialog** - the library's summary ([WEB-10](#web-10))
* **Player** - the small player floating over the page, playing audio
  ([WEB-37](#web-37))
* **Playlist** - the audio files the player plays in turn ([WEB-38](#web-38))
* **Play audio button** - the toolbar button that plays the audio shown as a
  playlist ([WEB-38](#web-38))
* **Notice** - a message under the toolbar that stays, eg that the data is out
  of date ([WEB-01](#web-01))
* **Toast** - a short message at the bottom of the window, for a few seconds,
  saying what was just done
* **Tooltip** - text shown on hover. Every icon button names itself in one,
  shown below it (above, with no room below) on hover or keyboard focus, and
  kept inside the window
* Colors mark the same things throughout: queued changes green, selected images
  yellow, excluded tags red, and operation tags purple

## Layout

* The browser tab is titled `<library folder> · WebSIL`, so that the libraries
  can be told apart when a full row of tabs cuts titles short
* The toolbar floats at the top centre, at most 1040 pixels wide, over the grid,
  which scrolls beneath it. From left to right it holds:
  * The tag tree button ([WEB-21](#web-21))
  * The WebSIL logo, in the library's accent color ([WEB-11](#web-11)), whose
    tooltip is the tab's title
  * The filter box ([WEB-19](#web-19)), starting with the magnifier, the
    eraser and the magnet, and ending with the image count, the
    bookmark button ([WEB-20](#web-20)) and `?` for the filter help
  * The settings button ([WEB-12](#web-12)), and with Random sort, the Shuffle
    button ([WEB-16](#web-16))
  * The Select button ([WEB-31](#web-31)), the Queued changes button
    ([WEB-32](#web-32)), the Slideshow button ([WEB-07](#web-07)), the Play
    audio button ([WEB-38](#web-38)), the Library statistics button
    ([WEB-10](#web-10)) and the theme button ([WEB-11](#web-11))
* Under those, as needed, the toolbar grows to hold the settings drawer, the
  filter help, the selection bar, a notice, and the note on settings the address
  held that the page couldn't use ([WEB-20](#web-20)). The grid starts below the
  toolbar however tall it grows
* The image count is the number of files shown, as `shown / total` when the
  filters leave some out. Its tooltip says "n of m files shown"
* The grid fills the window beside the tag tree, if open, with square tiles at
  least 180 pixels wide (110 on a window 640 pixels wide or less), as many to a
  row as fit, widened to fill it
* A tile shows its image fitted in or filling it ([WEB-17](#web-17)), a video by
  its first frame. Videos are labelled with their type, eg `▶ mp4`, and GIFs
  `gif`. A dot in the corner marks an image with queued changes, and a yellow
  outline and tick a selected one ([WEB-31](#web-31)). The tooltip gives its
  name (and number, eg `Duck~2`), date, file size, type and tags, showing a
  queued name in place of its own. Audio tiles are as [WEB-35](#web-35) says
* Clicking a tile opens the full window view ([WEB-04](#web-04)), or in
  selection mode, selects it
* When no files match, the grid says "No files match these filters."
* Keys, while not typing in a box: `/` types a filter ([WEB-19](#web-19)), `?`
  shows or hides the filter help, and Escape unselects every image
  ([WEB-31](#web-31))

<a id="web-04"></a>
# WEB-04 Full window view

* Clicking a tile opens the full window view on its image, over a black
  background. The Slideshow button opens it on the first image shown, and starts
  the slideshow ([WEB-07](#web-07))
* It steps through the images shown, as laid out in the grid, so in By Tag
  layout an image may come more than once ([WEB-18](#web-18))
* Moving between images, which stops at either end without wrapping:
  * Left, Up and Page Up go back; Right, Down and Page Down forward. While the
    player is open, Up and Down set its volume instead, and Shift+Left and
    Shift+Right seek it ([WEB-39](#web-39))
  * Clicking the left third of the window goes back, and elsewhere forward.
    Clicking a video works its controls instead
  * Home and End go to the first and last image
* Videos play, muted and looping, with their controls. The next image is loaded
  ahead. Audio files are shown as [WEB-36](#web-36) says
* `X` selects or unselects the image ([WEB-31](#web-31))
* `T` opens or closes the tag tree beside the view ([WEB-46](#web-46))
* `H` or `?` shows or hides the key help, which lists the view's keys, what a
  click does, and the pinned tags' colors. It scrolls if the window is too short
  for it
* Escape closes the key help, if open, else leaves the view, as does the ✕ at
  the top right. Leaving ends the slideshow, resets its delay and the zoom, and
  scrolls the grid to the image last shown
* While the view is open it takes every character key, so the browser's find as
  you type can't take the ones it doesn't use. Keys with Ctrl, Alt or Cmd are
  left to the browser, and a dialog or the context menu takes the keys while
  open, though some still move between images with the context menu open
  ([WEB-24](#web-24)). A box being typed in, eg the info line's name, takes every
  key but Escape's leaving it ([WEB-39](#web-39))
* Changing the page's address leaves the view first ([WEB-20](#web-20))

<a id="web-05"></a>
# WEB-05 Full window view: info line

* The info line is one line over the bottom of the image, outlined in black. `I`
  steps it through three levels, saying which in a toast:
  * Minimal, the default: the name, date, file size and tags
  * Extended: adds the image's place as `n / total` before the name, its
    dimensions in pixels once loaded, and its type, and gives an image with no
    name its short hash in place of one. Images recorded as similar are listed
    with their scores ([WEB-49](#web-49))
  * Hidden
* The level is kept moving between images, and on leaving the view, so the
  view reopens at it. Only `R` ([WEB-09](#web-09)) resets it
* After the tags, it says `selected` if the image is selected, and `▶ every 5s`
  while the slideshow runs. It ends with `h - key help` ([WEB-04](#web-04))
* The name ([REQ-16](#req-16)) comes first. A name shared with other images is
  followed by its number, as its links are named, eg `Duck~2`, the number in
  another color. A queued name is shown in place of it in green, and a queued
  removal struck through
* Clicking the name, or the short hash of an image with none, edits it in place
  ([WEB-29](#web-29)): a box holding the name (or the queued one) without its
  number, with the hint "Provide optional name". Enter or leaving the box queues
  it, unless it is unchanged; Escape leaves it as it was. Keys typed there don't
  act on the view, and the slideshow pauses
* Each tag has a × to queue removing it, shown struck through with ↺ to keep it.
  Tags queued to be added follow them in green, with a × that unqueues them for
  this image only. Undoing one tag of a queue entry holding several leaves the
  others queued. An image with no tags says `no tags`
* Right-clicking a tag or an operation opens the chip menu, to change it or pin it
  ([WEB-52](#web-52))
* Clicking these doesn't move the keyboard's focus, so Space still starts or
  pauses the slideshow

<a id="web-06"></a>
# WEB-06 Full window view: zoom and pan

* The full window view zooms images (not videos, which always fit the window)
  through three levels: Fit all (the default: the whole image fits the window),
  Fit edge (its shorter side fits, cropping the longer) and 1:1 (one image pixel
  per screen pixel, [WEB-08](#web-08)). `+` steps forward through them, `-`
  back, both wrapping, and `=` and `_` work as `+` and `-`. Each step shows the
  new level for a second. The level is kept moving between images, and reset
  when the view closes
* A cropped image can be panned, starting centred on each image. With only one
  dimension cropped, the wheel pans along it, with or without Shift. With both,
  the wheel pans up and down, Shift+wheel sideways. Dragging pans in any
  direction, and doesn't count as a click to move between images
* Panning stops at the image's edges, and a dimension that fits the window stays
  centred

<a id="web-07"></a>
# WEB-07 Slideshow

* The Slideshow button, in the toolbar, opens the full window view on the first
  image shown and starts the slideshow. With no images shown it says so. The
  slideshow skips audio ([WEB-36](#web-36)), so its first image is the first
  that isn't audio, and with only audio shown there are no images
* The full window view has a slideshow, off whenever the view opens. `S`
  starts or pauses it, with or without Shift and whether the player is open
  or not, so images can be shown while music plays; so does Space on an image
  while the player is closed ([WEB-39](#web-39)). In the grid, `S` is the
  Slideshow button
* It moves on every 5 seconds. `,` or `<` and `.` or `>` step the delay down
  and up through 1, 3, 5, 10, 15, 30 and 60 seconds, without wrapping, matched
  by the character, so with or without Shift, and on a layout with `<` on its
  own key. While the slideshow is paused they set the delay it will use, with
  the same toast. Up and Down don't change it ([WEB-04](#web-04))
* Left, Right, Page Up and Page Down, and clicking to move, pause it and move.
  So do opening the context menu ([WEB-24](#web-24)) and editing the name in the
  info line, without moving
* It pauses at the last image
* Toasts say when it starts or pauses, the delay as it changes, and when it ends
  at the last image. The info line shows the delay while it runs
  ([WEB-05](#web-05))
* Escape leaves the view, ending the slideshow and resetting its delay

<a id="web-08"></a>
# WEB-08 Full window view: pixels per page pixel

* 1:1 zoom ([WEB-06](#web-06)) shows one image pixel on one screen pixel, using
  the screen pixels per page pixel chosen with `P` in this browser (kept per
  browser, for every library), else `WEBPIXELRATIO`, else the browser's own
* `P` steps through the default (`WEBPIXELRATIO` or the browser's), 1, 1.25, 1.5
  and 2, saying which ratio is used and where it came from
* Browsers that resist fingerprinting hide the real ratio (Tor Browser always
  says 2), so the page can't find it. Reaching 1:1 says which ratio is used, and
  that `P` changes it

<a id="web-09"></a>
# WEB-09 Full window view: reset

* `R` resets the zoom, pan, info line, key help and slideshow (stopped, at its
  default delay) to how the view first opens, and says so

<a id="web-10"></a>
# WEB-10 Library statistics

* The Library statistics button opens a dialog summarizing the whole library,
  whatever the filters. Counts are of files, of every kind:
  * The number of files, their total and average file size, the number of tags,
    and the first and last day files were added
  * How many of the files are images, video (and animations) and audio, with
    the audio's total playing time (and how many of the audio files have no
    known length, if any)
  * The files shown with the current filters, and their total file size
  * When the data was built, and by which version of SIL
  * A table by type: files, share of the library, total and average file size,
    the most common type first. Each suffix, under Type, is in its kind's color,
    so the table is the histogram's legend too
  * A histogram of file sizes, in bins doubling from under 16 KB to as far as
    the largest file needs, with no "and over" bin (FLAC tracks of 20 to 60 MB
    get bars of their own), from the smallest bin with files to the largest.
    The tallest bar gives its count. Each bar is stacked from its kinds, images
    at the bottom, then video, then audio, with a legend of the kinds the
    library holds. Hovering a bar shows its range, count and share, and each
    kind's count
* The kinds are told by suffix, as for the type filter ([WEB-15](#web-15)), so a
  still GIF or AVIF counts as video and an animated WebP or PNG as an image.
  The page has nothing better without opening each file
* The kinds' three colors are their own, readable in both themes, distinct
  from one another and from the colors that mean something already (queued
  green, selected yellow, excluded red, operations purple). The accent is the
  library's choice, so may come close to one
* Clicking a bar sets the file size filter ([WEB-14](#web-14)) to its range and
  closes the dialog. It doesn't set the type

<a id="web-11"></a>
# WEB-11 Theme and accent color

* The theme button steps through System (the default: following the browser's
  light or dark preference), Dark and Light. Its icon and tooltip show the theme
  in use. The choice is kept per browser, for every library
* The page's accent color, its logo and the browser tab's icon take the
  library's `WEBACCENT` (see [parameters.md](parameters.md)): a named color has
  a shade for each theme, and a hex color is used as given in the dark theme and
  darkened for the light. Text on the accent is dark or white, whichever reads
  better

<a id="web-12"></a>
# WEB-12 Settings drawer

* The settings button (tooltip "Dates, file size, type, sort, tiles and layout")
  opens the settings drawer under it. It closes from its button, Escape
  (wherever the focus is), or a click outside it. Escape closes the calendar
  ([WEB-13](#web-13)) first, if open. The drawer and calendar stay within the
  window, however narrow
* It holds, in order, the date ([WEB-13](#web-13)), file size
  ([WEB-14](#web-14)) and type ([WEB-15](#web-15)) filters, Sort
  ([WEB-16](#web-16)), Tiles ([WEB-17](#web-17)) and Layout ([WEB-18](#web-18)).
  A change applies at once
* The date, file size and type filters combine with the tag filters
  ([WEB-19](#web-19)) and text filters ([WEB-47](#web-47)): an image is shown only if it passes them all
* A dot on the settings button shows while any date, file size or type filter is
  set, so a filter hidden in the drawer isn't forgotten
* The drawer ends with a summary, `No filters set` or eg `2 filters set` (the
  dates count as one, as do the file sizes), and Reset filters, which clears the
  date, file size, type, tag and text filters and returns Sort to Newest
  ([WEB-16](#web-16)), dropping any underlying sort. Tiles and Layout stay as they
  are

<a id="web-13"></a>
# WEB-13 Date filter

* Added filters by the day images were added. It starts as one empty date
  picker, which filters nothing
* A picker is a `MM/DD/YYYY` text box, no wider than its date, with a calendar
  icon that opens or closes the calendar. `YYYY-MM-DD` can also be typed. A date
  that can't be read is outlined in red, and not applied
* The first picker sets `from`. Alone, it shows only the images added that day
* With a date set, these appear:
  * `Add To`, right of the picker ("Extend your date filter to a multi-date
    range"). It is replaced by a second picker, which works as the first but
    sets `to`, and shows the images added on both days and between. Dates given
    in the wrong order are swapped
  * `←` before the pickers and `→` after them, which move `from`, and `to` if
    set, to the next earlier or later day with images, skipping days with
    none. Days are counted as the calendar counts them, so the other filters
    apply. `←` moves `from` (or `to`, alone) to the nearest such day before it,
    and `→` moves `to` (or `from`, alone) to the nearest after it; the other
    date moves as many days, keeping the span. They stop at the first and last days with
    images: disabled, with a tooltip saying so, when there is none further
* `to` alone, eg from a page address, shows images added up to and on that day
* The calendar:
  * Shows a month in whole weeks from Sunday, including the days of the months
    before and after that fall in them, paler but working the same. Weekends
    look like weekdays. Buttons step a month or a year
  * Opens at the month of the date set, else of the last day with images
  * Choosing a day sets the picker's date. The calendar stays open
  * Draws a dot behind each day's number, its area growing evenly from 1 image
    to 50, and the same from there on. Days with no images have no dot, and a
    paler number. Hovering a day gives its exact count
  * Counts the images that pass the other filters (tags, file size, type and
    only selected), whatever the dates
  * Has a scale under the days, `Images: 0, 1, 25, 50+`, each number on its dot
  * Outlines today, fills the days chosen with the accent color (blue by
    default), and tints those between them
  * Ends with `Clear date filter`, while a date is set, which clears both
  * Arrow keys move between days. Escape, or a click outside it, closes it;
    Escape again closes the drawer
* With either date set, images with no date are left out
* In the page's address as `from` and `to` ([WEB-20](#web-20))

<a id="web-14"></a>
# WEB-14 File size filter

* File size, min and max, shows images of those file sizes and between. Either
  may be left empty
* File sizes are read as SIL reads them: 1024-based, a bare number is kilobytes,
  and `kb`, `mb` or `gb` (any case, `b` optional) may follow, eg `200kb`,
  `1.5mb`. The tooltip says so
* A file size that can't be read is outlined in red, and not applied
* Clicking a bar of the statistics histogram sets both ([WEB-10](#web-10))
* In the page's address as `min` and `max`, as typed ([WEB-20](#web-20))

<a id="web-15"></a>
# WEB-15 Type filter

* Type is All types (the default), a kind, or one of the stored suffixes that
  the library holds. The list gives each kind the library holds, followed by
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

  * Choosing a kind shows every suffix under it; choosing a suffix, that suffix
    only
  * Kinds are told by suffix, from one list in `websil.js`: video and animation
    (`avif`, `gif`, `mp4`, `mov`, `webm`; `avif` as `SHRINKVID` writes animated
    AVIF), audio ([AUD-01](#aud-01)'s suffixes) and images (the rest). A still
    AVIF or GIF counts as video, as the page can't tell without opening it
  * The indent is in the text (em spaces), as Firefox and Chromium pad a
    `<select>`'s options differently
* In the page's address as `type` ([WEB-20](#web-20)): a suffix, or `images`,
  `audio` or `video`

<a id="web-16"></a>
# WEB-16 Sort order

* Sort is Newest (the default), Oldest, Name, Album, Similar, Largest file,
  Smallest file or Random
* Images added the same day are in name order ([REQ-16](#req-16)), ignoring
  case, for both Newest and Oldest, so a sequence such as `Flan Step 01`, `Flan
  Step 02` keeps its order; unnamed images follow, by hash
* Audio added the same day is instead by album artist (else artist), album,
  disc, track, then name, ignoring case, with files missing a value after those
  that have it. It comes before that day's images, for both Newest and Oldest.
  An album is loaded in one day, so under the default sort it plays in track
  order, not alphabetically. (Mixing the two orders file by file would give no
  consistent order)
* Album is offered only when the library has an audio file. It is laid over the
  sort chosen before it, the *underlying sort* (Newest if there was none), which
  orders what Album doesn't:
  1. Audio with an album, by album name, ignoring case. Albums sharing a name
     are kept apart by album artist (else artist), those with neither last.
     Within an album:
     1. Files with a track number, by disc (none counts as disc 1), then track
     2. Files without one, in the underlying sort
  2. Audio without an album, by title (else name), ignoring case; files with
     neither last
  3. All other files, in the underlying sort

  Audio tiles then give the album, disc and track too ([WEB-35](#web-35)).
  Ties anywhere are in the underlying sort. With Random underneath, choosing
  Album keeps the current shuffle; the Shuffle button is hidden
* Similar is offered only when the library has pairs of similar images. It puts
  them together, and is laid over an underlying sort as Album is
  ([WEB-49](#web-49)). Neither can be laid over the other: choosing one while the
  other is on keeps the sort beneath
* Name sorts named images alphabetically, ignoring case, then images sharing a
  name by their number, and puts unnamed images last, in Newest order
* Largest file and Smallest file sort by file size, and break ties by hash
* Random is a new order each time it is chosen. While it is, a Shuffle button in
  the toolbar gives another
* In the page's address as `sort` ([WEB-20](#web-20)), Album and Similar with
  their underlying sort, eg `sort=album,name`

<a id="web-17"></a>
# WEB-17 Tiles: fit or fill

* Tiles is Fit (the default: the whole image in its square tile) or Fill (the
  tile filled, cropping the image)
* The choice is kept per browser, for every library
* In the page's address as `tiles` ([WEB-20](#web-20))

<a id="web-18"></a>
# WEB-18 Layout: grid or by tag

* Layout is Grid (the default: each image once) or By Tag, kept per browser like
  Tiles
* By Tag gives each tag a header, `Tag/Path (n)`, over the images having that
  tag itself, laid out as in Grid; `n` leaves out images only tagged below it
* Headers run depth first through the tag tree, tags at each level sorted
  alphabetically, ignoring case. An image is shown under every tag it has
  itself, so may appear more than once; tags with no images of their own have no
  header, `LINK` aliases none at all, and untagged images come last, under
  `Untagged`
* The filters and sort apply as in Grid. The image count, Select all shown and
  the statistics count each image once; the full window view steps through the
  images as laid out
* In the page's address as `layout` ([WEB-20](#web-20))

<a id="web-19"></a>
# WEB-19 Tag filters

* Tags typed in the filter box, with autocomplete ([WEB-28](#web-28)), filter
  the images shown. Each is a chip. The tag tree adds them too
  ([WEB-22](#web-22)), as can the page's address ([WEB-20](#web-20))
* Right-clicking a tag's chip offers to pin the tag ([WEB-52](#web-52))
* Tag filters match a tag and every tag below it. All required tags must match,
  and no excluded one
  * Below it includes the tags reached through `LINK` aliases: with
    `LINK=Pet/Dog -> Animal/Dog`, `Pet` matches images tagged `Animal/Dog` and
    below. Followed at any depth, so the target's own aliases are followed too,
    each tag once, so aliases that loop back end there. Links made by `SEEALSO`
    (named `See also - ...`) are not aliases, and are not followed
  * `!` before a tag excludes it. Its chip shows the `!`, in red
  * `=` before a tag matches only images with that tag itself, not the tags
    below it, and follows no aliases. It combines with `!`, as `!=Animal`
  * `*` matches any characters, `/` included, so `Animal/*` is every tag below
    `Animal`. Typed in the filter box, a pattern is offered with the number of
    images it matches. A pattern follows no aliases
* The filter box offers the library's tags and patterns, never a new tag, and a
  text match ([WEB-47](#web-47))
* The filter box starts with a magnifier, then the eraser and the magnet
  ([WEB-22](#web-22)), then the chips
* The eraser ("Clear tag and text filters") removes every tag filter, required
  and excluded, and every text filter, leaving the date, file size and type filters as they are. It shows
  only while the filter box holds at least one chip
* A filter for a tag already filtered replaces it, so a tag can be switched
  between required and excluded, or recursive and exact
* `/`, when not typing, goes to the filter box. Backspace in an empty filter box
  removes the last chip: the last text filter, or with none, the last excluded
  tag, or with none, the last required one
* A `?` button in the filter box (or `?` when not typing) shows the filter help:
  this syntax, the tag tree's clicks, pinning tags, the bookmark button, the keys,
  and examples. It closes from its button, `?`, Escape, or a click outside it

<a id="web-20"></a>
# WEB-20 Settings in the page's address

* The page's address can hold its settings, after a `#` so changing it never
  reloads the page. The bookmark button in the filter box, between the image
  count and `?`, ("Update URL with SIL settings") writes them, replacing the
  address without adding to the browser's history, and says "URL updated, copy
  or bookmark"
* Only settings differing from their defaults are written, as `name=value`
  joined by `&`, readable and editable by hand:
  * `tag` once per filter, as typed in the filter box (`!`, `=` and `*`
    included)
  * `text` once per text filter ([WEB-47](#web-47)), as typed in the filter
    box (`!` and `~` included). As the name says it is text, a leading `=`
    is part of the text. A later one for the same text replaces an earlier one
  * `from`, `to`
  * `min`, `max` (file size) as typed
  * `type`
  * `sort` as `newest`, `oldest`, `name`, `album`, `similar`, `largest`,
    `smallest` or `random`. `album` and `similar` may be followed by their
    underlying sort ([WEB-16](#web-16)), eg `album,name`; alone they are over
    Newest, and are written so. `album` is a setting it can't use in a library
    without audio, as is `similar` in one without pairs
  * `tiles` (`fill`, or `fit` if this browser keeps Fill)
  * `gather` (`on`, or `off` if this browser keeps it on)
  * `layout` (`tags`, or `grid` if this browser keeps By Tag)
  * `tree=open`
  * `pin` once per pinned tag ([WEB-52](#web-52)), by its full path, eg
    `pin=Animal/Dog`
* Values are percent-encoded, eg `tag=%3DAnimal` for `=Animal`, except `/ ! * ~`,
  which are legal in a fragment and have no meaning in its syntax
* The page applies its address on loading, and whenever it changes (eg edited by
  hand, or Back), leaving the full window view first. Settings left out return
  to their defaults; `tiles`, `layout` and `gather` don't change the browser's
  saved choices. Pins differ in both: left out, the browser's stay, and given, they
  become the browser's, after asking if it has others ([WEB-52](#web-52))
* The address changes only when a bookmark is made, except that one holding pins is
  kept up to date with them ([WEB-52](#web-52))
* Names are any case, `+` is a space, and a `tag` value may hold several tags,
  one per line
* Settings it can't use (unknown names, bad values, types no image has) are
  ignored and listed, with why, in a note under the toolbar that a click closes
* The context menu's Bookmark ([WEB-45](#web-45)) adds a file to go to:
  * `file`, the file's ID (an image's full hash, or an audio file's ID)
  * `section`, in the By Tag layout, the tag of the section it was in, when the
    file has more than one tag (so is shown more than once)
  * `full=on`, made in the full window view

<a id="web-21"></a>
# WEB-21 Tag tree

* The tag tree button opens or closes the tag tree, a pane at the left of the
  grid
* It lists every tag folder and `LINK` alias as a tree, each level sorted
  alphabetically. A tag shows how many images have it or a tag below it; an
  alias shows `→ target` instead
* A tag's `SEEALSO` links ([REQ-11](#req-11)) come first among its entries,
  sorted alphabetically, in a color of their own, each showing `→ target`. The
  `See also - ` that starts a link's name is drawn as `↪`. Clicking one jumps to its target: the branches above it open, and it is
  scrolled into view, focused and briefly highlighted. Filters are unchanged
* The top level starts open and the levels below closed. ▸ and ▾ open and close
  a branch
* Each entry is one line, indented 10 pixels a level, in a pane 280 pixels
  wide. ▸ and ▾ keep their column, and the count its place at the right; the
  name and an alias's or link's target share what is left, cut with `…`
  * The name comes first: it is shown whole while the target can still be cut
    further. The target always keeps its `→`, at least 8 characters and the `…`
    (a target of 8 characters or fewer is shown whole). Only when it is down to
    that is the name cut
* With the mouse over a row cut short, the whole row is drawn over the grid, on
  one line, from just right of its ▸; it takes no clicks, which reach the row
  under it
* Pinned at the top of the pane are buttons to collapse every branch (leaving
  the top level) and expand every branch, the Find tag box
  ([WEB-42](#web-42)), and `?`. A click on `?` opens the tag tree help, under
  them: the clicks the tree takes ([WEB-22](#web-22)) and how Find tag
  searches. Clicking `?` again, Escape or a click elsewhere closes it
* The counts are of the whole library, whatever the filters
* Whether it is open is kept only in the page's address, as `tree=open`
  ([WEB-20](#web-20))
* Right-clicking an entry opens the tree menu, to pin, rename, map, link or remove
  it ([WEB-40](#web-40)). An entry with a queued change is marked
  ([WEB-41](#web-41))
* The full window view can show it too, to tag the file shown
  ([WEB-46](#web-46))

<a id="web-22"></a>
# WEB-22 Tag tree and tag filters

* Clicking a tag in the tag tree filters by it ([WEB-19](#web-19)): a plain
  click as required, Shift+click as excluded, and Alt+click as exact (`=`). As
  many desktops take Alt+click to move the window, Ctrl+click (Cmd+click on a
  Mac) is exact too. An alias filters by the tag it stands for
* Only the tag tree's clicks follow these rules. Filters typed in the filter
  box are always added
* The magnet in the filter box (🧲, "Gather tags") is off or on. It shows its
  state: dimmed when off, in the accent color when on. Its tooltip says
  "Gather tags (off)" or "(on)", then: "Clicking a tag in the tag tree replaces
  any required tags. Turn on to add to them instead. Excluded tags
  (Shift+click, `!`) and typed tags are always added". It has no key, so it
  can't be turned on by accident. It starts off; the browser keeps it, and so
  can the page's address ([WEB-20](#web-20))
* With the magnet off, a click requiring a tag (plain, Alt or Ctrl) replaces
  every required filter, typed ones and patterns included, with that tag.
  Excluded filters are kept, unless the clicked tag is one of them, when it is
  switched to required. Text filters ([WEB-47](#web-47)) are kept
  * Clicking the only required tag, required the same way, removes it, leaving
    no required filter. With other required filters, the click replaces them
    all with it
  * When the replaced filters held more than one tag or pattern, a toast says
    what it replaced, eg `Replaced Animal, Pet`, with an Undo button that puts
    them back
* With the magnet on, a click adds a filter rather than replacing:
  * Clicking a tag already filtered the same way removes its filter; a plain
    click removes it however it is filtered. Shift, Alt or Ctrl+click on a tag
    filtered another way switches it to that way
* Shift+click adds an excluded filter, whatever the magnet's state. On a tag
  already excluded the same way it removes its filter; on a tag filtered
  another way it switches it to excluded. Excluded filters stay until removed
  (their chip, the eraser, or Reset filters, [WEB-12](#web-12))
* The tree marks tags filtered, however the filter was added: required in the
  accent color and bold, excluded struck through in red, and exact with a dashed
  outline. Removing a filter's chip removes its mark
* Patterns (`*`) match no one tag, so mark none

<a id="web-23"></a>
# WEB-23 Queued changes and the manifest

## Why a manifest

* The page runs from `file://`, with no server ([WEB-01](#web-01)), so it can't
  write files or run SIL. Its changes are queued, and given to the user as a
  manifest ([REQ-06](#req-06)), the form SIL already takes for batches of work,
  to run with `sil` ([WEB-32](#web-32))
* So the user sees, and can edit, every change before SIL makes it, and nothing
  changes the library but SIL itself, with its reports, logs and checks
* The manifest names images by hash and gives `LIBRARY`, so it can be run from
  any folder, eg Downloads. `LIBRARY` is the folder the page was opened from, so
  is right on any machine that mounts the library

## The queue

* Queued changes are kept in the browser, for each library, until the data shows
  them done, so a reload keeps them ([WEB-01](#web-01)). Every tab of a library
  shares one queue ([WEB-48](#web-48))
* Adding or removing a tag takes any queued opposite change for that image and
  tag off the queue, so a removal queued before an addition can't outlive it and
  undo it in a later manifest
* Adding the same tag to one image after another, or removing it, from the
  context menu ([WEB-25](#web-25)) or the info line ([WEB-05](#web-05)), joins
  one queue entry; so does queueing the same operation ([WEB-27](#web-27)). The
  selection bar queues an entry each time ([WEB-31](#web-31))
* A tag queued is done once the image has it, and a removal once it doesn't. A
  tag queued by a `LINK` alias or `REMAP` source is done once the image has the
  tag it stands for
* Names ([WEB-29](#web-29)) and operations ([WEB-27](#web-27)) say when they are
  done
* A change to an image the data no longer has is dropped, and reported unless the
  queue explains it ([WEB-48](#web-48))
* Tag tree changes ([WEB-41](#web-41)) are queue entries of their own, naming
  tags, not images, with their own done detection

## The manifest

* It starts with comments giving when it was written and the command to run it,
  then `LIBRARY`
* Its parts come in this order, so that images are tagged and named before they
  are sent or exported, and nothing is tagged twice:
  1. Tag changes: one block for each change (`TAG` or `UNTAG`, and its tags),
     wherever its entries fall in the queue, in the order each was first queued.
     Each block is a `TAG=` or `UNTAG=` line, then the hashes. The other one is
     ended (`TAG=`, `UNTAG=`) before a block switches between them, and both are
     ended after the last, so no operation tags an image again
  2. Names ([WEB-29](#web-29))
  3. Tag tree changes ([WEB-41](#web-41)), after tag changes so a tag queued
     under an old name is carried along by its rename, and before operations
     so copies carry the new tags
  4. Operations ([WEB-27](#web-27)): GIF exports, copies and moves, removals,
     then refetches last: they give images new hashes, so follow anything naming
     the old ones, and an import setting uncommented before them stays set to
     the end of the file, where only refetches follow. Each is a block preceded
     by comments saying what it does, which turns its setting off where it
     ends, so it never reaches the lines after it. Each operation is one block,
     wherever its entries fall in the queue, but for refetches queued with a
     `SHRINK` by an earlier version (below), each `SHRINK` a block of its own
     before the rest
* Times written, in the manifest and its file name, are in the browser's time
  zone. Browsers that resist fingerprinting report one at UTC+0, so a browser at
  UTC+0 uses the zone of the computer that built the data instead

## Generated files

* Files SIL writes for the page start with a comment saying what the file does,
  and that it is generated and should not be edited. `web/silStamp.js` puts one
  value on each line, for people reading or grepping it

<a id="web-24"></a>
# WEB-24 Context menu

* Right-clicking a file, in the grid or the full window view, opens the
  context menu, for audio as for images. Shift+right-click leaves the browser's own menu, and the context
  menu ends with a note saying so: `Shift-Right-Click for browser menu`
* In the grid, right-clicking a selected image targets the whole selection,
  otherwise just that image
* From top to bottom it holds:
  * The menu bar ([WEB-43](#web-43))
  * The name box ([WEB-26](#web-26)), under a line saying how many images it
    names, when the menu targets the selection
  * In the Similar sort, `Keep this duplicate version` ([WEB-50](#web-50)), for
    an image shown with others similar to it. Above it, `Not duplicates`
    ([WEB-51](#web-51)), if any of them is still to review
  * A heading saying what tags will be added to: `this image` (`this audio
    file`), or eg `3 selected images` (`files`, when the selection holds
    audio)
  * The tag box and recent tags ([WEB-25](#web-25))
  * The note on Shift+right-click
* At its right is the pinned tags pane, while any tag is pinned ([WEB-52](#web-52)).
  It counts as part of the menu for what follows
* It can be dragged elsewhere by its top row ([WEB-53](#web-53))
* It opens with the first recent tag listed under the pointer (or the tag box, with
  none), shifted as little as needed to keep it all in the window. The tag box
  has the keyboard's focus
* It closes on picking a tag (but not a pinned one), Escape, a click outside it
  (which does nothing else), scrolling the grid and resizing the window. While open
  it takes the keys
* In the full window view, opening it pauses the slideshow, and `/` opens it as
  a right-click at the pointer would (at the window's centre if the pointer
  hasn't moved since the page loaded). `'` and `"` open it the same way, with
  the name box focused and its text selected
* In the full window view, images can be stepped through with the menu open, to tag
  one after another:
  * Page Up and Page Down go back and forward, even from a text box. So do the arrow
    keys, as they do without the menu ([WEB-04](#web-04)), unless the focus is in a
    text box. As the menu opens with the tag box focused, they step only once the
    focus has left it, eg by clicking a pinned tag
  * The menu stays open where it is, dragged there or not, and targets the image now
    shown: its name box, menu bar, recent tags, pinned tags and the Similar sort's
    entries all follow
  * A name typed in the name box is queued for the image being left, as when the menu
    closes ([WEB-26](#web-26)). If the name is refused, a toast says why, and the
    image stays, so the text isn't lost. Text in the tag box stays for the next image
  * The focus stays where it was. In the name box, the next image's name is selected,
    so typing replaces it
  * It stops at either end, as without the menu. While the gear menu, the chip menu
    or a dialog is open, these keys don't step
  * With the player open, Up and Down step too, rather than set its volume
    ([WEB-39](#web-39)), as the menu takes the keys
* Later: a way to find images similar to the one clicked, by fingerprint
  ([REQ-05](#req-05)). The page holds no fingerprints yet, so it needs the
  build to add them

<a id="web-25"></a>
# WEB-25 Context menu: tags

* The tag box takes a tag to add, with autocomplete ([WEB-28](#web-28)), new
  tags, and the operation tags ([WEB-27](#web-27)), as in the selection bar
* Below it are the 15 tags most recently added in this browser to this library's
  images, from the context menu or the selection bar, most recent first.
  Operation tags aren't among them
* Pinned tags ([WEB-52](#web-52)) are left out, as they are beside the list, so it
  shows 15 that aren't pinned. This goes by the tag meant, so pinning an alias
  leaves out the tag it stands for too. Unpinning one lets it appear again, in its
  place by when it was last added, which includes adding it by its pinned chip. The
  browser keeps the last 100 added, so that 15 are left to show. A tab opened with an
  earlier WebSIL cuts them back to 15 when it adds one, which is accepted. If every
  recent tag is pinned, the list says so
* Right-clicking one opens the chip menu, to change or pin it without closing the
  context menu ([WEB-52](#web-52))
* Recent tags every target image already has, or has queued, are shown ticked. A
  tag queued for removal from an image counts as one it doesn't have
* Picking a ticked tag removes it from every target image: a queued addition is
  taken off the queue, and a tag the image has is queued for removal. A toast
  says which. Hovering one shows that a click removes it. The recent tags keep
  their order
* A tag only some of the target images have isn't ticked, and picking it adds it
  to the rest. Where its removal was queued, picking it takes that off the queue
* Tags of the image that are neither recent nor pinned can't be removed here: the
  full window view's info line and the selection bar do that
* A recent tag too long for the menu is cut short. With the mouse over it, it is
  shown whole over the menu, as a cut row of the tag tree is
  ([WEB-21](#web-21)), so its full name can be read before it is picked. This
  includes ticked tags. The copy takes no clicks, so they reach the tag, and
  moves left as needed to stay in the window
* Picking a tag that isn't ticked queues adding it to the target images. Either
  way a toast says what was done, and the menu closes. Adding the same tag to one image after another joins one queue entry
  ([WEB-23](#web-23))

<a id="web-26"></a>
# WEB-26 Context menu: name

* The name box names every image the menu targets ([WEB-24](#web-24)): the image
  clicked, or the selection if that image is in it. It holds the image's name (or
  the queued one) without its number, with the hint "Optional name"
* It has a row of its own, under the menu bar, as wide as the menu
* When the menu targets the selection:
  * Above the box is `Update name for 12 selected images` (`1 selected image`)
  * If every image has the same name, the box holds it, or is empty with the usual
    hint if none has one. Changing it renames them all, and emptying it removes
    the name from them all
  * If names differ, the box is empty, with the hint `3 distinct titles in
    selection`. No name counts as one of them, and case counts. Left empty, it
    changes nothing, even on Enter: only text typed names the images, so closing
    the menu can't wipe their names. The selection bar can clear them
    ([WEB-31](#web-31))
  * Queued names count as the images' names
  * The selection is kept afterwards
  * `Keep this duplicate version` ([WEB-50](#web-50)) gives a name typed there
    only to the image kept
* Enter queues the name and closes the menu; a name refused leaves it open
* A name typed there is queued however the menu closes, except by Escape, which
  discards it

<a id="web-27"></a>
# WEB-27 Operation tags

* WebSIL offers reserved tags that queue a SIL operation on the images rather
  than a tag: `SILCOPY`, `SILMOVE`, `SILREMOVE`, `SILREFETCH` and `SILMAKEGIF`.
  They are offered in the selection bar ([WEB-31](#web-31)) and the context menu's
  tag box ([WEB-25](#web-25)), not the filter box. The context menu's gear menu
  ([WEB-43](#web-43)) offers them too, for the file clicked only
* The autocomplete and chips show them in purple, described as `SIL:` operations
* Only one can be added at a time
* A file is queued for an operation at most once: queueing it again for a file
  already queued for it changes nothing for that file, and the toast says so
  (eg `Already queued: SILCOPY`) when every file was. So the manifest names each
  operation and file pair once, wherever the queue entries came from
* The full window view's info line shows each operation queued for its file as
  a chip before its tags, purple as in autocomplete (or as a color later given
  to that operation), but `SILREMOVE`, red with yellow text to alarm. Its `×`
  (eg "Don't copy to another library") takes the file out of that queued
  operation, leaving any other files in it
* An operation can be pinned from its chip, there or in the selection bar, to queue
  it from the pinned tags pane ([WEB-52](#web-52))
* They apply to audio files as to images, but for `SILMAKEGIF`
  ([REQ-15](#req-15) refuses audio): it isn't offered in the context menu of an
  audio file or a selection of audio only, and typed there, or in the selection
  bar for audio only, a toast refuses it. For a selection mixing images and audio it is queued for the images only, and the
  toast says how many audio files were left out
  * Later: a general `SILEXPORT` operation (a future task) will move SIL's
    formats to more widely played ones: AVIF to GIF, as `SILMAKEGIF` does now,
    and any audio to MP3, for players that take little else. It will subsume
    `SILMAKEGIF`, kept as a name for backwards compatibility
* Queueing one on image after image joins one queue entry, as for tags
  ([WEB-23](#web-23)). In the manifest they follow every tag change and name, in
  the order given in [WEB-23](#web-23)

## SILMAKEGIF

* Queues a `MAKEGIF=<hash>` line per image ([REQ-15](#req-15))
* Done once the data is rebuilt after it was queued, as exports leave no mark in
  it

## SILCOPY and SILMOVE

* Queue a `COPY` or `MOVE` block ([REQ-14](#req-14)). Each block is preceded by
  comments saying what it does and, on a line starting `# TODO:`, how to give the
  target, which is written as
  `update/this/path/to/your/desired/destination/library`, a placeholder SIL
  refuses until it is replaced. It ends with `STOPCOPY` or `STOPMOVE`. A `MOVE`
  block's comments stress that it deletes the images from this library. Eg:

  ```
  # Copy 1 image from this library to another one.
  # TODO: Before running this file, replace the path after "->" below with the
  # folder of the library to send them to. It must already be a SIL library;
  # SIL refuses the placeholder. They keep their tags and sources there.
  COPY /path/of/this/library -> update/this/path/to/your/desired/destination/library
  a334a2fde71246f6dbee457a3d696da43bca2e34
  STOPCOPY
  ```
* A queued move is done once the data no longer has its images; a queued copy,
  once the data is rebuilt after it was queued

## SILREFETCH

* Queues at once, asking nothing: the settings are changed, if wanted, in the
  manifest, as the queued changes dialog says ([WEB-32](#web-32))
* Queues a `REFETCH` block (`REFETCH` of a hash, see
  [parameters.md](./parameters.md)): `REFETCH`, the hashes, `REFETCH=off`.
  Before it, after the comments saying what it does, a `# TODO:` comment says
  that the settings below are the library's import settings, which may be
  uncommented and changed, then each of them, commented out, with its value:
  `MAXEDGE`, `SHRINK`, `SHRINKTRIGGER`, `SHRINKMINSAVE`, `SHRINKMINQUAL`,
  `SHRINKMINPSNR`, `FLATTEN`, `MAXVIDEDGE`, `SHRINKVID`, `SHRINKVIDPSNR` and
  `REFETCHPSNR`. File sizes are written as SIL reads them (eg `400kb`), pixels
  as a bare number, and `FLATTEN` as `on` or `off`. After the
  block, which ends the file ([WEB-23](#web-23)), a comment says that a setting
  uncommented stays set to the end of the file, where only refetches follow.
  Eg:

  ```
  # Fetch 1 image again from the web addresses or local files they came
  # from. ...
  # TODO: The settings below are the library's import settings. You may wish
  # to uncomment and change some of them, eg SHRINK
  # MAXEDGE=1920
  # SHRINK=400kb
  # SHRINKTRIGGER=2
  # SHRINKMINSAVE=25
  # ...
  REFETCH
  a334a2fde71246f6dbee457a3d696da43bca2e34
  REFETCH=off
  # A setting uncommented above stays set to the end of this file, where
  # only refetches follow.
  ```

* The values are those of the configuration files and defaults when the data
  was built ([REQ-02](#req-02)), which `BUILDWEB` records for the page; a
  setting given only on that run's command line is not one of them. Data built
  before they were recorded gives the names without values
* A refetch queued with a `SHRINK` by an earlier version keeps it: `SHRINK` is
  set before its block and `SHRINK=` after it restores the library's own
  ([REQ-06](#req-06))
* Done once the data is rebuilt after it was queued

## SILREMOVE

* Queues a `REMOVE` block: `REMOVE`, the hashes, `REMOVE=off`
* Those queued by keeping a duplicate ([WEB-50](#web-50)) follow the others in the
  block, after a `SOURCESTO=<hash>` line for each image kept
  ([REQ-11](#req-11)), and `SOURCESTO=` ends them. Eg:

  ```
  REMOVE
  a334a2fde71246f6dbee457a3d696da43bca2e34
  SOURCESTO=106b9886c90ae1b5f2a0d5d0e7c9b1a2f3e4d5c6
  f1d2d2f924e986ac86fdf7b36c94bcdf32beec15
  SOURCESTO=
  REMOVE=off
  ```
* Done once the data no longer has its images
* Its chip in the full window view (above) is red with yellow text; its `×`
  says "Don't remove from the library"

<a id="web-28"></a>
# WEB-28 Tag autocomplete

* Typing in the filter box, the selection bar's tag box or the context menu's
  tag box lists up to 15 matching tags under it. Tags match where their path
  contains the text typed. A tag whose whole path is the text typed comes first,
  so a little-used tag can always be reached by typing it in full; the rest are
  listed by how many images have them, then alphabetically. Eg `space` lists
  `Space`, then `SciFi/Spaceship` (106 images), then `Space/Galaxy` (14)
* Each shows how many images have it or a tag below it, as a filter on it would
  match ([WEB-19](#web-19)); for an exact (`=`) filter, how many have the tag
  itself
* Tags new in queued changes are offered too, marked `queued`
* Up and Down move through the list, wrapping, and Enter, Tab or a click picks.
  Escape closes it and leaves the box. A leading `!`, and in the filter box `=`,
  is kept on the tag picked
* In the filter box, a text match comes before the tags, though the first tag
  starts marked ([WEB-47](#web-47)). It is not one of the 15
* In the selection bar and the context menu, text matching no tag is offered as
  a new tag, marked `new tag`, with the characters tags can't hold removed
  ([TAG-03](#tag-03)). Text with a level starting `See also - ` is not offered
* The list never runs past the bottom of the window: where there isn't room for
  all of it, it scrolls. With room for fewer than about three entries, as in a
  context menu at the window's bottom, it opens above the box instead. The tag
  tree menu makes room for 15 entries ([WEB-40](#web-40))
* `SEEALSO` links are not entries
* `LINK` aliases are offered as entries of their own, marked `→ target`
* A `REMAP` source is not an entry: typing it finds the tag it becomes (and the
  tags below, by the source's levels), marked `← source` when the tag's own name
  doesn't match what was typed, so eg `bun` offers `Animal/Rabbit` given
  `REMAP=Animal/Bunny -> Animal/Rabbit`
* Each tag is listed once however many of its names match, and a source typed in
  full is not offered as a new tag
* In the selection bar, text starting with `"` or `'` is a title, not a tag: the
  list then holds one entry, which sets or clears it ([WEB-31](#web-31))
* In the tag boxes, an `@` at a field start lists the supported fields, and
  text holding `@` or `|` is offered as a field tag ([WEB-33](#web-33))

<a id="web-29"></a>
# WEB-29 Queueing names

* An image's name ([REQ-16](#req-16)) is queued from the info line
  ([WEB-05](#web-05)) or the context menu ([WEB-26](#web-26)). Both edit the
  name without its number
* One name is given to many images at once, or removed from them, with the context
  menu or the selection bar ([WEB-31](#web-31)). It queues a name for each image,
  as if each had been named alone, leaving out those that already have it, and the
  toast gives the number changed. SIL numbers names that are shared
  ([REQ-16](#req-16))
* Name boxes hold only the characters SIL allows in names: letters, as in tags
  ([TAG-03](#tag-03)), digits, space and `_ - . , + = @ % ^`. Others typed are
  dropped; pasted text has each run of them replaced by a space, and runs of
  spaces made one
* A name is cleaned as SIL cleans it when queued: spaces trimmed, and a leading
  `-` or `.` removed
* A name SIL would refuse isn't queued, and a toast says why: a Windows device
  name (eg `CON`, `COM1`, before any `.`), one looking like a hash, or one over
  200 bytes
* Names are queued one per image, a later one replacing an earlier, and one the
  image already has taking it off the queue. An empty name queues removing the
  name. A toast says what was queued
* The info line ([WEB-05](#web-05)) and a tile's tooltip ([WEB-03](#web-03))
  show a queued name in place of the image's own
* The manifest gives names after every tag change, and before the operations, so
  GIF exports and copies take them ([WEB-23](#web-23)): a comment, then for each
  image a `NAME=` line, empty to remove the name, then the image's hash
* A queued name is done once the data shows the image with it, in the same case

<a id="web-30"></a>
# WEB-30 Performance

* Animations and videos only draw while they can be seen, so a large grid
  doesn't load a slow machine: grid tiles out of view are skipped, and the grid
  is hidden while the full window view covers it
* The grid adds tiles 150 at a time as it is scrolled, keeping about 1500 pixels
  ahead of what is seen. Leaving the full window view adds any needed to reach
  the image last shown
* The full window view loads the next image ahead ([WEB-04](#web-04))

<a id="web-31"></a>
# WEB-31 Selecting images

* The Select button turns selection mode on or off. Selection mode shows the
  selection bar under the toolbar, and a tile's tick box on every tile; clicking
  a tile then selects or unselects it, rather than opening it, with feedback
  that says so ([WEB-44](#web-44))
* Outside selection mode, Ctrl+click (Cmd+click on a Mac), Shift+click, or
  clicking a tile's tick box (shown on hover) selects too. A first selection
  turns selection mode on. Turning it off keeps the selection
* Shift+click selects, or unselects, every image from the last one clicked to
  this one, as laid out
* Selected tiles are outlined in yellow, with a tick. In the full window view
  `X` selects or unselects the image, and the info line says `selected`
* Changing filters never changes the selection: images stay selected even when
  no longer shown, and Add and Remove act on them too. Only the selecting
  actions here change it
* The selection isn't kept: a reload clears it
* The selection bar holds, from left to right:
  * A `?` button, which shows or hides the selection bar's help, as the filter
    box's does ([WEB-19](#web-19)): adding and removing tags, new tags, field tags
    and operation tags; pinned tags; setting and clearing titles; what Add, Remove
    and the other buttons do; and how to leave the mode. Escape or a click
    elsewhere closes it. Only one of the two helps is open at a time
  * The number selected, with a tooltip saying what the bar does and how to
    leave the mode ([WEB-44](#web-44))
  * A tag box, with autocomplete ([WEB-28](#web-28)), new tags, and the
    operation tags ([WEB-27](#web-27)). Tags picked are chips: the library's
    tags plain, new tags marked as new, operation tags in purple. Unlike the
    filter box, Backspace in the empty box removes nothing, so a tag picked
    isn't lost by accident; a chip's × removes it. Right-clicking a chip, but for
    the title's, offers to pin its tag ([WEB-52](#web-52))
  * Add and Remove
  * Select all shown, whose tooltip gives the number; Show only selected; and
    Clear selection
* The tag box also sets titles, which are the images' names
  ([WEB-29](#web-29)):
  * Typing `"` or `'` first offers one entry, `Set title to "foo" for 12 images`,
    where `foo` is what follows the quote. Characters names can't hold are left
    out, so a closing quote is optional. With nothing after the quote it is `Clear
    title for 12 images`. Text names can't hold any of is refused, rather than
    taken as clearing
  * A title SIL would refuse ([WEB-29](#web-29)) shows why in its entry, and can't
    be picked
  * Picking the entry adds a chip, `Title: foo` or `Clear title`, told apart from
    the tags' chips. Nothing is queued until Add. There is one title chip at most:
    picking another replaces it
  * Add queues the title with the tags, for every selected image. Text typed but
    not picked counts, as it does for a tag
  * Remove, with a title chip or a title typed, queues nothing, and a toast says
    that titles are set or cleared with Add
* Add queues adding every tag in the box, and any text typed but not yet picked,
  to every selected image, as one queue entry; Remove queues removing them. Tags
  added join the recent tags ([WEB-25](#web-25))
  * An operation tag is queued after the tags added with it. It can't be
    removed, and only one can be given at once; each is refused with a toast
    saying why
  * With no tags or title, or no images selected, a toast says what to do first
  * Afterwards, a toast says what was queued, and the tags, title, selection and
    Show only selected are cleared
* Select all shown selects every image the filters show, each once
* Show only selected shows just the selected images that the other filters show
  too. An image unselected meanwhile stays shown until the grid next refreshes
* Clear selection unselects every image, ends selection mode, and turns Show
  only selected off. Escape in the grid, when not typing, unselects every image,
  keeping selection mode

<a id="web-32"></a>
# WEB-32 Queued changes dialog

* The Queued changes button opens the dialog. Its badge, and tooltip, give how
  many image changes are queued, counting an image once in each queue entry
  naming it, and each tag tree change as one ([WEB-41](#web-41))
* With nothing queued, the dialog says how to queue changes: tags with the
  selection bar, operations with the operation tags, names from the context
  menu, the info line or the selection bar, and tag tree changes from the tree menu
  ([WEB-40](#web-40))
* Otherwise it explains that the page can't change the library, that the changes
  include any from other tabs, and that each tab is to be reloaded once the
  manifest has run ([WEB-48](#web-48)). It offers:
  * Download manifest, as `WebSIL_Manifest_<YYYY-MM-DD>_<HHMM>.txt`
  * Copy to clipboard, which says above the button whether it worked, and if
    not, to select the text and copy it
  * Discard all changes, after asking to confirm, for every tab
    ([WEB-48](#web-48))
  * The command to run it, `sil LIBRARY=<library> BUILDWEB ~/Downloads/<file>`,
    to adjust if the browser saves elsewhere, and what to do with copied text
  * With operations queued that need or may want changes before the manifest
    is run, a `SIL Utility functions:` note saying that some operations queued
    in the manifest require (or, when none need a change, can optionally have)
    customization, and are marked TODO in it. Then a bullet for each such
    operation queued ([WEB-27](#web-27)), with `Required` in red or `Optional`
    in blue:
    * `SILMOVE` and `SILCOPY`: Required - enter the path of the destination
      library, now the placeholder
      `update/this/path/to/your/desired/destination/library`
    * `SILREFETCH`: Optional - the files will be fetched again from their
      original source; you may want to change import settings such as `SHRINK`
  * The manifest itself, read only
* Single changes are undone where they were made, eg the info line's ×
  ([WEB-05](#web-05)), not in the dialog

<a id="web-33"></a>
# WEB-33 Queueing field tags

WebSIL queues tags with fields ([TAG-04](#tag-04)) as it queues any tag, so
`Audio/@Artist/@Album` can be added to a selection and SIL fills in each file's
values when the manifest runs. The page also shows each file's value as SIL
will make it, so the user sees `Artist/Pat Benatar/Best Shots` before running
anything

* **The rule is queued, not the values** (decided 2026-12-19): SIL fills in
  each file's value by TAG-04 exactly, reading the stored copy (a hash is
  tagged from the library), so one queue entry serves many files. The page's
  values are a preview only: a mistake in it shows a wrong preview, never a
  wrong tag in the library
* **The fields:** `BUILDWEB` writes the supported fields into the page's data
  (`web/audioData.js`, [WEB-34](#web-34)): each field's name as SIL spells it,
  the kinds of file it applies to, and its source names, from
  `src/tagFields.tsv` plus SIL's own, `Source` (audio), `Base Name`, `Folder
  Name` and `Domain Name` (every kind, [TAG-06](#tag-06)). No values beyond
  WEB-34's
* **Where fields are taken:** the selection bar's tag box ([WEB-31](#web-31))
  and the context menu's ([WEB-25](#web-25)), for Add and Remove (`TAG` and
  `UNTAG`). Not the filter box: tag filters work on the tags files have, and an
  `@` typed there is only text to match ([WEB-47](#web-47)). Fields already
  reach the filters through automatic tags ([TAG-07](#tag-07))
* **Autocomplete** ([WEB-28](#web-28)), at any field start as TAG-04 has it:
  an `@` at the start of the box or after anything but a letter or digit
  (`/`, a space, `-`, `|`). The supported fields are listed by their requested
  names (`@AlbumArtist`), with the name as SIL spells it beside them:
  * For one file, the fields it has first, each with its value (`@Artist
    Artist: Pat Benatar`), then the supported fields it lacks, dimmed (they
    give `Unknown Album`). For several, the share of them having each
    (`@Album Album 14/16`), those none has dimmed
  * `@BaseName`, `@FolderName` and `@DomainName` come from where the file was
    loaded, which the page doesn't have: they are listed as `filled in by SIL`.
    `@DirName` isn't listed, but can be typed, and is queued as `@FolderName`
  * Fields supported for none of the target files come last, dimmed, eg
    `Artist: audio only`
  * Picking one completes the field and leaves the box open, so the user can
    go on typing (` - @Album`, `/`, `|@Title`). An `@` after a letter or digit
    opens no field list
* **Text holding `@` or `|` is a field tag**, offered as one entry, marked
  with its preview (below). Library tags are not offered beside it, as no tag
  holds either character
* **Checked as it is typed and picked**, by TAG-04's rules, so the manifest
  never holds a tag SIL would refuse. A fault is the entry's note, in the
  warning color, and picking or adding it is refused with a toast saying why,
  in SIL's words:
  * A field SIL doesn't support for any kind of file: `@Producer isn't a tag
    field`, with a suggestion where TAG-04 would give one (`@TPE1`: `Did you
    mean @Artist?`)
  * An `@` anywhere but a field start, or alone: `'Mr@Frog': '@' is a reserved
    character for extracted tags`
  * A `|` but between fields, or before a literal fallback that ends its level:
    `'Rock|Pop': '|' is a reserved character for field fallback`
  * A literal fallback with no characters tags can hold (`@Title|!!`): its
    cleaned rule, `@Title|`, is one SIL refuses, and the fallback could only
    ever give an empty level
* **Cleaned** as SIL will write it: levels split on `/` or `:`, spaces tidied,
  literal text cleaned as a new tag is ([TAG-03](#tag-03)), and field names
  written with SIL's spelling (`@ARTIST` is queued as `@Artist`), as fields
  match without regard to case. So queueing a rule already queued for a file,
  or its opposite, is handled as for any tag, by its text
* **A field tag none of a file's fields apply to** (eg `@Artist` on an image)
  is still queued, with a toast saying SIL will leave those files out
  (`SIL will leave out 2 images: @Artist isn't a field of images`), as TAG-04
  does
* **The preview** of a file's value is made by the page as SIL makes it, from
  WEB-34's values: NFC, characters tags can't hold removed (`AC/DC` gives
  `ACDC`), spaces tidied, the first alternative of a fallback with a value,
  then a literal fallback, then `Unknown <Field>` from the first field that
  applies; a track given two digits; the library's spelling of a tag it
  already has. A part the page can't know (`@BaseName`, `@FolderName`,
  `@DomainName`) stays as written, so `Files/@BaseName` previews as itself
* **Shown:**
  * In the selection bar, a field tag is a chip in its own color, distinct
    from the library's tags, new tags and operation tags, holding the rule;
    its tooltip gives the previews (up to 10 files, then how many more)
  * On the info line ([WEB-05](#web-05)), a queued field tag follows the
    queued tags as the file's preview (`Artist/Pat Benatar/Best Shots`), in
    the field tag's color, with the rule in its tooltip. Its × unqueues it
    for this file. A queued removal strikes through the tag it previews. A
    file SIL will leave out shows the rule, dimmed
  * Recent tags ([WEB-25](#web-25)) show the rule, with the previews in the
    tooltip
* **Queued as any tag:** one entry per change, in the manifest's tag changes
  ([WEB-23](#web-23)), as a `TAG=` or `UNTAG=` block. A value with `|` needs no
  quotes in a manifest. A comment before the tag changes says that SIL fills
  in the fields
* **Done** for a file once it has the tag its preview gives (a removal, once
  it hasn't), or, as the page can't be sure of its preview, once the data is
  rebuilt after it was queued, as operations are ([WEB-27](#web-27))
* **Recent tags** keep the rule ([WEB-25](#web-25)), so a rule used once is
  easy to repeat. It is ticked where every target file has its preview, or
  has the rule queued. Field tags are not offered among the library's tags,
  and a value filled in by SIL appears as a plain tag after the next
  `BUILDWEB`
* Not taken: fields in the name box. `@` is a legal name character
  ([REQ-16](#req-16)), so names can't take fields without a new rule.
  Titles and artists are searched without tags by a text match in the filter
  box ([WEB-47](#web-47))

<a id="web-34"></a>
# WEB-34 Audio in the page's data

`BUILDWEB` puts audio files in the page's data, with what the page shows of
their metadata and art. Until WebSIL shows audio ([WEB-01](#web-01)'s Audio
section), the page leaves these rows out

* Audio files are rows of `web/imageData.js` as any stored file is (ID,
  suffix, file size, date added, tags, name), so tag filters, the selection, the
  queue and the manifest work on them unchanged: an ID is used wherever a
  hash is ([AUD-02](#aud-02)). The build counts them apart: `12 images and 3
  audio files, 40 MB`
* Their metadata is in `web/audioData.js`, written at every build from the
  cache (below), which takes no probing. For each file: Title, Artist, Album
  Artist, Album, Disc, the number of discs, Track, Genre, the year
  (`@OriginalYear|@PublishedYear`, [TAG-05](#tag-05)), the length in whole
  seconds, its art, then Composer, Published Year, Original Year and Source,
  which the page uses to preview field tags ([WEB-33](#web-33)). Artists
  (track, album and composer alike), albums, genres, sources and art are
  numbers into lists, as tags are. A library without audio gets one with
  empty lists
  * It also holds the supported fields ([WEB-33](#web-33)), for every
    library: their names, kinds of file and source names
  * The number of discs is the only thing kept that TAG-05 drops: the page
    shows the disc only with evidence of two or more
    ([WEB-37](#web-37)). It is read from the disc tag (`1/2`), or else from a total tag
    (`DISCTOTAL`, `TOTALDISCS`). Single-disc purchases say `1/1`; Bryan Adams' *Anthology*
    says `1/2`
  * Values are read as TAG-05 reads them (the first of a field's sources with
    a value; numbers by `audioNumber`, years by `audioYear`), converted to
    NFC with line breaks and other control characters as spaces and runs of
    spaces squeezed, but otherwise kept as the file spells them (`/`, `:`,
    quotes), as they are shown, not made into tags
  * Nothing else from the file: no comments, `PRIV` frames, copyright or
    licence text, or store markers' values ([REQ-10](#req-10), TAG-05)
  * One ffprobe call reads a file's tags, length and cover (`audioProbe`)
* **A cache**, `web/cache/`, keeps the build fast: ffprobe takes about 45 ms
  a file over NFS, so probing every file at each build would take 7 to 8
  minutes for 10,000 tracks. A build probes only files that are new or have
  changed, and drops what it holds for files no longer stored. It says how
  many it read (`Audio metadata: read 1 of 812 files, the rest from
  web/cache/`), and a build that reads 20 or more says so first: `[i] Reading
  the metadata of 812 audio files (about 41 seconds)`
  * Everything in `web/cache/` is derived: deleting it costs one slow build,
    never data. It needs no change to loading, and libraries loaded before
    it need no upgrade
  * **Layout**, made so a change rewrites as little as possible:
    * `web/cache/version`: a comment, then the cache's format number and a
      SHA-1 of what its values depend on: the field list
      (`src/tagFields.tsv`, TAG-05) and the art rule (the pixel cap, and
      `SHRINK` with the parameters it reads, as the configuration files set
      them; `MAXEDGE` too, when set, so an upgrade alone empties no cache). If it differs (SIL upgraded, a field added, `SHRINK` changed in
      `sil.conf`) or can't be read, the cache is emptied, with a note, rather
      than mixing rows read under different rules
    * `web/cache/audio/xx.tsv`: one file per ID prefix, as `images/xx/`, two
      comment lines naming the columns, then one row per audio file, sorted
      by ID: the ID, file size, modification time and change time (to the
      nanosecond, as `find -printf '%T@ %C@'` gives them), the art's file
      name (or empty), then the values. Tab-separated, with `\` escaped, so
      the values go into the page's data as they are. A build rewrites only
      the files whose rows changed, each from a temporary file moved over the
      old one, so an interrupted build leaves every file whole
    * `web/cache/art/<sha1>.<jpg|png>`: the covers (below)
  * **Drift:** a row is used only while the file still matches it. Anything
    else is a miss, which costs a probe, never a stale value. Each way the
    library can change under the cache, and how it is caught:
    * A file stored or removed (loading, `REBUILD`, operations): the IDs in
      `images/` against the rows. Rows for IDs no longer stored are dropped,
      and a shard left with none is removed
    * A file changed in place, keeping its ID, as only the audio stream is
      hashed ([AUD-02](#aud-02)): art added by `ALBUMFOLDER`, a `REFETCH`, a
      metadata write, an outside tag editor. Its file size, modification time or
      change time differs. The change time is checked as well because tools
      can set the modification time back (`touch -r`, tag editors that keep
      timestamps) but not the change time, and because an ID3 rewrite within
      its padding keeps the file size. A change of owner or mode also moves it,
      which costs one needless probe
    * SIL's fields or cleaning, or the art rule, changed: `version`
    * The library copied, restored or cloned: every row misses once (the
      change times are new, or a git clone has no cache), and the build says
      how many it reads
    * Art that no row names: removed at the end of the build
    * A row that can't be read (a damaged file, too few columns): a miss
* **Art:** a file's first cover picture (the stream with disposition
  `attached_pic`) is copied byte for byte (`ffmpeg -c:v copy`; a picture
  neither JPEG nor PNG is made PNG) and named by the SHA-1 of that copy, so
  tracks sharing a cover share one file, which the browser loads once (the 15
  tracks of the sample CD rip share one). A file whose cover is already
  there costs no more work. Art is in the cache because it is derived from
  the files, and comes and goes with them
  * **Capped at 800 pixels** (decided 2026-12-19): a cover wider or taller
    is scaled down to fit 800 by 800, keeping its shape and format (JPEG at
    the quality ImageMagick estimates for the original). `SHRINK` caps bytes,
    not pixels: a 3000-pixel cover fitting 400 KB would stay 3000 pixels, and
    the browser would decode it at full resolution (about 36 MB of memory) for a
    180-pixel tile. 800 pixels is more than the full window view shows of a
    cover beside its details. Image tiles still decode full images;
    thumbnails for them would be a separate improvement
  * Then the copy follows the library's image rules, `SHRINK` and its
    parameters ([REQ-07](#req-07)), as `ALBUMART` covers do when stored
    ([AUD-04](#aud-04)). These are as `~/.sil.conf` and the library's
    `sil.conf` set them, not the command line or a manifest (decided in
    step 7's review, 2026-12-19): a one-off `sil SHRINK=300k <url>
    BUILDWEB` is for the files it loads, and would otherwise empty the
    cache, then empty it again at the next build. Only the copy in `web/cache/art/` is changed: the
    audio file keeps its own art, as store files are kept as sold. It is a
    derived copy, so where shrinking would refuse an image (`SHRINKFAIL`,
    transparency without `FLATTEN`, ImageMagick failing) the art is kept as
    it is, with a note, and the build goes on. `SHRINK=0` (the default)
    leaves its bytes alone; the pixel cap still applies
  * A tile or view whose art fails to load (eg a git clone before its first
    `BUILDWEB`) shows the notes, as for a file with no art
  * A file with no art has none: no `folder.jpg` is looked for, as art lives
    in the file (AUD-04 puts it there)
* **Git:** the library's `.gitignore` lists `/web/cache/`, with `GITWEB`
  ([WEB-02](#web-02)) or without: the cache is derived, and purchased covers
  are the store's. So all art is kept out, not only that of commercial files.
  New libraries get the line from the template; `BUILDWEB` adds it to older
  ones
* `web/silStamp.js` changes ([WEB-01](#web-01)) count audio stored or removed,
  as for images, so the notice says when the data is out of date

<a id="web-35"></a>
# WEB-35 Audio tiles

* An audio tile shows its art ([WEB-34](#web-34)), fitted or filling it as
  Tiles says ([WEB-17](#web-17)), as image tiles do. Its colors follow the
  theme and accent ([WEB-11](#web-11)); audio adds none of its own
* With no art, or art that fails to load (eg a git clone before its first
  `BUILDWEB`), it shows musical notes on a plain background in the theme's
  colors: one inline SVG symbol, reused by every tile, so no image to load
* Its title is along the bottom from the left, in white with a dark shadow so
  it reads over any art, up to two lines, then cut with `…`. Under it, smaller,
  the artist, on one line cut with `…`, left out when the file has none. No
  type label and no shade under the title
  * The title is the file's name ([REQ-16](#req-16)), with its number if
    shared (`Joy~2`), or a queued name in its place, so renaming one changes
    what its tile says. A name is the metadata title unless renamed
    ([AUD-03](#aud-03)). With no name, the title metadata, else the short ID
* While the sort is Album ([WEB-16](#web-16)), in either layout, the tile says
  more, on three lines, each cut with `…`:

      Title
      Artist : Album
      Disc # - Track #

  * What the file lacks is left out with its separator (eg `Album` alone, or
    `Track 3`), and a line with nothing to say is left out
  * The disc is shown only when the album has two or more: the file, or another
    in the library with the same album and album artist (else artist), says so
    (`1/2`) or is on disc 2 or later. So every numbered disc of the album shows
    it, disc 1 included
  * Any other sort shows the title and artist as above
* Clicking it opens the full window view ([WEB-36](#web-36)); in selection mode
  it selects. The tick box, the queued dot and the selected outline are as for
  images ([WEB-03](#web-03), [WEB-31](#web-31))
* The tooltip: the title, `Artist, Year`, the album, `type · length · file
  size`, the date added and the tags, leaving out what the file lacks
* Tiles out of view don't load their art ([WEB-30](#web-30))
* A play button, a triangle in a circle, in the bottom right corner, shown
  only while the pointer is over the tile, and always on the tile of the file
  the player holds. Where there is no hover (a touch screen,
  `@media (hover: none)`), always shown. Clicking it plays the file
  ([WEB-37](#web-37); in a playlist, [WEB-38](#web-38)) and doesn't open the
  full window view; in selection mode it still plays
* The tile of the file the player holds is outlined in the accent color (not
  yellow, so it doesn't look selected), and its button is a pause button while
  it plays, so the pointer is already on Pause

<a id="web-36"></a>
# WEB-36 Full window view of audio

* The full window view steps through audio as through images
  ([WEB-04](#web-04)): an audio file is shown as its art (or the notes),
  fitted to the window as a square above the info line. Zoom
  ([WEB-06](#web-06)) doesn't apply, as for video, and says so
* Its title, as on its tile, large, over the bottom of the art with the same
  shadow, and `Artist · Year` under it, smaller. A name queued in the info line
  changes it at once
* Clicking steps, as for images (the left third back)
* The info line ([WEB-05](#web-05)) as for any file, with the length after the
  file size (`3:07`, or `1:02:09`), and in Extended the type
* Arriving at an audio file never plays it
* The slideshow ([WEB-07](#web-07)) skips audio: it moves to the next image,
  and ends at the last image as now
* The art of the next file is loaded ahead, as the next image is (never the
  audio file itself)
* A larger play button at the bottom right of the art, as on the tile
  ([WEB-35](#web-35)): always shown, a pause button while the file plays.
  Clicking it doesn't step

<a id="web-37"></a>
# WEB-37 The player

A small player floating over the page plays one file, or a playlist
([WEB-38](#web-38)): the art (or the notes), 58 pixels square, at the left,
the full height of the first two rows; beside it the title row, then `|◀◀`,
Play / Pause and `▶▶|` on one line with the track; the playlist line under
both. About 430 pixels wide

* **Fallback to the browser's own controls:** the custom player must be easy
  to give up if a browser change ever blocks it. So:
  * One `<audio>` element does all the playing, and is the only source of
    truth: the custom controls only call its methods (`play`, `pause`,
    `currentTime`, `volume`) and redraw from its events (`play`, `pause`,
    `timeupdate`, `ended`, `volumechange`, `error`). Playlists, Media Session
    and the keys work through the same calls, never through the controls
  * In native mode the player keeps its frame, title, `|◀◀`, `▶▶|`, `ⓘ`, jump,
    `✕` and playlist line, and shows the element's own controls in place of Play,
    the track and the volume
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
  * It always opens at the bottom right. A dragged spot lasts while the
    player is open; once closed, it opens at the bottom right again, and
    nothing is kept per browser
* **Parts:**
  * The title at the top, as on the tile ([WEB-35](#web-35)), cut with `…`
    (the full title in its tooltip and the info). At its right, the volume,
    `ⓘ`, jump and `✕`
  * Play / Pause, which starts paused when autoplay is refused, else playing.
    A key press is the gesture browsers ask for before sound, as a click is,
    so Space in the full window view plays at once ([WEB-39](#web-39))
  * `|◀◀` back to 0:00, and `▶▶|` to the end: a single file then sits paused
    at the end, with the elapsed time equal to the total; a playlist moves to
    the next file. In a playlist, `|◀◀` within the first 3 seconds of a file
    goes to the previous one (from the first, to the last, as the playlist
    wraps); its tooltip says so. A single file always goes back to 0:00
  * The track: elapsed time at its left from `0:00`, the total at its right,
    which doesn't change (from the data, [WEB-34](#web-34), else the
    element's). Clicking it moves playback to that point; dragging along it
    does too. Times are `m:ss`, or `h:mm:ss` from an hour
  * In a playlist, a line under the track: `Next: <name>` (on the last file,
    the first, as the playlist wraps), and its place, `3 / 16`, at the right
* **Volume:** a small speaker whose icon shows the level (muted, low, high).
  Hovering or clicking it, or the wheel over it, opens a slider about 100
  pixels tall beside the player (above it, or below near the top of the
  window, never over its controls), with the level as a number at its top:
  top is full, bottom mutes. The wheel and dragging change it; it closes a
  moment after the pointer leaves. A volume key (Up / Down,
  [WEB-39](#web-39)) shows it for a moment
  * The slider follows loudness as heard: the element's volume is the
    slider's position squared, so half way is a quarter of full power rather
    than barely quieter. The number shown is the slider's position
  * It starts at full on each load; the level isn't kept
* **Info:** hovering `ⓘ` shows, until the pointer leaves it, only the fields
  the file has, with no placeholders:
  * The title (the metadata title, else the name)
  * `Artist · Year`
  * Genre
  * Album, and under it, indented, `Disc 2 - Track 7`. The disc is shown only
    with evidence of two or more discs: a total of 2 or more (`1/2`), or a
    disc number of 2 or more (`2`, with no total). Not for `1/1` or a bare
    `1`, so most files say just `Track 7`
  * `file size · length · type`
  * Clicking `ⓘ` pins it, with its own `✕`, until that or `ⓘ` is clicked
* **Jump:** a crosshair, "Jump to fullscreen view for this file",
  opens the full window view ([WEB-36](#web-36)) at the player's file, from
  the grid or from another file, so its context menu ([WEB-24](#web-24)) is a
  right-click away. It stops a slideshow. A file the view no longer holds,
  filtered out since it was played, can't be shown: a toast says so
* One file plays at a time: starting any playback stops what was playing,
  whatever started it. Videos in the full window view play muted
  ([WEB-04](#web-04)), so they don't count
* Its buttons, and the play buttons of [WEB-35](#web-35) and
  [WEB-36](#web-36), don't take the keyboard's focus, so a key never presses
  the last one clicked
* A file that fails to play (eg missing, or not supported by this browser)
  says so in a toast; a playlist moves to the next, unless every file of it
  has failed in turn
* **Media Session:** the title, artist and album are given to the browser,
  with play, pause, stop, previous, next and seek, so the keyboard's media
  keys and the desktop's now-playing panel work. No art is given: Chromium
  refuses art given as a `file://` address, and the page can't read an
  image's bytes to make a `data:` address ([WEB-01](#web-01)), so the panel
  shows a generic icon. (A later option: a small `data:` thumbnail per
  cover, `web/cache/art/<sha1>.js`, loaded with a `<script>` element when
  its file starts playing)

<a id="web-38"></a>
# WEB-38 Playlists from the view

* The Play audio button, right of the Slideshow button ([WEB-03](#web-03)),
  plays the audio files shown, as the slideshow shows the images. Its icon is
  a note with a play triangle, and its tooltip says
  `Play 12 audio files in the current view`
  * With no audio shown, it is disabled, with the tooltip "No audio files in
    the current view", so the buttons after it never move
  * Its tooltip, as every toolbar tooltip, is drawn over the tiles and the
    tree, never under them
* The playlist is the audio shown when it is pressed, in the order shown (the
  sort, [WEB-16](#web-16)), each file once even where By Tag shows it under
  several tags ([WEB-18](#web-18)), at its first place. Images are left out.
  Shuffling is Random sort and Shuffle, as for images
* It is fixed when made: changing the filters or sort while it plays doesn't
  change it. Pressing the button again replaces it with what is shown now,
  from its first file
* Playing a file that is in the playlist (a tile's button, the full window
  view's button) keeps the playlist and jumps to that file, which plays from
  its start; the files after it follow as before. Playing the file already
  playing pauses or resumes it, as its button shows
  * A file not in the playlist (shown since by a filter change) replaces the
    playlist and plays on its own, as with no playlist, so a playlist is
    changed only by the Play audio button or by this
* Each file plays from the start, the next starting when it ends (from the
  `ended` event, never a timer, so it continues in a background tab). The
  player shows the file playing and the next ([WEB-37](#web-37))
* There may be a short break between files: true gapless playback needs Web
  Audio, which gets silence from `file://` pages. Accepted
* The playlist wraps: after the last file the first plays, and so on until
  paused or closed. `▶▶|` on the last file goes to the first, and `|◀◀`
  within 3 seconds of the first goes to the last. A playlist of one file
  plays it again. No toast at the wrap; the player's `1 / 16` shows it
* **Formal playlists** (M3U) are a later requirement

<a id="web-39"></a>
# WEB-39 Player keys

Keys, with no dialog or context menu open, as for the other keys
([WEB-04](#web-04)). The full window view's key help lists them, and the
grid's filter help (`?`) those of the grid

* **Typing comes first:** while the focus is in anything that takes text (the
  filter box, the selection bar's tag box, the info line's name being edited:
  `input`, `textarea`, `select` or `contenteditable`), or an input method is
  composing (`isComposing`), every key goes to the text and none to the
  player or the view. Space types a space, `M` an `m`, `,` a comma. Escape
  keeps its use of leaving the box first. (The context menu's name and tag
  boxes are covered by the menu taking the keys.) A browser test types each
  player key into each box, with music playing, and checks the text and that
  playback didn't change
* **Space:**
  * With the player open: plays or pauses it, always, in the grid and the full
    window view alike, on an image or not
  * Otherwise, in the full window view: on an audio file, plays it on its own
    (never as a playlist of one); on an image, starts the slideshow
    ([WEB-07](#web-07))
  * Otherwise, in the grid: nothing at all. The page takes the key, so the
    browser doesn't scroll either
* **`S`:** starts or pauses the slideshow in the full window view, whether or
  not the player is open. In the grid, as the Slideshow button.
  Shift-insensitive ([WEB-07](#web-07))
* **Up and Down:** while the player is open, in the grid and the full window
  view, volume, 5 points a press, showing the slider for a moment; not when a
  control has used them, such as the calendar. Otherwise, in the full window
  view, they step, as Left and Right do ([WEB-04](#web-04))
* **`,` / `<` and `.` / `>`:** in the full window view, the slideshow's delay
  ([WEB-07](#web-07))
* While the player is open, in the grid and the full window view:
  * `M` mutes, and again restores the level. Setting the volume while muted
    unmutes, from the level set
  * Shift+Left and Shift+Right seek back and forward 10 seconds, within the
    file (unshifted they still step)
  * `[` and `]` go to the previous and next file of a playlist, wrapping as
    it does ([WEB-38](#web-38)); with a single file they do nothing
* The keyboard's media keys, through Media Session ([WEB-37](#web-37)), work
  even when the page isn't focused

<a id="web-40"></a>
# WEB-40 Tag tree menu

* Right-clicking an entry in the tag tree ([WEB-21](#web-21)), a tag, a `LINK`
  alias or a `SEEALSO` link, opens the tree menu. Shift+right-click leaves the
  browser's own menu, and the menu ends with a note saying so, as the context
  menu does ([WEB-24](#web-24)). Reserved tags (`Untagged`) get no menu
* It starts with a header naming what it acts on:
  * A tag: `Tag: Animal/Mammal/Moose`
  * An alias: `Symbolic link:`, then `From: Science/Meme` and
    `To: Meme/Science`
  * A see-also link: `See also: Meme/Funny`, and where it is, `In: Meme/Silly`
* Then `Pin tag`, or `Unpin tag` for one already pinned ([WEB-52](#web-52)), the
  entries that pin and unpin a tag's children, and
  the operations that apply, labelled with the parameter each queues, each with
  an ⓘ to its left whose tooltip is the operation's info text:

  | Operation | Tag | Alias | See also | Queues |
  | --------- | --- | ----- | -------- | ------ |
  | Pin tag   | ✓   | ✓     | ✓        | Nothing: pins the tag in this browser |
  | Pin all # child tags | ✓ |   |          | Nothing: pins them in this browser |
  | Unpin # child tags | ✓ |     |          | Nothing: unpins them in this browser |
  | MAP       | ✓   |       |          | `REMAP='SRC -> TGT'` |
  | LINK      | ✓   |       |          | `LINK='SRC -> TGT'` |
  | TAGRENAME | ✓   | ✓     | ✓        | `TAGRENAME='SRC -> TGT'` |
  | SEEALSO   | ✓   |       |          | `SEEALSO='SRC -> TGT'` |
  | Remove    |     | ✓     | ✓        | `LINK='SRC -> !TGT'` or `SEEALSO='SRC -> !TGT'` |
  | Unqueue   | ✓   | ✓     | ✓        | Takes the entry's queued tree changes off the queue |

  * MAP is written as `REMAP=`, its canonical name. Pin tag acts at once, with no
    box, and closes the menu. On an alias it pins the alias, and on a see-also link
    the link's target. The two for child tags are shown only where they would do
    something ([WEB-52](#web-52)). Remove is `Remove link` or
    `Remove see also`, and queues at once, with no box. Unqueue is last, and
    shown only on an entry with a queued tree change ([WEB-41](#web-41))
* Picking an operation opens, beneath it, its info text and a tag box with
  autocomplete ([WEB-28](#web-28)) that takes an existing tag or a new one.
  Enter queues it and closes the menu. Escape, or picking the operation again,
  backs out to the list
  * When the box opens, the menu moves up as far as needed for 15 entries to
    fit beneath the box, so a menu opened near the bottom of the window doesn't
    cut its list short. The menu's top stays in the window; in a window too
    short for both, the list scrolls. LINK's list on a tag opens above the box
    (see below), so its menu stays put where 15 entries fit there
  * For TAGRENAME the box starts filled with the current path, its text
    selected, as fixing a spelling is its use, and its list offers the text
    typed first. A see-also link's box takes its new name, so has no
    autocomplete
  * A pick from the list that matches the text typed in all but case keeps
    the case typed, so a case-only rename can be queued
* LINK on a tag adds, beneath its tag box, a checkbox `Add link as child of
  selected tag`, with an ⓘ to its left. Checked, it shows a `Link Name` box
  and a `Done` button: the link is made as a new child of the tag, which
  stays as it is, and no files move. It queues `LINK='TAG/NAME -> TARGET'`,
  a LINK whose source is new, eg `LINK='Artist/Mozart/Classical ->
  Music/Genre/Classical'`
  * The Link Name follows the target, taking its last level (`Classical` for
    `Music/Genre/Classical`), until typed in. Emptied, it follows again
  * Enter in the tag box, or a pick from its list, takes the target and
    moves to the Link Name. Enter there, or Done, queues it. The tag box's
    list opens above it, room allowing, so it doesn't cover the checkbox
  * Done refuses, with a reason: no name (`Enter a Link Name, or uncheck 'Add
    link as child of selected tag'`); a name with `/` or `:`, as the link is
    one level down, or with what a tag level can't hold ([TAG-03](#tag-03));
    a name already in the tag, as a tag, alias or see-also link; a reserved
    target; and a target that would loop: the tag itself, a tag above it, or
    the new link or inside it
* The box refuses, with a reason, what SIL would refuse ([REQ-11](#req-11)):
  the source itself, for MAP and LINK a target inside the source, and reserved
  tags. A TAGRENAME that changes only the case is taken, with SIL's note on
  case
* It closes as the context menu does: Escape, a click outside it, scrolling the
  tree and resizing the window
* Info texts:
  * **Pin tag**: Keep this tag in the Pinned tags pane, which is shown beside the
    menu when you right-click an image. Clicking a tag there adds it to the image, or
    removes it, and the menu stays open, which makes it quick to give many images a
    similar set of tags. Pins are kept by this browser, and in bookmarks. Nothing in
    the library is changed
    * For a see-also link, added: This is a see-also link; the tag it points to
      will be pinned
  * **Pin all child tags**: Pin every tag below this one, at any depth, as Pin tag
    would pin each. A symbolic link is pinned itself, and a see-also link pins the tag
    it points to, but not the tags below either one's target. Child tags already
    pinned stay pinned
  * **Unpin child tags**: Unpin every pinned tag below this one, at any depth,
    including the tags its see-also links point to. This tag itself, if pinned, stays
    pinned. Nothing in the library is changed
  * **MAP**: Move all the content currently in this tag to a different tag,
    which will be created if it does not already exist. After content is
    moved, this tag will be removed. SIL will remember this mapping, and will
    automatically map future tags against the old tag to the new one. Intended
    to harmonize similar terms, eg Mood/Joyous -> Mood/Happy
  * **LINK**: Replace this tag with a symbolic link pointing to a different
    tag, which will be created if it does not already exist. All content
    currently in the tag will be moved to the new tag. The link will remain in
    the tag tree, and any future files assigned to it will instead go to the
    link's target. The link will be 'recognized' by any parent tags, so viewing
    those tags will include files within the link. Intended to allow tags to
    'be in several places at once', eg Genre/SciFi/Star Wars -> Movie/Star Wars
  * **TAGRENAME**: Rename this tag to a different one, which will be created if
    it does not already exist. After content is moved, this tag will be
    removed. Unlike MAP, TAGRENAME is not remembered for the future. Intended
    for one-off fixes, such as misspellings, eg Artist/Vincent van Go ->
    Artist/Vincent van Gogh
    * For an alias, added: This is a symbolic link; this action will rename
      the link within its parent tag. If you want to rename the target of the
      link, perform the same action on the target: SIL will refresh the links
      to follow the rename.
    * A see-also link's rename, and both Removes, have texts of their own
  * **SEEALSO**: Add a symbolic link within this tag to a related tag. This
    link is for navigation purposes only, to allow jumping to a tag that is
    similar. Unlike LINK, any files within the See Also target tag will NOT be
    collected under the link's parent tag. Intended to ease navigation within
    related tags, eg Reaction/Confused -> See Also: Reaction/Concerned
  * **Add link as child of selected tag**: Select this box if you wish for
    the current tag to remain in place, and the link to be created as a child
    of it. You will be given the option to name the link. No content will be
    moved with this option, just a new child link created

<a id="web-41"></a>
# WEB-41 Queued tag tree changes

Extends the queue and manifest ([WEB-23](#web-23)) and the dialog
([WEB-32](#web-32)) to the tree menu's changes ([WEB-40](#web-40))

* Each is a queue entry of its own, naming tags and no images: the operation,
  source and target. A removal is `LINK` or `SEEALSO` with a `!` target, and a
  see-also rename's target the name after the prefix. It also records when the
  data it was made from was built, as tags may change since
  ([WEB-48](#web-48))
* As it names no images, it never changes how a file stands with a tag. With any
  kind queued, every menu opens and works as it does without
* A new change replaces one of the same operation queued for the same entry,
  as the latest is meant, except that `SEEALSO`s to different tags are all
  kept. A new child link ([WEB-40](#web-40)) is an entry of the tag it is made
  in, and replaces only one of the same Link Name there. Different operations on one entry are all kept, in queue order.
  Unqueue takes off all of an entry's changes
* Done detection on reload, from the data:
  * `REMAP` once the data's remaps have the source; `LINK` once its aliases
    have it
  * `TAGRENAME` once the source is gone from the tags, aliases and see-also
    links, tags below it included (a branch with no tag of its own, eg
    `Animal`, is still there while `Animal/Dog` is). A case-only rename is done
    once a path is spelled as the target
  * `SEEALSO` once the data's see-also links have the link, or for `!` lack it
  * A change that a later move in the block carries along is done once that
    move is, eg a `SEEALSO` added in `Animal/Dog`, then `Animal/Dog` renamed
* Undone tree changes are kept on reload, after the rest of the queue, in
  their order
* In the manifest they form one block, after names and before operations
  ([WEB-23](#web-23)), each line preceded by a comment saying what it does. A
  `LINK` that moves images still asks at the terminal ([REQ-11](#req-11)), and
  its comment says to expect it. A new child link's comment says no files
  move
* Each names the tree as WebSIL showed it, so the block is put in an order that
  keeps those names valid:
  1. Link removals (`LINK` or `SEEALSO` with `!`), as a link names its target:
     `LINK='Funny -> !Meme'` comes before `TAGRENAME='Meme -> Joke'`, which
     would first repoint `Funny` to `Joke`
  2. Changes to links only: `SEEALSO` additions, new child links, and alias
     and see-also renames. A later move carries them along, repointed or moved with their
     folder
  3. Moves of tags (`REMAP`, `LINK`, a tag's `TAGRENAME`, case-only included).
     A move comes before one that moves its source or its target:
     `Animal/Dgo -> Animal/Dog` before `Animal -> Fauna`, else `Animal/Dgo` is
     gone, and `A -> B` before `B -> C`, so `C` gets `A`'s files too, as tag
     changes are carried by a rename
  * Otherwise, and in a loop (`A -> B`, `B -> A`), queue order
* The badge counts each tree change as one ([WEB-32](#web-32))
* The tree marks an entry with a queued change, in the queued color with a
  dotted underline and the manifest lines as its tooltip; its menu offers
  Unqueue ([WEB-40](#web-40))

<a id="web-42"></a>
# WEB-42 Find tag

* The Find tag box sits in the tag tree's pinned tools, between Expand all and
  `?`, with a magnifier inside it on the left ([WEB-21](#web-21))
* Typing in it shows only the tree's entries whose own name holds the text,
  case ignored: `an` finds `Animal`, but not `Animal/Dog`, as `Dog` lacks it.
  Tags, `LINK` aliases and `SEEALSO` links match by their name, not by their
  target. A `SEEALSO` link's name keeps its `See also - `, so `see also` finds
  every link
* Ending the text with `+` also shows every entry below each one found, at any
  depth: `an+` shows `Animal` and all the tags below it
* The tags above an entry found show too, greyed and open, as the way to it.
  Without `+`, a tag found keeps the entries below it, closed, unless one of
  them was found too
* Where the text is in a name is highlighted. When nothing is found, the tree
  says "No tag matches"
* While the box holds text, an `×` button at its right, tooltip `Clear`, empties it
  and leaves the keyboard's focus in it, in the gallery and in the full window
  view ([WEB-46](#web-46))
* Escape in the box clears it, and a second Escape leaves it. Clearing the
  search puts the branches back as they were open or closed before it began;
  Collapse all and Expand all during a search set what is put back
* A search changes no filter, and is not kept in the page's address. Clicking a
  `SEEALSO` link whose target the search hides clears the search first

<a id="web-43"></a>
# WEB-43 Context menu: menu bar

* A row of small icons at the top left of the context menu
  ([WEB-24](#web-24)), from left to right: the gear, Open in new tab, Select,
  and Bookmark ([WEB-45](#web-45)). More may follow. The name box
  ([WEB-26](#web-26)) is on the row below
* They are drawn the same size and weight, about the height of the name box,
  in the menu's text color. Unicode symbols differ in size from font to font
  (⚙ is drawn half the size of 🧲 in some), so each is a small inline SVG
* Hovering one gives its tooltip. Tab reaches them, and Enter or Space acts as
  a click. The menu still opens with the tag box focused
* They act on the file clicked, never the rest of a selection the menu targets

## The gear

* Tooltip `SIL utility actions`. Clicking it opens the gear menu under it;
  clicking it again, or Escape, closes the gear menu only
* The gear menu starts with a heading, `Add SIL utility actions to manifest:`
* Then the operations ([WEB-27](#web-27)), by friendly names, purple as in
  autocomplete; then, after a line, the removal in red; then, after a line,
  `Copy ID`. Each has a tooltip saying what it does, its text wrapped:

  | Entry | For | Tooltip |
  | --- | --- | --- |
  | `Export Image` (`Export Video`) | `SILMAKEGIF`, left out for audio | Queues a SILMAKEGIF manifest operation to export this image (video) as a GIF file |
  | `Copy to Other Library` | `SILCOPY` | Queues a SILCOPY manifest operation to copy this file and its tags into a different SIL library. See the Move operation below if you would also like the file to be removed from this library. The manifest text will include guidance to configure the copy. |
  | `Move to Other Library` | `SILMOVE` | Queues a SILMOVE manifest operation to move this file and its tags into a different SIL library, and then remove the file from this library. See the above Copy operation if you want the image to remain here. The manifest text will include guidance to configure the move. |
  | `Refetch From Source` | `SILREFETCH` | Queues a SILREFETCH manifest operation to freshly import this file from its original source. Generally used if you wish to change settings that modify the file on import, such as SHRINK |
  | `Delete From Library` | `SILREMOVE` | Queues a SILREMOVE manifest operation to delete this file from the library. |
  | `Copy ID` | | Copy SIL's internal hexadecimal ID to the clipboard |

  * Later: with `SILEXPORT`, `Export Image` (`Video`, `Audio`, then offered for
    audio too) says: Queues a SILEXPORT manifest operation to export this image
    (video, audio) file to another format. The manifest text will include
    guidance to configure the export
* Picking an operation does what adding it in the tag box does, for the file
  clicked only, and a toast says what was queued. It closes the gear menu,
  leaving the context menu open
* An operation already queued for the file has a ↶ arrow (an inline SVG, as the
  icons) before its name. Clicking the arrow takes the file out of that queued
  operation, as the info line's `×` does; its tooltip says eg `Cancel the
  currently-queued SILCOPY request`. Clicking the entry itself queues nothing
  more ([WEB-27](#web-27))
* `Copy ID` copies the file's ID (an image's hash, or an audio file's ID) to the
  clipboard, and a toast says whether it worked. It closes the gear menu,
  leaving the context menu open
* The entry under the pointer, or the one Up and Down move to, is the one
  marked: only one is marked at a time. Enter picks the one marked

## Open in new tab

* The usual square with an arrow leaving its upper right corner. Tooltip `Open
  image in new tab` (`Open audio in new tab`)
* If the file has a name ([REQ-16](#req-16)), the address opened is that of one
  of its tag links, eg `tags/Date/2026/2026-12-27/Duck~2.png`, not the stored
  file in `images/`, so that saving it from the tab offers the name. Which link
  isn't important: its date tag's is used, as every file has one
  ([TAG-02](#tag-02)). A file without a name, or a date tag, opens from
  `images/`. A name only queued isn't used, as no link has it yet
  * Shift+right-click still gives the browser's own menu, whose own entry opens
    the file in `images/`
* Opens the file clicked in a new tab: an audio file plays in the browser's own
  player. It is a link (`target="_blank"`), so the browser's own settings
  decide whether the tab opens in the background: a middle-click or Ctrl+click
  opens it there in every browser. A page can't open a background tab itself,
  and most browsers bring a plain click's tab to the front. A page from `file://` can't read its images' pixels, so can't copy
  them; the browser's own menu can
* Leaves the context menu open

## Select

* A box, empty when the file clicked isn't selected. When it is, the box is
  filled with the accent color, rounded, with a tick, as the calendar fills the
  days chosen ([WEB-13](#web-13)), so it stands out. Tooltip `Select` or
  `Unselect`
* Clicking it selects or unselects the file clicked, as Ctrl+click does
  ([WEB-31](#web-31)): a first selection turns selection mode on. In the full
  window view the info line says `selected` or not at once, as `X` does
* The context menu stays open, and keeps its target and heading until it is
  next opened

<a id="web-44"></a>
# WEB-44 Selection mode feedback

In selection mode a tile click selects rather than opens ([WEB-31](#web-31)),
and that is easy to forget. Each such click says so, noticeably but briefly,
and points at what ends the mode.

* While selection mode is on, the Select button is in the selection's yellow,
  as the selection bar is, rather than the accent color
* A tile click in selection mode that changes the selection (a click, a tick
  box click, Ctrl+click or Shift+click) gives two signs at once:
  * A yellow dot flies in an arc from the tile's tick box to the selection
    bar's count when images are added, or out from the count to the tile when
    they are removed. A Shift+click range flies one dot, from the tile clicked
  * The twin pulse: the Select button rings once (a yellow ring spreading out
    and fading, its icon briefly yellow), and the count flashes yellow and
    swells. When adding, they start as the dot lands; when removing, as it
    leaves
* The pulses are strong (a ring of about 11 pixels, the count swelling to
  about 1.28 times, lasting about 0.8 seconds). A new click restarts them, so
  quick clicks never queue up animations
* A click that turns selection mode on (a first Ctrl+click, Shift+click or tick
  box click) gives no feedback: the mode appears then, which says enough.
  Selecting otherwise (the context menu's Select, `X` in the full window view,
  Select all shown) gives none either
* With the system's reduced motion setting on, only the colors flash: no dot,
  no spreading ring and no swelling
* The count has a tooltip, wrapped: `3 images in selection. Specify tags to add
  or remove, or a title, on the right, exit select mode using the checkbox icon in the menu
  bar above` (`1 image`)

<a id="web-45"></a>
# WEB-45 Bookmark a file

A bookmark ([WEB-20](#web-20)) that also opens SIL on one file: to share it
with someone using the same library, or to come back to where work stopped in a
long run of files.

* The context menu's menu bar ([WEB-43](#web-43)) has a Bookmark icon, to the
  right of Select: the same icon as the filter box's. Tooltip `Update URL with
  SIL settings and this image` (`this audio`)
* Clicking it writes the page's address as the filter box's bookmark does, the
  same settings and the same toast, plus the file clicked (`file`), and in the
  By Tag layout the section it was clicked in (`section`). Pinned tags are among the
  settings ([WEB-52](#web-52)). From the full window
  view it adds `full=on`. The context menu stays open
* Opening such an address (or changing to it) sets the page up as any other
  bookmark does, then goes to the file:
  * With `full=on`, the full window view opens on it
  * Otherwise the grid scrolls the file's tile to the middle of the window, and
    a ring in the accent color pulses around it three times, over about 2.5
    seconds. With reduced motion the ring stays still and fades
  * With the ring, a crosshair points at the tile: bars in the accent color,
    edged in white, through the tile's middle, across the grid's width and the
    window's height. They stop short of the tile and its ring, follow it as
    the grid scrolls, and pulse and fade with the ring, then go
  * In the By Tag layout, it goes to the file in `section`, or its first
    section if that one is gone
* Only the tiles up to the file are drawn, and the grid jumps there without
  passing the ones above it, so their images aren't loaded until scrolled to.
  With `sort=random` the file is wherever this shuffle put it
* If the address's pins need a choice ([WEB-52](#web-52)), the ring and crosshair
  wait for it
* A file that isn't shown (removed from the library, or no longer matching the
  filters) is listed in the note of settings that couldn't be used: `not among
  the files shown`. A `section` the file isn't in is ignored

<a id="web-46"></a>
# WEB-46 Tag tree in the full window view

The tag tree ([WEB-21](#web-21)) opened beside the full window view
([WEB-04](#web-04)): to explore the hierarchy, tag the file shown and change
the tree without leaving the view. It lets a tree of `LINK` aliases work as a
tag collection, eg `Tag Collections/Lab work` holding `Chemistry ->
Science/Chemistry`, `PPE -> OSHA/PPE` and so on, for tags often used together

* The tag tree icon, the same one as the gallery's, sits at the top left of the
  view, tooltip `Tag tree (T)`. Clicking it, or `T`, opens or closes the tree
* Open, the tree is a pane at the left of the window, the gallery pane's width
  and the window's full height, with the same tools: Collapse all, Expand all,
  Find tag ([WEB-42](#web-42)) and `?`. Long rows, ▸ and ▾ and the tree menu
  ([WEB-40](#web-40), [WEB-41](#web-41)) work as in the gallery
* The rest of the view moves right to make room: the image, video or audio art
  is fitted to the space left, at the same zoom level, re-centred
  ([WEB-06](#web-06)), and the info line, ✕ and the tree icon go with it
* Whether it is open is the full window view's own setting, apart from the
  gallery's `tree=open`: the browser keeps it, and the view opens with the tree
  as it was last left. Branches and the Find tag text are the gallery tree's
  own, shared between the two
* Clicks in it change no filter ([WEB-22](#web-22)). A click on an entry, with
  or without Shift, Alt or Ctrl, toggles a tag on the file shown, as the info
  line's tags do ([WEB-05](#web-05)):
  * A tag toggles itself
  * A `LINK` alias queues its own name, as the context menu would
    ([WEB-25](#web-25)), so it toggles the tag it stands for
  * A `SEEALSO` link toggles its target
  * Not assigned: queues adding it. Queued to be added: unqueues it for this
    file. Assigned: queues removing it. Removal queued: unqueues that, keeping
    the tag
  * Reserved tags (`Untagged`) do nothing
  * It acts on the file shown only, whatever is selected
* Entries are colored by the file shown, and again as it changes:
  * Assigned: blue background (`#2563eb`), white text
  * Queued to be added: green background (`#1f8a50`), white text
  * Assigned with its removal queued: dark red background (`#5a2320`), pink
    text (`#f3b5b1`), struck through, as the info line's chip
  * A `LINK` alias or `SEEALSO` link is colored as the tag it points to
  * Only the tag itself: a tag above an assigned one is colored only when the
    file has it too, eg `Animal` is plain for a file tagged `Animal/Dog`
  * A queued tree change keeps its dotted underline ([WEB-41](#web-41))
  * Branches aren't opened to show the file's tags: the tree stays as it was
    left as the view moves between files
* The info line's tags and the tree are one state: a change in either, or by
  the context menu, shows at once in both
* Clicks in the tree don't move the keyboard's focus, so the view's keys still
  work; typing in Find tag takes the keys as a name box does
  ([WEB-04](#web-04)). Escape in Find tag acts as in [WEB-42](#web-42); only
  with no box focused does it leave the view
* The tree's `?` help lists its full window clicks. The view's key help lists
  `T`

<a id="web-47"></a>
# WEB-47 Text filters

Files found by text in their name or ID, typed in the filter box
([WEB-19](#web-19)) as tags are

* While typing in the filter box, the first entry offered is always
  `Text Match: ` and the text typed, eg `Text Match: blah blah`, with the number
  of files it matches in the library, 0 included. The tags and patterns matching
  follow ([WEB-28](#web-28))
* The entry marked, which Enter or Tab picks, is the first tag or pattern
  offered, so typing a tag works as it did without text matches. Up reaches the
  text match. It is marked itself only when nothing else is offered
* Its text has a color of its own, in the light and dark themes, used for no
  kind of tag. The chip of a required text filter has the same color
* A text matches a file when any one of these holds it:
  * Its name ([REQ-16](#req-16)), with its number if shared, eg `Duck~2`
  * For audio, its title, artist, album artist or album
  * Its ID (an image's hash, or an audio file's ID), only when the text is 4 or
    more characters, all hex digits. Shorter text would match many IDs by
    chance
* Case is always ignored, and the text can be anywhere: `uck` finds `Duck`. It
  is one piece of text, spaces included: `blah blah` doesn't find `blah de
  blah`. Spaces at its ends are dropped. Every character stands for itself, `*`
  included; accents count
* Tags are not searched, unless `~` comes before the text: `~duck` finds files
  matching `duck` as above, and those with a tag holding it. A tag is matched by
  its whole path, by the same rules, so `~al/do` finds `Animal/Dog`. `LINK`
  aliases and `REMAP` sources are not searched. With `~` no tags are offered,
  only the text match
* `!` before the text leaves out the files it matches. It combines with `~`, in
  either order. Text after `=` is only ever a tag, so no text match is offered
* A `~` or `!` alone offers nothing. After the leading `!` and `~`, either is
  text like any other
* Each text filter is a chip, after the tag filters' chips, with its text in
  quotes to tell it from a tag: `"blah blah"`, `~"duck"`, and in red
  `!"blah"` or `!~"duck"`
* A file must match every required text filter and no excluded one, as well as
  every other filter. A filter for a text already filtered, ignoring case,
  replaces it, so it can be switched between required and excluded, or with and
  without `~`
* Names queued but not yet built, and queued tags, are not searched, as tag
  filters don't use queued tags
* The filter help (`?`) covers text matches, `~` and `!` before text, what is
  searched, and has examples. The filter box's hint says it takes text
* Possible later: `^` and `$` to anchor the text to the start or end. Until then
  they are ordinary characters (`^` is legal in a name)

<a id="web-48"></a>
# WEB-48 Several tabs at once

Several tabs may show one library, some with older data than others. They work as
one: no tab loses, or brings back, another's changes ([TECH-03](#tech-03))

## One queue

* Each library has one queue ([WEB-23](#web-23)) in a browser, shared by its
  tabs. The saved queue is the queue; what a tab holds is a copy of it
* Every action that changes the queue, or acts on what it holds (eg a tick that
  adds or removes), first rereads the saved queue, then applies only its own
  change and saves. So does making the manifest, to download or copy
* Existing rules then apply across tabs as within one: the latest of two
  opposite changes stands, whichever tab each was made in
* A control does what it showed when clicked, eg a recent tag without a tick
  adds the tag, even if another tab has queued that since. It is then not queued
  twice, nor undone. A name box left as it opened queues nothing
* A change taken off the queue in one tab is gone from all, and doesn't come
  back when another tab saves
* A tab shows another's changes (badge, tiles, info line, tag tree, and the
  context menu and queued changes dialog if open) as they are saved, and on regaining focus, in
  case the browser doesn't announce them for `file://` pages. This moves neither
  scroll, selection, filters nor text being typed
* A queued image that a tab's data lacks, eg one queued in a tab with newer data,
  stays in the queue, the badge's count and the manifest. Only loading a page
  drops changes as done or lost, as only then is its data the newest built
* If the browser refuses to save the queue (storage off or full), the tab keeps
  its own copy, and doesn't replace it with an older saved one. Once it can save
  again, its copy replaces the saved one, with anything other tabs saved in
  between. Accepted, as it is rare, and the two can't be told apart by age
* A tab opened with an earlier WebSIL knows none of this, and must be reloaded
  after an update
* Tabs share the queue when they have the same browser, profile and library
  path. A library opened by two paths (eg a link or another mount), or in a
  private window, has a queue for each

## Discarding

* Discard all changes ([WEB-32](#web-32)) empties the queue for every tab. The
  confirmation gives the number of changes, and says that it includes those
  from other tabs
* If the queue changed while it was asking, nothing is discarded, and it asks
  again with the new number

## Lost changes

* On loading, a queued change naming an image the data no longer has, as it was
  removed or replaced, is taken off the queue and listed as lost
* It isn't lost, but done, if the queue also has that image being removed, moved
  or refetched ([WEB-27](#web-27)): the manifest that did so made its other
  changes first. Nor is a copy, export or refetch that the data's build time
  shows as done
* A notice gives the number lost, and lists each change, eg `add Animal/Dog`,
  with the full hashes of its images. It says they may have been made already,
  if their manifest was run before the images went
* The notice stays, through reloads and in every tab, until dismissed, which
  dismisses it everywhere. Changes lost later are added to it. It is apart from
  the notice that the data is out of date ([WEB-01](#web-01)), as both may show
* The list is saved with the queue. It is only a record: nothing in it reaches
  the manifest

## Tag tree changes from old data

* Images are named by hash, so an old tab can't tag the wrong one. Tag tree
  changes ([WEB-41](#web-41)) go by name, and the tag may since have been
  renamed, merged or made anew
* One queued while the library has changed since the tab's data was built is
  taken, with a message that the tag tree may have changed, and to check the
  change or reload first
* In the manifest, a comment before each tree change made from data older than
  the library's last change says so, and gives when that data was built. This
  goes by the data the change was made from, not the tab writing the manifest
* A tree change queued by an earlier WebSIL has no such time, and no comment

## Display settings

* Changing a display setting ([WEB-01](#web-01)) saves only that one, keeping
  what other tabs saved of the rest. For one setting, the last change wins
* Other open tabs keep their look, and take the saved settings when reloaded, so
  that two tabs can be laid out differently
* The bookmark button ([WEB-20](#web-20)) also writes `tiles`, `gather` or
  `layout` where the tab differs from what another has saved, so that the
  address opens as the tab looks

## Pinned tags

* The pinned tags are shared as the queue is, but saved apart from it
  ([WEB-52](#web-52))

## Kept to each tab

* Filters, sort, the tag tree's open tags, scroll, selection and the player
  belong to a tab, and aren't saved ([WEB-01](#web-01))

## Not included

* The recent tags and the manifest's file name stay as they are
  ([TECH-03](#tech-03))
* A change to a replaced image isn't moved to its replacement. It could be, if
  `BUILDWEB` gave the page the log of replaced images

<a id="web-49"></a>
# WEB-49 Similar sort

Similar images shown side by side, to choose which to keep. They are those
recorded as pairs ([REQ-20](#req-20)), by a search or by a load that was in
doubt

* `BUILDWEB` puts the pairs in the page's data ([WEB-01](#web-01)), with their
  metric and score. A pair with an image that isn't stored is left out. Data
  built by an older SIL has none, and the page works as before
* Similar is one of the sorts ([WEB-16](#web-16)), offered only when the data has
  pairs. It is laid over the sort chosen before it, the underlying sort, as Album
  is:
  1. Clusters, as REQ-20 defines them: all images joined by pairs, directly or
     through others
     * Those with a PSNR pair first, as they are the most certain, then those
       with a `CROP` pair, then those with only `FINGERPRINT` pairs, which
       include the doubts from loading
     * Within each of these, by the cluster's best score by that metric, highest
       first. Ties are in the underlying sort, by each cluster's first image
     * In a cluster, the largest file first, then in the underlying sort
  2. All other files, in the underlying sort
* Clusters come from all the pairs, whatever the filters, so filtering never
  splits one. A cluster with only one file shown has nothing to compare, so that
  file is with the others. If a filter hides the image that joins two others,
  those two are still a cluster
* A pair stays after its images are reviewed and untagged. To see only those
  still to review, filter by the `DUPETAG` tag
* Neighbouring clusters are marked so that it is clear where one ends and the
  next starts: a bar under each of a cluster's tiles, in one of two colors in
  turn, and rounded at the cluster's two ends, so it doesn't rely on color
  alone. The picture is made a little shorter to make room, as its edges may be
  what differs. The marks are real elements, not generated content
  ([WEB-01](#web-01)), and don't hide other tile marks (selected, queued)
* How alike the images are is shown as eg `PSNR 33.9 dB`, `Crop 96.3%` or
  `Fingerprint 95.3%`:
  * On each bar, the image's surest and highest score with an image shown in the
    same cluster. It is empty for one joined to them only through others hidden
  * In the tooltip in this sort, and in the extended info line
    ([WEB-05](#web-05)) in any sort, a line for each of the image's pairs, surest
    first, naming the other image, shown or not. After five, the number left
* In the By Tag layout, each section is sorted by itself, so a cluster there has
  only the files in that section, and a file alone there is with the others
* The full window view and slideshow step through the files in this order
* With Random underneath, choosing Similar keeps the current shuffle, and the
  Shuffle button is hidden, as for Album
* Pairs are only shown: the page can't add or remove them. Images are tagged,
  untagged and removed as in any other sort, and one can be kept in place of the
  others of its cluster in one step ([WEB-50](#web-50)), or all of them marked as
  reviewed ([WEB-51](#web-51))

<a id="web-50"></a>
# WEB-50 Keep a duplicate

Choosing which of several similar images to keep means moving the others' tags,
name and sources to it, then removing them. One choice queues it all

* `Keep this duplicate version` is in the context menu ([WEB-24](#web-24)), just
  above its heading, of the grid and the full window view. It is there only in
  the Similar sort ([WEB-49](#web-49)), for an image whose cluster has another
  image shown
* A `?` beside it explains, on hover or focus, what it will queue, with the
  number of images to be removed
* It keeps the image clicked, even when the menu targets a selection
* The *others* are all the images of its cluster that the filters show, joined to
  it directly or through others, in whatever section of the By Tag layout. One
  the filters hide isn't touched, as the user can't see it
* It closes the menu, and queues ordinary changes ([WEB-23](#web-23)), shown,
  changed and taken off the queue as any others are. Nothing is queued that says
  they belong together. One toast sums them up
* The library's `DUPETAG` ([REQ-05](#req-05)) is recognized by its value in the
  configuration files when the data was built, which `BUILDWEB` records with the
  import settings ([WEB-27](#web-27)). It may be several tags, and `REMAP` and
  `LINK` apply. A `@Field` in it stands for any text in that level, as it may have
  been filled from another image; a tag with nothing but fields is not
  recognized, as every tag would match. With data built by an older SIL none is

## Tags

* Tags the others have, or have queued to be added, are queued for the image kept
  if it lacks them. They are given as they are, even one above or below a tag it
  has
* Not given: `DUPETAG`; reserved tags ([TAG-03](#tag-03)); a tag queued to be
  removed from the other image; and one queued to be removed from the image kept,
  as the user has decided on that
* A field tag queued for another image ([WEB-33](#web-33)) is given as the tag it
  makes for that image. One the page can't fill in isn't given, and the toast says
  so
* `DUPETAG` is queued to be removed from the image kept once its cluster is
  settled: every other image of it, shown or not, is queued to be removed or moved

## Name

* The names available are those of the image kept and the others, without numbers,
  a queued name standing for the image's own ([WEB-29](#web-29)). Names differing
  only in case are one
* With one, it is queued for the image kept, unless that is its name already.
  With several, a dialog asks which, starting on the kept image's own name, if it
  has one, else that of the largest file. Cancel, or Escape, queues nothing at
  all, not even the tags and removals
* A name just typed in the menu's name box is taken, without asking. One that is
  refused leaves the menu open, and nothing is queued

## Removals

* The others are queued for `SILREMOVE` ([WEB-27](#web-27)), their sources going
  to the image kept (`SOURCESTO`), so that running an old manifest doesn't load
  them again
* One queued already is not queued twice, but its sources now go to the image
  kept, even if the filters hide it. One queued for `SILMOVE` is left at that, as
  its sources go with it
* If the image kept was itself queued to be removed, that is taken off the queue.
  So another image of the cluster can be chosen later: the first choice is then
  removed, and the rest follow the new one. Tags and a name queued for the first
  stay queued for it, and count as its own
* If the image kept is later queued to be removed or moved too, the others are
  removed without `SOURCESTO`, as it won't be there to take their sources
* If it has left the library in some other way (eg replaced by a refetch) before
  the manifest is run, `SOURCESTO` names no stored image, so SIL keeps the others
  (`NOTREMOVED`). This is wanted, as they may be the only copies left

## Several tabs

* The image kept is saved in the queue with its removals, by full hash, and is
  shared by tabs as the rest is ([WEB-48](#web-48)): the last choice made for an
  image stands
* A tab opened with an earlier WebSIL keeps it, but writes no `SOURCESTO`, so the
  sources would be forgotten, and a removal it queues may join those of an image
  kept. Such a tab must be reloaded, as WEB-48 says

<a id="web-51"></a>
# WEB-51 Not duplicates

Similar images can all be worth keeping, eg memes made from one template. One
choice takes the `DUPETAG` ([REQ-05](#req-05)) off all of them

* `Not duplicates` is in the context menu ([WEB-24](#web-24)), just above `Keep
  this duplicate version` ([WEB-50](#web-50)), wherever that is offered, if there
  is something for it to queue. So it isn't there once chosen, nor if the data has
  no recognized `DUPETAG`
* A `?` beside it explains, on hover or focus, what it will queue
* It queues the removal of `DUPETAG`, or each of its tags, from the image clicked
  and all the images of its cluster that the filters show, whether joined to it
  directly or through others. They are ordinary changes ([WEB-23](#web-23)), one
  for each tag, and are undone as any others are
* It acts on the cluster of the image clicked, even when the menu targets a
  selection
* An image queued to be removed or moved is left at that, and not untagged. The
  toast gives the number of these, and of those the filters hide, which keep
  their tag
* Nothing else changes: pairs are kept, so the images stay together in the Similar
  sort, and a later search tags one again only if it is in a new pair
  ([REQ-20](#req-20))

<a id="web-52"></a>
# WEB-52 Pinned tags

Tagging a large batch of images often takes the same few dozen tags, in different
mixes. Those tags can be pinned, to be a click away on every image, without the
menu closing after each

* A pin is a tag, by its full path: one of the library's tags, a `LINK` alias, a
  new tag, a field tag ([WEB-33](#web-33)) or an operation tag
  ([WEB-27](#web-27)). Each is pinned once, whatever its case. Reserved tags other
  than the operation tags ([TAG-03](#tag-03)) can't be pinned
* An alias pinned stays an alias: it shows the alias's name, and toggles the tag it
  stands for. A `SEEALSO` link pins its target. A tag an image has is pinned by its
  own path, as SIL doesn't record which alias gave it
* Pinning or unpinning says so in a toast, eg `Pinned: Animal/Dog`, as the pane
  may not be open

## Pinning child tags

* A tag's tree menu ([WEB-40](#web-40)) can pin all the tags below it at once. Under
  `Pin tag` it offers:
  * `Pin all # child tags`, if at least one isn't pinned. # counts them all, pinned or
    not. With only one, it is `Pin 1 child tag`
  * `Unpin # child tags`, if at least one is pinned. # counts those pinned. With one,
    it is `Unpin 1 child tag`
  * So with 3 of 12 pinned, both show: `Pin all 12 child tags` and `Unpin 3 child
    tags`. A tag with no children has neither, nor has a `LINK` alias or a `SEEALSO`
    link
* The child tags are all those below it in the tree, at any depth, including tags that
  only hold others. Neither closed branches nor a search in the Find tag box
  ([WEB-42](#web-42)) leave any out
* Each is pinned as it would be by its own `Pin tag`: an alias as itself, and a
  `SEEALSO` link as its target. What lies below the target of either isn't included
* They are counted as the pins they make, so a tag that is a child, and is the target
  of see-also links too, counts once. The tag clicked isn't among them, even if a
  see-also link below it points back to it
* Tags already pinned stay as they are. A toast says how many changed, eg `Pinned 9
  tags` or `Unpinned 3 tags`, or for one, its name, as `Pin tag` does
* If it would add more than 20 pins, a dialog asks first, titled `Are you sure?`,
  saying eg `This will pin 35 more tags`, with the buttons `Cancel` and `Pin 35 tags`.
  Cancel has the focus, and Escape cancels. Unpinning doesn't ask
* If another tab changes the pins while the tree menu is open, the entries follow

## The pane

* While any tag is pinned, the context menu ([WEB-24](#web-24)) opens with the
  pinned tags pane at its right: level with its top, and as tall. Its header is
  `Pinned tags`. Pinning the first tag with the menu open adds the pane, and
  unpinning the last removes it
* It holds a chip for each pin, sorted alphabetically by the name shown, ignoring
  case, and laid out as a word cloud: left to right, then down, in one text size
* It is only as wide as it needs to be to show every chip. It widens up to the
  window's edge, then scrolls. It doesn't narrow as chips are clicked, so they move
  as little as can be. Where there isn't room for it at the menu's right,
  the menu moves left, unless it has been dragged ([WEB-53](#web-53))
* A chip shows only the tag's last level, eg `Dog` for `Animal/Dog`, and its
  tooltip the full path. An alias's tooltip gives its own full path, then
  `→ target`, as does that of a tag since remapped ([REQ-11](#req-11)). An
  operation's says what it does
  * Where pins would show the same name, ignoring case, each of those shows its
    parent too, or as many levels as tell them apart: `Animal/Dog` and `Toy/Dog`,
    beside `Cat`
* A pin whose tag the library doesn't have, nor the queue, is kept. It has a dashed
  outline, and its tooltip says that the tag isn't in the library, and that a click
  would create it. A tag queued under it counts, as it would create both

## Colors and clicks

* A chip is colored by the images the menu targets, as the tag tree is in the full
  window view ([WEB-46](#web-46)):
  * Blue: assigned
  * Green: queued to be added
  * Dark red: assigned, with its removal queued
  * Uncolored: not assigned
* With several images, it is colored only if all of them stand the same with the
  tag. Otherwise it is uncolored, with the number that will have the tag once the
  queue is run, eg `Dog 3/12`
* Clicking a chip toggles its tag on every image the menu targets, by the rules of
  the recent tags ([WEB-25](#web-25)), with their toasts:
  * If all of them have it or have it queued, it is removed from all: a queued
    addition is taken off the queue, and a tag an image has is queued for removal
  * Otherwise it is added to those without it, and a queued removal is taken off
    the queue. So `Dog 3/12` adds it to the other 9
* A field tag is colored by each image's preview, or by the rule being queued
  ([WEB-33](#web-33)), and its tooltip gives the previews
* A pinned operation ([WEB-27](#web-27)) is uncolored until it is queued for every
  image the menu targets, then has the color of its info line chip: purple, or for
  `SILREMOVE` red with yellow text. Queued for only some, it has a count, as a tag
  does. Clicking it queues it for those without it, or if all have it, takes them
  all out of it. Audio files are left out of `SILMAKEGIF` and its count, and for
  audio alone a toast refuses it
* Nothing clicked in the pane closes the context menu. What does close it is as
  before: Escape, picking a recent tag or a tag in the tag box, Enter in the name
  box, and a click outside both the menu and the pane
* Clicking a chip takes the keyboard's focus out of the menu's text boxes, so that
  the arrow keys then move between images ([WEB-24](#web-24)). Text in them stays

## Clearing

* An `×` at the pane's upper right, tooltip `Clear all pinned tags`, opens a dialog
  titled `Are you sure?`, saying `This will clear the pinned tags menu`, with the
  buttons `Cancel` and `Clear Pinned Tags menu`
* Cancel has the focus, and Escape cancels. Either way the context menu stays open
* It unpins the tags that were pinned when it asked. One pinned meanwhile in another
  tab stays. A toast says how many, eg `Unpinned 5 tags`

## The chip menu

* Right-clicking a tag's chip, or a recent tag ([WEB-25](#web-25)), opens the chip
  menu at the pointer. Shift+right-click leaves the browser's own menu
* It starts with a header giving the tag's full path, and for an alias `→ target`
  under it
* Then, where the chip stands for a tag on certain images, an entry that changes it,
  worded by how it stands with them, as the info line's buttons are:

  | The tag is | Entry |
  | ---------- | ----- |
  | Assigned | `Remove this tag` |
  | Assigned, with its removal queued | `Keep this tag` |
  | Queued to be added | `Don't add this tag` |
  | Not assigned | `Add this tag` |

  * With several images that differ, it is `Remove this tag` if all have the tag or
    have it queued, else `Add this tag`. It does what a click on a pinned chip does
  * For an operation it is the gear menu's name for it ([WEB-43](#web-43)), eg `Copy
    to Other Library`, or once queued, the words of the info line's `×`, eg `Don't
    copy to another library`
* Last is `Pin this tag`, or `Unpin this tag` for one already pinned
* It is offered on:

  | Chip | Entries | Images |
  | ---- | ------- | ------ |
  | Info line ([WEB-05](#web-05)): tags and operations | Both | The file shown |
  | Pinned tags | Both | Those the context menu targets |
  | Recent tags | Both | Those the context menu targets |
  | Filter box ([WEB-19](#web-19)): tags | Pin only | |
  | Selection bar ([WEB-31](#web-31)): tags and operations | Pin only | |

  * In the filter box, the tag is the filter's without its `!` or `=`. Patterns
    (`*`), text filters and reserved tags have no chip menu, nor has the selection
    bar's title chip
  * A queued field tag on the info line is pinned as its rule, not its preview
* Opened from the info line, it pauses the slideshow, as the context menu does
* Picking an entry closes the chip menu only. The context menu stays open, even from
  a recent tag, whose plain click would close it
* Escape, or a click outside it, also closes only the chip menu. With several things
  open, each Escape closes the one on top
  * A right-click outside it goes on to what it hits, so another chip's menu opens in
    its place, and one outside the context menu closes that too
* Its first entry has the focus, and Up and Down move between the entries. Once it
  closes, the focus goes back to where it was
* Tags in the tag tree are pinned from the tree menu ([WEB-40](#web-40))
* The filter, selection bar, tag tree and key helps each say what a right-click on
  a tag does there. The tag tree and key helps mention pinning a tag's children

## In the page's address

* Bookmarks hold the pins: the bookmark button ([WEB-20](#web-20)) and the context
  menu's Bookmark ([WEB-45](#web-45)) write each as a `pin` setting, by its full path
* An address with no `pin` leaves the browser's pins alone, unlike other settings,
  which return to their defaults
* An address with pins, where the browser has none, pins them without asking. If
  both have the same ones, in any order, nothing is asked either
* If they differ, a dialog says `The SIL bookmark you just loaded includes pinned
  tags, but your current browser session also has pins:`, with the buttons:
  * `Combine pins from both bookmark and session`, which has the focus
  * `Use the bookmark's pins only`
  * `Use the browser's pins only`. Escape does this too, as it changes nothing saved
* While it asks, the address is left as it is. A tag pinned meanwhile in another tab
  stays pinned, whatever the answer. Another address loaded meanwhile replaces the
  question with its own, if it has one
* It shows over the page as the address set it up, or over the full window view. A
  bookmarked file's ring ([WEB-45](#web-45)) waits for the answer
* A `pin` that can't be pinned (not a tag, or a reserved one) is listed in the note of
  settings that couldn't be used. One that the library doesn't have can be
* The pins chosen become the browser's, for every tab
* Once a tab's address holds pins, it is kept up to date with them: after that
  choice, and whenever the pins change, in that tab or another. So a reload doesn't
  bring old pins back, nor ask again. Only its `pin` settings change; filters
  changed since aren't written. It adds nothing to the browser's history, and shows
  no toast. Once all are unpinned, the address holds none, and is left alone again

## Keeping them

* The browser keeps the pins for each library ([WEB-01](#web-01)), by themselves,
  apart from the queue. Tor Browser loses them when it closes, but a bookmark brings
  them back
* Every tab of a library shares them ([WEB-48](#web-48)). Pinning and unpinning
  reread the saved pins, change one and save, so tabs pinning different tags keep
  both. For one tag, the last change wins. A control does what it showed: `Pin this
  tag` never unpins one that another tab has pinned
* A tab shows another's changes as it does the queue's: when saved, and on regaining
  focus
* If the browser refuses to save them, the tab keeps its own, until it is reloaded
* A tab opened with an earlier WebSIL doesn't show pins, and doesn't harm them

<a id="web-53"></a>
# WEB-53 Moving the context menu

With tags pinned ([WEB-52](#web-52)), the context menu ([WEB-24](#web-24)) can stay
open over image after image. It can be dragged out of the way of what it covers

* It is dragged, with the left button, by:
  * Its top row, the menu bar ([WEB-43](#web-43)), anywhere but on an icon
  * The pinned tags pane, anywhere but on a chip, the `×` or the scrollbar. This
    includes its header and the gaps between and below the chips
* Over these the mouse cursor is a four-way arrow, as it is during a drag
* The menu and the pane move as one, the pane staying at the menu's right
* They may be dragged partly out of the window, to uncover the image, but not so far
  that they can't be dragged back: all of the top row's height, and at least 40 pixels
  of the width of a part that drags it, stay in the window
* Once dragged, the menu stays where it was put until it closes. Moving between images,
  and pins that widen the pane, don't bring it back into the window. It moves only as
  far as is needed to keep the part above in reach, eg when its pane goes with the last
  pin
* The next time it opens, it is at the pointer, wholly in the window, as ever
* An autocomplete list opened from a box partly out of the window is moved into it
* A drag closes the gear menu and an autocomplete list, if open. Otherwise it changes
  nothing: text typed stays, and so does the keyboard's focus
* While the chip menu is open, a press on a part that drags only closes the chip menu,
  as any click outside it does
* What closes the menu is as before, including scrolling the grid and resizing the
  window. Escape during a drag closes it, ending the drag
* The key help ([WEB-04](#web-04)) says what it can be dragged by
