"""WebSIL in a real browser: audio, in the grid and the full window view.

The audio library (see conftest.py, AUDIO_MANIFEST) holds, in Newest order:
  Zed        zed.ogg         Solo, no album, no art
  Alpha      alpha.flac      The Band, First Album, disc 1/2, track 1, no art
  Blue Song  blue  song.mp3  The Band, First Album, track 2, 1999, with art
  plasma.png                 Animal/Dog, unnamed
The Album sort is mostly tested in the albums library (conftest.py, ALBUMS).
Playing them is test_player.py's.
"""

import pytest
from selenium.webdriver.common.keys import Keys
from selenium.webdriver.support.ui import Select

from test_selection import toast_says
from test_settings import drawer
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
    # No album comes after those with one
    ("sort=album", ["Alpha", "Blue Song", "Zed", ""]),
    ("sort=name", ["Alpha", "Blue Song", "Zed", ""]),
])
def test_audio_sorts_in_a_small_library(page, sort, order):
    open_audio(page, sort)
    assert titles(page) == order


# --- WEB-16, WEB-20, WEB-35 Album sort --------------------------------------

def names(page):
    """What each tile is called, images too, in grid order.

    Args:
        page: The WebSIL fixture, opened.

    Returns:
        list[str]: The tooltips' first lines, eg ['Un One', 'Apple'].
    """
    return page.driver.execute_script(
        "return [...document.querySelectorAll('#grid .tile')].map((t) => t.title.split('\\n')[0])")


def tile_lines(page):
    """The lines over each audio tile's art, title first.

    Args:
        page: The WebSIL fixture, opened.

    Returns:
        dict[str, list[str]]: The lines after the title, by title.
    """
    lines = page.driver.execute_script(
        "return [...document.querySelectorAll('#grid .atitle')]"
        ".map((t) => [...t.children].map((c) => c.textContent))")
    return {first: rest for first, *rest in lines}


def pick_sort(page, value):
    """Choose a sort in the filter drawer, and close the drawer.

    Args:
        page: The WebSIL fixture, opened.
        value: The option's value, eg 'album'.
    """
    Select(drawer(page).el("#sortSel")).select_by_value(value)
    page.el("body").send_keys(Keys.ESCAPE)


def album_order(live_first, b_first, banana_first):
    """The albums library in Album order.

    Args:
        live_first: Of two files on one track, Abe One Live comes first.
        b_first: Of two without a track, Extra B comes first.
        banana_first: Of the images, Banana comes first.

    Returns:
        list[str]: As names gives them, '#' for the file with no name.
    """
    def pair(a, b, swap):
        return [b, a] if swap else [a, b]

    return ["Un One", "Un Two", "Deux One", *pair("Extra A", "Extra B", b_first),
            *pair("Abe One", "Abe One Live", live_first), "Abe Two", "Zoe One", "Stray",
            "Lone", "Whole", "Half", "Zz Alto", "Beta", "Canto", "#",
            *pair("Apple", "Banana", banana_first)]


@pytest.mark.req("WEB-16", "WEB-20")
@pytest.mark.parametrize("sort, order", [
    ("album", album_order(True, True, True)),
    ("album,newest", album_order(True, True, True)),
    ("Album, Oldest", album_order(False, False, False)),
    ("album,name", album_order(False, False, False)),
    ("album,largest", album_order(True, False, False)),
    ("album,smallest", album_order(False, True, True)),
])
def test_album_is_laid_over_another_sort(page, sort, order):
    open_audio(page, f"sort={sort}", library="albums")
    assert not page.visible("#urlNote")
    # The file with neither name nor title shows its short ID
    assert [n if n in order else "#" for n in names(page)] == order


@pytest.mark.req("WEB-16")
def test_album_over_random_keeps_the_shuffle(page):
    open_audio(page, library="albums")
    pairs = [("Extra A", "Extra B"), ("Abe One", "Abe One Live"), ("Apple", "Banana")]

    def first_of_pairs():
        order = names(page)
        return [order.index(a) < order.index(b) for a, b in pairs]

    # Several shuffles, as a wrong order would match one in eight by chance
    for _ in range(8):
        pick_sort(page, "random")
        page.wait(lambda d: page.visible("#shuffleBtn"))
        shuffled = first_of_pairs()
        pick_sort(page, "album")
        page.wait(lambda d: not page.visible("#shuffleBtn"))
        assert names(page)[0] == "Un One"
        assert first_of_pairs() == shuffled


@pytest.mark.req("WEB-16", "WEB-20")
def test_the_address_remembers_the_sort_under_album(page):
    def bookmarked():
        page.el("#urlBtn").click()
        url = page.driver.current_url
        return url.split("#", 1)[1] if "#" in url else ""

    open_audio(page, library="albums")
    for under, written in [("name", "sort=album,name"), ("size-desc", "sort=album,largest"),
                           ("random", "sort=album,random"), ("date-desc", "sort=album")]:
        pick_sort(page, under)
        pick_sort(page, "album")
        assert bookmarked() == written
    # Read back, and kept when another filter changes
    open_audio(page, "sort=album,name&type=audio", library="albums")
    assert page.el("#sortSel").get_attribute("value") == "album"
    Select(drawer(page).el("#typeSel")).select_by_value("")
    page.wait_count("19")
    assert bookmarked() == "sort=album,name"
    assert names(page)[-2:] == ["Apple", "Banana"]


@pytest.mark.req("WEB-16", "WEB-20")
@pytest.mark.parametrize("sort", ["album,sideways", "album,album", "album,", "album,name,oldest"])
def test_an_unusable_sort_under_album_is_listed(page, sort):
    open_audio(page, f"sort={sort}", library="albums")
    assert [r.text for r in page.all("#urlNoteBody tr")] == [
        f"sort={sort} album may be followed by one of newest, oldest, name, "
        "largest, smallest, random"]
    assert page.el("#sortSel").get_attribute("value") == "date-desc"


@pytest.mark.req("WEB-16", "WEB-20")
def test_only_album_takes_a_second_sort(page):
    open_audio(page, "sort=name,oldest", library="albums")
    assert [r.text for r in page.all("#urlNoteBody tr")] == [
        "sort=name,oldest sort is one of newest, oldest, name, album, largest, smallest, random"]


@pytest.mark.req("WEB-16", "WEB-20")
def test_album_is_not_offered_without_audio(page):
    page.open("sort=album")
    page.wait_count("3")
    assert [r.text for r in page.all("#urlNoteBody tr")] == [
        "sort=album no audio files to sort by album"]
    values = [o.get_attribute("value") for o in page.all("#sortSel option")]
    assert values == ["date-desc", "date-asc", "name", "size-desc", "size-asc", "random"]
    assert page.el("#sortSel").get_attribute("value") == "date-desc"


@pytest.mark.req("WEB-16")
@pytest.mark.parametrize("layout", ["grid", "tags"])
def test_album_tiles_add_the_album_disc_and_track(page, layout):
    open_audio(page, f"sort=album&layout={layout}", library="albums")
    lines = tile_lines(page)
    unnamed = [t for t in lines if lines[t] == ["Nemo"]]
    assert len(unnamed) == 1
    del lines[unnamed[0]]
    assert lines == {
        # Disc 1 is shown as another file is on disc 2; no disc, no guess
        "Un One": ["Duo : Double", "Disc 1 - Track 1"],
        "Un Two": ["Duo : Double", "Track 2"],
        "Deux One": ["Duo : Double", "Disc 2 - Track 1"],
        "Extra A": ["Duo : Double", "Disc 1"],
        "Extra B": ["Duo : Double"],
        "Abe One": ["Abe : Hits", "Track 1"],
        "Abe One Live": ["Abe : Hits", "Track 1"],
        "Abe Two": ["Guest : hits", "Track 2"],
        "Zoe One": ["Zoe : Hits", "Track 1"],
        "Stray": ["Hits"],
        "Lone": ["Solo : Single", "Track 3"],
        "Whole": ["Solo : Totalled", "Disc 1 - Track 5"],
        "Half": ["Solo : Totalled", "Disc 1 - Track 6"],
        "Zz Alto": ["Track 7"],
        "Beta": ["Solo"],
        "Canto": ["Disc 2 - Track 4"],
    }


def test_other_sorts_keep_the_title_and_artist_alone(page):
    open_audio(page, "sort=album", library="albums")
    assert tile_lines(page)["Un One"] == ["Duo : Double", "Disc 1 - Track 1"]
    pick_sort(page, "name")
    page.wait(lambda d: tile_lines(page)["Un One"] == ["Duo"])
    assert tile_lines(page)["Stray"] == []


@pytest.mark.req("WEB-16", "REQ-16")
def test_a_queued_name_keeps_the_album_lines(page):
    def title_lines():
        return page.driver.execute_script(
            "const t = arguments[0].querySelector('.atitle .t');"
            "return Math.round(t.clientHeight / parseFloat(getComputedStyle(t).lineHeight));",
            tile(page, long))

    long = "A name far too long to fit on one line of a tile, however wide the tile may be"
    open_audio(page, "sort=album", library="albums")
    tile(page, "Un One").click()
    page.wait(lambda d: page.visible("#lightbox"))
    # The full window view says what it always does
    assert view_parts(page)["by"] == "Duo"
    page.el("#lbCaption .lbname").click()
    page.el("#lbCaption .lbnameedit").send_keys(long, Keys.ENTER)
    page.wait(lambda d: page.el("#lbMedia .lbtitle .t").text == long)
    key(page, Keys.ESCAPE)
    page.wait(lambda d: long in titles(page))
    assert tile_lines(page)[long] == ["Duo : Double", "Disc 1 - Track 1"]
    # The title has one line here, two in other sorts
    assert title_lines() == 1
    pick_sort(page, "name")
    page.wait(lambda d: tile_lines(page)[long] == ["Duo"])
    assert title_lines() == 2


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
