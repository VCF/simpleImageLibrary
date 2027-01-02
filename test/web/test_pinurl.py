"""WebSIL tests: pinned tags in the page's address (WEB-52): bookmarks that
hold them (WEB-20, WEB-45), opening one, and keeping an address that has them
up to date. With two tabs, see test_tabs.py.

The test library's images are plasma.png (Animal/Dog), animated.gif (Meme)
and transparent.png (Animal/Cat, Meme), and it has the LINK alias Funny ->
Meme.
"""

import pytest
from selenium.webdriver.common.action_chains import ActionChains
from selenium.webdriver.common.keys import Keys

from test_audio import open_audio
from test_bookmark import menu_bookmark, ringed
from test_menu import open_menu, tile
from test_pinpane import pane, with_pins
from test_pins import pin, saved_pins
from test_selection import opened, toast_says
from test_settings import address
from test_treemenu import tree_button
from test_view import wait_placed
from test_websil import image_hash

pytestmark = pytest.mark.req("WEB-52")

ASKS = ("The SIL bookmark you just loaded includes pinned tags, but your current browser "
        "session also has pins:")
COMBINE = "Combine pins from both bookmark and session"
BOOKMARK = "Use the bookmark's pins only"
BROWSER = "Use the browser's pins only"


def fragment(page):
    """The page's address, as it is.

    Args:
        page: The WebSIL fixture, opened.

    Returns:
        str: The fragment, without '#'.
    """
    return page.driver.execute_script("return location.hash.replace(/^#/, '')")


def asking(page):
    """Whether the dialog asking which pins to use is open.

    Args:
        page: The WebSIL fixture, opened.

    Returns:
        bool
    """
    return page.driver.execute_script("return document.getElementById('pinUrlDlg').open")


def answer(page, label):
    """Answer the dialog asking which pins to use, and wait for it to close.

    Args:
        page: The WebSIL fixture, with the dialog open.
        label: The button to click, or 'Escape' for the key.

    Returns:
        None
    """
    page.wait(lambda d: asking(page))
    if label == "Escape":
        ActionChains(page.driver).send_keys(Keys.ESCAPE).perform()
    else:
        next(b for b in page.all("#pinUrlDlg button") if b.text == label).click()
    page.wait(lambda d: not asking(page))
    # Its close event comes after it closes
    page.driver.execute_async_script("setTimeout(arguments[0], 50)")


def note(page):
    """The note of address settings that couldn't be used.

    Args:
        page: The WebSIL fixture, opened.

    Returns:
        list[list[str]]: [setting, why] pairs.
    """
    return page.driver.execute_script(
        "return [...document.querySelectorAll('#urlNoteBody tr')]"
        ".map((r) => [...r.cells].map((c) => c.textContent))")


# --- Writing them ---------------------------------------------------------


@pytest.mark.req("WEB-20", "WEB-45")
def test_both_bookmarks_write_the_pins(page):
    with_pins(page, "Animal/Dog", "Funny", "Not there", "SILCOPY")
    pins = "pin=Animal/Dog&pin=Funny&pin=Not%20there&pin=SILCOPY"
    assert address(page) == pins
    h = image_hash(page, "Animal/Dog")
    open_menu(page, tile(page, h))
    assert menu_bookmark(page) == f"{pins}&file={h}"
    assert page.visible("#tagMenu")


@pytest.mark.req("WEB-20")
def test_a_bookmark_without_pins_has_none(page):
    with_pins(page)
    assert address(page) == ""


@pytest.mark.req("WEB-33")
def test_a_pinned_field_tag_survives_the_address(page):
    rules = ["By/@Artist|@BaseName|None"]
    with_pins(page, *rules, library="audio")
    settings = address(page)
    page.driver.execute_script("localStorage.clear()")
    open_audio(page, settings)
    assert saved_pins(page) == rules
    assert note(page) == []


# --- Opening them ---------------------------------------------------------


def test_pins_are_taken_up_unasked_by_a_browser_without(page):
    opened(page, "tag=Meme&pin=animal/dog&pin=Funny&pin=FUNNY&pin=silcopy")
    assert not asking(page)
    assert saved_pins(page) == ["Animal/Dog", "Funny", "SILCOPY"]
    open_menu(page, page.el("#grid .tile"))
    assert sorted(t for t, _ in pane(page)) == ["Dog", "Funny", "SILCOPY"]


def test_an_address_without_pins_leaves_the_browsers(page):
    with_pins(page, "Meme")
    opened(page, "tag=Animal")
    assert not asking(page)
    assert saved_pins(page) == ["Meme"]
    assert fragment(page) == "tag=Animal"


def test_the_same_pins_in_another_order_are_not_asked_about(page):
    with_pins(page, "Meme", "Animal/Dog")
    opened(page, "pin=animal/dog&pin=meme")
    assert not asking(page)
    assert saved_pins(page) == ["Meme", "Animal/Dog"]
    assert fragment(page) == "pin=animal/dog&pin=meme"


@pytest.mark.parametrize("label,after,held", [
    (COMBINE, ["Meme", "Animal/Dog", "Animal/Cat"], None),
    # The address's own pins, so it stays as written
    (BOOKMARK, ["Meme", "Animal/Cat"], ["Animal/Cat", "Meme"]),
    (BROWSER, ["Meme", "Animal/Dog"], None),
    ("Escape", ["Meme", "Animal/Dog"], None),
])
def test_different_pins_are_asked_about(page, label, after, held):
    with_pins(page, "Meme", "Animal/Dog")
    opened(page, "tag=Animal&pin=Animal/Cat&pin=Meme&tree=open")
    page.wait(lambda d: asking(page))
    assert page.el("#pinUrlAsk").text == ASKS
    assert [b.text for b in page.all("#pinUrlDlg button")] == [COMBINE, BOOKMARK, BROWSER]
    assert page.driver.switch_to.active_element.text == COMBINE
    assert saved_pins(page) == ["Meme", "Animal/Dog"]
    answer(page, label)
    assert saved_pins(page) == after
    # The address then holds them, in the same place, so a reload doesn't ask
    kept = "tag=Animal&" + "&".join("pin=" + t for t in held or after) + "&tree=open"
    assert fragment(page) == kept
    assert not page.visible("#toast")
    opened(page, kept)
    assert not asking(page)
    assert saved_pins(page) == after


def test_enter_combines_them(page):
    with_pins(page, "Meme")
    opened(page, "pin=Animal/Dog")
    page.wait(lambda d: asking(page))
    ActionChains(page.driver).send_keys(Keys.ENTER).perform()
    page.wait(lambda d: saved_pins(page) == ["Meme", "Animal/Dog"])


@pytest.mark.req("WEB-20")
def test_changing_the_address_asks_again(page):
    with_pins(page, "Meme")
    open_menu(page, tile(page, image_hash(page, "Animal/Dog")))
    page.driver.execute_script("location.hash = 'pin=Animal/Dog'")
    page.wait(lambda d: asking(page))
    assert not page.visible("#tagMenu")
    # While it asks: one address's question gives way to the next's
    page.driver.execute_script("location.hash = 'tag=Meme&pin=Animal/Cat'")
    page.wait_count("2 / 3")
    page.wait(lambda d: asking(page))
    answer(page, BOOKMARK)
    assert saved_pins(page) == ["Animal/Cat"]
    page.driver.execute_script("location.hash = 'pin=Animal/Dog'")
    page.wait(lambda d: asking(page))
    page.driver.execute_script("location.hash = 'tag=Animal'")
    page.wait(lambda d: not asking(page))
    page.driver.execute_async_script("setTimeout(arguments[0], 50)")
    assert saved_pins(page) == ["Animal/Cat"]
    assert fragment(page) == "tag=Animal"


@pytest.mark.req("WEB-20")
def test_pins_that_cannot_be_used_are_listed(page):
    opened(page, "pin=&pin=Date/2024&pin=Dog!&pin=See also - Dog&pin=By/@Nope&pin=Meme&pin=%ZZ")
    assert saved_pins(page) == ["Meme"]
    rows = dict(note(page))
    assert rows["pin="] == "no tag given"
    assert rows["pin=Date/2024"] == "a reserved tag, which can't be pinned"
    assert rows["pin=Dog!"] == "not a tag"
    assert rows["pin=See%20also%20-%20Dog"] == "not a tag"
    assert rows["pin=%ZZ"] == "bad % encoding"
    assert "@Nope" in rows["pin=By/@Nope"]
    assert len(rows) == 6


@pytest.mark.req("WEB-45")
def test_a_bookmarked_file_is_ringed_once_answered(page):
    with_pins(page, "Meme")
    h = image_hash(page, "Animal/Dog")
    opened(page, f"pin=Animal/Dog&file={h}")
    page.wait(lambda d: asking(page))
    assert ringed(page) == []
    answer(page, COMBINE)
    page.wait(lambda d: ringed(page))
    assert fragment(page) == f"pin=Meme&pin=Animal/Dog&file={h}"


@pytest.mark.req("WEB-45")
def test_it_asks_over_the_full_window_view(page):
    with_pins(page, "Meme")
    h = image_hash(page, "Animal/Dog")
    page.open(f"pin=Animal/Dog&file={h}&full=on")
    page.wait(lambda d: asking(page))
    answer(page, "Escape")
    # Only the dialog closed
    wait_placed(page, h)
    assert saved_pins(page) == ["Meme"]


# --- Keeping them current -------------------------------------------------


def test_an_address_with_pins_follows_them(page):
    settings = "tree=open&pin=Meme"
    opened(page, settings)
    length = page.driver.execute_script("return history.length")
    page.el('#filterInput').send_keys("Meme", Keys.ENTER)
    page.wait_count("2 / 3")
    pin(page, tree_button(page, "Animal/Dog"))
    # The filter set since isn't written
    assert fragment(page) == settings + "&pin=Animal/Dog"
    assert toast_says(page, "inned") == "Pinned: Animal/Dog"
    assert page.driver.execute_script("return history.length") == length
    pin(page, tree_button(page, "Meme"), "Unpin tag")
    assert fragment(page) == "tree=open&pin=Animal/Dog"
    assert page.chips() == ["Meme"]
    # With none left, it is an address without pins, and left alone
    pin(page, tree_button(page, "Animal/Dog"), "Unpin tag")
    assert fragment(page) == "tree=open"
    pin(page, tree_button(page, "Meme"))
    assert fragment(page) == "tree=open"


def test_an_address_without_pins_is_left_alone(page):
    opened(page, "tree=open")
    pin(page, tree_button(page, "Meme"))
    assert fragment(page) == "tree=open"


def test_bookmarking_starts_it_following(page):
    opened(page, "tree=open")
    pin(page, tree_button(page, "Meme"))
    assert address(page) == "tree=open&pin=Meme"
    pin(page, tree_button(page, "Animal/Dog"))
    assert fragment(page) == "tree=open&pin=Meme&pin=Animal/Dog"


@pytest.mark.req("WEB-20")
def test_a_browser_refusing_replacestate_still_follows(page):
    opened(page, "tree=open&pin=Meme")
    length = page.driver.execute_script(
        "history.replaceState = () => { throw new Error('refused'); }; return history.length")
    pin(page, tree_button(page, "Animal/Dog"))
    assert fragment(page) == "tree=open&pin=Meme&pin=Animal/Dog"
    assert page.driver.execute_script("return history.length") == length
    assert not asking(page)


def test_pins_that_cannot_be_saved_are_kept_by_the_address(page):
    opened(page, "tree=open")
    page.driver.execute_script(
        "Storage.prototype.setItem = () => { throw new Error('full'); };")
    page.driver.execute_script("location.hash = 'tree=open&pin=Meme'")
    page.wait(lambda d: fragment(page).endswith("pin=Meme"))
    pin(page, tree_button(page, "Animal/Dog"))
    assert saved_pins(page) is None
    kept = fragment(page)
    assert kept == "tree=open&pin=Meme&pin=Animal/Dog"
    opened(page, kept)
    assert saved_pins(page) == ["Meme", "Animal/Dog"]
