# Recognized parameters

This file describes the parameters recognized by SIL. Every parameter that can
be set in a library's `sil.conf` also has a commented example in
[templates/sil.conf](../templates/sil.conf); see "Adding a parameter" in
[conventions.md](./conventions.md).

* Parameters are parsed case-insensitive
  * Parameters are held internally as uppercase environment variables, prefixed
    with `SIL_`. So the parameter `TAG` will be stored in `$SIL_TAG`
  * In documentation, parameters will be shown uppercase
* Some parameters have aliases - these will be internally remapped to their
  "main" parameter name when parsed. For example, if a user passes parameter `TAGS`, it is recognized as an alias
* On the command line, parameters are included after `sil` and before the URI or
  manifest path
* Most parameters will be of `PARAM=VALUE` format
  * `sil TAG=Meme https://example.com/funny.jpg`
* Some parameters may be set as flags by just passing them
  * `sil TOR https://example.com/funny.jpg`
  * Flags can optionally have a value, eg `TOR=1`. The value will be ignored
  * Flags can be unset by passing `0`, `no`, `false` or `off` (any case), eg
    `TOR=0` or `TOR=off`
* Multiple parameters can be separated by spaces
  * `sil TAG=Meme TOR https://example.com/funny.jpg`
* Parameter values can be quoted if they have special characters. The quotes can
  optionally include the parameter name as well.
  * `sil TAG='Meme/Politics' https://example.com/funny.jpg`
  * `sil 'TAG=Meme/Politics' https://example.com/funny.jpg`
* Setting a parameter again replaces its previous value; values are never
  merged. Parameters that accept several values (eg `TAG`) take them as one
  comma-separated value
  * `sil TAG=Meme TAG=Politics ...` results in just `Politics`
  * `sil TAG=Meme,Politics ...` results in both
* In configuration and manifest files, values may also be quoted; one pair of
  matching surrounding quotes is removed
* Some parameters have a type, and invalid values halt SIL with an example of
  the expected format:
  * Size: a file size such as `500kb` or `2mb` (see `SHRINK`)
  * Pixels: a whole number of pixels, `16` or more, with optional `px`, eg
    `1920` or `1920px`, or `0` for off (see `MAXEDGE`)
  * Percent: a whole number 0-100, with optional `%`, eg `25` or `25%`
  * Number: a positive number, decimals allowed, eg `2` or `1.5`
  * Decibels: a number, `0` or more, decimals allowed, with optional `dB`, eg
    `30`, `27.5` or `30dB` (see `SHRINKMINPSNR`)
  * Level: `HIGH`, `MEDIUM`, `LOW` or `OFF`, any case (see `SHRINKVID`)
  * Metric: `PSNR`, `FINGERPRINT` or `CROP`, any case (see `DUPEBY`)
  * Color: a color name or hex color (see `WEBACCENT`)

## Configuration files

Parameters can be stored in two `PARAM=VALUE` files (see `REQ-02` for
precedence). Blank lines and lines starting with `#` are ignored.

Configuration files hold settings that apply broadly. Some parameters can't be
set in them; SIL warns and ignores those lines:

* `TAG`, `UNTAG`, `REMOVE`, `SOURCESTO`, `LINK`, `SEEALSO`, `REMAP`,
  `TAGRENAME`, `STOPSIL`, `COPY`, `MOVE`, `STOPCOPY`, `STOPMOVE`, `ALBUMFOLDER`, `ALBUMART`,
  `FILEFOLDER`, `IMAGEFOLDER`, `VIDEOFOLDER`, `FINDDUPES` and `PREVIEW` - in
  neither file.
  They apply to individual images or are one-time actions; use the command line
  or a manifest
* `LIBRARY` - in `~/.sil.conf` only, as a default library

Unlike `TAG` and `NAME`, the automatic tags and names (`AUTOTAG`,
`AUTOTITLE` and their image and audio forms) and `DUPETAG` may be set in both:
they are rules for a library, not for one image.

| File                  | Hidden | Scope                                     |
| --------------------- | ------ | ----------------------------------------- |
| `~/.sil.conf`         | Yes    | User's global defaults, in `$HOME`        |
| `<LIBRARY>/sil.conf`  | No     | One library; created from `templates/sil.conf` |

## LIBRARY

The library parameter specifies the file path to the image library

* Can be set in `~/.sil.conf` as a default library, or in a manifest, but not
  in a library's own `sil.conf`, which is only read once the library is
  already known

* A library is a folder containing `images` and `tags` folders
* The library is chosen in this order:
  1. `LIBRARY` set at the top of a manifest, for that manifest's URIs (see
     `REQ-06`)
  2. `LIBRARY` given on the command line
  3. The library containing a manifest, for that manifest's URIs. The
     manifest's folder and each of its parents are checked
  4. The library containing the current folder. The current folder and each
     of its parents are checked, so running SIL from eg `tags/Animal/Dog`
     finds the library
  5. `LIBRARY` set in `~/.sil.conf`
* A leading `~` is expanded to the home folder, including in `~/.sil.conf`
* If the chosen folder does not exist, or is empty, it is made into a new
  library: `images` and `tags` folders are created, and `sil.conf` is copied
  from `templates/sil.conf`
  * `sil LIBRARY=~/Pictures/sil` with no images creates a library and stops
* If the folder exists, is not empty, and is not a library, SIL halts rather
  than add its folders to it, and explains how to proceed
* If no library can be determined, SIL halts with instructions for specifying
  or creating one

## TAG

* ALIAS: `TAGS`

The tag parameter defines one or more tags within the library

* Can't be set in configuration files: tags are applied to individual images,
  not set for a whole library
* All tag folders are subdirectories of `tags`
* Tags are case-insensitive, but will be written in the file system in the
  first-observed case
  * `TAG=Bird` will search to see if any tags folder exists that matches,
    regardless of case. `Bird`, `bird`, `BiRD` etc - all are considered matches
  * If found, that folder will be used for further operations
  * If not, a new folder will be created using the case provided
* Each tag applied is reported as the library has it, after `REMAP`, `LINK` and
  the case of existing folders: with `LINK=Animal/Puppy -> Animal/Dog`,
  `TAG=animal/puppy` is reported as `Tagged: Animal/Dog`. Two tags given that
  end up as one are reported once. `UNTAG` reports the tags removed the same way
* Tags can be organized in subfolder hierarchies
  * These hierarchies are separated by either `/` or `:`
  * `Animal:Mammal:Dog` would then be found in `tags/Animal/Mammal/Dog`
* Multiple tags can be passed separated by commas. Repeating `TAG=` replaces
  the earlier value rather than adding to it
  * `TAG=Humor,Politics/Humor`
  * Whitespace around a comma is ignored; `TAG=Humor , Politics/Humor` is the
    same as above
* Tags may only contain letters, digits, space, `_` and `-` (`TAG-03`)
  * Letters are ASCII, plus the accented letters of Latin-1 (`é`, `Ñ`, `ü`
    etc). Other Unicode is not supported
  * Whitespace around each level is quietly removed, and within a level any
    run of whitespace (spaces, tabs) becomes one space: `TAG=Big  red  thing`
    is `Big red thing`. A tag folder made before this, with a run of spaces in
    its name, is still found by the squeezed tag rather than duplicated
  * Other characters are removed, with a warning: `Tag 'Fun!' renamed to 'Fun'`
  * A tag with a level left empty (eg `.`, `..` or `!!`) is ignored with a
    warning, so a tag can never reach outside the `tags` folder
* Reserved tags, ignored with a warning (in any case, and with anything below
  them):
  * `Date`, for automatic date tags (`TAG-02`)
  * `Untagged`, for images with no other tags (`TAG-03`). `TAG=Untagged` warns
    that to remove all tags from an image, use `UNTAG=*`. Other tags in the same
    value are still applied
  * `SILCOPY`, `SILMOVE`, `SILREMOVE`, `SILREFETCH` and `SILMAKEGIF`, which
    WebSIL offers as tags to queue SIL operations on images: copying or moving
    them to another library (`COPY`, `MOVE`), removing them (`REMOVE`),
    fetching them again (`REFETCH`), or exporting them as GIF (`MAKEGIF`). The
    warning says how to do it instead. Below another tag they are ordinary
    tags, eg `Misc/SilCopy`
* A new image given no tags is tagged `Untagged`; giving an image any tag
  removes its `Untagged` tag (`TAG-03`)
* `TAG=` (empty) clears an earlier `TAG` setting, eg partway through a
  manifest, so following images get no tags: tags they already have are kept,
  and only a new image becomes `Untagged`
* `@Field` fills a level, or part of one, from the image being tagged
  (`TAG-04`): `TAG=Sites/@DomainName` tags an image from
  `https://www.example.com/a.jpg` as `Sites/example_com`
  * The fields: `@BaseName`, the source's file name without its suffix;
    `@FolderName` (alias `@DirName`), the name of the folder holding a local
    file; and `@DomainName`, a URL's host with its dots as `_` (`TAG-06`).
    Names match in any case
  * `@FolderName` is that folder's name only, never the path above it. For an
    image already stored, it needs the full path SIL recorded when loading it,
    which stays out of git, so a clone of the library doesn't have it. The tag
    itself is shared as any other is
  * Fields mix with literal text: `TAG=Files/@DomainName - @BaseName`
  * `|` joins alternatives, the first with a value used:
    `@BaseName|@DomainName`. The last may be literal text, used when none has a
    value: `@BaseName|Unnamed`. Quote it on the command line, as the shell
    takes `|` for a pipe: `sil 'TAG=Files/@BaseName|Unnamed' cat.png`
  * A field the image lacks gives `Unknown <Field>`, eg `Unknown Domain Name`
    for a local file, with a note. Values are cleaned as tags are, with a note
    for a change; a `/` in a value never makes a new level
  * An unknown field (`@Producer`), or an `@` or `|` anywhere else (`Mr@Frog`,
    `Rock|Pop`), refuses that tag: the image is stored with its other tags, as
    a `BADTAGFIELD` failure, with the fields it does have listed in the error
    log
  * Fields are read from the stored image, so a manifest of hashes can tag
    images already in the library by their fields
* Tagging an image results in a symlink being placed in the relevant tag folder,
  pointing by relative path to the image in `images`
  * Given `TAG=Animal/Dog` to image `f1d2d2f924e986ac86fdf7b36c94bcdf32beec15.jpg`
  * Linked at: `tags/Animal/Dog/f1d2d2f924e986ac86fdf7b36c94bcdf32beec15.jpg`
  * Symlink target: `../../../images/f1/d2/f1d2d2f924e986ac86fdf7b36c94bcdf32beec15.jpg`
 
### UNTAG

* ALIAS: `UNTAGS`

Removes tags from images already in the library. Values are written as for
`TAG`

* Can't be set in configuration files, as for `TAG`
* The URI must identify a stored image without downloading: a hash, a URL
  recorded as a source, or a local file identical to a stored image (see
  `REQ-11`). Anything else is `NOTSTORED`, and nothing is added
  * `sil UNTAG=Humor https://example.com/funny.jpg`
* Only the named tag is removed; tags below it are kept. `UNTAG=Animal` leaves
  `Animal/Dog`
* `UNTAG=*` removes all of the image's tags, except its date tag. Quote it on
  the command line: `sil UNTAG='*' <uri>`
* A tag the image doesn't have is reported, and isn't a failure
* An image left with no tags is quietly tagged `Untagged` (`TAG-03`)
* `Date` and `Untagged` tags can't be removed (`TAG-02`, `TAG-03`); they are
  ignored with a warning
* `UNTAG=` (empty) clears an earlier `UNTAG` setting, so following URIs are
  added as normal
* `TAG` may be given too, to retag in one step: `sil TAG=New UNTAG=Old <uri>`.
  `UNTAG` is applied first, so `sil TAG=New UNTAG='*' <uri>` replaces every tag
  with `New`
* Tag folders left empty are removed

### NAME

* ALIAS: `RENAME`

Names one image, so that its links in tags are named for people rather than by
hash (`REQ-16`). The stored file in `images` keeps its hash name

* Can't be set in configuration files: a name is for one image, or one folder
* Applies to one image only, the next one given, or to every file of a folder
  given to `FILEFOLDER`, `IMAGEFOLDER` or `VIDEOFOLDER`
  ([Naming a folder's files](#naming-a-folders-files)):
  * On the command line, the first URI: `sil 'NAME=Duck in a Tuxedo' <uri>`.
    Quote a name with spaces, as for any value. With several URIs, the others
    are not named, with a warning. With folders, it is for those and no URI
  * In a manifest, the next image or folder line. `NAME` is not a setting that
    lasts, so is not restored at the end. A `NAME` with no image or folder after
    it (another `NAME`, a `COPY` or `MOVE` line, or the end of the manifest) is
    ignored with a warning. One waiting at a [PREVIEW](#preview) line is kept in
    the preview, where a folder's is repeated above each of its files
  * Inside a `COPY` or `MOVE` block, the next hash's copy, in place of the
    original's name. It doesn't end the block
* In a manifest, a line in double or single quotes is the same as `NAME`:

```text
NAME=Dog in wildflower field
d72ab5386
"Christmas in Norway"
4fc1466b2
'Duck in a Tuxedo'
https://example.com/duck.png
```

* The image may be given any way a URI can be: a URL, a local file, or a hash,
  or the first 6 or more characters of one (`REQ-03`)
* `NAME=` (empty), or `""`, removes the image's name
* Names given by hash on consecutive lines of a manifest are recorded together,
  before the next line that does something else, or when the run ends, even by
  `Ctrl-C`. So to name many images quickly, keep their lines together
* Names don't include a suffix; links add the stored file's, eg
  `tags/Animal/Duck in a Tuxedo.png`
* Names may contain letters (as in tags), digits, space and `_ - . , + = @ % ^`.
  Other characters are removed with a warning. Any whitespace (eg a tab) becomes
  a space, runs of spaces become one, and leading and trailing spaces are
  removed. See `REQ-16` for names refused
* A name can have at most 200 characters, an accented letter counting as two.
  SIL never cuts a longer one short: the image is loaded without it. In a
  manifest, eg `foo.txt`, it is listed at the top of `foo.txt.err`, ready to
  give again:

```text
NAME=<the title that was too long>
4fc1466b2a90c1d5e7f8a6b3c2d1e0f9a8b7c6d5
```

  Shorten each title there, then rename the file to end in `.txt` and run it.
  The titles of copies in another library (`COPY`, `MOVE`) are listed as
  comments, with that library's path

* Several images may share a name; their links are then numbered, eg
  `Duck~1.png` and `Duck~2.png`
* A name given with a hash, or for a newly added image, is applied as given.
  For an image already in the library found by URL or file, eg a `DUPE`, a
  different name replaces the one it has only if you agree. The load doesn't
  stop to ask: all such changes are reviewed together at its end (`REQ-23`):

```text
2 file name requests conflict with existing file names. Review each below to
approve (Y) or reject (N) each name update. (A) will approve all following updates.
  6f272217313d [Y/N/A]
  From: Big Dog
    To: Chonky Dog
```

  * Type `Y`, `N` or `A`, then Enter, for each. `Ctrl-C` or `Ctrl-D` stops: what
    you have answered stands, and the rest stay saved
  * Changes not yet answered are saved in the library, in
    `.tmp/namesToReview.tsv`, so an interrupted load, or one with no terminal,
    loses none. The next `sil` to use the library at a terminal asks them,
    whatever else it does; `sil` with only `LIBRARY` will do
  * With `HEADLESS`, the change is a failure instead, not saved for review
* Not applied to an image that is removed (`REMOVE`) or fails. A failed image's
  line in the retry file (`REQ-08`) has its `NAME` before it

### REMOVE

* Default: off
* Flag parameter

Removes images from the library. The URI must identify a stored image, as for
`UNTAG`; anything else is `NOTSTORED`

* `sil REMOVE <hash>` (the full 40 character hash), or
  `sil REMOVE https://example.com/funny.jpg`
* Removes the stored file, every tag link to it (including its date tag), and
  its lines in the fingerprint index and sources file. Reported as `REMOVED`
* Its sources are forgotten: adding the same URL later adds the image again. To
  keep them, give them to another image with `SOURCESTO`
* Can't be set in configuration files. In a manifest it applies, like any
  parameter, to every URI after it until set off with `REMOVE=off`
* `TAG` and `UNTAG` are not applied to removed images
* A library under git keeps the removed image in its history (`REQ-10`)

### SOURCESTO

* Default: none
* Used only with `REMOVE`

Gives the sources of each image removed to another stored image. Use it when
removing duplicates of an image you are keeping: a manifest that lists their URLs
can then be run again without downloading and storing them again

* The value is the hash of the image to keep, or its first 6 or more characters,
  eg `sil REMOVE SOURCESTO=106b9886c90 f1d2d2f924e9`. In a manifest:

  ```
  REMOVE
  SOURCESTO=106b9886c90ae1b5f2a0d5d0e7c9b1a2f3e4d5c6
  f1d2d2f924e986ac86fdf7b36c94bcdf32beec15
  SOURCESTO=
  REMOVE=off
  ```
* If it doesn't name exactly one stored image, or names the image being removed,
  nothing is removed and the image is reported as `NOTREMOVED`
* Both URLs and the full paths of local files are given. They count as older than
  the kept image's own sources, so `REFETCH` still offers its own first
* Only URLs are recognized without looking at the file. A local file is always
  compared by its picture, so one that differs enough, such as a crop, is stored
  as new if loaded again
* Tags, names and the date tag aren't given: use `TAG` and `NAME` on the kept image
* Can't be set in configuration files. In a manifest it applies to every image
  removed after it, until changed, or cleared with `SOURCESTO=`
* It has no effect without `REMOVE`, or on images in a `MOVE` block

### LINK

The LINK parameter will set a symlink in the tag structure. This is designed to
effectively allow "alias tags" that will share a common folder of image symlinks

* Can't be set in configuration files: it is a one-time action on the tag
  folders rather than a setting
* Carried out once: on the command line, before any URIs; in a manifest, at its
  line (`REQ-06`). Only one `LINK` can be given on a command line; a manifest
  may have several
* The format of the value is `SOURCE -> TARGET`, one tag each, written as for
  `TAG` (case-insensitive, `/` or `:` between levels)
  * `LINK=Politics -> Meme/Politics` will create symlink at `tags/Politics` that
    points to `tags/Meme/Politics`
  * The target is created if needed
* A WebSIL filter on a tag holding an alias matches the alias's target too
  (`WEB-19`): with `LINK=Pet/Dog -> Animal/Dog`, a filter on `Pet` finds the
  images tagged `Animal/Dog`
* If a folder already exists at SOURCE:
  * If no files are in the folder, the folder is removed and the symlink is created
  * If files exist, the user is warned "Source tag '$SOURCE' has images present
    - move images to '$TARGET' and replace with symlink? [Y/N]", with the number
    of images
    * The question is asked at the terminal, and SIL waits for an answer, even
      within a manifest. With no terminal, SIL halts and nothing is changed
    * If `N`, halt and inform user that no operation occurred. In a manifest,
      the logs are written first, with the results so far (`REQ-08`)
    * If `Y`, relocate symlinks in SOURCE to TARGET, keeping subfolders (eg
      `Politics/Local` to `Meme/Politics/Local`), remove now-empty source
      folder, and create new symlink from SOURCE to TARGET
* If SOURCE is already a link, it is pointed at the new TARGET; if it already
  points there, nothing changes
* Refused, with a warning: a SOURCE inside its TARGET or the reverse (the link
  would loop), and a SOURCE or TARGET in the reserved `Date` or `Untagged`
  tags
* A remapped TARGET (`REMAP`) is followed. A remapped SOURCE is refused, as the
  next run would remove the link
* "See also" links (`SEEALSO`) in SOURCE move with it to TARGET, without asking
* `!` before TARGET removes the alias: `LINK='Politics -> !Meme/Politics'`.
  Nothing moves, as the files were always in TARGET. SOURCE's folder is removed
  if that leaves it empty. If SOURCE isn't an alias of TARGET, a note says so
  and nothing changes

### SEEALSO

Puts a "see also" link in one tag's folder, pointing to another tag: a way to
find a related tag that isn't below it. Where `LINK` makes two names for one
tag, `SEEALSO` only points the way, so the tags stay apart

* Can't be set in configuration files, and carried out once, as for `LINK`.
  Only one `SEEALSO` can be given on a command line; a manifest may have several
* The format of the value is `SOURCE -> TARGET`, as for `LINK`
  * `SEEALSO=GIF/Meme/Happy -> GIF/Meme/Sad` creates the symlink
    `tags/GIF/Meme/Happy/See also - Sad`, pointing to `../Sad`
  * It is one way: `SEEALSO=GIF/Meme/Sad -> GIF/Meme/Happy` adds the link back.
    Links may form loops
  * Both tags are created if needed, and `REMAP`s followed on either side
  * If SOURCE already has a link of that name to another tag, the link is named
    by TARGET's whole path, eg `See also - Toy - Dog`
  * Giving it again changes nothing
* `!` before TARGET removes the link: `SEEALSO=GIF/Meme/Happy -> !GIF/Meme/Sad`.
  SOURCE is then removed if that leaves it empty
* A "see also" link isn't a tag and holds no images:
  * Images aren't counted through it, and WebSIL filters don't follow it
    (`WEB-19`). WebSIL's tag tree shows it, first among its tag's entries
    (`WEB-21`)
  * It keeps no folder from being removed. A tag folder holding only "see also"
    links is empty, so is removed with them when it would be (eg by `UNTAG`).
    When a tag folder is removed, the links to it go too
  * When `REMAP` or `TAGRENAME` moves TARGET, the link follows it, renamed for
    its new name. A link given a name of its own (`TAGRENAME`) keeps it
* `TAGRENAME` gives a link a name of its own:
  `TAGRENAME='Reaction/Confused/See also - Concerned -> Worried'`
* Refused, with a warning: SOURCE and TARGET the same tag, and a SOURCE or
  TARGET in the reserved tags (`Date`, `Untagged` and the operation tags)
* As tags must not be mistaken for these links, no tag name may start with
  `See also - `
* `CHECK` reports a link to a tag that is gone (eg removed by hand), and
  `REBUILD` removes it

### REMAP

* ALIAS: `MAPTAG`, `TAGMAP`, `MAP`

Quietly changes one tag into another. Where `LINK` keeps the source tag as an
alias, `REMAP` makes it disappear. Use it for common misspellings, or to enforce
a controlled vocabulary

* `REMAP='Dog -> Animal/Canine'` means any later `TAG=Dog` is applied as
  `Animal/Canine`. Nothing is said about the change beyond the tag reported
* The format of the value is `SOURCE -> TARGET`, one tag each, written as for
  `TAG` (case-insensitive, `/` or `:` between levels)
* Can't be set in configuration files: it is a one-time action, recorded in the
  library's remap file. Carried out once: on the command line, before any URIs;
  in a manifest, at its line (`REQ-06`). Only one `REMAP` can be given on a
  command line; a manifest may have several
* Giving a SOURCE that already has a remap replaces it
* If a folder exists at SOURCE, it is removed:
  * Its files are moved to TARGET, keeping subfolders (eg `Dog/Puppy` to
    `Animal/Canine/Puppy`), and an info message gives the count of files moved
  * If it is a `LINK` alias, only the link is removed: the images belong to the
    tag it points to
  * A `LINK` pointing to it is pointed at TARGET instead
* A remap applies to:
  * `TAG` and `UNTAG`, so `UNTAG=Dog` removes `Animal/Canine`
  * Tags below SOURCE: `TAG=Dog/Puppy` is applied as `Animal/Canine/Puppy`. If
    `Dog/Puppy` has its own remap, that one is used
  * Remaps of the TARGET too: `A -> B` and `B -> C` make `A` into `C`
* Refused, with a warning: a TARGET that is SOURCE or inside it, a remap that
  would loop through others, and a SOURCE or TARGET in the reserved `Date` or
  `Untagged` tags

#### RemappedTags.txt

Remaps are kept in `<LIBRARY>/RemappedTags.txt`, created by the first `REMAP`.
It is meant to be edited directly, and has the same syntax as the parameter, one
remap per line. Blank lines and lines starting with `#` are ignored:

```text
# Controlled vocabulary for animals
Dog -> Animal/Canine
Kitty -> Animal/Feline
```

SIL reads the file each time it runs, and treats it as the truth:

* A line added by hand acts as a `REMAP` would: a folder at its SOURCE is cleared
  out, and the count of files moved is reported
* A line removed stops that remap. Files already moved stay where they are
* A line with a problem, or a remap that loops, is warned about each run and
  ignored. SIL doesn't change the line, so it can be corrected
* If a SOURCE is listed twice with different targets, the last line wins, with a
  warning. New libraries have git merge this file by keeping both sides' lines
  (`REQ-10`), which can cause this
* `REMAP` itself only appends or replaces its own line; comments and the rest of
  the file are kept

### TAGRENAME

* ALIAS: `RENAMETAG`

Renames a tag once. Where `REMAP` is remembered, so that the source tag keeps
being changed into the target, `TAGRENAME` is done and forgotten: the source
can be used as a tag again afterwards. Use it for one-off fixes, such as a
misspelling: `TAGRENAME='Animal/Mose -> Animal/Moose'`

* Can't be set in configuration files, and carried out once, as for `REMAP`.
  Only one `TAGRENAME` can be given on a command line; a manifest may have
  several. On the command line it is done after `REMAP` and before `LINK` and
  `SEEALSO`
* The format of the value is `SOURCE -> TARGET`, as for `REMAP`
* Nothing is written to `RemappedTags.txt`, and it isn't reported by `CHECK` or
  logged in a manifest's error log
* If SOURCE doesn't exist, a note says so and nothing changes
* What happens depends on what SOURCE is:
  * A tag: exactly what `REMAP` does to its folder. Its files move to TARGET,
    keeping subfolders, merged with any already there; TARGET is created if
    needed; links to SOURCE, and to tags below it, are pointed at TARGET; and
    the SOURCE folder is removed. A remapped TARGET is followed
  * A `LINK` alias: the link itself moves to TARGET's path, still pointing to
    the same tag. Nothing else moves.
    `TAGRENAME='Science/Meme -> Science/Memes'` with `Science/Meme` a link to
    `Meme/Science` gives a link `Science/Memes` to `Meme/Science`
  * A "see also" link (`SEEALSO`), given by its path: TARGET is its new name,
    after the `See also - ` prefix, and the link stays in its folder, pointing
    where it did. `TAGRENAME='Reaction/Confused/See also - Concerned -> Worried'`
    gives `Reaction/Confused/See also - Worried`. TARGET may also be given with
    the prefix, or as the whole new path
    * The name is kept when the tag it points to is renamed or remapped. Only a
      link with the automatic name (the tag's last level, or its whole path
      joined by ` - `) is renamed with its tag
    * Renaming it back to the automatic name makes it automatic again
* Refused, with a warning: a TARGET inside SOURCE (including through a `LINK`), a SOURCE or TARGET in the reserved tags, and, for an alias
  or a "see also" link, a TARGET already there (a tag, alias or link). A "see
  also" link can't be moved to another tag this way: remove it and add it there
  with `SEEALSO`
* Case: tags are matched case-insensitively, and a tag folder keeps the case it
  was first made with
  * A TARGET that differs from SOURCE only in case, eg
    `TAGRENAME='computer/parts/cpu -> Computer/Parts/CPU'`, moves nothing: the
    folders and aliases on the path are given the case of TARGET, and links to
    them are remade. A note says so. This changes how every tag below a renamed
    level is shown, eg `computer/Monitor` becomes `Computer/Monitor`
  * Any other TARGET keeps the case of the folders it shares with existing
    tags, and makes the rest in the case given:
    `TAGRENAME='computer/parts/cpu -> Computer/Parts/GPU'` gives
    `computer/parts/GPU`. Rename its case afterwards if wanted
  * For a "see also" link, the new name is used as given

### CLEANTREE

* Default: off
* Flag parameter
* Can't be set in a manifest, as it applies to the whole library's tags. Set
  it in the library's `sil.conf`, `~/.sil.conf` or on the command line

Removes a parent tag from images that also have a tag below it, as the child
tag already says more. An image tagged `Animal` and `Animal/Dog` keeps only
`Animal/Dog`; it is still found by `Animal` in WebSIL, which matches the tags
below a tag

* Turned on in a library where it was off (or never set), the whole tag tree is
  cleaned at the start of the run, reporting the number of tags removed:
  `CLEANTREE: removed 12 redundant parent tags from 9 images`
* While it is on, each image given a tag (`TAG`, a WebSIL manifest, `COPY`) is
  cleaned straight after, reported as eg
  `Removed parent tag (CLEANTREE): Animal`. This includes giving an image the
  parent of a tag it has: `TAG=Animal` on an image tagged `Animal/Dog` adds,
  then removes, `Animal`
* `REMAP`, `TAGRENAME` and `LINK` merge tags in bulk, so may leave an image with both; the
  whole tree is cleaned again after them
* Turning it off changes nothing. Removing a child tag later (`UNTAG`) doesn't
  bring the parent back; tag the image with it again if wanted
* The date and `Untagged` tags are never touched. `LINK` aliases aren't
  followed: a tag is judged at its real folder. With `LINK=Pet/Dog -> Animal/Dog`,
  an image may keep `Pet` beside `Animal/Dog`, but loses `Animal`
* Whether the tree has been cleaned is kept in `<LIBRARY>/.tmp/cleantree`,
  removed by any run with `CLEANTREE` off. If it is lost, the tree is just
  checked again

### AUTOTAG

* Default: empty
* Tags, as for `TAG`, with `@Field`s

Tags given to every file when it is first stored or `REFETCHED` (`TAG-07`),
filled from its fields, so a library files its images without a `TAG` on each load:
`AUTOTAG=Sites/@DomainName|Local`

* Applied to a newly stored file (`ADDED` or `SHRINK`), alongside any
  `TAG`, and to a copy newly stored by `COPY` or `MOVE`, from the target's
  settings
* Applied by `REFETCH` too, beside the tags the file has, even if its data
  didn't change. None are removed, but an automatic tag you had removed comes
  back
* Not to a `DUPE`, or a hash without `REFETCH`: to tag files already stored,
  use the same value as a `TAG` with their hashes
* `IMAGEAUTOTAG` (images and videos) or `AUDIOAUTOTAG` (audio) is used in its
  place when it has a value. With the defaults, images and videos get nothing,
  and audio is filed by `AUDIOAUTOTAG`'s default
* Can be set anywhere, including `sil.conf`, as it is a rule for the library.
  `AUTOTAG=` clears it
* A field that doesn't apply to a kind of file leaves that tag out quietly
* A value that would be refused for every file (an unknown field, `@` or `|`
  out of place, a reserved tag such as `Date`) stops SIL where it is set,
  naming the setting and where it was found. Literal text the tag rules change
  (`Fun!` to `Fun`) is warned about once
* A file given automatic tags isn't `Untagged`

### IMAGEAUTOTAG

* Default: empty
* As `AUTOTAG`, for images and videos, used in its place when it has a value

### AUDIOAUTOTAG

* Default:
  `Audio/@Artist/@Album,Audio/Year/@OriginalYear|@PublishedYear|Unknown Year,Source/@Source`
* As `AUTOTAG`, for audio files, used in its place when it has a value

The default files each song by artist and album, by year, and by where the
file came from, eg `Audio/Pat Benatar/Get Nervous`, `Audio/Year/1982` and
`Source/Amazon` (`Source/Unknown Source` when no store is recognized). The
audio fields are `@Artist`, `@AlbumArtist`, `@Album`, `@Disc`, `@Track`,
`@Title`, `@Genre`, `@Composer`, `@PublishedYear`, `@OriginalYear` and
`@Source` (`TAG-05`)

* `AUDIOAUTOTAG=` clears the default, handing audio back to `AUTOTAG`. A
  retry file written after that keeps `AUDIOAUTOTAG=`, so the retry doesn't
  restore the default

### AUTOTITLE

* Default: empty
* A name, as for `NAME`, with `@Field`s

The name given to every file when it is first stored without a `NAME`, or
`REFETCHED` when it has no name (`REQ-17`), filled from its fields: `AUTOTITLE=@BaseName` names an image after
its file

* Applied to a newly stored file (`ADDED` or `SHRINK`), to a copy
  newly stored by `COPY` or `MOVE` whose original has no name, and by `REFETCH`
  to a file with no name. It never replaces a name. A `NAME` given
  for the file is used instead
* `IMAGEAUTOTITLE` (images and videos) or `AUDIOAUTOTITLE` (audio) is used in
  its place when it has a value
* One name, not a list: `,` is part of it. `@BaseName|Untitled, live` is the
  base name, or else `Untitled, live`
* The filled name is cleaned as a `NAME` is, with a note for a change. One a
  `NAME` would refuse (eg `CON`, or 40 hex characters) leaves the file unnamed,
  with a note. Names shared by several files are numbered, as for `NAME`
* One over 200 characters also leaves the file unnamed. In a manifest, it is
  listed in the `.err` file to be shortened, as for [NAME](#name)
* Can be set anywhere, including `sil.conf`. `AUTOTITLE=` clears it
* A value refused for every file (an unknown field, `@` or `|` out of place,
  or literal text alone that a `NAME` would refuse) stops SIL where it is set

### IMAGEAUTOTITLE

* Default: empty
* As `AUTOTITLE`, for images and videos, used in its place when it has a value

### AUDIOAUTOTITLE

* Default: `@Title|@BaseName`
* As `AUTOTITLE`, for audio files, used in its place when it has a value

The default names a song by its title tag, or else by its file name
(`AUD-03`). `AUDIOAUTOTITLE=` clears it, handing audio back to `AUTOTITLE`

### CLEANUNDERSCORE

* Default: off
* Flag parameter

Read underscores as spaces in names SIL takes from file names, folders and URLs

* On: `@BaseName` and `@FolderName` (`TAG-06`), wherever they are used, have `_`
  replaced by a space before they are cleaned. `Pat_Benatar_-_Shadows.png` gives
  `Pat Benatar - Shadows`
* Underscores typed in `TAG`, `NAME` and other values, and those in a file's
  metadata, are always kept

## MAXEDGE

* Default: `0` (off)
* Pixels parameter

The most pixels a still image may have along its longest edge, width or height.
An image with more is scaled down until its longest edge is `MAXEDGE`, keeping
its proportions (see `REQ-07`). `MAXEDGE=1920` stores a 4000x3000 photo as
1920x1440

* This is a number of pixels, not a file size: `MAXEDGE=500kb` is refused. To
  limit file size, use `SHRINK`, alone or together with `MAXEDGE`
* An image within the limit is not changed, and never enlarged
* The limit is strict: an image over it is resized however little file size that
  saves. `SHRINKTRIGGER` and `SHRINKMINSAVE` have no say
* The image keeps its format and any transparency. A JPEG is encoded at the
  quality estimated for the original. A still AVIF with transparency becomes a
  PNG, as SIL can't write one
* With `SHRINK` too, the image is resized first, and `SHRINKTRIGGER` and
  `SHRINKMINSAVE` are then measured from the resized image's file size
* The resized image must stay close to the original scaled to match
  (`SHRINKMINPSNR`), or it is not added (`SHRINKFAIL`)
* Reported as `SHRINK`, eg
  `resized 4000x3000 -> 1920x1440, 5.1 MB -> 1.3 MB (PSNR 44.2 dB)`
* Applies only as an image is brought into a library: added, copied or moved in
  (`COPY`, `MOVE`), or fetched again. Setting it changes nothing already
  stored. To bring stored images under the limit, `REFETCH` their hashes:
  `sil MAXEDGE=1920 REFETCH a334a2fde712`
* Also applies to album covers (`ALBUMFOLDER`), and to the cover art in
  WebSIL's cache
* Animations and videos are not affected; see `MAXVIDEDGE`
* Requires ImageMagick, and ffmpeg for still AVIF images. If one is missing, SIL
  halts with the command to install it

## SHRINK

* Default: `0` (off)
* Size parameter

Target file size for ingested images. Images whose files are large enough are
re-encoded as JPEG to approximately this file size (see `REQ-07`). To limit
width and height, in pixels, use `MAXEDGE`

* File sizes are case-insensitive and 1024-based. A bare number is kilobytes
  * `500`, `500k`, `500kb` and `500KB` are all 500 KB
  * `2mb`, `2M`, `1.5mb`, `1g`, `800b` are also accepted
* `SHRINK=0` turns shrinking off, eg to override a `SHRINK` set in a
  configuration file
* Applies to still images only. Animations are shrunk by `SHRINKVID`
* Requires ImageMagick. If it is missing, SIL halts with the command to install
  it

### SHRINKTRIGGER

* Default: `2`
* Number parameter (positive, decimals allowed)

How large an image's file must be, as a multiple of `SHRINK`, before shrinking
is attempted

* With `SHRINK=100kb` and `SHRINKTRIGGER=2`, only images of 200 KB or more are
  shrunk
* Avoids re-encoding images that are already near the target, which would cost
  quality for little saving

### SHRINKMINSAVE

* Default: `25%`
* Percent parameter

The minimum saving in file size a shrunk image must achieve to be kept.
Otherwise the original is kept

* An 800 KB original shrunk to 600 KB saved 25%; with `SHRINKMINSAVE=30` the
  original would be kept
* Applies to both `SHRINK` and `SHRINKVID`

### SHRINKMINQUAL

* Default: `40`
* Percent parameter, used as a JPEG quality (`0`-`100`)

The lowest JPEG quality `SHRINK` may use. The resolution of a shrunk image is
kept unless meeting `SHRINK` would need a lower quality than this; then the
image is scaled down until `SHRINK` can be met at this quality or better

* Large, detailed or grainy photos can otherwise be forced to a very low
  quality, eg a grainy 20 MP photo shrunk to 500 KB fell to quality 5, with
  heavy blocking in smooth areas such as sky. With `SHRINKMINQUAL=40` it was
  stored at 1570x2093, quality 48
* `0` never reduces resolution
* The outcome notes any resize, eg `resized 3888x5184 -> 1570x2093 (quality 48)`
* Each step down is estimated from the file size at this quality, so the final
  quality is usually somewhat above it
* Does not apply to `SHRINKVID`

### SHRINKMINPSNR

* Default: `30`
* Decibels parameter

A safety check on shrunk still images: how close the shrunk copy must stay to
the original. If it falls short, the image is not added (`SHRINKFAIL`), so a
broken conversion never replaces a good original

The check uses PSNR (peak signal-to-noise ratio), a standard measure of how
much a copy differs, pixel by pixel, from its original. It is given in decibels
(dB), where **higher means closer**:

| PSNR     | What it usually looks like                                       |
| -------- | ---------------------------------------------------------------- |
| 40+ dB   | No visible difference                                            |
| 30-40 dB | Good; differences only seen by comparing closely, side by side   |
| 20-30 dB | Visible loss: blocky skies, smeared fine detail or color         |
| Under 20 | Badly damaged                                                    |

The scale is logarithmic: each 10 dB less means ten times as much
error (measured as the average squared difference per pixel)

* In testing, shrunk photos and artwork scored 31-50 dB, even when shrunk to a
  small `SHRINK` at `SHRINKMINQUAL`. `30` lets all of these through, while still
  rejecting a conversion that has visibly gone wrong
* Raise it (eg `35`) to be stricter; lower it if images you are happy with are
  rejected. `0` turns the check off
* The outcome line shows the score of each shrunk image, eg
  `827.9 KB -> 114.5 KB (saved 86%, PSNR 40.0 dB)`, which helps when choosing a
  value
* A shrunk image of lower resolution (`SHRINKMINQUAL`) is compared with the
  original scaled to its dimensions, as the resize is intended. With `FLATTEN`,
  it is compared with the flattened image
* Animations use `SHRINKVIDPSNR`

### FLATTEN

* Default: off
* Flag parameter

Allows images with transparency to be shrunk, by placing them on a white
background before conversion to JPEG

* Only applies when an image is being shrunk (see `SHRINK`). With `SHRINK` off,
  or an image's file under the trigger size, `FLATTEN` does nothing
* Without `FLATTEN`, images with transparency are never shrunk
* The shrunk image is checked (`SHRINKMINPSNR`) against the flattened image
  rather than the transparent original, since flattening is an intended change
* Does not apply to animations: `SHRINKVID` always places them on white

### MAXVIDEDGE

* Default: `0` (off)
* Pixels parameter

As `MAXEDGE`, for animations and videos: the most pixels one may have along its
longest edge, width or height. One with more is scaled down, keeping its
proportions (see `REQ-07`). `MAXVIDEDGE=1280` stores a 3840x2160 video as
1280x720

* This is a number of pixels, not a file size. The limit is strict:
  `SHRINKMINSAVE` has no say. A file within it is not changed, and never
  enlarged
* With `SHRINKVID` on, the file is scaled as it is converted to AVIF
* With `SHRINKVID` off, a video keeps its container, and its sound is copied
  unchanged. MP4 and MOV are encoded as H.264, or as HEVC if they have more
  than 8 bits per color, as HDR has; WebM as VP9
* Dimensions are rounded to even numbers, never over the limit, as video
  encoding needs
* Kept as they are, with the outcome saying that they are over the limit:
  * Animated GIF and WebP, unless `SHRINKVID` converts them
  * Animated AVIF, which is never encoded again
  * MOV with transparency, unless `SHRINKVID` converts it
  * Dolby Vision video with no standard picture beneath it (eg profile 5)
* Other Dolby Vision video is resized, but loses the Dolby Vision layer, with a
  note
* The resized video must stay close to the original scaled to match
  (`SHRINKVIDPSNR`), or it is not added (`SHRINKFAIL`)
* Reported as `SHRINK`, eg `resized 1920x1080 -> 1280x720, 48.0 MB -> 21.3 MB
  (PSNR 41.0 dB)`
* Applies only as a file is brought into a library, as `MAXEDGE` does. To bring
  stored videos under the limit, `REFETCH` their hashes:
  `sil MAXVIDEDGE=1280 REFETCH a334a2fde712`
* Encoding favors quality over speed, so a long video can take many minutes
* Requires ImageMagick and ffmpeg. If one is missing, SIL halts with the command
  to install it

## SHRINKVID

* Default: `OFF`
* Level parameter: `HIGH` (alias `HI`, `H`), `MEDIUM` (`MED`, `M`), `LOW`
  (`LO`, `L`), or `OFF` (`0`, `NO`, `FALSE`). Any case

Shrinks animated GIF and WebP images, and videos (MP4, WebM, MOV), by
re-encoding them as animated AVIF (AV1), an open, royalty-free format (see
`REQ-07`)

* The level sets the AV1 quality (ffmpeg libaom `-crf`; lower is better).
  Measured on seven sample animations from 19 KB to 100 MB, the AVIF was:

  | Level    | crf | File size, as % of the original GIF |
  | -------- | --- | ----------------------------------- |
  | `HIGH`   | 20  | 4-60%                               |
  | `MEDIUM` | 30  | 2-45%                               |
  | `LOW`    | 40  | 1-30%                               |

  Even `LOW` kept very good fidelity to the original
* Independent of `SHRINK`: either may be set without the other. `SHRINKTRIGGER`
  does not apply, as there is no target file size; `SHRINKMINSAVE` does, unless
  the file is over `MAXVIDEDGE`, and so scaled down too
* HDR and 10-bit videos become 10-bit AVIFs, and keep their color labels. Dolby
  Vision is lost, with a note, keeping the standard picture beneath it; a video
  with none (eg profile 5) is left unchanged, with a warning
* Transparency is lost: frames are placed on a white background, with a warning
* Sound is lost, as animated AVIF has none, with a warning. The AVIF loops
  like a GIF
* Animations already in other formats (eg AVIF) are left unchanged
* Requires ffmpeg and ImageMagick. If either is missing, SIL halts with the
  command to install it
* Animated AVIF plays in current browsers (Chrome, Edge, Firefox, Safari 16.4+).
  Some desktop image viewers show only its first frame
* Each AVIF is checked against its original before it is kept (`SHRINKVIDPSNR`)

### SHRINKVIDPSNR

* Default: `18`
* Decibels parameter

The safety check `SHRINKMINPSNR` makes for still images, for animations and
videos shrunk by `SHRINKVID` or resized to `MAXVIDEDGE`: how close the copy must
stay to the original, scaled to match, as PSNR in decibels (see `SHRINKMINPSNR` for what the numbers mean). If it falls
short, the animation is not added (`SHRINKFAIL`)

* Lower than for stills, because AV1 smooths away GIF dithering and film grain.
  The result looks clean, often cleaner, but PSNR counts every smoothed dot as
  error. In testing:

  | Animation                             | `HIGH` | `MEDIUM` | `LOW` |
  | ------------------------------------- | ------ | -------- | ----- |
  | Dithered GIF                          | 31 dB  | 30 dB    | 28 dB |
  | Grainy GIF                            | 22 dB  | 21 dB    | 19 dB |
  | Pixel art whose colors AV1 smeared    | -      | 13 dB    | 13 dB |

  `18` passes all of the clean-looking results and rejects the damaged one
* One frame is compared: the one on screen halfway through
* `0` turns the check off

## MAKEGIF

* ALIAS: `SILMAKEGIF`, `EXPORTGIF`, `GIFEXPORT`
* Default: none
* Value parameter: an image's hash, or its first characters
* Can't be set in configuration files: it is a one-time action on one image

Exports a stored image as an animated GIF, in the `GIFFOLDER` folder (see
`REQ-15`). SIL stores animations as AVIF (`SHRINKVID`), and keeps videos as
MP4, WebM or MOV, which many tools, chat apps and frameworks can't show. GIF
plays almost everywhere, so an export gives those tools a copy they can use.
Exports are meant to be used and then discarded: they are not part of the
library, and the library is not changed

* `MAKEGIF=106b9886c90` exports the image whose hash starts `106b9886c90`. A
  full hash works too. Any case
  * If no image matches, or several do, nothing is exported and SIL reports
    the problem (listing up to 10 matches), and exits with status 1
  * Audio is refused the same way, as there is nothing to show
* Carried out once: on the command line, before any URIs; in a manifest, at
  its line (`REQ-06`). Only one `MAKEGIF` can be given on a command line; a
  manifest may have several, eg one per image
* The GIF is named as the image's tag links are (`NAME`, `REQ-16`): by its
  name, eg `gifexport/Duck in a Tuxedo.gif`, numbered if the name is shared
  (`Duck~2.gif`), or by its full hash if it has none, eg
  `gifexport/106b9886c901a515505b1ede4cc08c91c2ab3ff8.gif`. An earlier export
  of the same file name is replaced
  * An export made before the image was named or renamed keeps its old file
    name, and isn't removed. Numbers can move as images are named, so the
    report gives a named export's hash
  * Names, unlike hashes, may be the same in two libraries, so libraries
    sharing one `GIFFOLDER` may replace each other's exports
* A GIF is copied as it is. Anything else, animated AVIF, MP4, WebM or MOV,
  is converted with ffmpeg; WebP, which ffmpeg can't decode when animated,
  with ImageMagick. A still image becomes a one-frame GIF
  * ffmpeg chooses one palette of 256 colors from every frame, and dithers
    colors outside it. ImageMagick chooses a palette for each frame
  * Frame times are kept, except that frames shorter than 0.02 seconds (eg a
    60 fps video) are merged to 50 per second, as browsers slow a GIF frame
    shorter than that to 0.1 seconds
  * Transparency is kept, as fully on or off. Sound is dropped, with a note
  * The GIF loops forever
* SIL reports where the GIF was written, and its file size against the source's:

  ```text
    [MAKEGIF] gifexport/106b9886c901a515505b1ede4cc08c91c2ab3ff8.gif (8.7x the file size of AVIF)
      Fingerprint: 96.9% similar to its source (8 of 256 bits differ)
    [MAKEGIF] gifexport/Duck in a Tuxedo.gif (4fc1466b2a07; 6.2x the file size of AVIF)
  ```

* The GIF's fingerprint is compared with its source's (`REQ-05`), and the bits
  that differ are reported. A GIF less similar than `THRESHOLD` is reported
  with a warning, but kept: exports are short-lived, and the GIF may still be
  good enough for its purpose. Copies of a GIF are not compared
* Expect large GIF files: often 5-50 times the file size of an AVIF, as GIF
  compresses video poorly
* WebSIL offers the reserved tag `SILMAKEGIF` to queue exports, written to its
  manifest as one `MAKEGIF=<hash>` line per image
* Requires ffmpeg, ImageMagick and findimagedupes. If ffmpeg is missing, SIL
  halts with the command to install it

### GIFFOLDER

* Default: `gifexport`
* Value parameter: a folder

The folder `MAKEGIF` writes GIFs to, created if needed

* A relative path is inside the library, whatever the current folder or the
  manifest's folder. It is added to the library's `.gitignore` the first time
  it is used, so exports are never shared through git (`REQ-10`). New
  libraries already ignore `gifexport/`
* An absolute path, or one starting `~/`, is used as is, eg to put exports
  somewhere a chat app's file picker opens

## ALBUMFOLDER

* ALIAS: `CDFOLDER`
* Default: none
* Value parameter: a local folder
* Can't be set in configuration files: it is a one-time action on one folder

Loads the folder of one ripped CD (`AUD-04`): each track is loaded as a local
file, given the folder's cover as art if it has none, and marked as a CD rip,
so it is filed under `Source/CD` and kept out of git (`REQ-10`). The folder
must hold the tracks and no image, or one cover named `front`, `cover`,
`folder`, `album`, `AlbumArt*` or the album's name; disc folders (`CD1/`,
`Disc 2/`) may each hold their own. Anything else is refused as `NOTALBUM`,
with guidance

* `sil 'ALBUMFOLDER=~/Rips/Pat Benatar - Get Nervous/'`
* `sil TAG=Driving 'ALBUMFOLDER=~/Rips/Get Nervous/'` tags every track
* `sil REFETCH 'ALBUMFOLDER=~/Rips/Get Nervous/'` loads it again, for tracks
  stored before without the CD mark or cover, eg as ordinary files:
  * Each stored track that records the file's full path is replaced by a copy
    with the CD mark, so it is filed under `Source/CD` and kept out of git. A
    track whose media tag says something else, eg `Vinyl`, keeps that, with a
    warning
  * It is given the folder's cover only if neither the file nor the stored
    track has art
  * If the path isn't recorded, the track is a `DUPE`, and its path is recorded:
    run it once more to replace it
* Without `REFETCH`, a track already stored is a `DUPE` and left as it is, with
  a warning if it has no CD mark
* `NAME` can't be used with it
* On the command line, one per run, loaded before any URIs; in a manifest, at
  its line, as many as needed
* The art and mark are written by tools that keep every other tag, installed
  for the formats the folder holds: `mid3v2` for MP3
  (`sudo apt install python3-mutagen`; it saves ID3v2.4), `metaflac` for FLAC
  (`flac`), `vorbiscomment` for Ogg Vorbis (`vorbis-tools`), `opustags` for
  Opus (`opustags`). WebM is written by ffmpeg

### ALBUMART

* ALIAS: `COVERART`
* Default: none
* Value parameter: a JPEG or PNG image
* Can't be set in configuration files: it is for one album

The cover for the next `ALBUMFOLDER` only, in place of the folder's own
images, eg for a cover named `scan01.jpg`, or one beside other scans. A
relative path is inside the album folder (`ALBUMART=Scans/front.jpg`); an
absolute path, or one starting `~/`, is used as is. Cleared once used

## FILEFOLDER

* Default: none
* Value parameter: a local folder
* Can't be set in configuration files: it is a one-time action on one folder

Loads every supported file in a folder and the folders below it (`REQ-18`),
each as if its path had been given: images, animations, videos and audio

* `sil 'FILEFOLDER=~/Pictures'`
* `sil TAG=Wallpaper SHRINK=500kb 'FILEFOLDER=~/Pictures/Sunsets'` applies the
  settings to every file
* A relative path is relative to the current folder, or in a manifest to the
  manifest's folder
* On the command line, one per run, loaded before any URIs; in a manifest, at
  its line, as many as needed. One each of `IMAGEFOLDER` and `VIDEOFOLDER` may be
  given with it
* Files are loaded in path order, `2` before `10`, and are only read, never
  changed or moved
* Skipped: hidden files and folders, links to folders, and SIL libraries. Links
  to files are loaded. Files that aren't media, or are in a format SIL doesn't
  support, are ignored, with one note counting them by suffix. A `.txt` file is
  never run as a manifest
* A damaged or unreadable file is reported, and the load goes on. In a
  manifest's error log each is listed by its own path, so a retry reads only
  those
* Refused as `FOLDERFAIL`, loading nothing, if:
  * `REMOVE` or `UNTAG` is set
  * the folder is a SIL library, or one SIL keeps inside it, eg `images/`. To
    take files from another library, use `COPY`. A folder of your own inside a
    library, eg `incoming/`, can be loaded
  * it holds nothing the parameter loads
* Similar photos, such as a burst of one scene, may be close enough to count as
  duplicates: only the first is stored, and the rest are `DUPE`. To keep them
  all, raise `THRESHOLD`, eg
  `sil THRESHOLD=98 'IMAGEFOLDER=~/Pictures/Birds'`. To keep the one with the
  most pixels, use `KEEPLARGER`
* Audio is loaded as single files are, with no cover or CD mark added, so tracks
  without a mark of a CD or store will be shared through git (`REQ-10`). One
  warning counts them. For ripped CDs, use `ALBUMFOLDER`

#### Tagging by subfolder

`sil 'TAG=Trips/@FolderName' 'FILEFOLDER=~/Photos'` tags each file with the name
of the folder it is in: `~/Photos/Rome/a.jpg` is tagged `Trips/Rome`. Only the
last folder counts, so `~/Photos/Rome/Food/b.jpg` is tagged `Trips/Food`, and a
file directly in `~/Photos` is tagged `Trips/Photos`

#### Naming a folder's files

`sil 'NAME=Sunset wallpaper' 'FILEFOLDER=~/Pictures/Sunsets'` gives every file
the same name, so their links are numbered: `Sunset wallpaper~1.jpg`,
`Sunset wallpaper~2.png`

* On the command line, `NAME` is for every folder given, and not for any URI
  given with them, with a warning. In a manifest, `NAME` or a line in quotes is
  for the next folder only
* A file already in the library without a name is given the folder's. One with a
  different name keeps it for now, and the change is reviewed with any others at
  the end of the run, as for a single file ([NAME](#name)). With `HEADLESS`, the
  file is a `NEEDSANSWER` failure instead
* If the name is too long, each file that would have had it is listed in a
  manifest's `.err` file ([NAME](#name))
* The numbers follow the files' hashes, not their order in the folder. To keep
  the files' own names, use `AUTOTITLE=@BaseName` in place of `NAME`
* `NAME=` (empty) gives new files no automatic name (`AUTOTITLE`), so their
  links have their hashes. It removes no names
* The names are recorded once, after the last file. If the load is stopped early
  (eg Ctrl-C), the files loaded so far are named first; load the folder again,
  with the same `NAME`, for the rest

### IMAGEFOLDER

* Default: none
* Value parameter: a local folder
* Can't be set in configuration files, as `FILEFOLDER`

As `FILEFOLDER`, for still images only. The kind is decided by content, not
suffix: a GIF with one frame is a still image, and an animated one isn't

### VIDEOFOLDER

* Default: none
* Value parameter: a local folder
* Can't be set in configuration files, as `FILEFOLDER`

As `FILEFOLDER`, for whatever moves: videos, and GIF, WebP and AVIF images with
several frames. These are what `SHRINKVID` and `MAXVIDEDGE` apply to

### PREVIEW

* Default: off
* Flag parameter
* Can't be set in configuration files: it is a one-time action

Shows what would be loaded, without loading it (`REQ-18`): the files in a media
folder (`FILEFOLDER`, `IMAGEFOLDER` or `VIDEOFOLDER`), or what a manifest, or
the rest of one, would do

| | Previews | Written to |
| --- | --- | --- |
| `sil PREVIEW 'FILEFOLDER=~/Pictures'` | The folder's files | The screen (STDOUT) |
| `sil PREVIEW foo.txt` | The whole manifest | `foo.txt.preview` |
| A `PREVIEW` line in `foo.txt` | The manifest from that line on | `foo.txt.preview` |

#### Previewing a manifest

Put `PREVIEW` where the manifest should stop, and run it as usual. Lines above
are carried out, and nothing from there on is:

```text
TAG=Travel
PREVIEW
"My vacation"
FILEFOLDER=~/My Vacation
```

`foo.txt.preview`, beside the manifest, is itself a manifest. After a comment
saying how to run it, it has:

* The settings in effect at `PREVIEW` (here `LIBRARY` and `TAG`), from the
  command line and the lines above. Those from configuration files aren't
  written, as they apply again when it is run
* The remaining lines as you wrote them, comments too, but with each media
  folder replaced by the files it would load, one per line:

  ```text
  ## FILEFOLDER=~/My Vacation (files: 2)
  "My vacation"
  ~/My Vacation/beach.jpg
  "My vacation"
  ~/My Vacation/sunset.jpg

  ## Ignored during FILEFOLDER processing (not media):
  # ~/My Vacation/packing list.txt
  ```

Edit it, eg to remove files or change a title, then rename it to end in `.txt`,
in the same folder, and run that:

```
mv foo.txt.preview review.txt && sil review.txt
```

* `NAME`, or a line in quotes, for a folder is repeated above each of its files.
  When removing a file, remove its title too, or it names the next file. This
  includes a title too long to be given, so it can be shortened
* For a file already stored under another name, running the preview asks at the
  end whether to replace it, as loading the folder does. With `HEADLESS`, the
  old name is kept, and the file listed in the error log
* A folder that can't be loaded keeps its line, after a comment saying why. So
  does every folder while `REMOVE` or `UNTAG` is set
* Each run replaces `foo.txt.preview`, so rename one you have edited
* `sil PREVIEW foo.txt` carries the settings given with it into the preview, and
  touches no library. `LIBRARY` is only in it if given on the command line
* `PREVIEW=off` in a manifest does nothing, so the line can be left in place

#### Previewing a folder

Only the files' full paths go to STDOUT, one per line in load order, so the list
can be saved as a manifest, edited, then run:

```
sil PREVIEW 'FILEFOLDER=~/Pictures/Sunsets' > list.txt
sil TAG=Wallpaper list.txt
```

* What the load would skip or ignore, and the number of files and their total
  file size for each kind, are shown as messages (STDERR)
* No library is needed, created or changed, so it doesn't say which files are
  already stored, or would be `DUPE`
* Settings such as `TAG` and `SHRINK` are allowed, so `PREVIEW` can be added
  to a command to see what it would load. They aren't in the list, so give them
  again when running it
* `NAME` isn't in the list either, and a note says so, as in a manifest it would
  name one file only. To use it, load the folder itself, or put both in a
  manifest and preview that. For an edited list, use `AUTOTITLE`:
  `sil 'AUTOTITLE=Sunset wallpaper' list.txt` names each newly stored image or
  video (for audio, `AUDIOAUTOTITLE`)
* A path that can't be a manifest line, as it holds a line break or ends in a
  space, is a warning, and isn't listed

#### On the command line

* Folders and manifests can be given together; the folders are listed first
* Halts, doing nothing, if given with a URI, `REMOVE`, `UNTAG` or any other
  action, eg `CHECK`, or with neither a folder nor a manifest
* A file or folder that can't be read is a warning, and the exit status is 1, as
  it would be for the load

## REFETCH

* Default: off
* Flag parameter

Fetch stored files again and replace them, eg with a different `SHRINK`,
`MAXEDGE` or `MAXVIDEDGE`. Give a URL or local path they were loaded from, or
their hashes

* Off: a URL already in `images/sources.txt` for a stored image is a `DUPE` of
  that image without being downloaded. Tags are still applied to it. This saves
  time and bandwidth, and avoids repeat requests that might trigger
  `RATELIMIT`, eg over Tor
* On: every URL is downloaded. Local files are always read, with or without
  this, as a file may have changed since it was last loaded
* On, a URL or local path may replace a stored image, eg
  `sil SHRINK=500kb REFETCH ~/Pictures/cat.png`:
  * Only an image that already records that URL, or that full path, as a source
    (`images/sources.txt`, `images/localSources.txt`). The same file name in
    another folder isn't enough, so a thumbnail can't replace a better image
    that it happens to match. In a clone of the library, which has no paths, or
    for a file loaded before version 2.12.0, the first load records the path,
    and the next replaces the image
  * The file must still show the same picture (`REFETCHPSNR`). If several images
    record the source, eg as a site has changed what it serves, the closest is
    replaced, the newest of equals
  * If no image records the source, or none matches, the file is loaded as any
    other: `ADDED`, `SHRINK`, or a `DUPE` of an image it matches by fingerprint
  * Audio is matched by its ID: the stored file with the same ID is replaced if
    it records the source. A track stored with the CD mark keeps its mark and
    art. One without isn't given them, except by `ALBUMFOLDER`
  * `ALBUMFOLDER` with `REFETCH` replaces its stored tracks in the same way, and
    gives them the CD mark and the folder's cover if they lack them
    (see `ALBUMFOLDER`)
* A hash URI (`REQ-03`) is fetched again from one of the image's recorded
  sources, a URL or local file, to replace the stored image:
  * With more than one source, SIL asks at the terminal which to use, listing
    URLs and local paths together, newest first, as a later source is likely
    the better copy (eg `a) https://...`). With no terminal, eg run from a
    script, they are tried newest first until one can be fetched
  * Local files are read from the full paths kept in
    `images/localSources.txt`, and never changed. Git leaves that file out, as
    paths can show folder and user names, so a clone of the library has no
    paths
  * An image with no URL or local path is `NOSOURCE`, and left as it is. Files
    loaded before version 2.12.0 have no path recorded: load the file again to
    record it, then `REFETCH`
  * `TAG`, `UNTAG` and `NAME` then apply to the image, as for `FOUND`, whether or
    not its file changed. With `REMOVE`, the image is removed instead, and
    nothing is fetched
  * In a manifest, the WebSIL tag `SILREFETCH` queues this as:
    `REFETCH`, the hashes, `REFETCH=off`, after a list of the library's import
    settings, commented out, to edit if wanted (`WEB-27`)
* However it was given, a file is then handled alike:
  * Two checks are made, in turn:
    1. Is it still the same picture? The file, as fetched, is compared
       with the stored image, loosely (`REFETCHPSNR`): a cat on a chair should
       still be a cat on a chair, not a map. If not, eg the site now serves
       another picture, or the local file has been changed, a hash is `NOMATCH`
       and nothing changes, and a URL or local path loads as any other file
    2. Is the shrink good enough? It is then resized and shrunk as now set
       (`MAXEDGE`, `SHRINK`, `MAXVIDEDGE`, `SHRINKVID`), and the shrunk copy is held to the same checks as any new
       image (`SHRINKMINSAVE`, `SHRINKMINPSNR`, `SHRINKVIDPSNR`). If it fails
       them, it is `SHRINKFAIL`, and nothing changes. A new `SHRINK` is the
       usual reason to refetch, so its limits always apply
  * A match replaces the stored image whatever its file size or dimensions,
    unlike `KEEPLARGER`, reported as `REFETCHED` with both file sizes and how
    closely it matched. As with `KEEPLARGER`, tags (including the date tag) and
    sources move to its new hash, the replaced file is kept in
    `replacedWithHigherRes/` and logged in `ReplacedImages.tsv`, and the old
    hash no longer works as a URI
  * If the result is byte for byte the stored file, it is still `REFETCHED`, but
    reported as the same file as before: nothing is replaced, copied to
    `replacedWithHigherRes/` or logged. For an image, this means the current
    settings made no difference. For example, `SHRINKMINPSNR` only accepts or
    refuses a shrunk copy, so changing it alone never gives a different file
  * If the result is already stored as another image, it is a `DUPE` of that one,
    and nothing is replaced
  * A `REFETCHED` file is given what a first load would, whether or not its data
    changed, but keeps the metadata it has. Automatic tags (`AUTOTAG` and its
    image and audio forms) are added beside its tags, and it gets an automatic
    name (`AUTOTITLE`) only if it has none. Its date tag stays
  * `UNTAG` is applied before the automatic tags, so one that it removes is added
    again. To refetch without automatic tags, clear them for that run, eg
    `AUTOTAG=` (`AUDIOAUTOTAG=` for audio)

### REFETCHPSNR

* Default: `18`
* Decibels parameter

How closely a file fetched by `REFETCH` must match the stored image it is to
replace, to be taken as the same picture. Otherwise the stored image is left
unchanged: a hash is `NOMATCH`, and a URL or local path is loaded as any other
file. Measured as PSNR in decibels (see `SHRINKMINPSNR` for what the numbers
mean)

* Lower than `SHRINKMINPSNR`, as the stored image may itself be shrunk, and the
  site may now serve a differently encoded or scaled copy. A copy with
  more pixels is compared at the stored image's dimensions. In testing:

  | Fetched file, against the stored image                      | PSNR     |
  | ----------------------------------------------------------- | -------- |
  | The same picture, with more pixels                          | 42 dB    |
  | The same picture, re-encoded by the site, vs a small shrink | 27 dB    |
  | An animation, vs its AVIF (`SHRINKVID=LOW`)                 | 26-29 dB |
  | Lightly altered: brightened, color shifted, watermark added | 22-27 dB |
  | Cropped by 6%, or mirrored                                  | 15 dB    |
  | A different picture, or an "image removed" placeholder      | 6-12 dB  |

  `18` accepts the same picture, even lightly altered, and rejects the rest
* `0` accepts any file
* Only decides whether the fetched file is the same picture. Its shrinking is
  then checked by `SHRINKMINPSNR` or `SHRINKVIDPSNR`, as for any new image
* Applies only to stored images given by hash, or recording the URL or local
  path given. Other files are matched against the whole library by fingerprint
  (`THRESHOLD`, `DUPEPSNR`)

## SHARED

* Default: off
* Flag parameter
* Can't be set in a manifest, as it applies to the whole library

Who can read the library's files and folders

* Off: only the owner (files `600`, folders `700`)
* On: everyone (files `644`, folders `755`). Only the owner can change them
* Applies to files and folders SIL creates. To apply a change to everything
  already in the library, including its `.git` folder, run `sil REBUILD`
* Other users also need access to the folders above the library
* Reading is all this grants: only a user who can write to the library can run
  `sil` on it, as each run must lock it (`REQ-12`)
* Git doesn't record these permissions, so each clone sets its own. See `REQ-13`

## KEEPLARGER

* Default: off
* Flag parameter

When a duplicate has higher resolution than the stored image it matches, replace
the stored image with it

* Off: a duplicate is discarded, and the stored image kept (`DUPE`)
* On: a duplicate with more pixels (width x height) replaces the stored
  image, reported as `UPGRADED`. See `REQ-05` for the details
* Only pixels count. A larger file with the same or fewer pixels stays a `DUPE`
* The duplicate is measured as it would be stored, after any `SHRINK`
* Still images only replace still images, and animations (including videos) only
  replace animations. Fingerprints come from one frame, so a still can match an
  animation; such a match stays a `DUPE`
* A URL already recorded as a source is still not downloaded, so nothing is
  compared, unless `REFETCH` is also set. `REFETCH` then replaces the image
  recording that URL (or local path) whatever its pixels, as `REFETCHED`.
  `KEEPLARGER` still decides for a file that matches any other image
* The replacement has a new hash, as a hash identifies one file. Tags (including
  the date tag) and sources move to it, and the old hash no longer works as a URI
* The duplicate must first be confirmed as the same picture (`DUPEPSNR`), so an
  unrelated image never replaces the stored one. A nearly identical one, eg a
  meme from the same template, still could. A high `THRESHOLD` or `DUPEPSNR`
  makes this less likely
* There is no undo command, but what's needed to undo a replacement is kept:
  * `replacedWithHigherRes/<oldHash>.<suffix>` is the replaced file. This folder
    is not shared through git, and can be deleted at any time
  * `ReplacedImages.tsv` in the library records each replacement, as tab-separated
    columns below a header line. An image with several sources has one line for
    each. Sources are written as in `images/sources.txt`, so a local file is
    `file:<name>`

| Column | Content |
| ------ | ------- |
| `date` | The day of the replacement, as `YYYY-MM-DD` |
| `oldHash`, `newHash` | Full hashes of the replaced image and its replacement |
| `oldWxH`, `newWxH` | Their dimensions in pixels, eg `640x480` |
| `bitsDiffering` | How many of the 256 fingerprint bits differ. A high number is worth a look |
| `lowResURL` | A source of the replaced image, or `-` if it has none |
| `highResURL` | The source of the replacement |

## THRESHOLD

* Default: `90%`
* Percent parameter

Similarity at which two images are considered duplicates (see `REQ-05`)

* Value is a percentage, passed to `findimagedupes --threshold`
* Does not affect the fixed 95% check that a shrunk image still matches its
  original (see `REQ-07`)
* Higher values require images to be more alike before being called duplicates.
  Near-identical images such as memes from one template may need a high value
  (eg `98%`) to be kept as distinct images, as may photos taken in a burst (see
  `FILEFOLDER`)
* A match is then confirmed by comparing the pictures (`DUPEPSNR`)

## DUPEPSNR

* Default: `18`
* Decibels parameter

How closely an image must match a stored one, found by `THRESHOLD`, to be a
duplicate of it. Otherwise it is stored as a new image. Measured as PSNR in
decibels (see `SHRINKMINPSNR` for what the numbers mean, and `REQ-05`)

* Fingerprints record only which parts of a picture are lighter than the rest,
  so unrelated pictures can match: a drawing on a pale gradient and a night
  landscape differed by 12 of 256 bits, but their PSNR is 2 dB. True duplicates
  scored 33 dB or more, and different pictures 2-14 dB
* The stored images that `THRESHOLD` finds are compared, most similar
  fingerprint first, until one matches. The image is compared as fetched, before
  any `SHRINK`, at the dimensions of whichever has fewer pixels
* A `DUPE` or `UPGRADED` gives the PSNR beside the fingerprint bits differing. If
  nothing matches, a note for each stored image compared says how far apart they
  are, and all of them are tagged for review (`DUPETAG`)
* A stored image that can't be compared, eg as its file is missing, is not a
  match, and a warning names it
* A file that would be stored exactly as an image already is, byte for byte, is a
  `DUPE` without being compared
* Raise it to keep more alike images apart. Lower it if altered copies are stored
  twice: a cropped, bordered or recolored copy may score under `18`
* Nearly blank pictures, eg pages of text, may score over `18` though they differ
* `0` turns this off: the most similar fingerprint is the match
* Doesn't apply to a URL already recorded as a source, which isn't fetched (see
  `REFETCH`), nor to audio
* Images discarded before version 2.15.0, which added this, aren't looked at
  again. `tools/auditDupes.sh` finds those that may have been wrong: see
  "Checking for past false duplicates" in the README

## DUPETAG

* Default: `Check - Potential Duplicates`
* Tags, as for `TAG`, with `@Field`s

Tags given to an image that is stored as new though `THRESHOLD` matched it to a
stored one, and to the stored images it matched, so that you can look at them
together and check they aren't duplicates after all (`REQ-05`). That is when
`DUPEPSNR` finds that the pictures differ, or a stored image can't be compared

* The new image is given it beside any `TAG` and automatic tags (`AUTOTAG`). The
  stored images are given only this, keep the tags and date they have, and are
  reported as `Also tagged`
* `@Field`s are filled from the new image, for all of them. So
  `DUPETAG=Check/@BaseName` gives each new image a folder of its own, holding it
  and the images it resembles
* A stored image whose file is missing can't be tagged, and is skipped
* The new image and each it resembles are also recorded as a pair in
  `images/dupePairs.txt` (`REQ-20`), scored by the percentage of their
  fingerprints that is the same. Pairs stay when you remove the tag, and go when
  either image is removed. Lines, or the whole file, can be deleted
* Not given to a `DUPE`, an `UPGRADED` or `REFETCHED` image, or if a later
  candidate is confirmed
* `COPY` and `MOVE` give the target's `DUPETAG` to a copy newly stored there, and
  to the target's images it resembles. The source's images aren't tagged
* `FINDDUPES` gives the same tag to the images it finds. `@Field`s are then filled
  from the image with the most pixels in each cluster, or the file searched for
* A tag like any other: `REMAP` and `LINK` apply, and an image with only this
  tag isn't `Untagged`. Once you have checked the images, remove the tag from
  each of them with `UNTAG` or WebSIL. In WebSIL's Similar sort, Keep this
  duplicate version does so for the image kept, and Not duplicates for all the
  images of a group. They go by the `DUPETAG` in the
  configuration files at the last `BUILDWEB`, not one given on the command line
* `DUPETAG=` gives no tag; the notes are still shown, and pairs recorded.
  `DUPEPSNR=0` gives neither tag nor pairs, as nothing is compared
* Can be set anywhere, including `sil.conf`. A value that would be refused for
  every image stops SIL where it is set, as for `AUTOTAG`

## FINDDUPES

* Default: none
* Value parameter: `ALL`, an image's hash or its first characters, or a local
  file
* Can't be set in configuration files: it is a one-time action

Searches the stored images for ones that show the same picture, tags them for
review and reports them (see `REQ-20`). It never removes, replaces or merges an
image. Use it for images stored before `DUPEPSNR` was added, or with a stricter
`THRESHOLD`

* `FINDDUPES=ALL` compares every image with every other. `FINDDUPES=106b9886c90`
  compares the image whose hash starts so with all the others
* `FINDDUPES=~/Pictures/duck.jpg` does so for a local file. If the file is
  already stored, it is taken as that image. If not, it is only compared: it
  isn't loaded, and nothing of it is kept. Give a file named `ALL` as `./ALL`,
  and download a URL first, or load it
* Carried out once: on the command line, before any URIs; in a manifest, at its
  line, so files loaded above it are searched too. A relative path is from the
  current folder, or the manifest's
* `DUPEBY` sets how images are compared, eg `sil DUPEBY=CROP FINDDUPES=ALL` to find
  crops. Animations and videos are compared by
  one frame, so can match a still image. Audio is left out
* Images found are given `DUPETAG`, beside their own tags. Look at them together,
  remove any you don't want (`REMOVE`, with `SOURCESTO` so that their URLs aren't
  loaded again), and take the tag off the rest (`UNTAG`)
* Pairs are recorded in `images/dupePairs.txt`. Pairs found before are reported
  but not tagged again, so images you have untagged stay so, unless they are in a
  new pair. Delete lines from the file, or all of it, to have them found as new.
  Nothing is recorded for a file that isn't stored, so its matches are tagged
  each time
* Images are reported in clusters: any pairs sharing an image are together, so two
  images in one cluster may not themselves be alike. The image with the most
  pixels is first:

  ```text
    Cluster 1 of 1: 3 images
      0e7f41fdfaa6, 1280x960, 235.9 KB, Duck in a Tuxedo
      4b0a641d6935, 640x480, 406.8 KB
      e11822d651e3, 640x480, 57.3 KB
        PSNR 33.9 dB, 0 of 256 bits differ: 0e7f41fdfaa6 and e11822d651e3 (new)
        PSNR 33.3 dB, 2 of 256 bits differ: 0e7f41fdfaa6 and 4b0a641d6935 (found before)
      Tagged 2: Check - Potential Duplicates
    Pairs found: 2, new: 1, in clusters: 1. Images tagged: 2
  ```

* To look through them in WebSIL, run `BUILDWEB` after the search, then choose the
  Similar sort (`WEB-49`), which shows each cluster side by side, eg
  `sil FINDDUPES=ALL BUILDWEB`
* A cluster of more than 10 images is likely to be a chain of unrelated pictures.
  A warning says which setting to raise
* Comparing pictures is slow: with `DUPEBY=PSNR`, allow several minutes for a
  library of thousands. If it is interrupted, nothing is lost, but it starts again
* `sil` exits with status 0 whether or not any are found, and 1 if an image
  couldn't be compared, tagged or recorded. An image missing from the fingerprint
  index is left out, with a warning; `REBUILD` adds it

### DUPEBY

* Default: `PSNR`
* Metric parameter: `PSNR`, `FINGERPRINT` or `CROP`

How `FINDDUPES` compares images. It has no effect on loading

| Value | Finds |
| ----- | ----- |
| `PSNR` | Images whose fingerprints match at `THRESHOLD`, and whose pictures match at `DUPEPSNR`: what would be a `DUPE` when loading. With `DUPEPSNR=0`, its default is used |
| `FINGERPRINT` | Images whose fingerprints match at `THRESHOLD`. Takes seconds, and finds some altered copies that `PSNR` misses, but unrelated pictures too. A higher `THRESHOLD` finds fewer |
| `CROP` | Images that are crops of one another, or show part of the same picture, whatever their dimensions and format, if the part they share matches at `CROPSCORE`. Whole copies are found too. `THRESHOLD` isn't used |

`DUPEBY=CROP` (see `REQ-21`):

* Needs OpenCV: `sudo apt install python3-opencv`. Without it, the search halts
  before doing anything. Nothing else in SIL needs it
* Finds most crops that keep half or more of each side. Mirrored or turned copies
  aren't found, nor pictures with little detail, eg a few words on white
* Keeps what it learns of each image in `cropIndex/`, at the top of the library,
  so the first search is the slowest: about 9 minutes for 7,000 images on an
  8-core computer, and 2 or 3 after that. Allow about 20 KB of disk an image
* Each search tells you of that folder. You may delete it when no search is
  running, and the next `CROP` search makes it again. It holds no pictures, is
  kept out of git, and nothing else in SIL uses it
* It runs at low priority, on at most half the cores, and no more than four. For
  7,000 images it needs about 1.4 GB of memory

### CROPSCORE

* Default: `90%`
* Percent parameter

How closely the part that two images share must match, for `DUPEBY=CROP` to find
them, as the percent correlation of its shades of grey

* Memes made from one template, with other captions, are different images. The
  default leaves many of them out, but finds those whose captions cover little of
  the picture, or are beside it. A lower value, eg `85%`, includes more
* Raise it, eg to `95%`, if too many such images are found. It then misses some
  copies too: in a trial, one in five of those worth removing scored 90 to 95
* For images found that are all worth keeping, use Not duplicates in WebSIL's
  Similar sort (`WEB-51`)

## CHECK

* Flag parameter; an action, so can't be set in configuration files

Checks the library for problems and reports them, without changing anything
(see `REQ-09`). `sil` exits with status 1 if any are found

* `sil CHECK` from within a library, or `sil LIBRARY=~/Pictures/sil CHECK`

## REBUILD

* Flag parameter; an action, so can't be set in configuration files

Repairs the library from its stored images (see `REQ-09`), keeping tags wherever
possible: restores missing library files, moves images from an older image
layout (`REQ-05`), renames images whose content or place no longer matches their
name, updates their tag links, drops pairs of similar images that are no longer
stored (`images/dupePairs.txt`), and regenerates the fingerprint index
(`images/fingerprints.txt`)

* Use after `CHECK` reports problems, after editing or adding files in `images`
  by hand, or after a `git pull` (`REQ-10`)
* Fingerprints every stored image, so takes a while on a large library
* If combined with `CHECK`, the rebuild runs first
* A library in an older image layout can only be checked or rebuilt. Before
  rebuilding one, back it up (eg commit it to git, or take a snapshot) and
  update `sil` on every computer sharing it. If interrupted, run it again

## BUILDWEB

* Flag parameter; an action, so can't be set in configuration files or
  manifests

Builds the library's web page, WebSIL: `WebSIL.html` at the top of the library,
with its scripts, styles and data in `web/`. The page runs from the library
folder in any web browser, with no server or network. See WebSIL in the README

* `web/imageData.js` holds every image's hash, suffix, file size, date added and
  tags, the tag folders, `LINK` aliases and `REMAP`s. Also how many leading hash
  characters tell every image apart, so the page can show short names (the full
  hash is used everywhere else, eg in manifests). It is JavaScript rather than
  JSON as browsers won't let a page read a local JSON file, but will run a
  local script
* Audio files are in `web/imageData.js` too, with their metadata and cover art
  in `web/audioData.js`, read through a cache in `web/cache/` so a build reads
  only audio files that are new or have changed, and says how many it read.
  The cache's cover art is capped at 800 pixels and follows `MAXEDGE` and
  `SHRINK` as the configuration files set them (one given on the command line or in a manifest
  is for the files loaded, and leaves the cache alone); changing `MAXEDGE`,
  `SHRINK` or its parameters there empties the cache, so the next build reads every audio
  file again. Deleting `web/cache/` is safe, at the cost of one slow
  build
* The page files are copied from SIL's `templates/web` on each build, so a
  library picks up changes to the page from SIL updates
* Runs after everything else on the command line, so the page shows its
  results: `sil BUILDWEB manifest.txt` processes the manifest, then builds
* Every run that changes a library that has a web page (images stored or
  removed, tags or tag links made or removed) writes the time and its command
  line to `web/silStamp.js` as it ends. Runs that only read a library, such as
  a `COPY` source, leave it alone. The page compares this
  with its data's build time to say when it is out of date
* `web/` and `WebSIL.html` are added to the library's `.gitignore`: they are
  derived from the library, and would conflict when merged. `GITWEB` shares
  them through git instead, except `web/cache/`, which is always kept out
* Every file SIL writes for the page begins with a comment saying what it is,
  and that it is generated and should not be edited

## GITWEB

* ALIAS: `WEBGIT`
* Default: off
* Flag parameter; can't be set in configuration files, as the setting is kept
  with the web page

Shares the library's web page, `web/` and `WebSIL.html`, through git, for
people who can clone a library but won't run `sil` to build their own page

* The setting is kept in `web/silStamp.js` as `"gitweb":true` (or `false`), so
  it lasts until changed: `sil GITWEB=on BUILDWEB` once, then `sil BUILDWEB`
  keeps it. A clone of the library gets it along with the page
* `BUILDWEB` applies it to the library's `.gitignore`:
  * On: removes the `/web/` and `/WebSIL.html` lines, and shows the `git add`
    command to share them
  * Off: restores the lines. Git keeps files it already has, so if they were
    committed, SIL shows the `git rm --cached` command to stop sharing them
* Given without `BUILDWEB`, the setting is recorded in the stamp but
  `.gitignore` waits for the next `BUILDWEB`. A library without a web page has
  no stamp, so the setting is ignored with a warning
* In a manifest, it is recorded at its line, and lasts after the manifest ends,
  unlike other manifest settings
* While on, every `sil` run that changes the library changes
  `web/silStamp.js`, and every `BUILDWEB`
  changes `web/imageData.js`, so these show as changes to commit. Two people
  building the page will conflict in them: keep either side, and rerun
  `sil BUILDWEB`

## WEBACCENT

* Default: `blue`
* Color: one of `blue`, `teal`, `green`, `amber`, `violet` or `rose` (any
  case), or a hex color, `#3a7bd5` or `#37b` (the `#` may be left out)

The accent color of the library's web page: its buttons, tag chips, selected
controls and browser tab icon. Giving libraries different colors makes their
pages easy to tell apart

* Can't be set in a manifest, which can't build the page
* Applied by `BUILDWEB`, which writes it into `web/imageData.js`. Set it in the
  library's `sil.conf` to keep it for every build, or give it with a build:
  `sil WEBACCENT=teal BUILDWEB`
* Each named color has a shade for the page's dark theme and one for its light
  theme. A hex color is used as given in the dark theme, and darkened for the
  light one, so choose a mid-tone color, neither very light nor very dark

## WEBPIXELRATIO

* Default: none, using the browser's own ratio
* Number: screen pixels per page (CSS) pixel, eg `1`, `1.5` or `2`

How many screen pixels the library's web page takes a page pixel to be, for
its 1:1 zoom, which shows one image pixel on one screen pixel. Browsers say
this themselves, but those that resist fingerprinting hide it: Tor Browser
always says 2, so on an ordinary screen 1:1 shows images at half their width and
height. Set `1` for such a screen; a HiDPI screen at 200% scaling is `2`

* Can't be set in a manifest, which can't build the page
* Applied by `BUILDWEB`, which writes it into `web/imageData.js`. Set it in the
  library's `sil.conf` to keep it for every build:
  `sil WEBPIXELRATIO=1 BUILDWEB`
* `P` in the page's full window view steps through the default, `1`, `1.25`,
  `1.5` and `2`, kept per browser, in place of this. Tor Browser forgets it
  when closed, which is why this setting exists
* It applies to every browser opening the library that has no `P` choice, so
  an honest browser on a HiDPI screen will be wrong until `P` is set there

## TOR

* ALIAS: `USETOR`
* Flag parameter

Indicates that `torsocks` should be used to recover a remote URI

* Will be ignored for local files or image hashes
* Will halt and provide instruction to user on installing `torsocks` if it is
  not available
## HEADLESS

* Default: off
* Flag parameter

Runs SIL without asking any question, eg from a script with no one to answer

* Without `HEADLESS`, SIL asks at the terminal when it needs a yes or no. If
  there is no terminal, a `LINK` halts, and a `NAME` is saved for the next run at
  one (`REQ-23`). With `HEADLESS`, nothing is asked: what needed the answer is
  left undone, with a warning:
  * `LINK` of a source tag holding images: nothing is moved or linked
  * A `NAME` for an image already in the library with another name
    (`REQ-16`): the image keeps its name. Changes saved for review by earlier
    runs are left as they are, with a note of how many
* Each is a `NEEDSANSWER` failure (`REQ-08`). In a manifest, the error log
  lists it (the `LINK` line, or the image with its `NAME`), to retry at a
  terminal
* `REFETCH` of a hash with several sources, which would ask which to use,
  tries them newest first, as it does with no terminal
* May be set in `~/.sil.conf`, but not in a library's `sil.conf`, as the
  same library is also used at a terminal

## STOPSIL

* ALIAS: `SILSTOP`
* Flag parameter; only applies in a manifest

Stops reading a manifest at its line: the lines after it are ignored, as if the
manifest ended there (see `REQ-06`). Use it to load part of a manifest, eg to
debug how its first URIs behave, without editing out the rest

* Settings are restored and logs written as at the end of any manifest
* `STOPSIL=off` (or `0`, `no`, `false`) does nothing, so a stop can be
  disabled in place
* Ignored, with a warning, on the command line, and in configuration files

## COPY

* ALIAS: `CP`, `SILCOPY`
* Only in a manifest (`REQ-14`). On the command line it halts, as the hashes
  given with it would otherwise be treated as plain hash URIs

Copies images from one library to another. The line starts a block, and the
hashes on the lines after it are the images to copy. A hash may be shortened
to its first 6 or more characters, if no other image in the source starts
with them:

```text
COPY ~/Pictures/sil -> ~/Pictures/work
0123456789abcdef0123456789abcdef01234567
89abcdef0123456789abcdef0123456789abcdef
STOPCOPY
```

* The value is `SOURCE -> TARGET`. `>` also serves as the arrow, and `=` may
  follow `COPY` as for any parameter (`COPY=a -> b`). The arrow needs a space
  on each side; paths may contain spaces and need no quotes
* `SOURCE ->` may be left out (`COPY ~/Pictures/work`): the source is then the
  library in use for the manifest. That is the library containing the current
  folder unless the command line, the manifest's location or a `LIBRARY` line
  chooses another (see `LIBRARY`)
* Relative paths are relative to the manifest's folder, and `~` is expanded
* Both must already be libraries, and not the same one. Unlike `LIBRARY`, a
  missing library is never created, so a mistyped target can't quietly gather
  images. If either can't be used, a warning says why and every hash in the
  block fails as `NOLIBRARY`, so the error log (`REQ-08`) has the block ready
  to retry once the line is corrected
* The block ends at the next line that isn't a hash, a comment, blank or a
  `NAME` (`NAME=` or a quoted line, which names the next copy). That
  line is then read as usual. `STOPCOPY` (or `STOPMOVE`) does nothing else, and
  can mark the end clearly
* Each image is added to the target as a new image would be, with the target's
  settings: its `sil.conf`, then the command line and the manifest's settings
  so far, as when a manifest sets `LIBRARY`. So the target's `MAXEDGE`, `MAXVIDEDGE`, `SHRINK`,
  `SHRINKVID`, `THRESHOLD`, `DUPEPSNR`, `DUPETAG` and `KEEPLARGER` apply
  * An image the target already has (`THRESHOLD`, `DUPEPSNR`) isn't stored
    again. The one already there gains the copy's tags and sources, and keeps
    its date
* The copy takes the original's name (`NAME`, `REQ-16`), numbered if it
  shares one in the target. An image the target already has keeps a name of
  its own, or gains the original's if it has none. A `NAME` in the block
  names the copy instead, replacing any name it has in the target
  * Shrinking is not repeated without cause: a still image already shrunk to
    the target's `SHRINK` is under `SHRINKTRIGGER` times it, an AVIF is never
    re-encoded, and a shrunk copy must save `SHRINKMINSAVE` and still match.
    A second lossy encoding only happens where the target asks for a smaller
    `SHRINK` than the image was shrunk to
* The copy gets every tag of the original except its date, through the
  target's `REMAP`s, and is dated today (`TAG-02`). It is `Untagged` if the
  original had no tags
* Its recorded sources are copied too. The source library itself is not
  recorded as a source
* `TAG`, `UNTAG` and `REMOVE` don't apply to the images in a block. To tag
  them, tag them in the source first: WebSIL puts its blocks at the end of its
  manifests for this reason
* Reported as `COPIED`, with the target's outcome, eg
  `[COPIED] /home/me/Pictures/work: SHRINK 1a2b3c4d5e6f - 1.2 MB -> 290.1 KB`.
  The hash given in the report is the copy's
* A hash not in the source is `NOHASH`; other failures are those of adding an
  image (`REQ-08`)

## MOVE

* ALIAS: `MV`, `SILMOVE`
* Only in a manifest (`REQ-14`)

Moves images from one library to another: as `COPY`, then removes each image
from the source as `REMOVE` would, tags and records included

* Written and read as `COPY`, eg `MOVE ~/Pictures/sil -> ~/Pictures/work`
* An image the target already has counts as moved: the one there gains its
  tags and sources, and it is removed from the source
* An image is only removed once all of its copy succeeded, tags and sources
  included. Otherwise it is kept in the source and reported as `NOTMOVED`; run
  the block again (eg from the error log) to finish
* Reported as `MOVED`, with the target's outcome

## STOPCOPY

* ALIAS: none. `STOPMOVE` is the same
* Flag parameter; only in a manifest. Ignored with a warning on the command
  line

Ends a `COPY` or `MOVE` block, and does nothing else. A block also ends at any
other line that isn't a hash, so this is for legibility. Either may end either
kind of block. WebSIL ends its blocks with them

## STOPMOVE

* See `STOPCOPY`
