"""WebSIL in a real browser: the settings drawer, its date, size and type
filters, and tiles.

The library (see conftest.py) holds three images, all added the day the
tests' library is built:
  animated.gif     25,353 bytes (24.8 KB)   Meme
  transparent.png  185,564 bytes (181 KB)   Animal/Cat, Meme
  plasma.png       417,106 bytes (407 KB)   Animal/Dog
The `undated` library is the same, but with plasma.png undated, and the
`tied` library gives animated.gif the size of transparent.png.
"""

import datetime

import pytest
from selenium.webdriver.common.action_chains import ActionChains
from selenium.webdriver.common.keys import Keys
from selenium.webdriver.support.ui import Select

from test_selection import modifier_click, opened, sel_count, tiles
from test_websil import image_hash


def drawer(page):
    """Open the settings drawer.

    Args:
        page: The WebSIL fixture, opened.

    Returns:
        WebSIL: The page.
    """
    if not page.visible("#filterPop"):
        page.el("#filterBtn").click()
    page.wait(lambda d: page.visible("#filterPop"))
    return page


def set_input(page, field, value):
    """Set a drawer field as the user would, ending with its change event.

    Date fields are set directly, as the browser's date picker would leave
    them; typing into one depends on the browser's locale.

    Args:
        page: The WebSIL fixture, with the drawer open.
        field: The field's id, eg 'sizeMin' or 'dateFrom'.
        value: The text to leave in it.

    Returns:
        None
    """
    if field.startswith("date"):
        page.driver.execute_script(
            "const f = document.getElementById(arguments[0]); f.value = arguments[1];"
            "f.dispatchEvent(new Event('change', {bubbles: true}));", field, value)
        return
    box = page.el(f"#{field}")
    box.clear()
    box.send_keys(value, Keys.TAB)


def built_day(page):
    """The day the test library's images were added.

    Args:
        page: The WebSIL fixture, opened.

    Returns:
        datetime.date
    """
    day = page.driver.execute_script("return window.SIL_DATA.images[0][3]")
    return datetime.date.fromisoformat(day)


def shown(page):
    """The hashes of the images in the grid, in order.

    Args:
        page: The WebSIL fixture, opened.

    Returns:
        list[str]
    """
    return page.driver.execute_script(
        "return [...document.querySelectorAll('#grid .tile img')]"
        ".map((i) => i.getAttribute('src').replace(/^.*\\/|\\..*$/g, ''))")


def address(page):
    """The settings the bookmark button writes to the address.

    Args:
        page: The WebSIL fixture, opened.

    Returns:
        str: The fragment, without '#'.
    """
    page.el("#urlBtn").click()
    url = page.driver.current_url
    return url.split("#", 1)[1] if "#" in url else ""


# --- WEB-12 settings drawer ----------------------------------------------

@pytest.mark.req("WEB-12")
def test_drawer_opens_from_its_button_and_holds_the_settings_in_order(page):
    opened(page)
    assert page.el("#filterBtn").get_attribute("data-tip") == \
        "Dates, size, type, sort, tiles and layout"
    assert not page.visible("#filterPop")
    page.el("#filterBtn").click()
    assert page.visible("#filterPop")
    assert page.el("#filterBtn").get_attribute("aria-expanded") == "true"
    labels = page.driver.execute_script(
        "return [...document.querySelectorAll('#filterPop > label, #filterPop > .lbl')]"
        ".map((l) => l.textContent.trim())")
    assert labels == ["Added", "Size", "Type", "Sort", "Tiles", "Layout"]
    assert page.el("#filterSummary").text == "No filters set"
    page.el("#filterBtn").click()
    assert not page.visible("#filterPop")


@pytest.mark.req("WEB-12")
@pytest.mark.parametrize("how", ["escape", "escape-on-button", "escape-on-page", "outside"])
def test_drawer_closes_on_escape_or_a_click_outside(page, how):
    opened(page)
    drawer(page)
    if how == "escape":
        page.el("#sizeMin").send_keys(Keys.ESCAPE)
    elif how == "escape-on-button":
        # Focus stays on the button that opened it
        page.el("#filterBtn").send_keys(Keys.ESCAPE)
    elif how == "escape-on-page":
        # A click on the drawer's background leaves the focus on the page
        page.el("#filterSummary").click()
        page.driver.execute_script("document.activeElement.blur()")
        ActionChains(page.driver).send_keys(Keys.ESCAPE).perform()
    else:
        page.el("#count").click()
    page.wait(lambda d: not page.visible("#filterPop"))
    assert page.el("#filterBtn").get_attribute("aria-expanded") == "false"


@pytest.mark.req("WEB-12")
def test_escape_closing_the_drawer_keeps_the_selection(page):
    opened(page)
    modifier_click(page, tiles(page)[0], Keys.CONTROL)
    assert sel_count(page) == "1 selected"
    drawer(page)
    page.el("#layoutSeg button").send_keys(Keys.ESCAPE)
    page.wait(lambda d: not page.visible("#filterPop"))
    assert sel_count(page) == "1 selected"
    # The next Escape clears it, as without the drawer
    ActionChains(page.driver).send_keys(Keys.ESCAPE).perform()
    page.wait(lambda d: sel_count(page) == "0 selected")


@pytest.mark.req("WEB-12")
def test_dot_and_summary_count_the_filters_set(page):
    opened(page)
    drawer(page)
    assert not page.visible("#filterDot")
    day = built_day(page).isoformat()
    steps = [
        ("dateFrom", day, "1 filter set"),
        ("dateTo", day, "1 filter set"),        # the dates count as one
        ("sizeMin", "1kb", "2 filters set"),
        ("sizeMax", "1gb", "2 filters set"),    # as do the sizes
    ]
    for field, value, summary in steps:
        set_input(page, field, value)
        page.wait(lambda d: page.el("#filterSummary").text == summary)
        assert page.visible("#filterDot")
    Select(page.el("#typeSel")).select_by_value("png")
    page.wait(lambda d: page.el("#filterSummary").text == "3 filters set")
    # The tag filters aren't in the drawer, so aren't counted
    page.driver.execute_script("location.hash = 'tag=Meme'")
    page.wait_count("2 / 3")
    drawer(page)
    assert page.el("#filterSummary").text == "No filters set"
    assert not page.visible("#filterDot")


@pytest.mark.req("WEB-12", "WEB-15", "WEB-19")
def test_drawer_filters_combine_with_the_tag_filters(page):
    opened(page, "tag=Meme")
    page.wait_count("2 / 3")
    drawer(page)
    Select(page.el("#typeSel")).select_by_value("png")
    page.wait_count("1 / 3")
    assert shown(page) == [image_hash(page, "Animal/Cat")]


@pytest.mark.req("WEB-12")
def test_reset_clears_the_filters_but_not_sort_tiles_or_layout(page):
    day = built_day(opened(page)).isoformat()
    page.open(f"tag=Meme&from={day}&min=1kb&type=png&sort=oldest&tiles=fill&layout=tags")
    page.wait_count("1 / 3")
    drawer(page)
    page.el("#resetBtn").click()
    page.wait_count("3")
    assert page.chips() == []
    for field in ("dateFrom", "sizeMin", "typeSel"):
        assert page.el(f"#{field}").get_attribute("value") == ""
    assert page.el("#filterSummary").text == "No filters set"
    assert page.el("#sortSel").get_attribute("value") == "date-asc"
    assert page.driver.execute_script("return document.body.classList.contains('fill')")
    assert page.el('#layoutSeg button[data-layout="tags"]').get_attribute("aria-pressed") == "true"


# --- WEB-13 date filter --------------------------------------------------

@pytest.mark.req("WEB-13")
@pytest.mark.parametrize("field, offset, count", [
    ("dateFrom", 0, "3"),
    ("dateFrom", 1, "0 / 3"),
    ("dateTo", 0, "3"),
    ("dateTo", -1, "0 / 3"),
])
def test_date_filter_includes_its_days(page, field, offset, count):
    opened(page)
    day = built_day(page) + datetime.timedelta(days=offset)
    drawer(page)
    set_input(page, field, day.isoformat())
    page.wait_count(count)


@pytest.mark.req("WEB-13")
def test_date_filter_leaves_out_undated_images(page):
    page.open(library="undated")
    page.wait_count("3")
    day = built_day(page).isoformat()
    drawer(page)
    set_input(page, "dateTo", day)
    page.wait_count("2 / 3")
    assert image_hash(page, "Animal/Dog") not in shown(page)
    set_input(page, "dateTo", "")
    page.wait_count("3")


@pytest.mark.req("WEB-13", "WEB-20")
def test_dates_are_in_the_address(page):
    day = built_day(opened(page))
    later = (day + datetime.timedelta(days=1)).isoformat()
    drawer(page)
    set_input(page, "dateFrom", day.isoformat())
    set_input(page, "dateTo", later)
    assert address(page) == f"from={day.isoformat()}&to={later}"
    page.open(f"from={later}")
    page.wait_count("0 / 3")
    assert page.el("#dateFrom").get_attribute("value") == later


# --- WEB-14 size filter --------------------------------------------------

@pytest.mark.req("WEB-14")
@pytest.mark.parametrize("low, high, expect", [
    ("100", "", ["Animal/Dog", "Animal/Cat"]),        # a bare number is KB
    ("", "0.2mb", ["Meme", "Animal/Cat"]),
    ("100KB", "200k", ["Animal/Cat"]),
    ("181.2kb", "407.4KB", ["Animal/Dog", "Animal/Cat"]),
    ("25353", "", []),                                # KB, not bytes
    ("", "0.0002gb", ["Meme", "Animal/Cat"]),         # 214,748 bytes
])
def test_size_filter_reads_sizes_as_sil_does(page, low, high, expect):
    opened(page)
    drawer(page)
    if low:
        set_input(page, "sizeMin", low)
    if high:
        set_input(page, "sizeMax", high)
    page.wait_count(f"{len(expect)} / 3")
    assert sorted(shown(page)) == sorted(image_hash(page, t) for t in expect)


@pytest.mark.req("WEB-14")
def test_size_tooltip_explains_the_units(page):
    opened(page)
    for field in ("sizeMin", "sizeMax"):
        tip = page.el(f"#{field}").get_attribute("title")
        assert "bare number is KB" in tip and "1.5mb" in tip


@pytest.mark.req("WEB-14")
@pytest.mark.parametrize("text", ["lots", "12 apples", "1.5tb", "-3kb"])
def test_unreadable_size_is_outlined_and_not_applied(page, text):
    opened(page)
    drawer(page)
    set_input(page, "sizeMin", text)
    outline = page.driver.execute_script(
        "return document.getElementById('sizeMin').style.borderColor")
    assert outline == "var(--exclude)"
    page.wait_count("3")
    assert page.el("#filterSummary").text == "No filters set"
    set_input(page, "sizeMin", "100kb")
    page.wait_count("2 / 3")
    assert page.driver.execute_script(
        "return document.getElementById('sizeMin').style.borderColor") == ""


@pytest.mark.req("WEB-14", "WEB-10")
def test_statistics_bar_sets_the_size_range(page):
    opened(page)
    page.el("#infoBtn").click()
    page.wait(lambda d: page.el("#infoDlg").get_attribute("open") is not None)
    # Bins double from 16 KB: 16-32 (the GIF), 32-64, 64-128, 128-256 (the
    # transparent PNG) and 256-512 KB (plasma.png)
    bars = page.all("#infoDlg svg.hist rect.hit")
    assert len(bars) == 5
    bars[3].click()
    page.wait(lambda d: page.el("#infoDlg").get_attribute("open") is None)
    page.wait_count("1 / 3")
    assert shown(page) == [image_hash(page, "Animal/Cat")]
    assert page.el("#sizeMin").get_attribute("value") == "128kb"
    # Up to the bin's edge, so no image the bar counts is left out
    assert page.el("#sizeMax").get_attribute("value") == "256kb"


@pytest.mark.req("WEB-14", "WEB-10")
def test_statistics_bar_keeps_images_just_below_its_edge(page):
    # transparent.png given as 261,500 bytes: in the 128-256 KB bar, above
    # 255 KB
    page.open(library="edge")
    page.wait_count("3")
    page.el("#infoBtn").click()
    page.wait(lambda d: page.el("#infoDlg").get_attribute("open") is not None)
    page.all("#infoDlg svg.hist rect.hit")[3].click()
    page.wait_count("1 / 3")
    assert shown(page) == [image_hash(page, "Animal/Cat")]


@pytest.mark.req("WEB-14", "WEB-20")
def test_sizes_are_in_the_address_as_typed(page):
    opened(page)
    drawer(page)
    set_input(page, "sizeMin", "100KB")
    set_input(page, "sizeMax", "0.5mb")
    assert address(page) == "min=100KB&max=0.5mb"
    page.open("min=0.2mb")
    page.wait_count("1 / 3")
    assert page.el("#sizeMin").get_attribute("value") == "0.2mb"


# --- WEB-15 type filter --------------------------------------------------

@pytest.mark.req("WEB-15")
def test_type_lists_the_library_suffixes_alphabetically(page):
    opened(page)
    options = [(o.get_attribute("value"), o.get_attribute("textContent"))
               for o in Select(page.el("#typeSel")).options]
    assert options == [("", "All types"), ("gif", "gif"), ("png", "png")]


@pytest.mark.req("WEB-15", "WEB-20")
def test_type_filter_and_its_address(page):
    opened(page)
    drawer(page)
    Select(page.el("#typeSel")).select_by_value("gif")
    page.wait_count("1 / 3")
    assert shown(page) == [image_hash(page, "Meme")]
    assert address(page) == "type=gif"
    page.open("type=PNG")
    page.wait_count("2 / 3")
    assert page.el("#typeSel").get_attribute("value") == "png"
    # A type the library doesn't hold is listed as unusable
    page.open("type=jpg")
    page.wait_count("3")
    assert [r.text for r in page.all("#urlNoteBody tr")] == ["type=jpg no images of this type"]


# --- WEB-17 tiles: fit or fill -------------------------------------------

def tile_fit(page):
    """How the grid's tiles show their images.

    Args:
        page: The WebSIL fixture, opened.

    Returns:
        str: The CSS object-fit of the first tile's image: 'contain' for
        Fit, 'cover' for Fill.
    """
    return page.driver.execute_script(
        "return getComputedStyle(document.querySelector('#grid .tile img')).objectFit")


def pressed(page):
    """The Tiles button marked pressed.

    Args:
        page: The WebSIL fixture, opened.

    Returns:
        list[str]: The data-fit of each pressed button.
    """
    return [b.get_attribute("data-fit") for b in page.all("#fitSeg button")
            if b.get_attribute("aria-pressed") == "true"]


@pytest.mark.req("WEB-17")
def test_tiles_fit_by_default_and_fill_on_request(page):
    opened(page)
    assert tile_fit(page) == "contain"
    assert pressed(page) == ["fit"]
    drawer(page)
    page.el('#fitSeg button[data-fit="fill"]').click()
    assert tile_fit(page) == "cover"
    assert pressed(page) == ["fill"]
    assert address(page) == "tiles=fill"
    drawer(page)
    page.el('#fitSeg button[data-fit="fit"]').click()
    assert tile_fit(page) == "contain"


@pytest.mark.req("WEB-17", "WEB-20")
def test_tiles_choice_is_kept_and_the_address_can_override_it(page):
    opened(page)
    drawer(page)
    page.el('#fitSeg button[data-fit="fill"]').click()
    opened(page)
    assert tile_fit(page) == "cover"
    opened(page, "tiles=fit")
    assert tile_fit(page) == "contain"
    # The address doesn't change what the browser keeps
    opened(page)
    assert tile_fit(page) == "cover"


def grid_hashes(page):
    """The hashes of the images in the grid, in order.

    Args:
        page: The WebSIL fixture, opened.

    Returns:
        list[str]
    """
    return page.driver.execute_script(
        "return [...document.querySelectorAll('#grid .tile img')]"
        ".map((i) => i.getAttribute('src').replace(/^.*\\/|\\..*$/g, ''))")


@pytest.mark.req("WEB-16", "WEB-20")
@pytest.mark.parametrize("sort, order", [
    ("largest", ["Animal/Dog", "Animal/Cat", "Meme"]),
    ("smallest", ["Meme", "Animal/Cat", "Animal/Dog"]),
])
def test_size_sorts_order_by_bytes(page, sort, order):
    opened(page, f"sort={sort}")
    assert grid_hashes(page) == [image_hash(page, t) for t in order]
    assert not page.visible("#shuffleBtn")


@pytest.mark.req("WEB-16")
@pytest.mark.parametrize("sort", ["largest", "smallest"])
def test_size_sorts_break_ties_by_hash(page, sort):
    page.open(f"sort={sort}", library="tied")
    page.wait_count("3")
    tied = sorted([image_hash(page, "Meme"), image_hash(page, "Animal/Cat")])
    dog = [image_hash(page, "Animal/Dog")]
    assert grid_hashes(page) == (dog + tied if sort == "largest" else tied + dog)


@pytest.mark.req("WEB-16")
def test_random_sort_offers_shuffle_for_new_orders(page):
    opened(page)
    assert not page.visible("#shuffleBtn")
    Select(drawer(page).el("#sortSel")).select_by_value("random")
    page.el("body").send_keys(Keys.ESCAPE)
    page.wait(lambda d: page.visible("#shuffleBtn"))
    everything = sorted(grid_hashes(page))
    orders = set()
    # Three images have six orders; 30 shuffles all alike would be 6^-29
    for _ in range(30):
        page.el("#shuffleBtn").click()
        page.wait_count("3")
        assert sorted(grid_hashes(page)) == everything
        orders.add(tuple(grid_hashes(page)))
    assert len(orders) > 1
    Select(drawer(page).el("#sortSel")).select_by_value("date-desc")
    page.wait(lambda d: not page.visible("#shuffleBtn"))


def theme(page):
    """The theme in use, as the page and its button show it.

    Args:
        page: The WebSIL fixture, opened.

    Returns:
        tuple[str | None, str, str]: (data-theme, button tooltip, icon).
    """
    return tuple(page.driver.execute_script(
        "const b = document.getElementById('themeBtn');"
        "return [document.documentElement.dataset.theme || null, b.dataset.tip,"
        " b.querySelector('use').getAttribute('href')];"))


@pytest.mark.req("WEB-11")
def test_theme_button_steps_through_the_themes_and_is_kept(page):
    opened(page)
    assert theme(page) == (None, "Theme: System", "#i-auto")
    page.el("#themeBtn").click()
    assert theme(page) == ("dark", "Theme: Dark", "#i-moon")
    page.el("#themeBtn").click()
    assert theme(page) == ("light", "Theme: Light", "#i-sun")
    # Kept per browser, for every library
    page.open(library="tied")
    page.wait_count("3")
    assert theme(page) == ("light", "Theme: Light", "#i-sun")
    page.el("#themeBtn").click()
    assert theme(page) == (None, "Theme: System", "#i-auto")


@pytest.mark.req("WEB-11")
def test_a_hex_accent_is_used_as_given_and_darkened_for_the_light_theme(page):
    page.open(library="hexaccent")
    page.wait_count("3")
    style = page.driver.execute_script(
        "const s = document.documentElement.style;"
        "return [s.getPropertyValue('--accD'), s.getPropertyValue('--accL'),"
        " document.getElementById('favicon').href];")
    # Each channel times 0.72, rounded: 0x33 0x66 0xcc -> 0x25 0x49 0x93
    assert style[:2] == ["#3366cc", "#254993"]
    assert "%233366cc" in style[2]
