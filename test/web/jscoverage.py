"""Function and line coverage of websil.js by the browser tests.

`make webcoverage` writes the report.

Chromium's V8 counts calls to each function, and runs of each block within
it, while the DevTools Profiler's precise coverage is on. A page's counts go
when the browser leaves it, so conftest.py collects them before every
navigation and when the session ends.

V8 only knows the functions it has compiled: one nested inside a function
that never ran isn't reported at all. So the report counts the functions
websil.js declares with `function name(`, found in its source, as entered
when V8 saw a call starting there. Arrow functions and callbacks are listed
only when V8 reported them uncalled, and then only the outermost.

Blocks are what V8 counts within a function: each branch of an if, a loop's
body, a ternary's or `&&`/`||`'s right hand, code after a return. V8 gives
a block's range only where its count differs from the range around it, so
each character's count is that of the innermost range holding it. A line of
code is run if every character of its code ran on some page; a line partly
run had a branch that never did.
"""

import re

SCRIPT = "/web/websil.js"

DECLARATION = re.compile(r"^[ \t]*(?:async[ \t]+)?(function)[ \t]+([A-Za-z_$][\w$]*)", re.M)

# Not code on their own: a line of just these, eg `});`, isn't counted
PUNCTUATION = set(" \t{}()[];,")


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


def run_segments(ranges):
    """Split nested ranges into the spans each innermost range decides.

    Args:
        ranges: V8 ranges, {startOffset, endOffset, count}, each nested in
            or apart from every other, as V8 gives a script's functions'.

    Returns:
        list[tuple[int, int, int]]: (start, end, count) spans, in order.
    """
    spans, stack, pos = [], [], 0

    def close_to(limit):
        nonlocal pos
        while stack and stack[-1][0] <= limit:
            end, count = stack.pop()
            if end > pos:
                spans.append((pos, end, count))
                pos = end

    for r in sorted(ranges, key=lambda r: (r["startOffset"], -r["endOffset"])):
        start = r["startOffset"]
        close_to(start)
        if stack and start > pos:
            spans.append((pos, start, stack[-1][1]))
        pos = max(pos, start)
        stack.append((r["endOffset"], r["count"]))
    close_to(float("inf"))
    return spans


def code_lines(text):
    """The lines of a script that hold code, and their code's characters.

    Args:
        text: The script's source.

    Returns:
        dict[int, list[int]]: By line number, the string indexes of its
        code: not blank, a comment line or only punctuation.
    """
    lines, start = {}, 0
    for number, line in enumerate(text.split("\n"), 1):
        bare = line.strip()
        if bare and not bare.startswith(("//", "/*", "*")):
            code = [start + i for i, ch in enumerate(line) if ch not in PUNCTUATION]
            if code:
                lines[number] = code
        start += len(line) + 1
    return lines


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
        ran: A byte per UTF-16 offset, 1 where code ran on some page.
    """

    def __init__(self, driver):
        """Start precise coverage in the browser.

        Args:
            driver: A Chromium WebDriver, before it loads the page, or None
                to fill in the counts with add().
        """
        self.driver = driver
        self.seen = {}
        self.called = set()
        self.ran = bytearray()
        if driver:
            self.start()

    def start(self):
        """Start counting in the browser's current tab, which each tab needs.

        Returns:
            None
        """
        self.driver.execute_cdp_cmd("Profiler.enable", {})
        self.driver.execute_cdp_cmd(
            "Profiler.startPreciseCoverage", {"callCount": True, "detailed": True})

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
            ranges = []
            for fn in script["functions"]:
                whole = fn["ranges"][0]
                key = (whole["startOffset"], whole["endOffset"])
                self.seen[key] = fn["functionName"]
                if whole["count"]:
                    self.called.add(key)
                ranges += fn["ranges"]
            for start, end, count in run_segments(ranges):
                if count:
                    if end > len(self.ran):
                        self.ran.extend(bytes(end - len(self.ran)))
                    self.ran[start:end] = b"\x01" * (end - start)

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
        return "\n".join(out + [""] + self.line_report(text, to_index)) + "\n"

    def line_report(self, text, to_index):
        """List the lines of code that never ran, or only partly.

        Args:
            text: websil.js's source.
            to_index: utf16_offsets(text).

        Returns:
            list[str]: The report's lines.
        """
        ran = bytearray(len(text))
        for offset, flag in enumerate(self.ran):
            if flag and offset < len(to_index) - 1:
                ran[to_index[offset]] = 1
        lines = code_lines(text)
        state = {}
        for number, code in lines.items():
            done = sum(ran[i] for i in code)
            if done < len(code):
                state[number] = "partly" if done else "never"
        out = [
            f"Line coverage: {len(lines) - len(state)} of {len(lines)} lines of code in "
            f"websil.js run in full ({100 * (len(lines) - len(state)) // len(lines)}%); "
            f"{sum(v == 'partly' for v in state.values())} run in part, as a branch on "
            f"them never ran",
            "",
            "Never run, or in part (~):",
        ]
        source = text.split("\n")
        numbers = sorted(state)
        while numbers:
            first = last = numbers.pop(0)
            # A run of lines alike, across lines with no code
            while numbers and state[numbers[0]] == state[first] and all(
                    n not in lines for n in range(last + 1, numbers[0])):
                last = numbers.pop(0)
            mark = "~" if state[first] == "partly" else " "
            where = f"{first}" if first == last else f"{first}-{last}"
            out.append(f"  {mark} {where:>9}: {source[first - 1].strip()[:66]}")
        if not state:
            out.append("    (none)")
        return out
