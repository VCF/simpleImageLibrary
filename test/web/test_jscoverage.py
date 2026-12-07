"""Tests for jscoverage.py, the report behind `make webcoverage`.

These need no browser: they feed JsCoverage the data V8's
Profiler.takePreciseCoverage returns, for a small made-up script.
"""

import pytest

from jscoverage import JsCoverage, code_lines, declared_functions, run_segments, utf16_offsets

pytestmark = pytest.mark.req("TECH-02")

# '🐕' is two UTF-16 code units, as V8 counts offsets, but one character
SOURCE = """\
(() => {
  const dog = '🐕';
  function used() {
    return [1].map((n) => n + 1);
  }
  function unused() {
    return () => 1;
  }
  async function neverAwaited() {}
  const onClick = () => {
    const inner = () => 2;
  };
  used();
})();
"""


def offset(text, needle):
    """V8's offset of a piece of the source, in UTF-16 code units.

    Args:
        text: The source.
        needle: Text found once in it.

    Returns:
        int
    """
    return len(text[:text.index(needle)].encode("utf-16-le")) // 2


def fn(name, start, end, count):
    """One function's entry, as takePreciseCoverage gives it.

    Args:
        name: V8's function name.
        start: Text the function starts with.
        end: Text the function ends with.
        count: Calls.

    Returns:
        dict
    """
    s = offset(SOURCE, start)
    e = offset(SOURCE, end) + len(end.encode("utf-16-le")) // 2
    return {"functionName": name,
            "ranges": [{"startOffset": s, "endOffset": e, "count": count}]}


def coverage(*functions, url="http://127.0.0.1:1/lib/web/websil.js"):
    """A JsCoverage holding one take of the made-up script.

    Args:
        *functions: Entries from fn().
        url: The script's address.

    Returns:
        JsCoverage
    """
    cov = JsCoverage(None)
    cov.add([{"url": url, "functions": list(functions)}])
    return cov


def report_of(cov):
    """The report's lines.

    Args:
        cov: A JsCoverage.

    Returns:
        list[str]
    """
    return cov.report(SOURCE).splitlines()


def test_offsets_count_characters_outside_the_bmp_twice():
    index = utf16_offsets(SOURCE)
    assert index[offset(SOURCE, "function used")] == SOURCE.index("function used")


def test_declared_functions_are_found_by_name():
    assert sorted(declared_functions(SOURCE).values()) == ["neverAwaited", "unused", "used"]


def test_report_lists_declared_functions_never_entered():
    cov = coverage(
        fn("", "(() =>", "})()", 1),
        fn("used", "function used", "+ 1);\n  }", 1),
        fn("", "(n) =>", "n + 1", 1),
        fn("unused", "function unused", "1;\n  }", 0),
        fn("neverAwaited", "async function", "{}", 0),
        fn("onClick", "() => {\n    const inner", "};\n  used", 0),
    )
    lines = report_of(cov)
    assert lines[0].startswith("Function coverage: 1 of 3 functions declared in websil.js")
    assert "(33%)" in lines[0]
    assert "    unused (line 6)" in lines
    assert "    neverAwaited (line 9)" in lines
    assert not any("used (line 3)" in line and "un" not in line for line in lines)


def test_report_lists_only_the_outermost_callbacks_never_run():
    cov = coverage(
        fn("", "(() =>", "})()", 1),
        fn("unused", "function unused", "1;\n  }", 0),
        fn("", "() => 1", "() => 1", 0),
        fn("onClick", "() => {\n    const inner", "};\n  used", 0),
        fn("inner", "() => 2", "() => 2", 0),
    )
    lines = report_of(cov)
    start = lines.index("Arrow functions and callbacks never run (outermost only):") + 1
    callbacks = lines[start:lines.index("", start)]
    assert callbacks == ["    line 10: () => {"]


def test_a_call_on_any_page_counts():
    cov = coverage(fn("used", "function used", "+ 1);\n  }", 0))
    cov.add([{"url": "http://127.0.0.1:1/edge/web/websil.js",
              "functions": [fn("used", "function used", "+ 1);\n  }", 2)]}])
    assert "    used (line 3)" not in report_of(cov)


def test_other_scripts_are_ignored():
    cov = coverage(fn("used", "function used", "+ 1);\n  }", 1),
                   url="http://127.0.0.1:1/lib/web/imageData.js")
    assert cov.seen == {}
    assert "    used (line 3)" in report_of(cov)


def span(start, end, count):
    """A V8 range, by UTF-16 offsets.

    Args:
        start: First offset.
        end: Offset after the last.
        count: Runs.

    Returns:
        dict
    """
    return {"startOffset": start, "endOffset": end, "count": count}


def test_run_segments_give_each_offset_its_innermost_count():
    ranges = [span(0, 100, 1), span(10, 50, 0), span(20, 30, 4), span(60, 70, 0)]
    assert run_segments(ranges) == [
        (0, 10, 1), (10, 20, 0), (20, 30, 4), (30, 50, 0), (50, 60, 1), (60, 70, 0),
        (70, 100, 1)]


def test_code_lines_leave_out_comments_blanks_and_punctuation():
    text = "a();\n\n  // note\n  /**\n   * doc\n   */\n});\nb = 1;"
    assert sorted(code_lines(text)) == [1, 8]


def test_line_report_marks_lines_never_run_and_partly_run():
    callback = fn("", "(n) =>", "n + 1", 1)
    # The callback's '+ 1' never ran, as if a branch were never taken
    end = offset(SOURCE, ");\n  }\n  function unused")
    callback["ranges"].append(
        {"startOffset": offset(SOURCE, " + 1);"), "endOffset": end, "count": 0})
    cov = coverage(
        fn("", "(() =>", "})()", 1),
        fn("used", "function used", "+ 1);\n  }", 1),
        callback,
        fn("unused", "function unused", "1;\n  }", 0),
    )
    lines = report_of(cov)
    listed = lines[lines.index("Never run, or in part (~):") + 1:]
    assert [" ".join(ln.split(":")[0].split()) for ln in listed] == ["~ 4", "6-7"]
    assert listed[1].endswith("function unused() {")
    assert [ln for ln in lines if ln.startswith("Line coverage:")] == [
        "Line coverage: 7 of 10 lines of code in websil.js run in full (70%); "
        "1 run in part, as a branch on them never ran"]
