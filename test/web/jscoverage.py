"""Function coverage of websil.js by the browser tests (`make webcoverage`).

Chromium's V8 counts calls to each function while the DevTools Profiler's
precise coverage is on. A page's counts go when the browser leaves it, so
conftest.py collects them before every navigation and when the session ends.

V8 only knows the functions it has compiled: one nested inside a function
that never ran isn't reported at all. So the report counts the functions
websil.js declares with `function name(`, found in its source, as entered
when V8 saw a call starting there. Arrow functions and callbacks are listed
only when V8 reported them uncalled, and then only the outermost.
"""

import re

SCRIPT = "/web/websil.js"

DECLARATION = re.compile(r"^[ \t]*(?:async[ \t]+)?(function)[ \t]+([A-Za-z_$][\w$]*)", re.M)


def utf16_offsets(text):
    """Map V8's source offsets, in UTF-16 code units, to string indexes.

    Args:
        text: The script's source.

    Returns:
        list[int]: For each UTF-16 offset, the index of its character.
    """
    index = []
    for i, ch in enumerate(text):
        index.extend([i] * (2 if ord(ch) > 0xFFFF else 1))
    index.append(len(text))
    return index


def line_of(text, index):
    """The line number of a character in a script.

    Args:
        text: The script's source.
        index: The character's string index.

    Returns:
        int: Its line, counting from 1.
    """
    return text.count("\n", 0, index) + 1


def declared_functions(text):
    """Find the functions a script declares with `function name(`.

    Args:
        text: The script's source.

    Returns:
        dict[int, str]: Name by the string index of its `function` keyword.
    """
    return {m.start(1): m.group(2) for m in DECLARATION.finditer(text)}


class JsCoverage:
    """Call counts for websil.js gathered across the pages of a session.

    Attributes:
        driver: The Chromium WebDriver.
        seen: Every function V8 reported, as {(start, end): name}, in
            UTF-16 offsets.
        called: The (start, end) ranges V8 saw called at least once.
    """

    def __init__(self, driver):
        """Start precise coverage in the browser.

        Args:
            driver: A Chromium WebDriver, before it loads the page.
        """
        self.driver = driver
        self.seen = {}
        self.called = set()
        driver.execute_cdp_cmd("Profiler.enable", {})
        driver.execute_cdp_cmd(
            "Profiler.startPreciseCoverage", {"callCount": True, "detailed": False})

    def take(self):
        """Add the current page's counts, which V8 then resets.

        Returns:
            None
        """
        result = self.driver.execute_cdp_cmd("Profiler.takePreciseCoverage", {})
        self.add(result["result"])

    def add(self, scripts):
        """Merge V8's coverage of websil.js into the totals.

        Args:
            scripts: takePreciseCoverage's `result`, a list of
                {url, functions: [{functionName, ranges: [{startOffset,
                endOffset, count}]}]}.

        Returns:
            None
        """
        for script in scripts:
            if not script["url"].endswith(SCRIPT):
                continue
            for fn in script["functions"]:
                whole = fn["ranges"][0]
                key = (whole["startOffset"], whole["endOffset"])
                self.seen[key] = fn["functionName"]
                if whole["count"]:
                    self.called.add(key)

    def report(self, text):
        """Describe which of websil.js's functions the tests never entered.

        Args:
            text: websil.js's source, as served.

        Returns:
            str: The report.
        """
        to_index = utf16_offsets(text)
        entered = {to_index[start] for start, _ in self.called}
        declared = declared_functions(text)
        missed = [(i, name) for i, name in sorted(declared.items()) if i not in entered]
        hit = len(declared) - len(missed)
        out = [
            f"Function coverage: {hit} of {len(declared)} functions declared in "
            f"websil.js entered by the browser tests "
            f"({100 * hit // len(declared) if declared else 0}%)",
            "",
            "Never entered:",
        ]
        out += [f"    {name} (line {line_of(text, i)})" for i, name in missed]
        if not missed:
            out.append("    (none)")
        uncalled = [k for k in self.seen if k not in self.called]
        outer = sorted(
            (start, end) for start, end in uncalled
            if to_index[start] not in declared
            and not any(s <= start and end <= e and (s, e) != (start, end)
                        for s, e in uncalled)
        )
        out += ["", "Arrow functions and callbacks never run (outermost only):"]
        for start, _ in outer:
            source = text[to_index[start]:].split("\n", 1)[0].strip()
            out.append(f"    line {line_of(text, to_index[start])}: {source[:70]}")
        if not outer:
            out.append("    (none)")
        return "\n".join(out) + "\n"
