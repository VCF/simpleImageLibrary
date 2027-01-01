"""WebSIL tests: feedback for tile clicks in selection mode (WEB-44).

The library (see conftest.py) holds three images, shown in name order:
animated.gif, plasma.png, transparent.png.
"""

import pytest
from selenium.webdriver.common.keys import Keys

from test_selection import modifier_click, opened, sel_count, tiles

pytestmark = pytest.mark.req("WEB-44")


def flyers(page):
    """How many feedback dots are flying.

    Args:
        page: The WebSIL fixture, opened.

    Returns:
        int
    """
    return len(page.all(".flyer"))


def pulsing(page, css):
    """Whether an element has a running script animation (Element.animate),
    not counting CSS transitions, such as the Select button's to yellow.

    Args:
        page: The WebSIL fixture, opened.
        css: Selector of the element, eg '#selN'.

    Returns:
        bool
    """
    return page.driver.execute_script(
        "return document.querySelector(arguments[0]).getAnimations()"
        ".some((a) => a.playState === 'running' && !(a instanceof CSSTransition))", css)


def color(page, css, prop="color"):
    """An element's computed color, normalised by the browser.

    Args:
        page: The WebSIL fixture, opened.
        css: Selector of the element.
        prop: The CSS property to read.

    Returns:
        str: eg 'rgb(245, 197, 66)'.
    """
    return page.driver.execute_script(
        "return getComputedStyle(document.querySelector(arguments[0]))[arguments[1]]", css, prop)


def select_yellow(page):
    """The theme's --select color, as a computed color.

    Args:
        page: The WebSIL fixture, opened.

    Returns:
        str: eg 'rgb(245, 197, 66)'.
    """
    return page.driver.execute_script(
        "const e = document.createElement('i'); e.style.color = 'var(--select)';"
        "document.body.append(e); const c = getComputedStyle(e).color; e.remove(); return c")


def selecting(page):
    """Open the page and turn selection mode on with the Select button.

    Args:
        page: The WebSIL fixture.

    Returns:
        WebSIL: The page.
    """
    opened(page)
    page.el("#selectBtn").click()
    page.wait(lambda d: page.visible("#selBar"))
    return page


def test_select_button_is_yellow_while_on(page):
    opened(page)
    yellow = select_yellow(page)
    assert color(page, "#selectBtn") != yellow
    page.el("#selectBtn").click()
    page.wait(lambda d: color(page, "#selectBtn") == yellow)


def test_adding_flies_to_the_count_then_pulses(page):
    selecting(page)
    tiles(page)[0].click()
    assert sel_count(page) == "1 selected"
    # The dot flies first; the pulses start as it lands
    assert flyers(page) == 1
    assert not pulsing(page, "#selN")
    page.wait(lambda d: pulsing(page, "#selN") and pulsing(page, "#selectBtn"))
    page.wait(lambda d: flyers(page) == 0)


def test_removing_pulses_as_the_dot_leaves(page):
    selecting(page)
    tiles(page)[1].click()
    page.wait(lambda d: flyers(page) == 0)
    tiles(page)[1].click()
    assert sel_count(page) == "0 selected"
    assert flyers(page) == 1
    assert pulsing(page, "#selN") and pulsing(page, "#selectBtn")


def test_quick_clicks_restart_rather_than_queue(page):
    selecting(page)
    for t in tiles(page):
        t.click()
    for t in tiles(page):
        t.click()
    n = page.driver.execute_script(
        "return document.querySelector('#selN').getAnimations()"
        ".filter((a) => !(a instanceof CSSTransition)).length")
    assert n <= 1


def test_a_range_flies_one_dot(page):
    selecting(page)
    tiles(page)[0].click()
    page.wait(lambda d: flyers(page) == 0)
    modifier_click(page, tiles(page)[2], Keys.SHIFT)
    assert sel_count(page) == "3 selected"
    assert flyers(page) == 1


def test_no_feedback_when_a_click_turns_the_mode_on(page):
    opened(page)
    modifier_click(page, tiles(page)[0], Keys.CONTROL)
    page.wait(lambda d: page.visible("#selBar"))
    assert flyers(page) == 0
    assert not pulsing(page, "#selN") and not pulsing(page, "#selectBtn")
    # Once on, a further click gives it
    tiles(page)[1].click()
    assert flyers(page) == 1


def test_reduced_motion_only_flashes(page):
    driver = page.driver
    if not hasattr(driver, "execute_cdp_cmd"):
        pytest.skip("media emulation needs Chromium")
    driver.execute_cdp_cmd("Emulation.setEmulatedMedia", {
        "features": [{"name": "prefers-reduced-motion", "value": "reduce"}]})
    try:
        selecting(page)
        tiles(page)[0].click()
        assert flyers(page) == 0
        assert pulsing(page, "#selN")
        # Colors only: the count never swells
        frames = driver.execute_script(
            "return document.querySelector('#selN').getAnimations()[0].effect.getKeyframes()"
            ".map((f) => f.transform)")
        assert set(frames) == {"scale(1)"}
    finally:
        driver.execute_cdp_cmd("Emulation.setEmulatedMedia", {"features": []})


def test_count_tooltip_says_what_the_bar_does(page):
    selecting(page)

    def tip():
        return page.el("#selN").get_attribute("data-tip")

    rest = (" in selection. Specify tags to add or remove, or a title, on the right,"
            " exit select mode using the checkbox icon in the menu bar above")
    assert tip() == "0 images" + rest
    tiles(page)[0].click()
    assert tip() == "1 image" + rest
    tiles(page)[1].click()
    assert tip() == "2 images" + rest
