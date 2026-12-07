"""Tests for jscoverage.py, the report behind `make webcoverage`.

These need no browser: they feed JsCoverage the data V8's
Profiler.takePreciseCoverage returns, for a small made-up script.
"""

from jscoverage import JsCoverage, declared_functions, utf16_offsets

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
    cov = JsCoverage.__new__(JsCoverage)
    cov.seen, cov.called = {}, set()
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
    callbacks = lines[lines.index("Arrow functions and callbacks never run (outermost only):") + 1:]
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
