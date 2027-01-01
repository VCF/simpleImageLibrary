"""WebSIL in a real browser: selecting images, and the queued changes dialog.

The library (see conftest.py) holds three images:
  plasma.png       Animal/Dog        named 'Spotted dog' (Spotted dog~2)
  animated.gif     Meme              named 'spotted dog' (spotted dog~1)
  transparent.png  Animal/Cat, Meme  no name
Every image is added the same day, so the grid shows them in name order:
animated.gif, plasma.png, transparent.png.
"""

import re

import pytest
from selenium.webdriver.common.action_chains import ActionChains
from selenium.webdriver.common.keys import Keys

from test_websil import image_hash, pending_manifest


def opened(page, settings=""):
    """Open the page and wait for its images.

    Args:
        page: The WebSIL fixture.
        settings: Address fragment without '#', eg 'tag=Meme'.

    Returns:
        WebSIL: The page.
    """
    page.open(settings)
    page.wait(lambda d: len(page.all("#grid .tile")) > 0)
    return page


def tiles(page):
    """The grid's tiles, in the order shown.

    Args:
        page: The WebSIL fixture, opened.

    Returns:
        list[WebElement]
    """
    return page.all("#grid .tile")


def selected_hashes(page):
    """The hashes of the tiles marked selected, in grid order.

    Args:
        page: The WebSIL fixture, opened.

    Returns:
        list[str]: Full hashes.
    """
    return page.driver.execute_script(
        "return [...document.querySelectorAll('#grid .tile.sel img')]"
        ".map((i) => i.getAttribute('src').replace(/^.*\\/|\\..*$/g, ''))")


def sel_count(page):
    """The selection bar's count.

    Args:
        page: The WebSIL fixture, opened.

    Returns:
        str: eg '2 selected'. Read even while the bar is hidden.
    """
    return page.el("#selCount").get_attribute("textContent")


def toast_says(page, text):
    """Wait for the toast to show a message.

    Args:
        page: The WebSIL fixture.
        text: Text the toast must contain.

    Returns:
        str: The toast's whole text, with its spaces as given rather than
        as shown.
    """
    def says():
        return page.el("#toast").get_attribute("textContent")

    page.wait(lambda d: page.visible("#toast") and text in says())
    return says()


def modifier_click(page, element, key):
    """Click an element with a modifier key held.

    Args:
        page: The WebSIL fixture.
        element: The element to click.
        key: eg Keys.CONTROL or Keys.SHIFT.

    Returns:
        None
    """
    ActionChains(page.driver).key_down(key).click(element).key_up(key).perform()


def type_tags(page, picked=(), typed=""):
    """Fill the selection bar's tag box.

    Args:
        page: The WebSIL fixture, with the selection bar shown.
        picked: Text to type and pick from autocomplete, one chip each.
        typed: Text left typed in the box, not picked.

    Returns:
        list[str]: The chips' text, in order.
    """
    box = page.el("#tagInput")
    for text in picked:
        box.send_keys(text)
        page.wait(lambda d: page.visible("#complete"))
        box.send_keys(Keys.ENTER)
    if typed:
        box.send_keys(typed)
    return page.driver.execute_script(
        "return [...document.querySelectorAll('#tagChips .chip')]"
        ".map((c) => [c.firstChild.textContent, c.className])")


# --- WEB-31 selecting images --------------------------------------------

@pytest.mark.req("WEB-31")
def test_selection_mode_clicks_select_rather_than_open(page):
    opened(page)
    assert not page.visible("#selBar")
    page.el("#selectBtn").click()
    assert page.visible("#selBar")
    assert page.el("#selectBtn").get_attribute("aria-pressed") == "true"
    assert page.driver.execute_script("return document.body.classList.contains('selecting')")
    assert all(t.find_element("css selector", ".check").is_displayed() for t in tiles(page))
    tiles(page)[1].click()
    assert not page.visible("#lightbox")
    assert selected_hashes(page) == [image_hash(page, "Animal/Dog")]
    assert sel_count(page) == "1 selected"
    tiles(page)[1].click()
    assert selected_hashes(page) == []
    page.el("#selectBtn").click()
    assert not page.visible("#selBar")
    # Outside selection mode a click opens the image again
    tiles(page)[1].click()
    page.wait(lambda d: page.visible("#lightbox"))


@pytest.mark.req("WEB-31")
@pytest.mark.parametrize("how", ["ctrl", "check"])
def test_first_selection_outside_the_mode_turns_it_on(page, how):
    opened(page)
    tile = tiles(page)[0]
    if how == "ctrl":
        modifier_click(page, tile, Keys.CONTROL)
    else:
        # The tick box shows on hover
        ActionChains(page.driver).move_to_element(tile).perform()
        tile.find_element("css selector", ".check").click()
    assert not page.visible("#lightbox")
    assert page.visible("#selBar")
    assert selected_hashes(page) == [image_hash(page, "Meme")]
    # Turning the mode off keeps the selection, marked in yellow with a tick
    page.el("#selectBtn").click()
    assert not page.visible("#selBar")
    assert selected_hashes(page) == [image_hash(page, "Meme")]
    tick = page.el("#grid .tile.sel .check .tick")
    assert tick.is_displayed() and tick.get_attribute("textContent") == "✓"
    assert not page.el("#grid .tile:not(.sel) .check .tick").is_displayed()


@pytest.mark.req("WEB-31")
def test_shift_click_selects_and_unselects_a_range(page):
    opened(page)
    page.el("#selectBtn").click()
    tiles(page)[0].click()
    modifier_click(page, tiles(page)[2], Keys.SHIFT)
    assert sel_count(page) == "3 selected"
    # From the last one clicked (the third) back to this selected one:
    # both are unselected, and the first is left alone
    modifier_click(page, tiles(page)[1], Keys.SHIFT)
    assert selected_hashes(page) == [image_hash(page, "Meme")]
    # Now from the second: this one is unselected, so both are selected
    modifier_click(page, tiles(page)[2], Keys.SHIFT)
    assert sel_count(page) == "3 selected"


@pytest.mark.req("WEB-31", "WEB-04", "WEB-05")
def test_x_in_the_full_window_view_selects(page):
    opened(page)
    h = image_hash(page, "Animal/Dog")
    page.el(f"#grid .tile img[src*='{h}']").click()
    page.wait(lambda d: page.visible("#lightbox"))
    caption = lambda: [s.text for s in page.all("#lbCaption > span")]  # noqa: E731
    assert "selected" not in caption()
    page.el("body").send_keys("x")
    page.wait(lambda d: "selected" in caption())
    page.el("body").send_keys(Keys.ESCAPE)
    page.wait(lambda d: not page.visible("#lightbox"))
    assert selected_hashes(page) == [h]
    assert page.visible("#selBar")


@pytest.mark.req("WEB-31")
def test_filters_never_change_the_selection(page):
    opened(page)
    page.el("#selectBtn").click()
    page.el("#selAllBtn").click()
    assert sel_count(page) == "3 selected"
    page.driver.execute_script("location.hash = 'tag=Animal/Dog'")
    page.wait_count("1 / 3")
    assert sel_count(page) == "3 selected"
    # Add acts on the images the filter hides too
    type_tags(page, typed="Big  red  thing")
    page.el("#addTagsBtn").click()
    toast_says(page, "for 3 images")
    lines = pending_manifest(page)
    # Runs of spaces in a tag become one, as in names
    i = lines.index("TAG=Big red thing")
    assert sorted(lines[i + 1:i + 4]) == sorted(
        image_hash(page, t) for t in ("Meme", "Animal/Dog", "Animal/Cat"))


@pytest.mark.req("WEB-31")
def test_a_reload_clears_the_selection(page):
    opened(page)
    modifier_click(page, tiles(page)[0], Keys.CONTROL)
    assert sel_count(page) == "1 selected"
    opened(page)
    assert sel_count(page) == "0 selected"
    assert not page.visible("#selBar")


@pytest.mark.req("WEB-31", "WEB-25")
def test_add_queues_chips_and_typed_text_as_one_entry(page):
    opened(page)
    page.el("#selectBtn").click()
    tiles(page)[0].click()
    tiles(page)[2].click()
    chips = type_tags(page, picked=["cat", "Pet  rock"], typed="Fun  stuff")
    # The library's tags plain, new ones marked new
    assert chips == [["Animal/Cat", "chip "], ["Pet rock", "chip new"]]
    page.el("#addTagsBtn").click()
    text = toast_says(page, "Queued:")
    assert "Animal/Cat" in text and "Fun stuff" in text and "2 images" in text
    # Tags, selection and Show only selected are cleared
    assert type_tags(page) == []
    assert page.el("#tagInput").get_attribute("value") == ""
    assert sel_count(page) == "0 selected"
    assert page.el("#onlySelBtn").get_attribute("aria-pressed") == "false"
    assert page.el("#pendingCount").text == "2"
    # Tags added join the recent tags
    recent = page.driver.execute_script(
        "return JSON.parse(localStorage.getItem('websil:recent:' + window.SIL_DATA.library))")
    assert recent[:3] == ["Fun stuff", "Pet rock", "Animal/Cat"]
    lines = pending_manifest(page)
    i = lines.index("TAG=Animal/Cat,Pet rock,Fun stuff")
    assert lines[i + 1:i + 3] == [image_hash(page, "Meme"), image_hash(page, "Animal/Cat")]


@pytest.mark.req("WEB-31")
def test_remove_queues_untag_for_the_selection(page):
    opened(page)
    page.el("#selectBtn").click()
    tiles(page)[0].click()
    type_tags(page, typed="Meme")
    page.el("#untagBtn").click()
    toast_says(page, "remove Meme for 1 image")
    lines = pending_manifest(page)
    assert lines[lines.index("UNTAG=Meme") + 1] == image_hash(page, "Meme")


@pytest.mark.req("WEB-31")
def test_add_says_what_to_do_first(page):
    opened(page)
    page.el("#selectBtn").click()
    page.el("#addTagsBtn").click()
    toast_says(page, "Type a tag or title first")
    page.el("#untagBtn").click()
    toast_says(page, "Type a tag first")
    type_tags(page, typed="Some tag")
    page.el("#addTagsBtn").click()
    toast_says(page, "Select some images first")
    # What was typed stays, as a chip
    assert type_tags(page) == [["Some tag", "chip new"]]
    assert pending_manifest(page) == []


@pytest.mark.req("WEB-31", "WEB-27")
def test_operation_tags_in_the_selection_bar(page):
    opened(page)
    page.el("#selectBtn").click()
    tiles(page)[1].click()
    chips = type_tags(page, picked=["silremove", "silmakegif"])
    assert [c[1] for c in chips] == ["chip op", "chip op"]
    assert page.driver.execute_script(
        "return getComputedStyle(document.querySelector('#tagChips .chip.op')).backgroundColor"
    ) != page.driver.execute_script(
        "return getComputedStyle(document.querySelector('#selBar')).backgroundColor")
    page.el("#addTagsBtn").click()
    toast_says(page, "Choose one of SILREMOVE, SILMAKEGIF")
    # Refused entries leave the tags and selection for another try
    page.el("#tagChips .chip:last-child button").click()
    page.el("#untagBtn").click()
    toast_says(page, "SILREMOVE can only be added")
    assert pending_manifest(page) == []
    page.driver.execute_script(
        "document.querySelectorAll('dialog[open]').forEach((d) => d.close())")
    type_tags(page, typed="Gone  soon")
    page.el("#addTagsBtn").click()
    toast_says(page, "add Gone soon, then")
    lines = pending_manifest(page)
    h = image_hash(page, "Animal/Dog")
    # The tag is queued before the operation
    assert lines[lines.index("TAG=Gone soon") + 1] == h
    assert lines.index("TAG=Gone soon") < lines.index("REMOVE")


@pytest.mark.req("WEB-31")
def test_select_all_shown_selects_what_the_filters_show(page):
    opened(page, "tag=Meme")
    page.wait_count("2 / 3")
    page.el("#selectBtn").click()
    assert page.el("#selAllBtn").get_attribute("data-tip") == "Select all shown (2)"
    page.el("#selAllBtn").click()
    assert sel_count(page) == "2 selected"
    assert selected_hashes(page) == [image_hash(page, "Meme"), image_hash(page, "Animal/Cat")]


@pytest.mark.req("WEB-31")
def test_show_only_selected(page):
    opened(page, "tag=Meme")
    page.wait_count("2 / 3")
    page.el("#selectBtn").click()
    tiles(page)[1].click()
    page.el("#onlySelBtn").click()
    assert page.el("#onlySelBtn").get_attribute("aria-pressed") == "true"
    page.wait_count("1 / 3")
    assert selected_hashes(page) == [image_hash(page, "Animal/Cat")]
    # Unselected meanwhile, it stays until the grid next refreshes
    tiles(page)[0].click()
    assert sel_count(page) == "0 selected"
    assert len(tiles(page)) == 1
    page.el("#onlySelBtn").click()
    page.wait_count("2 / 3")


@pytest.mark.req("WEB-31")
def test_clear_selection_ends_the_mode(page):
    opened(page)
    page.el("#selectBtn").click()
    page.el("#selAllBtn").click()
    page.el("#onlySelBtn").click()
    page.el("#selNoneBtn").click()
    assert sel_count(page) == "0 selected"
    assert selected_hashes(page) == []
    assert not page.visible("#selBar")
    assert page.el("#onlySelBtn").get_attribute("aria-pressed") == "false"
    page.wait_count("3")


@pytest.mark.req("WEB-31", "WEB-03")
def test_escape_unselects_but_keeps_the_mode(page):
    opened(page)
    page.el("#selectBtn").click()
    page.el("#selAllBtn").click()
    page.el("body").send_keys(Keys.ESCAPE)
    assert sel_count(page) == "0 selected"
    assert page.visible("#selBar")
    # Not while typing in a box
    tiles(page)[0].click()
    page.el("#tagInput").send_keys(Keys.ESCAPE)
    assert sel_count(page) == "1 selected"


# --- WEB-32 queued changes dialog ---------------------------------------

def hashes(page):
    """The three images' hashes, in grid order.

    Args:
        page: The WebSIL fixture, opened.

    Returns:
        tuple[str, str, str]: animated.gif, plasma.png, transparent.png.
    """
    return tuple(image_hash(page, t) for t in ("Meme", "Animal/Dog", "Animal/Cat"))


def open_with_queue(page, queue):
    """Open the page with a saved queue, and open the queued changes dialog.

    Args:
        page: The WebSIL fixture.
        queue: Queue entries; a function of the hashes tuple from hashes().

    Returns:
        WebSIL: The page, with the dialog open.
    """
    opened(page)
    page.driver.execute_script(
        "localStorage.setItem('websil:' + window.SIL_DATA.library,"
        " JSON.stringify({pending: arguments[0]}));", queue(hashes(page)))
    opened(page)
    page.el("#pendingBtn").click()
    page.wait(lambda d: page.el("#pendingDlg").get_attribute("open") is not None)
    return page


@pytest.mark.req("WEB-32")
def test_badge_counts_each_image_once_per_entry(page):
    opened(page)
    assert page.el("#pendingBtn").get_attribute("data-tip") == "Queued changes"
    assert "on" not in page.el("#pendingCount").get_attribute("class")
    open_with_queue(page, lambda h: [
        {"op": "TAG", "tags": ["Foo  bar", "Baz"], "hashes": [h[0], h[1]]},
        {"op": "TAG", "tags": ["Qux"], "hashes": [h[0]]},
    ])
    assert page.el("#pendingCount").get_attribute("textContent") == "3"
    assert "on" in page.el("#pendingCount").get_attribute("class")
    assert page.el("#pendingBtn").get_attribute("data-tip") == "Queued changes (3)"


@pytest.mark.req("WEB-32")
def test_empty_dialog_says_how_to_queue(page):
    opened(page)
    page.el("#pendingBtn").click()
    text = page.el("#pendingBody").text
    assert text.startswith("Nothing queued.")
    for words in ("Add tags", "SILCOPY", "SILMAKEGIF", "right-click menu", "full window view"):
        assert words in text
    assert not page.all("#manifestText")


@pytest.mark.req("WEB-32")
def test_dialog_offers_the_manifest_and_command(page):
    open_with_queue(page, lambda h: [{"op": "TAG", "tags": ["Foo"], "hashes": [h[0]]}])
    assert "can't change the library" in page.el("#pendingBody").text
    assert [b.text for b in page.all("#pendingBody .buttons button")] == [
        "Download manifest", "Copy to clipboard", "Discard all changes"]
    library = page.driver.execute_script("return window.SIL_DATA.library")
    assert re.fullmatch(
        rf"sil LIBRARY={re.escape(library)} BUILDWEB "
        r"~/Downloads/WebSIL_Manifest_\d{4}-\d\d-\d\d_\d{4}\.txt",
        page.el("#cmd").text)
    box = page.el("#manifestText")
    assert box.get_attribute("readonly") is not None
    assert "TAG=Foo" in box.get_attribute("value").splitlines()
    assert not page.visible("#utilNote")


def util_note(page):
    """The queued changes dialog's note on operations to edit.

    Args:
        page: The WebSIL fixture, with the dialog open.

    Returns:
        tuple[str, list[tuple[str, str]]]: Its first line, and each bullet's
        text with the color of its Required or Optional.
    """
    return page.driver.execute_script(
        "const n = document.getElementById('utilNote');"
        "return [n.querySelector('p').textContent, [...n.querySelectorAll('li')].map((li) =>"
        " [li.textContent, getComputedStyle(li.querySelector('.req, .opt')).color])]")


@pytest.mark.req("WEB-32", "WEB-27")
def test_dialog_says_copies_and_moves_require_their_target(page):
    open_with_queue(page, lambda h: [
        {"op": "COPY", "tags": [], "hashes": [h[1]]}, {"op": "MOVE", "tags": [], "hashes": [h[0]]},
        {"op": "REFETCH", "tags": [], "hashes": [h[2]], "at": 9e9}])
    assert page.visible("#utilNote")
    head, items = util_note(page)
    assert head == ("SIL Utility functions: some operations queued in the manifest require "
                    "customization, and are marked TODO in it.")
    assert [t for t, _ in items] == [
        "SILMOVE and SILCOPY: Required - enter the path of the destination library, now the "
        "placeholder update/this/path/to/your/desired/destination/library",
        "SILREFETCH: Optional - the files will be fetched again from their original source; "
        "you may want to change import settings such as SHRINK"]
    # Required in red, Optional in blue
    red, blue = [c for _, c in items]
    r, g, b = (int(x) for x in re.findall(r"\d+", red)[:3])
    assert r > g and r > b
    r, g, b = (int(x) for x in re.findall(r"\d+", blue)[:3])
    assert b > r and b > g


@pytest.mark.req("WEB-32", "WEB-27")
def test_dialog_says_a_refetch_alone_can_optionally_be_customized(page):
    open_with_queue(page, lambda h: [{"op": "REFETCH", "tags": [], "hashes": [h[2]], "at": 9e9}])
    head, items = util_note(page)
    assert "can optionally have customization" in head
    assert [t.split(":")[0] for t, _ in items] == ["SILREFETCH"]


@pytest.mark.req("WEB-32")
def test_download_saves_the_manifest_under_a_dated_name(page):
    open_with_queue(page, lambda h: [{"op": "TAG", "tags": ["Foo  bar"], "hashes": [h[2]]}])
    # Catch the download link's click, and read the file it would save
    page.driver.execute_script(
        "window.__dl = null;"
        "HTMLAnchorElement.prototype.click = function () {"
        " window.__dl = {name: this.download};"
        " fetch(this.href).then((r) => r.text()).then((t) => { window.__dl.text = t; }); };")
    page.el("#dlBtn").click()
    page.wait(lambda d: d.execute_script("return window.__dl && window.__dl.text !== undefined"))
    dl = page.driver.execute_script("return window.__dl")
    assert re.fullmatch(r"WebSIL_Manifest_\d{4}-\d\d-\d\d_\d{4}\.txt", dl["name"])
    assert dl["name"] in page.el("#cmd").text
    # The same but for the first line's time, which may have moved on
    shown = page.el("#manifestText").get_attribute("value")
    assert dl["text"].split("\n", 1)[1] == shown.split("\n", 1)[1]
    assert "TAG=Foo  bar" in dl["text"].splitlines()


@pytest.mark.req("WEB-32")
@pytest.mark.parametrize("works, says", [
    (True, "Copied!"),
    (False, "Copy failed: select the text and copy it"),
])
def test_copy_says_whether_it_worked(page, works, says):
    open_with_queue(page, lambda h: [{"op": "TAG", "tags": ["Foo"], "hashes": [h[0]]}])
    # Stand-ins for the clipboard, which a headless browser may not allow
    page.driver.execute_script(
        "const works = arguments[0]; window.__copied = null;"
        "Object.defineProperty(navigator, 'clipboard', {configurable: true, value: {"
        " writeText: (t) => works ? (window.__copied = t, Promise.resolve())"
        "                         : Promise.reject(new Error('denied'))}});"
        "document.execCommand = () => false;", works)
    page.el("#copyBtn").click()
    page.wait(lambda d: page.all("#pendingBody .bubble"))
    assert page.el("#pendingBody .bubble").text == says
    if works:
        # The same but for the first line's time, which may have moved on
        copied = page.driver.execute_script("return window.__copied")
        shown = page.el("#manifestText").get_attribute("value")
        assert copied.split("\n", 1)[1] == shown.split("\n", 1)[1]


@pytest.mark.req("WEB-32")
def test_discard_asks_first(page):
    open_with_queue(page, lambda h: [{"op": "TAG", "tags": ["Foo"], "hashes": [h[0]]}])
    page.el("#clearBtn").click()
    page.wait(lambda d: d.switch_to.alert)
    page.driver.switch_to.alert.dismiss()
    assert page.el("#pendingDlg").get_attribute("open") is not None
    assert page.el("#pendingCount").get_attribute("textContent") == "1"
    page.el("#clearBtn").click()
    page.wait(lambda d: d.switch_to.alert)
    page.driver.switch_to.alert.accept()
    page.wait(lambda d: page.el("#pendingDlg").get_attribute("open") is None)
    assert page.el("#pendingCount").get_attribute("textContent") == "0"
    assert pending_manifest(page) == []
    # Gone from the browser's storage too
    opened(page)
    assert pending_manifest(page) == []


@pytest.mark.req("WEB-31")
def test_backspace_in_the_empty_tag_box_removes_no_chip(page):
    opened(page)
    modifier_click(page, tiles(page)[0], Keys.CONTROL)
    assert [t for t, _ in type_tags(page, picked=("Meme", "Animal"))] == ["Meme", "Animal"]
    page.el("#tagInput").send_keys("x", Keys.BACKSPACE, Keys.BACKSPACE, Keys.BACKSPACE)
    assert [t for t, _ in type_tags(page)] == ["Meme", "Animal"]
    page.all("#tagChips .chip button")[1].click()
    assert [t for t, _ in type_tags(page)] == ["Meme"]
