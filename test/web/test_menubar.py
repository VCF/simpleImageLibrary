"""WebSIL tests: the context menu's menu bar (WEB-43): the gear and its menu,
Open in new tab, and Select.

The test library's images are plasma.png (Animal/Dog), animated.gif (Meme)
and transparent.png (Animal/Cat, Meme); see MANIFEST in conftest.py.
"""

import pytest
from selenium.webdriver.common.action_chains import ActionChains
from selenium.webdriver.common.keys import Keys

from test_audio import open_audio
from test_audio import tile as audio_tile
from test_audio_page import file_id
from test_menu import info_tag_button, info_tags, open_menu, queued, tile
from test_selection import modifier_click, opened, selected_hashes, toast_says, type_tags
from test_video import open_video
from test_view import open_on
from test_websil import image_hash, pending_manifest

# The gear menu's names, by entry (WEB-43)
NAMES = {
    "SILMAKEGIF": "Export Image", "SILCOPY": "Copy to Other Library",
    "SILMOVE": "Move to Other Library", "SILREFETCH": "Refetch From Source",
    "SILREMOVE": "Delete From Library", "Copy ID": "Copy ID"}


def gear_items(page):
    """What the gear menu lists, with lines between groups.

    Args:
        page: The WebSIL fixture, with the gear menu open.

    Returns:
        list[str]: Each entry's label ('SILCOPY', 'Copy ID'), or '---'.
    """
    return page.driver.execute_script(
        "return [...document.querySelectorAll('#tmGearMenu > .gi > button.e, #tmGearMenu > hr')]"
        ".map((e) => e.tagName === 'HR' ? '---' : e.dataset.tag)")


def open_gear(page):
    """Click the gear and wait for its menu.

    Args:
        page: The WebSIL fixture, with the context menu open.

    Returns:
        None
    """
    page.el("#tmGear").click()
    page.wait(lambda d: page.visible("#tmGearMenu"))


def gear_pick(page, label):
    """Click an entry of the gear menu.

    Args:
        page: The WebSIL fixture, with the gear menu open.
        label: eg 'SILCOPY' or 'Copy ID'.

    Returns:
        None
    """
    page.el(f"#tmGearMenu button.e[data-tag='{label}']").click()


def active_id(page):
    """The focused element's id, or for a gear menu entry its label.

    Args:
        page: The WebSIL fixture.

    Returns:
        str
    """
    return page.driver.execute_script(
        "const a = document.activeElement; return a.dataset.tag || a.id")


def stub_clipboard(page, works):
    """Stand in for the clipboard, which a headless browser may not allow.

    Args:
        page: The WebSIL fixture, opened.
        works: Whether a copy succeeds; window.__copied gets the text.

    Returns:
        None
    """
    page.driver.execute_script(
        "const works = arguments[0]; window.__copied = null;"
        "Object.defineProperty(navigator, 'clipboard', {configurable: true, value: {"
        " writeText: (t) => works ? (window.__copied = t, Promise.resolve())"
        "                         : Promise.reject(new Error('denied'))}});"
        "document.execCommand = () => false;", works)


@pytest.mark.req("WEB-43", "WEB-24", "WEB-45")
def test_the_bar_holds_four_icons_of_one_size_over_the_name_box(page):
    opened(page)
    open_menu(page, tile(page, image_hash(page, "Animal/Dog")))
    sizes = page.driver.execute_script(
        "const r = (e) => e.getBoundingClientRect();"
        "const bs = [...document.querySelectorAll('#tmBar .ib')];"
        "return {ids: bs.map((b) => b.id),"
        " svgs: bs.map((b) => [r(b.querySelector('svg')).width, r(b.querySelector('svg')).height]),"
        " lefts: bs.map((b) => r(b).left), heights: bs.map((b) => r(b).height),"
        " tops: bs.map((b) => r(b).top), bottom: Math.max(...bs.map((b) => r(b).bottom)),"
        " name: [r(document.getElementById('tmName')).height,"
        "        r(document.getElementById('tmName')).top]}")
    assert sizes["ids"] == ["tmGear", "tmOpen", "tmSelect", "tmBookmark"]
    assert len({tuple(s) for s in sizes["svgs"]}) == 1
    assert sizes["lefts"] == sorted(sizes["lefts"])
    # About the name box's height, in one row, and the name box below them
    assert all(abs(h - sizes["name"][0]) <= 4 for h in sizes["heights"])
    assert len(set(sizes["tops"])) == 1
    assert sizes["name"][1] >= sizes["bottom"]
    assert [page.el(f"#{i}").get_attribute("data-tip") for i in sizes["ids"]] == [
        "SIL utility actions", "Open image in new tab", "Select",
        "Update URL with SIL settings and this image"]
    # The menu still opens with the tag box focused
    assert active_id(page) == "tmInput"


def gear_tip(page, label):
    """Hover over a gear menu entry, and read the tooltip shown beside it.

    Args:
        page: The WebSIL fixture, with the gear menu open.
        label: eg 'SILCOPY'.

    Returns:
        dict: 'text', 'wide' (whether it wraps, as the tree menu's info
        texts), and 'beside' (whether it clears the gear menu sideways).
    """
    ActionChains(page.driver).move_to_element(
        page.el(f"#tmGearMenu button.e[data-tag='{label}']")).perform()
    page.wait(lambda d: page.visible("#tooltip"))
    return page.driver.execute_script(
        "const t = document.getElementById('tooltip'), r = t.getBoundingClientRect(),"
        " g = document.getElementById('tmGearMenu').getBoundingClientRect();"
        "return {text: t.textContent, wide: t.classList.contains('wide')"
        " && getComputedStyle(t).whiteSpace !== 'nowrap',"
        " beside: r.left >= g.right || r.right <= g.left}")


@pytest.mark.req("WEB-43", "WEB-27")
def test_the_gear_lists_the_operations_by_name_then_remove_then_copy_id(page):
    opened(page)
    open_menu(page, tile(page, image_hash(page, "Animal/Dog")))
    open_gear(page)
    assert page.el("#tmGear").get_attribute("aria-expanded") == "true"
    assert page.el("#tmGearMenu .gh").text == "Add SIL utility actions to manifest:"
    assert gear_items(page) == [
        "SILMAKEGIF", "SILCOPY", "SILMOVE", "SILREFETCH", "---", "SILREMOVE", "---", "Copy ID"]
    assert [b.text for b in page.all("#tmGearMenu button.e")] == [
        NAMES[t] for t in gear_items(page) if t != "---"]
    color = lambda t: page.driver.execute_script(  # noqa: E731
        "return getComputedStyle(document.querySelector("
        "`#tmGearMenu button.e[data-tag='${arguments[0]}']`)).color", t)
    assert color("SILCOPY") == color("SILMOVE") != color("SILREMOVE")
    assert color("SILREMOVE") != color("Copy ID")
    # Nothing is queued, so no arrows
    assert not page.all("#tmGearMenu button.undo")


@pytest.mark.req("WEB-43")
@pytest.mark.parametrize("label, starts", [
    ("SILMAKEGIF", "Queues a SILMAKEGIF manifest operation to export this image as a GIF file"),
    ("SILCOPY", "Queues a SILCOPY manifest operation to copy this file and its tags into a"),
    ("SILMOVE", "Queues a SILMOVE manifest operation to move this file and its tags"),
    ("SILREFETCH", "Queues a SILREFETCH manifest operation to freshly import this file"),
    ("SILREMOVE", "Queues a SILREMOVE manifest operation to delete this file from the library."),
    ("Copy ID", "Copy SIL's internal hexadecimal ID to the clipboard")])
def test_each_gear_entry_has_a_wrapped_tooltip_beside_the_menu(page, label, starts):
    opened(page)
    open_menu(page, tile(page, image_hash(page, "Animal/Dog")))
    open_gear(page)
    tip = gear_tip(page, label)
    assert tip["text"].startswith(starts)
    assert tip["wide"] and tip["beside"]
    # It goes with the gear menu
    page.el("#tmGear").click()
    page.wait(lambda d: not page.visible("#tooltip"))


@pytest.mark.req("WEB-43")
def test_the_pointer_and_the_keys_mark_one_gear_entry_at_a_time(page):
    opened(page)
    open_menu(page, tile(page, image_hash(page, "Animal/Dog")))
    open_gear(page)
    marked = lambda: page.driver.execute_script(  # noqa: E731
        "const bg = (e) => getComputedStyle(e).backgroundColor,"
        " plain = bg(document.getElementById('tmGearMenu'));"
        "return [...document.querySelectorAll('#tmGearMenu .gi')]"
        ".filter((g) => bg(g) !== plain && bg(g) !== 'rgba(0, 0, 0, 0)')"
        ".map((g) => g.querySelector('button.e').dataset.tag)")
    # The first takes the focus as the menu opens
    assert marked() == ["SILMAKEGIF"]
    ActionChains(page.driver).move_to_element(
        page.el("#tmGearMenu button.e[data-tag='SILMOVE']")).perform()
    page.wait(lambda d: marked() == ["SILMOVE"])
    assert active_id(page) == "SILMOVE"
    page.driver.switch_to.active_element.send_keys(Keys.ARROW_DOWN)
    assert marked() == ["SILREFETCH"]


@pytest.mark.req("WEB-43")
def test_the_gear_says_export_video_for_a_video(page):
    open_video(page)
    open_menu(page, page.el("#grid .tile"))
    open_gear(page)
    assert page.el("#tmGearMenu button.e[data-tag='SILMAKEGIF']").text == "Export Video"
    assert gear_tip(page, "SILMAKEGIF")["text"] == (
        "Queues a SILMAKEGIF manifest operation to export this video as a GIF file")


@pytest.mark.req("WEB-43", "WEB-27")
def test_a_queued_operation_has_an_arrow_that_cancels_it(page):
    opened(page)
    dog, cat = image_hash(page, "Animal/Dog"), image_hash(page, "Animal/Cat")
    for h in (cat, dog):
        open_menu(page, tile(page, h))
        open_gear(page)
        gear_pick(page, "SILCOPY")
        toast_says(page, "Queued: copy this image")
        page.el("body").send_keys(Keys.ESCAPE)
        page.wait(lambda d: not page.visible("#tagMenu"))
    assert [(p["op"], p["hashes"]) for p in queued(page)] == [("COPY", [cat, dog])]
    open_menu(page, tile(page, dog))
    open_gear(page)
    [undo] = page.all("#tmGearMenu button.undo")
    row = page.driver.execute_script(
        "return arguments[0].closest('.gi').querySelector('button.e').dataset.tag", undo)
    assert row == "SILCOPY"
    assert undo.get_attribute("data-tip") == "Cancel the currently-queued SILCOPY request"
    # Before the name
    assert undo.rect["x"] < page.el("#tmGearMenu button.e[data-tag='SILCOPY']").rect["x"]
    # Picking it again queues nothing more
    gear_pick(page, "SILCOPY")
    toast_says(page, "Already queued: SILCOPY")
    assert [(p["op"], p["hashes"]) for p in queued(page)] == [("COPY", [cat, dog])]
    open_gear(page)
    page.el("#tmGearMenu button.undo").click()
    page.wait(lambda d: not page.all("#tmGearMenu button.undo"))
    # The other file stays queued, and both menus stay open
    assert [(p["op"], p["hashes"]) for p in queued(page)] == [("COPY", [cat])]
    assert page.visible("#tmGearMenu") and page.visible("#tagMenu")


@pytest.mark.req("WEB-43")
def test_the_gear_or_escape_closes_the_gear_menu_only(page):
    opened(page)
    open_menu(page, tile(page, image_hash(page, "Animal/Dog")))
    open_gear(page)
    page.el("#tmGear").click()
    page.wait(lambda d: not page.visible("#tmGearMenu"))
    assert page.visible("#tagMenu")
    assert page.el("#tmGear").get_attribute("aria-expanded") == "false"
    open_gear(page)
    page.driver.switch_to.active_element.send_keys(Keys.ESCAPE)
    page.wait(lambda d: not page.visible("#tmGearMenu"))
    assert page.visible("#tagMenu")
    assert active_id(page) == "tmGear"
    # Then Escape closes the context menu
    page.driver.switch_to.active_element.send_keys(Keys.ESCAPE)
    page.wait(lambda d: not page.visible("#tagMenu"))


@pytest.mark.req("WEB-43", "WEB-27")
def test_an_operation_from_the_gear_queues_for_the_file_clicked_only(page):
    opened(page)
    dog, cat = image_hash(page, "Animal/Dog"), image_hash(page, "Animal/Cat")
    modifier_click(page, tile(page, dog), Keys.CONTROL)
    modifier_click(page, tile(page, cat), Keys.CONTROL)
    open_menu(page, tile(page, cat))
    assert page.el("#tmHead").text == "Add a tag to 2 selected images"
    open_gear(page)
    gear_pick(page, "SILCOPY")
    assert "Queued: copy this image to another library" in toast_says(page, "Queued")
    # The gear menu closes, leaving the context menu open, its target kept
    page.wait(lambda d: not page.visible("#tmGearMenu"))
    assert page.visible("#tagMenu")
    assert page.el("#tmHead").text == "Add a tag to 2 selected images"
    assert active_id(page) == "tmGear"
    assert [(p["op"], p["hashes"]) for p in queued(page)] == [("COPY", [cat])]
    # The selection is untouched
    assert sorted(selected_hashes(page)) == sorted([dog, cat])


@pytest.mark.req("WEB-43", "WEB-27")
def test_refetch_from_the_gear_queues_at_once(page):
    opened(page)
    h = image_hash(page, "Animal/Dog")
    open_menu(page, tile(page, h))
    open_gear(page)
    gear_pick(page, "SILREFETCH")
    toast_says(page, "Queued: fetch this image again from source")
    assert [(p["op"], p["hashes"]) for p in queued(page)] == [("REFETCH", [h])]
    assert page.visible("#tagMenu")


@pytest.mark.req("WEB-43", "WEB-27")
def test_the_gear_leaves_makegif_out_for_audio(page):
    open_audio(page)
    open_menu(page, audio_tile(page, "Alpha"))
    open_gear(page)
    assert gear_items(page) == [
        "SILCOPY", "SILMOVE", "SILREFETCH", "---", "SILREMOVE", "---", "Copy ID"]


@pytest.mark.req("WEB-43")
@pytest.mark.parametrize("works, says", [(True, "Copied ID: "), (False, "Could not copy the ID: ")])
def test_copy_id_copies_the_files_id_and_says_so(page, works, says):
    opened(page)
    h = image_hash(page, "Animal/Dog")
    stub_clipboard(page, works)
    open_menu(page, tile(page, h))
    open_gear(page)
    gear_pick(page, "Copy ID")
    assert says + h in toast_says(page, says)
    assert not page.visible("#tmGearMenu")
    assert page.visible("#tagMenu")
    if works:
        assert page.driver.execute_script("return window.__copied") == h
    assert queued(page) == []


@pytest.mark.req("WEB-43")
def test_copy_id_of_an_audio_file_copies_its_id(page):
    open_audio(page)
    stub_clipboard(page, True)
    open_menu(page, audio_tile(page, "Alpha"))
    open_gear(page)
    gear_pick(page, "Copy ID")
    toast_says(page, "Copied ID")
    # Alpha is the library's FLAC file
    assert page.driver.execute_script("return window.__copied") == file_id(page, "flac")


@pytest.mark.req("WEB-43")
def test_the_keyboard_reaches_and_works_the_gear_menu(page):
    opened(page)
    h = image_hash(page, "Animal/Dog")
    open_menu(page, tile(page, h))
    page.el("#tmGear").send_keys(Keys.ENTER)
    page.wait(lambda d: page.visible("#tmGearMenu"))
    assert active_id(page) == "SILMAKEGIF"
    el = page.driver.switch_to.active_element
    el.send_keys(Keys.ARROW_UP)
    assert active_id(page) == "Copy ID"
    for want in ("SILMAKEGIF", "SILCOPY", "SILMOVE"):
        page.driver.switch_to.active_element.send_keys(Keys.ARROW_DOWN)
        assert active_id(page) == want
    page.driver.switch_to.active_element.send_keys(Keys.ENTER)
    toast_says(page, "Queued: move this image to another library")
    assert [(p["op"], p["hashes"]) for p in queued(page)] == [("MOVE", [h])]
    assert page.visible("#tagMenu") and not page.visible("#tmGearMenu")


@pytest.mark.req("WEB-43", "WEB-31")
def test_select_selects_the_file_clicked_and_keeps_the_menu(page):
    opened(page)
    dog = image_hash(page, "Animal/Dog")
    open_menu(page, tile(page, dog))
    sel = page.el("#tmSelect")
    plain = sel.value_of_css_property("background-color")
    sel.click()
    page.wait(lambda d: selected_hashes(page) == [dog])
    assert sel.get_attribute("aria-pressed") == "true"
    assert sel.get_attribute("data-tip") == "Unselect"
    assert sel.value_of_css_property("background-color") != plain
    # A first selection turns selection mode on; the menu stays, as it was
    assert page.visible("#selBar")
    assert page.visible("#tagMenu")
    assert page.el("#tmHead").text == "Add a tag to this image"
    sel.click()
    page.wait(lambda d: selected_hashes(page) == [])
    assert sel.get_attribute("aria-pressed") == "false"
    assert sel.get_attribute("data-tip") == "Select"
    assert page.visible("#tagMenu")


@pytest.mark.req("WEB-43")
def test_select_shows_a_selected_file_when_the_menu_opens(page):
    opened(page)
    dog, cat = image_hash(page, "Animal/Dog"), image_hash(page, "Animal/Cat")
    modifier_click(page, tile(page, dog), Keys.CONTROL)
    open_menu(page, tile(page, dog))
    assert page.el("#tmSelect").get_attribute("aria-pressed") == "true"
    page.el("body").send_keys(Keys.ESCAPE)
    page.wait(lambda d: not page.visible("#tagMenu"))
    open_menu(page, tile(page, cat))
    assert page.el("#tmSelect").get_attribute("aria-pressed") == "false"


@pytest.mark.req("WEB-43", "WEB-04")
def test_select_in_the_full_window_view_shows_in_its_info_line_at_once(page):
    h = open_on(page, "Animal/Dog")
    caption = lambda: [s.text for s in page.all("#lbCaption > span")]  # noqa: E731
    assert "selected" not in caption()
    open_menu(page, page.el("#lbMedia img"))
    page.el("#tmSelect").click()
    page.wait(lambda d: "selected" in caption())
    assert page.visible("#tagMenu")
    page.el("#tmSelect").click()
    page.wait(lambda d: "selected" not in caption())
    assert h not in selected_hashes(page)


@pytest.mark.req("WEB-43", "WEB-04")
def test_select_in_the_full_window_view_survives_the_grid_moving_behind_it(page):
    open_on(page, "Animal/Dog")
    open_menu(page, page.el("#lbMedia img"))
    # A first selection opens the selection bar, which can scroll the
    # grid hidden behind the view
    page.el("#tmSelect").click()
    page.driver.execute_script("document.querySelector('main').dispatchEvent(new Event('scroll'))")
    assert page.visible("#tagMenu")
    assert page.el("#tmSelect").get_attribute("aria-pressed") == "true"


@pytest.mark.req("WEB-43")
def test_select_in_the_grid_survives_the_selection_bar_opening(page):
    opened(page)
    open_menu(page, tile(page, image_hash(page, "Animal/Dog")))
    page.el("#tmSelect").click()
    page.wait(lambda d: page.visible("#selBar"))
    page.driver.execute_script("document.querySelector('main').dispatchEvent(new Event('scroll'))")
    assert page.visible("#tagMenu")


@pytest.mark.req("WEB-24", "WEB-43")
def test_open_in_new_tab_is_a_link_to_the_file_clicked(page):
    opened(page)
    h = image_hash(page, "Animal/Dog")
    open_menu(page, tile(page, h))
    link = page.el("#tmOpen")
    assert link.tag_name == "a"
    assert link.get_attribute("target") == "_blank"
    assert "noopener" in link.get_attribute("rel")
    # Named, so by its date tag's link, whose name a save offers
    day = page.driver.execute_script(
        "return window.SIL_DATA.images.find((i) => i[0] === arguments[0])[3]", h)
    href = link.get_attribute("href")
    assert href.endswith(f"/tags/Date/{day[:4]}/{day}/Spotted%20dog~2.png")
    # The link is there, and is the image
    size = page.driver.execute_async_script(
        "const done = arguments[1];"
        "fetch(arguments[0]).then((r) => r.ok ? r.blob() : null)"
        ".then((b) => done(b && b.size), () => done(null))", href)
    assert size == 417106


@pytest.mark.req("WEB-43")
def test_open_in_new_tab_uses_the_stored_file_without_a_name_or_a_date(page):
    opened(page)
    cat = image_hash(page, "Animal/Cat")
    open_menu(page, tile(page, cat))
    stored = f"/images/{cat[:2]}/{cat}.png"
    assert page.el("#tmOpen").get_attribute("href").endswith(stored)
    # A name only queued has no link yet
    page.el("#tmName").send_keys("Tabby", Keys.ENTER)
    page.wait(lambda d: not page.visible("#tagMenu"))
    open_menu(page, tile(page, cat))
    assert page.el("#tmName").get_attribute("value") == "Tabby"
    assert page.el("#tmOpen").get_attribute("href").endswith(stored)
    page.open(library="undated")
    page.wait_count("3")
    dog = image_hash(page, "Animal/Dog")
    open_menu(page, tile(page, dog))
    assert page.el("#tmOpen").get_attribute("href").endswith(f"/images/{dog[:2]}/{dog}.png")


@pytest.mark.req("WEB-43")
def test_open_in_new_tab_escapes_a_name_a_url_would_misread(page):
    page.open(library="percent")
    page.wait_count("3")
    open_menu(page, tile(page, image_hash(page, "Animal/Dog")))
    # As it is, the browser would read %25 as %
    assert page.el("#tmOpen").get_attribute("href").endswith("/50%2525%20Caf%C3%A9.png")


@pytest.mark.req("WEB-26")
def test_the_name_box_has_a_row_as_wide_as_the_menu(page):
    opened(page)
    open_menu(page, tile(page, image_hash(page, "Animal/Dog")))
    box = page.el("#tmName")
    assert box.get_attribute("placeholder") == "Optional name"
    before = box.rect
    widths = page.driver.execute_script(
        "const r = (id) => document.getElementById(id).getBoundingClientRect().width;"
        "return [r('tmName'), r('tmInput')]")
    assert abs(widths[0] - widths[1]) < 1
    # Focus no longer moves or widens it
    box.click()
    assert box.rect == before


@pytest.mark.req("WEB-27", "WEB-05")
@pytest.mark.parametrize("op, undo", [
    ("SILCOPY", "Don't copy to another library"), ("SILMOVE", "Don't move to another library"),
    ("SILREFETCH", "Don't fetch again from source"), ("SILMAKEGIF", "Don't export as GIF")])
def test_every_queued_operation_has_a_purple_chip_whose_cross_unqueues_it(page, op, undo):
    h = open_on(page, "Animal/Dog")
    open_menu(page, page.el("#lbMedia img"))
    open_gear(page)
    gear_pick(page, op)
    toast_says(page, "Queued")
    page.el("body").send_keys(Keys.ESCAPE)
    page.wait(lambda d: not page.visible("#tagMenu"))
    page.wait(lambda d: info_tags(page) == [(op, "lbtag op", "×"), ("Animal/Dog", "lbtag", "×")])
    style = page.driver.execute_script(
        "const c = document.querySelector('#lbCaption .lbtag.op');"
        "return [getComputedStyle(c).color, c.querySelector('button').title]")
    assert style[1] == undo
    # Purple: red and blue over green
    r, g, b = (int(x) for x in style[0][4:-1].split(",")[:3])
    assert r > g and b > g
    info_tag_button(page, op)
    page.wait(lambda d: info_tags(page) == [("Animal/Dog", "lbtag", "×")])
    assert queued(page) == []
    assert page.visible("#lightbox") and h


@pytest.mark.req("WEB-27")
def test_chips_follow_the_manifest_order_and_removal_stays_alarming(page):
    open_on(page, "Animal/Dog")
    for op in ("SILREMOVE", "SILREFETCH", "SILCOPY"):
        open_menu(page, page.el("#lbMedia img"))
        open_gear(page)
        gear_pick(page, op)
        toast_says(page, "Queued")
        page.el("body").send_keys(Keys.ESCAPE)
        page.wait(lambda d: not page.visible("#tagMenu"))
    page.wait(lambda d: len(info_tags(page)) == 4)
    assert [t[:2] for t in info_tags(page)[:3]] == [
        ("SILCOPY", "lbtag op"), ("SILREMOVE", "lbtag remove"), ("SILREFETCH", "lbtag op")]


@pytest.mark.req("WEB-27", "WEB-31")
def test_the_selection_bar_queues_an_operation_once_per_file(page):
    opened(page)
    dog, cat = image_hash(page, "Animal/Dog"), image_hash(page, "Animal/Cat")
    open_menu(page, tile(page, dog))
    open_gear(page)
    gear_pick(page, "SILREMOVE")
    toast_says(page, "Queued")
    page.el("body").send_keys(Keys.ESCAPE)
    page.wait(lambda d: not page.visible("#tagMenu"))
    for h in (dog, cat):
        modifier_click(page, tile(page, h), Keys.CONTROL)
    type_tags(page, typed="SILREMOVE")
    page.el("#addTagsBtn").click()
    toast_says(page, "1 already queued for SILREMOVE")
    assert [h for p in queued(page) for h in p["hashes"]] == [dog, cat]
    # And with every file queued, the toast says so
    for h in (dog, cat):
        modifier_click(page, tile(page, h), Keys.CONTROL)
    type_tags(page, typed="SILREMOVE")
    page.el("#addTagsBtn").click()
    toast_says(page, "Already queued: SILREMOVE")
    assert [h for p in queued(page) for h in p["hashes"]] == [dog, cat]
    lines = pending_manifest(page)
    assert lines.count(dog) == 1 and lines.count(cat) == 1
