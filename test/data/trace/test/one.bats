#!/usr/bin/env bats
## Fixture for traceability.bats; never run

@test "before any tags" {
  # TAG named only in a comment
  cp a b
  mv a b
}

# bats file_tags=REQ-01
@test "file tags only" {
  run sil tags=Fun ADDED
}

# bats test_tags=REQ-02
@test "file and test tags" {
  run sil Cp
}

@test "test tags are forgotten" {
  SIL_SHRINK=1
  run paramCanonical tags
}

# bats test_tags=REQ-99
@test "unknown tag" {
  true
}

# bats file_tags=
@test "file tags cleared" {
  run sil cp=x
}
