"""WebSIL tests: the chip menu (WEB-52), from right-clicking a tag's chip or a
recent tag. Two tabs at once are in test_tabs.py.

The test library's images are plasma.png (Animal/Dog), animated.gif (Meme)
and transparent.png (Animal/Cat, Meme), and it has the LINK alias
Funny -> Meme.
"""

import pytest
from selenium.webdriver.common.action_chains import ActionChains
from selenium.webdriver.common.actions.action_builder import ActionBuilder
from selenium.webdriver.common.keys import Keys

from test_audio import tile as audio_tile
from test_menu import LONG, hover_recent, info_tags, menu_add, open_menu, queued, recent, tile
from test_pinpane import chip, escape, menu_on, pane, rect, with_pins
from test_pins import saved_pins
from test_selection import modifier_click, opened, toast_says, type_tags
from test_view import caption, key, open_on
from test_websil import image_hash

pytestmark = pytest.mark.req("WEB-52")

FILTER, SELBAR, INFO = "#filterChips .chip", "#tagChips .chip", "#lbCaption .lbtag"


def chip_menu(page, element):
    """Right-click a chip and wait for its menu.

    Args:
        page: The WebSIL fixture.
        element: The chip, or a recent tag.

    Returns:
        tuple[str, list[str]]: The menu's header, its lines separated by
        newlines, and its entries.
    """
    ActionChains(page.driver).context_click(element).perform()
    page.wait(lambda d: page.visible("#chipMenu"))
    return page.el("#chipHead").text, entries(page)


def entries(page):
    """The open chip menu's entries.

    Args:
        page: The WebSIL fixture, with the chip menu open.

    Returns:
        list[str]
    """
    return [b.text for b in page.all("#chipMenu button") if b.is_displayed()]


def pick(page, label):
    """Click one of the chip menu's entries, which closes it.

    Args:
        page: The WebSIL fixture, with the chip menu open.
        label: The entry's text.

    Returns:
        None
    """
    [b] = [b for b in page.all("#chipMenu button") if b.text == label]
    b.click()
    assert not page.visible("#chipMenu")


def tag_el(page, css, tag):
    """The chip for a tag.

    Args:
        page: The WebSIL fixture.
        css: Selector of the chips to look in.
        tag: Its full path.

    Returns:
        WebElement
    """
    return page.el(f"{css}[data-tag='{tag}']")


def save_queue(page, queue):
    """Save a queue, for the page to take up when next opened.

    Args:
        page: The WebSIL fixture, opened.
        queue: The queue entries.

    Returns:
        None
    """
    page.driver.execute_script(
        "localStorage.setItem('websil:' + window.SIL_DATA.library, JSON.stringify(arguments[0]));",
        {"pending": queue})


def default_kept(page, element, shift=False):
    """Whether a right-click is left to the browser's own menu.

    Sent as an event, as the browser's own menu would stay open.

    Args:
        page: The WebSIL fixture.
        element: What is right-clicked.
        shift: Whether Shift is held.

    Returns:
        bool
    """
    return page.driver.execute_script(
        "return arguments[0].dispatchEvent(new MouseEvent('contextmenu',"
        " { bubbles: true, cancelable: true, shiftKey: arguments[1] }))", element, shift)


def see_through(page):
    """Let clicks through the chip menu, as it may lie over what a test clicks.

    Args:
        page: The WebSIL fixture, with the chip menu open.

    Returns:
        None
    """
    page.driver.execute_script(
        "document.querySelector('#chipMenu').style.pointerEvents = 'none'")


def click_corner(page):
    """Click the window's lower left corner, outside every menu.

    Args:
        page: The WebSIL fixture.

    Returns:
        None
    """
    actions = ActionBuilder(page.driver)
    tall = page.driver.execute_script("return innerHeight")
    actions.pointer_action.move_to_location(3, tall - 3).click()
    actions.perform()


# --- The info line --------------------------------------------------------


@pytest.mark.req("WEB-05")
def test_an_info_line_tag_is_changed_and_kept(page):
    h = open_on(page, "Animal/Dog")
    dog = (INFO, "Animal/Dog")
    assert chip_menu(page, tag_el(page, *dog)) == (
        "Animal/Dog", ["Remove this tag", "Pin this tag"])
    pick(page, "Remove this tag")
    assert toast_says(page, "Queued") == "Queued: remove Animal/Dog from this image"
    assert queued(page) == [{"op": "UNTAG", "tags": ["Animal/Dog"], "hashes": [h]}]
    assert info_tags(page) == [("Animal/Dog", "lbtag gone", "↺")]
    assert chip_menu(page, tag_el(page, *dog))[1] == ["Keep this tag", "Pin this tag"]
    pick(page, "Keep this tag")
    assert queued(page) == []
    assert info_tags(page) == [("Animal/Dog", "lbtag", "×")]
    # The view is still open, and its keys still work
    assert page.visible("#lightbox") and not page.visible("#tagMenu")


@pytest.mark.req("WEB-05")
def test_an_info_line_tag_queued_to_be_added_is_unqueued(page):
    open_on(page, "Animal/Dog")
    open_menu(page, page.el("#lbMedia img"))
    menu_add(page, "Fresh")
    assert chip_menu(page, tag_el(page, INFO, "Fresh")) == (
        "Fresh", ["Don't add this tag", "Pin this tag"])
    pick(page, "Don't add this tag")
    assert queued(page) == []
    assert info_tags(page) == [("Animal/Dog", "lbtag", "×")]


@pytest.mark.req("WEB-05")
def test_an_info_line_tag_is_pinned_and_unpinned(page):
    open_on(page, "Animal/Dog")
    chip_menu(page, page.el(INFO))
    pick(page, "Pin this tag")
    assert toast_says(page, "inned") == "Pinned: Animal/Dog"
    assert saved_pins(page) == ["Animal/Dog"]
    assert chip_menu(page, page.el(INFO))[1] == ["Remove this tag", "Unpin this tag"]
    pick(page, "Unpin this tag")
    assert toast_says(page, "Unpinned") == "Unpinned: Animal/Dog"
    assert saved_pins(page) == []
    assert queued(page) == []


@pytest.mark.req("WEB-05", "WEB-27")
@pytest.mark.parametrize("op,tag,undo", [
    ("COPY", "SILCOPY", "Don't copy to another library"),
    ("REMOVE", "SILREMOVE", "Don't remove from the library"),
])
def test_an_info_line_operation_is_unqueued_or_pinned(page, op, tag, undo):
    opened(page)
    h = image_hash(page, "Animal/Dog")
    save_queue(page, [{"op": op, "tags": [], "hashes": [h]}])
    open_on(page, "Animal/Dog")
    assert chip_menu(page, tag_el(page, INFO, tag)) == (tag, [undo, "Pin this tag"])
    pick(page, "Pin this tag")
    assert saved_pins(page) == [tag]
    chip_menu(page, tag_el(page, INFO, tag))
    pick(page, undo)
    assert "Unqueued" in toast_says(page, "Unqueued")
    assert queued(page) == []


@pytest.mark.req("WEB-33")
def test_a_queued_field_tag_is_pinned_as_its_rule(page):
    rule = "By/@Artist"
    with_pins(page, rule, library="audio")
    open_menu(page, audio_tile(page, "Alpha"))
    chip(page, rule).click()
    escape(page)
    page.wait(lambda d: not page.visible("#tagMenu"))
    audio_tile(page, "Alpha").click()
    page.wait(lambda d: page.visible("#lightbox"))
    [shown] = [t for t, cls, _ in info_tags(page) if "field" in cls]
    assert shown != rule
    assert chip_menu(page, page.el(INFO + ".field")) == (
        rule, ["Don't add this tag", "Unpin this tag"])
    pick(page, "Unpin this tag")
    assert saved_pins(page) == []
    chip_menu(page, page.el(INFO + ".field"))
    pick(page, "Pin this tag")
    assert saved_pins(page) == [rule]


@pytest.mark.req("WEB-07")
def test_the_info_lines_menu_pauses_the_slideshow(page):
    open_on(page, "Animal/Dog")
    key(page, "s")
    page.wait(lambda d: "▶" in page.el("#lbCaption").text)
    assert not default_kept(page, page.el(INFO))
    assert page.visible("#chipMenu")
    assert not any("▶" in t for t in caption(page))
    escape(page)
    assert not page.visible("#chipMenu")
    # Space works the slideshow, not a button left with the focus
    key(page, " ")
    page.wait(lambda d: "▶" in page.el("#lbCaption").text)
    # Shift leaves the menu to the browser, and the slideshow alone
    assert default_kept(page, page.el(INFO), shift=True)
    assert "▶" in page.el("#lbCaption").text


@pytest.mark.req("WEB-05")
def test_the_rest_of_the_info_line_has_no_chip_menu(page):
    open_on(page, "Animal/Dog")
    assert default_kept(page, page.el("#lbCaption .help"))
    assert not page.visible("#chipMenu")


# --- Pinned chips and recent tags -----------------------------------------


@pytest.mark.req("WEB-24")
def test_a_pinned_chip_is_changed_or_unpinned_leaving_the_menu_open(page):
    with_pins(page, "Animal/Dog", "Meme")
    [h] = menu_on(page, "Animal/Dog")
    assert chip_menu(page, chip(page, "Meme")) == ("Meme", ["Add this tag", "Unpin this tag"])
    pick(page, "Add this tag")
    assert toast_says(page, "Queued") == "Queued: add Meme to this image"
    assert queued(page) == [{"op": "TAG", "tags": ["Meme"], "hashes": [h]}]
    assert pane(page) == [("Dog", "has"), ("Meme", "adding")]
    # Its chip goes from under it
    chip_menu(page, chip(page, "Meme"))
    pick(page, "Unpin this tag")
    assert pane(page) == [("Dog", "has")]
    assert recent(page) == [("Meme", True)]
    chip_menu(page, chip(page, "Animal/Dog"))
    pick(page, "Unpin this tag")
    assert not page.visible("#pinPane")
    assert page.visible("#tagMenu")
    assert saved_pins(page) == []


@pytest.mark.req("WEB-25")
def test_a_recent_tag_is_changed_or_pinned_leaving_the_menu_open(page):
    with_pins(page, recents=["Fresh", "Meme"])
    [h] = menu_on(page, "Meme")
    both = [b for b in page.all("#tmRecent button")]
    assert chip_menu(page, both[1])[1] == ["Remove this tag", "Pin this tag"]
    pick(page, "Remove this tag")
    assert page.visible("#tagMenu")
    assert recent(page) == [("Fresh", False), ("Meme", False)]
    assert queued(page) == [{"op": "UNTAG", "tags": ["Meme"], "hashes": [h]}]
    assert chip_menu(page, both[0])[1] == ["Add this tag", "Pin this tag"]
    pick(page, "Pin this tag")
    assert page.visible("#tagMenu")
    assert recent(page) == [("Meme", False)]
    assert pane(page) == [("Fresh", "missing")]


@pytest.mark.req("WEB-25")
def test_a_cut_recent_tag_shown_whole_still_has_its_menu(page):
    with_pins(page, recents=["Short", LONG])
    menu_on(page, "Animal/Dog")
    hover_recent(page, LONG)
    page.wait(lambda d: page.visible("#tmPop"))
    assert chip_menu(page, tag_el(page, "#tmRecent button", LONG))[0] == LONG
    assert not page.visible("#tmPop")


@pytest.mark.parametrize("name", ["Funny", "Animal/Dog"])
def test_the_header_gives_an_alias_s_target(page, name):
    with_pins(page, name)
    [h] = menu_on(page, "Animal/Dog")
    head, _ = chip_menu(page, chip(page, name))
    assert head == {"Funny": "Funny\n→ Meme", "Animal/Dog": "Animal/Dog"}[name]
    if name == "Funny":
        pick(page, "Add this tag")
        assert queued(page) == [{"op": "TAG", "tags": ["Funny"], "hashes": [h]}]


def test_several_images_that_differ_are_all_given_the_tag_or_none(page):
    with_pins(page, "Meme")
    dog, gif = menu_on(page, "Animal/Dog", "Meme")
    assert pane(page) == [("Meme 1/2", "")]
    assert chip_menu(page, chip(page, "Meme"))[1][0] == "Add this tag"
    pick(page, "Add this tag")
    assert queued(page) == [{"op": "TAG", "tags": ["Meme"], "hashes": [dog]}]
    # One has it, and the other has it queued
    assert pane(page) == [("Meme 2/2", "")]
    assert chip_menu(page, chip(page, "Meme"))[1][0] == "Remove this tag"
    pick(page, "Remove this tag")
    assert queued(page) == [{"op": "UNTAG", "tags": ["Meme"], "hashes": [gif]}]


@pytest.mark.req("WEB-27", "WEB-43")
def test_a_pinned_operation_has_the_gear_menus_name(page):
    with_pins(page, "SILCOPY")
    [h] = menu_on(page, "Animal/Dog")
    assert chip_menu(page, chip(page, "SILCOPY")) == (
        "SILCOPY", ["Copy to Other Library", "Unpin this tag"])
    pick(page, "Copy to Other Library")
    assert [(p["op"], p["hashes"]) for p in queued(page)] == [("COPY", [h])]
    assert chip_menu(page, chip(page, "SILCOPY"))[1][0] == "Don't copy to another library"
    pick(page, "Don't copy to another library")
    assert queued(page) == []
    assert page.visible("#tagMenu")


@pytest.mark.req("WEB-27")
def test_a_gif_export_s_entry_says_video_for_one(page):
    with_pins(page, "SILMAKEGIF", library="video")
    names = []
    for t in page.all("#grid .tile"):
        open_menu(page, t)
        names.append(chip_menu(page, chip(page, "SILMAKEGIF"))[1][0])
        escape(page)
        escape(page)
        page.wait(lambda d: not page.visible("#tagMenu"))
    assert sorted(names) == ["Export Image", "Export Video"]


@pytest.mark.req("WEB-27")
def test_a_gif_export_is_refused_for_audio(page):
    with_pins(page, "SILMAKEGIF", library="audio")
    open_menu(page, audio_tile(page, "Alpha"))
    chip_menu(page, chip(page, "SILMAKEGIF"))
    pick(page, "Export Image")
    assert toast_says(page, "SILMAKEGIF") == "SILMAKEGIF exports images only, not audio"
    assert queued(page) == []


# --- The filter box and selection bar -------------------------------------


@pytest.mark.req("WEB-19")
@pytest.mark.parametrize("settings,path", [
    ("tag=Animal", "Animal"),
    ("tag=!Animal/Dog", "Animal/Dog"),
    ("tag=%3DMeme", "Meme"),
    # Spelled as the library has it, though the filter holds any case
    ("tag=funny", "Funny"),
])
def test_a_filters_tag_is_pinned_alone(page, settings, path):
    opened(page, settings)
    before = page.chips()
    head, offered = chip_menu(page, page.el(FILTER))
    assert head.split("\n")[0] == path
    assert offered == ["Pin this tag"]
    pick(page, "Pin this tag")
    assert saved_pins(page) == [path]
    assert page.chips() == before
    assert chip_menu(page, page.el(FILTER))[1] == ["Unpin this tag"]


@pytest.mark.req("WEB-19", "WEB-47")
@pytest.mark.parametrize("settings", ["tag=Animal/*", "text=dog", "tag=Untagged"])
def test_patterns_text_and_reserved_tags_have_no_chip_menu(page, settings):
    page.open(settings)
    page.wait(lambda d: page.all(FILTER))
    assert default_kept(page, page.el(FILTER))
    assert not page.visible("#chipMenu")


@pytest.mark.req("WEB-31", "WEB-27")
def test_the_selection_bars_tags_and_operations_are_pinned_alone(page):
    opened(page)
    modifier_click(page, tile(page, image_hash(page, "Meme")), Keys.CONTROL)
    shown = type_tags(page, ["Animal/Dog", "Brand new", "SILCOPY", '"A title'])
    assert len(shown) == 4
    for t in ("Animal/Dog", "Brand new", "SILCOPY"):
        assert chip_menu(page, tag_el(page, SELBAR, t)) == (t, ["Pin this tag"])
        pick(page, "Pin this tag")
    assert saved_pins(page) == ["Animal/Dog", "Brand new", "SILCOPY"]
    assert queued(page) == []
    assert default_kept(page, page.el(SELBAR + ".title"))
    assert not page.visible("#chipMenu")


# --- Opening and closing --------------------------------------------------


@pytest.mark.parametrize("how", ["escape", "click"])
def test_closing_it_closes_nothing_else(page, how):
    with_pins(page, "Meme", recents=["Fresh"])
    menu_on(page, "Animal/Dog")
    page.el("#tmName").send_keys(" typed")
    chip_menu(page, chip(page, "Meme"))
    if how == "escape":
        escape(page)
    else:
        # A click that would otherwise pick the recent tag
        see_through(page)
        page.el("#tmRecent button").click()
    page.wait(lambda d: not page.visible("#chipMenu"))
    assert page.visible("#tagMenu") and page.visible("#pinPane")
    assert page.el("#tmName").get_attribute("value").endswith(" typed")
    assert queued(page) == []
    escape(page)
    page.wait(lambda d: not page.visible("#tagMenu"))


def test_a_click_outside_it_closes_no_menu_even_outside_them_all(page):
    with_pins(page, "Meme")
    menu_on(page, "Animal/Dog")
    chip_menu(page, chip(page, "Meme"))
    click_corner(page)
    page.wait(lambda d: not page.visible("#chipMenu"))
    assert page.visible("#tagMenu")
    click_corner(page)
    page.wait(lambda d: not page.visible("#tagMenu"))
    assert not page.visible("#lightbox")


@pytest.mark.req("WEB-05")
def test_a_click_outside_it_does_not_move_the_full_window_view(page):
    h = open_on(page, "Animal/Dog")
    chip_menu(page, page.el(INFO))
    page.el("#lbMedia").click()
    assert not page.visible("#chipMenu")
    assert page.el("#lbMedia").get_attribute("data-hash") == h
    chip_menu(page, page.el(INFO))
    escape(page)
    assert not page.visible("#chipMenu")
    assert page.visible("#lightbox")


def test_a_right_click_elsewhere_opens_the_menu_for_that(page):
    with_pins(page, "Animal/Dog", "Meme")
    menu_on(page, "Animal/Dog")
    chip_menu(page, chip(page, "Animal/Dog"))
    see_through(page)
    assert chip_menu(page, chip(page, "Meme"))[0] == "Meme"
    assert page.visible("#tagMenu")


@pytest.mark.req("WEB-43")
def test_it_closes_the_gear_menu(page):
    with_pins(page, "Meme")
    menu_on(page, "Animal/Dog")
    page.el("#tmGear").click()
    assert page.visible("#tmGearMenu")
    assert not default_kept(page, chip(page, "Meme"))
    assert page.visible("#chipMenu") and not page.visible("#tmGearMenu")


def test_keys_move_between_its_entries_and_pick(page):
    with_pins(page, "Meme")
    menu_on(page, "Animal/Dog")
    chip_menu(page, chip(page, "Meme"))

    def focused():
        return page.driver.switch_to.active_element.text

    assert focused() == "Add this tag"
    for k in (Keys.ARROW_DOWN, Keys.ARROW_UP, Keys.ARROW_UP):
        ActionChains(page.driver).send_keys(k).perform()
    assert focused() == "Unpin this tag"
    ActionChains(page.driver).send_keys(Keys.ENTER).perform()
    assert not page.visible("#chipMenu")
    assert page.visible("#tagMenu")
    assert saved_pins(page) == []


def test_it_stays_in_the_window_over_the_menus(page):
    with_pins(page, "Meme")
    menu_on(page, "Animal/Dog")
    page.driver.execute_script(
        "arguments[0].dispatchEvent(new MouseEvent('contextmenu', { bubbles: true,"
        " cancelable: true, clientX: innerWidth - 2, clientY: innerHeight - 2 }))",
        chip(page, "Meme"))
    at = rect(page, "#chipMenu")
    wide, tall = page.driver.execute_script("return [innerWidth, innerHeight]")
    assert at["right"] <= wide - 7 and at["bottom"] <= tall - 7
    escape(page)
    chip_menu(page, chip(page, "Meme"))
    # Nothing is drawn over it
    assert page.driver.execute_script(
        "const m = document.querySelector('#chipMenu'), r = m.getBoundingClientRect();"
        "return [[r.left + 4, r.top + 4], [r.right - 4, r.bottom - 4]]"
        ".every(([x, y]) => m.contains(document.elementFromPoint(x, y)))")


def test_shift_leaves_the_browsers_menu(page):
    with_pins(page, "Meme", recents=["Fresh"])
    menu_on(page, "Animal/Dog")
    assert default_kept(page, chip(page, "Meme"), shift=True)
    assert default_kept(page, page.el("#tmRecent button"), shift=True)
    assert not page.visible("#chipMenu")
