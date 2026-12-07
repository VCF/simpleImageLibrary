"""WebSIL in a real browser: videos, in the grid and the full window view.

The video library (see conftest.py) holds, in this order:
  Short  clip.webm  64 x 48, 1 s, VP9  Clip        named 'Short  clip'
  plasma.png        320 x 240          Animal/Dog
The clip comes first, so a click that wrongly moved forward would show.
"""

import pytest
from selenium.webdriver.common.action_chains import ActionChains

from test_selection import toast_says
from test_view import caption, key, shown_hash

pytestmark = pytest.mark.req("WEB-03", "WEB-04")


def open_video(page):
    """Open the video library's page, and wait for its tiles.

    Args:
        page: The WebSIL fixture.

    Returns:
        WebSIL: The page.
    """
    page.open(library="video")
    page.wait(lambda d: len(page.all("#grid .tile")) == 2)
    return page


def lightbox_video(page):
    """Open the full window view on the clip, once it is playing.

    Args:
        page: The WebSIL fixture, on the video library.

    Returns:
        str: The clip's hash.
    """
    page.el("#grid .tile video").click()
    page.wait(lambda d: d.execute_script(
        "const v = document.querySelector('#lbMedia video');"
        "return !!v && !v.paused && v.currentTime > 0;"))
    return shown_hash(page)


def test_a_video_tile_shows_its_first_frame_labelled_with_its_type(page):
    open_video(page)
    tile = page.driver.execute_script(
        "const t = document.querySelector('#grid .tile'), v = t.querySelector('video');"
        "return {img: !!t.querySelector('img'), src: v.getAttribute('src'),"
        " preload: v.preload, muted: v.muted, autoplay: v.autoplay,"
        " kind: t.querySelector('.kind').textContent};")
    assert tile["src"].endswith(".webm#t=0.1")
    assert tile == dict(tile, img=False, preload="metadata", muted=True,
                        autoplay=False, kind="▶ webm")
    # The browser decodes the stored clip, at least to a frame to show.
    # (Chromium leaves currentTime at 0 until it plays, #t=0.1 or not)
    page.wait(lambda d: d.execute_script(
        "const v = document.querySelector('#grid .tile video');"
        "return v.readyState >= 2 && v.videoWidth === 64;"))


def test_a_video_plays_muted_and_looping_with_its_controls(page):
    open_video(page)
    lightbox_video(page)
    media = page.driver.execute_script(
        "const v = document.querySelector('#lbMedia video');"
        "return {controls: v.controls, loop: v.loop, muted: v.muted,"
        " img: !!document.querySelector('#lbMedia img')};")
    assert media == {"controls": True, "loop": True, "muted": True, "img": False}


@pytest.mark.req("WEB-05")
def test_the_extended_info_line_gives_a_video_s_size_once_known(page):
    open_video(page)
    lightbox_video(page)
    key(page, "i")
    page.wait(lambda d: "64x48 px" in caption(page))
    assert "webm" in caption(page)


def test_clicking_a_video_works_it_and_does_not_move(page):
    open_video(page)
    clip = lightbox_video(page)
    # Right of centre, where a click on an image goes forward
    ActionChains(page.driver).move_to_element_with_offset(
        page.el("#lbMedia video"), 10, 0).click().perform()
    assert shown_hash(page) == clip
    key(page, "")  # Right arrow: the keys still move on
    page.wait(lambda d: shown_hash(page) != clip)


@pytest.mark.req("WEB-06")
def test_zoom_on_a_video_says_it_is_for_images_only(page):
    open_video(page)
    lightbox_video(page)
    key(page, "+")
    assert "Zoom: Fit edge (images only)" in toast_says(page, "Zoom:")
    # Left for CSS to fit: not sized or placed as a zoomed image is
    assert page.driver.execute_script(
        "const b = document.getElementById('lbMedia');"
        "return [b.querySelector('video').style.width, b.classList.contains('pan')];") \
        == ["", False]
