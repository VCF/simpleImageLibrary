/**
 * @file WebSIL: browse a SIL library in a web browser, and queue tag
 * changes as a SIL manifest.
 *
 * The page runs from file:// with nothing outside the library. Data comes
 * from two script files, as browsers refuse fetch() of file:// URLs:
 *   web/imageData.js - window.SIL_DATA, written by `sil BUILDWEB`
 *   web/audioData.js - window.SIL_AUDIO, audio metadata, written with it
 *   web/silStamp.js  - window.SIL_STAMP, rewritten by sil runs that change the library
 * A page can't write to the library, so changes become a manifest the user
 * downloads or copies, and runs with sil.
 *
 * Copied into a library's web/ folder by `sil BUILDWEB`, which replaces it
 * on each build: do not edit a library's copy. The source is SIL's
 * templates/web/websil.js.
 */
(function () {
  'use strict';

  const $ = (id) => document.getElementById(id);

  /** Tiles added to the grid at a time, as the user scrolls. */
  const BATCH = 150;
  /** Characters SIL allows in a tag level (TAG-03): ASCII and Latin-1 letters. */
  const TAG_LEVEL_RE = /^[A-Za-z0-9 _\-À-ÖØ-öø-ÿ]+$/;
  /**
   * Start of a SEEALSO link's name (TAG-03), which no tag level may start
   * with. Keep in step with _silSeeAlsoPrefix in src/tags.sh.
   */
  const SEE_ALSO_PREFIX = 'See also - ';
  /** Characters of a link's target its tag tree row always shows (WEB-21). */
  const LINK_KEEP = 8;
  /**
   * Characters SIL doesn't allow in an image name (REQ-16): it allows tag
   * letters, digits, space and _ - . , + = @ % ^. Keep in step with
   * cleanName in src/names.sh.
   */
  const NAME_BAD_RE = /[^A-Za-z0-9 _\-À-ÖØ-öø-ÿ.,+=@%^]/g;
  /** Longest name SIL takes, in bytes of UTF-8. */
  const NAME_MAX_BYTES = 200;
  /**
   * The player's controls (WEB-37): false for its own, true for the
   * browser's, those of its audio element, should a browser change ever
   * block the custom ones. Changing this line, then BUILDWEB, is the whole
   * switch; the browser tests run in both modes.
   */
  const NATIVE_PLAYER = false;
  /** Seconds into a playlist's file within which |◀◀ goes to the previous file. */
  const PREV_WITHIN = 3;
  /** Seconds Shift+Left and Shift+Right seek the player by (WEB-39). */
  const SEEK_STEP = 10;
  /** Slider points (of 100) an Up or Down press moves the volume (WEB-39). */
  const VOLUME_STEP = 5;
  const VIDEO_EXT = new Set(['mp4', 'webm', 'mov']);
  /** Stored audio suffixes (_silAudioSuffix in src/audio.sh). */
  const AUDIO_EXT = new Set(['mp3', 'ogg', 'opus', 'flac', 'm4a', 'weba', 'wav']);
  /**
   * Suffixes the type filter counts as video and animation (WEB-15): wider
   * than VIDEO_EXT, which is what plays as a video. A still AVIF or GIF
   * counts too, as the page can't tell without opening it.
   */
  const ANIM_EXT = new Set(['avif', 'gif', 'mp4', 'mov', 'webm']);
  /** The type filter's kinds, as named in its values and the address. */
  const KINDS = [['images', 'All images'], ['audio', 'All audio'], ['video', 'All video']];
  /**
   * Reserved tags that queue a SIL operation on the images, rather than a
   * tag: a COPY or MOVE block (REQ-14), REMOVE, REFETCH, or MAKEGIF lines
   * (REQ-15). Each has what
   * the autocomplete says of it, what a toast says was queued, what its
   * chip's × in the full window view says (WEB-27), and its gear menu
   * entry's name and tooltip (WEB-43), where 'image' is said for an image
   * and 'video' for a video.
   */
  const OP_TAGS = {
    SILCOPY: {
      op: 'COPY', note: 'SIL: copy to another library', verb: 'copy {n} to another library',
      undo: 'Don\'t copy to another library', name: 'Copy to Other Library',
      tip: 'Queues a SILCOPY manifest operation to copy this file and its tags into a different SIL ' +
        'library. See the Move operation below if you would also like the file to be removed from this ' +
        'library. The manifest text will include guidance to configure the copy.',
    },
    SILMOVE: {
      op: 'MOVE', note: 'SIL: move to another library', verb: 'move {n} to another library',
      undo: 'Don\'t move to another library', name: 'Move to Other Library',
      tip: 'Queues a SILMOVE manifest operation to move this file and its tags into a different SIL ' +
        'library, and then remove the file from this library. See the above Copy operation if you want ' +
        'the image to remain here. The manifest text will include guidance to configure the move.',
    },
    SILREMOVE: {
      op: 'REMOVE', note: 'SIL: remove from the library', verb: 'remove {n} from the library',
      undo: 'Don\'t remove from the library', name: 'Delete From Library',
      tip: 'Queues a SILREMOVE manifest operation to delete this file from the library.',
    },
    SILREFETCH: {
      op: 'REFETCH', note: 'SIL: fetch again from source', verb: 'fetch {n} again from source',
      undo: 'Don\'t fetch again from source', name: 'Refetch From Source',
      tip: 'Queues a SILREFETCH manifest operation to freshly import this file from its original ' +
        'source. Generally used if you wish to change settings that modify the file on import, such as SHRINK',
    },
    SILMAKEGIF: {
      op: 'MAKEGIF', note: 'SIL: export as animated GIF', verb: 'export {n} as GIF',
      undo: 'Don\'t export as GIF', name: 'Export Image',
      tip: 'Queues a SILMAKEGIF manifest operation to export this image as a GIF file',
    },
  };
  /**
   * What changes a tag, in the info line (WEB-05) and the chip menu (WEB-52),
   * by how the files stand with it (tagStanding).
   */
  const TAG_CHANGES = {
    has: 'Remove this tag', removing: 'Keep this tag', adding: 'Don\'t add this tag', '': 'Add this tag',
  };
  /** The operation tag (OP_TAGS) of each queue operation, eg COPY -> SILCOPY. */
  const OP_TAG_OF = Object.fromEntries(Object.entries(OP_TAGS).map(([t, v]) => [v.op, t]));
  /**
   * Reserved top-level tags, as SIL's reservedTag has them: they get no
   * tag tree menu (WEB-40), and SIL refuses them in tree operations.
   */
  const RESERVED_TAGS = ['Date', 'Untagged', ...Object.keys(OP_TAGS)];
  /** The tag tree menu's info texts (WEB-40), by operation and entry kind. */
  const TREE_INFO = {
    PIN: 'Keep this tag in the Pinned tags pane, which is shown beside the menu when you ' +
      'right-click an image. Clicking a tag there adds it to the image, or removes it, and the ' +
      'menu stays open, which makes it quick to give many images a similar set of tags. Pins are ' +
      'kept by this browser, and in bookmarks. Nothing in the library is changed',
    PIN_SEE: 'This is a see-also link; the tag it points to will be pinned',
    PIN_KIDS: 'Pin every tag below this one, at any depth, including those in closed branches or ' +
      'hidden by Find tag. This tag itself is not pinned. A symbolic link is pinned as itself, and a ' +
      'see-also link as the tag it points to. Tags already pinned stay pinned. Nothing in the ' +
      'library is changed',
    UNPIN_KIDS: 'Take every tag below this one, at any depth, out of the Pinned tags pane, ' +
      'including the tags that see-also links below it point to. This tag itself stays as it is, ' +
      'as do other pinned tags. Nothing in the library is changed',
    MAP: 'Move all the content currently in this tag to a different tag, which will be created ' +
      'if it does not already exist. After content is moved, this tag will be removed. SIL will ' +
      'remember this mapping, and will automatically map future tags against the old tag to the ' +
      'new one. Intended to harmonize similar terms, eg Mood/Joyous -> Mood/Happy',
    LINK: 'Replace this tag with a symbolic link pointing to a different tag, which will be ' +
      'created if it does not already exist. All content currently in the tag will be moved to ' +
      'the new tag. The link will remain in the tag tree, and any future files assigned to it ' +
      "will instead go to the link's target. The link will be 'recognized' by any parent tags, so " +
      'viewing those tags will include files within the link. Intended to allow tags to \'be in ' +
      "several places at once', eg Genre/SciFi/Star Wars -> Movie/Star Wars",
    TAGRENAME: 'Rename this tag to a different one, which will be created if it does not already ' +
      'exist. After content is moved, this tag will be removed. Unlike MAP, TAGRENAME is not ' +
      'remembered for the future. Intended for one-off fixes, such as misspellings, eg ' +
      'Artist/Vincent van Go -> Artist/Vincent van Gogh',
    TAGRENAME_ALIAS: 'This is a symbolic link; this action will rename the link within its parent ' +
      'tag. If you want to rename the target of the link, perform the same action on the target: ' +
      'SIL will refresh the links to follow the rename.',
    TAGRENAME_SEE: 'Rename this see also link. Only the name shown changes: the link stays in ' +
      'this tag, pointing to the same tag, and keeps its name if that tag is later renamed.',
    SEEALSO: 'Add a symbolic link within this tag to a related tag. This link is for navigation ' +
      'purposes only, to allow jumping to a tag that is similar. Unlike LINK, any files within the ' +
      "See Also target tag will NOT be collected under the link's parent tag. Intended to ease " +
      'navigation within related tags, eg Reaction/Confused -> See Also: Reaction/Concerned',
    REMOVE_ALIAS: 'Remove this symbolic link. No files move: they were always in the tag it ' +
      'points to.',
    REMOVE_SEE: 'Remove this see also link. Nothing else changes.',
    LINK_CHILD: 'Select this box if you wish for the current tag to remain in place, and the ' +
      'link to be created as a child of it. You will be given the option to name the link. No ' +
      'content will be moved with this option, just a new child link created',
    UNQUEUE: 'Take the change queued for this entry off the queue. Nothing else queued is ' +
      'affected.',
  };
  /** Shown for a TAGRENAME that changes only the case (SIL's recaseTag). */
  const CASE_NOTE = 'SIL is case-insensitive, so no content will be moved as a result of this ' +
    'rename. However, the displayed case for affected tags will be updated to reflect your new ' +
    'tag capitalization';
  /**
   * Queue operations that are tag tree changes (WEB-41), named as the
   * parameter they write. A removal is LINK or SEEALSO with a '!' target.
   */
  const TREE_OPS = new Set(['REMAP', 'LINK', 'TAGRENAME', 'SEEALSO']);
  /** Shown for a tag tree change queued from data older than the library (WEB-48). */
  const OLD_TREE_NOTE = 'The library has changed since this page\'s data was built, so the tag tree may ' +
    'be different now: check this change, or unqueue it and reload the page with current data first';
  /** Queue operations that are COPY or MOVE blocks, which need a target library. */
  const SEND_OPS = new Set(['COPY', 'MOVE']);
  /**
   * Order of operation blocks in a manifest, after every tag change. GIF
   * exports come first, while every image is still in the library under
   * the hash queued. Refetches come last: they give images new hashes, and
   * the import settings a user may uncomment before them (WEB-27) stay set
   * to the end of the file.
   */
  const OP_ORDER = ['MAKEGIF', 'COPY', 'MOVE', 'REMOVE', 'REFETCH'];
  /**
   * The import settings a refetch lists, commented out, for the user to
   * change (WEB-27), in order; BUILDWEB records their values.
   */
  const IMPORT_SETTINGS = ['MAXEDGE', 'SHRINK', 'SHRINKTRIGGER', 'SHRINKMINSAVE', 'SHRINKMINQUAL',
    'SHRINKMINPSNR', 'FLATTEN', 'MAXVIDEDGE', 'SHRINKVID', 'SHRINKVIDPSNR', 'REFETCHPSNR'];
  /** Target written in COPY and MOVE blocks, for the user to replace. SIL refuses it. */
  const SEND_PLACEHOLDER = 'update/this/path/to/your/desired/destination/library';
  /** Upper edge of the file size histogram's first bin, in bytes; each next one doubles (WEB-10). */
  const HIST_FIRST = 16 * 1024;
  /** The statistics' kinds (kindOf), in the order a histogram bar stacks them, with their words. */
  const STAT_KINDS = [['images', 'images'], ['video', 'video'], ['audio', 'audio']];

  const data = window.SIL_DATA;
  /** The library's folder: from the page's own location, which is right on any machine. */
  const libraryPath = location.protocol === 'file:'
    ? decodeURIComponent(location.pathname).replace(/\/[^/]*$/, '')
    : (data && data.library) || '';
  const storeKey = 'websil:' + libraryPath;
  /** Where the tags recently added are kept, for the right-click menu. */
  const recentKey = 'websil:recent:' + libraryPath;
  /** Where the pinned tags are kept (WEB-52), apart from the queue. */
  const pinKey = 'websil:pins:' + libraryPath;
  /** Recent tags the right-click menu lists. */
  const RECENT_MAX = 15;
  /** The pinned tags pane's least width, for its header, in CSS pixels. */
  const PANE_LEAST = 130;
  /** Between the context menu and that pane, in CSS pixels. */
  const PANE_GAP = 6;
  /** Pinning a tag's children (WEB-52) asks first if it would add more pins than this. */
  const PIN_ASK_OVER = 20;
  /** The tree menu's entries that pin and unpin (pinOps), by operation. */
  const PIN_OPS = new Set(['PIN', 'UNPIN', 'PINKIDS', 'UNPINKIDS']);
  /** The width of a part that drags the context menu kept in the window (WEB-53), in CSS pixels. */
  const REACH = 40;
  /** Recent tags kept, so that RECENT_MAX are left to list without the pinned ones. */
  const RECENT_KEEP = 100;
  /**
   * Time zone for times the page writes. Browsers that resist
   * fingerprinting (eg Firefox's privacy.resistFingerprinting, Tor,
   * LibreWolf) hide theirs behind a zone at UTC+0 (UTC, or Atlantic/Reykjavik
   * shown as GMT), so a browser at UTC+0 uses the zone of the computer that
   * built the page instead. undefined is the browser's own.
   */
  const TIME_ZONE = (() => {
    const built = data && data.timeZone;
    if (!built || new Date().getTimezoneOffset() !== 0) return undefined;
    try { new Intl.DateTimeFormat(undefined, { timeZone: built }); return built; } catch (e) { return undefined; }
  })();

  /**
   * One stored image.
   * @typedef {Object} Img
   * @property {string} hash  - SHA1 of the stored file, its SIL name
   * @property {string} ext   - Stored suffix, eg jpg
   * @property {number} bytes - File size
   * @property {?string} date - Day added, YYYY-MM-DD, from the date tag
   * @property {string[]} tags - Tag paths, eg Animal/Dog
   * @property {string} name - User-set name (REQ-16), '' if none
   * @property {string} num  - Its number among images sharing the name, eg
   *   '2' for links named Duck~2; '' if the name isn't shared
   * @property {Set<string>} anc - Lowercased tags and all their ancestors, for filtering
   * @property {Set<string>} own - Lowercased tags, without ancestors, for exact (=) filters
   * @property {string} src   - Path from the page to the file
   * @property {boolean} video - Plays as a video
   * @property {boolean} audio
   * @property {?AudioMeta} meta - An audio file's metadata; null for others
   * @property {string} [px] - Dimensions in pixels, eg 1000x520, once the full
   *   window view has loaded it
   * @property {number} rand  - Position in the random order; see shuffle
   * @property {?Cluster} cluster - The similar images it is among (WEB-49)
   * @property {Pair[]} alike - Its pairs, the surest and closest first (WEB-49)
   * @property {string[]} [texts] - What text filters search, once asked for;
   *   see searchedTexts
   */

  /**
   * Images joined by pairs of similar images, directly or through others
   * (WEB-49, REQ-20).
   * @typedef {Object} Cluster
   * @property {number} rank  - The place in PAIR_METRICS of its surest pair's metric
   * @property {number} score - Its best score by that metric
   */
  /**
   * One of an image's pairs of similar images.
   * @typedef {Object} Pair
   * @property {Img} im        - The other image
   * @property {string} metric - One of PAIR_METRICS
   * @property {number} score
   */
  /** Metrics pairs are recorded with (REQ-20), surest first, as their scores can't be compared. */
  const PAIR_METRICS = ['PSNR', 'CROP', 'FINGERPRINT'];
  /** @type {RegExp[]} What matches the library's DUPETAG tags, as tagKey gives them (loadDupeTags). */
  const dupeTags = [];
  /** Most pairs a tooltip or the info line lists. */
  const PAIRS_LISTED = 5;

  /**
   * A text filter (WEB-47).
   * @typedef {Object} TextFilter
   * @property {string} text  - As typed, without the '!' or '~' before it
   * @property {boolean} tags - Search tags too ('~')
   * @property {boolean} not  - Leave out the files it matches ('!')
   */

  /**
   * An audio file's metadata, from web/audioData.js (WEB-34). Text is ''
   * and numbers null where the file has no value.
   * @typedef {Object} AudioMeta
   * @property {string} title
   * @property {string} artist
   * @property {string} albumArtist
   * @property {string} album
   * @property {?number} disc
   * @property {?number} discs - Number of discs, where the file says
   * @property {?number} track
   * @property {string} genre
   * @property {?number} year
   * @property {?number} seconds - Length, whole seconds
   * @property {string} art - Path from the page to its cover, '' if none
   * @property {string} composer
   * @property {?number} published - Published Year (TAG-05)
   * @property {?number} original - Original Year
   * @property {string} source - Where it was bought, eg Amazon (TAG-05's Source)
   */
  /** @type {AudioMeta} An audio file's metadata when audioData.js has none. */
  const NO_META = Object.freeze({
    title: '', artist: '', albumArtist: '', album: '', disc: null, discs: null,
    track: null, genre: '', year: null, seconds: null, art: '',
    composer: '', published: null, original: null, source: '',
  });
  /** @type {Img[]} */
  let images = [];
  /** @type {Map<string, Img>} Images by hash. */
  const imageByHash = new Map();
  /**
   * @type {Img[]} Images passing the filters, each once, in sort order: for
   * Similar, that of the sort beneath it, as layOut gathers the clusters.
   */
  let matched = [];
  /**
   * @type {Img[]} Images as laid out: matched, with clusters gathered in
   * Similar sort, or in By Tag layout, matched
   * under each tag, so an image may appear more than once. Tiles, the
   * selection range and the full window view count positions in this.
   */
  let view = [];
  /**
   * @type {Map<number, {label: string, n: number, none: boolean}>} By Tag
   * headers, by the view position they come before: the tag, the images it
   * has itself, and whether it stands for untagged images.
   */
  let sections = new Map();
  /** @type {Map<number, {cls: string, text: string}>} In Similar sort, the cluster bars' classes and scores, by view position. */
  let clusterBars = new Map();
  let rendered = 0;
  /** The library's tags and aliases, with their image counts. */
  let libraryVocab = [];
  /** Vocabulary for autocomplete: libraryVocab, then new tags in queued changes. */
  let vocab = [];
  /**
   * Lowercased tag path -> images having it or a tag below it, LINK
   * aliases below it followed (filterKeys).
   */
  const tagCount = new Map();
  /** Lowercased tag path -> images having that tag itself. */
  const ownCount = new Map();
  /** Lowercased tag path -> the path as the library spells it. */
  const tagSpelling = new Map();
  /** Lowercased LINK alias path -> the tag path it points to. */
  const aliasTarget = new Map();
  /** Lowercased REMAP source -> the tag path it is applied as. */
  const remapTarget = new Map();
  /** Lowercased tag path as typed -> tagKey's answer, as it is asked often. */
  const tagKeys = new Map();
  /** Lowercased tag path -> filterKeys' answer. */
  const filterKeySets = new Map();

  const state = {
    include: [], exclude: [], dateFrom: '', dateTo: '',
    /** @type {TextFilter[]} In the order added. */
    texts: [],
    sizeMin: null, sizeMax: null, type: '', sort: 'date-desc', onlySelected: false,
    // The sort Album or Similar is laid over (WEB-16); unused by the others
    sortUnder: 'date-desc',
  };
  /** @type {Set<string>} The albums known to have two or more discs (WEB-35), as albumKey gives them. */
  const multiDisc = new Set();
  /** @type {Map<string, number>} Day -> images added then that pass every filter but the dates. */
  let dayCounts = new Map();
  /** Whether Add To has been clicked, showing the `to` picker while it is empty. */
  let addingTo = false;
  /** The date field the calendar sets, dateFrom or dateTo. */
  let calField = 'dateFrom';
  /** The first day of the month the calendar shows, YYYY-MM-01. */
  let calMonth = '';
  /** Images in a day from which the calendar's dots stop growing. */
  const DOT_MAX = 50;
  /** Where per-browser display settings are kept, for every library. */
  const PREFS_KEY = 'websil:prefs';
  /**
   * Per-browser display settings: fit (tiles), layout, gather, theme, the
   * 1:1 pixel ratio, and viewTree, the tag tree open in the full window view.
   * As this tab loaded or set them: another tab may have saved others since
   * (WEB-48), which readPrefs gives. Changed only by savePref.
   */
  let prefs = {};
  /**
   * Gather tags (WEB-22): tag tree clicks add required tags, rather than
   * replace them. From prefs, unless the page's address says otherwise.
   */
  let gather = false;
  /** Themes the theme button steps through, with its icon and name for each. */
  const THEMES = {
    auto: { icon: 'i-auto', name: 'System' },
    dark: { icon: 'i-moon', name: 'Dark' },
    light: { icon: 'i-sun', name: 'Light' },
  };
  /**
   * WEBACCENT colors by name: the shade for the dark theme, then the light.
   * Keep the names in step with _silAccentNames in src/params.sh.
   */
  const ACCENTS = {
    blue: ['#6ea8fe', '#2563eb'],
    teal: ['#2dd4bf', '#0f8a7c'],
    green: ['#6dd38a', '#1f8a43'],
    amber: ['#f5b544', '#b25f00'],
    violet: ['#a78bfa', '#6d4fd6'],
    rose: ['#fb7185', '#c0264a'],
  };
  /** @type {Set<string>} Selected image hashes. */
  const selected = new Set();
  let selecting = false;
  /** Whether anything was selected at the last updateSelBar, to open the bar on a first selection. */
  let hadSelection = false;
  /** When the toolbar last changed height (performance.now()), moving the grid under it. */
  let barResizedAt = -Infinity;
  let lastClicked = -1;
  /** Tags typed in the selection bar, waiting for Add or Remove. */
  let editTags = [];
  /** @type {?string} Title picked there, waiting for Add: '' clears titles, null for none. */
  let editTitle = null;
  /**
   * Queued changes, in order. Operations (OP_TAGS) have no tags, and note
   * when they were queued (epoch seconds), to compare with the data's
   * build. A REFETCH queued by an earlier version may give a SHRINK for
   * its images, in KB ('' for the library's own). NAME names one image (REQ-16), '' removing its name.
   * A REMOVE may give in `to` the hash of the image kept in place of its own,
   * which takes their sources (WEB-50).
   * Tag tree changes (TREE_OPS, WEB-41) have no tags or hashes: see
   * TreeChange.
   * A copy of the queue saved in the browser, which every tab of the library
   * shares (WEB-48): syncQueue refreshes it before each use.
   * @type {({op: ('TAG'|'UNTAG'|'NAME'|'COPY'|'MOVE'|'REMOVE'|'REFETCH'|'MAKEGIF'),
   *     tags: string[], hashes: string[], at: ?number, shrink: ?string, name: ?string, to: ?string}|TreeChange)[]}
   */
  let pending = [];
  let pendingHashes = new Set();
  /** The saved queue's text as this tab last read or wrote it, null for none. */
  let queueSeen = null;
  /**
   * Changes taken off the queue as their files left the library (WEB-48), saved
   * with it until the user dismisses their notice. Only a record: the change
   * in words, eg 'add Animal/Dog', and the files it was for.
   * @type {{change: string, hashes: string[]}[]}
   */
  let lost = [];
  /** The lost changes the notice lists, as JSON, so it is redrawn only for others. */
  let lostShown = '[]';
  /** What else is saved beside the queue, kept when saving it, eg by a newer WebSIL. */
  let queueRest = {};
  /** The browser refused this tab's last save, so its copy is newer than the saved queue. */
  let queueUnsaved = false;
  let lbIndex = -1;
  /** How long after Discard is confirmed to look for other tabs' saves, in ms. */
  const DISCARD_WAIT = 50;
  /** Slideshow delays offered, in seconds; `,` and `.` move along these. */
  const SLIDE_DELAYS = [1, 3, 5, 10, 15, 30, 60];
  const SLIDE_DEFAULT = SLIDE_DELAYS.indexOf(5);
  /** Keys that move through the full window view (WEB-04), and which way. */
  const STEP_KEYS = {
    ArrowRight: 1, ArrowDown: 1, PageDown: 1,
    ArrowLeft: -1, ArrowUp: -1, PageUp: -1,
  };
  let slideDelay = SLIDE_DEFAULT;
  /** Timer for the next slide, or null when the lightbox is manual. */
  let slideTimer = null;
  /**
   * Lightbox zoom levels, in the order + steps through them, each giving
   * the scale for an image's natural size in a window of the given size.
   * 1:1 is in screen pixels, which a HiDPI display has several of per CSS
   * pixel (pixelRatio).
   */
  const ZOOMS = [
    { name: 'Fit all', scale: (w, h, vw, vh) => Math.min(vw / w, vh / h) },
    { name: 'Fit edge', scale: (w, h, vw, vh) => Math.max(vw / w, vh / h) },
    { name: '1:1', scale: () => 1 / pixelRatio().ratio },
  ];
  /** Screen pixels per page pixel that P steps through, after the default. */
  const PIXEL_RATIOS = [1, 1.25, 1.5, 2];
  let zoom = 0;
  /** The point of the image at the window's centre, as fractions of its width and height. */
  let panX = 0.5;
  let panY = 0.5;
  /**
   * The lightbox image as last placed: its shown size, and whether it is
   * wider or taller than the window. Null for a video or an image not loaded.
   * @type {?{w: number, h: number, cropX: boolean, cropY: boolean}}
   */
  let lbPlace = null;
  /** Lightbox info line levels, in the order I steps through them. */
  const INFO_MODES = ['minimal', 'extended', 'hidden'];
  let infoMode = 0;
  /** Tags recently added from this browser, most recent first. */
  let recentTags = [];
  /**
   * Pinned tags (WEB-52), by full path, each once whatever its case. A copy
   * of those saved in the browser, which every tab of the library shares:
   * change them only with changePins.
   * @type {string[]}
   */
  let pins = [];
  /** The saved pins' text as this tab last read or wrote it, null for none. */
  let pinsSeen = null;
  /**
   * Pins changed here that the browser refused to save, by lowercased path,
   * applied over the saved ones until a save succeeds.
   * @type {Map<string, {tag: string, on: boolean}>}
   */
  const pinsUnsaved = new Map();
  /** @type {string[]} Hashes of the images the right-click menu would tag. */
  let menuHashes = [];
  /** @type {?Img} The image right-clicked, which the menu can open in a new tab. */
  let menuImage = null;
  /** What the tag menu's name box last showed of the queue: text still the same is not queued. */
  let menuName = '';
  /** Whether the images the tag menu names had different names when the box last showed the queue. */
  let menuMixed = false;
  /** The view position of the tile right-clicked, or of the full window view's image. */
  let menuIndex = -1;
  /** Whether the tag menu has been dragged since it opened (WEB-53), so it stays where it was put. */
  let menuDragged = false;
  /** @type {?{x: number, y: number}} While the tag menu is dragged, the pointer's place from its corner. */
  let menuGrab = null;
  /** Lists the tag menu's autocomplete anew, if open, as its images or place changed. */
  let refreshMenuComplete = () => {};
  /** @type {?TreeEntry} The tag tree entry the tree menu acts on (WEB-40). */
  let treeEntry = null;
  /** The tree menu's operation whose box is open, eg 'MAP'; '' for none. */
  let treeOp = '';
  /** The tree box's text as last typed, which a pick from its list clears. */
  let treeTyped = '';
  /** The text the tree box opened with, about which nothing is said. */
  let treePrefill = '';
  /**
   * Whether the tree box's Link Name was typed in, so no longer follows its
   * target (LINK's 'Add link as child', WEB-40).
   */
  let treeNameTyped = false;
  /** Where the tree menu was opened, to place it again as it grows. */
  let treeAt = { x: 0, y: 0 };
  /**
   * What the chip menu (WEB-52) acts on, null while it is closed: the tag; the
   * files its first entry changes, or null for Pin alone; what its entries
   * last showed, whether the tag is on for all of those (chipChange) and
   * whether it is pinned; and the element that had the focus before.
   * @type {?{tag: string, hashes: ?string[], on: boolean, pinned: boolean, back: ?Element}}
   */
  let chipMenu = null;
  /** A left click closed a menu; the click it ends shouldn't act too. */
  let swallowClick = false;
  /** Last pointer position, where / opens the tag menu in the lightbox. Null until it moves. */
  let pointer = null;
  /**
   * The player (WEB-37) and its playlist (WEB-38). Its audio element is the
   * only source of truth for playing, the time and the volume; this holds
   * what the element can't: the files, where the player was dragged to
   * (its nearest corner and the distances from it, null for the bottom
   * right), whether the info is pinned, and files failed in a row.
   * @type {{list: Img[], at: number, isList: boolean, pinned: boolean,
   *     spot: ?{h: string, x: number, v: string, y: number}, failed: number}}
   */
  const player = { list: [], at: -1, isList: false, pinned: false, spot: null, failed: 0 };
  /** Whether the Media Session's actions have been given, which is done once. */
  let mediaWired = false;
  /** Show the volume slider for a moment, as a volume key does; set by wirePlayer. */
  let flashVolume = () => {};

  // ---------------------------------------------------------------- data

  /**
   * Read SIL_AUDIO (web/audioData.js, WEB-34) into each audio file's
   * metadata, its lists' numbers resolved. Data built before audio was
   * shown has none, and its audio files have only what SIL_DATA holds.
   * @returns {Map<string, AudioMeta>} Metadata by ID
   */
  function loadAudio() {
    const byId = new Map();
    const a = window.SIL_AUDIO;
    if (!a) return byId;
    const pick = (list, n) => (n === null ? '' : list[n] ?? '');
    // Data built before field tags (WEB-33) ends at the art
    for (const [id, title, artist, albumArtist, album, disc, discs, track, genre, year, seconds, art,
      composer = null, published = null, original = null, source = null] of a.audio) {
      byId.set(id, {
        title: title ?? '', artist: pick(a.artists, artist), albumArtist: pick(a.artists, albumArtist),
        album: pick(a.albums, album), disc, discs, track, genre: pick(a.genres, genre), year, seconds,
        art: art === null ? '' : 'web/cache/art/' + a.art[art],
        composer: pick(a.artists, composer), published, original, source: pick(a.sources || [], source),
      });
    }
    return byId;
  }

  /**
   * What tells one album from another: its name and its album artist (else
   * artist), ignoring case.
   * @param {AudioMeta} m
   * @returns {string}
   */
  function albumKey(m) {
    return (m.album + '\n' + (m.albumArtist || m.artist)).toLowerCase();
  }

  /**
   * Whether a file by itself shows its album has two or more discs: 1/2, or
   * 2 with no total.
   * @param {AudioMeta} m
   * @returns {boolean}
   */
  function saysMultiDisc(m) {
    return m.disc !== null && ((m.discs ?? 0) >= 2 || m.disc >= 2);
  }

  /**
   * Expand SIL_DATA into Img records and count tags.
   * @returns {void}
   */
  function loadData() {
    const names = data.tags;
    const audio = loadAudio();
    loadFields();
    data.tags.forEach((t) => tagSpelling.set(t.toLowerCase(), t));
    data.aliases.forEach(([a, target]) => aliasTarget.set(a.toLowerCase(), target));
    // Data built before remaps were recorded has none
    (data.remaps || []).forEach(([src, target]) => remapTarget.set(src.toLowerCase(), target));
    images = data.images.map(([hash, ext, bytes, date, tagNums, stem = '']) => {
      const tags = tagNums.map((n) => names[n]);
      const anc = new Set();
      for (const t of tags) {
        const parts = t.toLowerCase().split('/');
        for (let i = 1; i <= parts.length; i++) anc.add(parts.slice(0, i).join('/'));
      }
      anc.forEach((a) => tagCount.set(a, (tagCount.get(a) || 0) + 1));
      const own = new Set(tags.map((t) => t.toLowerCase()));
      own.forEach((t) => ownCount.set(t, (ownCount.get(t) || 0) + 1));
      // A name can't hold '~', so it only ever comes before a number
      const [name, num = ''] = stem.split('~');
      return {
        hash, ext, bytes, date, tags, anc, own, name, num,
        src: `images/${hash.slice(0, 2)}/${hash}.${ext}`,
        video: VIDEO_EXT.has(ext),
        audio: AUDIO_EXT.has(ext),
        // Audio only: missing from audioData.js, eg data built by an older SIL
        meta: AUDIO_EXT.has(ext) ? audio.get(hash) || { ...NO_META } : null,
        rand: 0,
        cluster: null,
        alike: [],
      };
    });
    loadClusters();
    images.forEach((im) => imageByHash.set(im.hash, im));
    for (const im of images) if (im.audio && im.meta.album && saysMultiDisc(im.meta)) multiDisc.add(albumKey(im.meta));
    countLinked();
    shuffle();
    libraryVocab = names.map((t) => ({ label: t, target: t, count: tagCount.get(t.toLowerCase()) || 0 }));
    for (const [alias, target] of data.aliases) {
      libraryVocab.push({ label: alias, target, alias: true, count: tagCount.get(target.toLowerCase()) || 0 });
    }
    addRemapSources();
    loadDupeTags();
  }

  /**
   * Gather the images in pairs (WEB-49) into clusters: pairs sharing an
   * image are in the same one, without limit. Data built by an older SIL
   * has no pairs.
   * @returns {void}
   */
  function loadClusters() {
    const pairs = data.pairs || [];
    /** @type {Map<number, number>} Image number -> one nearer its cluster's top, which is its own. */
    const above = new Map();
    const top = (n) => {
      while (above.get(n) !== n) { above.set(n, above.get(above.get(n))); n = above.get(n); }
      return n;
    };
    for (const [a, b] of pairs) {
      for (const n of [a, b]) if (!above.has(n)) above.set(n, n);
      above.set(top(a), top(b));
    }
    /** @type {Map<number, Cluster>} Clusters by their top image's number. */
    const clusters = new Map();
    for (const [a, , metric, score] of pairs) {
      const rank = PAIR_METRICS.indexOf(metric), c = clusters.get(top(a));
      if (!c) clusters.set(top(a), { rank, score });
      else if (rank < c.rank || (rank === c.rank && score > c.score)) Object.assign(c, { rank, score });
    }
    for (const n of above.keys()) images[n].cluster = clusters.get(top(n));
    for (const [a, b, metric, score] of pairs) {
      images[a].alike.push({ im: images[b], metric, score });
      images[b].alike.push({ im: images[a], metric, score });
    }
    for (const n of above.keys()) {
      images[n].alike.sort((p, q) => PAIR_METRICS.indexOf(p.metric) - PAIR_METRICS.indexOf(q.metric) || q.score - p.score);
    }
  }

  /**
   * Read the library's DUPETAG (WEB-50), which may be several tags. A field
   * in one matches any text in its level, as SIL may have filled it from
   * another image. One with only fields is left out: any tag would match.
   * @returns {void}
   */
  function loadDupeTags() {
    for (const given of (data.importSettings?.DUPETAG || '').split(',')) {
      const tag = isFieldTag(given) ? parseRule(given).rule : cleanTag(given);
      // Around each group of fields, eg @Title|@BaseName|None
      const literal = tagKey(tag).split(/@[a-z0-9]+(?:\|@[a-z0-9]+)*(?:\|[^/]*)?/);
      if (!/[\p{L}\p{Nd}]/u.test(literal.join(''))) continue;
      dupeTags.push(new RegExp(`^${literal.map((t) => t.replace(/[^\p{L}\p{Nd} /]/gu, '\\$&')).join('[^/]+')}$`));
    }
  }

  /**
   * Whether a tag is the library's DUPETAG, or one of them.
   * @param {string} tag
   * @returns {boolean}
   */
  function isDupeTag(tag) {
    return dupeTags.some((re) => re.test(tagKey(tag)));
  }

  /**
   * How alike a pair of images is, as shown to the user (WEB-49).
   * @param {Pair} pair
   * @returns {string} eg 'PSNR 33.9 dB', 'Crop 96.3%'
   */
  function scoreText({ metric, score }) {
    const n = score.toFixed(1);
    if (metric === 'PSNR') return `PSNR ${n} dB`;
    return `${metric === 'CROP' ? 'Crop' : 'Fingerprint'} ${n}%`;
  }

  /**
   * An image's pairs, each with its score and the other image, for its
   * tooltip and info line.
   * @param {Img} im
   * @returns {string[]} eg ['PSNR 33.9 dB: Duck in a Tuxedo']; at most
   *   PAIRS_LISTED, then how many more there are
   */
  function pairLines(im) {
    const lines = im.alike.slice(0, PAIRS_LISTED).map((p) => `${scoreText(p)}: ${fileLabel(p.im)}`);
    if (im.alike.length > PAIRS_LISTED) lines.push(`and ${im.alike.length - PAIRS_LISTED} more`);
    return lines;
  }

  /**
   * Recount the tags that hold LINK aliases at any depth, as a filter on
   * them matches the aliases' targets too (filterKeys).
   * @returns {void}
   */
  function countLinked() {
    const holders = new Set();
    for (const a of aliasTarget.keys()) {
      const parts = a.split('/');
      for (let i = 1; i < parts.length; i++) holders.add(parts.slice(0, i).join('/'));
    }
    for (const key of holders) {
      const match = termMatcher(key);
      tagCount.set(key, images.reduce((c, im) => c + (match(im) ? 1 : 0), 0));
    }
  }

  /**
   * Let autocomplete find a tag by the REMAP sources that become it: with
   * REMAP 'Animal/Bunny -> Animal/Rabbit', typing 'bun' offers
   * Animal/Rabbit. A source is given (as 'via') to the entry for the tag it
   * resolves to by tagKey, and, with its levels in place of the target's,
   * to the tags below that, eg Animal/Bunny/Lop to Animal/Rabbit/Lop. A
   * target no image has yet gets an entry, so it can be offered too; either
   * way each tag stays one entry, however many sources lead to it.
   * @returns {void}
   */
  function addRemapSources() {
    const byKey = new Map();
    libraryVocab.forEach((v) => { if (!v.alias) byKey.set(v.label.toLowerCase(), v); });
    for (const [src, target] of data.remaps || []) {
      const key = tagKey(src);
      if (!byKey.has(key)) {
        const label = tagSpelling.get(key) || target;
        const v = { label, target: label, count: tagCount.get(key) || 0 };
        libraryVocab.push(v);
        byKey.set(key, v);
      }
      for (const [k, v] of byKey) {
        if (k === key || k.startsWith(key + '/')) (v.via ||= []).push(src + v.label.slice(key.length));
      }
    }
  }

  /**
   * Rebuild the autocomplete vocabulary: the library's tags, plus tags
   * that queued changes would add, so a new tag can be picked again.
   * @returns {void}
   */
  function refreshVocab() {
    // A queued REMAP source is offered already, as the tag it becomes
    const known = new Set(libraryVocab.flatMap((v) => [v.label, ...(v.via || [])]).map((n) => n.toLowerCase()));
    const queued = [];
    for (const p of pending) {
      if (p.op !== 'TAG') continue;
      // A field tag is a rule, not a tag the library could hold (WEB-33)
      for (const t of p.tags) {
        if (isFieldTag(t) || known.has(t.toLowerCase())) continue;
        known.add(t.toLowerCase());
        queued.push({ label: t, target: t, note: 'queued', count: 0 });
      }
    }
    vocab = libraryVocab.concat(queued);
  }

  /**
   * An image's name for display: enough of its hash to tell it apart from
   * every other image in the library (BUILDWEB's prefix), plus two
   * characters. Everything else, eg manifests, uses the full hash.
   * @param {string} hash
   * @returns {string} eg "0060d...", or the full hash if it is no shorter
   */
  function shortHash(hash) {
    const n = (data.prefix || hash.length) + 2;
    return n < hash.length ? hash.slice(0, n) + '...' : hash;
  }

  /**
   * Parse a file size the way SIL does: 1024-based, a bare number is kilobytes.
   * @param {string} text - eg "500", "500kb", "1.5mb"
   * @returns {?number} Bytes, or null if blank or unreadable
   */
  function parseSize(text) {
    const m = /^\s*([\d.]+)\s*([kmg]?)b?\s*$/i.exec(text || '');
    if (!m || isNaN(parseFloat(m[1]))) return null;
    const unit = { '': 1024, k: 1024, m: 1024 ** 2, g: 1024 ** 3 }[m[2].toLowerCase()];
    return Math.round(parseFloat(m[1]) * unit);
  }

  /**
   * A count with its noun, so that one of them isn't '1 images'.
   * @param {number} n
   * @param {string} one - What one is called, eg 'image'
   * @param {string} [many] - What any other number are called
   * @returns {string} eg '1 image', '1,300 images'
   */
  function countOf(n, one, many = one + 's') {
    return `${n.toLocaleString()} ${n === 1 ? one : many}`;
  }

  /**
   * Human readable file size, 1024-based.
   * @param {number} bytes
   * @returns {string} eg "1.5 MB"
   */
  function humanSize(bytes) {
    const units = ['B', 'KB', 'MB', 'GB', 'TB'];
    let n = bytes, u = 0;
    while (n >= 1024 && u < units.length - 1) { n /= 1024; u++; }
    return (u === 0 || n >= 100 ? Math.round(n) : Number(n.toFixed(1))) + ' ' + units[u];
  }

  /**
   * Clean a typed tag to what SIL would accept: levels split on / or :,
   * whitespace squeezed to single spaces, unsupported characters dropped,
   * and an existing tag's spelling reused. A level starting like a SEEALSO
   * link's name makes the tag unusable, as SIL would ignore it.
   * @param {string} text
   * @param {boolean} [keepCase=false] - Keep the case typed, not an
   *     existing tag's, as for a TAGRENAME that changes only the case
   * @returns {string} The tag path, or '' if nothing usable remains
   */
  function cleanTag(text, keepCase = false) {
    const op = text.trim().toUpperCase();
    if (OP_TAGS[op]) return op;
    const levels = text.split(/[/:]/)
      .map((l) => [...l.replace(/\s+/g, ' ')].filter((c) => TAG_LEVEL_RE.test(c))
        .join('').replace(/ {2,}/g, ' ').trim())
      .filter(Boolean);
    if (levels.some((l) => l.toLowerCase().startsWith(SEE_ALSO_PREFIX.toLowerCase()))) return '';
    const path = levels.join('/');
    return (!keepCase && tagSpelling.get(path.toLowerCase())) || path;
  }

  /**
   * The tag folder SIL would use for a tag path, lowercased, to compare a
   * queued tag with an image's tags: REMAPs applied first, as SIL does when
   * reading TAG and UNTAG (the longest source matching the path or its
   * leading levels, repeated until none applies), then LINK aliases
   * followed level by level, as SIL finds tag folders.
   *   'Politics/Local', with LINK 'Politics -> Meme/Politics',
   *   -> 'meme/politics/local'
   * @param {string} tag - Tag path, eg 'Dog/Puppy'
   * @returns {string}
   */
  function tagKey(tag) {
    const typed = tag.toLowerCase();
    if (tagKeys.has(typed)) return tagKeys.get(typed);
    let path = tag;
    // A chain that doesn't loop uses each remap at most once
    for (let hops = 0; hops <= remapTarget.size; hops++) {
      const levels = path.split('/');
      let n = levels.length;
      while (n && !remapTarget.has(levels.slice(0, n).join('/').toLowerCase())) n--;
      if (!n) break;
      path = [remapTarget.get(levels.slice(0, n).join('/').toLowerCase()), ...levels.slice(n)].join('/');
    }
    const out = followAliases(path);
    tagKeys.set(typed, out);
    return out;
  }

  /**
   * The tag folder a tag path reaches, LINK aliases followed level by
   * level, as SIL finds tag folders. Remaps are not applied.
   *   'Politics/Local', with LINK 'Politics -> Meme/Politics',
   *   -> 'meme/politics/local'
   * @param {string} tag - Tag path, eg 'Politics/Local'
   * @returns {string} Lowercased folder path
   */
  function followAliases(tag) {
    let out = '';
    for (const level of tag.split('/')) {
      out = out ? `${out}/${level}` : level;
      out = aliasTarget.get(out.toLowerCase()) || out;
    }
    return out.toLowerCase();
  }

  /**
   * The tag folders a recursive filter on a tag matches images below: the
   * tag's own (followAliases), and the target of every LINK alias below
   * it, at any depth, and those targets' aliases in turn. With LINK
   * 'Pet/Dog -> Animal/Dog', a filter on Pet matches Animal/Dog. Each
   * folder is visited once, so aliases that loop back end there.
   * @param {string} tag - Tag path, any case
   * @returns {string[]} Lowercased folder paths, the tag's own first
   */
  function filterKeys(tag) {
    const typed = tag.toLowerCase();
    if (filterKeySets.has(typed)) return filterKeySets.get(typed);
    const keys = new Set();
    const visit = (key) => {
      if (keys.has(key)) return;
      keys.add(key);
      for (const [a, target] of aliasTarget) if (a.startsWith(key + '/')) visit(followAliases(target));
    };
    visit(followAliases(typed));
    const out = [...keys];
    filterKeySets.set(typed, out);
    return out;
  }

  /**
   * Whether a list of tags holds a tag, once both are resolved by tagKey.
   * @param {string[]} list - eg an image's tags
   * @param {string} tag
   * @returns {boolean}
   */
  function hasTag(list, tag) {
    const k = tagKey(tag);
    return list.some((x) => tagKey(x) === k);
  }

  // ------------------------------------------------------------ field tags

  /**
   * A tag field SIL supports (TAG-04, WEB-33), from SIL_AUDIO.fields.
   * @typedef {Object} Field
   * @property {string} name - As SIL spells it, eg 'Album Artist'
   * @property {string} req - As requested, without spaces, eg 'AlbumArtist'
   * @property {Set<string>} kinds - Kinds of file it applies to: Image, Video, Audio
   */
  /** @type {Map<string, Field>} Fields by key, the requested name lowercased, as SIL keys them. */
  const fields = new Map();
  /** Other names a field can be requested by, as SIL's _silFieldAlias: key as typed -> field key. */
  const FIELD_ALIAS = new Map([['dirname', 'foldername']]);
  /** Lowercased source name -> field key, to suggest @Artist for @TPE1. */
  const fieldBySource = new Map();
  /** Rule text -> parseRule's answer, as previews ask often. */
  const parsedRules = new Map();
  /**
   * Rule text -> file -> previewRule's answer. What a preview reads (the
   * fields, the file's values, tagSpelling) is set once, at load, and the
   * tag menu asks for every recent tag, file and queue entry.
   * @type {Map<string, WeakMap<Img, Object>>}
   */
  const previews = new Map();
  const FAULT_AT = "'@' is a reserved character for extracted tags";
  const FAULT_BAR = "'|' is a reserved character for field fallback";
  /**
   * A character that can be part of a word, so an '@' after it starts no
   * field: SIL's [[:alnum:]] under C.UTF-8, any letter or decimal digit.
   */
  const WORD_CHAR_RE = /[\p{L}\p{Nd}]/u;

  /**
   * Read the supported fields from SIL_AUDIO (web/audioData.js). Data
   * built before field tags has none, and every field is then refused.
   * @returns {void}
   */
  function loadFields() {
    for (const [name, kinds, sources] of window.SIL_AUDIO?.fields || []) {
      const req = name.replace(/ /g, '');
      const key = req.toLowerCase();
      fields.set(key, { name, req, kinds: new Set(kinds) });
      for (const src of sources) if (!fieldBySource.has(src.toLowerCase())) fieldBySource.set(src.toLowerCase(), key);
    }
  }

  /**
   * The key of a field as typed, in any case, or by another name for it.
   * @param {string} name - eg 'DirName', without the '@'
   * @returns {string} eg 'foldername'; may be no field's key
   */
  function fieldKey(name) {
    const key = name.toLowerCase();
    return FIELD_ALIAS.get(key) || key;
  }

  /**
   * Whether a queued tag is a field tag (a rule SIL fills in per file)
   * rather than a tag path.
   * @param {string} tag
   * @returns {boolean}
   */
  function isFieldTag(tag) {
    return /[@|]/.test(tag);
  }

  /**
   * A file's kind as SIL's fileKind names it, for the fields that apply.
   * @param {Img} im
   * @returns {('Image'|'Video'|'Audio')}
   */
  function fileKindOf(im) {
    return im.audio ? 'Audio' : im.video ? 'Video' : 'Image';
  }

  /**
   * Whitespace made single spaces, trimmed, as SIL's squeezeSpaces does.
   * @param {string} text
   * @returns {string}
   */
  function squeeze(text) {
    return text.replace(/\s+/g, ' ').trim();
  }

  /**
   * Text with the characters a tag level can't hold removed (TAG-03), as
   * SIL's fieldCleanText does; spaces are kept, for the level to squeeze.
   * @param {string} text
   * @returns {string}
   */
  function levelChars(text) {
    return [...text].filter((c) => TAG_LEVEL_RE.test(c)).join('');
  }

  /**
   * A field's value for a file as WEB-34's data gives it, before cleaning:
   * a track given two digits, as SIL's audioTrack does.
   * @param {Img} im
   * @param {string} key - Field key
   * @returns {(string|null|undefined)} null if the file has none;
   *     undefined if the page can't know (Base Name, Folder Name and Domain
   *     Name come from where the file was loaded, which the page doesn't have)
   */
  function fieldRaw(im, key) {
    const m = im.meta;
    const num = (n) => (n === null || n === undefined ? null : String(n));
    const text = {
      title: 'title', artist: 'artist', albumartist: 'albumArtist', album: 'album',
      genre: 'genre', composer: 'composer', source: 'source',
    }[key];
    if (text) return m ? m[text] || null : null;
    switch (key) {
      case 'disc': return m ? num(m.disc) : null;
      case 'track': return m && m.track !== null ? String(m.track).padStart(2, '0') : null;
      case 'publishedyear': return m ? num(m.published) : null;
      case 'originalyear': return m ? num(m.original) : null;
      default: return undefined;
    }
  }

  /**
   * Parse one level of a field tag by TAG-04's rules, as SIL's
   * fieldFillText does: literal text, and groups of fields joined by '|',
   * the last perhaps a literal fallback.
   *   'Files - @Title|@BaseName' -> [{lit: 'Files - '}, {keys: ['title', 'basename'], fb: null}]
   * @param {string} level - Squeezed
   * @returns {{parts: Object[]}|{fault: string}} The parts, or why SIL
   *     would refuse it
   */
  function parseLevel(level) {
    const parts = [];
    const field = /^@([A-Za-z0-9]+)/;
    let rest = level, prev = '', m;
    while (rest) {
      if ((m = /^[^@|]+/.exec(rest))) {
        parts.push({ lit: levelChars(m[0]) });
        prev = m[0].slice(-1);
        rest = rest.slice(m[0].length);
        continue;
      }
      if (rest[0] === '|') return { fault: FAULT_BAR };
      // A field starts only after a character that can't be part of a word
      if (WORD_CHAR_RE.test(prev) || !(m = field.exec(rest))) return { fault: FAULT_AT };
      const keys = [];
      let fb = null;
      for (;;) {
        const key = fieldKey(m[1]);
        if (!fields.has(key)) {
          const hint = fieldBySource.get(key);
          return { fault: `@${m[1]} isn't a tag field` + (hint ? `. Did you mean @${fields.get(hint).req}?` : '') };
        }
        keys.push(key);
        rest = rest.slice(m[0].length);
        if (rest[0] !== '|') break;
        rest = rest.slice(1);
        if ((m = field.exec(rest))) continue;
        if (!rest) return { fault: FAULT_BAR };
        if (rest.includes('@')) return { fault: FAULT_AT };
        if (rest.includes('|')) return { fault: FAULT_BAR };
        // Unlike SIL, which would write an empty level, as '@Title|' is refused when read again
        fb = levelChars(rest);
        if (!squeeze(fb)) return { fault: 'its fallback has no characters allowed in tags' };
        rest = '';
        break;
      }
      prev = 'x';
      parts.push({ keys, fb });
    }
    return { parts };
  }

  /**
   * A field group as written, with SIL's spelling of each field.
   * @param {{keys: string[], fb: ?string}} part
   * @param {number} [from=0] - The first field to give
   * @returns {string} eg '@Title|@BaseName'
   */
  function groupText(part, from = 0) {
    return part.keys.slice(from).map((k) => '@' + fields.get(k).req).join('|') + (part.fb !== null ? '|' + part.fb : '');
  }

  /**
   * Check and clean a field tag as typed (TAG-04): levels split on '/' or
   * ':', spaces tidied, literal text cleaned as a new tag is, and fields
   * written with SIL's spelling, so '@ARTIST' and '@Artist' queue as one,
   * as do '@DirName' and '@FolderName'.
   * @param {string} text
   * @returns {{rule: string, levels: Object[][], fault: ?string}} The
   *     rule, its levels' parts, and why SIL would refuse it (null if not)
   */
  function parseRule(text) {
    if (parsedRules.has(text)) return parsedRules.get(text);
    const given = squeeze(text.normalize('NFC'));
    const levels = [];
    let fault = null;
    for (const raw of given.split(/[/:]/)) {
      const level = squeeze(raw);
      if (!level) continue;
      const p = parseLevel(level);
      if (p.fault) { fault = p.fault.startsWith('@') ? p.fault : `'${given}': ${p.fault}`; break; }
      levels.push(p.parts);
    }
    const cleaned = fault ? given : levels.map((parts) =>
      squeeze(parts.map((part) => ('lit' in part ? part.lit : groupText(part))).join(''))).filter(Boolean).join('/');
    // Cleaning can bring an '@' up against a word, as '@Disc.@Track' becomes
    // '@Disc@Track', which SIL refuses when it reads the manifest
    if (!fault && cleaned.split('/').some((level) => parseLevel(level).fault)) {
      fault = `'${given}': cleaned, it would be '${cleaned}', where a field follows a letter or digit; put a space before the field`;
    }
    const rule = fault ? given : cleaned;
    const out = { rule, levels, fault: fault || (rule ? null : 'it has no characters allowed in tags') };
    parsedRules.set(text, out);
    return out;
  }

  /**
   * What SIL will make of a field tag for one file (TAG-04), from WEB-34's
   * values: each field's value cleaned (NFC, characters tags can't hold
   * removed, spaces tidied), the first alternative with one, else a
   * literal fallback, else 'Unknown <Field>' from the first that applies.
   * A part the page can't know (fieldRaw) stays as written.
   * @param {string} rule - A field tag, as parseRule cleans it
   * @param {Img} im
   * @returns {{text: string, known: boolean, skip: ?string}} The tag (the
   *     library's spelling if it has it), whether every part was known, and
   *     for a file SIL leaves out (no field of a group applies to it, or a
   *     level comes out empty) the field to blame, or '' for an empty level;
   *     skip is null otherwise
   */
  function previewRule(rule, im) {
    if (!previews.has(rule)) previews.set(rule, new WeakMap());
    const known = previews.get(rule);
    if (!known.has(im)) known.set(im, previewUncached(rule, im));
    return known.get(im);
  }

  /**
   * previewRule's answer, worked out.
   * @param {string} rule
   * @param {Img} im
   * @returns {{text: string, known: boolean, skip: ?string}}
   */
  function previewUncached(rule, im) {
    const { levels, fault } = parseRule(rule);
    if (fault) return { text: rule, known: false, skip: '' };
    const kind = fileKindOf(im);
    let known = true;
    const out = [];
    for (const parts of levels) {
      let level = '';
      for (const part of parts) {
        if ('lit' in part) { level += part.lit; continue; }
        const applies = part.keys.filter((k) => fields.get(k).kinds.has(kind));
        if (!applies.length) return { text: rule, known: true, skip: fields.get(part.keys[0]).req };
        let v = null;
        for (const k of applies) {
          const raw = fieldRaw(im, k);
          if (raw === undefined) { v = undefined; level += groupText(part, part.keys.indexOf(k)); break; }
          v = raw === null ? '' : squeeze(levelChars(squeeze(raw.normalize('NFC'))));
          if (v) break;
        }
        if (v === undefined) known = false;
        else level += v || (part.fb !== null ? part.fb : 'Unknown ' + fields.get(applies[0]).name);
      }
      level = squeeze(level);
      // SIL ignores a tag with an empty level, with a warning
      if (!level) return { text: rule, known: true, skip: '' };
      out.push(level);
    }
    const text = out.join('/');
    return { text: known ? tagSpelling.get(text.toLowerCase()) || text : text, known, skip: null };
  }

  /**
   * Whether a file has a tag: a field tag by its preview.
   * @param {Img} im
   * @param {string} tag
   * @returns {?boolean} null for a field tag whose preview the page can't
   *     be sure of; false for one SIL leaves the file out of
   */
  function fileHasTag(im, tag) {
    if (!isFieldTag(tag)) return hasTag(im.tags, tag);
    const p = previewRule(tag, im);
    if (p.skip !== null) return false;
    return p.known ? hasTag(im.tags, p.text) : null;
  }

  /**
   * A tag's key for one file, to match queued tags: tagKey, or for a field
   * tag the tagKey of its preview where the page knows it, so a field tag
   * and the tag it gives a file are one tag there.
   * @param {Img} [im] - The file; without one, a field tag is its own text
   * @param {string} tag
   * @returns {string}
   */
  function keyFor(im, tag) {
    if (!isFieldTag(tag)) return tagKey(tag);
    const p = im && previewRule(tag, im);
    return p && p.known && p.skip === null ? tagKey(p.text) : '@' + tag.toLowerCase();
  }

  /**
   * A short label for a file in a list of previews: its title or name.
   * @param {Img} im
   * @returns {string}
   */
  function fileLabel(im) {
    return im.audio ? titleOf(im) : queuedName(im) || (im.name ? im.name + (im.num ? '~' + im.num : '') : shortHash(im.hash));
  }

  /**
   * A field tag's previews for some files, for a tooltip: one line each,
   * up to 10 files, then how many more.
   * @param {string} rule
   * @param {string[]} hashes
   * @returns {string}
   */
  function previewLines(rule, hashes) {
    const ims = hashes.map((h) => imageByHash.get(h)).filter(Boolean);
    const lines = [`${rule}, filled in by SIL from each file:`];
    for (const im of ims.slice(0, 10)) {
      const p = previewRule(rule, im);
      lines.push(`${p.skip === null ? p.text : 'left out'}  (${fileLabel(im)})`);
    }
    if (ims.length > 10) lines.push(`and ${(ims.length - 10).toLocaleString()} more`);
    return lines.join('\n');
  }

  /**
   * The note for a field tag in autocomplete: its preview for one file,
   * or how many values it gives several, and how many SIL leaves out.
   * @param {string} rule
   * @param {string[]} hashes - The files it would go to
   * @returns {string} eg '→ Artist/Pat Benatar/Best Shots', '→ 3 values, 2 left out'
   */
  function previewNote(rule, hashes) {
    const ims = hashes.map((h) => imageByHash.get(h)).filter(Boolean);
    if (!ims.length) return 'field tag';
    const values = new Set();
    let left = 0;
    for (const im of ims) {
      const p = previewRule(rule, im);
      if (p.skip === null) values.add(p.text); else left++;
    }
    const v = values.size === 1 ? '→ ' + [...values][0] : values.size ? `→ ${values.size.toLocaleString()} values` : '';
    if (!left) return v;
    if (!values.size) return ims.length === 1 ? 'SIL will leave this file out' : 'SIL will leave them all out';
    return `${v}, ${left.toLocaleString()} left out`;
  }

  /**
   * What a toast says of the files SIL will leave out of field tags (none
   * of a group's fields applies to them), or '' for none.
   * @param {string[]} tags - Tags being queued
   * @param {string[]} hashes
   * @returns {string} eg ' (SIL will leave out 2 images: @Artist isn't a field of images)'
   */
  function leftOutNote(tags, hashes) {
    const ims = hashes.map((h) => imageByHash.get(h)).filter(Boolean);
    const one = { Image: 'image', Video: 'video', Audio: 'audio file' };
    const many = { Image: 'images', Video: 'video', Audio: 'audio files' };
    const notes = [];
    for (const t of tags.filter(isFieldTag)) {
      const kinds = new Set();
      let n = 0, why = '';
      for (const im of ims) {
        const p = previewRule(t, im);
        if (p.skip === null) continue;
        n++;
        kinds.add(fileKindOf(im));
        why ||= p.skip;
      }
      if (!n) continue;
      const words = [...kinds].map((k) => many[k]).join(' or ');
      const noun = kinds.size > 1 ? (n === 1 ? 'file' : 'files') : (n === 1 ? one : many)[[...kinds][0]];
      notes.push(`SIL will leave out ${n.toLocaleString()} ${noun}` +
        (why ? `: @${why} isn't a field of ${words}` : ''));
    }
    return notes.length ? ` (${notes.join('; ')})` : '';
  }

  /**
   * The fields autocomplete offers after an '@' (WEB-33), for the files a
   * tag would go to: those matching what is typed of the name, the fields
   * the files have first, each with its value for one file or its share
   * of several; then those they lack, dimmed; then those that apply to
   * none of them, dimmed.
   * @param {string} typed - The name typed after '@', perhaps ''
   * @param {string[]} hashes
   * @returns {Object[]} Autocomplete entries, each with 'field' set to the requested name
   */
  function fieldEntries(typed, hashes) {
    const ims = hashes.map((h) => imageByHash.get(h)).filter(Boolean);
    const q = typed.toLowerCase();
    let list = [...fields.values()].filter((f) => f.req.toLowerCase().startsWith(q));
    if (!list.length) list = [...fields.values()].filter((f) => f.req.toLowerCase().includes(q));
    const groups = [[], [], []];
    for (const f of list) {
      const key = f.req.toLowerCase();
      const apply = ims.filter((im) => f.kinds.has(fileKindOf(im)));
      const entry = { label: '@' + f.req, field: f.req, count: 0 };
      if (!ims.length) { entry.note = f.name; groups[0].push(entry); continue; }
      if (!apply.length) {
        const kinds = [...f.kinds].map((k) => k.toLowerCase());
        entry.note = `${f.name}: ${kinds.join(' or ')} only`;
        entry.dim = true;
        groups[2].push(entry);
        continue;
      }
      const values = apply.map((im) => fieldRaw(im, key));
      if (values.includes(undefined)) { entry.note = `${f.name}: filled in by SIL`; groups[0].push(entry); continue; }
      const clean = values.map((v) => (v === null ? '' : squeeze(levelChars(squeeze(v.normalize('NFC'))))));
      const n = clean.filter(Boolean).length;
      entry.note = ims.length === 1 ? `${f.name}: ${clean[0] || 'none'}` : `${f.name} ${n}/${ims.length}`;
      entry.dim = !n;
      groups[n ? 0 : 1].push(entry);
    }
    return groups.flat();
  }

  /**
   * Quote text for a POSIX shell, for commands shown to the user.
   * @param {string} s
   * @returns {string}
   */
  function shellQuote(s) {
    return /^[\w./~-]+$/.test(s) ? s : `'${s.replace(/'/g, `'\\''`)}'`;
  }

  /**
   * Deal every image a new place in the random order. The order is kept
   * while filters change, so narrowing a filter doesn't reshuffle.
   * @returns {void}
   */
  function shuffle() {
    for (const im of images) im.rand = Math.random();
  }

  /**
   * The type filter's kind for a suffix (WEB-15).
   * @param {string} ext - eg 'mp3'
   * @returns {string} 'audio', 'video' (and animation) or 'images'
   */
  function kindOf(ext) {
    if (AUDIO_EXT.has(ext)) return 'audio';
    return ANIM_EXT.has(ext) ? 'video' : 'images';
  }

  /**
   * Whether the library has an audio file, so can be sorted by album.
   * @returns {boolean}
   */
  function hasAudio() {
    return images.some((im) => im.audio);
  }

  /**
   * Whether a sort is laid over another, which orders what it doesn't.
   * @param {string} sort - A sortSel value
   * @returns {boolean}
   */
  function isLaidOver(sort) {
    return sort === 'album' || sort === 'similar';
  }

  /**
   * Whether the library has what a sort needs, so it can be offered.
   * @param {string} sort - A sortSel value
   * @returns {boolean}
   */
  function canSort(sort) {
    if (sort === 'album') return hasAudio();
    return sort !== 'similar' || images.some((im) => im.cluster);
  }

  /**
   * Fill the type filter with the library's suffixes, under their kinds:
   * each kind the library holds, then its suffixes alphabetically,
   * indented. The indent is in the text, as Firefox and Chromium pad
   * options differently.
   * @returns {void}
   */
  function fillTypes() {
    const exts = [...new Set(images.map((im) => im.ext))].sort();
    for (const [kind, label] of KINDS) {
      const own = exts.filter((ext) => kindOf(ext) === kind);
      if (!own.length) continue;
      $('typeSel').append(new Option(label, kind));
      for (const ext of own) $('typeSel').append(new Option('\u2003\u2003' + ext, ext));
    }
  }

  // ------------------------------------------------------------ filtering

  /**
   * Rebuild the view from the filters and sort, and restart the grid.
   * @returns {void}
   */
  function applyFilters() {
    const s = state;
    const inc = s.include.map(termMatcher), exc = s.exclude.map(termMatcher);
    const texts = s.texts.map((t) => ({ match: textMatcher(t), not: t.not }));
    const anyDay = images.filter((im) =>
      inc.every((m) => m(im)) &&
      !exc.some((m) => m(im)) &&
      texts.every((t) => t.match(im) !== t.not) &&
      (s.sizeMin === null || im.bytes >= s.sizeMin) &&
      (s.sizeMax === null || im.bytes <= s.sizeMax) &&
      (!s.type || im.ext === s.type || kindOf(im.ext) === s.type) &&
      (!s.onlySelected || selected.has(im.hash)));
    dayCounts = new Map();
    for (const im of anyDay) if (im.date) dayCounts.set(im.date, (dayCounts.get(im.date) || 0) + 1);
    updateDaySteps();
    // `from` alone is that one day; `to` alone is every day up to it
    const last = s.dateTo || s.dateFrom;
    const view = last ? anyDay.filter((im) => im.date && im.date >= s.dateFrom && im.date <= last) : anyDay;
    const byHash = (a, b) => (a.hash < b.hash ? -1 : 1);
    const byDay = (a, b) => (a.date || '').localeCompare(b.date || '');
    // Named images first, by name ignoring case, then shared names by number
    const byName = (a, b) => (!a.name - !b.name) ||
      a.name.toLowerCase().localeCompare(b.name.toLowerCase()) || (Number(a.num) || 0) - (Number(b.num) || 0);
    // Within a day, named images come first in name order, so a sequence
    // (Step 01, Step 02 ...) keeps its order either way; the rest by hash
    // Missing text sorts last; Infinity - Infinity is NaN, which is falsy too
    const byText = (x, y) => (!x - !y) || x.toLowerCase().localeCompare(y.toLowerCase());
    const byNum = (x, y) => (x ?? Infinity) - (y ?? Infinity);
    const byAlbum = (a, b) => {
      const p = a.meta, q = b.meta;
      return byText(p.albumArtist || p.artist, q.albumArtist || q.artist) || byText(p.album, q.album) ||
        byNum(p.disc, q.disc) || byNum(p.track, q.track) || byName(a, b);
    };
    // Audio before images, so both orders apply each to its own kind
    const byKind = (a, b) => (b.audio - a.audio) || (a.audio ? byAlbum(a, b) : byName(a, b));
    // An album loaded in one day plays in album order (WEB-16)
    const byDate = (dir) => (a, b) => dir * byDay(a, b) || byKind(a, b) || dir * byHash(a, b);
    const orders = {
      'date-asc': byDate(1),
      'date-desc': byDate(-1),
      // Unnamed images last, in the default (Newest) order
      name: (a, b) => byName(a, b) || byDate(-1)(a, b),
      'size-asc': (a, b) => a.bytes - b.bytes || byHash(a, b),
      'size-desc': (a, b) => b.bytes - a.bytes || byHash(a, b),
      random: (a, b) => a.rand - b.rand,
    };
    // Laid over another sort, which orders whatever this leaves equal
    const albumFirst = (a, b) => {
      if (!a.audio || !b.audio) return b.audio - a.audio;
      const p = a.meta, q = b.meta;
      if (!p.album && !q.album) return byText(p.title || a.name, q.title || b.name);
      return byText(p.album, q.album) || byText(p.albumArtist || p.artist, q.albumArtist || q.artist) ||
        ((p.track === null) - (q.track === null)) ||
        (p.track === null ? 0 : (p.disc ?? 1) - (q.disc ?? 1) || p.track - q.track);
    };
    if (s.sort === 'album') view.sort((a, b) => albumFirst(a, b) || orders[s.sortUnder](a, b));
    // layOut then gathers the clusters, as each By Tag section has its own
    else view.sort(orders[s.sort === 'similar' ? s.sortUnder : s.sort]);
    matched = view;
    layOut();
    $('count').textContent = matched.length === images.length
      ? images.length.toLocaleString()
      : `${matched.length.toLocaleString()} / ${images.length.toLocaleString()}`;
    $('count').title = `${matched.length.toLocaleString()} of ${countOf(images.length, 'file')} shown`;
    $('shuffleBtn').hidden = s.sort !== 'random';
    updatePlayBtn();
    // The filter button shows a dot while any filter under it is set
    const set = [s.dateFrom || s.dateTo, s.sizeMin !== null || s.sizeMax !== null, s.type].filter(Boolean).length;
    $('filterDot').hidden = !set;
    $('filterSummary').textContent = set ? `${set} filter${set === 1 ? '' : 's'} set` : 'No filters set';
    renderChips();
    renderTreeMarks();
    resetGrid();
    if (!$('calendar').hidden) renderCalendar();
  }

  /**
   * Put images in Similar order (WEB-49): clusters first, the surest and
   * closest leading, each with its largest file first, then the other
   * images. Of a cluster with one image here, that image is with the others.
   * What this leaves equal keeps the order given. Adds the clusters' bars.
   * @param {Img[]} ims - In the order of the sort beneath
   * @param {number} at - The view position the first will have
   * @returns {Img[]}
   */
  function gatherClusters(ims, at) {
    /** @type {Map<Cluster, Img[]>} */
    const members = new Map();
    for (const im of ims) {
      if (!im.cluster) continue;
      if (!members.has(im.cluster)) members.set(im.cluster, []);
      members.get(im.cluster).push(im);
    }
    const place = new Map(ims.map((im, i) => [im, i]));
    const groups = [...members].filter(([, own]) => own.length > 1);
    for (const [, own] of groups) own.sort((a, b) => b.bytes - a.bytes);
    groups.sort(([c, a], [d, b]) => c.rank - d.rank || d.score - c.score || place.get(a[0]) - place.get(b[0]));
    const out = [];
    groups.forEach(([, own], g) => own.forEach((im, i) => {
      const cls = ['clusbar', g % 2 && 'other', !i && 'first', i === own.length - 1 && 'last'].filter(Boolean).join(' ');
      // None if its pairs are all with images not shown here
      const best = im.alike.find((p) => own.includes(p.im));
      clusterBars.set(at + out.length, { cls, text: best ? scoreText(best) : '' });
      out.push(im);
    }));
    const gathered = new Set(out);
    for (const im of ims) if (!gathered.has(im)) out.push(im);
    return out;
  }

  /**
   * Lay the matched images out as the layout setting asks, into view and
   * sections. Grid shows each once. By Tag gives each tag an image has
   * itself (not those above it) a section, holding its images in sort
   * order. Sections run depth first through the tag tree, each level's
   * tags sorted alphabetically ignoring case, so Animal comes before
   * Animal/Dog and Animal/Dog/Puppy before Animal/Zebra. A tag with no
   * images of its own has no section; untagged images come last. In Similar
   * sort, clusters are gathered in the grid, or in each section by itself.
   * @returns {void}
   */
  function layOut() {
    sections = new Map();
    clusterBars = new Map();
    const arrange = state.sort === 'similar' ? gatherClusters : (ims) => ims;
    if ($('layoutSeg').dataset.layout !== 'tags') { view = arrange(matched, 0); return; }
    /** @type {Map<string, {label: string, ims: Img[]}>} Sections by lowercased tag. */
    const byTag = new Map();
    const untagged = [];
    for (const im of matched) {
      if (!im.tags.length) untagged.push(im);
      for (const t of im.tags) {
        const key = t.toLowerCase();
        if (!byTag.has(key)) byTag.set(key, { label: t, ims: [] });
        byTag.get(key).ims.push(im);
      }
    }
    const byTree = (a, b) => {
      const la = a.split('/'), lb = b.split('/');
      for (let i = 0; i < Math.min(la.length, lb.length); i++) {
        if (la[i] !== lb[i]) return la[i].localeCompare(lb[i]) || (la[i] < lb[i] ? -1 : 1);
      }
      return la.length - lb.length;
    };
    const groups = [...byTag.keys()].sort(byTree).map((k) => byTag.get(k));
    if (untagged.length) groups.push({ label: 'Untagged', ims: untagged, none: true });
    view = [];
    for (const g of groups) {
      sections.set(view.length, { label: g.label, n: g.ims.length, none: !!g.none });
      // Not push(...ims): spreading a very large tag's images overflows the stack
      for (const im of arrange(g.ims, view.length)) view.push(im);
    }
  }

  /**
   * Split a filter term into its parts. A term is a lowercased tag path,
   * with '=' first for an exact match: the tag itself, not the tags below
   * it. The path may hold '*' wildcards (see termMatcher).
   * @param {string} term - eg 'animal', '=animal', 'animal/*'
   * @returns {{exact: boolean, path: string}}
   */
  function termParts(term) {
    return { exact: term.startsWith('='), path: term.replace(/^=/, '') };
  }

  /**
   * Compile a filter term into a test of an image. A plain path matches
   * the tag or any tag below it, LINK aliases below it followed
   * (filterKeys); an exact one only the tag itself. Each '*' matches any
   * characters, '/' included, so 'animal/*' is every tag below Animal, at
   * any depth; a pattern follows no aliases.
   * @param {string} term - See termParts
   * @returns {function(Img): boolean} True if the image matches
   */
  function termMatcher(term) {
    const { exact, path } = termParts(term);
    const tagsOf = (im) => (exact ? im.own : im.anc);
    if (!path.includes('*')) {
      if (exact) return (im) => im.own.has(path);
      const keys = filterKeys(path);
      if (keys.length === 1) return (im) => im.anc.has(keys[0]);
      return (im) => keys.some((k) => im.anc.has(k));
    }
    const re = new RegExp('^' + path.split('*').map((p) => p.replace(/[.+?^${}()|[\]\\]/g, '\\$&')).join('.*') + '$');
    return (im) => {
      for (const t of tagsOf(im)) if (re.test(t)) return true;
      return false;
    };
  }

  /**
   * A filter term as shown: '=' kept, the path spelled as the library
   * spells it.
   * @param {string} term
   * @returns {string} eg '=Animal'
   */
  function termLabel(term) {
    const { exact, path } = termParts(term);
    return (exact ? '=' : '') + (tagSpelling.get(path) || path);
  }

  /**
   * The tag a filter term names, spelled as the library or the queue spells
   * it, a LINK alias included.
   * @param {string} term
   * @returns {string} eg 'Animal'; '' for a pattern
   */
  function termTag(term) {
    const { path } = termParts(term);
    if (path.includes('*')) return '';
    return tagSpelling.get(path) || vocab.find((v) => v.label.toLowerCase() === path)?.label || path;
  }

  /**
   * The filter term naming a tag, in a list of terms, in either form.
   * @param {string[]} list - state.include or state.exclude
   * @param {string} path - Lowercased tag path
   * @returns {string|undefined} The term, eg '=animal'
   */
  function termFor(list, path) {
    return list.find((x) => termParts(x).path === path);
  }

  /**
   * Add a tag filter, replacing any for the same tag, so it swaps between
   * required and excluded, or recursive and exact.
   * @param {string} tag - Tag path or pattern, any case
   * @param {boolean} negate - true to exclude images with it
   * @param {boolean} [exact=false] - true to match only the tag itself
   * @returns {void}
   */
  function addFilter(tag, negate, exact = false) {
    const path = tag.toLowerCase();
    const other = (x) => termParts(x).path !== path;
    state.include = state.include.filter(other);
    state.exclude = state.exclude.filter(other);
    (negate ? state.exclude : state.include).push((exact ? '=' : '') + path);
    applyFilters();
  }

  /**
   * Text as text filters compare it: any case, and accented letters as
   * single characters, as SIL stores names.
   * @param {string} text
   * @returns {string}
   */
  function foldText(text) {
    return text.normalize('NFC').toLowerCase();
  }

  /**
   * Split text typed in the filter box into a text filter: one '!' and one
   * '~' may lead, in either order; any further one is part of the text.
   * @param {string} raw - eg '!~ duck'
   * @returns {TextFilter} Its text is '' if nothing else was typed
   */
  function parseText(raw) {
    const signs = raw.match(/^\s*(?:!\s*~?|~\s*!?)?/)[0];
    return { text: raw.slice(signs.length).trim(), tags: signs.includes('~'), not: signs.includes('!') };
  }

  /**
   * A text filter as typed.
   * @param {TextFilter} filter
   * @param {boolean} [quoted=false] - Quote its text, as chips do to tell it
   *     from a tag
   * @returns {string} eg '!~duck'
   */
  function textLabel({ text, tags, not }, quoted = false) {
    return (not ? '!' : '') + (tags ? '~' : '') + (quoted ? `"${text}"` : text);
  }

  /**
   * The texts a text filter searches in every file, besides its ID and
   * tags: its name, with its number, and audio's title, artists and album.
   * Kept on the file, as each key typed counts matches in the whole library.
   * @param {Img} im
   * @returns {string[]} Folded (foldText)
   */
  function searchedTexts(im) {
    if (!im.texts) {
      const m = im.meta;
      im.texts = [im.name + (im.num ? '~' + im.num : ''), ...(m ? [m.title, m.artist, m.albumArtist, m.album] : [])]
        .filter(Boolean).map(foldText);
    }
    return im.texts;
  }

  /**
   * Compile a text filter into a test of a file, true where its text is
   * found; the caller applies its 'not'. An ID is searched only for 4 or
   * more hex digits, as shorter text is in many by chance.
   * @param {TextFilter} filter
   * @returns {function(Img): boolean}
   */
  function textMatcher({ text, tags }) {
    const q = foldText(text);
    const isId = /^[0-9a-f]{4,}$/.test(q);
    const holds = (t) => t.includes(q);
    return (im) => searchedTexts(im).some(holds) || (isId && im.hash.includes(q)) ||
      (tags && [...im.own].some(holds));
  }

  /**
   * Text filters with one more, last, replacing any for the same text, so it
   * swaps between required and excluded, or with and without tags.
   * @param {TextFilter[]} texts - Not changed
   * @param {TextFilter} filter
   * @returns {TextFilter[]}
   */
  function withText(texts, filter) {
    const q = foldText(filter.text);
    return [...texts.filter((t) => foldText(t.text) !== q), filter];
  }

  /**
   * Add a text filter to the page's, and refilter.
   * @param {TextFilter} filter
   * @returns {void}
   */
  function addText(filter) {
    state.texts = withText(state.texts, filter);
    applyFilters();
  }

  /**
   * Tag tree click (WEB-22). Requiring a tag, with Gather tags off,
   * replaces every required filter with it, or removes it if it was the
   * only one, required that way; a toast offers Undo when more than one
   * filter went. Otherwise the click toggles the filter, as toggleFilter.
   * @param {string} tag - Tag path, any case
   * @param {boolean} negate - Shift was held
   * @param {boolean} exact - Alt, Ctrl or Cmd was held
   * @returns {void}
   */
  function treeFilter(tag, negate, exact) {
    if (negate || gather) { toggleFilter(tag, negate, exact); return; }
    const path = tag.toLowerCase();
    const term = (exact ? '=' : '') + path;
    const before = { include: state.include, exclude: state.exclude };
    const gone = state.include.filter((x) => termParts(x).path !== path);
    state.exclude = state.exclude.filter((x) => termParts(x).path !== path);
    state.include = state.include.length === 1 && state.include[0] === term ? [] : [term];
    applyFilters();
    if (gone.length > 1) {
      toast('Replaced ' + gone.map(termLabel).join(', '), 8000, {
        label: 'Undo',
        run: () => { state.include = before.include; state.exclude = before.exclude; applyFilters(); },
      });
    }
  }

  /**
   * Turn Gather tags on or off, marking the magnet. Doesn't save the
   * choice: the caller does, if it was the user's.
   * @param {boolean} on
   * @returns {void}
   */
  function setGather(on) {
    gather = !!on;
    const b = $('gatherBtn');
    b.setAttribute('aria-pressed', gather);
    b.dataset.tip = `Gather tags (${gather ? 'on' : 'off'})\nClicking a tag in the tag tree replaces any ` +
      'required tags. Turn on to add to them instead. Excluded tags (Shift+click, !) and typed tags are always added';
  }

  /**
   * Toggle a tag filter: add it, or change or remove it. A plain click on
   * a tag already in the filter removes it. Shift+click excludes, and Alt
   * or Ctrl+click matches exactly; given on a tag already in the filter
   * that way, they remove it, otherwise they switch it to that way.
   * @param {string} tag - Tag path, any case
   * @param {boolean} negate - Shift was held
   * @param {boolean} exact - Alt, Ctrl or Cmd was held
   * @returns {void}
   */
  function toggleFilter(tag, negate, exact) {
    const path = tag.toLowerCase();
    const isIn = termFor(state.include, path), isOut = termFor(state.exclude, path);
    const same = (negate ? isOut : isIn) === (exact ? '=' : '') + path;
    if ((isIn || isOut) && (same || (!negate && !exact))) {
      state.include = state.include.filter((x) => termParts(x).path !== path);
      state.exclude = state.exclude.filter((x) => termParts(x).path !== path);
      applyFilters();
    } else addFilter(path, negate, exact);
  }

  /**
   * Show the filter chips.
   * @returns {void}
   */
  function renderChips() {
    const box = $('filterChips');
    box.replaceChildren(
      ...state.include.map((t) => chip(termLabel(t), '', () => {
        state.include = state.include.filter((x) => x !== t); applyFilters();
      }, termTag(t))),
      ...state.exclude.map((t) => chip('!' + termLabel(t), 'not', () => {
        state.exclude = state.exclude.filter((x) => x !== t); applyFilters();
      }, termTag(t))),
      ...state.texts.map((t) => chip(textLabel(t, true), t.not ? 'not' : 'text', () => {
        state.texts = state.texts.filter((x) => x !== t); applyFilters();
      })));
    $('eraseBtn').hidden = !box.childElementCount;
  }

  /**
   * Make a removable chip.
   * @param {string} text
   * @param {string} cls - Extra class: '', 'not', 'text' or 'new'
   * @param {function(): void} onRemove
   * @param {string} [tag=''] - The tag it stands for, which its chip menu pins
   *     (WEB-52); none for text, a pattern or a title
   * @returns {HTMLElement}
   */
  function chip(text, cls, onRemove, tag = '') {
    const el = document.createElement('span');
    el.className = 'chip ' + cls;
    if (tag) el.dataset.tag = tag;
    el.textContent = text;
    const x = document.createElement('button');
    x.type = 'button';
    x.textContent = '×';
    x.title = 'Remove';
    x.addEventListener('click', onRemove);
    el.append(x);
    return el;
  }

  // --------------------------------------------------------- autocomplete

  /** The most library tags an autocomplete list offers (WEB-28). */
  const COMPLETE_ROWS = 15;

  /** Room left between an input and its autocomplete list, in CSS pixels. */
  const COMPLETE_GAP = 4;

  /** @type {number} completeRoom's answer, once measured. */
  let completeRoomPx = 0;

  /**
   * The height an autocomplete list of COMPLETE_ROWS entries needs, with the
   * gap to its input. Measured from a stand-in entry the first time, so call
   * it first with no list open.
   * @returns {number} In CSS pixels
   */
  function completeRoom() {
    if (!completeRoomPx) {
      const list = $('complete');
      const row = document.createElement('div');
      row.textContent = 'Tag';
      list.replaceChildren(row);
      list.style.maxHeight = '';
      list.hidden = false;
      const h = row.getBoundingClientRect().height;
      completeRoomPx = list.getBoundingClientRect().height + (COMPLETE_ROWS - 1) * h + COMPLETE_GAP;
      list.hidden = true;
    }
    return completeRoomPx;
  }

  /**
   * Give an input a tag autocomplete list.
   * @param {HTMLInputElement} input
   * @param {Object} opts
   * @param {function(string, boolean, boolean): void} opts.onPick - Called
   *     with the chosen tag path, whether it was given with a leading '!',
   *     and with opts.filter, whether with a leading '=' (exact)
   * @param {boolean} opts.allowNew - Offer the typed text as a new tag
   * @param {boolean} [opts.newFirst] - Offer it first, not last, as a new
   *     name is what a rename box is for
   * @param {function(): boolean} [opts.off] - Offer nothing while it gives
   *     true, as for a name that isn't a tag
   * @param {function(): boolean} [opts.above] - Show the list above the
   *     input, room allowing, while it gives true, so it doesn't cover what
   *     is beneath, as the tree box's 'Add link as child' box
   * @param {boolean} [opts.filter] - A filter box: '=' may lead too, and
   *     text with '*' is offered as a pattern, with the images it matches
   * @param {function(TextFilter): void} [opts.onText] - Offer the text typed
   *     as a text filter too (WEB-47), before the tags; called when picked
   * @param {function(string): void} [opts.onTitle] - Take text starting with
   *     a quote as a title for the selection (WEB-31), offered alone; called
   *     with it when picked, '' to clear titles
   * @param {function(): void} [opts.onBackspace] - Empty input and Backspace;
   *     none in tag boxes, so a stray Backspace can't drop a tag picked
   * @param {(Object[]|function(): Object[])} [opts.extra] - Entries offered
   *     besides the library's tags, eg SILCOPY, each with a 'note' to show
   *     in place of a count, and 'op' set to mark it as a SIL operation; or
   *     a function giving them, for entries that depend on the moment
   * @param {function(): string[]} [opts.fields] - Take field tags
   *     (WEB-33): gives the files a tag would go to, for the fields' values
   *     and previews
   * @returns {function(): void} Lists the entries anew, if any are shown,
   *     keeping the one marked, as what they depend on or the input's place
   *     has changed
   */
  function attachComplete(input, opts) {
    const list = $('complete');
    let items = [], active = 0;
    const choices = () => {
      const extra = typeof opts.extra === 'function' ? opts.extra() : opts.extra;
      return extra ? vocab.concat(extra) : vocab;
    };

    function close() { list.hidden = true; items = []; }

    /**
     * Entries for field tags, in place of tags: after an '@' at a field
     * start, the fields; for other text holding '@' or '|', the field tag,
     * with its preview or why SIL would refuse it. A field typed in full
     * also offers the field tag first, so Enter after picking it takes it.
     * @param {string} raw - The box's text
     * @returns {?Object[]} null when the text is no field tag
     */
    function fieldItems(raw) {
      const caret = input.selectionStart ?? raw.length;
      const m = /(^|[^\p{L}\p{Nd}])@([A-Za-z0-9]*)$/u.exec(raw.slice(0, caret));
      const whole = () => {
        const { rule, fault } = parseRule(raw);
        if (fault) return { label: rule, target: rule, note: fault, fault, count: 0 };
        return { label: rule, target: rule, note: previewNote(rule, opts.fields()), isField: true, count: 0 };
      };
      if (m) {
        const start = caret - m[2].length - 1;
        const entries = fieldEntries(m[2], opts.fields()).map((it) => ({ ...it, start, end: caret }));
        // A name matching no field shows why SIL would refuse it
        return fields.has(fieldKey(m[2])) || !entries.length ? [whole(), ...entries] : entries;
      }
      return isFieldTag(raw) ? [whole()] : null;
    }

    function open() {
      if (opts.off && opts.off()) { close(); return; }
      const raw = input.value;
      // Before fields, as a title may hold '@'
      const title = opts.onTitle && typedTitle(raw);
      if (title) { show([titleItem(title)]); return; }
      const asFields = opts.fields && fieldItems(raw);
      if (asFields) { show(asFields); return; }
      const prefix = raw.match(opts.filter ? /^\s*[!=]*/ : /^!?/)[0];
      const negate = prefix.includes('!'), exact = prefix.includes('=');
      const typedText = raw.slice(prefix.length).trim();
      const q = typedText.toLowerCase();
      if (!q) { close(); return; }
      let textRow = null;
      if (opts.onText) {
        const filter = parseText(raw);
        // After '=' it is only ever a tag; with '~', only ever text
        if (filter.text && (filter.tags || !exact)) {
          const match = textMatcher(filter);
          textRow = { label: 'Text Match: ' + textLabel(filter), filter, count: images.filter(match).length };
        }
        if (filter.tags) { show(textRow ? [textRow] : []); return; }
      }
      if (opts.filter && q.includes('*')) {
        const match = termMatcher((exact ? '=' : '') + q);
        const n = images.reduce((c, im) => c + (match(im) ? 1 : 0), 0);
        const note = `pattern, ${countOf(n, 'image')}`;
        items = [{ label: typedText, target: q, note, count: n, negate, exact }];
      } else {
        // 0 the whole tag path as typed, 1 any other match, -1 none. Only
        // the whole path comes first, so a little-used tag can always be
        // reached by typing it in full; the rest go by images
        const score = (name) => {
          const l = name.toLowerCase();
          return l === q ? 0 : l.includes(q) ? 1 : -1;
        };
        const scored = [];
        for (const v of choices()) {
          // A REMAP source can match where the tag's own name doesn't, or
          // better; it is named only if the tag's own name doesn't match
          const own = score(v.label);
          let best = own, from;
          for (const src of v.via || []) {
            const s = score(src);
            if (s >= 0 && (best < 0 || s < best)) { best = s; from = own < 0 ? src : undefined; }
          }
          if (best >= 0) scored.push([best, v, from]);
        }
        scored.sort((a, b) => a[0] - b[0] || b[1].count - a[1].count || a[1].label.localeCompare(b[1].label));
        // An exact filter counts images with the tag itself
        items = scored.slice(0, COMPLETE_ROWS).map(([, v, from]) => ({
          ...v, from, negate, exact,
          count: exact && !v.note ? ownCount.get(v.target.toLowerCase()) || 0 : v.count,
        }));
      }
      const typed = cleanTag(typedText);
      // A REMAP source typed in full is already offered as the tag it becomes
      const known = (v) => [v.label, ...(v.via || [])].some((n) => n.toLowerCase() === typed.toLowerCase());
      if (opts.allowNew && typed && !choices().some(known)) {
        const it = { label: typed, target: typed, isNew: true, count: 0 };
        if (opts.newFirst) items.unshift(it); else items.push(it);
      }
      if (textRow) items.unshift(textRow);
      show(items);
    }

    /**
     * List entries under the box, the first marked (or the one after a text
     * match, so typing a tag then Enter picks it), scrolling where the
     * window hasn't room for them all. They go above it for opts.above, if
     * all fit there, or if there is next to no room beneath.
     * @param {Object[]} entries
     * @returns {void}
     */
    function show(entries) {
      items = entries;
      if (!items.length) { close(); return; }
      active = items[0].filter && items.length > 1 ? 1 : 0;
      list.replaceChildren(...items.map((it, i) => {
        const row = document.createElement('div');
        row.setAttribute('role', 'option');
        if (it.dim) row.className = 'dim';
        const name = document.createElement('span');
        name.textContent = (it.negate ? '!' : '') + (it.exact ? '=' : '') + it.label;
        if (it.filter) name.className = 'text';
        const note = document.createElement('span');
        if (it.title !== undefined) name.className = 'title';
        if (it.isNew) { note.textContent = 'new tag'; note.className = 'alias'; }
        else if (it.fault) { note.textContent = it.fault; note.className = 'alias warn'; }
        else if (it.isField || it.field) { note.textContent = it.note; note.className = 'alias field'; }
        else if (it.note) { note.textContent = it.note; note.className = it.op ? 'alias op' : 'alias'; }
        else if (it.alias) { note.textContent = '→ ' + it.target; note.className = 'alias'; }
        else if (it.from) { note.textContent = '← ' + it.from; note.className = 'alias'; }
        else if (it.title === undefined) { note.textContent = it.count.toLocaleString(); note.className = 'n'; }
        row.append(name, note);
        row.addEventListener('mousedown', (e) => { e.preventDefault(); pick(i); });
        return row;
      }));
      const r = input.getBoundingClientRect();
      const m = 8;
      list.style.left = r.left + 'px';
      list.style.maxHeight = '';
      list.hidden = false;
      // In the window, where a dragged context menu's box may not be
      list.style.left = Math.max(m, Math.min(r.left, window.innerWidth - list.offsetWidth - m)) + 'px';
      const over = r.top - COMPLETE_GAP - m, under = window.innerHeight - r.bottom - COMPLETE_GAP - m;
      const h = list.getBoundingClientRect().height;
      // 90 pixels: about three entries
      const up = (opts.above && opts.above() && h <= over) || (h > under && under < 90 && over > under);
      const shown = Math.min(h, up ? over : under);
      list.style.maxHeight = shown + 'px';
      list.style.top = (up ? r.top - COMPLETE_GAP - shown : r.bottom + COMPLETE_GAP) + 'px';
      mark();
    }

    function mark() {
      [...list.children].forEach((row, i) => row.setAttribute('aria-selected', i === active));
      list.children[active]?.scrollIntoView({ block: 'nearest' });
    }

    function pick(i) {
      const it = items[i];
      if (!it) return;
      if (it.fault) { toast('Not added: ' + it.fault, 4000); return; }
      if (it.field) {
        // Completes the field, leaving the box open to go on typing
        const v = input.value;
        input.value = v.slice(0, it.start) + '@' + it.field + v.slice(it.end);
        const at = it.start + it.field.length + 1;
        input.setSelectionRange(at, at);
        open();
        return;
      }
      input.value = '';
      close();
      if (it.filter) { opts.onText(it.filter); return; }
      if (it.title !== undefined) { opts.onTitle(it.title); return; }
      opts.onPick(it.target, !!it.negate, !!it.exact);
    }

    input.addEventListener('input', open);
    input.addEventListener('blur', close);
    input.addEventListener('keydown', (e) => {
      if (e.key === 'ArrowDown' && items.length) { active = (active + 1) % items.length; mark(); e.preventDefault(); }
      else if (e.key === 'ArrowUp' && items.length) { active = (active + items.length - 1) % items.length; mark(); e.preventDefault(); }
      else if ((e.key === 'Enter' || e.key === 'Tab') && items.length && !list.hidden) { pick(active); e.preventDefault(); }
      else if (e.key === 'Escape') { close(); input.blur(); }
      else if (e.key === 'Backspace' && !input.value && opts.onBackspace) opts.onBackspace();
    });
    return () => {
      if (list.hidden || !items.length) return;
      const was = items[active].label;
      open();
      const i = items.findIndex((it) => it.label === was);
      if (i >= 0) { active = i; mark(); }
    };
  }

  // ------------------------------------------------------------------ grid

  /**
   * Empty the grid and show the first batch of the view.
   * @returns {void}
   */
  function resetGrid() {
    $('grid').replaceChildren();
    rendered = 0;
    const empty = $('empty');
    empty.hidden = view.length > 0;
    if (!view.length) empty.textContent = 'No files match these filters.';
    renderMore();
  }

  /**
   * Add the next batch of tiles, and keep going while the end of the grid
   * is near the screen.
   * @returns {void}
   */
  function renderMore() {
    if (rendered >= view.length) return;
    addTiles(Math.min(rendered + BATCH, view.length));
    const scroller = document.querySelector('main');
    if ($('sentinel').getBoundingClientRect().top < scroller.getBoundingClientRect().bottom + 1500) {
      requestAnimationFrame(renderMore);
    }
  }

  /**
   * Add the tiles not yet drawn, up to a position in the view, in one go.
   * @param {number} end - The position after the last tile to add
   * @returns {void}
   */
  function addTiles(end) {
    if (end <= rendered) return;
    const frag = document.createDocumentFragment();
    for (let i = rendered; i < end; i++) {
      if (sections.has(i)) frag.append(makeHeader(sections.get(i)));
      frag.append(makeTile(view[i], i));
    }
    rendered = end;
    $('grid').append(frag);
  }

  /**
   * The tile at a position in the view, drawing the tiles up to it first
   * if need be.
   * @param {number} i - Position in the view
   * @returns {?HTMLElement} null if the view has no such position
   */
  function tileAt(i) {
    addTiles(Math.min(i + 1, view.length));
    return $('grid').querySelector(`.tile[data-i="${i}"]`);
  }

  /**
   * Scroll the grid to put a tile in the middle of the window. Tiles not
   * yet drawn stand at --tile high (content-visibility) until they come
   * near the screen, and are then drawn as tall as the columns are wide,
   * moving the tile; so it is centred again once they are.
   * @param {?HTMLElement} tile
   * @returns {void}
   */
  function centreTile(tile) {
    if (!tile) return;
    tile.scrollIntoView({ block: 'center' });
    requestAnimationFrame(() => requestAnimationFrame(() => tile.scrollIntoView({ block: 'center' })));
  }

  /**
   * Make a By Tag section header, spanning the grid's width.
   * @param {{label: string, n: number, none: boolean}} sec - The tag, the
   *     images it has itself, and whether it stands for untagged images
   * @returns {HTMLElement}
   */
  function makeHeader(sec) {
    const h = document.createElement('h2');
    h.className = sec.none ? 'section none' : 'section';
    const n = document.createElement('span');
    n.className = 'n';
    n.textContent = `(${sec.n.toLocaleString()})`;
    h.append(sec.label + ' ', n);
    return h;
  }

  /**
   * Make one grid tile.
   * @param {Img} im
   * @param {number} i - Position in the view
   * @returns {HTMLElement}
   */
  function makeTile(im, i) {
    const tile = document.createElement('div');
    tile.className = 'tile';
    tile.dataset.i = i;
    tile.classList.toggle('sel', selected.has(im.hash));
    tile.classList.toggle('pend', pendingHashes.has(im.hash));
    let media;
    if (im.audio) {
      media = audioArt(im);
      tile.classList.add('audio');
    } else if (im.video) {
      media = document.createElement('video');
      media.src = im.src + '#t=0.1';
      media.preload = 'metadata';
      media.muted = true;
    } else {
      media = document.createElement('img');
      media.src = im.src;
      media.loading = 'lazy';
      media.decoding = 'async';
      media.alt = '';
    }
    // The tick and the queued-change dot are real elements, shown by the
    // tile's sel and pend classes: Tor Browser drops CSS generated content
    // on file:// pages
    const check = document.createElement('span');
    check.className = 'check';
    check.append(glyph('tick', '✓'));
    tile.append(media, check, glyph('pdot', ''));
    if (im.audio) {
      const mine = im === playerFile();
      tile.classList.toggle('playing', mine);
      tile.append(audioTitle(im, 'atitle'), playButton(mine && isPlaying()));
    }
    else if (im.video || im.ext === 'gif') {
      const kind = document.createElement('span');
      kind.className = 'kind';
      kind.textContent = im.video ? '▶ ' + im.ext : im.ext;
      tile.append(kind);
    }
    if (clusterBars.has(i)) {
      tile.classList.add('clustered');
      const { cls, text } = clusterBars.get(i);
      tile.append(glyph(cls, text));
    }
    tile.title = [describe(im), ...(state.sort === 'similar' ? pairLines(im) : [])].join('\n');
    return tile;
  }

  /**
   * A span drawn by the stylesheet in place of CSS generated content, which
   * Tor Browser drops on file:// pages; hidden from screen readers.
   * @param {string} cls - Its class
   * @param {string} text - What it shows; '' for a shape drawn by CSS
   * @returns {HTMLSpanElement}
   */
  function glyph(cls, text) {
    const s = document.createElement('span');
    s.className = cls;
    s.textContent = text;
    s.setAttribute('aria-hidden', 'true');
    return s;
  }

  /**
   * One line describing an image, for tooltips.
   * @param {Img} im
   * @returns {string}
   */
  function describe(im) {
    if (im.audio) return describeAudio(im);
    const name = queuedName(im) ?? im.name;
    return (name ? name + (name === im.name && im.num ? '~' + im.num : '') + '\n' : '') + `${im.date || 'no date'} · ${humanSize(im.bytes)} · ${im.ext}\n` +
      (im.tags.length ? im.tags.join(', ') : 'no tags');
  }

  /**
   * An audio file's tooltip: its title, `Artist, Year`, the album,
   * `type · length · file size`, the date added and the tags, leaving out what
   * it lacks (WEB-35).
   * @param {Img} im - An audio file
   * @returns {string}
   */
  function describeAudio(im) {
    const m = im.meta;
    return [
      titleOf(im),
      [m.artist, m.year].filter(Boolean).join(', '),
      m.album,
      [im.ext, playTime(m.seconds), humanSize(im.bytes)].filter(Boolean).join(' · '),
      im.date,
      im.tags.join(', '),
    ].filter(Boolean).join('\n');
  }

  /**
   * What an audio file is called on its tile and in the full window view:
   * its name (REQ-16), with its number if shared, or a queued name in its
   * place; else its title; else its short ID.
   * @param {Img} im - An audio file
   * @returns {string}
   */
  function titleOf(im) {
    const queued = queuedName(im);
    if (queued) return queued;
    if (im.name) return im.name + (im.num ? '~' + im.num : '');
    return im.meta.title || shortHash(im.hash);
  }

  /**
   * A length in seconds as a clock shows it, eg 3:07 or 1:02:09.
   * @param {?number} seconds
   * @returns {string} '' when unknown
   */
  function playTime(seconds) {
    if (seconds === null || seconds === undefined) return '';
    const h = Math.floor(seconds / 3600), m = Math.floor(seconds / 60) % 60, sec = seconds % 60;
    const two = (n) => String(n).padStart(2, '0');
    return h ? `${h}:${two(m)}:${two(sec)}` : `${m}:${two(sec)}`;
  }

  /**
   * An audio file's art, or the notes where it has none or its art fails
   * to load (eg a git clone before its first BUILDWEB; WEB-34).
   * @param {Img} im - An audio file
   * @returns {HTMLElement} An img, or a span holding the notes
   */
  function audioArt(im) {
    const notes = () => {
      const span = document.createElement('span');
      span.className = 'notes';
      span.innerHTML = '<svg class="i"><use href="#i-notes"/></svg>';
      return span;
    };
    if (!im.meta.art) return notes();
    const img = document.createElement('img');
    img.src = im.meta.art;
    img.loading = 'lazy';
    img.decoding = 'async';
    img.alt = '';
    img.draggable = false;
    img.addEventListener('error', () => img.replaceWith(notes()));
    return img;
  }

  /**
   * An audio file's title over its art, with the artist under it, smaller.
   * The full window view adds the year to the artist. While the sort is
   * Album, a tile adds the album to the artist, and the disc and track on a
   * line of their own.
   * @param {Img} im - An audio file
   * @param {string} cls - 'atitle' on a tile, 'lbtitle' in the view
   * @returns {HTMLElement}
   */
  function audioTitle(im, cls) {
    const box = document.createElement('div');
    box.className = cls;
    const title = document.createElement('span');
    title.className = 't';
    title.textContent = titleOf(im);
    box.append(title);
    const m = im.meta;
    let lines = [m.artist];
    if (cls === 'lbtitle') lines = [[m.artist, m.year].filter(Boolean).join(' · ')];
    else if (state.sort === 'album') {
      box.classList.add('inalbum');
      // Disc 1 with no total is worth showing if another file is on disc 2
      const disc = m.disc !== null && (saysMultiDisc(m) || (m.album && multiDisc.has(albumKey(m))));
      lines = [[m.artist, m.album].filter(Boolean).join(' : '),
        [disc ? `Disc ${m.disc}` : '', m.track !== null ? `Track ${m.track}` : ''].filter(Boolean).join(' - ')];
    }
    for (const text of lines.filter(Boolean)) {
      const line = document.createElement('span');
      line.className = 'a';
      line.textContent = text;
      box.append(line);
    }
    return box;
  }

  /**
   * Refresh the selected and pending marks, and tooltips (which give a
   * queued name), on tiles already shown.
   * @returns {void}
   */
  function refreshTiles() {
    for (const tile of $('grid').querySelectorAll('.tile')) {
      const im = view[tile.dataset.i];
      tile.classList.toggle('sel', selected.has(im.hash));
      tile.classList.toggle('pend', pendingHashes.has(im.hash));
      tile.title = describe(im);
      // A queued name changes what an audio tile says
      if (im.audio) tile.querySelector('.atitle').replaceWith(audioTitle(im, 'atitle'));
    }
    // and what the player says
    renderPlayer();
    updateSelBar();
  }

  /**
   * Select or unselect one image, or with a range, every image between it
   * and the last one clicked.
   * @param {number} i - Position in the view
   * @param {boolean} range
   * @returns {void}
   */
  function toggleSelect(i, range) {
    const on = !selected.has(view[i].hash);
    const [a, b] = range && lastClicked >= 0 ? [Math.min(i, lastClicked), Math.max(i, lastClicked)] : [i, i];
    for (let k = a; k <= b; k++) {
      if (on) selected.add(view[k].hash); else selected.delete(view[k].hash);
    }
    lastClicked = i;
    refreshTiles();
  }

  /** Sizes and time of the selection feedback's pulses (WEB-44): strong. */
  const PULSE = { ring: 11, scale: 1.28, flash: 50, ms: 800 };
  /** The ring round a bookmarked file's tile (WEB-45): each pulse's ms, how many, how far out it spreads. */
  const FILE_PULSE = { ms: 830, times: 3, spread: 6 };
  /** The crosshair's bars (WEB-45): thickness with their white edges, and the gap kept round the tile, in px. */
  const CROSSHAIR = { width: 10, gap: 16 };

  /**
   * Whether the system asks for reduced motion: feedback then only flashes
   * colors.
   * @returns {boolean}
   */
  function calmMotion() {
    return matchMedia('(prefers-reduced-motion: reduce)').matches;
  }

  /**
   * The twin pulse (WEB-44): the Select button rings once in the selection
   * yellow, and the selection count flashes and swells. Element.animate
   * restarts cleanly, so quick clicks never queue animations.
   * @returns {void}
   */
  function pulseSelection() {
    const c = getComputedStyle(document.documentElement).getPropertyValue('--select').trim();
    const calm = calmMotion();
    for (const a of [...$('selectBtn').getAnimations(), ...$('selN').getAnimations()]) a.cancel();
    $('selectBtn').animate([
      { boxShadow: `0 0 0 0 color-mix(in srgb, ${c} 80%, transparent)`, color: c },
      { boxShadow: `0 0 0 ${calm ? 0 : PULSE.ring}px transparent`, offset: 0.7 },
      { boxShadow: '0 0 0 0 transparent' },
    ], { duration: PULSE.ms * 1.2, easing: 'ease-out' });
    $('selN').animate([
      { background: `color-mix(in srgb, ${c} ${PULSE.flash}%, transparent)`, transform: `scale(${calm ? 1 : PULSE.scale})` },
      { background: 'transparent', transform: 'scale(1)' },
    ], { duration: PULSE.ms, easing: 'cubic-bezier(.2,.7,.3,1)' });
  }

  /**
   * Ring a tile three times in the accent color (WEB-45), drawn as its
   * outline, which paints over the tiles beside it. With reduced motion
   * the ring holds still and fades.
   * @param {HTMLElement} tile
   * @returns {void}
   */
  function pulseTile(tile) {
    const c = getComputedStyle(document.documentElement).getPropertyValue('--accent').trim();
    const ring = (color, offset) => ({ outlineStyle: 'solid', outlineWidth: '4px', outlineColor: color, outlineOffset: offset + 'px' });
    for (const a of tile.getAnimations()) a.cancel();
    const calm = calmMotion();
    const fade = calm
      ? { duration: FILE_PULSE.ms * FILE_PULSE.times }
      : { duration: FILE_PULSE.ms, iterations: FILE_PULSE.times, easing: 'ease-out' };
    if (calm) tile.animate([ring(c, -4), ring(c, -4), ring('transparent', -4)], fade);
    else tile.animate([ring(c, -4), ring('transparent', FILE_PULSE.spread)], fade);
    crosshair(tile, calm ? [{ opacity: 1 }, { opacity: 1 }, { opacity: 0 }] : [{ opacity: 1 }, { opacity: 0 }], fade);
  }

  /**
   * Draw a crosshair on a tile (WEB-45): bars across the grid's width and
   * the window's height, through the tile's middle, stopping short of it,
   * fading as the ring does and then removed. They are placed again each
   * frame, so they follow the tile through scrolling and the rows drawn
   * late round it; and are clipped to the grid on screen. A new crosshair
   * replaces the last.
   * @param {HTMLElement} tile
   * @param {Keyframe[]} frames - Their fade, matching the ring's
   * @param {KeyframeAnimationOptions} timing - The ring's
   * @returns {void}
   */
  function crosshair(tile, frames, timing) {
    stopCrosshair();
    const bars = ['left', 'right', 'up', 'down'].map((side) => {
      const b = document.createElement('div');
      b.className = 'xhair ' + side;
      document.body.append(b);
      return b;
    });
    const w = CROSSHAIR.width, g = CROSSHAIR.gap;
    const place = (b, left, top, width, height) => {
      b.hidden = width <= 0 || height <= 0;
      Object.assign(b.style, { left: left + 'px', top: top + 'px', width: width + 'px', height: height + 'px' });
    };
    let live = true;
    const stop = () => {
      live = false;
      for (const b of bars) b.remove();
      if (stopCrosshair === stop) stopCrosshair = () => {};
    };
    stopCrosshair = stop;
    const follow = () => {
      if (!live) return;
      if (!tile.isConnected) { stop(); return; }
      const t = tile.getBoundingClientRect(), gr = $('grid').getBoundingClientRect();
      const m = document.querySelector('main').getBoundingClientRect();
      const top = Math.max(m.top, gr.top), bottom = Math.min(m.bottom, gr.bottom);
      const x = t.left + t.width / 2 - w / 2, y = t.top + t.height / 2 - w / 2;
      place(bars[0], gr.left, y, t.left - g - gr.left, w);
      place(bars[1], t.right + g, y, gr.right - t.right - g, w);
      place(bars[2], x, top, w, t.top - g - top);
      place(bars[3], x, t.bottom + g, w, bottom - t.bottom - g);
      requestAnimationFrame(follow);
    };
    follow();
    const fades = bars.map((b) => b.animate(frames, timing));
    fades[0].finished.then(stop, () => {});
  }

  /** Removes the crosshair drawn last, if it is still up; each new one sets its own. */
  let stopCrosshair = () => {};

  /**
   * Feedback for a tile click in selection mode (WEB-44): a dot flies in an
   * arc from the tile's tick box to the count when adding, or out of the
   * count to the tile when removing, with the twin pulse as it lands or
   * leaves. Reduced motion keeps only the pulse's colors.
   * @param {HTMLElement} tile - The tile clicked
   * @param {boolean} added - Whether the click added to the selection
   * @returns {void}
   */
  function selectFeedback(tile, added) {
    const check = tile.querySelector('.check');
    if (calmMotion() || !check) { pulseSelection(); return; }
    const a = check.getBoundingClientRect(), b = $('selNum').getBoundingClientRect();
    const p = { x: a.left + a.width / 2, y: a.top + a.height / 2 };
    const q = { x: b.left + b.width / 2, y: b.top + b.height / 2 };
    const [from, to] = added ? [p, q] : [q, p];
    const f = document.createElement('div');
    f.className = 'flyer';
    f.style.left = `${from.x}px`;
    f.style.top = `${from.y}px`;
    document.body.append(f);
    const dx = to.x - from.x, dy = to.y - from.y;
    // The midpoint lifts, so the path reads as thrown, not slid
    f.animate([
      { transform: 'translate(0, 0) scale(1)', opacity: 1 },
      { transform: `translate(${dx * 0.5}px, ${dy * 0.5 - 40}px) scale(0.9)`, opacity: 1, offset: 0.5 },
      { transform: `translate(${dx}px, ${dy}px) scale(${added ? 0.6 : 0.3})`, opacity: added ? 1 : 0 },
    ], { duration: Math.max(380, PULSE.ms * 0.8), easing: 'cubic-bezier(.4,0,.6,1)' }).finished.then(() => {
      f.remove();
      if (added) pulseSelection();
    }, () => f.remove());
    if (!added) pulseSelection();
  }

  /**
   * Show or hide the selection bar, with its count. It shows while
   * selecting, which a first selection turns on.
   * @returns {void}
   */
  function updateSelBar() {
    // A first selection, eg by Ctrl+click, opens the bar; the Select button
    // can then close it again, keeping the selection
    if (selected.size && !hadSelection) selecting = true;
    hadSelection = selected.size > 0;
    $('selBar').hidden = !selecting;
    const n = selected.size.toLocaleString();
    $('selNum').textContent = n;
    if (!selecting && !$('selHelp').hidden) showBarHelp(null);
    $('selN').dataset.tip = `${countOf(selected.size, 'image')} in selection. Specify tags to add or remove, or a title, `
      + 'on the right, exit select mode using the checkbox icon in the menu bar above';
    $('selAllBtn').dataset.tip = `Select all shown (${matched.length.toLocaleString()})`;
    $('onlySelBtn').setAttribute('aria-pressed', state.onlySelected);
    document.body.classList.toggle('selecting', selecting);
    $('selectBtn').setAttribute('aria-pressed', selecting);
  }

  /**
   * Show only the selected images, or go back to the filters alone.
   * Unselecting an image while on leaves it shown until the view refreshes.
   * @param {boolean} on
   * @returns {void}
   */
  function showOnlySelected(on) {
    if (state.onlySelected === on) return;
    state.onlySelected = on;
    applyFilters();
    updateSelBar();
  }

  // -------------------------------------------------------------- lightbox

  /**
   * Show an image filling the window.
   * @param {number} i - Position in the view
   * @returns {void}
   */
  function openLightbox(i) {
    lbIndex = i;
    $('lightbox').hidden = false;
    document.body.classList.add('lb');
    showViewTree();
    showLightbox();
  }

  /**
   * Show or hide the tag tree beside the full window view (WEB-46), as
   * prefs.viewTree says, and re-fit the image to the room left.
   * @returns {void}
   */
  function showViewTree() {
    const open = !!prefs.viewTree && !$('lightbox').hidden;
    document.body.classList.toggle('fvtree', open);
    $('lbTreeBtn').setAttribute('aria-expanded', open);
    renderTreeMarks();
    renderViewTreeMarks(open && lbIndex >= 0 ? view[lbIndex] : null);
    placeImage();
  }

  /**
   * Open or close the tag tree in the full window view, kept in this
   * browser for the next time the view opens.
   * @returns {void}
   */
  function toggleViewTree() {
    savePref('viewTree', prefs.viewTree ? undefined : true);
    showViewTree();
  }

  /**
   * Show the lightbox's current image, centred, and preload the next. The
   * media is only replaced when the image changes, so redrawing the info
   * line keeps the pan, and a video playing.
   * @returns {void}
   */
  function showLightbox() {
    const im = view[lbIndex];
    const box = $('lbMedia');
    if (box.dataset.hash !== im.hash) {
      let media;
      if (im.audio) {
        // Arriving never plays it (WEB-36)
        media = document.createElement('div');
        media.className = 'lbaudio';
        const art = audioArt(im);
        if (art.tagName === 'IMG') art.loading = 'eager';
        media.append(art, audioTitle(im, 'lbtitle'), playButton(im === playerFile() && isPlaying()));
      } else if (im.video) {
        media = document.createElement('video');
        Object.assign(media, { src: im.src, controls: true, autoplay: true, loop: true, muted: true });
        media.addEventListener('loadedmetadata', () => notePixels(im, media.videoWidth, media.videoHeight));
      } else {
        media = document.createElement('img');
        media.src = im.src;
        media.alt = im.tags.join(', ');
        media.draggable = false;
        media.addEventListener('load', placeImage);
        media.addEventListener('load', () => notePixels(im, media.naturalWidth, media.naturalHeight));
      }
      box.replaceChildren(media);
      box.dataset.hash = im.hash;
      box.classList.remove('pan');
      panX = 0.5;
      panY = 0.5;
      lbPlace = null;
      const next = view[lbIndex + 1];
      if (next?.audio) { if (next.meta.art) new Image().src = next.meta.art; }
      else if (next && !next.video) new Image().src = next.src;
    } else if (im.audio) {
      // A name queued in the info line changes the title over the art
      box.querySelector('.lbtitle').replaceWith(audioTitle(im, 'lbtitle'));
    }
    renderCaption();
  }

  /**
   * Record an image's dimensions in pixels once its media has loaded, and show it
   * if the info line is still on that image.
   * @param {Img} im
   * @param {number} w - Width in pixels, 0 if unknown
   * @param {number} h - Height in pixels
   * @returns {void}
   */
  function notePixels(im, w, h) {
    if (!w || !h || im.px) return;
    im.px = `${w}x${h}`;
    if (lbIndex >= 0 && view[lbIndex] === im) renderCaption();
  }

  /**
   * Fill the lightbox's info line for its current image, at the level I
   * chose: minimal, extended, or hidden.
   * @returns {void}
   */
  function renderCaption() {
    const im = view[lbIndex];
    const cap = $('lbCaption');
    const extended = INFO_MODES[infoMode] === 'extended';
    cap.hidden = INFO_MODES[infoMode] === 'hidden';
    cap.replaceChildren();
    const add = (text, cls) => {
      const s = document.createElement('span');
      s.textContent = text;
      if (cls) s.className = cls;
      cap.append(s);
    };
    if (extended) add(`${lbIndex + 1} / ${view.length}`);
    const name = captionName(im, extended);
    if (name) cap.append(name);
    add(im.date || 'no date');
    add(humanSize(im.bytes));
    if (im.audio && im.meta.seconds !== null) add(playTime(im.meta.seconds));
    if (extended && im.px) add(im.px + ' px');
    if (extended) add(im.ext);
    if (extended) for (const line of pairLines(im)) add(line, 'alike');
    const tags = document.createElement('span');
    tags.className = 'lbtags';
    const adding = queuedTags(im);
    const ops = OP_ORDER.filter((op) => opQueued(op, im.hash));
    if (!im.tags.length && !adding.length && !ops.length) {
      tags.textContent = 'no tags';
      tags.classList.add('muted');
    }
    for (const op of ops) tags.append(opChip(im, op));
    for (const t of im.tags) tags.append(lightboxTag(im, t));
    for (const t of adding) tags.append(lightboxTag(im, t, true));
    cap.append(tags);
    if (selected.has(im.hash)) add('selected', 'sel');
    if (slideTimer) add(`▶ every ${SLIDE_DELAYS[slideDelay]}s`, 'sel slide');
    add('h - key help', 'muted help');
    // The info line re-renders on each image and queue change; so does the tree
    if (document.body.classList.contains('fvtree')) renderViewTreeMarks(im);
  }

  /**
   * Size and position the lightbox image for the zoom and pan, keeping the
   * pan within the image: a dimension smaller than the window is centred,
   * and a larger one never shows a gap at its edges. Does nothing for a
   * video, or an image still loading, which CSS fits to the window.
   * @returns {void}
   */
  function placeImage() {
    const box = $('lbMedia');
    // Audio art is fitted by CSS, never zoomed (WEB-36)
    const img = box.querySelector(':scope > img');
    lbPlace = null;
    if (!img || !img.naturalWidth) return;
    const vw = box.clientWidth;
    const vh = box.clientHeight;
    const s = ZOOMS[zoom].scale(img.naturalWidth, img.naturalHeight, vw, vh);
    const w = Math.round(img.naturalWidth * s);
    const h = Math.round(img.naturalHeight * s);
    const offset = (pan, size, room) => (size <= room ? (room - size) / 2
      : Math.min(0, Math.max(room - size, room / 2 - pan * size)));
    const x = Math.round(offset(panX, w, vw));
    const y = Math.round(offset(panY, h, vh));
    // Store the pan as clamped, so panning back from past an edge moves at once
    panX = (vw / 2 - x) / w;
    panY = (vh / 2 - y) / h;
    Object.assign(img.style, { left: x + 'px', top: y + 'px', width: w + 'px', height: h + 'px' });
    img.classList.add('placed');
    lbPlace = { w, h, cropX: w > vw, cropY: h > vh };
    box.classList.toggle('pan', lbPlace.cropX || lbPlace.cropY);
  }

  /**
   * Move the view over a zoomed lightbox image, as scrolling would.
   * @param {number} dx - CSS pixels; positive shows more of the right
   * @param {number} dy - CSS pixels; positive shows more of the bottom
   * @returns {void}
   */
  function panBy(dx, dy) {
    if (!lbPlace) return;
    panX += dx / lbPlace.w;
    panY += dy / lbPlace.h;
    placeImage();
  }

  /**
   * Screen pixels per CSS pixel, for 1:1 zoom: the one chosen with P in this
   * browser, else the library's WEBPIXELRATIO, else the browser's own.
   * Browsers that resist fingerprinting (eg Tor, which always says 2) hide
   * the real one, so it can't be found by the page.
   * @returns {{ratio: number, from: string}} The ratio, and where it came from
   */
  function pixelRatio() {
    if (prefs.pixelRatio > 0) return { ratio: prefs.pixelRatio, from: 'set with P' };
    if (data && data.pixelRatio > 0) return { ratio: data.pixelRatio, from: 'WEBPIXELRATIO' };
    return { ratio: window.devicePixelRatio || 1, from: 'from the browser' };
  }

  /**
   * Step the pixel ratio 1:1 zoom uses, in this browser: the default
   * (WEBPIXELRATIO, or the browser's), then each of PIXEL_RATIOS.
   * @returns {void}
   */
  function pixelRatioStep() {
    const i = PIXEL_RATIOS.indexOf(prefs.pixelRatio);
    savePref('pixelRatio', PIXEL_RATIOS[i + 1]);
    placeImage();
    const p = pixelRatio();
    toast(`1:1 zoom: ${+p.ratio.toFixed(3)} screen px per page px (${p.from})`, 2500);
  }

  /**
   * Step through the zoom levels, wrapping at either end, and say which
   * is now in use.
   * @param {number} step - +1 closer, -1 back
   * @returns {void}
   */
  function zoomStep(step) {
    zoom = (zoom + step + ZOOMS.length) % ZOOMS.length;
    placeImage();
    const im = view[lbIndex];
    // 1:1 says the pixel ratio it uses, as one wrong makes 1:1 wrong (P changes it)
    const ratio = ZOOMS[zoom].name === '1:1' ? `, ${+pixelRatio().ratio.toFixed(3)} screen px per page px (P changes)` : '';
    toast(`Zoom: ${ZOOMS[zoom].name}${ratio}` + (im.video || im.audio ? ' (images only)' : ''), ratio ? 2500 : 1000);
  }

  /**
   * Step to the next info line level, and say which is now in use.
   * @returns {void}
   */
  function infoStep() {
    infoMode = (infoMode + 1) % INFO_MODES.length;
    renderCaption();
    toast(`Info: ${INFO_MODES[infoMode]}`, 1000);
  }

  /**
   * Return the lightbox's zoom, pan, info line, help and slideshow to how
   * they are when it first opens.
   * @returns {void}
   */
  function resetLightbox() {
    stopSlideshow();
    slideDelay = SLIDE_DEFAULT;
    zoom = 0;
    panX = 0.5;
    panY = 0.5;
    infoMode = 0;
    $('lbHelp').hidden = true;
    placeImage();
    renderCaption();
    toast('View reset', 1000);
  }

  /**
   * One of the lightbox image's tags, with a button to queue its removal,
   * or to undo that. A tag queued to be added has a button to unqueue it.
   * @param {Img} im
   * @param {string} tag
   * @param {boolean} [adding=false] - The tag is queued to be added, not one the image has
   * @returns {HTMLElement}
   */
  function lightboxTag(im, tag, adding = false) {
    const queued = !adding && untagEntry(im.hash, tag);
    const el = document.createElement('span');
    el.className = 'lbtag' + (queued ? ' gone' : '') + (adding ? ' adding' : '');
    el.dataset.tag = tag;
    el.textContent = tag;
    if (adding) el.title = 'Queued to be added';
    if (adding && isFieldTag(tag)) {
      // Shown as SIL will fill it in (WEB-33), the rule in the tooltip
      const p = previewRule(tag, im);
      el.classList.add('field');
      if (p.skip === null) {
        el.textContent = p.text;
        el.title = `Queued as ${tag}, filled in by SIL`;
      } else {
        el.classList.add('dim');
        el.title = `Queued as ${tag}: SIL will leave this file out`;
      }
    }
    const b = document.createElement('button');
    b.type = 'button';
    b.textContent = queued ? '↺' : '×';
    b.title = TAG_CHANGES[adding ? 'adding' : queued ? 'removing' : 'has'];
    // Keep focus off the button, so Space still starts or pauses the slideshow
    b.addEventListener('mousedown', (e) => e.preventDefault());
    b.addEventListener('click', () => {
      syncQueue();
      if (adding) unqueueTag('TAG', im.hash, tag);
      else if (queued) unqueueTag('UNTAG', im.hash, tag);
      else if (!untagEntry(im.hash, tag)) queueTag('UNTAG', [im.hash], tag);
      queueShown();
    });
    el.append(b);
    return el;
  }

  /**
   * The full window view's chip for an operation queued for a file
   * (WEB-27): purple, as in autocomplete, but SILREMOVE drawn to alarm.
   * Its × takes the file out of every queued entry of that operation.
   * @param {Img} im - A file queued for the operation
   * @param {string} op - eg 'COPY'
   * @returns {HTMLElement}
   */
  function opChip(im, op) {
    const tag = OP_TAG_OF[op];
    const el = document.createElement('span');
    el.className = 'lbtag ' + (op === 'REMOVE' ? 'remove' : 'op');
    el.dataset.op = op;
    el.dataset.tag = tag;
    el.textContent = tag;
    el.title = 'Queued: ' + OP_TAGS[tag].verb.replace('{n}', targetWords([im.hash]));
    const b = document.createElement('button');
    b.type = 'button';
    b.textContent = '×';
    b.title = OP_TAGS[tag].undo;
    b.addEventListener('mousedown', (e) => e.preventDefault());
    b.addEventListener('click', () => unqueueOp(op, im.hash));
    el.append(b);
    return el;
  }

  /**
   * Tags queued to be added to an image that it doesn't have yet, in queue
   * order.
   * @param {Img} im
   * @returns {string[]}
   */
  function queuedTags(im) {
    const out = [];
    for (const p of pending) {
      if (p.op !== 'TAG' || !p.hashes.includes(im.hash)) continue;
      for (const t of p.tags) {
        const k = keyFor(im, t);
        if (fileHasTag(im, t) !== true && !out.some((x) => keyFor(im, x) === k)) out.push(t);
      }
    }
    return out;
  }

  /**
   * Take one tag off the queue for one image, from each TAG or UNTAG entry
   * naming both (by keyFor, so an alias or remapped name matches the tag it
   * stands for, and a field tag the tag it gives this file). Other tags of
   * an entry stay queued for the image, as an entry of their own just after
   * it, so the manifest order holds.
   * @param {('TAG'|'UNTAG')} op
   * @param {string} hash
   * @param {string} tag
   * @returns {void}
   */
  function unqueueTag(op, hash, tag) {
    const im = imageByHash.get(hash);
    const t = keyFor(im, tag);
    const hits = pending.filter((p) => p.op === op && p.hashes.includes(hash) &&
      p.tags.some((x) => keyFor(im, x) === t));
    for (const p of hits) {
      p.hashes = p.hashes.filter((h) => h !== hash);
      const rest = p.tags.filter((x) => keyFor(im, x) !== t);
      if (rest.length) pending.splice(pending.indexOf(p) + 1, 0, { op, tags: rest, hashes: [hash], at: p.at });
    }
    pending = pending.filter(hasWork);
  }

  /**
   * Find a queued removal of a tag from an image.
   * @param {string} hash
   * @param {string} tag
   * @returns {?{op: string, tags: string[], hashes: string[]}} The queue entry
   */
  function untagEntry(hash, tag) {
    const im = imageByHash.get(hash);
    const t = keyFor(im, tag);
    return pending.find((p) => p.op === 'UNTAG' && p.hashes.includes(hash) &&
      p.tags.some((x) => keyFor(im, x) === t)) || null;
  }

  /**
   * Take off the queue the opposite of a change about to be queued: for
   * each image and tag, any queued removal when adding, or addition when
   * removing. The latest change wins, and the queue holds only that. An
   * opposite left queued would be dropped as done or kept by loadPending
   * by the data alone, and a kept UNTAG would then undo the TAG after it
   * in the next manifest.
   * @param {('TAG'|'UNTAG')} op - The change about to be queued
   * @param {string[]} hashes
   * @param {string[]} tags
   * @returns {void}
   */
  function cancelOpposite(op, hashes, tags) {
    const other = op === 'TAG' ? 'UNTAG' : 'TAG';
    for (const h of hashes) for (const t of tags) unqueueTag(other, h, t);
  }

  /**
   * Queue adding or removing one tag on some images. Joins the last queue
   * entry if it does the same with just that tag, so stepping through
   * images with the same change makes one manifest block. Notes when, for
   * a field tag, done once the data is rebuilt after it (WEB-33). The
   * caller saves.
   * @param {('TAG'|'UNTAG')} op
   * @param {string[]} hashes
   * @param {string} tag
   * @returns {void}
   */
  function queueTag(op, hashes, tag) {
    cancelOpposite(op, hashes, [tag]);
    const last = pending[pending.length - 1];
    // Only a field tag needs the time; undefined keeps it out of the saved queue
    const at = isFieldTag(tag) ? Date.now() / 1000 : undefined;
    if (last && last.op === op && last.tags.length === 1 && last.tags[0] === tag) {
      for (const h of hashes) if (!last.hashes.includes(h)) last.hashes.push(h);
      last.at = at;
    } else pending.push({ op, tags: [tag], hashes: [...hashes], at });
  }

  // ---------------------------------------------------------------- names

  /**
   * Take out of text the characters SIL doesn't allow in names (REQ-16),
   * as the user types or pastes into a name box. Typed ones are dropped;
   * pasted ones become spaces, so eg 'cat/dog' doesn't run together, and
   * runs of spaces that leaves become one.
   * @param {string} text
   * @param {boolean} pasted
   * @returns {string}
   */
  function nameChars(text, pasted) {
    if (!pasted) return text.replace(NAME_BAD_RE, '');
    return text.replace(NAME_BAD_RE, ' ').replace(/ {2,}/g, ' ');
  }

  /**
   * Clean a name as SIL's cleanName does: allowed characters only, runs of
   * spaces as one, no leading or trailing spaces or leading '-' or '.'.
   * Names SIL refuses are given a reason: those Windows reserves (CON,
   * COM1 ...), one that looks like a hash, and one over NAME_MAX_BYTES.
   * @param {string} text - Name as typed
   * @returns {{name: string, problem: (string|undefined)}} '' clears a name
   */
  function cleanName(text) {
    const name = nameChars(text, true).trim().replace(/^[-. ]+/, '');
    const stem = name.split('.')[0].trim();
    if (/^(con|prn|aux|nul|com[0-9]|lpt[0-9])$/i.test(stem)) return { name, problem: `Windows reserves the name ${stem}` };
    if (/^[0-9a-f]{40}$/i.test(name)) return { name, problem: 'it looks like an image hash' };
    const bytes = new TextEncoder().encode(name).length;
    if (bytes > NAME_MAX_BYTES) return { name, problem: `it is longer than ${NAME_MAX_BYTES} bytes (${bytes})` };
    return { name };
  }

  /**
   * The title typed in the selection bar's tag box: text starting with a
   * quote (WEB-31). Characters names can't hold are left out, a closing quote
   * among them. Text of nothing else is refused, rather than taken as
   * clearing the titles of the whole selection.
   * @param {string} text - The box's text
   * @returns {?{name: string, typed: string, problem: (string|undefined)}}
   *     null when it is no title. name is '' to clear titles; typed is what
   *     follows the quote
   */
  function typedTitle(text) {
    const m = /^\s*["'](.*)$/s.exec(text);
    if (!m) return null;
    const typed = m[1];
    const { name, problem } = cleanName(nameChars(typed, false));
    if (!name && /[^\s"']/.test(typed)) return { name, typed, problem: 'nothing in it can be used in a name' };
    return { name, typed, problem };
  }

  /**
   * The autocomplete entry that sets or clears the selected images' titles.
   * @param {{name: string, typed: string, problem: (string|undefined)}} title -
   *     As typedTitle gives it
   * @returns {Object} An entry for attachComplete; its 'fault' stops it
   *     being picked
   */
  function titleItem({ name, typed, problem }) {
    const words = countWords([...selected]);
    const label = name || problem ? `Set title to "${name || typed}" for ${words}` : `Clear title for ${words}`;
    return { label, title: name, fault: problem };
  }

  /** What queuedNames last indexed: the queue, and its names by image hash. */
  let namesIndexed = { queue: null, names: new Map() };

  /**
   * The names queued, by image hash, indexed so that looking up thousands of
   * images in a queue of thousands stays quick. Indexed again once `pending`
   * is another array, so a name must never be queued by pushing onto it: see
   * setNames.
   * @returns {Map<string, string>} '' for a name whose removal is queued
   */
  function queuedNames() {
    if (namesIndexed.queue !== pending) {
      namesIndexed = { queue: pending, names: new Map() };
      for (const p of pending) if (p.op === 'NAME') namesIndexed.names.set(p.hashes[0], p.name);
    }
    return namesIndexed.names;
  }

  /**
   * The name queued for an image, if any.
   * @param {Img} im
   * @returns {(string|undefined)} The name, '' if its removal is queued,
   *     or undefined if nothing is queued
   */
  function queuedName(im) {
    return queuedNames().get(im.hash);
  }

  /**
   * Change the queue to give images a name, in place of any queued for them:
   * an entry for each, as older tabs expect (WEB-48), all in one pass over
   * the queue. One an image already has only takes that off the queue. The
   * caller saves.
   * @param {Img[]} ims
   * @param {string} name - As cleanName gives it; '' removes the images' names
   * @returns {Img[]} Those changed, leaving out any that have that name, or
   *     have it queued, already
   */
  function setNames(ims, name) {
    const changed = ims.filter((im) => name !== (queuedName(im) ?? im.name));
    if (!changed.length) return changed;
    const redo = new Set(changed.map((im) => im.hash));
    pending = [
      ...pending.filter((p) => !(p.op === 'NAME' && redo.has(p.hashes[0]))),
      ...changed.filter((im) => name !== im.name).map((im) => ({ op: 'NAME', tags: [], hashes: [im.hash], name })),
    ];
    return changed;
  }

  /**
   * Queue naming images, replacing any name queued for them before. A name
   * an image already has takes it off the queue instead. Says what was
   * queued, or why a name was refused; says nothing if nothing changed.
   * @param {Img[]} ims
   * @param {string} text - Name as typed; blank removes the images' names
   * @param {string} shown - What the name box opened with. Text still the
   *     same queues nothing, as another tab may have queued a name since
   * @returns {boolean} False if the name was refused
   */
  function queueName(ims, text, shown) {
    if (text === shown) return true;
    const { name, problem } = cleanName(text);
    if (problem) { toast(`Name not queued: ${problem}`); return false; }
    syncQueue();
    const changed = setNames(ims, name);
    if (!changed.length) return true;
    const one = ims.length === 1;
    const words = countWords(changed.map((im) => im.hash));
    if (changed.every((im) => name === im.name)) toast('Name change unqueued' + (one ? '' : ` for ${words}`));
    else if (name) toast(`Queued: name ${one ? 'this image' : words} ${name}`);
    else toast(`Queued: remove ${one ? 'this image\'s name' : `the name of ${words}`}`);
    queueShown();
    return true;
  }

  /**
   * Keep characters SIL doesn't allow out of a name box, whether typed,
   * pasted or dropped (nameChars).
   * @param {HTMLInputElement} input
   * @returns {void}
   */
  function guardNameBox(input) {
    input.addEventListener('paste', (e) => {
      const text = e.clipboardData && e.clipboardData.getData('text');
      if (!text) return;
      e.preventDefault();
      input.setRangeText(nameChars(text, true), input.selectionStart, input.selectionEnd, 'end');
    });
    input.addEventListener('input', () => {
      const clean = nameChars(input.value, false);
      if (clean === input.value) return;
      const at = Math.max(0, input.selectionStart - (input.value.length - clean.length));
      input.value = clean;
      input.setSelectionRange(at, at);
    });
  }

  /**
   * The info line's name for an image: its name, the number it shares the
   * name by in another color (as its links are named, eg Duck~2), or a
   * queued name in the color of queued tags (a queued removal struck
   * through). Without a name, the extended line shows its short hash
   * instead, and the minimal line nothing. A click edits it.
   * @param {Img} im
   * @param {boolean} extended - The info line is at its extended level
   * @returns {?HTMLElement}
   */
  function captionName(im, extended) {
    const queued = queuedName(im);
    if (!im.name && queued === undefined && !extended) return null;
    const el = document.createElement('span');
    el.className = 'lbname';
    if (queued !== undefined) {
      el.classList.add(queued ? 'queued' : 'gone');
      el.textContent = queued || im.name;
    } else if (im.name) {
      el.textContent = im.name;
      if (im.num) {
        const num = document.createElement('span');
        num.className = 'num';
        num.textContent = '~' + im.num;
        el.append(num);
      }
    } else {
      el.classList.add('muted');
      el.textContent = shortHash(im.hash);
    }
    el.title = im.name || queued ? 'Click to rename' : 'Click to name this image';
    el.addEventListener('click', () => editCaptionName(im, el));
    return el;
  }

  /**
   * Swap the info line's name for a box to edit it, without its number.
   * Enter or leaving the box queues the name (queueName); Escape cancels.
   * Pauses the slideshow, which would redraw the line.
   * @param {Img} im
   * @param {HTMLElement} el - The name, as captionName made it
   * @returns {void}
   */
  function editCaptionName(im, el) {
    stopSlideshow();
    $('lbCaption').querySelector('.slide')?.remove();
    const input = document.createElement('input');
    input.className = 'lbnameedit';
    input.value = queuedName(im) ?? im.name;
    const shown = input.value;
    input.placeholder = 'Provide optional name';
    input.autocomplete = 'off';
    input.spellcheck = false;
    guardNameBox(input);
    let done = false;
    const finish = (save) => {
      if (done) return;
      done = true;
      if (save) queueName([im], input.value, shown);
      renderCaption();
    };
    // Its keys are its own, not the full window view's
    input.addEventListener('keydown', (e) => {
      e.stopPropagation();
      if (e.key === 'Enter') {
        e.preventDefault();
        if (queueName([im], input.value, shown)) { done = true; renderCaption(); }
      } else if (e.key === 'Escape') {
        e.preventDefault();
        finish(false);
      }
    });
    input.addEventListener('blur', () => finish(true));
    el.replaceWith(input);
    input.focus();
    input.select();
  }

  /**
   * Leave the lightbox, scrolling the grid to the image last shown.
   * @returns {void}
   */
  function closeLightbox() {
    closeChipMenu();
    stopSlideshow();
    slideDelay = SLIDE_DEFAULT;
    zoom = 0;
    $('lbHelp').hidden = true;
    $('lightbox').hidden = true;
    document.body.classList.remove('lb', 'fvtree');
    renderTreeMarks();
    renderViewTreeMarks(null);
    $('lbMedia').replaceChildren();
    delete $('lbMedia').dataset.hash;
    lbPlace = null;
    centreTile(tileAt(lbIndex));
    lbIndex = -1;
  }

  /**
   * Move through the lightbox, staying within the view.
   * @param {number} step - +1 forward, -1 back
   * @returns {void}
   */
  function lightboxStep(step) {
    const i = Math.max(0, Math.min(view.length - 1, lbIndex + step));
    if (i !== lbIndex) { lbIndex = i; showLightbox(); }
  }

  /**
   * Start the slideshow, or pause it if running. It pauses itself on
   * reaching the last image.
   * @returns {void}
   */
  function toggleSlideshow() {
    if (slideTimer) {
      stopSlideshow();
      toast('Slideshow paused');
    } else {
      scheduleSlide();
      toast(`Slideshow: every ${SLIDE_DELAYS[slideDelay]}s`);
    }
    showLightbox();
  }

  /**
   * Time the next slide from now, replacing any pending one.
   * @returns {void}
   */
  function scheduleSlide() {
    clearTimeout(slideTimer);
    slideTimer = setTimeout(() => {
      const next = nextImage(lbIndex + 1);
      if (next < 0) {
        stopSlideshow();
        showLightbox();
        toast('Slideshow ended: last image');
        return;
      }
      scheduleSlide();
      lbIndex = next;
      showLightbox();
    }, SLIDE_DELAYS[slideDelay] * 1000);
  }

  /**
   * The slideshow's next stop: the first image (or video) in the view from
   * a place on, as it skips audio (WEB-36).
   * @param {number} from - Position in the view
   * @returns {number} Its position, or -1 if there is none
   */
  function nextImage(from) {
    for (let i = from; i < view.length; i++) if (!view[i].audio) return i;
    return -1;
  }

  /**
   * Return the lightbox to manual mode.
   * @returns {void}
   */
  function stopSlideshow() {
    clearTimeout(slideTimer);
    slideTimer = null;
  }

  /**
   * Move the slideshow to the next delay up or down, stopping at either
   * end. A running slideshow times its next slide with it; a paused one
   * keeps it for when it starts.
   * @param {number} step - +1 slower, -1 faster
   * @returns {void}
   */
  function slideDelayStep(step) {
    slideDelay = Math.max(0, Math.min(SLIDE_DELAYS.length - 1, slideDelay + step));
    if (slideTimer) scheduleSlide();
    toast(`Slideshow: every ${SLIDE_DELAYS[slideDelay]}s`);
    showLightbox();
  }

  // ---------------------------------------------------------------- player

  /**
   * The file the player holds.
   * @returns {?Img} null while the player is closed
   */
  function playerFile() {
    return player.list[player.at] || null;
  }

  /**
   * Whether the player's file is sounding: neither paused nor ended.
   * @returns {boolean}
   */
  function isPlaying() {
    const a = $('pAudio');
    return !!playerFile() && !a.paused && !a.ended;
  }

  /**
   * A play button, for a tile (WEB-35) or the full window view (WEB-36).
   * The click is the grid's or the view's, which know the file.
   * @param {boolean} pause - Show Pause, as its file is playing
   * @returns {HTMLButtonElement}
   */
  function playButton(pause) {
    const b = document.createElement('button');
    b.type = 'button';
    b.className = 'playb';
    b.innerHTML = '<svg class="i f"><use/></svg>';
    setPlayButton(b, pause);
    return b;
  }

  /**
   * Show Play or Pause on a play button.
   * @param {HTMLButtonElement} b
   * @param {boolean} pause
   * @returns {void}
   */
  function setPlayButton(b, pause) {
    b.querySelector('use').setAttribute('href', pause ? '#i-pause' : '#i-play');
    setTip(b, pause ? 'Pause' : 'Play');
  }

  /**
   * Name a button in its tooltip and for screen readers.
   * @param {HTMLElement} b
   * @param {string} text
   * @returns {void}
   */
  function setTip(b, text) {
    b.title = text;
    b.setAttribute('aria-label', text);
  }

  /**
   * Name the Play audio button for the audio shown (WEB-38): disabled, not
   * hidden, with none, so the buttons after it never move.
   * @returns {void}
   */
  function updatePlayBtn() {
    const n = matched.reduce((sum, im) => sum + im.audio, 0);
    const b = $('playBtn');
    b.disabled = !n;
    b.dataset.tip = n
      ? `Play ${countOf(n, 'audio file')} in the current view`
      : 'No audio files in the current view';
  }

  /**
   * A play button's click (WEB-38): pause or resume the file the player
   * holds; jump to a file of the playlist, keeping the playlist; else play
   * the file on its own, replacing any playlist.
   * @param {Img} im - An audio file
   * @returns {void}
   */
  function playFile(im) {
    if (im === playerFile()) { togglePlay(); return; }
    const at = player.isList ? player.list.indexOf(im) : -1;
    if (at >= 0) player.at = at;
    else Object.assign(player, { list: [im], at: 0, isList: false });
    player.failed = 0;
    loadTrack();
  }

  /**
   * The Play audio button (WEB-38): play the audio shown, in the order
   * shown, each file once (By Tag may show one under several tags), from
   * the first.
   * @returns {void}
   */
  function playView() {
    const seen = new Set();
    const list = view.filter((im) => im.audio && !seen.has(im) && seen.add(im));
    if (!list.length) return;
    Object.assign(player, { list, at: 0, isList: true, failed: 0 });
    loadTrack();
  }

  /**
   * Load the player's file into its audio element, from the start, and play
   * it. A browser refusing to play without a click leaves it paused; a file
   * that can't be played says so through the element's error event.
   * @returns {void}
   */
  function loadTrack() {
    const a = $('pAudio');
    const im = playerFile();
    openPlayer();
    a.src = im.src;
    renderPlayer();
    a.play().catch(renderPlayState);
    setMediaSession(im);
  }

  /**
   * Play or pause the player's file. Played again once ended, it starts over.
   * @returns {void}
   */
  function togglePlay() {
    const a = $('pAudio');
    if (!playerFile()) return;
    if (a.paused || a.ended) a.play().catch(renderPlayState);
    else a.pause();
  }

  /**
   * Move through the playlist, which wraps both ways (WEB-38). A playlist
   * of one file plays it again.
   * @param {number} step - +1 the next file, -1 the previous
   * @returns {void}
   */
  function playlistStep(step) {
    const n = player.list.length;
    player.at = (player.at + step + n) % n;
    loadTrack();
  }

  /**
   * |◀◀ (WEB-37): back to the start; in a playlist within PREV_WITHIN
   * seconds of it, the previous file.
   * @returns {void}
   */
  function playerPrev() {
    const a = $('pAudio');
    if (player.isList && a.currentTime < PREV_WITHIN) playlistStep(-1);
    else { a.currentTime = 0; renderTime(); }
  }

  /**
   * ▶▶| (WEB-37): in a playlist, the next file; a single file sits paused at
   * its end.
   * @returns {void}
   */
  function playerNext() {
    const a = $('pAudio');
    if (player.isList) { playlistStep(1); return; }
    a.pause();
    if (Number.isFinite(a.duration)) a.currentTime = a.duration;
    renderTime();
  }

  /**
   * ✕: stop, empty the playlist, and hide the player. It opens at the
   * bottom right again next time.
   * @returns {void}
   */
  function closePlayer() {
    const a = $('pAudio');
    a.pause();
    a.removeAttribute('src');
    a.load();
    Object.assign(player, { list: [], at: -1, isList: false, spot: null, failed: 0 });
    pinInfo(false);
    $('player').hidden = true;
    delete $('pArt').dataset.hash;
    if ('mediaSession' in navigator) {
      navigator.mediaSession.metadata = null;
      navigator.mediaSession.playbackState = 'none';
    }
    markPlaying();
  }

  /**
   * Show the player's file in the full window view, where its context menu
   * is, from the grid or from another file. Stops a slideshow, which would
   * move on from it. A file the view doesn't hold (filtered out since it
   * was played) can't be shown, and a toast says so.
   * @returns {void}
   */
  function jumpToPlayerFile() {
    const im = playerFile();
    if (!im) return;
    const i = view.indexOf(im);
    if (i < 0) { toast(`${titleOf(im)} isn't in the current view; change the filters to show it`, 4000); return; }
    if (slideTimer) stopSlideshow();
    openLightbox(i);
  }

  /**
   * Show the player, at the bottom right, if it isn't open already.
   * @returns {void}
   */
  function openPlayer() {
    if (!$('player').hidden) return;
    $('player').hidden = false;
    placePlayer();
  }

  /**
   * Put the player where it was dragged to, from that corner, else at the
   * bottom right, keeping it wholly in the window. Anchored to a corner,
   * it stays in that corner as the window is resized.
   * @returns {void}
   */
  function placePlayer() {
    const p = $('player');
    if (p.hidden) return;
    const at = player.spot || { h: 'right', x: 18, v: 'bottom', y: 18 };
    Object.assign(p.style, { left: '', right: '', top: '', bottom: '' });
    p.style[at.h] = at.x + 'px';
    p.style[at.v] = at.y + 'px';
    const r = p.getBoundingClientRect();
    const left = Math.max(4, Math.min(r.left, innerWidth - r.width - 4));
    const top = Math.max(4, Math.min(r.top, innerHeight - r.height - 4));
    if (left !== r.left || top !== r.top) {
      Object.assign(p.style, { left: left + 'px', top: top + 'px', right: '', bottom: '' });
    }
  }

  /**
   * Redraw the player for its file: art, title, playlist line, tooltips,
   * info, time and Play / Pause.
   * @returns {void}
   */
  function renderPlayer() {
    const im = playerFile();
    if (!im) return;
    const title = titleOf(im);
    $('pTitle').textContent = title;
    $('pTitle').title = title;
    // Only on a new file, so the art doesn't flicker on each redraw
    if ($('pArt').dataset.hash !== im.hash) {
      const art = audioArt(im);
      if (art.tagName === 'IMG') art.loading = 'eager';
      $('pArt').replaceChildren(art);
      $('pArt').dataset.hash = im.hash;
    }
    const list = player.isList;
    $('pNx').hidden = !list;
    if (list) {
      // On the last file, the first, as the playlist wraps
      $('pNxText').textContent = 'Next: ' + titleOf(player.list[(player.at + 1) % player.list.length]);
      $('pPos').textContent = `${player.at + 1} / ${player.list.length}`;
    }
    setTip($('pPrev'), list ? `Back to the start; within ${PREV_WITHIN} s, the previous file` : 'Back to the start');
    setTip($('pNext'), list ? 'Next file' : 'To the end');
    renderInfo();
    renderTime();
    renderPlayState();
  }

  /**
   * The player's file's length in whole seconds: from the data (WEB-34),
   * else the element's once it knows.
   * @returns {?number}
   */
  function playerTotal() {
    const s = playerFile()?.meta.seconds;
    const d = $('pAudio').duration;
    return s ?? (Number.isFinite(d) ? Math.round(d) : null);
  }

  /**
   * Redraw the elapsed time and the track. The total doesn't change; at the
   * end the elapsed time equals it, as the data's length is rounded.
   * @returns {void}
   */
  function renderTime() {
    if (!playerFile()) return;
    const a = $('pAudio');
    const total = playerTotal();
    const length = Number.isFinite(a.duration) && a.duration > 0 ? a.duration : total;
    const atEnd = a.ended || (!!length && a.currentTime >= length);
    let elapsed = atEnd && total !== null ? total : Math.floor(a.currentTime);
    if (total !== null) elapsed = Math.min(elapsed, total);
    $('pCur').textContent = playTime(elapsed);
    $('pDur').textContent = total === null ? '' : playTime(total);
    const pc = length ? Math.min(100, (a.currentTime / length) * 100) : 0;
    $('pFill').style.width = pc + '%';
    $('pKnob').style.left = pc + '%';
    if ('mediaSession' in navigator && navigator.mediaSession.setPositionState && Number.isFinite(a.duration)) {
      try {
        navigator.mediaSession.setPositionState({ duration: a.duration, position: Math.min(a.currentTime, a.duration), playbackRate: 1 });
      } catch (e) { /* a position the browser won't take, eg while loading */ }
    }
  }

  /**
   * Redraw Play / Pause on the player, the tiles and the full window view.
   * @returns {void}
   */
  function renderPlayState() {
    const on = isPlaying();
    $('pPlayUse').setAttribute('href', on ? '#i-pause' : '#i-play');
    setTip($('pPlay'), on ? 'Pause' : 'Play');
    if ('mediaSession' in navigator && playerFile()) navigator.mediaSession.playbackState = on ? 'playing' : 'paused';
    markPlaying();
  }

  /**
   * Outline the tile of the file the player holds, and show Pause on its
   * buttons while it plays (WEB-35, WEB-36).
   * @returns {void}
   */
  function markPlaying() {
    const im = playerFile();
    const on = isPlaying();
    for (const tile of $('grid').querySelectorAll('.tile.audio')) {
      const mine = view[tile.dataset.i] === im;
      tile.classList.toggle('playing', mine);
      setPlayButton(tile.querySelector('.playb'), mine && on);
    }
    const big = $('lbMedia').querySelector('.playb');
    if (big) setPlayButton(big, view[lbIndex] === im && on);
  }

  /**
   * Fill the player's info (WEB-37) with only the fields its file has.
   * @returns {void}
   */
  function renderInfo() {
    const im = playerFile();
    if (!im) return;
    const m = im.meta;
    const box = $('pInfo');
    box.replaceChildren();
    const line = (text, cls) => {
      if (!text) return;
      const d = document.createElement('div');
      d.textContent = text;
      if (cls) d.className = cls;
      box.append(d);
    };
    line(m.title || titleOf(im), 't');
    line([m.artist, m.year].filter(Boolean).join(' · '));
    line(m.genre, 'dim');
    line(m.album);
    // The disc only with evidence of two or more: 1/2, or 2 with no total
    const disc = saysMultiDisc(m) ? `Disc ${m.disc}` : '';
    line([disc, m.track !== null ? `Track ${m.track}` : ''].filter(Boolean).join(' - '), m.album ? 'ind' : 'dim');
    line([humanSize(im.bytes), playTime(m.seconds), im.ext].filter(Boolean).join(' · '), 'dim');
    if (player.pinned) {
      const x = document.createElement('button');
      x.type = 'button';
      x.className = 'pb sm pin-x';
      x.innerHTML = '<svg class="i"><use href="#i-x"/></svg>';
      setTip(x, 'Close');
      x.addEventListener('click', () => pinInfo(false));
      box.append(x);
    }
  }

  /**
   * Show or hide the player's info, above the player, or below it near the
   * top of the window.
   * @param {boolean} on
   * @returns {void}
   */
  function showPlayerInfo(on) {
    const pop = $('pInfo');
    pop.hidden = !on;
    if (on) pop.classList.toggle('below', $('player').getBoundingClientRect().top < pop.offsetHeight + 20);
  }

  /**
   * Pin the player's info open, with its own ✕, or unpin and hide it.
   * @param {boolean} on
   * @returns {void}
   */
  function pinInfo(on) {
    player.pinned = on;
    $('pInfoBtn').setAttribute('aria-pressed', on);
    renderInfo();
    showPlayerInfo(on);
  }

  /**
   * Set the volume from the slider's position (WEB-37). It follows loudness
   * as heard: the element's volume is the position squared, so half way is
   * a quarter of full power.
   * @param {number} position - 0 mutes, 1 is full
   * @returns {void}
   */
  function setVolume(position) {
    const a = $('pAudio');
    const s = Math.round(Math.max(0, Math.min(1, position)) * 100) / 100;
    a.muted = false;
    a.volume = s * s;
  }

  /**
   * `M` (WEB-39): mute, or restore the level muting kept.
   * @returns {void}
   */
  function toggleMute() {
    const a = $('pAudio');
    a.muted = !a.muted;
  }

  /**
   * Shift+Left and Shift+Right (WEB-39): seek within the file, stopping at
   * either end.
   * @param {number} seconds - Negative to go back
   * @returns {void}
   */
  function seekBy(seconds) {
    const a = $('pAudio');
    const length = Number.isFinite(a.duration) ? a.duration : playerTotal();
    a.currentTime = Math.max(0, Math.min(length || 0, a.currentTime + seconds));
    renderTime();
  }

  /**
   * Whether a key goes to the text it is typed in, not to the page
   * (WEB-39): the focus is in a box that takes text, or an input method is
   * composing.
   * @param {KeyboardEvent} e
   * @returns {boolean}
   */
  function isTyping(e) {
    const t = e.target;
    return e.isComposing || !!(t.matches && (t.matches('input, textarea, select') || t.isContentEditable));
  }

  /**
   * The player's keys, in the grid and the full window view alike, while
   * it is open (WEB-39): Space, `M`, Shift+Left / Right, `[` `]`, and Up /
   * Down for the volume, unless a control has used them, eg the calendar.
   * @param {KeyboardEvent} e
   * @returns {boolean} Whether the key was the player's
   */
  function playerKey(e) {
    if (!playerFile()) return false;
    const k = e.key;
    const seek = { ArrowLeft: -SEEK_STEP, ArrowRight: SEEK_STEP };
    const vol = { ArrowUp: 1, ArrowDown: -1 };
    if (k === ' ') togglePlay();
    else if (k === 'm' || k === 'M') toggleMute();
    else if (e.shiftKey && k in seek) seekBy(seek[k]);
    else if (k === '[' || k === ']') { if (player.isList) playlistStep(k === '[' ? -1 : 1); }
    else if (k in vol && !e.defaultPrevented) {
      setVolume(volumePosition() + vol[k] * VOLUME_STEP / 100);
      flashVolume();
    }
    else return false;
    return true;
  }

  /**
   * The slider's position for the element's volume.
   * @returns {number} 0 to 1
   */
  function volumePosition() {
    const a = $('pAudio');
    return a.muted ? 0 : Math.round(Math.sqrt(a.volume) * 100) / 100;
  }

  /**
   * Redraw the speaker and the slider from the element's volume.
   * @returns {void}
   */
  function renderVolume() {
    const s = volumePosition();
    const pc = Math.round(s * 100);
    $('pVolPct').textContent = pc;
    $('pVFill').style.height = pc + '%';
    $('pVKnob').style.bottom = pc + '%';
    $('pVolUse').setAttribute('href', s === 0 ? '#i-vol0' : s < 0.5 ? '#i-vol1' : '#i-vol3');
    setTip($('pVolBtn'), `Volume ${pc}%`);
  }

  /**
   * Give the browser the file playing, for the media keys and the desktop's
   * now-playing panel, and on the first file the actions. No art: Chromium
   * refuses file:// art, and the page can't read an image's bytes to make
   * a data: address of it (WEB-37).
   * @param {Img} im
   * @returns {void}
   */
  function setMediaSession(im) {
    if (!('mediaSession' in navigator) || !window.MediaMetadata) return;
    const ms = navigator.mediaSession;
    ms.metadata = new MediaMetadata({ title: titleOf(im), artist: im.meta.artist, album: im.meta.album });
    if (mediaWired) return;
    mediaWired = true;
    const a = $('pAudio');
    const actions = {
      play: () => a.play().catch(renderPlayState),
      pause: () => a.pause(),
      stop: closePlayer,
      previoustrack: playerPrev,
      nexttrack: playerNext,
      seekto: (d) => { a.currentTime = d.seekTime; },
    };
    for (const [action, fn] of Object.entries(actions)) {
      try { ms.setActionHandler(action, fn); } catch (e) { /* an action this browser doesn't offer */ }
    }
  }

  /**
   * Connect the player: its element's events, its controls, dragging, and
   * one file playing at a time.
   * @returns {void}
   */
  function wirePlayer() {
    const p = $('player');
    const a = $('pAudio');
    p.classList.toggle('native', NATIVE_PLAYER);
    a.controls = NATIVE_PLAYER;
    renderVolume();

    for (const ev of ['play', 'pause']) a.addEventListener(ev, renderPlayState);
    for (const ev of ['timeupdate', 'durationchange', 'seeked']) a.addEventListener(ev, renderTime);
    a.addEventListener('volumechange', renderVolume);
    a.addEventListener('playing', () => { player.failed = 0; });
    // From the event, never a timer, so a playlist goes on in a background tab
    a.addEventListener('ended', () => {
      if (player.isList) playlistStep(1);
      else { renderTime(); renderPlayState(); }
    });
    a.addEventListener('error', () => {
      const im = playerFile();
      if (!im || !a.getAttribute('src')) return;
      toast(`Can't play ${titleOf(im)}: missing, or not supported by this browser`);
      player.failed++;
      // On to the next, unless every file has failed in turn
      if (player.isList && player.failed < player.list.length) playlistStep(1);
      else renderPlayState();
    });
    // Starting anything that sounds stops whatever else was; muted videos
    // in the full window view don't count
    document.addEventListener('play', (e) => {
      if (e.target.muted) return;
      for (const m of document.querySelectorAll('audio, video')) {
        if (m !== e.target && !m.muted && !m.paused) m.pause();
      }
    }, true);

    // Buttons don't take the focus, so a key never presses the last one
    // clicked as well
    for (const el of [p, $('grid'), $('lbMedia')]) {
      el.addEventListener('mousedown', (e) => {
        if (e.target.closest('#player button, .playb')) e.preventDefault();
      });
    }
    $('playBtn').addEventListener('click', playView);
    $('pPlay').addEventListener('click', togglePlay);
    $('pPrev').addEventListener('click', playerPrev);
    $('pNext').addEventListener('click', playerNext);
    $('pClose').addEventListener('click', closePlayer);
    $('pJump').addEventListener('click', jumpToPlayerFile);

    // The track: a click or a drag along it moves playback there
    const track = $('pTrack');
    const seekTo = (e) => {
      const r = track.getBoundingClientRect();
      const f = Math.max(0, Math.min(1, (e.clientX - r.left) / r.width));
      const length = Number.isFinite(a.duration) ? a.duration : playerTotal();
      if (length) a.currentTime = f * length;
      // At once, not at the seek's end, so a drag follows the pointer
      renderTime();
    };
    track.addEventListener('pointerdown', (e) => {
      if (!playerFile()) return;
      track.setPointerCapture(e.pointerId);
      p.classList.add('seeking');
      seekTo(e);
    });
    track.addEventListener('pointermove', (e) => { if (track.hasPointerCapture(e.pointerId)) seekTo(e); });
    track.addEventListener('pointerup', () => p.classList.remove('seeking'));

    // Volume: hovering or clicking the speaker shows the slider, which
    // closes a moment after the pointer leaves; the wheel and a drag set it
    const vol = $('pVolBtn');
    const pop = $('pVolPop');
    const vtrack = $('pVTrack');
    let hideTimer = null;
    let sliding = false;
    const showSlider = () => {
      clearTimeout(hideTimer);
      pop.hidden = false;
      const pr = p.getBoundingClientRect();
      const br = vol.getBoundingClientRect();
      pop.style.left = (br.left + br.width / 2 - pr.left) + 'px';
      pop.classList.toggle('below', pr.top < pop.offsetHeight + 12);
    };
    const hideSoon = (ms = 450) => {
      clearTimeout(hideTimer);
      hideTimer = setTimeout(() => {
        // A key's flash leaves it open under the pointer, as hovering would
        if (!sliding && !vol.matches(':hover') && !pop.matches(':hover')) pop.hidden = true;
      }, ms);
    };
    flashVolume = () => { showSlider(); hideSoon(1200); };
    for (const el of [vol, pop]) {
      el.addEventListener('mouseenter', showSlider);
      el.addEventListener('mouseleave', () => hideSoon());
      el.addEventListener('wheel', (e) => {
        e.preventDefault();
        showSlider();
        setVolume(volumePosition() + (e.deltaY < 0 ? 0.05 : -0.05));
      }, { passive: false });
    }
    vol.addEventListener('click', () => { if (pop.hidden) showSlider(); else pop.hidden = true; });
    const fromY = (e) => {
      const r = vtrack.getBoundingClientRect();
      setVolume(1 - (e.clientY - r.top) / r.height);
    };
    vtrack.addEventListener('pointerdown', (e) => {
      sliding = true;
      vtrack.setPointerCapture(e.pointerId);
      fromY(e);
    });
    vtrack.addEventListener('pointermove', (e) => { if (sliding) fromY(e); });
    vtrack.addEventListener('pointerup', () => { sliding = false; });

    // Info: shown while hovering ⓘ, pinned by a click
    const info = $('pInfoBtn');
    info.addEventListener('mouseenter', () => { if (!player.pinned) showPlayerInfo(true); });
    info.addEventListener('mouseleave', () => { if (!player.pinned) showPlayerInfo(false); });
    info.addEventListener('click', () => pinInfo(!player.pinned));

    // Dragged by any part that isn't a control, then anchored to the
    // nearest corner
    let grab = null;
    p.addEventListener('pointerdown', (e) => {
      if (e.button !== 0 || e.target.closest('button, .p-track, .p-volpop, .p-infopop, audio')) return;
      const r = p.getBoundingClientRect();
      grab = { x: e.clientX - r.left, y: e.clientY - r.top };
      p.setPointerCapture(e.pointerId);
      p.classList.add('dragging');
    });
    p.addEventListener('pointermove', (e) => {
      if (!grab) return;
      const r = p.getBoundingClientRect();
      const left = Math.max(4, Math.min(e.clientX - grab.x, innerWidth - r.width - 4));
      const top = Math.max(4, Math.min(e.clientY - grab.y, innerHeight - r.height - 4));
      Object.assign(p.style, { left: left + 'px', top: top + 'px', right: '', bottom: '' });
    });
    const drop = () => {
      if (!grab) return;
      grab = null;
      p.classList.remove('dragging');
      const r = p.getBoundingClientRect();
      const h = r.left + r.width / 2 < innerWidth / 2 ? 'left' : 'right';
      const v = r.top + r.height / 2 < innerHeight / 2 ? 'top' : 'bottom';
      player.spot = {
        h, x: Math.round(h === 'left' ? r.left : innerWidth - r.right),
        v, y: Math.round(v === 'top' ? r.top : innerHeight - r.bottom),
      };
      placePlayer();
    };
    p.addEventListener('pointerup', drop);
    p.addEventListener('pointercancel', drop);
    window.addEventListener('resize', placePlayer);
  }

  // ------------------------------------------------------ right-click menu

  /**
   * Restore the recent tags saved by noteRecent.
   * @returns {void}
   */
  function loadRecent() {
    try { recentTags = JSON.parse(localStorage.getItem(recentKey) || '[]'); } catch (e) { recentTags = []; }
    if (!Array.isArray(recentTags)) recentTags = [];
  }

  /**
   * Move tags just added to the top of the recent list, and save it.
   * @param {string[]} tags - In the order added; the last ends up first
   * @returns {void}
   */
  function noteRecent(tags) {
    for (const t of tags) {
      recentTags = [t].concat(recentTags.filter((x) => x.toLowerCase() !== t.toLowerCase()));
    }
    recentTags = recentTags.slice(0, RECENT_KEEP);
    try { localStorage.setItem(recentKey, JSON.stringify(recentTags)); } catch (e) { /* private mode */ }
  }

  /**
   * Whether a tag is pinned (WEB-52), as this tab last read the pins.
   * @param {string} tag - Full path, any case
   * @returns {boolean}
   */
  function isPinned(tag) {
    const l = tag.toLowerCase();
    return pins.some((t) => t.toLowerCase() === l);
  }

  /**
   * Add a tag to this tab's copy of the pins, or take it out. One already
   * as asked is left as it is.
   * @param {string} tag - Full path, any case
   * @param {boolean} on - Whether it is to be pinned
   * @returns {void}
   */
  function applyPin(tag, on) {
    if (isPinned(tag) === on) return;
    const l = tag.toLowerCase();
    pins = on ? [...pins, tag] : pins.filter((t) => t.toLowerCase() !== l);
  }

  /**
   * Take up the pins other tabs saved, and show them. Changes the browser
   * refused to save stay. Storage it won't read leaves the copy as it is.
   * @returns {void}
   */
  function syncPins() {
    let text;
    try { text = localStorage.getItem(pinKey); } catch (e) { return; }
    if (text === pinsSeen) return;
    pinsSeen = text;
    let saved = null;
    try { saved = JSON.parse(text); } catch (e) { /* unreadable, so none */ }
    pins = [];
    for (const t of Array.isArray(saved) ? saved : []) if (t && typeof t === 'string') applyPin(t, true);
    for (const { tag, on } of pinsUnsaved.values()) applyPin(tag, on);
    showPins();
  }

  /**
   * Pin and unpin tags in every tab of the library: the saved pins are
   * reread, those changed, and saved, in one save.
   * @param {string[]} add - Full paths to pin
   * @param {string[]} [remove=[]] - Full paths to unpin
   * @returns {void}
   */
  function changePins(add, remove = []) {
    syncPins();
    for (const [tags, on] of [[add, true], [remove, false]]) {
      for (const tag of tags) {
        applyPin(tag, on);
        pinsUnsaved.set(tag.toLowerCase(), { tag, on });
      }
    }
    const text = JSON.stringify(pins);
    try {
      if (text !== pinsSeen) localStorage.setItem(pinKey, text);
      pinsSeen = text;
      pinsUnsaved.clear();
    } catch (e) { /* storage off or full */ }
    showPins();
  }

  /**
   * Pin or unpin a tag (changePins), and say so. It sets what the control
   * clicked said, rather than toggling, as another tab may have done it.
   * @param {string} tag - Full path
   * @param {boolean} on - Whether to pin it
   * @returns {void}
   */
  function setPinned(tag, on) {
    changePins(on ? [tag] : [], on ? [] : [tag]);
    toast(`${on ? 'Pinned' : 'Unpinned'}: ${tag}`);
  }

  /**
   * Pin or unpin a tag's children (WEB-52), and say how many changed, asking
   * first if it would add more than PIN_ASK_OVER pins. Only those to change
   * when it asks are pinned, not one another tab unpins meanwhile.
   * @param {string[]} tags - Full paths (childPins)
   * @param {boolean} on - Whether to pin them
   * @returns {void}
   */
  function setChildPins(tags, on) {
    const toChange = (list) => { syncPins(); return list.filter((t) => isPinned(t) !== on); };
    const asked = toChange(tags);
    const act = () => {
      const changed = toChange(asked);
      changePins(on ? changed : [], on ? [] : changed);
      const did = on ? 'Pinned' : 'Unpinned';
      if (!changed.length) toast(`Already ${did.toLowerCase()}`);
      else toast(changed.length === 1 ? `${did}: ${changed[0]}` : `${did} ${countOf(changed.length, 'tag')}`);
    };
    if (!on || asked.length <= PIN_ASK_OVER) { act(); return; }
    const dlg = $('pinKidsDlg');
    $('pinKidsSay').textContent = `This will pin ${countOf(asked.length, 'more tag')}`;
    $('pinKidsGo').textContent = `Pin ${countOf(asked.length, 'tag')}`;
    dlg.querySelector('form').onsubmit = act;
    dlg.showModal();
    $('pinKidsCancel').focus();
  }

  /**
   * Ask whether to unpin every tag, and do so. Only those pinned when it asks
   * are unpinned, not one another tab pins meanwhile.
   * @returns {void}
   */
  function askClearPins() {
    syncPins();
    const asked = [...pins];
    if (!asked.length) return;
    const dlg = $('pinDlg');
    dlg.querySelector('form').onsubmit = () => {
      changePins([], asked);
      toast(`Unpinned ${countOf(asked.length, 'tag')}`);
    };
    dlg.showModal();
    $('pinCancel').focus();
  }

  /**
   * Show the pins where they appear: an open context menu's pane, its recent
   * tags, which leave them out, the entries that pin and unpin of an open
   * tree menu or chip menu, and an address that holds pins.
   * @returns {void}
   */
  function showPins() {
    keepUrlPins();
    if (!$('tagMenu').hidden) {
      renderRecent();
      renderPins();
      const r = $('tagMenu').getBoundingClientRect();
      placeTagMenu(r.left, r.top);
    }
    showChipEntries();
    if (treeEntry) renderTreePins();
  }

  /**
   * How a file stands with a tag, the queue included: a field tag by its
   * preview, or as the rule.
   * @param {string} hash
   * @param {string} tag
   * @param {Object[]} [entries] - The queue entries naming the file, if the
   *     caller has them (entriesOf)
   * @returns {('has'|'removing'|'adding'|'')} 'removing' for a tag it has
   *     with its removal queued; '' for one it neither has nor has queued
   */
  function tagStanding(hash, tag, entries = entriesOf([hash]).get(hash)) {
    const im = imageByHash.get(hash);
    const t = keyFor(im, tag);
    const queued = (op) => entries.some((p) => p.op === op && p.tags.some((x) => keyFor(im, x) === t));
    if (im && fileHasTag(im, tag) === true) return queued('UNTAG') ? 'removing' : 'has';
    return queued('TAG') ? 'adding' : '';
  }

  /**
   * The queue entries naming each of some files, found in one pass, as the
   * context menu asks how a large selection stands with dozens of tags. Tag
   * tree changes name no files (WEB-41), so are in none.
   * @param {string[]} hashes
   * @returns {Map<string, Object[]>} By hash, in queue order
   */
  function entriesOf(hashes) {
    const out = new Map(hashes.map((h) => [h, []]));
    for (const p of pending) for (const h of p.hashes || []) out.get(h)?.push(p);
    return out;
  }

  /**
   * Whether a recent tag is ticked: every image the menu targets has it, or
   * has it queued to be added, and none has its removal queued.
   * @param {string} tag
   * @param {Map<string, Object[]>} entries - The menu's images' (entriesOf)
   * @returns {boolean}
   */
  function menuHasTag(tag, entries) {
    return menuHashes.every((h) => ['has', 'adding'].includes(tagStanding(h, tag, entries.get(h))));
  }

  /**
   * The address Open in new tab (WEB-43) gives a file: for a named one its
   * date tag's link, eg tags/Date/2026/2026-12-27/Duck~2.png, so that
   * saving it offers the name; else the stored file.
   * @param {Img} im
   * @returns {string} Path from the page, encoded where it holds the name
   */
  function openPath(im) {
    if (!im.name || !im.date) return im.src;
    const file = `${im.name}${im.num ? '~' + im.num : ''}.${im.ext}`;
    return ['tags', 'Date', im.date.slice(0, 4), im.date, file].map(encodeURIComponent).join('/');
  }

  /**
   * Open the tag menu for some images: the menu bar (WEB-43), for the
   * image clicked, and a box to name the images (WEB-26), then a box to type
   * a tag, over the recent tags, with the pinned tags beside it (WEB-52). It
   * is placed so the most recent tag is under the pointer, then moved as little
   * as needed to fit in the window.
   * @param {Img} im - Image clicked, which the menu bar acts on
   * @param {number} i - Its position in the view, for the menu's Bookmark
   * @param {string[]} hashes - Images to tag or name: the image, or the
   *     selection holding it
   * @param {number} x - Pointer position, in CSS pixels from the window's left
   * @param {number} y - Pointer position, from the window's top
   * @param {boolean} [toName=false] - Focus the name box, its text selected,
   *   rather than the tag box
   * @returns {void}
   */
  function openTagMenu(im, i, hashes, x, y, toName = false) {
    closeTreeMenu();
    closeChipMenu();
    syncPins();
    closeGearMenu();
    menuDragged = false;
    aimTagMenu(im, i, hashes);
    renderRecent();
    $('tmInput').value = '';
    const menu = $('tagMenu');
    menu.hidden = false;
    renderPins();
    const first = $('tmRecent').querySelector('button') || $('tmInput');
    const r = menu.getBoundingClientRect();
    const f = first.getBoundingClientRect();
    placeTagMenu(x - r.width / 2, y - (f.top - r.top + f.height / 2));
    if (toName) { $('tmName').focus(); $('tmName').select(); } else $('tmInput').focus();
  }

  /**
   * Point the tag menu at some images: its menu bar, name box, headings and
   * the Similar sort's entries. The caller sees to its recent and pinned tags.
   * @param {Img} im - As openTagMenu has them
   * @param {number} i
   * @param {string[]} hashes
   * @returns {void}
   */
  function aimTagMenu(im, i, hashes) {
    menuImage = im;
    menuIndex = i;
    menuHashes = hashes;
    const open = im.audio ? 'Open audio in new tab' : 'Open image in new tab';
    $('tmOpen').href = openPath(im);
    $('tmOpen').dataset.tip = open;
    $('tmOpen').setAttribute('aria-label', open);
    const mark = 'Update URL with SIL settings and this ' + (im.audio ? 'audio' : 'image');
    $('tmBookmark').dataset.tip = mark;
    $('tmBookmark').setAttribute('aria-label', mark);
    showMenuSelect();
    $('tmKeep').hidden = !dupesShown(im).length;
    $('tmNotDupes').hidden = !toReview(im).size;
    $('tmHead').textContent = 'Add a tag to ' + targetWords(hashes, true);
    // In the full window view it targets the image shown, selected or not
    const selection = $('lightbox').hidden && selected.has(im.hash);
    $('tmNameHead').hidden = !selection;
    const noun = hashes.some((h) => imageByHash.get(h)?.audio) ? 'selected file' : 'selected image';
    $('tmNameHead').textContent = selection ? `Update name for ${countOf(hashes.length, noun)}` : '';
    showMenuName();
  }

  /**
   * Whether a key moves between images with the tag menu open (WEB-24): only
   * in the full window view, and not under the gear menu. Page Up and Page
   * Down do from its text boxes too, where the arrow keys move the cursor.
   * @param {KeyboardEvent} e - One of STEP_KEYS
   * @returns {boolean}
   */
  function menuSteps(e) {
    if ($('lightbox').hidden || !$('tmGearMenu').hidden) return false;
    if (e.ctrlKey || e.metaKey || e.altKey || e.isComposing) return false;
    return e.key.startsWith('Page') || !isTyping(e);
  }

  /**
   * Move through the full window view with the tag menu open, which stays
   * where it is and targets the image then shown. A name typed is queued for
   * the image being left; if refused, or at either end, nothing moves.
   * @param {number} step - +1 forward, -1 back
   * @returns {void}
   */
  function stepTagMenu(step) {
    if (!view[lbIndex + step] || !queueMenuName()) return;
    lightboxStep(step);
    hideTreeTip();
    const im = view[lbIndex];
    aimTagMenu(im, lbIndex, [im.hash]);
    // The same recent tags and pins, so none moves, nor loses the focus
    refreshTagMenu();
    // Ready to type the next name over this one
    if (document.activeElement === $('tmName')) $('tmName').select();
    refreshMenuComplete();
  }

  /**
   * List the recent tags in the tag menu (WEB-25), but for those pinned, by
   * the tag meant, as the pane beside it has them.
   * @returns {void}
   */
  function renderRecent() {
    popRecentTag(null);
    const pinned = new Set(pins.map((t) => keyFor(null, t)));
    const listed = recentTags.filter((t) => !pinned.has(keyFor(null, t))).slice(0, RECENT_MAX);
    const entries = entriesOf(menuHashes);
    const recent = listed.map((t) => {
      const b = document.createElement('button');
      b.type = 'button';
      b.dataset.tag = t;
      b.textContent = t;
      b.classList.toggle('field', isFieldTag(t));
      tickRecent(b, entries);
      b.addEventListener('click', () => menuToggle(t, b.classList.contains('has')));
      return b;
    });
    if (!recent.length) {
      const none = document.createElement('div');
      none.className = 'none';
      none.textContent = recentTags.length ? 'Your recent tags are all pinned' : 'No recent tags yet';
      recent.push(none);
    }
    $('tmRecent').replaceChildren(...recent);
  }

  /**
   * Where a menu goes along one side of the window: as wanted, or moved as
   * little as needed to keep a margin of 8 pixels from the edges. One with no
   * room (CSS caps menus' heights) is held to the top or left.
   * @param {number} want - CSS pixels from the window's left or top
   * @param {number} size - The menu's width or height
   * @param {number} room - The window's
   * @returns {number}
   */
  function fitMenu(want, size, room) {
    return Math.max(8, Math.min(want, room - size - 8));
  }

  /**
   * Place the tag menu and, beside it, the pinned tags pane (WEB-52), moved
   * as little as needed to fit both in the window; or, once dragged, to keep
   * them in reach (reachTagMenu).
   * @param {number} left - Where the menu is wanted, in CSS pixels
   * @param {number} top
   * @param {number} [least=PANE_LEAST] - The pane's least width
   * @returns {void}
   */
  function placeTagMenu(left, top, least = PANE_LEAST) {
    const menu = $('tagMenu'), pane = $('pinPane');
    const r = menu.getBoundingClientRect();
    const m = 8, gap = PANE_GAP;
    let width = r.width;
    if (!pane.hidden) {
      pane.style.height = r.height + 'px';
      width += gap + sizePinPane(least, window.innerWidth - r.width - gap - 2 * m);
    }
    if (menuDragged) reachTagMenu(left, top);
    else putTagMenu(fitMenu(left, width, window.innerWidth), fitMenu(top, r.height, window.innerHeight));
  }

  /**
   * Put the tag menu at a place, and the pinned tags pane at its right.
   * @param {number} x - CSS pixels from the window's left
   * @param {number} y - And from its top
   * @returns {void}
   */
  function putTagMenu(x, y) {
    const menu = $('tagMenu');
    Object.assign(menu.style, { left: x + 'px', top: y + 'px' });
    Object.assign($('pinPane').style, { left: x + menu.offsetWidth + PANE_GAP + 'px', top: y + 'px' });
  }

  /**
   * Put a dragged tag menu (WEB-53) at a place, perhaps partly out of the
   * window, but moved as little as needed for it to be dragged back: with its
   * menu bar's whole height in the window, and REACH pixels of the width of the
   * bar's blank end, or of the pinned tags pane's header.
   * @param {number} left - Where the menu is wanted, in CSS pixels
   * @param {number} top
   * @returns {void}
   */
  function reachTagMenu(left, top) {
    const menu = $('tagMenu'), pane = $('pinPane');
    const at = menu.getBoundingClientRect(), bar = $('tmBar').getBoundingClientRect();
    // From the menu's corner. In a low window the menu may be scrolled
    const barTop = bar.top - at.top + menu.scrollTop;
    const first = $('tmBar').lastElementChild.getBoundingClientRect().right - at.left;
    // The pane may be yet to be put beside the menu, so only its own widths count
    const last = pane.hidden ? bar.right - at.left
      : at.width + PANE_GAP + $('pinClear').getBoundingClientRect().left - pane.getBoundingClientRect().left;
    const within = (want, least, most) => Math.max(least, Math.min(want, most));
    putTagMenu(within(left, REACH - last, window.innerWidth - REACH - first),
      within(top, -barTop, window.innerHeight - barTop - bar.height));
  }

  /**
   * Whether a press is on a part that drags the tag menu (WEB-53): its menu
   * bar or the pinned tags pane, but for their buttons and the scrollbar.
   * @param {MouseEvent} e - On #tmBar or #pinPane
   * @returns {boolean}
   */
  function pressDrags(e) {
    if (e.button !== 0 || e.target.closest('button, a')) return false;
    const box = $('pinChips');
    return e.target !== box || e.clientX < box.getBoundingClientRect().left + box.clientWidth;
  }

  /**
   * Let the tag menu and its pinned tags pane be dragged, as one (WEB-53).
   * @returns {void}
   */
  function wireMenuDrag() {
    for (const part of [$('tmBar'), $('pinPane')]) {
      // Keeps the focus where it is, and selects no text
      part.addEventListener('mousedown', (e) => { if (pressDrags(e)) e.preventDefault(); });
      part.addEventListener('pointerdown', (e) => {
        if (!pressDrags(e)) return;
        const r = $('tagMenu').getBoundingClientRect();
        menuGrab = { x: e.clientX - r.left, y: e.clientY - r.top };
        part.setPointerCapture(e.pointerId);
      });
      part.addEventListener('pointermove', (e) => {
        if (!menuGrab) return;
        const r = $('tagMenu').getBoundingClientRect();
        const left = e.clientX - menuGrab.x, top = e.clientY - menuGrab.y;
        // Browsers may report a move for a press at rest
        if (!menuDragged && Math.hypot(left - r.left, top - r.top) < 1) return;
        menuDragged = true;
        // These are placed by where the menu was. The press closed the gear menu
        $('complete').hidden = true;
        hideTreeTip();
        reachTagMenu(left, top);
      });
      // After the button's release too, and if the browser takes the pointer
      part.addEventListener('lostpointercapture', () => { menuGrab = null; });
    }
  }

  /**
   * Make the pinned tags pane as narrow as shows every chip whole at its
   * height, or as wide as allowed, where it scrolls.
   * @param {number} least - CSS pixels
   * @param {number} most - The room there is, which wins over least
   * @returns {number} The width given
   */
  function sizePinPane(least, most) {
    const pane = $('pinPane'), box = $('pinChips');
    const set = (w) => { pane.style.width = w + 'px'; return box.scrollHeight <= box.clientHeight; };
    // Measured without a scrollbar, as one left from a narrower try takes room
    box.style.overflowY = 'hidden';
    let hi = Math.floor(most);
    if (!set(hi)) { box.style.overflowY = ''; return hi; }
    const edges = hi - box.clientWidth;
    const widest = Math.max(...[...box.children].map((b) => b.getBoundingClientRect().width));
    let lo = Math.min(hi, Math.ceil(Math.max(least, widest + edges)));
    // Wider never needs more rows, so halve the range
    while (lo < hi) {
      const mid = Math.floor((lo + hi) / 2);
      if (set(mid)) hi = mid; else lo = mid + 1;
    }
    set(hi);
    box.style.overflowY = '';
    return hi;
  }

  /**
   * The names the pinned tags pane shows: each tag's last level, or, where
   * that is the same for several ignoring case, as many as tell them apart.
   *   ['Animal/Dog', 'Toy/Dog', 'Animal/Cat'] -> 'Animal/Dog', 'Toy/Dog', 'Cat'
   * @param {string[]} tags - Full paths, each once ignoring case
   * @returns {Map<string, string>} By path
   */
  function pinNames(tags) {
    const depth = new Map(tags.map((t) => [t, 1]));
    const name = (t) => t.split('/').slice(-depth.get(t)).join('/');
    for (let more = true; more;) {
      more = false;
      const same = new Map();
      for (const t of tags) {
        const k = name(t).toLowerCase();
        same.set(k, [...(same.get(k) || []), t]);
      }
      for (const group of same.values()) {
        if (group.length === 1) continue;
        for (const t of group) {
          if (name(t) === t) continue;
          depth.set(t, depth.get(t) + 1);
          more = true;
        }
      }
    }
    return new Map(tags.map((t) => [t, name(t)]));
  }

  /**
   * Fill the pinned tags pane (WEB-52) with a chip for each pin, or hide it if
   * there are none. The caller places it (placeTagMenu).
   * @returns {void}
   */
  function renderPins() {
    const box = $('pinChips');
    $('pinPane').hidden = !pins.length;
    const focused = box.contains(document.activeElement) ? document.activeElement.dataset.tag : null;
    const names = pinNames(pins);
    const order = (a, b) => a.localeCompare(b, undefined, { sensitivity: 'base' });
    box.replaceChildren(...[...pins].sort((a, b) => order(names.get(a), names.get(b)) || order(a, b)).map((t) => {
      const b = document.createElement('button');
      b.type = 'button';
      b.dataset.tag = t;
      const count = document.createElement('span');
      count.className = 'n';
      b.append(names.get(t), count);
      b.addEventListener('click', () => pinToggle(b));
      return b;
    }));
    markPins();
    if (focused) [...box.children].find((b) => b.dataset.tag === focused)?.focus();
  }

  /**
   * How several files stand with a tag, or with an operation tag's operation,
   * the queue included.
   * @param {string} tag
   * @param {string[]} hashes
   * @param {Map<string, Object[]>} entries - Theirs (entriesOf)
   * @returns {{alike: ?string, n: number, of: number}} How they all stand, as
   *     tagStanding gives it, or 'op' or 'remove' (SILREMOVE) if queued for the
   *     operation; null if they differ. How many will have the tag, or are
   *     queued for it, of how many it can go to
   */
  function standings(tag, hashes, entries) {
    const op = OP_TAGS[tag]?.op;
    const counted = (op && gifHashes(op, hashes)?.hashes) || hashes;
    const all = counted.map((h) => (op
      ? (entries.get(h).some((p) => p.op === op) ? (op === 'REMOVE' ? 'remove' : 'op') : '')
      : tagStanding(h, tag, entries.get(h))));
    return {
      alike: all.every((s) => s === all[0]) ? all[0] || '' : null,
      n: all.filter((s) => s && s !== 'removing').length,
      of: counted.length,
    };
  }

  /**
   * Color the pinned tags' chips by how the images the tag menu targets stand
   * with them, the queue included; or count those that will have the tag, if
   * they differ. aria-pressed holds whether a click removes it from them all.
   * @returns {void}
   */
  function markPins() {
    const entries = entriesOf(menuHashes);
    for (const b of $('pinChips').children) {
      const t = b.dataset.tag;
      const { alike, n, of } = standings(t, menuHashes, entries);
      b.className = alike || '';
      b.classList.toggle('missing', !OP_TAGS[t] && !tagExpected(t));
      b.querySelector('.n').textContent = alike === null ? ` ${n.toLocaleString()}/${of.toLocaleString()}` : '';
      b.setAttribute('aria-pressed', n && n === of ? 'true' : n ? 'mixed' : 'false');
      b.title = pinTip(t, b.classList.contains('missing'));
    }
  }

  /**
   * Whether the library has the tag a path means, or will once the queue is
   * run. A field tag always counts, as SIL names its tags.
   * @param {string} tag - Full path
   * @returns {boolean}
   */
  function tagExpected(tag) {
    if (isFieldTag(tag)) return true;
    const k = tagKey(tag);
    if (tagSpelling.has(k) || tagCount.has(k)) return true;
    const made = (p) => (p.op === 'TAG' ? p.tags : isTreeChange(p) && !p.target.startsWith('!') ? [p.target] : []);
    return pending.some((p) => made(p).some((t) => `${keyFor(null, t)}/`.startsWith(k + '/')));
  }

  /**
   * The tag another stands for: a LINK alias's target, or what a remapped tag
   * became.
   * @param {string} tag - Full path
   * @returns {string} As the library spells it; '' for a tag that is itself
   */
  function standsFor(tag) {
    if (OP_TAGS[tag] || isFieldTag(tag)) return '';
    const k = tagKey(tag);
    return k === tag.toLowerCase() ? '' : tagSpelling.get(k) || k;
  }

  /**
   * A pinned chip's tooltip: its full path, and the tag it stands for if
   * another (a LINK alias, or a tag since remapped).
   * @param {string} tag - Full path
   * @param {boolean} missing - Neither the library nor the queue has it
   * @returns {string}
   */
  function pinTip(tag, missing) {
    if (OP_TAGS[tag]) return `${tag}\n${OP_TAGS[tag].note}`;
    if (isFieldTag(tag)) return previewLines(tag, menuHashes);
    const target = standsFor(tag);
    return tag + (target ? ` → ${target}` : '') +
      (missing ? "\nThis tag isn't in the library. A click would create it" : '');
  }

  /**
   * Act on a pinned tag's chip clicked (WEB-52), for every image the tag menu
   * targets, leaving the menu open. What the chip showed decides which way,
   * whatever another tab has queued since.
   * @param {HTMLElement} b - The chip
   * @returns {void}
   */
  function pinToggle(b) {
    toggleAny(b.dataset.tag, b.getAttribute('aria-pressed') === 'true', menuHashes);
  }

  /**
   * Toggle a tag (toggleTag), or an operation tag's operation, on some files,
   * and say so in a toast. An operation shown as on is taken off them all;
   * any other is queued for those without it.
   * @param {string} tag
   * @param {boolean} on - Whether it was shown as on for all of them
   * @param {string[]} hashes
   * @returns {void}
   */
  function toggleAny(tag, on, hashes) {
    if (!OP_TAGS[tag]) { toggleTag(tag, on, hashes); return; }
    if (!on) { queueOpTag(tag, hashes); return; }
    const { op, verb } = OP_TAGS[tag];
    syncQueue();
    const had = hashes.filter((h) => opQueued(op, h));
    const words = (list) => verb.replace('{n}', op === 'MAKEGIF' ? countOf(list.length, 'image') : targetWords(list));
    if (!had.length) { toast(`Already unqueued in another tab: ${words(hashes)}`); return; }
    dropOp(op, had);
    toast(`Unqueued: ${words(had)}`);
    queueShown();
  }

  /**
   * The images the tag menu's name box names (WEB-26).
   * @returns {Img[]}
   */
  function menuTargets() {
    return menuHashes.map((h) => imageByHash.get(h)).filter(Boolean);
  }

  /**
   * Show in the tag menu's name box the name its images share, queued or
   * their own; or nothing, with a hint saying how many they have, if their
   * names differ. No name counts as one.
   * @returns {void}
   */
  function showMenuName() {
    const names = new Set(menuTargets().map((im) => queuedName(im) ?? im.name));
    menuMixed = names.size > 1;
    menuName = $('tmName').value = menuMixed ? '' : [...names][0] ?? '';
    $('tmName').placeholder = menuMixed ? `${names.size.toLocaleString()} distinct titles in selection` : 'Optional name';
  }

  /**
   * Whether the tag menu's name box was changed. Where names differed, one
   * left without a name to give (eg only spaces) wasn't, as it must not
   * remove them all.
   * @returns {boolean}
   */
  function menuNameTyped() {
    const text = $('tmName').value;
    return text !== menuName && !(menuMixed && !cleanName(text).name);
  }

  /**
   * Queue the name typed in the tag menu, if any, for the images it targets.
   * @returns {boolean} False if the name was refused
   */
  function queueMenuName() {
    return !menuNameTyped() || queueName(menuTargets(), $('tmName').value, menuName);
  }

  /**
   * Tick a recent tag of the tag menu, or not, by the queue as it is
   * (menuHasTag), with its tooltip.
   * @param {HTMLElement} b - The tag's button
   * @param {Map<string, Object[]>} entries - The menu's images' (entriesOf)
   * @returns {void}
   */
  function tickRecent(b, entries) {
    const t = b.dataset.tag, has = menuHasTag(t, entries);
    b.querySelector('.tick')?.remove();
    b.classList.toggle('has', has);
    if (has) b.prepend(glyph('tick', '✓ '));
    b.title = [has ? 'Click to remove this tag' : '', isFieldTag(t) ? previewLines(t, menuHashes) : '']
      .filter(Boolean).join('\n');
  }

  /**
   * Show changes in the tag menu, if open: to the queue, made in its pinned
   * tags pane or another tab (WEB-48), or to its target. That is, its ticks,
   * the pane's colors, its name box unless in use, and the gear menu's arrows.
   * @returns {void}
   */
  function refreshTagMenu() {
    if ($('tagMenu').hidden || !menuImage) return;
    popRecentTag(null);
    const entries = entriesOf(menuHashes);
    for (const b of $('tmRecent').querySelectorAll('button')) tickRecent(b, entries);
    if (!$('pinPane').hidden) markPins();
    // The pane never narrower, so the chips move as little as can be
    const r = $('tagMenu').getBoundingClientRect();
    placeTagMenu(r.left, r.top, $('pinPane').offsetWidth);
    const box = $('tmName');
    if (box.value === menuName && document.activeElement !== box) showMenuName();
    if (!$('tmGearMenu').hidden) openGearMenu(document.activeElement?.dataset.tag);
  }

  /**
   * Show a recent tag of the tag menu whole, over the menu, when it is cut
   * short, as the mouse is over it; or hide it. The copy takes no clicks, so
   * they reach the tag under it. It moves left as needed to fit the window.
   * @param {?HTMLElement} b - The tag's button in #tmRecent; null to hide
   * @returns {void}
   */
  function popRecentTag(b) {
    const pop = $('tmPop');
    if (!b || b.scrollWidth <= b.clientWidth + 1) { pop.hidden = true; return; }
    pop.className = b.classList.contains('has') ? 'has' : b.classList.contains('field') ? 'field' : '';
    pop.replaceChildren(...[...b.childNodes].map((n) => n.cloneNode(true)));
    pop.hidden = false;
    // Less its border, so the text lies over the tag's own
    const r = b.getBoundingClientRect();
    pop.style.left = Math.max(8, Math.min(r.left - 1, window.innerWidth - pop.offsetWidth - 8)) + 'px';
    pop.style.top = r.top - 1 + 'px';
  }

  /**
   * Show in the menu bar's Select icon (WEB-43) whether the file clicked
   * is selected.
   * @returns {void}
   */
  function showMenuSelect() {
    const on = !!menuImage && selected.has(menuImage.hash);
    const b = $('tmSelect');
    b.setAttribute('aria-pressed', on);
    b.dataset.tip = on ? 'Unselect' : 'Select';
    b.setAttribute('aria-label', b.dataset.tip);
  }

  /**
   * Select or unselect the file the tag menu was opened on, as Ctrl+click
   * does. The menu keeps its target and heading.
   * @returns {void}
   */
  function menuToggleSelect() {
    const im = menuImage;
    if (!im) return;
    const i = view.indexOf(im);
    if (i >= 0) toggleSelect(i, false);
    else {
      if (selected.has(im.hash)) selected.delete(im.hash); else selected.add(im.hash);
      refreshTiles();
    }
    if (!$('lightbox').hidden) showLightbox();
    showMenuSelect();
  }

  /**
   * Open the gear menu (WEB-43) under the gear: the operation tags by
   * friendly name, then Copy ID, for the file clicked alone. Each entry's
   * tooltip, beside the menu, says what it does; an operation already
   * queued for the file has a ↶ arrow that takes it out (WEB-27). The
   * entry under the pointer takes the focus, so it and the one the keys
   * move to are one: only one is marked at a time.
   * @param {string} [focusTag] - The entry to focus, eg after its arrow
   *     was clicked; else the first
   * @returns {void}
   */
  function openGearMenu(focusTag) {
    const im = menuImage;
    if (!im) return;
    const gm = $('tmGearMenu');
    const head = document.createElement('div');
    head.className = 'gh';
    head.textContent = 'Add SIL utility actions to manifest:';
    const item = (tag, label, tip, cls, run, queued) => {
      const row = document.createElement('div');
      row.className = 'gi ' + cls;
      const slot = document.createElement('span');
      slot.className = 'slot';
      if (queued) {
        const u = document.createElement('button');
        u.type = 'button';
        u.className = 'undo';
        u.dataset.tip = `Cancel the currently-queued ${tag} request`;
        u.setAttribute('aria-label', u.dataset.tip);
        u.innerHTML = '<svg class="i sm"><use href="#i-undo"/></svg>';
        u.addEventListener('click', () => {
          unqueueOp(OP_TAGS[tag].op, im.hash);
          openGearMenu(tag);
        });
        slot.append(u);
      }
      const b = document.createElement('button');
      b.type = 'button';
      b.setAttribute('role', 'menuitem');
      b.className = 'e';
      b.dataset.tag = tag;
      b.textContent = label;
      b.addEventListener('click', run);
      // On a move, not mouseenter: the menu can open under a pointer at
      // rest, which mustn't take the mark from the keys
      b.addEventListener('pointermove', () => { if (document.activeElement !== b) b.focus(); });
      b.addEventListener('focus', () => showTreeTip(b, tip, gm));
      b.addEventListener('blur', hideTreeTip);
      row.append(slot, b);
      return row;
    };
    const op = (tag, cls) => {
      const video = tag === 'SILMAKEGIF' && im.video;
      const t = OP_TAGS[tag];
      return item(tag, opName(tag, [im.hash]), video ? t.tip.replace('image', 'video') : t.tip, cls,
        () => { closeGearMenu(true); queueOpTag(tag, [im.hash]); }, opQueued(t.op, im.hash));
    };
    const ops = ['SILMAKEGIF', 'SILCOPY', 'SILMOVE', 'SILREFETCH'].filter((t) => t !== 'SILMAKEGIF' || !im.audio);
    gm.replaceChildren(head, ...ops.map((t) => op(t, 'op')), document.createElement('hr'),
      op('SILREMOVE', 'rm'), document.createElement('hr'),
      item('Copy ID', 'Copy ID', 'Copy SIL\'s internal hexadecimal ID to the clipboard', 'id', () => copyId(im)));
    gm.hidden = false;
    $('tmGear').setAttribute('aria-expanded', 'true');
    const g = $('tmGear').getBoundingClientRect();
    const r = gm.getBoundingClientRect();
    const m = 8;
    gm.style.left = Math.max(m, Math.min(g.left, innerWidth - r.width - m)) + 'px';
    // Under the gear, or above it if there is no room below
    gm.style.top = (g.bottom + 2 + r.height + m <= innerHeight ? g.bottom + 2 : Math.max(m, g.top - 2 - r.height)) + 'px';
    (gm.querySelector(`button.e[data-tag='${focusTag}']`) || gm.querySelector('button.e')).focus();
  }

  /**
   * Close the gear menu, if open.
   * @param {boolean} [toGear=false] - Give the focus back to the gear
   * @returns {void}
   */
  function closeGearMenu(toGear = false) {
    if ($('tmGearMenu').hidden) return;
    hideTreeTip();
    $('tmGearMenu').hidden = true;
    $('tmGear').setAttribute('aria-expanded', 'false');
    if (toGear) $('tmGear').focus();
  }

  /**
   * Copy a file's ID (an image's hash, or an audio file's ID) to the
   * clipboard, close the gear menu, and say in a toast whether it worked.
   * The older API is the fallback, for browsers that refuse the newer one
   * on file:// pages.
   * @param {Img} im
   * @returns {void}
   */
  function copyId(im) {
    const id = im.hash;
    closeGearMenu(true);
    const fallback = () => {
      const ta = document.createElement('textarea');
      ta.value = id;
      Object.assign(ta.style, { position: 'fixed', top: '-100px', opacity: '0' });
      document.body.append(ta);
      ta.select();
      let ok = false;
      try { ok = document.execCommand('copy'); } catch (e) { ok = false; }
      ta.remove();
      toast(ok ? 'Copied ID: ' + id : 'Could not copy the ID: ' + id, ok ? undefined : 6000);
    };
    if (navigator.clipboard?.writeText) {
      navigator.clipboard.writeText(id).then(() => toast('Copied ID: ' + id), fallback);
    } else fallback();
  }

  /**
   * Close the tag menu, if open. A name typed in its name box is queued
   * (queueMenuName) however the menu closes, unless discarded, as by Escape.
   * @param {boolean} [keepName=true] - False discards a name typed
   * @returns {void}
   */
  function closeTagMenu(keepName = true) {
    if ($('tagMenu').hidden) return;
    closeChipMenu();
    closeGearMenu();
    if (keepName !== false && menuImage) queueMenuName();
    $('tagMenu').hidden = true;
    $('pinPane').hidden = true;
    // Ends a drag. The pointer stays captured until the button is released, so
    // the release is no click on what was under the menu
    menuGrab = null;
    popRecentTag(null);
    hideTreeTip();
    if ($('pinPane').contains(document.activeElement)) document.activeElement.blur();
    $('tmInput').blur();
    $('tmName').blur();
    menuHashes = [];
    menuImage = null;
  }

  /**
   * Queue the tag picked in the menu's tag box to be added to its images.
   * @param {string} tag - Tag path, as cleanTag gives it
   * @returns {void}
   */
  function menuPick(tag) {
    menuQueue(tag, menuHashes);
  }

  /**
   * Act on a recent tag clicked (WEB-25), and close the tag menu. The tick
   * shown decides which way, whatever another tab has queued since.
   * @param {string} tag
   * @param {boolean} ticked - Whether the menu showed it ticked
   * @returns {void}
   */
  function menuToggle(tag, ticked) {
    const hashes = menuHashes;
    closeTagMenu();
    toggleTag(tag, ticked, hashes);
  }

  /**
   * Toggle a recent or pinned tag on some files (WEB-25, WEB-52), and say so
   * in a toast. One shown as on is removed from every file: a queued addition
   * is unqueued, and a tag the file has is queued for removal. Any other is
   * added to the files without it, a queued removal being unqueued.
   * @param {string} tag
   * @param {boolean} ticked - Whether it was shown as on for all of them
   * @param {string[]} hashes
   * @returns {void}
   */
  function toggleTag(tag, ticked, hashes) {
    if (!hashes.length) return;
    syncQueue();
    // Sorted before any change, as each changes how files stand
    const entries = entriesOf(hashes);
    const standing = (s) => hashes.filter((h) => tagStanding(h, tag, entries.get(h)) === s);
    const undo = standing(ticked ? 'adding' : 'removing');
    const change = standing(ticked ? 'has' : '');
    for (const h of undo) unqueueTag(ticked ? 'TAG' : 'UNTAG', h, tag);
    if (change.length) queueTag(ticked ? 'UNTAG' : 'TAG', change, tag);
    if (change.length && !ticked) noteRecent([tag]);
    const add = (list) => `add ${tag} to ${targetWords(list)}`;
    const remove = (list) => `remove ${tag} from ${targetWords(list)}`;
    if (!undo.length && !change.length) {
      toast('Already done in another tab: ' + (ticked ? remove : add)(hashes));
      return;
    }
    const said = [];
    if (undo.length) said.push('Unqueued: ' + (ticked ? add : remove)(undo));
    if (change.length) said.push('Queued: ' + (ticked ? remove : add)(change) + (ticked ? '' : leftOutNote([tag], change)));
    toast(said.join('; '), said.length > 1 || isFieldTag(tag) ? 4000 : undefined);
    queueShown();
  }

  /**
   * Queue a tag to be added to some files, and close the tag menu. An
   * operation tag (OP_TAGS) queues its operation instead, as in the
   * selection bar.
   * @param {string} tag - Tag path, as cleanTag gives it
   * @param {string[]} hashes - The menu's target
   * @returns {void}
   */
  function menuQueue(tag, hashes) {
    closeTagMenu();
    if (!tag || !hashes.length) return;
    if (OP_TAGS[tag]) { queueOpTag(tag, hashes); return; }
    syncQueue();
    queueTag('TAG', hashes, tag);
    noteRecent([tag]);
    toast(`Queued: add ${tag} to ${targetWords(hashes)}` + leftOutNote([tag], hashes), isFieldTag(tag) ? 4000 : undefined);
    queueShown();
  }

  /**
   * Show a change just queued: save the queue, and redraw the tiles, the
   * context menu and chip menu if still open, and the full window view.
   * @returns {void}
   */
  function queueShown() {
    savePending();
    refreshTiles();
    refreshTagMenu();
    showChipEntries();
    if (!$('lightbox').hidden) showLightbox();
  }

  /**
   * Queue an operation tag's operation (OP_TAGS) on some files, from the
   * context menu or its gear menu, and say in a toast what was queued, or
   * that every file already was (WEB-27).
   * @param {string} tag - eg 'SILCOPY'
   * @param {string[]} hashes
   * @returns {void}
   */
  function queueOpTag(tag, hashes) {
    const { op, verb } = OP_TAGS[tag];
    const gif = gifHashes(op, hashes);
    if (gif && !gif.hashes.length) { toast(gif.note); return; }
    if (gif) hashes = gif.hashes;
    syncQueue();
    const added = queueOp(op, hashes);
    if (!added.length) { toast('Already queued: ' + tag); return; }
    const n = gif ? countOf(added.length, 'image') : targetWords(added);
    toast('Queued: ' + verb.replace('{n}', n) + (gif ? gif.note : '') +
      (added.length < hashes.length ? ` (${(hashes.length - added.length).toLocaleString()} already queued)` : ''));
    queueShown();
  }

  /**
   * The words for the files a tag would go to, as the context menu and its
   * toasts give them: 'this image' or 'this audio file', or eg '3 images',
   * '3 files' when any of them is audio.
   * @param {string[]} hashes
   * @param {boolean} [selection=false] - Several are 'selected', eg '3
   *     selected files', as in the menu's heading
   * @returns {string}
   */
  function targetWords(hashes, selection = false) {
    const audio = hashes.some((h) => imageByHash.get(h)?.audio);
    if (hashes.length === 1) return audio ? 'this audio file' : 'this image';
    return `${hashes.length.toLocaleString()} ${selection ? 'selected ' : ''}${audio ? 'files' : 'images'}`;
  }

  /**
   * A count of files for a toast or a manifest comment: eg '1 image',
   * '3 images', or '3 files' when any of them is audio.
   * @param {string[]} hashes
   * @returns {string}
   */
  function countWords(hashes) {
    const audio = hashes.some((h) => imageByHash.get(h)?.audio);
    return countOf(hashes.length, audio ? 'file' : 'image');
  }

  /**
   * MAKEGIF leaves audio out (REQ-15 refuses it; WEB-27): the images of
   * some files it is queued for, and what a toast says of those left out.
   * @param {string} op - The operation about to be queued
   * @param {string[]} hashes
   * @returns {?{hashes: string[], note: string}} null for another operation
   *     or no audio; hashes empty, and note the refusal, for audio only
   */
  function gifHashes(op, hashes) {
    if (op !== 'MAKEGIF') return null;
    const keep = hashes.filter((h) => !imageByHash.get(h)?.audio);
    const left = hashes.length - keep.length;
    if (!left) return null;
    if (!keep.length) return { hashes: keep, note: 'SILMAKEGIF exports images only, not audio' };
    return { hashes: keep, note: ` (${left.toLocaleString()} audio ${left === 1 ? 'file' : 'files'} left out)` };
  }

  /**
   * Queue a SIL operation (OP_TAGS) on some images, leaving out those
   * already queued for it in any entry (WEB-27). Joins the last queue
   * entry if it is the same operation (and no SHRINK, which only earlier
   * versions gave), and for the same image kept, so stepping through images
   * makes one entry. The caller saves.
   * @param {('COPY'|'MOVE'|'REMOVE'|'REFETCH'|'MAKEGIF')} op
   * @param {string[]} hashes
   * @param {string} [to] - For REMOVE, the hash of the image kept in place of
   *     these, which takes their sources (WEB-50)
   * @returns {string[]} The hashes queued, those not queued for it before
   */
  function queueOp(op, hashes, to) {
    const had = new Set(pending.filter((p) => p.op === op).flatMap((p) => p.hashes));
    const added = [...new Set(hashes)].filter((h) => !had.has(h));
    if (!added.length) return added;
    const last = pending[pending.length - 1];
    const at = Date.now() / 1000;
    if (last && last.op === op && !last.shrink && last.to === to) {
      last.hashes.push(...added);
      last.at = at;
    } else pending.push({ op, tags: [], hashes: [...added], at, to });
    return added;
  }

  /**
   * Whether a file is queued for an operation.
   * @param {string} op - eg 'COPY'
   * @param {string} hash
   * @returns {boolean}
   */
  function opQueued(op, hash) {
    return pending.some((p) => p.op === op && p.hashes.includes(hash));
  }

  /**
   * Take a file out of every queued entry of an operation, as its chip's
   * × does (WEB-27), leaving any other files in them, and show the change.
   * @param {string} op - eg 'COPY'
   * @param {string} hash
   * @returns {void}
   */
  function unqueueOp(op, hash) {
    syncQueue();
    dropOp(op, [hash]);
    queueShown();
  }

  /**
   * Take files out of every queued entry of an operation. The caller saves.
   * @param {string} op - eg 'COPY'
   * @param {string[]} hashes
   * @returns {void}
   */
  function dropOp(op, hashes) {
    for (const p of pending) if (p.op === op) p.hashes = p.hashes.filter((h) => !hashes.includes(h));
    pending = pending.filter(hasWork);
  }

  // ------------------------------------------------------------ chip menu

  /**
   * Open the chip menu (WEB-52) for a tag's chip or a recent tag: a header
   * giving its full path, and the tag it stands for if another; an entry that
   * changes it on certain files, if any; and Pin or Unpin.
   * @param {MouseEvent} e - The right-click, which then opens no browser menu.
   *     With Shift, or on a reserved tag, it is left to the browser
   * @param {?HTMLElement} el - The chip, its tag in data-tag; null for none
   * @param {?string[]} hashes - The files the chip is about, or null for a tag
   *     on its own, as in the filter box
   * @returns {void}
   */
  function openChipMenu(e, el, hashes) {
    const tag = el?.dataset.tag;
    if (!tag || e.shiftKey || (reservedTop(tag) && !OP_TAGS[tag])) return;
    e.preventDefault();
    closeChipMenu();
    closeTreeMenu();
    closeGearMenu();
    if (!$('tagMenu').contains(el) && !$('pinPane').contains(el)) closeTagMenu();
    popRecentTag(null);
    // Before syncPins, which may replace the chip
    const back = document.activeElement;
    syncPins();
    const name = document.createElement('b');
    name.textContent = tag;
    const lines = [name];
    if (standsFor(tag)) {
      const to = document.createElement('div');
      to.textContent = '→ ' + standsFor(tag);
      lines.push(to);
    }
    $('chipHead').replaceChildren(...lines);
    $('chipChange').hidden = !hashes;
    chipMenu = { tag, hashes: hashes && [...hashes], on: false, pinned: false, back };
    showChipEntries();
    const menu = $('chipMenu');
    menu.hidden = false;
    const r = menu.getBoundingClientRect();
    menu.style.left = fitMenu(e.clientX, r.width, window.innerWidth) + 'px';
    menu.style.top = fitMenu(e.clientY, r.height, window.innerHeight) + 'px';
    menu.querySelector('button:not([hidden])').focus();
  }

  /**
   * Word the chip menu's entries, if it is open, by the queue and pins as this
   * tab has them, noting what they then say, which is what a click does.
   * @returns {void}
   */
  function showChipEntries() {
    if (!chipMenu) return;
    const { tag, hashes } = chipMenu;
    if (hashes) {
      const { alike, n, of } = standings(tag, hashes, entriesOf(hashes));
      chipMenu.on = n > 0 && n === of;
      $('chipChange').textContent = OP_TAGS[tag]
        ? (chipMenu.on ? OP_TAGS[tag].undo : opName(tag, hashes))
        : TAG_CHANGES[alike ?? (chipMenu.on ? 'has' : '')];
    }
    chipMenu.pinned = isPinned(tag);
    $('chipPin').textContent = chipMenu.pinned ? 'Unpin this tag' : 'Pin this tag';
  }

  /**
   * Close the chip menu, if open, and nothing under it. The focus goes back to
   * where it was, if that is still there.
   * @returns {void}
   */
  function closeChipMenu() {
    if (!chipMenu) return;
    const { back } = chipMenu;
    chipMenu = null;
    if ($('chipMenu').contains(document.activeElement)) document.activeElement.blur();
    $('chipMenu').hidden = true;
    if (back?.isConnected) back.focus({ preventScroll: true });
  }

  /**
   * An operation's friendly name (WEB-43) for some files: for one video,
   * SILMAKEGIF's says so.
   * @param {string} tag - eg 'SILCOPY'
   * @param {string[]} hashes
   * @returns {string} eg 'Copy to Other Library'
   */
  function opName(tag, hashes) {
    const video = tag === 'SILMAKEGIF' && hashes.length === 1 && imageByHash.get(hashes[0])?.video;
    return video ? OP_TAGS[tag].name.replace('Image', 'Video') : OP_TAGS[tag].name;
  }

  // ----------------------------------------------------- keep a duplicate

  /**
   * The images 'Keep this duplicate version' (WEB-50) would remove in favor
   * of one: the others of its cluster the filters show, wherever By Tag puts
   * them, largest file first.
   * @param {Img} im
   * @returns {Img[]} Empty outside the Similar sort, or if there are none
   */
  function dupesShown(im) {
    if (state.sort !== 'similar' || !im.cluster) return [];
    return matched.filter((x) => x !== im && x.cluster === im.cluster).sort((a, b) => b.bytes - a.bytes);
  }

  /**
   * What the ? beside 'Keep this duplicate version' says.
   * @param {Img} im - The image clicked
   * @returns {string}
   */
  function keepTip(im) {
    const n = dupesShown(im).length;
    const [others, their, them] = n === 1 ? ['the similar image', 'Its', 'it']
      : [`the ${n.toLocaleString()} similar images`, 'Their', 'them'];
    return `Queues keeping this image in place of ${others} shown with it:\n\n` +
      `• ${their} tags are added to this image, if it lacks them\n` +
      `• ${their} name is given to this image. You will be asked if there are different names\n` +
      `• SILREMOVE is queued for ${them}. ${their} sources go to this image, so running an old manifest ` +
      `won't load ${them} again\n` +
      '• The tag marking possible duplicates is removed from this image\n\n' +
      'Everything goes in Queued changes, where nothing happens until you run the manifest, and each ' +
      'change can be undone as usual.';
  }

  /**
   * Keep the image the tag menu was opened on in place of those similar to it
   * (WEB-50), asking for its name first if several are available. A name just
   * typed in the menu is taken as it is, for the image kept alone, even if the
   * menu targets a selection; if refused, the menu stays open.
   * @returns {void}
   */
  function menuKeep() {
    const im = menuImage;
    if (!im) return;
    const others = dupesShown(im);
    let typed;
    if (menuNameTyped()) {
      const { name, problem } = cleanName($('tmName').value);
      if (problem) { toast(`Name not queued: ${problem}`); return; }
      typed = name;
    }
    closeTagMenu(false);
    syncQueue();
    if (typed !== undefined) { queueKeep(im, others, typed); return; }
    /** @type {Map<string, {name: string, own: boolean}>} By lowercased name, the kept image's first. */
    const names = new Map();
    for (const x of [im, ...others]) {
      const name = queuedName(x) ?? x.name;
      if (name && !names.has(name.toLowerCase())) names.set(name.toLowerCase(), { name, own: x === im });
    }
    const list = [...names.values()];
    if (list.length > 1) askName(list, (name) => queueKeep(im, others, name));
    else queueKeep(im, others, list[0]?.name);
  }

  /**
   * Ask which name an image kept is to have.
   * @param {{name: string, own: boolean}[]} names - The first is preselected;
   *     own marks the image's own
   * @param {function(string): void} then - Given the name chosen. Not called
   *     if the user cancels
   * @returns {void}
   */
  function askName(names, then) {
    const dlg = $('nameDlg');
    $('nameList').replaceChildren(...names.map(({ name, own }, i) => {
      const label = document.createElement('label');
      const radio = document.createElement('input');
      radio.type = 'radio';
      radio.name = 'keepName';
      radio.value = name;
      radio.checked = !i;
      const text = document.createElement('span');
      text.textContent = name;
      label.append(radio, text);
      if (own) {
        const note = document.createElement('span');
        note.className = 'muted';
        note.textContent = "this image's name";
        label.append(note);
      }
      return label;
    }));
    // Not on close, which comes later, and for a cancel too
    dlg.querySelector('form').onsubmit = () => then($('nameList').querySelector('input:checked').value);
    dlg.showModal();
    $('nameList').querySelector('input').focus();
  }

  /**
   * The tags an image kept takes from those removed in its favor (WEB-50): all
   * they have or have queued that it lacks, but reserved tags, DUPETAG, and
   * any whose removal is queued, from them or from it.
   * @param {Img} im - The image kept
   * @param {Img[]} others
   * @returns {{tags: string[], unknown: string[]}} The tags, and the field
   *     tags queued for the others that only SIL could fill in
   */
  function tagsToKeep(im, others) {
    const tags = new Map(), unknown = new Set();
    for (const x of others) {
      for (const t of [...x.tags.filter((o) => tagStanding(x.hash, o) === 'has'), ...queuedTags(x)]) {
        let tag = t;
        if (isFieldTag(t)) {
          const p = previewRule(t, x);
          if (p.skip !== null) continue;
          if (!p.known) { unknown.add(t); continue; }
          tag = p.text;
        }
        if (!reservedTop(tag) && !isDupeTag(tag) && !tagStanding(im.hash, tag)) tags.set(tagKey(tag), tag);
      }
    }
    return { tags: [...tags.values()], unknown: [...unknown] };
  }

  /**
   * Queue keeping one of several similar images (WEB-50): the others' tags and
   * a name for it, their removal, their sources going to it, and, once all of
   * its cluster is leaving, the removal of its DUPETAG. Says in a toast what
   * was queued.
   * @param {Img} im - The image kept
   * @param {Img[]} others - Those to remove
   * @param {string} [name] - Its name, '' to remove it; leave out to keep it
   * @returns {void}
   */
  function queueKeep(im, others, name) {
    syncQueue();
    const said = [];
    if (opQueued('REMOVE', im.hash)) {
      dropOp('REMOVE', [im.hash]);
      said.push('keep this image, its removal unqueued');
    }
    const { tags, unknown } = tagsToKeep(im, others);

    const cluster = images.filter((x) => x !== im && x.cluster === im.cluster);
    const keptFor = (x) => pending.find((p) => p.op === 'REMOVE' && p.hashes.includes(x.hash))?.to;
    const go = cluster.filter((x) => !opQueued('MOVE', x.hash) && keptFor(x) !== im.hash &&
      (others.includes(x) || opQueued('REMOVE', x.hash))).map((x) => x.hash);
    if (go.length) {
      // Out of any entry for another image kept, or for none
      dropOp('REMOVE', go);
      queueOp('REMOVE', go, im.hash);
      said.push(`remove ${go.length === 1 ? 'the similar image' : `${go.length.toLocaleString()} similar images`}`);
    }
    if (tags.length) {
      cancelOpposite('TAG', [im.hash], tags);
      pending.push({ op: 'TAG', tags, hashes: [im.hash] });
      said.push(`add ${tags.join(', ')} to this one`);
    }
    if (name !== undefined && setNames([im], name).length) said.push(name ? `name it ${name}` : 'remove its name');
    const left = cluster.filter((x) => !isLeaving(x)).length;
    const reviewed = left ? [] : im.tags.filter((t) => isDupeTag(t) && tagStanding(im.hash, t) === 'has');
    for (const t of reviewed) queueTag('UNTAG', [im.hash], t);
    if (reviewed.length) said.push(`remove ${reviewed.join(', ')} from it`);

    toast((said.length ? 'Queued: ' + said.join('; ') : 'Already queued: keep this image') +
      (left ? `. ${left.toLocaleString()} more similar ${left === 1 ? 'image is' : 'images are'} hidden by the filters, so not removed` : '') +
      (unknown.length ? `. Not copied: ${unknown.join(', ')}, which only SIL can fill in` : ''), 6000);
    queueShown();
  }

  /**
   * Whether an image is queued to leave the library.
   * @param {Img} im
   * @returns {boolean}
   */
  function isLeaving(im) {
    return opQueued('REMOVE', im.hash) || opQueued('MOVE', im.hash);
  }

  /**
   * What 'Not duplicates' (WEB-51) would untag: the DUPETAG tags of an image
   * and those similar to it that the filters show, but not of any that are
   * leaving, nor tags already queued for removal.
   * @param {Img} im
   * @returns {Map<string, string[]>} The hashes to take each tag off. Empty
   *     outside the Similar sort, or with no similar image shown
   */
  function toReview(im) {
    const out = new Map(), others = dupesShown(im);
    if (!others.length) return out;
    for (const x of [im, ...others]) {
      if (isLeaving(x)) continue;
      for (const t of x.tags) {
        if (isDupeTag(t) && tagStanding(x.hash, t) === 'has') out.set(t, [...(out.get(t) || []), x.hash]);
      }
    }
    return out;
  }

  /**
   * What the ? beside 'Not duplicates' says.
   * @param {Img} im - The image clicked
   * @returns {string}
   */
  function notDupesTip(im) {
    const n = dupesShown(im).length;
    return `Queues marking this image and the ${n === 1 ? 'similar image' : `${n.toLocaleString()} similar images`} ` +
      'shown with it as reviewed, to keep them all: the tag marking possible duplicates is removed from each.\n\n' +
      "They stay side by side in this sort, but FINDDUPES won't tag them again, unless it finds one to be like another image too.\n\n" +
      'It goes in Queued changes, where nothing happens until you run the manifest, and can be undone as usual.';
  }

  /**
   * Queue taking DUPETAG off the image the tag menu was opened on and those
   * similar to it (WEB-51), and say so in a toast. A name just typed in the
   * menu is queued too, as when the menu closes in any other way.
   * @returns {void}
   */
  function menuNotDupes() {
    const im = menuImage;
    if (!im) return;
    closeTagMenu();
    syncQueue();
    const review = toReview(im);
    for (const [tag, hashes] of review) queueTag('UNTAG', hashes, tag);
    const count = new Set([...review.values()].flat()).size;
    const cluster = images.filter((x) => x.cluster === im.cluster);
    const leaving = cluster.filter(isLeaving).length;
    const shown = new Set([im, ...dupesShown(im)]);
    const hidden = cluster.filter((x) => !shown.has(x) && !isLeaving(x)).length;
    const some = (n) => `${n.toLocaleString()} similar ${n === 1 ? 'image is' : 'images are'}`;
    toast((count ? `Queued: remove ${[...review.keys()].join(', ')} from ${count === 1 ? '1 image' : `${count.toLocaleString()} images`}`
      : 'Already queued: not duplicates') +
      (hidden ? `. ${some(hidden)} hidden by the filters, so not untagged` : '') +
      (leaving ? `. ${some(leaving)} still queued to be removed or moved` : ''), 6000);
    queueShown();
  }

  // -------------------------------------------------------------- tag tree

  /**
   * Make a function that writes a link's target in its tag tree row, with the
   * least width it can be cut to: its →, LINK_KEEP characters and the …, or
   * all of a shorter target (WEB-21). The width is set in em, to follow the
   * tree's font size.
   * @returns {function(HTMLElement, string): void} Takes the row's target
   *   element and the target tag
   */
  function linkTargetWriter() {
    const css = getComputedStyle($('tree'));
    const pen = document.createElement('canvas').getContext('2d');
    pen.font = `italic ${css.fontSize} ${css.fontFamily}`;
    const width = (text) => pen.measureText(text).width;
    return (el, target) => {
      const whole = '→ ' + target;
      const kept = '→ ' + [...target].slice(0, LINK_KEEP).join('');
      el.className = 'alias';
      el.textContent = whole;
      // The … is measured apart, as the browser draws it so, without kerning.
      // Rounded up, as a hair too narrow would cut one character more
      const least = Math.ceil(Math.min(width(whole), width(kept) + width('…')) + 0.5);
      el.style.minWidth = least / parseFloat(css.fontSize) + 'em';
    };
  }

  /**
   * Build the tag tree panel from the tags, aliases and SEEALSO links. A
   * tag's SEEALSO links come first among its entries, sorted by name, then
   * the tags below it; a click on one jumps to its target (jumpToTreeTag).
   * In the full window view, a click on any entry toggles it on the file
   * shown instead (viewTreeToggle).
   * Each entry's button carries what the tree menu (treeEntryOf) needs: a
   * tag's path as the library spells it, an alias's target, and a SEEALSO
   * link's path, target and the tag it is in.
   * @returns {void}
   */
  function buildTree() {
    const root = { kids: new Map(), see: [] };
    const place = (path) => {
      let node = root, sofar = [];
      for (const part of path.split('/')) {
        sofar.push(part);
        if (!node.kids.has(part)) node.kids.set(part, { name: part, path: sofar.join('/'), kids: new Map(), see: [] });
        node = node.kids.get(part);
      }
      return node;
    };
    data.tags.forEach((t) => place(t));
    data.aliases.forEach(([a, target]) => { place(a).alias = target; });
    // Data built before SEEALSO has none
    for (const [link, target] of data.seeAlso || []) {
      const cut = link.lastIndexOf('/');
      (cut < 0 ? root : place(link.slice(0, cut))).see.push({ name: link.slice(cut + 1), target });
    }

    const writeTarget = linkTargetWriter();
    const list = (node, depth) => {
      const ul = document.createElement('ul');
      const sees = [...node.see].sort((a, b) => a.name.localeCompare(b.name));
      for (const s of sees) {
        const li = document.createElement('li');
        const row = document.createElement('div');
        const tw = document.createElement('span');
        tw.className = 'tw';
        const name = document.createElement('button');
        name.type = 'button';
        name.className = 'tn see';
        name.dataset.see = s.target.toLowerCase();
        name.dataset.target = s.target;
        name.dataset.in = node.path || '';
        name.dataset.link = (node.path ? node.path + '/' : '') + s.name;
        // The prefix is drawn as ↪, beside the name to give it room: not in
        // it, as markFound rewrites the name's text
        name.dataset.name = s.name;
        name.textContent = s.name.startsWith(SEE_ALSO_PREFIX) ? s.name.slice(SEE_ALSO_PREFIX.length) : s.name;
        name.setAttribute('aria-label', s.name);
        const n = document.createElement('span');
        writeTarget(n, s.target);
        const arrow = glyph('seearr', '↪');
        row.append(tw, arrow, name, n);
        li.append(row);
        name.addEventListener('click', () => {
          if (document.body.classList.contains('fvtree')) viewTreeToggle(name);
          else jumpToTreeTag(name.dataset.see);
        });
        arrow.addEventListener('click', () => name.click());
        ul.append(li);
      }
      const kids = [...node.kids.values()].sort((a, b) => a.name.localeCompare(b.name));
      for (const k of kids) {
        const li = document.createElement('li');
        const row = document.createElement('div');
        const tw = document.createElement('button');
        tw.type = 'button';
        tw.className = 'tw';
        const branch = k.kids.size || k.see.length;
        tw.textContent = branch ? (depth < 1 ? '▾' : '▸') : '';
        const name = document.createElement('button');
        name.type = 'button';
        name.className = 'tn';
        name.dataset.tag = (k.alias || k.path).toLowerCase();
        name.dataset.path = k.path;
        if (k.alias) name.dataset.alias = k.alias;
        name.textContent = k.name;
        const n = document.createElement('span');
        if (k.alias) writeTarget(n, k.alias);
        else { n.className = 'n'; n.textContent = (tagCount.get(k.path.toLowerCase()) || 0).toLocaleString(); }
        row.append(tw, name, n);
        li.append(row);
        if (branch) {
          const sub = list(k, depth + 1);
          sub.hidden = depth >= 1;
          li.append(sub);
          tw.addEventListener('click', () => {
            sub.hidden = !sub.hidden;
            tw.textContent = sub.hidden ? '▸' : '▾';
          });
        }
        // Alt+click is often taken by the desktop to move the window (eg
        // MATE, Xfce), so Ctrl+click (Cmd+click on a Mac) is exact as well
        name.addEventListener('click', (e) => {
          if (document.body.classList.contains('fvtree')) viewTreeToggle(name);
          else treeFilter(name.dataset.tag, e.shiftKey, e.altKey || e.ctrlKey || e.metaKey);
        });
        ul.append(li);
      }
      return ul;
    };
    $('treeBody').replaceChildren(list(root, 0));
  }

  /**
   * Show a tag in the tag tree, for a SEEALSO link to it: open the
   * branches above it, scroll it into view, and highlight it briefly.
   * Filters are left as they are.
   * @param {string} key - Lowercased tag path
   * @returns {void}
   */
  function jumpToTreeTag(key) {
    const name = [...document.querySelectorAll('#treeBody button.tn[data-tag]')]
      .find((b) => b.dataset.tag === key && !b.parentElement.querySelector('.alias'));
    if (!name) return;
    // A search may have hidden it
    if (name.closest('li[hidden]')) setTreeFind('');
    for (let ul = name.closest('ul'); ul && ul.id !== 'treeBody'; ul = ul.parentElement.closest('ul')) {
      if (!ul.hidden) continue;
      ul.hidden = false;
      const tw = ul.parentElement.querySelector(':scope > div > .tw');
      if (tw) tw.textContent = '▾';
    }
    name.scrollIntoView({ block: 'center' });
    name.focus({ preventScroll: true });
    name.classList.remove('jumped');
    // Restart the animation when jumping to the same tag again
    void name.offsetWidth;
    name.classList.add('jumped');
  }

  /**
   * Open or close every branch of the tag tree. Closed leaves only the top
   * level showing.
   * @param {boolean} open
   * @returns {void}
   */
  function setTreeOpen(open) {
    for (const li of document.querySelectorAll('#treeBody li')) setBranch(li, open);
    // Kept when a search is cleared
    if (treeOpenBefore) treeOpenBefore = treeOpenBefore.map(([li]) => [li, open]);
  }

  /**
   * Open or close one branch of the tag tree.
   * @param {HTMLLIElement} li - The branch's entry; one with nothing below
   *     it is left as it is
   * @param {boolean} open
   * @returns {void}
   */
  function setBranch(li, open) {
    const sub = li.querySelector(':scope > ul');
    if (!sub) return;
    sub.hidden = !open;
    li.querySelector(':scope > div > .tw').textContent = open ? '▾' : '▸';
  }

  /**
   * The tag tree's branches, as open or closed, from before a search
   * began, to put back when it is cleared; null while there is no search.
   * @type {?Array<Array<(HTMLLIElement|boolean)>>}
   */
  let treeOpenBefore = null;

  /**
   * Set the Find tag box, and search the tag tree for it.
   * @param {string} text
   * @returns {void}
   */
  function setTreeFind(text) {
    $('treeFind').value = text;
    findInTree(text);
  }

  /**
   * Find tags in the tag tree by name (WEB-42). Only entries whose own name
   * holds the text, case ignored, are shown, with the tags above them, open
   * and greyed, as the way to them. A trailing '+' shows every entry below
   * each one found as well. Without it, a tag found keeps what is below it,
   * closed, unless something below was found too. Clearing the search puts
   * the branches back as they were before it.
   * @param {string} text - The search, as typed
   * @returns {void}
   */
  function findInTree(text) {
    $('treeFindClear').hidden = !text;
    const plus = /\+\s*$/.test(text);
    const want = text.replace(/\+\s*$/, '').trim().toLowerCase();
    const top = $('treeBody').firstElementChild;
    if (!top) return;
    const all = top.querySelectorAll('li');
    if (!want) {
      for (const li of all) {
        li.hidden = false;
        li.classList.remove('way');
        markFound(li, -1, 0);
      }
      if (treeOpenBefore) for (const [li, open] of treeOpenBefore) setBranch(li, open);
      treeOpenBefore = null;
      $('treeNone').hidden = true;
      return;
    }
    if (!treeOpenBefore) {
      treeOpenBefore = [...all].filter((li) => li.querySelector(':scope > ul'))
        .map((li) => [li, !li.querySelector(':scope > ul').hidden]);
    }
    const visit = (ul, under) => {
      let any = false;
      for (const li of ul.children) {
        const tn = li.querySelector(':scope > div > .tn');
        const at = tn.textContent.toLowerCase().indexOf(want);
        // A SEEALSO link matches on its whole name too, prefix and all
        const hit = under || at >= 0 || (tn.dataset.name || '').toLowerCase().includes(want);
        markFound(li, at, want.length);
        const sub = li.querySelector(':scope > ul');
        const below = sub ? visit(sub, hit && plus) : false;
        if (hit && sub && !below) {
          for (const d of sub.querySelectorAll('li')) { d.hidden = false; d.classList.remove('way'); }
        }
        li.hidden = !hit && !below;
        li.classList.toggle('way', !hit && below);
        setBranch(li, below);
        any = any || hit || below;
      }
      return any;
    };
    $('treeNone').hidden = visit(top, false);
  }

  /**
   * Mark where a search was found in a tag tree entry's name, or unmark it.
   * @param {HTMLLIElement} li - The entry
   * @param {number} at - Where in its name the search starts; -1 for nowhere
   * @param {number} length - The search's length
   * @returns {void}
   */
  function markFound(li, at, length) {
    const name = li.querySelector(':scope > div > .tn');
    const label = name.textContent;
    if (at < 0) {
      if (name.firstElementChild) name.textContent = label;
      return;
    }
    const mark = document.createElement('mark');
    mark.textContent = label.slice(at, at + length);
    name.replaceChildren(label.slice(0, at), mark, label.slice(at + length));
  }

  /**
   * Show a tag tree row whole, over the grid, when it is cut short, as the
   * mouse is over it; or hide it. The copy takes no clicks, so they reach
   * the row under it.
   * @param {?HTMLElement} row - The entry's row, li > div; null to hide
   * @returns {void}
   */
  function popTreeRow(row) {
    const pop = $('treePop');
    const cut = row && [...row.querySelectorAll('.tn, .alias')].some((e) => e.scrollWidth > e.clientWidth + 1);
    if (!cut) { pop.hidden = true; return; }
    pop.replaceChildren(...[...row.children].slice(1).map((e) => e.cloneNode(true)));
    const at = row.firstElementChild.getBoundingClientRect(), r = row.getBoundingClientRect();
    pop.style.left = at.right + 'px';
    pop.style.top = r.top - 1 + 'px';
    pop.hidden = false;
  }

  /**
   * Show or hide the tag tree help.
   * @param {boolean} open
   * @returns {void}
   */
  function setTreeHelp(open) {
    $('treeHelp').hidden = !open;
    $('treeHelpBtn').setAttribute('aria-expanded', open);
  }

  /**
   * Highlight tree entries that are active filters.
   * @returns {void}
   */
  function renderTreeMarks() {
    // Tree clicks in the full window view change no filter, so it shows none
    const inView = document.body.classList.contains('fvtree');
    for (const b of document.querySelectorAll('#tree .tn[data-tag]')) {
      const isIn = !inView && termFor(state.include, b.dataset.tag), isOut = !inView && termFor(state.exclude, b.dataset.tag);
      b.classList.toggle('in', !!isIn);
      b.classList.toggle('out', !!isOut);
      b.classList.toggle('exact', (isIn || isOut || '').startsWith('='));
    }
  }

  /**
   * Color the tree entries by the file shown in the full window view
   * (WEB-46): `vhas` for a tag it has, `vadd` for one queued to be added,
   * `vgone` as well for one it has with its removal queued. An alias or
   * SEEALSO link is colored as its target; a tag above an assigned one is
   * not. Without a file, clears them.
   * @param {?Img} im - The file shown, or null when the view is closed
   * @returns {void}
   */
  function renderViewTreeMarks(im) {
    const has = new Set(), add = new Set(), gone = new Set();
    if (im) {
      for (const t of im.tags) {
        const k = tagKey(t);
        has.add(k);
        if (untagEntry(im.hash, t)) gone.add(k);
      }
      for (const t of queuedTags(im)) add.add(keyFor(im, t));
    }
    for (const b of document.querySelectorAll('#treeBody button.tn')) {
      const k = im ? tagKey(b.dataset.link !== undefined ? b.dataset.target : b.dataset.path) : '';
      b.classList.toggle('vhas', has.has(k));
      b.classList.toggle('vadd', add.has(k) && !has.has(k));
      b.classList.toggle('vgone', gone.has(k));
    }
  }

  /**
   * Toggle a tag tree entry's tag on the file shown in the full window view
   * (WEB-46), as the info line's chips do: queue adding it, unqueue that,
   * queue removing it, or unqueue that, keeping it. A tag toggles itself, a
   * LINK alias queues its own name (as the context menu would), a SEEALSO
   * link toggles its target. A reserved tag does nothing. The entry's color
   * decides which, whatever another tab has queued since.
   * @param {HTMLElement} b - The entry's name button, button.tn
   * @returns {void}
   */
  function viewTreeToggle(b) {
    const im = view[lbIndex];
    const tag = b.dataset.link !== undefined ? b.dataset.target : b.dataset.path;
    if (!im || !tag || reservedTop(tag) || reservedTop(tagKey(tag))) return;
    const k = keyFor(im, tag);
    const on = b.classList.contains('vadd') || (b.classList.contains('vhas') && !b.classList.contains('vgone'));
    syncQueue();
    // Remove by the file's own spelling, as the info line's × does
    const own = im.tags.find((t) => tagKey(t) === k);
    if (own) {
      if (!on) unqueueTag('UNTAG', im.hash, own);
      else if (!untagEntry(im.hash, own)) queueTag('UNTAG', [im.hash], own);
    } else if (on) unqueueTag('TAG', im.hash, tag);
    else if (!queuedTags(im).some((t) => keyFor(im, t) === k)) {
      queueTag('TAG', [im.hash], tag);
      noteRecent([tag]);
    }
    queueShown();
  }

  // --------------------------------------------------------- tag tree menu

  /**
   * A tag tree entry, as the tree menu acts on it (WEB-40).
   * @typedef {Object} TreeEntry
   * @property {('tag'|'alias'|'see')} kind - A tag, a LINK alias, or a
   *     SEEALSO link
   * @property {string} path - The tag or alias path, or the SEEALSO link's
   *     path, eg 'Mood/Sad/See also - Glum', as the library spells it
   * @property {string} [target] - The tag an alias or SEEALSO link points to
   * @property {string} [name] - A SEEALSO link's name, eg 'See also - Glum'
   * @property {string} [parent] - The tag a SEEALSO link is in
   */

  /**
   * The reserved tag a tag path is in, as SIL's reservedTag finds it.
   * @param {string} path - Tag path, any case
   * @returns {string} The reserved tag, eg 'Date', or '' for none
   */
  function reservedTop(path) {
    const top = path.split('/')[0].toLowerCase();
    return RESERVED_TAGS.find((t) => t.toLowerCase() === top) || '';
  }

  /**
   * The tree entry a tree button is for (buildTree).
   * @param {HTMLElement} b - An entry's name button, button.tn
   * @returns {?TreeEntry} null for a reserved tag, which gets no menu
   */
  function treeEntryOf(b) {
    if (b.dataset.link !== undefined) {
      if (reservedTop(b.dataset.in)) return null;
      return { kind: 'see', path: b.dataset.link, name: b.dataset.name, target: b.dataset.target, parent: b.dataset.in };
    }
    const path = b.dataset.path;
    if (!path || reservedTop(path)) return null;
    return b.dataset.alias ? { kind: 'alias', path, target: b.dataset.alias } : { kind: 'tag', path };
  }

  /**
   * The tag that pinning a tree entry pins (WEB-52): a SEEALSO link's
   * target, or else the entry itself, an alias included.
   * @param {TreeEntry} entry
   * @returns {string} Full path
   */
  function pinTagOf(entry) {
    return entry.kind === 'see' ? entry.target : entry.path;
  }

  /**
   * The tree menu's Pin tag for an entry, or Unpin tag if it is pinned.
   * @param {TreeEntry} entry
   * @returns {{op: string, label: string, info: string}}
   */
  function pinOp(entry) {
    const info = entry.kind === 'see' ? TREE_INFO.PIN + '\n\n' + TREE_INFO.PIN_SEE : TREE_INFO.PIN;
    return isPinned(pinTagOf(entry)) ? { op: 'UNPIN', label: 'Unpin tag', info } : { op: 'PIN', label: 'Pin tag', info };
  }

  /**
   * The tags that pinning a tag's children pins (WEB-52): those of every tree
   * entry below it, closed or hidden by a search too, each once whatever its
   * case. Never the tag itself, though a SEEALSO link below may point to it.
   * @param {TreeEntry} entry
   * @returns {string[]} Full paths; none for an alias or SEEALSO link
   */
  function childPins(entry) {
    if (entry.kind !== 'tag') return [];
    const name = [...document.querySelectorAll('#treeBody button.tn[data-path]')]
      .find((b) => b.dataset.path === entry.path);
    const own = entry.path.toLowerCase(), found = new Map();
    for (const b of name ? name.closest('li').querySelectorAll(':scope > ul button.tn') : []) {
      const child = treeEntryOf(b);
      if (!child) continue;
      const tag = pinTagOf(child), l = tag.toLowerCase();
      if (l !== own && !found.has(l)) found.set(l, tag);
    }
    return [...found.values()];
  }

  /**
   * The tree menu's entries that pin and unpin (PIN_OPS): the entry's own
   * tag (pinOp), then its children, each only where it would do something.
   * @param {TreeEntry} entry
   * @returns {{op: string, label: string, info: string}[]}
   */
  function pinOps(entry) {
    const ops = [pinOp(entry)];
    const kids = childPins(entry), have = new Set(pins.map((t) => t.toLowerCase()));
    const on = kids.filter((t) => have.has(t.toLowerCase())).length;
    if (on < kids.length) {
      ops.push({
        op: 'PINKIDS', info: TREE_INFO.PIN_KIDS,
        label: `Pin ${kids.length === 1 ? '' : 'all '}${countOf(kids.length, 'child tag')}`,
      });
    }
    if (on) ops.push({ op: 'UNPINKIDS', label: `Unpin ${countOf(on, 'child tag')}`, info: TREE_INFO.UNPIN_KIDS });
    return ops;
  }

  /**
   * The operations the tree menu offers for an entry, in order, each with
   * its info text. Pinning comes first, and Unqueue last, for an entry with
   * a queued change.
   * @param {TreeEntry} entry
   * @returns {{op: string, label: string, info: string}[]}
   */
  function treeOps(entry) {
    const alias = entry.kind === 'alias';
    const ops = entry.kind === 'tag'
      ? ['MAP', 'LINK', 'TAGRENAME', 'SEEALSO'].map((op) => ({ op, label: op, info: TREE_INFO[op] }))
      : [
        {
          op: 'TAGRENAME', label: 'TAGRENAME',
          info: alias ? TREE_INFO.TAGRENAME + '\n\n' + TREE_INFO.TAGRENAME_ALIAS : TREE_INFO.TAGRENAME_SEE,
        },
        { op: 'REMOVE', label: alias ? 'Remove link' : 'Remove see also', info: alias ? TREE_INFO.REMOVE_ALIAS : TREE_INFO.REMOVE_SEE },
      ];
    if (treeChangesFor(entry).length) ops.push({ op: 'UNQUEUE', label: 'Unqueue', info: TREE_INFO.UNQUEUE });
    return [...pinOps(entry), ...ops];
  }

  /**
   * Make an operation's row in the tree menu: an ⓘ giving its info text, and
   * its name.
   * @param {{op: string, label: string, info: string}} entry - From treeOps
   * @returns {HTMLElement}
   */
  function treeOpRow({ op, label, info }) {
    const row = document.createElement('div');
    row.className = 'trop';
    const i = document.createElement('button');
    i.type = 'button';
    i.className = 'trinfo';
    i.textContent = 'ⓘ';
    i.setAttribute('aria-label', info);
    i.addEventListener('mouseenter', () => showTreeTip(i, info));
    i.addEventListener('focus', () => showTreeTip(i, info));
    i.addEventListener('mouseleave', hideTreeTip);
    i.addEventListener('blur', hideTreeTip);
    const b = document.createElement('button');
    b.type = 'button';
    b.className = 'trname';
    b.textContent = label;
    b.dataset.op = op;
    b.setAttribute('aria-expanded', 'false');
    b.addEventListener('click', () => (treeOp === op ? backOutTreeOp() : pickTreeOp(op, row, info)));
    row.append(i, b);
    return row;
  }

  /**
   * Bring the open tree menu's entries that pin and unpin up to date with the
   * pins, leaving the rest, and any box open, as they are. The focus stays on
   * the same entry, or goes to the one now in its place.
   * @returns {void}
   */
  function renderTreePins() {
    const ops = pinOps(treeEntry);
    const old = [...$('trOps').querySelectorAll('.trname')].filter((b) => PIN_OPS.has(b.dataset.op));
    if (old.map((b) => b.textContent).join('\n') === ops.map((o) => o.label).join('\n')) return;
    const focused = document.activeElement;
    const at = old.findIndex((b) => b.parentElement.contains(focused));
    hideTreeTip();
    const rows = ops.map(treeOpRow);
    for (const b of old) b.parentElement.remove();
    $('trOps').prepend(...rows);
    placeTreeMenu();
    if (at < 0) return;
    const same = ops.findIndex((o) => o.op === old[at].dataset.op);
    rows[same >= 0 ? same : Math.min(at, rows.length - 1)].querySelector('.' + focused.className).focus();
  }

  /**
   * Open the tree menu for an entry: a header naming it, then its
   * operations (treeOps), each with an ⓘ giving its info text.
   * @param {TreeEntry} entry
   * @param {number} x - Pointer position, in CSS pixels from the window's left
   * @param {number} y - Pointer position, from the window's top
   * @returns {void}
   */
  function openTreeMenu(entry, x, y) {
    closeTagMenu();
    closeChipMenu();
    syncPins();
    treeEntry = entry;
    treeOp = '';
    const line = (label, text) => {
      const d = document.createElement('div');
      const b = document.createElement('b');
      b.textContent = label;
      d.append(b, text ? ' ' + text : '');
      return d;
    };
    if (entry.kind === 'tag') $('trHead').replaceChildren(line('Tag:', entry.path));
    else if (entry.kind === 'alias') {
      $('trHead').replaceChildren(line('Symbolic link:'), line('From:', entry.path), line('To:', entry.target));
    } else $('trHead').replaceChildren(line('See also:', entry.target), line('In:', entry.parent));
    // Back from under the last operation picked, before those are replaced
    $('trFoot').before($('trBox'));
    $('trBox').hidden = true;
    $('trOps').replaceChildren(...treeOps(entry).map(treeOpRow));
    $('treeMenu').hidden = false;
    treeAt = { x, y };
    placeTreeMenu();
    $('trOps').querySelector('.trname').focus();
  }

  /**
   * Place the tree menu at the pointer, moved as little as needed to fit
   * in the window; again when its box opens or closes. With a tag box open,
   * it moves up to leave room beneath the box for a full autocomplete list,
   * unless the list opens above the box (LINK's) and has that room there.
   * @returns {void}
   */
  function placeTreeMenu() {
    const menu = $('treeMenu');
    const r = menu.getBoundingClientRect();
    const m = 8;
    menu.style.left = fitMenu(treeAt.x, r.width, window.innerWidth) + 'px';
    let top = fitMenu(treeAt.y, r.height, window.innerHeight);
    // A see-also link's box takes a name, so has no list
    if (!$('trBox').hidden && treeEntry.kind !== 'see') {
      const box = $('trInput').getBoundingClientRect();
      const room = completeRoom();
      const start = box.top - r.top + menu.scrollTop;
      const fitsAbove = !$('trChildRow').hidden && top + start - room >= m;
      if (!fitsAbove) top = Math.min(top, fitMenu(top, start + box.height + room, window.innerHeight));
    }
    menu.style.top = top + 'px';
  }

  /**
   * Close the tree menu, if open, dropping anything typed in its box.
   * @returns {void}
   */
  function closeTreeMenu() {
    if ($('treeMenu').hidden) return;
    hideTreeTip();
    $('treeMenu').hidden = true;
    $('trInput').blur();
    treeEntry = null;
    treeOp = '';
  }

  /**
   * Act on an operation picked in the tree menu. Pinning, Remove and Unqueue
   * are done at once; the others open their info text and tag box beneath it.
   * TAGRENAME's box starts with the entry's path, selected, as fixing a
   * spelling is its use.
   * @param {string} op - eg 'PIN', 'MAP', 'REMOVE', 'UNQUEUE'
   * @param {HTMLElement} row - The operation's row, which the box goes after
   * @param {string} info - Its info text
   * @returns {void}
   */
  function pickTreeOp(op, row, info) {
    hideTreeTip();
    if (PIN_OPS.has(op) || op === 'REMOVE' || op === 'UNQUEUE') {
      const entry = treeEntry;
      closeTreeMenu();
      if (op === 'PIN' || op === 'UNPIN') setPinned(pinTagOf(entry), op === 'PIN');
      else if (PIN_OPS.has(op)) setChildPins(childPins(entry), op === 'PINKIDS');
      else if (op === 'REMOVE') queueTree(treeChange(op, entry, ''));
      else unqueueTree(entry);
      return;
    }
    treeOp = op;
    for (const b of $('trOps').querySelectorAll('.trname')) b.setAttribute('aria-expanded', String(b.dataset.op === op));
    row.after($('trBox'));
    $('trInfo').textContent = info;
    const input = $('trInput');
    input.placeholder = op === 'TAGRENAME' ? 'New name' : 'Target tag';
    input.value = treePrefill = treeTyped = op === 'TAGRENAME' ? treeEntry.path : '';
    $('trChildRow').hidden = !(op === 'LINK' && treeEntry.kind === 'tag');
    $('trChild').checked = false;
    $('trChildBox').hidden = true;
    $('trName').value = '';
    treeNameTyped = false;
    showTreeMsg('');
    $('trBox').hidden = false;
    placeTreeMenu();
    input.focus();
    input.select();
  }

  /**
   * Close the tree menu's box, back to its operations.
   * @returns {void}
   */
  function backOutTreeOp() {
    const b = $('trOps').querySelector(`.trname[data-op="${treeOp}"]`);
    treeOp = '';
    $('trBox').hidden = true;
    $('trInput').blur();
    for (const o of $('trOps').querySelectorAll('.trname')) o.setAttribute('aria-expanded', 'false');
    placeTreeMenu();
    if (b) b.focus();
  }

  /**
   * The lowercased paths of the library's SEEALSO links.
   * @returns {Set<string>}
   */
  function seeLinkPaths() {
    return new Set((data.seeAlso || []).map(([link]) => link.toLowerCase()));
  }

  /**
   * Whether a tag path is already taken, by a tag, an alias or a SEEALSO link.
   * @param {string} path - Any case
   * @returns {boolean}
   */
  function treePathTaken(path) {
    const l = path.toLowerCase();
    return tagSpelling.has(l) || aliasTarget.has(l) || seeLinkPaths().has(l);
  }

  /**
   * Check a tree box's text as SIL would check the parameter it queues, so
   * the box refuses what SIL would refuse (WEB-40).
   * @param {string} op - 'MAP', 'LINK', 'TAGRENAME' or 'SEEALSO'
   * @param {TreeEntry} entry
   * @param {string} raw - The text typed or picked
   * @returns {{target: string, fault: string, note: string}} The target as
   *     it would be queued; why SIL would refuse it ('' if not); and a note
   *     to show with it, as for a change of case only
   */
  function treeCheck(op, entry, raw) {
    if (op === 'TAGRENAME' && entry.kind === 'see') return seeRenameCheck(entry, raw);
    // A rename keeps the case typed: changing it may be the point
    const target = cleanTag(raw, op === 'TAGRENAME');
    const out = (fault = '', note = '') => ({ target, fault, note });
    if (!target) return out('Type a tag');
    const top = reservedTop(target);
    if (top) return out(`'${top}' is a reserved tag; SIL won't use it here`);
    const lower = target.toLowerCase(), src = entry.path.toLowerCase();
    const key = tagKey(target), srcKey = followAliases(entry.path);
    const within = (a, b) => a === b || a.startsWith(b + '/');
    if (op === 'TAGRENAME') {
      if (target === entry.path) return out('That is its name already');
      // SIL changes the case in place (recaseTag)
      if (lower === src) return out('', CASE_NOTE);
      if (entry.kind === 'alias') {
        if (treePathTaken(target)) return out(`'${target}' already exists`);
        const cut = target.lastIndexOf('/');
        if (cut > 0 && within(followAliases(target.slice(0, cut)), followAliases(entry.target))) {
          return out("It can't go inside the tag it links to: it would loop");
        }
        return out();
      }
      if (lower.startsWith(src + '/') || within(key, srcKey)) return out("The new name can't be inside this tag");
      return out();
    }
    if (op === 'SEEALSO') {
      if (key === srcKey) return out("A tag can't point to itself");
      const here = (data.seeAlso || []).some(([link, t]) => {
        const cut = link.lastIndexOf('/');
        return cut > 0 && link.slice(0, cut).toLowerCase() === src && tagKey(t) === key;
      });
      return here ? out('This tag already has a see also link to it') : out();
    }
    if (lower === src || lower.startsWith(src + '/') || within(key, srcKey)) {
      return out("The target can't be this tag or inside it");
    }
    const cut = entry.path.lastIndexOf('/');
    if (op === 'LINK' && cut > 0 && within(followAliases(entry.path.slice(0, cut)), key)) {
      return out('This tag is inside the target: the link would loop');
    }
    return out();
  }

  /**
   * Check a SEEALSO link's new name (TAGRENAME), as SIL's renameSeeAlso
   * does: given alone, with the prefix, or as the link's whole new path in
   * the same tag.
   * @param {TreeEntry} entry - A SEEALSO link
   * @param {string} raw - The text typed
   * @returns {{target: string, fault: string, note: string}} As treeCheck;
   *     the target is the new name after the prefix, eg 'Glum'
   */
  function seeRenameCheck(entry, raw) {
    let name = raw.normalize('NFC');
    const out = (fault = '') => ({ target: name, fault, note: '' });
    const cut = Math.max(name.lastIndexOf('/'), name.lastIndexOf(':'));
    if (cut >= 0) {
      if (cleanTag(name.slice(0, cut), true).toLowerCase() !== entry.parent.toLowerCase()) {
        return out("A see also link can't be moved to another tag, only renamed");
      }
      name = name.slice(cut + 1);
    }
    name = name.replace(/\s+/g, ' ').trim();
    const pre = SEE_ALSO_PREFIX.toLowerCase();
    if (name.toLowerCase().startsWith(pre)) name = name.slice(SEE_ALSO_PREFIX.length).trim();
    else if (name.toLowerCase() + ' ' === pre) name = '';
    if (!name || !TAG_LEVEL_RE.test(name)) return out('It needs a name, of letters, digits, space, _ and -');
    const full = SEE_ALSO_PREFIX + name;
    if (full === entry.name) return out('That is its name already');
    if (full.toLowerCase() !== entry.name.toLowerCase() && treePathTaken(entry.parent + '/' + full)) {
      return out(`'${full}' is already there`);
    }
    return out();
  }

  /**
   * Whether the tree box makes a LINK as a new child of the tag, its 'Add
   * link as child of selected tag' box checked (WEB-40).
   * @returns {boolean}
   */
  function treeChildOn() {
    return treeOp === 'LINK' && $('trChild').checked;
  }

  /**
   * Check a new child link's Link Name: one tag level, not already taken
   * in the tag.
   * @param {TreeEntry} entry - The tag the link is made in
   * @param {string} raw - The text typed
   * @returns {{name: string, fault: string}} The name as it would be
   *     queued, and why SIL would refuse it ('' if not)
   */
  function childNameCheck(entry, raw) {
    const name = raw.normalize('NFC').replace(/\s+/g, ' ').trim();
    const out = (fault = '') => ({ name, fault });
    if (!name) return out("Enter a Link Name, or uncheck 'Add link as child of selected tag'");
    if (/[/:]/.test(name)) return out("The link is made in this tag, so its name can't hold '/' or ':'");
    if (!TAG_LEVEL_RE.test(name)) return out('It needs a name, of letters, digits, space, _ and -');
    if (name.toLowerCase().startsWith(SEE_ALSO_PREFIX.toLowerCase())) {
      return out(`A tag can't start with '${SEE_ALSO_PREFIX}'`);
    }
    if (treePathTaken(entry.path + '/' + name)) return out(`'${entry.path}/${name}' already exists`);
    return out();
  }

  /**
   * Check a new child link's target. It must not loop: the target can't
   * be the tag the link is made in, a tag above it, or the link itself.
   * @param {TreeEntry} entry - The tag the link is made in
   * @param {string} raw - The target typed or picked
   * @param {string} name - The Link Name as childNameCheck gives it; '' if
   *     not yet known
   * @returns {{target: string, fault: string}} As treeCheck
   */
  function childTargetCheck(entry, raw, name) {
    const target = cleanTag(raw);
    const out = (fault = '') => ({ target, fault });
    if (!target) return out('Type a tag');
    const top = reservedTop(target);
    if (top) return out(`'${top}' is a reserved tag; SIL won't use it here`);
    const within = (a, b) => a === b || a.startsWith(b + '/');
    if (within(followAliases(entry.path), tagKey(target))) {
      return out('This tag is the target or inside it: the link would loop');
    }
    if (name && within(target.toLowerCase(), (entry.path + '/' + name).toLowerCase())) {
      return out("The target can't be the link or inside it");
    }
    return out();
  }

  /**
   * Fill the Link Name with the leaf of the tree box's target, unless the
   * Link Name was typed in.
   * @returns {void}
   */
  function followChildName() {
    if (treeNameTyped || !treeChildOn()) return;
    const target = cleanTag(treeTyped);
    $('trName').value = target.slice(target.lastIndexOf('/') + 1);
  }

  /**
   * Take the tree box's target, for a new child link: fill the Link Name
   * (followChildName) and move to it, unless the target is refused.
   * @param {string} raw - The target typed or picked
   * @returns {void}
   */
  function takeChildTarget(raw) {
    $('trInput').value = treeTyped = raw;
    followChildName();
    const c = childTargetCheck(treeEntry, raw, '');
    if (c.fault) {
      showTreeMsg(c.fault, true);
      $('trInput').focus();
      return;
    }
    showTreeMsg('');
    $('trName').focus();
    $('trName').select();
  }

  /**
   * Take a new child link, on Done: check its Link Name and target, and
   * if SIL would take them, close the menu and queue it, as LINK of a new
   * source, which moves no files. If refused, the box stays open with the
   * reason.
   * @returns {void}
   */
  function submitChild() {
    const n = childNameCheck(treeEntry, $('trName').value);
    const c = n.fault ? n : childTargetCheck(treeEntry, treeTyped, n.name);
    if (c.fault) {
      showTreeMsg(c.fault, true);
      (n.fault ? $('trName') : $('trInput')).focus();
      return;
    }
    const change = { op: 'LINK', src: treeEntry.path + '/' + n.name, target: c.target, kind: 'child' };
    closeTreeMenu();
    queueTree(change);
  }

  /**
   * A queued tag tree change (WEB-41): the parameter it writes, as
   * `${op}='${src} -> ${target}'`.
   * @typedef {Object} TreeChange
   * @property {('REMAP'|'LINK'|'TAGRENAME'|'SEEALSO')} op
   * @property {string} src - The path the parameter acts on: a tag, alias
   *     or SEEALSO link's path; for a SEEALSO removal, the tag it is in
   * @property {string} target - The target as treeCheck gives it; for a
   *     see also rename, the new name after the prefix; '!' and the link's
   *     target for a removal
   * @property {('tag'|'alias'|'see'|'child')} kind - The tree entry's
   *     kind; 'child' for a LINK made as a new child of a tag, its src the
   *     new link's path in that tag
   * @property {number} [built] - When the data it was made from was built
   *     (epoch seconds), added by queueTree; none from an earlier WebSIL
   */

  /**
   * The queue entry a tree operation makes.
   * @param {string} op - A tree menu operation; MAP is queued as REMAP, and
   *     REMOVE as a LINK or SEEALSO removal
   * @param {TreeEntry} entry
   * @param {string} target - Its target, as treeCheck gives it; unused for
   *     REMOVE
   * @returns {TreeChange}
   */
  function treeChange(op, entry, target) {
    const kind = entry.kind;
    if (op === 'REMOVE') {
      return kind === 'alias'
        ? { op: 'LINK', src: entry.path, target: '!' + entry.target, kind }
        : { op: 'SEEALSO', src: entry.parent, target: '!' + entry.target, kind };
    }
    return { op: op === 'MAP' ? 'REMAP' : op, src: entry.path, target, kind };
  }

  /**
   * The manifest line of a tree change.
   * @param {TreeChange} p
   * @returns {string} eg "TAGRENAME='Animal/Mose -> Animal/Moose'"
   */
  function treeLine(p) {
    return `${p.op}='${p.src} -> ${p.target}'`;
  }

  /**
   * Whether a queue entry is a tag tree change.
   * @param {Object} p - A queue entry
   * @returns {boolean}
   */
  function isTreeChange(p) {
    return TREE_OPS.has(p.op);
  }

  /**
   * Whether a tree change acts on a tree entry, so marks it (WEB-41).
   * @param {TreeChange} p
   * @param {TreeEntry} entry
   * @returns {boolean}
   */
  function treeChangeIs(p, entry) {
    const l = (s) => s.toLowerCase();
    // A new child link marks the tag it is made in
    if (p.kind === 'child') return entry.kind === 'tag' && l(p.src.slice(0, p.src.lastIndexOf('/'))) === l(entry.path);
    if (p.kind !== entry.kind) return false;
    if (entry.kind === 'see' && p.op === 'SEEALSO') {
      return l(p.src) === l(entry.parent) && l(p.target) === '!' + l(entry.target);
    }
    return l(p.src) === l(entry.path);
  }

  /**
   * The tree changes queued for a tree entry, in queue order.
   * @param {TreeEntry} entry
   * @returns {TreeChange[]}
   */
  function treeChangesFor(entry) {
    return pending.filter((p) => isTreeChange(p) && treeChangeIs(p, entry));
  }

  /**
   * Queue a tree change and say so. It replaces a change of the same
   * operation queued for the same entry, as the latest is the one meant,
   * except that SEEALSO links to different tags are each kept. It goes by
   * name, so it notes when this tab's data was built, and says if the
   * library has changed since (WEB-48).
   * @param {TreeChange} change
   * @param {string} [note] - Shown with it, eg CASE_NOTE
   * @returns {void}
   */
  function queueTree(change, note = '') {
    const l = (s) => s.toLowerCase();
    const adds = (p) => p.op === 'SEEALSO' && !p.target.startsWith('!');
    syncQueue();
    pending = pending.filter((p) => !(isTreeChange(p) && p.op === change.op &&
      p.kind === change.kind && l(p.src) === l(change.src) &&
      (!adds(change) || l(p.target) === l(change.target))));
    pending.push({ ...change, built: data.built });
    savePending();
    const notes = [note, changedSince(data.built) ? OLD_TREE_NOTE : ''].filter(Boolean);
    toast(['Queued: ' + treeLine(change), ...notes].join('. '), notes.length ? 8000 : undefined);
  }

  /**
   * Take a tree entry's queued changes off the queue.
   * @param {TreeEntry} entry
   * @returns {void}
   */
  function unqueueTree(entry) {
    syncQueue();
    const gone = treeChangesFor(entry);
    if (!gone.length) { toast('Already unqueued in another tab'); return; }
    pending = pending.filter((p) => !gone.includes(p));
    savePending();
    toast('Unqueued: ' + gone.map(treeLine).join(', '));
  }

  /**
   * Whether the library data shows a tree change done, ie the manifest was
   * run and BUILDWEB since (WEB-41). REMAP: data.remaps has the source.
   * LINK: data.aliases has the alias (or, removing, lacks it). SEEALSO: the
   * tag has a link to the target (or, removing, has none). TAGRENAME: the
   * source is gone from the tags, aliases and SEEALSO links, at any depth;
   * a change of case only, once the new spelling is there.
   * @param {TreeChange} p
   * @returns {boolean}
   */
  function treeChangeDone(p) {
    const l = (s) => s.toLowerCase();
    const src = l(p.src), drop = p.target.startsWith('!');
    const seeAlso = data.seeAlso || [];
    if (p.op === 'REMAP') return (data.remaps || []).some(([s]) => l(s) === src);
    if (p.op === 'LINK') return aliasTarget.has(src) !== drop;
    if (p.op === 'SEEALSO') {
      const key = tagKey(drop ? p.target.slice(1) : p.target);
      const has = seeAlso.some(([link, t]) => {
        const cut = link.lastIndexOf('/');
        return cut > 0 && l(link.slice(0, cut)) === src && tagKey(t) === key;
      });
      return has !== drop;
    }
    const paths = [...data.tags, ...data.aliases.map(([a]) => a), ...seeAlso.map(([link]) => link)];
    const to = p.kind === 'see' ? p.src.slice(0, p.src.lastIndexOf('/') + 1) + SEE_ALSO_PREFIX + p.target : p.target;
    const under = (path, top) => path === top || path.startsWith(top + '/');
    if (l(to) === src) return paths.some((x) => under(x, to));
    return !paths.some((x) => under(l(x), src));
  }

  /**
   * The comment saying what a tree change does, for the manifest.
   * @param {TreeChange} p
   * @returns {string} eg '# Rename Animal/Mose to Animal/Moose: ...'
   */
  function treeComment(p) {
    const target = p.target.replace(/^!/, '');
    if (p.op === 'REMAP') {
      return `# Move everything in ${p.src} to ${target}, and remove ${p.src}. SIL remembers this, applying ${target} whenever ${p.src} is given`;
    }
    if (p.op === 'LINK' && p.kind === 'child') {
      const cut = p.src.lastIndexOf('/');
      return `# Add the link ${p.src.slice(cut + 1)} in ${p.src.slice(0, cut)}, pointing to ${target}. No files move`;
    }
    if (p.op === 'LINK') {
      return p.target.startsWith('!')
        ? `# Remove the link ${p.src} (to ${target}). No files move`
        : `# Move everything in ${p.src} to ${target}, leaving ${p.src} as a link to it. If ${p.src} holds files, SIL asks at the terminal before moving them`;
    }
    if (p.op === 'SEEALSO') {
      return p.target.startsWith('!')
        ? `# Remove the see also link in ${p.src} to ${target}`
        : `# Add a see also link in ${p.src} to ${target}, for navigation only`;
    }
    if (p.kind === 'see') return `# Rename the see also link ${p.src} to '${SEE_ALSO_PREFIX}${target}'. Nothing else changes`;
    if (p.src.toLowerCase() === target.toLowerCase()) {
      return `# Spell ${p.src} as ${target}. Tags match in any case, so nothing moves`;
    }
    if (p.kind === 'alias') return `# Rename the link ${p.src} to ${target}, pointing where it did. No files move`;
    return `# Rename ${p.src} to ${target}, moving its contents there (merged if it exists). Not remembered, unlike REMAP`;
  }

  /**
   * The manifest's warning on a tree change made from data older than the
   * library's last change (WEB-48), whichever tab writes the manifest.
   * @param {TreeChange} p
   * @returns {string[]} The comment, or none if the data was current, or
   *     its age isn't known
   */
  function treeAgeComment(p) {
    if (!changedSince(p.built)) return [];
    return [`# CHECK THIS: made from page data built ${timeWords(new Date(p.built * 1000))}. The library has`,
      '# changed since, so its tag tree may no longer be as it was then.'];
  }

  /**
   * Where a tree change comes in the manifest's tree block (treeOrder):
   * 0 a link removal, 1 a change to links only (a SEEALSO addition, a link
   * rename, a new child link), 2 a move of a tag (REMAP, LINK, a tag's TAGRENAME).
   * @param {TreeChange} p
   * @returns {number}
   */
  function treeRank(p) {
    if (p.target.startsWith('!')) return 0;
    return p.op === 'SEEALSO' || p.kind !== 'tag' ? 1 : 2;
  }

  /**
   * Whether a move of a tag (treeRank 2) moves another change's source or
   * target, ie that change's paths are in the tag it moves.
   * @param {TreeChange} q - The move
   * @param {TreeChange} p - The other change
   * @returns {boolean}
   */
  function treeMoves(q, p) {
    const l = (s) => s.toLowerCase();
    const src = l(q.src);
    const under = (a) => a === src || a.startsWith(src + '/');
    return treeRank(q) === 2 && p !== q && (under(l(p.src)) || under(l(p.target.replace(/^!/, ''))));
  }

  /**
   * The tree changes in the order the manifest gives them (WEB-41). Each
   * was queued against the tree as shown, so they are ordered to keep the
   * names they use valid: link removals first, as a link names its target;
   * then changes to links only, which a later move carries along; then the
   * moves of tags (treeRank). A move goes before one that moves its source
   * or its target (treeMoves), eg Animal/Dgo -> Animal/Dog before
   * Animal -> Fauna, or A -> B before B -> C, so each finds its source and
   * the later one carries the result. Otherwise, and for a loop (A -> B,
   * B -> A), the order queued.
   * @param {TreeChange[]} tree - In queue order
   * @returns {TreeChange[]}
   */
  function treeOrder(tree) {
    const l = (s) => s.toLowerCase();
    // Whether x must come before y: both moves, of different tags
    const before = (x, y) => treeRank(x) === 2 && l(x.src) !== l(y.src) && treeMoves(y, x);
    const out = [];
    for (const r of [0, 1, 2]) {
      const left = tree.filter((p) => treeRank(p) === r);
      while (left.length) {
        const i = left.findIndex((y) => !left.some((x) => before(x, y)));
        out.push(...left.splice(Math.max(i, 0), 1));
      }
    }
    return out;
  }

  /**
   * The tree changes the library data shows done (treeChangeDone). A
   * change that a later move in the same manifest carried along (treeOrder,
   * treeMoves) is done once that move is: the data shows it under the new
   * name, eg a SEEALSO link added in Animal/Dog, then renamed Animal/Hound.
   * @param {TreeChange[]} tree - In queue order
   * @returns {Set<TreeChange>}
   */
  function treeChangesDone(tree) {
    const order = treeOrder(tree);
    const done = new Set();
    for (let i = order.length - 1; i >= 0; i--) {
      const p = order[i];
      if (treeChangeDone(p) || order.slice(i + 1).some((q) => done.has(q) && treeMoves(q, p))) done.add(p);
    }
    return done;
  }

  /**
   * Mark the tree entries with a queued change (WEB-41): the queued color,
   * and the change as a tooltip.
   * @returns {void}
   */
  function renderTreeQueued() {
    for (const b of document.querySelectorAll('#treeBody button.tn')) {
      const entry = treeEntryOf(b);
      const queued = entry ? treeChangesFor(entry) : [];
      b.classList.toggle('queued', queued.length > 0);
      if (queued.length) b.title = 'Queued: ' + queued.map(treeLine).join('\n');
      else b.removeAttribute('title');
    }
  }

  /**
   * Show what the tree box says of its text: why SIL would refuse it, or a
   * note.
   * @param {string} text - '' to show nothing
   * @param {boolean} [fault=false] - A refusal, shown as a warning
   * @returns {void}
   */
  function showTreeMsg(text, fault = false) {
    const msg = $('trMsg');
    msg.textContent = text;
    msg.hidden = !text;
    msg.classList.toggle('warn', fault);
    placeTreeMenu();
  }

  /**
   * Check the tree box's text as it is typed (treeCheck), saying nothing
   * of the text it opened with, or of none.
   * @returns {void}
   */
  function showTreeCheck() {
    if (treeChildOn()) {
      const typed = $('trName').value.trim();
      const n = typed ? childNameCheck(treeEntry, typed) : { name: '', fault: '' };
      const c = n.fault || !treeTyped.trim() ? n : childTargetCheck(treeEntry, treeTyped, n.name);
      showTreeMsg(c.fault, !!c.fault);
      return;
    }
    if (!treeOp || !treeTyped.trim() || treeTyped === treePrefill) { showTreeMsg(''); return; }
    const c = treeCheck(treeOp, treeEntry, treeTyped);
    showTreeMsg(c.fault || c.note, !!c.fault);
  }

  /**
   * Take the tree box's target: check it (treeCheck), and if SIL would
   * take it, close the menu and queue it (queueTree). If refused, the box
   * stays open with the reason. For a new child link, the target is taken
   * and the Link Name is next (takeChildTarget).
   * @param {string} [picked] - A tag picked from the box's list; else its text
   * @returns {void}
   */
  function submitTree(picked) {
    if (treeChildOn()) { takeChildTarget(picked ?? treeTyped); return; }
    let raw = treeTyped;
    // A tag picked stands, but one matching the text in all but case keeps
    // the case typed, for a TAGRENAME that changes only that
    if (picked !== undefined && !(treeOp === 'TAGRENAME' && cleanTag(raw, true).toLowerCase() === picked.toLowerCase())) {
      raw = picked;
    }
    const c = treeCheck(treeOp, treeEntry, raw);
    if (c.fault) {
      $('trInput').value = treeTyped = raw;
      showTreeMsg(c.fault, true);
      $('trInput').focus();
      return;
    }
    const change = treeChange(treeOp, treeEntry, c.target);
    closeTreeMenu();
    queueTree(change, c.note);
  }

  /**
   * Show an operation's info text beside the tree menu, or another menu,
   * wrapped.
   * @param {HTMLElement} el - Its ⓘ, or the entry
   * @param {string} text
   * @param {HTMLElement} [beside] - The menu, if not the tree menu, eg the
   *     gear menu (WEB-43)
   * @returns {void}
   */
  function showTreeTip(el, text, beside = $('treeMenu')) {
    const tip = $('tooltip');
    // The statistics' histogram takes it into its dialog
    if (tip.parentElement !== document.body) document.body.append(tip);
    tip.textContent = text;
    tip.classList.add('wide');
    tip.hidden = false;
    const menu = beside.getBoundingClientRect();
    const r = el.getBoundingClientRect(), t = tip.getBoundingClientRect();
    const m = 8;
    const left = menu.right + m + t.width <= window.innerWidth - m ? menu.right + m : Math.max(m, menu.left - m - t.width);
    tip.style.left = left + 'px';
    tip.style.top = Math.max(m, Math.min(r.top - 4, window.innerHeight - t.height - m)) + 'px';
  }

  /**
   * Hide the info text shown by showTreeTip.
   * @returns {void}
   */
  function hideTreeTip() {
    const tip = $('tooltip');
    if (!tip.classList.contains('wide')) return;
    tip.hidden = true;
    tip.classList.remove('wide');
  }

  // ------------------------------------------------------- queued changes

  /**
   * How many changes are queued, as the badge gives it: an image once for
   * each entry naming it, and a tree change as one (WEB-41).
   * @returns {number}
   */
  function pendingTotal() {
    return pending.reduce((sum, p) => sum + (isTreeChange(p) ? 1 : p.hashes.length), 0);
  }

  /**
   * Read the saved queue into this tab's copy, if it differs from what the
   * tab last read or wrote. Nothing saved is an empty queue. Storage the
   * browser won't read, or a copy it wouldn't save (queueUnsaved), leaves
   * the copy as it is.
   * @returns {boolean} Whether the copy was replaced
   */
  function readQueue() {
    if (queueUnsaved) return false;
    let text;
    try { text = localStorage.getItem(storeKey); } catch (e) { return false; }
    if (text === queueSeen) return false;
    queueSeen = text;
    let saved = null;
    try { saved = JSON.parse(text); } catch (e) { /* unreadable, so empty */ }
    ({ pending = [], lost = [], ...queueRest } = saved || {});
    return true;
  }

  /**
   * Take up changes other tabs made to the queue (WEB-48), and show them.
   * Every action that changes the queue, or acts on what it holds, calls
   * this first, so that its save holds their changes too. Nothing is
   * dropped as done or lost here: only loadPending does that, as only a
   * page just loaded is sure to have the newest data.
   * @returns {void}
   */
  function syncQueue() {
    if (!readQueue()) return;
    showQueueMarks();
    refreshTiles();
    refreshTagMenu();
    showChipEntries();
    if (!$('lightbox').hidden) {
      // Redrawing the info line would end a name being typed in it
      if (!$('lbCaption').querySelector('.lbnameedit')) showLightbox();
      else if (document.body.classList.contains('fvtree')) renderViewTreeMarks(view[lbIndex]);
    }
    if ($('pendingDlg').open) refreshPendingDlg();
  }

  /**
   * Save this tab's copy of the queue in the browser, for a reload and the
   * library's other tabs, and show it (showQueueMarks). The caller has
   * called syncQueue before making its change.
   * @returns {void}
   */
  function savePending() {
    showQueueMarks();
    const text = JSON.stringify({ ...queueRest, ...(lost.length ? { lost } : {}), pending });
    if (text === queueSeen && !queueUnsaved) return;
    try {
      localStorage.setItem(storeKey, text);
      queueSeen = text;
      queueUnsaved = false;
    } catch (e) { queueUnsaved = true; /* storage off or full */ }
  }

  /**
   * Show the queue in the badge and its tooltip, offer the tags it adds in
   * autocomplete, mark the tree entries with a queued change, and list the
   * lost changes.
   * @returns {void}
   */
  function showQueueMarks() {
    pendingHashes = new Set(pending.flatMap((p) => p.hashes || []));
    const n = pendingTotal();
    $('pendingCount').textContent = n.toLocaleString();
    $('pendingCount').classList.toggle('on', n > 0);
    $('pendingBtn').dataset.tip = n ? `Queued changes (${n.toLocaleString()})` : 'Queued changes';
    refreshVocab();
    renderTreeQueued();
    renderLost();
  }

  /**
   * Show the notice of lost changes (WEB-48), or hide it if there are none.
   * Left alone if it lists them already, as the user may be copying a hash.
   * @returns {void}
   */
  function renderLost() {
    const text = JSON.stringify(lost);
    if (text === lostShown) return;
    lostShown = text;
    const n = lost.reduce((sum, r) => sum + r.hashes.length, 0);
    $('lostNote').hidden = !n;
    $('lostCount').textContent = n === 1 ? '1 queued change was lost' : `${n.toLocaleString()} queued changes were lost`;
    $('lostList').replaceChildren(...lost.map((r) => {
      const li = document.createElement('li');
      li.append(r.change + ':', ...r.hashes.flatMap((h) => {
        const code = document.createElement('code');
        code.textContent = h;
        return [' ', code];
      }));
      return li;
    }));
  }

  /**
   * Dismiss the lost changes the notice lists, in every tab. Any another
   * tab has found since, not yet seen here, stay.
   * @returns {void}
   */
  function dismissLost() {
    const seen = new Map(lost.map((r) => [r.change, new Set(r.hashes)]));
    syncQueue();
    lost = lost.map((r) => ({ ...r, hashes: r.hashes.filter((h) => !seen.get(r.change)?.has(h)) }))
      .filter((r) => r.hashes.length);
    savePending();
  }

  /**
   * What a queue entry would do to its files, for the list of lost changes.
   * @param {Object} p - A queue entry, not a tree change
   * @returns {string} eg 'add Animal/Dog'
   */
  function changeWords(p) {
    if (p.op === 'TAG') return 'add ' + p.tags.join(', ');
    if (p.op === 'UNTAG') return 'remove ' + p.tags.join(', ');
    if (p.op === 'NAME') return p.name ? 'name it ' + p.name : 'remove its name';
    return OP_TAGS[OP_TAG_OF[p.op]].verb.replace('{n} ', '');
  }

  /**
   * List as lost the queued changes to files the data no longer has
   * (WEB-48), joining those listed before. Not lost but done are:
   * all changes to a file also queued to be removed, moved or refetched,
   * as the manifest that did so made its other changes first; and an
   * operation the data's build time shows as done.
   * @param {Object[]} entries - Queue entries, without tree changes
   * @param {function(Object): boolean} opDone - Whether an entry is an
   *     operation taken as done
   * @returns {void}
   */
  function noteLost(entries, opDone) {
    const leaving = new Set(entries.filter((p) => ['REMOVE', 'MOVE', 'REFETCH'].includes(p.op)).flatMap((p) => p.hashes));
    for (const p of entries) {
      const gone = opDone(p) ? [] : p.hashes.filter((h) => !imageByHash.has(h) && !leaving.has(h));
      if (!gone.length) continue;
      const change = changeWords(p);
      let r = lost.find((x) => x.change === change);
      if (!r) lost.push(r = { change, hashes: [] });
      r.hashes = [...new Set([...r.hashes, ...gone])];
    }
  }

  /**
   * Restore queued changes saved by savePending, dropping any the library
   * data already shows as done (the manifest was run and BUILDWEB since):
   * a name once the image has it, and tags compared by tagKey, so a tag queued by an alias or remapped name
   * is done once the image has the tag it stands for.
   * The queue is first replayed through cancelOpposite, so a change
   * undone by a later one, saved by a page without it, is dropped too.
   * A field tag (WEB-33) is done for a file once it has the tag its
   * preview gives (a removal, once it hasn't), or for all once the data
   * is rebuilt after it was queued, as the page can't be sure of its
   * preview. Tree changes are done as treeChangesDone finds, and are kept
   * after the rest, in their order. Changes to files the library no longer
   * has are dropped too, those not done being listed as lost (noteLost).
   * @returns {void}
   */
  function loadPending() {
    readQueue();
    let saved = pending;
    const tree = saved.filter(isTreeChange);
    const done = treeChangesDone(tree);
    saved = saved.filter((p) => !isTreeChange(p));
    pending = [];
    for (const p of saved) {
      if (p.op === 'TAG' || p.op === 'UNTAG') cancelOpposite(p.op, p.hashes, p.tags);
      pending.push(p);
    }
    pending = pending.filter(hasWork);
    // A copy or GIF export leaves no mark in the data, so is taken as done
    // once the data is rebuilt after it was queued, as running the manifest
    // does. So is a refetch: one that replaced its image has no hash left
    // in the data, but one that didn't (eg no web source) leaves no mark
    const unmarked = new Set(['COPY', 'REFETCH', 'MAKEGIF']);
    const opDone = (p) => unmarked.has(p.op) && data.built > p.at;
    // Before those done are dropped, as a refetch explains its file's absence
    noteLost(pending, opDone);
    pending = pending.filter((p) => !opDone(p));
    for (const p of pending) {
      if ((p.op === 'TAG' || p.op === 'UNTAG') && data.built > p.at) p.tags = p.tags.filter((t) => !isFieldTag(t));
    }
    pending = pending.filter((p) => OP_ORDER.includes(p.op) || p.op === 'NAME' || p.tags.length);
    pending = pending.map((p) => ({
      ...p,
      hashes: p.hashes.filter((h) => {
        const im = imageByHash.get(h);
        if (!im) return false;
        if (p.op === 'NAME') return im.name !== p.name;
        if (OP_ORDER.includes(p.op)) return true;
        return p.op === 'TAG' ? !p.tags.every((t) => fileHasTag(im, t) === true)
          : p.tags.some((t) => fileHasTag(im, t) !== false);
      }),
    })).filter((p) => p.hashes.length);
    pending.push(...tree.filter((p) => !done.has(p)));
    savePending();
  }

  /**
   * Whether a queue entry still has something to do: a tree change, or
   * an entry with images left.
   * @param {Object} p - A queue entry
   * @returns {boolean}
   */
  function hasWork(p) {
    return isTreeChange(p) || p.hashes.length > 0;
  }

  /**
   * Queue the selection bar's tags to be added to, or removed from, the
   * selected images, and with Add its title (WEB-31), all in one save. Adding an operation tag (OP_TAGS) queues that SIL
   * operation on them instead, after any tags added with it, for those
   * not already queued for it (WEB-27).
   * A field tag typed but not picked is checked first (WEB-33): one SIL
   * would refuse queues nothing. Nor does a title SIL would refuse, or any
   * title with Remove.
   * @param {('TAG'|'UNTAG')} op
   * @returns {void}
   */
  function queueChange(op) {
    const text = $('tagInput').value;
    const title = typedTitle(text);
    if (op === 'UNTAG' && (title || editTitle !== null)) {
      toast('Titles are set or cleared with Add');
      $('tagInput').focus();
      return;
    }
    if (title?.problem) { toast(`Title not queued: ${title.problem}`, 4000); $('tagInput').focus(); return; }
    let typed = title ? '' : cleanTag(text);
    if (title) editTitle = title.name;
    else if (isFieldTag(text)) {
      const { rule, fault } = parseRule(text);
      if (fault) { toast('Not queued: ' + fault, 4000); $('tagInput').focus(); return; }
      typed = rule;
    }
    if (typed && !editTags.includes(typed)) editTags.push(typed);
    $('tagInput').value = '';
    // Shown as chips at once, in case what follows refuses them
    renderEditChips();
    if (!editTags.length && editTitle === null) {
      toast(op === 'TAG' ? 'Type a tag or title first' : 'Type a tag first');
      $('tagInput').focus();
      return;
    }
    if (!selected.size) { toast('Select some images first'); return; }
    const ops = editTags.filter((t) => OP_TAGS[t]);
    const tags = editTags.filter((t) => !OP_TAGS[t]);
    if (ops.length && op === 'UNTAG') { toast(`${ops.join(' and ')} can only be added, to queue a SIL operation`); return; }
    if (ops.length > 1) { toast(`Choose one of ${ops.join(', ')}`); return; }
    const hashes = [...selected];
    const gif = ops.length ? gifHashes(OP_TAGS[ops[0]].op, hashes) : null;
    if (gif && !gif.hashes.length) { toast(gif.note); return; }
    const done = [];
    syncQueue();
    if (tags.length) {
      cancelOpposite(op, hashes, tags);
      pending.push({ op, tags, hashes, at: tags.some(isFieldTag) ? Date.now() / 1000 : undefined });
      if (op === 'TAG') noteRecent(tags);
      done.push(`${op === 'TAG' ? 'add' : 'remove'} ${tags.join(', ')}`);
    }
    const titled = editTitle === null ? null : queueTitle(hashes, editTitle);
    let partly = '';
    const notes = titled && !titled.queued ? [titled.words] : [];
    if (ops.length) {
      const want = gif ? gif.hashes : hashes;
      const added = queueOp(OP_TAGS[ops[0]].op, want);
      if (added.length) done.push(OP_TAGS[ops[0]].verb.replace('{n} ', ''));
      if (!added.length) notes.push(`Already queued: ${ops[0]}`);
      else if (added.length < want.length) {
        partly = ` (${(want.length - added.length).toLocaleString()} already queued for ${ops[0]})`;
      }
    }
    const left = leftOutNote(tags, hashes);
    const queued = [];
    if (done.length) queued.push(`${done.join(', then ')} for ${countWords(hashes)}${gif ? gif.note : ''}${partly}${left}`);
    if (titled?.queued) queued.push(titled.words);
    toast([...(queued.length ? ['Queued: ' + queued.join('; ')] : []), ...notes].join('; '),
      left || partly || notes.length || queued.length > 1 ? 4000 : undefined);
    editTags = [];
    editTitle = null;
    selected.clear();
    renderEditChips();
    savePending();
    showOnlySelected(false);
    refreshTiles();
  }

  /**
   * Queue the selection bar's title for the selected images. The caller has
   * called syncQueue, and saves.
   * @param {string[]} hashes
   * @param {string} name - As cleanName gives it; '' clears titles
   * @returns {{words: string, queued: boolean}} What the toast says, and
   *     whether it is something queued. Only images changed are counted
   */
  function queueTitle(hashes, name) {
    const changed = setNames(hashes.map((h) => imageByHash.get(h)).filter(Boolean), name);
    if (!changed.length) return { words: name ? `Title already "${name}"` : 'No title to clear', queued: false };
    const words = countWords(changed.map((im) => im.hash));
    // Giving back the library's own names only takes changes off the queue
    if (changed.every((im) => name === im.name)) return { words: `Title change unqueued for ${words}`, queued: false };
    return { words: name ? `set title to "${name}" for ${words}` : `clear title for ${words}`, queued: true };
  }

  /**
   * Show the tags picked in the selection bar, then the title.
   * @returns {void}
   */
  function renderEditChips() {
    const chips = editTags.map((t) => {
      const c = chip(t,
        OP_TAGS[t] ? 'op' : isFieldTag(t) ? 'field' : tagSpelling.has(t.toLowerCase()) ? '' : 'new',
        () => { editTags = editTags.filter((x) => x !== t); renderEditChips(); }, t);
      // Made on hover, as the selection may change meanwhile
      if (isFieldTag(t)) {
        c.addEventListener('mouseenter', () => {
          c.title = selected.size ? previewLines(t, [...selected]) : `${t}, filled in by SIL from each file`;
        });
      }
      return c;
    });
    if (editTitle !== null) {
      chips.push(chip(editTitle ? `Title: ${editTitle}` : 'Clear title', 'title',
        () => { editTitle = null; renderEditChips(); }));
    }
    $('tagChips').replaceChildren(...chips);
  }

  /**
   * A queued copy or move as a manifest block, with comments explaining it
   * and asking for the target library (REQ-14).
   * @param {{op: ('COPY'|'MOVE'), hashes: string[]}} p
   * @returns {string[]} The block's lines
   */
  function sendBlock(p) {
    const lines = [
      `# ${p.op === 'COPY' ? 'Copy' : 'Move'} ${countWords(p.hashes)} from this library to another one.`,
      '# TODO: Before running this file, replace the path after "->" below with the',
      '# folder of the library to send them to. It must already be a SIL library;',
      '# SIL refuses the placeholder. They keep their tags and sources there.',
    ];
    if (p.op === 'MOVE') {
      lines.push(
        '#',
        '# !!! MOVE DELETES THEM FROM THIS LIBRARY once each is copied.',
        '# !!! To keep them here as well, change MOVE to COPY and STOPMOVE to STOPCOPY.',
      );
    }
    lines.push(`${p.op} ${libraryPath} -> ${SEND_PLACEHOLDER}`, ...p.hashes, `STOP${p.op}`);
    return lines;
  }

  /**
   * A queued REMOVE, REFETCH or MAKEGIF as a manifest block, with comments
   * explaining it. A REMOVE or REFETCH block turns its flag off. A REFETCH
   * lists the library's import settings before it, commented out, to be
   * changed if wanted (WEB-27); one queued with a SHRINK by an earlier
   * version sets it instead, and restores it after. MAKEGIF is one line
   * per image, each acted on at once.
   * A REMOVE lists first the images with none kept in their place, then the
   * rest after a SOURCESTO for each image kept (WEB-50).
   * @param {{op: ('REMOVE'|'REFETCH'|'MAKEGIF'), hashes: string[], shrink: ?string,
   *     byKept: Map<string, string[]>}} p - As opBlocks gives it
   * @returns {string[]} The block's lines
   */
  function opBlock(p) {
    const n = p.hashes.length;
    if (p.op === 'MAKEGIF') {
      return [
        `# Export ${countOf(n, 'image')} as animated GIF, for tools that can't show other`,
        '# video formats. Written to the GIFFOLDER folder (gifexport/ in the',
        '# library unless set), named after the image, or by hash if it has no',
        '# name. The library is not changed.',
        ...p.hashes.map((h) => 'MAKEGIF=' + h),
      ];
    }
    if (p.op === 'REMOVE') {
      const kept = [...p.byKept].filter(([to]) => to);
      return [
        `# Remove ${countWords(p.hashes)} from this library: each file, its tags, and its`,
        '# records. A library under git keeps them in its history.',
        ...(kept.length ? ['# Those after a SOURCESTO are duplicates of the image it names, which is given',
          '# their sources, so that running an old manifest won\'t load them again.'] : []),
        'REMOVE', ...(p.byKept.get('') || []),
        ...kept.flatMap(([to, hashes]) => ['SOURCESTO=' + to, ...hashes]),
        ...(kept.length ? ['SOURCESTO='] : []), 'REMOVE=off',
      ];
    }
    const lines = [
      `# Fetch ${countWords(p.hashes)} again from the web addresses or local files they came`,
      '# from. Each replaces its stored file if it still matches it, keeping its',
      '# tags and date; the old file is kept in replacedWithHigherRes/. Those with',
      '# no web address or local path recorded are left as they are (NOSOURCE).',
    ];
    if (p.shrink) {
      lines.push(
        p.shrink === '0' ? '# Not shrunk, for these images only:' : `# Shrunk to about ${p.shrink} KB, for these images only:`,
        `SHRINK=${p.shrink}kb`,
        'REFETCH', ...p.hashes, 'REFETCH=off',
        '# Back to the library\'s own SHRINK:', 'SHRINK=',
      );
      return lines;
    }
    const own = data.importSettings || {};
    lines.push(
      '# TODO: The settings below are the library\'s import settings. You may wish',
      '# to uncomment and change some of them, eg SHRINK',
      ...IMPORT_SETTINGS.map((k) => `# ${k}=${own[k] ?? ''}`),
      'REFETCH', ...p.hashes, 'REFETCH=off',
      '# A setting uncommented above stays set to the end of this file, where',
      '# only refetches follow.',
    );
    return lines;
  }

  /**
   * The queued TAG and UNTAG entries joined into one manifest block per
   * change: entries with the same op and the same tags, as written, give
   * one block of their images, each listed once. Blocks are in the order
   * their first entry was queued.
   * Changing the order is safe because cancelOpposite keeps at most one
   * change queued for each image and tag (by tagKey), and SIL's TAG and
   * UNTAG each change one tag's link only (not tags below it; WebSIL
   * can't queue UNTAG=*). So no two blocks change the same link, and the
   * outcome is the same in any order. The queue itself is left as it is.
   * @returns {{op: ('TAG'|'UNTAG'), tags: string[], hashes: string[]}[]}
   */
  function tagBlocks() {
    const blocks = new Map();
    for (const p of pending) {
      if (p.op !== 'TAG' && p.op !== 'UNTAG') continue;
      const key = p.op + '\n' + p.tags.join(',');
      if (!blocks.has(key)) blocks.set(key, { op: p.op, tags: p.tags, hashes: [] });
      const b = blocks.get(key);
      for (const h of p.hashes) if (!b.hashes.includes(h)) b.hashes.push(h);
    }
    return [...blocks.values()];
  }

  /**
   * The queued operations joined into one manifest block per operation,
   * in OP_ORDER, each file listed once (WEB-27), wherever its entries fall
   * in the queue. A refetch queued with a SHRINK by an earlier version is
   * a block of its own, for each SHRINK, before the rest, so settings
   * uncommented in the last block reach the end of the file. byKept has a
   * block's files by the image kept in their place (WEB-50), '' for none, as
   * when that one is leaving too.
   * @returns {{op: string, hashes: string[], shrink: ?string, byKept: Map<string, string[]>}[]}
   */
  function opBlocks() {
    const out = [];
    for (const op of OP_ORDER) {
      const blocks = new Map();
      for (const p of pending.filter((x) => x.op === op)) {
        const key = op === 'REFETCH' ? p.shrink || '' : '';
        if (!blocks.has(key)) blocks.set(key, { op, hashes: [], shrink: key, byKept: new Map() });
        const b = blocks.get(key);
        const to = p.to && !opQueued('REMOVE', p.to) && !opQueued('MOVE', p.to) ? p.to : '';
        for (const h of p.hashes) {
          if (b.hashes.includes(h)) continue;
          b.hashes.push(h);
          if (!b.byKept.has(to)) b.byKept.set(to, []);
          b.byKept.get(to).push(h);
        }
      }
      const keys = [...blocks.keys()].sort((a, b) => (a === '') - (b === ''));
      out.push(...keys.map((k) => blocks.get(k)));
    }
    return out;
  }

  /**
   * A date and time for a manifest comment, in the user's style and zone.
   * @param {Date} date
   * @returns {string} eg '11/21/2026, 10:42:07 AM EST'
   */
  function timeWords(date) {
    return date.toLocaleString(undefined, { timeZone: TIME_ZONE, timeZoneName: 'short' });
  }

  /**
   * The queued changes as a SIL manifest. LIBRARY is given, so it works
   * from any folder, eg Downloads. Names follow every tag change, which
   * then ends, then tag tree changes (WEB-41, treeOrder), then operations, so that images are tagged and named before
   * they are sent or exported, and nothing is tagged twice: GIF exports, copies and moves, removals, then
   * refetches (which give images new hashes, so must follow anything
   * naming the old ones, and whose import settings, if uncommented, stay
   * set to the end).
   * @returns {string}
   */
  function manifestText() {
    const lines = [
      `# WebSIL changes, ${timeWords(new Date())}`,
      '# Files are given by hash. Run with:',
      `#   sil LIBRARY=${shellQuote(libraryPath)} BUILDWEB <this file>`,
      `LIBRARY=${libraryPath}`,
    ];
    let tag = '', untag = '';
    const blocks = tagBlocks();
    if (blocks.some((p) => p.tags.some(isFieldTag))) {
      lines.push('', '# Tags with @ fields are filled in by SIL from each file, eg',
        '# Audio/@Artist gives Audio/Pat Benatar; @A|@B is A, or B if the file has none.');
    }
    for (const p of blocks) {
      lines.push('');
      const value = p.tags.join(',');
      if (p.op === 'TAG') {
        if (untag) { lines.push('UNTAG='); untag = ''; }
        lines.push('TAG=' + value); tag = value;
      } else {
        if (tag) { lines.push('TAG='); tag = ''; }
        lines.push('UNTAG=' + value); untag = value;
      }
      lines.push(...p.hashes);
    }
    if (tag) lines.push('TAG=');
    if (untag) lines.push('UNTAG=');
    const names = pending.filter((p) => p.op === 'NAME');
    if (names.length) {
      lines.push('', `# Name ${countWords(names.map((p) => p.hashes[0]))}. Their tag links take the name; an empty`,
        '# NAME removes it. Each NAME is for the file on the line after it.');
      for (const p of names) lines.push('NAME=' + p.name, p.hashes[0]);
    }
    const tree = pending.filter(isTreeChange);
    if (tree.length) {
      lines.push('', '# Tag tree changes. Each names the tree as WebSIL showed it, so they run',
        '# in an order that keeps those names: link removals, other link changes,',
        '# then moves, each before a move of its source or target. They follow the',
        '# tag changes, so a tag queued under an old name moves with its rename,',
        '# and come before operations, so copies carry the new tags.');
      for (const p of treeOrder(tree)) lines.push(...treeAgeComment(p), treeComment(p), treeLine(p));
    }
    for (const p of opBlocks()) lines.push('', ...(SEND_OPS.has(p.op) ? sendBlock(p) : opBlock(p)));
    return lines.join('\n') + '\n';
  }

  /**
   * File name for a downloaded manifest, eg WebSIL_Manifest_2026-11-21_1042.txt.
   * @returns {string}
   */
  function manifestName() {
    const f = {};
    new Intl.DateTimeFormat('en-US', {
      timeZone: TIME_ZONE, hourCycle: 'h23',
      year: 'numeric', month: '2-digit', day: '2-digit', hour: '2-digit', minute: '2-digit',
    }).formatToParts(new Date()).forEach((p) => { f[p.type] = p.value; });
    return `WebSIL_Manifest_${f.year}-${f.month}-${f.day}_${f.hour}${f.minute}.txt`;
  }

  /**
   * Show the queued changes dialog.
   * @returns {void}
   */
  function showPending() {
    syncQueue();
    renderPendingDlg();
    $('pendingDlg').showModal();
    refreshStamp();
  }

  /**
   * Show another tab's queued changes in the open dialog: only the
   * manifest and the note on operations, keeping the manifest's scroll and
   * selection, unless the queue is now empty, or was.
   * @returns {void}
   */
  function refreshPendingDlg() {
    const text = $('manifestText');
    if (!text || !pending.length) { renderPendingDlg(); return; }
    const { scrollTop, selectionStart, selectionEnd } = text;
    text.value = manifestText();
    text.setSelectionRange(selectionStart, selectionEnd);
    text.scrollTop = scrollTop;
    $('utilNote').replaceWith(utilityNote());
  }

  /**
   * Empty the queue, for every tab, once the user confirms it. If another
   * tab changed it while that was asked, nothing is discarded, and it asks
   * again (WEB-48).
   * @param {boolean} [again=false] - It changed since it was last asked
   * @returns {void}
   */
  function discardPending(again = false) {
    syncQueue();
    if (!pending.length) return;
    const n = pendingTotal(), asked = queueSeen;
    if (!confirm((again ? 'The queue has changed, so nothing was discarded.\n\n' : '') +
      `Discard ${n === 1 ? 'the 1 queued change' : `all ${n.toLocaleString()} queued changes`}? ` +
      'This includes any from other tabs.')) return;
    // The question holds up this tab, so let it hear of other tabs' saves
    setTimeout(() => {
      syncQueue();
      if (queueSeen !== asked) { discardPending(true); return; }
      pending = [];
      savePending();
      refreshTiles();
      $('pendingDlg').close();
    }, DISCARD_WAIT);
  }

  /**
   * Fill the queued changes dialog for the queue as it is.
   * @returns {void}
   */
  function renderPendingDlg() {
    const body = $('pendingBody');
    body.replaceChildren();
    if (!pending.length) {
      body.innerHTML = '<p class="muted">Nothing queued. Select images, type tags in the bar that appears, and use Add tags or Remove tags. ' +
        'To have SIL copy, move, remove, refetch or export them as GIF, add the tag SILCOPY, SILMOVE, SILREMOVE, SILREFETCH or SILMAKEGIF. ' +
        'To name an image, use the box at the top of its right-click menu, or click its name in the full window view (its hash, with I for the extended info line), or press \' there. ' +
        'To rename, map, link or remove a tag, right-click it in the tag tree.</p>';
      return;
    }
    const name = manifestName();
    const cmd = `sil LIBRARY=${shellQuote(libraryPath)} BUILDWEB ~/Downloads/${name}`;
    body.innerHTML = `
      <p>This page can't change the library itself. Save these changes, which include any from this
      library's other tabs, as a manifest and run it with sil, which also rebuilds the page's data.
      Then reload the page, in each tab.</p>
      <div class="buttons">
        <button type="button" class="primary" id="dlBtn">Download manifest</button>
        <button type="button" id="copyBtn">Copy to clipboard</button>
        <button type="button" id="clearBtn" class="quiet">Discard all changes</button>
      </div>
      <p class="muted">Then run, adjusting the folder if your browser saves elsewhere:<br><code id="cmd"></code></p>
      <p class="muted">If you copied instead: paste into a new text file ending <code>.txt</code>, and run sil on that file in the same way.</p>
      <div id="utilNote"></div>
      <textarea readonly id="manifestText"></textarea>`;
    $('cmd').textContent = cmd;
    $('utilNote').replaceWith(utilityNote());
    $('manifestText').value = manifestText();
    $('dlBtn').addEventListener('click', () => {
      syncQueue();
      // Emptied in another tab: the dialog now says so
      if (!pending.length) return;
      const a = document.createElement('a');
      a.href = URL.createObjectURL(new Blob([manifestText()], { type: 'text/plain' }));
      a.download = name;
      a.click();
      setTimeout(() => URL.revokeObjectURL(a.href), 1000);
    });
    $('copyBtn').addEventListener('click', (e) => {
      syncQueue();
      if (pending.length) copyText(manifestText(), e.currentTarget);
    });
    $('clearBtn').addEventListener('click', () => discardPending());
  }

  /**
   * The queued changes dialog's note on operations to edit in the
   * manifest before running it (WEB-32): copies and moves need their
   * target library, and refetches may want other import settings. Each
   * operation queued gets a bullet, marked Required or Optional.
   * @returns {HTMLElement} The note, empty and hidden with neither queued
   */
  function utilityNote() {
    const note = document.createElement('div');
    note.id = 'utilNote';
    const queued = (op) => pending.some((p) => p.op === op);
    const items = [];
    const item = (required, html) => {
      const li = document.createElement('li');
      li.innerHTML = `<code>${html[0]}</code>: <span class="${required ? 'req' : 'opt'}">${required ? 'Required' : 'Optional'}</span> - ${html[1]}`;
      items.push(li);
    };
    const send = [...SEND_OPS].filter(queued).map((op) => OP_TAG_OF[op]).reverse();
    if (send.length) {
      item(true, [send.join('</code> and <code>'),
        `enter the path of the destination library, now the placeholder <code>${SEND_PLACEHOLDER}</code>`]);
    }
    if (queued('REFETCH')) {
      item(false, ['SILREFETCH', 'the files will be fetched again from their original source; you may want ' +
        'to change import settings such as <code>SHRINK</code>']);
    }
    note.hidden = !items.length;
    if (!items.length) return note;
    const p = document.createElement('p');
    p.innerHTML = '<strong>SIL Utility functions:</strong> some operations queued in the manifest ' +
      (send.length ? 'require' : 'can optionally have') + ' customization, and are marked TODO in it.';
    const ul = document.createElement('ul');
    ul.append(...items);
    note.append(p, ul);
    return note;
  }

  /**
   * Copy text to the clipboard, falling back to the older API for
   * browsers that don't allow the newer one on file:// pages, and say
   * how it went in a bubble above the button pressed.
   * @param {string} text
   * @param {HTMLElement} btn - The button pressed
   * @returns {void}
   */
  function copyText(text, btn) {
    const fallback = () => {
      const ta = $('manifestText');
      ta.select();
      if (document.execCommand('copy')) bubble(btn, 'Copied!');
      else bubble(btn, 'Copy failed: select the text and copy it', true);
    };
    if (navigator.clipboard?.writeText) {
      navigator.clipboard.writeText(text).then(() => bubble(btn, 'Copied!'), fallback);
    } else fallback();
  }

  /**
   * Show a short message in a bubble above an element, which stays for two
   * seconds then fades over two more (the .bubble animation). Unlike
   * toast, it shows inside a modal dialog, which covers everything else.
   * @param {HTMLElement} el - The element to show it above
   * @param {string} text
   * @param {boolean} [failed=false] - Color it as a failure
   * @returns {void}
   */
  function bubble(el, text, failed = false) {
    el.parentElement.querySelector('.bubble')?.remove();
    const b = document.createElement('span');
    b.className = 'bubble' + (failed ? ' failed' : '');
    b.setAttribute('role', 'status');
    b.textContent = text;
    b.style.left = `${el.offsetLeft + el.offsetWidth / 2}px`;
    b.style.top = `${el.offsetTop}px`;
    b.addEventListener('animationend', () => b.remove());
    el.parentElement.append(b);
  }

  // ------------------------------------------------------- library summary

  /**
   * Show the library summary dialog (WEB-10): totals of every kind of file,
   * a breakdown by type, and a histogram of file sizes.
   * @returns {void}
   */
  function showInfo() {
    const body = $('infoBody');
    const total = images.reduce((s, im) => s + im.bytes, 0);
    const shown = matched.reduce((s, im) => s + im.bytes, 0);
    const stat = (n, label) => `<div class="stat"><b>${n}</b><span>${label}</span></div>`;
    const byType = new Map();
    for (const im of images) {
      const t = byType.get(im.ext) || { n: 0, bytes: 0 };
      t.n++; t.bytes += im.bytes;
      byType.set(im.ext, t);
    }
    const dates = images.map((im) => im.date).filter(Boolean).sort();
    body.innerHTML = `
      <div class="stats">
        ${stat(images.length.toLocaleString(), images.length === 1 ? 'file' : 'files')}
        ${stat(humanSize(total), 'total file size')}
        ${stat(images.length ? humanSize(total / images.length) : '-', 'average file size')}
        ${stat(data.tags.length.toLocaleString(), data.tags.length === 1 ? 'tag' : 'tags')}
        ${stat(dates.length ? `${dates[0]} – ${dates[dates.length - 1]}` : '-', 'added')}
      </div>
      <p id="infoKinds"></p>
      <p class="muted">Shown with current filters: ${countOf(matched.length, 'file')}, ${humanSize(shown)}.
      Data built ${data.builtText}<span id="infoSil"></span>.</p>
      <h3>By type</h3>
      <table><thead><tr><th>Type</th><th>Files</th><th>Share</th><th>Total file size</th><th>Average file size</th></tr></thead><tbody>
      ${[...byType].sort((a, b) => b[1].n - a[1].n).map(([ext, t]) =>
        `<tr><td class="k-${kindOf(ext)}">${ext}</td><td>${t.n.toLocaleString()}</td><td>${(100 * t.n / images.length).toFixed(1)}%</td>` +
        `<td>${humanSize(t.bytes)}</td><td>${humanSize(t.bytes / t.n)}</td></tr>`).join('')}
      </tbody></table>
      <h3>File sizes</h3>
      <p class="muted">Click a bar to show only files in its range.</p>`;
    $('infoKinds').textContent = kindCounts();
    // Data built before SIL had versions has none
    if (data.sil) $('infoSil').textContent = ' by SIL ' + data.sil;
    const kinds = new Set(images.map((im) => kindOf(im.ext)));
    const legend = document.createElement('div');
    legend.className = 'legend';
    for (const [kind, word] of STAT_KINDS) {
      if (!kinds.has(kind)) continue;
      const item = document.createElement('span');
      item.innerHTML = `<i class="k-${kind}"></i>`;
      item.append(word);
      legend.append(item);
    }
    body.append(histogram(), legend);
    $('infoDlg').showModal();
  }

  /**
   * How many of the library's files are of each kind, with the audio's
   * total playing time, as the statistics dialog says it.
   * @returns {string} eg '120 images, 4 video, 30 audio playing 1:52:07'
   */
  function kindCounts() {
    const n = { images: 0, video: 0, audio: 0 };
    let seconds = 0, unknown = 0;
    for (const im of images) {
      n[kindOf(im.ext)]++;
      if (!im.audio) continue;
      if (im.meta.seconds === null) unknown++; else seconds += im.meta.seconds;
    }
    let audio = `${n.audio.toLocaleString()} audio`;
    if (n.audio > unknown) audio += ' playing ' + playTime(Math.round(seconds));
    if (unknown) audio += ` (${unknown.toLocaleString()} of unknown length)`;
    return `${countOf(n.images, 'image')}, ${n.video.toLocaleString()} video, ${audio}`;
  }

  /**
   * An SVG histogram of file sizes, in bins doubling from HIST_FIRST to as
   * far as the largest file needs. Each bar is stacked from its kinds
   * (STAT_KINDS). Hovering a bar shows its counts; clicking one sets the
   * file size filter to its range.
   * @returns {SVGSVGElement}
   */
  function histogram() {
    const largest = images.reduce((m, im) => Math.max(m, im.bytes), 0);
    const edges = [HIST_FIRST];
    while (edges[edges.length - 1] <= largest) edges.push(edges[edges.length - 1] * 2);
    const counts = edges.map(() => ({ n: 0, images: 0, video: 0, audio: 0 }));
    for (const im of images) {
      const c = counts[edges.findIndex((e) => im.bytes < e)];
      c.n++; c[kindOf(im.ext)]++;
    }
    let lo = counts.findIndex((c) => c.n > 0), hi = counts.length - 1 - [...counts].reverse().findIndex((c) => c.n > 0);
    if (lo < 0) { lo = 0; hi = 0; }
    const bins = [];
    for (let i = lo; i <= hi; i++) {
      const from = i ? edges[i - 1] : 0, to = edges[i];
      const label = i === 0 ? `< ${humanSize(to)}` : `${humanSize(from)}–${humanSize(to)}`;
      bins.push({ ...counts[i], from, to, label, tick: i === 0 ? '<' + humanSize(to) : humanSize(from) });
    }
    const parts = (b) => STAT_KINDS.filter(([k]) => b[k])
      .map(([k, word]) => (k === 'images' ? countOf(b[k], 'image') : `${b[k].toLocaleString()} ${word}`)).join(', ');
    const W = 700, H = 220, padL = 8, padB = 34, padT = 18;
    const max = Math.max(1, ...bins.map((b) => b.n));
    const slot = (W - padL * 2) / bins.length, barW = Math.max(4, slot - 2);
    const ns = 'http://www.w3.org/2000/svg';
    const svg = document.createElementNS(ns, 'svg');
    svg.setAttribute('viewBox', `0 0 ${W} ${H}`);
    svg.setAttribute('class', 'hist');
    svg.setAttribute('role', 'img');
    svg.setAttribute('aria-label', 'Number of files by file size: ' + bins.map((b) => `${b.label}: ${b.n} (${parts(b) || 'none'})`).join('; '));
    const el = (name, attrs, parent = svg) => {
      const e = document.createElementNS(ns, name);
      for (const k in attrs) e.setAttribute(k, attrs[k]);
      parent.append(e);
      return e;
    };
    const base = H - padB;
    el('line', { x1: padL, x2: W - padL, y1: base + 0.5, y2: base + 0.5, class: 'axis' });
    // Statistics is a modal dialog, in the top layer, which no z-index
    // reaches: the tooltip must be inside it to be drawn over it
    const tip = $('tooltip');
    $('infoDlg').append(tip);
    bins.forEach((b, i) => {
      const x = padL + i * slot + 1, h = b.n ? Math.max(2, (base - padT) * b.n / max) : 0, y = base - h;
      const r = Math.min(4, h, barW / 2);
      const bar = el('g', { class: 'bar' });
      // Each kind's part, from the bottom; the top one takes the rounded corners
      const stack = STAT_KINDS.map(([k]) => k).filter((k) => b[k]);
      let at = base;
      stack.forEach((k, j) => {
        const top = j === stack.length - 1 ? y : at - h * b[k] / b.n;
        const d = j === stack.length - 1
          ? `M${x},${at} V${top + r} Q${x},${top} ${x + r},${top} H${x + barW - r} Q${x + barW},${top} ${x + barW},${top + r} V${at} Z`
          : `M${x},${at} V${top} H${x + barW} V${at} Z`;
        el('path', { class: 'b ' + k, d }, bar);
        at = top;
      });
      if (bins.length <= 12 || i % 2 === 0) {
        el('text', { x: x + barW / 2, y: base + 14, 'text-anchor': 'middle' }).textContent = b.tick;
      }
      if (b.n === max) el('text', { x: x + barW / 2, y: y - 4, 'text-anchor': 'middle' }).textContent = b.n.toLocaleString();
      const hit = el('rect', { class: 'hit', x: x - 1, y: padT - 10, width: slot, height: base - padT + 10 }, bar);
      hit.addEventListener('mousemove', (e) => {
        tip.textContent = `${b.label}: ${countOf(b.n, 'file')} (${(100 * b.n / Math.max(1, images.length)).toFixed(1)}%)` +
          (b.n ? ': ' + parts(b) : '');
        tip.style.left = e.clientX + 12 + 'px';
        tip.style.top = e.clientY + 12 + 'px';
        tip.hidden = false;
      });
      hit.addEventListener('mouseleave', () => { tip.hidden = true; });
      hit.addEventListener('click', () => {
        tip.hidden = true;
        $('sizeMin').value = b.from ? humanSize(b.from).replace(' ', '').toLowerCase() : '';
        // The bin's own edge: file sizes can't be typed to the byte, so a file of
        // exactly this file size passes the next bin's range too, but none is left out
        $('sizeMax').value = humanSize(b.to).replace(' ', '').toLowerCase();
        readFilterInputs();
        $('infoDlg').close();
      });
    });
    return svg;
  }

  // ----------------------------------------------------------- staleness

  /**
   * Whether the library has changed since some page data was built, by the
   * stamp as last read.
   * @param {(number|undefined)} built - Epoch seconds; undefined if unknown
   * @returns {boolean} False if either time is unknown
   */
  function changedSince(built) {
    return !!window.SIL_STAMP && window.SIL_STAMP.changed > built;
  }

  /**
   * Compare the data's build time with the stamp left by the last sil run
   * to change the library, and say if the page is out of date.
   * @returns {void}
   */
  function checkStale() {
    const s = window.SIL_STAMP, note = $('notice');
    if (!s || !data) return;
    const cmd = `sil LIBRARY=${shellQuote(libraryPath)} BUILDWEB`;
    if (s.built > data.built) {
      note.innerHTML = 'This page\'s data has been rebuilt. <button type="button" id="reloadBtn">Reload</button>';
      $('reloadBtn').addEventListener('click', () => location.reload());
    } else if (changedSince(data.built)) {
      note.innerHTML = 'The library has changed since this page\'s data was built ' +
        `(${data.builtText}; last change ${s.changedText}). To update it, run <code></code> and reload.`;
      note.querySelector('code').textContent = cmd;
      note.title = 'Last run: ' + s.command;
    } else { note.hidden = true; return; }
    note.hidden = false;
  }

  /**
   * Reread web/silStamp.js, eg when the user returns from a terminal. If the
   * library has changed, an open queued changes dialog takes that up, for
   * its comments on tree changes (treeAgeComment).
   * @returns {void}
   */
  function refreshStamp() {
    const sc = document.createElement('script');
    sc.src = 'web/silStamp.js?' + Date.now();
    const before = window.SIL_STAMP?.changed;
    sc.onload = () => {
      sc.remove();
      checkStale();
      if ($('pendingDlg').open && window.SIL_STAMP?.changed !== before) refreshPendingDlg();
    };
    sc.onerror = () => sc.remove();
    document.head.append(sc);
  }

  // ------------------------------------------------------------ hover tips

  // The element whose data-tip #hovertip shows, and the observer that
  // follows its changes. Drawn by script, not by CSS ::after, as Tor
  // Browser shows no generated content on file:// pages
  let tipEl = null;
  const tipWatch = new MutationObserver(() => placeHoverTip());

  /**
   * Show an element's data-tip, the name of an icon button, at once
   * (unlike a title). Below the element, centred, or from its left edge
   * for a long one (.tipwrap, #gatherBtn) and its right edge for .tipr,
   * then kept in the window. None for a button whose menu or help is open.
   * @param {HTMLElement} el - An element with a data-tip
   * @returns {void}
   */
  function showHoverTip(el) {
    if (tipEl !== el) {
      tipWatch.disconnect();
      tipEl = el;
      tipWatch.observe(el, { attributes: true, attributeFilter: ['data-tip', 'aria-expanded'] });
    }
    placeHoverTip();
  }

  /**
   * Draw #hovertip for tipEl, as it is now, or hide it if tipEl has no tip.
   * @returns {void}
   */
  function placeHoverTip() {
    const tip = $('hovertip'), el = tipEl;
    const text = el && el.isConnected ? el.dataset.tip : '';
    if (!text || el.getAttribute('aria-expanded') === 'true') { tip.hidden = true; return; }
    // A modal dialog is in the top layer, which no z-index reaches
    const home = el.closest('dialog[open]') || document.body;
    if (tip.parentElement !== home) home.append(tip);
    tip.textContent = text;
    tip.classList.toggle('wrap', el.matches('.tipwrap, #gatherBtn'));
    // Measured at the window's left, where its width isn't squeezed
    tip.style.left = tip.style.top = '0px';
    tip.hidden = false;
    const r = el.getBoundingClientRect(), t = tip.getBoundingClientRect();
    const m = 4, gap = el.closest('.treetools') ? 4 : 8;
    let left = r.left + (r.width - t.width) / 2;
    if (tip.classList.contains('wrap')) left = r.left;
    else if (el.classList.contains('tipr')) left = r.right - t.width;
    left = Math.max(m, Math.min(left, window.innerWidth - m - t.width));
    // Above, if there is no room below
    let top = r.bottom + gap;
    if (top + t.height > window.innerHeight - m) top = Math.max(m, r.top - gap - t.height);
    tip.style.left = left + 'px';
    tip.style.top = top + 'px';
  }

  /**
   * Hide #hovertip, and stop following its element.
   * @returns {void}
   */
  function hideHoverTip() {
    tipWatch.disconnect();
    tipEl = null;
    $('hovertip').hidden = true;
  }

  /**
   * Show data-tip names on hover, and on keyboard focus. Pointer events,
   * not mouse events, as Firefox sends no mouse events to a disabled
   * button, eg #playBtn with no audio.
   * @returns {void}
   */
  function wireHoverTips() {
    document.addEventListener('pointerover', (e) => {
      const el = e.target.closest('[data-tip]');
      if (el) showHoverTip(el); else if (tipEl) hideHoverTip();
    });
    document.addEventListener('pointerout', (e) => {
      if (tipEl && !tipEl.contains(e.relatedTarget)) hideHoverTip();
    });
    document.addEventListener('focusin', (e) => {
      if (e.target.matches('[data-tip]:focus-visible')) showHoverTip(e.target);
    });
    document.addEventListener('focusout', (e) => {
      if (e.target === tipEl) hideHoverTip();
    });
    // A tip would stay where its element was
    document.addEventListener('scroll', () => { if (tipEl) hideHoverTip(); }, true);
  }

  // ---------------------------------------------------------------- wiring

  /**
   * Read the date, file size, type and sort controls into the state, and refilter.
   * @returns {void}
   */
  function readFilterInputs() {
    syncFilterInputs();
    applyFilters();
  }

  /**
   * Read the date, file size, type and sort controls into the state, marking a
   * date or file size that can't be read. Doesn't refilter.
   * @returns {void}
   */
  function syncFilterInputs() {
    let from = parseDay($('dateFrom').value), to = parseDay($('dateTo').value);
    if (from && to && from > to) [from, to] = [to, from];
    for (const [id, day] of [['dateFrom', from], ['dateTo', to]]) {
      if (day) $(id).value = dayText(day);
      $(id).parentElement.style.borderColor = $(id).value.trim() && !day ? 'var(--exclude)' : '';
    }
    state.dateFrom = from;
    state.dateTo = to;
    const dated = Boolean(from || to);
    const showTo = Boolean($('dateTo').value) || (addingTo && dated);
    $('toPicker').hidden = !showTo;
    $('addTo').hidden = !dated || showTo;
    $('dayBack').hidden = $('dayOn').hidden = !dated;
    if (!showTo) { addingTo = false; calField = 'dateFrom'; }
    state.sizeMin = parseSize($('sizeMin').value);
    state.sizeMax = parseSize($('sizeMax').value);
    state.type = $('typeSel').value;
    state.sort = $('sortSel').value;
    for (const id of ['sizeMin', 'sizeMax']) {
      $(id).style.borderColor = $(id).value && parseSize($(id).value) === null ? 'var(--exclude)' : '';
    }
  }

  // --------------------------------------------------------- date filter

  /**
   * Whether text is a real day written YYYY-MM-DD.
   * @param {string} text
   * @returns {boolean} false for eg 2026-02-30
   */
  function isDay(text) {
    return /^\d{4}-\d{2}-\d{2}$/.test(text) && !isNaN(Date.parse(text)) &&
      new Date(text).toISOString().slice(0, 10) === text;
  }

  /**
   * Read a day as typed in a date box.
   * @param {string} text - MM/DD/YYYY, leading zeros optional, or YYYY-MM-DD
   * @returns {string} YYYY-MM-DD, or '' if empty or not a day
   */
  function parseDay(text) {
    const t = text.trim();
    const m = /^(\d{1,2})\/(\d{1,2})\/(\d{4})$/.exec(t);
    const day = m ? `${m[3]}-${m[1].padStart(2, '0')}-${m[2].padStart(2, '0')}` : t;
    return isDay(day) ? day : '';
  }

  /**
   * A day as the date boxes show it.
   * @param {string} day - YYYY-MM-DD, or ''
   * @returns {string} MM/DD/YYYY, or ''
   */
  function dayText(day) {
    return day.replace(/^(\d+)-(\d+)-(\d+)$/, '$2/$3/$1');
  }

  /**
   * The day some days after another. Worked out in UTC, so a change to or
   * from summer time can't skip or repeat a day.
   * @param {string} day - YYYY-MM-DD
   * @param {number} n - Days to add; negative for earlier
   * @returns {string} YYYY-MM-DD
   */
  function addDays(day, n) {
    const d = new Date(day);
    d.setUTCDate(d.getUTCDate() + n);
    return d.toISOString().slice(0, 10);
  }

  /**
   * The first day of the month some months after a day's.
   * @param {string} day - YYYY-MM-DD
   * @param {number} n - Months to add; negative for earlier
   * @returns {string} YYYY-MM-01
   */
  function addMonths(day, n) {
    const d = new Date(day.slice(0, 8) + '01');
    d.setUTCMonth(d.getUTCMonth() + n);
    return d.toISOString().slice(0, 10);
  }

  /**
   * Today, where the user is (see TIME_ZONE).
   * @returns {string} YYYY-MM-DD
   */
  function today() {
    const f = {};
    new Intl.DateTimeFormat('en-US', { timeZone: TIME_ZONE, year: 'numeric', month: '2-digit', day: '2-digit' })
      .formatToParts(new Date()).forEach((p) => { f[p.type] = p.value; });
    return `${f.year}-${f.month}-${f.day}`;
  }

  /**
   * The width of a calendar day's dot. Its area, rather than its width,
   * grows evenly with the count, as that is what the eye compares; one
   * image still gets a dot large enough to see behind the number.
   * @param {number} n - Images that day
   * @returns {number} CSS pixels; 0 for no images
   */
  function dotSize(n) {
    if (!n) return 0;
    const least = 12, most = 31;
    const share = (Math.min(n, DOT_MAX) - 1) / (DOT_MAX - 1);
    return Math.sqrt(least ** 2 + share * (most ** 2 - least ** 2));
  }

  /**
   * The first and last days the calendar shows: whole weeks, from Sunday,
   * covering its month.
   * @returns {string[]} [first, last], YYYY-MM-DD
   */
  function calendarSpan() {
    const end = addDays(addMonths(calMonth, 1), -1);
    return [addDays(calMonth, -new Date(calMonth).getUTCDay()), addDays(end, 6 - new Date(end).getUTCDay())];
  }

  /**
   * Draw the calendar for calMonth, from the date filter and dayCounts,
   * keeping the keyboard's focus on the same control.
   * @returns {void}
   */
  function renderCalendar() {
    const cal = $('calendar');
    const had = cal.contains(document.activeElement) ? document.activeElement.dataset : null;
    const { dateFrom, dateTo } = state;
    const now = today();
    const [first, last] = calendarSpan();
    const format = (day, options) => new Date(day).toLocaleDateString('en-US', { timeZone: 'UTC', ...options });
    const button = (label, text, months) => {
      const b = document.createElement('button');
      b.type = 'button';
      b.textContent = text;
      b.title = label;
      b.setAttribute('aria-label', label);
      b.dataset.months = months;
      return b;
    };

    const months = document.createElement('div');
    months.className = 'months';
    const title = document.createElement('strong');
    title.textContent = format(calMonth, { month: 'long', year: 'numeric' });
    months.append(button('Previous year', '«', -12), button('Previous month', '‹', -1), title,
      button('Next month', '›', 1), button('Next year', '»', 12));

    const days = document.createElement('div');
    days.className = 'days';
    for (const letter of 'SMTWTFS') {
      const s = document.createElement('span');
      s.textContent = letter;
      days.append(s);
    }
    for (let day = first; day <= last; day = addDays(day, 1)) {
      const n = dayCounts.get(day) || 0;
      const b = document.createElement('button');
      b.type = 'button';
      b.dataset.day = day;
      b.textContent = Number(day.slice(8));
      b.title = countOf(n, 'image');
      b.setAttribute('aria-label', `${format(day, { dateStyle: 'long' })}, ${b.title}`);
      b.tabIndex = -1;
      b.style.setProperty('--dot', dotSize(n) + 'px');
      const sel = day === dateFrom || day === dateTo;
      b.className = 'day';
      b.classList.toggle('none', !n);
      b.classList.toggle('other', day.slice(0, 7) !== calMonth.slice(0, 7));
      b.classList.toggle('within', Boolean(dateFrom && dateTo) && day > dateFrom && day < dateTo);
      b.classList.toggle('today', day === now);
      b.classList.toggle('sel', sel);
      b.setAttribute('aria-pressed', sel);
      days.append(b);
    }
    // Tab reaches one day, and the arrow keys the rest
    const stop = [state[calField], now, calMonth].find((d) => d >= first && d <= last);
    days.querySelector(`[data-day="${stop}"]`).tabIndex = 0;

    // Each dot is for exactly its number, but the last, where they stop growing
    const scale = document.createElement('div');
    scale.className = 'scale';
    scale.append('Images:');
    for (const n of [0, 1, 25, DOT_MAX]) {
      const s = document.createElement('span');
      s.textContent = n === DOT_MAX ? n + '+' : n;
      s.classList.toggle('none', !n);
      s.style.setProperty('--dot', dotSize(n) + 'px');
      scale.append(s);
    }

    cal.replaceChildren(months, days, scale);
    if (dateFrom || dateTo) {
      const clear = document.createElement('button');
      clear.type = 'button';
      clear.className = 'clear';
      clear.textContent = 'Clear date filter';
      cal.append(clear);
    }
    $('calFrom').setAttribute('aria-expanded', calField === 'dateFrom');
    $('calTo').setAttribute('aria-expanded', calField === 'dateTo');
    if (had) {
      const same = had.day ? cal.querySelector(`[data-day="${had.day}"]`)
        : had.months ? cal.querySelector(`[data-months="${had.months}"]`) : null;
      (same || days.querySelector('[tabindex="0"]')).focus();
    }
  }

  /**
   * The end of the date filter that the ← or → button moves past: `from`
   * going back and `to` going on, or the one date set.
   * @param {number} dir - -1 for ←, 1 for →
   * @returns {string} YYYY-MM-DD, or '' with no date set
   */
  function dateEdge(dir) {
    const { dateFrom, dateTo } = state;
    return (dir < 0 ? dateFrom || dateTo : dateTo || dateFrom) || '';
  }

  /**
   * The nearest day with images (as the calendar counts them, in dayCounts)
   * before or after a day.
   * @param {string} day - YYYY-MM-DD
   * @param {number} dir - -1 for earlier, 1 for later
   * @returns {string} YYYY-MM-DD, or '' if there is none
   */
  function nextImageDay(day, dir) {
    let best = '';
    for (const d of dayCounts.keys()) {
      if (dir < 0 ? d < day && d > best : d > day && (!best || d < best)) best = d;
    }
    return best;
  }

  /**
   * Disable ← or → when no day with images lies beyond the date filter
   * that way, so they stop at the first and last days.
   * @returns {void}
   */
  function updateDaySteps() {
    for (const [id, dir, word] of [['dayBack', -1, 'earlier'], ['dayOn', 1, 'later']]) {
      const b = $(id);
      b.disabled = !nextImageDay(dateEdge(dir), dir);
      setTip(b, b.disabled ? `No ${word} day with images` : `The next ${word} day with images`);
    }
  }

  /**
   * Turn the calendar to a day's month, unless the day is already in view.
   * @param {string} day - YYYY-MM-DD, or '' to leave it
   * @returns {void}
   */
  function showDay(day) {
    const [first, last] = calendarSpan();
    if (day && (day < first || day > last)) calMonth = addMonths(day, 0);
  }

  /**
   * Open the calendar for a date field, at its day, else the other field's,
   * else the last day with images, else today.
   * @param {string} field - dateFrom or dateTo
   * @returns {void}
   */
  function openCalendar(field) {
    calField = field;
    const newest = [...dayCounts.keys()].reduce((a, b) => (a > b ? a : b), '');
    calMonth = addMonths(state[field] || state.dateFrom || state.dateTo || newest || today(), 0);
    $('calendar').hidden = false;
    renderCalendar();
  }

  /**
   * Close the calendar, if open.
   * @returns {void}
   */
  function closeCalendar() {
    $('calendar').hidden = true;
    for (const id of ['calFrom', 'calTo']) $(id).setAttribute('aria-expanded', false);
  }

  /**
   * Set the date filter, and refilter.
   * @param {string} from - YYYY-MM-DD, or ''
   * @param {string} to - YYYY-MM-DD, or ''
   * @returns {void}
   */
  function setDates(from, to) {
    $('dateFrom').value = dayText(from);
    $('dateTo').value = dayText(to);
    syncFilterInputs();
    if (!$('calendar').hidden) showDay(state[calField]);
    applyFilters();
  }

  /**
   * Connect the date filter's boxes, buttons and calendar.
   * @returns {void}
   */
  function wireDates() {
    for (const id of ['dateFrom', 'dateTo']) {
      $(id).addEventListener('change', () => {
        // Emptying the `to` box brings back Add To
        if (id === 'dateTo' && !$(id).value.trim()) { $(id).value = ''; addingTo = false; }
        syncFilterInputs();
        if (!$('calendar').hidden) showDay(state[calField]);
        applyFilters();
      });
    }
    for (const [id, field] of [['calFrom', 'dateFrom'], ['calTo', 'dateTo']]) {
      $(id).addEventListener('click', () => {
        if (!$('calendar').hidden && calField === field) closeCalendar(); else openCalendar(field);
      });
    }
    $('addTo').addEventListener('click', () => {
      addingTo = true;
      syncFilterInputs();
      openCalendar('dateTo');
      $('dateTo').focus();
    });
    for (const [id, dir] of [['dayBack', -1], ['dayOn', 1]]) {
      $(id).addEventListener('click', () => {
        const { dateFrom, dateTo } = state;
        const edge = dateEdge(dir);
        const day = nextImageDay(edge, dir);
        if (!day) return;
        const n = Math.round((Date.parse(day) - Date.parse(edge)) / 86400000);
        setDates(dateFrom && addDays(dateFrom, n), dateTo && addDays(dateTo, n));
      });
    }
    $('calendar').addEventListener('click', (e) => {
      const b = e.target.closest('button');
      if (!b) return;
      if (b.dataset.day) {
        setDates(calField === 'dateFrom' ? b.dataset.day : state.dateFrom, calField === 'dateTo' ? b.dataset.day : state.dateTo);
      } else if (b.dataset.months) {
        calMonth = addMonths(calMonth, Number(b.dataset.months));
        renderCalendar();
      } else {
        addingTo = false;
        setDates('', '');
      }
    });
    $('calendar').addEventListener('keydown', (e) => {
      const step = { ArrowLeft: -1, ArrowRight: 1, ArrowUp: -7, ArrowDown: 7 }[e.key];
      const from = e.target.dataset.day;
      if (!step || !from) return;
      e.preventDefault();
      const day = addDays(from, step);
      showDay(day);
      renderCalendar();
      $('calendar').querySelector(`[data-day="${day}"]`).focus();
    });
    document.addEventListener('pointerdown', (e) => {
      if (!$('calendar').hidden && !$('dates').contains(e.target)) closeCalendar();
    });
  }

  // --------------------------------------------------------- page address

  /** Sort orders as named in the page's address, by their sortSel value. */
  const SORT_NAMES = {
    'date-desc': 'newest', 'date-asc': 'oldest', name: 'name', album: 'album', similar: 'similar', 'size-desc': 'largest', 'size-asc': 'smallest', random: 'random',
  };
  /** The address fragment the page last wrote or read, so the hashchange it may cause is ignored. */
  let urlSeen = null;
  /** @type {?{file: string, section: string, full: boolean}} The file the address last read goes to (WEB-45). */
  let urlFile = null;
  /** The tags the address last read pins (WEB-52), by full path. */
  let urlPins = [];
  /**
   * The open question of which pins to use (usePins), null for none. `then` is
   * run once it is answered.
   * @type {?{then: ?function(): void}}
   */
  let pinQuestion = null;

  /**
   * Percent-encode a setting's value for the address, so = and & in it
   * can't be read as the setting's syntax. / is left readable, being legal
   * in a fragment and meaningless to readUrl (encodeURIComponent already
   * leaves !, * and ~).
   * @param {string} s
   * @returns {string} eg '%3DAnimal/Dog' for '=Animal/Dog'
   */
  function urlEncode(s) {
    return encodeURIComponent(s).replace(/%2F/gi, '/');
  }

  /**
   * The filters, sort and view that differ from their defaults, and the
   * pins, as an address fragment of name=value settings joined by &. Each tag
   * filter is its own tag= setting, and each text filter its own text=
   * setting, written as it would be typed in the filter box.
   * @returns {string} eg 'tag=Animal&tag=!Animal/Dog&sort=random', or '' if
   *     all are defaults
   */
  function settingsHash() {
    const out = [];
    const add = (key, value) => out.push(key + '=' + urlEncode(value));
    for (const t of state.include) add('tag', termLabel(t));
    for (const t of state.exclude) add('tag', '!' + termLabel(t));
    for (const t of state.texts) add('text', textLabel(t));
    if (state.dateFrom) add('from', state.dateFrom);
    if (state.dateTo) add('to', state.dateTo);
    // File sizes as typed, eg 1.5mb, rather than in bytes
    if (state.sizeMin !== null) add('min', $('sizeMin').value.trim());
    if (state.sizeMax !== null) add('max', $('sizeMax').value.trim());
    if (state.type) add('type', state.type);
    if (isLaidOver(state.sort) && state.sortUnder !== 'date-desc') {
      // Not through add, which would encode the comma
      out.push(`sort=${SORT_NAMES[state.sort]},${SORT_NAMES[state.sortUnder]}`);
    } else if (state.sort !== 'date-desc') add('sort', SORT_NAMES[state.sort]);
    // What a page opened from the address starts with is what the browser
    // keeps, which another tab may have changed; this one, what it holds
    const kept = [prefs, readPrefs()];
    // Fit is the default, but this browser may keep Fill instead
    const fill = document.body.classList.contains('fill');
    if (fill || kept.some((p) => p.fit === 'fill')) add('tiles', fill ? 'fill' : 'fit');
    // Off is the default, but this browser may keep it on
    if (gather || kept.some((p) => p.gather)) add('gather', gather ? 'on' : 'off');
    // Likewise Grid, which this browser may not keep
    const layout = $('layoutSeg').dataset.layout;
    if (layout === 'tags' || kept.some((p) => p.layout === 'tags')) add('layout', layout);
    if (!$('tree').hidden) add('tree', 'open');
    return [...out, ...pinSettings()].join('&');
  }

  /**
   * The pins (WEB-52) as address settings.
   * @returns {string[]} eg ['pin=Animal/Dog', 'pin=Meme']
   */
  function pinSettings() {
    return pins.map((t) => 'pin=' + urlEncode(t));
  }

  /**
   * The By Tag section a position in the view is in.
   * @param {number} i - Position in the view
   * @returns {?{label: string, n: number, none: boolean}} null in the grid layout
   */
  function sectionAt(i) {
    let at = null;
    for (const [start, sec] of sections) {
      if (start > i) break;
      at = sec;
    }
    return at;
  }

  /**
   * The settings that take a bookmark to one file (WEB-45): its ID; in
   * By Tag, the section clicked, if the file has more than one; and
   * whether it was in the full window view.
   * @param {Img} im
   * @param {number} i - Its position in the view
   * @param {boolean} full - Whether it is in the full window view
   * @returns {string} eg 'file=ab12...&section=Animal/Dog&full=on'
   */
  function fileSettings(im, i, full) {
    const out = ['file=' + urlEncode(im.hash)];
    const sec = sectionAt(i);
    if (sec && !sec.none && im.tags.length > 1) out.push('section=' + urlEncode(sec.label));
    if (full) out.push('full=on');
    return out.join('&');
  }

  /**
   * Put the current settings in the page's address, without reloading it,
   * for the user to copy or bookmark.
   * @param {string} [more=''] - Settings to add, eg from fileSettings
   * @returns {void}
   */
  function writeUrl(more = '') {
    syncPins();
    setUrl([settingsHash(), more].filter(Boolean).join('&'));
    toast('URL updated, copy or bookmark');
  }

  /**
   * Replace the page's address fragment, adding nothing to the browser's
   * history.
   * @param {string} hash - Without its '#'
   * @returns {void}
   */
  function setUrl(hash) {
    urlSeen = hash;
    try {
      history.replaceState(history.state, '', location.href.replace(/#.*$/, '') + (hash ? '#' + hash : ''));
    } catch (e) {
      // Some browsers refuse replaceState for file:// pages
      location.replace('#' + hash);
    }
  }

  /**
   * Split one setting of an address fragment into its name and value.
   * @param {string} part - eg 'tag=%3DAnimal'
   * @returns {?{key: string, value: string}} The name lowercased, eg
   *     {key: 'tag', value: '=Animal'}; null if its % encoding is bad
   */
  function urlSetting(part) {
    const dec = (s) => decodeURIComponent(s.replace(/\+/g, ' ')).trim();
    const eq = part.indexOf('=');
    try {
      return eq < 0 ? { key: dec(part).toLowerCase(), value: '' }
        : { key: dec(part.slice(0, eq)).toLowerCase(), value: dec(part.slice(eq + 1)) };
    } catch (e) {
      return null;
    }
  }

  /**
   * Read the tag of a pin= setting (WEB-52).
   * @param {string} value - As urlSetting gives it
   * @returns {{tag: string, why: string}} The tag to pin, as the library
   *     spells it; or '', and why it can't be pinned
   */
  function readPin(value) {
    const no = (why) => ({ tag: '', why });
    if (!value) return no('no tag given');
    if (isFieldTag(value)) {
      const { rule, fault } = parseRule(value);
      return fault ? no(fault) : { tag: rule, why: '' };
    }
    const levels = value.split(/[/:]/).map((l) => l.trim());
    // One the library has is taken whatever its characters, as the tag tree
    // can pin it
    const tag = tagSpelling.get(levels.join('/').toLowerCase())
      || (levels.every((l) => TAG_LEVEL_RE.test(l)) && cleanTag(value));
    if (!tag) return no('not a tag');
    if (reservedTop(tag) && !OP_TAGS[tag]) return no('a reserved tag, which can\'t be pinned');
    return { tag, why: '' };
  }

  /**
   * Whether two lists pin the same tags, in any order and case.
   * @param {string[]} a - Full paths, each once
   * @param {string[]} b - Likewise
   * @returns {boolean}
   */
  function samePins(a, b) {
    const have = new Set(a.map((t) => t.toLowerCase()));
    return a.length === b.length && b.every((t) => have.has(t.toLowerCase()));
  }

  /**
   * Keep an address that holds pins up to date with them (WEB-52), so that a
   * reload neither brings old ones back nor asks. Only its pin settings
   * change. One without pins, one not yet read (followUrl) and one whose pins
   * are being asked about are left alone.
   * @returns {void}
   */
  function keepUrlPins() {
    const hash = location.hash.replace(/^#/, '');
    if (hash !== urlSeen || pinQuestion) return;
    const parts = hash.split('&');
    const isPin = (part) => urlSetting(part)?.key === 'pin';
    const held = parts.filter(isPin).map((part) => readPin(urlSetting(part).value).tag).filter(Boolean);
    if (!held.length || samePins(held, pins)) return;
    const at = parts.findIndex(isPin);
    setUrl([...parts.slice(0, at), ...pinSettings(), ...parts.slice(at).filter((part) => !isPin(part))].join('&'));
  }

  /**
   * Take up the pins of the address just read (urlPins), for every tab. If
   * the browser has others, ask which to use. Pins another tab adds while it
   * asks are kept, whatever the answer.
   * @returns {void}
   */
  function usePins() {
    const given = urlPins;
    syncPins();
    if (!given.length || samePins(given, pins)) return;
    if (!pins.length) { changePins(given); return; }
    closeTagMenu();
    closeTreeMenu();
    closeChipMenu();
    const had = [...pins];
    const dlg = $('pinUrlDlg');
    pinQuestion = { then: null };
    dlg.returnValue = '';
    dlg.onclose = () => {
      // Closed by dropPinQuestion, and since opened for another address
      if (dlg.open) return;
      const { then } = pinQuestion;
      pinQuestion = null;
      if (dlg.returnValue === 'combine') changePins(given);
      else if (dlg.returnValue === 'bookmark') {
        const keep = new Set(given.map((t) => t.toLowerCase()));
        changePins(given, had.filter((t) => !keep.has(t.toLowerCase())));
      } else {
        // The browser's only, or Escape
        syncPins();
        keepUrlPins();
      }
      if (then) then();
    };
    dlg.showModal();
    $('pinCombine').focus();
  }

  /**
   * Close the question of which pins to use unanswered, as the address it was
   * about has changed.
   * @returns {void}
   */
  function dropPinQuestion() {
    if (!pinQuestion) return;
    pinQuestion = null;
    $('pinUrlDlg').onclose = null;
    $('pinUrlDlg').close();
  }

  /**
   * Set the filters, sort and view from an address fragment, as
   * settingsHash writes it. Settings it leaves out return to their
   * defaults. Names are any case; a tag= value may hold several tags, one
   * per line (%0A or %0D), and + is a space. A file to go to is kept in
   * urlFile, for goToFile, and pins in urlPins, for usePins. The caller
   * refilters.
   * @param {string} hash - eg location.hash, with or without its '#'
   * @returns {string[][]} [setting, why] for each setting that couldn't be used
   */
  function readUrl(hash) {
    const bad = [];
    const inc = [], exc = [];
    let texts = [];
    const set = { from: '', to: '', min: '', max: '', type: '', sort: 'date-desc', under: 'date-desc', fit: prefs.fit, gather: prefs.gather, layout: prefs.layout, tree: false };
    const go = { file: '', section: '', full: false };
    urlPins = [];
    for (const part of hash.replace(/^#/, '').split('&')) {
      if (!part) continue;
      const setting = urlSetting(part);
      if (!setting) {
        bad.push([part, 'bad % encoding']);
        continue;
      }
      const { key, value } = setting;
      const no = (why) => bad.push([part, why]);
      switch (key) {
        case 'tag':
          for (const t of value.split(/[\r\n]+/).map((x) => x.trim()).filter(Boolean)) {
            const [, prefix, rest] = /^([!=]*)(.*)$/.exec(t);
            const levels = rest.split(/[/:]/).map((l) => l.trim());
            if (!rest || levels.some((l) => !l || ![...l].every((c) => c === '*' || TAG_LEVEL_RE.test(c)))) {
              bad.push(['tag=' + t, 'not a tag or pattern']);
              continue;
            }
            const path = levels.join('/').toLowerCase();
            const term = (prefix.includes('=') ? '=' : '') + path;
            const list = prefix.includes('!') ? exc : inc;
            // A later filter for the same tag replaces an earlier one, as in the filter box
            for (const l of [inc, exc]) {
              const i = l.findIndex((x) => termParts(x).path === path);
              if (i >= 0) l.splice(i, 1);
            }
            list.push(term);
          }
          if (!value) no('no tag given');
          break;
        case 'text': {
          // Named as text, so unlike in the filter box a leading '=' is text
          const filter = parseText(value);
          if (filter.text) texts = withText(texts, filter);
          else no('no text given');
          break;
        }
        case 'from': case 'to':
          if (isDay(value)) set[key] = value;
          else no('not a date, as YYYY-MM-DD');
          break;
        case 'min': case 'max':
          if (parseSize(value) !== null) set[key] = value;
          else no('not a file size, eg 200kb or 1.5mb');
          break;
        case 'type':
          if ([...$('typeSel').options].some((o) => o.value && o.value === value.toLowerCase())) set.type = value.toLowerCase();
          else no('no files of this type');
          break;
        case 'sort': {
          const usable = Object.keys(SORT_NAMES).filter(canSort);
          const named = (name) => usable.find((k) => SORT_NAMES[k] === name);
          const [first, ...rest] = value.toLowerCase().split(',').map((x) => x.trim());
          const sort = named(first), under = rest.length ? named(rest[0]) : 'date-desc';
          if (first === 'album' && !sort) no('no audio files to sort by album');
          else if (first === 'similar' && !sort) no('no pairs of similar images recorded to sort by');
          else if (isLaidOver(sort) && (!under || isLaidOver(under) || rest.length > 1)) {
            no(`${first} may be followed by one of ` + usable.filter((k) => !isLaidOver(k)).map((k) => SORT_NAMES[k]).join(', '));
          } else if (!sort || (!isLaidOver(sort) && rest.length)) {
            no('sort is one of ' + usable.map((k) => SORT_NAMES[k]).join(', '));
          } else { set.sort = sort; set.under = under; }
          break;
        }
        case 'tiles':
          if (/^(fit|fill)$/i.test(value)) set.fit = value.toLowerCase();
          else no('tiles is fit or fill');
          break;
        case 'gather':
          if (/^(on|yes|1|)$/i.test(value)) set.gather = true;
          else if (/^(off|no|0)$/i.test(value)) set.gather = false;
          else no('gather is on or off');
          break;
        case 'layout':
          if (/^(grid|tags)$/i.test(value)) set.layout = value.toLowerCase();
          else no('layout is grid or tags');
          break;
        case 'tree':
          if (/^(open|on|yes|1|)$/i.test(value)) set.tree = true;
          else if (/^(closed?|off|no|0)$/i.test(value)) set.tree = false;
          else no('tree is open or closed');
          break;
        case 'pin': {
          const { tag, why } = readPin(value);
          if (!tag) no(why);
          else if (!urlPins.some((t) => t.toLowerCase() === tag.toLowerCase())) urlPins.push(tag);
          break;
        }
        case 'file':
          if (value) go.file = value.toLowerCase();
          else no('no file given');
          break;
        case 'section':
          if (value) go.section = value;
          else no('no tag given');
          break;
        case 'full':
          if (/^(on|yes|1|)$/i.test(value)) go.full = true;
          else if (!/^(off|no|0)$/i.test(value)) no('full is on or off');
          break;
        default:
          no('unknown setting');
      }
    }
    if (!go.file && (go.section || go.full)) bad.push([go.section ? 'section=' + go.section : 'full=on', 'needs a file']);
    urlFile = go.file ? go : null;
    state.include = inc;
    state.exclude = exc;
    state.texts = texts;
    $('dateFrom').value = set.from;
    $('dateTo').value = set.to;
    addingTo = false;
    $('sizeMin').value = set.min;
    $('sizeMax').value = set.max;
    $('typeSel').value = set.type;
    $('sortSel').value = set.sort;
    state.sortUnder = set.under;
    if (set.sort === 'random' || set.under === 'random') shuffle();
    syncFilterInputs();
    setFit(set.fit);
    setGather(set.gather);
    setLayout(set.layout);
    setTree(set.tree);
    return bad;
  }

  /**
   * Apply the page's address, eg one edited by the user, unless it is the
   * one last written or read. Leaves the full window view first, as its
   * images may be filtered out.
   * @returns {void}
   */
  function followUrl() {
    const hash = location.hash.replace(/^#/, '');
    if (hash === urlSeen) return;
    urlSeen = hash;
    dropPinQuestion();
    if (!$('lightbox').hidden) closeLightbox();
    const bad = readUrl(hash);
    applyFilters();
    usePins();
    goToFile(bad);
    showUrlNote(bad);
  }

  /**
   * Go to the file the address names, if any (WEB-45): open it in the
   * full window view, or scroll its tile to the middle of the grid and
   * ring it. Only the tiles up to it are drawn, and the jump passes none
   * of them on screen, so their images aren't loaded. The ring waits for the
   * question of which pins to use, which would cover it.
   * @param {string[][]} bad - Settings that couldn't be used, to add to
   * @returns {void}
   */
  function goToFile(bad) {
    const go = urlFile;
    urlFile = null;
    if (!go) return;
    const want = go.section.toLowerCase();
    let i = -1;
    for (let k = 0; k < view.length; k++) {
      if (view[k].hash.toLowerCase() !== go.file) continue;
      if (i < 0) i = k;
      if (!want || sectionAt(k)?.label.toLowerCase() === want) { i = k; break; }
    }
    if (i < 0) { bad.push(['file=' + go.file, 'not among the files shown']); return; }
    if (go.full) { openLightbox(i); return; }
    const tile = tileAt(i);
    centreTile(tile);
    if (!pinQuestion) { pulseTile(tile); return; }
    const im = view[i];
    pinQuestion.then = () => {
      // Another tab's changes may have redrawn the grid meanwhile
      if (view[i] === im) pulseTile(tileAt(i));
    };
  }

  /**
   * List the address's settings that couldn't be used, in a note that a
   * click closes; or hide the note if there are none.
   * @param {string[][]} bad - [setting, why] pairs, from readUrl
   * @returns {void}
   */
  function showUrlNote(bad) {
    $('urlNoteBody').replaceChildren(...bad.map(([part, why]) => {
      const tr = document.createElement('tr');
      const th = document.createElement('th');
      const td = document.createElement('td');
      th.textContent = part;
      td.textContent = why;
      tr.append(th, td);
      return tr;
    }));
    $('urlNote').hidden = !bad.length;
  }

  // ---------------------------------------------------------- appearance

  /**
   * The display settings saved in this browser, by any tab.
   * @returns {Object} As prefs; empty if none are saved, or can be read
   */
  function readPrefs() {
    try { return { ...JSON.parse(localStorage.getItem(PREFS_KEY)) }; } catch (e) { return {}; /* private mode */ }
  }

  /**
   * Change one display setting in this tab, and save it for every library in
   * this browser. Only that one is saved, over the rest as other tabs have
   * left them (WEB-48). Those this tab doesn't take up until reloaded, so
   * that tabs can be laid out differently.
   * @param {string} key - The setting, as named in prefs
   * @param {*} [value] - undefined returns it to its default
   * @returns {void}
   */
  function savePref(key, value) {
    prefs[key] = value;
    // JSON leaves out a setting that is undefined
    try { localStorage.setItem(PREFS_KEY, JSON.stringify({ ...readPrefs(), [key]: value })); } catch (e) { /* private mode */ }
  }

  /**
   * Apply the theme in prefs: System follows the browser's preference,
   * Dark and Light override it. Updates the theme button to match.
   * @returns {void}
   */
  function applyTheme() {
    const theme = THEMES[prefs.theme] ? prefs.theme : 'auto';
    if (theme === 'auto') delete document.documentElement.dataset.theme;
    else document.documentElement.dataset.theme = theme;
    $('themeBtn').dataset.tip = 'Theme: ' + THEMES[theme].name;
    $('themeBtn').querySelector('use').setAttribute('href', '#' + THEMES[theme].icon);
  }

  /**
   * Show grid tiles with the whole image fitted in, or filling the tile.
   * Doesn't save the choice: the caller does, if it was the user's.
   * @param {string} [fit] - 'fill', else fit
   * @returns {void}
   */
  function setFit(fit) {
    for (const b of $('fitSeg').children) b.setAttribute('aria-pressed', b.dataset.fit === (fit === 'fill' ? 'fill' : 'fit'));
    document.body.classList.toggle('fill', fit === 'fill');
  }

  /**
   * Lay images out in one grid, or By Tag, under each of their tags. Marks
   * the choice on its buttons; the caller saves it, if it was the user's,
   * and refilters.
   * @param {string} [layout] - 'tags', else grid
   * @returns {void}
   */
  function setLayout(layout) {
    const name = layout === 'tags' ? 'tags' : 'grid';
    $('layoutSeg').dataset.layout = name;
    for (const b of $('layoutSeg').children) b.setAttribute('aria-pressed', b.dataset.layout === name);
  }

  /**
   * Show or hide the tag tree.
   * @param {boolean} open
   * @returns {void}
   */
  function setTree(open) {
    $('tree').hidden = !open;
    $('treeBtn').setAttribute('aria-expanded', open);
  }

  /**
   * Text color for a background, dark or white, whichever reads better.
   * @param {string} hex - Background, as #rrggbb
   * @returns {string} A #rrggbb color
   */
  function inkFor(hex) {
    const [r, g, b] = [1, 3, 5].map((i) => parseInt(hex.slice(i, i + 2), 16) / 255);
    return 0.2126 * r + 0.7152 * g + 0.0722 * b > 0.55 ? '#0b1220' : '#ffffff';
  }

  /**
   * Color the page and its browser tab icon with the library's WEBACCENT.
   * A named color has its own shade for each theme; a hex color is used as
   * given in the dark theme, and darkened for the light one.
   * @param {string} [accent] - A name from ACCENTS, or #rrggbb; blue if unknown
   * @returns {void}
   */
  function applyAccent(accent) {
    let shades = ACCENTS[accent] || ACCENTS.blue;
    if (/^#[0-9a-f]{6}$/.test(accent || '')) {
      const dark = [1, 3, 5].map((i) => Math.round(parseInt(accent.slice(i, i + 2), 16) * 0.72)
        .toString(16).padStart(2, '0'));
      shades = [accent, '#' + dark.join('')];
    }
    const root = document.documentElement.style;
    root.setProperty('--accD', shades[0]);
    root.setProperty('--accL', shades[1]);
    root.setProperty('--accInkD', inkFor(shades[0]));
    root.setProperty('--accInkL', inkFor(shades[1]));
    // The toolbar's logo, drawn on the accent
    const svg = '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24">' +
      `<rect width="24" height="24" rx="6" fill="${shades[0]}"/>` +
      `<g transform="translate(3 3) scale(.75)" fill="none" stroke="${inkFor(shades[0])}" ` +
      'stroke-width="2.4" stroke-linecap="round" stroke-linejoin="round">' +
      $('i-logo').innerHTML + '</g></svg>';
    $('favicon').href = 'data:image/svg+xml,' + encodeURIComponent(svg);
  }

  /**
   * Show a short message at the bottom center of the window. Over the full
   * window view it sits just above the info line, which can wrap.
   * @param {string} text
   * @param {number} [ms=2600] - How long to show it
   * @param {?{label: string, run: function(): void}} [action] - A button
   *     to show after the text, eg Undo; clicking it hides the toast
   * @returns {void}
   */
  function toast(text, ms = 2600, action = null) {
    const t = $('toast');
    const cap = $('lbCaption');
    const above = !$('lightbox').hidden && cap.offsetHeight ? cap.offsetHeight + 12 : 0;
    t.style.bottom = above ? above + 'px' : '';
    t.textContent = text;
    t.classList.toggle('act', !!action);
    if (action) {
      const b = document.createElement('button');
      b.type = 'button';
      b.textContent = action.label;
      b.addEventListener('click', () => { t.hidden = true; action.run(); });
      t.append(b);
    }
    t.hidden = false;
    clearTimeout(toast.timer);
    toast.timer = setTimeout(() => { t.hidden = true; }, ms);
  }

  /** The toolbar's helps, the filter box's and the selection bar's. Each has a button, its id + 'Btn'. */
  const BAR_HELPS = ['filterHelp', 'selHelp'];

  /**
   * Show one of the toolbar's helps, closing the other, or close both.
   * @param {?string} id - One of BAR_HELPS, or null to close
   * @returns {void}
   */
  function showBarHelp(id) {
    for (const help of BAR_HELPS) {
      $(help).hidden = help !== id;
      $(help + 'Btn').setAttribute('aria-expanded', help === id);
    }
  }

  /**
   * Show one of the toolbar's helps, or close it if it is open.
   * @param {string} id - One of BAR_HELPS
   * @returns {void}
   */
  function toggleBarHelp(id) {
    showBarHelp($(id).hidden ? id : null);
  }

  /**
   * Connect the controls, and handle the keyboard.
   * @returns {void}
   */
  function wire() {
    wireHoverTips();
    attachComplete($('filterInput'), {
      onPick: addFilter,
      onText: addText,
      allowNew: false,
      filter: true,
      onBackspace: () => {
        (state.texts.length ? state.texts : state.exclude.length ? state.exclude : state.include).pop();
        applyFilters();
      },
    });
    attachComplete($('tagInput'), {
      onPick: (tag) => { if (!editTags.includes(tag)) editTags.push(tag); renderEditChips(); },
      onTitle: (name) => { editTitle = name; renderEditChips(); },
      allowNew: true,
      fields: () => [...selected],
      extra: Object.entries(OP_TAGS).map(([t, v]) => ({ label: t, target: t, note: v.note, op: true, count: 0 })),
    });
    // The menu bar (WEB-43). Open in new tab is a link, so the browser
    // decides where its tab opens, and leaves the menu open
    $('tmOpen').addEventListener('click', () => closeGearMenu());
    $('tmSelect').addEventListener('click', () => { closeGearMenu(); menuToggleSelect(); });
    $('tmBookmark').addEventListener('click', () => {
      closeGearMenu();
      if (menuImage) writeUrl(fileSettings(menuImage, menuIndex, !$('lightbox').hidden));
    });
    $('tmGear').addEventListener('click', () => {
      if ($('tmGearMenu').hidden) openGearMenu(); else closeGearMenu(true);
    });
    $('tmGearMenu').addEventListener('keydown', (e) => {
      if (e.key !== 'ArrowDown' && e.key !== 'ArrowUp') return;
      e.preventDefault();
      const items = [...$('tmGearMenu').querySelectorAll('button.e')];
      const k = items.indexOf(document.activeElement);
      const step = e.key === 'ArrowDown' ? 1 : -1;
      items[(k + step + items.length) % items.length].focus();
    });
    // A press elsewhere in the tag menu closes the gear menu
    $('tagMenu').addEventListener('pointerdown', (e) => {
      if (!e.target.closest('#tmGearMenu, #tmGear')) closeGearMenu();
    });
    $('pinPane').addEventListener('pointerdown', () => closeGearMenu());
    wireMenuDrag();
    $('pinClear').addEventListener('click', askClearPins);
    $('pinCancel').addEventListener('click', () => $('pinDlg').close());
    $('pinKidsCancel').addEventListener('click', () => $('pinKidsDlg').close());
    // Right-click on a tag's chip, or a recent tag: the chip menu (WEB-52)
    for (const [id, css, hashes] of [
      ['filterChips', '.chip', () => null], ['tagChips', '.chip', () => null],
      ['pinChips', 'button', () => menuHashes], ['tmRecent', 'button', () => menuHashes],
    ]) $(id).addEventListener('contextmenu', (e) => openChipMenu(e, e.target.closest(css), hashes()));
    $('lbCaption').addEventListener('contextmenu', (e) => {
      const el = e.target.closest('.lbtag');
      const im = view[lbIndex];
      openChipMenu(e, el, im && [im.hash]);
      // Last, as it redraws the chip
      if (chipMenu && slideTimer) { stopSlideshow(); showLightbox(); }
    });
    $('chipChange').addEventListener('click', () => {
      const { tag, on, hashes } = chipMenu;
      closeChipMenu();
      toggleAny(tag, on, hashes);
    });
    $('chipPin').addEventListener('click', () => {
      const { tag, pinned } = chipMenu;
      closeChipMenu();
      setPinned(tag, !pinned);
    });
    $('chipMenu').addEventListener('keydown', (e) => {
      if (e.key !== 'ArrowDown' && e.key !== 'ArrowUp') return;
      e.preventDefault();
      // Two entries at most, so both keys move to the other
      const to = document.activeElement === $('chipPin') && chipMenu.hashes ? 'chipChange' : 'chipPin';
      $(to).focus();
    });
    window.addEventListener('resize', closeChipMenu);
    // A recent tag cut short is shown whole on hover, as a cut tree row is
    $('tmRecent').addEventListener('pointerover', (e) => {
      if (e.pointerType === 'mouse') popRecentTag(e.target.closest('#tmRecent button'));
    });
    $('tmRecent').addEventListener('pointerleave', () => popRecentTag(null));
    $('tagMenu').addEventListener('scroll', () => popRecentTag(null));
    // Before attachComplete's own listener: the check's message can move the
    // menu, and the list is placed by where the box is then
    $('trInput').addEventListener('input', () => {
      treeTyped = $('trInput').value;
      followChildName();
      showTreeCheck();
    });
    attachComplete($('trInput'), {
      onPick: (t) => submitTree(t),
      allowNew: true,
      get newFirst() { return treeOp === 'TAGRENAME'; },
      off: () => treeEntry?.kind === 'see',
      above: () => !$('trChildRow').hidden,
    });
    const childInfo = $('trChildInfo');
    childInfo.setAttribute('aria-label', TREE_INFO.LINK_CHILD);
    childInfo.addEventListener('mouseenter', () => showTreeTip(childInfo, TREE_INFO.LINK_CHILD));
    childInfo.addEventListener('focus', () => showTreeTip(childInfo, TREE_INFO.LINK_CHILD));
    childInfo.addEventListener('mouseleave', hideTreeTip);
    childInfo.addEventListener('blur', hideTreeTip);
    $('trChild').addEventListener('change', () => {
      $('trChildBox').hidden = !$('trChild').checked;
      followChildName();
      showTreeCheck();
      placeTreeMenu();
    });
    // Typed in, the Link Name no longer follows the target, unless emptied
    $('trName').addEventListener('input', () => {
      treeNameTyped = $('trName').value.trim() !== '';
      showTreeCheck();
    });
    $('trName').addEventListener('keydown', (e) => {
      if (e.key !== 'Enter') return;
      e.preventDefault();
      submitChild();
    });
    $('trDone').addEventListener('click', submitChild);
    // Enter with no list open takes the text; with one, attachComplete
    // takes the tag marked, and has prevented this
    $('trInput').addEventListener('keydown', (e) => {
      if (e.key !== 'Enter' || e.defaultPrevented) return;
      e.preventDefault();
      submitTree();
    });
    for (const [id, label, tip, act] of [['tmKeep', 'Keep this duplicate version', keepTip, menuKeep],
      ['tmNotDupes', 'Not duplicates', notDupesTip, menuNotDupes]]) {
      const info = $(id + 'Info');
      info.setAttribute('aria-label', `What ${label} does`);
      for (const ev of ['mouseenter', 'focus']) {
        info.addEventListener(ev, () => { if (menuImage) showTreeTip(info, tip(menuImage), $('tagMenu')); });
      }
      for (const ev of ['mouseleave', 'blur']) info.addEventListener(ev, hideTreeTip);
      $(id + 'Btn').addEventListener('click', act);
    }
    $('nameCancel').addEventListener('click', () => $('nameDlg').close());
    guardNameBox($('tmName'));
    $('tmName').addEventListener('keydown', (e) => {
      if (e.key !== 'Enter') return;
      e.preventDefault();
      if (menuImage && queueMenuName()) closeTagMenu(false);
    });
    refreshMenuComplete = attachComplete($('tmInput'), {
      onPick: menuPick,
      allowNew: true,
      fields: () => menuHashes,
      // SILMAKEGIF only where the menu targets an image (WEB-27)
      extra: () => Object.entries(OP_TAGS)
        .filter(([, v]) => v.op !== 'MAKEGIF' || gifHashes(v.op, menuHashes)?.hashes.length !== 0)
        .map(([t, v]) => ({ label: t, target: t, note: v.note, op: true, count: 0 })),
    });
    $('filterBox').addEventListener('click', () => $('filterInput').focus());
    $('eraseBtn').addEventListener('click', () => {
      state.include = []; state.exclude = []; state.texts = [];
      applyFilters();
    });
    setGather(prefs.gather);
    $('gatherBtn').addEventListener('click', () => {
      setGather(!gather);
      savePref('gather', gather);
    });
    $('tagBox').addEventListener('click', () => $('tagInput').focus());

    wireDates();
    for (const id of ['typeSel', 'sizeMin', 'sizeMax']) $(id).addEventListener('change', readFilterInputs);
    // A select sends no event when its current choice is picked again, so
    // Shuffle is there for a new order while Random stays chosen
    $('sortSel').addEventListener('change', () => {
      if ($('sortSel').value === 'random') shuffle();
      // Album and Similar are laid over the sort they replace, keeping a
      // shuffle as it is, but not over each other
      if (isLaidOver($('sortSel').value) && !isLaidOver(state.sort)) state.sortUnder = state.sort;
      readFilterInputs();
    });
    $('shuffleBtn').addEventListener('click', () => { shuffle(); applyFilters(); });

    setFit(prefs.fit);
    $('fitSeg').addEventListener('click', (e) => {
      const b = e.target.closest('button');
      if (!b) return;
      setFit(b.dataset.fit);
      savePref('fit', b.dataset.fit);
    });
    setLayout(prefs.layout);
    $('layoutSeg').addEventListener('click', (e) => {
      const b = e.target.closest('button');
      if (!b) return;
      setLayout(b.dataset.layout);
      savePref('layout', b.dataset.layout);
      applyFilters();
    });
    $('themeBtn').addEventListener('click', () => {
      const names = Object.keys(THEMES);
      savePref('theme', names[(names.indexOf(prefs.theme || 'auto') + 1) % names.length]);
      applyTheme();
    });
    // The filter popover closes on Escape (in the page's key handler, as
    // focus is often outside it), or a click outside it
    const setPop = (open) => {
      $('filterPop').hidden = !open;
      if (!open) closeCalendar();
      $('filterBtn').setAttribute('aria-expanded', open);
      placePop();
    };
    // Under its button, as far as the toolbar's edges allow
    const placePop = () => {
      const bar = $('bar').getBoundingClientRect();
      const under = Math.max(8, bar.right - $('filterBtn').getBoundingClientRect().right - 40);
      $('filterPop').style.right = Math.max(0, Math.min(under, $('bar').clientWidth - $('filterPop').offsetWidth)) + 'px';
    };
    window.addEventListener('resize', placePop);
    $('filterBtn').addEventListener('click', () => setPop($('filterPop').hidden));
    document.addEventListener('pointerdown', (e) => {
      if (!$('filterPop').hidden && !$('filterPop').contains(e.target) && !$('filterBtn').contains(e.target)) setPop(false);
    });
    // Each help closes from its button or Escape (the filter box's from ?
    // too), or a click outside it. The filter box's button is inside the
    // box, which would take the click to focus its input
    for (const id of BAR_HELPS) {
      $(id + 'Btn').addEventListener('click', (e) => {
        e.stopPropagation();
        toggleBarHelp(id);
      });
      document.addEventListener('pointerdown', (e) => {
        if (!$(id).hidden && !$(id).contains(e.target) && !$(id + 'Btn').contains(e.target)) showBarHelp(null);
      });
    }
    // What scrolls under the toolbar starts below it, however tall it grows
    new ResizeObserver(() => {
      document.documentElement.style.setProperty('--barH', $('bar').offsetHeight + 'px');
      barResizedAt = performance.now();
    }).observe($('bar'));
    $('resetBtn').addEventListener('click', () => {
      for (const id of ['dateFrom', 'dateTo', 'sizeMin', 'sizeMax', 'typeSel']) $(id).value = '';
      $('sortSel').value = state.sortUnder = 'date-desc';
      addingTo = false;
      state.include = []; state.exclude = []; state.texts = [];
      readFilterInputs();
    });
    fillTypes();
    // Removed, not hidden, as some browsers show hidden options
    for (const o of [...$('sortSel').options]) if (!canSort(o.value)) o.remove();
    wirePlayer();

    $('treeBtn').addEventListener('click', () => setTree($('tree').hidden));
    $('selectBtn').addEventListener('click', () => { selecting = !selecting; updateSelBar(); });
    $('selAllBtn').addEventListener('click', () => { matched.forEach((im) => selected.add(im.hash)); refreshTiles(); });
    $('selNoneBtn').addEventListener('click', () => {
      selected.clear();
      selecting = false;
      hadSelection = false;
      showOnlySelected(false);
      refreshTiles();
    });
    $('onlySelBtn').addEventListener('click', () => showOnlySelected(!state.onlySelected));
    $('expandBtn').addEventListener('click', () => setTreeOpen(true));
    $('collapseBtn').addEventListener('click', () => setTreeOpen(false));
    $('treeFind').addEventListener('input', () => findInTree($('treeFind').value));
    // Escape clears the search, then leaves the box
    $('treeFind').addEventListener('keydown', (e) => {
      if (e.key !== 'Escape') return;
      if ($('treeFind').value) setTreeFind(''); else $('treeFind').blur();
      e.stopPropagation();
    });
    $('treeFindClear').addEventListener('click', () => { setTreeFind(''); $('treeFind').focus(); });
    $('treeHelpBtn').addEventListener('click', (e) => {
      e.stopPropagation();
      setTreeHelp($('treeHelp').hidden);
    });
    document.addEventListener('pointerdown', (e) => {
      if (!$('treeHelp').hidden && !$('treeHelp').contains(e.target) && !$('treeHelpBtn').contains(e.target)) setTreeHelp(false);
    });
    $('addTagsBtn').addEventListener('click', () => queueChange('TAG'));
    $('untagBtn').addEventListener('click', () => queueChange('UNTAG'));
    $('pendingBtn').addEventListener('click', showPending);
    $('infoBtn').addEventListener('click', showInfo);
    // From the first image shown, whatever the grid's scroll
    $('slideBtn').addEventListener('click', () => {
      const first = nextImage(0);
      if (first < 0) { toast('No images to show'); return; }
      openLightbox(first);
      toggleSlideshow();
    });
    // Inside the filter box, which would take the click to focus its input
    $('urlBtn').addEventListener('click', (e) => {
      e.stopPropagation();
      writeUrl();
    });
    $('urlNote').addEventListener('click', () => { $('urlNote').hidden = true; });
    window.addEventListener('hashchange', followUrl);

    $('grid').addEventListener('click', (e) => {
      const tile = e.target.closest('.tile');
      if (!tile) return;
      const i = Number(tile.dataset.i);
      // It plays in selection mode too
      if (e.target.closest('.playb')) { playFile(view[i]); return; }
      if (selecting || e.target.classList.contains('check') || e.ctrlKey || e.metaKey || e.shiftKey) {
        // A click that turns the mode on gets no feedback: the bar appearing
        // says enough (WEB-44)
        const was = selecting, before = selected.size;
        toggleSelect(i, e.shiftKey);
        if (was && selected.size !== before) selectFeedback(tile, selected.size > before);
      } else openLightbox(i);
    });

    // Right-click: the tag menu, for the image, or every selected image if
    // it is one of them. Shift+right-click leaves the browser's own menu
    $('grid').addEventListener('contextmenu', (e) => {
      const tile = e.target.closest('.tile');
      if (!tile || e.shiftKey) return;
      e.preventDefault();
      const im = view[Number(tile.dataset.i)];
      openTagMenu(im, Number(tile.dataset.i), selected.has(im.hash) ? [...selected] : [im.hash], e.clientX, e.clientY);
    });
    // Right-click in the tag tree: the tree menu (WEB-40), for a tag, alias
    // or SEEALSO link. Reserved tags and Shift leave the browser's own menu
    $('treeBody').addEventListener('contextmenu', (e) => {
      const b = e.target.closest('button.tn') || e.target.closest('.seearr')?.nextElementSibling;
      const entry = b && !e.shiftKey && treeEntryOf(b);
      if (!entry) return;
      e.preventDefault();
      openTreeMenu(entry, e.clientX, e.clientY);
    });
    $('tree').addEventListener('scroll', closeTreeMenu);
    // In the full window view, clicks on the tree's buttons leave the focus
    // where it is, so the view's keys still work (WEB-46); Find tag takes it
    $('tree').addEventListener('mousedown', (e) => {
      if (document.body.classList.contains('fvtree') && e.target.closest('button')) e.preventDefault();
    });
    // A cut row shown whole on hover; touch has no hover, so mouse only
    $('treeBody').addEventListener('pointerover', (e) => {
      if (e.pointerType === 'mouse') popTreeRow(e.target.closest('#treeBody li > div'));
    });
    $('treeBody').addEventListener('pointerleave', () => popTreeRow(null));
    for (const ev of ['pointerdown', 'contextmenu']) $('treeBody').addEventListener(ev, () => popTreeRow(null));
    $('tree').addEventListener('scroll', () => popTreeRow(null));
    window.addEventListener('resize', closeTreeMenu);
    // A click outside a menu closes it, without also acting on what it hit.
    // Outside the chip menu it closes that alone, whatever is open under it;
    // but a right-click goes on to what it hit, as it may open another menu
    document.addEventListener('pointerdown', (e) => {
      if (chipMenu) {
        if ($('chipMenu').contains(e.target)) return;
        closeChipMenu();
        if (e.button === 0) {
          swallowClick = true;
          e.stopPropagation();
          return;
        }
      }
      const menu = [$('tagMenu'), $('treeMenu')].find((m) => !m.hidden);
      if (!menu || [menu, $('pinPane'), $('pinDlg'), $('complete')].some((x) => x.contains(e.target))) return;
      closeTagMenu();
      closeTreeMenu();
      swallowClick = e.button === 0;
    }, true);
    document.addEventListener('click', (e) => {
      if (!swallowClick) return;
      swallowClick = false;
      e.stopPropagation();
      e.preventDefault();
    }, true);
    // Scrolling the grid closes the menu, but not a scroll the layout makes,
    // as when a first selection opens the selection bar, nor one behind
    // the full window view, which hides the grid
    document.querySelector('main').addEventListener('scroll', () => {
      if ($('lightbox').hidden && performance.now() - barResizedAt > 500) closeTagMenu();
    });
    window.addEventListener('resize', closeTagMenu);

    new IntersectionObserver((entries) => {
      if (entries[0].isIntersecting) renderMore();
    }, { root: document.querySelector('main'), rootMargin: '1500px' }).observe($('sentinel'));

    $('lbClose').addEventListener('click', closeLightbox);
    // Kept from taking the focus, so Space still works the view
    $('lbTreeBtn').addEventListener('mousedown', (e) => e.preventDefault());
    $('lbTreeBtn').addEventListener('click', toggleViewTree);
    // A click on either side moves through the images; a drag pans a zoomed
    // one, and the click that ends it is ignored
    const lbMedia = $('lbMedia');
    let drag = null;
    let dragged = false;
    lbMedia.addEventListener('pointerdown', (e) => {
      dragged = false;
      if (e.button !== 0 || !lbPlace || !(lbPlace.cropX || lbPlace.cropY)) return;
      drag = { x: e.clientX, y: e.clientY };
      lbMedia.setPointerCapture(e.pointerId);
    });
    lbMedia.addEventListener('pointermove', (e) => {
      if (!drag) return;
      const dx = e.clientX - drag.x;
      const dy = e.clientY - drag.y;
      // Small movements are a shaky click, not a drag
      if (!dragged && Math.hypot(dx, dy) < 5) return;
      dragged = true;
      lbMedia.classList.add('dragging');
      panBy(-dx, -dy);
      drag = { x: e.clientX, y: e.clientY };
    });
    const endDrag = () => { drag = null; lbMedia.classList.remove('dragging'); };
    lbMedia.addEventListener('pointerup', endDrag);
    lbMedia.addEventListener('pointercancel', endDrag);
    // With one dimension cropped, the wheel pans along it, Shift or not.
    // With both, it pans up and down, and Shift+wheel sideways
    lbMedia.addEventListener('wheel', (e) => {
      if (!lbPlace || !(lbPlace.cropX || lbPlace.cropY)) return;
      e.preventDefault();
      const unit = e.deltaMode === 1 ? 40 : e.deltaMode === 2 ? lbMedia.clientHeight : 1;
      let dx = e.deltaX * unit;
      let dy = e.deltaY * unit;
      // Some browsers turn Shift+wheel into sideways scrolling themselves
      if (e.shiftKey && !dx) { dx = dy; dy = 0; }
      if (!lbPlace.cropY) { dx += dy; dy = 0; } else if (!lbPlace.cropX) { dy += dx; dx = 0; }
      panBy(dx, dy);
    }, { passive: false });
    window.addEventListener('resize', () => { if (!$('lightbox').hidden) placeImage(); });
    // The lightbox's tag menu, from a right-click or /, pausing the slideshow
    const lightboxMenu = (x, y, toName = false) => {
      if (lbIndex < 0) return;
      if (slideTimer) { stopSlideshow(); showLightbox(); }
      openTagMenu(view[lbIndex], lbIndex, [view[lbIndex].hash], x, y, toName);
    };
    lbMedia.addEventListener('contextmenu', (e) => {
      if (e.shiftKey) return;
      e.preventDefault();
      lightboxMenu(e.clientX, e.clientY);
    });
    document.addEventListener('pointermove', (e) => { pointer = { x: e.clientX, y: e.clientY }; }, { passive: true });
    lbMedia.addEventListener('click', (e) => {
      if (e.target.tagName === 'VIDEO' || dragged) return;
      if (e.target.closest('.playb')) { playFile(view[lbIndex]); return; }
      const wasRunning = slideTimer;
      stopSlideshow();
      const r = lbMedia.getBoundingClientRect();
      lightboxStep(e.clientX - r.left < r.width / 3 ? -1 : 1);
      if (wasRunning) showLightbox();
    });

    document.addEventListener('keydown', (e) => {
      // A dialog, eg the queued changes, takes the keys while open
      if (document.querySelector('dialog[open]')) return;
      // The native player's own controls take theirs, eg Space
      if (e.target.tagName === 'AUDIO') return;
      // The chip menu is over every other, so takes the keys first
      if (chipMenu) {
        if (e.key === 'Escape') { closeChipMenu(); e.preventDefault(); }
        return;
      }
      // The tree menu takes the keys too; Escape backs out of its box, then
      // closes it
      if (!$('treeMenu').hidden) {
        if (e.key === 'Escape') { if (treeOp) backOutTreeOp(); else closeTreeMenu(); e.preventDefault(); }
        return;
      }
      // The menu takes the keys while open; its input closes the
      // autocomplete on Escape, which reaches here to close the menu
      if (!$('tagMenu').hidden) {
        if (e.key === 'Escape' && !$('tmGearMenu').hidden) { closeGearMenu(true); e.preventDefault(); }
        else if (e.key === 'Escape') { closeTagMenu(false); e.preventDefault(); }
        else if (e.key in STEP_KEYS && menuSteps(e)) { stepTagMenu(STEP_KEYS[e.key]); e.preventDefault(); }
        return;
      }
      // Typing comes first (WEB-39): the text box takes every key, and
      // handles its own Escape
      const typing = isTyping(e);
      if (!$('lightbox').hidden) {
        if (typing || e.ctrlKey || e.metaKey || e.altKey) return;
        // Claim every character key, or Firefox's find as you type takes
        // the ones the lightbox doesn't use, and X and I with them
        if (e.key.length === 1) e.preventDefault();
        if (playerKey(e)) { e.preventDefault(); return; }
        // By the character, so Shift and the keyboard's layout don't matter
        const delayKeys = { ',': -1, '<': -1, '.': 1, '>': 1 };
        if (e.key === ' ') {
          // With the player closed: an audio file plays on its own
          if (view[lbIndex].audio) playFile(view[lbIndex]);
          else toggleSlideshow();
          e.preventDefault();
        }
        else if (e.key in delayKeys) slideDelayStep(delayKeys[e.key]);
        else if (e.key in STEP_KEYS) {
          // Moving by hand returns the slideshow to manual mode first
          const wasRunning = slideTimer;
          stopSlideshow();
          lightboxStep(STEP_KEYS[e.key]);
          // lightboxStep doesn't redraw at either end; the caption still must
          if (wasRunning) showLightbox();
          e.preventDefault();
        }
        else if (e.key === 'Home') { lbIndex = 0; showLightbox(); e.preventDefault(); }
        else if (e.key === 'End') { lbIndex = view.length - 1; showLightbox(); e.preventDefault(); }
        else if (e.key === 'Escape') {
          if (!$('treeHelp').hidden) setTreeHelp(false);
          else if ($('lbHelp').hidden) closeLightbox(); else $('lbHelp').hidden = true;
        } else {
          // Shifted or not, so + and = zoom in, - and _ back
          const k = e.key.toLowerCase();
          if (k === 'x') { toggleSelect(lbIndex, false); showLightbox(); }
          else if (k === 's') toggleSlideshow();
          else if (k === 'i') infoStep();
          else if (k === 't') toggleViewTree();
          else if (k === 'h' || k === '?') $('lbHelp').hidden = !$('lbHelp').hidden;
          // At the pointer, as a right-click would be; the window's centre
          // if it hasn't moved since the page loaded
          // ' and " open it with the name box focused
          else if (k === '/' || k === "'" || k === '"') {
            lightboxMenu(pointer ? pointer.x : window.innerWidth / 2, pointer ? pointer.y : window.innerHeight / 2, k !== '/');
          }
          else if (k === '+' || k === '=') zoomStep(1);
          else if (k === '-' || k === '_') zoomStep(-1);
          else if (k === 'r') resetLightbox();
          else if (k === 'p') pixelRatioStep();
        }
        return;
      }
      // Escape in the filter or tag box closes its help as well as its list
      if (e.key === 'Escape' && BAR_HELPS.some((id) => !$(id).hidden)) { showBarHelp(null); return; }
      if (e.key === 'Escape' && !$('treeHelp').hidden) { setTreeHelp(false); $('treeHelpBtn').focus(); return; }
      // Escape closes the calendar first, then the drawer it is in
      if (e.key === 'Escape' && !$('calendar').hidden) {
        closeCalendar();
        $(calField === 'dateTo' ? 'calTo' : 'calFrom').focus();
        return;
      }
      // Escape closes the settings drawer wherever the focus is, and does
      // nothing else, so it doesn't also clear the selection
      if (e.key === 'Escape' && !$('filterPop').hidden) {
        setPop(false);
        $('filterBtn').focus();
        return;
      }
      if (typing || e.ctrlKey || e.metaKey || e.altKey) return;
      if (playerKey(e)) { e.preventDefault(); return; }
      // Space does nothing in the grid, not even scroll (WEB-39)
      if (e.key === ' ') e.preventDefault();
      else if (e.key === 's' || e.key === 'S') { $('slideBtn').click(); e.preventDefault(); }
      else if (e.key === '/') { $('filterInput').focus(); e.preventDefault(); }
      else if (e.key === '?') { toggleBarHelp('filterHelp'); e.preventDefault(); }
      else if (e.key === 'Escape' && selected.size) { selected.clear(); refreshTiles(); }
    });

    window.addEventListener('focus', refreshStamp);
    // Other tabs' queued changes (WEB-48) and pins (WEB-52): as saved, and on focus, as a
    // browser may not announce saves between file:// pages. A null key is
    // the storage being cleared
    window.addEventListener('storage', (e) => {
      if (e.key === storeKey || e.key === null) syncQueue();
      if (e.key === pinKey || e.key === null) syncPins();
    });
    window.addEventListener('focus', syncQueue);
    window.addEventListener('focus', syncPins);
    $('lostDismiss').addEventListener('click', dismissLost);
  }

  /**
   * Replace the grid with a message, and disable the controls.
   * @param {string} html - Message, with an optional empty <code> for the command
   * @param {string} [code] - Text for the <code>
   * @returns {void}
   */
  function halt(html, code) {
    const empty = $('empty');
    empty.hidden = false;
    empty.innerHTML = html;
    if (code !== undefined) empty.querySelector('code:not([class])').textContent = code;
    document.querySelectorAll('#bar button, #bar input, #bar select').forEach((el) => { el.disabled = true; });
  }

  /**
   * Start the page, or explain what stops it: data not built, or an error.
   * @returns {void}
   */
  function start() {
    prefs = readPrefs();
    applyTheme();
    applyAccent(data && data.accent);
    const errors = window.SIL_ERRORS || [];
    const rebuild = `sil LIBRARY=${shellQuote(libraryPath)} BUILDWEB`;
    if (!data) {
      if (errors.length) {
        // Browsers hide the details of errors in local files, as "Script error."
        halt('This library\'s web page data, <code class="f"></code>, could not be read. The browser says:' +
          '<br><br><code></code><br><br>Please report this. Rebuilding with <code class="rb"></code> may help.',
          errors.join('\n'));
        document.querySelector('#empty .f').textContent = 'web/imageData.js';
        document.querySelector('#empty .rb').textContent = rebuild;
      } else {
        halt('This library\'s web page data has not been built yet. Run:<br><br><code></code><br><br>then reload this page.', rebuild);
      }
      return;
    }
    try {
      run();
    } catch (e) {
      halt('The page failed to start:<br><br><code></code><br><br>Please report this message.',
        `${e.message}\n${e.stack || ''}`);
      throw e;
    }
  }

  /**
   * Load the data and connect the page.
   * @returns {void}
   */
  function run() {
    document.title = (libraryPath.split('/').pop() || 'library') + ' · WebSIL';
    $('brand').dataset.tip = document.title;
    loadData();
    buildTree();
    wire();
    loadPending();
    loadRecent();
    syncPins();
    updateSelBar();
    urlSeen = location.hash.replace(/^#/, '');
    const bad = readUrl(urlSeen);
    applyFilters();
    usePins();
    goToFile(bad);
    showUrlNote(bad);
    checkStale();
  }

  start();
}());
