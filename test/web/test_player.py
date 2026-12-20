"""WebSIL in a real browser: the player and its playlists (WEB-37, WEB-38).

On the audio library of test_audio.py (see conftest.py, AUDIO_MANIFEST), in
Newest order: Zed (1 s, ogg), Alpha (5 s, flac, disc 1/2), Blue Song (2 s,
mp3, with art), then plasma.png. Tests taking `library` run twice: with the
player's own controls, and in native mode (`audio native`), where the
browser's replace Play, the track and the volume.
"""

import pytest
from selenium.webdriver.common.action_chains import ActionChains
from selenium.webdriver.common.by import By
from selenium.webdriver.common.keys import Keys

from test_audio import open_audio, tile, titles, view_parts
from test_selection import toast_says
from test_view import key

pytestmark = pytest.mark.req("WEB-37")


def player(page):
    """What the player shows, and its audio element's state.

    Args:
        page: The WebSIL fixture, opened.

    Returns:
        dict: open, title, src (the element's attribute, or None), paused,
        ended, time (seconds), volume (the element's), cur and dur (the
        times shown), next and pos (the playlist line, None when hidden),
        play (Play / Pause's tooltip), native (the element shows its own
        controls).
    """
    return page.driver.execute_script(
        "const $ = (id) => document.getElementById(id), a = $('pAudio'), list = !$('pNx').hidden;"
        "return {open: !$('player').hidden, title: $('pTitle').textContent,"
        " src: a.getAttribute('src'),"
        " paused: a.paused, ended: a.ended, time: a.currentTime, volume: a.volume,"
        " cur: $('pCur').textContent, dur: $('pDur').textContent,"
        " next: list ? $('pNxText').textContent : null, pos: list ? $('pPos').textContent : null,"
        " play: $('pPlay').title, native: a.controls};")


def hover(page, element):
    """Move the pointer over an element.

    Args:
        page: The WebSIL fixture.
        element: WebElement.

    Returns:
        None
    """
    ActionChains(page.driver).move_to_element(element).perform()


def press(page, title):
    """Click a tile's play button, hovering it first, as a user must.

    Args:
        page: The WebSIL fixture, opened.
        title: The tile's title, eg 'Alpha'.

    Returns:
        None
    """
    t = tile(page, title)
    hover(page, t)
    t.find_element(By.CSS_SELECTOR, ".playb").click()


def wait_playing(page, title, timeout=5):
    """Wait for the player to be playing a file, past its first moment.

    Args:
        page: The WebSIL fixture.
        title: The file's title.
        timeout: Seconds.

    Returns:
        dict: The player, as player() gives it.
    """
    def going(d):
        s = player(page)
        return s if s["title"] == title and not s["paused"] and s["time"] > 0 else False

    return page.wait(going, timeout)


def button_tip(page, title):
    """A tile's play button's tooltip: Play or Pause.

    Args:
        page: The WebSIL fixture, opened.
        title: The tile's title.

    Returns:
        str
    """
    return tile(page, title).find_element(By.CSS_SELECTOR, ".playb").get_attribute("title")


# --- WEB-35, WEB-36: play buttons -------------------------------------------

@pytest.mark.req("WEB-35")
def test_a_tile_button_plays_and_pauses_without_opening_the_view(page, library):
    open_audio(page, library=library)
    press(page, "Alpha")
    s = wait_playing(page, "Alpha")
    assert s["open"] and s["src"].endswith(".flac") and s["next"] is None
    assert s["native"] == (library == "audio native")
    assert not page.visible("#lightbox")
    assert "playing" in tile(page, "Alpha").get_attribute("class")
    assert button_tip(page, "Alpha") == "Pause"
    press(page, "Alpha")
    page.wait(lambda d: player(page)["paused"])
    assert button_tip(page, "Alpha") == "Play" and player(page)["open"]
    # The button keeps no focus, so a key can't press it again
    assert page.driver.execute_script("return document.activeElement === document.body")


@pytest.mark.req("WEB-35")
def test_the_button_shows_on_hover_and_on_the_file_held(page):
    def opacity(title):
        return page.driver.execute_script(
            "return getComputedStyle(arguments[0].querySelector('.playb')).opacity",
            tile(page, title))

    open_audio(page)
    can_hover = page.driver.execute_script("return matchMedia('(hover: hover)').matches")
    hidden = "0" if can_hover else "1"
    hover(page, page.el("#count"))
    assert opacity("Zed") == hidden
    hover(page, tile(page, "Zed"))
    assert opacity("Zed") == "1"
    press(page, "Alpha")
    wait_playing(page, "Alpha")
    hover(page, page.el("#count"))
    assert (opacity("Alpha"), opacity("Zed")) == ("1", hidden)
    # Outlined in the accent, not the selection's yellow
    assert page.driver.execute_script(
        "const t = arguments[0], probe = document.createElement('span');"
        "probe.style.color = 'var(--accent)'; document.body.append(probe);"
        "const accent = getComputedStyle(probe).color; probe.remove();"
        "return getComputedStyle(t).outlineStyle === 'solid'"
        " && getComputedStyle(t).outlineColor === accent;",
        tile(page, "Alpha"))


@pytest.mark.req("WEB-35", "WEB-31")
def test_in_selection_mode_the_button_plays_rather_than_selects(page):
    open_audio(page)
    page.el("#selectBtn").click()
    press(page, "Alpha")
    wait_playing(page, "Alpha")
    assert "sel" not in tile(page, "Alpha").get_attribute("class").split()


@pytest.mark.req("WEB-36")
def test_the_view_has_a_larger_play_button(page, library):
    open_audio(page, library=library)
    tile(page, "Alpha").click()
    page.wait(lambda d: page.visible("#lightbox"))
    big = page.el("#lbMedia .lbaudio .playb")
    assert big.size["width"] == 58 and big.get_attribute("title") == "Play"
    big.click()
    wait_playing(page, "Alpha")
    # It didn't step, and it shows Pause
    assert view_parts(page)["title"] == "Alpha"
    page.wait(lambda d: page.el("#lbMedia .playb").get_attribute("title") == "Pause")
    # The player floats over the view
    assert page.driver.execute_script(
        "const r = document.getElementById('player').getBoundingClientRect();"
        "return !!document.elementFromPoint(r.left + 30, r.top + 30).closest('#player')")
    page.el("#lbMedia .playb").click()
    page.wait(lambda d: player(page)["paused"])


# --- WEB-37: the player -----------------------------------------------------

def test_the_player_opens_bottom_right_and_stays_until_closed(page, library):
    open_audio(page, library=library)
    press(page, "Alpha")
    wait_playing(page, "Alpha")
    assert page.driver.execute_script(
        "const r = document.getElementById('player').getBoundingClientRect();"
        "return [Math.round(innerWidth - r.right), Math.round(innerHeight - r.bottom)]") == [18, 18]
    # Browsing: the full window view, stepping, a filter
    tile(page, "Zed").click()
    page.wait(lambda d: page.visible("#lightbox"))
    key(page, Keys.ARROW_RIGHT)
    key(page, Keys.ESCAPE)
    page.driver.execute_script("location.hash = 'type=audio'")
    page.wait_count("3 / 4")
    s = player(page)
    assert s["open"] and s["title"] == "Alpha" and not s["paused"]
    page.el("#pClose").click()
    page.wait(lambda d: not player(page)["open"])
    s = player(page)
    assert s["src"] is None and s["paused"]
    assert not page.all("#grid .tile.playing")


def test_the_player_floats_between_the_view_and_the_key_help(page):
    open_audio(page)
    z = page.driver.execute_script(
        "return ['lightbox', 'player', 'lbHelp', 'toast', 'tagMenu']"
        ".map((id) => Number(getComputedStyle(document.getElementById(id)).zIndex))")
    view, player_z, help_, toast, menu = z
    assert view < player_z < help_ and player_z < toast < menu


def test_a_single_file_ends_paused_at_its_total(page, library):
    open_audio(page, library=library)
    press(page, "Blue Song")
    assert wait_playing(page, "Blue Song")["dur"] == "0:02"
    page.wait(lambda d: player(page)["ended"], timeout=6)
    s = player(page)
    assert s["paused"] and s["open"] and s["cur"] == "0:02"


def test_to_the_end_and_back_to_the_start(page, library):
    open_audio(page, library=library)
    press(page, "Alpha")
    wait_playing(page, "Alpha")
    assert page.el("#pNext").get_attribute("title") == "To the end"
    assert page.el("#pPrev").get_attribute("title") == "Back to the start"
    page.el("#pNext").click()
    page.wait(lambda d: player(page)["paused"] and player(page)["cur"] == "0:05")
    page.el("#pPrev").click()
    page.wait(lambda d: player(page)["time"] == 0 and player(page)["cur"] == "0:00")
    assert player(page)["paused"]


def test_play_pause_and_the_track(page):
    open_audio(page)
    press(page, "Alpha")
    assert wait_playing(page, "Alpha")["play"] == "Pause"
    page.el("#pPlay").click()
    # The tooltip follows the pause event, a moment after paused is set
    page.wait(lambda d: player(page)["paused"] and player(page)["play"] == "Play")
    # Three quarters along the track: offsets are from its centre
    track = page.el("#pTrack")
    ActionChains(page.driver).move_to_element_with_offset(
        track, track.size["width"] // 4, 0).click().perform()
    page.wait(lambda d: 3.4 < player(page)["time"] < 4.1 and player(page)["cur"] == "0:03")
    page.el("#pPlay").click()
    wait_playing(page, "Alpha")


def test_the_volume_follows_loudness_and_starts_full(page):
    open_audio(page)
    press(page, "Alpha")
    wait_playing(page, "Alpha")
    assert player(page)["volume"] == 1
    hover(page, page.el("#pVolBtn"))
    page.wait(lambda d: page.visible("#pVolPop"))
    assert page.el("#pVolPct").text == "100"
    # A quarter of the way up the slider: offsets are from its centre
    slider = page.el("#pVTrack")
    ActionChains(page.driver).move_to_element_with_offset(
        slider, 0, slider.size["height"] // 4).click().perform()
    page.wait(lambda d: abs(player(page)["volume"] - 0.0625) < 0.02)
    assert 23 <= int(page.el("#pVolPct").text) <= 27
    assert page.el("#pVolUse").get_attribute("href") == "#i-vol1"
    # It closes a moment after the pointer leaves
    hover(page, page.el("#count"))
    page.wait(lambda d: not page.visible("#pVolPop"))


def test_the_info_shows_only_what_the_file_has(page):
    def info():
        return page.driver.execute_script(
            "return [...document.querySelectorAll('#pInfo > div')]"
            ".map((d) => [d.textContent, d.className])")

    open_audio(page)
    press(page, "Alpha")
    wait_playing(page, "Alpha")
    hover(page, page.el("#pInfoBtn"))
    page.wait(lambda d: page.visible("#pInfo"))
    lines = info()
    assert lines[:4] == [["Alpha", "t"], ["The Band", ""], ["First Album", ""],
                         ["Disc 1 - Track 1", "ind"]]
    assert lines[4][0].endswith(" · 0:05 · flac") and len(lines) == 5
    hover(page, page.el("#pTitle"))
    page.wait(lambda d: not page.visible("#pInfo"))
    # Pinned by a click, until its own ✕
    page.el("#pInfoBtn").click()
    hover(page, page.el("#pTitle"))
    assert page.visible("#pInfo") and page.el("#pInfoBtn").get_attribute("aria-pressed") == "true"
    page.el("#pInfo .pin-x").click()
    page.wait(lambda d: not page.visible("#pInfo"))
    assert page.el("#pInfoBtn").get_attribute("aria-pressed") == "false"
    # No disc tag: the track alone. No album or track: neither line
    press(page, "Blue Song")
    wait_playing(page, "Blue Song")
    page.el("#pInfoBtn").click()
    assert [t for t, _ in info()][:4] == ["Blue Song", "The Band · 1999", "First Album", "Track 2"]
    press(page, "Zed")
    page.wait(lambda d: [t for t, _ in info()][:2] == ["Zed", "Solo"])
    assert len(info()) == 3 and info()[2][0].endswith(" · 0:01 · ogg")


def test_jump_shows_the_players_file_in_the_full_window_view(page):
    open_audio(page)
    press(page, "Alpha")
    wait_playing(page, "Alpha")
    jump = page.el("#pJump")
    assert jump.get_attribute("title") == "Jump to fullscreen view for this file"
    # Between the info and close buttons
    assert page.driver.execute_script(
        "return [...document.querySelectorAll('.p-hd > button')].map((b) => b.id)") == \
        ["pInfoBtn", "pJump", "pClose"]
    jump.click()
    page.wait(lambda d: page.visible("#lightbox"))
    assert view_parts(page)["title"] == "Alpha"
    # From another file: the slideshow's, on plasma.png, which it stops
    page.driver.execute_script("document.getElementById('slideBtn').click()")
    page.wait(lambda d: page.all("#lbCaption .slide"))
    page.el("#pJump").click()
    page.wait(lambda d: view_parts(page)["title"] == "Alpha")
    assert not page.all("#lbCaption .slide")
    assert player(page)["title"] == "Alpha"


def test_jump_says_so_when_the_view_doesnt_hold_the_file(page):
    open_audio(page)
    press(page, "Alpha")
    wait_playing(page, "Alpha")
    page.driver.execute_script("location.hash = 'type=png'")
    page.wait_count("1 / 4")
    page.el("#pJump").click()
    assert "Alpha isn't in the current view" in toast_says(page, "change the filters")
    assert not page.visible("#lightbox")


@pytest.mark.req("WEB-37", "REQ-16")
def test_a_queued_name_retitles_the_player(page):
    open_audio(page)
    press(page, "Alpha")
    wait_playing(page, "Alpha")
    tile(page, "Alpha").click()
    page.wait(lambda d: page.visible("#lightbox"))
    page.el("#lbCaption .lbname").click()
    page.el("#lbCaption .lbnameedit").send_keys("Alpha Prime", Keys.ENTER)
    page.wait(lambda d: player(page)["title"] == "Alpha Prime")


def test_the_player_is_dragged_and_keeps_to_its_corner(page):
    def edges():
        return page.driver.execute_script(
            "const r = document.getElementById('player').getBoundingClientRect();"
            "return [r.left, r.top, innerWidth - r.right, innerHeight - r.bottom].map(Math.round)")

    def drag(dx, dy):
        ActionChains(page.driver).click_and_hold(page.el("#pTitle")) \
            .move_by_offset(dx, dy).release().perform()

    open_audio(page)
    press(page, "Alpha")
    wait_playing(page, "Alpha")
    drag(-600, -500)
    left, top, _, _ = edges()
    assert left < 400 and top < 400
    try:
        # Dropped top left, it keeps its distances from the top left
        page.driver.set_window_size(1100, 800)
        page.wait(lambda d: edges()[:2] == [left, top])
        drag(500, 400)
        right, bottom = edges()[2:]
        page.driver.set_window_size(1280, 900)
        page.wait(lambda d: edges()[2:] == [right, bottom])
    finally:
        page.driver.set_window_size(1280, 900)
    # Closed, it opens at the bottom right again
    page.el("#pClose").click()
    press(page, "Zed")
    page.wait(lambda d: edges()[2:] == [18, 18])


def test_one_file_plays_at_a_time(page):
    open_audio(page)
    press(page, "Alpha")
    wait_playing(page, "Alpha")
    page.driver.execute_script(
        "const a = new Audio(document.getElementById('pAudio').src);"
        "a.id = 'other'; document.body.append(a); a.play();")
    page.wait(lambda d: player(page)["paused"])
    # and back: the player stops the other
    press(page, "Alpha")
    page.wait(lambda d: d.execute_script("return document.getElementById('other').paused"))


@pytest.mark.req("WEB-37", "WEB-38")
def test_a_file_that_fails_says_so_and_a_playlist_goes_on(page):
    open_audio(page, library="audio missing")
    page.el("#playBtn").click()
    toast_says(page, "Can't play Zed: missing, or not supported by this browser")
    page.wait(lambda d: player(page)["pos"] == "2 / 3")
    wait_playing(page, "Alpha")
    # On its own, it stays paused
    page.el("#pClose").click()
    press(page, "Zed")
    page.wait(lambda d: player(page)["title"] == "Zed")
    page.wait(lambda d: d.execute_script("return !!document.getElementById('pAudio').error"))
    s = player(page)
    assert s["paused"] and s["next"] is None and s["play"] == "Play"


def test_media_session_has_the_title_and_no_art(page):
    def session():
        return page.driver.execute_script(
            "const m = navigator.mediaSession.metadata;"
            "return m && [m.title, m.artist, m.album, m.artwork.length,"
            " navigator.mediaSession.playbackState]")

    open_audio(page)
    press(page, "Blue Song")
    wait_playing(page, "Blue Song")
    assert session() == ["Blue Song", "The Band", "First Album", 0, "playing"]
    page.el("#pClose").click()
    assert session() is None


def test_native_mode_swaps_in_the_browsers_controls(page, library):
    open_audio(page, library=library)
    press(page, "Alpha")
    wait_playing(page, "Alpha")
    shown = page.driver.execute_script(
        "return ['pPlay', 'pTrack', 'pVolBtn', 'pAudio', 'pPrev', 'pNext', 'pInfoBtn', 'pJump',"
        " 'pClose', 'pTitle']"
        ".map((id) => document.getElementById(id).getClientRects().length > 0)")
    native = library == "audio native"
    assert shown == [not native] * 3 + [native] + [True] * 6


# --- WEB-38: playlists ------------------------------------------------------

@pytest.mark.req("WEB-38", "WEB-03")
def test_the_play_audio_button_plays_the_audio_shown_and_wraps(page, library):
    open_audio(page, library=library)
    b = page.el("#playBtn")
    assert b.is_enabled()
    assert b.get_attribute("data-tip") == "Play 3 audio files in the current view"
    b.click()
    s = wait_playing(page, "Zed")
    assert (s["next"], s["pos"]) == ("Next: Alpha", "1 / 3")
    # The next starts when one ends: Zed is a second long
    page.wait(lambda d: player(page)["pos"] == "2 / 3", timeout=6)
    wait_playing(page, "Alpha")
    assert page.el("#pPrev").get_attribute("title") == \
        "Back to the start; within 3 s, the previous file"
    assert page.el("#pNext").get_attribute("title") == "Next file"
    page.el("#pNext").click()
    page.wait(lambda d: player(page)["pos"] == "3 / 3")
    assert player(page)["next"] == "Next: Zed"
    page.el("#pNext").click()
    page.wait(lambda d: player(page)["pos"] == "1 / 3")
    # Within 3 seconds of the first, |<< goes to the last
    page.el("#pPrev").click()
    page.wait(lambda d: player(page)["pos"] == "3 / 3")
    page.el("#pPrev").click()
    page.wait(lambda d: player(page)["pos"] == "2 / 3")
    # Past 3 seconds, back to the start of the same file
    page.driver.execute_script(
        "const a = document.getElementById('pAudio'); a.pause(); a.currentTime = 4;")
    page.wait(lambda d: player(page)["time"] >= 4)
    page.el("#pPrev").click()
    page.wait(lambda d: player(page)["time"] == 0)
    assert player(page)["pos"] == "2 / 3"


@pytest.mark.req("WEB-38", "WEB-03")
def test_with_no_audio_shown_the_button_is_disabled(page):
    open_audio(page, "type=png")
    b = page.el("#playBtn")
    assert not b.is_enabled()
    assert b.get_attribute("data-tip") == "No audio files in the current view"


@pytest.mark.req("WEB-38", "WEB-03")
def test_the_buttons_tooltip_is_drawn_over_the_tiles(page):
    # Enough tiles to reach under the button; with no audio, it is
    # disabled, and its tooltip shows all the same
    page.open(library="busy")
    page.wait(lambda d: len(page.all("#grid .tile")) > 20)
    hover(page, page.el("#playBtn"))
    # The tooltip lets the pointer through; for the hit test, it mustn't
    got = page.driver.execute_script(
        "const s = document.createElement('style');"
        "s.textContent = '#playBtn::after { pointer-events: auto !important; }';"
        " document.head.append(s);"
        "const b = document.getElementById('playBtn'), r = b.getBoundingClientRect(),"
        " x = r.left + r.width / 2, y = r.bottom + 20;"
        "return [getComputedStyle(b, '::after').content,"
        " document.elementsFromPoint(x, y).some((e) => e.closest('.tile')),"
        " document.elementFromPoint(x, y) === b];")
    assert got == ['"No audio files in the current view"', True, True]


@pytest.mark.req("WEB-38")
def test_a_file_of_the_playlist_jumps_and_one_outside_replaces_it(page, library):
    open_audio(page, "type=mp3", library=library)
    page.el("#playBtn").click()
    wait_playing(page, "Blue Song")
    assert player(page)["pos"] == "1 / 1"
    # A playlist of one file plays it again
    page.el("#pNext").click()
    page.wait(lambda d: player(page)["pos"] == "1 / 1" and player(page)["time"] < 1)
    wait_playing(page, "Blue Song")
    # Fixed when made: the filters changing don't change it
    page.driver.execute_script("location.hash = ''")
    page.wait_count("4")
    assert player(page)["pos"] == "1 / 1"
    # A file not in it plays on its own
    press(page, "Alpha")
    wait_playing(page, "Alpha")
    assert player(page)["next"] is None
    # Pressing the button again: what is shown now, from its first file;
    # a file of it jumps there, and the playlist stays
    page.el("#playBtn").click()
    wait_playing(page, "Zed")
    press(page, "Blue Song")
    wait_playing(page, "Blue Song")
    assert (player(page)["pos"], player(page)["next"]) == ("3 / 3", "Next: Zed")
    press(page, "Blue Song")
    page.wait(lambda d: player(page)["paused"] or player(page)["ended"])
    assert player(page)["pos"] == "3 / 3"


@pytest.mark.req("WEB-38", "WEB-18")
def test_by_tag_plays_each_file_once_at_its_first_place(page):
    # Under Animal/Dog with plasma.png first, then under each of its own
    # tags, as are the others
    open_audio(page, "layout=tags", library="audio twice")
    shown = titles(page)
    assert shown[:3] == ["Zed", "", "Zed"] and shown.count("Alpha") > 1
    assert page.el("#playBtn").get_attribute("data-tip") == "Play 3 audio files in the current view"
    page.el("#playBtn").click()
    s = wait_playing(page, "Zed")
    assert (s["pos"], s["next"]) == ("1 / 3", "Next: Alpha")
    # Each of its tiles shows it held
    assert len(page.all("#grid .tile.playing")) == shown.count("Zed")
