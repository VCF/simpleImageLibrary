"""Shared fixtures for WebSIL browser tests (run with `make webtest`).

A session builds one small library with `sil`, serves it over HTTP from
127.0.0.1, and drives a headless browser through Selenium. The page is
served rather than opened from file:// because snap browsers (Firefox and
Chromium on stock Ubuntu) can't read the host's /tmp, where pytest puts the
library.

The browser is found on PATH: chromedriver (Mint's chromium deb), then
geckodriver, then the snap commands firefox.geckodriver and
chromium.chromedriver. chromedriver is given the chromium beside it, as
left to itself it prefers Google Chrome, whose version may not match.
Override with environment variables:
  WEBTEST_DRIVER  - path to a chromedriver or geckodriver
  WEBTEST_BROWSER - path to the browser binary that driver should start
  WEBTEST_COVERAGE - file for a report of websil.js's functions the tests
                     never enter (`make webcoverage`; Chromium only)
"""

import functools
import http.server
import os
import re
import shutil
import subprocess
import threading
from pathlib import Path

import pytest
from selenium import webdriver
from selenium.webdriver.common.by import By
from selenium.webdriver.support.ui import WebDriverWait

from jscoverage import JsCoverage

PROJECT_ROOT = Path(__file__).resolve().parents[2]
IMAGES = PROJECT_ROOT / "test" / "data" / "images"
COVERAGE = os.environ.get("WEBTEST_COVERAGE")

# The test library: tag tree Animal/{Cat,Dog} and Meme, with
#   plasma.png       Animal/Dog        named 'Spotted dog' (Spotted dog~2)
#   animated.gif     Meme              named 'spotted dog' (spotted dog~1)
#   transparent.png  Animal/Cat, Meme  no name
# plus the LINK alias Funny -> Meme, and the REMAP Doge -> Animal/Dog. The
# names share one, so are numbered by hash: animated.gif's sorts first
MANIFEST = f"""\
LINK=Funny -> Meme
REMAP=Doge -> Animal/Dog
TAG=Animal/Dog
"Spotted  dog"
{IMAGES}/plasma.png
TAG=Meme
NAME=spotted dog
{IMAGES}/animated.gif
TAG=Animal/Cat,Meme
{IMAGES}/transparent.png
"""

# The video library: a generated WebM (see video_clip), named so it sorts
# first among the two images of the same day, then plasma.png. SHRINKVID is
# off by default, so the clip is stored as is and shown as a video
VIDEO_MANIFEST = """\
TAG=Clip
NAME=Short  clip
{clip}
TAG=Animal/Dog
{images}/plasma.png
"""

# Driver commands to look for, in order: the kind of browser each drives,
# and the browser command to start, or None for the driver's own choice
DRIVERS = [
    ("chromedriver", "chrome", "chromium"),
    ("geckodriver", "firefox", None),
    ("firefox.geckodriver", "firefox", None),
    ("chromium.chromedriver", "chrome", None),
]

INSTALL_HINT = (
    "No WebDriver found for the WebSIL tests. Install one of:\n"
    "  Linux Mint:   sudo apt install chromium   (includes chromedriver)\n"
    "  Ubuntu:       the firefox or chromium snap (includes its driver)\n"
    "or set WEBTEST_DRIVER (and WEBTEST_BROWSER) to a driver and browser."
)


def pytest_configure(config):
    """Register the req marker, so pytest doesn't warn about it.

    Tests name the requirements they cover with eg
    `@pytest.mark.req("WEB-01")`, or a module's `pytestmark`. `make trace`
    reads them from the source; pytest itself only needs them registered.

    Args:
        config: The pytest configuration.
    """
    config.addinivalue_line(
        "markers", "req(*ids): requirement IDs from docs/requirements.md")


# Images the `busy` library adds, by day. February 2021 starts on a Monday, so
# its calendar runs from January 31 to March 6
BUSY = {"2021-01-31": 2, "2021-02-03": 1, "2021-02-10": 25, "2021-02-11": 50,
        "2021-02-12": 60, "2021-03-06": 3}


@pytest.fixture(scope="session")
def site(tmp_path_factory):
    """Build the test library, plus one whose page data was never built.

    Args:
        tmp_path_factory: pytest's session temporary folder factory.

    Returns:
        Path: The folder served to the browser, holding `lib/` (the test
        library), `unbuilt/` (lib's page without web/imageData.js) and
        `undated/` (lib with plasma.png's date blanked, as in a library
        made before SIL recorded dates) and `edge/` (lib with
        transparent.png's size given as 261,500 bytes, in the last
        kilobyte below the statistics bin edge of 256 KB), `tied` (lib
        with animated.gif's size given as transparent.png's),
        `hexaccent` (lib with WEBACCENT #3366cc), `ratio` (lib with
        WEBPIXELRATIO 1.5), `bare` (lib with transparent.png untagged
        and animated.gif unnamed), `busy` (lib with untagged GIFs added to
        its data, see BUSY) and `video` (VIDEO_MANIFEST's library).
    """
    root = tmp_path_factory.mktemp("websil")
    home = root / "home"
    home.mkdir()
    manifest = root / "m.txt"
    manifest.write_text(MANIFEST)
    # HOME in the sandbox keeps the user's ~/.sil.conf out of the build
    env = dict(os.environ, HOME=str(home))
    subprocess.run(
        [PROJECT_ROOT / "sil", f"LIBRARY={root / 'lib'}", "BUILDWEB", manifest],
        cwd=root, env=env, check=True, capture_output=True,
    )
    clip = video_clip(root / "media  in")
    manifest = root / "video m.txt"
    manifest.write_text(VIDEO_MANIFEST.format(clip=clip, images=IMAGES))
    subprocess.run(
        [PROJECT_ROOT / "sil", f"LIBRARY={root / 'video'}", "BUILDWEB", manifest],
        cwd=root, env=env, check=True, capture_output=True,
    )
    unbuilt = root / "unbuilt"
    (unbuilt / "web").mkdir(parents=True)
    shutil.copy(root / "lib" / "WebSIL.html", unbuilt)
    for name in ("websil.js", "websil.css"):
        shutil.copy(root / "lib" / "web" / name, unbuilt / "web")
    variant(root, "undated", (r'(\["[0-9a-f]+","png",417106,)"[0-9-]+"', r"\1null"))
    variant(root, "edge", (r'(\["[0-9a-f]+","png",)185564,', r"\g<1>261500,"))
    variant(root, "tied", (r'(\["[0-9a-f]+","gif",)25353,', r"\g<1>185564,"))
    variant(root, "hexaccent", (r'"accent":"blue"', '"accent":"#3366cc"'))
    variant(root, "ratio", (r'"pixelRatio":null', '"pixelRatio":1.5'))
    variant(root, "bare",
            (r'(\["[0-9a-f]+","png",185564,"[0-9-]+",)\[[0-9,]+\]', r"\1[]"),
            (r'(\["[0-9a-f]+","gif",25353,"[0-9-]+",\[[0-9,]*\]),"[^"]*"', r"\1"))
    rows = "".join(
        f"for (let i = 0; i < {n}; i++) window.SIL_DATA.images.push("
        f"['{day.replace('-', '')}' + String(i).padStart(32, '0'), 'gif', 1000, '{day}', []]);\n"
        for day, n in BUSY.items())
    variant(root, "busy", (r"\Z", "\n" + rows))
    return root


def video_clip(folder):
    """Generate a small silent video for the video library, with ffmpeg.

    Generated rather than kept in test/data, so the repository holds no
    binary video. VP9 in WebM plays in both Chromium and Firefox.

    Args:
        folder: Folder to create and write the clip in.

    Returns:
        Path: The clip, 64 x 48 pixels, 1 second at 10 frames a second.
    """
    folder.mkdir()
    clip = folder / "short  clip.webm"
    subprocess.run(
        ["ffmpeg", "-v", "error", "-f", "lavfi",
         "-i", "testsrc=size=64x48:rate=10:duration=1",
         "-c:v", "libvpx-vp9", "-pix_fmt", "yuv420p", clip],
        check=True, capture_output=True,
    )
    return clip


def variant(root, name, *edits):
    """Copy the test library, changing its page data.

    Args:
        root: The site folder, holding `lib/`.
        name: The copy's folder name.
        *edits: (pattern, replacement) pairs, as for re.sub, each pattern
            matching exactly once in imageData.js.

    Returns:
        None
    """
    shutil.copytree(root / "lib", root / name)
    data = root / name / "web" / "imageData.js"
    text = data.read_text()
    for pattern, replacement in edits:
        text, n = re.subn(pattern, replacement, text)
        assert n == 1, f"{pattern} not found once in imageData.js"
    data.write_text(text)


@pytest.fixture(scope="session")
def server(site):
    """Serve the site folder over HTTP on a free local port.

    Args:
        site: The folder from the `site` fixture.

    Yields:
        str: The base URL, eg 'http://127.0.0.1:41234'.
    """

    class QuietHandler(http.server.SimpleHTTPRequestHandler):
        def log_message(self, *args):
            pass

    handler = functools.partial(QuietHandler, directory=str(site))
    httpd = http.server.ThreadingHTTPServer(("127.0.0.1", 0), handler)
    thread = threading.Thread(target=httpd.serve_forever, daemon=True)
    thread.start()
    yield f"http://127.0.0.1:{httpd.server_port}"
    httpd.shutdown()
    httpd.server_close()


def find_driver():
    """Choose the WebDriver and browser to test with.

    Returns:
        tuple[str, str, str | None]: (driver path, 'chrome' or 'firefox',
        browser binary path or None for the driver's default).
        Ends the session with INSTALL_HINT if no driver is found, or if
        coverage is asked for and the driver isn't Chromium's.
    """
    binary = os.environ.get("WEBTEST_BROWSER") or None
    forced = os.environ.get("WEBTEST_DRIVER")
    if forced:
        kind = "firefox" if "gecko" in Path(forced).name else "chrome"
        return forced, kind, binary
    for command, kind, browser in DRIVERS:
        path = shutil.which(command)
        if path and not (COVERAGE and kind != "chrome"):
            return path, kind, binary or (browser and shutil.which(browser))
    need = "Coverage needs Chromium and its chromedriver.\n" if COVERAGE else ""
    pytest.exit(need + INSTALL_HINT, returncode=1)


@pytest.fixture(scope="session")
def driver(site):
    """Start one headless browser for the whole session.

    With WEBTEST_COVERAGE set, the browser counts calls to websil.js's
    functions, and the report is written there as the session ends.

    Args:
        site: The folder from the `site` fixture, for websil.js's source.

    Yields:
        selenium.webdriver.Remote: The browser, at a 1280x900 window, with
        a `coverage` attribute: a JsCoverage, or None.
    """
    path, kind, binary = find_driver()
    if COVERAGE:
        Path(COVERAGE).unlink(missing_ok=True)
    if kind == "firefox":
        opts = webdriver.FirefoxOptions()
        opts.add_argument("-headless")
        if binary:
            opts.binary_location = binary
        browser = webdriver.Firefox(
            options=opts, service=webdriver.FirefoxService(executable_path=path))
    else:
        opts = webdriver.ChromeOptions()
        opts.add_argument("--headless=new")
        if binary:
            opts.binary_location = binary
        browser = webdriver.Chrome(
            options=opts, service=webdriver.ChromeService(executable_path=path))
    browser.set_window_size(1280, 900)
    browser.coverage = JsCoverage(browser) if COVERAGE else None
    yield browser
    if browser.coverage:
        browser.coverage.take()
        source = (site / "lib" / "web" / "websil.js").read_text()
        Path(COVERAGE).write_text(browser.coverage.report(source))
    browser.quit()


def collect(driver):
    """Keep the current page's coverage counts, before the browser leaves it.

    Args:
        driver: The browser from the `driver` fixture.

    Returns:
        None
    """
    if driver.coverage:
        driver.coverage.take()


def pytest_terminal_summary(terminalreporter):
    """Show the coverage report after the test results.

    Args:
        terminalreporter: pytest's terminal reporter.
    """
    if COVERAGE and Path(COVERAGE).exists():
        terminalreporter.section("websil.js coverage")
        terminalreporter.write(Path(COVERAGE).read_text())


class WebSIL:
    """The WebSIL page in the test browser, with helpers for the tests.

    Attributes:
        driver: The Selenium browser.
        base: The server's base URL.
    """

    def __init__(self, driver, base):
        """Wrap a browser for one test.

        Args:
            driver: The Selenium browser.
            base: The server's base URL.
        """
        self.driver = driver
        self.base = base

    def open(self, settings="", library="lib"):
        """Load a library's page afresh, with settings in its address.

        Args:
            settings: Address fragment without '#', eg 'tag=Animal'.
            library: Folder under the site, eg 'lib' or 'unbuilt'.

        Returns:
            WebSIL: self, once the page has started.
        """
        collect(self.driver)
        # A change of fragment alone doesn't reload a page
        self.driver.get("about:blank")
        url = f"{self.base}/{library}/WebSIL.html" + (f"#{settings}" if settings else "")
        self.driver.get(url)
        self.wait(lambda d: d.execute_script(
            "return document.readyState === 'complete'"))
        return self

    def wait(self, condition, timeout=5):
        """Wait for a condition on the browser.

        Args:
            condition: Function of the driver, true when done.
            timeout: Seconds before failing.

        Returns:
            The condition's final value.
        """
        return WebDriverWait(self.driver, timeout).until(condition)

    def el(self, css):
        """The first element matching a CSS selector.

        Args:
            css: CSS selector, eg '#count'.

        Returns:
            selenium.webdriver.remote.webelement.WebElement
        """
        return self.driver.find_element(By.CSS_SELECTOR, css)

    def all(self, css):
        """Every element matching a CSS selector.

        Args:
            css: CSS selector, eg '#grid .tile'.

        Returns:
            list[WebElement]
        """
        return self.driver.find_elements(By.CSS_SELECTOR, css)

    def count(self):
        """The image count beside the filter box.

        Returns:
            str: eg '3', or '2 / 3' while filters hide some.
        """
        return self.el("#count").text

    def wait_count(self, expected):
        """Wait for the image count to read a value.

        Args:
            expected: eg '2 / 3'.

        Returns:
            None. Fails with the last count seen on timeout.
        """
        try:
            self.wait(lambda d: self.count() == expected)
        except Exception:
            assert self.count() == expected

    def chips(self):
        """The filter chips' text, in order.

        Returns:
            list[str]: eg ['Animal', '!Meme'].
        """
        # The chip's own text node, without its remove button's ×
        return self.driver.execute_script(
            "return [...document.querySelectorAll('#filterChips .chip')]"
            ".map((c) => c.firstChild.textContent)")

    def visible(self, css):
        """Whether an element is shown, ie has no hidden attribute.

        Args:
            css: CSS selector.

        Returns:
            bool
        """
        return self.el(css).get_attribute("hidden") is None

    def errors(self):
        """Errors the page's JavaScript caught, from window.SIL_ERRORS.

        Returns:
            list[str]
        """
        return self.driver.execute_script("return window.SIL_ERRORS || []")


@pytest.fixture
def page(driver, server):
    """The WebSIL page, with a clean slate for each test.

    Clears the browser's storage (theme, tile fit, queued changes) first,
    and fails the test afterwards if the page raised any JavaScript error.

    Yields:
        WebSIL: Not yet opened; call page.open().
    """
    collect(driver)
    driver.get(f"{server}/lib/WebSIL.html")
    driver.execute_script("localStorage.clear(); sessionStorage.clear();")
    sil = WebSIL(driver, server)
    yield sil
    assert sil.errors() == []
