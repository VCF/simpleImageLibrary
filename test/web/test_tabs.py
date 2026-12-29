"""WebSIL tests: several tabs of one library at once (WEB-48).

The tabs share the browser's storage, as a user's would. Each test opens the
library in tab 0 (the `page` fixture's) and tab 1. A tab made `deaf` isn't told
of the other's saves, as a browser may not tell file:// pages, so its copy of
the queue is old until it does something.

The test library (see conftest.py) shows animated.gif (Meme), plasma.png
(Animal/Dog) and transparent.png (Animal/Cat, Meme).
"""

import pytest
from selenium.common.exceptions import TimeoutException
from selenium.webdriver.common.keys import Keys
from selenium.webdriver.support import expected_conditions

from conftest import collect
from test_menu import (
    info_tag_button, info_tags, menu_add, open_menu, pick_recent, queued, recent,
    seed_recent, tile)
from test_selection import hashes, modifier_click, opened, toast_says, type_tags
from test_treemenu import open_tree_menu, tree_button
from test_view import key, open_on
from test_websil import image_hash, pending_manifest

pytestmark = pytest.mark.req("WEB-48", "TECH-03")

GONE = "f" * 40


class Tabs:
    """The browser's tabs, for tests using more than one.

    Attributes:
        page: The WebSIL fixture, which acts on the current tab.
        handles: Each tab's window handle, the fixture's own first.
    """

    def __init__(self, page):
        """Start with the fixture's one tab.

        Args:
            page: The WebSIL fixture.
        """
        self.page = page
        self.handles = [page.driver.current_window_handle]

    def add(self):
        """Open another tab, not yet showing a page, and move to it.

        Returns:
            None
        """
        self.page.driver.switch_to.new_window("tab")
        self.handles.append(self.page.driver.current_window_handle)
        if self.page.driver.coverage:
            self.page.driver.coverage.start()

    def to(self, i):
        """Move to a tab.

        Args:
            i: Its place in the order opened, 0 for the fixture's own.

        Returns:
            None
        """
        self.page.driver.switch_to.window(self.handles[i])

    def close(self):
        """Close every tab but the first, and return to it.

        Returns:
            list[str]: JavaScript errors the closed tabs caught.
        """
        errors = []
        for i in range(1, len(self.handles)):
            self.to(i)
            errors += self.page.errors()
            collect(self.page.driver)
            self.page.driver.close()
        self.to(0)
        return errors


@pytest.fixture
def tabs(page):
    """Two tabs showing the test library, the first of them current.

    Yields:
        Tabs
    """
    t = Tabs(page)
    opened(page, "tree=open")
    t.add()
    opened(page, "tree=open")
    t.to(0)
    yield t
    assert t.close() == []


def deafen(page, events=("storage", "focus")):
    """Keep the current tab from learning of saves as they are made.

    While it handles one of the events, its storage reads as it last saw it.

    Args:
        page: The WebSIL fixture.
        events: The events to tell it nothing: another tab's save, and
            regaining focus.

    Returns:
        None
    """
    page.driver.execute_script(
        "const events = arguments[0], seen = {};"
        "const S = Storage.prototype, get = S.getItem, set = S.setItem;"
        "for (const k of Object.keys(localStorage)) seen[k] = get.call(localStorage, k);"
        "S.getItem = function (k) {"
        " if (window.event && events.includes(window.event.type)) return seen[k] ?? null;"
        " return (seen[k] = get.call(this, k)); };"
        "S.setItem = function (k, v) { set.call(this, k, v); seen[k] = v; };",
        list(events))


def save_queue(page, queue, **beside):
    """Save a queue from the current tab, behind its page's back.

    Args:
        page: The WebSIL fixture.
        queue: The queue entries.
        beside: Anything else to save with it.

    Returns:
        None
    """
    page.driver.execute_script(
        "localStorage.setItem('websil:' + window.SIL_DATA.library, JSON.stringify(arguments[0]));",
        {"pending": queue, **beside})


def tag(h, *tags, op="TAG"):
    """A queue entry changing one image's tags.

    Args:
        h: The image's hash.
        *tags: Tag paths.
        op: 'TAG' or 'UNTAG'.

    Returns:
        dict
    """
    return {"op": op, "tags": list(tags), "hashes": [h]}


def badge(page):
    """The Queued changes button's count.

    Args:
        page: The WebSIL fixture.

    Returns:
        str
    """
    return page.el("#pendingCount").get_attribute("textContent")


def wait_badge(page, n):
    """Wait for the current tab to count this many queued changes.

    Args:
        page: The WebSIL fixture.
        n: The number.

    Returns:
        None
    """
    try:
        page.wait(lambda d: badge(page) == str(n))
    except TimeoutException:
        assert badge(page) == str(n)


def add_tag(page, h, text):
    """Queue adding a tag to an image, from its context menu.

    Args:
        page: The WebSIL fixture.
        h: The image's hash.
        text: The tag.

    Returns:
        None
    """
    open_menu(page, tile(page, h))
    menu_add(page, text)


# --- One queue ----------------------------------------------------------


@pytest.mark.parametrize("deaf", [False, True])
def test_changes_from_both_tabs_are_kept(page, tabs, deaf):
    gif, dog, cat = hashes(page)
    if deaf:
        deafen(page)
    tabs.to(1)
    add_tag(page, dog, "From  one")
    tabs.to(0)
    if deaf:
        assert badge(page) == "0"
    add_tag(page, cat, "From zero")
    both = [tag(dog, "From one"), tag(cat, "From zero")]
    assert queued(page) == both
    wait_badge(page, 2)
    tabs.to(1)
    wait_badge(page, 2)
    lines = pending_manifest(page)
    assert "TAG=From one" in lines and "TAG=From zero" in lines


def test_an_unqueued_change_does_not_come_back(page, tabs):
    gif, dog, cat = hashes(page)
    add_tag(page, dog, "Mistake")
    tabs.to(1)
    wait_badge(page, 1)
    deafen(page)
    tabs.to(0)
    page.el(f"#grid .tile img[src*='{dog}']").click()
    page.wait(lambda d: page.visible("#lightbox"))
    info_tag_button(page, "Mistake")
    assert queued(page) == []
    tabs.to(1)
    assert badge(page) == "1"
    add_tag(page, cat, "Kept")
    assert queued(page) == [tag(cat, "Kept")]


def test_the_latest_of_opposite_changes_stands(page, tabs):
    gif, dog, cat = hashes(page)
    deafen(page)
    tabs.to(1)
    page.el(f"#grid .tile img[src*='{gif}']").click()
    page.wait(lambda d: page.visible("#lightbox"))
    info_tag_button(page, "Meme")
    assert queued(page) == [tag(gif, "Meme", op="UNTAG")]
    tabs.to(0)
    add_tag(page, gif, "Meme")
    assert "UNTAG" not in [p["op"] for p in queued(page)]


def test_the_selection_bar_adds_to_the_shared_queue(page, tabs):
    gif, dog, cat = hashes(page)
    deafen(page)
    tabs.to(1)
    add_tag(page, dog, "Other tab")
    tabs.to(0)
    modifier_click(page, tile(page, cat), Keys.CONTROL)
    type_tags(page, typed="Bar tag")
    page.el("#addTagsBtn").click()
    assert queued(page) == [tag(dog, "Other tab"), tag(cat, "Bar tag")]


def test_operations_are_not_queued_twice(page, tabs):
    gif, dog, cat = hashes(page)
    deafen(page)
    tabs.to(1)
    add_tag(page, dog, "SILCOPY")
    add_tag(page, cat, "Between")
    tabs.to(0)
    add_tag(page, dog, "SILCOPY")
    toast_says(page, "Already queued: SILCOPY")
    assert [p["op"] for p in queued(page)] == ["COPY", "TAG"]


def test_tree_changes_join_and_leave_the_shared_queue(page, tabs):
    def pick(op):
        open_tree_menu(page, tree_button(page, "Funny"))
        page.el(f"#trOps .trname[data-op={op}]").click()

    gif, dog, cat = hashes(page)
    deafen(page)
    tabs.to(1)
    add_tag(page, dog, "Other tab")
    tabs.to(0)
    pick("REMOVE")
    assert [p["op"] for p in queued(page)] == ["TAG", "LINK"]
    # The other tab marks the entry, and takes the change off
    tabs.to(1)
    page.wait(lambda d: "queued" in tree_button(page, "Funny").get_attribute("class").split())
    pick("UNQUEUE")
    assert queued(page) == [tag(dog, "Other tab")]
    tabs.to(0)
    pick("UNQUEUE")
    toast_says(page, "Already unqueued in another tab")
    assert queued(page) == [tag(dog, "Other tab")]
    assert "queued" not in tree_button(page, "Funny").get_attribute("class").split()


def test_download_and_copy_take_the_shared_queue(page, tabs):
    gif, dog, cat = hashes(page)
    add_tag(page, dog, "First")
    page.el("#pendingBtn").click()
    deafen(page)
    page.driver.execute_script(
        "window.__out = [];"
        "Object.defineProperty(navigator, 'clipboard', {configurable: true, value: {"
        " writeText: (t) => { window.__out.push(t); return Promise.resolve(); }}});"
        "HTMLAnchorElement.prototype.click = function () {"
        " fetch(this.href).then((r) => r.text()).then((t) => window.__out.push(t)); };")
    tabs.to(1)
    add_tag(page, cat, "Second")
    tabs.to(0)
    assert "Second" not in page.el("#manifestText").get_attribute("value")
    page.el("#dlBtn").click()
    page.wait(lambda d: d.execute_script("return window.__out.length") == 1)
    page.el("#copyBtn").click()
    for text in page.wait(lambda d: d.execute_script(
            "return window.__out.length === 2 && window.__out")):
        assert "TAG=First" in text and "TAG=Second" in text
    # Emptied elsewhere, there is nothing to download
    tabs.to(1)
    save_queue(page, [])
    tabs.to(0)
    page.el("#dlBtn").click()
    assert page.el("#pendingBody").text.startswith("Nothing queued.")
    assert page.driver.execute_script("return window.__out.length") == 2


def test_images_this_tab_lacks_stay_queued(page, tabs):
    gif, dog, cat = hashes(page)
    newer = [tag(GONE, "New one"), {"op": "NAME", "tags": [], "hashes": [GONE], "name": "Newer"}]
    tabs.to(1)
    save_queue(page, newer)
    tabs.to(0)
    wait_badge(page, 2)
    add_tag(page, dog, "Mine")
    assert queued(page) == [*newer, tag(dog, "Mine")]
    wait_badge(page, 3)
    assert GONE in pending_manifest(page)


def test_a_queue_the_browser_will_not_save_is_not_replaced(page, tabs):
    gif, dog, cat = hashes(page)
    page.driver.execute_script(
        "window.__set = Storage.prototype.setItem;"
        "Storage.prototype.setItem = () => { throw new Error('full'); };")
    add_tag(page, dog, "Unsaved")
    assert queued(page) == []
    tabs.to(1)
    add_tag(page, cat, "Saved")
    tabs.to(0)
    page.driver.execute_script("window.dispatchEvent(new Event('focus'))")
    add_tag(page, gif, "Also unsaved")
    lines = pending_manifest(page)
    assert "TAG=Unsaved" in lines and "TAG=Also unsaved" in lines
    assert queued(page) == [tag(cat, "Saved")]
    # Once it can save, it does
    page.driver.execute_script(
        "document.getElementById('pendingDlg').close(); Storage.prototype.setItem = window.__set;")
    add_tag(page, gif, "Third")
    assert {t for p in queued(page) for t in p["tags"]} >= {"Unsaved", "Also unsaved", "Third"}


def test_what_is_saved_beside_the_queue_is_kept(page, tabs):
    gif, dog, cat = hashes(page)
    tabs.to(1)
    save_queue(page, [], lost=["a  record"])
    tabs.to(0)
    add_tag(page, dog, "Mine")
    opened(page)
    assert page.driver.execute_script(
        "return JSON.parse(localStorage.getItem('websil:' + window.SIL_DATA.library))") == {
            "pending": [tag(dog, "Mine")], "lost": ["a  record"]}


# --- Showing another tab's changes --------------------------------------


def test_regaining_focus_shows_changes_not_announced(page, tabs):
    gif, dog, cat = hashes(page)
    deafen(page, ["storage"])
    tabs.to(1)
    save_queue(page, [tag(dog, "Quiet")])
    tabs.to(0)
    page.driver.execute_script("window.dispatchEvent(new Event('focus'))")
    assert badge(page) == "1"


def test_a_change_shows_without_disturbing_the_tab(page, tabs):
    gif, dog, cat = hashes(page)
    modifier_click(page, tile(page, cat), Keys.CONTROL)
    type_tags(page, typed="Half ty")
    tabs.to(1)
    save_queue(page, [tag(dog, "Elsewhere")])
    tabs.to(0)
    wait_badge(page, 1)
    assert page.driver.execute_script(
        "return [...document.querySelectorAll('#grid .tile.pend img')].map((i) => i.src)"
        ".join().includes(arguments[0])", dog)
    assert page.el("#tagInput").get_attribute("value") == "Half ty"
    assert page.driver.execute_script("return document.activeElement.id") == "tagInput"
    assert page.el("#selNum").get_attribute("textContent") == "1"


def test_the_info_line_shows_changes_but_not_over_a_name_being_typed(page, tabs):
    h = open_on(page, "Animal/Dog")
    tabs.to(1)
    save_queue(page, [tag(h, "Elsewhere")])
    tabs.to(0)
    page.wait(lambda d: "Elsewhere" in [t for t, _, _ in info_tags(page)])
    page.el("#lbCaption .lbname").click()
    page.el(".lbnameedit").send_keys(Keys.CONTROL, "a")
    page.el(".lbnameedit").send_keys("Half ty")
    # Moving to the other tab would end the typing, so its save is acted out
    save_queue(page, [tag(h, "Elsewhere", "More")])
    page.driver.execute_script(
        "window.dispatchEvent(new StorageEvent('storage',"
        " {key: 'websil:' + window.SIL_DATA.library}))")
    wait_badge(page, 1)
    assert page.el(".lbnameedit").get_attribute("value") == "Half ty"
    page.el(".lbnameedit").send_keys("ped", Keys.ENTER)
    page.wait(lambda d: "More" in [t for t, _, _ in info_tags(page)])
    assert [p["name"] for p in queued(page) if p["op"] == "NAME"] == ["Half typed"]


def test_the_open_dialog_follows_the_queue(page, tabs):
    gif, dog, cat = hashes(page)
    tabs.to(1)
    many = [tag(dog, f"Tag {i}") for i in range(60)]
    save_queue(page, many)
    tabs.to(0)
    wait_badge(page, 60)
    page.el("#pendingBtn").click()
    page.driver.execute_script(
        "const t = document.getElementById('manifestText');"
        "t.setSelectionRange(3, 9); t.scrollTop = 200;")
    tabs.to(1)
    save_queue(page, [*many, {"op": "COPY", "tags": [], "hashes": [cat], "at": 9e9}])
    tabs.to(0)
    page.wait(lambda d: "COPY" in page.el("#manifestText").get_attribute("value"))
    assert "SILCOPY" in page.el("#utilNote").text
    assert page.driver.execute_script(
        "const t = document.getElementById('manifestText');"
        "return [t.selectionStart, t.selectionEnd, t.scrollTop]") == [3, 9, 200]
    tabs.to(1)
    save_queue(page, [])
    tabs.to(0)
    page.wait(lambda d: page.el("#pendingBody").text.startswith("Nothing queued."))


# --- Menus open while another tab saves ---------------------------------


def test_an_open_menu_takes_up_ticks_and_names(page, tabs):
    seed_recent(page, ["Old  friend"])
    gif, dog, cat = hashes(page)
    open_menu(page, tile(page, dog))
    page.el("#tmInput").send_keys("Half")
    assert recent(page) == [("Old  friend", False)]
    tabs.to(1)
    save_queue(page, [tag(dog, "Old  friend"),
                      {"op": "NAME", "tags": [], "hashes": [dog], "name": "Rex"}])
    tabs.to(0)
    page.wait(lambda d: recent(page) == [("Old  friend", True)])
    assert page.el("#tmName").get_attribute("value") == "Rex"
    assert page.el("#tmInput").get_attribute("value") == "Half"


def test_the_gear_menu_takes_up_operations(page, tabs):
    gif, dog, cat = hashes(page)
    open_menu(page, tile(page, dog))
    page.el("#tmGear").click()
    page.wait(lambda d: page.visible("#tmGearMenu"))
    assert not page.all("#tmGearMenu .undo")
    tabs.to(1)
    save_queue(page, [{"op": "COPY", "tags": [], "hashes": [dog], "at": 9e9}])
    tabs.to(0)
    page.wait(lambda d: len(page.all("#tmGearMenu .undo")) == 1)


def test_closing_a_menu_leaves_a_name_queued_elsewhere(page, tabs):
    gif, dog, cat = hashes(page)
    deafen(page)
    open_menu(page, tile(page, dog))
    tabs.to(1)
    named = [{"op": "NAME", "tags": [], "hashes": [dog], "name": "Rex"}]
    save_queue(page, named)
    tabs.to(0)
    menu_add(page, "Mine")
    assert queued(page) == [*named, tag(dog, "Mine")]


def test_a_recent_tag_does_what_its_tick_said(page, tabs):
    seed_recent(page, ["Fresh"])
    gif, dog, cat = hashes(page)
    deafen(page)
    open_menu(page, tile(page, dog))
    tabs.to(1)
    save_queue(page, [tag(dog, "Fresh")])
    tabs.to(0)
    assert recent(page) == [("Fresh", False)]
    pick_recent(page, "Fresh")
    toast_says(page, "Already done in another tab: add Fresh to this image")
    assert queued(page) == [tag(dog, "Fresh")]


def test_the_view_tree_does_what_its_color_said(page, tabs):
    h = open_on(page, "Animal/Dog")
    key(page, "t")
    page.wait(lambda d: "vhas" in tree_button(page, "Animal/Dog").get_attribute("class"))
    deafen(page)
    tabs.to(1)
    theirs = [tag(h, "Animal/Dog", op="UNTAG"), tag(h, "Meme")]
    save_queue(page, theirs)
    tabs.to(0)
    # Shown as had, and as not: so remove, and add, as is queued already
    for path in ("Animal/Dog", "Meme"):
        page.driver.execute_script("arguments[0].classList.remove('vadd', 'vgone')",
                                   tree_button(page, path))
        tree_button(page, path).click()
        assert queued(page) == theirs


# --- Discarding ---------------------------------------------------------


def alert_text(page):
    """Wait for the browser's question, and read it.

    Args:
        page: The WebSIL fixture.

    Returns:
        str
    """
    return page.wait(expected_conditions.alert_is_present()).text


def test_discard_empties_the_queue_for_every_tab(page, tabs):
    gif, dog, cat = hashes(page)
    add_tag(page, dog, "Here")
    tabs.to(1)
    add_tag(page, cat, "There")
    deafen(page)
    tabs.to(0)
    wait_badge(page, 2)
    page.el("#pendingBtn").click()
    page.el("#clearBtn").click()
    asked = alert_text(page)
    assert "all 2 queued changes" in asked and "other tabs" in asked
    page.driver.switch_to.alert.accept()
    page.wait(lambda d: page.el("#pendingDlg").get_attribute("open") is None)
    assert queued(page) == []
    # A tab still showing them doesn't bring them back
    tabs.to(1)
    assert badge(page) == "2"
    add_tag(page, gif, "Later")
    assert queued(page) == [tag(gif, "Later")]


def test_discard_asks_again_if_the_queue_changed(page, tabs):
    gif, dog, cat = hashes(page)
    add_tag(page, dog, "Here")
    page.el("#pendingBtn").click()
    page.el("#clearBtn").click()
    assert "the 1 queued change?" in alert_text(page)
    tabs.to(1)
    save_queue(page, [tag(dog, "Here"), tag(cat, "Meanwhile")])
    tabs.to(0)
    page.driver.switch_to.alert.accept()
    asked = alert_text(page)
    assert "nothing was discarded" in asked and "all 2 queued changes" in asked
    page.driver.switch_to.alert.dismiss()
    assert len(queued(page)) == 2
    wait_badge(page, 2)
    assert "TAG=Meanwhile" in page.el("#manifestText").get_attribute("value")


def test_the_queue_is_reread_on_loading(page, tabs):
    tabs.to(1)
    add_tag(page, image_hash(page, "Animal/Dog"), "Before")
    opened(page)
    assert badge(page) == "1"
