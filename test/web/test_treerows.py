"""WebSIL tests: the tag tree's rows (WEB-21): one line each, and whole on
hover when cut short.

The test library's tree is Animal/{Cat,Dog}, Meme and the LINK alias
Funny -> Meme; see MANIFEST in conftest.py. `seealso` adds SEEALSO links
in Meme and Animal/Dog (see SEEALSO there). Long names are made by
rewriting an entry's text in the page, as no fixture needs one.
"""

import pytest
from selenium.webdriver.common.action_chains import ActionChains

pytestmark = pytest.mark.req("WEB-21")

LONG = "Working Dogs Pulling a Sled Across the Tundra in Winter"

# The box of an element, by selector: [left, top, width, height]
BOX = ("const r = document.querySelector(arguments[0]).getBoundingClientRect();"
       "return [r.left, r.top, r.width, r.height];")


def box(page, css):
    """Where an element is drawn.

    Args:
        page: The WebSIL fixture, opened.
        css: CSS selector of the element.

    Returns:
        list[float]: [left, top, width, height], in pixels.
    """
    return page.driver.execute_script(BOX, css)


def lengthen(page, css, text):
    """Give a tree element a long text, as a long tag name or target would.

    Args:
        page: The WebSIL fixture, with the tree open.
        css: CSS selector of the element, eg a .tn button.
        text: The text to give it.

    Returns:
        None
    """
    page.driver.execute_script(
        "document.querySelector(arguments[0]).textContent = arguments[1]", css, text)


def is_cut(page, css):
    """Whether an element's text is cut short.

    Args:
        page: The WebSIL fixture, opened.
        css: CSS selector of the element.

    Returns:
        bool
    """
    return page.driver.execute_script(
        "const e = document.querySelector(arguments[0]);"
        "return e.scrollWidth > e.clientWidth + 1", css)


DOG = '#treeBody .tn[data-path="Animal/Dog"]'
CAT = '#treeBody .tn[data-path="Animal/Cat"]'
ROW = '#treeBody li:has(> div > .tn[data-path="{}"]) > div'


def test_a_long_name_stays_on_one_line_in_its_level(page):
    page.open("tree=open")
    page.wait_count("3")
    lengthen(page, DOG, LONG)
    dog, cat = box(page, ROW.format("Animal/Dog")), box(page, ROW.format("Animal/Cat"))
    assert dog[3] == cat[3] <= 22
    # The twisty column keeps its width, so the name doesn't slide left
    tw = ROW.format("Animal/Dog") + " > .tw"
    assert box(page, tw)[0] == box(page, ROW.format("Animal/Cat") + " > .tw")[0]
    assert box(page, tw)[2] > 8
    assert is_cut(page, DOG)
    count = ROW.format("Animal/Dog") + " > .n"
    assert not is_cut(page, count)
    right = lambda css: box(page, css)[0] + box(page, css)[2]  # noqa: E731
    assert right(count) <= right("#tree")


def test_a_long_target_gives_way_before_the_name(page):
    page.open("tree=open")
    page.wait_count("3")
    target = ROW.format("Funny") + " > .alias"
    lengthen(page, target, "→ Meme/" + LONG)
    assert is_cut(page, target)
    assert not is_cut(page, '#treeBody .tn[data-path="Funny"]')
    # It keeps a few characters
    assert box(page, target)[2] >= 30


def test_each_level_is_indented_10px(page):
    page.open("tree=open")
    page.wait_count("3")
    animal = box(page, ROW.format("Animal") + " > .tw")[0]
    assert box(page, ROW.format("Animal/Cat") + " > .tw")[0] - animal == 10


def test_a_cut_row_is_shown_whole_on_hover_and_takes_clicks(page):
    page.open("tree=open")
    page.wait_count("3")
    lengthen(page, DOG, LONG)
    assert not page.visible("#treePop")
    ActionChains(page.driver).move_to_element(page.el(DOG)).perform()
    page.wait(lambda d: page.visible("#treePop"))
    pop = page.el("#treePop")
    assert LONG in pop.text and pop.text.endswith("1")
    # Over the row, just right of its twisty
    tw = box(page, ROW.format("Animal/Dog") + " > .tw")
    left, top = box(page, "#treePop")[:2]
    assert left == tw[0] + tw[2]
    assert abs(top - box(page, ROW.format("Animal/Dog"))[1]) <= 2
    assert box(page, "#treePop")[2] > box(page, DOG)[2]
    # A row not cut shows no copy
    ActionChains(page.driver).move_to_element(page.el(CAT)).perform()
    page.wait(lambda d: not page.visible("#treePop"))
    ActionChains(page.driver).move_to_element(page.el(DOG)).perform()
    page.wait(lambda d: page.visible("#treePop"))
    # The click reaches the row under the copy, which goes away
    ActionChains(page.driver).click().perform()
    page.wait_count("1 / 3")
    assert page.chips() == ["Animal/Dog"]
    assert not page.visible("#treePop")
    ActionChains(page.driver).move_to_element(page.el("#grid")).perform()
    assert not page.visible("#treePop")


@pytest.mark.req("WEB-42")
def test_seealso_links_draw_their_prefix_as_an_arrow(page):
    page.open("tree=open", library="seealso")
    page.wait_count("3")
    link = '#treeBody .tn[data-link="Meme/See also - Cat"]'
    arrow = page.driver.execute_script(
        "return document.querySelector(arguments[0]).previousElementSibling.textContent", link)
    assert arrow == "↪"
    assert page.driver.execute_script(
        "return document.querySelector(arguments[0]).textContent", link) == "Cat"
    assert page.el(link).get_attribute("aria-label") == "See also - Cat"
    # Find tag matches the whole name, prefix and all
    page.el("#treeFind").send_keys("see also")
    shown = [b.get_attribute("data-link") for b in page.all("#treeBody .tn") if b.is_displayed()]
    assert [s for s in shown if s] == [
        "Animal/Dog/See also - Meme", "Meme/See also - Cat", "Meme/See also - Dog"]
