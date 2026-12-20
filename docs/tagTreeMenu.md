# Tag tree context menu and TAGRENAME (working document, v2.3.0)

Working notes for v2.3.0. When the work is done, the requirements below are
folded into `docs/requirements.md` (REQ-11, WEB-21, WEB-23, new WEB-40/41),
`docs/parameters.md` and `README.md`, and this file is deleted.

Status: **tasks 1-5 done (README regroup; TAGRENAME and LINK removal in
bash; case-only TAGRENAME; tree menu UI; tree queue entries; web tests and
tree block order); next is task 6 (docs and version)**.

## Draft requirements

### TAGRENAME (REQ-11, parameters.md)

`TAGRENAME='SOURCE -> TARGET'`, alias `RENAMETAG` (Q6), carried out at its
line like `REMAP` (`_silParamScope` `action`, C M only, not in `sil.conf`).

* On a tag folder: exactly what `REMAP` does to the library now
  (`clearRemappedTag`): links to it, and to tags below it, are pointed at the
  target (`repointTagLinks`); its contents, subfolders included, move into
  `TARGET`, created if needed (merged if it exists); the source folder is
  removed; `CLEANTREE` is resynced
* Unlike `REMAP`, nothing is written to `RemappedTags.txt`, and the source
  stays usable as a tag afterwards. Meant for one-off fixes such as a
  misspelling: `TAGRENAME='Animal/Mose -> Animal/Moose'`
* Refused as `REMAP` is: target is the source or inside it, reserved tags,
  `@`/`|`. A remapped target is followed (`remapTag`), as `LINK` does
* On a `LINK` alias: the link is renamed, so `SOURCE` becomes a link at
  `TARGET`'s path, to the same tag folder. Nothing moves. Refused if `TARGET`
  already exists (as a tag, alias or see-also link) *(Q5)*
* On a `SEEALSO` link: changes its display name. The source is the link's
  path, the target the new text after the prefix:
  `TAGRENAME='Reaction/Confused/See also - Concerned -> Worried'` gives
  `Reaction/Confused/See also - Worried`. The link stays in its folder,
  pointing where it did; refused if that name is taken
  * A custom name survives its target being renamed or remapped
    (`repointTagLinks`): only a link whose name is the automatic one for its
    old target (`seeAlsoName`: last level, or whole path joined by ` - `)
    is renamed for the new target
  * Renaming it back to the automatic name makes it automatic again
* Source doesn't exist: note (`msgNote`), nothing done, not an error
* Case (user decision, 2026-12-20; replaces task 2's refusal): tags match
  case-insensitively, so the case shown is that of the folder first made
  * A TARGET that differs only in case moves nothing: each folder or alias on
    the path is given TARGET's case (`recaseTag`), links into a renamed folder
    are remade, and automatic see-also names follow. Note shown: "SIL is
    case-insensitive, so no content will be moved as a result of this rename.
    However, the displayed case for affected tags will be updated to reflect
    your new tag capitalization"
  * Any other TARGET: existing folders keep their case, missing ones are made
    in the case given (as before)
  * TARGET identical to SOURCE: "Already named", not an error
* Not in `CHECK`, `REBUILD` or the error log (as `REMAP`)

### LINK removal (REQ-11, parameters.md)

`LINK='SOURCE -> !TARGET'` removes the alias `SOURCE`, if it is a link to
`TARGET`, as `SEEALSO`'s `!` does. Nothing moves: the files were always in
`TARGET`. A parent folder left empty is pruned. Not an alias of `TARGET`:
note, nothing done. (Syntax chosen to match SEEALSO; Q9.)

### WEB-40 Tag tree context menu

* Right-clicking an entry in the tag tree (a tag, a `LINK` alias or a
  `SEEALSO` link) opens the tree menu. Shift+right-click gives the browser's
  own menu, noted at the menu's foot as for WEB-24. Reserved tags
  (`Untagged`) get no menu
* It starts with a header naming what it acts on:
  * `Tag: Animal/Mammal/Moose`
  * `Symbolic link:` then `From: Science/Meme` / `To: Meme/Science`
  * `See also: Meme/Funny` (and where it is: `In: Meme/Silly`)
* Then the operations that apply, each with an ⓘ to its left whose tooltip is
  the operation's info text:

  | Operation | Tag | Alias | See also | Queues |
  | --------- | --- | ----- | -------- | ------ |
  | MAP       | ✓   |       |          | `REMAP='SRC -> TGT'` |
  | LINK      | ✓   |       |          | `LINK='SRC -> TGT'` |
  | TAGRENAME | ✓   | ✓     | ✓        | `TAGRENAME='SRC -> TGT'` |
  | SEEALSO   | ✓   |       |          | `SEEALSO='SRC -> TGT'` |
  | Remove    |     | ✓     | ✓        | `LINK='SRC -> !TGT'`, `SEEALSO='SRC -> !TGT'` |
  | Unqueue   | ✓   | ✓     | ✓        | (takes the entry's queued change off the queue) |

  Remove queues at once, with no box. Unqueue is shown only on an entry with
  a queued tree change

* Picking an operation opens, beneath it, its info text and a tag box with
  autocomplete (WEB-28) that takes an existing tag or a new one. Enter
  queues it and closes the menu; Escape backs out. For TAGRENAME the box
  starts filled with the current path, text selected, as fixing a spelling
  is its use
* The box refuses, with a reason, what SIL would refuse: the source itself,
  for MAP and LINK a target inside the source, and reserved tags. A
  TAGRENAME that changes only the case is taken, with the case note
* Closing: as WEB-24 (Escape, outside click, scrolling the tree, resize)

Info texts (tidied from the request: typos fixed, LINK's repeated clause
merged):

* **MAP**: Move all the content currently in this tag to a different tag,
  which will be created if it does not already exist. After content is moved,
  this tag will be removed. SIL will remember this mapping, and will
  automatically map future tags against the old tag to the new one. Intended
  to harmonize similar terms, eg Mood/Joyous -> Mood/Happy
* **LINK**: Replace this tag with a symbolic link pointing to a different
  tag, which will be created if it does not already exist. All content
  currently in the tag will be moved to the new tag. The link will remain in
  the tag tree, and any future files assigned to it will instead go to the
  link's target. The link will be 'recognized' by any parent tags, so viewing
  those tags will include files within the link. Intended to allow tags to 'be
  in several places at once', eg Genre/SciFi/Star Wars -> Movie/Star Wars
* **TAGRENAME**: Rename this tag to a different one, which will be created if
  it does not already exist. After content is moved, this tag will be
  removed. Unlike MAP, TAGRENAME is not remembered for the future. Intended
  for one-off fixes, such as misspellings, eg Artist/Vincent van Go ->
  Artist/Vincent van Gogh
  * Added for an alias: This is a symbolic link; this action will rename the
    link within its parent tag. If you want to rename the target of the link,
    perform the same action on the target: SIL will refresh the links to
    follow the rename.
* **SEEALSO**: Add a symbolic link within this tag to a related tag. This link
  is for navigation purposes only, to allow jumping to a tag that is similar.
  Unlike LINK, any files within the See Also target tag will NOT be collected
  under the link's parent tag. Intended to ease navigation within related
  tags, eg Reaction/Confused -> See Also: Reaction/Concerned

### WEB-41 Queued tag tree changes (extends WEB-23, WEB-32)

* Tree operations are queue entries of their own, with no hashes: `{op,
  src, target}`, kept in queue order
* Done detection on reload, from the data: REMAP once `data.remaps` has the
  source; LINK once `data.aliases` has it; TAGRENAME once the source is gone
  from tags/aliases/see-also; SEEALSO once `data.seeAlso` has (or, for `!`,
  lacks) the link
* In the manifest they form one block after tag changes and names, before
  operations, with a comment saying what each does. After tag
  changes so that a tag queued under the old name is carried along by the
  rename; before operations so copies carry the new tags. A LINK that moves
  images still asks at the terminal (Q2); its comment says to expect it
* Order within the block (user question, 2026-12-20; built in task 5): each
  change names the tree as WebSIL showed it, so they run in an order that
  keeps those names valid (`treeOrder`):
  1. Link removals (`LINK`/`SEEALSO` with `!`), as a link names its target:
     `LINK='Funny -> !Meme'` before `TAGRENAME='Meme -> Joke'`, which would
     repoint Funny to Joke first
  2. Changes to links only: SEEALSO additions, alias and see-also renames.
     A later move carries them along (repointed or moved with the folder)
  3. Moves of tags (REMAP, LINK, a tag's TAGRENAME, case-only included). A
     move goes before one that moves its source or its target
     (`treeMoves`): `Animal/Dgo -> Animal/Dog` before `Animal -> Fauna`
     (else Animal/Dgo is gone), and `A -> B` before `B -> C` (C then gets
     A's files too, as tag changes are carried by a rename)
  Otherwise, and in a loop (`A -> B`, `B -> A`), queue order
* Done detection follows the order: a change that a later move in the
  block carried along is done once that move is (`treeChangesDone`), eg a
  SEEALSO added in Animal/Dog, then Animal/Dog renamed
* The badge counts each tree change as one
* The tree marks an entry with a queued change (queued color, the operation
  as a tooltip), and its menu offers to unqueue it

### README Parameters section

* New `General file recovery` (wording: "files", not "images"): `TOR`/`USETOR`,
  `HEADLESS`, `REFETCH`, `REMOVE`, `COPY`/`CP`/`SILCOPY`, `MOVE`/`MV`/`SILMOVE`,
  `STOPCOPY`, `STOPMOVE`. `REFETCHPSNR` stays in Image recovery, with
  `KEEPLARGER`
* `THRESHOLD` moves to `Image and video management`
* New `Audio recovery`: `ALBUMFOLDER`/`CDFOLDER`, `ALBUMART`/`COVERART`
* New `Image export`: `MAKEGIF` (+3 aliases), `GIFFOLDER`. It will become
  `File export` later, so audio comes before it
* Order: Core library management, Tag management, General file recovery,
  Image recovery, Audio recovery, Image export, Image and video management,
  WebSIL configuration and building
* `TAGRENAME`, `RENAMETAG` added to `Tag management` (in task 2, with the
  code, so the README never lists a parameter SIL lacks)

## Tasks

Each task ends with the checkpoint (notes here, commit, /clear prompt).

1. **Done.** **README regroup** (docs only). Check `test/help.bats` still passes (it
   reads the README table). CHANGELOG entry under Changed
2. **Done.** **TAGRENAME in bash**: `renameTag` in `src/tags.sh` (reusing
   `clearRemappedTag`'s body, split so REMAP and TAGRENAME share it; the alias
   and see-also cases), wired in `sil.sh` and `src/manifest.sh` next to
   REMAP; `src/params.sh` (with alias `RENAMETAG`), `src/help.sh`, README
   row, `docs/parameters.md`.
   `templates/sil.conf` skips it (action scope). Custom see-also names kept
   by `repointTagLinks`. `LINK='SRC -> !TGT'` removal in `linkTag`. Tests in `test/tags.bats`
   and `test/manifest.bats` with spaces in every name; `make test`,
   `make test-spaces`, `make lint`, `make trace`
   * As built: `clearRemappedTag` now finds the entry and calls
     `mergeTagFolder` (shared with TAGRENAME); `renameTag` dispatches to
     `renameAlias` and `renameSeeAlso`; `seeAlsoAutomatic` decides whether
     `repointTagLinks` renames a see-also link; `unlinkTag` does
     `LINK='SRC -> !TGT'`. On the command line TAGRENAME runs after REMAP,
     before LINK and SEEALSO
   * Decided while building (tell the user; change if they disagree):
     a see-also rename's target may also be given with the prefix or as the
     link's whole new path (`Mood/See also - Glum`), since the WebSIL box
     starts filled with the path; another folder is refused. A case-only
     rename of a tag or alias is refused with its own message (tags match
     case-insensitively, so target = source); a see-also link's case can be
     changed. *Superseded*: the user wants case-only renames done (see Case
     under TAGRENAME above), built at the start of task 3: `recaseTag` and
     `recaseEntry` in `src/tags.sh`; `repointTagLinks` split into
     `tagLinksInto` (list) and `repointLink` (remake one), as a recase lists
     the links before the rename and remakes them after. It renames through
     a temporary name, for filesystems that ignore case. Tests in
     `test/tags.bats`; parameters.md, README row, CHANGELOG updated
3. **Done.** **Tree menu UI**: markup in `WebSIL.html`, `openTreeMenu` and friends in
   `websil.js` (`contextmenu` on `#treeBody`, entries found by `button.tn`
   with `data-tag`/`data-see`; `buildTree` gains the alias/see data it needs
   on each button), CSS. Reuse `attachComplete`. No queueing yet: the ops box
   toasts what it would queue
   * As built: `#treeMenu` (`#trHead`, `#trOps`, `#trBox` with `#trInfo`,
     `#trInput`, `#trMsg`, `#trFoot`); `treeEntryOf` reads `data-path`,
     `data-alias`, and for see-also `data-link`/`data-target`/`data-in`;
     `treeOps`, `openTreeMenu`, `pickTreeOp`, `backOutTreeOp`,
     `closeTreeMenu`; `treeCheck` (and `seeRenameCheck`) mirror SIL's
     refusals; `treeLine` gives the manifest line (MAP as `REMAP=`);
     `submitTree` toasts `Would queue: ...`, and Remove toasts at once. Task 4
     replaces those two toasts (marked "Queued in task 4") with queueing.
     Constants `RESERVED_TAGS`, `TREE_INFO`, `CASE_NOTE`. ⓘ tooltips use
     `#tooltip.wide` beside the menu (`showTreeTip`)
   * Decided while building (tell the user; change if they disagree):
     `cleanTag(text, keepCase)` and a pick from the list that matches the
     text in all but case keep the case typed, for case-only renames.
     TAGRENAME's list offers the new name first (`attachComplete`
     `newFirst`). A see-also rename box has no autocomplete (`off`), as its
     name is not a tag. Info texts written for see-also TAGRENAME and both
     Removes (not in the request). Clicking an operation again backs out, as
     Escape does. Op labels are the parameter names; Remove is "Remove link"
     or "Remove see also"
   * Unqueue was added in task 4
4. **Done.** **Tree queue entries**: queue, `savePending`/`loadPending` done detection,
   `manifestText` block, badge, tree marks, unqueue
   * As built: entries are `{op, src, target, kind}` (`TreeChange`), `op`
     one of `TREE_OPS` (REMAP, LINK, TAGRENAME, SEEALSO), so none clashes
     with the image `REMOVE`; a removal is LINK or SEEALSO with a `!`
     target, a see-also rename's target the name after the prefix. `kind`
     (tag/alias/see) is kept for the marks and comments. `treeChange`
     makes one, `treeLine` its line, `treeChangeIs`/`treeChangesFor` find an
     entry's changes, `queueTree`, `unqueueTree`, `treeChangeDone`,
     `treeComment`, `renderTreeQueued` (called by `savePending`; class
     `queued`, `--pending` color, dotted underline, `title` listing the
     lines). `hasWork` replaces the `p.hashes.length` filters. `loadPending`
     keeps undone tree changes after the rest, in their order. Unqueue is
     the last op, shown only when the entry has a change (`TREE_INFO.UNQUEUE`).
     The empty-queue text mentions the tree. CHANGELOG entry under Added
   * Done detection as WEB-41; TAGRENAME's "source gone" counts paths below
     it (a tree node with no tag of its own, eg `Animal`, is still there
     while `Animal/Dog` is); a case-only rename is done once a path is
     spelled as the target (a see-also rename's target made into the full
     link path first)
   * Decided while building (tell the user; change if they disagree): a
     new change replaces one of the same op queued for the same entry (the
     latest is meant), except SEEALSO adds to different tags, which are all
     kept. Different ops on one entry are all kept, in queue order. Unqueue
     takes off all of an entry's changes
   * Checked by hand (throwaway test, then deleted): queue, marks, Unqueue,
     badge, manifest block and comments, done detection for each op incl.
     case-only; a WebSIL manifest of TAGRENAME, SEEALSO, case-only
     TAGRENAME and LINK removal run by `sil ... BUILDWEB` (quotes are
     stripped by `setParamToken`). Seen then: a case-only rename recases
     every tag on the path (`Animal/Dog -> animal/DOG` gives `animal`),
     as the Case rule says; and a queued Remove of an alias whose target is
     renamed earlier in the same manifest gets "No alias to remove", as the
     alias then points to the new name. Not handled; for the user to decide
   * `make webtest`: 348 passed
5. **Done.** **Web tests** in `test/web/` (new `test_treemenu.py`): menu per entry
   kind, header text, ops shown, info tooltips, refusals, manifest lines,
   done detection after a rebuild; `make webtest`, `make webcoverage`
   * As built: 36 tests, `req("WEB-40")` for the module, `WEB-41` on the
     queue ones. Helpers `tree_button`, `open_tree_menu`, `pick_op`,
     `tree_submit` (hides the list so the text typed is taken),
     `queue_tree`, `tree_queue` (from localStorage), `tree_block`, `seed`.
     Pages open with `tree=open`. A reserved tag's "no menu" is tested by
     setting an entry's `data-path` to `Untagged`, as the test tree has no
     reserved tag in it. One test runs a queued manifest through
     `sil ... BUILDWEB` on a copy of lib (`copytree(symlinks=True)`, or
     the Funny alias is copied as a folder) and checks the page sees every
     change done
   * Also built (user's question on the Funny/Meme case): the block order
     above (`treeRank`, `treeMoves`, `treeOrder`, `treeChangesDone` in
     `websil.js`); CHANGELOG Added entry extended
   * `test/web/conftest.py`'s server now sends `Cache-Control: no-cache`:
     in the serial `make webcoverage` run, Chromium took the copied
     library's old `imageData.js` from its cache (heuristic freshness from
     the build's Last-Modified) after sil rebuilt it
   * `make webtest` 384 passed; `make webcoverage` 384 passed, 233 of 234
     functions (`seekBy` as before); tree code lines missed only in part
     (an ⓘ focus handler, see-also prefix branches, tooltip placement).
     The report's "arrow functions never run" list wrongly names entered
     functions: pre-existing, as the `audio native`/`audio seek` variants'
     `websil.js` is a character shorter, shifting V8's offsets (left for a
     separate fix); `make lint` clean
6. **Docs and version**: fold this file into requirements.md (WEB-40/41,
   REQ-11, WEB-21/23/32), `make trace`; CHANGELOG; `VERSION` 2.3.0; rename
   `## Unreleased`; annotated tag `v2.3.0`; delete this file

## Open questions

Asked 2026-12-20; answers recorded here.

* Q1 SEEALSO display rename: link path on the left, new text on the right;
  custom names kept
* Q2 A WebSIL-queued LINK still asks at the terminal: no new mechanism
* Q3 Extra items: Remove see also, Remove alias, Unqueue, queued marks
* Q4 README: audio before export (export becomes File export later);
  REFETCHPSNR stays in Image recovery
* Q5 (default taken unless told otherwise) TAGRENAME of an alias may move it
  to any path, not only within its parent; refused if the new path exists
* Q6 `RENAMETAG` is an alias for TAGRENAME (asked 2026-12-20): in
  `_silParamAlias`, the README row and parameters.md
* Q7 (default) `src/help.sh` keeps its own groups; only the README is
  regrouped
* Q8 (default) WebSIL writes `REMAP=`, the canonical name, for MAP
* Q9 (default) Alias removal is `LINK='SRC -> !TGT'`, matching SEEALSO
