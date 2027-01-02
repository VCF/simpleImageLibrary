"""WebSIL tests: pinned tags (WEB-52), and pinning them from the tag tree's
menu (WEB-40). Two tabs pinning at once are in test_tabs.py.

The test library's tree is Animal/{Cat,Dog}, Meme and the LINK alias
Funny -> Meme; `seealso` adds SEEALSO links in Meme and Animal/Dog, and
`kids` the branches Pet, of five tags to pin, and Herd, of 21 (see KIDS in
conftest.py).
"""

import pytest
from selenium.webdriver.common.action_chains import ActionChains
from selenium.webdriver.common.keys import Keys

from test_selection import toast_says
from test_treemenu import open_tree_menu, ops, pick_op, tree_button
from test_view import key, open_on

pytestmark = pytest.mark.req("WEB-52", "WEB-40")


def saved_pins(page):
    """The pins saved in the browser for the library shown.

    Args:
        page: The WebSIL fixture, opened.

    Returns:
        Optional[list[str]]: In the order saved; None if nothing is saved.
    """
    return page.driver.execute_script(
        "return JSON.parse(localStorage.getItem('websil:pins:' + window.SIL_DATA.library))")


def save_pins(page, text):
    """Save text as the library's pins, behind the page's back.

    Args:
        page: The WebSIL fixture, opened.
        text: What to save, JSON if it is to be readable.

    Returns:
        None
    """
    page.driver.execute_script(
        "localStorage.setItem('websil:pins:' + window.SIL_DATA.library, arguments[0])", text)


def pin(page, button, label="Pin tag"):
    """Pin or unpin a tag tree entry from its menu.

    Args:
        page: The WebSIL fixture, with the tag tree open.
        button: The entry's name button (tree_button).
        label: What the menu is to offer, 'Pin tag' or 'Unpin tag'.

    Returns:
        None
    """
    open_tree_menu(page, button)
    pick_op(page, label)


def pin_label(page, button):
    """What an entry's menu offers first, closing the menu after.

    Args:
        page: The WebSIL fixture, with the tag tree open.
        button: The entry's name button (tree_button).

    Returns:
        str: 'Pin tag' or 'Unpin tag'.
    """
    open_tree_menu(page, button)
    label = ops(page)[0]
    ActionChains(page.driver).send_keys(Keys.ESCAPE).perform()
    page.wait(lambda d: not page.visible("#treeMenu"))
    return label


def test_pinning_acts_at_once_and_says_so(page):
    page.open("tree=open")
    pin(page, tree_button(page, "Animal/Dog"))
    assert not page.visible("#treeMenu")
    assert toast_says(page, "inned") == "Pinned: Animal/Dog"
    assert saved_pins(page) == ["Animal/Dog"]
    assert pin_label(page, tree_button(page, "Animal/Cat")) == "Pin tag"
    pin(page, tree_button(page, "Animal/Dog"), "Unpin tag")
    assert toast_says(page, "Unpinned") == "Unpinned: Animal/Dog"
    assert saved_pins(page) == []
    assert pin_label(page, tree_button(page, "Animal/Dog")) == "Pin tag"


def test_enter_pins_as_it_is_first_in_the_menu(page):
    page.open("tree=open")
    open_tree_menu(page, tree_button(page, "Meme"))
    ActionChains(page.driver).send_keys(Keys.ENTER).perform()
    page.wait(lambda d: saved_pins(page) == ["Meme"])


def test_pins_outlast_a_reload(page):
    page.open("tree=open")
    pin(page, tree_button(page, "Animal/Dog"))
    pin(page, tree_button(page, "Meme"))
    page.open("tree=open")
    assert pin_label(page, tree_button(page, "Animal/Dog")) == "Unpin tag"
    assert pin_label(page, tree_button(page, "Meme")) == "Unpin tag"


def test_an_alias_pins_itself_not_its_target(page):
    page.open("tree=open")
    pin(page, tree_button(page, "Funny"))
    assert saved_pins(page) == ["Funny"]
    assert pin_label(page, tree_button(page, "Meme")) == "Pin tag"


def test_a_see_also_link_pins_its_target(page):
    page.open("tree=open", library="seealso")
    link = tree_button(page, link="Meme/See also - Dog")
    pin(page, link)
    assert toast_says(page, "inned") == "Pinned: Animal/Dog"
    assert saved_pins(page) == ["Animal/Dog"]
    assert pin_label(page, tree_button(page, "Animal/Dog")) == "Unpin tag"
    pin(page, link, "Unpin tag")
    assert saved_pins(page) == []


def test_the_info_text_says_what_a_see_also_link_pins(page):
    page.open("tree=open", library="seealso")
    extra = "This is a see-also link; the tag it points to will be pinned"
    for button, has_extra in ((tree_button(page, "Animal/Dog"), False),
                              (tree_button(page, link="Meme/See also - Dog"), True)):
        open_tree_menu(page, button)
        text = page.el("#trOps .trinfo").get_attribute("aria-label")
        assert text.startswith("Keep this tag in the Pinned tags pane")
        assert (extra in text) is has_extra
        ActionChains(page.driver).send_keys(Keys.ESCAPE).perform()
        page.wait(lambda d: not page.visible("#treeMenu"))


def test_a_tag_is_pinned_once_whatever_its_case(page):
    page.open("tree=open")
    save_pins(page, '["animal/DOG", "Animal/Dog", "Meme"]')
    page.open("tree=open")
    pin(page, tree_button(page, "Animal/Dog"), "Unpin tag")
    assert saved_pins(page) == ["Meme"]


@pytest.mark.parametrize("text", ["not JSON", "{}", "null", '[3, null, ""]'])
def test_unreadable_pins_are_none_and_replaced(page, text):
    page.open("tree=open")
    save_pins(page, text)
    page.open("tree=open")
    pin(page, tree_button(page, "Meme"))
    assert saved_pins(page) == ["Meme"]


def test_each_library_has_its_own_pins(page):
    page.open("tree=open")
    # Another library's, by its folder
    page.driver.execute_script("localStorage.setItem('websil:pins:/elsewhere', '[\"Meme\"]')")
    assert pin_label(page, tree_button(page, "Meme")) == "Pin tag"
    pin(page, tree_button(page, "Animal/Dog"))
    assert page.driver.execute_script(
        "return localStorage.getItem('websil:pins:/elsewhere')") == '["Meme"]'


def test_tags_are_pinned_from_the_full_window_view_s_tree(page):
    open_on(page, "Animal/Dog")
    key(page, "t")
    pin(page, tree_button(page, "Meme"))
    assert toast_says(page, "inned") == "Pinned: Meme"
    assert saved_pins(page) == ["Meme"]
    assert page.visible("#lightbox")


def test_pinning_queues_nothing(page):
    page.open("tree=open")
    pin(page, tree_button(page, "Meme"))
    page.el("#pendingBtn").click()
    page.wait(lambda d: page.el("#pendingBody").text.startswith("Nothing queued."))


# --- Child tags ---------------------------------------------------------

PET = ["Meme", "Pet/Bird", "Pet/Bird/Owl", "Pet/Fish", "Pet/Pup"]
HERD = [f"Herd/Cow {n:02}" for n in range(1, 22)]


def pin_ops(page, path):
    """Open a tag's menu, and give its entries that pin and unpin.

    Args:
        page: The WebSIL fixture, with the tag tree open.
        path: The tag's path.

    Returns:
        list[str]: Their labels. The menu is left open.
    """
    open_tree_menu(page, tree_button(page, path))
    return [label for label in ops(page) if "in" in label and "tag" in label]


def asks(page):
    """Wait for the question asked before many pins.

    Args:
        page: The WebSIL fixture.

    Returns:
        list[str]: Its title, its text and its buttons' labels.
    """
    page.wait(lambda d: page.el("#pinKidsDlg").is_displayed())
    return [e.text for e in page.all("#pinKidsDlg h2, #pinKidsDlg p, #pinKidsDlg button")]


def test_pinning_child_tags_takes_all_below_as_pin_tag_would(page):
    page.open("tree=open", library="kids")
    assert pin_ops(page, "Pet") == ["Pin tag", "Pin all 5 child tags"]
    pick_op(page, "Pin all 5 child tags")
    assert not page.visible("#treeMenu")
    assert toast_says(page, "inned") == "Pinned 5 tags"
    assert sorted(saved_pins(page)) == PET
    assert pin_ops(page, "Pet") == ["Pin tag", "Unpin 5 child tags"]


def test_child_tags_already_pinned_stay_and_others_are_left_alone(page):
    page.open("tree=open", library="kids")
    save_pins(page, '["Funny", "pet/fish", "Meme", "Pet"]')
    assert pin_ops(page, "Pet") == ["Unpin tag", "Pin all 5 child tags", "Unpin 2 child tags"]
    pick_op(page, "Pin all 5 child tags")
    assert toast_says(page, "inned") == "Pinned 3 tags"
    saved = saved_pins(page)
    assert saved[:4] == ["Funny", "pet/fish", "Meme", "Pet"]
    assert sorted(saved[4:]) == ["Pet/Bird", "Pet/Bird/Owl", "Pet/Pup"]
    assert pin_ops(page, "Pet") == ["Unpin tag", "Unpin 5 child tags"]
    pick_op(page, "Unpin 5 child tags")
    assert toast_says(page, "Unpinned") == "Unpinned 5 tags"
    assert saved_pins(page) == ["Funny", "Pet"]


def test_one_child_tag_is_worded_as_one_and_named(page):
    page.open("tree=open", library="kids")
    assert pin_ops(page, "Pet/Bird") == ["Pin tag", "Pin 1 child tag"]
    pick_op(page, "Pin 1 child tag")
    assert toast_says(page, "inned") == "Pinned: Pet/Bird/Owl"
    assert pin_ops(page, "Pet/Bird") == ["Pin tag", "Unpin 1 child tag"]
    pick_op(page, "Unpin 1 child tag")
    assert toast_says(page, "Unpinned") == "Unpinned: Pet/Bird/Owl"
    assert saved_pins(page) == []


@pytest.mark.req("WEB-52", "WEB-42")
def test_a_search_or_closed_branch_leaves_no_child_tag_out(page):
    page.open("tree=open", library="kids")
    page.el("#treeFind").send_keys("fish")
    page.wait(lambda d: not tree_button(page, "Pet/Pup").is_displayed())
    assert pin_ops(page, "Pet") == ["Pin tag", "Pin all 5 child tags"]
    pick_op(page, "Pin all 5 child tags")
    assert sorted(saved_pins(page)) == PET


def test_20_new_pins_are_made_without_asking(page):
    page.open("tree=open", library="kids")
    save_pins(page, '["Herd/Cow 01"]')
    pin(page, tree_button(page, "Herd"), "Pin all 21 child tags")
    assert toast_says(page, "inned") == "Pinned 20 tags"
    assert saved_pins(page) == HERD


def test_more_than_20_new_pins_ask_first(page):
    page.open("tree=open", library="kids")
    save_pins(page, '["Meme"]')
    pin(page, tree_button(page, "Herd"), "Pin all 21 child tags")
    assert asks(page) == ["Are you sure?", "This will pin 21 more tags", "Cancel", "Pin 21 tags"]
    assert page.driver.switch_to.active_element.text == "Cancel"
    assert saved_pins(page) == ["Meme"]
    page.el("#pinKidsGo").click()
    assert toast_says(page, "inned") == "Pinned 21 tags"
    assert saved_pins(page) == ["Meme"] + HERD
    # Unpinning as many doesn't ask
    pin(page, tree_button(page, "Herd"), "Unpin 21 child tags")
    assert toast_says(page, "Unpinned") == "Unpinned 21 tags"
    assert saved_pins(page) == ["Meme"]


@pytest.mark.parametrize("how", ["button", "escape", "enter"])
def test_cancelling_pins_nothing(page, how):
    page.open("tree=open", library="kids")
    pin(page, tree_button(page, "Herd"), "Pin all 21 child tags")
    asks(page)
    if how == "button":
        page.el("#pinKidsCancel").click()
    else:
        k = Keys.ESCAPE if how == "escape" else Keys.ENTER
        ActionChains(page.driver).send_keys(k).perform()
    page.wait(lambda d: not page.el("#pinKidsDlg").is_displayed())
    assert not saved_pins(page)
