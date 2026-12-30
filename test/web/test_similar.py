"""WebSIL tests: the Similar sort (WEB-49).

Mostly in the similar library (conftest.py, SIMILAR), whose images have a name
alone, as their files don't exist. The test library has no pairs.
"""

import pytest
from selenium.webdriver.common.keys import Keys

from test_audio import names, open_audio, pick_sort
from test_settings import address

pytestmark = pytest.mark.req("WEB-49")

OWLS = ["Owl New", "Owl Old"]
DUCKS = ["Duck Big", "Duck Mid", "Duck Small"]
CROPS = ["Crop A", "Crop B"]
TIES = ["Tie A", "Tie B"]
DOUBTS = ["Doubt A", "Doubt B"]
LONE = ["Lone New", "Lone Old"]


def open_similar(page, settings="sort=similar", library="similar"):
    """Open a library with pairs, and wait for its tiles.

    Args:
        page: The WebSIL fixture.
        settings: Address fragment without '#'.
        library: 'similar' or 'albums similar'.

    Returns:
        WebSIL: The page.
    """
    return open_audio(page, settings, library=library)


def bars(page):
    """The cluster bars, as the clusters they mark.

    Args:
        page: The WebSIL fixture, opened.

    Returns:
        list[tuple[str, list[str]]]: Each cluster's color, 'A' or 'B', and its
        images' names, in grid order. Fails if a bar's ends are wrong.
    """
    tiles = page.driver.execute_script(
        "return [...document.querySelectorAll('#grid .tile')].map((t) => {"
        " const b = t.querySelector('.clusbar');"
        " return [t.title.split('\\n')[0], b && [...b.classList]]; })")
    found, is_open = [], False
    for name, classes in tiles:
        if classes is None:
            assert not is_open
            continue
        color = "B" if "other" in classes else "A"
        assert is_open != ("first" in classes)
        if not is_open:
            found.append((color, []))
        assert found[-1][0] == color
        found[-1][1].append(name)
        is_open = "last" not in classes
    assert not is_open
    return found


# --- WEB-16, WEB-20 choosing it ---------------------------------------------

@pytest.mark.req("WEB-16", "WEB-20")
@pytest.mark.parametrize("sort, order", [
    # Tied clusters, files of one size, and files in no cluster are in the
    # order of the sort beneath
    ("similar", OWLS + DUCKS + CROPS + TIES + DOUBTS + LONE),
    ("similar,newest", OWLS + DUCKS + CROPS + TIES + DOUBTS + LONE),
    ("Similar, Oldest", OWLS[::-1] + DUCKS + CROPS + DOUBTS + TIES + LONE[::-1]),
    ("similar,name", OWLS + DUCKS + CROPS + DOUBTS + TIES + LONE),
    ("similar,largest", OWLS[::-1] + DUCKS + CROPS + DOUBTS + TIES + LONE[::-1]),
    ("similar,smallest", OWLS[::-1] + DUCKS + CROPS + TIES + DOUBTS + LONE),
])
def test_similar_puts_clusters_first_surest_and_closest_leading(page, sort, order):
    open_similar(page, f"sort={sort}")
    assert not page.visible("#urlNote")
    assert names(page) == order


@pytest.mark.req("WEB-16", "WEB-20")
def test_the_address_remembers_the_sort_under_similar(page):
    open_similar(page, "")
    for under, written in [("name", "sort=similar,name"), ("random", "sort=similar,random"),
                           ("date-desc", "sort=similar")]:
        pick_sort(page, under)
        pick_sort(page, "similar")
        assert address(page) == written


@pytest.mark.req("WEB-12", "WEB-16")
def test_reset_filters_returns_similar_to_newest(page):
    open_similar(page, "sort=similar,name")
    page.el("#filterBtn").click()
    page.el("#resetBtn").click()
    assert address(page) == ""
    assert bars(page) == []
    # Nor is the old sort left beneath
    pick_sort(page, "similar")
    assert address(page) == "sort=similar"


@pytest.mark.req("WEB-16")
def test_similar_over_random_keeps_the_shuffle(page):
    open_similar(page, "")
    # Several shuffles, as a wrong order would match some by chance
    for _ in range(6):
        pick_sort(page, "random")
        page.wait(lambda d: page.visible("#shuffleBtn"))
        shuffled = names(page)
        pick_sort(page, "similar")
        page.wait(lambda d: not page.visible("#shuffleBtn"))
        order = names(page)
        assert sorted(order[:2]) == OWLS
        assert order[:2] == [n for n in shuffled if n in OWLS]
        assert order[-2:] == [n for n in shuffled if n in LONE]


@pytest.mark.req("WEB-16")
def test_similar_and_album_keep_the_sort_beneath_each_other(page):
    open_similar(page, "sort=name", library="albums similar")
    pick_sort(page, "album")
    assert bars(page) == []
    pick_sort(page, "similar")
    assert address(page) == "sort=similar,name"
    # Banana is the smaller file; then all the audio, by name
    assert names(page)[:3] == ["Apple", "Banana", "Abe One"]
    pick_sort(page, "album")
    assert address(page) == "sort=album,name"


@pytest.mark.req("WEB-16", "WEB-20")
@pytest.mark.parametrize("sort", [
    "similar,sideways", "similar,similar", "similar,album", "similar,name,oldest"])
def test_an_unusable_sort_under_similar_is_listed(page, sort):
    open_similar(page, f"sort={sort}", library="albums similar")
    assert [r.text for r in page.all("#urlNoteBody tr")] == [
        f"sort={sort} similar may be followed by one of newest, oldest, name, "
        "largest, smallest, random"]
    assert page.el("#sortSel").get_attribute("value") == "date-desc"


@pytest.mark.req("WEB-16", "WEB-20")
def test_similar_is_not_offered_without_pairs(page):
    page.open("sort=similar")
    page.wait_count("3")
    assert [r.text for r in page.all("#urlNoteBody tr")] == [
        "sort=similar no pairs of similar images recorded to sort by"]
    assert page.all("#sortSel option[value=similar]") == []
    assert page.el("#sortSel").get_attribute("value") == "date-desc"


def test_data_from_an_older_sil_has_no_similar_sort(page):
    # The library `old similar` is as an older SIL built it, without pairs
    page.open("sort=similar", library="old similar")
    page.wait_count("3")
    assert page.driver.execute_script("return 'pairs' in window.SIL_DATA") is False
    assert page.all("#sortSel option[value=similar]") == []


# --- Clusters, and their marks ----------------------------------------------

def test_neighbouring_clusters_are_marked_apart(page):
    open_similar(page)
    assert bars(page) == [("A", OWLS), ("B", DUCKS), ("A", CROPS), ("B", TIES), ("A", DOUBTS)]
    colors = page.driver.execute_script(
        "return [...document.querySelectorAll('#grid .clusbar')]"
        ".map((b) => getComputedStyle(b).backgroundColor)")
    assert len(set(colors)) == 2
    pick_sort(page, "name")
    page.wait(lambda d: not page.all("#grid .clusbar"))


def test_a_bar_covers_neither_the_picture_nor_the_other_marks(page):
    open_similar(page)
    page.driver.execute_script(
        "document.querySelector('#grid .tile').classList.add('sel', 'pend')")
    box = page.driver.execute_script("""
        const t = document.querySelector('#grid .tile');
        const y = (css) => {
          const r = t.querySelector(css).getBoundingClientRect();
          return [r.top, r.bottom];
        };
        return { tile: t.getBoundingClientRect().bottom, bar: y('.clusbar'), img: y('img'),
          kind: y('.kind'), check: y('.check'), dot: y('.pdot') };""")
    for mark in ("img", "kind", "check", "dot"):
        assert box[mark][1] <= box["bar"][0], mark
    # Tall enough for its text, clear of the 3px outline of a selected tile
    assert box["tile"] - box["bar"][0] >= 14


def scores(page):
    """The score on each cluster bar.

    Args:
        page: The WebSIL fixture, opened.

    Returns:
        dict[str, str]: Image name to the text of its bar.
    """
    return dict(page.driver.execute_script(
        "return [...document.querySelectorAll('#grid .clustered')].map((t) =>"
        " [t.title.split('\\n')[0], t.querySelector('.clusbar').textContent])"))


def test_each_bar_gives_the_score_of_its_image_s_surest_pair(page):
    open_similar(page)
    assert scores(page) == {
        "Owl New": "PSNR 45.0 dB", "Owl Old": "PSNR 45.0 dB",
        # Mid has a fingerprint pair too, with Small
        "Duck Big": "PSNR 30.0 dB", "Duck Mid": "PSNR 30.0 dB",
        "Duck Small": "Fingerprint 99.0%",
        "Crop A": "Crop 80.0%", "Crop B": "Crop 80.0%",
        "Tie A": "Fingerprint 95.0%", "Tie B": "Fingerprint 95.0%",
        "Doubt A": "Fingerprint 95.0%", "Doubt B": "Fingerprint 95.0%"}


@pytest.mark.parametrize("settings, expected", [
    # Mid's surest pair is with Big, which the filter hides
    ("tag=Meme", {"Duck Mid": "Fingerprint 99.0%", "Duck Small": "Fingerprint 99.0%"}),
    # Joined only through Mid, so with no score of their own
    ("text=!mid&text=duck", {"Duck Big": "", "Duck Small": ""}),
])
def test_a_bar_s_score_is_with_an_image_shown_beside_it(page, settings, expected):
    open_similar(page, "sort=similar&" + settings)
    assert scores(page) == expected


@pytest.mark.req("WEB-03")
def test_the_tooltip_lists_every_pair_in_similar_sort_only(page):
    open_similar(page)
    tip = ("return [...document.querySelectorAll('#grid .tile')]"
           ".find((t) => t.title.startsWith('Duck Mid')).title")
    assert page.driver.execute_script(tip).split("\n")[-2:] == [
        "PSNR 30.0 dB: Duck Big", "Fingerprint 99.0%: Duck Small"]
    pick_sort(page, "name")
    page.wait(lambda d: "PSNR" not in d.execute_script(tip))


@pytest.mark.req("WEB-05")
def test_the_extended_info_line_lists_pairs_in_any_sort(page):
    open_similar(page, "sort=name&text=crop")
    page.el("#grid .tile").click()
    page.wait(lambda d: page.visible("#lightbox"))
    assert page.all("#lbCaption .alike") == []
    page.el("body").send_keys("i")
    page.wait(lambda d: page.all("#lbCaption .alike"))
    assert [e.text for e in page.all("#lbCaption .alike")] == [
        "Crop 80.0%: Crop B", "Fingerprint 99.0%: Crop B"]


@pytest.mark.parametrize("settings, order, clusters", [
    # Small and Mid stay together, though the filter hides Big
    ("tag=Meme", ["Duck Mid", "Duck Small"], [("A", ["Duck Mid", "Duck Small"])]),
    # Big and Small are a pair only through Mid, which the filter hides
    ("text=!mid&text=duck", ["Duck Big", "Duck Small"], [("A", ["Duck Big", "Duck Small"])]),
    # Alone, Crop B has nothing to compare with, so is with the others
    ("tag=Solo", ["Lone New", "Crop B"], []),
])
def test_filters_never_split_a_cluster(page, settings, order, clusters):
    open_similar(page, "sort=similar&" + settings)
    assert names(page) == order
    assert bars(page) == clusters


@pytest.mark.req("WEB-18")
def test_by_tag_each_section_gathers_its_own_clusters(page):
    open_similar(page, "sort=similar&layout=tags")
    heads = [h.text for h in page.all("#grid > .section")]
    assert heads == ["Bird (4)", "Meme (2)", "Solo (2)", "Untagged (6)"]
    assert names(page) == [
        *OWLS, "Duck Big", "Duck Mid",
        "Duck Mid", "Duck Small",
        "Lone New", "Crop B",
        *TIES, *DOUBTS, "Crop A", "Lone Old"]
    assert bars(page) == [
        ("A", OWLS), ("B", ["Duck Big", "Duck Mid"]), ("A", ["Duck Mid", "Duck Small"]),
        ("A", TIES), ("B", DOUBTS)]


@pytest.mark.req("WEB-04")
def test_the_full_window_view_steps_through_clusters(page):
    open_similar(page)
    page.el("#grid .tile").click()
    page.wait(lambda d: page.visible("#lightbox"))
    for name in (OWLS + DUCKS)[:4]:
        page.wait(lambda d: name in page.el("#lightbox").text)
        page.el("body").send_keys(Keys.ARROW_RIGHT)
