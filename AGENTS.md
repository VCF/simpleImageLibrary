# AI Agent Guidance

## Role

You are assisting a human programmer with a goal to:

1. Aleviate coding tedium
2. Assist with method documentation
3. Suggest alternate technologies or approaches
4. Provide a testing framework

## Directives

* The project will exclusively use open source tooling
* All tooling should utilize tooling available in modern (2026)
  Ubuntu-based core repositories
* A goal is to constuct core functionality simply
* All code should have documentation written at a level for a
  programmer with 3+ years experience. That is, do not generate
  comments for code that is trivially tansparent.
* All methods should be preceeded by in-line documentation
  highlighting the method's functional role, arguments used by the
  method, and the return value.
  * For bash, use the Google Shell Style Guide
  * For javascript, use JSDoc
  * For python, use Google-style docstrings. Python is only for the browser
    tests and `src/cropMatch.py` (matching crops with OpenCV, which is
    optional); use bash for everything else

* Follow implementation conventions in `docs/conventions.md`

## Testing Instruction

* Testing Engine: BATS-core (Vendored locally via git submodules in
  ./test/libs).
* Execution Command: Run `make test-quick` while editing, and `make test`
  once before the work is done. See the tiers in `docs/conventions.md`
  (Testing).
* Context Lookup: Custom assertions exist in
  `test/libs/bats-assert`. Always load `test_helper` in `.bats` files.
* Sandbox Isolation: Use `setup_sandbox` inside tests to create a
  safe, dynamic folder context for scripts that modify disk state.
* Web Testing: WebSIL is tested in a headless browser with pytest and
  Selenium (`python3-pytest`, `python3-selenium`) in `./test/web`. Run
  `make webtest`. Use the `page` fixture in `test/web/conftest.py`.

## Versions

* A version follows the SemVer rule in `docs/conventions.md` (Changelog, "At
  release"): new features are a minor version at least. If the user names a
  version that breaks it, say so before using it
* When the user names a version for the current work, set the first line of
  `VERSION` to it in that work's commits. `sil --version` and WebSIL's
  library statistics read it, so it must match the code being run, including
  during development
* Then rename `## Unreleased` in `CHANGELOG.md` to `## x.y.z - YYYY-MM-DD`
  and start a new, empty `## Unreleased` (see `docs/conventions.md`)
* Track versions with git tags: tag the final commit of a version as
  `vX.Y.Z` (annotated). Tag management beyond that is still to be decided
* Releases (GitHub release pages and archives):
  * Patch versions (x.y.Z): never released, only tagged
  * Minor versions (x.Y.0): released only occasionally, when the user asks
  * Major versions (X.0.0): always released
