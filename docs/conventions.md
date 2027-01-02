# Coding conventions

Implementation conventions for SIL, for both human and agent use. Requirements
live in [requirements.md](./requirements.md); parameter specs in
[parameters.md](./parameters.md).

## Layout

| Path                 | Purpose                                             |
| -------------------- | --------------------------------------------------- |
| `sil.sh` (`sil`)     | Entry point; sources libraries via `srcLib`         |
| `src/<name>.sh`      | Function libraries, loaded with `srcLib "<name>"`   |
| `src/cropMatch.py`   | Matches crops with OpenCV, run by `src/crop.sh` (see [Python](#python)) |
| `tools/<name>.sh`    | Utility scripts run on their own, beside SIL, using its libraries. Included in releases |
| `test/<name>.bats`   | Tests for `src/<name>.sh` or `tools/<name>.sh`. `report.sh` is tested in `manifest.bats`, as it only serves manifests; `fetch.bats` covers what `ingest.bats` can't test with real downloads |
| `test/test_helper.bash` | Shared test setup (`load test_helper`)           |
| `test/web/`          | WebSIL browser tests (pytest + Selenium); fixtures in `conftest.py` |
| `templates/`         | Files copied when creating a new library            |
| `templates/web/`     | The WebSIL page, copied into a library by `BUILDWEB`. Plain JavaScript (JSDoc) and CSS, no libraries, as it must run from `file://` with nothing outside the library |
| `.shellcheckrc`      | Lint settings for `make lint`                       |
| `test/traceability.sh` | `make trace`: the requirement coverage report, `docs/traceability.md` |
| `test/coverage.sh`   | `make coverage`: functions in `sil.sh`, `src/` and `tools/` no BATS test enters, and commands never run, traced through a hook at the top of `src/utils.sh` |
| `test/jobs.sh`       | How many tests `make test`, `test-spaces` and `webtest` run at once, from the cores and installed runners |
| `test/quick.sh`      | `make test-quick`: picks and runs the BATS files for what changed |
| `test/runTimed.sh`   | Times suite runs and estimates finish times (`make eta`), per suite and job count |
| `test/bashCommands.awk` | The commands in a bash file, by line, for `make coverage` |
| `test/web/jscoverage.py` | `make webcoverage`: functions, lines and branches in `websil.js` no browser test runs, counted by Chromium |

## Naming

* Functions: `camelCase`, declared as `function name {`
* Parameters: global `SIL_<NAME>` (uppercase), set only by `src/params.sh`
* Internal globals: `_sil` prefix (`_silArgs`, `_silParamType`). Never use the
  `SIL_` prefix for anything that is not a parameter
* Function variables: always `local`

## Bash gotchas

* `srcLib` sources files from *inside a function*. Any `declare` at file level
  in `src/` must use `-g` (`declare -gA`, `declare -ga`) or it will vanish when
  `srcLib` returns
* Set variables by name with `printf -v "$name" '%s' "$value"`. Never `eval`
  values from manifests or conf files
* bats runs tests under `set -e`: `(( x++ ))` fails when `x` is 0. Use
  `x=$(( x + 1 ))`
* `msgError` inside `$(...)` only exits that subshell, not SIL. A function that
  may halt should return its result through a caller-named variable
  (`printf -v "$resultVar"`, see `shrinkImage`) rather than STDOUT
* A function returning through a caller-named variable must prefix its own
  locals with `_` (`local _hash`). Otherwise a caller choosing the same name
  (`storeImage file hash`) gets the function's local set, not its own
* Whatever a function caches in a global is lost when it runs inside `$(...)` or
  a pipeline. Fill the cache first, in the shell that calls it repeatedly: see
  `namesLoad`, which otherwise reads the names file again for every use
* `BASH_REMATCH` is overwritten by every `=~` match, including inside called
  functions. Copy captures to a local straight after the match
* Read files with `while IFS= read -r line || [[ -n "$line" ]]` to keep
  backslashes and the final unterminated line

## Python

Bash is SIL's language. Python is only for the browser tests and
`src/cropMatch.py`, which matches crops with OpenCV (TECH-01, REQ-21). Don't add
it elsewhere without a requirement that says so

* It stays optional: call `requirePythonModule` where it is about to be used, and
  nowhere else. The package goes in the README's package table
* Run it as `python3 -I`, so that nothing in the user's own folders is imported
* Bash keeps the library, settings and messages: the helper is given folders and
  hashes, and prints results. Bash also reads the pictures, by the tools that know
  every format SIL stores
* Google-style docstrings, at most 100 characters a line; `make lint` checks both
* Test it through the bash that calls it. A test needing the package skips
  without it (`needOpenCv` in `test/crop.bats`)

## Messaging (UI-01, UI-02)

Use the `msg*` functions in `src/utils.sh`, never bare `echo` for user
messages. All messages go to STDERR. The exception is `showHelp`, which writes
plain text to STDOUT, as help is the requested result.

| Function   | Use                                     |
| ---------- | --------------------------------------- |
| `msgInfo`  | Progress / information (blue)           |
| `msgWarn`  | Problem, execution continues (red)      |
| `msgNote`  | Not a problem, but worth knowing, eg input adjusted or skipped (magenta) |
| `msgError` | Fatal; prints and exits with status 1 (red on yellow) |
| `msgDebug` | Developer debugging                     |
| `msg`      | Base function: `msg <ansi codes> <text>` |

Name new functions so they can't be confused with system commands or builtins
(`info`, `error`, `warn` etc). Check with `type -t <name>` - it should print
nothing.

Messages start with a marker: `[!]` problem, `[?]` unclear input, `[i]` note
(`msgNote`). Keep `msgWarn` for anything that may be a mistake the user would
want to fix, eg an ignored manifest line. When the user
must act, show the command to run and what SIL can't do without it.

Word a message for the number in it: "1 image was", "2 images were", never
"1 images" or "image(s)". In bash use `countOf 3 image` (`src/utils.sh`), and in
WebSIL `countOf(n, 'image')`; both take a plural that isn't just an added `s`,
and the noun can bring its verb: `countOf "$n" "image is" "images are"`. Where the
sentence allows, `files: 3` avoids the question.

## Wording: file size and pixels

"Size" alone is ambiguous, so say which is meant, in documentation, help,
messages, comments and WebSIL:

* Bytes: "file size", or "size on disk" for the space a library takes. Show
  units where they help, eg `500kb`, `2mb`
* Width and height: say "pixels", "dimensions" or "resolution", eg "at most
  1920 pixels along its longest edge"
* Prefer "smaller file" or "fewer pixels" to a bare "smaller" or "larger",
  unless the sentence has already made it plain
* Names already in use stay as they are, eg the `size` parameter type and
  WebSIL's address settings, so saved links keep working

## Adding a parameter

Every new parameter needs all of the following, in the same change:

1. `src/params.sh`: an entry in `_silParamType`, plus `_silParamAlias` and
   `_silParamDefault` entries if it has aliases or a default
2. `docs/parameters.md`: a section giving aliases, type, default and behavior
3. `templates/sil.conf`: a commented-out example with commentary, following
   the existing entries:
   * Comment lines first, written for end users rather than developers:
     what it does, when you would change it, the default, and any tool to
     install
   * A blank line, then the example as `# PARAM=value` with a realistic value
   * A blank line before the next entry
   * Only include settings that could reasonably apply to the whole library
     (eg `SHRINK`, `THRESHOLD`). Leave out parameters applied to individual
     images (`TAG`), one-time actions (`LINK`) and ones that make no sense
     inside a library's own config (`LIBRARY`). Note why in the parameter's
     `parameters.md` section, and give it an entry in `_silParamScope` in
     `src/params.sh` (`image`, `action` or `global`). SIL then warns and
     ignores it in conf files, and the template test skips it
4. `test/params.bats`: tests for any new type, alias or default
5. `src/help.sh` and the parameter table in `README.md`: a line and a row, with
   any aliases. `test/help.bats` fails if either is missing

## Writing to a library

* Files appearing under a final name must be complete: write in `.tmp`, then
  move into place with `placeLibraryFile` (see `indexAdd`, `storeImage`). `.tmp` is on the same disk,
  so the move is atomic
* Name temporary files `sil.*`, so `clearLeftoverTemp` removes them after a crash
* Use `placeLibraryFile` to move a temp file into place. `silMktemp` files are
  always mode 600, and a plain `mv` would keep that whatever `SHARED` says
  (REQ-13). Other new files and folders follow the umask from `applyFilePrivacy`
* Use `useLibrary` to change library. It takes the lock (REQ-12); setting
  `SIL_LIBRARY` directly is only for tests
* Don't reopen `.tmp/library.lock` while holding it. Closing any descriptor on a
  locked file can release NFS locks; the holder's details have their own file
* A halting `msgError` on lock refusal must not write logs. See `lockLibrary`

## Network drives

Every file asked about may cost a trip to a server, so a library of 20000 links
turns a harmless looking `find` into half a minute. For an operation on one image:

* Never walk the whole of `tags/` or `images/`. Even `find -type d` asks what each
  entry is. Find links and tag folders with `tagListSearch` (REQ-22), and stored
  files by their hash (`findStoredImage`)
* Give `find` a `-maxdepth` that keeps it to the folder meant. The test "everyday
  operations never walk the whole of tags or images" checks both; add new
  operations to it
* Write a file made of parts, eg a header then sorted lines, with
  `{ ...; } | writeWhole "$tmp"`. Writing or appending the parts one by one makes
  NFS wait for the server every few kilobytes
* `CHECK` and `REBUILD` do read everything, as finding what is wrong is their job

## Concurrency

Several runs, browser tabs and machines may use one library at once, each with
its own, perhaps old, view of it. TECH-03 in
[requirements.md](requirements.md#tech-03) has the principles, and what is
accepted as unsafe.

For new state that is saved or shared (a library file, browser storage, a
manifest line), its requirement says:

* Who may read and write it at once: runs, tabs, machines
* What happens when two of them change it, and when one of them is stale
* Whether an older SIL, or a tab opened before an update, can still read and
  write it, and what is lost if it does
* If the last writer wins, that this is a choice

Then add it to the table in TECH-03. State that only one tab or run uses is
kept there, and not saved.

In code:

* Name files by full hash or audio ID, never by position, name or path
* Reread, change, save. Never save a copy read earlier:
  * Library files: `useLibrary` takes the lock, which covers all three steps
  * WebSIL's queue: call `syncQueue()` first in every action that changes the
    queue or acts on what it holds, then change `pending`, then call
    `savePending()`. Only loading a page drops changes as done or lost
  * WebSIL's display settings: `savePref(key, value)` rereads, and saves that
    one setting. `prefs` is only this tab's copy, so never save it whole
  * WebSIL's pinned tags: `changePins(tags, on)` rereads, and saves those pins.
    Call `syncPins()` before acting on what `pins` holds
* A control does what it showed when clicked, not what the reread state implies
* Make a change safe to run twice. Report one that can't be made, rather than
  dropping it

Shared state has a test with two writers, one of them stale. For WebSIL, use
`test/web/test_tabs.py`: its `tabs` fixture opens the library in two tabs, and
`tabs.to(1)` moves to the second. `deafen(page)` stops a tab learning of the
other's saves, as a browser may not announce them between `file://` pages.

## Comments and licensing

* Use `#` comments only, including for multi-line blocks (no heredoc or
  string-variable tricks)
* No license text in source files; the MIT `LICENSE` file covers the repo

## Function documentation

Google Shell Style Guide header, omitting sections that don't apply:

```bash
#######################################
# One-line functional role.
# Globals:
#   Variables read or set
# Arguments:
#   $1 - Meaning
# Outputs:
#   What is written to STDOUT/STDERR
# Returns:
#   Status meaning; note if the function can halt (msgError)
#######################################
```

## Testing

Run tests in tiers, so that full runs aren't repeated mid-work:

| When | Run |
| ---- | --- |
| While editing | `make test-quick`: only the BATS files for what changed |
| Before considering work done | `make test` and `make lint`; both must pass. Also `make webtest` if WebSIL or the data it reads changed (see [Web page tests](#web-page-tests)) |
| Before tagging a version, or after changing how paths reach external tools | Also `make test-spaces`: the whole suite under a folder with a space in its name |

* `make test-quick` compares with the last commit; add `SINCE=HEAD~3`, say, to
  include work already committed. It doesn't follow calls between libraries,
  so passing it doesn't mean the work is done
* When a library's tests aren't only in `test/<name>.bats`, or a test reads
  another file of the repository, add that to `testsFor` in `test/quick.sh`
* Prefer fixing a lint warning over silencing it. When silencing is right, use
  an inline `# shellcheck disable=SCxxxx` with a reason, not `.shellcheckrc`
* Every `src/` or `tools/` function with logic gets a test in `test/<name>.bats`
* Test setup: `load test_helper`, `setup_sandbox` (which also points `HOME` into
  the sandbox), set `myDir="$PROJECT_ROOT"`, then
  `source "$PROJECT_ROOT/src/utils.sh"` and `srcLib` what's needed
* Tests make no network requests. Use the local web server in `ingest.bats`, a
  stand-in function (see `fetch.bats`), or `http://127.0.0.1:1/` for a connection
  that is refused at once
* Use `run` to test failures and `msgError`, since `msgError` exits the shell
* Tests run in parallel, in any order, so each must stand alone: make its
  own files in its sandbox, and never write into the repo or a fixed path.
  `test/jobs.sh` picks the job count: one per core for BATS (GNU parallel,
  `sudo apt install parallel`), half the cores up to 4 for the browser tests
  (`sudo apt install python3-pytest-xdist`). Without the package a suite
  runs serially and says what to install. `JOBS=1 make test` runs serially,
  which helps when reading a failure's output
* `make coverage` and `make webcoverage` always run serially, as each
  gathers its report in one place

## Requirement tags and `make trace`

Tests carry the IDs of the requirements (`docs/requirements.md` headings)
they check, so `make trace` can show what is and isn't covered. It writes
`docs/traceability.md`, kept in git so its diffs show coverage changing, and
prints the gaps.

* `# bats file_tags=REQ-05` applies to every test after it in the file, until
  the next `file_tags` (an empty one clears them). Put one after each section
  header (`# --- ...`)
* `# bats test_tags=REQ-12` just before an `@test` adds to that test only,
  for a test that also covers something outside its section
* In `test/web`, `@pytest.mark.req("WEB-05", "REQ-16")` tags one test, and
  `pytestmark = pytest.mark.req("WEB-05")` a whole module
* Run one requirement's BATS tests with
  `test/libs/bats-core/bin/bats --filter-tags REQ-05 test/`
* Parameters, aliases and REQ-08 outcome tags need no tagging: a test covers
  one by naming it in upper case (`SHRINK=`, `SIL_SHRINK`, `NOFILE`). Lower
  or mixed case counts only after `=`, as mixed case (`TaGs`), or passed to a
  `*param*` function, as `cp` and `tags` are also commands and folders
* Something no test could sensibly cover goes in `test/traceExempt.txt`, with
  why, rather than staying a gap
* After adding a requirement, parameter or outcome, or tests for one, run
  `make trace` and commit the updated report

## Web page

* No CSS generated content: no `::before` or `::after` rule sets `content`.
  Tor Browser drops it on pages opened as files, which is how WebSIL opens.
  Draw marks and shapes with real elements (`glyph()` in `websil.js` makes
  one), and hover names with `data-tip`, which `showHoverTip` draws.
  `test/web/test_generated.py` checks this

## Web page tests

`make webtest` runs `test/web/` with pytest, driving a headless browser
through Selenium. It is separate from `make test`, as it needs a WebDriver:
`sudo apt install chromium` on Mint (it includes chromedriver), or the
firefox or chromium snap on Ubuntu (each includes its driver). Set
`WEBTEST_DRIVER`, and if needed `WEBTEST_BROWSER`, to use another.

* Run `make webtest` after changing anything in `templates/web/` or the data
  `src/web.sh` writes
* The session builds one library with `sil` (see `MANIFEST` in `conftest.py`)
  and serves it from `127.0.0.1`. Serving, not `file://`, lets snap browsers
  read it, and keeps tests off the network
* Use the `page` fixture: `page.open('tag=Animal')` loads the page with
  settings in its address. Each test starts with empty browser storage, and
  fails if the page raised a JavaScript error (`window.SIL_ERRORS`)
* Wait for the page rather than sleeping: `page.wait_count('2 / 3')`, or
  `page.wait(condition)`
* Find elements by the ids and classes `websil.js` already uses; don't add
  markup only for tests
* Document functions with Google-style docstrings (see [Python](#python))

## Changelog

[CHANGELOG.md](../CHANGELOG.md) follows
[Keep a Changelog](https://keepachangelog.com/). During development it is
comprehensive; it is pruned when a release is cut.

* Add the entry in the same commit as the change, under `## Unreleased`, so
  that reverting or cherry-picking a commit carries its entry
* Sections, in this order, only those with entries: Added, Changed,
  Deprecated, Removed, Fixed, Security, Internal
* Internal holds what users of SIL won't notice: tests, test and build
  tooling, refactors, removed dead code, and documentation such as
  requirements
* Write for users, not as a commit message: what they will notice, naming
  the parameter (`SHRINK`) or WebSIL control. Prefix WebSIL entries with
  `WebSIL:`. One or two lines each
* Log even minor changes; pruning happens at release
* Write requirement IDs as reference-style links, `([WEB-27])`, and add a
  definition for any new ID to the list at the end of the file:
  `[WEB-27]: docs/requirements.md#web-27`

At release:

* Fold entries for changes to something added since the last release into
  that entry: a fix to an unreleased feature is not a Fixed entry, as no
  released version had the bug
* Drop Internal, or reduce it to a line or two of what matters to
  contributors
* Pick the version from what remains: Removed or an incompatible Changed
  entry is a major bump, Added a minor one, otherwise a patch. This applies
  to every version, released or only tagged: new features are never a patch
  version. When a version is named for some work (eg 2.0.2 for work adding
  features), check it against this rule and point out a mismatch before
  using it
* Rename `## Unreleased` to `## x.y.z - YYYY-MM-DD`, set `VERSION` to match,
  and start a new, empty `## Unreleased`
