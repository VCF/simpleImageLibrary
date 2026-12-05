Project requirements for Simple Image Library (SIL), formated for both human and
agent consumption

# TECH-01 Keep it simple

* Utilize core bash functionality wherever possible
* For more advanced behavior, rely on applications and utilities available from
  standard Debian / Ubuntu repositories.
* Modularize functionality to allow independent usage and ease testing
* This codebase / repository _is_ the application. There is no compilation
* Each library is simply a folder structure with images, symlinks to images, and
  some basic utility functions.

# UI-01 User transparency & messaging

* Provide verbose feedback to user
* If an operation fails, determine (as best as possible) why it failed
* If the user needs to take action outside of SIL (eg install a tool) print out
  the command to do so (but do not run), explain why the action is needed, and
  how SIL will be limited if the action is not taken

# UI-02 User messaging

* Core internal functions will be used to standardize how messaging is presented
* ANSI color coding will be used to visually highlight different kinds of messages
* Message functions share the `msg` prefix, avoiding collisions with system
  commands (eg `/usr/bin/info`) and shell conventions
* `msgError` - Red with yellow background. Halts execution
* `msgWarn` - Red, indicates a problem but exection can continue
* `msgNote` - Magenta, worth knowing but not a problem, eg input that was
  adjusted or harmlessly skipped
* `msgInfo` - Blue, information for user
* `msgDebug` - Developer debugging output

# UI-03 Parameters and command line usage

See [parameters.md](./parameters.md) for details on parameter specification

See also `REQ-02` for accepted mechanisms to specify parameters

# REQ-01 Command line operation

* The tool will function from a linux command line
* Interaction will be via `sil.sh`, which will be symlinked to `sil`
* Functionality will be broken into bash scripts within `src/`
* `sil.sh` will source in functions as needed, via `srcLib`. Functions can
  source additional functions as needed

# REQ-02 Configuration and customization

See also `UI-03` for more details on parameters

`sil.sh` will consume parameters from four sources:

  1. `~/.sil.conf` - the user's global preference file. Hidden, in `$HOME`
  2. From `sil.conf` within a specific image library folder (not hidden). These
     parameters take precedence over the global preference file for that
     library. New libraries get a copy of `templates/sil.conf`
  3. From the command line, which takes precedence over the preference files
  4. From parsing a manifest file, which will takes precedence to any other
     parameter sources

# REQ-03 Image URIs

SIL will locate images through the following URIs:

* URLs, either standard web or onion links
* Local file paths, either relative or absolute
  * On the command line, relative paths are relative to the current folder
  * In a manifest, relative paths are relative to the manifest's folder
    (`REQ-06`)
* Internal image hash, or its first 6 or more characters. Any line of only
  hex characters (`0-9`, `a-f`, in any case) is looked up this way, unless a
  file of that name exists. No match, or several, is `NOHASH` (`REQ-08`); the
  images matched are listed
* Any mixture of the above, recorded one per line in a manifest file

# REQ-04 Image recovery

* URLs will be recovered via curl
  * Only `http` and `https` URLs are supported (`UNSUPPORTED` otherwise)
  * Requests use a single generic User-Agent (matching Tor Browser's) for
    both Tor and normal fetches, so SIL requests aren't fingerprinted
  * Requests time out (30 seconds to connect, 5 minutes in all)
  * Images are initially recovered to a temp directory pending later processing
  * Onion URLs are always recovered with torsocks
  * All URLs can optionally be recovered with torsocks if the `TOR` parameter is set
  * A URL ending `.gifv` (Imgur's convention: an HTML page wrapping a video)
    is fetched from the same address with suffix `.mp4`. The source is
    recorded as given, with `.gifv`
* Local files (via filepath) are copied to a temp directory pending later processing
* Files in the temp directory are saved without a suffix, so their format is
  judged by content alone (`REQ-05`)
* All temporary files SIL makes, for any operation, are kept in the library's
  own `.tmp` folder, never the system temp folder. This keeps them on the same
  disk as the library, so moving finished files into place is instant, and
  leftovers are easy to find. `.tmp` is excluded from git (`REQ-10`). Leftovers
  from a run that was killed are removed by the next run (`REQ-12`)
* Image hashes simply identify an already-ingested file for further operations

# REQ-05 Image hashing, fingerprints and storage

Each stored image has two identifiers with different jobs:

* Its **hash** - the SHA1 of the stored file (`sha1sum`). Names the file and
  identifies the image exactly
* Its **fingerprint** - from `findimagedupes`. Used only to find similar images

## Hashing and storage

* The hash is computed after all other image manipulation (eg `REQ-07`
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
* Any stored file can be checked against its name with `sha1sum` (`REQ-09`)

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
* `REBUILD` moves a library from layout 1 (`REQ-09`):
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

* Image format is determined from content with ImageMagick
  (`identify -format %m`), never from the file or URL suffix
  * Supported: JPEG, PNG, GIF, WEBP, BMP, TIFF, AVIF. SVG is shelved for now
  * ImageMagick recognizes AVIF by the `avif` brand alone, missing animated
    AVIFs (brand `avis`, as `SHRINKVID` writes). Files that `file --mime-type`
    calls `image/avif` are given to ImageMagick as `AVIF:` explicitly
  * A file `file --mime-type` calls an image, but which ImageMagick can't
    read, is `BADIMAGE` if its format is supported, and `UNSUPPORTED`
    otherwise (eg JPEG XL), rather than `NOTIMAGE`
* Videos are also accepted, and handled as animations: MP4 (including M4V),
  WebM and MOV (QuickTime). ImageMagick can't decode video, so the container
  is recognized by `file --mime-type` and checked with ffprobe for a readable
  video stream. Only the header is checked, so damage further into a video
  is not caught as `BADIMAGE`
  * Videos are stored as is, with suffix `.mp4`, `.webm` or `.mov`, unless
    `SHRINKVID` converts them
  * ImageMagick sees only the first frame of an animated AVIF, so frames of GIF
    and AVIF animations, and videos, are counted and read with ffmpeg; WebP animations with
    ImageMagick, as ffmpeg can't decode them
  * Files are inspected without a suffix, as ImageMagick otherwise takes hints
    from it (eg attempting to render `.html` files)

## Fingerprints and similarity

* The goal is similarity, not identity: images that would look the same to a
  person (eg a meme rescaled or converted to another format) count as the
  same. Heavily compressed copies may legitimately fail to match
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
  * Animations: the frame on screen halfway through (by frame durations),
    placed on a white background. Animations often open on a blank or title
    frame, which would make unrelated animations look alike
* An empty or malformed fingerprint means the image could not be read
  (`BADIMAGE`, `REQ-08`)

## Fingerprint index

* Fingerprints of all stored images are kept in `images/fingerprints.txt`, a
  plain text file. Lines starting with `#` are comments; every other line is:
  * `<hash> <fingerprint as 64 hexadecimal characters>`
  * Lines are kept sorted by hash (C locale), so changes and merges stay small
    under git (`REQ-10`)
* It contains hashes, not paths, so a library can be moved or renamed freely
* A new image is compared against every fingerprint in the index at the
  `THRESHOLD` similarity
  * No match: the image is new, and is stored and added to the index
  * One or more matches: the image is a `DUPE` (`REQ-08`) of the closest match
    (fewest differing bits). The existing image is kept, the new one discarded,
    and remaining operations (eg tagging) apply to the existing image, unless
    `KEEPLARGER` replaces it (below)
* The index can be regenerated from the stored images at any time (`REQ-09`)

## Replacing an image with a larger duplicate

With `KEEPLARGER` (see [parameters.md](./parameters.md)), a duplicate replaces
the closest match if it has a larger pixel area, as it would be stored (after
`REQ-07`), and both are still or both animated. Otherwise it is a `DUPE`

* The replacement is stored under its own hash, and takes over every tag link
  and source of the old image, whose index entry is removed. Later operations
  (eg tagging) apply to the replacement
* No date tag is added: the replacement keeps the old image's date (`TAG-02`)
* The old file moves to `replacedWithHigherRes/` in the library, and the change
  is logged in `ReplacedImages.tsv`, both before anything else changes
* If the same file as the duplicate is already stored under another entry, it is
  a `DUPE` of that one, and nothing is replaced

## Sources

* Where each image came from is kept in `images/sources.txt`, a plain text
  file. Lines starting with `#` are comments; every other line is:
  * `<hash> <source>`
* A line is added when an image is stored, and when a `DUPE` arrives from a
  new source; the `DUPE`'s source is recorded against the existing image
* The same source for the same image is never recorded twice. The same source
  for a different image is (eg a URL whose content has changed)
* URLs are recorded exactly as given. Local files are recorded as
  `file:<name>`, without their folders, as the library may be shared
* Hash URIs are not sources, and are not recorded
* Sources are the first duplicate check: a URL already recorded for a stored
  image is a `DUPE` of it without being downloaded, unless `REFETCH` is set.
  This assumes a URL rarely changes to show a different image. Local files are
  always fingerprinted, as `file:<name>` doesn't identify a file uniquely
* Unlike the fingerprint index, sources can't be regenerated, so lines are
  only removed with their image (`REMOVE`, `REQ-11`). `REBUILD` changes hashes
  in it when it renames an image (`REQ-09`), and `KEEPLARGER` when it replaces
  one; neither removes a line
* Lines are added at the end, so the file runs oldest to newest; `REFETCH`
  of a hash lists an image's sources newest first. Git merges it by union
  (`REQ-10`), keeping both sides' lines; a line both sides added is
  repeated, and dropped the next time SIL rewrites the file

# REQ-06 Manifest files

* Leading and trailing whitespace is ignored on each line of the manifest file
* Lines beginning with `#` are comment lines and are ignored
* Blank lines are ignored
* A manifest file contains one or more image URIs for recovery or other image operations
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
  library's `sil.conf` (after any `LIBRARY` line), `~/.sil.conf` or the
  default. `TAG=`, `UNTAG=`, `COPY=` and `MOVE=` clear their setting instead,
  and a flag is set off with `NAME=off`
* `LIBRARY` may be set in a manifest, before its first URI (later, it is
  ignored with a warning). The library is created if needed, and its
  `sil.conf` applied below the manifest's own settings (`REQ-02`). A relative
  path is relative to the manifest's folder
  * Unless the command line gives `LIBRARY`, a manifest inside a library
    (at any depth) uses that library, ahead of the library containing the
    current folder and `~/.sil.conf`. A `LIBRARY` line in the manifest still
    takes precedence
  * If no library comes from the command line, the manifest's location, the
    current folder or `~/.sil.conf`, SIL waits for the manifest to name one. A
    manifest that names none is skipped with a warning
* `CHECK` and `REBUILD` can't be set in a manifest, and are ignored with a
  warning
* `STOPSIL` ends the manifest at its line; later lines are ignored
* `COPY` and `MOVE` start a block of hashes to copy or move to another library
  (`REQ-14`). A block ends at the next line that isn't a hash, a comment or
  blank; `STOPCOPY` and `STOPMOVE` only end one
* `LINK` is carried out at its line, once, rather than applying to later URIs.
  If it must ask the user (`REQ-11`), processing waits for the answer. It is
  not written to the error log, so a retry doesn't repeat it
* `REMAP` is likewise carried out at its line, and not written to the error log.
  It has no need to ask the user
* A line shaped like `NAME=VALUE` with an unrecognized `NAME` is reported and
  ignored, rather than treated as a file
* A failed URI is reported and processing continues with the next line
* Each URI's progress starts with its line number, eg
  `[7] https://example.com/dog.jpg`
* `TAG=` or `UNTAG=` with no value clears the earlier setting for the URIs
  after it

# REQ-07 Image shrinking

Optional reduction of image file size, controlled by the `SHRINK`,
`SHRINKVID`, `SHRINKTRIGGER`, `SHRINKMINSAVE`, `SHRINKMINQUAL` and `FLATTEN`
parameters (see [parameters.md](./parameters.md))

* Shrinking happens after recovery and before fingerprinting (`REQ-05`)

## Still images (`SHRINK`)

* An image is only shrunk if it is at least `SHRINK` x `SHRINKTRIGGER` bytes
* Shrinking re-encodes as JPEG using ImageMagick's `jpeg:extent`, which picks
  the JPEG quality that fits the target size
* If that quality is under `SHRINKMINQUAL` (unless it is `0`), the image is
  scaled down, in steps of at least 10%, until the target size is met at
  `SHRINKMINQUAL` or better. The largest resolution found is kept, encoded at
  the best quality that fits. If resizing fails, or would go under 16 pixels,
  the full resolution JPEG is used, with a warning
* The original is kept, and the user told why, if:
  * The image has transparency (which JPEG cannot store), unless `FLATTEN` is
    set, in which case it is first placed on a white background
  * ImageMagick fails
  * The saving is less than `SHRINKMINSAVE`
* The image is not added at all, failing with `SHRINKFAIL` (`REQ-08`), if the
  shrunk image no longer matches the original (or, with `FLATTEN`, the
  flattened image) at a fixed 95% similarity (at most 12 of 256 fingerprint
  bits differ), regardless of `THRESHOLD`, or can't be fingerprinted to check.
  This catches conversions that ImageMagick has damaged. In a manifest the
  image goes to the error log, to retry with a different `SHRINK` (or
  `SHRINK=0` to store it unshrunk)
* A kept shrunk image replaces the original for the rest of processing, and its
  stored suffix becomes `.jpg`

## Animations (`SHRINKVID`)

* Animated GIF and WebP images, and videos, are re-encoded as animated AVIF
  with ffmpeg (libaom AV1) at the `SHRINKVID` quality level. Other animations
  are kept
* Sound is dropped, as animated AVIF has no audio. The user is warned when a
  video had sound
* Each frame keeps its original duration
* Frames are placed on a white background, as the AVIF is written without
  transparency. The user is warned when an animation had transparency
* `SHRINKTRIGGER` does not apply. The original is kept, and the user told why,
  if ffmpeg fails or the saving is less than `SHRINKMINSAVE`
* The same fingerprint check and `SHRINKFAIL` apply as for still images,
  comparing the middle frames (`REQ-05`) of the original and the AVIF, but at
  90% similarity (at most 25 bits differ). One frame of a detailed animation
  varies more under AV1 than a still image does under JPEG: in testing,
  neighboring frames differed from their originals by 5-15 bits
* A kept AVIF replaces the original for the rest of processing, and its stored
  suffix becomes `.avif`

# REQ-08 Handling issues and problems during image processing

There are a variety of events or issues that can occur when a request is made
against an image URI. Each is reported to the user (`msgWarn` for failures,
`msgInfo` otherwise), naming the URI, and processing moves on to the next URI.

## Outcomes

Successful outcomes, with their status tag:

| Status  | Meaning                                                     |
| ------- | ----------------------------------------------------------- |
| ADDED   | Recovered and added to the library                          |
| SHRINK  | Recovered, shrunk (`REQ-07`) and added                      |
| UPGRADED | Recovered and replaced a smaller duplicate (`KEEPLARGER`, `REQ-05`). Reported with the new hash and the old one |
| REFETCHED | With `REFETCH`, a hash URI's image was downloaded again from its source and replaced by the download. Reported with the new hash and the old one, and both file sizes |
| DUPE    | Already in the library: recovered and matched by fingerprint (reported with how many bits differ), or a URL already recorded as a source and not downloaded (`REFETCH`). Reported with the existing image's hash; remaining operations (eg tagging) apply to the existing image |
| FOUND   | A hash URI (`REQ-03`) matched a stored image, or with `UNTAG` a known source or identical file did (`REQ-11`); remaining operations apply to it |
| REMOVED | The image was removed from the library (`REMOVE`, `REQ-11`) |
| COPIED  | The image was copied to another library (`COPY`, `REQ-14`). Reported with the copy's hash, and its outcome in the target (eg `ADDED`, `DUPE`) |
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
| NOTIMAGE    | Something was returned, but not an image, eg an HTML login or "not allowed" page |
| BADIMAGE    | An image, but damaged (eg truncated) or could not be fingerprinted |
| UNSUPPORTED | An image, but in an unsupported format (eg SVG)             |
| TORFAIL     | The request failed within Tor (eg Tor service not running)  |
| NOFILE      | Local file does not exist                                   |
| UNREADABLE  | Local file exists but cannot be read (permissions)          |
| NOHASH      | A hash URI (`REQ-03`) does not match exactly one image in the library |
| NOTSTORED   | With `REMOVE` or `UNTAG`, the URI is not a known source or a stored file (`REQ-11`); nothing is downloaded |
| NOSOURCE    | With `REFETCH`, a hash URI's image has no URL source to download again (eg it was added from a local file) |
| NOMATCH     | With `REFETCH`, a hash URI's image was downloaded again, but no longer matches by fingerprint, so was left as it is |
| STOREFAIL   | The image could not be written into the library (eg disk full) |
| SHRINKFAIL  | The shrunk copy failed its fingerprint check (`REQ-07`), so the image was not added; retry with a different `SHRINK` (or `SHRINKVID`) |
| NOLIBRARY   | The source or target of a `COPY` or `MOVE` block is missing, not a library, the same library, or in use by another run (`REQ-14`) |
| NEEDSANSWER | SIL needed a yes or no, and `HEADLESS` was set, so didn't ask; the part needing it was left undone (eg a `NAME`, `REQ-16`). Retry at a terminal |
| NOTMOVED    | With `MOVE`, the image was copied but kept in the source, as part of the copy (eg a tag) failed, or it could not be removed; retrying finishes it |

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
    * Written as failures happen, so it is useful even if a run is
      interrupted, then rewritten grouped by reason when the run finishes. A
      header explains how to retry
    * All parameters in effect (except `LINK`, `REMAP`, `CHECK` and `REBUILD`) are
      written before the first failed URI, `LIBRARY` first as an absolute
      path, and each one again
      whenever it differs before a later failed URI. A retry therefore uses
      the original settings, whatever the configuration files or command line
      say then
      * The first failure's image parameters (`TAG` first, then `REMOVE` and
        `UNTAG`) follow the others after a blank line
    * Values are written so they read back the same, eg sizes in bytes
      (`SHRINK=512000b`) and percents with `%`
    * Relative paths are kept as written; they still work for a renamed copy
      in the same folder
    * With no failures, it holds only its header and `# No failures`
    * Failed URIs are written one per line, grouped by reason. Each group
      starts with a comment of 80 characters or less giving the reason tag
      and its meaning, and URIs keep their manifest order within it
    * A `TAG` or `UNTAG` cleared in the manifest is written as `TAG=` or `UNTAG=`
      before the next failed URI it applied to
    * Failures from before a parameter was first set are kept before it: groups
      start again where a parameter is first set, and a reason may then appear
      more than once
  * An informative log named `foo.txt.md`
    * A compact markdown file
    * An h1 header `# Load report for foo.txt`, then the run's date and library
    * A bulleted list legend for each status that occurs in the run
    * A markdown table with three columns
      * Status - per the outcome table above
      * Hash - The leftmost 12 characters of the stored image's hash (`REQ-05`);
        for a `DUPE`, the hash of the existing image it matched
      * URI - The URL, path or full hash of the image, as requested by the user
    * If any URIs failed, an h1 header `# Failed image download`, followed by:
      * A bulleted list legend of the reason tags that occur in the run, and
        only those
      * A markdown table with two columns: Reason and URI
  * `|` in a URI is escaped, so the tables stay intact
  * If SIL halts part way through a manifest, eg the user declines a `LINK`
    (`REQ-11`), both files are still written with the results so far, and each
    says that the rest of the manifest did not run
  * If the manifest's folder can't be written, SIL warns and runs without logs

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
    `images/layout.txt` (`REQ-05`)
  * An unexpected file in `images` (not named `<hash>.<suffix>`)
  * A stored image missing from the fingerprint index, or an index entry with
    no stored image
  * A malformed or repeated index line
  * A malformed sources line, or a source for an image that isn't stored
  * A malformed names line, a name for an image that isn't stored, an image
    named more than once, or a name with characters not allowed (`REQ-16`)
  * Tag links not named after their image's name (`REQ-16`)
  * A tag symlink whose target no longer exists. If its image is stored
    elsewhere, `REBUILD` is given as the fix
  * A stored image with no date tag (`TAG-02`)
  * Date tag next/previous links that are missing or out of date (`TAG-02`)
  * A missing standard library file (`REQ-10`)
* `REBUILD` repairs what can be derived from the stored images, keeping tags
  wherever possible:
  * Adds any missing standard library files (`REQ-10`)
  * Moves images from an older image layout (`REQ-05`)
  * Points broken tag links at their image, found by the file name the link
    points to, if it is stored elsewhere
  * Renames each stored image to its current `sha1sum` and format suffix, in
    its correct `images/xx/` folder. This covers images edited after
    storage, misplaced files and wrong suffixes
  * Tag links to a renamed image are replaced by links pointing to its new
    file. Its sources and name (`REQ-16`) move to its new hash
  * If an image's correct name is already taken by an identical image, the
    extra copy is removed and its tags moved to the remaining one
  * Files not named like stored images, or not readable as images, are left
    alone and reported
  * Dates any image with no date tag by the day its file was stored (its
    modification time, which storing sets and moves keep). A library cloned
    with git has its files' times set by the clone, so is dated then
  * Tidies `images/names.txt` (one line per image, dropping names of images
    no longer stored), and renames tag links to their images' names
    (`REQ-16`)
  * Remakes the date tag's next/previous links between days (`TAG-02`)
  * Finally regenerates the fingerprint index, replacing the existing index
    only once the new one is complete
* Each problem found by `CHECK` is reported with the action that would fix it,
  eg running `REBUILD`

# REQ-10 Git-friendly libraries

A library can be shared as a git repository: others `git clone` it, keep up to
date with `git pull`, and can add images themselves and `git push`

* A library is git-ready from creation. New libraries (and `REBUILD`, for
  older ones) get these files from `templates/`:
  * `.gitignore` - excludes the `.tmp` folder, manifest log files
    (`*.txt.err`, `*.txt.md`, `REQ-08`) and images replaced by `KEEPLARGER`
    (`replacedWithHigherRes/`)
  * `.gitattributes` - merges `images/fingerprints.txt`, `images/sources.txt`,
    `images/names.txt`, `RemappedTags.txt` and `ReplacedImages.tsv` with
    git's built-in `union`
    driver, so images and remaps added by two people are combined rather than
    reported as a conflict
* Libraries older than `KEEPLARGER` get its `.gitignore` and `.gitattributes`
  lines added at their first replacement, and those older than names
  (`REQ-16`) get theirs when an image is first named
* Git does not keep empty folders, so `tags/.gitkeep` and the fingerprint
  index header keep `tags` and `images` in a fresh clone, which is then still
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

# REQ-11 Changing and removing images

Tags can be removed from images (`UNTAG`), images removed from the library
(`REMOVE`), one tag made an alias of another (`LINK`), and one tag quietly
replaced by another (`REMAP`). See [parameters.md](./parameters.md) for each

* `REMOVE` and `UNTAG` act only on images already in the library. The URI
  must identify a stored image without downloading anything:
  * A hash URI
  * A URL recorded as a source (`REQ-05`)
  * A local file identical to a stored image (the same hash). A shrunk image
    differs from its original, so the original file doesn't identify it
  * Anything else is `NOTSTORED` (`REQ-08`). Images are never matched by
    fingerprint here, which could act on a similar but different image
* Removing an image removes, in one step: the stored file; every tag link to
  it, including its date tag (`TAG-02`); its fingerprint index line; its
  source lines; and its name (`REQ-16`). Adding one of its sources later adds it again as new
  * The stored file goes first, so if it can't be removed (`STOREFAIL`, or
    `NOTMOVED` for a `MOVE`) the image is left as it was, with its tags
* A tag folder left empty by `UNTAG` or `REMOVE` is removed, as are parents
  left empty, except a folder that a `LINK` points to. A date tag's day left
  empty is removed and the chain of days relinked around it
* `LINK` asks before moving images out of a source tag. The question is asked
  at the terminal, even within a manifest, and SIL waits for the answer. With
  no terminal at all, SIL halts without changing anything. With `HEADLESS`,
  it isn't asked: the `LINK` is left undone as `NEEDSANSWER`, and a
  manifest's error log lists its line to retry
* `REMAP` moves files out of a source tag without asking, as removing that tag
  is its purpose. Remaps are kept in `RemappedTags.txt` in the library, which can
  be edited directly. Every run reads it and acts on any changes

# REQ-12 One run at a time

Library files are updated by reading them, changing a copy and replacing the
original, so two runs at once would silently undo each other's changes

* A run locks each library it uses, from when it chooses the library until it
  exits. This covers every action, including `CHECK`, whose results would
  otherwise include false alarms. `--help` needs no library, so no lock
* A run that finds its library locked halts at once rather than waiting, with
  an error naming the process holding the lock: its PID, machine, start time and
  command line
  * A refused manifest leaves any existing logs beside it untouched (`REQ-08`),
    as they may belong to the run holding the lock
  * If a manifest moves to a locked library, the run halts there, with any
    earlier manifests on its command line already finished
  * A `COPY` or `MOVE` library (`REQ-14`) that is locked doesn't halt the run:
    the block's hashes fail as `NOLIBRARY`, and the manifest goes on
* The lock is held by the operating system (`flock`), and ends with the process
  however it stops, including `kill -9` or a power failure. A leftover lock file
  means nothing, so there are no stale locks to detect
  * A killed run's child programs (eg `ffmpeg`) hold the lock until they exit
  * On NFS, the lock also keeps out other machines if the mount supports locks.
    If a machine holding one never returns, the server may keep it. The error
    then shows how to delete the lock file, which is safe only once nothing is
    using the library
* The lock file, `.tmp/library.lock`, and the note of who holds it,
  `.tmp/library.owner`, are excluded from git with the rest of `.tmp` (`REQ-10`).
  Each clone of a library has its own lock
* The first run to lock a library removes temporary files (`sil.*`) in its `.tmp`
  folder, as holding the lock proves no other run is using them
* Stored images are copied to `.tmp` in full, then moved into place, so an
  interrupted run can't leave part of an image under its final name

# REQ-13 File permissions

* The `SHARED` parameter decides who can read what SIL creates in a library:
  * Off, the default: the owner only (files `600`, folders `700`)
  * On: everyone (files `644`, folders `755`)
* The setting comes from `~/.sil.conf`, the library's `sil.conf` or the command
  line. Manifests can't set it (ignored with a warning), or leave it in their
  failure logs (`REQ-08`), as it applies to a whole library
* Stored images and library records get these permissions whatever those of
  the file they came from
* Manifest logs follow the setting too, wherever the manifest is
* `REBUILD` applies the setting to everything already in the library, including
  `.git`, keeping execute permission where it exists (eg git hooks). `CHECK` does
  not report differences, as a library works whichever is set

# REQ-14 Copying and moving images between libraries

Images can be copied (`COPY`) or moved (`MOVE`) from one library to another,
from a manifest. See [parameters.md](./parameters.md) for both

* A `COPY` or `MOVE` line names the source and target libraries, and the hashes
  on the lines after it are the images. Only hashes are accepted, as they name
  a stored image exactly; the first 6 or more characters serve if no other
  image in the source starts with them (`REQ-03`)
* Both libraries must already exist; neither is created. Both are locked
  (`REQ-12`) for the rest of the run
* In the target, each image is handled as a newly added one (`REQ-05`,
  `REQ-07`), with the target's settings: shrunk, matched by fingerprint, and
  not stored again if a duplicate is there
* The copy takes the original's user tags (not its date tag), recorded
  sources and name (`REQ-16`), and is dated the day it is copied. A duplicate
  already in the target gains them, keeping its own date, and its own name if
  it has one. A `NAME` in the block names the next copy instead
* A move removes the original only once everything about its copy succeeded,
  so an image is never lost between libraries
* `WEB-01`: WebSIL offers the reserved tags `SILCOPY` and `SILMOVE` to queue
  blocks. It can't know the target library, so writes a placeholder that SIL
  refuses until it is replaced

# REQ-15 Exporting as GIF

Any stored image can be exported as an animated GIF (`MAKEGIF`), to help
tools and frameworks that can't show AVIF or other video formats. See
[parameters.md](./parameters.md) for `MAKEGIF` and `GIFFOLDER`, and
[videoCompatibility.md](./videoCompatibility.md) for which tools need it

* The image is named by its hash, or the first characters of it. No match, or
  several, is an error, and nothing is exported
* The export is written to `GIFFOLDER` (default `gifexport/` in the library),
  named as the image's tag links are (`REQ-16`): its name, numbered if shared,
  or its full hash if it has none. A folder in the library is kept out of git
  (`REQ-10`)
* A GIF is copied; anything else is converted, keeping its frame times
* Success reports the file (and, for a named image, its hash), its size
  against the source (eg `8.7x larger than
  AVIF`), and the fingerprint bits that differ from the source. A poor match
  is warned of but never rejected, as exports are used and then discarded
* The library itself is not changed
* `WEB-01`: WebSIL offers the reserved tag `SILMAKEGIF` to queue exports

# REQ-16 Image names

Images can be given a name of the user's choosing, so that tags are browsable
by name rather than by hash

* Stored files are unchanged, named by their hash (`REQ-05`). Only tag links,
  in every tag including `Date` and `Untagged`, take the name, with the
  stored file's suffix, eg `tags/Animal/Duck in a Tuxedo.png`
* Names are kept in `images/names.txt`, a plain text file. Lines starting
  with `#` are comments; every other line is:
  * `<hash> <name>`
* An image with no name has no line, and its links keep its hash name
* Names never include a suffix. They may contain only letters (as in tags,
  `TAG-03`: ASCII plus the accented letters of Latin-1), digits, space and
  `_ - . , + = @ % ^`. Other characters are removed with a warning; these
  include every character a Linux, Mac or Windows file system refuses, and
  those awkward at a terminal (eg quotes, `$ & * ( ) ~ ! ;`)
  * Runs of spaces become one; leading and trailing spaces, and leading `-`
    and `.`, are removed
  * Refused, with a warning: names Windows reserves for devices (`CON`,
    `PRN`, `AUX`, `NUL`, `COM1`-`COM9`, `LPT1`-`LPT9`, whatever follows a
    `.`), a name of 40 hex characters (it looks like a hash), and names over
    200 bytes
* Several images may share a name. Their links are then numbered, eg
  `Duck~1` and `Duck~2`, by the order of their hashes. `~` can't appear in a
  name, so a number never clashes with another image's name
  * Names are shared whatever their case (`Duck` and `duck`), as Mac and
    Windows file systems ignore case
  * Numbers are kept wherever the links are, even in a tag with only one of
    the images
  * Naming or renaming an image renames the links of every image whose number
    changes, eg the last other `Duck` loses its number
* An image's name goes with it when `REBUILD` renames it (`REQ-09`) or
  `KEEPLARGER` or `REFETCH` replaces it (`REQ-05`), unless the new image
  already has a name. `REMOVE` removes it (`REQ-11`). `COPY` and `MOVE` give
  it to the copy, unless the target already has the image with a name
  (`REQ-14`). `MAKEGIF` names its export after it (`REQ-15`)
* Names are given with `NAME` (alias `RENAME`), or in a manifest a line in
  quotes; see [parameters.md](./parameters.md). Each applies to one image
  only. A name given with a hash, or for a new image, is applied as given; one
  brought by a URL or file that turns out to be an image already stored, with
  a different name, is applied only if the user agrees. With `HEADLESS`, it
  isn't asked: the image keeps its name, as a `NEEDSANSWER` failure (`REQ-08`)
* Git merges the file by union (`REQ-10`). An image named on both sides then
  has two lines; the last counts, and `CHECK` reports it
* `WEB-01`: WebSIL shows names, numbers in another color, and queues `NAME=`
  lines, from the full window view's info line and the right-click menu

# TAG-01 Tagging

Tags are the core of SIL. Core image storage is not conducive for browsing, as
images are named after their hash and stored in a directory
structure meant to manage file system usage but not be friendly to humans.

Tagging requirements are broken out in the `TAG` section of
[parameters.md](parameters.md)

# TAG-02 Date tags

Every image is tagged with the day it was first added to the library, making
the library browsable by date

* `Date` is a reserved top-level tag, at `tags/Date`. Users can't apply it
  (`TAG=Date/...` is ignored with a warning, in any case)
* When an image is first stored (`ADDED` or `SHRINK`, `REQ-08`), it is linked
  into `tags/Date/YYYY/YYYY-MM-DD/` for the current local date, with folders
  created as needed. A `DUPE` gets no new date tag
  * Unless it has none, as the run that stored it failed before dating it.
    Retrying finds it as a `DUPE`, and dates it that day; with no other tags,
    it is also tagged `Untagged` (`TAG-03`)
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

# TAG-03 Untagged images and tag names

Every image can be found through `tags`, even one never given a tag

* `Untagged` is a reserved top-level tag, at `tags/Untagged`. An image is
  linked there exactly when it has no tags other than its date tag (`TAG-02`)
  * A new image (`ADDED` or `SHRINK`) given no tags is tagged `Untagged`, and
    reported like any other tag (`Tagged: Untagged`). A `DUPE` is left as it
    is
  * Giving an image any tag removes its `Untagged` tag
  * `UNTAG` removing an image's last tag, or `UNTAG=*` removing them all, tags
    it `Untagged`
  * Users can't apply or remove `Untagged` (`TAG=Untagged`, `UNTAG=Untagged`),
    or use it in a `LINK` or `REMAP`; it is ignored with a warning, and processing
    continues
  * `CHECK` reports images with no tags that aren't `Untagged` (eg added before
    `TAG-03`), and images that are `Untagged` with other tags too. `REBUILD`
    fixes both
* Tag names may contain only letters, digits, space, `_` and `-`. Letters are
  ASCII plus the accented letters of Latin-1; other Unicode is not supported
  for now. Other characters are removed with a warning. See `TAG` in
  [parameters.md](parameters.md)

# WEB-01 WebSIL web page

Each library can have a web page, WebSIL, for browsing it and queueing tag
changes in a web browser. `BUILDWEB` builds it (see
[parameters.md](parameters.md))

* Entirely local: `WebSIL.html` at the top of the library, with everything it
  uses in `web/`. No server, network, or files outside the library. Plain
  JavaScript, with no libraries to vendor
* The page loads its data with `<script src>`, as browsers refuse `fetch()` of
  `file://` URLs:
  * `web/imageData.js` - every image's hash, suffix, size, date added, tag
    numbers and link name (`REQ-16`, eg `Duck~2`) if named, plus the tag folders, `LINK` aliases, `REMAP`s, and how many leading hash
    characters tell every image apart. Rebuilt only by
    `BUILDWEB`, as a large library takes a while
  * `web/silStamp.js` - when a run last changed the library, its command line,
    and when the data was built. Written at exit by each run that changed
    what the page shows (images stored or removed, tags or tag links made or
    removed) in a library that has a `web` folder, so eg a `COPY` source or
    a `CHECK` that finds nothing to fix leaves it alone. The page rereads it when its window
    regains focus, and says if its data is out of date, or newer data is ready
* A page can't write files, so tag changes are queued and given to the user as
  a manifest, by download or the clipboard, naming images by hash and giving
  `LIBRARY`, so it can be run from any folder. Queued changes are kept in the
  browser until the data shows them done. A tag queued by a `LINK` alias or
  `REMAP` source is done once the image has the tag it stands for. Adding or
  removing a tag takes any queued opposite change for that image and tag off
  the queue, so a removal queued before an addition can't outlive it and undo
  it in a later manifest
* Tag autocomplete offers `LINK` aliases as entries of their own, marked
  `→ target`. A `REMAP` source is not an entry: typing it finds the tag it
  becomes (and the tags below, by the source's levels), marked `← source`
  when the tag's own name doesn't match what was typed, so eg `bun` offers `Animal/Rabbit` given `REMAP=Animal/Bunny ->
  Animal/Rabbit`. Each tag is listed once however many of its names match,
  and a source typed in full is not offered as a new tag
* WebSIL offers reserved tags that queue a SIL operation on the images
  rather than a tag. The autocomplete and the tags typed show them in their
  own color, described as `SIL:` operations: `SILCOPY`, `SILMOVE`,
  `SILREMOVE`, `SILREFETCH` and `SILMAKEGIF`. Only one can be added at a time, and none
  removed. Adding one to image after image joins one queue entry, as for
  tags. In the manifest, every tag change comes first, then ends (`TAG=`,
  `UNTAG=`), so no operation tags an image again; then GIF exports, copies and moves,
  refetches (which give images new hashes, so follow anything naming the old
  ones), and removals. Each operation is a block preceded by comments saying
  what it does, which turns its setting off where it ends, so it never
  reaches the lines after it
* `SILMAKEGIF` queues a `MAKEGIF=<hash>` line per image (`REQ-15`). It is
  done, as a copy is, once the data is rebuilt after it was queued
* `SILREMOVE` queues a `REMOVE` block: `REMOVE`, the hashes, `REMOVE=off`. It
  is done once the data no longer has its images
* `SILREFETCH` first asks "Refetching ... optionally change SHRINK to [ ] KB".
  Cancelling queues nothing. It queues a `REFETCH` block (`REFETCH` of a hash,
  see [parameters.md](./parameters.md)): `REFETCH`, the hashes,
  `REFETCH=off`. A `SHRINK` given is set before the block, and `SHRINK=`
  after it restores the library's own (`REQ-06`). Refetches with different
  `SHRINK` values are separate blocks. It is done, as a copy is, once the
  data is rebuilt after it was queued
* `SILCOPY` and `SILMOVE` queue a `COPY` or `MOVE` block
  (`REQ-14`) instead of a tag. Blocks come at the end of the manifest, after
  every tag change, so images are tagged before they are sent. Each block is
  preceded by comments saying what it does and how to give the target, which
  is written as `update/this/path/to/your/desired/destination/library`, and
  ends with `STOPCOPY` or `STOPMOVE`. A `MOVE` block's comments stress that it
  deletes the images from this library. A queued move is done once the data no
  longer has its images; a queued copy, once the data is rebuilt after it was
  queued
* Tag filters match a tag and every tag below it. All required tags must
  match, and no excluded (`!`) one
  * `=` before a tag matches only images with that tag itself, not the tags
    below it. In the tag tree, Alt+click adds one
  * `*` matches any characters, `/` included, so `Animal/*` is every tag below
    `Animal`. Typed in the filter box, a pattern is offered with the number of
    images it matches
  * A `?` button in the filter box (or `?` when not typing) shows this syntax,
    the tag tree's clicks, and examples
* The page's address can hold its settings, after a `#` so changing it
  never reloads the page. The bookmark button in the filter box, between
  the image count and `?`, ("Update URL with SIL settings") writes them,
  replacing the address without adding to the browser's history, and says
  "URL updated, copy or bookmark". Only settings differing from their
  defaults are written, as `name=value` joined by `&`, readable and
  editable by hand: `tag` once per filter, as typed in the filter box
  (`!`, `=` and `*` included); `from`, `to`; `min`, `max` as typed;
  `type`; `sort` as `newest`, `oldest`, `name`, `largest`, `smallest` or `random`;
  `tiles` (`fill`, or `fit` if this browser keeps Fill); `layout` (`tags`,
  or `grid` if this browser keeps By Tag); `tree=open`.
  Values are percent-encoded, eg `tag=%3DAnimal` for `=Animal`, except
  `/ ! *`, which are legal in a fragment and have no meaning in its syntax
* The page applies its address on loading, and whenever it changes (eg
  edited by hand, or Back), leaving the full window view first. Settings
  left out return to their defaults; `tiles` and `layout` don't change the
  browser's saved choices. Names are any case, `+` is a space, and a `tag` value may
  hold several tags, one per line. Settings it can't use (unknown names,
  bad values, types no image has) are ignored and listed, with why, in a
  note under the toolbar that a click closes
* Sort, under the filter button, is Newest (the default), Oldest, Name,
  Largest, Smallest or Random. Images added the same day are in name order
  (`REQ-16`), ignoring case, for both Newest and Oldest, so a sequence such as
  `Flan Step 01`, `Flan Step 02` keeps its order; unnamed images follow, by
  hash. Name sorts named images alphabetically, ignoring case, and puts
  unnamed images last, in Newest order
* Layout, under the filter button beside Tiles, is Grid (the default: each
  image once) or By Tag, kept per browser like Tiles. By Tag gives each tag
  a header, `Tag/Path (n)`, over the images having that tag itself, laid out
  as in Grid; `n` leaves out images only tagged below it. Headers run depth
  first through the tag tree, tags at each level sorted alphabetically,
  ignoring case. An image is shown under every tag it has itself, so may
  appear more than once; tags with no images of their own have no header,
  `LINK` aliases none at all, and untagged images come last, under
  `Untagged`. The filters and sort apply as in Grid. The image count, Select
  all and statistics count each image once; the full window view steps
  through the images as laid out
* A toolbar button, between Queued changes and Library statistics, opens
  the full window view on the first image shown and starts the slideshow
* The full window view has a slideshow, off whenever the view opens. Space
  starts or pauses it. It moves on every 5 seconds; while it runs, Up and Down
  step the delay through 1, 3, 5, 10, 15, 30 and 60 seconds, without wrapping.
  Left, Right, Page Up and Page Down pause it and move. It pauses at the last
  image. Escape leaves the view, ending the slideshow and resetting its delay
* The full window view zooms images (not videos) through three levels: Fit
  all (the default: the whole image fits the window), Fit edge (its shorter
  side fits, cropping the longer) and 1:1 (one image pixel per screen pixel).
  `+` steps forward through them, `-` back, both wrapping, and `=` and `_`
  work as `+` and `-`. Each step shows the new level for a second. The level
  is kept moving between images, and reset when the view closes
* A cropped image can be panned, starting centred on each image. With only
  one dimension cropped, the wheel pans along it, with or without Shift. With
  both, the wheel pans up and down, Shift+wheel sideways. Dragging pans in any
  direction, and doesn't count as a click to move between images
* The view's info line is one line over the bottom of the image, outlined in
  black. `I` steps it through Minimal (the default: date, size, tags), Extended
  (adds the image number, size in pixels once loaded and type, and the short
  hash of an image with no name)
  and Hidden. It ends with `h -
  key help`: `H` or `?` shows or hides a list of the view's keys, which
  Escape closes before leaving the view
* The info line starts with the image's name (`REQ-16`), at both levels that
  show it. A name shared with other images is followed by its number, as its
  links are named, eg `Duck~2`, the number in another color. A queued name is
  shown in place of it in the color of queued tags, and a queued removal
  struck through. Clicking the name, or the short hash of an image with none,
  swaps it for a box to edit it, holding the name (or the queued one) without
  its number, with the hint "Provide optional name". Enter or leaving the box
  queues it, unless it is unchanged; Escape leaves it as it was. Keys typed
  there don't act on the view, and the slideshow pauses
* The info line's tags have a × to queue removing them, shown struck
  through with ↺ to keep them. Tags queued to be added are shown after
  them in green, with a × that unqueues them for this image only. Undoing
  one tag of a queue entry holding several leaves the others queued
* 1:1 zoom shows one image pixel on one screen pixel, using the screen
  pixels per page pixel chosen with `P` in this browser (kept per browser),
  else `WEBPIXELRATIO`, else the browser's own. Browsers that resist
  fingerprinting hide the real ratio (Tor Browser always says 2), so the
  page can't find it. Reaching 1:1 says which ratio is used
* `R` resets the zoom, pan, info line, help and slideshow to how the view
  opens
* Animations and videos only draw while they can be seen, so a large grid
  doesn't load a slow machine: grid tiles out of view are skipped, and the
  grid is hidden while the full window view covers it
* Right-clicking an image, in the grid or the full window view, opens a tag
  menu. At its top, Open image in new tab acts on the image clicked (a page
  from `file://` can't read its images' pixels, so can't copy them; the
  browser's own menu can). Under it, a box names the image clicked, as the
  info line's does, holding its name without its number and the hint "Provide
  optional name"; Enter queues the name and closes the menu. A name typed there
  is queued however the menu closes, except by Escape, which discards it. Below them is a
  box to type a tag (autocomplete, new tags, and the operation tags,
  as in the selection bar), above the 15 tags most recently added
  in this browser (from the menu or the selection bar), most recent first.
  The menu opens with the most recent tag under the pointer, and the box
  just above it, shifted as little as needed to keep it all in the window. Recent tags every target image already has, or has queued,
  are shown ticked and can't be picked. Picking a tag queues adding it and
  closes the menu; so do Escape, a click outside it, scrolling and resizing.
  In the grid, right-clicking a selected image targets the whole selection,
  otherwise just that image. Opening it in the full window view pauses the
  slideshow, and `/` opens it as a right-click at the pointer would (at the
  window's centre if the pointer hasn't moved since the page loaded).
  `'` and `"` open it the same way, with the name box focused and its text
  selected
  Shift+right-click leaves the browser's own menu. Adding the same
  tag to one image after another joins one queue entry. The manifest
  writes one block for each change (op and tags), wherever its entries
  fall in the queue, in the order each was first queued. Recent tags are kept per library in the browser. The
  menu ends with a note: Shift-Right-Click for browser menu
* Names (`REQ-16`) are queued one per image, a later one replacing an
  earlier, and one the image already has taking it off the queue. Name boxes
  drop characters names can't hold as they are typed; pasted text has each
  run of them replaced by a space, and runs of spaces made one. A name is
  cleaned as SIL cleans it when queued, and one SIL would refuse (a Windows
  device name, one looking like a hash, or over 200 bytes) isn't queued, and
  a message says why. The manifest gives names after every tag change, and
  before the operations, so GIF exports and copies take them: a `NAME=` line,
  empty to remove the name, then the image's hash. A queued name is done once
  the data shows the image with it, in the same case
* `web/` and `WebSIL.html` are derived, and kept out of git (`REQ-10`), unless
  `GITWEB` is on. The setting is kept in `web/silStamp.js`, and applied to
  `.gitignore` by `BUILDWEB`
* Files SIL writes for the page start with a comment saying what the file does,
  and that it is generated and should not be edited. `web/silStamp.js` puts
  one value on each line, for people reading or grepping it
