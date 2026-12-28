"""WebSIL tests: tag tree clicks replace the required tags, the magnet
(Gather tags) makes them add instead, and the eraser clears tag filters
(WEB-19, WEB-20, WEB-22).

The test library (see conftest.py) holds three images:
  plasma.png       Animal/Dog
  animated.gif     Meme
  transparent.png  Animal/Cat, Meme
"""

import json

import pytest
from selenium.webdriver.common.action_chains import ActionChains
from selenium.webdriver.common.keys import Keys

pytestmark = pytest.mark.req("WEB-22")

TAG = '#treeBody button.tn[data-tag="{}"]'


def tree_click(page, tag, *held):
    """Click a tag in the tag tree, with keys held.

    Args:
        page: The WebSIL fixture, with the tree open and expanded.
        tag: The tag's lowercased path, eg 'animal/dog'.
        *held: Keys to hold, eg Keys.SHIFT.

    Returns:
        None
    """
    el = page.el(TAG.format(tag))
    chain = ActionChains(page.driver)
    for k in held:
        chain.key_down(k)
    chain.click(el)
    for k in reversed(held):
        chain.key_up(k)
    chain.perform()


def open_tree(page, settings=""):
    """Open the page with the tag tree open and every level shown.

    Args:
        page: The WebSIL fixture.
        settings: More address settings, eg 'tag=Meme'.

    Returns:
        None
    """
    page.open("&".join(x for x in (settings, "tree=open") if x))
    page.el("#expandBtn").click()


def prefs(page):
    """The browser's saved display settings.

    Args:
        page: The WebSIL fixture, opened.

    Returns:
        dict: eg {'gather': True}.
    """
    return json.loads(page.driver.execute_script(
        "return localStorage.getItem('websil:prefs') || '{}'"))


def toast_text(page):
    """The toast's text, or None while it is hidden.

    Args:
        page: The WebSIL fixture, opened.

    Returns:
        str | None
    """
    return page.el("#toast").text if page.visible("#toast") else None


def test_click_replaces_required_tags_and_keeps_excluded(page):
    open_tree(page, "tag=Meme&tag=Animal/Cat&tag=!Animal/Dog")
    page.wait_count("1 / 3")
    tree_click(page, "animal")
    assert page.chips() == ["Animal", "!Animal/Dog"]
    page.wait_count("1 / 3")
    page.wait(lambda d: toast_text(page))
    assert toast_text(page).startswith("Replaced Meme, Animal/Cat")
    page.el("#toast button").click()
    assert not page.visible("#toast")
    assert page.chips() == ["Meme", "Animal/Cat", "!Animal/Dog"]
    page.wait_count("1 / 3")


def test_patterns_are_replaced_too(page):
    open_tree(page, "tag=*e*&tag=Animal")
    tree_click(page, "meme")
    assert page.chips() == ["Meme"]
    page.wait_count("2 / 3")
    page.wait(lambda d: toast_text(page))
    assert "Replaced *e*, Animal" in toast_text(page)


def test_one_replaced_filter_gives_no_toast(page):
    open_tree(page, "tag=Meme")
    tree_click(page, "animal")
    assert page.chips() == ["Animal"]
    page.wait_count("2 / 3")
    assert not page.visible("#toast")


def test_click_on_the_only_required_tag_removes_it(page):
    open_tree(page, "tag=Meme&tag=!Animal/Dog")
    tree_click(page, "meme")
    assert page.chips() == ["!Animal/Dog"]
    page.wait_count("2 / 3")
    # Required another way, it is replaced, not removed
    open_tree(page, "tag=%3DMeme")
    tree_click(page, "meme")
    assert page.chips() == ["Meme"]


def test_click_on_an_excluded_tag_requires_it(page):
    open_tree(page, "tag=!Meme&tag=!Animal/Cat")
    page.wait_count("1 / 3")
    tree_click(page, "meme")
    assert page.chips() == ["Meme", "!Animal/Cat"]
    page.wait_count("1 / 3")
    assert not page.visible("#toast")


def test_shift_click_always_adds_an_exclusion(page):
    open_tree(page, "tag=Meme&tag=Animal")
    tree_click(page, "animal/dog", Keys.SHIFT)
    assert page.chips() == ["Meme", "Animal", "!Animal/Dog"]
    # On a tag already excluded, it removes it
    tree_click(page, "animal/dog", Keys.SHIFT)
    assert page.chips() == ["Meme", "Animal"]


@pytest.mark.req("WEB-19")
def test_typed_filters_are_always_added(page):
    page.open("tag=Meme")
    page.el("#filterInput").send_keys("Animal")
    page.wait(lambda d: page.visible("#complete"))
    page.el("#filterInput").send_keys(Keys.ENTER)
    assert page.chips() == ["Meme", "Animal"]
    page.wait_count("1 / 3")


def test_magnet_starts_off_and_explains_itself(page):
    page.open()
    btn = page.el("#gatherBtn")
    assert btn.text == "🧲"
    assert btn.get_attribute("aria-pressed") == "false"
    tip = btn.get_attribute("data-tip")
    assert tip.startswith("Gather tags (off)\n"
                          "Clicking a tag in the tag tree replaces any required tags")
    assert "typed tags are always added" in tip
    # Dimmed while off
    opacity = "return getComputedStyle(arguments[0]).opacity"
    off = float(page.driver.execute_script(opacity, btn))
    btn.click()
    assert btn.get_attribute("aria-pressed") == "true"
    assert btn.get_attribute("data-tip").startswith("Gather tags (on)")
    assert float(page.driver.execute_script(opacity, btn)) > off


def test_magnet_on_adds_and_toggles(page):
    open_tree(page, "tag=Meme")
    page.el("#gatherBtn").click()
    tree_click(page, "animal")
    assert page.chips() == ["Meme", "Animal"]
    page.wait_count("1 / 3")
    assert not page.visible("#toast")
    # A plain click on a filtered tag removes it, however it is filtered
    tree_click(page, "meme")
    assert page.chips() == ["Animal"]
    tree_click(page, "animal/dog", Keys.CONTROL)
    assert page.chips() == ["Animal", "=Animal/Dog"]


@pytest.mark.req("WEB-20")
def test_magnet_is_kept_by_the_browser_and_the_address(page):
    page.open()
    page.el("#gatherBtn").click()
    assert prefs(page).get("gather") is True
    page.open()
    assert page.el("#gatherBtn").get_attribute("aria-pressed") == "true"
    page.el("#urlBtn").click()
    assert page.driver.current_url.endswith("#gather=on")
    # With on kept, the address says when it is off, and keeps it on
    page.open("gather=off")
    assert page.el("#gatherBtn").get_attribute("aria-pressed") == "false"
    page.el("#urlBtn").click()
    assert page.driver.current_url.endswith("#gather=off")
    assert prefs(page).get("gather") is True
    # Turned off by its button, off is kept, and left out of the address
    page.el("#gatherBtn").click()
    page.el("#gatherBtn").click()
    page.el("#urlBtn").click()
    assert "gather" not in page.driver.current_url
    assert prefs(page).get("gather") is False


@pytest.mark.req("WEB-20")
def test_the_address_sets_the_magnet_without_saving_it(page):
    page.open("gather=on")
    assert page.el("#gatherBtn").get_attribute("aria-pressed") == "true"
    assert "gather" not in prefs(page)
    page.el("#urlBtn").click()
    assert page.driver.current_url.endswith("#gather=on")
    page.open("gather=off")
    assert page.el("#gatherBtn").get_attribute("aria-pressed") == "false"
    page.open("gather=maybe")
    assert page.visible("#urlNote")
    assert "gather is on or off" in page.el("#urlNoteBody").text


@pytest.mark.req("WEB-19")
def test_eraser_clears_tag_filters_only(page):
    page.open()
    assert not page.visible("#eraseBtn")
    page.open("tag=Animal&tag=!Animal/Dog&type=png")
    page.wait_count("1 / 3")
    btn = page.el("#eraseBtn")
    assert page.visible("#eraseBtn")
    assert btn.get_attribute("data-tip") == "Clear tag and text filters"
    btn.click()
    assert page.chips() == []
    page.wait_count("2 / 3")
    assert page.el("#typeSel").get_attribute("value") == "png"
    assert not page.visible("#eraseBtn")


@pytest.mark.req("WEB-19")
def test_filter_box_starts_magnifier_eraser_magnet(page):
    page.open("tag=Meme")
    kids = page.driver.execute_script(
        "return [...document.getElementById('filterBox').children]"
        ".slice(0, 4).map((e) => e.id || e.tagName.toLowerCase())")
    assert kids == ["svg", "eraseBtn", "gatherBtn", "filterChips"]


def test_help_explains_replacing_and_the_magnet(page):
    open_tree(page)
    page.el("#treeHelpBtn").click()
    assert "Gather tags" in page.el("#treeHelp").text
    page.el("#treeHelpBtn").click()
    page.el("#filterHelpBtn").click()
    text = page.el("#filterHelp").text
    assert "in place of the required tags" in text and "🧲" in text
