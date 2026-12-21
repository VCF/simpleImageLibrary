"""WebSIL draws nothing with CSS generated content (::before, ::after).

Tor Browser shows no generated content on a page opened as a file, so
marks, rails and hover names are real elements instead (docs/conventions.md,
"Web page").
"""

import pytest

# JavaScript: the selectors of every rule, in every stylesheet and nested
# block (@media and the like), that gives ::before or ::after content
GENERATED = """
const found = [];
const walk = (rules) => {
  for (const r of rules) {
    if (r.cssRules) walk(r.cssRules);
    if (r.selectorText && /::?(before|after)/i.test(r.selectorText)
        && r.style && r.style.getPropertyValue('content')) found.push(r.selectorText);
  }
};
for (const s of document.styleSheets) walk(s.cssRules);
return found;
"""


@pytest.mark.req("WEB-01")
def test_no_stylesheet_rule_gives_before_or_after_content(page):
    page.open()
    page.wait_count("3")
    assert page.driver.execute_script("return document.styleSheets.length") > 0
    assert page.driver.execute_script(GENERATED) == []
    # The check finds one, even nested
    page.driver.execute_script(
        "const s = document.createElement('style');"
        "s.textContent = '@media all { .probe::after { content: \"x\"; } }';"
        "document.head.append(s);")
    assert page.driver.execute_script(GENERATED) == [".probe::after"]
