"""WebSIL in a real browser: audio in the rest of the page, the statistics
dialog (WEB-10) and the context menu (WEB-24, WEB-27).

The audio library (see conftest.py, AUDIO_MANIFEST) holds, in Newest order,
Zed (zed.ogg, 1 s), Alpha (alpha.flac, 5 s), Blue Song (blue  song.mp3,
2 s) and plasma.png (Animal/Dog).
"""

import pytest
from selenium.webdriver.common.action_chains import ActionChains
from selenium.webdriver.common.keys import Keys

from test_audio import open_audio, tile
from test_menu import open_menu
from test_selection import toast_says, type_tags
from test_view import key
from test_websil import image_hash, pending_manifest


def file_id(page, ext):
    """The ID (or hash) of the library's file with a suffix.

    Args:
        page: The WebSIL fixture, opened.
        ext: eg 'flac'; one file of the audio library has each.

    Returns:
        str
    """
    return page.driver.execute_script(
        "return window.SIL_DATA.images.find((i) => i[1] === arguments[0])[0]", ext)


def open_info(page):
    """Open the statistics dialog.

    Args:
        page: The WebSIL fixture, opened.

    Returns:
        None
    """
    page.el("#infoBtn").click()
    page.wait(lambda d: page.el("#infoDlg").get_attribute("open") is not None)


def bars(page):
    """The histogram's bars: each one's label and its parts' kinds.

    Args:
        page: The WebSIL fixture, with the statistics dialog open.

    Returns:
        list[list[str]]: Per bar, its parts' kinds from the bottom, eg
        ['images', 'audio'].
    """
    return page.driver.execute_script(
        "return [...document.querySelectorAll('#infoDlg svg.hist g.bar')]"
        ".map((g) => [...g.querySelectorAll('path.b')].map((p) => p.classList[1]))")


def hover_tip(page, element):
    """Hover an element and return the tooltip it shows.

    Args:
        page: The WebSIL fixture.
        element: eg a histogram bar's hit area.

    Returns:
        str
    """
    ActionChains(page.driver).move_to_element(element).perform()
    page.wait(lambda d: page.visible("#tooltip"))
    return page.el("#tooltip").get_attribute("textContent")


def select(page, title):
    """Select a tile by its check box, which a click on an audio tile's
    middle (its play button) would miss.

    Args:
        page: The WebSIL fixture, opened.
        title: eg 'Alpha', or '' for plasma.png.

    Returns:
        None
    """
    if not page.visible("#selBar"):
        page.el("#selectBtn").click()
    tile(page, title).find_element("css selector", ".check").click()


# --- WEB-10 statistics ---------------------------------------------------

@pytest.mark.req("WEB-10")
def test_statistics_count_files_of_each_kind_and_the_playing_time(page):
    open_audio(page)
    open_info(page)
    assert page.el(".stats .stat b").text == "4"
    assert [s.text for s in page.all(".stats .stat span")] == [
        "files", "total file size", "average file size", "tags", "added"]
    assert [h.text for h in page.all("#infoBody th")] == [
        "Type", "Files", "Share", "Total file size", "Average file size"]
    assert page.el("#infoKinds").text == "1 images, 0 video, 3 audio playing 0:08"
    assert "Shown with current filters: 4 files" in page.el("#infoBody").text
    kinds = page.driver.execute_script(
        "return Object.fromEntries([...document.querySelectorAll('#infoBody tbody tr')]"
        ".map((r) => [r.cells[0].textContent, r.cells[0].className]))")
    assert kinds == {"flac": "k-audio", "mp3": "k-audio", "ogg": "k-audio", "png": "k-images"}


@pytest.mark.req("WEB-10", "WEB-34")
def test_statistics_say_how_many_audio_files_have_no_known_length(page):
    # Data from an older SIL has no metadata, so no lengths
    open_audio(page, library="audio old")
    open_info(page)
    assert page.el("#infoKinds").text == "1 images, 0 video, 3 audio (3 of unknown length)"


@pytest.mark.req("WEB-10")
def test_bars_stack_their_kinds_with_a_legend(page):
    open_audio(page)
    open_info(page)
    parts = bars(page)
    assert sorted(k for bar in parts for k in bar).count("images") == 1
    # Images at the bottom of any bar they share
    for bar in parts:
        assert bar == sorted(bar, key=["images", "video", "audio"].index)
    # The legend has the kinds the library holds, in their colors
    legend = page.driver.execute_script(
        "return [...document.querySelectorAll('#infoDlg .legend span')]"
        ".map((s) => [s.textContent, s.querySelector('i').className])")
    assert legend == [["images", "k-images"], ["audio", "k-audio"]]
    # Each bar's tooltip gives its parts' counts
    tips = [hover_tip(page, hit) for hit in page.all("#infoDlg svg.hist rect.hit")]
    plasma = [t for t in tips if "images" in t]
    assert len(plasma) == 1 and ": 1 images" in plasma[0].split("%)")[1]
    assert sum(int(t.split(" files")[0].split(": ")[-1]) for t in tips) == 4
    # Drawn over the dialog, not behind it: the topmost element at its middle
    on_top = page.driver.execute_script(
        "const t = document.getElementById('tooltip'); t.style.pointerEvents = 'auto';"
        "const r = t.getBoundingClientRect();"
        "return document.elementFromPoint(r.left + r.width / 2, r.top + r.height / 2) === t;")
    assert on_top


@pytest.mark.req("WEB-10")
def test_bins_double_as_far_as_the_largest_file_needs(page):
    open_audio(page, library="audio big")
    open_info(page)
    label = page.el("#infoDlg svg.hist").get_attribute("aria-label")
    # 40 MB is in a bar of its own, with no "and over" bar
    assert label.endswith("32 MB–64 MB: 1 (1 audio)")
    assert "≥" not in label
    page.all("#infoDlg svg.hist rect.hit")[-1].click()
    page.wait(lambda d: page.el("#infoDlg").get_attribute("open") is None)
    assert page.el("#sizeMin").get_attribute("value") == "32mb"
    assert page.el("#sizeMax").get_attribute("value") == "64mb"
    # The size filter only: the type is untouched
    assert page.el("#typeSel").get_attribute("value") == ""
    page.wait_count("1 / 4")


@pytest.mark.req("WEB-10")
@pytest.mark.parametrize("theme", ["dark", "light"])
def test_the_kinds_colors_differ_from_each_other_and_from_the_marks(page, theme):
    open_audio(page)
    colors = page.driver.execute_script(
        "document.documentElement.dataset.theme = arguments[0];"
        "const s = getComputedStyle(document.documentElement);"
        "return ['--kImages', '--kVideo', '--kAudio', '--pending', '--select', '--exclude', '--op']"
        ".map((v) => s.getPropertyValue(v).trim().toLowerCase())", theme)
    assert len(set(colors)) == len(colors)
    assert all(colors)


# --- WEB-24 and WEB-27 the context menu ----------------------------------

@pytest.mark.req("WEB-24")
def test_the_menu_opens_audio_in_a_new_tab(page):
    open_audio(page)
    driver = page.driver
    home, before = driver.current_window_handle, set(driver.window_handles)
    open_menu(page, tile(page, "Alpha"))
    assert page.el("#tmOpen").get_attribute("data-tip") == "Open audio in new tab"
    assert page.el("#tmHead").text == "Add a tag to this audio file"
    page.el("#tmOpen").click()
    page.wait(lambda d: len(d.window_handles) == len(before) + 1)
    [tab] = set(driver.window_handles) - before
    try:
        driver.switch_to.window(tab)
        page.wait(lambda d: d.current_url.endswith(".flac"))
    finally:
        driver.close()
        driver.switch_to.window(home)
    # An image's menu still says image
    open_menu(page, tile(page, ""))
    assert page.el("#tmOpen").get_attribute("data-tip") == "Open image in new tab"
    assert page.el("#tmHead").text == "Add a tag to this image"


@pytest.mark.req("WEB-24", "WEB-36")
def test_slash_opens_the_menu_in_an_audio_view(page):
    open_audio(page)
    tile(page, "Alpha").click()
    page.wait(lambda d: page.visible("#lightbox"))
    key(page, "/")
    page.wait(lambda d: page.visible("#tagMenu"))
    assert page.el("#tmOpen").get_attribute("data-tip") == "Open audio in new tab"


def offered(page, typed):
    """The operation tags the menu's tag box offers for some text.

    Args:
        page: The WebSIL fixture, with the menu open.
        typed: Text to type, eg 'SIL'.

    Returns:
        list[str]
    """
    page.el("#tmInput").send_keys(typed)
    page.wait(lambda d: page.visible("#complete"))
    return page.driver.execute_script(
        "return [...document.querySelectorAll('#complete [role=option]')]"
        ".map((r) => r.querySelector('span').textContent).filter((t) => t.startsWith('SIL'))")


@pytest.mark.req("WEB-27", "WEB-25")
def test_silmakegif_is_not_offered_for_audio(page):
    open_audio(page)
    open_menu(page, tile(page, "Alpha"))
    ops = offered(page, "SIL")
    assert "SILMAKEGIF" not in ops and "SILREMOVE" in ops
    page.el("#tmInput").send_keys(Keys.ESCAPE)
    open_menu(page, tile(page, ""))
    assert "SILMAKEGIF" in offered(page, "SIL")


@pytest.mark.req("WEB-27", "WEB-24")
def test_silmakegif_for_images_and_audio_queues_the_images_only(page):
    open_audio(page)
    select(page, "Alpha")
    select(page, "")
    open_menu(page, tile(page, ""))
    assert page.el("#tmHead").text == "Add a tag to 2 selected files"
    assert "SILMAKEGIF" in offered(page, "silmake")
    page.el("#complete [role=option]").click()
    toast_says(page, "Queued: export 1 image as GIF (1 audio file left out)")
    lines = pending_manifest(page)
    assert f"MAKEGIF={image_hash(page, 'Animal/Dog')}" in lines
    assert not any(file_id(page, "flac") in line for line in lines)


@pytest.mark.req("WEB-27", "WEB-31")
def test_silmakegif_for_audio_only_is_refused_in_the_selection_bar(page):
    open_audio(page)
    select(page, "Alpha")
    type_tags(page, picked=["silmakegif"])
    page.el("#addTagsBtn").click()
    toast_says(page, "SILMAKEGIF exports images only, not audio")
    assert pending_manifest(page) == []


@pytest.mark.req("WEB-27", "WEB-24")
def test_other_operations_apply_to_audio(page):
    open_audio(page)
    open_menu(page, tile(page, "Zed"))
    offered(page, "silremove")
    page.el("#complete [role=option]").click()
    toast_says(page, "Queued: remove this audio file from the library")
    lines = pending_manifest(page)
    assert lines[lines.index("REMOVE") + 1].startswith(file_id(page, "ogg"))
    assert "# Remove 1 file(s) from this library: each file, its tags, and its" in lines
    # The full window view shows it queued, as for an image
    # By script, as the toast may cover the tile
    page.driver.execute_script("arguments[0].click()", tile(page, "Zed"))
    page.wait(lambda d: page.visible("#lightbox"))
    assert page.el("#lbCaption .lbtag.remove").get_attribute("textContent") == "SILREMOVE×"


@pytest.mark.req("WEB-27", "WEB-24")
def test_a_refetch_names_audio_as_files(page):
    open_audio(page)
    open_menu(page, tile(page, "Zed"))
    offered(page, "silrefetch")
    page.el("#complete [role=option]").click()
    toast_says(page, "Queued: download this audio file again from source")
    assert "# Download 1 file(s) again from the web addresses they came from. Each" in \
        pending_manifest(page)
