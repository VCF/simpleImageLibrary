"""WebSIL in a real browser: the player's keys (WEB-39), and the slideshow's
and the view's keys that moved for them (WEB-04, WEB-07).

On the audio library of test_audio.py (see conftest.py, AUDIO_MANIFEST), in
Newest order: Zed (1 s, ogg), Alpha (5 s, flac), Blue Song (2 s, mp3), then
plasma.png, whose tile has no title.
"""

import pytest
from selenium.webdriver.common.by import By
from selenium.webdriver.common.keys import Keys

from test_audio import open_audio, tile
from test_player import player, press, wait_playing
from test_selection import modifier_click, toast_says
from test_settings import drawer
from test_view import caption, key

pytestmark = pytest.mark.req("WEB-39")

# Every player key that types a character, and those that don't
TYPED = " mMsS,<.>[]"
MOVES = [Keys.SHIFT + Keys.ARROW_LEFT, Keys.SHIFT + Keys.ARROW_RIGHT,
         Keys.ARROW_UP, Keys.ARROW_DOWN]


def sound(page):
    """The player's audio element, and what the page's keys could change.

    Args:
        page: The WebSIL fixture, with the player open.

    Returns:
        dict: src, paused, muted, volume, seeks (the page's moves of
        currentTime since watch_seeks), slider (the volume slider shows)
        and slideshow (the info line shows it running).
    """
    return page.driver.execute_script(
        "const a = document.getElementById('pAudio');"
        "return {src: a.getAttribute('src'), paused: a.paused, muted: a.muted, volume: a.volume,"
        " seeks: window.seeks, slider: !document.getElementById('pVolPop').hidden,"
        " slideshow: !!document.querySelector('#lbCaption .slide')};")


def watch_seeks(page):
    """Loop the file playing, so it can't end during a test, and count the
    page's own moves of its currentTime (a loop isn't one).

    Args:
        page: The WebSIL fixture, with the player open.

    Returns:
        None
    """
    page.driver.execute_script(
        "const a = document.getElementById('pAudio');"
        "const p = Object.getOwnPropertyDescriptor(HTMLMediaElement.prototype, 'currentTime');"
        "a.loop = true; window.seeks = 0;"
        "Object.defineProperty(a, 'currentTime', {configurable: true,"
        " get() { return p.get.call(this); },"
        " set(v) { window.seeks++; p.set.call(this, v); }});")


def type_in(page, box, expected):
    """Type every player key into a box, and check the box took them all.

    Args:
        page: The WebSIL fixture, with music playing.
        box: WebElement, focused.
        expected: The box's text after typing TYPED, eg without what a name
            may not hold.

    Returns:
        None
    """
    before = sound(page)
    assert not before["paused"]
    box.send_keys(TYPED)
    for k in MOVES:
        box.send_keys(k)
    assert box.get_attribute("value") == expected
    assert sound(page) == before


def wait_view(page):
    """Wait for the full window view to open.

    Args:
        page: The WebSIL fixture.

    Returns:
        None
    """
    page.wait(lambda d: page.visible("#lightbox"))


def play_alpha(page, settings="", library="audio"):
    """Open the audio library and play Alpha on its own, past its start.

    Args:
        page: The WebSIL fixture.
        settings: Address fragment, as open_audio takes it.
        library: As open_audio takes it.

    Returns:
        None
    """
    open_audio(page, settings, library)
    press(page, "Alpha")
    wait_playing(page, "Alpha")


@pytest.mark.req("WEB-39", "WEB-04")
def test_typing_comes_first_in_every_box(page):
    open_audio(page)
    # A playlist, so [ and ] would move it
    page.el("#playBtn").click()
    wait_playing(page, "Zed")
    press(page, "Alpha")
    wait_playing(page, "Alpha")
    watch_seeks(page)
    names = "".join(c for c in TYPED if c not in "<>[]")

    # The full window view: the info line's name, then the menu's boxes
    tile(page, "").click()
    wait_view(page)
    key(page, "i")
    page.el("#lbCaption .lbname").click()
    box = page.el("#lbCaption .lbnameedit")
    box.clear()
    type_in(page, box, names)
    box.send_keys(Keys.ESCAPE)
    page.wait(lambda d: not page.all("#lbCaption .lbnameedit"))
    key(page, "/")
    page.wait(lambda d: page.visible("#tagMenu"))
    type_in(page, page.el("#tmInput"), TYPED)
    page.el("#tmInput").send_keys(Keys.ESCAPE)
    page.wait(lambda d: not page.visible("#tagMenu"))
    key(page, "'")
    page.wait(lambda d: page.visible("#tagMenu"))
    page.el("#tmName").clear()
    type_in(page, page.el("#tmName"), names)
    page.el("#tmName").send_keys(Keys.ESCAPE)
    page.wait(lambda d: not page.visible("#tagMenu"))
    key(page, Keys.ESCAPE)
    page.wait(lambda d: not page.visible("#lightbox"))

    # The grid: the filter box, then the selection bar's tag box
    page.el("#filterInput").click()
    type_in(page, page.el("#filterInput"), TYPED)
    page.el("#filterInput").clear()
    page.el("#filterInput").send_keys(Keys.ESCAPE)
    modifier_click(page, tile(page, ""), Keys.CONTROL)
    page.el("#tagInput").click()
    type_in(page, page.el("#tagInput"), TYPED)
    # Still the player's, once out of the boxes
    page.el("#tagInput").send_keys(Keys.ESCAPE)
    page.driver.execute_script("document.activeElement.blur()")
    key(page, " ")
    page.wait(lambda d: sound(page)["paused"])


def test_keys_while_an_input_method_composes_go_to_it(page):
    play_alpha(page)
    before = sound(page)
    page.driver.execute_script(
        "for (const key of [' ', 'm', ']', 's'])"
        " document.body.dispatchEvent("
        "new KeyboardEvent('keydown', {key, isComposing: true, bubbles: true}))")
    assert sound(page) == before and not page.visible("#lightbox")


def test_space_plays_and_pauses_the_player_in_the_grid_and_the_view(page, library):
    play_alpha(page, library=library)
    key(page, " ")
    page.wait(lambda d: player(page)["paused"])
    key(page, " ")
    wait_playing(page, "Alpha")
    # On an image too: the player's, not the slideshow's
    tile(page, "").click()
    wait_view(page)
    key(page, " ")
    page.wait(lambda d: player(page)["paused"])
    assert not sound(page)["slideshow"]
    key(page, " ")
    wait_playing(page, "Alpha")


def test_space_with_the_player_closed(page):
    open_audio(page)
    # The view on an audio file: plays it on its own
    tile(page, "Alpha").click()
    wait_view(page)
    key(page, " ")
    s = wait_playing(page, "Alpha")
    assert s["next"] is None and not sound(page)["slideshow"]
    page.el("#pClose").click()
    page.wait(lambda d: not player(page)["open"])
    # On an image: the slideshow
    key(page, Keys.END)
    key(page, " ")
    toast_says(page, "Slideshow: every 5s")
    assert sound(page)["slideshow"] and not player(page)["open"]


@pytest.mark.req("WEB-39", "WEB-07")
def test_space_in_the_grid_does_nothing_and_doesnt_scroll(page):
    # By Tag, for a section header to click, as a user clicks in the grid
    page.open("layout=tags", library="busy")
    page.wait(lambda d: len(page.all("#grid .tile")) > 0)
    page.el("#grid > .section").click()

    def top():
        return page.driver.execute_script("return document.querySelector('main').scrollTop")

    key(page, " ")
    assert top() == 0 and not page.visible("#lightbox")
    # Whereas a key the page leaves alone scrolls the grid
    key(page, Keys.PAGE_DOWN)
    page.wait(lambda d: top() > 0)


@pytest.mark.req("WEB-39", "WEB-07")
@pytest.mark.parametrize("s", ["s", "S"])
def test_s_is_the_slideshow_button_in_the_grid_and_runs_beside_music(page, s):
    play_alpha(page)
    key(page, s)
    wait_view(page)
    toast_says(page, "Slideshow: every 5s")
    assert "▶ every 5s" in caption(page)
    # The slideshow starts on the first image, not on audio
    assert page.el("#lbMedia img")
    key(page, s)
    toast_says(page, "Slideshow paused")
    key(page, s)
    page.wait(lambda d: sound(page)["slideshow"])
    assert not player(page)["paused"]


@pytest.mark.req("WEB-39", "WEB-04", "WEB-37")
def test_up_and_down_set_the_volume_while_the_player_is_open(page):
    play_alpha(page)
    # In the grid too
    key(page, Keys.ARROW_DOWN)
    page.wait(lambda d: sound(page)["slider"] and page.el("#pVolPct").text == "95")
    key(page, Keys.ARROW_UP)
    page.wait(lambda d: player(page)["volume"] == 1)
    tile(page, "").click()
    wait_view(page)
    shown = page.el("#lbMedia img").get_attribute("src")
    key(page, Keys.ARROW_DOWN)
    # Waits on the display: under load the slider may show before the key lands
    page.wait(lambda d: sound(page)["slider"] and page.el("#pVolPct").text == "95")
    assert player(page)["volume"] == pytest.approx(0.95 ** 2)
    key(page, Keys.ARROW_DOWN, Keys.ARROW_DOWN, Keys.ARROW_UP)
    page.wait(lambda d: page.el("#pVolPct").text == "90")
    for _ in range(25):
        key(page, Keys.ARROW_UP)
    assert player(page)["volume"] == 1
    # The image didn't change, and the slider closes in a moment
    assert page.el("#lbMedia img").get_attribute("src") == shown
    page.wait(lambda d: not sound(page)["slider"], timeout=3)
    # With the player closed, Up and Down step again
    page.el("#pClose").click()
    key(page, Keys.ARROW_UP)
    page.wait(lambda d: page.all("#lbMedia .lbaudio"))


@pytest.mark.req("WEB-39", "WEB-13")
def test_the_calendars_arrows_leave_the_volume_alone(page):
    play_alpha(page)
    drawer(page)
    page.el("#calFrom").click()
    page.el("#calendar [data-day][tabindex='0']").send_keys(Keys.ARROW_DOWN, Keys.ARROW_UP)
    assert page.driver.switch_to.active_element.get_attribute("data-day")
    assert player(page)["volume"] == 1 and not sound(page)["slider"]


def test_m_mutes_and_restores_the_level(page, library):
    play_alpha(page, library=library)
    tile(page, "").click()
    wait_view(page)
    key(page, Keys.ARROW_DOWN, Keys.ARROW_DOWN)
    level = player(page)["volume"]
    key(page, "m")
    page.wait(lambda d: sound(page)["muted"])
    if library == "audio":
        assert page.el("#pVolPct").get_attribute("textContent") == "0"
        assert page.el("#pVolUse").get_attribute("href") == "#i-vol0"
    key(page, Keys.ESCAPE, "M")
    page.wait(lambda d: not sound(page)["muted"])
    assert player(page)["volume"] == level
    # Setting the volume while muted unmutes, from the level set
    key(page, "m")
    page.wait(lambda d: sound(page)["muted"])
    page.driver.execute_script(
        "document.getElementById('pVolBtn').dispatchEvent("
        "new WheelEvent('wheel', {deltaY: -1, bubbles: true, cancelable: true}))")
    page.wait(lambda d: not sound(page)["muted"])
    assert player(page)["volume"] == pytest.approx(0.05 ** 2)


@pytest.mark.req("WEB-39", "WEB-04")
def test_shift_left_and_right_seek_within_the_file(page):
    # Seeking 2 seconds a key in this copy, as the clip is 5 seconds long
    play_alpha(page, library="audio seek")
    page.el("#pPlay").click()
    page.wait(lambda d: player(page)["paused"])
    page.driver.execute_script("document.getElementById('pAudio').currentTime = 0")
    page.wait(lambda d: player(page)["time"] == 0)
    times = []
    for k in [Keys.ARROW_RIGHT] * 3 + [Keys.ARROW_LEFT] * 3:
        key(page, Keys.SHIFT + k)
        page.wait(lambda d: not page.driver.execute_script(
            "return document.getElementById('pAudio').seeking"))
        times.append(round(player(page)["time"], 1))
    assert times == [2, 4, 5, 3, 1, 0]
    # In the view as in the grid; unshifted, the view still steps
    tile(page, "Zed").click()
    wait_view(page)
    key(page, Keys.SHIFT + Keys.ARROW_RIGHT)
    page.wait(lambda d: player(page)["time"] == pytest.approx(2))
    key(page, Keys.ARROW_RIGHT)
    page.wait(lambda d: "Alpha" in page.el("#lbMedia .lbtitle").text)
    assert player(page)["time"] == pytest.approx(2)


@pytest.mark.req("WEB-39", "WEB-38")
def test_brackets_move_through_a_playlist_and_wrap(page):
    open_audio(page)
    page.el("#playBtn").click()
    wait_playing(page, "Zed")
    watch_seeks(page)
    src = player(page)["src"]
    titles = []
    for k in "]][[[":
        key(page, k)
        s = player(page)
        assert s["src"] != src
        src = s["src"]
        titles.append(s["title"])
    assert titles == ["Alpha", "Blue Song", "Alpha", "Zed", "Blue Song"]
    assert sound(page)["seeks"] == 0
    # A single file: nothing
    page.el("#pClose").click()
    press(page, "Alpha")
    wait_playing(page, "Alpha")
    key(page, "]", "[")
    s = player(page)
    assert s["title"] == "Alpha" and not s["paused"]


def test_no_player_key_acts_with_the_player_closed(page):
    open_audio(page)
    key(page, "m", "]", Keys.SHIFT + Keys.ARROW_RIGHT)
    s = player(page)
    assert not s["open"] and s["src"] is None
    assert not page.visible("#lightbox")


@pytest.mark.req("WEB-39", "WEB-04", "WEB-52", "WEB-53")
def test_the_key_help_lists_the_player_keys(page):
    open_audio(page)
    key(page, "?")
    page.wait(lambda d: page.visible("#filterHelp"))
    help_ = page.el("#filterHelp").text
    assert "Play / pause the player" in help_ and "Seek the player" in help_
    key(page, "?")
    page.wait(lambda d: not page.visible("#filterHelp"))
    tile(page, "").click()
    wait_view(page)
    key(page, "h")
    help_ = page.el("#lbHelp").text
    for text in ("While the player is open", "Volume up / down", "Mute", "Seek back",
                 "Previous / next file", "Slideshow faster / slower", "Pinned tags",
                 "With the image menu open, PgUp and PgDn", "pin or unpin it",
                 "all the tags below it", "Drag the menu"):
        assert text in help_
    assert page.el("#lbHelp").find_elements(By.XPATH, ".//th[text()='↑ ↓']")


@pytest.mark.req("WEB-04")
def test_the_key_help_scrolls_in_a_short_window(page):
    page.open()
    page.driver.set_window_size(1000, 600)
    try:
        page.all("#grid .tile")[0].click()
        wait_view(page)
        key(page, "h")
        bottom, height, top = page.driver.execute_script(
            "const e = document.querySelector('#lbHelp');"
            "e.scrollTop = e.scrollHeight;"
            "return [e.getBoundingClientRect().bottom, innerHeight, e.scrollTop]")
        assert bottom <= height
        assert top > 0
    finally:
        page.driver.set_window_size(1280, 900)
