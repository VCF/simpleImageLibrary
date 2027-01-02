"""WebSIL tests: text filters, typed in the filter box (WEB-47).

The test library (see conftest.py) holds three images:
  plasma.png       Animal/Dog        named 'Spotted dog' (Spotted dog~2)
  animated.gif     Meme              named 'spotted dog' (spotted dog~1)
  transparent.png  Animal/Cat, Meme  no name
The audio library adds artists and albums: see AUDIO_MANIFEST.
"""

import pytest
from selenium.webdriver.common.action_chains import ActionChains
from selenium.webdriver.common.keys import Keys

from test_audio import open_audio
from test_gather import open_tree, toast_text, tree_click
from test_settings import address

pytestmark = pytest.mark.req("WEB-47")


def offered(page, text):
    """Type text in the filter box, replacing any there, and read its list.

    Args:
        page: The WebSIL fixture, opened.
        text: What to type, not empty.

    Returns:
        list[list]: Each row's [name, note, marked], eg
        ['Text Match: dog', '2', False]; [] if no list is shown.
    """
    box = page.el("#filterInput")
    box.send_keys(Keys.CONTROL, "a")
    box.send_keys(text)
    return page.driver.execute_script(
        "const list = document.getElementById('complete');"
        "return list.hidden ? [] : [...list.children].map((r) =>"
        " [...[...r.children].map((s) => s.textContent),"
        " r.getAttribute('aria-selected') === 'true'])")


def matches(page, text):
    """How many files the text match offered for some text finds.

    Args:
        page: The WebSIL fixture, opened.
        text: What to type.

    Returns:
        int
    """
    name, note, _ = offered(page, text)[0]
    assert name.startswith("Text Match: ")
    return int(note)


def add_text(page, text):
    """Filter by text: type it, and click its text match.

    Args:
        page: The WebSIL fixture, opened.
        text: What to type, eg '!~dog'.

    Returns:
        None
    """
    assert offered(page, text)[0][0].startswith("Text Match: ")
    page.el("#complete > div").click()
    assert page.el("#filterInput").get_attribute("value") == ""
    assert not page.visible("#complete")


def ids(page):
    """Every file's ID, in the data's order.

    Args:
        page: The WebSIL fixture, opened.

    Returns:
        list[str]
    """
    return page.driver.execute_script("return window.SIL_DATA.images.map((i) => i[0])")


# --- the list ------------------------------------------------------------

def test_the_text_match_is_first_but_the_first_tag_is_marked(page):
    page.open()
    assert offered(page, "dog") == [["Text Match: dog", "2", False], ["Animal/Dog", "1", True]]
    page.el("#filterInput").send_keys(Keys.ENTER)
    assert page.chips() == ["Animal/Dog"]


def test_up_reaches_the_text_match(page):
    page.open()
    offered(page, "dog")
    page.el("#filterInput").send_keys(Keys.ARROW_UP, Keys.ENTER)
    assert page.chips() == ['"dog"']
    page.wait_count("2 / 3")


@pytest.mark.parametrize("pick", [Keys.ENTER, Keys.TAB])
def test_the_text_match_is_marked_when_nothing_else_is_offered(page, pick):
    page.open()
    assert offered(page, "spotted") == [["Text Match: spotted", "2", True]]
    page.el("#filterInput").send_keys(pick)
    assert page.chips() == ['"spotted"']
    page.wait_count("2 / 3")


def test_text_matching_nothing_is_offered_with_0(page):
    page.open()
    assert offered(page, "blah blah") == [["Text Match: blah blah", "0", True]]
    page.el("#filterInput").send_keys(Keys.ENTER)
    page.wait_count("0 / 3")


def test_a_pattern_is_marked_and_the_text_match_takes_its_stars_as_text(page):
    page.open()
    assert offered(page, "*dog*") == [
        ["Text Match: *dog*", "0", False], ["*dog*", "pattern, 1 image", True]]


def test_after_equals_no_text_match_is_offered(page):
    page.open()
    assert offered(page, "=dog") == [["=Animal/Dog", "1", True]]
    assert offered(page, "!=dog") == [["!=Animal/Dog", "1", True]]


@pytest.mark.parametrize("typed", ["~", "!", "!~", "~!", " ~ "])
def test_signs_alone_offer_nothing(page, typed):
    page.open()
    assert offered(page, typed) == []


def test_a_tag_box_offers_no_text_match(page):
    page.open()
    ActionChains(page.driver).context_click(page.el("#grid .tile")).perform()
    page.wait(lambda d: page.el("#tmInput").is_displayed())
    page.el("#tmInput").send_keys("dog")
    page.wait(lambda d: page.visible("#complete"))
    assert not page.all("#complete .text")
    assert "Text Match" not in page.el("#complete").text


# --- what matches --------------------------------------------------------

@pytest.mark.parametrize("typed, count", [
    ("POTTED", 2),
    ("  dog  ", 2),
    ("spotted dog", 2),
    ("spotted  dog", 0),
    ("dog spotted", 0),
    ("dog~2", 1),
    ("s.*d", 0),
    ("meme", 0),
])
def test_names_hold_the_text_anywhere_in_any_case(page, typed, count):
    page.open()
    assert matches(page, typed) == count


def test_accents_count(page):
    page.open(library="percent")
    assert matches(page, "CAFÉ") == 1
    # The accent as a character of its own, as some systems type it
    assert matches(page, "cafe\u0301") == 1
    assert matches(page, "cafe") == 0


def test_ids_match_text_of_4_or_more_hex_digits(page):
    page.open()
    every = ids(page)
    part = every[0][10:14]
    assert matches(page, part.upper()) == sum(part in i for i in every) >= 1
    assert matches(page, every[0]) == 1
    # Too short to say which ID, though every ID holds some digit
    assert matches(page, every[0][10:13]) == 0
    # Not all hex
    assert matches(page, part + "g") == 0


@pytest.mark.parametrize("typed, count", [
    ("blue", 1),
    ("the band", 2),
    ("first alb", 2),
    ("solo", 1),
    ("music", 0),
    ("~music", 3),
])
def test_audio_matches_its_title_artist_and_album(page, typed, count):
    open_audio(page)
    assert matches(page, typed) == count


def test_audio_matches_its_album_artist(page):
    # See ALBUMS in conftest.py: Abe Two is by Guest, its album artist Abe
    open_audio(page, library="albums")
    assert matches(page, "guest") == 1
    assert matches(page, "abe") == 3


def test_audio_matches_its_title_where_its_name_differs(page):
    # Named Zz Alto, titled Alto; and a name of its own still counts
    open_audio(page, library="albums")
    assert matches(page, "zz alto") == 1
    assert matches(page, "alto") == 1


@pytest.mark.parametrize("typed, count", [
    ("~dog", 2),
    ("~cat", 1),
    ("~al/do", 1),
    ("~animal", 2),
    ("~funny", 0),
    ("~doge", 0),
])
def test_tilde_searches_whole_tag_paths_too(page, typed, count):
    # Funny is a LINK alias of Meme, and Doge a REMAP source: not searched
    page.open()
    assert offered(page, typed) == [["Text Match: " + typed, str(count), True]]


def test_a_second_sign_is_text(page):
    page.open()
    assert offered(page, "~~2") == [["Text Match: ~~2", "1", True]]
    add_text(page, "~~2")
    assert page.chips() == ['~"~2"']
    page.wait_count("1 / 3")


# --- filters and chips ---------------------------------------------------

@pytest.mark.parametrize("typed, chip, cls, count", [
    ("dog", '"dog"', "text", "2 / 3"),
    ("~cat", '~"cat"', "text", "1 / 3"),
    ("!dog", '!"dog"', "not", "1 / 3"),
    ("!~meme", '!~"meme"', "not", "1 / 3"),
    ("~!meme", '!~"meme"', "not", "1 / 3"),
])
def test_a_text_filter_is_a_chip(page, typed, chip, cls, count):
    page.open()
    add_text(page, typed)
    assert page.chips() == [chip]
    assert page.el("#filterChips .chip").get_attribute("class") == "chip " + cls
    page.wait_count(count)
    page.el("#filterChips .chip button").click()
    assert page.chips() == []
    page.wait_count("3")


def test_every_text_filter_must_match_beside_the_other_filters(page):
    page.open()
    add_text(page, "spotted")
    add_text(page, "~meme")
    page.wait_count("1 / 3")
    page.open("tag=!Meme&type=png")
    add_text(page, "dog")
    page.wait_count("1 / 3")
    add_text(page, "!spotted")
    page.wait_count("0 / 3")
    assert page.chips() == ["!Meme", '"dog"', '!"spotted"']


def test_the_same_text_replaces_its_filter(page):
    page.open()
    add_text(page, "dog")
    add_text(page, "!DOG")
    assert page.chips() == ['!"DOG"']
    page.wait_count("1 / 3")
    add_text(page, "~dog")
    assert page.chips() == ['~"dog"']
    page.wait_count("2 / 3")


@pytest.mark.parametrize("theme", ["dark", "light"])
def test_text_has_a_color_of_its_own(page, theme):
    page.open("tag=Meme")
    page.driver.execute_script("document.documentElement.dataset.theme = arguments[0]", theme)
    add_text(page, "dog")
    offered(page, "dog")
    colors = page.driver.execute_script(
        "const s = getComputedStyle(document.documentElement);"
        "return ['--match', '--accent', '--exclude', '--pending', '--op', '--field', '--see',"
        " '--ink']"
        ".map((v) => s.getPropertyValue(v).trim().toLowerCase())")
    assert all(colors) and colors[0] not in colors[1:]
    row, chip, tag = page.driver.execute_script(
        "return ['#complete .text', '#filterChips .chip.text', '#filterChips .chip:not(.text)']"
        ".map((s) => getComputedStyle(document.querySelector(s)).color)")
    assert row == chip != tag


# --- removing them, and the tag tree -------------------------------------

@pytest.mark.req("WEB-19")
def test_backspace_removes_text_filters_first(page):
    page.open("tag=Animal&tag=!Meme")
    add_text(page, "dog")
    add_text(page, "!blah")
    box = page.el("#filterInput")
    for left in (["Animal", "!Meme", '"dog"'], ["Animal", "!Meme"], ["Animal"], []):
        box.send_keys(Keys.BACKSPACE)
        assert page.chips() == left


@pytest.mark.req("WEB-19")
def test_the_eraser_clears_text_filters(page):
    page.open("type=png")
    assert not page.visible("#eraseBtn")
    add_text(page, "dog")
    page.wait_count("1 / 3")
    page.el("#eraseBtn").click()
    assert page.chips() == []
    page.wait_count("2 / 3")
    assert not page.visible("#eraseBtn")


@pytest.mark.req("WEB-12")
def test_reset_filters_clears_text_filters(page):
    page.open()
    add_text(page, "dog")
    page.el("#filterBtn").click()
    page.el("#resetBtn").click()
    assert page.chips() == []
    page.wait_count("3")


@pytest.mark.req("WEB-22")
def test_a_tag_tree_click_keeps_text_filters(page):
    open_tree(page, "tag=Meme&tag=Animal/Cat")
    add_text(page, "dog")
    page.wait_count("0 / 3")
    tree_click(page, "animal")
    assert page.chips() == ["Animal", '"dog"']
    page.wait_count("1 / 3")
    page.wait(lambda d: toast_text(page))
    assert toast_text(page).startswith("Replaced Meme, Animal/Cat")
    page.el("#toast button").click()
    assert page.chips() == ["Meme", "Animal/Cat", '"dog"']


# --- the page's address, and the help ------------------------------------

@pytest.mark.req("WEB-20")
@pytest.mark.parametrize("settings, chips, count", [
    ("text=dog", ['"dog"'], "2 / 3"),
    ("TEXT=Spotted+dog", ['"Spotted dog"'], "2 / 3"),
    ("text=~cat", ['~"cat"'], "1 / 3"),
    ("text=~!meme", ['!~"meme"'], "1 / 3"),
    ("text=spotted&text=~meme&tag=!Animal", ["!Animal", '"spotted"', '~"meme"'], "1 / 3"),
    ("text=dog&text=!DOG", ['!"DOG"'], "1 / 3"),
    # Named as text, so not an exact tag
    ("text=%3Ddog", ['"=dog"'], "0 / 3"),
])
def test_text_filters_in_the_address(page, settings, chips, count):
    page.open(settings)
    page.wait_count(count)
    assert page.chips() == chips
    assert not page.visible("#urlNote")


@pytest.mark.req("WEB-20")
def test_the_bookmark_button_writes_text_filters(page):
    page.open("tag=Meme&type=gif")
    for typed in ("spotted dog", "~!cat", "~~2", "a&b=c+d%"):
        add_text(page, typed)
    chips = ["Meme", '"spotted dog"', '!~"cat"', '~"~2"', '"a&b=c+d%"']
    assert page.chips() == chips
    settings = address(page)
    assert settings == ("tag=Meme&text=spotted%20dog&text=!~cat&text=~~2"
                        "&text=a%26b%3Dc%2Bd%25&type=gif")
    # Loaded afresh, it gives the same filters, and the same address
    page.open(settings)
    assert page.chips() == chips
    assert address(page) == settings


@pytest.mark.req("WEB-20")
def test_editing_the_address_replaces_text_filters(page):
    page.open("text=dog")
    page.wait_count("2 / 3")
    page.driver.execute_script("location.hash = 'text=!dog'")
    page.wait_count("1 / 3")
    assert page.chips() == ['!"dog"']
    page.driver.execute_script("location.hash = 'tag=Meme'")
    page.wait_count("2 / 3")
    assert page.chips() == ["Meme"]


@pytest.mark.req("WEB-20")
@pytest.mark.parametrize("setting", ["text=", "text", "text=!~", "text=+"])
def test_an_address_with_no_text_is_listed(page, setting):
    page.open(setting)
    page.wait_count("3")
    assert page.chips() == []
    assert [r.text for r in page.all("#urlNoteBody tr")] == [setting + " no text given"]


def test_the_filter_help_covers_text_matches(page):
    page.open()
    page.el("#filterHelpBtn").click()
    text = page.el("#filterHelp").text
    for part in ("Text Match", "~dog", "!~dog", "album artist", "file IDs",
                 "every tag and text filter", "Pinned tags are included",
                 "pin or unpin the tag", '"big dog"', '~"al/do"'):
        assert part in text
