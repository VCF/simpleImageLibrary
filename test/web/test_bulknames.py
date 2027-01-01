"""WebSIL tests: naming every selected image from the context menu (WEB-26).

The test library (see conftest.py) shows animated.gif (Meme, named
'spotted dog'), plasma.png (Animal/Dog, named 'Spotted dog') and
transparent.png (Animal/Cat, Meme, no name).
"""

import pytest
from selenium.webdriver.common.keys import Keys

from test_audio import open_audio
from test_audio_page import select
from test_keepdupe import h as keep_hash, menu_on, open_keep
from test_menu import menu_add, open_menu, queued, tile
from test_selection import hashes, modifier_click, opened, selected_hashes, toast_says
from test_tabs import deafen, save_queue, tabs  # noqa: F401 (tabs is a fixture)
from test_websil import pending_manifest

pytestmark = pytest.mark.req("WEB-26", "WEB-29")


def name_entry(h, name):
    """A queue entry naming one image.

    Args:
        h: The image's hash.
        name: The name, '' to remove it.

    Returns:
        dict
    """
    return {"op": "NAME", "tags": [], "hashes": [h], "name": name}


def names(page):
    """The names queued, by image.

    Args:
        page: The WebSIL fixture, opened.

    Returns:
        dict[str, str]: Name by hash. Fails if an entry holds more than one
        image, or an image has two, which older tabs couldn't read.
    """
    entries = [p for p in queued(page) if p["op"] == "NAME"]
    assert all(len(p["hashes"]) == 1 for p in entries)
    got = {p["hashes"][0]: p["name"] for p in entries}
    assert len(got) == len(entries)
    return got


def menu_on_selection(page, chosen, on=None):
    """Select images, and right-click one.

    Args:
        page: The WebSIL fixture, opened.
        chosen: Hashes of the images to select.
        on: The hash of the image to right-click, else the first selected.

    Returns:
        WebElement: The menu's name box.
    """
    for h in chosen:
        modifier_click(page, tile(page, h), Keys.CONTROL)
    open_menu(page, tile(page, on or chosen[0]))
    return page.el("#tmName")


def state(page):
    """What the menu's name box says.

    Args:
        page: The WebSIL fixture, with the menu open.

    Returns:
        tuple[str, str, str]: The line above it ('' when hidden), its text
        and its hint.
    """
    head, box = page.el("#tmNameHead"), page.el("#tmName")
    return (head.text if head.is_displayed() else "",
            box.get_attribute("value"), box.get_attribute("placeholder"))


def closed(page):
    """Wait for the menu to close.

    Args:
        page: The WebSIL fixture.

    Returns:
        None
    """
    page.wait(lambda d: not page.visible("#tagMenu"))


# --- What it shows ----------------------------------------------------------

@pytest.mark.req("WEB-24")
def test_the_line_above_the_box_says_how_many_it_names(page):
    opened(page)
    gif, dog, cat = hashes(page)
    box = menu_on_selection(page, [dog])
    assert state(page) == ("Update name for 1 selected image", "Spotted dog", "Optional name")
    # Under the menu bar, over the box
    head = page.el("#tmNameHead").rect
    bar = page.el("#tmBar").rect
    assert bar["y"] + bar["height"] <= head["y"]
    assert head["y"] + head["height"] <= box.rect["y"]
    box.send_keys(Keys.ESCAPE)
    menu_on_selection(page, [gif, cat], on=dog)
    assert state(page) == (
        "Update name for 3 selected images", "", "3 distinct titles in selection")


def test_an_image_outside_the_selection_is_named_alone(page):
    opened(page)
    gif, dog, cat = hashes(page)
    box = menu_on_selection(page, [gif, dog], on=cat)
    assert state(page) == ("", "", "Optional name")
    box.send_keys("Tabby", Keys.ENTER)
    closed(page)
    assert names(page) == {cat: "Tabby"}


def test_the_full_window_view_names_the_image_shown_even_if_selected(page):
    opened(page)
    gif, dog, cat = hashes(page)
    menu_on_selection(page, [gif, dog]).send_keys(Keys.ESCAPE)
    page.el("#selectBtn").click()
    tile(page, dog).click()
    page.wait(lambda d: page.visible("#lightbox"))
    page.el("body").send_keys("'")
    page.wait(lambda d: page.visible("#tagMenu"))
    assert state(page) == ("", "Spotted dog", "Optional name")
    page.el("#tmName").send_keys("Flan", Keys.ENTER)
    closed(page)
    assert names(page) == {dog: "Flan"}


def test_queued_names_count_as_the_images_names(page):
    opened(page)
    gif, dog, cat = hashes(page)
    save_queue(page, [name_entry(gif, "Rex"), name_entry(cat, "Rex")])
    opened(page)
    box = menu_on_selection(page, [gif, cat])
    assert state(page)[1:] == ("Rex", "Optional name")
    box.send_keys(Keys.ESCAPE)
    menu_on_selection(page, [dog])
    assert state(page)[1:] == ("", "2 distinct titles in selection")


def test_images_without_a_name_have_the_usual_hint(page):
    opened(page)
    gif, dog, cat = hashes(page)
    save_queue(page, [name_entry(gif, "")])
    opened(page)
    menu_on_selection(page, [gif, cat])
    assert state(page) == ("Update name for 2 selected images", "", "Optional name")


def test_audio_is_counted_as_files(page):
    open_audio(page)
    select(page, "Alpha")
    select(page, "")
    open_menu(page, page.el("#grid .tile.sel img[src*='images/']"))
    assert state(page)[0] == "Update name for 2 selected files"


# --- What it queues ---------------------------------------------------------

@pytest.mark.parametrize("how", ["enter", "outside"])
def test_a_name_typed_over_different_ones_names_them_all(page, how):
    opened(page)
    chosen = hashes(page)
    box = menu_on_selection(page, chosen)
    box.send_keys("Zoo  trip")
    if how == "enter":
        box.send_keys(Keys.ENTER)
    else:
        page.el("#count").click()
    closed(page)
    toast_says(page, "Queued: name 3 images Zoo trip")
    assert names(page) == dict.fromkeys(chosen, "Zoo trip")
    # The selection stays, for more changes
    assert selected_hashes(page) == list(chosen)
    lines = pending_manifest(page)
    assert all(lines[lines.index(h) - 1] == "NAME=Zoo trip" for h in chosen)


@pytest.mark.parametrize("text", ["", "x" + Keys.BACKSPACE, "   ", "-"])
def test_different_names_survive_a_box_left_without_one(page, text):
    opened(page)
    box = menu_on_selection(page, hashes(page))
    box.send_keys(text, Keys.ENTER)
    closed(page)
    assert queued(page) == []
    assert not page.visible("#toast")


def test_escape_discards_a_name_for_the_selection(page):
    opened(page)
    menu_on_selection(page, hashes(page)).send_keys("Zoo", Keys.ESCAPE)
    closed(page)
    assert queued(page) == []


def test_emptying_a_shared_name_removes_it_from_them_all(page):
    opened(page)
    gif, dog, cat = hashes(page)
    save_queue(page, [name_entry(gif, "Rex"), name_entry(dog, "Rex"), name_entry(cat, "Rex")])
    opened(page)
    box = menu_on_selection(page, [gif, dog, cat])
    box.send_keys(Keys.CONTROL, "a")
    box.send_keys(Keys.DELETE, Keys.ENTER)
    closed(page)
    toast_says(page, "Queued: remove the name of 3 images")
    # The cat had none, so nothing is left to do for it
    assert names(page) == {gif: "", dog: ""}


def test_images_with_the_name_already_are_left_out(page):
    opened(page)
    gif, dog, cat = hashes(page)
    save_queue(page, [name_entry(cat, "Spotted dog")])
    opened(page)
    menu_on_selection(page, [gif, dog, cat]).send_keys("Spotted dog", Keys.ENTER)
    closed(page)
    # Case counts, so the GIF's 'spotted dog' changes
    toast_says(page, "Queued: name 1 image Spotted dog")
    assert names(page) == {cat: "Spotted dog", gif: "Spotted dog"}


def test_giving_back_their_own_name_unqueues_the_change(page):
    opened(page)
    gif, dog, cat = hashes(page)
    save_queue(page, [name_entry(dog, "Rex"), name_entry(cat, "Spotted dog")])
    opened(page)
    menu_on_selection(page, [dog, cat]).send_keys("Spotted dog", Keys.ENTER)
    closed(page)
    toast_says(page, "Name change unqueued for 1 image")
    assert names(page) == {cat: "Spotted dog"}


def test_a_refused_name_leaves_the_menu_open(page):
    opened(page)
    menu_on_selection(page, hashes(page)).send_keys("CON", Keys.ENTER)
    toast_says(page, "Name not queued: Windows reserves the name CON")
    assert page.visible("#tagMenu")
    assert queued(page) == []


def test_picking_a_tag_queues_the_name_typed_too(page):
    opened(page)
    chosen = hashes(page)
    menu_on_selection(page, chosen).send_keys("Zoo")
    menu_add(page, "Trip")
    assert names(page) == dict.fromkeys(chosen, "Zoo")
    assert [p["hashes"] for p in queued(page) if p["op"] == "TAG"] == [list(chosen)]


def test_the_names_are_queued_in_one_save(page):
    opened(page)
    box = menu_on_selection(page, hashes(page))
    page.driver.execute_script(
        "window.saves = 0; const set = Storage.prototype.setItem;"
        "Storage.prototype.setItem = function (k, v) { window.saves++; set.call(this, k, v); };")
    box.send_keys("Zoo", Keys.ENTER)
    closed(page)
    assert page.driver.execute_script("return window.saves") == 1


# --- Keep this duplicate version --------------------------------------------

@pytest.mark.req("WEB-50")
@pytest.mark.parametrize("text, kept", [("My duck", "My duck"), ("  ", None)])
def test_keeping_a_duplicate_names_only_the_image_kept(page, text, kept):
    open_keep(page)
    mid, lone = keep_hash("Duck Mid"), keep_hash("Lone Old")
    for h in (mid, lone):
        modifier_click(page, tile(page, h), Keys.CONTROL)
    menu_on(page, "Duck Mid")
    assert state(page)[1] == ""
    page.el("#tmName").send_keys(text)
    page.el("#tmKeepBtn").click()
    if kept:
        assert names(page) == {mid: kept}
    else:
        # No name was given, so it asks, as if the box had been left alone
        page.wait(lambda d: page.el("#nameDlg").get_attribute("open") is not None)
        assert queued(page) == []


# --- Several tabs -----------------------------------------------------------

@pytest.mark.req("WEB-48", "TECH-03")
def test_an_open_menu_takes_up_names_from_another_tab(page, tabs):  # noqa: F811
    gif, dog, cat = hashes(page)
    menu_on_selection(page, [gif, dog])
    assert state(page)[1:] == ("", "2 distinct titles in selection")
    tabs.to(1)
    save_queue(page, [name_entry(gif, "Rex"), name_entry(dog, "Rex")])
    tabs.to(0)
    page.wait(lambda d: state(page)[1:] == ("Rex", "Optional name"))


@pytest.mark.req("WEB-48", "TECH-03")
def test_a_stale_tab_replaces_names_without_losing_other_changes(page, tabs):  # noqa: F811
    gif, dog, cat = hashes(page)
    deafen(page)
    box = menu_on_selection(page, [gif, dog])
    tabs.to(1)
    save_queue(page, [name_entry(dog, "Rex"), name_entry(cat, "Tabby")])
    tabs.to(0)
    box.send_keys("Zoo", Keys.ENTER)
    closed(page)
    assert names(page) == {cat: "Tabby", gif: "Zoo", dog: "Zoo"}
