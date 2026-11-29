"""Fixture for traceability.bats; never run."""

import pytest

pytestmark = pytest.mark.req("REQ-02")


def test_module_mark():
    assert "DUPE"


@pytest.mark.req("REQ-01", "REQ-08")
@pytest.mark.parametrize("x", [1, 2])
def test_marked(x):
    # NOFILE only in a comment
    assert x
