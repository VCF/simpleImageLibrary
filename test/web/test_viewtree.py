"""WebSIL tests: the tag tree beside the full window view (WEB-46).

The test library (see conftest.py) shows animated.gif (Meme), plasma.png
(320 x 240, Animal/Dog) and transparent.png (Animal/Cat, Meme) in that order, in a 1280 x 900 window
(less in its page area: see inner()). The tree pane is 280 pixels wide.
"""

import pytest
from selenium.webdriver.common.keys import Keys

from test_audio import open_audio
from test_selection import modifier_click, opened, toast_says, type_tags
from test_view import key, open_on, placed, shown_hash, wait_placed, zoom_sizes
from test_video import lightbox_video
from test_websil import image_hash

pytestmark = pytest.mark.req("WEB-46")

PANE = 280


def inner(page):
    """The window's page area.

    Args:
        page: The WebSIL fixture.

    Returns:
        tuple[int, int]: Width and height, in page pixels.
    """
    return tuple(page.driver.execute_script("return [innerWidth, innerHeight]"))


def view_tree(page):
    """Where the tree and the view are, and whether the tree is on top.

    Args:
        page: The WebSIL fixture, in the full window view.

    Returns:
        dict: tree (its left, top, width and height, or None if not
        shown), view_left (the view's left edge), on_top (whether a point
        in the tree's pane reaches the tree rather than the view) and
        pressed (the tree icon's aria-expanded).
    """
    return page.driver.execute_script(
        "const t = document.getElementById('tree'), r = t.getBoundingClientRect();"
        "const hit = document.elementFromPoint(100, 450);"
        "return {tree: r.width ? {left: r.left, top: r.top, width: r.width, height: r.height} : null,"
        " view_left: document.getElementById('lightbox').getBoundingClientRect().left,"
        " on_top: !!hit && t.contains(hit),"
        " pressed: document.getElementById('lbTreeBtn').getAttribute('aria-expanded')};")


def is_open(page):
    """Whether the view shows its tag tree.

    Args:
        page: The WebSIL fixture, in the full window view.

    Returns:
        bool
    """
    v = view_tree(page)
    return v["on_top"] and v["view_left"] == PANE and v["pressed"] == "true"


def test_the_tree_icon_sits_at_the_view_s_top_left(page):
    open_on(page, "Animal/Dog")
    b = page.el("#lbTreeBtn")
    assert b.get_attribute("title") == "Tag tree (T)"
    assert b.location["x"] < 30 and b.location["y"] < 30
    assert b.find_element("css selector", "use").get_attribute("href") == "#i-tree"
    # Closed the first time
    v = view_tree(page)
    assert v["pressed"] == "false" and v["view_left"] == 0 and not v["on_top"]


def test_the_icon_opens_a_full_height_pane_and_moves_the_view_right(page):
    open_on(page, "Animal/Dog")
    page.el("#lbTreeBtn").click()
    page.wait(lambda d: is_open(page))
    assert view_tree(page)["tree"] == {"left": 0, "top": 0, "width": PANE, "height": inner(page)[1]}
    for tool in ("#collapseBtn", "#expandBtn", "#treeFind", "#treeHelpBtn"):
        assert page.el(tool).is_displayed()
    assert page.el('#treeBody .tn[data-path="Animal"]').is_displayed()
    # The icon and ✕ move with the view
    assert page.el("#lbTreeBtn").location["x"] >= PANE
    assert page.el("#lbClose").location["x"] > 1200
    page.el("#lbTreeBtn").click()
    page.wait(lambda d: view_tree(page)["view_left"] == 0)
    assert not view_tree(page)["on_top"]


def test_t_opens_and_closes_it_without_moving_the_focus(page):
    open_on(page, "Animal/Dog")
    key(page, "t")
    page.wait(lambda d: is_open(page))
    key(page, "T")
    page.wait(lambda d: view_tree(page)["view_left"] == 0)
    page.el("#lbTreeBtn").click()
    page.wait(lambda d: is_open(page))
    assert page.driver.execute_script("return document.activeElement === document.body")


def test_the_image_is_refitted_and_centred_at_the_same_zoom(page):
    open_on(page, "Animal/Dog")
    w, h = inner(page)
    key(page, "+")
    key(page, "t")
    page.wait(lambda d: placed(page)["room_w"] == w - PANE)
    p = placed(page)
    assert p["room_h"] == h
    # Fit edge, in the room left, centred on the image as it was
    assert (p["width"], p["height"]) == zoom_sizes(w - PANE, h, 320, 240)[1]
    assert p["left"] == round((w - PANE - p["width"]) / 2)
    key(page, "t")
    page.wait(lambda d: placed(page)["room_w"] == w)
    p = placed(page)
    assert (p["width"], p["height"]) == zoom_sizes(w, h, 320, 240)[1]


def test_a_click_on_the_view_s_left_third_steps_back(page):
    dog = open_on(page, "Animal/Dog")
    first = page.driver.execute_script("return document.querySelector('#grid .tile img').src")
    key(page, "t")
    page.wait(lambda d: is_open(page))
    click = ("document.getElementById('lbMedia').dispatchEvent(new MouseEvent('click',"
             " {clientX: arguments[0], clientY: 400, bubbles: true}))")
    # Past a third of the window, but within the first third of the view
    page.driver.execute_script(click, PANE + 190)
    page.wait(lambda d: shown_hash(page) in first)
    page.driver.execute_script(click, PANE + 400)
    wait_placed(page, dog)


def test_the_browser_keeps_it_open_apart_from_the_gallery_s_tree(page):
    h = open_on(page, "Animal/Dog")
    key(page, "t")
    page.wait(lambda d: is_open(page))
    key(page, Keys.ESCAPE)
    page.wait(lambda d: not page.visible("#lightbox"))
    # The gallery's tree stays closed, and isn't in the address
    assert not page.el("#tree").is_displayed()
    assert "tree=" not in page.driver.current_url
    page.el(f"#grid .tile img[src*='{h}']").click()
    wait_placed(page, h)
    assert is_open(page)
    # And after a reload
    open_on(page, "Animal/Dog")
    assert is_open(page)
    key(page, "t")
    open_on(page, "Animal/Dog")
    assert not view_tree(page)["on_top"]


def test_the_gallery_s_open_tree_stays_out_of_a_view_without_one(page):
    page.open("tree=open")
    page.wait(lambda d: len(page.all("#grid .tile")) > 0)
    grid_w = page.el("#grid").size["width"]
    h = image_hash(page, "Animal/Dog")
    page.el(f"#grid .tile img[src*='{h}']").click()
    wait_placed(page, h)
    v = view_tree(page)
    assert not v["on_top"] and v["view_left"] == 0
    key(page, "t")
    page.wait(lambda d: is_open(page))
    # The pane is the gallery's own, in place, so the grid doesn't reflow
    assert page.el("#grid").size["width"] == grid_w
    key(page, Keys.ESCAPE)
    page.wait(lambda d: not page.visible("#lightbox"))
    assert page.el("#tree").is_displayed()
    assert page.el("#grid").size["width"] == grid_w


def test_the_closed_gallery_tree_shows_in_the_view_without_reflowing(page):
    h = open_on(page, "Animal/Dog")
    grid_w = page.el("#grid").size["width"]
    key(page, "t")
    page.wait(lambda d: is_open(page))
    assert page.el("#grid").size["width"] == grid_w


def test_find_tag_is_shared_with_the_gallery_and_takes_the_keys(page):
    open_on(page, "Animal/Dog")
    key(page, "t")
    page.wait(lambda d: is_open(page))
    box = page.el("#treeFind")
    box.click()
    box.send_keys("ti")
    # Typing t in it leaves the tree open, and nothing steps the view
    assert box.get_attribute("value") == "ti"
    assert is_open(page)
    assert shown_hash(page) == image_hash(page, "Animal/Dog")
    box.send_keys(Keys.ESCAPE)
    assert box.get_attribute("value") == ""
    assert page.visible("#lightbox")
    box.send_keys("cat")
    page.el("#lbClose").click()
    page.el("#treeBtn").click()
    assert page.el("#treeFind").get_attribute("value") == "cat"


def test_branches_are_shared_with_the_gallery(page):
    open_on(page, "Animal/Dog")
    key(page, "t")
    page.wait(lambda d: is_open(page))
    page.el("#collapseBtn").click()
    assert not page.el('#treeBody .tn[data-path="Animal/Dog"]').is_displayed()
    page.el("#lbClose").click()
    page.el("#treeBtn").click()
    assert page.el('#treeBody .tn[data-path="Animal"]').is_displayed()
    assert not page.el('#treeBody .tn[data-path="Animal/Dog"]').is_displayed()


def test_escape_closes_the_tree_help_before_the_view(page):
    open_on(page, "Animal/Dog")
    key(page, "t")
    page.wait(lambda d: is_open(page))
    page.el("#treeHelpBtn").click()
    assert page.el("#treeHelp").is_displayed()
    key(page, Keys.ESCAPE)
    assert not page.visible("#treeHelp")
    assert page.visible("#lightbox")
    key(page, Keys.ESCAPE)
    page.wait(lambda d: not page.visible("#lightbox"))


def test_the_key_help_lists_t(page):
    open_on(page, "Animal/Dog")
    rows = page.driver.execute_script(
        "return [...document.querySelectorAll('#lbHelp tr')].map((r) => r.cells[0].textContent)")
    assert "T" in rows


def test_a_video_fits_the_room_left(page):
    page.open(library="video")
    page.wait(lambda d: len(page.all("#grid .tile")) > 0)
    lightbox_video(page)
    key(page, "t")
    page.wait(lambda d: is_open(page))
    r = page.driver.execute_script(
        "return document.querySelector('#lbMedia video').getBoundingClientRect().toJSON()")
    w, h = inner(page)
    assert (r["left"], r["width"], r["height"]) == (PANE, w - PANE, h)


def test_audio_art_fits_the_room_left(page):
    open_audio(page)
    page.all("#grid .tile")[0].click()
    page.wait(lambda d: page.all("#lbMedia .lbaudio"))
    key(page, "t")
    page.wait(lambda d: is_open(page))
    # Narrow the window, so the art's width, not the height, limits it
    page.driver.set_window_size(800, 900)
    try:
        page.wait(lambda d: d.execute_script(
            "const r = document.querySelector('#lbMedia .lbaudio').getBoundingClientRect();"
            "return r.left >= arguments[0] && r.right <= innerWidth + 0.5 && r.width > 400;", PANE))
    finally:
        page.driver.set_window_size(1280, 900)


ASSIGNED = "rgb(37, 99, 235)"
QUEUED = "rgb(31, 138, 80)"


def queue_add(page, tag, file_tag, library="lib"):
    """Queue adding a tag to one file, from the gallery's selection bar.

    Args:
        page: The WebSIL fixture.
        tag: The tag to add, eg 'Meme'.
        file_tag: A tag of the file, as image_hash takes it.
        library: Folder under the site.

    Returns:
        None
    """
    page.open(library=library)
    page.wait(lambda d: len(page.all("#grid .tile")) > 0)
    h = image_hash(page, file_tag)
    modifier_click(page, page.el(f"#grid .tile img[src*='{h}']"), Keys.CONTROL)
    type_tags(page, typed=tag)
    page.el("#addTagsBtn").click()
    toast_says(page, "for 1 image(s)")


def open_tree(page, tag, library="lib", settings=""):
    """Open the full window view on a file, with its tag tree, all branches
    open.

    Args:
        page: The WebSIL fixture.
        tag: A tag of the file, as image_hash takes it.
        library: Folder under the site.
        settings: Address fragment without '#'.

    Returns:
        str: The file's hash.
    """
    page.open(settings, library=library)
    page.wait(lambda d: len(page.all("#grid .tile")) > 0)
    h = image_hash(page, tag)
    page.el(f"#grid .tile img[src*='{h}']").click()
    wait_placed(page, h)
    key(page, "t")
    page.wait(lambda d: is_open(page))
    page.el("#expandBtn").click()
    return h


def marks(page):
    """The tree entries' colors for the file shown, by path.

    Args:
        page: The WebSIL fixture, in the full window view.

    Returns:
        dict[str, str]: For each entry colored, by its path (a SEEALSO
        link's own), 'has', 'add' or 'gone' (assigned, removal queued).
    """
    return page.driver.execute_script(
        "const out = {};"
        "for (const b of document.querySelectorAll('#treeBody button.tn')) {"
        "  const c = b.classList, k = b.dataset.link ?? b.dataset.path;"
        "  const m = c.contains('vgone') ? 'gone' : c.contains('vhas') ? 'has' : c.contains('vadd') ? 'add' : '';"
        "  if (m) out[k] = m;"
        "}"
        "return out;")


def look(page, path):
    """How a tree entry is drawn.

    Args:
        page: The WebSIL fixture.
        path: The entry's data-path.

    Returns:
        dict: background, color and line (text-decoration-line).
    """
    return page.driver.execute_script(
        "const s = getComputedStyle(document.querySelector(`#treeBody .tn[data-path=\"${arguments[0]}\"]`));"
        "return {background: s.backgroundColor, color: s.color, line: s.textDecorationLine};", path)


@pytest.mark.parametrize("theme", ["dark", "light"])
def test_the_file_s_tags_are_blue_and_only_the_tags_themselves(page, theme):
    open_tree(page, "Animal/Dog")
    page.driver.execute_script("document.documentElement.dataset.theme = arguments[0]", theme)
    # The alias Funny -> Meme isn't one of plasma.png's
    assert marks(page) == {"Animal/Dog": "has"}
    assert look(page, "Animal/Dog") == {"background": ASSIGNED, "color": "rgb(255, 255, 255)", "line": "none"}
    assert look(page, "Animal")["background"] == "rgba(0, 0, 0, 0)"


def test_a_queued_tag_and_its_alias_are_green(page):
    queue_add(page, "Meme", "Animal/Dog")
    open_tree(page, "Animal/Dog")
    assert marks(page) == {"Animal/Dog": "has", "Meme": "add", "Funny": "add"}
    assert look(page, "Meme")["background"] == QUEUED
    assert look(page, "Funny")["color"] == "rgb(255, 255, 255)"


def test_a_removal_queued_in_the_info_line_strikes_the_tag_at_once(page):
    open_tree(page, "Animal/Dog")
    page.el("#lbCaption .lbtag button").click()
    page.wait(lambda d: marks(page) == {"Animal/Dog": "gone"})
    s = look(page, "Animal/Dog")
    assert s["background"] == ASSIGNED and s["line"] == "line-through"
    page.el("#lbCaption .lbtag button").click()
    page.wait(lambda d: marks(page) == {"Animal/Dog": "has"})
    assert look(page, "Animal/Dog")["line"] == "none"


def test_the_colors_follow_the_file_shown(page):
    open_tree(page, "Animal/Dog")
    assert marks(page) == {"Animal/Dog": "has"}
    key(page, Keys.ARROW_RIGHT)
    page.wait(lambda d: marks(page) == {"Animal/Cat": "has", "Meme": "has", "Funny": "has"})
    key(page, Keys.ARROW_LEFT, Keys.ARROW_LEFT)
    page.wait(lambda d: marks(page) == {"Meme": "has", "Funny": "has"})


def test_see_also_links_are_colored_as_their_targets(page):
    queue_add(page, "Meme", "Animal/Dog", library="seealso")
    open_tree(page, "Animal/Dog", library="seealso")
    assert marks(page) == {
        "Animal/Dog": "has", "Meme/See also - Dog": "has",
        "Meme": "add", "Funny": "add", "Animal/Dog/See also - Meme": "add",
    }


def test_closing_the_tree_or_the_view_clears_the_colors(page):
    open_tree(page, "Animal/Dog")
    key(page, "t")
    page.wait(lambda d: not marks(page))
    key(page, "t")
    page.wait(lambda d: marks(page))
    key(page, Keys.ESCAPE)
    page.wait(lambda d: not page.visible("#lightbox"))
    assert not marks(page)


def test_filter_marks_are_hidden_in_the_view_and_back_after(page):
    open_tree(page, "Animal/Dog", settings="tag==Animal/Dog%0A!Meme")

    def filters():
        return page.driver.execute_script(
            "return [...document.querySelectorAll('#treeBody .tn')]"
            ".filter((b) => b.matches('.in, .out, .exact')).map((b) => b.dataset.path)")

    assert filters() == []
    key(page, Keys.ESCAPE)
    page.wait(lambda d: not page.visible("#lightbox"))
    assert sorted(filters()) == ["Animal/Dog", "Funny", "Meme"]
