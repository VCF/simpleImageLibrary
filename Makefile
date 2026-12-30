.PHONY: test test-quick test-spaces webtest eta lint trace coverage webcoverage

# Suite runs are timed by test/runTimed.sh, which prints an estimated finish
# time from the last run and logs this one to test/.runTimes.tsv.
# test/jobs.sh runs tests in parallel when GNU parallel (BATS) or
# pytest-xdist (web) is installed, sized to the cores; JOBS=1 runs serially
test:
	./test/runTimed.sh run bats ./test/libs/bats-core/bin/bats \
	  $$(./test/jobs.sh flags bats) test/

# Only the BATS files for what changed since the last commit, or since
# another: make test-quick SINCE=HEAD~3. For use while editing; run `test`
# before the work is done
test-quick:
	SINCE="$(SINCE)" ./test/quick.sh run

# The whole suite with every sandbox under a folder with a space in its name.
# The folder is left in place, empty, as bats removes its own sandboxes
test-spaces:
	mkdir -p "$${TMPDIR:-/tmp}/sil with space"
	TMPDIR="$${TMPDIR:-/tmp}/sil with space" \
	  ./test/runTimed.sh run bats-spaces ./test/libs/bats-core/bin/bats \
	  $$(./test/jobs.sh flags bats-spaces) test/

# WebSIL in a headless browser (test/web/), kept out of `test` as it needs
# a WebDriver: chromium on Mint, or the firefox or chromium snap on Ubuntu.
# No bytecode or pytest cache is written into the repo
webtest:
	PYTHONDONTWRITEBYTECODE=1 ./test/runTimed.sh run web \
	  python3 -m pytest -p no:cacheprovider $$(./test/jobs.sh flags web) \
	  test/web

# When both suites, started now, would finish
eta:
	./test/runTimed.sh eta bats web

# Which requirements, parameters and outcomes the tests cover. The report is
# kept in git, so its diffs show coverage changing; the gaps are also shown
trace:
	./test/traceability.sh > docs/traceability.md

# The functions in sil.sh, src/ and tools/ that no BATS test enters, and the
# commands never run (found by test/bashCommands.awk), traced with
# bash's xtrace (kcov isn't in the Ubuntu or Mint repositories). Runs the
# whole BATS suite traced, serially as every traced process appends to one
# hits file, about five times as long as a serial `make test`. The
# report is printed and saved in test/.coverage.txt, kept out of git
coverage:
	./test/coverage.sh

# The functions in WebSIL's websil.js that no browser test enters, and the
# lines and branches never run, counted by Chromium's V8 (see
# test/web/jscoverage.py); needs chromedriver. Takes
# about as long as a serial `make webtest`, as it runs serially: each
# parallel worker would overwrite the report with its own share. The report follows the test results and
# is saved in test/.webCoverage.txt, kept out of git
webcoverage:
	WEBTEST_COVERAGE=test/.webCoverage.txt PYTHONDONTWRITEBYTECODE=1 \
	  python3 -m pytest -p no:cacheprovider test/web

lint:
	shellcheck sil.sh src/*.sh tools/*.sh test/*.bats test/test_helper.bash \
	  test/traceability.sh test/runTimed.sh test/coverage.sh test/jobs.sh \
	  test/quick.sh
	flake8 src test/web
	pydocstyle --convention=google src test/web
