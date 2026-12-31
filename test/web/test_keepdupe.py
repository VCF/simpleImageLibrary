"""WebSIL tests: keeping one of several similar images (WEB-50).

Mostly in the keep library (conftest.py, SIMILAR and KEEP), whose files don't
exist, so its images are told apart by their place in its data (AT).
"""

import os
import shutil
import subprocess

import pytest
from selenium.webdriver.common.action_chains import ActionChains
from selenium.webdriver.common.keys import Keys

from conftest import PROJECT_ROOT
from test_audio import open_audio
from test_menu import open_menu, queued
from test_selection import modifier_click, toast_says
from test_tabs import Tabs, deafen, save_queue
from test_websil import image_hash, pending_manifest

pytestmark = pytest.mark.req("WEB-50")

AT = {"Doubt B": 0, "Duck Small": 1, "Lone Old": 2, "Crop A": 3, "Owl Old": 4, "Duck Mid": 5,
      "Tie B": 6, "Crop B": 7, "Duck Big": 8, "Owl New": 9, "Doubt A": 11, "Tie A": 12}
DUPE = "Check - Dupes"


def h(name):
    """The hash of an image of the keep library.

    Args:
        name: Its name in SIMILAR, even if KEEP takes that away.

    Returns:
        str
    """
    return "abc" + str(AT[name]).zfill(37)


def open_keep(page, settings="sort=similar"):
    """Open the keep library, and wait for its tiles.

    Args:
        page: The WebSIL fixture.
        settings: Address fragment without '#'.

    Returns:
        WebSIL: The page.
    """
    return open_audio(page, settings, library="keep")


def menu_on(page, name):
    """Open the context menu on an image's tile.

    Args:
        page: The WebSIL fixture, opened.
        name: Its name in SIMILAR.

    Returns:
        None
    """
    open_menu(page, page.el(f"#grid .tile img[src*='{h(name)}']"))


def keep(page, name):
    """Choose 'Keep this duplicate version' on an image's tile.

    Args:
        page: The WebSIL fixture, opened.
        name: Its name in SIMILAR.

    Returns:
        None
    """
    menu_on(page, name)
    page.el("#tmKeepBtn").click()


def asking(page):
    """Whether the dialog asking for a name is open.

    Args:
        page: The WebSIL fixture.

    Returns:
        bool
    """
    return page.el("#nameDlg").get_attribute("open") is not None


def queue(page):
    """The queue, by operation, in a form to compare.

    Args:
        page: The WebSIL fixture, opened.

    Returns:
        list[tuple]: ('TAG' or 'UNTAG', tags, hashes), ('NAME', name, hashes)
        or (operation, the image kept or None, hashes).
    """
    return [(p["op"], p["tags"] or p.get("name", p.get("to")), p["hashes"]) for p in queued(page)]


def operations(page):
    """The manifest's lines from its first operation, without comments.

    Args:
        page: The WebSIL fixture, opened.

    Returns:
        list[str]
    """
    lines = [n for n in pending_manifest(page) if n and not n.startswith("#")]
    return lines[lines.index("REMOVE"):]


# --- WEB-24 the option ------------------------------------------------------

@pytest.mark.req("WEB-24")
@pytest.mark.parametrize("settings, name, offered", [
    ("sort=similar", "Duck Mid", True),
    ("sort=similar", "Lone Old", False),
    ("sort=name", "Duck Mid", False),
    # Its only partner is hidden
    ("sort=similar&tag=Solo", "Crop B", False),
    # In a section by itself, but its partner is shown in another
    ("sort=similar&tag=Bird&layout=tags", "Owl New", True),
])
def test_it_is_offered_where_a_similar_image_is_shown(page, settings, name, offered):
    open_keep(page, settings)
    menu_on(page, name)
    assert page.visible("#tmKeep") is offered
    assert page.el("#tmKeep").is_displayed() is offered


@pytest.mark.req("WEB-24")
def test_it_is_just_above_the_heading(page):
    open_keep(page)
    menu_on(page, "Duck Mid")
    assert page.driver.execute_script(
        "return document.getElementById('tmKeep').nextElementSibling.id") == "tmHead"
    assert page.el("#tmKeepBtn").text == "Keep this duplicate version"


def test_the_question_mark_explains_it(page):
    open_keep(page)
    menu_on(page, "Duck Mid")
    ActionChains(page.driver).move_to_element(page.el("#tmKeepInfo")).perform()
    page.wait(lambda d: page.visible("#tooltip"))
    assert "in place of the 2 similar images" in page.el("#tooltip").text
    # It goes with the menu
    page.el("#tmInput").send_keys(Keys.ESCAPE)
    page.wait(lambda d: not page.visible("#tagMenu"))
    assert not page.visible("#tooltip")
    menu_on(page, "Owl New")
    ActionChains(page.driver).move_to_element(page.el("#tmKeepInfo")).perform()
    page.wait(lambda d: page.visible("#tooltip"))
    assert "in place of the similar image shown" in page.el("#tooltip").text


# --- What it queues ---------------------------------------------------------

def test_it_queues_tags_name_removal_and_untagging(page):
    open_keep(page)
    keep(page, "Owl Old")
    page.wait(lambda d: not page.visible("#tagMenu"))
    assert not asking(page)
    assert queue(page) == [
        ("REMOVE", h("Owl Old"), [h("Owl New")]),
        # Not Bird, which it has, nor the DUPETAG
        ("TAG", ["Bird/Night bird"], [h("Owl Old")]),
        ("NAME", "Owl New", [h("Owl Old")]),
        ("UNTAG", [DUPE], [h("Owl Old")])]
    assert toast_says(page, "Queued") == (
        "Queued: remove the similar image; add Bird/Night bird to this one; name it Owl New; "
        "remove Check - Dupes from it")
    assert operations(page) == [
        "REMOVE", "SOURCESTO=" + h("Owl Old"), h("Owl New"), "SOURCESTO=", "REMOVE=off"]


def test_nothing_reserved_nor_its_own_name_is_queued(page):
    open_keep(page)
    # The other is Untagged, and has no name
    keep(page, "Owl New")
    assert queue(page) == [
        ("REMOVE", h("Owl New"), [h("Owl Old")]), ("UNTAG", [DUPE], [h("Owl New")])]


def test_a_field_in_dupetag_matches_any_text(page):
    open_keep(page)
    # Crop A's own name comes first
    keep(page, "Crop A")
    page.wait(lambda d: asking(page))
    page.el("#nameDlg .primary").click()
    assert ("TAG", ["Solo"], [h("Crop A")]) in queue(page)
    assert [q for q in queue(page) if q[0] == "UNTAG"] == [
        ("UNTAG", [DUPE], [h("Crop A")]), ("UNTAG", ["Review/Some file"], [h("Crop A")])]
    page.driver.execute_script("localStorage.clear()")
    open_keep(page)
    keep(page, "Crop B")
    page.wait(lambda d: asking(page))
    page.el("#nameDlg .primary").click()
    assert not [q for q in queue(page) if q[0] == "TAG"]


def test_names_differing_in_case_are_one(page):
    open_keep(page)
    keep(page, "Tie A")
    assert not asking(page)
    assert "NAME" not in [q[0] for q in queue(page)]


def test_a_selection_doesn_t_change_what_is_kept(page):
    open_keep(page)
    for name in ("Owl Old", "Lone Old"):
        modifier_click(page, page.el(f"#grid .tile img[src*='{h(name)}']"), Keys.CONTROL)
    keep(page, "Owl Old")
    assert queue(page)[0] == ("REMOVE", h("Owl Old"), [h("Owl New")])
    assert h("Lone Old") not in str(queued(page))


@pytest.mark.req("WEB-04")
def test_it_works_in_the_full_window_view(page):
    open_keep(page)
    page.el(f"#grid .tile img[src*='{h('Owl New')}']").click()
    page.wait(lambda d: page.visible("#lightbox"))
    open_menu(page, page.el("#lbMedia"))
    page.el("#tmKeepBtn").click()
    assert queue(page)[0] == ("REMOVE", h("Owl New"), [h("Owl Old")])


def test_queued_changes_of_the_others_count_as_theirs(page):
    open_keep(page)
    save_queue(page, [
        {"op": "TAG", "tags": ["New tag", "By/@Title", "In/@FolderName"],
         "hashes": [h("Owl New")]},
        {"op": "UNTAG", "tags": ["Bird/Night bird"], "hashes": [h("Owl New")]},
        {"op": "NAME", "tags": [], "hashes": [h("Owl New")], "name": "Hoot owl"}])
    open_keep(page)
    keep(page, "Owl Old")
    new = queue(page)[3:]
    assert new[:3] == [
        ("REMOVE", h("Owl Old"), [h("Owl New")]),
        ("TAG", ["New tag"], [h("Owl Old")]),
        ("NAME", "Hoot owl", [h("Owl Old")])]
    toast_says(page, "Not copied: In/@FolderName, which only SIL can fill in")


def test_a_tag_queued_to_go_from_the_image_kept_is_not_given_back(page):
    open_keep(page)
    save_queue(page, [{"op": "UNTAG", "tags": ["Bird"], "hashes": [h("Owl New")]}])
    open_keep(page)
    keep(page, "Owl New")
    assert "TAG" not in [q[0] for q in queue(page)]


# --- Names ------------------------------------------------------------------

def test_it_asks_which_of_several_names(page):
    open_keep(page)
    keep(page, "Duck Mid")
    page.wait(lambda d: asking(page))
    assert queue(page) == []
    # It has none itself, so the largest file's is first
    assert [r.text for r in page.all("#nameList label")] == ["Duck Big", "Duck Small"]
    assert page.el("#nameList input:checked").get_attribute("value") == "Duck Big"
    page.all("#nameList input")[1].click()
    page.el("#nameDlg .primary").click()
    assert queue(page) == [
        ("REMOVE", h("Duck Mid"), [h("Duck Small"), h("Duck Big")]),
        ("TAG", ["Comics/Other thing"], [h("Duck Mid")]),
        ("NAME", "Duck Small", [h("Duck Mid")]),
        ("UNTAG", [DUPE], [h("Duck Mid")])]


def test_its_own_name_is_chosen_first_and_enter_takes_it(page):
    open_keep(page)
    keep(page, "Duck Small")
    page.wait(lambda d: asking(page))
    assert [r.text.split("\n") for r in page.all("#nameList label")] == [
        ["Duck Small", "this image's name"], ["Duck Big"]]
    page.driver.switch_to.active_element.send_keys(Keys.ENTER)
    page.wait(lambda d: not asking(page))
    assert [q[0] for q in queue(page)] == ["REMOVE", "TAG", "UNTAG"]


@pytest.mark.parametrize("way", ["button", "escape"])
def test_cancel_queues_nothing(page, way):
    open_keep(page)
    # One dialog's choice must not carry over to the next
    keep(page, "Crop A")
    page.wait(lambda d: asking(page))
    page.el("#nameDlg .primary").click()
    before = queue(page)
    keep(page, "Duck Mid")
    page.wait(lambda d: asking(page))
    if way == "button":
        page.el("#nameCancel").click()
    else:
        page.driver.switch_to.active_element.send_keys(Keys.ESCAPE)
    page.wait(lambda d: not asking(page))
    assert queue(page) == before


def test_a_name_just_typed_is_taken_without_asking(page):
    open_keep(page)
    menu_on(page, "Duck Mid")
    page.el("#tmName").send_keys("My  duck")
    page.el("#tmKeepBtn").click()
    assert not asking(page)
    assert ("NAME", "My duck", [h("Duck Mid")]) in queue(page)
    toast_says(page, "name it My duck")


def test_a_name_refused_leaves_the_menu_open(page):
    open_keep(page)
    menu_on(page, "Duck Mid")
    page.el("#tmName").send_keys("CON")
    page.el("#tmKeepBtn").click()
    toast_says(page, "Name not queued: Windows reserves")
    assert page.visible("#tagMenu")
    assert queue(page) == []


# --- Hidden images, and changes of mind -------------------------------------

def test_hidden_images_stay_and_so_does_the_dupetag(page):
    open_keep(page, "sort=similar&tag=Meme")
    keep(page, "Duck Mid")
    assert queue(page) == [
        ("REMOVE", h("Duck Mid"), [h("Duck Small")]),
        ("TAG", ["Comics/Other thing"], [h("Duck Mid")]),
        ("NAME", "Duck Small", [h("Duck Mid")])]
    toast_says(page, "1 more similar image is hidden by the filters, so not removed")


def test_another_image_can_be_kept_instead(page):
    open_keep(page)
    keep(page, "Duck Small")
    page.wait(lambda d: asking(page))
    page.el("#nameDlg .primary").click()
    keep(page, "Duck Big")
    page.wait(lambda d: asking(page))
    page.el("#nameDlg .primary").click()
    removals = [q for q in queue(page) if q[0] == "REMOVE"]
    assert [(to, sorted(hs)) for _, to, hs in removals] == [
        (h("Duck Big"), [h("Duck Small"), h("Duck Mid")])]
    toast_says(page, "keep this image, its removal unqueued; remove 2 similar images")
    keep(page, "Duck Big")
    page.wait(lambda d: asking(page))
    page.el("#nameDlg .primary").click()
    toast_says(page, "Already queued: keep this image")


def test_a_hidden_image_queued_already_follows_the_image_kept(page):
    open_keep(page)
    save_queue(page, [{"op": "REMOVE", "tags": [], "hashes": [h("Duck Big"), h("Lone Old")]}])
    open_keep(page, "sort=similar&tag=Meme")
    keep(page, "Duck Mid")
    assert [q for q in queue(page) if q[0] == "REMOVE"] == [
        ("REMOVE", None, [h("Lone Old")]),
        ("REMOVE", h("Duck Mid"), [h("Duck Small"), h("Duck Big")])]
    # All are leaving, so the cluster is settled
    assert ("UNTAG", [DUPE], [h("Duck Mid")]) in queue(page)


@pytest.mark.req("WEB-23", "WEB-27")
def test_one_block_gives_each_image_kept_its_own(page):
    open_keep(page)
    save_queue(page, [{"op": "REMOVE", "tags": [], "hashes": [h("Lone Old")]}])
    open_keep(page)
    keep(page, "Owl New")
    keep(page, "Tie A")
    assert operations(page) == [
        "REMOVE", h("Lone Old"), "SOURCESTO=" + h("Owl New"), h("Owl Old"),
        "SOURCESTO=" + h("Tie A"), h("Tie B"), "SOURCESTO=", "REMOVE=off"]
    # Kept through a reload
    open_keep(page)
    assert "SOURCESTO=" + h("Tie A") in operations(page)


@pytest.mark.req("WEB-27")
@pytest.mark.parametrize("op", ["REMOVE", "MOVE"])
def test_no_sources_go_to_an_image_that_leaves_too(page, op):
    open_keep(page)
    save_queue(page, [
        {"op": "REMOVE", "tags": [], "hashes": [h("Owl Old")], "to": h("Owl New")},
        {"op": op, "tags": [], "hashes": [h("Owl New")]}])
    open_keep(page)
    lines = pending_manifest(page)
    assert h("Owl Old") in lines
    assert not [n for n in lines if "SOURCESTO" in n]


def test_an_image_being_moved_is_not_removed_as_well(page):
    open_keep(page)
    save_queue(page, [{"op": "MOVE", "tags": [], "hashes": [h("Owl Old")]}])
    open_keep(page)
    keep(page, "Owl New")
    assert queue(page)[1:] == [("UNTAG", [DUPE], [h("Owl New")])]


# --- WEB-48 several tabs ----------------------------------------------------

@pytest.mark.req("WEB-48", "TECH-03")
def test_a_stale_tab_changes_its_mind_without_losing_the_rest(page):
    tabs = Tabs(page)
    open_keep(page)
    deafen(page)
    tabs.add()
    open_keep(page)
    keep(page, "Owl New")
    keep(page, "Tie A")
    tabs.to(0)
    keep(page, "Owl Old")
    assert sorted(q for q in queue(page) if q[0] == "REMOVE") == [
        ("REMOVE", h("Owl Old"), [h("Owl New")]), ("REMOVE", h("Tie A"), [h("Tie B")])]
    assert tabs.close() == []


# --- Run by SIL -------------------------------------------------------------

@pytest.mark.req("REQ-11", "WEB-27")
def test_sil_runs_what_it_queues(page, site):
    lib = site / "keep  real"
    shutil.copytree(site / "lib", lib, symlinks=True)
    env = dict(os.environ, HOME=str(site / "home"))
    env.pop("SIL_LIBRARY", None)

    def sil(*args):
        subprocess.run([PROJECT_ROOT / "sil", f"LIBRARY={lib}", "BUILDWEB", *args],
                       cwd=site, env=env, check=True, capture_output=True)

    page.open()
    page.wait_count("3")
    dog, cat = image_hash(page, "Animal/Dog"), image_hash(page, "Animal/Cat")
    (lib / "images" / "dupePairs.txt").write_text(f"{min(dog, cat)} {max(dog, cat)} PSNR 40.0\n")
    sil("TAG=Check - Potential Duplicates", dog, cat)
    try:
        open_audio(page, "sort=similar", library="keep  real")
        open_menu(page, page.el(f"#grid .tile img[src*='{cat}']"))
        page.el("#tmKeepBtn").click()
        manifest = site / "keep  m.txt"
        manifest.write_text("\n".join(pending_manifest(page)) + "\n")
        sil(manifest)
        open_audio(page, "", library="keep  real")
        page.wait_count("2")
        assert queue(page) == []
        row = page.driver.execute_script(
            "const d = window.SIL_DATA, i = d.images.find((r) => r[0] === arguments[0]);"
            "return [i[4].map((n) => d.tags[n]).sort(), i[5]];", cat)
        assert row[0] == ["Animal/Cat", "Animal/Dog", "Meme"]
        assert row[1].startswith("Spotted dog")
        sources = "".join(f.read_text() for f in (lib / "images").glob("*ources*"))
        assert "plasma.png" in sources and dog not in sources
    finally:
        shutil.rmtree(lib)
