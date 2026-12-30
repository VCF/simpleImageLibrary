"""WebSIL in a real browser: the settings drawer, its date, size and type
filters, and tiles.

The library (see conftest.py) holds three images, all added the day the
tests' library is built:
  animated.gif     25,353 bytes (24.8 KB)   Meme
  transparent.png  185,564 bytes (181 KB)   Animal/Cat, Meme
  plasma.png       417,106 bytes (407 KB)   Animal/Dog
The `undated` library is the same, but with plasma.png undated, and the
`tied` library gives animated.gif the file size of transparent.png.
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

    Args:
        page: The WebSIL fixture, with the drawer open.
        field: The field's id, eg 'sizeMin' or 'dateFrom'.
        value: The text to leave in it.

    Returns:
        None
    """
    box = page.el(f"#{field}")
    # Not clear(), which sends a change event of its own
    box.send_keys(Keys.CONTROL, "a")
    box.send_keys(Keys.DELETE, value, Keys.TAB)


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
        "Dates, file size, type, sort, tiles and layout"
    assert not page.visible("#filterPop")
    page.el("#filterBtn").click()
    assert page.visible("#filterPop")
    assert page.el("#filterBtn").get_attribute("aria-expanded") == "true"
    labels = page.driver.execute_script(
        "return [...document.querySelectorAll('#filterPop > label, #filterPop > .lbl')]"
        ".map((l) => l.textContent.trim())")
    assert labels == ["Added", "File size", "Type", "Sort", "Tiles", "Layout"]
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
        if field == "dateTo":
            page.el("#addTo").click()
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
def test_reset_clears_the_filters_and_sort_but_not_tiles_or_layout(page):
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
    assert page.el("#sortSel").get_attribute("value") == "date-desc"
    assert "sort=" not in address(page)
    assert page.driver.execute_script("return document.body.classList.contains('fill')")
    assert page.el('#layoutSeg button[data-layout="tags"]').get_attribute("aria-pressed") == "true"


@pytest.mark.req("WEB-12", "WEB-13")
@pytest.mark.parametrize("width", [360, 500, 700])
def test_drawer_and_calendar_fit_a_narrow_window(page, width):
    if not hasattr(page.driver, "execute_cdp_cmd"):
        pytest.skip("needs Chromium, to set the page's width")
    size = page.driver.get_window_size()
    try:
        # Chrome won't make a window this narrow, but will a page
        page.driver.execute_cdp_cmd("Emulation.setDeviceMetricsOverride", {
            "width": width, "height": 800, "deviceScaleFactor": 1, "mobile": False})
        busy_calendar(page, "from=2021-02-04&to=2021-02-11")
        for part in ("#filterPop", "#calTo", "#dayOn", "#calendar"):
            left, right = page.driver.execute_script(
                "const r = document.querySelector(arguments[0]).getBoundingClientRect();"
                "return [r.left, r.right]", part)
            assert 0 <= left < right <= width, part
    finally:
        page.driver.execute_cdp_cmd("Emulation.clearDeviceMetricsOverride", {})
        page.driver.set_window_size(size["width"], size["height"])


@pytest.mark.req("WEB-13")
def test_empty_date_box_fits_its_placeholder(page):
    opened(page)
    drawer(page)
    text, room = page.driver.execute_script(
        "const b = document.getElementById('dateFrom'), s = getComputedStyle(b);"
        "const c = document.createElement('canvas').getContext('2d');"
        "c.font = s.font;"
        "return [c.measureText(b.placeholder).width,"
        " b.clientWidth - parseFloat(s.paddingLeft) - parseFloat(s.paddingRight)]")
    assert text <= room


# --- WEB-13 date filter --------------------------------------------------

def cal_day(page, day):
    """A day's button in the open calendar.

    Args:
        page: The WebSIL fixture, with the calendar open.
        day: YYYY-MM-DD.

    Returns:
        WebElement
    """
    return page.el(f'#calendar [data-day="{day}"]')


def dates(page):
    """The text of the date boxes shown.

    Args:
        page: The WebSIL fixture, with the drawer open.

    Returns:
        list[str]: eg ['02/10/2021'], or with `to` showing, two.
    """
    return [page.el(f"#{f}").get_attribute("value") for f in ("dateFrom", "dateTo")
            if page.el(f"#{f}").is_displayed()]


def dot(page, selector):
    """The width of the dot behind a calendar day or scale number.

    Args:
        page: The WebSIL fixture, with the calendar open.
        selector: CSS selector of the day or number.

    Returns:
        float: CSS pixels.
    """
    image, size = page.driver.execute_script(
        "const s = getComputedStyle(document.querySelector(arguments[0]));"
        "return [s.backgroundImage, s.getPropertyValue('--dot')]", selector)
    assert ("radial-gradient" in image) == (size != "0px")
    return float(size.replace("px", ""))


def busy_calendar(page, settings="from=2021-02-10"):
    """Open the busy library (see BUSY in conftest.py) and its calendar.

    Args:
        page: The WebSIL fixture.
        settings: The page address's settings.

    Returns:
        WebSIL: The page.
    """
    page.open(settings, library="busy")
    drawer(page)
    page.el("#calFrom").click()
    page.wait(lambda d: page.visible("#calendar"))
    return page


@pytest.mark.req("WEB-13")
def test_date_filter_starts_as_one_empty_picker(page):
    opened(page)
    drawer(page)
    assert dates(page) == [""]
    assert page.el("#dateFrom").get_attribute("placeholder") == "MM/DD/YYYY"
    for hidden in ("#addTo", "#dayBack", "#dayOn", "#calendar"):
        assert not page.visible(hidden)


@pytest.mark.req("WEB-13")
@pytest.mark.parametrize("settings, count", [
    ("from=2021-02-10", 25),                 # that day only
    ("from=2021-02-10&to=2021-02-12", 135),
    ("from=2021-02-12&to=2021-02-10", 135),  # swapped
    ("to=2021-02-10", 28),                   # up to that day
    ("from=2021-02-09", 0),
])
def test_dates_filter_the_days_they_include(page, settings, count):
    page.open(settings, library="busy")
    page.wait_count(f"{count} / 144")


@pytest.mark.req("WEB-13")
def test_date_filter_leaves_out_undated_images(page):
    page.open(library="undated")
    page.wait_count("3")
    day = built_day(page).isoformat()
    page.open(f"to={day}", library="undated")
    page.wait_count("2 / 3")
    assert image_hash(page, "Animal/Dog") not in shown(page)
    drawer(page)
    set_input(page, "dateTo", "")
    page.wait_count("3")
    assert dates(page) == [""]


@pytest.mark.req("WEB-13", "WEB-20")
def test_dates_are_in_the_address(page):
    page.open("from=2021-02-10&to=2021-02-11", library="busy")
    page.wait_count("75 / 144")
    assert address(page) == "from=2021-02-10&to=2021-02-11"
    drawer(page)
    assert dates(page) == ["02/10/2021", "02/11/2021"]


@pytest.mark.req("WEB-13")
@pytest.mark.parametrize("text, reads", [
    ("2/3/2021", True), ("2021-02-03", True),
    ("02/30/2021", False), ("13/01/2021", False), ("soon", False),
])
def test_dates_can_be_typed(page, text, reads):
    page.open(library="busy")
    drawer(page)
    set_input(page, "dateFrom", text)
    page.wait_count("1 / 144" if reads else "144")
    assert dates(page) == ["02/03/2021" if reads else text]
    outline = page.driver.execute_script(
        "return document.getElementById('dateFrom').parentElement.style.borderColor")
    assert outline == ("" if reads else "var(--exclude)")


@pytest.mark.req("WEB-13")
def test_choosing_days_makes_a_range_then_clears_it(page):
    busy_calendar(page, "")
    # With no date set, it opens at the last day with images, the library's own
    assert page.visible(f'#calendar [data-day="{built_day(page)}"]')
    assert not page.all("#calendar .clear")
    page.open("from=2021-02-12", library="busy")
    drawer(page)
    page.el("#calFrom").click()
    cal_day(page, "2021-02-10").click()
    page.wait_count("25 / 144")
    assert dates(page) == ["02/10/2021"]
    assert page.visible("#calendar")
    assert page.el("#addTo").get_attribute("title") == \
        "Extend your date filter to a multi-date range"
    page.el("#addTo").click()
    assert not page.visible("#addTo")
    page.wait_count("25 / 144")
    cal_day(page, "2021-02-12").click()
    page.wait_count("135 / 144")
    assert dates(page) == ["02/10/2021", "02/12/2021"]
    chosen = [d.text for d in page.all("#calendar .day.sel")]
    assert chosen == ["10", "12"]
    assert [d.text for d in page.all("#calendar .day.within")] == ["11"]
    assert page.el("#calendar .clear").text == "Clear date filter"
    page.el("#calendar .clear").click()
    page.wait_count("144")
    assert dates(page) == [""]
    assert not page.visible("#dayBack")


@pytest.mark.req("WEB-13")
def test_arrows_skip_days_with_no_images(page):
    page.open("from=2021-02-28", library="busy")
    drawer(page)
    page.el("#dayOn").click()
    assert dates(page) == ["03/06/2021"]
    page.el("#dayBack").click()
    assert dates(page) == ["02/12/2021"]
    page.el("#dayBack").click()
    page.wait_count("50 / 144")
    assert dates(page) == ["02/11/2021"]
    assert page.el("#dayBack").get_attribute("title") == "The next earlier day with images"


@pytest.mark.req("WEB-13")
def test_arrows_stop_at_the_first_and_last_days(page):
    page.open("from=2021-02-03", library="busy")
    drawer(page)
    page.el("#dayBack").click()
    assert dates(page) == ["01/31/2021"]
    assert not page.el("#dayBack").is_enabled()
    assert page.el("#dayBack").get_attribute("title") == "No earlier day with images"
    page.el("#dayBack").click()
    assert dates(page) == ["01/31/2021"]
    # The test library's own images come last, added the day it was built
    set_input(page, "dateFrom", "03/06/2021")
    page.el("#dayOn").click()
    assert dates(page) == [built_day(page).strftime("%m/%d/%Y")]
    assert not page.el("#dayOn").is_enabled()
    assert page.el("#dayBack").is_enabled()


@pytest.mark.req("WEB-13")
def test_arrows_move_a_range_to_the_next_day_with_images(page):
    # From each end: `to` going on, `from` going back, keeping the span
    page.open("from=2021-02-03&to=2021-02-10", library="busy")
    drawer(page)
    page.wait_count("26 / 144")
    page.el("#dayOn").click()
    page.wait_count("75 / 144")
    assert dates(page) == ["02/04/2021", "02/11/2021"]
    page.el("#dayBack").click()
    page.el("#dayBack").click()
    page.wait_count("3 / 144")
    assert dates(page) == ["01/31/2021", "02/07/2021"]
    assert not page.el("#dayBack").is_enabled()


@pytest.mark.req("WEB-13")
def test_arrows_count_days_as_the_calendar_does(page):
    # The busy library's own images are all GIFs, so PNGs have one day
    page.open("from=2021-02-10&type=png", library="busy")
    drawer(page)
    assert not page.el("#dayBack").is_enabled()
    page.el("#dayOn").click()
    assert dates(page) == [built_day(page).strftime("%m/%d/%Y")]
    assert not page.el("#dayOn").is_enabled()


@pytest.mark.req("WEB-13")
def test_calendar_shows_whole_weeks(page):
    busy_calendar(page)
    days = [d.get_attribute("data-day") for d in page.all("#calendar .day")]
    assert (days[0], days[-1], len(days)) == ("2021-01-31", "2021-03-06", 35)
    others = [d.get_attribute("data-day") for d in page.all("#calendar .day.other")]
    assert others == ["2021-01-31"] + [f"2021-03-0{n}" for n in range(1, 7)]
    # They have dots and can be chosen, as any other day
    assert dot(page, '[data-day="2021-03-06"]') > 0
    cal_day(page, "2021-03-06").click()
    page.wait_count("3 / 144")


@pytest.mark.req("WEB-13")
def test_calendar_dots_grow_to_fifty_images(page):
    busy_calendar(page, "from=2021-02-01")
    scale = page.el("#calendar .scale")
    assert scale.text.split() == ["Images:", "0", "1", "25", "50+"]
    marks = [dot(page, f"#calendar .scale span:nth-of-type({n})") for n in range(1, 5)]
    assert marks[0] == 0
    assert marks == sorted(set(marks))
    sizes = [dot(page, f'[data-day="2021-02-{d}"]') for d in ("02", "03", "10", "11", "12")]
    assert sizes == marks + marks[-1:]          # 0, 1, 25, 50 and 60 images
    assert cal_day(page, "2021-02-12").get_attribute("title") == "60 images"
    assert cal_day(page, "2021-02-03").get_attribute("title") == "1 image"


@pytest.mark.req("WEB-13")
def test_calendar_counts_only_images_passing_the_other_filters(page):
    day = built_day(opened(page))
    page.open(f"from={day}&tag=Meme")
    drawer(page)
    page.el("#calFrom").click()
    assert cal_day(page, day).get_attribute("title") == "2 images"
    assert "today" in cal_day(page, page.driver.execute_script(
        "return new Date().toLocaleDateString('sv')")).get_attribute("class")


@pytest.mark.req("WEB-13")
def test_calendar_steps_by_month_year_and_arrow_key(page):
    busy_calendar(page)
    title = "#calendar .months strong"
    for label, shows in [("Next month", "March 2021"), ("Next year", "March 2022"),
                         ("Previous month", "February 2022"), ("Previous year", "February 2021")]:
        page.el(f'#calendar [title="{label}"]').click()
        assert page.el(title).text == shows
    cal_day(page, "2021-02-10").send_keys(Keys.ARROW_DOWN)
    for _ in range(3):
        page.driver.switch_to.active_element.send_keys(Keys.ARROW_DOWN)
    page.driver.switch_to.active_element.send_keys(Keys.ARROW_RIGHT)
    assert page.el(title).text == "March 2021"
    page.driver.switch_to.active_element.send_keys(Keys.ENTER)
    assert dates(page) == ["03/11/2021"]


@pytest.mark.req("WEB-13", "WEB-12")
def test_calendar_closes_before_the_drawer(page):
    busy_calendar(page)
    ActionChains(page.driver).send_keys(Keys.ESCAPE).perform()
    assert not page.visible("#calendar")
    assert page.visible("#filterPop")
    page.el("#calFrom").click()
    page.el("#filterSummary").click()
    assert not page.visible("#calendar")
    assert page.visible("#filterPop")
    ActionChains(page.driver).send_keys(Keys.ESCAPE).perform()
    assert not page.visible("#filterPop")


# --- WEB-14 file size filter ---------------------------------------------

@pytest.mark.req("WEB-14", "WEB-16")
def test_labels_say_file_size_not_pixels(page):
    opened(page)
    drawer(page)
    assert page.el("#sizeMin").get_attribute("title").startswith("Smallest file size, eg 200kb")
    assert page.el("#sizeMax").get_attribute("title").startswith("Largest file size, eg 200kb")
    for value, label in (("size-desc", "Largest file"), ("size-asc", "Smallest file")):
        assert page.el(f'#sortSel option[value="{value}"]').text == label


@pytest.mark.req("WEB-12", "WEB-13")
def test_a_date_range_fits_on_one_line(page):
    opened(page)
    drawer(page)
    set_input(page, "dateFrom", "02/01/2021")
    page.el("#addTo").click()
    tops = {page.el(f"#{i}").rect["y"] for i in ("dayBack", "dayOn")}
    assert len(tops) == 1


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
def test_type_lists_kinds_then_their_suffixes_alphabetically(page):
    opened(page)
    options = [(o.get_attribute("value"), o.get_attribute("textContent"))
               for o in Select(page.el("#typeSel")).options]
    assert options == [("", "All types"), ("images", "All images"), ("png", "\u2003\u2003png"),
                       ("video", "All video"), ("gif", "\u2003\u2003gif")]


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
    assert [r.text for r in page.all("#urlNoteBody tr")] == ["type=jpg no files of this type"]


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
