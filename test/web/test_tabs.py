"""WebSIL tests: several tabs of one library at once (WEB-48).

The tabs share the browser's storage, as a user's would. Each test opens the
library in tab 0 (the `page` fixture's) and tab 1. A tab made `deaf` isn't told
of the other's saves, as a browser may not tell file:// pages, so its copy of
the queue is old until it does something.

The test library (see conftest.py) shows animated.gif (Meme), plasma.png
(Animal/Dog) and transparent.png (Animal/Cat, Meme).
"""

import json
import re
import shutil

import pytest
from selenium.common.exceptions import TimeoutException
from selenium.webdriver.common.keys import Keys
from selenium.webdriver.support import expected_conditions

from conftest import collect
from test_chipmenu import chip_menu, entries, pick
from test_gather import prefs
from test_menu import (
    info_tag_button, info_tags, menu_add, open_menu, pick_recent, queued, recent,
    seed_recent, tile)
from test_pinpane import chip, pane
from test_pins import pin, pin_label, save_pins, saved_pins
from test_pinurl import BOOKMARK, BROWSER, COMBINE, answer, asking, fragment
from test_selection import hashes, modifier_click, opened, toast_says, type_tags
from test_settings import address
from test_treemenu import open_tree_menu, ops, pick_op, queue_tree, tree_button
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
    save_queue(page, [], later=["a  record"])
    tabs.to(0)
    add_tag(page, dog, "Mine")
    opened(page)
    assert page.driver.execute_script(
        "return JSON.parse(localStorage.getItem('websil:' + window.SIL_DATA.library))") == {
            "pending": [tag(dog, "Mine")], "later": ["a  record"]}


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
    intro = page.el("#pendingBody p").text
    assert "include any from this library's other tabs" in intro
    assert "reload the page, in each tab" in intro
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


# --- Lost changes -------------------------------------------------------


def lost(page):
    """The changes the notice of lost changes lists.

    Args:
        page: The WebSIL fixture.

    Returns:
        list[tuple[str, list[str]]]: Each change and its images' hashes, eg
        [('add Animal/Dog', ['ffff...'])]; empty with no notice shown.
    """
    if not page.visible("#lostNote"):
        return []
    return [(change, hashes) for change, hashes in page.driver.execute_script(
        "return [...document.querySelectorAll('#lostList li')].map((li) =>"
        " [li.firstChild.textContent.replace(/:$/, ''),"
        "  [...li.querySelectorAll('code')].map((c) => c.textContent)])")]


def built(page):
    """When the current tab's data was built.

    Args:
        page: The WebSIL fixture.

    Returns:
        int: Epoch seconds.
    """
    return page.driver.execute_script("return window.SIL_DATA.built")


def test_changes_to_gone_images_are_listed_until_dismissed(page, tabs):
    gif, dog, cat = hashes(page)
    other = "e" * 40
    save_queue(page, [
        {"op": "TAG", "tags": ["My  pets", "Animal/Dog"], "hashes": [GONE, dog, other]},
        tag(GONE, "Meme", op="UNTAG"),
        {"op": "NAME", "tags": [], "hashes": [GONE], "name": "Old Rex"},
        {"op": "NAME", "tags": [], "hashes": [other], "name": ""},
        {"op": "COPY", "tags": [], "hashes": [GONE], "at": built(page) + 60}])
    # A tab already open only takes the changes up: its data may be older
    tabs.to(1)
    wait_badge(page, 7)
    assert lost(page) == []
    opened(page)
    expected = [
        ("add My  pets, Animal/Dog", [GONE, other]), ("remove Meme", [GONE]),
        ("name it Old Rex", [GONE]), ("remove its name", [other]),
        ("copy to another library", [GONE])]
    assert lost(page) == expected
    text = page.el("#lostNote").text
    assert "6 queued changes were lost" in text and "may have been made already" in text
    assert [p["hashes"] for p in queued(page)] == [[dog]]
    assert GONE not in "\n".join(pending_manifest(page))
    # In every tab, and through a reload, with later ones joining
    tabs.to(0)
    page.wait(lambda d: lost(page) == expected)
    page.driver.execute_script(
        "const k = 'websil:' + window.SIL_DATA.library, q = JSON.parse(localStorage.getItem(k));"
        "q.pending.push(arguments[0]); localStorage.setItem(k, JSON.stringify(q));",
        {"op": "UNTAG", "tags": ["Meme"], "hashes": [GONE, other]})
    opened(page)
    expected[1] = ("remove Meme", [GONE, other])
    assert lost(page) == expected
    page.el("#lostDismiss").click()
    assert lost(page) == []
    tabs.to(1)
    page.wait(lambda d: lost(page) == [])
    opened(page)
    assert lost(page) == []
    assert [p["hashes"] for p in queued(page)] == [[dog]]


def test_one_lost_change_is_counted_as_one(page, tabs):
    save_queue(page, [tag(GONE, "Pets")])
    opened(page)
    assert page.el("#lostCount").text == "1 queued change was lost"


@pytest.mark.parametrize("op", ["REMOVE", "MOVE", "REFETCH"])
@pytest.mark.parametrize("age", [-60, 60])
def test_changes_made_by_the_run_that_took_the_image_are_done(page, tabs, op, age):
    save_queue(page, [
        tag(GONE, "Pets"), {"op": "NAME", "tags": [], "hashes": [GONE], "name": "Rex"},
        {"op": op, "tags": [], "hashes": [GONE], "at": built(page) + age}])
    opened(page)
    assert queued(page) == [] and lost(page) == []


@pytest.mark.parametrize("op", ["COPY", "MAKEGIF"])
def test_a_copy_or_export_older_than_the_data_is_done(page, tabs, op):
    save_queue(page, [{"op": op, "tags": [], "hashes": [GONE], "at": built(page) - 60}])
    opened(page)
    assert queued(page) == [] and lost(page) == []


def test_dismissing_keeps_lost_changes_not_yet_seen(page, tabs):
    first = {"change": "add Pets", "hashes": [GONE]}
    save_queue(page, [], lost=[first])
    opened(page)
    assert lost(page) == [("add Pets", [GONE])]
    deafen(page)
    tabs.to(1)
    save_queue(page, [], lost=[{"change": "add Pets", "hashes": [GONE, "e" * 40]},
                               {"change": "add Unseen", "hashes": [GONE]}])
    tabs.to(0)
    page.el("#lostDismiss").click()
    assert lost(page) == [("add Pets", ["e" * 40]), ("add Unseen", [GONE])]


def test_discard_keeps_the_lost_changes(page, tabs):
    gif, dog, cat = hashes(page)
    save_queue(page, [tag(GONE, "Pets"), tag(dog, "Pets")])
    opened(page)
    page.el("#pendingBtn").click()
    page.el("#clearBtn").click()
    alert_text(page)
    page.driver.switch_to.alert.accept()
    page.wait(lambda d: page.el("#pendingDlg").get_attribute("open") is None)
    opened(page)
    assert queued(page) == [] and lost(page) == [("add Pets", [GONE])]


# --- Tag tree changes from old data -------------------------------------


@pytest.fixture
def aging(tabs, site):
    """Two tabs on a copy of the test library, whose files' times can be set.

    Yields:
        Callable: aging(changed, rebuilt=0) writes the library's last change
        and its data's build as so many seconds after the first build. The
        current tab then regains focus, which rereads the change.
    """
    page = tabs.page
    lib = site / "aging tabs"
    shutil.rmtree(lib, ignore_errors=True)
    shutil.copytree(site / "lib", lib, symlinks=True)
    files = {name: (lib / "web" / name).read_text() for name in ("silStamp.js", "imageData.js")}
    first = built(page)

    def age(changed, rebuilt=0):
        for name, text in files.items():
            text = re.sub(r'"changed":\d+', f'"changed":{first + changed}', text)
            text, n = re.subn(r'"built":\d+', f'"built":{first + rebuilt}', text, count=1)
            assert n == 1
            (lib / "web" / name).write_text(text)
        page.driver.execute_script("window.dispatchEvent(new Event('focus'))")
        page.wait(lambda d: d.execute_script(
            "return window.SIL_STAMP.changed") == first + changed)

    age(0)
    for i in (1, 0):
        tabs.to(i)
        page.open("tree=open", library=lib.name)
        page.wait_count("3")
    yield age


def warned(page):
    """The tree changes the manifest marks as made from old data.

    Args:
        page: The WebSIL fixture, with the queued changes dialog open.

    Returns:
        list[str]: Their lines, eg ["TAGRENAME='Meme -> Joke'"].
    """
    lines = page.el("#manifestText").get_attribute("value").splitlines()
    return [next(x for x in lines[i:] if not x.startswith("#"))
            for i, line in enumerate(lines) if line.startswith("# CHECK THIS")]


def test_a_tree_change_from_old_data_is_marked_in_any_tab(page, tabs, aging):
    old = built(page)
    aging(60)
    queue_tree(page, tree_button(page, "Meme"), "TAGRENAME", "Old Joke")
    toast_says(page, "Queued: TAGRENAME='Meme -> Old Joke'. The library has changed since")
    assert queued(page)[0]["built"] == old
    # A tab with the rebuilt data marks that change, and not its own
    aging(60, rebuilt=120)
    tabs.to(1)
    page.open("tree=open", library="aging tabs")
    queue_tree(page, tree_button(page, "Animal/Dog"), "TAGRENAME", "Animal/Hound")
    toast = page.el("#toast").text
    assert "Animal/Hound" in toast and "has changed" not in toast
    page.el("#pendingBtn").click()
    assert warned(page) == ["TAGRENAME='Meme -> Old Joke'"]
    when = page.driver.execute_script(
        "return new Date(arguments[0] * 1000).toLocaleString(undefined, {"
        " timeZone: Intl.DateTimeFormat().resolvedOptions().timeZone, timeZoneName: 'short'})", old)
    text = page.el("#manifestText").get_attribute("value")
    assert f"page data built {when}. The library has" in text


def test_the_open_manifest_marks_a_change_once_the_library_changes(page, tabs, aging):
    queue_tree(page, tree_button(page, "Meme"), "TAGRENAME", "Joke")
    assert "has changed" not in page.el("#toast").text
    page.el("#pendingBtn").click()
    assert warned(page) == []
    aging(60)
    page.wait(lambda d: warned(page) == ["TAGRENAME='Meme -> Joke'"])


def test_a_tree_change_of_unknown_age_is_not_marked(page, tabs, aging):
    save_queue(page, [{"op": "TAGRENAME", "src": "Meme", "target": "Joke", "kind": "tag"}])
    aging(60)
    page.el("#pendingBtn").click()
    assert "TAGRENAME='Meme -> Joke'" in page.el("#manifestText").get_attribute("value")
    assert warned(page) == []


# --- Display settings ---------------------------------------------------


def look(page):
    """How the current tab shows its display settings.

    Args:
        page: The WebSIL fixture.

    Returns:
        dict: fit, layout, gather, theme (None for System) and viewTree.
    """
    return page.driver.execute_script(
        "const on = (id) => document.querySelector(`#${id} [aria-pressed=true]`).dataset;"
        "return {fit: on('fitSeg').fit, layout: on('layoutSeg').layout,"
        " gather: document.getElementById('gatherBtn').getAttribute('aria-pressed') === 'true',"
        " theme: document.documentElement.dataset.theme || null,"
        " viewTree: document.body.classList.contains('fvtree')};")


def choose(page, setting, value):
    """Choose a display setting from the filter popover, opened and closed.

    Args:
        page: The WebSIL fixture.
        setting: 'fit' or 'layout'.
        value: eg 'fill' or 'tags'.

    Returns:
        None
    """
    page.el("#filterBtn").click()
    page.el(f'#{setting}Seg [data-{setting}="{value}"]').click()
    page.el("#filterBtn").click()


PLAIN = {"fit": "fit", "layout": "grid", "gather": False, "theme": None, "viewTree": False}


def test_a_display_setting_saves_only_itself(page, tabs):
    choose(page, "fit", "fill")
    page.el("#themeBtn").click()
    # The other tab loaded before those, and keeps them when it saves its own
    tabs.to(1)
    choose(page, "layout", "tags")
    page.el("#gatherBtn").click()
    saved = {"fit": "fill", "theme": "dark", "layout": "tags", "gather": True}
    assert prefs(page) == saved
    assert look(page) == {**PLAIN, "layout": "tags", "gather": True}
    # Each tab keeps its look until reloaded, then takes all that was saved
    tabs.to(0)
    assert look(page) == {**PLAIN, "fit": "fill", "theme": "dark"}
    opened(page, "tree=open")
    assert look(page) == {**saved, "viewTree": False}


def test_a_setting_put_back_to_its_default_leaves_the_others(page, tabs):
    for i in (0, 1):
        tabs.to(i)
        open_on(page, "Animal/Dog")
    key(page, "t", "p")
    assert prefs(page) == {"viewTree": True, "pixelRatio": 1}
    # This tab's tree is closed, and its ratio the default, so each is a first step
    tabs.to(0)
    assert not look(page)["viewTree"]
    key(page, "t", "t")
    assert prefs(page) == {"pixelRatio": 1}
    tabs.to(1)
    assert look(page)["viewTree"]
    key(page, "p", "p", "p", "p")
    assert prefs(page) == {}


def test_the_last_change_of_one_setting_wins(page, tabs):
    choose(page, "fit", "fill")
    tabs.to(1)
    choose(page, "fit", "fit")
    assert prefs(page) == {"fit": "fit"}
    tabs.to(0)
    assert look(page)["fit"] == "fill"


@pytest.mark.req("WEB-20")
def test_the_address_allows_for_settings_saved_by_another_tab(page, tabs):
    choose(page, "fit", "fill")
    choose(page, "layout", "tags")
    page.el("#gatherBtn").click()
    # Opened now, the address would start with those, unless it says otherwise
    tabs.to(1)
    page.el("#urlBtn").click()
    settings = page.driver.current_url.split("#")[1]
    assert settings == "tiles=fit&gather=off&layout=grid&tree=open"
    opened(page, settings)
    assert look(page) == PLAIN


@pytest.mark.parametrize("saved", ["{not JSON", "null", "5"])
def test_unreadable_display_settings_are_replaced(page, tabs, saved):
    page.driver.execute_script("localStorage.setItem('websil:prefs', arguments[0]);", saved)
    opened(page, "tree=open")
    assert look(page) == PLAIN
    page.el("#gatherBtn").click()
    assert prefs(page) == {"gather": True}


# --- Pinned tags --------------------------------------------------------


@pytest.mark.req("WEB-52")
@pytest.mark.parametrize("deaf", [False, True])
def test_pins_from_both_tabs_are_kept(page, tabs, deaf):
    if deaf:
        deafen(page)
    tabs.to(1)
    pin(page, tree_button(page, "Animal/Dog"))
    pin(page, tree_button(page, "Meme"))
    tabs.to(0)
    pin(page, tree_button(page, "Animal/Cat"))
    assert saved_pins(page) == ["Animal/Dog", "Meme", "Animal/Cat"]
    pin(page, tree_button(page, "Meme"), "Unpin tag")
    tabs.to(1)
    pin(page, tree_button(page, "Animal/Cat"), "Unpin tag")
    assert saved_pins(page) == ["Animal/Dog"]


@pytest.mark.req("WEB-52", "WEB-40")
@pytest.mark.parametrize("before,label,after", [
    ([], "Pin tag", ["Meme"]),
    (["Meme"], "Unpin tag", []),
])
def test_a_stale_pin_entry_does_what_it_said(page, tabs, before, label, after):
    save_pins(page, json.dumps(before))
    deafen(page)
    open_tree_menu(page, tree_button(page, "Meme"))
    assert ops(page)[0] == label
    tabs.to(1)
    pin(page, tree_button(page, "Meme"), label)
    tabs.to(0)
    # Done already in the other tab: done again, not undone
    assert ops(page)[0] == label
    pick_op(page, label)
    assert saved_pins(page) == after


@pytest.mark.req("WEB-52", "WEB-40")
def test_an_open_tree_menu_takes_up_pins(page, tabs):
    open_tree_menu(page, tree_button(page, "Meme"))
    tabs.to(1)
    save_pins(page, '["Meme"]')
    tabs.to(0)
    page.wait(lambda d: ops(page)[0] == "Unpin tag")
    pick_op(page, "Unpin tag")
    assert saved_pins(page) == []


@pytest.mark.req("WEB-52", "WEB-40")
def test_open_child_tag_entries_follow_another_tab(page, tabs):
    active = "return document.activeElement.textContent"
    open_tree_menu(page, tree_button(page, "Animal"))
    assert ops(page)[:3] == ["Pin tag", "Pin all 2 child tags", "MAP"]
    pick_op(page, "MAP")
    page.el("#trInput").send_keys("Me")
    for pins, kids in ((["Animal/Dog"], ["Pin all 2 child tags", "Unpin 1 child tag"]),
                       (["Animal/Dog", "Animal/Cat"], ["Unpin 2 child tags"]),
                       ([], ["Pin all 2 child tags"])):
        shown = ["Pin tag", *kids, "MAP"]
        tabs.to(1)
        save_pins(page, json.dumps(pins))
        tabs.to(0)
        page.wait(lambda d: ops(page)[:len(shown)] == shown)
        # The box open, and what was typed in it, stay
        assert page.visible("#trBox")
        assert page.el("#trInput").get_attribute("value") == "Me"
    # The focus goes to the entry that takes the place of its own
    page.driver.execute_script("document.querySelector('[data-op=PINKIDS]').focus()")
    tabs.to(1)
    save_pins(page, '["Animal/Dog", "Animal/Cat"]')
    tabs.to(0)
    page.wait(lambda d: page.driver.execute_script(active) == "Unpin 2 child tags")


@pytest.mark.req("WEB-52", "WEB-40")
def test_stale_child_tag_entries_undo_nothing(page, tabs):
    deafen(page)
    open_tree_menu(page, tree_button(page, "Animal"))
    tabs.to(1)
    save_pins(page, '["Animal/Dog", "Animal/Cat"]')
    tabs.to(0)
    pick_op(page, "Pin all 2 child tags")
    assert toast_says(page, "inned") == "Already pinned"
    assert saved_pins(page) == ["Animal/Dog", "Animal/Cat"]


@pytest.mark.req("WEB-52")
def test_regaining_focus_shows_pins_not_announced(page, tabs):
    open_tree_menu(page, tree_button(page, "Meme"))
    deafen(page, ["storage"])
    tabs.to(1)
    save_pins(page, '["Meme"]')
    tabs.to(0)
    page.driver.execute_script("window.dispatchEvent(new Event('focus'))")
    assert ops(page)[0] == "Unpin tag"


@pytest.mark.req("WEB-52")
def test_pins_the_browser_will_not_save_stay_in_their_tab(page, tabs):
    page.driver.execute_script(
        "window.__set = Storage.prototype.setItem;"
        "Storage.prototype.setItem = () => { throw new Error('full'); };")
    pin(page, tree_button(page, "Meme"))
    assert saved_pins(page) is None
    tabs.to(1)
    pin(page, tree_button(page, "Animal/Dog"))
    tabs.to(0)
    for path in ("Meme", "Animal/Dog"):
        assert pin_label(page, tree_button(page, path)) == "Unpin tag"
    # Once it can save, both tabs' pins are kept
    page.driver.execute_script("Storage.prototype.setItem = window.__set;")
    pin(page, tree_button(page, "Animal/Cat"))
    assert saved_pins(page) == ["Animal/Dog", "Meme", "Animal/Cat"]


@pytest.mark.req("WEB-52")
def test_a_pinned_chip_does_what_it_showed(page, tabs):
    save_pins(page, '["Animal/Dog", "Meme", "SILCOPY"]')
    deafen(page)
    h = image_hash(page, "Animal/Dog")
    open_menu(page, tile(page, h))
    before = pane(page)
    assert before == [("Dog", "has"), ("Meme", ""), ("SILCOPY", "")]
    tabs.to(1)
    changed = [tag(h, "Meme"), tag(h, "Animal/Dog", op="UNTAG"),
               {"op": "COPY", "tags": [], "hashes": [h]}]
    save_queue(page, changed)
    tabs.to(0)
    # All done already in the other tab: each is left so, not undone
    assert pane(page) == before
    chip(page, "Meme").click()
    assert "Already done in another tab: add Meme to this image" in toast_says(page, "Already")
    # The first click took up the queue, so the others now show it
    assert pane(page) == [("Dog", "removing"), ("Meme", "adding"), ("SILCOPY", "op")]
    assert queued(page) == changed


@pytest.mark.req("WEB-52", "WEB-27")
@pytest.mark.parametrize("before,after,says", [
    ([], ["COPY"], "Already queued: SILCOPY"),
    (["COPY"], [], "Already unqueued in another tab: copy this image to another library"),
])
def test_a_stale_pinned_operation_does_what_it_showed(page, tabs, before, after, says):
    def copies(h, ops):
        return [{"op": op, "tags": [], "hashes": [h]} for op in ops]

    h = image_hash(page, "Animal/Dog")
    save_pins(page, '["SILCOPY"]')
    save_queue(page, copies(h, before))
    opened(page, "tree=open")
    deafen(page)
    open_menu(page, tile(page, h))
    tabs.to(1)
    save_queue(page, copies(h, after))
    tabs.to(0)
    chip(page, "SILCOPY").click()
    assert toast_says(page, "Already") == says
    assert queued(page) == copies(h, after)


@pytest.mark.req("WEB-52", "WEB-48")
def test_an_open_pane_follows_the_other_tab(page, tabs):
    h = image_hash(page, "Animal/Dog")
    open_menu(page, tile(page, h))
    assert not page.visible("#pinPane")
    tabs.to(1)
    save_pins(page, '["Meme"]')
    tabs.to(0)
    page.wait(lambda d: page.visible("#pinPane"))
    assert pane(page) == [("Meme", "")]
    tabs.to(1)
    save_queue(page, [tag(h, "Meme")])
    tabs.to(0)
    page.wait(lambda d: pane(page) == [("Meme", "adding")])
    tabs.to(1)
    save_pins(page, "[]")
    tabs.to(0)
    page.wait(lambda d: not page.visible("#pinPane"))
    assert page.visible("#tagMenu")


@pytest.mark.req("WEB-52")
@pytest.mark.parametrize("deaf", [False, True])
def test_clearing_keeps_a_tag_pinned_since_it_asked(page, tabs, deaf):
    save_pins(page, '["Meme", "Animal/Cat"]')
    if deaf:
        deafen(page)
    open_menu(page, tile(page, image_hash(page, "Animal/Dog")))
    page.el("#pinClear").click()
    tabs.to(1)
    pin(page, tree_button(page, "Animal/Dog"))
    tabs.to(0)
    page.el("#pinDlg .primary").click()
    assert toast_says(page, "Unpinned") == "Unpinned 2 tags"
    assert saved_pins(page) == ["Animal/Dog"]
    assert pane(page) == [("Dog", "has")]


@pytest.mark.req("WEB-52", "WEB-05")
@pytest.mark.parametrize("before,label,after,says", [
    ([], "Remove this tag", ["UNTAG"], "remove Animal/Dog from this image"),
    (["UNTAG"], "Keep this tag", [], "add Animal/Dog to this image"),
])
def test_a_stale_chip_menu_does_what_it_said(page, tabs, before, label, after, says):
    def changes(ops):
        return [tag(h, "Animal/Dog", op=op) for op in ops]

    h = open_on(page, "Animal/Dog")
    save_queue(page, changes(before))
    open_on(page, "Animal/Dog")
    deafen(page)
    chip_menu(page, page.el("#lbCaption .lbtag"))
    tabs.to(1)
    # The other tab does the same, and queues another change
    other = tag(h, "Meme")
    save_queue(page, [*changes(after), other])
    tabs.to(0)
    assert entries(page)[0] == label
    pick(page, label)
    assert toast_says(page, "Already") == "Already done in another tab: " + says
    assert queued(page) == [*changes(after), other]


@pytest.mark.req("WEB-52")
@pytest.mark.parametrize("before,label,after", [
    ([], "Pin this tag", ["Animal/Dog"]),
    (["Animal/Dog"], "Unpin this tag", []),
])
def test_a_stale_chip_menu_pin_does_what_it_said(page, tabs, before, label, after):
    save_pins(page, json.dumps(before))
    open_on(page, "Animal/Dog")
    deafen(page)
    chip_menu(page, page.el("#lbCaption .lbtag"))
    tabs.to(1)
    save_pins(page, json.dumps([*after, "Meme"]))
    tabs.to(0)
    assert entries(page)[1] == label
    pick(page, label)
    assert saved_pins(page) == [*after, "Meme"]


@pytest.mark.req("WEB-52", "WEB-48")
def test_an_open_chip_menu_follows_the_other_tab(page, tabs):
    save_pins(page, '["Meme"]')
    h = image_hash(page, "Animal/Dog")
    open_menu(page, tile(page, h))
    assert chip_menu(page, chip(page, "Meme"))[1] == ["Add this tag", "Unpin this tag"]
    tabs.to(1)
    save_queue(page, [tag(h, "Meme")])
    tabs.to(0)
    page.wait(lambda d: entries(page) == ["Don't add this tag", "Unpin this tag"])
    tabs.to(1)
    save_pins(page, "[]")
    tabs.to(0)
    # The chip it was opened on has gone, but the menu still acts on its tag
    page.wait(lambda d: entries(page) == ["Don't add this tag", "Pin this tag"])
    assert not page.visible("#pinPane")
    pick(page, "Don't add this tag")
    assert queued(page) == []
    assert page.visible("#tagMenu")


@pytest.mark.req("WEB-52", "WEB-20")
def test_a_stale_tab_bookmarks_every_tabs_pins(page, tabs):
    save_pins(page, '["Meme"]')
    deafen(page)
    tabs.to(1)
    save_pins(page, '["Meme", "Animal/Dog"]')
    tabs.to(0)
    assert address(page) == "tree=open&pin=Meme&pin=Animal/Dog"


@pytest.mark.req("WEB-52")
def test_an_address_with_pins_follows_the_other_tab(page, tabs):
    opened(page, "tree=open&pin=Meme")
    tabs.to(1)
    pin(page, tree_button(page, "Animal/Dog"))
    assert fragment(page) == "tree=open"
    tabs.to(0)
    page.wait(lambda d: fragment(page) == "tree=open&pin=Meme&pin=Animal/Dog")


@pytest.mark.req("WEB-52")
def test_a_stale_tabs_address_catches_up_when_it_pins(page, tabs):
    opened(page, "tree=open&pin=Meme")
    deafen(page)
    tabs.to(1)
    pin(page, tree_button(page, "Animal/Dog"))
    pin(page, tree_button(page, "Meme"), "Unpin tag")
    tabs.to(0)
    assert fragment(page) == "tree=open&pin=Meme"
    pin(page, tree_button(page, "Animal/Cat"))
    assert fragment(page) == "tree=open&pin=Animal/Dog&pin=Animal/Cat"


@pytest.mark.req("WEB-52", "WEB-20")
def test_a_stale_tab_asks_by_the_pins_saved_now(page, tabs):
    deafen(page)
    tabs.to(1)
    save_pins(page, '["Meme"]')
    tabs.to(0)
    # Its own copy has no pins, so would take the address's unasked
    page.driver.execute_script("location.hash = 'tree=open&pin=Animal/Dog'")
    answer(page, COMBINE)
    assert saved_pins(page) == ["Meme", "Animal/Dog"]


@pytest.mark.req("WEB-52")
@pytest.mark.parametrize("deaf", [False, True])
@pytest.mark.parametrize("label,after", [
    (COMBINE, ["Meme", "Animal/Cat", "Animal/Dog"]),
    (BOOKMARK, ["Animal/Cat", "Animal/Dog"]),
    (BROWSER, ["Meme", "Animal/Cat"]),
])
def test_a_tag_pinned_while_it_asks_is_kept(page, tabs, deaf, label, after):
    save_pins(page, '["Meme"]')
    opened(page, "pin=Animal/Dog")
    if deaf:
        deafen(page)
    tabs.to(1)
    pin(page, tree_button(page, "Animal/Cat"))
    tabs.to(0)
    # The address waits for the answer
    assert asking(page)
    assert fragment(page) == "pin=Animal/Dog"
    answer(page, label)
    assert saved_pins(page) == after
    assert fragment(page) == "&".join("pin=" + t for t in after)


@pytest.mark.req("WEB-52")
def test_the_pins_chosen_reach_the_other_tabs_address(page, tabs):
    tabs.to(1)
    opened(page, "tree=open&pin=Meme")
    tabs.to(0)
    opened(page, "pin=Animal/Dog")
    answer(page, BOOKMARK)
    tabs.to(1)
    page.wait(lambda d: fragment(page) == "tree=open&pin=Animal/Dog")
    assert not asking(page)
