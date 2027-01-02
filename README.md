# Simple Image Library (SIL)

SIL is a command line tool for collecting and organizing images from the
internet and your own files. A library is nothing more than a folder of plain
files and relative symlinks: images are stored once under a name derived from
their content, and tags are ordinary folders of links to them. There is no
database or server, so a library can be browsed with any file manager or image
viewer, moved freely, and shared with git. SIL itself is written in bash on top
of standard open source tools, and aims to stay simple.

# Features

* **Multiple libraries**, each fully contained in its own folder
* **Add images** by URL (including onion addresses, and optionally any URL
  through Tor) or local file path
* **Formats**: JPEG, PNG, GIF, WebP, BMP, TIFF and AVIF images, plus MP4, WebM
  and MOV videos. The format is judged by content, never by file suffix
* **Folder loading**: every supported file in a folder tree (`FILEFOLDER`), or
  only its images or videos (`IMAGEFOLDER`, `VIDEOFOLDER`)
* **Look before loading** (`PREVIEW`): list the files a folder would load, or
  have a manifest rewritten with its folders expanded into files, to review,
  edit and run
* **Batch loading** with manifest files, which also write a report and a
  ready-to-retry list of failures
* **Duplicate detection** by visual fingerprint, confirmed by comparing the
  pictures, so a rescaled or converted copy of an image isn't stored twice, with
  a separate record of every source. A copy with more pixels can optionally
  replace the stored image (`KEEPLARGER`)
* **Duplicate search** (`FINDDUPES`): find copies already in a library, or those
  of one image, tagged for you to review
* **Refetch** a stored file from where it came from, a URL or local file, eg to
  shrink it differently (`REFETCH`). Full local paths are recorded for this, but
  kept out of git
* **Copy or move images between libraries** from a manifest, with their tags,
  sources and names (`COPY`, `MOVE`)
* **Tags** as nested folders you can browse, with aliases (`LINK`), "see
  also" links to related tags (`SEEALSO`) and controlled vocabularies (`REMAP`)
* **Automatic date tags**, linked from day to day, and an `Untagged` tag, so
  every image can be found
* **Shrinking** to save disk space: still images are converted to JPEG at a
  target file size, and animations and videos to animated AVIF. A shrunk image
  is only kept if it still looks like the original
* **Resizing**: still images with more pixels than you need can be scaled down
  as they are added (`MAXEDGE`), as can videos, keeping their sound
  (`MAXVIDEDGE`)
* **Maintenance**: `CHECK` finds problems and `REBUILD` repairs them from the
  stored images
* **Git-ready libraries**, set up so that images added by different people merge
  cleanly
* **Clear reporting**: each image gets a status or a specific reason for failure,
  and the exit status tells scripts if anything failed
* **WebSIL**, a web page in each library for browsing it by tag, name, date and
  file size, and queueing tag changes (`BUILDWEB`)
* **One run at a time**: a library is locked while SIL uses it, so a second run
  stops with an error naming the first. The lock frees itself if SIL is killed
  or the power fails. It works across machines on NFS mounts that support locks

# Parameters

Parameters control what SIL does. Names can be given in any case, and are written
in uppercase here. `sil --help` gives a summary; full details are in
[docs/parameters.md](https://github.com/VCF/simpleImageLibrary/blob/main/docs/parameters.md).

## Configuration files, manifests and precedence

SIL reads parameters from four places. When a parameter is set in more than one,
the later source below takes precedence, and replaces the earlier value rather
than adding to it:

| Order | Source             | Location                  | Applies to                  |
| ----- | ------------------ | ------------------------- | --------------------------- |
| 1     | Global preferences | `~/.sil.conf`             | Every run                   |
| 2     | Library settings   | `<LIBRARY>/sil.conf`      | That library                |
| 3     | Command line       | After `sil`               | That run                    |
| 4     | Manifest           | Any `.txt` file passed to `sil` | Following URIs in that manifest |

* `~/.sil.conf` doesn't exist until you create it
* `sil.conf` is created with each new library, with commented-out examples to
  uncomment and edit
* Both have one `PARAM=VALUE` per line. Blank lines and lines starting with `#`
  are ignored. Parameters that aren't allowed in them (see the table below) are
  ignored with a warning

The library itself is chosen separately, as its `sil.conf` can't be read until
it is known. The first of these is used:

1. `LIBRARY` at the top of a manifest, for the URIs in that manifest
2. `LIBRARY` on the command line
3. The library containing a manifest, however deep within it, for the URIs in
   that manifest
4. The library containing the current folder, however deep within it
5. `LIBRARY` in `~/.sil.conf`

A folder that doesn't exist or is empty is made into a new library. A folder with
other contents is left alone, and SIL halts.

## Command line and manifests

On the command line, parameters come first, followed by any number of URIs and
manifests. A URI is a web or onion URL, a local file path, or the 40 character
hash of a stored image. Flags are given by name alone, and turned off with `0`,
`no`, `false` or `off`:

```bash
sil LIBRARY=~/Pictures/sil
sil TAG=Meme,Politics/Humor REFETCH https://example.com/funny.jpg ./local.png
sil 'LINK=Politics -> Meme/Politics'
sil SHRINK=500kb REFETCH=off manifest.txt
```

A manifest is a text file with a `.txt` suffix, with one parameter or URI per
line. Blank lines, and lines starting with `#`, are ignored. Manifests are given
on the command line; a manifest can't run another manifest. A parameter applies
to the URIs after it, and may be changed as often as needed:

```text
LIBRARY=~/Pictures/sil
SHRINK=500kb

TAG=Animal/Dog
https://example.com/dog.jpg
photos/rex.png

# Parameters can change partway through
TAG=Animal/Cat
SHRINK=0
https://example.com/cat.jpg
```

The two differ in these ways:

| | Command line | Manifest |
| ------------------- | ------------------------------- | -------------------------- |
| Quoting | Follows shell rules: quote values with spaces or special characters, eg `'LINK=A -> B'`, `UNTAG='*'` | Not needed; one pair of surrounding quotes is removed |
| Position | All parameters before the first URI | Any line; `LIBRARY` before the first URI |
| Lasts for | The whole run | The URIs after it, up to the end of the manifest. Settings are then restored |
| Repeating | The last value is used for everything | Each value applies until the next. `TAG=`, `UNTAG=` and `SOURCESTO=` clear the earlier value |
| Relative paths | From the current folder | From the manifest's folder |
| `LINK`, `SEEALSO`, `REMAP`, `TAGRENAME`, `MAKEGIF`, `FINDDUPES`, `ALBUMFOLDER`, `FILEFOLDER`, `IMAGEFOLDER`, `VIDEOFOLDER` | One of each, before any URIs | Any number, each carried out at its line |
| `PREVIEW` | Nothing is loaded: folders given are listed on screen, and each manifest is previewed whole | Nothing from its line on is carried out: the rest is written as a preview |
| Unknown `NAME=VALUE` | Halts | Reported and ignored |
| Reports | On screen only | Also `<manifest>.txt.md`, and failures in `<manifest>.txt.err`, itself a manifest that can be renamed and rerun. Titles over 200 characters are listed there too, with their files' hashes, to be shortened |

## All parameters

The **Where** column shows where a parameter can be set: **G** `~/.sil.conf`,
**L** a library's `sil.conf`, **C** the command line, **M** a manifest. Value
types are:

* **Size**: a file size, 1024-based. A bare number means kilobytes, eg `500`,
  `500kb`, `1.5mb`
* **Percent**: 0-100, with or without `%`
* **Flag**: `NAME` alone or any other value is on; `0`, `no`, `false` or `off`
  is off

### Core library management

| Parameter | Value | Default | Where | Function |
| --------- | ----- | ------- | ----- | -------- |
| `LIBRARY` | Path | See above | G C M | The library to use. Created if needed |
| `SHARED` | Flag | Off | G L C | Off, library files and folders can only be read by their owner (`600` and `700`). On, by everyone (`644` and `755`). Applies to what SIL creates from then on; `REBUILD` applies it to everything |
| `CHECK` | Flag | Off | C | Report problems in the library, changing nothing. Exits with status 1 if any are found |
| `REBUILD` | Flag | Off | C | Repair the library from its stored images, keeping tags. Runs before `CHECK` if both are given |
| `STOPSIL`, `SILSTOP` | Flag | Off | M | Stop reading the manifest at this line |

### Tag management

| Parameter | Value | Default | Where | Function |
| --------- | ----- | ------- | ----- | -------- |
| `TAG`, `TAGS` | Tags | None | C M | Tags to apply, comma separated. `/` or `:` separates levels of a hierarchy, eg `Animal/Dog`. Case-insensitive. `Date`, `Untagged`, `SILCOPY`, `SILMOVE`, `SILREMOVE`, `SILREFETCH` and `SILMAKEGIF` are reserved. `@Field` fills a level from the file, eg `Sites/@DomainName`, or `Trips/@FolderName` for a local file's folder; `@BaseName|Unnamed` falls back to the next with a value |
| `UNTAG`, `UNTAGS` | Tags | None | C M | Tags to remove from images already in the library. `*` removes all but the date tag. Takes `@Field`s as `TAG` does |
| `AUTOTAG` | Tags | None | G L C M | Tags, as `TAG` with `@Field`s, given to every file when first stored or refetched (`REFETCH`), unless the setting for its kind below has a value |
| `IMAGEAUTOTAG` | Tags | None | G L C M | As `AUTOTAG`, for images and videos, in its place |
| `AUDIOAUTOTAG` | Tags | `Audio/@Artist/@Album,Audio/Year/@OriginalYear\|@PublishedYear\|Unknown Year,Source/@Source` | G L C M | As `AUTOTAG`, for audio files, in its place. Audio fields: `@Artist`, `@AlbumArtist`, `@Album`, `@Disc`, `@Track`, `@Title`, `@Genre`, `@Composer`, `@PublishedYear`, `@OriginalYear`, `@Source` |
| `AUTOTITLE` | Name | None | G L C M | A name, as `NAME` with `@Field`s, given to every file when first stored without a `NAME`, or refetched (`REFETCH`) with no name, unless the setting for its kind below has a value, eg `@BaseName` |
| `IMAGEAUTOTITLE` | Name | None | G L C M | As `AUTOTITLE`, for images and videos, in its place |
| `AUDIOAUTOTITLE` | Name | `@Title\|@BaseName` | G L C M | As `AUTOTITLE`, for audio files, in its place |
| `CLEANUNDERSCORE` | Flag | Off | G L C M | Read `_` as a space in names taken from file names, folders and URLs (`@BaseName`, `@FolderName`) |
| `NAME`, `RENAME` | Name | None | C M | Name one image, for its links in tags (eg `tags/Animal/Duck.png`); its stored file keeps its hash. Applies to the next image only, or to every file of the next folder (`FILEFOLDER`, `IMAGEFOLDER`, `VIDEOFOLDER`). `NAME=` removes a name. An image already stored under a different name keeps it until you approve the change, in a review at the end of the run. In a manifest, a line in quotes, eg `"Duck"`, is the same as `NAME=Duck` |
| `LINK` | `SOURCE -> TARGET` | None | C M | Make tag `SOURCE` a symlink to tag `TARGET`, as an alias. Asks before moving any images already in `SOURCE`. `SOURCE -> !TARGET` removes the alias |
| `SEEALSO` | `SOURCE -> TARGET` | None | C M | Put a "see also" link to tag `TARGET` in tag `SOURCE`'s folder, eg `SOURCE/See also - Sad`, pointing the way to a related tag. Not an alias: holds and counts no images. `SOURCE -> !TARGET` removes it |
| `REMAP`, `MAPTAG`, `TAGMAP`, `MAP` | `SOURCE -> TARGET` | None | C M | Quietly replace tag `SOURCE` with `TARGET`, for existing images and from now on. Kept in `RemappedTags.txt` in the library, which can be edited by hand |
| `TAGRENAME`, `RENAMETAG` | `SOURCE -> TARGET` | None | C M | Rename tag `SOURCE` to `TARGET` once, eg to fix a misspelling: its files move, merged with any already in `TARGET`. Unlike `REMAP`, not remembered. Also renames a `LINK` alias, or a "see also" link given by its path (`Mood/See also - Sad -> Glum`). A change of case alone (`cpu -> CPU`) moves nothing and only changes how the tag is shown |
| `CLEANTREE` | Flag | Off | G L C | Remove a parent tag from images that also have a tag below it: `Animal` and `Animal/Dog` leave `Animal/Dog`. Turning it on cleans the whole library; while on, each tagged image is cleaned |

### General file recovery

| Parameter | Value | Default | Where | Function |
| --------- | ----- | ------- | ----- | -------- |
| `TOR`, `USETOR` | Flag | Off | G L C M | Download through `torsocks`. Onion addresses always are |
| `HEADLESS` | Flag | Off | G C M | Never ask a question. What needs a yes or no (`LINK` moving images, a duplicate bringing a new `NAME`) is left undone as `NEEDSANSWER`, and listed in a manifest's error log to retry at a terminal |
| `REFETCH` | Flag | Off | G L C M | Fetch stored files again and replace them, eg with a different `SHRINK`. Given a URL or local path that a stored file records as its source, that file is replaced; one not recorded loads as usual. Given a hash, the file is fetched from one of its recorded sources. Tags and names are kept, and automatic ones added as on a first load |
| `REMOVE` | Flag | Off | C M | Remove files from the library, with their tags and records |
| `SOURCESTO` | Hash | None | C M | With `REMOVE`, give the sources of the files removed to this stored file, eg the duplicate being kept, so that their URLs aren't loaded again. The hash may be shortened to 6 or more characters. If it isn't another stored file, nothing is removed. `SOURCESTO=` clears it |
| `COPY`, `CP`, `SILCOPY` | `SOURCE -> TARGET` | None | M | Copy the files whose hashes follow, one per line, from library `SOURCE` to library `TARGET`, with their tags, sources and names. `SOURCE ->` may be left out, for the library in use. Both must exist. A hash may be shortened to 6 or more characters. The block ends at the next line that isn't a hash or a `NAME`, which names the next copy. In the target they are added as new files, with its settings, and dated today. `SILCOPY` is a reserved tag |
| `MOVE`, `MV`, `SILMOVE` | `SOURCE -> TARGET` | None | M | As `COPY`, then remove each file from `SOURCE` once its copy succeeded. `SILMOVE` is a reserved tag |
| `STOPCOPY` | Flag | Off | M | End a `COPY` or `MOVE` block. Does nothing else; for legibility |
| `STOPMOVE` | Flag | Off | M | As `STOPCOPY` |
| `FILEFOLDER` | Path | None | C M | Load every supported file (images, videos, audio) in a folder and those below it, each as if its path had been given, with the settings in effect. Hidden files, links to folders and SIL libraries are skipped, and files that aren't media are ignored, with a note. A `NAME` given with it names every file, numbered; files already stored under another name join the review at the end of the run. Can't be used with `REMOVE` or `UNTAG` (`FOLDERFAIL`) |
| `IMAGEFOLDER` | Path | None | C M | As `FILEFOLDER`, for still images only |
| `VIDEOFOLDER` | Path | None | C M | As `FILEFOLDER`, for what moves: videos, and GIF, WebP and AVIF images with several frames |
| `PREVIEW` | Flag | Off | C M | Show what would be loaded, without loading it. In a manifest, eg `foo.txt`, nothing from its line on is carried out: the rest is written to `foo.txt.preview`, a manifest to review, edit and run, with the settings in effect, and each media folder replaced by the files it would load. `sil PREVIEW foo.txt` does so for the whole manifest. `sil PREVIEW 'FILEFOLDER=~/Pictures' > list.txt` lists a folder's files, by full path, as a manifest. On the command line it changes no library and needs none, and halts if given with a URI or any other action |

### Image recovery

| Parameter | Value | Default | Where | Function |
| --------- | ----- | ------- | ----- | -------- |
| `REFETCHPSNR` | Decibels | `18` | G L C M | With `REFETCH`, how closely the fetched file must match the stored image (PSNR, see `SHRINKMINPSNR`) to replace it. Otherwise a hash is `NOMATCH`, and a URL or local file loads as any other. `0` accepts any |
| `KEEPLARGER` | Flag | Off | G L C M | When a duplicate has more pixels than the stored image, replace the stored image, keeping its tags, sources and date. Logged in `ReplacedImages.tsv`, with the old file kept in `replacedWithHigherRes/` |

### Audio recovery

| Parameter | Value | Default | Where | Function |
| --------- | ----- | ------- | ----- | -------- |
| `ALBUMFOLDER`, `CDFOLDER` | Path | None | C M | Load the folder of one ripped CD: each track as a local file, given the folder's cover if it has no art, and marked as a CD (`TMED`/`MEDIA`), so filed under `Source/CD` and kept out of git. Disc folders (`CD1/`, `Disc 2/`) are loaded too. Refused as `NOTALBUM`, with guidance, unless it holds tracks and no image or one cover (`front`, `cover`, `folder`, `album`, `AlbumArt*` or the album's name, `.jpg` or `.png`). WAV and M4A tracks refuse it. Needs `mid3v2` (python3-mutagen), `metaflac` (flac), `vorbiscomment` (vorbis-tools) or `opustags` for the formats it holds |
| `ALBUMART`, `COVERART` | Path | None | C M | The cover for the next `ALBUMFOLDER` only, in place of the folder's own images. A relative path is inside the album folder |

### Image export

| Parameter | Value | Default | Where | Function |
| --------- | ----- | ------- | ----- | -------- |
| `MAKEGIF`, `SILMAKEGIF`, `EXPORTGIF`, `GIFEXPORT` | Hash | None | C M | Export the image with this hash, or the only one starting with these characters, as an animated GIF in `GIFFOLDER`, named after the image's `NAME` if it has one, or its hash. For tools and frameworks that can't show AVIF or other video formats; exports are meant to be used and discarded. Reports the file size against the source's, and how closely its fingerprint matches. `SILMAKEGIF` is a reserved tag |
| `GIFFOLDER` | Path | `gifexport` | G L C M | Where `MAKEGIF` writes. Relative paths are inside the library, and kept out of git by its `.gitignore` |

### Image and video management

| Parameter | Value | Default | Where | Function |
| --------- | ----- | ------- | ----- | -------- |
| `THRESHOLD` | Percent | `90%` | G L C M | How similar two images must be to count as duplicates. Use a high value, eg `98%`, to keep near-identical images apart |
| `DUPEPSNR` | Decibels | `18` | G L C M | How closely a match found by `THRESHOLD` must resemble the stored image itself (PSNR, see `SHRINKMINPSNR`) to be a duplicate. Otherwise it is stored as a new image, as unrelated pictures can have similar fingerprints. `0` turns the check off |
| `DUPETAG` | Tags | `Check - Potential Duplicates` | G L C M | Tags, as `AUTOTAG`, given to an image stored as new though `THRESHOLD` matched it to a stored one, because `DUPEPSNR` found the pictures differ or they couldn't be compared, and to the stored images it matched, so that you can review them together. Empty (`DUPETAG=`) for none |
| `FINDDUPES` | `ALL`, hash or path | None | C M | Search the stored images for ones showing the same picture: every image with every other (`ALL`), or one image with the rest, given as a hash, which may be shortened, or a local file, which is only compared and not loaded. Those found are given `DUPETAG` and reported in groups; nothing is removed. Pairs are remembered in `images/dupePairs.txt`, so images you have reviewed and untagged aren't tagged again. Can take minutes for a large library |
| `DUPEBY` | Metric | `PSNR` | G L C M | How `FINDDUPES` compares images. `PSNR`: as loading does, by `THRESHOLD` then `DUPEPSNR`. `FINGERPRINT`: by `THRESHOLD` alone, which is fast but finds unrelated images too. `CROP`: images that are crops of one another, whatever their dimensions; needs `python3-opencv`, and keeps a `cropIndex/` folder in the library, which can be deleted |
| `CROPSCORE` | Percent | `90%` | G L C M | How closely the part that two images share must match, for `DUPEBY=CROP` to find them. A lower value, eg `85%`, includes more memes made from one template with other captions |
| `MAXEDGE` | Pixels | `0` (off) | G L C M | Most pixels a still image may have along its longest edge, eg `1920`. One with more is scaled down, keeping its format and transparency. Applies as images are added, or fetched again with `REFETCH` |
| `SHRINK` | Size | `0` (off) | G L C M | Target file size for still images, which are re-encoded as JPEG |
| `SHRINKTRIGGER` | Number | `2` | G L C M | Only shrink still images whose file size is at least this many times `SHRINK` |
| `SHRINKMINSAVE` | Percent | `25%` | G L C M | Keep the original unless shrinking saves at least this much. Also applies to `SHRINKVID` |
| `SHRINKMINQUAL` | `0`-`100` | `40` | G L C M | Lowest JPEG quality `SHRINK` may use. If the target can't be met at this quality, the image's resolution is reduced until it can. `0` never reduces resolution |
| `SHRINKMINPSNR` | Decibels | `30` | G L C M | Quality check for `SHRINK`: a shrunk image must stay at least this close to its original (PSNR; higher is closer, 40+ looks identical), or it is not added. `0` turns the check off |
| `MAXVIDEDGE` | Pixels | `0` (off) | G L C M | As `MAXEDGE`, for animations and videos, eg `1280`. A video with more is scaled down in its own format with its sound, or as `SHRINKVID` converts it. Animated GIF and WebP are only resized by `SHRINKVID` |
| `SHRINKVID` | `HIGH`, `MEDIUM`, `LOW`, `OFF` | `OFF` | G L C M | Convert animated GIF and WebP images, and videos, to animated AVIF at this quality. Removes transparency and sound |
| `SHRINKVIDPSNR` | Decibels | `18` | G L C M | As `SHRINKMINPSNR`, for `SHRINKVID` and `MAXVIDEDGE`. Lower, as AV1 smooths away GIF dithering and grain, which looks clean but lowers the score |
| `FLATTEN` | Flag | Off | G L C M | Allow `SHRINK` to shrink images with transparency, by placing them on white |

### WebSIL configuration and building

| Parameter | Value | Default | Where | Function |
| --------- | ----- | ------- | ----- | -------- |
| `BUILDWEB` | Flag | Off | C | Build or update `WebSIL.html`, a page for browsing the library in a web browser. See [WebSIL](#websil) |
| `GITWEB`, `WEBGIT` | Flag | Off | C M | Share the web page through git, for people who won't build their own. Kept with the page, and applied to the library's `.gitignore` by `BUILDWEB`: `sil GITWEB=on BUILDWEB` |
| `WEBACCENT` | Color | `blue` | G L C | The web page's accent color: `blue`, `teal`, `green`, `amber`, `violet`, `rose`, or a hex color such as `#3a7bd5`. Applied by `BUILDWEB` |
| `WEBPIXELRATIO` | Number | Browser's | G L C | Screen pixels per page pixel for the page's 1:1 zoom, for browsers that hide it: Tor Browser always reports 2, so on an ordinary screen set `1`. `P` in the page's full window view overrides it per browser. Applied by `BUILDWEB` |

# WebSIL

`sil BUILDWEB` writes `WebSIL.html` into the library, with its support files and
data in `web/`. Open it in any web browser; it needs nothing outside the library,
not even a network connection.

* **Browse** a grid of images, each either fitted whole into its tile or
  cropped to fill it (Fit or Fill, under the filter button). Click one to fill the window, then
  move with the arrow keys or Page Up/Down, and leave with Escape. Its tags are
  shown there; click a tag's × to queue removing it. Tags queued to be added
  are shown too, in green, and their × unqueues them. The image's name is
  shortened to the start of its hash: enough characters to tell it from every
  other image in the library, plus two, eg `0060d...`
* **By Tag**: the Layout setting under the filter button switches from one Grid
  to By Tag, which shows each tag as a header, with the number of images it
  has itself (not the tags below it), over those images. Tags run depth first
  down the tag tree, alphabetically at each level, so an image with several
  tags is shown under each. `LINK` aliases are not shown, nor tags with no
  images of their own; untagged images come last. The filters still apply
* **Slideshow**: the projector button in the toolbar starts a slideshow from
  the first image shown, as `S` does. In the full window view, `S` (or Space
  on an image, while no audio is playing) starts or pauses it, moving on every
  5 seconds. `,` and `.` (or `<` and `>`) make it faster or slower (1, 3, 5,
  10, 15, 30 or 60 seconds), and Left, Right, Up, Down or Page Up/Down return
  to moving by hand. It stops at the last image, and is always off when the
  view is opened again
* **Zoom**: in the full window view, `+` and `-` step through Fit all (the
  whole image), Fit edge (its shorter side fills the window) and 1:1 (actual
  pixels). Pan a cropped image with the wheel (Shift+wheel sideways) or by
  dragging. `I` cycles the info line between minimal, extended and hidden, `R`
  resets the view, `/` opens the tag menu as a right-click would (see below),
  and `H` or `?` lists every key
* **Filter** by tags or text, typed with autocomplete or picked from the tag tree. A
  tag's `SEEALSO` links come first in the tree, in a color of their own, and
  clicking one jumps to the tag it points to, without filtering. The tree's
  Find tag box shows only the tags whose names hold some text, and with a `+`
  after it, the tags below them as well; its `×` clears it, and the `?` beside
  it lists the clicks. A click in the tree replaces the required tags with the one clicked, unless the
  magnet (🧲) in the filter box is on, when it adds to them; the eraser clears
  every tag and text filter. All tags given must match, and `!` excludes a tag, eg `SciFi` and `!Fantasy`. A
  tag also matches the tags below it: `Animal` includes `Animal/Dog`, and with
  `LINK=Pet/Dog -> Animal/Dog`, `Pet` includes `Animal/Dog` too. `=`
  matches only the tag itself (`=Animal`; Alt or Ctrl+click in the tree), and `*` any
  characters, across levels: `Animal` with `!Animal/*` finds animals not yet
  given a more specific tag. The first entry offered while typing, `Text
  Match`, finds files by text instead: any part of their name, of an audio
  file's title, artist or album, or (4 or more hex digits) of their ID. `~`
  before the text searches tags too, and `!` leaves out what matches, eg
  `!~dog`. The `?` button in the filter box explains it all,
  with examples. Images
  can also be filtered by the date added, file size and type, and sorted by
  date, file size or at random, from the filter button beside the tag box. The
  date filter's calendar shows which days have images, and roughly how many
* **Bookmark** a view: the bookmark button in the filter box puts the
  filters, sort, tiles, layout and tag tree in the page's address, after a `#`, to
  copy or bookmark. Only settings changed from their defaults are written,
  readably, so they can be edited by hand, eg
  `WebSIL.html#tag=Animal&tag=!Animal/Dog&sort=random&tiles=fill`. Opening
  such an address, or editing it, sets the page up to match, without
  reloading; anything it can't use is listed in a note that a click closes.
  The settings are `tag` (once per filter, as typed in the filter box),
  `text` (the same, for text filters, eg `text=!~dog`),
  `from` and `to` (YYYY-MM-DD), `min` and `max` file size (eg `200kb`), `type`,
  `sort` (`newest`, `oldest`, `name`, `album`, `similar`, `largest`,
  `smallest`, `random`; or `album` or `similar` over another, eg `album,name`), `tiles` (`fit`,
  `fill`), `gather` (`on`, `off`), `layout` (`grid`, `tags`), `tree`
  (`open`) and `pin` (once per pinned tag). Pins differ from the rest: an
  address without any leaves the browser's pins alone, and if it has others than
  the browser, the page asks which to use
* **Bookmark a file**: the bookmark icon in an image's right-click menu does
  the same, and adds the file (`file`, and in By Tag its `section`). Opening
  it scrolls straight to the file and rings it, or with `full=on` (added in
  the full window view) shows it full window: handy for sharing one image,
  or for coming back to where tagging stopped
* **Look**: the toolbar's buttons are icons; hover one for its name. The theme
  button switches between the system's light or dark setting, Dark and Light.
  Each library's page can have its own accent color, set with `WEBACCENT`
* **Change tags**: select images (Select, or Ctrl+click, Shift+click for a
  range), type tags, and Add or Remove them. Text starting with `"` or `'` is a
  title instead: Add then names every selected image, and a quote alone clears
  their names. The bar's `?` shows help. The selection bar opens with the
  first image selected; Select hides or shows it again, keeping the selection. A new tag, once queued, is offered
  by autocomplete like the library's own. Show only selected narrows the
  grid to the selection to check it first. A web page can't change files, so
  changes are queued and saved as a manifest naming each image by its hash.
  Download it, or copy it into a `.txt` file, then run it as the page shows:

  ```bash
  sil LIBRARY=~/Pictures/sil BUILDWEB ~/Downloads/WebSIL_Manifest_2026-11-21_1042.txt
  ```

* **Several tabs** of one library, in the same browser, share one queue: each
  shows the changes made in the others, the manifest holds them all, and
  Discard all changes empties the queue for every tab. Filters, sort and
  selection are each tab's own. After running the manifest, reload every tab.
  A tab with old data still tags the right images, as they go by hash, but tag
  tree changes go by name: one made from data older than the library's last
  change is marked `# CHECK THIS` in the manifest. The library opened by
  another path, or in a private window, has a queue of its own
* **Lost changes**: if an image was removed or replaced before its queued
  changes were made, they can't be. On loading, the page takes them off the
  queue and lists them in a notice, each with the full hashes of its images,
  which stays until dismissed. They may have been made already, if their
  manifest was run before the images went
* **Right-click** an image, in the grid or the full window view, to add a tag
  to it, or use the icons at the top: the gear lists SIL operations (make a
  GIF, copy, move, refetch, remove) and copies its ID, the next opens it in a
  new tab (under its name, if it has one, so saving it from there keeps the
  name), and the box selects it. To add a tag: type one, with autocomplete or as a new tag,
  or pick one of the 15
  tags last added in this browser, listed most recent first under the
  pointer (one too long for the menu is shown whole with the mouse over it).
  A tag the image already has, or has queued, is ticked, and picking it removes
  it. With several images selected, a tag only some have isn't ticked, and
  picking it adds it to the rest.
  Right-clicking a selected image in the grid tags, or names, every selected
  image. Shift+right-click gives the browser's own menu. In the full window
  view, `/` opens the menu at the pointer too
* **Pinned tags**: to give many images a similar set of tags, pin those tags.
  Right-click one in the tag tree, or wherever its chip is shown, and choose Pin.
  In the tree, `Pin all 12 child tags` pins every tag below one, asking first if
  that adds more than 20 pins, and `Unpin 3 child tags` unpins them.
  Pinned tags are then listed beside an image's right-click menu, and clicking
  one adds it to the image, or removes it, leaving the menu open for the next.
  They are blue if the image has the tag, green if it is queued to be added and
  dark red if queued for removal. With several images selected that differ, a count
  shows how many will have it, eg `Dog 3/12`, and a click adds it to the rest.
  Only a tag's last level is shown, unless two would look the same; hover it for
  the rest. Operations, eg `SILCOPY`, can be pinned too. The pane's `×` unpins
  them all. Each browser keeps its pins for each library, and a bookmark holds
  them, to use elsewhere or to switch between sets
* **Move the menu**: if the right-click menu covers what you want to see, drag it by
  the blank part of its top row, or of the pinned tags pane, which moves with it. It
  can go partly out of the window, and stays put until it closes, even as you move
  between images
* **Tag one image after another**: in the full window view, Page Up and Page Down
  move between images with the right-click menu left open, and the menu then
  applies to the image shown. The arrow keys do too, once the focus is out of the
  menu's text boxes, eg after clicking a pinned tag. A name typed is queued for
  the image you leave
* **Right-click a tag** on the full window view's info line, or a pinned or recent
  tag, for a small menu that gives its full path, and adds, removes or keeps it, or
  pins or unpins it. In the filter box and the selection bar, it only pins or unpins
* **Tag from the tree**: in the full window view, the tag tree icon (or `T`)
  opens the tag tree beside the image. Its tags are colored by the file
  shown (blue if it has them, green if queued to be added, red if queued for
  removal), and a click toggles one.
  A branch of `LINK` aliases, eg `Tag Collections/Lab work`, then works as a
  set of tags often used together
* **Reorganize tags**: right-click a tag, alias or "see also" link in the tag
  tree to queue `REMAP`, `LINK`, `TAGRENAME` or `SEEALSO` on it, or to remove
  a link; hover an operation's ⓘ for what it does. Queued tree changes are
  marked in the tree, can be unqueued from the same menu, and go in the
  manifest after the tag changes and names, in an order that keeps the tag
  names the page showed valid
* **Copy or move** images to another library: select them, and Add the tag
  `SILCOPY` or `SILMOVE`. These are queued as `COPY` or `MOVE` blocks at the end
  of the manifest, after the tag changes. Edit the manifest to give the target
  library in place of the placeholder before running it; SIL refuses the block
  until then. `SILMOVE` deletes the images from this library once copied
* **Remove or refetch** images: Add the tag `SILREMOVE` or `SILREFETCH`.
  `SILREFETCH` fetches each again from a recorded source, a web address or
  local file, replacing it if it still matches. The manifest lists the
  library's import settings, eg `SHRINK`, to change first if wanted.
  Each is its own block in the manifest, which ends where its images do
* **Export as GIF**: Add the tag `SILMAKEGIF`, for a `MAKEGIF=<hash>` line per
  image. For tools that can't show AVIF or other video formats
* **Name** an image (`NAME`): type the name in the box at the top of its
  right-click menu, or click its name in the full window view's info line
  (or its short hash, in the extended info line `I` gives), and press Enter.
  Characters names can't hold are left out as you type or paste. A name shared
  by several images shows its number, eg `~2`, in another color. Names are
  queued as `NAME=` lines, after the tag changes. To give many images one name,
  select them and type it after a `"` in the selection bar, or right-click one of
  them: the box then names them all, or removes their name if emptied. If their
  names differ it starts empty, saying how many there are, and changes nothing
  unless a name is typed
* **Similar images**: the Similar sort shows the images recorded as pairs, by
  `FINDDUPES` or by a load that was in doubt, side by side: surest first, the
  largest file first in each group, and a colored bar under each group, which
  gives how alike each image is to its closest match, eg `PSNR 33.9 dB`. The
  tooltip, and the extended info line (`I`) in the full window view, list each
  match and its score. All
  other images follow, in the order of the sort chosen before it. Images stay
  together after you have reviewed and untagged them; filter by the `DUPETAG`
  tag to see only those left. The sort is offered once pairs are recorded and
  `BUILDWEB` has been run
* **Keep one duplicate**: in the Similar sort, right-click the image to keep and
  choose Keep this duplicate version. It queues adding the tags of the other
  images in its group, `SILREMOVE` for them, with their sources going to the image
  kept (`SOURCESTO`), and removing its `DUPETAG` tag. If it has no name it takes
  theirs, and if there are different names you are asked which to use. Only images
  the filters show are removed. Hover the `?` beside it for a summary
* **Not duplicates**: in the same menu, for similar images that are all worth
  keeping. It queues removing the `DUPETAG` tag from every image shown in the
  group, so the next search leaves them untagged
* **Audio**: audio files are tiles too, showing their cover art, title and
  artist, with a play button in the corner. The full window view shows the
  cover beside the details (album, track, year, length). The type filter has
  All images, All audio and All video. The Album sort groups tracks by album,
  then disc and track, and their tiles then give the album, disc and track
  too. It is laid over the sort chosen before it, which orders everything
  else: pick Name then Album, and images follow the music by name. The Play
  audio button, beside Slideshow, plays the
  audio shown, in the order shown, as a playlist that wraps. The player opens
  at the bottom right, and the keyboard's media keys work through it
  * Keys, while it is open: Space plays or pauses, Up and Down set the volume,
    `M` mutes, Shift+Left and Shift+Right seek 10
    seconds, and `[` and `]` go to the previous or next file. Keys typed into
    a text box always go to the text
* **Field tags**: a tag can hold `@` fields that SIL fills in from each file's
  metadata (see `TAG` above), eg `Audio/@Artist/@Album`. The tag boxes list
  the fields as `@` is typed, and preview what each selected file would get.
  The rule is queued as written, for SIL to fill in when the manifest runs
* **Summary**: the number of files of each kind (images, video, audio), their
  file sizes by type, the total playing time, and a histogram of file sizes

The page's data isn't updated by every run, which would be slow for a large
library. Instead, each run that changes the library notes the time in
`web/silStamp.js`, and the page
says when its data is out of date and how to rebuild it. `web/` and
`WebSIL.html` are kept out of git, as each copy of a library builds its own.
To share the page with people who clone the library but don't run `sil`, run
`sil GITWEB=on BUILDWEB`, then commit `web/` and `WebSIL.html`.

Audio metadata and cover art are read through a cache, `web/cache/`, so a
build reads only the audio files that are new or have changed (about 45 ms a
file over NFS, or 8 minutes for 10,000 tracks read in full). Covers there are
capped at 800 pixels and follow the `MAXEDGE` and `SHRINK` in `sil.conf` (not
a one-off on the command line); changing those, or the fields SIL knows,
empties the cache, and the next build reads every file again. The
cache is derived, so deleting it is safe, at the cost of one slow build. It
is always kept out of git, `GITWEB` or not, as purchased covers belong to the
store: a clone shows no covers until its first `BUILDWEB`.

# Installation

SIL runs on Linux with bash, and needs no compiling. The commands below are for
Debian and Ubuntu; on Ubuntu, `findimagedupes` is in the `universe` repository.

1. Install the tools SIL uses:

   ```bash
   sudo apt install git curl file imagemagick findimagedupes ffmpeg perl util-linux
   ```

   To download through Tor, using `TOR` or onion addresses, also install
   `torsocks`:

   ```bash
   sudo apt install torsocks
   ```

   To load ripped CDs with `ALBUMFOLDER`, also install the tag writers:

   ```bash
   sudo apt install python3-mutagen flac vorbis-tools opustags
   ```

   To find cropped copies of images with `DUPEBY=CROP`, also install OpenCV:

   ```bash
   sudo apt install python3-opencv
   ```

   The packages, and what SIL uses each for. SIL stops with the command to
   install one if it is missing when needed:

   | Package | Commands | Used for | Needed |
   | ------- | -------- | -------- | ------ |
   | `git` | `git` | Getting SIL; keeping libraries in git (SIL itself doesn't run it) | Optional |
   | `curl` | `curl` | Downloading images | Required |
   | `file` | `file` | Telling formats apart by their content | Required |
   | `imagemagick` | `identify`, `convert` | Inspecting, shrinking and fingerprinting images | Required |
   | `findimagedupes` | `findimagedupes` | Fingerprinting images, to find duplicates | Required |
   | `ffmpeg` | `ffmpeg`, `ffprobe` | Animations and videos: inspecting, fingerprinting, shrinking, GIF export | Required |
   | `perl` | `perl`, with `Unicode::Normalize` | Reading accented letters in names and tags alike, however they were written (Ubuntu's `perl-base` alone lacks the module) | Required |
   | `util-linux` | `flock` | Keeping two runs from using one library at once (installed on every Ubuntu) | Required |
   | `torsocks` | `torsocks` | Downloading through Tor (`TOR`, onion addresses) | Optional |
   | `python3-mutagen` | `mid3v2` | `ALBUMFOLDER`: writing cover art and the CD mark into MP3, keeping its other tags | Optional |
   | `flac` | `metaflac` | `ALBUMFOLDER`: the same for FLAC | Optional |
   | `vorbis-tools` | `vorbiscomment` | `ALBUMFOLDER`: the same for Ogg Vorbis | Optional |
   | `opustags` | `opustags` | `ALBUMFOLDER`: the same for Opus (in Ubuntu's `universe`) | Optional |
   | `python3-opencv` | `python3`, with `cv2` | `DUPEBY=CROP`: finding images that are crops of one another | Optional |

2. Get the code, wherever you would like to keep it. SIL needs the whole folder,
   not just the `sil` script. Either:

   * **A release** (recommended): download the `.tar.gz` "Source code" from the
     latest of the [releases](https://github.com/VCF/simpleImageLibrary/releases),
     and unpack it. It holds only what SIL needs to run. Changes are listed in
     [CHANGELOG.md](CHANGELOG.md). The folder is named after the version; you
     may rename it, eg to `simpleImageLibrary` as below:

     ```bash
     tar xzf simpleImageLibrary-2.0.0.tar.gz
     mv simpleImageLibrary-2.0.0 simpleImageLibrary
     ```

   * **git clone**, to follow development, run the tests, or contribute. This
     includes the test suite and the project's history. `--depth 1` leaves out
     the history:

     ```bash
     git clone --depth 1 https://github.com/VCF/simpleImageLibrary.git
     ```

3. Add SIL to your `$PATH`, by linking it into a folder already on your path. On
   Ubuntu, `~/.local/bin` is added to the path at login if the folder exists, so
   you may need to log in again if you have just created it:

   ```bash
   mkdir -p ~/.local/bin
   ln -s "$PWD/simpleImageLibrary/sil" ~/.local/bin/sil
   ```

   Or add the folder itself to your path, by adding this line to `~/.bashrc`,
   using the actual location of your copy:

   ```bash
   export PATH="$PATH:$HOME/path/to/simpleImageLibrary"
   ```

4. Check that it works, and optionally set a default library, which `sil CHECK`
   below creates. Without a default, run SIL from inside a library, or give
   `LIBRARY` each time:

   ```bash
   sil --version
   echo 'LIBRARY=~/Pictures/sil' >> ~/.sil.conf
   sil CHECK
   ```

## Checking for past false duplicates

Before version 2.15.0, SIL could discard an image as a duplicate of an unrelated
picture that happened to have a similar fingerprint. `tools/auditDupes.sh`, in
SIL's folder, looks for images this may have happened to:

```bash
simpleImageLibrary/tools/auditDupes.sh ~/Pictures/sil
```

It compares each local file the library recorded, if still there, with the
stored image it was matched to. Those that look different are written to a
manifest, `auditDupes.txt` in the current folder (or a file you name after the
library). A file edited since it was loaded is listed too. The library isn't
changed, and nothing is downloaded.

Images recorded from two or more URLs are also listed, though not compared, as
that needs the URLs fetched again. Loading the manifest does this: a true copy
is discarded again, and a different picture is stored as a new image.

Review the manifest, delete any lines you don't want, then load the rest with
`sil auditDupes.txt`.

## Cover art in file managers

File managers show an audio file's embedded cover art as its icon only if a
thumbnailer is registered for its format. Some desktops register one for MP3
alone (Linux Mint's MATE, for example), so Ogg, Opus, FLAC and M4A files show a
plain icon. `ffmpegthumbnailer` reads their cover art. To register it for your
user, install it, then add a thumbnailer entry:

```bash
sudo apt install ffmpegthumbnailer
mkdir -p ~/.local/share/thumbnailers
cat > ~/.local/share/thumbnailers/audio-cover-art.thumbnailer << 'END'
[Thumbnailer Entry]
TryExec=ffmpegthumbnailer
Exec=ffmpegthumbnailer -i %i -o %o -s %s -m
MimeType=audio/ogg;audio/x-vorbis+ogg;audio/x-opus+ogg;audio/x-flac+ogg;audio/flac;audio/mp4;audio/x-m4a;audio/webm;
END
```

Refresh an open folder (F5) to see the covers. Tag links show their file's
cover art too, as the thumbnailer follows the link.
