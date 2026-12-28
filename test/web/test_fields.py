"""WebSIL in a real browser: field tags (WEB-33), queued as the rule SIL
fills in per file, with the page's preview of each file's value.

The audio library (see conftest.py, AUDIO_MANIFEST) holds, in Newest order,
Zed (zed.ogg: Solo, no album), Alpha (alpha.flac: The Band, First Album,
disc 1/2, track 1, composer Ann  O'Brien/Smith), Blue Song (blue  song.mp3:
The Band, First Album, track 2, 1999) and plasma.png (Animal/Dog). Every
audio file is tagged Music, and has its automatic tags (TAG-07), eg
Audio/The Band/First Album.
"""

import json
import os
import re
import shutil
import subprocess
import uuid

import pytest
from selenium.webdriver.common.keys import Keys

from conftest import PROJECT_ROOT

from test_audio import open_audio, tile
from test_audio_page import file_id, select
from test_menu import info_tag_button, info_tags, open_menu, queued, recent
from test_selection import toast_says, type_tags
from test_view import key
from test_websil import pending_manifest

pytestmark = pytest.mark.req("WEB-33")


def rows(page):
    """The autocomplete's rows, as shown.

    Args:
        page: The WebSIL fixture, with the list open.

    Returns:
        list[tuple[str, str, bool]]: (name, note, dimmed), in order.
    """
    return [tuple(r) for r in page.driver.execute_script(
        "return [...document.querySelectorAll('#complete [role=option]')].map((r) =>"
        " [r.children[0].textContent, r.children[1].textContent, r.classList.contains('dim')])")]


def menu_type(page, title, text):
    """Open a file's context menu and type into its tag box.

    Args:
        page: The WebSIL fixture, opened.
        title: The file's tile title, eg 'Alpha'; '' for plasma.png.
        text: What to type.

    Returns:
        list[tuple[str, str, bool]]: The autocomplete's rows (rows).
    """
    open_menu(page, tile(page, title))
    page.el("#tmInput").send_keys(text)
    page.wait(lambda d: page.visible("#complete"))
    return rows(page)


def menu_queue(page, title, text):
    """Queue a field tag from a file's context menu, typed in full, with
    Enter on the first row.

    Args:
        page: The WebSIL fixture, opened.
        title: The file's tile title.
        text: The field tag.

    Returns:
        str: The first row's note, before it was picked.
    """
    note = menu_type(page, title, text)[0][1]
    page.el("#tmInput").send_keys(Keys.ENTER)
    page.wait(lambda d: not page.visible("#tagMenu"))
    return note


def preview(page, title, text):
    """The preview autocomplete gives a field tag for one file.

    Args:
        page: The WebSIL fixture, opened.
        title: The file's tile title.
        text: The field tag.

    Returns:
        str: The note, eg '→ Audio/The Band'.
    """
    note = menu_type(page, title, text)[0][1]
    page.el("#tmInput").send_keys(Keys.ESCAPE)
    key(page, Keys.ESCAPE)
    page.wait(lambda d: not page.visible("#tagMenu"))
    return note


def test_at_lists_the_fields_a_file_has_with_values_then_those_it_lacks(page):
    open_audio(page)
    listed = menu_type(page, "Alpha", "@")
    assert listed == [
        ("@Artist", "Artist: The Band", False),
        ("@Album", "Album: First Album", False),
        ("@Disc", "Disc: 1", False),
        ("@Track", "Track: 01", False),
        ("@Title", "Title: Alpha", False),
        # Cleaned as SIL will make it
        ("@Composer", "Composer: Ann OBrienSmith", False),
        ("@BaseName", "Base Name: filled in by SIL", False),
        ("@FolderName", "Folder Name: filled in by SIL", False),
        ("@DomainName", "Domain Name: filled in by SIL", False),
        ("@AlbumArtist", "Album Artist: none", True),
        ("@Genre", "Genre: none", True),
        ("@PublishedYear", "Published Year: none", True),
        ("@OriginalYear", "Original Year: none", True),
        ("@Source", "Source: none", True),
    ]
    # Narrowed by what is typed of the name
    page.el("#tmInput").send_keys("al")
    page.wait(lambda d: len(rows(page)) == 2)
    assert [r[0] for r in rows(page)] == ["@Album", "@AlbumArtist"]


def test_fields_no_target_file_supports_come_last_dimmed(page):
    open_audio(page)
    listed = menu_type(page, "", "@")
    assert listed[:3] == [("@BaseName", "Base Name: filled in by SIL", False),
                          ("@FolderName", "Folder Name: filled in by SIL", False),
                          ("@DomainName", "Domain Name: filled in by SIL", False)]
    assert listed[3] == ("@Artist", "Artist: audio only", True)
    assert all(dim for _, _, dim in listed[3:])


def test_for_several_files_each_field_gives_the_share_having_it(page):
    open_audio(page)
    for title in ("Zed", "Alpha", "Blue Song"):
        select(page, title)
    listed = dict((name, (note, dim)) for name, note, dim in menu_type(page, "Alpha", "@"))
    assert listed["@Artist"] == ("Artist 3/3", False)
    assert listed["@Album"] == ("Album 2/3", False)
    assert listed["@Genre"] == ("Genre 0/3", True)


def test_picking_a_field_completes_it_and_leaves_the_box_open(page):
    open_audio(page)
    menu_type(page, "Blue Song", "Audio/@ar")
    page.el("#tmInput").send_keys(Keys.ENTER)
    assert page.el("#tmInput").get_attribute("value") == "Audio/@Artist"
    assert page.visible("#tagMenu")
    # The field typed in full offers the field tag first
    page.wait(lambda d: rows(page)[0] == ("Audio/@Artist", "→ Audio/The Band", False))
    page.el("#tmInput").send_keys("/@alb")
    page.wait(lambda d: rows(page)[0][0] == "@Album")
    page.el("#tmInput").send_keys(Keys.ENTER)
    assert page.el("#tmInput").get_attribute("value") == "Audio/@Artist/@Album"
    page.el("#tmInput").send_keys(Keys.ENTER)
    page.wait(lambda d: not page.visible("#tagMenu"))
    toast_says(page, "Queued: add Audio/@Artist/@Album to this audio file")
    lines = pending_manifest(page)
    i = lines.index("TAG=Audio/@Artist/@Album")
    assert lines[i + 1] == file_id(page, "mp3")
    assert "# Tags with @ fields are filled in by SIL from each file, eg" in lines[:i]


def test_an_at_after_a_letter_lists_no_fields_and_is_refused(page):
    open_audio(page)
    assert menu_type(page, "Alpha", "Mr@Frog") == [
        ("Mr@Frog", "'Mr@Frog': '@' is a reserved character for extracted tags", False)]
    page.el("#tmInput").send_keys(Keys.ENTER)
    toast_says(page, "Not added: 'Mr@Frog': '@' is a reserved character for extracted tags")
    assert page.visible("#tagMenu")
    assert queued(page) == []


@pytest.mark.parametrize("text, fault", [
    ("Music/@Producer", "@Producer isn't a tag field"),
    ("@TPE1", "@TPE1 isn't a tag field. Did you mean @Artist?"),
    ("Rock|Pop", "'Rock|Pop': '|' is a reserved character for field fallback"),
    ("@Title|", "'@Title|': '|' is a reserved character for field fallback"),
    ("@Title|Un@known", "'@Title|Un@known': '@' is a reserved character for extracted tags"),
    # SIL's [[:alnum:]] holds every letter, not only ASCII
    ("Café@Artist", "'Café@Artist': '@' is a reserved character for extracted tags"),
    # Cleaning would bring the fields together, which SIL refuses
    ("@Disc.@Track x", "'@Disc.@Track x': cleaned, it would be '@Disc@Track x', where a field "
                       "follows a letter or digit; put a space before the field"),
    ("@Title(@Album)", "'@Title(@Album)': cleaned, it would be '@Title@Album', where a field "
                       "follows a letter or digit; put a space before the field"),
])
def test_tags_sil_would_refuse_are_refused_with_sils_reason(page, text, fault):
    open_audio(page)
    assert menu_type(page, "Alpha", text) == [(" ".join(text.split()), fault, False)]


@pytest.mark.parametrize("text, fault", [
    ("Music/@Producer", "@Producer isn't a tag field"),
    # The menu would list the fields, but '@' alone is no field
    ("Music/@", "'Music/@': '@' is a reserved character for extracted tags"),
])
def test_a_refused_field_tag_typed_in_the_selection_bar_is_not_queued(page, text, fault):
    open_audio(page)
    select(page, "Alpha")
    type_tags(page, typed=text)
    page.el("#addTagsBtn").click()
    toast_says(page, "Not queued: " + fault)
    assert pending_manifest(page) == []


@pytest.mark.parametrize("title, text, note", [
    # A value is cleaned as SIL cleans it: AC/DC would be ACDC
    ("Alpha", "People/@Composer", "→ People/Ann OBrienSmith"),
    ("Alpha", "@Disc-@Track @Title", "→ 1-01 Alpha"),
    ("Zed", "@Album", "→ Unknown Album"),
    ("Zed", "@Album|Singles", "→ Singles"),
    ("Zed", "@AlbumArtist|@Artist", "→ Solo"),
    # The first alternative that applies gives the placeholder
    ("Zed", "@Genre|@Album", "→ Unknown Genre"),
    # Parts the page can't know stay as written
    ("Zed", "Files/@BaseName", "→ Files/@BaseName"),
    ("Zed", "Trips/@FolderName", "→ Trips/@FolderName"),
    ("Zed", "@Album|@DirName|None", "→ @FolderName|None"),
    ("Zed", "@Title|@BaseName", "→ Zed"),
    ("Zed", "@Album|@BaseName", "→ @BaseName"),
    # The library's spelling of a tag it already has
    ("Zed", "@Genre|music", "→ Music"),
    ("", "@Title|@BaseName", "→ @BaseName"),
])
def test_the_preview_gives_each_files_value_as_sil_will(page, title, text, note):
    open_audio(page)
    assert preview(page, title, text) == note


def test_field_names_are_queued_in_sils_spelling(page):
    open_audio(page)
    # The preview takes the library's spelling, from Zed's automatic tag
    assert menu_type(page, "Zed", "audio : @ARTIST")[0] == ("audio/@Artist", "→ Audio/Solo", False)
    page.el("#tmInput").send_keys(Keys.ENTER)
    page.wait(lambda d: not page.visible("#tagMenu"))
    assert queued(page)[0]["tags"] == ["audio/@Artist"]


def test_dirname_is_not_listed_but_is_queued_as_foldername(page):
    open_audio(page)
    # Typed in full, it is only the field tag, which Enter takes
    assert menu_type(page, "Zed", "Trips/@dirname") == [
        ("Trips/@FolderName", "→ Trips/@FolderName", False)]
    page.el("#tmInput").send_keys(Keys.ENTER)
    page.wait(lambda d: not page.visible("#tagMenu"))
    assert queued(page)[0]["tags"] == ["Trips/@FolderName"]
    assert "TAG=Trips/@FolderName" in pending_manifest(page)


def test_the_selection_bar_shows_a_field_tag_chip_with_its_previews(page):
    open_audio(page)
    for title in ("Zed", "Alpha"):
        select(page, title)
    box = page.el("#tagInput")
    box.send_keys("Audio/@Artist")
    page.wait(lambda d: rows(page) and rows(page)[0] == ("Audio/@Artist", "→ 2 values", False))
    box.send_keys(Keys.ENTER)
    chips = page.driver.execute_script(
        "return [...document.querySelectorAll('#tagChips .chip')]"
        ".map((c) => [c.firstChild.textContent, c.className])")
    assert chips == [["Audio/@Artist", "chip field"]]
    chip = page.el("#tagChips .chip")
    page.driver.execute_script("arguments[0].dispatchEvent(new MouseEvent('mouseenter'))", chip)
    assert chip.get_attribute("title") == (
        "Audio/@Artist, filled in by SIL from each file:\n"
        "Audio/Solo  (Zed)\nAudio/The Band  (Alpha)")
    page.el("#addTagsBtn").click()
    toast_says(page, "Queued: add Audio/@Artist for 2 file(s)")
    entry = queued(page)[0]
    assert entry["tags"] == ["Audio/@Artist"] and len(entry["hashes"]) == 2 and entry["at"] > 0


def test_files_no_field_applies_to_are_queued_with_a_toast(page):
    open_audio(page)
    select(page, "Alpha")
    select(page, "")
    note = menu_queue(page, "", "Music/@Artist")
    assert note == "→ Music/The Band, 1 left out"
    toast_says(page, "Queued: add Music/@Artist to 2 files (SIL will leave out 1 image: "
                     "@Artist isn't a field of images)")
    assert len(queued(page)[0]["hashes"]) == 2


def test_the_info_line_shows_the_preview_and_unqueues_it_for_this_file(page):
    open_audio(page)
    select(page, "Alpha")
    select(page, "Blue Song")
    select(page, "")
    menu_queue(page, "Alpha", "Band/@Artist/@Album")
    page.el("#selectBtn").click()
    tile(page, "Blue Song").click()
    page.wait(lambda d: page.visible("#lightbox"))
    tags = info_tags(page)
    assert tags[-1] == ("Band/The Band/First Album", "lbtag adding field", "×")
    assert page.driver.execute_script(
        "return document.querySelector('#lbCaption .lbtag.field').title") == (
        "Queued as Band/@Artist/@Album, filled in by SIL")
    info_tag_button(page, "Band/The Band/First Album")
    page.wait(lambda d: not any("field" in c for _, c, _ in info_tags(page)))
    assert len(queued(page)[0]["hashes"]) == 2
    # The image, which SIL will leave out, shows the rule dimmed
    key(page, Keys.ARROW_RIGHT)
    page.wait(lambda d: ("Band/@Artist/@Album", "lbtag adding field dim", "×") in info_tags(page))


def test_a_field_tag_is_done_once_the_file_has_its_preview(page):
    open_audio(page)
    menu_queue(page, "Alpha", "@Genre|Music")
    menu_queue(page, "Alpha", "Audio/@Artist")
    assert len(queued(page)) == 2
    open_audio(page)
    # Alpha is tagged Music already; Audio/The Band is still to come
    assert [p["tags"] for p in queued(page)] == [["Audio/@Artist"]]


def test_a_field_tag_is_done_once_the_data_is_rebuilt_after_it(page):
    open_audio(page)
    alpha = file_id(page, "flac")
    page.driver.execute_script(
        "localStorage.setItem('websil:' + window.SIL_DATA.library, JSON.stringify({pending: ["
        " {op: 'TAG', tags: ['Audio/@BaseName', 'Kept'], hashes: [arguments[0]], at: 1},"
        " {op: 'UNTAG', tags: ['Audio/@Artist'], hashes: [arguments[0]],"
        " at: window.SIL_DATA.built + 60}]}))",
        alpha)
    open_audio(page)
    # The removal is of a tag Alpha doesn't have: done
    assert [p["tags"] for p in queued(page)] == [["Kept"]]


def test_a_queued_removal_strikes_through_the_tag_it_previews(page):
    open_audio(page)
    page.driver.execute_script(
        "localStorage.setItem('websil:' + window.SIL_DATA.library, JSON.stringify({pending: ["
        " {op: 'UNTAG', tags: ['@Genre|Music'], hashes: [arguments[0]],"
        " at: window.SIL_DATA.built + 60}]}))",
        file_id(page, "flac"))
    open_audio(page)
    tile(page, "Alpha").click()
    page.wait(lambda d: page.visible("#lightbox"))
    assert ("Music", "lbtag gone", "↺") in info_tags(page)
    info_tag_button(page, "Music")
    page.wait(lambda d: queued(page) == [])


def test_recent_tags_keep_the_rule_ticked_where_every_file_has_its_preview(page):
    open_audio(page)
    menu_queue(page, "Zed", "@Genre|Music")
    menu_queue(page, "Zed", "Audio/@Artist")
    open_menu(page, tile(page, "Alpha"))
    assert recent(page) == [("Audio/@Artist", False), ("@Genre|Music", True)]
    assert "Audio/The Band  (Alpha)" in page.el("#tmRecent button.field").get_attribute("title")
    page.el("#tmRecent button").click()
    page.wait(lambda d: not page.visible("#tagMenu"))
    # One entry for both files, as for any tag
    entry = [p for p in queued(page) if p["tags"] == ["Audio/@Artist"]]
    assert len(entry) == 1 and len(entry[0]["hashes"]) == 2
    # Not offered among the library's tags
    open_menu(page, tile(page, "Alpha"))
    page.el("#tmInput").send_keys("audio")
    page.wait(lambda d: page.visible("#complete"))
    assert all("@" not in name for name, _, _ in rows(page))


def test_picking_a_ticked_rule_queues_removing_what_it_gives_each_file(page):
    open_audio(page)
    menu_queue(page, "Zed", "@Genre|Music")
    open_menu(page, tile(page, "Alpha"))
    [rule] = page.all("#tmRecent button")
    title = rule.get_attribute("title")
    assert title.startswith("Click to remove this tag\n") and "Music  (Alpha)" in title
    rule.click()
    page.wait(lambda d: not page.visible("#tagMenu"))
    entry = queued(page)[-1]
    assert (entry["op"], entry["tags"]) == ("UNTAG", ["@Genre|Music"])
    assert entry["hashes"] == [file_id(page, "flac")]


def test_the_filter_box_takes_no_fields(page):
    open_audio(page)
    # Only a text match (WEB-47)
    for typed, row in (("@", "Text Match: @"), ("Artist", "Text Match: @Artist")):
        page.el("#filterInput").send_keys(typed)
        page.wait(lambda d: page.visible("#complete"))
        assert [r.text.split("\n")[0] for r in page.all("#complete > div")] == [row]


def test_sil_makes_the_tags_the_page_previews(page, site):
    # A copy of the library, so running the manifest changes no other test's
    name = f"audio sil {uuid.uuid4().hex[:8]}"
    lib = site / name
    shutil.copytree(site / "audio", lib)
    open_audio(page, library=name)
    titles = ("Zed", "Alpha", "Blue Song")
    for title in titles:
        select(page, title)
    rules = ["People/@Composer", "@Disc-@Track @Title", "Year/@OriginalYear|@PublishedYear|None",
             "Who/@AlbumArtist|@Artist"]
    box = page.el("#tagInput")
    for rule in rules:
        box.send_keys(rule)
        page.wait(lambda d: rows(page) and rows(page)[0][0] == rule)
        box.send_keys(Keys.ENTER)
    page.el("#addTagsBtn").click()
    toast_says(page, "Queued: add")
    page.el("#selectBtn").click()
    tile(page, "Zed").click()
    page.wait(lambda d: page.visible("#lightbox"))
    previews = {}
    for title in titles:
        page.wait(lambda d: page.el("#lbMedia .lbtitle .t").text == title)
        previews[title] = [t for t, cls, _ in info_tags(page) if "field" in cls]
        key(page, Keys.ARROW_RIGHT)
    assert previews["Alpha"] == ["People/Ann OBrienSmith", "1-01 Alpha", "Year/None",
                                 "Who/The Band"]
    assert previews["Blue Song"][1:3] == ["Unknown Disc-02 Blue Song", "Year/1999"]
    key(page, Keys.ESCAPE)
    page.wait(lambda d: not page.visible("#lightbox"))
    ids = {title: file_id(page, ext) for title, ext in zip(titles, ("ogg", "flac", "mp3"))}
    manifest = site / f"{name}.txt"
    queued = "\n".join(pending_manifest(page))
    manifest.write_text(re.sub(r"(?m)^LIBRARY=.*$", f"LIBRARY={lib}", queued))
    env = dict(os.environ, HOME=str(site / "home"))
    subprocess.run([PROJECT_ROOT / "sil", f"LIBRARY={lib}", "BUILDWEB", manifest],
                   cwd=site, env=env, check=True, capture_output=True)
    built = (lib / "web" / "imageData.js").read_text()
    tags = json.loads(re.search(r'"tags":(\[[^]]*\])', built)[1])
    for title, want in previews.items():
        row = re.search(rf'\["{ids[title]}","[a-z0-9]+",[0-9]+,(?:"[0-9-]+"|null),\[([0-9,]*)\]',
                        built)
        have = {tags[int(n)] for n in row[1].split(",")}
        assert set(want) <= have, f"{title}: SIL made {sorted(have)}"
