.PHONY: test test-spaces webtest lint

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

lint:
	shellcheck sil.sh src/*.sh test/*.bats test/test_helper.bash
	flake8 test/web
	pydocstyle --convention=google test/web
