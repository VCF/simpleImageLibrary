"""WebSIL in a real browser: audio, in the grid and the full window view.

The audio library (see conftest.py, AUDIO_MANIFEST) holds, in Newest order:
  Zed        zed.ogg         Solo, no album, no art
  Alpha      alpha.flac      The Band, First Album, disc 1/2, track 1, no art
  Blue Song  blue  song.mp3  The Band, First Album, track 2, 1999, with art
  plasma.png                 Animal/Dog, unnamed
Playing them is test_player.py's.
"""

import pytest
from selenium.webdriver.common.keys import Keys
from selenium.webdriver.support.ui import Select

from test_selection import toast_says
from test_view import caption, fastest, key, shown_hash

pytestmark = pytest.mark.req("WEB-35")

ORDER = ["Zed", "Alpha", "Blue Song", ""]


def open_audio(page, settings="", library="audio"):
    """Open an audio library's page, and wait for its tiles.

    Args:
        page: The WebSIL fixture.
        settings: Address fragment without '#', eg 'sort=album'.
        library: 'audio', 'audio noart' or 'audio old'.

    Returns:
        WebSIL: The page.
    """
    page.open(settings, library=library)
    page.wait(lambda d: len(page.all("#grid .tile")) > 0)
    return page


def titles(page):
    """Each tile's title, in grid order: '' for a tile without one (images).

    Args:
        page: The WebSIL fixture, opened.

    Returns:
        list[str]
    """
    return page.driver.execute_script(
        "return [...document.querySelectorAll('#grid .tile')]"
        ".map((t) => t.querySelector('.atitle .t')?.textContent ?? '')")


def tile(page, title):
    """The tile with a title.

    Args:
        page: The WebSIL fixture, opened.
        title: eg 'Alpha'.

    Returns:
        WebElement
    """
    return page.all("#grid .tile")[titles(page).index(title)]


def tile_parts(page, title):
    """What a tile shows: its art's source, notes, artist and labels.

    Args:
        page: The WebSIL fixture, opened.
        title: eg 'Alpha'.

    Returns:
        dict: art (the img's src attribute, or None), notes (bool),
        artist (text, or None), kind (bool: a type label), audio (the
        tile's class), tip (its tooltip).
    """
    return page.driver.execute_script(
        "const t = arguments[0], img = t.querySelector('img'), a = t.querySelector('.atitle .a');"
        "return {art: img && img.getAttribute('src'), notes: !!t.querySelector('.notes use'),"
        " artist: a && a.textContent, kind: !!t.querySelector('.kind'),"
        " audio: t.classList.contains('audio'), tip: t.title};", tile(page, title))


def test_audio_tiles_show_their_art_or_notes_title_and_artist(page):
    open_audio(page)
    blue = tile_parts(page, "Blue Song")
    assert blue["art"].startswith("web/cache/art/") and blue["art"].endswith(".png")
    assert blue == dict(blue, notes=False, artist="The Band", kind=False, audio=True)
    alpha = tile_parts(page, "Alpha")
    assert alpha == dict(alpha, art=None, notes=True, artist="The Band", kind=False)
    # The art is the cached copy, and the browser decodes it
    page.wait(lambda d: d.execute_script(
        "return arguments[0].querySelector('img').naturalWidth === 320", tile(page, "Blue Song")))


def test_an_audio_tooltip_gives_what_the_file_has(page):
    open_audio(page)
    lines = tile_parts(page, "Blue Song")["tip"].split("\n")
    assert lines[:4] == ["Blue Song", "The Band, 1999", "First Album", lines[3]]
    assert lines[3].startswith("mp3 · 0:02 · ")
    assert "Music" in lines[5]
    # No year or album: left out, not left blank
    zed = tile_parts(page, "Zed")["tip"].split("\n")
    assert zed[:2] == ["Zed", "Solo"] and zed[2].startswith("ogg · 0:01 · ")


@pytest.mark.req("WEB-17")
def test_audio_art_follows_the_tiles_setting(page):
    def fit():
        return page.driver.execute_script(
            "return getComputedStyle(arguments[0].querySelector('img')).objectFit",
            tile(page, "Blue Song"))

    open_audio(page)
    assert fit() == "contain"
    open_audio(page, "tiles=fill")
    assert fit() == "cover"


@pytest.mark.req("WEB-34")
def test_art_that_fails_to_load_shows_the_notes(page):
    open_audio(page, library="audio noart")
    page.wait(lambda d: tile_parts(page, "Blue Song")["notes"])
    assert tile_parts(page, "Blue Song")["art"] is None


def test_data_without_audio_metadata_still_shows_audio_by_name(page):
    open_audio(page, library="audio old")
    # With no albums to go by, a day's audio is in name order
    assert titles(page) == ["Alpha", "Blue Song", "Zed", ""]
    assert tile_parts(page, "Alpha") == dict(tile_parts(page, "Alpha"), notes=True, artist=None)


@pytest.mark.req("REQ-16")
def test_a_queued_name_retitles_the_tile_and_the_view(page):
    open_audio(page)
    tile(page, "Alpha").click()
    page.wait(lambda d: page.visible("#lightbox"))
    page.el("#lbCaption .lbname").click()
    # The box opens with its text selected, so typing replaces it
    page.el("#lbCaption .lbnameedit").send_keys("Alpha Prime", Keys.ENTER)
    page.wait(lambda d: page.el("#lbMedia .lbtitle .t").text == "Alpha Prime")
    key(page, Keys.ESCAPE)
    page.wait(lambda d: "Alpha Prime" in titles(page))
    assert tile_parts(page, "Alpha Prime")["tip"].startswith("Alpha Prime\n")


# --- WEB-36 full window view ------------------------------------------------

def view_parts(page):
    """What the full window view shows of an audio file.

    Args:
        page: The WebSIL fixture, in the full window view.

    Returns:
        dict: art (src attribute or None), notes (bool), title, by (the
        line under it, or None), playing (whether the view holds any
        audio or video element, or the player a file).
    """
    return page.driver.execute_script(
        "const b = document.getElementById('lbMedia'), img = b.querySelector('.lbaudio img'),"
        " by = b.querySelector('.lbtitle .a');"
        "return {art: img && img.getAttribute('src'), notes: !!b.querySelector('.lbaudio .notes'),"
        " title: b.querySelector('.lbtitle .t').textContent, by: by && by.textContent,"
        " playing: !!b.querySelector('audio, video')"
        " || !!document.getElementById('pAudio').getAttribute('src')};")


@pytest.mark.req("WEB-36", "WEB-04", "WEB-05")
def test_the_view_shows_art_title_artist_and_year_without_playing(page):
    open_audio(page)
    tile(page, "Blue Song").click()
    page.wait(lambda d: page.visible("#lightbox"))
    parts = view_parts(page)
    assert parts == dict(parts, notes=False, title="Blue Song", by="The Band · 1999", playing=False)
    assert parts["art"].startswith("web/cache/art/")
    assert "0:02" in caption(page) and "mp3" not in caption(page)
    key(page, "i")
    assert "mp3" in caption(page)
    # Not placed for zoom: CSS fits it, so it has no inline size
    assert page.driver.execute_script(
        "return document.querySelector('#lbMedia img').style.width") == ""


@pytest.mark.req("WEB-36")
def test_the_view_steps_through_audio_and_shows_notes_without_art(page):
    open_audio(page)
    tile(page, "Zed").click()
    page.wait(lambda d: page.visible("#lightbox"))
    assert view_parts(page) == dict(view_parts(page), notes=True, art=None, title="Zed", by="Solo")
    key(page, Keys.ARROW_RIGHT)
    page.wait(lambda d: view_parts(page)["title"] == "Alpha")


@pytest.mark.req("WEB-36", "WEB-06")
def test_zoom_on_audio_says_it_is_for_images_only(page):
    open_audio(page)
    tile(page, "Blue Song").click()
    page.wait(lambda d: page.visible("#lightbox"))
    key(page, "+")
    assert "(images only)" in toast_says(page, "Zoom:")
    assert page.driver.execute_script(
        "const b = document.getElementById('lbMedia');"
        "return [b.querySelector('img').style.width, b.classList.contains('pan')];") == ["", False]


@pytest.mark.req("WEB-36", "WEB-07")
def test_the_slideshow_skips_audio(page):
    open_audio(page)
    tile(page, "Zed").click()
    page.wait(lambda d: page.visible("#lightbox"))
    zed = shown_hash(page)
    # S, as Space on an audio file plays it (WEB-39)
    key(page, "s")
    fastest(page)
    # Straight to plasma.png, the last file, past Alpha and Blue Song
    page.wait(lambda d: shown_hash(page) != zed, timeout=3)
    assert page.driver.execute_script("return !document.querySelector('#lbMedia .lbaudio')")
    toast_says(page, "Slideshow ended: last image")


@pytest.mark.req("WEB-36", "WEB-07")
def test_the_slideshow_button_starts_at_the_first_image(page):
    open_audio(page)
    page.el("#slideBtn").click()
    page.wait(lambda d: page.visible("#lightbox"))
    assert page.driver.execute_script("return !document.querySelector('#lbMedia .lbaudio')")
    page.open("type=audio", library="audio")
    page.wait_count("3 / 4")
    page.el("#slideBtn").click()
    toast_says(page, "No images to show")


# --- WEB-15, WEB-16, WEB-03 -------------------------------------------------

@pytest.mark.req("WEB-15", "WEB-20")
def test_the_type_filter_lists_kinds_and_their_suffixes(page):
    open_audio(page)
    options = [(o.get_attribute("value"), o.get_attribute("textContent"))
               for o in Select(page.el("#typeSel")).options]
    assert options == [("", "All types"), ("images", "All images"), ("png", "\u2003\u2003png"),
                       ("audio", "All audio"), ("flac", "\u2003\u2003flac"),
                       ("mp3", "\u2003\u2003mp3"), ("ogg", "\u2003\u2003ogg")]
    page.open("type=audio", library="audio")
    page.wait_count("3 / 4")
    assert titles(page) == ORDER[:3]
    page.open("type=Images", library="audio")
    page.wait_count("1 / 4")
    page.open("type=mp3", library="audio")
    page.wait_count("1 / 4")
    assert titles(page) == ["Blue Song"]


@pytest.mark.req("WEB-16", "WEB-20")
@pytest.mark.parametrize("sort, order", [
    ("", ORDER),
    ("sort=oldest", ORDER),
    ("sort=album", ORDER),
    ("sort=name", ["Alpha", "Blue Song", "Zed", ""]),
])
def test_audio_sorts_in_album_order(page, sort, order):
    open_audio(page, sort)
    assert titles(page) == order


@pytest.mark.req("WEB-03")
def test_the_count_and_empty_grid_say_files(page):
    open_audio(page)
    assert page.el("#count").get_attribute("title") == "4 of 4 files shown"
    page.open("min=100mb", library="audio")
    page.wait(lambda d: page.visible("#empty"))
    assert page.el("#empty").text == "No files match these filters."


@pytest.mark.req("TECH-02")
def test_the_test_server_answers_ranges(page):
    open_audio(page)
    got = page.driver.execute_async_script(
        "const done = arguments[0], src = document.querySelector('#grid .tile.audio img').src;"
        "fetch(src, {headers: {Range: 'bytes=1-4'}}).then(async (r) => done("
        " [r.status, r.headers.get('Content-Range').split('/')[0],"
        " (await r.arrayBuffer()).byteLength]));")
    assert got == [206, "bytes 1-4", 4]
