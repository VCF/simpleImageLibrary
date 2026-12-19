"""WebSIL in a real browser: the full window view's zoom, pan, slideshow
and reset.

The library (see conftest.py) holds three images, shown in this order:
  animated.gif     120 x 120  Meme
  plasma.png       320 x 240  Animal/Dog
  transparent.png  200 x 150  Animal/Cat, Meme
The browser window is 1280 x 900 at one screen pixel per page pixel, so
plasma.png fits the window at 3.75 times and fills its width at 4 times,
cropping top and bottom.
"""

import pytest
from selenium.webdriver.common.action_chains import ActionChains
from selenium.webdriver.common.keys import Keys

from test_selection import opened, toast_says
from test_websil import image_hash


def open_on(page, tag):
    """Open the full window view on the image having a tag, once it is placed.

    Args:
        page: The WebSIL fixture.
        tag: eg 'Animal/Dog' for plasma.png.

    Returns:
        str: The image's hash.
    """
    opened(page)
    h = image_hash(page, tag)
    page.el(f"#grid .tile img[src*='{h}']").click()
    wait_placed(page, h)
    return h


def wait_placed(page, h):
    """Wait for the view to show and place an image.

    Args:
        page: The WebSIL fixture, in the full window view.
        h: The image's hash.

    Returns:
        None
    """
    page.wait(lambda d: d.execute_script(
        "const i = document.querySelector('#lbMedia img');"
        "return !!i && i.src.includes(arguments[0]) && i.classList.contains('placed');", h))


def placed(page):
    """Where the view has put its image, and the room it has.

    Args:
        page: The WebSIL fixture, in the full window view.

    Returns:
        dict: left, top, width and height of the image, and room_w and
        room_h of the area it is shown in, in page pixels.
    """
    return page.driver.execute_script(
        "const i = document.querySelector('#lbMedia img'), b = i.parentElement;"
        "return {left: parseInt(i.style.left), top: parseInt(i.style.top),"
        " width: parseInt(i.style.width), height: parseInt(i.style.height),"
        " room_w: b.clientWidth, room_h: b.clientHeight};")


def key(page, *keys):
    """Press keys in the full window view.

    Args:
        page: The WebSIL fixture.
        keys: Keys to send, in turn.

    Returns:
        None
    """
    for k in keys:
        page.el("body").send_keys(k)


def caption(page):
    """The info line's parts' text.

    Args:
        page: The WebSIL fixture, in the full window view.

    Returns:
        list[str]
    """
    return page.driver.execute_script(
        "return [...document.querySelectorAll('#lbCaption > span')].map((s) => s.textContent)")


def shown_hash(page):
    """The hash of the image the view shows.

    Args:
        page: The WebSIL fixture, in the full window view.

    Returns:
        str
    """
    return page.driver.execute_script("return document.getElementById('lbMedia').dataset.hash")


def wheel(page, dy, dx=0, shift=False):
    """Turn the mouse wheel over the view.

    Args:
        page: The WebSIL fixture, in the full window view.
        dy: Pixels down.
        dx: Pixels right.
        shift: Whether Shift is held.

    Returns:
        None
    """
    page.driver.execute_script(
        "document.getElementById('lbMedia').dispatchEvent(new WheelEvent('wheel',"
        " {deltaX: arguments[1], deltaY: arguments[0], shiftKey: arguments[2],"
        "  bubbles: true, cancelable: true}))", dy, dx, shift)


# --- WEB-06 zoom and pan -------------------------------------------------

def zoom_sizes(room_w, room_h, w, h):
    """The image size each zoom level gives, Fit all first.

    Args:
        room_w: Width the image is shown in.
        room_h: Height the image is shown in.
        w: Image width.
        h: Image height.

    Returns:
        list[tuple[int, int]]: (width, height) for Fit all, Fit edge, 1:1.
    """
    fit, edge = min(room_w / w, room_h / h), max(room_w / w, room_h / h)
    return [(round(w * fit), round(h * fit)), (round(w * edge), round(h * edge)), (w, h)]


@pytest.mark.req("WEB-06")
@pytest.mark.parametrize("forward, back", [("+", "-"), ("=", "_")])
def test_zoom_steps_through_three_levels_and_wraps(page, forward, back):
    open_on(page, "Animal/Dog")
    p = placed(page)
    sizes = zoom_sizes(p["room_w"], p["room_h"], 320, 240)
    names = ["Fit all", "Fit edge", "1:1"]
    assert (p["width"], p["height"]) == sizes[0]
    for i in (1, 2, 0):
        key(page, forward)
        p = placed(page)
        assert (p["width"], p["height"]) == sizes[i]
        toast_says(page, f"Zoom: {names[i]}")
    key(page, back)
    assert (placed(page)["width"], placed(page)["height"]) == sizes[2]
    toast_says(page, "Zoom: 1:1")


@pytest.mark.req("WEB-06")
def test_zoom_is_kept_between_images_and_reset_on_close(page):
    h = open_on(page, "Animal/Dog")
    key(page, "+")
    key(page, Keys.ARROW_RIGHT)
    wait_placed(page, image_hash(page, "Animal/Cat"))
    p = placed(page)
    # Fit edge on transparent.png too
    assert (p["width"], p["height"]) == zoom_sizes(p["room_w"], p["room_h"], 200, 150)[1]
    key(page, Keys.ESCAPE)
    page.wait(lambda d: not page.visible("#lightbox"))
    page.el(f"#grid .tile img[src*='{h}']").click()
    wait_placed(page, h)
    p = placed(page)
    assert (p["width"], p["height"]) == zoom_sizes(p["room_w"], p["room_h"], 320, 240)[0]


@pytest.mark.req("WEB-06")
def test_wheel_pans_the_one_cropped_dimension(page):
    open_on(page, "Animal/Dog")
    key(page, "+")
    p = placed(page)
    # Only the height is cropped, and the image starts centred
    assert p["width"] == p["room_w"]
    assert p["height"] > p["room_h"]
    # Centred, give or take how a half pixel rounds
    assert abs(p["top"] - (p["room_h"] - p["height"]) / 2) <= 0.5
    wheel(page, 20)
    assert placed(page)["top"] == p["top"] - 20
    # Sideways, or with Shift, it still pans the cropped height
    wheel(page, 0, dx=10)
    assert placed(page)["top"] == p["top"] - 30
    wheel(page, -10, shift=True)
    assert placed(page)["top"] == p["top"] - 20
    # Not past the edge
    wheel(page, 5000)
    assert placed(page)["top"] == p["room_h"] - p["height"]
    assert placed(page)["left"] == p["left"]


@pytest.mark.req("WEB-06")
def test_wheel_pans_both_dimensions_when_both_are_cropped(page):
    open_on(page, "Animal/Dog")
    # 1:1 on a window narrowed below the image, both ways
    page.driver.set_window_size(300, 300)
    try:
        key(page, "+", "+")
        page.wait(lambda d: placed(page)["width"] == 320)
        p = placed(page)
        assert p["width"] > p["room_w"] and p["height"] > p["room_h"]
        wheel(page, 6)
        q = placed(page)
        assert (q["left"], q["top"]) == (p["left"], p["top"] - 6)
        wheel(page, 4, shift=True)
        q = placed(page)
        assert (q["left"], q["top"]) == (p["left"] - 4, p["top"] - 6)
    finally:
        page.driver.set_window_size(1280, 900)
        # Chrome may report resizing as an error; the page only shows
        # errors caught as it starts, so it's harmless here
        page.driver.execute_script(
            "window.SIL_ERRORS = window.SIL_ERRORS"
            ".filter((e) => !e.startsWith('ResizeObserver loop'))")


@pytest.mark.req("WEB-06", "WEB-04")
def test_dragging_pans_and_is_not_a_click(page):
    h = open_on(page, "Animal/Dog")
    key(page, "+")
    p = placed(page)
    media = page.el("#lbMedia")
    ActionChains(page.driver).move_to_element(media).click_and_hold() \
        .move_by_offset(0, 30).move_by_offset(0, 30).release().perform()
    q = placed(page)
    # Dragged down 60 pixels, the image follows
    assert q["top"] == p["top"] + 60
    assert shown_hash(page) == h


@pytest.mark.req("WEB-06")
def test_fitted_image_does_not_pan(page):
    open_on(page, "Animal/Dog")
    p = placed(page)
    wheel(page, 50)
    assert placed(page) == p


# --- WEB-07 slideshow ----------------------------------------------------

def fastest(page):
    """Step a running slideshow to its shortest delay, 1 second.

    Args:
        page: The WebSIL fixture, with the slideshow running.

    Returns:
        None
    """
    key(page, ",", ",")
    toast_says(page, "every 1s")


@pytest.mark.req("WEB-07")
def test_slideshow_button_starts_on_the_first_image_and_ends_at_the_last(page):
    opened(page)
    page.el("#slideBtn").click()
    page.wait(lambda d: page.visible("#lightbox"))
    assert shown_hash(page) == image_hash(page, "Meme")
    assert "▶ every 5s" in caption(page)
    toast_says(page, "Slideshow: every 5s")
    fastest(page)
    page.wait(lambda d: shown_hash(page) == image_hash(page, "Animal/Dog"), timeout=3)
    page.wait(lambda d: shown_hash(page) == image_hash(page, "Animal/Cat"), timeout=3)
    toast_says_within(page, "Slideshow ended: last image", 3)
    assert not any(c.startswith("▶") for c in caption(page))


def toast_says_within(page, text, timeout):
    """Wait longer than toast_says for the toast to show a message.

    Args:
        page: The WebSIL fixture.
        text: Text the toast must contain.
        timeout: Seconds to wait.

    Returns:
        None
    """
    page.wait(lambda d: page.visible("#toast") and text in page.el("#toast").text, timeout)


@pytest.mark.req("WEB-07")
def test_slideshow_button_with_no_images_says_so(page):
    opened(page)
    page.driver.execute_script("location.hash = 'tag=%3DAnimal'")
    page.wait_count("0 / 3")
    page.el("#slideBtn").click()
    toast_says(page, "No images to show")
    assert not page.visible("#lightbox")


@pytest.mark.req("WEB-07", "WEB-39")
@pytest.mark.parametrize("start", [" ", "s", "S"])
def test_space_or_s_starts_and_pauses_and_delays_step_without_wrapping(page, start):
    h = open_on(page, "Meme")
    assert not any(c.startswith("▶") for c in caption(page))
    key(page, start)
    toast_says(page, "Slideshow: every 5s")
    seen = []
    # Matched by the character: shifted or not, either works
    for k in [".", ">", ".", ">", "."] + [",", "<"] * 3 + [","]:
        key(page, k)
        seen.append(next(c for c in caption(page) if c.startswith("▶")))
    assert seen == [f"▶ every {s}s" for s in (10, 15, 30, 60, 60, 30, 15, 10, 5, 3, 1, 1)]
    # The delay keys changed the delay, not the image
    assert shown_hash(page) == h
    key(page, start)
    toast_says(page, "Slideshow paused")
    assert not any(c.startswith("▶") for c in caption(page))
    # Paused, they set the delay it will use, with the toast
    key(page, ".")
    toast_says(page, "Slideshow: every 3s")
    assert not any(c.startswith("▶") for c in caption(page))
    key(page, start)
    page.wait(lambda d: "▶ every 3s" in caption(page))
    # Up and Down step, pausing it, rather than change the delay
    key(page, Keys.ARROW_DOWN)
    page.wait(lambda d: shown_hash(page) == image_hash(page, "Animal/Dog"))
    assert not any(c.startswith("▶") for c in caption(page))
    key(page, Keys.ARROW_UP)
    page.wait(lambda d: shown_hash(page) == h)


@pytest.mark.req("WEB-07")
@pytest.mark.parametrize("how", ["right", "pagedown", "click", "menu"])
def test_moving_by_hand_pauses_the_slideshow(page, how):
    h = open_on(page, "Meme")
    key(page, " ")
    page.wait(lambda d: any(c.startswith("▶") for c in caption(page)))
    if how == "right":
        key(page, Keys.ARROW_RIGHT)
    elif how == "pagedown":
        key(page, Keys.PAGE_DOWN)
    elif how == "click":
        page.el("#lbMedia").click()
    else:
        ActionChains(page.driver).context_click(page.el("#lbMedia img")).perform()
        page.wait(lambda d: page.visible("#tagMenu"))
    page.wait(lambda d: not any(c.startswith("▶") for c in caption(page)))
    # The menu pauses without moving; the others move too
    expected = h if how == "menu" else image_hash(page, "Animal/Dog")
    assert shown_hash(page) == expected


@pytest.mark.req("WEB-07", "WEB-05")
def test_editing_the_name_pauses_the_slideshow(page):
    h = open_on(page, "Animal/Dog")
    key(page, " ")
    fastest(page)
    page.el("#lbCaption .lbname").click()
    page.wait(lambda d: page.all("#lbCaption .lbnameedit"))
    # Paused, the info line no longer shows the delay
    assert not any(c.startswith("▶") for c in caption(page))
    # A second slide would have come by now
    with pytest.raises(Exception):
        page.wait(lambda d: shown_hash(page) != h, timeout=2.5)
    page.el("#lbCaption .lbnameedit").send_keys(Keys.ESCAPE)
    assert not any(c.startswith("▶") for c in caption(page))


@pytest.mark.req("WEB-07", "WEB-04")
def test_leaving_the_view_ends_the_slideshow_and_its_delay(page):
    h = open_on(page, "Meme")
    key(page, " ", ".")
    key(page, Keys.ESCAPE)
    page.wait(lambda d: not page.visible("#lightbox"))
    page.el(f"#grid .tile img[src*='{h}']").click()
    wait_placed(page, h)
    assert not any(c.startswith("▶") for c in caption(page))
    key(page, " ")
    page.wait(lambda d: "▶ every 5s" in caption(page))


# --- WEB-09 reset ---------------------------------------------------------

@pytest.mark.req("WEB-09")
def test_r_resets_the_view(page):
    h = open_on(page, "Animal/Dog")
    first = placed(page)
    shown = caption(page)
    # Zoom and pan, extend the info line, open the help, and run the
    # slideshow at another delay
    key(page, "+")
    wheel(page, 40)
    key(page, "i", "h", " ", ".")
    assert page.visible("#lbHelp")
    assert caption(page) != shown
    key(page, "r")
    toast_says(page, "View reset")
    assert placed(page) == first
    assert caption(page) == shown
    assert not page.visible("#lbHelp")
    assert shown_hash(page) == h
    # Stopped, at its default delay
    key(page, " ")
    page.wait(lambda d: "▶ every 5s" in caption(page))


@pytest.mark.req("WEB-09", "WEB-05")
def test_only_r_resets_the_info_line(page):
    h = open_on(page, "Animal/Dog")
    key(page, "i")
    extended = caption(page)
    key(page, Keys.ESCAPE)
    page.wait(lambda d: not page.visible("#lightbox"))
    page.el(f"#grid .tile img[src*='{h}']").click()
    wait_placed(page, h)
    assert caption(page) == extended
    key(page, "r")
    assert caption(page) != extended


@pytest.mark.req("WEB-08")
def test_p_steps_the_pixel_ratio_1_to_1_zoom_uses_and_it_is_kept(page):
    open_on(page, "Animal/Dog")
    key(page, "+", "+")
    toast_says(page, "Zoom: 1:1")
    # The headless browser's own ratio is 1
    assert (placed(page)["width"], placed(page)["height"]) == (320, 240)
    for ratio, size in ((1, (320, 240)), (1.25, (256, 192)), (1.5, (213, 160)), (2, (160, 120))):
        key(page, "p")
        toast_says(page, f"1:1 zoom: {ratio} screen px per page px (set with P)")
        assert (placed(page)["width"], placed(page)["height"]) == size
    open_on(page, "Animal/Dog")
    key(page, "+", "+")
    assert (placed(page)["width"], placed(page)["height"]) == (160, 120)
    key(page, "p")
    toast_says(page, "1:1 zoom: 1 screen px per page px (from the browser)")
    assert (placed(page)["width"], placed(page)["height"]) == (320, 240)


@pytest.mark.req("WEB-05", "WEB-07")
def test_info_line_tag_buttons_leave_space_to_the_slideshow(page):
    open_on(page, "Animal/Dog")
    button = page.el("#lbCaption .lbtag button")
    # A press let go elsewhere isn't a click, so the line isn't redrawn: the
    # button must not have taken the focus
    ActionChains(page.driver).click_and_hold(button).move_by_offset(0, -200).release().perform()
    assert page.driver.execute_script("return document.activeElement === document.body")
    assert "gone" not in page.el("#lbCaption .lbtag").get_attribute("class")
    ActionChains(page.driver).click(button).perform()
    page.wait(lambda d: "gone" in page.el("#lbCaption .lbtag").get_attribute("class"))
    assert page.driver.execute_script("return document.activeElement === document.body")
    ActionChains(page.driver).send_keys(" ").perform()
    page.wait(lambda d: any("▶" in part for part in caption(page)))
    # Space started the slideshow rather than pressing the button again
    assert "gone" in page.el("#lbCaption .lbtag").get_attribute("class")


@pytest.mark.req("WEB-05")
@pytest.mark.parametrize("library, tag, says", [
    ("bare", None, "no tags"),
    ("undated", "Animal/Dog", "no date"),
])
def test_info_line_says_what_an_image_lacks(page, library, tag, says):
    page.open(library=library)
    page.wait_count("3")
    h = image_hash(page, tag) if tag else page.driver.execute_script(
        "return window.SIL_DATA.images.find((i) => !i[4].length)[0]")
    page.el(f"#grid .tile img[src*='{h}']").click()
    wait_placed(page, h)
    assert says in " ".join(caption(page))


@pytest.mark.req("WEB-04")
def test_clicking_the_left_third_goes_back_and_elsewhere_forward(page):
    open_on(page, "Meme")
    first = shown_hash(page)
    media = page.el("#lbMedia")
    width = page.driver.execute_script("return window.innerWidth")
    centre = media.size["width"] / 2

    def click_at(x):
        ActionChains(page.driver).move_to_element_with_offset(media, x - centre, 0) \
            .click().perform()

    click_at(width * 0.8)
    page.wait(lambda d: shown_hash(page) != first)
    click_at(width * 0.2)
    page.wait(lambda d: shown_hash(page) == first)


@pytest.mark.req("WEB-06")
def test_wheel_pans_sideways_when_only_the_width_is_cropped(page):
    open_on(page, "Animal/Dog")
    page.driver.set_window_size(500, 900)
    try:
        key(page, "+")
        page.wait(lambda d: placed(page)["width"] > placed(page)["room_w"])
        p = placed(page)
        assert p["height"] <= p["room_h"]
        wheel(page, 20)
        assert (placed(page)["left"], placed(page)["top"]) == (p["left"] - 20, p["top"])
        # A wheel giving lines rather than pixels moves 40 pixels a line
        page.driver.execute_script(
            "document.getElementById('lbMedia').dispatchEvent(new WheelEvent('wheel',"
            " {deltaY: 1, deltaMode: 1, bubbles: true, cancelable: true}))")
        assert placed(page)["left"] == p["left"] - 60
    finally:
        page.driver.set_window_size(1280, 900)
        page.driver.execute_script(
            "window.SIL_ERRORS = window.SIL_ERRORS"
            ".filter((e) => !e.startsWith('ResizeObserver loop'))")


@pytest.mark.req("WEB-08")
def test_webpixelratio_is_the_default_ratio(page):
    page.open(library="ratio")
    page.wait_count("3")
    h = image_hash(page, "Animal/Dog")
    page.el(f"#grid .tile img[src*='{h}']").click()
    wait_placed(page, h)
    key(page, "+", "+")
    page.wait(lambda d: (placed(page)["width"], placed(page)["height"]) == (213, 160))
    for _ in range(4):
        key(page, "p")
    key(page, "p")
    toast_says(page, "1:1 zoom: 1.5 screen px per page px (WEBPIXELRATIO)")
    assert (placed(page)["width"], placed(page)["height"]) == (213, 160)
