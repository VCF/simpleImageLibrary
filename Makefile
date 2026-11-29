.PHONY: test test-spaces webtest lint trace

test:
	./test/libs/bats-core/bin/bats test/

# The whole suite with every sandbox under a folder with a space in its name.
# The folder is left in place, empty, as bats removes its own sandboxes
test-spaces:
	mkdir -p "$${TMPDIR:-/tmp}/sil with space"
	TMPDIR="$${TMPDIR:-/tmp}/sil with space" ./test/libs/bats-core/bin/bats test/

# WebSIL in a headless browser (test/web/), kept out of `test` as it needs
# a WebDriver: chromium on Mint, or the firefox or chromium snap on Ubuntu.
# No bytecode or pytest cache is written into the repo
webtest:
	PYTHONDONTWRITEBYTECODE=1 python3 -m pytest -p no:cacheprovider test/web

# Which requirements, parameters and outcomes the tests cover. The report is
# kept in git, so its diffs show coverage changing; the gaps are also shown
trace:
	./test/traceability.sh > docs/traceability.md

lint:
	shellcheck sil.sh src/*.sh test/*.bats test/test_helper.bash test/traceability.sh
	flake8 test/web
	pydocstyle --convention=google test/web
