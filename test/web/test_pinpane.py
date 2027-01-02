"""WebSIL tests: the pinned tags pane beside the context menu (WEB-52), and
the recent tags without those pinned (WEB-25). Pinning from the tag tree is in
test_pins.py, and two tabs at once in test_tabs.py.

The test library's images are plasma.png (Animal/Dog), animated.gif (Meme)
and transparent.png (Animal/Cat, Meme), and it has the LINK alias
Funny -> Meme.
"""

import json

import pytest
from selenium.webdriver.common.action_chains import ActionChains
from selenium.webdriver.common.keys import Keys

from test_audio import tile as audio_tile
from test_audio_page import file_id, select
from test_menu import info_tags, menu_add, open_menu, queued, recent, tile
from test_selection import modifier_click, opened, toast_says
from test_view import open_on
from test_websil import image_hash

pytestmark = pytest.mark.req("WEB-52")


def with_pins(page, *tags, recents=(), library="lib"):
    """Open a library with tags pinned, as if before.

    Args:
        page: The WebSIL fixture.
        tags: Full paths to pin.
        recents: Recent tags, most recent first.
        library: The library's folder.

    Returns:
        WebSIL: The page, its images shown.
    """
    page.open(library=library)
    page.driver.execute_script(
        "const lib = window.SIL_DATA.library;"
        "localStorage.setItem('websil:pins:' + lib, arguments[0]);"
        "localStorage.setItem('websil:recent:' + lib, arguments[1]);",
        json.dumps(tags), json.dumps(list(recents)))
    page.open(library=library)
    page.wait(lambda d: page.all("#grid .tile"))
    return page


def pane(page):
    """The pinned tags pane's chips.

    Args:
        page: The WebSIL fixture, with the context menu open.

    Returns:
        list[tuple[str, str]]: (text, its color's class), in order.
    """
    return [tuple(c) for c in page.driver.execute_script(
        "return [...document.querySelectorAll('#pinChips button')]"
        ".map((b) => [b.textContent, b.className])")]


def chip(page, tag):
    """A pinned tag's chip.

    Args:
        page: The WebSIL fixture, with the context menu open.
        tag: The full path pinned.

    Returns:
        WebElement
    """
    return page.el(f"#pinChips button[data-tag='{tag}']")


def menu_on(page, *tags):
    """Open the context menu on the images with these tags.

    Args:
        page: The WebSIL fixture, opened.
        tags: One for each image; several are selected first.

    Returns:
        list[str]: The images' hashes.
    """
    found = [image_hash(page, t) for t in tags]
    if len(found) > 1:
        for h in found:
            modifier_click(page, tile(page, h), Keys.CONTROL)
    open_menu(page, tile(page, found[-1]))
    return found


def rect(page, css):
    """Where an element is drawn.

    Args:
        page: The WebSIL fixture, opened.
        css: CSS selector.

    Returns:
        dict: left, top, right, bottom, width and height, in pixels.
    """
    return page.driver.execute_script(
        "return document.querySelector(arguments[0]).getBoundingClientRect().toJSON()", css)


def menu_at(page, x, y):
    """Open the context menu on the first image with the pointer at a place.

    Args:
        page: The WebSIL fixture, opened.
        x: Pixels from the window's left.
        y: Pixels from the window's top.

    Returns:
        None
    """
    page.driver.execute_script(
        "arguments[0].dispatchEvent(new MouseEvent('contextmenu', { bubbles: true,"
        " cancelable: true, clientX: arguments[1], clientY: arguments[2] }))",
        page.all("#grid .tile img")[0], x, y)
    page.wait(lambda d: page.visible("#tagMenu"))


def escape(page):
    """Press Escape.

    Args:
        page: The WebSIL fixture, opened.

    Returns:
        None
    """
    ActionChains(page.driver).send_keys(Keys.ESCAPE).perform()


# --- The pane and its chips -----------------------------------------------


@pytest.mark.req("WEB-24")
def test_the_pane_is_beside_the_menu_as_tall_and_sorted(page):
    with_pins(page, "zebra", "Meme", "Animal/Dog", "apple")
    menu_on(page, "Animal/Dog")
    assert page.el("#pinHead").text == "Pinned tags"
    assert [t for t, _ in pane(page)] == ["apple", "Dog", "Meme", "zebra"]
    menu, beside = rect(page, "#tagMenu"), rect(page, "#pinPane")
    assert beside["left"] > menu["right"]
    assert abs(beside["top"] - menu["top"]) < 1
    assert abs(beside["height"] - menu["height"]) < 1
    escape(page)
    page.wait(lambda d: not page.visible("#tagMenu"))
    assert not page.visible("#pinPane")


def test_there_is_no_pane_without_pins(page):
    opened(page)
    menu_on(page, "Animal/Dog")
    assert not page.visible("#pinPane")


@pytest.mark.parametrize("pins,shown", [
    (["Animal/Dog", "Toy/dog", "Animal/Cat"], ["Animal/Dog", "Cat", "Toy/dog"]),
    (["A/X/Dog", "B/X/Dog", "B/Y/Dog"], ["A/X/Dog", "B/X/Dog", "Y/Dog"]),
    (["Dog", "Animal/Dog"], ["Animal/Dog", "Dog"]),
])
def test_same_names_show_as_many_levels_as_tell_them_apart(page, pins, shown):
    with_pins(page, *pins)
    menu_on(page, "Meme")
    assert [t for t, _ in pane(page)] == shown


def test_a_tooltip_gives_the_full_path_and_an_alias_s_target(page):
    with_pins(page, "Animal/Dog", "Funny", "SILCOPY")
    menu_on(page, "Animal/Dog")
    assert chip(page, "Animal/Dog").get_attribute("title") == "Animal/Dog"
    assert chip(page, "Funny").get_attribute("title") == "Funny → Meme"
    assert chip(page, "SILCOPY").get_attribute("title") == "SILCOPY\nSIL: copy to another library"


def test_a_pin_not_in_the_library_is_dashed_until_queued(page):
    with_pins(page, "Newt/Red", "Newt", "Animal")
    menu_on(page, "Animal/Dog")
    assert pane(page) == [("Animal", ""), ("Newt", "missing"), ("Red", "missing")]
    assert chip(page, "Newt/Red").value_of_css_property("border-style") == "dashed"
    assert chip(page, "Newt/Red").get_attribute("title") == (
        "Newt/Red\nThis tag isn't in the library. A click would create it")
    chip(page, "Newt/Red").click()
    # Its parent comes with it
    assert pane(page) == [("Animal", ""), ("Newt", ""), ("Red", "adding")]
    assert chip(page, "Newt/Red").get_attribute("title") == "Newt/Red"


# --- Colors and clicks ----------------------------------------------------


@pytest.mark.req("WEB-23", "WEB-24")
def test_a_click_toggles_the_tag_and_leaves_the_menu_open(page):
    with_pins(page, "Animal/Dog", "Meme")
    [h] = menu_on(page, "Animal/Dog")
    assert pane(page) == [("Dog", "has"), ("Meme", "")]
    chip(page, "Animal/Dog").click()
    assert "Queued: remove Animal/Dog from this image" in toast_says(page, "Queued")
    chip(page, "Meme").click()
    assert "Queued: add Meme to this image" in toast_says(page, "add Meme")
    assert pane(page) == [("Dog", "removing"), ("Meme", "adding")]
    assert queued(page) == [{"op": "UNTAG", "tags": ["Animal/Dog"], "hashes": [h]},
                            {"op": "TAG", "tags": ["Meme"], "hashes": [h]}]
    chip(page, "Animal/Dog").click()
    assert "Unqueued: remove Animal/Dog from this image" in toast_says(page, "Unqueued: remove")
    chip(page, "Meme").click()
    assert "Unqueued: add Meme to this image" in toast_says(page, "Unqueued: add")
    assert pane(page) == [("Dog", "has"), ("Meme", "")]
    assert queued(page) == []
    assert page.visible("#tagMenu") and page.visible("#pinPane")


def test_images_that_differ_are_counted_and_a_click_adds_to_the_rest(page):
    with_pins(page, "Meme", "Animal/Dog", "Toy")
    gif, cat, dog = menu_on(page, "Meme", "Animal/Cat", "Animal/Dog")
    assert pane(page) == [("Dog 1/3", ""), ("Meme 2/3", ""), ("Toy", "missing")]
    chip(page, "Meme").click()
    assert "Queued: add Meme to this image" in toast_says(page, "Queued")
    assert queued(page) == [{"op": "TAG", "tags": ["Meme"], "hashes": [dog]}]
    # All will have it, but not all alike: uncolored, and a click removes it
    assert pane(page)[1] == ("Meme 3/3", "")
    chip(page, "Meme").click()
    assert sorted(queued(page)[0]["hashes"]) == sorted([gif, cat])
    assert queued(page)[0]["op"] == "UNTAG"
    assert pane(page)[1] == ("Meme 0/3", "")


def test_an_alias_toggles_the_tag_it_stands_for(page):
    with_pins(page, "Funny", "Meme")
    menu_on(page, "Meme")
    assert pane(page) == [("Funny", "has"), ("Meme", "has")]
    chip(page, "Funny").click()
    assert pane(page) == [("Funny", "removing"), ("Meme", "removing")]


@pytest.mark.req("WEB-33")
def test_a_field_tag_is_colored_by_its_rule_and_its_tooltip_previews_it(page):
    rule = "By/@Artist"
    with_pins(page, rule, library="audio")
    menu_at(page, 300, 300)
    assert pane(page) == [("@Artist", "")]
    title = chip(page, rule).get_attribute("title")
    assert title.startswith(f"{rule}, filled in by SIL from each file:")
    chip(page, rule).click()
    assert pane(page) == [("@Artist", "adding")]
    chip(page, rule).click()
    assert pane(page) == [("@Artist", "")]


@pytest.mark.req("WEB-27")
def test_an_operation_is_colored_once_queued_for_all(page):
    with_pins(page, "SILCOPY", "SILREMOVE")
    cat, dog = menu_on(page, "Animal/Cat", "Animal/Dog")
    assert pane(page) == [("SILCOPY", ""), ("SILREMOVE", "")]
    chip(page, "SILCOPY").click()
    assert "Queued: copy 2 images to another library" in toast_says(page, "Queued")
    chip(page, "SILREMOVE").click()
    assert pane(page) == [("SILCOPY", "op"), ("SILREMOVE", "remove")]
    chip(page, "SILREMOVE").click()
    assert "Unqueued: remove 2 images from the library" in toast_says(page, "Unqueued")
    assert pane(page) == [("SILCOPY", "op"), ("SILREMOVE", "")]
    assert [(p["op"], sorted(p["hashes"])) for p in queued(page)] == [("COPY", sorted([cat, dog]))]


@pytest.mark.req("WEB-27", "WEB-43")
def test_an_operation_queued_for_some_has_a_count(page):
    with_pins(page, "SILCOPY")
    menu_on(page, "Animal/Cat", "Animal/Dog")
    # The gear menu acts on the image clicked alone; the chip follows it
    page.el("#tmGear").click()
    page.el("#tmGearMenu button.e[data-tag='SILCOPY']").click()
    assert pane(page) == [("SILCOPY 1/2", "")]
    chip(page, "SILCOPY").click()
    assert "(1 already queued)" in toast_says(page, "already")
    assert pane(page) == [("SILCOPY", "op")]


@pytest.mark.req("WEB-27")
def test_a_gif_export_leaves_audio_out(page):
    with_pins(page, "SILMAKEGIF", library="audio")
    open_menu(page, audio_tile(page, "Alpha"))
    chip(page, "SILMAKEGIF").click()
    assert "images only, not audio" in toast_says(page, "SILMAKEGIF")
    assert pane(page) == [("SILMAKEGIF", "")]
    assert queued(page) == []
    escape(page)
    page.wait(lambda d: not page.visible("#tagMenu"))
    # With an image selected too, only the image counts
    select(page, "Alpha")
    select(page, "")
    open_menu(page, audio_tile(page, "Alpha"))
    assert page.el("#tmHead").text == "Add a tag to 2 selected files"
    chip(page, "SILMAKEGIF").click()
    assert pane(page) == [("SILMAKEGIF", "op")]
    assert queued(page)[0]["hashes"] == [file_id(page, "png")]
    chip(page, "SILMAKEGIF").click()
    assert "Unqueued: export 1 image as GIF" in toast_says(page, "Unqueued")
    assert queued(page) == []


def test_the_info_line_follows_the_pane(page):
    with_pins(page, "Meme", "Animal/Dog")
    open_on(page, "Animal/Dog")
    open_menu(page, page.el("#lbMedia img"))
    chip(page, "Meme").click()
    assert [(t, "adding" in c) for t, c, _ in info_tags(page)] == [
        ("Animal/Dog", False), ("Meme", True)]
    assert pane(page) == [("Dog", "has"), ("Meme", "adding")]
    assert page.visible("#tagMenu")


# --- What closes the menu, and the focus ----------------------------------


def test_a_click_takes_the_focus_but_keeps_text_typed(page):
    with_pins(page, "Meme")
    [h] = menu_on(page, "Animal/Dog")
    page.el("#tmName").clear()
    page.el("#tmName").send_keys("Rex")
    page.el("#tmInput").send_keys("An")
    page.wait(lambda d: page.visible("#complete"))
    chip(page, "Meme").click()
    page.wait(lambda d: not page.visible("#complete"))
    assert page.driver.execute_script("return document.activeElement.matches('input')") is False
    assert page.el("#tmInput").get_attribute("value") == "An"
    assert page.el("#tmName").get_attribute("value") == "Rex"
    # A click outside both closes both, and queues the name
    ActionChains(page.driver).move_to_element(page.el("#count")).click().perform()
    page.wait(lambda d: not page.visible("#tagMenu"))
    assert not page.visible("#pinPane")
    assert [p["op"] for p in queued(page)] == ["TAG", "NAME"]
    assert queued(page)[1]["hashes"] == [h]


def test_a_click_between_the_chips_closes_nothing(page):
    with_pins(page, "Meme")
    menu_on(page, "Animal/Dog")
    page.el("#pinHead").click()
    page.el("#pinChips").click()
    assert page.visible("#tagMenu") and page.visible("#pinPane")


def test_escape_closes_the_menu_from_a_chip_and_the_tag_box_still_does(page):
    with_pins(page, "Meme")
    menu_on(page, "Animal/Dog")
    chip(page, "Meme").click()
    escape(page)
    page.wait(lambda d: not page.visible("#tagMenu"))
    menu_on(page, "Animal/Dog")
    menu_add(page, "Fresh")
    assert not page.visible("#pinPane")


@pytest.mark.req("WEB-43")
def test_the_gear_menu_is_over_the_pane_and_a_press_there_closes_it(page):
    with_pins(page, "Meme")
    menu_on(page, "Animal/Dog")
    page.el("#tmGear").click()
    assert page.visible("#tmGearMenu")
    z = [int(page.el(c).value_of_css_property("z-index")) for c in ("#pinPane", "#tagMenu")]
    assert z[0] < z[1]
    page.el("#pinChips").click()
    assert not page.visible("#tmGearMenu")
    assert page.visible("#tagMenu")


# --- Layout ---------------------------------------------------------------


def chips_fit(page):
    """Whether the pane shows every chip without scrolling.

    Args:
        page: The WebSIL fixture, with the pane open.

    Returns:
        bool
    """
    return page.driver.execute_script(
        "const b = document.getElementById('pinChips'); return b.scrollHeight <= b.clientHeight")


def test_the_pane_widens_to_show_every_chip(page):
    with_pins(page, "Meme")
    menu_at(page, 200, 300)
    narrow = rect(page, "#pinPane")["width"]
    with_pins(page, *[f"Word number {n}" for n in range(40)])
    menu_at(page, 200, 300)
    wide = rect(page, "#pinPane")
    assert wide["width"] > narrow
    assert chips_fit(page)
    # No wider than it needs to be
    page.driver.execute_script(
        "const p = document.getElementById('pinPane');"
        " p.style.width = p.offsetWidth - 1 + 'px'")
    assert not chips_fit(page)


def test_the_menu_moves_left_to_make_room_for_the_pane(page):
    with_pins(page, *[f"Word number {n}" for n in range(40)])
    width = page.driver.execute_script("return window.innerWidth")
    menu_at(page, width - 20, 300)
    menu, beside = rect(page, "#tagMenu"), rect(page, "#pinPane")
    assert menu["left"] >= 8
    assert menu["right"] < beside["left"]
    assert beside["right"] <= width - 7


def test_too_many_pins_scroll_in_a_pane_as_wide_as_the_window_allows(page):
    with_pins(page, *[f"A rather longer tag name {n}" for n in range(400)])
    width = page.driver.execute_script("return window.innerWidth")
    menu_at(page, 500, 300)
    assert rect(page, "#tagMenu")["left"] == 8
    assert abs(rect(page, "#pinPane")["right"] - (width - 8)) <= 1
    assert not chips_fit(page)
    assert page.el("#pinChips").value_of_css_property("overflow-y") == "auto"


def test_a_long_name_widens_the_pane_to_be_shown_whole(page):
    with_pins(page, "Pulling a Sled Across the Frozen Tundra in Winter")
    menu_at(page, 200, 300)
    assert page.driver.execute_script(
        "const b = document.querySelector('#pinChips button');"
        " return b.scrollWidth <= b.clientWidth")


# --- Recent tags ----------------------------------------------------------


@pytest.mark.req("WEB-25")
def test_pinned_tags_are_left_out_of_fifteen_recent_ones(page):
    with_pins(page, "T01", "t03", recents=[f"T{n:02}" for n in range(20)])
    menu_on(page, "Animal/Dog")
    assert [t for t, _ in recent(page)] == ["T00", "T02"] + [f"T{n:02}" for n in range(4, 17)]


@pytest.mark.req("WEB-25")
def test_pinning_an_alias_leaves_out_the_tag_it_stands_for(page):
    with_pins(page, "Funny", recents=["Meme", "Funny", "Other"])
    menu_on(page, "Animal/Dog")
    assert [t for t, _ in recent(page)] == ["Other"]


@pytest.mark.req("WEB-25")
def test_recent_tags_all_pinned_say_so(page):
    with_pins(page, "Meme", recents=["Meme"])
    menu_on(page, "Animal/Dog")
    assert page.el("#tmRecent .none").text == "Your recent tags are all pinned"


@pytest.mark.req("WEB-25")
def test_a_tag_added_by_its_chip_is_recent_once_unpinned(page):
    with_pins(page, "Meme", "Toy", recents=["Other"])
    menu_on(page, "Animal/Dog")
    chip(page, "Meme").click()
    assert [t for t, _ in recent(page)] == ["Other"]
    page.el("#pinClear").click()
    page.el("#pinDlg .primary").click()
    page.wait(lambda d: not page.visible("#pinPane"))
    assert recent(page) == [("Meme", True), ("Other", False)]


@pytest.mark.req("WEB-25")
def test_the_last_hundred_recent_tags_are_kept(page):
    with_pins(page, recents=[f"T{n:03}" for n in range(100)])
    menu_on(page, "Animal/Dog")
    menu_add(page, "Newest")
    kept = page.driver.execute_script(
        "return JSON.parse(localStorage.getItem('websil:recent:' + window.SIL_DATA.library))")
    assert kept == ["Newest"] + [f"T{n:03}" for n in range(99)]


# --- Clearing -------------------------------------------------------------


@pytest.mark.parametrize("how", ["button", "escape", "enter"])
def test_clearing_asks_first_and_cancel_has_the_focus(page, how):
    with_pins(page, "Meme", "Toy")
    menu_on(page, "Animal/Dog")
    assert page.el("#pinClear").get_attribute("title") == "Clear all pinned tags"
    page.el("#pinClear").click()
    page.wait(lambda d: page.el("#pinDlg").is_displayed())
    assert page.el("#pinAsk").text == "Are you sure?"
    assert page.el("#pinDlg p").text == "This will clear the pinned tags menu"
    assert [b.text for b in page.all("#pinDlg button")] == ["Cancel", "Clear Pinned Tags menu"]
    assert page.driver.switch_to.active_element.text == "Cancel"
    if how == "button":
        page.el("#pinCancel").click()
    else:
        k = Keys.ESCAPE if how == "escape" else Keys.ENTER
        ActionChains(page.driver).send_keys(k).perform()
    page.wait(lambda d: not page.el("#pinDlg").is_displayed())
    # Only the dialog closed
    assert page.visible("#tagMenu")
    assert [t for t, _ in pane(page)] == ["Meme", "Toy"]


@pytest.mark.parametrize("pins,says", [
    (["Meme"], "Unpinned 1 tag"),
    (["Meme", "Toy"], "Unpinned 2 tags"),
])
def test_clearing_unpins_every_tag_and_leaves_the_menu_open(page, pins, says):
    with_pins(page, *pins)
    menu_on(page, "Animal/Dog")
    page.el("#pinClear").click()
    page.el("#pinDlg .primary").click()
    page.wait(lambda d: not page.visible("#pinPane"))
    assert toast_says(page, "Unpinned") == says
    assert page.visible("#tagMenu")
    assert page.driver.execute_script(
        "return localStorage.getItem('websil:pins:' + window.SIL_DATA.library)") == "[]"
    escape(page)
    page.wait(lambda d: not page.visible("#tagMenu"))
