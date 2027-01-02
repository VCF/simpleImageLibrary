"""WebSIL tests: titles in the selection bar, and the bar's help (WEB-31).

The test library (see conftest.py) shows animated.gif (Meme, named
'spotted dog'), plasma.png (Animal/Dog, named 'Spotted dog') and
transparent.png (Animal/Cat, Meme, no name).
"""

import pytest
from selenium.webdriver.common.keys import Keys

from test_audio import open_audio
from test_audio_page import select
from test_bulknames import name_entry, names
from test_menu import queued, tile
from test_selection import (
    hashes, modifier_click, opened, sel_count, selected_hashes, tiles, toast_says, type_tags)
from test_tabs import deafen, save_queue, tabs  # noqa: F401 (tabs is a fixture)
from test_websil import complete_rows, pending_manifest

pytestmark = pytest.mark.req("WEB-31", "WEB-29")


def choose(page, *chosen):
    """Open the page and select images, which shows the selection bar.

    Args:
        page: The WebSIL fixture.
        *chosen: Positions in the grid, else every image.

    Returns:
        tuple[str, str, str]: The three images' hashes, in grid order.
    """
    opened(page)
    for i in chosen or range(3):
        modifier_click(page, tiles(page)[i], Keys.CONTROL)
    return hashes(page)


def rows(page, text):
    """What autocomplete lists for text typed in the emptied tag box.

    Args:
        page: The WebSIL fixture, with the selection bar shown.
        text: What to type.

    Returns:
        list[list[str]]: Each entry's label and note.
    """
    page.el("#tagInput").clear()
    return complete_rows(page, "#tagInput", text)


# --- The entry --------------------------------------------------------------

@pytest.mark.req("WEB-28")
@pytest.mark.parametrize("text, label", [
    ('"foo', 'Set title to "foo" for 3 images'),
    ("'foo", 'Set title to "foo" for 3 images'),
    ('"foo"', 'Set title to "foo" for 3 images'),
    ("  \"  My   cat's/dog ", 'Set title to "My catsdog" for 3 images'),
    # Neither a field tag nor the tag Meme
    ('"me@there', 'Set title to "me@there" for 3 images'),
    ('"meme', 'Set title to "meme" for 3 images'),
    ('"', "Clear title for 3 images"),
    ("'", "Clear title for 3 images"),
    ('""', "Clear title for 3 images"),
])
def test_text_after_a_quote_offers_only_a_title(page, text, label):
    choose(page)
    assert rows(page, text) == [[label, ""]]


def test_the_entry_counts_one_image_or_files(page):
    choose(page, 0)
    assert rows(page, '"foo') == [['Set title to "foo" for 1 image', ""]]
    open_audio(page)
    select(page, "Alpha")
    select(page, "")
    assert rows(page, '"') == [["Clear title for 2 files", ""]]


@pytest.mark.parametrize("text, why", [
    ('"con', "Windows reserves the name con"),
    ('"' + "a1" * 20, "it looks like an image hash"),
    ('"' + "x" * 201, "it is longer than 200 bytes (201)"),
    ('"?/?', "nothing in it can be used in a name"),
])
def test_a_refused_title_says_why_and_is_not_picked(page, text, why):
    choose(page)
    shown = rows(page, text)
    assert len(shown) == 1 and shown[0][1] == why
    box = page.el("#tagInput")
    box.send_keys(Keys.ENTER)
    toast_says(page, "Not added: " + why)
    assert type_tags(page) == []
    page.el("#addTagsBtn").click()
    toast_says(page, "Title not queued: " + why)
    # Left for correcting
    assert box.get_attribute("value") == text
    assert queued(page) == []
    assert sel_count(page) == "3 selected"


@pytest.mark.req("WEB-28")
def test_the_filter_and_menu_boxes_take_no_titles(page):
    choose(page)
    assert not any("title" in r[0] for r in complete_rows(page, "#filterInput", '"meme'))


# --- The chip ---------------------------------------------------------------

def test_picking_adds_one_chip_and_queues_nothing(page):
    choose(page)
    assert type_tags(page, picked=["cat", '"foo']) == [
        ["Animal/Cat", "chip "], ["Title: foo", "chip title"]]
    assert page.el("#tagInput").get_attribute("value") == ""
    # Another replaces it
    assert type_tags(page, picked=['"bar', "Trip"]) == [
        ["Animal/Cat", "chip "], ["Trip", "chip new"], ["Title: bar", "chip title"]]
    assert type_tags(page, picked=["'"])[-1] == ["Clear title", "chip title"]
    assert queued(page) == []
    page.el("#tagChips .chip.title button").click()
    assert [c[0] for c in type_tags(page)] == ["Animal/Cat", "Trip"]


def test_chips_leave_the_buttons_in_place(page):
    page.driver.set_window_size(1200, 800)
    choose(page)
    before = page.el("#selNoneBtn").rect["x"]
    type_tags(page, picked=[
        "cat", "Trip", "silcopy", '"A day at the zoo', "One more tag", "And another"])
    assert page.el("#selNoneBtn").rect["x"] == before


def test_a_click_picks_the_entry(page):
    choose(page)
    rows(page, '"foo')
    page.el("#complete div").click()
    assert type_tags(page) == [["Title: foo", "chip title"]]


# --- Add and Remove ---------------------------------------------------------

def test_add_queues_tags_and_title_in_one_save_with_one_toast(page):
    chosen = choose(page)
    type_tags(page, picked=["Trip", '"Zoo  day'])
    page.driver.execute_script(
        "window.saves = []; window.toasts = 0;"
        "const set = Storage.prototype.setItem;"
        "Storage.prototype.setItem = function (k, v) {"
        "  if (k === 'websil:' + window.SIL_DATA.library) window.saves.push(k);"
        "  set.call(this, k, v); };"
        "new MutationObserver(() => { window.toasts++; })"
        "  .observe(document.getElementById('toast'), {childList: true});")
    page.el("#addTagsBtn").click()
    assert toast_says(page, "Queued:") == (
        'Queued: add Trip for 3 images; set title to "Zoo day" for 3 images')
    assert page.driver.execute_script("return [window.saves.length, window.toasts]") == [1, 1]
    assert names(page) == dict.fromkeys(chosen, "Zoo day")
    assert [p["tags"] for p in queued(page) if p["op"] == "TAG"] == [["Trip"]]
    # Everything is cleared for the next change
    assert type_tags(page) == []
    assert selected_hashes(page) == []
    lines = pending_manifest(page)
    assert all(lines[lines.index("NAME=Zoo day"):].count(h) == 1 for h in chosen)
    assert lines.index("TAG=Trip") < lines.index("NAME=Zoo day")


def test_a_title_typed_but_not_picked_counts(page):
    gif, dog, cat = choose(page)
    type_tags(page, picked=['"foo'], typed="'Spotted dog'")
    page.el("#addTagsBtn").click()
    # Plasma has it already, so is left out
    assert toast_says(page, "Queued:") == 'Queued: set title to "Spotted dog" for 2 images'
    assert names(page) == {gif: "Spotted dog", cat: "Spotted dog"}


def test_a_quote_alone_clears_titles(page):
    gif, dog, cat = choose(page)
    type_tags(page, typed='"')
    page.el("#addTagsBtn").click()
    assert toast_says(page, "Queued:") == "Queued: clear title for 2 images"
    assert names(page) == {gif: "", dog: ""}
    lines = pending_manifest(page)
    assert [lines[lines.index(h) - 1] for h in (gif, dog)] == ["NAME=", "NAME="]


@pytest.mark.parametrize("chosen, text, says", [
    (1, '"Spotted dog', 'Title already "Spotted dog"'),
    (2, '"', "No title to clear"),
])
def test_a_title_changing_nothing_says_so(page, chosen, text, says):
    choose(page, chosen)
    type_tags(page, typed=text)
    page.el("#addTagsBtn").click()
    assert toast_says(page, says) == says
    assert queued(page) == []


def test_giving_back_a_title_unqueues_the_change(page):
    gif, dog, cat = choose(page, 1)
    save_queue(page, [name_entry(dog, "Rex")])
    choose(page, 1)
    type_tags(page, picked=["Trip"], typed='"Spotted dog')
    page.el("#addTagsBtn").click()
    assert toast_says(page, "Queued:") == (
        "Queued: add Trip for 1 image; Title change unqueued for 1 image")
    assert names(page) == {}


@pytest.mark.req("WEB-27")
def test_a_title_goes_with_an_operation(page):
    gif, dog, cat = choose(page, 0)
    type_tags(page, picked=["silcopy", '"Rex'])
    page.el("#addTagsBtn").click()
    assert toast_says(page, "Queued:") == (
        'Queued: copy to another library for 1 image; set title to "Rex" for 1 image')
    lines = pending_manifest(page)
    assert lines.index("NAME=Rex") < next(i for i, x in enumerate(lines) if x.startswith("COPY"))
    # Queued for it already, which the title doesn't hide
    page.driver.execute_script(
        "document.querySelectorAll('dialog[open]').forEach((d) => d.close())")
    modifier_click(page, tile(page, gif), Keys.CONTROL)
    type_tags(page, picked=["silcopy", '"Flan'])
    page.el("#addTagsBtn").click()
    assert toast_says(page, "Flan") == (
        'Queued: set title to "Flan" for 1 image; Already queued: SILCOPY')


@pytest.mark.parametrize("picked, typed", [(['"foo'], ""), ([], '"foo'), (["'"], "")])
def test_remove_refuses_a_title(page, picked, typed):
    choose(page)
    before = type_tags(page, picked=["Meme"] + picked, typed=typed)
    page.el("#untagBtn").click()
    toast_says(page, "Titles are set or cleared with Add")
    assert queued(page) == []
    assert type_tags(page) == before
    assert page.el("#tagInput").get_attribute("value") == typed
    assert sel_count(page) == "3 selected"


def test_a_title_waits_for_a_selection(page):
    opened(page)
    page.el("#selectBtn").click()
    type_tags(page, typed='"foo')
    page.el("#addTagsBtn").click()
    toast_says(page, "Select some images first")
    assert type_tags(page) == [["Title: foo", "chip title"]]
    assert queued(page) == []


@pytest.mark.req("WEB-48", "TECH-03")
def test_a_stale_tab_sets_titles_without_losing_other_changes(page, tabs):  # noqa: F811
    gif, dog, cat = hashes(page)
    deafen(page)
    for h in (gif, dog):
        modifier_click(page, tile(page, h), Keys.CONTROL)
    type_tags(page, picked=['"Zoo'])
    tabs.to(1)
    save_queue(page, [name_entry(dog, "Rex"), name_entry(cat, "Tabby")])
    tabs.to(0)
    page.el("#addTagsBtn").click()
    toast_says(page, "Queued:")
    assert names(page) == {cat: "Tabby", gif: "Zoo", dog: "Zoo"}


# --- Help -------------------------------------------------------------------

def help_shown(page):
    """Whether the selection bar's help shows, checking its button agrees.

    Args:
        page: The WebSIL fixture, opened.

    Returns:
        bool
    """
    shown = page.visible("#selHelp")
    assert page.el("#selHelpBtn").get_attribute("aria-expanded") == str(shown).lower()
    return shown


def test_help_opens_and_closes_every_way(page):
    choose(page)
    button = page.el("#selHelpBtn")
    # First in the bar, before the count
    assert button.rect["x"] + button.rect["width"] <= page.el("#selN").rect["x"]
    assert not help_shown(page)
    button.click()
    assert help_shown(page)
    page.el("#selHelp").click()
    assert help_shown(page)
    button.click()
    assert not help_shown(page)
    button.click()
    page.el("#count").click()
    assert not help_shown(page)
    # Escape closes only the help, from the page or the tag box
    for focus in ("body", "#tagInput"):
        button.click()
        page.el(focus).send_keys(Keys.ESCAPE)
        assert not help_shown(page)
        assert sel_count(page) == "3 selected"


def test_help_covers_what_the_bar_does(page):
    choose(page)
    page.el("#selHelpBtn").click()
    text = page.el("#selHelp").text
    for part in ("New tag", "@Field", "SILCOPY", "title", "clears their titles", "Add",
                 "Remove", "Select all shown", "Show only selected", "Clear selection",
                 "leave selection mode", "pin or unpin it", "Dog 3/12"):
        assert part in text
    # Inside the window, under the bar
    r, bar = page.el("#selHelp").rect, page.el("#selBar").rect
    assert r["y"] >= bar["y"] + bar["height"]
    assert r["x"] >= 0


@pytest.mark.req("WEB-19")
def test_only_one_help_is_open(page):
    choose(page)
    page.el("#selHelpBtn").click()
    page.el("#filterHelpBtn").click()
    assert page.visible("#filterHelp") and not help_shown(page)
    page.el("#selHelpBtn").click()
    assert help_shown(page) and not page.visible("#filterHelp")
    # ? is the filter box's help
    page.el("body").send_keys("?")
    assert page.visible("#filterHelp") and not help_shown(page)


def test_leaving_the_mode_closes_the_help(page):
    choose(page)
    page.el("#selHelpBtn").click()
    # By keyboard, as a click anywhere outside closes it
    page.el("#selectBtn").send_keys(Keys.ENTER)
    assert not page.visible("#selBar")
    assert not help_shown(page)
