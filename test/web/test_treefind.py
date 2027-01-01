"""WebSIL tests: Find tag in the tag tree (WEB-42), and the tag tree help.

The test library's tree is Animal/{Cat,Dog}, Meme and the LINK alias
Funny -> Meme; see MANIFEST in conftest.py. `seealso` adds SEEALSO links
in Meme and Animal/Dog (see SEEALSO there).
"""

import pytest
from selenium.webdriver.common.keys import Keys

from test_view import open_on

pytestmark = pytest.mark.req("WEB-42")


def shown(page):
    """The tag tree's entries shown, by path, in order.

    Args:
        page: The WebSIL fixture, opened.

    Returns:
        list[str]: Tag and alias paths, and SEEALSO link paths, eg
        ['Animal', 'Animal/Dog'].
    """
    return [b.get_attribute("data-path") or b.get_attribute("data-link")
            for b in page.all("#treeBody .tn") if b.is_displayed()]


def find(page, text):
    """Type into the Find tag box, replacing what was there.

    Args:
        page: The WebSIL fixture, opened.
        text: What to type, eg 'an+'.

    Returns:
        None
    """
    box = page.el("#treeFind")
    box.clear()
    box.send_keys(text)


def test_find_box_sits_between_the_tree_tools(page):
    page.open("tree=open")
    page.wait_count("3")
    order = page.driver.execute_script(
        "return [...document.querySelector('.treetools').children]"
        ".map((e) => e.id || e.querySelector('input').id)")
    assert order[:4] == ["collapseBtn", "expandBtn", "treeFind", "treeHelpBtn"]
    assert page.el(".treefind svg").is_displayed()


def test_find_matches_a_tags_own_name_in_any_case(page):
    page.open("tree=open")
    page.wait_count("3")
    find(page, "AN")
    # Animal holds 'an'; Cat and Dog below it don't, so it is left closed
    assert shown(page) == ["Animal"]
    assert page.el('#treeBody .tn[data-path="Animal"] mark').text == "An"
    assert page.el('#treeBody .tn[data-path="Animal"]').text == "Animal"
    # Opening it shows what is below it
    page.el('#treeBody li:has(> div > .tn[data-path="Animal"]) > div > .tw').click()
    assert shown(page) == ["Animal", "Animal/Cat", "Animal/Dog"]


def test_find_shows_the_way_to_a_tag_below(page):
    page.open("tree=open")
    page.wait_count("3")
    find(page, "do")
    assert shown(page) == ["Animal", "Animal/Dog"]
    way = page.el('#treeBody li:has(> div > .tn[data-path="Animal"])')
    assert "way" in way.get_attribute("class")
    dog = page.el('#treeBody li:has(> div > .tn[data-path="Animal/Dog"])')
    assert "way" not in dog.get_attribute("class")


def test_find_with_plus_shows_every_tag_below(page):
    page.open("tree=open")
    page.wait_count("3")
    find(page, "an+")
    assert shown(page) == ["Animal", "Animal/Cat", "Animal/Dog"]
    # Aliases match by their own name, not their target's
    find(page, "fun")
    assert shown(page) == ["Funny"]
    find(page, "zz")
    assert shown(page) == []
    assert page.visible("#treeNone")


def test_clearing_find_puts_the_branches_back(page):
    page.open("tree=open")
    page.wait_count("3")
    page.el("#collapseBtn").click()
    assert shown(page) == ["Animal", "Funny", "Meme"]
    find(page, "cat")
    assert shown(page) == ["Animal", "Animal/Cat"]
    page.el("#treeFind").send_keys(Keys.ESCAPE)
    assert page.el("#treeFind").get_attribute("value") == ""
    assert shown(page) == ["Animal", "Funny", "Meme"]
    assert not page.all("#treeBody mark")
    assert not page.visible("#treeNone")
    # A second Escape leaves the box
    page.el("#treeFind").send_keys(Keys.ESCAPE)
    assert page.driver.execute_script("return document.activeElement.id") != "treeFind"


def test_find_does_not_change_the_filters(page):
    page.open("tree=open")
    page.wait_count("3")
    find(page, "dog")
    page.el('#treeBody .tn[data-path="Animal/Dog"]').click()
    page.wait_count("1 / 3")
    assert page.chips() == ["Animal/Dog"]
    assert shown(page) == ["Animal", "Animal/Dog"]


@pytest.mark.req("WEB-21")
def test_a_seealso_jump_clears_a_search_hiding_its_target(page):
    page.open("tree=open", library="seealso")
    page.wait_count("3")
    find(page, "see also - dog")
    assert shown(page) == ["Meme", "Meme/See also - Dog"]
    page.el('#treeBody .tn[data-link="Meme/See also - Dog"]').click()
    assert page.el("#treeFind").get_attribute("value") == ""
    dog = page.el('#treeBody .tn[data-path="Animal/Dog"]')
    assert dog.is_displayed()
    assert "jumped" in dog.get_attribute("class")


@pytest.mark.req("WEB-21", "WEB-22")
def test_tree_help_opens_on_click_and_closes(page):
    page.open("tree=open")
    page.wait_count("3")
    btn = page.el("#treeHelpBtn")
    assert not page.visible("#treeHelp")
    btn.click()
    assert page.el("#treeHelp").is_displayed()
    assert btn.get_attribute("aria-expanded") == "true"
    text = page.el("#treeHelp").text
    assert "Shift+click" in text and "an+" in text
    btn.click()
    assert not page.visible("#treeHelp")
    btn.click()
    page.el("body").send_keys(Keys.ESCAPE)
    assert not page.visible("#treeHelp")
    btn.click()
    page.el("#grid").click()
    assert not page.visible("#treeHelp")


def test_the_x_shows_while_the_box_holds_text_and_clears_it(page):
    page.open("tree=open")
    page.wait_count("3")
    x = page.el("#treeFindClear")
    before = shown(page)
    assert not x.is_displayed()
    find(page, "zzz")
    assert page.visible("#treeNone")
    assert x.get_attribute("data-tip") == "Clear"
    # Inside the box, at its right, clear of its text
    box, r = page.el("#treeFind").rect, x.rect
    assert box["x"] + box["width"] / 2 < r["x"]
    assert r["x"] + r["width"] <= box["x"] + box["width"]
    x.click()
    assert page.el("#treeFind").get_attribute("value") == ""
    assert page.driver.execute_script("return document.activeElement.id") == "treeFind"
    assert not x.is_displayed()
    page.wait(lambda d: not page.visible("#hovertip"))
    assert shown(page) == before
    # Focused, so typing searches again
    page.driver.switch_to.active_element.send_keys("do")
    assert shown(page) == ["Animal", "Animal/Dog"]
    assert x.is_displayed()
    page.el("#treeFind").send_keys(Keys.ESCAPE)
    assert not x.is_displayed()


@pytest.mark.req("WEB-46")
def test_the_x_clears_in_the_full_window_view_too(page):
    open_on(page, "Animal/Dog")
    page.el("body").send_keys("t")
    page.wait(lambda d: page.el("#treeFind").is_displayed())
    find(page, "cat")
    page.el("#treeFindClear").click()
    assert page.el("#treeFind").get_attribute("value") == ""
    assert page.driver.execute_script("return document.activeElement.id") == "treeFind"
    # Its keys are the box's, not the view's
    page.driver.switch_to.active_element.send_keys("t")
    assert page.el("#treeFind").is_displayed()
    assert page.visible("#lightbox")
