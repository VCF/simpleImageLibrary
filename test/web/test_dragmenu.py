"""WebSIL tests: dragging the context menu, and the pinned tags pane beside it,
out of the way (WEB-53).

The test library's images are plasma.png (Animal/Dog), animated.gif (Meme)
and transparent.png (Animal/Cat, Meme).
"""

import json

import pytest
from selenium.webdriver.common.action_chains import ActionChains
from selenium.webdriver.common.actions.action_builder import ActionBuilder
from selenium.webdriver.common.keys import Keys

from test_chipmenu import chip_menu
from test_menubar import open_gear
from test_pinpane import chip, escape, menu_at, menu_on, pane, rect, with_pins
from test_selection import opened
from test_stepmenu import GIF, press, unfocus, view_menu
from test_view import shown_hash

pytestmark = pytest.mark.req("WEB-53")

# The width of a part that drags which stays in the window
REACH = 40


def pointer(page, *steps):
    """Use the mouse, its button staying as it is between calls.

    Args:
        page: The WebSIL fixture, opened.
        steps: In turn, 'down', 'up', or a place (x, y) to move to, in
            pixels from the window's corner.

    Returns:
        None
    """
    actions = ActionBuilder(page.driver, duration=20)
    for s in steps:
        if s == "down":
            actions.pointer_action.pointer_down()
        elif s == "up":
            actions.pointer_action.pointer_up()
        else:
            actions.pointer_action.move_to_location(round(s[0]), round(s[1]))
    actions.perform()


def bar_spot(page):
    """A place on the menu bar that isn't on an icon.

    Args:
        page: The WebSIL fixture, with the context menu open.

    Returns:
        tuple[int, int]: x and y, near the left of its blank end, which is in
        the window wherever the menu is dragged to the right.
    """
    last, bar = rect(page, "#tmBookmark"), rect(page, "#tmBar")
    return round(last["right"] + 10), round(bar["top"] + bar["height"] / 2)


def head_spot(page):
    """A place on the pinned tags pane's header.

    Args:
        page: The WebSIL fixture, with the context menu and its pane open.

    Returns:
        tuple[int, int]: x and y, by the '×', so in the window wherever
        the menu is dragged to the left.
    """
    r = rect(page, "#pinClear")
    return round(r["left"] - 10), round(r["top"] + r["height"] / 2)


def bar_end(page):
    """A place at the right end of the menu bar.

    Args:
        page: The WebSIL fixture, with the context menu open.

    Returns:
        tuple[int, int]: x and y, in the window wherever a menu without pins is
        dragged to the left.
    """
    bar = rect(page, "#tmBar")
    return round(bar["right"] - 5), round(bar["top"] + bar["height"] / 2)


def drag(page, spot, dx, dy):
    """Drag from a place, and let go. The pointer stops at the window's edges.

    Args:
        page: The WebSIL fixture, opened.
        spot: Where to press, (x, y).
        dx: Pixels to the right.
        dy: Pixels down.

    Returns:
        None
    """
    wide, tall = window(page)
    x = max(0, min(spot[0] + dx, wide - 1))
    y = max(0, min(spot[1] + dy, tall - 1))
    pointer(page, spot, "down", ((spot[0] + x) / 2, (spot[1] + y) / 2), (x, y), "up")


def corner(page, css="#tagMenu"):
    """Where an element's top left corner is.

    Args:
        page: The WebSIL fixture, opened.
        css: CSS selector.

    Returns:
        tuple[int, int]: x and y, to the nearest pixel.
    """
    r = rect(page, css)
    return round(r["left"]), round(r["top"])


def window(page):
    """The window's size.

    Args:
        page: The WebSIL fixture, opened.

    Returns:
        tuple[int, int]: Width and height, in pixels.
    """
    return tuple(page.driver.execute_script("return [innerWidth, innerHeight]"))


def focused(page):
    """The focused element's id.

    Args:
        page: The WebSIL fixture, opened.

    Returns:
        str
    """
    return page.driver.execute_script("return document.activeElement.id")


def pins_elsewhere(page, *tags):
    """Change the pins as another tab would.

    Args:
        page: The WebSIL fixture, opened.
        tags: Every tag then pinned.

    Returns:
        None
    """
    page.driver.execute_script(
        "const key = 'websil:pins:' + window.SIL_DATA.library;"
        "localStorage.setItem(key, arguments[0]);"
        "dispatchEvent(new StorageEvent('storage', { key }));", json.dumps(tags))


# --- What drags it --------------------------------------------------------


@pytest.mark.req("WEB-43", "WEB-52")
@pytest.mark.parametrize("spot", [bar_spot, head_spot])
def test_the_menu_and_its_pane_move_as_one(page, spot):
    with_pins(page, "Meme", "Toy")
    menu_at(page, 500, 400)
    x, y = corner(page)
    px, py = corner(page, "#pinPane")
    drag(page, spot(page), 150, -60)
    assert corner(page) == (x + 150, y - 60)
    assert corner(page, "#pinPane") == (px + 150, py - 60)
    # Let go, it no longer follows the pointer
    pointer(page, (600, 500))
    assert corner(page) == (x + 150, y - 60)


def test_the_space_below_the_chips_drags_it(page):
    with_pins(page, "Meme")
    menu_at(page, 500, 400)
    x, y = corner(page)
    r = rect(page, "#pinPane")
    drag(page, (r["left"] + 30, r["bottom"] - 20), 90, 30)
    assert corner(page) == (x + 90, y + 30)


def test_it_is_dragged_by_its_bar_without_pins(page):
    opened(page)
    menu_at(page, 500, 400)
    x, y = corner(page)
    drag(page, bar_spot(page), -120, 45)
    assert corner(page) == (x - 120, y + 45)
    assert not page.visible("#pinPane")


@pytest.mark.parametrize("css", [
    "#tmSelect", "#pinClear", "#pinChips button", "#tmHead", "#tmRecent"])
def test_other_parts_do_not_drag_it(page, css):
    with_pins(page, "Meme", recents=["Animal/Dog"])
    menu_at(page, 500, 400)
    at = corner(page)
    r = rect(page, css)
    drag(page, (r["left"] + r["width"] / 2, r["top"] + r["height"] / 2), 80, 40)
    assert corner(page) == at


@pytest.mark.parametrize("button", [1, 2])
def test_only_the_left_button_drags_it(page, button):
    opened(page)
    menu_at(page, 500, 400)
    at = corner(page)
    x, y = bar_spot(page)
    actions = ActionBuilder(page.driver, duration=20)
    mouse = actions.pointer_action
    mouse.move_to_location(x, y).pointer_down(button=button)
    mouse.move_to_location(x + 80, y + 40).pointer_up(button=button)
    actions.perform()
    assert corner(page) == at


def test_the_panes_scrollbar_does_not_drag_it(page):
    with_pins(page, *(f"A tag with quite a long name to fill the pane {i}" for i in range(150)))
    menu_at(page, 500, 400)
    wide = page.driver.execute_script(
        "const b = document.getElementById('pinChips'); return b.offsetWidth - b.clientWidth")
    if not wide:
        pytest.skip("the browser's scrollbars take no room")
    at = corner(page)
    r = rect(page, "#pinChips")
    drag(page, (r["right"] - wide / 2, r["top"] + 20), 0, 60)
    assert corner(page) == at


def test_the_cursor_shows_what_drags_it(page):
    with_pins(page, "Meme")
    menu_at(page, 500, 400)
    for css, cursor in [("#tmBar", "move"), ("#pinPane", "move"), ("#pinHead", "move"),
                        ("#pinChips", "move"), ("#tmOpen", "pointer"), ("#tmGear", "pointer"),
                        ("#pinClear", "pointer"), ("#pinChips button", "pointer"),
                        ("#tmHead", "auto")]:
        assert page.el(css).value_of_css_property("cursor") == cursor, css


# --- Out of the window ----------------------------------------------------


@pytest.mark.parametrize("pins", [(), ("Meme", "Toy")])
def test_a_part_that_drags_it_stays_in_the_window(page, pins):
    with_pins(page, *pins)
    menu_at(page, 500, 400)
    wide, tall = window(page)
    left_end = head_spot if pins else bar_end
    drag(page, bar_spot(page), wide, tall)
    assert abs(rect(page, "#tmBookmark")["right"] - (wide - REACH)) < 1
    assert abs(rect(page, "#tmBar")["bottom"] - tall) < 1
    drag(page, bar_spot(page), -500, 0)
    drag(page, left_end(page), -wide, -tall)
    assert abs(rect(page, "#tmBar")["top"]) < 1
    if pins:
        assert abs(rect(page, "#pinClear")["left"] - REACH) < 1
        assert rect(page, "#tagMenu")["right"] < 0
    else:
        assert abs(rect(page, "#tmBar")["right"] - REACH) < 1
    # What is left in the window drags it back
    drag(page, left_end(page), 400, 200)
    assert corner(page)[0] > 0 and corner(page)[1] > 100


def test_wider_pins_do_not_bring_it_back(page):
    with_pins(page, "Meme")
    menu_at(page, 500, 400)
    drag(page, bar_spot(page), 700, 300)
    at = corner(page)
    was = rect(page, "#pinPane")
    assert was["right"] > window(page)[0] and was["bottom"] > window(page)[1]
    pins_elsewhere(page, "Meme", *(f"Another tag to pin {i}" for i in range(60)))
    page.wait(lambda d: len(pane(page)) == 61)
    assert rect(page, "#pinPane")["width"] > was["width"]
    assert corner(page) == at


def test_losing_the_pane_moves_it_only_into_reach(page):
    with_pins(page, "Meme")
    menu_at(page, 500, 400)
    drag(page, head_spot(page), -1000, 50)
    assert rect(page, "#tagMenu")["right"] < 0
    y = corner(page)[1]
    page.el("#pinClear").click()
    page.el("#pinDlg .primary").click()
    page.wait(lambda d: not page.visible("#pinPane"))
    assert abs(rect(page, "#tmBar")["right"] - REACH) < 1
    assert corner(page)[1] == y


def test_the_autocomplete_list_stays_in_the_window(page):
    opened(page)
    menu_at(page, 500, 400)
    page.el("#tmInput").click()
    drag(page, bar_spot(page), 1000, 0)
    press(page, "a")
    page.wait(lambda d: page.visible("#complete"))
    assert rect(page, "#complete")["right"] <= window(page)[0]


# --- How long it stays ----------------------------------------------------


@pytest.mark.req("WEB-24")
def test_it_stays_put_between_images_then_opens_at_the_pointer(page):
    hashes = view_menu(page, GIF)
    unfocus(page)
    first = corner(page)
    drag(page, head_spot(page), -700, 350)
    at = corner(page)
    assert at[0] < 0
    press(page, Keys.PAGE_DOWN)
    assert shown_hash(page) == hashes[1]
    assert corner(page) == at
    # A chip clicked too
    chip(page, "Meme").click()
    assert pane(page) == [("Meme", "adding")]
    assert corner(page) == at
    press(page, Keys.PAGE_UP)
    escape(page)
    page.wait(lambda d: not page.visible("#tagMenu"))
    ActionChains(page.driver).context_click(page.el("#lbMedia")).perform()
    page.wait(lambda d: page.visible("#tagMenu"))
    assert corner(page) == first


def test_opened_again_it_is_wholly_in_the_window(page):
    with_pins(page, "Meme")
    menu_at(page, 500, 400)
    drag(page, bar_spot(page), 900, 700)
    escape(page)
    wide, tall = window(page)
    menu_at(page, wide - 2, tall - 2)
    assert rect(page, "#pinPane")["right"] <= wide - 7
    assert rect(page, "#tagMenu")["bottom"] <= tall - 7


# --- What a drag leaves alone ---------------------------------------------


@pytest.mark.parametrize("box", ["tmName", "tmInput"])
@pytest.mark.parametrize("spot", [bar_spot, head_spot])
def test_the_focus_and_the_text_typed_stay(page, box, spot):
    with_pins(page, "Meme")
    menu_on(page, "Animal/Dog")
    page.el("#" + box).click()
    page.el("#" + box).send_keys(Keys.CONTROL, "a")
    press(page, "An")
    drag(page, spot(page), 60, 40)
    assert focused(page) == box
    press(page, "t")
    assert page.el("#" + box).get_attribute("value") == "Ant"


def test_a_drag_closes_the_gear_menu_and_the_autocomplete_list(page):
    with_pins(page, "Meme")
    menu_at(page, 500, 400)
    page.el("#tmInput").click()
    press(page, "anim")
    page.wait(lambda d: page.visible("#complete"))
    drag(page, bar_spot(page), 60, 40)
    assert not page.visible("#complete")
    # Typing more lists the tags again, by the box
    press(page, "a")
    page.wait(lambda d: page.visible("#complete"))
    assert corner(page, "#complete")[0] == corner(page, "#tmInput")[0]
    press(page, Keys.BACKSPACE * 5)
    open_gear(page)
    drag(page, head_spot(page), 60, 40)
    assert not page.visible("#tmGearMenu")
    assert page.visible("#tagMenu")


def test_with_the_chip_menu_open_a_press_only_closes_that(page):
    with_pins(page, "Meme")
    menu_at(page, 300, 400)
    at = corner(page)
    chip_menu(page, chip(page, "Meme"))
    drag(page, bar_spot(page), 60, 40)
    assert not page.visible("#chipMenu")
    assert page.visible("#tagMenu")
    assert corner(page) == at
    drag(page, bar_spot(page), 60, 40)
    assert corner(page) == (at[0] + 60, at[1] + 40)


@pytest.mark.req("WEB-24")
def test_escape_during_a_drag_closes_it_and_ends_the_drag(page):
    hashes = view_menu(page, GIF)
    x, y = bar_spot(page)
    pointer(page, (x, y), "down", (x + 50, y + 20))
    escape(page)
    page.wait(lambda d: not page.visible("#tagMenu"))
    # Letting go over the view is no click on it, which would move on
    pointer(page, (x + 90, y + 40), "up")
    assert shown_hash(page) == hashes[0]
    ActionChains(page.driver).context_click(page.el("#lbMedia")).perform()
    page.wait(lambda d: page.visible("#tagMenu"))
    at = corner(page)
    pointer(page, (x + 10, y + 10), (x + 70, y + 60))
    assert corner(page) == at
