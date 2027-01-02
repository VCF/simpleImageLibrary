"""WebSIL tests: the menus and what they queue, with a tag tree change queued
(WEB-41). Such a queue entry names tags and no images, which the code asking
how images stand with the queue must allow for.

The page fixture also fails a test on any JavaScript error.
"""

import pytest
from selenium.webdriver.common.action_chains import ActionChains
from selenium.webdriver.common.keys import Keys

from test_chipmenu import INFO, chip_menu, save_queue, tag_el
from test_keepdupe import DUPE, h, keep, open_keep
from test_menu import open_menu, queued
from test_notdupes import not_dupes
from test_pinpane import chip, menu_on, pane, with_pins
from test_selection import toast_says
from test_treemenu import header, open_tree_menu, tree_button, tree_queue
from test_view import key, open_on

pytestmark = pytest.mark.req("WEB-41")

LINK = {"op": "LINK", "src": "Meme", "target": "Reddit/Meme", "kind": "tag"}

# One of each kind the tree menu queues
CHANGES = {
    "link": LINK,
    "child link": {"op": "LINK", "src": "Animal/Joke", "target": "Meme", "kind": "child"},
    "map": {"op": "REMAP", "src": "Meme", "target": "Joke", "kind": "tag"},
    "rename": {"op": "TAGRENAME", "src": "Meme", "target": "Topic/Meme", "kind": "tag"},
    "see also": {"op": "SEEALSO", "src": "Animal/Dog", "target": "Meme", "kind": "tag"},
    "removal": {"op": "LINK", "src": "Funny", "target": "!Meme", "kind": "alias"},
}


@pytest.mark.req("WEB-24")
@pytest.mark.parametrize("change", CHANGES.values(), ids=CHANGES)
def test_the_context_menu_opens(page, change):
    page.open()
    save_queue(page, [change])
    with_pins(page, "Animal/Dog", recents=["Animal/Cat"])
    menu_on(page, "Animal/Dog")
    assert pane(page) == [("Dog", "has")]
    assert tree_queue(page) == [change]


@pytest.mark.req("WEB-24", "WEB-52")
def test_the_full_window_views_menus_open(page):
    page.open()
    save_queue(page, [LINK])
    open_on(page, "Animal/Dog")
    open_menu(page, page.el("#lbMedia img"))
    ActionChains(page.driver).send_keys(Keys.ESCAPE).perform()
    page.wait(lambda d: not page.visible("#tagMenu"))
    key(page, "/")
    page.wait(lambda d: page.visible("#tagMenu"))
    ActionChains(page.driver).send_keys(Keys.ESCAPE).perform()
    page.wait(lambda d: not page.visible("#tagMenu"))
    assert chip_menu(page, tag_el(page, INFO, "Animal/Dog")) == (
        "Animal/Dog", ["Remove this tag", "Pin this tag"])


@pytest.mark.req("WEB-40")
def test_the_tree_menu_opens_after_the_context_menu(page):
    page.open()
    save_queue(page, [LINK])
    page.open("tree=open")
    menu_on(page, "Animal/Dog")
    ActionChains(page.driver).send_keys(Keys.ESCAPE).perform()
    page.wait(lambda d: not page.visible("#tagMenu"))
    open_tree_menu(page, tree_button(page, "Meme"))
    assert header(page) == ["Tag: Meme"]


@pytest.mark.req("WEB-52")
def test_a_pinned_tag_is_queued_beside_it(page):
    page.open()
    save_queue(page, [LINK])
    with_pins(page, "Animal/Cat")
    [dog] = menu_on(page, "Animal/Dog")
    chip(page, "Animal/Cat").click()
    toast_says(page, "Queued: add Animal/Cat to this image")
    assert pane(page) == [("Cat", "adding")]
    assert tree_queue(page) == [LINK]
    chip(page, "Animal/Cat").click()
    toast_says(page, "Unqueued: add Animal/Cat")
    assert pane(page) == [("Cat", "")]
    assert tree_queue(page) == [LINK]


@pytest.mark.req("WEB-50", "WEB-51")
def test_similar_images_are_kept_or_found_not_duplicates(page):
    open_keep(page)
    change = {"op": "LINK", "src": "Solo", "target": "Reddit/Solo", "kind": "tag"}
    save_queue(page, [change])
    open_keep(page)
    not_dupes(page, "Duck Small")
    page.wait(lambda d: not page.visible("#tagMenu"))
    keep(page, "Owl Old")
    page.wait(lambda d: not page.visible("#tagMenu"))
    entries = [(p["op"], p.get("tags"), sorted(p.get("hashes", []))) for p in queued(page)]
    ducks = sorted(h(n) for n in ("Duck Small", "Duck Mid", "Duck Big"))
    assert ("UNTAG", [DUPE], ducks) in entries
    assert ("TAG", ["Bird/Night bird"], [h("Owl Old")]) in entries
    assert [hs for op, _, hs in entries if op == "REMOVE"] == [[h("Owl New")]]
    assert tree_queue(page) == [change]
