"""WebSIL tests: marking similar images as reviewed (WEB-51).

In the keep library (conftest.py, SIMILAR and KEEP), as for test_keepdupe.py.
"""

import pytest
from selenium.webdriver.common.action_chains import ActionChains
from selenium.webdriver.common.keys import Keys

from test_audio import open_audio
from test_keepdupe import DUPE, h, keep, menu_on, open_keep, queue
from test_selection import modifier_click, toast_says
from test_tabs import save_queue
from test_websil import pending_manifest

pytestmark = pytest.mark.req("WEB-51")


def not_dupes(page, name):
    """Choose 'Not duplicates' on an image's tile.

    Args:
        page: The WebSIL fixture, opened.
        name: Its name in SIMILAR.

    Returns:
        None
    """
    menu_on(page, name)
    page.el("#tmNotDupesBtn").click()


def untagged(page):
    """What is queued to be untagged.

    Args:
        page: The WebSIL fixture, opened.

    Returns:
        dict[str, list[str]]: The hashes, sorted, by tag.
    """
    return {tags[0]: sorted(hashes) for op, tags, hashes in queue(page) if op == "UNTAG"}


@pytest.mark.req("WEB-24")
@pytest.mark.parametrize("settings, name, offered", [
    ("sort=similar", "Duck Mid", True),
    ("sort=similar", "Lone Old", False),
    ("sort=name", "Duck Mid", False),
    # Its only partner is hidden
    ("sort=similar&tag=Solo", "Crop B", False),
])
def test_it_is_offered_where_there_are_similar_images_to_review(page, settings, name, offered):
    open_keep(page, settings)
    menu_on(page, name)
    assert page.el("#tmNotDupes").is_displayed() is offered
    assert page.driver.execute_script(
        "return document.getElementById('tmNotDupes').nextElementSibling.id") == "tmKeep"


def test_it_is_not_offered_without_a_dupetag(page):
    open_audio(page, "sort=similar", library="similar")
    menu_on(page, "Duck Mid")
    assert page.el("#tmKeep").is_displayed()
    assert not page.el("#tmNotDupes").is_displayed()


def test_the_question_mark_explains_it(page):
    open_keep(page)
    menu_on(page, "Duck Mid")
    ActionChains(page.driver).move_to_element(page.el("#tmNotDupesInfo")).perform()
    page.wait(lambda d: page.visible("#tooltip"))
    assert ("this image and the 2 similar images shown with it as reviewed"
            in page.el("#tooltip").text)


def test_it_untags_the_whole_cluster_and_nothing_else(page):
    open_keep(page)
    # Big and Small are joined only by Mid
    not_dupes(page, "Duck Small")
    page.wait(lambda d: not page.visible("#tagMenu"))
    ducks = sorted(h(n) for n in ("Duck Small", "Duck Mid", "Duck Big"))
    assert [(op, tags, sorted(hs)) for op, tags, hs in queue(page)] == [("UNTAG", [DUPE], ducks)]
    toast_says(page, "Queued: remove Check - Dupes from 3 images")
    # Nothing is left to queue
    menu_on(page, "Duck Big")
    assert page.el("#tmKeep").is_displayed()
    assert not page.el("#tmNotDupes").is_displayed()
    page.el("#tmInput").send_keys(Keys.ESCAPE)
    lines = pending_manifest(page)
    assert "UNTAG=" + DUPE in lines
    assert not [n for n in lines if n.startswith("REMOVE")]


def test_every_dupetag_is_removed_where_an_image_has_it(page):
    open_keep(page)
    not_dupes(page, "Crop B")
    assert untagged(page) == {
        DUPE: sorted([h("Crop A"), h("Crop B")]), "Review/Some file": [h("Crop A")]}
    toast_says(page, "Review/Some file")


def test_a_selection_doesn_t_change_what_is_untagged(page):
    open_keep(page)
    for name in ("Owl Old", "Lone Old", "Tie A"):
        modifier_click(page, page.el(f"#grid .tile img[src*='{h(name)}']"), Keys.CONTROL)
    not_dupes(page, "Owl Old")
    assert untagged(page) == {DUPE: sorted([h("Owl Old"), h("Owl New")])}


def test_hidden_images_keep_the_tag(page):
    open_keep(page, "sort=similar&tag=Meme")
    not_dupes(page, "Duck Mid")
    assert untagged(page) == {DUPE: sorted([h("Duck Small"), h("Duck Mid")])}
    toast_says(page, "1 similar image is hidden by the filters, so not untagged")


@pytest.mark.parametrize("op", ["REMOVE", "MOVE"])
def test_an_image_queued_to_leave_is_left_at_that(page, op):
    open_keep(page)
    save_queue(page, [{"op": op, "tags": [], "hashes": [h("Duck Big")]}])
    open_keep(page)
    not_dupes(page, "Duck Small")
    assert queue(page)[0] == (op, None, [h("Duck Big")])
    assert untagged(page) == {DUPE: sorted([h("Duck Small"), h("Duck Mid")])}
    toast_says(page, "1 similar image is still queued to be removed or moved")


def test_there_is_nothing_to_review_once_one_is_kept(page):
    open_keep(page)
    keep(page, "Owl Old")
    menu_on(page, "Owl Old")
    assert not page.el("#tmNotDupes").is_displayed()


def test_a_name_just_typed_is_queued_too(page):
    open_keep(page)
    menu_on(page, "Owl New")
    page.el("#tmName").send_keys(Keys.CONTROL, "a")
    page.el("#tmName").send_keys("Wise owl")
    page.el("#tmNotDupesBtn").click()
    assert ("NAME", "Wise owl", [h("Owl New")]) in queue(page)
    assert untagged(page) == {DUPE: sorted([h("Owl New"), h("Owl Old")])}


@pytest.mark.req("WEB-04")
def test_it_works_in_the_full_window_view(page):
    open_keep(page)
    page.el(f"#grid .tile img[src*='{h('Owl New')}']").click()
    page.wait(lambda d: page.visible("#lightbox"))
    page.driver.execute_script(
        "document.getElementById('lbMedia').dispatchEvent(new MouseEvent('contextmenu',"
        "{bubbles: true, cancelable: true, clientX: 300, clientY: 300}))")
    page.el("#tmNotDupesBtn").click()
    assert untagged(page) == {DUPE: sorted([h("Owl New"), h("Owl Old")])}
