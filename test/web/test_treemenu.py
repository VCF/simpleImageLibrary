"""WebSIL tests: the tag tree's context menu (WEB-40) and the tag tree
changes it queues (WEB-41).

The test library's tree is Animal/{Cat,Dog}, Meme and the LINK alias
Funny -> Meme, with the REMAP Doge -> Animal/Dog; see MANIFEST in
conftest.py. `seealso` adds SEEALSO links in Meme and Animal/Dog,
`linked` LINK aliases that chain, and `kids` tags below others (see SEEALSO,
LINKED and KIDS there).
"""

import json
import os
import re
import shutil
import subprocess
import uuid

import pytest
from selenium.webdriver.common.action_chains import ActionChains
from selenium.webdriver.common.keys import Keys

from conftest import PROJECT_ROOT
from test_selection import toast_says
from test_websil import image_hash, pending_manifest

pytestmark = pytest.mark.req("WEB-40")


def tree_button(page, path=None, link=None):
    """A tag tree entry's name button.

    Args:
        page: The WebSIL fixture, opened.
        path: A tag or alias path, as the data spells it, eg 'Animal/Dog'.
        link: Instead, a SEEALSO link's path, eg 'Meme/See also - Dog'.

    Returns:
        WebElement
    """
    if link is not None:
        return page.el(f'#treeBody button.tn[data-link="{link}"]')
    return page.el(f'#treeBody button.tn[data-path="{path}"]')


def open_tree_menu(page, button):
    """Right-click a tree entry and wait for the tree menu.

    Args:
        page: The WebSIL fixture.
        button: The entry's name button (tree_button).

    Returns:
        None
    """
    ActionChains(page.driver).context_click(button).perform()
    page.wait(lambda d: page.visible("#treeMenu"))


def header(page):
    """The tree menu's header, a line per row.

    Args:
        page: The WebSIL fixture, with the tree menu open.

    Returns:
        list[str]: eg ['Tag: Animal/Dog'].
    """
    return [d.text for d in page.all("#trHead > div")]


def ops(page):
    """The operations the tree menu offers, in order.

    Args:
        page: The WebSIL fixture, with the tree menu open.

    Returns:
        list[str]: Their labels, eg ['Pin tag', 'MAP', 'LINK', 'TAGRENAME', 'SEEALSO'].
    """
    return [b.text for b in page.all("#trOps .trname")]


def pick_op(page, label):
    """Click one of the tree menu's operations.

    Args:
        page: The WebSIL fixture, with the tree menu open.
        label: Its label, eg 'MAP' or 'Remove link'.

    Returns:
        None
    """
    [b for b in page.all("#trOps .trname") if b.text == label][0].click()


def tree_type(page, text):
    """Type in the tree box, after clearing it, and wait for its check.

    Args:
        page: The WebSIL fixture, with an operation's box open.
        text: The text to type.

    Returns:
        None
    """
    box = page.el("#trInput")
    box.send_keys(Keys.CONTROL, "a")
    box.send_keys(Keys.DELETE)
    box.send_keys(text)


def tree_submit(page, text):
    """Type a target in the tree box and take it with Enter, with the
    autocomplete list closed so the text typed is what is taken.

    Args:
        page: The WebSIL fixture, with an operation's box open.
        text: The target.

    Returns:
        None
    """
    tree_type(page, text)
    page.driver.execute_script("document.getElementById('complete').hidden = true")
    page.el("#trInput").send_keys(Keys.ENTER)


def tree_message(page):
    """What the tree box says of its text.

    Args:
        page: The WebSIL fixture, with an operation's box open.

    Returns:
        tuple[str, bool]: The message ('' if none shown), and whether it is
        a refusal.
    """
    msg = page.el("#trMsg")
    if msg.get_attribute("hidden") is not None:
        return "", False
    return msg.get_attribute("textContent"), "warn" in msg.get_attribute("class")


def queue_tree(page, button, label, target=None):
    """Queue a tree operation through the menu.

    Args:
        page: The WebSIL fixture, opened.
        button: The entry's name button (tree_button).
        label: The operation's label, eg 'TAGRENAME'.
        target: Text for its box; None for an operation with no box
            (Remove).

    Returns:
        None, once the menu has closed.
    """
    open_tree_menu(page, button)
    pick_op(page, label)
    if target is not None:
        page.wait(lambda d: page.visible("#trBox"))
        tree_submit(page, target)
    page.wait(lambda d: not page.visible("#treeMenu"))


def tree_queue(page):
    """The queued tree changes, from the browser's storage.

    Args:
        page: The WebSIL fixture, opened.

    Returns:
        list[dict]: The TreeChange entries, in queue order, without the time
        of the data each was made from (`built`).
    """
    saved = page.driver.execute_script(
        "return localStorage.getItem('websil:' + window.SIL_DATA.library)")
    tree = {"REMAP", "LINK", "TAGRENAME", "SEEALSO"}
    return [{k: v for k, v in p.items() if k != "built"}
            for p in json.loads(saved or "{}").get("pending", []) if p["op"] in tree]


def tree_block(lines):
    """The tree change lines of a manifest, without their comments.

    Args:
        lines: The manifest's lines (pending_manifest).

    Returns:
        list[str]: eg ["TAGRENAME='Meme -> Joke'"].
    """
    return [x for x in lines if re.match(r"(REMAP|LINK|TAGRENAME|SEEALSO)='", x)]


def seed(page, pending):
    """Save a queue in the browser's storage, as a page would have, and
    reload the page to read it.

    Args:
        page: The WebSIL fixture, opened on the library to seed.
        pending: The queue entries.

    Returns:
        None
    """
    library = page.driver.execute_script("return window.SIL_DATA.library")
    page.driver.execute_script(
        "localStorage.setItem('websil:' + window.SIL_DATA.library,"
        " JSON.stringify({pending: arguments[0]}))", pending)
    page.open("tree=open", library=page.driver.current_url.split("/")[-2])
    assert page.driver.execute_script("return window.SIL_DATA.library") == library


# -------------------------------------------------------------- the menu


def test_a_tag_gets_its_header_and_operations(page):
    page.open("tree=open")
    open_tree_menu(page, tree_button(page, "Animal/Dog"))
    assert header(page) == ["Tag: Animal/Dog"]
    assert ops(page) == ["Pin tag", "MAP", "LINK", "TAGRENAME", "SEEALSO"]
    assert not page.visible("#trBox")
    assert page.el("#trFoot").text == "Shift-Right-Click for browser menu"


def test_an_alias_names_both_ends_and_offers_rename_and_remove(page):
    page.open("tree=open")
    open_tree_menu(page, tree_button(page, "Funny"))
    assert header(page) == ["Symbolic link:", "From: Funny", "To: Meme"]
    assert ops(page) == ["Pin tag", "TAGRENAME", "Remove link"]


def test_a_see_also_link_names_its_target_and_tag(page):
    page.open("tree=open", library="seealso")
    open_tree_menu(page, tree_button(page, link="Meme/See also - Dog"))
    assert header(page) == ["See also: Animal/Dog", "In: Meme"]
    assert ops(page) == ["Pin tag", "TAGRENAME", "Remove see also"]


def test_an_alias_inside_a_tag_is_its_own_entry(page):
    page.open("tree=open", library="linked")
    open_tree_menu(page, tree_button(page, "Big Pet/Good Dog"))
    assert header(page) == ["Symbolic link:", "From: Big Pet/Good Dog", "To: Animal/Dog"]


@pytest.mark.req("WEB-40", "WEB-52")
def test_only_a_tag_with_child_tags_offers_to_pin_them(page):
    page.open("tree=open", library="kids")
    page.el("#expandBtn").click()
    open_tree_menu(page, tree_button(page, "Pet"))
    assert ops(page) == ["Pin tag", "Pin all 5 child tags", "MAP", "LINK", "TAGRENAME", "SEEALSO"]
    info = page.all("#trOps .trinfo")[1].get_attribute("aria-label")
    assert info.startswith("Pin every tag below this one, at any depth")
    for button, last in ((tree_button(page, "Pet/Bird/Owl"), "SEEALSO"),
                         (tree_button(page, "Pet/Pup"), "Remove link"),
                         (tree_button(page, link="Pet/See also - Meme"), "Remove see also")):
        ActionChains(page.driver).send_keys(Keys.ESCAPE).perform()
        page.wait(lambda d: not page.visible("#treeMenu"))
        open_tree_menu(page, button)
        assert ops(page)[-1] == last
        assert not [label for label in ops(page) if "child" in label]


@pytest.mark.req("WEB-40", "WEB-52")
def test_the_info_text_of_unpinning_child_tags(page):
    page.open("tree=open", library="kids")
    open_tree_menu(page, tree_button(page, "Pet"))
    pick_op(page, "Pin all 5 child tags")
    open_tree_menu(page, tree_button(page, "Pet"))
    info = page.all("#trOps .trinfo")[1]
    ActionChains(page.driver).move_to_element(info).perform()
    page.wait(lambda d: page.visible("#tooltip"))
    assert page.el("#tooltip").get_attribute("textContent").startswith(
        "Take every tag below this one, at any depth, out of the Pinned tags pane")


def test_shift_right_click_leaves_the_browser_menu(page):
    page.open("tree=open")
    ActionChains(page.driver).key_down(Keys.SHIFT) \
        .context_click(tree_button(page, "Meme")).key_up(Keys.SHIFT).perform()
    assert not page.visible("#treeMenu")


def test_a_reserved_tag_gets_no_menu(page):
    page.open("tree=open")
    # No reserved tag is in the test tree: make Meme's entry claim to be one
    b = tree_button(page, "Meme")
    page.driver.execute_script("arguments[0].dataset.path = 'Untagged'", b)
    ActionChains(page.driver).context_click(b).perform()
    assert not page.visible("#treeMenu")


def test_each_operation_has_its_info_text_as_a_tooltip(page):
    page.open("tree=open")
    open_tree_menu(page, tree_button(page, "Animal/Dog"))
    infos = page.all("#trOps .trinfo")
    assert len(infos) == 5
    ActionChains(page.driver).move_to_element(infos[1]).perform()
    page.wait(lambda d: page.visible("#tooltip"))
    tip = page.el("#tooltip")
    assert "wide" in tip.get_attribute("class")
    assert tip.get_attribute("textContent").startswith(
        "Move all the content currently in this tag to a different tag")
    assert infos[1].get_attribute("aria-label") == tip.get_attribute("textContent")
    ActionChains(page.driver).move_to_element(infos[4]).perform()
    page.wait(lambda d: page.el("#tooltip").get_attribute("textContent").startswith(
        "Add a symbolic link within this tag to a related tag"))
    ActionChains(page.driver).move_to_element(page.el("#trHead")).perform()
    page.wait(lambda d: not page.visible("#tooltip"))


def test_an_alias_rename_explains_it_renames_the_link(page):
    page.open("tree=open")
    open_tree_menu(page, tree_button(page, "Funny"))
    label = page.all("#trOps .trinfo")[1].get_attribute("aria-label")
    assert label.startswith("Rename this tag to a different one")
    assert "This is a symbolic link; this action will rename the link" in label


def test_picking_an_operation_opens_its_box_and_escape_backs_out(page):
    page.open("tree=open")
    open_tree_menu(page, tree_button(page, "Animal/Dog"))
    pick_op(page, "MAP")
    page.wait(lambda d: page.visible("#trBox"))
    assert page.el("#trInfo").text.startswith("Move all the content")
    box = page.el("#trInput")
    assert box.get_attribute("value") == ""
    assert box.get_attribute("placeholder") == "Target tag"
    box.send_keys(Keys.ESCAPE)
    page.wait(lambda d: not page.visible("#trBox"))
    assert page.visible("#treeMenu")
    assert page.driver.switch_to.active_element.get_attribute("data-op") == "MAP"
    ActionChains(page.driver).send_keys(Keys.ESCAPE).perform()
    page.wait(lambda d: not page.visible("#treeMenu"))


def test_tagrename_starts_with_the_path_selected(page):
    page.open("tree=open")
    open_tree_menu(page, tree_button(page, "Animal/Dog"))
    pick_op(page, "TAGRENAME")
    page.wait(lambda d: page.visible("#trBox"))
    box = page.el("#trInput")
    assert box.get_attribute("value") == "Animal/Dog"
    assert page.driver.execute_script(
        "const b = arguments[0]; return [b.selectionStart, b.selectionEnd]", box) == [0, 10]
    assert tree_message(page) == ("", False)


# ---------------------------------------------------------------- refusals


@pytest.mark.parametrize("label,target,reason", [
    ("MAP", "Animal/Dog/Puppy", "The target can't be this tag or inside it"),
    ("MAP", "animal/dog", "The target can't be this tag or inside it"),
    ("LINK", "Date/2021", "'Date' is a reserved tag; SIL won't use it here"),
    ("LINK", "Doge", "The target can't be this tag or inside it"),
    ("TAGRENAME", "Animal/Dog/Hound", "The new name can't be inside this tag"),
    ("SEEALSO", "Animal/Dog", "A tag can't point to itself"),
])
def test_the_box_refuses_what_sil_would(page, label, target, reason):
    page.open("tree=open")
    open_tree_menu(page, tree_button(page, "Animal/Dog"))
    pick_op(page, label)
    page.wait(lambda d: page.visible("#trBox"))
    tree_type(page, target)
    page.wait(lambda d: tree_message(page) == (reason, True))
    # Taking it anyway keeps the box open, with the reason
    tree_submit(page, target)
    page.wait(lambda d: tree_message(page) == (reason, True))
    assert page.visible("#trBox")
    assert tree_queue(page) == []


def test_an_alias_rename_refuses_a_taken_path(page):
    page.open("tree=open")
    open_tree_menu(page, tree_button(page, "Funny"))
    pick_op(page, "TAGRENAME")
    page.wait(lambda d: page.visible("#trBox"))
    tree_type(page, "Meme")
    page.wait(lambda d: tree_message(page) == ("'Meme' already exists", True))


def test_a_see_also_rename_refuses_another_tag_and_a_taken_name(page):
    page.open("tree=open", library="seealso")
    open_tree_menu(page, tree_button(page, link="Meme/See also - Dog"))
    pick_op(page, "TAGRENAME")
    page.wait(lambda d: page.visible("#trBox"))
    tree_type(page, "Animal/See also - Dog")
    page.wait(lambda d: tree_message(page) == (
        "A see also link can't be moved to another tag, only renamed", True))
    tree_type(page, "Cat")
    page.wait(lambda d: tree_message(page) == ("'See also - Cat' is already there", True))


def test_a_seealso_already_there_is_refused(page):
    page.open("tree=open", library="seealso")
    open_tree_menu(page, tree_button(page, "Meme"))
    pick_op(page, "SEEALSO")
    page.wait(lambda d: page.visible("#trBox"))
    tree_type(page, "Animal/Cat")
    page.wait(lambda d: tree_message(page) == (
        "This tag already has a see also link to it", True))


@pytest.mark.req("WEB-41")
def test_a_case_only_rename_is_taken_with_the_case_note(page):
    page.open("tree=open")
    open_tree_menu(page, tree_button(page, "Animal/Dog"))
    pick_op(page, "TAGRENAME")
    page.wait(lambda d: page.visible("#trBox"))
    tree_type(page, "animal/DOG")
    page.wait(lambda d: tree_message(page)[0].startswith("SIL is case-insensitive"))
    assert tree_message(page)[1] is False
    tree_submit(page, "animal/DOG")
    page.wait(lambda d: not page.visible("#treeMenu"))
    toast_says(page, "Queued: TAGRENAME='Animal/Dog -> animal/DOG'. SIL is case-insensitive")
    lines = pending_manifest(page)
    assert "# Spell Animal/Dog as animal/DOG. Tags match in any case, so nothing moves" in lines


# --------------------------------------------------------------- queueing


@pytest.mark.req("WEB-41")
def test_each_operation_queues_its_line(page):
    page.open("tree=open", library="seealso")
    queue_tree(page, tree_button(page, "Animal/Cat"), "MAP", "Animal/Kitten")
    toast_says(page, "Queued: REMAP='Animal/Cat -> Animal/Kitten'")
    queue_tree(page, tree_button(page, "Animal/Dog"), "LINK", "Pets/Dog")
    queue_tree(page, tree_button(page, "Meme"), "SEEALSO", "Animal")
    queue_tree(page, tree_button(page, "Funny"), "TAGRENAME", "Jokes")
    queue_tree(page, tree_button(page, link="Meme/See also - Dog"), "TAGRENAME", "Puppy")
    queue_tree(page, tree_button(page, link="Meme/See also - Cat"), "Remove see also")
    toast_says(page, "Queued: SEEALSO='Meme -> !Animal/Cat'")
    lines = pending_manifest(page)
    assert "# Move everything in Animal/Cat to Animal/Kitten, and remove Animal/Cat. " \
        "SIL remembers this, applying Animal/Kitten whenever Animal/Cat is given" in lines
    assert "# Move everything in Animal/Dog to Pets/Dog, leaving Animal/Dog as a link to it. " \
        "If Animal/Dog holds files, SIL asks at the terminal before moving them" in lines
    assert "# Add a see also link in Meme to Animal, for navigation only" in lines
    assert "# Rename the link Funny to Jokes, pointing where it did. No files move" in lines
    assert "# Rename the see also link Meme/See also - Dog to 'See also - Puppy'. " \
        "Nothing else changes" in lines
    assert "# Remove the see also link in Meme to Animal/Cat" in lines
    # Each line follows its comment
    for i, line in enumerate(lines):
        if line in tree_block(lines):
            assert lines[i - 1].startswith("# ")
    assert sorted(tree_block(lines)) == sorted([
        "REMAP='Animal/Cat -> Animal/Kitten'",
        "LINK='Animal/Dog -> Pets/Dog'",
        "SEEALSO='Meme -> Animal'",
        "TAGRENAME='Funny -> Jokes'",
        "TAGRENAME='Meme/See also - Dog -> Puppy'",
        "SEEALSO='Meme -> !Animal/Cat'",
    ])


@pytest.mark.req("WEB-41")
def test_removing_an_alias_queues_at_once(page):
    page.open("tree=open")
    queue_tree(page, tree_button(page, "Funny"), "Remove link")
    toast_says(page, "Queued: LINK='Funny -> !Meme'")
    lines = pending_manifest(page)
    assert tree_block(lines) == ["LINK='Funny -> !Meme'"]
    assert "# Remove the link Funny (to Meme). No files move" in lines


@pytest.mark.req("WEB-41")
def test_the_tree_block_follows_names_and_precedes_operations(page):
    page.open("tree=open")
    dog, meme = image_hash(page, "Animal/Dog"), image_hash(page, "Meme")
    seed(page, [
        {"op": "TAG", "tags": ["Pets"], "hashes": [dog], "at": 1},
        {"op": "NAME", "name": "Rex", "hashes": [dog], "tags": []},
        {"op": "REMOVE", "tags": [], "hashes": [meme], "at": 1},
    ])
    queue_tree(page, tree_button(page, "Animal/Dog"), "TAGRENAME", "Animal/Hound")
    lines = pending_manifest(page)
    at = {k: next(i for i, x in enumerate(lines) if x.startswith(k))
          for k in ("TAG=Pets", "NAME=Rex", "# Tag tree changes", "TAGRENAME=", "REMOVE")}
    assert at["TAG=Pets"] < at["NAME=Rex"] < at["# Tag tree changes"] < at["TAGRENAME="] \
        < at["REMOVE"]


@pytest.mark.req("WEB-41")
def test_the_badge_counts_each_tree_change_as_one(page):
    page.open("tree=open")
    queue_tree(page, tree_button(page, "Animal/Dog"), "TAGRENAME", "Animal/Hound")
    queue_tree(page, tree_button(page, "Funny"), "Remove link")
    page.wait(lambda d: page.el("#pendingCount").text == "2")
    assert page.el("#pendingBtn").get_attribute("data-tip") == "Queued changes (2)"


@pytest.mark.req("WEB-41")
def test_a_queued_entry_is_marked_with_its_change(page):
    page.open("tree=open")
    dog = tree_button(page, "Animal/Dog")
    assert "queued" not in dog.get_attribute("class")
    queue_tree(page, dog, "TAGRENAME", "Animal/Hound")
    queue_tree(page, tree_button(page, "Animal/Dog"), "SEEALSO", "Meme")
    dog = tree_button(page, "Animal/Dog")
    assert "queued" in dog.get_attribute("class")
    assert dog.get_attribute("title") == \
        "Queued: TAGRENAME='Animal/Dog -> Animal/Hound'\nSEEALSO='Animal/Dog -> Meme'"
    assert "queued" not in tree_button(page, "Animal/Cat").get_attribute("class")
    # Marks survive a reload
    page.open("tree=open")
    assert "queued" in tree_button(page, "Animal/Dog").get_attribute("class")


@pytest.mark.req("WEB-41")
def test_a_see_also_removal_marks_the_link_not_its_tag(page):
    page.open("tree=open", library="seealso")
    queue_tree(page, tree_button(page, link="Meme/See also - Cat"), "Remove see also")
    assert "queued" in tree_button(page, link="Meme/See also - Cat").get_attribute("class")
    assert "queued" not in tree_button(page, link="Meme/See also - Dog").get_attribute("class")
    assert "queued" not in tree_button(page, "Meme").get_attribute("class")


@pytest.mark.req("WEB-41")
def test_queueing_an_operation_again_replaces_it(page):
    page.open("tree=open")
    queue_tree(page, tree_button(page, "Animal/Dog"), "TAGRENAME", "Animal/Hund")
    queue_tree(page, tree_button(page, "Animal/Dog"), "TAGRENAME", "Animal/Hound")
    # Different tags for SEEALSO are each kept; the same one is not repeated
    queue_tree(page, tree_button(page, "Animal/Dog"), "SEEALSO", "Meme")
    queue_tree(page, tree_button(page, "Animal/Dog"), "SEEALSO", "Animal/Cat")
    queue_tree(page, tree_button(page, "Animal/Dog"), "SEEALSO", "Meme")
    assert [(p["op"], p["target"]) for p in tree_queue(page)] == [
        ("TAGRENAME", "Animal/Hound"), ("SEEALSO", "Animal/Cat"), ("SEEALSO", "Meme")]


@pytest.mark.req("WEB-41")
def test_unqueue_is_offered_only_when_queued_and_takes_all_off(page):
    page.open("tree=open")
    open_tree_menu(page, tree_button(page, "Animal/Dog"))
    assert "Unqueue" not in ops(page)
    ActionChains(page.driver).send_keys(Keys.ESCAPE).perform()
    page.wait(lambda d: not page.visible("#treeMenu"))
    queue_tree(page, tree_button(page, "Animal/Dog"), "TAGRENAME", "Animal/Hound")
    queue_tree(page, tree_button(page, "Animal/Dog"), "SEEALSO", "Meme")
    queue_tree(page, tree_button(page, "Funny"), "Remove link")
    open_tree_menu(page, tree_button(page, "Animal/Dog"))
    assert ops(page) == ["Pin tag", "MAP", "LINK", "TAGRENAME", "SEEALSO", "Unqueue"]
    pick_op(page, "Unqueue")
    page.wait(lambda d: not page.visible("#treeMenu"))
    toast_says(page, "Unqueued: TAGRENAME='Animal/Dog -> Animal/Hound', "
                     "SEEALSO='Animal/Dog -> Meme'")
    assert [p["src"] for p in tree_queue(page)] == ["Funny"]
    assert "queued" not in tree_button(page, "Animal/Dog").get_attribute("class")
    assert page.el("#pendingCount").text == "1"


@pytest.mark.req("WEB-41")
def test_the_empty_queue_mentions_the_tree(page):
    page.open("tree=open")
    assert pending_manifest(page) == []
    assert "right-click it in the tag tree" in page.el("#pendingBody").text


# ------------------------------------------------------- new child link


def open_child(page, path):
    """Open LINK in a tag's tree menu and check 'Add link as child of
    selected tag'.

    Args:
        page: The WebSIL fixture, opened.
        path: The tag, eg 'Meme'.

    Returns:
        None, with the Link Name showing.
    """
    open_tree_menu(page, tree_button(page, path))
    pick_op(page, "LINK")
    page.wait(lambda d: page.visible("#trBox"))
    page.el("#trChild").click()
    page.wait(lambda d: page.visible("#trChildBox"))


def link_name(page):
    """The Link Name's text.

    Args:
        page: The WebSIL fixture, with a new child link's box open.

    Returns:
        str
    """
    return page.el("#trName").get_attribute("value")


def test_only_link_offers_a_child_link_with_its_info_text(page):
    page.open("tree=open")
    open_tree_menu(page, tree_button(page, "Meme"))
    for label in ("MAP", "TAGRENAME", "SEEALSO"):
        pick_op(page, label)
        page.wait(lambda d: page.visible("#trBox"))
        assert not page.visible("#trChildRow")
    pick_op(page, "LINK")
    page.wait(lambda d: page.visible("#trChildRow"))
    assert " ".join(page.el("#trChildRow").text.split()) == "ⓘ Add link as child of selected tag"
    assert not page.el("#trChild").is_selected()
    assert not page.visible("#trChildBox")
    info = page.el("#trChildInfo")
    ActionChains(page.driver).move_to_element(info).perform()
    page.wait(lambda d: page.visible("#tooltip"))
    text = page.el("#tooltip").get_attribute("textContent")
    assert text.startswith("Select this box if you wish for the current tag to remain in place")
    assert info.get_attribute("aria-label") == text
    # Unchecked again, Enter queues LINK as before
    page.el("#trChild").click()
    page.el("#trChild").click()
    page.wait(lambda d: not page.visible("#trChildBox"))
    tree_submit(page, "Joke")
    page.wait(lambda d: not page.visible("#treeMenu"))
    assert tree_queue(page) == [{"op": "LINK", "src": "Meme", "target": "Joke", "kind": "tag"}]


def test_the_link_name_follows_the_target_until_typed_in(page):
    page.open("tree=open")
    open_child(page, "Meme")
    assert link_name(page) == ""
    tree_type(page, "animal/dog")
    page.wait(lambda d: link_name(page) == "Dog")
    tree_type(page, "Animal/Cat")
    page.wait(lambda d: link_name(page) == "Cat")
    page.el("#trName").send_keys(" Pics")
    tree_type(page, "Animal/Dog")
    assert link_name(page) == "Cat Pics"
    # Emptied, it follows again
    page.el("#trName").send_keys(Keys.CONTROL, "a")
    page.el("#trName").send_keys(Keys.DELETE)
    tree_type(page, "Animal")
    page.wait(lambda d: link_name(page) == "Animal")


def test_a_target_typed_before_checking_fills_the_link_name(page):
    page.open("tree=open")
    open_tree_menu(page, tree_button(page, "Meme"))
    pick_op(page, "LINK")
    page.wait(lambda d: page.visible("#trBox"))
    tree_type(page, "Animal/Dog")
    # The list opens above the box, leaving the checkbox to click
    page.wait(lambda d: page.visible("#complete"))
    assert page.el("#complete").rect["y"] + page.el("#complete").rect["height"] \
        <= page.el("#trInput").rect["y"]
    page.el("#trChild").click()
    page.wait(lambda d: link_name(page) == "Dog")


def test_enter_moves_to_the_link_name_and_queues_from_it(page):
    page.open("tree=open")
    open_child(page, "Meme")
    tree_submit(page, "Animal/Dog")
    page.wait(lambda d: page.driver.switch_to.active_element.get_attribute("id") == "trName")
    assert page.visible("#treeMenu")
    assert tree_queue(page) == []
    page.el("#trName").send_keys(Keys.ENTER)
    page.wait(lambda d: not page.visible("#treeMenu"))
    toast_says(page, "Queued: LINK='Meme/Dog -> Animal/Dog'")
    assert tree_queue(page) == [
        {"op": "LINK", "src": "Meme/Dog", "target": "Animal/Dog", "kind": "child"}]


def test_done_queues_a_child_link_that_marks_its_tag(page):
    page.open("tree=open")
    open_child(page, "Animal/Cat")
    tree_type(page, "Meme")
    page.el("#trName").send_keys(Keys.CONTROL, "a")
    page.el("#trName").send_keys("Cat Memes")
    page.el("#trDone").click()
    page.wait(lambda d: not page.visible("#treeMenu"))
    cat = tree_button(page, "Animal/Cat")
    assert "queued" in cat.get_attribute("class")
    assert cat.get_attribute("title") == "Queued: LINK='Animal/Cat/Cat Memes -> Meme'"
    # A LINK of the tag itself is kept beside it; Unqueue takes both off
    queue_tree(page, tree_button(page, "Animal/Cat"), "LINK", "Pets/Cat")
    assert len(tree_queue(page)) == 2
    lines = pending_manifest(page)
    assert tree_block(lines) == ["LINK='Animal/Cat/Cat Memes -> Meme'",
                                 "LINK='Animal/Cat -> Pets/Cat'"]
    assert "# Add the link Cat Memes in Animal/Cat, pointing to Meme. No files move" in lines
    page.open("tree=open")
    open_tree_menu(page, tree_button(page, "Animal/Cat"))
    pick_op(page, "Unqueue")
    page.wait(lambda d: not page.visible("#treeMenu"))
    assert tree_queue(page) == []


@pytest.mark.parametrize("tag,target,name,reason", [
    ("Meme", "Animal", "",
     "Enter a Link Name, or uncheck 'Add link as child of selected tag'"),
    ("Meme", "Animal", "%%", "It needs a name, of letters, digits, space, _ and -"),
    ("Meme", "Animal", "Cute/Dog",
     "The link is made in this tag, so its name can't hold '/' or ':'"),
    ("Meme", "Animal", "See also - Pets", "A tag can't start with 'See also - '"),
    ("Animal", "Meme", "Dog", "'Animal/Dog' already exists"),
    ("Animal/Dog", "Animal", "Up", "This tag is the target or inside it: the link would loop"),
    ("Animal/Dog", "Animal/Dog", "Self",
     "This tag is the target or inside it: the link would loop"),
    ("Animal/Dog", "Doge", "Self", "This tag is the target or inside it: the link would loop"),
    ("Meme", "Date/2021", "Old", "'Date' is a reserved tag; SIL won't use it here"),
    ("Meme", "Meme/Pics/Cats", "Pics", "The target can't be the link or inside it"),
])
def test_done_refuses_what_sil_would(page, tag, target, name, reason):
    page.open("tree=open")
    open_child(page, tag)
    tree_type(page, target)
    box = page.el("#trName")
    box.send_keys(Keys.CONTROL, "a")
    box.send_keys(Keys.DELETE)
    if name:
        box.send_keys(name)
    page.el("#trDone").click()
    page.wait(lambda d: tree_message(page) == (reason, True))
    assert page.visible("#trChildBox")
    assert tree_queue(page) == []


@pytest.mark.req("WEB-41")
def test_a_child_link_is_done_once_its_alias_is_there(page):
    page.open("tree=open")
    seed(page, [
        {"op": "LINK", "src": "Funny", "target": "Meme", "kind": "child"},
        {"op": "LINK", "src": "Meme/Dog", "target": "Animal/Dog", "kind": "child"},
    ])
    assert [p["src"] for p in tree_queue(page)] == ["Meme/Dog"]


# ------------------------------------------------------------------ order


@pytest.mark.req("WEB-41")
def test_link_removals_and_link_changes_come_before_moves(page):
    page.open("tree=open", library="seealso")
    queue_tree(page, tree_button(page, "Meme"), "TAGRENAME", "Joke")
    queue_tree(page, tree_button(page, "Animal/Cat"), "SEEALSO", "Meme")
    queue_tree(page, tree_button(page, "Funny"), "Remove link")
    assert tree_block(pending_manifest(page)) == [
        "LINK='Funny -> !Meme'",
        "SEEALSO='Animal/Cat -> Meme'",
        "TAGRENAME='Meme -> Joke'",
    ]


@pytest.mark.req("WEB-41")
def test_a_move_comes_before_one_that_moves_its_source_or_target(page):
    page.open("tree=open")
    queue_tree(page, tree_button(page, "Animal"), "TAGRENAME", "Fauna")
    queue_tree(page, tree_button(page, "Meme"), "TAGRENAME", "Animal/Meme")
    queue_tree(page, tree_button(page, "Animal/Dog"), "MAP", "Animal/Hound")
    queue_tree(page, tree_button(page, "Animal/Cat"), "TAGRENAME", "Pets/Cat")
    assert tree_block(pending_manifest(page)) == [
        "TAGRENAME='Meme -> Animal/Meme'",
        "REMAP='Animal/Dog -> Animal/Hound'",
        "TAGRENAME='Animal/Cat -> Pets/Cat'",
        "TAGRENAME='Animal -> Fauna'",
    ]


@pytest.mark.req("WEB-41")
def test_a_loop_of_moves_keeps_the_order_queued(page):
    page.open("tree=open")
    queue_tree(page, tree_button(page, "Meme"), "TAGRENAME", "Animal")
    queue_tree(page, tree_button(page, "Animal"), "TAGRENAME", "Meme")
    assert tree_block(pending_manifest(page)) == [
        "TAGRENAME='Meme -> Animal'", "TAGRENAME='Animal -> Meme'"]


# --------------------------------------------------------- done detection


@pytest.mark.req("WEB-41")
def test_changes_the_data_shows_done_are_dropped_on_load(page):
    page.open("tree=open", library="seealso")
    seed(page, [
        # Done: Doge is remapped, Meme links to Animal/Dog, Animal/Mose is
        # gone, Animal has no see also link to Meme
        {"op": "REMAP", "src": "Doge", "target": "Animal/Dog", "kind": "tag"},
        {"op": "SEEALSO", "src": "Meme", "target": "Animal/Dog", "kind": "tag"},
        {"op": "TAGRENAME", "src": "Animal/Mose", "target": "Animal/Moose", "kind": "tag"},
        {"op": "SEEALSO", "src": "Animal", "target": "!Meme", "kind": "see"},
        # Not done
        {"op": "REMAP", "src": "Meme", "target": "Joke", "kind": "tag"},
        {"op": "LINK", "src": "Funny", "target": "!Meme", "kind": "alias"},
        {"op": "SEEALSO", "src": "Meme", "target": "!Animal/Cat", "kind": "see"},
        {"op": "SEEALSO", "src": "Animal/Cat", "target": "Meme", "kind": "tag"},
        # Animal has no tag of its own, but Animal/Dog is still there
        {"op": "TAGRENAME", "src": "Animal", "target": "Fauna", "kind": "tag"},
        {"op": "TAGRENAME", "src": "Animal/Cat", "target": "animal/CAT", "kind": "tag"},
        {"op": "TAGRENAME", "src": "Meme/See also - Dog", "target": "Puppy", "kind": "see"},
    ])
    assert [(p["op"], p["src"], p["target"]) for p in tree_queue(page)] == [
        ("REMAP", "Meme", "Joke"),
        ("LINK", "Funny", "!Meme"),
        ("SEEALSO", "Meme", "!Animal/Cat"),
        ("SEEALSO", "Animal/Cat", "Meme"),
        ("TAGRENAME", "Animal", "Fauna"),
        ("TAGRENAME", "Animal/Cat", "animal/CAT"),
        ("TAGRENAME", "Meme/See also - Dog", "Puppy"),
    ]
    assert page.el("#pendingCount").text == "7"


@pytest.mark.req("WEB-41")
def test_a_link_is_done_once_its_alias_is_there(page):
    page.open("tree=open")
    seed(page, [
        {"op": "LINK", "src": "Funny", "target": "Meme", "kind": "tag"},
        {"op": "LINK", "src": "Animal/Cat", "target": "Meme", "kind": "tag"},
    ])
    assert [p["src"] for p in tree_queue(page)] == ["Animal/Cat"]


@pytest.mark.req("WEB-41")
def test_tree_changes_stay_after_the_rest_of_the_queue(page):
    page.open("tree=open")
    dog = image_hash(page, "Animal/Dog")
    seed(page, [
        {"op": "TAGRENAME", "src": "Meme", "target": "Joke", "kind": "tag"},
        {"op": "TAG", "tags": ["Pets"], "hashes": [dog], "at": 1},
    ])
    saved = page.driver.execute_script(
        "return JSON.parse(localStorage.getItem('websil:' + window.SIL_DATA.library)).pending")
    assert [p["op"] for p in saved] == ["TAG", "TAGRENAME"]


@pytest.mark.req("WEB-41", "REQ-11")
def test_sil_carries_out_the_tree_block_and_the_page_sees_it_done(page, site):
    # A copy of the library, so running the manifest changes no other test's
    name = f"tree sil {uuid.uuid4().hex[:8]}"
    lib = site / name
    shutil.copytree(site / "lib", lib, symlinks=True)
    page.open("tree=open", library=name)
    # Queued in the order that once failed: Funny's removal after Meme's
    # rename, which repointed Funny first
    queue_tree(page, tree_button(page, "Meme"), "TAGRENAME", "Joke")
    queue_tree(page, tree_button(page, "Funny"), "Remove link")
    queue_tree(page, tree_button(page, "Animal/Dog"), "SEEALSO", "Joke Box")
    queue_tree(page, tree_button(page, "Animal/Cat"), "TAGRENAME", "animal/CAT")
    queue_tree(page, tree_button(page, "Animal/Dog"), "TAGRENAME", "Animal/Hound")
    manifest = site / f"{name}.txt"
    queued = "\n".join(pending_manifest(page))
    manifest.write_text(re.sub(r"(?m)^LIBRARY=.*$", f"LIBRARY={lib}", queued))
    env = dict(os.environ, HOME=str(site / "home"))
    run = subprocess.run([PROJECT_ROOT / "sil", f"LIBRARY={lib}", "BUILDWEB", manifest],
                         cwd=site, env=env, check=True, capture_output=True, text=True)
    assert "No alias to remove" not in run.stderr
    page.open("tree=open", library=name)
    assert tree_queue(page) == []
    assert "on" not in page.el("#pendingCount").get_attribute("class")
    data = page.driver.execute_script("return window.SIL_DATA")
    assert {"Joke", "animal/CAT", "animal/Hound", "Joke Box"} <= set(data["tags"])
    assert not {"Meme", "Animal/Dog"} & set(data["tags"])
    assert data["aliases"] == []
    assert data["seeAlso"] == [["animal/Hound/See also - Joke Box", "Joke Box"]]


@pytest.mark.req("WEB-41", "REQ-11")
def test_sil_makes_a_child_link_and_moves_nothing(page, site):
    name = f"tree child {uuid.uuid4().hex[:8]}"
    lib = site / name
    shutil.copytree(site / "lib", lib, symlinks=True)
    page.open("tree=open", library=name)
    before = page.driver.execute_script("return window.SIL_DATA.tags")
    open_child(page, "Animal/Cat")
    tree_type(page, "Meme")
    page.el("#trName").send_keys(Keys.CONTROL, "a")
    page.el("#trName").send_keys("Cat Memes")
    page.el("#trDone").click()
    page.wait(lambda d: not page.visible("#treeMenu"))
    manifest = site / f"{name}.txt"
    queued = "\n".join(pending_manifest(page))
    manifest.write_text(re.sub(r"(?m)^LIBRARY=.*$", f"LIBRARY={lib}", queued))
    env = dict(os.environ, HOME=str(site / "home"))
    # HEADLESS: a LINK that would move files changes nothing rather than ask
    subprocess.run([PROJECT_ROOT / "sil", f"LIBRARY={lib}", "HEADLESS", "BUILDWEB", manifest],
                   cwd=site, env=env, check=True, capture_output=True, text=True)
    page.open("tree=open", library=name)
    assert tree_queue(page) == []
    data = page.driver.execute_script("return window.SIL_DATA")
    assert ["Animal/Cat/Cat Memes", "Meme"] in data["aliases"]
    assert data["tags"] == before


# ---------------------------------------------------------- the list's room

def boxes(page):
    """Where the tree menu, its tag box and the autocomplete list are.

    Args:
        page: The WebSIL fixture, with an operation's box open.

    Returns:
        dict: 'menu', 'input' and 'list', each a dict of 'top' and 'bottom'
        in CSS pixels; 'height', the window's; 'rows', the list's entries;
        'whole', how many of them show in full without scrolling.
    """
    return page.driver.execute_script("""
        const at = (id) => {
          const r = document.getElementById(id).getBoundingClientRect();
          return { top: r.top, bottom: r.bottom };
        };
        const list = at('complete'), rows = [...document.querySelectorAll('#complete > div')];
        return { menu: at('treeMenu'), input: at('trInput'), list, height: window.innerHeight,
          rows: rows.length,
          whole: rows.filter((r) => {
            const b = r.getBoundingClientRect();
            return b.top >= list.top && b.bottom <= list.bottom;
          }).length };""")


@pytest.fixture
def crowded(page):
    """The `crowded` library with its tag tree open, in a window the test may
    resize.

    Args:
        page: The WebSIL fixture.

    Yields:
        The page. The window's size is put back after.
    """
    page.open("tree=open", library="crowded")
    yield page
    page.driver.set_window_size(1280, 900)
    # Chrome may report resizing as an error (see test_view.py)
    page.driver.execute_script(
        "window.SIL_ERRORS = window.SIL_ERRORS"
        ".filter((e) => !e.startsWith('ResizeObserver loop'))")


def open_at_bottom(page, op):
    """Open an operation's box from the tree's last tag, Meme, which the
    `crowded` library puts at the window's bottom.

    Args:
        page: The WebSIL fixture (crowded).
        op: The operation's label, eg 'MAP'.

    Returns:
        float: The menu's top before the box opened, in CSS pixels.
    """
    button = tree_button(page, "Meme")
    page.driver.execute_script("arguments[0].scrollIntoView({ block: 'end' })", button)
    open_tree_menu(page, button)
    before = boxes(page)
    assert before["menu"]["bottom"] >= before["height"] - 60, "the menu isn't at the bottom"
    pick_op(page, op)
    page.wait(lambda d: page.visible("#trBox"))
    return before["menu"]["top"]


@pytest.mark.parametrize("op", ["MAP", "SEEALSO", "TAGRENAME"])
@pytest.mark.req("WEB-28", "WEB-40")
def test_a_menu_at_the_bottom_moves_up_for_15_entries(crowded, op):
    # Tall enough for SEEALSO, the last operation, and the list beneath it
    crowded.driver.set_window_size(1280, 960)
    before = open_at_bottom(crowded, op)
    opened = boxes(crowded)["menu"]["top"]
    assert 8 <= opened < before
    tree_type(crowded, "crowd")
    crowded.wait(lambda d: crowded.visible("#complete"))
    b = boxes(crowded)
    # 15 tags, and the text typed as a new one
    assert b["rows"] == 16
    assert b["whole"] >= 15
    assert b["list"]["top"] >= b["input"]["bottom"]
    assert b["list"]["bottom"] <= b["height"]
    assert b["menu"]["top"] == opened


def test_a_menu_with_room_beneath_stays_at_the_pointer(crowded):
    crowded.driver.set_window_size(1280, 1200)
    open_tree_menu(crowded, tree_button(crowded, "Animal"))
    before = boxes(crowded)["menu"]["top"]
    pick_op(crowded, "MAP")
    crowded.wait(lambda d: crowded.visible("#trBox"))
    b = boxes(crowded)
    assert b["height"] - b["input"]["bottom"] > 460, "the window is too short for this test"
    assert b["menu"]["top"] == before


def test_backing_out_puts_the_menu_back(crowded):
    before = open_at_bottom(crowded, "MAP")
    assert boxes(crowded)["menu"]["top"] < before
    pick_op(crowded, "MAP")
    crowded.wait(lambda d: not crowded.visible("#trBox"))
    assert boxes(crowded)["menu"]["top"] == before


@pytest.mark.req("WEB-28", "WEB-40")
def test_in_a_small_window_the_list_scrolls_within_it(crowded):
    crowded.driver.set_window_size(900, 600)
    open_at_bottom(crowded, "MAP")
    tree_type(crowded, "crowd")
    crowded.wait(lambda d: crowded.visible("#complete"))
    b = boxes(crowded)
    assert b["menu"]["top"] == 8
    assert b["rows"] == 16
    assert 1 < b["whole"] < 15
    assert b["list"]["top"] >= b["input"]["bottom"]
    assert b["list"]["bottom"] <= b["height"]
    # Up wraps to the last entry, scrolling it into view
    crowded.el("#trInput").send_keys(Keys.ARROW_UP)
    last = crowded.all("#complete > div")[-1]
    assert last.get_attribute("aria-selected") == "true"
    assert last.rect["y"] + last.rect["height"] <= b["list"]["bottom"]


def test_the_link_list_opens_above_with_all_15_entries(crowded):
    # Room for them above, so the menu needn't leave any beneath
    open_at_bottom(crowded, "LINK")
    tree_type(crowded, "crowd")
    crowded.wait(lambda d: crowded.visible("#complete"))
    b = boxes(crowded)
    assert b["rows"] == b["whole"] == 16
    assert b["list"]["top"] >= 0
    assert b["list"]["bottom"] <= b["input"]["top"]
    crowded.el("#trChild").click()
    crowded.wait(lambda d: crowded.visible("#trChildBox"))


@pytest.mark.req("WEB-28")
def test_the_filter_box_lists_15_tags_by_name(crowded):
    crowded.el("#filterInput").send_keys("crowd")
    crowded.wait(lambda d: crowded.visible("#complete"))
    rows = [r.text.split("\n")[0] for r in crowded.all("#complete > div")]
    # The text match (WEB-47) isn't one of the 15
    assert rows == ["Text Match: crowd"] + [f"Crowd {i:02}" for i in range(1, 16)]
    b = boxes(crowded)
    assert b["whole"] == 16
    assert b["list"]["bottom"] <= b["height"]
