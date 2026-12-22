"""WebSIL tests: bookmarking one file from the context menu (WEB-45), and
opening such a bookmark.

The test library's images are plasma.png (Animal/Dog), animated.gif (Meme)
and transparent.png (Animal/Cat, Meme); see MANIFEST in conftest.py. The
`many` library adds MANY untagged GIFs, dated before them, so shown after.
"""

import pytest

from conftest import MANY
from test_audio import open_audio
from test_audio import tile as audio_tile
from test_menu import open_menu, tile
from test_selection import opened, toast_says
from test_view import open_on, wait_placed
from test_websil import image_hash


def menu_bookmark(page):
    """Click the context menu's Bookmark, and read the address it writes.

    Args:
        page: The WebSIL fixture, with the context menu open.

    Returns:
        str: The fragment, without '#'.
    """
    page.el("#tmBookmark").click()
    url = page.driver.current_url
    return url.split("#", 1)[1] if "#" in url else ""


def ringed(page):
    """The view positions of the tiles with a ring animating.

    Args:
        page: The WebSIL fixture, opened.

    Returns:
        list[int]
    """
    return page.driver.execute_script(
        "return [...document.querySelectorAll('#grid .tile')]"
        ".filter((t) => t.getAnimations().length).map((t) => Number(t.dataset.i))")


def many_hash(n):
    """The hash of one of the `many` library's GIFs.

    Args:
        n: Which, from 0 to MANY - 1.

    Returns:
        str
    """
    return "a" + str(n).zfill(31)


def section_of(page, i):
    """The By Tag section heading a tile falls under.

    Args:
        page: The WebSIL fixture, in the By Tag layout.
        i: The tile's view position.

    Returns:
        str: The heading's tag, eg 'Meme'.
    """
    return page.driver.execute_script(
        "let e = document.querySelector(`#grid .tile[data-i='${arguments[0]}']`);"
        "while (e && !e.matches('h2.section')) e = e.previousElementSibling;"
        "return e.firstChild.textContent.trim();", i)


@pytest.mark.req("WEB-45", "WEB-20")
def test_menu_bookmark_adds_the_file_to_the_settings(page):
    opened(page, "tag=Animal&sort=name")
    h = image_hash(page, "Animal/Dog")
    open_menu(page, tile(page, h))
    assert page.el("#tmBookmark").get_attribute("data-tip") == \
        "Update URL with SIL settings and this image"
    assert menu_bookmark(page) == f"tag=Animal&sort=name&file={h}"
    toast_says(page, "URL updated, copy or bookmark")
    assert page.visible("#tagMenu")


@pytest.mark.req("WEB-45")
def test_an_audio_file_bookmark_goes_back_to_it(page):
    open_audio(page)
    open_menu(page, audio_tile(page, "Alpha"))
    assert page.el("#tmBookmark").get_attribute("data-tip") == \
        "Update URL with SIL settings and this audio"
    settings = menu_bookmark(page)
    assert settings.startswith("file=")
    open_audio(page, settings)
    page.wait(lambda d: ringed(page))
    assert page.all("#grid .tile")[ringed(page)[0]] == audio_tile(page, "Alpha")


@pytest.mark.req("WEB-45")
def test_menu_bookmark_in_the_full_window_view_adds_full(page):
    h = open_on(page, "Animal/Dog")
    open_menu(page, page.el("#lbMedia img"))
    assert menu_bookmark(page) == f"file={h}&full=on"


@pytest.mark.req("WEB-45")
def test_by_tag_bookmark_names_the_section_of_a_file_shown_twice(page):
    opened(page, "layout=tags")
    twice = image_hash(page, "Animal/Cat")
    memes = [int(t.get_attribute("data-i")) for t in page.all(
        f"#grid .tile:has(img[src*='{twice}'])")]
    assert len(memes) == 2
    meme = next(i for i in memes if section_of(page, i) == "Meme")
    open_menu(page, page.el(f"#grid .tile[data-i='{meme}']"))
    assert menu_bookmark(page) == f"layout=tags&file={twice}&section=Meme"
    # A file shown once needs no section
    once = image_hash(page, "Animal/Dog")
    open_menu(page, tile(page, once))
    assert menu_bookmark(page) == f"layout=tags&file={once}"


@pytest.mark.req("WEB-45")
def test_opening_a_file_bookmark_jumps_to_it_and_rings_it(page):
    target = MANY - 100
    page.open(f"file={many_hash(target)}", library="many")
    page.wait(lambda d: ringed(page))
    js = (
        "const t = document.querySelector(`#grid .tile img[src*='${arguments[0]}']`)"
        ".closest('.tile');"
        "const r = t.getBoundingClientRect();"
        "const m = document.querySelector('main').getBoundingClientRect();")
    # Centred again once the rows near it are drawn
    page.wait(lambda d: d.execute_script(
        js + "return Math.abs(r.top + r.height / 2 - m.top - m.height / 2) < 2", many_hash(target)))
    state = page.driver.execute_script(
        "const t = document.querySelector(`#grid .tile img[src*='${arguments[0]}']`)"
        ".closest('.tile');"
        "const r = t.getBoundingClientRect();"
        "const m = document.querySelector('main').getBoundingClientRect();"
        "return {i: Number(t.dataset.i), mid: r.top + r.height / 2, main: m.top + m.height / 2,"
        " drawn: document.querySelectorAll('#grid .tile').length,"
        " srcs: performance.getEntriesByType('resource').map((e) => e.name)}", many_hash(target))
    assert ringed(page) == [state["i"]]
    assert abs(state["mid"] - state["main"]) < 2
    # Drawn up to it, and a little more, not the whole view
    assert state["i"] < state["drawn"] < MANY + 3
    # Images far above it were jumped past, so never fetched
    assert not any(many_hash(10) in s for s in state["srcs"])
    assert not page.visible("#urlNote")


@pytest.mark.req("WEB-45")
def test_the_ring_pulses_three_times(page):
    h = image_hash(page.open(), "Animal/Dog")
    page.open(f"file={h}")
    page.wait(lambda d: ringed(page))
    timing = page.driver.execute_script(
        "const t = document.querySelector(`#grid .tile img[src*='${arguments[0]}']`)"
        ".closest('.tile');"
        "return t.getAnimations()[0].effect.getComputedTiming()", h)
    assert timing["iterations"] == 3
    assert 2000 <= timing["activeDuration"] <= 3000


@pytest.mark.req("WEB-45")
def test_reduced_motion_holds_the_ring_still(page):
    driver = page.driver
    if not hasattr(driver, "execute_cdp_cmd"):
        pytest.skip("media emulation needs Chromium")
    driver.execute_cdp_cmd("Emulation.setEmulatedMedia", {
        "features": [{"name": "prefers-reduced-motion", "value": "reduce"}]})
    try:
        h = image_hash(page.open(), "Animal/Dog")
        page.open(f"file={h}")
        page.wait(lambda d: ringed(page))
        offsets = driver.execute_script(
            "const t = document.querySelector(`#grid .tile img[src*='${arguments[0]}']`)"
            ".closest('.tile');"
            "return t.getAnimations()[0].effect.getKeyframes().map((f) => f.outlineOffset)", h)
        assert set(offsets) == {"-4px"}
    finally:
        driver.execute_cdp_cmd("Emulation.setEmulatedMedia", {"features": []})


def crosshair(page, h):
    """The crosshair's bars and the tile they cross, as screen rectangles.

    Args:
        page: The WebSIL fixture, with a crosshair up.
        h: The hash of the file its tile shows.

    Returns:
        dict: 'tile', 'grid' and 'main' rectangles, and 'bars', side
            ('left', 'right', 'up', 'down') to rectangle, or None if hidden.
    """
    return page.driver.execute_script(
        "const box = (e) => { const r = e.getBoundingClientRect();"
        " return {l: r.left, r: r.right, t: r.top, b: r.bottom}; };"
        "const t = document.querySelector(`#grid .tile img[src*='${arguments[0]}']`)"
        ".closest('.tile');"
        "const bars = {};"
        "for (const b of document.querySelectorAll('.xhair'))"
        " bars[b.classList[1]] = b.hidden ? null : box(b);"
        "return {tile: box(t), grid: box(document.getElementById('grid')),"
        " main: box(document.querySelector('main')), bars}", h)


@pytest.mark.req("WEB-45")
def test_a_crosshair_points_at_the_ringed_tile(page):
    target = MANY - 100
    h = many_hash(target)
    page.open(f"file={h}", library="many")
    page.wait(lambda d: ringed(page))
    js = (
        "const t = document.querySelector(`#grid .tile img[src*='${arguments[0]}']`)"
        ".closest('.tile');"
        "const r = t.getBoundingClientRect();"
        "const m = document.querySelector('main').getBoundingClientRect();"
        "return Math.abs(r.top + r.height / 2 - m.top - m.height / 2) < 2")
    page.wait(lambda d: d.execute_script(js, h))
    page.driver.execute_script("return new Promise(requestAnimationFrame)")
    x = crosshair(page, h)
    t, g, m, bars = x["tile"], x["grid"], x["main"], x["bars"]
    assert set(bars) == {"left", "right", "up", "down"}
    mid_x, mid_y = (t["l"] + t["r"]) / 2, (t["t"] + t["b"]) / 2
    # Through the tile's middle, stopping short of it and its ring; a
    # tile at the grid's edge has no bar on that side
    room = {"left": t["l"] - g["l"], "right": g["r"] - t["r"]}
    assert any(room[side] > 20 for side in room)
    for side in ("left", "right"):
        b = bars[side]
        assert (b is None) == (room[side] <= 16)
        if b:
            assert abs((b["t"] + b["b"]) / 2 - mid_y) < 1
    for side in ("up", "down"):
        b = bars[side]
        assert b and abs((b["l"] + b["r"]) / 2 - mid_x) < 1
    if bars["left"]:
        assert t["l"] - bars["left"]["r"] >= 12 and abs(bars["left"]["l"] - g["l"]) < 1
    if bars["right"]:
        assert bars["right"]["l"] - t["r"] >= 12 and abs(bars["right"]["r"] - g["r"]) < 1
    # Across the window's height
    assert t["t"] - bars["up"]["b"] >= 12 and bars["down"]["t"] - t["b"] >= 12
    assert abs(bars["up"]["t"] - m["t"]) < 1 and abs(bars["down"]["b"] - m["b"]) < 1
    # Fading in time with the ring, and gone after it
    timing = page.driver.execute_script(
        "return document.querySelector('.xhair').getAnimations()[0].effect.getComputedTiming()")
    assert timing["iterations"] == 3
    page.wait(lambda d: not ringed(page), timeout=6)
    page.wait(lambda d: not d.execute_script("return document.querySelectorAll('.xhair').length"))


@pytest.mark.req("WEB-45")
def test_the_crosshair_stops_at_the_grid_ends(page):
    h = image_hash(page.open(), "Animal/Dog")
    page.open(f"file={h}")
    page.wait(lambda d: ringed(page))
    x = crosshair(page, h)
    # A short grid: the bars below and to the sides end with its tiles,
    # and a bar with no room is hidden
    down = x["bars"]["down"]
    assert down is None or down["b"] <= x["grid"]["b"] + 1
    left = x["bars"]["left"]
    assert left is None or left["l"] >= x["grid"]["l"] - 1


@pytest.mark.req("WEB-45")
def test_a_new_crosshair_replaces_the_last(page):
    opened(page)
    for name in ("Meme", "Animal/Dog"):
        h = image_hash(page, name)
        page.driver.execute_script("location.hash = arguments[0]", f"file={h}")
        page.wait(lambda d: ringed(page) and page.el(
            f"#grid .tile[data-i='{ringed(page)[0]}'] img").get_attribute("src").find(h) >= 0)
    assert page.driver.execute_script("return document.querySelectorAll('.xhair').length") == 4


@pytest.mark.req("WEB-45")
def test_full_on_opens_the_full_window_view(page):
    h = image_hash(page.open(), "Meme")
    page.open(f"tag=Meme&file={h}&full=on")
    wait_placed(page, h)
    assert not ringed(page)


@pytest.mark.req("WEB-45")
def test_by_tag_goes_to_the_section_named(page):
    twice = image_hash(page.open(), "Animal/Cat")
    for section in ("Meme", "Animal/Cat"):
        page.open(f"layout=tags&file={twice}&section={section}")
        page.wait(lambda d: ringed(page))
        assert section_of(page, ringed(page)[0]) == section
    # A section the file isn't in: its first
    page.open(f"layout=tags&file={twice}&section=Space")
    page.wait(lambda d: ringed(page))
    assert section_of(page, ringed(page)[0]) == "Animal/Cat"
    assert not page.visible("#urlNote")


@pytest.mark.req("WEB-45")
def test_changing_the_address_goes_to_the_file(page):
    opened(page)
    h = image_hash(page, "Meme")
    page.driver.execute_script("location.hash = arguments[0]", f"file={h}")
    page.wait(lambda d: ringed(page))
    assert page.el(f"#grid .tile[data-i='{ringed(page)[0]}'] img").get_attribute(
        "src").find(h) >= 0


@pytest.mark.req("WEB-45", "WEB-20")
@pytest.mark.parametrize("settings, part, why", [
    ("tag=Meme&file=FILTERED", "file=", "not among the files shown"),
    ("file=0123abc", "file=0123abc", "not among the files shown"),
    ("section=Meme", "section=Meme", "needs a file"),
    ("full=on", "full=on", "needs a file"),
])
def test_unusable_file_settings_are_listed(page, settings, part, why):
    if "FILTERED" in settings:
        h = image_hash(page.open(), "Animal/Dog")
        settings = settings.replace("FILTERED", h)
        part += h
    opened(page, settings)
    page.wait(lambda d: page.visible("#urlNote"))
    rows = page.driver.execute_script(
        "return [...document.querySelectorAll('#urlNoteBody tr')]"
        ".map((r) => [r.cells[0].textContent, r.cells[1].textContent])")
    assert [part, why] in rows
