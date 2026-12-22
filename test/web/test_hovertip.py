"""WebSIL's hover names (data-tip), drawn by script as #hovertip.

Not by CSS ::after: Tor Browser shows no generated content on file:// pages.
"""

import pytest
from selenium.webdriver.common.action_chains import ActionChains

# JavaScript: #hovertip's text and box, or null when hidden
TIP = ("const t = document.getElementById('hovertip');"
       "if (t.hidden) return null;"
       "const r = t.getBoundingClientRect();"
       "return {text: t.textContent, left: r.left, right: r.right, top: r.top,"
       " width: window.innerWidth, parent: t.parentElement.id || t.parentElement.tagName};")


def tip(page):
    """The hover tip shown.

    Args:
        page: The WebSIL fixture.

    Returns:
        dict or None: text, left, right, top, the window's width, and the
        parent's id (or tag name).
    """
    return page.driver.execute_script(TIP)


def hover(page, element):
    """Move the pointer over an element.

    Args:
        page: The WebSIL fixture.
        element: WebElement.

    Returns:
        None
    """
    ActionChains(page.driver).move_to_element(element).perform()


@pytest.mark.req("WEB-03")
def test_hovering_a_button_shows_its_name_below_it(page):
    page.open()
    page.wait_count("3")
    b = page.el("#selectBtn")
    hover(page, b)
    page.wait(lambda d: tip(page))
    got = tip(page)
    assert got["text"] == b.get_attribute("data-tip")
    assert got["top"] >= b.rect["y"] + b.rect["height"]
    # Gone when the pointer leaves
    hover(page, page.el("#grid"))
    page.wait(lambda d: tip(page) is None)


@pytest.mark.req("WEB-03")
def test_the_tip_follows_its_text_and_hides_for_an_open_menu(page):
    page.open("tree=open")
    page.wait_count("3")
    b = page.el("#treeHelpBtn")
    hover(page, b)
    page.wait(lambda d: tip(page))
    page.driver.execute_script("arguments[0].dataset.tip = 'Changed'", b)
    page.wait(lambda d: tip(page)["text"] == "Changed")
    # Not over the help it has opened
    b.click()
    page.wait(lambda d: b.get_attribute("aria-expanded") == "true")
    page.wait(lambda d: tip(page) is None)


@pytest.mark.req("WEB-03")
def test_a_tip_at_the_windows_edge_stays_in_it(page):
    page.open()
    page.wait_count("3")
    # The theme button is at the toolbar's right; a long name would
    # pass the window's edge if centred
    b = page.el("#themeBtn")
    page.driver.execute_script("arguments[0].dataset.tip = 'A long name. '.repeat(12)", b)
    page.driver.execute_script("arguments[0].classList.remove('tipr')", b)
    hover(page, b)
    page.wait(lambda d: tip(page))
    got = tip(page)
    assert got["left"] >= 0 and got["right"] <= got["width"]


@pytest.mark.req("WEB-03")
def test_a_tip_in_a_modal_dialog_is_drawn_in_it(page):
    page.open()
    page.wait_count("3")
    page.el("#infoBtn").click()
    page.wait(lambda d: page.el("#infoDlg").get_attribute("open") is not None)
    b = page.driver.execute_script(
        "const b = document.createElement('button');"
        "b.dataset.tip = 'In the dialog'; b.textContent = 'x';"
        "document.getElementById('infoBody').prepend(b); return b;")
    hover(page, b)
    page.wait(lambda d: tip(page))
    assert tip(page)["parent"] == "infoDlg"
    # Out of it again, at the next tip outside
    page.driver.execute_script("document.getElementById('infoDlg').close()")
    hover(page, page.el("#selectBtn"))
    page.wait(lambda d: tip(page) and tip(page)["parent"] == "BODY")


@pytest.mark.req("WEB-03")
def test_keyboard_focus_shows_the_tip(page):
    page.open()
    page.wait_count("3")
    # Tab reaches a button with a name, and :focus-visible holds for it
    page.driver.execute_script("document.getElementById('selectBtn').focus({focusVisible: true})")
    name = page.el("#selectBtn").get_attribute("data-tip")
    page.wait(lambda d: tip(page) and tip(page)["text"] == name)
    page.driver.execute_script("document.getElementById('selectBtn').blur()")
    page.wait(lambda d: tip(page) is None)
