"""WebSIL in a real browser: loading, tag filters, the address and views.

The library (see conftest.py) holds three images:
  plasma.png       Animal/Dog        named 'Spotted dog' (Spotted dog~2)
  animated.gif     Meme              named 'spotted dog' (spotted dog~1)
  transparent.png  Animal/Cat, Meme  no name
"""

import re
import shutil

import pytest
from selenium.webdriver.common.action_chains import ActionChains
from selenium.webdriver.common.keys import Keys


@pytest.mark.req("WEB-03")
def test_page_shows_every_image(page):
    page.open()
    assert page.driver.title == "lib · WebSIL"
    assert page.el("#brand").get_attribute("data-tip") == "lib · WebSIL"
    page.wait_count("3")
    assert len(page.all("#grid .tile")) == 3
    assert not page.visible("#empty")


@pytest.mark.parametrize("settings, count", [
    ("tag=Animal", "2 / 3"),
    ("tag=animal/dog", "1 / 3"),
    ("tag=Meme&tag=!Animal", "1 / 3"),
    ("tag=Animal/*", "2 / 3"),
    ("tag=*cat*", "1 / 3"),
    ("tag=Animal%0AMeme", "1 / 3"),
])
@pytest.mark.req("WEB-19", "WEB-20")
def test_tag_filters_in_the_address(page, settings, count):
    page.open(settings)
    page.wait_count(count)
    assert len(page.all("#grid .tile")) == int(count.split()[0])


@pytest.mark.req("WEB-19")
def test_exact_filter_leaves_out_tags_below(page):
    # No image is tagged Animal itself, only Animal/Cat and Animal/Dog
    page.open("tag=%3DAnimal")
    page.wait_count("0 / 3")
    assert page.visible("#empty")
    assert "No files match" in page.el("#empty").text


@pytest.mark.parametrize("settings, count", [
    ("tag=Big%20Pet", "2 / 3"),
    ("tag=big%20pet/good%20dog", "2 / 3"),
    ("tag=Animal/Dog", "2 / 3"),
    ("tag=Animal/Cat", "2 / 3"),
    ("tag=%3DBig%20Pet", "0 / 3"),
    ("tag=Big%20Pet/*", "0 / 3"),
])
@pytest.mark.req("WEB-19")
def test_filters_follow_link_aliases_below_a_tag(page, settings, count):
    # See LINKED in conftest.py: Big Pet/Good Dog -> Animal/Dog, whose
    # Kitty -> Animal/Cat, whose Back -> Big Pet. Exact filters and
    # patterns follow no aliases
    page.open(settings, library="linked")
    page.wait_count(count)
    assert not page.errors()


@pytest.mark.req("WEB-19", "WEB-21", "WEB-28")
def test_counts_follow_link_aliases_below_a_tag(page):
    page.open("tree=open", library="linked")
    page.wait_count("3")
    assert complete_rows(page, "#filterInput", "big pet")[0] == ["Big Pet", "2"]
    counts = page.driver.execute_script(
        "return [...document.querySelectorAll('#treeBody .tn')]"
        ".filter((n) => n.nextElementSibling.className === 'n')"
        ".map((n) => [n.textContent, n.nextElementSibling.textContent])")
    assert ["Big Pet", "2"] in counts
    assert ["Animal", "2"] in counts


@pytest.mark.req("WEB-20")
def test_unusable_address_settings_are_listed(page):
    page.open("colour=red&sort=sideways&tag=Meme")
    page.wait_count("2 / 3")
    assert page.visible("#urlNote")
    rows = [r.text for r in page.all("#urlNoteBody tr")]
    assert rows == ["colour=red unknown setting",
                    "sort=sideways sort is one of newest, oldest, name, largest, "
                    "smallest, random"]
    page.el("#urlNote").click()
    assert not page.visible("#urlNote")


@pytest.mark.req("WEB-19")
def test_filter_box_adds_and_backspace_removes(page):
    page.open()
    box = page.el("#filterInput")
    box.send_keys("meme")
    page.wait(lambda d: page.visible("#complete"))
    box.send_keys(Keys.ENTER)
    page.wait_count("2 / 3")
    assert page.chips() == ["Meme"]
    box.send_keys(Keys.BACKSPACE)
    page.wait_count("3")
    assert page.chips() == []


@pytest.mark.req("WEB-19")
def test_filter_help_opens_and_closes_every_way(page):
    page.open()
    page.wait_count("3")

    def shown():
        expanded = page.el("#filterHelpBtn").get_attribute("aria-expanded")
        assert expanded == str(page.visible("#filterHelp")).lower()
        return page.visible("#filterHelp")

    assert not shown()
    page.el("#filterHelpBtn").click()
    assert shown()
    page.el("#filterHelpBtn").click()
    assert not shown()
    page.el("body").send_keys("?")
    assert shown()
    page.el("body").send_keys("?")
    assert not shown()
    # ? typed in a box is text; Escape there closes the help
    page.el("#filterHelpBtn").click()
    page.el("#filterInput").send_keys("?")
    assert shown()
    page.el("#filterInput").send_keys(Keys.ESCAPE)
    assert not shown()
    page.el("#filterHelpBtn").click()
    page.el("#filterHelp").click()
    assert shown()
    page.el("#count").click()
    assert not shown()


@pytest.mark.req("WEB-22")
def test_tag_tree_requires_and_excludes(page):
    page.open()
    page.el("#treeBtn").click()
    assert page.visible("#tree")
    page.el('#treeBody button.tn[data-tag="animal"]').click()
    page.wait_count("2 / 3")
    meme = page.el('#treeBody button.tn[data-tag="meme"]')
    ActionChains(page.driver).key_down(Keys.SHIFT).click(meme).key_up(Keys.SHIFT).perform()
    page.wait_count("1 / 3")
    assert page.chips() == ["Animal", "!Meme"]
    # A plain click on a tag in the filter removes it
    page.el('#treeBody button.tn[data-tag="animal"]').click()
    page.wait_count("1 / 3")
    assert page.chips() == ["!Meme"]


@pytest.mark.req("WEB-22")
@pytest.mark.parametrize("held", [Keys.ALT, Keys.CONTROL, Keys.META],
                         ids=["alt", "ctrl", "cmd"])
def test_tag_tree_modifier_click_filters_exactly(page, held):
    # Alt+click alone is often taken by the desktop (eg MATE moves the
    # window), so Ctrl and Cmd do the same
    page.open("tree=open")
    page.wait_count("3")
    page.el("#expandBtn").click()
    animal = page.el('#treeBody button.tn[data-tag="animal"]')
    dog = page.el('#treeBody button.tn[data-tag="animal/dog"]')
    modifier_click = lambda el, *keys: ActionChains(page.driver).key_down(keys[0]) \
        .key_down(keys[-1]).click(el).key_up(keys[-1]).key_up(keys[0]).perform()  # noqa: E731
    modifier_click(dog, held)
    page.wait_count("1 / 3")
    assert page.chips() == ["=Animal/Dog"]
    assert "exact" in dog.get_attribute("class")
    # No image is tagged Animal itself; with Gather tags off, it replaces
    # the required filter
    modifier_click(animal, held)
    page.wait_count("0 / 3")
    assert page.chips() == ["=Animal"]
    assert "exact" not in dog.get_attribute("class")
    # Again the same way removes it
    modifier_click(animal, held)
    page.wait_count("3")
    assert page.chips() == []
    # With Shift, it switches to excluding exactly
    modifier_click(dog, Keys.SHIFT, held)
    page.wait_count("2 / 3")
    assert page.chips() == ["!=Animal/Dog"]
    assert "out" in dog.get_attribute("class")


@pytest.mark.req("WEB-20")
def test_bookmark_button_round_trip(page):
    page.open()
    page.el("#treeBtn").click()
    page.el('#treeBody button.tn[data-tag="animal"]').click()
    page.el("#filterBtn").click()
    page.el('#sortSel option[value="date-asc"]').click()
    page.el("#urlBtn").click()
    page.wait(lambda d: page.visible("#toast"))
    assert "URL updated" in page.el("#toast").text
    url = page.driver.current_url
    assert url.endswith("#tag=Animal&sort=oldest&tree=open")
    # The same address, loaded afresh, gives the same view
    page.open(url.split("#", 1)[1])
    page.wait_count("2 / 3")
    assert page.chips() == ["Animal"]
    assert page.el("#sortSel").get_attribute("value") == "date-asc"
    assert page.visible("#tree")


@pytest.mark.req("WEB-20")
def test_editing_the_address_refilters(page):
    page.open("tag=Animal")
    page.wait_count("2 / 3")
    page.driver.execute_script("location.hash = 'tag=Meme&tag=!Animal'")
    page.wait_count("1 / 3")
    assert page.chips() == ["Meme", "!Animal"]


@pytest.mark.req("WEB-04")
def test_lightbox_opens_on_click_and_closes_on_escape(page):
    page.open()
    page.wait_count("3")
    page.el("#grid .tile").click()
    page.wait(lambda d: page.visible("#lightbox"))
    assert page.all("#lbMedia img, #lbMedia video")
    page.el("body").send_keys(Keys.ESCAPE)
    page.wait(lambda d: not page.visible("#lightbox"))


@pytest.mark.req("WEB-30")
def test_grid_is_hidden_behind_the_lightbox(page):
    page.open()
    page.wait_count("3")

    def grid_visibility():
        return page.driver.execute_script(
            "return getComputedStyle(document.getElementById('grid')).visibility")

    assert grid_visibility() == "visible"
    page.el("#grid .tile").click()
    page.wait(lambda d: page.visible("#lightbox"))
    # Covered alone, the grid's animations would keep running
    assert grid_visibility() == "hidden"
    page.el("body").send_keys(Keys.ESCAPE)
    page.wait(lambda d: not page.visible("#lightbox"))
    assert grid_visibility() == "visible"


@pytest.mark.req("WEB-01")
def test_unbuilt_library_says_how_to_build(page):
    page.open(library="unbuilt")
    page.wait(lambda d: page.visible("#empty"))
    text = page.el("#empty").text
    assert "has not been built yet" in text
    assert "BUILDWEB" in text
    assert not page.el("#filterInput").is_enabled()


def saved_queue_manifest(page, queue, tag="Meme"):
    """Load the page with a saved queue of changes, and read its manifest.

    Args:
        page: The WebSIL fixture.
        queue: Queue entries without hashes; each is given the hash of
            an image having the tag.
        tag: The tag the image has, as the data spells it.

    Returns:
        str: The manifest the queued changes dialog shows, or '' if
        nothing is queued.
    """
    page.open()
    page.wait_count("3")
    h = page.driver.execute_script(
        "const d = window.SIL_DATA, n = d.tags.indexOf(arguments[0]);"
        "return d.images.find((i) => i[4].includes(n))[0];", tag)
    for p in queue:
        p["hashes"] = [h]
    return queue_manifest(page, queue)


def queue_manifest(page, queue):
    """Save a queue of changes, reload the page, and read its manifest.

    Args:
        page: The WebSIL fixture, with the library open.
        queue: Queue entries, with hashes of the library's images.

    Returns:
        str: The manifest the queued changes dialog shows, or '' if
        nothing is queued.
    """
    page.driver.execute_script(
        "localStorage.setItem('websil:' + window.SIL_DATA.library,"
        " JSON.stringify({pending: arguments[0]}));", queue)
    page.open()
    page.wait_count("3")
    page.el("#pendingBtn").click()
    boxes = page.all("#manifestText")
    text = boxes[0].get_attribute("value") if boxes else ""
    page.driver.execute_script("localStorage.clear()")
    return text


@pytest.mark.req("WEB-23")
def test_tag_after_untag_leaves_no_stale_untag(page):
    # As left after a manifest ran: Meme removed, then added back. The
    # image has Meme, so the old UNTAG must not survive to the next manifest
    text = saved_queue_manifest(page, [
        {"op": "UNTAG", "tags": ["Meme"]},
        {"op": "TAG", "tags": ["Meme"]},
    ])
    assert text == ""


@pytest.mark.req("WEB-23")
def test_untag_after_tag_is_kept(page):
    text = saved_queue_manifest(page, [
        {"op": "TAG", "tags": ["Meme", "Fun"]},
        {"op": "UNTAG", "tags": ["Meme"]},
    ])
    lines = text.splitlines()
    assert "UNTAG=Meme" in lines
    assert "TAG=Fun" in lines
    assert "TAG=Meme" not in lines


@pytest.mark.parametrize("tag, queued", [
    ("Meme", "Funny"),          # LINK alias of Meme
    ("Meme", "funny"),
    ("Animal/Dog", "Doge"),     # REMAPped to Animal/Dog
    ("Animal/Dog", "DOGE"),
])
@pytest.mark.req("WEB-23")
def test_tag_by_alias_or_remap_is_done(page, tag, queued):
    assert saved_queue_manifest(page, [{"op": "TAG", "tags": [queued]}], tag) == ""


@pytest.mark.req("WEB-23")
def test_same_tag_changes_share_one_block(page):
    # Changes queued in turn are written one block per op and tags, in the
    # order each was first queued, each image once
    page.open()
    page.wait_count("3")
    dog, cat, gif = page.driver.execute_script(
        "const d = window.SIL_DATA, has = (i, t) => i[4].includes(d.tags.indexOf(t));"
        "return [d.images.find((i) => has(i, 'Animal/Dog'))[0],"
        " d.images.find((i) => has(i, 'Animal/Cat'))[0],"
        " d.images.find((i) => has(i, 'Meme') && !has(i, 'Animal/Cat'))[0]];")
    text = queue_manifest(page, [
        {"op": "TAG", "tags": ["Foo"], "hashes": [dog]},
        {"op": "TAG", "tags": ["Bar"], "hashes": [cat]},
        {"op": "TAG", "tags": ["Foo"], "hashes": [cat]},
        {"op": "TAG", "tags": ["Bar"], "hashes": [gif]},
        {"op": "UNTAG", "tags": ["Meme"], "hashes": [cat]},
        {"op": "TAG", "tags": ["Foo", "Bar"], "hashes": [dog]},
        {"op": "TAG", "tags": ["Foo"], "hashes": [gif, dog]},
        {"op": "UNTAG", "tags": ["Meme"], "hashes": [gif]},
    ])
    lines = text.splitlines()
    assert lines[lines.index("TAG=Foo") - 1:] == [
        "", "TAG=Foo", dog, cat, gif,
        "", "TAG=Bar", cat, gif,
        "", "TAG=", "UNTAG=Meme", cat, gif,
        "", "UNTAG=", "TAG=Foo,Bar", dog,
        "TAG=",
    ]


@pytest.mark.req("WEB-23")
def test_untag_cancels_tag_queued_by_alias(page):
    # Without this, TAG=Funny stays queued, and adds Meme back next time
    text = saved_queue_manifest(page, [
        {"op": "TAG", "tags": ["Funny"]},
        {"op": "UNTAG", "tags": ["Meme"]},
    ])
    lines = text.splitlines()
    assert "UNTAG=Meme" in lines
    assert "TAG=Funny" not in lines


@pytest.mark.req("REQ-15", "WEB-27")
def test_queued_gif_export_is_a_makegif_line(page):
    text = saved_queue_manifest(page, [
        {"op": "TAG", "tags": ["Fun"]},
        {"op": "MAKEGIF", "tags": []},
        {"op": "REMOVE", "tags": []},
    ])
    lines = text.splitlines()
    h = lines[lines.index("TAG=Fun") + 1]
    # After the tag changes end, and before a removal of the same image
    assert lines.index("TAG=") < lines.index("MAKEGIF=" + h) < lines.index("REMOVE")
    assert any(ln.startswith("# Export 1 image(s) as animated GIF") for ln in lines)


@pytest.mark.req("REQ-15", "WEB-27")
def test_silmakegif_is_offered_as_an_operation(page):
    page.open()
    page.wait_count("3")
    ActionChains(page.driver).context_click(page.all("#grid .tile")[0]).perform()
    page.wait(lambda d: page.el("#tmInput").is_displayed())
    rows = complete_rows(page, "#tmInput", "silmake")
    assert ["SILMAKEGIF", "SIL: export as animated GIF"] in rows


def complete_rows(page, box, text):
    """Type into a tag box and read the tags its autocomplete list offers.

    The filter box's text match (WEB-47) is left out: see test_textfilter.py.

    Args:
        page: The WebSIL fixture, with the box shown.
        box: CSS selector of the input, eg '#filterInput'.
        text: What to type.

    Returns:
        list[list[str]]: Each row's [tag, note], eg [['Animal/Dog', '← Doge']].
    """
    page.el(box).send_keys(text)
    page.wait(lambda d: page.visible("#complete"))
    return page.driver.execute_script(
        "return [...document.querySelectorAll('#complete > div')]"
        ".filter((r) => !r.querySelector('.text'))"
        ".map((r) => [...r.children].map((s) => s.textContent))")


@pytest.mark.req("WEB-28")
@pytest.mark.parametrize("typed", ["doge", "DOG", "anim"])
def test_autocomplete_offers_remap_target_once(page, typed):
    # REMAP Doge -> Animal/Dog: the tag is found by the source's name, but
    # never listed twice when both names match
    page.open()
    page.wait_count("3")
    tags = [t for t, _ in complete_rows(page, "#filterInput", typed)]
    assert tags.count("Animal/Dog") == 1
    assert "Doge" not in tags


@pytest.mark.req("WEB-28")
@pytest.mark.parametrize("typed, tags", [
    ("space", ["Space", "SciFi/Spaceship", "Space/Galaxy"]),
    ("SPAC", ["SciFi/Spaceship", "Space", "Space/Galaxy"]),
    ("space/galaxy", ["Space/Galaxy"]),
])
def test_autocomplete_lists_the_whole_tag_typed_then_by_images(page, typed, tags):
    # See POPULAR in conftest.py: SciFi/Spaceship 4 images, Space 2,
    # Space/Galaxy 1. Only a tag typed in full jumps the count
    page.open(library="popular")
    page.wait_count("9")
    assert [t for t, _ in complete_rows(page, "#filterInput", typed)] == tags


@pytest.mark.req("WEB-28")
def test_autocomplete_names_the_remap_source_matched(page):
    page.open()
    page.wait_count("3")
    assert complete_rows(page, "#filterInput", "doge") == [["Animal/Dog", "← Doge"]]


@pytest.mark.req("WEB-28")
@pytest.mark.parametrize("typed", ["dog", "DOG"])
def test_autocomplete_names_no_source_when_the_tag_matches(page, typed):
    # 'Doge' matches 'dog' better than 'Animal/Dog' does, but the tag's own
    # name would have found it, so it shows its count
    page.open()
    page.wait_count("3")
    assert complete_rows(page, "#filterInput", typed) == [["Animal/Dog", "1"]]


@pytest.mark.req("WEB-28")
def test_remap_source_is_not_offered_as_a_new_tag(page):
    page.open()
    page.wait_count("3")
    ActionChains(page.driver).context_click(page.all("#grid .tile")[0]).perform()
    page.wait(lambda d: page.el("#tmInput").is_displayed())
    rows = complete_rows(page, "#tmInput", "Doge")
    assert rows == [["Animal/Dog", "← Doge"]]


@pytest.mark.req("WEB-21")
def test_tag_tree_tools_are_icons_pinned_at_the_top(page):
    page.open("tree=open")
    page.wait_count("3")
    tips = [b.get_attribute("data-tip") for b in page.all(".treetools button")]
    assert tips == ["Collapse all", "Expand all", "Tag tree help"]
    page.el("#collapseBtn").click()
    assert not page.all("#treeBody li li")[0].is_displayed()
    page.el("#expandBtn").click()
    assert page.all("#treeBody li li")[0].is_displayed()
    # A tree longer than the pane scrolls under the tools, which stay put
    top = "return document.querySelector('.treetools').getBoundingClientRect().top"
    before = page.driver.execute_script(top)
    page.driver.execute_script(
        "const b = document.getElementById('treeBody');"
        "for (let i = 0; i < 100; i++) b.append(document.createElement('br'));"
        "document.getElementById('tree').scrollTop = 500;")
    assert page.driver.execute_script("return document.getElementById('tree').scrollTop") > 0
    assert page.driver.execute_script(top) == before


# JavaScript for a tag's own entry in the tag tree, by lowercased path
# (arguments[0]): not an alias of it, which has the same data-tag
TREE_TAG = ("[...document.querySelectorAll('#treeBody button.tn[data-tag]')]"
            ".find((b) => b.dataset.tag === arguments[0]"
            " && !b.parentElement.querySelector('.alias'))")


def tree_rows(page, tag):
    """The entries a tag tree branch lists, in order.

    Args:
        page: The WebSIL fixture, with the tree open.
        tag: Lowercased path of the tag whose branch to read, eg 'meme'.

    Returns:
        list[list[str]]: Each entry's [name, class, note], eg
        ['Cat', 'tn see', '→ Animal/Cat'], a SEEALSO link's name
        drawn without its 'See also - ' prefix.
    """
    return page.driver.execute_script(
        f"const li = {TREE_TAG}.closest('li');"
        "return [...li.querySelectorAll(':scope > ul > li > div')]"
        ".map((d) => d.querySelector(':scope > .tn'))"
        ".map((t) => [t.textContent, t.className, t.nextElementSibling.textContent])",
        tag)


@pytest.mark.req("WEB-21")
def test_tag_tree_lists_see_also_links_first_and_colored(page):
    # See SEEALSO in conftest.py
    page.open("tree=open", library="seealso")
    page.wait_count("3")
    assert tree_rows(page, "meme") == [
        ["Cat", "tn see", "→ Animal/Cat"],
        ["Dog", "tn see", "→ Animal/Dog"]]
    assert tree_rows(page, "animal/dog") == [["Meme", "tn see", "→ Meme"]]
    color = ("return getComputedStyle(document.querySelector(arguments[0])).color")
    assert (page.driver.execute_script(color, "#treeBody .tn.see")
            != page.driver.execute_script(color, "#treeBody .tn[data-tag='animal']"))
    # Counts don't go through them: Meme has its own 2 images, no more
    counts = page.driver.execute_script(
        "return [...document.querySelectorAll('#treeBody .tn[data-tag]')]"
        ".map((n) => [n.textContent, n.nextElementSibling.textContent])")
    assert ["Meme", "2"] in counts
    assert not page.errors()


@pytest.mark.req("WEB-21", "WEB-22")
def test_see_also_click_jumps_to_its_tag_without_filtering(page):
    page.open("tree=open", library="seealso")
    page.wait_count("3")
    page.el("#collapseBtn").click()
    meme = page.driver.execute_script(f"return {TREE_TAG}", "meme")
    meme.find_element("xpath", "preceding-sibling::*[1]").click()
    page.el("#treeBody .tn.see[data-see='animal/cat']").click()
    cat = page.driver.execute_script(f"return {TREE_TAG}", "animal/cat")
    assert cat.is_displayed()
    assert "jumped" in cat.get_attribute("class")
    assert page.driver.execute_script("return document.activeElement") == cat
    assert page.chips() == []
    page.wait_count("3")
    assert not page.errors()


def section_headers(page):
    """The By Tag section headers' text, in order.

    Args:
        page: The WebSIL page fixture.

    Returns:
        list[str]: eg ['Animal/Cat (1)', 'Meme (2)'].
    """
    return [h.text for h in page.all("#grid > .section")]


@pytest.mark.req("WEB-18")
def test_by_tag_layout_repeats_images_under_each_tag(page):
    page.open("layout=tags")
    page.wait_count("3")
    # Depth first, alphabetical; transparent.png is under Animal/Cat and Meme
    assert section_headers(page) == ["Animal/Cat (1)", "Animal/Dog (1)", "Meme (2)"]
    assert len(page.all("#grid .tile")) == 4
    # Selecting all counts each image once
    page.el("#selectBtn").click()
    page.el("#selAllBtn").click()
    assert page.el("#selCount").text == "3 selected"
    assert len(page.all("#grid .tile.sel")) == 4


@pytest.mark.req("WEB-18")
def test_by_tag_layout_keeps_the_filters(page):
    page.open("layout=tags&tag=Animal")
    page.wait_count("2 / 3")
    # Meme's section holds only the image that passes the filter
    assert section_headers(page) == ["Animal/Cat (1)", "Animal/Dog (1)", "Meme (1)"]
    assert len(page.all("#grid .tile")) == 3


@pytest.mark.req("WEB-18")
def test_layout_toggle_switches_and_is_kept(page):
    page.open()
    page.wait_count("3")
    assert section_headers(page) == []
    page.el("#filterBtn").click()
    page.el('#layoutSeg button[data-layout="tags"]').click()
    page.wait(lambda d: len(section_headers(page)) == 3)
    assert page.el('#layoutSeg button[data-layout="tags"]').get_attribute("aria-pressed") == "true"
    page.el("#urlBtn").click()
    assert page.driver.current_url.endswith("#layout=tags")
    # The browser keeps the choice; an address can still ask for Grid
    page.open()
    page.wait(lambda d: len(section_headers(page)) == 3)
    page.open("layout=grid")
    page.wait_count("3")
    assert section_headers(page) == []
    assert len(page.all("#grid .tile")) == 3


@pytest.mark.req("WEB-18")
def test_lightbox_steps_through_by_tag_order(page):
    page.open("layout=tags")
    page.wait_count("3")
    page.all("#grid .tile")[3].click()
    page.wait(lambda d: page.visible("#lightbox"))
    # The fourth of four places, though only three images
    page.el("body").send_keys("i")
    page.wait(lambda d: "4 / 4" in page.el("#lbCaption").text)


# --- image names (REQ-16) ----------------------------------------------

def image_hash(page, tag):
    """The hash of the image having a tag, from the page's data.

    Args:
        page: The WebSIL fixture, opened.
        tag: The tag, as the data spells it, eg 'Animal/Dog'. An image
            with only this tag is chosen first, so 'Meme' is animated.gif.

    Returns:
        str: The image's full hash.
    """
    return page.driver.execute_script(
        "const d = window.SIL_DATA, n = d.tags.indexOf(arguments[0]);"
        "const has = d.images.filter((i) => i[4].includes(n));"
        "return (has.find((i) => i[4].length === 1) || has[0])[0];", tag)


def open_lightbox_on(page, tag):
    """Open the full window view on the image having a tag.

    Args:
        page: The WebSIL fixture.
        tag: The tag, eg 'Animal/Dog' for plasma.png.

    Returns:
        str: The image's hash.
    """
    page.open()
    page.wait_count("3")
    h = image_hash(page, tag)
    page.el(f"#grid .tile img[src*='{h}']").click()
    page.wait(lambda d: page.visible("#lightbox"))
    return h


def caption_name(page):
    """The info line's name, and its number shown apart.

    Args:
        page: The WebSIL fixture, in the full window view.

    Returns:
        tuple[str, str, str]: (whole text, number text, class list), or
        ('', '', '') if the line shows no name.
    """
    return tuple(page.driver.execute_script(
        "const n = document.querySelector('#lbCaption .lbname');"
        "if (!n) return ['', '', ''];"
        "const num = n.querySelector('.num');"
        "return [n.textContent, num ? num.textContent : '', n.className];"))


def pending_manifest(page):
    """The manifest the queued changes dialog shows.

    Args:
        page: The WebSIL fixture.

    Returns:
        list[str]: Its lines, or [] if nothing is queued.
    """
    page.driver.execute_script(
        "document.querySelectorAll('dialog[open]').forEach((d) => d.close())")
    page.el("#pendingBtn").click()
    boxes = page.all("#manifestText")
    return boxes[0].get_attribute("value").splitlines() if boxes else []


@pytest.mark.req("REQ-16", "WEB-10")
def test_library_info_shows_the_sil_version(page):
    page.open()
    page.wait_count("3")
    page.el("#infoBtn").click()
    page.wait(lambda d: page.el("#infoDlg").get_attribute("open") is not None)
    assert re.fullmatch(r"\s*by SIL \d+\.\d+\.\d+.*", page.el("#infoSil").text)


@pytest.mark.req("WEB-05")
def test_info_line_shows_the_name_with_its_number_apart(page):
    open_lightbox_on(page, "Animal/Dog")
    text, num, _ = caption_name(page)
    assert text == "Spotted dog~2"
    assert num == "~2"
    color = page.driver.execute_script(
        "const n = document.querySelector('#lbCaption .lbname');"
        "return [getComputedStyle(n).color,"
        " getComputedStyle(n.querySelector('.num')).color];")
    assert color[0] != color[1]


@pytest.mark.req("REQ-16", "WEB-05")
def test_unnamed_image_shows_its_short_hash_only_when_extended(page):
    h = open_lightbox_on(page, "Animal/Cat")
    assert caption_name(page)[0] == ""
    page.el("body").send_keys("i")
    text, _, cls = caption_name(page)
    assert h.startswith(text.rstrip("."))
    assert "muted" in cls


@pytest.mark.req("REQ-16", "WEB-05")
def test_clicking_the_name_edits_it_without_its_number(page):
    h = open_lightbox_on(page, "Animal/Dog")
    page.el("#lbCaption .lbname").click()
    box = page.el("#lbCaption .lbnameedit")
    assert box.get_attribute("value") == "Spotted dog"
    assert box.get_attribute("placeholder") == "Provide optional name"
    box.send_keys(Keys.CONTROL, "a")
    # Disallowed characters are dropped as typed; keys aren't the view's
    box.send_keys("Rex/the*  dog: x")
    assert box.get_attribute("value") == "Rexthe  dog x"
    box.send_keys(Keys.ENTER)
    page.wait(lambda d: "queued" in caption_name(page)[2])
    # Shown as queued: cleaned as SIL would, runs of spaces as one
    assert caption_name(page)[0] == "Rexthe dog x"
    assert page.visible("#lightbox")
    page.el("body").send_keys(Keys.ESCAPE)
    lines = pending_manifest(page)
    i = lines.index("NAME=Rexthe dog x")
    assert lines[i + 1] == h
    assert "TAG=Rexthe dog x" not in lines


@pytest.mark.req("REQ-16", "WEB-05")
def test_escape_cancels_a_name_edit_and_keeps_the_view_open(page):
    open_lightbox_on(page, "Animal/Dog")
    page.el("#lbCaption .lbname").click()
    box = page.el("#lbCaption .lbnameedit")
    box.send_keys(" more")
    box.send_keys(Keys.ESCAPE)
    assert caption_name(page)[0] == "Spotted dog~2"
    assert page.visible("#lightbox")
    page.el("body").send_keys(Keys.ESCAPE)
    assert pending_manifest(page) == []


@pytest.mark.req("REQ-16", "WEB-29")
def test_pasted_name_text_is_cleaned(page):
    open_lightbox_on(page, "Animal/Dog")
    page.el("#lbCaption .lbname").click()
    value = page.driver.execute_script(
        "const box = document.querySelector('#lbCaption .lbnameedit');"
        "box.value = ''; const dt = new DataTransfer();"
        "dt.setData('text/plain', 'Dog\\tin a/field  (2024)');"
        "box.dispatchEvent(new ClipboardEvent('paste',"
        " {clipboardData: dt, bubbles: true, cancelable: true}));"
        "return box.value;")
    assert value == "Dog in a field 2024 "


@pytest.mark.req("REQ-16")
@pytest.mark.parametrize("typed, why", [
    ("con", "Windows reserves"),
    ("Lpt1.backup", "Windows reserves"),
    ("0123456789abcdef0123456789abcdef01234567", "looks like an image hash"),
    ("é" * 101, "longer than 200 bytes"),
])
@pytest.mark.req("WEB-29")
def test_names_sil_refuses_are_not_queued(page, typed, why):
    open_lightbox_on(page, "Animal/Dog")
    page.el("#lbCaption .lbname").click()
    box = page.el("#lbCaption .lbnameedit")
    box.send_keys(Keys.CONTROL, "a")
    box.send_keys(typed)
    box.send_keys(Keys.ENTER)
    page.wait(lambda d: page.visible("#toast"))
    assert why in page.el("#toast").text
    assert page.all("#lbCaption .lbnameedit")
    page.el("body").send_keys(Keys.ESCAPE)


@pytest.mark.req("REQ-16", "WEB-26")
def test_right_click_menu_names_the_image(page):
    page.open()
    page.wait_count("3")
    h = image_hash(page, "Meme")
    ActionChains(page.driver).context_click(
        page.el(f"#grid .tile img[src*='{h}']")).perform()
    page.wait(lambda d: page.el("#tmName").is_displayed())
    box = page.el("#tmName")
    assert box.get_attribute("placeholder") == "Optional name"
    assert box.get_attribute("value") == "spotted dog"
    # After the menu bar (WEB-43), above the tag box
    order = page.driver.execute_script(
        "return [...document.querySelectorAll('#tagMenu button, #tagMenu a, #tagMenu input')]"
        ".filter((e) => e.id && e.offsetParent).map((e) => e.id)")
    assert order[:6] == ["tmGear", "tmOpen", "tmSelect", "tmBookmark", "tmName", "tmInput"]
    box.send_keys(Keys.CONTROL, "a")
    box.send_keys("Spinning  thing")
    box.send_keys(Keys.ENTER)
    page.wait(lambda d: not page.visible("#tagMenu"))
    lines = pending_manifest(page)
    assert lines[lines.index("NAME=Spinning thing") + 1] == h


@pytest.mark.req("REQ-16", "WEB-29")
def test_clearing_a_name_queues_its_removal(page):
    h = open_lightbox_on(page, "Animal/Dog")
    page.el("#lbCaption .lbname").click()
    box = page.el("#lbCaption .lbnameedit")
    box.send_keys(Keys.CONTROL, "a")
    box.send_keys(Keys.DELETE)
    box.send_keys(Keys.ENTER)
    page.wait(lambda d: "gone" in caption_name(page)[2])
    page.el("body").send_keys(Keys.ESCAPE)
    lines = pending_manifest(page)
    assert lines[lines.index("NAME=") + 1] == h


@pytest.mark.req("REQ-16", "WEB-23")
def test_queued_names_come_between_tags_and_operations(page):
    text = saved_queue_manifest(page, [
        {"op": "TAG", "tags": ["Fun"]},
        {"op": "MAKEGIF", "tags": []},
        {"op": "NAME", "tags": [], "name": "Spotted dog, renamed"},
    ], "Animal/Dog")
    lines = text.splitlines()
    h = lines[lines.index("TAG=Fun") + 1]
    i = lines.index("NAME=Spotted dog, renamed")
    assert lines[i + 1] == h
    assert lines.index("TAG=") < i < lines.index("MAKEGIF=" + h)


@pytest.mark.req("REQ-16", "WEB-29")
def test_queued_name_is_done_once_the_image_has_it(page):
    assert saved_queue_manifest(page, [
        {"op": "NAME", "tags": [], "name": "Spotted dog"},
    ], "Animal/Dog") == ""
    # Case counts: SIL would change it
    text = saved_queue_manifest(page, [
        {"op": "NAME", "tags": [], "name": "spotted dog"},
    ], "Animal/Dog")
    assert "NAME=spotted dog" in text.splitlines()


def grid_order(page):
    """The hashes of the images in the grid, in the order shown.

    Args:
        page: The WebSIL fixture, opened.

    Returns:
        list[str]: Full hashes, first tile first.
    """
    return page.driver.execute_script(
        "return [...document.querySelectorAll('#grid .tile img')]"
        ".map((i) => i.getAttribute('src').replace(/^.*\\/|\\..*$/g, ''))")


@pytest.mark.req("REQ-16", "WEB-16")
@pytest.mark.parametrize("sort", ["", "sort=oldest", "sort=name"])
def test_named_images_come_first_in_name_order(page, sort):
    # Every test image is added the same day, so Newest and Oldest order
    # them by name, as Name does: the shared name by number, unnamed last
    page.open(sort)
    page.wait_count("3")
    assert grid_order(page) == [image_hash(page, "Meme"), image_hash(page, "Animal/Dog"),
                                image_hash(page, "Animal/Cat")]


@pytest.mark.req("REQ-16", "WEB-24", "WEB-26")
@pytest.mark.parametrize("key", ["'", '"'])
def test_quote_keys_open_the_menu_at_its_name_box(page, key):
    h = open_lightbox_on(page, "Animal/Dog")
    page.el("body").send_keys(key)
    page.wait(lambda d: page.visible("#tagMenu"))
    assert page.driver.execute_script("return document.activeElement.id") == "tmName"
    box = page.el("#tmName")
    # The key itself isn't typed into the box
    assert box.get_attribute("value") == "Spotted dog"
    box.send_keys(Keys.CONTROL, "a")
    box.send_keys("Flan Step 01")
    # Leaving the menu other than by Escape keeps the name typed
    page.el("#lbClose").click()
    page.wait(lambda d: not page.visible("#tagMenu"))
    assert page.visible("#lightbox")
    assert caption_name(page)[0] == "Flan Step 01"
    page.el("body").send_keys(Keys.ESCAPE)
    lines = pending_manifest(page)
    assert lines[lines.index("NAME=Flan Step 01") + 1] == h


@pytest.mark.req("REQ-16", "WEB-26")
def test_escape_discards_a_name_typed_in_the_menu(page):
    open_lightbox_on(page, "Animal/Dog")
    page.el("body").send_keys("'")
    page.wait(lambda d: page.visible("#tagMenu"))
    page.el("#tmName").send_keys(" more")
    page.el("#tmName").send_keys(Keys.ESCAPE)
    page.wait(lambda d: not page.visible("#tagMenu"))
    assert page.visible("#lightbox")
    assert caption_name(page)[0] == "Spotted dog~2"
    page.el("body").send_keys(Keys.ESCAPE)
    assert pending_manifest(page) == []


@pytest.mark.req("REQ-16", "WEB-05")
def test_name_edit_box_has_dark_text_on_light(page):
    open_lightbox_on(page, "Animal/Dog")
    page.el("#lbCaption .lbname").click()
    style = page.driver.execute_script(
        "const s = getComputedStyle(document.querySelector('#lbCaption .lbnameedit'));"
        "return [s.color, s.backgroundColor];")
    assert style == ["rgb(0, 0, 0)", "rgb(255, 255, 255)"]


@pytest.mark.req("WEB-19")
def test_a_chips_cross_removes_its_filter(page):
    page.open("tag=Meme&tag=!Animal/Cat&tag=!Animal/Dog")
    page.wait_count("1 / 3")
    assert page.chips() == ["Meme", "!Animal/Cat", "!Animal/Dog"]
    page.all("#filterChips .chip button")[2].click()
    page.wait(lambda d: page.chips() == ["Meme", "!Animal/Cat"])
    page.all("#filterChips .chip button")[1].click()
    page.wait_count("2 / 3")
    assert page.chips() == ["Meme"]
    page.el("#filterChips .chip button").click()
    page.wait_count("3")
    assert page.chips() == []


@pytest.mark.req("WEB-19", "WEB-28")
@pytest.mark.parametrize("typed, note", [
    ("Animal/*", "pattern, 2 images"),
    ("*cat*", "pattern, 1 image"),
])
def test_a_pattern_in_the_filter_box_counts_its_matches(page, typed, note):
    page.open()
    page.wait_count("3")
    assert [typed, note] in complete_rows(page, "#filterInput", typed)


@pytest.mark.req("WEB-21")
def test_tree_arrows_close_and_open_a_branch(page):
    page.open("tree=open")
    page.wait_count("3")

    def animal():
        return page.driver.execute_script(
            "const li = [...document.querySelectorAll('#treeBody .tn')]"
            ".find((n) => n.textContent === 'Animal').closest('li');"
            "return [li.querySelector('.tw'), li.querySelector('.tw').textContent,"
            " li.querySelector('ul').hidden];")

    twisty, arrow, hidden = animal()
    assert (arrow, hidden) == ("▾", False)
    twisty.click()
    assert animal()[1:] == ["▸", True]
    twisty.click()
    assert animal()[1:] == ["▾", False]


@pytest.mark.req("WEB-29")
def test_a_later_name_replaces_one_queued_and_the_own_name_unqueues(page):
    page.open()
    page.wait_count("3")
    h = image_hash(page, "Animal/Dog")

    def name_in_menu(text):
        ActionChains(page.driver).context_click(
            page.el(f"#grid .tile img[src*='{h}']")).perform()
        page.wait(lambda d: page.visible("#tagMenu"))
        box = page.el("#tmName")
        box.send_keys(Keys.CONTROL, "a")
        box.send_keys(text, Keys.ENTER)
        page.wait(lambda d: not page.visible("#tagMenu"))
        return page.driver.execute_script(
            "const s = localStorage.getItem('websil:' + window.SIL_DATA.library);"
            "return (s ? JSON.parse(s).pending : []).filter((p) => p.op === 'NAME')"
            ".map((p) => [p.hashes, p.name]);")

    assert name_in_menu("First  try") == [[[h], "First try"]]
    assert name_in_menu("Second") == [[[h], "Second"]]
    assert name_in_menu("Spotted dog") == []


@pytest.mark.req("WEB-01")
def test_regaining_focus_rereads_the_stamp_and_says_what_is_new(page, site):
    lib = site / "stamped"
    if not lib.exists():
        shutil.copytree(site / "lib", lib)
    stamp = lib / "web" / "silStamp.js"
    original = stamp.read_text()
    built = int(re.search(r'"built":(\d+)', original).group(1))

    def restamp(changed, rebuilt):
        text = re.sub(r'"changed":\d+', f'"changed":{changed}', original)
        text = re.sub(r'"built":\d+', f'"built":{rebuilt}', text)
        stamp.write_text(re.sub(r'"command":"[^"]*"', '"command":"sil  TAG=x"', text))
        page.driver.execute_script("window.dispatchEvent(new Event('focus'))")

    try:
        page.open(library="stamped")
        page.wait_count("3")
        assert not page.visible("#notice")
        restamp(built + 60, built)
        page.wait(lambda d: page.visible("#notice"))
        notice = page.el("#notice")
        assert "The library has changed since this page's data was built" in notice.text
        command = page.el("#notice code").get_attribute("textContent")
        # The copy's data still names the library it was built for
        assert command.startswith("sil LIBRARY=") and command.endswith("/lib BUILDWEB")
        assert notice.get_attribute("title") == "Last run: sil  TAG=x"
        restamp(built + 60, built + 60)
        page.wait(lambda d: "has been rebuilt" in page.el("#notice").text)
        page.driver.execute_script("window.notReloaded = true")
        page.el("#reloadBtn").click()
        page.wait(lambda d: d.execute_script("return !window.notReloaded"))
    finally:
        stamp.write_text(original)


@pytest.mark.req("WEB-19")
def test_backspace_removes_the_last_excluded_filter_first(page):
    page.open("tag=Animal&tag=Meme&tag=!Animal/Dog")
    page.wait_count("1 / 3")
    box = page.el("#filterInput")
    box.send_keys(Keys.BACKSPACE)
    page.wait(lambda d: page.chips() == ["Animal", "Meme"])
    box.send_keys(Keys.BACKSPACE)
    page.wait(lambda d: page.chips() == ["Animal"])


@pytest.mark.req("WEB-20")
def test_bookmark_writes_excluded_and_exact_filters(page):
    page.open("tag=!Meme&tag==Animal/Dog")
    page.wait_count("1 / 3")
    page.el("#urlBtn").click()
    page.wait(lambda d: "#" in d.current_url)
    assert page.driver.current_url.endswith("#tag=%3DAnimal/Dog&tag=!Meme")


@pytest.mark.req("WEB-20", "WEB-04")
def test_changing_the_address_leaves_the_full_window_view(page):
    open_lightbox_on(page, "Meme")
    page.driver.execute_script("location.hash = 'tag=Animal'")
    page.wait(lambda d: not page.visible("#lightbox"))
    page.wait_count("2 / 3")


@pytest.mark.req("WEB-18")
def test_by_tag_layout_puts_untagged_images_last(page):
    page.open("layout=tags", library="bare")
    page.wait_count("3")
    headers = section_headers(page)
    assert headers[-1] == "Untagged (1)"
    assert page.all("#grid > .section")[-1].get_attribute("class") == "section none"


@pytest.mark.req("REQ-16", "WEB-16")
@pytest.mark.parametrize("sort, descending", [("", True), ("sort=name", True),
                                              ("sort=oldest", False)])
def test_unnamed_images_follow_the_named_by_hash(page, sort, descending):
    page.open(sort, library="bare")
    page.wait_count("3")
    # Only plasma.png is named in bare: the others follow it, by hash
    dog = image_hash(page, "Animal/Dog")
    unnamed = set(grid_order(page)) - {dog}
    assert grid_order(page) == [dog] + sorted(unnamed, reverse=descending)
