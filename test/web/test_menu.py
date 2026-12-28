"""WebSIL tests: adding tags from the context menu, and removing them in the
full window view's info line.

The test library's images are plasma.png (Animal/Dog), animated.gif (Meme)
and transparent.png (Animal/Cat, Meme); see MANIFEST in conftest.py.
"""

import pytest
from selenium.webdriver.common.action_chains import ActionChains
from selenium.webdriver.common.keys import Keys

from test_selection import hashes, modifier_click, open_with_queue, opened, toast_says
from test_view import open_on
from test_websil import image_hash, pending_manifest


def tile(page, h):
    """The grid tile showing an image.

    Args:
        page: The WebSIL fixture, opened.
        h: The image's hash.

    Returns:
        WebElement
    """
    return page.el(f"#grid .tile img[src*='{h}']")


def open_menu(page, element):
    """Right-click an element and wait for the context menu.

    Args:
        page: The WebSIL fixture.
        element: An image's tile, or the full window view's image.

    Returns:
        None
    """
    ActionChains(page.driver).context_click(element).perform()
    page.wait(lambda d: page.visible("#tagMenu"))


def menu_add(page, text):
    """Type into the menu's tag box and pick the autocomplete row for it.

    Args:
        page: The WebSIL fixture, with the menu open.
        text: The tag, typed in full; a new tag's row is offered as typed,
            with runs of spaces squeezed.

    Returns:
        None, once the menu has closed.
    """
    page.el("#tmInput").send_keys(text)
    page.wait(lambda d: page.visible("#complete"))
    tag = " ".join(text.split())
    rows = [r for r in page.all("#complete [role=option]")
            if r.get_attribute("textContent").startswith(tag)
            and r.find_element("css selector", "span").get_attribute("textContent") == tag]
    assert rows, f"no autocomplete row for {text!r}"
    rows[0].click()
    page.wait(lambda d: not page.visible("#tagMenu"))


def recent(page):
    """The menu's recent tags, and whether each is ticked.

    Args:
        page: The WebSIL fixture, with the menu open.

    Returns:
        list[tuple[str, bool]]: (tag, ticked), most recent first.
    """
    return [(b.get_attribute("data-tag"), bool(b.find_elements("css selector", ".tick")))
            for b in page.all("#tmRecent button")]


def pick_recent(page, tag):
    """Click one of the menu's recent tags.

    Args:
        page: The WebSIL fixture, with the menu open.
        tag: The recent tag's text.

    Returns:
        None, once the menu has closed.
    """
    [b for b in page.all("#tmRecent button") if b.get_attribute("data-tag") == tag][0].click()
    page.wait(lambda d: not page.visible("#tagMenu"))


def queued(page):
    """The queue of changes as the page saved it.

    Args:
        page: The WebSIL fixture, opened.

    Returns:
        list[dict]: Entries with op, tags and hashes.
    """
    return page.driver.execute_script(
        "const s = localStorage.getItem('websil:' + window.SIL_DATA.library);"
        "return s ? JSON.parse(s).pending : [];")


def seed_recent(page, tags):
    """Start the page with these recent tags, as if added before.

    Args:
        page: The WebSIL fixture.
        tags: Most recent first.

    Returns:
        WebSIL: The page, reopened with its images shown.
    """
    opened(page)
    page.driver.execute_script(
        "localStorage.setItem('websil:recent:' + window.SIL_DATA.library,"
        " JSON.stringify(arguments[0]));", tags)
    return opened(page)


def info_tags(page):
    """The info line's tags, as shown.

    Args:
        page: The WebSIL fixture, in the full window view.

    Returns:
        list[tuple[str, str, str]]: (tag, class list, its button's text).
    """
    return [tuple(t) for t in page.driver.execute_script(
        "return [...document.querySelectorAll('#lbCaption .lbtag')].map((t) =>"
        " [t.firstChild.textContent, t.className, t.querySelector('button').textContent])")]


def info_tag_button(page, tag):
    """Click the button on one of the info line's tags.

    Args:
        page: The WebSIL fixture, in the full window view.
        tag: The tag's text.

    Returns:
        None
    """
    page.driver.execute_script(
        "[...document.querySelectorAll('#lbCaption .lbtag')]"
        ".find((t) => t.firstChild.textContent === arguments[0])"
        ".querySelector('button').click()", tag)


@pytest.mark.req("WEB-25", "WEB-23")
def test_menu_tag_box_queues_a_new_tag_and_closes(page):
    opened(page)
    h = image_hash(page, "Animal/Dog")
    open_menu(page, tile(page, h))
    assert page.el("#tmHead").get_attribute("textContent") == "Add a tag to this image"
    menu_add(page, "Fresh  paint")
    # Runs of spaces become one, as SIL would make them
    assert "Queued: add Fresh paint to this image" in toast_says(page, "Queued")
    assert queued(page) == [{"op": "TAG", "tags": ["Fresh paint"], "hashes": [h]}]
    lines = pending_manifest(page)
    assert lines[lines.index("TAG=Fresh paint") + 1] == h

    # The tile's queued-change dot, a real element (Tor drops generated content)
    def dot(tag):
        return tile(page, image_hash(page, tag)).find_element("xpath", "../span[@class='pdot']")

    assert dot("Animal/Dog").is_displayed()
    assert not dot("Meme").is_displayed()


@pytest.mark.req("WEB-25", "TAG-03")
def test_menu_offers_no_new_tag_starting_like_a_see_also_link(page):
    opened(page)
    open_menu(page, tile(page, image_hash(page, "Animal/Dog")))
    page.el("#tmInput").send_keys("Fun/see also -")
    assert page.visible("#complete")
    # A space after the dash makes it the start of a SEEALSO link's name
    page.el("#tmInput").send_keys(" Cats")
    assert not page.visible("#complete")


@pytest.mark.req("WEB-28")
def test_the_tag_list_opens_above_a_menu_at_the_windows_bottom(page):
    page.open(library="crowded")
    page.wait_count("3")
    # Right-clicked at the window's bottom, which no tile here reaches
    page.driver.execute_script(
        "arguments[0].dispatchEvent(new MouseEvent('contextmenu', { bubbles: true,"
        " cancelable: true, clientX: 600, clientY: window.innerHeight - 4 }))",
        page.all("#grid .tile img")[0])
    page.wait(lambda d: page.visible("#tagMenu"))
    page.el("#tmInput").send_keys("crowd")
    page.wait(lambda d: page.visible("#complete"))
    box, rows = page.el("#complete").rect, page.all("#complete > div")
    assert len(rows) == 16
    assert box["y"] >= 0
    assert box["y"] + box["height"] <= page.el("#tmInput").rect["y"]
    # A click on an entry there picks it
    rows[0].click()
    page.wait(lambda d: not page.visible("#tagMenu"))
    assert "Crowd 01" in toast_says(page, "Queued")


@pytest.mark.req("WEB-24", "WEB-25")
def test_menu_on_a_selection_tags_every_selected_image(page):
    opened(page)
    dog, cat = image_hash(page, "Animal/Dog"), image_hash(page, "Animal/Cat")
    modifier_click(page, tile(page, dog), Keys.CONTROL)
    modifier_click(page, tile(page, cat), Keys.CONTROL)
    open_menu(page, tile(page, cat))
    assert page.el("#tmHead").get_attribute("textContent") == "Add a tag to 2 selected images"
    menu_add(page, "Pair")
    assert "Queued: add Pair to 2 images" in toast_says(page, "Queued")
    [entry] = queued(page)
    assert sorted(entry["hashes"]) == sorted([dog, cat])


@pytest.mark.req("WEB-25")
def test_recent_tags_are_most_recent_first_without_repeats_and_kept(page):
    opened(page)
    hashes = [image_hash(page, t) for t in ("Animal/Dog", "Meme", "Animal/Cat")]
    open_menu(page, tile(page, hashes[0]))
    assert recent(page) == []
    assert page.el("#tmRecent .none").text == "No recent tags yet"
    menu_add(page, "Alpha one")
    open_menu(page, tile(page, hashes[1]))
    assert page.all("#tmRecent .none") == []
    menu_add(page, "Beta")
    open_menu(page, tile(page, hashes[2]))
    pick_recent(page, "Alpha one")
    opened(page)
    open_menu(page, tile(page, hashes[1]))
    assert [t for t, _ in recent(page)] == ["Alpha one", "Beta"]


@pytest.mark.req("WEB-25")
def test_recent_tags_keep_the_fifteen_latest(page):
    seed_recent(page, [f"T{n:02}" for n in range(15, 0, -1)])
    open_menu(page, page.all("#grid .tile")[0])
    menu_add(page, "Newest")
    open_menu(page, page.all("#grid .tile")[0])
    tags = [t for t, _ in recent(page)]
    assert tags == ["Newest"] + [f"T{n:02}" for n in range(15, 1, -1)]


@pytest.mark.req("WEB-25")
def test_recent_tags_the_targets_all_have_or_have_queued_are_ticked(page):
    seed_recent(page, ["Meme", "Fresh"])
    gif, cat, dog = (image_hash(page, t) for t in ("Meme", "Animal/Cat", "Animal/Dog"))
    open_menu(page, tile(page, gif))
    assert recent(page) == [("Meme", True), ("Fresh", False)]
    assert page.el("#tmRecent button").get_attribute("title") == "Click to remove this tag"
    # Ticked as done, by a real element (Tor drops generated content)
    assert page.el("#tmRecent button .tick").get_attribute("textContent") == "✓ "
    pick_recent(page, "Fresh")
    open_menu(page, tile(page, gif))
    assert recent(page) == [("Fresh", True), ("Meme", True)]
    page.el("#tmInput").send_keys(Keys.ESCAPE)
    page.wait(lambda d: not page.visible("#tagMenu"))
    open_menu(page, tile(page, dog))
    assert recent(page) == [("Fresh", False), ("Meme", False)]
    page.el("#tmInput").send_keys(Keys.ESCAPE)
    page.wait(lambda d: not page.visible("#tagMenu"))
    # A selection: only a tag every image has, or has queued, is ticked
    modifier_click(page, tile(page, gif), Keys.CONTROL)
    modifier_click(page, tile(page, cat), Keys.CONTROL)
    open_menu(page, tile(page, cat))
    assert recent(page) == [("Fresh", False), ("Meme", True)]
    page.el("#tmInput").send_keys(Keys.ESCAPE)
    page.wait(lambda d: not page.visible("#tagMenu"))
    modifier_click(page, tile(page, dog), Keys.CONTROL)
    open_menu(page, tile(page, dog))
    assert recent(page) == [("Fresh", False), ("Meme", False)]


LONG = "Animal/Working Dogs/Pulling a Sled Across the Tundra in Winter"


def hover_recent(page, tag):
    """Move the mouse over one of the menu's recent tags.

    Args:
        page: The WebSIL fixture, with the menu open.
        tag: The recent tag's text.

    Returns:
        list[float]: The tag's button, as [left, top, right], in pixels.
    """
    [b] = [b for b in page.all("#tmRecent button") if b.get_attribute("data-tag") == tag]
    ActionChains(page.driver).move_to_element(b).perform()
    return edges(page, b)


def edges(page, element):
    """Where an element is drawn.

    Args:
        page: The WebSIL fixture, opened.
        element: The element.

    Returns:
        list[float]: [left, top, right], in pixels.
    """
    return page.driver.execute_script(
        "const r = arguments[0].getBoundingClientRect(); return [r.left, r.top, r.right];", element)


@pytest.mark.req("WEB-25")
def test_a_cut_recent_tag_is_shown_whole_on_hover_and_a_click_picks_it(page):
    seed_recent(page, ["Short", LONG])
    dog = image_hash(page, "Animal/Dog")
    # Opens with the short tag under the pointer, which needs no copy
    open_menu(page, tile(page, dog))
    hover_recent(page, "Short")
    assert not page.visible("#tmPop")
    left, top, right = hover_recent(page, LONG)
    page.wait(lambda d: page.visible("#tmPop"))
    pop = page.el("#tmPop")
    assert pop.text == LONG
    at = edges(page, pop)
    assert abs(at[0] - left) <= 2 and abs(at[1] - top) <= 2 and at[2] > right
    hover_recent(page, "Short")
    page.wait(lambda d: not page.visible("#tmPop"))
    ActionChains(page.driver).move_to_element(page.el("#tmHead")).perform()
    assert not page.visible("#tmPop")
    # A click where the copy is drawn reaches the tag, and both go away
    hover_recent(page, LONG)
    page.wait(lambda d: page.visible("#tmPop"))
    ActionChains(page.driver).click().perform()
    page.wait(lambda d: not page.visible("#tagMenu"))
    assert not page.visible("#tmPop")
    assert queued(page) == [{"op": "TAG", "tags": [LONG], "hashes": [dog]}]


@pytest.mark.req("WEB-25")
def test_a_cut_ticked_recent_tag_is_shown_whole_and_a_click_removes_it(page):
    seed_recent(page, ["Short", LONG])
    dog = tile(page, image_hash(page, "Animal/Dog"))
    open_menu(page, dog)
    pick_recent(page, LONG)
    open_menu(page, dog)
    assert recent(page) == [(LONG, True), ("Short", False)]
    hover_recent(page, LONG)
    page.wait(lambda d: page.visible("#tmPop"))
    assert page.el("#tmPop").text == "✓ " + LONG
    assert "line-through" in page.el("#tmPop").value_of_css_property("text-decoration")
    ActionChains(page.driver).click().perform()
    page.wait(lambda d: not page.visible("#tagMenu"))
    assert not page.visible("#tmPop")
    assert queued(page) == []


@pytest.mark.req("WEB-25", "WEB-23")
def test_picking_a_ticked_recent_tag_the_image_has_queues_its_removal(page):
    seed_recent(page, ["Other", "Meme"])
    gif = image_hash(page, "Meme")
    open_menu(page, tile(page, gif))
    pick_recent(page, "Meme")
    assert "Queued: remove Meme from this image" in toast_says(page, "Queued")
    assert queued(page) == [{"op": "UNTAG", "tags": ["Meme"], "hashes": [gif]}]
    lines = pending_manifest(page)
    assert lines[lines.index("UNTAG=Meme") + 1] == gif
    # No longer ticked, in its old place; picking it again keeps the tag.
    # A reload closes the manifest, and keeps the queue
    opened(page)
    open_menu(page, tile(page, gif))
    assert recent(page) == [("Other", False), ("Meme", False)]
    pick_recent(page, "Meme")
    assert "Unqueued: remove Meme from this image" in toast_says(page, "Unqueued")
    assert queued(page) == []


@pytest.mark.req("WEB-25", "WEB-23")
def test_picking_a_ticked_recent_tag_only_queued_unqueues_it_for_this_image(page):
    seed_recent(page, ["Other", "Fresh"])
    dog, gif = image_hash(page, "Animal/Dog"), image_hash(page, "Meme")
    for h in (dog, gif):
        open_menu(page, tile(page, h))
        pick_recent(page, "Fresh")
    open_menu(page, tile(page, gif))
    assert recent(page) == [("Fresh", True), ("Other", False)]
    pick_recent(page, "Fresh")
    assert "Unqueued: add Fresh to this image" in toast_says(page, "Unqueued")
    assert queued(page) == [{"op": "TAG", "tags": ["Fresh"], "hashes": [dog]}]


@pytest.mark.req("WEB-25", "WEB-24")
def test_a_recent_tag_some_of_a_selection_have_is_added_to_the_rest_then_removed(page):
    seed_recent(page, ["Other", "Meme"])
    gif, dog = image_hash(page, "Meme"), image_hash(page, "Animal/Dog")
    modifier_click(page, tile(page, gif), Keys.CONTROL)
    modifier_click(page, tile(page, dog), Keys.CONTROL)
    open_menu(page, tile(page, dog))
    assert recent(page) == [("Other", False), ("Meme", False)]
    pick_recent(page, "Meme")
    assert "Queued: add Meme to this image" in toast_says(page, "Queued")
    assert queued(page) == [{"op": "TAG", "tags": ["Meme"], "hashes": [dog]}]
    # Now all have it, or have it queued: both are undone together
    open_menu(page, tile(page, dog))
    assert recent(page) == [("Meme", True), ("Other", False)]
    pick_recent(page, "Meme")
    said = toast_says(page, "Unqueued")
    assert "Unqueued: add Meme to this image; Queued: remove Meme from this image" in said
    assert queued(page) == [{"op": "UNTAG", "tags": ["Meme"], "hashes": [gif]}]
    # And back: the removal is unqueued, and the rest get it
    open_menu(page, tile(page, dog))
    assert recent(page) == [("Meme", False), ("Other", False)]
    pick_recent(page, "Meme")
    toast_says(page, "Unqueued: remove Meme")
    assert queued(page) == [{"op": "TAG", "tags": ["Meme"], "hashes": [dog]}]


@pytest.mark.req("WEB-25")
def test_a_cut_recent_tag_at_the_windows_edge_is_kept_inside_it(page):
    seed_recent(page, [LONG])
    open_menu(page, tile(page, image_hash(page, "Animal/Dog")))
    # As when opened at the window's right edge
    page.driver.execute_script(
        "document.getElementById('tagMenu').style.left = innerWidth - 268 + 'px'")
    left = hover_recent(page, LONG)[0]
    ActionChains(page.driver).move_to_element(page.el("#tmHead")).perform()
    hover_recent(page, LONG)
    page.wait(lambda d: page.visible("#tmPop"))
    at = edges(page, page.el("#tmPop"))
    assert at[0] < left
    assert at[2] <= page.driver.execute_script("return innerWidth") - 8
    assert page.el("#tmPop").text == LONG


@pytest.mark.req("WEB-25", "WEB-23")
def test_one_tag_on_image_after_image_joins_one_queue_entry(page):
    seed_recent(page, ["Fresh"])
    hashes = [image_hash(page, t) for t in ("Animal/Dog", "Meme", "Animal/Cat")]
    for h in hashes:
        open_menu(page, tile(page, h))
        pick_recent(page, "Fresh")
        assert "Queued: add Fresh to this image" in toast_says(page, "Queued")
    assert queued(page) == [{"op": "TAG", "tags": ["Fresh"], "hashes": hashes}]


@pytest.mark.req("WEB-25", "WEB-27")
def test_operation_tag_in_the_menu_queues_it_and_is_not_recent(page):
    opened(page)
    h = image_hash(page, "Meme")
    open_menu(page, tile(page, h))
    menu_add(page, "SILREMOVE")
    toast_says(page, "Queued")
    [entry] = queued(page)
    assert (entry["op"], entry["tags"], entry["hashes"]) == ("REMOVE", [], [h])
    open_menu(page, tile(page, h))
    assert recent(page) == []


@pytest.mark.req("WEB-27", "WEB-05")
def test_silremove_shows_an_alarming_chip_whose_cross_unqueues_this_image(page):
    opened(page)
    dog, cat = image_hash(page, "Animal/Dog"), image_hash(page, "Animal/Cat")
    open_menu(page, tile(page, cat))
    menu_add(page, "SILREMOVE")
    toast_says(page, "Queued")
    # Queued from the view's own menu, the chip shows at once, before the tags
    open_on(page, "Animal/Dog")
    open_menu(page, page.el("#lbMedia img"))
    menu_add(page, "SILREMOVE")
    page.wait(lambda d: len(info_tags(page)) == 2)
    assert info_tags(page) == [("SILREMOVE", "lbtag remove", "×"), ("Animal/Dog", "lbtag", "×")]
    assert queued(page)[0]["hashes"] == [cat, dog]
    style = page.driver.execute_script(
        "const s = getComputedStyle(document.querySelector('#lbCaption .lbtag.remove'));"
        "return [s.color, s.backgroundColor]")
    assert style == ["rgb(253, 224, 71)", "rgba(185, 28, 28, 0.92)"]
    assert page.driver.execute_script(
        "return document.querySelector('#lbCaption .lbtag.remove button').title") == \
        "Don't remove from the library"
    info_tag_button(page, "SILREMOVE")
    page.wait(lambda d: info_tags(page) == [("Animal/Dog", "lbtag", "×")])
    [entry] = queued(page)
    assert (entry["op"], entry["hashes"]) == ("REMOVE", [cat])


@pytest.mark.req("WEB-05", "WEB-23")
def test_info_line_cross_queues_removing_a_tag_and_the_arrow_keeps_it(page):
    h = open_on(page, "Animal/Dog")
    assert info_tags(page) == [("Animal/Dog", "lbtag", "×")]
    info_tag_button(page, "Animal/Dog")
    page.wait(lambda d: info_tags(page) == [("Animal/Dog", "lbtag gone", "↺")])
    assert queued(page) == [{"op": "UNTAG", "tags": ["Animal/Dog"], "hashes": [h]}]
    info_tag_button(page, "Animal/Dog")
    page.wait(lambda d: info_tags(page) == [("Animal/Dog", "lbtag", "×")])
    assert queued(page) == []


@pytest.mark.req("WEB-05", "WEB-23")
def test_removing_a_tag_image_after_image_joins_one_queue_entry(page):
    gif = open_on(page, "Meme")
    info_tag_button(page, "Meme")
    page.el("body").send_keys(Keys.ESCAPE)
    page.wait(lambda d: not page.visible("#lightbox"))
    cat = image_hash(page, "Animal/Cat")
    tile(page, cat).click()
    page.wait(lambda d: page.visible("#lightbox"))
    info_tag_button(page, "Meme")
    assert queued(page) == [{"op": "UNTAG", "tags": ["Meme"], "hashes": [gif, cat]}]


@pytest.mark.req("WEB-05", "WEB-25")
def test_tag_added_in_the_view_shows_green_and_its_cross_unqueues_this_image(page):
    opened(page)
    dog, cat = image_hash(page, "Animal/Dog"), image_hash(page, "Animal/Cat")
    modifier_click(page, tile(page, dog), Keys.CONTROL)
    modifier_click(page, tile(page, cat), Keys.CONTROL)
    open_menu(page, tile(page, dog))
    menu_add(page, "Pair")
    # A reload ends selection mode, where a click selects, and keeps the queue
    opened(page)
    tile(page, dog).click()
    page.wait(lambda d: page.visible("#lightbox"))
    assert ("Pair", "lbtag adding", "×") in info_tags(page)
    info_tag_button(page, "Pair")
    page.wait(lambda d: "Pair" not in [t for t, _, _ in info_tags(page)])
    assert queued(page) == [{"op": "TAG", "tags": ["Pair"], "hashes": [cat]}]


@pytest.mark.req("WEB-05", "WEB-25")
def test_tag_added_from_the_menu_in_the_view_shows_at_once(page):
    open_on(page, "Animal/Dog")
    open_menu(page, page.el("#lbMedia img"))
    menu_add(page, "Fresh")
    page.wait(lambda d: ("Fresh", "lbtag adding", "×") in info_tags(page))
    assert page.visible("#lightbox")


# The commented import settings a refetch lists, from the test library's
# defaults (its sil.conf sets none, and HOME is the sandbox's)
IMPORT_LINES = [
    "# MAXEDGE=0", "# SHRINK=0", "# SHRINKTRIGGER=2", "# SHRINKMINSAVE=25",
    "# SHRINKMINQUAL=40", "# SHRINKMINPSNR=30",
    "# FLATTEN=off", "# MAXVIDEDGE=0", "# SHRINKVID=OFF", "# SHRINKVIDPSNR=18",
    "# REFETCHPSNR=18"]


@pytest.mark.req("WEB-27", "WEB-23")
def test_refetch_queues_at_once_listing_the_import_settings_to_edit(page):
    opened(page)
    h = image_hash(page, "Animal/Dog")
    open_menu(page, tile(page, h))
    menu_add(page, "SILREFETCH")
    toast_says(page, "Queued: fetch this image again from source")
    assert not page.all("#refetchDlg")
    assert [(p["op"], p["hashes"]) for p in queued(page)] == [("REFETCH", [h])]
    lines = pending_manifest(page)
    todo = lines.index("# TODO: The settings below are the library's import settings. You may wish")
    assert lines[todo + 1] == "# to uncomment and change some of them, eg SHRINK"
    assert lines[todo + 2:todo + 13] == IMPORT_LINES
    assert lines[todo + 13:todo + 16] == ["REFETCH", h, "REFETCH=off"]
    assert lines[todo + 16].startswith("# A setting uncommented above stays set to the end")
    # Nothing sets SHRINK, and the block ends the file
    assert "SHRINK=" not in lines
    assert lines[-2:] == ["# A setting uncommented above stays set to the end of this file, where",
                          "# only refetches follow."]


@pytest.mark.req("WEB-27", "WEB-23")
def test_refetches_come_after_every_other_operation(page):
    opened(page)
    dog, meme = image_hash(page, "Animal/Dog"), image_hash(page, "Meme")
    for h, op in ((dog, "SILREFETCH"), (meme, "SILREMOVE"), (dog, "SILCOPY"), (meme, "SILMAKEGIF")):
        open_menu(page, tile(page, h))
        menu_add(page, op)
        toast_says(page, "Queued")
    lines = pending_manifest(page)
    starts = [lines.index(w) for w in ("MAKEGIF=" + meme, "STOPCOPY", "REMOVE", "REFETCH")]
    assert starts == sorted(starts)


@pytest.mark.req("WEB-27")
def test_data_without_import_settings_lists_their_names(page):
    opened(page)
    h = image_hash(page, "Animal/Dog")
    page.driver.execute_script("delete window.SIL_DATA.importSettings")
    open_menu(page, tile(page, h))
    menu_add(page, "SILREFETCH")
    toast_says(page, "Queued")
    lines = pending_manifest(page)
    at = lines.index("# MAXEDGE=")
    assert lines[at:at + len(IMPORT_LINES)] == [ln.split("=")[0] + "=" for ln in IMPORT_LINES]


@pytest.mark.req("WEB-27")
@pytest.mark.parametrize("shrink, says", [
    ("300", "# Shrunk to about 300 KB, for these images only:"),
    ("0", "# Not shrunk, for these images only:")])
def test_a_refetch_queued_with_shrink_by_an_earlier_version_keeps_it(page, shrink, says):
    # Queued after the data was built, as a rebuild takes a refetch as done
    open_with_queue(page, lambda h: [
        {"op": "REFETCH", "tags": [], "hashes": [h[0]], "at": 9e9, "shrink": shrink},
        {"op": "REFETCH", "tags": [], "hashes": [h[1]], "at": 9e9, "shrink": ""}])
    hs = hashes(page)
    lines = pending_manifest(page)
    at = lines.index(f"SHRINK={shrink}kb")
    assert lines[at - 1] == says
    assert lines[at + 1:at + 6] == ["REFETCH", hs[0], "REFETCH=off",
                                    "# Back to the library's own SHRINK:", "SHRINK="]
    # The refetch without SHRINK is a block of its own, last
    assert lines.index("# SHRINK=0") > at
    assert lines[-5:-2] == ["REFETCH", hs[1], "REFETCH=off"]


@pytest.mark.req("WEB-24", "WEB-43")
def test_open_in_new_tab_opens_the_image_clicked(page):
    opened(page)
    dog, cat = image_hash(page, "Animal/Dog"), image_hash(page, "Animal/Cat")
    driver = page.driver
    home = driver.current_window_handle
    before = set(driver.window_handles)
    # A selection still opens the image clicked
    modifier_click(page, tile(page, dog), Keys.CONTROL)
    modifier_click(page, tile(page, cat), Keys.CONTROL)
    open_menu(page, tile(page, cat))
    page.el("#tmOpen").click()
    # The menu stays open (WEB-43)
    assert page.visible("#tagMenu")
    page.wait(lambda d: len(d.window_handles) == len(before) + 1)
    [tab] = set(driver.window_handles) - before
    try:
        driver.switch_to.window(tab)
        page.wait(lambda d: cat in d.current_url)
    finally:
        driver.close()
        driver.switch_to.window(home)


@pytest.mark.req("WEB-27", "WEB-23")
def test_an_operation_on_image_after_image_joins_one_queue_entry(page):
    opened(page)
    hashes = [image_hash(page, t) for t in ("Animal/Dog", "Meme")]
    for h in hashes:
        open_menu(page, tile(page, h))
        menu_add(page, "SILREMOVE")
        toast_says(page, "Queued")
    assert [(p["op"], p["hashes"]) for p in queued(page)] == [("REMOVE", hashes)]


@pytest.mark.req("WEB-27")
@pytest.mark.parametrize("op", ["COPY", "MOVE"])
def test_copy_and_move_blocks_say_what_they_do(page, op):
    opened(page)
    h = image_hash(page, "Meme")
    open_menu(page, tile(page, h))
    menu_add(page, "SIL" + op)
    toast_says(page, "Queued")
    lines = pending_manifest(page)
    start = lines.index(f"# {op.title()} 1 image(s) from this library to another one.")
    block = lines[start:]
    stop = block.index(f"STOP{op}")
    assert block[stop - 1] == h
    assert block[stop - 2].startswith(f"{op} ")
    assert block[stop - 2].endswith(" -> update/this/path/to/your/desired/destination/library")
    assert block[1] == ('# TODO: Before running this file, replace the path after "->" below '
                        'with the')
    warned = any("MOVE DELETES THEM" in ln for ln in block[:stop])
    assert warned == (op == "MOVE")
