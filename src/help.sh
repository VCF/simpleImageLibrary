## Command line help and version

#######################################
# Print SIL's version (silVersion), for -v, --version and VERSION.
#   SIL 1.0.0 (06423dc, 2026-12-05)
# Outputs:
#   The version to STDOUT
#######################################
function showVersion {
    printf 'SIL %s\n' "$(silVersion)"
}

#######################################
# Print command line usage. Unlike msg* output this goes to STDOUT without
# color, as it is the requested result and may be piped, eg to less. Lines
# are kept within 80 columns; test/help.bats checks this, and that every
# parameter is listed.
# Outputs:
#   Help text to STDOUT
#######################################
function showHelp {
    cat << 'EOF'
Simple Image Library (SIL) - collect and organize images from the command line

Usage:
  sil [PARAMETER...] [URI | MANIFEST.txt]...
  sil -h | --help
  sil -v | --version | VERSION

Arguments:
  URI            An image: a web or onion URL, a local file path, or the hash
                 of an image already in the library (its first 6 or more
                 characters are enough)
  MANIFEST.txt   A text file of URIs and parameters, one per line

Options:
  -h, --help     Show this help and exit
  -v, --version  Show SIL's version and exit (also VERSION, in any case)

Parameters are written NAME=VALUE, or just NAME for flags, in any case, and
must come before any URIs. Flags are turned off with NAME=off.

Library:
  LIBRARY=PATH         Library folder, created if needed. If not given: the
                       library containing the manifest (for its URIs), the
                       library containing the current folder, then LIBRARY in
                       ~/.sil.conf

Tags and images:
  TAG=TAGS             Apply tags, comma separated; / or : makes a hierarchy
                       (alias TAGS)
  UNTAG=TAGS           Remove tags from stored images; '*' removes all
                       (alias UNTAGS)
  NAME=NAME            Name the image given, for its links in tags; NAME=
                       removes its name. One image only, or every file of
                       a FILEFOLDER, numbered (alias RENAME). A stored
                       image's different name is changed only if you agree,
                       when asked at the end, unless given by its hash
  REMOVE               Remove images from the library
  SOURCESTO=HASH       With REMOVE, give the sources of the images removed to
                       this stored image, so their URLs aren't loaded again
  ALBUMFOLDER=PATH     Load the folder of one ripped CD: its tracks, given its
                       cover and marked as a CD, so kept out of git. Refused
                       with guidance if not a CD's folder (alias CDFOLDER)
  ALBUMART=FILE        The cover for the next ALBUMFOLDER, inside it unless
                       absolute (alias COVERART)
  FILEFOLDER=PATH      Load every supported file in a folder and those below
                       it, each with the settings given
  IMAGEFOLDER=PATH     As FILEFOLDER, for still images only
  VIDEOFOLDER=PATH     As FILEFOLDER, for videos and animated images only
  PREVIEW              List the files that FILEFOLDER, IMAGEFOLDER or
                       VIDEOFOLDER would load, changing nothing. The list can
                       be saved as a manifest: sil PREVIEW ... > list.txt
                       With foo.txt, or as a line in it: write what it, or the
                       rest of it, would do to foo.txt.preview instead, as a
                       manifest to review and run
  LINK='SRC -> DEST'   Make tag SRC an alias of tag DEST; 'SRC -> !DEST'
                       removes the alias
  SEEALSO='SRC -> DEST'
                       Put a 'See also - DEST' link to related tag DEST in
                       tag SRC; 'SRC -> !DEST' removes it
  REMAP='SRC -> DEST'  Quietly replace tag SRC with tag DEST, now and later
                       (alias MAPTAG, TAGMAP, MAP)
  TAGRENAME='SRC -> DEST'
                       Rename tag, alias or see also link SRC to DEST, once,
                       merging into DEST if it exists (alias RENAMETAG)
  CLEANTREE            Remove a parent tag from images with a tag below it,
                       eg Animal when Animal/Dog is there too (default off)

Fields: @Field in TAG, UNTAG and the automatic settings is filled from the
file, eg TAG=Sites/@DomainName; @BaseName|Unnamed uses the first with a value.
Fields: @BaseName (file name), @FolderName (its folder's name; alias @DirName),
  @DomainName (site); for audio @Artist, @AlbumArtist, @Album, @Disc, @Track,
  @Title, @Genre, @Composer, @PublishedYear, @OriginalYear, @Source (store)
  AUTOTAG=TAGS         Tags given to every file when first stored, or
                       fetched again by REFETCH
  IMAGEAUTOTAG=TAGS    As AUTOTAG, for images and videos, in its place
  AUDIOAUTOTAG=TAGS    As AUTOTAG, for audio, in its place. Default:
                       Audio/@Artist/@Album,
                       Audio/Year/@OriginalYear|@PublishedYear|Unknown Year,
                       Source/@Source
  AUTOTITLE=NAME       Name given to every file when first stored, without a
                       NAME, or by REFETCH if it has none, eg @BaseName
  IMAGEAUTOTITLE=NAME  As AUTOTITLE, for images and videos, in its place
  AUDIOAUTOTITLE=NAME  As AUTOTITLE, for audio, in its place (default
                       @Title|@BaseName)
  CLEANUNDERSCORE      Read _ as a space in @BaseName and @FolderName
                       (default off)

Shrinking:
  MAXEDGE=PIXELS       Most pixels along a still image's longest edge, eg 1920;
                       ones with more are scaled down (default 0, off)
  SHRINK=SIZE          Target file size for still images, eg 500kb
                       (default 0, off)
  SHRINKTRIGGER=N      Only shrink files of at least N x SHRINK (default 2)
  SHRINKMINSAVE=PCT    Keep the original unless this much file size is
                       saved (default 25%)
  SHRINKMINQUAL=N      Lowest JPEG quality, 0-100, for SHRINK; below it the
                       resolution is reduced instead (default 40, 0 off)
  SHRINKMINPSNR=DB     Quality check: how close a shrunk image must stay to
                       its original, in dB; higher is stricter (default 30,
                       0 off)
  MAXVIDEDGE=PIXELS    As MAXEDGE, for animations and videos; sound is kept
                       unless SHRINKVID is on (default 0, off)
  SHRINKVID=LEVEL      Convert animations and videos to AVIF, at quality HIGH,
                       MEDIUM, LOW or OFF (default OFF)
  SHRINKVIDPSNR=DB     As SHRINKMINPSNR, for SHRINKVID and MAXVIDEDGE
                       (default 18, 0 off)
  FLATTEN              Allow SHRINK of transparent images, placed on white

Downloads and duplicates:
  THRESHOLD=PCT        Similarity at which images are duplicates (default 90%)
  DUPEPSNR=DB          How closely a duplicate found by THRESHOLD must match
                       the stored image itself, in dB; if it doesn't, it is
                       stored as new (default 18, 0 off)
  DUPETAG=TAGS         Tags given to an image stored as new for that reason, and
                       to the stored images it resembles, to review them
                       together; empty for none (default
                       'Check - Potential Duplicates')
  FINDDUPES=ALL        Search the library for images showing the same picture,
                       and tag them with DUPETAG to review; none is removed
  FINDDUPES=IMAGE      As ALL, for one image: a hash, which may be shortened,
                       or a local file, which is only compared, not loaded
  DUPEBY=METRIC        How FINDDUPES compares: PSNR, as loading does with
                       THRESHOLD and DUPEPSNR, or FINGERPRINT, by THRESHOLD
                       alone, which finds unrelated images too (default PSNR).
                       CROP finds crops of a picture; it needs python3-opencv
  CROPSCORE=PCT        How closely the part two images share must match, for
                       DUPEBY=CROP (default 90%)
  REFETCH              Fetch stored files again and replace them, eg with
                       another SHRINK. Give a URL or local file loaded
                       before, or a hash, fetched from one of its sources
  REFETCHPSNR=DB       How closely a file fetched by REFETCH must match the
                       stored image to replace it, in dB (default 18, 0 off)
  KEEPLARGER           Replace a stored image if a duplicate has more pixels
  TOR                  Download through torsocks (alias USETOR)

Permissions:
  SHARED               Let everyone read the library (default: owner only). Use
                       REBUILD to apply a change to existing files

Questions:
  HEADLESS             Ask nothing: leave undone what needs a yes or no, eg
                       LINK moving images, or a new NAME for a stored
                       image, listing it in the error log

Maintenance:
  CHECK                Report problems in the library, changing nothing
  REBUILD              Repair the library from its stored images

Web page:
  BUILDWEB             Build WebSIL.html in the library, for browsing it and
                       queueing tag changes in a web browser
  GITWEB               With BUILDWEB, share the web page through git rather
                       than ignoring it (alias WEBGIT). Kept until changed
  WEBACCENT=COLOR      The web page's color: blue, teal, green, amber, violet,
                       rose, or a hex color such as #3a7bd5 (default: blue)
  WEBPIXELRATIO=N      Screen pixels per page pixel for the page's 1:1 zoom,
                       for browsers that hide it, eg Tor (default: browser's)

Exporting:
  MAKEGIF=HASH         Export an image or video as an animated GIF, for tools
                       that can't show other video formats, named after its
                       NAME, or its hash. HASH may be shortened
                       (alias SILMAKEGIF, EXPORTGIF, GIFEXPORT)
  GIFFOLDER=PATH       Where MAKEGIF writes, inside the library unless
                       absolute (default gifexport)

Manifests only:
  STOPSIL              Stop reading the manifest at this line (alias SILSTOP)
  COPY SRC -> DEST     Copy the images whose hashes follow to library DEST,
                       with their tags, sources and names (alias CP, SILCOPY).
                       Without 'SRC ->', from the library in use. Ends at the
                       next line that isn't a hash (6+ characters) or NAME
  MOVE SRC -> DEST     As COPY, then remove the images from SRC
                       (alias MV, SILMOVE)
  STOPCOPY, STOPMOVE   End a COPY or MOVE block, for legibility

Settings are read in this order, with later sources taking precedence:
  ~/.sil.conf          Your defaults
  <LIBRARY>/sil.conf   Settings for one library
  Command line         This run
  Manifest             The URIs that follow, until the manifest ends

Examples:
  # Create a library
  sil LIBRARY=~/Pictures/sil

  # From within a library, add a tagged image
  sil TAG=Animal/Dog https://example.com/dog.jpg

  # Process a manifest
  sil LIBRARY=~/Pictures/sil manifest.txt

  # Remove a tag from a stored image
  sil UNTAG=Animal/Dog ./dog.jpg

  # Repair, then check, a library
  sil REBUILD CHECK

  # Copy images to another library: in copy.txt, put a line such as
  #   COPY ~/Pictures/sil -> ~/Pictures/work
  # followed by the hashes of the images, one per line, then run
  sil copy.txt

Exit status:
  0 if everything succeeded, 1 if anything failed

Documentation: https://github.com/VCF/simpleImageLibrary
EOF
}
