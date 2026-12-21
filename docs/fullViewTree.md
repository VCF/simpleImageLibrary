# Working file: tag tree in the full window view (WEB-46)

Planned as v2.9.0 (minor). Fold into requirements.md and delete when done, as
docs/tagTreeMenu.md was.

## Decisions (2026-12-21)

* Open state separate from gallery `tree=open`, kept in the browser (prefs)
* Assigned with removal queued: blue, struck through
* SEEALSO click in full view toggles its target (not jump)
* No auto-reveal of the file's tags on image change
* Colors: assigned #2563eb, queued add #1f8a50, white text, both themes
* Alias queues its own name (as the context menu), colored by keyFor target

## Approach

* Reuse the one `#tree` element (branch and find state shared). In the view,
  a body class (eg `fvtree`) makes it `position: fixed`, full height, z above
  `#lightbox` (z 30), and sets `#lightbox { left: 280px }`. Hide it with
  visibility, not `hidden`, when the gallery tree is open but the view's is
  closed, so the grid behind doesn't reflow
* Tree clicks: buildTree's click handlers branch on "view open": filter
  (treeFilter / jumpToTreeTag) vs toggle (new viewTreeToggle using
  fileHasTag, untagEntry, queuedTags, queueTag, unqueueTag, as the info-line
  chips do). mousedown preventDefault so focus stays put
* Marks: new renderViewTreeMarks(im), called on image change and wherever the
  info line re-renders after a queue change; clears `.in/.out/.exact` filter
  marks in the view, restores them on leaving
* Placement: re-run image placement (placeImage) on toggle; audio art uses
  100vw in `.lbaudio` and needs container units
* T key in the view key handler; lbHelp row; treeHelp gets a second table
  shown in the view

## Tasks

1. Pane and layout: icon, `T`, fixed pane, lightbox offset, re-fit image /
   video / audio, browser-kept state, key help. Tests: new
   test/web/test_viewtree.py (`@pytest.mark.req("WEB-46")`)
2. Colors: assigned / queued / removal-queued on tags, aliases, see-also;
   parents uncolored; refresh on image change; filter marks hidden in view
3. Click toggle: four-state toggle, alias and see-also targets, Untagged
   ignored, no focus change, two-way sync with info line chips and context
   menu, tree menu still works, tree help clicks table
4. Close: CHANGELOG Unreleased entry, fold this file, `make trace`,
   `make webtest`; version close and tag when the user approves

## Progress

* Task 1 done. VERSION 2.9.0. `#lbTreeBtn` in `#lightbox`; showViewTree
  (from openLightbox; closeLightbox drops the class) and toggleViewTree
  (button, `T`) in websil.js; state is `prefs.viewTree`. CSS `body.fvtree`:
  `#tree` relative z 32 when the gallery's is open (in place, no reflow),
  `#tree[hidden]` shown fixed otherwise; `--barH: 0px` on it; `#treePop`
  z 33. `$('tree').hidden` stays the gallery's state (URL `tree=open`).
  lbMedia click sides are now relative to lbMedia; Escape closes treeHelp
  first in the view. Audio art uses cq units (lbMedia `container-type:
  size`); the old vw rule also fitted (flex shrink), so it's for clarity.
  Tests: test/web/test_viewtree.py (14)
* Task 2 done. renderViewTreeMarks(im) in websil.js (by renderTreeMarks)
  sets `vhas` / `vadd` / `vgone` on `#treeBody button.tn`, keyed by tagKey
  of data-path, or data-target for a SEEALSO link (an alias's own path
  follows to its target). Called from renderCaption when `fvtree` is set
  (every image and queue change), and from showViewTree / closeLightbox
  (null clears). renderTreeMarks shows no `.in/.out/.exact` while `fvtree`
  is set; showViewTree and closeLightbox re-run it. CSS under
  `body.fvtree :is(#tree, #treePop)`; the Find `li.way` rule skips
  `.vhas/.vadd`. Tests: 8 more in test/web/test_viewtree.py (22);
  queue_add, open_tree, marks and look helpers there for Task 3
* Task 3 done. viewTreeToggle(b) in websil.js (before the tree menu
  section): target is data-target for a SEEALSO link, else data-path (an
  alias queues its own name); reservedTop on it or its tagKey does nothing.
  Assigned (by the file's own spelling): UNTAG / unqueue UNTAG; else
  unqueue TAG if queuedTags has it, else queueTag TAG + noteRecent; then
  queueShown. buildTree's two click handlers branch on `fvtree`; a
  mousedown preventDefault on `#tree` buttons in the view (tools too, so
  Space can't re-press Expand all); Find tag still takes focus. Tree help:
  `.tvgal` (gallery) and `.tvview` (view) tables, swapped by CSS on
  `body.fvtree`. Tests: 13 more in test/web/test_viewtree.py (35); full
  `make webtest` 530 passed
* Next: Task 4, close (CHANGELOG Unreleased, fold this file into
  requirements.md WEB-46 and delete it, `make trace`, `make webtest`);
  version close and tag v2.9.0 only when the user approves
