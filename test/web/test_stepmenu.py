"""WebSIL tests: moving between images in the full window view with the context
menu open (WEB-24), to tag or name one after another.

The test library shows animated.gif (Meme), plasma.png (Animal/Dog) and
transparent.png (Animal/Cat, Meme), in that order. The first is named
'spotted dog', and the second 'Spotted dog~2'.
"""

import pytest
from selenium.webdriver.common.action_chains import ActionChains
from selenium.webdriver.common.keys import Keys

from test_audio import tile as audio_tile
from test_bookmark import menu_bookmark
from test_chipmenu import chip_menu
from test_keepdupe import h as keep_hash, open_keep
from test_fields import rows
from test_keys import play_alpha
from test_menu import open_menu, queued, recent
from test_pinpane import chip, pane, rect, with_pins
from test_player import player
from test_selection import toast_says
from test_view import shown_hash, wait_placed
from test_websil import image_hash

pytestmark = pytest.mark.req("WEB-24")

GIF, DOG, CAT = 0, 1, 2
FORWARD = [Keys.PAGE_DOWN, Keys.ARROW_RIGHT, Keys.ARROW_DOWN]
BACK = [Keys.PAGE_UP, Keys.ARROW_LEFT, Keys.ARROW_UP]
ARROWS = [Keys.ARROW_RIGHT, Keys.ARROW_DOWN, Keys.ARROW_LEFT, Keys.ARROW_UP]


def press(page, *keys):
    """Press keys wherever the focus is.

    Args:
        page: The WebSIL fixture, opened.
        keys: Keys or text, in turn.

    Returns:
        None
    """
    for k in keys:
        ActionChains(page.driver).send_keys(k).perform()


def view_menu(page, at=GIF, pins=("Meme",), recents=()):
    """Open the context menu in the full window view.

    Args:
        page: The WebSIL fixture.
        at: The image's position, eg DOG.
        pins: Tags pinned.
        recents: Recent tags, most recent first.

    Returns:
        list[str]: Every image's hash, in the order shown.
    """
    with_pins(page, *pins, recents=recents)
    hashes = [image_hash(page, t) for t in ("Meme", "Animal/Dog", "Animal/Cat")]
    page.el(f"#grid .tile img[src*='{hashes[at]}']").click()
    wait_placed(page, hashes[at])
    open_menu(page, page.el("#lbMedia"))
    return hashes


def unfocus(page):
    """Take the focus out of the menu's text boxes, changing nothing.

    Args:
        page: The WebSIL fixture, with the menu open.

    Returns:
        None
    """
    page.driver.execute_script("document.activeElement.blur()")


def name_box(page):
    """The text in the menu's name box.

    Args:
        page: The WebSIL fixture, with the menu open.

    Returns:
        str
    """
    return page.el("#tmName").get_attribute("value")


def type_name(page, text):
    """Type over the text in the menu's name box.

    Args:
        page: The WebSIL fixture, with the menu open.
        text: The name.

    Returns:
        None
    """
    page.el("#tmName").click()
    page.el("#tmName").send_keys(Keys.CONTROL, "a")
    press(page, text)


def names(page):
    """The names queued.

    Args:
        page: The WebSIL fixture, opened.

    Returns:
        list[tuple[str, list[str]]]: (name, hashes), in queue order.
    """
    return [(p["name"], p["hashes"]) for p in queued(page) if p["op"] == "NAME"]


# --- The keys -------------------------------------------------------------

@pytest.mark.req("WEB-04")
@pytest.mark.parametrize("forward, back", zip(FORWARD, BACK))
def test_the_keys_step_and_stop_at_either_end(page, forward, back):
    hashes = view_menu(page)
    unfocus(page)
    seen = []
    for k in (back, forward, forward, forward, back):
        press(page, k)
        seen.append(hashes.index(shown_hash(page)))
        assert page.visible("#tagMenu") and page.visible("#pinPane")
    assert seen == [GIF, DOG, CAT, CAT, DOG]


@pytest.mark.parametrize("box", ["#tmInput", "#tmName"])
def test_in_a_text_box_only_page_up_and_page_down_step(page, box):
    hashes = view_menu(page, DOG)
    page.el(box).click()
    press(page, *ARROWS)
    assert shown_hash(page) == hashes[DOG]
    press(page, Keys.PAGE_DOWN)
    assert shown_hash(page) == hashes[CAT]
    press(page, Keys.PAGE_UP, Keys.PAGE_UP)
    assert shown_hash(page) == hashes[GIF]
    # The focus stays, to go on typing
    assert page.driver.execute_script("return '#' + document.activeElement.id") == box


@pytest.mark.parametrize("mod", ["ctrlKey", "altKey", "metaKey"])
def test_keys_with_ctrl_alt_or_cmd_are_left_to_the_browser(page, mod):
    hashes = view_menu(page)
    left = page.driver.execute_script(
        "return document.getElementById('tmInput').dispatchEvent(new KeyboardEvent('keydown',"
        " {key: 'PageDown', [arguments[0]]: true, bubbles: true, cancelable: true}))", mod)
    assert left and shown_hash(page) == hashes[GIF]


def test_the_keys_do_not_step_in_the_grid(page):
    with_pins(page, "Meme")
    open_menu(page, page.all("#grid .tile img")[0])
    link = page.el("#tmOpen").get_attribute("href")
    press(page, Keys.PAGE_DOWN)
    unfocus(page)
    press(page, Keys.PAGE_DOWN, Keys.ARROW_RIGHT)
    assert page.visible("#tagMenu") and not page.visible("#lightbox")
    assert page.el("#tmOpen").get_attribute("href") == link


@pytest.mark.req("WEB-43", "WEB-52")
def test_the_gear_menu_chip_menu_and_dialogs_keep_the_keys(page):
    hashes = view_menu(page, DOG)
    # All one way, so that no step is undone by another
    keys = [Keys.PAGE_DOWN, Keys.ARROW_RIGHT, Keys.ARROW_DOWN]
    page.el("#tmGear").click()
    press(page, *keys)
    assert page.visible("#tmGearMenu") and shown_hash(page) == hashes[DOG]
    press(page, Keys.ESCAPE)
    chip_menu(page, chip(page, "Meme"))
    press(page, *keys)
    assert page.visible("#chipMenu") and shown_hash(page) == hashes[DOG]
    press(page, Keys.ESCAPE)
    page.el("#pinClear").click()
    press(page, *keys)
    assert shown_hash(page) == hashes[DOG]
    press(page, Keys.ESCAPE)
    assert page.visible("#tagMenu")
    press(page, Keys.PAGE_DOWN)
    assert shown_hash(page) == hashes[CAT]


@pytest.mark.req("WEB-39")
def test_up_and_down_step_with_the_player_open(page):
    play_alpha(page)
    audio_tile(page, "").click()
    page.wait(lambda d: page.all("#lbMedia img"))
    image = shown_hash(page)
    open_menu(page, page.el("#lbMedia"))
    assert page.el("#tmHead").text == "Add a tag to this image"
    unfocus(page)
    press(page, Keys.ARROW_UP)
    assert shown_hash(page) != image
    assert page.el("#tmHead").text == "Add a tag to this audio file"
    assert page.el("#tmOpen").get_attribute("data-tip") == "Open audio in new tab"
    press(page, Keys.ARROW_DOWN)
    assert shown_hash(page) == image
    assert player(page)["volume"] == 1


# --- The menu follows -----------------------------------------------------

@pytest.mark.req("WEB-52", "WEB-25")
def test_the_tags_follow_the_image_shown(page):
    view_menu(page, pins=("Meme", "Animal/Dog"), recents=("Animal/Cat",))
    was = [rect(page, c) for c in ("#tagMenu", "#pinPane")]
    assert pane(page) == [("Dog", ""), ("Meme", "has")]
    assert recent(page) == [("Animal/Cat", False)]
    press(page, Keys.PAGE_DOWN)
    assert pane(page) == [("Dog", "has"), ("Meme", "")]
    press(page, Keys.PAGE_DOWN)
    assert pane(page) == [("Dog", ""), ("Meme", "has")]
    assert recent(page) == [("Animal/Cat", True)]
    assert [rect(page, c) for c in ("#tagMenu", "#pinPane")] == was


@pytest.mark.req("WEB-52")
def test_a_pinned_tag_is_given_to_one_image_after_another(page):
    hashes = view_menu(page, pins=("Fresh",))
    chip(page, "Fresh").click()
    # The click took the focus out of the tag box, so the arrows step
    press(page, Keys.ARROW_RIGHT)
    assert shown_hash(page) == hashes[DOG]
    assert pane(page) == [("Fresh", "")]
    # The chip keeps the focus, so the keyboard alone can go on
    press(page, Keys.ENTER, Keys.ARROW_RIGHT)
    assert shown_hash(page) == hashes[CAT]
    assert [(p["op"], p["tags"], h) for p in queued(page) for h in p["hashes"]] == [
        ("TAG", ["Fresh"], hashes[GIF]), ("TAG", ["Fresh"], hashes[DOG])]
    press(page, Keys.ARROW_LEFT)
    assert pane(page) == [("Fresh", "adding")]


@pytest.mark.req("WEB-43", "WEB-45")
def test_the_menu_bar_follows_the_image_shown(page):
    hashes = view_menu(page)
    page.el("#tmSelect").click()
    assert page.el("#tmSelect").get_attribute("aria-pressed") == "true"
    press(page, Keys.PAGE_DOWN)
    assert page.el("#tmOpen").get_attribute("href").endswith("/Spotted%20dog~2.png")
    assert page.el("#tmSelect").get_attribute("aria-pressed") == "false"
    assert f"file={hashes[DOG]}" in menu_bookmark(page)


@pytest.mark.req("WEB-50", "WEB-51")
def test_the_similar_sorts_entries_follow_and_act_on_the_image_shown(page):
    open_keep(page)
    order = page.driver.execute_script(
        "return [...document.querySelectorAll('#grid .tile img')].map((i) => i.src)")
    at = {n: next(i for i, src in enumerate(order) if keep_hash(n) in src)
          for n in ("Owl New", "Lone Old")}
    page.el(f"#grid .tile img[src*='{keep_hash('Lone Old')}']").click()
    page.wait(lambda d: page.visible("#lightbox"))
    open_menu(page, page.el("#lbMedia"))
    assert not page.visible("#tmKeep") and not page.visible("#tmNotDupes")
    steps = at["Owl New"] - at["Lone Old"]
    press(page, *[Keys.PAGE_DOWN if steps > 0 else Keys.PAGE_UP] * abs(steps))
    assert shown_hash(page) == keep_hash("Owl New")
    assert page.visible("#tmKeep") and page.visible("#tmNotDupes")
    # Taller now, and still whole in the window
    assert rect(page, "#tagMenu")["bottom"] <= page.driver.execute_script("return innerHeight")
    page.el("#tmKeepBtn").click()
    assert queued(page)[0]["op"] == "REMOVE"
    assert queued(page)[0]["hashes"] == [keep_hash("Owl Old")]


# --- Text typed -----------------------------------------------------------

@pytest.mark.req("WEB-26")
def test_a_name_typed_is_queued_for_the_image_left(page):
    hashes = view_menu(page)
    type_name(page, "Alpha")
    press(page, Keys.PAGE_DOWN)
    assert names(page) == [("Alpha", [hashes[GIF]])]
    assert shown_hash(page) == hashes[DOG] and name_box(page) == "Spotted dog"
    # Shown selected, so typing replaces it
    press(page, "Beta", Keys.PAGE_UP)
    assert names(page) == [("Alpha", [hashes[GIF]]), ("Beta", [hashes[DOG]])]
    assert name_box(page) == "Alpha"
    press(page, "Gamma", Keys.PAGE_DOWN)
    assert names(page) == [("Beta", [hashes[DOG]]), ("Gamma", [hashes[GIF]])]
    # Passing through queues nothing, and Escape discards only what is typed
    press(page, "Lost", Keys.ESCAPE)
    assert not page.visible("#tagMenu")
    assert names(page) == [("Beta", [hashes[DOG]]), ("Gamma", [hashes[GIF]])]


@pytest.mark.req("WEB-26")
def test_a_refused_name_stops_the_step(page):
    hashes = view_menu(page)
    type_name(page, "CON")
    press(page, Keys.PAGE_DOWN)
    toast_says(page, "Name not queued: Windows reserves the name CON")
    assert shown_hash(page) == hashes[GIF] and name_box(page) == "CON"
    assert page.visible("#tagMenu") and not queued(page)


@pytest.mark.req("WEB-26")
def test_a_name_typed_waits_at_the_end(page):
    hashes = view_menu(page, CAT)
    type_name(page, "Omega")
    press(page, Keys.PAGE_DOWN)
    assert shown_hash(page) == hashes[CAT] and name_box(page) == "Omega"
    assert not queued(page)


@pytest.mark.req("WEB-25")
def test_text_in_the_tag_box_stays_with_the_entry_marked(page):
    hashes = view_menu(page)

    def marked():
        return page.driver.execute_script(
            "return document.querySelector('#complete [aria-selected=true] span').textContent")

    press(page, "Animal")
    page.wait(lambda d: page.visible("#complete"))
    first = marked()
    press(page, Keys.ARROW_DOWN)
    picked = marked()
    assert picked != first
    press(page, Keys.PAGE_DOWN)
    assert shown_hash(page) == hashes[DOG]
    assert page.el("#tmInput").get_attribute("value") == "Animal"
    assert page.visible("#complete") and marked() == picked
    press(page, Keys.ENTER)
    assert not page.visible("#tagMenu")
    assert [(p["tags"], p["hashes"]) for p in queued(page)] == [([picked], [hashes[DOG]])]


@pytest.mark.req("WEB-33")
def test_a_field_tags_preview_in_the_list_follows_the_image(page):
    play_alpha(page)
    audio_tile(page, "").click()
    page.wait(lambda d: page.all("#lbMedia img"))
    open_menu(page, page.el("#lbMedia"))
    press(page, "@Artist")
    page.wait(lambda d: page.visible("#complete"))
    image = rows(page)
    press(page, Keys.PAGE_UP)
    page.wait(lambda d: page.all("#lbMedia .lbaudio"))
    audio = rows(page)
    assert audio != image and "→" in audio[0][1]
    press(page, Keys.PAGE_DOWN)
    assert rows(page) == image
