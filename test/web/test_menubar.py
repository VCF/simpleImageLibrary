"""WebSIL tests: the context menu's menu bar (WEB-43): the gear and its menu,
Open in new tab, and Select.

The test library's images are plasma.png (Animal/Dog), animated.gif (Meme)
and transparent.png (Animal/Cat, Meme); see MANIFEST in conftest.py.
"""

import pytest
from selenium.webdriver.common.keys import Keys

from test_audio import open_audio
from test_audio import tile as audio_tile
from test_audio_page import file_id
from test_menu import open_menu, queued, tile
from test_selection import modifier_click, opened, selected_hashes, toast_says
from test_view import open_on
from test_websil import image_hash


def gear_items(page):
    """What the gear menu lists, with lines between groups.

    Args:
        page: The WebSIL fixture, with the gear menu open.

    Returns:
        list[str]: Each entry's label ('SILCOPY', 'Copy ID'), or '---'.
    """
    return page.driver.execute_script(
        "return [...document.querySelectorAll('#tmGearMenu > button, #tmGearMenu > hr')]"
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
    page.el(f"#tmGearMenu button[data-tag='{label}']").click()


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


@pytest.mark.req("WEB-43", "WEB-24")
def test_the_bar_holds_three_icons_of_one_size_by_the_name_box(page):
    opened(page)
    open_menu(page, tile(page, image_hash(page, "Animal/Dog")))
    sizes = page.driver.execute_script(
        "const r = (e) => e.getBoundingClientRect();"
        "const bs = [...document.querySelectorAll('#tmBar button')];"
        "return {ids: bs.map((b) => b.id),"
        " svgs: bs.map((b) => [r(b.querySelector('svg')).width, r(b.querySelector('svg')).height]),"
        " lefts: bs.map((b) => r(b).left), heights: bs.map((b) => r(b).height),"
        " name: [r(document.getElementById('tmName')).height,"
        "        r(document.getElementById('tmName')).left]}")
    assert sizes["ids"] == ["tmGear", "tmOpen", "tmSelect"]
    assert len({tuple(s) for s in sizes["svgs"]}) == 1
    assert sizes["lefts"] == sorted(sizes["lefts"])
    # About the name box's height, and the name box to their right
    assert all(abs(h - sizes["name"][0]) <= 4 for h in sizes["heights"])
    assert sizes["name"][1] > sizes["lefts"][-1]
    assert [page.el(f"#{i}").get_attribute("data-tip") for i in sizes["ids"]] == [
        "SIL utility actions", "Open image in new tab", "Select"]
    # The menu still opens with the tag box focused
    assert active_id(page) == "tmInput"


@pytest.mark.req("WEB-43", "WEB-27")
def test_the_gear_lists_the_operations_then_remove_then_copy_id(page):
    opened(page)
    open_menu(page, tile(page, image_hash(page, "Animal/Dog")))
    open_gear(page)
    assert page.el("#tmGear").get_attribute("aria-expanded") == "true"
    assert page.el("#tmGearMenu .gh").text == "SIL utility actions: this image"
    assert gear_items(page) == [
        "SILMAKEGIF", "SILCOPY", "SILMOVE", "SILREFETCH", "---", "SILREMOVE", "---", "Copy ID"]
    notes = [b.find_element("css selector", ".n").text
             for b in page.all("#tmGearMenu button")]
    assert notes[1] == "SIL: copy to another library"
    color = lambda t: page.driver.execute_script(  # noqa: E731
        "return getComputedStyle(document.querySelector("
        "`#tmGearMenu button[data-tag='${arguments[0]}'] .t`)).color", t)
    assert color("SILCOPY") == color("SILMOVE") != color("SILREMOVE")
    assert color("SILREMOVE") != color("Copy ID")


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
    assert page.el("#tmGearMenu .gh").text == "SIL utility actions: this image only"
    gear_pick(page, "SILCOPY")
    assert "Queued: copy this image to another library" in toast_says(page, "Queued")
    page.wait(lambda d: not page.visible("#tagMenu"))
    assert [(p["op"], p["hashes"]) for p in queued(page)] == [("COPY", [cat])]
    # The selection is untouched
    assert sorted(selected_hashes(page)) == sorted([dog, cat])


@pytest.mark.req("WEB-43", "WEB-27")
def test_refetch_from_the_gear_asks_for_shrink(page):
    opened(page)
    h = image_hash(page, "Animal/Dog")
    open_menu(page, tile(page, h))
    open_gear(page)
    gear_pick(page, "SILREFETCH")
    page.wait(lambda d: page.el("#refetchDlg").get_attribute("open") is not None)
    page.el("#rfShrink").send_keys("250")
    page.el("#rfForm button[value=ok]").click()
    toast_says(page, "Queued: download this image again from source")
    assert [(p["op"], p["hashes"], p["shrink"]) for p in queued(page)] == [("REFETCH", [h], "250")]


@pytest.mark.req("WEB-43", "WEB-27")
def test_the_gear_leaves_makegif_out_for_audio(page):
    open_audio(page)
    open_menu(page, audio_tile(page, "Alpha"))
    open_gear(page)
    assert page.el("#tmGearMenu .gh").text == "SIL utility actions: this audio file"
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
    assert not page.visible("#tagMenu")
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
