"""WebSIL tests: the tag tree's rows (WEB-21): one line each, and whole on
hover when cut short.

The test library's tree is Animal/{Cat,Dog}, Meme and the LINK alias
Funny -> Meme; see MANIFEST in conftest.py. `seealso` adds SEEALSO links
in Meme and Animal/Dog (see SEEALSO there), and `longlinks` links whose
names and targets don't both fit (see LONGLINKS). Other long names are made
by rewriting an entry's text in the page.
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


# For a link's row, by its name button: the widths the name and target are
# drawn at and would need whole, and the width of the target's least text. The
# … is measured apart, as the browser draws it unkerned
LINK_WIDTHS = """
const name = document.querySelector(arguments[0]), to = name.parentElement.querySelector('.alias');
const drawn = (e) => e.getBoundingClientRect().width;
const needs = (e, text) => {
  const c = e.cloneNode(true);
  if (text) c.textContent = text;
  c.style.cssText = 'flex: none; min-width: 0; max-width: none; position: absolute';
  e.parentElement.append(c);
  const w = drawn(c);
  c.remove();
  return w;
};
return {name: drawn(name), nameWhole: needs(name), to: drawn(to), toWhole: needs(to),
  toLeast: needs(to, to.textContent.slice(0, 10)) + needs(to, '…')};
"""

LONG_NAMES = ("Funny Dogs", "Funny Dogs and Cats", "Funny Dogs in Winter")
TOO_LONG_NAME = "Many Funny Dogs of the Far and Frozen North"
SHORT_TARGET = "Many Scaly Things of the Warm and Sunny South"


def link_widths(page, css):
    """How wide a link's name and target are drawn in the tree.

    Args:
        page: The WebSIL fixture, with the tree open.
        css: CSS selector of the link's name button.

    Returns:
        dict: name and to (the target) as drawn, nameWhole and toWhole as
        they need to be shown whole, and toLeast, the width of `→`, 8
        characters and `…`. All in pixels.
    """
    return page.driver.execute_script(LINK_WIDTHS, css)


def check_link_rows(page):
    """Assert that every long link's target is cut before its name.

    Args:
        page: The WebSIL fixture on `longlinks`, with the tree shown.

    Returns:
        None
    """
    # Even a fraction of a pixel short, the browser cuts a name
    for name in LONG_NAMES:
        w = link_widths(page, f'#treeBody .tn[data-path="{name}"]')
        assert w["name"] >= w["nameWhole"], name
        assert w["toLeast"] <= w["to"] < w["toWhole"], name
    w = link_widths(page, f'#treeBody .tn[data-path="{TOO_LONG_NAME}"]')
    assert w["name"] < w["nameWhole"]
    assert w["toLeast"] <= w["to"] <= w["toLeast"] + 3
    # A target of 8 characters is whole, though the name is cut
    w = link_widths(page, f'#treeBody .tn[data-path="{SHORT_TARGET}"]')
    assert w["name"] < w["nameWhole"]
    assert w["to"] >= w["toWhole"]


def test_a_long_target_gives_way_before_the_name(page):
    page.open("tree=open", library="longlinks")
    page.wait_count("3")
    check_link_rows(page)


@pytest.mark.req("WEB-46")
def test_the_full_view_s_tree_cuts_targets_before_names(page):
    page.open(library="longlinks")
    page.wait_count("3")
    page.el("#grid .tile img").click()
    page.wait(lambda d: page.visible("#lbTreeBtn"))
    page.el("#lbTreeBtn").click()
    page.wait(lambda d: page.visible("#treeBody"))
    check_link_rows(page)


def test_a_marked_name_is_whole_too(page):
    # A required tag's name is bold, so wider
    page.open("tree=open", library="longlinks")
    page.wait_count("3")
    name = '#treeBody .tn[data-path="Funny Dogs in Winter"]'
    page.el(name).click()
    page.wait(lambda d: "in" in page.el(name).get_attribute("class").split())
    w = link_widths(page, name)
    assert w["name"] >= w["nameWhole"]


def test_a_seealso_link_s_target_gives_way_before_its_name(page):
    page.open("tree=open", library="longlinks")
    page.wait_count("3")
    page.el("#expandBtn").click()
    w = link_widths(page, '#treeBody .tn[data-link="Reptiles/See also - Sled Dogs"]')
    assert w["name"] >= w["nameWhole"]
    assert w["toLeast"] <= w["to"] < w["toWhole"]


def test_a_link_s_cut_row_is_shown_whole_on_hover(page):
    page.open("tree=open", library="longlinks")
    page.wait_count("3")
    row = page.el(f'#treeBody .tn[data-path="{TOO_LONG_NAME}"]')
    ActionChains(page.driver).move_to_element(row).perform()
    page.wait(lambda d: page.visible("#treePop"))
    assert not is_cut(page, "#treePop .tn")
    assert not is_cut(page, "#treePop .alias")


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
